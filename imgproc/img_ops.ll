; lml-ext/imgproc (img_ops.ll) -- Cross-platform zero-CRT general image operations,
; portable parallel execution hooks, separable Gaussian filter, MAE/MSE/MRSE metrics,
; and ACES Filmic tone mapping.

%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }
; 0: width, 1: height, 2: nchannels, 3: format (0=U8,1=Half,2=Float),
; 4: encoding (0=Linear,1=sRGB), 5: colorspace, 6: pixels, 7: byte_len

%struct.LmlGaussCtx = type { ptr, ptr, ptr, i32, i32, i32, i32 }

declare i32 @lml_img_validate(ptr captures(address_is_null)) nounwind memory(argmem: read)

declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare float @lml_fclamp(float, float, float)
declare double @lml_exp(double) nounwind memory(none)

declare i64 @lml_img_bytes_per_channel(i32)
declare i32 @lml_img_init(ptr, i32, i32, i32, i32, i32)
declare void @lml_img_free(ptr)
declare float @lml_img_get_channel(ptr, i32, i32, i32, i32) nounwind memory(read)
declare void @lml_img_set_channel(ptr, i32, i32, i32, float)

declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1)
declare double @llvm.fabs.f64(double)
declare float @llvm.fmuladd.f32(float, float, float)

; ============================================================================
; Portable Parallel Execution Hooks (Zero dependency on lml/thread)
; ============================================================================
; Hook signatures:
;   void parallel_for_fn(i64 start, i64 end, i64 chunk, ptr worker_fn, ptr ctx)
;   i32  num_threads_fn()
; Worker signature:
;   void worker_fn(i64 start, i64 end, i32 thread_id, ptr ctx)

@g_imgproc_parallel_for = internal global ptr null, align 8
@g_imgproc_num_threads = internal global ptr null, align 8

; API: Install shared dispatch and worker-count functions while idle. Pass two nulls to restore serial execution.
define dso_local void @lml_imgproc_set_global_parallel_hooks(ptr %parallel_for_fn, ptr %num_threads_fn) nounwind {
entry:
  store atomic ptr %parallel_for_fn, ptr @g_imgproc_parallel_for release, align 8
  store atomic ptr %num_threads_fn, ptr @g_imgproc_num_threads release, align 8
  ret void
}

; API: Query the installed worker-count policy; defaults to one for serial processing.
define dso_local i32 @lml_imgproc_num_threads() nounwind {
entry:
  %nt_fn = load atomic ptr, ptr @g_imgproc_num_threads acquire, align 8
  %has_nt = icmp ne ptr %nt_fn, null
  br i1 %has_nt, label %call_nt, label %chk_pfor
call_nt:
  %n = call i32 %nt_fn()
  %lt1 = icmp slt i32 %n, 1
  %r = select i1 %lt1, i32 1, i32 %n
  ret i32 %r
chk_pfor:
  %pfor = load atomic ptr, ptr @g_imgproc_parallel_for acquire, align 8
  %has_pf = icmp ne ptr %pfor, null
  %fb = select i1 %has_pf, i32 2, i32 1
  ret i32 %fb
}

; API: Run callbacks over [start,end). The caller owns the context through completion; jobs need not execute in order.
define dso_local void @lml_imgproc_parallel_for(i64 %start, i64 %end, i64 %chunk, ptr %fn, ptr %ctx) nounwind {
entry:
  %empty = icmp sge i64 %start, %end
  %fn_null = icmp eq ptr %fn, null
  %skip = or i1 %empty, %fn_null
  br i1 %skip, label %done, label %dispatch
dispatch:
  %pfor = load atomic ptr, ptr @g_imgproc_parallel_for acquire, align 8
  %has_pf = icmp ne ptr %pfor, null
  br i1 %has_pf, label %run_par, label %run_seq
run_par:
  call void %pfor(i64 %start, i64 %end, i64 %chunk, ptr %fn, ptr %ctx)
  ret void
run_seq:
  call void %fn(i64 %start, i64 %end, i32 0, ptr %ctx)
  ret void
done:
  ret void
}

; ============================================================================
; Image Clone, Format Conversion, Crop, Channel Select, FlipY
; ============================================================================

; API: Deep copy with independent pixels. Borrow src; use fresh dst and on success release with `lml_img_free`.
define dso_local i32 @lml_img_clone(ptr %src, ptr %dst) nounwind {
entry:
  %dst_null = icmp eq ptr %dst, null
  %alias = icmp eq ptr %dst, %src
  %bad_dst = or i1 %dst_null, %alias
  br i1 %bad_dst, label %fail_ret, label %chk_src
chk_src:
  %src_valid_code = call i32 @lml_img_validate(ptr %src)
  %src_valid = icmp ne i32 %src_valid_code, 0
  br i1 %src_valid, label %load_meta, label %fail_zero
load_meta:
  %p0 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 2
  %p3 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 3
  %p4 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 4
  %p5 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 5
  %p6 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 6
  %w = load i32, ptr %p0, align 4
  %h = load i32, ptr %p1, align 4
  %ch = load i32, ptr %p2, align 4
  %fmt = load i32, ptr %p3, align 4
  %enc = load i32, ptr %p4, align 4
  %cs = load i32, ptr %p5, align 4
  %spix = load ptr, ptr %p6, align 8
  %ok = call i32 @lml_img_init(ptr %dst, i32 %w, i32 %h, i32 %ch, i32 %fmt, i32 %enc)
  %good = icmp ne i32 %ok, 0
  br i1 %good, label %cpy, label %fail_ret
cpy:
  %dp5 = getelementptr %struct.LmlImage, ptr %dst, i64 0, i32 5
  %dp6 = getelementptr %struct.LmlImage, ptr %dst, i64 0, i32 6
  %dp7 = getelementptr %struct.LmlImage, ptr %dst, i64 0, i32 7
  store i32 %cs, ptr %dp5, align 4
  %dpix = load ptr, ptr %dp6, align 8
  %dbytes = load i64, ptr %dp7, align 8
  call void @llvm.memcpy.p0.p0.i64(ptr %dpix, ptr %spix, i64 %dbytes, i1 false)
  ret i32 1
fail_zero:
  call void @llvm.memset.p0.i8.i64(ptr %dst, i8 0, i64 40, i1 false)
  ret i32 0
fail_ret:
  ret i32 0
}

; API: Requantize and convert encoding. Borrow src; use fresh dst and on success release with `lml_img_free`.
define dso_local i32 @lml_img_convert_format(ptr %src, i32 %new_fmt, i32 %new_enc, ptr %dst) nounwind {
entry:
  %dst_null = icmp eq ptr %dst, null
  %alias = icmp eq ptr %dst, %src
  %bad_dst = or i1 %dst_null, %alias
  br i1 %bad_dst, label %fail_ret, label %chk_src
chk_src:
  %src_valid_code = call i32 @lml_img_validate(ptr %src)
  %src_valid = icmp ne i32 %src_valid_code, 0
  %src_bad = xor i1 %src_valid, true
  %fmt_bad = icmp ugt i32 %new_fmt, 2
  %u8 = icmp eq i32 %new_fmt, 0
  %max_enc = zext i1 %u8 to i32
  %enc_bad = icmp ugt i32 %new_enc, %max_enc
  %type_bad = or i1 %fmt_bad, %enc_bad
  %bad_arg = or i1 %src_bad, %type_bad
  br i1 %bad_arg, label %fail_zero, label %load_meta
load_meta:
  %p0 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 2
  %p3 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 3
  %p4 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 4
  %p5 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 5
  %p6 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 6
  %w = load i32, ptr %p0, align 4
  %h = load i32, ptr %p1, align 4
  %ch = load i32, ptr %p2, align 4
  %sfmt = load i32, ptr %p3, align 4
  %senc = load i32, ptr %p4, align 4
  %cs = load i32, ptr %p5, align 4
  %spix = load ptr, ptr %p6, align 8
  %ok = call i32 @lml_img_init(ptr %dst, i32 %w, i32 %h, i32 %ch, i32 %new_fmt, i32 %new_enc)
  %good = icmp ne i32 %ok, 0
  br i1 %good, label %chk_same, label %fail_ret
chk_same:
  %dp5 = getelementptr %struct.LmlImage, ptr %dst, i64 0, i32 5
  store i32 %cs, ptr %dp5, align 4
  %eq_fmt = icmp eq i32 %sfmt, %new_fmt
  %eq_enc = icmp eq i32 %senc, %new_enc
  %is_same = and i1 %eq_fmt, %eq_enc
  br i1 %is_same, label %fast_cpy, label %yloop
fast_cpy:
  %dp6 = getelementptr %struct.LmlImage, ptr %dst, i64 0, i32 6
  %dp7 = getelementptr %struct.LmlImage, ptr %dst, i64 0, i32 7
  %dpix = load ptr, ptr %dp6, align 8
  %dbytes = load i64, ptr %dp7, align 8
  call void @llvm.memcpy.p0.p0.i64(ptr %dpix, ptr %spix, i64 %dbytes, i1 false)
  ret i32 1
yloop:
  %y = phi i32 [ 0, %chk_same ], [ %y1, %ynext ]
  %ydone = icmp sge i32 %y, %h
  br i1 %ydone, label %done, label %xloop
xloop:
  %x = phi i32 [ 0, %yloop ], [ %x1, %xnext ]
  %xdone = icmp sge i32 %x, %w
  br i1 %xdone, label %ynext, label %cloop
cloop:
  %c = phi i32 [ 0, %xloop ], [ %c1, %cloop ]
  %v = call float @lml_img_get_channel(ptr %src, i32 %x, i32 %y, i32 %c, i32 1)
  call void @lml_img_set_channel(ptr %dst, i32 %x, i32 %y, i32 %c, float %v)
  %c1 = add i32 %c, 1
  %cmore = icmp slt i32 %c1, %ch
  br i1 %cmore, label %cloop, label %xnext
xnext:
  %x1 = add i32 %x, 1
  br label %xloop
ynext:
  %y1 = add i32 %y, 1
  br label %yloop
done:
  ret i32 1
fail_zero:
  call void @llvm.memset.p0.i8.i64(ptr %dst, i8 0, i64 40, i1 false)
  ret i32 0
fail_ret:
  ret i32 0
}

; API: Crop the half-open integer rectangle. Borrow src; use fresh dst and on success release with `lml_img_free`.
define dso_local i32 @lml_img_crop(ptr %src, i32 %x0, i32 %y0, i32 %x1, i32 %y1, ptr %dst) nounwind {
entry:
  %dst_null = icmp eq ptr %dst, null
  %alias = icmp eq ptr %dst, %src
  %bad_dst = or i1 %dst_null, %alias
  br i1 %bad_dst, label %fail_ret, label %chk_src
chk_src:
  %src_valid_code = call i32 @lml_img_validate(ptr %src)
  %src_valid = icmp ne i32 %src_valid_code, 0
  br i1 %src_valid, label %load_meta, label %fail_zero
load_meta:
  %p0 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 2
  %p3 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 3
  %p4 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 4
  %p5 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 5
  %p6 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 6
  %sw = load i32, ptr %p0, align 4
  %sh = load i32, ptr %p1, align 4
  %ch = load i32, ptr %p2, align 4
  %fmt = load i32, ptr %p3, align 4
  %enc = load i32, ptr %p4, align 4
  %cs = load i32, ptr %p5, align 4
  %spix = load ptr, ptr %p6, align 8
  %x0_neg = icmp slt i32 %x0, 0
  %y0_neg = icmp slt i32 %y0, 0
  %x1_oob = icmp sgt i32 %x1, %sw
  %y1_oob = icmp sgt i32 %y1, %sh
  %x_inv = icmp sge i32 %x0, %x1
  %y_inv = icmp sge i32 %y0, %y1
  %b1 = or i1 %y0_neg, %x1_oob
  %b2 = or i1 %y1_oob, %x_inv
  %b01 = or i1 %x0_neg, %b1
  %b23 = or i1 %b2, %y_inv
  %bad = or i1 %b01, %b23
  br i1 %bad, label %fail_zero, label %alloc
alloc:
  %nw = sub i32 %x1, %x0
  %nh = sub i32 %y1, %y0
  %ok = call i32 @lml_img_init(ptr %dst, i32 %nw, i32 %nh, i32 %ch, i32 %fmt, i32 %enc)
  %good = icmp ne i32 %ok, 0
  br i1 %good, label %prep_cpy, label %fail_ret
prep_cpy:
  %dp5 = getelementptr %struct.LmlImage, ptr %dst, i64 0, i32 5
  %dp6 = getelementptr %struct.LmlImage, ptr %dst, i64 0, i32 6
  store i32 %cs, ptr %dp5, align 4
  %dpix = load ptr, ptr %dp6, align 8
  %bps = call i64 @lml_img_bytes_per_channel(i32 %fmt)
  %ch64 = zext i32 %ch to i64
  %px_bytes = mul i64 %ch64, %bps
  %sw64 = zext i32 %sw to i64
  %nw64 = zext i32 %nw to i64
  %nh64 = zext i32 %nh to i64
  %x0_64 = zext i32 %x0 to i64
  %y0_64 = zext i32 %y0 to i64
  %src_stride = mul i64 %sw64, %px_bytes
  %row_bytes = mul i64 %nw64, %px_bytes
  %x0_bytes = mul i64 %x0_64, %px_bytes
  br label %yloop
yloop:
  %y = phi i64 [ 0, %prep_cpy ], [ %y1_i, %yloop ]
  %sy = add i64 %y0_64, %y
  %srow0 = mul i64 %sy, %src_stride
  %soff = add i64 %srow0, %x0_bytes
  %doff = mul i64 %y, %row_bytes
  %sp = getelementptr i8, ptr %spix, i64 %soff
  %dp = getelementptr i8, ptr %dpix, i64 %doff
  call void @llvm.memcpy.p0.p0.i64(ptr %dp, ptr %sp, i64 %row_bytes, i1 false)
  %y1_i = add i64 %y, 1
  %ymore = icmp slt i64 %y1_i, %nh64
  br i1 %ymore, label %yloop, label %done
done:
  ret i32 1
fail_zero:
  call void @llvm.memset.p0.i8.i64(ptr %dst, i8 0, i64 40, i1 false)
  ret i32 0
fail_ret:
  ret i32 0
}

; API: Gather n_ch zero-based indices in requested order. Borrow src; use fresh dst and on success release with `lml_img_free`.
define dso_local i32 @lml_img_select_channels(ptr %src, ptr %ch_idx, i32 %n_ch, ptr %dst) nounwind {
entry:
  %dst_null = icmp eq ptr %dst, null
  %alias = icmp eq ptr %dst, %src
  %bad_dst = or i1 %dst_null, %alias
  br i1 %bad_dst, label %fail_ret, label %chk_args
chk_args:
  %src_valid_code = call i32 @lml_img_validate(ptr %src)
  %src_valid = icmp ne i32 %src_valid_code, 0
  %src_bad = xor i1 %src_valid, true
  %idx_null = icmp eq ptr %ch_idx, null
  %n_lo = icmp sle i32 %n_ch, 0
  %n_hi = icmp sgt i32 %n_ch, 64
  %b0 = or i1 %src_bad, %idx_null
  %b1 = or i1 %n_lo, %n_hi
  %bad_in = or i1 %b0, %b1
  br i1 %bad_in, label %fail_zero, label %load_meta
load_meta:
  %p0 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 2
  %p3 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 3
  %p4 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 4
  %p5 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 5
  %w = load i32, ptr %p0, align 4
  %h = load i32, ptr %p1, align 4
  %sch = load i32, ptr %p2, align 4
  %fmt = load i32, ptr %p3, align 4
  %enc = load i32, ptr %p4, align 4
  %cs = load i32, ptr %p5, align 4
  br label %val_loop
val_loop:
  %vi = phi i32 [ 0, %load_meta ], [ %vi1, %val_ok ]
  %vi64 = sext i32 %vi to i64
  %vp = getelementptr i32, ptr %ch_idx, i64 %vi64
  %sv = load i32, ptr %vp, align 4
  %sv_lo = icmp slt i32 %sv, 0
  %sv_hi = icmp sge i32 %sv, %sch
  %sv_bad = or i1 %sv_lo, %sv_hi
  br i1 %sv_bad, label %fail_zero, label %val_ok
val_ok:
  %vi1 = add i32 %vi, 1
  %vmore = icmp slt i32 %vi1, %n_ch
  br i1 %vmore, label %val_loop, label %do_init
do_init:
  %ok = call i32 @lml_img_init(ptr %dst, i32 %w, i32 %h, i32 %n_ch, i32 %fmt, i32 %enc)
  %good = icmp ne i32 %ok, 0
  br i1 %good, label %prep_cpy, label %fail_ret
prep_cpy:
  %dp5 = getelementptr %struct.LmlImage, ptr %dst, i64 0, i32 5
  store i32 %cs, ptr %dp5, align 4
  %sp6 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 6
  %dp6 = getelementptr %struct.LmlImage, ptr %dst, i64 0, i32 6
  %spix = load ptr, ptr %sp6, align 8
  %dpix = load ptr, ptr %dp6, align 8
  %w64 = sext i32 %w to i64
  %h64 = sext i32 %h to i64
  %npix = mul i64 %w64, %h64
  %sch64 = sext i32 %sch to i64
  %nch64 = sext i32 %n_ch to i64
  br label %pxloop
pxloop:
  %px = phi i64 [ 0, %prep_cpy ], [ %px1, %pxnext ]
  %pdone = icmp sge i64 %px, %npix
  br i1 %pdone, label %done, label %pxbody
pxbody:
  %sbase = mul i64 %px, %sch64
  %dbase = mul i64 %px, %nch64
  br label %cloop
cloop:
  %c = phi i32 [ 0, %pxbody ], [ %c1, %cnext ]
  %c64 = sext i32 %c to i64
  %cp = getelementptr i32, ptr %ch_idx, i64 %c64
  %sc = load i32, ptr %cp, align 4
  %sc64 = sext i32 %sc to i64
  %sidx = add i64 %sbase, %sc64
  %didx = add i64 %dbase, %c64
  switch i32 %fmt, label %cpy_f32 [
    i32 0, label %cpy_u8
    i32 1, label %cpy_f16
  ]
cpy_u8:
  %su8 = getelementptr i8, ptr %spix, i64 %sidx
  %du8 = getelementptr i8, ptr %dpix, i64 %didx
  %vu8 = load i8, ptr %su8, align 1
  store i8 %vu8, ptr %du8, align 1
  br label %cnext
cpy_f16:
  %sf16 = getelementptr i16, ptr %spix, i64 %sidx
  %df16 = getelementptr i16, ptr %dpix, i64 %didx
  %vf16 = load i16, ptr %sf16, align 2
  store i16 %vf16, ptr %df16, align 2
  br label %cnext
cpy_f32:
  %sf32 = getelementptr i32, ptr %spix, i64 %sidx
  %df32 = getelementptr i32, ptr %dpix, i64 %didx
  %vf32 = load i32, ptr %sf32, align 4
  store i32 %vf32, ptr %df32, align 4
  br label %cnext
cnext:
  %c1 = add i32 %c, 1
  %cmore = icmp slt i32 %c1, %n_ch
  br i1 %cmore, label %cloop, label %pxnext
pxnext:
  %px1 = add i64 %px, 1
  br label %pxloop
done:
  ret i32 1
fail_zero:
  call void @llvm.memset.p0.i8.i64(ptr %dst, i8 0, i64 40, i1 false)
  ret i32 0
fail_ret:
  ret i32 0
}

; API: Reverse the rows of a writable image. A middle row in an odd-height image remains in place.
define dso_local void @lml_img_flip_y_inplace(ptr %img) nounwind {
entry:
  %tmp = alloca [256 x i8], align 16
  %img_valid_code = call i32 @lml_img_validate(ptr %img)
  %img_valid = icmp ne i32 %img_valid_code, 0
  br i1 %img_valid, label %load_meta, label %done
load_meta:
  %p0 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %p3 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 3
  %p6 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 6
  %w = load i32, ptr %p0, align 4
  %h = load i32, ptr %p1, align 4
  %ch = load i32, ptr %p2, align 4
  %fmt = load i32, ptr %p3, align 4
  %pix = load ptr, ptr %p6, align 8
  %h_ok = icmp sgt i32 %h, 1
  br i1 %h_ok, label %prep, label %done
prep:
  %bps = call i64 @lml_img_bytes_per_channel(i32 %fmt)
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %ch64 = zext i32 %ch to i64
  %wch = mul i64 %w64, %ch64
  %row_bytes = mul i64 %wch, %bps
  %half = lshr i64 %h64, 1
  %hm1 = sub i64 %h64, 1
  br label %yloop
yloop:
  %y = phi i64 [ 0, %prep ], [ %y1, %ynext ]
  %ydone = icmp sge i64 %y, %half
  br i1 %ydone, label %done, label %row_prep
row_prep:
  %oy = sub i64 %hm1, %y
  %off_a = mul i64 %y, %row_bytes
  %off_b = mul i64 %oy, %row_bytes
  %row_a = getelementptr i8, ptr %pix, i64 %off_a
  %row_b = getelementptr i8, ptr %pix, i64 %off_b
  br label %chunk_loop
chunk_loop:
  %off = phi i64 [ 0, %row_prep ], [ %off1, %chunk_loop ]
  %rem = sub i64 %row_bytes, %off
  %gt256 = icmp sgt i64 %rem, 256
  %n = select i1 %gt256, i64 256, i64 %rem
  %pa = getelementptr i8, ptr %row_a, i64 %off
  %pb = getelementptr i8, ptr %row_b, i64 %off
  call void @llvm.memcpy.p0.p0.i64(ptr %tmp, ptr %pa, i64 %n, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %pa, ptr %pb, i64 %n, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %pb, ptr %tmp, i64 %n, i1 false)
  %off1 = add i64 %off, %n
  %more = icmp slt i64 %off1, %row_bytes
  br i1 %more, label %chunk_loop, label %ynext
ynext:
  %y1 = add i64 %y, 1
  br label %yloop
done:
  ret void
}

; ============================================================================
; Separable Gaussian Filter (Uses Portable Parallel Hook)
; ============================================================================

define internal i64 @gauss_index(i32 %pos, i32 %offset, i32 %last) nounwind memory(none) alwaysinline {
entry:
  %p = sext i32 %pos to i64
  %r = sext i32 %offset to i64
  %hi = sext i32 %last to i64
  %i = add i64 %p, %r
  %neg = icmp slt i64 %i, 0
  %lo = select i1 %neg, i64 0, i64 %i
  %over = icmp sgt i64 %lo, %hi
  %idx = select i1 %over, i64 %hi, i64 %lo
  ret i64 %idx
}

define internal void @gauss_x_worker(i64 %y0, i64 %y1, i32 %tid, ptr captures(none) %vctx) nounwind {
entry:
  %p_src = getelementptr %struct.LmlGaussCtx, ptr %vctx, i64 0, i32 0
  %p_dst = getelementptr %struct.LmlGaussCtx, ptr %vctx, i64 0, i32 1
  %p_wts = getelementptr %struct.LmlGaussCtx, ptr %vctx, i64 0, i32 2
  %p_w = getelementptr %struct.LmlGaussCtx, ptr %vctx, i64 0, i32 3
  %p_ch = getelementptr %struct.LmlGaussCtx, ptr %vctx, i64 0, i32 5
  %p_rad = getelementptr %struct.LmlGaussCtx, ptr %vctx, i64 0, i32 6
  %src = load ptr, ptr %p_src, align 8
  %dst = load ptr, ptr %p_dst, align 8
  %wts = load ptr, ptr %p_wts, align 8
  %w = load i32, ptr %p_w, align 4
  %ch = load i32, ptr %p_ch, align 4
  %rad = load i32, ptr %p_rad, align 4
  %klen0 = shl i32 %rad, 1
  %klen = add i32 %klen0, 1
  %wm1 = sub i32 %w, 1
  %w64 = sext i32 %w to i64
  %ch64 = sext i32 %ch to i64
  %stride = mul i64 %w64, %ch64

  %dp6 = getelementptr %struct.LmlImage, ptr %dst, i64 0, i32 6
  %dpix = load ptr, ptr %dp6, align 8
  %sp3 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 3
  %sp4 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 4
  %sp6 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 6
  %sfmt = load i32, ptr %sp3, align 4
  %senc = load i32, ptr %sp4, align 4
  %spix = load ptr, ptr %sp6, align 8
  %is_f = icmp eq i32 %sfmt, 2
  %is_lin = icmp eq i32 %senc, 0
  %fast_src = and i1 %is_f, %is_lin
  br label %yloop

yloop:
  %y64 = phi i64 [ %y0, %entry ], [ %y64_n, %ynext ]
  %ydone = icmp sge i64 %y64, %y1
  br i1 %ydone, label %done, label %yprep
yprep:
  %row_off = mul i64 %y64, %stride
  %drow = getelementptr float, ptr %dpix, i64 %row_off
  %srow = getelementptr float, ptr %spix, i64 %row_off
  %y = trunc i64 %y64 to i32
  br label %xloop
xloop:
  %x = phi i32 [ 0, %yprep ], [ %x1, %xnext ]
  %xdone = icmp sge i32 %x, %w
  br i1 %xdone, label %ynext, label %xprep
xprep:
  %x64 = sext i32 %x to i64
  %xoff = mul i64 %x64, %ch64
  %dpx = getelementptr float, ptr %drow, i64 %xoff
  br label %cloop
cloop:
  %c = phi i32 [ 0, %xprep ], [ %c1, %cstore ]
  %cdone = icmp sge i32 %c, %ch
  br i1 %cdone, label %xnext, label %kloop_disp
kloop_disp:
  %c64 = sext i32 %c to i64
  br i1 %fast_src, label %kloop_fast, label %kloop_gen

kloop_fast:
  %kf = phi i32 [ 0, %kloop_disp ], [ %kf1, %kloop_fast ]
  %accf = phi double [ 0.0, %kloop_disp ], [ %accf1, %kloop_fast ]
  %rf = sub i32 %kf, %rad
  %xx64 = call i64 @gauss_index(i32 %x, i32 %rf, i32 %wm1)
  %sx0 = mul i64 %xx64, %ch64
  %sx = add i64 %sx0, %c64
  %sptr = getelementptr float, ptr %srow, i64 %sx
  %svf = load float, ptr %sptr, align 4
  %kf64 = sext i32 %kf to i64
  %wpf = getelementptr double, ptr %wts, i64 %kf64
  %wvf = load double, ptr %wpf, align 8
  %samplef = fpext float %svf to double
  %termf = fmul double %wvf, %samplef
  %accf1 = fadd double %termf, %accf
  %kf1 = add i32 %kf, 1
  %kfmore = icmp slt i32 %kf1, %klen
  br i1 %kfmore, label %kloop_fast, label %cstore

kloop_gen:
  %k = phi i32 [ 0, %kloop_disp ], [ %k1, %kloop_gen ]
  %acc = phi double [ 0.0, %kloop_disp ], [ %acc1, %kloop_gen ]
  %r = sub i32 %k, %rad
  %idx = call i64 @gauss_index(i32 %x, i32 %r, i32 %wm1)
  %xx = trunc i64 %idx to i32
  %sv = call float @lml_img_get_channel(ptr %src, i32 %xx, i32 %y, i32 %c, i32 1)
  %k64 = sext i32 %k to i64
  %wp = getelementptr double, ptr %wts, i64 %k64
  %wv = load double, ptr %wp, align 8
  %sample = fpext float %sv to double
  %term = fmul double %wv, %sample
  %acc1 = fadd double %term, %acc
  %k1 = add i32 %k, 1
  %kmore = icmp slt i32 %k1, %klen
  br i1 %kmore, label %kloop_gen, label %cstore

cstore:
  %out_d = phi double [ %accf1, %kloop_fast ], [ %acc1, %kloop_gen ]
  %out_v = fptrunc double %out_d to float
  %dp = getelementptr float, ptr %dpx, i64 %c64
  store float %out_v, ptr %dp, align 4
  %c1 = add i32 %c, 1
  br label %cloop
xnext:
  %x1 = add i32 %x, 1
  br label %xloop
ynext:
  %y64_n = add i64 %y64, 1
  br label %yloop
done:
  ret void
}

define internal void @gauss_y_worker(i64 %y0, i64 %y1, i32 %tid, ptr captures(none) %vctx) nounwind {
entry:
  %p_src = getelementptr %struct.LmlGaussCtx, ptr %vctx, i64 0, i32 0
  %p_dst = getelementptr %struct.LmlGaussCtx, ptr %vctx, i64 0, i32 1
  %p_wts = getelementptr %struct.LmlGaussCtx, ptr %vctx, i64 0, i32 2
  %p_w = getelementptr %struct.LmlGaussCtx, ptr %vctx, i64 0, i32 3
  %p_h = getelementptr %struct.LmlGaussCtx, ptr %vctx, i64 0, i32 4
  %p_ch = getelementptr %struct.LmlGaussCtx, ptr %vctx, i64 0, i32 5
  %p_rad = getelementptr %struct.LmlGaussCtx, ptr %vctx, i64 0, i32 6
  %src = load ptr, ptr %p_src, align 8
  %dst = load ptr, ptr %p_dst, align 8
  %wts = load ptr, ptr %p_wts, align 8
  %w = load i32, ptr %p_w, align 4
  %h = load i32, ptr %p_h, align 4
  %ch = load i32, ptr %p_ch, align 4
  %rad = load i32, ptr %p_rad, align 4
  %klen0 = shl i32 %rad, 1
  %klen = add i32 %klen0, 1
  %hm1 = sub i32 %h, 1
  %w64 = sext i32 %w to i64
  %ch64 = sext i32 %ch to i64
  %stride = mul i64 %w64, %ch64

  ; Both blurx (src) and dst are Float32 Linear buffers
  %sp6 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 6
  %dp6 = getelementptr %struct.LmlImage, ptr %dst, i64 0, i32 6
  %spix = load ptr, ptr %sp6, align 8
  %dpix = load ptr, ptr %dp6, align 8
  br label %yloop

yloop:
  %y64 = phi i64 [ %y0, %entry ], [ %y64_n, %ynext ]
  %ydone = icmp sge i64 %y64, %y1
  br i1 %ydone, label %done, label %yprep
yprep:
  %drow_off = mul i64 %y64, %stride
  %drow = getelementptr float, ptr %dpix, i64 %drow_off
  %y = trunc i64 %y64 to i32
  br label %xloop
xloop:
  %x = phi i32 [ 0, %yprep ], [ %x1, %xnext ]
  %xdone = icmp sge i32 %x, %w
  br i1 %xdone, label %ynext, label %xprep
xprep:
  %x64 = sext i32 %x to i64
  %xoff = mul i64 %x64, %ch64
  %dpx = getelementptr float, ptr %drow, i64 %xoff
  br label %cloop
cloop:
  %c = phi i32 [ 0, %xprep ], [ %c1, %cstore ]
  %cdone = icmp sge i32 %c, %ch
  br i1 %cdone, label %xnext, label %cprep
cprep:
  %c64 = sext i32 %c to i64
  %col_off = add i64 %xoff, %c64
  br label %kloop
kloop:
  %k = phi i32 [ 0, %cprep ], [ %k1, %kloop ]
  %acc = phi double [ 0.0, %cprep ], [ %acc1, %kloop ]
  %r = sub i32 %k, %rad
  %yy64 = call i64 @gauss_index(i32 %y, i32 %r, i32 %hm1)
  %srow = mul i64 %yy64, %stride
  %soff = add i64 %srow, %col_off
  %sptr = getelementptr float, ptr %spix, i64 %soff
  %sv = load float, ptr %sptr, align 4
  %k64 = sext i32 %k to i64
  %wp = getelementptr double, ptr %wts, i64 %k64
  %wv = load double, ptr %wp, align 8
  %sample = fpext float %sv to double
  %term = fmul double %wv, %sample
  %acc1 = fadd double %term, %acc
  %k1 = add i32 %k, 1
  %kmore = icmp slt i32 %k1, %klen
  br i1 %kmore, label %kloop, label %cstore
cstore:
  %dp = getelementptr float, ptr %dpx, i64 %c64
  %out_v = fptrunc double %acc1 to float
  store float %out_v, ptr %dp, align 4
  %c1 = add i32 %c, 1
  br label %cloop
xnext:
  %x1 = add i32 %x, 1
  br label %xloop
ynext:
  %y64_n = add i64 %y64, 1
  br label %yloop
done:
  ret void
}

; API: Smooth using radius and positive sigma in pixels. Borrow src; use fresh dst and on success release with `lml_img_free`.
define dso_local i32 @lml_img_gaussian_filter(ptr %src, i32 %radius, float %sigma, ptr %dst) nounwind {
entry:
  %blurx = alloca %struct.LmlImage, align 8
  %gctx = alloca %struct.LmlGaussCtx, align 8
  %dst_null = icmp eq ptr %dst, null
  %alias = icmp eq ptr %dst, %src
  %bad_dst = or i1 %dst_null, %alias
  br i1 %bad_dst, label %fail_ret, label %chk_src
chk_src:
  %src_valid_code = call i32 @lml_img_validate(ptr %src)
  %src_valid = icmp ne i32 %src_valid_code, 0
  br i1 %src_valid, label %load_meta, label %fail_zero
load_meta:
  %p0 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 2
  %p5 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 5
  %w = load i32, ptr %p0, align 4
  %h = load i32, ptr %p1, align 4
  %ch = load i32, ptr %p2, align 4
  %cs = load i32, ptr %p5, align 4
  %bad_s = icmp sgt i32 %ch, 64
  br i1 %bad_s, label %fail_zero, label %chk_ident

chk_ident:
  ; Degenerate kernel (radius <= 0 or sigma <= 0 or NaN): exact identity in Float Linear format
  %r_le0 = icmp sle i32 %radius, 0
  %s_le0 = fcmp ule float %sigma, 0.0
  %sd = fpext float %sigma to double
  %s2 = fmul double %sd, %sd
  %tiny = fcmp oeq double %s2, 0.0
  %degenerate = or i1 %s_le0, %tiny
  %is_id = or i1 %r_le0, %degenerate
  br i1 %is_id, label %do_ident, label %build_k

do_ident:
  %id_ok = call i32 @lml_img_convert_format(ptr %src, i32 2, i32 0, ptr %dst)
  ret i32 %id_ok

build_k:
  ; Guard radius against i32 (2*radius+1) and byte-size overflow
  %rad_hi = icmp sgt i32 %radius, 100000000
  br i1 %rad_hi, label %fail_zero, label %alloc_wts
alloc_wts:
  %rad64 = sext i32 %radius to i64
  %klen64_0 = shl i64 %rad64, 1
  %klen64 = add i64 %klen64_0, 1
  %klen = trunc i64 %klen64 to i32
  %kbytes = shl i64 %klen64, 3
  %wts = call ptr @lml_alloc_zero(i64 %kbytes)
  %wts_null = icmp eq ptr %wts, null
  br i1 %wts_null, label %fail_zero, label %prep_w
prep_w:
  %two_s2 = fmul double 2.0, %s2
  br label %wloop

wloop:
  %i = phi i32 [ 0, %prep_w ], [ %i1, %wloop ]
  %sum = phi double [ 0.0, %prep_w ], [ %sum1, %wloop ]
  %d = sub i32 %i, %radius
  %df = sitofp i32 %d to double
  %d2 = fmul double %df, %df
  %nd2 = fneg double %d2
  %arg = fdiv double %nd2, %two_s2
  %e = call double @lml_exp(double %arg)
  %i64 = sext i32 %i to i64
  %wp = getelementptr double, ptr %wts, i64 %i64
  store double %e, ptr %wp, align 8
  %sum1 = fadd double %sum, %e
  %i1 = add i32 %i, 1
  %wmore = icmp slt i32 %i1, %klen
  br i1 %wmore, label %wloop, label %wnorm_chk

wnorm_chk:
  %sum_ok = fcmp ogt double %sum1, 0.0
  br i1 %sum_ok, label %wnorm, label %fail_wts

wnorm:
  %ni = phi i64 [ 0, %wnorm_chk ], [ %ni1, %wnorm ]
  %nwp = getelementptr double, ptr %wts, i64 %ni
  %nv = load double, ptr %nwp, align 8
  %nvn = fdiv double %nv, %sum1
  store double %nvn, ptr %nwp, align 8
  %ni1 = add i64 %ni, 1
  %nmore = icmp slt i64 %ni1, %klen64
  br i1 %nmore, label %wnorm, label %alloc_imgs

alloc_imgs:
  %ok1 = call i32 @lml_img_init(ptr %blurx, i32 %w, i32 %h, i32 %ch, i32 2, i32 0)
  %ok1_g = icmp ne i32 %ok1, 0
  br i1 %ok1_g, label %alloc_dst, label %fail_wts
alloc_dst:
  %ok2 = call i32 @lml_img_init(ptr %dst, i32 %w, i32 %h, i32 %ch, i32 2, i32 0)
  %ok2_g = icmp ne i32 %ok2, 0
  br i1 %ok2_g, label %run_blur, label %fail_blurx
fail_blurx:
  call void @lml_img_free(ptr %blurx)
  br label %fail_wts
fail_wts:
  call void @lml_free(ptr %wts)
  br label %fail_zero

run_blur:
  %dp5 = getelementptr %struct.LmlImage, ptr %dst, i64 0, i32 5
  store i32 %cs, ptr %dp5, align 4
  %g0 = getelementptr %struct.LmlGaussCtx, ptr %gctx, i64 0, i32 0
  %g1 = getelementptr %struct.LmlGaussCtx, ptr %gctx, i64 0, i32 1
  %g2 = getelementptr %struct.LmlGaussCtx, ptr %gctx, i64 0, i32 2
  %g3 = getelementptr %struct.LmlGaussCtx, ptr %gctx, i64 0, i32 3
  %g4 = getelementptr %struct.LmlGaussCtx, ptr %gctx, i64 0, i32 4
  %g5 = getelementptr %struct.LmlGaussCtx, ptr %gctx, i64 0, i32 5
  %g6 = getelementptr %struct.LmlGaussCtx, ptr %gctx, i64 0, i32 6
  store ptr %src, ptr %g0, align 8
  store ptr %blurx, ptr %g1, align 8
  store ptr %wts, ptr %g2, align 8
  store i32 %w, ptr %g3, align 4
  store i32 %h, ptr %g4, align 4
  store i32 %ch, ptr %g5, align 4
  store i32 %radius, ptr %g6, align 4
  %h64 = sext i32 %h to i64
  call void @lml_imgproc_parallel_for(i64 0, i64 %h64, i64 4, ptr @gauss_x_worker, ptr %gctx)

  store ptr %blurx, ptr %g0, align 8
  store ptr %dst, ptr %g1, align 8
  call void @lml_imgproc_parallel_for(i64 0, i64 %h64, i64 4, ptr @gauss_y_worker, ptr %gctx)

  call void @lml_img_free(ptr %blurx)
  call void @lml_free(ptr %wts)
  ret i32 1

fail_zero:
  call void @llvm.memset.p0.i8.i64(ptr %dst, i8 0, i64 40, i1 false)
  ret i32 0
fail_ret:
  ret i32 0
}

; ============================================================================
; Image Metrics: Average, MAE (0), MSE (1), MRSE (2)
; ============================================================================

; For tightly packed Float RGB only. Accumulate independent channels in
; double precision, in exactly the pixel order used by the general path.
define internal void @sum_rgb_f32(ptr %pixels, i64 %count, ptr %sums) nounwind memory(argmem: readwrite) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %r = phi double [ 0.0, %entry ], [ %r1, %loop ]
  %g = phi double [ 0.0, %entry ], [ %g1, %loop ]
  %b = phi double [ 0.0, %entry ], [ %b1, %loop ]
  %off = mul i64 %i, 3
  %p = getelementptr float, ptr %pixels, i64 %off
  %pg = getelementptr float, ptr %p, i64 1
  %pb = getelementptr float, ptr %p, i64 2
  %rf = load float, ptr %p, align 4
  %gf = load float, ptr %pg, align 4
  %bf = load float, ptr %pb, align 4
  %rd = fpext float %rf to double
  %gd = fpext float %gf to double
  %bd = fpext float %bf to double
  %r1 = fadd double %r, %rd
  %g1 = fadd double %g, %gd
  %b1 = fadd double %b, %bd
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %count
  br i1 %more, label %loop, label %done
done:
  %sg = getelementptr double, ptr %sums, i64 1
  %sb = getelementptr double, ptr %sums, i64 2
  store double %r1, ptr %sums, align 8
  store double %g1, ptr %sg, align 8
  store double %b1, ptr %sb, align 8
  ret void
}

; API: Return the overall mean and optionally write one float per channel, including for valid external images with more than 64 channels. Use a separate output buffer.
define dso_local float @lml_img_average(ptr %img, ptr %out_avg) nounwind {
entry:
  %sums = alloca [64 x double], align 8
  %valid = call i32 @lml_img_validate(ptr %img)
  %ok = icmp ne i32 %valid, 0
  br i1 %ok, label %meta, label %invalid
invalid:
  ret float 0.0
meta:
  %p1 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %p3 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 3
  %w = load i32, ptr %img, align 4
  %h = load i32, ptr %p1, align 4
  %ch = load i32, ptr %p2, align 4
  %fmt = load i32, ptr %p3, align 4
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %wh = mul i64 %w64, %h64
  %whd = uitofp i64 %wh to double
  %has_out = icmp ne ptr %out_avg, null
  %three = icmp eq i32 %ch, 3
  %float = icmp eq i32 %fmt, 2
  %rgb = and i1 %three, %float
  br label %block

; The allocator limits owned images to 64 channels, not external descriptors.
; Process a bounded window at a time so no heap allocation is necessary.
block:
  %base = phi i32 [ 0, %meta ], [ %end, %block_end ]
  %total = phi double [ 0.0, %meta ], [ %tot1, %block_end ]
  %left = sub i32 %ch, %base
  %wide = icmp ugt i32 %left, 64
  %n = select i1 %wide, i32 64, i32 %left
  %end = add i32 %base, %n
  br i1 %rgb, label %fast, label %general
fast:
  %p6 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 6
  %pixels = load ptr, ptr %p6, align 8
  call void @sum_rgb_f32(ptr %pixels, i64 %wh, ptr %sums)
  br label %finish
general:
  call void @llvm.memset.p0.i8.i64(ptr %sums, i8 0, i64 512, i1 false)
  br label %yloop
yloop:
  %y = phi i32 [ 0, %general ], [ %y1, %ynext ]
  br label %xloop
xloop:
  %x = phi i32 [ 0, %yloop ], [ %x1, %xnext ]
  br label %cloop
cloop:
  %c = phi i32 [ 0, %xloop ], [ %c1, %cloop ]
  %channel = add i32 %base, %c
  %v = call float @lml_img_get_channel(ptr %img, i32 %x, i32 %y, i32 %channel, i32 1)
  %vd = fpext float %v to double
  %sp = getelementptr double, ptr %sums, i32 %c
  %cur = load double, ptr %sp, align 8
  %nxt = fadd double %cur, %vd
  store double %nxt, ptr %sp, align 8
  %c1 = add i32 %c, 1
  %cmore = icmp ult i32 %c1, %n
  br i1 %cmore, label %cloop, label %xnext
xnext:
  %x1 = add i32 %x, 1
  %xmore = icmp ult i32 %x1, %w
  br i1 %xmore, label %xloop, label %ynext
ynext:
  %y1 = add i32 %y, 1
  %ymore = icmp ult i32 %y1, %h
  br i1 %ymore, label %yloop, label %finish
finish:
  %ac = phi i32 [ 0, %fast ], [ 0, %ynext ], [ %ac1, %anext ]
  %tot = phi double [ %total, %fast ], [ %total, %ynext ], [ %tot1, %anext ]
  %asp = getelementptr double, ptr %sums, i32 %ac
  %asum = load double, ptr %asp, align 8
  %a_d = fdiv double %asum, %whd
  br i1 %has_out, label %st_out, label %anext
st_out:
  %a_f = fptrunc double %a_d to float
  %idx = add i32 %base, %ac
  %op = getelementptr float, ptr %out_avg, i32 %idx
  store float %a_f, ptr %op, align 4
  br label %anext
anext:
  %tot1 = fadd double %tot, %a_d
  %ac1 = add i32 %ac, 1
  %amore = icmp ult i32 %ac1, %n
  br i1 %amore, label %finish, label %block_end
block_end:
  br i1 %wide, label %block, label %ret_avg
ret_avg:
  %chd = uitofp i32 %ch to double
  %mean = fdiv double %tot1, %chd
  %res = fptrunc double %mean to float
  ret float %res
}

; metric: 0=MAE, 1=MSE, 2=MRSE.
; Writes optional per-pixel error image to *out_err_img (Float Linear) and
; overall mean error to *out_val (if non-null). Returns 1 on success, 0 on error.
; API: Compare matching images. Metric 0 is mean absolute error. Supply a float result; free any requested error image with `lml_img_free` after success.
define dso_local i32 @lml_img_diff_metric(ptr %img, ptr %ref, i32 %metric, ptr %out_err_img, ptr %out_val) nounwind {
entry:
  %sums = alloca [64 x double], align 8
  %want_eimg = icmp ne ptr %out_err_img, null
  %alias_img = icmp eq ptr %out_err_img, %img
  %alias_ref = icmp eq ptr %out_err_img, %ref
  %alias = or i1 %alias_img, %alias_ref
  %bad_dst = and i1 %want_eimg, %alias
  br i1 %bad_dst, label %chk_fv, label %validate
validate:
  %img_valid_code = call i32 @lml_img_validate(ptr %img)
  %img_valid = icmp ne i32 %img_valid_code, 0
  %img_bad = xor i1 %img_valid, true
  %ref_valid_code = call i32 @lml_img_validate(ptr %ref)
  %ref_valid = icmp ne i32 %ref_valid_code, 0
  %ref_bad = xor i1 %ref_valid, true
  %m_lo = icmp slt i32 %metric, 0
  %m_hi = icmp sgt i32 %metric, 2
  %b0 = or i1 %img_bad, %ref_bad
  %b1 = or i1 %m_lo, %m_hi
  %bad_in = or i1 %b0, %b1
  br i1 %bad_in, label %fail, label %load_meta

load_meta:
  call void @llvm.memset.p0.i8.i64(ptr %sums, i8 0, i64 512, i1 false)
  %p0 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %w = load i32, ptr %p0, align 4
  %h = load i32, ptr %p1, align 4
  %ch = load i32, ptr %p2, align 4

  %r0 = getelementptr %struct.LmlImage, ptr %ref, i64 0, i32 0
  %r1 = getelementptr %struct.LmlImage, ptr %ref, i64 0, i32 1
  %r2 = getelementptr %struct.LmlImage, ptr %ref, i64 0, i32 2
  %rw = load i32, ptr %r0, align 4
  %rh = load i32, ptr %r1, align 4
  %rch = load i32, ptr %r2, align 4

  %ch_ok = icmp sle i32 %ch, 64
  %eq_w = icmp eq i32 %w, %rw
  %eq_h = icmp eq i32 %h, %rh
  %eq_c = icmp eq i32 %ch, %rch
  %same_size = and i1 %eq_w, %eq_h
  %channels = and i1 %eq_c, %ch_ok
  %dims_ok = and i1 %same_size, %channels
  br i1 %dims_ok, label %chk_ei, label %fail

chk_ei:
  br i1 %want_eimg, label %init_ei, label %yloop
init_ei:
  %eok = call i32 @lml_img_init(ptr %out_err_img, i32 %w, i32 %h, i32 %ch, i32 2, i32 0)
  %egood = icmp ne i32 %eok, 0
  br i1 %egood, label %yloop, label %fail

yloop:
  %y = phi i32 [ 0, %chk_ei ], [ 0, %init_ei ], [ %y1, %ynext ]
  %ydone = icmp sge i32 %y, %h
  br i1 %ydone, label %fin, label %xloop
xloop:
  %x = phi i32 [ 0, %yloop ], [ %x1, %xnext ]
  %xdone = icmp sge i32 %x, %w
  br i1 %xdone, label %ynext, label %cloop
cloop:
  %c = phi i32 [ 0, %xloop ], [ %c1, %cnext ]
  %v = call float @lml_img_get_channel(ptr %img, i32 %x, i32 %y, i32 %c, i32 1)
  %vr = call float @lml_img_get_channel(ptr %ref, i32 %x, i32 %y, i32 %c, i32 1)
  %vd = fpext float %v to double
  %vrd = fpext float %vr to double
  %diff = fsub double %vd, %vrd
  %is_mae = icmp eq i32 %metric, 0
  br i1 %is_mae, label %do_mae, label %chk_mse
do_mae:
  %e_mae = call double @llvm.fabs.f64(double %diff)
  br label %acc_err
chk_mse:
  %sq = fmul double %diff, %diff
  %is_mse = icmp eq i32 %metric, 1
  br i1 %is_mse, label %acc_err, label %do_mrse
do_mrse:
  %den0 = fadd double %vrd, f0x3F847AE147AE147B ; vr + 0.01
  %den = fmul double %den0, %den0
  %e_mrse = fdiv double %sq, %den
  br label %acc_err

acc_err:
  %err = phi double [ %e_mae, %do_mae ], [ %sq, %chk_mse ], [ %e_mrse, %do_mrse ]
  %aerr = call double @llvm.fabs.f64(double %err)
  %finite = fcmp olt double %aerr, f0x7FF0000000000000
  br i1 %finite, label %add_it, label %invalid_err
invalid_err:
  br i1 %want_eimg, label %free_err, label %chk_fv
free_err:
  call void @lml_img_free(ptr %out_err_img)
  br label %chk_fv
add_it:
  %c64 = sext i32 %c to i64
  %sp = getelementptr [64 x double], ptr %sums, i64 0, i64 %c64
  %cur = load double, ptr %sp, align 8
  %nxt = fadd double %cur, %err
  store double %nxt, ptr %sp, align 8
  br i1 %want_eimg, label %st_eimg, label %cnext
st_eimg:
  %ef = fptrunc double %err to float
  call void @lml_img_set_channel(ptr %out_err_img, i32 %x, i32 %y, i32 %c, float %ef)
  br label %cnext
cnext:
  %c1 = add i32 %c, 1
  %cmore = icmp slt i32 %c1, %ch
  br i1 %cmore, label %cloop, label %xnext
xnext:
  %x1 = add i32 %x, 1
  br label %xloop
ynext:
  %y1 = add i32 %y, 1
  br label %yloop

fin:
  %w64 = sext i32 %w to i64
  %h64 = sext i32 %h to i64
  %wh64 = mul i64 %w64, %h64
  %whd = sitofp i64 %wh64 to double
  br label %rloop
rloop:
  %rc = phi i32 [ 0, %fin ], [ %rc1, %rloop ]
  %rtot = phi double [ 0.0, %fin ], [ %rtot1, %rloop ]
  %rc64 = sext i32 %rc to i64
  %rsp = getelementptr [64 x double], ptr %sums, i64 0, i64 %rc64
  %rsum = load double, ptr %rsp, align 8
  %rd = fdiv double %rsum, %whd
  %rtot1 = fadd double %rtot, %rd
  %rc1 = add i32 %rc, 1
  %rmore = icmp slt i32 %rc1, %ch
  br i1 %rmore, label %rloop, label %ret_done
ret_done:
  %chd = sitofp i32 %ch to double
  %mean = fdiv double %rtot1, %chd
  %avg = fptrunc double %mean to float
  %has_v = icmp ne ptr %out_val, null
  br i1 %has_v, label %st_v, label %ret_ok
st_v:
  store float %avg, ptr %out_val, align 4
  br label %ret_ok
ret_ok:
  ret i32 1

fail:
  br i1 %want_eimg, label %z_ei, label %chk_fv
z_ei:
  call void @llvm.memset.p0.i8.i64(ptr %out_err_img, i8 0, i64 40, i1 false)
  br label %chk_fv
chk_fv:
  %has_fv = icmp ne ptr %out_val, null
  br i1 %has_fv, label %st_fv, label %ret_fail
st_fv:
  store float 0.0, ptr %out_val, align 4
  br label %ret_fail
ret_fail:
  ret i32 0
}

; ============================================================================
; ACES Filmic Tone Mapping (Narkowicz 2015)
; ============================================================================

; API: Apply the fitted filmic scalar curve, not a complete ACES color transform.
define dso_local float @lml_aces_filmic_fit(float %x) nounwind memory(none) {
entry:
  %le0 = fcmp ule float %x, 0.0
  br i1 %le0, label %ret0, label %chk_hi
ret0:
  ret float 0.0
chk_hi:
  %ge_hi = fcmp oge float %x, 1024.0
  br i1 %ge_hi, label %ret1, label %calc
ret1:
  ret float 1.0
calc:
  %axb = call float @llvm.fmuladd.f32(float f0x4020A3D7, float %x, float f0x3CF5C28F) ; 2.51*x + 0.03
  %num = fmul float %x, %axb
  %cxd = call float @llvm.fmuladd.f32(float f0x401B851F, float %x, float f0x3F170A3D) ; 2.43*x + 0.59
  %den = call float @llvm.fmuladd.f32(float %x, float %cxd, float f0x3E0F5C29)              ; x*(2.43*x+0.59)+0.14
  %q = fdiv float %num, %den
  %r = call float @lml_fclamp(float %q, float 0.0, float 1.0)
  ret float %r
}

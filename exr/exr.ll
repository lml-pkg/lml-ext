; lml-ext/exr (exr.ll) -- Zero-CRT pure LLVM IR OpenEXR 2.0 scanline decoder & encoder.
; Decoder: NO_COMPRESSION (0), RLE (1), ZIPS (2), ZIP (3), plus extended codecs
;          (PIZ/PXR24/DWAA/DWAB) & tiled/multipart via exr_dwa.ll; HALF/FLOAT/UINT channels;
;          canonical RGB/RGBA/Y or arbitrary 1..64 channel mapping; optional parallel hooks.
; Encoder: OpenEXR 2.0 NO_COMPRESSION (0) / ZIPS (2) / ZIP (3) Float/Half writer with
;          checked 64-bit growable buffer and full 1..64 channel support.

%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }
%struct.ExrBuf = type { ptr, i64, i64 }
%struct.LmlExrChannelDesc = type { ptr, i32, i32 }
%struct.ExrDecCtx = type {
  ptr, i64, i64, i64,
  i64, i64, i64, i64,
  i64, i64, i64,
  i32, i32, i32, i32, i32,
  ptr, ptr, ptr, ptr, ptr,
  ptr
}

declare ptr @lml_alloc_zero(i64)
declare ptr @lml_realloc(ptr, i64)
declare void @lml_free(ptr)
declare i32 @lml_str_eq(ptr, ptr)
declare i32 @lml_str_len(ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1)

declare i32 @lml_zlib_decompress(ptr, i64, ptr, i64, ptr)
declare i32 @lml_zlib_compress(ptr, i64, ptr, i64, ptr)
declare float @lml_half_to_f32(i16)
declare i16 @lml_f32_to_half(float)
declare i32 @lml_img_init(ptr, i32, i32, i32, i32, i32)
declare void @lml_img_free(ptr)
declare float @lml_img_get_channel(ptr, i32, i32, i32, i32)
declare i32 @lml_exr_lines_per_block(i32)
declare i32 @lml_exr_decompress_block(i32, ptr, i64, ptr, i64, ptr, i32, i32, i32)
declare i32 @lml_exr_decode_raw(ptr, i64, ptr, ptr, ptr, ptr, ptr)

@s_channels = private unnamed_addr constant [9 x i8] c"channels\00", align 1
@s_chlist = private unnamed_addr constant [7 x i8] c"chlist\00", align 1
@s_compression = private unnamed_addr constant [12 x i8] c"compression\00", align 1
@s_dataWindow = private unnamed_addr constant [11 x i8] c"dataWindow\00", align 1
@s_displayWindow = private unnamed_addr constant [14 x i8] c"displayWindow\00", align 1
@s_box2i = private unnamed_addr constant [6 x i8] c"box2i\00", align 1
@s_lineOrder = private unnamed_addr constant [10 x i8] c"lineOrder\00", align 1
@s_par = private unnamed_addr constant [17 x i8] c"pixelAspectRatio\00", align 1
@s_float = private unnamed_addr constant [6 x i8] c"float\00", align 1
@s_swc = private unnamed_addr constant [19 x i8] c"screenWindowCenter\00", align 1
@s_v2f = private unnamed_addr constant [4 x i8] c"v2f\00", align 1
@s_sww = private unnamed_addr constant [18 x i8] c"screenWindowWidth\00", align 1
@s_rts = private unnamed_addr constant [18 x i8] c"renderTimeSeconds\00", align 1

; Optional parallel execution hooks (set via @lml_exr_set_parallel_hooks; null = sequential)
@g_exr_parallel_for = internal global ptr null, align 8
@g_exr_num_threads = internal global ptr null, align 8
@g_exr_yield = internal global ptr null, align 8

define dso_local void @lml_exr_set_parallel_hooks(ptr %parallel_for_fn, ptr %num_threads_fn, ptr %yield_fn) nounwind {
entry:
  store atomic ptr %parallel_for_fn, ptr @g_exr_parallel_for release, align 8
  store atomic ptr %num_threads_fn, ptr @g_exr_num_threads release, align 8
  store atomic ptr %yield_fn, ptr @g_exr_yield release, align 8
  ret void
}

define dso_local void @lml_exr_yield() nounwind {
entry:
  %yfn = load atomic ptr, ptr @g_exr_yield acquire, align 8
  %has = icmp ne ptr %yfn, null
  br i1 %has, label %do_yield, label %do_spin
do_yield:
  call void %yfn()
  ret void
do_spin:
  fence seq_cst
  ret void
}

; Atomic bit-pattern of float renderTimeSeconds (-1.0f = 0xBF800000 = -1082130432)
@g_exr_render_time = internal global i32 -1082130432, align 4

define dso_local void @lml_exr_set_render_time(float %sec) nounwind {
entry:
  %bits = bitcast float %sec to i32
  store atomic i32 %bits, ptr @g_exr_render_time monotonic, align 4
  ret void
}

; ============================================================================
; Checked 64-bit Growable Byte Buffer (No 128 MiB Cap)
; ============================================================================

define internal void @exr_eb_init(ptr %eb) nounwind {
entry:
  %p0 = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 0
  %p1 = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 1
  %p2 = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 2
  store ptr null, ptr %p0, align 8
  store i64 0, ptr %p1, align 8
  store i64 0, ptr %p2, align 8
  ret void
}

define internal void @exr_eb_free(ptr %eb) nounwind {
entry:
  %p0 = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 0
  %d = load ptr, ptr %p0, align 8
  call void @lml_free(ptr %d)
  call void @exr_eb_init(ptr %eb)
  ret void
}

define internal i32 @exr_eb_reserve(ptr %eb, i64 %add) nounwind {
entry:
  %neg = icmp slt i64 %add, 0
  br i1 %neg, label %fail, label %chk
chk:
  %p0 = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 0
  %p1 = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 1
  %p2 = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 2
  %len = load i64, ptr %p1, align 8
  %cap = load i64, ptr %p2, align 8
  ; Guard len + add against signed i64 overflow (cap at 2^62)
  %max_add = sub i64 4611686018427387904, %len
  %ovf = icmp sgt i64 %add, %max_add
  br i1 %ovf, label %fail, label %calc
calc:
  %need = add i64 %len, %add
  %fits = icmp sle i64 %need, %cap
  br i1 %fits, label %ok, label %grow
grow:
  %cap0 = icmp sle i64 %cap, 0
  %start_c = select i1 %cap0, i64 1024, i64 %cap
  br label %gloop
gloop:
  %nc = phi i64 [ %start_c, %grow ], [ %nc2, %gloop ]
  %enough = icmp sge i64 %nc, %need
  %nc2 = shl i64 %nc, 1
  br i1 %enough, label %do_realloc, label %gloop
do_realloc:
  %old = load ptr, ptr %p0, align 8
  %newp = call ptr @lml_realloc(ptr %old, i64 %nc)
  %is_null = icmp eq ptr %newp, null
  br i1 %is_null, label %fail, label %store_new
store_new:
  store ptr %newp, ptr %p0, align 8
  store i64 %nc, ptr %p2, align 8
  br label %ok
ok:
  ret i32 1
fail:
  ret i32 0
}

define internal i32 @exr_eb_push_bytes(ptr %eb, ptr %src, i64 %n) nounwind {
entry:
  %neg = icmp slt i64 %n, 0
  br i1 %neg, label %fail, label %chk0
chk0:
  %is0 = icmp eq i64 %n, 0
  br i1 %is0, label %ok, label %chk_src
chk_src:
  %snull = icmp eq ptr %src, null
  br i1 %snull, label %fail, label %res
res:
  %rok = call i32 @exr_eb_reserve(ptr %eb, i64 %n)
  %rb = icmp ne i32 %rok, 0
  br i1 %rb, label %cpy, label %fail
cpy:
  %p0 = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 0
  %p1 = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 1
  %data = load ptr, ptr %p0, align 8
  %len = load i64, ptr %p1, align 8
  %dst = getelementptr i8, ptr %data, i64 %len
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 %n, i1 false)
  %len1 = add i64 %len, %n
  store i64 %len1, ptr %p1, align 8
  br label %ok
ok:
  ret i32 1
fail:
  ret i32 0
}

define internal i32 @exr_eb_push_u8(ptr %eb, i8 %v) nounwind {
entry:
  %rok = call i32 @exr_eb_reserve(ptr %eb, i64 1)
  %rb = icmp ne i32 %rok, 0
  br i1 %rb, label %wr, label %fail
wr:
  %p0 = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 0
  %p1 = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 1
  %data = load ptr, ptr %p0, align 8
  %len = load i64, ptr %p1, align 8
  %dst = getelementptr i8, ptr %data, i64 %len
  store i8 %v, ptr %dst, align 1
  %len1 = add i64 %len, 1
  store i64 %len1, ptr %p1, align 8
  ret i32 1
fail:
  ret i32 0
}

define internal i32 @exr_eb_push_zeros(ptr %eb, i64 %n) nounwind {
entry:
  %neg = icmp slt i64 %n, 0
  br i1 %neg, label %fail, label %chk0
chk0:
  %is0 = icmp eq i64 %n, 0
  br i1 %is0, label %ok, label %res
res:
  %rok = call i32 @exr_eb_reserve(ptr %eb, i64 %n)
  %rb = icmp ne i32 %rok, 0
  br i1 %rb, label %wr, label %fail
wr:
  %p0 = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 0
  %p1 = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 1
  %data = load ptr, ptr %p0, align 8
  %len = load i64, ptr %p1, align 8
  %dst = getelementptr i8, ptr %data, i64 %len
  call void @llvm.memset.p0.i8.i64(ptr %dst, i8 0, i64 %n, i1 false)
  %len1 = add i64 %len, %n
  store i64 %len1, ptr %p1, align 8
  br label %ok
ok:
  ret i32 1
fail:
  ret i32 0
}

; ============================================================================
; OpenEXR Predictor & Byte Re-interleave / De-interleave + RLE
; ============================================================================

; Undo OpenEXR delta predictor in-place + re-interleave tmp -> dst
define internal void @exr_reconstruct(ptr %tmp, ptr %dst, i64 %n) nounwind {
entry:
  %gt1 = icmp sgt i64 %n, 1
  br i1 %gt1, label %pred_loop, label %reinterleave
pred_loop:
  %i = phi i64 [ 1, %entry ], [ %i1, %pred_loop ]
  %im1 = sub i64 %i, 1
  %pm = getelementptr i8, ptr %tmp, i64 %im1
  %pc = getelementptr i8, ptr %tmp, i64 %i
  %a8 = load i8, ptr %pm, align 1
  %b8 = load i8, ptr %pc, align 1
  %a = zext i8 %a8 to i32
  %b = zext i8 %b8 to i32
  %s0 = add i32 %a, %b
  %s1 = sub i32 %s0, 128
  %sb = trunc i32 %s1 to i8
  store i8 %sb, ptr %pc, align 1
  %i1 = add i64 %i, 1
  %more = icmp slt i64 %i1, %n
  br i1 %more, label %pred_loop, label %reinterleave
reinterleave:
  %np1 = add i64 %n, 1
  %half = lshr i64 %np1, 1
  br label %r_loop
r_loop:
  %di = phi i64 [ 0, %reinterleave ], [ %di2, %r_next ]
  %t1 = phi i64 [ 0, %reinterleave ], [ %t1_n, %r_next ]
  %t2 = phi i64 [ %half, %reinterleave ], [ %t2_n, %r_next ]
  %done = icmp sge i64 %di, %n
  br i1 %done, label %fin, label %even
even:
  %p1 = getelementptr i8, ptr %tmp, i64 %t1
  %v1 = load i8, ptr %p1, align 1
  %dp0 = getelementptr i8, ptr %dst, i64 %di
  store i8 %v1, ptr %dp0, align 1
  %di1 = add i64 %di, 1
  %t1_n = add i64 %t1, 1
  %has_odd = icmp slt i64 %di1, %n
  br i1 %has_odd, label %odd, label %fin
odd:
  %p2 = getelementptr i8, ptr %tmp, i64 %t2
  %v2 = load i8, ptr %p2, align 1
  %dp1 = getelementptr i8, ptr %dst, i64 %di1
  store i8 %v2, ptr %dp1, align 1
  %t2_n = add i64 %t2, 1
  %di2 = add i64 %di, 2
  br label %r_next
r_next:
  br label %r_loop
fin:
  ret void
}

; Forward OpenEXR byte de-interleave src -> tmp + delta predictor in-place
define internal void @exr_predict_encode(ptr %src, ptr %tmp, i64 %n) nounwind {
entry:
  %np1 = add i64 %n, 1
  %half = lshr i64 %np1, 1
  br label %de_loop
de_loop:
  %si = phi i64 [ 0, %entry ], [ %si2, %de_next ]
  %t1 = phi i64 [ 0, %entry ], [ %t1_n, %de_next ]
  %t2 = phi i64 [ %half, %entry ], [ %t2_n, %de_next ]
  %done = icmp sge i64 %si, %n
  br i1 %done, label %pred_init, label %de_even
de_even:
  %sp0 = getelementptr i8, ptr %src, i64 %si
  %v0 = load i8, ptr %sp0, align 1
  %dp1 = getelementptr i8, ptr %tmp, i64 %t1
  store i8 %v0, ptr %dp1, align 1
  %si1 = add i64 %si, 1
  %t1_n = add i64 %t1, 1
  %has_o = icmp slt i64 %si1, %n
  br i1 %has_o, label %de_odd, label %pred_init
de_odd:
  %sp1 = getelementptr i8, ptr %src, i64 %si1
  %v1 = load i8, ptr %sp1, align 1
  %dp2 = getelementptr i8, ptr %tmp, i64 %t2
  store i8 %v1, ptr %dp2, align 1
  %t2_n = add i64 %t2, 1
  %si2 = add i64 %si, 2
  br label %de_next
de_next:
  br label %de_loop

pred_init:
  %gt1 = icmp sgt i64 %n, 1
  br i1 %gt1, label %p_start, label %fin
p_start:
  %nm1 = sub i64 %n, 1
  br label %p_loop
p_loop:
  %i = phi i64 [ %nm1, %p_start ], [ %im1, %p_loop ]
  %im1 = sub i64 %i, 1
  %pc = getelementptr i8, ptr %tmp, i64 %i
  %pm = getelementptr i8, ptr %tmp, i64 %im1
  %c8 = load i8, ptr %pc, align 1
  %p8 = load i8, ptr %pm, align 1
  %c32 = zext i8 %c8 to i32
  %p32 = zext i8 %p8 to i32
  %d0 = sub i32 %c32, %p32
  %d1 = add i32 %d0, 384 ; +128 + 256
  %db = trunc i32 %d1 to i8
  store i8 %db, ptr %pc, align 1
  %more = icmp sgt i64 %im1, 0
  br i1 %more, label %p_loop, label %fin
fin:
  ret void
}

define internal i32 @exr_rle_decompress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_cap) nounwind {
entry:
  br label %loop
loop:
  %sp = phi i64 [ 0, %entry ], [ %sp_n, %next ]
  %dp = phi i64 [ 0, %entry ], [ %dp_n, %next ]
  %done = icmp sge i64 %sp, %src_len
  br i1 %done, label %ok, label %read_cnt
read_cnt:
  %cp = getelementptr i8, ptr %src, i64 %sp
  %c8 = load i8, ptr %cp, align 1
  %c = sext i8 %c8 to i64
  %sp1 = add i64 %sp, 1
  %is_lit = icmp slt i64 %c, 0
  br i1 %is_lit, label %do_lit, label %do_run
do_lit:
  %cnt_l = sub i64 0, %c
  %sp_l = add i64 %sp1, %cnt_l
  %dp_l = add i64 %dp, %cnt_l
  %ok_l0 = icmp sle i64 %sp_l, %src_len
  %ok_l1 = icmp sle i64 %dp_l, %dst_cap
  %ok_l = and i1 %ok_l0, %ok_l1
  br i1 %ok_l, label %cpy_l, label %fail
cpy_l:
  %src_p = getelementptr i8, ptr %src, i64 %sp1
  %dst_p = getelementptr i8, ptr %dst, i64 %dp
  call void @llvm.memcpy.p0.p0.i64(ptr %dst_p, ptr %src_p, i64 %cnt_l, i1 false)
  br label %next
do_run:
  %cnt_r = add i64 %c, 1
  %dp_r = add i64 %dp, %cnt_r
  %ok_r0 = icmp slt i64 %sp1, %src_len
  %ok_r1 = icmp sle i64 %dp_r, %dst_cap
  %ok_r = and i1 %ok_r0, %ok_r1
  br i1 %ok_r, label %fill_r, label %fail
fill_r:
  %vp = getelementptr i8, ptr %src, i64 %sp1
  %v = load i8, ptr %vp, align 1
  %sp_r = add i64 %sp1, 1
  br label %r_loop
r_loop:
  %k = phi i64 [ 0, %fill_r ], [ %k1, %r_loop ]
  %doff = add i64 %dp, %k
  %rdp = getelementptr i8, ptr %dst, i64 %doff
  store i8 %v, ptr %rdp, align 1
  %k1 = add i64 %k, 1
  %rmore = icmp slt i64 %k1, %cnt_r
  br i1 %rmore, label %r_loop, label %next
next:
  %sp_n = phi i64 [ %sp_l, %cpy_l ], [ %sp_r, %r_loop ]
  %dp_n = phi i64 [ %dp_l, %cpy_l ], [ %dp_r, %r_loop ]
  br label %loop
ok:
  ; Require exact uncompressed byte count (no trailing garbage or stale chunk leakage)
  %exact = icmp eq i64 %dp, %dst_cap
  %res = zext i1 %exact to i32
  ret i32 %res
fail:
  ret i32 0
}

; Map EXR channel name to canonical RGB/RGBA slot: R->0, G->1, B->2, A->3, else -1
define internal i32 @map_exr_channel(ptr %name) nounwind memory(read) {
entry:
  %c0 = load i8, ptr %name, align 1
  %p1 = getelementptr i8, ptr %name, i64 1
  %c1 = load i8, ptr %p1, align 1
  %is1 = icmp eq i8 %c1, 0
  br i1 %is1, label %chk_ch, label %ret_neg
chk_ch:
  %isR = icmp eq i8 %c0, 82
  %isG = icmp eq i8 %c0, 71
  %isB = icmp eq i8 %c0, 66
  %isA = icmp eq i8 %c0, 65
  %v1 = select i1 %isA, i32 3, i32 -1
  %v2 = select i1 %isB, i32 2, i32 %v1
  %v3 = select i1 %isG, i32 1, i32 %v2
  %v4 = select i1 %isR, i32 0, i32 %v3
  ret i32 %v4
ret_neg:
  ret i32 -1
}

; Bounded C-string length within [pos, end), returning -1 if no NUL terminator
define internal i64 @exr_strnlen(ptr %buf, i64 %pos, i64 %end) nounwind memory(read) {
entry:
  br label %loop
loop:
  %p = phi i64 [ %pos, %entry ], [ %p1, %step ]
  %inb = icmp slt i64 %p, %end
  br i1 %inb, label %chk, label %not_found
chk:
  %ptr = getelementptr i8, ptr %buf, i64 %p
  %c = load i8, ptr %ptr, align 1
  %z = icmp eq i8 %c, 0
  br i1 %z, label %found, label %step
step:
  %p1 = add i64 %p, 1
  br label %loop
found:
  %slen = sub i64 %p, %pos
  ret i64 %slen
not_found:
  ret i64 -1
}

; Scan part-0 channels attribute to build canonical RGB/RGBA remapping for tiled/multipart EXR
define internal void @exr_scan_part0_chmap(ptr %buf, i64 %len, ptr %ch_dst, i32 %n_ch_expected) nounwind {
entry:
  %tmp_dst = alloca [64 x i32], align 4
  br label %init_loop
init_loop:
  %ii = phi i32 [ 0, %entry ], [ %ii1, %init_step ]
  %idone = icmp sge i32 %ii, %n_ch_expected
  br i1 %idone, label %hdr_scan, label %init_step
init_step:
  %ii64 = sext i32 %ii to i64
  %idp = getelementptr i32, ptr %ch_dst, i64 %ii64
  store i32 %ii, ptr %idp, align 4
  %ii1 = add i32 %ii, 1
  br label %init_loop

hdr_scan:
  br label %aloop
aloop:
  %pos = phi i64 [ 8, %hdr_scan ], [ %next_pos, %anext ]
  %inb = icmp slt i64 %pos, %len
  br i1 %inb, label %achk, label %done
achk:
  %np = getelementptr i8, ptr %buf, i64 %pos
  %b0 = load i8, ptr %np, align 1
  %hend = icmp eq i8 %b0, 0
  br i1 %hend, label %done, label %aread
aread:
  %nl = call i64 @exr_strnlen(ptr %buf, i64 %pos, i64 %len)
  %nok = icmp sge i64 %nl, 0
  br i1 %nok, label %atype, label %done
atype:
  %to0 = add i64 %pos, %nl
  %to = add i64 %to0, 1
  %tl = call i64 @exr_strnlen(ptr %buf, i64 %to, i64 %len)
  %tok = icmp sge i64 %tl, 0
  br i1 %tok, label %asz_b, label %done
asz_b:
  %so0 = add i64 %to, %tl
  %so = add i64 %so0, 1
  %vo = add i64 %so, 4
  %fs = icmp sle i64 %vo, %len
  br i1 %fs, label %asz_ld, label %done
asz_ld:
  %sp = getelementptr i8, ptr %buf, i64 %so
  %sz32 = load i32, ptr %sp, align 1
  %asz = sext i32 %sz32 to i64
  %sznn = icmp sge i64 %asz, 0
  %rem_v = sub i64 %len, %vo
  %fv0 = icmp sle i64 %asz, %rem_v
  %fv = and i1 %sznn, %fv0
  %next_pos = add i64 %vo, %asz
  br i1 %fv, label %achk_ch, label %done
achk_ch:
  %isch = call i32 @lml_str_eq(ptr %np, ptr @s_channels)
  %tp_a = getelementptr i8, ptr %buf, i64 %to
  %ist_ch = call i32 @lml_str_eq(ptr %tp_a, ptr @s_chlist)
  %bch0 = icmp ne i32 %isch, 0
  %bch1 = icmp ne i32 %ist_ch, 0
  %bch = and i1 %bch0, %bch1
  br i1 %bch, label %do_ch, label %anext
anext:
  br label %aloop

do_ch:
  %vp = getelementptr i8, ptr %buf, i64 %vo
  br label %cloop
cloop:
  %cp = phi i64 [ 0, %do_ch ], [ %cp_n, %cstep ]
  %ci = phi i32 [ 0, %do_ch ], [ %ci1, %cstep ]
  %rm = phi i32 [ 0, %do_ch ], [ %rm_n, %cstep ]
  %ho = phi i32 [ 0, %do_ch ], [ %ho_n, %cstep ]
  %cinb = icmp slt i64 %cp, %asz
  br i1 %cinb, label %cchk, label %cfin
cchk:
  %cnp = getelementptr i8, ptr %vp, i64 %cp
  %cb0 = load i8, ptr %cnp, align 1
  %cd = icmp eq i8 %cb0, 0
  br i1 %cd, label %cfin, label %crd
crd:
  %cnl = call i64 @exr_strnlen(ptr %vp, i64 %cp, i64 %asz)
  %cnok = icmp sge i64 %cnl, 0
  %pto0 = add i64 %cp, %cnl
  %pto = add i64 %pto0, 1
  %cp_n = add i64 %pto, 16
  %cfit = icmp sle i64 %cp_n, %asz
  %csl = icmp slt i32 %ci, 64
  %cv0 = and i1 %cnok, %cfit
  %cv = and i1 %cv0, %csl
  br i1 %cv, label %cstep, label %done
cstep:
  %dx = call i32 @map_exr_channel(ptr %cnp)
  %isstd = icmp sge i32 %dx, 0
  %sh = select i1 %isstd, i32 %dx, i32 0
  %braw = shl i32 1, %sh
  %bit = select i1 %isstd, i32 %braw, i32 0
  %dup = and i32 %rm, %bit
  %isdup = icmp ne i32 %dup, 0
  %notstd = xor i1 %isstd, true
  %badstd = or i1 %notstd, %isdup
  %hob = zext i1 %badstd to i32
  %ho_n = or i32 %ho, %hob
  %rm_n = or i32 %rm, %bit
  %ci64 = sext i32 %ci to i64
  %tdp = getelementptr [64 x i32], ptr %tmp_dst, i64 0, i64 %ci64
  store i32 %dx, ptr %tdp, align 4
  %ci1 = add i32 %ci, 1
  br label %cloop

cfin:
  %eq_n = icmp eq i32 %ci, %n_ch_expected
  %no_o = icmp eq i32 %ho, 0
  %c3 = icmp eq i32 %ci, 3
  %m7 = icmp eq i32 %rm, 7
  %ergb = and i1 %c3, %m7
  %c4 = icmp eq i32 %ci, 4
  %m15 = icmp eq i32 %rm, 15
  %ergba = and i1 %c4, %m15
  %estd = or i1 %ergb, %ergba
  %ok0 = and i1 %eq_n, %no_o
  %use_m = and i1 %ok0, %estd
  br i1 %use_m, label %cp_map, label %done
cp_map:
  br label %cploop
cploop:
  %mi = phi i32 [ 0, %cp_map ], [ %mi1, %cploop ]
  %mi64 = sext i32 %mi to i64
  %sp_m = getelementptr [64 x i32], ptr %tmp_dst, i64 0, i64 %mi64
  %dp_m = getelementptr i32, ptr %ch_dst, i64 %mi64
  %mv = load i32, ptr %sp_m, align 4
  store i32 %mv, ptr %dp_m, align 4
  %mi1 = add i32 %mi, 1
  %mm = icmp slt i32 %mi1, %ci
  br i1 %mm, label %cploop, label %done

done:
  ret void
}

; ============================================================================
; OpenEXR 2.0 Decoder (Scanline + Tiled + Multipart; NONE/RLE/ZIPS/ZIP/PIZ/PXR24/DWAA/DWAB)
; ============================================================================

; Parallel/serial scanline chunk decoder worker
define internal void @exr_decode_chunk_range(i64 %c0, i64 %c1, i32 %tid, ptr %vctx) nounwind {
entry:
  %stk_tmp = alloca [131072 x i8], align 16
  %stk_raw = alloca [131072 x i8], align 16
  %zlen = alloca i64, align 8

  %p0 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 0
  %p1 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 1
  %p2 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 2
  %p3 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 3
  %p4 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 4
  %p5 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 5
  %p6 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 6
  %p7 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 7
  %p8 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 8
  %p9 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 9
  %p10 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 10
  %p11 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 11
  %p12 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 12
  %p13 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 13
  %p14 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 14
  %p15 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 15
  %p16 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 16
  %p17 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 17
  %p18 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 18
  %p19 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 19
  %p20 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 20
  %p21 = getelementptr %struct.ExrDecCtx, ptr %vctx, i64 0, i32 21

  %buf = load ptr, ptr %p0, align 8
  %len = load i64, ptr %p1, align 8
  %otbl_off = load i64, ptr %p2, align 8
  %otbl_end = load i64, ptr %p3, align 8
  %w64 = load i64, ptr %p4, align 8
  %h64 = load i64, ptr %p5, align 8
  %ymin64 = load i64, ptr %p6, align 8
  %lpb64 = load i64, ptr %p7, align 8
  %row_bytes = load i64, ptr %p8, align 8
  %max_blk_bytes = load i64, ptr %p9, align 8
  %och64 = load i64, ptr %p10, align 8
  %w = load i32, ptr %p11, align 4
  %comp = load i32, ptr %p12, align 4
  %n_ch = load i32, ptr %p13, align 4
  %out_ch = load i32, ptr %p14, align 4
  %use_fl_i = load i32, ptr %p15, align 4
  %use_fl = icmp ne i32 %use_fl_i, 0
  %dst_pix = load ptr, ptr %p16, align 8
  %ch_types = load ptr, ptr %p17, align 8
  %ch_dst = load ptr, ptr %p18, align 8
  %ch_bps = load ptr, ptr %p19, align 8
  %ch_descs = load ptr, ptr %p20, align 8
  %err_flag = load ptr, ptr %p21, align 8

  %use_stk = icmp sle i64 %max_blk_bytes, 131072
  br i1 %use_stk, label %chunk_prep, label %alloc_heap

alloc_heap:
  %h_tmp = call ptr @lml_alloc_zero(i64 %max_blk_bytes)
  %h_raw = call ptr @lml_alloc_zero(i64 %max_blk_bytes)
  %ht_n = icmp eq ptr %h_tmp, null
  %hr_n = icmp eq ptr %h_raw, null
  %ha_n = or i1 %ht_n, %hr_n
  br i1 %ha_n, label %alloc_fail, label %chunk_prep

alloc_fail:
  call void @lml_free(ptr %h_tmp)
  call void @lml_free(ptr %h_raw)
  store atomic i32 1, ptr %err_flag release, align 4
  ret void

chunk_prep:
  %tmp_buf = phi ptr [ %stk_tmp, %entry ], [ %h_tmp, %alloc_heap ]
  %raw_buf = phi ptr [ %stk_raw, %entry ], [ %h_raw, %alloc_heap ]
  br label %chunk_loop

chunk_loop:
  %ck64 = phi i64 [ %c0, %chunk_prep ], [ %ck64_1, %chunk_next ]
  %ck_done = icmp sge i64 %ck64, %c1
  br i1 %ck_done, label %cleanup, label %chk_abort

chk_abort:
  %ab = load atomic i32, ptr %err_flag monotonic, align 4
  %is_ab = icmp ne i32 %ab, 0
  br i1 %is_ab, label %cleanup, label %read_chunk

read_chunk:
  %ck_off8 = shl i64 %ck64, 3
  %op_off = add i64 %otbl_off, %ck_off8
  %op_p = getelementptr i8, ptr %buf, i64 %op_off
  %blk_off = load i64, ptr %op_p, align 1
  %bo_ge = icmp sge i64 %blk_off, %otbl_end
  %bo_le = icmp sle i64 %blk_off, %len
  %bo_in = and i1 %bo_ge, %bo_le
  br i1 %bo_in, label %chk_blk8, label %set_err
chk_blk8:
  %rem_h8 = sub i64 %len, %blk_off
  %fit_h = icmp sge i64 %rem_h8, 8
  br i1 %fit_h, label %parse_blk, label %set_err

parse_blk:
  %hdr_end = add i64 %blk_off, 8
  %yp = getelementptr i8, ptr %buf, i64 %blk_off
  %ps_off = add i64 %blk_off, 4
  %psp = getelementptr i8, ptr %buf, i64 %ps_off
  %y_coord = load i32, ptr %yp, align 1
  %psize32 = load i32, ptr %psp, align 1
  %psize = sext i32 %psize32 to i64
  %ps_nn = icmp sge i64 %psize, 0
  %rem_blk = sub i64 %len, %hdr_end
  %fit_b0 = icmp sle i64 %psize, %rem_blk
  %fit_b = and i1 %ps_nn, %fit_b0
  %blk_data = getelementptr i8, ptr %buf, i64 %hdr_end
  br i1 %fit_b, label %decomp_blk, label %set_err

decomp_blk:
  %yc64 = sext i32 %y_coord to i64
  %row0_64 = sub i64 %yc64, %ymin64
  %r0_ge0 = icmp sge i64 %row0_64, 0
  %r0_lth = icmp slt i64 %row0_64, %h64
  %r0_ok = and i1 %r0_ge0, %r0_lth
  br i1 %r0_ok, label %calc_blines, label %set_err
calc_blines:
  %row0 = trunc i64 %row0_64 to i32
  %rem_y64 = sub i64 %h64, %row0_64
  %gt_lpb = icmp sgt i64 %rem_y64, %lpb64
  %blines64 = select i1 %gt_lpb, i64 %lpb64, i64 %rem_y64
  %blines = trunc i64 %blines64 to i32
  %uncomp_sz = mul i64 %blines64, %row_bytes

  %is_raw0 = icmp eq i32 %comp, 0
  br i1 %is_raw0, label %blk_raw_chk, label %chk_raw_eq
chk_raw_eq:
  %is_raw1 = icmp eq i64 %psize, %uncomp_sz
  br i1 %is_raw1, label %blk_raw, label %chk_rle

blk_raw_chk:
  %raw_ok = icmp eq i64 %psize, %uncomp_sz
  br i1 %raw_ok, label %blk_raw, label %set_err
blk_raw:
  call void @llvm.memcpy.p0.p0.i64(ptr %raw_buf, ptr %blk_data, i64 %uncomp_sz, i1 false)
  br label %unpack_lines

chk_rle:
  %is_rle = icmp eq i32 %comp, 1
  br i1 %is_rle, label %blk_rle, label %chk_zip_ext

chk_zip_ext:
  %is_zips_b = icmp eq i32 %comp, 2
  %is_zip_b = icmp eq i32 %comp, 3
  %any_zip_b = or i1 %is_zips_b, %is_zip_b
  br i1 %any_zip_b, label %blk_zip, label %blk_ext

blk_ext:
  %eok = call i32 @lml_exr_decompress_block(i32 %comp, ptr %blk_data, i64 %psize, ptr %raw_buf, i64 %uncomp_sz, ptr %ch_descs, i32 %n_ch, i32 %w, i32 %blines)
  %e_good = icmp ne i32 %eok, 0
  br i1 %e_good, label %unpack_lines, label %set_err

blk_rle:
  %rok = call i32 @exr_rle_decompress(ptr %blk_data, i64 %psize, ptr %tmp_buf, i64 %uncomp_sz)
  %r_good = icmp ne i32 %rok, 0
  br i1 %r_good, label %do_recon, label %set_err

blk_zip:
  %zok = call i32 @lml_zlib_decompress(ptr %blk_data, i64 %psize, ptr %tmp_buf, i64 %uncomp_sz, ptr %zlen)
  %zl_dec = load i64, ptr %zlen, align 8
  %z_good0 = icmp ne i32 %zok, 0
  %z_good1 = icmp eq i64 %zl_dec, %uncomp_sz
  %z_good = and i1 %z_good0, %z_good1
  br i1 %z_good, label %do_recon, label %set_err

do_recon:
  call void @exr_reconstruct(ptr %tmp_buf, ptr %raw_buf, i64 %uncomp_sz)
  br label %unpack_lines

unpack_lines:
  br label %ly_loop
ly_loop:
  %ly = phi i32 [ 0, %unpack_lines ], [ %ly1, %ly_next ]
  %cur_off = phi i64 [ 0, %unpack_lines ], [ %off_after_ch, %ly_next ]
  %ly_done = icmp sge i32 %ly, %blines
  br i1 %ly_done, label %chunk_next, label %ch_loop

ch_loop:
  %chi = phi i32 [ 0, %ly_loop ], [ %chi1, %ch_next ]
  %coff = phi i64 [ %cur_off, %ly_loop ], [ %coff_n, %ch_next ]
  %ch_done = icmp sge i32 %chi, %n_ch
  br i1 %ch_done, label %ly_next, label %ch_body

ch_body:
  %chi64 = sext i32 %chi to i64
  %tp_p = getelementptr i32, ptr %ch_types, i64 %chi64
  %dp_p = getelementptr i32, ptr %ch_dst, i64 %chi64
  %bp_p = getelementptr i32, ptr %ch_bps, i64 %chi64
  %pt = load i32, ptr %tp_p, align 4
  %dc = load i32, ptr %dp_p, align 4
  %cbps = load i32, ptr %bp_p, align 4
  %cbps64 = sext i32 %cbps to i64
  %ch_stride = mul i64 %w64, %cbps64
  %coff_n = add i64 %coff, %ch_stride
  %valid_dc = icmp sge i32 %dc, 0
  %dc_in = icmp slt i32 %dc, %out_ch
  %do_copy = and i1 %valid_dc, %dc_in
  br i1 %do_copy, label %px_init, label %ch_next

px_init:
  %y_dst = add i32 %row0, %ly
  %y_dst64 = sext i32 %y_dst to i64
  %dc64 = sext i32 %dc to i64
  %row_base_px = mul i64 %y_dst64, %w64
  %row_base_ch = mul i64 %row_base_px, %och64
  %dst_row_ch = add i64 %row_base_ch, %dc64
  %src_ch = getelementptr i8, ptr %raw_buf, i64 %coff

  ; Hoisted fast paths for common FLOAT->FLOAT and HALF->HALF/FLOAT
  %pt_is_f = icmp eq i32 %pt, 2
  %fast_ff = and i1 %pt_is_f, %use_fl
  br i1 %fast_ff, label %px_ff_loop, label %chk_fast_hh

px_ff_loop:
  %xf = phi i64 [ 0, %px_init ], [ %xf1, %px_ff_loop ]
  %sp_f = getelementptr float, ptr %src_ch, i64 %xf
  %fv_f = load float, ptr %sp_f, align 1
  %x_och = mul i64 %xf, %och64
  %di_f = add i64 %dst_row_ch, %x_och
  %dp_f = getelementptr float, ptr %dst_pix, i64 %di_f
  store float %fv_f, ptr %dp_f, align 4
  %xf1 = add i64 %xf, 1
  %xf_more = icmp slt i64 %xf1, %w64
  br i1 %xf_more, label %px_ff_loop, label %ch_next

chk_fast_hh:
  %pt_is_h = icmp eq i32 %pt, 1
  %not_fl = xor i1 %use_fl, true
  %fast_hh = and i1 %pt_is_h, %not_fl
  br i1 %fast_hh, label %px_hh_loop, label %px_loop

px_hh_loop:
  %xh = phi i64 [ 0, %chk_fast_hh ], [ %xh1, %px_hh_loop ]
  %sp_h = getelementptr i16, ptr %src_ch, i64 %xh
  %hv_h = load i16, ptr %sp_h, align 1
  %xh_och = mul i64 %xh, %och64
  %di_h = add i64 %dst_row_ch, %xh_och
  %dp_h = getelementptr i16, ptr %dst_pix, i64 %di_h
  store i16 %hv_h, ptr %dp_h, align 2
  %xh1 = add i64 %xh, 1
  %xh_more = icmp slt i64 %xh1, %w64
  br i1 %xh_more, label %px_hh_loop, label %ch_next

px_loop:
  %x = phi i64 [ 0, %chk_fast_hh ], [ %x1, %px_next ]
  %x_done = icmp sge i64 %x, %w64
  br i1 %x_done, label %ch_next, label %px_val

px_val:
  %is_pt_h = icmp eq i32 %pt, 1
  br i1 %is_pt_h, label %ld_h, label %chk_pt_u
chk_pt_u:
  %is_pt_u = icmp eq i32 %pt, 0
  br i1 %is_pt_u, label %ld_u, label %ld_f
ld_h:
  %hp = getelementptr i16, ptr %src_ch, i64 %x
  %h16 = load i16, ptr %hp, align 1
  %hf_v = call float @lml_half_to_f32(i16 %h16)
  br label %st_px
ld_u:
  %up = getelementptr i32, ptr %src_ch, i64 %x
  %u32v = load i32, ptr %up, align 1
  %uf_v = uitofp i32 %u32v to float
  br label %st_px
ld_f:
  %fp = getelementptr float, ptr %src_ch, i64 %x
  %fv = load float, ptr %fp, align 1
  br label %st_px
st_px:
  %val = phi float [ %hf_v, %ld_h ], [ %uf_v, %ld_u ], [ %fv, %ld_f ]
  %px_c = mul i64 %x, %och64
  %dst_idx = add i64 %dst_row_ch, %px_c
  br i1 %use_fl, label %st_f32, label %st_f16
st_f32:
  %dfp = getelementptr float, ptr %dst_pix, i64 %dst_idx
  store float %val, ptr %dfp, align 4
  br label %px_next
st_f16:
  %dh16 = call i16 @lml_f32_to_half(float %val)
  %dhp = getelementptr i16, ptr %dst_pix, i64 %dst_idx
  store i16 %dh16, ptr %dhp, align 2
  br label %px_next
px_next:
  %x1 = add i64 %x, 1
  br label %px_loop

ch_next:
  %chi1 = add i32 %chi, 1
  br label %ch_loop

ly_next:
  %off_after_ch = phi i64 [ %coff, %ch_loop ]
  %ly1 = add i32 %ly, 1
  br label %ly_loop

chunk_next:
  %ck64_1 = add i64 %ck64, 1
  br label %chunk_loop

set_err:
  store atomic i32 1, ptr %err_flag release, align 4
  br label %cleanup

cleanup:
  br i1 %use_stk, label %done, label %free_heap
free_heap:
  call void @lml_free(ptr %tmp_buf)
  call void @lml_free(ptr %raw_buf)
  br label %done
done:
  ret void
}

define dso_local i32 @lml_exr_decode(ptr %buf, i64 %len, ptr %out_img) nounwind {
entry:
  %ch_types = alloca [64 x i32], align 4
  %ch_dst = alloca [64 x i32], align 4
  %ch_bps = alloca [64 x i32], align 4
  %ch_descs = alloca [64 x %struct.LmlExrChannelDesc], align 8
  %dctx = alloca %struct.ExrDecCtx, align 8
  %err_flag = alloca i32, align 4
  %rw_a = alloca i32, align 4
  %rh_a = alloca i32, align 4
  %rnch_a = alloca i32, align 4
  %rfmt_a = alloca i32, align 4
  %rpix_a = alloca ptr, align 8

  %non_null = icmp ne ptr %buf, null
  %out_nn = icmp ne ptr %out_img, null
  %ge16 = icmp sge i64 %len, 16
  %in0 = and i1 %non_null, %out_nn
  %in_ok = and i1 %in0, %ge16
  br i1 %in_ok, label %chk_magic, label %fail
chk_magic:
  %magic = load i32, ptr %buf, align 1
  %is_exr = icmp eq i32 %magic, 20000630 ; 0x01312F76
  br i1 %is_exr, label %chk_ver, label %fail
chk_ver:
  %ver_p = getelementptr i8, ptr %buf, i64 4
  %ver = load i32, ptr %ver_p, align 1
  ; Require OpenEXR version 2; reject single-part deep (0x800 when multipart 0x1000 is clear)
  %ver_num = and i32 %ver, 255
  %ver_is2 = icmp eq i32 %ver_num, 2
  %is_deep_b = and i32 %ver, 2048
  %is_mp_b = and i32 %ver, 4096
  %is_deep = icmp ne i32 %is_deep_b, 0
  %not_mp = icmp eq i32 %is_mp_b, 0
  %bad_deep = and i1 %is_deep, %not_mp
  %not_bad_deep = xor i1 %bad_deep, true
  %ver_ok = and i1 %ver_is2, %not_bad_deep
  br i1 %ver_ok, label %chk_tiled_mp, label %fail
chk_tiled_mp:
  ; Delegate tiled (0x200) or multipart (0x1000) to @lml_exr_decode_raw
  %tm_bits = and i32 %ver, 4608
  %is_tm = icmp ne i32 %tm_bits, 0
  br i1 %is_tm, label %do_tiled_mp, label %parse_hdr

do_tiled_mp:
  %raw_ok_tm = call i32 @lml_exr_decode_raw(ptr %buf, i64 %len, ptr %rw_a, ptr %rh_a, ptr %rnch_a, ptr %rfmt_a, ptr %rpix_a)
  %tm_good = icmp ne i32 %raw_ok_tm, 0
  br i1 %tm_good, label %pack_tiled_mp, label %fail
pack_tiled_mp:
  %rw = load i32, ptr %rw_a, align 4
  %rh = load i32, ptr %rh_a, align 4
  %rnch = load i32, ptr %rnch_a, align 4
  %rfmt = load i32, ptr %rfmt_a, align 4
  %rpix = load ptr, ptr %rpix_a, align 8
  %rnch_gt0 = icmp sgt i32 %rnch, 0
  %rnch_le64 = icmp sle i32 %rnch, 64
  %rnch_ok = and i1 %rnch_gt0, %rnch_le64
  br i1 %rnch_ok, label %pack_tm_go, label %free_tm_fail
pack_tm_go:
  %ch_dst0 = getelementptr [64 x i32], ptr %ch_dst, i64 0, i64 0
  call void @exr_scan_part0_chmap(ptr %buf, i64 %len, ptr %ch_dst0, i32 %rnch)
  %tm_iok = call i32 @lml_img_init(ptr %out_img, i32 %rw, i32 %rh, i32 %rnch, i32 %rfmt, i32 0)
  %tm_ib = icmp ne i32 %tm_iok, 0
  br i1 %tm_ib, label %copy_tm_init, label %free_tm_fail
copy_tm_init:
  %tm_pixp = getelementptr %struct.LmlImage, ptr %out_img, i64 0, i32 6
  %tm_dst = load ptr, ptr %tm_pixp, align 8
  %rw64 = sext i32 %rw to i64
  %rh64 = sext i32 %rh to i64
  %rnch64 = sext i32 %rnch to i64
  %tm_npix = mul i64 %rw64, %rh64
  %tm_use_fl = icmp eq i32 %rfmt, 2
  br label %tm_px_loop
tm_px_loop:
  %tpi = phi i64 [ 0, %copy_tm_init ], [ %tpi1, %tm_px_next ]
  %tp_done = icmp sge i64 %tpi, %tm_npix
  br i1 %tp_done, label %tm_done_ok, label %tm_ch_loop
tm_ch_loop:
  %tci = phi i32 [ 0, %tm_px_loop ], [ %tci1, %tm_ch_next ]
  %tc_done = icmp sge i32 %tci, %rnch
  br i1 %tc_done, label %tm_px_next, label %tm_ch_step
tm_ch_step:
  %tci64 = sext i32 %tci to i64
  %tdp = getelementptr [64 x i32], ptr %ch_dst, i64 0, i64 %tci64
  %tdc = load i32, ptr %tdp, align 4
  %tdc64 = sext i32 %tdc to i64
  %tbase = mul i64 %tpi, %rnch64
  %tsidx = add i64 %tbase, %tci64
  %tdidx = add i64 %tbase, %tdc64
  %tsp = getelementptr float, ptr %rpix, i64 %tsidx
  %tv = load float, ptr %tsp, align 4
  br i1 %tm_use_fl, label %tm_st_f32, label %tm_st_f16
tm_st_f32:
  %tdfp = getelementptr float, ptr %tm_dst, i64 %tdidx
  store float %tv, ptr %tdfp, align 4
  br label %tm_ch_next
tm_st_f16:
  %th16 = call i16 @lml_f32_to_half(float %tv)
  %tdhp = getelementptr i16, ptr %tm_dst, i64 %tdidx
  store i16 %th16, ptr %tdhp, align 2
  br label %tm_ch_next
tm_ch_next:
  %tci1 = add i32 %tci, 1
  br label %tm_ch_loop
tm_px_next:
  %tpi1 = add i64 %tpi, 1
  br label %tm_px_loop
tm_done_ok:
  call void @lml_free(ptr %rpix)
  ret i32 1
free_tm_fail:
  call void @lml_free(ptr %rpix)
  ret i32 0

parse_hdr:
  br label %attr_loop

attr_loop:
  %pos = phi i64 [ 8, %parse_hdr ], [ %next_pos, %attr_next ]
  %n_ch = phi i32 [ 0, %parse_hdr ], [ %n_ch_n, %attr_next ]
  %rgba_mask = phi i32 [ 0, %parse_hdr ], [ %rgba_mask_n, %attr_next ]
  %has_other = phi i32 [ 0, %parse_hdr ], [ %has_other_n, %attr_next ]
  %has_float = phi i32 [ 0, %parse_hdr ], [ %has_float_n, %attr_next ]
  %comp = phi i32 [ 0, %parse_hdr ], [ %comp_n, %attr_next ]
  %xmin = phi i32 [ 0, %parse_hdr ], [ %xmin_n, %attr_next ]
  %ymin = phi i32 [ 0, %parse_hdr ], [ %ymin_n, %attr_next ]
  %xmax = phi i32 [ -1, %parse_hdr ], [ %xmax_n, %attr_next ]
  %ymax = phi i32 [ -1, %parse_hdr ], [ %ymax_n, %attr_next ]

  %inb = icmp slt i64 %pos, %len
  br i1 %inb, label %chk_end_hdr, label %fail

chk_end_hdr:
  %name_p = getelementptr i8, ptr %buf, i64 %pos
  %b0 = load i8, ptr %name_p, align 1
  %hdr_done = icmp eq i8 %b0, 0
  br i1 %hdr_done, label %after_hdr, label %read_attr

read_attr:
  %nlen = call i64 @exr_strnlen(ptr %buf, i64 %pos, i64 %len)
  %n_ok = icmp sge i64 %nlen, 0
  br i1 %n_ok, label %rd_type, label %fail
rd_type:
  %t_off0 = add i64 %pos, %nlen
  %t_off = add i64 %t_off0, 1
  %tlen = call i64 @exr_strnlen(ptr %buf, i64 %t_off, i64 %len)
  %t_ok = icmp sge i64 %tlen, 0
  br i1 %t_ok, label %rd_sz, label %fail
rd_sz:
  %s_off0 = add i64 %t_off, %tlen
  %s_off = add i64 %s_off0, 1
  %rem_s = sub i64 %len, %s_off
  %fit_s = icmp sge i64 %rem_s, 4
  br i1 %fit_s, label %ld_asz, label %fail
ld_asz:
  %v_off = add i64 %s_off, 4
  %szp = getelementptr i8, ptr %buf, i64 %s_off
  %asz32 = load i32, ptr %szp, align 1
  %asz = sext i32 %asz32 to i64
  %asz_nn = icmp sge i64 %asz, 0
  %rem_v = sub i64 %len, %v_off
  %fit_v0 = icmp sle i64 %asz, %rem_v
  %fit_v = and i1 %asz_nn, %fit_v0
  %next_pos = add i64 %v_off, %asz
  br i1 %fit_v, label %chk_attr, label %fail

chk_attr:
  %type_p = getelementptr i8, ptr %buf, i64 %t_off
  %val_p = getelementptr i8, ptr %buf, i64 %v_off
  %is_ch = call i32 @lml_str_eq(ptr %name_p, ptr @s_channels)
  %b_ch = icmp ne i32 %is_ch, 0
  br i1 %b_ch, label %chk_ch_ty, label %chk_comp
chk_ch_ty:
  %ty_ch = call i32 @lml_str_eq(ptr %type_p, ptr @s_chlist)
  %b_tych = icmp ne i32 %ty_ch, 0
  br i1 %b_tych, label %parse_chlist, label %fail

parse_chlist:
  br label %chl_loop
chl_loop:
  %cp = phi i64 [ 0, %parse_chlist ], [ %cp_next, %chl_record ]
  %ci = phi i32 [ 0, %parse_chlist ], [ %ci1, %chl_record ]
  %rm = phi i32 [ 0, %parse_chlist ], [ %rm_n, %chl_record ]
  %ho = phi i32 [ 0, %parse_chlist ], [ %ho_n, %chl_record ]
  %hf = phi i32 [ 0, %parse_chlist ], [ %hf_n, %chl_record ]
  %c_inb = icmp slt i64 %cp, %asz
  br i1 %c_inb, label %chl_chk, label %attr_next
chl_chk:
  %cn_p = getelementptr i8, ptr %val_p, i64 %cp
  %cb0 = load i8, ptr %cn_p, align 1
  %c_done = icmp eq i8 %cb0, 0
  br i1 %c_done, label %attr_next, label %chl_step
chl_step:
  %cn_len = call i64 @exr_strnlen(ptr %val_p, i64 %cp, i64 %asz)
  %cn_ok = icmp sge i64 %cn_len, 0
  br i1 %cn_ok, label %chl_bounds, label %fail
chl_bounds:
  %pt_off0 = add i64 %cp, %cn_len
  %pt_off = add i64 %pt_off0, 1
  %cp_next = add i64 %pt_off, 16
  %c_fit = icmp sle i64 %cp_next, %asz
  %slot_ok = icmp slt i32 %ci, 64
  %c_valid = and i1 %c_fit, %slot_ok
  br i1 %c_valid, label %chl_store, label %fail
chl_store:
  %pt_p = getelementptr i8, ptr %val_p, i64 %pt_off
  %pl_off = add i64 %pt_off, 4
  %xs_off = add i64 %pt_off, 8
  %ys_off = add i64 %pt_off, 12
  %pl_p = getelementptr i8, ptr %val_p, i64 %pl_off
  %xs_p = getelementptr i8, ptr %val_p, i64 %xs_off
  %ys_p = getelementptr i8, ptr %val_p, i64 %ys_off
  %ptype = load i32, ptr %pt_p, align 1
  %pl8 = load i8, ptr %pl_p, align 1
  %xs_v = load i32, ptr %xs_p, align 1
  %ys_v = load i32, ptr %ys_p, align 1
  ; Enforce pixel_type in {0,1,2} and xSampling == 1 && ySampling == 1
  %pt_ok = icmp ule i32 %ptype, 2
  %xs_ok = icmp eq i32 %xs_v, 1
  %ys_ok = icmp eq i32 %ys_v, 1
  %xy_ok = and i1 %xs_ok, %ys_ok
  %ch_ok = and i1 %pt_ok, %xy_ok
  br i1 %ch_ok, label %chl_record, label %fail
chl_record:
  %didx = call i32 @map_exr_channel(ptr %cn_p)
  %is_half = icmp eq i32 %ptype, 1
  %bps = select i1 %is_half, i32 2, i32 4
  %is_fl = icmp ne i32 %ptype, 1
  %hf_b = zext i1 %is_fl to i32
  %hf_n = or i32 %hf, %hf_b
  %is_std = icmp sge i32 %didx, 0
  %sh_amt = select i1 %is_std, i32 %didx, i32 0
  %bit_raw = shl i32 1, %sh_amt
  %bit = select i1 %is_std, i32 %bit_raw, i32 0
  %dup_chk = and i32 %rm, %bit
  %is_dup = icmp ne i32 %dup_chk, 0
  %not_std = xor i1 %is_std, true
  %bad_std = or i1 %not_std, %is_dup
  %ho_b = zext i1 %bad_std to i32
  %ho_n = or i32 %ho, %ho_b
  %rm_n = or i32 %rm, %bit
  %ci64 = sext i32 %ci to i64
  %tp_arr = getelementptr [64 x i32], ptr %ch_types, i64 0, i64 %ci64
  %dp_arr = getelementptr [64 x i32], ptr %ch_dst, i64 0, i64 %ci64
  %bp_arr = getelementptr [64 x i32], ptr %ch_bps, i64 0, i64 %ci64
  store i32 %ptype, ptr %tp_arr, align 4
  store i32 %didx, ptr %dp_arr, align 4
  store i32 %bps, ptr %bp_arr, align 4
  ; Store pLinear (0 or 1) into LmlExrChannelDesc field 2 (matches exr_dwa.ll!)
  %pl_nz = icmp ne i8 %pl8, 0
  %pl_v = zext i1 %pl_nz to i32
  %cd_p = getelementptr [64 x %struct.LmlExrChannelDesc], ptr %ch_descs, i64 0, i64 %ci64
  %cd0 = getelementptr %struct.LmlExrChannelDesc, ptr %cd_p, i64 0, i32 0
  %cd1 = getelementptr %struct.LmlExrChannelDesc, ptr %cd_p, i64 0, i32 1
  %cd2 = getelementptr %struct.LmlExrChannelDesc, ptr %cd_p, i64 0, i32 2
  store ptr %cn_p, ptr %cd0, align 8
  store i32 %ptype, ptr %cd1, align 4
  store i32 %pl_v, ptr %cd2, align 4
  %ci1 = add i32 %ci, 1
  br label %chl_loop

chk_comp:
  %is_cp = call i32 @lml_str_eq(ptr %name_p, ptr @s_compression)
  %b_cp = icmp ne i32 %is_cp, 0
  br i1 %b_cp, label %rd_comp, label %chk_dw
rd_comp:
  %ty_cp = call i32 @lml_str_eq(ptr %type_p, ptr @s_compression)
  %b_tycp = icmp ne i32 %ty_cp, 0
  %c_sz_ok = icmp eq i64 %asz, 1
  %c_ok = and i1 %b_tycp, %c_sz_ok
  br i1 %c_ok, label %rd_comp_ok, label %fail
rd_comp_ok:
  %c8 = load i8, ptr %val_p, align 1
  %comp_v = zext i8 %c8 to i32
  br label %attr_next

chk_dw:
  %is_dw = call i32 @lml_str_eq(ptr %name_p, ptr @s_dataWindow)
  %b_dw = icmp ne i32 %is_dw, 0
  br i1 %b_dw, label %rd_dw, label %attr_next
rd_dw:
  %ty_dw = call i32 @lml_str_eq(ptr %type_p, ptr @s_box2i)
  %b_tydw = icmp ne i32 %ty_dw, 0
  %dw_sz_ok = icmp eq i64 %asz, 16
  %dw_ok = and i1 %b_tydw, %dw_sz_ok
  br i1 %dw_ok, label %rd_dw_ok, label %fail
rd_dw_ok:
  %x0p = getelementptr i32, ptr %val_p, i64 0
  %y0p = getelementptr i32, ptr %val_p, i64 1
  %x1p = getelementptr i32, ptr %val_p, i64 2
  %y1p = getelementptr i32, ptr %val_p, i64 3
  %x0v = load i32, ptr %x0p, align 1
  %y0v = load i32, ptr %y0p, align 1
  %x1v = load i32, ptr %x1p, align 1
  %y1v = load i32, ptr %y1p, align 1
  br label %attr_next

attr_next:
  %n_ch_n = phi i32 [ %ci, %chl_loop ], [ %ci, %chl_chk ], [ %n_ch, %rd_comp_ok ], [ %n_ch, %rd_dw_ok ], [ %n_ch, %chk_dw ]
  %rgba_mask_n = phi i32 [ %rm, %chl_loop ], [ %rm, %chl_chk ], [ %rgba_mask, %rd_comp_ok ], [ %rgba_mask, %rd_dw_ok ], [ %rgba_mask, %chk_dw ]
  %has_other_n = phi i32 [ %ho, %chl_loop ], [ %ho, %chl_chk ], [ %has_other, %rd_comp_ok ], [ %has_other, %rd_dw_ok ], [ %has_other, %chk_dw ]
  %has_float_n = phi i32 [ %hf, %chl_loop ], [ %hf, %chl_chk ], [ %has_float, %rd_comp_ok ], [ %has_float, %rd_dw_ok ], [ %has_float, %chk_dw ]
  %comp_n = phi i32 [ %comp, %chl_loop ], [ %comp, %chl_chk ], [ %comp_v, %rd_comp_ok ], [ %comp, %rd_dw_ok ], [ %comp, %chk_dw ]
  %xmin_n = phi i32 [ %xmin, %chl_loop ], [ %xmin, %chl_chk ], [ %xmin, %rd_comp_ok ], [ %x0v, %rd_dw_ok ], [ %xmin, %chk_dw ]
  %ymin_n = phi i32 [ %ymin, %chl_loop ], [ %ymin, %chl_chk ], [ %ymin, %rd_comp_ok ], [ %y0v, %rd_dw_ok ], [ %ymin, %chk_dw ]
  %xmax_n = phi i32 [ %xmax, %chl_loop ], [ %xmax, %chl_chk ], [ %xmax, %rd_comp_ok ], [ %x1v, %rd_dw_ok ], [ %xmax, %chk_dw ]
  %ymax_n = phi i32 [ %ymax, %chl_loop ], [ %ymax, %chl_chk ], [ %ymax, %rd_comp_ok ], [ %y1v, %rd_dw_ok ], [ %ymax, %chk_dw ]
  br label %attr_loop

after_hdr:
  %otbl_off = add i64 %pos, 1
  ; Compute dimensions in i64 to prevent 32-bit signed overflow
  %xmin64 = sext i32 %xmin to i64
  %ymin64 = sext i32 %ymin to i64
  %xmax64 = sext i32 %xmax to i64
  %ymax64 = sext i32 %ymax to i64
  %w0_64 = sub i64 %xmax64, %xmin64
  %w64 = add i64 %w0_64, 1
  %h0_64 = sub i64 %ymax64, %ymin64
  %h64 = add i64 %h0_64, 1
  %ok_w0 = icmp sgt i64 %w64, 0
  %ok_w1 = icmp sle i64 %w64, 1073741824 ; <= 2^30
  %ok_h0 = icmp sgt i64 %h64, 0
  %ok_h1 = icmp sle i64 %h64, 1073741824
  %ok_c0 = icmp sgt i32 %n_ch, 0
  %ok_c1 = icmp sle i32 %n_ch, 64
  %ok_w = and i1 %ok_w0, %ok_w1
  %ok_h = and i1 %ok_h0, %ok_h1
  %ok_c = and i1 %ok_c0, %ok_c1
  %ok_wh = and i1 %ok_w, %ok_h
  %ok_whc = and i1 %ok_wh, %ok_c
  br i1 %ok_whc, label %chk_pix_cap, label %fail

chk_pix_cap:
  %wh64 = mul i64 %w64, %h64
  %pix_ok = icmp sle i64 %wh64, 1073741824 ; w*h <= 2^30
  br i1 %pix_ok, label %chk_lpb, label %fail

chk_lpb:
  %w = trunc i64 %w64 to i32
  %h = trunc i64 %h64 to i32
  ; Validate compression ID is strictly in supported set {0,1,2,3,4,5,8,9}
  %lpb = call i32 @lml_exr_lines_per_block(i32 %comp)
  %lpb_ok = icmp sgt i32 %lpb, 0
  br i1 %lpb_ok, label %setup_decode, label %fail

setup_decode:
  %no_other = icmp eq i32 %has_other, 0
  %is_c3 = icmp eq i32 %n_ch, 3
  %is_m7 = icmp eq i32 %rgba_mask, 7
  %exact_rgb = and i1 %is_c3, %is_m7
  %is_c4 = icmp eq i32 %n_ch, 4
  %is_m15 = icmp eq i32 %rgba_mask, 15
  %exact_rgba = and i1 %is_c4, %is_m15
  %exact_std0 = or i1 %exact_rgb, %exact_rgba
  %use_std_map = and i1 %no_other, %exact_std0
  br label %bps_loop
bps_loop:
  %bi = phi i32 [ 0, %setup_decode ], [ %bi1, %bps_loop ]
  %bpp_acc = phi i64 [ 0, %setup_decode ], [ %bpp_n, %bps_loop ]
  %bi64 = sext i32 %bi to i64
  %bp = getelementptr [64 x i32], ptr %ch_bps, i64 0, i64 %bi64
  %bv = load i32, ptr %bp, align 4
  %bv64 = sext i32 %bv to i64
  %bpp_n = add i64 %bpp_acc, %bv64
  %dp_fix = getelementptr [64 x i32], ptr %ch_dst, i64 0, i64 %bi64
  %cur_dst = load i32, ptr %dp_fix, align 4
  %new_dst = select i1 %use_std_map, i32 %cur_dst, i32 %bi
  store i32 %new_dst, ptr %dp_fix, align 4
  %bi1 = add i32 %bi, 1
  %bmore = icmp slt i32 %bi1, %n_ch
  br i1 %bmore, label %bps_loop, label %chk_otbl

chk_otbl:
  ; Compute n_chunks & offset-table bounds strictly in i64 without overflow
  %lpb64 = sext i32 %lpb to i64
  %hm1_64 = sub i64 %h64, 1
  %h_lpb64 = add i64 %hm1_64, %lpb64
  %n_chunks64 = sdiv i64 %h_lpb64, %lpb64
  %otbl_in = icmp sle i64 %otbl_off, %len
  br i1 %otbl_in, label %chk_otbl2, label %fail
chk_otbl2:
  %avail_otbl = sub i64 %len, %otbl_off
  %max_chunks = lshr i64 %avail_otbl, 3
  %otbl_ok = icmp ule i64 %n_chunks64, %max_chunks
  br i1 %otbl_ok, label %init_img, label %fail

init_img:
  %otbl_bytes = shl i64 %n_chunks64, 3
  %otbl_end = add i64 %otbl_off, %otbl_bytes
  %use_fl = icmp ne i32 %has_float, 0
  %fmt_v = select i1 %use_fl, i32 2, i32 1
  %out_ch = add i32 %n_ch, 0
  %iok = call i32 @lml_img_init(ptr %out_img, i32 %w, i32 %h, i32 %out_ch, i32 %fmt_v, i32 0)
  %ok_i = icmp ne i32 %iok, 0
  br i1 %ok_i, label %alloc_bufs, label %fail

alloc_bufs:
  ; Clamp effective block height to min(lpb, h)
  %gt_h = icmp sgt i64 %lpb64, %h64
  %eff_h64 = select i1 %gt_h, i64 %h64, i64 %lpb64
  %row_bytes = mul i64 %w64, %bpp_n
  %max_blk_bytes = mul i64 %row_bytes, %eff_h64

  %pixp = getelementptr %struct.LmlImage, ptr %out_img, i64 0, i32 6
  %dst_pix = load ptr, ptr %pixp, align 8
  %och64 = sext i32 %out_ch to i64
  %use_fl_i = zext i1 %use_fl to i32
  store i32 0, ptr %err_flag, align 4

  %ct_base = getelementptr [64 x i32], ptr %ch_types, i64 0, i64 0
  %cdst_base = getelementptr [64 x i32], ptr %ch_dst, i64 0, i64 0
  %cbps_base = getelementptr [64 x i32], ptr %ch_bps, i64 0, i64 0
  %cd_base = getelementptr [64 x %struct.LmlExrChannelDesc], ptr %ch_descs, i64 0, i64 0

  %dc0 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 0
  %dc1 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 1
  %dc2 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 2
  %dc3 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 3
  %dc4 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 4
  %dc5 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 5
  %dc6 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 6
  %dc7 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 7
  %dc8 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 8
  %dc9 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 9
  %dc10 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 10
  %dc11 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 11
  %dc12 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 12
  %dc13 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 13
  %dc14 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 14
  %dc15 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 15
  %dc16 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 16
  %dc17 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 17
  %dc18 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 18
  %dc19 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 19
  %dc20 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 20
  %dc21 = getelementptr %struct.ExrDecCtx, ptr %dctx, i64 0, i32 21

  store ptr %buf, ptr %dc0, align 8
  store i64 %len, ptr %dc1, align 8
  store i64 %otbl_off, ptr %dc2, align 8
  store i64 %otbl_end, ptr %dc3, align 8
  store i64 %w64, ptr %dc4, align 8
  store i64 %h64, ptr %dc5, align 8
  store i64 %ymin64, ptr %dc6, align 8
  store i64 %lpb64, ptr %dc7, align 8
  store i64 %row_bytes, ptr %dc8, align 8
  store i64 %max_blk_bytes, ptr %dc9, align 8
  store i64 %och64, ptr %dc10, align 8
  store i32 %w, ptr %dc11, align 4
  store i32 %comp, ptr %dc12, align 4
  store i32 %n_ch, ptr %dc13, align 4
  store i32 %out_ch, ptr %dc14, align 4
  store i32 %use_fl_i, ptr %dc15, align 4
  store ptr %dst_pix, ptr %dc16, align 8
  store ptr %ct_base, ptr %dc17, align 8
  store ptr %cdst_base, ptr %dc18, align 8
  store ptr %cbps_base, ptr %dc19, align 8
  store ptr %cd_base, ptr %dc20, align 8
  store ptr %err_flag, ptr %dc21, align 8

  %pfor = load atomic ptr, ptr @g_exr_parallel_for acquire, align 8
  %has_pfor = icmp ne ptr %pfor, null
  %par_c = icmp sgt i64 %n_chunks64, 1
  %try_par = and i1 %has_pfor, %par_c
  br i1 %try_par, label %chk_nthreads, label %run_ser

chk_nthreads:
  %nth_fn = load atomic ptr, ptr @g_exr_num_threads acquire, align 8
  %has_nth = icmp ne ptr %nth_fn, null
  br i1 %has_nth, label %call_nthreads, label %run_par

call_nthreads:
  %nt_exr = call i32 %nth_fn()
  %par_t = icmp sgt i32 %nt_exr, 1
  br i1 %par_t, label %run_par, label %run_ser

run_par:
  call void %pfor(i64 0, i64 %n_chunks64, i64 1, ptr @exr_decode_chunk_range, ptr %dctx)
  br label %chk_dec_err

run_ser:
  call void @exr_decode_chunk_range(i64 0, i64 %n_chunks64, i32 0, ptr %dctx)
  br label %chk_dec_err

chk_dec_err:
  %ef = load i32, ptr %err_flag, align 4
  %dec_ok = icmp eq i32 %ef, 0
  br i1 %dec_ok, label %decode_ok, label %fail_free

decode_ok:
  ret i32 1

fail_free:
  call void @lml_img_free(ptr %out_img)
  br label %fail
fail:
  ret i32 0
}

; ============================================================================
; OpenEXR 2.0 Scanline Encoder (NONE/ZIPS/ZIP, 1..64 Channels, 64-bit Buffer)
; ============================================================================

define internal i32 @exr_push_attr(ptr %eb, ptr %name, ptr %type, ptr %val, i32 %sz) nounwind {
entry:
  %sz_buf = alloca i32, align 4
  %nl_32 = call i32 @lml_str_len(ptr %name)
  %nl = zext i32 %nl_32 to i64
  %nl1 = add i64 %nl, 1
  %tl_32 = call i32 @lml_str_len(ptr %type)
  %tl = zext i32 %tl_32 to i64
  %tl1 = add i64 %tl, 1
  %sz64 = sext i32 %sz to i64
  %e0 = call i32 @exr_eb_push_bytes(ptr %eb, ptr %name, i64 %nl1)
  %e1 = call i32 @exr_eb_push_bytes(ptr %eb, ptr %type, i64 %tl1)
  store i32 %sz, ptr %sz_buf, align 4
  %e2 = call i32 @exr_eb_push_bytes(ptr %eb, ptr %sz_buf, i64 4)
  %e3 = call i32 @exr_eb_push_bytes(ptr %eb, ptr %val, i64 %sz64)
  %a0 = and i32 %e0, %e1
  %a1 = and i32 %e2, %e3
  %ok = and i32 %a0, %a1
  ret i32 %ok
}

define internal i32 @exr_push_ch_name(ptr %cb, ptr %name, i32 %ptype) nounwind {
entry:
  %meta = alloca [16 x i8], align 1
  %nl32 = call i32 @lml_str_len(ptr %name)
  %nl = zext i32 %nl32 to i64
  %nl1 = add i64 %nl, 1
  %m0 = getelementptr [16 x i8], ptr %meta, i64 0, i64 0
  %m4 = getelementptr [16 x i8], ptr %meta, i64 0, i64 4
  %m8 = getelementptr [16 x i8], ptr %meta, i64 0, i64 8
  %m12 = getelementptr [16 x i8], ptr %meta, i64 0, i64 12
  store i32 %ptype, ptr %m0, align 1
  store i32 0, ptr %m4, align 1
  store i32 1, ptr %m8, align 1
  store i32 1, ptr %m12, align 1
  %e0 = call i32 @exr_eb_push_bytes(ptr %cb, ptr %name, i64 %nl1)
  %e1 = call i32 @exr_eb_push_bytes(ptr %cb, ptr %m0, i64 16)
  %ok = and i32 %e0, %e1
  ret i32 %ok
}

define internal i32 @exr_push_ch_entry(ptr %cb, i8 %ch_char, i32 %ptype) nounwind {
entry:
  %nm = alloca [2 x i8], align 1
  %p0 = getelementptr [2 x i8], ptr %nm, i64 0, i64 0
  %p1 = getelementptr [2 x i8], ptr %nm, i64 0, i64 1
  store i8 %ch_char, ptr %p0, align 1
  store i8 0, ptr %p1, align 1
  %ok = call i32 @exr_push_ch_name(ptr %cb, ptr %p0, i32 %ptype)
  ret i32 %ok
}

define dso_local i32 @lml_exr_encode_ex(ptr %img, i32 %compression, float %render_time, ptr %out_buf, ptr %out_len) nounwind {
entry:
  %eb = alloca %struct.ExrBuf, align 8
  %chb = alloca %struct.ExrBuf, align 8
  %magic_ver = alloca [2 x i32], align 4
  %box = alloca [4 x i32], align 4
  %u8v = alloca i8, align 1
  %f1 = alloca float, align 4
  %v2z = alloca [2 x float], align 4
  %ch_map = alloca [64 x i32], align 4
  %ch_nm = alloca [4 x i8], align 1
  %blk_hdr = alloca [2 x i32], align 4
  %zlen = alloca i64, align 8

  %img_nn = icmp ne ptr %img, null
  %ob_nn = icmp ne ptr %out_buf, null
  %ol_nn = icmp ne ptr %out_len, null
  %cmp_none = icmp eq i32 %compression, 0
  %cmp_zips = icmp eq i32 %compression, 2
  %cmp_zip = icmp eq i32 %compression, 3
  %cmp_ok0 = or i1 %cmp_none, %cmp_zips
  %cmp_ok = or i1 %cmp_ok0, %cmp_zip
  %a_nn0 = and i1 %img_nn, %ob_nn
  %a_nn1 = and i1 %ol_nn, %cmp_ok
  %a_nn = and i1 %a_nn0, %a_nn1
  br i1 %a_nn, label %chk_img, label %ret0

chk_img:
  %p0 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %p3 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 3
  %p6 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 6
  %w = load i32, ptr %p0, align 4
  %h = load i32, ptr %p1, align 4
  %ch0 = load i32, ptr %p2, align 4
  %fmt = load i32, ptr %p3, align 4
  %pix_ptr = load ptr, ptr %p6, align 8
  %w64 = sext i32 %w to i64
  %h64 = sext i32 %h to i64
  %w_ok0 = icmp sgt i64 %w64, 0
  %w_ok1 = icmp sle i64 %w64, 1073741824
  %h_ok0 = icmp sgt i64 %h64, 0
  %h_ok1 = icmp sle i64 %h64, 1073741824
  %c_ok0 = icmp sgt i32 %ch0, 0
  %c_ok1 = icmp sle i32 %ch0, 64
  %px_nn = icmp ne ptr %pix_ptr, null
  %v0 = and i1 %w_ok0, %w_ok1
  %v1 = and i1 %h_ok0, %h_ok1
  %v2 = and i1 %c_ok0, %c_ok1
  %v01 = and i1 %v0, %v1
  %v23 = and i1 %v2, %px_nn
  %v_all = and i1 %v01, %v23
  br i1 %v_all, label %chk_wh_cap, label %ret0

chk_wh_cap:
  %wh64 = mul i64 %w64, %h64
  %wh_ok = icmp sle i64 %wh64, 1073741824
  br i1 %wh_ok, label %init_enc, label %ret0

init_enc:
  %use_half = icmp eq i32 %fmt, 1
  %ptype = select i1 %use_half, i32 1, i32 2
  %bps = select i1 %use_half, i64 2, i64 4

  call void @exr_eb_init(ptr %eb)
  call void @exr_eb_init(ptr %chb)

  ; Magic + version 2
  %mv0 = getelementptr [2 x i32], ptr %magic_ver, i64 0, i64 0
  %mv1 = getelementptr [2 x i32], ptr %magic_ver, i64 0, i64 1
  store i32 20000630, ptr %mv0, align 4
  store i32 2, ptr %mv1, align 4
  %e_mv = call i32 @exr_eb_push_bytes(ptr %eb, ptr %mv0, i64 8)
  %mv_ok = icmp ne i32 %e_mv, 0
  br i1 %mv_ok, label %build_chs, label %fail_eb

build_chs:
  ; Build alphabetical channel list & map to source channel indices:
  ;   1 -> Y, 3 -> B/G/R, 4 -> A/B/G/R, 2 or 5..64 -> C00..C63 (preserves exact channels!)
  %is1 = icmp eq i32 %ch0, 1
  br i1 %is1, label %ch_y, label %chk_3
ch_y:
  %cy_ok = call i32 @exr_push_ch_entry(ptr %chb, i8 89, i32 %ptype) ; 'Y'
  store i32 0, ptr %ch_map, align 4
  br label %ch_done
chk_3:
  %is3 = icmp eq i32 %ch0, 3
  br i1 %is3, label %ch_rgb, label %chk_4
ch_rgb:
  %r_e0 = call i32 @exr_push_ch_entry(ptr %chb, i8 66, i32 %ptype) ; 'B'
  %r_e1 = call i32 @exr_push_ch_entry(ptr %chb, i8 71, i32 %ptype) ; 'G'
  %r_e2 = call i32 @exr_push_ch_entry(ptr %chb, i8 82, i32 %ptype) ; 'R'
  %r_a0 = and i32 %r_e0, %r_e1
  %rgb_ok = and i32 %r_a0, %r_e2
  %r0 = getelementptr [64 x i32], ptr %ch_map, i64 0, i64 0
  %r1 = getelementptr [64 x i32], ptr %ch_map, i64 0, i64 1
  %r2 = getelementptr [64 x i32], ptr %ch_map, i64 0, i64 2
  store i32 2, ptr %r0, align 4
  store i32 1, ptr %r1, align 4
  store i32 0, ptr %r2, align 4
  br label %ch_done
chk_4:
  %is4 = icmp eq i32 %ch0, 4
  br i1 %is4, label %ch_rgba, label %ch_gen_init
ch_rgba:
  %a_e0 = call i32 @exr_push_ch_entry(ptr %chb, i8 65, i32 %ptype) ; 'A'
  %a_e1 = call i32 @exr_push_ch_entry(ptr %chb, i8 66, i32 %ptype) ; 'B'
  %a_e2 = call i32 @exr_push_ch_entry(ptr %chb, i8 71, i32 %ptype) ; 'G'
  %a_e3 = call i32 @exr_push_ch_entry(ptr %chb, i8 82, i32 %ptype) ; 'R'
  %a_a0 = and i32 %a_e0, %a_e1
  %a_a1 = and i32 %a_e2, %a_e3
  %rgba_ok = and i32 %a_a0, %a_a1
  %m0 = getelementptr [64 x i32], ptr %ch_map, i64 0, i64 0
  %m1 = getelementptr [64 x i32], ptr %ch_map, i64 0, i64 1
  %m2 = getelementptr [64 x i32], ptr %ch_map, i64 0, i64 2
  %m3 = getelementptr [64 x i32], ptr %ch_map, i64 0, i64 3
  store i32 3, ptr %m0, align 4
  store i32 2, ptr %m1, align 4
  store i32 1, ptr %m2, align 4
  store i32 0, ptr %m3, align 4
  br label %ch_done

ch_gen_init:
  %cn0 = getelementptr [4 x i8], ptr %ch_nm, i64 0, i64 0
  %cn1 = getelementptr [4 x i8], ptr %ch_nm, i64 0, i64 1
  %cn2 = getelementptr [4 x i8], ptr %ch_nm, i64 0, i64 2
  %cn3 = getelementptr [4 x i8], ptr %ch_nm, i64 0, i64 3
  store i8 67, ptr %cn0, align 1 ; 'C'
  store i8 0, ptr %cn3, align 1
  br label %ch_gen_loop
ch_gen_loop:
  %gi = phi i32 [ 0, %ch_gen_init ], [ %gi1, %ch_gen_step ]
  %gok = phi i32 [ 1, %ch_gen_init ], [ %gok_n, %ch_gen_step ]
  %gdone = icmp sge i32 %gi, %ch0
  br i1 %gdone, label %ch_done, label %ch_gen_step
ch_gen_step:
  %tens = sdiv i32 %gi, 10
  %ones = srem i32 %gi, 10
  %d1_32 = add i32 %tens, 48
  %d2_32 = add i32 %ones, 48
  %d1 = trunc i32 %d1_32 to i8
  %d2 = trunc i32 %d2_32 to i8
  store i8 %d1, ptr %cn1, align 1
  store i8 %d2, ptr %cn2, align 1
  %ge = call i32 @exr_push_ch_name(ptr %chb, ptr %cn0, i32 %ptype)
  %gok_n = and i32 %gok, %ge
  %gi64 = sext i32 %gi to i64
  %gmp = getelementptr [64 x i32], ptr %ch_map, i64 0, i64 %gi64
  store i32 %gi, ptr %gmp, align 4
  %gi1 = add i32 %gi, 1
  br label %ch_gen_loop

ch_done:
  %ch_ok = phi i32 [ %cy_ok, %ch_y ], [ %rgb_ok, %ch_rgb ], [ %rgba_ok, %ch_rgba ], [ %gok, %ch_gen_loop ]
  %e_nul = call i32 @exr_eb_push_u8(ptr %chb, i8 0)
  %ch_ok2 = and i32 %ch_ok, %e_nul
  %ch_good = icmp ne i32 %ch_ok2, 0
  br i1 %ch_good, label %emit_hdr, label %fail_eb

emit_hdr:
  %n_ch = add i32 %ch0, 0
  %cdp = getelementptr %struct.ExrBuf, ptr %chb, i64 0, i32 0
  %clp = getelementptr %struct.ExrBuf, ptr %chb, i64 0, i32 1
  %cd = load ptr, ptr %cdp, align 8
  %cl64 = load i64, ptr %clp, align 8
  %cl = trunc i64 %cl64 to i32
  %ha0 = call i32 @exr_push_attr(ptr %eb, ptr @s_channels, ptr @s_chlist, ptr %cd, i32 %cl)
  call void @exr_eb_free(ptr %chb)

  ; compression = 0 (NONE), 2 (ZIPS), or 3 (ZIP)
  %comp_u8 = trunc i32 %compression to i8
  store i8 %comp_u8, ptr %u8v, align 1
  %ha1 = call i32 @exr_push_attr(ptr %eb, ptr @s_compression, ptr @s_compression, ptr %u8v, i32 1)

  ; dataWindow & displayWindow
  %wm1 = sub i32 %w, 1
  %hm1 = sub i32 %h, 1
  %b0 = getelementptr [4 x i32], ptr %box, i64 0, i64 0
  %b1 = getelementptr [4 x i32], ptr %box, i64 0, i64 1
  %b2 = getelementptr [4 x i32], ptr %box, i64 0, i64 2
  %b3 = getelementptr [4 x i32], ptr %box, i64 0, i64 3
  store i32 0, ptr %b0, align 4
  store i32 0, ptr %b1, align 4
  store i32 %wm1, ptr %b2, align 4
  store i32 %hm1, ptr %b3, align 4
  %ha2 = call i32 @exr_push_attr(ptr %eb, ptr @s_dataWindow, ptr @s_box2i, ptr %b0, i32 16)
  %ha3 = call i32 @exr_push_attr(ptr %eb, ptr @s_displayWindow, ptr @s_box2i, ptr %b0, i32 16)

  ; lineOrder = 0 (INCREASING_Y)
  store i8 0, ptr %u8v, align 1
  %ha4 = call i32 @exr_push_attr(ptr %eb, ptr @s_lineOrder, ptr @s_lineOrder, ptr %u8v, i32 1)

  ; pixelAspectRatio = 1.0, screenWindowCenter = (0,0), screenWindowWidth = 1.0
  store float 1.0, ptr %f1, align 4
  %ha5 = call i32 @exr_push_attr(ptr %eb, ptr @s_par, ptr @s_float, ptr %f1, i32 4)
  %vz0 = getelementptr [2 x float], ptr %v2z, i64 0, i64 0
  %vz1 = getelementptr [2 x float], ptr %v2z, i64 0, i64 1
  store float 0.0, ptr %vz0, align 4
  store float 0.0, ptr %vz1, align 4
  %ha6 = call i32 @exr_push_attr(ptr %eb, ptr @s_swc, ptr @s_v2f, ptr %vz0, i32 8)
  %ha7 = call i32 @exr_push_attr(ptr %eb, ptr @s_sww, ptr @s_float, ptr %f1, i32 4)

  %h01 = and i32 %ha0, %ha1
  %h23 = and i32 %ha2, %ha3
  %h45 = and i32 %ha4, %ha5
  %h67 = and i32 %ha6, %ha7
  %h03 = and i32 %h01, %h23
  %h47 = and i32 %h45, %h67
  %h_all0 = and i32 %h03, %h47

  ; Optional renderTimeSeconds attribute (>= 0.0 emits, negative/NaN omits)
  %has_rt = fcmp oge float %render_time, 0.0
  br i1 %has_rt, label %emit_rt, label %hdr_end
emit_rt:
  store float %render_time, ptr %f1, align 4
  %ha_rt = call i32 @exr_push_attr(ptr %eb, ptr @s_rts, ptr @s_float, ptr %f1, i32 4)
  %h_all_rt = and i32 %h_all0, %ha_rt
  br label %hdr_end
hdr_end:
  %h_all = phi i32 [ %h_all0, %emit_hdr ], [ %h_all_rt, %emit_rt ]
  %e_end = call i32 @exr_eb_push_u8(ptr %eb, i8 0)
  %h_fin = and i32 %h_all, %e_end
  %h_good = icmp ne i32 %h_fin, 0
  br i1 %h_good, label %reserve_otbl, label %fail_eb

reserve_otbl:
  ; Compute n_chunks in i64 (lpb=16 for ZIP, 1 for NONE/ZIPS) and reserve offset table
  %lpb64 = select i1 %cmp_zip, i64 16, i64 1
  %h_pad0 = add i64 %h64, %lpb64
  %h_pad = sub i64 %h_pad0, 1
  %nc64 = sdiv i64 %h_pad, %lpb64
  %offsets_bytes = shl i64 %nc64, 3
  %blp_tbl = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 1
  %otbl_pos = load i64, ptr %blp_tbl, align 8
  %res_tbl = call i32 @exr_eb_push_zeros(ptr %eb, i64 %offsets_bytes)
  %rt_ok = icmp ne i32 %res_tbl, 0
  br i1 %rt_ok, label %encode_blocks, label %fail_eb

encode_blocks:
  %n_ch64 = sext i32 %n_ch to i64
  %row_bytes0 = mul i64 %w64, %n_ch64
  %row_bytes = mul i64 %row_bytes0, %bps
  %gt_hlpb = icmp sgt i64 %h64, %lpb64
  %eff_bl = select i1 %gt_hlpb, i64 %lpb64, i64 %h64
  %max_blk = mul i64 %row_bytes, %eff_bl
  %zcap0 = lshr i64 %max_blk, 8
  %zcap1 = add i64 %max_blk, %zcap0
  %zcap = add i64 %zcap1, 128
  %raw_blk = call ptr @lml_alloc_zero(i64 %max_blk)
  %offsets = call ptr @lml_alloc_zero(i64 %offsets_bytes)
  br i1 %cmp_none, label %alloc_chk, label %alloc_zbufs

alloc_zbufs:
  %tmp_blk_a = call ptr @lml_alloc_zero(i64 %max_blk)
  %zbuf_a = call ptr @lml_alloc_zero(i64 %zcap)
  %rn1_a = icmp eq ptr %tmp_blk_a, null
  %rn2_a = icmp eq ptr %zbuf_a, null
  %rn12_a = or i1 %rn1_a, %rn2_a
  br label %alloc_chk

alloc_chk:
  %tmp_blk = phi ptr [ null, %encode_blocks ], [ %tmp_blk_a, %alloc_zbufs ]
  %zbuf = phi ptr [ null, %encode_blocks ], [ %zbuf_a, %alloc_zbufs ]
  %rn12 = phi i1 [ false, %encode_blocks ], [ %rn12_a, %alloc_zbufs ]
  %rn0 = icmp eq ptr %raw_blk, null
  %rn3 = icmp eq ptr %offsets, null
  %rna = or i1 %rn0, %rn3
  %r_any = or i1 %rna, %rn12
  br i1 %r_any, label %fail_blks, label %blk_loop

blk_loop:
  %ck64 = phi i64 [ 0, %alloc_chk ], [ %ck64_1, %blk_next ]
  %ck_done = icmp sge i64 %ck64, %nc64
  br i1 %ck_done, label %finalize, label %pack_blk

pack_blk:
  %y0_64 = mul i64 %ck64, %lpb64
  %y0 = trunc i64 %y0_64 to i32
  %rem_y64 = sub i64 %h64, %y0_64
  %gt_lpb = icmp sgt i64 %rem_y64, %lpb64
  %blines64 = select i1 %gt_lpb, i64 %lpb64, i64 %rem_y64
  %blines = trunc i64 %blines64 to i32
  %uncomp = mul i64 %blines64, %row_bytes

  ; Record 64-bit chunk offset
  %cur_pos64 = load i64, ptr %blp_tbl, align 8
  %ofp = getelementptr i64, ptr %offsets, i64 %ck64
  store i64 %cur_pos64, ptr %ofp, align 8

  ; Pack planar channels per scanline
  br label %ly_loop
ly_loop:
  %ly = phi i32 [ 0, %pack_blk ], [ %ly1, %ly_next ]
  %wpos = phi i64 [ 0, %pack_blk ], [ %wpos_l, %ly_next ]
  %ly_done = icmp sge i32 %ly, %blines
  br i1 %ly_done, label %comp_blk, label %ch_loop
ch_loop:
  %ci = phi i32 [ 0, %ly_loop ], [ %ci1, %ch_next ]
  %wp_c = phi i64 [ %wpos, %ly_loop ], [ %wp_x, %ch_next ]
  %ci_done = icmp sge i32 %ci, %n_ch
  br i1 %ci_done, label %ly_next, label %ch_body
ch_body:
  %ci64 = sext i32 %ci to i64
  %mp = getelementptr [64 x i32], ptr %ch_map, i64 0, i64 %ci64
  %src_c = load i32, ptr %mp, align 4
  %sy = add i32 %y0, %ly
  br label %x_loop
x_loop:
  %x = phi i32 [ 0, %ch_body ], [ %x1, %x_next ]
  %wp_x = phi i64 [ %wp_c, %ch_body ], [ %wp_n, %x_next ]
  %x_done = icmp sge i32 %x, %w
  br i1 %x_done, label %ch_next, label %x_store
x_store:
  %fv = call float @lml_img_get_channel(ptr %img, i32 %x, i32 %sy, i32 %src_c, i32 1)
  %dp = getelementptr i8, ptr %raw_blk, i64 %wp_x
  br i1 %use_half, label %st_h, label %st_f
st_h:
  %h16 = call i16 @lml_f32_to_half(float %fv)
  store i16 %h16, ptr %dp, align 1
  br label %x_next
st_f:
  store float %fv, ptr %dp, align 1
  br label %x_next
x_next:
  %wp_n = add i64 %wp_x, %bps
  %x1 = add i32 %x, 1
  br label %x_loop
ch_next:
  %ci1 = add i32 %ci, 1
  br label %ch_loop
ly_next:
  %wpos_l = phi i64 [ %wp_c, %ch_loop ]
  %ly1 = add i32 %ly, 1
  br label %ly_loop

comp_blk:
  br i1 %cmp_none, label %chk_emit_sz, label %comp_zlib

comp_zlib:
  call void @exr_predict_encode(ptr %raw_blk, ptr %tmp_blk, i64 %uncomp)
  %zok = call i32 @lml_zlib_compress(ptr %tmp_blk, i64 %uncomp, ptr %zbuf, i64 %zcap, ptr %zlen)
  %zl = load i64, ptr %zlen, align 8
  %z_ok = icmp ne i32 %zok, 0
  %smaller = icmp slt i64 %zl, %uncomp
  %use_z_z = and i1 %z_ok, %smaller
  %emit_sz_z = select i1 %use_z_z, i64 %zl, i64 %uncomp
  br label %chk_emit_sz

chk_emit_sz:
  %use_z = phi i1 [ false, %comp_blk ], [ %use_z_z, %comp_zlib ]
  %emit_sz64 = phi i64 [ %uncomp, %comp_blk ], [ %emit_sz_z, %comp_zlib ]
  ; OpenEXR block packed_size is signed 32-bit int
  %sz_ok0 = icmp sge i64 %emit_sz64, 0
  %sz_ok1 = icmp sle i64 %emit_sz64, 2147483647
  %sz_ok = and i1 %sz_ok0, %sz_ok1
  br i1 %sz_ok, label %emit_blk, label %fail_blks

emit_blk:
  %bh0 = getelementptr [2 x i32], ptr %blk_hdr, i64 0, i64 0
  %bh1 = getelementptr [2 x i32], ptr %blk_hdr, i64 0, i64 1
  store i32 %y0, ptr %bh0, align 4
  %emit_sz32 = trunc i64 %emit_sz64 to i32
  store i32 %emit_sz32, ptr %bh1, align 4
  %e_bh = call i32 @exr_eb_push_bytes(ptr %eb, ptr %bh0, i64 8)
  %emit_ptr = select i1 %use_z, ptr %zbuf, ptr %raw_blk
  %e_bd = call i32 @exr_eb_push_bytes(ptr %eb, ptr %emit_ptr, i64 %emit_sz64)
  %e_blk = and i32 %e_bh, %e_bd
  %eb_ok = icmp ne i32 %e_blk, 0
  br i1 %eb_ok, label %blk_next, label %fail_blks

blk_next:
  %ck64_1 = add i64 %ck64, 1
  br label %blk_loop

finalize:
  call void @lml_free(ptr %raw_blk)
  call void @lml_free(ptr %tmp_blk)
  call void @lml_free(ptr %zbuf)
  ; Verify offset-table bounds before patching
  %bdp = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 0
  %bd = load ptr, ptr %bdp, align 8
  %tot = load i64, ptr %blp_tbl, align 8
  %bd_nn = icmp ne ptr %bd, null
  %tot_ge = icmp sge i64 %tot, %otbl_pos
  %f_ok0 = and i1 %bd_nn, %tot_ge
  br i1 %f_ok0, label %chk_otbl_fit, label %fail_fin
chk_otbl_fit:
  %rem_tot = sub i64 %tot, %otbl_pos
  %fit_o = icmp sge i64 %rem_tot, %offsets_bytes
  br i1 %fit_o, label %patch_ok, label %fail_fin
patch_ok:
  %otbl_dst = getelementptr i8, ptr %bd, i64 %otbl_pos
  call void @llvm.memcpy.p0.p0.i64(ptr %otbl_dst, ptr %offsets, i64 %offsets_bytes, i1 false)
  call void @lml_free(ptr %offsets)
  ; Transfer ownership of %eb buffer directly to caller (caller frees via @lml_free)
  store ptr %bd, ptr %out_buf, align 8
  store i64 %tot, ptr %out_len, align 8
  ret i32 1

fail_fin:
  call void @lml_free(ptr %offsets)
  call void @exr_eb_free(ptr %eb)
  ret i32 0

fail_blks:
  call void @lml_free(ptr %raw_blk)
  call void @lml_free(ptr %tmp_blk)
  call void @lml_free(ptr %zbuf)
  call void @lml_free(ptr %offsets)
  br label %fail_eb

fail_eb:
  call void @exr_eb_free(ptr %chb)
  call void @exr_eb_free(ptr %eb)
  br label %ret0

ret0:
  ret i32 0
}

define dso_local i32 @lml_exr_encode(ptr %img, ptr %out_buf, ptr %out_len) nounwind {
entry:
  %rt_bits = load atomic i32, ptr @g_exr_render_time monotonic, align 4
  %rt_val = bitcast i32 %rt_bits to float
  %ok = call i32 @lml_exr_encode_ex(ptr %img, i32 3, float %rt_val, ptr %out_buf, ptr %out_len)
  ret i32 %ok
}

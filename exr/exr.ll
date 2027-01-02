; lml-ext/exr (exr.ll) -- Zero-CRT pure LLVM IR OpenEXR 2.0 scanline decoder & encoder.
; Decoder: NO_COMPRESSION (0), RLE (1), ZIPS (2), ZIP (3), plus extended codecs
;          (PIZ/PXR24/DWAA/DWAB) & tiled/multipart via exr_dwa.ll; HALF/FLOAT/UINT channels;
;          canonical RGB/RGBA/Y or arbitrary 1..64 channel mapping; optional parallel hooks.
; Encoder: OpenEXR 2.0 NO_COMPRESSION (0) / ZIPS (2) / ZIP (3) Float/Half writer with
;          checked 64-bit growable buffer and full 1..64 channel support.

%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }
%struct.ExrBuf = type { ptr, i64, i64 }
; Private part-0 metadata shared by the two readers (see also the companion module).
; Table start/end, width, height, ymin, channel count, compression, tile width/height
; (zero for scanlines), multipart flag, preferred image format.
%struct.LmlExrMetadata = type { i32, i32, [4 x i32], [4 x i32], [8 x float], float, i32, float }
%struct.ExrHeader = type { i64, i64, i32, i32, i32, i32, i32, i32, i32, i32, i32, i64 }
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
declare i32 @lml_str_len(ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1)

declare i32 @lml_zlib_decompress(ptr, i64, ptr, i64, ptr)
declare i32 @lml_zlib_compress(ptr, i64, ptr, i64, ptr)
declare float @lml_half_to_f32(i16)
declare i32 @lml_img_init(ptr, i32, i32, i32, i32, i32)
declare void @lml_img_free(ptr)
declare float @lml_img_get_channel(ptr, i32, i32, i32, i32)
declare i32 @lml_exr_lines_per_block(i32)
declare i32 @lml_exr_decompress_block(i32, ptr, i64, ptr, i64, ptr, i32, i32, i32)
declare hidden i32 @exr_read_headers(ptr, i64, ptr, ptr, ptr)
declare hidden i32 @exr_scatter_chunks(ptr, i64, ptr, ptr, ptr, ptr, i1)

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

; Optional parallel execution hooks (set via @lml_exr_set_global_parallel_hooks; null = sequential)
@g_exr_parallel_for = internal global ptr null, align 8
@g_exr_num_threads = internal global ptr null, align 8
@g_exr_yield = internal global ptr null, align 8

; API: Install process-wide parallel, thread-count and yield callbacks while idle. Pass three nulls to reset; keep callbacks live during use.
define dso_local void @lml_exr_set_global_parallel_hooks(ptr %parallel_for_fn, ptr %num_threads_fn, ptr %yield_fn) nounwind {
entry:
  store atomic ptr %parallel_for_fn, ptr @g_exr_parallel_for release, align 8
  store atomic ptr %num_threads_fn, ptr @g_exr_num_threads release, align 8
  store atomic ptr %yield_fn, ptr @g_exr_yield release, align 8
  ret void
}

; API: Invoke the configured EXR yield policy during a wait. Does not synchronize access to data.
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

; Persistent process default for lml_exr_encode. Pass -1 to omit the attribute.
; API: Change the persistent default for exr_encode while idle. Use seconds, or -1 to omit the attribute.
define dso_local void @lml_exr_set_default_render_time_sec(float %sec) nounwind {
entry:
  %bits = bitcast float %sec to i32
  store atomic i32 %bits, ptr @g_exr_render_time monotonic, align 4
  ret void
}

; ============================================================================
; Checked 64-bit Growable Byte Buffer (No 128 MiB Cap)
; ============================================================================

define internal void @exr_eb_init(ptr captures(none) %eb) nounwind {
entry:
  %p0 = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 0
  %p1 = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 1
  %p2 = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 2
  store ptr null, ptr %p0, align 8
  store i64 0, ptr %p1, align 8
  store i64 0, ptr %p2, align 8
  ret void
}

define internal void @exr_eb_free(ptr captures(none) %eb) nounwind {
entry:
  %p0 = getelementptr %struct.ExrBuf, ptr %eb, i64 0, i32 0
  %d = load ptr, ptr %p0, align 8
  call void @lml_free(ptr %d)
  call void @exr_eb_init(ptr %eb)
  ret void
}

define internal i32 @exr_eb_reserve(ptr captures(none) %eb, i64 %add) nounwind {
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

define internal i32 @exr_eb_push_bytes(ptr captures(none) %eb, ptr %src, i64 %n) nounwind {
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

define internal i32 @exr_eb_push_u8(ptr captures(none) %eb, i8 %v) nounwind {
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

define internal i32 @exr_eb_push_zeros(ptr captures(none) %eb, i64 %n) nounwind {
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
define internal void @exr_reconstruct(ptr captures(none) %tmp, ptr captures(none) %dst, i64 %n) nounwind {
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
define internal void @exr_predict_encode(ptr captures(none) %src, ptr captures(none) %tmp, i64 %n) nounwind {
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

define internal i32 @exr_rle_decompress(ptr captures(none) %src, i64 %src_len, ptr captures(none) %dst, i64 %dst_cap) nounwind {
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
define internal i32 @map_exr_channel(ptr captures(none) %name) nounwind memory(read) {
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

; ============================================================================
; OpenEXR 2.0 Decoder (Scanline + Tiled + Multipart; NONE/RLE/ZIPS/ZIP/PIZ/PXR24/DWAA/DWAB)
; ============================================================================

; Parallel/serial scanline chunk decoder worker
define internal void @exr_decode_chunk_range(i64 %c0, i64 %c1, i32 %tid, ptr captures(none) %vctx) nounwind {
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
  ; Logical table indices are increasing even for decreasing file order.
  %expected_row = mul i64 %ck64, %lpb64
  %r0_ok = icmp eq i64 %row0_64, %expected_row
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
  %is_dwa8 = icmp eq i32 %comp, 8
  %is_dwa9 = icmp eq i32 %comp, 9
  %is_dwa = or i1 %is_dwa8, %is_dwa9
  %not_dwa = xor i1 %is_dwa, true
  %eq_raw1 = icmp eq i64 %psize, %uncomp_sz
  %is_raw1 = and i1 %eq_raw1, %not_dwa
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
  store i64 0, ptr %zlen, align 8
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

  ; The shared header selects HALF output only for all-HALF images.
  %pt_is_f = icmp eq i32 %pt, 2
  br i1 %pt_is_f, label %px_ff_loop, label %chk_fast_hh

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
  br i1 %use_fl, label %px_loop, label %px_hh_loop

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
  %x = phi i64 [ 0, %chk_fast_hh ], [ %x1, %st_px ]
  %x_done = icmp sge i64 %x, %w64
  br i1 %x_done, label %ch_next, label %px_val

px_val:
  br i1 %pt_is_h, label %ld_h, label %ld_u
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
st_px:
  %val = phi float [ %hf_v, %ld_h ], [ %uf_v, %ld_u ]
  %px_c = mul i64 %x, %och64
  %dst_idx = add i64 %dst_row_ch, %px_c
  %dfp = getelementptr float, ptr %dst_pix, i64 %dst_idx
  store float %val, ptr %dfp, align 4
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

; API: Decode EXR bytes into a fresh LmlImage. On success (1) release pixels with `lml_img_free`; input bytes remain caller-owned.
define dso_local i32 @lml_exr_decode(ptr %buf, i64 %len, ptr %out_img) nounwind {
entry:
  %r = call i32 @lml_exr_decode_with_metadata(ptr %buf, i64 %len, ptr %out_img, ptr null)
  ret i32 %r
}

; API: Decode bytes into a fresh image plus EXR metadata. On success release the pixels with `lml_img_free`.
define dso_local i32 @lml_exr_decode_with_metadata(ptr %buf, i64 %len, ptr %out_img, ptr %metadata) nounwind {
entry:
  %ch_types = alloca [64 x i32], align 4
  %ch_dst = alloca [64 x i32], align 4
  %ch_bps = alloca [64 x i32], align 4
  %ch_descs = alloca [64 x %struct.LmlExrChannelDesc], align 8
  %dctx = alloca %struct.ExrDecCtx, align 8
  %err_flag = alloca i32, align 4
  %header = alloca %struct.ExrHeader, align 8
  %out_nn = icmp ne ptr %out_img, null
  br i1 %out_nn, label %parse, label %fail
parse:
  %status = call i32 @exr_read_headers(ptr %buf, i64 %len, ptr %header, ptr %ch_descs, ptr %metadata)
  %valid = icmp ne i32 %status, 0
  br i1 %valid, label %after_hdr, label %fail
after_hdr:
  %meta = load %struct.ExrHeader, ptr %header, align 8
  %otbl_off = extractvalue %struct.ExrHeader %meta, 0
  %otbl_end = extractvalue %struct.ExrHeader %meta, 1
  %w = extractvalue %struct.ExrHeader %meta, 2
  %h = extractvalue %struct.ExrHeader %meta, 3
  %ymin = extractvalue %struct.ExrHeader %meta, 4
  %n_ch = extractvalue %struct.ExrHeader %meta, 5
  %comp = extractvalue %struct.ExrHeader %meta, 6
  %tw = extractvalue %struct.ExrHeader %meta, 7
  %mp = extractvalue %struct.ExrHeader %meta, 9
  %fmt_v = extractvalue %struct.ExrHeader %meta, 10
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %ymin64 = sext i32 %ymin to i64
  %use_fl = icmp eq i32 %fmt_v, 2
  %out_ch = add i32 %n_ch, 0
  br label %map_loop

; The parser has already sorted and deduplicated the descriptors.
map_loop:
  %ci = phi i64 [ 0, %after_hdr ], [ %ci1, %map_loop ]
  %rm = phi i32 [ 0, %after_hdr ], [ %rgba_mask, %map_loop ]
  %cd = getelementptr %struct.LmlExrChannelDesc, ptr %ch_descs, i64 %ci
  %name = load ptr, ptr %cd, align 8
  %pt = getelementptr %struct.LmlExrChannelDesc, ptr %cd, i64 0, i32 1
  %ptype = load i32, ptr %pt, align 4
  %is_half = icmp eq i32 %ptype, 1
  %bps = select i1 %is_half, i32 2, i32 4
  %didx = call i32 @map_exr_channel(ptr %name)
  %is_std = icmp sge i32 %didx, 0
  %shift = select i1 %is_std, i32 %didx, i32 4
  %bit = shl i32 1, %shift
  %rgba_mask = or i32 %rm, %bit
  %tp_arr = getelementptr i32, ptr %ch_types, i64 %ci
  %dp_arr = getelementptr i32, ptr %ch_dst, i64 %ci
  %bp_arr = getelementptr i32, ptr %ch_bps, i64 %ci
  store i32 %ptype, ptr %tp_arr, align 4
  store i32 %didx, ptr %dp_arr, align 4
  store i32 %bps, ptr %bp_arr, align 4
  %ci1 = add i64 %ci, 1
  %ci32 = trunc i64 %ci1 to i32
  %more = icmp ult i32 %ci32, %n_ch
  br i1 %more, label %map_loop, label %setup_decode

setup_decode:
  %is_c3 = icmp eq i32 %n_ch, 3
  %is_m7 = icmp eq i32 %rgba_mask, 7
  %exact_rgb = and i1 %is_c3, %is_m7
  %is_c4 = icmp eq i32 %n_ch, 4
  %is_m15 = icmp eq i32 %rgba_mask, 15
  %exact_rgba = and i1 %is_c4, %is_m15
  %use_std_map = or i1 %exact_rgb, %exact_rgba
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
  br i1 %bmore, label %bps_loop, label %init_img

init_img:
  %iok = call i32 @lml_img_init(ptr %out_img, i32 %w, i32 %h, i32 %out_ch, i32 %fmt_v, i32 0)
  %ok_i = icmp ne i32 %iok, 0
  br i1 %ok_i, label %alloc_bufs, label %fail

alloc_bufs:
  %pixp = getelementptr %struct.LmlImage, ptr %out_img, i64 0, i32 6
  %dst_pix = load ptr, ptr %pixp, align 8
  %layout = or i32 %tw, %mp
  %scan = icmp eq i32 %layout, 0
  br i1 %scan, label %scanline, label %tiled_or_mp

tiled_or_mp:
  %native_half = xor i1 %use_fl, true
  %scattered = call i32 @exr_scatter_chunks(ptr %buf, i64 %len, ptr %header, ptr %ch_descs, ptr %ch_dst, ptr %dst_pix, i1 %native_half)
  %good = icmp ne i32 %scattered, 0
  br i1 %good, label %decode_ok, label %fail_free

scanline:
  %lpb = call i32 @lml_exr_lines_per_block(i32 %comp)
  %lpb64 = zext i32 %lpb to i64
  %table_size = sub i64 %otbl_end, %otbl_off
  %n_chunks64 = lshr i64 %table_size, 3
  ; Clamp effective block height to min(lpb, h)
  %gt_h = icmp sgt i64 %lpb64, %h64
  %eff_h64 = select i1 %gt_h, i64 %h64, i64 %lpb64
  %row_bytes = mul i64 %w64, %bpp_n
  %max_blk_bytes = mul i64 %row_bytes, %eff_h64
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

define internal i32 @exr_push_attr(ptr captures(none) %eb, ptr %name, ptr %type, ptr %val, i32 %sz) nounwind {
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

define internal i32 @exr_push_ch_name(ptr captures(none) %cb, ptr %name, i32 %ptype) nounwind {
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

define internal i32 @exr_push_ch_entry(ptr captures(none) %cb, i8 %ch_char, i32 %ptype) nounwind {
entry:
  %nm = alloca [2 x i8], align 1
  %p0 = getelementptr [2 x i8], ptr %nm, i64 0, i64 0
  %p1 = getelementptr [2 x i8], ptr %nm, i64 0, i64 1
  store i8 %ch_char, ptr %p0, align 1
  store i8 0, ptr %p1, align 1
  %ok = call i32 @exr_push_ch_name(ptr %cb, ptr %p0, i32 %ptype)
  ret i32 %ok
}

; API: Select compression and seconds for this call only. On success free the allocated bytes with `lml_free`.
define dso_local i32 @lml_exr_encode_with_compression_and_time(ptr %img, i32 %compression, float %render_time, ptr %out_buf, ptr %out_len) nounwind {
entry:
  %r = call i32 @encode_metadata(ptr %img, i32 %compression, float %render_time, ptr @empty_metadata, ptr null, ptr null, ptr %out_buf, ptr %out_len)
  ret i32 %r
}

@empty_metadata = private constant %struct.LmlExrMetadata zeroinitializer, align 4
@md_chromaticities = private unnamed_addr constant [15 x i8] c"chromaticities\00", align 1
@md_samplesPerPixel = private unnamed_addr constant [16 x i8] c"samplesPerPixel\00", align 1
@md_MSE = private unnamed_addr constant [4 x i8] c"MSE\00", align 1
@md_int = private unnamed_addr constant [4 x i8] c"int\00", align 1

@md_worldToCamera = private unnamed_addr constant [14 x i8] c"worldToCamera\00", align 1
@md_worldToNDC = private unnamed_addr constant [11 x i8] c"worldToNDC\00", align 1
@md_m44f = private unnamed_addr constant [5 x i8] c"m44f\00", align 1

; All supported targets are little-endian. Copy the 16 binary32 values
; exactly in the supplied file order, with no arithmetic or transpose.
define internal i1 @exr_push_transform(ptr captures(none) %eb, ptr %name, ptr %matrix) nounwind {
entry:
  %absent = icmp eq ptr %matrix, null
  br i1 %absent, label %omit, label %emit
omit:
  ret i1 true
emit:
  %wrote = call i32 @exr_push_attr(ptr %eb, ptr %name, ptr @md_m44f, ptr %matrix, i32 64)
  %ok = icmp ne i32 %wrote, 0
  ret i1 %ok
}

; API: Borrow the image and initialized metadata with explicit compression. Check success and free the encoded allocation with `lml_free`.
define dso_local i32 @lml_exr_encode_with_metadata(ptr %img, i32 %compression, ptr %metadata, ptr %out_buf, ptr %out_len) nounwind {
entry:
  %r = call i32 @lml_exr_encode_with_transforms(ptr %img, i32 %compression, ptr %metadata, ptr null, ptr null, ptr %out_buf, ptr %out_len)
  ret i32 %r
}

; API: Encode with optional metadata and camera transforms. Supply null or 16 borrowed floats in file order for each of `worldToCamera` and `worldToNDC`. Free the result with `lml_free` on success (1).
define dso_local i32 @lml_exr_encode_with_transforms(ptr %img, i32 %compression, ptr %metadata, ptr %world_to_camera, ptr %world_to_ndc, ptr %out_buf, ptr %out_len) nounwind {
entry:
  %missing = icmp eq ptr %metadata, null
  %md = select i1 %missing, ptr @empty_metadata, ptr %metadata
  %flags = load i32, ptr %md, align 4
  %bit = and i32 %flags, 8
  %has = icmp ne i32 %bit, 0
  %p = getelementptr %struct.LmlExrMetadata, ptr %md, i64 0, i32 5
  %time = load float, ptr %p, align 4
  %rt = select i1 %has, float %time, float -1.0
  %r = call i32 @encode_metadata(ptr %img, i32 %compression, float %rt, ptr %md, ptr %world_to_camera, ptr %world_to_ndc, ptr %out_buf, ptr %out_len)
  ret i32 %r
}

; Inclusive dimensions. Widen before subtracting coordinates.
define internal <2 x i64> @exr_extent(ptr captures(none) %box) nounwind memory(argmem: read) {
entry:
  %max = getelementptr i32, ptr %box, i64 2
  %lo = load <2 x i32>, ptr %box, align 4
  %hi = load <2 x i32>, ptr %max, align 4
  %l = sext <2 x i32> %lo to <2 x i64>
  %h = sext <2 x i32> %hi to <2 x i64>
  %diff = sub <2 x i64> %h, %l
  %size = add <2 x i64> %diff, <i64 1, i64 1>
  ret <2 x i64> %size
}

declare i1 @llvm.vector.reduce.and.v2i1(<2 x i1>)

define internal i32 @encode_metadata(ptr %img, i32 %compression, float %render_time, ptr %md, ptr %world_to_camera, ptr %world_to_ndc, ptr %out_buf, ptr %out_len) nounwind {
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
  %fmt_ok = icmp ule i32 %fmt, 2
  %valid_input = and i1 %wh_ok, %fmt_ok
  br i1 %valid_input, label %check_bytes, label %ret0

check_bytes:
  ; Bounded above by 2^30 pixels * 64 channels * 4 bytes, including U8
  ; inputs which expand to FLOAT only after the read.
  %input_ch = zext i32 %ch0 to i64
  %samples = mul i64 %wh64, %input_ch
  %input_shift = zext i32 %fmt to i64
  %required = shl i64 %samples, %input_shift
  %p7 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 7
  %byte_len = load i64, ptr %p7, align 8
  %fits = icmp sle i64 %required, %byte_len
  br i1 %fits, label %init_enc, label %ret0

init_enc:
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
  %flags = load i32, ptr %md, align 4
  %dw_bit = and i32 %flags, 1
  %bv = and i32 %flags, 2
  %hd = icmp ne i32 %dw_bit, 0
  %hv = icmp ne i32 %bv, 0
  %data = getelementptr %struct.LmlExrMetadata, ptr %md, i64 0, i32 2
  %display = getelementptr %struct.LmlExrMetadata, ptr %md, i64 0, i32 3
  %dw = select i1 %hd, ptr %data, ptr %box
  %vw = select i1 %hv, ptr %display, ptr %box
  %yminp = getelementptr i32, ptr %dw, i64 1
  %ymin = load i32, ptr %yminp, align 4
  %ds = call <2 x i64> @exr_extent(ptr %dw)
  %vs = call <2 x i64> @exr_extent(ptr %vw)
  %dims = call <2 x i64> @exr_extent(ptr %box)
  %matches = icmp eq <2 x i64> %ds, %dims
  %ordered = icmp sgt <2 x i64> %vs, zeroinitializer
  %valid = and <2 x i1> %matches, %ordered
  %windows = call i1 @llvm.vector.reduce.and.v2i1(<2 x i1> %valid)
  br i1 %windows, label %init_buffer, label %ret0
init_buffer:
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

  %ha2 = call i32 @exr_push_attr(ptr %eb, ptr @s_dataWindow, ptr @s_box2i, ptr %dw, i32 16)
  %ha3 = call i32 @exr_push_attr(ptr %eb, ptr @s_displayWindow, ptr @s_box2i, ptr %vw, i32 16)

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
  %bit4 = and i32 %flags, 4
  %has4 = icmp ne i32 %bit4, 0
  br i1 %has4, label %emit4, label %next4
emit4:
  %attr4 = getelementptr %struct.LmlExrMetadata, ptr %md, i64 0, i32 4
  %wrote4 = call i32 @exr_push_attr(ptr %eb, ptr @md_chromaticities, ptr @md_chromaticities, ptr %attr4, i32 32)
  %good4 = icmp ne i32 %wrote4, 0
  br i1 %good4, label %next4, label %fail_eb
next4:
  %bit6 = and i32 %flags, 16
  %has6 = icmp ne i32 %bit6, 0
  br i1 %has6, label %emit6, label %next6
emit6:
  %attr6 = getelementptr %struct.LmlExrMetadata, ptr %md, i64 0, i32 6
  %wrote6 = call i32 @exr_push_attr(ptr %eb, ptr @md_samplesPerPixel, ptr @md_int, ptr %attr6, i32 4)
  %good6 = icmp ne i32 %wrote6, 0
  br i1 %good6, label %next6, label %fail_eb
next6:
  %bit7 = and i32 %flags, 32
  %has7 = icmp ne i32 %bit7, 0
  br i1 %has7, label %emit7, label %next7
emit7:
  %attr7 = getelementptr %struct.LmlExrMetadata, ptr %md, i64 0, i32 7
  %wrote7 = call i32 @exr_push_attr(ptr %eb, ptr @md_MSE, ptr @s_float, ptr %attr7, i32 4)
  %good7 = icmp ne i32 %wrote7, 0
  br i1 %good7, label %next7, label %fail_eb
next7:
  %camera_ok = call i1 @exr_push_transform(ptr %eb, ptr @md_worldToCamera, ptr %world_to_camera)
  br i1 %camera_ok, label %emit_ndc, label %fail_eb
emit_ndc:
  %ndc_ok = call i1 @exr_push_transform(ptr %eb, ptr @md_worldToNDC, ptr %world_to_ndc)
  br i1 %ndc_ok, label %end_attributes, label %fail_eb
end_attributes:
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
  %dp = getelementptr i8, ptr %raw_blk, i64 %wp_x
  br i1 %use_half, label %st_h, label %st_f
st_h:
  ; Preserve all HALF payloads, including signaling NaNs.
  %sy64 = zext i32 %sy to i64
  %x64 = zext i32 %x to i64
  %sc64 = zext i32 %src_c to i64
  %row = mul i64 %sy64, %w64
  %pixel = add i64 %row, %x64
  %base = mul i64 %pixel, %input_ch
  %idx = add i64 %base, %sc64
  %hp = getelementptr i16, ptr %pix_ptr, i64 %idx
  %h16 = load i16, ptr %hp, align 1
  store i16 %h16, ptr %dp, align 1
  br label %x_next
st_f:
  %fv = call float @lml_img_get_channel(ptr %img, i32 %x, i32 %sy, i32 %src_c, i32 1)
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
  store i64 0, ptr %zlen, align 8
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
  %file_y = add i32 %y0, %ymin
  store i32 %file_y, ptr %bh0, align 4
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

; API: Encode a borrowed image as EXR. On success (1) use the byte length and release the resulting allocation with `lml_free`.
define dso_local i32 @lml_exr_encode(ptr %img, ptr %out_buf, ptr %out_len) nounwind {
entry:
  %rt_bits = load atomic i32, ptr @g_exr_render_time monotonic, align 4
  %rt_val = bitcast i32 %rt_bits to float
  %ok = call i32 @lml_exr_encode_with_compression_and_time(ptr %img, i32 3, float %rt_val, ptr %out_buf, ptr %out_len)
  ret i32 %ok
}

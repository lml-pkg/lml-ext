; lml-ext/img (png.ll) -- Portable Zero-CRT PNG decoder & encoder.
; Decoder: IHDR, PLTE, tRNS, single/multi-IDAT (zero-copy single-IDAT), IEND with IEEE CRC32 validation;
;          bit depths 1/2/4/8/16; color types 0 (Gray), 2 (RGB), 3 (Indexed),
;          4 (Gray+A), 6 (RGBA); specialized SIMD scanline unfiltering & single-pass in-place compaction.
; Encoder: 8-bit sRGB (linear alpha) PNG with U8 sRGB fast-path, SIMD Sub filter, zlib DEFLATE, zero-copy output.

%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }
%struct.LmlByteBuf = type { ptr, i32, i32 }

declare ptr @lml_alloc(i64)
declare void @lml_free(ptr)
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_reserve(ptr, i32)
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memmove.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1)
declare i32 @llvm.bswap.i32(i32)
declare i32 @llvm.abs.i32(i32, i1)
declare <4 x i16> @llvm.abs.v4i16(<4 x i16>, i1)
declare <4 x i16> @llvm.smin.v4i16(<4 x i16>, <4 x i16>)
declare <8 x i16> @llvm.abs.v8i16(<8 x i16>, i1)
declare { i64, i1 } @llvm.umul.with.overflow.i64(i64, i64)
declare { i64, i1 } @llvm.uadd.with.overflow.i64(i64, i64)

declare i32 @lml_crc32(ptr, i64, i32)
declare i32 @lml_zlib_decompress(ptr, i64, ptr, i64, ptr)
declare i32 @lml_zlib_compress(ptr, i64, ptr, i64, ptr)
declare i32 @lml_img_init(ptr, i32, i32, i32, i32, i32)
declare void @lml_img_free(ptr)
declare float @lml_img_get_channel(ptr, i32, i32, i32, i32)
declare float @lml_linear_to_srgb(float)
declare float @lml_srgb_to_linear(float)
declare i16 @lml_f32_to_half(float)
declare float @lml_fclamp(float, float, float)
declare float @llvm.fmuladd.f32(float, float, float)

@c_png_sig = private constant [8 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10 ], align 1
@c_ihdr = private constant [4 x i8] c"IHDR", align 1
@c_srgb = private constant [4 x i8] c"sRGB", align 1
@c_idat = private constant [4 x i8] c"IDAT", align 1
@c_iend = private constant [4 x i8] c"IEND", align 1

; ============================================================================
; PNG Scanline Unfilter Helpers (Specialized SIMD per filter type & bpp)
; ============================================================================

define internal i32 @paeth_pred(i32 %a, i32 %b, i32 %c) nounwind memory(none) {
entry:
  %d1 = sub nsw i32 %b, %c
  %d2 = sub nsw i32 %a, %c
  %d3 = add nsw i32 %d1, %d2
  %pa = call i32 @llvm.abs.i32(i32 %d1, i1 true)
  %pb = call i32 @llvm.abs.i32(i32 %d2, i1 true)
  %pc = call i32 @llvm.abs.i32(i32 %d3, i1 true)
  %le_ab = icmp sle i32 %pa, %pb
  %le_ac = icmp sle i32 %pa, %pc
  %pick_a = and i1 %le_ab, %le_ac
  %le_bc = icmp sle i32 %pb, %pc
  %bc = select i1 %le_bc, i32 %b, i32 %c
  %res = select i1 %pick_a, i32 %a, i32 %bc
  ret i32 %res
}

; Complement-domain PNG Average pixel step:
; floor((a+b)/2) = ~pavgb(~a, ~b)  =>  ~dst = pavgb(~a, ~b) - src (emits vpavgb/urhadd + sub, 2-cycle latency)
define internal <4 x i8> @avg_step_v4i8(<4 x i8> %na, <4 x i8> %sv, <4 x i8> %nb) alwaysinline nounwind memory(none) {
entry:
  %na16 = zext <4 x i8> %na to <4 x i16>
  %nb16 = zext <4 x i8> %nb to <4 x i16>
  %sum0 = add nuw <4 x i16> %na16, %nb16
  %sum1 = add nuw <4 x i16> %sum0, <i16 1, i16 1, i16 1, i16 1>
  %avg16 = lshr <4 x i16> %sum1, <i16 1, i16 1, i16 1, i16 1>
  %avg8 = trunc <4 x i16> %avg16 to <4 x i8>
  %ndst = sub <4 x i8> %avg8, %sv
  ret <4 x i8> %ndst
}

; 16-bit SIMD PNG Paeth pixel step via @llvm.abs.v4i16 + @llvm.smin.v4i16 (ties: a < b < c).
; Precomputed %d1 = b - c, %pa = |b - c|, %bs = (b + s) & 255, %cs = (c + s) & 255 keep all
; b/c/s work off the serial %a dependency chain; int_min_poison=false preserves 1-cycle signed pcmpgtw.
define internal <4 x i16> @paeth_step_v4i16(<4 x i16> %a, <4 x i16> %c, <4 x i16> %s, <4 x i16> %d1, <4 x i16> %pa, <4 x i16> %bs, <4 x i16> %cs) alwaysinline nounwind memory(none) {
entry:
  %d2 = sub nsw <4 x i16> %a, %c
  %d3 = add nsw <4 x i16> %d1, %d2
  %pb = call <4 x i16> @llvm.abs.v4i16(<4 x i16> %d2, i1 false)
  %pc = call <4 x i16> @llvm.abs.v4i16(<4 x i16> %d3, i1 false)
  %as0 = add <4 x i16> %a, %s
  %as = and <4 x i16> %as0, <i16 255, i16 255, i16 255, i16 255>
  %pick_b = icmp sgt <4 x i16> %pa, %pb
  %min_ab = call <4 x i16> @llvm.smin.v4i16(<4 x i16> %pa, <4 x i16> %pb)
  %ab = select <4 x i1> %pick_b, <4 x i16> %bs, <4 x i16> %as
  %pick_c = icmp sgt <4 x i16> %min_ab, %pc
  %res = select <4 x i1> %pick_c, <4 x i16> %cs, <4 x i16> %ab
  ret <4 x i16> %res
}

; Unfilter one PNG scanline from %src into %dst using prior reconstructed row %prev (may be null).
; Safe for both in-place (%dst == %src) and backward compaction (%dst < %src, disjoint from %prev).
define internal void @png_unfilter_row(ptr captures(none) %dst, ptr captures(none) %src, ptr noalias readonly captures(none) %prev, i64 %row_bytes, i64 %bpp, i8 %ftype) nounwind {
entry:
  %empty = icmp sle i64 %row_bytes, 0
  br i1 %empty, label %done, label %dispatch

dispatch:
  switch i8 %ftype, label %done [
    i8 0, label %f_none
    i8 1, label %f_sub
    i8 2, label %f_up
    i8 3, label %f_avg
    i8 4, label %f_paeth
  ]

; ---- Filter 0: None (also Up on row 0) ----
f_none:
  %same_ptr = icmp eq ptr %dst, %src
  br i1 %same_ptr, label %done, label %f_none_move
f_none_move:
  call void @llvm.memmove.p0.p0.i64(ptr %dst, ptr %src, i64 %row_bytes, i1 false)
  ret void

; ---- Filter 2: Up (32-byte + 16-byte SIMD vector add + scalar tail) ----
f_up:
  %up_has_prev = icmp ne ptr %prev, null
  br i1 %up_has_prev, label %f_up_v32_chk, label %f_none

f_up_v32_chk:
  %up_ge32 = icmp sge i64 %row_bytes, 32
  br i1 %up_ge32, label %f_up_v32, label %f_up_v16_chk

f_up_v32:
  %u32_i = phi i64 [ 0, %f_up_v32_chk ], [ %u32_n, %f_up_v32 ]
  %u32_sp = getelementptr i8, ptr %src, i64 %u32_i
  %u32_pp = getelementptr i8, ptr %prev, i64 %u32_i
  %u32_dp = getelementptr i8, ptr %dst, i64 %u32_i
  %u32_sv = load <32 x i8>, ptr %u32_sp, align 1
  %u32_pv = load <32 x i8>, ptr %u32_pp, align 1
  %u32_sum = add <32 x i8> %u32_sv, %u32_pv
  store <32 x i8> %u32_sum, ptr %u32_dp, align 1
  %u32_n = add i64 %u32_i, 32
  %u32_rem = sub i64 %row_bytes, %u32_n
  %u32_more = icmp sge i64 %u32_rem, 32
  br i1 %u32_more, label %f_up_v32, label %f_up_v16_chk

f_up_v16_chk:
  %u16_i = phi i64 [ 0, %f_up_v32_chk ], [ %u32_n, %f_up_v32 ]
  %u16_rem = sub i64 %row_bytes, %u16_i
  %u16_ok = icmp sge i64 %u16_rem, 16
  br i1 %u16_ok, label %f_up_v16, label %f_up_tail_chk

f_up_v16:
  %u16_sp = getelementptr i8, ptr %src, i64 %u16_i
  %u16_pp = getelementptr i8, ptr %prev, i64 %u16_i
  %u16_dp = getelementptr i8, ptr %dst, i64 %u16_i
  %u16_sv = load <16 x i8>, ptr %u16_sp, align 1
  %u16_pv = load <16 x i8>, ptr %u16_pp, align 1
  %u16_sum = add <16 x i8> %u16_sv, %u16_pv
  store <16 x i8> %u16_sum, ptr %u16_dp, align 1
  %u16_n = add i64 %u16_i, 16
  br label %f_up_tail_chk

f_up_tail_chk:
  %ut_i0 = phi i64 [ %u16_i, %f_up_v16_chk ], [ %u16_n, %f_up_v16 ]
  %ut_has = icmp slt i64 %ut_i0, %row_bytes
  br i1 %ut_has, label %f_up_tail, label %done

f_up_tail:
  %ut_i = phi i64 [ %ut_i0, %f_up_tail_chk ], [ %ut_n, %f_up_tail ]
  %ut_sp = getelementptr i8, ptr %src, i64 %ut_i
  %ut_pp = getelementptr i8, ptr %prev, i64 %ut_i
  %ut_dp = getelementptr i8, ptr %dst, i64 %ut_i
  %ut_sv = load i8, ptr %ut_sp, align 1
  %ut_pv = load i8, ptr %ut_pp, align 1
  %ut_sum = add i8 %ut_sv, %ut_pv
  store i8 %ut_sum, ptr %ut_dp, align 1
  %ut_n = add i64 %ut_i, 1
  %ut_more = icmp slt i64 %ut_n, %row_bytes
  br i1 %ut_more, label %f_up_tail, label %done

; ---- Filter 1: Sub (also Paeth on row 0 since Paeth(a,0,0) == a) ----
f_sub:
  %sub_is4 = icmp eq i64 %bpp, 4
  br i1 %sub_is4, label %f_sub4, label %f_sub_chk3

f_sub4:
  %s4_ge16 = icmp sge i64 %row_bytes, 16
  br i1 %s4_ge16, label %f_sub4_vec, label %f_sub4_small

f_sub4_vec:
  %s4_i = phi i64 [ 0, %f_sub4 ], [ %s4_i16, %f_sub4_vec ]
  %s4_carry = phi <16 x i8> [ zeroinitializer, %f_sub4 ], [ %s4_carry_n, %f_sub4_vec ]
  %s4_sp = getelementptr i8, ptr %src, i64 %s4_i
  %s4_dp = getelementptr i8, ptr %dst, i64 %s4_i
  %s4_v = load <16 x i8>, ptr %s4_sp, align 1
  %s4_sh4 = shufflevector <16 x i8> zeroinitializer, <16 x i8> %s4_v, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27>
  %s4_t1 = add <16 x i8> %s4_v, %s4_sh4
  %s4_sh8 = shufflevector <16 x i8> zeroinitializer, <16 x i8> %s4_t1, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23>
  %s4_t2 = add <16 x i8> %s4_t1, %s4_sh8
  %s4_out = add <16 x i8> %s4_t2, %s4_carry
  store <16 x i8> %s4_out, ptr %s4_dp, align 1
  %s4_carry_n = shufflevector <16 x i8> %s4_out, <16 x i8> poison, <16 x i32> <i32 12, i32 13, i32 14, i32 15, i32 12, i32 13, i32 14, i32 15, i32 12, i32 13, i32 14, i32 15, i32 12, i32 13, i32 14, i32 15>
  %s4_i16 = add i64 %s4_i, 16
  %s4_rem = sub i64 %row_bytes, %s4_i16
  %s4_more = icmp sge i64 %s4_rem, 16
  br i1 %s4_more, label %f_sub4_vec, label %f_sub4_tail_chk

f_sub4_small:
  %s4_ge4 = icmp sge i64 %row_bytes, 4
  br i1 %s4_ge4, label %f_sub4_cp4, label %f_sub_gen
f_sub4_cp4:
  %s4_w0 = load i32, ptr %src, align 1
  store i32 %s4_w0, ptr %dst, align 1
  br label %f_sub4_tail_chk

f_sub4_tail_chk:
  %s4_ti0 = phi i64 [ %s4_i16, %f_sub4_vec ], [ 4, %f_sub4_cp4 ]
  %s4_thas = icmp slt i64 %s4_ti0, %row_bytes
  br i1 %s4_thas, label %f_sub4_tail, label %done

f_sub4_tail:
  %s4_ti = phi i64 [ %s4_ti0, %f_sub4_tail_chk ], [ %s4_tn, %f_sub4_tail ]
  %s4_sp_t = getelementptr i8, ptr %src, i64 %s4_ti
  %s4_ia = sub i64 %s4_ti, 4
  %s4_ap = getelementptr i8, ptr %dst, i64 %s4_ia
  %s4_dp_t = getelementptr i8, ptr %dst, i64 %s4_ti
  %s4_sv_t = load i8, ptr %s4_sp_t, align 1
  %s4_av_t = load i8, ptr %s4_ap, align 1
  %s4_sum_t = add i8 %s4_sv_t, %s4_av_t
  store i8 %s4_sum_t, ptr %s4_dp_t, align 1
  %s4_tn = add i64 %s4_ti, 1
  %s4_tmore = icmp slt i64 %s4_tn, %row_bytes
  br i1 %s4_tmore, label %f_sub4_tail, label %done

f_sub_chk3:
  %sub_is3 = icmp eq i64 %bpp, 3
  br i1 %sub_is3, label %f_sub3, label %f_sub_gen

f_sub3:
  %s3_ge16 = icmp sge i64 %row_bytes, 16
  br i1 %s3_ge16, label %f_sub3_vec, label %f_sub3_small

f_sub3_vec:
  %s3_i = phi i64 [ 0, %f_sub3 ], [ %s3_i12, %f_sub3_vec ]
  %s3_carry = phi <16 x i8> [ zeroinitializer, %f_sub3 ], [ %s3_carry_n, %f_sub3_vec ]
  %s3_sp = getelementptr i8, ptr %src, i64 %s3_i
  %s3_dp = getelementptr i8, ptr %dst, i64 %s3_i
  %s3_v = load <16 x i8>, ptr %s3_sp, align 1
  %s3_sh3 = shufflevector <16 x i8> zeroinitializer, <16 x i8> %s3_v, <16 x i32> <i32 0, i32 1, i32 2, i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23, i32 24, i32 0, i32 0, i32 0, i32 0>
  %s3_t1 = add <16 x i8> %s3_v, %s3_sh3
  %s3_sh6 = shufflevector <16 x i8> zeroinitializer, <16 x i8> %s3_t1, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 0, i32 0, i32 0, i32 0>
  %s3_t2 = add <16 x i8> %s3_t1, %s3_sh6
  %s3_out = add <16 x i8> %s3_t2, %s3_carry
  %s3_v64 = bitcast <16 x i8> %s3_out to <2 x i64>
  %s3_lo8 = extractelement <2 x i64> %s3_v64, i64 0
  %s3_v32 = bitcast <16 x i8> %s3_out to <4 x i32>
  %s3_hi4 = extractelement <4 x i32> %s3_v32, i64 2
  store i64 %s3_lo8, ptr %s3_dp, align 1
  %s3_dp8 = getelementptr i8, ptr %s3_dp, i64 8
  store i32 %s3_hi4, ptr %s3_dp8, align 1
  %s3_carry_n = shufflevector <16 x i8> %s3_out, <16 x i8> zeroinitializer, <16 x i32> <i32 9, i32 10, i32 11, i32 9, i32 10, i32 11, i32 9, i32 10, i32 11, i32 9, i32 10, i32 11, i32 16, i32 16, i32 16, i32 16>
  %s3_i12 = add i64 %s3_i, 12
  %s3_rem = sub i64 %row_bytes, %s3_i12
  %s3_more = icmp sge i64 %s3_rem, 16
  br i1 %s3_more, label %f_sub3_vec, label %f_sub3_tail_chk

f_sub3_small:
  %s3_ge3 = icmp sge i64 %row_bytes, 3
  br i1 %s3_ge3, label %f_sub3_cp3, label %f_sub_gen
f_sub3_cp3:
  %s3_sp1 = getelementptr i8, ptr %src, i64 1
  %s3_sp2 = getelementptr i8, ptr %src, i64 2
  %s3_b0 = load i8, ptr %src, align 1
  %s3_b1 = load i8, ptr %s3_sp1, align 1
  %s3_b2 = load i8, ptr %s3_sp2, align 1
  %s3_dp1 = getelementptr i8, ptr %dst, i64 1
  %s3_dp2 = getelementptr i8, ptr %dst, i64 2
  store i8 %s3_b0, ptr %dst, align 1
  store i8 %s3_b1, ptr %s3_dp1, align 1
  store i8 %s3_b2, ptr %s3_dp2, align 1
  br label %f_sub3_tail_chk

f_sub3_tail_chk:
  %s3_ti0 = phi i64 [ %s3_i12, %f_sub3_vec ], [ 3, %f_sub3_cp3 ]
  %s3_thas = icmp slt i64 %s3_ti0, %row_bytes
  br i1 %s3_thas, label %f_sub3_tail, label %done

f_sub3_tail:
  %s3_ti = phi i64 [ %s3_ti0, %f_sub3_tail_chk ], [ %s3_tn, %f_sub3_tail ]
  %s3_sp_t = getelementptr i8, ptr %src, i64 %s3_ti
  %s3_ia = sub i64 %s3_ti, 3
  %s3_ap = getelementptr i8, ptr %dst, i64 %s3_ia
  %s3_dp_t = getelementptr i8, ptr %dst, i64 %s3_ti
  %s3_sv_t = load i8, ptr %s3_sp_t, align 1
  %s3_av_t = load i8, ptr %s3_ap, align 1
  %s3_sum_t = add i8 %s3_sv_t, %s3_av_t
  store i8 %s3_sum_t, ptr %s3_dp_t, align 1
  %s3_tn = add i64 %s3_ti, 1
  %s3_tmore = icmp slt i64 %s3_tn, %row_bytes
  br i1 %s3_tmore, label %f_sub3_tail, label %done

f_sub_gen:
  %sg_lim_lt = icmp slt i64 %bpp, %row_bytes
  %sg_first = select i1 %sg_lim_lt, i64 %bpp, i64 %row_bytes
  %sg_same = icmp eq ptr %dst, %src
  br i1 %sg_same, label %f_sub_gen_main_chk, label %f_sub_gen_cp
f_sub_gen_cp:
  %sg_ci = phi i64 [ 0, %f_sub_gen ], [ %sg_cn, %f_sub_gen_cp ]
  %sg_csp = getelementptr i8, ptr %src, i64 %sg_ci
  %sg_cdp = getelementptr i8, ptr %dst, i64 %sg_ci
  %sg_cv = load i8, ptr %sg_csp, align 1
  store i8 %sg_cv, ptr %sg_cdp, align 1
  %sg_cn = add i64 %sg_ci, 1
  %sg_cmore = icmp slt i64 %sg_cn, %sg_first
  br i1 %sg_cmore, label %f_sub_gen_cp, label %f_sub_gen_main_chk
f_sub_gen_main_chk:
  br i1 %sg_lim_lt, label %f_sub_gen_main, label %done
f_sub_gen_main:
  %sg_i = phi i64 [ %bpp, %f_sub_gen_main_chk ], [ %sg_in, %f_sub_gen_main ]
  %sg_sp = getelementptr i8, ptr %src, i64 %sg_i
  %sg_ia = sub i64 %sg_i, %bpp
  %sg_ap = getelementptr i8, ptr %dst, i64 %sg_ia
  %sg_dp = getelementptr i8, ptr %dst, i64 %sg_i
  %sg_sv = load i8, ptr %sg_sp, align 1
  %sg_av = load i8, ptr %sg_ap, align 1
  %sg_sum = add i8 %sg_sv, %sg_av
  store i8 %sg_sum, ptr %sg_dp, align 1
  %sg_in = add i64 %sg_i, 1
  %sg_more = icmp slt i64 %sg_in, %row_bytes
  br i1 %sg_more, label %f_sub_gen_main, label %done

; ---- Filter 3: Average ----
f_avg:
  %avg_has_prev = icmp ne ptr %prev, null
  br i1 %avg_has_prev, label %f_avg_prev, label %f_avg_noprev

f_avg_noprev:
  %an_lim_lt = icmp slt i64 %bpp, %row_bytes
  %an_first = select i1 %an_lim_lt, i64 %bpp, i64 %row_bytes
  %an_same = icmp eq ptr %dst, %src
  br i1 %an_same, label %f_avg_np_main_chk, label %f_avg_np_cp
f_avg_np_cp:
  %an_ci = phi i64 [ 0, %f_avg_noprev ], [ %an_cn, %f_avg_np_cp ]
  %an_csp = getelementptr i8, ptr %src, i64 %an_ci
  %an_cdp = getelementptr i8, ptr %dst, i64 %an_ci
  %an_cv = load i8, ptr %an_csp, align 1
  store i8 %an_cv, ptr %an_cdp, align 1
  %an_cn = add i64 %an_ci, 1
  %an_cmore = icmp slt i64 %an_cn, %an_first
  br i1 %an_cmore, label %f_avg_np_cp, label %f_avg_np_main_chk
f_avg_np_main_chk:
  br i1 %an_lim_lt, label %f_avg_np_main, label %done
f_avg_np_main:
  %an_i = phi i64 [ %bpp, %f_avg_np_main_chk ], [ %an_in, %f_avg_np_main ]
  %an_sp = getelementptr i8, ptr %src, i64 %an_i
  %an_ia = sub i64 %an_i, %bpp
  %an_ap = getelementptr i8, ptr %dst, i64 %an_ia
  %an_dp = getelementptr i8, ptr %dst, i64 %an_i
  %an_sv = load i8, ptr %an_sp, align 1
  %an_av = load i8, ptr %an_ap, align 1
  %an_ah = lshr i8 %an_av, 1
  %an_sum = add i8 %an_sv, %an_ah
  store i8 %an_sum, ptr %an_dp, align 1
  %an_in = add i64 %an_i, 1
  %an_more = icmp slt i64 %an_in, %row_bytes
  br i1 %an_more, label %f_avg_np_main, label %done

f_avg_prev:
  %avg_is4 = icmp eq i64 %bpp, 4
  %avg_ge4 = icmp sge i64 %row_bytes, 4
  %avg_do4 = and i1 %avg_is4, %avg_ge4
  br i1 %avg_do4, label %f_avg4, label %f_avg_chk3

f_avg4:
  ; Complement-domain Average batched 4 RGBA pixels (16 bytes) per iteration
  %a4_s0 = load <4 x i8>, ptr %src, align 1
  %a4_b0 = load <4 x i8>, ptr %prev, align 1
  %a4_b0h = lshr <4 x i8> %a4_b0, <i8 1, i8 1, i8 1, i8 1>
  %a4_r0 = add <4 x i8> %a4_s0, %a4_b0h
  store <4 x i8> %a4_r0, ptr %dst, align 1
  %a4_na0 = xor <4 x i8> %a4_r0, <i8 -1, i8 -1, i8 -1, i8 -1>
  %a4_ge20 = icmp sge i64 %row_bytes, 20
  br i1 %a4_ge20, label %f_avg4_vec, label %f_avg4_tail_chk

f_avg4_vec:
  %a4_i = phi i64 [ 4, %f_avg4 ], [ %a4_i16, %f_avg4_vec ]
  %a4_na = phi <4 x i8> [ %a4_na0, %f_avg4 ], [ %a4_n3, %f_avg4_vec ]
  %a4_sp = getelementptr i8, ptr %src, i64 %a4_i
  %a4_pp = getelementptr i8, ptr %prev, i64 %a4_i
  %a4_dp = getelementptr i8, ptr %dst, i64 %a4_i
  %a4_sv16 = load <16 x i8>, ptr %a4_sp, align 1
  %a4_bv16 = load <16 x i8>, ptr %a4_pp, align 1
  %a4_nb16 = xor <16 x i8> %a4_bv16, <i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1>
  %a4_s_0 = shufflevector <16 x i8> %a4_sv16, <16 x i8> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %a4_s_1 = shufflevector <16 x i8> %a4_sv16, <16 x i8> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %a4_s_2 = shufflevector <16 x i8> %a4_sv16, <16 x i8> poison, <4 x i32> <i32 8, i32 9, i32 10, i32 11>
  %a4_s_3 = shufflevector <16 x i8> %a4_sv16, <16 x i8> poison, <4 x i32> <i32 12, i32 13, i32 14, i32 15>
  %a4_b_0 = shufflevector <16 x i8> %a4_nb16, <16 x i8> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %a4_b_1 = shufflevector <16 x i8> %a4_nb16, <16 x i8> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %a4_b_2 = shufflevector <16 x i8> %a4_nb16, <16 x i8> poison, <4 x i32> <i32 8, i32 9, i32 10, i32 11>
  %a4_b_3 = shufflevector <16 x i8> %a4_nb16, <16 x i8> poison, <4 x i32> <i32 12, i32 13, i32 14, i32 15>
  %a4_n0 = call <4 x i8> @avg_step_v4i8(<4 x i8> %a4_na, <4 x i8> %a4_s_0, <4 x i8> %a4_b_0)
  %a4_n1 = call <4 x i8> @avg_step_v4i8(<4 x i8> %a4_n0, <4 x i8> %a4_s_1, <4 x i8> %a4_b_1)
  %a4_n2 = call <4 x i8> @avg_step_v4i8(<4 x i8> %a4_n1, <4 x i8> %a4_s_2, <4 x i8> %a4_b_2)
  %a4_n3 = call <4 x i8> @avg_step_v4i8(<4 x i8> %a4_n2, <4 x i8> %a4_s_3, <4 x i8> %a4_b_3)
  %a4_p01 = shufflevector <4 x i8> %a4_n0, <4 x i8> %a4_n1, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %a4_p23 = shufflevector <4 x i8> %a4_n2, <4 x i8> %a4_n3, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %a4_p16n = shufflevector <8 x i8> %a4_p01, <8 x i8> %a4_p23, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  %a4_out16 = xor <16 x i8> %a4_p16n, <i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1>
  store <16 x i8> %a4_out16, ptr %a4_dp, align 1
  %a4_i16 = add i64 %a4_i, 16
  %a4_rem = sub i64 %row_bytes, %a4_i16
  %a4_more = icmp sge i64 %a4_rem, 16
  br i1 %a4_more, label %f_avg4_vec, label %f_avg4_tail_chk

f_avg4_tail_chk:
  %a4_ti0 = phi i64 [ 4, %f_avg4 ], [ %a4_i16, %f_avg4_vec ]
  %a4_thas = icmp slt i64 %a4_ti0, %row_bytes
  br i1 %a4_thas, label %f_avg_tail_loop, label %done

f_avg_chk3:
  %avg_is3 = icmp eq i64 %bpp, 3
  %avg_ge3 = icmp sge i64 %row_bytes, 3
  %avg_do3 = and i1 %avg_is3, %avg_ge3
  br i1 %avg_do3, label %f_avg3, label %f_avg_gen

f_avg3:
  ; Batched 4 RGB pixels (12 bytes) per iteration: eliminates 3-byte store-forwarding stalls
  %a3_sp1 = getelementptr i8, ptr %src, i64 1
  %a3_sp2 = getelementptr i8, ptr %src, i64 2
  %a3_pp1 = getelementptr i8, ptr %prev, i64 1
  %a3_pp2 = getelementptr i8, ptr %prev, i64 2
  %a3_s0 = load i8, ptr %src, align 1
  %a3_s1 = load i8, ptr %a3_sp1, align 1
  %a3_s2 = load i8, ptr %a3_sp2, align 1
  %a3_p0 = load i8, ptr %prev, align 1
  %a3_p1 = load i8, ptr %a3_pp1, align 1
  %a3_p2 = load i8, ptr %a3_pp2, align 1
  %a3_h0 = lshr i8 %a3_p0, 1
  %a3_h1 = lshr i8 %a3_p1, 1
  %a3_h2 = lshr i8 %a3_p2, 1
  %a3_r0 = add i8 %a3_s0, %a3_h0
  %a3_r1 = add i8 %a3_s1, %a3_h1
  %a3_r2 = add i8 %a3_s2, %a3_h2
  %a3_dp1 = getelementptr i8, ptr %dst, i64 1
  %a3_dp2 = getelementptr i8, ptr %dst, i64 2
  store i8 %a3_r0, ptr %dst, align 1
  store i8 %a3_r1, ptr %a3_dp1, align 1
  store i8 %a3_r2, ptr %a3_dp2, align 1
  %a3_v0 = insertelement <4 x i8> zeroinitializer, i8 %a3_r0, i64 0
  %a3_v1 = insertelement <4 x i8> %a3_v0, i8 %a3_r1, i64 1
  %a3_v2 = insertelement <4 x i8> %a3_v1, i8 %a3_r2, i64 2
  %a3_na0 = xor <4 x i8> %a3_v2, <i8 -1, i8 -1, i8 -1, i8 -1>
  %a3_ge19 = icmp sge i64 %row_bytes, 19
  br i1 %a3_ge19, label %f_avg3_vec, label %f_avg3_tail_chk

f_avg3_vec:
  %a3_i = phi i64 [ 3, %f_avg3 ], [ %a3_i12, %f_avg3_vec ]
  %a3_na = phi <4 x i8> [ %a3_na0, %f_avg3 ], [ %a3_n3, %f_avg3_vec ]
  %a3_sp = getelementptr i8, ptr %src, i64 %a3_i
  %a3_pp = getelementptr i8, ptr %prev, i64 %a3_i
  %a3_dp = getelementptr i8, ptr %dst, i64 %a3_i
  %a3_sv16 = load <16 x i8>, ptr %a3_sp, align 1
  %a3_bv16 = load <16 x i8>, ptr %a3_pp, align 1
  %a3_nb16 = xor <16 x i8> %a3_bv16, <i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1>
  %a3_s_0 = shufflevector <16 x i8> %a3_sv16, <16 x i8> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %a3_s_1 = shufflevector <16 x i8> %a3_sv16, <16 x i8> poison, <4 x i32> <i32 3, i32 4, i32 5, i32 6>
  %a3_s_2 = shufflevector <16 x i8> %a3_sv16, <16 x i8> poison, <4 x i32> <i32 6, i32 7, i32 8, i32 9>
  %a3_s_3 = shufflevector <16 x i8> %a3_sv16, <16 x i8> poison, <4 x i32> <i32 9, i32 10, i32 11, i32 12>
  %a3_b_0 = shufflevector <16 x i8> %a3_nb16, <16 x i8> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %a3_b_1 = shufflevector <16 x i8> %a3_nb16, <16 x i8> poison, <4 x i32> <i32 3, i32 4, i32 5, i32 6>
  %a3_b_2 = shufflevector <16 x i8> %a3_nb16, <16 x i8> poison, <4 x i32> <i32 6, i32 7, i32 8, i32 9>
  %a3_b_3 = shufflevector <16 x i8> %a3_nb16, <16 x i8> poison, <4 x i32> <i32 9, i32 10, i32 11, i32 12>
  %a3_n0 = call <4 x i8> @avg_step_v4i8(<4 x i8> %a3_na, <4 x i8> %a3_s_0, <4 x i8> %a3_b_0)
  %a3_n1 = call <4 x i8> @avg_step_v4i8(<4 x i8> %a3_n0, <4 x i8> %a3_s_1, <4 x i8> %a3_b_1)
  %a3_n2 = call <4 x i8> @avg_step_v4i8(<4 x i8> %a3_n1, <4 x i8> %a3_s_2, <4 x i8> %a3_b_2)
  %a3_n3 = call <4 x i8> @avg_step_v4i8(<4 x i8> %a3_n2, <4 x i8> %a3_s_3, <4 x i8> %a3_b_3)
  %a3_p01 = shufflevector <4 x i8> %a3_n0, <4 x i8> %a3_n1, <8 x i32> <i32 0, i32 1, i32 2, i32 4, i32 5, i32 6, i32 0, i32 0>
  %a3_p23 = shufflevector <4 x i8> %a3_n2, <4 x i8> %a3_n3, <8 x i32> <i32 0, i32 1, i32 2, i32 4, i32 5, i32 6, i32 0, i32 0>
  %a3_p16n = shufflevector <8 x i8> %a3_p01, <8 x i8> %a3_p23, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 0, i32 0, i32 0, i32 0>
  %a3_p16 = xor <16 x i8> %a3_p16n, <i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1>
  %a3_v64 = bitcast <16 x i8> %a3_p16 to <2 x i64>
  %a3_lo8 = extractelement <2 x i64> %a3_v64, i64 0
  %a3_v32 = bitcast <16 x i8> %a3_p16 to <4 x i32>
  %a3_hi4 = extractelement <4 x i32> %a3_v32, i64 2
  store i64 %a3_lo8, ptr %a3_dp, align 1
  %a3_dp8 = getelementptr i8, ptr %a3_dp, i64 8
  store i32 %a3_hi4, ptr %a3_dp8, align 1
  %a3_i12 = add i64 %a3_i, 12
  %a3_rem = sub i64 %row_bytes, %a3_i12
  %a3_more = icmp sge i64 %a3_rem, 16
  br i1 %a3_more, label %f_avg3_vec, label %f_avg3_tail_chk

f_avg3_tail_chk:
  %a3_ti0 = phi i64 [ 3, %f_avg3 ], [ %a3_i12, %f_avg3_vec ]
  %a3_thas = icmp slt i64 %a3_ti0, %row_bytes
  br i1 %a3_thas, label %f_avg_tail_loop, label %done

f_avg_gen:
  %ag_lim_lt = icmp slt i64 %bpp, %row_bytes
  %ag_first = select i1 %ag_lim_lt, i64 %bpp, i64 %row_bytes
  br label %f_avg_gen_head
f_avg_gen_head:
  %ag_hi = phi i64 [ 0, %f_avg_gen ], [ %ag_hn, %f_avg_gen_head ]
  %ag_hsp = getelementptr i8, ptr %src, i64 %ag_hi
  %ag_hpp = getelementptr i8, ptr %prev, i64 %ag_hi
  %ag_hdp = getelementptr i8, ptr %dst, i64 %ag_hi
  %ag_hs = load i8, ptr %ag_hsp, align 1
  %ag_hp = load i8, ptr %ag_hpp, align 1
  %ag_hh = lshr i8 %ag_hp, 1
  %ag_hr = add i8 %ag_hs, %ag_hh
  store i8 %ag_hr, ptr %ag_hdp, align 1
  %ag_hn = add i64 %ag_hi, 1
  %ag_hmore = icmp slt i64 %ag_hn, %ag_first
  br i1 %ag_hmore, label %f_avg_gen_head, label %f_avg_gen_chk
f_avg_gen_chk:
  br i1 %ag_lim_lt, label %f_avg_tail_loop, label %done

f_avg_tail_loop:
  %at_i = phi i64 [ %a4_ti0, %f_avg4_tail_chk ], [ %a3_ti0, %f_avg3_tail_chk ], [ %bpp, %f_avg_gen_chk ], [ %at_in, %f_avg_tail_loop ]
  %at_sp = getelementptr i8, ptr %src, i64 %at_i
  %at_pp = getelementptr i8, ptr %prev, i64 %at_i
  %at_ia = sub i64 %at_i, %bpp
  %at_ap = getelementptr i8, ptr %dst, i64 %at_ia
  %at_dp = getelementptr i8, ptr %dst, i64 %at_i
  %at_sv = load i8, ptr %at_sp, align 1
  %at_av = load i8, ptr %at_ap, align 1
  %at_bv = load i8, ptr %at_pp, align 1
  %at_a32 = zext i8 %at_av to i32
  %at_b32 = zext i8 %at_bv to i32
  %at_ab = add nuw i32 %at_a32, %at_b32
  %at_avg = lshr i32 %at_ab, 1
  %at_avg8 = trunc i32 %at_avg to i8
  %at_res = add i8 %at_sv, %at_avg8
  store i8 %at_res, ptr %at_dp, align 1
  %at_in = add i64 %at_i, 1
  %at_more = icmp slt i64 %at_in, %row_bytes
  br i1 %at_more, label %f_avg_tail_loop, label %done

; ---- Filter 4: Paeth (row 0 reduces identically to Sub!) ----
f_paeth:
  %p_has_prev = icmp ne ptr %prev, null
  br i1 %p_has_prev, label %f_paeth_prev, label %f_sub

f_paeth_prev:
  %p_is4 = icmp eq i64 %bpp, 4
  %p_ge4 = icmp sge i64 %row_bytes, 4
  %p_do4 = and i1 %p_is4, %p_ge4
  br i1 %p_do4, label %f_paeth4, label %f_paeth_chk3

f_paeth4:
  ; 16-bit SIMD Paeth: <8 x i16> preload + 2x @paeth_step_v4i16 per iteration (2 RGBA pixels = 8 bytes, zero XMM spills)
  %p4_s0 = load <4 x i8>, ptr %src, align 1
  %p4_b0 = load <4 x i8>, ptr %prev, align 1
  %p4_r0 = add <4 x i8> %p4_s0, %p4_b0
  store <4 x i8> %p4_r0, ptr %dst, align 1
  %p4_a0 = zext <4 x i8> %p4_r0 to <4 x i16>
  %p4_c0 = zext <4 x i8> %p4_b0 to <4 x i16>
  %p4_ge12 = icmp sge i64 %row_bytes, 12
  br i1 %p4_ge12, label %f_paeth4_vec, label %f_paeth4_tail_chk

f_paeth4_vec:
  %p4_i = phi i64 [ 4, %f_paeth4 ], [ %p4_i8, %f_paeth4_vec ]
  %p4_a = phi <4 x i16> [ %p4_a0, %f_paeth4 ], [ %p4_a2, %f_paeth4_vec ]
  %p4_c = phi <4 x i16> [ %p4_c0, %f_paeth4 ], [ %p4_b1_16, %f_paeth4_vec ]
  %p4_sp = getelementptr i8, ptr %src, i64 %p4_i
  %p4_pp = getelementptr i8, ptr %prev, i64 %p4_i
  %p4_dp = getelementptr i8, ptr %dst, i64 %p4_i
  %p4_sv8 = load <8 x i8>, ptr %p4_sp, align 1
  %p4_bv8 = load <8 x i8>, ptr %p4_pp, align 1
  %p4_s_16 = zext <8 x i8> %p4_sv8 to <8 x i16>
  %p4_b_16 = zext <8 x i8> %p4_bv8 to <8 x i16>
  %p4_b0_16 = shufflevector <8 x i16> %p4_b_16, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %p4_b1_16 = shufflevector <8 x i16> %p4_b_16, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %p4_c_16 = shufflevector <4 x i16> %p4_c, <4 x i16> %p4_b0_16, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %p4_d1_v8 = sub nsw <8 x i16> %p4_b_16, %p4_c_16
  %p4_pa_v8 = call <8 x i16> @llvm.abs.v8i16(<8 x i16> %p4_d1_v8, i1 false)
  %p4_bs0 = add <8 x i16> %p4_b_16, %p4_s_16
  %p4_bs_v8 = and <8 x i16> %p4_bs0, <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>
  %p4_cs0 = add <8 x i16> %p4_c_16, %p4_s_16
  %p4_cs_v8 = and <8 x i16> %p4_cs0, <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>
  %p4_s0_16 = shufflevector <8 x i16> %p4_s_16, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %p4_s1_16 = shufflevector <8 x i16> %p4_s_16, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %p4_d1_0 = shufflevector <8 x i16> %p4_d1_v8, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %p4_d1_1 = shufflevector <8 x i16> %p4_d1_v8, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %p4_pa_0 = shufflevector <8 x i16> %p4_pa_v8, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %p4_pa_1 = shufflevector <8 x i16> %p4_pa_v8, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %p4_bs_0 = shufflevector <8 x i16> %p4_bs_v8, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %p4_bs_1 = shufflevector <8 x i16> %p4_bs_v8, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %p4_cs_0 = shufflevector <8 x i16> %p4_cs_v8, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %p4_cs_1 = shufflevector <8 x i16> %p4_cs_v8, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %p4_a1 = call <4 x i16> @paeth_step_v4i16(<4 x i16> %p4_a, <4 x i16> %p4_c, <4 x i16> %p4_s0_16, <4 x i16> %p4_d1_0, <4 x i16> %p4_pa_0, <4 x i16> %p4_bs_0, <4 x i16> %p4_cs_0)
  %p4_a2 = call <4 x i16> @paeth_step_v4i16(<4 x i16> %p4_a1, <4 x i16> %p4_b0_16, <4 x i16> %p4_s1_16, <4 x i16> %p4_d1_1, <4 x i16> %p4_pa_1, <4 x i16> %p4_bs_1, <4 x i16> %p4_cs_1)
  %p4_a12 = shufflevector <4 x i16> %p4_a1, <4 x i16> %p4_a2, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %p4_out8 = trunc <8 x i16> %p4_a12 to <8 x i8>
  store <8 x i8> %p4_out8, ptr %p4_dp, align 1
  %p4_i8 = add i64 %p4_i, 8
  %p4_rem = sub i64 %row_bytes, %p4_i8
  %p4_more = icmp sge i64 %p4_rem, 8
  br i1 %p4_more, label %f_paeth4_vec, label %f_paeth4_tail_chk

f_paeth4_tail_chk:
  %p4_ti0 = phi i64 [ 4, %f_paeth4 ], [ %p4_i8, %f_paeth4_vec ]
  %p4_thas = icmp slt i64 %p4_ti0, %row_bytes
  br i1 %p4_thas, label %f_paeth_tail_loop, label %done

f_paeth_chk3:
  %p_is3 = icmp eq i64 %bpp, 3
  %p_ge3 = icmp sge i64 %row_bytes, 3
  %p_do3 = and i1 %p_is3, %p_ge3
  br i1 %p_do3, label %f_paeth3, label %f_paeth_gen

f_paeth3:
  ; 16-bit SIMD Paeth: <8 x i16> preload + 2x @paeth_step_v4i16 per iteration (2 RGB pixels = 6 exact bytes, in-place safe)
  %p3_sp1 = getelementptr i8, ptr %src, i64 1
  %p3_sp2 = getelementptr i8, ptr %src, i64 2
  %p3_pp1 = getelementptr i8, ptr %prev, i64 1
  %p3_pp2 = getelementptr i8, ptr %prev, i64 2
  %p3_s0 = load i8, ptr %src, align 1
  %p3_s1 = load i8, ptr %p3_sp1, align 1
  %p3_s2 = load i8, ptr %p3_sp2, align 1
  %p3_p0 = load i8, ptr %prev, align 1
  %p3_p1 = load i8, ptr %p3_pp1, align 1
  %p3_p2 = load i8, ptr %p3_pp2, align 1
  %p3_r0 = add i8 %p3_s0, %p3_p0
  %p3_r1 = add i8 %p3_s1, %p3_p1
  %p3_r2 = add i8 %p3_s2, %p3_p2
  %p3_dp1 = getelementptr i8, ptr %dst, i64 1
  %p3_dp2 = getelementptr i8, ptr %dst, i64 2
  store i8 %p3_r0, ptr %dst, align 1
  store i8 %p3_r1, ptr %p3_dp1, align 1
  store i8 %p3_r2, ptr %p3_dp2, align 1
  %p3_za0 = zext i8 %p3_r0 to i16
  %p3_za1 = zext i8 %p3_r1 to i16
  %p3_za2 = zext i8 %p3_r2 to i16
  %p3_va0 = insertelement <4 x i16> zeroinitializer, i16 %p3_za0, i64 0
  %p3_va1 = insertelement <4 x i16> %p3_va0, i16 %p3_za1, i64 1
  %p3_a0 = insertelement <4 x i16> %p3_va1, i16 %p3_za2, i64 2
  %p3_zc0 = zext i8 %p3_p0 to i16
  %p3_zc1 = zext i8 %p3_p1 to i16
  %p3_zc2 = zext i8 %p3_p2 to i16
  %p3_vc0 = insertelement <4 x i16> zeroinitializer, i16 %p3_zc0, i64 0
  %p3_vc1 = insertelement <4 x i16> %p3_vc0, i16 %p3_zc1, i64 1
  %p3_c0 = insertelement <4 x i16> %p3_vc1, i16 %p3_zc2, i64 2
  %p3_ge10 = icmp sge i64 %row_bytes, 10
  br i1 %p3_ge10, label %f_paeth3_vec, label %f_paeth3_tail_chk

f_paeth3_vec:
  %p3_i = phi i64 [ 3, %f_paeth3 ], [ %p3_i6, %f_paeth3_vec ]
  %p3_a = phi <4 x i16> [ %p3_a0, %f_paeth3 ], [ %p3_a2, %f_paeth3_vec ]
  %p3_c = phi <4 x i16> [ %p3_c0, %f_paeth3 ], [ %p3_b1_16, %f_paeth3_vec ]
  %p3_sp = getelementptr i8, ptr %src, i64 %p3_i
  %p3_sp3 = getelementptr i8, ptr %p3_sp, i64 3
  %p3_pp = getelementptr i8, ptr %prev, i64 %p3_i
  %p3_pp3 = getelementptr i8, ptr %p3_pp, i64 3
  %p3_dp = getelementptr i8, ptr %dst, i64 %p3_i
  %p3_s0_8 = load <4 x i8>, ptr %p3_sp, align 1
  %p3_s1_8 = load <4 x i8>, ptr %p3_sp3, align 1
  %p3_b0_8 = load <4 x i8>, ptr %p3_pp, align 1
  %p3_b1_8 = load <4 x i8>, ptr %p3_pp3, align 1
  %p3_sv8 = shufflevector <4 x i8> %p3_s0_8, <4 x i8> %p3_s1_8, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %p3_bv8 = shufflevector <4 x i8> %p3_b0_8, <4 x i8> %p3_b1_8, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %p3_s_16 = zext <8 x i8> %p3_sv8 to <8 x i16>
  %p3_b_16 = zext <8 x i8> %p3_bv8 to <8 x i16>
  %p3_b0_16 = shufflevector <8 x i16> %p3_b_16, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %p3_b1_16 = shufflevector <8 x i16> %p3_b_16, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %p3_c_16 = shufflevector <4 x i16> %p3_c, <4 x i16> %p3_b0_16, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %p3_d1_v8 = sub nsw <8 x i16> %p3_b_16, %p3_c_16
  %p3_pa_v8 = call <8 x i16> @llvm.abs.v8i16(<8 x i16> %p3_d1_v8, i1 false)
  %p3_bs0 = add <8 x i16> %p3_b_16, %p3_s_16
  %p3_bs_v8 = and <8 x i16> %p3_bs0, <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>
  %p3_cs0 = add <8 x i16> %p3_c_16, %p3_s_16
  %p3_cs_v8 = and <8 x i16> %p3_cs0, <i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255, i16 255>
  %p3_s0_16 = shufflevector <8 x i16> %p3_s_16, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %p3_s1_16 = shufflevector <8 x i16> %p3_s_16, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %p3_d1_0 = shufflevector <8 x i16> %p3_d1_v8, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %p3_d1_1 = shufflevector <8 x i16> %p3_d1_v8, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %p3_pa_0 = shufflevector <8 x i16> %p3_pa_v8, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %p3_pa_1 = shufflevector <8 x i16> %p3_pa_v8, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %p3_bs_0 = shufflevector <8 x i16> %p3_bs_v8, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %p3_bs_1 = shufflevector <8 x i16> %p3_bs_v8, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %p3_cs_0 = shufflevector <8 x i16> %p3_cs_v8, <8 x i16> poison, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  %p3_cs_1 = shufflevector <8 x i16> %p3_cs_v8, <8 x i16> poison, <4 x i32> <i32 4, i32 5, i32 6, i32 7>
  %p3_a1 = call <4 x i16> @paeth_step_v4i16(<4 x i16> %p3_a, <4 x i16> %p3_c, <4 x i16> %p3_s0_16, <4 x i16> %p3_d1_0, <4 x i16> %p3_pa_0, <4 x i16> %p3_bs_0, <4 x i16> %p3_cs_0)
  %p3_a2 = call <4 x i16> @paeth_step_v4i16(<4 x i16> %p3_a1, <4 x i16> %p3_b0_16, <4 x i16> %p3_s1_16, <4 x i16> %p3_d1_1, <4 x i16> %p3_pa_1, <4 x i16> %p3_bs_1, <4 x i16> %p3_cs_1)
  %p3_a12 = shufflevector <4 x i16> %p3_a1, <4 x i16> %p3_a2, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %p3_p8 = trunc <8 x i16> %p3_a12 to <8 x i8>
  %p3_u64 = bitcast <8 x i8> %p3_p8 to i64
  %p3_lo = and i64 %p3_u64, 16777215
  %p3_hi0 = lshr i64 %p3_u64, 32
  %p3_hi = shl i64 %p3_hi0, 24
  %p3_pack = or i64 %p3_lo, %p3_hi
  %p3_w32 = trunc i64 %p3_pack to i32
  %p3_w16_0 = lshr i64 %p3_pack, 32
  %p3_w16 = trunc i64 %p3_w16_0 to i16
  store i32 %p3_w32, ptr %p3_dp, align 1
  %p3_dp4 = getelementptr i8, ptr %p3_dp, i64 4
  store i16 %p3_w16, ptr %p3_dp4, align 1
  %p3_i6 = add i64 %p3_i, 6
  %p3_rem = sub i64 %row_bytes, %p3_i6
  %p3_more = icmp sge i64 %p3_rem, 7
  br i1 %p3_more, label %f_paeth3_vec, label %f_paeth3_tail_chk

f_paeth3_tail_chk:
  %p3_ti0 = phi i64 [ 3, %f_paeth3 ], [ %p3_i6, %f_paeth3_vec ]
  %p3_thas = icmp slt i64 %p3_ti0, %row_bytes
  br i1 %p3_thas, label %f_paeth_tail_loop, label %done

f_paeth_gen:
  %pg_lim_lt = icmp slt i64 %bpp, %row_bytes
  %pg_first = select i1 %pg_lim_lt, i64 %bpp, i64 %row_bytes
  br label %f_paeth_gen_head
f_paeth_gen_head:
  %pg_hi = phi i64 [ 0, %f_paeth_gen ], [ %pg_hn, %f_paeth_gen_head ]
  %pg_hsp = getelementptr i8, ptr %src, i64 %pg_hi
  %pg_hpp = getelementptr i8, ptr %prev, i64 %pg_hi
  %pg_hdp = getelementptr i8, ptr %dst, i64 %pg_hi
  %pg_hs = load i8, ptr %pg_hsp, align 1
  %pg_hp = load i8, ptr %pg_hpp, align 1
  %pg_hr = add i8 %pg_hs, %pg_hp
  store i8 %pg_hr, ptr %pg_hdp, align 1
  %pg_hn = add i64 %pg_hi, 1
  %pg_hmore = icmp slt i64 %pg_hn, %pg_first
  br i1 %pg_hmore, label %f_paeth_gen_head, label %f_paeth_gen_chk
f_paeth_gen_chk:
  br i1 %pg_lim_lt, label %f_paeth_tail_loop, label %done

f_paeth_tail_loop:
  %pt_i = phi i64 [ %p4_ti0, %f_paeth4_tail_chk ], [ %p3_ti0, %f_paeth3_tail_chk ], [ %bpp, %f_paeth_gen_chk ], [ %pt_in, %f_paeth_tail_loop ]
  %pt_sp = getelementptr i8, ptr %src, i64 %pt_i
  %pt_pp = getelementptr i8, ptr %prev, i64 %pt_i
  %pt_ia = sub i64 %pt_i, %bpp
  %pt_ap = getelementptr i8, ptr %dst, i64 %pt_ia
  %pt_cp = getelementptr i8, ptr %prev, i64 %pt_ia
  %pt_dp = getelementptr i8, ptr %dst, i64 %pt_i
  %pt_sv = load i8, ptr %pt_sp, align 1
  %pt_av = load i8, ptr %pt_ap, align 1
  %pt_bv = load i8, ptr %pt_pp, align 1
  %pt_cv = load i8, ptr %pt_cp, align 1
  %pt_a32 = zext i8 %pt_av to i32
  %pt_b32 = zext i8 %pt_bv to i32
  %pt_c32 = zext i8 %pt_cv to i32
  %pt_pred = call i32 @paeth_pred(i32 %pt_a32, i32 %pt_b32, i32 %pt_c32)
  %pt_p8 = trunc i32 %pt_pred to i8
  %pt_res = add i8 %pt_sv, %pt_p8
  store i8 %pt_res, ptr %pt_dp, align 1
  %pt_in = add i64 %pt_i, 1
  %pt_more = icmp slt i64 %pt_in, %row_bytes
  br i1 %pt_more, label %f_paeth_tail_loop, label %done

done:
  ret void
}

; ============================================================================
; PNG Decoder
; ============================================================================

define dso_local i32 @lml_png_decode(ptr %buf, i64 %len, ptr %out_img) nounwind {
entry:
  %idat = alloca %struct.LmlByteBuf, align 8
  %dec_len = alloca i64, align 8
  %null_b = icmp eq ptr %buf, null
  %null_o = icmp eq ptr %out_img, null
  %lt33 = icmp slt i64 %len, 33
  %bad0 = or i1 %null_b, %null_o
  %bad_in = or i1 %bad0, %lt33
  br i1 %bad_in, label %fail, label %chk_sig

chk_sig:
  br label %sig_loop
sig_loop:
  %si = phi i64 [ 0, %chk_sig ], [ %si1, %sig_ok ]
  %sp = getelementptr i8, ptr %buf, i64 %si
  %ep = getelementptr [8 x i8], ptr @c_png_sig, i64 0, i64 %si
  %sb = load i8, ptr %sp, align 1
  %eb = load i8, ptr %ep, align 1
  %eq = icmp eq i8 %sb, %eb
  br i1 %eq, label %sig_ok, label %fail
sig_ok:
  %si1 = add i64 %si, 1
  %smore = icmp slt i64 %si1, 8
  br i1 %smore, label %sig_loop, label %parse_chunks

parse_chunks:
  call void @lml_buf_init(ptr %idat)
  br label %chunk_loop

chunk_loop:
  %pos = phi i64 [ 8, %parse_chunks ], [ %next_pos, %chunk_next ]
  %w_cur = phi i32 [ 0, %parse_chunks ], [ %w_n, %chunk_next ]
  %h_cur = phi i32 [ 0, %parse_chunks ], [ %h_n, %chunk_next ]
  %bd_cur = phi i32 [ 0, %parse_chunks ], [ %bd_n, %chunk_next ]
  %ct_cur = phi i32 [ 0, %parse_chunks ], [ %ct_n, %chunk_next ]
  %plte_p = phi ptr [ null, %parse_chunks ], [ %plte_n, %chunk_next ]
  %plte_n_cur = phi i32 [ 0, %parse_chunks ], [ %plte_cnt_n, %chunk_next ]
  %trns_p = phi ptr [ null, %parse_chunks ], [ %trns_n, %chunk_next ]
  %trns_l_cur = phi i32 [ 0, %parse_chunks ], [ %trns_len_n, %chunk_next ]
  %seen_ihdr = phi i1 [ false, %parse_chunks ], [ %seen_ihdr_n, %chunk_next ]
  %seen_plte = phi i1 [ false, %parse_chunks ], [ %seen_plte_n, %chunk_next ]
  %seen_trns = phi i1 [ false, %parse_chunks ], [ %seen_trns_n, %chunk_next ]
  %idat_st = phi i32 [ 0, %parse_chunks ], [ %idat_st_n, %chunk_next ]
  %idat_cnt = phi i32 [ 0, %parse_chunks ], [ %idat_cnt_n, %chunk_next ]
  %first_ip = phi ptr [ null, %parse_chunks ], [ %first_ip_n, %chunk_next ]
  %first_il = phi i32 [ 0, %parse_chunks ], [ %first_il_n, %chunk_next ]

  %rem_h = sub i64 %len, %pos
  %has_hdr = icmp sge i64 %rem_h, 12
  br i1 %has_hdr, label %rd_chunk, label %fail_buf

rd_chunk:
  %clp = getelementptr i8, ptr %buf, i64 %pos
  %cl_be = load i32, ptr %clp, align 1
  %cl32 = call i32 @llvm.bswap.i32(i32 %cl_be)
  ; PNG chunk length must fit in signed 31-bit integer (<= 0x7FFFFFFF)
  %cl_nonneg = icmp sge i32 %cl32, 0
  br i1 %cl_nonneg, label %rd_chunk_len_ok, label %fail_buf

rd_chunk_len_ok:
  %cl64 = zext i32 %cl32 to i64
  %tp_off = add i64 %pos, 4
  %tp = getelementptr i8, ptr %buf, i64 %tp_off
  %ctype_le = load i32, ptr %tp, align 1
  %ctype = call i32 @llvm.bswap.i32(i32 %ctype_le)
  %data_off = add i64 %pos, 8
  %rem_c = sub i64 %len, %data_off
  %need_c = add i64 %cl64, 4
  %fit_c = icmp ule i64 %need_c, %rem_c
  %next_pos0 = add i64 %data_off, %cl64
  %next_pos = add i64 %next_pos0, 4
  br i1 %fit_c, label %chk_crc, label %fail_buf

chk_crc:
  ; Verify PNG chunk IEEE CRC32 over 4-byte chunk type + cl64 data bytes
  %crc_len = add i64 %cl64, 4
  %calc_crc = call i32 @lml_crc32(ptr %tp, i64 %crc_len, i32 0)
  %crc_p = getelementptr i8, ptr %buf, i64 %next_pos0
  %exp_be = load i32, ptr %crc_p, align 1
  %exp_crc = call i32 @llvm.bswap.i32(i32 %exp_be)
  %crc_ok = icmp eq i32 %calc_crc, %exp_crc
  br i1 %crc_ok, label %dispatch_c, label %fail_buf

dispatch_c:
  %cdata = getelementptr i8, ptr %buf, i64 %data_off
  ; 'IHDR' = 0x49484452 = 1229472850; IHDR must be first and unique
  %is_ihdr = icmp eq i32 %ctype, 1229472850
  br i1 %is_ihdr, label %c_ihdr, label %chk_after_ihdr

c_ihdr:
  %first_ih = xor i1 %seen_ihdr, true
  %len_ih = icmp eq i64 %cl64, 13
  %ok_ih = and i1 %first_ih, %len_ih
  br i1 %ok_ih, label %rd_ihdr, label %fail_buf
rd_ihdr:
  %wp = getelementptr i8, ptr %cdata, i64 0
  %hp = getelementptr i8, ptr %cdata, i64 4
  %bdp = getelementptr i8, ptr %cdata, i64 8
  %ctp = getelementptr i8, ptr %cdata, i64 9
  %cmpp = getelementptr i8, ptr %cdata, i64 10
  %fltp = getelementptr i8, ptr %cdata, i64 11
  %intp = getelementptr i8, ptr %cdata, i64 12
  %w_be = load i32, ptr %wp, align 1
  %h_be = load i32, ptr %hp, align 1
  %w_v = call i32 @llvm.bswap.i32(i32 %w_be)
  %h_v = call i32 @llvm.bswap.i32(i32 %h_be)
  %bd8 = load i8, ptr %bdp, align 1
  %ct8 = load i8, ptr %ctp, align 1
  %cmp8 = load i8, ptr %cmpp, align 1
  %flt8 = load i8, ptr %fltp, align 1
  %int8 = load i8, ptr %intp, align 1
  %c_z = icmp eq i8 %cmp8, 0
  %f_z = icmp eq i8 %flt8, 0
  %i_z = icmp eq i8 %int8, 0
  %cf_z = and i1 %c_z, %f_z
  %cfi_z = and i1 %cf_z, %i_z
  br i1 %cfi_z, label %rd_ihdr_ok, label %fail_buf
rd_ihdr_ok:
  %bd_v = zext i8 %bd8 to i32
  %ct_v = zext i8 %ct8 to i32
  br label %chunk_next

chk_after_ihdr:
  ; Reject any chunk appearing before IHDR
  br i1 %seen_ihdr, label %chk_plte, label %fail_buf

chk_plte:
  ; 'PLTE' = 0x504C5445 = 1347179589; must be unique, before tRNS & IDAT, not ct=0/4
  %is_plte = icmp eq i32 %ctype, 1347179589
  br i1 %is_plte, label %c_plte, label %chk_trns
c_plte:
  %no_plte = xor i1 %seen_plte, true
  %no_trns_p = xor i1 %seen_trns, true
  %pre_idat_p = icmp eq i32 %idat_st, 0
  %not_g0 = icmp ne i32 %ct_cur, 0
  %not_g4 = icmp ne i32 %ct_cur, 4
  %plte_pos = icmp sgt i32 %cl32, 0
  %rem3 = urem i32 %cl32, 3
  %plte_m3 = icmp eq i32 %rem3, 0
  %plte_le = icmp ule i32 %cl32, 768
  %po0 = and i1 %no_plte, %no_trns_p
  %po1 = and i1 %pre_idat_p, %not_g0
  %po2 = and i1 %not_g4, %plte_pos
  %po3 = and i1 %plte_m3, %plte_le
  %po01 = and i1 %po0, %po1
  %po23 = and i1 %po2, %po3
  %plte_ok = and i1 %po01, %po23
  br i1 %plte_ok, label %c_plte_ok, label %fail_buf
c_plte_ok:
  %pcnt = udiv i32 %cl32, 3
  br label %chunk_next

chk_trns:
  ; 'tRNS' = 0x74524E53 = 1951551059; must be unique, before IDAT, and after PLTE for ct=3
  %is_trns = icmp eq i32 %ctype, 1951551059
  br i1 %is_trns, label %c_trns, label %chk_idat
c_trns:
  %no_trns_t = xor i1 %seen_trns, true
  %pre_idat_t = icmp eq i32 %idat_st, 0
  %not_ct3_t = icmp ne i32 %ct_cur, 3
  %ct3_plte_ok = or i1 %not_ct3_t, %seen_plte
  %to0 = and i1 %no_trns_t, %pre_idat_t
  %trns_ord_ok = and i1 %to0, %ct3_plte_ok
  br i1 %trns_ord_ok, label %chunk_next, label %fail_buf

chk_idat:
  ; 'IDAT' = 0x49444154 = 1229209940; must be contiguous and follow PLTE for ct=3
  %is_idat = icmp eq i32 %ctype, 1229209940
  br i1 %is_idat, label %c_idat, label %chk_iend
c_idat:
  %idat_contig = icmp ne i32 %idat_st, 2
  %not_ct3_i = icmp ne i32 %ct_cur, 3
  %idat_plte_ok = or i1 %not_ct3_i, %seen_plte
  %idat_ord_ok = and i1 %idat_contig, %idat_plte_ok
  br i1 %idat_ord_ok, label %c_idat_chk, label %fail_buf
c_idat_chk:
  %cl_nz = icmp sgt i32 %cl32, 0
  br i1 %cl_nz, label %c_idat_disp, label %chunk_next
c_idat_disp:
  ; Zero-copy single-IDAT: record first slice directly without allocating/copying into %idat.
  %is_id0 = icmp eq i32 %idat_cnt, 0
  br i1 %is_id0, label %c_idat_first, label %c_idat_chk2
c_idat_first:
  br label %chunk_next
c_idat_chk2:
  %is_id1 = icmp eq i32 %idat_cnt, 1
  br i1 %is_id1, label %c_idat_second, label %c_idat_push
c_idat_second:
  ; Second non-empty IDAT: pre-reserve %idat and copy first + second slices
  %fil64 = zext i32 %first_il to i64
  %sum_id = add i64 %fil64, %cl64
  %sum_ok = icmp ule i64 %sum_id, 134217727
  br i1 %sum_ok, label %c_idat_res, label %fail_buf
c_idat_res:
  %sum32 = trunc i64 %sum_id to i32
  %rok_id = call i32 @lml_buf_reserve(ptr %idat, i32 %sum32)
  %rok_ok = icmp ne i32 %rok_id, 0
  br i1 %rok_ok, label %c_idat_push1, label %fail_buf
c_idat_push1:
  %p1ok = call i32 @lml_buf_push_bytes(ptr %idat, ptr %first_ip, i32 %first_il)
  %p1_good = icmp ne i32 %p1ok, 0
  br i1 %p1_good, label %c_idat_push, label %fail_buf
c_idat_push:
  %pok = call i32 @lml_buf_push_bytes(ptr %idat, ptr %cdata, i32 %cl32)
  %pok_ok = icmp ne i32 %pok, 0
  br i1 %pok_ok, label %chunk_next, label %fail_buf

chk_iend:
  ; 'IEND' = 0x49454E44 = 1229278788
  %is_iend = icmp eq i32 %ctype, 1229278788
  br i1 %is_iend, label %c_iend, label %chk_unknown
c_iend:
  %iend_ok = icmp eq i64 %cl64, 0
  br i1 %iend_ok, label %chunks_done, label %fail_buf

chk_unknown:
  ; Reject unknown critical chunks: bit 5 (0x20) of first type byte must be 1 (ancillary)
  %type0 = load i8, ptr %tp, align 1
  %anc_bit = and i8 %type0, 32
  %is_anc = icmp ne i8 %anc_bit, 0
  %in_idat_u = icmp eq i32 %idat_st, 1
  %idat_st_unk = select i1 %in_idat_u, i32 2, i32 %idat_st
  br i1 %is_anc, label %chunk_next, label %fail_buf

chunk_next:
  %w_n = phi i32 [ %w_v, %rd_ihdr_ok ], [ %w_cur, %c_plte_ok ], [ %w_cur, %c_trns ], [ %w_cur, %c_idat_chk ], [ %w_cur, %c_idat_first ], [ %w_cur, %c_idat_push ], [ %w_cur, %chk_unknown ]
  %h_n = phi i32 [ %h_v, %rd_ihdr_ok ], [ %h_cur, %c_plte_ok ], [ %h_cur, %c_trns ], [ %h_cur, %c_idat_chk ], [ %h_cur, %c_idat_first ], [ %h_cur, %c_idat_push ], [ %h_cur, %chk_unknown ]
  %bd_n = phi i32 [ %bd_v, %rd_ihdr_ok ], [ %bd_cur, %c_plte_ok ], [ %bd_cur, %c_trns ], [ %bd_cur, %c_idat_chk ], [ %bd_cur, %c_idat_first ], [ %bd_cur, %c_idat_push ], [ %bd_cur, %chk_unknown ]
  %ct_n = phi i32 [ %ct_v, %rd_ihdr_ok ], [ %ct_cur, %c_plte_ok ], [ %ct_cur, %c_trns ], [ %ct_cur, %c_idat_chk ], [ %ct_cur, %c_idat_first ], [ %ct_cur, %c_idat_push ], [ %ct_cur, %chk_unknown ]
  %plte_n = phi ptr [ %plte_p, %rd_ihdr_ok ], [ %cdata, %c_plte_ok ], [ %plte_p, %c_trns ], [ %plte_p, %c_idat_chk ], [ %plte_p, %c_idat_first ], [ %plte_p, %c_idat_push ], [ %plte_p, %chk_unknown ]
  %plte_cnt_n = phi i32 [ %plte_n_cur, %rd_ihdr_ok ], [ %pcnt, %c_plte_ok ], [ %plte_n_cur, %c_trns ], [ %plte_n_cur, %c_idat_chk ], [ %plte_n_cur, %c_idat_first ], [ %plte_n_cur, %c_idat_push ], [ %plte_n_cur, %chk_unknown ]
  %trns_n = phi ptr [ %trns_p, %rd_ihdr_ok ], [ %trns_p, %c_plte_ok ], [ %cdata, %c_trns ], [ %trns_p, %c_idat_chk ], [ %trns_p, %c_idat_first ], [ %trns_p, %c_idat_push ], [ %trns_p, %chk_unknown ]
  %trns_len_n = phi i32 [ %trns_l_cur, %rd_ihdr_ok ], [ %trns_l_cur, %c_plte_ok ], [ %cl32, %c_trns ], [ %trns_l_cur, %c_idat_chk ], [ %trns_l_cur, %c_idat_first ], [ %trns_l_cur, %c_idat_push ], [ %trns_l_cur, %chk_unknown ]
  %seen_ihdr_n = phi i1 [ true, %rd_ihdr_ok ], [ %seen_ihdr, %c_plte_ok ], [ %seen_ihdr, %c_trns ], [ %seen_ihdr, %c_idat_chk ], [ %seen_ihdr, %c_idat_first ], [ %seen_ihdr, %c_idat_push ], [ %seen_ihdr, %chk_unknown ]
  %seen_plte_n = phi i1 [ %seen_plte, %rd_ihdr_ok ], [ true, %c_plte_ok ], [ %seen_plte, %c_trns ], [ %seen_plte, %c_idat_chk ], [ %seen_plte, %c_idat_first ], [ %seen_plte, %c_idat_push ], [ %seen_plte, %chk_unknown ]
  %seen_trns_n = phi i1 [ %seen_trns, %rd_ihdr_ok ], [ %seen_trns, %c_plte_ok ], [ true, %c_trns ], [ %seen_trns, %c_idat_chk ], [ %seen_trns, %c_idat_first ], [ %seen_trns, %c_idat_push ], [ %seen_trns, %chk_unknown ]
  %idat_st_n = phi i32 [ %idat_st, %rd_ihdr_ok ], [ %idat_st, %c_plte_ok ], [ %idat_st, %c_trns ], [ 1, %c_idat_chk ], [ 1, %c_idat_first ], [ 1, %c_idat_push ], [ %idat_st_unk, %chk_unknown ]
  %idat_cnt_n = phi i32 [ %idat_cnt, %rd_ihdr_ok ], [ %idat_cnt, %c_plte_ok ], [ %idat_cnt, %c_trns ], [ %idat_cnt, %c_idat_chk ], [ 1, %c_idat_first ], [ 2, %c_idat_push ], [ %idat_cnt, %chk_unknown ]
  %first_ip_n = phi ptr [ %first_ip, %rd_ihdr_ok ], [ %first_ip, %c_plte_ok ], [ %first_ip, %c_trns ], [ %first_ip, %c_idat_chk ], [ %cdata, %c_idat_first ], [ %first_ip, %c_idat_push ], [ %first_ip, %chk_unknown ]
  %first_il_n = phi i32 [ %first_il, %rd_ihdr_ok ], [ %first_il, %c_plte_ok ], [ %first_il, %c_trns ], [ %first_il, %c_idat_chk ], [ %cl32, %c_idat_first ], [ %first_il, %c_idat_push ], [ %first_il, %chk_unknown ]
  br label %chunk_loop

chunks_done:
  %wh_ok0 = icmp sgt i32 %w_cur, 0
  %wh_ok1 = icmp sgt i32 %h_cur, 0
  %is_ct0 = icmp eq i32 %ct_cur, 0
  %is_ct2 = icmp eq i32 %ct_cur, 2
  %is_ct3 = icmp eq i32 %ct_cur, 3
  %is_ct4 = icmp eq i32 %ct_cur, 4
  %is_ct6 = icmp eq i32 %ct_cur, 6
  %ct_ok0 = or i1 %is_ct0, %is_ct2
  %ct_ok1 = or i1 %is_ct3, %is_ct4
  %ct_ok2 = or i1 %ct_ok0, %ct_ok1
  %ct_ok = or i1 %ct_ok2, %is_ct6
  %is_bd1 = icmp eq i32 %bd_cur, 1
  %is_bd2 = icmp eq i32 %bd_cur, 2
  %is_bd4 = icmp eq i32 %bd_cur, 4
  %is_bd8 = icmp eq i32 %bd_cur, 8
  %is_bd16 = icmp eq i32 %bd_cur, 16
  %bd_sub = or i1 %is_bd1, %is_bd2
  %bd_sub4 = or i1 %bd_sub, %is_bd4
  %bd_ok0 = or i1 %bd_sub4, %is_bd8
  %bd_ok = or i1 %bd_ok0, %is_bd16
  ; Indexed (ct=3) must have valid palette and bd <= 8; ct in {2,4,6} require bd in {8,16}
  %pal_has = icmp ne ptr %plte_p, null
  %pal_cnt = icmp sgt i32 %plte_n_cur, 0
  %pal_valid0 = and i1 %pal_has, %pal_cnt
  %not_bd16 = xor i1 %is_bd16, true
  %pal_valid = and i1 %pal_valid0, %not_bd16
  %not_ct3 = xor i1 %is_ct3, true
  %ct3_ok = or i1 %not_ct3, %pal_valid
  %sub_allowed = or i1 %is_ct0, %is_ct3
  %not_sub = xor i1 %bd_sub4, true
  %sub_ok = or i1 %not_sub, %sub_allowed
  ; Validate tRNS chunk length for color type (ct=0 -> 2 B, ct=2 -> 6 B, ct=3 -> <= PLTE entries, ct=4/6 -> forbidden)
  %has_trns_chunk = icmp ne ptr %trns_p, null
  %t0_ok = icmp eq i32 %trns_l_cur, 2
  %t2_ok = icmp eq i32 %trns_l_cur, 6
  %t3_ok = icmp ule i32 %trns_l_cur, %plte_n_cur
  %tok_a = select i1 %is_ct0, i1 %t0_ok, i1 false
  %tok_b = select i1 %is_ct2, i1 %t2_ok, i1 %tok_a
  %tok_c = select i1 %is_ct3, i1 %t3_ok, i1 %tok_b
  %no_trns_chunk = xor i1 %has_trns_chunk, true
  %trns_ok = or i1 %no_trns_chunk, %tok_c
  %trns_nz = icmp sgt i32 %trns_l_cur, 0
  %use_trns = and i1 %has_trns_chunk, %trns_nz

  %wh_ok = and i1 %wh_ok0, %wh_ok1
  %hdr_ok0 = and i1 %wh_ok, %ct_ok
  %hdr_ok1 = and i1 %hdr_ok0, %bd_ok
  %hdr_ok2 = and i1 %hdr_ok1, %ct3_ok
  %hdr_ok3 = and i1 %hdr_ok2, %sub_ok
  %hdr_ok = and i1 %hdr_ok3, %trns_ok
  br i1 %hdr_ok, label %inflate_data, label %fail_buf

inflate_data:
  ; Samples per pixel: ct 0->1, 2->3, 3->1, 4->2, 6->4
  %spp0 = select i1 %is_ct2, i32 3, i32 1
  %spp1 = select i1 %is_ct4, i32 2, i32 %spp0
  %spp = select i1 %is_ct6, i32 4, i32 %spp1

  %w64 = zext i32 %w_cur to i64
  %h64 = zext i32 %h_cur to i64
  %spp64 = zext i32 %spp to i64
  %bd64 = zext i32 %bd_cur to i64
  %bits_px = mul i64 %spp64, %bd64
  %br_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %w64, i64 %bits_px)
  %bits_row = extractvalue { i64, i1 } %br_ov, 0
  %ov_br = extractvalue { i64, i1 } %br_ov, 1
  %br7_ov = call { i64, i1 } @llvm.uadd.with.overflow.i64(i64 %bits_row, i64 7)
  %br7 = extractvalue { i64, i1 } %br7_ov, 0
  %ov_br7 = extractvalue { i64, i1 } %br7_ov, 1
  %row_bytes = lshr i64 %br7, 3
  %bpp0 = add i64 %bits_px, 7
  %bpp1 = lshr i64 %bpp0, 3
  %bpp_z = icmp eq i64 %bpp1, 0
  %bpp = select i1 %bpp_z, i64 1, i64 %bpp1
  %st_ov = call { i64, i1 } @llvm.uadd.with.overflow.i64(i64 %row_bytes, i64 1)
  %stride = extractvalue { i64, i1 } %st_ov, 0
  %ov_st = extractvalue { i64, i1 } %st_ov, 1
  %rsz_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %h64, i64 %stride)
  %raw_sz = extractvalue { i64, i1 } %rsz_ov, 0
  %ov_rsz = extractvalue { i64, i1 } %rsz_ov, 1

  ; Guard against 64-bit overflow and enforce 256 MiB decompressed scanline cap
  %ov_a = or i1 %ov_br, %ov_br7
  %ov_b = or i1 %ov_st, %ov_rsz
  %any_ov = or i1 %ov_a, %ov_b
  %rsz_z = icmp eq i64 %raw_sz, 0
  %rsz_hi = icmp ugt i64 %raw_sz, 268435456
  %cap_bad = or i1 %rsz_z, %rsz_hi
  %sz_bad = or i1 %any_ov, %cap_bad
  br i1 %sz_bad, label %fail_buf, label %chk_idat_nonempty

chk_idat_nonempty:
  %id_none = icmp eq i32 %idat_cnt, 0
  br i1 %id_none, label %fail_buf, label %sel_idat

sel_idat:
  %id_single = icmp eq i32 %idat_cnt, 1
  br i1 %id_single, label %alloc_raw, label %load_idat_buf

load_idat_buf:
  %idp = getelementptr %struct.LmlByteBuf, ptr %idat, i64 0, i32 0
  %ilp = getelementptr %struct.LmlByteBuf, ptr %idat, i64 0, i32 1
  %ibuf_data = load ptr, ptr %idp, align 8
  %ibuf_len32 = load i32, ptr %ilp, align 4
  %id_null = icmp eq ptr %ibuf_data, null
  %id_empty = icmp sle i32 %ibuf_len32, 0
  %id_bad = or i1 %id_null, %id_empty
  br i1 %id_bad, label %fail_buf, label %alloc_raw

alloc_raw:
  %idata = phi ptr [ %first_ip, %sel_idat ], [ %ibuf_data, %load_idat_buf ]
  %ilen32 = phi i32 [ %first_il, %sel_idat ], [ %ibuf_len32, %load_idat_buf ]
  ; Uninitialized allocation: zlib writes all raw_sz bytes (verified via dlen == raw_sz)
  %raw = call ptr @lml_alloc(i64 %raw_sz)
  %raw_null = icmp eq ptr %raw, null
  br i1 %raw_null, label %fail_buf, label %do_zlib

do_zlib:
  %ilen = zext i32 %ilen32 to i64
  store i64 0, ptr %dec_len, align 8
  %zok = call i32 @lml_zlib_decompress(ptr %idata, i64 %ilen, ptr %raw, i64 %raw_sz, ptr %dec_len)
  call void @lml_buf_free(ptr %idat)
  %z_good = icmp ne i32 %zok, 0
  %dlen = load i64, ptr %dec_len, align 8
  %len_ok = icmp eq i64 %dlen, %raw_sz
  %z_all_ok = and i1 %z_good, %len_ok
  br i1 %z_all_ok, label %decide_layout, label %fail_raw

decide_layout:
  ; Standard 8-bit non-indexed/non-GA/non-tRNS PNGs (ct=0/2/6, bd=8):
  ; unfilter + compact in-place in a single pass and transfer %raw directly to out_img->pixels!
  %not_ct4 = xor i1 %is_ct4, true
  %not_trns = xor i1 %use_trns, true
  %can_fast0 = and i1 %not_ct3, %not_ct4
  %can_fast1 = and i1 %can_fast0, %not_trns
  %can_direct = and i1 %is_bd8, %can_fast1
  br i1 %can_direct, label %uf_direct_loop, label %uf_loop

; Single-pass fused unfilter + in-place compaction:
; row y src = raw + y*(row_bytes+1) + 1 -> dst = raw + y*row_bytes (strictly backward shift by y+1 >= 1).
uf_direct_loop:
  %dy = phi i64 [ 0, %decide_layout ], [ %dy1, %uf_direct_apply ]
  %ds_off = phi i64 [ 0, %decide_layout ], [ %ds_off_n, %uf_direct_apply ]
  %dd_off = phi i64 [ 0, %decide_layout ], [ %dd_off_n, %uf_direct_apply ]
  %dfp = getelementptr i8, ptr %raw, i64 %ds_off
  %dftype = load i8, ptr %dfp, align 1
  %dft_ok = icmp ule i8 %dftype, 4
  br i1 %dft_ok, label %uf_direct_apply, label %fail_raw

uf_direct_apply:
  %ds_row_off = add i64 %ds_off, 1
  %dsrc_row = getelementptr i8, ptr %raw, i64 %ds_row_off
  %ddst_row = getelementptr i8, ptr %raw, i64 %dd_off
  %dis_y0 = icmp eq i64 %dy, 0
  %dprev_off = sub i64 %dd_off, %row_bytes
  %dprev_cand = getelementptr i8, ptr %raw, i64 %dprev_off
  %dprev_row = select i1 %dis_y0, ptr null, ptr %dprev_cand
  call void @png_unfilter_row(ptr %ddst_row, ptr %dsrc_row, ptr %dprev_row, i64 %row_bytes, i64 %bpp, i8 %dftype)
  %dy1 = add i64 %dy, 1
  %ds_off_n = add i64 %ds_off, %stride
  %dd_off_n = add i64 %dd_off, %row_bytes
  %dmore = icmp slt i64 %dy1, %h64
  br i1 %dmore, label %uf_direct_loop, label %done_direct

done_direct:
  %dir_ch0 = select i1 %is_ct6, i32 4, i32 3
  %dir_ch = select i1 %is_ct0, i32 1, i32 %dir_ch0
  %dir_bytes = mul i64 %h64, %row_bytes
  %o0 = getelementptr %struct.LmlImage, ptr %out_img, i64 0, i32 0
  %o1 = getelementptr %struct.LmlImage, ptr %out_img, i64 0, i32 1
  %o2 = getelementptr %struct.LmlImage, ptr %out_img, i64 0, i32 2
  %o3 = getelementptr %struct.LmlImage, ptr %out_img, i64 0, i32 3
  %o4 = getelementptr %struct.LmlImage, ptr %out_img, i64 0, i32 4
  %o5 = getelementptr %struct.LmlImage, ptr %out_img, i64 0, i32 5
  %o6 = getelementptr %struct.LmlImage, ptr %out_img, i64 0, i32 6
  %o7 = getelementptr %struct.LmlImage, ptr %out_img, i64 0, i32 7
  store i32 %w_cur, ptr %o0, align 4
  store i32 %h_cur, ptr %o1, align 4
  store i32 %dir_ch, ptr %o2, align 4
  store i32 0, ptr %o3, align 4
  store i32 1, ptr %o4, align 4
  store i32 0, ptr %o5, align 4
  store ptr %raw, ptr %o6, align 8
  store i64 %dir_bytes, ptr %o7, align 8
  ret i32 1

; Non-direct PNGs (16-bit, sub-8-bit, paletted, Gray+Alpha, or tRNS): unfilter in-place then expand.
uf_loop:
  %uy = phi i64 [ 0, %decide_layout ], [ %uy1, %uf_apply ]
  %uoff = phi i64 [ 0, %decide_layout ], [ %uoff_n, %uf_apply ]
  %fp = getelementptr i8, ptr %raw, i64 %uoff
  %ftype = load i8, ptr %fp, align 1
  ; PNG spec defines only filter types 0..4; reject 5..255
  %ft_ok = icmp ule i8 %ftype, 4
  br i1 %ft_ok, label %uf_apply, label %fail_raw
uf_apply:
  %c_off = add i64 %uoff, 1
  %cur_row = getelementptr i8, ptr %raw, i64 %c_off
  %is_y0 = icmp eq i64 %uy, 0
  %poff = sub i64 %c_off, %stride
  %prev_cand = getelementptr i8, ptr %raw, i64 %poff
  %prev_row = select i1 %is_y0, ptr null, ptr %prev_cand
  call void @png_unfilter_row(ptr %cur_row, ptr %cur_row, ptr %prev_row, i64 %row_bytes, i64 %bpp, i8 %ftype)
  %uy1 = add i64 %uy, 1
  %uoff_n = add i64 %uoff, %stride
  %umore = icmp slt i64 %uy1, %h64
  br i1 %umore, label %uf_loop, label %expand

expand:
  ; Output layout:
  ;   tRNS active (ct=0/2/3)           -> 4 channels ("R","G","B","A")
  ;   ct=0 (Gray)                      -> 1 channel ("Y")
  ;   ct=2 or ct=3 (RGB / Paletted)    -> 3 channels ("R","G","B")
  ;   ct=4 (Gray+Alpha) or ct=6 (RGBA) -> 4 channels ("R","G","B","A")
  ;   bd=16 -> Half (fmt=1), linear (enc=0); color channels sRGB->linear, alpha linear
  ;   bd<=8 -> U8 (fmt=0), sRGB (enc=1); alpha channel stays linear in lml_img_{get,set}_channel
  %has_alpha_ct = or i1 %is_ct4, %is_ct6
  %ch_non_gray = select i1 %has_alpha_ct, i32 4, i32 3
  %out_ch0 = select i1 %is_ct0, i32 1, i32 %ch_non_gray
  %out_ch = select i1 %use_trns, i32 4, i32 %out_ch0
  %out_fmt = select i1 %is_bd16, i32 1, i32 0
  %out_enc = select i1 %is_bd16, i32 0, i32 1
  %iok = call i32 @lml_img_init(ptr %out_img, i32 %w_cur, i32 %h_cur, i32 %out_ch, i32 %out_fmt, i32 %out_enc)
  %ok_i = icmp ne i32 %iok, 0
  br i1 %ok_i, label %prep_trns, label %fail_raw

prep_trns:
  %trns_ct0 = and i1 %use_trns, %is_ct0
  br i1 %trns_ct0, label %ld_trns0, label %chk_trns2
ld_trns0:
  %t0_p0 = getelementptr i8, ptr %trns_p, i64 0
  %t0_p1 = getelementptr i8, ptr %trns_p, i64 1
  %t0_b0 = load i8, ptr %t0_p0, align 1
  %t0_b1 = load i8, ptr %t0_p1, align 1
  %t0_hi = zext i8 %t0_b0 to i32
  %t0_lo = zext i8 %t0_b1 to i32
  %t0_hs = shl i32 %t0_hi, 8
  %t0_val = or i32 %t0_hs, %t0_lo
  br label %chk_trns2
chk_trns2:
  %trns_gray = phi i32 [ %t0_val, %ld_trns0 ], [ -1, %prep_trns ]
  %trns_ct2 = and i1 %use_trns, %is_ct2
  br i1 %trns_ct2, label %ld_trns2, label %copy_pixels
ld_trns2:
  %t2_p0 = getelementptr i8, ptr %trns_p, i64 0
  %t2_p1 = getelementptr i8, ptr %trns_p, i64 1
  %t2_p2 = getelementptr i8, ptr %trns_p, i64 2
  %t2_p3 = getelementptr i8, ptr %trns_p, i64 3
  %t2_p4 = getelementptr i8, ptr %trns_p, i64 4
  %t2_p5 = getelementptr i8, ptr %trns_p, i64 5
  %t2_r0 = load i8, ptr %t2_p0, align 1
  %t2_r1 = load i8, ptr %t2_p1, align 1
  %t2_g0 = load i8, ptr %t2_p2, align 1
  %t2_g1 = load i8, ptr %t2_p3, align 1
  %t2_b0 = load i8, ptr %t2_p4, align 1
  %t2_b1 = load i8, ptr %t2_p5, align 1
  %t2_rhi = zext i8 %t2_r0 to i32
  %t2_rlo = zext i8 %t2_r1 to i32
  %t2_rhs = shl i32 %t2_rhi, 8
  %t2_rv = or i32 %t2_rhs, %t2_rlo
  %t2_ghi = zext i8 %t2_g0 to i32
  %t2_glo = zext i8 %t2_g1 to i32
  %t2_ghs = shl i32 %t2_ghi, 8
  %t2_gv = or i32 %t2_ghs, %t2_glo
  %t2_bhi = zext i8 %t2_b0 to i32
  %t2_blo = zext i8 %t2_b1 to i32
  %t2_bhs = shl i32 %t2_bhi, 8
  %t2_bv = or i32 %t2_bhs, %t2_blo
  br label %copy_pixels

copy_pixels:
  %trns_r = phi i32 [ %t2_rv, %ld_trns2 ], [ -1, %chk_trns2 ]
  %trns_g = phi i32 [ %t2_gv, %ld_trns2 ], [ -1, %chk_trns2 ]
  %trns_b = phi i32 [ %t2_bv, %ld_trns2 ], [ -1, %chk_trns2 ]
  %pixp = getelementptr %struct.LmlImage, ptr %out_img, i64 0, i32 6
  %dst = load ptr, ptr %pixp, align 8
  %och64 = zext i32 %out_ch to i64
  br label %py_loop

py_loop:
  %y = phi i64 [ 0, %copy_pixels ], [ %y1, %py_next ]
  %ydone = icmp sge i64 %y, %h64
  br i1 %ydone, label %done_ok, label %px_init

px_init:
  %roff0 = mul i64 %y, %stride
  %roff = add i64 %roff0, 1
  %srow = getelementptr i8, ptr %raw, i64 %roff
  %drow_px = mul i64 %y, %w64
  %drow_off = mul i64 %drow_px, %och64
  %drow8 = getelementptr i8, ptr %dst, i64 %drow_off
  %drow16 = getelementptr i16, ptr %dst, i64 %drow_off
  br label %px_loop

px_loop:
  %x = phi i64 [ 0, %px_init ], [ %x1, %px_next ]
  %xdone = icmp sge i64 %x, %w64
  br i1 %xdone, label %py_next, label %px_body

px_body:
  %doff = mul i64 %x, %och64
  %dp = getelementptr i8, ptr %drow8, i64 %doff
  br i1 %is_ct3, label %do_pal, label %do_nonpal

do_pal:
  ; Extract palette index (supports bd=1,2,4,8); output RGB or RGBA (when tRNS present)
  %bit_pos = mul i64 %x, %bd64
  %byte_i = lshr i64 %bit_pos, 3
  %sub_b = and i64 %bit_pos, 7
  %sbp = getelementptr i8, ptr %srow, i64 %byte_i
  %psb = load i8, ptr %sbp, align 1
  %sb32 = zext i8 %psb to i32
  %rem_sh0 = sub i64 8, %bd64
  %rem_sh = sub i64 %rem_sh0, %sub_b
  %sh32 = trunc i64 %rem_sh to i32
  %shifted = lshr i32 %sb32, %sh32
  %bd32_sh = shl i32 1, %bd_cur
  %mask = sub i32 %bd32_sh, 1
  %pidx = and i32 %shifted, %mask
  %p_inb = icmp slt i32 %pidx, %plte_n_cur
  br i1 %p_inb, label %pal_ld, label %fail_img_raw
pal_ld:
  %pidx64 = zext i32 %pidx to i64
  %p3 = mul i64 %pidx64, 3
  %pp0 = getelementptr i8, ptr %plte_p, i64 %p3
  %p3_1 = add i64 %p3, 1
  %p3_2 = add i64 %p3, 2
  %pp1 = getelementptr i8, ptr %plte_p, i64 %p3_1
  %pp2 = getelementptr i8, ptr %plte_p, i64 %p3_2
  %sr = load i8, ptr %pp0, align 1
  %sg = load i8, ptr %pp1, align 1
  %sb_v = load i8, ptr %pp2, align 1
  %dp1 = getelementptr i8, ptr %dp, i64 1
  %dp2 = getelementptr i8, ptr %dp, i64 2
  store i8 %sr, ptr %dp, align 1
  store i8 %sg, ptr %dp1, align 1
  store i8 %sb_v, ptr %dp2, align 1
  br i1 %use_trns, label %pal_alpha, label %px_next
pal_alpha:
  %pa_in = icmp slt i32 %pidx, %trns_l_cur
  br i1 %pa_in, label %pal_a_ld, label %pal_a_st
pal_a_ld:
  %pa_i64 = zext i32 %pidx to i64
  %pa_p = getelementptr i8, ptr %trns_p, i64 %pa_i64
  %pa_v = load i8, ptr %pa_p, align 1
  br label %pal_a_st
pal_a_st:
  %sa = phi i8 [ %pa_v, %pal_a_ld ], [ -1, %pal_alpha ]
  %dp3 = getelementptr i8, ptr %dp, i64 3
  store i8 %sa, ptr %dp3, align 1
  br label %px_next

do_nonpal:
  br i1 %is_bd16, label %do_16, label %chk_bd8

chk_bd8:
  br i1 %is_bd8, label %do_bd8_sp, label %do_sub8

do_bd8_sp:
  br i1 %is_ct4, label %do_ga8, label %chk_ct0_t8

do_ga8:
  ; 8-bit Gray+Alpha (ct=4): expand (Y, A) -> 4-channel RGBA (Y, Y, Y, A); alpha stays linear
  %ga_off = shl i64 %x, 1
  %ga_off1 = add i64 %ga_off, 1
  %ga_py = getelementptr i8, ptr %srow, i64 %ga_off
  %ga_pa = getelementptr i8, ptr %srow, i64 %ga_off1
  %ga_y = load i8, ptr %ga_py, align 1
  %ga_a = load i8, ptr %ga_pa, align 1
  %ga_d1 = getelementptr i8, ptr %dp, i64 1
  %ga_d2 = getelementptr i8, ptr %dp, i64 2
  %ga_d3 = getelementptr i8, ptr %dp, i64 3
  store i8 %ga_y, ptr %dp, align 1
  store i8 %ga_y, ptr %ga_d1, align 1
  store i8 %ga_y, ptr %ga_d2, align 1
  store i8 %ga_a, ptr %ga_d3, align 1
  br label %px_next

chk_ct0_t8:
  ; Reached when !can_direct && is_bd8 && !is_ct3 && !is_ct4 => ct=0 or ct=2 with tRNS
  br i1 %is_ct0, label %do_ct0_t8, label %do_ct2_t8

do_ct0_t8:
  %g8_p = getelementptr i8, ptr %srow, i64 %x
  %g8_v = load i8, ptr %g8_p, align 1
  %g8_32 = zext i8 %g8_v to i32
  %g8_tr = icmp eq i32 %g8_32, %trns_gray
  %g8_a = select i1 %g8_tr, i8 0, i8 -1
  %g8_d1 = getelementptr i8, ptr %dp, i64 1
  %g8_d2 = getelementptr i8, ptr %dp, i64 2
  %g8_d3 = getelementptr i8, ptr %dp, i64 3
  store i8 %g8_v, ptr %dp, align 1
  store i8 %g8_v, ptr %g8_d1, align 1
  store i8 %g8_v, ptr %g8_d2, align 1
  store i8 %g8_a, ptr %g8_d3, align 1
  br label %px_next

do_ct2_t8:
  %c2_off = mul i64 %x, 3
  %c2_o1 = add i64 %c2_off, 1
  %c2_o2 = add i64 %c2_off, 2
  %c2_p0 = getelementptr i8, ptr %srow, i64 %c2_off
  %c2_p1 = getelementptr i8, ptr %srow, i64 %c2_o1
  %c2_p2 = getelementptr i8, ptr %srow, i64 %c2_o2
  %c2_r = load i8, ptr %c2_p0, align 1
  %c2_g = load i8, ptr %c2_p1, align 1
  %c2_b = load i8, ptr %c2_p2, align 1
  %c2_r32 = zext i8 %c2_r to i32
  %c2_g32 = zext i8 %c2_g to i32
  %c2_b32 = zext i8 %c2_b to i32
  %c2_mr = icmp eq i32 %c2_r32, %trns_r
  %c2_mg = icmp eq i32 %c2_g32, %trns_g
  %c2_mb = icmp eq i32 %c2_b32, %trns_b
  %c2_m0 = and i1 %c2_mr, %c2_mg
  %c2_m = and i1 %c2_m0, %c2_mb
  %c2_a = select i1 %c2_m, i8 0, i8 -1
  %c2_d1 = getelementptr i8, ptr %dp, i64 1
  %c2_d2 = getelementptr i8, ptr %dp, i64 2
  %c2_d3 = getelementptr i8, ptr %dp, i64 3
  store i8 %c2_r, ptr %dp, align 1
  store i8 %c2_g, ptr %c2_d1, align 1
  store i8 %c2_b, ptr %c2_d2, align 1
  store i8 %c2_a, ptr %c2_d3, align 1
  br label %px_next

do_16:
  %dp16_base = getelementptr i16, ptr %drow16, i64 %doff
  br i1 %use_trns, label %do_16_trns, label %do_16_chk_ga

do_16_chk_ga:
  br i1 %is_ct4, label %do_16_ga, label %c16_loop

do_16_ga:
  ; 16-bit Gray+Alpha (ct=4): expand (Y, A) -> 4-channel linear Half RGBA (Y, Y, Y, A)
  %ga16_o0 = shl i64 %x, 2
  %ga16_o1 = add i64 %ga16_o0, 1
  %ga16_o2 = add i64 %ga16_o0, 2
  %ga16_o3 = add i64 %ga16_o0, 3
  %ga16_p0 = getelementptr i8, ptr %srow, i64 %ga16_o0
  %ga16_p1 = getelementptr i8, ptr %srow, i64 %ga16_o1
  %ga16_p2 = getelementptr i8, ptr %srow, i64 %ga16_o2
  %ga16_p3 = getelementptr i8, ptr %srow, i64 %ga16_o3
  %ga16_yh = load i8, ptr %ga16_p0, align 1
  %ga16_yl = load i8, ptr %ga16_p1, align 1
  %ga16_ah = load i8, ptr %ga16_p2, align 1
  %ga16_al = load i8, ptr %ga16_p3, align 1
  %ga16_yh32 = zext i8 %ga16_yh to i32
  %ga16_yl32 = zext i8 %ga16_yl to i32
  %ga16_yhs = shl i32 %ga16_yh32, 8
  %ga16_yu = or i32 %ga16_yhs, %ga16_yl32
  %ga16_ah32 = zext i8 %ga16_ah to i32
  %ga16_al32 = zext i8 %ga16_al to i32
  %ga16_ahs = shl i32 %ga16_ah32, 8
  %ga16_au = or i32 %ga16_ahs, %ga16_al32
  %ga16_yf = uitofp i32 %ga16_yu to float
  %ga16_y0 = fmul float %ga16_yf, 0x3EF0001000000000 ; 1.0f / 65535.0f
  %ga16_ylin = call float @lml_srgb_to_linear(float %ga16_y0)
  %ga16_yh16 = call i16 @lml_f32_to_half(float %ga16_ylin)
  %ga16_af = uitofp i32 %ga16_au to float
  %ga16_a0 = fmul float %ga16_af, 0x3EF0001000000000 ; 1.0f / 65535.0f
  %ga16_ah16 = call i16 @lml_f32_to_half(float %ga16_a0)
  %ga16_d1 = getelementptr i16, ptr %dp16_base, i64 1
  %ga16_d2 = getelementptr i16, ptr %dp16_base, i64 2
  %ga16_d3 = getelementptr i16, ptr %dp16_base, i64 3
  store i16 %ga16_yh16, ptr %dp16_base, align 2
  store i16 %ga16_yh16, ptr %ga16_d1, align 2
  store i16 %ga16_yh16, ptr %ga16_d2, align 2
  store i16 %ga16_ah16, ptr %ga16_d3, align 2
  br label %px_next

do_16_trns:
  br i1 %is_ct0, label %do_16_ct0_t, label %do_16_ct2_t

do_16_ct0_t:
  %g16_o0 = shl i64 %x, 1
  %g16_o1 = add i64 %g16_o0, 1
  %g16_ph = getelementptr i8, ptr %srow, i64 %g16_o0
  %g16_pl = getelementptr i8, ptr %srow, i64 %g16_o1
  %g16_hi = load i8, ptr %g16_ph, align 1
  %g16_lo = load i8, ptr %g16_pl, align 1
  %g16_h32 = zext i8 %g16_hi to i32
  %g16_l32 = zext i8 %g16_lo to i32
  %g16_hs = shl i32 %g16_h32, 8
  %g16_u = or i32 %g16_hs, %g16_l32
  %g16_vf = uitofp i32 %g16_u to float
  %g16_v0 = fmul float %g16_vf, 0x3EF0001000000000 ; 1.0f / 65535.0f
  %g16_vl = call float @lml_srgb_to_linear(float %g16_v0)
  %g16_h = call i16 @lml_f32_to_half(float %g16_vl)
  %g16_tr = icmp eq i32 %g16_u, %trns_gray
  %g16_a = select i1 %g16_tr, i16 0, i16 15360 ; 0.0h or 1.0h (0x3C00)
  %g16_d1 = getelementptr i16, ptr %dp16_base, i64 1
  %g16_d2 = getelementptr i16, ptr %dp16_base, i64 2
  %g16_d3 = getelementptr i16, ptr %dp16_base, i64 3
  store i16 %g16_h, ptr %dp16_base, align 2
  store i16 %g16_h, ptr %g16_d1, align 2
  store i16 %g16_h, ptr %g16_d2, align 2
  store i16 %g16_a, ptr %g16_d3, align 2
  br label %px_next

do_16_ct2_t:
  %r16_x3 = mul i64 %x, 3
  %r16_o0 = shl i64 %r16_x3, 1
  %r16_o1 = add i64 %r16_o0, 1
  %r16_o2 = add i64 %r16_o0, 2
  %r16_o3 = add i64 %r16_o0, 3
  %r16_o4 = add i64 %r16_o0, 4
  %r16_o5 = add i64 %r16_o0, 5
  %r16_p0 = getelementptr i8, ptr %srow, i64 %r16_o0
  %r16_p1 = getelementptr i8, ptr %srow, i64 %r16_o1
  %r16_p2 = getelementptr i8, ptr %srow, i64 %r16_o2
  %r16_p3 = getelementptr i8, ptr %srow, i64 %r16_o3
  %r16_p4 = getelementptr i8, ptr %srow, i64 %r16_o4
  %r16_p5 = getelementptr i8, ptr %srow, i64 %r16_o5
  %r16_rh = load i8, ptr %r16_p0, align 1
  %r16_rl = load i8, ptr %r16_p1, align 1
  %r16_gh = load i8, ptr %r16_p2, align 1
  %r16_gl = load i8, ptr %r16_p3, align 1
  %r16_bh = load i8, ptr %r16_p4, align 1
  %r16_bl = load i8, ptr %r16_p5, align 1
  %r16_rh32 = zext i8 %r16_rh to i32
  %r16_rl32 = zext i8 %r16_rl to i32
  %r16_rhs = shl i32 %r16_rh32, 8
  %r16_ru = or i32 %r16_rhs, %r16_rl32
  %r16_gh32 = zext i8 %r16_gh to i32
  %r16_gl32 = zext i8 %r16_gl to i32
  %r16_ghs = shl i32 %r16_gh32, 8
  %r16_gu = or i32 %r16_ghs, %r16_gl32
  %r16_bh32 = zext i8 %r16_bh to i32
  %r16_bl32 = zext i8 %r16_bl to i32
  %r16_bhs = shl i32 %r16_bh32, 8
  %r16_bu = or i32 %r16_bhs, %r16_bl32
  %r16_rf = uitofp i32 %r16_ru to float
  %r16_r0 = fmul float %r16_rf, 0x3EF0001000000000 ; 1.0f / 65535.0f
  %r16_rlv = call float @lml_srgb_to_linear(float %r16_r0)
  %r16_rhv = call i16 @lml_f32_to_half(float %r16_rlv)
  %r16_gf = uitofp i32 %r16_gu to float
  %r16_g0 = fmul float %r16_gf, 0x3EF0001000000000
  %r16_glv = call float @lml_srgb_to_linear(float %r16_g0)
  %r16_ghv = call i16 @lml_f32_to_half(float %r16_glv)
  %r16_bf = uitofp i32 %r16_bu to float
  %r16_b0 = fmul float %r16_bf, 0x3EF0001000000000
  %r16_blv = call float @lml_srgb_to_linear(float %r16_b0)
  %r16_bhv = call i16 @lml_f32_to_half(float %r16_blv)
  %r16_mr = icmp eq i32 %r16_ru, %trns_r
  %r16_mg = icmp eq i32 %r16_gu, %trns_g
  %r16_mb = icmp eq i32 %r16_bu, %trns_b
  %r16_m0 = and i1 %r16_mr, %r16_mg
  %r16_m = and i1 %r16_m0, %r16_mb
  %r16_a = select i1 %r16_m, i16 0, i16 15360 ; 0.0h or 1.0h (0x3C00)
  %r16_d1 = getelementptr i16, ptr %dp16_base, i64 1
  %r16_d2 = getelementptr i16, ptr %dp16_base, i64 2
  %r16_d3 = getelementptr i16, ptr %dp16_base, i64 3
  store i16 %r16_rhv, ptr %dp16_base, align 2
  store i16 %r16_ghv, ptr %r16_d1, align 2
  store i16 %r16_bhv, ptr %r16_d2, align 2
  store i16 %r16_a, ptr %r16_d3, align 2
  br label %px_next

c16_loop:
  %ci = phi i64 [ 0, %do_16_chk_ga ], [ %ci1, %c16_store ]
  %xs = mul i64 %x, %spp64
  %xsc = add i64 %xs, %ci
  %soff = shl i64 %xsc, 1
  %soff1 = add i64 %soff, 1
  %sp_hi = getelementptr i8, ptr %srow, i64 %soff
  %sp_lo = getelementptr i8, ptr %srow, i64 %soff1
  %hi8 = load i8, ptr %sp_hi, align 1
  %lo8 = load i8, ptr %sp_lo, align 1
  %hi32 = zext i8 %hi8 to i32
  %lo32 = zext i8 %lo8 to i32
  %hi_sh = shl i32 %hi32, 8
  %u16v = or i32 %hi_sh, %lo32
  %vf = uitofp i32 %u16v to float
  %v0 = fmul float %vf, 0x3EF0001000000000 ; 1.0f / 65535.0f
  ; Keep RGBA alpha channel (out_ch == 4 && ci == 3) linear per PNG spec
  %is_a16 = icmp eq i64 %ci, 3
  br i1 %is_a16, label %c16_store, label %c16_srgb
c16_srgb:
  %vlin_c = call float @lml_srgb_to_linear(float %v0)
  br label %c16_store
c16_store:
  %vlin = phi float [ %v0, %c16_loop ], [ %vlin_c, %c16_srgb ]
  %h16 = call i16 @lml_f32_to_half(float %vlin)
  %dp16 = getelementptr i16, ptr %dp16_base, i64 %ci
  store i16 %h16, ptr %dp16, align 2
  %ci1 = add i64 %ci, 1
  %cmore = icmp slt i64 %ci1, %och64
  br i1 %cmore, label %c16_loop, label %px_next

do_sub8:
  %gbp = mul i64 %x, %bd64
  %gbi = lshr i64 %gbp, 3
  %gsub = and i64 %gbp, 7
  %gsp = getelementptr i8, ptr %srow, i64 %gbi
  %gsb = load i8, ptr %gsp, align 1
  %gsb32 = zext i8 %gsb to i32
  %gsh0 = sub i64 8, %bd64
  %gsh = sub i64 %gsh0, %gsub
  %gsh32 = trunc i64 %gsh to i32
  %gval0 = lshr i32 %gsb32, %gsh32
  %gmax0 = shl i32 1, %bd_cur
  %gmax = sub i32 %gmax0, 1
  %gval = and i32 %gval0, %gmax
  %gsc0 = mul i32 %gval, 255
  %gsc = udiv i32 %gsc0, %gmax
  %gb = trunc i32 %gsc to i8
  br i1 %use_trns, label %sub8_trns, label %sub8_gray
sub8_trns:
  %s8_tr = icmp eq i32 %gval, %trns_gray
  %s8_a = select i1 %s8_tr, i8 0, i8 -1
  %s8_d1 = getelementptr i8, ptr %dp, i64 1
  %s8_d2 = getelementptr i8, ptr %dp, i64 2
  %s8_d3 = getelementptr i8, ptr %dp, i64 3
  store i8 %gb, ptr %dp, align 1
  store i8 %gb, ptr %s8_d1, align 1
  store i8 %gb, ptr %s8_d2, align 1
  store i8 %s8_a, ptr %s8_d3, align 1
  br label %px_next
sub8_gray:
  store i8 %gb, ptr %dp, align 1
  br label %px_next

px_next:
  %x1 = add i64 %x, 1
  br label %px_loop

py_next:
  %y1 = add i64 %y, 1
  br label %py_loop

done_ok:
  call void @lml_free(ptr %raw)
  ret i32 1

fail_img_raw:
  call void @lml_img_free(ptr %out_img)
  call void @lml_free(ptr %raw)
  ret i32 0

fail_raw:
  call void @lml_free(ptr %raw)
  br label %fail

fail_buf:
  call void @lml_buf_free(ptr %idat)
  br label %fail

fail:
  %has_o = icmp ne ptr %out_img, null
  br i1 %has_o, label %zero_o, label %ret_fail
zero_o:
  call void @llvm.memset.p0.i8.i64(ptr %out_img, i8 0, i64 40, i1 false)
  br label %ret_fail
ret_fail:
  ret i32 0
}

; ============================================================================
; PNG Encoder (8-bit sRGB + linear alpha + SIMD Sub Filter + zlib + CRC32)
; ============================================================================

define internal i32 @png_push_chunk(ptr %bb, ptr %type4, ptr %data, i32 %len) nounwind {
entry:
  %len_be = alloca i32, align 4
  %crc_be = alloca i32, align 4
  %neg = icmp slt i32 %len, 0
  br i1 %neg, label %fail, label %push_hdr
push_hdr:
  %lb = call i32 @llvm.bswap.i32(i32 %len)
  store i32 %lb, ptr %len_be, align 4
  %e0 = call i32 @lml_buf_push_bytes(ptr %bb, ptr %len_be, i32 4)
  %ok0 = icmp ne i32 %e0, 0
  br i1 %ok0, label %push_type, label %fail
push_type:
  %e1 = call i32 @lml_buf_push_bytes(ptr %bb, ptr %type4, i32 4)
  %ok1 = icmp ne i32 %e1, 0
  br i1 %ok1, label %calc_c1, label %fail
calc_c1:
  %c1 = call i32 @lml_crc32(ptr %type4, i64 4, i32 0)
  %has_d = icmp sgt i32 %len, 0
  br i1 %has_d, label %push_d, label %finish
push_d:
  %e2 = call i32 @lml_buf_push_bytes(ptr %bb, ptr %data, i32 %len)
  %ok2 = icmp ne i32 %e2, 0
  br i1 %ok2, label %calc_c2, label %fail
calc_c2:
  %l64 = zext i32 %len to i64
  %c2 = call i32 @lml_crc32(ptr %data, i64 %l64, i32 %c1)
  br label %finish
finish:
  %crc = phi i32 [ %c1, %calc_c1 ], [ %c2, %calc_c2 ]
  %cb = call i32 @llvm.bswap.i32(i32 %crc)
  store i32 %cb, ptr %crc_be, align 4
  %e3 = call i32 @lml_buf_push_bytes(ptr %bb, ptr %crc_be, i32 4)
  %ok3 = icmp ne i32 %e3, 0
  %res = zext i1 %ok3 to i32
  ret i32 %res
fail:
  ret i32 0
}

define internal i8 @png_f32_to_u8(float %v, i32 %srgb) nounwind memory(none) {
entry:
  %do_s = icmp ne i32 %srgb, 0
  br i1 %do_s, label %to_s, label %quant
to_s:
  %vs = call float @lml_linear_to_srgb(float %v)
  br label %quant
quant:
  %vq = phi float [ %vs, %to_s ], [ %v, %entry ]
  %vc = call float @lml_fclamp(float %vq, float 0.0, float 1.0)
  %f = call float @llvm.fmuladd.f32(float %vc, float 255.0, float 0.5)
  %i = fptosi float %f to i32
  %b = trunc i32 %i to i8
  ret i8 %b
}

; Vectorized PNG Filter 1 (Sub): dst[0..bpp-1] = src[0..bpp-1]; dst[i] = src[i] - src[i-bpp]
define internal void @png_filter_sub_row(ptr noalias captures(none) %dst, ptr noalias readonly captures(none) %src, i64 %row_bytes, i64 %bpp) nounwind {
entry:
  %has_more = icmp slt i64 %bpp, %row_bytes
  %head_n = select i1 %has_more, i64 %bpp, i64 %row_bytes
  %head_pos = icmp sgt i64 %head_n, 0
  br i1 %head_pos, label %head_loop, label %done

head_loop:
  %hi = phi i64 [ 0, %entry ], [ %hi1, %head_loop ]
  %hsp = getelementptr i8, ptr %src, i64 %hi
  %hdp = getelementptr i8, ptr %dst, i64 %hi
  %hb = load i8, ptr %hsp, align 1
  store i8 %hb, ptr %hdp, align 1
  %hi1 = add i64 %hi, 1
  %hmore = icmp slt i64 %hi1, %head_n
  br i1 %hmore, label %head_loop, label %chk_vec

chk_vec:
  br i1 %has_more, label %vec_chk, label %done

vec_chk:
  %rem0 = sub i64 %row_bytes, %bpp
  %ge16 = icmp sge i64 %rem0, 16
  br i1 %ge16, label %vec_loop, label %tail_chk

vec_loop:
  %vi = phi i64 [ %bpp, %vec_chk ], [ %vi16, %vec_loop ]
  %vsp = getelementptr i8, ptr %src, i64 %vi
  %vli = sub i64 %vi, %bpp
  %vlp = getelementptr i8, ptr %src, i64 %vli
  %vdp = getelementptr i8, ptr %dst, i64 %vi
  %vcur = load <16 x i8>, ptr %vsp, align 1
  %vlft = load <16 x i8>, ptr %vlp, align 1
  %vdif = sub <16 x i8> %vcur, %vlft
  store <16 x i8> %vdif, ptr %vdp, align 1
  %vi16 = add i64 %vi, 16
  %vrem = sub i64 %row_bytes, %vi16
  %vmore = icmp sge i64 %vrem, 16
  br i1 %vmore, label %vec_loop, label %tail_chk

tail_chk:
  %ti0 = phi i64 [ %bpp, %vec_chk ], [ %vi16, %vec_loop ]
  %thas = icmp slt i64 %ti0, %row_bytes
  br i1 %thas, label %tail_loop, label %done

tail_loop:
  %ti = phi i64 [ %ti0, %tail_chk ], [ %ti1, %tail_loop ]
  %tsp = getelementptr i8, ptr %src, i64 %ti
  %tli = sub i64 %ti, %bpp
  %tlp = getelementptr i8, ptr %src, i64 %tli
  %tdp = getelementptr i8, ptr %dst, i64 %ti
  %tcur = load i8, ptr %tsp, align 1
  %tlft = load i8, ptr %tlp, align 1
  %tdif = sub i8 %tcur, %tlft
  store i8 %tdif, ptr %tdp, align 1
  %ti1 = add i64 %ti, 1
  %tmore = icmp slt i64 %ti1, %row_bytes
  br i1 %tmore, label %tail_loop, label %done

done:
  ret void
}

define dso_local i32 @lml_png_encode(ptr %img, ptr %out_buf, ptr %out_len) nounwind {
entry:
  %ihdr = alloca [13 x i8], align 1
  %srgb_d = alloca [1 x i8], align 1
  %bb = alloca %struct.LmlByteBuf, align 8
  %zlen = alloca i64, align 8

  %n0 = icmp eq ptr %img, null
  %n1 = icmp eq ptr %out_buf, null
  %n2 = icmp eq ptr %out_len, null
  %na = or i1 %n0, %n1
  %nb = or i1 %na, %n2
  br i1 %nb, label %fail, label %chk_meta

chk_meta:
  %p0 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %p3 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 3
  %p4 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 4
  %p6 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 6
  %w = load i32, ptr %p0, align 4
  %h = load i32, ptr %p1, align 4
  %ch0 = load i32, ptr %p2, align 4
  %fmt = load i32, ptr %p3, align 4
  %enc = load i32, ptr %p4, align 4
  %pix = load ptr, ptr %p6, align 8
  %bad_w = icmp sle i32 %w, 0
  %bad_h = icmp sle i32 %h, 0
  %bad_c = icmp sle i32 %ch0, 0
  %bad_p = icmp eq ptr %pix, null
  %bm0 = or i1 %bad_w, %bad_h
  %bm1 = or i1 %bad_c, %bad_p
  %bad_m = or i1 %bm0, %bm1
  br i1 %bad_m, label %fail, label %calc_sz

calc_sz:
  %is1 = icmp eq i32 %ch0, 1
  %is4 = icmp sge i32 %ch0, 4
  %out_ch0 = select i1 %is4, i32 4, i32 3
  %out_ch = select i1 %is1, i32 1, i32 %out_ch0
  %ctype0 = select i1 %is4, i8 6, i8 2
  %ctype = select i1 %is1, i8 0, i8 %ctype0

  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %ch64 = zext i32 %out_ch to i64
  %rb_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %w64, i64 %ch64)
  %row_bytes = extractvalue { i64, i1 } %rb_ov, 0
  %ov_rb = extractvalue { i64, i1 } %rb_ov, 1
  %st_ov = call { i64, i1 } @llvm.uadd.with.overflow.i64(i64 %row_bytes, i64 1)
  %stride = extractvalue { i64, i1 } %st_ov, 0
  %ov_st = extractvalue { i64, i1 } %st_ov, 1
  %rs_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %h64, i64 %stride)
  %raw_sz = extractvalue { i64, i1 } %rs_ov, 0
  %ov_rs = extractvalue { i64, i1 } %rs_ov, 1
  %pad0 = lshr i64 %raw_sz, 8
  %zc0_ov = call { i64, i1 } @llvm.uadd.with.overflow.i64(i64 %raw_sz, i64 %pad0)
  %zcap0 = extractvalue { i64, i1 } %zc0_ov, 0
  %ov_zc0 = extractvalue { i64, i1 } %zc0_ov, 1
  %zc_ov = call { i64, i1 } @llvm.uadd.with.overflow.i64(i64 %zcap0, i64 128)
  %zcap = extractvalue { i64, i1 } %zc_ov, 0
  %ov_zc = extractvalue { i64, i1 } %zc_ov, 1
  %oa0 = or i1 %ov_rb, %ov_st
  %oa1 = or i1 %ov_rs, %ov_zc0
  %oa2 = or i1 %oa0, %oa1
  %any_ov = or i1 %oa2, %ov_zc
  br i1 %any_ov, label %fail, label %alloc_raw

alloc_raw:
  %raw = call ptr @lml_alloc(i64 %raw_sz)
  %raw_null = icmp eq ptr %raw, null
  br i1 %raw_null, label %fail, label %chk_fast_u8

chk_fast_u8:
  ; Fast path: already U8 sRGB with matching channel count (Gray=1, RGB=3, RGBA=4)
  %f_u8 = icmp eq i32 %fmt, 0
  %f_srgb = icmp eq i32 %enc, 1
  %f_ch = icmp eq i32 %ch0, %out_ch
  %f01 = and i1 %f_u8, %f_srgb
  %is_fast_u8 = and i1 %f01, %f_ch
  br i1 %is_fast_u8, label %fast_yloop, label %alloc_row

fast_yloop:
  %fy = phi i64 [ 0, %chk_fast_u8 ], [ %fy1, %fast_yloop ]
  %f_soff = phi i64 [ 0, %chk_fast_u8 ], [ %f_soff_n, %fast_yloop ]
  %f_doff = phi i64 [ 0, %chk_fast_u8 ], [ %f_doff_n, %fast_yloop ]
  %f_fp = getelementptr i8, ptr %raw, i64 %f_doff
  store i8 1, ptr %f_fp, align 1
  %f_dp0 = add i64 %f_doff, 1
  %f_dp = getelementptr i8, ptr %raw, i64 %f_dp0
  %f_sp = getelementptr i8, ptr %pix, i64 %f_soff
  call void @png_filter_sub_row(ptr %f_dp, ptr %f_sp, i64 %row_bytes, i64 %ch64)
  %fy1 = add i64 %fy, 1
  %f_soff_n = add i64 %f_soff, %row_bytes
  %f_doff_n = add i64 %f_doff, %stride
  %f_ymore = icmp slt i64 %fy1, %h64
  br i1 %f_ymore, label %fast_yloop, label %compress_direct

alloc_row:
  %row_tmp = call ptr @lml_alloc(i64 %row_bytes)
  %rt_null = icmp eq ptr %row_tmp, null
  br i1 %rt_null, label %fail_raw, label %yloop

yloop:
  %y = phi i32 [ 0, %alloc_row ], [ %y1, %ynext ]
  %ydone = icmp sge i32 %y, %h
  br i1 %ydone, label %free_row_tmp, label %xloop
xloop:
  %x = phi i32 [ 0, %yloop ], [ %x1, %xnext ]
  %xdone = icmp sge i32 %x, %w
  br i1 %xdone, label %filter_row, label %cloop
cloop:
  %c = phi i32 [ 0, %xloop ], [ %c1, %cloop ]
  %fv = call float @lml_img_get_channel(ptr %img, i32 %x, i32 %y, i32 %c, i32 1)
  %is_alpha = icmp eq i32 %c, 3
  %use_srgb = select i1 %is_alpha, i32 0, i32 1
  %b8 = call i8 @png_f32_to_u8(float %fv, i32 %use_srgb)
  %x64 = zext i32 %x to i64
  %c64 = zext i32 %c to i64
  %xc = mul i64 %x64, %ch64
  %off = add i64 %xc, %c64
  %tp = getelementptr i8, ptr %row_tmp, i64 %off
  store i8 %b8, ptr %tp, align 1
  %c1 = add i32 %c, 1
  %cmore = icmp slt i32 %c1, %out_ch
  br i1 %cmore, label %cloop, label %xnext
xnext:
  %x1 = add i32 %x, 1
  br label %xloop

filter_row:
  %y64 = zext i32 %y to i64
  %roff = mul i64 %y64, %stride
  %fp = getelementptr i8, ptr %raw, i64 %roff
  store i8 1, ptr %fp, align 1
  %d_off = add i64 %roff, 1
  %dp_row = getelementptr i8, ptr %raw, i64 %d_off
  call void @png_filter_sub_row(ptr %dp_row, ptr %row_tmp, i64 %row_bytes, i64 %ch64)
  br label %ynext

ynext:
  %y1 = add i32 %y, 1
  br label %yloop

free_row_tmp:
  call void @lml_free(ptr %row_tmp)
  br label %compress_direct

compress_direct:
  %zbuf = call ptr @lml_alloc(i64 %zcap)
  %zb_null = icmp eq ptr %zbuf, null
  br i1 %zb_null, label %fail_raw, label %do_compress

do_compress:
  store i64 0, ptr %zlen, align 8
  %zok = call i32 @lml_zlib_compress(ptr %raw, i64 %raw_sz, ptr %zbuf, i64 %zcap, ptr %zlen)
  call void @lml_free(ptr %raw)
  %z_good = icmp ne i32 %zok, 0
  %zl64 = load i64, ptr %zlen, align 8
  %zl_fit = icmp ule i64 %zl64, 2147483577
  %z_ok = and i1 %z_good, %zl_fit
  br i1 %z_ok, label %emit_png, label %fail_z

emit_png:
  call void @lml_buf_init(ptr %bb)
  %zl32 = trunc i64 %zl64 to i32
  ; Pre-reserve exact PNG byte count: 8 (sig) + 25 (IHDR) + 13 (sRGB) + 12+zl32 (IDAT) + 12 (IEND) = 70 + zl32
  %tot_png = add i32 %zl32, 70
  %r_bb = call i32 @lml_buf_reserve(ptr %bb, i32 %tot_png)
  %ok_rbb = icmp ne i32 %r_bb, 0
  br i1 %ok_rbb, label %emit_sig, label %fail_bb_z

emit_sig:
  %e_sig = call i32 @lml_buf_push_bytes(ptr %bb, ptr @c_png_sig, i32 8)
  %ok_sig = icmp ne i32 %e_sig, 0
  br i1 %ok_sig, label %emit_ihdr, label %fail_bb_z

emit_ihdr:
  ; IHDR (13 bytes)
  %w_be = call i32 @llvm.bswap.i32(i32 %w)
  %h_be = call i32 @llvm.bswap.i32(i32 %h)
  %ih0 = getelementptr [13 x i8], ptr %ihdr, i64 0, i64 0
  %ih4 = getelementptr [13 x i8], ptr %ihdr, i64 0, i64 4
  %ih8 = getelementptr [13 x i8], ptr %ihdr, i64 0, i64 8
  %ih9 = getelementptr [13 x i8], ptr %ihdr, i64 0, i64 9
  %ih10 = getelementptr [13 x i8], ptr %ihdr, i64 0, i64 10
  %ih11 = getelementptr [13 x i8], ptr %ihdr, i64 0, i64 11
  %ih12 = getelementptr [13 x i8], ptr %ihdr, i64 0, i64 12
  store i32 %w_be, ptr %ih0, align 1
  store i32 %h_be, ptr %ih4, align 1
  store i8 8, ptr %ih8, align 1
  store i8 %ctype, ptr %ih9, align 1
  store i8 0, ptr %ih10, align 1
  store i8 0, ptr %ih11, align 1
  store i8 0, ptr %ih12, align 1
  %c_ih = call i32 @png_push_chunk(ptr %bb, ptr @c_ihdr, ptr %ih0, i32 13)
  %ok_ih = icmp ne i32 %c_ih, 0
  br i1 %ok_ih, label %emit_srgb, label %fail_bb_z

emit_srgb:
  ; sRGB (1 byte = 0 perceptual)
  %s0 = getelementptr [1 x i8], ptr %srgb_d, i64 0, i64 0
  store i8 0, ptr %s0, align 1
  %c_sr = call i32 @png_push_chunk(ptr %bb, ptr @c_srgb, ptr %s0, i32 1)
  %ok_sr = icmp ne i32 %c_sr, 0
  br i1 %ok_sr, label %emit_idat, label %fail_bb_z

emit_idat:
  ; IDAT
  %c_id = call i32 @png_push_chunk(ptr %bb, ptr @c_idat, ptr %zbuf, i32 %zl32)
  call void @lml_free(ptr %zbuf)
  %ok_id = icmp ne i32 %c_id, 0
  br i1 %ok_id, label %emit_iend, label %fail_bb

emit_iend:
  ; IEND
  %c_ie = call i32 @png_push_chunk(ptr %bb, ptr @c_iend, ptr null, i32 0)
  %ok_ie = icmp ne i32 %c_ie, 0
  br i1 %ok_ie, label %finalize, label %fail_bb

finalize:
  ; Transfer %bb->data ownership directly to caller (zero-copy; freed by @lml_free)
  %bdp = getelementptr %struct.LmlByteBuf, ptr %bb, i64 0, i32 0
  %blp = getelementptr %struct.LmlByteBuf, ptr %bb, i64 0, i32 1
  %bd = load ptr, ptr %bdp, align 8
  %bl32 = load i32, ptr %blp, align 4
  %bd_null = icmp eq ptr %bd, null
  br i1 %bd_null, label %fail_bb, label %done_ok

done_ok:
  %bl = zext i32 %bl32 to i64
  store ptr %bd, ptr %out_buf, align 8
  store i64 %bl, ptr %out_len, align 8
  ret i32 1

fail_bb_z:
  call void @lml_free(ptr %zbuf)
  br label %fail_bb
fail_bb:
  call void @lml_buf_free(ptr %bb)
  ret i32 0
fail_z:
  call void @lml_free(ptr %zbuf)
  ret i32 0
fail_raw:
  call void @lml_free(ptr %raw)
  ret i32 0
fail:
  ret i32 0
}

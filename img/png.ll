; lml-ext/img (png.ll) -- Portable Zero-CRT PNG decoder & encoder.
; Decoder: plain or Adam7, IHDR, sRGB, gAMA, PLTE, tRNS, single/multi-IDAT (zero-copy single-IDAT), IEND with IEEE CRC32 validation;
;          bit depths 1/2/4/8/16; color types 0 (Gray), 2 (RGB), 3 (Indexed),
;          4 (Gray+A), 6 (RGBA); specialized SIMD scanline unfiltering & single-pass in-place compaction.
; Encoder: 8-bit linear or sRGB PNG with linear alpha, SIMD Sub filter and zlib DEFLATE.

%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }

declare ptr @lml_alloc(i64)
declare void @lml_free(ptr)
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
declare i32 @lml_inflate_raw(ptr, i64, ptr, i64, ptr)
declare i32 @lml_zlib_decompress(ptr, i64, ptr, i64, ptr)
declare i32 @lml_zlib_compress(ptr, i64, ptr, i64, ptr)
declare i32 @lml_img_validate(ptr captures(address_is_null)) nounwind memory(argmem: read)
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
@c_gama = private constant [4 x i8] c"gAMA", align 1
@c_linear = private constant [4 x i8] c"\00\01\86\A0", align 1
@c_intent = private constant i8 0, align 1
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
define internal void @png_unfilter_row(ptr captures(address) %dst, ptr captures(address) %src, ptr noalias captures(address_is_null) %prev, i64 %row_bytes, i64 %bpp, i8 %ftype) nounwind memory(argmem: readwrite) {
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

; lml_inflate_raw exposes output length only. If strict zlib decoding fails,
; find the shortest complete DEFLATE prefix by bisection, reserving four
; bytes for Adler-32 and at least one unused byte. Strictly decode that
; exact slice to enforce CMF/FLG, window, consumption and checksum again.
define internal i1 @png_inflate(ptr %src, i64 %len, ptr %dst, i64 %size) nounwind {
entry:
  %written = alloca i64, align 8
  %strict = call i32 @lml_zlib_decompress(ptr %src, i64 %len, ptr %dst, i64 %size, ptr %written)
  %ok = icmp ne i32 %strict, 0
  br i1 %ok, label %check_size, label %fallback
fallback:
  %room = icmp uge i64 %len, 9
  br i1 %room, label %probe, label %fail
probe:
  %body = getelementptr i8, ptr %src, i64 2
  %limit = sub i64 %len, 7
  %raw = call i32 @lml_inflate_raw(ptr %body, i64 %limit, ptr %dst, i64 %size, ptr %written)
  %complete = icmp ne i32 %raw, 0
  br i1 %complete, label %search, label %fail
search:
  %lo = phi i64 [ 2, %probe ], [ %next_lo, %bisect ]
  %hi = phi i64 [ %limit, %probe ], [ %next_hi, %bisect ]
  %found = icmp eq i64 %lo, %hi
  br i1 %found, label %verify, label %bisect
bisect:
  %sum = add i64 %lo, %hi
  %mid = lshr i64 %sum, 1
  %res = call i32 @lml_inflate_raw(ptr %body, i64 %mid, ptr %dst, i64 %size, ptr %written)
  %fits = icmp ne i32 %res, 0
  %after = add i64 %mid, 1
  %next_lo = select i1 %fits, i64 %lo, i64 %after
  %next_hi = select i1 %fits, i64 %mid, i64 %hi
  br label %search
verify:
  %exact = add i64 %lo, 6
  %retry = call i32 @lml_zlib_decompress(ptr %src, i64 %exact, ptr %dst, i64 %size, ptr %written)
  %valid = icmp ne i32 %retry, 0
  br i1 %valid, label %check_size, label %fail
check_size:
  %n = load i64, ptr %written, align 8
  %match = icmp eq i64 %n, %size
  ret i1 %match
fail:
  ret i1 false
}

; Adam7 (x origin, y origin, x step, y step), followed by the plain pass.
@png_grid = private constant [8 x <4 x i64>] [
  <4 x i64> <i64 0, i64 0, i64 8, i64 8>,
  <4 x i64> <i64 4, i64 0, i64 8, i64 8>,
  <4 x i64> <i64 0, i64 4, i64 4, i64 8>,
  <4 x i64> <i64 2, i64 0, i64 4, i64 4>,
  <4 x i64> <i64 0, i64 2, i64 2, i64 4>,
  <4 x i64> <i64 1, i64 0, i64 2, i64 2>,
  <4 x i64> <i64 0, i64 1, i64 1, i64 2>,
  <4 x i64> <i64 0, i64 0, i64 1, i64 1>
], align 8

; Return grid, pass width, pass height and packed row bytes. For each axis
; origin < step, so (extent + step - 1 - origin) cannot underflow.
%PngPass = type { <4 x i64>, i64, i64, i64 }
define internal %PngPass @png_pass(i64 %index, i64 %w, i64 %h, i64 %bits) nounwind memory(read) {
entry:
  %p = getelementptr [8 x <4 x i64>], ptr @png_grid, i64 0, i64 %index
  %grid = load <4 x i64>, ptr %p, align 8
  %x0 = extractelement <4 x i64> %grid, i64 0
  %y0 = extractelement <4 x i64> %grid, i64 1
  %dx = extractelement <4 x i64> %grid, i64 2
  %dy = extractelement <4 x i64> %grid, i64 3
  %wx = add i64 %w, %dx
  %hy = add i64 %h, %dy
  %wx0 = sub i64 %wx, %x0
  %hy0 = sub i64 %hy, %y0
  %nx = sub i64 %wx0, 1
  %ny = sub i64 %hy0, 1
  %pw = udiv i64 %nx, %dx
  %ph = udiv i64 %ny, %dy
  %row_bits = mul i64 %pw, %bits
  %rounded = add i64 %row_bits, 7
  %bytes = lshr i64 %rounded, 3
  %g = insertvalue %PngPass poison, <4 x i64> %grid, 0
  %a = insertvalue %PngPass %g, i64 %pw, 1
  %b = insertvalue %PngPass %a, i64 %ph, 2
  %pass = insertvalue %PngPass %b, i64 %bytes, 3
  ret %PngPass %pass
}

; PNG 16-bit samples become linear Half. Alpha always skips the transfer.
define internal i16 @png_sample_half(i32 %sample, i1 %linear) nounwind memory(none) {
entry:
  %f = uitofp i32 %sample to float
  %v = fmul float %f, f0x37800080 ; 1.0f / 65535.0f
  br i1 %linear, label %pack, label %convert
convert:
  %converted = call float @lml_srgb_to_linear(float %v)
  br label %pack
pack:
  %value = phi float [ %v, %entry ], [ %converted, %convert ]
  %half = call i16 @lml_f32_to_half(float %value)
  ret i16 %half
}

; API: Decode PNG bytes into a fresh LmlImage, optionally forcing linear decoding (`force_linear != 0`). On success (1) release pixels with `lml_img_free`; input bytes remain caller-owned.
define dso_local i32 @lml_png_decode_with_flags(ptr %buf, i64 %len, ptr %out_img, i32 %force_linear) nounwind {
entry:
  %interlace = alloca i8, align 1
  %gamma = alloca i32, align 4
  %srgb = alloca i1, align 1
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
  store i32 0, ptr %gamma, align 4
  store i1 false, ptr %srgb, align 1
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
  %ilen = phi i64 [ 0, %parse_chunks ], [ %ilen_n, %chunk_next ]
  %first_ip = phi ptr [ null, %parse_chunks ], [ %first_ip_n, %chunk_next ]
  %first_il = phi i64 [ 0, %parse_chunks ], [ %first_il_n, %chunk_next ]

  %rem_h = sub i64 %len, %pos
  %has_hdr = icmp sge i64 %rem_h, 12
  br i1 %has_hdr, label %rd_chunk, label %fail

rd_chunk:
  %clp = getelementptr i8, ptr %buf, i64 %pos
  %cl_be = load i32, ptr %clp, align 1
  %cl32 = call i32 @llvm.bswap.i32(i32 %cl_be)
  ; PNG chunk length must fit in signed 31-bit integer (<= 0x7FFFFFFF)
  %cl_nonneg = icmp sge i32 %cl32, 0
  br i1 %cl_nonneg, label %rd_chunk_len_ok, label %fail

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
  ; Fold case and test each byte independently against 'A'..'Z'.
  %letters = bitcast i32 %ctype_le to <4 x i8>
  %upper = and <4 x i8> %letters, splat (i8 -33)
  %indices = sub <4 x i8> %upper, splat (i8 65)
  %ascii = icmp ult <4 x i8> %indices, splat (i8 26)
  %flags = bitcast <4 x i1> %ascii to i4
  %name_ok = icmp eq i4 %flags, -1
  %chunk_ok = and i1 %fit_c, %name_ok
  br i1 %chunk_ok, label %chk_crc, label %fail

chk_crc:
  ; Verify PNG chunk IEEE CRC32 over 4-byte chunk type + cl64 data bytes
  %crc_len = add i64 %cl64, 4
  %calc_crc = call i32 @lml_crc32(ptr %tp, i64 %crc_len, i32 0)
  %crc_p = getelementptr i8, ptr %buf, i64 %next_pos0
  %exp_be = load i32, ptr %crc_p, align 1
  %exp_crc = call i32 @llvm.bswap.i32(i32 %exp_be)
  %crc_ok = icmp eq i32 %calc_crc, %exp_crc
  br i1 %crc_ok, label %dispatch_c, label %fail

dispatch_c:
  %cdata = getelementptr i8, ptr %buf, i64 %data_off
  ; 'IHDR' = 0x49484452 = 1229472850; IHDR must be first and unique
  %is_ihdr = icmp eq i32 %ctype, 1229472850
  br i1 %is_ihdr, label %c_ihdr, label %chk_after_ihdr

c_ihdr:
  %first_ih = xor i1 %seen_ihdr, true
  %len_ih = icmp eq i64 %cl64, 13
  %ok_ih = and i1 %first_ih, %len_ih
  br i1 %ok_ih, label %rd_ihdr, label %fail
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
  %i_z = icmp ule i8 %int8, 1
  %cf_z = and i1 %c_z, %f_z
  %cfi_z = and i1 %cf_z, %i_z
  br i1 %cfi_z, label %rd_ihdr_ok, label %fail
rd_ihdr_ok:
  store i8 %int8, ptr %interlace, align 1
  %bd_v = zext i8 %bd8 to i32
  %ct_v = zext i8 %ct8 to i32
  br label %chunk_next

chk_after_ihdr:
  ; Reject any chunk appearing before IHDR
  br i1 %seen_ihdr, label %chk_plte, label %fail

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
  br i1 %plte_ok, label %c_plte_ok, label %fail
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
  br i1 %trns_ord_ok, label %chunk_next, label %fail

chk_idat:
  ; 'IDAT' = 0x49444154 = 1229209940; must be contiguous and follow PLTE for ct=3
  %is_idat = icmp eq i32 %ctype, 1229209940
  br i1 %is_idat, label %c_idat, label %chk_iend
c_idat:
  %idat_contig = icmp ne i32 %idat_st, 2
  %not_ct3_i = icmp ne i32 %ct_cur, 3
  %idat_plte_ok = or i1 %not_ct3_i, %seen_plte
  %idat_ord_ok = and i1 %idat_contig, %idat_plte_ok
  br i1 %idat_ord_ok, label %c_idat_chk, label %fail
c_idat_chk:
  ; Count before allocating. Keep the first nonempty slice for zero-copy decode.
  %sum = call { i64, i1 } @llvm.uadd.with.overflow.i64(i64 %ilen, i64 %cl64)
  %total = extractvalue { i64, i1 } %sum, 0
  %overflow = extractvalue { i64, i1 } %sum, 1
  %over_cap = icmp ugt i64 %total, 269484160
  %bad_total = or i1 %overflow, %over_cap
  %first = icmp eq i64 %ilen, 0
  %first_ptr = select i1 %first, ptr %cdata, ptr %first_ip
  %first_size = select i1 %first, i64 %cl64, i64 %first_il
  br i1 %bad_total, label %fail, label %chunk_next

chk_iend:
  ; 'IEND' = 0x49454E44 = 1229278788
  %is_iend = icmp eq i32 %ctype, 1229278788
  br i1 %is_iend, label %c_iend, label %chk_unknown
c_iend:
  %iend_ok = icmp eq i64 %cl64, 0
  br i1 %iend_ok, label %chunks_done, label %fail

chk_unknown:
  %before_data = icmp eq i32 %idat_st, 0
  %before_palette = xor i1 %seen_plte, true
  %color_pos = and i1 %before_data, %before_palette
  switch i32 %ctype, label %check_ancillary [
    i32 1732332865, label %check_gamma
    i32 1934772034, label %check_srgb
  ]

check_gamma:
  %gamma_old = load i32, ptr %gamma, align 4
  %gamma_new = icmp eq i32 %gamma_old, 0
  %gamma_size = icmp eq i32 %cl32, 4
  %gamma_ok = and i1 %gamma_new, %gamma_size
  %gamma_hdr = and i1 %color_pos, %gamma_ok
  br i1 %gamma_hdr, label %read_gamma, label %fail
read_gamma:
  %gamma_be = load i32, ptr %cdata, align 1
  %gamma_val = call i32 @llvm.bswap.i32(i32 %gamma_be)
  %gamma_valid = icmp sgt i32 %gamma_val, 0
  store i32 %gamma_val, ptr %gamma, align 4
  br i1 %gamma_valid, label %ancillary_done, label %fail

check_srgb:
  %srgb_seen = load i1, ptr %srgb, align 1
  %srgb_new = xor i1 %srgb_seen, true
  %srgb_size = icmp eq i32 %cl32, 1
  %srgb_ok = and i1 %srgb_new, %srgb_size
  %srgb_hdr = and i1 %color_pos, %srgb_ok
  br i1 %srgb_hdr, label %read_srgb, label %fail
read_srgb:
  %intent = load i8, ptr %cdata, align 1
  %intent_valid = icmp ule i8 %intent, 3
  store i1 true, ptr %srgb, align 1
  br i1 %intent_valid, label %ancillary_done, label %fail

check_ancillary:
  %type0 = load i8, ptr %tp, align 1
  %anc_bit = and i8 %type0, 32
  %is_anc = icmp ne i8 %anc_bit, 0
  br i1 %is_anc, label %ancillary_done, label %fail

ancillary_done:
  %in_idat_u = icmp eq i32 %idat_st, 1
  %idat_st_unk = select i1 %in_idat_u, i32 2, i32 %idat_st
  br label %chunk_next

chunk_next:
  %w_n = phi i32 [ %w_v, %rd_ihdr_ok ], [ %w_cur, %c_plte_ok ], [ %w_cur, %c_trns ], [ %w_cur, %c_idat_chk ], [ %w_cur, %ancillary_done ]
  %h_n = phi i32 [ %h_v, %rd_ihdr_ok ], [ %h_cur, %c_plte_ok ], [ %h_cur, %c_trns ], [ %h_cur, %c_idat_chk ], [ %h_cur, %ancillary_done ]
  %bd_n = phi i32 [ %bd_v, %rd_ihdr_ok ], [ %bd_cur, %c_plte_ok ], [ %bd_cur, %c_trns ], [ %bd_cur, %c_idat_chk ], [ %bd_cur, %ancillary_done ]
  %ct_n = phi i32 [ %ct_v, %rd_ihdr_ok ], [ %ct_cur, %c_plte_ok ], [ %ct_cur, %c_trns ], [ %ct_cur, %c_idat_chk ], [ %ct_cur, %ancillary_done ]
  %plte_n = phi ptr [ %plte_p, %rd_ihdr_ok ], [ %cdata, %c_plte_ok ], [ %plte_p, %c_trns ], [ %plte_p, %c_idat_chk ], [ %plte_p, %ancillary_done ]
  %plte_cnt_n = phi i32 [ %plte_n_cur, %rd_ihdr_ok ], [ %pcnt, %c_plte_ok ], [ %plte_n_cur, %c_trns ], [ %plte_n_cur, %c_idat_chk ], [ %plte_n_cur, %ancillary_done ]
  %trns_n = phi ptr [ %trns_p, %rd_ihdr_ok ], [ %trns_p, %c_plte_ok ], [ %cdata, %c_trns ], [ %trns_p, %c_idat_chk ], [ %trns_p, %ancillary_done ]
  %trns_len_n = phi i32 [ %trns_l_cur, %rd_ihdr_ok ], [ %trns_l_cur, %c_plte_ok ], [ %cl32, %c_trns ], [ %trns_l_cur, %c_idat_chk ], [ %trns_l_cur, %ancillary_done ]
  %seen_ihdr_n = phi i1 [ true, %rd_ihdr_ok ], [ %seen_ihdr, %c_plte_ok ], [ %seen_ihdr, %c_trns ], [ %seen_ihdr, %c_idat_chk ], [ %seen_ihdr, %ancillary_done ]
  %seen_plte_n = phi i1 [ %seen_plte, %rd_ihdr_ok ], [ true, %c_plte_ok ], [ %seen_plte, %c_trns ], [ %seen_plte, %c_idat_chk ], [ %seen_plte, %ancillary_done ]
  %seen_trns_n = phi i1 [ %seen_trns, %rd_ihdr_ok ], [ %seen_trns, %c_plte_ok ], [ true, %c_trns ], [ %seen_trns, %c_idat_chk ], [ %seen_trns, %ancillary_done ]
  %idat_st_n = phi i32 [ %idat_st, %rd_ihdr_ok ], [ %idat_st, %c_plte_ok ], [ %idat_st, %c_trns ], [ 1, %c_idat_chk ], [ %idat_st_unk, %ancillary_done ]
  %ilen_n = phi i64 [ %ilen, %rd_ihdr_ok ], [ %ilen, %c_plte_ok ], [ %ilen, %c_trns ], [ %total, %c_idat_chk ], [ %ilen, %ancillary_done ]
  %first_ip_n = phi ptr [ %first_ip, %rd_ihdr_ok ], [ %first_ip, %c_plte_ok ], [ %first_ip, %c_trns ], [ %first_ptr, %c_idat_chk ], [ %first_ip, %ancillary_done ]
  %first_il_n = phi i64 [ %first_il, %rd_ihdr_ok ], [ %first_il, %c_plte_ok ], [ %first_il, %c_trns ], [ %first_size, %c_idat_chk ], [ %first_il, %ancillary_done ]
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
  %safe_bd = select i1 %bd_ok, i32 %bd_cur, i32 0
  %levels = shl i32 1, %safe_bd
  %mask = sub i32 %levels, 1
  %palette_fits = icmp ule i32 %plte_n_cur, %levels
  %pal_valid1 = and i1 %pal_valid0, %not_bd16
  %pal_valid = and i1 %pal_valid1, %palette_fits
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
  br i1 %hdr_ok, label %inflate_data, label %fail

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
  %bpp0 = add i64 %bits_px, 7
  %bpp = lshr i64 %bpp0, 3

  ; Determine the expanded layout before allocating any large buffers.
  %has_alpha_ct = or i1 %is_ct4, %is_ct6
  %ch_non_gray = select i1 %has_alpha_ct, i32 4, i32 3
  %out_ch0 = select i1 %is_ct0, i32 1, i32 %ch_non_gray
  %out_ch = select i1 %use_trns, i32 4, i32 %out_ch0
  %out_fmt = select i1 %is_bd16, i32 1, i32 0
  %has_srgb = load i1, ptr %srgb, align 1
  %gam = load i32, ptr %gamma, align 4
  %unit_gamma = icmp eq i32 %gam, 100000
  %linear_tag = select i1 %has_srgb, i1 false, i1 %unit_gamma
  %force_lin = icmp ne i32 %force_linear, 0
  %linear = or i1 %linear_tag, %force_lin
  %linear_out = or i1 %is_bd16, %linear
  %out_enc = select i1 %linear_out, i32 0, i32 1
  %och64 = zext i32 %out_ch to i64
  %out_sample_bytes = select i1 %is_bd16, i64 2, i64 1
  %out_bpp = mul i64 %och64, %out_sample_bytes
  ; Two positive signed i32 dimensions fit in an i64 product.
  %pixels = mul i64 %w64, %h64
  %capacity = udiv i64 268435456, %out_bpp
  %fits_output = icmp ule i64 %pixels, %capacity
  %have_data = icmp ne i64 %ilen, 0
  %can_size = and i1 %fits_output, %have_data
  %method = load i8, ptr %interlace, align 1
  %plain = icmp eq i8 %method, 0
  %first_pass = select i1 %plain, i64 7, i64 0
  %last_pass = select i1 %plain, i64 7, i64 6
  br i1 %can_size, label %size_pass, label %fail

size_pass:
  ; Each pass has <= 2^28 pixels and <= 64 bits/pixel, so all seven
  ; stride products and their sum fit i64 even before the raw cap check.
  %pi = phi i64 [ %first_pass, %inflate_data ], [ %pi1, %size_pass ]
  %acc = phi i64 [ 0, %inflate_data ], [ %raw_sz, %size_pass ]
  %pass_info = call %PngPass @png_pass(i64 %pi, i64 %w64, i64 %h64, i64 %bits_px)
  %rows = extractvalue %PngPass %pass_info, 2
  %row_bytes = extractvalue %PngPass %pass_info, 3
  %stride = add i64 %row_bytes, 1
  %empty = icmp eq i64 %row_bytes, 0
  %size = mul i64 %stride, %rows
  %pass_bytes = select i1 %empty, i64 0, i64 %size
  %raw_sz = add i64 %acc, %pass_bytes
  %pi1 = add i64 %pi, 1
  %more_passes = icmp ult i64 %pi, %last_pass
  br i1 %more_passes, label %size_pass, label %check_raw

check_raw:
  %fits_raw = icmp ule i64 %raw_sz, 268435456
  br i1 %fits_raw, label %alloc_raw, label %fail

alloc_raw:
  %raw = call ptr @lml_alloc(i64 %raw_sz)
  %raw_null = icmp eq ptr %raw, null
  br i1 %raw_null, label %fail, label %select_data

select_data:
  %single = icmp eq i64 %ilen, %first_il
  br i1 %single, label %inflate_single, label %allocate_idat

inflate_single:
  %single_ok = call i1 @png_inflate(ptr %first_ip, i64 %ilen, ptr %raw, i64 %raw_sz)
  br i1 %single_ok, label %decide_layout, label %fail_raw

allocate_idat:
  %joined = call ptr @lml_alloc(i64 %ilen)
  %no_mem = icmp eq ptr %joined, null
  br i1 %no_mem, label %fail_raw, label %copy_idat

copy_idat:
  ; The validated IDAT run is contiguous. Each payload is followed by
  ; its CRC and the next chunk's length and type (12 bytes in total).
  %slice = phi ptr [ %first_ip, %allocate_idat ], [ %next_slice, %copy_idat ]
  %copied = phi i64 [ 0, %allocate_idat ], [ %copied_n, %copy_idat ]
  %length_ptr = getelementptr i8, ptr %slice, i64 -8
  %be = load i32, ptr %length_ptr, align 1
  %length32 = call i32 @llvm.bswap.i32(i32 %be)
  %length = zext i32 %length32 to i64
  %target = getelementptr i8, ptr %joined, i64 %copied
  call void @llvm.memcpy.p0.p0.i64(ptr %target, ptr %slice, i64 %length, i1 false)
  %copied_n = add i64 %copied, %length
  %advance = add i64 %length, 12
  %next_slice = getelementptr i8, ptr %slice, i64 %advance
  %more_data = icmp ult i64 %copied_n, %ilen
  br i1 %more_data, label %copy_idat, label %inflate_joined

inflate_joined:
  %joined_ok = call i1 @png_inflate(ptr %joined, i64 %ilen, ptr %raw, i64 %raw_sz)
  call void @lml_free(ptr %joined)
  br i1 %joined_ok, label %decide_layout, label %fail_raw

decide_layout:
  ; Standard 8-bit non-indexed/non-GA/non-tRNS PNGs (ct=0/2/6, bd=8):
  ; unfilter + compact in-place in a single pass and transfer %raw directly to out_img->pixels!
  %not_ct4 = xor i1 %is_ct4, true
  %not_trns = xor i1 %use_trns, true
  %can_fast0 = and i1 %not_ct3, %not_ct4
  %can_fast1 = and i1 %can_fast0, %not_trns
  %can_direct = and i1 %is_bd8, %can_fast1
  %compact = and i1 %plain, %can_direct
  br i1 %compact, label %uf_direct_loop, label %expand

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
  store i32 %out_ch, ptr %o2, align 4
  store i32 0, ptr %o3, align 4
  store i32 %out_enc, ptr %o4, align 4
  store i32 0, ptr %o5, align 4
  store ptr %raw, ptr %o6, align 8
  store i64 %dir_bytes, ptr %o7, align 8
  ret i32 1

expand:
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
  %t0_val_raw = or i32 %t0_hs, %t0_lo
  %t0_val = and i32 %t0_val_raw, %mask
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
  %t2_rv_raw = or i32 %t2_rhs, %t2_rlo
  %t2_rv = and i32 %t2_rv_raw, %mask
  %t2_ghi = zext i8 %t2_g0 to i32
  %t2_glo = zext i8 %t2_g1 to i32
  %t2_ghs = shl i32 %t2_ghi, 8
  %t2_gv_raw = or i32 %t2_ghs, %t2_glo
  %t2_gv = and i32 %t2_gv_raw, %mask
  %t2_bhi = zext i8 %t2_b0 to i32
  %t2_blo = zext i8 %t2_b1 to i32
  %t2_bhs = shl i32 %t2_bhi, 8
  %t2_bv_raw = or i32 %t2_bhs, %t2_blo
  %t2_bv = and i32 %t2_bv_raw, %mask
  br label %copy_pixels

copy_pixels:
  %trns_r = phi i32 [ %t2_rv, %ld_trns2 ], [ -1, %chk_trns2 ]
  %trns_g = phi i32 [ %t2_gv, %ld_trns2 ], [ -1, %chk_trns2 ]
  %trns_b = phi i32 [ %t2_bv, %ld_trns2 ], [ -1, %chk_trns2 ]
  %pixp = getelementptr %struct.LmlImage, ptr %out_img, i64 0, i32 6
  %dst = load ptr, ptr %pixp, align 8
  br label %decode_pass

decode_pass:
  %pass = phi i64 [ %first_pass, %copy_pixels ], [ %pass_n, %pass_done ]
  %offset = phi i64 [ 0, %copy_pixels ], [ %row_offset, %pass_done ]
  %info = call %PngPass @png_pass(i64 %pass, i64 %w64, i64 %h64, i64 %bits_px)
  %grid = extractvalue %PngPass %info, 0
  %pw = extractvalue %PngPass %info, 1
  %ph = extractvalue %PngPass %info, 2
  %packed = extractvalue %PngPass %info, 3
  %x0 = extractelement <4 x i64> %grid, i64 0
  %y0 = extractelement <4 x i64> %grid, i64 1
  %dx = extractelement <4 x i64> %grid, i64 2
  %dy_step = extractelement <4 x i64> %grid, i64 3
  %no_cols = icmp eq i64 %pw, 0
  br label %py_loop

py_loop:
  %y = phi i64 [ 0, %decode_pass ], [ %y1, %py_next ]
  %row_offset = phi i64 [ %offset, %decode_pass ], [ %row_next, %py_next ]
  %prev = phi ptr [ null, %decode_pass ], [ %srow, %py_next ]
  %last_row = icmp eq i64 %y, %ph
  %ydone = or i1 %no_cols, %last_row
  br i1 %ydone, label %pass_done, label %filter

pass_done:
  %pass_n = add i64 %pass, 1
  %finished = icmp eq i64 %pass, %last_pass
  br i1 %finished, label %done_ok, label %decode_pass

filter:
  %fp = getelementptr i8, ptr %raw, i64 %row_offset
  %ftype = load i8, ptr %fp, align 1
  %ft_ok = icmp ule i8 %ftype, 4
  br i1 %ft_ok, label %px_init, label %fail_img_raw

px_init:
  %srow = getelementptr i8, ptr %fp, i64 1
  call void @png_unfilter_row(ptr %srow, ptr %srow, ptr %prev, i64 %packed, i64 %bpp, i8 %ftype)
  %row_data = add i64 %row_offset, 1
  %row_next = add i64 %row_data, %packed
  %y_step = mul i64 %y, %dy_step
  %out_y = add i64 %y0, %y_step
  %drow_px = mul i64 %out_y, %w64
  %drow_off = mul i64 %drow_px, %och64
  %drow8 = getelementptr i8, ptr %dst, i64 %drow_off
  %drow16 = getelementptr i16, ptr %dst, i64 %drow_off
  br label %px_loop

px_loop:
  %x = phi i64 [ 0, %px_init ], [ %x1, %px_next ]
  %xdone = icmp sge i64 %x, %pw
  br i1 %xdone, label %py_next, label %px_body

px_body:
  %x_step = mul i64 %x, %dx
  %out_x = add i64 %x0, %x_step
  %doff = mul i64 %out_x, %och64
  %dp = getelementptr i8, ptr %drow8, i64 %doff
  br i1 %can_direct, label %scatter_u8, label %convert

scatter_u8:
  ; Adam7 Gray, RGB or RGBA without tRNS already matches the output.
  %soff8 = mul i64 %x, %och64
  %pixel8 = getelementptr i8, ptr %srow, i64 %soff8
  call void @llvm.memcpy.p0.p0.i64(ptr %dp, ptr %pixel8, i64 %och64, i1 false)
  br label %px_next

convert:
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
  %ga16_yh16 = call i16 @png_sample_half(i32 %ga16_yu, i1 %linear)
  %ga16_ah16 = call i16 @png_sample_half(i32 %ga16_au, i1 true)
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
  %g16_h = call i16 @png_sample_half(i32 %g16_u, i1 %linear)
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
  %r16_rhv = call i16 @png_sample_half(i32 %r16_ru, i1 %linear)
  %r16_ghv = call i16 @png_sample_half(i32 %r16_gu, i1 %linear)
  %r16_bhv = call i16 @png_sample_half(i32 %r16_bu, i1 %linear)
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
  %ci = phi i64 [ 0, %do_16_chk_ga ], [ %ci1, %c16_loop ]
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
  %is_a16 = icmp eq i64 %ci, 3
  %keep = or i1 %linear, %is_a16
  %h16 = call i16 @png_sample_half(i32 %u16v, i1 %keep)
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
  %gval = and i32 %gval0, %mask
  %gsc0 = mul i32 %gval, 255
  %gsc = udiv i32 %gsc0, %mask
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
; PNG Encoder (8-bit linear or sRGB + linear alpha + SIMD Sub Filter + zlib + CRC32)
; ============================================================================

; Write into an exactly sized PNG allocation. Return the next chunk position.
define internal ptr @png_write_chunk(ptr %dst, ptr captures(none) %type4, ptr captures(none) %data, i64 %len) nounwind {
entry:
  %length = trunc i64 %len to i32
  %be = call i32 @llvm.bswap.i32(i32 %length)
  store i32 %be, ptr %dst, align 1
  %type = getelementptr i8, ptr %dst, i64 4
  call void @llvm.memcpy.p0.p0.i64(ptr %type, ptr %type4, i64 4, i1 false)
  %payload = getelementptr i8, ptr %dst, i64 8
  call void @llvm.memcpy.p0.p0.i64(ptr %payload, ptr %data, i64 %len, i1 false)
  %crc_len = add i64 %len, 4
  %crc = call i32 @lml_crc32(ptr %type, i64 %crc_len, i32 0)
  %crc_be = call i32 @llvm.bswap.i32(i32 %crc)
  %end = getelementptr i8, ptr %payload, i64 %len
  store i32 %crc_be, ptr %end, align 1
  %next = getelementptr i8, ptr %end, i64 4
  ret ptr %next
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
define internal void @png_filter_sub_row(ptr noalias captures(none) %dst, ptr noalias captures(none) %src, i64 %row_bytes, i64 %bpp) nounwind memory(argmem: readwrite) {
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

; API: Decode PNG bytes into a fresh LmlImage. On success (1) release pixels with `lml_img_free`; input bytes remain caller-owned.
define dso_local i32 @lml_png_decode(ptr %buf, i64 %len, ptr %out_img) nounwind {
entry:
  %r = call i32 @lml_png_decode_with_flags(ptr %buf, i64 %len, ptr %out_img, i32 0)
  ret i32 %r
}

; API: Encode a borrowed image as PNG. On success (1) use the byte length and release the resulting allocation with `lml_free`.
define dso_local i32 @lml_png_encode(ptr %img, ptr %out_buf, ptr %out_len) nounwind {
entry:
  %ihdr = alloca [13 x i8], align 1
  %zlen = alloca i64, align 8

  %valid = call i32 @lml_img_validate(ptr %img)
  %n0 = icmp eq i32 %valid, 0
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
  %too_many = icmp sgt i32 %ch0, 4
  br i1 %too_many, label %fail, label %calc_sz

calc_sz:
  %is1 = icmp eq i32 %ch0, 1
  %is2 = icmp eq i32 %ch0, 2
  %is4 = icmp sge i32 %ch0, 4
  %out_ch0 = select i1 %is4, i32 4, i32 3
  %out_ch1 = select i1 %is2, i32 2, i32 %out_ch0
  %out_ch = select i1 %is1, i32 1, i32 %out_ch1
  %ctype0 = select i1 %is4, i8 6, i8 2
  %ctype1 = select i1 %is2, i8 4, i8 %ctype0
  %ctype = select i1 %is1, i8 0, i8 %ctype1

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
  %overflow = or i1 %ov_rb, %ov_st
  %any_ov = or i1 %overflow, %ov_rs
  %over_cap = icmp ugt i64 %raw_sz, 268435456
  %bad_size = or i1 %any_ov, %over_cap
  br i1 %bad_size, label %fail, label %alloc_raw

alloc_raw:
  ; Allow full zlib stored-block overhead even for incompressible 256 MiB raw streams.
  %pad = lshr i64 %raw_sz, 8
  %padded = add i64 %raw_sz, %pad
  %zcap = add i64 %padded, 128
  %raw = call ptr @lml_alloc(i64 %raw_sz)
  %raw_null = icmp eq ptr %raw, null
  br i1 %raw_null, label %fail, label %chk_fast_u8

chk_fast_u8:
  ; Preserve U8 samples and signal their transfer function in the header.
  %f_u8 = icmp eq i32 %fmt, 0
  %enc_lin = icmp eq i32 %enc, 0
  %enc_srgb = icmp eq i32 %enc, 1
  %linear_u8 = and i1 %f_u8, %enc_lin
  %not_u8 = xor i1 %f_u8, true
  %emit_srgb = or i1 %not_u8, %enc_srgb
  %has_color_chunk = or i1 %linear_u8, %emit_srgb
  %f_ch = icmp eq i32 %ch0, %out_ch
  ; Both channels of a generic two-component sRGB image are encoded.
  ; PNG interprets channel 1 as linear alpha, so use the channel converter.
  %two = icmp eq i32 %out_ch, 2
  %ga_srgb = and i1 %two, %enc_srgb
  %same_encoding = xor i1 %ga_srgb, true
  %same_layout = and i1 %f_u8, %f_ch
  %is_fast_u8 = and i1 %same_layout, %same_encoding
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
  %is_ga = icmp eq i32 %out_ch, 2
  %is_c1 = icmp eq i32 %c, 1
  %ga_a = and i1 %is_ga, %is_c1
  %is_c3 = icmp eq i32 %c, 3
  %is_alpha = or i1 %ga_a, %is_c3
  %no_srgb_enc = xor i1 %emit_srgb, true
  %keep_linear = or i1 %is_alpha, %no_srgb_enc
  %use_srgb = select i1 %keep_linear, i32 0, i32 1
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
  %zl_fit = icmp ule i64 %zl64, %zcap
  %z_ok = and i1 %z_good, %zl_fit
  br i1 %z_ok, label %emit_png, label %fail_z

emit_png:
  ; 8-byte signature + chunk envelopes + 13-byte IHDR + optional gAMA(16B) or sRGB(13B).
  %oh_color = select i1 %linear_u8, i64 73, i64 70
  %overhead = select i1 %has_color_chunk, i64 %oh_color, i64 57
  %total = add i64 %zl64, %overhead
  %png = call ptr @lml_alloc(i64 %total)
  %no_png = icmp eq ptr %png, null
  br i1 %no_png, label %fail_z, label %emit_ihdr

emit_ihdr:
  call void @llvm.memcpy.p0.p0.i64(ptr %png, ptr @c_png_sig, i64 8, i1 false)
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
  %start = getelementptr i8, ptr %png, i64 8
  %color = call ptr @png_write_chunk(ptr %start, ptr @c_ihdr, ptr %ih0, i64 13)
  br i1 %has_color_chunk, label %emit_color, label %emit_idat

emit_color:
  %tag = select i1 %linear_u8, ptr @c_gama, ptr @c_srgb
  %value = select i1 %linear_u8, ptr @c_linear, ptr @c_intent
  %size = select i1 %linear_u8, i64 4, i64 1
  %idat_c = call ptr @png_write_chunk(ptr %color, ptr %tag, ptr %value, i64 %size)
  br label %emit_idat

emit_idat:
  %idat = phi ptr [ %color, %emit_ihdr ], [ %idat_c, %emit_color ]
  %iend = call ptr @png_write_chunk(ptr %idat, ptr @c_idat, ptr %zbuf, i64 %zl64)
  call void @lml_free(ptr %zbuf)
  call ptr @png_write_chunk(ptr %iend, ptr @c_iend, ptr null, i64 0)
  store ptr %png, ptr %out_buf, align 8
  store i64 %total, ptr %out_len, align 8
  ret i32 1

fail_z:
  call void @lml_free(ptr %zbuf)
  ret i32 0
fail_raw:
  call void @lml_free(ptr %raw)
  ret i32 0
fail:
  ret i32 0
}

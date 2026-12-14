; lml/gfx (portable software canvas) -- Cross-platform color/sRGB math,
; analytical SDF primitives, and vectorized/SWAR stride-aware 32-bit software 2D canvas.

; Software pixel canvas (stride in pixels, >= width)
; 0: pixels (ptr to u32 BGRA), 1: width, 2: height, 3: stride,
; 4: clip_l, 5: clip_t, 6: clip_r, 7: clip_b
%struct.LmlCanvas = type { ptr, i32, i32, i32, i32, i32, i32, i32 }

; lml/core imports
declare float @lml_fmin(float, float)
declare float @lml_fmax(float, float)
declare float @lml_fclamp(float, float, float)
declare i32 @lml_iclamp(i32, i32, i32)
declare i32 @lml_floor_i32(float)
declare i32 @lml_ceil_i32(float)
declare i32 @lml_round_i32(float)

; LLVM intrinsics
declare float @llvm.sqrt.f32(float)
declare float @llvm.fabs.f32(float)
declare float @llvm.fmuladd.f32(float, float, float)

; NaN/Inf-safe internal math & clip-bound helpers
define internal i1 @f32_is_finite(float %v) nounwind memory(none) {
entry:
  %d = fsub float %v, %v
  %ok = fcmp oeq float %d, 0.0
  ret i1 %ok
}

define internal float @f32_clamp_safe(float %v, float %lo, float %hi) nounwind memory(none) {
entry:
  %is_nan = fcmp uno float %v, %v
  %lt = fcmp olt float %v, %lo
  %v1 = select i1 %lt, float %lo, float %v
  %gt = fcmp ogt float %v1, %hi
  %v2 = select i1 %gt, float %hi, float %v1
  %res = select i1 %is_nan, float %lo, float %v2
  ret float %res
}

define internal i32 @clamp_floor_bound(float %v, i32 %lo, i32 %hi) nounwind memory(none) {
entry:
  %is_nan = fcmp uno float %v, %v
  br i1 %is_nan, label %ret_hi, label %chk_lo
chk_lo:
  %lof = sitofp i32 %lo to float
  %le_lo = fcmp ole float %v, %lof
  %too_lo = fcmp ole float %v, -1.073741824e+09
  %lo_any = or i1 %le_lo, %too_lo
  br i1 %lo_any, label %ret_lo, label %chk_hi
chk_hi:
  %hif = sitofp i32 %hi to float
  %ge_hi = fcmp oge float %v, %hif
  %too_hi = fcmp oge float %v, 1.073741824e+09
  %hi_any = or i1 %ge_hi, %too_hi
  br i1 %hi_any, label %ret_hi, label %do_floor
do_floor:
  %fl = call i32 @lml_floor_i32(float %v)
  %cl = call i32 @lml_iclamp(i32 %fl, i32 %lo, i32 %hi)
  ret i32 %cl
ret_lo:
  ret i32 %lo
ret_hi:
  ret i32 %hi
}

define internal i32 @clamp_ceil_bound(float %v, i32 %lo, i32 %hi) nounwind memory(none) {
entry:
  %is_nan = fcmp uno float %v, %v
  br i1 %is_nan, label %ret_lo, label %chk_lo
chk_lo:
  %lof = sitofp i32 %lo to float
  %le_lo = fcmp ole float %v, %lof
  %too_lo = fcmp ole float %v, -1.073741824e+09
  %lo_any = or i1 %le_lo, %too_lo
  br i1 %lo_any, label %ret_lo, label %chk_hi
chk_hi:
  %hif = sitofp i32 %hi to float
  %ge_hi = fcmp oge float %v, %hif
  %too_hi = fcmp oge float %v, 1.073741824e+09
  %hi_any = or i1 %ge_hi, %too_hi
  br i1 %hi_any, label %ret_hi, label %do_ceil
do_ceil:
  %ce = call i32 @lml_ceil_i32(float %v)
  %cl = call i32 @lml_iclamp(i32 %ce, i32 %lo, i32 %hi)
  ret i32 %cl
ret_lo:
  ret i32 %lo
ret_hi:
  ret i32 %hi
}

; Vectorized 32-bit opaque span fill (<8 x i32> + <4 x i32> + scalar tail)
define internal void @fill_span_u32(ptr captures(none) %dst, i64 %count, i32 %packed) nounwind {
entry:
  %pos = icmp sgt i64 %count, 0
  br i1 %pos, label %chk8, label %done
chk8:
  %ge8 = icmp sge i64 %count, 8
  br i1 %ge8, label %prep8, label %chk4
prep8:
  %v8_0 = insertelement <8 x i32> poison, i32 %packed, i64 0
  %v8 = shufflevector <8 x i32> %v8_0, <8 x i32> poison, <8 x i32> zeroinitializer
  br label %loop8
loop8:
  %i8 = phi i64 [ 0, %prep8 ], [ %i8_n, %loop8 ]
  %p8 = getelementptr i32, ptr %dst, i64 %i8
  store <8 x i32> %v8, ptr %p8, align 4
  %i8_n = add i64 %i8, 8
  %rem8 = sub i64 %count, %i8_n
  %more8 = icmp sge i64 %rem8, 8
  br i1 %more8, label %loop8, label %chk4
chk4:
  %i4 = phi i64 [ 0, %chk8 ], [ %i8_n, %loop8 ]
  %rem4 = sub i64 %count, %i4
  %ge4 = icmp sge i64 %rem4, 4
  br i1 %ge4, label %do4, label %tail_chk
do4:
  %v4_0 = insertelement <4 x i32> poison, i32 %packed, i64 0
  %v4 = shufflevector <4 x i32> %v4_0, <4 x i32> poison, <4 x i32> zeroinitializer
  %p4 = getelementptr i32, ptr %dst, i64 %i4
  store <4 x i32> %v4, ptr %p4, align 4
  %i4_n = add i64 %i4, 4
  br label %tail_chk
tail_chk:
  %it0 = phi i64 [ %i4, %chk4 ], [ %i4_n, %do4 ]
  %has_t = icmp slt i64 %it0, %count
  br i1 %has_t, label %tail, label %done
tail:
  %it = phi i64 [ %it0, %tail_chk ], [ %it_n, %tail ]
  %pt = getelementptr i32, ptr %dst, i64 %it
  store i32 %packed, ptr %pt, align 4
  %it_n = add i64 %it, 1
  %more_t = icmp slt i64 %it_n, %count
  br i1 %more_t, label %tail, label %done
done:
  ret void
}

; SWAR integer alpha blend over a contiguous span: ((src * a + dst * (255 - a) + 128) * 257) >> 16
define internal void @blend_span_swar(ptr captures(none) %dst, i64 %count, i32 %rgb, i32 %a8) nounwind {
entry:
  %pos = icmp sgt i64 %count, 0
  br i1 %pos, label %prep, label %done
prep:
  %inv = sub i32 255, %a8
  %src_rb = and i32 %rgb, 16711935         ; 0x00FF00FF
  %src_rb_m = mul i32 %src_rb, %a8
  %src_rb_a = add i32 %src_rb_m, 8388736   ; + 0x00800080
  %src_g0 = lshr i32 %rgb, 8
  %src_g = and i32 %src_g0, 255
  %src_g_m = mul i32 %src_g, %a8
  %src_g_a = add i32 %src_g_m, 128
  br label %loop
loop:
  %i = phi i64 [ 0, %prep ], [ %i_n, %loop ]
  %p = getelementptr i32, ptr %dst, i64 %i
  %d = load i32, ptr %p, align 4
  %d_rb = and i32 %d, 16711935
  %d_rb_m = mul i32 %d_rb, %inv
  %rb_sum = add i32 %src_rb_a, %d_rb_m
  %rb_sh = lshr i32 %rb_sum, 8
  %rb_hi = and i32 %rb_sh, 16711935
  %rb_s2 = add i32 %rb_sum, %rb_hi
  %rb_o0 = lshr i32 %rb_s2, 8
  %rb_out = and i32 %rb_o0, 16711935
  %d_g0 = lshr i32 %d, 8
  %d_g = and i32 %d_g0, 255
  %d_g_m = mul i32 %d_g, %inv
  %g_sum = add i32 %src_g_a, %d_g_m
  %g_257 = mul i32 %g_sum, 257
  %g_o0 = lshr i32 %g_257, 16
  %g_out = shl i32 %g_o0, 8
  %rgb_out = or i32 %rb_out, %g_out
  %out = or i32 %rgb_out, -16777216
  store i32 %out, ptr %p, align 4
  %i_n = add i64 %i, 1
  %more = icmp slt i64 %i_n, %count
  br i1 %more, label %loop, label %done
done:
  ret void
}

; ============================================================================
; Color Math & sRGB Luminance
; ============================================================================

; Convert packed 0x00RRGGBB to Win32 COLORREF (0x00BBGGRR).
define dso_local i32 @lml_color_to_colorref(i32 %rgb) nounwind memory(none) {
entry:
  %r = lshr i32 %rgb, 16
  %r8 = and i32 %r, 255
  %g = lshr i32 %rgb, 8
  %g8 = and i32 %g, 255
  %b8 = and i32 %rgb, 255
  %bs = shl i32 %b8, 16
  %gs = shl i32 %g8, 8
  %bg = or i32 %bs, %gs
  %res = or i32 %bg, %r8
  ret i32 %res
}

define dso_local i32 @lml_color_scaled(i32 %rgb, float %factor) nounwind memory(none) {
entry:
  %r0 = lshr i32 %rgb, 16
  %r8 = and i32 %r0, 255
  %g0 = lshr i32 %rgb, 8
  %g8 = and i32 %g0, 255
  %b8 = and i32 %rgb, 255

  %rf = sitofp i32 %r8 to float
  %gf = sitofp i32 %g8 to float
  %bf = sitofp i32 %b8 to float
  %rm = fmul float %rf, %factor
  %gm = fmul float %gf, %factor
  %bm = fmul float %bf, %factor
  %rc = call float @f32_clamp_safe(float %rm, float 0.0, float 2.550000e+02)
  %gc = call float @f32_clamp_safe(float %gm, float 0.0, float 2.550000e+02)
  %bc = call float @f32_clamp_safe(float %bm, float 0.0, float 2.550000e+02)
  %ri0 = call i32 @lml_round_i32(float %rc)
  %gi0 = call i32 @lml_round_i32(float %gc)
  %bi0 = call i32 @lml_round_i32(float %bc)
  %ri = call i32 @lml_iclamp(i32 %ri0, i32 0, i32 255)
  %gi = call i32 @lml_iclamp(i32 %gi0, i32 0, i32 255)
  %bi = call i32 @lml_iclamp(i32 %bi0, i32 0, i32 255)

  %rs = shl i32 %ri, 16
  %gs = shl i32 %gi, 8
  %rg = or i32 %rs, %gs
  %res = or i32 %rg, %bi
  ret i32 %res
}

define dso_local i32 @lml_color_over(i32 %fg_rgb, float %fg_a, i32 %bg_rgb) nounwind memory(none) {
entry:
  %a = call float @f32_clamp_safe(float %fg_a, float 0.0, float 1.0)
  %inv = fsub float 1.0, %a

  %fr0 = lshr i32 %fg_rgb, 16
  %fr = and i32 %fr0, 255
  %fg0 = lshr i32 %fg_rgb, 8
  %fg = and i32 %fg0, 255
  %fb = and i32 %fg_rgb, 255

  %br0 = lshr i32 %bg_rgb, 16
  %br = and i32 %br0, 255
  %bg0 = lshr i32 %bg_rgb, 8
  %bg = and i32 %bg0, 255
  %bb = and i32 %bg_rgb, 255

  %frf = sitofp i32 %fr to float
  %fgf = sitofp i32 %fg to float
  %fbf = sitofp i32 %fb to float
  %brf = sitofp i32 %br to float
  %bgf = sitofp i32 %bg to float
  %bbf = sitofp i32 %bb to float

  %r1 = fmul float %frf, %a
  %r2 = fmul float %brf, %inv
  %r3 = fadd float %r1, %r2
  %r4 = fadd float %r3, 5.000000e-01
  %ri0 = fptosi float %r4 to i32
  %ri = call i32 @lml_iclamp(i32 %ri0, i32 0, i32 255)

  %g1 = fmul float %fgf, %a
  %g2 = fmul float %bgf, %inv
  %g3 = fadd float %g1, %g2
  %g4 = fadd float %g3, 5.000000e-01
  %gi0 = fptosi float %g4 to i32
  %gi = call i32 @lml_iclamp(i32 %gi0, i32 0, i32 255)

  %b1 = fmul float %fbf, %a
  %b2 = fmul float %bbf, %inv
  %b3 = fadd float %b1, %b2
  %b4 = fadd float %b3, 5.000000e-01
  %bi0 = fptosi float %b4 to i32
  %bi = call i32 @lml_iclamp(i32 %bi0, i32 0, i32 255)

  %rs = shl i32 %ri, 16
  %gs = shl i32 %gi, 8
  %rg = or i32 %rs, %gs
  %res = or i32 %rg, %bi
  ret i32 %res
}

; Fast SWAR integer alpha blend: ((src * a + dst * (255 - a) + 128) * 257) >> 16
define dso_local i32 @lml_blend_pixel(i32 %dst, i32 %rgb, float %col_a, float %cov) nounwind memory(none) {
entry:
  %a0 = fmul float %col_a, %cov
  %a = call float @f32_clamp_safe(float %a0, float 0.0, float 1.0)
  %z = fcmp ule float %a, 0.0
  br i1 %z, label %ret_dst, label %chk_full
ret_dst:
  ret i32 %dst
chk_full:
  %full = fcmp oge float %a, 0x3FEFF7CEE0000000 ; 0.999
  br i1 %full, label %ret_opaque, label %to_u8
ret_opaque:
  %op = or i32 %rgb, -16777216 ; 0xFF000000
  ret i32 %op
to_u8:
  %a255 = call float @llvm.fmuladd.f32(float %a, float 255.0, float 0.5)
  %a8 = fptosi float %a255 to i32
  %is0 = icmp sle i32 %a8, 0
  br i1 %is0, label %ret_dst, label %chk_255
chk_255:
  %is255 = icmp sge i32 %a8, 255
  br i1 %is255, label %ret_opaque, label %blend
blend:
  %inv = sub i32 255, %a8
  %s_rb = and i32 %rgb, 16711935
  %d_rb = and i32 %dst, 16711935
  %s_rb_m = mul i32 %s_rb, %a8
  %d_rb_m = mul i32 %d_rb, %inv
  %rb_sum0 = add i32 %s_rb_m, %d_rb_m
  %rb_sum = add i32 %rb_sum0, 8388736      ; + 0x00800080
  %rb_sh = lshr i32 %rb_sum, 8
  %rb_hi = and i32 %rb_sh, 16711935
  %rb_s2 = add i32 %rb_sum, %rb_hi
  %rb_o0 = lshr i32 %rb_s2, 8
  %rb_out = and i32 %rb_o0, 16711935

  %s_g0 = lshr i32 %rgb, 8
  %s_g = and i32 %s_g0, 255
  %d_g0 = lshr i32 %dst, 8
  %d_g = and i32 %d_g0, 255
  %s_g_m = mul i32 %s_g, %a8
  %d_g_m = mul i32 %d_g, %inv
  %g_sum0 = add i32 %s_g_m, %d_g_m
  %g_sum = add i32 %g_sum0, 128
  %g_257 = mul i32 %g_sum, 257
  %g_o0 = lshr i32 %g_257, 16
  %g_out = shl i32 %g_o0, 8

  %rgb_out = or i32 %rb_out, %g_out
  %out = or i32 %rgb_out, -16777216
  ret i32 %out
}

; CRT-free sRGB channel linearization using sqrtss (no powf)
define dso_local float @lml_srgb_linear(i32 %c) nounwind memory(none) {
entry:
  %cc = call i32 @lml_iclamp(i32 %c, i32 0, i32 255)
  %cf = sitofp i32 %cc to float
  %s = fdiv float %cf, 2.550000e+02
  %low = fcmp ole float %s, 0x3FA41C8220000000 ; 0.03928
  br i1 %low, label %lin, label %pow_approx
lin:
  %r1 = fdiv float %s, 0x4029D70A40000000 ; 12.92
  ret float %r1
pow_approx:
  %s1 = fadd float %s, 0x3FAC28F5C0000000 ; 0.055
  %x = fdiv float %s1, 0x3FF0E147A0000000 ; 1.055
  %x2 = fmul float %x, %x
  %xh = call float @llvm.sqrt.f32(float %x)
  %xq = call float @llvm.sqrt.f32(float %xh)
  %t1 = fmul float %xq, 0x3FD99999A0000000 ; 0.4
  %t2 = fmul float %xh, 0x3FE3333340000000 ; 0.6
  %t = fadd float %t1, %t2
  %r2 = fmul float %x2, %t
  ret float %r2
}

define dso_local float @lml_relative_luminance(i32 %rgb) nounwind memory(none) {
entry:
  %r0 = lshr i32 %rgb, 16
  %r = and i32 %r0, 255
  %g0 = lshr i32 %rgb, 8
  %g = and i32 %g0, 255
  %b = and i32 %rgb, 255
  %rl = call float @lml_srgb_linear(i32 %r)
  %gl = call float @lml_srgb_linear(i32 %g)
  %bl = call float @lml_srgb_linear(i32 %b)
  %wr = fmul float %rl, 0x3FCB367A00000000 ; 0.2126
  %wg = fmul float %gl, 0x3FE6E2EB20000000 ; 0.7152
  %wb = fmul float %bl, 0x3FB27BB300000000 ; 0.0722
  %rg = fadd float %wr, %wg
  %res = fadd float %rg, %wb
  ret float %res
}

; ============================================================================
; SDF Primitives & Software Canvas
; ============================================================================

define dso_local float @lml_rounded_box_sdf(float %dx, float %dy, float %radius) nounwind memory(none) {
entry:
  %px = fcmp ogt float %dx, 0.0
  %py = fcmp ogt float %dy, 0.0
  %corner = and i1 %px, %py
  br i1 %corner, label %do_corner, label %do_edge
do_corner:
  %dx2 = fmul float %dx, %dx
  %dy2 = fmul float %dy, %dy
  %sum = fadd float %dx2, %dy2
  %len = call float @llvm.sqrt.f32(float %sum)
  %r1 = fsub float %len, %radius
  ret float %r1
do_edge:
  %m = call float @lml_fmax(float %dx, float %dy)
  %r2 = fsub float %m, %radius
  ret float %r2
}

define dso_local void @lml_canvas_init(ptr captures(none) %c, ptr %pixels, i32 %w, i32 %h, i32 %stride) nounwind {
entry:
  %p0 = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 0
  %p1 = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 1
  %p2 = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 2
  %p3 = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 3
  %p4 = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 4
  %p5 = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 5
  %p6 = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 6
  %p7 = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 7
  store ptr %pixels, ptr %p0, align 8
  store i32 %w, ptr %p1, align 4
  store i32 %h, ptr %p2, align 4
  store i32 %stride, ptr %p3, align 4
  store i32 0, ptr %p4, align 4
  store i32 0, ptr %p5, align 4
  store i32 %w, ptr %p6, align 4
  store i32 %h, ptr %p7, align 4
  ret void
}

define dso_local void @lml_canvas_set_clip(ptr captures(none) %c, i32 %l, i32 %t, i32 %r, i32 %b) nounwind {
entry:
  %wp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 1
  %hp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 2
  %w = load i32, ptr %wp, align 4
  %h = load i32, ptr %hp, align 4
  %cl = call i32 @lml_iclamp(i32 %l, i32 0, i32 %w)
  %ct = call i32 @lml_iclamp(i32 %t, i32 0, i32 %h)
  %cr = call i32 @lml_iclamp(i32 %r, i32 0, i32 %w)
  %cb = call i32 @lml_iclamp(i32 %b, i32 0, i32 %h)
  %p4 = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 4
  %p5 = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 5
  %p6 = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 6
  %p7 = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 7
  store i32 %cl, ptr %p4, align 4
  store i32 %ct, ptr %p5, align 4
  store i32 %cr, ptr %p6, align 4
  store i32 %cb, ptr %p7, align 4
  ret void
}

define dso_local void @lml_canvas_reset_clip(ptr captures(none) %c) nounwind {
entry:
  %wp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 1
  %hp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 2
  %w = load i32, ptr %wp, align 4
  %h = load i32, ptr %hp, align 4
  call void @lml_canvas_set_clip(ptr %c, i32 0, i32 0, i32 %w, i32 %h)
  ret void
}

define dso_local void @lml_canvas_clear(ptr %c, i32 %rgb) nounwind {
entry:
  %c_ok = icmp ne ptr %c, null
  br i1 %c_ok, label %load_cv, label %done
load_cv:
  %pp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 0
  %wp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 1
  %hp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 2
  %sp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 3
  %pix = load ptr, ptr %pp, align 8
  %w = load i32, ptr %wp, align 4
  %h = load i32, ptr %hp, align 4
  %stride = load i32, ptr %sp, align 4
  %ok0 = icmp ne ptr %pix, null
  %ok1 = icmp sgt i32 %w, 0
  %ok2 = icmp sgt i32 %h, 0
  %ok01 = and i1 %ok0, %ok1
  %ok = and i1 %ok01, %ok2
  br i1 %ok, label %prep, label %done
prep:
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %st64 = zext i32 %stride to i64
  %packed = or i32 %rgb, -16777216
  %contiguous = icmp eq i32 %stride, %w
  br i1 %contiguous, label %clear_flat, label %yloop
clear_flat:
  %tot = mul i64 %w64, %h64
  call void @fill_span_u32(ptr %pix, i64 %tot, i32 %packed)
  ret void
yloop:
  %y = phi i64 [ 0, %prep ], [ %y1, %yloop ]
  %row_off = mul i64 %y, %st64
  %row_p = getelementptr i32, ptr %pix, i64 %row_off
  call void @fill_span_u32(ptr %row_p, i64 %w64, i32 %packed)
  %y1 = add i64 %y, 1
  %ym = icmp slt i64 %y1, %h64
  br i1 %ym, label %yloop, label %done
done:
  ret void
}

define dso_local void @lml_canvas_fill_rect(ptr %c, float %rl, float %rt, float %rr, float %rb, i32 %rgb, float %col_a) nounwind {
entry:
  %bad_c = icmp eq ptr %c, null
  %bad1 = fcmp uge float %rl, %rr
  %bad2 = fcmp uge float %rt, %rb
  %bad3 = fcmp ule float %col_a, 0.0
  %b01 = or i1 %bad_c, %bad1
  %b23 = or i1 %bad2, %bad3
  %bad = or i1 %b01, %b23
  br i1 %bad, label %done, label %bounds
bounds:
  %clp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 4
  %ctp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 5
  %crp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 6
  %cbp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 7
  %cl = load i32, ptr %clp, align 4
  %ct = load i32, ptr %ctp, align 4
  %cr = load i32, ptr %crp, align 4
  %cb = load i32, ptr %cbp, align 4
  %clip_x = icmp slt i32 %cl, %cr
  %clip_y = icmp slt i32 %ct, %cb
  %clip_ok = and i1 %clip_x, %clip_y
  br i1 %clip_ok, label %calc_bounds, label %done
calc_bounds:
  %x0 = call i32 @clamp_floor_bound(float %rl, i32 %cl, i32 %cr)
  %y0 = call i32 @clamp_floor_bound(float %rt, i32 %ct, i32 %cb)
  %x1 = call i32 @clamp_ceil_bound(float %rr, i32 %cl, i32 %cr)
  %y1 = call i32 @clamp_ceil_bound(float %rb, i32 %ct, i32 %cb)
  %okx = icmp slt i32 %x0, %x1
  %oky = icmp slt i32 %y0, %y1
  %ok = and i1 %okx, %oky
  br i1 %ok, label %prep, label %done
prep:
  %pp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 0
  %sp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 3
  %pix = load ptr, ptr %pp, align 8
  %has_pix = icmp ne ptr %pix, null
  br i1 %has_pix, label %prep_ok, label %done
prep_ok:
  %stride = load i32, ptr %sp, align 4
  %st64 = zext i32 %stride to i64
  %packed = or i32 %rgb, -16777216
  ; Split horizontal range into [x0, ix0) left AA, [ix0, ix1) full cx=1 interior, [ix1, x1) right AA
  %ix0 = call i32 @clamp_ceil_bound(float %rl, i32 %x0, i32 %x1)
  %ix1 = call i32 @clamp_floor_bound(float %rr, i32 %ix0, i32 %x1)
  %has_left = icmp slt i32 %x0, %ix0
  %mid_cnt32 = sub i32 %ix1, %ix0
  %has_mid = icmp sgt i32 %mid_cnt32, 0
  %mid_cnt = sext i32 %mid_cnt32 to i64
  %ix0_64 = sext i32 %ix0 to i64
  %has_right = icmp slt i32 %ix1, %x1
  br label %yloop

yloop:
  %y = phi i32 [ %y0, %prep_ok ], [ %y_next, %ynext ]
  %yf = sitofp i32 %y to float
  %yf1 = fadd float %yf, 1.0
  %ymin = call float @lml_fmin(float %yf1, float %rb)
  %ymax = call float @lml_fmax(float %yf, float %rt)
  %cy0 = fsub float %ymin, %ymax
  %cy = call float @lml_fclamp(float %cy0, float 0.0, float 1.0)
  %cy_vis = fcmp ogt float %cy, 0.0
  br i1 %cy_vis, label %row_start, label %ynext

row_start:
  %y64 = zext i32 %y to i64
  %row_off = mul i64 %y64, %st64
  %row_p = getelementptr i32, ptr %pix, i64 %row_off
  br i1 %has_left, label %left_loop, label %chk_mid

left_loop:
  %lx = phi i32 [ %x0, %row_start ], [ %lx_next, %left_loop ]
  %lxf = sitofp i32 %lx to float
  %lxf1 = fadd float %lxf, 1.0
  %lxmin = call float @lml_fmin(float %lxf1, float %rr)
  %lxmax = call float @lml_fmax(float %lxf, float %rl)
  %lcx0 = fsub float %lxmin, %lxmax
  %lcx = call float @lml_fclamp(float %lcx0, float 0.0, float 1.0)
  %lcov = fmul float %lcx, %cy
  %lx64 = zext i32 %lx to i64
  %lel = getelementptr i32, ptr %row_p, i64 %lx64
  %ldst = load i32, ptr %lel, align 4
  %lbl = call i32 @lml_blend_pixel(i32 %ldst, i32 %rgb, float %col_a, float %lcov)
  store i32 %lbl, ptr %lel, align 4
  %lx_next = add i32 %lx, 1
  %lmore = icmp slt i32 %lx_next, %ix0
  br i1 %lmore, label %left_loop, label %chk_mid

chk_mid:
  br i1 %has_mid, label %do_mid, label %chk_right

do_mid:
  %mid_p = getelementptr i32, ptr %row_p, i64 %ix0_64
  %ma0 = fmul float %col_a, %cy
  %ma = call float @f32_clamp_safe(float %ma0, float 0.0, float 1.0)
  %ma_full = fcmp oge float %ma, 0x3FEFF7CEE0000000 ; 0.999
  br i1 %ma_full, label %mid_opaque, label %mid_alpha

mid_opaque:
  call void @fill_span_u32(ptr %mid_p, i64 %mid_cnt, i32 %packed)
  br label %chk_right

mid_alpha:
  %ma255 = call float @llvm.fmuladd.f32(float %ma, float 255.0, float 0.5)
  %ma8 = fptosi float %ma255 to i32
  %ma_is255 = icmp sge i32 %ma8, 255
  br i1 %ma_is255, label %mid_opaque, label %mid_chk_pos
mid_chk_pos:
  %ma_pos = icmp sgt i32 %ma8, 0
  br i1 %ma_pos, label %mid_blend, label %chk_right
mid_blend:
  call void @blend_span_swar(ptr %mid_p, i64 %mid_cnt, i32 %rgb, i32 %ma8)
  br label %chk_right

chk_right:
  br i1 %has_right, label %right_loop, label %ynext

right_loop:
  %rx = phi i32 [ %ix1, %chk_right ], [ %rx_next, %right_loop ]
  %rxf = sitofp i32 %rx to float
  %rxf1 = fadd float %rxf, 1.0
  %rxmin = call float @lml_fmin(float %rxf1, float %rr)
  %rxmax = call float @lml_fmax(float %rxf, float %rl)
  %rcx0 = fsub float %rxmin, %rxmax
  %rcx = call float @lml_fclamp(float %rcx0, float 0.0, float 1.0)
  %rcov = fmul float %rcx, %cy
  %rx64 = zext i32 %rx to i64
  %rel = getelementptr i32, ptr %row_p, i64 %rx64
  %rdst = load i32, ptr %rel, align 4
  %rbl = call i32 @lml_blend_pixel(i32 %rdst, i32 %rgb, float %col_a, float %rcov)
  store i32 %rbl, ptr %rel, align 4
  %rx_next = add i32 %rx, 1
  %rmore = icmp slt i32 %rx_next, %x1
  br i1 %rmore, label %right_loop, label %ynext

ynext:
  %y_next = add i32 %y, 1
  %ymore = icmp slt i32 %y_next, %y1
  br i1 %ymore, label %yloop, label %done
done:
  ret void
}

define dso_local void @lml_canvas_fill_rrect(ptr %c, float %rl, float %rt, float %rr, float %rb, float %radius, i32 %rgb, float %col_a) nounwind {
entry:
  %bad_c = icmp eq ptr %c, null
  %bad1 = fcmp uge float %rl, %rr
  %bad2 = fcmp uge float %rt, %rb
  %bad3 = fcmp ule float %col_a, 0.0
  %fin_r = call i1 @f32_is_finite(float %radius)
  %bad_r = xor i1 %fin_r, true
  %b01 = or i1 %bad_c, %bad1
  %b23 = or i1 %bad2, %bad3
  %b03 = or i1 %b01, %b23
  %bad = or i1 %b03, %bad_r
  br i1 %bad, label %done, label %bounds
bounds:
  %rw = fsub float %rr, %rl
  %rh = fsub float %rb, %rt
  %hx = fmul float %rw, 5.000000e-01
  %hy = fmul float %rh, 5.000000e-01
  %hmin = call float @lml_fmin(float %hx, float %hy)
  %r = call float @f32_clamp_safe(float %radius, float 0.0, float %hmin)
  %rl_r = fadd float %rl, %r
  %rr_r = fsub float %rr, %r
  %rt_r = fadd float %rt, %r
  %rb_r = fsub float %rb, %r

  %clp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 4
  %ctp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 5
  %crp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 6
  %cbp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 7
  %cl = load i32, ptr %clp, align 4
  %ct = load i32, ptr %ctp, align 4
  %cr = load i32, ptr %crp, align 4
  %cb = load i32, ptr %cbp, align 4
  %clip_x = icmp slt i32 %cl, %cr
  %clip_y = icmp slt i32 %ct, %cb
  %clip_ok = and i1 %clip_x, %clip_y
  br i1 %clip_ok, label %calc_bounds, label %done
calc_bounds:
  %rlm = fsub float %rl, 1.0
  %rtm = fsub float %rt, 1.0
  %rrp = fadd float %rr, 1.0
  %rbp = fadd float %rb, 1.0
  %x0 = call i32 @clamp_floor_bound(float %rlm, i32 %cl, i32 %cr)
  %y0 = call i32 @clamp_floor_bound(float %rtm, i32 %ct, i32 %cb)
  %x1 = call i32 @clamp_ceil_bound(float %rrp, i32 %cl, i32 %cr)
  %y1 = call i32 @clamp_ceil_bound(float %rbp, i32 %ct, i32 %cb)
  %okx = icmp slt i32 %x0, %x1
  %oky = icmp slt i32 %y0, %y1
  %ok = and i1 %okx, %oky
  br i1 %ok, label %prep, label %done
prep:
  %pp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 0
  %sp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 3
  %pix = load ptr, ptr %pp, align 8
  %has_pix = icmp ne ptr %pix, null
  br i1 %has_pix, label %prep_ok, label %done
prep_ok:
  %stride = load i32, ptr %sp, align 4
  %st64 = zext i32 %stride to i64
  %packed = or i32 %rgb, -16777216
  ; Precompute solid interior span bounds where SDF <= -0.5 (cov == 1.0 exactly):
  ;   Straight band (dy <= min(0, r - 0.5)): x in [ceil(rl), floor(rr))
  ;   Corner band   (0 < dy <= r - 0.5):     x in [ceil(rl_r - 0.5), floor(rr_r + 0.5))
  %r_in = fsub float %r, 5.000000e-01
  %dy_str_max = call float @lml_fmin(float 0.0, float %r_in)
  %sx0 = call i32 @clamp_ceil_bound(float %rl, i32 %x0, i32 %x1)
  %sx1 = call i32 @clamp_floor_bound(float %rr, i32 %sx0, i32 %x1)
  %rl_rm = fsub float %rl_r, 5.000000e-01
  %rr_rp = fadd float %rr_r, 5.000000e-01
  %cx0 = call i32 @clamp_ceil_bound(float %rl_rm, i32 %x0, i32 %x1)
  %cx1 = call i32 @clamp_floor_bound(float %rr_rp, i32 %cx0, i32 %x1)
  %ca_cl = call float @f32_clamp_safe(float %col_a, float 0.0, float 1.0)
  %ca_full = fcmp oge float %ca_cl, 0x3FEFF7CEE0000000 ; 0.999
  %ca255 = call float @llvm.fmuladd.f32(float %ca_cl, float 255.0, float 0.5)
  %ca8 = fptosi float %ca255 to i32
  %ca_is255 = icmp sge i32 %ca8, 255
  %is_opaque = or i1 %ca_full, %ca_is255
  %ca_pos = icmp sgt i32 %ca8, 0
  br label %yloop

yloop:
  %y = phi i32 [ %y0, %prep_ok ], [ %y_next, %ynext ]
  %yf = sitofp i32 %y to float
  %py = fadd float %yf, 5.000000e-01
  %dy_t = fsub float %rt_r, %py
  %dy_b = fsub float %py, %rb_r
  %dy = call float @lml_fmax(float %dy_t, float %dy_b)
  %y64 = zext i32 %y to i64
  %row_off = mul i64 %y64, %st64
  %row_p = getelementptr i32, ptr %pix, i64 %row_off

  %in_str = fcmp ole float %dy, %dy_str_max
  %in_cor = fcmp ole float %dy, %r_in
  %m0_c = select i1 %in_cor, i32 %cx0, i32 %x1
  %m1_c = select i1 %in_cor, i32 %cx1, i32 %x1
  %mid_x0 = select i1 %in_str, i32 %sx0, i32 %m0_c
  %mid_x1 = select i1 %in_str, i32 %sx1, i32 %m1_c
  %has_left = icmp slt i32 %x0, %mid_x0
  br i1 %has_left, label %left_loop, label %chk_mid

left_loop:
  %lx = phi i32 [ %x0, %yloop ], [ %lx_next, %lnext ]
  %lxf = sitofp i32 %lx to float
  %lpx = fadd float %lxf, 5.000000e-01
  %ldx_l = fsub float %rl_r, %lpx
  %ldx_r = fsub float %lpx, %rr_r
  %ldx = call float @lml_fmax(float %ldx_l, float %ldx_r)
  %lsd = call float @lml_rounded_box_sdf(float %ldx, float %dy, float %r)
  %lcov0 = fsub float 5.000000e-01, %lsd
  %lcov = call float @lml_fclamp(float %lcov0, float 0.0, float 1.0)
  %lvis = fcmp ogt float %lcov, 0.0
  br i1 %lvis, label %lput, label %lnext
lput:
  %lx64 = zext i32 %lx to i64
  %lel = getelementptr i32, ptr %row_p, i64 %lx64
  %ldst = load i32, ptr %lel, align 4
  %lbl = call i32 @lml_blend_pixel(i32 %ldst, i32 %rgb, float %col_a, float %lcov)
  store i32 %lbl, ptr %lel, align 4
  br label %lnext
lnext:
  %lx_next = add i32 %lx, 1
  %lmore = icmp slt i32 %lx_next, %mid_x0
  br i1 %lmore, label %left_loop, label %chk_mid

chk_mid:
  %mid_cnt32 = sub i32 %mid_x1, %mid_x0
  %has_mid = icmp sgt i32 %mid_cnt32, 0
  br i1 %has_mid, label %do_mid, label %chk_right

do_mid:
  %mid_x0_64 = sext i32 %mid_x0 to i64
  %mid_cnt = sext i32 %mid_cnt32 to i64
  %mid_p = getelementptr i32, ptr %row_p, i64 %mid_x0_64
  br i1 %is_opaque, label %mid_opaque, label %mid_chk_a

mid_opaque:
  call void @fill_span_u32(ptr %mid_p, i64 %mid_cnt, i32 %packed)
  br label %chk_right

mid_chk_a:
  br i1 %ca_pos, label %mid_blend, label %chk_right

mid_blend:
  call void @blend_span_swar(ptr %mid_p, i64 %mid_cnt, i32 %rgb, i32 %ca8)
  br label %chk_right

chk_right:
  %has_right = icmp slt i32 %mid_x1, %x1
  br i1 %has_right, label %right_loop, label %ynext

right_loop:
  %rx = phi i32 [ %mid_x1, %chk_right ], [ %rx_next, %rnext ]
  %rxf = sitofp i32 %rx to float
  %rpx = fadd float %rxf, 5.000000e-01
  %rdx_l = fsub float %rl_r, %rpx
  %rdx_r = fsub float %rpx, %rr_r
  %rdx = call float @lml_fmax(float %rdx_l, float %rdx_r)
  %rsd = call float @lml_rounded_box_sdf(float %rdx, float %dy, float %r)
  %rcov0 = fsub float 5.000000e-01, %rsd
  %rcov = call float @lml_fclamp(float %rcov0, float 0.0, float 1.0)
  %rvis = fcmp ogt float %rcov, 0.0
  br i1 %rvis, label %rput, label %rnext
rput:
  %rx64 = zext i32 %rx to i64
  %rel = getelementptr i32, ptr %row_p, i64 %rx64
  %rdst = load i32, ptr %rel, align 4
  %rbl = call i32 @lml_blend_pixel(i32 %rdst, i32 %rgb, float %col_a, float %rcov)
  store i32 %rbl, ptr %rel, align 4
  br label %rnext
rnext:
  %rx_next = add i32 %rx, 1
  %rmore = icmp slt i32 %rx_next, %x1
  br i1 %rmore, label %right_loop, label %ynext

ynext:
  %y_next = add i32 %y, 1
  %ymore = icmp slt i32 %y_next, %y1
  br i1 %ymore, label %yloop, label %done
done:
  ret void
}

; Fast perimeter-only rounded rectangle stroke (skips hollow interior bit-exact)
define dso_local void @lml_canvas_stroke_rrect(ptr %c, float %rl, float %rt, float %rr, float %rb, float %radius, float %stroke_w, i32 %rgb, float %col_a) nounwind {
entry:
  %bad_c = icmp eq ptr %c, null
  %bad1 = fcmp uge float %rl, %rr
  %bad2 = fcmp uge float %rt, %rb
  %bad3 = fcmp ule float %stroke_w, 0.0
  %bad4 = fcmp ule float %col_a, 0.0
  %fin_r = call i1 @f32_is_finite(float %radius)
  %fin_sw = call i1 @f32_is_finite(float %stroke_w)
  %bad_r = xor i1 %fin_r, true
  %bad_sw = xor i1 %fin_sw, true
  %b01 = or i1 %bad_c, %bad1
  %b23 = or i1 %bad2, %bad3
  %b45 = or i1 %bad4, %bad_r
  %b03 = or i1 %b01, %b23
  %b46 = or i1 %b45, %bad_sw
  %bad = or i1 %b03, %b46
  br i1 %bad, label %done, label %bounds
bounds:
  %rw = fsub float %rr, %rl
  %rh = fsub float %rb, %rt
  %hx = fmul float %rw, 5.000000e-01
  %hy = fmul float %rh, 5.000000e-01
  %hmin = call float @lml_fmin(float %hx, float %hy)
  %r = call float @f32_clamp_safe(float %radius, float 0.0, float %hmin)
  %rl_r = fadd float %rl, %r
  %rr_r = fsub float %rr, %r
  %rt_r = fadd float %rt, %r
  %rb_r = fsub float %rb, %r
  %hs = fmul float %stroke_w, 5.000000e-01
  %margin = fadd float %hs, 1.0

  %clp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 4
  %ctp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 5
  %crp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 6
  %cbp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 7
  %cl = load i32, ptr %clp, align 4
  %ct = load i32, ptr %ctp, align 4
  %cr = load i32, ptr %crp, align 4
  %cb = load i32, ptr %cbp, align 4
  %clip_x = icmp slt i32 %cl, %cr
  %clip_y = icmp slt i32 %ct, %cb
  %clip_ok = and i1 %clip_x, %clip_y
  br i1 %clip_ok, label %calc_bounds, label %done
calc_bounds:
  %rlm = fsub float %rl, %margin
  %rtm = fsub float %rt, %margin
  %rrp = fadd float %rr, %margin
  %rbp = fadd float %rb, %margin
  %x0 = call i32 @clamp_floor_bound(float %rlm, i32 %cl, i32 %cr)
  %y0 = call i32 @clamp_floor_bound(float %rtm, i32 %ct, i32 %cb)
  %x1 = call i32 @clamp_ceil_bound(float %rrp, i32 %cl, i32 %cr)
  %y1 = call i32 @clamp_ceil_bound(float %rbp, i32 %ct, i32 %cb)
  %okx = icmp slt i32 %x0, %x1
  %oky = icmp slt i32 %y0, %y1
  %ok = and i1 %okx, %oky
  br i1 %ok, label %prep, label %done
prep:
  %pp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 0
  %sp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 3
  %pix = load ptr, ptr %pp, align 8
  %has_pix = icmp ne ptr %pix, null
  br i1 %has_pix, label %prep_ok, label %done
prep_ok:
  %stride = load i32, ptr %sp, align 4
  %st64 = zext i32 %stride to i64

  %s_in0 = fadd float %rl, %margin
  %s_in1 = fsub float %rr, %margin
  %c_in0 = fadd float %rl, %r
  %c_in1 = fsub float %rr, %r
  %ssx0 = call i32 @clamp_ceil_bound(float %s_in0, i32 %x0, i32 %x1)
  %ssx1 = call i32 @clamp_floor_bound(float %s_in1, i32 %x0, i32 %x1)
  %csx0 = call i32 @clamp_ceil_bound(float %c_in0, i32 %x0, i32 %x1)
  %csx1 = call i32 @clamp_floor_bound(float %c_in1, i32 %x0, i32 %x1)
  %sm = call float @lml_fmax(float %r, float %margin)
  %rt_s = fadd float %rt, %sm
  %rb_s = fsub float %rb, %sm
  %rt_m = fadd float %rt, %margin
  %rb_m = fsub float %rb, %margin
  br label %yloop
yloop:
  %y = phi i32 [ %y0, %prep_ok ], [ %y_next, %ynext ]
  %yf = sitofp i32 %y to float
  %py = fadd float %yf, 5.000000e-01
  %dy_t = fsub float %rt_r, %py
  %dy_b = fsub float %py, %rb_r
  %dy = call float @lml_fmax(float %dy_t, float %dy_b)
  %y64 = zext i32 %y to i64
  %row_off = mul i64 %y64, %st64

  %st1 = fcmp oge float %py, %rt_s
  %st2 = fcmp ole float %py, %rb_s
  %is_straight = and i1 %st1, %st2
  br i1 %is_straight, label %use_straight, label %chk_corner
use_straight:
  br label %have_skip
chk_corner:
  %cn1 = fcmp oge float %py, %rt_m
  %cn2 = fcmp ole float %py, %rb_m
  %is_corner = and i1 %cn1, %cn2
  %sx0_c = select i1 %is_corner, i32 %csx0, i32 %x1
  %sx1_c = select i1 %is_corner, i32 %csx1, i32 %x1
  br label %have_skip
have_skip:
  %skip_x0 = phi i32 [ %ssx0, %use_straight ], [ %sx0_c, %chk_corner ]
  %skip_x1 = phi i32 [ %ssx1, %use_straight ], [ %sx1_c, %chk_corner ]
  %left_end = call i32 @lml_iclamp(i32 %skip_x0, i32 %x0, i32 %x1)
  %right_start = call i32 @lml_iclamp(i32 %skip_x1, i32 %left_end, i32 %x1)
  %has_left = icmp slt i32 %x0, %left_end
  br i1 %has_left, label %left_loop, label %chk_right
left_loop:
  %lx = phi i32 [ %x0, %have_skip ], [ %lx1, %lnext ]
  %lxf = sitofp i32 %lx to float
  %lpx = fadd float %lxf, 5.000000e-01
  %ldx_l = fsub float %rl_r, %lpx
  %ldx_r = fsub float %lpx, %rr_r
  %ldx = call float @lml_fmax(float %ldx_l, float %ldx_r)
  %lsd0 = call float @lml_rounded_box_sdf(float %ldx, float %dy, float %r)
  %lsd = call float @llvm.fabs.f32(float %lsd0)
  %ldist = fsub float %lsd, %hs
  %lcov0 = fsub float 5.000000e-01, %ldist
  %lcov = call float @lml_fclamp(float %lcov0, float 0.0, float 1.0)
  %lvis = fcmp ogt float %lcov, 0.0
  br i1 %lvis, label %lput, label %lnext
lput:
  %lx64 = zext i32 %lx to i64
  %lidx = add i64 %row_off, %lx64
  %lel = getelementptr i32, ptr %pix, i64 %lidx
  %ldst = load i32, ptr %lel, align 4
  %lbl = call i32 @lml_blend_pixel(i32 %ldst, i32 %rgb, float %col_a, float %lcov)
  store i32 %lbl, ptr %lel, align 4
  br label %lnext
lnext:
  %lx1 = add i32 %lx, 1
  %lmore = icmp slt i32 %lx1, %left_end
  br i1 %lmore, label %left_loop, label %chk_right
chk_right:
  %has_right = icmp slt i32 %right_start, %x1
  br i1 %has_right, label %right_loop, label %ynext
right_loop:
  %rx = phi i32 [ %right_start, %chk_right ], [ %rx1, %rnext ]
  %rxf = sitofp i32 %rx to float
  %rpx = fadd float %rxf, 5.000000e-01
  %rdx_l = fsub float %rl_r, %rpx
  %rdx_r = fsub float %rpx, %rr_r
  %rdx = call float @lml_fmax(float %rdx_l, float %rdx_r)
  %rsd0 = call float @lml_rounded_box_sdf(float %rdx, float %dy, float %r)
  %rsd = call float @llvm.fabs.f32(float %rsd0)
  %rdist = fsub float %rsd, %hs
  %rcov0 = fsub float 5.000000e-01, %rdist
  %rcov = call float @lml_fclamp(float %rcov0, float 0.0, float 1.0)
  %rvis = fcmp ogt float %rcov, 0.0
  br i1 %rvis, label %rput, label %rnext
rput:
  %rx64 = zext i32 %rx to i64
  %ridx = add i64 %row_off, %rx64
  %rel = getelementptr i32, ptr %pix, i64 %ridx
  %rdst = load i32, ptr %rel, align 4
  %rbl = call i32 @lml_blend_pixel(i32 %rdst, i32 %rgb, float %col_a, float %rcov)
  store i32 %rbl, ptr %rel, align 4
  br label %rnext
rnext:
  %rx1 = add i32 %rx, 1
  %rmore = icmp slt i32 %rx1, %x1
  br i1 %rmore, label %right_loop, label %ynext
ynext:
  %y_next = add i32 %y, 1
  %ymore = icmp slt i32 %y_next, %y1
  br i1 %ymore, label %yloop, label %done
done:
  ret void
}

define dso_local void @lml_canvas_fill_circle(ptr %c, float %cx, float %cy, float %radius, i32 %rgb, float %col_a) nounwind {
entry:
  %bad_c = icmp eq ptr %c, null
  %bad1 = fcmp ule float %radius, 0.0
  %bad2 = fcmp ule float %col_a, 0.0
  %fcx = call i1 @f32_is_finite(float %cx)
  %fcy = call i1 @f32_is_finite(float %cy)
  %fr = call i1 @f32_is_finite(float %radius)
  %fin1 = and i1 %fcx, %fcy
  %fin = and i1 %fin1, %fr
  %bad_f = xor i1 %fin, true
  %b01 = or i1 %bad_c, %bad1
  %b2f = or i1 %bad2, %bad_f
  %bad = or i1 %b01, %b2f
  br i1 %bad, label %done, label %bounds
bounds:
  %margin = fadd float %radius, 1.0
  %clp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 4
  %ctp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 5
  %crp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 6
  %cbp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 7
  %cl = load i32, ptr %clp, align 4
  %ct = load i32, ptr %ctp, align 4
  %cr = load i32, ptr %crp, align 4
  %cb = load i32, ptr %cbp, align 4
  %clip_x = icmp slt i32 %cl, %cr
  %clip_y = icmp slt i32 %ct, %cb
  %clip_ok = and i1 %clip_x, %clip_y
  br i1 %clip_ok, label %calc_bounds, label %done
calc_bounds:
  %cxl = fsub float %cx, %margin
  %cyt = fsub float %cy, %margin
  %cxr = fadd float %cx, %margin
  %cyb = fadd float %cy, %margin
  %x0 = call i32 @clamp_floor_bound(float %cxl, i32 %cl, i32 %cr)
  %y0 = call i32 @clamp_floor_bound(float %cyt, i32 %ct, i32 %cb)
  %x1 = call i32 @clamp_ceil_bound(float %cxr, i32 %cl, i32 %cr)
  %y1 = call i32 @clamp_ceil_bound(float %cyb, i32 %ct, i32 %cb)
  %okx = icmp slt i32 %x0, %x1
  %oky = icmp slt i32 %y0, %y1
  %ok = and i1 %okx, %oky
  br i1 %ok, label %prep, label %done
prep:
  %pp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 0
  %sp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 3
  %pix = load ptr, ptr %pp, align 8
  %has_pix = icmp ne ptr %pix, null
  br i1 %has_pix, label %prep_ok, label %done
prep_ok:
  %stride = load i32, ptr %sp, align 4
  %st64 = zext i32 %stride to i64
  br label %yloop
yloop:
  %y = phi i32 [ %y0, %prep_ok ], [ %y_next, %ynext ]
  %yf = sitofp i32 %y to float
  %py = fadd float %yf, 5.000000e-01
  %dy = fsub float %py, %cy
  %dy2 = fmul float %dy, %dy
  %y64 = zext i32 %y to i64
  %row_off = mul i64 %y64, %st64
  br label %xloop
xloop:
  %x = phi i32 [ %x0, %yloop ], [ %x_next, %xnext ]
  %xf = sitofp i32 %x to float
  %px = fadd float %xf, 5.000000e-01
  %dx = fsub float %px, %cx
  %dx2 = fmul float %dx, %dx
  %d2 = fadd float %dx2, %dy2
  %len = call float @llvm.sqrt.f32(float %d2)
  %sd = fsub float %len, %radius
  %cov0 = fsub float 5.000000e-01, %sd
  %cov = call float @lml_fclamp(float %cov0, float 0.0, float 1.0)
  %vis = fcmp ogt float %cov, 0.0
  br i1 %vis, label %put_px, label %xnext
put_px:
  %x64 = zext i32 %x to i64
  %idx = add i64 %row_off, %x64
  %el = getelementptr i32, ptr %pix, i64 %idx
  %dst = load i32, ptr %el, align 4
  %bl = call i32 @lml_blend_pixel(i32 %dst, i32 %rgb, float %col_a, float %cov)
  store i32 %bl, ptr %el, align 4
  br label %xnext
xnext:
  %x_next = add i32 %x, 1
  %xmore = icmp slt i32 %x_next, %x1
  br i1 %xmore, label %xloop, label %ynext
ynext:
  %y_next = add i32 %y, 1
  %ymore = icmp slt i32 %y_next, %y1
  br i1 %ymore, label %yloop, label %done
done:
  ret void
}

define dso_local void @lml_canvas_stroke_circle(ptr %c, float %cx, float %cy, float %radius, float %stroke_w, i32 %rgb, float %col_a) nounwind {
entry:
  %bad_c = icmp eq ptr %c, null
  %bad1 = fcmp ule float %radius, 0.0
  %bad2 = fcmp ule float %stroke_w, 0.0
  %bad3 = fcmp ule float %col_a, 0.0
  %fcx = call i1 @f32_is_finite(float %cx)
  %fcy = call i1 @f32_is_finite(float %cy)
  %fr = call i1 @f32_is_finite(float %radius)
  %fsw = call i1 @f32_is_finite(float %stroke_w)
  %fin1 = and i1 %fcx, %fcy
  %fin2 = and i1 %fr, %fsw
  %fin = and i1 %fin1, %fin2
  %bad_f = xor i1 %fin, true
  %b01 = or i1 %bad_c, %bad1
  %b23 = or i1 %bad2, %bad3
  %b03 = or i1 %b01, %b23
  %bad = or i1 %b03, %bad_f
  br i1 %bad, label %done, label %bounds
bounds:
  %hs = fmul float %stroke_w, 5.000000e-01
  %m0 = fadd float %radius, %hs
  %margin = fadd float %m0, 1.0
  %clp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 4
  %ctp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 5
  %crp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 6
  %cbp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 7
  %cl = load i32, ptr %clp, align 4
  %ct = load i32, ptr %ctp, align 4
  %cr = load i32, ptr %crp, align 4
  %cb = load i32, ptr %cbp, align 4
  %clip_x = icmp slt i32 %cl, %cr
  %clip_y = icmp slt i32 %ct, %cb
  %clip_ok = and i1 %clip_x, %clip_y
  br i1 %clip_ok, label %calc_bounds, label %done
calc_bounds:
  %cxl = fsub float %cx, %margin
  %cyt = fsub float %cy, %margin
  %cxr = fadd float %cx, %margin
  %cyb = fadd float %cy, %margin
  %x0 = call i32 @clamp_floor_bound(float %cxl, i32 %cl, i32 %cr)
  %y0 = call i32 @clamp_floor_bound(float %cyt, i32 %ct, i32 %cb)
  %x1 = call i32 @clamp_ceil_bound(float %cxr, i32 %cl, i32 %cr)
  %y1 = call i32 @clamp_ceil_bound(float %cyb, i32 %ct, i32 %cb)
  %okx = icmp slt i32 %x0, %x1
  %oky = icmp slt i32 %y0, %y1
  %ok = and i1 %okx, %oky
  br i1 %ok, label %prep, label %done
prep:
  %pp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 0
  %sp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 3
  %pix = load ptr, ptr %pp, align 8
  %has_pix = icmp ne ptr %pix, null
  br i1 %has_pix, label %prep_ok, label %done
prep_ok:
  %stride = load i32, ptr %sp, align 4
  %st64 = zext i32 %stride to i64
  br label %yloop
yloop:
  %y = phi i32 [ %y0, %prep_ok ], [ %y_next, %ynext ]
  %yf = sitofp i32 %y to float
  %py = fadd float %yf, 5.000000e-01
  %dy = fsub float %py, %cy
  %dy2 = fmul float %dy, %dy
  %y64 = zext i32 %y to i64
  %row_off = mul i64 %y64, %st64
  br label %xloop
xloop:
  %x = phi i32 [ %x0, %yloop ], [ %x_next, %xnext ]
  %xf = sitofp i32 %x to float
  %px = fadd float %xf, 5.000000e-01
  %dx = fsub float %px, %cx
  %dx2 = fmul float %dx, %dx
  %d2 = fadd float %dx2, %dy2
  %len = call float @llvm.sqrt.f32(float %d2)
  %sd0 = fsub float %len, %radius
  %sd = call float @llvm.fabs.f32(float %sd0)
  %dist = fsub float %sd, %hs
  %cov0 = fsub float 5.000000e-01, %dist
  %cov = call float @lml_fclamp(float %cov0, float 0.0, float 1.0)
  %vis = fcmp ogt float %cov, 0.0
  br i1 %vis, label %put_px, label %xnext
put_px:
  %x64 = zext i32 %x to i64
  %idx = add i64 %row_off, %x64
  %el = getelementptr i32, ptr %pix, i64 %idx
  %dst = load i32, ptr %el, align 4
  %bl = call i32 @lml_blend_pixel(i32 %dst, i32 %rgb, float %col_a, float %cov)
  store i32 %bl, ptr %el, align 4
  br label %xnext
xnext:
  %x_next = add i32 %x, 1
  %xmore = icmp slt i32 %x_next, %x1
  br i1 %xmore, label %xloop, label %ynext
ynext:
  %y_next = add i32 %y, 1
  %ymore = icmp slt i32 %y_next, %y1
  br i1 %ymore, label %yloop, label %done
done:
  ret void
}

; lml/gfx (portable software canvas) -- Cross-platform color/sRGB math,
; analytical SDF primitives, and stride-aware 32-bit software 2D canvas.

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

; NaN/Inf-safe internal math & clip-bound helpers
define internal i1 @f32_is_finite(float %v) minsize optsize nounwind memory(none) {
entry:
  %d = fsub float %v, %v
  %ok = fcmp oeq float %d, 0.0
  ret i1 %ok
}

define internal float @f32_clamp_safe(float %v, float %lo, float %hi) minsize optsize nounwind memory(none) {
entry:
  %is_nan = fcmp uno float %v, %v
  %lt = fcmp olt float %v, %lo
  %v1 = select i1 %lt, float %lo, float %v
  %gt = fcmp ogt float %v1, %hi
  %v2 = select i1 %gt, float %hi, float %v1
  %res = select i1 %is_nan, float %lo, float %v2
  ret float %res
}

define internal i32 @clamp_floor_bound(float %v, i32 %lo, i32 %hi) minsize optsize nounwind memory(none) {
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

define internal i32 @clamp_ceil_bound(float %v, i32 %lo, i32 %hi) minsize optsize nounwind memory(none) {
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
; ============================================================================
; Color Math & sRGB Luminance
; ============================================================================

; Convert packed 0x00RRGGBB to Win32 COLORREF (0x00BBGGRR).
define dso_local i32 @lml_color_to_colorref(i32 %rgb) minsize optsize nounwind memory(none) {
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

define dso_local i32 @lml_color_scaled(i32 %rgb, float %factor) minsize optsize nounwind memory(none) {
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

define dso_local i32 @lml_color_over(i32 %fg_rgb, float %fg_a, i32 %bg_rgb) minsize optsize nounwind memory(none) {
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

define dso_local i32 @lml_blend_pixel(i32 %dst, i32 %rgb, float %col_a, float %cov) minsize optsize nounwind memory(none) {
entry:
  %a0 = fmul float %col_a, %cov
  %a = call float @f32_clamp_safe(float %a0, float 0.0, float 1.0)
  %z = fcmp ule float %a, 0.0
  br i1 %z, label %ret_dst, label %chk_full
ret_dst:
  ret i32 %dst
chk_full:
  %full = fcmp oge float %a, 0x3FEFF7CEE0000000 ; 0.999
  br i1 %full, label %ret_opaque, label %blend
ret_opaque:
  %op = or i32 %rgb, -16777216 ; 0xFF000000
  ret i32 %op
blend:
  %inv = fsub float 1.0, %a
  %sr0 = lshr i32 %rgb, 16
  %sr = and i32 %sr0, 255
  %sg0 = lshr i32 %rgb, 8
  %sg = and i32 %sg0, 255
  %sb = and i32 %rgb, 255

  %dr0 = lshr i32 %dst, 16
  %dr = and i32 %dr0, 255
  %dg0 = lshr i32 %dst, 8
  %dg = and i32 %dg0, 255
  %db = and i32 %dst, 255

  %srf = sitofp i32 %sr to float
  %sgf = sitofp i32 %sg to float
  %sbf = sitofp i32 %sb to float
  %drf = sitofp i32 %dr to float
  %dgf = sitofp i32 %dg to float
  %dbf = sitofp i32 %db to float

  %r1 = fmul float %srf, %a
  %r2 = fmul float %drf, %inv
  %r3 = fadd float %r1, %r2
  %r4 = fadd float %r3, 5.000000e-01
  %ri0 = fptosi float %r4 to i32
  %ri = call i32 @lml_iclamp(i32 %ri0, i32 0, i32 255)

  %g1 = fmul float %sgf, %a
  %g2 = fmul float %dgf, %inv
  %g3 = fadd float %g1, %g2
  %g4 = fadd float %g3, 5.000000e-01
  %gi0 = fptosi float %g4 to i32
  %gi = call i32 @lml_iclamp(i32 %gi0, i32 0, i32 255)

  %b1 = fmul float %sbf, %a
  %b2 = fmul float %dbf, %inv
  %b3 = fadd float %b1, %b2
  %b4 = fadd float %b3, 5.000000e-01
  %bi0 = fptosi float %b4 to i32
  %bi = call i32 @lml_iclamp(i32 %bi0, i32 0, i32 255)

  %rs = shl i32 %ri, 16
  %gs = shl i32 %gi, 8
  %rg = or i32 %rs, %gs
  %rgb_out = or i32 %rg, %bi
  %out = or i32 %rgb_out, -16777216
  ret i32 %out
}

; CRT-free sRGB channel linearization using sqrtss (no powf)
define dso_local float @lml_srgb_linear(i32 %c) minsize optsize nounwind memory(none) {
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

define dso_local float @lml_relative_luminance(i32 %rgb) minsize optsize nounwind memory(none) {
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

define dso_local float @lml_rounded_box_sdf(float %dx, float %dy, float %radius) minsize optsize nounwind memory(none) {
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

define dso_local void @lml_canvas_init(ptr captures(none) %c, ptr %pixels, i32 %w, i32 %h, i32 %stride) minsize optsize nounwind {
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

define dso_local void @lml_canvas_set_clip(ptr captures(none) %c, i32 %l, i32 %t, i32 %r, i32 %b) minsize optsize nounwind {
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

define dso_local void @lml_canvas_reset_clip(ptr captures(none) %c) minsize optsize nounwind {
entry:
  %wp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 1
  %hp = getelementptr %struct.LmlCanvas, ptr %c, i64 0, i32 2
  %w = load i32, ptr %wp, align 4
  %h = load i32, ptr %hp, align 4
  call void @lml_canvas_set_clip(ptr %c, i32 0, i32 0, i32 %w, i32 %h)
  ret void
}

define dso_local void @lml_canvas_clear(ptr %c, i32 %rgb) minsize optsize nounwind {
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
  %st64 = zext i32 %stride to i64
  %packed = or i32 %rgb, -16777216
  br label %yloop
yloop:
  %y = phi i32 [ 0, %prep ], [ %y1, %ynext ]
  %y64 = zext i32 %y to i64
  %row_off = mul i64 %y64, %st64
  br label %xloop
xloop:
  %x = phi i32 [ 0, %yloop ], [ %x1, %xloop ]
  %x64 = zext i32 %x to i64
  %idx = add i64 %row_off, %x64
  %el = getelementptr i32, ptr %pix, i64 %idx
  store i32 %packed, ptr %el, align 4
  %x1 = add i32 %x, 1
  %xm = icmp slt i32 %x1, %w
  br i1 %xm, label %xloop, label %ynext
ynext:
  %y1 = add i32 %y, 1
  %ym = icmp slt i32 %y1, %h
  br i1 %ym, label %yloop, label %done
done:
  ret void
}

define dso_local void @lml_canvas_fill_rect(ptr %c, float %rl, float %rt, float %rr, float %rb, i32 %rgb, float %col_a) minsize optsize nounwind {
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
  br label %yloop
yloop:
  %y = phi i32 [ %y0, %prep_ok ], [ %y_next, %ynext ]
  %yf = sitofp i32 %y to float
  %yf1 = fadd float %yf, 1.0
  %ymin = call float @lml_fmin(float %yf1, float %rb)
  %ymax = call float @lml_fmax(float %yf, float %rt)
  %cy0 = fsub float %ymin, %ymax
  %cy = call float @lml_fclamp(float %cy0, float 0.0, float 1.0)
  %y64 = zext i32 %y to i64
  %row_off = mul i64 %y64, %st64
  br label %xloop
xloop:
  %x = phi i32 [ %x0, %yloop ], [ %x_next, %xloop ]
  %xf = sitofp i32 %x to float
  %xf1 = fadd float %xf, 1.0
  %xmin = call float @lml_fmin(float %xf1, float %rr)
  %xmax = call float @lml_fmax(float %xf, float %rl)
  %cx0 = fsub float %xmin, %xmax
  %cx = call float @lml_fclamp(float %cx0, float 0.0, float 1.0)
  %cov = fmul float %cx, %cy
  %x64 = zext i32 %x to i64
  %idx = add i64 %row_off, %x64
  %el = getelementptr i32, ptr %pix, i64 %idx
  %dst = load i32, ptr %el, align 4
  %bl = call i32 @lml_blend_pixel(i32 %dst, i32 %rgb, float %col_a, float %cov)
  store i32 %bl, ptr %el, align 4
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

define dso_local void @lml_canvas_fill_rrect(ptr %c, float %rl, float %rt, float %rr, float %rb, float %radius, i32 %rgb, float %col_a) minsize optsize nounwind {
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
  br label %xloop
xloop:
  %x = phi i32 [ %x0, %yloop ], [ %x_next, %xnext ]
  %xf = sitofp i32 %x to float
  %px = fadd float %xf, 5.000000e-01
  %dx_l = fsub float %rl_r, %px
  %dx_r = fsub float %px, %rr_r
  %dx = call float @lml_fmax(float %dx_l, float %dx_r)
  %sd = call float @lml_rounded_box_sdf(float %dx, float %dy, float %r)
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

; Fast perimeter-only rounded rectangle stroke (skips hollow interior bit-exact)
define dso_local void @lml_canvas_stroke_rrect(ptr %c, float %rl, float %rt, float %rr, float %rb, float %radius, float %stroke_w, i32 %rgb, float %col_a) minsize optsize nounwind {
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

define dso_local void @lml_canvas_fill_circle(ptr %c, float %cx, float %cy, float %radius, i32 %rgb, float %col_a) minsize optsize nounwind {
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

define dso_local void @lml_canvas_stroke_circle(ptr %c, float %cx, float %cy, float %radius, float %stroke_w, i32 %rgb, float %col_a) minsize optsize nounwind {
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

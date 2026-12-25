; lml-ext/imgproc (flip.ll) -- Cross-platform zero-CRT 2-Pass Fused Planar SIMD
; (<8 x float>) port of NVIDIA FLIP (Andersson et al., HPG 2020) matching pbrt-v4.
;
; Architecture:
;   Pass 1 (1 parallel_for over rows y):
;     Per-row padded scratch (Enoki minimax sRGB2Linear -> Y/Cx/Cz/Gray)
;     + zero-tail-trimmed symmetric/antisymmetric <8 x float> FMA 1D horizontal
;     convolutions writing 14 contiguous planar arrays
;     (7 test + 7 ref: hY, hCx, hCz1, hCz2, heX, hpX, hg0).
;   Pass 2 (1 parallel_for over rows y):
;     Unit-stride <8 x float> FMA vertical convolutions (commutative H/V
;     feature separability: edgeX = V(heX, kG), edgeY = V(hg0, kE))
;     + fused 8-wide YCxCz -> XYZ -> clamped LinearRGB -> Halley cbrt8 ->
;       Hunt-adjusted CIELab + HyAB + vector minimax pow8 + combine -> out_map / row_sums.
;
; Strictly zero-CRT across x86_64/aarch64 Linux/Windows/macOS (no x86 intrinsics,
; no @llvm.floor.v8f32 / maxnum / minnum libcalls, no >=4KiB stack frames).

%struct.FlipCtx = type {
  ptr, ptr, ptr,
  ptr,
  i64, i64,
  i32, i32,
  ptr, ptr, ptr, ptr,
  i32, i32, i32, i32,
  ptr, ptr, ptr,
  i32, i32,
  float, float,
  float, float, float, float,
  ptr, ptr, i64, i32, i32
}
; Field map:
;  0: test_rgb, 1: ref_rgb, 2: out_map (nullable)
;  3: slab (14 planes of plane_elems floats)
;  4: row_stride (floats, multiple of 8), 5: plane_elems (floats, multiple of 16)
;  6: w, 7: h
;  8: kY, 9: kCx, 10: kCz1, 11: kCz2
; 12: rY, 13: rCx, 14: rCz1, 15: rCz2
; 16: kGauss, 17: kEdgePos, 18: kPoint
; 19: rFeat, 20: max_r
; 21: alpha1, 22: alpha2
; 23: cmax, 24: pccmax, 25: scaleLow, 26: scaleHigh
; 27: row_sums (double[h], nullable), 28: p1_scratch, 29: p1_slot_elems, 30: p1_n_slots
; 31: atomic failure flag shared by both passes

%struct.Vec8x3 = type { <8 x float>, <8 x float>, <8 x float> }
%struct.Vec8x2 = type { <8 x float>, <8 x float> }

declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare void @lml_imgproc_parallel_for(i64, i64, i64, ptr, ptr)
declare i32 @lml_imgproc_num_threads()

declare i1 @llvm.is.fpclass.f32(float, i32 immarg)
declare float @llvm.sqrt.f32(float)
declare float @llvm.fabs.f32(float)
declare float @llvm.fmuladd.f32(float, float, float)
declare <8 x float> @llvm.sqrt.v8f32(<8 x float>)
declare <8 x float> @llvm.fabs.v8f32(<8 x float>)
declare <8 x float> @llvm.fmuladd.v8f32(<8 x float>, <8 x float>, <8 x float>)
declare { i64, i1 } @llvm.umul.with.overflow.i64(i64, i64)
declare float @lml_ceilf(float)
declare float @lml_expf(float)
declare float @lml_powf(float, float)

; ============================================================================
; Portable Vector Math & Color Space Helpers (Zero-CRT, no libcalls)
; ============================================================================

define internal <8 x float> @splat8(float %v) nounwind memory(none) alwaysinline {
entry:
  %a = insertelement <8 x float> poison, float %v, i32 0
  %b = shufflevector <8 x float> %a, <8 x float> poison, <8 x i32> zeroinitializer
  ret <8 x float> %b
}

; Portable zero-CRT vector max/min (returns %b if %a is NaN)
define internal <8 x float> @vmax8(<8 x float> %a, <8 x float> %b) nounwind memory(none) alwaysinline {
entry:
  %gt = fcmp ogt <8 x float> %a, %b
  %r = select <8 x i1> %gt, <8 x float> %a, <8 x float> %b
  ret <8 x float> %r
}

define internal <8 x float> @vmin8(<8 x float> %a, <8 x float> %b) nounwind memory(none) alwaysinline {
entry:
  %lt = fcmp olt <8 x float> %a, %b
  %r = select <8 x i1> %lt, <8 x float> %a, <8 x float> %b
  ret <8 x float> %r
}

; Enoki minimax rational approximation for sRGB -> Linear on [0.04045, 1.0] (max err < 1e-6)
define internal float @flip_fast_srgb_to_lin(float %v) nounwind memory(none) alwaysinline {
entry:
  %le_lo = fcmp ole float %v, 0x3FA4B5DCC0000000 ; 0.04045
  br i1 %le_lo, label %lin, label %chk_hi
lin:
  %r0 = fmul float %v, 0x3FB3D07220000000 ; 1 / 12.92
  ret float %r0
chk_hi:
  %le_1 = fcmp ole float %v, 1.0
  br i1 %le_1, label %minimax, label %pow_hi
minimax:
  %p1 = call float @llvm.fmuladd.f32(float 0xC04205DA60000000, float %v, float 0xC047BBCF60000000)
  %p2 = call float @llvm.fmuladd.f32(float %p1, float %v, float 0xC026660D00000000)
  %p3 = call float @llvm.fmuladd.f32(float %p2, float %v, float 0xBFE7A2E140000000)
  %p4 = call float @llvm.fmuladd.f32(float %p3, float %v, float 0xBF90C969A0000000)
  %q1 = fadd float %v, 0xC03239CA80000000
  %q2 = call float @llvm.fmuladd.f32(float %q1, float %v, float 0xC04D8C5700000000)
  %q3 = call float @llvm.fmuladd.f32(float %q2, float %v, float 0xC0332413A0000000)
  %q4 = call float @llvm.fmuladd.f32(float %q3, float %v, float 0xBF71747C80000000)
  %rat = fdiv float %p4, %q4
  %res = fmul float %rat, %v
  ret float %res
pow_hi:
  %a = fadd float %v, 0x3FAC28F5C0000000 ; 0.055
  %b = fdiv float %a, 0x3FF0E147A0000000 ; 1.055
  %r1 = call float @lml_powf(float %b, float 0x4003333340000000) ; 2.4
  ret float %r1
}

; Scalar LinearRGB -> Lab + Hunt (used once per image for exact cmax)
define internal float @flip_lab_f_scalar(float %t) nounwind memory(none) {
entry:
  %td = fpext float %t to double
  %gt = fcmp ogt double %td, 0x3F82231832FCAC8E ; 0.008856
  br i1 %gt, label %hi, label %lo
hi:
  %r0 = call float @lml_powf(float %t, float 0x3FD5555560000000)
  ret float %r0
lo:
  %r1 = call float @llvm.fmuladd.f32(float 0x401F25E360000000, float %t, float 0x3FC1A7B960000000)
  ret float %r1
}

define internal <4 x float> @flip_linrgb_to_lab_hunt_scalar(float %r, float %g, float %b) nounwind memory(none) {
entry:
  %x0 = fmul float 0x3FDA648AA0000000, %r
  %x1 = call float @llvm.fmuladd.f32(float 0x3FD6E2C760000000, float %g, float %x0)
  %X0 = call float @llvm.fmuladd.f32(float 0x3FC7190060000000, float %b, float %x1)

  %y0 = fmul float 0x3FCB37AF00000000, %r
  %y1 = call float @llvm.fmuladd.f32(float 0x3FE6E2C760000000, float %g, float %y0)
  %Y0 = call float @llvm.fmuladd.f32(float 0x3FB27A66C0000000, float %b, float %y1)

  %z0 = fmul float 0x3F93CB6800000000, %r
  %z1 = call float @llvm.fmuladd.f32(float 0x3FBE83B480000000, float %g, float %z0)
  %Z0 = call float @llvm.fmuladd.f32(float 0x3FEE6973C0000000, float %b, float %z1)

  %Xa = call float @llvm.fabs.f32(float %X0)
  %Ya = call float @llvm.fabs.f32(float %Y0)
  %Za = call float @llvm.fabs.f32(float %Z0)
  %xn = fdiv float %Xa, 0x3FEE69E920000000
  %zn = fdiv float %Za, 0x3FF16C22C0000000

  %fx = call float @flip_lab_f_scalar(float %xn)
  %fy = call float @flip_lab_f_scalar(float %Ya)
  %fz = call float @flip_lab_f_scalar(float %zn)

  %L = call float @llvm.fmuladd.f32(float 116.0, float %fy, float -16.0)
  %fxmy = fsub float %fx, %fy
  %a = fmul float 500.0, %fxmy
  %fymz = fsub float %fy, %fz
  %bv = fmul float 200.0, %fymz

  %h = fmul float 0x3F847AE140000000, %L
  %ah = fmul float %h, %a
  %bh = fmul float %h, %bv

  %v0 = insertelement <4 x float> poison, float %L, i32 0
  %v1 = insertelement <4 x float> %v0, float %ah, i32 1
  %v2 = insertelement <4 x float> %v1, float %bh, i32 2
  %v3 = insertelement <4 x float> %v2, float 0.0, i32 3
  ret <4 x float> %v3
}

define internal float @flip_hyab_scalar(<4 x float> %a, <4 x float> %b) nounwind memory(none) {
entry:
  %d = fsub <4 x float> %a, %b
  %dL0 = extractelement <4 x float> %d, i32 0
  %da = extractelement <4 x float> %d, i32 1
  %db = extractelement <4 x float> %d, i32 2
  %dL = call float @llvm.fabs.f32(float %dL0)
  %da2 = fmul float %da, %da
  %dab2 = call float @llvm.fmuladd.f32(float %db, float %db, float %da2)
  %dab = call float @llvm.sqrt.f32(float %dab2)
  %res = fadd float %dL, %dab
  ret float %res
}

; Portable 8-wide exact-precision cube root for x >= 0.008856 (2 Halley steps -> < 1 ULP)
define internal <8 x float> @flip_fast_cbrt8_pos(<8 x float> %x) nounwind memory(none) inlinehint {
entry:
  %xi = bitcast <8 x float> %x to <8 x i32>
  %xi64 = zext <8 x i32> %xi to <8 x i64>
  %m64 = mul <8 x i64> %xi64, <i64 1431655766, i64 1431655766, i64 1431655766, i64 1431655766, i64 1431655766, i64 1431655766, i64 1431655766, i64 1431655766>
  %s64 = lshr <8 x i64> %m64, <i64 32, i64 32, i64 32, i64 32, i64 32, i64 32, i64 32, i64 32>
  %q32 = trunc <8 x i64> %s64 to <8 x i32>
  %yi = add <8 x i32> %q32, <i32 709983559, i32 709983559, i32 709983559, i32 709983559, i32 709983559, i32 709983559, i32 709983559, i32 709983559>
  %y0 = bitcast <8 x i32> %yi to <8 x float>
  %twoX = fadd <8 x float> %x, %x

  ; Halley step 1
  %y0_2 = fmul <8 x float> %y0, %y0
  %y0_3 = fmul <8 x float> %y0_2, %y0
  %n1 = fadd <8 x float> %y0_3, %twoX
  %d1_0 = fadd <8 x float> %y0_3, %y0_3
  %d1 = fadd <8 x float> %d1_0, %x
  %r1 = fdiv <8 x float> %n1, %d1
  %y1 = fmul <8 x float> %y0, %r1

  ; Halley step 2
  %y1_2 = fmul <8 x float> %y1, %y1
  %y1_3 = fmul <8 x float> %y1_2, %y1
  %n2 = fadd <8 x float> %y1_3, %twoX
  %d2_0 = fadd <8 x float> %y1_3, %y1_3
  %d2 = fadd <8 x float> %d2_0, %x
  %r2 = fdiv <8 x float> %n2, %d2
  %y2 = fmul <8 x float> %y1, %r2
  ret <8 x float> %y2
}

; Portable 8-wide zero-CRT minimax pow(x, p) for x >= 0 (max rel err ~1.6e-7, returns 0 for x <= 0)
define internal <8 x float> @flip_fast_pow8_pos(<8 x float> %x, <8 x float> %p) nounwind memory(none) inlinehint {
entry:
  %pos = fcmp ogt <8 x float> %x, zeroinitializer
  %ones = call <8 x float> @splat8(float 1.0)
  %xs = select <8 x i1> %pos, <8 x float> %x, <8 x float> %ones

  ; Range-reduced log2(xs) on [sqrt(0.5), sqrt(2)) via u = (m - 1) / (m + 1)
  %xb = bitcast <8 x float> %xs to <8 x i32>
  %off = sub <8 x i32> %xb, <i32 1060439283, i32 1060439283, i32 1060439283, i32 1060439283, i32 1060439283, i32 1060439283, i32 1060439283, i32 1060439283>
  %ei = ashr <8 x i32> %off, <i32 23, i32 23, i32 23, i32 23, i32 23, i32 23, i32 23, i32 23>
  %ef = sitofp <8 x i32> %ei to <8 x float>
  %mb0 = and <8 x i32> %off, <i32 8388607, i32 8388607, i32 8388607, i32 8388607, i32 8388607, i32 8388607, i32 8388607, i32 8388607>
  %mb = add <8 x i32> %mb0, <i32 1060439283, i32 1060439283, i32 1060439283, i32 1060439283, i32 1060439283, i32 1060439283, i32 1060439283, i32 1060439283>
  %m = bitcast <8 x i32> %mb to <8 x float>

  %mm1 = fsub <8 x float> %m, %ones
  %mp1 = fadd <8 x float> %m, %ones
  %u = fdiv <8 x float> %mm1, %mp1
  %u2 = fmul <8 x float> %u, %u

  %vc7 = call <8 x float> @splat8(float 0x3FDA617620000000)
  %vc5 = call <8 x float> @splat8(float 0x3FE2776C60000000)
  %vc3 = call <8 x float> @splat8(float 0x3FEEC709E0000000)
  %vc1 = call <8 x float> @splat8(float 0x4007154760000000)
  %lp0 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %vc7, <8 x float> %u2, <8 x float> %vc5)
  %lp1 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %lp0, <8 x float> %u2, <8 x float> %vc3)
  %lp2 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %lp1, <8 x float> %u2, <8 x float> %vc1)
  %l2 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %u, <8 x float> %lp2, <8 x float> %ef)

  ; exp2(p * l2) via degree-5 minimax on [0, 1] with inline zero-CRT floor (no @llvm.floor.v8f32!)
  %y = fmul <8 x float> %p, %l2
  %vlo = call <8 x float> @splat8(float -126.0)
  %vhi = call <8 x float> @splat8(float 127.0)
  %ok_y = fcmp ogt <8 x float> %y, %vlo
  %yc0 = call <8 x float> @vmax8(<8 x float> %y, <8 x float> %vlo)
  %yc = call <8 x float> @vmin8(<8 x float> %yc0, <8 x float> %vhi)

  ; Inline exact floor on [-126.0, 127.0]: ki0 = floor_f32_to_i32_saturating(yc), k = (float)ki0
  %ki_raw = fptosi <8 x float> %yc to <8 x i32>
  %kf_raw = sitofp <8 x i32> %ki_raw to <8 x float>
  %k_gt = fcmp ogt <8 x float> %kf_raw, %yc
  %ki_m1 = sub <8 x i32> %ki_raw, <i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1>
  %kf_m1 = fsub <8 x float> %kf_raw, %ones
  %ki0 = select <8 x i1> %k_gt, <8 x i32> %ki_m1, <8 x i32> %ki_raw
  %k = select <8 x i1> %k_gt, <8 x float> %kf_m1, <8 x float> %kf_raw
  %f = fsub <8 x float> %yc, %k

  %ve5 = call <8 x float> @splat8(float 0x3F5F06FAE0000000)
  %ve4 = call <8 x float> @splat8(float 0x3F825429C0000000)
  %ve3 = call <8 x float> @splat8(float 0x3FAC99B9E0000000)
  %ve2 = call <8 x float> @splat8(float 0x3FCEBCF7A0000000)
  %ve1 = call <8 x float> @splat8(float 0x3FE62E5260000000)
  %ve0 = call <8 x float> @splat8(float 0x3FEFFFFFC0000000)
  %ep0 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %ve5, <8 x float> %f, <8 x float> %ve4)
  %ep1 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %ep0, <8 x float> %f, <8 x float> %ve3)
  %ep2 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %ep1, <8 x float> %f, <8 x float> %ve2)
  %ep3 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %ep2, <8 x float> %f, <8 x float> %ve1)
  %ep4 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %ep3, <8 x float> %f, <8 x float> %ve0)

  %ki1 = add <8 x i32> %ki0, <i32 127, i32 127, i32 127, i32 127, i32 127, i32 127, i32 127, i32 127>
  %sb = shl <8 x i32> %ki1, <i32 23, i32 23, i32 23, i32 23, i32 23, i32 23, i32 23, i32 23>
  %sc = bitcast <8 x i32> %sb to <8 x float>
  %res0 = fmul <8 x float> %ep4, %sc
  %valid = and <8 x i1> %pos, %ok_y
  %res1 = select <8 x i1> %valid, <8 x float> %res0, <8 x float> zeroinitializer
  %x_zero = fcmp oeq <8 x float> %x, zeroinitializer
  %p_zero = fcmp oeq <8 x float> %p, zeroinitializer
  %zero_pow_zero = and <8 x i1> %x_zero, %p_zero
  %res2 = select <8 x i1> %zero_pow_zero, <8 x float> %ones, <8 x float> %res1
  %is_nan = fcmp uno <8 x float> %x, %p
  %qnan = fadd <8 x float> %x, %p
  %res = select <8 x i1> %is_nan, <8 x float> %qnan, <8 x float> %res2
  ret <8 x float> %res
}

; Portable 8-wide fused YCxCz -> XYZ -> clamped LinearRGB -> XYZ -> Halley cbrt8 -> Hunt Lab
define internal %struct.Vec8x3 @flip_ycxcz_to_hunt_lab8(<8 x float> %Yc, <8 x float> %Cx, <8 x float> %Cz) nounwind memory(none) inlinehint {
entry:
  %v16 = call <8 x float> @splat8(float 16.0)
  %vInv116 = call <8 x float> @splat8(float 0x3F81A7B960000000)
  %vInv500 = call <8 x float> @splat8(float 0x3F60624DE0000000)
  %vInv200 = call <8 x float> @splat8(float 0x3F747AE140000000)
  %vD65X = call <8 x float> @splat8(float 0x3FEE69E920000000)
  %vD65Z = call <8 x float> @splat8(float 0x3FF16C22C0000000)

  %Yp16 = fadd <8 x float> %Yc, %v16
  %Yy = fmul <8 x float> %Yp16, %vInv116
  %x0 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %Cx, <8 x float> %vInv500, <8 x float> %Yy)
  %X = fmul <8 x float> %x0, %vD65X
  %ncz = fneg <8 x float> %Cz
  %z0 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %ncz, <8 x float> %vInv200, <8 x float> %Yy)
  %Z = fmul <8 x float> %z0, %vD65Z

  ; XYZ -> LinearRGB
  %r11 = call <8 x float> @splat8(float 0x4009ED9320000000)
  %r12 = call <8 x float> @splat8(float 0xBFF8992FA0000000)
  %r13 = call <8 x float> @splat8(float 0xBFDFE952A0000000)
  %r0 = fmul <8 x float> %r11, %X
  %r1 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %r12, <8 x float> %Yy, <8 x float> %r0)
  %r2 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %r13, <8 x float> %Z, <8 x float> %r1)

  %g21 = call <8 x float> @splat8(float 0xBFEF03E2A0000000)
  %g22 = call <8 x float> @splat8(float 0x3FFE03CF20000000)
  %g23 = call <8 x float> @splat8(float 0x3FA5469880000000)
  %g0 = fmul <8 x float> %g21, %X
  %g1 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %g22, <8 x float> %Yy, <8 x float> %g0)
  %g2 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %g23, <8 x float> %Z, <8 x float> %g1)

  %b31 = call <8 x float> @splat8(float 0x3FAC7CC520000000)
  %b32 = call <8 x float> @splat8(float 0xBFCA1D0A00000000)
  %b33 = call <8 x float> @splat8(float 0x3FF0EA1500000000)
  %b0 = fmul <8 x float> %b31, %X
  %b1 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b32, <8 x float> %Yy, <8 x float> %b0)
  %b2 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %b33, <8 x float> %Z, <8 x float> %b1)

  ; Clamp to [0, 1]
  %vOne = call <8 x float> @splat8(float 1.0)
  %rc0 = call <8 x float> @vmax8(<8 x float> %r2, <8 x float> zeroinitializer)
  %rc = call <8 x float> @vmin8(<8 x float> %rc0, <8 x float> %vOne)
  %gc0 = call <8 x float> @vmax8(<8 x float> %g2, <8 x float> zeroinitializer)
  %gc = call <8 x float> @vmin8(<8 x float> %gc0, <8 x float> %vOne)
  %bc0 = call <8 x float> @vmax8(<8 x float> %b2, <8 x float> zeroinitializer)
  %bc = call <8 x float> @vmin8(<8 x float> %bc0, <8 x float> %vOne)

  ; LinearRGB -> XYZ / D65
  %m11 = call <8 x float> @splat8(float 0x3FDA648AA0000000)
  %m12 = call <8 x float> @splat8(float 0x3FD6E2C760000000)
  %m13 = call <8 x float> @splat8(float 0x3FC7190060000000)
  %nx0 = fmul <8 x float> %m11, %rc
  %nx1 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %m12, <8 x float> %gc, <8 x float> %nx0)
  %nx2 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %m13, <8 x float> %bc, <8 x float> %nx1)
  %vInvD65X = call <8 x float> @splat8(float 0x3FF0D5A280000000)
  %xn0 = fmul <8 x float> %nx2, %vInvD65X

  %m21 = call <8 x float> @splat8(float 0x3FCB37AF00000000)
  %m22 = call <8 x float> @splat8(float 0x3FE6E2C760000000)
  %m23 = call <8 x float> @splat8(float 0x3FB27A66C0000000)
  %ny0 = fmul <8 x float> %m21, %rc
  %ny1 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %m22, <8 x float> %gc, <8 x float> %ny0)
  %yn0 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %m23, <8 x float> %bc, <8 x float> %ny1)

  %m31 = call <8 x float> @splat8(float 0x3F93CB6800000000)
  %m32 = call <8 x float> @splat8(float 0x3FBE83B480000000)
  %m33 = call <8 x float> @splat8(float 0x3FEE6973C0000000)
  %nz0 = fmul <8 x float> %m31, %rc
  %nz1 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %m32, <8 x float> %gc, <8 x float> %nz0)
  %nz2 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %m33, <8 x float> %bc, <8 x float> %nz1)
  %vInvD65Z = call <8 x float> @splat8(float 0x3FED632FA0000000)
  %zn0 = fmul <8 x float> %nz2, %vInvD65Z

  %xn = call <8 x float> @llvm.fabs.v8f32(<8 x float> %xn0)
  %yn = call <8 x float> @llvm.fabs.v8f32(<8 x float> %yn0)
  %zn = call <8 x float> @llvm.fabs.v8f32(<8 x float> %zn0)

  ; Lab f(t) via Halley cbrt8
  %vThr = call <8 x float> @splat8(float 0x3F82231840000000) ; 0.008856
  %v7787 = call <8 x float> @splat8(float 0x401F25E360000000)
  %vK16 = call <8 x float> @splat8(float 0x3FC1A7B960000000)

  %xc_in = call <8 x float> @vmax8(<8 x float> %xn, <8 x float> %vThr)
  %fx_hi = call <8 x float> @flip_fast_cbrt8_pos(<8 x float> %xc_in)
  %fx_lo = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %v7787, <8 x float> %xn, <8 x float> %vK16)
  %xm = fcmp ogt <8 x float> %xn, %vThr
  %fx = select <8 x i1> %xm, <8 x float> %fx_hi, <8 x float> %fx_lo

  %yc_in = call <8 x float> @vmax8(<8 x float> %yn, <8 x float> %vThr)
  %fy_hi = call <8 x float> @flip_fast_cbrt8_pos(<8 x float> %yc_in)
  %fy_lo = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %v7787, <8 x float> %yn, <8 x float> %vK16)
  %ym = fcmp ogt <8 x float> %yn, %vThr
  %fy = select <8 x i1> %ym, <8 x float> %fy_hi, <8 x float> %fy_lo

  %zc_in = call <8 x float> @vmax8(<8 x float> %zn, <8 x float> %vThr)
  %fz_hi = call <8 x float> @flip_fast_cbrt8_pos(<8 x float> %zc_in)
  %fz_lo = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %v7787, <8 x float> %zn, <8 x float> %vK16)
  %zm = fcmp ogt <8 x float> %zn, %vThr
  %fz = select <8 x i1> %zm, <8 x float> %fz_hi, <8 x float> %fz_lo

  ; CIELab + Hunt adjustment (0.01 * L * chroma)
  %v116 = call <8 x float> @splat8(float 116.0)
  %vN16 = call <8 x float> @splat8(float -16.0)
  %L = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %v116, <8 x float> %fy, <8 x float> %vN16)
  %v001 = call <8 x float> @splat8(float 0x3F847AE140000000)
  %h = fmul <8 x float> %v001, %L
  %v500 = call <8 x float> @splat8(float 500.0)
  %v200 = call <8 x float> @splat8(float 200.0)
  %fxmy = fsub <8 x float> %fx, %fy
  %fymz = fsub <8 x float> %fy, %fz
  %a0 = fmul <8 x float> %v500, %fxmy
  %b0_l = fmul <8 x float> %v200, %fymz
  %ah = fmul <8 x float> %h, %a0
  %bh = fmul <8 x float> %h, %b0_l

  %r_0 = insertvalue %struct.Vec8x3 poison, <8 x float> %L, 0
  %r_1 = insertvalue %struct.Vec8x3 %r_0, <8 x float> %ah, 1
  %r_2 = insertvalue %struct.Vec8x3 %r_1, <8 x float> %bh, 2
  ret %struct.Vec8x3 %r_2
}

; ============================================================================
; Pass 1: Fused sRGB -> Y/Cx/Cz/Gray + ALL 7 Horizontal 1D SIMD Convolutions
; ============================================================================

; Symmetric (even) 1D horizontal convolution on padded row (2x8 unrolled)
define internal void @conv_h_even8(ptr captures(none) %src_c, ptr captures(none) %dst_row, i32 %w, ptr captures(none) %kern, i32 %rad) nounwind inlinehint {
entry:
  %k0 = load float, ptr %kern, align 4
  %vk0 = call <8 x float> @splat8(float %k0)
  %w64 = sext i32 %w to i64
  %r64 = sext i32 %rad to i64
  %has_d = icmp sgt i32 %rad, 0
  br label %x16_loop

x16_loop:
  %x16 = phi i64 [ 0, %entry ], [ %x16_n, %x16_store ]
  %x16_end = add i64 %x16, 16
  %can16 = icmp sle i64 %x16_end, %w64
  br i1 %can16, label %x16_body, label %x8_loop

x16_body:
  %x16_b = add i64 %x16, 8
  %pc0 = getelementptr float, ptr %src_c, i64 %x16
  %pc1 = getelementptr float, ptr %src_c, i64 %x16_b
  %vc0 = load <8 x float>, ptr %pc0, align 4
  %vc1 = load <8 x float>, ptr %pc1, align 4
  %a0_init = fmul <8 x float> %vc0, %vk0
  %a1_init = fmul <8 x float> %vc1, %vk0
  br i1 %has_d, label %x16_d, label %x16_store

x16_d:
  %d16 = phi i64 [ 1, %x16_body ], [ %d16_n, %x16_d ]
  %a0 = phi <8 x float> [ %a0_init, %x16_body ], [ %a0_n, %x16_d ]
  %a1 = phi <8 x float> [ %a1_init, %x16_body ], [ %a1_n, %x16_d ]
  %kp16 = getelementptr float, ptr %kern, i64 %d16
  %kd16 = load float, ptr %kp16, align 4
  %vk16 = call <8 x float> @splat8(float %kd16)

  %lo0 = sub i64 %x16, %d16
  %hi0 = add i64 %x16, %d16
  %plo0 = getelementptr float, ptr %src_c, i64 %lo0
  %phi0 = getelementptr float, ptr %src_c, i64 %hi0
  %vlo0 = load <8 x float>, ptr %plo0, align 4
  %vhi0 = load <8 x float>, ptr %phi0, align 4
  %s0 = fadd <8 x float> %vlo0, %vhi0
  %a0_n = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %s0, <8 x float> %vk16, <8 x float> %a0)

  %lo1 = sub i64 %x16_b, %d16
  %hi1 = add i64 %x16_b, %d16
  %plo1 = getelementptr float, ptr %src_c, i64 %lo1
  %phi1 = getelementptr float, ptr %src_c, i64 %hi1
  %vlo1 = load <8 x float>, ptr %plo1, align 4
  %vhi1 = load <8 x float>, ptr %phi1, align 4
  %s1 = fadd <8 x float> %vlo1, %vhi1
  %a1_n = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %s1, <8 x float> %vk16, <8 x float> %a1)

  %d16_n = add i64 %d16, 1
  %d16_more = icmp sle i64 %d16_n, %r64
  br i1 %d16_more, label %x16_d, label %x16_store

x16_store:
  %a0_f = phi <8 x float> [ %a0_init, %x16_body ], [ %a0_n, %x16_d ]
  %a1_f = phi <8 x float> [ %a1_init, %x16_body ], [ %a1_n, %x16_d ]
  %dp0 = getelementptr float, ptr %dst_row, i64 %x16
  %dp1 = getelementptr float, ptr %dst_row, i64 %x16_b
  store <8 x float> %a0_f, ptr %dp0, align 16
  store <8 x float> %a1_f, ptr %dp1, align 16
  %x16_n = add i64 %x16, 16
  br label %x16_loop

x8_loop:
  %x8 = phi i64 [ %x16, %x16_loop ], [ %x8_n, %x8_store ]
  %x8_done = icmp sge i64 %x8, %w64
  br i1 %x8_done, label %ret, label %x8_body

x8_body:
  %pc8 = getelementptr float, ptr %src_c, i64 %x8
  %vc8 = load <8 x float>, ptr %pc8, align 4
  %a8_init = fmul <8 x float> %vc8, %vk0
  br i1 %has_d, label %x8_d, label %x8_store

x8_d:
  %d8 = phi i64 [ 1, %x8_body ], [ %d8_n, %x8_d ]
  %a8 = phi <8 x float> [ %a8_init, %x8_body ], [ %a8_n, %x8_d ]
  %kp8 = getelementptr float, ptr %kern, i64 %d8
  %kd8 = load float, ptr %kp8, align 4
  %vk8 = call <8 x float> @splat8(float %kd8)
  %lo8 = sub i64 %x8, %d8
  %hi8 = add i64 %x8, %d8
  %plo8 = getelementptr float, ptr %src_c, i64 %lo8
  %phi8 = getelementptr float, ptr %src_c, i64 %hi8
  %vlo8 = load <8 x float>, ptr %plo8, align 4
  %vhi8 = load <8 x float>, ptr %phi8, align 4
  %s8 = fadd <8 x float> %vlo8, %vhi8
  %a8_n = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %s8, <8 x float> %vk8, <8 x float> %a8)
  %d8_n = add i64 %d8, 1
  %d8_more = icmp sle i64 %d8_n, %r64
  br i1 %d8_more, label %x8_d, label %x8_store

x8_store:
  %a8_f = phi <8 x float> [ %a8_init, %x8_body ], [ %a8_n, %x8_d ]
  %dp8 = getelementptr float, ptr %dst_row, i64 %x8
  store <8 x float> %a8_f, ptr %dp8, align 16
  %x8_n = add i64 %x8, 8
  br label %x8_loop

ret:
  ret void
}

; Fused 3-output horizontal feature convolution (edgeX odd, pointX even, g0 even)
define internal void @conv_h_feat3_8(ptr captures(none) %src_c, ptr captures(none) %dst_e, ptr captures(none) %dst_p, ptr captures(none) %dst_g, i32 %w, ptr captures(none) %kE, ptr captures(none) %kP, ptr captures(none) %kG, i32 %rad) nounwind inlinehint {
entry:
  %kp0 = load float, ptr %kP, align 4
  %kg0 = load float, ptr %kG, align 4
  %vkp0 = call <8 x float> @splat8(float %kp0)
  %vkg0 = call <8 x float> @splat8(float %kg0)
  %w64 = sext i32 %w to i64
  %r64 = sext i32 %rad to i64
  %has_d = icmp sgt i32 %rad, 0
  br label %xloop

xloop:
  %x = phi i64 [ 0, %entry ], [ %xn, %xstore ]
  %done = icmp sge i64 %x, %w64
  br i1 %done, label %ret, label %xbody

xbody:
  %pc = getelementptr float, ptr %src_c, i64 %x
  %vc = load <8 x float>, ptr %pc, align 4
  %ap_i = fmul <8 x float> %vc, %vkp0
  %ag_i = fmul <8 x float> %vc, %vkg0
  br i1 %has_d, label %dloop, label %xstore

dloop:
  %d = phi i64 [ 1, %xbody ], [ %dn, %dloop ]
  %ae = phi <8 x float> [ zeroinitializer, %xbody ], [ %ae_n, %dloop ]
  %ap = phi <8 x float> [ %ap_i, %xbody ], [ %ap_n, %dloop ]
  %ag = phi <8 x float> [ %ag_i, %xbody ], [ %ag_n, %dloop ]
  %lo = sub i64 %x, %d
  %hi = add i64 %x, %d
  %plo = getelementptr float, ptr %src_c, i64 %lo
  %phi_p = getelementptr float, ptr %src_c, i64 %hi
  %vlo = load <8 x float>, ptr %plo, align 4
  %vhi = load <8 x float>, ptr %phi_p, align 4
  %vsum = fadd <8 x float> %vhi, %vlo
  %vdif = fsub <8 x float> %vhi, %vlo

  %ke_p = getelementptr float, ptr %kE, i64 %d
  %kp_p = getelementptr float, ptr %kP, i64 %d
  %kg_p = getelementptr float, ptr %kG, i64 %d
  %ke_v = load float, ptr %ke_p, align 4
  %kp_v = load float, ptr %kp_p, align 4
  %kg_v = load float, ptr %kg_p, align 4
  %vke = call <8 x float> @splat8(float %ke_v)
  %vkp = call <8 x float> @splat8(float %kp_v)
  %vkg = call <8 x float> @splat8(float %kg_v)

  %ae_n = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %vdif, <8 x float> %vke, <8 x float> %ae)
  %ap_n = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %vsum, <8 x float> %vkp, <8 x float> %ap)
  %ag_n = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %vsum, <8 x float> %vkg, <8 x float> %ag)

  %dn = add i64 %d, 1
  %dmore = icmp sle i64 %dn, %r64
  br i1 %dmore, label %dloop, label %xstore

xstore:
  %ae_f = phi <8 x float> [ zeroinitializer, %xbody ], [ %ae_n, %dloop ]
  %ap_f = phi <8 x float> [ %ap_i, %xbody ], [ %ap_n, %dloop ]
  %ag_f = phi <8 x float> [ %ag_i, %xbody ], [ %ag_n, %dloop ]
  %dpe = getelementptr float, ptr %dst_e, i64 %x
  %dpp = getelementptr float, ptr %dst_p, i64 %x
  %dpg = getelementptr float, ptr %dst_g, i64 %x
  store <8 x float> %ae_f, ptr %dpe, align 16
  store <8 x float> %ap_f, ptr %dpp, align 16
  store <8 x float> %ag_f, ptr %dpg, align 16
  %xn = add i64 %x, 8
  br label %xloop

ret:
  ret void
}

; Convert one RGB row -> padded Y/Cx/Cz/Gray scratch, then emit all 7 horizontal planes
define internal void @flip_row_pass1(ptr captures(none) %rgb_row, i32 %w, i32 %max_r, ptr captures(none) %pY, ptr captures(none) %pCx, ptr captures(none) %pCz, ptr captures(none) %pGr, ptr captures(none) %ctx, i64 %row_off, ptr captures(none) %base_plane, i64 %plane_elems) nounwind {
entry:
  %w64 = sext i32 %w to i64
  %R64 = sext i32 %max_r to i64
  %cY = getelementptr float, ptr %pY, i64 %R64
  %cCx = getelementptr float, ptr %pCx, i64 %R64
  %cCz = getelementptr float, ptr %pCz, i64 %R64
  %cGr = getelementptr float, ptr %pGr, i64 %R64
  br label %cvt_loop

cvt_loop:
  %x = phi i64 [ 0, %entry ], [ %xn, %convert ]
  %x3 = mul i64 %x, 3
  %x3_1 = add i64 %x3, 1
  %x3_2 = add i64 %x3, 2
  %pr = getelementptr float, ptr %rgb_row, i64 %x3
  %pg = getelementptr float, ptr %rgb_row, i64 %x3_1
  %pb = getelementptr float, ptr %rgb_row, i64 %x3_2
  %sr = load float, ptr %pr, align 4
  %sg = load float, ptr %pg, align 4
  %sb = load float, ptr %pb, align 4

  ; Mask 504 includes both signs of finite values, including zeros.
  %rf = call i1 @llvm.is.fpclass.f32(float %sr, i32 504)
  %gf = call i1 @llvm.is.fpclass.f32(float %sg, i32 504)
  %bf = call i1 @llvm.is.fpclass.f32(float %sb, i32 504)
  %rgf = and i1 %rf, %gf
  %finite = and i1 %rgf, %bf
  br i1 %finite, label %convert, label %invalid_rgb
invalid_rgb:
  %failed = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 31
  store atomic i32 1, ptr %failed release, align 4
  ret void
convert:
  %r = call float @flip_fast_srgb_to_lin(float %sr)
  %g = call float @flip_fast_srgb_to_lin(float %sg)
  %b = call float @flip_fast_srgb_to_lin(float %sb)

  ; LinearRGB -> XYZ / D65
  %xx0 = fmul float 0x3FDA648AA0000000, %r
  %xx1 = call float @llvm.fmuladd.f32(float 0x3FD6E2C760000000, float %g, float %xx0)
  %X = call float @llvm.fmuladd.f32(float 0x3FC7190060000000, float %b, float %xx1)

  %yy0 = fmul float 0x3FCB37AF00000000, %r
  %yy1 = call float @llvm.fmuladd.f32(float 0x3FE6E2C760000000, float %g, float %yy0)
  %Y_xyz = call float @llvm.fmuladd.f32(float 0x3FB27A66C0000000, float %b, float %yy1)

  %zz0 = fmul float 0x3F93CB6800000000, %r
  %zz1 = call float @llvm.fmuladd.f32(float 0x3FBE83B480000000, float %g, float %zz0)
  %Z = call float @llvm.fmuladd.f32(float 0x3FEE6973C0000000, float %b, float %zz1)

  %xnorm = fmul float %X, 0x3FF0D5A280000000
  %znorm = fmul float %Z, 0x3FED632FA0000000
  %Y = call float @llvm.fmuladd.f32(float 116.0, float %Y_xyz, float -16.0)
  %xmy = fsub float %xnorm, %Y_xyz
  %Cx = fmul float 500.0, %xmy
  %ymz = fsub float %Y_xyz, %znorm
  %Cz = fmul float 200.0, %ymz

  %oY = getelementptr float, ptr %cY, i64 %x
  %oCx = getelementptr float, ptr %cCx, i64 %x
  %oCz = getelementptr float, ptr %cCz, i64 %x
  %oGr = getelementptr float, ptr %cGr, i64 %x
  store float %Y, ptr %oY, align 4
  store float %Cx, ptr %oCx, align 4
  store float %Cz, ptr %oCz, align 4
  store float %Y_xyz, ptr %oGr, align 4 ; (Y + 16) / 116 == Y_xyz

  %xn = add i64 %x, 1
  %more = icmp slt i64 %xn, %w64
  br i1 %more, label %cvt_loop, label %pad_prep

pad_prep:
  %lY = load float, ptr %cY, align 4
  %lCx = load float, ptr %cCx, align 4
  %lCz = load float, ptr %cCz, align 4
  %lGr = load float, ptr %cGr, align 4
  %wm1 = sub i64 %w64, 1
  %rYp = getelementptr float, ptr %cY, i64 %wm1
  %rCxp = getelementptr float, ptr %cCx, i64 %wm1
  %rCzp = getelementptr float, ptr %cCz, i64 %wm1
  %rGrp = getelementptr float, ptr %cGr, i64 %wm1
  %rY_v = load float, ptr %rYp, align 4
  %rCx_v = load float, ptr %rCxp, align 4
  %rCz_v = load float, ptr %rCzp, align 4
  %rGr_v = load float, ptr %rGrp, align 4
  %has_l = icmp sgt i64 %R64, 0
  br i1 %has_l, label %pad_l, label %pad_r_prep

pad_l:
  %li = phi i64 [ 0, %pad_prep ], [ %li1, %pad_l ]
  %plY = getelementptr float, ptr %pY, i64 %li
  %plCx = getelementptr float, ptr %pCx, i64 %li
  %plCz = getelementptr float, ptr %pCz, i64 %li
  %plGr = getelementptr float, ptr %pGr, i64 %li
  store float %lY, ptr %plY, align 4
  store float %lCx, ptr %plCx, align 4
  store float %lCz, ptr %plCz, align 4
  store float %lGr, ptr %plGr, align 4
  %li1 = add i64 %li, 1
  %lmore = icmp slt i64 %li1, %R64
  br i1 %lmore, label %pad_l, label %pad_r_prep

pad_r_prep:
  %r_cnt = add i64 %R64, 16
  br label %pad_r

pad_r:
  %ri = phi i64 [ 0, %pad_r_prep ], [ %ri1, %pad_r ]
  %roff = add i64 %w64, %ri
  %prY = getelementptr float, ptr %cY, i64 %roff
  %prCx = getelementptr float, ptr %cCx, i64 %roff
  %prCz = getelementptr float, ptr %cCz, i64 %roff
  %prGr = getelementptr float, ptr %cGr, i64 %roff
  store float %rY_v, ptr %prY, align 4
  store float %rCx_v, ptr %prCx, align 4
  store float %rCz_v, ptr %prCz, align 4
  store float %rGr_v, ptr %prGr, align 4
  %ri1 = add i64 %ri, 1
  %rmore = icmp slt i64 %ri1, %r_cnt
  br i1 %rmore, label %pad_r, label %do_convs

do_convs:
  %p_kY = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 8
  %p_kCx = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 9
  %p_kCz1 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 10
  %p_kCz2 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 11
  %p_rY = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 12
  %p_rCx = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 13
  %p_rCz1 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 14
  %p_rCz2 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 15
  %p_kG = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 16
  %p_kE = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 17
  %p_kP = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 18
  %p_rF = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 19

  %kY = load ptr, ptr %p_kY, align 8
  %kCx = load ptr, ptr %p_kCx, align 8
  %kCz1 = load ptr, ptr %p_kCz1, align 8
  %kCz2 = load ptr, ptr %p_kCz2, align 8
  %rY = load i32, ptr %p_rY, align 4
  %rCx = load i32, ptr %p_rCx, align 4
  %rCz1 = load i32, ptr %p_rCz1, align 4
  %rCz2 = load i32, ptr %p_rCz2, align 4
  %kG = load ptr, ptr %p_kG, align 8
  %kE = load ptr, ptr %p_kE, align 8
  %kP = load ptr, ptr %p_kP, align 8
  %rF = load i32, ptr %p_rF, align 4

  %pe2 = shl i64 %plane_elems, 1
  %pe3 = add i64 %pe2, %plane_elems
  %pe4 = shl i64 %plane_elems, 2
  %pe5 = add i64 %pe4, %plane_elems
  %pe6 = add i64 %pe4, %pe2

  %o0 = add i64 0, %row_off
  %o1 = add i64 %plane_elems, %row_off
  %o2 = add i64 %pe2, %row_off
  %o3 = add i64 %pe3, %row_off
  %o4 = add i64 %pe4, %row_off
  %o5 = add i64 %pe5, %row_off
  %o6 = add i64 %pe6, %row_off

  %dY = getelementptr float, ptr %base_plane, i64 %o0
  %dCx = getelementptr float, ptr %base_plane, i64 %o1
  %dCz1 = getelementptr float, ptr %base_plane, i64 %o2
  %dCz2 = getelementptr float, ptr %base_plane, i64 %o3
  %deX = getelementptr float, ptr %base_plane, i64 %o4
  %dpX = getelementptr float, ptr %base_plane, i64 %o5
  %dg0 = getelementptr float, ptr %base_plane, i64 %o6

  call void @conv_h_even8(ptr %cY, ptr %dY, i32 %w, ptr %kY, i32 %rY)
  call void @conv_h_even8(ptr %cCx, ptr %dCx, i32 %w, ptr %kCx, i32 %rCx)
  call void @conv_h_even8(ptr %cCz, ptr %dCz1, i32 %w, ptr %kCz1, i32 %rCz1)
  call void @conv_h_even8(ptr %cCz, ptr %dCz2, i32 %w, ptr %kCz2, i32 %rCz2)
  call void @conv_h_feat3_8(ptr %cGr, ptr %deX, ptr %dpX, ptr %dg0, i32 %w, ptr %kE, ptr %kP, ptr %kG, i32 %rF)
  ret void
}

define internal void @flip_pass1_worker(i64 %y0, i64 %y1, i32 %tid, ptr captures(none) %vctx) nounwind {
entry:
  %p_trgb = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 0
  %p_rrgb = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 1
  %p_slab = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 3
  %p_str = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 4
  %p_pe = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 5
  %p_w = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 6
  %p_mr = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 20
  %p_pool = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 28
  %p_se = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 29
  %p_ns = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 30

  %test_rgb = load ptr, ptr %p_trgb, align 8
  %ref_rgb = load ptr, ptr %p_rrgb, align 8
  %slab = load ptr, ptr %p_slab, align 8
  %row_stride = load i64, ptr %p_str, align 8
  %plane_elems = load i64, ptr %p_pe, align 8
  %w = load i32, ptr %p_w, align 4
  %max_r = load i32, ptr %p_mr, align 4
  %pool = load ptr, ptr %p_pool, align 8
  %slot_elems = load i64, ptr %p_se, align 8
  %n_slots = load i32, ptr %p_ns, align 4

  %w64 = sext i32 %w to i64
  %pad_len = lshr i64 %slot_elems, 2
  %tid_ge0 = icmp sge i32 %tid, 0
  %tid_lt = icmp slt i32 %tid, %n_slots
  %has_pool = icmp ne ptr %pool, null
  %ok0 = and i1 %tid_ge0, %tid_lt
  %use_pool = and i1 %ok0, %has_pool
  br i1 %use_pool, label %from_pool, label %alloc_heap

from_pool:
  %tid64 = zext i32 %tid to i64
  %poff = mul i64 %tid64, %slot_elems
  %pool_slot = getelementptr float, ptr %pool, i64 %poff
  br label %prep_loop

alloc_heap:
  %h_bytes = shl i64 %slot_elems, 2
  %heap_buf = call ptr @lml_alloc_zero(i64 %h_bytes)
  %h_null = icmp eq ptr %heap_buf, null
  br i1 %h_null, label %alloc_failed, label %prep_loop
alloc_failed:
  %failed = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 31
  store atomic i32 1, ptr %failed release, align 4
  ret void

prep_loop:
  %scratch = phi ptr [ %pool_slot, %from_pool ], [ %heap_buf, %alloc_heap ]
  %is_heap = phi i1 [ false, %from_pool ], [ true, %alloc_heap ]
  %pl2 = shl i64 %pad_len, 1
  %pl3 = add i64 %pl2, %pad_len
  %pY = getelementptr float, ptr %scratch, i64 0
  %pCx = getelementptr float, ptr %scratch, i64 %pad_len
  %pCz = getelementptr float, ptr %scratch, i64 %pl2
  %pGr = getelementptr float, ptr %scratch, i64 %pl3

  %ref_off = mul i64 %plane_elems, 7
  %ref_base = getelementptr float, ptr %slab, i64 %ref_off
  %w3 = mul i64 %w64, 3
  br label %yloop

yloop:
  %y = phi i64 [ %y0, %prep_loop ], [ %y_n, %ybody ]
  %ydone = icmp sge i64 %y, %y1
  br i1 %ydone, label %cleanup, label %ybody

ybody:
  %rgb_off = mul i64 %y, %w3
  %row_off = mul i64 %y, %row_stride
  %tr_row = getelementptr float, ptr %test_rgb, i64 %rgb_off
  %rr_row = getelementptr float, ptr %ref_rgb, i64 %rgb_off
  call void @flip_row_pass1(ptr %tr_row, i32 %w, i32 %max_r, ptr %pY, ptr %pCx, ptr %pCz, ptr %pGr, ptr %vctx, i64 %row_off, ptr %slab, i64 %plane_elems)
  call void @flip_row_pass1(ptr %rr_row, i32 %w, i32 %max_r, ptr %pY, ptr %pCx, ptr %pCz, ptr %pGr, ptr %vctx, i64 %row_off, ptr %ref_base, i64 %plane_elems)
  %y_n = add i64 %y, 1
  br label %yloop

cleanup:
  br i1 %is_heap, label %do_free, label %done
do_free:
  call void @lml_free(ptr %scratch)
  br label %done
done:
  ret void
}

; ============================================================================
; Pass 2: Fused Vertical SIMD Convolutions + HuntLab + FeatureMag + Combine
; ============================================================================

define internal <8 x float> @conv_v_even8(ptr captures(none) %plane, i64 %y0_off, ptr captures(none) %yLo, ptr captures(none) %yHi, i64 %x, ptr captures(none) %kern, i32 %rad) nounwind memory(read) inlinehint {
entry:
  %k0 = load float, ptr %kern, align 4
  %vk0 = call <8 x float> @splat8(float %k0)
  %o0 = add i64 %y0_off, %x
  %p0 = getelementptr float, ptr %plane, i64 %o0
  %v0 = load <8 x float>, ptr %p0, align 16
  %acc_i = fmul <8 x float> %v0, %vk0
  %has_d = icmp sgt i32 %rad, 0
  br i1 %has_d, label %dloop, label %ret_i

ret_i:
  ret <8 x float> %acc_i

dloop:
  %d = phi i64 [ 1, %entry ], [ %dn, %dloop ]
  %acc = phi <8 x float> [ %acc_i, %entry ], [ %acc_n, %dloop ]
  %r64 = sext i32 %rad to i64
  %lo_p = getelementptr i64, ptr %yLo, i64 %d
  %hi_p = getelementptr i64, ptr %yHi, i64 %d
  %lo_off = load i64, ptr %lo_p, align 8
  %hi_off = load i64, ptr %hi_p, align 8
  %olo = add i64 %lo_off, %x
  %ohi = add i64 %hi_off, %x
  %plo = getelementptr float, ptr %plane, i64 %olo
  %phi_p = getelementptr float, ptr %plane, i64 %ohi
  %vlo = load <8 x float>, ptr %plo, align 16
  %vhi = load <8 x float>, ptr %phi_p, align 16
  %vsum = fadd <8 x float> %vlo, %vhi
  %kp = getelementptr float, ptr %kern, i64 %d
  %kd = load float, ptr %kp, align 4
  %vk = call <8 x float> @splat8(float %kd)
  %acc_n = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %vsum, <8 x float> %vk, <8 x float> %acc)
  %dn = add i64 %d, 1
  %more = icmp sle i64 %dn, %r64
  br i1 %more, label %dloop, label %ret_f

ret_f:
  ret <8 x float> %acc_n
}

; Fused vertical feature convolutions + magnitude:
;   eX = V_even(heX, kG), pX = V_even(hpX, kG)
;   eY = V_odd(hg0, kE),  pY = V_even(hg0, kP)
;   returns { sqrt(eX^2 + eY^2), sqrt(pX^2 + pY^2) }
define internal %struct.Vec8x2 @conv_v_feat_mag8(ptr captures(none) %p_eX, ptr captures(none) %p_pX, ptr captures(none) %p_g0, i64 %y0_off, ptr captures(none) %yLo, ptr captures(none) %yHi, i64 %x, ptr captures(none) %kG, ptr captures(none) %kE, ptr captures(none) %kP, i32 %rad) nounwind memory(read) inlinehint {
entry:
  %kg0 = load float, ptr %kG, align 4
  %kp0 = load float, ptr %kP, align 4
  %vkg0 = call <8 x float> @splat8(float %kg0)
  %vkp0 = call <8 x float> @splat8(float %kp0)
  %o0 = add i64 %y0_off, %x
  %pe0 = getelementptr float, ptr %p_eX, i64 %o0
  %pp0 = getelementptr float, ptr %p_pX, i64 %o0
  %pg0 = getelementptr float, ptr %p_g0, i64 %o0
  %ve0 = load <8 x float>, ptr %pe0, align 16
  %vp0 = load <8 x float>, ptr %pp0, align 16
  %vg0 = load <8 x float>, ptr %pg0, align 16
  %ex_i = fmul <8 x float> %ve0, %vkg0
  %px_i = fmul <8 x float> %vp0, %vkg0
  %py_i = fmul <8 x float> %vg0, %vkp0
  %has_d = icmp sgt i32 %rad, 0
  br i1 %has_d, label %dloop, label %mag

dloop:
  %d = phi i64 [ 1, %entry ], [ %dn, %dloop ]
  %ex = phi <8 x float> [ %ex_i, %entry ], [ %ex_n, %dloop ]
  %px = phi <8 x float> [ %px_i, %entry ], [ %px_n, %dloop ]
  %ey = phi <8 x float> [ zeroinitializer, %entry ], [ %ey_n, %dloop ]
  %py = phi <8 x float> [ %py_i, %entry ], [ %py_n, %dloop ]
  %r64 = sext i32 %rad to i64

  %lo_p = getelementptr i64, ptr %yLo, i64 %d
  %hi_p = getelementptr i64, ptr %yHi, i64 %d
  %lo_off = load i64, ptr %lo_p, align 8
  %hi_off = load i64, ptr %hi_p, align 8
  %olo = add i64 %lo_off, %x
  %ohi = add i64 %hi_off, %x

  %kg_p = getelementptr float, ptr %kG, i64 %d
  %ke_p = getelementptr float, ptr %kE, i64 %d
  %kp_p = getelementptr float, ptr %kP, i64 %d
  %kg_v = load float, ptr %kg_p, align 4
  %ke_v = load float, ptr %ke_p, align 4
  %kp_v = load float, ptr %kp_p, align 4
  %skg = call <8 x float> @splat8(float %kg_v)
  %ske = call <8 x float> @splat8(float %ke_v)
  %skp = call <8 x float> @splat8(float %kp_v)

  %p_ex_lo = getelementptr float, ptr %p_eX, i64 %olo
  %p_ex_hi = getelementptr float, ptr %p_eX, i64 %ohi
  %vex_lo = load <8 x float>, ptr %p_ex_lo, align 16
  %vex_hi = load <8 x float>, ptr %p_ex_hi, align 16
  %s_ex = fadd <8 x float> %vex_lo, %vex_hi
  %ex_n = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %s_ex, <8 x float> %skg, <8 x float> %ex)

  %p_px_lo = getelementptr float, ptr %p_pX, i64 %olo
  %p_px_hi = getelementptr float, ptr %p_pX, i64 %ohi
  %vpx_lo = load <8 x float>, ptr %p_px_lo, align 16
  %vpx_hi = load <8 x float>, ptr %p_px_hi, align 16
  %s_px = fadd <8 x float> %vpx_lo, %vpx_hi
  %px_n = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %s_px, <8 x float> %skg, <8 x float> %px)

  %p_g_lo = getelementptr float, ptr %p_g0, i64 %olo
  %p_g_hi = getelementptr float, ptr %p_g0, i64 %ohi
  %vg_lo = load <8 x float>, ptr %p_g_lo, align 16
  %vg_hi = load <8 x float>, ptr %p_g_hi, align 16
  %d_g = fsub <8 x float> %vg_hi, %vg_lo
  %s_g = fadd <8 x float> %vg_hi, %vg_lo
  %ey_n = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %d_g, <8 x float> %ske, <8 x float> %ey)
  %py_n = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %s_g, <8 x float> %skp, <8 x float> %py)

  %dn = add i64 %d, 1
  %more = icmp sle i64 %dn, %r64
  br i1 %more, label %dloop, label %mag

mag:
  %ex_f = phi <8 x float> [ %ex_i, %entry ], [ %ex_n, %dloop ]
  %px_f = phi <8 x float> [ %px_i, %entry ], [ %px_n, %dloop ]
  %ey_f = phi <8 x float> [ zeroinitializer, %entry ], [ %ey_n, %dloop ]
  %py_f = phi <8 x float> [ %py_i, %entry ], [ %py_n, %dloop ]

  %ex2 = fmul <8 x float> %ex_f, %ex_f
  %e2 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %ey_f, <8 x float> %ey_f, <8 x float> %ex2)
  %emag = call <8 x float> @llvm.sqrt.v8f32(<8 x float> %e2)

  %px2 = fmul <8 x float> %px_f, %px_f
  %p2 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %py_f, <8 x float> %py_f, <8 x float> %px2)
  %pmag = call <8 x float> @llvm.sqrt.v8f32(<8 x float> %p2)

  %r0 = insertvalue %struct.Vec8x2 poison, <8 x float> %emag, 0
  %r1 = insertvalue %struct.Vec8x2 %r0, <8 x float> %pmag, 1
  ret %struct.Vec8x2 %r1
}

; Sum all 8 lanes of <8 x float> in double precision
define internal double @sum8_f64(<8 x float> %v) nounwind memory(none) alwaysinline {
entry:
  %v0 = extractelement <8 x float> %v, i32 0
  %v1 = extractelement <8 x float> %v, i32 1
  %v2 = extractelement <8 x float> %v, i32 2
  %v3 = extractelement <8 x float> %v, i32 3
  %v4 = extractelement <8 x float> %v, i32 4
  %v5 = extractelement <8 x float> %v, i32 5
  %v6 = extractelement <8 x float> %v, i32 6
  %v7 = extractelement <8 x float> %v, i32 7
  %d0 = fpext float %v0 to double
  %d1 = fpext float %v1 to double
  %d2 = fpext float %v2 to double
  %d3 = fpext float %v3 to double
  %d4 = fpext float %v4 to double
  %d5 = fpext float %v5 to double
  %d6 = fpext float %v6 to double
  %d7 = fpext float %v7 to double
  %s01 = fadd double %d0, %d1
  %s23 = fadd double %d2, %d3
  %s45 = fadd double %d4, %d5
  %s67 = fadd double %d6, %d7
  %s03 = fadd double %s01, %s23
  %s47 = fadd double %s45, %s67
  %stot = fadd double %s03, %s47
  ret double %stot
}

define internal void @flip_pass2_worker(i64 %y0, i64 %y1, i32 %tid, ptr captures(none) %vctx) nounwind {
entry:
  ; Keep stack frame < 2.5 KiB total (well below 4 KiB Windows __chkstk threshold)
  %stk_lo = alloca [128 x i64], align 32
  %stk_hi = alloca [128 x i64], align 32
  %tail_buf = alloca [8 x float], align 32

  %p_out = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 2
  %p_slab = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 3
  %p_str = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 4
  %p_pe = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 5
  %p_w = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 6
  %p_h = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 7
  %p_kY = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 8
  %p_kCx = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 9
  %p_kCz1 = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 10
  %p_kCz2 = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 11
  %p_rY = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 12
  %p_rCx = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 13
  %p_rCz1 = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 14
  %p_rCz2 = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 15
  %p_kG = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 16
  %p_kE = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 17
  %p_kP = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 18
  %p_rF = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 19
  %p_mr = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 20
  %p_a1 = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 21
  %p_a2 = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 22
  %p_pcc = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 24
  %p_sl = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 25
  %p_sh = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 26
  %p_rsum = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 27

  %out_map = load ptr, ptr %p_out, align 8
  %slab = load ptr, ptr %p_slab, align 8
  %row_stride = load i64, ptr %p_str, align 8
  %pe = load i64, ptr %p_pe, align 8
  %w = load i32, ptr %p_w, align 4
  %h = load i32, ptr %p_h, align 4
  %kY = load ptr, ptr %p_kY, align 8
  %kCx = load ptr, ptr %p_kCx, align 8
  %kCz1 = load ptr, ptr %p_kCz1, align 8
  %kCz2 = load ptr, ptr %p_kCz2, align 8
  %rY = load i32, ptr %p_rY, align 4
  %rCx = load i32, ptr %p_rCx, align 4
  %rCz1 = load i32, ptr %p_rCz1, align 4
  %rCz2 = load i32, ptr %p_rCz2, align 4
  %kG = load ptr, ptr %p_kG, align 8
  %kE = load ptr, ptr %p_kE, align 8
  %kP = load ptr, ptr %p_kP, align 8
  %rF = load i32, ptr %p_rF, align 4
  %max_r = load i32, ptr %p_mr, align 4
  %alpha1 = load float, ptr %p_a1, align 4
  %alpha2 = load float, ptr %p_a2, align 4
  %pccmax = load float, ptr %p_pcc, align 4
  %scaleLow = load float, ptr %p_sl, align 4
  %scaleHigh = load float, ptr %p_sh, align 4
  %row_sums = load ptr, ptr %p_rsum, align 8
  %want_map = icmp ne ptr %out_map, null
  %want_sum = icmp ne ptr %row_sums, null

  %valpha1 = call <8 x float> @splat8(float %alpha1)
  %valpha2 = call <8 x float> @splat8(float %alpha2)
  %vpcc = call <8 x float> @splat8(float %pccmax)
  %vsl = call <8 x float> @splat8(float %scaleLow)
  %vsh = call <8 x float> @splat8(float %scaleHigh)
  %vgpt = call <8 x float> @splat8(float 0x3FEE666660000000) ; 0.95
  %v07 = call <8 x float> @splat8(float 0x3FE6666660000000) ; 0.7
  %vInvSq2 = call <8 x float> @splat8(float 0x3FE6A09E60000000)
  %vOne = call <8 x float> @splat8(float 1.0)

  ; Plane base pointers (0..6 test, 7..13 ref)
  %pe2 = shl i64 %pe, 1
  %pe3 = add i64 %pe2, %pe
  %pe4 = shl i64 %pe, 2
  %pe5 = add i64 %pe4, %pe
  %pe6 = add i64 %pe4, %pe2
  %pe7 = add i64 %pe4, %pe3
  %pe8 = shl i64 %pe, 3
  %pe9 = add i64 %pe8, %pe
  %pe10 = add i64 %pe8, %pe2
  %pe11 = add i64 %pe8, %pe3
  %pe12 = add i64 %pe8, %pe4
  %pe13 = add i64 %pe8, %pe5

  %t_hY = getelementptr float, ptr %slab, i64 0
  %t_hCx = getelementptr float, ptr %slab, i64 %pe
  %t_hCz1 = getelementptr float, ptr %slab, i64 %pe2
  %t_hCz2 = getelementptr float, ptr %slab, i64 %pe3
  %t_heX = getelementptr float, ptr %slab, i64 %pe4
  %t_hpX = getelementptr float, ptr %slab, i64 %pe5
  %t_hg0 = getelementptr float, ptr %slab, i64 %pe6

  %r_hY = getelementptr float, ptr %slab, i64 %pe7
  %r_hCx = getelementptr float, ptr %slab, i64 %pe8
  %r_hCz1 = getelementptr float, ptr %slab, i64 %pe9
  %r_hCz2 = getelementptr float, ptr %slab, i64 %pe10
  %r_heX = getelementptr float, ptr %slab, i64 %pe11
  %r_hpX = getelementptr float, ptr %slab, i64 %pe12
  %r_hg0 = getelementptr float, ptr %slab, i64 %pe13

  %w64 = sext i32 %w to i64
  %hm1 = sub i32 %h, 1
  %hm1_64 = sext i32 %hm1 to i64
  %mr64 = sext i32 %max_r to i64
  %mr_p1 = add i64 %mr64, 1
  %use_stk = icmp sle i64 %mr_p1, 128
  br i1 %use_stk, label %prep_y, label %alloc_offs

alloc_offs:
  %ob = shl i64 %mr_p1, 4 ; 2 * (max_r+1) * 8 bytes
  %h_offs = call ptr @lml_alloc_zero(i64 %ob)
  %ho_null = icmp eq ptr %h_offs, null
  br i1 %ho_null, label %alloc_failed, label %prep_y
alloc_failed:
  %failed = getelementptr %struct.FlipCtx, ptr %vctx, i64 0, i32 31
  store atomic i32 1, ptr %failed release, align 4
  ret void

prep_y:
  %yLo = phi ptr [ %stk_lo, %entry ], [ %h_offs, %alloc_offs ]
  %yHi_h = getelementptr i64, ptr %yLo, i64 %mr_p1
  %yHi = select i1 %use_stk, ptr %stk_hi, ptr %yHi_h
  br label %yloop

yloop:
  %y = phi i64 [ %y0, %prep_y ], [ %y_n, %ynext ]
  %ydone = icmp sge i64 %y, %y1
  br i1 %ydone, label %cleanup, label %fill_yoffs

fill_yoffs:
  %y0_off = mul i64 %y, %row_stride
  br label %yoff_loop

yoff_loop:
  %d = phi i64 [ 0, %fill_yoffs ], [ %dn, %yoff_loop ]
  %yl0 = sub i64 %y, %d
  %yl_lt = icmp slt i64 %yl0, 0
  %yl = select i1 %yl_lt, i64 0, i64 %yl0
  %yh0 = add i64 %y, %d
  %yh_gt = icmp sgt i64 %yh0, %hm1_64
  %yh = select i1 %yh_gt, i64 %hm1_64, i64 %yh0
  %ylo_off = mul i64 %yl, %row_stride
  %yhi_off = mul i64 %yh, %row_stride
  %pl = getelementptr i64, ptr %yLo, i64 %d
  %ph = getelementptr i64, ptr %yHi, i64 %d
  store i64 %ylo_off, ptr %pl, align 8
  store i64 %yhi_off, ptr %ph, align 8
  %dn = add i64 %d, 1
  %dmore = icmp sle i64 %dn, %mr64
  br i1 %dmore, label %yoff_loop, label %xprep

xprep:
  %out_row_off = mul i64 %y, %w64
  %out_row = getelementptr float, ptr %out_map, i64 %out_row_off
  br label %xloop

xloop:
  %x = phi i64 [ 0, %xprep ], [ %xn, %xnext ]
  %racc = phi double [ 0.0, %xprep ], [ %racc_n, %xnext ]
  %xdone = icmp sge i64 %x, %w64
  br i1 %xdone, label %y_store_sum, label %xbody

xbody:
  ; Test vertical CSF + HuntLab
  %tY = call <8 x float> @conv_v_even8(ptr %t_hY, i64 %y0_off, ptr %yLo, ptr %yHi, i64 %x, ptr %kY, i32 %rY)
  %tCx = call <8 x float> @conv_v_even8(ptr %t_hCx, i64 %y0_off, ptr %yLo, ptr %yHi, i64 %x, ptr %kCx, i32 %rCx)
  %tCz1 = call <8 x float> @conv_v_even8(ptr %t_hCz1, i64 %y0_off, ptr %yLo, ptr %yHi, i64 %x, ptr %kCz1, i32 %rCz1)
  %tCz2 = call <8 x float> @conv_v_even8(ptr %t_hCz2, i64 %y0_off, ptr %yLo, ptr %yHi, i64 %x, ptr %kCz2, i32 %rCz2)
  %tCz_a = fmul <8 x float> %tCz2, %valpha2
  %tCz = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %tCz1, <8 x float> %valpha1, <8 x float> %tCz_a)
  %tLab = call %struct.Vec8x3 @flip_ycxcz_to_hunt_lab8(<8 x float> %tY, <8 x float> %tCx, <8 x float> %tCz)
  %tL = extractvalue %struct.Vec8x3 %tLab, 0
  %ta = extractvalue %struct.Vec8x3 %tLab, 1
  %tb = extractvalue %struct.Vec8x3 %tLab, 2

  ; Ref vertical CSF + HuntLab
  %rY_v = call <8 x float> @conv_v_even8(ptr %r_hY, i64 %y0_off, ptr %yLo, ptr %yHi, i64 %x, ptr %kY, i32 %rY)
  %rCx_v = call <8 x float> @conv_v_even8(ptr %r_hCx, i64 %y0_off, ptr %yLo, ptr %yHi, i64 %x, ptr %kCx, i32 %rCx)
  %rCz1_v = call <8 x float> @conv_v_even8(ptr %r_hCz1, i64 %y0_off, ptr %yLo, ptr %yHi, i64 %x, ptr %kCz1, i32 %rCz1)
  %rCz2_v = call <8 x float> @conv_v_even8(ptr %r_hCz2, i64 %y0_off, ptr %yLo, ptr %yHi, i64 %x, ptr %kCz2, i32 %rCz2)
  %rCz_a = fmul <8 x float> %rCz2_v, %valpha2
  %rCz = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %rCz1_v, <8 x float> %valpha1, <8 x float> %rCz_a)
  %rLab = call %struct.Vec8x3 @flip_ycxcz_to_hunt_lab8(<8 x float> %rY_v, <8 x float> %rCx_v, <8 x float> %rCz)
  %rL = extractvalue %struct.Vec8x3 %rLab, 0
  %ra = extractvalue %struct.Vec8x3 %rLab, 1
  %rb = extractvalue %struct.Vec8x3 %rLab, 2

  ; HyAB + remap -> cdiff
  %dL0 = fsub <8 x float> %rL, %tL
  %dL = call <8 x float> @llvm.fabs.v8f32(<8 x float> %dL0)
  %da = fsub <8 x float> %ra, %ta
  %db = fsub <8 x float> %rb, %tb
  %da2 = fmul <8 x float> %da, %da
  %dab2 = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %db, <8 x float> %db, <8 x float> %da2)
  %dab = call <8 x float> @llvm.sqrt.v8f32(<8 x float> %dab2)
  %hyab = fadd <8 x float> %dL, %dab
  %err0 = call <8 x float> @flip_fast_pow8_pos(<8 x float> %hyab, <8 x float> %v07)
  %lt_pcc = fcmp olt <8 x float> %err0, %vpcc
  %cd_lo = fmul <8 x float> %err0, %vsl
  %esub = fsub <8 x float> %err0, %vpcc
  %cd_hi = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %esub, <8 x float> %vsh, <8 x float> %vgpt)
  %cdiff = select <8 x i1> %lt_pcc, <8 x float> %cd_lo, <8 x float> %cd_hi

  ; Test & Ref vertical features + magnitude
  %tF = call %struct.Vec8x2 @conv_v_feat_mag8(ptr %t_heX, ptr %t_hpX, ptr %t_hg0, i64 %y0_off, ptr %yLo, ptr %yHi, i64 %x, ptr %kG, ptr %kE, ptr %kP, i32 %rF)
  %tEm = extractvalue %struct.Vec8x2 %tF, 0
  %tPm = extractvalue %struct.Vec8x2 %tF, 1
  %rF_v = call %struct.Vec8x2 @conv_v_feat_mag8(ptr %r_heX, ptr %r_hpX, ptr %r_hg0, i64 %y0_off, ptr %yLo, ptr %yHi, i64 %x, ptr %kG, ptr %kE, ptr %kP, i32 %rF)
  %rEm = extractvalue %struct.Vec8x2 %rF_v, 0
  %rPm = extractvalue %struct.Vec8x2 %rF_v, 1

  %ed0 = fsub <8 x float> %rEm, %tEm
  %pd0 = fsub <8 x float> %rPm, %tPm
  %ed = call <8 x float> @llvm.fabs.v8f32(<8 x float> %ed0)
  %pd = call <8 x float> @llvm.fabs.v8f32(<8 x float> %pd0)
  %mep = call <8 x float> @vmax8(<8 x float> %ed, <8 x float> %pd)
  %nf = fmul <8 x float> %vInvSq2, %mep
  %fdiff = call <8 x float> @llvm.sqrt.v8f32(<8 x float> %nf)

  %exp = fsub <8 x float> %vOne, %fdiff
  %flip_v = call <8 x float> @flip_fast_pow8_pos(<8 x float> %cdiff, <8 x float> %exp)

  ; Store 8 floats (full vector or safe scalar tail) and/or accumulate row sum
  %x_end = add i64 %x, 8
  %full8 = icmp sle i64 %x_end, %w64
  br i1 %full8, label %full8_path, label %tail_path

full8_path:
  br i1 %want_map, label %store8, label %full8_sum_chk
store8:
  %op8 = getelementptr float, ptr %out_row, i64 %x
  store <8 x float> %flip_v, ptr %op8, align 4
  br label %full8_sum_chk
full8_sum_chk:
  br i1 %want_sum, label %full8_sum, label %xnext
full8_sum:
  %s8 = call double @sum8_f64(<8 x float> %flip_v)
  %racc_f8 = fadd double %racc, %s8
  br label %xnext

tail_path:
  store <8 x float> %flip_v, ptr %tail_buf, align 32
  %rem = sub i64 %w64, %x
  br label %tloop

tloop:
  %ti = phi i64 [ 0, %tail_path ], [ %ti1, %tloop_next ]
  %tacc = phi double [ %racc, %tail_path ], [ %tacc1, %tloop_next ]
  %tp = getelementptr float, ptr %tail_buf, i64 %ti
  %tv = load float, ptr %tp, align 4
  br i1 %want_map, label %tloop_st, label %tloop_acc
tloop_st:
  %ox = add i64 %x, %ti
  %op1 = getelementptr float, ptr %out_row, i64 %ox
  store float %tv, ptr %op1, align 4
  br label %tloop_acc
tloop_acc:
  %tvd = fpext float %tv to double
  %tacc1 = fadd double %tacc, %tvd
  br label %tloop_next
tloop_next:
  %ti1 = add i64 %ti, 1
  %tmore = icmp slt i64 %ti1, %rem
  br i1 %tmore, label %tloop, label %xnext

xnext:
  %racc_n = phi double [ %racc, %full8_sum_chk ], [ %racc_f8, %full8_sum ], [ %tacc1, %tloop_next ]
  %xn = add i64 %x, 8
  br label %xloop

y_store_sum:
  br i1 %want_sum, label %do_rsum, label %ynext
do_rsum:
  %rsp = getelementptr double, ptr %row_sums, i64 %y
  store double %racc, ptr %rsp, align 8
  br label %ynext

ynext:
  %y_n = add i64 %y, 1
  br label %yloop

cleanup:
  br i1 %use_stk, label %done, label %do_free
do_free:
  call void @lml_free(ptr %yLo)
  br label %done
done:
  ret void
}

; Trim trailing near-zero half-kernel taps (< 1e-9)
define internal i32 @flip_trim_rad(ptr captures(none) %k, i32 %r_in) nounwind memory(read) {
entry:
  br label %loop
loop:
  %r = phi i32 [ %r_in, %entry ], [ %rm1, %dec ]
  %gt0 = icmp sgt i32 %r, 0
  br i1 %gt0, label %chk, label %ret_r
chk:
  %r64 = sext i32 %r to i64
  %kp = getelementptr float, ptr %k, i64 %r64
  %kv = load float, ptr %kp, align 4
  %ka = call float @llvm.fabs.f32(float %kv)
  %tiny = fcmp olt float %ka, 0x3E112E0BE0000000 ; 1e-9
  br i1 %tiny, label %dec, label %ret_r
dec:
  %rm1 = sub i32 %r, 1
  br label %loop
ret_r:
  ret i32 %r
}

; ============================================================================
; Public Entry: NVIDIA FLIP Perceptual Error
; ============================================================================
; ref_rgb, tst_rgb: w*h*3 float sRGB arrays in [0, 1].
; ppd: pixels per degree (<= 0 or non-finite uses NVIDIA/pbrt-v4 default 67.0206).
; out_map: optional w*h float per-pixel FLIP map (may be null).
; out_mean: optional float* mean FLIP score (may be null).
; Returns 1 on success, 0 on invalid arguments or OOM.

; API: Compare equally sized interleaved RGB arrays using pixels per degree, not DPI. Supply error-map and scalar mean storage; check status.
define dso_local i32 @lml_flip_compute(ptr %ref_rgb, ptr %tst_rgb, i32 %w, i32 %h, float %ppd, ptr %out_map, ptr %out_mean) nounwind {
entry:
  %ctx = alloca %struct.FlipCtx, align 8

  %bad_ref = icmp eq ptr %ref_rgb, null
  %bad_tst = icmp eq ptr %tst_rgb, null
  %bad_w = icmp sle i32 %w, 0
  %bad_h = icmp sle i32 %h, 0
  %b0 = or i1 %bad_ref, %bad_tst
  %b1 = or i1 %bad_w, %bad_h
  %bad_in = or i1 %b0, %b1
  br i1 %bad_in, label %ret_fail, label %chk_any_out

chk_any_out:
  %no_map = icmp eq ptr %out_map, null
  %no_mean = icmp eq ptr %out_mean, null
  %no_out = and i1 %no_map, %no_mean
  br i1 %no_out, label %ret_noop, label %start

ret_noop:
  ret i32 1

start:
  ; Default PPD: 0.7 * (3840.0 / 0.7) * (PI / 180.0); reject NaN/Inf/<=0 ppd
  %ppd_gt0 = fcmp ogt float %ppd, 0.0
  %ppd_fin = fcmp olt float %ppd, 0x7FF0000000000000
  %use_in = and i1 %ppd_gt0, %ppd_fin
  %res_div = fdiv float 3840.0, 0x3FE6666660000000
  %d_mul = fmul float 0x3FE6666660000000, %res_div
  %def_ppd = fmul float %d_mul, 0x3F91DF46A0000000
  %ppd_v = select i1 %use_in, float %ppd, float %def_ppd

  ; Padded 32B-aligned row_stride and 64B-aligned plane_elems with overflow guards
  %w64 = sext i32 %w to i64
  %h64 = sext i32 %h to i64
  %w_p7 = add i64 %w64, 7
  %row_stride = and i64 %w_p7, -8
  %pe_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %row_stride, i64 %h64)
  %pe_raw = extractvalue { i64, i1 } %pe_ov, 0
  %pe_bad = extractvalue { i64, i1 } %pe_ov, 1
  %pe_p15 = add i64 %pe_raw, 15
  %plane_elems = and i64 %pe_p15, -16
  %pe_wrap = icmp ult i64 %plane_elems, %pe_raw
  %sb_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %plane_elems, i64 56) ; 14 planes * 4 bytes
  %slab_bytes = extractvalue { i64, i1 } %sb_ov, 0
  %sb_bad = extractvalue { i64, i1 } %sb_ov, 1
  %ov0 = or i1 %pe_bad, %pe_wrap
  %ov_all = or i1 %ov0, %sb_bad
  br i1 %ov_all, label %ret_fail, label %comp_radii

ret_fail:
  %has_om_f = icmp ne ptr %out_mean, null
  br i1 %has_om_f, label %st_om_f, label %ret0
st_om_f:
  store float 0.0, ptr %out_mean, align 4
  br label %ret0
ret0:
  ret i32 0

comp_radii:
  ; CSF radius
  %deltaX = fdiv float 1.0, %ppd_v
  %max_s_div = fdiv float 0x3FA47AE140000000, 0x4033BD3CC0000000 ; 0.04 / (2*pi^2)
  %max_s_sq = call float @llvm.sqrt.f32(float %max_s_div)
  %r_f0 = fmul float 3.0, %max_s_sq
  %r_f1 = fmul float %r_f0, %ppd_v
  %r_f2 = call float @lml_ceilf(float %r_f1)
  %rf_ge0 = fcmp oge float %r_f2, 0.0
  %rf_le = fcmp ole float %r_f2, 1000000.0
  %rf_ok = and i1 %rf_ge0, %rf_le

  ; Feature radius
  %sd0 = fmul float 0.5, 0x3FB4FDF3C0000000 ; 0.5 * 0.082
  %stdDev = fmul float %sd0, %ppd_v
  %sd2 = fmul float %stdDev, %stdDev
  %two_sd2 = fmul float 2.0, %sd2
  %fr0 = fmul float 3.0, %stdDev
  %fr1 = call float @lml_ceilf(float %fr0)
  %fr_ge0 = fcmp oge float %fr1, 0.0
  %fr_le = fcmp ole float %fr1, 1000000.0
  %fr_ok = and i1 %fr_ge0, %fr_le

  ; Positive finite spacing and variance are required by both kernels.
  %dx_ok = call i1 @llvm.is.fpclass.f32(float %deltaX, i32 384)
  %sd_ok = call i1 @llvm.is.fpclass.f32(float %sd2, i32 384)
  %params_ok = and i1 %dx_ok, %sd_ok
  %radii_ok = and i1 %rf_ok, %fr_ok
  %rad_ok = and i1 %params_ok, %radii_ok
  br i1 %rad_ok, label %alloc_all, label %ret_fail

alloc_all:
  %csf_rad = fptosi float %r_f2 to i32
  %feat_rad = fptosi float %fr1 to i32
  %csf_gt = icmp sgt i32 %csf_rad, %feat_rad
  %max_r = select i1 %csf_gt, i32 %csf_rad, i32 %feat_rad

  %slab = call ptr @lml_alloc_zero(i64 %slab_bytes)
  %mr_p1 = add i32 %max_r, 1
  %mr_p1_64 = sext i32 %mr_p1 to i64
  %k_bytes = mul i64 %mr_p1_64, 28 ; 7 half-kernel arrays * 4 bytes
  %k_slab = call ptr @lml_alloc_zero(i64 %k_bytes)

  ; Preallocate per-thread Pass-1 scratch pool (avoids >4KiB stack frames on Windows!)
  %mr64_p = sext i32 %max_r to i64
  %mr2_p = shl i64 %mr64_p, 1
  %pl0 = add i64 %w64, %mr2_p
  %pad_len = add i64 %pl0, 24
  %slot_elems = shl i64 %pad_len, 2
  %nt_raw = call i32 @lml_imgproc_num_threads()
  %nt_hi = icmp sgt i32 %nt_raw, 256
  %n_slots = select i1 %nt_hi, i32 256, i32 %nt_raw
  %ns64 = zext i32 %n_slots to i64
  %p1_tot_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %ns64, i64 %slot_elems)
  %p1_tot = extractvalue { i64, i1 } %p1_tot_ov, 0
  %p1_ov0 = extractvalue { i64, i1 } %p1_tot_ov, 1
  %p1_b_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %p1_tot, i64 4)
  %p1_bytes = extractvalue { i64, i1 } %p1_b_ov, 0
  %p1_ov1 = extractvalue { i64, i1 } %p1_b_ov, 1
  %p1_ov = or i1 %p1_ov0, %p1_ov1
  %p1_alloc_sz = select i1 %p1_ov, i64 0, i64 %p1_bytes
  %p1_pool = call ptr @lml_alloc_zero(i64 %p1_alloc_sz)

  ; Optional row_sums buffer for deterministic double-precision mean
  %want_mean = icmp ne ptr %out_mean, null
  br i1 %want_mean, label %alloc_rsums, label %chk_allocs

alloc_rsums:
  %rs_bytes = shl i64 %h64, 3
  %rsums_alloc = call ptr @lml_alloc_zero(i64 %rs_bytes)
  br label %chk_allocs

chk_allocs:
  %row_sums = phi ptr [ null, %alloc_all ], [ %rsums_alloc, %alloc_rsums ]
  %sn = icmp eq ptr %slab, null
  %kn = icmp eq ptr %k_slab, null
  %rn0 = icmp eq ptr %row_sums, null
  %rn = and i1 %want_mean, %rn0
  %a0 = or i1 %sn, %kn
  %any_n = or i1 %a0, %rn
  br i1 %any_n, label %fail_free, label %build_csf_k

fail_free:
  call void @lml_free(ptr %slab)
  call void @lml_free(ptr %k_slab)
  call void @lml_free(ptr %p1_pool)
  call void @lml_free(ptr %row_sums)
  br label %ret_fail

build_csf_k:
  %kY = getelementptr float, ptr %k_slab, i64 0
  %kCx = getelementptr float, ptr %k_slab, i64 %mr_p1_64
  %m2 = shl i64 %mr_p1_64, 1
  %m3 = add i64 %m2, %mr_p1_64
  %m4 = shl i64 %mr_p1_64, 2
  %m5 = add i64 %m4, %mr_p1_64
  %m6 = add i64 %m4, %m2
  %kCz1 = getelementptr float, ptr %k_slab, i64 %m2
  %kCz2 = getelementptr float, ptr %k_slab, i64 %m3
  %kGauss = getelementptr float, ptr %k_slab, i64 %m4
  %kEdge = getelementptr float, ptr %k_slab, i64 %m5
  %kPoint = getelementptr float, ptr %k_slab, i64 %m6
  br label %csf_kloop

csf_kloop:
  %cd = phi i32 [ 0, %build_csf_k ], [ %cd1, %csf_kloop ]
  %sY = phi float [ 0.0, %build_csf_k ], [ %sY1, %csf_kloop ]
  %sCx = phi float [ 0.0, %build_csf_k ], [ %sCx1, %csf_kloop ]
  %sCz1 = phi float [ 0.0, %build_csf_k ], [ %sCz1_1, %csf_kloop ]
  %sCz2 = phi float [ 0.0, %build_csf_k ], [ %sCz2_1, %csf_kloop ]

  %cdf = sitofp i32 %cd to float
  %ix = fmul float %cdf, %deltaX
  %ix2 = fmul float %ix, %ix
  %npi2x2 = fmul float 0xC023BD3CC0000000, %ix2 ; -pi^2 * x^2
  %eY_a = fdiv float %npi2x2, 0x3F73404EA0000000
  %eCx_a = fdiv float %npi2x2, 0x3F75B573E0000000
  %eCz1_a = fdiv float %npi2x2, 0x3FA47AE140000000
  %eCz2_a = fdiv float %npi2x2, 0x3F999999A0000000
  %gY = call float @lml_expf(float %eY_a)
  %gCx = call float @lml_expf(float %eCx_a)
  %gCz1 = call float @lml_expf(float %eCz1_a)
  %gCz2 = call float @lml_expf(float %eCz2_a)

  %cd64 = sext i32 %cd to i64
  %pkY = getelementptr float, ptr %kY, i64 %cd64
  %pkCx = getelementptr float, ptr %kCx, i64 %cd64
  %pkCz1 = getelementptr float, ptr %kCz1, i64 %cd64
  %pkCz2 = getelementptr float, ptr %kCz2, i64 %cd64
  store float %gY, ptr %pkY, align 4
  store float %gCx, ptr %pkCx, align 4
  store float %gCz1, ptr %pkCz1, align 4
  store float %gCz2, ptr %pkCz2, align 4

  %is_z = icmp eq i32 %cd, 0
  %mult = select i1 %is_z, float 1.0, float 2.0
  %sY1 = call float @llvm.fmuladd.f32(float %mult, float %gY, float %sY)
  %sCx1 = call float @llvm.fmuladd.f32(float %mult, float %gCx, float %sCx)
  %sCz1_1 = call float @llvm.fmuladd.f32(float %mult, float %gCz1, float %sCz1)
  %sCz2_1 = call float @llvm.fmuladd.f32(float %mult, float %gCz2, float %sCz2)

  %cd1 = add i32 %cd, 1
  %cmore = icmp sle i32 %cd1, %csf_rad
  br i1 %cmore, label %csf_kloop, label %csf_norm_prep

csf_norm_prep:
  %inv_sY = fdiv float 1.0, %sY1
  %inv_sCx = fdiv float 1.0, %sCx1
  %inv_sCz1 = fdiv float 1.0, %sCz1_1
  %inv_sCz2 = fdiv float 1.0, %sCz2_1

  %pi_b1z = fdiv float 0x400921FB60000000, 0x3FA47AE140000000
  %sq_b1z = call float @llvm.sqrt.f32(float %pi_b1z)
  %w1z0 = fmul float 0x40410CCCC0000000, %sq_b1z
  %sCz1_sq = fmul float %sCz1_1, %sCz1_1
  %C1 = fmul float %w1z0, %sCz1_sq

  %pi_b2z = fdiv float 0x400921FB60000000, 0x3F999999A0000000
  %sq_b2z = call float @llvm.sqrt.f32(float %pi_b2z)
  %w2z0 = fmul float 13.5, %sq_b2z
  %sCz2_sq = fmul float %sCz2_1, %sCz2_1
  %C2 = fmul float %w2z0, %sCz2_sq
  %Ctot = fadd float %C1, %C2
  %alpha1 = fdiv float %C1, %Ctot
  %alpha2 = fdiv float %C2, %Ctot
  br label %csf_norm

csf_norm:
  %cn = phi i32 [ 0, %csf_norm_prep ], [ %cn1, %csf_norm ]
  %cn64 = sext i32 %cn to i64
  %nY = getelementptr float, ptr %kY, i64 %cn64
  %nCx = getelementptr float, ptr %kCx, i64 %cn64
  %nCz1 = getelementptr float, ptr %kCz1, i64 %cn64
  %nCz2 = getelementptr float, ptr %kCz2, i64 %cn64
  %vY0 = load float, ptr %nY, align 4
  %vCx0 = load float, ptr %nCx, align 4
  %vCz10 = load float, ptr %nCz1, align 4
  %vCz20 = load float, ptr %nCz2, align 4
  %vY1 = fmul float %vY0, %inv_sY
  %vCx1 = fmul float %vCx0, %inv_sCx
  %vCz11 = fmul float %vCz10, %inv_sCz1
  %vCz21 = fmul float %vCz20, %inv_sCz2
  store float %vY1, ptr %nY, align 4
  store float %vCx1, ptr %nCx, align 4
  store float %vCz11, ptr %nCz1, align 4
  store float %vCz21, ptr %nCz2, align 4
  %cn1 = add i32 %cn, 1
  %cnmore = icmp sle i32 %cn1, %csf_rad
  br i1 %cnmore, label %csf_norm, label %trim_csf

trim_csf:
  %rY = call i32 @flip_trim_rad(ptr %kY, i32 %csf_rad)
  %rCx = call i32 @flip_trim_rad(ptr %kCx, i32 %csf_rad)
  %rCz1 = call i32 @flip_trim_rad(ptr %kCz1, i32 %csf_rad)
  %rCz2 = call i32 @flip_trim_rad(ptr %kCz2, i32 %csf_rad)
  br label %feat_kloop

feat_kloop:
  %fd = phi i32 [ 0, %trim_csf ], [ %fd1, %feat_kloop ]
  %sumG = phi float [ 0.0, %trim_csf ], [ %sumG1, %feat_kloop ]
  %sumE = phi float [ 0.0, %trim_csf ], [ %sumE1, %feat_kloop ]
  %sumPp = phi float [ 0.0, %trim_csf ], [ %sumPp1, %feat_kloop ]
  %sumPn = phi float [ 0.0, %trim_csf ], [ %sumPn1, %feat_kloop ]

  %fdf = sitofp i32 %fd to float
  %fd2 = fmul float %fdf, %fdf
  %ga0 = fneg float %fd2
  %ga = fdiv float %ga0, %two_sd2
  %g0 = call float @lml_expf(float %ga)
  %nfdf = fneg float %fdf
  %ed = fmul float %nfdf, %g0 ; for +d: negative
  %pr0 = fdiv float %fd2, %sd2
  %pr1 = fsub float %pr0, 1.0
  %pt = fmul float %pr1, %g0

  %fd64 = sext i32 %fd to i64
  %pkG = getelementptr float, ptr %kGauss, i64 %fd64
  %pkE = getelementptr float, ptr %kEdge, i64 %fd64
  %pkP = getelementptr float, ptr %kPoint, i64 %fd64
  store float %g0, ptr %pkG, align 4
  store float %ed, ptr %pkE, align 4
  store float %pt, ptr %pkP, align 4

  %fz = icmp eq i32 %fd, 0
  %fmult = select i1 %fz, float 1.0, float 2.0
  %sumG1 = call float @llvm.fmuladd.f32(float %fmult, float %g0, float %sumG)
  %ed_abs = fmul float %fdf, %g0
  %sumE1 = fadd float %sumE, %ed_abs
  %pt_pos = fcmp ogt float %pt, 0.0
  %pt_m = fmul float %fmult, %pt
  %npt_m = fneg float %pt_m
  %pp_add = select i1 %pt_pos, float %pt_m, float 0.0
  %pn_add = select i1 %pt_pos, float 0.0, float %npt_m
  %sumPp1 = fadd float %sumPp, %pp_add
  %sumPn1 = fadd float %sumPn, %pn_add

  %fd1 = add i32 %fd, 1
  %fmore = icmp sle i32 %fd1, %feat_rad
  br i1 %fmore, label %feat_kloop, label %feat_norm

feat_norm:
  %fn = phi i32 [ 0, %feat_kloop ], [ %fn1, %feat_norm ]
  %fn64 = sext i32 %fn to i64
  %nG = getelementptr float, ptr %kGauss, i64 %fn64
  %nE = getelementptr float, ptr %kEdge, i64 %fn64
  %nP = getelementptr float, ptr %kPoint, i64 %fn64
  %g_v = load float, ptr %nG, align 4
  %e_v = load float, ptr %nE, align 4
  %p_v = load float, ptr %nP, align 4

  %g_ok = fcmp ogt float %sumG1, 0.0
  %g_n0 = fdiv float %g_v, %sumG1
  %g_n = select i1 %g_ok, float %g_n0, float 0.0

  %e_ok = fcmp ogt float %sumE1, 0.0
  %e_n0 = fdiv float %e_v, %sumE1
  %e_n = select i1 %e_ok, float %e_n0, float 0.0

  %p_gt0 = fcmp ogt float %p_v, 0.0
  %p_den = select i1 %p_gt0, float %sumPp1, float %sumPn1
  ; Disable both lobes together to keep the DC response zero.
  %pos_ok = call i1 @llvm.is.fpclass.f32(float %sumPp1, i32 384)
  %neg_ok = call i1 @llvm.is.fpclass.f32(float %sumPn1, i32 384)
  %p_ok = and i1 %pos_ok, %neg_ok
  %p_n0 = fdiv float %p_v, %p_den
  %p_n = select i1 %p_ok, float %p_n0, float 0.0

  store float %g_n, ptr %nG, align 4
  store float %e_n, ptr %nE, align 4
  store float %p_n, ptr %nP, align 4
  %fn1 = add i32 %fn, 1
  %fnmore = icmp sle i32 %fn1, %feat_rad
  br i1 %fnmore, label %feat_norm, label %setup_ctx

setup_ctx:
  ; Trim max effective feature radius across G/E/P
  %rG_t = call i32 @flip_trim_rad(ptr %kGauss, i32 %feat_rad)
  %rE_t = call i32 @flip_trim_rad(ptr %kEdge, i32 %feat_rad)
  %rP_t = call i32 @flip_trim_rad(ptr %kPoint, i32 %feat_rad)
  %gt_ge = icmp sgt i32 %rG_t, %rE_t
  %rF0 = select i1 %gt_ge, i32 %rG_t, i32 %rE_t
  %gt_fp = icmp sgt i32 %rF0, %rP_t
  %rFeat = select i1 %gt_fp, i32 %rF0, i32 %rP_t

  ; Exact cmax = pow(HyAB(greenLabHunt, blueLabHunt), 0.7)
  %g_lab = call <4 x float> @flip_linrgb_to_lab_hunt_scalar(float 0.0, float 1.0, float 0.0)
  %b_lab = call <4 x float> @flip_linrgb_to_lab_hunt_scalar(float 0.0, float 0.0, float 1.0)
  %gb_hyab = call float @flip_hyab_scalar(<4 x float> %g_lab, <4 x float> %b_lab)
  %cmax = call float @lml_powf(float %gb_hyab, float 0x3FE6666660000000)
  %pccmax = fmul float 0x3FD99999A0000000, %cmax ; 0.4 * cmax
  %scaleLow = fdiv float 0x3FEE666660000000, %pccmax ; 0.95 / pccmax
  %denomHi = fsub float %cmax, %pccmax
  %one_m_gpt = fsub float 1.0, 0x3FEE666660000000
  %scaleHigh = fdiv float %one_m_gpt, %denomHi

  ; Populate FlipCtx
  %f0 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 0
  %f1 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 1
  %f2 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 2
  %f3 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 3
  %f4 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 4
  %f5 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 5
  %f6 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 6
  %f7 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 7
  %f8 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 8
  %f9 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 9
  %f10 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 10
  %f11 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 11
  %f12 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 12
  %f13 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 13
  %f14 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 14
  %f15 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 15
  %f16 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 16
  %f17 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 17
  %f18 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 18
  %f19 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 19
  %f20 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 20
  %f21 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 21
  %f22 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 22
  %f23 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 23
  %f24 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 24
  %f25 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 25
  %f26 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 26
  %f27 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 27
  %f28 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 28
  %f29 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 29
  %f30 = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 30

  store ptr %tst_rgb, ptr %f0, align 8
  store ptr %ref_rgb, ptr %f1, align 8
  store ptr %out_map, ptr %f2, align 8
  store ptr %slab, ptr %f3, align 8
  store i64 %row_stride, ptr %f4, align 8
  store i64 %plane_elems, ptr %f5, align 8
  store i32 %w, ptr %f6, align 4
  store i32 %h, ptr %f7, align 4
  store ptr %kY, ptr %f8, align 8
  store ptr %kCx, ptr %f9, align 8
  store ptr %kCz1, ptr %f10, align 8
  store ptr %kCz2, ptr %f11, align 8
  store i32 %rY, ptr %f12, align 4
  store i32 %rCx, ptr %f13, align 4
  store i32 %rCz1, ptr %f14, align 4
  store i32 %rCz2, ptr %f15, align 4
  store ptr %kGauss, ptr %f16, align 8
  store ptr %kEdge, ptr %f17, align 8
  store ptr %kPoint, ptr %f18, align 8
  store i32 %rFeat, ptr %f19, align 4
  store i32 %max_r, ptr %f20, align 4
  store float %alpha1, ptr %f21, align 4
  store float %alpha2, ptr %f22, align 4
  store float %cmax, ptr %f23, align 4
  store float %pccmax, ptr %f24, align 4
  store float %scaleLow, ptr %f25, align 4
  store float %scaleHigh, ptr %f26, align 4
  store ptr %row_sums, ptr %f27, align 8
  store ptr %p1_pool, ptr %f28, align 8
  store i64 %slot_elems, ptr %f29, align 8
  store i32 %n_slots, ptr %f30, align 4

  %failed = getelementptr %struct.FlipCtx, ptr %ctx, i64 0, i32 31
  store atomic i32 0, ptr %failed release, align 4

  ; 2-Pass Fused Parallel Pipeline (uses portable hook or sequential fallback)
  call void @lml_imgproc_parallel_for(i64 0, i64 %h64, i64 8, ptr @flip_pass1_worker, ptr %ctx)
  %status1 = load atomic i32, ptr %failed acquire, align 4
  %ok1 = icmp eq i32 %status1, 0
  br i1 %ok1, label %pass2, label %fail_free

pass2:
  call void @lml_imgproc_parallel_for(i64 0, i64 %h64, i64 8, ptr @flip_pass2_worker, ptr %ctx)
  %status2 = load atomic i32, ptr %failed acquire, align 4
  %ok2 = icmp eq i32 %status2, 0
  br i1 %ok2, label %finish, label %fail_free

finish:
  br i1 %want_mean, label %reduce_mean, label %cleanup_ok

reduce_mean:
  br label %rm_loop
rm_loop:
  %ry = phi i64 [ 0, %reduce_mean ], [ %ry1, %rm_loop ]
  %rtot = phi double [ 0.0, %reduce_mean ], [ %rtot1, %rm_loop ]
  %rsp = getelementptr double, ptr %row_sums, i64 %ry
  %rv = load double, ptr %rsp, align 8
  %rtot1 = fadd double %rtot, %rv
  %ry1 = add i64 %ry, 1
  %rmore = icmp slt i64 %ry1, %h64
  br i1 %rmore, label %rm_loop, label %rm_store

rm_store:
  %npix = mul i64 %w64, %h64
  %npix_d = sitofp i64 %npix to double
  %mean_d = fdiv double %rtot1, %npix_d
  %mean_f = fptrunc double %mean_d to float
  store float %mean_f, ptr %out_mean, align 4
  br label %cleanup_ok

cleanup_ok:
  call void @lml_free(ptr %row_sums)
  call void @lml_free(ptr %p1_pool)
  call void @lml_free(ptr %k_slab)
  call void @lml_free(ptr %slab)
  ret i32 1
}

; SPDX-License-Identifier: Apache-2.0 AND MIT (see LICENSES/)
; Adapted and modified from pbrt-ports/ll/lib/math/sampling.ll, lib/math/scattering.ll and apps/pspec/samplers.ll.
; pbrt is Copyright(c) 1998-2020 Matt Pharr, Wenzel Jakob, and Greg Humphreys.

%struct.LmlVec2f = type { float, float }
%struct.LmlVec3f = type { float, float, float }
%struct.LmlPiecewiseConstant1D = type { ptr, ptr, float, float, float, i32 }
%struct.LmlLinearWeights = type { float, float, float, float, float }

declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare float @llvm.sqrt.f32(float)
declare double @lml_safe_sqrt_f64(double) memory(none)
declare float @llvm.fabs.f32(float)
declare double @llvm.fmuladd.f64(double, double, double)
declare float @llvm.fmuladd.f32(float, float, float)
declare double @lml_rint(double) memory(none)
declare float @lml_fclamp(float, float, float) memory(none)
declare float @lml_safe_sqrtf(float) memory(none)
declare i32 @lml_find_interval_f32(i32, ptr captures(address_is_null), float) nounwind memory(argmem: read)
declare %struct.LmlVec3f @lml_vec3_make(float, float, float) memory(none)

; Angle in radians (sampling azimuths, not arbitrary range reduction).
; API: Return the sine and cosine of the same angle in radians, in that order.
define dso_local { float, float } @lml_sampling_sincosf(float %x) alwaysinline nounwind memory(none) {
entry:
  %ax = call float @llvm.fabs.f32(float %x)
  ; The sampled partial angle sum of a spherical triangle can reach 3pi.
  ; Do not convert nonfinite or unrestricted angles to a quadrant here.
  %bounded = fcmp ole float %ax, f0x4116CBE4
  br i1 %bounded, label %sampling_angle, label %wide_angle
sampling_angle:
  %sc = call { float, float } @azimuth_sincos(float %x)
  ret { float, float } %sc
wide_angle:
  %in_rng = fcmp olt float %ax, f0x4E800000 ; 2^30 (guards NaN/Inf/huge before fptosi)
  %xs = select i1 %in_rng, float %x, float 0.0
  %t4 = fmul contract nsz float %xs, f0x3F22F983 ; 2 / pi
  %wide = fpext float %t4 to double
  %nearest = call double @lml_rint(double %wide)
  %qf = fptrunc double %nearest to float
  %qi = fptosi float %qf to i32
  ; 3-term Cody-Waite reduction: r = xs - qf * (DP1 + DP2 + DP3)
  %r0 = call contract nsz float @llvm.fmuladd.f32(float %qf, float f0xBFC90000, float %xs)
  %r1 = call contract nsz float @llvm.fmuladd.f32(float %qf, float f0xB9FDA000, float %r0)
  %r = call contract nsz float @llvm.fmuladd.f32(float %qf, float f0xB3A22169, float %r1)
  %r2 = fmul contract nsz float %r, %r
  %r3 = fmul contract nsz float %r, %r2
  %sp0 = call contract nsz float @llvm.fmuladd.f32(float %r2, float f0xB94CA1F9, float f0x3C08839E)
  %sp1 = call contract nsz float @llvm.fmuladd.f32(float %r2, float %sp0, float f0xBE2AAAA3)
  %sin_r = call contract nsz float @llvm.fmuladd.f32(float %r3, float %sp1, float %r)
  %cp0 = call contract nsz float @llvm.fmuladd.f32(float %r2, float f0x37CCF5CE, float f0xBAB6061A)
  %cp1 = call contract nsz float @llvm.fmuladd.f32(float %r2, float %cp0, float f0x3D2AAAA5)
  %cp2 = call contract nsz float @llvm.fmuladd.f32(float %r2, float %cp1, float -0.5)
  %cos_r = call contract nsz float @llvm.fmuladd.f32(float %r2, float %cp2, float 1.0)
  %q = and i32 %qi, 3
  %q_b0 = and i32 %q, 1
  %swap = icmp ne i32 %q_b0, 0
  %s_abs = select i1 %swap, float %cos_r, float %sin_r
  %c_abs = select i1 %swap, float %sin_r, float %cos_r
  %q_b1 = and i32 %q, 2
  %s_neg = icmp ne i32 %q_b1, 0
  %ns_abs = fneg contract nsz float %s_abs
  %sp = select i1 %s_neg, float %ns_abs, float %s_abs
  %qp1 = add i32 %q, 1
  %qp1_b1 = and i32 %qp1, 2
  %c_neg = icmp ne i32 %qp1_b1, 0
  %nc_abs = fneg contract nsz float %c_abs
  %cp = select i1 %c_neg, float %nc_abs, float %c_abs
  %res0 = insertvalue { float, float } poison, float %sp, 0
  %res1 = insertvalue { float, float } %res0, float %cp, 1
  ret { float, float } %res1
}

; ============================================================================
; MIS Heuristics
; ============================================================================

; API: Return the first technique's MIS weight using count times nonnegative density. Both weights zero give zero.
define dso_local float @lml_balance_heuristic(i32 %nf, float %fpdf, i32 %ng, float %gpdf) nounwind memory(none) {
entry:
  %nff = sitofp i32 %nf to float
  %ngf = sitofp i32 %ng to float
  %raw_a = fmul float %nff, %fpdf
  %raw_b = fmul float %ngf, %gpdf
  %raw_sum = fadd float %raw_a, %raw_b
  ; Even finite weights can overflow before division. 2^-32 gives
  ; headroom for the sum of two nonnegative signed i32 sample counts.
  %overflow = fcmp oeq float %raw_sum, +inf
  br i1 %overflow, label %reduce, label %finite
finite:
  %positive = fcmp ogt float %raw_a, 0.0
  %valid = fcmp ogt float %raw_sum, 0.0
  %use = and i1 %positive, %valid
  %weight = fdiv float %raw_a, %raw_sum
  %result = select i1 %use, float %weight, float 0.0
  ret float %result
reduce:
  %fs = fmul float %fpdf, f0x2F800000
  %gs = fmul float %gpdf, f0x2F800000
  %sa = fmul float %nff, %fs
  %sb = fmul float %ngf, %gs
  %sum = fadd float %sa, %sb
  %a_bad = fcmp ule float %sa, 0.0
  %d_bad = fcmp ule float %sum, 0.0
  %bad = or i1 %a_bad, %d_bad
  %a_inf = fcmp oeq float %sa, f0x7F800000
  %b_inf = fcmp oeq float %sb, f0x7F800000
  %q = fdiv float %sa, %sum
  %inf_val = select i1 %b_inf, float 0.5, float 1.0
  %r0 = select i1 %a_inf, float %inf_val, float %q
  %res = select i1 %bad, float 0.0, float %r0
  ret float %res
}

; API: Square each count-weighted density for MIS. Supply nonnegative counts and densities in the same measure.
define dso_local float @lml_power_heuristic(i32 %nf, float %fpdf, i32 %ng, float %gpdf) nounwind memory(none) {
entry:
  %nfd = sitofp i32 %nf to double
  %ngd = sitofp i32 %ng to double
  %fpd = fpext float %fpdf to double
  %gpd = fpext float %gpdf to double
  %f = fmul double %nfd, %fpd
  %g = fmul double %ngd, %gpd
  %f2 = fmul double %f, %f
  %g2 = fmul double %g, %g
  %den = fadd double %f2, %g2
  %f_bad = fcmp ule double %f, 0.0
  %d_bad = fcmp ule double %den, 0.0
  %bad = or i1 %f_bad, %d_bad
  %f_inf = fcmp oeq double %f2, f0x7FF0000000000000
  %g_inf = fcmp oeq double %g2, f0x7FF0000000000000
  %q = fdiv double %f2, %den
  %inf_val = select i1 %g_inf, double 0.5, double 1.0
  %r0 = select i1 %f_inf, double %inf_val, double %q
  %r1 = select i1 %bad, double 0.0, double %r0
  %res = fptrunc double %r1 to float
  ret float %res
}

; ============================================================================
; Geometric Distributions (Disk, Hemisphere, Sphere, Cone, Triangle, Exponential)
; ============================================================================

; API: Map a uniform unit-square pair to a uniform unit disk by radius square root and polar angle.
define dso_local %struct.LmlVec2f @lml_sample_uniform_disk_polar(%struct.LmlVec2f %u) nounwind memory(none) {
entry:
  %u0 = extractvalue %struct.LmlVec2f %u, 0
  %u1 = extractvalue %struct.LmlVec2f %u, 1
  %r = call float @llvm.sqrt.f32(float %u0)
  %theta = fmul contract nsz float f0x40C90FDB, %u1
  %sc = call { float, float } @lml_sampling_sincosf(float %theta)
  %st = extractvalue { float, float } %sc, 0
  %ct = extractvalue { float, float } %sc, 1
  %x = fmul contract nsz float %r, %ct
  %y = fmul contract nsz float %r, %st
  %p0 = insertvalue %struct.LmlVec2f poison, float %x, 0
  %p1 = insertvalue %struct.LmlVec2f %p0, float %y, 1
  ret %struct.LmlVec2f %p1
}

; Sampling angles through 3pi, including the concentric transform.
; Use a single reduction and round the polynomial results to float before
; multiplying by the radius. A final bit here determines support at the rim.
; Coefficients from Arm optimized-routines math/sincosf_data.c, MIT
; (LICENSES/Arm-optimized-routines.txt). Returns {sin, cos}.
define internal { float, float } @azimuth_sincos(float %angle) alwaysinline nounwind memory(none) {
entry:
  %a = fpext float %angle to double
  %turns = fmul double %a, f0x3FE45F306DC9C883
  %q = call double @lml_rint(double %turns)
  %t = call double @llvm.fmuladd.f64(double %q, double f0xBFF921FB54442D18, double %a)
  %t2 = fmul double %t, %t
  %t3 = fmul double %t2, %t
  %t4 = fmul double %t2, %t2
  %t5 = fmul double %t3, %t2
  %t6 = fmul double %t4, %t2
  %s0 = call double @llvm.fmuladd.f64(double %t3, double f0xBFC555545995A603, double %t)
  %s1 = call double @llvm.fmuladd.f64(double %t2, double f0xBF2994EB3774CF24, double f0x3F81107605230BC4)
  %sin = call double @llvm.fmuladd.f64(double %t5, double %s1, double %s0)
  %c0 = call double @llvm.fmuladd.f64(double %t2, double f0xBFDFFFFFFD0C621C, double 1.0)
  %c1 = call double @llvm.fmuladd.f64(double %t4, double f0x3FA55553E1068F19, double %c0)
  %c2 = call double @llvm.fmuladd.f64(double %t2, double f0x3EF99343027BF8C3, double f0xBF56C087E89A359D)
  %cos = call double @llvm.fmuladd.f64(double %t6, double %c2, double %c1)
  %s = fptrunc double %sin to float
  %c = fptrunc double %cos to float
  %ns = fneg float %s
  %nc = fneg float %c
  %qn = fptosi double %q to i32
  %quadrant = and i32 %qn, 3
  %lo = icmp eq i32 %quadrant, 3
  %hi = icmp eq i32 %quadrant, 2
  %swap = icmp eq i32 %quadrant, 1
  %s2 = select i1 %hi, float %ns, float %s
  %c3 = select i1 %hi, float %nc, float %c
  %s3 = select i1 %lo, float %nc, float %s2
  %c4 = select i1 %lo, float %s, float %c3
  %sa = select i1 %swap, float %c, float %s3
  %ca = select i1 %swap, float %ns, float %c4
  %r0 = insertvalue { float, float } poison, float %sa, 0
  %r1 = insertvalue { float, float } %r0, float %ca, 1
  ret { float, float } %r1
}

; API: Map a unit-square pair to a uniform disk concentrically. The square center maps to the origin.
define dso_local %struct.LmlVec2f @lml_sample_uniform_disk_concentric(%struct.LmlVec2f %u) nounwind memory(none) {
entry:
  %ux = extractvalue %struct.LmlVec2f %u, 0
  %uy = extractvalue %struct.LmlVec2f %u, 1
  %uox0 = fmul float 2.0, %ux
  %uox = fsub float %uox0, 1.0
  %uoy0 = fmul float 2.0, %uy
  %uoy = fsub float %uoy0, 1.0
  %zx = fcmp oeq float %uox, 0.0
  %zy = fcmp oeq float %uoy, 0.0
  %bothz = and i1 %zx, %zy
  br i1 %bothz, label %ret_z, label %compute
ret_z:
  ret %struct.LmlVec2f zeroinitializer
compute:
  %ax = call float @llvm.fabs.f32(float %uox)
  %ay = call float @llvm.fabs.f32(float %uoy)
  %gt = fcmp ogt float %ax, %ay
  br i1 %gt, label %case_x, label %case_y
case_x:
  %q1 = fdiv float %uoy, %uox
  %th1 = fmul float f0x3F490FDB, %q1 ; pi/4 * (uoy/uox)
  br label %finish
case_y:
  %q2 = fdiv float %uox, %uoy
  %p2 = fmul float f0x3F490FDB, %q2
  %th2 = fsub float f0x3FC90FDB, %p2
  br label %finish
finish:
  %r = phi float [ %uox, %case_x ], [ %uoy, %case_y ]
  %th = phi float [ %th1, %case_x ], [ %th2, %case_y ]
  %sc = call { float, float } @azimuth_sincos(float %th)
  %s = extractvalue { float, float } %sc, 0
  %c = extractvalue { float, float } %sc, 1
  %rx = fmul float %r, %c
  %ry = fmul float %r, %s
  %v0 = insertvalue %struct.LmlVec2f poison, float %rx, 0
  %v1 = insertvalue %struct.LmlVec2f %v0, float %ry, 1
  ret %struct.LmlVec2f %v1
}

; API: Map a unit-square sample to the positive-z hemisphere with density z/π per steradian.
define dso_local %struct.LmlVec3f @lml_sample_cosine_hemisphere(%struct.LmlVec2f %u) nounwind memory(none) {
entry:
  %d = call %struct.LmlVec2f @lml_sample_uniform_disk_concentric(%struct.LmlVec2f %u)
  %dx = extractvalue %struct.LmlVec2f %d, 0
  %dy = extractvalue %struct.LmlVec2f %d, 1
  ; Preserve (1 - x*x) - y*y rather than 1 - (x*x + y*y).
  ; Separate rounding of the angle and each square determines PDF support at the rim.
  %x2 = fmul float %dx, %dx
  %y2 = fmul float %dy, %dy
  %one_minus_x2 = fsub float 1.0, %x2
  %rem = fsub float %one_minus_x2, %y2
  %z = call float @lml_safe_sqrtf(float %rem)
  %r = call %struct.LmlVec3f @lml_vec3_make(float %dx, float %dy, float %z)
  ret %struct.LmlVec3f %r
}

; API: Return cos_theta/π per steradian. Supply a nonnegative cosine; reject opposite-hemisphere directions separately.
define dso_local float @lml_cosine_hemisphere_pdf(float %cos_theta) nounwind memory(none) {
entry:
  %r = fmul contract nsz float %cos_theta, f0x3EA2F983 ; cos_theta * InvPi
  ret float %r
}

; Recover the radius from the cap height without rounding z to a pole.
; Binary64 keeps both factors and their product normal for every nonzero
; binary32 draw and cone width. Narrow only after taking the square root.
define internal float @cap_radius(double %height) alwaysinline nounwind memory(none) {
entry:
  %other = fsub double 2.0, %height
  %square = fmul double %height, %other
  %wide = call double @lml_safe_sqrt_f64(double %square)
  %radius = fptrunc double %wide to float
  ret float %radius
}

; API: Uniform solid-angle direction on the positive-z unit hemisphere, given a uniform unit-square sample.
define dso_local %struct.LmlVec3f @lml_sample_uniform_hemisphere(%struct.LmlVec2f %u) nounwind memory(none) {
entry:
  %z = extractvalue %struct.LmlVec2f %u, 0
  %u1 = extractvalue %struct.LmlVec2f %u, 1
  %zd = fpext float %z to double
  %height = fsub double 1.0, %zd
  %r = call float @cap_radius(double %height)
  %phi = fmul contract nsz float f0x40C90FDB, %u1 ; 2*pi * u1
  %sc = call { float, float } @lml_sampling_sincosf(float %phi)
  %s = extractvalue { float, float } %sc, 0
  %c = extractvalue { float, float } %sc, 1
  %x = fmul contract nsz float %r, %c
  %y = fmul contract nsz float %r, %s
  %res = call %struct.LmlVec3f @lml_vec3_make(float %x, float %y, float %z)
  ret %struct.LmlVec3f %res
}

; API: Map a uniform unit-square pair to the full sphere. Density is 1/(4π) per steradian.
define dso_local %struct.LmlVec3f @lml_sample_uniform_sphere(%struct.LmlVec2f %u) nounwind memory(none) {
entry:
  %u0 = extractvalue %struct.LmlVec2f %u, 0
  %u1 = extractvalue %struct.LmlVec2f %u, 1
  %u02 = fmul contract nsz float 2.0, %u0
  %z = fsub contract nsz float 1.0, %u02
  %height = fpext float %u02 to double
  %r = call float @cap_radius(double %height)
  %phi = fmul contract nsz float f0x40C90FDB, %u1
  %sc = call { float, float } @lml_sampling_sincosf(float %phi)
  %s = extractvalue { float, float } %sc, 0
  %c = extractvalue { float, float } %sc, 1
  %x = fmul contract nsz float %r, %c
  %y = fmul contract nsz float %r, %s
  %res = call %struct.LmlVec3f @lml_vec3_make(float %x, float %y, float %z)
  ret %struct.LmlVec3f %res
}

; API: Uniform solid-angle direction about +z. Pass the cosine of the limiting angle, not radians.
define dso_local %struct.LmlVec3f @lml_sample_uniform_cone(%struct.LmlVec2f %u, float %cos_theta_max) nounwind memory(none) {
entry:
  %u0 = extractvalue %struct.LmlVec2f %u, 0
  %u1 = extractvalue %struct.LmlVec2f %u, 1
  %omu = fsub contract nsz float 1.0, %u0
  %p1 = fmul contract nsz float %u0, %cos_theta_max
  %cos_th = fadd contract nsz float %omu, %p1
  %du = fpext float %u0 to double
  %dc = fpext float %cos_theta_max to double
  %width = fsub double 1.0, %dc
  %height = fmul double %du, %width
  %sin_th = call float @cap_radius(double %height)
  %phi = fmul contract nsz float f0x40C90FDB, %u1
  %sc = call { float, float } @lml_sampling_sincosf(float %phi)
  %sp = extractvalue { float, float } %sc, 0
  %cp = extractvalue { float, float } %sc, 1
  %x = fmul contract nsz float %cp, %sin_th
  %y = fmul contract nsz float %sp, %sin_th
  %res = call %struct.LmlVec3f @lml_vec3_make(float %x, float %y, float %cos_th)
  ret %struct.LmlVec3f %res
}

; API: Return reciprocal solid angle for a nondegenerate cone. Pass its limiting cosine in [-1,1).
define dso_local float @lml_uniform_cone_pdf(float %cos_theta_max) nounwind memory(none) {
entry:
  %omc = fsub float 1.0, %cos_theta_max
  %bad = fcmp ule float %omc, 0.0
  br i1 %bad, label %ret0, label %ok
ret0:
  ret float 0.0
ok:
  %den = fmul float f0x40C90FDB, %omc ; 2*pi*(1 - cos_theta_max)
  %res = fdiv float 1.0, %den
  ret float %res
}

; Exact pbrt-v4 low-distortion SampleUniformTriangle
; API: Return barycentric weights, not Cartesian coordinates. Combine them with the triangle vertices.
define dso_local %struct.LmlVec3f @lml_sample_uniform_triangle_barycentric(%struct.LmlVec2f %u) nounwind memory(none) {
entry:
  %u0 = extractvalue %struct.LmlVec2f %u, 0
  %u1 = extractvalue %struct.LmlVec2f %u, 1
  %lt = fcmp olt float %u0, %u1
  br i1 %lt, label %br_a, label %br_b
br_a:
  %b0a = fmul float %u0, 0.5
  %b1a = fsub float %u1, %b0a
  br label %done
br_b:
  %b1b = fmul float %u1, 0.5
  %b0b = fsub float %u0, %b1b
  br label %done
done:
  %b0 = phi float [ %b0a, %br_a ], [ %b0b, %br_b ]
  %b1 = phi float [ %b1a, %br_a ], [ %b1b, %br_b ]
  %s = fadd float %b0, %b1
  %b2 = fsub float 1.0, %s
  %res = call %struct.LmlVec3f @lml_vec3_make(float %b0, float %b1, float %b2)
  ret %struct.LmlVec3f %res
}

declare float @lml_logf(float) nounwind memory(none)

; Arm logf coefficients and reduction, see LICENSES/Arm-optimized-routines.txt.
; Store {1/c, log(c)} for each bin of the reduced significand.
@exp_sample_bins = private unnamed_addr constant [16 x {double, double}] [
  {double, double} {double f0x3FF661EC79F8F3BE, double f0xBFD57BF7808CAADE},
  {double, double} {double f0x3FF571ED4AAF883D, double f0xBFD2BEF0A7C06DDB},
  {double, double} {double f0x3FF49539F0F010B0, double f0xBFD01EAE7F513A67},
  {double, double} {double f0x3FF3C995B0B80385, double f0xBFCB31D8A68224E9},
  {double, double} {double f0x3FF30D190C8864A5, double f0xBFC6574F0AC07758},
  {double, double} {double f0x3FF25E227B0B8EA0, double f0xBFC1AA2BC79C8100},
  {double, double} {double f0x3FF1BB4A4A1A343F, double f0xBFBA4E76CE8C0E5E},
  {double, double} {double f0x3FF12358F08AE5BA, double f0xBFB1973C5A611CCC},
  {double, double} {double f0x3FF0953F419900A7, double f0xBFA252F438E10C1E},
  {double, double} {double f0x3FF0000000000000, double f0x0000000000000000},
  {double, double} {double f0x3FEE608CFD9A47AC, double f0x3FAAA5AA5DF25984},
  {double, double} {double f0x3FECA4B31F026AA0, double f0x3FBC5E53AA362EB4},
  {double, double} {double f0x3FEB2036576AFCE6, double f0x3FC526E57720DB08},
  {double, double} {double f0x3FE9C2D163A1AA2D, double f0x3FCBC2860D224770},
  {double, double} {double f0x3FE886E6037841ED, double f0x3FD1058BC8A07EE1},
  {double, double} {double f0x3FE767DCF5534862, double f0x3FD4043057B6EE09}
], align 16

; For a uniform FP32 variate below 1, x = 1-u is in [2^-24,1]. Round
; log(x) to FP32 before applying the rate, even for small optical depths.
define internal float @exp_sample_log(float %x) nounwind memory(none) {
entry:
  %pos = fcmp ogt float %x, 0.0
  %unit = fcmp ole float %x, 1.0
  %normal = and i1 %pos, %unit
  br i1 %normal, label %reduce, label %other
other:
  %fallback = call float @lml_logf(float %x)
  ret float %fallback
reduce:
  %bits = bitcast float %x to i32
  %offset = sub i32 %bits, 1060306944
  %index0 = lshr i32 %offset, 19
  %index = and i32 %index0, 15
  %ki = ashr i32 %offset, 23
  %k = sitofp i32 %ki to double
  %exp = and i32 %offset, -8388608
  %zi = sub i32 %bits, %exp
  %zf = bitcast i32 %zi to float
  %z = fpext float %zf to double
  %bin = getelementptr [16 x {double, double}], ptr @exp_sample_bins, i32 0, i32 %index
  %pair = load {double, double}, ptr %bin, align 16
  %inv = extractvalue {double, double} %pair, 0
  %log = extractvalue {double, double} %pair, 1
  %r = call double @llvm.fmuladd.f64(double %z, double %inv, double -1.0)
  %base = call double @llvm.fmuladd.f64(double %k, double f0x3FE62E42FEFA39EF, double %log)
  %rr = fmul double %r, %r
  %p0 = call double @llvm.fmuladd.f64(double f0x3FD5575B0BE00B6A, double %r, double f0xBFDFFFFEF20A4123)
  %p = call double @llvm.fmuladd.f64(double f0xBFD00EA348B88334, double %rr, double %p0)
  %sum = fadd double %base, %r
  %value = call double @llvm.fmuladd.f64(double %p, double %rr, double %sum)
  %result = fptrunc double %value to float
  ret float %result
}

declare float @lml_log1pf(float) nounwind memory(none)

; Preserve the sampling log's rounding for exact complements. For small
; draws, subtracting from one can discard part or all of the variate.
define internal float @exp_draw(float %u) nounwind memory(none) alwaysinline {
entry:
  %omu = fsub float 1.0, %u
  %back = fsub float 1.0, %omu
  %rounded = fcmp one float %back, %u
  br i1 %rounded, label %precise, label %ordinary
precise:
  %neg = fneg float %u
  %lp = call float @lml_log1pf(float %neg)
  %v = fneg float %lp
  ret float %v
ordinary:
  %l = call float @exp_sample_log(float %omu)
  %x = fneg float %l
  ret float %x
}

; Pass 1/rate, not rate. Clamp u to [0, 1 - 2^-24] before computing -log(1-u).
; API: Pass the reciprocal rate. Clamp u below one before multiplying -log(1-u) by the supplied scale.
define dso_local float @lml_sample_exponential_with_inv_rate(float %u_in, float %inv_sigma) nounwind memory(none) alwaysinline {
entry:
  %u = call float @lml_fclamp(float %u_in, float 0.0, float f0x3F7FFFFF)
  %nlg = call float @exp_draw(float %u)
  %t = fmul float %nlg, %inv_sigma
  ret float %t
}

; API: Pass the positive rate itself, not its reciprocal. Use a uniform value in [0,1).
define dso_local float @lml_sample_exponential(float %u, float %a) nounwind memory(none) {
entry:
  %nl = call float @exp_draw(float %u)
  %res = fdiv contract nsz float %nl, %a
  ret float %res
}

; ============================================================================
; Linear & Bilinear 1D/2D Sampling and Inversion (Zero-Weight Guarded, #571)
; ============================================================================

; Normalize the maximum to [2^26, 2^27). With m the least positive
; value, even a corner of relative weight m/8 (the bilinear midpoint)
; is normal, and squared weights cannot overflow. Lift tiny inputs first
; because a single scale for a subnormal maximum may not be representable.
define internal { float, float } @weight_scale(float %m) nounwind memory(none) alwaysinline {
entry:
  %small = fcmp olt float %m, f0x0F800000
  %lift = select i1 %small, float f0x6F800000, float 1.0
  %peak = fmul float %m, %lift
  %bits = bitcast float %peak to i32
  %field = lshr i32 %bits, 23
  %exp = and i32 %field, 255
  ; Biased exponent of 2^(26 - floor(log2(peak))). Keep zero weights zero.
  %target = sub i32 280, %exp
  %zero = icmp eq i32 %exp, 0
  %power = select i1 %zero, i32 127, i32 %target
  %raw = shl i32 %power, 23
  %scale = bitcast i32 %raw to float
  %x = insertvalue { float, float } poison, float %lift, 0
  %y = insertvalue { float, float } %x, float %scale, 1
  ret { float, float } %y
}

; Keep the normal path free of normalization work. If sum and t are in
; [2^-32, 2^32), even t * (sum/2)^2 fits the normal range. Since
; t is a unit variate, 1-t is either zero or at least 2^-24.
define internal %struct.LmlLinearWeights @linear_weights(float %a, float %b, float %t) nounwind memory(none) alwaysinline {
entry:
  %sum = fadd float %a, %b
  %bits = bitcast float %sum to i32
  %offset = sub i32 %bits, 796917760
  %bounded = icmp ult i32 %offset, 536870912
  %normal_t = fcmp oge float %t, f0x2F800000
  %fast = and i1 %bounded, %normal_t
  br i1 %fast, label %done, label %normalize
normalize:
  %larger = fcmp ogt float %a, %b
  %max = select i1 %larger, float %a, float %b
  %factors = call { float, float } @weight_scale(float %max)
  %lift = extractvalue { float, float } %factors, 0
  %scale = extractvalue { float, float } %factors, 1
  %lift_a = fmul float %a, %lift
  %scaled_left = fmul float %lift_a, %scale
  ; At x=2^-75, x*x is exactly halfway between zero and the least
  ; positive float. Any positive left endpoint breaks the tie. Retain
  ; that bit in the prepared weights even if the ratio underflows.
  %positive = fcmp ogt float %a, 0.0
  %zero = fcmp oeq float %scaled_left, 0.0
  %lost = and i1 %positive, %zero
  %left = select i1 %lost, float f0x00000001, float %scaled_left
  %lift_b = fmul float %b, %lift
  %right = fmul float %lift_b, %scale
  %scaled_sum = fadd float %left, %right
  br label %done
done:
  %aa = phi float [ %a, %entry ], [ %left, %normalize ]
  %bb = phi float [ %b, %entry ], [ %right, %normalize ]
  %ab = phi float [ %sum, %entry ], [ %scaled_sum, %normalize ]
  %x = insertvalue %struct.LmlLinearWeights poison, float %aa, 0
  %y = insertvalue %struct.LmlLinearWeights %x, float %bb, 1
  %z = insertvalue %struct.LmlLinearWeights %y, float %ab, 2
  ; Store squares for repeated draws. The scalar PDF and inverse need
  ; only the first three fields, so their inlined setup drops both products.
  %a2 = fmul float %aa, %aa
  %b2 = fmul float %bb, %bb
  %wa = insertvalue %struct.LmlLinearWeights %z, float %a2, 3
  %wb = insertvalue %struct.LmlLinearWeights %wa, float %b2, 4
  ret %struct.LmlLinearWeights %wb
}

; Force the scaled path once. The same exact power-of-two scaling works
; for every subsequent variate, including the smallest positive subnormal.
; API: Write caller-owned LmlLinearWeights for finite nonnegative endpoints. Reuse read-only; no allocation or release.
define dso_local void @lml_prepare_linear(ptr captures(none) %dst, float %left, float %right) nounwind memory(argmem: write) {
entry:
  %w = call %struct.LmlLinearWeights @linear_weights(float %left, float %right, float 0.0)
  store %struct.LmlLinearWeights %w, ptr %dst, align 4
  ret void
}

define internal float @linear_pdf_core(float %x, %struct.LmlLinearWeights %weights) nounwind memory(none) alwaysinline {
entry:
  %a = extractvalue %struct.LmlLinearWeights %weights, 0
  %b = extractvalue %struct.LmlLinearWeights %weights, 1
  %x_lt0 = fcmp ult float %x, 0.0
  %x_gt1 = fcmp ugt float %x, 1.0
  %x_oob = or i1 %x_lt0, %x_gt1
  br i1 %x_oob, label %ret0, label %chk_ab
ret0:
  ret float 0.0
chk_ab:
  %ab = extractvalue %struct.LmlLinearWeights %weights, 2
  %z = fcmp ule float %ab, 0.0
  br i1 %z, label %ret1, label %calc
ret1:
  ret float 1.0
calc:
  %omx = fsub float 1.0, %x
  %t0 = fmul float %omx, %a
  %t1 = fmul float %x, %b
  %lerp = fadd float %t0, %t1
  %num = fmul float 2.0, %lerp
  %res = fdiv float %num, %ab
  ret float %res
}

; API: Evaluate the normalized linear density on [0,1] given nonnegative endpoint weights. Outside the interval the density is zero.
define dso_local float @lml_linear_pdf(float %x, float %left, float %right) nounwind memory(none) {
entry:
  %weights = call %struct.LmlLinearWeights @linear_weights(float %left, float %right, float %x)
  %r = call float @linear_pdf_core(float %x, %struct.LmlLinearWeights %weights)
  ret float %r
}

; API: Evaluate the linear PDF, zero outside [0,1] using weights from lml_prepare_linear.
define dso_local float @lml_linear_pdf_prepared(float %x, ptr captures(none) %src) nounwind memory(argmem: read) {
entry:
  %weights = load %struct.LmlLinearWeights, ptr %src, align 4
  %r = call float @linear_pdf_core(float %x, %struct.LmlLinearWeights %weights)
  ret float %r
}

define internal float @sample_linear_core(float %u, %struct.LmlLinearWeights %weights) nounwind memory(none) alwaysinline {
entry:
  %a = extractvalue %struct.LmlLinearWeights %weights, 0
  %b = extractvalue %struct.LmlLinearWeights %weights, 1
  %ab = extractvalue %struct.LmlLinearWeights %weights, 2
  %z = fcmp ule float %ab, 0.0
  br i1 %z, label %ret_unif, label %chk_ua
ret_unif:
  %u_lt = fcmp olt float %u, f0x3F7FFFFF
  %u_c = select i1 %u_lt, float %u, float f0x3F7FFFFF
  ret float %u_c
chk_ua:
  ; A descending density maps the least positive u to the interval
  ; (u/2, u]. Rounding must give u even when sqrt(1-u) rounds to 1.
  %tiny = fcmp ole float %u, f0x00000001
  br i1 %tiny, label %edge, label %calc
edge:
  %u0 = fcmp oeq float %u, 0.0
  %a0 = fcmp oeq float %a, 0.0
  %zero = and i1 %u0, %a0
  %least = fcmp oeq float %u, f0x00000001
  %fall = fcmp oge float %a, %b
  %round = and i1 %least, %fall
  %known = or i1 %zero, %round
  br i1 %known, label %ret_u, label %calc
ret_u:
  %exact = select i1 %zero, float 0.0, float %u
  ret float %exact
calc:
  %a2 = extractvalue %struct.LmlLinearWeights %weights, 3
  %b2 = extractvalue %struct.LmlLinearWeights %weights, 4
  %omu = fsub float 1.0, %u
  %l0 = fmul float %omu, %a2
  %l1 = fmul float %u, %b2
  %lerp2 = fadd float %l0, %l1
  %sq = call float @lml_safe_sqrtf(float %lerp2)
  %den = fadd float %a, %sq
  %den_bad = fcmp ule float %den, 0.0
  br i1 %den_bad, label %ret_unif, label %div_ok
div_ok:
  %num = fmul float %u, %ab
  %x = fdiv float %num, %den
  %x_lt = fcmp olt float %x, f0x3F7FFFFF
  %res = select i1 %x_lt, float %x, float f0x3F7FFFFF
  ret float %res
}

; API: Invert a unit-interval CDF with nonnegative endpoint weights. Use the same weights when evaluating its PDF.
define dso_local float @lml_sample_linear(float %u, float %left, float %right) nounwind memory(none) {
entry:
  %weights = call %struct.LmlLinearWeights @linear_weights(float %left, float %right, float %u)
  %r = call float @sample_linear_core(float %u, %struct.LmlLinearWeights %weights)
  ret float %r
}

; API: Sample the linear CDF for u in [0,1) using weights from lml_prepare_linear.
define dso_local float @lml_sample_linear_prepared(float %u, ptr captures(none) %src) nounwind memory(argmem: read) {
entry:
  %weights = load %struct.LmlLinearWeights, ptr %src, align 4
  %r = call float @sample_linear_core(float %u, %struct.LmlLinearWeights %weights)
  ret float %r
}

declare hidden i1 @lml_sampling_above_half_min(double, double, <4 x double>, i32, i32) nounwind memory(none)

define internal float @invert_linear_sample_core(float %x, %struct.LmlLinearWeights %weights, ptr captures(address_is_null) %raw, float %y, i32 %mode) nounwind memory(argmem: read) alwaysinline {
entry:
  %a = extractvalue %struct.LmlLinearWeights %weights, 0
  %b = extractvalue %struct.LmlLinearWeights %weights, 1
  %ab = extractvalue %struct.LmlLinearWeights %weights, 2
  %z = fcmp ule float %ab, 0.0
  br i1 %z, label %ret_x, label %calc
ret_x:
  ret float %x
calc:
  %tmx = fsub float 2.0, %x
  %t0 = fmul float %a, %tmx
  %t1 = fmul float %b, %x
  %s = fadd float %t0, %t1
  %num = fmul float %x, %s
  %res = fdiv float %num, %ab
  ; F(x) >= x*x. The square at this cutoff is at least twice the
  ; least subnormal, so the comparison can skip ordinary input values.
  %tiny = fcmp olt float %x, f0x1A800000
  br i1 %tiny, label %check, label %done, !prof !0
check:
  %bits = bitcast float %res to i32
  %near_zero = icmp ult i32 %bits, 2
  %positive = fcmp ogt float %x, 0.0
  %edge = and i1 %near_zero, %positive
  br i1 %edge, label %refine, label %done
refine:
  %linear = icmp eq ptr %raw, null
  br i1 %linear, label %single, label %grid
single:
  %v0 = insertelement <4 x float> zeroinitializer, float %a, i32 0
  %v1 = insertelement <4 x float> %v0, float %b, i32 2
  br label %compare
grid:
  %original = load <4 x float>, ptr %raw, align 4
  br label %compare
compare:
  %corners = phi <4 x float> [ %v1, %single ], [ %original, %grid ]
  %xd = fpext float %x to double
  %yd = fpext float %y to double
  %wide = fpext <4 x float> %corners to <4 x double>
  %up = call i1 @lml_sampling_above_half_min(double %xd, double %yd, <4 x double> %wide, i32 -150, i32 %mode)
  %rounded = select i1 %up, float f0x00000001, float 0.0
  ret float %rounded
done:
  ret float %res
}

; API: Recover the uniform variate for a sample x and the original endpoint weights. Not the probability density.
define dso_local float @lml_invert_linear_sample(float %x, float %left, float %right) nounwind memory(none) {
entry:
  %weights = call %struct.LmlLinearWeights @linear_weights(float %left, float %right, float %x)
  %r = call float @invert_linear_sample_core(float %x, %struct.LmlLinearWeights %weights, ptr null, float 0.0, i32 2)
  ret float %r
}

; API: Recover the uniform variate for x in [0,1] using weights from lml_prepare_linear.
define dso_local float @lml_invert_linear_sample_prepared(float %x, ptr captures(none) %src) nounwind memory(argmem: read) {
entry:
  %weights = load %struct.LmlLinearWeights, ptr %src, align 4
  %r = call float @invert_linear_sample_core(float %x, %struct.LmlLinearWeights %weights, ptr null, float 0.0, i32 2)
  ret float %r
}

; Scale the four corners together before either row sum or interpolation.
define internal { float, float, float, float } @bilinear_weights(ptr captures(none) %w) nounwind memory(argmem: read) alwaysinline {
entry:
  %p1 = getelementptr float, ptr %w, i64 1
  %p2 = getelementptr float, ptr %w, i64 2
  %p3 = getelementptr float, ptr %w, i64 3
  %w0 = load float, ptr %w, align 4
  %w1 = load float, ptr %p1, align 4
  %w2 = load float, ptr %p2, align 4
  %w3 = load float, ptr %p3, align 4
  %c01 = fcmp ogt float %w0, %w1
  %c23 = fcmp ogt float %w2, %w3
  %a = select i1 %c01, float %w0, float %w1
  %b = select i1 %c23, float %w2, float %w3
  %cmp = fcmp ogt float %a, %b
  %max = select i1 %cmp, float %a, float %b
  %factors = call { float, float } @weight_scale(float %max)
  %lift = extractvalue { float, float } %factors, 0
  %scale = extractvalue { float, float } %factors, 1
  %lift_w0 = fmul float %w0, %lift
  %s0 = fmul float %lift_w0, %scale
  %c0 = insertvalue { float, float, float, float } poison, float %s0, 0
  %lift_w1 = fmul float %w1, %lift
  %s1 = fmul float %lift_w1, %scale
  %c1 = insertvalue { float, float, float, float } %c0, float %s1, 1
  %lift_w2 = fmul float %w2, %lift
  %s2 = fmul float %lift_w2, %scale
  %c2 = insertvalue { float, float, float, float } %c1, float %s2, 2
  %lift_w3 = fmul float %w3, %lift
  %s3 = fmul float %lift_w3, %scale
  %c3 = insertvalue { float, float, float, float } %c2, float %s3, 3
  ret { float, float, float, float } %c3
}

; API: Evaluate the unit-square density with four nonnegative corner weights ordered 00,10,01,11.
define dso_local float @lml_bilinear_pdf(%struct.LmlVec2f %p, ptr captures(none) %w) nounwind memory(read) {
entry:
  %px = extractvalue %struct.LmlVec2f %p, 0
  %py = extractvalue %struct.LmlVec2f %p, 1
  %x_lo = fcmp ult float %px, 0.0
  %x_hi = fcmp ugt float %px, 1.0
  %y_lo = fcmp ult float %py, 0.0
  %y_hi = fcmp ugt float %py, 1.0
  %xb = or i1 %x_lo, %x_hi
  %yb = or i1 %y_lo, %y_hi
  %oob = or i1 %xb, %yb
  br i1 %oob, label %ret0, label %load_w
ret0:
  ret float 0.0
load_w:
  %corners = call { float, float, float, float } @bilinear_weights(ptr %w)
  %w0 = extractvalue { float, float, float, float } %corners, 0
  %w1 = extractvalue { float, float, float, float } %corners, 1
  %w2 = extractvalue { float, float, float, float } %corners, 2
  %w3 = extractvalue { float, float, float, float } %corners, 3
  %w01 = fadd float %w0, %w1
  %w23 = fadd float %w2, %w3
  %wsum = fadd float %w01, %w23
  %z = fcmp ule float %wsum, 0.0
  br i1 %z, label %ret1, label %calc
ret1:
  ret float 1.0
calc:
  %omx = fsub float 1.0, %px
  %omy = fsub float 1.0, %py
  ; Delay underflow of the bilinear basis until after normalization.
  ; The scaled weights leave room for an exact power-of-two shift.
  %x0 = fmul float %omx, f0x4C800000
  %x1 = fmul float %px, f0x4C800000
  %b00 = fmul float %x0, %omy
  %b10 = fmul float %x1, %omy
  %b01 = fmul float %x0, %py
  %b11 = fmul float %x1, %py
  %t0 = fmul float %b00, %w0
  %t1 = fmul float %b10, %w1
  %t2 = fmul float %b01, %w2
  %t3 = fmul float %b11, %w3
  %s01 = fadd float %t0, %t1
  %s23 = fadd float %t2, %t3
  %s = fadd float %s01, %s23
  %den = fmul float %wsum, f0x4B800000
  %res = fdiv float %s, %den
  %bits = bitcast float %res to i32
  %near_zero = icmp ult i32 %bits, 2
  br i1 %near_zero, label %check, label %done
check:
  %positive = fcmp ogt float %s, 0.0
  br i1 %positive, label %refine, label %done
refine:
  %raw = load <4 x float>, ptr %w, align 4
  %xd = fpext float %px to double
  %yd = fpext float %py to double
  %wide = fpext <4 x float> %raw to <4 x double>
  %up = call i1 @lml_sampling_above_half_min(double %xd, double %yd, <4 x double> %wide, i32 -150, i32 0)
  %rounded = select i1 %up, float f0x00000001, float 0.0
  ret float %rounded
done:
  ret float %res
}

; A tiny row may have lost its ratio to a shared scale or a small y.
define internal { float, float } @bilinear_row(float %py, float %w0, float %w1, float %w2, float %w3, ptr captures(none) %w) alwaysinline nounwind memory(argmem: read) {
entry:
  %omy = fsub float 1.0, %py
  %la0 = fmul float %omy, %w0
  %la1 = fmul float %py, %w2
  %wa = fadd float %la0, %la1
  %lb0 = fmul float %omy, %w1
  %lb1 = fmul float %py, %w3
  %wb = fadd float %lb0, %lb1
  %small_a = fcmp olt float %wa, f0x00800000
  %small_b = fcmp olt float %wb, f0x00800000
  %check = or i1 %small_a, %small_b
  br i1 %check, label %inspect, label %done
inspect:
  ; An identically zero column needs no higher precision.
  %p1 = getelementptr float, ptr %w, i64 1
  %p2 = getelementptr float, ptr %w, i64 2
  %p3 = getelementptr float, ptr %w, i64 3
  %v0 = load float, ptr %w, align 4
  %v1 = load float, ptr %p1, align 4
  %v2 = load float, ptr %p2, align 4
  %v3 = load float, ptr %p3, align 4
  %z0 = fcmp ogt float %v0, 0.0
  %z1 = fcmp ogt float %v1, 0.0
  %z2 = fcmp ogt float %v2, 0.0
  %z3 = fcmp ogt float %v3, 0.0
  %ca = or i1 %z0, %z2
  %cb = or i1 %z1, %z3
  %testa = and i1 %ca, %small_a
  %testb = and i1 %cb, %small_b
  %recover = or i1 %testa, %testb
  br i1 %recover, label %raw, label %done, !prof !0
raw:
  %weights = load <4 x float>, ptr %w, align 4
  %wide = fpext <4 x float> %weights to <4 x double>
  %coord = fpext float %py to double
  %pair = call { double, double } @lml_bilinear_scaled_row(double %coord, <4 x double> %wide, i32 56)
  %xa = extractvalue { double, double } %pair, 0
  %xb = extractvalue { double, double } %pair, 1
  %a = fptrunc double %xa to float
  %b = fptrunc double %xb to float
  br label %done
done:
  %left = phi float [ %wa, %entry ], [ %wa, %inspect ], [ %a, %raw ]
  %right = phi float [ %wb, %entry ], [ %wb, %inspect ], [ %b, %raw ]
  %r0 = insertvalue { float, float } poison, float %left, 0
  %r1 = insertvalue { float, float } %r0, float %right, 1
  ret { float, float } %r1
}

; API: Map a uniform pair to a point using four nonnegative bilinear weights ordered 00,10,01,11.
define dso_local %struct.LmlVec2f @lml_sample_bilinear(%struct.LmlVec2f %u, ptr captures(none) %w) nounwind memory(read) {
entry:
  %ux = extractvalue %struct.LmlVec2f %u, 0
  %uy = extractvalue %struct.LmlVec2f %u, 1
  %corners = call { float, float, float, float } @bilinear_weights(ptr %w)
  %w0 = extractvalue { float, float, float, float } %corners, 0
  %w1 = extractvalue { float, float, float, float } %corners, 1
  %w2 = extractvalue { float, float, float, float } %corners, 2
  %w3 = extractvalue { float, float, float, float } %corners, 3
  %w01 = fadd float %w0, %w1
  %w23 = fadd float %w2, %w3
  %wsum = fadd float %w01, %w23
  %z = fcmp ule float %wsum, 0.0
  br i1 %z, label %ret_unif, label %calc
ret_unif:
  %xl = fcmp olt float %ux, f0x3F7FFFFF
  %yl = fcmp olt float %uy, f0x3F7FFFFF
  %xc = select i1 %xl, float %ux, float f0x3F7FFFFF
  %yc = select i1 %yl, float %uy, float f0x3F7FFFFF
  %ru0 = insertvalue %struct.LmlVec2f poison, float %xc, 0
  %ru1 = insertvalue %struct.LmlVec2f %ru0, float %yc, 1
  ret %struct.LmlVec2f %ru1
calc:
  %py = call float @lml_sample_linear(float %uy, float %w01, float %w23)
  %row = call { float, float } @bilinear_row(float %py, float %w0, float %w1, float %w2, float %w3, ptr %w)
  %wa = extractvalue { float, float } %row, 0
  %wb = extractvalue { float, float } %row, 1
  %px = call float @lml_sample_linear(float %ux, float %wa, float %wb)
  %r0 = insertvalue %struct.LmlVec2f poison, float %px, 0
  %r1 = insertvalue %struct.LmlVec2f %r0, float %py, 1
  ret %struct.LmlVec2f %r1
}

; API: Recover a uniform pair for a sampled point and the same four bilinear weights. Not a density.
define dso_local %struct.LmlVec2f @lml_invert_bilinear_sample(%struct.LmlVec2f %p, ptr captures(address_is_null) %w) nounwind memory(read) {
entry:
  %px = extractvalue %struct.LmlVec2f %p, 0
  %py = extractvalue %struct.LmlVec2f %p, 1
  %corners = call { float, float, float, float } @bilinear_weights(ptr %w)
  %w0 = extractvalue { float, float, float, float } %corners, 0
  %w1 = extractvalue { float, float, float, float } %corners, 1
  %w2 = extractvalue { float, float, float, float } %corners, 2
  %w3 = extractvalue { float, float, float, float } %corners, 3
  %w01 = fadd float %w0, %w1
  %w23 = fadd float %w2, %w3
  %wsum = fadd float %w01, %w23
  %z = fcmp ule float %wsum, 0.0
  br i1 %z, label %ret_p, label %calc
ret_p:
  ret %struct.LmlVec2f %p
calc:
  %row = call { float, float } @bilinear_row(float %py, float %w0, float %w1, float %w2, float %w3, ptr %w)
  %wa = extractvalue { float, float } %row, 0
  %wb = extractvalue { float, float } %row, 1
  %xw = call %struct.LmlLinearWeights @linear_weights(float %wa, float %wb, float %px)
  ; The marginal weights already share the normalization of the grid.
  %row0 = insertvalue %struct.LmlLinearWeights poison, float %w01, 0
  %row1 = insertvalue %struct.LmlLinearWeights %row0, float %w23, 1
  %yw = insertvalue %struct.LmlLinearWeights %row1, float %wsum, 2
  %ux = call float @invert_linear_sample_core(float %px, %struct.LmlLinearWeights %xw, ptr %w, float %py, i32 1)
  %uy = call float @invert_linear_sample_core(float %py, %struct.LmlLinearWeights %yw, ptr %w, float 0.0, i32 2)
  %r0 = insertvalue %struct.LmlVec2f poison, float %ux, 0
  %r1 = insertvalue %struct.LmlVec2f %r0, float %uy, 1
  ret %struct.LmlVec2f %r1
}

; ============================================================================
; PiecewiseConstant1D
; ============================================================================

; The constructors keep their original accumulation order for ordinary
; inputs. On a range exception rebuild the prefix sums relative to a
; common power of two so each term is below 2. The bin width cancels.
define internal double @pc_weight(ptr captures(none) %values, i64 %i, i1 %wide) nounwind memory(argmem: read) alwaysinline {
entry:
  br i1 %wide, label %fp64, label %fp32
fp64:
  %pd = getelementptr double, ptr %values, i64 %i
  %d = load double, ptr %pd, align 8
  ret double %d
fp32:
  %pf = getelementptr float, ptr %values, i64 %i
  %f = load float, ptr %pf, align 4
  %v = fpext float %f to double
  ret double %v
}

declare double @lml_ldexp(double, i32) memory(none)

; Return {2^e, e} for nonnegative finite inputs. Clamp the scale to
; min_normal so even the smallest positive ratio is at least 2^-52
; when the peak itself is subnormal.
define internal { double, i32 } @pc_scale(double %v) nounwind memory(none) {
entry:
  %bits = bitcast double %v to i64
  %field = lshr i64 %bits, 52
  %biased = and i64 %field, 2047
  %sub = icmp eq i64 %biased, 0
  %b = select i1 %sub, i64 1, i64 %biased
  %power = shl i64 %b, 52
  %scale = bitcast i64 %power to double
  %b32 = trunc i64 %b to i32
  %exp = sub i32 %b32, 1023
  %a = insertvalue { double, i32 } poison, double %scale, 0
  %result = insertvalue { double, i32 } %a, i32 %exp, 1
  ret { double, i32 } %result
}

; Normalize a conditional row by the larger of (1-y)*max(top) and
; y*max(bottom). Add exponents before multiplying, so a tiny factor
; cannot erase a contributing weight. pc_scale can overestimate a
; subnormal exponent by up to 52 bits. Two such factors still leave
; at least 56 bits of headroom at target exponent 160 in binary64.
define hidden { double, double } @lml_bilinear_scaled_row(double %y, <4 x double> %w, i32 %target) noinline nounwind memory(none) {
entry:
  %a = extractelement <4 x double> %w, i32 0
  %b = extractelement <4 x double> %w, i32 1
  %c = extractelement <4 x double> %w, i32 2
  %d = extractelement <4 x double> %w, i32 3
  %lo = fcmp oeq double %y, 0.0
  %hi = fcmp oeq double %y, 1.0
  %edge = or i1 %lo, %hi
  br i1 %edge, label %done, label %mix
mix:
  %omy = fsub double 1.0, %y
  %ab = fcmp ogt double %a, %b
  %cd = fcmp ogt double %c, %d
  %top = select i1 %ab, double %a, double %b
  %bot = select i1 %cd, double %c, double %d
  %st = call { double, i32 } @pc_scale(double %top)
  %sb = call { double, i32 } @pc_scale(double %bot)
  %su = call { double, i32 } @pc_scale(double %omy)
  %sv = call { double, i32 } @pc_scale(double %y)
  %et = extractvalue { double, i32 } %st, 1
  %eb = extractvalue { double, i32 } %sb, 1
  %eu = extractvalue { double, i32 } %su, 1
  %ev = extractvalue { double, i32 } %sv, 1
  %tu = add i32 %et, %eu
  %bv = add i32 %eb, %ev
  %tpos = fcmp ogt double %top, 0.0
  %bpos = fcmp ogt double %bot, 0.0
  %etotal = select i1 %tpos, i32 %tu, i32 -4096
  %btotal = select i1 %bpos, i32 %bv, i32 -4096
  %choose = icmp sgt i32 %etotal, %btotal
  %peak = select i1 %choose, i32 %etotal, i32 %btotal
  %shift = sub i32 %target, %peak
  %up = add i32 %shift, %eu
  %down = add i32 %shift, %ev
  %w0 = call double @lml_ldexp(double %a, i32 %up)
  %w1 = call double @lml_ldexp(double %b, i32 %up)
  %w2 = call double @lml_ldexp(double %c, i32 %down)
  %w3 = call double @lml_ldexp(double %d, i32 %down)
  %du = extractvalue { double, i32 } %su, 0
  %dv = extractvalue { double, i32 } %sv, 0
  %u = fdiv double %omy, %du
  %v = fdiv double %y, %dv
  %l0 = fmul double %u, %w0
  %l1 = fmul double %v, %w2
  %r0 = fmul double %u, %w1
  %r1 = fmul double %v, %w3
  %left = fadd double %l0, %l1
  %right = fadd double %r0, %r1
  br label %done
done:
  %ax = phi double [ %a, %entry ], [ %left, %mix ]
  %bx = phi double [ %b, %entry ], [ %right, %mix ]
  %l = select i1 %hi, double %c, double %ax
  %r = select i1 %hi, double %d, double %bx
  %r2 = insertvalue { double, double } poison, double %l, 0
  %r3 = insertvalue { double, double } %r2, double %r, 1
  ret { double, double } %r3
}

; Return {integral in original units, divisor for the rebuilt CDF}.
define hidden { double, double } @lml_pc1d_rescale(ptr captures(none) %values, ptr captures(none) %cdf, i64 %n, double %lo, double %hi, i1 %wide) nounwind memory(argmem: readwrite) {
entry:
  br label %peak_loop
peak_loop:
  %i = phi i64 [ 0, %entry ], [ %next, %peak_loop ]
  %prev = phi double [ 0.0, %entry ], [ %peak, %peak_loop ]
  %w = call double @pc_weight(ptr %values, i64 %i, i1 %wide)
  %larger = fcmp ogt double %w, %prev
  %peak = select i1 %larger, double %w, double %prev
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %peak_loop, label %start
start:
  ; Dividing by the peak itself would round each term and can shift
  ; an exact half-unit across the final ties-to-even boundary.
  %a_peak = call { double, i32 } @pc_scale(double %peak)
  %den = extractvalue { double, i32 } %a_peak, 0
  br label %prefix
prefix:
  %j = phi i64 [ 0, %start ], [ %j1, %step ]
  %acc = phi double [ 0.0, %start ], [ %sum, %step ]
  %v = call double @pc_weight(ptr %values, i64 %j, i1 %wide)
  %ratio = fdiv double %v, %den
  %sum = fadd double %acc, %ratio
  %j1 = add i64 %j, 1
  br i1 %wide, label %fp64, label %fp32
fp64:
  %pd = getelementptr double, ptr %cdf, i64 %j1
  store double %sum, ptr %pd, align 8
  br label %step
fp32:
  %pf = getelementptr float, ptr %cdf, i64 %j1
  %f = fptrunc double %sum to float
  store float %f, ptr %pf, align 4
  br label %step
step:
  %again = icmp ult i64 %j1, %n
  br i1 %again, label %prefix, label %finish
finish:
  ; Finite endpoints can have an infinite difference. Halve both first
  ; and restore the factor of two in the final exponent.
  %diff = fsub double %hi, %lo
  %overflow = fcmp oeq double %diff, +inf
  %half_lo = fmul double %lo, 0.5
  %half_hi = fmul double %hi, 0.5
  %half = fsub double %half_hi, %half_lo
  %span = select i1 %overflow, double %half, double %diff
  ; Keep the span in range too. Restore both exponents only after
  ; dividing by the bin count, rounding to subnormal at most once.
  %a_span = call { double, i32 } @pc_scale(double %span)
  %unit = extractvalue { double, i32 } %a_span, 0
  %s = fdiv double %span, %unit
  %pe = extractvalue { double, i32 } %a_peak, 1
  %se = extractvalue { double, i32 } %a_span, 1
  %extra = zext i1 %overflow to i32
  %base = add i32 %pe, %se
  %e = add i32 %base, %extra
  %count = uitofp i64 %n to double
  %weighted = fmul double %s, %sum
  %mean = fdiv double %weighted, %count
  %area = call double @lml_ldexp(double %mean, i32 %e)
  %a = insertvalue { double, double } poison, double %area, 0
  %r = insertvalue { double, double } %a, double %sum, 1
  ret { double, double } %r
}

; API: Copy absolute weights over increasing finite bounds to an owned distribution. On success release with `lml_pc1d_free`.
define dso_local i32 @lml_pc1d_init(ptr noalias captures(address_is_null) %pc, ptr noalias captures(address_is_null) %values, i32 %n, float %min_v, float %max_v) nounwind {
entry:
  %r = call i32 @pc1d_init(ptr %pc, ptr %values, i32 %n, float %min_v, float %max_v, i1 false)
  ret i32 %r
}

; Sequential FP32 integral: (value * span) / n, not value * (span / n).
; API: Accumulate sequentially in FP32 with scaled range recovery. Tiny intervals may collapse. On success call `lml_pc1d_free`.
define dso_local i32 @lml_pc1d_init_f32_sequential(ptr noalias captures(address_is_null) %pc, ptr noalias captures(address_is_null) %values, i32 %n, float %min_v, float %max_v) nounwind {
entry:
  %r = call i32 @pc1d_init(ptr %pc, ptr %values, i32 %n, float %min_v, float %max_v, i1 true)
  ret i32 %r
}

define internal i32 @pc1d_init(ptr noalias captures(address_is_null) %pc, ptr noalias captures(address_is_null) %values, i32 %n, float %min_v, float %max_v, i1 %divide_last) nounwind {
entry:
  %pc_null = icmp eq ptr %pc, null
  br i1 %pc_null, label %ret_zero, label %chk_args
ret_zero:
  ret i32 0
chk_args:
  store %struct.LmlPiecewiseConstant1D zeroinitializer, ptr %pc, align 8
  %n_le0 = icmp sle i32 %n, 0
  %n_hi = icmp sgt i32 %n, 268435455
  %v_null = icmp eq ptr %values, null
  %bad0 = or i1 %n_le0, %n_hi
  %bad = or i1 %bad0, %v_null
  %ordered = fcmp olt float %min_v, %max_v
  %lo_ok = fcmp ogt float %min_v, -inf
  %hi_ok = fcmp olt float %max_v, +inf
  %bounded = and i1 %lo_ok, %hi_ok
  %domain = and i1 %bounded, %ordered
  %invalid = xor i1 %domain, true
  %reject = or i1 %bad, %invalid
  br i1 %reject, label %ret_zero, label %do_alloc
do_alloc:
  %n64 = zext i32 %n to i64
  %fbytes = shl i64 %n64, 2
  %np1 = add i64 %n64, 1
  %cbytes = shl i64 %np1, 2
  %func = call ptr @lml_alloc_zero(i64 %fbytes)
  %cdf = call ptr @lml_alloc_zero(i64 %cbytes)
  %ok1 = icmp ne ptr %func, null
  %ok2 = icmp ne ptr %cdf, null
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %build, label %fail
fail:
  call void @lml_free(ptr %func)
  call void @lml_free(ptr %cdf)
  ret i32 0
build:
  %span = fsub float %max_v, %min_v
  %nf = sitofp i32 %n to float
  %dx = fdiv float %span, %nf
  %small_dx = fcmp olt float %dx, f0x00800000
  %use_dx = xor i1 %divide_last, true
  %unsafe_dx = and i1 %small_dx, %use_dx
  store float 0.0, ptr %cdf, align 4
  br label %sum_loop
sum_loop:
  %i = phi i64 [ 0, %build ], [ %i1, %sum_loop ]
  %acc = phi float [ 0.0, %build ], [ %acc1, %sum_loop ]
  %sp = getelementptr float, ptr %values, i64 %i
  %v0 = load float, ptr %sp, align 4
  %av = call float @llvm.fabs.f32(float %v0)
  %fp = getelementptr float, ptr %func, i64 %i
  store float %av, ptr %fp, align 4
  %precomputed = fmul float %av, %dx
  %scaled = fmul float %av, %span
  %area = fdiv float %scaled, %nf
  %term = select i1 %divide_last, float %area, float %precomputed
  %acc1 = fadd float %acc, %term
  %i1 = add i64 %i, 1
  %cp = getelementptr float, ptr %cdf, i64 %i1
  store float %acc1, ptr %cp, align 4
  %more = icmp slt i64 %i1, %n64
  br i1 %more, label %sum_loop, label %range
range:
  %overflow = fcmp uge float %acc1, +inf
  ; Check once per table, not per bin. Above n * min_normal * 2^24,
  ; even n subnormal areas together contribute less than one unit of
  ; roundoff to the normalized CDF. Smaller sums need a scaled prefix.
  %threshold = fmul float %nf, f0x0C800000
  %tiny_sum = fcmp olt float %acc1, %threshold
  %retry = or i1 %unsafe_dx, %tiny_sum
  %rebuild = or i1 %overflow, %retry
  br i1 %rebuild, label %rescale, label %norm_start
rescale:
  %lo = fpext float %min_v to double
  %hi = fpext float %max_v to double
  %pair = call { double, double } @lml_pc1d_rescale(ptr %func, ptr %cdf, i64 %n64, double %lo, double %hi, i1 false)
  %value = extractvalue { double, double } %pair, 0
  %divisor = extractvalue { double, double } %pair, 1
  %fixed = fptrunc double %value to float
  %den = fptrunc double %divisor to float
  ; Never publish a nonfinite CDF or silently turn nonzero mass into zero.
  %finite = fcmp olt float %fixed, +inf
  %positive = fcmp ogt float %fixed, 0.0
  %empty = fcmp oeq float %den, 0.0
  %valid = or i1 %positive, %empty
  %safe = and i1 %finite, %valid
  br i1 %safe, label %norm_start, label %fail
norm_start:
  %integral = phi float [ %acc1, %range ], [ %fixed, %rescale ]
  %total = phi float [ %acc1, %range ], [ %den, %rescale ]
  %is_z = fcmp oeq float %total, 0.0
  br label %norm_loop
norm_loop:
  %j = phi i64 [ 1, %norm_start ], [ %j1, %norm_loop ]
  %cjp = getelementptr float, ptr %cdf, i64 %j
  %cj = load float, ptr %cjp, align 4
  %jf = sitofp i64 %j to float
  %uni = fdiv float %jf, %nf
  %nor = fdiv float %cj, %total
  %nv = select i1 %is_z, float %uni, float %nor
  store float %nv, ptr %cjp, align 4
  %j1 = add i64 %j, 1
  %nmore = icmp sle i64 %j1, %n64
  br i1 %nmore, label %norm_loop, label %finish
finish:
  %p0 = getelementptr %struct.LmlPiecewiseConstant1D, ptr %pc, i64 0, i32 0
  %p1 = getelementptr %struct.LmlPiecewiseConstant1D, ptr %pc, i64 0, i32 1
  %p2 = getelementptr %struct.LmlPiecewiseConstant1D, ptr %pc, i64 0, i32 2
  %p3 = getelementptr %struct.LmlPiecewiseConstant1D, ptr %pc, i64 0, i32 3
  %p4 = getelementptr %struct.LmlPiecewiseConstant1D, ptr %pc, i64 0, i32 4
  %p5 = getelementptr %struct.LmlPiecewiseConstant1D, ptr %pc, i64 0, i32 5
  store ptr %func, ptr %p0, align 8
  store ptr %cdf, ptr %p1, align 8
  store float %min_v, ptr %p2, align 4
  store float %max_v, ptr %p3, align 4
  store float %integral, ptr %p4, align 4
  store i32 %n, ptr %p5, align 4
  ret i32 1
}

; API: Release owned CDF and distribution storage after sampling completes. The caller owns the descriptor.
define dso_local void @lml_pc1d_free(ptr captures(none) %pc) nounwind {
entry:
  %p0 = getelementptr %struct.LmlPiecewiseConstant1D, ptr %pc, i64 0, i32 0
  %p1 = getelementptr %struct.LmlPiecewiseConstant1D, ptr %pc, i64 0, i32 1
  %f = load ptr, ptr %p0, align 8
  %c = load ptr, ptr %p1, align 8
  call void @lml_free(ptr %f)
  call void @lml_free(ptr %c)
  store ptr null, ptr %p0, align 8
  store ptr null, ptr %p1, align 8
  ret void
}

; API: Sample a live distribution with u in [0,1). Output PDF is a density over the domain, not a bin probability.
define dso_local float @lml_pc1d_sample(ptr noalias captures(none) %pc, float %u, ptr noalias captures(address_is_null) %out_pdf, ptr noalias captures(address_is_null) %out_off) nounwind memory(read, argmem: readwrite) {
entry:
  %p0 = getelementptr %struct.LmlPiecewiseConstant1D, ptr %pc, i64 0, i32 0
  %p1 = getelementptr %struct.LmlPiecewiseConstant1D, ptr %pc, i64 0, i32 1
  %p2 = getelementptr %struct.LmlPiecewiseConstant1D, ptr %pc, i64 0, i32 2
  %p3 = getelementptr %struct.LmlPiecewiseConstant1D, ptr %pc, i64 0, i32 3
  %p4 = getelementptr %struct.LmlPiecewiseConstant1D, ptr %pc, i64 0, i32 4
  %p5 = getelementptr %struct.LmlPiecewiseConstant1D, ptr %pc, i64 0, i32 5
  %func = load ptr, ptr %p0, align 8
  %cdf = load ptr, ptr %p1, align 8
  %min_v = load float, ptr %p2, align 4
  %max_v = load float, ptr %p3, align 4
  %fint = load float, ptr %p4, align 4
  %n = load i32, ptr %p5, align 4
  %bad_n = icmp sle i32 %n, 0
  %bad_f = icmp eq ptr %func, null
  %bad_c = icmp eq ptr %cdf, null
  %b0 = or i1 %bad_n, %bad_f
  %bad_pc = or i1 %b0, %bad_c
  br i1 %bad_pc, label %empty_ret, label %do_sample
empty_ret:
  %ho_e = icmp ne ptr %out_off, null
  br i1 %ho_e, label %st_off_e, label %chk_pdf_e
st_off_e:
  store i32 0, ptr %out_off, align 4
  br label %chk_pdf_e
chk_pdf_e:
  %hp_e = icmp ne ptr %out_pdf, null
  br i1 %hp_e, label %st_pdf_e, label %ret_min_e
st_pdf_e:
  store float 0.0, ptr %out_pdf, align 4
  br label %ret_min_e
ret_min_e:
  ret float %min_v
do_sample:
  %np1 = add i32 %n, 1
  %off = call i32 @lml_find_interval_f32(i32 %np1, ptr %cdf, float %u)
  %has_off = icmp ne ptr %out_off, null
  br i1 %has_off, label %st_off, label %calc
st_off:
  store i32 %off, ptr %out_off, align 4
  br label %calc
calc:
  %o64 = sext i32 %off to i64
  %cp0 = getelementptr float, ptr %cdf, i64 %o64
  %o1 = add i64 %o64, 1
  %cp1 = getelementptr float, ptr %cdf, i64 %o1
  %c0 = load float, ptr %cp0, align 4
  %c1 = load float, ptr %cp1, align 4
  %du0 = fsub float %u, %c0
  %dc = fsub float %c1, %c0
  %pos_dc = fcmp ogt float %dc, 0.0
  %du_q = fdiv float %du0, %dc
  %du = select i1 %pos_dc, float %du_q, float %du0
  %has_pdf = icmp ne ptr %out_pdf, null
  br i1 %has_pdf, label %st_pdf, label %ret_val
st_pdf:
  ; A subnormal integral can be off by a large relative factor. In
  ; this case use the probability actually assigned by the CDF,
  ; divided by the bin width, rather than the rounded integral.
  %tiny = fcmp olt float %fint, f0x00800000
  %positive = fcmp ogt float %fint, 0.0
  %use_cdf = and i1 %tiny, %positive
  br i1 %use_cdf, label %cdf_pdf, label %regular_pdf
cdf_pdf:
  %count = sitofp i32 %n to float
  %mass = fmul float %dc, %count
  %width = fsub float %max_v, %min_v
  %density = fdiv float %mass, %width
  br label %save_pdf
regular_pdf:
  %fp = getelementptr float, ptr %func, i64 %o64
  %fv = load float, ptr %fp, align 4
  %pdf_q = fdiv float %fv, %fint
  %regular = select i1 %positive, float %pdf_q, float 0.0
  br label %save_pdf
save_pdf:
  %pdf = phi float [ %regular, %regular_pdf ], [ %density, %cdf_pdf ]
  store float %pdf, ptr %out_pdf, align 4
  br label %ret_val
ret_val:
  %of = sitofp i32 %off to float
  %nf = sitofp i32 %n to float
  %t0 = fadd float %of, %du
  %t = fdiv float %t0, %nf
  %omt = fsub float 1.0, %t
  %r0 = fmul float %omt, %min_v
  %r1 = fmul float %t, %max_v
  %res = fadd float %r0, %r1
  ret float %res
}

!0 = !{!"branch_weights", i32 1, i32 1000}

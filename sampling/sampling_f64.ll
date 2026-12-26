; lml-ext/sampling (sampling_f64.ll) -- Portable Zero-CRT FP64 Monte Carlo sampling,
; inverse CDFs, and PiecewiseConstant1Dd.

%struct.LmlVec2d = type { double, double }
%struct.LmlVec3d = type { double, double, double }
%struct.LmlPiecewiseConstant1Dd = type { ptr, ptr, double, double, double, i32 }

declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare double @llvm.sqrt.f64(double)
declare double @llvm.fabs.f64(double)
declare void @lml_sincos(double, ptr captures(none), ptr captures(none))
declare double @lml_log(double) memory(none)
declare double @lml_dclamp(double, double, double) memory(none)
declare double @lml_safe_sqrt_f64(double) memory(none)
declare i32 @lml_find_interval_f64(i32, ptr, double) memory(read)
declare %struct.LmlVec3d @lml_vec3_make_f64(double, double, double) memory(none)

; Separate the low product without requiring a hardware FMA on baseline targets.
; The operands here are bounded by one, so the splitter cannot overflow.
define internal double @az_tail(double %x, double %y, double %p) alwaysinline nounwind memory(none) {
entry:
  %a = fmul double %x, 134217729.0
  %b = fmul double %y, 134217729.0
  %da = fsub double %a, %x
  %db = fsub double %b, %y
  %xh = fsub double %a, %da
  %yh = fsub double %b, %db
  %xl = fsub double %x, %xh
  %yl = fsub double %y, %yh
  %hh = fmul double %xh, %yh
  %hl = fmul double %xh, %yl
  %lh = fmul double %xl, %yh
  %ll = fmul double %xl, %yl
  %d = fsub double %hh, %p
  %e = fadd double %d, %hl
  %g = fadd double %e, %lh
  %r = fadd double %g, %ll
  ret double %r
}

; API: FP64: Return sine and cosine of a radian angle as a double pair.
define dso_local { double, double } @lml_sampling_sincos_f64(double %x) nounwind memory(none) {
entry:
  %sp = alloca double, align 8
  %cp = alloca double, align 8
  ; Partial spherical area can reach 3pi. The general routine also preserves
  ; signed zeros, tiny angles and non-finite arguments.
  %ax = call double @llvm.fabs.f64(double %x)
  %bounded = fcmp ole double %ax, 0x4022D97C7F3321D2
  %regular = fcmp oge double %ax, 0x3E40000000000000
  %use = and i1 %bounded, %regular
  br i1 %use, label %reduce, label %general
reduce:
  ; Cody-Waite with three pi/2 limbs, keeping the reduced angle as r + tail.
  ; The first two products are exact for all seven quadrant magnitudes.
  %turns = fmul double %x, 0x3FE45F306DC9C883
  %shift = fadd double %turns, 6755399441055744.0
  %q = fsub double %shift, 6755399441055744.0
  %bits = bitcast double %shift to i64
  %t0 = fmul double %q, 0x3FF921FB54400000
  %t1 = fmul double %q, 0x3DD0B4611A600000
  %t2 = fmul double %q, 0x3BA3198A2E037073
  %a = fsub double %x, %t0
  %b = fsub double %a, %t1
  %e = fsub double %a, %b
  %f = fsub double %e, %t1
  %g = fsub double %f, %t2
  %r = fadd double %b, %g
  %l = fsub double %b, %r
  %tail = fadd double %l, %g
  %z = fmul double %r, %r
  %ze = call double @az_tail(double %r, double %r, double %z)
  ; Residual series on [-pi/4,pi/4], omitting the leading terms.
  ; Truncation is bounded by (pi/4)^21/21! for sine, ^22/22! for cosine.
  %snm17 = fmul double %z, 0xBC62F49B46814157
  %sn17 = fadd double %snm17, 0x3CE952C77030AD4A
  %snm15 = fmul double %z, %sn17
  %sn15 = fadd double %snm15, 0xBD6AE7F3E733B81F
  %snm13 = fmul double %z, %sn15
  %sn13 = fadd double %snm13, 0x3DE6124613A86D09
  %snm11 = fmul double %z, %sn13
  %sn11 = fadd double %snm11, 0xBE5AE64567F544E4
  %snm9 = fmul double %z, %sn11
  %sn9 = fadd double %snm9, 0x3EC71DE3A556C734
  %snm7 = fmul double %z, %sn9
  %sn7 = fadd double %snm7, 0xBF2A01A01A01A01A
  %snm5 = fmul double %z, %sn7
  %sn5 = fadd double %snm5, 0x3F81111111111111
  %csm18 = fmul double %z, 0x3C1E542BA4020225
  %cs18 = fadd double %csm18, 0xBCA6827863B97D97
  %csm16 = fmul double %z, %cs18
  %cs16 = fadd double %csm16, 0x3D2AE7F3E733B81F
  %csm14 = fmul double %z, %cs16
  %cs14 = fadd double %csm14, 0xBDA93974A8C07C9D
  %csm12 = fmul double %z, %cs14
  %cs12 = fadd double %csm12, 0x3E21EED8EFF8D898
  %csm10 = fmul double %z, %cs12
  %cs10 = fadd double %csm10, 0xBE927E4FB7789F5C
  %csm8 = fmul double %z, %cs10
  %cs8 = fadd double %csm8, 0x3EFA01A01A01A01A
  %csm6 = fmul double %z, %cs8
  %cs6 = fadd double %csm6, 0xBF56C16C16C16C17
  %csm4 = fmul double %z, %cs6
  %cs4 = fadd double %csm4, 0x3FA5555555555555
  ; Retain the square and cube residuals through the leading 1/2 and 1/6.
  %v = fmul double %z, %r
  %ve0 = call double @az_tail(double %z, double %r, double %v)
  %ve1 = fmul double %ze, %r
  %ve = fadd double %ve0, %ve1
  %sh = fmul double %v, 0xBFC5555555555555
  %se = call double @az_tail(double %v, double 0xBFC5555555555555, double %sh)
  %sm = fmul double %ve, 0xBFC5555555555555
  %sp0 = fmul double %sn5, %z
  %sp1 = fadd double %sp0, 0xBC65555555555555
  %sl = fmul double %sp1, %v
  %ch = fmul double %z, -0.5
  %ce = fmul double %ze, -0.5
  %zz = fmul double %z, %z
  %cl = fmul double %zz, %cs4
  %sin0 = fadd double %r, %sh
  %cos0 = fadd double 1.0, %ch
  ; Recover errors in the leading sums and rotate by the reduction tail.
  %ds = fsub double %r, %sin0
  %dc = fsub double 1.0, %cos0
  %es = fadd double %ds, %sh
  %ec = fadd double %dc, %ch
  %st = fadd double %sin0, %sl
  %ct = fadd double %cos0, %cl
  %sd = fmul double %tail, %ct
  %cd = fmul double %tail, %st
  %s1 = fadd double %es, %se
  %s2 = fadd double %s1, %sm
  %s3 = fadd double %s2, %sd
  %s4 = fadd double %s3, %sl
  %sr = fadd double %sin0, %s4
  %c1 = fadd double %ec, %ce
  %c2 = fsub double %c1, %cd
  %c3 = fadd double %c2, %cl
  %cr = fadd double %cos0, %c3
  %odd = trunc i64 %bits to i1
  %bit1 = and i64 %bits, 2
  %neg = icmp ne i64 %bit1, 0
  %cneg = xor i1 %odd, %neg
  %u = select i1 %odd, double %cr, double %sr
  %v0 = select i1 %odd, double %sr, double %cr
  %un = fneg double %u
  %vn = fneg double %v0
  %sin = select i1 %neg, double %un, double %u
  %cos = select i1 %cneg, double %vn, double %v0
  %sc0 = insertvalue { double, double } poison, double %sin, 0
  %sc1 = insertvalue { double, double } %sc0, double %cos, 1
  ret { double, double } %sc1
general:
  call void @lml_sincos(double %x, ptr %sp, ptr %cp)
  %s = load double, ptr %sp, align 8
  %c = load double, ptr %cp, align 8
  %r0 = insertvalue { double, double } poison, double %s, 0
  %r1 = insertvalue { double, double } %r0, double %c, 1
  ret { double, double } %r1
}

; API: FP64: Return the first technique's balance-heuristic MIS weight in double precision.
define dso_local double @lml_balance_heuristic_f64(i32 %nf, double %fpdf, i32 %ng, double %gpdf) nounwind memory(none) {
entry:
  %nfd = sitofp i32 %nf to double
  %ngd = sitofp i32 %ng to double
  %a = fmul double %nfd, %fpdf
  %b = fmul double %ngd, %gpdf
  %den = fadd double %a, %b
  %a_bad = fcmp ule double %a, 0.0
  %d_bad = fcmp ule double %den, 0.0
  %bad = or i1 %a_bad, %d_bad
  %a_inf = fcmp oeq double %a, 0x7FF0000000000000
  %b_inf = fcmp oeq double %b, 0x7FF0000000000000
  %q = fdiv double %a, %den
  %inf_val = select i1 %b_inf, double 0.5, double 1.0
  %r0 = select i1 %a_inf, double %inf_val, double %q
  %res = select i1 %bad, double 0.0, double %r0
  ret double %res
}

; API: FP64: Map a uniform double pair to a unit disk by radius square root and polar angle.
define dso_local %struct.LmlVec2d @lml_sample_uniform_disk_polar_f64(%struct.LmlVec2d %u) nounwind memory(none) {
entry:
  %u0 = extractvalue %struct.LmlVec2d %u, 0
  %u1 = extractvalue %struct.LmlVec2d %u, 1
  %r = call double @llvm.sqrt.f64(double %u0)
  %theta = fmul double 0x401921FB54442D18, %u1
  %sc = call { double, double } @lml_sampling_sincos_f64(double %theta)
  %st = extractvalue { double, double } %sc, 0
  %ct = extractvalue { double, double } %sc, 1
  %x = fmul double %r, %ct
  %y = fmul double %r, %st
  %p0 = insertvalue %struct.LmlVec2d poison, double %x, 0
  %p1 = insertvalue %struct.LmlVec2d %p0, double %y, 1
  ret %struct.LmlVec2d %p1
}

; API: FP64: Map a unit-square double pair to a uniform disk concentrically.
define dso_local %struct.LmlVec2d @lml_sample_uniform_disk_concentric_f64(%struct.LmlVec2d %u) nounwind memory(none) {
entry:
  %ux = extractvalue %struct.LmlVec2d %u, 0
  %uy = extractvalue %struct.LmlVec2d %u, 1
  %uox0 = fmul double 2.0, %ux
  %uox = fsub double %uox0, 1.0
  %uoy0 = fmul double 2.0, %uy
  %uoy = fsub double %uoy0, 1.0
  %zx = fcmp oeq double %uox, 0.0
  %zy = fcmp oeq double %uoy, 0.0
  %bothz = and i1 %zx, %zy
  br i1 %bothz, label %ret_z, label %compute
ret_z:
  ret %struct.LmlVec2d zeroinitializer
compute:
  %ax = call double @llvm.fabs.f64(double %uox)
  %ay = call double @llvm.fabs.f64(double %uoy)
  %gt = fcmp ogt double %ax, %ay
  br i1 %gt, label %case_x, label %case_y
case_x:
  %q1 = fdiv double %uoy, %uox
  %th1 = fmul double 0x3FE921FB54442D18, %q1
  br label %finish
case_y:
  %q2 = fdiv double %uox, %uoy
  %p2 = fmul double 0xBFE921FB54442D18, %q2
  %th2 = fadd double %p2, 0x3FF921FB54442D18
  br label %finish
finish:
  %r = phi double [ %uox, %case_x ], [ %uoy, %case_y ]
  %th = phi double [ %th1, %case_x ], [ %th2, %case_y ]
  %sc = call { double, double } @lml_sampling_sincos_f64(double %th)
  %s = extractvalue { double, double } %sc, 0
  %c = extractvalue { double, double } %sc, 1
  %rx = fmul double %r, %c
  %ry = fmul double %r, %s
  %v0 = insertvalue %struct.LmlVec2d poison, double %rx, 0
  %v1 = insertvalue %struct.LmlVec2d %v0, double %ry, 1
  ret %struct.LmlVec2d %v1
}

; API: FP64: Map a unit-square double pair to the positive-z hemisphere with density z/pi.
define dso_local %struct.LmlVec3d @lml_sample_cosine_hemisphere_f64(%struct.LmlVec2d %u) nounwind memory(none) {
entry:
  %d = call %struct.LmlVec2d @lml_sample_uniform_disk_concentric_f64(%struct.LmlVec2d %u)
  %dx = extractvalue %struct.LmlVec2d %d, 0
  %dy = extractvalue %struct.LmlVec2d %d, 1
  %x2 = fmul double %dx, %dx
  %y2 = fmul double %dy, %dy
  %omx = fsub double 1.0, %x2
  %rem = fsub double %omx, %y2
  %z = call double @lml_safe_sqrt_f64(double %rem)
  %r = call %struct.LmlVec3d @lml_vec3_make_f64(double %dx, double %dy, double %z)
  ret %struct.LmlVec3d %r
}

; API: FP64: Return cos_theta/pi in double precision for a cosine-weighted hemisphere sample.
define dso_local double @lml_cosine_hemisphere_pdf_f64(double %cos_theta) nounwind memory(none) {
entry:
  %r = fmul double %cos_theta, 0x3FD45F306DC9C883
  ret double %r
}

; API: FP64: Sample a uniform solid-angle double direction on the positive-z hemisphere.
define dso_local %struct.LmlVec3d @lml_sample_uniform_hemisphere_f64(%struct.LmlVec2d %u) nounwind memory(none) {
entry:
  %z = extractvalue %struct.LmlVec2d %u, 0
  %u1 = extractvalue %struct.LmlVec2d %u, 1
  %z2 = fmul double %z, %z
  %rem = fsub double 1.0, %z2
  %r = call double @lml_safe_sqrt_f64(double %rem)
  %phi = fmul double 0x401921FB54442D18, %u1
  %sc = call { double, double } @lml_sampling_sincos_f64(double %phi)
  %s = extractvalue { double, double } %sc, 0
  %c = extractvalue { double, double } %sc, 1
  %x = fmul double %r, %c
  %y = fmul double %r, %s
  %res = call %struct.LmlVec3d @lml_vec3_make_f64(double %x, double %y, double %z)
  ret %struct.LmlVec3d %res
}

; API: FP64: Map a uniform unit-square double pair uniformly to the unit sphere.
define dso_local %struct.LmlVec3d @lml_sample_uniform_sphere_f64(%struct.LmlVec2d %u) nounwind memory(none) {
entry:
  %u0 = extractvalue %struct.LmlVec2d %u, 0
  %u1 = extractvalue %struct.LmlVec2d %u, 1
  %u02 = fmul double 2.0, %u0
  %z = fsub double 1.0, %u02
  %z2 = fmul double %z, %z
  %rem = fsub double 1.0, %z2
  %r = call double @lml_safe_sqrt_f64(double %rem)
  %phi = fmul double 0x401921FB54442D18, %u1
  %sc = call { double, double } @lml_sampling_sincos_f64(double %phi)
  %s = extractvalue { double, double } %sc, 0
  %c = extractvalue { double, double } %sc, 1
  %x = fmul double %r, %c
  %y = fmul double %r, %s
  %res = call %struct.LmlVec3d @lml_vec3_make_f64(double %x, double %y, double %z)
  ret %struct.LmlVec3d %res
}

; API: FP64: Sample a uniform solid-angle double direction inside a cone about +z.
define dso_local %struct.LmlVec3d @lml_sample_uniform_cone_f64(%struct.LmlVec2d %u, double %cos_theta_max) nounwind memory(none) {
entry:
  %u0 = extractvalue %struct.LmlVec2d %u, 0
  %u1 = extractvalue %struct.LmlVec2d %u, 1
  %omu = fsub double 1.0, %u0
  %p1 = fmul double %u0, %cos_theta_max
  %cos_th = fadd double %omu, %p1
  %c2 = fmul double %cos_th, %cos_th
  %s2 = fsub double 1.0, %c2
  %sin_th = call double @lml_safe_sqrt_f64(double %s2)
  %phi = fmul double 0x401921FB54442D18, %u1
  %sc = call { double, double } @lml_sampling_sincos_f64(double %phi)
  %sp = extractvalue { double, double } %sc, 0
  %cp = extractvalue { double, double } %sc, 1
  %x = fmul double %cp, %sin_th
  %y = fmul double %sp, %sin_th
  %res = call %struct.LmlVec3d @lml_vec3_make_f64(double %x, double %y, double %cos_th)
  ret %struct.LmlVec3d %res
}

; API: FP64: Return reciprocal solid angle in double precision for a cone with cos_theta_max in [-1,1).
define dso_local double @lml_uniform_cone_pdf_f64(double %cos_theta_max) nounwind memory(none) {
entry:
  %omc = fsub double 1.0, %cos_theta_max
  %bad = fcmp ule double %omc, 0.0
  br i1 %bad, label %ret0, label %ok
ret0:
  ret double 0.0
ok:
  %den = fmul double 0x401921FB54442D18, %omc
  %res = fdiv double 1.0, %den
  ret double %res
}

; API: FP64: Return low-distortion double barycentric weights for a uniform triangle sample.
define dso_local %struct.LmlVec3d @lml_sample_uniform_triangle_barycentric_f64(%struct.LmlVec2d %u) nounwind memory(none) {
entry:
  %u0 = extractvalue %struct.LmlVec2d %u, 0
  %u1 = extractvalue %struct.LmlVec2d %u, 1
  %lt = fcmp olt double %u0, %u1
  br i1 %lt, label %br_a, label %br_b
br_a:
  %b0a = fmul double %u0, 0.5
  %b1a = fsub double %u1, %b0a
  br label %done
br_b:
  %b1b = fmul double %u1, 0.5
  %b0b = fsub double %u0, %b1b
  br label %done
done:
  %b0 = phi double [ %b0a, %br_a ], [ %b0b, %br_b ]
  %b1 = phi double [ %b1a, %br_a ], [ %b1b, %br_b ]
  %s = fadd double %b0, %b1
  %b2 = fsub double 1.0, %s
  %res = call %struct.LmlVec3d @lml_vec3_make_f64(double %b0, double %b1, double %b2)
  ret %struct.LmlVec3d %res
}

; API: FP64: Sample an exponential distribution using its reciprocal rate in double precision.
define dso_local double @lml_sample_exponential_with_inv_rate_f64(double %u_in, double %inv_sigma) nounwind memory(none) alwaysinline {
entry:
  %u = call double @lml_dclamp(double %u_in, double 0.0, double 0x3fefffffffffffff)
  %omu = fsub double 1.0, %u
  %lg = call double @lml_log(double %omu)
  %nlg = fneg double %lg
  %t = fmul double %nlg, %inv_sigma
  ret double %t
}

; API: FP64: Sample an exponential distribution using its positive rate in double precision.
define dso_local double @lml_sample_exponential_f64(double %u, double %a) nounwind memory(none) {
entry:
  %omu = fsub double 1.0, %u
  %l = call double @lml_log(double %omu)
  %nl = fneg double %l
  %res = fdiv double %nl, %a
  ret double %res
}

; API: FP64: Evaluate normalized linear density on [0,1] for nonnegative double endpoint weights.
define dso_local double @lml_linear_pdf_f64(double %x, double %a, double %b) nounwind memory(none) {
entry:
  %x_lt0 = fcmp ult double %x, 0.0
  %x_gt1 = fcmp ugt double %x, 1.0
  %x_oob = or i1 %x_lt0, %x_gt1
  br i1 %x_oob, label %ret0, label %chk_ab
ret0:
  ret double 0.0
chk_ab:
  %ab = fadd double %a, %b
  %z = fcmp ule double %ab, 0.0
  br i1 %z, label %ret1, label %calc
ret1:
  ret double 1.0
calc:
  %omx = fsub double 1.0, %x
  %t0 = fmul double %omx, %a
  %t1 = fmul double %x, %b
  %lerp = fadd double %t0, %t1
  %num = fmul double 2.0, %lerp
  %res = fdiv double %num, %ab
  ret double %res
}

; API: FP64: Invert a unit-interval linear CDF with nonnegative double endpoint weights.
define dso_local double @lml_sample_linear_f64(double %u, double %a, double %b) nounwind memory(none) {
entry:
  %ab = fadd double %a, %b
  %z = fcmp ule double %ab, 0.0
  br i1 %z, label %ret_unif, label %chk_ua
ret_unif:
  %u_lt = fcmp olt double %u, 0x3fefffffffffffff
  %u_c = select i1 %u_lt, double %u, double 0x3fefffffffffffff
  ret double %u_c
chk_ua:
  %u0 = fcmp oeq double %u, 0.0
  %a0 = fcmp oeq double %a, 0.0
  %ua0 = and i1 %u0, %a0
  br i1 %ua0, label %ret0, label %calc
ret0:
  ret double 0.0
calc:
  %a2 = fmul double %a, %a
  %b2 = fmul double %b, %b
  %omu = fsub double 1.0, %u
  %l0 = fmul double %omu, %a2
  %l1 = fmul double %u, %b2
  %lerp2 = fadd double %l0, %l1
  %sq = call double @lml_safe_sqrt_f64(double %lerp2)
  %den = fadd double %a, %sq
  %den_bad = fcmp ule double %den, 0.0
  br i1 %den_bad, label %ret_unif, label %div_ok
div_ok:
  %num = fmul double %u, %ab
  %x = fdiv double %num, %den
  %x_lt = fcmp olt double %x, 0x3fefffffffffffff
  %res = select i1 %x_lt, double %x, double 0x3fefffffffffffff
  ret double %res
}

; API: FP64: Recover the uniform variate for a linear double sample and its endpoint weights.
define dso_local double @lml_invert_linear_sample_f64(double %x, double %a, double %b) nounwind memory(none) {
entry:
  %ab = fadd double %a, %b
  %z = fcmp ule double %ab, 0.0
  br i1 %z, label %ret_x, label %calc
ret_x:
  ret double %x
calc:
  %tmx = fsub double 2.0, %x
  %t0 = fmul double %a, %tmx
  %t1 = fmul double %b, %x
  %s = fadd double %t0, %t1
  %num = fmul double %x, %s
  %res = fdiv double %num, %ab
  ret double %res
}

; API: FP64: Evaluate unit-square density with four nonnegative double corner weights (00,10,01,11).
define dso_local double @lml_bilinear_pdf_f64(%struct.LmlVec2d %p, ptr captures(none) %w) nounwind memory(read) {
entry:
  %px = extractvalue %struct.LmlVec2d %p, 0
  %py = extractvalue %struct.LmlVec2d %p, 1
  %x_lo = fcmp ult double %px, 0.0
  %x_hi = fcmp ugt double %px, 1.0
  %y_lo = fcmp ult double %py, 0.0
  %y_hi = fcmp ugt double %py, 1.0
  %xb = or i1 %x_lo, %x_hi
  %yb = or i1 %y_lo, %y_hi
  %oob = or i1 %xb, %yb
  br i1 %oob, label %ret0, label %load_w
ret0:
  ret double 0.0
load_w:
  %p1 = getelementptr double, ptr %w, i64 1
  %p2 = getelementptr double, ptr %w, i64 2
  %p3 = getelementptr double, ptr %w, i64 3
  %w0 = load double, ptr %w, align 8
  %w1 = load double, ptr %p1, align 8
  %w2 = load double, ptr %p2, align 8
  %w3 = load double, ptr %p3, align 8
  %w01 = fadd double %w0, %w1
  %w23 = fadd double %w2, %w3
  %wsum = fadd double %w01, %w23
  %z = fcmp ule double %wsum, 0.0
  br i1 %z, label %ret1, label %calc
ret1:
  ret double 1.0
calc:
  %omx = fsub double 1.0, %px
  %omy = fsub double 1.0, %py
  %b00 = fmul double %omx, %omy
  %b10 = fmul double %px, %omy
  %b01 = fmul double %omx, %py
  %b11 = fmul double %px, %py
  %t0 = fmul double %b00, %w0
  %t1 = fmul double %b10, %w1
  %t2 = fmul double %b01, %w2
  %t3 = fmul double %b11, %w3
  %s01 = fadd double %t0, %t1
  %s23 = fadd double %t2, %t3
  %s = fadd double %s01, %s23
  %num = fmul double 4.0, %s
  %res = fdiv double %num, %wsum
  ret double %res
}

; API: FP64: Sample a unit square with four nonnegative double bilinear weights (00,10,01,11).
define dso_local %struct.LmlVec2d @lml_sample_bilinear_f64(%struct.LmlVec2d %u, ptr captures(none) %w) nounwind memory(read) {
entry:
  %ux = extractvalue %struct.LmlVec2d %u, 0
  %uy = extractvalue %struct.LmlVec2d %u, 1
  %p1 = getelementptr double, ptr %w, i64 1
  %p2 = getelementptr double, ptr %w, i64 2
  %p3 = getelementptr double, ptr %w, i64 3
  %w0 = load double, ptr %w, align 8
  %w1 = load double, ptr %p1, align 8
  %w2 = load double, ptr %p2, align 8
  %w3 = load double, ptr %p3, align 8
  %w01 = fadd double %w0, %w1
  %w23 = fadd double %w2, %w3
  %wsum = fadd double %w01, %w23
  %z = fcmp ule double %wsum, 0.0
  br i1 %z, label %ret_unif, label %calc
ret_unif:
  %xl = fcmp olt double %ux, 0x3fefffffffffffff
  %yl = fcmp olt double %uy, 0x3fefffffffffffff
  %xc = select i1 %xl, double %ux, double 0x3fefffffffffffff
  %yc = select i1 %yl, double %uy, double 0x3fefffffffffffff
  %ru0 = insertvalue %struct.LmlVec2d poison, double %xc, 0
  %ru1 = insertvalue %struct.LmlVec2d %ru0, double %yc, 1
  ret %struct.LmlVec2d %ru1
calc:
  %py = call double @lml_sample_linear_f64(double %uy, double %w01, double %w23)
  %omy = fsub double 1.0, %py
  %la0 = fmul double %omy, %w0
  %la1 = fmul double %py, %w2
  %wa = fadd double %la0, %la1
  %lb0 = fmul double %omy, %w1
  %lb1 = fmul double %py, %w3
  %wb = fadd double %lb0, %lb1
  %px = call double @lml_sample_linear_f64(double %ux, double %wa, double %wb)
  %r0 = insertvalue %struct.LmlVec2d poison, double %px, 0
  %r1 = insertvalue %struct.LmlVec2d %r0, double %py, 1
  ret %struct.LmlVec2d %r1
}

; API: FP64: Recover a uniform double pair for a sampled bilinear point and corner weights.
define dso_local %struct.LmlVec2d @lml_invert_bilinear_sample_f64(%struct.LmlVec2d %p, ptr captures(none) %w) nounwind memory(read) {
entry:
  %px = extractvalue %struct.LmlVec2d %p, 0
  %py = extractvalue %struct.LmlVec2d %p, 1
  %p1 = getelementptr double, ptr %w, i64 1
  %p2 = getelementptr double, ptr %w, i64 2
  %p3 = getelementptr double, ptr %w, i64 3
  %w0 = load double, ptr %w, align 8
  %w1 = load double, ptr %p1, align 8
  %w2 = load double, ptr %p2, align 8
  %w3 = load double, ptr %p3, align 8
  %w01 = fadd double %w0, %w1
  %w23 = fadd double %w2, %w3
  %wsum = fadd double %w01, %w23
  %z = fcmp ule double %wsum, 0.0
  br i1 %z, label %ret_p, label %calc
ret_p:
  ret %struct.LmlVec2d %p
calc:
  %omy = fsub double 1.0, %py
  %la0 = fmul double %omy, %w0
  %la1 = fmul double %py, %w2
  %wa = fadd double %la0, %la1
  %lb0 = fmul double %omy, %w1
  %lb1 = fmul double %py, %w3
  %wb = fadd double %lb0, %lb1
  %ux = call double @lml_invert_linear_sample_f64(double %px, double %wa, double %wb)
  %uy = call double @lml_invert_linear_sample_f64(double %py, double %w01, double %w23)
  %r0 = insertvalue %struct.LmlVec2d poison, double %ux, 0
  %r1 = insertvalue %struct.LmlVec2d %r0, double %uy, 1
  ret %struct.LmlVec2d %r1
}

; API: FP64: Build a piecewise-constant 1D distribution from double weights; free with `lml_pc1d_free_f64`.
define dso_local i32 @lml_pc1d_init_sequential_f64(ptr noalias captures(address_is_null) %pc, ptr noalias captures(address_is_null) %values, i32 %n, double %min_v, double %max_v) nounwind {
entry:
  %pc_null = icmp eq ptr %pc, null
  br i1 %pc_null, label %ret_zero, label %chk_args
ret_zero:
  ret i32 0
chk_args:
  store %struct.LmlPiecewiseConstant1Dd zeroinitializer, ptr %pc, align 8
  %n_le0 = icmp sle i32 %n, 0
  %n_hi = icmp sgt i32 %n, 134217727
  %v_null = icmp eq ptr %values, null
  %bad0 = or i1 %n_le0, %n_hi
  %bad = or i1 %bad0, %v_null
  br i1 %bad, label %ret_zero, label %do_alloc
do_alloc:
  %n64 = zext i32 %n to i64
  %fbytes = shl i64 %n64, 3
  %np1 = add i64 %n64, 1
  %cbytes = shl i64 %np1, 3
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
  %span = fsub double %max_v, %min_v
  %nf = sitofp i32 %n to double
  store double 0.0, ptr %cdf, align 8
  br label %sum_loop
sum_loop:
  %i = phi i64 [ 0, %build ], [ %i1, %sum_loop ]
  %acc = phi double [ 0.0, %build ], [ %acc1, %sum_loop ]
  %sp = getelementptr double, ptr %values, i64 %i
  %v0 = load double, ptr %sp, align 8
  %av = call double @llvm.fabs.f64(double %v0)
  %fp = getelementptr double, ptr %func, i64 %i
  store double %av, ptr %fp, align 8
  %scaled = fmul double %av, %span
  %area = fdiv double %scaled, %nf
  %acc1 = fadd double %acc, %area
  %i1 = add i64 %i, 1
  %cp = getelementptr double, ptr %cdf, i64 %i1
  store double %acc1, ptr %cp, align 8
  %more = icmp slt i64 %i1, %n64
  br i1 %more, label %sum_loop, label %norm_start
norm_start:
  %is_z = fcmp oeq double %acc1, 0.0
  br label %norm_loop
norm_loop:
  %j = phi i64 [ 1, %norm_start ], [ %j1, %norm_loop ]
  %cjp = getelementptr double, ptr %cdf, i64 %j
  %cj = load double, ptr %cjp, align 8
  %jf = sitofp i64 %j to double
  %uni = fdiv double %jf, %nf
  %nor = fdiv double %cj, %acc1
  %nv = select i1 %is_z, double %uni, double %nor
  store double %nv, ptr %cjp, align 8
  %j1 = add i64 %j, 1
  %nmore = icmp sle i64 %j1, %n64
  br i1 %nmore, label %norm_loop, label %finish
finish:
  %p0 = getelementptr %struct.LmlPiecewiseConstant1Dd, ptr %pc, i64 0, i32 0
  %p1 = getelementptr %struct.LmlPiecewiseConstant1Dd, ptr %pc, i64 0, i32 1
  %p2 = getelementptr %struct.LmlPiecewiseConstant1Dd, ptr %pc, i64 0, i32 2
  %p3 = getelementptr %struct.LmlPiecewiseConstant1Dd, ptr %pc, i64 0, i32 3
  %p4 = getelementptr %struct.LmlPiecewiseConstant1Dd, ptr %pc, i64 0, i32 4
  %p5 = getelementptr %struct.LmlPiecewiseConstant1Dd, ptr %pc, i64 0, i32 5
  store ptr %func, ptr %p0, align 8
  store ptr %cdf, ptr %p1, align 8
  store double %min_v, ptr %p2, align 8
  store double %max_v, ptr %p3, align 8
  store double %acc1, ptr %p4, align 8
  store i32 %n, ptr %p5, align 8
  ret i32 1
}

; API: FP64: Release owned double CDF and function storage for a PiecewiseConstant1Dd.
define dso_local void @lml_pc1d_free_f64(ptr captures(none) %pc) nounwind {
entry:
  %p0 = getelementptr %struct.LmlPiecewiseConstant1Dd, ptr %pc, i64 0, i32 0
  %p1 = getelementptr %struct.LmlPiecewiseConstant1Dd, ptr %pc, i64 0, i32 1
  %f = load ptr, ptr %p0, align 8
  %c = load ptr, ptr %p1, align 8
  call void @lml_free(ptr %f)
  call void @lml_free(ptr %c)
  store ptr null, ptr %p0, align 8
  store ptr null, ptr %p1, align 8
  ret void
}

; API: FP64: Sample a live double piecewise-constant 1D distribution returning value and optional PDF/offset.
define dso_local double @lml_pc1d_sample_f64(ptr noalias captures(none) %pc, double %u, ptr noalias captures(address_is_null) %out_pdf, ptr noalias captures(address_is_null) %out_off) nounwind memory(read, argmem: readwrite) {
entry:
  %p0 = getelementptr %struct.LmlPiecewiseConstant1Dd, ptr %pc, i64 0, i32 0
  %p1 = getelementptr %struct.LmlPiecewiseConstant1Dd, ptr %pc, i64 0, i32 1
  %p2 = getelementptr %struct.LmlPiecewiseConstant1Dd, ptr %pc, i64 0, i32 2
  %p3 = getelementptr %struct.LmlPiecewiseConstant1Dd, ptr %pc, i64 0, i32 3
  %p4 = getelementptr %struct.LmlPiecewiseConstant1Dd, ptr %pc, i64 0, i32 4
  %p5 = getelementptr %struct.LmlPiecewiseConstant1Dd, ptr %pc, i64 0, i32 5
  %func = load ptr, ptr %p0, align 8
  %cdf = load ptr, ptr %p1, align 8
  %min_v = load double, ptr %p2, align 8
  %max_v = load double, ptr %p3, align 8
  %fint = load double, ptr %p4, align 8
  %n = load i32, ptr %p5, align 8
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
  store double 0.0, ptr %out_pdf, align 8
  br label %ret_min_e
ret_min_e:
  ret double %min_v
do_sample:
  %np1 = add i32 %n, 1
  %off = call i32 @lml_find_interval_f64(i32 %np1, ptr %cdf, double %u)
  %has_off = icmp ne ptr %out_off, null
  br i1 %has_off, label %st_off, label %calc
st_off:
  store i32 %off, ptr %out_off, align 4
  br label %calc
calc:
  %o64 = sext i32 %off to i64
  %cp0 = getelementptr double, ptr %cdf, i64 %o64
  %o1 = add i64 %o64, 1
  %cp1 = getelementptr double, ptr %cdf, i64 %o1
  %c0 = load double, ptr %cp0, align 8
  %c1 = load double, ptr %cp1, align 8
  %du0 = fsub double %u, %c0
  %dc = fsub double %c1, %c0
  %pos_dc = fcmp ogt double %dc, 0.0
  %du_q = fdiv double %du0, %dc
  %du = select i1 %pos_dc, double %du_q, double %du0
  %has_pdf = icmp ne ptr %out_pdf, null
  br i1 %has_pdf, label %st_pdf, label %ret_val
st_pdf:
  %fp = getelementptr double, ptr %func, i64 %o64
  %fv = load double, ptr %fp, align 8
  %pos_fi = fcmp ogt double %fint, 0.0
  %pdf_q = fdiv double %fv, %fint
  %pdf = select i1 %pos_fi, double %pdf_q, double 0.0
  store double %pdf, ptr %out_pdf, align 8
  br label %ret_val
ret_val:
  %of = sitofp i32 %off to double
  %nf = sitofp i32 %n to double
  %t0 = fadd double %of, %du
  %t = fdiv double %t0, %nf
  %omt = fsub double 1.0, %t
  %r0 = fmul double %omt, %min_v
  %r1 = fmul double %t, %max_v
  %res = fadd double %r0, %r1
  ret double %res
}

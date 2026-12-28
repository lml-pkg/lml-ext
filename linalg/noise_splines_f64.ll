; lml-ext/linalg (noise_splines_f64.ll) -- Portable Zero-CRT FP64 3D Perlin noise
; and cubic Bezier curve evaluation.

%struct.LmlVec3d = type { double, double, double }

declare %struct.LmlVec3d @lml_vec3_make_f64(double, double, double) memory(none)
declare double @llvm.fabs.f64(double)
declare double @lml_floor(double) memory(none)
declare double @lml_lerp_f64(double, double, double) memory(none)

@g_perm = private unnamed_addr constant [512 x i8] [
  i8 151, i8 160, i8 137, i8 91, i8 90, i8 15, i8 131, i8 13, i8 201, i8 95, i8 96, i8 53, i8 194, i8 233, i8 7, i8 225,
  i8 140, i8 36, i8 103, i8 30, i8 69, i8 142, i8 8, i8 99, i8 37, i8 240, i8 21, i8 10, i8 23, i8 190, i8 6, i8 148,
  i8 247, i8 120, i8 234, i8 75, i8 0, i8 26, i8 197, i8 62, i8 94, i8 252, i8 219, i8 203, i8 117, i8 35, i8 11, i8 32,
  i8 57, i8 177, i8 33, i8 88, i8 237, i8 149, i8 56, i8 87, i8 174, i8 20, i8 125, i8 136, i8 171, i8 168, i8 68, i8 175,
  i8 74, i8 165, i8 71, i8 134, i8 139, i8 48, i8 27, i8 166, i8 77, i8 146, i8 158, i8 231, i8 83, i8 111, i8 229, i8 122,
  i8 60, i8 211, i8 133, i8 230, i8 220, i8 105, i8 92, i8 41, i8 55, i8 46, i8 245, i8 40, i8 244, i8 102, i8 143, i8 54,
  i8 65, i8 25, i8 63, i8 161, i8 1, i8 216, i8 80, i8 73, i8 209, i8 76, i8 132, i8 187, i8 208, i8 89, i8 18, i8 169,
  i8 200, i8 196, i8 135, i8 130, i8 116, i8 188, i8 159, i8 86, i8 164, i8 100, i8 109, i8 198, i8 173, i8 186, i8 3, i8 64,
  i8 52, i8 217, i8 226, i8 250, i8 124, i8 123, i8 5, i8 202, i8 38, i8 147, i8 118, i8 126, i8 255, i8 82, i8 85, i8 212,
  i8 207, i8 206, i8 59, i8 227, i8 47, i8 16, i8 58, i8 17, i8 182, i8 189, i8 28, i8 42, i8 223, i8 183, i8 170, i8 213,
  i8 119, i8 248, i8 152, i8 2, i8 44, i8 154, i8 163, i8 70, i8 221, i8 153, i8 101, i8 155, i8 167, i8 43, i8 172, i8 9,
  i8 129, i8 22, i8 39, i8 253, i8 19, i8 98, i8 108, i8 110, i8 79, i8 113, i8 224, i8 232, i8 178, i8 185, i8 112, i8 104,
  i8 218, i8 246, i8 97, i8 228, i8 251, i8 34, i8 242, i8 193, i8 238, i8 210, i8 144, i8 12, i8 191, i8 179, i8 162, i8 241,
  i8 81, i8 51, i8 145, i8 235, i8 249, i8 14, i8 239, i8 107, i8 49, i8 192, i8 214, i8 31, i8 181, i8 199, i8 106, i8 157,
  i8 184, i8 84, i8 204, i8 176, i8 115, i8 121, i8 50, i8 45, i8 127, i8 4, i8 150, i8 254, i8 138, i8 236, i8 205, i8 93,
  i8 222, i8 114, i8 67, i8 29, i8 24, i8 72, i8 243, i8 141, i8 128, i8 195, i8 78, i8 66, i8 215, i8 61, i8 156, i8 180,
  i8 151, i8 160, i8 137, i8 91, i8 90, i8 15, i8 131, i8 13, i8 201, i8 95, i8 96, i8 53, i8 194, i8 233, i8 7, i8 225,
  i8 140, i8 36, i8 103, i8 30, i8 69, i8 142, i8 8, i8 99, i8 37, i8 240, i8 21, i8 10, i8 23, i8 190, i8 6, i8 148,
  i8 247, i8 120, i8 234, i8 75, i8 0, i8 26, i8 197, i8 62, i8 94, i8 252, i8 219, i8 203, i8 117, i8 35, i8 11, i8 32,
  i8 57, i8 177, i8 33, i8 88, i8 237, i8 149, i8 56, i8 87, i8 174, i8 20, i8 125, i8 136, i8 171, i8 168, i8 68, i8 175,
  i8 74, i8 165, i8 71, i8 134, i8 139, i8 48, i8 27, i8 166, i8 77, i8 146, i8 158, i8 231, i8 83, i8 111, i8 229, i8 122,
  i8 60, i8 211, i8 133, i8 230, i8 220, i8 105, i8 92, i8 41, i8 55, i8 46, i8 245, i8 40, i8 244, i8 102, i8 143, i8 54,
  i8 65, i8 25, i8 63, i8 161, i8 1, i8 216, i8 80, i8 73, i8 209, i8 76, i8 132, i8 187, i8 208, i8 89, i8 18, i8 169,
  i8 200, i8 196, i8 135, i8 130, i8 116, i8 188, i8 159, i8 86, i8 164, i8 100, i8 109, i8 198, i8 173, i8 186, i8 3, i8 64,
  i8 52, i8 217, i8 226, i8 250, i8 124, i8 123, i8 5, i8 202, i8 38, i8 147, i8 118, i8 126, i8 255, i8 82, i8 85, i8 212,
  i8 207, i8 206, i8 59, i8 227, i8 47, i8 16, i8 58, i8 17, i8 182, i8 189, i8 28, i8 42, i8 223, i8 183, i8 170, i8 213,
  i8 119, i8 248, i8 152, i8 2, i8 44, i8 154, i8 163, i8 70, i8 221, i8 153, i8 101, i8 155, i8 167, i8 43, i8 172, i8 9,
  i8 129, i8 22, i8 39, i8 253, i8 19, i8 98, i8 108, i8 110, i8 79, i8 113, i8 224, i8 232, i8 178, i8 185, i8 112, i8 104,
  i8 218, i8 246, i8 97, i8 228, i8 251, i8 34, i8 242, i8 193, i8 238, i8 210, i8 144, i8 12, i8 191, i8 179, i8 162, i8 241,
  i8 81, i8 51, i8 145, i8 235, i8 249, i8 14, i8 239, i8 107, i8 49, i8 192, i8 214, i8 31, i8 181, i8 199, i8 106, i8 157,
  i8 184, i8 84, i8 204, i8 176, i8 115, i8 121, i8 50, i8 45, i8 127, i8 4, i8 150, i8 254, i8 138, i8 236, i8 205, i8 93,
  i8 222, i8 114, i8 67, i8 29, i8 24, i8 72, i8 243, i8 141, i8 128, i8 195, i8 78, i8 66, i8 215, i8 61, i8 156, i8 180
], align 1

define internal double @perlin_weight_f64(double %t) nounwind memory(none) {
entry:
  %t2 = fmul double %t, %t
  %t3 = fmul double %t2, %t
  %a = fmul double %t, 6.0
  %b = fsub double %a, 15.0
  %c = fmul double %t, %b
  %d = fadd double %c, 10.0
  %r = fmul double %t3, %d
  ret double %r
}

define internal double @perlin_grad_f64(i32 %x, i32 %y, i32 %z, double %dx, double %dy, double %dz) nounwind memory(read) {
entry:
  %xm = and i32 %x, 255
  %ym = and i32 %y, 255
  %zm = and i32 %z, 255
  %x64 = zext i32 %xm to i64
  %px = getelementptr [512 x i8], ptr @g_perm, i64 0, i64 %x64
  %h0b = load i8, ptr %px, align 1
  %h0 = zext i8 %h0b to i32
  %i1 = add i32 %h0, %ym
  %i1_64 = zext i32 %i1 to i64
  %py = getelementptr [512 x i8], ptr @g_perm, i64 0, i64 %i1_64
  %h1b = load i8, ptr %py, align 1
  %h1 = zext i8 %h1b to i32
  %i2 = add i32 %h1, %zm
  %i2_64 = zext i32 %i2 to i64
  %pz = getelementptr [512 x i8], ptr @g_perm, i64 0, i64 %i2_64
  %h2b = load i8, ptr %pz, align 1
  %h = and i8 %h2b, 15
  %lt8 = icmp ult i8 %h, 8
  %u = select i1 %lt8, double %dx, double %dy
  %lt4 = icmp ult i8 %h, 4
  %eq12 = icmp eq i8 %h, 12
  %eq14 = icmp eq i8 %h, 14
  %e1214 = or i1 %eq12, %eq14
  %v0 = select i1 %e1214, double %dx, double %dz
  %v = select i1 %lt4, double %dy, double %v0
  %b0 = and i8 %h, 1
  %b1 = and i8 %h, 2
  %neg_u = icmp ne i8 %b0, 0
  %neg_v = icmp ne i8 %b1, 0
  %nu = fneg double %u
  %nv = fneg double %v
  %su = select i1 %neg_u, double %nu, double %u
  %sv = select i1 %neg_v, double %nv, double %v
  %res = fadd double %su, %sv
  ret double %res
}

; API: FP64: Evaluate coherent 3D gradient Perlin noise at double coordinates.
define dso_local double @lml_perlin_noise3_f64(double %x, double %y, double %z) nounwind memory(read) {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %ay = call double @llvm.fabs.f64(double %y)
  %az = call double @llvm.fabs.f64(double %z)
  %bx = fcmp uge double %ax, +inf
  %by = fcmp uge double %ay, +inf
  %bz = fcmp uge double %az, +inf
  %bxy = or i1 %bx, %by
  %bad = or i1 %bxy, %bz
  br i1 %bad, label %ret0, label %eval
ret0:
  ret double 0.0
eval:
  ; The lattice repeats every 256 cells. At |coordinate| >= 2^60
  ; all representable values are multiples of 256. Reduce only that
  ; axis and retain fractional coordinates on the other axes.
  %periodx = fcmp oge double %ax, f0x43B0000000000000
  %ux = select i1 %periodx, double 0.0, double %x
  %periody = fcmp oge double %ay, f0x43B0000000000000
  %uy = select i1 %periody, double 0.0, double %y
  %periodz = fcmp oge double %az, f0x43B0000000000000
  %uz = select i1 %periodz, double 0.0, double %z
  %fx = call double @lml_floor(double %ux)
  %fy = call double @lml_floor(double %uy)
  %fz = call double @lml_floor(double %uz)
  %cellx = fptosi double %fx to i64
  %ix = trunc i64 %cellx to i32
  %celly = fptosi double %fy to i64
  %iy = trunc i64 %celly to i32
  %cellz = fptosi double %fz to i64
  %iz = trunc i64 %cellz to i32
  %dx = fsub double %ux, %fx
  %dy = fsub double %uy, %fy
  %dz = fsub double %uz, %fz
  %dx1 = fsub double %dx, 1.0
  %dy1 = fsub double %dy, 1.0
  %dz1 = fsub double %dz, 1.0
  %ix1 = add i32 %ix, 1
  %iy1 = add i32 %iy, 1
  %iz1 = add i32 %iz, 1
  %wx = call double @perlin_weight_f64(double %dx)
  %wy = call double @perlin_weight_f64(double %dy)
  %wz = call double @perlin_weight_f64(double %dz)
  %g000 = call double @perlin_grad_f64(i32 %ix, i32 %iy, i32 %iz, double %dx, double %dy, double %dz)
  %g100 = call double @perlin_grad_f64(i32 %ix1, i32 %iy, i32 %iz, double %dx1, double %dy, double %dz)
  %g010 = call double @perlin_grad_f64(i32 %ix, i32 %iy1, i32 %iz, double %dx, double %dy1, double %dz)
  %g110 = call double @perlin_grad_f64(i32 %ix1, i32 %iy1, i32 %iz, double %dx1, double %dy1, double %dz)
  %g001 = call double @perlin_grad_f64(i32 %ix, i32 %iy, i32 %iz1, double %dx, double %dy, double %dz1)
  %g101 = call double @perlin_grad_f64(i32 %ix1, i32 %iy, i32 %iz1, double %dx1, double %dy, double %dz1)
  %g011 = call double @perlin_grad_f64(i32 %ix, i32 %iy1, i32 %iz1, double %dx, double %dy1, double %dz1)
  %g111 = call double @perlin_grad_f64(i32 %ix1, i32 %iy1, i32 %iz1, double %dx1, double %dy1, double %dz1)
  %x00 = call double @lml_lerp_f64(double %wx, double %g000, double %g100)
  %x10 = call double @lml_lerp_f64(double %wx, double %g010, double %g110)
  %x01 = call double @lml_lerp_f64(double %wx, double %g001, double %g101)
  %x11 = call double @lml_lerp_f64(double %wx, double %g011, double %g111)
  %y0 = call double @lml_lerp_f64(double %wy, double %x00, double %x10)
  %y1 = call double @lml_lerp_f64(double %wy, double %x01, double %x11)
  %res = call double @lml_lerp_f64(double %wz, double %y0, double %y1)
  ret double %res
}

; Restore the exponent after scaling the point or derivative by 2^128.
; The left term gives the sign of the derivative in the weight 1-t.
define internal double @bezier_restore(double %scaled, double %left, double %t) nounwind memory(none) {
entry:
  %rounded = fmul double %scaled, f0x37F0000000000000
  ; When 1-t rounds to one, its missing -t is still enough to
  ; break a subnormal tie. Half a scaled unit is 2^-947.
  %rescaled = fmul double %rounded, f0x47F0000000000000
  %error = fsub double %scaled, %rescaled
  %lower = fcmp oeq double %error, f0x84C0000000000000
  %upper = fcmp oeq double %error, f0x04C0000000000000
  %positive = fcmp ogt double %left, 0.0
  %negative = fcmp olt double %left, 0.0
  %down = and i1 %lower, %positive
  %up = and i1 %upper, %negative
  %tie = or i1 %down, %up
  %inside = fcmp ogt double %t, 0.0
  %unit = fcmp ole double %t, f0x3C90000000000000
  %lost = and i1 %inside, %unit
  %adjust = and i1 %tie, %lost
  %other = fadd double %scaled, %error
  %chosen = select i1 %adjust, double %other, double %scaled
  %restored = fmul double %chosen, f0x37F0000000000000
  ret double %restored
}

define internal { double, double } @bezier_tangent(double %p0, double %p1, double %p2, double %p3, double %t, double %boost) nounwind memory(none) alwaysinline {
entry:
  %s = fsub double 1.0, %t
  %d0 = fsub double %p1, %p0
  %d1 = fsub double %p2, %p1
  %d2 = fsub double %p3, %p2
  %sb = fmul double %s, %boost
  %tb = fmul double %t, %boost
  %ss = fmul double %sb, %s
  %st = fmul double %sb, %t
  ; If t^2 would be subnormal, multiply the difference first.
  %at = call double @llvm.fabs.f64(double %t)
  %small_t = fcmp olt double %at, f0x2000000000000000 ; 2^-511
  %lhs = select i1 %small_t, double %d2, double %t
  %rhs = select i1 %small_t, double %t, double %d2
  %pair = fmul double %tb, %lhs
  %mid = fmul double %st, 2.0
  %x = fmul double %ss, %d0
  %y = fmul double %mid, %d1
  %z = fmul double %pair, %rhs
  %xy = fadd double %x, %y
  %sum = fadd double %xy, %z
  %der = fmul double %sum, 3.0
  ; At 1-t = 1, the sign of the missing weight correction is
  ; determined by x + y/2. The ordinary path needs only the value.
  %half = fmul double %y, 0.5
  %left = fadd double %x, %half
  %head = insertvalue { double, double } poison, double %der, 0
  %pair_out = insertvalue { double, double } %head, double %left, 1
  ret { double, double } %pair_out
}

define internal double @bezier_derivative_f64(double %p0, double %p1, double %p2, double %p3, double %t) nounwind memory(none) alwaysinline {
entry:
  %direct_pair = call { double, double } @bezier_tangent(double %p0, double %p1, double %p2, double %p3, double %t, double 1.0)
  %direct = extractvalue { double, double } %direct_pair, 0
  %abs = call double @llvm.fabs.f64(double %direct)
  %bad = fcmp uge double %abs, +inf
  %tiny = fcmp olt double %abs, f0x03F0000000000000
  %retry = or i1 %bad, %tiny
  br i1 %retry, label %check, label %regular
regular:
  ret double %direct
check:
  ; At an endpoint an unrelated difference can overflow, even when
  ; the requested tangent is small and representable.
  %at0 = fcmp oeq double %t, 0.0
  br i1 %at0, label %start, label %end_test
start:
  %first = fsub double %p1, %p0
  %v0 = fmul double %first, 3.0
  ret double %v0
end_test:
  %at1 = fcmp oeq double %t, 1.0
  br i1 %at1, label %end, label %interior
end:
  %last = fsub double %p3, %p2
  %v1 = fmul double %last, 3.0
  ret double %v1
interior:
  ; One eighth leaves room for both the difference and factor of three.
  ; For a tiny result, scale the weights instead of the control
  ; points, which may be large. Restore the exponent after the 3.
  %scale = select i1 %tiny, double 1.0, double 0.125
  %boost = select i1 %tiny, double f0x47F0000000000000, double 1.0
  %q0 = fmul double %p0, %scale
  %q1 = fmul double %p1, %scale
  %q2 = fmul double %p2, %scale
  %q3 = fmul double %p3, %scale
  %pair = call { double, double } @bezier_tangent(double %q0, double %q1, double %q2, double %q3, double %t, double %boost)
  %scaled = extractvalue { double, double } %pair, 0
  br i1 %tiny, label %restore, label %large
large:
  %back = fmul double %scaled, 8.0
  ret double %back
restore:
  %left = extractvalue { double, double } %pair, 1
  %value = call double @bezier_restore(double %scaled, double %left, double %t)
  ; Scaling must not disturb exact cancellation of large terms.
  %magnitude = call double @llvm.fabs.f64(double %value)
  %overflow = fcmp uge double %magnitude, +inf
  %result = select i1 %overflow, double %direct, double %value
  ret double %result
}

; Keep the de Casteljau operation order for ordinary coordinates.
define internal double @bezier_mix(double %a, double %b, double %s, double %t) nounwind memory(none) alwaysinline {
entry:
  %x = fmul double %a, %s
  %y = fmul double %b, %t
  %sum = fadd double %x, %y
  ret double %sum
}

; Scale each coordinate separately. A large X cannot suppress a tiny Y.
define internal { double, double } @bezier_eval(double %p0, double %p1, double %p2, double %p3, double %t, double %boost) nounwind memory(none) alwaysinline {
entry:
  %s = fsub double 1.0, %t
  ; With a tiny t, carry the scale only on the left edge of the
  ; de Casteljau triangle. No large right-hand control is scaled.
  %sb = fmul double %s, %boost
  %tb = fmul double %t, %boost
  %q0 = call double @bezier_mix(double %p0, double %p1, double %sb, double %tb)
  %q1 = call double @bezier_mix(double %p1, double %p2, double %s, double %t)
  %q2 = call double @bezier_mix(double %p2, double %p3, double %s, double %t)
  %r0 = call double @bezier_mix(double %q0, double %q1, double %s, double %tb)
  %r1 = call double @bezier_mix(double %q1, double %q2, double %s, double %t)
  %v0 = call double @bezier_mix(double %r0, double %r1, double %s, double %tb)
  %first = insertvalue { double, double } poison, double %v0, 0
  %both = insertvalue { double, double } %first, double %r0, 1
  ret { double, double } %both
}

define internal double @bezier_point(double %p0, double %p1, double %p2, double %p3, double %t) nounwind memory(none) alwaysinline {
entry:
  %eq01 = fcmp oeq double %p0, %p1
  %eq23 = fcmp oeq double %p2, %p3
  %eq02 = fcmp oeq double %p0, %p2
  %pairs = and i1 %eq01, %eq23
  %same = and i1 %pairs, %eq02
  br i1 %same, label %constant, label %evaluate
constant:
  ret double %p0
evaluate:
  %regular_pair = call { double, double } @bezier_eval(double %p0, double %p1, double %p2, double %p3, double %t, double 1.0)
  %point = extractvalue { double, double } %regular_pair, 0
  %abs = call double @llvm.fabs.f64(double %point)
  %small = fcmp olt double %abs, f0x03F0000000000000
  br i1 %small, label %scale, label %regular
regular:
  ret double %point
scale:
  %at = call double @llvm.fabs.f64(double %t)
  %near = fcmp olt double %at, f0x37F0000000000000
  %factor = select i1 %near, double 1.0, double f0x47F0000000000000
  %boost = select i1 %near, double f0x47F0000000000000, double 1.0
  %a0 = fmul double %p0, %factor
  %a1 = fmul double %p1, %factor
  %a2 = fmul double %p2, %factor
  %a3 = fmul double %p3, %factor
  %scaled_pair = call { double, double } @bezier_eval(double %a0, double %a1, double %a2, double %a3, double %t, double %boost)
  %scaled = extractvalue { double, double } %scaled_pair, 0
  %left = extractvalue { double, double } %scaled_pair, 1
  %restored = call double @bezier_restore(double %scaled, double %left, double %t)
  %magnitude = call double @llvm.fabs.f64(double %restored)
  %finite = fcmp olt double %magnitude, +inf
  %result = select i1 %finite, double %restored, double %point
  ret double %result
}

; API: FP64: Evaluate four double cubic Bezier control points at parameter u with optional derivative.
define dso_local %struct.LmlVec3d @lml_eval_cubic_bezier_f64(ptr captures(none) %cp4, double %u, ptr captures(address_is_null) %out_deriv) nounwind memory(argmem: readwrite) {
entry:
  %p0 = load %struct.LmlVec3d, ptr %cp4, align 8
  %cp1p = getelementptr %struct.LmlVec3d, ptr %cp4, i64 1
  %p1 = load %struct.LmlVec3d, ptr %cp1p, align 8
  %cp2p = getelementptr %struct.LmlVec3d, ptr %cp4, i64 2
  %p2 = load %struct.LmlVec3d, ptr %cp2p, align 8
  %cp3p = getelementptr %struct.LmlVec3d, ptr %cp4, i64 3
  %p3 = load %struct.LmlVec3d, ptr %cp3p, align 8
  %p0x = extractvalue %struct.LmlVec3d %p0, 0
  %p1x = extractvalue %struct.LmlVec3d %p1, 0
  %p2x = extractvalue %struct.LmlVec3d %p2, 0
  %p3x = extractvalue %struct.LmlVec3d %p3, 0
  %p0y = extractvalue %struct.LmlVec3d %p0, 1
  %p1y = extractvalue %struct.LmlVec3d %p1, 1
  %p2y = extractvalue %struct.LmlVec3d %p2, 1
  %p3y = extractvalue %struct.LmlVec3d %p3, 1
  %p0z = extractvalue %struct.LmlVec3d %p0, 2
  %p1z = extractvalue %struct.LmlVec3d %p1, 2
  %p2z = extractvalue %struct.LmlVec3d %p2, 2
  %p3z = extractvalue %struct.LmlVec3d %p3, 2
  %has_d = icmp ne ptr %out_deriv, null
  br i1 %has_d, label %emit_d, label %final_pt
emit_d:
  %dx = call double @bezier_derivative_f64(double %p0x, double %p1x, double %p2x, double %p3x, double %u)
  %dy = call double @bezier_derivative_f64(double %p0y, double %p1y, double %p2y, double %p3y, double %u)
  %dz = call double @bezier_derivative_f64(double %p0z, double %p1z, double %p2z, double %p3z, double %u)
  %der = call %struct.LmlVec3d @lml_vec3_make_f64(double %dx, double %dy, double %dz)
  store %struct.LmlVec3d %der, ptr %out_deriv, align 8
  br label %final_pt
final_pt:
  %vx = call double @bezier_point(double %p0x, double %p1x, double %p2x, double %p3x, double %u)
  %vy = call double @bezier_point(double %p0y, double %p1y, double %p2y, double %p3y, double %u)
  %vz = call double @bezier_point(double %p0z, double %p1z, double %p2z, double %p3z, double %u)
  %pt = call %struct.LmlVec3d @lml_vec3_make_f64(double %vx, double %vy, double %vz)
  ret %struct.LmlVec3d %pt
}

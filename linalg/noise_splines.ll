; lml-ext/linalg (noise_splines.ll) -- Portable Zero-CRT 3D Perlin noise
; and cubic Bezier curve evaluation (with optional analytical derivative).

%struct.LmlVec3f = type { float, float, float }

declare %struct.LmlVec3f @lml_vec3_make(float, float, float)
declare float @llvm.fabs.f32(float)
declare float @lml_floorf(float)
declare float @lml_lerpf(float, float, float)

; Ken Perlin's exact 256-entry permutation table (duplicated to 512 for branchless wrap)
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

define internal float @perlin_weight(float %t) nounwind memory(none) {
entry:
  %t3 = fmul float %t, %t
  %t3b = fmul float %t3, %t
  %a = fmul float %t, 6.0
  %b = fsub float %a, 15.0
  %c = fmul float %t, %b
  %d = fadd float %c, 10.0
  %r = fmul float %t3b, %d
  ret float %r
}

define internal float @perlin_grad(i32 %x, i32 %y, i32 %z, float %dx, float %dy, float %dz) nounwind memory(read) {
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
  %u = select i1 %lt8, float %dx, float %dy
  %lt4 = icmp ult i8 %h, 4
  %eq12 = icmp eq i8 %h, 12
  %eq14 = icmp eq i8 %h, 14
  %e1214 = or i1 %eq12, %eq14
  %v0 = select i1 %e1214, float %dx, float %dz
  %v = select i1 %lt4, float %dy, float %v0
  %b0 = and i8 %h, 1
  %b1 = and i8 %h, 2
  %neg_u = icmp ne i8 %b0, 0
  %neg_v = icmp ne i8 %b1, 0
  %nu = fneg float %u
  %nv = fneg float %v
  %su = select i1 %neg_u, float %nu, float %u
  %sv = select i1 %neg_v, float %nv, float %v
  %res = fadd float %su, %sv
  ret float %res
}

; API: Evaluate coherent gradient noise at continuous 3D coordinates. The result is not a normalized probability.
define dso_local float @lml_perlin_noise3(float %x, float %y, float %z) nounwind memory(read) {
entry:
  %ax = call float @llvm.fabs.f32(float %x)
  %ay = call float @llvm.fabs.f32(float %y)
  %az = call float @llvm.fabs.f32(float %z)
  %bx = fcmp uge float %ax, +inf
  %by = fcmp uge float %ay, +inf
  %bz = fcmp uge float %az, +inf
  %bxy = or i1 %bx, %by
  %bad = or i1 %bxy, %bz
  br i1 %bad, label %ret0, label %eval
ret0:
  ret float 0.0
eval:
  ; The lattice repeats every 256 cells. At |coordinate| >= 2^31
  ; all representable values are multiples of 256. Reduce only that
  ; axis and retain fractional coordinates on the other axes.
  %periodx = fcmp oge float %ax, f0x4F000000
  %ux = select i1 %periodx, float 0.0, float %x
  %periody = fcmp oge float %ay, f0x4F000000
  %uy = select i1 %periody, float 0.0, float %y
  %periodz = fcmp oge float %az, f0x4F000000
  %uz = select i1 %periodz, float 0.0, float %z
  %fx = call float @lml_floorf(float %ux)
  %fy = call float @lml_floorf(float %uy)
  %fz = call float @lml_floorf(float %uz)
  %ix = fptosi float %fx to i32
  %iy = fptosi float %fy to i32
  %iz = fptosi float %fz to i32
  %dx = fsub float %ux, %fx
  %dy = fsub float %uy, %fy
  %dz = fsub float %uz, %fz
  %dx1 = fsub float %dx, 1.0
  %dy1 = fsub float %dy, 1.0
  %dz1 = fsub float %dz, 1.0
  %ix1 = add i32 %ix, 1
  %iy1 = add i32 %iy, 1
  %iz1 = add i32 %iz, 1
  %wx = call float @perlin_weight(float %dx)
  %wy = call float @perlin_weight(float %dy)
  %wz = call float @perlin_weight(float %dz)
  %g000 = call float @perlin_grad(i32 %ix, i32 %iy, i32 %iz, float %dx, float %dy, float %dz)
  %g100 = call float @perlin_grad(i32 %ix1, i32 %iy, i32 %iz, float %dx1, float %dy, float %dz)
  %g010 = call float @perlin_grad(i32 %ix, i32 %iy1, i32 %iz, float %dx, float %dy1, float %dz)
  %g110 = call float @perlin_grad(i32 %ix1, i32 %iy1, i32 %iz, float %dx1, float %dy1, float %dz)
  %g001 = call float @perlin_grad(i32 %ix, i32 %iy, i32 %iz1, float %dx, float %dy, float %dz1)
  %g101 = call float @perlin_grad(i32 %ix1, i32 %iy, i32 %iz1, float %dx1, float %dy, float %dz1)
  %g011 = call float @perlin_grad(i32 %ix, i32 %iy1, i32 %iz1, float %dx, float %dy1, float %dz1)
  %g111 = call float @perlin_grad(i32 %ix1, i32 %iy1, i32 %iz1, float %dx1, float %dy1, float %dz1)
  %x00 = call float @lml_lerpf(float %wx, float %g000, float %g100)
  %x10 = call float @lml_lerpf(float %wx, float %g010, float %g110)
  %x01 = call float @lml_lerpf(float %wx, float %g001, float %g101)
  %x11 = call float @lml_lerpf(float %wx, float %g011, float %g111)
  %y0 = call float @lml_lerpf(float %wy, float %x00, float %x10)
  %y1 = call float @lml_lerpf(float %wy, float %x01, float %x11)
  %res = call float @lml_lerpf(float %wz, float %y0, float %y1)
  ret float %res
}

; Only the sign of the rounding error matters at a subnormal tie.
define internal float @bezier_narrow(double %value, double %excess) nounwind memory(none) {
entry:
  %rounded = fptrunc double %value to float
  %wide = fpext float %rounded to double
  %error = fsub double %value, %wide
  %lower = fcmp oeq double %error, f0xB690000000000000 ; -2^-150
  %upper = fcmp oeq double %error, f0x3690000000000000
  %positive = fcmp ogt double %excess, 0.0
  %negative = fcmp olt double %excess, 0.0
  %down = and i1 %lower, %positive
  %up = and i1 %upper, %negative
  %adjust = or i1 %down, %up
  %other = fadd double %value, %error
  %alternate = fptrunc double %other to float
  %result = select i1 %adjust, float %alternate, float %rounded
  ret float %result
}

; Evaluate the quadratic derivative on differences before rounding positions.
define internal float @bezier_derivative(float %a, float %b, float %c, float %d, float %u) nounwind memory(none) {
entry:
  %p0 = fpext float %a to double
  %p1 = fpext float %b to double
  %p2 = fpext float %c to double
  %p3 = fpext float %d to double
  %t = fpext float %u to double
  %s = fsub double 1.0, %t
  %d0 = fsub double %p1, %p0
  %d1 = fsub double %p2, %p1
  %d2 = fsub double %p3, %p2
  %ss = fmul double %s, %s
  %st = fmul double %s, %t
  %tt = fmul double %t, %t
  %mid = fmul double %st, 2.0
  %x = fmul double %ss, %d0
  %y = fmul double %mid, %d1
  %z = fmul double %tt, %d2
  %xy = fadd double %x, %y
  %sum = fadd double %xy, %z
  %der = fmul double %sum, 3.0
  ; If 1-t rounded to one, the derivative in that weight has
  ; the sign of x + y/2. Its missing -t can break a tie.
  %positive = fcmp ogt double %t, 0.0
  %unit = fcmp oeq double %s, 1.0
  %lost = and i1 %positive, %unit
  br i1 %lost, label %check, label %regular
regular:
  %rounded = fptrunc double %der to float
  ret float %rounded
check:
  %half = fmul double %y, 0.5
  %left = fadd double %x, %half
  %r = call float @bezier_narrow(double %der, double %left)
  ret float %r
}

; Keep the de Casteljau operation order for ordinary coordinates.
define internal float @bezier_mix(float %a, float %b, float %s, float %t) nounwind memory(none) alwaysinline {
entry:
  %x = fmul float %a, %s
  %y = fmul float %b, %t
  %sum = fadd float %x, %y
  ret float %sum
}

define internal double @bezier_mix_wide(double %a, double %b, double %s, double %t) nounwind memory(none) alwaysinline {
entry:
  %x = fmul double %a, %s
  %y = fmul double %b, %t
  %sum = fadd double %x, %y
  ret double %sum
}

define internal float @bezier_point(float %p0, float %p1, float %p2, float %p3, float %t) nounwind memory(none) alwaysinline {
entry:
  %eq01 = fcmp oeq float %p0, %p1
  %eq23 = fcmp oeq float %p2, %p3
  %eq02 = fcmp oeq float %p0, %p2
  %pairs = and i1 %eq01, %eq23
  %same = and i1 %pairs, %eq02
  br i1 %same, label %constant, label %evaluate
constant:
  ret float %p0
evaluate:
  %s = fsub float 1.0, %t
  %q0 = call float @bezier_mix(float %p0, float %p1, float %s, float %t)
  %q1 = call float @bezier_mix(float %p1, float %p2, float %s, float %t)
  %q2 = call float @bezier_mix(float %p2, float %p3, float %s, float %t)
  %r0 = call float @bezier_mix(float %q0, float %q1, float %s, float %t)
  %r1 = call float @bezier_mix(float %q1, float %q2, float %s, float %t)
  %point = call float @bezier_mix(float %r0, float %r1, float %s, float %t)
  %abs = call float @llvm.fabs.f32(float %point)
  %small = fcmp olt float %abs, f0x10000000
  br i1 %small, label %scale, label %regular
regular:
  ret float %point
scale:
  ; Recompute tiny points before rounding the intermediate coordinates.
  %td = fpext float %t to double
  %sd = fsub double 1.0, %td
  %a = fpext float %p0 to double
  %b = fpext float %p1 to double
  %c = fpext float %p2 to double
  %d = fpext float %p3 to double
  %q0d = call double @bezier_mix_wide(double %a, double %b, double %sd, double %td)
  %q1d = call double @bezier_mix_wide(double %b, double %c, double %sd, double %td)
  %q2d = call double @bezier_mix_wide(double %c, double %d, double %sd, double %td)
  %r0d = call double @bezier_mix_wide(double %q0d, double %q1d, double %sd, double %td)
  %r1d = call double @bezier_mix_wide(double %q1d, double %q2d, double %sd, double %td)
  ; Retain the last addition's error for halfway rounding. When
  ; 1-t rounded to one, its missing term has the sign of -r0d.
  %x = fmul double %r0d, %sd
  %y = fmul double %r1d, %td
  %wide = fadd double %x, %y
  %yh = fsub double %wide, %x
  %xh = fsub double %wide, %yh
  %xe = fsub double %xh, %x
  %ye = fsub double %yh, %y
  %excess = fadd double %xe, %ye
  %unit = fcmp oeq double %sd, 1.0
  %sign = select i1 %unit, double %r0d, double %excess
  %result = call float @bezier_narrow(double %wide, double %sign)
  ret float %result
}

; Cubic Bezier evaluation at u in [0, 1] (also writes optional derivative if out_deriv != null)
; API: Evaluate four control points at parameter u in [0,1]. Optional derivative output is with respect to u, not arc length.
define dso_local %struct.LmlVec3f @lml_eval_cubic_bezier(ptr captures(none) %cp4, float %u, ptr captures(address_is_null) %out_deriv) nounwind memory(argmem: readwrite) {
entry:
  %p0 = load %struct.LmlVec3f, ptr %cp4, align 4
  %cp1p = getelementptr %struct.LmlVec3f, ptr %cp4, i64 1
  %p1 = load %struct.LmlVec3f, ptr %cp1p, align 4
  %cp2p = getelementptr %struct.LmlVec3f, ptr %cp4, i64 2
  %p2 = load %struct.LmlVec3f, ptr %cp2p, align 4
  %cp3p = getelementptr %struct.LmlVec3f, ptr %cp4, i64 3
  %p3 = load %struct.LmlVec3f, ptr %cp3p, align 4
  %p0x = extractvalue %struct.LmlVec3f %p0, 0
  %p1x = extractvalue %struct.LmlVec3f %p1, 0
  %p2x = extractvalue %struct.LmlVec3f %p2, 0
  %p3x = extractvalue %struct.LmlVec3f %p3, 0
  %p0y = extractvalue %struct.LmlVec3f %p0, 1
  %p1y = extractvalue %struct.LmlVec3f %p1, 1
  %p2y = extractvalue %struct.LmlVec3f %p2, 1
  %p3y = extractvalue %struct.LmlVec3f %p3, 1
  %p0z = extractvalue %struct.LmlVec3f %p0, 2
  %p1z = extractvalue %struct.LmlVec3f %p1, 2
  %p2z = extractvalue %struct.LmlVec3f %p2, 2
  %p3z = extractvalue %struct.LmlVec3f %p3, 2
  %has_d = icmp ne ptr %out_deriv, null
  br i1 %has_d, label %emit_d, label %final_pt
emit_d:
  %dx = call float @bezier_derivative(float %p0x, float %p1x, float %p2x, float %p3x, float %u)
  %dy = call float @bezier_derivative(float %p0y, float %p1y, float %p2y, float %p3y, float %u)
  %dz = call float @bezier_derivative(float %p0z, float %p1z, float %p2z, float %p3z, float %u)
  %der = call %struct.LmlVec3f @lml_vec3_make(float %dx, float %dy, float %dz)
  store %struct.LmlVec3f %der, ptr %out_deriv, align 4
  br label %final_pt
final_pt:
  %vx = call float @bezier_point(float %p0x, float %p1x, float %p2x, float %p3x, float %u)
  %vy = call float @bezier_point(float %p0y, float %p1y, float %p2y, float %p3y, float %u)
  %vz = call float @bezier_point(float %p0z, float %p1z, float %p2z, float %p3z, float %u)
  %pt = call %struct.LmlVec3f @lml_vec3_make(float %vx, float %vy, float %vz)
  ret %struct.LmlVec3f %pt
}

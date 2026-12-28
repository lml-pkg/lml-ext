; lml-ext/linalg (vecmath.ll) -- Portable Zero-CRT Vec2f, Vec3f, Bounds3f (SIMD ray-box),
; Frame, Ray, OctahedralVector, and spherical geometry.

%struct.LmlVec2f = type { float, float }
%struct.LmlVec3f = type { float, float, float }
%struct.LmlBounds3f = type { %struct.LmlVec3f, %struct.LmlVec3f }
%struct.LmlFrame = type { %struct.LmlVec3f, %struct.LmlVec3f, %struct.LmlVec3f }
%struct.LmlRay = type { %struct.LmlVec3f, %struct.LmlVec3f, float, i32 }

declare double @llvm.sqrt.f64(double)
declare float @llvm.minnum.f32(float, float)
declare float @llvm.maxnum.f32(float, float)
declare float @llvm.fabs.f32(float)
declare float @llvm.copysign.f32(float, float)
declare float @llvm.fmuladd.f32(float, float, float)
declare float @lml_fclamp(float, float, float)
declare float @lml_safe_sqrtf(float)
declare float @lml_safe_asinf(float)
declare float @lml_diff_of_products(float, float, float, float)

; ============================================================================
; Vec3f Operations
; ============================================================================

; API: Construct a vector in x,y,z order with no normalization.
define dso_local %struct.LmlVec3f @lml_vec3_make(float %x, float %y, float %z) nounwind memory(none) {
entry:
  %v0 = insertvalue %struct.LmlVec3f poison, float %x, 0
  %v1 = insertvalue %struct.LmlVec3f %v0, float %y, 1
  %v2 = insertvalue %struct.LmlVec3f %v1, float %z, 2
  ret %struct.LmlVec3f %v2
}

; API: Add components independently; no clamping or normalization.
define dso_local %struct.LmlVec3f @lml_vec3_add(%struct.LmlVec3f %a, %struct.LmlVec3f %b) nounwind memory(none) {
entry:
  %ax = extractvalue %struct.LmlVec3f %a, 0
  %ay = extractvalue %struct.LmlVec3f %a, 1
  %az = extractvalue %struct.LmlVec3f %a, 2
  %bx = extractvalue %struct.LmlVec3f %b, 0
  %by = extractvalue %struct.LmlVec3f %b, 1
  %bz = extractvalue %struct.LmlVec3f %b, 2
  %rx = fadd float %ax, %bx
  %ry = fadd float %ay, %by
  %rz = fadd float %az, %bz
  %r = call %struct.LmlVec3f @lml_vec3_make(float %rx, float %ry, float %rz)
  ret %struct.LmlVec3f %r
}

; API: Subtract the second vector from the first, component by component.
define dso_local %struct.LmlVec3f @lml_vec3_sub(%struct.LmlVec3f %a, %struct.LmlVec3f %b) nounwind memory(none) {
entry:
  %ax = extractvalue %struct.LmlVec3f %a, 0
  %ay = extractvalue %struct.LmlVec3f %a, 1
  %az = extractvalue %struct.LmlVec3f %a, 2
  %bx = extractvalue %struct.LmlVec3f %b, 0
  %by = extractvalue %struct.LmlVec3f %b, 1
  %bz = extractvalue %struct.LmlVec3f %b, 2
  %rx = fsub float %ax, %bx
  %ry = fsub float %ay, %by
  %rz = fsub float %az, %bz
  %r = call %struct.LmlVec3f @lml_vec3_make(float %rx, float %ry, float %rz)
  ret %struct.LmlVec3f %r
}

; API: Multiply all three components by the scalar, preserving its sign.
define dso_local %struct.LmlVec3f @lml_vec3_scale(%struct.LmlVec3f %a, float %s) nounwind memory(none) {
entry:
  %ax = extractvalue %struct.LmlVec3f %a, 0
  %ay = extractvalue %struct.LmlVec3f %a, 1
  %az = extractvalue %struct.LmlVec3f %a, 2
  %rx = fmul float %ax, %s
  %ry = fmul float %ay, %s
  %rz = fmul float %az, %s
  %r = call %struct.LmlVec3f @lml_vec3_make(float %rx, float %ry, float %rz)
  ret %struct.LmlVec3f %r
}

; API: Negate all three components. No length normalization.
define dso_local %struct.LmlVec3f @lml_vec3_neg(%struct.LmlVec3f %a) nounwind memory(none) {
entry:
  %ax = extractvalue %struct.LmlVec3f %a, 0
  %ay = extractvalue %struct.LmlVec3f %a, 1
  %az = extractvalue %struct.LmlVec3f %a, 2
  %rx = fneg float %ax
  %ry = fneg float %ay
  %rz = fneg float %az
  %r = call %struct.LmlVec3f @lml_vec3_make(float %rx, float %ry, float %rz)
  ret %struct.LmlVec3f %r
}

; API: Return the signed inner product. This equals cosine only for two unit vectors.
define dso_local float @lml_vec3_dot(%struct.LmlVec3f %a, %struct.LmlVec3f %b) nounwind memory(none) {
entry:
  %ax = extractvalue %struct.LmlVec3f %a, 0
  %ay = extractvalue %struct.LmlVec3f %a, 1
  %az = extractvalue %struct.LmlVec3f %a, 2
  %bx = extractvalue %struct.LmlVec3f %b, 0
  %by = extractvalue %struct.LmlVec3f %b, 1
  %bz = extractvalue %struct.LmlVec3f %b, 2
  %p0 = fmul float %ax, %bx
  %p1 = call float @llvm.fmuladd.f32(float %ay, float %by, float %p0)
  %p2 = call float @llvm.fmuladd.f32(float %az, float %bz, float %p1)
  ret float %p2
}

; API: Return the absolute value of the dot product, not the sum of absolute component products.
define dso_local float @lml_vec3_abs_dot(%struct.LmlVec3f %a, %struct.LmlVec3f %b) nounwind memory(none) {
entry:
  %d = call float @lml_vec3_dot(%struct.LmlVec3f %a, %struct.LmlVec3f %b)
  %r = call float @llvm.fabs.f32(float %d)
  ret float %r
}

; Accurate cross product via f64 DifferenceOfProducts (zero catastrophic cancellation)
; API: Return the oriented cross product. Parallel inputs yield a degenerate vector, not a unit normal.
define dso_local %struct.LmlVec3f @lml_vec3_cross(%struct.LmlVec3f %a, %struct.LmlVec3f %b) nounwind memory(none) {
entry:
  %ax = extractvalue %struct.LmlVec3f %a, 0
  %ay = extractvalue %struct.LmlVec3f %a, 1
  %az = extractvalue %struct.LmlVec3f %a, 2
  %bx = extractvalue %struct.LmlVec3f %b, 0
  %by = extractvalue %struct.LmlVec3f %b, 1
  %bz = extractvalue %struct.LmlVec3f %b, 2
  %cx = call float @lml_diff_of_products(float %ay, float %bz, float %az, float %by)
  %cy = call float @lml_diff_of_products(float %az, float %bx, float %ax, float %bz)
  %cz = call float @lml_diff_of_products(float %ax, float %by, float %ay, float %bx)
  %r = call %struct.LmlVec3f @lml_vec3_make(float %cx, float %cy, float %cz)
  ret %struct.LmlVec3f %r
}

; Opt-in binary32 operations. The default functions retain their large
; dynamic range. Zero/nonfinite lengths still give the zero vector.
declare float @lml_diff_of_products_compensated(float, float, float, float) memory(none)
declare float @llvm.sqrt.f32(float)

; API: Evaluate the oriented cross product with corrected product differences. Normalize separately if required.
define dso_local %struct.LmlVec3f @lml_vec3_cross_compensated(%struct.LmlVec3f %a, %struct.LmlVec3f %b) nounwind memory(none) {
entry:
  %ax = extractvalue %struct.LmlVec3f %a, 0
  %ay = extractvalue %struct.LmlVec3f %a, 1
  %az = extractvalue %struct.LmlVec3f %a, 2
  %bx = extractvalue %struct.LmlVec3f %b, 0
  %by = extractvalue %struct.LmlVec3f %b, 1
  %bz = extractvalue %struct.LmlVec3f %b, 2
  %cx = call float @lml_diff_of_products_compensated(float %ay, float %bz, float %az, float %by)
  %cy = call float @lml_diff_of_products_compensated(float %az, float %bx, float %ax, float %bz)
  %cz = call float @lml_diff_of_products_compensated(float %ax, float %by, float %ay, float %bx)
  %r = call %struct.LmlVec3f @lml_vec3_make(float %cx, float %cy, float %cz)
  ret %struct.LmlVec3f %r
}

; API: Euclidean length with FP32 intermediates. Large component squares can overflow.
define dso_local float @lml_vec3_len_f32(%struct.LmlVec3f %a) nounwind memory(none) {
entry:
  %sq = call float @lml_vec3_len_sq(%struct.LmlVec3f %a)
  %len = call float @llvm.sqrt.f32(float %sq)
  ret float %len
}

; API: Return the unit direction of a nonzero vector with FP32 intermediates. Avoid underflowing squared lengths.
define dso_local %struct.LmlVec3f @lml_vec3_normalize_f32(%struct.LmlVec3f %a) nounwind memory(none) {
entry:
  %l = call float @lml_vec3_len_f32(%struct.LmlVec3f %a)
  %positive = fcmp ogt float %l, 0.0
  %finite = fcmp olt float %l, f0x7F800000
  %ok = and i1 %positive, %finite
  br i1 %ok, label %norm, label %zero
norm:
  %x = extractvalue %struct.LmlVec3f %a, 0
  %y = extractvalue %struct.LmlVec3f %a, 1
  %z = extractvalue %struct.LmlVec3f %a, 2
  %rx = fdiv float %x, %l
  %ry = fdiv float %y, %l
  %rz = fdiv float %z, %l
  %r = call %struct.LmlVec3f @lml_vec3_make(float %rx, float %ry, float %rz)
  ret %struct.LmlVec3f %r
zero:
  ret %struct.LmlVec3f zeroinitializer
}

; API: Return the squared length. Compare with a squared threshold, not a distance.
define dso_local float @lml_vec3_len_sq(%struct.LmlVec3f %a) nounwind memory(none) {
entry:
  %r = call float @lml_vec3_dot(%struct.LmlVec3f %a, %struct.LmlVec3f %a)
  ret float %r
}

; The squares of all finite f32 components fit in f64, including subnormals.
define internal double @vec3_length64(%struct.LmlVec3f %a) nounwind memory(none) {
entry:
  %x = extractvalue %struct.LmlVec3f %a, 0
  %xd = fpext float %x to double
  %x2 = fmul double %xd, %xd
  %y = extractvalue %struct.LmlVec3f %a, 1
  %yd = fpext float %y to double
  %y2 = fmul double %yd, %yd
  %z = extractvalue %struct.LmlVec3f %a, 2
  %zd = fpext float %z to double
  %z2 = fmul double %zd, %zd
  %xy = fadd double %x2, %y2
  %sum = fadd double %xy, %z2
  %l = call double @llvm.sqrt.f64(double %sum)
  ret double %l
}

; API: Return the Euclidean length as a float. For squared comparisons use len_sq instead.
define dso_local float @lml_vec3_len(%struct.LmlVec3f %a) nounwind memory(none) {
entry:
  %l = call double @vec3_length64(%struct.LmlVec3f %a)
  %r = fptrunc double %l to float
  ret float %r
}

; API: Normalize a nonzero vector. Use the explicit f32 variant when intermediate rounding must match FP32 arithmetic.
define dso_local %struct.LmlVec3f @lml_vec3_normalize(%struct.LmlVec3f %a) nounwind memory(none) {
entry:
  %l = call double @vec3_length64(%struct.LmlVec3f %a)
  %positive = fcmp ogt double %l, 0.0
  %finite = fcmp olt double %l, f0x7FF0000000000000
  %ok = and i1 %finite, %positive
  br i1 %ok, label %do_norm, label %ret_zero
do_norm:
  %x = extractvalue %struct.LmlVec3f %a, 0
  %xd = fpext float %x to double
  %xn = fdiv double %xd, %l
  %rx = fptrunc double %xn to float
  %y = extractvalue %struct.LmlVec3f %a, 1
  %yd = fpext float %y to double
  %yn = fdiv double %yd, %l
  %ry = fptrunc double %yn to float
  %z = extractvalue %struct.LmlVec3f %a, 2
  %zd = fpext float %z to double
  %zn = fdiv double %zd, %l
  %rz = fptrunc double %zn to float
  %r = call %struct.LmlVec3f @lml_vec3_make(float %rx, float %ry, float %rz)
  ret %struct.LmlVec3f %r
ret_zero:
  ret %struct.LmlVec3f zeroinitializer
}

; API: Flip the first vector when its dot with the reference is negative. Does not normalize either input.
define dso_local %struct.LmlVec3f @lml_vec3_face_forward(%struct.LmlVec3f %v, %struct.LmlVec3f %ref) nounwind memory(none) {
entry:
  %d = call float @lml_vec3_dot(%struct.LmlVec3f %v, %struct.LmlVec3f %ref)
  %neg = fcmp olt float %d, 0.0
  br i1 %neg, label %flip, label %keep
flip:
  %nv = call %struct.LmlVec3f @lml_vec3_neg(%struct.LmlVec3f %v)
  ret %struct.LmlVec3f %nv
keep:
  ret %struct.LmlVec3f %v
}

; Duff et al. 2017 branchless orthonormal basis from unit vector v1
; API: Supply a unit vector and writable storage for two perpendicular unit directions.
define dso_local void @lml_orthonormal_basis_from_unit_vector(%struct.LmlVec3f %v1, ptr captures(none) %out_v2, ptr captures(none) %out_v3) nounwind memory(argmem: write) {
entry:
  %x = extractvalue %struct.LmlVec3f %v1, 0
  %y = extractvalue %struct.LmlVec3f %v1, 1
  %z = extractvalue %struct.LmlVec3f %v1, 2
  %sgn = call float @llvm.copysign.f32(float 1.0, float %z)
  %sz = fadd float %sgn, %z
  %a = fdiv float -1.0, %sz
  %xy = fmul float %x, %y
  %b = fmul float %xy, %a
  %x2 = fmul float %x, %x
  %x2a = fmul float %x2, %a
  %sx2a = fmul float %sgn, %x2a
  %v2x = fadd float 1.0, %sx2a
  %v2y = fmul float %sgn, %b
  %v2z = fmul float %sgn, %x
  %v2z_n = fneg float %v2z
  %v2 = call %struct.LmlVec3f @lml_vec3_make(float %v2x, float %v2y, float %v2z_n)
  %y2 = fmul float %y, %y
  %y2a = fmul float %y2, %a
  %v3y = fadd float %sgn, %y2a
  %ny = fneg float %y
  %v3 = call %struct.LmlVec3f @lml_vec3_make(float %b, float %v3y, float %ny)
  store %struct.LmlVec3f %v2, ptr %out_v2, align 4
  store %struct.LmlVec3f %v3, ptr %out_v3, align 4
  ret void
}

; Numerically stable angle between unit vectors v1 and v2
define internal float @angle_between_impl(i1 %single, %struct.LmlVec3f %v1, %struct.LmlVec3f %v2) nounwind memory(none) {
entry:
  %vec3_len_fn = select i1 %single, ptr @lml_vec3_len_f32, ptr @lml_vec3_len
  %d = call float @lml_vec3_dot(%struct.LmlVec3f %v1, %struct.LmlVec3f %v2)
  %lt0 = fcmp olt float %d, 0.0
  br i1 %lt0, label %obtuse, label %acute
obtuse:
  %sum = call %struct.LmlVec3f @lml_vec3_add(%struct.LmlVec3f %v1, %struct.LmlVec3f %v2)
  %ls = call float %vec3_len_fn(%struct.LmlVec3f %sum)
  %h = fmul float 0.5, %ls
  %as = call float @lml_safe_asinf(float %h)
  %as2 = fmul float 2.0, %as
  %r1 = fsub float f0x40490FDB, %as2 ; pi - 2*asin(|v1+v2|/2)
  ret float %r1
acute:
  %diff = call %struct.LmlVec3f @lml_vec3_sub(%struct.LmlVec3f %v1, %struct.LmlVec3f %v2)
  %ld = call float %vec3_len_fn(%struct.LmlVec3f %diff)
  %h2 = fmul float 0.5, %ld
  %as_a = call float @lml_safe_asinf(float %h2)
  %r2 = fmul float 2.0, %as_a
  ret float %r2
}

; API: Return the unsigned angle in radians. Normalize both vectors first.
define dso_local float @lml_angle_between_unit_vectors_rad(%struct.LmlVec3f %v1, %struct.LmlVec3f %v2) nounwind memory(none) {
entry:
  %result = call float @angle_between_impl(i1 false, %struct.LmlVec3f %v1, %struct.LmlVec3f %v2)
  ret float %result
}

; API: Return the angle in radians using FP32 intermediates. Supply two unit vectors.
define dso_local float @lml_angle_between_unit_vectors_rad_f32(%struct.LmlVec3f %v1, %struct.LmlVec3f %v2) nounwind memory(none) {
entry:
  %result = call float @angle_between_impl(i1 true, %struct.LmlVec3f %v1, %struct.LmlVec3f %v2)
  ret float %result
}

; ============================================================================
; Frame (local <-> world orthonormal transform)
; ============================================================================

; API: Build an orthonormal frame with the supplied unit vector as its z axis.
define dso_local %struct.LmlFrame @lml_frame_from_unit_z(%struct.LmlVec3f %z) nounwind memory(none) {
entry:
  %x = alloca %struct.LmlVec3f, align 4
  %y = alloca %struct.LmlVec3f, align 4
  call void @lml_orthonormal_basis_from_unit_vector(%struct.LmlVec3f %z, ptr %x, ptr %y)
  %xv = load %struct.LmlVec3f, ptr %x, align 4
  %yv = load %struct.LmlVec3f, ptr %y, align 4
  %f0 = insertvalue %struct.LmlFrame poison, %struct.LmlVec3f %xv, 0
  %f1 = insertvalue %struct.LmlFrame %f0, %struct.LmlVec3f %yv, 1
  %f2 = insertvalue %struct.LmlFrame %f1, %struct.LmlVec3f %z, 2
  ret %struct.LmlFrame %f2
}

; API: Project a direction onto a frame's orthonormal axes. Not a position translation.
define dso_local %struct.LmlVec3f @lml_frame_to_local(%struct.LmlFrame %fr, %struct.LmlVec3f %v) nounwind memory(none) {
entry:
  %fx = extractvalue %struct.LmlFrame %fr, 0
  %fy = extractvalue %struct.LmlFrame %fr, 1
  %fz = extractvalue %struct.LmlFrame %fr, 2
  %lx = call float @lml_vec3_dot(%struct.LmlVec3f %v, %struct.LmlVec3f %fx)
  %ly = call float @lml_vec3_dot(%struct.LmlVec3f %v, %struct.LmlVec3f %fy)
  %lz = call float @lml_vec3_dot(%struct.LmlVec3f %v, %struct.LmlVec3f %fz)
  %r = call %struct.LmlVec3f @lml_vec3_make(float %lx, float %ly, float %lz)
  ret %struct.LmlVec3f %r
}

; API: Combine the local coefficients with the frame axes to return the world direction.
define dso_local %struct.LmlVec3f @lml_frame_from_local(%struct.LmlFrame %fr, %struct.LmlVec3f %v) nounwind memory(none) {
entry:
  %fx = extractvalue %struct.LmlFrame %fr, 0
  %fy = extractvalue %struct.LmlFrame %fr, 1
  %fz = extractvalue %struct.LmlFrame %fr, 2
  %vx = extractvalue %struct.LmlVec3f %v, 0
  %vy = extractvalue %struct.LmlVec3f %v, 1
  %vz = extractvalue %struct.LmlVec3f %v, 2
  %a = call %struct.LmlVec3f @lml_vec3_scale(%struct.LmlVec3f %fx, float %vx)
  %b = call %struct.LmlVec3f @lml_vec3_scale(%struct.LmlVec3f %fy, float %vy)
  %c = call %struct.LmlVec3f @lml_vec3_scale(%struct.LmlVec3f %fz, float %vz)
  %ab = call %struct.LmlVec3f @lml_vec3_add(%struct.LmlVec3f %a, %struct.LmlVec3f %b)
  %r = call %struct.LmlVec3f @lml_vec3_add(%struct.LmlVec3f %ab, %struct.LmlVec3f %c)
  ret %struct.LmlVec3f %r
}

; ============================================================================
; OctahedralVector (32-bit packed unit direction: 2 x u16)
; ============================================================================

define internal i32 @oct_encode_comp(float %f) nounwind memory(none) {
entry:
  %f1 = fadd float %f, 1.0
  %f2 = fmul float %f1, 0.5
  %fc = call float @lml_fclamp(float %f2, float 0.0, float 1.0)
  %sc = fmul float %fc, 65535.0
  %r = fadd float %sc, 0.5
  %i = fptosi float %r to i32
  ret i32 %i
}

; API: Encode a unit direction into a packed pair of 16-bit coordinates. The mapping is lossy.
define dso_local i32 @lml_octahedral_encode(%struct.LmlVec3f %v) nounwind memory(none) {
entry:
  %vx = extractvalue %struct.LmlVec3f %v, 0
  %vy = extractvalue %struct.LmlVec3f %v, 1
  %vz = extractvalue %struct.LmlVec3f %v, 2
  %ax = call float @llvm.fabs.f32(float %vx)
  %ay = call float @llvm.fabs.f32(float %vy)
  %az = call float @llvm.fabs.f32(float %vz)
  %s1 = fadd float %ax, %ay
  %l1 = fadd float %s1, %az
  %l1_ok = fcmp ogt float %l1, 0.0
  br i1 %l1_ok, label %norm_l1, label %pack
norm_l1:
  %nx = fdiv float %vx, %l1
  %ny = fdiv float %vy, %l1
  %nz = fdiv float %vz, %l1
  %ge0 = fcmp oge float %nz, 0.0
  br i1 %ge0, label %pack, label %fold
fold:
  %anx = call float @llvm.fabs.f32(float %nx)
  %any = call float @llvm.fabs.f32(float %ny)
  %omy = fsub float 1.0, %any
  %omx = fsub float 1.0, %anx
  %fx = call float @llvm.copysign.f32(float %omy, float %nx)
  %fy = call float @llvm.copysign.f32(float %omx, float %ny)
  br label %pack
pack:
  %px = phi float [ 0.0, %entry ], [ %nx, %norm_l1 ], [ %fx, %fold ]
  %py = phi float [ 0.0, %entry ], [ %ny, %norm_l1 ], [ %fy, %fold ]
  %ex = call i32 @oct_encode_comp(float %px)
  %ey = call i32 @oct_encode_comp(float %py)
  %ey_sh = shl i32 %ey, 16
  %res = or i32 %ex, %ey_sh
  ret i32 %res
}

define internal %struct.LmlVec3f @octahedral_decode_impl(i1 %single, i32 %packed) nounwind memory(none) {
entry:
  %vec3_normalize_fn = select i1 %single, ptr @lml_vec3_normalize_f32, ptr @lml_vec3_normalize
  %xi = and i32 %packed, 65535
  %yi = lshr i32 %packed, 16
  %xf = uitofp i32 %xi to float
  %yf = uitofp i32 %yi to float
  %x0 = fmul float %xf, f0x37800080 ; 1/65535
  %y0 = fmul float %yf, f0x37800080
  %x1 = fmul float %x0, 2.0
  %y1 = fmul float %y0, 2.0
  %vx = fsub float %x1, 1.0
  %vy = fsub float %y1, 1.0
  %ax = call float @llvm.fabs.f32(float %vx)
  %ay = call float @llvm.fabs.f32(float %vy)
  %sxy = fadd float %ax, %ay
  %vz = fsub float 1.0, %sxy
  %lt0 = fcmp olt float %vz, 0.0
  br i1 %lt0, label %unfold, label %norm
unfold:
  %omy = fsub float 1.0, %ay
  %omx = fsub float 1.0, %ax
  %ux = call float @llvm.copysign.f32(float %omy, float %vx)
  %uy = call float @llvm.copysign.f32(float %omx, float %vy)
  br label %norm
norm:
  %rx = phi float [ %vx, %entry ], [ %ux, %unfold ]
  %ry = phi float [ %vy, %entry ], [ %uy, %unfold ]
  %raw = call %struct.LmlVec3f @lml_vec3_make(float %rx, float %ry, float %vz)
  %res = call %struct.LmlVec3f %vec3_normalize_fn(%struct.LmlVec3f %raw)
  ret %struct.LmlVec3f %res
}

; API: Recover a normalized direction from two packed octahedral coordinates, not an arbitrary vector of the original length.
define dso_local %struct.LmlVec3f @lml_octahedral_decode(i32 %packed) nounwind memory(none) {
entry:
  %result = call %struct.LmlVec3f @octahedral_decode_impl(i1 false, i32 %packed)
  ret %struct.LmlVec3f %result
}

; API: Decode and normalize a packed direction using FP32 arithmetic. Quantization error remains.
define dso_local %struct.LmlVec3f @lml_octahedral_decode_f32(i32 %packed) nounwind memory(none) {
entry:
  %result = call %struct.LmlVec3f @octahedral_decode_impl(i1 true, i32 %packed)
  ret %struct.LmlVec3f %result
}

; ============================================================================
; Bounds3f + SIMD Ray-Box Intersection (exact gamma(3) pad & NaN-safe order)
; ============================================================================

; API: Return an empty box suitable for accumulating unions, not a box containing the origin.
define dso_local %struct.LmlBounds3f @lml_bounds3_empty() nounwind memory(none) {
entry:
  %pmax = call %struct.LmlVec3f @lml_vec3_make(float f0x7F800000, float f0x7F800000, float f0x7F800000)
  %pmin = call %struct.LmlVec3f @lml_vec3_make(float f0xFF800000, float f0xFF800000, float f0xFF800000)
  %b0 = insertvalue %struct.LmlBounds3f poison, %struct.LmlVec3f %pmax, 0
  %b1 = insertvalue %struct.LmlBounds3f %b0, %struct.LmlVec3f %pmin, 1
  ret %struct.LmlBounds3f %b1
}

; API: Extend the bounds to include a point. Returns a new box and does not mutate the original.
define dso_local %struct.LmlBounds3f @lml_bounds3_union_pt(%struct.LmlBounds3f %b, %struct.LmlVec3f %p) nounwind memory(none) {
entry:
  %b0 = extractvalue %struct.LmlBounds3f %b, 0
  %b1 = extractvalue %struct.LmlBounds3f %b, 1
  %b0x = extractvalue %struct.LmlVec3f %b0, 0
  %b0y = extractvalue %struct.LmlVec3f %b0, 1
  %b0z = extractvalue %struct.LmlVec3f %b0, 2
  %b1x = extractvalue %struct.LmlVec3f %b1, 0
  %b1y = extractvalue %struct.LmlVec3f %b1, 1
  %b1z = extractvalue %struct.LmlVec3f %b1, 2
  %px = extractvalue %struct.LmlVec3f %p, 0
  %py = extractvalue %struct.LmlVec3f %p, 1
  %pz = extractvalue %struct.LmlVec3f %p, 2
  %nx0 = fcmp olt float %px, %b0x
  %ny0 = fcmp olt float %py, %b0y
  %nz0 = fcmp olt float %pz, %b0z
  %mx0 = fcmp ogt float %px, %b1x
  %my0 = fcmp ogt float %py, %b1y
  %mz0 = fcmp ogt float %pz, %b1z
  %r0x = select i1 %nx0, float %px, float %b0x
  %r0y = select i1 %ny0, float %py, float %b0y
  %r0z = select i1 %nz0, float %pz, float %b0z
  %r1x = select i1 %mx0, float %px, float %b1x
  %r1y = select i1 %my0, float %py, float %b1y
  %r1z = select i1 %mz0, float %pz, float %b1z
  %v0 = call %struct.LmlVec3f @lml_vec3_make(float %r0x, float %r0y, float %r0z)
  %v1 = call %struct.LmlVec3f @lml_vec3_make(float %r1x, float %r1y, float %r1z)
  %rb0 = insertvalue %struct.LmlBounds3f poison, %struct.LmlVec3f %v0, 0
  %rb1 = insertvalue %struct.LmlBounds3f %rb0, %struct.LmlVec3f %v1, 1
  ret %struct.LmlBounds3f %rb1
}

; API: Return the smallest axis-aligned box containing both input boxes.
define dso_local %struct.LmlBounds3f @lml_bounds3_union_box(%struct.LmlBounds3f %a, %struct.LmlBounds3f %b) nounwind memory(none) {
entry:
  %a0x = extractvalue %struct.LmlBounds3f %a, 0, 0
  %b0x = extractvalue %struct.LmlBounds3f %b, 0, 0
  %r0x = call float @llvm.minnum.f32(float %a0x, float %b0x)
  %a0y = extractvalue %struct.LmlBounds3f %a, 0, 1
  %b0y = extractvalue %struct.LmlBounds3f %b, 0, 1
  %r0y = call float @llvm.minnum.f32(float %a0y, float %b0y)
  %a0z = extractvalue %struct.LmlBounds3f %a, 0, 2
  %b0z = extractvalue %struct.LmlBounds3f %b, 0, 2
  %r0z = call float @llvm.minnum.f32(float %a0z, float %b0z)
  %v0 = call %struct.LmlVec3f @lml_vec3_make(float %r0x, float %r0y, float %r0z)
  %u0 = insertvalue %struct.LmlBounds3f poison, %struct.LmlVec3f %v0, 0
  %a1x = extractvalue %struct.LmlBounds3f %a, 1, 0
  %b1x = extractvalue %struct.LmlBounds3f %b, 1, 0
  %r1x = call float @llvm.maxnum.f32(float %a1x, float %b1x)
  %a1y = extractvalue %struct.LmlBounds3f %a, 1, 1
  %b1y = extractvalue %struct.LmlBounds3f %b, 1, 1
  %r1y = call float @llvm.maxnum.f32(float %a1y, float %b1y)
  %a1z = extractvalue %struct.LmlBounds3f %a, 1, 2
  %b1z = extractvalue %struct.LmlBounds3f %b, 1, 2
  %r1z = call float @llvm.maxnum.f32(float %a1z, float %b1z)
  %v1 = call %struct.LmlVec3f @lml_vec3_make(float %r1x, float %r1y, float %r1z)
  %u1 = insertvalue %struct.LmlBounds3f %u0, %struct.LmlVec3f %v1, 1
  ret %struct.LmlBounds3f %u1
}

define internal %struct.LmlVec3f @half_diagonal(%struct.LmlVec3f %p0, %struct.LmlVec3f %p1) nounwind memory(none) {
entry:
  %lo = call %struct.LmlVec3f @lml_vec3_scale(%struct.LmlVec3f %p0, float 0.5)
  %hi = call %struct.LmlVec3f @lml_vec3_scale(%struct.LmlVec3f %p1, float 0.5)
  %v = call %struct.LmlVec3f @lml_vec3_sub(%struct.LmlVec3f %hi, %struct.LmlVec3f %lo)
  ret %struct.LmlVec3f %v
}

define internal float @box_sum(float %dx, float %dy, float %dz) nounwind memory(none) alwaysinline {
entry:
  %xy = fmul float %dx, %dy
  %xz = fmul float %dx, %dz
  %yz = fmul float %dy, %dz
  %s0 = fadd float %xy, %xz
  %s1 = fadd float %s0, %yz
  ret float %s1
}

; API: Return box surface area in squared coordinate units. Supply ordered bounds.
define dso_local float @lml_bounds3_surface_area(%struct.LmlBounds3f %b) nounwind memory(none) {
entry:
  %p0 = extractvalue %struct.LmlBounds3f %b, 0
  %p1 = extractvalue %struct.LmlBounds3f %b, 1
  %d = call %struct.LmlVec3f @lml_vec3_sub(%struct.LmlVec3f %p1, %struct.LmlVec3f %p0)
  %dx = extractvalue %struct.LmlVec3f %d, 0
  %dy = extractvalue %struct.LmlVec3f %d, 1
  %dz = extractvalue %struct.LmlVec3f %d, 2
  %ex = fcmp olt float %dx, 0.0
  %ey = fcmp olt float %dy, 0.0
  %ez = fcmp olt float %dz, 0.0
  %exy = or i1 %ex, %ey
  %empty = or i1 %exy, %ez
  br i1 %empty, label %zero, label %area
zero:
  ret float 0.0
area:
  %sum = call float @box_sum(float %dx, float %dy, float %dz)
  %normal = fcmp oge float %sum, f0x0F800000
  %finite = fcmp olt float %sum, +inf
  %regular = and i1 %normal, %finite
  br i1 %regular, label %finish, label %check
check:
  %ox = fcmp oeq float %dx, +inf
  %oy = fcmp oeq float %dy, +inf
  %oz = fcmp oeq float %dz, +inf
  %oxy = or i1 %ox, %oy
  %wide = or i1 %oxy, %oz
  br i1 %wide, label %large, label %check_tiny
large:
  ; Halve only the overflowing extent. The other widths may be
  ; subnormal, so halving the entire box would lose finite areas.
  %half = call %struct.LmlVec3f @half_diagonal(%struct.LmlVec3f %p0, %struct.LmlVec3f %p1)
  %hx = extractvalue %struct.LmlVec3f %half, 0
  %hy = extractvalue %struct.LmlVec3f %half, 1
  %hz = extractvalue %struct.LmlVec3f %half, 2
  %hyz = select i1 %oy, float %hy, float %hz
  %w = select i1 %ox, float %hx, float %hyz
  %u = select i1 %ox, float %dy, float %dx
  %v = select i1 %oxy, float %dz, float %dy
  %uv = fadd float %u, %v
  ; The full width already exceeds the largest finite value.
  %over = fcmp ogt float %uv, 0.5
  br i1 %over, label %infinite, label %thin
infinite:
  ret float +inf
thin:
  %strip = fmul float %w, %uv
  %sides = fmul float %strip, 4.0
  %face = fmul float %u, %v
  %ends = fmul float %face, 2.0
  %total = fadd float %sides, %ends
  ret float %total
check_tiny:
  ; A tiny product can lose its last bit before doubling. Leave
  ; single-axis lines with extremely large extents unscaled.
  %mxy = call float @llvm.maxnum.f32(float %dx, float %dy)
  %m = call float @llvm.maxnum.f32(float %mxy, float %dz)
  %safe = fcmp olt float %m, f0x5F800000
  %tiny = and i1 %finite, %safe
  br i1 %tiny, label %rescale, label %finish
rescale:
  %sx = fmul float %dx, f0x5F800000
  %sy = fmul float %dy, f0x5F800000
  %sz = fmul float %dz, f0x5F800000
  %scaled = call float @box_sum(float %sx, float %sy, float %sz)
  %small = fmul float %scaled, f0x00400000
  ret float %small
finish:
  %res = fmul float 2.0, %sum
  ret float %res
}

; API: Return an axis index (0=x, 1=y, 2=z), not the extent in coordinate units.
define dso_local i32 @lml_bounds3_longest_axis(%struct.LmlBounds3f %b) nounwind memory(none) {
entry:
  %p0 = extractvalue %struct.LmlBounds3f %b, 0
  %p1 = extractvalue %struct.LmlBounds3f %b, 1
  %d = call %struct.LmlVec3f @lml_vec3_sub(%struct.LmlVec3f %p1, %struct.LmlVec3f %p0)
  %dx = extractvalue %struct.LmlVec3f %d, 0
  %dy = extractvalue %struct.LmlVec3f %d, 1
  %dz = extractvalue %struct.LmlVec3f %d, 2
  %ox = fcmp oeq float %dx, +inf
  %oy = fcmp oeq float %dy, +inf
  %oz = fcmp oeq float %dz, +inf
  %oxy = or i1 %ox, %oy
  %wide = or i1 %oxy, %oz
  br i1 %wide, label %scale, label %compare
scale:
  %half = call %struct.LmlVec3f @half_diagonal(%struct.LmlVec3f %p0, %struct.LmlVec3f %p1)
  br label %compare
compare:
  %delta = phi %struct.LmlVec3f [ %d, %entry ], [ %half, %scale ]
  %x = extractvalue %struct.LmlVec3f %delta, 0
  %y = extractvalue %struct.LmlVec3f %delta, 1
  %z = extractvalue %struct.LmlVec3f %delta, 2
  %x_gt_y = fcmp ogt float %x, %y
  %x_gt_z = fcmp ogt float %x, %z
  %is_x = and i1 %x_gt_y, %x_gt_z
  %y_gt_z = fcmp ogt float %y, %z
  %yz = select i1 %y_gt_z, i32 1, i32 2
  %res = select i1 %is_x, i32 0, i32 %yz
  ret i32 %res
}

declare <4 x i1> @llvm.is.fpclass.v4f32(<4 x float>, i32 immarg)

; A finite slab offset may overflow before a small reciprocal direction
; scales it back into range. Preserve the usual rounded subtraction and
; product on every other axis, including grazing 0 * infinity.
define internal <4 x float> @ray_time(<4 x float> %wall, <4 x float> %o, <4 x float> %inv) nounwind memory(none) alwaysinline {
entry:
  %delta = fsub <4 x float> %wall, %o
  %ordinary = fmul <4 x float> %delta, %inv
  %wide = call <4 x i1> @llvm.is.fpclass.v4f32(<4 x float> %delta, i32 516)
  %bits = bitcast <4 x i1> %wide to i4
  %any = icmp ne i4 %bits, 0
  br i1 %any, label %scale, label %normal
normal:
  ret <4 x float> %ordinary
scale:
  %a = fmul <4 x float> %wall, <float 0.5, float 0.5, float 0.5, float 0.5>
  %b = fmul <4 x float> %o, <float 0.5, float 0.5, float 0.5, float 0.5>
  %d = fsub <4 x float> %a, %b
  %m = fmul <4 x float> %inv, <float 2.0, float 2.0, float 2.0, float 2.0>
  %scaled = fmul <4 x float> %d, %m
  %result = select <4 x i1> %wide, <4 x float> %scaled, <4 x float> %ordinary
  ret <4 x float> %result
}

; Restore a common time scale for a subnormal intersection interval.
; Two factors of 2^96 bring even the product of two minimum
; subnormals into the normal range. Keep exact zero offsets intact if
; scaling an unrelated large reciprocal direction creates an infinity.
define internal <4 x float> @tiny_ray_time(<4 x float> %wall, <4 x float> %o, <4 x float> %inv, <4 x float> %old) nounwind memory(none) alwaysinline {
entry:
  %delta = fsub <4 x float> %wall, %o
  %a = fmul <4 x float> %delta, <float f0x6F800000, float f0x6F800000, float f0x6F800000, float f0x6F800000>
  %b = fmul <4 x float> %inv, <float f0x6F800000, float f0x6F800000, float f0x6F800000, float f0x6F800000>
  %time = fmul <4 x float> %a, %b
  %valid = fcmp ord <4 x float> %time, %time
  %result = select <4 x i1> %valid, <4 x float> %time, <4 x float> %old
  ret <4 x float> %result
}

; SIMD ray-AABB intersection (gamma(3) pad + NaN-safe for 0*Inf grazing rays)
; API: Test bounds against an origin, reciprocal direction, t limit and direction sign mask. Returns a predicate, not the entry or exit distance.
define dso_local i32 @lml_bounds3_intersects_ray(ptr captures(none) %bounds_p, %struct.LmlVec3f %ray_o, %struct.LmlVec3f %inv_d, float %ray_tmax, i32 %dir_is_neg_mask) nounwind memory(argmem: read) alwaysinline {
entry:
  %b = load %struct.LmlBounds3f, ptr %bounds_p, align 4
  %p0 = extractvalue %struct.LmlBounds3f %b, 0
  %p1 = extractvalue %struct.LmlBounds3f %b, 1
  %p0x = extractvalue %struct.LmlVec3f %p0, 0
  %p0y = extractvalue %struct.LmlVec3f %p0, 1
  %p0z = extractvalue %struct.LmlVec3f %p0, 2
  %p1x = extractvalue %struct.LmlVec3f %p1, 0
  %p1y = extractvalue %struct.LmlVec3f %p1, 1
  %p1z = extractvalue %struct.LmlVec3f %p1, 2
  %nx = and i32 %dir_is_neg_mask, 1
  %ny = and i32 %dir_is_neg_mask, 2
  %nz = and i32 %dir_is_neg_mask, 4
  %bx = icmp ne i32 %nx, 0
  %by = icmp ne i32 %ny, 0
  %bz = icmp ne i32 %nz, 0
  %minx = select i1 %bx, float %p1x, float %p0x
  %maxx = select i1 %bx, float %p0x, float %p1x
  %miny = select i1 %by, float %p1y, float %p0y
  %maxy = select i1 %by, float %p0y, float %p1y
  %minz = select i1 %bz, float %p1z, float %p0z
  %maxz = select i1 %bz, float %p0z, float %p1z
  ; Pack into <4 x float> for parallel slab subtraction & multiplication
  %v_min0 = insertelement <4 x float> poison, float %minx, i32 0
  %v_min1 = insertelement <4 x float> %v_min0, float %miny, i32 1
  %v_min2 = insertelement <4 x float> %v_min1, float %minz, i32 2
  %v_min = insertelement <4 x float> %v_min2, float 0.0, i32 3
  %v_max0 = insertelement <4 x float> poison, float %maxx, i32 0
  %v_max1 = insertelement <4 x float> %v_max0, float %maxy, i32 1
  %v_max2 = insertelement <4 x float> %v_max1, float %maxz, i32 2
  %v_max = insertelement <4 x float> %v_max2, float 0.0, i32 3
  %ox = extractvalue %struct.LmlVec3f %ray_o, 0
  %oy = extractvalue %struct.LmlVec3f %ray_o, 1
  %oz = extractvalue %struct.LmlVec3f %ray_o, 2
  %v_o0 = insertelement <4 x float> poison, float %ox, i32 0
  %v_o1 = insertelement <4 x float> %v_o0, float %oy, i32 1
  %v_o2 = insertelement <4 x float> %v_o1, float %oz, i32 2
  %v_o = insertelement <4 x float> %v_o2, float 0.0, i32 3
  %ix = extractvalue %struct.LmlVec3f %inv_d, 0
  %iy = extractvalue %struct.LmlVec3f %inv_d, 1
  %iz = extractvalue %struct.LmlVec3f %inv_d, 2
  %v_i0 = insertelement <4 x float> poison, float %ix, i32 0
  %v_i1 = insertelement <4 x float> %v_i0, float %iy, i32 1
  %v_i2 = insertelement <4 x float> %v_i1, float %iz, i32 2
  %v_i = insertelement <4 x float> %v_i2, float 0.0, i32 3
  %vtmin_0 = call <4 x float> @ray_time(<4 x float> %v_min, <4 x float> %v_o, <4 x float> %v_i)
  %vtmax_raw_0 = call <4 x float> @ray_time(<4 x float> %v_max, <4 x float> %v_o, <4 x float> %v_i)
  br label %reduce
scale_times:
  %vtmin_1 = call <4 x float> @tiny_ray_time(<4 x float> %v_min, <4 x float> %v_o, <4 x float> %v_i, <4 x float> %vtmin_0)
  %vtmax_raw_1 = call <4 x float> @tiny_ray_time(<4 x float> %v_max, <4 x float> %v_o, <4 x float> %v_i, <4 x float> %vtmax_raw_0)
  %limit0 = fmul float %ray_tmax, f0x6F800000
  %limit1 = fmul float %limit0, f0x6F800000
  br label %reduce
reduce:
  %first = phi i1 [ true, %entry ], [ false, %scale_times ]
  %limit = phi float [ %ray_tmax, %entry ], [ %limit1, %scale_times ]
  %vtmin = phi <4 x float> [ %vtmin_0, %entry ], [ %vtmin_1, %scale_times ]
  %vtmax_raw = phi <4 x float> [ %vtmax_raw_0, %entry ], [ %vtmax_raw_1, %scale_times ]
  ; 1 + 2 * gamma(3) = 1.0000003576278687 = 0x3FF0000060000000
  %vtmax = fmul <4 x float> %vtmax_raw, <float f0x3F800003, float f0x3F800003, float f0x3F800003, float 1.0>
  %tx0 = extractelement <4 x float> %vtmin, i32 0
  %ty0 = extractelement <4 x float> %vtmin, i32 1
  %tz0 = extractelement <4 x float> %vtmin, i32 2
  %tx1 = extractelement <4 x float> %vtmax, i32 0
  %ty1 = extractelement <4 x float> %vtmax, i32 1
  %tz1 = extractelement <4 x float> %vtmax, i32 2
  ; NaN-safe branchless reduction starting from [0, ray_tmax]:
  ; 0 * Inf = NaN occurs only when a ray grazes a slab face (inside slab);
  ; ordered ogt/olt ignores NaN operands while keeping the valid accumulator.
  %c_tx0 = fcmp ogt float %tx0, 0.0
  %t0_x = select i1 %c_tx0, float %tx0, float 0.0
  %c_ty0 = fcmp ogt float %ty0, %t0_x
  %t0_xy = select i1 %c_ty0, float %ty0, float %t0_x
  %c_tz0 = fcmp ogt float %tz0, %t0_xy
  %t0 = select i1 %c_tz0, float %tz0, float %t0_xy
  %c_tx1 = fcmp olt float %tx1, %limit
  %t1_x = select i1 %c_tx1, float %tx1, float %limit
  %c_ty1 = fcmp olt float %ty1, %t1_x
  %t1_xy = select i1 %c_ty1, float %ty1, float %t1_x
  %c_tz1 = fcmp olt float %tz1, %t1_xy
  %t1 = select i1 %c_tz1, float %tz1, float %t1_xy
  ; Reject NaN ray_o, inv_d, bounds, or ray_tmax while preserving 0*Inf grazing hits.
  %oi_ord = fcmp ord <4 x float> %v_o, %v_i
  %b_ord = fcmp ord <4 x float> %v_min, %v_max
  %all_ord_v = and <4 x i1> %oi_ord, %b_ord
  %all_ord_m = bitcast <4 x i1> %all_ord_v to i4
  %inputs_ok = icmp eq i4 %all_ord_m, -1
  %nonnegative = fcmp oge float %t1, 0.0
  %small = fcmp olt float %t1, f0x00800000
  %tiny = and i1 %nonnegative, %small
  %retry = and i1 %tiny, %first
  br i1 %retry, label %scale_times, label %test
test:
  %ok0 = fcmp ole float %t0, %t1
  %ok1 = fcmp olt float %t0, %limit
  %ok2 = fcmp ogt float %t1, 0.0
  %ok01 = and i1 %ok0, %ok1
  %hit0 = and i1 %ok01, %ok2
  %hit = and i1 %hit0, %inputs_ok
  %res = zext i1 %hit to i32
  ret i32 %res
}

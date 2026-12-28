; lml-ext/linalg (vecmath_f64.ll) -- Portable Zero-CRT FP64 Vec3d, Bounds3d,
; Framed, OctahedralVector, and spherical geometry.

%struct.LmlVec3d = type { double, double, double }
%struct.LmlBounds3d = type { %struct.LmlVec3d, %struct.LmlVec3d }
%struct.LmlFramed = type { %struct.LmlVec3d, %struct.LmlVec3d, %struct.LmlVec3d }

declare double @llvm.sqrt.f64(double)
declare double @llvm.minnum.f64(double, double)
declare double @llvm.maxnum.f64(double, double)
declare double @llvm.fabs.f64(double)
declare double @llvm.copysign.f64(double, double)
declare double @llvm.fmuladd.f64(double, double, double)
declare double @lml_dclamp(double, double, double) memory(none)
declare double @lml_safe_asin_f64(double) memory(none)
declare double @lml_diff_of_products_f64(double, double, double, double) memory(none)

; API: FP64: Construct a 3D double vector in x,y,z order with no normalization.
define dso_local %struct.LmlVec3d @lml_vec3_make_f64(double %x, double %y, double %z) nounwind memory(none) {
entry:
  %v0 = insertvalue %struct.LmlVec3d poison, double %x, 0
  %v1 = insertvalue %struct.LmlVec3d %v0, double %y, 1
  %v2 = insertvalue %struct.LmlVec3d %v1, double %z, 2
  ret %struct.LmlVec3d %v2
}

; API: FP64: Add two double vectors component by component with no normalization.
define dso_local %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %a, %struct.LmlVec3d %b) nounwind memory(none) {
entry:
  %ax = extractvalue %struct.LmlVec3d %a, 0
  %ay = extractvalue %struct.LmlVec3d %a, 1
  %az = extractvalue %struct.LmlVec3d %a, 2
  %bx = extractvalue %struct.LmlVec3d %b, 0
  %by = extractvalue %struct.LmlVec3d %b, 1
  %bz = extractvalue %struct.LmlVec3d %b, 2
  %rx = fadd double %ax, %bx
  %ry = fadd double %ay, %by
  %rz = fadd double %az, %bz
  %r = call %struct.LmlVec3d @lml_vec3_make_f64(double %rx, double %ry, double %rz)
  ret %struct.LmlVec3d %r
}

; API: FP64: Subtract the second double vector from the first component by component.
define dso_local %struct.LmlVec3d @lml_vec3_sub_f64(%struct.LmlVec3d %a, %struct.LmlVec3d %b) nounwind memory(none) {
entry:
  %ax = extractvalue %struct.LmlVec3d %a, 0
  %ay = extractvalue %struct.LmlVec3d %a, 1
  %az = extractvalue %struct.LmlVec3d %a, 2
  %bx = extractvalue %struct.LmlVec3d %b, 0
  %by = extractvalue %struct.LmlVec3d %b, 1
  %bz = extractvalue %struct.LmlVec3d %b, 2
  %rx = fsub double %ax, %bx
  %ry = fsub double %ay, %by
  %rz = fsub double %az, %bz
  %r = call %struct.LmlVec3d @lml_vec3_make_f64(double %rx, double %ry, double %rz)
  ret %struct.LmlVec3d %r
}

; API: FP64: Multiply all three double vector components by a scalar preserving its sign.
define dso_local %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %a, double %s) nounwind memory(none) {
entry:
  %ax = extractvalue %struct.LmlVec3d %a, 0
  %ay = extractvalue %struct.LmlVec3d %a, 1
  %az = extractvalue %struct.LmlVec3d %a, 2
  %rx = fmul double %ax, %s
  %ry = fmul double %ay, %s
  %rz = fmul double %az, %s
  %r = call %struct.LmlVec3d @lml_vec3_make_f64(double %rx, double %ry, double %rz)
  ret %struct.LmlVec3d %r
}

; API: FP64: Negate all three double vector components with no length normalization.
define dso_local %struct.LmlVec3d @lml_vec3_neg_f64(%struct.LmlVec3d %a) nounwind memory(none) {
entry:
  %ax = extractvalue %struct.LmlVec3d %a, 0
  %ay = extractvalue %struct.LmlVec3d %a, 1
  %az = extractvalue %struct.LmlVec3d %a, 2
  %rx = fneg double %ax
  %ry = fneg double %ay
  %rz = fneg double %az
  %r = call %struct.LmlVec3d @lml_vec3_make_f64(double %rx, double %ry, double %rz)
  ret %struct.LmlVec3d %r
}

; API: FP64: Return the signed inner product of two double vectors.
define dso_local double @lml_vec3_dot_f64(%struct.LmlVec3d %a, %struct.LmlVec3d %b) nounwind memory(none) {
entry:
  %ax = extractvalue %struct.LmlVec3d %a, 0
  %ay = extractvalue %struct.LmlVec3d %a, 1
  %az = extractvalue %struct.LmlVec3d %a, 2
  %bx = extractvalue %struct.LmlVec3d %b, 0
  %by = extractvalue %struct.LmlVec3d %b, 1
  %bz = extractvalue %struct.LmlVec3d %b, 2
  %p0 = fmul double %ax, %bx
  %p1 = call double @llvm.fmuladd.f64(double %ay, double %by, double %p0)
  %p2 = call double @llvm.fmuladd.f64(double %az, double %bz, double %p1)
  ret double %p2
}

; API: FP64: Return the absolute value of the double dot product.
define dso_local double @lml_vec3_abs_dot_f64(%struct.LmlVec3d %a, %struct.LmlVec3d %b) nounwind memory(none) {
entry:
  %d = call double @lml_vec3_dot_f64(%struct.LmlVec3d %a, %struct.LmlVec3d %b)
  %r = call double @llvm.fabs.f64(double %d)
  ret double %r
}

; API: FP64: Return the oriented cross product using compensated double product differences.
define dso_local %struct.LmlVec3d @lml_vec3_cross_compensated_f64(%struct.LmlVec3d %a, %struct.LmlVec3d %b) nounwind memory(none) {
entry:
  %ax = extractvalue %struct.LmlVec3d %a, 0
  %ay = extractvalue %struct.LmlVec3d %a, 1
  %az = extractvalue %struct.LmlVec3d %a, 2
  %bx = extractvalue %struct.LmlVec3d %b, 0
  %by = extractvalue %struct.LmlVec3d %b, 1
  %bz = extractvalue %struct.LmlVec3d %b, 2
  %cx = call double @lml_diff_of_products_f64(double %ay, double %bz, double %az, double %by)
  %cy = call double @lml_diff_of_products_f64(double %az, double %bx, double %ax, double %bz)
  %cz = call double @lml_diff_of_products_f64(double %ax, double %by, double %ay, double %bx)
  %r = call %struct.LmlVec3d @lml_vec3_make_f64(double %cx, double %cy, double %cz)
  ret %struct.LmlVec3d %r
}

; API: FP64: Return the squared Euclidean length of a double vector.
define dso_local double @lml_vec3_len_sq_f64(%struct.LmlVec3d %a) nounwind memory(none) {
entry:
  %r = call double @lml_vec3_dot_f64(%struct.LmlVec3d %a, %struct.LmlVec3d %a)
  ret double %r
}

define internal %struct.LmlVec3d @divide_components(%struct.LmlVec3d %a, double %d) nounwind memory(none) {
entry:
  %x = extractvalue %struct.LmlVec3d %a, 0
  %y = extractvalue %struct.LmlVec3d %a, 1
  %z = extractvalue %struct.LmlVec3d %a, 2
  %rx = fdiv double %x, %d
  %ry = fdiv double %y, %d
  %rz = fdiv double %z, %d
  %v = call %struct.LmlVec3d @lml_vec3_make_f64(double %rx, double %ry, double %rz)
  ret %struct.LmlVec3d %v
}

; Keep the normal-range dot/sqrt path. Otherwise return v = a / scale
; and its length separately so normalization never requires 1/|a| or
; even a representable |a|. Invalid vectors retain their nonfinite length.
%ScaledNorm = type { %struct.LmlVec3d, double, double }
define internal %ScaledNorm @scaled_norm(%struct.LmlVec3d %a) nounwind memory(none) alwaysinline {
entry:
  %sq = call double @lml_vec3_len_sq_f64(%struct.LmlVec3d %a)
  %normal = fcmp oge double %sq, f0x0010000000000000
  %finite = fcmp olt double %sq, +inf
  %ordinary = and i1 %normal, %finite
  br i1 %ordinary, label %done, label %check
check:
  %x = extractvalue %struct.LmlVec3d %a, 0
  %y = extractvalue %struct.LmlVec3d %a, 1
  %z = extractvalue %struct.LmlVec3d %a, 2
  %ax = call double @llvm.fabs.f64(double %x)
  %ay = call double @llvm.fabs.f64(double %y)
  %az = call double @llvm.fabs.f64(double %z)
  %xy = call double @llvm.maxnum.f64(double %ax, double %ay)
  %peak = call double @llvm.maxnum.f64(double %xy, double %az)
  %pos = fcmp ogt double %peak, 0.0
  %fin = fcmp olt double %peak, +inf
  %usable = and i1 %pos, %fin
  br i1 %usable, label %rescale, label %done
rescale:
  %scaled = call %struct.LmlVec3d @divide_components(%struct.LmlVec3d %a, double %peak)
  %small = call double @lml_vec3_len_sq_f64(%struct.LmlVec3d %scaled)
  br label %done
done:
  %v = phi %struct.LmlVec3d [ %a, %entry ], [ %a, %check ], [ %scaled, %rescale ]
  %s = phi double [ 1.0, %entry ], [ 1.0, %check ], [ %peak, %rescale ]
  %r = phi double [ %sq, %entry ], [ %sq, %check ], [ %small, %rescale ]
  %len = call double @llvm.sqrt.f64(double %r)
  %u = insertvalue %ScaledNorm poison, %struct.LmlVec3d %v, 0
  %b = insertvalue %ScaledNorm %u, double %len, 1
  %result = insertvalue %ScaledNorm %b, double %s, 2
  ret %ScaledNorm %result
}

; API: FP64: Return the Euclidean length of a double vector.
define dso_local double @lml_vec3_len_f64(%struct.LmlVec3d %a) nounwind memory(none) {
entry:
  %parts = call %ScaledNorm @scaled_norm(%struct.LmlVec3d %a)
  %l = extractvalue %ScaledNorm %parts, 1
  %s = extractvalue %ScaledNorm %parts, 2
  %length = fmul double %s, %l
  ret double %length
}

; API: FP64: Normalize a nonzero finite double vector, even if its length overflows. Zero and nonfinite inputs yield zero.
define dso_local %struct.LmlVec3d @lml_vec3_normalize_f64(%struct.LmlVec3d %a) nounwind memory(none) {
entry:
  %parts = call %ScaledNorm @scaled_norm(%struct.LmlVec3d %a)
  %l = extractvalue %ScaledNorm %parts, 1
  %pos = fcmp ogt double %l, 0.0
  %fin = fcmp olt double %l, +inf
  %ok = and i1 %pos, %fin
  br i1 %ok, label %norm, label %zero
norm:
  %v = extractvalue %ScaledNorm %parts, 0
  %r = call %struct.LmlVec3d @divide_components(%struct.LmlVec3d %v, double %l)
  ret %struct.LmlVec3d %r
zero:
  ret %struct.LmlVec3d zeroinitializer
}

; API: FP64: Flip the first vector when its dot product with the reference is negative.
define dso_local %struct.LmlVec3d @lml_vec3_face_forward_f64(%struct.LmlVec3d %v, %struct.LmlVec3d %ref) nounwind memory(none) {
entry:
  %d = call double @lml_vec3_dot_f64(%struct.LmlVec3d %v, %struct.LmlVec3d %ref)
  %neg = fcmp olt double %d, 0.0
  br i1 %neg, label %flip, label %keep
flip:
  %nv = call %struct.LmlVec3d @lml_vec3_neg_f64(%struct.LmlVec3d %v)
  ret %struct.LmlVec3d %nv
keep:
  ret %struct.LmlVec3d %v
}

; API: FP64: Build an orthonormal basis from a unit double vector using Duff et al. 2017.
define dso_local void @lml_orthonormal_basis_from_unit_vector_f64(%struct.LmlVec3d %v1, ptr captures(none) %out_v2, ptr captures(none) %out_v3) nounwind memory(argmem: write) {
entry:
  %x = extractvalue %struct.LmlVec3d %v1, 0
  %y = extractvalue %struct.LmlVec3d %v1, 1
  %z = extractvalue %struct.LmlVec3d %v1, 2
  %sgn = call double @llvm.copysign.f64(double 1.0, double %z)
  %sz = fadd double %sgn, %z
  %a = fdiv double -1.0, %sz
  %xy = fmul double %x, %y
  %b = fmul double %xy, %a
  %x2 = fmul double %x, %x
  %x2a = fmul double %x2, %a
  %sx2a = fmul double %sgn, %x2a
  %v2x = fadd double 1.0, %sx2a
  %v2y = fmul double %sgn, %b
  %v2z = fmul double %sgn, %x
  %v2z_n = fneg double %v2z
  %v2 = call %struct.LmlVec3d @lml_vec3_make_f64(double %v2x, double %v2y, double %v2z_n)
  %y2 = fmul double %y, %y
  %y2a = fmul double %y2, %a
  %v3y = fadd double %sgn, %y2a
  %ny = fneg double %y
  %v3 = call %struct.LmlVec3d @lml_vec3_make_f64(double %b, double %v3y, double %ny)
  store %struct.LmlVec3d %v2, ptr %out_v2, align 8
  store %struct.LmlVec3d %v3, ptr %out_v3, align 8
  ret void
}

; API: FP64: Return the unsigned angle in radians between two unit double vectors.
define dso_local double @lml_angle_between_unit_vectors_rad_f64(%struct.LmlVec3d %v1, %struct.LmlVec3d %v2) nounwind memory(none) {
entry:
  %d = call double @lml_vec3_dot_f64(%struct.LmlVec3d %v1, %struct.LmlVec3d %v2)
  %lt0 = fcmp olt double %d, 0.0
  br i1 %lt0, label %obtuse, label %acute
obtuse:
  %sum = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %v1, %struct.LmlVec3d %v2)
  %ls = call double @lml_vec3_len_f64(%struct.LmlVec3d %sum)
  %h = fmul double 0.5, %ls
  %as = call double @lml_safe_asin_f64(double %h)
  %as2 = fmul double 2.0, %as
  %r1 = fsub double f0x400921FB54442D18, %as2
  ret double %r1
acute:
  %diff = call %struct.LmlVec3d @lml_vec3_sub_f64(%struct.LmlVec3d %v1, %struct.LmlVec3d %v2)
  %ld = call double @lml_vec3_len_f64(%struct.LmlVec3d %diff)
  %h2 = fmul double 0.5, %ld
  %as_a = call double @lml_safe_asin_f64(double %h2)
  %r2 = fmul double 2.0, %as_a
  ret double %r2
}

; API: FP64: Build an orthonormal double frame with the supplied unit vector as its z axis.
define dso_local %struct.LmlFramed @lml_frame_from_unit_z_f64(%struct.LmlVec3d %z) nounwind memory(none) {
entry:
  %x = alloca %struct.LmlVec3d, align 8
  %y = alloca %struct.LmlVec3d, align 8
  call void @lml_orthonormal_basis_from_unit_vector_f64(%struct.LmlVec3d %z, ptr %x, ptr %y)
  %xv = load %struct.LmlVec3d, ptr %x, align 8
  %yv = load %struct.LmlVec3d, ptr %y, align 8
  %f0 = insertvalue %struct.LmlFramed poison, %struct.LmlVec3d %xv, 0
  %f1 = insertvalue %struct.LmlFramed %f0, %struct.LmlVec3d %yv, 1
  %f2 = insertvalue %struct.LmlFramed %f1, %struct.LmlVec3d %z, 2
  ret %struct.LmlFramed %f2
}

; API: FP64: Project a double direction onto an orthonormal frame's local axes.
define dso_local %struct.LmlVec3d @lml_frame_to_local_f64(%struct.LmlFramed %fr, %struct.LmlVec3d %v) nounwind memory(none) {
entry:
  %fx = extractvalue %struct.LmlFramed %fr, 0
  %fy = extractvalue %struct.LmlFramed %fr, 1
  %fz = extractvalue %struct.LmlFramed %fr, 2
  %lx = call double @lml_vec3_dot_f64(%struct.LmlVec3d %v, %struct.LmlVec3d %fx)
  %ly = call double @lml_vec3_dot_f64(%struct.LmlVec3d %v, %struct.LmlVec3d %fy)
  %lz = call double @lml_vec3_dot_f64(%struct.LmlVec3d %v, %struct.LmlVec3d %fz)
  %r = call %struct.LmlVec3d @lml_vec3_make_f64(double %lx, double %ly, double %lz)
  ret %struct.LmlVec3d %r
}

; API: FP64: Transform a local double direction back to world space using the frame axes.
define dso_local %struct.LmlVec3d @lml_frame_from_local_f64(%struct.LmlFramed %fr, %struct.LmlVec3d %v) nounwind memory(none) {
entry:
  %fx = extractvalue %struct.LmlFramed %fr, 0
  %fy = extractvalue %struct.LmlFramed %fr, 1
  %fz = extractvalue %struct.LmlFramed %fr, 2
  %vx = extractvalue %struct.LmlVec3d %v, 0
  %vy = extractvalue %struct.LmlVec3d %v, 1
  %vz = extractvalue %struct.LmlVec3d %v, 2
  %a = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %fx, double %vx)
  %b = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %fy, double %vy)
  %c = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %fz, double %vz)
  %ab = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %a, %struct.LmlVec3d %b)
  %r = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %ab, %struct.LmlVec3d %c)
  ret %struct.LmlVec3d %r
}

define internal i32 @oct_encode_comp_f64(double %f) nounwind memory(none) {
entry:
  %f1 = fadd double %f, 1.0
  %f2 = fmul double %f1, 0.5
  %fc = call double @lml_dclamp(double %f2, double 0.0, double 1.0)
  %sc = fmul double %fc, 65535.0
  %r = fadd double %sc, 0.5
  %i = fptosi double %r to i32
  ret i32 %i
}

; API: FP64: Encode a double unit direction into a packed pair of 16-bit octahedral coordinates.
define dso_local i32 @lml_octahedral_encode_f64(%struct.LmlVec3d %v) nounwind memory(none) {
entry:
  %vx = extractvalue %struct.LmlVec3d %v, 0
  %vy = extractvalue %struct.LmlVec3d %v, 1
  %vz = extractvalue %struct.LmlVec3d %v, 2
  %ax = call double @llvm.fabs.f64(double %vx)
  %ay = call double @llvm.fabs.f64(double %vy)
  %az = call double @llvm.fabs.f64(double %vz)
  %s1 = fadd double %ax, %ay
  %l1 = fadd double %s1, %az
  %l1_ok = fcmp ogt double %l1, 0.0
  br i1 %l1_ok, label %norm_l1, label %pack
norm_l1:
  %nx = fdiv double %vx, %l1
  %ny = fdiv double %vy, %l1
  %nz = fdiv double %vz, %l1
  %ge0 = fcmp oge double %nz, 0.0
  br i1 %ge0, label %pack, label %fold
fold:
  %anx = call double @llvm.fabs.f64(double %nx)
  %any = call double @llvm.fabs.f64(double %ny)
  %omy = fsub double 1.0, %any
  %omx = fsub double 1.0, %anx
  %fx = call double @llvm.copysign.f64(double %omy, double %nx)
  %fy = call double @llvm.copysign.f64(double %omx, double %ny)
  br label %pack
pack:
  %px = phi double [ 0.0, %entry ], [ %nx, %norm_l1 ], [ %fx, %fold ]
  %py = phi double [ 0.0, %entry ], [ %ny, %norm_l1 ], [ %fy, %fold ]
  %ex = call i32 @oct_encode_comp_f64(double %px)
  %ey = call i32 @oct_encode_comp_f64(double %py)
  %ey_sh = shl i32 %ey, 16
  %res = or i32 %ex, %ey_sh
  ret i32 %res
}

; API: FP64: Decode and normalize a packed octahedral direction into a double unit vector.
define dso_local %struct.LmlVec3d @lml_octahedral_decode_f64(i32 %packed) nounwind memory(none) {
entry:
  %xi = and i32 %packed, 65535
  %yi = lshr i32 %packed, 16
  %xf = uitofp i32 %xi to double
  %yf = uitofp i32 %yi to double
  %x0 = fmul double %xf, f0x3EF0001000100010
  %y0 = fmul double %yf, f0x3EF0001000100010
  %x1 = fmul double %x0, 2.0
  %y1 = fmul double %y0, 2.0
  %vx = fsub double %x1, 1.0
  %vy = fsub double %y1, 1.0
  %ax = call double @llvm.fabs.f64(double %vx)
  %ay = call double @llvm.fabs.f64(double %vy)
  %sxy = fadd double %ax, %ay
  %vz = fsub double 1.0, %sxy
  %lt0 = fcmp olt double %vz, 0.0
  br i1 %lt0, label %unfold, label %norm
unfold:
  %omy = fsub double 1.0, %ay
  %omx = fsub double 1.0, %ax
  %ux = call double @llvm.copysign.f64(double %omy, double %vx)
  %uy = call double @llvm.copysign.f64(double %omx, double %vy)
  br label %norm
norm:
  %rx = phi double [ %vx, %entry ], [ %ux, %unfold ]
  %ry = phi double [ %vy, %entry ], [ %uy, %unfold ]
  %raw = call %struct.LmlVec3d @lml_vec3_make_f64(double %rx, double %ry, double %vz)
  %res = call %struct.LmlVec3d @lml_vec3_normalize_f64(%struct.LmlVec3d %raw)
  ret %struct.LmlVec3d %res
}

; API: FP64: Return an empty double bounding box suitable for accumulating unions.
define dso_local %struct.LmlBounds3d @lml_bounds3_empty_f64() nounwind memory(none) {
entry:
  %pmax = call %struct.LmlVec3d @lml_vec3_make_f64(double f0x7FF0000000000000, double f0x7FF0000000000000, double f0x7FF0000000000000)
  %pmin = call %struct.LmlVec3d @lml_vec3_make_f64(double f0xFFF0000000000000, double f0xFFF0000000000000, double f0xFFF0000000000000)
  %b0 = insertvalue %struct.LmlBounds3d poison, %struct.LmlVec3d %pmax, 0
  %b1 = insertvalue %struct.LmlBounds3d %b0, %struct.LmlVec3d %pmin, 1
  ret %struct.LmlBounds3d %b1
}

; API: FP64: Extend double bounds to include a point, returning a new box.
define dso_local %struct.LmlBounds3d @lml_bounds3_union_pt_f64(%struct.LmlBounds3d %b, %struct.LmlVec3d %p) nounwind memory(none) {
entry:
  %b0x = extractvalue %struct.LmlBounds3d %b, 0, 0
  %b0y = extractvalue %struct.LmlBounds3d %b, 0, 1
  %b0z = extractvalue %struct.LmlBounds3d %b, 0, 2
  %b1x = extractvalue %struct.LmlBounds3d %b, 1, 0
  %b1y = extractvalue %struct.LmlBounds3d %b, 1, 1
  %b1z = extractvalue %struct.LmlBounds3d %b, 1, 2
  %px = extractvalue %struct.LmlVec3d %p, 0
  %py = extractvalue %struct.LmlVec3d %p, 1
  %pz = extractvalue %struct.LmlVec3d %p, 2
  %nx0 = fcmp olt double %px, %b0x
  %ny0 = fcmp olt double %py, %b0y
  %nz0 = fcmp olt double %pz, %b0z
  %mx0 = fcmp ogt double %px, %b1x
  %my0 = fcmp ogt double %py, %b1y
  %mz0 = fcmp ogt double %pz, %b1z
  %r0x = select i1 %nx0, double %px, double %b0x
  %r0y = select i1 %ny0, double %py, double %b0y
  %r0z = select i1 %nz0, double %pz, double %b0z
  %r1x = select i1 %mx0, double %px, double %b1x
  %r1y = select i1 %my0, double %py, double %b1y
  %r1z = select i1 %mz0, double %pz, double %b1z
  %v0 = call %struct.LmlVec3d @lml_vec3_make_f64(double %r0x, double %r0y, double %r0z)
  %v1 = call %struct.LmlVec3d @lml_vec3_make_f64(double %r1x, double %r1y, double %r1z)
  %rb0 = insertvalue %struct.LmlBounds3d poison, %struct.LmlVec3d %v0, 0
  %rb1 = insertvalue %struct.LmlBounds3d %rb0, %struct.LmlVec3d %v1, 1
  ret %struct.LmlBounds3d %rb1
}

; API: FP64: Return the smallest axis-aligned double box containing both input boxes.
define dso_local %struct.LmlBounds3d @lml_bounds3_union_box_f64(%struct.LmlBounds3d %a, %struct.LmlBounds3d %b) nounwind memory(none) {
entry:
  %a0x = extractvalue %struct.LmlBounds3d %a, 0, 0
  %b0x = extractvalue %struct.LmlBounds3d %b, 0, 0
  %r0x = call double @llvm.minnum.f64(double %a0x, double %b0x)
  %a0y = extractvalue %struct.LmlBounds3d %a, 0, 1
  %b0y = extractvalue %struct.LmlBounds3d %b, 0, 1
  %r0y = call double @llvm.minnum.f64(double %a0y, double %b0y)
  %a0z = extractvalue %struct.LmlBounds3d %a, 0, 2
  %b0z = extractvalue %struct.LmlBounds3d %b, 0, 2
  %r0z = call double @llvm.minnum.f64(double %a0z, double %b0z)
  %v0 = call %struct.LmlVec3d @lml_vec3_make_f64(double %r0x, double %r0y, double %r0z)
  %u0 = insertvalue %struct.LmlBounds3d poison, %struct.LmlVec3d %v0, 0
  %a1x = extractvalue %struct.LmlBounds3d %a, 1, 0
  %b1x = extractvalue %struct.LmlBounds3d %b, 1, 0
  %r1x = call double @llvm.maxnum.f64(double %a1x, double %b1x)
  %a1y = extractvalue %struct.LmlBounds3d %a, 1, 1
  %b1y = extractvalue %struct.LmlBounds3d %b, 1, 1
  %r1y = call double @llvm.maxnum.f64(double %a1y, double %b1y)
  %a1z = extractvalue %struct.LmlBounds3d %a, 1, 2
  %b1z = extractvalue %struct.LmlBounds3d %b, 1, 2
  %r1z = call double @llvm.maxnum.f64(double %a1z, double %b1z)
  %v1 = call %struct.LmlVec3d @lml_vec3_make_f64(double %r1x, double %r1y, double %r1z)
  %u1 = insertvalue %struct.LmlBounds3d %u0, %struct.LmlVec3d %v1, 1
  ret %struct.LmlBounds3d %u1
}

define internal %struct.LmlVec3d @half_diagonal(%struct.LmlVec3d %p0, %struct.LmlVec3d %p1) nounwind memory(none) {
entry:
  %lo = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %p0, double 0.5)
  %hi = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %p1, double 0.5)
  %v = call %struct.LmlVec3d @lml_vec3_sub_f64(%struct.LmlVec3d %hi, %struct.LmlVec3d %lo)
  ret %struct.LmlVec3d %v
}

define internal double @box_sum(double %dx, double %dy, double %dz) nounwind memory(none) alwaysinline {
entry:
  %xy = fmul double %dx, %dy
  %xz = fmul double %dx, %dz
  %yz = fmul double %dy, %dz
  %s0 = fadd double %xy, %xz
  %s1 = fadd double %s0, %yz
  ret double %s1
}

; API: FP64: Return the surface area of an ordered double bounding box.
define dso_local double @lml_bounds3_surface_area_f64(%struct.LmlBounds3d %b) nounwind memory(none) {
entry:
  %p0 = extractvalue %struct.LmlBounds3d %b, 0
  %p1 = extractvalue %struct.LmlBounds3d %b, 1
  %d = call %struct.LmlVec3d @lml_vec3_sub_f64(%struct.LmlVec3d %p1, %struct.LmlVec3d %p0)
  %dx = extractvalue %struct.LmlVec3d %d, 0
  %dy = extractvalue %struct.LmlVec3d %d, 1
  %dz = extractvalue %struct.LmlVec3d %d, 2
  %ex = fcmp olt double %dx, 0.0
  %ey = fcmp olt double %dy, 0.0
  %ez = fcmp olt double %dz, 0.0
  %exy = or i1 %ex, %ey
  %empty = or i1 %exy, %ez
  br i1 %empty, label %zero, label %area
zero:
  ret double 0.0
area:
  %sum = call double @box_sum(double %dx, double %dy, double %dz)
  %normal = fcmp oge double %sum, f0x07B0000000000000
  %finite = fcmp olt double %sum, +inf
  %regular = and i1 %normal, %finite
  br i1 %regular, label %finish, label %check
check:
  %ox = fcmp oeq double %dx, +inf
  %oy = fcmp oeq double %dy, +inf
  %oz = fcmp oeq double %dz, +inf
  %oxy = or i1 %ox, %oy
  %wide = or i1 %oxy, %oz
  br i1 %wide, label %large, label %check_tiny
large:
  ; Halve only the overflowing extent. The other widths may be
  ; subnormal, so halving the entire box would lose finite areas.
  %half = call %struct.LmlVec3d @half_diagonal(%struct.LmlVec3d %p0, %struct.LmlVec3d %p1)
  %hx = extractvalue %struct.LmlVec3d %half, 0
  %hy = extractvalue %struct.LmlVec3d %half, 1
  %hz = extractvalue %struct.LmlVec3d %half, 2
  %hyz = select i1 %oy, double %hy, double %hz
  %w = select i1 %ox, double %hx, double %hyz
  %u = select i1 %ox, double %dy, double %dx
  %v = select i1 %oxy, double %dz, double %dy
  %uv = fadd double %u, %v
  ; The full width already exceeds the largest finite value.
  %over = fcmp ogt double %uv, 0.5
  br i1 %over, label %infinite, label %thin
infinite:
  ret double +inf
thin:
  %strip = fmul double %w, %uv
  %sides = fmul double %strip, 4.0
  %face = fmul double %u, %v
  %ends = fmul double %face, 2.0
  %total = fadd double %sides, %ends
  ret double %total
check_tiny:
  ; A tiny product can lose its last bit before doubling. Leave
  ; single-axis lines with extremely large extents unscaled.
  %mxy = call double @llvm.maxnum.f64(double %dx, double %dy)
  %m = call double @llvm.maxnum.f64(double %mxy, double %dz)
  %safe = fcmp olt double %m, f0x5FF0000000000000
  %tiny = and i1 %finite, %safe
  br i1 %tiny, label %rescale, label %finish
rescale:
  %sx = fmul double %dx, f0x5FF0000000000000
  %sy = fmul double %dy, f0x5FF0000000000000
  %sz = fmul double %dz, f0x5FF0000000000000
  %scaled = call double @box_sum(double %sx, double %sy, double %sz)
  %small = fmul double %scaled, f0x0008000000000000
  ret double %small
finish:
  %res = fmul double 2.0, %sum
  ret double %res
}

; API: FP64: Return the longest axis index (0=x, 1=y, 2=z) of a double bounding box.
define dso_local i32 @lml_bounds3_longest_axis_f64(%struct.LmlBounds3d %b) nounwind memory(none) {
entry:
  %p0 = extractvalue %struct.LmlBounds3d %b, 0
  %p1 = extractvalue %struct.LmlBounds3d %b, 1
  %d = call %struct.LmlVec3d @lml_vec3_sub_f64(%struct.LmlVec3d %p1, %struct.LmlVec3d %p0)
  %dx = extractvalue %struct.LmlVec3d %d, 0
  %dy = extractvalue %struct.LmlVec3d %d, 1
  %dz = extractvalue %struct.LmlVec3d %d, 2
  %ox = fcmp oeq double %dx, +inf
  %oy = fcmp oeq double %dy, +inf
  %oz = fcmp oeq double %dz, +inf
  %oxy = or i1 %ox, %oy
  %wide = or i1 %oxy, %oz
  br i1 %wide, label %scale, label %compare
scale:
  %half = call %struct.LmlVec3d @half_diagonal(%struct.LmlVec3d %p0, %struct.LmlVec3d %p1)
  br label %compare
compare:
  %delta = phi %struct.LmlVec3d [ %d, %entry ], [ %half, %scale ]
  %x = extractvalue %struct.LmlVec3d %delta, 0
  %y = extractvalue %struct.LmlVec3d %delta, 1
  %z = extractvalue %struct.LmlVec3d %delta, 2
  %x_gt_y = fcmp ogt double %x, %y
  %x_gt_z = fcmp ogt double %x, %z
  %is_x = and i1 %x_gt_y, %x_gt_z
  %y_gt_z = fcmp ogt double %y, %z
  %yz = select i1 %y_gt_z, i32 1, i32 2
  %res = select i1 %is_x, i32 0, i32 %yz
  ret i32 %res
}

declare i1 @llvm.is.fpclass.f64(double, i32 immarg)

; A finite slab offset may overflow before a small reciprocal direction
; scales it back into range. Preserve the usual rounded subtraction and
; product on every other axis, including grazing 0 * infinity.
define internal double @ray_time(double %wall, double %o, double %inv) nounwind memory(none) alwaysinline {
entry:
  %delta = fsub double %wall, %o
  %ordinary = fmul double %delta, %inv
  %wide = call i1 @llvm.is.fpclass.f64(double %delta, i32 516)
  br i1 %wide, label %scale, label %normal
normal:
  ret double %ordinary
scale:
  %a = fmul double %wall, 0.5
  %b = fmul double %o, 0.5
  %d = fsub double %a, %b
  %m = fmul double %inv, 2.0
  %scaled = fmul double %d, %m
  ret double %scaled
}

; Restore a common time scale for a subnormal intersection interval.
; Two factors of 2^576 bring even the product of two minimum
; subnormals into the normal range. Keep exact zero offsets intact if
; scaling an unrelated large reciprocal direction creates an infinity.
define internal double @tiny_ray_time(double %wall, double %o, double %inv, double %old) nounwind memory(none) alwaysinline {
entry:
  %delta = fsub double %wall, %o
  %a = fmul double %delta, f0x63F0000000000000
  %b = fmul double %inv, f0x63F0000000000000
  %time = fmul double %a, %b
  %valid = fcmp ord double %time, %time
  %result = select i1 %valid, double %time, double %old
  ret double %result
}

; API: FP64: Test double bounds against a ray with gamma(3) padding and NaN-safe grazing handling.
define dso_local i32 @lml_bounds3_intersects_ray_f64(ptr captures(none) %bounds_p, %struct.LmlVec3d %ray_o, %struct.LmlVec3d %inv_d, double %ray_tmax, i32 %dir_is_neg_mask) nounwind memory(argmem: read) alwaysinline {
entry:
  %b = load %struct.LmlBounds3d, ptr %bounds_p, align 8
  %p0x = extractvalue %struct.LmlBounds3d %b, 0, 0
  %p0y = extractvalue %struct.LmlBounds3d %b, 0, 1
  %p0z = extractvalue %struct.LmlBounds3d %b, 0, 2
  %p1x = extractvalue %struct.LmlBounds3d %b, 1, 0
  %p1y = extractvalue %struct.LmlBounds3d %b, 1, 1
  %p1z = extractvalue %struct.LmlBounds3d %b, 1, 2
  %nx = and i32 %dir_is_neg_mask, 1
  %ny = and i32 %dir_is_neg_mask, 2
  %nz = and i32 %dir_is_neg_mask, 4
  %bx = icmp ne i32 %nx, 0
  %by = icmp ne i32 %ny, 0
  %bz = icmp ne i32 %nz, 0
  %minx = select i1 %bx, double %p1x, double %p0x
  %maxx = select i1 %bx, double %p0x, double %p1x
  %miny = select i1 %by, double %p1y, double %p0y
  %maxy = select i1 %by, double %p0y, double %p1y
  %minz = select i1 %bz, double %p1z, double %p0z
  %maxz = select i1 %bz, double %p0z, double %p1z
  %ox = extractvalue %struct.LmlVec3d %ray_o, 0
  %oy = extractvalue %struct.LmlVec3d %ray_o, 1
  %oz = extractvalue %struct.LmlVec3d %ray_o, 2
  %ix = extractvalue %struct.LmlVec3d %inv_d, 0
  %iy = extractvalue %struct.LmlVec3d %inv_d, 1
  %iz = extractvalue %struct.LmlVec3d %inv_d, 2
  %tx0_0 = call double @ray_time(double %minx, double %ox, double %ix)
  %ty0_0 = call double @ray_time(double %miny, double %oy, double %iy)
  %tz0_0 = call double @ray_time(double %minz, double %oz, double %iz)
  %tx1_r_0 = call double @ray_time(double %maxx, double %ox, double %ix)
  %ty1_r_0 = call double @ray_time(double %maxy, double %oy, double %iy)
  %tz1_r_0 = call double @ray_time(double %maxz, double %oz, double %iz)
  br label %reduce
scale_times:
  %tx0_1 = call double @tiny_ray_time(double %minx, double %ox, double %ix, double %tx0_0)
  %ty0_1 = call double @tiny_ray_time(double %miny, double %oy, double %iy, double %ty0_0)
  %tz0_1 = call double @tiny_ray_time(double %minz, double %oz, double %iz, double %tz0_0)
  %tx1_r_1 = call double @tiny_ray_time(double %maxx, double %ox, double %ix, double %tx1_r_0)
  %ty1_r_1 = call double @tiny_ray_time(double %maxy, double %oy, double %iy, double %ty1_r_0)
  %tz1_r_1 = call double @tiny_ray_time(double %maxz, double %oz, double %iz, double %tz1_r_0)
  %limit0 = fmul double %ray_tmax, f0x63F0000000000000
  %limit1 = fmul double %limit0, f0x63F0000000000000
  br label %reduce
reduce:
  %first = phi i1 [ true, %entry ], [ false, %scale_times ]
  %limit = phi double [ %ray_tmax, %entry ], [ %limit1, %scale_times ]
  %tx0 = phi double [ %tx0_0, %entry ], [ %tx0_1, %scale_times ]
  %ty0 = phi double [ %ty0_0, %entry ], [ %ty0_1, %scale_times ]
  %tz0 = phi double [ %tz0_0, %entry ], [ %tz0_1, %scale_times ]
  %tx1_r = phi double [ %tx1_r_0, %entry ], [ %tx1_r_1, %scale_times ]
  %ty1_r = phi double [ %ty1_r_0, %entry ], [ %ty1_r_1, %scale_times ]
  %tz1_r = phi double [ %tz1_r_0, %entry ], [ %tz1_r_1, %scale_times ]
  %tx1 = fmul double %tx1_r, f0x3FF0000000000003
  %ty1 = fmul double %ty1_r, f0x3FF0000000000003
  %tz1 = fmul double %tz1_r, f0x3FF0000000000003
  %c_tx0 = fcmp ogt double %tx0, 0.0
  %t0_x = select i1 %c_tx0, double %tx0, double 0.0
  %c_ty0 = fcmp ogt double %ty0, %t0_x
  %t0_xy = select i1 %c_ty0, double %ty0, double %t0_x
  %c_tz0 = fcmp ogt double %tz0, %t0_xy
  %t0 = select i1 %c_tz0, double %tz0, double %t0_xy
  %c_tx1 = fcmp olt double %tx1, %limit
  %t1_x = select i1 %c_tx1, double %tx1, double %limit
  %c_ty1 = fcmp olt double %ty1, %t1_x
  %t1_xy = select i1 %c_ty1, double %ty1, double %t1_x
  %c_tz1 = fcmp olt double %tz1, %t1_xy
  %t1 = select i1 %c_tz1, double %tz1, double %t1_xy
  %oix = fcmp ord double %ox, %ix
  %oiy = fcmp ord double %oy, %iy
  %oiz = fcmp ord double %oz, %iz
  %bx_o = fcmp ord double %minx, %maxx
  %by_o = fcmp ord double %miny, %maxy
  %bz_o = fcmp ord double %minz, %maxz
  %t_o = fcmp ord double %limit, %limit
  %a0 = and i1 %oix, %oiy
  %a1 = and i1 %oiz, %bx_o
  %a2 = and i1 %by_o, %bz_o
  %a3 = and i1 %a0, %a1
  %a4 = and i1 %a2, %t_o
  %inputs_ok = and i1 %a3, %a4
  %nonnegative = fcmp oge double %t1, 0.0
  %small = fcmp olt double %t1, f0x0010000000000000
  %tiny = and i1 %nonnegative, %small
  %retry = and i1 %tiny, %first
  br i1 %retry, label %scale_times, label %test
test:
  %ok0 = fcmp ole double %t0, %t1
  %ok1 = fcmp olt double %t0, %limit
  %ok2 = fcmp ogt double %t1, 0.0
  %ok01 = and i1 %ok0, %ok1
  %hit0 = and i1 %ok01, %ok2
  %hit = and i1 %hit0, %inputs_ok
  %res = zext i1 %hit to i32
  ret i32 %res
}

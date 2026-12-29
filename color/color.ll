; SPDX-License-Identifier: Apache-2.0 (see LICENSES/Apache-2.0.txt)
; Adapted and modified from pbrt-ports/ll/apps/imgtool/img_ops.ll, lib/math/spectrum.ll and lib/io/image.ll.
; pbrt is Copyright(c) 1998-2020 Matt Pharr, Wenzel Jakob, and Greg Humphreys.

%struct.LmlVec2f = type { float, float }
%struct.LmlVec3f = type { float, float, float }
%struct.LmlMat3 = type { [9 x float] }
%struct.LmlColorSpace = type {
  %struct.LmlVec2f, %struct.LmlVec2f, %struct.LmlVec2f, %struct.LmlVec2f,
  %struct.LmlMat3, %struct.LmlMat3
}

declare float @llvm.fabs.f32(float)
declare void @lml_mat3_identity(ptr)
declare void @lml_mat3_mul(ptr, ptr, ptr)
declare i32 @lml_mat3_invert(ptr, ptr)
declare %struct.LmlVec3f @lml_mat3_mul_vec3(ptr, %struct.LmlVec3f)
declare %struct.LmlVec3f @lml_vec3_make(float, float, float)

; Standard RGBColorSpace chromaticities [rx, ry, gx, gy, bx, by, wx, wy] matching pbrt-v4:
;   row 0 (id=1): sRGB, row 1 (id=2): Display P3, row 2 (id=3): Rec2020, row 3 (id=4): ACES2065-1
@g_std_chroma = private unnamed_addr constant [4 x [8 x float]] [
  [8 x float] [ float f0x3F23D70A, float f0x3EA8F5C3, float f0x3E99999A, float f0x3F19999A, float f0x3E19999A, float f0x3D75C28F, float f0x3EA01DBF, float f0x3EA875BB ],
  [8 x float] [ float f0x3F2E147B, float f0x3EA3D70A, float f0x3E87AE14, float f0x3F30A3D7, float f0x3E19999A, float f0x3D75C28F, float f0x3EA01DBF, float f0x3EA875BB ],
  [8 x float] [ float f0x3F353F7D, float f0x3E958106, float f0x3E2E147B, float f0x3F4C0831, float f0x3E0624DD, float f0x3D3C6A7F, float f0x3EA01DBF, float f0x3EA875BB ],
  [8 x float] [ float f0x3F3C154D, float f0x3E87D567, float 0.0, float 1.0, float f0x38D1B717, float f0xBD9DB22D, float f0x3EA4B325, float f0x3EACE35C ]
], align 4

@g_lms_from_xyz = private constant [9 x float] [
  float f0x3F652546, float f0x3E886595, float f0xBE25460B,
  float f0xBF400D1B, float f0x3FDB53F8, float f0x3D1652BD,
  float f0x3D1F559B, float f0xBD8C49BA, float f0x3F83C9EF
], align 4

@g_xyz_from_lms = private constant [9 x float] [
  float f0x3F7CAB93, float f0xBE169553, float f0x3E23CD57,
  float f0x3EDD5715, float f0x3F04B33E, float f0x3D49E592,
  float f0xBC0BBBCB, float f0x3D2403EB, float f0x3F77EEC4
], align 4

; API: Compare two chromaticity components with the library tolerance, not bit equality.
define dso_local i1 @lml_color_chroma_close(float %a, float %b) nounwind memory(none) {
entry:
  %eq = fcmp oeq float %a, %b
  br i1 %eq, label %yes, label %rel
yes:
  ret i1 true
rel:
  %d = fsub float %a, %b
  %ad = call float @llvm.fabs.f32(float %d)
  %ab = call float @llvm.fabs.f32(float %b)
  %b_z = fcmp oeq float %ab, 0.0
  br i1 %b_z, label %abs_cmp, label %rel_cmp
abs_cmp:
  %ok_abs = fcmp olt float %ad, f0x3A83126F ; 1e-3
  ret i1 %ok_abs
rel_cmp:
  %q = fdiv float %ad, %ab
  %ok = fcmp olt float %q, f0x3A83126F ; 1e-3
  ret i1 %ok
}

; API: Borrow eight static xy floats for color space IDs 1 through 4. Invalid IDs return null. Do not free the array.
define dso_local ptr @lml_color_chromaticities(i32 %id) nounwind memory(none) {
entry:
  %i = sub i32 %id, 1
  %known = icmp ult i32 %i, 4
  %p = getelementptr [8 x float], ptr @g_std_chroma, i32 %i
  %r = select i1 %known, ptr %p, ptr null
  ret ptr %r
}

; API: Compare eight chromaticity floats to the standard spaces and return their ID, or 0 if unknown.
define dso_local i32 @lml_color_identify(ptr captures(none) %vp) nounwind memory(read) {
match_init:
  br label %match_row
match_row:
  %row = phi i64 [ 0, %match_init ], [ %row1, %match_next ]
  %row_done = icmp sge i64 %row, 4
  br i1 %row_done, label %ret0, label %match_elem
match_elem:
  %col = phi i64 [ 0, %match_row ], [ %col1, %match_col_ok ]
  %col_done = icmp sge i64 %col, 8
  br i1 %col_done, label %match_found, label %match_cmp
match_cmp:
  %fp = getelementptr float, ptr %vp, i64 %col
  %fv = load float, ptr %fp, align 1
  %rp = getelementptr [4 x [8 x float]], ptr @g_std_chroma, i64 0, i64 %row, i64 %col
  %rv = load float, ptr %rp, align 4
  %ok_c = call i1 @lml_color_chroma_close(float %fv, float %rv)
  br i1 %ok_c, label %match_col_ok, label %match_next
match_col_ok:
  %col1 = add i64 %col, 1
  br label %match_elem
match_found:
  %id64 = add i64 %row, 1
  %id32 = trunc i64 %id64 to i32
  ret i32 %id32
match_next:
  %row1 = add i64 %row, 1
  br label %match_row
ret0:
  ret i32 0
}

; API: Reconstruct XYZ from xy with unit Y. Supply nonzero y for a defined chromaticity.
define dso_local %struct.LmlVec3f @lml_color_xy_to_xyz(float %x, float %y) nounwind memory(none) {
entry:
  %yz = fcmp oeq float %y, 0.0
  br i1 %yz, label %ret_z, label %calc
ret_z:
  %rz = call %struct.LmlVec3f @lml_vec3_make(float 0.0, float 0.0, float 0.0)
  ret %struct.LmlVec3f %rz
calc:
  %X = fdiv float %x, %y
  %s = fadd float %x, %y
  %om = fsub float 1.0, %s
  %Z = fdiv float %om, %y
  %r = call %struct.LmlVec3f @lml_vec3_make(float %X, float 1.0, float %Z)
  ret %struct.LmlVec3f %r
}

; API: Write a 3×3 adaptation matrix from source xy white to target xy white, not transformed color samples.
define dso_local void @lml_color_white_balance_matrix(float %sx, float %sy, float %tx, float %ty, ptr %out_m) nounwind {
entry:
  %diag = alloca %struct.LmlMat3, align 4
  %tmp = alloca %struct.LmlMat3, align 4
  %sxyz = call %struct.LmlVec3f @lml_color_xy_to_xyz(float %sx, float %sy)
  %txyz = call %struct.LmlVec3f @lml_color_xy_to_xyz(float %tx, float %ty)
  %slms = call %struct.LmlVec3f @lml_mat3_mul_vec3(ptr @g_lms_from_xyz, %struct.LmlVec3f %sxyz)
  %tlms = call %struct.LmlVec3f @lml_mat3_mul_vec3(ptr @g_lms_from_xyz, %struct.LmlVec3f %txyz)
  %s0 = extractvalue %struct.LmlVec3f %slms, 0
  %s1 = extractvalue %struct.LmlVec3f %slms, 1
  %s2 = extractvalue %struct.LmlVec3f %slms, 2
  %t0 = extractvalue %struct.LmlVec3f %tlms, 0
  %t1 = extractvalue %struct.LmlVec3f %tlms, 1
  %t2 = extractvalue %struct.LmlVec3f %tlms, 2
  %z0 = fcmp oeq float %s0, 0.0
  %z1 = fcmp oeq float %s1, 0.0
  %z2 = fcmp oeq float %s2, 0.0
  %q0 = fdiv float %t0, %s0
  %q1 = fdiv float %t1, %s1
  %q2 = fdiv float %t2, %s2
  %d0 = select i1 %z0, float 0.0, float %q0
  %d1 = select i1 %z1, float 0.0, float %q1
  %d2 = select i1 %z2, float 0.0, float %q2
  store [9 x float] zeroinitializer, ptr %diag, align 4
  %p0 = getelementptr float, ptr %diag, i64 0
  %p4 = getelementptr float, ptr %diag, i64 4
  %p8 = getelementptr float, ptr %diag, i64 8
  store float %d0, ptr %p0, align 4
  store float %d1, ptr %p4, align 4
  store float %d2, ptr %p8, align 4
  call void @lml_mat3_mul(ptr @g_xyz_from_lms, ptr %diag, ptr %tmp)
  call void @lml_mat3_mul(ptr %tmp, ptr @g_lms_from_xyz, ptr %out_m)
  ret void
}

; API: Write the 3×3 linear RGB conversion between two initialized color spaces. Does not apply a transfer curve.
define dso_local void @lml_color_rgb_conversion_matrix(ptr %src_cs, ptr %dst_cs, ptr %out_m) nounwind {
entry:
  %same = icmp eq ptr %src_cs, %dst_cs
  br i1 %same, label %ident, label %mul
ident:
  call void @lml_mat3_identity(ptr %out_m)
  ret void
mul:
  %s_xfr = getelementptr %struct.LmlColorSpace, ptr %src_cs, i64 0, i32 4
  %d_rfx = getelementptr %struct.LmlColorSpace, ptr %dst_cs, i64 0, i32 5
  call void @lml_mat3_mul(ptr %d_rfx, ptr %s_xfr, ptr %out_m)
  ret void
}

declare <3 x double> @llvm.fabs.v3f64(<3 x double>)
declare double @llvm.vector.reduce.fadd.v3f64(double, <3 x double>)
declare double @llvm.fabs.f64(double)
declare hidden i1 @lml_mat3_full_rank_f64(ptr captures(none)) nounwind memory(argmem: read)

define internal <3 x double> @color_row(ptr captures(none) %p, i1 %wide) nounwind memory(argmem: read) alwaysinline {
entry:
  br i1 %wide, label %fp64, label %fp32
fp64:
  %d = load <3 x double>, ptr %p, align 8
  ret <3 x double> %d
fp32:
  %f = load <3 x float>, ptr %p, align 4
  %v = fpext <3 x float> %f to <3 x double>
  ret <3 x double> %v
}

; Each primary must have nonzero weight in the white point. A rounded
; inverse can hide a zero behind cancellation. Use eight epsilons times
; the absolute dot product only to select a more precise determinant test.
define hidden i1 @lml_color_check_weights(ptr captures(none) %basis, ptr captures(none) %inv, ptr captures(none) %white, ptr captures(none) %weights, i1 %wide) nounwind memory(argmem: read) {
entry:
  %probe = alloca [9 x double], align 8
  %w = call <3 x double> @color_row(ptr %white, i1 %wide)
  %c = call <3 x double> @color_row(ptr %weights, i1 %wide)
  %step = select i1 %wide, i64 24, i64 12
  %eps = select i1 %wide, double f0x3CE0000000000000, double f0x3EB0000000000000
  br label %check
check:
  %i = phi i64 [ 0, %entry ], [ %next, %advance ]
  %offset = mul i64 %step, %i
  %row = getelementptr i8, ptr %inv, i64 %offset
  %v = call <3 x double> @color_row(ptr %row, i1 %wide)
  %terms = fmul <3 x double> %v, %w
  %abs = call <3 x double> @llvm.fabs.v3f64(<3 x double> %terms)
  %sum = call double @llvm.vector.reduce.fadd.v3f64(double 0.0, <3 x double> %abs)
  %limit = fmul double %sum, %eps
  %weight = extractelement <3 x double> %c, i64 %i
  %mag = call double @llvm.fabs.f64(double %weight)
  %resolved = fcmp ogt double %mag, %limit
  br i1 %resolved, label %advance, label %replace
replace:
  ; Cramer's rule. Replace column i with W in the original matrix.
  %j = phi i64 [ 0, %check ], [ %jn, %replace ]
  %start = mul i64 %step, %j
  %src = getelementptr i8, ptr %basis, i64 %start
  %a = call <3 x double> @color_row(ptr %src, i1 %wide)
  %wj = extractelement <3 x double> %w, i64 %j
  %b = insertelement <3 x double> %a, double %wj, i64 %i
  %at = mul i64 %j, 3
  %dst = getelementptr double, ptr %probe, i64 %at
  store <3 x double> %b, ptr %dst, align 8
  %jn = add i64 %j, 1
  %more = icmp ult i64 %jn, 3
  br i1 %more, label %replace, label %det
det:
  %nonzero = call i1 @lml_mat3_full_rank_f64(ptr %probe)
  br i1 %nonzero, label %advance, label %fail
advance:
  %next = add i64 %i, 1
  %again = icmp ult i64 %next, 3
  br i1 %again, label %check, label %done
fail:
  ret i1 false
done:
  ret i1 true
}

; Accept a measured XYZ white directly; do not renormalize its luminance.
; API: Use primary XYZ vectors and white XYZ to write two inverse 3×3 matrices. Check for 1 before reading outputs.
define dso_local i32 @lml_color_matrices(%struct.LmlVec3f %R, %struct.LmlVec3f %G, %struct.LmlVec3f %B, %struct.LmlVec3f %W, ptr %xyz_from_rgb, ptr %rgb_from_xyz) nounwind {
entry:
  %result = call i32 @build_matrices(%struct.LmlVec3f %R, %struct.LmlVec3f %G, %struct.LmlVec3f %B, %struct.LmlVec3f %W, ptr %xyz_from_rgb, ptr %rgb_from_xyz, i1 true)
  ret i32 %result
}

; Check degeneracy in the supplied coordinates. For xy inputs two adjacent
; points can become identical after converting both to unit-Y XYZ.
define internal i32 @build_matrices(%struct.LmlVec3f %R, %struct.LmlVec3f %G, %struct.LmlVec3f %B, %struct.LmlVec3f %W, ptr %xyz_from_rgb, ptr %rgb_from_xyz, i1 %measured) nounwind {
entry:
  %white = alloca %struct.LmlVec3f, align 4
  %weights = alloca %struct.LmlVec3f, align 4
  %rgb_m = alloca %struct.LmlMat3, align 4
  %rgb_inv = alloca %struct.LmlMat3, align 4
  %diag_m = alloca %struct.LmlMat3, align 4
  %Rx = extractvalue %struct.LmlVec3f %R, 0
  %Ry = extractvalue %struct.LmlVec3f %R, 1
  %Rz = extractvalue %struct.LmlVec3f %R, 2
  %Gx = extractvalue %struct.LmlVec3f %G, 0
  %Gy = extractvalue %struct.LmlVec3f %G, 1
  %Gz = extractvalue %struct.LmlVec3f %G, 2
  %Bx = extractvalue %struct.LmlVec3f %B, 0
  %By = extractvalue %struct.LmlVec3f %B, 1
  %Bz = extractvalue %struct.LmlVec3f %B, 2
  %rm0 = getelementptr float, ptr %rgb_m, i64 0
  %rm1 = getelementptr float, ptr %rgb_m, i64 1
  %rm2 = getelementptr float, ptr %rgb_m, i64 2
  %rm3 = getelementptr float, ptr %rgb_m, i64 3
  %rm4 = getelementptr float, ptr %rgb_m, i64 4
  %rm5 = getelementptr float, ptr %rgb_m, i64 5
  %rm6 = getelementptr float, ptr %rgb_m, i64 6
  %rm7 = getelementptr float, ptr %rgb_m, i64 7
  %rm8 = getelementptr float, ptr %rgb_m, i64 8
  store float %Rx, ptr %rm0, align 4
  store float %Gx, ptr %rm1, align 4
  store float %Bx, ptr %rm2, align 4
  store float %Ry, ptr %rm3, align 4
  store float %Gy, ptr %rm4, align 4
  store float %By, ptr %rm5, align 4
  store float %Rz, ptr %rm6, align 4
  store float %Gz, ptr %rm7, align 4
  store float %Bz, ptr %rm8, align 4
  %ok1 = call i32 @lml_mat3_invert(ptr %rgb_m, ptr %rgb_inv)
  %b_ok1 = icmp ne i32 %ok1, 0
  br i1 %b_ok1, label %inv1_ok, label %fail
inv1_ok:
  %C = call %struct.LmlVec3f @lml_mat3_mul_vec3(ptr %rgb_inv, %struct.LmlVec3f %W)
  br i1 %measured, label %validate, label %build
validate:
  store %struct.LmlVec3f %W, ptr %white, align 4
  store %struct.LmlVec3f %C, ptr %weights, align 4
  %valid = call i1 @lml_color_check_weights(ptr %rgb_m, ptr %rgb_inv, ptr %white, ptr %weights, i1 false)
  br i1 %valid, label %build, label %fail
build:
  %Cx = extractvalue %struct.LmlVec3f %C, 0
  %Cy = extractvalue %struct.LmlVec3f %C, 1
  %Cz = extractvalue %struct.LmlVec3f %C, 2
  store [9 x float] zeroinitializer, ptr %diag_m, align 4
  %dm0 = getelementptr float, ptr %diag_m, i64 0
  %dm4 = getelementptr float, ptr %diag_m, i64 4
  %dm8 = getelementptr float, ptr %diag_m, i64 8
  store float %Cx, ptr %dm0, align 4
  store float %Cy, ptr %dm4, align 4
  store float %Cz, ptr %dm8, align 4
  call void @lml_mat3_mul(ptr %rgb_m, ptr %diag_m, ptr %xyz_from_rgb)
  %ok2 = call i32 @lml_mat3_invert(ptr %xyz_from_rgb, ptr %rgb_from_xyz)
  %b_ok2 = icmp ne i32 %ok2, 0
  br i1 %b_ok2, label %ok, label %fail
ok:
  ret i32 1
fail:
  ret i32 0
}

; Test xy collinearity before the division by y can perturb it. Negative
; signed area is valid for both primaries and white points.
define internal i1 @xy_triangle(double %ax, double %ay, double %bx, double %by, double %cx, double %cy) nounwind memory(none) {
entry:
  %ux = fsub double %ax, %cx
  %uy = fsub double %ay, %cy
  %vx = fsub double %bx, %cx
  %vy = fsub double %by, %cy
  %p = fmul double %ux, %vy
  %q = fmul double %uy, %vx
  %ok = fcmp one double %p, %q
  ret i1 %ok
}

; Build into temporaries so singular inputs never partially change a space.
; API: Construct a color space from chromaticities; use fresh output and check success before applying matrices.
define dso_local i32 @lml_color_init(ptr %input, ptr %out) nounwind {
entry:
  %xyz_from_rgb = alloca %struct.LmlMat3, align 4
  %rgb_from_xyz = alloca %struct.LmlMat3, align 4
  %bad0 = icmp eq ptr %input, null
  %bad1 = icmp eq ptr %out, null
  %bad = or i1 %bad0, %bad1
  br i1 %bad, label %fail, label %load_chroma
load_chroma:
  %p0 = getelementptr float, ptr %input, i64 0
  %p1 = getelementptr float, ptr %input, i64 1
  %p2 = getelementptr float, ptr %input, i64 2
  %p3 = getelementptr float, ptr %input, i64 3
  %p4 = getelementptr float, ptr %input, i64 4
  %p5 = getelementptr float, ptr %input, i64 5
  %p6 = getelementptr float, ptr %input, i64 6
  %p7 = getelementptr float, ptr %input, i64 7
  %rx = load float, ptr %p0, align 4
  %ry = load float, ptr %p1, align 4
  %gx = load float, ptr %p2, align 4
  %gy = load float, ptr %p3, align 4
  %bx = load float, ptr %p4, align 4
  %by = load float, ptr %p5, align 4
  %wx = load float, ptr %p6, align 4
  %wy = load float, ptr %p7, align 4

  ; Validate finite coordinates and nonzero primary y and positive white y (non-degenerate CIE xy)
  %arx = call float @llvm.fabs.f32(float %rx)
  %agx = call float @llvm.fabs.f32(float %gx)
  %abx = call float @llvm.fabs.f32(float %bx)
  %awx = call float @llvm.fabs.f32(float %wx)
  %fx0 = fcmp olt float %arx, f0x7F800000
  %fx1 = fcmp olt float %agx, f0x7F800000
  %fx2 = fcmp olt float %abx, f0x7F800000
  %fx3 = fcmp olt float %awx, f0x7F800000
  %abs_ry = call float @llvm.fabs.f32(float %ry)
  %ry0 = fcmp ogt float %abs_ry, 0.0
  %ry1 = fcmp olt float %abs_ry, f0x7F800000
  %abs_gy = call float @llvm.fabs.f32(float %gy)
  %gy0 = fcmp ogt float %abs_gy, 0.0
  %gy1 = fcmp olt float %abs_gy, f0x7F800000
  %abs_by = call float @llvm.fabs.f32(float %by)
  %by0 = fcmp ogt float %abs_by, 0.0
  %by1 = fcmp olt float %abs_by, f0x7F800000
  %wy0 = fcmp ogt float %wy, 0.0
  %wy1 = fcmp olt float %wy, f0x7F800000
  %ok_x0 = and i1 %fx0, %fx1
  %ok_x1 = and i1 %fx2, %fx3
  %ok_x = and i1 %ok_x0, %ok_x1
  %ok_ry = and i1 %ry0, %ry1
  %ok_gy = and i1 %gy0, %gy1
  %ok_by = and i1 %by0, %by1
  %ok_wy = and i1 %wy0, %wy1
  %ok_y0 = and i1 %ok_ry, %ok_gy
  %ok_y1 = and i1 %ok_by, %ok_wy
  %ok_y = and i1 %ok_y0, %ok_y1
  %ok_xy = and i1 %ok_x, %ok_y
  br i1 %ok_xy, label %triangles, label %fail

triangles:
  %rx64 = fpext float %rx to double
  %ry64 = fpext float %ry to double
  %gx64 = fpext float %gx to double
  %gy64 = fpext float %gy to double
  %bx64 = fpext float %bx to double
  %by64 = fpext float %by to double
  %wx64 = fpext float %wx to double
  %wy64 = fpext float %wy to double
  %rgb = call i1 @xy_triangle(double %rx64, double %ry64, double %gx64, double %gy64, double %bx64, double %by64)
  %rgw = call i1 @xy_triangle(double %rx64, double %ry64, double %gx64, double %gy64, double %wx64, double %wy64)
  %gbw = call i1 @xy_triangle(double %gx64, double %gy64, double %bx64, double %by64, double %wx64, double %wy64)
  %brw = call i1 @xy_triangle(double %bx64, double %by64, double %rx64, double %ry64, double %wx64, double %wy64)
  %half0 = and i1 %rgb, %rgw
  %half1 = and i1 %gbw, %brw
  %independent = and i1 %half0, %half1
  br i1 %independent, label %compute_mats, label %fail

compute_mats:
  %R = call %struct.LmlVec3f @lml_color_xy_to_xyz(float %rx, float %ry)
  %G = call %struct.LmlVec3f @lml_color_xy_to_xyz(float %gx, float %gy)
  %B = call %struct.LmlVec3f @lml_color_xy_to_xyz(float %bx, float %by)
  %W = call %struct.LmlVec3f @lml_color_xy_to_xyz(float %wx, float %wy)
  %solved = call i32 @build_matrices(%struct.LmlVec3f %R, %struct.LmlVec3f %G, %struct.LmlVec3f %B, %struct.LmlVec3f %W, ptr %xyz_from_rgb, ptr %rgb_from_xyz, i1 false)
  %ok = icmp ne i32 %solved, 0
  br i1 %ok, label %commit_cs, label %fail
commit_cs:
  %coords = load [8 x float], ptr %input, align 4
  %f4 = getelementptr %struct.LmlColorSpace, ptr %out, i64 0, i32 4
  %f5 = getelementptr %struct.LmlColorSpace, ptr %out, i64 0, i32 5
  store [8 x float] %coords, ptr %out, align 4
  %m_xfr = load %struct.LmlMat3, ptr %xyz_from_rgb, align 4
  %m_rfx = load %struct.LmlMat3, ptr %rgb_from_xyz, align 4
  store %struct.LmlMat3 %m_xfr, ptr %f4, align 4
  store %struct.LmlMat3 %m_rfx, ptr %f5, align 4
  ret i32 1
fail:
  ret i32 0
}

; API: Transform linear RGB using the initialized color space. No sRGB decoding or clamping.
define dso_local %struct.LmlVec3f @lml_color_rgb_to_xyz(ptr captures(none) %cs, %struct.LmlVec3f %v) nounwind memory(argmem: read) {
entry:
  %m = getelementptr %struct.LmlColorSpace, ptr %cs, i64 0, i32 4
  %r = call %struct.LmlVec3f @lml_mat3_mul_vec3(ptr %m, %struct.LmlVec3f %v)
  ret %struct.LmlVec3f %r
}

; API: Transform XYZ into linear RGB. Values can be out of gamut; no transfer function is applied.
define dso_local %struct.LmlVec3f @lml_color_xyz_to_rgb(ptr captures(none) %cs, %struct.LmlVec3f %v) nounwind memory(argmem: read) {
entry:
  %m = getelementptr %struct.LmlColorSpace, ptr %cs, i64 0, i32 5
  %r = call %struct.LmlVec3f @lml_mat3_mul_vec3(ptr %m, %struct.LmlVec3f %v)
  ret %struct.LmlVec3f %r
}

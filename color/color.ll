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
  [8 x float] [ float 0x3FE47AE140000000, float 0x3FD51EB860000000, float 0x3FD3333340000000, float 0x3FE3333340000000, float 0x3FC3333340000000, float 0x3FAEB851E0000000, float 0x3FD403B7E0000000, float 0x3FD50EB760000000 ],
  [8 x float] [ float 0x3FE5C28F60000000, float 0x3FD47AE140000000, float 0x3FD0F5C280000000, float 0x3FE6147AE0000000, float 0x3FC3333340000000, float 0x3FAEB851E0000000, float 0x3FD403B7E0000000, float 0x3FD50EB760000000 ],
  [8 x float] [ float 0x3FE6A7EFA0000000, float 0x3FD2B020C0000000, float 0x3FC5C28F60000000, float 0x3FE9810620000000, float 0x3FC0C49BA0000000, float 0x3FA78D4FE0000000, float 0x3FD403B7E0000000, float 0x3FD50EB760000000 ],
  [8 x float] [ float 0x3FE782A9A0000000, float 0x3FD0FAACE0000000, float 0.0, float 1.0, float 0x3F1A36E2E0000000, float 0xBFB3B645A0000000, float 0x3FD49664A0000000, float 0x3FD59C6B80000000 ]
], align 4

@g_lms_from_xyz = private constant [9 x float] [
  float 0x3FECA4A8C0000000, float 0x3FD10CB2A0000000, float 0xBFC4A8C160000000,
  float 0xBFE801A360000000, float 0x3FFB6A7F00000000, float 0x3FA2CA57A0000000,
  float 0x3FA3EAB360000000, float 0xBFB1893740000000, float 0x3FF0793DE0000000
], align 4

@g_xyz_from_lms = private constant [9 x float] [
  float 0x3FEF957260000000, float 0xBFC2D2AA60000000, float 0x3FC479AAE0000000,
  float 0x3FDBAAE2A0000000, float 0x3FE09667C0000000, float 0x3FA93CB240000000,
  float 0xBF81777960000000, float 0x3FA4807D60000000, float 0x3FEEFDD880000000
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
  %ok_abs = fcmp olt float %ad, 0x3F50624DE0000000 ; 1e-3
  ret i1 %ok_abs
rel_cmp:
  %q = fdiv float %ad, %ab
  %ok = fcmp olt float %q, 0x3F50624DE0000000 ; 1e-3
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

; Accept a measured XYZ white directly; do not renormalize its luminance.
; API: Use primary XYZ vectors and white XYZ to write two inverse 3×3 matrices. Check for 1 before reading outputs.
define dso_local i32 @lml_color_matrices(%struct.LmlVec3f %R, %struct.LmlVec3f %G, %struct.LmlVec3f %B, %struct.LmlVec3f %W, ptr %xyz_from_rgb, ptr %rgb_from_xyz) nounwind {
entry:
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
  %fx0 = fcmp olt float %arx, 0x7FF0000000000000
  %fx1 = fcmp olt float %agx, 0x7FF0000000000000
  %fx2 = fcmp olt float %abx, 0x7FF0000000000000
  %fx3 = fcmp olt float %awx, 0x7FF0000000000000
  %abs_ry = call float @llvm.fabs.f32(float %ry)
  %ry0 = fcmp ogt float %abs_ry, 0.0
  %ry1 = fcmp olt float %abs_ry, 0x7FF0000000000000
  %abs_gy = call float @llvm.fabs.f32(float %gy)
  %gy0 = fcmp ogt float %abs_gy, 0.0
  %gy1 = fcmp olt float %abs_gy, 0x7FF0000000000000
  %abs_by = call float @llvm.fabs.f32(float %by)
  %by0 = fcmp ogt float %abs_by, 0.0
  %by1 = fcmp olt float %abs_by, 0x7FF0000000000000
  %wy0 = fcmp ogt float %wy, 0.0
  %wy1 = fcmp olt float %wy, 0x7FF0000000000000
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
  br i1 %ok_xy, label %compute_mats, label %fail

compute_mats:
  %R = call %struct.LmlVec3f @lml_color_xy_to_xyz(float %rx, float %ry)
  %G = call %struct.LmlVec3f @lml_color_xy_to_xyz(float %gx, float %gy)
  %B = call %struct.LmlVec3f @lml_color_xy_to_xyz(float %bx, float %by)
  %W = call %struct.LmlVec3f @lml_color_xy_to_xyz(float %wx, float %wy)
  %solved = call i32 @lml_color_matrices(%struct.LmlVec3f %R, %struct.LmlVec3f %G, %struct.LmlVec3f %B, %struct.LmlVec3f %W, ptr %xyz_from_rgb, ptr %rgb_from_xyz)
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

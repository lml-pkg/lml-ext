; lml-ext/color (color_f64.ll) -- Portable Zero-CRT FP64 RGB/XYZ matrix builder.

%struct.LmlVec3d = type { double, double, double }
%struct.LmlMat3d = type { [9 x double] }

declare void @lml_mat3_mul_compensated_f64(ptr, ptr, ptr)
declare i32 @lml_mat3_invert_compensated_f64(ptr, ptr)
declare %struct.LmlVec3d @lml_mat3_mul_vec3_f64(ptr, %struct.LmlVec3d)
declare hidden i1 @lml_color_check_weights(ptr captures(none), ptr captures(none), ptr captures(none), ptr captures(none), i1) nounwind memory(argmem: read)

; API: FP64: Compute inverse 3×3 double XYZ/RGB conversion matrices from primaries and white XYZ.
define dso_local i32 @lml_color_matrices_f64(%struct.LmlVec3d %R, %struct.LmlVec3d %G, %struct.LmlVec3d %B, %struct.LmlVec3d %W, ptr %xyz_from_rgb, ptr %rgb_from_xyz) nounwind {
entry:
  %white = alloca %struct.LmlVec3d, align 8
  %weights = alloca %struct.LmlVec3d, align 8
  %rgb_m = alloca %struct.LmlMat3d, align 8
  %rgb_inv = alloca %struct.LmlMat3d, align 8
  %diag_m = alloca %struct.LmlMat3d, align 8
  %Rx = extractvalue %struct.LmlVec3d %R, 0
  %Ry = extractvalue %struct.LmlVec3d %R, 1
  %Rz = extractvalue %struct.LmlVec3d %R, 2
  %Gx = extractvalue %struct.LmlVec3d %G, 0
  %Gy = extractvalue %struct.LmlVec3d %G, 1
  %Gz = extractvalue %struct.LmlVec3d %G, 2
  %Bx = extractvalue %struct.LmlVec3d %B, 0
  %By = extractvalue %struct.LmlVec3d %B, 1
  %Bz = extractvalue %struct.LmlVec3d %B, 2
  %rm0 = getelementptr double, ptr %rgb_m, i64 0
  %rm1 = getelementptr double, ptr %rgb_m, i64 1
  %rm2 = getelementptr double, ptr %rgb_m, i64 2
  %rm3 = getelementptr double, ptr %rgb_m, i64 3
  %rm4 = getelementptr double, ptr %rgb_m, i64 4
  %rm5 = getelementptr double, ptr %rgb_m, i64 5
  %rm6 = getelementptr double, ptr %rgb_m, i64 6
  %rm7 = getelementptr double, ptr %rgb_m, i64 7
  %rm8 = getelementptr double, ptr %rgb_m, i64 8
  store double %Rx, ptr %rm0, align 8
  store double %Gx, ptr %rm1, align 8
  store double %Bx, ptr %rm2, align 8
  store double %Ry, ptr %rm3, align 8
  store double %Gy, ptr %rm4, align 8
  store double %By, ptr %rm5, align 8
  store double %Rz, ptr %rm6, align 8
  store double %Gz, ptr %rm7, align 8
  store double %Bz, ptr %rm8, align 8
  %ok1 = call i32 @lml_mat3_invert_compensated_f64(ptr %rgb_m, ptr %rgb_inv)
  %b_ok1 = icmp ne i32 %ok1, 0
  br i1 %b_ok1, label %inv1_ok, label %fail
inv1_ok:
  %C = call %struct.LmlVec3d @lml_mat3_mul_vec3_f64(ptr %rgb_inv, %struct.LmlVec3d %W)
  store %struct.LmlVec3d %W, ptr %white, align 8
  store %struct.LmlVec3d %C, ptr %weights, align 8
  %valid = call i1 @lml_color_check_weights(ptr %rgb_m, ptr %rgb_inv, ptr %white, ptr %weights, i1 true)
  br i1 %valid, label %build, label %fail
build:
  %Cx = extractvalue %struct.LmlVec3d %C, 0
  %Cy = extractvalue %struct.LmlVec3d %C, 1
  %Cz = extractvalue %struct.LmlVec3d %C, 2
  store [9 x double] zeroinitializer, ptr %diag_m, align 8
  %dm0 = getelementptr double, ptr %diag_m, i64 0
  %dm4 = getelementptr double, ptr %diag_m, i64 4
  %dm8 = getelementptr double, ptr %diag_m, i64 8
  store double %Cx, ptr %dm0, align 8
  store double %Cy, ptr %dm4, align 8
  store double %Cz, ptr %dm8, align 8
  call void @lml_mat3_mul_compensated_f64(ptr %rgb_m, ptr %diag_m, ptr %xyz_from_rgb)
  %ok2 = call i32 @lml_mat3_invert_compensated_f64(ptr %xyz_from_rgb, ptr %rgb_from_xyz)
  %b_ok2 = icmp ne i32 %ok2, 0
  br i1 %b_ok2, label %ok, label %fail
ok:
  ret i32 1
fail:
  ret i32 0
}

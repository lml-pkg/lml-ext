; tests/test_f64.ll -- Direct contracts and precision tests for all lml-ext FP64 APIs.

%struct.LmlVec2d = type { double, double }
%struct.LmlVec3d = type { double, double, double }
%struct.LmlBounds3d = type { %struct.LmlVec3d, %struct.LmlVec3d }
%struct.LmlFramed = type { %struct.LmlVec3d, %struct.LmlVec3d, %struct.LmlVec3d }
%struct.LmlMat3d = type { [9 x double] }
%struct.LmlMat4d = type { [16 x double] }
%struct.LmlTransformd = type { %struct.LmlMat4d, %struct.LmlMat4d }
%struct.LmlPiecewiseConstant1Dd = type { ptr, ptr, double, double, double, i32 }
%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }
%struct.LmlMIPMap = type { i32, i32, i32, float, ptr }

; lml/test
declare void @lml_test_record(ptr, i32)
declare double @llvm.fabs.f64(double)
declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)

; lml-ext/linalg FP64
declare %struct.LmlVec3d @lml_vec3_make_f64(double, double, double)
declare %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d, %struct.LmlVec3d)
declare %struct.LmlVec3d @lml_vec3_sub_f64(%struct.LmlVec3d, %struct.LmlVec3d)
declare %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d, double)
declare %struct.LmlVec3d @lml_vec3_neg_f64(%struct.LmlVec3d)
declare double @lml_vec3_dot_f64(%struct.LmlVec3d, %struct.LmlVec3d)
declare double @lml_vec3_abs_dot_f64(%struct.LmlVec3d, %struct.LmlVec3d)
declare %struct.LmlVec3d @lml_vec3_cross_compensated_f64(%struct.LmlVec3d, %struct.LmlVec3d)
declare double @lml_vec3_len_sq_f64(%struct.LmlVec3d)
declare double @lml_vec3_len_f64(%struct.LmlVec3d)
declare %struct.LmlVec3d @lml_vec3_normalize_f64(%struct.LmlVec3d)
declare %struct.LmlVec3d @lml_vec3_face_forward_f64(%struct.LmlVec3d, %struct.LmlVec3d)
declare void @lml_orthonormal_basis_from_unit_vector_f64(%struct.LmlVec3d, ptr, ptr)
declare double @lml_angle_between_unit_vectors_rad_f64(%struct.LmlVec3d, %struct.LmlVec3d)
declare %struct.LmlFramed @lml_frame_from_unit_z_f64(%struct.LmlVec3d)
declare %struct.LmlVec3d @lml_frame_to_local_f64(%struct.LmlFramed, %struct.LmlVec3d)
declare %struct.LmlVec3d @lml_frame_from_local_f64(%struct.LmlFramed, %struct.LmlVec3d)
declare i32 @lml_octahedral_encode_f64(%struct.LmlVec3d)
declare %struct.LmlVec3d @lml_octahedral_decode_f64(i32)
declare %struct.LmlBounds3d @lml_bounds3_empty_f64()
declare %struct.LmlBounds3d @lml_bounds3_union_pt_f64(%struct.LmlBounds3d, %struct.LmlVec3d)
declare %struct.LmlBounds3d @lml_bounds3_union_box_f64(%struct.LmlBounds3d, %struct.LmlBounds3d)
declare double @lml_bounds3_surface_area_f64(%struct.LmlBounds3d)
declare i32 @lml_bounds3_longest_axis_f64(%struct.LmlBounds3d)
declare i32 @lml_bounds3_intersects_ray_f64(ptr, %struct.LmlVec3d, %struct.LmlVec3d, double, i32)

declare void @lml_mat3_identity_f64(ptr)
declare void @lml_mat3_mul_compensated_f64(ptr, ptr, ptr)
declare i32 @lml_mat3_invert_compensated_f64(ptr, ptr)
declare %struct.LmlVec3d @lml_mat3_mul_vec3_f64(ptr, %struct.LmlVec3d)
declare void @lml_mat4_identity_f64(ptr)
declare void @lml_mat4_transpose_f64(ptr, ptr)
declare void @lml_mat4_mul_compensated_f64(ptr, ptr, ptr)
declare i32 @lml_mat4_invert_compensated_f64(ptr, ptr)
declare %struct.LmlVec3d @lml_mat4_apply_point_f64(ptr, %struct.LmlVec3d)
declare %struct.LmlVec3d @lml_mat4_apply_vec_f64(ptr, %struct.LmlVec3d)
declare i32 @lml_mat4_swaps_handedness_f64(ptr)
declare void @lml_xform_identity_f64(ptr)
declare void @lml_xform_mul_compensated_f64(ptr, ptr, ptr)
declare void @lml_xform_translate_f64(%struct.LmlVec3d, ptr)
declare void @lml_xform_scale_f64(double, double, double, ptr)
declare void @lml_xform_rotate_deg_f64(double, %struct.LmlVec3d, ptr)
declare void @lml_xform_perspective_fov_deg_f64(double, double, double, ptr)
declare void @lml_xform_look_at_compensated_f64(%struct.LmlVec3d, %struct.LmlVec3d, %struct.LmlVec3d, ptr)
declare %struct.LmlVec3d @lml_xform_apply_normal_f64(ptr, %struct.LmlVec3d)
declare %struct.LmlBounds3d @lml_xform_apply_bounds_f64(ptr, %struct.LmlBounds3d)

declare double @lml_perlin_noise3_f64(double, double, double)
declare %struct.LmlVec3d @lml_eval_cubic_bezier_f64(ptr, double, ptr)

; lml-ext/sampling FP64
declare double @lml_sampling_asin_f64(double) nounwind memory(none)
declare double @lml_sampling_log_f64(double) nounwind memory(none)
declare { double, double } @lml_sampling_sincos_f64(double)
declare double @lml_balance_heuristic_f64(i32, double, i32, double)
declare %struct.LmlVec2d @lml_sample_uniform_disk_polar_f64(%struct.LmlVec2d)
declare %struct.LmlVec2d @lml_sample_uniform_disk_concentric_f64(%struct.LmlVec2d)
declare %struct.LmlVec3d @lml_sample_cosine_hemisphere_f64(%struct.LmlVec2d)
declare double @lml_cosine_hemisphere_pdf_f64(double)
declare %struct.LmlVec3d @lml_sample_uniform_hemisphere_f64(%struct.LmlVec2d)
declare %struct.LmlVec3d @lml_sample_uniform_sphere_f64(%struct.LmlVec2d)
declare %struct.LmlVec3d @lml_sample_uniform_cone_f64(%struct.LmlVec2d, double)
declare double @lml_uniform_cone_pdf_f64(double)
declare %struct.LmlVec3d @lml_sample_uniform_triangle_barycentric_f64(%struct.LmlVec2d)
declare double @lml_sample_exponential_with_inv_rate_f64(double, double)
declare double @lml_sample_exponential_f64(double, double)
declare double @lml_linear_pdf_f64(double, double, double)
declare double @lml_sample_linear_f64(double, double, double)
declare double @lml_invert_linear_sample_f64(double, double, double)
declare double @lml_bilinear_pdf_f64(%struct.LmlVec2d, ptr)
declare %struct.LmlVec2d @lml_sample_bilinear_f64(%struct.LmlVec2d, ptr)
declare %struct.LmlVec2d @lml_invert_bilinear_sample_f64(%struct.LmlVec2d, ptr)
declare i32 @lml_pc1d_init_sequential_f64(ptr, ptr, i32, double, double)
declare void @lml_pc1d_free_f64(ptr)
declare double @lml_pc1d_sample_f64(ptr, double, ptr, ptr)

declare float @lml_sobol_sample(ptr, i64, i32, i32, i32)
declare double @lml_sobol_sample_f64(ptr, i64, i32, i32, i32)
declare <8 x double> @lml_sobol_sample_prepared_block8_f64(ptr, i64, i32, <8 x i32>, i32)
declare double @lml_radical_inverse_indexed_f64(i32, i64)
declare double @lml_owen_scrambled_radical_inverse_indexed_f64(i32, i64, i32)
declare double @lml_halton_scrambled_radical_inverse_f64(i32, i64, i32)
declare double @lml_halton_scrambled_radical_inverse_preinitialized_f64(i32, i64, i32)
declare %struct.LmlVec2d @lml_get_pmj02bn_sample_f64(ptr, i32, i32)
declare double @lml_bluenoise_unorm_f64(ptr, i32, i32, i32)

; lml-ext/color FP64
declare i32 @lml_color_matrices_f64(%struct.LmlVec3d, %struct.LmlVec3d, %struct.LmlVec3d, %struct.LmlVec3d, ptr, ptr)

; lml-ext/imgproc FP64
declare i32 @lml_img_init(ptr, i32, i32, i32, i32, i32)
declare void @lml_img_set_channel(ptr, i32, i32, i32, float)
declare void @lml_img_free(ptr)
declare i32 @lml_mipmap_init(ptr, ptr, i32, i32, float)
declare void @lml_mipmap_free(ptr)
declare { float, float, float } @lml_mipmap_lookup_rgb_f32(ptr, float, float, float, float, float, float)
declare { float, float, float } @lml_mipmap_lookup_ewa_f32(ptr, float, float, float, float, float, float)
declare float @lml_mipmap_lookup_scalar(ptr, float, float, float, float, float, float)
declare float @lml_mipmap_lookup_scalar_f32(ptr, float, float, float, float, float, float)
declare float @lml_img_bilerp_channel_f32(ptr, float, float, i32, i32)
declare double @lml_img_bilerp_channel_f64(ptr, double, double, i32, i32)
declare { double, double, double } @lml_img_bilerp_rgb_f64(ptr, double, double, i32)
declare { double, double, double } @lml_mipmap_lookup_rgb_f64(ptr, double, double, double, double, double, double)
declare { double, double, double } @lml_mipmap_lookup_ewa_f64(ptr, double, double, double, double, double, double)
declare double @lml_mipmap_lookup_scalar_f64(ptr, double, double, double, double, double, double)
declare double @lml_aces_filmic_fit_f64(double)

; lml-ext/mesh FP64
declare void @lml_mesh_loop_subdivide_f64(ptr, i32, ptr, i32, i32, ptr, ptr, ptr, ptr)
declare ptr @lml_mesh_smooth_normals_alloc_f64(ptr, i32, ptr, i32)

; lml-ext/nanovdb FP64
declare %struct.LmlVec3d @lml_nanovdb_world_to_index_point_f64(ptr, %struct.LmlVec3d)
declare %struct.LmlVec3d @lml_nanovdb_world_to_index_vector_f64(ptr, %struct.LmlVec3d)
declare double @lml_nanovdb_sample_trilinear_world_f64(ptr, %struct.LmlVec3d)
declare double @lml_nanovdb_sample_trilinear_index_f64(ptr, %struct.LmlVec3d)
declare double @lml_nanovdb_sample_trilinear_index_with_accessor_f64(ptr, %struct.LmlVec3d)

@lbl_f64_linalg = private unnamed_addr constant [25 x i8] c"f64/linalg_noise_splines\00", align 1
@lbl_f64_samp   = private unnamed_addr constant [23 x i8] c"f64/sampling_sequences\00", align 1
@lbl_f64_misc   = private unnamed_addr constant [24 x i8] c"f64/color_img_nanovdb64\00", align 1
@lbl_f64_mip_uv = private unnamed_addr constant [19 x i8] c"f64/mipmap_high_uv\00", align 1
@lbl_f64_mip_np = private unnamed_addr constant [28 x i8] c"f64/mipmap_native_precision\00", align 1
@lbl_f64_loop   = private unnamed_addr constant [28 x i8] c"f64/loop_subdiv_high_offset\00", align 1

; Closed cube centered at (1e7, 0, 0) with half-extent 0.05 (FP32 collapses X extent to 0!)
@cube_hi_verts = private unnamed_addr constant [8 x %struct.LmlVec3d] [
  %struct.LmlVec3d { double 9999999.95, double -0.05, double -0.05 },
  %struct.LmlVec3d { double 10000000.05, double -0.05, double -0.05 },
  %struct.LmlVec3d { double 10000000.05, double  0.05, double -0.05 },
  %struct.LmlVec3d { double 9999999.95, double  0.05, double -0.05 },
  %struct.LmlVec3d { double 9999999.95, double -0.05, double  0.05 },
  %struct.LmlVec3d { double 10000000.05, double -0.05, double  0.05 },
  %struct.LmlVec3d { double 10000000.05, double  0.05, double  0.05 },
  %struct.LmlVec3d { double 9999999.95, double  0.05, double  0.05 }
], align 8

@cube_hi_idx = private unnamed_addr constant [36 x i32] [
  i32 0, i32 2, i32 1,  i32 0, i32 3, i32 2,
  i32 4, i32 5, i32 6,  i32 4, i32 6, i32 7,
  i32 0, i32 1, i32 5,  i32 0, i32 5, i32 4,
  i32 2, i32 3, i32 7,  i32 2, i32 7, i32 6,
  i32 0, i32 4, i32 7,  i32 0, i32 7, i32 3,
  i32 1, i32 2, i32 6,  i32 1, i32 6, i32 5
], align 4

@w4_d = private constant [4 x double] [double 1.0, double 2.0, double 3.0, double 4.0], align 8
@pc_vals = private constant [4 x double] [double 1.0, double 2.0, double 1.0, double 0.0], align 8
@mat3_test = private constant [9 x double] [
  double 1.0, double 2.0, double 0.0,
  double 0.0, double 1.0, double 3.0,
  double 2.0, double 0.0, double 1.0
], align 8
@cp4_test = private constant [4 x %struct.LmlVec3d] [
  %struct.LmlVec3d { double 0.0, double 0.0, double 0.0 },
  %struct.LmlVec3d { double 1.0, double 2.0, double 0.0 },
  %struct.LmlVec3d { double 2.0, double 2.0, double 0.0 },
  %struct.LmlVec3d { double 3.0, double 0.0, double 0.0 }
], align 8

define internal i1 @check_f64_linalg() nounwind {
entry:
  %v2 = alloca %struct.LmlVec3d, align 8
  %v3 = alloca %struct.LmlVec3d, align 8
  %bptr = alloca %struct.LmlBounds3d, align 8
  %m3i = alloca %struct.LmlMat3d, align 8
  %m3inv = alloca %struct.LmlMat3d, align 8
  %m3prod = alloca %struct.LmlMat3d, align 8
  %m4 = alloca %struct.LmlMat4d, align 8
  %m4t = alloca %struct.LmlMat4d, align 8
  %m4inv = alloca %struct.LmlMat4d, align 8
  %m4prod = alloca %struct.LmlMat4d, align 8
  %xf0 = alloca %struct.LmlTransformd, align 8
  %xf1 = alloca %struct.LmlTransformd, align 8
  %xf2 = alloca %struct.LmlTransformd, align 8
  %deriv = alloca %struct.LmlVec3d, align 8

  %a = call %struct.LmlVec3d @lml_vec3_make_f64(double 1.0, double 2.0, double 3.0)
  %b = call %struct.LmlVec3d @lml_vec3_make_f64(double 4.0, double 5.0, double 6.0)
  %add = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %a, %struct.LmlVec3d %b)
  %sub = call %struct.LmlVec3d @lml_vec3_sub_f64(%struct.LmlVec3d %add, %struct.LmlVec3d %b)
  %scl = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %sub, double 2.0)
  %neg = call %struct.LmlVec3d @lml_vec3_neg_f64(%struct.LmlVec3d %a)
  %d = call double @lml_vec3_dot_f64(%struct.LmlVec3d %a, %struct.LmlVec3d %neg)
  %ad = call double @lml_vec3_abs_dot_f64(%struct.LmlVec3d %a, %struct.LmlVec3d %neg)
  %lsq = call double @lml_vec3_len_sq_f64(%struct.LmlVec3d %a)
  %len = call double @lml_vec3_len_f64(%struct.LmlVec3d %a)
  %sclx = extractvalue %struct.LmlVec3d %scl, 0
  %ok_v0 = fcmp oeq double %sclx, 2.0
  %ok_d = fcmp oeq double %d, -14.0
  %ok_ad = fcmp oeq double %ad, 14.0
  %ok_lsq = fcmp oeq double %lsq, 14.0
  %ok_len = fcmp ogt double %len, 3.7

  ; Beyond 2^24: compensated cross product remains exact in FP64
  %ca = call %struct.LmlVec3d @lml_vec3_make_f64(double 100000001.0, double 100000000.0, double 0.0)
  %cb = call %struct.LmlVec3d @lml_vec3_make_f64(double 100000002.0, double 100000001.0, double 0.0)
  %cr = call %struct.LmlVec3d @lml_vec3_cross_compensated_f64(%struct.LmlVec3d %ca, %struct.LmlVec3d %cb)
  %crz = extractvalue %struct.LmlVec3d %cr, 2
  %ok_cr = fcmp oeq double %crz, 1.0

  %uz = call %struct.LmlVec3d @lml_vec3_normalize_f64(%struct.LmlVec3d { double 0.0, double 0.0, double 5.0 })
  %ff = call %struct.LmlVec3d @lml_vec3_face_forward_f64(%struct.LmlVec3d { double 0.0, double 0.0, double -1.0 }, %struct.LmlVec3d %uz)
  %ffz = extractvalue %struct.LmlVec3d %ff, 2
  %ok_ff = fcmp oeq double %ffz, 1.0

  call void @lml_orthonormal_basis_from_unit_vector_f64(%struct.LmlVec3d %uz, ptr %v2, ptr %v3)
  %ang = call double @lml_angle_between_unit_vectors_rad_f64(%struct.LmlVec3d { double 1.0, double 0.0, double 0.0 }, %struct.LmlVec3d { double 0.0, double 1.0, double 0.0 })
  %ang_err = fsub double %ang, f0x3FF921FB54442D18
  %ang_abs = call double @llvm.fabs.f64(double %ang_err)
  %ok_ang = fcmp olt double %ang_abs, 1.0e-14

  %fr = call %struct.LmlFramed @lml_frame_from_unit_z_f64(%struct.LmlVec3d %uz)
  %lv = call %struct.LmlVec3d @lml_frame_to_local_f64(%struct.LmlFramed %fr, %struct.LmlVec3d { double 1.0, double 2.0, double 3.0 })
  %wv = call %struct.LmlVec3d @lml_frame_from_local_f64(%struct.LmlFramed %fr, %struct.LmlVec3d %lv)
  %wvz = extractvalue %struct.LmlVec3d %wv, 2
  %ok_fr = fcmp oeq double %wvz, 3.0

  %oct = call i32 @lml_octahedral_encode_f64(%struct.LmlVec3d %uz)
  %od = call %struct.LmlVec3d @lml_octahedral_decode_f64(i32 %oct)
  %odz = extractvalue %struct.LmlVec3d %od, 2
  %ok_oct = fcmp ogt double %odz, 0.9999

  %be = call %struct.LmlBounds3d @lml_bounds3_empty_f64()
  %b0 = call %struct.LmlBounds3d @lml_bounds3_union_pt_f64(%struct.LmlBounds3d %be, %struct.LmlVec3d { double 0.0, double 0.0, double 0.0 })
  %b1 = call %struct.LmlBounds3d @lml_bounds3_union_pt_f64(%struct.LmlBounds3d %be, %struct.LmlVec3d { double 2.0, double 3.0, double 4.0 })
  %bu = call %struct.LmlBounds3d @lml_bounds3_union_box_f64(%struct.LmlBounds3d %b0, %struct.LmlBounds3d %b1)
  %area = call double @lml_bounds3_surface_area_f64(%struct.LmlBounds3d %bu)
  %axis = call i32 @lml_bounds3_longest_axis_f64(%struct.LmlBounds3d %bu)
  store %struct.LmlBounds3d %bu, ptr %bptr, align 8
  %hit = call i32 @lml_bounds3_intersects_ray_f64(ptr %bptr, %struct.LmlVec3d { double -1.0, double 1.0, double 1.0 }, %struct.LmlVec3d { double 1.0, double f0x7FF0000000000000, double f0x7FF0000000000000 }, double 10.0, i32 0)
  %ok_area = fcmp oeq double %area, 52.0
  %ok_axis = icmp eq i32 %axis, 2
  %ok_hit = icmp eq i32 %hit, 1

  call void @lml_mat3_identity_f64(ptr %m3i)
  %inv3_ok = call i32 @lml_mat3_invert_compensated_f64(ptr @mat3_test, ptr %m3inv)
  call void @lml_mat3_mul_compensated_f64(ptr @mat3_test, ptr %m3inv, ptr %m3prod)
  %m3v = call %struct.LmlVec3d @lml_mat3_mul_vec3_f64(ptr %m3prod, %struct.LmlVec3d { double 1.0, double 2.0, double 3.0 })
  %m3vx = extractvalue %struct.LmlVec3d %m3v, 0
  %m3err = fsub double %m3vx, 1.0
  %m3abs = call double @llvm.fabs.f64(double %m3err)
  %ok_m3 = icmp eq i32 %inv3_ok, 1
  %ok_m3e = fcmp olt double %m3abs, 1.0e-13

  call void @lml_mat4_identity_f64(ptr %m4)
  call void @lml_mat4_transpose_f64(ptr %m4, ptr %m4t)
  %inv4_ok = call i32 @lml_mat4_invert_compensated_f64(ptr %m4t, ptr %m4inv)
  call void @lml_mat4_mul_compensated_f64(ptr %m4, ptr %m4inv, ptr %m4prod)
  %pt = call %struct.LmlVec3d @lml_mat4_apply_point_f64(ptr %m4prod, %struct.LmlVec3d { double 1.0, double 2.0, double 3.0 })
  %dv = call %struct.LmlVec3d @lml_mat4_apply_vec_f64(ptr %m4prod, %struct.LmlVec3d { double 1.0, double 0.0, double 0.0 })
  %sw = call i32 @lml_mat4_swaps_handedness_f64(ptr %m4)
  %ptz = extractvalue %struct.LmlVec3d %pt, 2
  %dvx = extractvalue %struct.LmlVec3d %dv, 0
  %ok_m4 = icmp eq i32 %inv4_ok, 1
  %ok_pt = fcmp oeq double %ptz, 3.0
  %ok_dv = fcmp oeq double %dvx, 1.0
  %ok_sw = icmp eq i32 %sw, 0

  call void @lml_xform_identity_f64(ptr %xf0)
  call void @lml_xform_translate_f64(%struct.LmlVec3d { double 1.0, double 2.0, double 3.0 }, ptr %xf0)
  call void @lml_xform_scale_f64(double 2.0, double 2.0, double 2.0, ptr %xf1)
  call void @lml_xform_mul_compensated_f64(ptr %xf0, ptr %xf1, ptr %xf2)
  call void @lml_xform_rotate_deg_f64(double 90.0, %struct.LmlVec3d { double 0.0, double 0.0, double 1.0 }, ptr %xf0)
  call void @lml_xform_perspective_fov_deg_f64(double 90.0, double 1.0, double 2.0, ptr %xf1)
  call void @lml_xform_look_at_compensated_f64(%struct.LmlVec3d { double 0.0, double 0.0, double 0.0 }, %struct.LmlVec3d { double 0.0, double 0.0, double 1.0 }, %struct.LmlVec3d { double 0.0, double 1.0, double 0.0 }, ptr %xf2)
  %nrm = call %struct.LmlVec3d @lml_xform_apply_normal_f64(ptr %xf2, %struct.LmlVec3d { double 0.0, double 1.0, double 0.0 })
  %xb = call %struct.LmlBounds3d @lml_xform_apply_bounds_f64(ptr %xf0, %struct.LmlBounds3d %bu)
  %empty_b = call %struct.LmlBounds3d @lml_bounds3_empty_f64()
  %xb_eid = call %struct.LmlBounds3d @lml_xform_apply_bounds_f64(ptr %xf0, %struct.LmlBounds3d %empty_b)
  %xb_ep = call %struct.LmlBounds3d @lml_xform_apply_bounds_f64(ptr %xf1, %struct.LmlBounds3d %empty_b)
  %eid_x0 = extractvalue %struct.LmlBounds3d %xb_eid, 0, 0
  %eid_x1 = extractvalue %struct.LmlBounds3d %xb_eid, 1, 0
  %ep_x0 = extractvalue %struct.LmlBounds3d %xb_ep, 0, 0
  %ep_x1 = extractvalue %struct.LmlBounds3d %xb_ep, 1, 0
  %ok_eid = fcmp ogt double %eid_x0, %eid_x1
  %ok_ep = fcmp ogt double %ep_x0, %ep_x1
  %nrmy = extractvalue %struct.LmlVec3d %nrm, 1
  %ok_nrm = fcmp ogt double %nrmy, 0.9999
  %xb_a = call double @lml_bounds3_surface_area_f64(%struct.LmlBounds3d %xb)
  %ok_xb0 = fcmp ogt double %xb_a, 51.0
  %ok_xb1 = and i1 %ok_eid, %ok_ep
  %ok_xb = and i1 %ok_xb0, %ok_xb1

  %pn = call double @lml_perlin_noise3_f64(double 1.0, double 2.0, double 3.0)
  %ok_pn = fcmp oeq double %pn, 0.0
  %bz = call %struct.LmlVec3d @lml_eval_cubic_bezier_f64(ptr @cp4_test, double 0.5, ptr %deriv)
  %bzx = extractvalue %struct.LmlVec3d %bz, 0
  %ok_bz = fcmp oeq double %bzx, 1.5

  %p0 = and i1 %ok_v0, %ok_d
  %p1 = and i1 %p0, %ok_ad
  %p2 = and i1 %p1, %ok_lsq
  %p3 = and i1 %p2, %ok_len
  %p4 = and i1 %p3, %ok_cr
  %p5 = and i1 %p4, %ok_ff
  %p6 = and i1 %p5, %ok_ang
  %p7 = and i1 %p6, %ok_fr
  %p8 = and i1 %p7, %ok_oct
  %p9 = and i1 %p8, %ok_area
  %p10 = and i1 %p9, %ok_axis
  %p11 = and i1 %p10, %ok_hit
  %p12 = and i1 %p11, %ok_m3
  %p13 = and i1 %p12, %ok_m3e
  %p14 = and i1 %p13, %ok_m4
  %p15 = and i1 %p14, %ok_pt
  %p16 = and i1 %p15, %ok_dv
  %p17 = and i1 %p16, %ok_sw
  %p18 = and i1 %p17, %ok_nrm
  %p19 = and i1 %p18, %ok_xb
  %p20 = and i1 %p19, %ok_pn
  %p21 = and i1 %p20, %ok_bz
  ret i1 %p21
}

define internal i1 @check_f64_samp() nounwind {
entry:
  %pc = alloca %struct.LmlPiecewiseConstant1Dd, align 8
  %pdf = alloca double, align 8
  %off = alloca i32, align 4
  %dirs = alloca [104 x i32], align 4
  %rev8 = alloca [128 x [52 x <8 x i32>]], align 32
  %pmj = alloca [10 x i32], align 4
  %bn = alloca [16 x i16], align 2

  %sc = call { double, double } @lml_sampling_sincos_f64(double 0.0)
  %s0 = extractvalue { double, double } %sc, 0
  %c0 = extractvalue { double, double } %sc, 1
  %ok_sc = fcmp oeq double %s0, 0.0
  %ok_zero = fcmp oeq double %c0, 1.0
  ; Binary64 azimuths: spherical triangle, partial area and disk rim.
  %pair0 = call { double, double } @lml_sampling_sincos_f64(double f0x3FE278E7DEF998EF)
  %azs0 = extractvalue { double, double } %pair0, 0
  %eqs0 = fcmp oeq double %azs0, f0x3FE1769CF4684665
  %azc0 = extractvalue { double, double } %pair0, 1
  %eqc0 = fcmp oeq double %azc0, f0x3FEAD094ECF0F316
  %eqp0 = and i1 %eqs0, %eqc0
  %azok0 = and i1 %eqp0, %ok_zero
  %pair1 = call { double, double } @lml_sampling_sincos_f64(double f0x400A4318DC46270D)
  %azs1 = extractvalue { double, double } %pair1, 0
  %eqs1 = fcmp oeq double %azs1, f0xBFC2027F1224AD4C
  %azc1 = extractvalue { double, double } %pair1, 1
  %eqc1 = fcmp oeq double %azc1, f0xBFEFAE81C248A3A4
  %eqp1 = and i1 %eqs1, %eqc1
  %azok1 = and i1 %eqp1, %azok0
  %pair2 = call { double, double } @lml_sampling_sincos_f64(double f0x3FE921FB54442D18)
  %azs2 = extractvalue { double, double } %pair2, 0
  %eqs2 = fcmp oeq double %azs2, f0x3FE6A09E667F3BCC
  %azc2 = extractvalue { double, double } %pair2, 1
  %eqc2 = fcmp oeq double %azc2, f0x3FE6A09E667F3BCD
  %eqp2 = and i1 %eqs2, %eqc2
  %azok2 = and i1 %eqp2, %azok1
  %pair3 = call { double, double } @lml_sampling_sincos_f64(double f0x4022D97C7F3321D2)
  %azs3 = extractvalue { double, double } %pair3, 0
  %eqs3 = fcmp oeq double %azs3, f0x3CBA79394C9E8A0A
  %azc3 = extractvalue { double, double } %pair3, 1
  %eqc3 = fcmp oeq double %azc3, f0xBFF0000000000000
  %eqp3 = and i1 %eqs3, %eqc3
  %azok3 = and i1 %eqp3, %azok2
  %pair4 = call { double, double } @lml_sampling_sincos_f64(double f0xC006000000000000)
  %azs4 = extractvalue { double, double } %pair4, 0
  %eqs4 = fcmp oeq double %azs4, f0xBFD86D2239C183FB
  %azc4 = extractvalue { double, double } %pair4, 1
  %eqc4 = fcmp oeq double %azc4, f0xBFED93E294FAED14
  %eqp4 = and i1 %eqs4, %eqc4
  %ok_cc = and i1 %eqp4, %azok3
  %bh = call double @lml_balance_heuristic_f64(i32 1, double 2.0, i32 1, double 2.0)
  %ok_bh = fcmp oeq double %bh, 0.5
  %dp = call %struct.LmlVec2d @lml_sample_uniform_disk_polar_f64(%struct.LmlVec2d { double 0.25, double 0.0 })
  %dpx = extractvalue %struct.LmlVec2d %dp, 0
  %ok_dp = fcmp oeq double %dpx, 0.5
  %dc = call %struct.LmlVec2d @lml_sample_uniform_disk_concentric_f64(%struct.LmlVec2d { double 0.5, double 0.5 })
  %dcx = extractvalue %struct.LmlVec2d %dc, 0
  %ok_dc = fcmp oeq double %dcx, 0.0
  %ch = call %struct.LmlVec3d @lml_sample_cosine_hemisphere_f64(%struct.LmlVec2d { double 0.5, double 0.5 })
  %chz = extractvalue %struct.LmlVec3d %ch, 2
  ; Mirrored disk edges: a one-bit azimuth error creates a positive PDF.
  %rim0d = call %struct.LmlVec3d @lml_sample_cosine_hemisphere_f64(%struct.LmlVec2d { double f0x3FEB100000000000, double 0.0 })
  %rim0z = extractvalue %struct.LmlVec3d %rim0d, 2
  %rim0ok = fcmp oeq double %rim0z, 0.0
  %rim1d = call %struct.LmlVec3d @lml_sample_cosine_hemisphere_f64(%struct.LmlVec2d { double f0x3FC3C00000000000, double 1.0 })
  %rim1z = extractvalue %struct.LmlVec3d %rim1d, 2
  %rim1ok = fcmp oeq double %rim1z, 0.0
  %rim_edges = and i1 %rim0ok, %rim1ok
  %rim_phase = call { double, double } @lml_sampling_sincos_f64(double f0x40076A9E9C21D70B)
  %rim_cos = extractvalue { double, double } %rim_phase, 1
  %rim_angle = fcmp oeq double %rim_cos, f0xBFEF443506D9D504
  %rim_both = and i1 %rim_edges, %rim_angle
  %center_ok = fcmp oeq double %chz, 1.0
  %ok_ch = and i1 %center_ok, %rim_both
  %cpdf = call double @lml_cosine_hemisphere_pdf_f64(double 1.0)
  %ok_cpdf = fcmp ogt double %cpdf, 0.318
  %uh = call %struct.LmlVec3d @lml_sample_uniform_hemisphere_f64(%struct.LmlVec2d { double 1.0, double 0.0 })
  %uhz = extractvalue %struct.LmlVec3d %uh, 2
  %ok_uh = fcmp oeq double %uhz, 1.0
  %us = call %struct.LmlVec3d @lml_sample_uniform_sphere_f64(%struct.LmlVec2d { double 0.0, double 0.0 })
  %usz = extractvalue %struct.LmlVec3d %us, 2
  %ok_us = fcmp oeq double %usz, 1.0
  %uc = call %struct.LmlVec3d @lml_sample_uniform_cone_f64(%struct.LmlVec2d { double 0.0, double 0.0 }, double 0.5)
  %ucz = extractvalue %struct.LmlVec3d %uc, 2
  %ok_uc = fcmp oeq double %ucz, 1.0
  %updf = call double @lml_uniform_cone_pdf_f64(double 0.0)
  %ok_updf = fcmp ogt double %updf, 0.159
  %tb = call %struct.LmlVec3d @lml_sample_uniform_triangle_barycentric_f64(%struct.LmlVec2d { double 0.2, double 0.6 })
  %tb2 = extractvalue %struct.LmlVec3d %tb, 2
  %ok_tb = fcmp ogt double %tb2, 0.39
  %ex1 = call double @lml_sample_exponential_with_inv_rate_f64(double 0.0, double 2.0)
  %ex2 = call double @lml_sample_exponential_f64(double 0.0, double 2.0)
  %ok_ex = fcmp oeq double %ex1, 0.0
  %distance = call double @lml_sample_exponential_f64(double f0x3FEAF3234AD72BCD, double 1.0)
  %distance_ok = fcmp oeq double %distance, f0x3FFD8A7171B3629D
  %zero_ex2 = fcmp oeq double %ex2, 0.0
  %exp_ok = and i1 %zero_ex2, %distance_ok
  %log0 = call double @lml_sampling_log_f64(double 0.0)
  %is_inf = fcmp oeq double %log0, f0xFFF0000000000000
  %log1 = call double @lml_sampling_log_f64(double 1.0)
  %is_zero = fcmp oeq double %log1, 0.0
  %log_ok = and i1 %is_inf, %is_zero
  %chord = call double @lml_sampling_asin_f64(double f0x3FCF8DFEC576E73C)
  %chord_ok = fcmp oeq double %chord, f0x3FCFE22323E08C9F
  %end = call double @lml_sampling_asin_f64(double -1.0)
  %end_ok = fcmp oeq double %end, f0xBFF921FB54442D18
  %asin_ok = and i1 %end_ok, %chord_ok
  %kernels_ok = and i1 %log_ok, %asin_ok
  %ok_ex2 = and i1 %exp_ok, %kernels_ok
  %lp = call double @lml_linear_pdf_f64(double 0.5, double 1.0, double 1.0)
  %ls = call double @lml_sample_linear_f64(double 0.5, double 1.0, double 1.0)
  %li = call double @lml_invert_linear_sample_f64(double 0.5, double 1.0, double 1.0)
  %ok_lp = fcmp oeq double %lp, 1.0
  %ok_ls = fcmp oeq double %ls, 0.5
  %ok_li = fcmp oeq double %li, 0.5
  %bp = call double @lml_bilinear_pdf_f64(%struct.LmlVec2d { double 0.5, double 0.5 }, ptr @w4_d)
  %bs = call %struct.LmlVec2d @lml_sample_bilinear_f64(%struct.LmlVec2d { double 0.5, double 0.5 }, ptr @w4_d)
  %bi = call %struct.LmlVec2d @lml_invert_bilinear_sample_f64(%struct.LmlVec2d %bs, ptr @w4_d)
  %bix = extractvalue %struct.LmlVec2d %bi, 0
  %bi_err = fsub double %bix, 0.5
  %bi_abs = call double @llvm.fabs.f64(double %bi_err)
  %ok_bp = fcmp oeq double %bp, 1.0
  %ok_bi = fcmp olt double %bi_abs, 1.0e-14

  %pco = call i32 @lml_pc1d_init_sequential_f64(ptr %pc, ptr @pc_vals, i32 4, double 0.0, double 4.0)
  %pcs = call double @lml_pc1d_sample_f64(ptr %pc, double 0.5, ptr %pdf, ptr %off)
  call void @lml_pc1d_free_f64(ptr %pc)
  %ok_pc = icmp eq i32 %pco, 1
  %ok_pcs = fcmp ogt double %pcs, 0.0

  store [104 x i32] zeroinitializer, ptr %dirs, align 4
  %sb = call double @lml_sobol_sample_f64(ptr %dirs, i64 1, i32 0, i32 0, i32 0)
  %ok_sb = fcmp oeq double %sb, 0.5
  %sb8 = call <8 x double> @lml_sobol_sample_prepared_block8_f64(ptr %rev8, i64 0, i32 0, <8 x i32> zeroinitializer, i32 0)
  %sb8_0 = extractelement <8 x double> %sb8, i64 0
  %ok_sb8 = fcmp oeq double %sb8_0, 0.0
  br label %sb_dist_loop
sb_dist_loop:
  %sdi = phi i64 [ 0, %entry ], [ %sdi1, %sb_dist_loop ]
  %sd_lo = phi i1 [ false, %entry ], [ %sd_lo1, %sb_dist_loop ]
  %sd_hi = phi i1 [ false, %entry ], [ %sd_hi1, %sb_dist_loop ]
  %sd_eq = phi i1 [ true, %entry ], [ %sd_eq1, %sb_dist_loop ]
  %s64 = call double @lml_sobol_sample_f64(ptr %dirs, i64 %sdi, i32 0, i32 12345, i32 2)
  %s32 = call float @lml_sobol_sample(ptr %dirs, i64 %sdi, i32 0, i32 12345, i32 2)
  %s64_f = fptrunc double %s64 to float
  %is_eq = fcmp oeq float %s64_f, %s32
  %is_lo = fcmp olt double %s64, 0.5
  %is_hi = fcmp oge double %s64, 0.5
  %sd_lo1 = or i1 %sd_lo, %is_lo
  %sd_hi1 = or i1 %sd_hi, %is_hi
  %sd_eq1 = and i1 %sd_eq, %is_eq
  %sdi1 = add nuw nsw i64 %sdi, 1
  %sd_more = icmp ult i64 %sdi1, 16
  br i1 %sd_more, label %sb_dist_loop, label %sb_dist_done
sb_dist_done:
  %ok_sb_lh = and i1 %sd_lo1, %sd_hi1
  %ok_sb_dist = and i1 %ok_sb_lh, %sd_eq1
  %ri = call double @lml_radical_inverse_indexed_f64(i32 0, i64 1)
  %ri_b53 = call double @lml_radical_inverse_indexed_f64(i32 0, i64 9007199254740992)
  %ri_max2 = call double @lml_radical_inverse_indexed_f64(i32 0, i64 -1)
  %ri_max3 = call double @lml_radical_inverse_indexed_f64(i32 1, i64 -1)
  %ori = call double @lml_owen_scrambled_radical_inverse_indexed_f64(i32 1, i64 5, i32 42)
  %ori_hi = call double @lml_owen_scrambled_radical_inverse_indexed_f64(i32 0, i64 -1, i32 42)
  %h0 = call double @lml_halton_scrambled_radical_inverse_f64(i32 0, i64 3, i32 7)
  %h1 = call double @lml_halton_scrambled_radical_inverse_preinitialized_f64(i32 0, i64 3, i32 7)
  %h_hi = call double @lml_halton_scrambled_radical_inverse_f64(i32 1, i64 -1, i32 7)
  %ok_ri0 = fcmp oeq double %ri, 0.5
  %ok_ri_b53 = fcmp oeq double %ri_b53, f0x3C90000000000000
  %ok_ri_m2 = fcmp oeq double %ri_max2, f0x3FEFFFFFFFFFFFFF
  %ri_m3_err = fsub double %ri_max3, 0.31576462527421995
  %ri_m3_abs = call double @llvm.fabs.f64(double %ri_m3_err)
  %ok_ri_m3 = fcmp olt double %ri_m3_abs, 1.0e-14
  %ok_ri_a = and i1 %ok_ri0, %ok_ri_b53
  %ok_ri_b = and i1 %ok_ri_m2, %ok_ri_m3
  %ok_ri = and i1 %ok_ri_a, %ok_ri_b
  %ok_ori0 = fcmp oge double %ori, 0.0
  %ok_ori_hi0 = fcmp oge double %ori_hi, 0.0
  %ok_ori_hi1 = fcmp olt double %ori_hi, 1.0
  %ok_ori_hi = and i1 %ok_ori_hi0, %ok_ori_hi1
  %ok_ori = and i1 %ok_ori0, %ok_ori_hi
  %ok_h0 = fcmp oeq double %h0, %h1
  %ok_h_hi0 = fcmp oge double %h_hi, 0.0
  %ok_h_hi1 = fcmp olt double %h_hi, 1.0
  %ok_h_hi = and i1 %ok_h_hi0, %ok_h_hi1
  %ok_h = and i1 %ok_h0, %ok_h_hi
  %pmj_p = call ptr @lml_alloc_zero(i64 5242880)
  %pmj_s = call %struct.LmlVec2d @lml_get_pmj02bn_sample_f64(ptr %pmj_p, i32 0, i32 0)
  call void @lml_free(ptr %pmj_p)
  %bn_p = call ptr @lml_alloc_zero(i64 32768)
  %bn_s = call double @lml_bluenoise_unorm_f64(ptr %bn_p, i32 0, i32 0, i32 0)
  call void @lml_free(ptr %bn_p)
  %pmj_x = extractvalue %struct.LmlVec2d %pmj_s, 0
  %ok_pmj = fcmp oeq double %pmj_x, 0.0
  %ok_bn = fcmp oeq double %bn_s, 0.0

  %p0 = and i1 %ok_sc, %ok_cc
  %p1 = and i1 %p0, %ok_bh
  %p2 = and i1 %p1, %ok_dp
  %p3 = and i1 %p2, %ok_dc
  %p4 = and i1 %p3, %ok_ch
  %p5 = and i1 %p4, %ok_cpdf
  %p6 = and i1 %p5, %ok_uh
  %p7 = and i1 %p6, %ok_us
  %p8 = and i1 %p7, %ok_uc
  %p9 = and i1 %p8, %ok_updf
  %p10 = and i1 %p9, %ok_tb
  %p11 = and i1 %p10, %ok_ex
  %p12 = and i1 %p11, %ok_ex2
  %p13 = and i1 %p12, %ok_lp
  %p14 = and i1 %p13, %ok_ls
  %p15 = and i1 %p14, %ok_li
  %p16 = and i1 %p15, %ok_bp
  %p17 = and i1 %p16, %ok_bi
  %p18 = and i1 %p17, %ok_pc
  %p19 = and i1 %p18, %ok_pcs
  %p20 = and i1 %p19, %ok_sb
  %p21 = and i1 %p20, %ok_sb8
  %p22 = and i1 %p21, %ok_ri
  %p23 = and i1 %p22, %ok_ori
  %p24 = and i1 %p23, %ok_h
  %p25 = and i1 %p24, %ok_pmj
  %p26 = and i1 %p25, %ok_bn
  %p27 = and i1 %p26, %ok_sb_dist
  ret i1 %p27
}

define internal i1 @check_f64_misc() nounwind {
entry:
  %m0 = alloca %struct.LmlMat3d, align 8
  %m1 = alloca %struct.LmlMat3d, align 8
  %cok = call i32 @lml_color_matrices_f64(
    %struct.LmlVec3d { double 1.0, double 0.0, double 0.0 },
    %struct.LmlVec3d { double 0.0, double 1.0, double 0.0 },
    %struct.LmlVec3d { double 0.0, double 0.0, double 1.0 },
    %struct.LmlVec3d { double 1.0, double 1.0, double 1.0 },
    ptr %m0, ptr %m1)
  %ok_col = icmp eq i32 %cok, 1

  %bc = call double @lml_img_bilerp_channel_f64(ptr null, double 0.5, double 0.5, i32 0, i32 0)
  %br = call { double, double, double } @lml_img_bilerp_rgb_f64(ptr null, double 0.5, double 0.5, i32 0)
  %mr = call { double, double, double } @lml_mipmap_lookup_rgb_f64(ptr null, double 0.5, double 0.5, double 0.0, double 0.0, double 0.0, double 0.0)
  %me = call { double, double, double } @lml_mipmap_lookup_ewa_f64(ptr null, double 0.5, double 0.5, double 0.0, double 0.0, double 0.0, double 0.0)
  %ms = call double @lml_mipmap_lookup_scalar_f64(ptr null, double 0.5, double 0.5, double 0.0, double 0.0, double 0.0, double 0.0)
  %ac = call double @lml_aces_filmic_fit_f64(double 1.0)
  %ok_bc = fcmp oeq double %bc, 0.0
  %ok_ac = fcmp ogt double %ac, 0.7

  %np = call %struct.LmlVec3d @lml_nanovdb_world_to_index_point_f64(ptr null, %struct.LmlVec3d zeroinitializer)
  %nv = call %struct.LmlVec3d @lml_nanovdb_world_to_index_vector_f64(ptr null, %struct.LmlVec3d zeroinitializer)
  %nw = call double @lml_nanovdb_sample_trilinear_world_f64(ptr null, %struct.LmlVec3d zeroinitializer)
  %ni = call double @lml_nanovdb_sample_trilinear_index_f64(ptr null, %struct.LmlVec3d zeroinitializer)
  %na = call double @lml_nanovdb_sample_trilinear_index_with_accessor_f64(ptr null, %struct.LmlVec3d zeroinitializer)
  %ok_nw = fcmp oeq double %nw, 0.0
  %ok_ni = fcmp oeq double %ni, 0.0
  %ok_na = fcmp oeq double %na, 0.0

  %p0 = and i1 %ok_col, %ok_bc
  %p1 = and i1 %p0, %ok_ac
  %p2 = and i1 %p1, %ok_nw
  %p3 = and i1 %p2, %ok_ni
  %p4 = and i1 %p3, %ok_na
  ret i1 %p4
}

; Large derivatives select the last level even when UV lies beyond the image.
@coarse_pixel = private constant float 0.75, align 4
@coarse_image = private constant %struct.LmlImage { i32 1, i32 1, i32 1, i32 2, i32 0, i32 0, ptr @coarse_pixel, i64 4 }, align 8
@coarse_mip = private constant %struct.LmlMIPMap { i32 1, i32 1, i32 1, float 8.0, ptr @coarse_image }, align 8
@coarse_label = private constant [17 x i8] c"mipmap/coarse_uv\00"

define internal i1 @check_coarse_uv(ptr %mm, double %u, double %v, double %expected) nounwind memory(read) {
entry:
  %x = fptrunc double %u to float
  %y = fptrunc double %v to float
  %want = fptrunc double %expected to float
  %rgb = call { float, float, float } @lml_mipmap_lookup_rgb_f32(ptr %mm, float %x, float %y, float 4.0, float 0.0, float 0.0, float 4.0)
  %ewa = call { float, float, float } @lml_mipmap_lookup_ewa_f32(ptr %mm, float %x, float %y, float 4.0, float 0.0, float 0.0, float 4.0)
  %s = call float @lml_mipmap_lookup_scalar_f32(ptr %mm, float %x, float %y, float 4.0, float 0.0, float 0.0, float 4.0)
  %r = extractvalue { float, float, float } %rgb, 0
  %e = extractvalue { float, float, float } %ewa, 0
  %a = fcmp oeq float %r, %want
  %b = fcmp oeq float %e, %want
  %c = fcmp oeq float %s, %want
  %ab = and i1 %a, %b
  %f32 = and i1 %ab, %c
  %rgb64 = call { double, double, double } @lml_mipmap_lookup_rgb_f64(ptr %mm, double %u, double %v, double 4.0, double 0.0, double 0.0, double 4.0)
  %ewa64 = call { double, double, double } @lml_mipmap_lookup_ewa_f64(ptr %mm, double %u, double %v, double 4.0, double 0.0, double 0.0, double 4.0)
  %s64 = call double @lml_mipmap_lookup_scalar_f64(ptr %mm, double %u, double %v, double 4.0, double 0.0, double 0.0, double 4.0)
  %r64 = extractvalue { double, double, double } %rgb64, 0
  %e64 = extractvalue { double, double, double } %ewa64, 0
  %d = fcmp oeq double %r64, %expected
  %f = fcmp oeq double %e64, %expected
  %g = fcmp oeq double %s64, %expected
  %df = and i1 %d, %f
  %f64 = and i1 %df, %g
  %ok = and i1 %f32, %f64
  ret i1 %ok
}

define internal void @test_coarse_uv() nounwind {
entry:
  %finite = call i1 @check_coarse_uv(ptr @coarse_mip, double 0.5, double 0.5, double 0.75)
  %u1 = call i1 @check_coarse_uv(ptr @coarse_mip, double +inf, double 0.5, double 0.0)
  %v1 = call i1 @check_coarse_uv(ptr @coarse_mip, double 0.5, double +inf, double 0.0)
  %u2 = call i1 @check_coarse_uv(ptr @coarse_mip, double -inf, double 0.5, double 0.0)
  %v2 = call i1 @check_coarse_uv(ptr @coarse_mip, double 0.5, double -inf, double 0.0)
  %u3 = call i1 @check_coarse_uv(ptr @coarse_mip, double +qnan, double 0.5, double 0.0)
  %v3 = call i1 @check_coarse_uv(ptr @coarse_mip, double 0.5, double +qnan, double 0.0)
  %pos = and i1 %u1, %v1
  %neg = and i1 %u2, %v2
  %nan = and i1 %u3, %v3
  %infs = and i1 %pos, %neg
  %other = and i1 %nan, %finite
  %ok = and i1 %infs, %other
  %result = zext i1 %ok to i32
  call void @lml_test_record(ptr @coarse_label, i32 %result)
  ret void
}

; Two-level chains isolate wrap and level selection from pyramid construction.
@stripe_pixels = private constant [4 x float] [float 0.0, float 1.0, float 0.0, float 1.0], align 4
@stripe_mean = private constant float 0.5, align 4
@wide_levels = private constant [2 x %struct.LmlImage] [
  %struct.LmlImage { i32 2, i32 1, i32 1, i32 2, i32 0, i32 0, ptr @stripe_pixels, i64 8 },
  %struct.LmlImage { i32 1, i32 1, i32 1, i32 2, i32 0, i32 0, ptr @stripe_mean, i64 4 }
], align 8
@tall_levels = private constant [2 x %struct.LmlImage] [
  %struct.LmlImage { i32 1, i32 2, i32 1, i32 2, i32 0, i32 0, ptr @stripe_pixels, i64 8 },
  %struct.LmlImage { i32 1, i32 1, i32 1, i32 2, i32 0, i32 0, ptr @stripe_mean, i64 4 }
], align 8
@square_levels = private constant [2 x %struct.LmlImage] [
  %struct.LmlImage { i32 2, i32 2, i32 1, i32 2, i32 0, i32 0, ptr @stripe_pixels, i64 16 },
  %struct.LmlImage { i32 1, i32 1, i32 1, i32 2, i32 0, i32 0, ptr @stripe_mean, i64 4 }
], align 8
@wide = private constant %struct.LmlMIPMap { i32 2, i32 1, i32 1, float 8.0, ptr @wide_levels }, align 8
@tall = private constant %struct.LmlMIPMap { i32 2, i32 1, i32 1, float 8.0, ptr @tall_levels }, align 8
@tri = private constant %struct.LmlMIPMap { i32 2, i32 1, i32 2, float 8.0, ptr @square_levels }, align 8
@edge = private constant %struct.LmlMIPMap { i32 2, i32 1, i32 3, float 64.0, ptr @square_levels }, align 8
@budget = private constant %struct.LmlMIPMap { i32 2, i32 2, i32 3, float 64.0, ptr @square_levels }, align 8
@black = private constant %struct.LmlMIPMap { i32 1, i32 0, i32 1, float 8.0, ptr @coarse_image }, align 8
@black_point = private constant %struct.LmlMIPMap { i32 1, i32 0, i32 0, float 8.0, ptr @coarse_image }, align 8
@black_tri = private constant %struct.LmlMIPMap { i32 1, i32 0, i32 2, float 8.0, ptr @coarse_image }, align 8
@black_ewa = private constant %struct.LmlMIPMap { i32 1, i32 0, i32 3, float 8.0, ptr @coarse_image }, align 8

@black_wrap_label = private constant [18 x i8] c"mipmap/black_wrap\00"
@ewa_clamp_label = private constant [17 x i8] c"mipmap/ewa_clamp\00"
@ewa_budget_label = private constant [18 x i8] c"mipmap/ewa_budget\00"
@rect_lod_label = private constant [16 x i8] c"mipmap/rect_lod\00"
@tri_lod_label = private constant [15 x i8] c"mipmap/tri_lod\00"
@large_uv_label = private constant [16 x i8] c"mipmap/large_uv\00"

; The two arithmetic precisions must both land inside the expected interval.
define internal i1 @check_mip_pair(ptr %mm, float %u, float %v, float %sx, float %ty, double %lo, double %hi) nounwind memory(read) {
entry:
  %x = fpext float %u to double
  %y = fpext float %v to double
  %dx = fpext float %sx to double
  %dy = fpext float %ty to double
  %a = call float @lml_mipmap_lookup_scalar_f32(ptr %mm, float %u, float %v, float %sx, float 0.0, float 0.0, float %ty)
  %b = call double @lml_mipmap_lookup_scalar_f64(ptr %mm, double %x, double %y, double %dx, double 0.0, double 0.0, double %dy)
  %d = fpext float %a to double
  %a0 = fcmp oge double %d, %lo
  %a1 = fcmp ole double %d, %hi
  %b0 = fcmp oge double %b, %lo
  %b1 = fcmp ole double %b, %hi
  %p = and i1 %a0, %a1
  %q = and i1 %b0, %b1
  %ok = and i1 %p, %q
  ret i1 %ok
}

define internal void @test_mip_boundaries() nounwind {
entry:
  %far = call i1 @check_coarse_uv(ptr @black, double 100.0, double 0.5, double 0.0)
  %point = call i1 @check_mip_pair(ptr @black_point, float 0.5, float 2.0, float 0.5, float 0.0, double 0.0, double 0.0)
  %half = call i1 @check_mip_pair(ptr @black, float 0.0, float 0.5, float 0.5, float 0.0, double 0.375, double 0.375)
  %corner = call i1 @check_mip_pair(ptr @black_tri, float 1.0, float 0.0, float 0.0, float 0.5, double 0.1875, double 0.1875)
  %outside = call i1 @check_mip_pair(ptr @black_ewa, float 0.5, float -4.0, float 1.5, float 1.5, double 0.0, double 0.0)
  %p0 = and i1 %far, %point
  %p1 = and i1 %half, %corner
  %p2 = and i1 %p0, %p1
  %p3 = and i1 %p2, %outside
  %p = zext i1 %p3 to i32
  call void @lml_test_record(ptr @black_wrap_label, i32 %p)

  ; A vertical radius of 48 texels forces the columns to their mean.
  %retry = call i1 @check_mip_pair(ptr @budget, float 0.25, float 0.5, float 0.5, float 24.0, double 0.49999, double 0.50001)
  %huge = call i1 @check_mip_pair(ptr @black_ewa, float 0.5, float 0.5, float 64.0, float 64.0, double 0.00015, double 0.00018)
  %limited = and i1 %retry, %huge
  %q = zext i1 %limited to i32
  call void @lml_test_record(ptr @ewa_budget_label, i32 %q)

  ; Keep the minor radius below the LOD boundary, including with fused log2.
  %right = call i1 @check_mip_pair(ptr @edge, float 1.0e9, float 0.5, float 6.0, float 0.375, double 0.99999, double 1.00001)
  %left = call i1 @check_mip_pair(ptr @edge, float -1.0e9, float 0.5, float 6.0, float 0.375, double 0.0, double 0.0)
  %ref = call float @lml_mipmap_lookup_scalar(ptr @edge, float 1.0e9, float 0.5, float 6.0, float 0.0, float 0.0, float 0.375)
  %edge_ok = fcmp oeq float %ref, 1.0
  %sides = and i1 %right, %left
  %clamped = and i1 %sides, %edge_ok
  %e = zext i1 %clamped to i32
  call void @lml_test_record(ptr @ewa_clamp_label, i32 %e)

  ; Half a texel along the short axis must keep the first stripe at level zero.
  %wide_ok = call i1 @check_mip_pair(ptr @wide, float 0.25, float 0.5, float 0.0, float 0.5, double 0.0, double 0.0)
  %tall_ok = call i1 @check_mip_pair(ptr @tall, float 0.5, float 0.25, float 0.5, float 0.0, double 0.0, double 0.0)
  %both = and i1 %wide_ok, %tall_ok
  %r = zext i1 %both to i32
  call void @lml_test_record(ptr @rect_lod_label, i32 %r)

  ; 0.5 * log2(1.5) lies strictly between the base and the first reduction.
  %frac = call i1 @check_mip_pair(ptr @tri, float 0.25, float 0.25, float 0.375, float 0.0, double 0.29248, double 0.29249)
  %s = zext i1 %frac to i32
  call void @lml_test_record(ptr @tri_lod_label, i32 %s)
  ret void
}

define internal i1 @check_f64_mipmap_high_uv() nounwind {
entry:
  %img = alloca %struct.LmlImage, align 8
  %mm_rep = alloca %struct.LmlMIPMap, align 8
  %mm_cl = alloca %struct.LmlMIPMap, align 8
  %ok_i = call i32 @lml_img_init(ptr %img, i32 4, i32 4, i32 3, i32 2, i32 0)
  %init_ok = icmp eq i32 %ok_i, 1
  br i1 %init_ok, label %fill_y, label %ret_fail
fill_y:
  %y = phi i32 [ 0, %entry ], [ %y1, %fill_y_next ]
  %y_done = icmp sge i32 %y, 4
  br i1 %y_done, label %build_mm, label %fill_x
fill_x:
  %x = phi i32 [ 0, %fill_y ], [ %x1, %fill_x ]
  %xf = sitofp i32 %x to float
  %yf = sitofp i32 %y to float
  %xp = fadd float %xf, 0.5
  %yp = fadd float %yf, 0.5
  %rv = fmul float %xp, 0.25
  %gv = fmul float %yp, 0.25
  %y4 = shl i32 %y, 2
  %xy = add i32 %x, %y4
  %xyf = sitofp i32 %xy to float
  %bv = fmul float %xyf, 0.0625
  call void @lml_img_set_channel(ptr %img, i32 %x, i32 %y, i32 0, float %rv)
  call void @lml_img_set_channel(ptr %img, i32 %x, i32 %y, i32 1, float %gv)
  call void @lml_img_set_channel(ptr %img, i32 %x, i32 %y, i32 2, float %bv)
  %x1 = add i32 %x, 1
  %x_more = icmp slt i32 %x1, 4
  br i1 %x_more, label %fill_x, label %fill_y_next
fill_y_next:
  %y1 = add i32 %y, 1
  br label %fill_y
build_mm:
  %m0 = call i32 @lml_mipmap_init(ptr %mm_rep, ptr %img, i32 2, i32 3, float 8.0)
  %m1 = call i32 @lml_mipmap_init(ptr %mm_cl, ptr %img, i32 1, i32 1, float 8.0)
  %m0_ok = icmp eq i32 %m0, 1
  %m1_ok = icmp eq i32 %m1, 1
  %mm_ok = and i1 %m0_ok, %m1_ok
  br i1 %mm_ok, label %sample, label %cleanup_fail
sample:
  ; The four corners contain different colors. Integer Repeat offsets land on
  ; their average, while Clamp selects the top-right or bottom-left corner.
  %cr = call float @lml_img_bilerp_channel_f32(ptr %img, float -1.0e9, float 1.0e9, i32 0, i32 1)
  %rg = call float @lml_img_bilerp_channel_f32(ptr %img, float 1.0e9, float -1.0e9, i32 1, i32 2)
  %nn = call float @lml_img_bilerp_channel_f32(ptr %img, float +inf, float 0.5, i32 1, i32 1)
  %cl = call { float, float, float } @lml_mipmap_lookup_rgb_f32(ptr %mm_cl, float 1.0e9, float -1.0e9, float 0.0, float 0.0, float 0.0, float 0.0)
  %ew = call { float, float, float } @lml_mipmap_lookup_ewa_f32(ptr %mm_rep, float -1.0e9, float 1.0e9, float 0.125, float 0.0, float 0.0, float 0.125)
  %red = extractvalue { float, float, float } %cl, 0
  %grn = extractvalue { float, float, float } %ew, 1
  %c1 = fcmp oeq float %cr, 0.125
  %c2 = fcmp oeq float %rg, 0.5
  %c3 = fcmp oeq float %nn, 0.0
  %c4 = fcmp oeq float %red, 0.875
  %c5 = fcmp oeq float %grn, 0.5
  %c12 = and i1 %c1, %c2
  %c34 = and i1 %c3, %c4
  %c1234 = and i1 %c12, %c34
  %cok = and i1 %c1234, %c5
  %uv = zext i1 %cok to i32
  call void @lml_test_record(ptr @large_uv_label, i32 %uv)

  ; High-offset Repeat UVs: u = 1000000.3125, v = -1000000.1875 == (0.3125, 0.8125) mod 1
  %bc_ref = call double @lml_img_bilerp_channel_f64(ptr %img, double 0.3125, double 0.8125, i32 2, i32 2)
  %bc_hi  = call double @lml_img_bilerp_channel_f64(ptr %img, double 1000000.3125, double -1000000.1875, i32 2, i32 2)
  %bc_d = fsub double %bc_ref, %bc_hi
  %bc_a = call double @llvm.fabs.f64(double %bc_d)
  %ok_bc = fcmp olt double %bc_a, 1.0e-6

  %br_ref = call { double, double, double } @lml_img_bilerp_rgb_f64(ptr %img, double 0.3125, double 0.8125, i32 2)
  %br_hi  = call { double, double, double } @lml_img_bilerp_rgb_f64(ptr %img, double 1000000.3125, double -1000000.1875, i32 2)
  %br_r0 = extractvalue { double, double, double } %br_ref, 0
  %br_r1 = extractvalue { double, double, double } %br_hi, 0
  %br_dr = fsub double %br_r0, %br_r1
  %br_ar = call double @llvm.fabs.f64(double %br_dr)
  %br_b0 = extractvalue { double, double, double } %br_ref, 2
  %br_b1 = extractvalue { double, double, double } %br_hi, 2
  %br_db = fsub double %br_b0, %br_b1
  %br_ab = call double @llvm.fabs.f64(double %br_db)
  %ok_br0 = fcmp olt double %br_ar, 1.0e-6
  %ok_br1 = fcmp olt double %br_ab, 1.0e-6
  %ok_br = and i1 %ok_br0, %ok_br1

  ; MIPMap RGB + EWA + Scalar at huge Repeat UV with non-zero footprint
  %mr_ref = call { double, double, double } @lml_mipmap_lookup_rgb_f64(ptr %mm_rep, double 0.3125, double 0.8125, double 0.05, double 0.0, double 0.0, double 0.05)
  %mr_hi  = call { double, double, double } @lml_mipmap_lookup_rgb_f64(ptr %mm_rep, double 1000000.3125, double -1000000.1875, double 0.05, double 0.0, double 0.0, double 0.05)
  %mr0 = extractvalue { double, double, double } %mr_ref, 2
  %mr1 = extractvalue { double, double, double } %mr_hi, 2
  %mr_d = fsub double %mr0, %mr1
  %mr_a = call double @llvm.fabs.f64(double %mr_d)
  %ok_mr = fcmp olt double %mr_a, 1.0e-6

  %me_ref = call { double, double, double } @lml_mipmap_lookup_ewa_f64(ptr %mm_rep, double 0.3125, double 0.8125, double 0.05, double 0.02, double 0.0, double 0.03)
  %me_hi  = call { double, double, double } @lml_mipmap_lookup_ewa_f64(ptr %mm_rep, double 1000000.3125, double -1000000.1875, double 0.05, double 0.02, double 0.0, double 0.03)
  %me0 = extractvalue { double, double, double } %me_ref, 2
  %me1 = extractvalue { double, double, double } %me_hi, 2
  %me_d = fsub double %me0, %me1
  %me_a = call double @llvm.fabs.f64(double %me_d)
  %ok_me = fcmp olt double %me_a, 1.0e-6

  %ms_ref = call double @lml_mipmap_lookup_scalar_f64(ptr %mm_rep, double 0.3125, double 0.8125, double 0.05, double 0.0, double 0.0, double 0.05)
  %ms_hi  = call double @lml_mipmap_lookup_scalar_f64(ptr %mm_rep, double 1000000.3125, double -1000000.1875, double 0.05, double 0.0, double 0.0, double 0.05)
  %ms_d = fsub double %ms_ref, %ms_hi
  %ms_a = call double @llvm.fabs.f64(double %ms_d)
  %ok_ms = fcmp olt double %ms_a, 1.0e-6

  ; Clamp mode at extreme coordinates (1e9, -1e9) must clamp to corner (x=3, y=0) -> R=0.875, G=0.125 (not black!)
  %cl_v = call { double, double, double } @lml_mipmap_lookup_rgb_f64(ptr %mm_cl, double 1.0e9, double -1.0e9, double 0.0, double 0.0, double 0.0, double 0.0)
  %cl_r = extractvalue { double, double, double } %cl_v, 0
  %cl_g = extractvalue { double, double, double } %cl_v, 1
  %cl_dr = fsub double %cl_r, 0.875
  %cl_ar = call double @llvm.fabs.f64(double %cl_dr)
  %cl_dg = fsub double %cl_g, 0.125
  %cl_ag = call double @llvm.fabs.f64(double %cl_dg)
  %ok_cl0 = fcmp olt double %cl_ar, 1.0e-5
  %ok_cl1 = fcmp olt double %cl_ag, 1.0e-5
  %ok_cl = and i1 %ok_cl0, %ok_cl1

  ; Near-INT32_MAX Black-wrap coordinates must fail texel_index_in_range_f64 cleanly (no wrap/UB).
  %ed0 = call double @lml_img_bilerp_channel_f64(ptr %img, double 536870912.0, double 0.5, i32 0, i32 0)
  %ed1 = call double @lml_img_bilerp_channel_f64(ptr %img, double 536870912.125, double 0.5, i32 0, i32 0)
  %ed2 = call double @lml_img_bilerp_channel_f64(ptr %img, double -536870911.75, double 0.5, i32 0, i32 0)
  %ok_ed0 = fcmp oeq double %ed0, 0.0
  %ok_ed1 = fcmp oeq double %ed1, 0.0
  %ok_ed2 = fcmp oeq double %ed2, 0.0
  %ok_ed01 = and i1 %ok_ed0, %ok_ed1
  %ok_ed = and i1 %ok_ed01, %ok_ed2

  call void @lml_mipmap_free(ptr %mm_cl)
  call void @lml_mipmap_free(ptr %mm_rep)
  call void @lml_img_free(ptr %img)

  %p0 = and i1 %ok_bc, %ok_br
  %p1 = and i1 %p0, %ok_mr
  %p2 = and i1 %p1, %ok_me
  %p3 = and i1 %p2, %ok_ms
  %p4 = and i1 %p3, %ok_cl
  %p5 = and i1 %p4, %ok_ed
  ret i1 %p5

cleanup_fail:
  br i1 %m1_ok, label %free_m1, label %chk_m0
free_m1:
  call void @lml_mipmap_free(ptr %mm_cl)
  br label %chk_m0
chk_m0:
  br i1 %m0_ok, label %free_m0, label %free_im
free_m0:
  call void @lml_mipmap_free(ptr %mm_rep)
  br label %free_im
free_im:
  call void @lml_img_free(ptr %img)
  br label %ret_fail
ret_fail:
  ret i1 false
}

define internal i1 @check_f64_mipmap_native_precision() nounwind {
entry:
  %img = alloca %struct.LmlImage, align 8
  %mm_tri = alloca %struct.LmlMIPMap, align 8
  %mm_ewa = alloca %struct.LmlMIPMap, align 8
  %ok_i = call i32 @lml_img_init(ptr %img, i32 4, i32 4, i32 3, i32 2, i32 0)
  %init_ok = icmp eq i32 %ok_i, 1
  br i1 %init_ok, label %fill_y, label %ret_fail
fill_y:
  %y = phi i32 [ 0, %entry ], [ %y1, %fill_y_next ]
  %y_done = icmp sge i32 %y, 4
  br i1 %y_done, label %build_mm, label %fill_x
fill_x:
  %x = phi i32 [ 0, %fill_y ], [ %x1, %fill_x ]
  %xp1 = add i32 %x, 1
  %xp1f = sitofp i32 %xp1 to float
  %xsq = fmul float %xp1f, %xp1f
  %rv = fmul float %xsq, 0.0625
  %xf = sitofp i32 %x to float
  %xh = fadd float %xf, 0.5
  %gv = fmul float %xh, 0.25
  %xpy = add i32 %x, %y
  %odd = and i32 %xpy, 1
  %is_ev = icmp eq i32 %odd, 0
  %bv = select i1 %is_ev, float 1.0, float 0.0
  call void @lml_img_set_channel(ptr %img, i32 %x, i32 %y, i32 0, float %rv)
  call void @lml_img_set_channel(ptr %img, i32 %x, i32 %y, i32 1, float %gv)
  call void @lml_img_set_channel(ptr %img, i32 %x, i32 %y, i32 2, float %bv)
  %x1 = add i32 %x, 1
  %x_more = icmp slt i32 %x1, 4
  br i1 %x_more, label %fill_x, label %fill_y_next
fill_y_next:
  %y1 = add i32 %y, 1
  br label %fill_y
build_mm:
  %m0 = call i32 @lml_mipmap_init(ptr %mm_tri, ptr %img, i32 1, i32 2, float 8.0)
  %m1 = call i32 @lml_mipmap_init(ptr %mm_ewa, ptr %img, i32 1, i32 3, float 8.0)
  %m0_ok = icmp eq i32 %m0, 1
  %m1_ok = icmp eq i32 %m1, 1
  %mm_ok = and i1 %m0_ok, %m1_ok
  br i1 %mm_ok, label %sample, label %cleanup_fail
sample:
  ; u1 = 0.5 + 1.0e-10 collapses identically to 0.5f under fptrunc
  %u0 = fadd double 0.5, 0.0
  %u1 = fadd double 0.5, 1.0e-10

  ; 1. lml_img_bilerp_channel_f64 (channel 1 has exact slope 1.0 in u)
  %bc0 = call double @lml_img_bilerp_channel_f64(ptr %img, double %u0, double 0.5, i32 1, i32 1)
  %bc1 = call double @lml_img_bilerp_channel_f64(ptr %img, double %u1, double 0.5, i32 1, i32 1)
  %bcd = fsub double %bc1, %bc0
  %bce = fsub double %bcd, 1.0e-10
  %bca = call double @llvm.fabs.f64(double %bce)
  %ok_bc = fcmp olt double %bca, 1.0e-13

  ; 2. lml_img_bilerp_rgb_f64
  %br0 = call { double, double, double } @lml_img_bilerp_rgb_f64(ptr %img, double %u0, double 0.5, i32 1)
  %br1 = call { double, double, double } @lml_img_bilerp_rgb_f64(ptr %img, double %u1, double 0.5, i32 1)
  %brg0 = extractvalue { double, double, double } %br0, 1
  %brg1 = extractvalue { double, double, double } %br1, 1
  %brd = fsub double %brg1, %brg0
  %bre = fsub double %brd, 1.0e-10
  %bra = call double @llvm.fabs.f64(double %bre)
  %ok_br = fcmp olt double %bra, 1.0e-13

  ; 3. lml_mipmap_lookup_rgb_f64 (trilinear d=0)
  %mr0 = call { double, double, double } @lml_mipmap_lookup_rgb_f64(ptr %mm_tri, double %u0, double 0.5, double 0.0, double 0.0, double 0.0, double 0.0)
  %mr1 = call { double, double, double } @lml_mipmap_lookup_rgb_f64(ptr %mm_tri, double %u1, double 0.5, double 0.0, double 0.0, double 0.0, double 0.0)
  %mrg0 = extractvalue { double, double, double } %mr0, 1
  %mrg1 = extractvalue { double, double, double } %mr1, 1
  %mrd = fsub double %mrg1, %mrg0
  %mre = fsub double %mrd, 1.0e-10
  %mra = call double @llvm.fabs.f64(double %mre)
  %ok_mr = fcmp olt double %mra, 1.0e-13

  ; 4. lml_mipmap_lookup_scalar_f64 (slope = (1.25 + 1.0 + 0.0) / 3 = 0.75)
  %ms0 = call double @lml_mipmap_lookup_scalar_f64(ptr %mm_tri, double %u0, double 0.5, double 0.0, double 0.0, double 0.0, double 0.0)
  %ms1 = call double @lml_mipmap_lookup_scalar_f64(ptr %mm_tri, double %u1, double 0.5, double 0.0, double 0.0, double 0.0, double 0.0)
  %msd = fsub double %ms1, %ms0
  %mse = fsub double %msd, 7.5e-11
  %msa = call double @llvm.fabs.f64(double %mse)
  %ok_ms = fcmp olt double %msa, 1.0e-13

  ; 5. Tiny FP64 EWA derivatives (1e-40): underflows to 0 in FP32, stays active in FP64
  %et = call { double, double, double } @lml_mipmap_lookup_ewa_f64(ptr %mm_ewa, double 0.425, double 0.5, double 1.0e-40, double 0.0, double 0.0, double 1.0e-40)
  %etr = extractvalue { double, double, double } %et, 0
  %etg = extractvalue { double, double, double } %et, 1
  %et_dr = fsub double %etr, f0x3FD176740523F3E8
  %et_ar = call double @llvm.fabs.f64(double %et_dr)
  %et_dg = fsub double %etg, f0x3FD92B90041CC320
  %et_ag = call double @llvm.fabs.f64(double %et_dg)
  %ok_et0 = fcmp olt double %et_ar, 1.0e-12
  %ok_et1 = fcmp olt double %et_ag, 1.0e-12
  ; Must differ clearly from bilinear fallback (d=0 -> R=0.3125)
  %eb0 = call { double, double, double } @lml_mipmap_lookup_ewa_f64(ptr %mm_ewa, double 0.425, double 0.5, double 0.0, double 0.0, double 0.0, double 0.0)
  %eb0r = extractvalue { double, double, double } %eb0, 0
  %ediff = fsub double %eb0r, %etr
  %eabs = call double @llvm.fabs.f64(double %ediff)
  %ok_etd = fcmp ogt double %eabs, 0.03
  %ok_et_a = and i1 %ok_et0, %ok_et1
  %ok_et = and i1 %ok_et_a, %ok_etd

  ; 6. Oblique FP64 EWA sub-f32-ULP UV sensitivity across LUT bucket 63 <-> 64
  ; Both u_lo and u_hi round to the exact same float32 (0.544707477f)
  %ue_lo = fsub double f0x3FE16E3E5BBBC9BF, 1.0e-10
  %ue_hi = fadd double f0x3FE16E3E5BBBC9BF, 1.0e-10
  %eo0 = call { double, double, double } @lml_mipmap_lookup_ewa_f64(ptr %mm_ewa, double %ue_lo, double 0.5, double 0.15, double 0.07, double -0.04, double 0.08)
  %eo1 = call { double, double, double } @lml_mipmap_lookup_ewa_f64(ptr %mm_ewa, double %ue_hi, double 0.5, double 0.15, double 0.07, double -0.04, double 0.08)
  %eog0 = extractvalue { double, double, double } %eo0, 1
  %eog1 = extractvalue { double, double, double } %eo1, 1
  %eod = fsub double %eog1, %eog0
  %eoa = call double @llvm.fabs.f64(double %eod)
  %ok_eo0 = fcmp ogt double %eoa, 1.0e-4
  %ok_eo1 = fcmp olt double %eoa, 1.0e-1
  %ok_eo = and i1 %ok_eo0, %ok_eo1

  call void @lml_mipmap_free(ptr %mm_ewa)
  call void @lml_mipmap_free(ptr %mm_tri)
  call void @lml_img_free(ptr %img)

  %p0 = and i1 %ok_bc, %ok_br
  %p1 = and i1 %p0, %ok_mr
  %p2 = and i1 %p1, %ok_ms
  %p3 = and i1 %p2, %ok_et
  %p4 = and i1 %p3, %ok_eo
  ret i1 %p4

cleanup_fail:
  br i1 %m1_ok, label %free_m1, label %chk_m0
free_m1:
  call void @lml_mipmap_free(ptr %mm_ewa)
  br label %chk_m0
chk_m0:
  br i1 %m0_ok, label %free_m0, label %free_im
free_m0:
  call void @lml_mipmap_free(ptr %mm_tri)
  br label %free_im
free_im:
  call void @lml_img_free(ptr %img)
  br label %ret_fail
ret_fail:
  ret i1 false
}

define internal i1 @check_f64_loop_subdiv() nounwind {
entry:
  %out_v_p = alloca ptr, align 8
  %out_nv_p = alloca i32, align 4
  %out_i_p = alloca ptr, align 8
  %out_ni_p = alloca i32, align 4
  call void @lml_mesh_loop_subdivide_f64(ptr @cube_hi_verts, i32 8, ptr @cube_hi_idx, i32 36, i32 2, ptr %out_v_p, ptr %out_nv_p, ptr %out_i_p, ptr %out_ni_p)
  %ov = load ptr, ptr %out_v_p, align 8
  %onv = load i32, ptr %out_nv_p, align 4
  %oi = load ptr, ptr %out_i_p, align 8
  %oni = load i32, ptr %out_ni_p, align 4
  %ov_ok = icmp ne ptr %ov, null
  %oi_ok = icmp ne ptr %oi, null
  %nv_ok = icmp sgt i32 %onv, 8
  %ni_ok = icmp eq i32 %oni, 576
  %a0 = and i1 %ov_ok, %oi_ok
  %a1 = and i1 %nv_ok, %ni_ok
  %ok_sub = and i1 %a0, %a1
  br i1 %ok_sub, label %check_verts, label %fail_sub
check_verts:
  %norms = call ptr @lml_mesh_smooth_normals_alloc_f64(ptr %ov, i32 %onv, ptr %oi, i32 %oni)
  %n_ok = icmp ne ptr %norms, null
  br i1 %n_ok, label %scan, label %fail_norms
scan:
  %i = phi i32 [ 0, %check_verts ], [ %i1, %scan ]
  %xmin = phi double [ 1.0e30, %check_verts ], [ %xmin1, %scan ]
  %xmax = phi double [ -1.0e30, %check_verts ], [ %xmax1, %scan ]
  %nxmin = phi double [ 1.0e30, %check_verts ], [ %nxmin1, %scan ]
  %nxmax = phi double [ -1.0e30, %check_verts ], [ %nxmax1, %scan ]
  %unit_ok = phi i1 [ true, %check_verts ], [ %unit_ok1, %scan ]
  %i64 = sext i32 %i to i64
  %vp = getelementptr %struct.LmlVec3d, ptr %ov, i64 %i64
  %v = load %struct.LmlVec3d, ptr %vp, align 8
  %vx = extractvalue %struct.LmlVec3d %v, 0
  %lt_x = fcmp olt double %vx, %xmin
  %gt_x = fcmp ogt double %vx, %xmax
  %xmin1 = select i1 %lt_x, double %vx, double %xmin
  %xmax1 = select i1 %gt_x, double %vx, double %xmax
  %np = getelementptr %struct.LmlVec3d, ptr %norms, i64 %i64
  %nv = load %struct.LmlVec3d, ptr %np, align 8
  %nx = extractvalue %struct.LmlVec3d %nv, 0
  %lt_nx = fcmp olt double %nx, %nxmin
  %gt_nx = fcmp ogt double %nx, %nxmax
  %nxmin1 = select i1 %lt_nx, double %nx, double %nxmin
  %nxmax1 = select i1 %gt_nx, double %nx, double %nxmax
  %nlen = call double @lml_vec3_len_f64(%struct.LmlVec3d %nv)
  %nerr = fsub double %nlen, 1.0
  %nabs = call double @llvm.fabs.f64(double %nerr)
  %u_i = fcmp olt double %nabs, 1.0e-12
  %unit_ok1 = and i1 %unit_ok, %u_i
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, %onv
  br i1 %more, label %scan, label %verify
verify:
  %dx = fsub double %xmax1, %xmin1
  %ok_dx0 = fcmp ogt double %dx, 0.05
  %ok_dx1 = fcmp olt double %dx, 0.11
  %ok_x0 = fcmp ogt double %xmin1, 9999999.94
  %ok_x1 = fcmp olt double %xmax1, 10000000.06
  %ok_nx0 = fcmp olt double %nxmin1, -0.9
  %ok_nx1 = fcmp ogt double %nxmax1, 0.9
  call void @lml_free(ptr %norms)
  call void @lml_free(ptr %ov)
  call void @lml_free(ptr %oi)
  %p0 = and i1 %ok_dx0, %ok_dx1
  %p1 = and i1 %ok_x0, %ok_x1
  %p2 = and i1 %ok_nx0, %ok_nx1
  %p3 = and i1 %p0, %p1
  %p4 = and i1 %p3, %p2
  %p5 = and i1 %p4, %unit_ok1
  ret i1 %p5
fail_norms:
  call void @lml_free(ptr %ov)
  call void @lml_free(ptr %oi)
  ret i1 false
fail_sub:
  call void @lml_free(ptr %ov)
  call void @lml_free(ptr %oi)
  ret i1 false
}

define dso_local void @test_f64_all() nounwind {
entry:
  call void @test_coordinate_range()
  call void @test_matrix_range()
  call void @test_projection_range()
  call void @test_vector_range()
  call void @test_coarse_uv()
  call void @test_mip_boundaries()
  call void @test_phase_accuracy()
  %a = call i1 @check_f64_linalg()
  %ra = zext i1 %a to i32
  call void @lml_test_record(ptr @lbl_f64_linalg, i32 %ra)
  %b = call i1 @check_f64_samp()
  %rb = zext i1 %b to i32
  call void @lml_test_record(ptr @lbl_f64_samp, i32 %rb)
  %c = call i1 @check_f64_misc()
  %rc = zext i1 %c to i32
  call void @lml_test_record(ptr @lbl_f64_misc, i32 %rc)
  %d = call i1 @check_f64_mipmap_high_uv()
  %rd = zext i1 %d to i32
  call void @lml_test_record(ptr @lbl_f64_mip_uv, i32 %rd)
  %dn = call i1 @check_f64_mipmap_native_precision()
  %rdn = zext i1 %dn to i32
  call void @lml_test_record(ptr @lbl_f64_mip_np, i32 %rdn)
  %e = call i1 @check_f64_loop_subdiv()
  %re = zext i1 %e to i32
  call void @lml_test_record(ptr @lbl_f64_loop, i32 %re)
  ret void
}

; Each last row is a copy of the first. Rounded cofactors alone can
; leave an apparently nonzero determinant. Failure must not publish X.
@dependent3 = private constant [9 x double] [
  double f0x3FE999999999999A, double f0x3FE3333333333334, double f0x3FE0000000000000,
  double f0x3FD3333333333334, double f0x3FD3333333333334, double f0x3FB999999999999A,
  double f0x3FE999999999999A, double f0x3FE3333333333334, double f0x3FE0000000000000], align 16
@dependent4 = private constant [16 x double] [
  double f0x3FE999999999999A, double f0x3FE3333333333334, double f0x3FE0000000000000, double f0x3FD3333333333334,
  double f0x3FD3333333333334, double f0x3FB999999999999A, double f0x3FE3333333333334, double f0x3FE999999999999A,
  double f0x3FC999999999999A, double f0x3FE3333333333334, double f0x3FB999999999999A, double f0x3FE6666666666667,
  double f0x3FE999999999999A, double f0x3FE3333333333334, double f0x3FE0000000000000, double f0x3FD3333333333334], align 16
@large3 = private constant [9 x double] [
  double f0x58F0000000000000, double 0.0, double 0.0,
  double 0.0, double f0x58F0000000000000, double 0.0,
  double 0.0, double 0.0, double f0x58F0000000000000], align 16
@reflect4 = private constant [16 x double] [
  double f0xA6F0000000000000, double 0.0, double 0.0, double 0.0,
  double 0.0, double f0x26F0000000000000, double 0.0, double 0.0,
  double 0.0, double 0.0, double f0x26F0000000000000, double 0.0,
  double 0.0, double 0.0, double 0.0, double f0x26F0000000000000], align 16
@t_projection_range = private constant [30 x i8] c"linalg/FP64 scaled projection\00"

; For far = 2*near, the exact depth rows are [2, -2*near] and
; [1, 0]. Check the inverse as well when the plane product loses range.
define internal i1 @scaled_projection(double %near) nounwind {
entry:
  %xf = alloca [32 x double], align 16
  %far = fmul double %near, 2.0
  call void @lml_xform_perspective_fov_deg_f64(double 80.0, double %near, double %far, ptr %xf)
  %ratiop = getelementptr double, ptr %xf, i64 10
  %ratio = load double, ptr %ratiop, align 8
  %offsetp = getelementptr double, ptr %xf, i64 11
  %offset = load double, ptr %offsetp, align 8
  %wp = getelementptr double, ptr %xf, i64 14
  %w = load double, ptr %wp, align 8
  %iwp = getelementptr double, ptr %xf, i64 27
  %iw = load double, ptr %iwp, align 8
  %idp = getelementptr double, ptr %xf, i64 30
  %id = load double, ptr %idp, align 8
  %ibp = getelementptr double, ptr %xf, i64 31
  %ib = load double, ptr %ibp, align 8
  %minus_far = fneg double %far
  %x = fmul double %id, %near
  %y = fmul double %ib, %near
  %a = fcmp oeq double %ratio, 2.0
  %b = fcmp oeq double %offset, %minus_far
  %c = fcmp oeq double %w, 1.0
  %d = fcmp oeq double %iw, 1.0
  %e = fcmp oeq double %x, -0.5
  %f = fcmp oeq double %y, 1.0
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %ef = and i1 %e, %f
  %abcd = and i1 %ab, %cd
  %valid = and i1 %abcd, %ef
  ret i1 %valid
}

define internal void @test_projection_range() nounwind {
entry:
  %small = call i1 @scaled_projection(double f0x1A70000000000000)
  %large = call i1 @scaled_projection(double f0x6570000000000000)
  %both = and i1 %small, %large
  %result = zext i1 %both to i32
  call void @lml_test_record(ptr @t_projection_range, i32 %result)
  ret void
}

@t_reject = private constant [33 x i8] c"linalg/FP64 compensated singular\00"
@t_range = private constant [36 x i8] c"linalg/FP64 scaled inverse and sign\00"

define internal void @test_matrix_range() nounwind {
entry:
  call void @test_view()
  call void @test_invalid_transform()
  %out = alloca [16 x double], align 16
  store double 17.0, ptr %out, align 8
  %r3 = call i32 @lml_mat3_invert_compensated_f64(ptr @dependent3, ptr %out)
  %x3 = load double, ptr %out, align 8
  %keep3 = fcmp oeq double %x3, 17.0
  %r4 = call i32 @lml_mat4_invert_compensated_f64(ptr @dependent4, ptr %out)
  %x4 = load double, ptr %out, align 8
  %keep4 = fcmp oeq double %x4, 17.0
  %keep = and i1 %keep3, %keep4
  %either = or i32 %r3, %r4
  %rejected = icmp eq i32 %either, 0
  %ok = and i1 %keep, %rejected
  %pass = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_reject, i32 %pass)
  %large = call i32 @lml_mat3_invert_compensated_f64(ptr @large3, ptr %out)
  %a = load double, ptr %out, align 8
  %small = call i32 @lml_mat4_invert_compensated_f64(ptr @reflect4, ptr %out)
  %b = load double, ptr %out, align 8
  %neg = call i32 @lml_mat4_swaps_handedness_f64(ptr @reflect4)
  %va = fcmp oeq double %a, f0x26F0000000000000
  %vb = fcmp oeq double %b, f0xD8F0000000000000
  %values = and i1 %va, %vb
  %valid = zext i1 %values to i32
  %both = and i32 %large, %small
  %sign = and i32 %both, %neg
  %result = and i32 %sign, %valid
  call void @lml_test_record(ptr @t_range, i32 %result)
  ret void
}
@t_norm_range = private constant [27 x i8] c"linalg/FP64 scaled lengths\00"

define internal void @test_vector_range() nounwind {
entry:
  %tiny = insertvalue %struct.LmlVec3d zeroinitializer, double f0x0000000000000001, 0
  %huge = insertvalue %struct.LmlVec3d zeroinitializer, double f0x7FEFFFFFFFFFFFFF, 1
  %pair = insertvalue %struct.LmlVec3d %huge, double f0x7FEFFFFFFFFFFFFF, 0
  %a = call double @lml_vec3_len_f64(%struct.LmlVec3d %tiny)
  %b = call double @lml_vec3_len_f64(%struct.LmlVec3d %huge)
  %an = call %struct.LmlVec3d @lml_vec3_normalize_f64(%struct.LmlVec3d %tiny)
  %bn = call %struct.LmlVec3d @lml_vec3_normalize_f64(%struct.LmlVec3d %pair)
  %x = extractvalue %struct.LmlVec3d %an, 0
  %y = extractvalue %struct.LmlVec3d %bn, 1
  %sa = fcmp oeq double %a, f0x0000000000000001
  %sb = fcmp oeq double %b, f0x7FEFFFFFFFFFFFFF
  %ux = fcmp oeq double %x, 1.0
  %lo = fcmp ogt double %y, 0.70703125
  %hi = fcmp olt double %y, 0.7080078125
  %uy = and i1 %lo, %hi
  %lengths = and i1 %sa, %sb
  %units = and i1 %ux, %uy
  %passed = and i1 %lengths, %units
  %rc = zext i1 %passed to i32
  call void @lml_test_record(ptr @t_norm_range, i32 %rc)
  ret void
}

@t_view = private constant [25 x i8] c"linalg/FP64 distant view\00"

; The origin is sqrt(14)*k units ahead. The inverse must place the
; camera back at the original world position, even for large k.
define internal i1 @distant_view(ptr %xf) nounwind memory(argmem: read) {
entry:
  %zp = getelementptr double, ptr %xf, i64 11
  %ip = getelementptr double, ptr %xf, i64 23
  %z = load double, ptr %zp, align 8
  %iy = load double, ptr %ip, align 8
  %lo = fcmp ogt double %z, 37416573.0
  %hi = fcmp olt double %z, 37416575.0
  %depth = and i1 %lo, %hi
  %back = fcmp oeq double %iy, -20000000.0
  %ok = and i1 %depth, %back
  ret i1 %ok
}

define internal void @test_view() nounwind {
entry:
  %xf = alloca [32 x double], align 16
  %p0 = insertvalue %struct.LmlVec3d poison, double 10000000.0, 0
  %p1 = insertvalue %struct.LmlVec3d %p0, double -20000000.0, 1
  %pos = insertvalue %struct.LmlVec3d %p1, double 30000000.0, 2
  %up = insertvalue %struct.LmlVec3d zeroinitializer, double 1.0, 1
  call void @lml_xform_look_at_compensated_f64(%struct.LmlVec3d %pos, %struct.LmlVec3d zeroinitializer, %struct.LmlVec3d %up, ptr %xf)
  %ok = call i1 @distant_view(ptr %xf)
  ; Looking along (1,1,1), the last two products overflow when
  ; summed before the negative first term. The final depth fits.
  call void @lml_xform_look_at_compensated_f64(
      %struct.LmlVec3d { double f0xFFDC000000000000, double f0x7FEC000000000000, double f0x7FEC000000000000 },
      %struct.LmlVec3d { double f0xFFD8000000000000, double f0x7FEE000000000000, double f0x7FEE000000000000 }, %struct.LmlVec3d %up, ptr %xf)
  %zp = getelementptr double, ptr %xf, i64 11
  %depth = load double, ptr %zp, align 8
  %scaled = fdiv double %depth, f0x7FEC000000000000
  %lo = fcmp ogt double %scaled, -0.875
  %hi = fcmp olt double %scaled, -0.859375
  %within = and i1 %lo, %hi
  %all = and i1 %ok, %within
  %rc = zext i1 %all to i32
  call void @lml_test_record(ptr @t_view, i32 %rc)
  ret void
}

@t_invalid_transform = private constant [36 x i8] c"linalg/FP64 invalid axes and scales\00"

define internal i1 @is_identity_pair(ptr %xf) nounwind memory(argmem: read) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %inc, %next ]
  %j = and i64 %i, 15
  %r = urem i64 %j, 5
  %diag = icmp eq i64 %r, 0
  %expect = select i1 %diag, double 1.0, double 0.0
  %p = getelementptr double, ptr %xf, i64 %i
  %actual = load double, ptr %p, align 8
  %eq = fcmp oeq double %expect, %actual
  br i1 %eq, label %next, label %fail
next:
  %inc = add i64 %i, 1
  %more = icmp ult i64 %inc, 32
  br i1 %more, label %loop, label %done
fail:
  ret i1 false
done:
  ret i1 true
}

define internal void @test_invalid_transform() nounwind {
entry:
  %xf = alloca [32 x double], align 16
  %axis = insertvalue %struct.LmlVec3d zeroinitializer, double 1.0, 0
  call void @lml_xform_rotate_deg_f64(double 90.0, %struct.LmlVec3d zeroinitializer, ptr %xf)
  %a = call i1 @is_identity_pair(ptr %xf)
  call void @lml_xform_rotate_deg_f64(double +inf, %struct.LmlVec3d %axis, ptr %xf)
  %b = call i1 @is_identity_pair(ptr %xf)
  call void @lml_xform_scale_f64(double 2.0, double 0.0, double 3.0, ptr %xf)
  %c = call i1 @is_identity_pair(ptr %xf)
  call void @lml_xform_scale_f64(double +inf, double 3.0, double 4.0, ptr %xf)
  %d = call i1 @is_identity_pair(ptr %xf)
  call void @lml_xform_scale_f64(double 1.0, double 2.0, double f0x0000000000000001, ptr %xf)
  %e = call i1 @is_identity_pair(ptr %xf)
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %abcd = and i1 %ab, %cd
  %ok = and i1 %abcd, %e
  %rc = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_invalid_transform, i32 %rc)
  ret void
}

@tag_small_parameter = private constant [35 x i8] c"linalg/Bezier small parameter FP64\00"
@small_parameter_cp = private constant [4 x %struct.LmlVec3d] [
  %struct.LmlVec3d zeroinitializer,
  %struct.LmlVec3d zeroinitializer,
  %struct.LmlVec3d { double 1.0, double 0.0, double 0.0 },
  %struct.LmlVec3d { double 0.0, double f0x7E70000000000000, double f0x0820000000000000 }
], align 8
@near_tie_cp = private constant [4 x %struct.LmlVec3d] [
  %struct.LmlVec3d zeroinitializer,
  %struct.LmlVec3d zeroinitializer,
  %struct.LmlVec3d { double 2.0, double -2.0, double 0.0 },
  %struct.LmlVec3d { double 0.0, double 0.0, double f0x7FD0000000000000 }
], align 8
@curve_extreme = private constant [4 x %struct.LmlVec3d] [
  %struct.LmlVec3d { double f0x0000000000000001, double f0x7FEFFFFFFFFFFFFF, double 0.0 },
  %struct.LmlVec3d { double f0x0000000000000001, double f0xFFEFFFFFFFFFFFFF, double 1.0 },
  %struct.LmlVec3d { double f0x0000000000000001, double f0x7FEFFFFFFFFFFFFF, double f0xFFEFFFFFFFFFFFFF },
  %struct.LmlVec3d { double f0x0000000000000001, double f0xFFEFFFFFFFFFFFFF, double f0x7FEFFFFFFFFFFFFF }
], align 8
@tag_noise = private constant [34 x i8] c"linalg/Perlin lattice period FP64\00"
@tag_curve = private constant [46 x i8] c"linalg/cubic Bezier point and derivative FP64\00"
@tiny_box = private constant %struct.LmlBounds3d { %struct.LmlVec3d { double 0.0, double 0.0, double 0.0 }, %struct.LmlVec3d { double f0x0000000000000001, double 1.0, double 1.0 } }, align 8
@disjoint_box = private constant %struct.LmlBounds3d { %struct.LmlVec3d { double 0.0, double f0x0000000000000001, double 0.0 }, %struct.LmlVec3d { double f0x0000000000000001, double 1.0, double 1.0 } }, align 8
@constant_cp = private constant [4 x %struct.LmlVec3d] [%struct.LmlVec3d { double f0x7FEFFFFFFFFFFFFF, double 0.0, double 0.0 }, %struct.LmlVec3d { double f0x7FEFFFFFFFFFFFFF, double 0.0, double 0.0 }, %struct.LmlVec3d { double f0x7FEFFFFFFFFFFFFF, double 0.0, double 0.0 }, %struct.LmlVec3d { double f0x7FEFFFFFFFFFFFFF, double 0.0, double 0.0 }], align 8
@wide_box = private constant %struct.LmlBounds3d { %struct.LmlVec3d { double f0x7FE0000000000000, double -1.0, double -1.0 }, %struct.LmlVec3d { double f0x7FEFFFFFFFFFFFFF, double 1.0, double 1.0 } }, align 8
@tag_slab = private constant [51 x i8] c"linalg/finite ray interval across wide bounds FP64\00"
@tag_area = private constant [46 x i8] c"linalg/wide and subnormal box dimensions FP64\00"
@tag_cross = private constant [52 x i8] c"linalg/overflow cancellation in cross products FP64\00"

define internal void @test_coordinate_range() nounwind {
entry:
  %deriv = alloca %struct.LmlVec3d, align 8
  %regular = call double @lml_perlin_noise3_f64(double 0.0, double 0.5, double 0.25)
  %large = call double @lml_perlin_noise3_f64(double 1073741824.0, double 0.5, double 0.25)
  %limit = call double @lml_perlin_noise3_f64(double f0xFFEFFFFFFFFFFFFF, double 0.5, double 0.25)
  %nonfinite = call double @lml_perlin_noise3_f64(double +inf, double 0.5, double 0.25)
  %nonzero = fcmp one double %regular, 0.0
  %same = fcmp oeq double %regular, %large
  %same_limit = fcmp oeq double %regular, %limit
  %ignored = fcmp oeq double %nonfinite, 0.0
  %a0 = and i1 %nonzero, %same
  %a1 = and i1 %same_limit, %ignored
  %periodic = and i1 %a0, %a1
  %test_noise = zext i1 %periodic to i32
  call void @lml_test_record(ptr @tag_noise, i32 %test_noise)
  %pt = call %struct.LmlVec3d @lml_eval_cubic_bezier_f64(ptr @curve_extreme, double 0.5, ptr %deriv)
  %x = extractvalue %struct.LmlVec3d %pt, 0
  %y = extractvalue %struct.LmlVec3d %pt, 1
  %dyv = load %struct.LmlVec3d, ptr %deriv, align 8
  %dy = extractvalue %struct.LmlVec3d %dyv, 1
  %start = call %struct.LmlVec3d @lml_eval_cubic_bezier_f64(ptr @curve_extreme, double 0.0, ptr %deriv)
  %dzv = load %struct.LmlVec3d, ptr %deriv, align 8
  %dz = extractvalue %struct.LmlVec3d %dzv, 2
  %constant = fcmp oeq double %x, f0x0000000000000001
  %center = fcmp oeq double %y, 0.0
  %flat = fcmp oeq double %dy, 0.0
  %tangent = fcmp oeq double %dz, 3.0
  %b0 = and i1 %constant, %center
  %b1 = and i1 %flat, %tangent
  %curve = and i1 %b0, %b1
  %high = call %struct.LmlVec3d @lml_eval_cubic_bezier_f64(ptr @constant_cp, double 0.375, ptr null)
  %hx = extractvalue %struct.LmlVec3d %high, 0
  %high_ok = fcmp oeq double %hx, f0x7FEFFFFFFFFFFFFF
  %curves = and i1 %curve, %high_ok
  %test_curve = zext i1 %curves to i32
  call void @lml_test_record(ptr @tag_curve, i32 %test_curve)
  ; 3*(1-t)*t^2*p2 rounds to one minimum-subnormal unit.
  %small_pt = call %struct.LmlVec3d @lml_eval_cubic_bezier_f64(ptr @small_parameter_cp, double f0x1E50000000000000, ptr null)
  %small_x = extractvalue %struct.LmlVec3d %small_pt, 0
  %point_ok = fcmp oeq double %small_x, f0x0000000000000001
  ; p3.y = 2^1000 and t = 2^-600. Squaring t first loses the tangent.
  %power_pt = call %struct.LmlVec3d @lml_eval_cubic_bezier_f64(ptr @small_parameter_cp, double f0x1A70000000000000, ptr %deriv)
  %power_y = extractvalue %struct.LmlVec3d %power_pt, 1
  %power_vec = load %struct.LmlVec3d, ptr %deriv, align 8
  %power_dy = extractvalue %struct.LmlVec3d %power_vec, 1
  %height_ok = fcmp oeq double %power_y, f0x0DF0000000000000
  %slope_ok = fcmp oeq double %power_dy, f0x3388000000000000
  ; The last factor of three raises half a unit to a tie that rounds to two.
  %half_pt = call %struct.LmlVec3d @lml_eval_cubic_bezier_f64(ptr @small_parameter_cp, double f0x3A40000000000000, ptr %deriv)
  %half_vec = load %struct.LmlVec3d, ptr %deriv, align 8
  %half_dz = extractvalue %struct.LmlVec3d %half_vec, 2
  %half_ok = fcmp oeq double %half_dz, f0x0000000000000002
  %pos_ok = and i1 %point_ok, %height_ok
  %slopes_ok = and i1 %slope_ok, %half_ok
  %small_ok = and i1 %pos_ok, %slopes_ok
  ; A factor of (1-t) puts each magnitude just below 1.5 units.
  %tie_pt = call %struct.LmlVec3d @lml_eval_cubic_bezier_f64(ptr @near_tie_cp, double f0x1E50000000000000, ptr null)
  %tie_x = extractvalue %struct.LmlVec3d %tie_pt, 0
  %tie_y = extractvalue %struct.LmlVec3d %tie_pt, 1
  %tie_pos = fcmp oeq double %tie_x, f0x0000000000000001
  %tie_neg = fcmp oeq double %tie_y, f0x8000000000000001
  %tie_ok = and i1 %tie_pos, %tie_neg
  %tiny_values = and i1 %small_ok, %tie_ok
  ; t^2 would be nonzero but lose its fraction before multiplication.
  %frac_pt = call %struct.LmlVec3d @lml_eval_cubic_bezier_f64(ptr @near_tie_cp, double f0x1E64000000000000, ptr %deriv)
  %frac_vec = load %struct.LmlVec3d, ptr %deriv, align 8
  %frac_dz = extractvalue %struct.LmlVec3d %frac_vec, 2
  %frac_ok = fcmp oeq double %frac_dz, f0x3CD2C00000000000
  %combined_ok = and i1 %tiny_values, %frac_ok
  %small_rc = zext i1 %combined_ok to i32
  call void @lml_test_record(ptr @tag_small_parameter, i32 %small_rc)
  %hit = call i32 @lml_bounds3_intersects_ray_f64(ptr @wide_box, %struct.LmlVec3d { double f0xFFE0000000000000, double 0.0, double 0.0 }, %struct.LmlVec3d { double f0x0008000000000000, double +inf, double +inf }, double 3.0, i32 0)
  %cut = call i32 @lml_bounds3_intersects_ray_f64(ptr @wide_box, %struct.LmlVec3d { double f0xFFE0000000000000, double 0.0, double 0.0 }, %struct.LmlVec3d { double f0x0008000000000000, double +inf, double +inf }, double 2.0, i32 0)
  %hit_ok = icmp eq i32 %hit, 1
  %cut_ok = icmp eq i32 %cut, 0
  %rays = and i1 %hit_ok, %cut_ok
  ; Both x exit and y entry can round to zero, with disjoint intervals.
  %inside = call i32 @lml_bounds3_intersects_ray_f64(ptr @tiny_box, %struct.LmlVec3d zeroinitializer, %struct.LmlVec3d { double 0.5, double 1.0, double 1.0 }, double 1.0, i32 0)
  %miss = call i32 @lml_bounds3_intersects_ray_f64(ptr @disjoint_box, %struct.LmlVec3d zeroinitializer, %struct.LmlVec3d { double 0.25, double 0.5, double 1.0 }, double 1.0, i32 0)
  %inside_ok = icmp eq i32 %inside, 1
  %miss_ok = icmp eq i32 %miss, 0
  %small_rays = and i1 %inside_ok, %miss_ok
  %both = and i1 %rays, %small_rays
  %test_slab = zext i1 %both to i32
  call void @lml_test_record(ptr @tag_slab, i32 %test_slab)
  %axis = call i32 @lml_bounds3_longest_axis_f64(%struct.LmlBounds3d { %struct.LmlVec3d { double f0xFFEFFFFFFFFFFFFF, double f0xFFE0000000000000, double 0.0 }, %struct.LmlVec3d { double f0x7FEFFFFFFFFFFFFF, double f0x7FE0000000000000, double 0.0 } })
  %area = call double @lml_bounds3_surface_area_f64(%struct.LmlBounds3d { %struct.LmlVec3d { double f0xFFE0000000000000, double 0.0, double 0.0 }, %struct.LmlVec3d { double f0x7FE0000000000000, double f0x0008000000000000, double 0.0 } })
  %line = call double @lml_bounds3_surface_area_f64(%struct.LmlBounds3d { %struct.LmlVec3d { double f0xFFE0000000000000, double 0.0, double 0.0 }, %struct.LmlVec3d { double f0x7FE0000000000000, double 0.0, double 0.0 } })
  %tiny = call double @lml_bounds3_surface_area_f64(%struct.LmlBounds3d { %struct.LmlVec3d { double 0.0, double 0.0, double 0.0 }, %struct.LmlVec3d { double f0x0000000000000001, double 0.5, double 0.0 } })
  %axis_ok = icmp eq i32 %axis, 0
  %area_ok = fcmp oeq double %area, 4.0
  %line_ok = fcmp oeq double %line, 0.0
  %tiny_ok = fcmp oeq double %tiny, f0x0000000000000001
  %c0 = and i1 %axis_ok, %area_ok
  %c1 = and i1 %line_ok, %tiny_ok
  %bounds = and i1 %c0, %c1
  %test_area = zext i1 %bounds to i32
  call void @lml_test_record(ptr @tag_area, i32 %test_area)
  %cross = call %struct.LmlVec3d @lml_vec3_cross_compensated_f64(%struct.LmlVec3d { double f0x7FEFFFFFFFFFFFFF, double f0x7FEFFFFFFFFFFFFF, double 0.0 }, %struct.LmlVec3d { double 2.0, double 2.0, double 0.0 })
  %cx = extractvalue %struct.LmlVec3d %cross, 2
  %cross_ok = fcmp oeq double %cx, 0.0
  %test_cross = zext i1 %cross_ok to i32
  call void @lml_test_record(ptr @tag_cross, i32 %test_cross)
  ret void
}

@phase_accuracy_tag = private unnamed_addr constant [28 x i8] c"f64/sampling phase accuracy\00", align 1

; Keep the inputs live across LTO so the test exercises target codegen.
@phase_axis = private constant double f0x4009D1FB54442CFA, align 8
@phase_near = private constant double f0xC01347944293AF2E, align 8
@phase_table = private constant double f0xBFD6C00000000016, align 8
@phase_phi = private constant double f0x400C361BEAB148C6, align 8
@phase_draw = private constant %struct.LmlVec2d { double f0x3FE9CC9D0E522415, double f0x3FE1F5BCC7839F92 }, align 8

; The reference values below are finite, nonzero and away from binade
; boundaries. Their adjacent bit patterns are exactly one ULP away.
define internal i1 @phase_within_ulp(double %actual, double %nearest) nounwind memory(none) {
entry:
  %bits = bitcast double %actual to i64
  %ref = bitcast double %nearest to i64
  %diff = sub i64 %bits, %ref
  %biased = add i64 %diff, 1
  %close = icmp ult i64 %biased, 3
  ret i1 %close
}

; MPFR references for the small-angle corrections, both table projections
; and a sphere direction. Either hardware contraction or split operations
; can give the nearer value for a particular angle.
define internal void @test_phase_accuracy() nounwind {
entry:
  %axis_x = load volatile double, ptr @phase_axis, align 8
  %axis = call { double, double } @lml_sampling_sincos_f64(double %axis_x)
  %axis_sin = extractvalue { double, double } %axis, 0
  %axis_ok = call i1 @phase_within_ulp(double %axis_sin, double f0xBFB5F911FD10B371)
  %near_x = load volatile double, ptr @phase_near, align 8
  %near = call { double, double } @lml_sampling_sincos_f64(double %near_x)
  %near_cos = extractvalue { double, double } %near, 1
  %near_ok = call i1 @phase_within_ulp(double %near_cos, double f0x3FBB785FEC88B2CF)
  %table_x = load volatile double, ptr @phase_table, align 8
  %table = call { double, double } @lml_sampling_sincos_f64(double %table_x)
  %table_cos = extractvalue { double, double } %table, 1
  %table_ok = call i1 @phase_within_ulp(double %table_cos, double f0x3FEDFFDD4C4E17BB)
  %phi_x = load volatile double, ptr @phase_phi, align 8
  %phase = call { double, double } @lml_sampling_sincos_f64(double %phi_x)
  %sin = extractvalue { double, double } %phase, 0
  %sin_ok = call i1 @phase_within_ulp(double %sin, double f0xBFD8068BB40CB808)
  %u = load volatile %struct.LmlVec2d, ptr @phase_draw, align 8
  %sample = call %struct.LmlVec3d @lml_sample_uniform_sphere_f64(%struct.LmlVec2d %u)
  %y = extractvalue %struct.LmlVec3d %sample, 1
  %y_ok = call i1 @phase_within_ulp(double %y, double f0xBFD2FE0ADF5D09C3)
  %small = and i1 %axis_ok, %near_ok
  %rotated = and i1 %table_ok, %sin_ok
  %phase_ok = and i1 %small, %rotated
  %ok = and i1 %phase_ok, %y_ok
  %result = zext i1 %ok to i32
  call void @lml_test_record(ptr @phase_accuracy_tag, i32 %result)
  ret void
}

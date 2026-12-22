; tests/test_f64.ll -- Direct contracts and precision tests for all lml-ext FP64 APIs.

%struct.LmlVec2d = type { double, double }
%struct.LmlVec3d = type { double, double, double }
%struct.LmlBounds3d = type { %struct.LmlVec3d, %struct.LmlVec3d }
%struct.LmlFramed = type { %struct.LmlVec3d, %struct.LmlVec3d, %struct.LmlVec3d }
%struct.LmlMat3d = type { [9 x double] }
%struct.LmlMat4d = type { [16 x double] }
%struct.LmlTransformd = type { %struct.LmlMat4d, %struct.LmlMat4d }
%struct.LmlPiecewiseConstant1Dd = type { ptr, ptr, double, double, double, i32 }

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
declare double @lml_img_bilerp_channel_f64(ptr, double, double, i32, i32)
declare { double, double, double } @lml_img_bilerp_rgb_f64(ptr, double, double, i32)
declare { double, double, double } @lml_mipmap_lookup_rgb_f64(ptr, double, double, double, double, double, double)
declare { double, double, double } @lml_mipmap_lookup_ewa_f64(ptr, double, double, double, double, double, double)
declare double @lml_mipmap_lookup_scalar_f64(ptr, double, double, double, double, double, double)
declare double @lml_aces_filmic_fit_f64(double)

; lml-ext/nanovdb FP64
declare %struct.LmlVec3d @lml_nanovdb_world_to_index_point_f64(ptr, %struct.LmlVec3d)
declare %struct.LmlVec3d @lml_nanovdb_world_to_index_vector_f64(ptr, %struct.LmlVec3d)
declare double @lml_nanovdb_sample_trilinear_world_f64(ptr, %struct.LmlVec3d)
declare double @lml_nanovdb_sample_trilinear_index_f64(ptr, %struct.LmlVec3d)
declare double @lml_nanovdb_sample_trilinear_index_with_accessor_f64(ptr, %struct.LmlVec3d)

@lbl_f64_linalg = private unnamed_addr constant [25 x i8] c"f64/linalg_noise_splines\00", align 1
@lbl_f64_samp   = private unnamed_addr constant [23 x i8] c"f64/sampling_sequences\00", align 1
@lbl_f64_misc   = private unnamed_addr constant [24 x i8] c"f64/color_img_nanovdb64\00", align 1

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
  %ang_err = fsub double %ang, 0x3FF921FB54442D18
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
  %hit = call i32 @lml_bounds3_intersects_ray_f64(ptr %bptr, %struct.LmlVec3d { double -1.0, double 1.0, double 1.0 }, %struct.LmlVec3d { double 1.0, double 0x7FF0000000000000, double 0x7FF0000000000000 }, double 10.0, i32 0)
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
  %nrmy = extractvalue %struct.LmlVec3d %nrm, 1
  %ok_nrm = fcmp ogt double %nrmy, 0.9999
  %xb_a = call double @lml_bounds3_surface_area_f64(%struct.LmlBounds3d %xb)
  %ok_xb = fcmp ogt double %xb_a, 51.0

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
  %ok_cc = fcmp oeq double %c0, 1.0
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
  %ok_ch = fcmp oeq double %chz, 1.0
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
  %ok_ex2 = fcmp oeq double %ex2, 0.0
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
  %ok_ri_b53 = fcmp oeq double %ri_b53, 0x3C90000000000000
  %ok_ri_m2 = fcmp oeq double %ri_max2, 0x3FEFFFFFFFFFFFFF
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

define dso_local void @test_f64_all() nounwind {
entry:
  %a = call i1 @check_f64_linalg()
  %ra = zext i1 %a to i32
  call void @lml_test_record(ptr @lbl_f64_linalg, i32 %ra)
  %b = call i1 @check_f64_samp()
  %rb = zext i1 %b to i32
  call void @lml_test_record(ptr @lbl_f64_samp, i32 %rb)
  %c = call i1 @check_f64_misc()
  %rc = zext i1 %c to i32
  call void @lml_test_record(ptr @lbl_f64_misc, i32 %rc)
  ret void
}

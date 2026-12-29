; Sample densities, transforms and color; all checks run without a CRT.

%struct.LmlVec2f = type { float, float }
%struct.LmlVec3f = type { float, float, float }
%struct.LmlFrame = type { %struct.LmlVec3f, %struct.LmlVec3f, %struct.LmlVec3f }
%struct.LmlBounds3f = type { %struct.LmlVec3f, %struct.LmlVec3f }
@weights = private constant [4 x float] [float 1.0, float 3.0, float 3.0, float 9.0]
@first = private constant [2 x i32] [i32 1073741824, i32 2147483648]
declare float @llvm.fabs.f32(float)

define internal i1 @near(float %a, float %b) nounwind memory(none) {
entry:
  %d = fsub float %a, %b
  %e = call float @llvm.fabs.f32(float %d)
  %ok = fcmp olt float %e, 0.0000019073486328125
  ret i1 %ok
}

@label_mis = private unnamed_addr constant [58 x i8] c"sampling/MIS count scaling, symmetry and infinite weights\00"

@label_pdf = private unnamed_addr constant [46 x i8] c"sampling/linear and bilinear mass and inverse\00"

@label_direction = private unnamed_addr constant [45 x i8] c"sampling/directional support and solid angle\00"

@label_sequence = private unnamed_addr constant [58 x i8] c"sampling/PMJ wrap, permutation and Owen prefix separation\00"

@label_vectors = private unnamed_addr constant [64 x i8] c"linalg/frame, face orientation, basis and octahedral round trip\00"

@label_matrices = private unnamed_addr constant [57 x i8] c"linalg/handedness, vector vs point and normal transforms\00"

@label_chromaticity = private unnamed_addr constant [52 x i8] c"color/xy normalization and inverse primary matrices\00"

declare float @lml_balance_heuristic(i32, float, i32, float)
declare float @lml_bilinear_pdf(%struct.LmlVec2f, ptr)
declare %struct.LmlBounds3f @lml_bounds3_union_pt(%struct.LmlBounds3f, %struct.LmlVec3f)
declare i1 @lml_color_chroma_close(float, float)
declare i32 @lml_color_matrices(%struct.LmlVec3f, %struct.LmlVec3f, %struct.LmlVec3f, %struct.LmlVec3f, ptr, ptr)
declare %struct.LmlVec3f @lml_color_xy_to_xyz(float, float)
declare float @lml_cosine_hemisphere_pdf(float)
declare float @lml_diff_of_products_compensated(float, float, float, float)
declare i32 @lml_fast_owen_scramble(i32, i32)
declare %struct.LmlVec3f @lml_frame_from_local(%struct.LmlFrame, %struct.LmlVec3f)
declare %struct.LmlFrame @lml_frame_from_unit_z(%struct.LmlVec3f)
declare %struct.LmlVec3f @lml_frame_to_local(%struct.LmlFrame, %struct.LmlVec3f)
declare %struct.LmlVec2f @lml_get_pmj02bn_sample(ptr, i32, i32)
declare %struct.LmlVec2f @lml_invert_bilinear_sample(%struct.LmlVec2f, ptr)
declare float @lml_invert_linear_sample(float, float, float)
declare float @lml_linear_pdf(float, float, float)
declare void @lml_mat3_identity(ptr)
declare void @lml_mat3_mul(ptr, ptr, ptr)
declare %struct.LmlVec3f @lml_mat3_mul_vec3(ptr, %struct.LmlVec3f)
declare %struct.LmlVec3f @lml_mat4_apply_point(ptr, %struct.LmlVec3f)
declare %struct.LmlVec3f @lml_mat4_apply_vec(ptr, %struct.LmlVec3f)
declare void @lml_mat4_identity(ptr)
declare void @lml_mat4_mul(ptr, ptr, ptr)
declare void @lml_mat4_mul_compensated(ptr, ptr, ptr)
declare i32 @lml_mat4_swaps_handedness(ptr)
declare void @lml_mat4_transpose(ptr, ptr)
declare %struct.LmlVec3f @lml_octahedral_decode(i32)
declare %struct.LmlVec3f @lml_octahedral_decode_f32(i32)
declare i32 @lml_octahedral_encode(%struct.LmlVec3f)
declare i32 @lml_owen_scramble(i32, i32)
declare i32 @lml_permutation_element(i32, i32, i32)
declare float @lml_power_heuristic(i32, float, i32, float)
declare %struct.LmlVec2f @lml_sample_bilinear(%struct.LmlVec2f, ptr)
declare %struct.LmlVec3f @lml_sample_cosine_hemisphere(%struct.LmlVec2f)
declare float @lml_sample_linear(float, float, float)
declare %struct.LmlVec3f @lml_sample_uniform_cone(%struct.LmlVec2f, float)
declare %struct.LmlVec2f @lml_sample_uniform_disk_polar(%struct.LmlVec2f)
declare %struct.LmlVec3f @lml_sample_uniform_hemisphere(%struct.LmlVec2f)
declare %struct.LmlVec3f @lml_sample_uniform_sphere(%struct.LmlVec2f)
declare { float, float } @lml_sampling_sincosf(float)
declare float @lml_sum_of_products_compensated(float, float, float, float)
declare void @lml_test_record(ptr, i32)
declare float @lml_uniform_cone_pdf(float)
declare float @lml_vec3_abs_dot(%struct.LmlVec3f, %struct.LmlVec3f)
declare %struct.LmlVec3f @lml_vec3_add(%struct.LmlVec3f, %struct.LmlVec3f)
declare %struct.LmlVec3f @lml_vec3_cross(%struct.LmlVec3f, %struct.LmlVec3f)
declare float @lml_vec3_dot(%struct.LmlVec3f, %struct.LmlVec3f)
declare %struct.LmlVec3f @lml_vec3_face_forward(%struct.LmlVec3f, %struct.LmlVec3f)
declare float @lml_vec3_len(%struct.LmlVec3f)
declare float @lml_vec3_len_sq(%struct.LmlVec3f)
declare %struct.LmlVec3f @lml_vec3_make(float, float, float)
declare %struct.LmlVec3f @lml_vec3_neg(%struct.LmlVec3f)
declare %struct.LmlVec3f @lml_vec3_scale(%struct.LmlVec3f, float)
declare %struct.LmlVec3f @lml_vec3_sub(%struct.LmlVec3f, %struct.LmlVec3f)
declare %struct.LmlVec3f @lml_xform_apply_normal(ptr, %struct.LmlVec3f)
declare void @lml_xform_identity(ptr)
declare void @lml_xform_look_at(%struct.LmlVec3f, %struct.LmlVec3f, %struct.LmlVec3f, ptr)
declare void @lml_xform_look_at_compensated(%struct.LmlVec3f, %struct.LmlVec3f, %struct.LmlVec3f, ptr)
declare void @lml_xform_mul(ptr, ptr, ptr)
declare void @lml_xform_mul_compensated(ptr, ptr, ptr)
declare void @lml_xform_scale(float, float, float, ptr)
declare void @lml_xform_translate(%struct.LmlVec3f, ptr)

define dso_local void @test_sample_geometry() nounwind {
entry:
  %mis = call i1 @check_mis()
  %rc_mis = zext i1 %mis to i32
  call void @lml_test_record(ptr @label_mis, i32 %rc_mis)
  %pdf = call i1 @check_pdf()
  %rc_pdf = zext i1 %pdf to i32
  call void @lml_test_record(ptr @label_pdf, i32 %rc_pdf)
  %direction = call i1 @check_direction()
  %rc_direction = zext i1 %direction to i32
  call void @lml_test_record(ptr @label_direction, i32 %rc_direction)
  %sequence = call i1 @check_sequence()
  %rc_sequence = zext i1 %sequence to i32
  call void @lml_test_record(ptr @label_sequence, i32 %rc_sequence)
  %vectors = call i1 @check_vectors()
  %rc_vectors = zext i1 %vectors to i32
  call void @lml_test_record(ptr @label_vectors, i32 %rc_vectors)
  %matrices = call i1 @check_matrices()
  %rc_matrices = zext i1 %matrices to i32
  call void @lml_test_record(ptr @label_matrices, i32 %rc_matrices)
  %chromaticity = call i1 @check_chromaticity()
  %rc_chromaticity = zext i1 %chromaticity to i32
  call void @lml_test_record(ptr @label_chromaticity, i32 %rc_chromaticity)
  %white = call i32 @check_white()
  call void @lml_test_record(ptr @label_white, i32 %white)
  ret void
}

define internal i1 @check_mis() nounwind {
entry:
  %a = call float @lml_balance_heuristic(i32 2, float 0.5, i32 1, float 3.0)
  %b = call float @lml_balance_heuristic(i32 1, float 3.0, i32 2, float 0.5)
  %sum = fadd float %a, %b
  %one = fcmp oeq float %sum, 1.0
  %count = fcmp oeq float %a, 0.25
  %none = call float @lml_balance_heuristic(i32 1, float 0.0, i32 1, float 0.0)
  %zero = fcmp oeq float %none, 0.0
  %p = call float @lml_power_heuristic(i32 2, float 1.5, i32 1, float 4.0)
  %p25 = fmul float %p, 25.0
  %power = call i1 @near(float %p25, float 9.0)
  %inf = call float @lml_power_heuristic(i32 1, float +inf, i32 1, float +inf)
  %split = fcmp oeq float %inf, 0.5
  %huge = call float @lml_power_heuristic(i32 2, float f0x7F7FFFFF, i32 2, float f0x7F7FFFFF)
  %finite = fcmp oeq float %huge, 0.5
  %pass1 = and i1 %one, %count
  %pass2 = and i1 %pass1, %zero
  %pass3 = and i1 %pass2, %power
  %pass4 = and i1 %pass3, %split
  %pass5 = and i1 %pass4, %finite
  ; Two adjacent normal powers of two, both near the top of binary32.
  %large = call float @lml_balance_heuristic(i32 1, float f0x7E800000, i32 1, float f0x7F000000)
  %third = fcmp oeq float %large, f0x3EAAAAAB
  %pass6 = and i1 %pass5, %third
  ret i1 %pass6
}

define internal i1 @check_pdf() nounwind {
entry:
  ; For linear densities the trapezoid rule is exact, including each axis
  ; of a bilinear patch. Exercise asymmetric weights at all four corners.
  %a = call float @lml_linear_pdf(float 0.0, float 1.0, float 3.0)
  %b = call float @lml_linear_pdf(float 1.0, float 1.0, float 3.0)
  %sum = fadd float %a, %b
  %mass = fcmp oeq float %sum, 2.0
  %out = call float @lml_linear_pdf(float -0.5, float 1.0, float 3.0)
  %unsupported = fcmp oeq float %out, 0.0
  %x = call float @lml_sample_linear(float 0.375, float 1.0, float 3.0)
  %center = fcmp oeq float %x, 0.5
  %u = call float @lml_invert_linear_sample(float %x, float 1.0, float 3.0)
  %inverse = fcmp oeq float %u, 0.375
  %w00 = call float @lml_bilinear_pdf(%struct.LmlVec2f zeroinitializer, ptr @weights)
  %w01 = call float @lml_bilinear_pdf(%struct.LmlVec2f {float 0.0, float 1.0}, ptr @weights)
  %w10 = call float @lml_bilinear_pdf(%struct.LmlVec2f {float 1.0, float 0.0}, ptr @weights)
  %w11 = call float @lml_bilinear_pdf(%struct.LmlVec2f {float 1.0, float 1.0}, ptr @weights)
  %wa = fadd float %w00, %w01
  %wb = fadd float %w10, %w11
  %all = fadd float %wa, %wb
  %mass2 = fcmp oeq float %all, 4.0
  %high = fcmp oeq float %w11, 2.25
  %p = call %struct.LmlVec2f @lml_sample_bilinear(%struct.LmlVec2f {float 0.375, float 0.125}, ptr @weights)
  %t = call %struct.LmlVec2f @lml_invert_bilinear_sample(%struct.LmlVec2f %p, ptr @weights)
  %tx = extractvalue %struct.LmlVec2f %t, 0
  %ty = extractvalue %struct.LmlVec2f %t, 1
  %ix = call i1 @near(float %tx, float 0.375)
  %iy = call i1 @near(float %ty, float 0.125)
  %pass1 = and i1 %mass, %unsupported
  %pass2 = and i1 %pass1, %center
  %pass3 = and i1 %pass2, %inverse
  %pass4 = and i1 %pass3, %mass2
  %pass5 = and i1 %pass4, %high
  %pass6 = and i1 %pass5, %ix
  %pass7 = and i1 %pass6, %iy
  ret i1 %pass7
}

define internal i1 @check_direction() nounwind {
entry:
  %u = insertvalue %struct.LmlVec2f zeroinitializer, float 0.25, 0
  %disc = call %struct.LmlVec2f @lml_sample_uniform_disk_polar(%struct.LmlVec2f %u)
  %r = extractvalue %struct.LmlVec2f %disc, 0
  %radius = fcmp oeq float %r, 0.5
  %sphere = call %struct.LmlVec3f @lml_sample_uniform_sphere(%struct.LmlVec2f %u)
  %hemisphere = call %struct.LmlVec3f @lml_sample_uniform_hemisphere(%struct.LmlVec2f %u)
  %cosine = call %struct.LmlVec3f @lml_sample_cosine_hemisphere(%struct.LmlVec2f {float 0.5, float 0.5})
  %cone = call %struct.LmlVec3f @lml_sample_uniform_cone(%struct.LmlVec2f %u, float 0.5)
  %sz = extractvalue %struct.LmlVec3f %sphere, 2
  %hz = extractvalue %struct.LmlVec3f %hemisphere, 2
  %nz = extractvalue %struct.LmlVec3f %cosine, 2
  %cz = extractvalue %struct.LmlVec3f %cone, 2
  %a = fcmp oeq float %sz, 0.5
  %b = fcmp oeq float %hz, 0.25
  %c = fcmp oeq float %nz, 1.0
  %d = fcmp oeq float %cz, 0.875
  %pdf = call float @lml_cosine_hemisphere_pdf(float %nz)
  %edge = call float @lml_cosine_hemisphere_pdf(float 0.0)
  %zero = fcmp oeq float %edge, 0.0
  %cone_pdf = call float @lml_uniform_cone_pdf(float 0.5)
  %solid = fmul float %cone_pdf, f0x40490FDB
  %unit = call i1 @near(float %solid, float 1.0)
  %norm = call i1 @near(float %pdf, float %cone_pdf)
  %angle = call {float, float} @lml_sampling_sincosf(float 0.0)
  %cos = extractvalue {float, float} %angle, 1
  %axis = fcmp oeq float %cos, 1.0
  %pass1 = and i1 %radius, %a
  %pass2 = and i1 %pass1, %b
  %pass3 = and i1 %pass2, %c
  %pass4 = and i1 %pass3, %d
  %pass5 = and i1 %pass4, %zero
  %pass6 = and i1 %pass5, %unit
  %pass7 = and i1 %pass6, %norm
  ; CPU azimuths spanning the half-turn and fourth quadrant.
  %az0 = call {float, float} @lml_sampling_sincosf(float f0x4000ADFD)
  %as0 = extractvalue {float, float} %az0, 0
  %ac0 = extractvalue {float, float} %az0, 1
  %ps0 = fcmp oeq float %as0, f0x3F67A2BE
  %pc0 = fcmp oeq float %ac0, f0xBED9FFC1
  %pa0 = and i1 %ps0, %pc0
  %okaz0 = and i1 %pa0, %axis
  %az1 = call {float, float} @lml_sampling_sincosf(float f0x406231D6)
  %as1 = extractvalue {float, float} %az1, 0
  %ac1 = extractvalue {float, float} %az1, 1
  %ps1 = fcmp oeq float %as1, f0xBEC3EF15
  %pc1 = fcmp oeq float %ac1, f0xBF6C835E
  %pa1 = and i1 %ps1, %pc1
  %okaz1 = and i1 %pa1, %okaz0
  %az2 = call {float, float} @lml_sampling_sincosf(float f0x4090C3BD)
  %as2 = extractvalue {float, float} %az2, 0
  %ac2 = extractvalue {float, float} %az2, 1
  %ps2 = fcmp oeq float %as2, f0xBF7B772F
  %pc2 = fcmp oeq float %ac2, f0xBE3FE0C8
  %pa2 = and i1 %ps2, %pc2
  %okaz2 = and i1 %pa2, %okaz1
  %az3 = call {float, float} @lml_sampling_sincosf(float f0x40BBE473)
  %as3 = extractvalue {float, float} %az3, 0
  %ac3 = extractvalue {float, float} %az3, 1
  %ps3 = fcmp oeq float %as3, f0xBECCD098
  %pc3 = fcmp oeq float %ac3, f0x3F6A9FE8
  %pa3 = and i1 %ps3, %pc3
  %okaz3 = and i1 %pa3, %okaz2
  ; A spherical triangle can sample a partial angle sum between 2pi and 3pi.
  %az4 = call {float, float} @lml_sampling_sincosf(float f0x40C90FDC)
  %as4 = extractvalue {float, float} %az4, 0
  %ac4 = extractvalue {float, float} %az4, 1
  %ps4 = fcmp oeq float %as4, f0x352EEF4C
  %pc4 = fcmp oeq float %ac4, f0x3F800000
  %pa4 = and i1 %ps4, %pc4
  %okaz4 = and i1 %pa4, %okaz3
  %az5 = call {float, float} @lml_sampling_sincosf(float f0x40D1581D)
  %as5 = extractvalue {float, float} %az5, 0
  %ac5 = extractvalue {float, float} %az5, 1
  %ps5 = fcmp oeq float %as5, f0x3E830AA9
  %pc5 = fcmp oeq float %ac5, f0x3F777929
  %pa5 = and i1 %ps5, %pc5
  %okaz5 = and i1 %pa5, %okaz4
  %az6 = call {float, float} @lml_sampling_sincosf(float f0x4116CBE4)
  %as6 = extractvalue {float, float} %az6, 0
  %ac6 = extractvalue {float, float} %az6, 1
  %ps6 = fcmp oeq float %as6, f0xB2CCDE2E
  %pc6 = fcmp oeq float %ac6, f0xBF800000
  %pa6 = and i1 %ps6, %pc6
  %okaz6 = and i1 %pa6, %okaz5
  %pass8 = and i1 %pass7, %okaz6
  ; A rim sample can have positive density after FP32 rounding. Check both sides.
  %ra = call %struct.LmlVec3f @lml_sample_cosine_hemisphere(%struct.LmlVec2f {float 0.0068359375, float 0.0})
  %rb = call %struct.LmlVec3f @lml_sample_cosine_hemisphere(%struct.LmlVec2f {float 0.0556640625, float 0.0})
  %rc = call %struct.LmlVec3f @lml_sample_cosine_hemisphere(%struct.LmlVec2f {float 0.1650390625, float 0.0})
  %za = extractvalue %struct.LmlVec3f %ra, 2
  %zb = extractvalue %struct.LmlVec3f %rb, 2
  %zc = extractvalue %struct.LmlVec3f %rc, 2
  %pa = call float @lml_cosine_hemisphere_pdf(float %za)
  %pb = call float @lml_cosine_hemisphere_pdf(float %zb)
  %ok1 = fcmp ogt float %pa, 0.0
  %ok2 = fcmp oeq float %pb, 0.0
  %rim_cx = extractvalue %struct.LmlVec3f %rc, 0
  %disk_angle = fcmp oeq float %rim_cx, f0xBF0090FE
  %rim_az = fcmp oeq float %za, 0.000244140625
  %rim_cz = fcmp oeq float %zc, 0.0
  %rim_sides = and i1 %rim_az, %rim_cz
  %ok3 = and i1 %disk_angle, %rim_sides
  %ok4 = and i1 %ok1, %ok2
  %rim = and i1 %ok3, %ok4
  %valid = and i1 %rim, %pass8
  ret i1 %valid
}

define internal i1 @check_sequence() nounwind {
entry:
  ; Both indices wrap to zero, so only the first pair is read.
  %pmj = call %struct.LmlVec2f @lml_get_pmj02bn_sample(ptr @first, i32 5, i32 65536)
  %x = extractvalue %struct.LmlVec2f %pmj, 0
  %y = extractvalue %struct.LmlVec2f %pmj, 1
  %xok = fcmp oeq float %x, 0.25
  %yok = fcmp oeq float %y, 0.5
  %o = call i32 @lml_owen_scramble(i32 0, i32 7)
  %p = call i32 @lml_owen_scramble(i32 -2147483648, i32 7)
  %f = call i32 @lml_fast_owen_scramble(i32 0, i32 7)
  %g = call i32 @lml_fast_owen_scramble(i32 -2147483648, i32 7)
  %bits = xor i32 %o, %p
  %fast = xor i32 %f, %g
  %prefix = and i32 %bits, %fast
  %separate = icmp slt i32 %prefix, 0
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %loop ]
  %old = phi i32 [ 0, %entry ], [ %mask, %loop ]
  %value = call i32 @lml_permutation_element(i32 %i, i32 13, i32 7931)
  %within = icmp ult i32 %value, 13
  %shift = select i1 %within, i32 %value, i32 13
  %bit = shl i32 1, %shift
  %mask = or i32 %old, %bit
  %next = add i32 %i, 1
  %more = icmp ult i32 %next, 13
  br i1 %more, label %loop, label %end
end:
  %full = icmp eq i32 %mask, 8191
  %pass1 = and i1 %xok, %yok
  %pass2 = and i1 %pass1, %separate
  %pass3 = and i1 %pass2, %full
  ret i1 %pass3
}

define internal i1 @check_vectors() nounwind {
entry:
  %x = call %struct.LmlVec3f @lml_vec3_make(float 1.0, float 0.0, float 0.0)
  %y = call %struct.LmlVec3f @lml_vec3_make(float 0.0, float 1.0, float 0.0)
  %z = call %struct.LmlVec3f @lml_vec3_cross(%struct.LmlVec3f %x, %struct.LmlVec3f %y)
  %n = call %struct.LmlVec3f @lml_vec3_neg(%struct.LmlVec3f %z)
  %abs = call float @lml_vec3_abs_dot(%struct.LmlVec3f %z, %struct.LmlVec3f %n)
  %one = fcmp oeq float %abs, 1.0
  %ff = call %struct.LmlVec3f @lml_vec3_face_forward(%struct.LmlVec3f %n, %struct.LmlVec3f %z)
  %dot = call float @lml_vec3_dot(%struct.LmlVec3f %z, %struct.LmlVec3f %ff)
  %oriented = fcmp oeq float %dot, 1.0
  %three = call %struct.LmlVec3f @lml_vec3_scale(%struct.LmlVec3f %y, float 3.0)
  %four = call %struct.LmlVec3f @lml_vec3_scale(%struct.LmlVec3f %x, float 4.0)
  %p = call %struct.LmlVec3f @lml_vec3_add(%struct.LmlVec3f %three, %struct.LmlVec3f %four)
  %len = call float @lml_vec3_len(%struct.LmlVec3f %p)
  %five = fcmp oeq float %len, 5.0
  %fr = call %struct.LmlFrame @lml_frame_from_unit_z(%struct.LmlVec3f %x)
  %local = call %struct.LmlVec3f @lml_frame_to_local(%struct.LmlFrame %fr, %struct.LmlVec3f %p)
  %world = call %struct.LmlVec3f @lml_frame_from_local(%struct.LmlFrame %fr, %struct.LmlVec3f %local)
  %delta = call %struct.LmlVec3f @lml_vec3_sub(%struct.LmlVec3f %p, %struct.LmlVec3f %world)
  %error = call float @lml_vec3_len_sq(%struct.LmlVec3f %delta)
  %roundtrip = fcmp oeq float %error, 0.0
  %packed = call i32 @lml_octahedral_encode(%struct.LmlVec3f %z)
  %normal = call %struct.LmlVec3f @lml_octahedral_decode(i32 %packed)
  %f32 = call %struct.LmlVec3f @lml_octahedral_decode_f32(i32 %packed)
  %a = extractvalue %struct.LmlVec3f %normal, 2
  %b = extractvalue %struct.LmlVec3f %f32, 2
  %aa = call i1 @near(float %a, float 1.0)
  %bb = call i1 @near(float %b, float 1.0)
  %box = call %struct.LmlBounds3f @lml_bounds3_union_pt(%struct.LmlBounds3f zeroinitializer, %struct.LmlVec3f %p)
  %right = extractvalue %struct.LmlBounds3f %box, 1, 0
  %bound = fcmp oeq float %right, 4.0
  %pass1 = and i1 %one, %oriented
  %pass2 = and i1 %pass1, %five
  %pass3 = and i1 %pass2, %roundtrip
  %pass4 = and i1 %pass3, %aa
  %pass5 = and i1 %pass4, %bb
  %pass6 = and i1 %pass5, %bound
  ret i1 %pass6
}

define internal i1 @check_matrices() nounwind {
entry:
  %a = alloca [32 x float], align 16
  %b = alloca [32 x float], align 16
  %ab = alloca [32 x float], align 16
  %comp = alloca [32 x float], align 16
  %x = call %struct.LmlVec3f @lml_vec3_make(float 1.0, float 0.0, float 0.0)
  call void @lml_xform_translate(%struct.LmlVec3f %x, ptr %a)
  call void @lml_xform_scale(float -2.0, float 4.0, float 1.0, ptr %b)
  call void @lml_xform_mul(ptr %a, ptr %b, ptr %ab)
  call void @lml_xform_mul_compensated(ptr %a, ptr %b, ptr %comp)
  %flip = call i32 @lml_mat4_swaps_handedness(ptr %ab)
  %odd = icmp eq i32 %flip, 1
  %point = call %struct.LmlVec3f @lml_mat4_apply_point(ptr %ab, %struct.LmlVec3f %x)
  %vec = call %struct.LmlVec3f @lml_mat4_apply_vec(ptr %comp, %struct.LmlVec3f %x)
  %normal = call %struct.LmlVec3f @lml_xform_apply_normal(ptr %comp, %struct.LmlVec3f %x)
  %p = extractvalue %struct.LmlVec3f %point, 0
  %d = extractvalue %struct.LmlVec3f %vec, 0
  %n = extractvalue %struct.LmlVec3f %normal, 0
  %trans = fcmp oeq float %p, -1.0
  %linear = fcmp oeq float %d, -2.0
  %inverse = fcmp oeq float %n, -0.5
  call void @lml_xform_identity(ptr %a)
  call void @lml_mat4_identity(ptr %b)
  call void @lml_mat4_mul(ptr %ab, ptr %b, ptr %comp)
  call void @lml_mat4_transpose(ptr %comp, ptr %b)
  call void @lml_mat4_mul_compensated(ptr %a, ptr %b, ptr %ab)
  %last = getelementptr float, ptr %ab, i32 12
  %entry30 = load float, ptr %last, align 4
  %transpose = fcmp oeq float %entry30, 1.0
  %up = call %struct.LmlVec3f @lml_vec3_make(float 0.0, float 1.0, float 0.0)
  %look = call %struct.LmlVec3f @lml_vec3_make(float 0.0, float 0.0, float 1.0)
  call void @lml_xform_look_at(%struct.LmlVec3f zeroinitializer, %struct.LmlVec3f %look, %struct.LmlVec3f %up, ptr %a)
  call void @lml_xform_look_at_compensated(%struct.LmlVec3f zeroinitializer, %struct.LmlVec3f %look, %struct.LmlVec3f %up, ptr %b)
  %ax = load float, ptr %a, align 16
  %bx = load float, ptr %b, align 16
  %aok = fcmp oeq float %ax, 1.0
  %bok = fcmp oeq float %bx, 1.0
  ; Products differ by one, below the spacing of the larger rounded term.
  %sum = call float @lml_sum_of_products_compensated(float 4097.0, float 4097.0, float -4096.0, float 4098.0)
  %diff = call float @lml_diff_of_products_compensated(float 4097.0, float 4097.0, float 4096.0, float 4098.0)
  %addition = fcmp oeq float %sum, 1.0
  %subtraction = fcmp oeq float %diff, 1.0
  %pass1 = and i1 %odd, %trans
  %pass2 = and i1 %pass1, %linear
  %pass3 = and i1 %pass2, %inverse
  %pass4 = and i1 %pass3, %transpose
  %pass5 = and i1 %pass4, %aok
  %pass6 = and i1 %pass5, %bok
  %pass7 = and i1 %pass6, %addition
  %pass8 = and i1 %pass7, %subtraction
  ret i1 %pass8
}

define internal i1 @check_chromaticity() nounwind {
entry:
  %a = alloca [9 x float], align 16
  %b = alloca [9 x float], align 16
  %c = alloca [9 x float], align 16
  %d = alloca [9 x float], align 16
  %w = call %struct.LmlVec3f @lml_color_xy_to_xyz(float 0.25, float 0.5)
  %z = extractvalue %struct.LmlVec3f %w, 2
  %xyz = call i1 @lml_color_chroma_close(float %z, float 0.5)
  %ok = call i32 @lml_color_matrices(%struct.LmlVec3f {float 1.0, float 0.0, float 0.0}, %struct.LmlVec3f {float 0.0, float 1.0, float 0.0}, %struct.LmlVec3f {float 0.0, float 0.0, float 1.0}, %struct.LmlVec3f %w, ptr %a, ptr %b)
  %valid = icmp eq i32 %ok, 1
  call void @lml_mat3_mul(ptr %a, ptr %b, ptr %c)
  call void @lml_mat3_identity(ptr %d)
  %computed = call %struct.LmlVec3f @lml_mat3_mul_vec3(ptr %c, %struct.LmlVec3f %w)
  %expected = call %struct.LmlVec3f @lml_mat3_mul_vec3(ptr %d, %struct.LmlVec3f %w)
  %delta = call %struct.LmlVec3f @lml_vec3_sub(%struct.LmlVec3f %computed, %struct.LmlVec3f %expected)
  %err = call float @lml_vec3_len_sq(%struct.LmlVec3f %delta)
  %roundtrip = fcmp oeq float %err, 0.0
  %pass1 = and i1 %xyz, %valid
  %pass2 = and i1 %pass1, %roundtrip
  ret i1 %pass2
}

%struct.LmlVec3d = type { double, double, double }
declare i32 @lml_color_init(ptr, ptr)
declare i32 @lml_color_matrices_f64(%struct.LmlVec3d, %struct.LmlVec3d, %struct.LmlVec3d, %struct.LmlVec3d, ptr, ptr)
@label_white = private unnamed_addr constant [41 x i8] c"color/singular white and adjacent values\00"

; W is exactly the midpoint of R and G in xy. Conversion to unit-Y XYZ
; rounds one coordinate, so check degeneracy before dividing by y.
@edge_xy = private constant [8 x float] [
  float 0.125, float 0.125, float 0.125, float 0.25,
  float 0.25, float 0.125, float 0.125, float 0.1875
]

define internal i32 @check_white() nounwind {
entry:
  %cs = alloca [26 x float], align 4
  %m = alloca [9 x double], align 8
  %inv = alloca [9 x double], align 8
  store float 42.0, ptr %cs, align 4
  %xy = call i32 @lml_color_init(ptr @edge_xy, ptr %cs)
  %first = load float, ptr %cs, align 4
  %unchanged = fcmp oeq float %first, 42.0
  ; In FP32 W = R + G gives the blue primary zero weight.
  ; Moving only W.x by one ULP must still allow an invertible matrix.
  %f0 = call i32 @lml_color_matrices(
    %struct.LmlVec3f { float 3.0, float 2.0, float 2.0 },
    %struct.LmlVec3f { float 2.0, float 3.0, float 0.0 },
    %struct.LmlVec3f { float 2.0, float 0.0, float 0.0 },
    %struct.LmlVec3f { float 5.0, float 5.0, float 2.0 },
    ptr %m, ptr %inv)
  %f1 = call i32 @lml_color_matrices(
    %struct.LmlVec3f { float 3.0, float 2.0, float 2.0 },
    %struct.LmlVec3f { float 2.0, float 3.0, float 0.0 },
    %struct.LmlVec3f { float 2.0, float 0.0, float 0.0 },
    %struct.LmlVec3f { float f0x40A00001, float 5.0, float 2.0 },
    ptr %m, ptr %inv)
  ; For FP64, u = 2^-30, R = (2, 3+u, 2), G = (2, 1, 1+u). The
  ; minors for W = 2R + 3G contain u^2, below double precision here.
  %d0 = call i32 @lml_color_matrices_f64(
    %struct.LmlVec3d { double 2.0, double f0x4008000000200000, double 2.0 },
    %struct.LmlVec3d { double 2.0, double 1.0, double f0x3FF0000000400000 },
    %struct.LmlVec3d { double 1.0, double 0.0, double 0.0 },
    %struct.LmlVec3d { double 10.0, double f0x4022000000100000, double f0x401C000000300000 },
    ptr %m, ptr %inv)
  %d1 = call i32 @lml_color_matrices_f64(
    %struct.LmlVec3d { double 2.0, double f0x4008000000200000, double 2.0 },
    %struct.LmlVec3d { double 2.0, double 1.0, double f0x3FF0000000400000 },
    %struct.LmlVec3d { double 1.0, double 0.0, double 0.0 },
    %struct.LmlVec3d { double f0x4024000000000001, double f0x4022000000100000, double f0x401C000000300000 },
    ptr %m, ptr %inv)
  %bad0 = or i32 %f0, %d0
  %bad = or i32 %bad0, %xy
  %rejected = icmp eq i32 %bad, 0
  %good = and i32 %f1, %d1
  %ok = and i1 %rejected, %unchanged
  %result = select i1 %ok, i32 %good, i32 0
  ret i32 %result
}

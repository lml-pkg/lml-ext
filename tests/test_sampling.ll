declare void @lml_test_record(ptr, i32)

@t_distributions = private unnamed_addr constant [48 x i8] c"sampling/inverse CDF, disk and exponential tail\00", align 1
@t_sequences = private unnamed_addr constant [44 x i8] c"sampling/radical inverse, Halton and Morton\00", align 1
@t_sobol = private unnamed_addr constant [33 x i8] c"sampling/SIMD vs scalar FastOwen\00", align 1

define dso_local void @test_sampling_all() nounwind {
entry:
  call void @test_sampling_poles()
  call void @test_min_samples()
  call void @test_scale_boundaries()
  call void @test_conditional_rows()
  call void @test_exp_rounding()
  call void @test_prepared_float()
  call void @test_prepared_double()
  call void @test_pc_range_float()
  call void @test_pc_range_double()
  call void @test_subnormal_pdf()
  call void @test_weight_ranges()
  %distributions = call i32 @test_distributions()
  call void @lml_test_record(ptr @t_distributions, i32 %distributions)
  %sequences = call i32 @test_sequences()
  call void @lml_test_record(ptr @t_sequences, i32 %sequences)
  %sampling_f32 = call i32 @test_sampling_f32()
  call void @lml_test_record(ptr @t_sampling_f32, i32 %sampling_f32)
  %units = call i32 @test_sample_units()
  call void @lml_test_record(ptr @t_sample_units, i32 %units)
  %sobol = call i32 @test_sobol()
  call void @lml_test_record(ptr @t_sobol, i32 %sobol)
  ret void
}

%struct.LmlVec2f = type { float, float }
@weights = private constant [2 x float] [float 0.0, float -2.0]
@dirs = private global [53248 x i32] zeroinitializer, align 4
@reverse = private global [53248 x i32] zeroinitializer, align 32
@seeds = private global [1024 x i32] zeroinitializer, align 32

declare i32 @lml_pc1d_init(ptr, ptr, i32, float, float)
declare float @lml_pc1d_sample(ptr, float, ptr, ptr)
declare void @lml_pc1d_free(ptr)
declare float @lml_sample_exponential(float, float)
declare %struct.LmlVec2f @lml_sample_uniform_disk_concentric(%struct.LmlVec2f)
declare float @lml_radical_inverse_indexed(i32, i64)
declare float @lml_radical_inverse_with_base_f32(i64, i64, float, i64) nounwind memory(none)
declare void @lml_halton_lut_init() nounwind
declare float @lml_halton_scrambled_radical_inverse_preinitialized(i32, i64, i32) nounwind
declare float @lml_halton_scrambled_radical_inverse(i32, i64, i32)
declare double @lml_halton_scrambled_radical_inverse_f64(i32, i64, i32)
declare i64 @lml_encode_morton2(i32, i32)
declare float @lml_sobol_sample(ptr, i64, i32, i32, i32)
declare void @lml_sobol_prepare8(ptr, ptr, ptr)
declare <8 x float> @lml_sobol_sample_prepared_block8(ptr, i64, i32, <8 x i32>, i32)

@t_sample_units = private unnamed_addr constant [46 x i8] c"sampling/inverse rate, barycentrics and unorm\00"

%struct.LmlVec3f = type { float, float, float }
declare float @lml_sample_exponential_with_inv_rate(float, float)
declare %struct.LmlVec3f @lml_sample_uniform_triangle_barycentric(%struct.LmlVec2f)
declare i16 @lml_bluenoise_texel_u16(ptr, i32, i32, i32)
declare float @lml_bluenoise_unorm_f32(ptr, i32, i32, i32)
declare float @lml_owen_scrambled_radical_inverse_indexed(i32, i64, i32)

; All three texture indices wrap to zero. Raw 0xffff is unsigned, not -1.0.
@blue_first = private constant i16 -1, align 2

define internal i32 @test_sample_units() nounwind {
entry:
  %e = call float @lml_sample_exponential(float 0.5, float 4.0)
  %inv = call float @lml_sample_exponential_with_inv_rate(float 0.5, float 0.25)
  %same = fcmp oeq float %inv, %e
  %tri = call %struct.LmlVec3f @lml_sample_uniform_triangle_barycentric(%struct.LmlVec2f {float 0.25, float 0.75})
  %a = extractvalue %struct.LmlVec3f %tri, 0
  %b = extractvalue %struct.LmlVec3f %tri, 1
  %c = extractvalue %struct.LmlVec3f %tri, 2
  %aok = fcmp oeq float %a, 0.125
  %bok = fcmp oeq float %b, 0.625
  %cok = fcmp oeq float %c, 0.25
  %ab = and i1 %aok, %bok
  %abc = and i1 %ab, %cok
  %word = call i16 @lml_bluenoise_texel_u16(ptr @blue_first, i32 48, i32 128, i32 128)
  %full = call float @lml_bluenoise_unorm_f32(ptr @blue_first, i32 48, i32 128, i32 128)
  %raw = icmp eq i16 %word, -1
  %norm = fcmp oeq float %full, 1.0
  %blue = and i1 %norm, %raw
  %first = call float @lml_owen_scrambled_radical_inverse_indexed(i32 1, i64 31, i32 17)
  %wrap = call float @lml_owen_scrambled_radical_inverse_indexed(i32 1001, i64 31, i32 17)
  %match = fcmp oeq float %first, %wrap
  %discrete = and i1 %match, %blue
  %cont = and i1 %same, %abc
  %ok = and i1 %discrete, %cont
  %rc = zext i1 %ok to i32
  ret i32 %rc
}

; The CPU density uses a rounded FP32 log before division. Check all bits.
@exp_round = private unnamed_addr constant [30 x i8] c"sampling/exponential_rounding\00", align 1

define internal void @test_exp_rounding() nounwind {
entry:
  %d0 = call float @lml_sample_exponential(float f0x34000000, float 1.0)
  %p0 = fcmp oeq float %d0, f0x34000000
  %d1 = call float @lml_sample_exponential(float f0x3E61D4E0, float 1.0)
  %p1 = fcmp oeq float %d1, f0x3E7F21BD
  %d2 = call float @lml_sample_exponential(float f0x3EE39B10, float 1.0)
  %p2 = fcmp oeq float %d2, f0x3F1684BF
  %d3 = call float @lml_sample_exponential(float f0x3F2A42FF, float 1.0)
  %p3 = fcmp oeq float %d3, f0x3F8C0431
  %a = and i1 %p0, %p1
  %b = and i1 %p2, %p3
  %all = and i1 %a, %b
  %pass = zext i1 %all to i32
  call void @lml_test_record(ptr @exp_round, i32 %pass)
  ret void
}

define internal i32 @test_distributions() nounwind {
entry:
  %pc = alloca [4 x i64], align 8
  %pdf = alloca float, align 4
  %off = alloca i32, align 4
  %rc = call i32 @lml_pc1d_init(ptr %pc, ptr @weights, i32 2, float 0.0, float 1.0)
  %ok = icmp eq i32 %rc, 1
  br i1 %ok, label %draw, label %fail
draw:
  %v = call float @lml_pc1d_sample(ptr %pc, float 0.5, ptr %pdf, ptr %off)
  %p = load float, ptr %pdf, align 4
  %o = load i32, ptr %off, align 4
  call void @lml_pc1d_free(ptr %pc)
  %a = fcmp oeq float %v, 0.75
  %b = fcmp oeq float %p, 2.0
  %c = icmp eq i32 %o, 1
  %e = call float @lml_sample_exponential(float f0x3F7FFFFF, float 1.0)
  %d = fcmp ogt float %e, 16.0
  %f = fcmp olt float %e, 17.0
  %center = call %struct.LmlVec2f @lml_sample_uniform_disk_concentric(%struct.LmlVec2f {float 0.5, float 0.5})
  %x = extractvalue %struct.LmlVec2f %center, 0
  %g = fcmp oeq float %x, 0.0
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %fg = and i1 %f, %g
  %t = and i1 %ab, %cd
  %pass = and i1 %t, %fg
  %res = zext i1 %pass to i32
  ret i32 %res
fail:
  ret i32 0
}

define internal i32 @test_sequences() nounwind {
entry:
  %r = call float @lml_radical_inverse_indexed(i32 0, i64 3)
  %h = call float @lml_halton_scrambled_radical_inverse(i32 3, i64 1111, i32 0)
  call void @lml_halton_lut_init()
  %prepared = call float @lml_halton_scrambled_radical_inverse_preinitialized(i32 3, i64 1111, i32 0)
  %lut_ok = fcmp oeq float %prepared, %h
  ; Literal base 2, not prime index 2: reverse 11 (binary) to 0.75.
  %base2 = call float @lml_radical_inverse_with_base_f32(i64 2, i64 9223372036854775805, float 0.5, i64 3)
  %base_ok = fcmp oeq float %base2, 0.75
  %direct = and i1 %base_ok, %lut_ok
  %m = call i64 @lml_encode_morton2(i32 2, i32 1)
  %a = fcmp oeq float %r, 0.75
  %b = fcmp oge float %h, 0.0
  %c = fcmp olt float %h, 1.0
  %d = icmp eq i64 %m, 6
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %range_and_morton = and i1 %ab, %cd
  ; A nonzero seed uses the per-digit path in both precisions.
  %fp = call float @lml_halton_scrambled_radical_inverse(i32 1, i64 -1, i32 7)
  %dp = call double @lml_halton_scrambled_radical_inverse_f64(i32 1, i64 -1, i32 7)
  %ok32 = fcmp oeq float %fp, f0x3F420E30
  %ok64 = fcmp oeq double %dp, f0x3FE841C52240B876
  %seeded = and i1 %ok32, %ok64
  %base = and i1 %range_and_morton, %direct
  %pass = and i1 %base, %seeded
  %res = zext i1 %pass to i32
  ret i32 %res
}

declare double @lml_sobol_sample_f64(ptr, i64, i32, i32, i32)
declare <8 x double> @lml_sobol_sample_prepared_block8_f64(ptr, i64, i32, <8 x i32>, i32)

define internal i32 @test_sobol() nounwind {
entry:
  ; Dimension 10, bit 51: exercise the last column of a nonzero block.
  %cell = getelementptr i32, ptr @dirs, i64 571
  store i32 -2147483648, ptr %cell, align 4
  call void @lml_sobol_prepare8(ptr @dirs, ptr @reverse, ptr @seeds)
  %seed = insertelement <8 x i32> zeroinitializer, i32 31, i32 2
  %raw = call <8 x float> @lml_sobol_sample_prepared_block8(ptr @reverse, i64 2251799813685248, i32 1, <8 x i32> %seed, i32 0)
  %scr = call <8 x float> @lml_sobol_sample_prepared_block8(ptr @reverse, i64 2251799813685248, i32 1, <8 x i32> %seed, i32 1)
  %v = call float @lml_sobol_sample(ptr @dirs, i64 2251799813685248, i32 10, i32 31, i32 2)
  %x = extractelement <8 x float> %raw, i32 2
  %y = extractelement <8 x float> %scr, i32 2
  %a = fcmp oeq float %x, 0.5
  %b = fcmp oeq float %y, %v
  ; Check the low bits lost in FP32 against a fixed pre-refactor word.
  %sv = call <8 x double> @lml_sobol_sample_prepared_block8_f64(ptr @reverse, i64 2251799813685248, i32 1, <8 x i32> %seed, i32 1)
  %sd = extractelement <8 x double> %sv, i32 2
  %vd = call double @lml_sobol_sample_f64(ptr @dirs, i64 2251799813685248, i32 10, i32 31, i32 2)
  %c = fcmp oeq double %vd, f0x3FDCCBF3EB000000
  %d = fcmp oeq double %sd, %vd
  %e = fcmp oeq float %y, f0x3EE65F9F
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %abcd = and i1 %ab, %cd
  %pass = and i1 %abcd, %e
  %res = zext i1 %pass to i32
  ret i32 %res
}

@t_sampling_f32 = private unnamed_addr constant [38 x i8] c"sampling/FP32 CDF and radical inverse\00"

@cdf_f32_weights = private constant [3 x float] [float 7.0, float 0.0, float 0.0]
declare i32 @lml_pc1d_init_f32_sequential(ptr, ptr, i32, float, float)
declare float @lml_radical_inverse_indexed_f32(i32, i64)
declare float @lml_owen_scrambled_radical_inverse_indexed_f32(i32, i64, i32)
declare float @lml_owen_scrambled_radical_inverse_base3_f32(i64, i32)

define internal i32 @test_sampling_f32() nounwind {
entry:
  %pc = alloca {ptr, ptr, float, float, float, i32}, align 8
  %init = call i32 @lml_pc1d_init_f32_sequential(ptr %pc, ptr @cdf_f32_weights, i32 3, float 0.0, float 1.0)
  %ok = icmp eq i32 %init, 1
  br i1 %ok, label %check, label %fail
check:
  %ip = getelementptr {ptr, ptr, float, float, float, i32}, ptr %pc, i64 0, i32 4
  %integral = load float, ptr %ip, align 4
  call void @lml_pc1d_free(ptr %pc)
  %div = fcmp oeq float %integral, f0x40155555
  %r = call float @lml_radical_inverse_indexed_f32(i32 1, i64 9)
  %digits = fcmp oeq float %r, f0x3D17B427
  %a = call float @lml_owen_scrambled_radical_inverse_indexed_f32(i32 1, i64 -1, i32 42)
  %b = call float @lml_owen_scrambled_radical_inverse_base3_f32(i64 -1, i32 42)
  %owen = fcmp oeq float %a, %b
  %ab = and i1 %div, %digits
  %all = and i1 %ab, %owen
  %res = zext i1 %all to i32
  ret i32 %res
fail:
  ret i32 0
}

%struct.LmlVec2d = type { double, double }

@range_float = private unnamed_addr constant [62 x i8] c"sampling/float weight scaling, CDF and tiny exponential draws\00"
@corner_float = private constant [4 x float] [float f0x7F000000, float f0x7F000000, float f0x7F000000, float f0x7F000000]
declare float @lml_linear_pdf(float, float, float)
declare float @lml_sample_linear(float, float, float)
declare float @lml_invert_linear_sample(float, float, float)
declare float @lml_balance_heuristic(i32, float, i32, float)
declare float @lml_bilinear_pdf(%struct.LmlVec2f, ptr)
declare %struct.LmlVec2f @lml_sample_bilinear(%struct.LmlVec2f, ptr)
declare %struct.LmlVec2f @lml_invert_bilinear_sample(%struct.LmlVec2f, ptr)

define internal i32 @test_range_float() nounwind {
entry:
  ; At a 1:3 weight ratio, x=1/2 has CDF 3/8 even if a+b overflows.
  %x = call float @lml_sample_linear(float 0.375, float f0x7E800000, float f0x7F400000)
  %pdf = call float @lml_linear_pdf(float %x, float f0x7F000000, float f0x7F000000)
  %u = call float @lml_invert_linear_sample(float %x, float f0x7E800000, float f0x7F400000)
  %y = call float @lml_sample_linear(float 0.25, float f0x00000001, float f0x00000001)
  %equal = call float @lml_balance_heuristic(i32 1, float f0x7F000000, i32 1, float f0x7F000000)
  %counts = call float @lml_balance_heuristic(i32 3, float f0x7F000000, i32 1, float f0x7F000000)
  %pt = call %struct.LmlVec2f @lml_sample_bilinear(%struct.LmlVec2f { float 0.25, float 0.75 }, ptr @corner_float)
  %density = call float @lml_bilinear_pdf(%struct.LmlVec2f %pt, ptr @corner_float)
  %pair = call %struct.LmlVec2f @lml_invert_bilinear_sample(%struct.LmlVec2f %pt, ptr @corner_float)
  %px = extractvalue %struct.LmlVec2f %pt, 0
  %py = extractvalue %struct.LmlVec2f %pt, 1
  %ux = extractvalue %struct.LmlVec2f %pair, 0
  %uy = extractvalue %struct.LmlVec2f %pair, 1
  %e = call float @lml_sample_exponential(float f0x32800000, float f0x32800000)
  %scale = call float @lml_sample_exponential_with_inv_rate(float f0x32800000, float f0x4C800000)
  %x_ok = fcmp oeq float %x, 0.5
  %pdf_ok = fcmp oeq float %pdf, 1.0
  %pass1 = and i1 %x_ok, %pdf_ok
  %u_ok = fcmp oeq float %u, 0.375
  %pass2 = and i1 %pass1, %u_ok
  %y_ok = fcmp oeq float %y, 0.25
  %pass3 = and i1 %pass2, %y_ok
  %equal_ok = fcmp oeq float %equal, 0.5
  %pass4 = and i1 %pass3, %equal_ok
  %counts_ok = fcmp oeq float %counts, 0.75
  %pass5 = and i1 %pass4, %counts_ok
  %px_ok = fcmp oeq float %px, 0.25
  %pass6 = and i1 %pass5, %px_ok
  %py_ok = fcmp oeq float %py, 0.75
  %pass7 = and i1 %pass6, %py_ok
  %density_ok = fcmp oeq float %density, 1.0
  %pass8 = and i1 %pass7, %density_ok
  %ux_ok = fcmp oeq float %ux, 0.25
  %pass9 = and i1 %pass8, %ux_ok
  %uy_ok = fcmp oeq float %uy, 0.75
  %pass10 = and i1 %pass9, %uy_ok
  %e_ok = fcmp oeq float %e, 1.0
  %pass11 = and i1 %pass10, %e_ok
  %scale_ok = fcmp oeq float %scale, 1.0
  %pass12 = and i1 %pass11, %scale_ok
  ; With left=0 the quantile is sqrt(u), even when u*b*b would
  ; underflow after an overly aggressive rescaling of the endpoints.
  %tiny_x = call float @lml_sample_linear(float f0x00002000, float 0.0, float f0x66000000)
  %tiny_u = call float @lml_invert_linear_sample(float %tiny_x, float 0.0, float f0x66000000)
  %draw_ok = fcmp oeq float %tiny_x, f0x1D800000
  %back_ok = fcmp oeq float %tiny_u, f0x00002000
  %tiny_ok = and i1 %draw_ok, %back_ok
  %checked = and i1 %pass12, %tiny_ok
  %rc = zext i1 %checked to i32
  ret i32 %rc
}

@range_double = private unnamed_addr constant [63 x i8] c"sampling/double weight scaling, CDF and tiny exponential draws\00"
@corner_double = private constant [4 x double] [double f0x7FE0000000000000, double f0x7FE0000000000000, double f0x7FE0000000000000, double f0x7FE0000000000000]
declare double @lml_linear_pdf_f64(double, double, double)
declare double @lml_sample_linear_f64(double, double, double)
declare double @lml_invert_linear_sample_f64(double, double, double)
declare double @lml_balance_heuristic_f64(i32, double, i32, double)
declare double @lml_bilinear_pdf_f64(%struct.LmlVec2d, ptr)
declare %struct.LmlVec2d @lml_sample_bilinear_f64(%struct.LmlVec2d, ptr)
declare %struct.LmlVec2d @lml_invert_bilinear_sample_f64(%struct.LmlVec2d, ptr)
declare double @lml_sample_exponential_f64(double, double)
declare double @lml_sample_exponential_with_inv_rate_f64(double, double)

define internal i32 @test_range_double() nounwind {
entry:
  ; At a 1:3 weight ratio, x=1/2 has CDF 3/8 even if a+b overflows.
  %x = call double @lml_sample_linear_f64(double 0.375, double f0x7FD0000000000000, double f0x7FE8000000000000)
  %pdf = call double @lml_linear_pdf_f64(double %x, double f0x7FE0000000000000, double f0x7FE0000000000000)
  %u = call double @lml_invert_linear_sample_f64(double %x, double f0x7FD0000000000000, double f0x7FE8000000000000)
  %y = call double @lml_sample_linear_f64(double 0.25, double f0x0000000000000001, double f0x0000000000000001)
  %equal = call double @lml_balance_heuristic_f64(i32 1, double f0x7FE0000000000000, i32 1, double f0x7FE0000000000000)
  %counts = call double @lml_balance_heuristic_f64(i32 3, double f0x7FE0000000000000, i32 1, double f0x7FE0000000000000)
  %pt = call %struct.LmlVec2d @lml_sample_bilinear_f64(%struct.LmlVec2d { double 0.25, double 0.75 }, ptr @corner_double)
  %density = call double @lml_bilinear_pdf_f64(%struct.LmlVec2d %pt, ptr @corner_double)
  %pair = call %struct.LmlVec2d @lml_invert_bilinear_sample_f64(%struct.LmlVec2d %pt, ptr @corner_double)
  %px = extractvalue %struct.LmlVec2d %pt, 0
  %py = extractvalue %struct.LmlVec2d %pt, 1
  %ux = extractvalue %struct.LmlVec2d %pair, 0
  %uy = extractvalue %struct.LmlVec2d %pair, 1
  %e = call double @lml_sample_exponential_f64(double f0x3C80000000000000, double f0x3C80000000000000)
  %scale = call double @lml_sample_exponential_with_inv_rate_f64(double f0x3C80000000000000, double f0x4360000000000000)
  %x_ok = fcmp oeq double %x, 0.5
  %pdf_ok = fcmp oeq double %pdf, 1.0
  %pass1 = and i1 %x_ok, %pdf_ok
  %u_ok = fcmp oeq double %u, 0.375
  %pass2 = and i1 %pass1, %u_ok
  %y_ok = fcmp oeq double %y, 0.25
  %pass3 = and i1 %pass2, %y_ok
  %equal_ok = fcmp oeq double %equal, 0.5
  %pass4 = and i1 %pass3, %equal_ok
  %counts_ok = fcmp oeq double %counts, 0.75
  %pass5 = and i1 %pass4, %counts_ok
  %px_ok = fcmp oeq double %px, 0.25
  %pass6 = and i1 %pass5, %px_ok
  %py_ok = fcmp oeq double %py, 0.75
  %pass7 = and i1 %pass6, %py_ok
  %density_ok = fcmp oeq double %density, 1.0
  %pass8 = and i1 %pass7, %density_ok
  %ux_ok = fcmp oeq double %ux, 0.25
  %pass9 = and i1 %pass8, %ux_ok
  %uy_ok = fcmp oeq double %uy, 0.75
  %pass10 = and i1 %pass9, %uy_ok
  %e_ok = fcmp oeq double %e, 1.0
  %pass11 = and i1 %pass10, %e_ok
  %scale_ok = fcmp oeq double %scale, 1.0
  %pass12 = and i1 %pass11, %scale_ok
  ; With left=0 the quantile is sqrt(u), even when u*b*b would
  ; underflow after an overly aggressive rescaling of the endpoints.
  %tiny_x = call double @lml_sample_linear_f64(double f0x1930000000000000, double 0.0, double f0x6110000000000000)
  %tiny_u = call double @lml_invert_linear_sample_f64(double %tiny_x, double 0.0, double f0x6110000000000000)
  %draw_ok = fcmp oeq double %tiny_x, f0x2C90000000000000
  %back_ok = fcmp oeq double %tiny_u, f0x1930000000000000
  %tiny_ok = and i1 %draw_ok, %back_ok
  %checked = and i1 %pass12, %tiny_ok
  %rc = zext i1 %checked to i32
  ret i32 %rc
}

define internal void @test_weight_ranges() nounwind {
entry:
  %float_ok = call i32 @test_range_float()
  call void @lml_test_record(ptr @range_float, i32 %float_ok)
  %double_ok = call i32 @test_range_double()
  call void @lml_test_record(ptr @range_double, i32 %double_ok)
  ret void
}

%struct.LmlLinearWeights = type { float, float, float, float, float }
@prepared_float = private constant [30 x i8] c"sampling/prepared linear FP32\00"
declare void @lml_prepare_linear(ptr, float, float)
declare float @lml_sample_linear_prepared(float, ptr)
declare float @lml_invert_linear_sample_prepared(float, ptr)
declare float @lml_linear_pdf_prepared(float, ptr)

define internal void @test_prepared_float() nounwind {
entry:
  %w = alloca %struct.LmlLinearWeights, align 4
  ; Weights 1:3 with an overflowing sum. Reuse the same storage for each query.
  call void @lml_prepare_linear(ptr %w, float f0x7E800000, float f0x7F400000)
  %x = call float @lml_sample_linear_prepared(float 0.375, ptr %w)
  %u = call float @lml_invert_linear_sample_prepared(float %x, ptr %w)
  %p = call float @lml_linear_pdf_prepared(float 0.25, ptr %w)
  %outside = call float @lml_linear_pdf_prepared(float 1.5, ptr %w)
  %a = fcmp oeq float %x, 0.5
  %b = fcmp oeq float %u, 0.375
  %c = fcmp oeq float %p, 0.75
  %d = fcmp oeq float %outside, 0.0
  ; Reinitializing must replace the squares as well as the endpoints.
  call void @lml_prepare_linear(ptr %w, float 0.0, float f0x00000001)
  %r = call float @lml_sample_linear_prepared(float 0.25, ptr %w)
  %t = call float @lml_sample_linear_prepared(float f0x00000001, ptr %w)
  %ref = call float @lml_sample_linear(float f0x00000001, float 0.0, float f0x00000001)
  %e = fcmp oeq float %r, 0.5
  %f = fcmp oeq float %t, %ref
  call void @lml_prepare_linear(ptr %w, float 0.0, float 0.0)
  %z = call float @lml_sample_linear_prepared(float 0.25, ptr %w)
  %zp = call float @lml_linear_pdf_prepared(float 0.25, ptr %w)
  %g = fcmp oeq float %z, 0.25
  %h = fcmp oeq float %zp, 1.0
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %ef = and i1 %e, %f
  %gh = and i1 %g, %h
  %large = and i1 %ab, %cd
  %small = and i1 %ef, %gh
  %ok = and i1 %large, %small
  %rc = zext i1 %ok to i32
  call void @lml_test_record(ptr @prepared_float, i32 %rc)
  ret void
}

%struct.LmlLinearWeightsd = type { double, double, double, double, double }
@prepared_double = private constant [30 x i8] c"sampling/prepared linear FP64\00"
declare void @lml_prepare_linear_f64(ptr, double, double)
declare double @lml_sample_linear_prepared_f64(double, ptr)
declare double @lml_invert_linear_sample_prepared_f64(double, ptr)
declare double @lml_linear_pdf_prepared_f64(double, ptr)

define internal void @test_prepared_double() nounwind {
entry:
  %w = alloca %struct.LmlLinearWeightsd, align 8
  ; Weights 1:3 with an overflowing sum. Reuse the same storage for each query.
  call void @lml_prepare_linear_f64(ptr %w, double f0x7FD0000000000000, double f0x7FE8000000000000)
  %x = call double @lml_sample_linear_prepared_f64(double 0.375, ptr %w)
  %u = call double @lml_invert_linear_sample_prepared_f64(double %x, ptr %w)
  %p = call double @lml_linear_pdf_prepared_f64(double 0.25, ptr %w)
  %outside = call double @lml_linear_pdf_prepared_f64(double 1.5, ptr %w)
  %a = fcmp oeq double %x, 0.5
  %b = fcmp oeq double %u, 0.375
  %c = fcmp oeq double %p, 0.75
  %d = fcmp oeq double %outside, 0.0
  ; Reinitializing must replace the squares as well as the endpoints.
  call void @lml_prepare_linear_f64(ptr %w, double 0.0, double f0x0000000000000001)
  %r = call double @lml_sample_linear_prepared_f64(double 0.25, ptr %w)
  %t = call double @lml_sample_linear_prepared_f64(double f0x0000000000000001, ptr %w)
  %ref = call double @lml_sample_linear_f64(double f0x0000000000000001, double 0.0, double f0x0000000000000001)
  %e = fcmp oeq double %r, 0.5
  %f = fcmp oeq double %t, %ref
  call void @lml_prepare_linear_f64(ptr %w, double 0.0, double 0.0)
  %z = call double @lml_sample_linear_prepared_f64(double 0.25, ptr %w)
  %zp = call double @lml_linear_pdf_prepared_f64(double 0.25, ptr %w)
  %g = fcmp oeq double %z, 0.25
  %h = fcmp oeq double %zp, 1.0
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %ef = and i1 %e, %f
  %gh = and i1 %g, %h
  %large = and i1 %ab, %cd
  %small = and i1 %ef, %gh
  %ok = and i1 %large, %small
  %rc = zext i1 %ok to i32
  call void @lml_test_record(ptr @prepared_double, i32 %rc)
  ret void
}

@pc_range_float = private constant [25 x i8] c"sampling/PC1D range FP32\00"
@pc_big_float = private constant [2 x float] [float f0x7F7FFFFF, float 0.0]
@pc_tiny_float = private constant [2 x float] [float f0x00000001, float f0x00000003]
@pc_equal_float = private constant [2 x float] [float 0.25, float 0.25]

define internal void @test_pc_range_float() nounwind {
entry:
  %pc = alloca { ptr, ptr, float, float, float, i32 }, align 8
  %pdf = alloca float, align 4
  %offset = alloca i32, align 4
  ; Multiplying by the span before dividing by n would overflow.
  %a = call i32 @lml_pc1d_init_f32_sequential(ptr %pc, ptr @pc_big_float, i32 2, float 0.0, float 2.0)
  %ok_a = icmp eq i32 %a, 1
  br i1 %ok_a, label %large, label %fail
large:
  %x = call float @lml_pc1d_sample(ptr %pc, float 0.375, ptr %pdf, ptr null)
  %px = load float, ptr %pdf, align 4
  call void @lml_pc1d_free(ptr %pc)
  %x_ok = fcmp oeq float %x, 0.375
  %px_ok = fcmp oeq float %px, 1.0
  %large_ok = and i1 %x_ok, %px_ok
  ; Subnormal 1:3 areas must not become 0:2. The first bin ends at 1/4.
  %b = call i32 @lml_pc1d_init(ptr %pc, ptr @pc_tiny_float, i32 2, float 0.0, float 1.0)
  %ok_b = icmp eq i32 %b, 1
  br i1 %ok_b, label %tiny, label %fail
tiny:
  %y = call float @lml_pc1d_sample(ptr %pc, float 0.125, ptr %pdf, ptr %offset)
  %py = load float, ptr %pdf, align 4
  %bin = load i32, ptr %offset, align 4
  call void @lml_pc1d_free(ptr %pc)
  %y_ok = fcmp oeq float %y, 0.25
  %py_ok = fcmp oeq float %py, 0.5
  %bin_ok = icmp eq i32 %bin, 0
  %yp = and i1 %y_ok, %py_ok
  %tiny_ok = and i1 %yp, %bin_ok
  ; Two finite endpoints can have a difference above the largest finite value.
  %neg = fneg float f0x7F7FFFFF
  %c = call i32 @lml_pc1d_init(ptr %pc, ptr @pc_equal_float, i32 2, float %neg, float f0x7F7FFFFF)
  %ok_c = icmp eq i32 %c, 1
  br i1 %ok_c, label %wide, label %fail
wide:
  %z = call float @lml_pc1d_sample(ptr %pc, float 0.5, ptr null, ptr null)
  call void @lml_pc1d_free(ptr %pc)
  %wide_ok = fcmp oeq float %z, 0.0
  ; A genuinely unrepresentable integral must fail with an empty header.
  %d = call i32 @lml_pc1d_init_f32_sequential(ptr %pc, ptr @pc_big_float, i32 2, float 0.0, float 4.0)
  %rejected = icmp eq i32 %d, 0
  %weights = load ptr, ptr %pc, align 8
  %empty = icmp eq ptr %weights, null
  call void @lml_pc1d_free(ptr %pc)
  %failure_ok = and i1 %rejected, %empty
  %ab = and i1 %large_ok, %tiny_ok
  %cd = and i1 %wide_ok, %failure_ok
  %passed = and i1 %ab, %cd
  %v = zext i1 %passed to i32
  br label %record
fail:
  br label %record
record:
  %ok = phi i32 [ %v, %wide ], [ 0, %fail ]
  call void @lml_test_record(ptr @pc_range_float, i32 %ok)
  ret void
}

declare i32 @lml_pc1d_init_sequential_f64(ptr, ptr, i32, double, double)
declare double @lml_pc1d_sample_f64(ptr, double, ptr, ptr)
declare void @lml_pc1d_free_f64(ptr)

@pc_range_double = private constant [25 x i8] c"sampling/PC1D range FP64\00"
@pc_big_double = private constant [2 x double] [double f0x7FEFFFFFFFFFFFFF, double 0.0]
@pc_tiny_double = private constant [2 x double] [double f0x0000000000000001, double f0x0000000000000003]
@pc_equal_double = private constant [2 x double] [double 0.25, double 0.25]

define internal void @test_pc_range_double() nounwind {
entry:
  %pc = alloca { ptr, ptr, double, double, double, i32 }, align 8
  %pdf = alloca double, align 8
  %offset = alloca i32, align 4
  ; Multiplying by the span before dividing by n would overflow.
  %a = call i32 @lml_pc1d_init_sequential_f64(ptr %pc, ptr @pc_big_double, i32 2, double 0.0, double 2.0)
  %ok_a = icmp eq i32 %a, 1
  br i1 %ok_a, label %large, label %fail
large:
  %x = call double @lml_pc1d_sample_f64(ptr %pc, double 0.375, ptr %pdf, ptr null)
  %px = load double, ptr %pdf, align 8
  call void @lml_pc1d_free_f64(ptr %pc)
  %x_ok = fcmp oeq double %x, 0.375
  %px_ok = fcmp oeq double %px, 1.0
  %large_ok = and i1 %x_ok, %px_ok
  ; Subnormal 1:3 areas must not become 0:2. The first bin ends at 1/4.
  %b = call i32 @lml_pc1d_init_sequential_f64(ptr %pc, ptr @pc_tiny_double, i32 2, double 0.0, double 1.0)
  %ok_b = icmp eq i32 %b, 1
  br i1 %ok_b, label %tiny, label %fail
tiny:
  %y = call double @lml_pc1d_sample_f64(ptr %pc, double 0.125, ptr %pdf, ptr %offset)
  %py = load double, ptr %pdf, align 8
  %bin = load i32, ptr %offset, align 4
  call void @lml_pc1d_free_f64(ptr %pc)
  %y_ok = fcmp oeq double %y, 0.25
  %py_ok = fcmp oeq double %py, 0.5
  %bin_ok = icmp eq i32 %bin, 0
  %yp = and i1 %y_ok, %py_ok
  %tiny_ok = and i1 %yp, %bin_ok
  ; Two finite endpoints can have a difference above the largest finite value.
  %neg = fneg double f0x7FEFFFFFFFFFFFFF
  %c = call i32 @lml_pc1d_init_sequential_f64(ptr %pc, ptr @pc_equal_double, i32 2, double %neg, double f0x7FEFFFFFFFFFFFFF)
  %ok_c = icmp eq i32 %c, 1
  br i1 %ok_c, label %wide, label %fail
wide:
  %z = call double @lml_pc1d_sample_f64(ptr %pc, double 0.5, ptr null, ptr null)
  call void @lml_pc1d_free_f64(ptr %pc)
  %wide_ok = fcmp oeq double %z, 0.0
  ; A genuinely unrepresentable integral must fail with an empty header.
  %d = call i32 @lml_pc1d_init_sequential_f64(ptr %pc, ptr @pc_big_double, i32 2, double 0.0, double 4.0)
  %rejected = icmp eq i32 %d, 0
  %weights = load ptr, ptr %pc, align 8
  %empty = icmp eq ptr %weights, null
  call void @lml_pc1d_free_f64(ptr %pc)
  %failure_ok = and i1 %rejected, %empty
  %ab = and i1 %large_ok, %tiny_ok
  %cd = and i1 %wide_ok, %failure_ok
  %passed = and i1 %ab, %cd
  %v = zext i1 %passed to i32
  br label %record
fail:
  br label %record
record:
  %ok = phi i32 [ %v, %wide ], [ 0, %fail ]
  call void @lml_test_record(ptr @pc_range_double, i32 %ok)
  ret void
}


; The area of [m,2m] is 1.5m and rounds to 2m for min_subnormal m.
; Both bins must still have their original probabilities, 1/3 and 2/3.
@pc_ratio32 = private constant [2 x float] [float f0x00000001, float f0x00000002]
@pc_ratio64 = private constant [2 x double] [double f0x0000000000000001, double f0x0000000000000002]
; Sum = 36 units over 9 bins with span 1/8: exactly half one unit.
@pc_half_unit = private constant [9 x float] [
  float f0x00000002, float f0x00000008, float f0x0000000A,
  float f0x00000003, float f0x00000001, float f0x00000008,
  float f0x00000001, float f0x00000001, float f0x00000002]
@pc_round_up = private constant [2 x double] [double f0x0000000000000002, double 0.0]
@pc_round_down = private constant [3 x double] [double f0x0000000000000001, double f0x0000000000000001, double 0.0]
@t_pc_pdf = private constant [28 x i8] c"sampling/PC1D subnormal PDF\00"
@t_pc_round = private constant [28 x i8] c"sampling/PC1D area rounding\00"

define internal i1 @check_pc_pdf32(ptr %ctor) nounwind {
entry:
  %pc = alloca { ptr, ptr, float, float, float, i32 }, align 8
  %pdf = alloca float, align 4
  %rc = call i32 %ctor(ptr %pc, ptr @pc_ratio32, i32 2, float 0.0, float 1.0)
  %ok = icmp eq i32 %rc, 1
  br i1 %ok, label %check, label %fail
check:
  %x = call float @lml_pc1d_sample(ptr %pc, float 0.125, ptr %pdf, ptr null)
  %p = load float, ptr %pdf, align 4
  %y = call float @lml_pc1d_sample(ptr %pc, float 0.75, ptr %pdf, ptr null)
  %q = load float, ptr %pdf, align 4
  call void @lml_pc1d_free(ptr %pc)
  %sum = fadd float %p, %q
  %mass = fcmp oeq float %sum, 2.0
  %lo = fcmp ogt float %p, 0.666015625
  %hi = fcmp olt float %p, 0.66796875
  %ratio = and i1 %lo, %hi
  %result = and i1 %ratio, %mass
  ret i1 %result
fail:
  ret i1 false
}

define internal i1 @check_pc_pdf64() nounwind {
entry:
  %pc = alloca { ptr, ptr, double, double, double, i32 }, align 8
  %pdf = alloca double, align 8
  %rc = call i32 @lml_pc1d_init_sequential_f64(ptr %pc, ptr @pc_ratio64, i32 2, double 0.0, double 1.0)
  %ok = icmp eq i32 %rc, 1
  br i1 %ok, label %check, label %fail
check:
  %x = call double @lml_pc1d_sample_f64(ptr %pc, double 0.125, ptr %pdf, ptr null)
  %p = load double, ptr %pdf, align 8
  %y = call double @lml_pc1d_sample_f64(ptr %pc, double 0.75, ptr %pdf, ptr null)
  %q = load double, ptr %pdf, align 8
  call void @lml_pc1d_free_f64(ptr %pc)
  %sum = fadd double %p, %q
  %mass = fcmp oeq double %sum, 2.0
  %lo = fcmp ogt double %p, 0.666015625
  %hi = fcmp olt double %p, 0.66796875
  %ratio = and i1 %lo, %hi
  %result = and i1 %ratio, %mass
  ret i1 %result
fail:
  ret i1 false
}

define internal void @test_subnormal_pdf() nounwind {
entry:
  %pc = alloca { ptr, ptr, double, double, double, i32 }, align 8
  %fp = alloca { ptr, ptr, float, float, float, i32 }, align 8
  %a = call i1 @check_pc_pdf32(ptr @lml_pc1d_init)
  %b = call i1 @check_pc_pdf32(ptr @lml_pc1d_init_f32_sequential)
  %c = call i1 @check_pc_pdf64()
  %ab = and i1 %a, %b
  %abc = and i1 %ab, %c
  %pdf = zext i1 %abc to i32
  call void @lml_test_record(ptr @t_pc_pdf, i32 %pdf)
  ; 0.625m rounds up while 1.25m/3 rounds down to zero.
  %up = call i32 @lml_pc1d_init_sequential_f64(ptr %pc, ptr @pc_round_up, i32 2, double 0.0, double 0.625)
  call void @lml_pc1d_free_f64(ptr %pc)
  %down = call i32 @lml_pc1d_init_sequential_f64(ptr %pc, ptr @pc_round_down, i32 3, double 0.0, double 0.625)
  call void @lml_pc1d_free_f64(ptr %pc)
  %diff = sub i32 %up, %down
  %both = icmp eq i32 %diff, 1
  %tie = call i32 @lml_pc1d_init_f32_sequential(ptr %fp, ptr @pc_half_unit, i32 9, float 0.0, float 0.125)
  call void @lml_pc1d_free(ptr %fp)
  %even = icmp eq i32 %tie, 0
  %pass = and i1 %both, %even
  %round = zext i1 %pass to i32
  call void @lml_test_record(ptr @t_pc_round, i32 %round)
  ret void
}

%struct.LmlVec3d = type { double, double, double }
@pole_f = private unnamed_addr constant [51 x i8] c"sampling/FP32 pole directions and bilinear density\00"
@corner_11_f = private constant [4 x float] [float 0.0, float 0.0, float 0.0, float 1.0]
declare %struct.LmlVec3f @lml_sample_uniform_sphere(%struct.LmlVec2f)
declare %struct.LmlVec3f @lml_sample_uniform_cone(%struct.LmlVec2f, float)
@pole_d = private unnamed_addr constant [51 x i8] c"sampling/FP64 pole directions and bilinear density\00"
@corner_11_d = private constant [4 x double] [double 0.0, double 0.0, double 0.0, double 1.0]
declare %struct.LmlVec3d @lml_sample_uniform_sphere_f64(%struct.LmlVec2d)
declare %struct.LmlVec3d @lml_sample_uniform_cone_f64(%struct.LmlVec2d, double)

define internal void @test_sampling_poles() nounwind {
entry:

  ; A quarter draw in the narrowest cone and a sphere draw of 2^-27
  ; have the same transverse component even when z rounds to one.
  %conef = call %struct.LmlVec3f @lml_sample_uniform_cone(%struct.LmlVec2f { float 0.25, float 0.0 }, float f0x3F7FFFFF)
  %spheref = call %struct.LmlVec3f @lml_sample_uniform_sphere(%struct.LmlVec2f { float f0x32000000, float 0.0 })
  %cxf = extractvalue %struct.LmlVec3f %conef, 0
  %sxf = extractvalue %struct.LmlVec3f %spheref, 0
  %clf = fcmp oge float %cxf, f0x393504F0
  %chf = fcmp ole float %cxf, f0x393504F6
  %slf = fcmp oge float %sxf, f0x393504F0
  %shf = fcmp ole float %sxf, f0x393504F6
  %okcf = and i1 %clf, %chf
  %oksf = and i1 %slf, %shf
  %dirsf = and i1 %okcf, %oksf
  ; Even when u * (1 - cos_max) underflows, its square root is normal.
  %tinyf = call %struct.LmlVec3f @lml_sample_uniform_cone(%struct.LmlVec2f { float f0x00000001, float 0.0 }, float f0x3F7FFFFF)
  %txf = extractvalue %struct.LmlVec3f %tinyf, 0
  %oktf = fcmp oeq float %txf, f0x14800000
  ; With only corner 11 active, the density is 4*x*y.
  %pdff = call float @lml_bilinear_pdf(%struct.LmlVec2f { float f0x19800000, float f0x1A000000 }, ptr @corner_11_f)
  %okpf = fcmp oeq float %pdff, f0x00000001
  %hemif = call %struct.LmlVec3f @lml_sample_uniform_hemisphere(%struct.LmlVec2f { float f0x3F7FF800, float 0.0 })
  %hxf = extractvalue %struct.LmlVec3f %hemif, 0
  %okhf = fcmp oeq float %hxf, f0x3C7FFE00
  %edgef = and i1 %oktf, %okpf
  %boundaryf = and i1 %edgef, %okhf
  %passf = and i1 %dirsf, %boundaryf
  %rcf = zext i1 %passf to i32
  call void @lml_test_record(ptr @pole_f, i32 %rcf)

  ; A quarter draw in the narrowest cone and a sphere draw of 2^-56
  ; have the same transverse component even when z rounds to one.
  %coned = call %struct.LmlVec3d @lml_sample_uniform_cone_f64(%struct.LmlVec2d { double 0.25, double 0.0 }, double f0x3FEFFFFFFFFFFFFF)
  %sphered = call %struct.LmlVec3d @lml_sample_uniform_sphere_f64(%struct.LmlVec2d { double f0x3C70000000000000, double 0.0 })
  %cxd = extractvalue %struct.LmlVec3d %coned, 0
  %sxd = extractvalue %struct.LmlVec3d %sphered, 0
  %cld = fcmp oge double %cxd, f0x3E3FFFFFFFFFFFFC
  %chd = fcmp ole double %cxd, f0x3E40000000000002
  %sld = fcmp oge double %sxd, f0x3E3FFFFFFFFFFFFC
  %shd = fcmp ole double %sxd, f0x3E40000000000002
  %okcd = and i1 %cld, %chd
  %oksd = and i1 %sld, %shd
  %dirsd = and i1 %okcd, %oksd
  ; Even when u * (1 - cos_max) underflows, its square root is normal.
  %tinyd = call %struct.LmlVec3d @lml_sample_uniform_cone_f64(%struct.LmlVec2d { double f0x0000000000000001, double 0.0 }, double f0x3FEFFFFFFFFFFFFF)
  %txd = extractvalue %struct.LmlVec3d %tinyd, 0
  %oktd = fcmp oeq double %txd, f0x1CC0000000000000
  ; With only corner 11 active, the density is 4*x*y.
  %pdfd = call double @lml_bilinear_pdf_f64(%struct.LmlVec2d { double f0x1E50000000000000, double f0x1E50000000000000 }, ptr @corner_11_d)
  %okpd = fcmp oeq double %pdfd, f0x0000000000000001
  %hemid = call %struct.LmlVec3d @lml_sample_uniform_hemisphere_f64(%struct.LmlVec2d { double f0x3FEFFFFFFC000000, double 0.0 })
  %hxd = extractvalue %struct.LmlVec3d %hemid, 0
  %okhd = fcmp oeq double %hxd, f0x3F1FFFFFFF000000
  %edged = and i1 %oktd, %okpd
  %boundaryd = and i1 %edged, %okhd
  %passd = and i1 %dirsd, %boundaryd
  %rcd = zext i1 %passd to i32
  call void @lml_test_record(ptr @pole_d, i32 %rcd)
  ret void
}

@t_min_f = private unnamed_addr constant [53 x i8] c"sampling/FP32 nearest zero and least positive sample\00"
@tie_f = private constant [4 x float] [float 0.0, float f0x00000001, float 0.0, float 1.0]
@wide_tie_f = private constant [4 x float] [float 0.0, float f0x00800000, float 0.0, float f0x7F7FFFFF]
declare %struct.LmlVec3f @lml_sample_uniform_hemisphere(%struct.LmlVec2f)
@t_min_d = private unnamed_addr constant [53 x i8] c"sampling/FP64 nearest zero and least positive sample\00"
@tie_d = private constant [4 x double] [double 0.0, double f0x0000000000000001, double 0.0, double 1.0]
@wide_tie_d = private constant [4 x double] [double 0.0, double f0x0010000000000000, double 0.0, double f0x7FEFFFFFFFFFFFFF]
declare %struct.LmlVec3d @lml_sample_uniform_hemisphere_f64(%struct.LmlVec2d)

define internal void @test_min_samples() nounwind {
entry:
  %wf = alloca %struct.LmlLinearWeights, align 4
  %wd = alloca %struct.LmlLinearWeightsd, align 8

  ; A descending linear density maps the least draw just above half
  ; a unit. For the reverse mapping, 1:3 and 1:4 straddle the same tie.
  %xf = call float @lml_sample_linear(float f0x00000001, float 1.0, float 0.0)
  %xokf = fcmp oeq float %xf, f0x00000001
  call void @lml_prepare_linear(ptr %wf, float f0x00000001, float f0x00000003)
  %uf = call float @lml_invert_linear_sample_prepared(float f0x00000001, ptr %wf)
  %uokf = fcmp oeq float %uf, f0x00000001
  %belowf = call float @lml_invert_linear_sample(float f0x00000001, float 1.0, float 4.0)
  %bokf = fcmp oeq float %belowf, 0.0
  ; A second positive corner breaks the tie at 4*x*y = min/2.
  %pf = call float @lml_bilinear_pdf(%struct.LmlVec2f { float f0x00000001, float 0.125 }, ptr @tie_f)
  %pokf = fcmp oeq float %pf, f0x00000001
  %qf = call float @lml_bilinear_pdf(%struct.LmlVec2f { float f0x00000001, float 0.125 }, ptr @corner_11_f)
  %qokf = fcmp oeq float %qf, 0.0
  %linearf = and i1 %xokf, %uokf
  ; The smaller weight disappears if divided by the largest first.
  %widef = call float @lml_bilinear_pdf(%struct.LmlVec2f { float f0x00000001, float 0.125 }, ptr @wide_tie_f)
  %wokf = fcmp oeq float %widef, f0x00000001
  %pairf = and i1 %pokf, %qokf
  %densityf = and i1 %pairf, %wokf
  %tiesf = and i1 %linearf, %densityf
  %allf = and i1 %tiesf, %bokf
  %rcf = zext i1 %allf to i32
  call void @lml_test_record(ptr @t_min_f, i32 %rcf)

  ; A descending linear density maps the least draw just above half
  ; a unit. For the reverse mapping, 1:3 and 1:4 straddle the same tie.
  %xd = call double @lml_sample_linear_f64(double f0x0000000000000001, double 1.0, double 0.0)
  %xokd = fcmp oeq double %xd, f0x0000000000000001
  call void @lml_prepare_linear_f64(ptr %wd, double f0x0000000000000001, double f0x0000000000000003)
  %ud = call double @lml_invert_linear_sample_prepared_f64(double f0x0000000000000001, ptr %wd)
  %uokd = fcmp oeq double %ud, f0x0000000000000001
  %belowd = call double @lml_invert_linear_sample_f64(double f0x0000000000000001, double 1.0, double 4.0)
  %bokd = fcmp oeq double %belowd, 0.0
  ; A second positive corner breaks the tie at 4*x*y = min/2.
  %pd = call double @lml_bilinear_pdf_f64(%struct.LmlVec2d { double f0x0000000000000001, double 0.125 }, ptr @tie_d)
  %pokd = fcmp oeq double %pd, f0x0000000000000001
  %qd = call double @lml_bilinear_pdf_f64(%struct.LmlVec2d { double f0x0000000000000001, double 0.125 }, ptr @corner_11_d)
  %qokd = fcmp oeq double %qd, 0.0
  %lineard = and i1 %xokd, %uokd
  ; The smaller weight disappears if divided by the largest first.
  %wided = call double @lml_bilinear_pdf_f64(%struct.LmlVec2d { double f0x0000000000000001, double 0.125 }, ptr @wide_tie_d)
  %wokd = fcmp oeq double %wided, f0x0000000000000001
  %paird = and i1 %pokd, %qokd
  %densityd = and i1 %paird, %wokd
  %tiesd = and i1 %lineard, %densityd
  %alld = and i1 %tiesd, %bokd
  %rcd = zext i1 %alld to i32
  call void @lml_test_record(ptr @t_min_d, i32 %rcd)
  ret void
}

@t_scale_boundaries_f = private unnamed_addr constant [48 x i8] c"sampling/FP32 density and CDF midpoint rounding\00"
@round_corner_f = private constant [4 x float] [float f0x33000001, float 0.0, float 0.0, float f0x7F000000]
@signed_zero_f = private constant [4 x float] [float f0x00000001, float 0.0, float 0.0, float 4.0]
@fine_corner_f = private constant [4 x float] [float 0.5, float f0x7F000000, float f0x21800000, float 0.0]
@t_conditional_rows_f = private unnamed_addr constant [52 x i8] c"sampling/FP32 bilinear rows across the finite range\00"
@tiny_top_f = private constant [4 x float] [float f0x00800000, float 0.0, float 0.0, float f0x7F7FFFFF]
@tiny_bottom_f = private constant [4 x float] [float f0x7F7FFFFF, float 0.0, float 0.0, float f0x00800000]
@inner_row_f = private constant [4 x float] [float 0.0, float f0x00400000, float f0x24000000, float 1.0]
@row_upper_f = private constant [4 x float] [float f0x34000000, float f0x34000000, float 0.0, float f0x7F7FFFFF]
@row_below_f = private constant [4 x float] [float f0x34000000, float f0x34800000, float 0.0, float f0x7F7FFFFF]
@row_vertical_f = private constant [4 x float] [float f0x34000000, float 0.0, float f0x407FFFFF, float f0x34000000]
@t_scale_boundaries_d = private unnamed_addr constant [48 x i8] c"sampling/FP64 density and CDF midpoint rounding\00"
@round_corner_d = private constant [4 x double] [double f0x3C90000000000001, double 0.0, double 0.0, double f0x7FE0000000000000]
@signed_zero_d = private constant [4 x double] [double f0x0000000000000001, double 0.0, double 0.0, double 4.0]
@fine_corner_d = private constant [4 x double] [double 0.5, double f0x7FE0000000000000, double f0x3690000000000000, double 0.0]
@t_conditional_rows_d = private unnamed_addr constant [52 x i8] c"sampling/FP64 bilinear rows across the finite range\00"
@tiny_top_d = private constant [4 x double] [double f0x0010000000000000, double 0.0, double 0.0, double f0x7FEFFFFFFFFFFFFF]
@tiny_bottom_d = private constant [4 x double] [double f0x7FEFFFFFFFFFFFFF, double 0.0, double 0.0, double f0x0010000000000000]
@inner_row_d = private constant [4 x double] [double 0.0, double f0x0008000000000000, double f0x3690000000000000, double 1.0]
@row_upper_d = private constant [4 x double] [double f0x3CB0000000000000, double f0x3CB0000000000000, double 0.0, double f0x7FEFFFFFFFFFFFFF]
@row_below_d = private constant [4 x double] [double f0x3CB0000000000000, double f0x3CC0000000000000, double 0.0, double f0x7FEFFFFFFFFFFFFF]
@row_vertical_d = private constant [4 x double] [double f0x3CB0000000000000, double 0.0, double f0x400FFFFFFFFFFFFF, double f0x3CB0000000000000]

define internal void @test_scale_boundaries() nounwind {
entry:
  %w_f = alloca %struct.LmlLinearWeights, align 4
  %w_d = alloca %struct.LmlLinearWeightsd, align 8
  ; The next weight above b*m/4 (or b*m/8 for one corner) must
  ; survive normalization. Check the prepared opposite endpoint too.
  %pdf_f = call float @lml_linear_pdf(float 0.0, float f0x33800001, float f0x7F000000)
  %densityok_f = fcmp oeq float %pdf_f, f0x00000001
  call void @lml_prepare_linear(ptr %w_f, float f0x7F000000, float f0x33800001)
  %prepared_f = call float @lml_linear_pdf_prepared(float 1.0, ptr %w_f)
  %readyok_f = fcmp oeq float %prepared_f, f0x00000001
  %corner_f = call float @lml_bilinear_pdf(%struct.LmlVec2f { float 0.0, float 0.0 }, ptr @round_corner_f)
  %gridok_f = fcmp oeq float %corner_f, f0x00000001
  %signed_f = call float @lml_bilinear_pdf(%struct.LmlVec2f { float -0.0, float 0.0 }, ptr @signed_zero_f)
  %signok_f = fcmp oeq float %signed_f, f0x00000001
  ; The third weight breaks a midpoint after interpolation near y=1.
  %fine_f = call float @lml_bilinear_pdf(%struct.LmlVec2f { float 0.0, float f0x3F7FFFFF }, ptr @fine_corner_f)
  %tailok_f = fcmp oeq float %fine_f, f0x00000001
  ; x*x = m/2 exactly. Only a positive left endpoint rounds up.
  call void @lml_prepare_linear(ptr %w_f, float f0x00000001, float f0x7F000000)
  %raised_f = call float @lml_invert_linear_sample_prepared(float f0x1A000000, ptr %w_f)
  %leftok_f = fcmp oeq float %raised_f, f0x00000001
  %even_f = call float @lml_invert_linear_sample(float f0x1A000000, float 0.0, float f0x7F000000)
  %tieok_f = fcmp oeq float %even_f, 0.0
  %ok0_f = and i1 %densityok_f, %readyok_f
  %ok1_f = and i1 %ok0_f, %gridok_f
  %ok2_f = and i1 %ok1_f, %signok_f
  %ok3_f = and i1 %ok2_f, %tailok_f
  %ok4_f = and i1 %ok3_f, %leftok_f
  %ok5_f = and i1 %ok4_f, %tieok_f
  %rc_f = zext i1 %ok5_f to i32
  call void @lml_test_record(ptr @t_scale_boundaries_f, i32 %rc_f)
  ; The next weight above b*m/4 (or b*m/8 for one corner) must
  ; survive normalization. Check the prepared opposite endpoint too.
  %pdf_d = call double @lml_linear_pdf_f64(double 0.0, double f0x3CA0000000000001, double f0x7FE0000000000000)
  %densityok_d = fcmp oeq double %pdf_d, f0x0000000000000001
  call void @lml_prepare_linear_f64(ptr %w_d, double f0x7FE0000000000000, double f0x3CA0000000000001)
  %prepared_d = call double @lml_linear_pdf_prepared_f64(double 1.0, ptr %w_d)
  %readyok_d = fcmp oeq double %prepared_d, f0x0000000000000001
  %corner_d = call double @lml_bilinear_pdf_f64(%struct.LmlVec2d { double 0.0, double 0.0 }, ptr @round_corner_d)
  %gridok_d = fcmp oeq double %corner_d, f0x0000000000000001
  %signed_d = call double @lml_bilinear_pdf_f64(%struct.LmlVec2d { double -0.0, double 0.0 }, ptr @signed_zero_d)
  %signok_d = fcmp oeq double %signed_d, f0x0000000000000001
  ; The third weight breaks a midpoint after interpolation near y=1.
  %fine_d = call double @lml_bilinear_pdf_f64(%struct.LmlVec2d { double 0.0, double f0x3FEFFFFFFFFFFFFF }, ptr @fine_corner_d)
  %tailok_d = fcmp oeq double %fine_d, f0x0000000000000001
  %ok0_d = and i1 %densityok_d, %readyok_d
  %ok1_d = and i1 %ok0_d, %gridok_d
  %ok2_d = and i1 %ok1_d, %signok_d
  %ok3_d = and i1 %ok2_d, %tailok_d
  %rc_d = zext i1 %ok3_d to i32
  call void @lml_test_record(ptr @t_scale_boundaries_d, i32 %rc_d)
  ret void
}

define internal void @test_conditional_rows() nounwind {
entry:
  ; A tiny selected row must keep its own conditional distribution.
  %first_f = call %struct.LmlVec2f @lml_sample_bilinear(%struct.LmlVec2f { float 0.75, float 0.0 }, ptr @tiny_top_f)
  %firstv_f = extractvalue %struct.LmlVec2f %first_f, 0
  %sampleok_f = fcmp oeq float %firstv_f, 0.5
  %last_f = call %struct.LmlVec2f @lml_invert_bilinear_sample(%struct.LmlVec2f { float 0.5, float 1.0 }, ptr @tiny_bottom_f)
  %lastv_f = extractvalue %struct.LmlVec2f %last_f, 0
  %inverseok_f = fcmp oeq float %lastv_f, 0.25
  ; At y=min_normal the left product underflows before the division.
  %inner_f = call %struct.LmlVec2f @lml_invert_bilinear_sample(%struct.LmlVec2f { float f0x1C800000, float f0x00800000 }, ptr @inner_row_f)
  %innerv_f = extractvalue %struct.LmlVec2f %inner_f, 0
  %interiorok_f = fcmp oeq float %innerv_f, f0x012AABAB
  ; The rounded row sums hide the last bit of the CDF comparison.
  %upper_f = call %struct.LmlVec2f @lml_invert_bilinear_sample(%struct.LmlVec2f { float f0x00800000, float f0x00800000 }, ptr @row_upper_f)
  %upperv_f = extractvalue %struct.LmlVec2f %upper_f, 0
  %upperok_f = fcmp oeq float %upperv_f, f0x00000001
  %below_f = call %struct.LmlVec2f @lml_invert_bilinear_sample(%struct.LmlVec2f { float f0x00800000, float f0x00800000 }, ptr @row_below_f)
  %belowv_f = extractvalue %struct.LmlVec2f %below_f, 0
  %belowok_f = fcmp oeq float %belowv_f, 0.0
  %vertical_f = call %struct.LmlVec2f @lml_invert_bilinear_sample(%struct.LmlVec2f { float f0x00800000, float f0x00800000 }, ptr @row_vertical_f)
  %verticalv_f = extractvalue %struct.LmlVec2f %vertical_f, 1
  %verticalok_f = fcmp oeq float %verticalv_f, f0x00000001
  %ok0_f = and i1 %sampleok_f, %inverseok_f
  %ok1_f = and i1 %ok0_f, %interiorok_f
  %ok2_f = and i1 %ok1_f, %upperok_f
  %ok3_f = and i1 %ok2_f, %belowok_f
  %ok4_f = and i1 %ok3_f, %verticalok_f
  %rc_f = zext i1 %ok4_f to i32
  call void @lml_test_record(ptr @t_conditional_rows_f, i32 %rc_f)
  ; A tiny selected row must keep its own conditional distribution.
  %first_d = call %struct.LmlVec2d @lml_sample_bilinear_f64(%struct.LmlVec2d { double 0.75, double 0.0 }, ptr @tiny_top_d)
  %firstv_d = extractvalue %struct.LmlVec2d %first_d, 0
  %sampleok_d = fcmp oeq double %firstv_d, 0.5
  %last_d = call %struct.LmlVec2d @lml_invert_bilinear_sample_f64(%struct.LmlVec2d { double 0.5, double 1.0 }, ptr @tiny_bottom_d)
  %lastv_d = extractvalue %struct.LmlVec2d %last_d, 0
  %inverseok_d = fcmp oeq double %lastv_d, 0.25
  ; At y=min_normal the left product underflows before the division.
  %inner_d = call %struct.LmlVec2d @lml_invert_bilinear_sample_f64(%struct.LmlVec2d { double f0x3230000000000000, double f0x0010000000000000 }, ptr @inner_row_d)
  %innerv_d = extractvalue %struct.LmlVec2d %inner_d, 0
  %interiorok_d = fcmp oeq double %innerv_d, f0x28D5555555555555
  ; The rounded row sums hide the last bit of the CDF comparison.
  %upper_d = call %struct.LmlVec2d @lml_invert_bilinear_sample_f64(%struct.LmlVec2d { double f0x0010000000000000, double f0x0010000000000000 }, ptr @row_upper_d)
  %upperv_d = extractvalue %struct.LmlVec2d %upper_d, 0
  %upperok_d = fcmp oeq double %upperv_d, f0x0000000000000001
  %below_d = call %struct.LmlVec2d @lml_invert_bilinear_sample_f64(%struct.LmlVec2d { double f0x0010000000000000, double f0x0010000000000000 }, ptr @row_below_d)
  %belowv_d = extractvalue %struct.LmlVec2d %below_d, 0
  %belowok_d = fcmp oeq double %belowv_d, 0.0
  %vertical_d = call %struct.LmlVec2d @lml_invert_bilinear_sample_f64(%struct.LmlVec2d { double f0x0010000000000000, double f0x0010000000000000 }, ptr @row_vertical_d)
  %verticalv_d = extractvalue %struct.LmlVec2d %vertical_d, 1
  %verticalok_d = fcmp oeq double %verticalv_d, f0x0000000000000001
  %ok0_d = and i1 %sampleok_d, %inverseok_d
  %ok1_d = and i1 %ok0_d, %interiorok_d
  %ok2_d = and i1 %ok1_d, %upperok_d
  %ok3_d = and i1 %ok2_d, %belowok_d
  %ok4_d = and i1 %ok3_d, %verticalok_d
  %rc_d = zext i1 %ok4_d to i32
  call void @lml_test_record(ptr @t_conditional_rows_d, i32 %rc_d)
  ret void
}

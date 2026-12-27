declare void @lml_test_record(ptr, i32)

@t_distributions = private unnamed_addr constant [48 x i8] c"sampling/inverse CDF, disk and exponential tail\00", align 1
@t_sequences = private unnamed_addr constant [44 x i8] c"sampling/radical inverse, Halton and Morton\00", align 1
@t_sobol = private unnamed_addr constant [33 x i8] c"sampling/SIMD vs scalar FastOwen\00", align 1

define dso_local void @test_sampling_all() nounwind {
entry:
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

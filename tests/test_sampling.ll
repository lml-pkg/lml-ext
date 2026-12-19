declare void @lml_test_record(ptr, i32)

@t_distributions = private unnamed_addr constant [48 x i8] c"sampling/inverse CDF, disk and exponential tail\00", align 1
@t_sequences = private unnamed_addr constant [44 x i8] c"sampling/radical inverse, Halton and Morton\00", align 1
@t_sobol = private unnamed_addr constant [33 x i8] c"sampling/SIMD vs scalar FastOwen\00", align 1

define dso_local void @test_sampling_all() nounwind {
entry:
  %distributions = call i32 @test_distributions()
  call void @lml_test_record(ptr @t_distributions, i32 %distributions)
  %sequences = call i32 @test_sequences()
  call void @lml_test_record(ptr @t_sequences, i32 %sequences)
  %sampling_f32 = call i32 @test_sampling_f32()
  call void @lml_test_record(ptr @t_sampling_f32, i32 %sampling_f32)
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
declare float @lml_radical_inverse(i32, i64)
declare float @lml_radical_inverse_with_base_f32(i64, i64, float, i64) nounwind memory(none)
declare void @lml_halton_lut_init() nounwind
declare float @lml_halton_scrambled_radical_inverse_preinitialized(i32, i64, i32) nounwind
declare float @lml_halton_scrambled_radical_inverse(i32, i64, i32)
declare i64 @lml_encode_morton2(i32, i32)
declare float @lml_sobol_sample(ptr, i64, i32, i32, i32)
declare void @lml_sobol_prepare8(ptr, ptr, ptr)
declare <8 x float> @lml_sobol_sample_block8(ptr, i64, i32, <8 x i32>, i32)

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
  %e = call float @lml_sample_exponential(float 0x3FEFFFFFE0000000, float 1.0)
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
  %r = call float @lml_radical_inverse(i32 0, i64 3)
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
  %pass = and i1 %range_and_morton, %direct
  %res = zext i1 %pass to i32
  ret i32 %res
}

define internal i32 @test_sobol() nounwind {
entry:
  ; Dimension 10, bit 51: exercise the last column of a nonzero block.
  %cell = getelementptr i32, ptr @dirs, i64 571
  store i32 -2147483648, ptr %cell, align 4
  call void @lml_sobol_prepare8(ptr @dirs, ptr @reverse, ptr @seeds)
  %seed = insertelement <8 x i32> zeroinitializer, i32 31, i32 2
  %raw = call <8 x float> @lml_sobol_sample_block8(ptr @reverse, i64 2251799813685248, i32 1, <8 x i32> %seed, i32 0)
  %scr = call <8 x float> @lml_sobol_sample_block8(ptr @reverse, i64 2251799813685248, i32 1, <8 x i32> %seed, i32 1)
  %v = call float @lml_sobol_sample(ptr @dirs, i64 2251799813685248, i32 10, i32 31, i32 2)
  %x = extractelement <8 x float> %raw, i32 2
  %y = extractelement <8 x float> %scr, i32 2
  %a = fcmp oeq float %x, 0.5
  %b = fcmp oeq float %y, %v
  %pass = and i1 %a, %b
  %res = zext i1 %pass to i32
  ret i32 %res
}

@t_sampling_f32 = private unnamed_addr constant [38 x i8] c"sampling/FP32 CDF and radical inverse\00"

@cdf_f32_weights = private constant [3 x float] [float 7.0, float 0.0, float 0.0]
declare i32 @lml_pc1d_init_f32_sequential(ptr, ptr, i32, float, float)
declare float @lml_radical_inverse_indexed_f32(i32, i64)
declare float @lml_owen_scrambled_radical_inverse_f32(i32, i64, i32)
declare float @lml_owen_base3_f32(i64, i32)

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
  %div = fcmp oeq float %integral, 0x4002AAAAA0000000
  %r = call float @lml_radical_inverse_indexed_f32(i32 1, i64 9)
  %digits = fcmp oeq float %r, 0x3FA2F684E0000000
  %a = call float @lml_owen_scrambled_radical_inverse_f32(i32 1, i64 -1, i32 42)
  %b = call float @lml_owen_base3_f32(i64 -1, i32 42)
  %owen = fcmp oeq float %a, %b
  %ab = and i1 %div, %digits
  %all = and i1 %ab, %owen
  %res = zext i1 %all to i32
  ret i32 %res
fail:
  ret i32 0
}

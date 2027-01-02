%struct.LmlBounds3f = type { %struct.LmlVec3f, %struct.LmlVec3f }
declare i64 @lml_nanovdb_active_voxel_count(ptr)
declare void @lml_nanovdb_extrema(ptr, ptr, ptr)
declare float @lml_nanovdb_get_value(ptr, i32, i32, i32)
declare i32 @lml_nanovdb_grid_class(ptr)
declare i32 @lml_nanovdb_grid_type(ptr)
declare void @lml_nanovdb_index_bounds(ptr, ptr, ptr)
declare %struct.LmlBounds3f @lml_nanovdb_world_bounds_f32(ptr)

declare void @lml_test_record(ptr, i32)

@t_raw = private unnamed_addr constant [45 x i8] c"nanovdb/raw tile, negative boundary and bbox\00", align 1
@t_zip = private unnamed_addr constant [27 x i8] c"nanovdb/ZIP and truncation\00", align 1
@t_corrupt = private unnamed_addr constant [29 x i8] c"nanovdb/invalid child offset\00", align 1

@t_cache = private unnamed_addr constant [36 x i8] c"nanovdb/leaf reuse and SIMD padding\00", align 1
@t_zyx = private unnamed_addr constant [28 x i8] c"nanovdb/trilinear zyx order\00", align 1
@t_ymm = private unnamed_addr constant [35 x i8] c"nanovdb/boundary preserves ymm f64\00", align 1
@t_limits = private unnamed_addr constant [30 x i8] c"nanovdb/signed stencil limits\00", align 1
@t_inactive = private unnamed_addr constant [38 x i8] c"nanovdb/inactive values in box maxima\00", align 1
@t_box_safe = private unnamed_addr constant [45 x i8] c"nanovdb/bounded box scan, acc grid and error\00", align 1
@t_f64 = private unnamed_addr constant [33 x i8] c"nanovdb/f64 transform and sample\00", align 1
%struct.LmlVec3d = type { double, double, double }
declare %struct.LmlVec3d @lml_nanovdb_world_to_index_point_f64(ptr, %struct.LmlVec3d)
declare %struct.LmlVec3d @lml_nanovdb_world_to_index_vector_f64(ptr, %struct.LmlVec3d)
declare double @lml_nanovdb_sample_trilinear_world_f64(ptr, %struct.LmlVec3d)
declare double @lml_nanovdb_sample_trilinear_index_f64(ptr, %struct.LmlVec3d)
declare double @lml_nanovdb_sample_trilinear_index_with_accessor_f64(ptr, %struct.LmlVec3d)
declare double @lml_nanovdb_sample_trilinear_prevalidated_f64(ptr, ptr, ptr, i64, double, double, double)
declare double @lml_nanovdb_sample_trilinear_prevalidated_f64x4(ptr, ptr, ptr, i64, <4 x double>)

define dso_local void @test_nanovdb_all() nounwind {
entry:
  %raw = call i32 @test_raw()
  call void @lml_test_record(ptr @t_raw, i32 %raw)
  %zip = call i32 @test_zip()
  call void @lml_test_record(ptr @t_zip, i32 %zip)
  %corrupt = call i32 @test_corrupt()
  call void @lml_test_record(ptr @t_corrupt, i32 %corrupt)
  %cache = call i32 @test_cache()
  call void @lml_test_record(ptr @t_cache, i32 %cache)
  %zyx = call i32 @test_trilinear_zyx()
  call void @lml_test_record(ptr @t_zyx, i32 %zyx)
  %ymm = call i32 @test_boundary_preserves_ymm()
  call void @lml_test_record(ptr @t_ymm, i32 %ymm)
  %f64 = call i32 @test_nanovdb_f64()
  call void @lml_test_record(ptr @t_f64, i32 %f64)
  %limits = call i32 @test_stencil_limits()
  call void @lml_test_record(ptr @t_limits, i32 %limits)
  %inactive = call i32 @test_inactive_max()
  call void @lml_test_record(ptr @t_inactive, i32 %inactive)
  %box_safe = call i32 @test_box_safety()
  call void @lml_test_record(ptr @t_box_safe, i32 %box_safe)
  %null_acc = call i32 @lml_nanovdb_accessor_error(ptr null)
  %na_ok = icmp eq i32 %null_acc, 0
  %na_i = zext i1 %na_ok to i32
  call void @lml_test_record(ptr @t_null_acc, i32 %na_i)
  ret void
}

@t_null_acc = private constant [34 x i8] c"nanovdb/null accessor error guard\00"

; Tiny v32 density grid: a single root tile (0.75) over background 0.25.
; The malformed variant has a child offset past end-of-grid.
%struct.LmlVec3f = type { float, float, float }
@density = private constant [8 x i8] c"density\00"
declare i32 @lml_nanovdb_read_mem(ptr, i64, ptr, ptr)
declare void @lml_nanovdb_free(ptr)
declare void @lml_nanovdb_accessor_init(ptr, ptr)
declare float @lml_nanovdb_accessor_get(ptr, i32, i32, i32)
declare i32 @lml_nanovdb_accessor_error(ptr)
declare float @lml_nanovdb_sample_trilinear_index_with_accessor(ptr, %struct.LmlVec3f)
declare float @lml_nanovdb_max_nonnegative_in_index_box(ptr, ptr, i32, i32, i32, i32, i32, i32)

define internal i32 @check_grid(ptr %src, i64 %len, i1 %corrupt) nounwind {
entry:
  %g = alloca [14 x i64], align 8
  %acc = alloca [9 x i64], align 8
  %lo = alloca [3 x i32], align 4
  %hi = alloca [3 x i32], align 4
  %short = sub i64 %len, 1
  %truncated = call i32 @lml_nanovdb_read_mem(ptr %src, i64 %short, ptr @density, ptr %g)
  call void @lml_nanovdb_free(ptr %g)
  %rc = call i32 @lml_nanovdb_read_mem(ptr %src, i64 %len, ptr @density, ptr %g)
  %ok = icmp eq i32 %rc, 1
  %rejected = icmp eq i32 %truncated, 0
  %ready = and i1 %ok, %rejected
  br i1 %ready, label %probe, label %fail
probe:
  call void @lml_nanovdb_accessor_init(ptr %acc, ptr %g)
  %v = call float @lml_nanovdb_accessor_get(ptr %acc, i32 0, i32 0, i32 0)
  %status = call i32 @lml_nanovdb_accessor_error(ptr %acc)
  %err = icmp ne i32 %status, 0
  %valid = icmp eq i1 %err, %corrupt
  %expect = select i1 %corrupt, float 0.25, float 0.75
  %correct = fcmp oeq float %v, %expect
  %good = and i1 %correct, %valid
  br i1 %good, label %more, label %fail
more:
  br i1 %corrupt, label %success, label %interp
interp:
  ; Grid header and root metadata are independent of the active tile value.
  %type = call i32 @lml_nanovdb_grid_type(ptr %g)
  %class = call i32 @lml_nanovdb_grid_class(ptr %g)
  %active = call i64 @lml_nanovdb_active_voxel_count(ptr %g)
  %world = call %struct.LmlBounds3f @lml_nanovdb_world_bounds_f32(ptr %g)
  %x0 = extractvalue %struct.LmlBounds3f %world, 0, 0
  %origin = fcmp oeq float %x0, 0.0
  %voxel = call float @lml_nanovdb_get_value(ptr %g, i32 0, i32 0, i32 0)
  %tile = fcmp oeq float %voxel, 0.75
  call void @lml_nanovdb_index_bounds(ptr %g, ptr %lo, ptr %hi)
  %lx = load i32, ptr %lo, align 4
  %hx = load i32, ptr %hi, align 4
  %first = icmp eq i32 %lx, 0
  %last = icmp eq i32 %hx, 1
  call void @lml_nanovdb_extrema(ptr %g, ptr %lo, ptr %hi)
  %max = load float, ptr %hi, align 4
  %stats = fcmp oeq float %max, 0.0
  %is_float = icmp eq i32 %type, 1
  %fog = icmp eq i32 %class, 2
  %count = icmp eq i64 %active, 8
  %format = and i1 %is_float, %fog
  %header = and i1 %format, %count
  %extent = and i1 %first, %last
  %bbox = and i1 %origin, %extent
  %meta = and i1 %header, %bbox
  %content = and i1 %tile, %stats
  %fields = and i1 %meta, %content
  %i = call float @lml_nanovdb_sample_trilinear_index_with_accessor(ptr %acc, %struct.LmlVec3f {float -0.5, float 0.0, float 0.0})
  %m = call float @lml_nanovdb_max_nonnegative_in_index_box(ptr %g, ptr %acc, i32 0, i32 0, i32 0, i32 1, i32 1, i32 1)
  %a = fcmp oeq float %i, 0.5
  %b = fcmp oeq float %m, 0.75
  %sample_ok = and i1 %a, %b
  %pass = and i1 %sample_ok, %fields
  br i1 %pass, label %success, label %fail
success:
  call void @lml_nanovdb_free(ptr %g)
  ret i32 1
fail:
  call void @lml_nanovdb_free(ptr %g)
  ret i32 0
}

@raw = private constant [1032 x i8] c"\4E\61\6E\6F\56\44\42\30\00\00\00\04\01\00\00\00\40\03\00\00\00\00\00\00\40\03\00\00\00\00\00\00\18\02\08\6C\5A\08\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\08\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\64\65\6E\73\69\74\79\00\4E\61\6E\6F\56\44\42\30\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\01\00\00\00\40\03\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\80\3F\00\00\00\00\00\00\00\00\00\00\00\00\00\00\80\3F\00\00\00\00\00\00\00\00\00\00\00\00\00\00\80\3F\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\02\00\00\00\01\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\40\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\08\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\01\00\00\00\01\00\00\00\01\00\00\00\01\00\00\00\00\00\80\3E\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\01\00\00\00\00\00\40\3F\00\00\00\00\00\00\00\00", align 8
define internal i32 @test_raw() nounwind {
entry:
  %rc = call i32 @check_grid(ptr @raw, i64 1032, i1 false)
  ret i32 %rc
}

@zip = private constant [270 x i8] c"\4E\61\6E\6F\56\44\42\30\00\00\00\04\01\00\01\00\40\03\00\00\00\00\00\00\46\00\00\00\00\00\00\00\18\02\08\6C\5A\08\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\08\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\64\65\6E\73\69\74\79\00\3E\00\00\00\00\00\00\00\78\9C\F3\4B\CC\CB\0F\73\71\32\60\C0\02\18\19\18\18\1C\98\B1\C9\8C\02\EC\A0\C1\9E\34\FE\C8\05\4C\D0\F4\45\2E\70\20\20\CF\81\45\8C\11\0D\33\30\34\D8\91\6A\2F\44\9F\03\3C\1E\01\D2\E0\06\A7", align 8
define internal i32 @test_zip() nounwind {
entry:
  %rc = call i32 @check_grid(ptr @zip, i64 270, i1 false)
  ret i32 %rc
}

@corrupt = private constant [274 x i8] c"\4E\61\6E\6F\56\44\42\30\00\00\00\04\01\00\01\00\40\03\00\00\00\00\00\00\4A\00\00\00\00\00\00\00\18\02\08\6C\5A\08\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\08\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\64\65\6E\73\69\74\79\00\42\00\00\00\00\00\00\00\78\9C\F3\4B\CC\CB\0F\73\71\32\60\C0\02\18\19\18\18\1C\98\B1\C9\8C\02\EC\A0\C1\9E\34\FE\C8\05\4C\D0\F4\45\2E\70\20\20\CF\81\45\8C\11\0D\33\30\34\D8\11\6B\DF\02\24\33\18\18\1C\E0\F1\08\00\E1\E0\07\47", align 8
define internal i32 @test_corrupt() nounwind {
entry:
  %rc = call i32 @check_grid(ptr @corrupt, i64 274, i1 true)
  ret i32 %rc
}

; Same grid with root -> upper -> lower -> leaf at the origin. The first
; two values along z are 0.25 and 0.75; all other values are zero.
@leaf_file = private constant [628 x i8] c"\4E\61\6E\6F\56\44\42\30\00\00\00\04\01\00\01\00\20\B0\04\00\00\00\00\00\AC\01\00\00\00\00\00\00\18\02\08\6C\5A\08\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\08\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\64\65\6E\73\69\74\79\00\A4\01\00\00\00\00\00\00\78\DA\ED\DA\BB\0D\C2\30\10\00\D0\0B\A1\60\8C\8C\C0\04\89\85\A8\29\A9\61\01\B2\42\0A\06\62\44\5C\50\04\C4\C7\20\3A\BF\27\5D\61\59\BA\93\EE\AE\B2\BC\3B\9E\C6\FD\76\B3\8E\27\9A\1C\DD\65\19\94\9A\86\EF\CE\F5\5A\DC\F6\EB\57\E9\C3\FD\EA\C5\3E\CF\23\CF\A3\2F\AD\77\98\E5\C8\D5\CD\11\00\00\00\88\B8\7B\2F\00\00\00\00\6A\96\3A\FF\6B\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\28\D7\68\01\6F\A4\B3\1E\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\C0\A3\F6\EF\19\A7\3E\22\0D\3A\0B\00\F5\B8\02\16\58\0A\02"
declare float @lml_nanovdb_sample_trilinear_prevalidated_f32x4(ptr, ptr, ptr, i64, <4 x float>)

declare void @lml_nanovdb_world_bounds_f64(ptr, ptr, ptr)
declare %struct.LmlVec3f @lml_nanovdb_world_to_index_point(ptr, %struct.LmlVec3f)
declare %struct.LmlVec3f @lml_nanovdb_world_to_index_vector(ptr, %struct.LmlVec3f)
declare float @lml_nanovdb_sample_trilinear_index(ptr, %struct.LmlVec3f)
declare float @lml_nanovdb_sample_trilinear_world(ptr, %struct.LmlVec3f)
declare float @lml_nanovdb_sample_trilinear_prevalidated_f32(ptr, ptr, ptr, i64, float, float, float)

; Give the synthetic grid a world-space offset without changing the index values.
%struct.LmlNanoVDBGrid = type { ptr, i64, i64, i32, i32, i32, float, [9 x float], [3 x float], i64, ptr, i32, i32 }

define internal i1 @test_volume_spaces(ptr %g, ptr %acc, ptr %data, i64 %len) nounwind {
entry:
  %lo = alloca [3 x double], align 8
  %hi = alloca [3 x double], align 8
  ; The world bounds are six packed doubles, starting at byte 560.
  %min = getelementptr i8, ptr %data, i64 560
  %max = getelementptr i8, ptr %data, i64 600
  store double -2.000000000931322574615478515625, ptr %min, align 1
  store double 5.125, ptr %max, align 1
  call void @lml_nanovdb_world_bounds_f64(ptr %g, ptr %lo, ptr %hi)
  %end = getelementptr double, ptr %hi, i64 2
  %first = load double, ptr %lo, align 8
  %last = load double, ptr %end, align 8
  %left = fcmp oeq double %first, -2.000000000931322574615478515625
  %right = fcmp oeq double %last, 5.125
  %bounds = and i1 %left, %right
  %tz = getelementptr %struct.LmlNanoVDBGrid, ptr %g, i32 0, i32 8, i32 2
  store float 4.0, ptr %tz, align 4
  %world = insertvalue %struct.LmlVec3f zeroinitializer, float 4.5, 2
  %p = call %struct.LmlVec3f @lml_nanovdb_world_to_index_point(ptr %g, %struct.LmlVec3f %world)
  %v = call %struct.LmlVec3f @lml_nanovdb_world_to_index_vector(ptr %g, %struct.LmlVec3f %world)
  %pz = extractvalue %struct.LmlVec3f %p, 2
  %vz = extractvalue %struct.LmlVec3f %v, 2
  %point = fcmp oeq float %pz, 0.5
  %vector = fcmp oeq float %vz, 4.5
  %coords = and i1 %point, %vector
  %idx = call float @lml_nanovdb_sample_trilinear_index(ptr %g, %struct.LmlVec3f %p)
  %w = call float @lml_nanovdb_sample_trilinear_world(ptr %g, %struct.LmlVec3f %world)
  %s = call float @lml_nanovdb_sample_trilinear_prevalidated_f32(ptr %acc, ptr %g, ptr %data, i64 %len, float 0.0, float 0.0, float 0.5)
  %iok = fcmp oeq float %idx, 0.5
  %wok = fcmp oeq float %w, 0.5
  %sok = fcmp oeq float %s, 0.5
  %match = and i1 %iok, %wok
  %samples = and i1 %match, %sok
  %transform = and i1 %coords, %bounds
  %result = and i1 %transform, %samples
  ret i1 %result
}

define internal i32 @test_cache() nounwind {
entry:
  %grid = alloca [14 x i64], align 8
  %acc = alloca [9 x i64], align 8
  %opened = call i32 @lml_nanovdb_read_mem(ptr @leaf_file, i64 628, ptr @density, ptr %grid)
  %ok = icmp eq i32 %opened, 1
  br i1 %ok, label %sample, label %fail
sample:
  call void @lml_nanovdb_accessor_init(ptr %acc, ptr %grid)
  %data = load ptr, ptr %grid, align 8
  %len_p = getelementptr i64, ptr %grid, i64 1
  %len = load i64, ptr %len_p, align 8
  %a = call float @lml_nanovdb_sample_trilinear_prevalidated_f32x4(ptr %acc, ptr %grid, ptr %data, i64 %len, <4 x float> <float 0.0, float 0.0, float 0.5, float f0x7FC00000>)
  %b = call float @lml_nanovdb_accessor_get(ptr %acc, i32 0, i32 0, i32 1)
  %c = call float @lml_nanovdb_sample_trilinear_index_with_accessor(ptr %acc, %struct.LmlVec3f {float 0.0, float 0.0, float 0.25})
  %spaces = call i1 @test_volume_spaces(ptr %grid, ptr %acc, ptr %data, i64 %len)
  %err = call i32 @lml_nanovdb_accessor_error(ptr %acc)
  %aok = fcmp oeq float %a, 0.5
  %bok = fcmp oeq float %b, 0.75
  %cok = fcmp oeq float %c, 0.375
  %clean = icmp eq i32 %err, 0
  %ab = and i1 %aok, %bok
  %cc = and i1 %cok, %clean
  %cache_ok = and i1 %ab, %cc
  %good = and i1 %cache_ok, %spaces
  %status = zext i1 %good to i32
  call void @lml_nanovdb_free(ptr %grid)
  ret i32 %status
fail:
  ret i32 0
}

; Pin NanoVDB's SampleFromVoxels<FloatTree, 1, false> Z->Y->X FMA order on
; both an interior leaf cell and a single-axis x=7 face boundary.
define internal i32 @test_trilinear_zyx() nounwind {
entry:
  %grid = alloca [14 x i64], align 8
  %acc = alloca [9 x i64], align 8
  %opened = call i32 @lml_nanovdb_read_mem(ptr @leaf_file, i64 628, ptr @density, ptr %grid)
  %ok = icmp eq i32 %opened, 1
  br i1 %ok, label %go, label %fail
go:
  call void @lml_nanovdb_accessor_init(ptr %acc, ptr %grid)
  %data = load ptr, ptr %grid, align 8
  %len_p = getelementptr i64, ptr %grid, i64 1
  %len = load i64, ptr %len_p, align 8
  %vals = getelementptr i8, ptr %data, i64 305184
  ; Interior cell (0,0,0)..(1,1,1): v000..v111 = 0.1, 0.7, 0.3, 0.9, 0.2, 0.6, 0.8, 0.4
  %p000 = getelementptr float, ptr %vals, i64 0
  %p001 = getelementptr float, ptr %vals, i64 1
  %p010 = getelementptr float, ptr %vals, i64 8
  %p011 = getelementptr float, ptr %vals, i64 9
  %p100 = getelementptr float, ptr %vals, i64 64
  %p101 = getelementptr float, ptr %vals, i64 65
  %p110 = getelementptr float, ptr %vals, i64 72
  %p111 = getelementptr float, ptr %vals, i64 73
  store float f0x3DCCCCCD, ptr %p000, align 4
  store float f0x3F333333, ptr %p001, align 4
  store float f0x3E99999A, ptr %p010, align 4
  store float f0x3F666666, ptr %p011, align 4
  store float f0x3E4CCCCD, ptr %p100, align 4
  store float f0x3F19999A, ptr %p101, align 4
  store float f0x3F4CCCCD, ptr %p110, align 4
  store float f0x3ECCCCCD, ptr %p111, align 4
  ; Single-axis face cell (7,0,0)..(8,1,1) against background 0.0 at x=8
  %f000 = getelementptr float, ptr %vals, i64 448
  %f001 = getelementptr float, ptr %vals, i64 449
  %f010 = getelementptr float, ptr %vals, i64 456
  %f011 = getelementptr float, ptr %vals, i64 457
  store float f0x3DCCCCCD, ptr %f000, align 4
  store float f0x3F333333, ptr %f001, align 4
  store float f0x3E99999A, ptr %f010, align 4
  store float f0x3F666666, ptr %f011, align 4
  %s_in = call float @lml_nanovdb_sample_trilinear_prevalidated_f32x4(ptr %acc, ptr %grid, ptr %data, i64 %len, <4 x float> <float 0.125, float 0.375, float 0.625, float 0.0>)
  %s_fc = call float @lml_nanovdb_sample_trilinear_prevalidated_f32x4(ptr %acc, ptr %grid, ptr %data, i64 %len, <4 x float> <float 7.125, float 0.375, float 0.625, float 0.0>)
  %ok_in = fcmp oeq float %s_in, f0x3F0ACCCC
  %ok_fc = fcmp oeq float %s_fc, f0x3EF66665
  %both = and i1 %ok_in, %ok_fc
  %status = zext i1 %both to i32
  call void @lml_nanovdb_free(ptr %grid)
  ret i32 %status
fail:
  ret i32 0
}

; Regression for LLVM x86 preserve_allcc + AVX2 vzeroupper clobbering upper YMM
; lanes (2..3 of <4 x double>) across cold leaf-boundary / multi-axis slow paths.
define internal <4 x double> @sample_with_live_ymm(ptr %acc, ptr %grid, ptr %data, i64 %len, <4 x float> %pos, <4 x double> %live) nounwind noinline {
entry:
  %s = call float @lml_nanovdb_sample_trilinear_prevalidated_f32x4(ptr %acc, ptr %grid, ptr %data, i64 %len, <4 x float> %pos)
  %sd = fpext float %s to double
  %v0 = insertelement <4 x double> poison, double %sd, i32 0
  %vs = shufflevector <4 x double> %v0, <4 x double> poison, <4 x i32> zeroinitializer
  %out = fadd <4 x double> %live, %vs
  ret <4 x double> %out
}

define internal i32 @test_boundary_preserves_ymm() nounwind {
entry:
  %grid = alloca [14 x i64], align 8
  %acc = alloca [9 x i64], align 8
  %live_p = alloca <4 x double>, align 32
  %opened = call i32 @lml_nanovdb_read_mem(ptr @leaf_file, i64 628, ptr @density, ptr %grid)
  %ok = icmp eq i32 %opened, 1
  br i1 %ok, label %go, label %fail
go:
  call void @lml_nanovdb_accessor_init(ptr %acc, ptr %grid)
  %data = load ptr, ptr %grid, align 8
  %len_p = getelementptr i64, ptr %grid, i64 1
  %len = load i64, ptr %len_p, align 8
  store volatile <4 x double> <double 10.0, double 20.0, double 30.0, double 40.0>, ptr %live_p, align 32
  %live0 = load volatile <4 x double>, ptr %live_p, align 32
  ; 1-axis leaf boundary (x=7 -> @nvdb_trilinear_boundary_slow)
  %r1 = call <4 x double> @sample_with_live_ymm(ptr %acc, ptr %grid, ptr %data, i64 %len, <4 x float> <float 7.25, float 0.25, float 0.25, float 0.0>, <4 x double> %live0)
  ; 3-axis leaf corner (x=y=z=7 -> @nvdb_trilinear_multi_slow)
  %r2 = call <4 x double> @sample_with_live_ymm(ptr %acc, ptr %grid, ptr %data, i64 %len, <4 x float> <float 7.25, float 7.25, float 7.25, float 0.0>, <4 x double> %r1)
  ; Leaf-miss path (x=16 -> @nvdb_probe_leaf_vals_slow)
  %r3 = call <4 x double> @sample_with_live_ymm(ptr %acc, ptr %grid, ptr %data, i64 %len, <4 x float> <float 16.25, float 0.25, float 0.25, float 0.0>, <4 x double> %r2)
  %e0 = extractelement <4 x double> %r3, i32 0
  %e1 = extractelement <4 x double> %r3, i32 1
  %e2 = extractelement <4 x double> %r3, i32 2
  %e3 = extractelement <4 x double> %r3, i32 3
  %ok0 = fcmp oeq double %e0, 10.0
  %ok1 = fcmp oeq double %e1, 20.0
  %ok2 = fcmp oeq double %e2, 30.0
  %ok3 = fcmp oeq double %e3, 40.0
  %a0 = and i1 %ok0, %ok1
  %a1 = and i1 %ok2, %ok3
  %good = and i1 %a0, %a1
  %status = zext i1 %good to i32
  call void @lml_nanovdb_free(ptr %grid)
  ret i32 %status
fail:
  ret i32 0
}

; ISS-46: Verify true FP64 mInvMatD/mVecD transforms and FP64 trilinear sampling
; at large world coordinates (1000000.0 + 2^-10) where FP32 loses the fraction.
define internal i32 @test_nanovdb_f64() nounwind {
entry:
  %grid = alloca [14 x i64], align 8
  %acc = alloca [9 x i64], align 8
  %opened = call i32 @lml_nanovdb_read_mem(ptr @leaf_file, i64 628, ptr @density, ptr %grid)
  %ok = icmp eq i32 %opened, 1
  br i1 %ok, label %go, label %fail
go:
  call void @lml_nanovdb_accessor_init(ptr %acc, ptr %grid)
  %data = load ptr, ptr %grid, align 8
  %len_p = getelementptr i64, ptr %grid, i64 1
  %len = load i64, ptr %len_p, align 8
  %dm0 = getelementptr i8, ptr %data, i64 456
  %dm4 = getelementptr i8, ptr %data, i64 488
  %dm8 = getelementptr i8, ptr %data, i64 520
  %dvz = getelementptr i8, ptr %data, i64 544
  store double 1.0, ptr %dm0, align 1
  store double 1.0, ptr %dm4, align 1
  store double 1.0, ptr %dm8, align 1
  store double 1000000.0, ptr %dvz, align 1
  %wp_h = insertvalue %struct.LmlVec3d zeroinitializer, double 1000000.5, 2
  %ip_h = call %struct.LmlVec3d @lml_nanovdb_world_to_index_point_f64(ptr %grid, %struct.LmlVec3d %wp_h)
  %ip_hz = extractvalue %struct.LmlVec3d %ip_h, 2
  %ok_iph = fcmp oeq double %ip_hz, 0.5
  ; World z = 1000000.0 + 2^-10 -> index z = 2^-10 (vanishes in FP32, exact in FP64)
  %wp_t = insertvalue %struct.LmlVec3d zeroinitializer, double f0x412E848000800000, 2
  %ip_t = call %struct.LmlVec3d @lml_nanovdb_world_to_index_point_f64(ptr %grid, %struct.LmlVec3d %wp_t)
  %ip_tz = extractvalue %struct.LmlVec3d %ip_t, 2
  %ok_ipt = fcmp oeq double %ip_tz, f0x3F50000000000000
  %vec = call %struct.LmlVec3d @lml_nanovdb_world_to_index_vector_f64(ptr %grid, %struct.LmlVec3d %wp_t)
  %vec_z = extractvalue %struct.LmlVec3d %vec, 2
  %ok_vec = fcmp oeq double %vec_z, f0x412E848000800000
  ; Trilinear world sample at tiny offset: 0.25 + 2^-10 * (0.75 - 0.25) = 0.25 + 2^-11
  %sw = call double @lml_nanovdb_sample_trilinear_world_f64(ptr %grid, %struct.LmlVec3d %wp_t)
  %si = call double @lml_nanovdb_sample_trilinear_index_f64(ptr %grid, %struct.LmlVec3d %ip_t)
  %sa = call double @lml_nanovdb_sample_trilinear_index_with_accessor_f64(ptr %acc, %struct.LmlVec3d %ip_t)
  %scalar = call double @lml_nanovdb_sample_trilinear_prevalidated_f64(ptr %acc, ptr %grid, ptr %data, i64 %len, double 0.0, double 0.0, double f0x3F50000000000000)
  %sp = call double @lml_nanovdb_sample_trilinear_prevalidated_f64x4(ptr %acc, ptr %grid, ptr %data, i64 %len, <4 x double> <double 0.0, double 0.0, double f0x3F50000000000000, double f0x7FF8000000000000>)
  %ok_sw = fcmp oeq double %sw, f0x3FD0080000000000
  %ok_si = fcmp oeq double %si, f0x3FD0080000000000
  %ok_sa = fcmp oeq double %sa, f0x3FD0080000000000
  %ok_scalar = fcmp oeq double %scalar, f0x3FD0080000000000
  %same = fcmp oeq double %sp, %scalar
  %ok_sp = and i1 %ok_scalar, %same
  %sb = call double @lml_nanovdb_sample_trilinear_prevalidated_f64x4(ptr %acc, ptr %grid, ptr %data, i64 %len, <4 x double> <double 0.0, double 0.0, double 7.25, double 0.0>)
  %ok_sb = fcmp oeq double %sb, 0.0
  ; Fallback when mInvMatD is zero: uses fpext(inv_mat_f, vec_f)
  store double 0.0, ptr %dm0, align 1
  store double 0.0, ptr %dm4, align 1
  store double 0.0, ptr %dm8, align 1
  %tzp = getelementptr %struct.LmlNanoVDBGrid, ptr %grid, i32 0, i32 8, i32 2
  store float 4.0, ptr %tzp, align 4
  %wp_fb = insertvalue %struct.LmlVec3d zeroinitializer, double 4.5, 2
  %ip_fb = call %struct.LmlVec3d @lml_nanovdb_world_to_index_point_f64(ptr %grid, %struct.LmlVec3d %wp_fb)
  %ip_fbz = extractvalue %struct.LmlVec3d %ip_fb, 2
  %ok_fb = fcmp oeq double %ip_fbz, 0.5
  call void @lml_nanovdb_free(ptr %grid)
  %a0 = and i1 %ok_iph, %ok_ipt
  %a1 = and i1 %ok_vec, %ok_sw
  %a2 = and i1 %ok_si, %ok_sa
  %a3 = and i1 %ok_sp, %ok_sb
  %a01 = and i1 %a0, %a1
  %a23 = and i1 %a2, %a3
  %a03 = and i1 %a01, %a23
  %all = and i1 %a03, %ok_fb
  %res = zext i1 %all to i32
  ret i32 %res
fail:
  ret i32 0
}

declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)

; Move the sole constant tile to one end of an axis before building its hash.
; Its value (0.75) must be distinguishable from the background (0.25).
define internal i1 @check_stencil_limit(i32 %axis, i1 %high) nounwind {
entry:
  %file = alloca [1032 x i8], align 8
  %grid = alloca %struct.LmlNanoVDBGrid, align 8
  %acc = alloca [9 x i64], align 8
  call void @llvm.memcpy.p0.p0.i64(ptr %file, ptr @raw, i64 1032, i1 false)
  %axis64 = zext i32 %axis to i64
  %offset = mul i64 %axis64, 21
  %shift = sub i64 42, %offset
  %slot = select i1 %high, i64 524287, i64 524288
  %key = shl i64 %slot, %shift
  %keyp = getelementptr i8, ptr %file, i64 1000
  store i64 %key, ptr %keyp, align 8
  %opened = call i32 @lml_nanovdb_read_mem(ptr %file, i64 1032, ptr @density, ptr %grid)
  %ok = icmp eq i32 %opened, 1
  br i1 %ok, label %sample, label %fail

sample:
  call void @lml_nanovdb_accessor_init(ptr %acc, ptr %grid)
  %data = load ptr, ptr %grid, align 8
  ; FP32 rounds INT_MAX to 2^31. In both precisions the preceding
  ; representable position is the final one with a complete stencil.
  %in32 = select i1 %high, float f0x4EFFFFFF, float f0xCF000000
  %out32 = select i1 %high, float f0x4F000000, float f0xCF000001
  %in64 = select i1 %high, double f0x41DFFFFFFFBFFFFF, double f0xC1E0000000000000
  %out64 = select i1 %high, double f0x41DFFFFFFFC00000, double f0xC1E0000000000001
  %p32 = insertelement <4 x float> zeroinitializer, float %in32, i32 %axis
  %q32 = insertelement <4 x float> zeroinitializer, float %out32, i32 %axis
  %p64 = insertelement <4 x double> zeroinitializer, double %in64, i32 %axis
  %q64 = insertelement <4 x double> zeroinitializer, double %out64, i32 %axis
  %a = call float @lml_nanovdb_sample_trilinear_prevalidated_f32x4(ptr %acc, ptr %grid, ptr %data, i64 832, <4 x float> %p32)
  %b = call float @lml_nanovdb_sample_trilinear_prevalidated_f32x4(ptr %acc, ptr %grid, ptr %data, i64 832, <4 x float> %q32)
  %c = call double @lml_nanovdb_sample_trilinear_prevalidated_f64x4(ptr %acc, ptr %grid, ptr %data, i64 832, <4 x double> %p64)
  %d = call double @lml_nanovdb_sample_trilinear_prevalidated_f64x4(ptr %acc, ptr %grid, ptr %data, i64 832, <4 x double> %q64)
  %aok = fcmp oeq float %a, 0.75
  %bok = fcmp oeq float %b, 0.25
  %cok = fcmp oeq double %c, 0.75
  %dok = fcmp oeq double %d, 0.25
  %fp32 = and i1 %aok, %bok
  %fp64 = and i1 %cok, %dok
  %both = and i1 %fp32, %fp64
  %nan = call float @lml_nanovdb_sample_trilinear_prevalidated_f32(ptr %acc, ptr %grid, ptr %data, i64 832, float f0x7FC00000, float 0.0, float 0.0)
  %inf = call double @lml_nanovdb_sample_trilinear_prevalidated_f64(ptr %acc, ptr %grid, ptr %data, i64 832, double 0.0, double f0x7FF0000000000000, double 0.0)
  %nanok = fcmp oeq float %nan, 0.25
  %infok = fcmp oeq double %inf, 0.25
  %nonfinite = and i1 %nanok, %infok
  %all = and i1 %both, %nonfinite
  call void @lml_nanovdb_free(ptr %grid)
  ret i1 %all

fail:
  ret i1 false
}

define internal i32 @test_stencil_limits() nounwind {
entry:
  br label %axes

axes:
  %axis = phi i32 [ 0, %entry ], [ %next, %axes ]
  %passed = phi i1 [ true, %entry ], [ %all, %axes ]
  %lo = call i1 @check_stencil_limit(i32 %axis, i1 false)
  %hi = call i1 @check_stencil_limit(i32 %axis, i1 true)
  %both = and i1 %lo, %hi
  %all = and i1 %passed, %both
  %next = add i32 %axis, 1
  %done = icmp eq i32 %next, 3
  br i1 %done, label %end, label %axes

end:
  %result = zext i1 %all to i32
  ret i32 %result
}

; Active-value statistics cannot bound inactive values or constant tiles.
; Each nested box encounters a new maximum at a different tree level.
define internal i32 @test_inactive_max() nounwind {
entry:
  %grid = alloca %struct.LmlNanoVDBGrid, align 8
  %acc = alloca [9 x i64], align 8
  %opened = call i32 @lml_nanovdb_read_mem(ptr @leaf_file, i64 628, ptr @density, ptr %grid)
  %ok = icmp eq i32 %opened, 1
  br i1 %ok, label %sample, label %fail

sample:
  %data = load ptr, ptr %grid, align 8
  %flags = getelementptr i8, ptr %data, i64 20
  store i32 4, ptr %flags, align 1
  %leaf = getelementptr i8, ptr %data, i64 305088
  %lower = getelementptr i8, ptr %data, i64 271232
  %upper = getelementptr i8, ptr %data, i64 832
  %lf = getelementptr i8, ptr %leaf, i64 15
  %lm = getelementptr i8, ptr %leaf, i64 16
  %lx = getelementptr i8, ptr %leaf, i64 84
  %lfv = getelementptr i8, ptr %leaf, i64 1120
  store i8 2, ptr %lf, align 1
  store i64 3, ptr %lm, align 1
  store float 0.75, ptr %lx, align 1
  store float 7.0, ptr %lfv, align 1
  %lo_flags = getelementptr i8, ptr %lower, i64 24
  %lo_max = getelementptr i8, ptr %lower, i64 1060
  %lo_tile = getelementptr i8, ptr %lower, i64 1096
  store i64 2, ptr %lo_flags, align 1
  store float 0.75, ptr %lo_max, align 1
  store float 8.0, ptr %lo_tile, align 1
  %up_flags = getelementptr i8, ptr %upper, i64 24
  %up_max = getelementptr i8, ptr %upper, i64 8228
  %up_tile = getelementptr i8, ptr %upper, i64 8264
  store i64 2, ptr %up_flags, align 1
  store float 0.75, ptr %up_max, align 1
  store float 9.0, ptr %up_tile, align 1
  call void @lml_nanovdb_accessor_init(ptr %acc, ptr %grid)
  %value = call float @lml_nanovdb_accessor_get(ptr %acc, i32 4, i32 0, i32 0)
  %m0 = call float @lml_nanovdb_max_nonnegative_in_index_box(ptr %grid, ptr %acc, i32 0, i32 0, i32 0, i32 7, i32 7, i32 7)
  %m1 = call float @lml_nanovdb_max_nonnegative_in_index_box(ptr %grid, ptr %acc, i32 0, i32 0, i32 0, i32 127, i32 127, i32 127)
  %m2 = call float @lml_nanovdb_max_nonnegative_in_index_box(ptr %grid, ptr %acc, i32 0, i32 0, i32 0, i32 4095, i32 4095, i32 4095)
  ; An empty region within the child is zero. Only a missing root tile
  ; contributes the nonzero background.
  %m3 = call float @lml_nanovdb_max_nonnegative_in_index_box(ptr %grid, ptr %acc, i32 4095, i32 0, i32 0, i32 4095, i32 0, i32 0)
  %m4 = call float @lml_nanovdb_max_nonnegative_in_index_box(ptr %grid, ptr %acc, i32 4095, i32 0, i32 0, i32 4096, i32 0, i32 0)
  %okv = fcmp oeq float %value, 7.0
  %ok0 = fcmp oeq float %m0, %value
  %ok1 = fcmp oeq float %m1, 8.0
  %ok2 = fcmp oeq float %m2, 9.0
  %ok3 = fcmp oeq float %m3, 0.0
  %ok4 = fcmp oeq float %m4, 0.25
  %l = and i1 %okv, %ok0
  %u = and i1 %ok1, %ok2
  %r = and i1 %ok3, %ok4
  %child = and i1 %l, %u
  %all = and i1 %child, %r
  %result = zext i1 %all to i32
  call void @lml_nanovdb_free(ptr %grid)
  ret i32 %result

fail:
  ret i32 0
}

define internal i32 @test_box_safety() nounwind {
entry:
  %ga = alloca %struct.LmlNanoVDBGrid, align 8
  %gb = alloca %struct.LmlNanoVDBGrid, align 8
  %gc = alloca %struct.LmlNanoVDBGrid, align 8
  %acc_a = alloca [9 x i64], align 8
  %acc_c = alloca [9 x i64], align 8
  %oa = call i32 @lml_nanovdb_read_mem(ptr @leaf_file, i64 628, ptr @density, ptr %ga)
  %ob = call i32 @lml_nanovdb_read_mem(ptr @raw, i64 1032, ptr @density, ptr %gb)
  %oc = call i32 @lml_nanovdb_read_mem(ptr @corrupt, i64 274, ptr @density, ptr %gc)
  %ok_a = icmp eq i32 %oa, 1
  %ok_b = icmp eq i32 %ob, 1
  %ok_c = icmp eq i32 %oc, 1
  %ok_ab = and i1 %ok_a, %ok_b
  %ok_all = and i1 %ok_ab, %ok_c
  br i1 %ok_all, label %run, label %cleanup_fail

run:
  call void @lml_nanovdb_accessor_init(ptr %acc_a, ptr %ga)
  ; 1. Huge [INT32_MIN, INT32_MAX]^3 box must scan the root table in O(tiles) time.
  %m_huge = call float @lml_nanovdb_max_nonnegative_in_index_box(ptr %ga, ptr %acc_a, i32 -2147483648, i32 -2147483648, i32 -2147483648, i32 2147483647, i32 2147483647, i32 2147483647)
  %m_miss = call float @lml_nanovdb_max_nonnegative_in_index_box(ptr %ga, ptr %acc_a, i32 -2147483648, i32 -2147483648, i32 -2147483648, i32 -4097, i32 -4097, i32 -4097)
  ; 2. Prime acc_a's upper-node cache on ga (307 KiB), then pass acc_a with gb (832 B).
  %m_prime = call float @lml_nanovdb_max_nonnegative_in_index_box(ptr %ga, ptr %acc_a, i32 0, i32 0, i32 0, i32 7, i32 7, i32 7)
  %m_xgrid = call float @lml_nanovdb_max_nonnegative_in_index_box(ptr %gb, ptr %acc_a, i32 0, i32 0, i32 0, i32 7, i32 7, i32 7)
  %err_a = call i32 @lml_nanovdb_accessor_error(ptr %acc_a)
  ; 3. Corrupt child offset must set acc_c error on both small-box and root-scan paths.
  call void @lml_nanovdb_accessor_init(ptr %acc_c, ptr %gc)
  %m_c1 = call float @lml_nanovdb_max_nonnegative_in_index_box(ptr %gc, ptr %acc_c, i32 0, i32 0, i32 0, i32 7, i32 7, i32 7)
  %err_c1 = call i32 @lml_nanovdb_accessor_error(ptr %acc_c)
  call void @lml_nanovdb_accessor_init(ptr %acc_c, ptr %gc)
  %m_c2 = call float @lml_nanovdb_max_nonnegative_in_index_box(ptr %gc, ptr %acc_c, i32 -8192, i32 0, i32 0, i32 8192, i32 0, i32 0)
  %err_c2 = call i32 @lml_nanovdb_accessor_error(ptr %acc_c)
  call void @lml_nanovdb_free(ptr %ga)
  call void @lml_nanovdb_free(ptr %gb)
  call void @lml_nanovdb_free(ptr %gc)
  %k0 = fcmp oeq float %m_huge, 0.75
  %k1 = fcmp oeq float %m_miss, 0.25
  %k2 = fcmp oeq float %m_prime, 0.75
  %k3 = fcmp oeq float %m_xgrid, 0.75
  %k4 = icmp eq i32 %err_a, 0
  %k5 = fcmp oeq float %m_c1, 0.25
  %k6 = icmp ne i32 %err_c1, 0
  %k7 = fcmp oeq float %m_c2, 0.25
  %k8 = icmp ne i32 %err_c2, 0
  %p0 = and i1 %k0, %k1
  %p1 = and i1 %k2, %k3
  %p2 = and i1 %k4, %k5
  %p3 = and i1 %k6, %k7
  %p01 = and i1 %p0, %p1
  %p23 = and i1 %p2, %p3
  %p03 = and i1 %p01, %p23
  %pass = and i1 %p03, %k8
  %res = zext i1 %pass to i32
  ret i32 %res

cleanup_fail:
  call void @lml_nanovdb_free(ptr %ga)
  call void @lml_nanovdb_free(ptr %gb)
  call void @lml_nanovdb_free(ptr %gc)
  ret i32 0
}

declare void @lml_test_record(ptr, i32)

@t_loop = private unnamed_addr constant [52 x i8] c"mesh/Loop boundary, limit surface and invalid index\00", align 1
@t_refine = private unnamed_addr constant [33 x i8] c"mesh/shared midpoint without UVs\00", align 1
@t_displace = private unnamed_addr constant [45 x i8] c"mesh/channel mean, normals and inherited IDs\00", align 1

@t_range = private unnamed_addr constant [40 x i8] c"mesh/scaled edges and rounded midpoints\00"
@t_height = private unnamed_addr constant [38 x i8] c"mesh/finite HDR mean and repeated UVs\00"

define dso_local void @test_mesh_all() nounwind {
entry:
  %mixed = call i32 @test_mixed_mesh()
  call void @lml_test_record(ptr @t_mixed, i32 %mixed)
  %normal = call i32 @test_normal_range()
  call void @lml_test_record(ptr @t_normals, i32 %normal)
  %loop = call i32 @test_loop()
  call void @lml_test_record(ptr @t_loop, i32 %loop)
  %refine = call i32 @test_refine()
  call void @lml_test_record(ptr @t_refine, i32 %refine)
  %displace = call i32 @test_displace()
  call void @lml_test_record(ptr @t_displace, i32 %displace)
  %large = call i32 @mesh_range(float f0x62800000, float 0.0, i1 false)
  %tiny = call i32 @mesh_range(float f0x12800000, float 0.0, i1 false)
  %stalled = call i32 @mesh_range(float 2.0, float 16777216.0, i1 false)
  %sizes = and i32 %large, %tiny
  %edges = and i32 %sizes, %stalled
  call void @lml_test_record(ptr @t_range, i32 %edges)
  %height = call i32 @mesh_range(float 1.0, float 0.0, i1 true)
  call void @lml_test_record(ptr @t_height, i32 %height)
  ret void
}

%struct.LmlPlyTriQuadMesh = type { i32, i32, ptr, ptr, ptr, i32, i32, ptr, i32, i32, ptr, i32, i32, ptr }
%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }

declare void @lml_mesh_loop_subdivide(ptr, i32, ptr, i32, i32, ptr, ptr, ptr, ptr)
declare ptr @lml_mesh_smooth_normals_alloc(ptr, i32, ptr, i32)
declare i32 @lml_mesh_refine_triquad_inplace(ptr, float)
declare i32 @lml_mesh_displace_triquad_from_image_inplace(ptr, ptr, float, float, float)
declare i32 @lml_ply_triquad_read_buf(ptr, i64, ptr)
declare void @lml_ply_triquad_free(ptr)
declare void @lml_free(ptr)

@positions = private constant [9 x float] [float 0.0, float 0.0, float 0.0, float 1.0, float 0.0, float 0.0, float 0.0, float 1.0, float 0.0], align 4
@indices = private constant [3 x i32] [i32 0, i32 1, i32 2], align 4
@invalid = private constant [3 x i32] [i32 0, i32 3, i32 2], align 4

define internal i32 @test_loop() nounwind {
entry:
  %v = alloca ptr, align 8
  %i = alloca ptr, align 8
  %nv = alloca i32, align 4
  %ni = alloca i32, align 4
  call void @lml_mesh_loop_subdivide(ptr @positions, i32 3, ptr @invalid, i32 3, i32 1, ptr %v, ptr %nv, ptr %i, ptr %ni)
  %empty = load ptr, ptr %v, align 8
  %reject = icmp eq ptr %empty, null
  ; Null output pointers must return cleanly without dereferencing.
  call void @lml_mesh_loop_subdivide(ptr @positions, i32 3, ptr @indices, i32 3, i32 1, ptr null, ptr null, ptr null, ptr null)
  call void @lml_mesh_loop_subdivide(ptr @positions, i32 3, ptr @indices, i32 3, i32 1, ptr %v, ptr %nv, ptr %i, ptr %ni)
  %p = load ptr, ptr %v, align 8
  %idx = load ptr, ptr %i, align 8
  %vc = load i32, ptr %nv, align 4
  %ic = load i32, ptr %ni, align 4
  %v6 = icmp eq i32 %vc, 6
  %i12 = icmp eq i32 %ic, 12
  %counts = and i1 %v6, %i12
  br i1 %counts, label %check, label %fail
check:
  ; First vertex: (1/8,1/8) after subdivision, then 0.6 * 1/8 + 0.2 * 1/2.
  %x = load float, ptr %p, align 4
  %lo = fcmp ogt float %x, 0.1748046875
  %hi = fcmp olt float %x, 0.17578125
  %on_limit = and i1 %lo, %hi
  %n = call ptr @lml_mesh_smooth_normals_alloc(ptr %p, i32 %vc, ptr %idx, i32 %ic)
  %has_n = icmp ne ptr %n, null
  br i1 %has_n, label %normal, label %fail
normal:
  %zp = getelementptr float, ptr %n, i64 2
  %z = load float, ptr %zp, align 4
  %up = fcmp ogt float %z, 0.9999847412109375
  %a = and i1 %on_limit, %up
  %b = and i1 %a, %reject
  %rc = zext i1 %b to i32
  call void @lml_free(ptr %n)
  call void @lml_free(ptr %p)
  call void @lml_free(ptr %idx)
  ret i32 %rc
fail:
  call void @lml_free(ptr %p)
  call void @lml_free(ptr %idx)
  ret i32 0
}

; The diagonal is shared by both input triangles. Its one new vertex must
; inherit the same position (and UVs, if present), with IDs 17,17,42,42.
@pixel = private constant [3 x float] [float 0.25, float 0.5, float 0.75], align 4
@img = private constant %struct.LmlImage { i32 1, i32 1, i32 3, i32 2, i32 0, i32 0, ptr @pixel, i64 12 }, align 8

define internal i32 @refine_square(ptr %src, i64 %len, i1 %uv) nounwind {
entry:
  %m = alloca %struct.LmlPlyTriQuadMesh, align 8
  %ok = call i32 @lml_ply_triquad_read_buf(ptr %src, i64 %len, ptr %m)
  %read = icmp eq i32 %ok, 1
  br i1 %read, label %loaded, label %fail
loaded:
  %disp = call i32 @lml_mesh_displace_triquad_from_image_inplace(ptr %m, ptr @img, float 2.0, float 1.0, float 1.25)
  %did = icmp ne i32 %disp, 0
  %expected = icmp eq i1 %did, %uv
  br i1 %expected, label %choose, label %fail
choose:
  br i1 %uv, label %check, label %plain
plain:
  %ref = call i32 @lml_mesh_refine_triquad_inplace(ptr %m, float 1.25)
  %refined = icmp eq i32 %ref, 1
  br i1 %refined, label %check, label %fail
check:
  %mesh = load %struct.LmlPlyTriQuadMesh, ptr %m, align 8
  %nv = extractvalue %struct.LmlPlyTriQuadMesh %mesh, 0
  %pos = extractvalue %struct.LmlPlyTriQuadMesh %mesh, 2
  %norm = extractvalue %struct.LmlPlyTriQuadMesh %mesh, 3
  %nidx = extractvalue %struct.LmlPlyTriQuadMesh %mesh, 5
  %nids = extractvalue %struct.LmlPlyTriQuadMesh %mesh, 11
  %ids = extractvalue %struct.LmlPlyTriQuadMesh %mesh, 13
  %a = icmp eq i32 %nv, 5
  %b = icmp eq i32 %nidx, 12
  %c = icmp eq i32 %nids, 4
  %ab = and i1 %a, %b
  %abc = and i1 %ab, %c
  br i1 %abc, label %verify, label %fail
verify:
  %fi = load <4 x i32>, ptr %ids, align 4
  %match = icmp eq <4 x i32> %fi, <i32 17, i32 17, i32 42, i32 42>
  %all = bitcast <4 x i1> %match to i4
  %inherited = icmp eq i4 %all, -1
  %mid = getelementptr float, ptr %pos, i64 12
  %mz = getelementptr float, ptr %pos, i64 14
  %nz = getelementptr float, ptr %norm, i64 14
  %x = load float, ptr %mid, align 4
  %z = load float, ptr %mz, align 4
  %n = load float, ptr %nz, align 4
  %expected_z = select i1 %uv, float 1.0, float 0.0
  %xok = fcmp oeq float %x, 0.5
  %zok = fcmp oeq float %z, %expected_z
  %nok = fcmp oeq float %n, 1.0
  %xz = and i1 %xok, %zok
  %ni = and i1 %nok, %inherited
  %good = and i1 %xz, %ni
  %rc = zext i1 %good to i32
  call void @lml_ply_triquad_free(ptr %m)
  ret i32 %rc
fail:
  call void @lml_ply_triquad_free(ptr %m)
  ret i32 0
}

@refine = private constant [226 x i8] c"\70\6C\79\0A\66\6F\72\6D\61\74\20\61\73\63\69\69\20\31\2E\30\0A\65\6C\65\6D\65\6E\74\20\76\65\72\74\65\78\20\34\0A\70\72\6F\70\65\72\74\79\20\66\6C\6F\61\74\20\78\0A\70\72\6F\70\65\72\74\79\20\66\6C\6F\61\74\20\79\0A\70\72\6F\70\65\72\74\79\20\66\6C\6F\61\74\20\7A\0A\65\6C\65\6D\65\6E\74\20\66\61\63\65\20\32\0A\70\72\6F\70\65\72\74\79\20\6C\69\73\74\20\75\63\68\61\72\20\69\6E\74\20\76\65\72\74\65\78\5F\69\6E\64\69\63\65\73\0A\70\72\6F\70\65\72\74\79\20\69\6E\74\20\66\61\63\65\5F\69\6E\64\69\63\65\73\0A\65\6E\64\5F\68\65\61\64\65\72\0A\30\20\30\20\30\0A\31\20\30\20\30\0A\31\20\31\20\30\0A\30\20\31\20\30\0A\33\20\30\20\31\20\32\20\31\37\0A\33\20\30\20\32\20\33\20\34\32\0A", align 8
define internal i32 @test_refine() nounwind {
entry:
  %result = call i32 @refine_square(ptr @refine, i64 226, i1 false)
  ret i32 %result
}

@displace = private constant [276 x i8] c"\70\6C\79\0A\66\6F\72\6D\61\74\20\61\73\63\69\69\20\31\2E\30\0A\65\6C\65\6D\65\6E\74\20\76\65\72\74\65\78\20\34\0A\70\72\6F\70\65\72\74\79\20\66\6C\6F\61\74\20\78\0A\70\72\6F\70\65\72\74\79\20\66\6C\6F\61\74\20\79\0A\70\72\6F\70\65\72\74\79\20\66\6C\6F\61\74\20\7A\0A\70\72\6F\70\65\72\74\79\20\66\6C\6F\61\74\20\75\0A\70\72\6F\70\65\72\74\79\20\66\6C\6F\61\74\20\76\0A\65\6C\65\6D\65\6E\74\20\66\61\63\65\20\32\0A\70\72\6F\70\65\72\74\79\20\6C\69\73\74\20\75\63\68\61\72\20\69\6E\74\20\76\65\72\74\65\78\5F\69\6E\64\69\63\65\73\0A\70\72\6F\70\65\72\74\79\20\69\6E\74\20\66\61\63\65\5F\69\6E\64\69\63\65\73\0A\65\6E\64\5F\68\65\61\64\65\72\0A\30\20\30\20\30\20\30\20\30\0A\31\20\30\20\30\20\31\20\30\0A\31\20\31\20\30\20\31\20\31\0A\30\20\31\20\30\20\30\20\31\0A\33\20\30\20\31\20\32\20\31\37\0A\33\20\30\20\32\20\33\20\34\32\0A", align 8
define internal i32 @test_displace() nounwind {
entry:
  %result = call i32 @refine_square(ptr @displace, i64 276, i1 true)
  ret i32 %result
}

; Four channels of 2^126 average to 2^126, even though their sum
; overflows FP32. A scale of 2^-126 should move every vertex by +1.
@bright = private constant [4 x float] [float f0x7E800000, float f0x7E800000, float f0x7E800000, float f0x7E800000]
@hdr = private constant %struct.LmlImage { i32 1, i32 1, i32 4, i32 2, i32 0, i32 0, ptr @bright, i64 16 }

define internal i32 @mesh_range(float %side, float %offset, i1 %move) nounwind {
entry:
  %m = alloca %struct.LmlPlyTriQuadMesh, align 8
  %read = call i32 @lml_ply_triquad_read_buf(ptr @displace, i64 276, ptr %m)
  %loaded = icmp eq i32 %read, 1
  br i1 %loaded, label %setup, label %fail
setup:
  %mesh = load %struct.LmlPlyTriQuadMesh, ptr %m, align 8
  %pos = extractvalue %struct.LmlPlyTriQuadMesh %mesh, 2
  %uv = extractvalue %struct.LmlPlyTriQuadMesh %mesh, 4
  %threshold = fmul float %side, 1.25
  br label %scale
scale:
  %i = phi i64 [ 0, %setup ], [ %next, %scale ]
  %q = udiv i64 %i, 2
  %k = add i64 %i, %q
  %pp = getelementptr float, ptr %pos, i64 %k
  %up = getelementptr float, ptr %uv, i64 %i
  %v = load float, ptr %pp, align 4
  %s = fmul float %v, %side
  %value = fadd float %s, %offset
  store float %value, ptr %pp, align 4
  store float f0x7F000000, ptr %up, align 4
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 8
  br i1 %more, label %scale, label %choose
choose:
  br i1 %move, label %displace, label %refine
displace:
  %d = call i32 @lml_mesh_displace_triquad_from_image_inplace(ptr %m, ptr @hdr, float f0x00800000, float 2.0, float %threshold)
  br label %check
refine:
  %r = call i32 @lml_mesh_refine_triquad_inplace(ptr %m, float %threshold)
  br label %check
check:
  %ok = phi i32 [ %d, %displace ], [ %r, %refine ]
  %success = icmp eq i32 %ok, 1
  br i1 %success, label %counts, label %fail
counts:
  %result = load %struct.LmlPlyTriQuadMesh, ptr %m, align 8
  %nv = extractvalue %struct.LmlPlyTriQuadMesh %result, 0
  %nt = extractvalue %struct.LmlPlyTriQuadMesh %result, 5
  ; At 2^24 the diagonal midpoint rounds to an existing endpoint.
  %stuck = fcmp one float %offset, 0.0
  %expected_v = select i1 %stuck, i32 4, i32 5
  %expected_t = select i1 %stuck, i32 6, i32 12
  %vok = icmp eq i32 %nv, %expected_v
  %tok = icmp eq i32 %nt, %expected_t
  %valid = and i1 %vok, %tok
  br i1 %valid, label %verify, label %fail
verify:
  br i1 %stuck, label %pass, label %mid
mid:
  %points = extractvalue %struct.LmlPlyTriQuadMesh %result, 2
  %coords = extractvalue %struct.LmlPlyTriQuadMesh %result, 4
  %px = getelementptr float, ptr %points, i64 12
  %pz = getelementptr float, ptr %points, i64 14
  %pu = getelementptr float, ptr %coords, i64 8
  %x = load float, ptr %px, align 4
  %z = load float, ptr %pz, align 4
  %u = load float, ptr %pu, align 4
  %half = fmul float %side, 0.5
  %height = select i1 %move, float 1.0, float 0.0
  %xok = fcmp oeq float %x, %half
  %zok = fcmp oeq float %z, %height
  %uok = fcmp oeq float %u, f0x7F000000
  %xz = and i1 %xok, %zok
  %all = and i1 %xz, %uok
  br i1 %all, label %pass, label %fail
pass:
  call void @lml_ply_triquad_free(ptr %m)
  ret i32 1
fail:
  call void @lml_ply_triquad_free(ptr %m)
  ret i32 0
}

@t_normals = private constant [41 x i8] c"mesh/FP32 weighted normals across scales\00"

; Two perpendicular faces share vertex 0. Areas are in the ratio 1:2.
@faces = private constant [6 x i32] [i32 0, i32 1, i32 2, i32 0, i32 2, i32 3]

define internal i1 @weighted_normal(float %s) nounwind {
entry:
  %verts = alloca [12 x float], align 4
  store [12 x float] zeroinitializer, ptr %verts, align 4
  %a = getelementptr float, ptr %verts, i64 4
  %b = getelementptr float, ptr %verts, i64 8
  %c = getelementptr float, ptr %verts, i64 9
  %twice = fmul float %s, 2.0
  store float %s, ptr %a, align 4
  store float %s, ptr %b, align 4
  store float %twice, ptr %c, align 4
  %p = call ptr @lml_mesh_smooth_normals_alloc(ptr %verts, i32 4, ptr @faces, i32 6)
  %ok = icmp ne ptr %p, null
  br i1 %ok, label %check, label %fail
check:
  %yp = getelementptr float, ptr %p, i64 1
  %x = load float, ptr %p, align 4
  %y = load float, ptr %yp, align 4
  call void @lml_free(ptr %p)
  %expected = fmul float %x, 2.0
  %ratio = fcmp oeq float %y, %expected
  %lo = fcmp ogt float %x, 0.447021484375
  %hi = fcmp olt float %x, 0.447265625
  %unit = and i1 %lo, %hi
  %valid = and i1 %ratio, %unit
  ret i1 %valid
fail:
  ret i1 false
}

define internal i32 @test_normal_range() nounwind {
entry:
  %small = call i1 @weighted_normal(float f0x0D800000)
  %big = call i1 @weighted_normal(float f0x71800000)
  %ok = and i1 %small, %big
  %rc = zext i1 %ok to i32
  ret i32 %rc
}

; Disconnected 2^-900 and 2^900 geometry must not share a scale. The
; large pair also has different edge exponents but a 1:2 area ratio.
@mixed_faces = private constant [9 x i32] [i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 3, i32 5, i32 6]
@mixed_verts = private constant [21 x double] [
  double 0.0, double 0.0, double 0.0,
  double 0.0, double f0x07B0000000000000, double 0.0,
  double 0.0, double 0.0, double f0x07B0000000000000,
  double 0.0, double 0.0, double 0.0,
  double 0.0, double f0x7830000000000000, double 0.0,
  double 0.0, double 0.0, double f0x7830000000000000,
  double f0x7840000000000000, double 0.0, double 0.0]
@t_mixed = private constant [29 x i8] c"mesh/FP64 independent scales\00"
declare ptr @lml_mesh_smooth_normals_alloc_f64(ptr, i32, ptr, i32)

define internal i32 @test_mixed_mesh() nounwind {
entry:
  %p = call ptr @lml_mesh_smooth_normals_alloc_f64(ptr @mixed_verts, i32 7, ptr @mixed_faces, i32 9)
  %ok = icmp ne ptr %p, null
  br i1 %ok, label %check, label %fail
check:
  %xp = getelementptr double, ptr %p, i64 9
  %yp = getelementptr double, ptr %p, i64 10
  %small = load double, ptr %p, align 8
  %x = load double, ptr %xp, align 8
  %y = load double, ptr %yp, align 8
  call void @lml_free(ptr %p)
  %unit = fcmp oeq double %small, 1.0
  %expected = fmul double %x, 2.0
  %ratio = fcmp oeq double %y, %expected
  %positive = fcmp ogt double %x, 0.4375
  %ab = and i1 %unit, %ratio
  %pass = and i1 %ab, %positive
  %rc = zext i1 %pass to i32
  ret i32 %rc
fail:
  ret i32 0
}

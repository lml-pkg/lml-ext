; lml-ext/ply (ply.ll) -- Portable Zero-CRT unified PLY mesh reader/writer
; (ASCII, binary LE/BE, transparent .ply.gz decompression, streaming 64 KiB
; binary LE writer) supporting both triangle meshes (%struct.LmlPlyMesh) and
; triangle+quad+face_indices meshes (%struct.LmlPlyTriQuadMesh), plus quad
; triangulation and smooth vertex normal computation.

%struct.LmlByteBuf = type { ptr, i32, i32 }

; Triangle mesh (40 B, align 8):
; 0: n_verts (i32), 1: n_tris (i32),
; 2: p (3*n_verts float*), 3: n (3*n_verts float* or null),
; 4: uv (2*n_verts float* or null), 5: indices (3*n_tris i32*)
%struct.LmlPlyMesh = type { i32, i32, ptr, ptr, ptr, ptr }

; Triangle + Quad mesh (80 B, align 8):
; 0: n_verts, 1: v_cap, 2: p (3*nv float*), 3: n (3*nv float* or null), 4: uv (2*nv float* or null),
; 5: n_tri_idx, 6: tri_cap, 7: tri_indices (i32*, 3*n_tris),
; 8: n_quad_idx, 9: quad_cap, 10: quad_indices (i32*, 4*n_quads in bilinear order 0,1,3,2),
; 11: n_face_idx, 12: fi_cap, 13: face_indices (i32* or null, triangles then quads)
%struct.LmlPlyTriQuadMesh = type {
  i32, i32,
  ptr, ptr, ptr,
  i32, i32, ptr,
  i32, i32, ptr,
  i32, i32, ptr
}

%struct.PlyElem = type { i32, i64, i32, i32 } ; kind(0=other,1=vertex,2=face), count, n_props, prop_start
%struct.PlyProp = type { i32, i32, i32, i32 } ; is_list, cnt_type, val_type, role
%struct.PlyStream = type { i64, ptr, i64, i32 } ; fd, stage(65536), pos, err

declare ptr @lml_alloc_zero(i64)
declare ptr @lml_realloc(ptr, i64)
declare void @lml_free(ptr)
declare void @lml_buf_init(ptr captures(none))
declare void @lml_buf_free(ptr captures(none))
declare i32 @lml_buf_reserve_additional(ptr captures(none), i32)
declare i32 @lml_buf_push_cstr(ptr captures(none), ptr captures(address))
declare i32 @lml_str_eq(ptr captures(address_is_null), ptr captures(address_is_null))
declare i32 @lml_parse_i64_slice(ptr, i64, ptr captures(address_is_null), ptr captures(address_is_null))
declare i32 @lml_parse_f64_slice(ptr, i64, ptr captures(address_is_null), ptr captures(address_is_null))
declare void @lml_fmt_i64(ptr captures(none), i64)
declare i64 @lml_fs_open(ptr, i32, i32)
declare i32 @lml_fs_write_all(i64, ptr, i64, ptr captures(address_is_null)) nounwind
declare i32 @lml_fs_close(i64)
declare ptr @lml_fs_read_file_alloc(ptr, ptr)
declare i32 @lml_gzip_decompress_alloc(ptr, i64, ptr, ptr)
declare double @llvm.sqrt.f64(double)
declare double @llvm.fabs.f64(double)
declare void @llvm.memmove.p0.p0.i64(ptr, ptr, i64, i1)
@s_version = private constant [4 x i8] c"1.0\00"
declare float @lml_safe_sqrtf(float)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1)
declare i16 @llvm.bswap.i16(i16)
declare i32 @llvm.bswap.i32(i32)
declare i64 @llvm.bswap.i64(i64)
declare { i64, i1 } @llvm.umul.with.overflow.i64(i64, i64)

; Header tokens
@s_ply = private unnamed_addr constant [4 x i8] c"ply\00", align 1
@s_format = private unnamed_addr constant [7 x i8] c"format\00", align 1
@s_ascii = private unnamed_addr constant [6 x i8] c"ascii\00", align 1
@s_ble = private unnamed_addr constant [21 x i8] c"binary_little_endian\00", align 1
@s_bbe = private unnamed_addr constant [18 x i8] c"binary_big_endian\00", align 1
@s_element = private unnamed_addr constant [8 x i8] c"element\00", align 1
@s_vertex = private unnamed_addr constant [7 x i8] c"vertex\00", align 1
@s_face = private unnamed_addr constant [5 x i8] c"face\00", align 1
@s_property = private unnamed_addr constant [9 x i8] c"property\00", align 1
@s_list = private unnamed_addr constant [5 x i8] c"list\00", align 1
@s_end_hdr = private unnamed_addr constant [11 x i8] c"end_header\00", align 1
@s_comment = private unnamed_addr constant [8 x i8] c"comment\00", align 1
@s_obj_info = private unnamed_addr constant [9 x i8] c"obj_info\00", align 1
@s_vindices = private unnamed_addr constant [15 x i8] c"vertex_indices\00", align 1
@s_vindex = private unnamed_addr constant [13 x i8] c"vertex_index\00", align 1
@s_findices = private unnamed_addr constant [13 x i8] c"face_indices\00", align 1

; Scalar type names
@s_t_char = private unnamed_addr constant [5 x i8] c"char\00", align 1
@s_t_int8 = private unnamed_addr constant [5 x i8] c"int8\00", align 1
@s_t_uchar = private unnamed_addr constant [6 x i8] c"uchar\00", align 1
@s_t_uint8 = private unnamed_addr constant [6 x i8] c"uint8\00", align 1
@s_t_short = private unnamed_addr constant [6 x i8] c"short\00", align 1
@s_t_int16 = private unnamed_addr constant [6 x i8] c"int16\00", align 1
@s_t_ushort = private unnamed_addr constant [7 x i8] c"ushort\00", align 1
@s_t_uint16 = private unnamed_addr constant [7 x i8] c"uint16\00", align 1
@s_t_int = private unnamed_addr constant [4 x i8] c"int\00", align 1
@s_t_int32 = private unnamed_addr constant [6 x i8] c"int32\00", align 1
@s_t_uint = private unnamed_addr constant [5 x i8] c"uint\00", align 1
@s_t_uint32 = private unnamed_addr constant [7 x i8] c"uint32\00", align 1
@s_t_float = private unnamed_addr constant [6 x i8] c"float\00", align 1
@s_t_float32 = private unnamed_addr constant [8 x i8] c"float32\00", align 1
@s_t_double = private unnamed_addr constant [7 x i8] c"double\00", align 1
@s_t_float64 = private unnamed_addr constant [8 x i8] c"float64\00", align 1

; Vertex property names
@s_px = private unnamed_addr constant [2 x i8] c"x\00", align 1
@s_py = private unnamed_addr constant [2 x i8] c"y\00", align 1
@s_pz = private unnamed_addr constant [2 x i8] c"z\00", align 1
@s_pnx = private unnamed_addr constant [3 x i8] c"nx\00", align 1
@s_pny = private unnamed_addr constant [3 x i8] c"ny\00", align 1
@s_pnz = private unnamed_addr constant [3 x i8] c"nz\00", align 1
@s_pu = private unnamed_addr constant [2 x i8] c"u\00", align 1
@s_pv = private unnamed_addr constant [2 x i8] c"v\00", align 1
@s_ps = private unnamed_addr constant [2 x i8] c"s\00", align 1
@s_pt = private unnamed_addr constant [2 x i8] c"t\00", align 1
@s_ptu = private unnamed_addr constant [10 x i8] c"texture_u\00", align 1
@s_ptv = private unnamed_addr constant [10 x i8] c"texture_v\00", align 1
@s_pts = private unnamed_addr constant [10 x i8] c"texture_s\00", align 1
@s_ptt = private unnamed_addr constant [10 x i8] c"texture_t\00", align 1

; Writer header strings
@s_w_hdr0 = private unnamed_addr constant [52 x i8] c"ply\0Aformat binary_little_endian 1.0\0Aelement vertex \00", align 1
@s_w_xyz = private unnamed_addr constant [53 x i8] c"\0Aproperty float x\0Aproperty float y\0Aproperty float z\0A\00", align 1
@s_w_nrm = private unnamed_addr constant [55 x i8] c"property float nx\0Aproperty float ny\0Aproperty float nz\0A\00", align 1
@s_w_uv = private unnamed_addr constant [35 x i8] c"property float u\0Aproperty float v\0A\00", align 1
@s_w_face = private unnamed_addr constant [14 x i8] c"element face \00", align 1
@s_w_vidx = private unnamed_addr constant [41 x i8] c"\0Aproperty list uchar int vertex_indices\0A\00", align 1
@s_w_fidx = private unnamed_addr constant [27 x i8] c"property int face_indices\0A\00", align 1
@s_w_end = private unnamed_addr constant [12 x i8] c"end_header\0A\00", align 1

; ============================================================================
; Memory Management (LmlPlyMesh & LmlPlyTriQuadMesh)
; ============================================================================

; API: Release fields in a triangle-only LmlPlyMesh. Not for mixed meshes or the descriptor itself.
define dso_local void @lml_ply_free(ptr captures(address_is_null) %mesh) nounwind {
entry:
  %is_null = icmp eq ptr %mesh, null
  br i1 %is_null, label %ret_void, label %do_free
do_free:
  %p2 = getelementptr %struct.LmlPlyMesh, ptr %mesh, i64 0, i32 2
  %p3 = getelementptr %struct.LmlPlyMesh, ptr %mesh, i64 0, i32 3
  %p4 = getelementptr %struct.LmlPlyMesh, ptr %mesh, i64 0, i32 4
  %p5 = getelementptr %struct.LmlPlyMesh, ptr %mesh, i64 0, i32 5
  %v2 = load ptr, ptr %p2, align 8
  %v3 = load ptr, ptr %p3, align 8
  %v4 = load ptr, ptr %p4, align 8
  %v5 = load ptr, ptr %p5, align 8
  call void @lml_free(ptr %v2)
  call void @lml_free(ptr %v3)
  call void @lml_free(ptr %v4)
  call void @lml_free(ptr %v5)
  call void @llvm.memset.p0.i8.i64(ptr %mesh, i8 0, i64 40, i1 false)
  ret void
ret_void:
  ret void
}

; API: Release fields in a mixed LmlPlyTriQuadMesh. Do not substitute the triangle-only destructor.
define dso_local void @lml_ply_triquad_free(ptr captures(address_is_null) %mesh) nounwind {
entry:
  %is_null = icmp eq ptr %mesh, null
  br i1 %is_null, label %ret_void, label %do_free
do_free:
  %p2 = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 2
  %p3 = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 3
  %p4 = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 4
  %p7 = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 7
  %p10 = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 10
  %p13 = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 13
  %v2 = load ptr, ptr %p2, align 8
  %v3 = load ptr, ptr %p3, align 8
  %v4 = load ptr, ptr %p4, align 8
  %v7 = load ptr, ptr %p7, align 8
  %v10 = load ptr, ptr %p10, align 8
  %v13 = load ptr, ptr %p13, align 8
  call void @lml_free(ptr %v2)
  call void @lml_free(ptr %v3)
  call void @lml_free(ptr %v4)
  call void @lml_free(ptr %v7)
  call void @lml_free(ptr %v10)
  call void @lml_free(ptr %v13)
  call void @llvm.memset.p0.i8.i64(ptr %mesh, i8 0, i64 80, i1 false)
  ret void
ret_void:
  ret void
}

; ============================================================================
; Face records and projected ear clipping
; ============================================================================

; Packed i32 records [arity, id, indices...], used words, capacity, and
; exact output index counts. The counts bound the staging size as well.
%struct.PlyFaces = type { ptr, i64, i64, i64, i64 }

define internal ptr @ply_add_face(ptr captures(none) %faces, i64 %n, i1 %tq) nounwind {
entry:
  %usedp = getelementptr %struct.PlyFaces, ptr %faces, i64 0, i32 1
  %capp = getelementptr %struct.PlyFaces, ptr %faces, i64 0, i32 2
  %tp = getelementptr %struct.PlyFaces, ptr %faces, i64 0, i32 3
  %qp = getelementptr %struct.PlyFaces, ptr %faces, i64 0, i32 4
  %t = load i64, ptr %tp, align 8
  %q = load i64, ptr %qp, align 8
  %four = icmp eq i64 %n, 4
  %quad = and i1 %tq, %four
  %tris = sub i64 %n, 2
  %indices = mul i64 %tris, 3
  %dt = select i1 %quad, i64 0, i64 %indices
  %dq = select i1 %quad, i64 4, i64 0
  %nt = add i64 %t, %dt
  %nq = add i64 %q, %dq
  %t_ok = icmp ule i64 %nt, 2147483647
  %q_ok = icmp ule i64 %nq, 2147483647
  %ok = and i1 %t_ok, %q_ok
  br i1 %ok, label %reserve, label %fail
reserve:
  %used = load i64, ptr %usedp, align 8
  %cap = load i64, ptr %capp, align 8
  %size = add i64 %n, 2
  %need = add i64 %used, %size
  %grow = icmp ugt i64 %need, %cap
  br i1 %grow, label %resize, label %append
resize:
  %twice = shl i64 %cap, 1
  %target = add i64 %twice, 128
  %large = icmp ugt i64 %need, %target
  %newcap = select i1 %large, i64 %need, i64 %target
  %bytes = shl i64 %newcap, 2
  %old = load ptr, ptr %faces, align 8
  %new = call ptr @lml_realloc(ptr %old, i64 %bytes)
  %oom = icmp eq ptr %new, null
  br i1 %oom, label %fail, label %save
save:
  store ptr %new, ptr %faces, align 8
  store i64 %newcap, ptr %capp, align 8
  br label %append
append:
  %base = load ptr, ptr %faces, align 8
  %rec = getelementptr i32, ptr %base, i64 %used
  %arity = trunc i64 %n to i32
  store i32 %arity, ptr %rec, align 4
  store i64 %need, ptr %usedp, align 8
  store i64 %nt, ptr %tp, align 8
  store i64 %nq, ptr %qp, align 8
  ret ptr %rec
fail:
  ret ptr null
}

; This permutation is its own inverse (bilinear <-> boundary order).
define internal <4 x i32> @ply_quad_ring(ptr captures(none) %q) nounwind memory(argmem: read) {
entry:
  %v = load <4 x i32>, ptr %q, align 4
  %r = shufflevector <4 x i32> %v, <4 x i32> poison, <4 x i32> <i32 0, i32 1, i32 3, i32 2>
  ret <4 x i32> %r
}

define internal <3 x double> @ply_point(ptr captures(none) %p, i32 %i) nounwind memory(argmem: read) {
entry:
  %idx = zext i32 %i to i64
  %addr = getelementptr [3 x float], ptr %p, i64 %idx
  %v = load <3 x float>, ptr %addr, align 4
  %d = fpext <3 x float> %v to <3 x double>
  ret <3 x double> %d
}

; Each component gives twice the signed area in one coordinate plane.
define internal <3 x double> @ply_cross(<3 x double> %a, <3 x double> %b, <3 x double> %c) nounwind memory(none) {
entry:
  %u = fsub <3 x double> %b, %a
  %v = fsub <3 x double> %c, %a
  %uy = shufflevector <3 x double> %u, <3 x double> poison, <3 x i32> <i32 1, i32 2, i32 0>
  %uz = shufflevector <3 x double> %u, <3 x double> poison, <3 x i32> <i32 2, i32 0, i32 1>
  %vy = shufflevector <3 x double> %v, <3 x double> poison, <3 x i32> <i32 1, i32 2, i32 0>
  %vz = shufflevector <3 x double> %v, <3 x double> poison, <3 x i32> <i32 2, i32 0, i32 1>
  %l = fmul <3 x double> %uy, %vz
  %r = fmul <3 x double> %uz, %vy
  %normal = fsub <3 x double> %l, %r
  ret <3 x double> %normal
}

; Input is a disposable copy of a simple polygon in boundary order.
; Write exactly n-2 triangles; fall back to diagonal/fan split for degenerate quads (n==4), or fail for degenerate n>4 rings.
define internal i1 @ply_clip(ptr captures(none) %p, ptr captures(none) %ring, i64 %n, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %triangle = icmp eq i64 %n, 3
  br i1 %triangle, label %copy, label %prepare
copy:
  call void @llvm.memcpy.p0.p0.i64(ptr %out, ptr %ring, i64 12, i1 false)
  ret i1 true
prepare:
  %first = load i32, ptr %ring, align 4
  %origin = call <3 x double> @ply_point(ptr %p, i32 %first)
  %secondp = getelementptr i32, ptr %ring, i64 1
  %second = load i32, ptr %secondp, align 4
  %start = call <3 x double> @ply_point(ptr %p, i32 %second)
  br label %area
area:
  %k = phi i64 [ 2, %prepare ], [ %k1, %area ]
  %prev = phi <3 x double> [ %start, %prepare ], [ %cur, %area ]
  %sum = phi <3 x double> [ zeroinitializer, %prepare ], [ %total, %area ]
  %kp = getelementptr i32, ptr %ring, i64 %k
  %idx = load i32, ptr %kp, align 4
  %cur = call <3 x double> @ply_point(ptr %p, i32 %idx)
  %term = call <3 x double> @ply_cross(<3 x double> %origin, <3 x double> %prev, <3 x double> %cur)
  %total = fadd <3 x double> %sum, %term
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %n
  br i1 %more, label %area, label %project
project:
  %x = extractelement <3 x double> %total, i32 0
  %y = extractelement <3 x double> %total, i32 1
  %z = extractelement <3 x double> %total, i32 2
  %ax = call double @llvm.fabs.f64(double %x)
  %ay = call double @llvm.fabs.f64(double %y)
  %az = call double @llvm.fabs.f64(double %z)
  %use_y = fcmp ogt double %ay, %ax
  %xy = select i1 %use_y, double %ay, double %ax
  %xy_axis = zext i1 %use_y to i32
  %use_z = fcmp ogt double %az, %xy
  %axis = select i1 %use_z, i32 2, i32 %xy_axis
  %signed = extractelement <3 x double> %total, i32 %axis
  %ccw = fcmp ogt double %signed, 0.0
  %sign = select i1 %ccw, double 1.0, double -1.0
  %is_quad = icmp eq i64 %n, 4
  %nonzero = fcmp one double %signed, 0.0
  br i1 %nonzero, label %search, label %chk_quad_proj
chk_quad_proj:
  br i1 %is_quad, label %fan_fallback, label %fail
search:
  %size = phi i64 [ %n, %project ], [ %reduced, %remove ]
  %dst = phi ptr [ %out, %project ], [ %next_dst, %remove ]
  br label %candidate
candidate:
  %i = phi i64 [ 0, %search ], [ %i1, %reject ]
  %i1 = add i64 %i, 1
  %ib = urem i64 %i1, %size
  %i2 = add i64 %i, 2
  %ic = urem i64 %i2, %size
  %ap = getelementptr i32, ptr %ring, i64 %i
  %bp = getelementptr i32, ptr %ring, i64 %ib
  %cp = getelementptr i32, ptr %ring, i64 %ic
  %a = load i32, ptr %ap, align 4
  %b = load i32, ptr %bp, align 4
  %c = load i32, ptr %cp, align 4
  %pa = call <3 x double> @ply_point(ptr %p, i32 %a)
  %pb = call <3 x double> @ply_point(ptr %p, i32 %b)
  %pc = call <3 x double> @ply_point(ptr %p, i32 %c)
  %cross = call <3 x double> @ply_cross(<3 x double> %pa, <3 x double> %pb, <3 x double> %pc)
  %turn = extractelement <3 x double> %cross, i32 %axis
  %oriented = fmul double %turn, %sign
  %convex = fcmp ogt double %oriented, 0.0
  br i1 %convex, label %scan, label %reject
scan:
  %j = phi i64 [ 3, %candidate ], [ %j1, %test ]
  %finished = icmp eq i64 %j, %size
  br i1 %finished, label %emit, label %test
test:
  ; Points on the boundary also block a diagonal.
  %offset = add i64 %i, %j
  %pos = urem i64 %offset, %size
  %dp = getelementptr i32, ptr %ring, i64 %pos
  %d = load i32, ptr %dp, align 4
  %pd = call <3 x double> @ply_point(ptr %p, i32 %d)
  %ab = call <3 x double> @ply_cross(<3 x double> %pa, <3 x double> %pb, <3 x double> %pd)
  %bc = call <3 x double> @ply_cross(<3 x double> %pb, <3 x double> %pc, <3 x double> %pd)
  %ca = call <3 x double> @ply_cross(<3 x double> %pc, <3 x double> %pa, <3 x double> %pd)
  %u = extractelement <3 x double> %ab, i32 %axis
  %v = extractelement <3 x double> %bc, i32 %axis
  %w = extractelement <3 x double> %ca, i32 %axis
  %su = fmul double %u, %sign
  %sv = fmul double %v, %sign
  %sw = fmul double %w, %sign
  %in_u = fcmp oge double %su, 0.0
  %in_v = fcmp oge double %sv, 0.0
  %in_w = fcmp oge double %sw, 0.0
  %in_uv = and i1 %in_u, %in_v
  %inside = and i1 %in_uv, %in_w
  %j1 = add i64 %j, 1
  br i1 %inside, label %reject, label %scan
reject:
  %retry = icmp ult i64 %i1, %size
  br i1 %retry, label %candidate, label %chk_quad_rej
chk_quad_rej:
  br i1 %is_quad, label %fan_fallback, label %fail
fail:
  ret i1 false
fan_fallback:
  %rem_size = phi i64 [ %n, %chk_quad_proj ], [ %size, %chk_quad_rej ]
  %fan_dst0 = phi ptr [ %out, %chk_quad_proj ], [ %dst, %chk_quad_rej ]
  %fan_v0 = load i32, ptr %ring, align 4
  %fan_lim = sub i64 %rem_size, 1
  br label %fan_loop
fan_loop:
  %fi = phi i64 [ 1, %fan_fallback ], [ %fi1, %fan_loop ]
  %fan_dst = phi ptr [ %fan_dst0, %fan_fallback ], [ %fan_next_dst, %fan_loop ]
  %fi1 = add i64 %fi, 1
  %fp1 = getelementptr i32, ptr %ring, i64 %fi
  %fp2 = getelementptr i32, ptr %ring, i64 %fi1
  %fv1 = load i32, ptr %fp1, align 4
  %fv2 = load i32, ptr %fp2, align 4
  %fd1 = getelementptr i32, ptr %fan_dst, i64 1
  %fd2 = getelementptr i32, ptr %fan_dst, i64 2
  store i32 %fan_v0, ptr %fan_dst, align 4
  store i32 %fv1, ptr %fd1, align 4
  store i32 %fv2, ptr %fd2, align 4
  %fan_next_dst = getelementptr i32, ptr %fan_dst, i64 3
  %fan_more = icmp ult i64 %fi1, %fan_lim
  br i1 %fan_more, label %fan_loop, label %done
emit:
  %dst1 = getelementptr i32, ptr %dst, i64 1
  %dst2 = getelementptr i32, ptr %dst, i64 2
  store i32 %a, ptr %dst, align 4
  store i32 %b, ptr %dst1, align 4
  store i32 %c, ptr %dst2, align 4
  %last = icmp eq i64 %size, 3
  br i1 %last, label %done, label %remove
remove:
  %reduced = sub i64 %size, 1
  %tail = sub i64 %reduced, %ib
  %bytes = shl i64 %tail, 2
  %src = getelementptr i32, ptr %bp, i64 1
  call void @llvm.memmove.p0.p0.i64(ptr %bp, ptr %src, i64 %bytes, i1 false)
  %next_dst = getelementptr i32, ptr %dst, i64 3
  br label %search
done:
  ret i1 true
}

define internal i1 @ply_split_quad(ptr captures(none) %p, ptr captures(none) %q, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %ring = alloca [4 x i32], align 4
  %v = call <4 x i32> @ply_quad_ring(ptr %q)
  store <4 x i32> %v, ptr %ring, align 4
  %ok = call i1 @ply_clip(ptr %p, ptr %ring, i64 4, ptr %out)
  ret i1 %ok
}

; Reserve a packed {count, capacity, pointer} index array in a fresh mesh.
define internal i1 @ply_alloc_indices(ptr captures(none) %fields, i64 %count) nounwind {
entry:
  %empty = icmp eq i64 %count, 0
  br i1 %empty, label %done, label %alloc
alloc:
  %bytes = shl i64 %count, 2
  %arr = call ptr @lml_alloc_zero(i64 %bytes)
  %oom = icmp eq ptr %arr, null
  br i1 %oom, label %fail, label %save
save:
  %cap = getelementptr i32, ptr %fields, i64 1
  %data = getelementptr i32, ptr %fields, i64 2
  %n = trunc i64 %count to i32
  store i32 %n, ptr %fields, align 4
  store i32 %n, ptr %cap, align 4
  store ptr %arr, ptr %data, align 8
  br label %done
done:
  ret i1 true
fail:
  ret i1 false
}

define internal i1 @ply_build_faces(ptr captures(none) %faces, ptr captures(none) %mesh, i1 %tq, i1 %ids) nounwind {
entry:
  %records = load %struct.PlyFaces, ptr %faces, align 8
  %base = extractvalue %struct.PlyFaces %records, 0
  %used = extractvalue %struct.PlyFaces %records, 1
  %nti = extractvalue %struct.PlyFaces %records, 3
  %nqi = extractvalue %struct.PlyFaces %records, 4
  %nt = udiv i64 %nti, 3
  %nq = udiv i64 %nqi, 4
  %nf = add i64 %nt, %nq
  %nfi = select i1 %ids, i64 %nf, i64 0
  %tp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 5
  %qp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 8
  %fp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 11
  %t_ok = call i1 @ply_alloc_indices(ptr %tp, i64 %nti)
  br i1 %t_ok, label %alloc_q, label %fail
alloc_q:
  %q_ok = call i1 @ply_alloc_indices(ptr %qp, i64 %nqi)
  br i1 %q_ok, label %alloc_f, label %fail
alloc_f:
  %f_ok = call i1 @ply_alloc_indices(ptr %fp, i64 %nfi)
  br i1 %f_ok, label %prepare, label %fail
prepare:
  %m = load %struct.LmlPlyTriQuadMesh, ptr %mesh, align 8
  %p = extractvalue %struct.LmlPlyTriQuadMesh %m, 2
  %tris = extractvalue %struct.LmlPlyTriQuadMesh %m, 7
  %quads = extractvalue %struct.LmlPlyTriQuadMesh %m, 10
  %fi = extractvalue %struct.LmlPlyTriQuadMesh %m, 13
  br label %loop
loop:
  %off = phi i64 [ 0, %prepare ], [ %next, %advance ]
  %t = phi i64 [ 0, %prepare ], [ %tn, %advance ]
  %q = phi i64 [ 0, %prepare ], [ %qn, %advance ]
  %end = icmp eq i64 %off, %used
  br i1 %end, label %done, label %face
face:
  %rec = getelementptr i32, ptr %base, i64 %off
  %arity = load i32, ptr %rec, align 4
  %n = zext i32 %arity to i64
  %idp = getelementptr i32, ptr %rec, i64 1
  %id = load i32, ptr %idp, align 4
  %ring = getelementptr i32, ptr %rec, i64 2
  %four = icmp eq i32 %arity, 4
  %quad = and i1 %four, %tq
  br i1 %quad, label %keep, label %clip
keep:
  %qd = getelementptr [4 x i32], ptr %quads, i64 %q
  %v = call <4 x i32> @ply_quad_ring(ptr %ring)
  store <4 x i32> %v, ptr %qd, align 4
  %q1 = add i64 %q, 1
  %qid = add i64 %nt, %q
  br label %assign
clip:
  %td = getelementptr [3 x i32], ptr %tris, i64 %t
  %ok = call i1 @ply_clip(ptr %p, ptr %ring, i64 %n, ptr %td)
  %count = sub i64 %n, 2
  %t1 = add i64 %t, %count
  br i1 %ok, label %assign, label %fail
assign:
  ; Separate ranges in the final ID array avoid a second merge allocation.
  %tn = phi i64 [ %t, %keep ], [ %t1, %clip ]
  %qn = phi i64 [ %q1, %keep ], [ %q, %clip ]
  %start = phi i64 [ %qid, %keep ], [ %t, %clip ]
  %copies = phi i64 [ 1, %keep ], [ %count, %clip ]
  br i1 %ids, label %write_id, label %advance
write_id:
  %j = phi i64 [ 0, %assign ], [ %j1, %write_id ]
  %idx = add i64 %start, %j
  %dst = getelementptr i32, ptr %fi, i64 %idx
  store i32 %id, ptr %dst, align 4
  %j1 = add i64 %j, 1
  %more = icmp ult i64 %j1, %copies
  br i1 %more, label %write_id, label %advance
advance:
  %size = add i64 %n, 2
  %next = add i64 %off, %size
  br label %loop
done:
  ret i1 true
fail:
  ret i1 false
}

; ============================================================================
; Unified PLY Header & Scalar Parsing Helpers
; ============================================================================

; Type IDs: 0=i8, 1=u8, 2=i16, 3=u16, 4=i32, 5=u32, 6=f32, 7=f64, -1=unknown
define internal i32 @ply_type_id(ptr captures(address_is_null) %s) nounwind memory(read) {
entry:
  %c0 = call i32 @lml_str_eq(ptr %s, ptr @s_t_char)
  %c1 = call i32 @lml_str_eq(ptr %s, ptr @s_t_int8)
  %b0 = or i32 %c0, %c1
  %k0 = icmp ne i32 %b0, 0
  br i1 %k0, label %r0, label %t1
r0:
  ret i32 0
t1:
  %u0 = call i32 @lml_str_eq(ptr %s, ptr @s_t_uchar)
  %u1 = call i32 @lml_str_eq(ptr %s, ptr @s_t_uint8)
  %b1 = or i32 %u0, %u1
  %k1 = icmp ne i32 %b1, 0
  br i1 %k1, label %r1, label %t2
r1:
  ret i32 1
t2:
  %s0 = call i32 @lml_str_eq(ptr %s, ptr @s_t_short)
  %s1 = call i32 @lml_str_eq(ptr %s, ptr @s_t_int16)
  %b2 = or i32 %s0, %s1
  %k2 = icmp ne i32 %b2, 0
  br i1 %k2, label %r2, label %t3
r2:
  ret i32 2
t3:
  %us0 = call i32 @lml_str_eq(ptr %s, ptr @s_t_ushort)
  %us1 = call i32 @lml_str_eq(ptr %s, ptr @s_t_uint16)
  %b3 = or i32 %us0, %us1
  %k3 = icmp ne i32 %b3, 0
  br i1 %k3, label %r3, label %t4
r3:
  ret i32 3
t4:
  %i0 = call i32 @lml_str_eq(ptr %s, ptr @s_t_int)
  %i1 = call i32 @lml_str_eq(ptr %s, ptr @s_t_int32)
  %b4 = or i32 %i0, %i1
  %k4 = icmp ne i32 %b4, 0
  br i1 %k4, label %r4, label %t5
r4:
  ret i32 4
t5:
  %ui0 = call i32 @lml_str_eq(ptr %s, ptr @s_t_uint)
  %ui1 = call i32 @lml_str_eq(ptr %s, ptr @s_t_uint32)
  %b5 = or i32 %ui0, %ui1
  %k5 = icmp ne i32 %b5, 0
  br i1 %k5, label %r5, label %t6
r5:
  ret i32 5
t6:
  %f0 = call i32 @lml_str_eq(ptr %s, ptr @s_t_float)
  %f1 = call i32 @lml_str_eq(ptr %s, ptr @s_t_float32)
  %b6 = or i32 %f0, %f1
  %k6 = icmp ne i32 %b6, 0
  br i1 %k6, label %r6, label %t7
r6:
  ret i32 6
t7:
  %d0 = call i32 @lml_str_eq(ptr %s, ptr @s_t_double)
  %d1 = call i32 @lml_str_eq(ptr %s, ptr @s_t_float64)
  %b7 = or i32 %d0, %d1
  %k7 = icmp ne i32 %b7, 0
  br i1 %k7, label %r7, label %bad
r7:
  ret i32 7
bad:
  ret i32 -1
}

; Vertex property roles: 1=x,2=y,3=z, 4=nx,5=ny,6=nz,
;   7=u,8=v, 9=s,10=t, 11=texture_u,12=texture_v, 13=texture_s,14=texture_t, 0=other
define internal i32 @ply_vert_role(ptr captures(address_is_null) %s) nounwind memory(read) {
entry:
  %eq1 = call i32 @lml_str_eq(ptr %s, ptr @s_px)
  %k1 = icmp ne i32 %eq1, 0
  br i1 %k1, label %r1, label %c2
r1:
  ret i32 1
c2:
  %eq2 = call i32 @lml_str_eq(ptr %s, ptr @s_py)
  %k2 = icmp ne i32 %eq2, 0
  br i1 %k2, label %r2, label %c3
r2:
  ret i32 2
c3:
  %eq3 = call i32 @lml_str_eq(ptr %s, ptr @s_pz)
  %k3 = icmp ne i32 %eq3, 0
  br i1 %k3, label %r3, label %c4
r3:
  ret i32 3
c4:
  %eq4 = call i32 @lml_str_eq(ptr %s, ptr @s_pnx)
  %k4 = icmp ne i32 %eq4, 0
  br i1 %k4, label %r4, label %c5
r4:
  ret i32 4
c5:
  %eq5 = call i32 @lml_str_eq(ptr %s, ptr @s_pny)
  %k5 = icmp ne i32 %eq5, 0
  br i1 %k5, label %r5, label %c6
r5:
  ret i32 5
c6:
  %eq6 = call i32 @lml_str_eq(ptr %s, ptr @s_pnz)
  %k6 = icmp ne i32 %eq6, 0
  br i1 %k6, label %r6, label %c7
r6:
  ret i32 6
c7:
  %eq7 = call i32 @lml_str_eq(ptr %s, ptr @s_pu)
  %k7 = icmp ne i32 %eq7, 0
  br i1 %k7, label %r7, label %c8
r7:
  ret i32 7
c8:
  %eq8 = call i32 @lml_str_eq(ptr %s, ptr @s_pv)
  %k8 = icmp ne i32 %eq8, 0
  br i1 %k8, label %r8, label %c9
r8:
  ret i32 8
c9:
  %eq9 = call i32 @lml_str_eq(ptr %s, ptr @s_ps)
  %k9 = icmp ne i32 %eq9, 0
  br i1 %k9, label %r9, label %c10
r9:
  ret i32 9
c10:
  %eq10 = call i32 @lml_str_eq(ptr %s, ptr @s_pt)
  %k10 = icmp ne i32 %eq10, 0
  br i1 %k10, label %r10, label %c11
r10:
  ret i32 10
c11:
  %eq11 = call i32 @lml_str_eq(ptr %s, ptr @s_ptu)
  %k11 = icmp ne i32 %eq11, 0
  br i1 %k11, label %r11, label %c12
r11:
  ret i32 11
c12:
  %eq12 = call i32 @lml_str_eq(ptr %s, ptr @s_ptv)
  %k12 = icmp ne i32 %eq12, 0
  br i1 %k12, label %r12, label %c13
r12:
  ret i32 12
c13:
  %eq13 = call i32 @lml_str_eq(ptr %s, ptr @s_pts)
  %k13 = icmp ne i32 %eq13, 0
  br i1 %k13, label %r13, label %c14
r13:
  ret i32 13
c14:
  %eq14 = call i32 @lml_str_eq(ptr %s, ptr @s_ptt)
  %k14 = icmp ne i32 %eq14, 0
  br i1 %k14, label %r14, label %r0
r14:
  ret i32 14
r0:
  ret i32 0
}

; Return token length, 0 at EOL/EOF, or -1 on overflow or embedded NUL.
define internal i32 @ply_next_tok(ptr captures(none) %buf, i64 %len, ptr captures(none) %pos_p, ptr captures(none) %dst) nounwind memory(argmem: readwrite) {
entry:
  %p0 = load i64, ptr %pos_p, align 8
  br label %skip_sp
skip_sp:
  %p = phi i64 [ %p0, %entry ], [ %p1, %chk_sp ]
  %eof = icmp sge i64 %p, %len
  br i1 %eof, label %ret0, label %chk_sp
chk_sp:
  %bp = getelementptr i8, ptr %buf, i64 %p
  %b = load i8, ptr %bp, align 1
  %is_sp = icmp eq i8 %b, 32
  %is_tb = icmp eq i8 %b, 9
  %is_cr = icmp eq i8 %b, 13
  %w = or i1 %is_sp, %is_tb
  %p1 = add i64 %p, 1
  br i1 %w, label %skip_sp, label %chk_nl
chk_nl:
  %is_lf = icmp eq i8 %b, 10
  %is_nl = or i1 %is_lf, %is_cr
  br i1 %is_nl, label %ret0, label %copy
copy:
  br label %cloop
cloop:
  %cp = phi i64 [ %p, %copy ], [ %cp1, %cnext ]
  %oi = phi i32 [ 0, %copy ], [ %oi_n, %cnext ]
  %ceof = icmp sge i64 %cp, %len
  br i1 %ceof, label %cdone, label %cload
cload:
  %cbp = getelementptr i8, ptr %buf, i64 %cp
  %cb = load i8, ptr %cbp, align 1
  %e0 = icmp eq i8 %cb, 32
  %e1 = icmp eq i8 %cb, 9
  %e2 = icmp eq i8 %cb, 10
  %e3 = icmp eq i8 %cb, 13
  %ea = or i1 %e0, %e1
  %eb = or i1 %e2, %e3
  %end_t = or i1 %ea, %eb
  br i1 %end_t, label %cdone, label %cstep
cstep:
  %fit = icmp slt i32 %oi, 63
  %nonzero = icmp ne i8 %cb, 0
  %valid = and i1 %fit, %nonzero
  br i1 %valid, label %cnext, label %invalid
invalid:
  store i8 0, ptr %dst, align 1
  ret i32 -1
cnext:
  %o64 = sext i32 %oi to i64
  %dp = getelementptr i8, ptr %dst, i64 %o64
  store i8 %cb, ptr %dp, align 1
  %oi_n = add i32 %oi, 1
  %cp1 = add i64 %cp, 1
  br label %cloop
cdone:
  %o64f = sext i32 %oi to i64
  %dpf = getelementptr i8, ptr %dst, i64 %o64f
  store i8 0, ptr %dpf, align 1
  store i64 %cp, ptr %pos_p, align 8
  ret i32 %oi
ret0:
  store i8 0, ptr %dst, align 1
  store i64 %p, ptr %pos_p, align 8
  ret i32 0
}

; Consume a line terminator. Comment and obj_info lines allow arbitrary
; non-NUL text up to the line ending without enforcing the 63-byte token cap.
define internal i1 @ply_end_line(ptr captures(none) %buf, i64 %len, ptr captures(none) %pos_p, i1 %allow_text) nounwind memory(argmem: readwrite) {
entry:
  %token = alloca [64 x i8], align 1
  br i1 %allow_text, label %skip_text, label %scan
skip_text:
  %p0 = load i64, ptr %pos_p, align 8
  br label %text_loop
text_loop:
  %tp = phi i64 [ %p0, %skip_text ], [ %tp1, %text_step ]
  %t_in = icmp ult i64 %tp, %len
  br i1 %t_in, label %text_load, label %fail
text_load:
  %tbp = getelementptr i8, ptr %buf, i64 %tp
  %tb = load i8, ptr %tbp, align 1
  %t_lf = icmp eq i8 %tb, 10
  %t_cr = icmp eq i8 %tb, 13
  %t_eol = or i1 %t_lf, %t_cr
  br i1 %t_eol, label %text_eol, label %text_chk_nul
text_chk_nul:
  %t_nul = icmp eq i8 %tb, 0
  br i1 %t_nul, label %fail, label %text_step
text_step:
  %tp1 = add i64 %tp, 1
  br label %text_loop
text_eol:
  store i64 %tp, ptr %pos_p, align 8
  br label %consume
scan:
  %size = call i32 @ply_next_tok(ptr %buf, i64 %len, ptr %pos_p, ptr %token)
  %p_sc = load i64, ptr %pos_p, align 8
  %in = icmp ult i64 %p_sc, %len
  %eol = icmp eq i32 %size, 0
  %valid = and i1 %in, %eol
  br i1 %valid, label %consume, label %fail
consume:
  %p = phi i64 [ %tp, %text_eol ], [ %p_sc, %scan ]
  %bp = getelementptr i8, ptr %buf, i64 %p
  %b = load i8, ptr %bp, align 1
  %cr = icmp eq i8 %b, 13
  %p1 = add i64 %p, 1
  %more = icmp ult i64 %p1, %len
  %check = and i1 %cr, %more
  br i1 %check, label %peek, label %done
peek:
  %np = getelementptr i8, ptr %buf, i64 %p1
  %next = load i8, ptr %np, align 1
  %lf = icmp eq i8 %next, 10
  %p2 = add i64 %p, 2
  %after = select i1 %lf, i64 %p2, i64 %p1
  br label %done
done:
  %new = phi i64 [ %p1, %consume ], [ %after, %peek ]
  store i64 %new, ptr %pos_p, align 8
  ret i1 true
fail:
  ret i1 false
}

define internal i64 @ply_skip_ws_any(ptr captures(none) %buf, i64 %len, i64 %p0) nounwind memory(argmem: read) {
entry:
  br label %loop
loop:
  %p = phi i64 [ %p0, %entry ], [ %p1, %chk ]
  %eof = icmp sge i64 %p, %len
  br i1 %eof, label %done, label %chk
chk:
  %bp = getelementptr i8, ptr %buf, i64 %p
  %b = load i8, ptr %bp, align 1
  %w0 = icmp eq i8 %b, 32
  %w1 = icmp eq i8 %b, 10
  %w2 = icmp eq i8 %b, 13
  %w3 = icmp eq i8 %b, 9
  %a0 = or i1 %w0, %w1
  %a1 = or i1 %w2, %w3
  %ws = or i1 %a0, %a1
  %p1 = add i64 %p, 1
  br i1 %ws, label %loop, label %done
done:
  ret i64 %p
}

; Unified scalar read -> double (fmt: 0=ascii, 1=binary LE, 2=binary BE).
; Strictly bounds-checked and safe on non-NUL buffers; returns 1 on success, 0 on error.
define internal i32 @ply_read_scalar_f64(ptr %buf, i64 %len, ptr captures(none) %pos_p, i32 %fmt, i32 %tid, ptr captures(address_is_null) %out_val) nounwind memory(argmem: readwrite) {
entry:
  %int_value = alloca i64, align 8
  %end_p = alloca ptr, align 8
  %integer = icmp ult i32 %tid, 6
  br i1 %integer, label %read_int, label %read_fp
read_int:
  %success = call i32 @ply_read_scalar_i64(ptr %buf, i64 %len, ptr %pos_p, i32 %fmt, i32 %tid, ptr %int_value)
  %valid = icmp ne i32 %success, 0
  br i1 %valid, label %convert, label %fail
convert:
  %iv = load i64, ptr %int_value, align 8
  %value = sitofp i64 %iv to double
  store double %value, ptr %out_val, align 8
  ret i32 1
read_fp:
  %pos = load i64, ptr %pos_p, align 8
  %is_asc = icmp eq i32 %fmt, 0
  br i1 %is_asc, label %do_ascii, label %do_bin

do_ascii:
  %p1 = call i64 @ply_skip_ws_any(ptr %buf, i64 %len, i64 %pos)
  %eof = icmp sge i64 %p1, %len
  br i1 %eof, label %fail, label %parse_a
parse_a:
  %ap = getelementptr i8, ptr %buf, i64 %p1
  %rem_a = sub i64 %len, %p1
  %ok_a = call i32 @lml_parse_f64_slice(ptr %ap, i64 %rem_a, ptr %end_p, ptr %out_val)
  %ok_ab = icmp ne i32 %ok_a, 0
  br i1 %ok_ab, label %chk_end_a, label %fail
chk_end_a:
  %ep = load ptr, ptr %end_p, align 8
  %ep_i = ptrtoaddr ptr %ep to i64
  %buf_i = ptrtoaddr ptr %buf to i64
  %npos = sub i64 %ep_i, %buf_i
  %adv = icmp sgt i64 %npos, %p1
  %inb = icmp sle i64 %npos, %len
  %ok_pos = and i1 %adv, %inb
  br i1 %ok_pos, label %chk_delim_a, label %fail
chk_delim_a:
  %at_eof = icmp eq i64 %npos, %len
  br i1 %at_eof, label %commit_a, label %ld_delim_a
ld_delim_a:
  %dp = getelementptr i8, ptr %buf, i64 %npos
  %db = load i8, ptr %dp, align 1
  %d0 = icmp eq i8 %db, 32
  %d1 = icmp eq i8 %db, 10
  %d2 = icmp eq i8 %db, 13
  %d3 = icmp eq i8 %db, 9
  %da = or i1 %d0, %d1
  %dc = or i1 %d2, %d3
  %is_ws = or i1 %da, %dc
  br i1 %is_ws, label %commit_a, label %fail
commit_a:
  ; Round ASCII float properties just as a binary f32 load would.
  %single = icmp eq i32 %tid, 6
  br i1 %single, label %round_f32, label %save_pos
round_f32:
  %parsed = load double, ptr %out_val, align 8
  %rounded = fptrunc double %parsed to float
  %extended = fpext float %rounded to double
  %magnitude = call double @llvm.fabs.f64(double %extended)
  %finite = fcmp olt double %magnitude, f0x7FF0000000000000
  store double %extended, ptr %out_val, align 8
  br i1 %finite, label %save_pos, label %fail
save_pos:
  store i64 %npos, ptr %pos_p, align 8
  ret i32 1

do_bin:
  %neg_p = icmp slt i64 %pos, 0
  %past = icmp sgt i64 %pos, %len
  %bad_p = or i1 %neg_p, %past
  br i1 %bad_p, label %fail, label %disp
disp:
  %rem = sub i64 %len, %pos
  %p = getelementptr i8, ptr %buf, i64 %pos
  %be = icmp eq i32 %fmt, 2
  switch i32 %tid, label %fail [
    i32 6, label %t_f32
    i32 7, label %t_f64
  ]
t_f32:
  %ok6 = icmp sge i64 %rem, 4
  br i1 %ok6, label %r_f32, label %fail
r_f32:
  %r6 = load i32, ptr %p, align 1
  %s6 = call i32 @llvm.bswap.i32(i32 %r6)
  %v6 = select i1 %be, i32 %s6, i32 %r6
  %n6 = add i64 %pos, 4
  store i64 %n6, ptr %pos_p, align 8
  %f6 = bitcast i32 %v6 to float
  %d6 = fpext float %f6 to double
  store double %d6, ptr %out_val, align 8
  ret i32 1
t_f64:
  %ok7 = icmp sge i64 %rem, 8
  br i1 %ok7, label %r_f64, label %fail
r_f64:
  %r7 = load i64, ptr %p, align 1
  %s7 = call i64 @llvm.bswap.i64(i64 %r7)
  %v7 = select i1 %be, i64 %s7, i64 %r7
  %n7 = add i64 %pos, 8
  store i64 %n7, ptr %pos_p, align 8
  %d7 = bitcast i64 %v7 to double
  store double %d7, ptr %out_val, align 8
  ret i32 1
fail:
  ret i32 0
}

@ply_min = private constant [6 x i64] [i64 -128, i64 0, i64 -32768, i64 0, i64 -2147483648, i64 0]
@ply_max = private constant [6 x i64] [i64 127, i64 255, i64 32767, i64 65535, i64 2147483647, i64 4294967295]

; Integer properties, list counts and indices use only type IDs 0..5.
; Returns 1 on success, 0 on error.
define internal i32 @ply_read_scalar_i64(ptr %buf, i64 %len, ptr captures(none) %pos_p, i32 %fmt, i32 %tid, ptr captures(address_is_null) %out_val) nounwind memory(argmem: readwrite) {
entry:
  %end_p = alloca ptr, align 8
  %integer = icmp ult i32 %tid, 6
  br i1 %integer, label %read, label %fail
read:
  %pos = load i64, ptr %pos_p, align 8
  %is_asc = icmp eq i32 %fmt, 0
  br i1 %is_asc, label %do_ascii, label %do_bin

do_ascii:
  %p1 = call i64 @ply_skip_ws_any(ptr %buf, i64 %len, i64 %pos)
  %eof = icmp sge i64 %p1, %len
  br i1 %eof, label %fail, label %parse_a
parse_a:
  %ap = getelementptr i8, ptr %buf, i64 %p1
  %rem_a = sub i64 %len, %p1
  %ok_a = call i32 @lml_parse_i64_slice(ptr %ap, i64 %rem_a, ptr %end_p, ptr %out_val)
  %ok_ab = icmp ne i32 %ok_a, 0
  br i1 %ok_ab, label %chk_end_a, label %fail
chk_end_a:
  %ep = load ptr, ptr %end_p, align 8
  %ep_i = ptrtoaddr ptr %ep to i64
  %buf_i = ptrtoaddr ptr %buf to i64
  %npos = sub i64 %ep_i, %buf_i
  %adv = icmp sgt i64 %npos, %p1
  %inb = icmp sle i64 %npos, %len
  %ok_pos = and i1 %adv, %inb
  br i1 %ok_pos, label %chk_delim_a, label %fail
chk_delim_a:
  %at_eof = icmp eq i64 %npos, %len
  br i1 %at_eof, label %commit_a, label %ld_delim_a
ld_delim_a:
  %dp = getelementptr i8, ptr %buf, i64 %npos
  %db = load i8, ptr %dp, align 1
  %d0 = icmp eq i8 %db, 32
  %d1 = icmp eq i8 %db, 10
  %d2 = icmp eq i8 %db, 13
  %d3 = icmp eq i8 %db, 9
  %da = or i1 %d0, %d1
  %dc = or i1 %d2, %d3
  %is_ws = or i1 %da, %dc
  br i1 %is_ws, label %commit_a, label %fail
commit_a:
  %tid64 = zext i32 %tid to i64
  %minp = getelementptr i64, ptr @ply_min, i64 %tid64
  %maxp = getelementptr i64, ptr @ply_max, i64 %tid64
  %min = load i64, ptr %minp, align 8
  %max = load i64, ptr %maxp, align 8
  %val = load i64, ptr %out_val, align 8
  %lo = icmp sge i64 %val, %min
  %hi = icmp sle i64 %val, %max
  %fits = and i1 %lo, %hi
  br i1 %fits, label %accepted, label %fail
accepted:
  store i64 %npos, ptr %pos_p, align 8
  ret i32 1

do_bin:
  %neg_p = icmp slt i64 %pos, 0
  %past = icmp sgt i64 %pos, %len
  %bad_p = or i1 %neg_p, %past
  br i1 %bad_p, label %fail, label %disp
disp:
  %rem = sub i64 %len, %pos
  %p = getelementptr i8, ptr %buf, i64 %pos
  %be = icmp eq i32 %fmt, 2
  switch i32 %tid, label %fail [
    i32 0, label %t_i8
    i32 1, label %t_u8
    i32 2, label %t_i16
    i32 3, label %t_u16
    i32 4, label %t_i32
    i32 5, label %t_u32
  ]
t_i8:
  %ok0 = icmp sge i64 %rem, 1
  br i1 %ok0, label %r_i8, label %fail
r_i8:
  %v0 = load i8, ptr %p, align 1
  %n0 = add i64 %pos, 1
  store i64 %n0, ptr %pos_p, align 8
  %i0 = sext i8 %v0 to i64
  store i64 %i0, ptr %out_val, align 8
  ret i32 1
t_u8:
  %ok1 = icmp sge i64 %rem, 1
  br i1 %ok1, label %r_u8, label %fail
r_u8:
  %v1 = load i8, ptr %p, align 1
  %n1 = add i64 %pos, 1
  store i64 %n1, ptr %pos_p, align 8
  %i1 = zext i8 %v1 to i64
  store i64 %i1, ptr %out_val, align 8
  ret i32 1
t_i16:
  %ok2 = icmp sge i64 %rem, 2
  br i1 %ok2, label %r_i16, label %fail
r_i16:
  %r2 = load i16, ptr %p, align 1
  %s2 = call i16 @llvm.bswap.i16(i16 %r2)
  %v2 = select i1 %be, i16 %s2, i16 %r2
  %n2 = add i64 %pos, 2
  store i64 %n2, ptr %pos_p, align 8
  %i2 = sext i16 %v2 to i64
  store i64 %i2, ptr %out_val, align 8
  ret i32 1
t_u16:
  %ok3 = icmp sge i64 %rem, 2
  br i1 %ok3, label %r_u16, label %fail
r_u16:
  %r3 = load i16, ptr %p, align 1
  %s3 = call i16 @llvm.bswap.i16(i16 %r3)
  %v3 = select i1 %be, i16 %s3, i16 %r3
  %n3 = add i64 %pos, 2
  store i64 %n3, ptr %pos_p, align 8
  %i3 = zext i16 %v3 to i64
  store i64 %i3, ptr %out_val, align 8
  ret i32 1
t_i32:
  %ok4 = icmp sge i64 %rem, 4
  br i1 %ok4, label %r_i32, label %fail
r_i32:
  %r4 = load i32, ptr %p, align 1
  %s4 = call i32 @llvm.bswap.i32(i32 %r4)
  %v4 = select i1 %be, i32 %s4, i32 %r4
  %n4 = add i64 %pos, 4
  store i64 %n4, ptr %pos_p, align 8
  %i4 = sext i32 %v4 to i64
  store i64 %i4, ptr %out_val, align 8
  ret i32 1
t_u32:
  %ok5 = icmp sge i64 %rem, 4
  br i1 %ok5, label %r_u32, label %fail
r_u32:
  %r5 = load i32, ptr %p, align 1
  %s5 = call i32 @llvm.bswap.i32(i32 %r5)
  %v5 = select i1 %be, i32 %s5, i32 %r5
  %n5 = add i64 %pos, 4
  store i64 %n5, ptr %pos_p, align 8
  %i5 = zext i32 %v5 to i64
  store i64 %i5, ptr %out_val, align 8
  ret i32 1
fail:
  ret i32 0
}

; ============================================================================
; Unified PLY Parser Core (mode 0 = LmlPlyMesh, mode 1 = LmlPlyTriQuadMesh)
; ============================================================================

define internal i32 @ply_parse_core(ptr %data, i64 %in_len, i32 %mode, i1 %skip_other_faces, ptr captures(address_is_null) %out_mesh) nounwind {
entry:
  %gz_buf = alloca ptr, align 8
  %gz_len = alloca i64, align 8
  %pos = alloca i64, align 8
  %tok0 = alloca [64 x i8], align 1
  %tok1 = alloca [64 x i8], align 1
  %tok2 = alloca [64 x i8], align 1
  %tok3 = alloca [64 x i8], align 1
  %elems_ptr = alloca ptr, align 8
  %elems_cap = alloca i32, align 4
  %props_ptr = alloca ptr, align 8
  %props_cap = alloca i32, align 4
  %tmp_i64 = alloca i64, align 8
  %tmp_f64 = alloca double, align 8
  %end_p = alloca ptr, align 8
  %faces = alloca %struct.PlyFaces, align 8
  %face_id = alloca i32, align 4
  %record = alloca ptr, align 8
  store %struct.PlyFaces zeroinitializer, ptr %faces, align 8
  store i32 0, ptr %face_id, align 4
  %tmp_mesh = alloca %struct.LmlPlyTriQuadMesh, align 8

  %null_out = icmp eq ptr %out_mesh, null
  br i1 %null_out, label %ret0, label %check_input

check_input:
  %is_tq = icmp ne i32 %mode, 0
  call void @llvm.memset.p0.i8.i64(ptr %tmp_mesh, i8 0, i64 80, i1 false)
  store ptr null, ptr %elems_ptr, align 8
  store i32 0, ptr %elems_cap, align 4
  store ptr null, ptr %props_ptr, align 8
  store i32 0, ptr %props_cap, align 4
  %null_data = icmp eq ptr %data, null
  %short_in = icmp slt i64 %in_len, 4
  %bad_in = or i1 %null_data, %short_in
  br i1 %bad_in, label %ret0, label %chk_gz

chk_gz:
  %g0 = load i8, ptr %data, align 1
  %gp1 = getelementptr i8, ptr %data, i64 1
  %g1 = load i8, ptr %gp1, align 1
  %ig0 = icmp eq i8 %g0, 31
  %ig1 = icmp eq i8 %g1, -117 ; 0x8B
  %is_gz = and i1 %ig0, %ig1
  br i1 %is_gz, label %do_gz, label %start_parse

do_gz:
  store ptr null, ptr %gz_buf, align 8
  store i64 0, ptr %gz_len, align 8
  %gok = call i32 @lml_gzip_decompress_alloc(ptr %data, i64 %in_len, ptr %gz_buf, ptr %gz_len)
  %g_good = icmp ne i32 %gok, 0
  br i1 %g_good, label %gz_ok, label %gz_fail
gz_ok:
  %gb = load ptr, ptr %gz_buf, align 8
  %gl = load i64, ptr %gz_len, align 8
  %gb_null = icmp eq ptr %gb, null
  %gl_short = icmp slt i64 %gl, 4
  %bad_gz = or i1 %gb_null, %gl_short
  br i1 %bad_gz, label %gz_fail_free, label %start_parse
gz_fail_free:
  call void @lml_free(ptr %gb)
  ret i32 0
gz_fail:
  %gb_f = load ptr, ptr %gz_buf, align 8
  call void @lml_free(ptr %gb_f)
  ret i32 0

start_parse:
  %buf = phi ptr [ %data, %chk_gz ], [ %gb, %gz_ok ]
  %len = phi i64 [ %in_len, %chk_gz ], [ %gl, %gz_ok ]
  %own_buf = phi i1 [ false, %chk_gz ], [ true, %gz_ok ]
  store i64 0, ptr %pos, align 8
  %e_sz0 = ptrtoint ptr getelementptr (%struct.PlyElem, ptr null, i64 16) to i64
  %p_sz0 = ptrtoint ptr getelementptr (%struct.PlyProp, ptr null, i64 64) to i64
  %ep_init = call ptr @lml_alloc_zero(i64 %e_sz0)
  %pp_init = call ptr @lml_alloc_zero(i64 %p_sz0)
  store ptr %ep_init, ptr %elems_ptr, align 8
  store i32 16, ptr %elems_cap, align 4
  store ptr %pp_init, ptr %props_ptr, align 8
  store i32 64, ptr %props_cap, align 4
  %ep_null = icmp eq ptr %ep_init, null
  %pp_null = icmp eq ptr %pp_init, null
  %init_oom = or i1 %ep_null, %pp_null
  br i1 %init_oom, label %fail_all, label %chk_magic

chk_magic:
  %t0p = getelementptr [64 x i8], ptr %tok0, i64 0, i64 0
  %t1p = getelementptr [64 x i8], ptr %tok1, i64 0, i64 0
  %t2p = getelementptr [64 x i8], ptr %tok2, i64 0, i64 0
  %t3p = getelementptr [64 x i8], ptr %tok3, i64 0, i64 0
  %l0 = call i32 @ply_next_tok(ptr %buf, i64 %len, ptr %pos, ptr %t0p)
  %is_ply = call i32 @lml_str_eq(ptr %t0p, ptr @s_ply)
  %magic_end = call i1 @ply_end_line(ptr %buf, i64 %len, ptr %pos, i1 false)
  %match = icmp ne i32 %is_ply, 0
  %start_pos = load i8, ptr %buf, align 1
  %starts_p = icmp eq i8 %start_pos, 112
  %magic = and i1 %match, %starts_p
  %ok_ply = and i1 %magic, %magic_end
  br i1 %ok_ply, label %hdr_loop, label %fail_all

hdr_loop:
  %fmt = phi i32 [ -1, %chk_magic ], [ %fmt_n, %hdr_next ]
  %nelems = phi i32 [ 0, %chk_magic ], [ %nelems_n, %hdr_next ]
  %nprops = phi i32 [ 0, %chk_magic ], [ %nprops_n, %hdr_next ]
  %v_el = phi i32 [ -1, %chk_magic ], [ %v_el_n, %hdr_next ]
  %f_el = phi i32 [ -1, %chk_magic ], [ %f_el_n, %hdr_next ]
  %v_cnt = phi i64 [ 0, %chk_magic ], [ %v_cnt_n, %hdr_next ]
  %f_cnt = phi i64 [ 0, %chk_magic ], [ %f_cnt_n, %hdr_next ]
  %p_cur = load i64, ptr %pos, align 8
  %h_eof = icmp sge i64 %p_cur, %len
  br i1 %h_eof, label %fail_all, label %hdr_line

hdr_line:
  %lt0 = call i32 @ply_next_tok(ptr %buf, i64 %len, ptr %pos, ptr %t0p)
  %is_empty = icmp eq i32 %lt0, 0
  br i1 %is_empty, label %skip_hdr_line, label %chk_end

chk_end:
  %is_end = call i32 @lml_str_eq(ptr %t0p, ptr @s_end_hdr)
  %b_end = icmp ne i32 %is_end, 0
  br i1 %b_end, label %end_hdr, label %chk_fmt
end_hdr:
  %header_end = call i1 @ply_end_line(ptr %buf, i64 %len, ptr %pos, i1 false)
  br i1 %header_end, label %validate_hdr, label %fail_all

chk_fmt:
  %is_fmt = call i32 @lml_str_eq(ptr %t0p, ptr @s_format)
  %b_fmt = icmp ne i32 %is_fmt, 0
  br i1 %b_fmt, label %do_fmt, label %chk_el
do_fmt:
  %lf1 = call i32 @ply_next_tok(ptr %buf, i64 %len, ptr %pos, ptr %t1p)
  %lf2 = call i32 @ply_next_tok(ptr %buf, i64 %len, ptr %pos, ptr %t2p)
  %ver = call i32 @lml_str_eq(ptr %t2p, ptr @s_version)
  %valid_version = icmp ne i32 %ver, 0
  %first_format = icmp eq i32 %fmt, -1
  %has_f1 = and i1 %valid_version, %first_format
  br i1 %has_f1, label %chk_fmt_val, label %fail_all
chk_fmt_val:
  %e_asc = call i32 @lml_str_eq(ptr %t1p, ptr @s_ascii)
  %e_ble = call i32 @lml_str_eq(ptr %t1p, ptr @s_ble)
  %e_bbe = call i32 @lml_str_eq(ptr %t1p, ptr @s_bbe)
  %b_asc = icmp ne i32 %e_asc, 0
  %b_ble = icmp ne i32 %e_ble, 0
  %b_bbe = icmp ne i32 %e_bbe, 0
  %any_f0 = or i1 %b_asc, %b_ble
  %any_f = or i1 %any_f0, %b_bbe
  br i1 %any_f, label %set_fmt, label %fail_all
set_fmt:
  %f0 = select i1 %b_bbe, i32 2, i32 0
  %fv = select i1 %b_ble, i32 1, i32 %f0
  %fmt_end = call i1 @ply_end_line(ptr %buf, i64 %len, ptr %pos, i1 false)
  br i1 %fmt_end, label %hdr_next, label %fail_all

chk_el:
  %is_el = call i32 @lml_str_eq(ptr %t0p, ptr @s_element)
  %b_el = icmp ne i32 %is_el, 0
  br i1 %b_el, label %do_el, label %chk_prop
do_el:
  %le1 = call i32 @ply_next_tok(ptr %buf, i64 %len, ptr %pos, ptr %t1p)
  %le2 = call i32 @ply_next_tok(ptr %buf, i64 %len, ptr %pos, ptr %t2p)
  %ok_et0 = icmp sgt i32 %le1, 0
  %ok_et1 = icmp sgt i32 %le2, 0
  %formatted = icmp sge i32 %fmt, 0
  %et_tokens = and i1 %ok_et0, %ok_et1
  %ok_et = and i1 %formatted, %et_tokens
  br i1 %ok_et, label %do_el_cap, label %fail_all
do_el_cap:
  %ecap = load i32, ptr %elems_cap, align 4
  %need_ge = icmp sge i32 %nelems, %ecap
  br i1 %need_ge, label %grow_elems, label %do_el_parse
grow_elems:
  %ec_ov = icmp sge i32 %ecap, 1073741824
  br i1 %ec_ov, label %fail_all, label %grow_elems_go
grow_elems_go:
  %necap = shl i32 %ecap, 1
  %necap64 = sext i32 %necap to i64
  %esz_gep = getelementptr %struct.PlyElem, ptr null, i64 %necap64
  %esz_b = ptrtoint ptr %esz_gep to i64
  %old_ep = load ptr, ptr %elems_ptr, align 8
  %new_ep = call ptr @lml_realloc(ptr %old_ep, i64 %esz_b)
  %nep_null = icmp eq ptr %new_ep, null
  br i1 %nep_null, label %fail_all, label %st_new_ep
st_new_ep:
  store ptr %new_ep, ptr %elems_ptr, align 8
  store i32 %necap, ptr %elems_cap, align 4
  br label %do_el_parse
do_el_parse:
  %le2_64 = sext i32 %le2 to i64
  %ok_cnt = call i32 @lml_parse_i64_slice(ptr %t2p, i64 %le2_64, ptr %end_p, ptr %tmp_i64)
  %ok_c_b = icmp ne i32 %ok_cnt, 0
  br i1 %ok_c_b, label %do_el_chk, label %fail_all
do_el_chk:
  %ep_c = load ptr, ptr %end_p, align 8
  %ep_ci = ptrtoaddr ptr %ep_c to i64
  %t2_i = ptrtoaddr ptr %t2p to i64
  %cons = sub i64 %ep_ci, %t2_i
  %full_c = icmp eq i64 %cons, %le2_64
  %cnt64 = load i64, ptr %tmp_i64, align 8
  %ge0 = icmp sge i64 %cnt64, 0
  %le_max = icmp sle i64 %cnt64, 2147483647
  %ok_r0 = and i1 %full_c, %ge0
  %ok_r = and i1 %ok_r0, %le_max
  br i1 %ok_r, label %do_el_reg, label %fail_all
do_el_reg:
  %is_v = call i32 @lml_str_eq(ptr %t1p, ptr @s_vertex)
  %is_f = call i32 @lml_str_eq(ptr %t1p, ptr @s_face)
  %bv = icmp ne i32 %is_v, 0
  %bf = icmp ne i32 %is_f, 0
  %has_vel = icmp sge i32 %v_el, 0
  %has_fel = icmp sge i32 %f_el, 0
  %dup_v = and i1 %bv, %has_vel
  %dup_f = and i1 %bf, %has_fel
  %dup = or i1 %dup_v, %dup_f
  br i1 %dup, label %fail_all, label %do_el_store
do_el_store:
  %el0 = select i1 %bf, i32 2, i32 0
  %el_k = select i1 %bv, i32 1, i32 %el0
  %ei64 = sext i32 %nelems to i64
  %elems_cur = load ptr, ptr %elems_ptr, align 8
  %ep_e = getelementptr %struct.PlyElem, ptr %elems_cur, i64 %ei64
  %ef0 = getelementptr %struct.PlyElem, ptr %ep_e, i64 0, i32 0
  %ef1 = getelementptr %struct.PlyElem, ptr %ep_e, i64 0, i32 1
  %ef2 = getelementptr %struct.PlyElem, ptr %ep_e, i64 0, i32 2
  %ef3 = getelementptr %struct.PlyElem, ptr %ep_e, i64 0, i32 3
  store i32 %el_k, ptr %ef0, align 4
  store i64 %cnt64, ptr %ef1, align 8
  store i32 0, ptr %ef2, align 4
  store i32 %nprops, ptr %ef3, align 4
  %v_el_e = select i1 %bv, i32 %nelems, i32 %v_el
  %f_el_e = select i1 %bf, i32 %nelems, i32 %f_el
  %v_cnt_e = select i1 %bv, i64 %cnt64, i64 %v_cnt
  %f_cnt_e = select i1 %bf, i64 %cnt64, i64 %f_cnt
  %nelems_e = add i32 %nelems, 1
  %element_end = call i1 @ply_end_line(ptr %buf, i64 %len, ptr %pos, i1 false)
  br i1 %element_end, label %hdr_next, label %fail_all

chk_prop:
  %is_pr = call i32 @lml_str_eq(ptr %t0p, ptr @s_property)
  %b_pr = icmp ne i32 %is_pr, 0
  br i1 %b_pr, label %do_prop, label %chk_cmt

chk_cmt:
  %is_cm = call i32 @lml_str_eq(ptr %t0p, ptr @s_comment)
  %is_oi = call i32 @lml_str_eq(ptr %t0p, ptr @s_obj_info)
  %cm_or = or i32 %is_cm, %is_oi
  %ok_cm = icmp ne i32 %cm_or, 0
  br i1 %ok_cm, label %skip_hdr_line, label %fail_all

do_prop:
  %has_el = icmp sgt i32 %nelems, 0
  br i1 %has_el, label %chk_pr_cap, label %fail_all
chk_pr_cap:
  %pcap = load i32, ptr %props_cap, align 4
  %pr_grow = icmp sge i32 %nprops, %pcap
  br i1 %pr_grow, label %grow_props, label %parse_prop
grow_props:
  %pc_ov = icmp sge i32 %pcap, 1073741824
  br i1 %pc_ov, label %fail_all, label %grow_props_go
grow_props_go:
  %npcap = shl i32 %pcap, 1
  %npcap64 = sext i32 %npcap to i64
  %psz_gep = getelementptr %struct.PlyProp, ptr null, i64 %npcap64
  %psz_b = ptrtoint ptr %psz_gep to i64
  %old_pp = load ptr, ptr %props_ptr, align 8
  %new_pp = call ptr @lml_realloc(ptr %old_pp, i64 %psz_b)
  %npp_null = icmp eq ptr %new_pp, null
  br i1 %npp_null, label %fail_all, label %st_new_pp
st_new_pp:
  store ptr %new_pp, ptr %props_ptr, align 8
  store i32 %npcap, ptr %props_cap, align 4
  br label %parse_prop
parse_prop:
  %lp1 = call i32 @ply_next_tok(ptr %buf, i64 %len, ptr %pos, ptr %t1p)
  %ok_p1 = icmp sgt i32 %lp1, 0
  br i1 %ok_p1, label %parse_prop2, label %fail_all
parse_prop2:
  %is_lst_i = call i32 @lml_str_eq(ptr %t1p, ptr @s_list)
  %is_lst = icmp ne i32 %is_lst_i, 0
  %cur_ei = sub i32 %nelems, 1
  %cur_ei64 = sext i32 %cur_ei to i64
  %elems_p_cur = load ptr, ptr %elems_ptr, align 8
  %cur_ep = getelementptr %struct.PlyElem, ptr %elems_p_cur, i64 %cur_ei64
  %cur_ek = load i32, ptr %cur_ep, align 4
  br i1 %is_lst, label %prop_list, label %prop_scalar

prop_list:
  %ll1 = call i32 @ply_next_tok(ptr %buf, i64 %len, ptr %pos, ptr %t1p) ; cnt_type
  %ll2 = call i32 @ply_next_tok(ptr %buf, i64 %len, ptr %pos, ptr %t2p) ; val_type
  %ll3 = call i32 @ply_next_tok(ptr %buf, i64 %len, ptr %pos, ptr %t3p) ; name
  %gl1 = icmp sgt i32 %ll1, 0
  %gl2 = icmp sgt i32 %ll2, 0
  %gl3 = icmp sgt i32 %ll3, 0
  %gl12 = and i1 %gl1, %gl2
  %gl_ok = and i1 %gl12, %gl3
  br i1 %gl_ok, label %prop_list_t, label %fail_all
prop_list_t:
  %ct = call i32 @ply_type_id(ptr %t1p)
  %vt_l = call i32 @ply_type_id(ptr %t2p)
  %bad_ct = icmp uge i32 %ct, 6
  %bad_vt = icmp slt i32 %vt_l, 0
  %bad_l = or i1 %bad_ct, %bad_vt
  br i1 %bad_l, label %fail_all, label %chk_frole
chk_frole:
  %is_face_el = icmp eq i32 %cur_ek, 2
  %vi1 = call i32 @lml_str_eq(ptr %t3p, ptr @s_vindices)
  %vi2 = call i32 @lml_str_eq(ptr %t3p, ptr @s_vindex)
  %vio = or i32 %vi1, %vi2
  %is_vi = icmp ne i32 %vio, 0
  %use_vi = and i1 %is_face_el, %is_vi
  %lrole = select i1 %use_vi, i32 20, i32 0
  %fp_vi = icmp uge i32 %vt_l, 6
  %bad_vi = and i1 %use_vi, %fp_vi
  br i1 %bad_vi, label %fail_all, label %store_prop

prop_scalar:
  %ls2 = call i32 @ply_next_tok(ptr %buf, i64 %len, ptr %pos, ptr %t2p) ; name
  %gs2 = icmp sgt i32 %ls2, 0
  br i1 %gs2, label %prop_scalar_t, label %fail_all
prop_scalar_t:
  %vt_s = call i32 @ply_type_id(ptr %t1p)
  %bad_st = icmp slt i32 %vt_s, 0
  br i1 %bad_st, label %fail_all, label %chk_srole
chk_srole:
  %is_v_el = icmp eq i32 %cur_ek, 1
  br i1 %is_v_el, label %v_role, label %f_srole
v_role:
  %vr = call i32 @ply_vert_role(ptr %t2p)
  br label %store_prop
f_srole:
  %is_f_el2 = icmp eq i32 %cur_ek, 2
  %eq_fi = call i32 @lml_str_eq(ptr %t2p, ptr @s_findices)
  %is_fi = icmp ne i32 %eq_fi, 0
  %use_fi = and i1 %is_f_el2, %is_fi
  %fr = select i1 %use_fi, i32 21, i32 0
  %fp_fi = icmp uge i32 %vt_s, 6
  %bad_fi = and i1 %use_fi, %fp_fi
  br i1 %bad_fi, label %fail_all, label %store_prop

store_prop:
  %p_isl = phi i32 [ 1, %chk_frole ], [ 0, %v_role ], [ 0, %f_srole ]
  %p_ct = phi i32 [ %ct, %chk_frole ], [ -1, %v_role ], [ -1, %f_srole ]
  %p_vt = phi i32 [ %vt_l, %chk_frole ], [ %vt_s, %v_role ], [ %vt_s, %f_srole ]
  %p_rl = phi i32 [ %lrole, %chk_frole ], [ %vr, %v_role ], [ %fr, %f_srole ]
  %pi64 = sext i32 %nprops to i64
  %props_cur = load ptr, ptr %props_ptr, align 8
  %pr_p = getelementptr %struct.PlyProp, ptr %props_cur, i64 %pi64
  %pf0 = getelementptr %struct.PlyProp, ptr %pr_p, i64 0, i32 0
  %pf1 = getelementptr %struct.PlyProp, ptr %pr_p, i64 0, i32 1
  %pf2 = getelementptr %struct.PlyProp, ptr %pr_p, i64 0, i32 2
  %pf3 = getelementptr %struct.PlyProp, ptr %pr_p, i64 0, i32 3
  store i32 %p_isl, ptr %pf0, align 4
  store i32 %p_ct, ptr %pf1, align 4
  store i32 %p_vt, ptr %pf2, align 4
  store i32 %p_rl, ptr %pf3, align 4
  %cnp_p = getelementptr %struct.PlyElem, ptr %cur_ep, i64 0, i32 2
  %cnp = load i32, ptr %cnp_p, align 4
  %cnp1 = add i32 %cnp, 1
  store i32 %cnp1, ptr %cnp_p, align 4
  %nprops_inc = add i32 %nprops, 1
  %property_end = call i1 @ply_end_line(ptr %buf, i64 %len, ptr %pos, i1 false)
  br i1 %property_end, label %hdr_next, label %fail_all

skip_hdr_line:
  %comment_end = call i1 @ply_end_line(ptr %buf, i64 %len, ptr %pos, i1 true)
  br i1 %comment_end, label %hdr_next, label %fail_all

hdr_next:
  %fmt_n = phi i32 [ %fv, %set_fmt ], [ %fmt, %do_el_store ], [ %fmt, %store_prop ], [ %fmt, %skip_hdr_line ]
  %nelems_n = phi i32 [ %nelems, %set_fmt ], [ %nelems_e, %do_el_store ], [ %nelems, %store_prop ], [ %nelems, %skip_hdr_line ]
  %nprops_n = phi i32 [ %nprops, %set_fmt ], [ %nprops, %do_el_store ], [ %nprops_inc, %store_prop ], [ %nprops, %skip_hdr_line ]
  %v_el_n = phi i32 [ %v_el, %set_fmt ], [ %v_el_e, %do_el_store ], [ %v_el, %store_prop ], [ %v_el, %skip_hdr_line ]
  %f_el_n = phi i32 [ %f_el, %set_fmt ], [ %f_el_e, %do_el_store ], [ %f_el, %store_prop ], [ %f_el, %skip_hdr_line ]
  %v_cnt_n = phi i64 [ %v_cnt, %set_fmt ], [ %v_cnt_e, %do_el_store ], [ %v_cnt, %store_prop ], [ %v_cnt, %skip_hdr_line ]
  %f_cnt_n = phi i64 [ %f_cnt, %set_fmt ], [ %f_cnt_e, %do_el_store ], [ %f_cnt, %store_prop ], [ %f_cnt, %skip_hdr_line ]
  br label %hdr_loop

; ---------------- Header Validation & Role Resolution ----------------
validate_hdr:
  %elems_arr = load ptr, ptr %elems_ptr, align 8
  %props_arr = load ptr, ptr %props_ptr, align 8
  %fmt_ok = icmp sge i32 %fmt, 0
  %has_v = icmp sge i32 %v_el, 0
  %nv_pos = icmp sgt i64 %v_cnt, 0
  %nv_cap = icmp ule i64 %v_cnt, 178956970
  %body_pos = load i64, ptr %pos, align 8
  %rem_body = sub i64 %len, %body_pos
  %nv_fits = icmp sle i64 %v_cnt, %rem_body
  %nf_fits = icmp sle i64 %f_cnt, %rem_body
  %vh0 = and i1 %fmt_ok, %has_v
  %vh1 = and i1 %vh0, %nv_pos
  %vh2 = and i1 %vh1, %nv_cap
  %vh3 = and i1 %vh2, %nv_fits
  %vh4 = and i1 %vh3, %nf_fits
  br i1 %vh4, label %chk_face_req, label %fail_all

chk_face_req:
  %has_fcnt = icmp sgt i64 %f_cnt, 0
  %has_fel_v = icmp sge i32 %f_el, 0
  %tq_need_f = and i1 %is_tq, %has_fcnt
  %tq_ok_f0 = and i1 %tq_need_f, %has_fel_v
  %mode_f_ok = select i1 %is_tq, i1 %tq_ok_f0, i1 true
  br i1 %mode_f_ok, label %chk_fprops_needed, label %fail_all

chk_fprops_needed:
  br i1 %has_fel_v, label %scan_fprops, label %scan_vprops

scan_fprops:
  %fei64 = sext i32 %f_el to i64
  %fep = getelementptr %struct.PlyElem, ptr %elems_arr, i64 %fei64
  %f_np_p = getelementptr %struct.PlyElem, ptr %fep, i64 0, i32 2
  %f_ps_p = getelementptr %struct.PlyElem, ptr %fep, i64 0, i32 3
  %f_np = load i32, ptr %f_np_p, align 4
  %f_ps = load i32, ptr %f_ps_p, align 4
  br label %fp_loop
fp_loop:
  %fpi = phi i32 [ 0, %scan_fprops ], [ %fpi1, %fp_step ]
  %has_id = phi i1 [ false, %scan_fprops ], [ %has_id1, %fp_step ]
  %has_vi = phi i1 [ false, %scan_fprops ], [ %has_vi1, %fp_step ]
  %fpm = icmp slt i32 %fpi, %f_np
  br i1 %fpm, label %fp_step, label %fp_done
fp_step:
  %pi_f = add i32 %f_ps, %fpi
  %pi_f64 = sext i32 %pi_f to i64
  %fpr_p = getelementptr %struct.PlyProp, ptr %props_arr, i64 %pi_f64, i32 3
  %frl = load i32, ptr %fpr_p, align 4
  %is_vi_r = icmp eq i32 %frl, 20
  %has_vi1 = or i1 %has_vi, %is_vi_r
  %fpi1 = add i32 %fpi, 1
  %is_id = icmp eq i32 %frl, 21
  %has_id1 = or i1 %has_id, %is_id
  %dup_list = and i1 %has_vi, %is_vi_r
  %dup_id = and i1 %has_id, %is_id
  %duplicate = or i1 %dup_list, %dup_id
  br i1 %duplicate, label %fail_all, label %fp_loop
fp_done:
  %complete = select i1 %has_fcnt, i1 %has_vi, i1 true
  br i1 %complete, label %scan_vprops, label %fail_all

scan_vprops:
  %ids = phi i1 [ false, %chk_fprops_needed ], [ %has_id, %fp_done ]
  %keep_ids = and i1 %is_tq, %ids
  %vei64 = sext i32 %v_el to i64
  %vep = getelementptr %struct.PlyElem, ptr %elems_arr, i64 %vei64
  %v_np_p = getelementptr %struct.PlyElem, ptr %vep, i64 0, i32 2
  %v_ps_p = getelementptr %struct.PlyElem, ptr %vep, i64 0, i32 3
  %v_np = load i32, ptr %v_np_p, align 4
  %v_ps = load i32, ptr %v_ps_p, align 4
  br label %vp_loop
vp_loop:
  %vpi = phi i32 [ 0, %scan_vprops ], [ %vpi1, %vp_step ]
  %rmask = phi i32 [ 0, %scan_vprops ], [ %rmask1, %vp_step ]
  %vpm = icmp slt i32 %vpi, %v_np
  br i1 %vpm, label %vp_step, label %vp_resolve
vp_step:
  %pi_v = add i32 %v_ps, %vpi
  %pi_v64 = sext i32 %pi_v to i64
  %pr_rl_p = getelementptr %struct.PlyProp, ptr %props_arr, i64 %pi_v64, i32 3
  %rl = load i32, ptr %pr_rl_p, align 4
  %bit = shl i32 1, %rl
  %rmask1 = or i32 %rmask, %bit
  %vpi1 = add i32 %vpi, 1
  %already = and i32 %rmask, %bit
  %dup_role = icmp ugt i32 %already, 1
  br i1 %dup_role, label %fail_all, label %vp_loop

vp_resolve:
  ; Require x(1), y(2), z(3) -> bits 2|4|8 = 14
  %xyz_bits = and i32 %rmask, 14
  %has_xyz = icmp eq i32 %xyz_bits, 14
  br i1 %has_xyz, label %chk_nrm_uv, label %fail_all
chk_nrm_uv:
  ; Normals: nx(4), ny(5), nz(6) -> bits 16|32|64 = 112
  %nrm_bits = and i32 %rmask, 112
  %has_nrm = icmp eq i32 %nrm_bits, 112
  ; UV pair priority: (u,v)=384, (s,t)=1536, (texture_u,texture_v)=6144, (texture_s,texture_t)=24576
  %uv0 = and i32 %rmask, 384
  %huv0 = icmp eq i32 %uv0, 384
  %uv1 = and i32 %rmask, 1536
  %huv1 = icmp eq i32 %uv1, 1536
  %uv2 = and i32 %rmask, 6144
  %huv2 = icmp eq i32 %uv2, 6144
  %uv3 = and i32 %rmask, 24576
  %huv3 = icmp eq i32 %uv3, 24576
  %u_sel3 = select i1 %huv3, i32 13, i32 0
  %u_sel2 = select i1 %huv2, i32 11, i32 %u_sel3
  %u_sel1 = select i1 %huv1, i32 9, i32 %u_sel2
  %u_role = select i1 %huv0, i32 7, i32 %u_sel1
  %uv_v_role = add i32 %u_role, 1
  %has_uv = icmp ne i32 %u_role, 0

  ; Normalize vertex scalar prop roles to: 1..3=xyz, 4..6=n (if has_nrm), 7..8=uv (if has_uv), else 0
  br label %norm_loop
norm_loop:
  %npi = phi i32 [ 0, %chk_nrm_uv ], [ %npi1, %norm_step ]
  %npm = icmp slt i32 %npi, %v_np
  br i1 %npm, label %norm_step, label %alloc_mesh
norm_step:
  %npi_v = add i32 %v_ps, %npi
  %npi_v64 = sext i32 %npi_v to i64
  %npr_p = getelementptr %struct.PlyProp, ptr %props_arr, i64 %npi_v64, i32 3
  %orl = load i32, ptr %npr_p, align 4
  %is_xyz = icmp ule i32 %orl, 3
  %is_n0 = icmp sge i32 %orl, 4
  %is_n1 = icmp sle i32 %orl, 6
  %is_n = and i1 %is_n0, %is_n1
  %keep_n = and i1 %is_n, %has_nrm
  %is_ur = icmp eq i32 %orl, %u_role
  %is_vr = icmp eq i32 %orl, %uv_v_role
  %keep_u = and i1 %is_ur, %has_uv
  %keep_v = and i1 %is_vr, %has_uv
  %nr0 = select i1 %keep_v, i32 8, i32 0
  %nr1 = select i1 %keep_u, i32 7, i32 %nr0
  %nr2 = select i1 %keep_n, i32 %orl, i32 %nr1
  %nr = select i1 %is_xyz, i32 %orl, i32 %nr2
  store i32 %nr, ptr %npr_p, align 4
  %npi1 = add i32 %npi, 1
  br label %norm_loop

; ---------------- Allocate Vertex Arrays into tmp_mesh ----------------
alloc_mesh:
  %m_pb = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %v_cnt, i64 12)
  %p_bytes = extractvalue { i64, i1 } %m_pb, 0
  %ov_pb = extractvalue { i64, i1 } %m_pb, 1
  br i1 %ov_pb, label %fail_all, label %alloc_p_go
alloc_p_go:
  %vc32 = trunc i64 %v_cnt to i32
  %p_arr = call ptr @lml_alloc_zero(i64 %p_bytes)
  %p_null = icmp eq ptr %p_arr, null
  br i1 %p_null, label %fail_all, label %st_p_arr
st_p_arr:
  %tm0 = getelementptr %struct.LmlPlyTriQuadMesh, ptr %tmp_mesh, i64 0, i32 0
  %tm1 = getelementptr %struct.LmlPlyTriQuadMesh, ptr %tmp_mesh, i64 0, i32 1
  %tm2 = getelementptr %struct.LmlPlyTriQuadMesh, ptr %tmp_mesh, i64 0, i32 2
  %tm3 = getelementptr %struct.LmlPlyTriQuadMesh, ptr %tmp_mesh, i64 0, i32 3
  %tm4 = getelementptr %struct.LmlPlyTriQuadMesh, ptr %tmp_mesh, i64 0, i32 4
  store i32 %vc32, ptr %tm0, align 4
  store i32 %vc32, ptr %tm1, align 4
  store ptr %p_arr, ptr %tm2, align 8
  br i1 %has_nrm, label %alloc_n, label %chk_alloc_uv
alloc_n:
  %na_ptr = call ptr @lml_alloc_zero(i64 %p_bytes)
  %na_null = icmp eq ptr %na_ptr, null
  br i1 %na_null, label %fail_all, label %st_n_arr
st_n_arr:
  store ptr %na_ptr, ptr %tm3, align 8
  br label %chk_alloc_uv
chk_alloc_uv:
  %n_fin = phi ptr [ null, %st_p_arr ], [ %na_ptr, %st_n_arr ]
  br i1 %has_uv, label %alloc_uv, label %start_elems
alloc_uv:
  %uv_bytes = shl i64 %v_cnt, 3
  %uva_ptr = call ptr @lml_alloc_zero(i64 %uv_bytes)
  %uv_null = icmp eq ptr %uva_ptr, null
  br i1 %uv_null, label %fail_all, label %st_uv_arr
st_uv_arr:
  store ptr %uva_ptr, ptr %tm4, align 8
  br label %start_elems

; ---------------- Unified Element Data Reader (Exact Header Order) ----------------
start_elems:
  %uv_fin = phi ptr [ null, %chk_alloc_uv ], [ %uva_ptr, %st_uv_arr ]
  br label %el_loop

el_loop:
  %ei = phi i32 [ 0, %start_elems ], [ %ei1, %el_next ]
  %emore = icmp slt i32 %ei, %nelems
  br i1 %emore, label %el_body, label %finish

el_body:
  %ei64_d = sext i32 %ei to i64
  %ep_d = getelementptr %struct.PlyElem, ptr %elems_arr, i64 %ei64_d
  %ec_p = getelementptr %struct.PlyElem, ptr %ep_d, i64 0, i32 1
  %enp_p = getelementptr %struct.PlyElem, ptr %ep_d, i64 0, i32 2
  %eps_p = getelementptr %struct.PlyElem, ptr %ep_d, i64 0, i32 3
  %ec_d = load i64, ptr %ec_p, align 8
  %enp_d = load i32, ptr %enp_p, align 4
  %eps_d = load i32, ptr %eps_p, align 4
  %no_props = icmp eq i32 %enp_d, 0
  %face_element = icmp eq i32 %ei, %f_el
  br i1 %no_props, label %el_next, label %inst_loop

inst_loop:
  %ii = phi i64 [ 0, %el_body ], [ %ii1, %inst_next ]
  %imore = icmp slt i64 %ii, %ec_d
  br i1 %imore, label %prop_loop, label %el_next

prop_loop:
  %pi = phi i32 [ 0, %inst_loop ], [ %pi1, %prop_next ]
  %pmore = icmp slt i32 %pi, %enp_d
  br i1 %pmore, label %prop_body, label %record_end

prop_body:
  %gpi = add i32 %eps_d, %pi
  %gpi64 = sext i32 %gpi to i64
  %pr = getelementptr %struct.PlyProp, ptr %props_arr, i64 %gpi64
  %pr_l = load i32, ptr %pr, align 4
  %pr_ct_p = getelementptr %struct.PlyProp, ptr %pr, i64 0, i32 1
  %pr_vt_p = getelementptr %struct.PlyProp, ptr %pr, i64 0, i32 2
  %pr_rl_p2 = getelementptr %struct.PlyProp, ptr %pr, i64 0, i32 3
  %pr_ct = load i32, ptr %pr_ct_p, align 4
  %pr_vt = load i32, ptr %pr_vt_p, align 4
  %pr_rl = load i32, ptr %pr_rl_p2, align 4
  %is_l = icmp ne i32 %pr_l, 0
  br i1 %is_l, label %rd_list, label %rd_scalar

; ---- List Property (vertex_indices or unknown list skip) ----
rd_list:
  %ok_lc = call i32 @ply_read_scalar_i64(ptr %buf, i64 %len, ptr %pos, i32 %fmt, i32 %pr_ct, ptr %tmp_i64)
  %lc_good = icmp ne i32 %ok_lc, 0
  br i1 %lc_good, label %rd_list_chk, label %fail_all
rd_list_chk:
  %lc64 = load i64, ptr %tmp_i64, align 8
  %lc_ge0 = icmp sge i64 %lc64, 0
  %lc_le = icmp sle i64 %lc64, 2147483647
  %lc_ok = and i1 %lc_ge0, %lc_le
  br i1 %lc_ok, label %rd_list_disp, label %fail_all
rd_list_disp:
  %is_f_el_l = icmp eq i32 %ei, %f_el
  %want_vi0 = icmp eq i32 %pr_rl, 20
  %want_vi = and i1 %want_vi0, %is_f_el_l
  br i1 %want_vi, label %face_list_mode, label %skip_list_loop

face_list_mode:
  ; Unsigned subtraction also excludes lists shorter than three.
  %arity_offset = sub i64 %lc64, 3
  %other_arity = icmp ugt i64 %arity_offset, 1
  %skip_face = and i1 %skip_other_faces, %other_arity
  br i1 %skip_face, label %discard_face, label %stage_face

discard_face:
  ; Clear the staged record so an ID on either side of this list cannot
  ; overwrite the previous face. Unused indices need no vertex lookup.
  store ptr null, ptr %record, align 8
  br label %skip_list_loop

stage_face:
  ; Stage complete rings in PLY order. Vertices may follow faces.
  %enough = icmp uge i64 %lc64, 3
  %cursor = load i64, ptr %pos, align 8
  %remaining = sub i64 %len, %cursor
  %possible = icmp ule i64 %lc64, %remaining
  %arity_ok = and i1 %enough, %possible
  br i1 %arity_ok, label %new_face, label %fail_all
new_face:
  %rec = call ptr @ply_add_face(ptr %faces, i64 %lc64, i1 %is_tq)
  %oom = icmp eq ptr %rec, null
  br i1 %oom, label %fail_all, label %read_ring
read_ring:
  store ptr %rec, ptr %record, align 8
  %ring = getelementptr i32, ptr %rec, i64 2
  br label %read_index
read_index:
  %k = phi i64 [ 0, %read_ring ], [ %k1, %save_index ]
  %read_ok = call i32 @ply_read_scalar_i64(ptr %buf, i64 %len, ptr %pos, i32 %fmt, i32 %pr_vt, ptr %tmp_i64)
  %got = icmp ne i32 %read_ok, 0
  br i1 %got, label %check_index, label %fail_all
check_index:
  %idx = load i64, ptr %tmp_i64, align 8
  %valid_idx = icmp ult i64 %idx, %v_cnt
  br i1 %valid_idx, label %save_index, label %fail_all
save_index:
  %vid = trunc i64 %idx to i32
  %slot = getelementptr i32, ptr %ring, i64 %k
  store i32 %vid, ptr %slot, align 4
  %k1 = add i64 %k, 1
  %more = icmp ult i64 %k1, %lc64
  br i1 %more, label %read_index, label %prop_next

; Skip ignored lists while validating every scalar against its PLY type.
skip_list_loop:
  %sk = phi i64 [ 0, %rd_list_disp ], [ 0, %discard_face ], [ %sk1, %skip_list_next ]
  %sk_done = icmp sge i64 %sk, %lc64
  br i1 %sk_done, label %prop_next, label %skip_list_rd
skip_list_rd:
  %sok = call i32 @ply_read_scalar_f64(ptr %buf, i64 %len, ptr %pos, i32 %fmt, i32 %pr_vt, ptr %tmp_f64)
  %sok_b = icmp ne i32 %sok, 0
  br i1 %sok_b, label %skip_list_next, label %fail_all
skip_list_next:
  %sk1 = add i64 %sk, 1
  br label %skip_list_loop

; ---- Scalar Property (vertex x/y/z/nx/ny/nz/u/v, face face_indices, or unknown skip) ----
rd_scalar:
  %is_fi_r = icmp eq i32 %pr_rl, 21
  %want_fi0 = and i1 %is_fi_r, %is_tq
  %is_f_el_s = icmp eq i32 %ei, %f_el
  %want_fi = and i1 %want_fi0, %is_f_el_s
  br i1 %want_fi, label %rd_face_idx, label %rd_scalar_f64

rd_face_idx:
  %ok_fi = call i32 @ply_read_scalar_i64(ptr %buf, i64 %len, ptr %pos, i32 %fmt, i32 %pr_vt, ptr %tmp_i64)
  %fi_good = icmp ne i32 %ok_fi, 0
  br i1 %fi_good, label %chk_fi_rng, label %fail_all
chk_fi_rng:
  %fi64 = load i64, ptr %tmp_i64, align 8
  %fi_ge = icmp sge i64 %fi64, -2147483648
  %fi_le = icmp sle i64 %fi64, 2147483647
  %fi_ok = and i1 %fi_ge, %fi_le
  br i1 %fi_ok, label %push_fi, label %fail_all
push_fi:
  %fi32 = trunc i64 %fi64 to i32
  store i32 %fi32, ptr %face_id, align 4
  br label %prop_next

rd_scalar_f64:
  %ok_sv = call i32 @ply_read_scalar_f64(ptr %buf, i64 %len, ptr %pos, i32 %fmt, i32 %pr_vt, ptr %tmp_f64)
  %sv_good = icmp ne i32 %ok_sv, 0
  br i1 %sv_good, label %use_scalar, label %fail_all
use_scalar:
  %is_v_el_s = icmp eq i32 %ei, %v_el
  %has_vrole = icmp sgt i32 %pr_rl, 0
  %is_vr_lim = icmp sle i32 %pr_rl, 8
  %v_st0 = and i1 %is_v_el_s, %has_vrole
  %v_st = and i1 %v_st0, %is_vr_lim
  br i1 %v_st, label %st_vattr, label %prop_next
st_vattr:
  %svd = load double, ptr %tmp_f64, align 8
  %svf = fptrunc double %svd to float
  %is_pos = icmp sle i32 %pr_rl, 3
  br i1 %is_pos, label %st_p, label %chk_n_st
st_p:
  %pc = sub i32 %pr_rl, 1
  %pc64 = zext i32 %pc to i64
  %pb = mul i64 %ii, 3
  %pi_o = add i64 %pb, %pc64
  %pp_e = getelementptr float, ptr %p_arr, i64 %pi_o
  store float %svf, ptr %pp_e, align 4
  br label %prop_next
chk_n_st:
  %is_nrm = icmp sle i32 %pr_rl, 6
  br i1 %is_nrm, label %st_n_r, label %st_uv_r
st_n_r:
  %nc = sub i32 %pr_rl, 4
  %nc64 = zext i32 %nc to i64
  %nb = mul i64 %ii, 3
  %ni_o = add i64 %nb, %nc64
  %np_e = getelementptr float, ptr %n_fin, i64 %ni_o
  store float %svf, ptr %np_e, align 4
  br label %prop_next
st_uv_r:
  %uc = sub i32 %pr_rl, 7
  %uc64 = zext i32 %uc to i64
  %ub = shl i64 %ii, 1
  %ui_o = add i64 %ub, %uc64
  %up_e = getelementptr float, ptr %uv_fin, i64 %ui_o
  store float %svf, ptr %up_e, align 4
  br label %prop_next

prop_next:
  %pi1 = add i32 %pi, 1
  br label %prop_loop

record_end:
  br i1 %face_element, label %check_record, label %inst_next
check_record:
  %face = load ptr, ptr %record, align 8
  %retained = icmp ne ptr %face, null
  br i1 %retained, label %save_id, label %inst_next
save_id:
  %idp = getelementptr i32, ptr %face, i64 1
  %id = load i32, ptr %face_id, align 4
  store i32 %id, ptr %idp, align 4
  br label %inst_next
inst_next:
  %ii1 = add i64 %ii, 1
  br label %inst_loop

el_next:
  %ei1 = add i32 %ei, 1
  br label %el_loop

; ---------------- Finalize Output Struct ----------------
finish:
  ; The triangle reader normally accepts a point cloud. Filtering
  ; explicitly requires at least one retained face in either layout.
  %first_record = load ptr, ptr %faces, align 8
  %empty_faces = icmp eq ptr %first_record, null
  %filtered_empty = and i1 %skip_other_faces, %empty_faces
  br i1 %filtered_empty, label %fail_all, label %build
build:
  %built = call i1 @ply_build_faces(ptr %faces, ptr %tmp_mesh, i1 %is_tq, i1 %keep_ids)
  br i1 %built, label %release, label %fail_all
release:
  %records = load ptr, ptr %faces, align 8
  call void @lml_free(ptr %records)
  %ep_f0 = load ptr, ptr %elems_ptr, align 8
  %pp_f0 = load ptr, ptr %props_ptr, align 8
  call void @lml_free(ptr %ep_f0)
  call void @lml_free(ptr %pp_f0)
  br i1 %own_buf, label %free_gz_ok, label %commit_out
free_gz_ok:
  call void @lml_free(ptr %buf)
  br label %commit_out
commit_out:
  br i1 %is_tq, label %out_tq, label %out_tri

out_tq:
  %tq_val = load %struct.LmlPlyTriQuadMesh, ptr %tmp_mesh, align 8
  store %struct.LmlPlyTriQuadMesh %tq_val, ptr %out_mesh, align 8
  ret i32 1

out_tri:
  %tm_nti_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %tmp_mesh, i64 0, i32 5
  %tm_ti_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %tmp_mesh, i64 0, i32 7
  %nti_fin = load i32, ptr %tm_nti_p, align 4
  %ti_fin = load ptr, ptr %tm_ti_p, align 8
  %ntris_fin = sdiv i32 %nti_fin, 3
  %om0 = getelementptr %struct.LmlPlyMesh, ptr %out_mesh, i64 0, i32 0
  %om1 = getelementptr %struct.LmlPlyMesh, ptr %out_mesh, i64 0, i32 1
  %om2 = getelementptr %struct.LmlPlyMesh, ptr %out_mesh, i64 0, i32 2
  %om3 = getelementptr %struct.LmlPlyMesh, ptr %out_mesh, i64 0, i32 3
  %om4 = getelementptr %struct.LmlPlyMesh, ptr %out_mesh, i64 0, i32 4
  %om5 = getelementptr %struct.LmlPlyMesh, ptr %out_mesh, i64 0, i32 5
  store i32 %vc32, ptr %om0, align 4
  store i32 %ntris_fin, ptr %om1, align 4
  store ptr %p_arr, ptr %om2, align 8
  store ptr %n_fin, ptr %om3, align 8
  store ptr %uv_fin, ptr %om4, align 8
  store ptr %ti_fin, ptr %om5, align 8
  ret i32 1

fail_all:
  %discard = load ptr, ptr %faces, align 8
  call void @lml_free(ptr %discard)
  call void @lml_ply_triquad_free(ptr %tmp_mesh)
  %ep_fa = load ptr, ptr %elems_ptr, align 8
  %pp_fa = load ptr, ptr %props_ptr, align 8
  call void @lml_free(ptr %ep_fa)
  call void @lml_free(ptr %pp_fa)
  br i1 %own_buf, label %free_gz_fail, label %ret0
free_gz_fail:
  call void @lml_free(ptr %buf)
  br label %ret0
ret0:
  ret i32 0
}

; ============================================================================
; Public Reader APIs (Buffer & File, Triangle & TriQuad)
; Pass uninitialized or empty output storage. Failure leaves it untouched.
; To replace a live mesh, read into a separate object, then free the old mesh
; and transfer the new one on success. Readers never free caller-owned data.
; ============================================================================

; API: Parse borrowed PLY bytes into a triangle-only LmlPlyMesh. Check status before use, then release with `lml_ply_free`.
define dso_local i32 @lml_ply_read_buf(ptr %data, i64 %len, ptr captures(address_is_null) %out_mesh) nounwind {
entry:
  %r = call i32 @ply_parse_core(ptr %data, i64 %len, i32 0, i1 false, ptr %out_mesh)
  ret i32 %r
}

define internal i32 @ply_read_file(ptr %path, ptr captures(address_is_null) %out_mesh, i32 %mode, i32 %flags) nounwind {
entry:
  %flen = alloca i64, align 8
  %invalid = icmp ugt i32 %flags, 1
  %null_out = icmp eq ptr %out_mesh, null
  %bad = or i1 %null_out, %invalid
  br i1 %bad, label %ret0, label %check_input
check_input:
  %null_path = icmp eq ptr %path, null
  br i1 %null_path, label %ret0, label %read_f
read_f:
  store i64 0, ptr %flen, align 8
  %raw = call ptr @lml_fs_read_file_alloc(ptr %path, ptr %flen)
  %no_raw = icmp eq ptr %raw, null
  br i1 %no_raw, label %ret0, label %parse_f
parse_f:
  %rlen = load i64, ptr %flen, align 8
  %skip = icmp eq i32 %flags, 1
  %ok = call i32 @ply_parse_core(ptr %raw, i64 %rlen, i32 %mode, i1 %skip, ptr %out_mesh)
  call void @lml_free(ptr %raw)
  ret i32 %ok
ret0:
  ret i32 0
}

; API: Parse a PLY path into a triangle-only LmlPlyMesh. Check status before use, then release with `lml_ply_free`.
define dso_local i32 @lml_ply_read_file(ptr %path, ptr captures(address_is_null) %out_mesh) nounwind {
entry:
  %r = call i32 @lml_ply_read_file_with_flags(ptr %path, ptr %out_mesh, i32 0)
  ret i32 %r
}

; API: Like `lml_ply_read_file` with flags 0. Flag 1 skips all but triangles and quads and requires a retained face. Other flags fail. Release successful output with `lml_ply_free`.
define dso_local i32 @lml_ply_read_file_with_flags(ptr %path, ptr captures(address_is_null) %out_mesh, i32 %flags) nounwind {
entry:
  %r = call i32 @ply_read_file(ptr %path, ptr %out_mesh, i32 0, i32 %flags)
  ret i32 %r
}

; API: Parse borrowed PLY bytes into a mixed LmlPlyTriQuadMesh. Check status before use, then release with `lml_ply_triquad_free`.
define dso_local i32 @lml_ply_triquad_read_buf(ptr %data, i64 %len, ptr captures(address_is_null) %out_mesh) nounwind {
entry:
  %r = call i32 @ply_parse_core(ptr %data, i64 %len, i32 1, i1 false, ptr %out_mesh)
  ret i32 %r
}

; API: Parse a PLY path into a mixed LmlPlyTriQuadMesh. Check status before use, then release with `lml_ply_triquad_free`.
define dso_local i32 @lml_ply_triquad_read_file(ptr %path, ptr captures(address_is_null) %out_mesh) nounwind {
entry:
  %r = call i32 @lml_ply_triquad_read_file_with_flags(ptr %path, ptr %out_mesh, i32 0)
  ret i32 %r
}

; API: Like `lml_ply_triquad_read_file` with flags 0. Flag 1 skips all but triangles and quads and requires a retained face. Other flags fail. Release successful output with `lml_ply_triquad_free`.
define dso_local i32 @lml_ply_triquad_read_file_with_flags(ptr %path, ptr captures(address_is_null) %out_mesh, i32 %flags) nounwind {
entry:
  %r = call i32 @ply_read_file(ptr %path, ptr %out_mesh, i32 1, i32 %flags)
  ret i32 %r
}

; ============================================================================
; Unified Streaming 64 KiB Buffered Binary Little-Endian PLY Writer
; ============================================================================

define internal i32 @ply_stream_flush(ptr captures(none) %st) nounwind {
entry:
  %ep = getelementptr %struct.PlyStream, ptr %st, i64 0, i32 3
  %err = load i32, ptr %ep, align 4
  %has_err = icmp ne i32 %err, 0
  br i1 %has_err, label %ret0, label %chk_pos
chk_pos:
  %pp = getelementptr %struct.PlyStream, ptr %st, i64 0, i32 2
  %pos = load i64, ptr %pp, align 8
  %empty = icmp sle i64 %pos, 0
  br i1 %empty, label %ret1, label %do_wr
do_wr:
  %fdp = getelementptr %struct.PlyStream, ptr %st, i64 0, i32 0
  %bp = getelementptr %struct.PlyStream, ptr %st, i64 0, i32 1
  %fd = load i64, ptr %fdp, align 8
  %buf = load ptr, ptr %bp, align 8
  %ok = call i32 @lml_fs_write_all(i64 %fd, ptr %buf, i64 %pos, ptr null)
  store i64 0, ptr %pp, align 8
  %good = icmp eq i32 %ok, 1
  br i1 %good, label %ret1, label %set_err
set_err:
  store i32 1, ptr %ep, align 4
  br label %ret0
ret1:
  ret i32 1
ret0:
  ret i32 0
}

define internal i32 @ply_stream_write(ptr captures(none) %st, ptr %src, i64 %n) nounwind {
entry:
  %ep = getelementptr %struct.PlyStream, ptr %st, i64 0, i32 3
  %err = load i32, ptr %ep, align 4
  %has_err = icmp ne i32 %err, 0
  br i1 %has_err, label %ret0, label %chk_n
chk_n:
  %le0 = icmp sle i64 %n, 0
  br i1 %le0, label %ret1, label %prep
prep:
  %pp = getelementptr %struct.PlyStream, ptr %st, i64 0, i32 2
  %bp = getelementptr %struct.PlyStream, ptr %st, i64 0, i32 1
  %fdp = getelementptr %struct.PlyStream, ptr %st, i64 0, i32 0
  %pos = load i64, ptr %pp, align 8
  %rem_stage = sub i64 65536, %pos
  %fits = icmp ule i64 %n, %rem_stage
  br i1 %fits, label %copy_stage, label %need_flush
copy_stage:
  %buf = load ptr, ptr %bp, align 8
  %dst = getelementptr i8, ptr %buf, i64 %pos
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 %n, i1 false)
  %pos_n = add i64 %pos, %n
  store i64 %pos_n, ptr %pp, align 8
  ret i32 1
need_flush:
  %fl = call i32 @ply_stream_flush(ptr %st)
  %fl_ok = icmp ne i32 %fl, 0
  br i1 %fl_ok, label %after_flush, label %ret0
after_flush:
  %big = icmp uge i64 %n, 65536
  br i1 %big, label %direct_wr, label %copy_empty
copy_empty:
  %buf2 = load ptr, ptr %bp, align 8
  call void @llvm.memcpy.p0.p0.i64(ptr %buf2, ptr %src, i64 %n, i1 false)
  store i64 %n, ptr %pp, align 8
  ret i32 1
direct_wr:
  %fd = load i64, ptr %fdp, align 8
  %dw = call i32 @lml_fs_write_all(i64 %fd, ptr %src, i64 %n, ptr null)
  %dw_ok = icmp eq i32 %dw, 1
  br i1 %dw_ok, label %ret1, label %dw_err
dw_err:
  store i32 1, ptr %ep, align 4
  br label %ret0
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; Shared structural and index checks precede file creation, allocation and mutation.
define internal i1 @ply_array_ok(i32 %n, i32 %cap, ptr captures(address_is_null) %data) nounwind memory(none) {
entry:
  %positive = icmp sge i32 %n, 0
  %fits = icmp sge i32 %cap, %n
  %empty = icmp eq i32 %cap, 0
  %present = icmp ne ptr %data, null
  %storage = or i1 %empty, %present
  %counts = and i1 %positive, %fits
  %ok = and i1 %counts, %storage
  ret i1 %ok
}

define internal i1 @ply_indices_ok(ptr captures(none) %arr, i32 %n, i32 %nv) nounwind memory(argmem: read) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %check ]
  %end = icmp eq i32 %i, %n
  br i1 %end, label %done, label %check
check:
  %p = getelementptr i32, ptr %arr, i32 %i
  %v = load i32, ptr %p, align 4
  %valid = icmp ult i32 %v, %nv
  %next = add i32 %i, 1
  br i1 %valid, label %loop, label %fail
done:
  ret i1 true
fail:
  ret i1 false
}

define internal i1 @ply_validate(ptr captures(address_is_null) %mesh, i1 %tq) nounwind memory(argmem: read) {
entry:
  %null = icmp eq ptr %mesh, null
  br i1 %null, label %fail, label %kind
kind:
  br i1 %tq, label %mixed, label %simple
simple:
  %m = load %struct.LmlPlyMesh, ptr %mesh, align 8
  %nv0 = extractvalue %struct.LmlPlyMesh %m, 0
  %nt0 = extractvalue %struct.LmlPlyMesh %m, 1
  %p0 = extractvalue %struct.LmlPlyMesh %m, 2
  %a0 = extractvalue %struct.LmlPlyMesh %m, 5
  %fits = icmp ule i32 %nt0, 715827882
  %nt64 = zext i32 %nt0 to i64
  %nti64 = mul i64 %nt64, 3
  %nti0 = trunc i64 %nti64 to i32
  br i1 %fits, label %common, label %fail
mixed:
  %mq = load %struct.LmlPlyTriQuadMesh, ptr %mesh, align 8
  %nv1 = extractvalue %struct.LmlPlyTriQuadMesh %mq, 0
  %vc = extractvalue %struct.LmlPlyTriQuadMesh %mq, 1
  %p1 = extractvalue %struct.LmlPlyTriQuadMesh %mq, 2
  %nti1 = extractvalue %struct.LmlPlyTriQuadMesh %mq, 5
  %tc = extractvalue %struct.LmlPlyTriQuadMesh %mq, 6
  %a1 = extractvalue %struct.LmlPlyTriQuadMesh %mq, 7
  %nqi = extractvalue %struct.LmlPlyTriQuadMesh %mq, 8
  %qc = extractvalue %struct.LmlPlyTriQuadMesh %mq, 9
  %quads = extractvalue %struct.LmlPlyTriQuadMesh %mq, 10
  %nfi = extractvalue %struct.LmlPlyTriQuadMesh %mq, 11
  %fc = extractvalue %struct.LmlPlyTriQuadMesh %mq, 12
  %fi = extractvalue %struct.LmlPlyTriQuadMesh %mq, 13
  %qok = call i1 @ply_array_ok(i32 %nqi, i32 %qc, ptr %quads)
  %fok = call i1 @ply_array_ok(i32 %nfi, i32 %fc, ptr %fi)
  %arrays = and i1 %qok, %fok
  %tr = urem i32 %nti1, 3
  %qr = urem i32 %nqi, 4
  %rem = or i32 %tr, %qr
  %complete = icmp eq i32 %rem, 0
  %nt = udiv i32 %nti1, 3
  %nq = udiv i32 %nqi, 4
  %nf = add i32 %nt, %nq
  %none = icmp eq i32 %nfi, 0
  %all = icmp eq i32 %nfi, %nf
  %ids = or i1 %none, %all
  %shape = and i1 %complete, %ids
  %ok = and i1 %arrays, %shape
  br i1 %ok, label %common, label %fail
common:
  %nv = phi i32 [ %nv0, %simple ], [ %nv1, %mixed ]
  %v_cap = phi i32 [ %nv0, %simple ], [ %vc, %mixed ]
  %p = phi ptr [ %p0, %simple ], [ %p1, %mixed ]
  %nti = phi i32 [ %nti0, %simple ], [ %nti1, %mixed ]
  %t_cap = phi i32 [ %nti0, %simple ], [ %tc, %mixed ]
  %tri = phi ptr [ %a0, %simple ], [ %a1, %mixed ]
  %qi = phi ptr [ null, %simple ], [ %quads, %mixed ]
  %qn = phi i32 [ 0, %simple ], [ %nqi, %mixed ]
  %vok = call i1 @ply_array_ok(i32 %nv, i32 %v_cap, ptr %p)
  %tok = call i1 @ply_array_ok(i32 %nti, i32 %t_cap, ptr %tri)
  %valid = and i1 %vok, %tok
  br i1 %valid, label %check_t, label %fail
check_t:
  %tv = call i1 @ply_indices_ok(ptr %tri, i32 %nti, i32 %nv)
  br i1 %tv, label %check_q, label %fail
check_q:
  %qv = call i1 @ply_indices_ok(ptr %qi, i32 %qn, i32 %nv)
  ret i1 %qv
fail:
  ret i1 false
}

define internal i32 @ply_write_file_core(ptr %path, i32 %nv, ptr %p_arr, ptr %n_arr, ptr %uv_arr, i32 %ntris, ptr %ti_arr, i32 %nquads, ptr %qi_arr, i32 %nfi, ptr %fi_arr) nounwind {
entry:
  %hdr = alloca %struct.LmlByteBuf, align 8
  %st = alloca %struct.PlyStream, align 8
  %tri_rec = alloca [13 x i8], align 1
  %quad_rec = alloca [17 x i8], align 1

  %null_path = icmp eq ptr %path, null
  br i1 %null_path, label %ret0, label %prep

prep:
  %ntris64 = sext i32 %ntris to i64
  %nquads64 = sext i32 %nquads to i64
  %nfaces64 = add i64 %ntris64, %nquads64
  %has_n = icmp ne ptr %n_arr, null
  %has_uv = icmp ne ptr %uv_arr, null
  %has_fi = icmp ne i32 %nfi, 0

  ; Format ASCII header into LmlByteBuf
  call void @lml_buf_init(ptr %hdr)
  %res_ok = call i32 @lml_buf_reserve_additional(ptr %hdr, i32 512)
  %res_b = icmp ne i32 %res_ok, 0
  br i1 %res_b, label %build_hdr, label %fail_hdr

build_hdr:
  %e0 = call i32 @lml_buf_push_cstr(ptr %hdr, ptr @s_w_hdr0)
  %nv64 = sext i32 %nv to i64
  call void @lml_fmt_i64(ptr %hdr, i64 %nv64)
  %e1 = call i32 @lml_buf_push_cstr(ptr %hdr, ptr @s_w_xyz)
  %h0 = and i32 %e0, %e1
  br i1 %has_n, label %hdr_n, label %hdr_uv_chk
hdr_n:
  %en_h = call i32 @lml_buf_push_cstr(ptr %hdr, ptr @s_w_nrm)
  %h1 = and i32 %h0, %en_h
  br label %hdr_uv_chk
hdr_uv_chk:
  %hc1 = phi i32 [ %h0, %build_hdr ], [ %h1, %hdr_n ]
  br i1 %has_uv, label %hdr_uv, label %hdr_face
hdr_uv:
  %eu_h = call i32 @lml_buf_push_cstr(ptr %hdr, ptr @s_w_uv)
  %h2 = and i32 %hc1, %eu_h
  br label %hdr_face
hdr_face:
  %hc2 = phi i32 [ %hc1, %hdr_uv_chk ], [ %h2, %hdr_uv ]
  %ef_h = call i32 @lml_buf_push_cstr(ptr %hdr, ptr @s_w_face)
  call void @lml_fmt_i64(ptr %hdr, i64 %nfaces64)
  %ev_h = call i32 @lml_buf_push_cstr(ptr %hdr, ptr @s_w_vidx)
  %h3a = and i32 %hc2, %ef_h
  %h3 = and i32 %h3a, %ev_h
  br i1 %has_fi, label %hdr_fi, label %hdr_end
hdr_fi:
  %efi_h = call i32 @lml_buf_push_cstr(ptr %hdr, ptr @s_w_fidx)
  %h4 = and i32 %h3, %efi_h
  br label %hdr_end
hdr_end:
  %hc4 = phi i32 [ %h3, %hdr_face ], [ %h4, %hdr_fi ]
  %ee_h = call i32 @lml_buf_push_cstr(ptr %hdr, ptr @s_w_end)
  %hall = and i32 %hc4, %ee_h
  %hdr_ok = icmp ne i32 %hall, 0
  br i1 %hdr_ok, label %alloc_stage, label %fail_hdr

alloc_stage:
  %stage = call ptr @lml_alloc_zero(i64 65536)
  %st_null = icmp eq ptr %stage, null
  br i1 %st_null, label %fail_hdr, label %open_f
open_f:
  %fd = call i64 @lml_fs_open(ptr %path, i32 1, i32 420)
  %bad_fd = icmp slt i64 %fd, 0
  br i1 %bad_fd, label %fail_stage, label %init_stream

init_stream:
  %s_fdp = getelementptr %struct.PlyStream, ptr %st, i64 0, i32 0
  %s_bp = getelementptr %struct.PlyStream, ptr %st, i64 0, i32 1
  %s_pp = getelementptr %struct.PlyStream, ptr %st, i64 0, i32 2
  %s_ep = getelementptr %struct.PlyStream, ptr %st, i64 0, i32 3
  store i64 %fd, ptr %s_fdp, align 8
  store ptr %stage, ptr %s_bp, align 8
  store i64 0, ptr %s_pp, align 8
  store i32 0, ptr %s_ep, align 4

  %hdp = getelementptr %struct.LmlByteBuf, ptr %hdr, i64 0, i32 0
  %hlp = getelementptr %struct.LmlByteBuf, ptr %hdr, i64 0, i32 1
  %hdata = load ptr, ptr %hdp, align 8
  %hlen32 = load i32, ptr %hlp, align 4
  %hlen = zext i32 %hlen32 to i64
  %wh = call i32 @ply_stream_write(ptr %st, ptr %hdata, i64 %hlen)
  call void @lml_buf_free(ptr %hdr)
  %wh_ok = icmp ne i32 %wh, 0
  br i1 %wh_ok, label %layout, label %fail_wr

layout:
  ; Positions alone are already packed in the file's little-endian layout.
  ; Keep the interleaving loop for separate normal and UV arrays.
  %interleave = or i1 %has_n, %has_uv
  br i1 %interleave, label %v_loop, label %positions
positions:
  %position_bytes = mul i64 %nv64, 12
  %bulk = call i32 @ply_stream_write(ptr %st, ptr %p_arr, i64 %position_bytes)
  %bulk_ok = icmp ne i32 %bulk, 0
  br i1 %bulk_ok, label %tri_loop, label %fail_wr

v_loop:
  %vi = phi i32 [ 0, %layout ], [ %vi1, %v_next ]
  %vm = icmp slt i32 %vi, %nv
  br i1 %vm, label %v_body, label %tri_loop
v_body:
  %vi64 = sext i32 %vi to i64
  %vb3 = mul i64 %vi64, 3
  %pp_src = getelementptr float, ptr %p_arr, i64 %vb3
  %ep = call i32 @ply_stream_write(ptr %st, ptr %pp_src, i64 12)
  %ep_bad = icmp eq i32 %ep, 0
  br i1 %ep_bad, label %fail_wr, label %v_chk_n
v_chk_n:
  br i1 %has_n, label %v_emit_n, label %v_uv_chk
v_emit_n:
  %np_src = getelementptr float, ptr %n_arr, i64 %vb3
  %en = call i32 @ply_stream_write(ptr %st, ptr %np_src, i64 12)
  %en_bad = icmp eq i32 %en, 0
  br i1 %en_bad, label %fail_wr, label %v_uv_chk
v_uv_chk:
  br i1 %has_uv, label %v_emit_uv, label %v_next
v_emit_uv:
  %vb2 = shl i64 %vi64, 1
  %uvp_src = getelementptr float, ptr %uv_arr, i64 %vb2
  %eu = call i32 @ply_stream_write(ptr %st, ptr %uvp_src, i64 8)
  %eu_bad = icmp eq i32 %eu, 0
  br i1 %eu_bad, label %fail_wr, label %v_next
v_next:
  %vi1 = add i32 %vi, 1
  br label %v_loop

tri_loop:
  %ti = phi i32 [ 0, %v_loop ], [ 0, %positions ], [ %ti1, %tri_next ]
  %tm = icmp slt i32 %ti, %ntris
  br i1 %tm, label %tri_body, label %quad_loop
tri_body:
  %ti64 = sext i32 %ti to i64
  %tb3 = mul i64 %ti64, 3
  %tp_src = getelementptr i32, ptr %ti_arr, i64 %tb3
  store i8 3, ptr %tri_rec, align 1
  %tr1 = getelementptr i8, ptr %tri_rec, i64 1
  call void @llvm.memcpy.p0.p0.i64(ptr %tr1, ptr %tp_src, i64 12, i1 false)
  %et = call i32 @ply_stream_write(ptr %st, ptr %tri_rec, i64 13)
  %et_bad = icmp eq i32 %et, 0
  br i1 %et_bad, label %fail_wr, label %tri_chk_fi
tri_chk_fi:
  br i1 %has_fi, label %tri_fi, label %tri_next
tri_fi:
  %fip = getelementptr i32, ptr %fi_arr, i64 %ti64
  %etf = call i32 @ply_stream_write(ptr %st, ptr %fip, i64 4)
  %etf_bad = icmp eq i32 %etf, 0
  br i1 %etf_bad, label %fail_wr, label %tri_next
tri_next:
  %ti1 = add i32 %ti, 1
  br label %tri_loop

quad_loop:
  %qi = phi i32 [ 0, %tri_loop ], [ %qi1, %quad_next ]
  %qm = icmp slt i32 %qi, %nquads
  br i1 %qm, label %quad_body, label %write_out
quad_body:
  %qi64 = sext i32 %qi to i64
  %qb4 = shl i64 %qi64, 2
  %qp_src = getelementptr i32, ptr %qi_arr, i64 %qb4
  store i8 4, ptr %quad_rec, align 1
  %qr1 = getelementptr i8, ptr %quad_rec, i64 1
  %winding = call <4 x i32> @ply_quad_ring(ptr %qp_src)
  store <4 x i32> %winding, ptr %qr1, align 1
  %eq = call i32 @ply_stream_write(ptr %st, ptr %quad_rec, i64 17)
  %eq_bad = icmp eq i32 %eq, 0
  br i1 %eq_bad, label %fail_wr, label %quad_chk_fi
quad_chk_fi:
  br i1 %has_fi, label %quad_fi, label %quad_next
quad_fi:
  %qfi_idx = add i64 %ntris64, %qi64
  %qfip = getelementptr i32, ptr %fi_arr, i64 %qfi_idx
  %eqf = call i32 @ply_stream_write(ptr %st, ptr %qfip, i64 4)
  %eqf_bad = icmp eq i32 %eqf, 0
  br i1 %eqf_bad, label %fail_wr, label %quad_next
quad_next:
  %qi1 = add i32 %qi, 1
  br label %quad_loop

write_out:
  %fl_ok = call i32 @ply_stream_flush(ptr %st)
  %cl_r = call i32 @lml_fs_close(i64 %fd)
  call void @lml_free(ptr %stage)
  %fl_good = icmp ne i32 %fl_ok, 0
  %cl_good = icmp eq i32 %cl_r, 0
  %all_ok = and i1 %fl_good, %cl_good
  %rc = zext i1 %all_ok to i32
  ret i32 %rc

fail_wr:
  %_cl_f = call i32 @lml_fs_close(i64 %fd)
  call void @lml_free(ptr %stage)
  ret i32 0
fail_stage:
  call void @lml_free(ptr %stage)
  br label %fail_hdr
fail_hdr:
  call void @lml_buf_free(ptr %hdr)
  br label %ret0
ret0:
  ret i32 0
}

; ============================================================================
; Public Writer APIs (Triangle & TriQuad)
; ============================================================================

; API: Serialize a triangle-only LmlPlyMesh to the specified path. The caller retains ownership of the mesh and its buffers.
define dso_local i32 @lml_ply_write_file(ptr %path, ptr captures(address_is_null) %mesh) nounwind {
entry:
  %valid = call i1 @ply_validate(ptr %mesh, i1 false)
  br i1 %valid, label %do_wr, label %ret0
do_wr:
  %m0 = getelementptr %struct.LmlPlyMesh, ptr %mesh, i64 0, i32 0
  %m1 = getelementptr %struct.LmlPlyMesh, ptr %mesh, i64 0, i32 1
  %m2 = getelementptr %struct.LmlPlyMesh, ptr %mesh, i64 0, i32 2
  %m3 = getelementptr %struct.LmlPlyMesh, ptr %mesh, i64 0, i32 3
  %m4 = getelementptr %struct.LmlPlyMesh, ptr %mesh, i64 0, i32 4
  %m5 = getelementptr %struct.LmlPlyMesh, ptr %mesh, i64 0, i32 5
  %nv = load i32, ptr %m0, align 4
  %nt = load i32, ptr %m1, align 4
  %P = load ptr, ptr %m2, align 8
  %N = load ptr, ptr %m3, align 8
  %UV = load ptr, ptr %m4, align 8
  %idx = load ptr, ptr %m5, align 8
  %r = call i32 @ply_write_file_core(ptr %path, i32 %nv, ptr %P, ptr %N, ptr %UV, i32 %nt, ptr %idx, i32 0, ptr null, i32 0, ptr null)
  ret i32 %r
ret0:
  ret i32 0
}

; API: Serialize a mixed LmlPlyTriQuadMesh to the specified path. The caller retains ownership of the mesh and its buffers.
define dso_local i32 @lml_ply_triquad_write_file(ptr %path, ptr captures(address_is_null) %mesh) nounwind {
entry:
  %valid = call i1 @ply_validate(ptr %mesh, i1 true)
  br i1 %valid, label %do_wr, label %ret0
do_wr:
  %nv_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 0
  %p_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 2
  %n_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 3
  %uv_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 4
  %nti_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 5
  %ti_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 7
  %nqi_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 8
  %qi_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 10
  %nfi_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 11
  %fi_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 13
  %nv = load i32, ptr %nv_p, align 4
  %P = load ptr, ptr %p_p, align 8
  %N = load ptr, ptr %n_p, align 8
  %UV = load ptr, ptr %uv_p, align 8
  %nti = load i32, ptr %nti_p, align 4
  %ti = load ptr, ptr %ti_p, align 8
  %nqi = load i32, ptr %nqi_p, align 4
  %qi = load ptr, ptr %qi_p, align 8
  %nfi = load i32, ptr %nfi_p, align 4
  %fi = load ptr, ptr %fi_p, align 8
  %ntris = sdiv i32 %nti, 3
  %nquads = sdiv i32 %nqi, 4
  %r = call i32 @ply_write_file_core(ptr %path, i32 %nv, ptr %P, ptr %N, ptr %UV, i32 %ntris, ptr %ti, i32 %nquads, ptr %qi, i32 %nfi, ptr %fi)
  ret i32 %r
ret0:
  ret i32 0
}

; ============================================================================
; Quad Triangulation & Smooth Vertex Normal Computation
; ============================================================================

; API: Replace mixed index arrays with triangles. Retain the LmlPlyTriQuadMesh layout; reload pointers and use its destructor.
define dso_local i32 @lml_ply_triquad_triangulate_inplace(ptr captures(address_is_null) %mesh) nounwind {
entry:
  %tmp = alloca %struct.LmlPlyTriQuadMesh, align 8
  store %struct.LmlPlyTriQuadMesh zeroinitializer, ptr %tmp, align 8
  %null = icmp eq ptr %mesh, null
  br i1 %null, label %fail, label %sizes
sizes:
  ; Check expansion before walking potentially very large input arrays.
  %old = load %struct.LmlPlyTriQuadMesh, ptr %mesh, align 8
  %p = extractvalue %struct.LmlPlyTriQuadMesh %old, 2
  %nti = extractvalue %struct.LmlPlyTriQuadMesh %old, 5
  %tri = extractvalue %struct.LmlPlyTriQuadMesh %old, 7
  %nqi = extractvalue %struct.LmlPlyTriQuadMesh %old, 8
  %quad = extractvalue %struct.LmlPlyTriQuadMesh %old, 10
  %nfi = extractvalue %struct.LmlPlyTriQuadMesh %old, 11
  %ids = extractvalue %struct.LmlPlyTriQuadMesh %old, 13
  %ti64 = zext i32 %nti to i64
  %qi64 = zext i32 %nqi to i64
  %fi64 = zext i32 %nfi to i64
  %nt = udiv i64 %ti64, 3
  %nq = udiv i64 %qi64, 4
  %extra = mul i64 %nq, 6
  %new_t = add i64 %ti64, %extra
  %has_ids = icmp ne i32 %nfi, 0
  %expanded = add i64 %fi64, %nq
  %new_f = select i1 %has_ids, i64 %expanded, i64 0
  %t_fits = icmp ule i64 %new_t, 2147483647
  %f_fits = icmp ule i64 %new_f, 2147483647
  %fits = and i1 %t_fits, %f_fits
  br i1 %fits, label %validate, label %fail
validate:
  %valid = call i1 @ply_validate(ptr %mesh, i1 true)
  br i1 %valid, label %check, label %fail
check:
  %empty = icmp eq i64 %nq, 0
  br i1 %empty, label %done, label %allocate
allocate:
  %tp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %tmp, i64 0, i32 5
  %fp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %tmp, i64 0, i32 11
  %ok_t = call i1 @ply_alloc_indices(ptr %tp, i64 %new_t)
  br i1 %ok_t, label %alloc_ids, label %fail
alloc_ids:
  %ok_f = call i1 @ply_alloc_indices(ptr %fp, i64 %new_f)
  br i1 %ok_f, label %prepare, label %discard
prepare:
  %fresh = load %struct.LmlPlyTriQuadMesh, ptr %tmp, align 8
  %dst = extractvalue %struct.LmlPlyTriQuadMesh %fresh, 7
  %fi = extractvalue %struct.LmlPlyTriQuadMesh %fresh, 13
  %tbytes = shl i64 %ti64, 2
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %tri, i64 %tbytes, i1 false)
  %tail = getelementptr i32, ptr %dst, i64 %ti64
  br i1 %has_ids, label %copy_ids, label %loop
copy_ids:
  %fbytes = shl i64 %nt, 2
  call void @llvm.memcpy.p0.p0.i64(ptr %fi, ptr %ids, i64 %fbytes, i1 false)
  br label %loop
loop:
  %i = phi i64 [ 0, %prepare ], [ 0, %copy_ids ], [ %next, %advance ]
  %src = getelementptr [4 x i32], ptr %quad, i64 %i
  %out = getelementptr [6 x i32], ptr %tail, i64 %i
  %ok = call i1 @ply_split_quad(ptr %p, ptr %src, ptr %out)
  br i1 %ok, label %check_id, label %discard
check_id:
  br i1 %has_ids, label %duplicate, label %advance
duplicate:
  %j = add i64 %nt, %i
  %k = add i64 %j, %i
  %idp = getelementptr i32, ptr %ids, i64 %j
  %id = load i32, ptr %idp, align 4
  %d0 = getelementptr i32, ptr %fi, i64 %k
  %d1 = getelementptr i32, ptr %d0, i64 1
  store i32 %id, ptr %d0, align 4
  store i32 %id, ptr %d1, align 4
  br label %advance
advance:
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %nq
  br i1 %more, label %loop, label %commit
commit:
  %tn = trunc i64 %new_t to i32
  %fn = trunc i64 %new_f to i32
  %m0 = insertvalue %struct.LmlPlyTriQuadMesh %old, i32 %tn, 5
  %m1 = insertvalue %struct.LmlPlyTriQuadMesh %m0, i32 %tn, 6
  %m2 = insertvalue %struct.LmlPlyTriQuadMesh %m1, ptr %dst, 7
  %m3 = insertvalue %struct.LmlPlyTriQuadMesh %m2, i32 0, 8
  %m4 = insertvalue %struct.LmlPlyTriQuadMesh %m3, i32 %fn, 11
  %m5 = insertvalue %struct.LmlPlyTriQuadMesh %m4, i32 %fn, 12
  %m6 = insertvalue %struct.LmlPlyTriQuadMesh %m5, ptr %fi, 13
  store %struct.LmlPlyTriQuadMesh %m6, ptr %mesh, align 8
  call void @lml_free(ptr %tri)
  call void @lml_free(ptr %ids)
  br label %done
discard:
  call void @lml_ply_triquad_free(ptr %tmp)
  br label %fail
done:
  ret i32 1
fail:
  ret i32 0
}

define internal void @ply_accum_tri_normal(ptr captures(none) %p_arr, ptr captures(none) %n_arr, i32 %v0, i32 %v1, i32 %v2) nounwind memory(argmem: readwrite) {
entry:
  %v0_64 = zext i32 %v0 to i64
  %v1_64 = zext i32 %v1 to i64
  %v2_64 = zext i32 %v2 to i64
  %o0 = mul i64 %v0_64, 3
  %o1 = mul i64 %v1_64, 3
  %o2 = mul i64 %v2_64, 3
  %o0_1 = add i64 %o0, 1
  %o0_2 = add i64 %o0, 2
  %o1_1 = add i64 %o1, 1
  %o1_2 = add i64 %o1, 2
  %o2_1 = add i64 %o2, 1
  %o2_2 = add i64 %o2, 2

  %a = call <3 x double> @ply_point(ptr %p_arr, i32 %v0)
  %b = call <3 x double> @ply_point(ptr %p_arr, i32 %v1)
  %c = call <3 x double> @ply_point(ptr %p_arr, i32 %v2)
  %cross = call <3 x double> @ply_cross(<3 x double> %a, <3 x double> %b, <3 x double> %c)
  %cx = extractelement <3 x double> %cross, i32 0
  %cy = extractelement <3 x double> %cross, i32 1
  %cz = extractelement <3 x double> %cross, i32 2
  %lx = fmul double %cx, %cx
  %ly = fmul double %cy, %cy
  %lz = fmul double %cz, %cz
  %ls0 = fadd double %lx, %ly
  %lsq = fadd double %ls0, %lz
  %pos = fcmp ogt double %lsq, 0.0
  br i1 %pos, label %add_nrm, label %done
add_nrm:
  %len = call double @llvm.sqrt.f64(double %lsq)
  %dx = fdiv double %cx, %len
  %dy = fdiv double %cy, %len
  %dz = fdiv double %cz, %len
  %nx = fptrunc double %dx to float
  %ny = fptrunc double %dy to float
  %nz = fptrunc double %dz to float

  %n0xp = getelementptr float, ptr %n_arr, i64 %o0
  %n0yp = getelementptr float, ptr %n_arr, i64 %o0_1
  %n0zp = getelementptr float, ptr %n_arr, i64 %o0_2
  %n0x = load float, ptr %n0xp, align 4
  %n0y = load float, ptr %n0yp, align 4
  %n0z = load float, ptr %n0zp, align 4
  %n0x1 = fadd float %n0x, %nx
  %n0y1 = fadd float %n0y, %ny
  %n0z1 = fadd float %n0z, %nz
  store float %n0x1, ptr %n0xp, align 4
  store float %n0y1, ptr %n0yp, align 4
  store float %n0z1, ptr %n0zp, align 4

  %n1xp = getelementptr float, ptr %n_arr, i64 %o1
  %n1yp = getelementptr float, ptr %n_arr, i64 %o1_1
  %n1zp = getelementptr float, ptr %n_arr, i64 %o1_2
  %n1x = load float, ptr %n1xp, align 4
  %n1y = load float, ptr %n1yp, align 4
  %n1z = load float, ptr %n1zp, align 4
  %n1x1 = fadd float %n1x, %nx
  %n1y1 = fadd float %n1y, %ny
  %n1z1 = fadd float %n1z, %nz
  store float %n1x1, ptr %n1xp, align 4
  store float %n1y1, ptr %n1yp, align 4
  store float %n1z1, ptr %n1zp, align 4

  %n2xp = getelementptr float, ptr %n_arr, i64 %o2
  %n2yp = getelementptr float, ptr %n_arr, i64 %o2_1
  %n2zp = getelementptr float, ptr %n_arr, i64 %o2_2
  %n2x = load float, ptr %n2xp, align 4
  %n2y = load float, ptr %n2yp, align 4
  %n2z = load float, ptr %n2zp, align 4
  %n2x1 = fadd float %n2x, %nx
  %n2y1 = fadd float %n2y, %ny
  %n2z1 = fadd float %n2z, %nz
  store float %n2x1, ptr %n2xp, align 4
  store float %n2y1, ptr %n2yp, align 4
  store float %n2z1, ptr %n2zp, align 4
  br label %done

done:
  ret void
}

define internal i1 @ply_compute_smooth_normals_raw(i32 %nv, ptr captures(none) %p_arr, i32 %nti, ptr captures(address_is_null) %ti_arr, i32 %nqi, ptr captures(address_is_null) %qi_arr, ptr captures(none) %n_arr) nounwind memory(argmem: readwrite) {
entry:
  %split = alloca [6 x i32], align 4
  %do_t = icmp sgt i32 %nti, 0
  br i1 %do_t, label %tri_loop, label %chk_quads

tri_loop:
  %i = phi i32 [ 0, %entry ], [ %i3, %tri_loop ]
  %i64 = sext i32 %i to i64
  %i1 = add i64 %i64, 1
  %i2 = add i64 %i64, 2
  %tp0 = getelementptr i32, ptr %ti_arr, i64 %i64
  %tp1 = getelementptr i32, ptr %ti_arr, i64 %i1
  %tp2 = getelementptr i32, ptr %ti_arr, i64 %i2
  %v0 = load i32, ptr %tp0, align 4
  %v1 = load i32, ptr %tp1, align 4
  %v2 = load i32, ptr %tp2, align 4
  call void @ply_accum_tri_normal(ptr %p_arr, ptr %n_arr, i32 %v0, i32 %v1, i32 %v2)
  %i3 = add i32 %i, 3
  %tm = icmp slt i32 %i3, %nti
  br i1 %tm, label %tri_loop, label %chk_quads

chk_quads:
  %do_q = icmp sgt i32 %nqi, 0
  br i1 %do_q, label %quad_loop, label %norm_loop
quad_loop:
  %q = phi i32 [ 0, %chk_quads ], [ %q4, %accumulate ]
  %src = getelementptr i32, ptr %qi_arr, i32 %q
  %ok = call i1 @ply_split_quad(ptr %p_arr, ptr %src, ptr %split)
  br i1 %ok, label %accumulate, label %fail
fail:
  ret i1 false
accumulate:
  %qp0 = getelementptr i32, ptr %split, i64 0
  %qv0 = load i32, ptr %qp0, align 4
  %qp1 = getelementptr i32, ptr %split, i64 1
  %qv1 = load i32, ptr %qp1, align 4
  %qp2 = getelementptr i32, ptr %split, i64 2
  %qv2 = load i32, ptr %qp2, align 4
  %qp3 = getelementptr i32, ptr %split, i64 3
  %qv3 = load i32, ptr %qp3, align 4
  %qp4 = getelementptr i32, ptr %split, i64 4
  %qv4 = load i32, ptr %qp4, align 4
  %qp5 = getelementptr i32, ptr %split, i64 5
  %qv5 = load i32, ptr %qp5, align 4
  call void @ply_accum_tri_normal(ptr %p_arr, ptr %n_arr, i32 %qv0, i32 %qv1, i32 %qv2)
  call void @ply_accum_tri_normal(ptr %p_arr, ptr %n_arr, i32 %qv3, i32 %qv4, i32 %qv5)
  %q4 = add i32 %q, 4
  %qm = icmp slt i32 %q4, %nqi
  br i1 %qm, label %quad_loop, label %norm_loop

norm_loop:
  %ni = phi i32 [ 0, %chk_quads ], [ 0, %accumulate ], [ %ni1, %norm_next ]
  %nm = icmp slt i32 %ni, %nv
  br i1 %nm, label %norm_body, label %done
norm_body:
  %ni64 = sext i32 %ni to i64
  %no = mul i64 %ni64, 3
  %no1 = add i64 %no, 1
  %no2 = add i64 %no, 2
  %nxp = getelementptr float, ptr %n_arr, i64 %no
  %nyp = getelementptr float, ptr %n_arr, i64 %no1
  %nzp = getelementptr float, ptr %n_arr, i64 %no2
  %vnx = load float, ptr %nxp, align 4
  %vny = load float, ptr %nyp, align 4
  %vnz = load float, ptr %nzp, align 4
  %vx2 = fmul float %vnx, %vnx
  %vy2 = fmul float %vny, %vny
  %vz2 = fmul float %vnz, %vnz
  %vs0 = fadd float %vx2, %vy2
  %vlsq = fadd float %vs0, %vz2
  %vpos = fcmp ogt float %vlsq, 0.0
  br i1 %vpos, label %do_norm, label %norm_next
do_norm:
  %vlen = call float @lml_safe_sqrtf(float %vlsq)
  %rx = fdiv float %vnx, %vlen
  %ry = fdiv float %vny, %vlen
  %rz = fdiv float %vnz, %vlen
  store float %rx, ptr %nxp, align 4
  store float %ry, ptr %nyp, align 4
  store float %rz, ptr %nzp, align 4
  br label %norm_next
norm_next:
  %ni1 = add i32 %ni, 1
  br label %norm_loop
done:
  ret i1 true
}

; Replaces normals on %struct.LmlPlyTriQuadMesh; the triangle-only layout differs.
; API: Update normals in a writable LmlPlyTriQuadMesh with separate triangle and quad fields. Not a triangle-only descriptor.
define dso_local i32 @lml_ply_triquad_compute_smooth_normals(ptr captures(address_is_null) %mesh) nounwind {
entry:
  %valid = call i1 @ply_validate(ptr %mesh, i1 true)
  br i1 %valid, label %load_m, label %fail
load_m:
  %nv_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 0
  %vc_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 1
  %p_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 2
  %n_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 3
  %nti_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 5
  %ti_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 7
  %nqi_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 8
  %qi_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mesh, i64 0, i32 10
  %nv = load i32, ptr %nv_p, align 4
  %vc = load i32, ptr %vc_p, align 4
  %p_arr = load ptr, ptr %p_p, align 8
  %old_n = load ptr, ptr %n_p, align 8
  %nti = load i32, ptr %nti_p, align 4
  %ti_arr = load ptr, ptr %ti_p, align 8
  %nqi = load i32, ptr %nqi_p, align 4
  %qi_arr = load ptr, ptr %qi_p, align 8
  %cnt64 = zext i32 %vc to i64
  %nbytes0 = mul i64 %cnt64, 12
  %nz = icmp sle i64 %nbytes0, 0
  %nbytes = select i1 %nz, i64 12, i64 %nbytes0
  %n_arr = call ptr @lml_alloc_zero(i64 %nbytes)
  %n_null = icmp eq ptr %n_arr, null
  br i1 %n_null, label %fail, label %run_norm
run_norm:
  %ok = call i1 @ply_compute_smooth_normals_raw(i32 %nv, ptr %p_arr, i32 %nti, ptr %ti_arr, i32 %nqi, ptr %qi_arr, ptr %n_arr)
  br i1 %ok, label %commit, label %discard
discard:
  call void @lml_free(ptr %n_arr)
  br label %fail
commit:
  call void @lml_free(ptr %old_n)
  store ptr %n_arr, ptr %n_p, align 8
  ret i32 1
fail:
  ret i32 0
}

; Replaces normals on %struct.LmlPlyMesh (triangle indices only).
; API: Update normals in a writable triangle-only LmlPlyMesh. Do not pass the mixed layout even though both use ptr.
define dso_local i32 @lml_ply_triangle_mesh_compute_smooth_normals(ptr captures(address_is_null) %mesh) nounwind {
entry:
  %valid = call i1 @ply_validate(ptr %mesh, i1 false)
  br i1 %valid, label %load_m, label %fail
load_m:
  %m0 = getelementptr %struct.LmlPlyMesh, ptr %mesh, i64 0, i32 0
  %m1 = getelementptr %struct.LmlPlyMesh, ptr %mesh, i64 0, i32 1
  %m2 = getelementptr %struct.LmlPlyMesh, ptr %mesh, i64 0, i32 2
  %m3 = getelementptr %struct.LmlPlyMesh, ptr %mesh, i64 0, i32 3
  %m5 = getelementptr %struct.LmlPlyMesh, ptr %mesh, i64 0, i32 5
  %nv = load i32, ptr %m0, align 4
  %nt = load i32, ptr %m1, align 4
  %p_arr = load ptr, ptr %m2, align 8
  %old_n = load ptr, ptr %m3, align 8
  %ti_arr = load ptr, ptr %m5, align 8
  %nt64 = zext i32 %nt to i64
  %nti64 = mul i64 %nt64, 3
  %nti = trunc i64 %nti64 to i32
  %nv64 = zext i32 %nv to i64
  %nbytes0 = mul i64 %nv64, 12
  %nz = icmp sle i64 %nbytes0, 0
  %nbytes = select i1 %nz, i64 12, i64 %nbytes0
  %n_arr = call ptr @lml_alloc_zero(i64 %nbytes)
  %n_null = icmp eq ptr %n_arr, null
  br i1 %n_null, label %fail, label %run_norm
run_norm:
  %ok = call i1 @ply_compute_smooth_normals_raw(i32 %nv, ptr %p_arr, i32 %nti, ptr %ti_arr, i32 0, ptr null, ptr %n_arr)
  br i1 %ok, label %commit, label %discard
discard:
  call void @lml_free(ptr %n_arr)
  br label %fail
commit:
  call void @lml_free(ptr %old_n)
  store ptr %n_arr, ptr %m3, align 8
  ret i32 1
fail:
  ret i32 0
}

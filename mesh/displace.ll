; SPDX-License-Identifier: Apache-2.0 (see LICENSES/Apache-2.0.txt)
; Adapted and modified from pbrt-ports/ll/apps/plytool/triquad_ply.ll.
; pbrt is Copyright(c) 1998-2020 Matt Pharr, Wenzel Jakob, and Greg Humphreys.

; lml-ext/mesh -- TriQuadMesh::Displace (recursive edge-bisection refinement + parallel image
; displacement + smooth vertex normal recomputation).

%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }
%struct.LmlPlyTriQuadMesh = type {
  i32, i32, ; 0: n_verts, 1: v_cap
  ptr,      ; 2: p (3*n_verts float)
  ptr,      ; 3: n (3*n_verts float or null)
  ptr,      ; 4: uv (2*n_verts float or null)
  i32, i32, ; 5: n_tri_idx, 6: tri_cap
  ptr,      ; 7: tri_indices (i32*)
  i32, i32, ; 8: n_quad_idx, 9: quad_cap
  ptr,      ; 10: quad_indices (i32*)
  i32, i32, ptr ; 11..13: face count, capacity, IDs (triangles then quads)
}
%struct.EdgeMap = type { ptr, ptr, i64, i64 } ; keys(i64*), vals(i32*), cap, count
%struct.DispCtx = type { ptr, ptr, float, float } ; mesh*, img*, scale, uv_scale

declare ptr @lml_alloc_zero(i64)
declare ptr @lml_realloc(ptr, i64)
declare void @lml_free(ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare double @llvm.sqrt.f64(double)
declare double @llvm.fabs.f64(double)
declare double @lml_floor(double) nounwind memory(none)

declare i64 @lml_mix_bits(i64)
declare i32 @lml_img_validate(ptr) nounwind memory(argmem: read)
declare void @lml_imgproc_parallel_for(i64, i64, i64, ptr, ptr)
declare float @lml_img_bilerp_channel(ptr, float, float, i32, i32)

declare i32 @lml_ply_triquad_triangulate_inplace(ptr)
declare i32 @lml_ply_triquad_compute_smooth_normals(ptr)

; Keep face IDs in the same triangle-first order as LmlPlyTriQuadMesh.
define internal i32 @tq_push_tri_fi(ptr %m, i32 %fi) nounwind {
entry:
  %np = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 11
  %cp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 12
  %dp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 13
  %n = load i32, ptr %np, align 4
  %cap = load i32, ptr %cp, align 4
  %n64 = sext i32 %n to i64
  %cap64 = sext i32 %cap to i64
  %need64 = add i64 %n64, 1
  %too_big = icmp sgt i64 %need64, 2147483647
  br i1 %too_big, label %ret0, label %chk_grow
chk_grow:
  %grow = icmp sgt i64 %need64, %cap64
  br i1 %grow, label %do_grow, label %store_it
do_grow:
  %c2 = shl i64 %cap64, 1
  %nc0 = icmp sgt i64 %c2, %need64
  %nc1 = select i1 %nc0, i64 %c2, i64 %need64
  %minc = icmp slt i64 %nc1, 64
  %nc2 = select i1 %minc, i64 64, i64 %nc1
  %hi_c = icmp sgt i64 %nc2, 2147483647
  %ncap64 = select i1 %hi_c, i64 2147483647, i64 %nc2
  %cur = load ptr, ptr %dp, align 8
  %nbytes = shl i64 %ncap64, 2
  %newp = call ptr @lml_realloc(ptr %cur, i64 %nbytes)
  %is_null = icmp eq ptr %newp, null
  br i1 %is_null, label %ret0, label %upd_cap
upd_cap:
  %ncap = trunc i64 %ncap64 to i32
  store ptr %newp, ptr %dp, align 8
  store i32 %ncap, ptr %cp, align 4
  br label %store_it
store_it:
  %arr = load ptr, ptr %dp, align 8
  %e0 = getelementptr i32, ptr %arr, i64 %n64
  store i32 %fi, ptr %e0, align 4
  %need32 = trunc i64 %need64 to i32
  store i32 %need32, ptr %np, align 4
  ret i32 1
ret0:
  ret i32 0
}

; ============================================================================
; Dynamic Mesh Append Helpers (for Displace Edge-Bisection Refinement)
; ============================================================================

define internal i32 @tq_push_tri(ptr %m, i32 %v0, i32 %v1, i32 %v2) nounwind {
entry:
  %np = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 5
  %cp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 6
  %dp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 7
  %n = load i32, ptr %np, align 4
  %cap = load i32, ptr %cp, align 4
  %n64 = sext i32 %n to i64
  %cap64 = sext i32 %cap to i64
  %need64 = add i64 %n64, 3
  %too_big = icmp sgt i64 %need64, 2147483647
  br i1 %too_big, label %ret0, label %chk_grow
chk_grow:
  %grow = icmp sgt i64 %need64, %cap64
  br i1 %grow, label %do_grow, label %store_it
do_grow:
  %c2 = shl i64 %cap64, 1
  %nc0 = icmp sgt i64 %c2, %need64
  %nc1 = select i1 %nc0, i64 %c2, i64 %need64
  %minc = icmp slt i64 %nc1, 192
  %nc2 = select i1 %minc, i64 192, i64 %nc1
  %hi_c = icmp sgt i64 %nc2, 2147483647
  %ncap64 = select i1 %hi_c, i64 2147483647, i64 %nc2
  %cur = load ptr, ptr %dp, align 8
  %nbytes = shl i64 %ncap64, 2
  %newp = call ptr @lml_realloc(ptr %cur, i64 %nbytes)
  %is_null = icmp eq ptr %newp, null
  br i1 %is_null, label %ret0, label %upd_cap
upd_cap:
  %ncap = trunc i64 %ncap64 to i32
  store ptr %newp, ptr %dp, align 8
  store i32 %ncap, ptr %cp, align 4
  br label %store_it
store_it:
  %arr = load ptr, ptr %dp, align 8
  %i1 = add i64 %n64, 1
  %i2 = add i64 %n64, 2
  %e0 = getelementptr i32, ptr %arr, i64 %n64
  %e1 = getelementptr i32, ptr %arr, i64 %i1
  %e2 = getelementptr i32, ptr %arr, i64 %i2
  store i32 %v0, ptr %e0, align 4
  store i32 %v1, ptr %e1, align 4
  store i32 %v2, ptr %e2, align 4
  %need32 = trunc i64 %need64 to i32
  store i32 %need32, ptr %np, align 4
  ret i32 1
ret0:
  ret i32 0
}

define internal i32 @tq_append_vert(ptr %m, float %px, float %py, float %pz, float %nx, float %ny, float %nz, float %u, float %v) nounwind {
entry:
  %nvp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 0
  %vcp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 1
  %pp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 2
  %np = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 3
  %uvp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 4
  %nv = load i32, ptr %nvp, align 4
  %vc = load i32, ptr %vcp, align 4
  %nv64 = sext i32 %nv to i64
  %vc64 = sext i32 %vc to i64
  %need64 = add i64 %nv64, 1
  %too_big = icmp sgt i64 %need64, 178956970
  br i1 %too_big, label %ret_fail, label %chk_grow
chk_grow:
  %grow = icmp sgt i64 %need64, %vc64
  br i1 %grow, label %do_grow, label %store_v
do_grow:
  %c2 = shl i64 %vc64, 1
  %nc0 = icmp sgt i64 %c2, %need64
  %nc1 = select i1 %nc0, i64 %c2, i64 %need64
  %minc = icmp slt i64 %nc1, 64
  %nc2 = select i1 %minc, i64 64, i64 %nc1
  %hi_c = icmp sgt i64 %nc2, 178956970
  %nc64 = select i1 %hi_c, i64 178956970, i64 %nc2
  %p_cur = load ptr, ptr %pp, align 8
  %p_bytes = mul i64 %nc64, 12
  %p_new = call ptr @lml_realloc(ptr %p_cur, i64 %p_bytes)
  %p_null = icmp eq ptr %p_new, null
  br i1 %p_null, label %ret_fail, label %st_p_new
st_p_new:
  store ptr %p_new, ptr %pp, align 8
  %n_cur = load ptr, ptr %np, align 8
  %has_n = icmp ne ptr %n_cur, null
  br i1 %has_n, label %grow_n, label %chk_uv
grow_n:
  %n_new = call ptr @lml_realloc(ptr %n_cur, i64 %p_bytes)
  %n_null = icmp eq ptr %n_new, null
  br i1 %n_null, label %ret_fail, label %st_n_new
st_n_new:
  store ptr %n_new, ptr %np, align 8
  br label %chk_uv
chk_uv:
  %uv_cur = load ptr, ptr %uvp, align 8
  %has_uv = icmp ne ptr %uv_cur, null
  br i1 %has_uv, label %grow_uv, label %set_cap
grow_uv:
  %uv_bytes = shl i64 %nc64, 3
  %uv_new = call ptr @lml_realloc(ptr %uv_cur, i64 %uv_bytes)
  %uv_null = icmp eq ptr %uv_new, null
  br i1 %uv_null, label %ret_fail, label %st_uv_new
st_uv_new:
  store ptr %uv_new, ptr %uvp, align 8
  br label %set_cap
set_cap:
  %ncap = trunc i64 %nc64 to i32
  store i32 %ncap, ptr %vcp, align 4
  br label %store_v
store_v:
  %p_arr = load ptr, ptr %pp, align 8
  %b3 = mul i64 %nv64, 3
  %b3_1 = add i64 %b3, 1
  %b3_2 = add i64 %b3, 2
  %pe0 = getelementptr float, ptr %p_arr, i64 %b3
  %pe1 = getelementptr float, ptr %p_arr, i64 %b3_1
  %pe2 = getelementptr float, ptr %p_arr, i64 %b3_2
  store float %px, ptr %pe0, align 4
  store float %py, ptr %pe1, align 4
  store float %pz, ptr %pe2, align 4
  %n_arr = load ptr, ptr %np, align 8
  %hn = icmp ne ptr %n_arr, null
  br i1 %hn, label %st_n, label %st_uv_chk
st_n:
  %ne0 = getelementptr float, ptr %n_arr, i64 %b3
  %ne1 = getelementptr float, ptr %n_arr, i64 %b3_1
  %ne2 = getelementptr float, ptr %n_arr, i64 %b3_2
  store float %nx, ptr %ne0, align 4
  store float %ny, ptr %ne1, align 4
  store float %nz, ptr %ne2, align 4
  br label %st_uv_chk
st_uv_chk:
  %uv_arr = load ptr, ptr %uvp, align 8
  %huv = icmp ne ptr %uv_arr, null
  br i1 %huv, label %st_uv, label %fin
st_uv:
  %b2 = shl i64 %nv64, 1
  %b2_1 = add i64 %b2, 1
  %ue0 = getelementptr float, ptr %uv_arr, i64 %b2
  %ue1 = getelementptr float, ptr %uv_arr, i64 %b2_1
  store float %u, ptr %ue0, align 4
  store float %v, ptr %ue1, align 4
  br label %fin
fin:
  %need32 = trunc i64 %need64 to i32
  store i32 %need32, ptr %nvp, align 4
  ret i32 %nv
ret_fail:
  ret i32 -1
}

; ============================================================================
; Growing Edge-Split Hash Map (u64 edge_key -> i32 midpoint_vertex)
; ============================================================================

define internal i32 @emap_init(ptr %em, i64 %cap) nounwind {
entry:
  %f0 = getelementptr %struct.EdgeMap, ptr %em, i64 0, i32 0
  %f1 = getelementptr %struct.EdgeMap, ptr %em, i64 0, i32 1
  %f2 = getelementptr %struct.EdgeMap, ptr %em, i64 0, i32 2
  %f3 = getelementptr %struct.EdgeMap, ptr %em, i64 0, i32 3
  store ptr null, ptr %f0, align 8
  store ptr null, ptr %f1, align 8
  store i64 0, ptr %f2, align 8
  store i64 0, ptr %f3, align 8
  %kb = shl i64 %cap, 3
  %vb = shl i64 %cap, 2
  %keys = call ptr @lml_alloc_zero(i64 %kb)
  %vals = call ptr @lml_alloc_zero(i64 %vb)
  %nk = icmp eq ptr %keys, null
  %nv = icmp eq ptr %vals, null
  %any_n = or i1 %nk, %nv
  br i1 %any_n, label %fail, label %fill
fail:
  call void @lml_free(ptr %keys)
  call void @lml_free(ptr %vals)
  ret i32 0
fill:
  %i = phi i64 [ 0, %entry ], [ %i1, %fill ]
  %vp = getelementptr i32, ptr %vals, i64 %i
  store i32 -1, ptr %vp, align 4
  %i1 = add i64 %i, 1
  %m = icmp ult i64 %i1, %cap
  br i1 %m, label %fill, label %st
st:
  store ptr %keys, ptr %f0, align 8
  store ptr %vals, ptr %f1, align 8
  store i64 %cap, ptr %f2, align 8
  store i64 0, ptr %f3, align 8
  ret i32 1
}

define internal void @emap_free(ptr %em) nounwind {
entry:
  %f0 = getelementptr %struct.EdgeMap, ptr %em, i64 0, i32 0
  %f1 = getelementptr %struct.EdgeMap, ptr %em, i64 0, i32 1
  %k = load ptr, ptr %f0, align 8
  %v = load ptr, ptr %f1, align 8
  call void @lml_free(ptr %k)
  call void @lml_free(ptr %v)
  ret void
}

define internal i32 @emap_get(ptr %em, i64 %key) nounwind memory(read) {
entry:
  %f0 = getelementptr %struct.EdgeMap, ptr %em, i64 0, i32 0
  %f1 = getelementptr %struct.EdgeMap, ptr %em, i64 0, i32 1
  %f2 = getelementptr %struct.EdgeMap, ptr %em, i64 0, i32 2
  %keys = load ptr, ptr %f0, align 8
  %vals = load ptr, ptr %f1, align 8
  %cap = load i64, ptr %f2, align 8
  %mask = sub i64 %cap, 1
  %h = call i64 @lml_mix_bits(i64 %key)
  %s0 = and i64 %h, %mask
  br label %probe
probe:
  %s = phi i64 [ %s0, %entry ], [ %sn, %next ]
  %vp = getelementptr i32, ptr %vals, i64 %s
  %v = load i32, ptr %vp, align 4
  %emp = icmp eq i32 %v, -1
  br i1 %emp, label %miss, label %chk
chk:
  %kp = getelementptr i64, ptr %keys, i64 %s
  %k = load i64, ptr %kp, align 8
  %hit = icmp eq i64 %k, %key
  br i1 %hit, label %found, label %next
next:
  %s1 = add i64 %s, 1
  %sn = and i64 %s1, %mask
  br label %probe
found:
  ret i32 %v
miss:
  ret i32 -1
}

define internal void @emap_insert_raw(ptr %keys, ptr %vals, i64 %mask, i64 %key, i32 %val) nounwind {
entry:
  %h = call i64 @lml_mix_bits(i64 %key)
  %s0 = and i64 %h, %mask
  br label %probe
probe:
  %s = phi i64 [ %s0, %entry ], [ %sn, %next ]
  %vp = getelementptr i32, ptr %vals, i64 %s
  %v = load i32, ptr %vp, align 4
  %emp = icmp eq i32 %v, -1
  br i1 %emp, label %put, label %next
next:
  %s1 = add i64 %s, 1
  %sn = and i64 %s1, %mask
  br label %probe
put:
  %kp = getelementptr i64, ptr %keys, i64 %s
  store i64 %key, ptr %kp, align 8
  store i32 %val, ptr %vp, align 4
  ret void
}

define internal i32 @emap_put(ptr %em, i64 %key, i32 %val) nounwind {
entry:
  %f0 = getelementptr %struct.EdgeMap, ptr %em, i64 0, i32 0
  %f1 = getelementptr %struct.EdgeMap, ptr %em, i64 0, i32 1
  %f2 = getelementptr %struct.EdgeMap, ptr %em, i64 0, i32 2
  %f3 = getelementptr %struct.EdgeMap, ptr %em, i64 0, i32 3
  %cap = load i64, ptr %f2, align 8
  %cnt = load i64, ptr %f3, align 8
  %cnt2 = shl i64 %cnt, 1
  %need_grow = icmp uge i64 %cnt2, %cap
  br i1 %need_grow, label %rehash, label %ins
rehash:
  %cap_hi = icmp uge i64 %cap, 536870912
  br i1 %cap_hi, label %fail, label %rehash_go
rehash_go:
  %okeys = load ptr, ptr %f0, align 8
  %ovals = load ptr, ptr %f1, align 8
  %ncap = shl i64 %cap, 1
  %nmask = sub i64 %ncap, 1
  %nkb = shl i64 %ncap, 3
  %nvb = shl i64 %ncap, 2
  %nkeys = call ptr @lml_alloc_zero(i64 %nkb)
  %nvals = call ptr @lml_alloc_zero(i64 %nvb)
  %nk_n = icmp eq ptr %nkeys, null
  %nv_n = icmp eq ptr %nvals, null
  %r_oom = or i1 %nk_n, %nv_n
  br i1 %r_oom, label %rehash_fail, label %rfill
rehash_fail:
  call void @lml_free(ptr %nkeys)
  call void @lml_free(ptr %nvals)
  ret i32 0
rfill:
  %ri = phi i64 [ 0, %rehash_go ], [ %ri1, %rfill ]
  %rvp = getelementptr i32, ptr %nvals, i64 %ri
  store i32 -1, ptr %rvp, align 4
  %ri1 = add i64 %ri, 1
  %rm = icmp ult i64 %ri1, %ncap
  br i1 %rm, label %rfill, label %rmove
rmove:
  %mi = phi i64 [ 0, %rfill ], [ %mi1, %rmove_next ]
  %mm = icmp ult i64 %mi, %cap
  br i1 %mm, label %rmove_body, label %rdone
rmove_body:
  %ovp = getelementptr i32, ptr %ovals, i64 %mi
  %ov = load i32, ptr %ovp, align 4
  %has_v = icmp ne i32 %ov, -1
  br i1 %has_v, label %rins, label %rmove_next
rins:
  %okp = getelementptr i64, ptr %okeys, i64 %mi
  %ok = load i64, ptr %okp, align 8
  call void @emap_insert_raw(ptr %nkeys, ptr %nvals, i64 %nmask, i64 %ok, i32 %ov)
  br label %rmove_next
rmove_next:
  %mi1 = add i64 %mi, 1
  br label %rmove
rdone:
  call void @lml_free(ptr %okeys)
  call void @lml_free(ptr %ovals)
  store ptr %nkeys, ptr %f0, align 8
  store ptr %nvals, ptr %f1, align 8
  store i64 %ncap, ptr %f2, align 8
  br label %ins
ins:
  %keys = load ptr, ptr %f0, align 8
  %vals = load ptr, ptr %f1, align 8
  %cur_cap = load i64, ptr %f2, align 8
  %mask = sub i64 %cur_cap, 1
  call void @emap_insert_raw(ptr %keys, ptr %vals, i64 %mask, i64 %key, i32 %val)
  %cnt1 = add i64 %cnt, 1
  store i64 %cnt1, ptr %f3, align 8
  ret i32 1
fail:
  ret i32 0
}

; ============================================================================
; Recursive Edge-Bisection Refinement + Parallel Displacement
; ============================================================================

; All finite FP32 endpoint differences and their squares fit in FP64.
; Widen before subtracting, including when both endpoints are very large.
define internal <3 x double> @mesh_xyz(ptr captures(none) %array, i32 %i) nounwind memory(argmem: read) alwaysinline {
entry:
  %idx = zext i32 %i to i64
  %off = mul i64 %idx, 3
  %p = getelementptr float, ptr %array, i64 %off
  %xyz = load <3 x float>, ptr %p, align 4
  %wide = fpext <3 x float> %xyz to <3 x double>
  ret <3 x double> %wide
}

define internal double @mesh_len_sq(<3 x double> %v) nounwind memory(none) alwaysinline {
entry:
  %sq = fmul <3 x double> %v, %v
  %x = extractelement <3 x double> %sq, i32 0
  %y = extractelement <3 x double> %sq, i32 1
  %z = extractelement <3 x double> %sq, i32 2
  %xy = fadd double %x, %y
  %r = fadd double %xy, %z
  ret double %r
}

define internal void @tq_refine(ptr %m, ptr %em, double %limit_sq, i32 %v0, i32 %v1, i32 %v2, i32 %depth, ptr %err_p) nounwind {
entry:
  %ef = load i32, ptr %err_p, align 4
  %has_err = icmp ne i32 %ef, 0
  br i1 %has_err, label %ret_abort, label %check_limit
ret_abort:
  ret void
check_limit:
  %at_cap = icmp sge i32 %depth, 32
  %disabled = fcmp oeq double %limit_sq, 0.0
  %skip = or i1 %at_cap, %disabled
  br i1 %skip, label %emit, label %check_edges
check_edges:
  %pp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 2
  %p_arr = load ptr, ptr %pp, align 8
  %p0 = call <3 x double> @mesh_xyz(ptr %p_arr, i32 %v0)
  %p1 = call <3 x double> @mesh_xyz(ptr %p_arr, i32 %v1)
  %p2 = call <3 x double> @mesh_xyz(ptr %p_arr, i32 %v2)
  %e01 = fsub <3 x double> %p0, %p1
  %e12 = fsub <3 x double> %p1, %p2
  %e20 = fsub <3 x double> %p2, %p0
  %d01 = call double @mesh_len_sq(<3 x double> %e01)
  %d12 = call double @mesh_len_sq(<3 x double> %e12)
  %d20 = call double @mesh_len_sq(<3 x double> %e20)
  ; A nonfinite input vertex still disables splitting this triangle.
  %nf0 = fcmp uge double %d01, +inf
  %nf1 = fcmp uge double %d12, +inf
  %nf2 = fcmp uge double %d20, +inf
  %nf01 = or i1 %nf0, %nf1
  %any_nf = or i1 %nf01, %nf2
  %c0 = fcmp olt double %d01, %limit_sq
  %c1 = fcmp olt double %d12, %limit_sq
  %c2 = fcmp olt double %d20, %limit_sq
  %c01 = and i1 %c0, %c1
  %all_ok = and i1 %c01, %c2
  %stop = or i1 %all_ok, %any_nf
  br i1 %stop, label %emit, label %pick_longest
emit:
  %pok = call i32 @tq_push_tri(ptr %m, i32 %v0, i32 %v1, i32 %v2)
  %pbad = icmp eq i32 %pok, 0
  br i1 %pbad, label %set_err, label %ret_ok
set_err:
  store i32 1, ptr %err_p, align 4
  ret void
ret_ok:
  ret void

pick_longest:
  %g01_12 = fcmp ogt double %d01, %d12
  br i1 %g01_12, label %cmp01_20, label %cmp12_20
cmp01_20:
  %g01_20 = fcmp ogt double %d01, %d20
  %a0 = select i1 %g01_20, i32 %v0, i32 %v2
  %b0 = select i1 %g01_20, i32 %v1, i32 %v0
  %c0_v = select i1 %g01_20, i32 %v2, i32 %v1
  %dmax0 = select i1 %g01_20, double %d01, double %d20
  br label %got_order
cmp12_20:
  %g12_20 = fcmp ogt double %d12, %d20
  %a1 = select i1 %g12_20, i32 %v1, i32 %v2
  %b1 = select i1 %g12_20, i32 %v2, i32 %v0
  %c1_v = select i1 %g12_20, i32 %v0, i32 %v1
  %dmax1 = select i1 %g12_20, double %d12, double %d20
  br label %got_order

got_order:
  %va = phi i32 [ %a0, %cmp01_20 ], [ %a1, %cmp12_20 ]
  %vb = phi i32 [ %b0, %cmp01_20 ], [ %b1, %cmp12_20 ]
  %vc = phi i32 [ %c0_v, %cmp01_20 ], [ %c1_v, %cmp12_20 ]
  %dmax = phi double [ %dmax0, %cmp01_20 ], [ %dmax1, %cmp12_20 ]
  %swap = icmp sgt i32 %va, %vb
  %elo = select i1 %swap, i32 %vb, i32 %va
  %ehi = select i1 %swap, i32 %va, i32 %vb
  %elo64 = zext i32 %elo to i64
  %ehi64 = zext i32 %ehi to i64
  %ek0 = shl i64 %elo64, 32
  %ekey = or i64 %ek0, %ehi64
  %found = call i32 @emap_get(ptr %em, i64 %ekey)
  %has_mid = icmp ne i32 %found, -1
  br i1 %has_mid, label %recurse, label %make_mid

make_mid:
  %pa = call <3 x double> @mesh_xyz(ptr %p_arr, i32 %va)
  %pb = call <3 x double> @mesh_xyz(ptr %p_arr, i32 %vb)
  %sum = fadd <3 x double> %pa, %pb
  %avg = fmul <3 x double> %sum, <double 0.5, double 0.5, double 0.5>
  %mid = fptrunc <3 x double> %avg to <3 x float>
  ; Test the rounded vertex before modifying the mesh or its edge map.
  ; Both faces sharing a cached midpoint can then reuse it unconditionally.
  %rounded = fpext <3 x float> %mid to <3 x double>
  %ea = fsub <3 x double> %pa, %rounded
  %eb = fsub <3 x double> %pb, %rounded
  %da = call double @mesh_len_sq(<3 x double> %ea)
  %db = call double @mesh_len_sq(<3 x double> %eb)
  %sh_a = fcmp olt double %da, %dmax
  %sh_b = fcmp olt double %db, %dmax
  %shortened = and i1 %sh_a, %sh_b
  br i1 %shortened, label %attributes, label %emit

attributes:
  %np = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 3
  %uvp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 4
  %n_arr = load ptr, ptr %np, align 8
  %uv_arr = load ptr, ptr %uvp, align 8
  %na = call <3 x double> @mesh_xyz(ptr %n_arr, i32 %va)
  %nb = call <3 x double> @mesh_xyz(ptr %n_arr, i32 %vb)
  %nsum = fadd <3 x double> %na, %nb
  %nlsq = call double @mesh_len_sq(<3 x double> %nsum)
  %npos = fcmp ogt double %nlsq, 0.0
  %nlen = call double @llvm.sqrt.f64(double %nlsq)
  %safe = select i1 %npos, double %nlen, double 1.0
  %one = insertelement <3 x double> poison, double %safe, i32 0
  %lens = shufflevector <3 x double> %one, <3 x double> poison, <3 x i32> zeroinitializer
  %unit = fdiv <3 x double> %nsum, %lens
  %normal = fptrunc <3 x double> %unit to <3 x float>
  %has_uv = icmp ne ptr %uv_arr, null
  br i1 %has_uv, label %midpoint_uv, label %append
midpoint_uv:
  %va64 = zext i32 %va to i64
  %vb64 = zext i32 %vb to i64
  %uap = getelementptr <2 x float>, ptr %uv_arr, i64 %va64
  %ubp = getelementptr <2 x float>, ptr %uv_arr, i64 %vb64
  %ua = load <2 x float>, ptr %uap, align 4
  %ub = load <2 x float>, ptr %ubp, align 4
  %uad = fpext <2 x float> %ua to <2 x double>
  %ubd = fpext <2 x float> %ub to <2 x double>
  %usum = fadd <2 x double> %uad, %ubd
  %uavg = fmul <2 x double> %usum, <double 0.5, double 0.5>
  %uvmid = fptrunc <2 x double> %uavg to <2 x float>
  br label %append
append:
  %uv = phi <2 x float> [ zeroinitializer, %attributes ], [ %uvmid, %midpoint_uv ]
  %mpx = extractelement <3 x float> %mid, i32 0
  %mpy = extractelement <3 x float> %mid, i32 1
  %mpz = extractelement <3 x float> %mid, i32 2
  %mnx = extractelement <3 x float> %normal, i32 0
  %mny = extractelement <3 x float> %normal, i32 1
  %mnz = extractelement <3 x float> %normal, i32 2
  %mux = extractelement <2 x float> %uv, i32 0
  %muy = extractelement <2 x float> %uv, i32 1
  %new_mid = call i32 @tq_append_vert(ptr %m, float %mpx, float %mpy, float %mpz, float %mnx, float %mny, float %mnz, float %mux, float %muy)
  %mid_bad = icmp slt i32 %new_mid, 0
  br i1 %mid_bad, label %set_err, label %put_mid
put_mid:
  %em_ok = call i32 @emap_put(ptr %em, i64 %ekey, i32 %new_mid)
  %em_bad = icmp eq i32 %em_ok, 0
  br i1 %em_bad, label %set_err, label %recurse

recurse:
  %vmid = phi i32 [ %found, %got_order ], [ %new_mid, %put_mid ]
  %depth1 = add i32 %depth, 1
  call void @tq_refine(ptr %m, ptr %em, double %limit_sq, i32 %va, i32 %vmid, i32 %vc, i32 %depth1, ptr %err_p)
  call void @tq_refine(ptr %m, ptr %em, double %limit_sq, i32 %vmid, i32 %vb, i32 %vc, i32 %depth1, ptr %err_p)
  ret void
}

; Form the product exactly before Repeat wrapping. Keep the fraction
; close to zero when narrowing to preserve sub-texel offsets at the seam.
define internal float @mesh_repeat_uv(float %uv, double %scale) nounwind memory(none) alwaysinline {
entry:
  %coord = fpext float %uv to double
  %product = fmul double %coord, %scale
  %mag = call double @llvm.fabs.f64(double %product)
  %near = fcmp ole double %mag, 0.5
  br i1 %near, label %done, label %reduce
reduce:
  %base = call double @lml_floor(double %product)
  %frac = fsub double %product, %base
  %upper = fcmp ogt double %frac, 0.5
  %back = fsub double %frac, 1.0
  %wrapped = select i1 %upper, double %back, double %frac
  br label %done
done:
  %v = phi double [ %product, %entry ], [ %wrapped, %reduce ]
  %r = fptrunc double %v to float
  ret float %r
}

define internal void @displace_worker(i64 %start, i64 %end, i32 %tid, ptr %vctx) nounwind {
entry:
  %f0 = getelementptr %struct.DispCtx, ptr %vctx, i64 0, i32 0
  %f1 = getelementptr %struct.DispCtx, ptr %vctx, i64 0, i32 1
  %f2 = getelementptr %struct.DispCtx, ptr %vctx, i64 0, i32 2
  %f3 = getelementptr %struct.DispCtx, ptr %vctx, i64 0, i32 3
  %m = load ptr, ptr %f0, align 8
  %img = load ptr, ptr %f1, align 8
  %scale = load float, ptr %f2, align 4
  %uv_scale = load float, ptr %f3, align 4

  %pp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 2
  %np = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 3
  %uvp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 4
  %p_arr = load ptr, ptr %pp, align 8
  %n_arr = load ptr, ptr %np, align 8
  %uv_arr = load ptr, ptr %uvp, align 8

  %chp = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %nch = load i32, ptr %chp, align 4
  %nch_f = sitofp i32 %nch to double
  %uv_factor = fpext float %uv_scale to double
  %height_factor = fpext float %scale to double
  br label %loop

loop:
  %i = phi i64 [ %start, %entry ], [ %i1, %next ]
  %more = icmp slt i64 %i, %end
  br i1 %more, label %body, label %done
body:
  %b2 = shl i64 %i, 1
  %b2_1 = add i64 %b2, 1
  %up = getelementptr float, ptr %uv_arr, i64 %b2
  %vp = getelementptr float, ptr %uv_arr, i64 %b2_1
  %u0 = load float, ptr %up, align 4
  %v0 = load float, ptr %vp, align 4
  %su = call float @mesh_repeat_uv(float %u0, double %uv_factor)
  %sv0 = call float @mesh_repeat_uv(float %v0, double %uv_factor)
  ; 1 - v and -v differ by one complete Repeat period.
  %sv = fneg float %sv0
  ; Average across all image channels with WrapMode::Repeat (2)
  br label %ch_loop
ch_loop:
  %c = phi i32 [ 0, %body ], [ %c1, %ch_loop ]
  %acc = phi double [ 0.0, %body ], [ %acc1, %ch_loop ]
  %cv = call float @lml_img_bilerp_channel(ptr %img, float %su, float %sv, i32 %c, i32 2)
  %sample = fpext float %cv to double
  %acc1 = fadd double %acc, %sample
  %c1 = add i32 %c, 1
  %cm = icmp slt i32 %c1, %nch
  br i1 %cm, label %ch_loop, label %apply
apply:
  ; A finite average and final position can outlive an FP32 channel
  ; sum or scaled height. Round only the result written to the mesh.
  %d = fdiv double %acc1, %nch_f
  %ds = fmul double %d, %height_factor
  %v = trunc i64 %i to i32
  %pos = call <3 x double> @mesh_xyz(ptr %p_arr, i32 %v)
  %normal = call <3 x double> @mesh_xyz(ptr %n_arr, i32 %v)
  %first = insertelement <3 x double> poison, double %ds, i32 0
  %height = shufflevector <3 x double> %first, <3 x double> poison, <3 x i32> zeroinitializer
  %delta = fmul <3 x double> %height, %normal
  %moved = fadd <3 x double> %pos, %delta
  %xyz = fptrunc <3 x double> %moved to <3 x float>
  %b3 = mul i64 %i, 3
  %dst = getelementptr float, ptr %p_arr, i64 %b3
  store <3 x float> %xyz, ptr %dst, align 4
  br label %next
next:
  %i1 = add i64 %i, 1
  br label %loop
done:
  ret void
}

; Triangulate and bisect in place, sharing a midpoint between adjacent faces.
; Optional UVs and face IDs survive every split. Missing normals are generated.
; API: Refine an exclusively owned LmlPlyTriQuadMesh to the edge length. Buffers may move; use `lml_ply_triquad_free` after use.
define dso_local i32 @lml_mesh_refine_triquad_inplace(ptr %m, float %edge_len) nounwind {
entry:
  %em = alloca %struct.EdgeMap, align 8
  %ref_err = alloca i32, align 4
  %conv_ok = call i32 @lml_ply_triquad_triangulate_inplace(ptr %m)
  %conv_bad = icmp eq i32 %conv_ok, 0
  br i1 %conv_bad, label %ret_fail, label %chk_n
chk_n:
  %np = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 3
  %n_cur = load ptr, ptr %np, align 8
  %no_n = icmp eq ptr %n_cur, null
  br i1 %no_n, label %comp_n, label %save_tris
comp_n:
  %cn_ok = call i32 @lml_ply_triquad_compute_smooth_normals(ptr %m)
  %cn_bad = icmp eq i32 %cn_ok, 0
  br i1 %cn_bad, label %ret_fail, label %save_tris

save_tris:
  %em_ok = call i32 @emap_init(ptr %em, i64 256)
  %em_bad = icmp eq i32 %em_ok, 0
  br i1 %em_bad, label %ret_fail, label %ref_start
ref_start:
  %nvp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 0
  %ntip = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 5
  %ticap_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 6
  %tip = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 7
  %nfip = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 11
  %ficap_p = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 12
  %fip = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 13
  %old_nv = load i32, ptr %nvp, align 4
  %old_nti = load i32, ptr %ntip, align 4
  %old_ticap = load i32, ptr %ticap_p, align 4
  %old_ti = load ptr, ptr %tip, align 8
  %old_nfi = load i32, ptr %nfip, align 4
  %old_ficap = load i32, ptr %ficap_p, align 4
  %old_fi = load ptr, ptr %fip, align 8
  %positive = fcmp ogt float %edge_len, 0.0
  %finite = fcmp olt float %edge_len, +inf
  %enabled = and i1 %positive, %finite
  %length = fpext float %edge_len to double
  %sq = fmul double %length, %length
  %limit_sq = select i1 %enabled, double %sq, double 0.0
  ; Detach original index/face arrays so mid-way OOM can restore them intact.
  store i32 0, ptr %ntip, align 4
  store i32 0, ptr %ticap_p, align 4
  store ptr null, ptr %tip, align 8
  store i32 0, ptr %nfip, align 4
  store i32 0, ptr %ficap_p, align 4
  store ptr null, ptr %fip, align 8
  store i32 0, ptr %ref_err, align 4
  %ntris = sdiv i32 %old_nti, 3
  br label %ref_loop

ref_loop:
  %ri = phi i32 [ 0, %ref_start ], [ %ri1, %ref_next ]
  %rm = icmp slt i32 %ri, %ntris
  br i1 %rm, label %ref_step, label %ref_done
ref_step:
  %ri64 = sext i32 %ri to i64
  %b3 = mul i64 %ri64, 3
  %b3_1 = add i64 %b3, 1
  %b3_2 = add i64 %b3, 2
  %p0 = getelementptr i32, ptr %old_ti, i64 %b3
  %p1 = getelementptr i32, ptr %old_ti, i64 %b3_1
  %p2 = getelementptr i32, ptr %old_ti, i64 %b3_2
  %v0 = load i32, ptr %p0, align 4
  %v1 = load i32, ptr %p1, align 4
  %v2 = load i32, ptr %p2, align 4
  call void @tq_refine(ptr %m, ptr %em, double %limit_sq, i32 %v0, i32 %v1, i32 %v2, i32 0, ptr %ref_err)
  %earlier = load i32, ptr %ref_err, align 4
  %error = icmp ne i32 %earlier, 0
  br i1 %error, label %ref_done, label %inherit
inherit:
  ; All triangles generated from this one inherit its face index
  %ofi_nn = icmp ne ptr %old_fi, null
  %ofi_in = icmp slt i32 %ri, %old_nfi
  %has_ofi = and i1 %ofi_nn, %ofi_in
  br i1 %has_ofi, label %inh_fi_init, label %ref_next
inh_fi_init:
  %ofi_p = getelementptr i32, ptr %old_fi, i64 %ri64
  %orig_fi = load i32, ptr %ofi_p, align 4
  %cur_nti = load i32, ptr %ntip, align 4
  %cur_ntris = sdiv i32 %cur_nti, 3
  br label %inh_fi_loop
inh_fi_loop:
  %cur_nfi = load i32, ptr %nfip, align 4
  %need_fi = icmp slt i32 %cur_nfi, %cur_ntris
  br i1 %need_fi, label %inh_fi_push, label %ref_next
inh_fi_push:
  %fi_ok = call i32 @tq_push_tri_fi(ptr %m, i32 %orig_fi)
  %fi_bad = icmp eq i32 %fi_ok, 0
  br i1 %fi_bad, label %inh_fi_err, label %inh_fi_loop
inh_fi_err:
  store i32 1, ptr %ref_err, align 4
  br label %ref_done
ref_next:
  %ri1 = add i32 %ri, 1
  br label %ref_loop

ref_done:
  call void @emap_free(ptr %em)
  %rerr = load i32, ptr %ref_err, align 4
  %ok = icmp eq i32 %rerr, 0
  br i1 %ok, label %ref_commit, label %ref_rollback
ref_commit:
  call void @lml_free(ptr %old_fi)
  call void @lml_free(ptr %old_ti)
  ret i32 1
ref_rollback:
  %new_ti = load ptr, ptr %tip, align 8
  %new_fi = load ptr, ptr %fip, align 8
  call void @lml_free(ptr %new_fi)
  call void @lml_free(ptr %new_ti)
  store i32 %old_nv, ptr %nvp, align 4
  store i32 %old_nti, ptr %ntip, align 4
  store i32 %old_ticap, ptr %ticap_p, align 4
  store ptr %old_ti, ptr %tip, align 8
  store i32 %old_nfi, ptr %nfip, align 4
  store i32 %old_ficap, ptr %ficap_p, align 4
  store ptr %old_fi, ptr %fip, align 8
  ret i32 0
ret_fail:
  ret i32 0
}

; Borrow the image until the synchronous parallel hook has completed.
; API: Refine and displace an exclusively owned LmlPlyTriQuadMesh using UVs. The image is borrowed; mesh buffers may move.
define dso_local i32 @lml_mesh_displace_triquad_from_image_inplace(ptr %m, ptr %img, float %scale, float %uv_scale, float %edge_len) nounwind {
entry:
  %ctx = alloca %struct.DispCtx, align 8
  %no_mesh = icmp eq ptr %m, null
  br i1 %no_mesh, label %ret_fail, label %check
check:
  %uvp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 4
  %uv = load ptr, ptr %uvp, align 8
  %has_uv = icmp ne ptr %uv, null
  %valid = call i32 @lml_img_validate(ptr %img)
  %has_img = icmp ne i32 %valid, 0
  %ready = and i1 %has_uv, %has_img
  br i1 %ready, label %refine, label %ret_fail
refine:
  %rc = call i32 @lml_mesh_refine_triquad_inplace(ptr %m, float %edge_len)
  %ok = icmp ne i32 %rc, 0
  br i1 %ok, label %do_disp, label %ret_fail

do_disp:
  ; Parallel vertex displacement
  %c0 = getelementptr %struct.DispCtx, ptr %ctx, i64 0, i32 0
  %c1 = getelementptr %struct.DispCtx, ptr %ctx, i64 0, i32 1
  %c2 = getelementptr %struct.DispCtx, ptr %ctx, i64 0, i32 2
  %c3 = getelementptr %struct.DispCtx, ptr %ctx, i64 0, i32 3
  store ptr %m, ptr %c0, align 8
  store ptr %img, ptr %c1, align 8
  store float %scale, ptr %c2, align 4
  store float %uv_scale, ptr %c3, align 4
  %nvp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %m, i64 0, i32 0
  %nv = load i32, ptr %nvp, align 4
  %nv64 = sext i32 %nv to i64
  call void @lml_imgproc_parallel_for(i64 0, i64 %nv64, i64 64, ptr @displace_worker, ptr %ctx)

  ; Recompute smooth normals
  %cn2_ok = call i32 @lml_ply_triquad_compute_smooth_normals(ptr %m)
  ret i32 %cn2_ok
ret_fail:
  ret i32 0
}

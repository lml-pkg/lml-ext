; SPDX-License-Identifier: Apache-2.0 (see LICENSES/Apache-2.0.txt)
; Adapted and modified from pbrt-ports/ll/lib/core/shapes_ext.ll.
; pbrt is Copyright(c) 1998-2020 Matt Pharr, Wenzel Jakob, and Greg Humphreys.

%struct.LmlVec3d = type { double, double, double }
; LoopSubdiv edge table entry
%struct.SubdivEdge = type { i32, i32, i32, i32, i32 } ; 0:v0, 1:v1, 2:opp0, 3:opp1 (-1 if boundary), 4:mid_idx

declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare %struct.LmlVec3d @lml_vec3_make_f64(double, double, double) memory(none)
declare %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d, %struct.LmlVec3d) memory(none)
declare %struct.LmlVec3d @lml_vec3_sub_f64(%struct.LmlVec3d, %struct.LmlVec3d) memory(none)
declare %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d, double) memory(none)
declare %struct.LmlVec3d @lml_vec3_cross_compensated_f64(%struct.LmlVec3d, %struct.LmlVec3d) memory(none)
declare %struct.LmlVec3d @lml_vec3_normalize_f64(%struct.LmlVec3d) memory(none)
declare double @llvm.fabs.f64(double)
declare double @llvm.maxnum.f64(double, double)

; ============================================================================
; LoopSubdiv: Loop Subdivision Surface Refinement
; ============================================================================

; Edge identities are indices, independent of the vertex precision.
declare hidden i64 @lml_loop_ht_cap(i64) nounwind memory(none)
declare hidden i32 @lml_loop_find_or_add_edge(ptr, ptr, ptr, i64, i32, i32, i32) nounwind

; API: FP64: Borrow manifold triangle data (double Vec3d vertices) with ni indices, not faces. Inspect output pointers and counts, then free new vertex and index arrays with `lml_free`.
define dso_local void @lml_mesh_loop_subdivide_f64(ptr %verts_in, i32 %nv_in, ptr %idx_in, i32 %ni_in, i32 %levels, ptr %out_v_p, ptr %out_nv_p, ptr %out_i_p, ptr %out_ni_p) nounwind {
entry:
  %n_edges_a = alloca i32, align 4
  %nv_bad = icmp sle i32 %nv_in, 0
  %ni_bad = icmp slt i32 %ni_in, 3
  %nv_hi = icmp sgt i32 %nv_in, 134217728
  %ni_hi = icmp sgt i32 %ni_in, 268435456
  %vp_bad = icmp eq ptr %verts_in, null
  %ip_bad = icmp eq ptr %idx_in, null
  %b01 = or i1 %nv_bad, %ni_bad
  %b23 = or i1 %vp_bad, %ip_bad
  %b45 = or i1 %nv_hi, %ni_hi
  %b03 = or i1 %b01, %b23
  %bounds_bad = or i1 %b03, %b45
  %remainder = srem i32 %ni_in, 3
  %partial = icmp ne i32 %remainder, 0
  %negative = icmp slt i32 %levels, 0
  %format_bad = or i1 %partial, %negative
  %ov_null = icmp eq ptr %out_v_p, null
  %onv_null = icmp eq ptr %out_nv_p, null
  %oi_null = icmp eq ptr %out_i_p, null
  %oni_null = icmp eq ptr %out_ni_p, null
  %out_bad0 = or i1 %ov_null, %onv_null
  %out_bad1 = or i1 %oi_null, %oni_null
  %out_bad = or i1 %out_bad0, %out_bad1
  %in_bad0 = or i1 %bounds_bad, %format_bad
  %in_bad = or i1 %in_bad0, %out_bad
  br i1 %in_bad, label %ret_empty, label %chk_idx

chk_idx:
  ; Each level quadruples the index count. Even one triangle exceeds the
  ; limit after 14 levels; keep the shift defined for every input.
  %too_many = icmp uge i32 %levels, 14
  br i1 %too_many, label %ret_empty, label %project
project:
  %shift0 = shl i32 %levels, 1
  %shift = zext i32 %shift0 to i64
  %ni64 = zext i32 %ni_in to i64
  %last_ni = shl i64 %ni64, %shift
  %fits = icmp ule i64 %last_ni, 268435456
  br i1 %fits, label %ci_loop, label %ret_empty
ci_loop:
  %ci = phi i32 [ 0, %project ], [ %ci1, %ci_next ]
  %ci_done = icmp sge i32 %ci, %ni_in
  br i1 %ci_done, label %copy_in, label %ci_step
ci_step:
  %ci64 = sext i32 %ci to i64
  %cip = getelementptr i32, ptr %idx_in, i64 %ci64
  %civ = load i32, ptr %cip, align 4
  %ci_lo = icmp slt i32 %civ, 0
  %ci_hi = icmp sge i32 %civ, %nv_in
  %ci_oob = or i1 %ci_lo, %ci_hi
  br i1 %ci_oob, label %ret_empty, label %ci_next
ci_next:
  %ci1 = add i32 %ci, 1
  br label %ci_loop

ret_empty:
  %re_ov = icmp ne ptr %out_v_p, null
  br i1 %re_ov, label %re_st_ov, label %re_chk_onv
re_st_ov:
  store ptr null, ptr %out_v_p, align 8
  br label %re_chk_onv
re_chk_onv:
  %re_onv = icmp ne ptr %out_nv_p, null
  br i1 %re_onv, label %re_st_onv, label %re_chk_oi
re_st_onv:
  store i32 0, ptr %out_nv_p, align 4
  br label %re_chk_oi
re_chk_oi:
  %re_oi = icmp ne ptr %out_i_p, null
  br i1 %re_oi, label %re_st_oi, label %re_chk_oni
re_st_oi:
  store ptr null, ptr %out_i_p, align 8
  br label %re_chk_oni
re_chk_oni:
  %re_oni = icmp ne ptr %out_ni_p, null
  br i1 %re_oni, label %re_st_oni, label %re_done
re_st_oni:
  store i32 0, ptr %out_ni_p, align 4
  br label %re_done
re_done:
  ret void

copy_in:
  ; Copy initial buffers so we own them cleanly
  %nv0_64 = sext i32 %nv_in to i64
  %ni0_64 = sext i32 %ni_in to i64
  %vb0 = mul i64 %nv0_64, 24
  %ib0 = shl i64 %ni0_64, 2
  %v0 = call ptr @lml_alloc_zero(i64 %vb0)
  %i0 = call ptr @lml_alloc_zero(i64 %ib0)
  %v0_n = icmp eq ptr %v0, null
  %i0_n = icmp eq ptr %i0, null
  %ci_oom = or i1 %v0_n, %i0_n
  br i1 %ci_oom, label %fail_copy_in, label %copy_in_ok

fail_copy_in:
  call void @lml_free(ptr %v0)
  call void @lml_free(ptr %i0)
  br label %ret_empty

copy_in_ok:
  call void @llvm.memcpy.p0.p0.i64(ptr %v0, ptr %verts_in, i64 %vb0, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %i0, ptr %idx_in, i64 %ib0, i1 false)
  br label %lvl_loop

lvl_loop:
  %lv = phi i32 [ 0, %copy_in_ok ], [ %lv1, %lvl_next ]
  %cur_v = phi ptr [ %v0, %copy_in_ok ], [ %new_v, %lvl_next ]
  %cur_nv = phi i32 [ %nv_in, %copy_in_ok ], [ %new_nv, %lvl_next ]
  %cur_i = phi ptr [ %i0, %copy_in_ok ], [ %new_i, %lvl_next ]
  %cur_ni = phi i32 [ %ni_in, %copy_in_ok ], [ %new_ni, %lvl_next ]

  %ldone = icmp sge i32 %lv, %levels
  %ntri = sdiv i32 %cur_ni, 3
  %no_tri = icmp sle i32 %ntri, 0
  %stop_lv = or i1 %ldone, %no_tri
  br i1 %stop_lv, label %limit_check, label %subdiv_step

subdiv_step:
  %ntri64 = sext i32 %ntri to i64
  %cur_nv64 = sext i32 %cur_nv to i64
  %cur_ni64 = sext i32 %cur_ni to i64
  %next_ni64 = shl i64 %cur_ni64, 2
  %max_e = mul i64 %ntri64, 3
  %max_nv64 = add i64 %cur_nv64, %max_e
  %ov_ni = icmp sgt i64 %next_ni64, 268435456
  %ov_nv = icmp sgt i64 %max_nv64, 134217728
  %ov_sub = or i1 %ov_ni, %ov_nv
  br i1 %ov_sub, label %fail_cur, label %subdiv_alloc

subdiv_alloc:
  %ebytes = mul i64 %max_e, 20 ; 5*i32 = 20B per SubdivEdge
  %edges = call ptr @lml_alloc_zero(i64 %ebytes)
  %te_bytes = shl i64 %max_e, 2
  %tri_edges = call ptr @lml_alloc_zero(i64 %te_bytes) ; 3 edge IDs per tri
  %ht_cap = call i64 @lml_loop_ht_cap(i64 %max_e)
  %ht_mask = sub i64 %ht_cap, 1
  %ht_bytes = shl i64 %ht_cap, 2
  %ht = call ptr @lml_alloc_zero(i64 %ht_bytes)
  %e_n = icmp eq ptr %edges, null
  %te_n = icmp eq ptr %tri_edges, null
  %ht_n = icmp eq ptr %ht, null
  %ea0 = or i1 %e_n, %te_n
  %ea_oom = or i1 %ea0, %ht_n
  br i1 %ea_oom, label %fail_subdiv_alloc, label %subdiv_build_e

fail_subdiv_alloc:
  call void @lml_free(ptr %edges)
  call void @lml_free(ptr %tri_edges)
  call void @lml_free(ptr %ht)
  br label %fail_cur

subdiv_build_e:
  store i32 0, ptr %n_edges_a, align 4

  ; Build edge table from triangles in O(T) via hash table
  br label %e_loop
e_loop:
  %t = phi i32 [ 0, %subdiv_build_e ], [ %t1, %e_loop ]
  %t64 = sext i32 %t to i64
  %t3_64 = mul i64 %t64, 3
  %p_a = getelementptr i32, ptr %cur_i, i64 %t3_64
  %t3p1 = add i64 %t3_64, 1
  %t3p2 = add i64 %t3_64, 2
  %p_b = getelementptr i32, ptr %cur_i, i64 %t3p1
  %p_c = getelementptr i32, ptr %cur_i, i64 %t3p2
  %ia = load i32, ptr %p_a, align 4
  %ib = load i32, ptr %p_b, align 4
  %ic = load i32, ptr %p_c, align 4
  %e01 = call i32 @lml_loop_find_or_add_edge(ptr %edges, ptr %n_edges_a, ptr %ht, i64 %ht_mask, i32 %ia, i32 %ib, i32 %ic)
  %e12 = call i32 @lml_loop_find_or_add_edge(ptr %edges, ptr %n_edges_a, ptr %ht, i64 %ht_mask, i32 %ib, i32 %ic, i32 %ia)
  %e20 = call i32 @lml_loop_find_or_add_edge(ptr %edges, ptr %n_edges_a, ptr %ht, i64 %ht_mask, i32 %ic, i32 %ia, i32 %ib)
  %te0 = getelementptr i32, ptr %tri_edges, i64 %t3_64
  %te1 = getelementptr i32, ptr %tri_edges, i64 %t3p1
  %te2 = getelementptr i32, ptr %tri_edges, i64 %t3p2
  store i32 %e01, ptr %te0, align 4
  store i32 %e12, ptr %te1, align 4
  store i32 %e20, ptr %te2, align 4
  %t1 = add i32 %t, 1
  %tmore = icmp slt i32 %t1, %ntri
  br i1 %tmore, label %e_loop, label %alloc_next

alloc_next:
  call void @lml_free(ptr %ht)
  %n_edges = load i32, ptr %n_edges_a, align 4
  %ne64_c = sext i32 %n_edges to i64
  %nnv64 = add i64 %cur_nv64, %ne64_c
  %nni64 = shl i64 %cur_ni64, 2
  %new_nv = trunc i64 %nnv64 to i32
  %new_ni = trunc i64 %nni64 to i32
  %nvb = mul i64 %nnv64, 24
  %nib = shl i64 %nni64, 2
  %new_v = call ptr @lml_alloc_zero(i64 %nvb)
  %new_i = call ptr @lml_alloc_zero(i64 %nib)

  ; Accumulate neighbor sums & valences for even vertices
  %cnv64 = sext i32 %cur_nv to i64
  %sum_b = mul i64 %cnv64, 24
  %val_b = shl i64 %cnv64, 2
  %nb_sum = call ptr @lml_alloc_zero(i64 %sum_b)
  %nb_cnt = call ptr @lml_alloc_zero(i64 %val_b)
  %bd_sum = call ptr @lml_alloc_zero(i64 %sum_b)
  %bd_cnt = call ptr @lml_alloc_zero(i64 %val_b)

  %nv_n = icmp eq ptr %new_v, null
  %ni_n = icmp eq ptr %new_i, null
  %ns_n = icmp eq ptr %nb_sum, null
  %nc_n = icmp eq ptr %nb_cnt, null
  %bs_n = icmp eq ptr %bd_sum, null
  %bc_n = icmp eq ptr %bd_cnt, null
  %an01 = or i1 %nv_n, %ni_n
  %an23 = or i1 %ns_n, %nc_n
  %an45 = or i1 %bs_n, %bc_n
  %an03 = or i1 %an01, %an23
  %an_oom = or i1 %an03, %an45
  br i1 %an_oom, label %fail_alloc_next, label %odd_loop

fail_alloc_next:
  call void @lml_free(ptr %edges)
  call void @lml_free(ptr %tri_edges)
  call void @lml_free(ptr %new_v)
  call void @lml_free(ptr %new_i)
  call void @lml_free(ptr %nb_sum)
  call void @lml_free(ptr %nb_cnt)
  call void @lml_free(ptr %bd_sum)
  call void @lml_free(ptr %bd_cnt)
  br label %fail_cur

odd_loop:
  %ei = phi i32 [ 0, %alloc_next ], [ %ei1, %odd_next ]
  %edone = icmp sge i32 %ei, %n_edges
  br i1 %edone, label %smooth_even, label %odd_step

odd_step:
  %ei64 = sext i32 %ei to i64
  %ep = getelementptr %struct.SubdivEdge, ptr %edges, i64 %ei64
  %ef0 = getelementptr %struct.SubdivEdge, ptr %ep, i64 0, i32 0
  %ef1 = getelementptr %struct.SubdivEdge, ptr %ep, i64 0, i32 1
  %ef2 = getelementptr %struct.SubdivEdge, ptr %ep, i64 0, i32 2
  %ef3 = getelementptr %struct.SubdivEdge, ptr %ep, i64 0, i32 3
  %ef4 = getelementptr %struct.SubdivEdge, ptr %ep, i64 0, i32 4
  %ev0 = load i32, ptr %ef0, align 4
  %ev1 = load i32, ptr %ef1, align 4
  %o0 = load i32, ptr %ef2, align 4
  %o1 = load i32, ptr %ef3, align 4
  %mid_id = add i32 %cur_nv, %ei
  store i32 %mid_id, ptr %ef4, align 4

  %ev0_64 = sext i32 %ev0 to i64
  %ev1_64 = sext i32 %ev1 to i64
  %p_v0 = getelementptr %struct.LmlVec3d, ptr %cur_v, i64 %ev0_64
  %p_v1 = getelementptr %struct.LmlVec3d, ptr %cur_v, i64 %ev1_64
  %vv0 = load %struct.LmlVec3d, ptr %p_v0, align 8
  %vv1 = load %struct.LmlVec3d, ptr %p_v1, align 8

  ; Add to interior neighbor accumulators for ev0 and ev1
  %s0p = getelementptr %struct.LmlVec3d, ptr %nb_sum, i64 %ev0_64
  %c0p = getelementptr i32, ptr %nb_cnt, i64 %ev0_64
  %os0 = load %struct.LmlVec3d, ptr %s0p, align 8
  %ns0 = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %os0, %struct.LmlVec3d %vv1)
  store %struct.LmlVec3d %ns0, ptr %s0p, align 8
  %oc0 = load i32, ptr %c0p, align 4
  %nc0 = add i32 %oc0, 1
  store i32 %nc0, ptr %c0p, align 4

  %s1p = getelementptr %struct.LmlVec3d, ptr %nb_sum, i64 %ev1_64
  %c1p = getelementptr i32, ptr %nb_cnt, i64 %ev1_64
  %os1 = load %struct.LmlVec3d, ptr %s1p, align 8
  %ns1 = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %os1, %struct.LmlVec3d %vv0)
  store %struct.LmlVec3d %ns1, ptr %s1p, align 8
  %oc1 = load i32, ptr %c1p, align 4
  %nc1 = add i32 %oc1, 1
  store i32 %nc1, ptr %c1p, align 4

  %is_bd = icmp slt i32 %o1, 0
  br i1 %is_bd, label %odd_bd, label %odd_int

odd_bd:
  ; Boundary edge: odd = 0.5*(v0+v1), accumulate boundary neighbors
  %bs0p = getelementptr %struct.LmlVec3d, ptr %bd_sum, i64 %ev0_64
  %bc0p = getelementptr i32, ptr %bd_cnt, i64 %ev0_64
  %obs0 = load %struct.LmlVec3d, ptr %bs0p, align 8
  %nbs0 = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %obs0, %struct.LmlVec3d %vv1)
  store %struct.LmlVec3d %nbs0, ptr %bs0p, align 8
  %obc0 = load i32, ptr %bc0p, align 4
  %nbc0 = add i32 %obc0, 1
  store i32 %nbc0, ptr %bc0p, align 4

  %bs1p = getelementptr %struct.LmlVec3d, ptr %bd_sum, i64 %ev1_64
  %bc1p = getelementptr i32, ptr %bd_cnt, i64 %ev1_64
  %obs1 = load %struct.LmlVec3d, ptr %bs1p, align 8
  %nbs1 = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %obs1, %struct.LmlVec3d %vv0)
  store %struct.LmlVec3d %nbs1, ptr %bs1p, align 8
  %obc1 = load i32, ptr %bc1p, align 4
  %nbc1 = add i32 %obc1, 1
  store i32 %nbc1, ptr %bc1p, align 4

  %sum_b_e = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %vv0, %struct.LmlVec3d %vv1)
  %mp_b = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %sum_b_e, double 0.5)
  br label %odd_store

odd_int:
  ; Interior edge: 3/8*(v0+v1) + 1/8*(o0+o1)
  %o0_64 = sext i32 %o0 to i64
  %o1_64 = sext i32 %o1 to i64
  %po0 = getelementptr %struct.LmlVec3d, ptr %cur_v, i64 %o0_64
  %po1 = getelementptr %struct.LmlVec3d, ptr %cur_v, i64 %o1_64
  %vo0 = load %struct.LmlVec3d, ptr %po0, align 8
  %vo1 = load %struct.LmlVec3d, ptr %po1, align 8
  %sv = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %vv0, %struct.LmlVec3d %vv1)
  %so = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %vo0, %struct.LmlVec3d %vo1)
  %wv = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %sv, double 0.375)
  %wo = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %so, double 0.125)
  %mp_i = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %wv, %struct.LmlVec3d %wo)
  br label %odd_store

odd_store:
  %mp_v = phi %struct.LmlVec3d [ %mp_b, %odd_bd ], [ %mp_i, %odd_int ]
  %mid64 = sext i32 %mid_id to i64
  %mdp = getelementptr %struct.LmlVec3d, ptr %new_v, i64 %mid64
  store %struct.LmlVec3d %mp_v, ptr %mdp, align 8
  br label %odd_next

odd_next:
  %ei1 = add i32 %ei, 1
  br label %odd_loop

smooth_even:
  br label %ev_loop
ev_loop:
  %vi = phi i32 [ 0, %smooth_even ], [ %vi1, %ev_next ]
  %vdone = icmp sge i32 %vi, %cur_nv
  br i1 %vdone, label %split_tris, label %ev_step
ev_step:
  %vi64 = sext i32 %vi to i64
  %vp = getelementptr %struct.LmlVec3d, ptr %cur_v, i64 %vi64
  %v_orig = load %struct.LmlVec3d, ptr %vp, align 8
  %bcp = getelementptr i32, ptr %bd_cnt, i64 %vi64
  %bc = load i32, ptr %bcp, align 4
  %is_bv = icmp sge i32 %bc, 2
  br i1 %is_bv, label %ev_bd, label %ev_int

ev_bd:
  %bsp = getelementptr %struct.LmlVec3d, ptr %bd_sum, i64 %vi64
  %bs = load %struct.LmlVec3d, ptr %bsp, align 8
  %bcf = sitofp i32 %bc to double
  %bw = fdiv double 0.25, %bcf ; 0.125 for manifold bc==2, convex for non-manifold bc>2
  %v_b0 = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %v_orig, double 0.75)
  %v_b1 = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %bs, double %bw)
  %v_bf = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %v_b0, %struct.LmlVec3d %v_b1)
  br label %ev_store

ev_int:
  %ncp = getelementptr i32, ptr %nb_cnt, i64 %vi64
  %k = load i32, ptr %ncp, align 4
  %k_ok = icmp sgt i32 %k, 0
  br i1 %k_ok, label %ev_int_go, label %ev_keep
ev_keep:
  br label %ev_store
ev_int_go:
  %nsp = getelementptr %struct.LmlVec3d, ptr %nb_sum, i64 %vi64
  %ns_v = load %struct.LmlVec3d, ptr %nsp, align 8
  %is_k3 = icmp eq i32 %k, 3
  %kf = sitofp i32 %k to double
  %k8 = fmul double 8.0, %kf
  %beta_g = fdiv double 3.0, %k8
  %beta = select i1 %is_k3, double 0.1875, double %beta_g
  %kb = fmul double %kf, %beta
  %wself = fsub double 1.0, %kb
  %v_i0 = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %v_orig, double %wself)
  %v_i1 = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %ns_v, double %beta)
  %v_if = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %v_i0, %struct.LmlVec3d %v_i1)
  br label %ev_store

ev_store:
  %v_fin = phi %struct.LmlVec3d [ %v_bf, %ev_bd ], [ %v_orig, %ev_keep ], [ %v_if, %ev_int_go ]
  %nvp = getelementptr %struct.LmlVec3d, ptr %new_v, i64 %vi64
  store %struct.LmlVec3d %v_fin, ptr %nvp, align 8
  br label %ev_next
ev_next:
  %vi1 = add i32 %vi, 1
  br label %ev_loop

split_tris:
  br label %st_loop
st_loop:
  %st = phi i32 [ 0, %split_tris ], [ %st1, %st_loop ]
  %st64 = sext i32 %st to i64
  %s3_64 = mul i64 %st64, 3
  %s3p1 = add i64 %s3_64, 1
  %s3p2 = add i64 %s3_64, 2
  %pa = getelementptr i32, ptr %cur_i, i64 %s3_64
  %pb = getelementptr i32, ptr %cur_i, i64 %s3p1
  %pc = getelementptr i32, ptr %cur_i, i64 %s3p2
  %a = load i32, ptr %pa, align 4
  %b = load i32, ptr %pb, align 4
  %c = load i32, ptr %pc, align 4
  %pte0 = getelementptr i32, ptr %tri_edges, i64 %s3_64
  %pte1 = getelementptr i32, ptr %tri_edges, i64 %s3p1
  %pte2 = getelementptr i32, ptr %tri_edges, i64 %s3p2
  %eid0 = load i32, ptr %pte0, align 4
  %eid1 = load i32, ptr %pte1, align 4
  %eid2 = load i32, ptr %pte2, align 4
  %m0 = add i32 %cur_nv, %eid0
  %m1 = add i32 %cur_nv, %eid1
  %m2 = add i32 %cur_nv, %eid2

  %o12_64 = mul i64 %st64, 12
  %d0 = getelementptr i32, ptr %new_i, i64 %o12_64
  %d1 = getelementptr i32, ptr %d0, i64 1
  %d2 = getelementptr i32, ptr %d0, i64 2
  %d3 = getelementptr i32, ptr %d0, i64 3
  %d4 = getelementptr i32, ptr %d0, i64 4
  %d5 = getelementptr i32, ptr %d0, i64 5
  %d6 = getelementptr i32, ptr %d0, i64 6
  %d7 = getelementptr i32, ptr %d0, i64 7
  %d8 = getelementptr i32, ptr %d0, i64 8
  %d9 = getelementptr i32, ptr %d0, i64 9
  %d10 = getelementptr i32, ptr %d0, i64 10
  %d11 = getelementptr i32, ptr %d0, i64 11
  ; 4 sub-triangles: (a,m0,m2), (m0,b,m1), (m2,m1,c), (m0,m1,m2)
  store i32 %a, ptr %d0, align 4
  store i32 %m0, ptr %d1, align 4
  store i32 %m2, ptr %d2, align 4
  store i32 %m0, ptr %d3, align 4
  store i32 %b, ptr %d4, align 4
  store i32 %m1, ptr %d5, align 4
  store i32 %m2, ptr %d6, align 4
  store i32 %m1, ptr %d7, align 4
  store i32 %c, ptr %d8, align 4
  store i32 %m0, ptr %d9, align 4
  store i32 %m1, ptr %d10, align 4
  store i32 %m2, ptr %d11, align 4

  %st1 = add i32 %st, 1
  %stmore = icmp slt i32 %st1, %ntri
  br i1 %stmore, label %st_loop, label %lvl_next

lvl_next:
  call void @lml_free(ptr %edges)
  call void @lml_free(ptr %tri_edges)
  call void @lml_free(ptr %nb_sum)
  call void @lml_free(ptr %nb_cnt)
  call void @lml_free(ptr %bd_sum)
  call void @lml_free(ptr %bd_cnt)
  call void @lml_free(ptr %cur_v)
  call void @lml_free(ptr %cur_i)
  %lv1 = add i32 %lv, 1
  br label %lvl_loop

limit_check:
  br i1 %no_tri, label %finish, label %limit_pass

limit_pass:
  ; Push final subdivided vertices onto Loop limit surface (matches pbrt-v4 LoopSubdivide):
  ;   boundary: pLimit = 0.6*v + (0.4/bc)*bd_sum  (0.2 per neighbor for manifold bc==2)
  ;   interior: k==3 -> 0.4*v + 0.2*nb_sum; k!=3 -> 0.5*v + (1/(2*k))*nb_sum
  %l_ntri64 = sext i32 %ntri to i64
  %l_max_e = mul i64 %l_ntri64, 3
  %l_ebytes = mul i64 %l_max_e, 20
  %l_edges = call ptr @lml_alloc_zero(i64 %l_ebytes)
  %l_ht_cap = call i64 @lml_loop_ht_cap(i64 %l_max_e)
  %l_ht_mask = sub i64 %l_ht_cap, 1
  %l_ht_bytes = shl i64 %l_ht_cap, 2
  %l_ht = call ptr @lml_alloc_zero(i64 %l_ht_bytes)
  %l_nv64 = sext i32 %cur_nv to i64
  %l_sum_b = mul i64 %l_nv64, 24
  %l_val_b = shl i64 %l_nv64, 2
  %l_nb_sum = call ptr @lml_alloc_zero(i64 %l_sum_b)
  %l_nb_cnt = call ptr @lml_alloc_zero(i64 %l_val_b)
  %l_bd_sum = call ptr @lml_alloc_zero(i64 %l_sum_b)
  %l_bd_cnt = call ptr @lml_alloc_zero(i64 %l_val_b)
  %lim_v = call ptr @lml_alloc_zero(i64 %l_sum_b)
  %le_n = icmp eq ptr %l_edges, null
  %lht_n = icmp eq ptr %l_ht, null
  %lns_n = icmp eq ptr %l_nb_sum, null
  %lnc_n = icmp eq ptr %l_nb_cnt, null
  %lbs_n = icmp eq ptr %l_bd_sum, null
  %lbc_n = icmp eq ptr %l_bd_cnt, null
  %lv_n = icmp eq ptr %lim_v, null
  %la01 = or i1 %le_n, %lht_n
  %la23 = or i1 %lns_n, %lnc_n
  %la45 = or i1 %lbs_n, %lbc_n
  %la03 = or i1 %la01, %la23
  %la46 = or i1 %la45, %lv_n
  %la_oom = or i1 %la03, %la46
  br i1 %la_oom, label %fail_limit, label %limit_go

fail_limit:
  call void @lml_free(ptr %l_edges)
  call void @lml_free(ptr %l_ht)
  call void @lml_free(ptr %l_nb_sum)
  call void @lml_free(ptr %l_nb_cnt)
  call void @lml_free(ptr %l_bd_sum)
  call void @lml_free(ptr %l_bd_cnt)
  call void @lml_free(ptr %lim_v)
  br label %fail_cur

fail_cur:
  call void @lml_free(ptr %cur_v)
  call void @lml_free(ptr %cur_i)
  br label %ret_empty

limit_go:
  store i32 0, ptr %n_edges_a, align 4
  br label %le_loop

le_loop:
  %lt = phi i32 [ 0, %limit_go ], [ %lt1, %le_loop ]
  %lt64 = sext i32 %lt to i64
  %lt3_64 = mul i64 %lt64, 3
  %lpa = getelementptr i32, ptr %cur_i, i64 %lt3_64
  %lt3p1 = add i64 %lt3_64, 1
  %lt3p2 = add i64 %lt3_64, 2
  %lpb = getelementptr i32, ptr %cur_i, i64 %lt3p1
  %lpc = getelementptr i32, ptr %cur_i, i64 %lt3p2
  %lia = load i32, ptr %lpa, align 4
  %lib = load i32, ptr %lpb, align 4
  %lic = load i32, ptr %lpc, align 4
  %le0 = call i32 @lml_loop_find_or_add_edge(ptr %l_edges, ptr %n_edges_a, ptr %l_ht, i64 %l_ht_mask, i32 %lia, i32 %lib, i32 %lic)
  %le1 = call i32 @lml_loop_find_or_add_edge(ptr %l_edges, ptr %n_edges_a, ptr %l_ht, i64 %l_ht_mask, i32 %lib, i32 %lic, i32 %lia)
  %le2 = call i32 @lml_loop_find_or_add_edge(ptr %l_edges, ptr %n_edges_a, ptr %l_ht, i64 %l_ht_mask, i32 %lic, i32 %lia, i32 %lib)
  %lt1 = add i32 %lt, 1
  %ltmore = icmp slt i32 %lt1, %ntri
  br i1 %ltmore, label %le_loop, label %la_init

la_init:
  call void @lml_free(ptr %l_ht)
  %l_ne = load i32, ptr %n_edges_a, align 4
  br label %la_loop
la_loop:
  %lei = phi i32 [ 0, %la_init ], [ %lei1, %la_next ]
  %ledone = icmp sge i32 %lei, %l_ne
  br i1 %ledone, label %lv_loop, label %la_step
la_step:
  %lei64 = sext i32 %lei to i64
  %lep = getelementptr %struct.SubdivEdge, ptr %l_edges, i64 %lei64
  %lef0 = getelementptr %struct.SubdivEdge, ptr %lep, i64 0, i32 0
  %lef1 = getelementptr %struct.SubdivEdge, ptr %lep, i64 0, i32 1
  %lef3 = getelementptr %struct.SubdivEdge, ptr %lep, i64 0, i32 3
  %lev0 = load i32, ptr %lef0, align 4
  %lev1 = load i32, ptr %lef1, align 4
  %lo1 = load i32, ptr %lef3, align 4
  %lev0_64 = sext i32 %lev0 to i64
  %lev1_64 = sext i32 %lev1 to i64
  %lpv0 = getelementptr %struct.LmlVec3d, ptr %cur_v, i64 %lev0_64
  %lpv1 = getelementptr %struct.LmlVec3d, ptr %cur_v, i64 %lev1_64
  %lvv0 = load %struct.LmlVec3d, ptr %lpv0, align 8
  %lvv1 = load %struct.LmlVec3d, ptr %lpv1, align 8

  %ls0p = getelementptr %struct.LmlVec3d, ptr %l_nb_sum, i64 %lev0_64
  %lc0p = getelementptr i32, ptr %l_nb_cnt, i64 %lev0_64
  %los0 = load %struct.LmlVec3d, ptr %ls0p, align 8
  %lns0 = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %los0, %struct.LmlVec3d %lvv1)
  store %struct.LmlVec3d %lns0, ptr %ls0p, align 8
  %loc0 = load i32, ptr %lc0p, align 4
  %lnc0 = add i32 %loc0, 1
  store i32 %lnc0, ptr %lc0p, align 4

  %ls1p = getelementptr %struct.LmlVec3d, ptr %l_nb_sum, i64 %lev1_64
  %lc1p = getelementptr i32, ptr %l_nb_cnt, i64 %lev1_64
  %los1 = load %struct.LmlVec3d, ptr %ls1p, align 8
  %lns1 = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %los1, %struct.LmlVec3d %lvv0)
  store %struct.LmlVec3d %lns1, ptr %ls1p, align 8
  %loc1 = load i32, ptr %lc1p, align 4
  %lnc1 = add i32 %loc1, 1
  store i32 %lnc1, ptr %lc1p, align 4

  %lis_bd = icmp slt i32 %lo1, 0
  br i1 %lis_bd, label %la_bd, label %la_next
la_bd:
  %lbs0p = getelementptr %struct.LmlVec3d, ptr %l_bd_sum, i64 %lev0_64
  %lbc0p = getelementptr i32, ptr %l_bd_cnt, i64 %lev0_64
  %lobs0 = load %struct.LmlVec3d, ptr %lbs0p, align 8
  %lnbs0 = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %lobs0, %struct.LmlVec3d %lvv1)
  store %struct.LmlVec3d %lnbs0, ptr %lbs0p, align 8
  %lobc0 = load i32, ptr %lbc0p, align 4
  %lnbc0 = add i32 %lobc0, 1
  store i32 %lnbc0, ptr %lbc0p, align 4

  %lbs1p = getelementptr %struct.LmlVec3d, ptr %l_bd_sum, i64 %lev1_64
  %lbc1p = getelementptr i32, ptr %l_bd_cnt, i64 %lev1_64
  %lobs1 = load %struct.LmlVec3d, ptr %lbs1p, align 8
  %lnbs1 = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %lobs1, %struct.LmlVec3d %lvv0)
  store %struct.LmlVec3d %lnbs1, ptr %lbs1p, align 8
  %lobc1 = load i32, ptr %lbc1p, align 4
  %lnbc1 = add i32 %lobc1, 1
  store i32 %lnbc1, ptr %lbc1p, align 4
  br label %la_next
la_next:
  %lei1 = add i32 %lei, 1
  br label %la_loop

lv_loop:
  %lvi = phi i32 [ 0, %la_loop ], [ %lvi1, %lv_next ]
  %lvdone = icmp sge i32 %lvi, %cur_nv
  br i1 %lvdone, label %limit_done, label %lv_step
lv_step:
  %lvi64 = sext i32 %lvi to i64
  %lvp = getelementptr %struct.LmlVec3d, ptr %cur_v, i64 %lvi64
  %lv_orig = load %struct.LmlVec3d, ptr %lvp, align 8
  %lbcp = getelementptr i32, ptr %l_bd_cnt, i64 %lvi64
  %lbc = load i32, ptr %lbcp, align 4
  %lis_bv = icmp sge i32 %lbc, 2
  br i1 %lis_bv, label %lv_bd, label %lv_int
lv_bd:
  %lbsp = getelementptr %struct.LmlVec3d, ptr %l_bd_sum, i64 %lvi64
  %lbs = load %struct.LmlVec3d, ptr %lbsp, align 8
  %lbcf = sitofp i32 %lbc to double
  %lbw = fdiv double f0x3FD999999999999A, %lbcf ; 0.4 / bc -> 0.2 for bc==2
  %lv_b0 = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %lv_orig, double f0x3FE3333333333333) ; 0.6
  %lv_b1 = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %lbs, double %lbw)
  %lv_bf = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %lv_b0, %struct.LmlVec3d %lv_b1)
  br label %lv_store
lv_int:
  %lncp = getelementptr i32, ptr %l_nb_cnt, i64 %lvi64
  %lk = load i32, ptr %lncp, align 4
  %lk_ok = icmp sgt i32 %lk, 0
  br i1 %lk_ok, label %lv_int_go, label %lv_keep
lv_keep:
  br label %lv_store
lv_int_go:
  %lnsp = getelementptr %struct.LmlVec3d, ptr %l_nb_sum, i64 %lvi64
  %lns = load %struct.LmlVec3d, ptr %lnsp, align 8
  %lis_k3 = icmp eq i32 %lk, 3
  %lkf = sitofp i32 %lk to double
  %lk2 = fmul double 2.0, %lkf
  %lgam_g = fdiv double 1.0, %lk2
  %lgam = select i1 %lis_k3, double f0x3FC999999999999A, double %lgam_g ; 0.2 or 1/(2k)
  %lwself = select i1 %lis_k3, double f0x3FD999999999999A, double 0.5 ; 0.4 or 0.5
  %lv_i0 = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %lv_orig, double %lwself)
  %lv_i1 = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %lns, double %lgam)
  %lv_if = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %lv_i0, %struct.LmlVec3d %lv_i1)
  br label %lv_store
lv_store:
  %lv_fin = phi %struct.LmlVec3d [ %lv_bf, %lv_bd ], [ %lv_orig, %lv_keep ], [ %lv_if, %lv_int_go ]
  %loutp = getelementptr %struct.LmlVec3d, ptr %lim_v, i64 %lvi64
  store %struct.LmlVec3d %lv_fin, ptr %loutp, align 8
  br label %lv_next
lv_next:
  %lvi1 = add i32 %lvi, 1
  br label %lv_loop

limit_done:
  call void @lml_free(ptr %l_edges)
  call void @lml_free(ptr %l_nb_sum)
  call void @lml_free(ptr %l_nb_cnt)
  call void @lml_free(ptr %l_bd_sum)
  call void @lml_free(ptr %l_bd_cnt)
  call void @lml_free(ptr %cur_v)
  br label %finish

finish:
  %out_v = phi ptr [ %cur_v, %limit_check ], [ %lim_v, %limit_done ]
  store ptr %out_v, ptr %out_v_p, align 8
  store i32 %cur_nv, ptr %out_nv_p, align 4
  store ptr %cur_i, ptr %out_i_p, align 8
  store i32 %cur_ni, ptr %out_ni_p, align 4
  ret void
}

; Compute smooth area-weighted vertex normals for a triangle mesh (caller owns buffer)
; API: FP64: Compute packed double normals from borrowed double positions and triangle indices; ni counts indices. Check null and free results with `lml_free`.
define dso_local ptr @lml_mesh_smooth_normals_alloc_f64(ptr %verts, i32 %nv, ptr %idx, i32 %ni) nounwind {
entry:
  %p = call ptr @lml_mesh_normals(ptr %verts, i32 %nv, ptr %idx, i32 %ni, i1 true)
  ret ptr %p
}

declare double @lml_ldexp(double, i32) memory(none)

; Only FP64 inputs need an exponent alongside the area accumulator.
; An edge is vector * 2^exponent. Independent positive powers of two
; preserve the direction of its cross product with the other edge.
%MeshEdge = type { %struct.LmlVec3d, i32 }

define internal double @max_component(%struct.LmlVec3d %v) nounwind memory(none) {
entry:
  %x = extractvalue %struct.LmlVec3d %v, 0
  %y = extractvalue %struct.LmlVec3d %v, 1
  %z = extractvalue %struct.LmlVec3d %v, 2
  %ax = call double @llvm.fabs.f64(double %x)
  %ay = call double @llvm.fabs.f64(double %y)
  %az = call double @llvm.fabs.f64(double %z)
  %xy = call double @llvm.maxnum.f64(double %ax, double %ay)
  %max = call double @llvm.maxnum.f64(double %xy, double %az)
  ret double %max
}

define internal %MeshEdge @mesh_edge(%struct.LmlVec3d %a, %struct.LmlVec3d %b) nounwind memory(none) {
entry:
  %diff = call %struct.LmlVec3d @lml_vec3_sub_f64(%struct.LmlVec3d %a, %struct.LmlVec3d %b)
  %peak = call double @max_component(%struct.LmlVec3d %diff)
  %huge = fcmp oeq double %peak, +inf
  br i1 %huge, label %halve, label %range
halve:
  ; Even the difference of two finite positions can overflow.
  %ha = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %a, double 0.5)
  %hb = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %b, double 0.5)
  %half = call %struct.LmlVec3d @lml_vec3_sub_f64(%struct.LmlVec3d %ha, %struct.LmlVec3d %hb)
  %hm = call double @max_component(%struct.LmlVec3d %half)
  br label %scale
range:
  ; Leave ordinary geometry and its addition order alone.
  %small = fcmp olt double %peak, f0x26F0000000000000
  %big = fcmp ogt double %peak, f0x58F0000000000000
  %outside = or i1 %small, %big
  br i1 %outside, label %scale, label %plain
plain:
  %direct = insertvalue %MeshEdge zeroinitializer, %struct.LmlVec3d %diff, 0
  ret %MeshEdge %direct
scale:
  %v = phi %struct.LmlVec3d [ %diff, %range ], [ %half, %halve ]
  %max = phi double [ %peak, %range ], [ %hm, %halve ]
  %bias = phi i32 [ 1023, %range ], [ 1022, %halve ]
  %safe = call double @llvm.maxnum.f64(double %max, double f0x0010000000000000)
  %bits = bitcast double %safe to i64
  %power = and i64 %bits, 9218868437227405312
  %unit = bitcast i64 %power to double
  %factor = fdiv double 1.0, %unit
  %rescaled = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %v, double %factor)
  %exp64 = lshr i64 %power, 52
  %biased = trunc i64 %exp64 to i32
  %exp = sub i32 %biased, %bias
  %t = insertvalue %MeshEdge poison, %struct.LmlVec3d %rescaled, 0
  %r = insertvalue %MeshEdge %t, i32 %exp, 1
  ret %MeshEdge %r
}

; Add areas at a common exponent local to this vertex. A tiny component
; must not disappear merely because a disconnected face is very large.
define internal void @add_normal(ptr captures(none) %norms, ptr captures(none) %powers, i64 %i, %struct.LmlVec3d %face, i32 %exponent) nounwind memory(argmem: readwrite) {
entry:
  %dst = getelementptr %struct.LmlVec3d, ptr %norms, i64 %i
  %old = load %struct.LmlVec3d, ptr %dst, align 8
  %ep = getelementptr i32, ptr %powers, i64 %i
  %prev = load i32, ptr %ep, align 4
  %same = icmp eq i32 %exponent, %prev
  br i1 %same, label %sum, label %adjust
adjust:
  %m = call double @max_component(%struct.LmlVec3d %face)
  %zero = fcmp oeq double %m, 0.0
  br i1 %zero, label %done, label %align
align:
  %om = call double @max_component(%struct.LmlVec3d %old)
  %empty = fcmp oeq double %om, 0.0
  %larger = icmp sgt i32 %exponent, %prev
  %replace = or i1 %empty, %larger
  %base = select i1 %replace, %struct.LmlVec3d %face, %struct.LmlVec3d %old
  %other = select i1 %replace, %struct.LmlVec3d %old, %struct.LmlVec3d %face
  %high = select i1 %replace, i32 %exponent, i32 %prev
  %low = select i1 %replace, i32 %prev, i32 %exponent
  store i32 %high, ptr %ep, align 4
  %shift = sub i32 %low, %high
  %x = extractvalue %struct.LmlVec3d %other, 0
  %y = extractvalue %struct.LmlVec3d %other, 1
  %z = extractvalue %struct.LmlVec3d %other, 2
  %sx = call double @lml_ldexp(double %x, i32 %shift)
  %sy = call double @lml_ldexp(double %y, i32 %shift)
  %sz = call double @lml_ldexp(double %z, i32 %shift)
  %scaled = call %struct.LmlVec3d @lml_vec3_make_f64(double %sx, double %sy, double %sz)
  br label %sum
sum:
  %a = phi %struct.LmlVec3d [ %old, %entry ], [ %base, %align ]
  %b = phi %struct.LmlVec3d [ %face, %entry ], [ %scaled, %align ]
  %next = call %struct.LmlVec3d @lml_vec3_add_f64(%struct.LmlVec3d %a, %struct.LmlVec3d %b)
  store %struct.LmlVec3d %next, ptr %dst, align 8
  br label %done
done:
  ret void
}

; Every finite binary32 position difference, cross product and area sum
; fits in binary64. No exponent bookkeeping is needed on this path.
define internal <3 x double> @mesh_position32(ptr captures(none) %verts, i64 %i) nounwind memory(argmem: read) alwaysinline {
entry:
  %base = mul i64 %i, 3
  %q = getelementptr float, ptr %verts, i64 %base
  %xyz = load <3 x float>, ptr %q, align 4
  %coords = fpext <3 x float> %xyz to <3 x double>
  ret <3 x double> %coords
}

define internal void @accumulate32(ptr captures(none) %norms, i64 %i, <3 x double> %face) nounwind memory(argmem: readwrite) alwaysinline {
entry:
  %p = getelementptr %struct.LmlVec3d, ptr %norms, i64 %i
  %old = load <3 x double>, ptr %p, align 8
  %sum = fadd <3 x double> %old, %face
  store <3 x double> %sum, ptr %p, align 8
  ret void
}

; Accumulate unnormalized cross products in FP64 for both storage formats.
define hidden ptr @lml_mesh_normals(ptr captures(address_is_null) %verts, i32 %nv, ptr captures(address_is_null) %idx, i32 %ni, i1 %wide) nounwind {
entry:
  %nv_bad = icmp sle i32 %nv, 0
  %vp_bad = icmp eq ptr %verts, null
  %bad = or i1 %nv_bad, %vp_bad
  br i1 %bad, label %ret_null, label %alloc
ret_null:
  ret ptr null
alloc:
  %nv64 = sext i32 %nv to i64
  %nb = mul i64 %nv64, 24
  %norms = call ptr @lml_alloc_zero(i64 %nb)
  %norms_n = icmp eq ptr %norms, null
  br i1 %norms_n, label %ret_null, label %choose
choose:
  ; FP64: the result doubles as the accumulator; scratch holds exponents.
  ; FP32: the accumulator is scratch; only the packed float output escapes.
  %stride = select i1 %wide, i64 4, i64 12
  %bytes = mul i64 %nv64, %stride
  %aux = call ptr @lml_alloc_zero(i64 %bytes)
  %failed = icmp eq ptr %aux, null
  br i1 %failed, label %release, label %alloc_ok
alloc_ok:
  %out = select i1 %wide, ptr %norms, ptr %aux
  %scratch = select i1 %wide, ptr %aux, ptr %norms
  %ip_bad = icmp eq ptr %idx, null
  %ntri = sdiv i32 %ni, 3
  %no_t = icmp sle i32 %ntri, 0
  %skip_t = or i1 %ip_bad, %no_t
  br i1 %skip_t, label %norm_loop, label %tri_loop

tri_loop:
  %t = phi i32 [ 0, %alloc_ok ], [ %t1, %tri_next ]
  %t64_n = sext i32 %t to i64
  %t3_64 = mul i64 %t64_n, 3
  %pa = getelementptr i32, ptr %idx, i64 %t3_64
  %pb = getelementptr i32, ptr %pa, i64 1
  %pc = getelementptr i32, ptr %pa, i64 2
  %ia = load i32, ptr %pa, align 4
  %ib = load i32, ptr %pb, align 4
  %ic = load i32, ptr %pc, align 4
  %a0 = icmp sge i32 %ia, 0
  %a1 = icmp slt i32 %ia, %nv
  %b0 = icmp sge i32 %ib, 0
  %b1 = icmp slt i32 %ib, %nv
  %c0 = icmp sge i32 %ic, 0
  %c1 = icmp slt i32 %ic, %nv
  %ab0 = and i1 %a0, %a1
  %ab1 = and i1 %b0, %b1
  %ab2 = and i1 %c0, %c1
  %ab01 = and i1 %ab0, %ab1
  %ok_tri = and i1 %ab01, %ab2
  br i1 %ok_tri, label %tri_acc, label %tri_next
tri_acc:
  %ia64 = sext i32 %ia to i64
  %ib64 = sext i32 %ib to i64
  %ic64 = sext i32 %ic to i64
  br i1 %wide, label %double_face, label %float_face
float_face:
  %af = call <3 x double> @mesh_position32(ptr %verts, i64 %ia64)
  %bf = call <3 x double> @mesh_position32(ptr %verts, i64 %ib64)
  %cf = call <3 x double> @mesh_position32(ptr %verts, i64 %ic64)
  %u1 = fsub <3 x double> %bf, %af
  %u2 = fsub <3 x double> %cf, %af
  %v1 = shufflevector <3 x double> %u1, <3 x double> poison, <3 x i32> <i32 1, i32 2, i32 0>
  %v2 = shufflevector <3 x double> %u2, <3 x double> poison, <3 x i32> <i32 1, i32 2, i32 0>
  %lhs = fmul <3 x double> %u1, %v2
  %rhs = fmul <3 x double> %v1, %u2
  %face_zxy = fsub <3 x double> %lhs, %rhs
  %face = shufflevector <3 x double> %face_zxy, <3 x double> poison, <3 x i32> <i32 1, i32 2, i32 0>
  call void @accumulate32(ptr %norms, i64 %ia64, <3 x double> %face)
  call void @accumulate32(ptr %norms, i64 %ib64, <3 x double> %face)
  call void @accumulate32(ptr %norms, i64 %ic64, <3 x double> %face)
  br label %tri_next
double_face:
  %pa64 = getelementptr %struct.LmlVec3d, ptr %verts, i64 %ia64
  %pb64 = getelementptr %struct.LmlVec3d, ptr %verts, i64 %ib64
  %pc64 = getelementptr %struct.LmlVec3d, ptr %verts, i64 %ic64
  %va = load %struct.LmlVec3d, ptr %pa64, align 8
  %vb = load %struct.LmlVec3d, ptr %pb64, align 8
  %vc = load %struct.LmlVec3d, ptr %pc64, align 8
  %ab = call %MeshEdge @mesh_edge(%struct.LmlVec3d %vb, %struct.LmlVec3d %va)
  %ac = call %MeshEdge @mesh_edge(%struct.LmlVec3d %vc, %struct.LmlVec3d %va)
  %e1 = extractvalue %MeshEdge %ab, 0
  %e2 = extractvalue %MeshEdge %ac, 0
  %ex1 = extractvalue %MeshEdge %ab, 1
  %ex2 = extractvalue %MeshEdge %ac, 1
  %exp = add i32 %ex1, %ex2
  %fn = call %struct.LmlVec3d @lml_vec3_cross_compensated_f64(%struct.LmlVec3d %e1, %struct.LmlVec3d %e2)
  call void @add_normal(ptr %norms, ptr %aux, i64 %ia64, %struct.LmlVec3d %fn, i32 %exp)
  call void @add_normal(ptr %norms, ptr %aux, i64 %ib64, %struct.LmlVec3d %fn, i32 %exp)
  call void @add_normal(ptr %norms, ptr %aux, i64 %ic64, %struct.LmlVec3d %fn, i32 %exp)
  br label %tri_next
tri_next:
  %t1 = add i32 %t, 1
  %tmore = icmp slt i32 %t1, %ntri
  br i1 %tmore, label %tri_loop, label %norm_loop

norm_loop:
  %vi = phi i32 [ 0, %alloc_ok ], [ 0, %tri_next ], [ %vi1, %norm_next ]
  %vdone = icmp sge i32 %vi, %nv
  br i1 %vdone, label %ret_ok, label %norm_step
norm_step:
  %vi64 = sext i32 %vi to i64
  %np = getelementptr %struct.LmlVec3d, ptr %norms, i64 %vi64
  %n_raw = load %struct.LmlVec3d, ptr %np, align 8
  %u = call %struct.LmlVec3d @lml_vec3_normalize_f64(%struct.LmlVec3d %n_raw)
  %x = extractvalue %struct.LmlVec3d %u, 0
  %y = extractvalue %struct.LmlVec3d %u, 1
  %z = extractvalue %struct.LmlVec3d %u, 2
  %zx = fcmp oeq double %x, 0.0
  %zy = fcmp oeq double %y, 0.0
  %zz = fcmp oeq double %z, 0.0
  %zxy = and i1 %zx, %zy
  %degenerate = and i1 %zxy, %zz
  %nz = select i1 %degenerate, double 1.0, double %z
  br i1 %wide, label %store64, label %store32
store64:
  %unit = insertvalue %struct.LmlVec3d %u, double %nz, 2
  store %struct.LmlVec3d %unit, ptr %np, align 8
  br label %norm_next
store32:
  %vx = insertelement <3 x double> poison, double %x, i32 0
  %vxy = insertelement <3 x double> %vx, double %y, i32 1
  %xyz = insertelement <3 x double> %vxy, double %nz, i32 2
  %nf = fptrunc <3 x double> %xyz to <3 x float>
  %offset = mul i64 %vi64, 3
  %dp = getelementptr float, ptr %out, i64 %offset
  store <3 x float> %nf, ptr %dp, align 4
  br label %norm_next
norm_next:
  %vi1 = add i32 %vi, 1
  br label %norm_loop
ret_ok:
  call void @lml_free(ptr %scratch)
  ret ptr %out
release:
  call void @lml_free(ptr %norms)
  ret ptr null
}

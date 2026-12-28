; lml-ext/linalg (matrix.ll) -- Portable Zero-CRT Mat3 (3x3 row-major),
; SIMD Mat4 ([4 x <4 x float>], 64B align 16), and Transform ({ Mat4 m, Mat4 mInv }).

%struct.LmlVec3f = type { float, float, float }
%struct.LmlBounds3f = type { %struct.LmlVec3f, %struct.LmlVec3f }
%struct.LmlMat3 = type { [9 x float] }
%struct.LmlMat4 = type { [4 x <4 x float>] }
%struct.LmlTransform = type { %struct.LmlMat4, %struct.LmlMat4 }

declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare double @llvm.maxnum.f64(double, double)
declare double @llvm.fabs.f64(double)
declare float @llvm.fmuladd.f32(float, float, float)
declare <4 x float> @llvm.fmuladd.v4f32(<4 x float>, <4 x float>, <4 x float>)
declare void @lml_sincosf(float, ptr captures(none), ptr captures(none))
declare float @lml_tanf(float) memory(none)
declare %struct.LmlVec3f @lml_vec3_make(float, float, float)
declare %struct.LmlVec3f @lml_vec3_scale(%struct.LmlVec3f, float) memory(none)
declare %struct.LmlVec3f @lml_vec3_sub(%struct.LmlVec3f, %struct.LmlVec3f)
declare %struct.LmlVec3f @lml_vec3_cross(%struct.LmlVec3f, %struct.LmlVec3f)
declare float @lml_vec3_len_sq(%struct.LmlVec3f) memory(none)
declare %struct.LmlVec3f @lml_vec3_normalize_f32(%struct.LmlVec3f) memory(none)
declare %struct.LmlVec3f @lml_vec3_cross_compensated(%struct.LmlVec3f, %struct.LmlVec3f) memory(none)
declare %struct.LmlVec3f @lml_vec3_normalize(%struct.LmlVec3f)
declare %struct.LmlBounds3f @lml_bounds3_empty()
declare %struct.LmlBounds3f @lml_bounds3_union_pt(%struct.LmlBounds3f, %struct.LmlVec3f)

; ============================================================================
; LmlMat3 (3x3 row-major)
; ============================================================================

; API: Write the 3×3 identity to caller-owned row-major float storage.
define dso_local void @lml_mat3_identity(ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  store [9 x float] [float 1.0, float 0.0, float 0.0, float 0.0, float 1.0, float 0.0, float 0.0, float 0.0, float 1.0], ptr %out, align 4
  ret void
}

; API: Multiply row-major 3×3 matrices in argument order using default arithmetic. Supply separate output storage.
define dso_local void @lml_mat3_mul(ptr captures(none) %a, ptr captures(none) %b, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %tmp = alloca [9 x float], align 4
  br label %row_loop
row_loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %row_next ]
  %i3 = mul i64 %i, 3
  %a0p = getelementptr float, ptr %a, i64 %i3
  %i3_1 = add i64 %i3, 1
  %a1p = getelementptr float, ptr %a, i64 %i3_1
  %i3_2 = add i64 %i3, 2
  %a2p = getelementptr float, ptr %a, i64 %i3_2
  %a0 = load float, ptr %a0p, align 4
  %a1 = load float, ptr %a1p, align 4
  %a2 = load float, ptr %a2p, align 4
  br label %col_loop
col_loop:
  %j = phi i64 [ 0, %row_loop ], [ %j1, %col_loop ]
  %b0p = getelementptr float, ptr %b, i64 %j
  %j3 = add i64 %j, 3
  %b1p = getelementptr float, ptr %b, i64 %j3
  %j6 = add i64 %j, 6
  %b2p = getelementptr float, ptr %b, i64 %j6
  %b0 = load float, ptr %b0p, align 4
  %b1 = load float, ptr %b1p, align 4
  %b2 = load float, ptr %b2p, align 4
  %s0 = fmul float %a0, %b0
  %s1 = call float @llvm.fmuladd.f32(float %a1, float %b1, float %s0)
  %s2 = call float @llvm.fmuladd.f32(float %a2, float %b2, float %s1)
  %oidx = add i64 %i3, %j
  %op = getelementptr [9 x float], ptr %tmp, i64 0, i64 %oidx
  store float %s2, ptr %op, align 4
  %j1 = add i64 %j, 1
  %cmore = icmp ult i64 %j1, 3
  br i1 %cmore, label %col_loop, label %row_next
row_next:
  %i1 = add i64 %i, 1
  %rmore = icmp ult i64 %i1, 3
  br i1 %rmore, label %row_loop, label %copy_out
copy_out:
  %v = load [9 x float], ptr %tmp, align 4
  store [9 x float] %v, ptr %out, align 4
  ret void
}

; API: Apply a 3×3 matrix to a three-component column vector. No translation is added.
define dso_local %struct.LmlVec3f @lml_mat3_mul_vec3(ptr captures(none) %m, %struct.LmlVec3f %v) nounwind memory(argmem: read) {
entry:
  %vx = extractvalue %struct.LmlVec3f %v, 0
  %vy = extractvalue %struct.LmlVec3f %v, 1
  %vz = extractvalue %struct.LmlVec3f %v, 2
  %m0 = load float, ptr %m, align 4
  %p1 = getelementptr float, ptr %m, i64 1
  %m1 = load float, ptr %p1, align 4
  %p2 = getelementptr float, ptr %m, i64 2
  %m2 = load float, ptr %p2, align 4
  %p3 = getelementptr float, ptr %m, i64 3
  %m3 = load float, ptr %p3, align 4
  %p4 = getelementptr float, ptr %m, i64 4
  %m4 = load float, ptr %p4, align 4
  %p5 = getelementptr float, ptr %m, i64 5
  %m5 = load float, ptr %p5, align 4
  %p6 = getelementptr float, ptr %m, i64 6
  %m6 = load float, ptr %p6, align 4
  %p7 = getelementptr float, ptr %m, i64 7
  %m7 = load float, ptr %p7, align 4
  %p8 = getelementptr float, ptr %m, i64 8
  %m8 = load float, ptr %p8, align 4
  %x0 = fmul float %m0, %vx
  %x1 = call float @llvm.fmuladd.f32(float %m1, float %vy, float %x0)
  %rx = call float @llvm.fmuladd.f32(float %m2, float %vz, float %x1)
  %y0 = fmul float %m3, %vx
  %y1 = call float @llvm.fmuladd.f32(float %m4, float %vy, float %y0)
  %ry = call float @llvm.fmuladd.f32(float %m5, float %vz, float %y1)
  %z0 = fmul float %m6, %vx
  %z1 = call float @llvm.fmuladd.f32(float %m7, float %vy, float %z0)
  %rz = call float @llvm.fmuladd.f32(float %m8, float %vz, float %z1)
  %r = call %struct.LmlVec3f @lml_vec3_make(float %rx, float %ry, float %rz)
  ret %struct.LmlVec3f %r
}

; Shared scaled Gauss-Jordan elimination, n = 3 or 4. Keep the right
; half at offset 4 in both cases so row operations have fixed width.
define internal i32 @mat_invert(ptr captures(none) %m, ptr captures(none) %out, i64 %n) nounwind memory(argmem: readwrite) {
entry:
  %aug = alloca [32 x double], align 16 ; 4 rows x 8 cols [A | I]
  %scales = alloca [4 x double], align 8
  %candidate = alloca [16 x float], align 16
  store [32 x double] zeroinitializer, ptr %aug, align 16
  br label %init_r
init_r:
  %ir = phi i64 [ 0, %entry ], [ %ir1, %advance ]
  br label %init_c
init_c:
  %ic = phi i64 [ 0, %init_r ], [ %ic1, %init_store ]
  %scale = phi double [ 0.0, %init_r ], [ %scale1, %init_store ]
  %src_idx = mul i64 %ir, %n
  %src_i = add i64 %src_idx, %ic
  %sp = getelementptr float, ptr %m, i64 %src_i
  %fv = load float, ptr %sp, align 4
  %dv = fpext float %fv to double
  %abs = call double @llvm.fabs.f64(double %dv)
  %scale1 = call double @llvm.maxnum.f64(double %scale, double %abs)
  %finite = fcmp olt double %abs, f0x7FF0000000000000
  br i1 %finite, label %init_store, label %fail
init_store:
  %row_off = mul i64 %ir, 8
  %dst_l = add i64 %row_off, %ic
  %dlp = getelementptr [32 x double], ptr %aug, i64 0, i64 %dst_l
  store double %dv, ptr %dlp, align 8
  %eq_rc = icmp eq i64 %ir, %ic
  %id_v = select i1 %eq_rc, double 1.0, double 0.0
  %dst_r = add i64 %dst_l, 4
  %drp = getelementptr [32 x double], ptr %aug, i64 0, i64 %dst_r
  store double %id_v, ptr %drp, align 8
  %ic1 = add i64 %ic, 1
  %icm = icmp ult i64 %ic1, %n
  br i1 %icm, label %init_c, label %init_r_next
init_r_next:
  %scale_p = getelementptr double, ptr %scales, i64 %ir
  store double %scale1, ptr %scale_p, align 8
  %nonzero = fcmp ogt double %scale1, 0.0
  br i1 %nonzero, label %advance, label %fail
advance:
  %ir1 = add i64 %ir, 1
  %irm = icmp ult i64 %ir1, %n
  br i1 %irm, label %init_r, label %gj_col

gj_col:
  %col = phi i64 [ 0, %advance ], [ %col1, %gj_col_next ]
  ; Rank pivots relative to the original row infinity norm.
  br label %piv_loop
piv_loop:
  %pr = phi i64 [ %col, %gj_col ], [ %pr1, %piv_loop ]
  %best_r = phi i64 [ %col, %gj_col ], [ %best_r1, %piv_loop ]
  %best_v = phi double [ -1.0, %gj_col ], [ %best_v1, %piv_loop ]
  %pr8 = mul i64 %pr, 8
  %pi = add i64 %pr8, %col
  %pp = getelementptr [32 x double], ptr %aug, i64 0, i64 %pi
  %pv = load double, ptr %pp, align 8
  %apv = call double @llvm.fabs.f64(double %pv)
  %norm_p = getelementptr double, ptr %scales, i64 %pr
  %norm = load double, ptr %norm_p, align 8
  %ratio = fdiv double %apv, %norm
  %better = fcmp oge double %ratio, %best_v
  %best_r1 = select i1 %better, i64 %pr, i64 %best_r
  %best_v1 = select i1 %better, double %ratio, double %best_v
  %pr1 = add i64 %pr, 1
  %pmore = icmp ult i64 %pr1, %n
  br i1 %pmore, label %piv_loop, label %chk_piv
chk_piv:
  ; Reject pivots within 64 double epsilons of zero after scaling.
  %sing = fcmp ule double %best_v1, f0x3D10000000000000
  br i1 %sing, label %fail, label %chk_swap
fail:
  ret i32 0
chk_swap:
  ; The pivot row leaves the search, only the displaced scale is needed.
  %old_sp = getelementptr double, ptr %scales, i64 %col
  %new_sp = getelementptr double, ptr %scales, i64 %best_r1
  %old_scale = load double, ptr %old_sp, align 8
  store double %old_scale, ptr %new_sp, align 8
  %need_sw = icmp ne i64 %best_r1, %col
  br i1 %need_sw, label %swap_loop, label %scale_row
swap_loop:
  %sc = phi i64 [ 0, %chk_swap ], [ %sc1, %swap_loop ]
  %c8 = mul i64 %col, 8
  %b8 = mul i64 %best_r1, 8
  %si0 = add i64 %c8, %sc
  %si1 = add i64 %b8, %sc
  %sp0 = getelementptr [32 x double], ptr %aug, i64 0, i64 %si0
  %sp1 = getelementptr [32 x double], ptr %aug, i64 0, i64 %si1
  %sv0 = load double, ptr %sp0, align 8
  %sv1 = load double, ptr %sp1, align 8
  store double %sv1, ptr %sp0, align 8
  store double %sv0, ptr %sp1, align 8
  %sc1 = add i64 %sc, 1
  %smore = icmp ult i64 %sc1, 8
  br i1 %smore, label %swap_loop, label %scale_row
scale_row:
  %col8 = mul i64 %col, 8
  %diag_i = add i64 %col8, %col
  %diag_p = getelementptr [32 x double], ptr %aug, i64 0, i64 %diag_i
  %diag = load double, ptr %diag_p, align 8
  %inv_d = fdiv double 1.0, %diag
  br label %sc_loop
sc_loop:
  %k = phi i64 [ 0, %scale_row ], [ %k1, %sc_loop ]
  %ki = add i64 %col8, %k
  %kp = getelementptr [32 x double], ptr %aug, i64 0, i64 %ki
  %kv = load double, ptr %kp, align 8
  %kn = fmul double %kv, %inv_d
  store double %kn, ptr %kp, align 8
  %k1 = add i64 %k, 1
  %kmore = icmp ult i64 %k1, 8
  br i1 %kmore, label %sc_loop, label %elim_row
elim_row:
  %er = phi i64 [ 0, %sc_loop ], [ %er1, %elim_next ]
  %is_self = icmp eq i64 %er, %col
  br i1 %is_self, label %elim_next, label %elim_do
elim_do:
  %er8 = mul i64 %er, 8
  %fac_i = add i64 %er8, %col
  %fac_p = getelementptr [32 x double], ptr %aug, i64 0, i64 %fac_i
  %fac = load double, ptr %fac_p, align 8
  br label %ec_loop
ec_loop:
  %ec = phi i64 [ 0, %elim_do ], [ %ec1, %ec_loop ]
  %ei = add i64 %er8, %ec
  %pi2 = add i64 %col8, %ec
  %ep = getelementptr [32 x double], ptr %aug, i64 0, i64 %ei
  %pp2 = getelementptr [32 x double], ptr %aug, i64 0, i64 %pi2
  %ev = load double, ptr %ep, align 8
  %pv2 = load double, ptr %pp2, align 8
  %prod = fmul double %fac, %pv2
  %en = fsub double %ev, %prod
  store double %en, ptr %ep, align 8
  %ec1 = add i64 %ec, 1
  %ecmore = icmp ult i64 %ec1, 8
  br i1 %ecmore, label %ec_loop, label %elim_next
elim_next:
  %er1 = add i64 %er, 1
  %ermore = icmp ult i64 %er1, %n
  br i1 %ermore, label %elim_row, label %gj_col_next
gj_col_next:
  %col1 = add i64 %col, 1
  %cmore2 = icmp ult i64 %col1, %n
  br i1 %cmore2, label %gj_col, label %store_res

store_res:
  br label %sr_loop
sr_loop:
  %sr = phi i64 [ 0, %store_res ], [ %sr1, %sr_next ]
  br label %sc2_loop
sc2_loop:
  %sc2 = phi i64 [ 0, %sr_loop ], [ %sc2_1, %stage ]
  %sr8 = mul i64 %sr, 8
  %ai = add i64 %sr8, %sc2
  %ai_r = add i64 %ai, 4
  %ap = getelementptr [32 x double], ptr %aug, i64 0, i64 %ai_r
  %av = load double, ptr %ap, align 8
  %af = fptrunc double %av to float
  %sr4 = mul i64 %sr, %n
  %oi = add i64 %sr4, %sc2
  %magnitude = call double @llvm.fabs.f64(double %av)
  %fits = fcmp ole double %magnitude, f0x47EFFFFFE0000000
  br i1 %fits, label %stage, label %fail
stage:
  %op = getelementptr float, ptr %candidate, i64 %oi
  store float %af, ptr %op, align 4
  %sc2_1 = add i64 %sc2, 1
  %sc2m = icmp ult i64 %sc2_1, %n
  br i1 %sc2m, label %sc2_loop, label %sr_next
sr_next:
  %sr1 = add i64 %sr, 1
  %srm = icmp ult i64 %sr1, %n
  br i1 %srm, label %sr_loop, label %check_row

check_row:
  %result = call i32 @lml_matrix_checked_copy(ptr %m, ptr %candidate, ptr %out, i64 %n, i1 false, double 0.0009765625)
  ret i32 %result
}

; Check the actual rounded inverse. Bound every absolute row sum of
; I - A*X by 2^-10 (FP32) or 2^-30 (FP64). Only publish after every row passes.
define hidden i32 @lml_matrix_checked_copy(ptr captures(none) %m, ptr captures(none) %candidate, ptr captures(none) %out, i64 %n, i1 %wide, double %limit) nounwind memory(argmem: readwrite) {
entry:
  %shift = select i1 %wide, i64 3, i64 2
  br label %check_row
check_row:
  %r = phi i64 [ 0, %entry ], [ %rn, %row_done ]
  %base = mul i64 %r, %n
  br label %check_col
check_col:
  %c = phi i64 [ 0, %check_row ], [ %cn, %col_done ]
  %sum = phi double [ 0.0, %check_row ], [ %sum1, %col_done ]
  br label %dot
dot:
  %j = phi i64 [ 0, %check_col ], [ %jn, %product ]
  %acc = phi double [ 0.0, %check_col ], [ %acc1, %product ]
  %aidx = add i64 %base, %j
  %jbase = mul i64 %j, %n
  %xidx = add i64 %jbase, %c
  br i1 %wide, label %fp64, label %fp32
fp64:
  %ma = getelementptr double, ptr %m, i64 %aidx
  %mx = getelementptr double, ptr %candidate, i64 %xidx
  %da = load double, ptr %ma, align 8
  %dx = load double, ptr %mx, align 8
  br label %product
fp32:
  %pa = getelementptr float, ptr %m, i64 %aidx
  %px = getelementptr float, ptr %candidate, i64 %xidx
  %a = load float, ptr %pa, align 4
  %x = load float, ptr %px, align 4
  %fa = fpext float %a to double
  %fx = fpext float %x to double
  br label %product
product:
  %ad = phi double [ %da, %fp64 ], [ %fa, %fp32 ]
  %xd = phi double [ %dx, %fp64 ], [ %fx, %fp32 ]
  %ax = fmul double %ad, %xd
  %acc1 = fadd double %acc, %ax
  %jn = add i64 %j, 1
  %more_j = icmp ult i64 %jn, %n
  br i1 %more_j, label %dot, label %col_done
col_done:
  %diagonal = icmp eq i64 %r, %c
  %expected = select i1 %diagonal, double 1.0, double 0.0
  %delta = fsub double %expected, %acc1
  %err = call double @llvm.fabs.f64(double %delta)
  %sum1 = fadd double %sum, %err
  %cn = add i64 %c, 1
  %more_c = icmp ult i64 %cn, %n
  br i1 %more_c, label %check_col, label %row_check
row_check:
  %valid = fcmp ole double %sum1, %limit
  br i1 %valid, label %row_done, label %fail
row_done:
  %rn = add i64 %r, 1
  %more_r = icmp ult i64 %rn, %n
  br i1 %more_r, label %check_row, label %commit
fail:
  ret i32 0
commit:
  %count = mul i64 %n, %n
  %bytes = shl i64 %count, %shift
  call void @llvm.memcpy.p0.p0.i64(ptr %out, ptr %candidate, i64 %bytes, i1 false)
  ret i32 1
}

; API: Invert a 3×3 matrix with default arithmetic. Supply distinct output storage and check success before using the inverse.
define dso_local i32 @lml_mat3_invert(ptr captures(none) %m, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %ok = call i32 @mat_invert(ptr %m, ptr %out, i64 3)
  ret i32 %ok
}

; ============================================================================
; SIMD LmlMat4 ([4 x <4 x float>], 64B align 16)
; ============================================================================

; API: Write the 4×4 identity to caller-owned row-major float storage.
define dso_local void @lml_mat4_identity(ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  %r0 = getelementptr %struct.LmlMat4, ptr %out, i64 0, i32 0, i64 0
  %r1 = getelementptr %struct.LmlMat4, ptr %out, i64 0, i32 0, i64 1
  %r2 = getelementptr %struct.LmlMat4, ptr %out, i64 0, i32 0, i64 2
  %r3 = getelementptr %struct.LmlMat4, ptr %out, i64 0, i32 0, i64 3
  store <4 x float> <float 1.0, float 0.0, float 0.0, float 0.0>, ptr %r0, align 16
  store <4 x float> <float 0.0, float 1.0, float 0.0, float 0.0>, ptr %r1, align 16
  store <4 x float> <float 0.0, float 0.0, float 1.0, float 0.0>, ptr %r2, align 16
  store <4 x float> <float 0.0, float 0.0, float 0.0, float 1.0>, ptr %r3, align 16
  ret void
}

; API: Write the transpose of a row-major 4×4 matrix into separate caller storage.
define dso_local void @lml_mat4_transpose(ptr captures(none) %m, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %p0 = getelementptr %struct.LmlMat4, ptr %m, i64 0, i32 0, i64 0
  %p1 = getelementptr %struct.LmlMat4, ptr %m, i64 0, i32 0, i64 1
  %p2 = getelementptr %struct.LmlMat4, ptr %m, i64 0, i32 0, i64 2
  %p3 = getelementptr %struct.LmlMat4, ptr %m, i64 0, i32 0, i64 3
  %r0 = load <4 x float>, ptr %p0, align 16
  %r1 = load <4 x float>, ptr %p1, align 16
  %r2 = load <4 x float>, ptr %p2, align 16
  %r3 = load <4 x float>, ptr %p3, align 16
  %t0 = shufflevector <4 x float> %r0, <4 x float> %r1, <4 x i32> <i32 0, i32 4, i32 1, i32 5>
  %t1 = shufflevector <4 x float> %r0, <4 x float> %r1, <4 x i32> <i32 2, i32 6, i32 3, i32 7>
  %t2 = shufflevector <4 x float> %r2, <4 x float> %r3, <4 x i32> <i32 0, i32 4, i32 1, i32 5>
  %t3 = shufflevector <4 x float> %r2, <4 x float> %r3, <4 x i32> <i32 2, i32 6, i32 3, i32 7>
  %o0 = shufflevector <4 x float> %t0, <4 x float> %t2, <4 x i32> <i32 0, i32 1, i32 4, i32 5>
  %o1 = shufflevector <4 x float> %t0, <4 x float> %t2, <4 x i32> <i32 2, i32 3, i32 6, i32 7>
  %o2 = shufflevector <4 x float> %t1, <4 x float> %t3, <4 x i32> <i32 0, i32 1, i32 4, i32 5>
  %o3 = shufflevector <4 x float> %t1, <4 x float> %t3, <4 x i32> <i32 2, i32 3, i32 6, i32 7>
  %q0 = getelementptr %struct.LmlMat4, ptr %out, i64 0, i32 0, i64 0
  %q1 = getelementptr %struct.LmlMat4, ptr %out, i64 0, i32 0, i64 1
  %q2 = getelementptr %struct.LmlMat4, ptr %out, i64 0, i32 0, i64 2
  %q3 = getelementptr %struct.LmlMat4, ptr %out, i64 0, i32 0, i64 3
  store <4 x float> %o0, ptr %q0, align 16
  store <4 x float> %o1, ptr %q1, align 16
  store <4 x float> %o2, ptr %q2, align 16
  store <4 x float> %o3, ptr %q3, align 16
  ret void
}

; API: Multiply row-major 4×4 matrices in argument order using default arithmetic. Supply separate output storage.
define dso_local void @lml_mat4_mul(ptr captures(none) %a, ptr captures(none) %b, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %bp0 = getelementptr %struct.LmlMat4, ptr %b, i64 0, i32 0, i64 0
  %bp1 = getelementptr %struct.LmlMat4, ptr %b, i64 0, i32 0, i64 1
  %bp2 = getelementptr %struct.LmlMat4, ptr %b, i64 0, i32 0, i64 2
  %bp3 = getelementptr %struct.LmlMat4, ptr %b, i64 0, i32 0, i64 3
  %b0 = load <4 x float>, ptr %bp0, align 16
  %b1 = load <4 x float>, ptr %bp1, align 16
  %b2 = load <4 x float>, ptr %bp2, align 16
  %b3 = load <4 x float>, ptr %bp3, align 16
  %ap0 = getelementptr %struct.LmlMat4, ptr %a, i64 0, i32 0, i64 0
  %ap1 = getelementptr %struct.LmlMat4, ptr %a, i64 0, i32 0, i64 1
  %ap2 = getelementptr %struct.LmlMat4, ptr %a, i64 0, i32 0, i64 2
  %ap3 = getelementptr %struct.LmlMat4, ptr %a, i64 0, i32 0, i64 3
  %a0 = load <4 x float>, ptr %ap0, align 16
  %a1 = load <4 x float>, ptr %ap1, align 16
  %a2 = load <4 x float>, ptr %ap2, align 16
  %a3 = load <4 x float>, ptr %ap3, align 16
  ; Row 0
  %a00 = shufflevector <4 x float> %a0, <4 x float> poison, <4 x i32> zeroinitializer
  %a01 = shufflevector <4 x float> %a0, <4 x float> poison, <4 x i32> <i32 1, i32 1, i32 1, i32 1>
  %a02 = shufflevector <4 x float> %a0, <4 x float> poison, <4 x i32> <i32 2, i32 2, i32 2, i32 2>
  %a03 = shufflevector <4 x float> %a0, <4 x float> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %c0a = fmul <4 x float> %a00, %b0
  %c0b = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %a01, <4 x float> %b1, <4 x float> %c0a)
  %c0c = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %a02, <4 x float> %b2, <4 x float> %c0b)
  %c0 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %a03, <4 x float> %b3, <4 x float> %c0c)
  ; Row 1
  %a10 = shufflevector <4 x float> %a1, <4 x float> poison, <4 x i32> zeroinitializer
  %a11 = shufflevector <4 x float> %a1, <4 x float> poison, <4 x i32> <i32 1, i32 1, i32 1, i32 1>
  %a12 = shufflevector <4 x float> %a1, <4 x float> poison, <4 x i32> <i32 2, i32 2, i32 2, i32 2>
  %a13 = shufflevector <4 x float> %a1, <4 x float> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %c1a = fmul <4 x float> %a10, %b0
  %c1b = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %a11, <4 x float> %b1, <4 x float> %c1a)
  %c1c = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %a12, <4 x float> %b2, <4 x float> %c1b)
  %c1 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %a13, <4 x float> %b3, <4 x float> %c1c)
  ; Row 2
  %a20 = shufflevector <4 x float> %a2, <4 x float> poison, <4 x i32> zeroinitializer
  %a21 = shufflevector <4 x float> %a2, <4 x float> poison, <4 x i32> <i32 1, i32 1, i32 1, i32 1>
  %a22 = shufflevector <4 x float> %a2, <4 x float> poison, <4 x i32> <i32 2, i32 2, i32 2, i32 2>
  %a23 = shufflevector <4 x float> %a2, <4 x float> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %c2a = fmul <4 x float> %a20, %b0
  %c2b = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %a21, <4 x float> %b1, <4 x float> %c2a)
  %c2c = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %a22, <4 x float> %b2, <4 x float> %c2b)
  %c2 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %a23, <4 x float> %b3, <4 x float> %c2c)
  ; Row 3
  %a30 = shufflevector <4 x float> %a3, <4 x float> poison, <4 x i32> zeroinitializer
  %a31 = shufflevector <4 x float> %a3, <4 x float> poison, <4 x i32> <i32 1, i32 1, i32 1, i32 1>
  %a32 = shufflevector <4 x float> %a3, <4 x float> poison, <4 x i32> <i32 2, i32 2, i32 2, i32 2>
  %a33 = shufflevector <4 x float> %a3, <4 x float> poison, <4 x i32> <i32 3, i32 3, i32 3, i32 3>
  %c3a = fmul <4 x float> %a30, %b0
  %c3b = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %a31, <4 x float> %b1, <4 x float> %c3a)
  %c3c = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %a32, <4 x float> %b2, <4 x float> %c3b)
  %c3 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %a33, <4 x float> %b3, <4 x float> %c3c)
  %op0 = getelementptr %struct.LmlMat4, ptr %out, i64 0, i32 0, i64 0
  %op1 = getelementptr %struct.LmlMat4, ptr %out, i64 0, i32 0, i64 1
  %op2 = getelementptr %struct.LmlMat4, ptr %out, i64 0, i32 0, i64 2
  %op3 = getelementptr %struct.LmlMat4, ptr %out, i64 0, i32 0, i64 3
  store <4 x float> %c0, ptr %op0, align 16
  store <4 x float> %c1, ptr %op1, align 16
  store <4 x float> %c2, ptr %op2, align 16
  store <4 x float> %c3, ptr %op3, align 16
  ret void
}

; API: Invert a 4×4 matrix with default arithmetic. Supply distinct output storage and check success before using the inverse.
define dso_local i32 @lml_mat4_invert(ptr captures(none) %m, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %ok = call i32 @mat_invert(ptr %m, ptr %out, i64 4)
  ret i32 %ok
}

; API: Apply a 4×4 matrix with homogeneous w=1, including translation and the perspective divide. Avoid zero output w.
define dso_local %struct.LmlVec3f @lml_mat4_apply_point(ptr captures(none) %m, %struct.LmlVec3f %p) nounwind memory(argmem: read) {
entry:
  %px = extractvalue %struct.LmlVec3f %p, 0
  %py = extractvalue %struct.LmlVec3f %p, 1
  %pz = extractvalue %struct.LmlVec3f %p, 2
  %r0p = getelementptr %struct.LmlMat4, ptr %m, i64 0, i32 0, i64 0
  %r1p = getelementptr %struct.LmlMat4, ptr %m, i64 0, i32 0, i64 1
  %r2p = getelementptr %struct.LmlMat4, ptr %m, i64 0, i32 0, i64 2
  %r3p = getelementptr %struct.LmlMat4, ptr %m, i64 0, i32 0, i64 3
  %r0 = load <4 x float>, ptr %r0p, align 16
  %r1 = load <4 x float>, ptr %r1p, align 16
  %r2 = load <4 x float>, ptr %r2p, align 16
  %r3 = load <4 x float>, ptr %r3p, align 16
  %x0 = extractelement <4 x float> %r0, i32 0
  %x1 = extractelement <4 x float> %r0, i32 1
  %x2 = extractelement <4 x float> %r0, i32 2
  %x3 = extractelement <4 x float> %r0, i32 3
  %y0 = extractelement <4 x float> %r1, i32 0
  %y1 = extractelement <4 x float> %r1, i32 1
  %y2 = extractelement <4 x float> %r1, i32 2
  %y3 = extractelement <4 x float> %r1, i32 3
  %z0 = extractelement <4 x float> %r2, i32 0
  %z1 = extractelement <4 x float> %r2, i32 1
  %z2 = extractelement <4 x float> %r2, i32 2
  %z3 = extractelement <4 x float> %r2, i32 3
  %w0 = extractelement <4 x float> %r3, i32 0
  %w1 = extractelement <4 x float> %r3, i32 1
  %w2 = extractelement <4 x float> %r3, i32 2
  %w3 = extractelement <4 x float> %r3, i32 3
  %xp0 = fmul float %x0, %px
  %xp1 = fmul float %x1, %py
  %xp2 = fmul float %x2, %pz
  %xp = fadd float %xp0, %xp1
  %xpa = fadd float %xp, %xp2
  %xpf = fadd float %xpa, %x3
  %yp0 = fmul float %y0, %px
  %yp1 = fmul float %y1, %py
  %yp2 = fmul float %y2, %pz
  %yp = fadd float %yp0, %yp1
  %ypa = fadd float %yp, %yp2
  %ypf = fadd float %ypa, %y3
  %zp0 = fmul float %z0, %px
  %zp1 = fmul float %z1, %py
  %zp2 = fmul float %z2, %pz
  %zp = fadd float %zp0, %zp1
  %zpa = fadd float %zp, %zp2
  %zpf = fadd float %zpa, %z3
  %wp0 = fmul float %w0, %px
  %wp1 = fmul float %w1, %py
  %wp2 = fmul float %w2, %pz
  %wp = fadd float %wp0, %wp1
  %wpa = fadd float %wp, %wp2
  %wpf = fadd float %wpa, %w3
  %is1 = fcmp oeq float %wpf, 1.0
  br i1 %is1, label %ret_direct, label %do_div
ret_direct:
  %rd = call %struct.LmlVec3f @lml_vec3_make(float %xpf, float %ypf, float %zpf)
  ret %struct.LmlVec3f %rd
do_div:
  %inv = fdiv float 1.0, %wpf
  %rx = fmul float %xpf, %inv
  %ry = fmul float %ypf, %inv
  %rz = fmul float %zpf, %inv
  %r = call %struct.LmlVec3f @lml_vec3_make(float %rx, float %ry, float %rz)
  ret %struct.LmlVec3f %r
}

; API: Transform a direction with w=0. Translation does not affect the result.
define dso_local %struct.LmlVec3f @lml_mat4_apply_vec(ptr captures(none) %m, %struct.LmlVec3f %v) nounwind memory(argmem: read) {
entry:
  %vx = extractvalue %struct.LmlVec3f %v, 0
  %vy = extractvalue %struct.LmlVec3f %v, 1
  %vz = extractvalue %struct.LmlVec3f %v, 2
  %r0p = getelementptr %struct.LmlMat4, ptr %m, i64 0, i32 0, i64 0
  %r1p = getelementptr %struct.LmlMat4, ptr %m, i64 0, i32 0, i64 1
  %r2p = getelementptr %struct.LmlMat4, ptr %m, i64 0, i32 0, i64 2
  %r0 = load <4 x float>, ptr %r0p, align 16
  %r1 = load <4 x float>, ptr %r1p, align 16
  %r2 = load <4 x float>, ptr %r2p, align 16
  %x0 = extractelement <4 x float> %r0, i32 0
  %x1 = extractelement <4 x float> %r0, i32 1
  %x2 = extractelement <4 x float> %r0, i32 2
  %y0 = extractelement <4 x float> %r1, i32 0
  %y1 = extractelement <4 x float> %r1, i32 1
  %y2 = extractelement <4 x float> %r1, i32 2
  %z0 = extractelement <4 x float> %r2, i32 0
  %z1 = extractelement <4 x float> %r2, i32 1
  %z2 = extractelement <4 x float> %r2, i32 2
  %rx0 = fmul float %x0, %vx
  %rx1 = fmul float %x1, %vy
  %rx2 = fmul float %x2, %vz
  %rxa = fadd float %rx0, %rx1
  %rx = fadd float %rxa, %rx2
  %ry0 = fmul float %y0, %vx
  %ry1 = fmul float %y1, %vy
  %ry2 = fmul float %y2, %vz
  %rya = fadd float %ry0, %ry1
  %ry = fadd float %rya, %ry2
  %rz0 = fmul float %z0, %vx
  %rz1 = fmul float %z1, %vy
  %rz2 = fmul float %z2, %vz
  %rza = fadd float %rz0, %rz1
  %rz = fadd float %rza, %rz2
  %r = call %struct.LmlVec3f @lml_vec3_make(float %rx, float %ry, float %rz)
  ret %struct.LmlVec3f %r
}

; Returns 1 if upper-left 3x3 determinant of Mat4 is negative (swaps handedness), else 0
; API: Test for a negative determinant of the linear 3×3 block. Does not test matrix invertibility.
define dso_local i32 @lml_mat4_swaps_handedness(ptr captures(none) %m) nounwind memory(argmem: read) {
entry:
  %r0p = getelementptr %struct.LmlMat4, ptr %m, i64 0, i32 0, i64 0
  %r1p = getelementptr %struct.LmlMat4, ptr %m, i64 0, i32 0, i64 1
  %r2p = getelementptr %struct.LmlMat4, ptr %m, i64 0, i32 0, i64 2
  %row0 = load <4 x float>, ptr %r0p, align 4
  %r0 = fpext <4 x float> %row0 to <4 x double>
  %row1 = load <4 x float>, ptr %r1p, align 4
  %r1 = fpext <4 x float> %row1 to <4 x double>
  %row2 = load <4 x float>, ptr %r2p, align 4
  %r2 = fpext <4 x float> %row2 to <4 x double>
  %m00 = extractelement <4 x double> %r0, i32 0
  %m01 = extractelement <4 x double> %r0, i32 1
  %m02 = extractelement <4 x double> %r0, i32 2
  %m10 = extractelement <4 x double> %r1, i32 0
  %m11 = extractelement <4 x double> %r1, i32 1
  %m12 = extractelement <4 x double> %r1, i32 2
  %m20 = extractelement <4 x double> %r2, i32 0
  %m21 = extractelement <4 x double> %r2, i32 1
  %m22 = extractelement <4 x double> %r2, i32 2
  %c0a = fmul double %m11, %m22
  %c0b = fmul double %m12, %m21
  %c0 = fsub double %c0a, %c0b
  %c1a = fmul double %m10, %m22
  %c1b = fmul double %m12, %m20
  %c1 = fsub double %c1a, %c1b
  %c2a = fmul double %m10, %m21
  %c2b = fmul double %m11, %m20
  %c2 = fsub double %c2a, %c2b
  %d0 = fmul double %m00, %c0
  %d1 = fmul double %m01, %c1
  %d2 = fmul double %m02, %c2
  %d01 = fsub double %d0, %d1
  %det = fadd double %d01, %d2
  %neg = fcmp olt double %det, 0.0
  %res = zext i1 %neg to i32
  ret i32 %res
}

; ============================================================================
; Transform Helpers (Builders, Composition, ApplyNormal, ApplyBounds)
; ============================================================================

; API: Write the identity and its inverse to a caller-supplied transform, not just one matrix.
define dso_local void @lml_xform_identity(ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  %m = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 0
  %mi = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 1
  call void @lml_mat4_identity(ptr %m)
  call void @lml_mat4_identity(ptr %mi)
  ret void
}

; API: Build forward and inverse translations from a displacement, in caller transform storage.
define dso_local void @lml_xform_translate(%struct.LmlVec3f %d, ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  %dx = extractvalue %struct.LmlVec3f %d, 0
  %dy = extractvalue %struct.LmlVec3f %d, 1
  %dz = extractvalue %struct.LmlVec3f %d, 2
  %ndx = fneg float %dx
  %ndy = fneg float %dy
  %ndz = fneg float %dz
  call void @lml_xform_identity(ptr %out)
  %m = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 0
  %mi = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 1
  %m03 = getelementptr float, ptr %m, i64 3
  %m13 = getelementptr float, ptr %m, i64 7
  %m23 = getelementptr float, ptr %m, i64 11
  store float %dx, ptr %m03, align 4
  store float %dy, ptr %m13, align 4
  store float %dz, ptr %m23, align 4
  %mi03 = getelementptr float, ptr %mi, i64 3
  %mi13 = getelementptr float, ptr %mi, i64 7
  %mi23 = getelementptr float, ptr %mi, i64 11
  store float %ndx, ptr %mi03, align 4
  store float %ndy, ptr %mi13, align 4
  store float %ndz, ptr %mi23, align 4
  ret void
}

define internal i1 @finite_float(float %x) nounwind memory(none) {
entry:
  %bits = bitcast float %x to i32
  %abs = and i32 %bits, 2147483647
  %ok = icmp ult i32 %abs, 2139095040
  ret i1 %ok
}

; The reciprocal of a finite f32 overflows at |x| <= 2^-128.
define internal i1 @valid_scale(float %x) nounwind memory(none) {
entry:
  %d = fpext float %x to double
  %abs = call double @llvm.fabs.f64(double %d)
  %large = fcmp ogt double %abs, f0x37F0000000000000
  %finite = call i1 @finite_float(float %x)
  %ok = and i1 %large, %finite
  ret i1 %ok
}

; Constructors fall back to identity for singular scales, invalid rotation
; axes or invalid perspective parameters.
; API: Build a scale and its inverse. Use nonzero components to keep both matrices invertible.
define dso_local void @lml_xform_scale(float %sx, float %sy, float %sz, ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  call void @lml_xform_identity(ptr %out)
  %x_ok = call i1 @valid_scale(float %sx)
  %y_ok = call i1 @valid_scale(float %sy)
  %z_ok = call i1 @valid_scale(float %sz)
  %xy_ok = and i1 %x_ok, %y_ok
  %valid = and i1 %xy_ok, %z_ok
  br i1 %valid, label %write, label %done
write:
  %m = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 0
  %mi = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 1
  %m00 = getelementptr float, ptr %m, i64 0
  %m11 = getelementptr float, ptr %m, i64 5
  %m22 = getelementptr float, ptr %m, i64 10
  %ix = fdiv float 1.0, %sx
  %iy = fdiv float 1.0, %sy
  %iz = fdiv float 1.0, %sz
  store float %sx, ptr %m00, align 4
  store float %sy, ptr %m11, align 4
  store float %sz, ptr %m22, align 4
  %mi00 = getelementptr float, ptr %mi, i64 0
  %mi11 = getelementptr float, ptr %mi, i64 5
  %mi22 = getelementptr float, ptr %mi, i64 10
  store float %ix, ptr %mi00, align 4
  store float %iy, ptr %mi11, align 4
  store float %iz, ptr %mi22, align 4
  br label %done
done:
  ret void
}

define internal void @xform_rotate_impl(i1 %single, float %theta_deg, %struct.LmlVec3f %axis, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %vec3_normalize_fn = select i1 %single, ptr @lml_vec3_normalize_f32, ptr @lml_vec3_normalize
  %s_p = alloca float, align 4
  %c_p = alloca float, align 4
  %a = call %struct.LmlVec3f %vec3_normalize_fn(%struct.LmlVec3f %axis)
  %ax = extractvalue %struct.LmlVec3f %a, 0
  %ay = extractvalue %struct.LmlVec3f %a, 1
  %az = extractvalue %struct.LmlVec3f %a, 2
  %zx = fcmp oeq float %ax, 0.0
  %zy = fcmp oeq float %ay, 0.0
  %zzero = fcmp oeq float %az, 0.0
  %zxy = and i1 %zx, %zy
  %zero = and i1 %zxy, %zzero
  %angle_ok = call i1 @finite_float(float %theta_deg)
  %bad = select i1 %angle_ok, i1 %zero, i1 true
  br i1 %bad, label %fallback, label %rotate
fallback:
  call void @lml_xform_identity(ptr %out)
  ret void
rotate:
  %rad = fmul float %theta_deg, f0x3C8EFA35 ; pi/180
  call void @lml_sincosf(float %rad, ptr %s_p, ptr %c_p)
  %s = load float, ptr %s_p, align 4
  %c = load float, ptr %c_p, align 4
  %omc = fsub float 1.0, %c
  call void @lml_xform_identity(ptr %out)
  %m = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 0
  %mi = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 1
  %xx = fmul float %ax, %ax
  %yy = fmul float %ay, %ay
  %zz = fmul float %az, %az
  %xy = fmul float %ax, %ay
  %xz = fmul float %ax, %az
  %yz = fmul float %ay, %az
  %o00 = fsub float 1.0, %xx
  %e00 = call float @llvm.fmuladd.f32(float %o00, float %c, float %xx)
  %e01 = fmul float %xy, %omc
  %azs = fmul float %az, %s
  %r01 = fsub float %e01, %azs
  %e02 = fmul float %xz, %omc
  %ays = fmul float %ay, %s
  %r02 = fadd float %e02, %ays
  %r10 = fadd float %e01, %azs
  %o11 = fsub float 1.0, %yy
  %e11 = call float @llvm.fmuladd.f32(float %o11, float %c, float %yy)
  %e12 = fmul float %yz, %omc
  %axs = fmul float %ax, %s
  %r12 = fsub float %e12, %axs
  %r20 = fsub float %e02, %ays
  %r21 = fadd float %e12, %axs
  %o22 = fsub float 1.0, %zz
  %e22 = call float @llvm.fmuladd.f32(float %o22, float %c, float %zz)
  %p0 = getelementptr float, ptr %m, i64 0
  %p1 = getelementptr float, ptr %m, i64 1
  %p2 = getelementptr float, ptr %m, i64 2
  %p4 = getelementptr float, ptr %m, i64 4
  %p5 = getelementptr float, ptr %m, i64 5
  %p6 = getelementptr float, ptr %m, i64 6
  %p8 = getelementptr float, ptr %m, i64 8
  %p9 = getelementptr float, ptr %m, i64 9
  %p10 = getelementptr float, ptr %m, i64 10
  store float %e00, ptr %p0, align 4
  store float %r01, ptr %p1, align 4
  store float %r02, ptr %p2, align 4
  store float %r10, ptr %p4, align 4
  store float %e11, ptr %p5, align 4
  store float %r12, ptr %p6, align 4
  store float %r20, ptr %p8, align 4
  store float %r21, ptr %p9, align 4
  store float %e22, ptr %p10, align 4
  call void @lml_mat4_transpose(ptr %m, ptr %mi)
  ret void
}

; API: Build a rotation about the supplied nonzero axis. The angle is degrees, not radians.
define dso_local void @lml_xform_rotate_deg(float %theta_deg, %struct.LmlVec3f %axis, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  call void @xform_rotate_impl(i1 false, float %theta_deg, %struct.LmlVec3f %axis, ptr %out)
  ret void
}

; API: Use FP32 intermediates for an axis rotation. Supply degrees and a nonzero axis.
define dso_local void @lml_xform_rotate_deg_f32(float %theta_deg, %struct.LmlVec3f %axis, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  call void @xform_rotate_impl(i1 true, float %theta_deg, %struct.LmlVec3f %axis, ptr %out)
  ret void
}

; API: Compose t1 with t2 (t2 acts first on points). Supply separate transform storage for the product and its inverse.
define dso_local void @lml_xform_mul(ptr captures(none) %t1, ptr captures(none) %t2, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %m1 = getelementptr %struct.LmlTransform, ptr %t1, i64 0, i32 0
  %i1 = getelementptr %struct.LmlTransform, ptr %t1, i64 0, i32 1
  %m2 = getelementptr %struct.LmlTransform, ptr %t2, i64 0, i32 0
  %i2 = getelementptr %struct.LmlTransform, ptr %t2, i64 0, i32 1
  %mo = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 0
  %io = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 1
  call void @lml_mat4_mul(ptr %m1, ptr %m2, ptr %mo)
  call void @lml_mat4_mul(ptr %i2, ptr %i1, ptr %io)
  ret void
}

; API: Apply the inverse transpose to a normal, ignoring translation. Normalize separately when a unit normal is required.
define dso_local %struct.LmlVec3f @lml_xform_apply_normal(ptr captures(none) %xf, %struct.LmlVec3f %n) nounwind memory(argmem: read) {
entry:
  ; Apply transpose of mInv to normal
  %mi = getelementptr %struct.LmlTransform, ptr %xf, i64 0, i32 1
  %nx = extractvalue %struct.LmlVec3f %n, 0
  %ny = extractvalue %struct.LmlVec3f %n, 1
  %nz = extractvalue %struct.LmlVec3f %n, 2
  %r0p = getelementptr %struct.LmlMat4, ptr %mi, i64 0, i32 0, i64 0
  %r1p = getelementptr %struct.LmlMat4, ptr %mi, i64 0, i32 0, i64 1
  %r2p = getelementptr %struct.LmlMat4, ptr %mi, i64 0, i32 0, i64 2
  %r0 = load <4 x float>, ptr %r0p, align 16
  %r1 = load <4 x float>, ptr %r1p, align 16
  %r2 = load <4 x float>, ptr %r2p, align 16
  %v0 = insertelement <4 x float> poison, float %nx, i32 0
  %vx = shufflevector <4 x float> %v0, <4 x float> poison, <4 x i32> zeroinitializer
  %v1 = insertelement <4 x float> poison, float %ny, i32 0
  %vy = shufflevector <4 x float> %v1, <4 x float> poison, <4 x i32> zeroinitializer
  %v2 = insertelement <4 x float> poison, float %nz, i32 0
  %vz = shufflevector <4 x float> %v2, <4 x float> poison, <4 x i32> zeroinitializer
  %p0 = fmul <4 x float> %r0, %vx
  %p1 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %r1, <4 x float> %vy, <4 x float> %p0)
  %p2 = call <4 x float> @llvm.fmuladd.v4f32(<4 x float> %r2, <4 x float> %vz, <4 x float> %p1)
  %rx = extractelement <4 x float> %p2, i32 0
  %ry = extractelement <4 x float> %p2, i32 1
  %rz = extractelement <4 x float> %p2, i32 2
  %r = call %struct.LmlVec3f @lml_vec3_make(float %rx, float %ry, float %rz)
  ret %struct.LmlVec3f %r
}

; Transform an object-space Bounds3f by Mat4 (union of 8 transformed corners; accepts Mat4* or Transform*)
; API: Enclose the transformed box in axis-aligned bounds. Rotations may enlarge the enclosure.
define dso_local %struct.LmlBounds3f @lml_xform_apply_bounds(ptr captures(none) %m, %struct.LmlBounds3f %b) nounwind memory(argmem: read) {
entry:
  %p0 = extractvalue %struct.LmlBounds3f %b, 0
  %p1 = extractvalue %struct.LmlBounds3f %b, 1
  %x0 = extractvalue %struct.LmlVec3f %p0, 0
  %y0 = extractvalue %struct.LmlVec3f %p0, 1
  %z0 = extractvalue %struct.LmlVec3f %p0, 2
  %x1 = extractvalue %struct.LmlVec3f %p1, 0
  %y1 = extractvalue %struct.LmlVec3f %p1, 1
  %z1 = extractvalue %struct.LmlVec3f %p1, 2
  %b0 = call %struct.LmlBounds3f @lml_bounds3_empty()
  %ex = fcmp olt float %x1, %x0
  %ey = fcmp olt float %y1, %y0
  %ez = fcmp olt float %z1, %z0
  %exy = or i1 %ex, %ey
  %empty = or i1 %exy, %ez
  br i1 %empty, label %ret_empty, label %prepare
ret_empty:
  ret %struct.LmlBounds3f %b0
prepare:
  %last = getelementptr float, ptr %m, i64 12
  %row = load <4 x float>, ptr %last, align 4
  %coeff = fpext <4 x float> %row to <4 x double>
  %wx = extractelement <4 x double> %coeff, i32 0
  %wy = extractelement <4 x double> %coeff, i32 1
  %wz = extractelement <4 x double> %coeff, i32 2
  %wt = extractelement <4 x double> %coeff, i32 3
  br label %corner
corner:
  %i = phi i32 [ 0, %prepare ], [ %next, %project ]
  %bounds = phi %struct.LmlBounds3f [ %b0, %prepare ], [ %updated, %project ]
  %nonpos = phi i1 [ false, %prepare ], [ %has_lo, %project ]
  %nonneg = phi i1 [ false, %prepare ], [ %has_hi, %project ]
  %bitx = and i32 %i, 1
  %highx = icmp ne i32 %bitx, 0
  %x = select i1 %highx, float %x1, float %x0
  %xd = fpext float %x to double
  %termx = fmul double %wx, %xd
  %bity = and i32 %i, 2
  %highy = icmp ne i32 %bity, 0
  %y = select i1 %highy, float %y1, float %y0
  %yd = fpext float %y to double
  %termy = fmul double %wy, %yd
  %bitz = and i32 %i, 4
  %highz = icmp ne i32 %bitz, 0
  %z = select i1 %highz, float %z1, float %z0
  %zd = fpext float %z to double
  %termz = fmul double %wz, %zd
  %xy = fadd double %termx, %termy
  %xyz = fadd double %xy, %termz
  %w = fadd double %xyz, %wt
  ; Linear w takes its extrema at corners. Include zero and unordered w.
  %lo = fcmp ule double %w, 0.0
  %hi = fcmp uge double %w, 0.0
  %has_lo = or i1 %nonpos, %lo
  %has_hi = or i1 %nonneg, %hi
  %crosses = and i1 %has_lo, %has_hi
  br i1 %crosses, label %unbounded, label %project
unbounded:
  %inf = extractvalue %struct.LmlBounds3f %b0, 0
  %neg_inf = extractvalue %struct.LmlBounds3f %b0, 1
  %lower = insertvalue %struct.LmlBounds3f poison, %struct.LmlVec3f %neg_inf, 0
  %full = insertvalue %struct.LmlBounds3f %lower, %struct.LmlVec3f %inf, 1
  ret %struct.LmlBounds3f %full
project:
  %p = call %struct.LmlVec3f @lml_vec3_make(float %x, float %y, float %z)
  %q = call %struct.LmlVec3f @lml_mat4_apply_point(ptr %m, %struct.LmlVec3f %p)
  %updated = call %struct.LmlBounds3f @lml_bounds3_union_pt(%struct.LmlBounds3f %bounds, %struct.LmlVec3f %q)
  %next = add i32 %i, 1
  %more = icmp ult i32 %next, 8
  br i1 %more, label %corner, label %done
done:
  ret %struct.LmlBounds3f %updated
}

; Keep the compensated view's usual binary32 normalization. When
; squaring its components would lose range, use the wide length.
define internal %struct.LmlVec3f @view_normalize(%struct.LmlVec3f %v) nounwind memory(none) {
entry:
  %sq = call float @lml_vec3_len_sq(%struct.LmlVec3f %v)
  %normal = fcmp oge float %sq, f0x00800000
  %finite = fcmp olt float %sq, +inf
  %usual = and i1 %normal, %finite
  %normalize = select i1 %usual, ptr @lml_vec3_normalize_f32, ptr @lml_vec3_normalize
  %r = call %struct.LmlVec3f %normalize(%struct.LmlVec3f %v)
  ret %struct.LmlVec3f %r
}

define internal void @xform_look_at_impl(i1 %comp, %struct.LmlVec3f %pos, %struct.LmlVec3f %look, %struct.LmlVec3f %up, ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  %vec3_normalize_fn = select i1 %comp, ptr @view_normalize, ptr @lml_vec3_normalize
  %vec3_cross_fn = select i1 %comp, ptr @lml_vec3_cross_compensated, ptr @lml_vec3_cross
  %basis = alloca [9 x float], align 16
  %inverse = alloca [9 x float], align 16
  %delta = call %struct.LmlVec3f @lml_vec3_sub(%struct.LmlVec3f %look, %struct.LmlVec3f %pos)
  ; Opposite, finite endpoints can have a nonfinite difference.
  %sx = extractvalue %struct.LmlVec3f %delta, 0
  %sy = extractvalue %struct.LmlVec3f %delta, 1
  %sz = extractvalue %struct.LmlVec3f %delta, 2
  %fx = call i1 @finite_float(float %sx)
  %fy = call i1 @finite_float(float %sy)
  %fz = call i1 @finite_float(float %sz)
  %fxy = and i1 %fx, %fy
  %ordinary = and i1 %fxy, %fz
  br i1 %ordinary, label %frame, label %halve
halve:
  %p = call %struct.LmlVec3f @lml_vec3_scale(%struct.LmlVec3f %pos, float 0.5)
  %q = call %struct.LmlVec3f @lml_vec3_scale(%struct.LmlVec3f %look, float 0.5)
  %half = call %struct.LmlVec3f @lml_vec3_sub(%struct.LmlVec3f %q, %struct.LmlVec3f %p)
  br label %frame
frame:
  %dir0 = phi %struct.LmlVec3f [ %delta, %entry ], [ %half, %halve ]
  %dir = call %struct.LmlVec3f %vec3_normalize_fn(%struct.LmlVec3f %dir0)
  %upn = call %struct.LmlVec3f %vec3_normalize_fn(%struct.LmlVec3f %up)
  %r0 = call %struct.LmlVec3f %vec3_cross_fn(%struct.LmlVec3f %upn, %struct.LmlVec3f %dir)
  %right = call %struct.LmlVec3f %vec3_normalize_fn(%struct.LmlVec3f %r0)
  %newup = call %struct.LmlVec3f %vec3_cross_fn(%struct.LmlVec3f %dir, %struct.LmlVec3f %right)
  %rx = extractvalue %struct.LmlVec3f %right, 0
  %ry = extractvalue %struct.LmlVec3f %right, 1
  %rz = extractvalue %struct.LmlVec3f %right, 2
  %ux = extractvalue %struct.LmlVec3f %newup, 0
  %uy = extractvalue %struct.LmlVec3f %newup, 1
  %uz = extractvalue %struct.LmlVec3f %newup, 2
  %dx = extractvalue %struct.LmlVec3f %dir, 0
  %dy = extractvalue %struct.LmlVec3f %dir, 1
  %dz = extractvalue %struct.LmlVec3f %dir, 2
  %px = extractvalue %struct.LmlVec3f %pos, 0
  %py = extractvalue %struct.LmlVec3f %pos, 1
  %pz = extractvalue %struct.LmlVec3f %pos, 2
  ; Invert only the camera basis. A residual threshold for the basis
  ; must not depend on the units chosen for the world position.
  %row0 = call %struct.LmlVec3f @lml_vec3_make(float %rx, float %ux, float %dx)
  %bp0 = getelementptr float, ptr %basis, i64 0
  store %struct.LmlVec3f %row0, ptr %bp0, align 4
  %row1 = call %struct.LmlVec3f @lml_vec3_make(float %ry, float %uy, float %dy)
  %bp1 = getelementptr float, ptr %basis, i64 3
  store %struct.LmlVec3f %row1, ptr %bp1, align 4
  %row2 = call %struct.LmlVec3f @lml_vec3_make(float %rz, float %uz, float %dz)
  %bp2 = getelementptr float, ptr %basis, i64 6
  store %struct.LmlVec3f %row2, ptr %bp2, align 4
  %invert = select i1 %comp, ptr @lml_mat3_invert_compensated, ptr @lml_mat3_invert
  %ok = call i32 %invert(ptr %basis, ptr %inverse)
  %valid = icmp ne i32 %ok, 0
  br i1 %valid, label %begin, label %fail
begin:
  ; [B p; 0 1] has inverse [B^-1 -B^-1*p; 0 1].
  %mi = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 1
  %tx = getelementptr float, ptr %mi, i64 3
  %ty = getelementptr float, ptr %mi, i64 7
  %tz = getelementptr float, ptr %mi, i64 11
  store float %px, ptr %tx, align 4
  store float %py, ptr %ty, align 4
  store float %pz, ptr %tz, align 4
  br label %rows
rows:
  %i = phi i64 [ 0, %begin ], [ %next, %write ]
  %j = mul i64 %i, 3
  %k = mul i64 %i, 4
  %src = getelementptr float, ptr %inverse, i64 %j
  %row = load %struct.LmlVec3f, ptr %src, align 4
  %x = extractvalue %struct.LmlVec3f %row, 0
  %y = extractvalue %struct.LmlVec3f %row, 1
  %z = extractvalue %struct.LmlVec3f %row, 2
  %direct = call float @matrix_dot3(float %x, float %px, float %y, float %py, float %z, float %pz)
  %fits = call i1 @finite_float(float %direct)
  br i1 %fits, label %write, label %retry
retry:
  ; A partial sum can overflow before the final term cancels it.
  ; Scale only that row so unrelated small translations remain intact.
  %small_x = fmul float %px, 0.25
  %small_y = fmul float %py, 0.25
  %small_z = fmul float %pz, 0.25
  %sum = call float @matrix_dot3(float %x, float %small_x, float %y, float %small_y, float %z, float %small_z)
  %restored = fmul float %sum, 4.0
  %finite = call i1 @finite_float(float %restored)
  br i1 %finite, label %write, label %fail
write:
  %offset = phi float [ %direct, %rows ], [ %restored, %retry ]
  %neg = fneg float %offset
  %mrow = getelementptr float, ptr %out, i64 %k
  %last = getelementptr float, ptr %mrow, i64 3
  store %struct.LmlVec3f %row, ptr %mrow, align 4
  store float %neg, ptr %last, align 4
  %orig = getelementptr float, ptr %basis, i64 %j
  %back = load %struct.LmlVec3f, ptr %orig, align 4
  %irow = getelementptr float, ptr %mi, i64 %k
  store %struct.LmlVec3f %back, ptr %irow, align 4
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 3
  br i1 %more, label %rows, label %done
done:
  %m3 = getelementptr float, ptr %out, i64 12
  %i3 = getelementptr float, ptr %mi, i64 12
  store [4 x float] [float 0.0, float 0.0, float 0.0, float 1.0], ptr %m3, align 4
  store [4 x float] [float 0.0, float 0.0, float 0.0, float 1.0], ptr %i3, align 4
  ret void
fail:
  call void @lml_xform_identity(ptr %out)
  ret void
}

; API: Build a view transform from position, target and nonparallel up direction. Supply separate transform storage.
define dso_local void @lml_xform_look_at(%struct.LmlVec3f %pos, %struct.LmlVec3f %look, %struct.LmlVec3f %up, ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  call void @xform_look_at_impl(i1 false, %struct.LmlVec3f %pos, %struct.LmlVec3f %look, %struct.LmlVec3f %up, ptr %out)
  ret void
}

; API: Use compensated geometry for a view transform. Keep target distinct from origin and up independent of the sight line.
define dso_local void @lml_xform_look_at_compensated(%struct.LmlVec3f %pos, %struct.LmlVec3f %look, %struct.LmlVec3f %up, ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  call void @xform_look_at_impl(i1 true, %struct.LmlVec3f %pos, %struct.LmlVec3f %look, %struct.LmlVec3f %up, ptr %out)
  ret void
}

; API: Construct a perspective transform with field of view in degrees and distinct positive near/far distances.
define dso_local void @lml_xform_perspective_fov_deg(float %fov_deg, float %n, float %f, ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  call void @perspective_impl(i1 false, float %fov_deg, float %n, float %f, ptr %out)
  ret void
}

define internal void @perspective_impl(i1 %single, float %fov_deg, float %n, float %f, ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  %near_ok = fcmp ogt float %n, 0.0
  %far_ok = fcmp ogt float %f, %n
  %finite = call i1 @finite_float(float %f)
  %lo = fcmp ogt float %fov_deg, 0.0
  %hi = fcmp olt float %fov_deg, 180.0
  %fov_ok = and i1 %lo, %hi
  %range = and i1 %near_ok, %far_ok
  %valid = and i1 %range, %finite
  %ok_args = and i1 %valid, %fov_ok
  br i1 %ok_args, label %build, label %fail
build:
  br i1 %single, label %native, label %wide
wide:
  %nd = fpext float %n to double
  %fd = fpext float %f to double
  %fmn = fsub double %fd, %nd
  %ratio = fdiv double %fd, %fmn
  %minus_n = fneg double %nd
  %offset = fmul double %minus_n, %ratio
  %ratio32 = fptrunc double %ratio to float
  %offset32 = fptrunc double %offset to float
  br label %project
native:
  %d = fsub float %f, %n
  %a = fdiv float %f, %d
  ; Preserve the usual rounding unless f*n loses range. The ratio is
  ; always at least one, so multiplying it by -n avoids that loss.
  %fn = fmul float %f, %n
  %normal = fcmp oge float %fn, f0x00800000
  %bounded = call i1 @finite_float(float %fn)
  %direct = and i1 %normal, %bounded
  %quotient = fdiv float %fn, %d
  %scaled = fmul float %a, %n
  %z = select i1 %direct, float %quotient, float %scaled
  %b = fneg float %z
  br label %project
project:
  %m22 = phi float [ %a, %native ], [ %ratio32, %wide ]
  %m23 = phi float [ %b, %native ], [ %offset32, %wide ]
  %rad = fmul float %fov_deg, f0x3C0EFA35
  %t = call float @lml_tanf(float %rad)
  %s = fdiv float 1.0, %t
  %reciprocal = fdiv float 1.0, %s
  %inv_scale = select i1 %single, float %reciprocal, float %t
  ; Invert the depth block [a b; 1 0] analytically. The other two
  ; diagonal entries have no coupling to the depth range.
  %inv_depth = fdiv float 1.0, %m23
  %inv_bias = fdiv float %m22, %m23
  %bias = fneg float %inv_bias
  %positive = fcmp ogt float %s, 0.0
  %scale_ok = call i1 @finite_float(float %s)
  %depth_ok = call i1 @finite_float(float %m23)
  %id_ok = call i1 @finite_float(float %inv_depth)
  %ib_ok = call i1 @finite_float(float %bias)
  %xy = and i1 %positive, %scale_ok
  %depth = and i1 %depth_ok, %id_ok
  %both = and i1 %xy, %depth
  %ok = and i1 %both, %ib_ok
  br i1 %ok, label %commit, label %fail
commit:
  store %struct.LmlTransform zeroinitializer, ptr %out, align 16
  %mi = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 1
  store float %s, ptr %out, align 4
  %m5 = getelementptr float, ptr %out, i64 5
  store float %s, ptr %m5, align 4
  %m10 = getelementptr float, ptr %out, i64 10
  store float %m22, ptr %m10, align 4
  %m11 = getelementptr float, ptr %out, i64 11
  store float %m23, ptr %m11, align 4
  %m14 = getelementptr float, ptr %out, i64 14
  store float 1.0, ptr %m14, align 4
  store float %inv_scale, ptr %mi, align 4
  %i5 = getelementptr float, ptr %mi, i64 5
  store float %inv_scale, ptr %i5, align 4
  %i11 = getelementptr float, ptr %mi, i64 11
  store float 1.0, ptr %i11, align 4
  %i14 = getelementptr float, ptr %mi, i64 14
  store float %inv_depth, ptr %i14, align 4
  %i15 = getelementptr float, ptr %mi, i64 15
  store float %bias, ptr %i15, align 4
  ret void
fail:
  call void @lml_xform_identity(ptr %out)
  ret void
}

; Opt-in compensated binary32 matrices. Adapted from pbrt-v4 util/math.h
; (Copyright 1998-2020 Matt Pharr, Wenzel Jakob and Greg Humphreys;
; 4x4 expansion via Google Ion). SPDX-License-Identifier: Apache-2.0
;
; Baseline x86_64 lacks FMA. llvm.fma would require a CRT symbol. Emulate
; only that primitive: binary64 holds a binary32 product exactly. TwoSum
; recovers the lost addend, then round-to-odd before narrowing prevents a
; double rounding at binary32 midpoints. No wider matrix accumulator.
define internal float @matrix_fma32(float %a, float %b, float %c) nounwind memory(none) {
entry:
  %x = fpext float %a to double
  %y = fpext float %b to double
  %z = fpext float %c to double
  %ab = fmul double %x, %y
  %s = fadd double %ab, %z
  %d = fsub double %s, %ab
  %back = fsub double %s, %d
  %e1 = fsub double %ab, %back
  %e2 = fsub double %z, %d
  %err = fadd double %e1, %e2
  %bits = bitcast double %s to i64
  %lsb = and i64 %bits, 1
  %even = icmp eq i64 %lsb, 0
  %lost = fcmp one double %err, 0.0
  %adjust = and i1 %even, %lost
  %eb = bitcast double %err to i64
  %sign = xor i64 %bits, %eb
  %closer = icmp slt i64 %sign, 0
  %dir = select i1 %closer, i64 -1, i64 1
  %offset = select i1 %adjust, i64 %dir, i64 0
  %rounded = add i64 %bits, %offset
  %odd = bitcast i64 %rounded to double
  %r = fptrunc double %odd to float
  ret float %r
}

declare float @lml_diff_of_products(float, float, float, float) nounwind memory(none)

; API: Compute a*b - c*d with a correction for rounding in the second product. Returns FP32.
define dso_local float @lml_diff_of_products_compensated(float %a, float %b, float %c, float %d) nounwind memory(none) {
entry:
  %cd = fmul float %c, %d
  ; A non-finite rounded product cannot supply a finite correction.
  ; Very small products can also lose all residual bits before addition.
  %abs = call float @llvm.fabs.f32(float %cd)
  %over = fcmp uge float %abs, +inf
  %tiny = fcmp olt float %abs, f0x00800000
  %cnz = fcmp one float %c, 0.0
  %dnz = fcmp one float %d, 0.0
  %nonzero = and i1 %cnz, %dnz
  %small = and i1 %tiny, %nonzero
  %risk = or i1 %over, %small
  br i1 %risk, label %wide, label %regular
wide:
  %value = call float @lml_diff_of_products(float %a, float %b, float %c, float %d)
  ret float %value
regular:
  %neg = fneg float %cd
  %v = call float @matrix_fma32(float %a, float %b, float %neg)
  %nc = fneg float %c
  %e = call float @matrix_fma32(float %nc, float %d, float %cd)
  %r = fadd float %v, %e
  ret float %r
}

%Product32 = type { float, float }

define internal %Product32 @matrix_product(float %a, float %b) nounwind memory(none) alwaysinline {
entry:
  %p = fmul float %a, %b
  %neg = fneg float %p
  %err = call float @matrix_fma32(float %a, float %b, float %neg)
  %v = insertvalue %Product32 poison, float %p, 0
  %r = insertvalue %Product32 %v, float %err, 1
  ret %Product32 %r
}

define internal %Product32 @matrix_prepend(float %a, float %b, %Product32 %tail) nounwind memory(none) alwaysinline {
entry:
  %p = call %Product32 @matrix_product(float %a, float %b)
  %x = extractvalue %Product32 %p, 0
  %y = extractvalue %Product32 %tail, 0
  %ex = extractvalue %Product32 %p, 1
  %ey = extractvalue %Product32 %tail, 1
  %s = fadd float %x, %y
  %d = fsub float %s, %x
  %back = fsub float %s, %d
  %e0 = fsub float %x, %back
  %e1 = fsub float %y, %d
  %e = fadd float %e0, %e1
  %et = fadd float %ey, %e
  %err = fadd float %ex, %et
  %v = insertvalue %Product32 poison, float %s, 0
  %r = insertvalue %Product32 %v, float %err, 1
  ret %Product32 %r
}

define internal float @matrix_dot3(float %a0, float %b0, float %a1, float %b1, float %a2, float %b2) nounwind memory(none) {
entry:
  %p2 = call %Product32 @matrix_product(float %a2, float %b2)
  %p1 = call %Product32 @matrix_prepend(float %a1, float %b1, %Product32 %p2)
  %p0 = call %Product32 @matrix_prepend(float %a0, float %b0, %Product32 %p1)
  %s = extractvalue %Product32 %p0, 0
  %err = extractvalue %Product32 %p0, 1
  %result = fadd float %s, %err
  ret float %result
}

define internal float @matrix_dot4(float %a0, float %b0, float %a1, float %b1, float %a2, float %b2, float %a3, float %b3) nounwind memory(none) {
entry:
  %p3 = call %Product32 @matrix_product(float %a3, float %b3)
  %p2 = call %Product32 @matrix_prepend(float %a2, float %b2, %Product32 %p3)
  %p1 = call %Product32 @matrix_prepend(float %a1, float %b1, %Product32 %p2)
  %p0 = call %Product32 @matrix_prepend(float %a0, float %b0, %Product32 %p1)
  %s = extractvalue %Product32 %p0, 0
  %err = extractvalue %Product32 %p0, 1
  %result = fadd float %s, %err
  ret float %result
}

define internal float @matrix_dot6(float %a0, float %b0, float %a1, float %b1, float %a2, float %b2, float %a3, float %b3, float %a4, float %b4, float %a5, float %b5) nounwind memory(none) {
entry:
  %p5 = call %Product32 @matrix_product(float %a5, float %b5)
  %p4 = call %Product32 @matrix_prepend(float %a4, float %b4, %Product32 %p5)
  %p3 = call %Product32 @matrix_prepend(float %a3, float %b3, %Product32 %p4)
  %p2 = call %Product32 @matrix_prepend(float %a2, float %b2, %Product32 %p3)
  %p1 = call %Product32 @matrix_prepend(float %a1, float %b1, %Product32 %p2)
  %p0 = call %Product32 @matrix_prepend(float %a0, float %b0, %Product32 %p1)
  %s = extractvalue %Product32 %p0, 0
  %err = extractvalue %Product32 %p0, 1
  %result = fadd float %s, %err
  ret float %result
}

; Stage the product: out may also be either input.
; API: Multiply row-major 3×3 matrices in argument order using compensated FP32 arithmetic. Supply separate output storage.
define dso_local void @lml_mat3_mul_compensated(ptr captures(none) %a, ptr captures(none) %b, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %tmp = alloca [9 x float], align 16
  br label %row
row:
  %i = phi i64 [ 0, %entry ], [ %inext, %advance ]
  %offset = mul i64 %i, 3
  %left = getelementptr float, ptr %a, i64 %offset
  br label %col
col:
  %j = phi i64 [ 0, %row ], [ %jnext, %col ]
  %right = getelementptr float, ptr %b, i64 %j
  %pa0 = getelementptr float, ptr %left, i64 0
  %pb0 = getelementptr float, ptr %right, i64 0
  %a0 = load float, ptr %pa0, align 4
  %b0 = load float, ptr %pb0, align 4
  %pa1 = getelementptr float, ptr %left, i64 1
  %pb1 = getelementptr float, ptr %right, i64 3
  %a1 = load float, ptr %pa1, align 4
  %b1 = load float, ptr %pb1, align 4
  %pa2 = getelementptr float, ptr %left, i64 2
  %pb2 = getelementptr float, ptr %right, i64 6
  %a2 = load float, ptr %pa2, align 4
  %b2 = load float, ptr %pb2, align 4
  %v = call float @matrix_dot3(float %a0, float %b0, float %a1, float %b1, float %a2, float %b2)
  %index = add i64 %offset, %j
  %slot = getelementptr float, ptr %tmp, i64 %index
  store float %v, ptr %slot, align 4
  %jnext = add i64 %j, 1
  %more = icmp ult i64 %jnext, 3
  br i1 %more, label %col, label %advance
advance:
  %inext = add i64 %i, 1
  %again = icmp ult i64 %inext, 3
  br i1 %again, label %row, label %done
done:
  call void @llvm.memcpy.p0.p0.i64(ptr %out, ptr %tmp, i64 36, i1 false)
  ret void
}

; API: Invert a 3×3 matrix with compensated FP32 arithmetic. Supply distinct output storage and check success before using the inverse.
define dso_local i32 @lml_mat3_invert_compensated(ptr captures(none) %m, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %candidate = alloca [9 x float], align 16
  %a = load [9 x float], ptr %m, align 4
  %m00 = extractvalue [9 x float] %a, 0
  %m01 = extractvalue [9 x float] %a, 1
  %m02 = extractvalue [9 x float] %a, 2
  %m10 = extractvalue [9 x float] %a, 3
  %m11 = extractvalue [9 x float] %a, 4
  %m12 = extractvalue [9 x float] %a, 5
  %m20 = extractvalue [9 x float] %a, 6
  %m21 = extractvalue [9 x float] %a, 7
  %m22 = extractvalue [9 x float] %a, 8
  %det = call float @mat3_det32(float %m00, float %m01, float %m02, float %m10, float %m11, float %m12, float %m20, float %m21, float %m22)
  %nz = fcmp one float %det, 0.0
  %finite = call i1 @finite_float(float %det)
  %ok = and i1 %nz, %finite
  br i1 %ok, label %solve, label %fail
solve:
  %scale = fdiv float 1.0, %det
  %v0 = call float @lml_diff_of_products_compensated(float %m11, float %m22, float %m12, float %m21)
  %r0 = fmul float %scale, %v0
  %v1 = call float @lml_diff_of_products_compensated(float %m21, float %m02, float %m22, float %m01)
  %r1 = fmul float %scale, %v1
  %v2 = call float @lml_diff_of_products_compensated(float %m01, float %m12, float %m02, float %m11)
  %r2 = fmul float %scale, %v2
  %v3 = call float @lml_diff_of_products_compensated(float %m12, float %m20, float %m10, float %m22)
  %r3 = fmul float %scale, %v3
  %v4 = call float @lml_diff_of_products_compensated(float %m22, float %m00, float %m20, float %m02)
  %r4 = fmul float %scale, %v4
  %v5 = call float @lml_diff_of_products_compensated(float %m02, float %m10, float %m00, float %m12)
  %r5 = fmul float %scale, %v5
  %v6 = call float @lml_diff_of_products_compensated(float %m10, float %m21, float %m11, float %m20)
  %r6 = fmul float %scale, %v6
  %v7 = call float @lml_diff_of_products_compensated(float %m20, float %m01, float %m21, float %m00)
  %r7 = fmul float %scale, %v7
  %v8 = call float @lml_diff_of_products_compensated(float %m00, float %m11, float %m01, float %m10)
  %r8 = fmul float %scale, %v8
  %dst0 = getelementptr float, ptr %candidate, i64 0
  store float %r0, ptr %dst0, align 4
  %dst1 = getelementptr float, ptr %candidate, i64 1
  store float %r1, ptr %dst1, align 4
  %dst2 = getelementptr float, ptr %candidate, i64 2
  store float %r2, ptr %dst2, align 4
  %dst3 = getelementptr float, ptr %candidate, i64 3
  store float %r3, ptr %dst3, align 4
  %dst4 = getelementptr float, ptr %candidate, i64 4
  store float %r4, ptr %dst4, align 4
  %dst5 = getelementptr float, ptr %candidate, i64 5
  store float %r5, ptr %dst5, align 4
  %dst6 = getelementptr float, ptr %candidate, i64 6
  store float %r6, ptr %dst6, align 4
  %dst7 = getelementptr float, ptr %candidate, i64 7
  store float %r7, ptr %dst7, align 4
  %dst8 = getelementptr float, ptr %candidate, i64 8
  store float %r8, ptr %dst8, align 4
  %result = call i32 @lml_matrix_checked_copy(ptr %m, ptr %candidate, ptr %out, i64 3, i1 false, double f0x3EB0000000000000)
  %valid = icmp ne i32 %result, 0
  br i1 %valid, label %done, label %fail
done:
  ret i32 1
fail:
  ; A determinant or a cofactor may be outside the binary32 range.
  %retry = call i32 @mat_invert(ptr %m, ptr %out, i64 3)
  ret i32 %retry
}

; Stage the product: out may also be either input.
; API: Multiply row-major 4×4 matrices in argument order using compensated FP32 arithmetic. Supply separate output storage.
define dso_local void @lml_mat4_mul_compensated(ptr captures(none) %a, ptr captures(none) %b, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %tmp = alloca [16 x float], align 16
  br label %row
row:
  %i = phi i64 [ 0, %entry ], [ %inext, %advance ]
  %offset = mul i64 %i, 4
  %left = getelementptr float, ptr %a, i64 %offset
  br label %col
col:
  %j = phi i64 [ 0, %row ], [ %jnext, %col ]
  %right = getelementptr float, ptr %b, i64 %j
  %pa0 = getelementptr float, ptr %left, i64 0
  %pb0 = getelementptr float, ptr %right, i64 0
  %a0 = load float, ptr %pa0, align 4
  %b0 = load float, ptr %pb0, align 4
  %pa1 = getelementptr float, ptr %left, i64 1
  %pb1 = getelementptr float, ptr %right, i64 4
  %a1 = load float, ptr %pa1, align 4
  %b1 = load float, ptr %pb1, align 4
  %pa2 = getelementptr float, ptr %left, i64 2
  %pb2 = getelementptr float, ptr %right, i64 8
  %a2 = load float, ptr %pa2, align 4
  %b2 = load float, ptr %pb2, align 4
  %pa3 = getelementptr float, ptr %left, i64 3
  %pb3 = getelementptr float, ptr %right, i64 12
  %a3 = load float, ptr %pa3, align 4
  %b3 = load float, ptr %pb3, align 4
  %v = call float @matrix_dot4(float %a0, float %b0, float %a1, float %b1, float %a2, float %b2, float %a3, float %b3)
  %index = add i64 %offset, %j
  %slot = getelementptr float, ptr %tmp, i64 %index
  store float %v, ptr %slot, align 4
  %jnext = add i64 %j, 1
  %more = icmp ult i64 %jnext, 4
  br i1 %more, label %col, label %advance
advance:
  %inext = add i64 %i, 1
  %again = icmp ult i64 %inext, 4
  br i1 %again, label %row, label %done
done:
  call void @llvm.memcpy.p0.p0.i64(ptr %out, ptr %tmp, i64 64, i1 false)
  ret void
}

; API: Invert a 4×4 matrix with compensated FP32 arithmetic. Supply distinct output storage and check success before using the inverse.
define dso_local i32 @lml_mat4_invert_compensated(ptr captures(none) %m, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %candidate = alloca [16 x float], align 16
  %a = load [16 x float], ptr %m, align 4
  %m00 = extractvalue [16 x float] %a, 0
  %m01 = extractvalue [16 x float] %a, 1
  %m02 = extractvalue [16 x float] %a, 2
  %m03 = extractvalue [16 x float] %a, 3
  %m10 = extractvalue [16 x float] %a, 4
  %m11 = extractvalue [16 x float] %a, 5
  %m12 = extractvalue [16 x float] %a, 6
  %m13 = extractvalue [16 x float] %a, 7
  %m20 = extractvalue [16 x float] %a, 8
  %m21 = extractvalue [16 x float] %a, 9
  %m22 = extractvalue [16 x float] %a, 10
  %m23 = extractvalue [16 x float] %a, 11
  %m30 = extractvalue [16 x float] %a, 12
  %m31 = extractvalue [16 x float] %a, 13
  %m32 = extractvalue [16 x float] %a, 14
  %m33 = extractvalue [16 x float] %a, 15
  %s0 = call float @lml_diff_of_products_compensated(float %m00, float %m11, float %m10, float %m01)
  %s1 = call float @lml_diff_of_products_compensated(float %m00, float %m12, float %m10, float %m02)
  %s2 = call float @lml_diff_of_products_compensated(float %m00, float %m13, float %m10, float %m03)
  %s3 = call float @lml_diff_of_products_compensated(float %m01, float %m12, float %m11, float %m02)
  %s4 = call float @lml_diff_of_products_compensated(float %m01, float %m13, float %m11, float %m03)
  %s5 = call float @lml_diff_of_products_compensated(float %m02, float %m13, float %m12, float %m03)
  %c0 = call float @lml_diff_of_products_compensated(float %m20, float %m31, float %m30, float %m21)
  %c1 = call float @lml_diff_of_products_compensated(float %m20, float %m32, float %m30, float %m22)
  %c2 = call float @lml_diff_of_products_compensated(float %m20, float %m33, float %m30, float %m23)
  %c3 = call float @lml_diff_of_products_compensated(float %m21, float %m32, float %m31, float %m22)
  %c4 = call float @lml_diff_of_products_compensated(float %m21, float %m33, float %m31, float %m23)
  %c5 = call float @lml_diff_of_products_compensated(float %m22, float %m33, float %m32, float %m23)
  %negs1 = fneg float %s1
  %negs4 = fneg float %s4
  %det = call float @matrix_dot6(float %s0, float %c5, float %negs1, float %c4, float %s2, float %c3, float %s3, float %c2, float %s5, float %c0, float %negs4, float %c1)
  %nz = fcmp one float %det, 0.0
  %finite = call i1 @finite_float(float %det)
  %ok = and i1 %nz, %finite
  br i1 %ok, label %solve, label %fail
solve:
  %scale = fdiv float 1.0, %det
  %negm12 = fneg float %m12
  %v0 = call float @matrix_dot3(float %m11, float %c5, float %m13, float %c3, float %negm12, float %c4)
  %r0 = fmul float %scale, %v0
  %negm01 = fneg float %m01
  %negm03 = fneg float %m03
  %v1 = call float @matrix_dot3(float %negm01, float %c5, float %m02, float %c4, float %negm03, float %c3)
  %r1 = fmul float %scale, %v1
  %negm32 = fneg float %m32
  %v2 = call float @matrix_dot3(float %m31, float %s5, float %m33, float %s3, float %negm32, float %s4)
  %r2 = fmul float %scale, %v2
  %negm21 = fneg float %m21
  %negm23 = fneg float %m23
  %v3 = call float @matrix_dot3(float %negm21, float %s5, float %m22, float %s4, float %negm23, float %s3)
  %r3 = fmul float %scale, %v3
  %negm10 = fneg float %m10
  %negm13 = fneg float %m13
  %v4 = call float @matrix_dot3(float %negm10, float %c5, float %m12, float %c2, float %negm13, float %c1)
  %r4 = fmul float %scale, %v4
  %negm02 = fneg float %m02
  %v5 = call float @matrix_dot3(float %m00, float %c5, float %m03, float %c1, float %negm02, float %c2)
  %r5 = fmul float %scale, %v5
  %negm30 = fneg float %m30
  %negm33 = fneg float %m33
  %v6 = call float @matrix_dot3(float %negm30, float %s5, float %m32, float %s2, float %negm33, float %s1)
  %r6 = fmul float %scale, %v6
  %negm22 = fneg float %m22
  %v7 = call float @matrix_dot3(float %m20, float %s5, float %m23, float %s1, float %negm22, float %s2)
  %r7 = fmul float %scale, %v7
  %negm11 = fneg float %m11
  %v8 = call float @matrix_dot3(float %m10, float %c4, float %m13, float %c0, float %negm11, float %c2)
  %r8 = fmul float %scale, %v8
  %negm00 = fneg float %m00
  %v9 = call float @matrix_dot3(float %negm00, float %c4, float %m01, float %c2, float %negm03, float %c0)
  %r9 = fmul float %scale, %v9
  %negm31 = fneg float %m31
  %v10 = call float @matrix_dot3(float %m30, float %s4, float %m33, float %s0, float %negm31, float %s2)
  %r10 = fmul float %scale, %v10
  %negm20 = fneg float %m20
  %v11 = call float @matrix_dot3(float %negm20, float %s4, float %m21, float %s2, float %negm23, float %s0)
  %r11 = fmul float %scale, %v11
  %v12 = call float @matrix_dot3(float %negm10, float %c3, float %m11, float %c1, float %negm12, float %c0)
  %r12 = fmul float %scale, %v12
  %v13 = call float @matrix_dot3(float %m00, float %c3, float %m02, float %c0, float %negm01, float %c1)
  %r13 = fmul float %scale, %v13
  %v14 = call float @matrix_dot3(float %negm30, float %s3, float %m31, float %s1, float %negm32, float %s0)
  %r14 = fmul float %scale, %v14
  %v15 = call float @matrix_dot3(float %m20, float %s3, float %m22, float %s0, float %negm21, float %s1)
  %r15 = fmul float %scale, %v15
  %dst0 = getelementptr float, ptr %candidate, i64 0
  store float %r0, ptr %dst0, align 4
  %dst1 = getelementptr float, ptr %candidate, i64 1
  store float %r1, ptr %dst1, align 4
  %dst2 = getelementptr float, ptr %candidate, i64 2
  store float %r2, ptr %dst2, align 4
  %dst3 = getelementptr float, ptr %candidate, i64 3
  store float %r3, ptr %dst3, align 4
  %dst4 = getelementptr float, ptr %candidate, i64 4
  store float %r4, ptr %dst4, align 4
  %dst5 = getelementptr float, ptr %candidate, i64 5
  store float %r5, ptr %dst5, align 4
  %dst6 = getelementptr float, ptr %candidate, i64 6
  store float %r6, ptr %dst6, align 4
  %dst7 = getelementptr float, ptr %candidate, i64 7
  store float %r7, ptr %dst7, align 4
  %dst8 = getelementptr float, ptr %candidate, i64 8
  store float %r8, ptr %dst8, align 4
  %dst9 = getelementptr float, ptr %candidate, i64 9
  store float %r9, ptr %dst9, align 4
  %dst10 = getelementptr float, ptr %candidate, i64 10
  store float %r10, ptr %dst10, align 4
  %dst11 = getelementptr float, ptr %candidate, i64 11
  store float %r11, ptr %dst11, align 4
  %dst12 = getelementptr float, ptr %candidate, i64 12
  store float %r12, ptr %dst12, align 4
  %dst13 = getelementptr float, ptr %candidate, i64 13
  store float %r13, ptr %dst13, align 4
  %dst14 = getelementptr float, ptr %candidate, i64 14
  store float %r14, ptr %dst14, align 4
  %dst15 = getelementptr float, ptr %candidate, i64 15
  store float %r15, ptr %dst15, align 4
  %result = call i32 @lml_matrix_checked_copy(ptr %m, ptr %candidate, ptr %out, i64 4, i1 false, double f0x3EB0000000000000)
  %valid = icmp ne i32 %result, 0
  br i1 %valid, label %done, label %fail
done:
  ret i32 1
fail:
  ; A determinant or a cofactor may be outside the binary32 range.
  %retry = call i32 @mat_invert(ptr %m, ptr %out, i64 4)
  ret i32 %retry
}

; API: Compose transforms using compensated dot products and the reversed inverse order. Use a distinct output transform.
define dso_local void @lml_xform_mul_compensated(ptr captures(none) %t1, ptr captures(none) %t2, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %m1 = getelementptr %struct.LmlTransform, ptr %t1, i64 0, i32 0
  %i1 = getelementptr %struct.LmlTransform, ptr %t1, i64 0, i32 1
  %m2 = getelementptr %struct.LmlTransform, ptr %t2, i64 0, i32 0
  %i2 = getelementptr %struct.LmlTransform, ptr %t2, i64 0, i32 1
  %mo = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 0
  %io = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 1
  call void @lml_mat4_mul_compensated(ptr %m1, ptr %m2, ptr %mo)
  call void @lml_mat4_mul_compensated(ptr %i2, ptr %i1, ptr %io)
  ret void
}

; Binary32 SumOfProducts and stable quadratic roots. The compensated
; discriminant uses two rounded FMAs, not a single exact dot product.
declare float @llvm.sqrt.f32(float)
declare float @llvm.copysign.f32(float, float)
declare double @llvm.sqrt.f64(double)
declare double @llvm.copysign.f64(double, double)

; API: Compute a*b + c*d with a correction for rounding in the second product. Returns FP32.
define dso_local float @lml_sum_of_products_compensated(float %a, float %b, float %c, float %d) nounwind memory(none) {
entry:
  %nc = fneg float %c
  %sum = call float @lml_diff_of_products_compensated(float %a, float %b, float %nc, float %d)
  ret float %sum
}

; API: Solve the real quadratic with a compensated discriminant. Use two float result slots only on success.
define dso_local i32 @lml_quadratic_compensated(float %a, float %b, float %c, ptr captures(none) %lo, ptr captures(none) %hi) nounwind memory(argmem: write) {
entry:
  %fa = call i1 @finite_float(float %a)
  %fb = call i1 @finite_float(float %b)
  %fc = call i1 @finite_float(float %c)
  %fab = and i1 %fa, %fb
  %valid = and i1 %fab, %fc
  br i1 %valid, label %solve, label %fail
solve:
  %linear = fcmp oeq float %a, 0.0
  br i1 %linear, label %line, label %quad
line:
  %nc = fneg float %c
  %t = fdiv float %nc, %b
  br label %validate
quad:
  %a4 = fmul float 4.0, %a
  %disc = call float @lml_diff_of_products_compensated(float %b, float %b, float %a4, float %c)
  ; A zero or subnormal difference can have lost its sign. Overflow of
  ; 4*a or either product can also hide two representable roots.
  %mag = call float @llvm.fabs.f32(float %disc)
  %normal = fcmp oge float %mag, f0x00800000
  %finite = fcmp olt float %mag, +inf
  %ordinary = and i1 %normal, %finite
  br i1 %ordinary, label %sign, label %wide
sign:
  %real = fcmp oge float %disc, 0.0
  br i1 %real, label %roots, label %fail
roots:
  %r = call float @llvm.sqrt.f32(float %disc)
  %rs = call float @llvm.copysign.f32(float %r, float %b)
  %br = fadd float %b, %rs
  %q = fmul float -0.5, %br
  %first = fdiv float %q, %a
  %second = fdiv float %c, %q
  br label %sort
wide:
  ; Both products of binary32 inputs are exact in binary64. Keep q in
  ; that format until after division, including for subnormal inputs.
  %ad = fpext float %a to double
  %bd = fpext float %b to double
  %cd = fpext float %c to double
  %bb = fmul double %bd, %bd
  %a4d = fmul double 4.0, %ad
  %ac = fmul double %a4d, %cd
  %delta = fsub double %bb, %ac
  %nonnegative = fcmp oge double %delta, 0.0
  br i1 %nonnegative, label %wide_roots, label %fail
wide_roots:
  %rd = call double @llvm.sqrt.f64(double %delta)
  %rsd = call double @llvm.copysign.f64(double %rd, double %bd)
  %sum = fadd double %bd, %rsd
  %qd = fmul double -0.5, %sum
  %xd = fdiv double %qd, %ad
  ; q = 0 only for a*x^2 = 0. Both roots then equal zero.
  %zero = fcmp oeq double %qd, 0.0
  %denom = select i1 %zero, double 1.0, double %qd
  %yd = fdiv double %cd, %denom
  %yd1 = select i1 %zero, double %xd, double %yd
  %narrow_x = fptrunc double %xd to float
  %narrow_y = fptrunc double %yd1 to float
  br label %sort
sort:
  %t0 = phi float [ %first, %roots ], [ %narrow_x, %wide_roots ]
  %other = phi float [ %second, %roots ], [ %narrow_y, %wide_roots ]
  %swap = fcmp ogt float %t0, %other
  %x = select i1 %swap, float %other, float %t0
  %y = select i1 %swap, float %t0, float %other
  br label %validate
validate:
  %u = phi float [ %t, %line ], [ %x, %sort ]
  %v = phi float [ %t, %line ], [ %y, %sort ]
  %fu = call i1 @finite_float(float %u)
  %fv = call i1 @finite_float(float %v)
  %ok = and i1 %fu, %fv
  br i1 %ok, label %commit, label %fail
commit:
  store float %u, ptr %lo, align 4
  store float %v, ptr %hi, align 4
  ret i32 1
fail:
  ret i32 0
}

; API: Construct the projection using FP32 intermediates. Pass degrees, not radians, and separate positive near and far planes.
define dso_local void @lml_xform_perspective_fov_deg_f32(float %fov_deg, float %n, float %f, ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  call void @perspective_impl(i1 true, float %fov_deg, float %n, float %f, ptr %out)
  ret void
}

define internal float @mat3_det32(float %m00, float %m01, float %m02, float %m10, float %m11, float %m12, float %m20, float %m21, float %m22) nounwind memory(none) {
entry:
  %minor12 = call float @lml_diff_of_products_compensated(float %m11, float %m22, float %m12, float %m21)
  %minor02 = call float @lml_diff_of_products_compensated(float %m10, float %m22, float %m12, float %m20)
  %minor01 = call float @lml_diff_of_products_compensated(float %m10, float %m21, float %m11, float %m20)
  %partial = call float @lml_diff_of_products_compensated(float %m00, float %minor12, float %m01, float %minor02)
  %det = call float @matrix_fma32(float %m02, float %minor01, float %partial)
  ret float %det
}

; API: Test orientation using a compensated 3×3 determinant. Zero does not imply an invertible transform.
define dso_local i32 @lml_mat4_swaps_handedness_compensated(ptr captures(none) %m) nounwind memory(argmem: read) {
entry:
  %a = load [16 x float], ptr %m, align 4
  %m00 = extractvalue [16 x float] %a, 0
  %m01 = extractvalue [16 x float] %a, 1
  %m02 = extractvalue [16 x float] %a, 2
  %m10 = extractvalue [16 x float] %a, 4
  %m11 = extractvalue [16 x float] %a, 5
  %m12 = extractvalue [16 x float] %a, 6
  %m20 = extractvalue [16 x float] %a, 8
  %m21 = extractvalue [16 x float] %a, 9
  %m22 = extractvalue [16 x float] %a, 10
  %det = call float @mat3_det32(float %m00, float %m01, float %m02, float %m10, float %m11, float %m12, float %m20, float %m21, float %m22)
  %abs = call float @llvm.fabs.f32(float %det)
  %normal = fcmp oge float %abs, f0x00800000
  %finite = fcmp olt float %abs, +inf
  %ok = and i1 %normal, %finite
  br i1 %ok, label %sign, label %wider
wider:
  %r64 = call i32 @lml_mat4_swaps_handedness(ptr %m)
  ret i32 %r64
sign:
  %swaps = fcmp olt float %det, 0.0
  %r = zext i1 %swaps to i32
  ret i32 %r
}

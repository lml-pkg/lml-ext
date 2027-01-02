; lml-ext/linalg (matrix_f64.ll) -- Portable Zero-CRT FP64 Mat3d, Mat4d, Transformd
; using pure IEEE-754 Veltkamp/Dekker TwoProd + TwoSum (no llvm.fma CRT symbol).

%struct.LmlVec3d = type { double, double, double }
%struct.LmlBounds3d = type { %struct.LmlVec3d, %struct.LmlVec3d }
%struct.LmlMat3d = type { [9 x double] }
%struct.LmlMat4d = type { [16 x double] }
%struct.LmlTransformd = type { %struct.LmlMat4d, %struct.LmlMat4d }

declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)
declare double @llvm.fabs.f64(double)
declare double @lml_diff_of_products_f64(double, double, double, double) memory(none)
declare void @lml_sincos(double, ptr captures(none), ptr captures(none))
declare double @lml_tan(double) memory(none)
declare %struct.LmlVec3d @lml_vec3_make_f64(double, double, double) memory(none)
declare %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d, double) memory(none)
declare %struct.LmlVec3d @lml_vec3_sub_f64(%struct.LmlVec3d, %struct.LmlVec3d) memory(none)
declare %struct.LmlVec3d @lml_vec3_cross_compensated_f64(%struct.LmlVec3d, %struct.LmlVec3d) memory(none)
declare %struct.LmlVec3d @lml_vec3_normalize_f64(%struct.LmlVec3d) memory(none)
declare %struct.LmlBounds3d @lml_bounds3_empty_f64() memory(none)
declare %struct.LmlBounds3d @lml_bounds3_union_pt_f64(%struct.LmlBounds3d, %struct.LmlVec3d) memory(none)

%Prod64 = type { double, double }

define internal i1 @finite_double(double %x) nounwind memory(none) alwaysinline {
entry:
  %ax = call double @llvm.fabs.f64(double %x)
  %ok = fcmp olt double %ax, f0x7FF0000000000000
  ret i1 %ok
}

define internal %Prod64 @mat_two_prod64(double %a, double %b) nounwind memory(none) alwaysinline {
entry:
  %p = fmul double %a, %b
  %ca = fmul double %a, 134217729.0
  %ca_d = fsub double %ca, %a
  %ah = fsub double %ca, %ca_d
  %al = fsub double %a, %ah
  %cb = fmul double %b, 134217729.0
  %cb_d = fsub double %cb, %b
  %bh = fsub double %cb, %cb_d
  %bl = fsub double %b, %bh
  %ahbh = fmul double %ah, %bh
  %e0 = fsub double %ahbh, %p
  %ahbl = fmul double %ah, %bl
  %e1 = fadd double %e0, %ahbl
  %albh = fmul double %al, %bh
  %e2 = fadd double %e1, %albh
  %albl = fmul double %al, %bl
  %err0 = fadd double %e2, %albl
  %bad = fcmp uno double %err0, %err0
  %err = select i1 %bad, double 0.0, double %err0
  %r0 = insertvalue %Prod64 poison, double %p, 0
  %r1 = insertvalue %Prod64 %r0, double %err, 1
  ret %Prod64 %r1
}

define internal %Prod64 @mat_prepend64(double %a, double %b, %Prod64 %tail) nounwind memory(none) alwaysinline {
entry:
  %p = call %Prod64 @mat_two_prod64(double %a, double %b)
  %x = extractvalue %Prod64 %p, 0
  %y = extractvalue %Prod64 %tail, 0
  %ex = extractvalue %Prod64 %p, 1
  %ey = extractvalue %Prod64 %tail, 1
  %s = fadd double %x, %y
  %d = fsub double %s, %x
  %back = fsub double %s, %d
  %e0 = fsub double %x, %back
  %e1 = fsub double %y, %d
  %e = fadd double %e0, %e1
  %et = fadd double %ey, %e
  %err = fadd double %ex, %et
  %v = insertvalue %Prod64 poison, double %s, 0
  %r = insertvalue %Prod64 %v, double %err, 1
  ret %Prod64 %r
}

define internal double @mat_finish64(%Prod64 %p) nounwind memory(none) alwaysinline {
entry:
  %s = extractvalue %Prod64 %p, 0
  %e = extractvalue %Prod64 %p, 1
  %bad = fcmp uno double %e, %e
  %sum = fadd double %s, %e
  %r = select i1 %bad, double %s, double %sum
  ret double %r
}

define internal double @mat_dot3_64(double %a0, double %b0, double %a1, double %b1, double %a2, double %b2) nounwind memory(none) {
entry:
  %p2 = call %Prod64 @mat_two_prod64(double %a2, double %b2)
  %p1 = call %Prod64 @mat_prepend64(double %a1, double %b1, %Prod64 %p2)
  %p0 = call %Prod64 @mat_prepend64(double %a0, double %b0, %Prod64 %p1)
  %r = call double @mat_finish64(%Prod64 %p0)
  ret double %r
}

define internal double @mat_dot4_64(double %a0, double %b0, double %a1, double %b1, double %a2, double %b2, double %a3, double %b3) nounwind memory(none) {
entry:
  %p3 = call %Prod64 @mat_two_prod64(double %a3, double %b3)
  %p2 = call %Prod64 @mat_prepend64(double %a2, double %b2, %Prod64 %p3)
  %p1 = call %Prod64 @mat_prepend64(double %a1, double %b1, %Prod64 %p2)
  %p0 = call %Prod64 @mat_prepend64(double %a0, double %b0, %Prod64 %p1)
  %r = call double @mat_finish64(%Prod64 %p0)
  ret double %r
}

define internal double @mat_dot6_64(double %a0, double %b0, double %a1, double %b1, double %a2, double %b2, double %a3, double %b3, double %a4, double %b4, double %a5, double %b5) nounwind memory(none) {
entry:
  %p5 = call %Prod64 @mat_two_prod64(double %a5, double %b5)
  %p4 = call %Prod64 @mat_prepend64(double %a4, double %b4, %Prod64 %p5)
  %p3 = call %Prod64 @mat_prepend64(double %a3, double %b3, %Prod64 %p4)
  %p2 = call %Prod64 @mat_prepend64(double %a2, double %b2, %Prod64 %p3)
  %p1 = call %Prod64 @mat_prepend64(double %a1, double %b1, %Prod64 %p2)
  %p0 = call %Prod64 @mat_prepend64(double %a0, double %b0, %Prod64 %p1)
  %r = call double @mat_finish64(%Prod64 %p0)
  ret double %r
}

define internal double @mat3_det64(double %m00, double %m01, double %m02, double %m10, double %m11, double %m12, double %m20, double %m21, double %m22) nounwind memory(none) {
entry:
  %minor12 = call double @lml_diff_of_products_f64(double %m11, double %m22, double %m12, double %m21)
  %minor02 = call double @lml_diff_of_products_f64(double %m10, double %m22, double %m12, double %m20)
  %minor01 = call double @lml_diff_of_products_f64(double %m10, double %m21, double %m11, double %m20)
  %neg_m01 = fneg double %m01
  %det = call double @mat_dot3_64(double %m00, double %minor12, double %neg_m01, double %minor02, double %m02, double %minor01)
  ret double %det
}

; API: FP64: Write the 3×3 double identity matrix.
define dso_local void @lml_mat3_identity_f64(ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  store [9 x double] [double 1.0, double 0.0, double 0.0, double 0.0, double 1.0, double 0.0, double 0.0, double 0.0, double 1.0], ptr %out, align 8
  ret void
}

; API: FP64: Multiply row-major 3×3 double matrices using compensated arithmetic.
define dso_local void @lml_mat3_mul_compensated_f64(ptr captures(none) %a, ptr captures(none) %b, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %tmp = alloca [9 x double], align 8
  br label %row
row:
  %i = phi i64 [ 0, %entry ], [ %inext, %advance ]
  %offset = mul i64 %i, 3
  %left = getelementptr double, ptr %a, i64 %offset
  br label %col
col:
  %j = phi i64 [ 0, %row ], [ %jnext, %col ]
  %right = getelementptr double, ptr %b, i64 %j
  %pa0 = getelementptr double, ptr %left, i64 0
  %pb0 = getelementptr double, ptr %right, i64 0
  %a0 = load double, ptr %pa0, align 8
  %b0 = load double, ptr %pb0, align 8
  %pa1 = getelementptr double, ptr %left, i64 1
  %pb1 = getelementptr double, ptr %right, i64 3
  %a1 = load double, ptr %pa1, align 8
  %b1 = load double, ptr %pb1, align 8
  %pa2 = getelementptr double, ptr %left, i64 2
  %pb2 = getelementptr double, ptr %right, i64 6
  %a2 = load double, ptr %pa2, align 8
  %b2 = load double, ptr %pb2, align 8
  %v = call double @mat_dot3_64(double %a0, double %b0, double %a1, double %b1, double %a2, double %b2)
  %index = add i64 %offset, %j
  %slot = getelementptr double, ptr %tmp, i64 %index
  store double %v, ptr %slot, align 8
  %jnext = add i64 %j, 1
  %more = icmp ult i64 %jnext, 3
  br i1 %more, label %col, label %advance
advance:
  %inext = add i64 %i, 1
  %again = icmp ult i64 %inext, 3
  br i1 %again, label %row, label %done
done:
  call void @llvm.memcpy.p0.p0.i64(ptr %out, ptr %tmp, i64 72, i1 false)
  ret void
}

declare hidden i32 @lml_matrix_checked_copy(ptr captures(none), ptr captures(none), ptr captures(none), i64, i1, double) nounwind memory(argmem: readwrite)
declare double @llvm.maxnum.f64(double, double)

; B = D^-1 A. A positive power of two per row protects products and
; Dekker splits without perturbing ordinary inputs. A 4x4 transform's
; orientation only needs the upper-left 3x3 (stride=4, n=3).
define internal void @scale_rows(ptr captures(none) %m, ptr captures(none) %scaled, ptr captures(none) %scales, i64 %stride, i64 %n) nounwind memory(argmem: readwrite) {
entry:
  br label %row
row:
  %r = phi i64 [ 0, %entry ], [ %rn, %advance ]
  %in_base = mul i64 %r, %stride
  %out_base = mul i64 %r, %n
  br label %peak
peak:
  %i = phi i64 [ 0, %row ], [ %in, %peak ]
  %hi = phi double [ f0x0010000000000000, %row ], [ %max, %peak ]
  %idx = add i64 %in_base, %i
  %src = getelementptr double, ptr %m, i64 %idx
  %v = load double, ptr %src, align 8
  %a = call double @llvm.fabs.f64(double %v)
  %max = call double @llvm.maxnum.f64(double %hi, double %a)
  %in = add i64 %i, 1
  %more = icmp ult i64 %in, %n
  br i1 %more, label %peak, label %factor
factor:
  %bits = bitcast double %max to i64
  %exponent = and i64 %bits, 9218868437227405312
  %scale = bitcast i64 %exponent to double
  %sp = getelementptr double, ptr %scales, i64 %r
  store double %scale, ptr %sp, align 8
  br label %copy
copy:
  %c = phi i64 [ 0, %factor ], [ %cn, %copy ]
  %si = add i64 %in_base, %c
  %di = add i64 %out_base, %c
  %p = getelementptr double, ptr %m, i64 %si
  %q = getelementptr double, ptr %scaled, i64 %di
  %x = load double, ptr %p, align 8
  %b = fdiv double %x, %scale
  store double %b, ptr %q, align 8
  %cn = add i64 %c, 1
  %again = icmp ult i64 %cn, %n
  br i1 %again, label %copy, label %advance
advance:
  %rn = add i64 %r, 1
  %next = icmp ult i64 %rn, %n
  br i1 %next, label %row, label %done
done:
  ret void
}

; Scaled Gauss-Jordan fallback in binary64 (n = 3 or 4) for compensated inversion.
define internal i32 @mat_invert_f64(ptr captures(none) %m, ptr captures(none) %out, i64 %n) nounwind memory(argmem: readwrite) {
entry:
  %aug = alloca [32 x double], align 16
  %scales = alloca [4 x double], align 8
  %candidate = alloca [16 x double], align 16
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
  %sp = getelementptr double, ptr %m, i64 %src_i
  %dv = load double, ptr %sp, align 8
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
  %sing = fcmp ule double %best_v1, f0x3D10000000000000
  br i1 %sing, label %fail, label %chk_swap
fail:
  ret i32 0
chk_swap:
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
  %sr4 = mul i64 %sr, %n
  %oi = add i64 %sr4, %sc2
  %fits = call i1 @finite_double(double %av)
  br i1 %fits, label %stage, label %fail
stage:
  %op = getelementptr double, ptr %candidate, i64 %oi
  store double %av, ptr %op, align 8
  %sc2_1 = add i64 %sc2, 1
  %sc2m = icmp ult i64 %sc2_1, %n
  br i1 %sc2m, label %sc2_loop, label %sr_next
sr_next:
  %sr1 = add i64 %sr, 1
  %srm = icmp ult i64 %sr1, %n
  br i1 %srm, label %sr_loop, label %check_row

check_row:
  %result = call i32 @lml_matrix_checked_copy(ptr %m, ptr %candidate, ptr %out, i64 %n, i1 true, double f0x3E10000000000000)
  ret i32 %result
}

; API: FP64: Invert a 3×3 double matrix with compensated arithmetic. Returns 1 on success.
define dso_local i32 @lml_mat3_invert_compensated_f64(ptr captures(none) %m, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %candidate = alloca [9 x double], align 16
  %scaled = alloca [9 x double], align 16
  %scales = alloca [3 x double], align 8
  call void @scale_rows(ptr %m, ptr %scaled, ptr %scales, i64 3, i64 3)
  %a = load [9 x double], ptr %scaled, align 8
  %m00 = extractvalue [9 x double] %a, 0
  %m01 = extractvalue [9 x double] %a, 1
  %m02 = extractvalue [9 x double] %a, 2
  %m10 = extractvalue [9 x double] %a, 3
  %m11 = extractvalue [9 x double] %a, 4
  %m12 = extractvalue [9 x double] %a, 5
  %m20 = extractvalue [9 x double] %a, 6
  %m21 = extractvalue [9 x double] %a, 7
  %m22 = extractvalue [9 x double] %a, 8
  %det = call double @mat3_det64(double %m00, double %m01, double %m02, double %m10, double %m11, double %m12, double %m20, double %m21, double %m22)
  %nz = fcmp one double %det, 0.0
  %finite = call i1 @finite_double(double %det)
  %ok = and i1 %nz, %finite
  br i1 %ok, label %solve, label %fail
solve:
  %scale = fdiv double 1.0, %det
  %v0 = call double @lml_diff_of_products_f64(double %m11, double %m22, double %m12, double %m21)
  %r0 = fmul double %scale, %v0
  %v1 = call double @lml_diff_of_products_f64(double %m21, double %m02, double %m22, double %m01)
  %r1 = fmul double %scale, %v1
  %v2 = call double @lml_diff_of_products_f64(double %m01, double %m12, double %m02, double %m11)
  %r2 = fmul double %scale, %v2
  %v3 = call double @lml_diff_of_products_f64(double %m12, double %m20, double %m10, double %m22)
  %r3 = fmul double %scale, %v3
  %v4 = call double @lml_diff_of_products_f64(double %m22, double %m00, double %m20, double %m02)
  %r4 = fmul double %scale, %v4
  %v5 = call double @lml_diff_of_products_f64(double %m02, double %m10, double %m00, double %m12)
  %r5 = fmul double %scale, %v5
  %v6 = call double @lml_diff_of_products_f64(double %m10, double %m21, double %m11, double %m20)
  %r6 = fmul double %scale, %v6
  %v7 = call double @lml_diff_of_products_f64(double %m20, double %m01, double %m21, double %m00)
  %r7 = fmul double %scale, %v7
  %v8 = call double @lml_diff_of_products_f64(double %m00, double %m11, double %m01, double %m10)
  %r8 = fmul double %scale, %v8
  ; A^-1 = B^-1 D^-1: undo row scaling on the columns.
  %sp0 = getelementptr double, ptr %scales, i64 0
  %sc0 = load double, ptr %sp0, align 8
  %sp1 = getelementptr double, ptr %scales, i64 1
  %sc1 = load double, ptr %sp1, align 8
  %sp2 = getelementptr double, ptr %scales, i64 2
  %sc2 = load double, ptr %sp2, align 8
  %unscaled0 = fdiv double %r0, %sc0
  %dst0 = getelementptr double, ptr %candidate, i64 0
  store double %unscaled0, ptr %dst0, align 8
  %unscaled1 = fdiv double %r1, %sc1
  %dst1 = getelementptr double, ptr %candidate, i64 1
  store double %unscaled1, ptr %dst1, align 8
  %unscaled2 = fdiv double %r2, %sc2
  %dst2 = getelementptr double, ptr %candidate, i64 2
  store double %unscaled2, ptr %dst2, align 8
  %unscaled3 = fdiv double %r3, %sc0
  %dst3 = getelementptr double, ptr %candidate, i64 3
  store double %unscaled3, ptr %dst3, align 8
  %unscaled4 = fdiv double %r4, %sc1
  %dst4 = getelementptr double, ptr %candidate, i64 4
  store double %unscaled4, ptr %dst4, align 8
  %unscaled5 = fdiv double %r5, %sc2
  %dst5 = getelementptr double, ptr %candidate, i64 5
  store double %unscaled5, ptr %dst5, align 8
  %unscaled6 = fdiv double %r6, %sc0
  %dst6 = getelementptr double, ptr %candidate, i64 6
  store double %unscaled6, ptr %dst6, align 8
  %unscaled7 = fdiv double %r7, %sc1
  %dst7 = getelementptr double, ptr %candidate, i64 7
  store double %unscaled7, ptr %dst7, align 8
  %unscaled8 = fdiv double %r8, %sc2
  %dst8 = getelementptr double, ptr %candidate, i64 8
  store double %unscaled8, ptr %dst8, align 8
  %result = call i32 @lml_matrix_checked_copy(ptr %m, ptr %candidate, ptr %out, i64 3, i1 true, double f0x3E10000000000000)
  %valid = icmp ne i32 %result, 0
  br i1 %valid, label %done, label %fail
done:
  ret i32 1
fail:
  %retry = call i32 @mat_invert_f64(ptr %m, ptr %out, i64 3)
  ret i32 %retry
}

; API: FP64: Multiply a row-major 3×3 double matrix by a double 3-vector.
define dso_local %struct.LmlVec3d @lml_mat3_mul_vec3_f64(ptr captures(none) %m, %struct.LmlVec3d %v) nounwind memory(argmem: read) {
entry:
  %a = load [9 x double], ptr %m, align 8
  %vx = extractvalue %struct.LmlVec3d %v, 0
  %vy = extractvalue %struct.LmlVec3d %v, 1
  %vz = extractvalue %struct.LmlVec3d %v, 2
  %m00 = extractvalue [9 x double] %a, 0
  %m01 = extractvalue [9 x double] %a, 1
  %m02 = extractvalue [9 x double] %a, 2
  %m10 = extractvalue [9 x double] %a, 3
  %m11 = extractvalue [9 x double] %a, 4
  %m12 = extractvalue [9 x double] %a, 5
  %m20 = extractvalue [9 x double] %a, 6
  %m21 = extractvalue [9 x double] %a, 7
  %m22 = extractvalue [9 x double] %a, 8
  %x = call double @mat_dot3_64(double %m00, double %vx, double %m01, double %vy, double %m02, double %vz)
  %y = call double @mat_dot3_64(double %m10, double %vx, double %m11, double %vy, double %m12, double %vz)
  %z = call double @mat_dot3_64(double %m20, double %vx, double %m21, double %vy, double %m22, double %vz)
  %r = call %struct.LmlVec3d @lml_vec3_make_f64(double %x, double %y, double %z)
  ret %struct.LmlVec3d %r
}

; API: FP64: Write the 4×4 double identity matrix.
define dso_local void @lml_mat4_identity_f64(ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  call void @llvm.memset.p0.i64(ptr %out, i8 0, i64 128, i1 false)
  %p0 = getelementptr double, ptr %out, i64 0
  %p5 = getelementptr double, ptr %out, i64 5
  %p10 = getelementptr double, ptr %out, i64 10
  %p15 = getelementptr double, ptr %out, i64 15
  store double 1.0, ptr %p0, align 8
  store double 1.0, ptr %p5, align 8
  store double 1.0, ptr %p10, align 8
  store double 1.0, ptr %p15, align 8
  ret void
}

; API: FP64: Write the transpose of a 4×4 double matrix (safe for in-place aliasing).
define dso_local void @lml_mat4_transpose_f64(ptr captures(none) %m, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %tmp = alloca [16 x double], align 8
  br label %row
row:
  %i = phi i64 [ 0, %entry ], [ %inext, %adv ]
  br label %col
col:
  %j = phi i64 [ 0, %row ], [ %jnext, %col ]
  %si0 = mul i64 %i, 4
  %si = add i64 %si0, %j
  %di0 = mul i64 %j, 4
  %di = add i64 %di0, %i
  %sp = getelementptr double, ptr %m, i64 %si
  %dp = getelementptr double, ptr %tmp, i64 %di
  %v = load double, ptr %sp, align 8
  store double %v, ptr %dp, align 8
  %jnext = add i64 %j, 1
  %more = icmp ult i64 %jnext, 4
  br i1 %more, label %col, label %adv
adv:
  %inext = add i64 %i, 1
  %again = icmp ult i64 %inext, 4
  br i1 %again, label %row, label %done
done:
  call void @llvm.memcpy.p0.p0.i64(ptr %out, ptr %tmp, i64 128, i1 false)
  ret void
}

; API: FP64: Multiply row-major 4×4 double matrices using compensated arithmetic.
define dso_local void @lml_mat4_mul_compensated_f64(ptr captures(none) %a, ptr captures(none) %b, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %tmp = alloca [16 x double], align 8
  br label %row
row:
  %i = phi i64 [ 0, %entry ], [ %inext, %advance ]
  %offset = mul i64 %i, 4
  %left = getelementptr double, ptr %a, i64 %offset
  br label %col
col:
  %j = phi i64 [ 0, %row ], [ %jnext, %col ]
  %right = getelementptr double, ptr %b, i64 %j
  %pa0 = getelementptr double, ptr %left, i64 0
  %pb0 = getelementptr double, ptr %right, i64 0
  %a0 = load double, ptr %pa0, align 8
  %b0 = load double, ptr %pb0, align 8
  %pa1 = getelementptr double, ptr %left, i64 1
  %pb1 = getelementptr double, ptr %right, i64 4
  %a1 = load double, ptr %pa1, align 8
  %b1 = load double, ptr %pb1, align 8
  %pa2 = getelementptr double, ptr %left, i64 2
  %pb2 = getelementptr double, ptr %right, i64 8
  %a2 = load double, ptr %pa2, align 8
  %b2 = load double, ptr %pb2, align 8
  %pa3 = getelementptr double, ptr %left, i64 3
  %pb3 = getelementptr double, ptr %right, i64 12
  %a3 = load double, ptr %pa3, align 8
  %b3 = load double, ptr %pb3, align 8
  %v = call double @mat_dot4_64(double %a0, double %b0, double %a1, double %b1, double %a2, double %b2, double %a3, double %b3)
  %index = add i64 %offset, %j
  %slot = getelementptr double, ptr %tmp, i64 %index
  store double %v, ptr %slot, align 8
  %jnext = add i64 %j, 1
  %more = icmp ult i64 %jnext, 4
  br i1 %more, label %col, label %advance
advance:
  %inext = add i64 %i, 1
  %again = icmp ult i64 %inext, 4
  br i1 %again, label %row, label %done
done:
  call void @llvm.memcpy.p0.p0.i64(ptr %out, ptr %tmp, i64 128, i1 false)
  ret void
}

; API: FP64: Invert a 4×4 double matrix with compensated arithmetic. Returns 1 on success.
define dso_local i32 @lml_mat4_invert_compensated_f64(ptr captures(none) %m, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %candidate = alloca [16 x double], align 16
  %scaled = alloca [16 x double], align 16
  %scales = alloca [4 x double], align 8
  call void @scale_rows(ptr %m, ptr %scaled, ptr %scales, i64 4, i64 4)
  %a = load [16 x double], ptr %scaled, align 8
  %m00 = extractvalue [16 x double] %a, 0
  %m01 = extractvalue [16 x double] %a, 1
  %m02 = extractvalue [16 x double] %a, 2
  %m03 = extractvalue [16 x double] %a, 3
  %m10 = extractvalue [16 x double] %a, 4
  %m11 = extractvalue [16 x double] %a, 5
  %m12 = extractvalue [16 x double] %a, 6
  %m13 = extractvalue [16 x double] %a, 7
  %m20 = extractvalue [16 x double] %a, 8
  %m21 = extractvalue [16 x double] %a, 9
  %m22 = extractvalue [16 x double] %a, 10
  %m23 = extractvalue [16 x double] %a, 11
  %m30 = extractvalue [16 x double] %a, 12
  %m31 = extractvalue [16 x double] %a, 13
  %m32 = extractvalue [16 x double] %a, 14
  %m33 = extractvalue [16 x double] %a, 15
  %s0 = call double @lml_diff_of_products_f64(double %m00, double %m11, double %m10, double %m01)
  %s1 = call double @lml_diff_of_products_f64(double %m00, double %m12, double %m10, double %m02)
  %s2 = call double @lml_diff_of_products_f64(double %m00, double %m13, double %m10, double %m03)
  %s3 = call double @lml_diff_of_products_f64(double %m01, double %m12, double %m11, double %m02)
  %s4 = call double @lml_diff_of_products_f64(double %m01, double %m13, double %m11, double %m03)
  %s5 = call double @lml_diff_of_products_f64(double %m02, double %m13, double %m12, double %m03)
  %c0 = call double @lml_diff_of_products_f64(double %m20, double %m31, double %m30, double %m21)
  %c1 = call double @lml_diff_of_products_f64(double %m20, double %m32, double %m30, double %m22)
  %c2 = call double @lml_diff_of_products_f64(double %m20, double %m33, double %m30, double %m23)
  %c3 = call double @lml_diff_of_products_f64(double %m21, double %m32, double %m31, double %m22)
  %c4 = call double @lml_diff_of_products_f64(double %m21, double %m33, double %m31, double %m23)
  %c5 = call double @lml_diff_of_products_f64(double %m22, double %m33, double %m32, double %m23)
  %negs1 = fneg double %s1
  %negs4 = fneg double %s4
  %det = call double @mat_dot6_64(double %s0, double %c5, double %negs1, double %c4, double %s2, double %c3, double %s3, double %c2, double %s5, double %c0, double %negs4, double %c1)
  %nz = fcmp one double %det, 0.0
  %finite = call i1 @finite_double(double %det)
  %ok = and i1 %nz, %finite
  br i1 %ok, label %solve, label %fail
solve:
  %scale = fdiv double 1.0, %det
  %negm12 = fneg double %m12
  %v0 = call double @mat_dot3_64(double %m11, double %c5, double %m13, double %c3, double %negm12, double %c4)
  %r0 = fmul double %scale, %v0
  %negm01 = fneg double %m01
  %negm03 = fneg double %m03
  %v1 = call double @mat_dot3_64(double %negm01, double %c5, double %m02, double %c4, double %negm03, double %c3)
  %r1 = fmul double %scale, %v1
  %negm32 = fneg double %m32
  %v2 = call double @mat_dot3_64(double %m31, double %s5, double %m33, double %s3, double %negm32, double %s4)
  %r2 = fmul double %scale, %v2
  %negm21 = fneg double %m21
  %negm23 = fneg double %m23
  %v3 = call double @mat_dot3_64(double %negm21, double %s5, double %m22, double %s4, double %negm23, double %s3)
  %r3 = fmul double %scale, %v3
  %negm10 = fneg double %m10
  %negm13 = fneg double %m13
  %v4 = call double @mat_dot3_64(double %negm10, double %c5, double %m12, double %c2, double %negm13, double %c1)
  %r4 = fmul double %scale, %v4
  %negm02 = fneg double %m02
  %v5 = call double @mat_dot3_64(double %m00, double %c5, double %m03, double %c1, double %negm02, double %c2)
  %r5 = fmul double %scale, %v5
  %negm30 = fneg double %m30
  %negm33 = fneg double %m33
  %v6 = call double @mat_dot3_64(double %negm30, double %s5, double %m32, double %s2, double %negm33, double %s1)
  %r6 = fmul double %scale, %v6
  %negm22 = fneg double %m22
  %v7 = call double @mat_dot3_64(double %m20, double %s5, double %m23, double %s1, double %negm22, double %s2)
  %r7 = fmul double %scale, %v7
  %negm11 = fneg double %m11
  %v8 = call double @mat_dot3_64(double %m10, double %c4, double %m13, double %c0, double %negm11, double %c2)
  %r8 = fmul double %scale, %v8
  %negm00 = fneg double %m00
  %v9 = call double @mat_dot3_64(double %negm00, double %c4, double %m01, double %c2, double %negm03, double %c0)
  %r9 = fmul double %scale, %v9
  %negm31 = fneg double %m31
  %v10 = call double @mat_dot3_64(double %m30, double %s4, double %m33, double %s0, double %negm31, double %s2)
  %r10 = fmul double %scale, %v10
  %negm20 = fneg double %m20
  %v11 = call double @mat_dot3_64(double %negm20, double %s4, double %m21, double %s2, double %negm23, double %s0)
  %r11 = fmul double %scale, %v11
  %v12 = call double @mat_dot3_64(double %negm10, double %c3, double %m11, double %c1, double %negm12, double %c0)
  %r12 = fmul double %scale, %v12
  %v13 = call double @mat_dot3_64(double %m00, double %c3, double %m02, double %c0, double %negm01, double %c1)
  %r13 = fmul double %scale, %v13
  %v14 = call double @mat_dot3_64(double %negm30, double %s3, double %m31, double %s1, double %negm32, double %s0)
  %r14 = fmul double %scale, %v14
  %v15 = call double @mat_dot3_64(double %m20, double %s3, double %m22, double %s0, double %negm21, double %s1)
  %r15 = fmul double %scale, %v15
  ; A^-1 = B^-1 D^-1: undo row scaling on the columns.
  %sp0 = getelementptr double, ptr %scales, i64 0
  %sc0 = load double, ptr %sp0, align 8
  %sp1 = getelementptr double, ptr %scales, i64 1
  %sc1 = load double, ptr %sp1, align 8
  %sp2 = getelementptr double, ptr %scales, i64 2
  %sc2 = load double, ptr %sp2, align 8
  %sp3 = getelementptr double, ptr %scales, i64 3
  %sc3 = load double, ptr %sp3, align 8
  %unscaled0 = fdiv double %r0, %sc0
  %dst0 = getelementptr double, ptr %candidate, i64 0
  store double %unscaled0, ptr %dst0, align 8
  %unscaled1 = fdiv double %r1, %sc1
  %dst1 = getelementptr double, ptr %candidate, i64 1
  store double %unscaled1, ptr %dst1, align 8
  %unscaled2 = fdiv double %r2, %sc2
  %dst2 = getelementptr double, ptr %candidate, i64 2
  store double %unscaled2, ptr %dst2, align 8
  %unscaled3 = fdiv double %r3, %sc3
  %dst3 = getelementptr double, ptr %candidate, i64 3
  store double %unscaled3, ptr %dst3, align 8
  %unscaled4 = fdiv double %r4, %sc0
  %dst4 = getelementptr double, ptr %candidate, i64 4
  store double %unscaled4, ptr %dst4, align 8
  %unscaled5 = fdiv double %r5, %sc1
  %dst5 = getelementptr double, ptr %candidate, i64 5
  store double %unscaled5, ptr %dst5, align 8
  %unscaled6 = fdiv double %r6, %sc2
  %dst6 = getelementptr double, ptr %candidate, i64 6
  store double %unscaled6, ptr %dst6, align 8
  %unscaled7 = fdiv double %r7, %sc3
  %dst7 = getelementptr double, ptr %candidate, i64 7
  store double %unscaled7, ptr %dst7, align 8
  %unscaled8 = fdiv double %r8, %sc0
  %dst8 = getelementptr double, ptr %candidate, i64 8
  store double %unscaled8, ptr %dst8, align 8
  %unscaled9 = fdiv double %r9, %sc1
  %dst9 = getelementptr double, ptr %candidate, i64 9
  store double %unscaled9, ptr %dst9, align 8
  %unscaled10 = fdiv double %r10, %sc2
  %dst10 = getelementptr double, ptr %candidate, i64 10
  store double %unscaled10, ptr %dst10, align 8
  %unscaled11 = fdiv double %r11, %sc3
  %dst11 = getelementptr double, ptr %candidate, i64 11
  store double %unscaled11, ptr %dst11, align 8
  %unscaled12 = fdiv double %r12, %sc0
  %dst12 = getelementptr double, ptr %candidate, i64 12
  store double %unscaled12, ptr %dst12, align 8
  %unscaled13 = fdiv double %r13, %sc1
  %dst13 = getelementptr double, ptr %candidate, i64 13
  store double %unscaled13, ptr %dst13, align 8
  %unscaled14 = fdiv double %r14, %sc2
  %dst14 = getelementptr double, ptr %candidate, i64 14
  store double %unscaled14, ptr %dst14, align 8
  %unscaled15 = fdiv double %r15, %sc3
  %dst15 = getelementptr double, ptr %candidate, i64 15
  store double %unscaled15, ptr %dst15, align 8
  %result = call i32 @lml_matrix_checked_copy(ptr %m, ptr %candidate, ptr %out, i64 4, i1 true, double f0x3E10000000000000)
  %valid = icmp ne i32 %result, 0
  br i1 %valid, label %done, label %fail
done:
  ret i32 1
fail:
  %retry = call i32 @mat_invert_f64(ptr %m, ptr %out, i64 4)
  ret i32 %retry
}

; API: FP64: Transform a double point (w=1) by a 4×4 matrix with homogeneous divide.
define dso_local %struct.LmlVec3d @lml_mat4_apply_point_f64(ptr captures(none) %m, %struct.LmlVec3d %p) nounwind memory(argmem: read) {
entry:
  %a = load [16 x double], ptr %m, align 8
  %px = extractvalue %struct.LmlVec3d %p, 0
  %py = extractvalue %struct.LmlVec3d %p, 1
  %pz = extractvalue %struct.LmlVec3d %p, 2
  %x0 = extractvalue [16 x double] %a, 0
  %x1 = extractvalue [16 x double] %a, 1
  %x2 = extractvalue [16 x double] %a, 2
  %x3 = extractvalue [16 x double] %a, 3
  %y0 = extractvalue [16 x double] %a, 4
  %y1 = extractvalue [16 x double] %a, 5
  %y2 = extractvalue [16 x double] %a, 6
  %y3 = extractvalue [16 x double] %a, 7
  %z0 = extractvalue [16 x double] %a, 8
  %z1 = extractvalue [16 x double] %a, 9
  %z2 = extractvalue [16 x double] %a, 10
  %z3 = extractvalue [16 x double] %a, 11
  %w0 = extractvalue [16 x double] %a, 12
  %w1 = extractvalue [16 x double] %a, 13
  %w2 = extractvalue [16 x double] %a, 14
  %w3 = extractvalue [16 x double] %a, 15
  %xp0 = fmul double %x0, %px
  %xp1 = fmul double %x1, %py
  %xp2 = fmul double %x2, %pz
  %xp = fadd double %xp0, %xp1
  %xpa = fadd double %xp, %xp2
  %xpf = fadd double %xpa, %x3
  %yp0 = fmul double %y0, %px
  %yp1 = fmul double %y1, %py
  %yp2 = fmul double %y2, %pz
  %yp = fadd double %yp0, %yp1
  %ypa = fadd double %yp, %yp2
  %ypf = fadd double %ypa, %y3
  %zp0 = fmul double %z0, %px
  %zp1 = fmul double %z1, %py
  %zp2 = fmul double %z2, %pz
  %zp = fadd double %zp0, %zp1
  %zpa = fadd double %zp, %zp2
  %zpf = fadd double %zpa, %z3
  %wp0 = fmul double %w0, %px
  %wp1 = fmul double %w1, %py
  %wp2 = fmul double %w2, %pz
  %wp = fadd double %wp0, %wp1
  %wpa = fadd double %wp, %wp2
  %wpf = fadd double %wpa, %w3
  %is1 = fcmp oeq double %wpf, 1.0
  br i1 %is1, label %ret_direct, label %do_div
ret_direct:
  %rd = call %struct.LmlVec3d @lml_vec3_make_f64(double %xpf, double %ypf, double %zpf)
  ret %struct.LmlVec3d %rd
do_div:
  %inv = fdiv double 1.0, %wpf
  %rx = fmul double %xpf, %inv
  %ry = fmul double %ypf, %inv
  %rz = fmul double %zpf, %inv
  %r = call %struct.LmlVec3d @lml_vec3_make_f64(double %rx, double %ry, double %rz)
  ret %struct.LmlVec3d %r
}

; API: FP64: Transform a double direction (w=0) by the upper-left 3×3 block of a 4×4 matrix.
define dso_local %struct.LmlVec3d @lml_mat4_apply_vec_f64(ptr captures(none) %m, %struct.LmlVec3d %v) nounwind memory(argmem: read) {
entry:
  %a = load [16 x double], ptr %m, align 8
  %vx = extractvalue %struct.LmlVec3d %v, 0
  %vy = extractvalue %struct.LmlVec3d %v, 1
  %vz = extractvalue %struct.LmlVec3d %v, 2
  %x0 = extractvalue [16 x double] %a, 0
  %x1 = extractvalue [16 x double] %a, 1
  %x2 = extractvalue [16 x double] %a, 2
  %y0 = extractvalue [16 x double] %a, 4
  %y1 = extractvalue [16 x double] %a, 5
  %y2 = extractvalue [16 x double] %a, 6
  %z0 = extractvalue [16 x double] %a, 8
  %z1 = extractvalue [16 x double] %a, 9
  %z2 = extractvalue [16 x double] %a, 10
  %rx0 = fmul double %x0, %vx
  %rx1 = fmul double %x1, %vy
  %rx2 = fmul double %x2, %vz
  %rxa = fadd double %rx0, %rx1
  %rx = fadd double %rxa, %rx2
  %ry0 = fmul double %y0, %vx
  %ry1 = fmul double %y1, %vy
  %ry2 = fmul double %y2, %vz
  %rya = fadd double %ry0, %ry1
  %ry = fadd double %rya, %ry2
  %rz0 = fmul double %z0, %vx
  %rz1 = fmul double %z1, %vy
  %rz2 = fmul double %z2, %vz
  %rza = fadd double %rz0, %rz1
  %rz = fadd double %rza, %rz2
  %r = call %struct.LmlVec3d @lml_vec3_make_f64(double %rx, double %ry, double %rz)
  ret %struct.LmlVec3d %r
}

; API: FP64: Test orientation using the compensated 3×3 determinant of a 4×4 double matrix.
define dso_local i32 @lml_mat4_swaps_handedness_f64(ptr captures(none) %m) nounwind memory(argmem: read) {
entry:
  %scaled = alloca [9 x double], align 16
  %scales = alloca [3 x double], align 8
  call void @scale_rows(ptr %m, ptr %scaled, ptr %scales, i64 4, i64 3)
  %a = load [9 x double], ptr %scaled, align 16
  %m00 = extractvalue [9 x double] %a, 0
  %m01 = extractvalue [9 x double] %a, 1
  %m02 = extractvalue [9 x double] %a, 2
  %m10 = extractvalue [9 x double] %a, 3
  %m11 = extractvalue [9 x double] %a, 4
  %m12 = extractvalue [9 x double] %a, 5
  %m20 = extractvalue [9 x double] %a, 6
  %m21 = extractvalue [9 x double] %a, 7
  %m22 = extractvalue [9 x double] %a, 8
  %det = call double @mat3_det64(double %m00, double %m01, double %m02, double %m10, double %m11, double %m12, double %m20, double %m21, double %m22)
  %swaps = fcmp olt double %det, 0.0
  %r = zext i1 %swaps to i32
  ret i32 %r
}

; API: FP64: Initialize an identity double transform (forward and inverse).
define dso_local void @lml_xform_identity_f64(ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  %m = getelementptr %struct.LmlTransformd, ptr %out, i64 0, i32 0
  %mi = getelementptr %struct.LmlTransformd, ptr %out, i64 0, i32 1
  call void @lml_mat4_identity_f64(ptr %m)
  call void @lml_mat4_identity_f64(ptr %mi)
  ret void
}

; API: FP64: Compose two double transforms using compensated products and reversed inverse order.
define dso_local void @lml_xform_mul_compensated_f64(ptr captures(none) %t1, ptr captures(none) %t2, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %m1 = getelementptr %struct.LmlTransformd, ptr %t1, i64 0, i32 0
  %i1 = getelementptr %struct.LmlTransformd, ptr %t1, i64 0, i32 1
  %m2 = getelementptr %struct.LmlTransformd, ptr %t2, i64 0, i32 0
  %i2 = getelementptr %struct.LmlTransformd, ptr %t2, i64 0, i32 1
  %mo = getelementptr %struct.LmlTransformd, ptr %out, i64 0, i32 0
  %io = getelementptr %struct.LmlTransformd, ptr %out, i64 0, i32 1
  call void @lml_mat4_mul_compensated_f64(ptr %m1, ptr %m2, ptr %mo)
  call void @lml_mat4_mul_compensated_f64(ptr %i2, ptr %i1, ptr %io)
  ret void
}

; API: FP64: Build a double translation transform and its inverse.
define dso_local void @lml_xform_translate_f64(%struct.LmlVec3d %d, ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  %dx = extractvalue %struct.LmlVec3d %d, 0
  %dy = extractvalue %struct.LmlVec3d %d, 1
  %dz = extractvalue %struct.LmlVec3d %d, 2
  %ndx = fneg double %dx
  %ndy = fneg double %dy
  %ndz = fneg double %dz
  call void @lml_xform_identity_f64(ptr %out)
  %m = getelementptr %struct.LmlTransformd, ptr %out, i64 0, i32 0
  %mi = getelementptr %struct.LmlTransformd, ptr %out, i64 0, i32 1
  %p3 = getelementptr double, ptr %m, i64 3
  %p7 = getelementptr double, ptr %m, i64 7
  %p11 = getelementptr double, ptr %m, i64 11
  store double %dx, ptr %p3, align 8
  store double %dy, ptr %p7, align 8
  store double %dz, ptr %p11, align 8
  %q3 = getelementptr double, ptr %mi, i64 3
  %q7 = getelementptr double, ptr %mi, i64 7
  %q11 = getelementptr double, ptr %mi, i64 11
  store double %ndx, ptr %q3, align 8
  store double %ndy, ptr %q7, align 8
  store double %ndz, ptr %q11, align 8
  ret void
}

define internal i1 @valid_reciprocal(double %x) nounwind memory(none) {
entry:
  %abs = call double @llvm.fabs.f64(double %x)
  %pos = fcmp ogt double %abs, 0.0
  %finite = fcmp olt double %abs, +inf
  %ok = and i1 %pos, %finite
  ret i1 %ok
}

; API: FP64: Use finite nonzero scales with finite reciprocals. Otherwise both matrices default to identity.
define dso_local void @lml_xform_scale_f64(double %sx, double %sy, double %sz, ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  call void @lml_xform_identity_f64(ptr %out)
  %ix = fdiv double 1.0, %sx
  %iy = fdiv double 1.0, %sy
  %iz = fdiv double 1.0, %sz
  ; A finite nonzero reciprocal also excludes infinite input.
  %x = call i1 @valid_reciprocal(double %ix)
  %y = call i1 @valid_reciprocal(double %iy)
  %z = call i1 @valid_reciprocal(double %iz)
  %xy = and i1 %x, %y
  %valid = and i1 %xy, %z
  br i1 %valid, label %write, label %done
write:
  %m = getelementptr %struct.LmlTransformd, ptr %out, i64 0, i32 0
  %mi = getelementptr %struct.LmlTransformd, ptr %out, i64 0, i32 1
  %p0 = getelementptr double, ptr %m, i64 0
  %p5 = getelementptr double, ptr %m, i64 5
  %p10 = getelementptr double, ptr %m, i64 10
  store double %sx, ptr %p0, align 8
  store double %sy, ptr %p5, align 8
  store double %sz, ptr %p10, align 8
  %q0 = getelementptr double, ptr %mi, i64 0
  %q5 = getelementptr double, ptr %mi, i64 5
  %q10 = getelementptr double, ptr %mi, i64 10
  store double %ix, ptr %q0, align 8
  store double %iy, ptr %q5, align 8
  store double %iz, ptr %q10, align 8
  br label %done
done:
  ret void
}

; API: FP64: Rotate around a finite nonzero axis in degrees. An invalid axis or nonfinite angle yields identity.
define dso_local void @lml_xform_rotate_deg_f64(double %theta_deg, %struct.LmlVec3d %axis, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %sp = alloca double, align 8
  %cp = alloca double, align 8
  %a = call %struct.LmlVec3d @lml_vec3_normalize_f64(%struct.LmlVec3d %axis)
  %ax = extractvalue %struct.LmlVec3d %a, 0
  %ay = extractvalue %struct.LmlVec3d %a, 1
  %az = extractvalue %struct.LmlVec3d %a, 2
  ; Normalization maps both zero and nonfinite axes to zero.
  %vx = fcmp one double %ax, 0.0
  %vy = fcmp one double %ay, 0.0
  %vz = fcmp one double %az, 0.0
  %xy = or i1 %vx, %vy
  %axis_ok = or i1 %xy, %vz
  %angle_ok = call i1 @finite_double(double %theta_deg)
  %valid = and i1 %axis_ok, %angle_ok
  call void @lml_xform_identity_f64(ptr %out)
  br i1 %valid, label %rotate, label %done
rotate:
  %rad = fmul double %theta_deg, f0x3F91DF46A2529D39
  call void @lml_sincos(double %rad, ptr %sp, ptr %cp)
  %s = load double, ptr %sp, align 8
  %c = load double, ptr %cp, align 8
  %omc = fsub double 1.0, %c
  %ax2 = fmul double %ax, %ax
  %ay2 = fmul double %ay, %ay
  %az2 = fmul double %az, %az
  %om_ax2 = fsub double 1.0, %ax2
  %om_ay2 = fsub double 1.0, %ay2
  %om_az2 = fsub double 1.0, %az2
  %t00 = fmul double %om_ax2, %c
  %m00 = fadd double %ax2, %t00
  %t11 = fmul double %om_ay2, %c
  %m11 = fadd double %ay2, %t11
  %t22 = fmul double %om_az2, %c
  %m22 = fadd double %az2, %t22
  %axy = fmul double %ax, %ay
  %axz = fmul double %ax, %az
  %ayz = fmul double %ay, %az
  %axy_o = fmul double %axy, %omc
  %axz_o = fmul double %axz, %omc
  %ayz_o = fmul double %ayz, %omc
  %xs = fmul double %ax, %s
  %ys = fmul double %ay, %s
  %zs = fmul double %az, %s
  %m01 = fsub double %axy_o, %zs
  %m10 = fadd double %axy_o, %zs
  %m02 = fadd double %axz_o, %ys
  %m20 = fsub double %axz_o, %ys
  %m12 = fsub double %ayz_o, %xs
  %m21 = fadd double %ayz_o, %xs
  %m = getelementptr %struct.LmlTransformd, ptr %out, i64 0, i32 0
  %mi = getelementptr %struct.LmlTransformd, ptr %out, i64 0, i32 1
  %p0 = getelementptr double, ptr %m, i64 0
  %p1 = getelementptr double, ptr %m, i64 1
  %p2 = getelementptr double, ptr %m, i64 2
  %p4 = getelementptr double, ptr %m, i64 4
  %p5 = getelementptr double, ptr %m, i64 5
  %p6 = getelementptr double, ptr %m, i64 6
  %p8 = getelementptr double, ptr %m, i64 8
  %p9 = getelementptr double, ptr %m, i64 9
  %p10 = getelementptr double, ptr %m, i64 10
  store double %m00, ptr %p0, align 8
  store double %m01, ptr %p1, align 8
  store double %m02, ptr %p2, align 8
  store double %m10, ptr %p4, align 8
  store double %m11, ptr %p5, align 8
  store double %m12, ptr %p6, align 8
  store double %m20, ptr %p8, align 8
  store double %m21, ptr %p9, align 8
  store double %m22, ptr %p10, align 8
  call void @lml_mat4_transpose_f64(ptr %m, ptr %mi)
  br label %done
done:
  ret void
}

; API: FP64: Build a double perspective projection transform for FOV in degrees and near/far planes.
define dso_local void @lml_xform_perspective_fov_deg_f64(double %fov_deg, double %n, double %f, ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  %near_ok = fcmp ogt double %n, 0.0
  %far_ok = fcmp ogt double %f, %n
  %finite = call i1 @finite_double(double %f)
  %lo = fcmp ogt double %fov_deg, 0.0
  %hi = fcmp olt double %fov_deg, 180.0
  %fov_ok = and i1 %lo, %hi
  %range = and i1 %near_ok, %far_ok
  %valid = and i1 %range, %finite
  %ok_args = and i1 %valid, %fov_ok
  br i1 %ok_args, label %build, label %fail
build:
  %d = fsub double %f, %n
  %a = fdiv double %f, %d
  ; Preserve the usual rounding unless f*n loses range. The ratio is
  ; always at least one, so multiplying it by -n avoids that loss.
  %fn = fmul double %f, %n
  %normal = fcmp oge double %fn, f0x0010000000000000
  %bounded = call i1 @finite_double(double %fn)
  %direct = and i1 %normal, %bounded
  %quotient = fdiv double %fn, %d
  %scaled = fmul double %a, %n
  %z = select i1 %direct, double %quotient, double %scaled
  %b = fneg double %z
  %rad = fmul double %fov_deg, f0x3F81DF46A2529D39
  %t = call double @lml_tan(double %rad)
  %s = fdiv double 1.0, %t
  %inv_scale = fdiv double 1.0, %s
  ; Invert the depth block [a b; 1 0] analytically. The other two
  ; diagonal entries have no coupling to the depth range.
  %inv_depth = fdiv double 1.0, %b
  %inv_bias = fdiv double %a, %b
  %bias = fneg double %inv_bias
  %positive = fcmp ogt double %s, 0.0
  %scale_ok = call i1 @finite_double(double %s)
  %depth_ok = call i1 @finite_double(double %b)
  %id_ok = call i1 @finite_double(double %inv_depth)
  %ib_ok = call i1 @finite_double(double %bias)
  %xy = and i1 %positive, %scale_ok
  %depth = and i1 %depth_ok, %id_ok
  %both = and i1 %xy, %depth
  %ok = and i1 %both, %ib_ok
  br i1 %ok, label %commit, label %fail
commit:
  store %struct.LmlTransformd zeroinitializer, ptr %out, align 8
  %mi = getelementptr %struct.LmlTransformd, ptr %out, i64 0, i32 1
  store double %s, ptr %out, align 8
  %m5 = getelementptr double, ptr %out, i64 5
  store double %s, ptr %m5, align 8
  %m10 = getelementptr double, ptr %out, i64 10
  store double %a, ptr %m10, align 8
  %m11 = getelementptr double, ptr %out, i64 11
  store double %b, ptr %m11, align 8
  %m14 = getelementptr double, ptr %out, i64 14
  store double 1.0, ptr %m14, align 8
  store double %inv_scale, ptr %mi, align 8
  %i5 = getelementptr double, ptr %mi, i64 5
  store double %inv_scale, ptr %i5, align 8
  %i11 = getelementptr double, ptr %mi, i64 11
  store double 1.0, ptr %i11, align 8
  %i14 = getelementptr double, ptr %mi, i64 14
  store double %inv_depth, ptr %i14, align 8
  %i15 = getelementptr double, ptr %mi, i64 15
  store double %bias, ptr %i15, align 8
  ret void
fail:
  call void @lml_xform_identity_f64(ptr %out)
  ret void
}

; API: FP64: Build a compensated double view transform from position, target and up vectors.
define dso_local void @lml_xform_look_at_compensated_f64(%struct.LmlVec3d %pos, %struct.LmlVec3d %look, %struct.LmlVec3d %up, ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  %basis = alloca [9 x double], align 16
  %inverse = alloca [9 x double], align 16
  %delta = call %struct.LmlVec3d @lml_vec3_sub_f64(%struct.LmlVec3d %look, %struct.LmlVec3d %pos)
  ; Opposite, finite endpoints can have a nonfinite difference.
  %sx = extractvalue %struct.LmlVec3d %delta, 0
  %sy = extractvalue %struct.LmlVec3d %delta, 1
  %sz = extractvalue %struct.LmlVec3d %delta, 2
  %fx = call i1 @finite_double(double %sx)
  %fy = call i1 @finite_double(double %sy)
  %fz = call i1 @finite_double(double %sz)
  %fxy = and i1 %fx, %fy
  %ordinary = and i1 %fxy, %fz
  br i1 %ordinary, label %frame, label %halve
halve:
  %p = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %pos, double 0.5)
  %q = call %struct.LmlVec3d @lml_vec3_scale_f64(%struct.LmlVec3d %look, double 0.5)
  %half = call %struct.LmlVec3d @lml_vec3_sub_f64(%struct.LmlVec3d %q, %struct.LmlVec3d %p)
  br label %frame
frame:
  %dir0 = phi %struct.LmlVec3d [ %delta, %entry ], [ %half, %halve ]
  %dir = call %struct.LmlVec3d @lml_vec3_normalize_f64(%struct.LmlVec3d %dir0)
  %upn = call %struct.LmlVec3d @lml_vec3_normalize_f64(%struct.LmlVec3d %up)
  %r0 = call %struct.LmlVec3d @lml_vec3_cross_compensated_f64(%struct.LmlVec3d %upn, %struct.LmlVec3d %dir)
  %right = call %struct.LmlVec3d @lml_vec3_normalize_f64(%struct.LmlVec3d %r0)
  %newup = call %struct.LmlVec3d @lml_vec3_cross_compensated_f64(%struct.LmlVec3d %dir, %struct.LmlVec3d %right)
  %rx = extractvalue %struct.LmlVec3d %right, 0
  %ry = extractvalue %struct.LmlVec3d %right, 1
  %rz = extractvalue %struct.LmlVec3d %right, 2
  %ux = extractvalue %struct.LmlVec3d %newup, 0
  %uy = extractvalue %struct.LmlVec3d %newup, 1
  %uz = extractvalue %struct.LmlVec3d %newup, 2
  %dx = extractvalue %struct.LmlVec3d %dir, 0
  %dy = extractvalue %struct.LmlVec3d %dir, 1
  %dz = extractvalue %struct.LmlVec3d %dir, 2
  %px = extractvalue %struct.LmlVec3d %pos, 0
  %py = extractvalue %struct.LmlVec3d %pos, 1
  %pz = extractvalue %struct.LmlVec3d %pos, 2
  ; Invert only the camera basis. A residual threshold for the basis
  ; must not depend on the units chosen for the world position.
  %row0 = call %struct.LmlVec3d @lml_vec3_make_f64(double %rx, double %ux, double %dx)
  %bp0 = getelementptr double, ptr %basis, i64 0
  store %struct.LmlVec3d %row0, ptr %bp0, align 8
  %row1 = call %struct.LmlVec3d @lml_vec3_make_f64(double %ry, double %uy, double %dy)
  %bp1 = getelementptr double, ptr %basis, i64 3
  store %struct.LmlVec3d %row1, ptr %bp1, align 8
  %row2 = call %struct.LmlVec3d @lml_vec3_make_f64(double %rz, double %uz, double %dz)
  %bp2 = getelementptr double, ptr %basis, i64 6
  store %struct.LmlVec3d %row2, ptr %bp2, align 8
  %ok = call i32 @lml_mat3_invert_compensated_f64(ptr %basis, ptr %inverse)
  %valid = icmp ne i32 %ok, 0
  br i1 %valid, label %begin, label %fail
begin:
  ; [B p; 0 1] has inverse [B^-1 -B^-1*p; 0 1].
  %mi = getelementptr %struct.LmlTransformd, ptr %out, i64 0, i32 1
  %tx = getelementptr double, ptr %mi, i64 3
  %ty = getelementptr double, ptr %mi, i64 7
  %tz = getelementptr double, ptr %mi, i64 11
  store double %px, ptr %tx, align 8
  store double %py, ptr %ty, align 8
  store double %pz, ptr %tz, align 8
  br label %rows
rows:
  %i = phi i64 [ 0, %begin ], [ %next, %write ]
  %j = mul i64 %i, 3
  %k = mul i64 %i, 4
  %src = getelementptr double, ptr %inverse, i64 %j
  %row = load %struct.LmlVec3d, ptr %src, align 8
  %x = extractvalue %struct.LmlVec3d %row, 0
  %y = extractvalue %struct.LmlVec3d %row, 1
  %z = extractvalue %struct.LmlVec3d %row, 2
  %direct = call double @mat_dot3_64(double %x, double %px, double %y, double %py, double %z, double %pz)
  %fits = call i1 @finite_double(double %direct)
  br i1 %fits, label %write, label %retry
retry:
  ; A partial sum can overflow before the final term cancels it.
  ; Scale only that row so unrelated small translations remain intact.
  %small_x = fmul double %px, f0x3DF0000000000000
  %small_y = fmul double %py, f0x3DF0000000000000
  %small_z = fmul double %pz, f0x3DF0000000000000
  %sum = call double @mat_dot3_64(double %x, double %small_x, double %y, double %small_y, double %z, double %small_z)
  %restored = fmul double %sum, 4294967296.0
  %finite = call i1 @finite_double(double %restored)
  br i1 %finite, label %write, label %fail
write:
  %offset = phi double [ %direct, %rows ], [ %restored, %retry ]
  %neg = fneg double %offset
  %mrow = getelementptr double, ptr %out, i64 %k
  %last = getelementptr double, ptr %mrow, i64 3
  store %struct.LmlVec3d %row, ptr %mrow, align 8
  store double %neg, ptr %last, align 8
  %orig = getelementptr double, ptr %basis, i64 %j
  %back = load %struct.LmlVec3d, ptr %orig, align 8
  %irow = getelementptr double, ptr %mi, i64 %k
  store %struct.LmlVec3d %back, ptr %irow, align 8
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 3
  br i1 %more, label %rows, label %done
done:
  %m3 = getelementptr double, ptr %out, i64 12
  %i3 = getelementptr double, ptr %mi, i64 12
  store [4 x double] [double 0.0, double 0.0, double 0.0, double 1.0], ptr %m3, align 8
  store [4 x double] [double 0.0, double 0.0, double 0.0, double 1.0], ptr %i3, align 8
  ret void
fail:
  call void @lml_xform_identity_f64(ptr %out)
  ret void
}

; API: FP64: Transform a double surface normal using the transpose of the inverse matrix.
define dso_local %struct.LmlVec3d @lml_xform_apply_normal_f64(ptr captures(none) %xf, %struct.LmlVec3d %n) nounwind memory(argmem: read) {
entry:
  %mi = getelementptr %struct.LmlTransformd, ptr %xf, i64 0, i32 1
  %a = load [16 x double], ptr %mi, align 8
  %nx = extractvalue %struct.LmlVec3d %n, 0
  %ny = extractvalue %struct.LmlVec3d %n, 1
  %nz = extractvalue %struct.LmlVec3d %n, 2
  %m00 = extractvalue [16 x double] %a, 0
  %m10 = extractvalue [16 x double] %a, 4
  %m20 = extractvalue [16 x double] %a, 8
  %m01 = extractvalue [16 x double] %a, 1
  %m11 = extractvalue [16 x double] %a, 5
  %m21 = extractvalue [16 x double] %a, 9
  %m02 = extractvalue [16 x double] %a, 2
  %m12 = extractvalue [16 x double] %a, 6
  %m22 = extractvalue [16 x double] %a, 10
  %rx = call double @mat_dot3_64(double %m00, double %nx, double %m10, double %ny, double %m20, double %nz)
  %ry = call double @mat_dot3_64(double %m01, double %nx, double %m11, double %ny, double %m21, double %nz)
  %rz = call double @mat_dot3_64(double %m02, double %nx, double %m12, double %ny, double %m22, double %nz)
  %r = call %struct.LmlVec3d @lml_vec3_make_f64(double %rx, double %ry, double %rz)
  ret %struct.LmlVec3d %r
}

; API: FP64: Transform an axis-aligned double bounding box across all eight corners.
define dso_local %struct.LmlBounds3d @lml_xform_apply_bounds_f64(ptr captures(none) %m, %struct.LmlBounds3d %b) nounwind memory(argmem: read) {
entry:
  %b0 = call %struct.LmlBounds3d @lml_bounds3_empty_f64()
  %x0 = extractvalue %struct.LmlBounds3d %b, 0, 0
  %y0 = extractvalue %struct.LmlBounds3d %b, 0, 1
  %z0 = extractvalue %struct.LmlBounds3d %b, 0, 2
  %x1 = extractvalue %struct.LmlBounds3d %b, 1, 0
  %y1 = extractvalue %struct.LmlBounds3d %b, 1, 1
  %z1 = extractvalue %struct.LmlBounds3d %b, 1, 2
  %empty_x = fcmp olt double %x1, %x0
  %empty_y = fcmp olt double %y1, %y0
  %empty_z = fcmp olt double %z1, %z0
  %empty_xy = or i1 %empty_x, %empty_y
  %empty = or i1 %empty_xy, %empty_z
  br i1 %empty, label %ret_empty, label %prepare
ret_empty:
  ret %struct.LmlBounds3d %b0
prepare:
  %wxp = getelementptr double, ptr %m, i64 12
  %wyp = getelementptr double, ptr %m, i64 13
  %wzp = getelementptr double, ptr %m, i64 14
  %wtp = getelementptr double, ptr %m, i64 15
  %wx = load double, ptr %wxp, align 8
  %wy = load double, ptr %wyp, align 8
  %wz = load double, ptr %wzp, align 8
  %wt = load double, ptr %wtp, align 8
  br label %corner
corner:
  %i = phi i32 [ 0, %prepare ], [ %next, %project ]
  %bounds = phi %struct.LmlBounds3d [ %b0, %prepare ], [ %updated, %project ]
  %nonpos = phi i1 [ false, %prepare ], [ %has_lo, %project ]
  %nonneg = phi i1 [ false, %prepare ], [ %has_hi, %project ]
  %bitx = and i32 %i, 1
  %highx = icmp ne i32 %bitx, 0
  %x = select i1 %highx, double %x1, double %x0
  %termx = fmul double %wx, %x
  %bity = and i32 %i, 2
  %highy = icmp ne i32 %bity, 0
  %y = select i1 %highy, double %y1, double %y0
  %termy = fmul double %wy, %y
  %bitz = and i32 %i, 4
  %highz = icmp ne i32 %bitz, 0
  %z = select i1 %highz, double %z1, double %z0
  %termz = fmul double %wz, %z
  %xy = fadd double %termx, %termy
  %xyz = fadd double %xy, %termz
  %w = fadd double %xyz, %wt
  %lo = fcmp ule double %w, 0.0
  %hi = fcmp uge double %w, 0.0
  %has_lo = or i1 %nonpos, %lo
  %has_hi = or i1 %nonneg, %hi
  %crosses = and i1 %has_lo, %has_hi
  br i1 %crosses, label %unbounded, label %project
unbounded:
  %inf = extractvalue %struct.LmlBounds3d %b0, 0
  %neg_inf = extractvalue %struct.LmlBounds3d %b0, 1
  %lower = insertvalue %struct.LmlBounds3d poison, %struct.LmlVec3d %neg_inf, 0
  %full = insertvalue %struct.LmlBounds3d %lower, %struct.LmlVec3d %inf, 1
  ret %struct.LmlBounds3d %full
project:
  %p = call %struct.LmlVec3d @lml_vec3_make_f64(double %x, double %y, double %z)
  %q = call %struct.LmlVec3d @lml_mat4_apply_point_f64(ptr %m, %struct.LmlVec3d %p)
  %updated = call %struct.LmlBounds3d @lml_bounds3_union_pt_f64(%struct.LmlBounds3d %bounds, %struct.LmlVec3d %q)
  %next = add i32 %i, 1
  %more = icmp ult i32 %next, 8
  br i1 %more, label %corner, label %done
done:
  ret %struct.LmlBounds3d %updated
}

; Grow an expansion in order of increasing magnitude. TwoSum keeps the
; low part of each addition. Dropping zero parts lets an empty expansion
; represent exact cancellation. At most one new part is needed per term.
define internal i64 @add_part(ptr captures(none) %parts, i64 %len, double %term) nounwind memory(argmem: readwrite) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %in, %step ]
  %n = phi i64 [ 0, %entry ], [ %nn, %step ]
  %q = phi double [ %term, %entry ], [ %s, %step ]
  %more = icmp ult i64 %i, %len
  br i1 %more, label %step, label %finish
step:
  %src = getelementptr double, ptr %parts, i64 %i
  %x = load double, ptr %src, align 8
  %s = fadd double %q, %x
  %b = fsub double %s, %q
  %a = fsub double %s, %b
  %da = fsub double %q, %a
  %db = fsub double %x, %b
  %lo = fadd double %da, %db
  %dst = getelementptr double, ptr %parts, i64 %n
  store double %lo, ptr %dst, align 8
  %keep = fcmp one double %lo, 0.0
  %count = zext i1 %keep to i64
  %nn = add i64 %n, %count
  %in = add i64 %i, 1
  br label %loop
finish:
  %last = getelementptr double, ptr %parts, i64 %n
  store double %q, ptr %last, align 8
  %nz = fcmp one double %q, 0.0
  %inc = zext i1 %nz to i64
  %out = add i64 %n, %inc
  ret i64 %out
}

define internal i64 @add_triple(ptr captures(none) %parts, i64 %n, double %a, double %b, double %c) nounwind memory(argmem: readwrite) {
entry:
  %ab = call %Prod64 @mat_two_prod64(double %a, double %b)
  %hi = extractvalue %Prod64 %ab, 0
  %lo = extractvalue %Prod64 %ab, 1
  %p = call %Prod64 @mat_two_prod64(double %hi, double %c)
  %q = call %Prod64 @mat_two_prod64(double %lo, double %c)
  %p0 = extractvalue %Prod64 %p, 0
  %p1 = extractvalue %Prod64 %p, 1
  %q0 = extractvalue %Prod64 %q, 0
  %q1 = extractvalue %Prod64 %q, 1
  %n1 = call i64 @add_part(ptr %parts, i64 %n, double %p0)
  %n2 = call i64 @add_part(ptr %parts, i64 %n1, double %p1)
  %n3 = call i64 @add_part(ptr %parts, i64 %n2, double %q0)
  %n4 = call i64 @add_part(ptr %parts, i64 %n3, double %q1)
  ret i64 %n4
}

; A zero test for ambiguous color weights. Rounding even a single minor
; can conceal a one-ULP change in W, so keep all six signed products.
; Each triple contributes at most four doubles after row scaling.
define hidden i1 @lml_mat3_full_rank_f64(ptr captures(none) %m) nounwind memory(argmem: read) {
entry:
  %parts = alloca [24 x double], align 8
  %scaled = alloca [9 x double], align 8
  %scales = alloca [3 x double], align 8
  call void @scale_rows(ptr %m, ptr %scaled, ptr %scales, i64 3, i64 3)
  %v = load [9 x double], ptr %scaled, align 8
  %a = extractvalue [9 x double] %v, 0
  %b = extractvalue [9 x double] %v, 1
  %c = extractvalue [9 x double] %v, 2
  %d = extractvalue [9 x double] %v, 3
  %e = extractvalue [9 x double] %v, 4
  %f = extractvalue [9 x double] %v, 5
  %g = extractvalue [9 x double] %v, 6
  %h = extractvalue [9 x double] %v, 7
  %i = extractvalue [9 x double] %v, 8
  %na = fneg double %a
  %nb = fneg double %b
  %nc = fneg double %c
  %n1 = call i64 @add_triple(ptr %parts, i64 0, double %a, double %e, double %i)
  %n2 = call i64 @add_triple(ptr %parts, i64 %n1, double %b, double %f, double %g)
  %n3 = call i64 @add_triple(ptr %parts, i64 %n2, double %c, double %d, double %h)
  %n4 = call i64 @add_triple(ptr %parts, i64 %n3, double %na, double %f, double %h)
  %n5 = call i64 @add_triple(ptr %parts, i64 %n4, double %nb, double %d, double %i)
  %n6 = call i64 @add_triple(ptr %parts, i64 %n5, double %nc, double %e, double %g)
  %nonzero = icmp ne i64 %n6, 0
  ret i1 %nonzero
}

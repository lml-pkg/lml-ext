; lml-ext/linalg (matrix.ll) -- Portable Zero-CRT Mat3 (3x3 row-major),
; SIMD Mat4 ([4 x <4 x float>], 64B align 16), and Transform ({ Mat4 m, Mat4 mInv }).

%struct.LmlVec3f = type { float, float, float }
%struct.LmlBounds3f = type { %struct.LmlVec3f, %struct.LmlVec3f }
%struct.LmlMat3 = type { [9 x float] }
%struct.LmlMat4 = type { [4 x <4 x float>] }
%struct.LmlTransform = type { %struct.LmlMat4, %struct.LmlMat4 }

declare double @llvm.fabs.f64(double)
declare float @llvm.fmuladd.f32(float, float, float)
declare <4 x float> @llvm.fmuladd.v4f32(<4 x float>, <4 x float>, <4 x float>)
declare void @lml_sincosf(float, ptr captures(none), ptr captures(none))
declare float @lml_tanf(float)
declare %struct.LmlVec3f @lml_vec3_make(float, float, float)
declare %struct.LmlVec3f @lml_vec3_sub(%struct.LmlVec3f, %struct.LmlVec3f)
declare %struct.LmlVec3f @lml_vec3_cross(%struct.LmlVec3f, %struct.LmlVec3f)
declare %struct.LmlVec3f @lml_vec3_normalize(%struct.LmlVec3f)
declare %struct.LmlBounds3f @lml_bounds3_empty()
declare %struct.LmlBounds3f @lml_bounds3_union_pt(%struct.LmlBounds3f, %struct.LmlVec3f)

; ============================================================================
; LmlMat3 (3x3 row-major)
; ============================================================================

define dso_local void @lml_mat3_identity(ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  store [9 x float] [float 1.0, float 0.0, float 0.0, float 0.0, float 1.0, float 0.0, float 0.0, float 0.0, float 1.0], ptr %out, align 4
  ret void
}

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

define dso_local i32 @lml_mat3_invert(ptr captures(none) %m, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  ; Double-precision adjugate / determinant for high accuracy
  %f0 = load float, ptr %m, align 4
  %p1 = getelementptr float, ptr %m, i64 1
  %f1 = load float, ptr %p1, align 4
  %p2 = getelementptr float, ptr %m, i64 2
  %f2 = load float, ptr %p2, align 4
  %p3 = getelementptr float, ptr %m, i64 3
  %f3 = load float, ptr %p3, align 4
  %p4 = getelementptr float, ptr %m, i64 4
  %f4 = load float, ptr %p4, align 4
  %p5 = getelementptr float, ptr %m, i64 5
  %f5 = load float, ptr %p5, align 4
  %p6 = getelementptr float, ptr %m, i64 6
  %f6 = load float, ptr %p6, align 4
  %p7 = getelementptr float, ptr %m, i64 7
  %f7 = load float, ptr %p7, align 4
  %p8 = getelementptr float, ptr %m, i64 8
  %f8 = load float, ptr %p8, align 4
  %a00 = fpext float %f0 to double
  %a01 = fpext float %f1 to double
  %a02 = fpext float %f2 to double
  %a10 = fpext float %f3 to double
  %a11 = fpext float %f4 to double
  %a12 = fpext float %f5 to double
  %a20 = fpext float %f6 to double
  %a21 = fpext float %f7 to double
  %a22 = fpext float %f8 to double
  %t0 = fmul double %a11, %a22
  %t1 = fmul double %a12, %a21
  %c00 = fsub double %t0, %t1
  %t2 = fmul double %a12, %a20
  %t3 = fmul double %a10, %a22
  %c01 = fsub double %t2, %t3
  %t4 = fmul double %a10, %a21
  %t5 = fmul double %a11, %a20
  %c02 = fsub double %t4, %t5
  %d0 = fmul double %a00, %c00
  %d1 = fmul double %a01, %c01
  %d2 = fmul double %a02, %c02
  %d01 = fadd double %d0, %d1
  %det = fadd double %d01, %d2
  %is_z = fcmp ueq double %det, 0.0
  br i1 %is_z, label %fail, label %ok
fail:
  ret i32 0
ok:
  %inv = fdiv double 1.0, %det
  %u0 = fmul double %a02, %a21
  %u1 = fmul double %a01, %a22
  %c10 = fsub double %u0, %u1
  %u2 = fmul double %a00, %a22
  %u3 = fmul double %a02, %a20
  %c11 = fsub double %u2, %u3
  %u4 = fmul double %a01, %a20
  %u5 = fmul double %a00, %a21
  %c12 = fsub double %u4, %u5
  %w0 = fmul double %a01, %a12
  %w1 = fmul double %a02, %a11
  %c20 = fsub double %w0, %w1
  %w2 = fmul double %a02, %a10
  %w3 = fmul double %a00, %a12
  %c21 = fsub double %w2, %w3
  %w4 = fmul double %a00, %a11
  %w5 = fmul double %a01, %a10
  %c22 = fsub double %w4, %w5
  ; Transpose cofactors and scale by 1/det
  %r00d = fmul double %c00, %inv
  %r01d = fmul double %c10, %inv
  %r02d = fmul double %c20, %inv
  %r10d = fmul double %c01, %inv
  %r11d = fmul double %c11, %inv
  %r12d = fmul double %c21, %inv
  %r20d = fmul double %c02, %inv
  %r21d = fmul double %c12, %inv
  %r22d = fmul double %c22, %inv
  %r00 = fptrunc double %r00d to float
  %r01 = fptrunc double %r01d to float
  %r02 = fptrunc double %r02d to float
  %r10 = fptrunc double %r10d to float
  %r11 = fptrunc double %r11d to float
  %r12 = fptrunc double %r12d to float
  %r20 = fptrunc double %r20d to float
  %r21 = fptrunc double %r21d to float
  %r22 = fptrunc double %r22d to float
  store float %r00, ptr %out, align 4
  %o1 = getelementptr float, ptr %out, i64 1
  store float %r01, ptr %o1, align 4
  %o2 = getelementptr float, ptr %out, i64 2
  store float %r02, ptr %o2, align 4
  %o3 = getelementptr float, ptr %out, i64 3
  store float %r10, ptr %o3, align 4
  %o4 = getelementptr float, ptr %out, i64 4
  store float %r11, ptr %o4, align 4
  %o5 = getelementptr float, ptr %out, i64 5
  store float %r12, ptr %o5, align 4
  %o6 = getelementptr float, ptr %out, i64 6
  store float %r20, ptr %o6, align 4
  %o7 = getelementptr float, ptr %out, i64 7
  store float %r21, ptr %o7, align 4
  %o8 = getelementptr float, ptr %out, i64 8
  store float %r22, ptr %o8, align 4
  ret i32 1
}

; ============================================================================
; SIMD LmlMat4 ([4 x <4 x float>], 64B align 16)
; ============================================================================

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

; Double-precision Gauss-Jordan 4x4 matrix inversion with partial pivoting
define dso_local i32 @lml_mat4_invert(ptr captures(none) %m, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %aug = alloca [32 x double], align 16 ; 4 rows x 8 cols [A | I]
  br label %init_r
init_r:
  %ir = phi i64 [ 0, %entry ], [ %ir1, %init_r_next ]
  %nan_r = phi i1 [ false, %entry ], [ %nan_c1, %init_r_next ]
  br label %init_c
init_c:
  %ic = phi i64 [ 0, %init_r ], [ %ic1, %init_c ]
  %nan_c = phi i1 [ %nan_r, %init_r ], [ %nan_c1, %init_c ]
  %src_idx = mul i64 %ir, 4
  %src_i = add i64 %src_idx, %ic
  %sp = getelementptr float, ptr %m, i64 %src_i
  %fv = load float, ptr %sp, align 4
  %dv = fpext float %fv to double
  %is_nan_v = fcmp uno double %dv, %dv
  %nan_c1 = or i1 %nan_c, %is_nan_v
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
  %icm = icmp ult i64 %ic1, 4
  br i1 %icm, label %init_c, label %init_r_next
init_r_next:
  %ir1 = add i64 %ir, 1
  %irm = icmp ult i64 %ir1, 4
  br i1 %irm, label %init_r, label %chk_init_nan

chk_init_nan:
  br i1 %nan_c1, label %fail, label %gj_col

gj_col:
  %col = phi i64 [ 0, %chk_init_nan ], [ %col1, %gj_col_next ]
  ; Find pivot row in [col, 4)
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
  %better = fcmp ogt double %apv, %best_v
  %best_r1 = select i1 %better, i64 %pr, i64 %best_r
  %best_v1 = select i1 %better, double %apv, double %best_v
  %pr1 = add i64 %pr, 1
  %pmore = icmp ult i64 %pr1, 4
  br i1 %pmore, label %piv_loop, label %chk_piv
chk_piv:
  %sing = fcmp ule double %best_v1, 0.0
  br i1 %sing, label %fail, label %chk_swap
fail:
  ret i32 0
chk_swap:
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
  %ermore = icmp ult i64 %er1, 4
  br i1 %ermore, label %elim_row, label %gj_col_next
gj_col_next:
  %col1 = add i64 %col, 1
  %cmore2 = icmp ult i64 %col1, 4
  br i1 %cmore2, label %gj_col, label %store_res

store_res:
  br label %sr_loop
sr_loop:
  %sr = phi i64 [ 0, %store_res ], [ %sr1, %sr_next ]
  br label %sc2_loop
sc2_loop:
  %sc2 = phi i64 [ 0, %sr_loop ], [ %sc2_1, %sc2_loop ]
  %sr8 = mul i64 %sr, 8
  %ai = add i64 %sr8, %sc2
  %ai_r = add i64 %ai, 4
  %ap = getelementptr [32 x double], ptr %aug, i64 0, i64 %ai_r
  %av = load double, ptr %ap, align 8
  %af = fptrunc double %av to float
  %sr4 = mul i64 %sr, 4
  %oi = add i64 %sr4, %sc2
  %op = getelementptr float, ptr %out, i64 %oi
  store float %af, ptr %op, align 4
  %sc2_1 = add i64 %sc2, 1
  %sc2m = icmp ult i64 %sc2_1, 4
  br i1 %sc2m, label %sc2_loop, label %sr_next
sr_next:
  %sr1 = add i64 %sr, 1
  %srm = icmp ult i64 %sr1, 4
  br i1 %srm, label %sr_loop, label %ret_ok
ret_ok:
  ret i32 1
}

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
define dso_local i32 @lml_mat4_swaps_handedness(ptr captures(none) %m) nounwind memory(argmem: read) {
entry:
  %r0p = getelementptr %struct.LmlMat4, ptr %m, i64 0, i32 0, i64 0
  %r1p = getelementptr %struct.LmlMat4, ptr %m, i64 0, i32 0, i64 1
  %r2p = getelementptr %struct.LmlMat4, ptr %m, i64 0, i32 0, i64 2
  %r0 = load <4 x float>, ptr %r0p, align 16
  %r1 = load <4 x float>, ptr %r1p, align 16
  %r2 = load <4 x float>, ptr %r2p, align 16
  %m00 = extractelement <4 x float> %r0, i32 0
  %m01 = extractelement <4 x float> %r0, i32 1
  %m02 = extractelement <4 x float> %r0, i32 2
  %m10 = extractelement <4 x float> %r1, i32 0
  %m11 = extractelement <4 x float> %r1, i32 1
  %m12 = extractelement <4 x float> %r1, i32 2
  %m20 = extractelement <4 x float> %r2, i32 0
  %m21 = extractelement <4 x float> %r2, i32 1
  %m22 = extractelement <4 x float> %r2, i32 2
  %c0a = fmul float %m11, %m22
  %c0b = fmul float %m12, %m21
  %c0 = fsub float %c0a, %c0b
  %c1a = fmul float %m10, %m22
  %c1b = fmul float %m12, %m20
  %c1 = fsub float %c1a, %c1b
  %c2a = fmul float %m10, %m21
  %c2b = fmul float %m11, %m20
  %c2 = fsub float %c2a, %c2b
  %d0 = fmul float %m00, %c0
  %d1 = fmul float %m01, %c1
  %d2 = fmul float %m02, %c2
  %d01 = fsub float %d0, %d1
  %det = fadd float %d01, %d2
  %neg = fcmp olt float %det, 0.0
  %res = zext i1 %neg to i32
  ret i32 %res
}

; ============================================================================
; Transform Helpers (Builders, Composition, ApplyNormal, ApplyBounds)
; ============================================================================

define dso_local void @lml_xform_identity(ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  %m = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 0
  %mi = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 1
  call void @lml_mat4_identity(ptr %m)
  call void @lml_mat4_identity(ptr %mi)
  ret void
}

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

define dso_local void @lml_xform_scale(float %sx, float %sy, float %sz, ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  call void @lml_xform_identity(ptr %out)
  %m = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 0
  %mi = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 1
  %m00 = getelementptr float, ptr %m, i64 0
  %m11 = getelementptr float, ptr %m, i64 5
  %m22 = getelementptr float, ptr %m, i64 10
  store float %sx, ptr %m00, align 4
  store float %sy, ptr %m11, align 4
  store float %sz, ptr %m22, align 4
  %ix = fdiv float 1.0, %sx
  %iy = fdiv float 1.0, %sy
  %iz = fdiv float 1.0, %sz
  %mi00 = getelementptr float, ptr %mi, i64 0
  %mi11 = getelementptr float, ptr %mi, i64 5
  %mi22 = getelementptr float, ptr %mi, i64 10
  store float %ix, ptr %mi00, align 4
  store float %iy, ptr %mi11, align 4
  store float %iz, ptr %mi22, align 4
  ret void
}

define dso_local void @lml_xform_rotate(float %theta_deg, %struct.LmlVec3f %axis, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %s_p = alloca float, align 4
  %c_p = alloca float, align 4
  %a = call %struct.LmlVec3f @lml_vec3_normalize(%struct.LmlVec3f %axis)
  %ax = extractvalue %struct.LmlVec3f %a, 0
  %ay = extractvalue %struct.LmlVec3f %a, 1
  %az = extractvalue %struct.LmlVec3f %a, 2
  %rad = fmul float %theta_deg, 0x3F91DF46A0000000 ; pi/180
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
  %c0 = call %struct.LmlVec3f @lml_vec3_make(float %x0, float %y0, float %z0)
  %c1 = call %struct.LmlVec3f @lml_vec3_make(float %x1, float %y0, float %z0)
  %c2 = call %struct.LmlVec3f @lml_vec3_make(float %x0, float %y1, float %z0)
  %c3 = call %struct.LmlVec3f @lml_vec3_make(float %x1, float %y1, float %z0)
  %c4 = call %struct.LmlVec3f @lml_vec3_make(float %x0, float %y0, float %z1)
  %c5 = call %struct.LmlVec3f @lml_vec3_make(float %x1, float %y0, float %z1)
  %c6 = call %struct.LmlVec3f @lml_vec3_make(float %x0, float %y1, float %z1)
  %c7 = call %struct.LmlVec3f @lml_vec3_make(float %x1, float %y1, float %z1)
  %w0 = call %struct.LmlVec3f @lml_mat4_apply_point(ptr %m, %struct.LmlVec3f %c0)
  %w1 = call %struct.LmlVec3f @lml_mat4_apply_point(ptr %m, %struct.LmlVec3f %c1)
  %w2 = call %struct.LmlVec3f @lml_mat4_apply_point(ptr %m, %struct.LmlVec3f %c2)
  %w3 = call %struct.LmlVec3f @lml_mat4_apply_point(ptr %m, %struct.LmlVec3f %c3)
  %w4 = call %struct.LmlVec3f @lml_mat4_apply_point(ptr %m, %struct.LmlVec3f %c4)
  %w5 = call %struct.LmlVec3f @lml_mat4_apply_point(ptr %m, %struct.LmlVec3f %c5)
  %w6 = call %struct.LmlVec3f @lml_mat4_apply_point(ptr %m, %struct.LmlVec3f %c6)
  %w7 = call %struct.LmlVec3f @lml_mat4_apply_point(ptr %m, %struct.LmlVec3f %c7)
  %u0 = call %struct.LmlBounds3f @lml_bounds3_union_pt(%struct.LmlBounds3f %b0, %struct.LmlVec3f %w0)
  %u1 = call %struct.LmlBounds3f @lml_bounds3_union_pt(%struct.LmlBounds3f %u0, %struct.LmlVec3f %w1)
  %u2 = call %struct.LmlBounds3f @lml_bounds3_union_pt(%struct.LmlBounds3f %u1, %struct.LmlVec3f %w2)
  %u3 = call %struct.LmlBounds3f @lml_bounds3_union_pt(%struct.LmlBounds3f %u2, %struct.LmlVec3f %w3)
  %u4 = call %struct.LmlBounds3f @lml_bounds3_union_pt(%struct.LmlBounds3f %u3, %struct.LmlVec3f %w4)
  %u5 = call %struct.LmlBounds3f @lml_bounds3_union_pt(%struct.LmlBounds3f %u4, %struct.LmlVec3f %w5)
  %u6 = call %struct.LmlBounds3f @lml_bounds3_union_pt(%struct.LmlBounds3f %u5, %struct.LmlVec3f %w6)
  %u7 = call %struct.LmlBounds3f @lml_bounds3_union_pt(%struct.LmlBounds3f %u6, %struct.LmlVec3f %w7)
  ret %struct.LmlBounds3f %u7
}

define dso_local void @lml_xform_look_at(%struct.LmlVec3f %pos, %struct.LmlVec3f %look, %struct.LmlVec3f %up, ptr captures(none) %out) nounwind memory(argmem: write) {
entry:
  %c2w = alloca %struct.LmlMat4, align 16
  %dir0 = call %struct.LmlVec3f @lml_vec3_sub(%struct.LmlVec3f %look, %struct.LmlVec3f %pos)
  %dir = call %struct.LmlVec3f @lml_vec3_normalize(%struct.LmlVec3f %dir0)
  %upn = call %struct.LmlVec3f @lml_vec3_normalize(%struct.LmlVec3f %up)
  %r0 = call %struct.LmlVec3f @lml_vec3_cross(%struct.LmlVec3f %upn, %struct.LmlVec3f %dir)
  %right = call %struct.LmlVec3f @lml_vec3_normalize(%struct.LmlVec3f %r0)
  %newup = call %struct.LmlVec3f @lml_vec3_cross(%struct.LmlVec3f %dir, %struct.LmlVec3f %right)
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
  %v0a = insertelement <4 x float> poison, float %rx, i32 0
  %v0b = insertelement <4 x float> %v0a, float %ux, i32 1
  %v0c = insertelement <4 x float> %v0b, float %dx, i32 2
  %row0 = insertelement <4 x float> %v0c, float %px, i32 3
  %v1a = insertelement <4 x float> poison, float %ry, i32 0
  %v1b = insertelement <4 x float> %v1a, float %uy, i32 1
  %v1c = insertelement <4 x float> %v1b, float %dy, i32 2
  %row1 = insertelement <4 x float> %v1c, float %py, i32 3
  %v2a = insertelement <4 x float> poison, float %rz, i32 0
  %v2b = insertelement <4 x float> %v2a, float %uz, i32 1
  %v2c = insertelement <4 x float> %v2b, float %dz, i32 2
  %row2 = insertelement <4 x float> %v2c, float %pz, i32 3
  %p0 = getelementptr %struct.LmlMat4, ptr %c2w, i64 0, i32 0, i64 0
  %p1 = getelementptr %struct.LmlMat4, ptr %c2w, i64 0, i32 0, i64 1
  %p2 = getelementptr %struct.LmlMat4, ptr %c2w, i64 0, i32 0, i64 2
  %p3 = getelementptr %struct.LmlMat4, ptr %c2w, i64 0, i32 0, i64 3
  store <4 x float> %row0, ptr %p0, align 16
  store <4 x float> %row1, ptr %p1, align 16
  store <4 x float> %row2, ptr %p2, align 16
  store <4 x float> <float 0.0, float 0.0, float 0.0, float 1.0>, ptr %p3, align 16
  %m = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 0
  %mi = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 1
  %ok = call i32 @lml_mat4_invert(ptr %c2w, ptr %m)
  %ok_b = icmp ne i32 %ok, 0
  br i1 %ok_b, label %la_ok, label %la_fail
la_ok:
  %cval = load %struct.LmlMat4, ptr %c2w, align 16
  store %struct.LmlMat4 %cval, ptr %mi, align 16
  ret void
la_fail:
  call void @lml_xform_identity(ptr %out)
  ret void
}

define dso_local void @lml_xform_perspective(float %fov_deg, float %n, float %f, ptr captures(none) %out) nounwind memory(argmem: readwrite) {
entry:
  %persp = alloca %struct.LmlMat4, align 16
  call void @lml_mat4_identity(ptr %persp)
  %fmn = fsub float %f, %n
  %m22 = fdiv float %f, %fmn
  %nf = fmul float %f, %n
  %nnf = fneg float %nf
  %m23 = fdiv float %nnf, %fmn
  %half_rad = fmul float %fov_deg, 0x3F81DF46A0000000 ; pi/360
  %t = call float @lml_tanf(float %half_rad)
  %inv_t = fdiv float 1.0, %t
  %p0 = getelementptr float, ptr %persp, i64 0
  %p5 = getelementptr float, ptr %persp, i64 5
  %p10 = getelementptr float, ptr %persp, i64 10
  %p11 = getelementptr float, ptr %persp, i64 11
  %p14 = getelementptr float, ptr %persp, i64 14
  %p15 = getelementptr float, ptr %persp, i64 15
  store float %inv_t, ptr %p0, align 4
  store float %inv_t, ptr %p5, align 4
  store float %m22, ptr %p10, align 4
  store float %m23, ptr %p11, align 4
  store float 1.0, ptr %p14, align 4
  store float 0.0, ptr %p15, align 4
  %m = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 0
  %mi = getelementptr %struct.LmlTransform, ptr %out, i64 0, i32 1
  %pv = load %struct.LmlMat4, ptr %persp, align 16
  store %struct.LmlMat4 %pv, ptr %m, align 16
  %ok = call i32 @lml_mat4_invert(ptr %m, ptr %mi)
  %ok_b = icmp ne i32 %ok, 0
  br i1 %ok_b, label %persp_ok, label %persp_fail
persp_ok:
  ret void
persp_fail:
  call void @lml_xform_identity(ptr %out)
  ret void
}

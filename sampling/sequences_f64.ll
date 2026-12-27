; FP64 radical inverses and table lookups. Sobol and Halton live with the
; shared integer kernels in sequences.ll to preserve inlining without LTO.

%struct.LmlVec2d = type { double, double }

declare i64 @llvm.bitreverse.i64(i64)
declare i64 @lml_mix_bits(i64) memory(none)
declare i32 @lml_permutation_element(i32, i32, i32) memory(none)
declare i16 @lml_bluenoise_texel_u16(ptr captures(none), i32, i32, i32) memory(read)

@lml_sequence_primes = external hidden constant [1000 x i32], align 4

; API: FP64: Compute indexed radical inverse in full double precision.
define dso_local double @lml_radical_inverse_indexed_f64(i32 %base_idx, i64 %a_in) nounwind memory(read) {
entry:
  %bi = urem i32 %base_idx, 1000
  %is_b0 = icmp eq i32 %bi, 0
  br i1 %is_b0, label %fast_b2, label %gen_init
fast_b2:
  %rev64 = call i64 @llvm.bitreverse.i64(i64 %a_in)
  %d2 = uitofp i64 %rev64 to double
  %vd2 = fmul double %d2, f0x3BF0000000000000
  %ov2 = fcmp ogt double %vd2, f0x3FEFFFFFFFFFFFFF
  %res2 = select i1 %ov2, double f0x3FEFFFFFFFFFFFFF, double %vd2
  ret double %res2
gen_init:
  %bi64 = zext i32 %bi to i64
  %pp = getelementptr [1000 x i32], ptr @lml_sequence_primes, i64 0, i64 %bi64
  %base32 = load i32, ptr %pp, align 4
  %base = zext i32 %base32 to i64
  %lim_div = udiv i64 -1, %base
  %limit = sub i64 %lim_div, %base
  %bd = uitofp i64 %base to double
  %inv_base = fdiv double 1.0, %bd
  br label %loop
loop:
  %a = phi i64 [ %a_in, %gen_init ], [ %next, %step ]
  %rev = phi i64 [ 0, %gen_init ], [ %rev1, %step ]
  %inv_n = phi double [ 1.0, %gen_init ], [ %inv_n1, %step ]
  %a_nz = icmp ne i64 %a, 0
  %not_ov = icmp ult i64 %rev, %limit
  %more = and i1 %a_nz, %not_ov
  br i1 %more, label %step, label %done
step:
  %next = udiv i64 %a, %base
  %mul_n = mul i64 %next, %base
  %dig = sub i64 %a, %mul_n
  %rev0 = mul i64 %rev, %base
  %rev1 = add i64 %rev0, %dig
  %inv_n1 = fmul double %inv_n, %inv_base
  br label %loop
done:
  %rd = uitofp i64 %rev to double
  %vd = fmul double %rd, %inv_n
  %over = fcmp ogt double %vd, f0x3FEFFFFFFFFFFFFF
  %res = select i1 %over, double f0x3FEFFFFFFFFFFFFF, double %vd
  ret double %res
}

; API: FP64: Compute Owen-scrambled indexed radical inverse in full double precision.
define dso_local double @lml_owen_scrambled_radical_inverse_indexed_f64(i32 %base_idx, i64 %a_in, i32 %hash) nounwind memory(read) {
entry:
  %bi = urem i32 %base_idx, 1000
  %bi64 = zext i32 %bi to i64
  %pp = getelementptr [1000 x i32], ptr @lml_sequence_primes, i64 0, i64 %bi64
  %base32 = load i32, ptr %pp, align 4
  %base = zext i32 %base32 to i64
  %lim_div = udiv i64 -1, %base
  %limit = sub i64 %lim_div, %base
  %bd = uitofp i64 %base to double
  %inv_base = fdiv double 1.0, %bd
  %hash64 = zext i32 %hash to i64
  br label %loop
loop:
  %a = phi i64 [ %a_in, %entry ], [ %next, %step ]
  %rev = phi i64 [ 0, %entry ], [ %rev1, %step ]
  %inv_n = phi double [ 1.0, %entry ], [ %inv_n1, %step ]
  %om_inv = fsub double 1.0, %inv_n
  %prec_ok = fcmp olt double %om_inv, 1.0
  %not_ov = icmp ult i64 %rev, %limit
  %more = and i1 %prec_ok, %not_ov
  br i1 %more, label %step, label %done
step:
  %next = udiv i64 %a, %base
  %mul_n = mul i64 %next, %base
  %dig64 = sub i64 %a, %mul_n
  %dig32 = trunc i64 %dig64 to i32
  %hx = xor i64 %hash64, %rev
  %dh64 = call i64 @lml_mix_bits(i64 %hx)
  %dh32 = trunc i64 %dh64 to i32
  %pdig32 = call i32 @lml_permutation_element(i32 %dig32, i32 %base32, i32 %dh32)
  %pdig64 = zext i32 %pdig32 to i64
  %rev0 = mul i64 %rev, %base
  %rev1 = add i64 %rev0, %pdig64
  %inv_n1 = fmul double %inv_n, %inv_base
  br label %loop
done:
  %rd = uitofp i64 %rev to double
  %vd = fmul double %rd, %inv_n
  %over = fcmp ogt double %vd, f0x3FEFFFFFFFFFFFFF
  %res = select i1 %over, double f0x3FEFFFFFFFFFFFFF, double %vd
  ret double %res
}

; API: FP64: Read a normalized double pair from the borrowed PMJ02BN table.
define dso_local %struct.LmlVec2d @lml_get_pmj02bn_sample_f64(ptr captures(none) %points, i32 %set_idx, i32 %sample_idx) nounwind memory(read) {
entry:
  %s = urem i32 %set_idx, 5
  %k = and i32 %sample_idx, 65535
  %s64 = zext i32 %s to i64
  %k64 = zext i32 %k to i64
  %base = mul i64 %s64, 65536
  %idx = add i64 %base, %k64
  %u_idx = shl i64 %idx, 1
  %p0 = getelementptr i32, ptr %points, i64 %u_idx
  %u_idx1 = add i64 %u_idx, 1
  %p1 = getelementptr i32, ptr %points, i64 %u_idx1
  %u0 = load i32, ptr %p0, align 4
  %u1 = load i32, ptr %p1, align 4
  %f0 = uitofp i32 %u0 to double
  %f1 = uitofp i32 %u1 to double
  %x = fmul double %f0, f0x3DF0000000000000
  %y = fmul double %f1, f0x3DF0000000000000
  %ox = fcmp ogt double %x, f0x3FEFFFFFFFFFFFFF
  %oy = fcmp ogt double %y, f0x3FEFFFFFFFFFFFFF
  %cx = select i1 %ox, double f0x3FEFFFFFFFFFFFFF, double %x
  %cy = select i1 %oy, double f0x3FEFFFFFFFFFFFFF, double %y
  %r0 = insertvalue %struct.LmlVec2d poison, double %cx, 0
  %r1 = insertvalue %struct.LmlVec2d %r0, double %cy, 1
  ret %struct.LmlVec2d %r1
}

; API: FP64: Return a normalized double blue-noise texel from the 16-bit table.
define dso_local double @lml_bluenoise_unorm_f64(ptr captures(none) %tex, i32 %t, i32 %x, i32 %y) nounwind memory(argmem: read) {
entry:
  %v16 = call i16 @lml_bluenoise_texel_u16(ptr %tex, i32 %t, i32 %x, i32 %y)
  %v32 = zext i16 %v16 to i32
  %vf = uitofp i32 %v32 to double
  %res = fmul double %vf, f0x3EF0001000100010
  ret double %res
}

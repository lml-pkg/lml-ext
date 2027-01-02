; SPDX-License-Identifier: Apache-2.0 (see LICENSES/Apache-2.0.txt)
; Adapted and modified from pbrt-ports/ll/lib/math/sampling.ll, lib/math/scattering.ll and apps/pspec/samplers.ll.
; pbrt is Copyright(c) 1998-2020 Matt Pharr, Wenzel Jakob, and Greg Humphreys.

%struct.LmlVec2f = type { float, float }
; Exact pbrt-v4 DigitPermutation per-base descriptor (bi in 0..127)
; 0:base, 1:magic_m, 2:magic_sh, 3:n_digits, 4:perm_off, 5:tail_off, 6:inv_base_nd (float)
%struct.HaltonBaseInfo = type { i64, i64, i32, i32, i32, i32, float }
; 2-digit combined base-p^2 descriptor for small odd primes p=3..31 (bi=1..10)
; 0:base2, 1:magic_m2, 2:magic_sh2, 3:n_pairs, 4:perm2_off
%struct.HaltonBase2Info = type { i64, i64, i32, i32, i32 }
; Exact integer tail entry for early exit when a == 0 at digit d: rev_final = rev * pow_rem + tail_int
%struct.HaltonTailEntry = type { i64, i64 }

declare i32 @llvm.bitreverse.i32(i32)
declare i64 @llvm.bitreverse.i64(i64)
declare <8 x i32> @llvm.bitreverse.v8i32(<8 x i32>)
declare i32 @llvm.ctlz.i32(i32, i1)
declare i64 @llvm.cttz.i64(i64, i1)
declare i64 @lml_mix_bits(i64) memory(none)
declare i64 @lml_hash_u64(i64, i64) memory(none)
declare void @lml_cpu_relax()

@g_halton_lut_ready = internal global i32 0, align 4
@g_halton_b2_mask = internal global i64 0, align 8
@g_halton_info = internal global [128 x %struct.HaltonBaseInfo] zeroinitializer, align 64
@g_halton_perms = internal global [177523 x i16] zeroinitializer, align 64
@g_halton_tails = internal global [778 x %struct.HaltonTailEntry] zeroinitializer, align 64
; 2-digit combined base-p^2 tables for small odd primes p=3..31 (bi=1..10, 10859 entries = 21.2 KiB L1-resident)
@g_halton_info2 = internal global [11 x %struct.HaltonBase2Info] zeroinitializer, align 64
@g_halton_perms2 = internal global [10859 x i16] zeroinitializer, align 64

@lml_sequence_primes = hidden constant [1000 x i32] [
  i32 2, i32 3, i32 5, i32 7, i32 11, i32 13, i32 17, i32 19, i32 23, i32 29, i32 31, i32 37, i32 41, i32 43, i32 47, i32 53,
  i32 59, i32 61, i32 67, i32 71, i32 73, i32 79, i32 83, i32 89, i32 97, i32 101, i32 103, i32 107, i32 109, i32 113, i32 127, i32 131,
  i32 137, i32 139, i32 149, i32 151, i32 157, i32 163, i32 167, i32 173, i32 179, i32 181, i32 191, i32 193, i32 197, i32 199, i32 211, i32 223,
  i32 227, i32 229, i32 233, i32 239, i32 241, i32 251, i32 257, i32 263, i32 269, i32 271, i32 277, i32 281, i32 283, i32 293, i32 307, i32 311,
  i32 313, i32 317, i32 331, i32 337, i32 347, i32 349, i32 353, i32 359, i32 367, i32 373, i32 379, i32 383, i32 389, i32 397, i32 401, i32 409,
  i32 419, i32 421, i32 431, i32 433, i32 439, i32 443, i32 449, i32 457, i32 461, i32 463, i32 467, i32 479, i32 487, i32 491, i32 499, i32 503,
  i32 509, i32 521, i32 523, i32 541, i32 547, i32 557, i32 563, i32 569, i32 571, i32 577, i32 587, i32 593, i32 599, i32 601, i32 607, i32 613,
  i32 617, i32 619, i32 631, i32 641, i32 643, i32 647, i32 653, i32 659, i32 661, i32 673, i32 677, i32 683, i32 691, i32 701, i32 709, i32 719,
  i32 727, i32 733, i32 739, i32 743, i32 751, i32 757, i32 761, i32 769, i32 773, i32 787, i32 797, i32 809, i32 811, i32 821, i32 823, i32 827,
  i32 829, i32 839, i32 853, i32 857, i32 859, i32 863, i32 877, i32 881, i32 883, i32 887, i32 907, i32 911, i32 919, i32 929, i32 937, i32 941,
  i32 947, i32 953, i32 967, i32 971, i32 977, i32 983, i32 991, i32 997, i32 1009, i32 1013, i32 1019, i32 1021, i32 1031, i32 1033, i32 1039, i32 1049,
  i32 1051, i32 1061, i32 1063, i32 1069, i32 1087, i32 1091, i32 1093, i32 1097, i32 1103, i32 1109, i32 1117, i32 1123, i32 1129, i32 1151, i32 1153, i32 1163,
  i32 1171, i32 1181, i32 1187, i32 1193, i32 1201, i32 1213, i32 1217, i32 1223, i32 1229, i32 1231, i32 1237, i32 1249, i32 1259, i32 1277, i32 1279, i32 1283,
  i32 1289, i32 1291, i32 1297, i32 1301, i32 1303, i32 1307, i32 1319, i32 1321, i32 1327, i32 1361, i32 1367, i32 1373, i32 1381, i32 1399, i32 1409, i32 1423,
  i32 1427, i32 1429, i32 1433, i32 1439, i32 1447, i32 1451, i32 1453, i32 1459, i32 1471, i32 1481, i32 1483, i32 1487, i32 1489, i32 1493, i32 1499, i32 1511,
  i32 1523, i32 1531, i32 1543, i32 1549, i32 1553, i32 1559, i32 1567, i32 1571, i32 1579, i32 1583, i32 1597, i32 1601, i32 1607, i32 1609, i32 1613, i32 1619,
  i32 1621, i32 1627, i32 1637, i32 1657, i32 1663, i32 1667, i32 1669, i32 1693, i32 1697, i32 1699, i32 1709, i32 1721, i32 1723, i32 1733, i32 1741, i32 1747,
  i32 1753, i32 1759, i32 1777, i32 1783, i32 1787, i32 1789, i32 1801, i32 1811, i32 1823, i32 1831, i32 1847, i32 1861, i32 1867, i32 1871, i32 1873, i32 1877,
  i32 1879, i32 1889, i32 1901, i32 1907, i32 1913, i32 1931, i32 1933, i32 1949, i32 1951, i32 1973, i32 1979, i32 1987, i32 1993, i32 1997, i32 1999, i32 2003,
  i32 2011, i32 2017, i32 2027, i32 2029, i32 2039, i32 2053, i32 2063, i32 2069, i32 2081, i32 2083, i32 2087, i32 2089, i32 2099, i32 2111, i32 2113, i32 2129,
  i32 2131, i32 2137, i32 2141, i32 2143, i32 2153, i32 2161, i32 2179, i32 2203, i32 2207, i32 2213, i32 2221, i32 2237, i32 2239, i32 2243, i32 2251, i32 2267,
  i32 2269, i32 2273, i32 2281, i32 2287, i32 2293, i32 2297, i32 2309, i32 2311, i32 2333, i32 2339, i32 2341, i32 2347, i32 2351, i32 2357, i32 2371, i32 2377,
  i32 2381, i32 2383, i32 2389, i32 2393, i32 2399, i32 2411, i32 2417, i32 2423, i32 2437, i32 2441, i32 2447, i32 2459, i32 2467, i32 2473, i32 2477, i32 2503,
  i32 2521, i32 2531, i32 2539, i32 2543, i32 2549, i32 2551, i32 2557, i32 2579, i32 2591, i32 2593, i32 2609, i32 2617, i32 2621, i32 2633, i32 2647, i32 2657,
  i32 2659, i32 2663, i32 2671, i32 2677, i32 2683, i32 2687, i32 2689, i32 2693, i32 2699, i32 2707, i32 2711, i32 2713, i32 2719, i32 2729, i32 2731, i32 2741,
  i32 2749, i32 2753, i32 2767, i32 2777, i32 2789, i32 2791, i32 2797, i32 2801, i32 2803, i32 2819, i32 2833, i32 2837, i32 2843, i32 2851, i32 2857, i32 2861,
  i32 2879, i32 2887, i32 2897, i32 2903, i32 2909, i32 2917, i32 2927, i32 2939, i32 2953, i32 2957, i32 2963, i32 2969, i32 2971, i32 2999, i32 3001, i32 3011,
  i32 3019, i32 3023, i32 3037, i32 3041, i32 3049, i32 3061, i32 3067, i32 3079, i32 3083, i32 3089, i32 3109, i32 3119, i32 3121, i32 3137, i32 3163, i32 3167,
  i32 3169, i32 3181, i32 3187, i32 3191, i32 3203, i32 3209, i32 3217, i32 3221, i32 3229, i32 3251, i32 3253, i32 3257, i32 3259, i32 3271, i32 3299, i32 3301,
  i32 3307, i32 3313, i32 3319, i32 3323, i32 3329, i32 3331, i32 3343, i32 3347, i32 3359, i32 3361, i32 3371, i32 3373, i32 3389, i32 3391, i32 3407, i32 3413,
  i32 3433, i32 3449, i32 3457, i32 3461, i32 3463, i32 3467, i32 3469, i32 3491, i32 3499, i32 3511, i32 3517, i32 3527, i32 3529, i32 3533, i32 3539, i32 3541,
  i32 3547, i32 3557, i32 3559, i32 3571, i32 3581, i32 3583, i32 3593, i32 3607, i32 3613, i32 3617, i32 3623, i32 3631, i32 3637, i32 3643, i32 3659, i32 3671,
  i32 3673, i32 3677, i32 3691, i32 3697, i32 3701, i32 3709, i32 3719, i32 3727, i32 3733, i32 3739, i32 3761, i32 3767, i32 3769, i32 3779, i32 3793, i32 3797,
  i32 3803, i32 3821, i32 3823, i32 3833, i32 3847, i32 3851, i32 3853, i32 3863, i32 3877, i32 3881, i32 3889, i32 3907, i32 3911, i32 3917, i32 3919, i32 3923,
  i32 3929, i32 3931, i32 3943, i32 3947, i32 3967, i32 3989, i32 4001, i32 4003, i32 4007, i32 4013, i32 4019, i32 4021, i32 4027, i32 4049, i32 4051, i32 4057,
  i32 4073, i32 4079, i32 4091, i32 4093, i32 4099, i32 4111, i32 4127, i32 4129, i32 4133, i32 4139, i32 4153, i32 4157, i32 4159, i32 4177, i32 4201, i32 4211,
  i32 4217, i32 4219, i32 4229, i32 4231, i32 4241, i32 4243, i32 4253, i32 4259, i32 4261, i32 4271, i32 4273, i32 4283, i32 4289, i32 4297, i32 4327, i32 4337,
  i32 4339, i32 4349, i32 4357, i32 4363, i32 4373, i32 4391, i32 4397, i32 4409, i32 4421, i32 4423, i32 4441, i32 4447, i32 4451, i32 4457, i32 4463, i32 4481,
  i32 4483, i32 4493, i32 4507, i32 4513, i32 4517, i32 4519, i32 4523, i32 4547, i32 4549, i32 4561, i32 4567, i32 4583, i32 4591, i32 4597, i32 4603, i32 4621,
  i32 4637, i32 4639, i32 4643, i32 4649, i32 4651, i32 4657, i32 4663, i32 4673, i32 4679, i32 4691, i32 4703, i32 4721, i32 4723, i32 4729, i32 4733, i32 4751,
  i32 4759, i32 4783, i32 4787, i32 4789, i32 4793, i32 4799, i32 4801, i32 4813, i32 4817, i32 4831, i32 4861, i32 4871, i32 4877, i32 4889, i32 4903, i32 4909,
  i32 4919, i32 4931, i32 4933, i32 4937, i32 4943, i32 4951, i32 4957, i32 4967, i32 4969, i32 4973, i32 4987, i32 4993, i32 4999, i32 5003, i32 5009, i32 5011,
  i32 5021, i32 5023, i32 5039, i32 5051, i32 5059, i32 5077, i32 5081, i32 5087, i32 5099, i32 5101, i32 5107, i32 5113, i32 5119, i32 5147, i32 5153, i32 5167,
  i32 5171, i32 5179, i32 5189, i32 5197, i32 5209, i32 5227, i32 5231, i32 5233, i32 5237, i32 5261, i32 5273, i32 5279, i32 5281, i32 5297, i32 5303, i32 5309,
  i32 5323, i32 5333, i32 5347, i32 5351, i32 5381, i32 5387, i32 5393, i32 5399, i32 5407, i32 5413, i32 5417, i32 5419, i32 5431, i32 5437, i32 5441, i32 5443,
  i32 5449, i32 5471, i32 5477, i32 5479, i32 5483, i32 5501, i32 5503, i32 5507, i32 5519, i32 5521, i32 5527, i32 5531, i32 5557, i32 5563, i32 5569, i32 5573,
  i32 5581, i32 5591, i32 5623, i32 5639, i32 5641, i32 5647, i32 5651, i32 5653, i32 5657, i32 5659, i32 5669, i32 5683, i32 5689, i32 5693, i32 5701, i32 5711,
  i32 5717, i32 5737, i32 5741, i32 5743, i32 5749, i32 5779, i32 5783, i32 5791, i32 5801, i32 5807, i32 5813, i32 5821, i32 5827, i32 5839, i32 5843, i32 5849,
  i32 5851, i32 5857, i32 5861, i32 5867, i32 5869, i32 5879, i32 5881, i32 5897, i32 5903, i32 5923, i32 5927, i32 5939, i32 5953, i32 5981, i32 5987, i32 6007,
  i32 6011, i32 6029, i32 6037, i32 6043, i32 6047, i32 6053, i32 6067, i32 6073, i32 6079, i32 6089, i32 6091, i32 6101, i32 6113, i32 6121, i32 6131, i32 6133,
  i32 6143, i32 6151, i32 6163, i32 6173, i32 6197, i32 6199, i32 6203, i32 6211, i32 6217, i32 6221, i32 6229, i32 6247, i32 6257, i32 6263, i32 6269, i32 6271,
  i32 6277, i32 6287, i32 6299, i32 6301, i32 6311, i32 6317, i32 6323, i32 6329, i32 6337, i32 6343, i32 6353, i32 6359, i32 6361, i32 6367, i32 6373, i32 6379,
  i32 6389, i32 6397, i32 6421, i32 6427, i32 6449, i32 6451, i32 6469, i32 6473, i32 6481, i32 6491, i32 6521, i32 6529, i32 6547, i32 6551, i32 6553, i32 6563,
  i32 6569, i32 6571, i32 6577, i32 6581, i32 6599, i32 6607, i32 6619, i32 6637, i32 6653, i32 6659, i32 6661, i32 6673, i32 6679, i32 6689, i32 6691, i32 6701,
  i32 6703, i32 6709, i32 6719, i32 6733, i32 6737, i32 6761, i32 6763, i32 6779, i32 6781, i32 6791, i32 6793, i32 6803, i32 6823, i32 6827, i32 6829, i32 6833,
  i32 6841, i32 6857, i32 6863, i32 6869, i32 6871, i32 6883, i32 6899, i32 6907, i32 6911, i32 6917, i32 6947, i32 6949, i32 6959, i32 6961, i32 6967, i32 6971,
  i32 6977, i32 6983, i32 6991, i32 6997, i32 7001, i32 7013, i32 7019, i32 7027, i32 7039, i32 7043, i32 7057, i32 7069, i32 7079, i32 7103, i32 7109, i32 7121,
  i32 7127, i32 7129, i32 7151, i32 7159, i32 7177, i32 7187, i32 7193, i32 7207, i32 7211, i32 7213, i32 7219, i32 7229, i32 7237, i32 7243, i32 7247, i32 7253,
  i32 7283, i32 7297, i32 7307, i32 7309, i32 7321, i32 7331, i32 7333, i32 7349, i32 7351, i32 7369, i32 7393, i32 7411, i32 7417, i32 7433, i32 7451, i32 7457,
  i32 7459, i32 7477, i32 7481, i32 7487, i32 7489, i32 7499, i32 7507, i32 7517, i32 7523, i32 7529, i32 7537, i32 7541, i32 7547, i32 7549, i32 7559, i32 7561,
  i32 7573, i32 7577, i32 7583, i32 7589, i32 7591, i32 7603, i32 7607, i32 7621, i32 7639, i32 7643, i32 7649, i32 7669, i32 7673, i32 7681, i32 7687, i32 7691,
  i32 7699, i32 7703, i32 7717, i32 7723, i32 7727, i32 7741, i32 7753, i32 7757, i32 7759, i32 7789, i32 7793, i32 7817, i32 7823, i32 7829, i32 7841, i32 7853,
  i32 7867, i32 7873, i32 7877, i32 7879, i32 7883, i32 7901, i32 7907, i32 7919
], align 4

; Low-Discrepancy Generators (Halton RadicalInverse, Sobol, PMJ02BN, BlueNoise)
; ============================================================================

; API: Pass a prime-table index, not the base. Map the integer's reversed digits to [0,1).
define dso_local float @lml_radical_inverse_indexed(i32 %base_idx, i64 %a_in) nounwind memory(read) {
entry:
  %bi = urem i32 %base_idx, 1000
  %is_b0 = icmp eq i32 %bi, 0
  br i1 %is_b0, label %fast_b2, label %chk_b3
fast_b2:
  ; O(1) bitreverse base-2 radical inverse (exact for all 64-bit a; top53 < 2^53 -> single vcvtsi2sd!)
  %rev64 = call i64 @llvm.bitreverse.i64(i64 %a_in)
  %top53 = lshr i64 %rev64, 11
  %d2 = sitofp i64 %top53 to double
  %vd2 = fmul double %d2, f0x3CA0000000000000 ; 2^-53
  %v2 = fptrunc double %vd2 to float
  %ov2 = fcmp ogt float %v2, f0x3F7FFFFF
  %res2 = select i1 %ov2, float f0x3F7FFFFF, float %v2
  ret float %res2
chk_b3:
  %is_b1 = icmp eq i32 %bi, 1
  br i1 %is_b1, label %loop_b3, label %gen_init
loop_b3:
  ; Constant base-3 loop (LLVM compiles udiv 3 -> 1 mulq, zero divq; i63 cap -> single vcvtsi2sd!)
  %a3 = phi i64 [ %a_in, %chk_b3 ], [ %next3, %step_b3 ]
  %rev3 = phi i64 [ 0, %chk_b3 ], [ %rev3_1, %step_b3 ]
  %inv3 = phi double [ 1.0, %chk_b3 ], [ %inv3_1, %step_b3 ]
  %a3_nz = icmp ne i64 %a3, 0
  %not_ov3 = icmp ule i64 %rev3, 3074457345618258601 ; (INT64_MAX - 3) / 3
  %more3 = and i1 %a3_nz, %not_ov3
  br i1 %more3, label %step_b3, label %done
step_b3:
  %next3 = udiv i64 %a3, 3
  %mul3 = mul i64 %next3, 3
  %dig3 = sub i64 %a3, %mul3
  %rev3_0 = mul i64 %rev3, 3
  %rev3_1 = add i64 %rev3_0, %dig3
  %inv3_1 = fmul double %inv3, f0x3FD5555555555555 ; 1.0 / 3.0
  br label %loop_b3
gen_init:
  %bi64 = zext i32 %bi to i64
  %pp = getelementptr [1000 x i32], ptr @lml_sequence_primes, i64 0, i64 %bi64
  %base32 = load i32, ptr %pp, align 4
  %base = zext i32 %base32 to i64
  %lim_num = sub i64 9223372036854775807, %base
  %limit = udiv i64 %lim_num, %base
  %bd = sitofp i64 %base to double
  %inv_base = fdiv double 1.0, %bd
  br label %loop
loop:
  %a = phi i64 [ %a_in, %gen_init ], [ %next, %step ]
  %rev = phi i64 [ 0, %gen_init ], [ %rev1, %step ]
  %inv_n = phi double [ 1.0, %gen_init ], [ %inv_n1, %step ]
  %a_nz = icmp ne i64 %a, 0
  %not_ov = icmp ule i64 %rev, %limit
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
  %rev_f = phi i64 [ %rev3, %loop_b3 ], [ %rev, %loop ]
  %inv_f = phi double [ %inv3, %loop_b3 ], [ %inv_n, %loop ]
  %rd = sitofp i64 %rev_f to double
  %vd = fmul double %rd, %inv_f
  %v = fptrunc double %vd to float
  %over = fcmp ogt float %v, f0x3F7FFFFF
  %res = select i1 %over, float f0x3F7FFFFF, float %v
  ret float %res
}

; API: Permute an unsigned index i below a positive length l with a fixed seed. The result stays below l.
define dso_local i32 @lml_permutation_element(i32 %i_in, i32 %l, i32 %p) nounwind memory(none) alwaysinline {
entry:
  %le1 = icmp ule i32 %l, 1
  br i1 %le1, label %ret0, label %prep
ret0:
  ret i32 0
prep:
  %i0 = urem i32 %i_in, %l
  %w0 = sub i32 %l, 1
  %w1s = lshr i32 %w0, 1
  %w1 = or i32 %w0, %w1s
  %w2s = lshr i32 %w1, 2
  %w2 = or i32 %w1, %w2s
  %w3s = lshr i32 %w2, 4
  %w3 = or i32 %w2, %w3s
  %w4s = lshr i32 %w3, 8
  %w4 = or i32 %w3, %w4s
  %w5s = lshr i32 %w4, 16
  %w = or i32 %w4, %w5s
  %p16 = lshr i32 %p, 16
  %p8 = lshr i32 %p, 8
  %p23 = lshr i32 %p, 23
  %p27 = lshr i32 %p, 27
  %m27 = or i32 %p27, 1
  br label %walk
walk:
  %x0 = phi i32 [ %i0, %prep ], [ %x17, %walk ]
  %x1 = xor i32 %x0, %p
  %x2 = mul i32 %x1, -512718531 ; 0xe170893d
  %x3 = xor i32 %x2, %p16
  %xw3 = and i32 %x3, %w
  %x3s = lshr i32 %xw3, 4
  %x4 = xor i32 %x3, %x3s
  %x5 = xor i32 %x4, %p8
  %x6 = mul i32 %x5, 153742143 ; 0x0929eb3f
  %x7 = xor i32 %x6, %p23
  %xw7 = and i32 %x7, %w
  %x7s = lshr i32 %xw7, 1
  %x8 = xor i32 %x7, %x7s
  %x9 = mul i32 %x8, %m27
  %x10 = mul i32 %x9, 1765145193 ; 0x6935fa69
  %xw10 = and i32 %x10, %w
  %x10s = lshr i32 %xw10, 11
  %x11 = xor i32 %x10, %x10s
  %x12 = mul i32 %x11, 1960620803 ; 0x74dcb303
  %xw12 = and i32 %x12, %w
  %x12s = lshr i32 %xw12, 2
  %x13 = xor i32 %x12, %x12s
  %x14 = mul i32 %x13, -1638916925 ; 0x9e501cc3
  %xw14 = and i32 %x14, %w
  %x14s = lshr i32 %xw14, 2
  %x15 = xor i32 %x14, %x14s
  %x16 = mul i32 %x15, -933190689 ; 0xc860a3df
  %xw16 = and i32 %x16, %w
  %x16s = lshr i32 %xw16, 5
  %x17 = xor i32 %xw16, %x16s
  %oob = icmp uge i32 %x17, %l
  br i1 %oob, label %walk, label %done
done:
  %sum = add i32 %x17, %p
  %res = urem i32 %sum, %l
  ret i32 %res
}

; Exact pbrt-v4 OwenScrambledRadicalInverse(baseIndex, a, hash)
; API: Supply a prime-table index and a scramble hash. Reusing both gives a deterministic reversed-digit sequence.
define dso_local float @lml_owen_scrambled_radical_inverse_indexed(i32 %base_idx, i64 %a_in, i32 %hash) nounwind memory(read) {
entry:
  %bi = urem i32 %base_idx, 1000
  %bi64 = zext i32 %bi to i64
  %pp = getelementptr [1000 x i32], ptr @lml_sequence_primes, i64 0, i64 %bi64
  %base32 = load i32, ptr %pp, align 4
  %base = zext i32 %base32 to i64
  %lim_div = udiv i64 9223372036854775807, %base
  %limit = sub i64 %lim_div, %base
  %bd = sitofp i64 %base to double
  %inv_base = fdiv double 1.0, %bd
  %hash64 = zext i32 %hash to i64
  br label %loop
loop:
  %a = phi i64 [ %a_in, %entry ], [ %next, %step ]
  %rev = phi i64 [ 0, %entry ], [ %rev1, %step ]
  %inv_n = phi double [ 1.0, %entry ], [ %inv_n1, %step ]
  ; Stop once inv_n <= 2^-25 (1.0f - (float)inv_n == 1.0f) or rev >= limit
  %prec_ok = fcmp ogt double %inv_n, f0x3E60000000000000 ; 2^-25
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
  %rd = sitofp i64 %rev to double
  %vd = fmul double %rd, %inv_n
  %v = fptrunc double %vd to float
  %over = fcmp ogt float %v, f0x3F7FFFFF
  %res = select i1 %over, float f0x3F7FFFFF, float %v
  ret float %res
}

; Compute exact 64-bit unsigned divider (magic_m, magic_sh) for any odd base >= 3 (or (0,0) for base == 2)
define internal { i64, i32 } @halton_compute_magic(i32 %base32) nounwind memory(none) {
entry:
  %is_b2 = icmp eq i32 %base32, 2
  br i1 %is_b2, label %ret_b2, label %calc
ret_b2:
  ret { i64, i32 } zeroinitializer
calc:
  %base = zext i32 %base32 to i64
  %bm1 = sub i32 %base32, 1
  %lz = call i32 @llvm.ctlz.i32(i32 %bm1, i1 true)
  %l = sub i32 32, %lz
  %l64 = zext i32 %l to i64
  %pow2l = shl i64 1, %l64
  %rem0 = sub i64 %pow2l, %base
  %bm1_64 = zext i32 %bm1 to i64
  br label %magic_loop
magic_loop:
  %mbit = phi i64 [ 63, %calc ], [ %mbit_next, %magic_loop ]
  %mrem = phi i64 [ %rem0, %calc ], [ %mrem_next, %magic_loop ]
  %mq = phi i64 [ 0, %calc ], [ %mq_next, %magic_loop ]
  %bm1_sh = lshr i64 %bm1_64, %mbit
  %bm1_b = and i64 %bm1_sh, 1
  %mrem_s = shl i64 %mrem, 1
  %mrem_in = or i64 %mrem_s, %bm1_b
  %mge = icmp uge i64 %mrem_in, %base
  %mrem_sub = sub i64 %mrem_in, %base
  %mrem_next = select i1 %mge, i64 %mrem_sub, i64 %mrem_in
  %mq_s = shl i64 %mq, 1
  %mq_1 = or i64 %mq_s, 1
  %mq_next = select i1 %mge, i64 %mq_1, i64 %mq_s
  %mbit_next = sub i64 %mbit, 1
  %m_more = icmp ne i64 %mbit, 0
  br i1 %m_more, label %magic_loop, label %done
done:
  %msh = sub i32 %l, 1
  %r0 = insertvalue { i64, i32 } poison, i64 %mq_next, 0
  %r1 = insertvalue { i64, i32 } %r0, i32 %msh, 1
  ret { i64, i32 } %r1
}

; Exact pbrt-v4 (uint32_t)Hash(int a, int b, uint32_t c) = (uint32_t)MurmurHash64A(12 bytes, seed=0)
define internal i32 @halton_murmur64a_3x32(i32 %a, i32 %b, i32 %c) nounwind memory(none) alwaysinline {
entry:
  %a64 = zext i32 %a to i64
  %b64 = zext i32 %b to i64
  %b_sh = shl i64 %b64, 32
  %k0 = or i64 %a64, %b_sh
  %k1 = mul i64 %k0, -4132994306676758123 ; 0xc6a4a7935bd1e995
  %k1s = lshr i64 %k1, 47
  %k2 = xor i64 %k1, %k1s
  %k3 = mul i64 %k2, -4132994306676758123
  %h0 = mul i64 12, -4132994306676758123
  %h1 = xor i64 %h0, %k3
  %h2 = mul i64 %h1, -4132994306676758123
  %c64 = zext i32 %c to i64
  %h3 = xor i64 %h2, %c64
  %h4 = mul i64 %h3, -4132994306676758123
  %h4s = lshr i64 %h4, 47
  %h5 = xor i64 %h4, %h4s
  %h6 = mul i64 %h5, -4132994306676758123
  %h6s = lshr i64 %h6, 47
  %h7 = xor i64 %h6, %h6s
  %res = trunc i64 %h7 to i32
  ret i32 %res
}

; Build exact pbrt-v4 DigitPermutation tables for bi in [0, 128) (seed=0), plus base-2 XOR mask & integer tail tables
define internal void @halton_build_tables() nounwind {
entry:
  br label %prime_loop
prime_loop:
  %bi = phi i64 [ 0, %entry ], [ %bi_next, %prime_done ]
  %poff = phi i64 [ 0, %entry ], [ %row_off, %prime_done ]
  %toff = phi i64 [ 0, %entry ], [ %toff_next, %prime_done ]
  %p_done = icmp uge i64 %bi, 128
  br i1 %p_done, label %all_done, label %prime_body
prime_body:
  %pp = getelementptr [1000 x i32], ptr @lml_sequence_primes, i64 0, i64 %bi
  %base32 = load i32, ptr %pp, align 4
  %base = zext i32 %base32 to i64
  %bm1 = sub i32 %base32, 1
  %bf = uitofp i32 %base32 to float
  %bm1f = uitofp i32 %bm1 to float
  %inv_b = fdiv float 1.0, %bf
  br label %nd_loop
nd_loop:
  %nd = phi i32 [ 0, %prime_body ], [ %nd_next, %nd_step ]
  %inv_bm = phi float [ 1.0, %prime_body ], [ %inv_bm_next, %nd_step ]
  %bm1_p = fmul float %bm1f, %inv_bm
  %om_p = fsub float 1.0, %bm1_p
  %nd_cont = fcmp olt float %om_p, 1.0
  br i1 %nd_cont, label %nd_step, label %nd_done
nd_step:
  %nd_next = add nuw nsw i32 %nd, 1
  %inv_bm_next = fmul float %inv_bm, %inv_b
  br label %nd_loop
nd_done:
  %mg = call { i64, i32 } @halton_compute_magic(i32 %base32)
  %magic_m = extractvalue { i64, i32 } %mg, 0
  %magic_sh = extractvalue { i64, i32 } %mg, 1
  br label %di_loop
di_loop:
  %di = phi i32 [ 0, %nd_done ], [ %di_next, %di_done ]
  %row_off = phi i64 [ %poff, %nd_done ], [ %row_off_next, %di_done ]
  %b2m = phi i64 [ 0, %nd_done ], [ %b2m_next, %di_done ]
  %di_end = icmp sge i32 %di, %nd
  br i1 %di_end, label %build_tails, label %di_body
di_body:
  %dseed = call i32 @halton_murmur64a_3x32(i32 %base32, i32 %di, i32 0)
  br label %dig_loop
dig_loop:
  %d = phi i32 [ 0, %di_body ], [ %d_next, %dig_loop ]
  %pd = call i32 @lml_permutation_element(i32 %d, i32 %base32, i32 %dseed)
  %pd16 = trunc i32 %pd to i16
  %d64 = zext i32 %d to i64
  %pidx = add i64 %row_off, %d64
  %pdst = getelementptr [177523 x i16], ptr @g_halton_perms, i64 0, i64 %pidx
  store i16 %pd16, ptr %pdst, align 2
  %d_next = add nuw nsw i32 %d, 1
  %d_more = icmp ult i32 %d_next, %base32
  br i1 %d_more, label %dig_loop, label %di_done
di_done:
  %p0_p = getelementptr [177523 x i16], ptr @g_halton_perms, i64 0, i64 %row_off
  %p0_16 = load i16, ptr %p0_p, align 2
  %p0_64 = zext i16 %p0_16 to i64
  %b2m_sh = shl i64 %b2m, 1
  %b2m_next = or i64 %b2m_sh, %p0_64
  %row_off_next = add i64 %row_off, %base
  %di_next = add nuw nsw i32 %di, 1
  br label %di_loop
build_tails:
  %is_b0 = icmp eq i64 %bi, 0
  br i1 %is_b0, label %store_b2m, label %tail_init
store_b2m:
  store i64 %b2m, ptr @g_halton_b2_mask, align 8
  br label %tail_init
tail_init:
  %nd64 = zext nneg i32 %nd to i64
  %tn_idx = add i64 %toff, %nd64
  %tn_p = getelementptr [778 x %struct.HaltonTailEntry], ptr @g_halton_tails, i64 0, i64 %tn_idx
  %tn0 = getelementptr %struct.HaltonTailEntry, ptr %tn_p, i64 0, i32 0
  %tn1 = getelementptr %struct.HaltonTailEntry, ptr %tn_p, i64 0, i32 1
  store i64 1, ptr %tn0, align 8
  store i64 0, ptr %tn1, align 8
  %td_init = sub nsw i32 %nd, 1
  br label %tail_loop
tail_loop:
  %td = phi i32 [ %td_init, %tail_init ], [ %td_next, %tail_step ]
  %pr_prev = phi i64 [ 1, %tail_init ], [ %pr_cur, %tail_step ]
  %ti_prev = phi i64 [ 0, %tail_init ], [ %ti_cur, %tail_step ]
  %td_done = icmp slt i32 %td, 0
  br i1 %td_done, label %prime_done, label %tail_step
tail_step:
  %td64 = zext nneg i32 %td to i64
  %td_row = mul i64 %td64, %base
  %td_pidx = add i64 %poff, %td_row
  %td_pp = getelementptr [177523 x i16], ptr @g_halton_perms, i64 0, i64 %td_pidx
  %td_p0_16 = load i16, ptr %td_pp, align 2
  %td_p0 = zext i16 %td_p0_16 to i64
  %pr_cur = mul i64 %pr_prev, %base
  %ti_add = mul i64 %td_p0, %pr_prev
  %ti_cur = add i64 %ti_add, %ti_prev
  %te_idx = add i64 %toff, %td64
  %te_p = getelementptr [778 x %struct.HaltonTailEntry], ptr @g_halton_tails, i64 0, i64 %te_idx
  %te0 = getelementptr %struct.HaltonTailEntry, ptr %te_p, i64 0, i32 0
  %te1 = getelementptr %struct.HaltonTailEntry, ptr %te_p, i64 0, i32 1
  store i64 %pr_cur, ptr %te0, align 8
  store i64 %ti_cur, ptr %te1, align 8
  %td_next = sub nsw i32 %td, 1
  br label %tail_loop
prime_done:
  %info_p = getelementptr [128 x %struct.HaltonBaseInfo], ptr @g_halton_info, i64 0, i64 %bi
  %ip0 = getelementptr %struct.HaltonBaseInfo, ptr %info_p, i64 0, i32 0
  %ip1 = getelementptr %struct.HaltonBaseInfo, ptr %info_p, i64 0, i32 1
  %ip2 = getelementptr %struct.HaltonBaseInfo, ptr %info_p, i64 0, i32 2
  %ip3 = getelementptr %struct.HaltonBaseInfo, ptr %info_p, i64 0, i32 3
  %ip4 = getelementptr %struct.HaltonBaseInfo, ptr %info_p, i64 0, i32 4
  %ip5 = getelementptr %struct.HaltonBaseInfo, ptr %info_p, i64 0, i32 5
  %ip6 = getelementptr %struct.HaltonBaseInfo, ptr %info_p, i64 0, i32 6
  %poff32 = trunc i64 %poff to i32
  %toff32 = trunc i64 %toff to i32
  store i64 %base, ptr %ip0, align 8
  store i64 %magic_m, ptr %ip1, align 8
  store i32 %magic_sh, ptr %ip2, align 4
  store i32 %nd, ptr %ip3, align 4
  store i32 %poff32, ptr %ip4, align 4
  store i32 %toff32, ptr %ip5, align 4
  store float %inv_bm, ptr %ip6, align 4
  %nd_p1 = add nuw nsw i64 %nd64, 1
  %toff_next = add i64 %toff, %nd_p1
  %bi_next = add nuw nsw i64 %bi, 1
  br label %prime_loop
all_done:
  ret void
}

; Build 2-digit combined base-p^2 DigitPermutation LUTs for small odd primes p=3..31 (bi=1..10, 21.2 KiB total)
define internal void @halton_build_base2_tables() nounwind {
entry:
  br label %b2_loop
b2_loop:
  %bi = phi i64 [ 1, %entry ], [ %bi_next, %b2_done ]
  %off2 = phi i64 [ 0, %entry ], [ %cur_off2, %b2_done ]
  %done = icmp uge i64 %bi, 11
  br i1 %done, label %ret_all, label %b2_body
b2_body:
  %info1 = getelementptr [128 x %struct.HaltonBaseInfo], ptr @g_halton_info, i64 0, i64 %bi
  %b1_p = getelementptr %struct.HaltonBaseInfo, ptr %info1, i64 0, i32 0
  %nd_p = getelementptr %struct.HaltonBaseInfo, ptr %info1, i64 0, i32 3
  %o1_p = getelementptr %struct.HaltonBaseInfo, ptr %info1, i64 0, i32 4
  %base = load i64, ptr %b1_p, align 8
  %nd = load i32, ptr %nd_p, align 4
  %off1_32 = load i32, ptr %o1_p, align 4
  %off1 = zext i32 %off1_32 to i64
  %npairs = lshr i32 %nd, 1
  %base2 = mul i64 %base, %base
  %base2_32 = trunc i64 %base2 to i32
  %mg2 = call { i64, i32 } @halton_compute_magic(i32 %base2_32)
  %magic_m2 = extractvalue { i64, i32 } %mg2, 0
  %magic_sh2 = extractvalue { i64, i32 } %mg2, 1
  %base16 = trunc i64 %base to i16
  br label %pair_loop
pair_loop:
  %k = phi i32 [ 0, %b2_body ], [ %k_next, %pair_done ]
  %cur_off2 = phi i64 [ %off2, %b2_body ], [ %cur_off2_next, %pair_done ]
  %k_end = icmp sge i32 %k, %npairs
  br i1 %k_end, label %b2_done, label %pair_body
pair_body:
  %k64 = zext nneg i32 %k to i64
  %dlo_idx = shl i64 %k64, 1
  %dhi_idx = or i64 %dlo_idx, 1
  %row_lo_off = mul i64 %dlo_idx, %base
  %row_hi_off = mul i64 %dhi_idx, %base
  %p_lo_base = add i64 %off1, %row_lo_off
  %p_hi_base = add i64 %off1, %row_hi_off
  br label %dh_loop
dh_loop:
  %dh = phi i64 [ 0, %pair_body ], [ %dh_next, %dh_done ]
  %dh_end = icmp uge i64 %dh, %base
  br i1 %dh_end, label %pair_done, label %dh_body
dh_body:
  %ph_idx = add i64 %p_hi_base, %dh
  %ph_p = getelementptr [177523 x i16], ptr @g_halton_perms, i64 0, i64 %ph_idx
  %p_dh = load i16, ptr %ph_p, align 2
  %row2 = mul i64 %dh, %base
  %row2_off = add i64 %cur_off2, %row2
  br label %dl_loop
dl_loop:
  %dl = phi i64 [ 0, %dh_body ], [ %dl_next, %dl_loop ]
  %pl_idx = add i64 %p_lo_base, %dl
  %pl_p = getelementptr [177523 x i16], ptr @g_halton_perms, i64 0, i64 %pl_idx
  %p_dl = load i16, ptr %pl_p, align 2
  ; dig2 = dl + dh * base -> perm2[k][dig2] = perm[2k][dl] * base + perm[2k+1][dh]
  %hi_dig = mul i16 %p_dl, %base16
  %comb = add i16 %hi_dig, %p_dh
  %dst_idx = add i64 %row2_off, %dl
  %dst_p = getelementptr [10859 x i16], ptr @g_halton_perms2, i64 0, i64 %dst_idx
  store i16 %comb, ptr %dst_p, align 2
  %dl_next = add nuw nsw i64 %dl, 1
  %dl_more = icmp ult i64 %dl_next, %base
  br i1 %dl_more, label %dl_loop, label %dh_done
dh_done:
  %dh_next = add nuw nsw i64 %dh, 1
  br label %dh_loop
pair_done:
  %cur_off2_next = add i64 %cur_off2, %base2
  %k_next = add nuw nsw i32 %k, 1
  br label %pair_loop
b2_done:
  %info2 = getelementptr [11 x %struct.HaltonBase2Info], ptr @g_halton_info2, i64 0, i64 %bi
  %j0 = getelementptr %struct.HaltonBase2Info, ptr %info2, i64 0, i32 0
  %j1 = getelementptr %struct.HaltonBase2Info, ptr %info2, i64 0, i32 1
  %j2 = getelementptr %struct.HaltonBase2Info, ptr %info2, i64 0, i32 2
  %j3 = getelementptr %struct.HaltonBase2Info, ptr %info2, i64 0, i32 3
  %j4 = getelementptr %struct.HaltonBase2Info, ptr %info2, i64 0, i32 4
  %off2_32 = trunc i64 %off2 to i32
  store i64 %base2, ptr %j0, align 8
  store i64 %magic_m2, ptr %j1, align 8
  store i32 %magic_sh2, ptr %j2, align 4
  store i32 %npairs, ptr %j3, align 4
  store i32 %off2_32, ptr %j4, align 4
  %bi_next = add nuw nsw i64 %bi, 1
  br label %b2_loop
ret_all:
  ret void
}

; Thread-safe lazy initialization of exact pbrt-v4 DigitPermutation 0..127 + 2-digit p=3..31 tables
define internal void @halton_lut_ensure_init() nounwind noinline cold {
entry:
  br label %check
check:
  %r = load atomic i32, ptr @g_halton_lut_ready acquire, align 4
  %done = icmp eq i32 %r, 2
  br i1 %done, label %ret_ok, label %chk_busy
chk_busy:
  %busy = icmp eq i32 %r, 1
  br i1 %busy, label %wait_yield, label %try_claim
wait_yield:
  ; Recheck the acquire load until the one-time table build is published.
  call void @lml_cpu_relax()
  br label %check
try_claim:
  %cx = cmpxchg ptr @g_halton_lut_ready, i32 0, i32 1 acq_rel acquire, align 4
  %won = extractvalue { i32, i1 } %cx, 1
  br i1 %won, label %build, label %check
build:
  call void @halton_build_tables()
  call void @halton_build_base2_tables()
  store atomic i32 2, ptr @g_halton_lut_ready release, align 4
  br label %ret_ok
ret_ok:
  ret void
}

; Public one-shot initializer called from pbrt_sampler_init (Halton) to eliminate per-draw atomic load
; API: Finish one-time digit table initialization before using the preinitialized sampling entry point.
define dso_local void @lml_halton_lut_init() nounwind {
entry:
  %r = load atomic i32, ptr @g_halton_lut_ready acquire, align 4
  %ok = icmp eq i32 %r, 2
  br i1 %ok, label %done, label %init
init:
  call void @halton_lut_ensure_init()
  br label %done
done:
  ret void
}

; Exact on-the-fly pbrt-v4 DigitPermutation ScrambledRadicalInverse for bi >= 128 (<=4 digits) or seed != 0
define internal float @halton_sri_onthefly(i32 %bi, i64 %a_in, i32 %seed) nounwind noinline {
entry:
  %bi64 = zext i32 %bi to i64
  %pp = getelementptr [1000 x i32], ptr @lml_sequence_primes, i64 0, i64 %bi64
  %base32 = load i32, ptr %pp, align 4
  %base = zext i32 %base32 to i64
  %bm1 = sub i32 %base32, 1
  %bf = uitofp i32 %base32 to float
  %bm1f = uitofp i32 %bm1 to float
  %inv_b = fdiv float 1.0, %bf
  br label %loop
loop:
  %a = phi i64 [ %a_in, %entry ], [ %next, %step ]
  %rev = phi i64 [ 0, %entry ], [ %rev1, %step ]
  %inv_bm = phi float [ 1.0, %entry ], [ %inv_bm1, %step ]
  %di = phi i32 [ 0, %entry ], [ %di1, %step ]
  %bm1_p = fmul float %bm1f, %inv_bm
  %om_p = fsub float 1.0, %bm1_p
  %cont = fcmp olt float %om_p, 1.0
  br i1 %cont, label %step, label %done
step:
  %next = udiv i64 %a, %base
  %mul_n = mul i64 %next, %base
  %dig64 = sub i64 %a, %mul_n
  %dig32 = trunc i64 %dig64 to i32
  %dseed = call i32 @halton_murmur64a_3x32(i32 %base32, i32 %di, i32 %seed)
  %pdig32 = call i32 @lml_permutation_element(i32 %dig32, i32 %base32, i32 %dseed)
  %pdig = zext i32 %pdig32 to i64
  %rev0 = mul i64 %rev, %base
  %rev1 = add i64 %rev0, %pdig
  %inv_bm1 = fmul float %inv_bm, %inv_b
  %di1 = add nuw nsw i32 %di, 1
  br label %loop
done:
  %rf = uitofp i64 %rev to float
  %v = fmul float %inv_bm, %rf
  %over = fcmp ogt float %v, f0x3F7FFFFF
  %res = select i1 %over, float f0x3F7FFFFF, float %v
  ret float %res
}

; Core exact pbrt-v4 DigitPermutation ScrambledRadicalInverse (seed == 0, 0..127 LUT initialized):
; - bi == 0: O(1) 25-bit bitreverse ^ mask (0-ULP exact)
; - bi in 1..10 (p=3..31): 2-digit combined base-p^2 L1 LUT + exact integer tail early exit (ZERO divq, 0-ULP exact)
; - bi in 11..127: 1-digit LUT + exact 64-bit magic divider + exact integer tail early exit (ZERO divq, 0-ULP exact)
; - bi in 128..999: on-the-fly (only 3-4 digits, 0-ULP exact)
define internal float @halton_sri_lut_core(i32 %bi, i64 %a_in) nounwind alwaysinline {
entry:
  %is_b0 = icmp eq i32 %bi, 0
  br i1 %is_b0, label %fast_b2, label %chk_rng

fast_b2:
  %rev64 = call i64 @llvm.bitreverse.i64(i64 %a_in)
  %r25 = lshr i64 %rev64, 39
  %mask = load i64, ptr @g_halton_b2_mask, align 8
  %rev_b2 = xor i64 %r25, %mask
  %rf_b2 = sitofp i64 %rev_b2 to float
  %v2 = fmul float %rf_b2, f0x33000000 ; 2^-25
  %ov2 = fcmp ogt float %v2, f0x3F7FFFFF
  %res2 = select i1 %ov2, float f0x3F7FFFFF, float %v2
  ret float %res2

chk_rng:
  %is_ext = icmp uge i32 %bi, 128
  br i1 %is_ext, label %do_ext, label %load_info

do_ext:
  %rext = call float @halton_sri_onthefly(i32 %bi, i64 %a_in, i32 0)
  ret float %rext

load_info:
  %bi64 = zext i32 %bi to i64
  %info_p = getelementptr [128 x %struct.HaltonBaseInfo], ptr @g_halton_info, i64 0, i64 %bi64
  %ip0 = getelementptr %struct.HaltonBaseInfo, ptr %info_p, i64 0, i32 0
  %ip1 = getelementptr %struct.HaltonBaseInfo, ptr %info_p, i64 0, i32 1
  %ip2 = getelementptr %struct.HaltonBaseInfo, ptr %info_p, i64 0, i32 2
  %ip3 = getelementptr %struct.HaltonBaseInfo, ptr %info_p, i64 0, i32 3
  %ip4 = getelementptr %struct.HaltonBaseInfo, ptr %info_p, i64 0, i32 4
  %ip5 = getelementptr %struct.HaltonBaseInfo, ptr %info_p, i64 0, i32 5
  %ip6 = getelementptr %struct.HaltonBaseInfo, ptr %info_p, i64 0, i32 6
  %base = load i64, ptr %ip0, align 8
  %magic_m = load i64, ptr %ip1, align 8
  %magic_sh32 = load i32, ptr %ip2, align 4
  %nd = load i32, ptr %ip3, align 4
  %poff32 = load i32, ptr %ip4, align 4
  %toff32 = load i32, ptr %ip5, align 4
  %inv_bm = load float, ptr %ip6, align 4
  %a_zero = icmp eq i64 %a_in, 0
  br i1 %a_zero, label %finish, label %chk_2d

chk_2d:
  %use_2d = icmp ule i32 %bi, 10
  br i1 %use_2d, label %prep_2d, label %prep_1d

prep_2d:
  %info2_p = getelementptr [11 x %struct.HaltonBase2Info], ptr @g_halton_info2, i64 0, i64 %bi64
  %j0 = getelementptr %struct.HaltonBase2Info, ptr %info2_p, i64 0, i32 0
  %j1 = getelementptr %struct.HaltonBase2Info, ptr %info2_p, i64 0, i32 1
  %j2 = getelementptr %struct.HaltonBase2Info, ptr %info2_p, i64 0, i32 2
  %j3 = getelementptr %struct.HaltonBase2Info, ptr %info2_p, i64 0, i32 3
  %j4 = getelementptr %struct.HaltonBase2Info, ptr %info2_p, i64 0, i32 4
  %base2 = load i64, ptr %j0, align 8
  %magic_m2 = load i64, ptr %j1, align 8
  %magic_sh2_32 = load i32, ptr %j2, align 4
  %npairs = load i32, ptr %j3, align 4
  %poff2_32 = load i32, ptr %j4, align 4
  %poff2 = zext i32 %poff2_32 to i64
  %row2_init = getelementptr [10859 x i16], ptr @g_halton_perms2, i64 0, i64 %poff2
  %m2_128 = zext i64 %magic_m2 to i128
  %sh2_64 = zext i32 %magic_sh2_32 to i64
  br label %step_2d

step_2d:
  %a2 = phi i64 [ %a_in, %prep_2d ], [ %next2, %step_2d ]
  %rev2 = phi i64 [ 0, %prep_2d ], [ %rev2_1, %step_2d ]
  %k2 = phi i32 [ 0, %prep_2d ], [ %k2_1, %step_2d ]
  %row2_p = phi ptr [ %row2_init, %prep_2d ], [ %row2_next, %step_2d ]
  %a2_128 = zext i64 %a2 to i128
  %p2_128 = mul nuw i128 %a2_128, %m2_128
  %t2_128 = lshr i128 %p2_128, 64
  %t2 = trunc i128 %t2_128 to i64
  %df2 = sub i64 %a2, %t2
  %hf2 = lshr i64 %df2, 1
  %sm2 = add i64 %t2, %hf2
  %next2 = lshr i64 %sm2, %sh2_64
  %mn2 = mul i64 %next2, %base2
  %dig2 = sub i64 %a2, %mn2
  %pp2 = getelementptr i16, ptr %row2_p, i64 %dig2
  %pd2_16 = load i16, ptr %pp2, align 2
  %pd2 = zext i16 %pd2_16 to i64
  %rev2_0 = mul i64 %rev2, %base2
  %rev2_1 = add i64 %rev2_0, %pd2
  %row2_next = getelementptr i16, ptr %row2_p, i64 %base2
  %k2_1 = add nuw nsw i32 %k2, 1
  %nz2 = icmp ne i64 %next2, 0
  %km2 = icmp slt i32 %k2_1, %npairs
  %more2 = and i1 %nz2, %km2
  br i1 %more2, label %step_2d, label %after_2d

after_2d:
  %d_2d = shl i32 %k2_1, 1
  %has_odd0 = icmp ne i64 %next2, 0
  %has_odd1 = icmp slt i32 %d_2d, %nd
  %do_odd = and i1 %has_odd0, %has_odd1
  br i1 %do_odd, label %odd_dig, label %finish

odd_dig:
  %m1o_128 = zext i64 %magic_m to i128
  %sh1o_64 = zext i32 %magic_sh32 to i64
  %ao_128 = zext i64 %next2 to i128
  %po_128 = mul nuw i128 %ao_128, %m1o_128
  %to_128 = lshr i128 %po_128, 64
  %to = trunc i128 %to_128 to i64
  %dfo = sub i64 %next2, %to
  %hfo = lshr i64 %dfo, 1
  %smo = add i64 %to, %hfo
  %nxto = lshr i64 %smo, %sh1o_64
  %mno = mul i64 %nxto, %base
  %digo = sub i64 %next2, %mno
  %poff_o = zext i32 %poff32 to i64
  %d2d_64 = zext nneg i32 %d_2d to i64
  %rowo = mul i64 %d2d_64, %base
  %idxo0 = add i64 %poff_o, %rowo
  %idxo = add i64 %idxo0, %digo
  %ppo = getelementptr [177523 x i16], ptr @g_halton_perms, i64 0, i64 %idxo
  %pdo16 = load i16, ptr %ppo, align 2
  %pdo = zext i16 %pdo16 to i64
  %revo0 = mul i64 %rev2_1, %base
  %revo1 = add i64 %revo0, %pdo
  %d_odd = add nuw nsw i32 %d_2d, 1
  br label %finish

prep_1d:
  %poff1 = zext i32 %poff32 to i64
  %row1_init = getelementptr [177523 x i16], ptr @g_halton_perms, i64 0, i64 %poff1
  %m1_128 = zext i64 %magic_m to i128
  %sh1_64 = zext i32 %magic_sh32 to i64
  br label %step_1d

step_1d:
  %a1 = phi i64 [ %a_in, %prep_1d ], [ %next1, %step_1d ]
  %rev1 = phi i64 [ 0, %prep_1d ], [ %rev1_1, %step_1d ]
  %d1 = phi i32 [ 0, %prep_1d ], [ %d1_1, %step_1d ]
  %row1_p = phi ptr [ %row1_init, %prep_1d ], [ %row1_next, %step_1d ]
  %a1_128 = zext i64 %a1 to i128
  %p1_128 = mul nuw i128 %a1_128, %m1_128
  %t1_128 = lshr i128 %p1_128, 64
  %t1 = trunc i128 %t1_128 to i64
  %df1 = sub i64 %a1, %t1
  %hf1 = lshr i64 %df1, 1
  %sm1 = add i64 %t1, %hf1
  %next1 = lshr i64 %sm1, %sh1_64
  %mn1 = mul i64 %next1, %base
  %dig1 = sub i64 %a1, %mn1
  %pp1 = getelementptr i16, ptr %row1_p, i64 %dig1
  %pd1_16 = load i16, ptr %pp1, align 2
  %pd1 = zext i16 %pd1_16 to i64
  %rev1_0 = mul i64 %rev1, %base
  %rev1_1 = add i64 %rev1_0, %pd1
  %row1_next = getelementptr i16, ptr %row1_p, i64 %base
  %d1_1 = add nuw nsw i32 %d1, 1
  %nz1 = icmp ne i64 %next1, 0
  %dm1 = icmp slt i32 %d1_1, %nd
  %more1 = and i1 %nz1, %dm1
  br i1 %more1, label %step_1d, label %finish

finish:
  %rev_cur = phi i64 [ 0, %load_info ], [ %rev2_1, %after_2d ], [ %revo1, %odd_dig ], [ %rev1_1, %step_1d ]
  %d_cur = phi i32 [ 0, %load_info ], [ %d_2d, %after_2d ], [ %d_odd, %odd_dig ], [ %d1_1, %step_1d ]
  %toff64 = zext i32 %toff32 to i64
  %d_cur64 = zext nneg i32 %d_cur to i64
  %tidx = add i64 %toff64, %d_cur64
  %tp = getelementptr [778 x %struct.HaltonTailEntry], ptr @g_halton_tails, i64 0, i64 %tidx
  %tp0 = getelementptr %struct.HaltonTailEntry, ptr %tp, i64 0, i32 0
  %tp1 = getelementptr %struct.HaltonTailEntry, ptr %tp, i64 0, i32 1
  %pow_rem = load i64, ptr %tp0, align 8
  %tail_int = load i64, ptr %tp1, align 8
  %rev_sc = mul i64 %rev_cur, %pow_rem
  %rev_f = add i64 %rev_sc, %tail_int
  ; rev_f <= 3.2e12 << INT64_MAX -> single vcvtsi2ss!
  %rf = sitofp i64 %rev_f to float
  %v = fmul float %inv_bm, %rf
  %over = fcmp ogt float %v, f0x3F7FFFFF
  %res = select i1 %over, float f0x3F7FFFFF, float %v
  ret float %res
}

; Fast Halton PermuteDigits ScrambledRadicalInverse (caller guarantees lml_halton_lut_init() already ran)
; API: Call halton_lut_init first. This variant takes a prime index and skips the per-call initialization check.
define dso_local float @lml_halton_scrambled_radical_inverse_preinitialized(i32 %base_idx, i64 %a_in, i32 %seed) nounwind {
entry:
  %bi = urem i32 %base_idx, 1000
  %z_seed = icmp eq i32 %seed, 0
  br i1 %z_seed, label %use_lut, label %fallback
use_lut:
  %r = call float @halton_sri_lut_core(i32 %bi, i64 %a_in)
  ret float %r
fallback:
  %fb = tail call float @halton_sri_onthefly(i32 %bi, i64 %a_in, i32 %seed)
  ret float %fb
}

; Standalone-safe Halton PermuteDigits ScrambledRadicalInverse (keeps lazy init guard for direct unit test calls)
; API: Use a prime index and a seed. This variant retains the lazy table initialization guard.
define dso_local float @lml_halton_scrambled_radical_inverse(i32 %base_idx, i64 %a_in, i32 %seed) nounwind {
entry:
  %bi = urem i32 %base_idx, 1000
  %z_seed = icmp eq i32 %seed, 0
  br i1 %z_seed, label %lut_chk, label %fallback
lut_chk:
  %ready = load atomic i32, ptr @g_halton_lut_ready acquire, align 4
  %is_ready = icmp eq i32 %ready, 2
  br i1 %is_ready, label %lut_go, label %lut_init
lut_init:
  call void @halton_lut_ensure_init()
  br label %lut_go
lut_go:
  %r = call float @halton_sri_lut_core(i32 %bi, i64 %a_in)
  ret float %r
fallback:
  %fb = tail call float @halton_sri_onthefly(i32 %bi, i64 %a_in, i32 %seed)
  ret float %fb
}

; API: FP64: Compute Halton digit-permuted scrambled radical inverse in full double precision.
define dso_local double @lml_halton_scrambled_radical_inverse_f64(i32 %base_idx, i64 %a_in, i32 %seed) nounwind memory(read) {
entry:
  %bi = urem i32 %base_idx, 1000
  %bi64 = zext i32 %bi to i64
  %pp = getelementptr [1000 x i32], ptr @lml_sequence_primes, i64 0, i64 %bi64
  %base32 = load i32, ptr %pp, align 4
  %base = zext i32 %base32 to i64
  %bm1 = sub i32 %base32, 1
  %bd = uitofp i32 %base32 to double
  %bm1d = uitofp i32 %bm1 to double
  %inv_b = fdiv double 1.0, %bd
  %lim_div = udiv i64 -1, %base
  %limit = sub i64 %lim_div, %base
  br label %loop
loop:
  %a = phi i64 [ %a_in, %entry ], [ %next, %step ]
  %rev = phi i64 [ 0, %entry ], [ %rev1, %step ]
  %inv_bm = phi double [ 1.0, %entry ], [ %inv_bm1, %step ]
  %di = phi i32 [ 0, %entry ], [ %di1, %step ]
  %bm1_p = fmul double %bm1d, %inv_bm
  %om_p = fsub double 1.0, %bm1_p
  %cont0 = fcmp olt double %om_p, 1.0
  %cont1 = icmp ult i64 %rev, %limit
  %cont = and i1 %cont0, %cont1
  br i1 %cont, label %step, label %done
step:
  %next = udiv i64 %a, %base
  %mul_n = mul i64 %next, %base
  %dig64 = sub i64 %a, %mul_n
  %dig32 = trunc i64 %dig64 to i32
  %dseed = call i32 @halton_murmur64a_3x32(i32 %base32, i32 %di, i32 %seed)
  %pdig32 = call i32 @lml_permutation_element(i32 %dig32, i32 %base32, i32 %dseed)
  %pdig = zext i32 %pdig32 to i64
  %rev0 = mul i64 %rev, %base
  %rev1 = add i64 %rev0, %pdig
  %inv_bm1 = fmul double %inv_bm, %inv_b
  %di1 = add nuw nsw i32 %di, 1
  br label %loop
done:
  %rd = uitofp i64 %rev to double
  %v = fmul double %inv_bm, %rd
  %over = fcmp ogt double %v, f0x3FEFFFFFFFFFFFFF
  %res = select i1 %over, double f0x3FEFFFFFFFFFFFFF, double %v
  ret double %res
}

; API: FP64: Halton scrambled radical inverse entry point matching the preinitialized signature in double precision.
define dso_local double @lml_halton_scrambled_radical_inverse_preinitialized_f64(i32 %base_idx, i64 %a_in, i32 %seed) nounwind memory(read) {
entry:
  %r = call double @lml_halton_scrambled_radical_inverse_f64(i32 %base_idx, i64 %a_in, i32 %seed)
  ret double %r
}

; Apply FastOwen Laine-Karras mixing to already bit-reversed input (cancels double bitreverse!)
define internal i32 @fast_owen_reversed(i32 %r0, i32 %seed) nounwind memory(none) alwaysinline {
entry:
  %t1 = mul i32 %r0, 1025551850 ; 0x3d20adea
  %v1 = xor i32 %r0, %t1
  %v2 = add i32 %v1, %seed
  %sh = lshr i32 %seed, 16
  %m = or i32 %sh, 1
  %v3 = mul i32 %v2, %m
  %t2 = mul i32 %v3, 89287766 ; 0x05526c56
  %v4 = xor i32 %v3, %t2
  %t3 = mul i32 %v4, 1403136100 ; 0x53a22864
  %v5 = xor i32 %v4, %t3
  %res = call i32 @llvm.bitreverse.i32(i32 %v5)
  ret i32 %res
}

; FastOwenScrambler matching pbrt-v4 (Laine & Karras 2011)
; API: Apply the FastOwen integer permutation with the supplied seed. Not bit-equivalent to the full Owen algorithm.
define dso_local i32 @lml_fast_owen_scramble(i32 %v_in, i32 %seed) nounwind memory(none) {
entry:
  %r0 = call i32 @llvm.bitreverse.i32(i32 %v_in)
  %res = call i32 @fast_owen_reversed(i32 %r0, i32 %seed)
  ret i32 %res
}

; API: Scramble a 32-bit pattern recursively using its prefix and seed. Returns bits, not a normalized float.
define dso_local i32 @lml_owen_scramble(i32 %v_in, i32 %seed) nounwind memory(none) {
entry:
  %s0 = and i32 %seed, 1
  %flip0 = icmp ne i32 %s0, 0
  %vx0 = xor i32 %v_in, -2147483648 ; 1u << 31
  %v0 = select i1 %flip0, i32 %vx0, i32 %v_in
  br label %loop
loop:
  %b = phi i32 [ 1, %entry ], [ %b1, %loop ]
  %v = phi i32 [ %v0, %entry ], [ %vn, %loop ]
  %sh = sub i32 32, %b
  %mask = shl i32 -1, %sh
  %vm = and i32 %v, %mask
  %x = xor i32 %vm, %seed
  %x64 = zext i32 %x to i64
  %mb = call i64 @lml_mix_bits(i64 %x64)
  %mb32 = trunc i64 %mb to i32
  %bitb = shl i32 1, %b
  %tst = and i32 %mb32, %bitb
  %do_f = icmp ne i32 %tst, 0
  %fsh = sub i32 31, %b
  %fbit = shl i32 1, %fsh
  %vf = xor i32 %v, %fbit
  %vn = select i1 %do_f, i32 %vf, i32 %v
  %b1 = add i32 %b, 1
  %more = icmp slt i32 %b1, 32
  br i1 %more, label %loop, label %done
done:
  ret i32 %vn
}

; mode: 0 raw, 1 XOR, 2 FastOwen, 3 Owen.
; O(1) fast paths for dim == 0 and dim == 1 (cancelling double bitreverse with FastOwen!)
; + hardware cttz sparse loop for dim >= 2.
; The floating-point wrappers share every bit of direction lookup and scrambling.
define internal i32 @sobol_word(ptr captures(none) %directions, i64 %a_in, i32 %dim, i32 %seed, i32 %mode) nounwind memory(read) alwaysinline {
entry:
  %a0 = and i64 %a_in, 4503599627370495 ; mask to 52 bits
  %dm = and i32 %dim, 1023 ; wrap dim into [0, 1024)
  %scr = icmp eq i32 %mode, 2
  %is_d0 = icmp eq i32 %dm, 0
  br i1 %is_d0, label %dim0, label %chk_d1

dim0:
  %u0 = trunc i64 %a0 to i32
  br i1 %scr, label %d0_scr, label %d0_raw
d0_scr:
  %v0_s = call i32 @fast_owen_reversed(i32 %u0, i32 %seed)
  br label %scrambled
d0_raw:
  %v0_r = call i32 @llvm.bitreverse.i32(i32 %u0)
  br label %scrambled

chk_d1:
  %is_d1 = icmp eq i32 %dm, 1
  br i1 %is_d1, label %dim1, label %dim_gen

dim1:
  ; Bit-exact O(1) reversed-bit Sobol dim 1 (period-32 Sierpinski/SOS mod 2)
  %lo1 = trunc i64 %a0 to i32
  %hi1_64 = lshr i64 %a0, 32
  %hi1 = trunc i64 %hi1_64 to i32
  %s0 = xor i32 %lo1, %hi1
  %t1a = lshr i32 %s0, 1
  %t1b = and i32 %t1a, 1431655765 ; 0x55555555
  %s1 = xor i32 %s0, %t1b
  %t2a = lshr i32 %s1, 2
  %t2b = and i32 %t2a, 858993459  ; 0x33333333
  %s2 = xor i32 %s1, %t2b
  %t3a = lshr i32 %s2, 4
  %t3b = and i32 %t3a, 252645135  ; 0x0f0f0f0f
  %s3 = xor i32 %s2, %t3b
  %t4a = lshr i32 %s3, 8
  %t4b = and i32 %t4a, 16711935   ; 0x00ff00ff
  %s4 = xor i32 %s3, %t4b
  %t5a = lshr i32 %s4, 16
  %u1 = xor i32 %s4, %t5a
  br i1 %scr, label %d1_scr, label %d1_raw
d1_scr:
  %v1_s = call i32 @fast_owen_reversed(i32 %u1, i32 %seed)
  br label %scrambled
d1_raw:
  %v1_r = call i32 @llvm.bitreverse.i32(i32 %u1)
  br label %scrambled

dim_gen:
  %d64 = zext i32 %dm to i64
  %row_off = mul i64 %d64, 52
  %az = icmp eq i64 %a0, 0
  br i1 %az, label %gen_done, label %loop

loop:
  %a = phi i64 [ %a0, %dim_gen ], [ %a1, %loop ]
  %v = phi i32 [ 0, %dim_gen ], [ %v_n, %loop ]
  %tz = call i64 @llvm.cttz.i64(i64 %a, i1 true)
  %mi = add i64 %row_off, %tz
  %mp = getelementptr i32, ptr %directions, i64 %mi
  %mv = load i32, ptr %mp, align 4
  %v_n = xor i32 %v, %mv
  %am1 = sub i64 %a, 1
  %a1 = and i64 %a, %am1
  %more = icmp ne i64 %a1, 0
  br i1 %more, label %loop, label %gen_done

gen_done:
  %vg = phi i32 [ 0, %dim_gen ], [ %v_n, %loop ]
  br i1 %scr, label %do_scr, label %scrambled
do_scr:
  %vs = call i32 @lml_fast_owen_scramble(i32 %vg, i32 %seed)
  br label %scrambled

scrambled:
  %word = phi i32 [ %v0_s, %d0_scr ], [ %v0_r, %d0_raw ], [ %v1_s, %d1_scr ], [ %v1_r, %d1_raw ], [ %vg, %gen_done ], [ %vs, %do_scr ]
  switch i32 %mode, label %finish [ i32 1, label %permute  i32 3, label %owen ]
permute:
  %vp = xor i32 %word, %seed
  br label %finish
owen:
  %vo = call i32 @lml_owen_scramble(i32 %word, i32 %seed)
  br label %finish
finish:
  %vf = phi i32 [ %word, %scrambled ], [ %vp, %permute ], [ %vo, %owen ]
  ret i32 %vf
}

; API: Supply a direction table, 52-bit index, dimension modulo 1024 and seed. Mode: 0 raw, 1 XOR, 2 FastOwen, 3 Owen.
define dso_local float @lml_sobol_sample(ptr captures(none) %directions, i64 %a_in, i32 %dim, i32 %seed, i32 %mode) nounwind memory(read) {
entry:
  %vf = call i32 @sobol_word(ptr %directions, i64 %a_in, i32 %dim, i32 %seed, i32 %mode)
  %f0 = uitofp i32 %vf to float
  %f = fmul float %f0, f0x2F800000 ; 2^-32
  %over = fcmp ogt float %f, f0x3F7FFFFF
  %res = select i1 %over, float f0x3F7FFFFF, float %f
  ret float %res
}

; API: FP64: Evaluate Sobol sample returning double with exact 32-bit resolution.
define dso_local double @lml_sobol_sample_f64(ptr captures(none) %directions, i64 %a_in, i32 %dim, i32 %seed, i32 %mode) nounwind memory(read) {
entry:
  %vf = call i32 @sobol_word(ptr %directions, i64 %a_in, i32 %dim, i32 %seed, i32 %mode)
  %d0 = uitofp i32 %vf to double
  %d = fmul double %d0, f0x3DF0000000000000
  ret double %d
}

; ============================================================================
; 8-Wide Transposed SIMD Sobol (Section 3.1: bit-exact <8 x i32> XOR + FastOwen8)
; ============================================================================

; API: Transpose and reverse direction data for eight-wide evaluation. Supply distinct table buffers; do not pass raw tables to the prepared lookup.
define dso_local void @lml_sobol_prepare8(ptr noalias captures(none) %directions, ptr noalias captures(none) %reversed, ptr noalias captures(none) %seed0) nounwind noinline cold {
entry:
  br label %blk_loop
blk_loop:
  %blk = phi i64 [ 0, %entry ], [ %blk_next, %blk_done ]
  %blk_end = icmp uge i64 %blk, 128
  br i1 %blk_end, label %ret_ok, label %seed_loop
seed_loop:
  %sl = phi i64 [ 0, %blk_loop ], [ %sl_next, %seed_loop ]
  %svec = phi <8 x i32> [ zeroinitializer, %blk_loop ], [ %svec_n, %seed_loop ]
  %base_d = shl nuw nsw i64 %blk, 3
  %dim_s = add nuw nsw i64 %base_d, %sl
  %hs = call i64 @lml_hash_u64(i64 %dim_s, i64 0)
  %hs32 = trunc i64 %hs to i32
  %sl32 = trunc i64 %sl to i32
  %svec_n = insertelement <8 x i32> %svec, i32 %hs32, i32 %sl32
  %sl_next = add nuw nsw i64 %sl, 1
  %sl_more = icmp ult i64 %sl_next, 8
  br i1 %sl_more, label %seed_loop, label %store_seed
store_seed:
  %sp = getelementptr inbounds [128 x <8 x i32>], ptr %seed0, i64 0, i64 %blk
  store <8 x i32> %svec_n, ptr %sp, align 32
  br label %bit_loop
bit_loop:
  %b = phi i64 [ 0, %store_seed ], [ %b_next, %bit_store ]
  %b_end = icmp uge i64 %b, 52
  br i1 %b_end, label %blk_done, label %lane_loop
lane_loop:
  %ln = phi i64 [ 0, %bit_loop ], [ %ln_next, %lane_loop ]
  %vec = phi <8 x i32> [ zeroinitializer, %bit_loop ], [ %vec_n, %lane_loop ]
  %d = add nuw nsw i64 %base_d, %ln
  %row = mul nuw nsw i64 %d, 52
  %mi = add nuw nsw i64 %row, %b
  %mp = getelementptr inbounds i32, ptr %directions, i64 %mi
  %mv = load i32, ptr %mp, align 4
  %mr = call i32 @llvm.bitreverse.i32(i32 %mv)
  %ln32 = trunc i64 %ln to i32
  %vec_n = insertelement <8 x i32> %vec, i32 %mr, i32 %ln32
  %ln_next = add nuw nsw i64 %ln, 1
  %ln_more = icmp ult i64 %ln_next, 8
  br i1 %ln_more, label %lane_loop, label %bit_store
bit_store:
  %dp = getelementptr inbounds [128 x [52 x <8 x i32>]], ptr %reversed, i64 0, i64 %blk, i64 %b
  store <8 x i32> %vec_n, ptr %dp, align 32
  %b_next = add nuw nsw i64 %b, 1
  br label %bit_loop
blk_done:
  %blk_next = add nuw nsw i64 %blk, 1
  br label %blk_loop
ret_ok:
  ret void
}

; Vectorized 8-wide FastOwen Laine-Karras mixing on already bit-reversed inputs
define internal <8 x i32> @fast_owen_reversed8(<8 x i32> %r0, <8 x i32> %seeds) nounwind memory(none) alwaysinline {
entry:
  %t1 = mul <8 x i32> %r0, <i32 1025551850, i32 1025551850, i32 1025551850, i32 1025551850, i32 1025551850, i32 1025551850, i32 1025551850, i32 1025551850> ; 0x3d20adea
  %v1 = xor <8 x i32> %r0, %t1
  %v2 = add <8 x i32> %v1, %seeds
  %sh = lshr <8 x i32> %seeds, <i32 16, i32 16, i32 16, i32 16, i32 16, i32 16, i32 16, i32 16>
  %m = or <8 x i32> %sh, <i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1, i32 1>
  %v3 = mul <8 x i32> %v2, %m
  %t2 = mul <8 x i32> %v3, <i32 89287766, i32 89287766, i32 89287766, i32 89287766, i32 89287766, i32 89287766, i32 89287766, i32 89287766> ; 0x05526c56
  %v4 = xor <8 x i32> %v3, %t2
  %t3 = mul <8 x i32> %v4, <i32 1403136100, i32 1403136100, i32 1403136100, i32 1403136100, i32 1403136100, i32 1403136100, i32 1403136100, i32 1403136100> ; 0x53a22864
  %v5 = xor <8 x i32> %v4, %t3
  %res = call <8 x i32> @llvm.bitreverse.v8i32(<8 x i32> %v5)
  ret <8 x i32> %res
}

; Use the transposed, bit-reversed output of lml_sobol_prepare8, not raw directions.
; Evaluates 8 consecutive dimensions [((dim_block & 127) * 8) .. +7] in parallel.
; The floating-point wrappers share every bit of direction lookup and scrambling.
define internal <8 x i32> @sobol_words8(ptr captures(none) %reversed, i64 %a_in, i32 %dim_block, <8 x i32> %seeds, i32 %do_scramble) nounwind memory(read) alwaysinline {
entry:
  %a0 = and i64 %a_in, 4503599627370495 ; mask to 52 bits
  %blk = and i32 %dim_block, 127        ; wrap into [0, 128) = dims [0, 1024)
  %blk64 = zext nneg i32 %blk to i64
  %mat_base = getelementptr inbounds [128 x [52 x <8 x i32>]], ptr %reversed, i64 0, i64 %blk64, i64 0
  %az = icmp eq i64 %a0, 0
  br i1 %az, label %gen_done, label %loop

loop:
  %a = phi i64 [ %a0, %entry ], [ %a1, %loop ]
  %v = phi <8 x i32> [ zeroinitializer, %entry ], [ %v_n, %loop ]
  %tz = call i64 @llvm.cttz.i64(i64 %a, i1 true)
  %mp = getelementptr inbounds <8 x i32>, ptr %mat_base, i64 %tz
  %mv = load <8 x i32>, ptr %mp, align 32
  %v_n = xor <8 x i32> %v, %mv
  %am1 = sub i64 %a, 1
  %a1 = and i64 %a, %am1
  %more = icmp ne i64 %a1, 0
  br i1 %more, label %loop, label %gen_done

gen_done:
  %vg = phi <8 x i32> [ zeroinitializer, %entry ], [ %v_n, %loop ]
  %scr = icmp ne i32 %do_scramble, 0
  br i1 %scr, label %do_scr, label %do_raw

do_scr:
  %vs = call <8 x i32> @fast_owen_reversed8(<8 x i32> %vg, <8 x i32> %seeds)
  br label %scrambled

do_raw:
  %vr = call <8 x i32> @llvm.bitreverse.v8i32(<8 x i32> %vg)
  br label %scrambled

scrambled:
  %vf = phi <8 x i32> [ %vs, %do_scr ], [ %vr, %do_raw ]
  ret <8 x i32> %vf
}

; API: Use reversed data from sobol_prepare8. The block index selects eight consecutive dimensions, with one seed per lane.
define dso_local <8 x float> @lml_sobol_sample_prepared_block8(ptr captures(none) %reversed, i64 %a_in, i32 %dim_block, <8 x i32> %seeds, i32 %do_scramble) nounwind memory(read) {
entry:
  %vf = call <8 x i32> @sobol_words8(ptr %reversed, i64 %a_in, i32 %dim_block, <8 x i32> %seeds, i32 %do_scramble)
  %f0 = uitofp <8 x i32> %vf to <8 x float>
  %f = fmul <8 x float> %f0, <float f0x2F800000, float f0x2F800000, float f0x2F800000, float f0x2F800000, float f0x2F800000, float f0x2F800000, float f0x2F800000, float f0x2F800000>
  %over = fcmp ogt <8 x float> %f, <float f0x3F7FFFFF, float f0x3F7FFFFF, float f0x3F7FFFFF, float f0x3F7FFFFF, float f0x3F7FFFFF, float f0x3F7FFFFF, float f0x3F7FFFFF, float f0x3F7FFFFF>
  %res = select <8 x i1> %over, <8 x float> <float f0x3F7FFFFF, float f0x3F7FFFFF, float f0x3F7FFFFF, float f0x3F7FFFFF, float f0x3F7FFFFF, float f0x3F7FFFFF, float f0x3F7FFFFF, float f0x3F7FFFFF>, <8 x float> %f
  ret <8 x float> %res
}

; API: FP64: Evaluate an eight-wide prepared Sobol block returning eight doubles.
define dso_local <8 x double> @lml_sobol_sample_prepared_block8_f64(ptr captures(none) %reversed, i64 %a_in, i32 %dim_block, <8 x i32> %seeds, i32 %do_scramble) nounwind memory(read) {
entry:
  %vf = call <8 x i32> @sobol_words8(ptr %reversed, i64 %a_in, i32 %dim_block, <8 x i32> %seeds, i32 %do_scramble)
  %d0 = uitofp <8 x i32> %vf to <8 x double>
  %d = fmul <8 x double> %d0, splat (double f0x3DF0000000000000)
  ret <8 x double> %d
}

; PMJ02BN lookup: returns (x, y) in [0, 1)^2
; API: Read a normalized pair from the borrowed PMJ02BN table. Set and sample indices wrap at 5 and 65536.
define dso_local %struct.LmlVec2f @lml_get_pmj02bn_sample(ptr captures(none) %points, i32 %set_idx, i32 %sample_idx) nounwind memory(read) {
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
  %f0 = uitofp i32 %u0 to float
  %f1 = uitofp i32 %u1 to float
  %x = fmul float %f0, f0x2F800000
  %y = fmul float %f1, f0x2F800000
  %ox = fcmp ogt float %x, f0x3F7FFFFF
  %oy = fcmp ogt float %y, f0x3F7FFFFF
  %cx = select i1 %ox, float f0x3F7FFFFF, float %x
  %cy = select i1 %oy, float f0x3F7FFFFF, float %y
  %r0 = insertvalue %struct.LmlVec2f poison, float %cx, 0
  %r1 = insertvalue %struct.LmlVec2f %r0, float %cy, 1
  ret %struct.LmlVec2f %r1
}

; BlueNoise lookup: raw unsigned 16-bit texel.
; API: Fetch a raw blue-noise texel. Interpret the i16 as unsigned and keep the table alive.
define dso_local i16 @lml_bluenoise_texel_u16(ptr captures(none) %tex, i32 %tex_idx, i32 %px, i32 %py) nounwind memory(read) {
entry:
  %t = urem i32 %tex_idx, 48
  %x = and i32 %px, 127
  %y = and i32 %py, 127
  %t64 = zext i32 %t to i64
  %x64 = zext i32 %x to i64
  %y64 = zext i32 %y to i64
  %tb = shl i64 %t64, 14 ; * 128*128
  %yb = shl i64 %y64, 7  ; * 128
  %i0 = add i64 %tb, %yb
  %idx = add i64 %i0, %x64
  %p = getelementptr i16, ptr %tex, i64 %idx
  %v16 = load i16, ptr %p, align 2
  ret i16 %v16
}

; API: Return a normalized FP32 blue-noise texel rather than the raw 16-bit pattern.
define dso_local float @lml_bluenoise_unorm_f32(ptr captures(none) %tex, i32 %t, i32 %x, i32 %y) nounwind memory(argmem: read) {
entry:
  %v16 = call i16 @lml_bluenoise_texel_u16(ptr %tex, i32 %t, i32 %x, i32 %y)
  %v32 = zext i16 %v16 to i32
  %vf = uitofp i32 %v32 to float
  %res = fmul float %vf, f0x37800080 ; 1/65535
  ret float %res
}

; 2D Morton encoding (for ZSobolSampler)
define internal i64 @left_shift2(i64 %x0) nounwind memory(none) {
entry:
  %s1 = shl i64 %x0, 16
  %x1 = or i64 %x0, %s1
  %m1 = and i64 %x1, 281470681808895 ; 0x0000FFFF0000FFFF
  %s2 = shl i64 %m1, 8
  %x2 = or i64 %m1, %s2
  %m2 = and i64 %x2, 71777214294589695 ; 0x00FF00FF00FF00FF
  %s3 = shl i64 %m2, 4
  %x3 = or i64 %m2, %s3
  %m3 = and i64 %x3, 1085102592571150095 ; 0x0F0F0F0F0F0F0F0F
  %s4 = shl i64 %m3, 2
  %x4 = or i64 %m3, %s4
  %m4 = and i64 %x4, 3689348814741910323 ; 0x3333333333333333
  %s5 = shl i64 %m4, 1
  %x5 = or i64 %m4, %s5
  %res = and i64 %x5, 6148914691236517205 ; 0x5555555555555555
  ret i64 %res
}

; API: Interleave two unsigned 32-bit coordinates into a 64-bit Morton code; not a row-major offset.
define dso_local i64 @lml_encode_morton2(i32 %x, i32 %y) nounwind memory(none) {
entry:
  %x64 = zext i32 %x to i64
  %y64 = zext i32 %y to i64
  %lx = call i64 @left_shift2(i64 %x64)
  %ly = call i64 @left_shift2(i64 %y64)
  %ly1 = shl i64 %ly, 1
  %res = or i64 %ly1, %lx
  ret i64 %res
}

; Single-precision digit weights: rounding differs from the double accumulator.
; API: Supply the actual integer base, matching overflow limit and FP32 reciprocal. Do not substitute a prime-table index.
define dso_local float @lml_radical_inverse_with_base_f32(i64 %base, i64 %limit, float %inv_base, i64 %a_in) nounwind memory(none) {
entry:
  br label %loop
loop:
  %a = phi i64 [ %a_in, %entry ], [ %next, %step ]
  %rev = phi i64 [ 0, %entry ], [ %rev1, %step ]
  %inv_m = phi float [ 1.0, %entry ], [ %inv_m1, %step ]
  %nz = icmp ne i64 %a, 0
  %under = icmp ult i64 %rev, %limit
  %more = and i1 %nz, %under
  br i1 %more, label %step, label %done
step:
  %next = udiv i64 %a, %base
  %mul_n = mul i64 %next, %base
  %dig = sub i64 %a, %mul_n
  %rev0 = mul i64 %rev, %base
  %rev1 = add i64 %rev0, %dig
  %inv_m1 = fmul float %inv_m, %inv_base
  br label %loop
done:
  %rf = uitofp i64 %rev to float
  %v = fmul float %rf, %inv_m
  %over = fcmp ogt float %v, f0x3F7FFFFF
  %res = select i1 %over, float f0x3F7FFFFF, float %v
  ret float %res
}

; API: Reverse and scramble base-three digits with the supplied hash and FP32 scaling.
define dso_local float @lml_owen_scrambled_radical_inverse_base3_f32(i64 %a_in, i32 %hash) nounwind memory(none) {
entry:
  %h64 = zext i32 %hash to i64
  br label %loop
loop:
  %a = phi i64 [ %a_in, %entry ], [ %next, %step ]
  %rev = phi i64 [ 0, %entry ], [ %rev1, %step ]
  %inv_m = phi float [ 1.0, %entry ], [ %inv_m1, %step ]
  %om = fsub float 1.0, %inv_m
  %c1 = fcmp olt float %om, 1.0
  %c2 = icmp ult i64 %rev, 6148914691236517202 ; lim3
  %more = and i1 %c1, %c2
  br i1 %more, label %step, label %done
step:
  %next = udiv i64 %a, 3
  %mul_n = mul i64 %next, 3
  %dig64 = sub i64 %a, %mul_n
  %dig32 = trunc i64 %dig64 to i32
  %xr = xor i64 %h64, %rev
  %dh64 = call i64 @lml_mix_bits(i64 %xr)
  %dh32 = trunc i64 %dh64 to i32
  %pdig = call i32 @lml_permutation_element(i32 %dig32, i32 3, i32 %dh32)
  %pdig64 = zext i32 %pdig to i64
  %rev0 = mul i64 %rev, 3
  %rev1 = add i64 %rev0, %pdig64
  %inv_m1 = fmul float %inv_m, f0x3EAAAAAB ; 1/3
  br label %loop
done:
  %rf = uitofp i64 %rev to float
  %v = fmul float %inv_m, %rf
  %over = fcmp ogt float %v, f0x3F7FFFFF
  %res = select i1 %over, float f0x3F7FFFFF, float %v
  ret float %res
}

; Opt-in binary32 scales and the full unsigned reversal limit used by
; pbrt-v4 (util/lowdiscrepancy.h). Keep legacy double-scale entry points.
; API: Reverse digits using a prime index with FP32 scaling. The index is not the base itself.
define dso_local float @lml_radical_inverse_indexed_f32(i32 %base_idx, i64 %a_in) nounwind memory(read) {
entry:
  %bi = urem i32 %base_idx, 1000
  %bi64 = zext i32 %bi to i64
  %pp = getelementptr [1000 x i32], ptr @lml_sequence_primes, i64 0, i64 %bi64
  %base32 = load i32, ptr %pp, align 4
  %base = zext i32 %base32 to i64
  %lim_div = udiv i64 -1, %base
  %limit = sub i64 %lim_div, %base
  %bd = sitofp i64 %base to float
  %inv_base = fdiv float 1.0, %bd
  %v = call float @lml_radical_inverse_with_base_f32(i64 %base, i64 %limit, float %inv_base, i64 %a_in)
  ret float %v
}

; API: Scramble reversed digits with a hash and FP32 scaling. Pass the prime-table index, not the numeric base.
define dso_local float @lml_owen_scrambled_radical_inverse_indexed_f32(i32 %base_idx, i64 %a_in, i32 %hash) nounwind memory(read) {
entry:
  %bi = urem i32 %base_idx, 1000
  %bi64 = zext i32 %bi to i64
  %pp = getelementptr [1000 x i32], ptr @lml_sequence_primes, i64 0, i64 %bi64
  %base32 = load i32, ptr %pp, align 4
  %base = zext i32 %base32 to i64
  %lim_div = udiv i64 -1, %base
  %limit = sub i64 %lim_div, %base
  %bd = sitofp i64 %base to float
  %inv_base = fdiv float 1.0, %bd
  %hash64 = zext i32 %hash to i64
  br label %loop
loop:
  %a = phi i64 [ %a_in, %entry ], [ %next, %step ]
  %rev = phi i64 [ 0, %entry ], [ %rev1, %step ]
  %inv_n = phi float [ 1.0, %entry ], [ %inv_n1, %step ]
  %remaining = fsub float 1.0, %inv_n
  %prec_ok = fcmp olt float %remaining, 1.0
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
  %inv_n1 = fmul float %inv_n, %inv_base
  br label %loop
done:
  %rf = uitofp i64 %rev to float
  %v = fmul float %rf, %inv_n
  %over = fcmp ogt float %v, f0x3F7FFFFF
  %res = select i1 %over, float f0x3F7FFFFF, float %v
  ret float %res
}

; lml-ext/sampling (sequences_f64.ll) -- Portable Zero-CRT FP64 low-discrepancy sequences
; (Sobol, Sobol block8, RadicalInverse, OwenScrambledRadicalInverse, Halton, PMJ02BN, BlueNoise).

%struct.LmlVec2d = type { double, double }

declare i64 @llvm.bitreverse.i64(i64)
declare i32 @llvm.bitreverse.i32(i32)
declare <8 x i32> @llvm.bitreverse.v8i32(<8 x i32>)
declare i64 @llvm.cttz.i64(i64, i1)
declare i64 @lml_mix_bits(i64) memory(none)
declare i32 @lml_permutation_element(i32, i32, i32) memory(none)
declare i32 @lml_fast_owen_scramble(i32, i32) memory(none)
declare i32 @lml_owen_scramble(i32, i32) memory(none)
declare i16 @lml_bluenoise_texel_u16(ptr captures(none), i32, i32, i32) memory(read)

@g_primes = private constant [1000 x i32] [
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

define internal i32 @seq64_murmur_3x32(i32 %a, i32 %b, i32 %c) nounwind memory(none) alwaysinline {
entry:
  %a64 = zext i32 %a to i64
  %b64 = zext i32 %b to i64
  %b_sh = shl i64 %b64, 32
  %k0 = or i64 %a64, %b_sh
  %k1 = mul i64 %k0, -4132994306676758123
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

define internal i32 @seq64_fast_owen_rev(i32 %r0, i32 %seed) nounwind memory(none) alwaysinline {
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

define internal <8 x i32> @seq64_fast_owen_rev8(<8 x i32> %r0, <8 x i32> %seeds) nounwind memory(none) alwaysinline {
entry:
  %t1 = mul <8 x i32> %r0, splat (i32 1025551850) ; 0x3d20adea
  %v1 = xor <8 x i32> %r0, %t1
  %v2 = add <8 x i32> %v1, %seeds
  %sh = lshr <8 x i32> %seeds, splat (i32 16)
  %m = or <8 x i32> %sh, splat (i32 1)
  %v3 = mul <8 x i32> %v2, %m
  %t2 = mul <8 x i32> %v3, splat (i32 89287766) ; 0x05526c56
  %v4 = xor <8 x i32> %v3, %t2
  %t3 = mul <8 x i32> %v4, splat (i32 1403136100) ; 0x53a22864
  %v5 = xor <8 x i32> %v4, %t3
  %res = call <8 x i32> @llvm.bitreverse.v8i32(<8 x i32> %v5)
  ret <8 x i32> %res
}

; API: FP64: Evaluate Sobol sample returning double with exact 32-bit resolution.
define dso_local double @lml_sobol_sample_f64(ptr captures(none) %directions, i64 %a_in, i32 %dim, i32 %seed, i32 %mode) nounwind memory(read) {
entry:
  %a0 = and i64 %a_in, 4503599627370495
  %dm = and i32 %dim, 1023
  %scr = icmp eq i32 %mode, 2
  %is_d0 = icmp eq i32 %dm, 0
  br i1 %is_d0, label %dim0, label %chk_d1
dim0:
  %u0 = trunc i64 %a0 to i32
  br i1 %scr, label %d0_scr, label %d0_raw
d0_scr:
  %v0_s = call i32 @seq64_fast_owen_rev(i32 %u0, i32 %seed)
  br label %to_double
d0_raw:
  %v0_r = call i32 @llvm.bitreverse.i32(i32 %u0)
  br label %to_double
chk_d1:
  %is_d1 = icmp eq i32 %dm, 1
  br i1 %is_d1, label %dim1, label %dim_gen
dim1:
  %lo1 = trunc i64 %a0 to i32
  %hi1_64 = lshr i64 %a0, 32
  %hi1 = trunc i64 %hi1_64 to i32
  %s0 = xor i32 %lo1, %hi1
  %t1a = lshr i32 %s0, 1
  %t1b = and i32 %t1a, 1431655765
  %s1 = xor i32 %s0, %t1b
  %t2a = lshr i32 %s1, 2
  %t2b = and i32 %t2a, 858993459
  %s2 = xor i32 %s1, %t2b
  %t3a = lshr i32 %s2, 4
  %t3b = and i32 %t3a, 252645135
  %s3 = xor i32 %s2, %t3b
  %t4a = lshr i32 %s3, 8
  %t4b = and i32 %t4a, 16711935
  %s4 = xor i32 %s3, %t4b
  %t5a = lshr i32 %s4, 16
  %u1 = xor i32 %s4, %t5a
  br i1 %scr, label %d1_scr, label %d1_raw
d1_scr:
  %v1_s = call i32 @seq64_fast_owen_rev(i32 %u1, i32 %seed)
  br label %to_double
d1_raw:
  %v1_r = call i32 @llvm.bitreverse.i32(i32 %u1)
  br label %to_double
dim_gen:
  %d64 = zext i32 %dm to i64
  %row_off = mul i64 %d64, 52
  %row_p = getelementptr i32, ptr %directions, i64 %row_off
  %az = icmp eq i64 %a0, 0
  br i1 %az, label %gen_done, label %loop
loop:
  %a = phi i64 [ %a0, %dim_gen ], [ %a1, %loop ]
  %v = phi i32 [ 0, %dim_gen ], [ %v_n, %loop ]
  %tz = call i64 @llvm.cttz.i64(i64 %a, i1 true)
  %mp = getelementptr i32, ptr %row_p, i64 %tz
  %mv = load i32, ptr %mp, align 4
  %v_n = xor i32 %v, %mv
  %am1 = sub i64 %a, 1
  %a1 = and i64 %a, %am1
  %more = icmp ne i64 %a1, 0
  br i1 %more, label %loop, label %gen_done
gen_done:
  %vg = phi i32 [ 0, %dim_gen ], [ %v_n, %loop ]
  br i1 %scr, label %do_scr, label %to_double
do_scr:
  %vs = call i32 @lml_fast_owen_scramble(i32 %vg, i32 %seed)
  br label %to_double
to_double:
  %word = phi i32 [ %v0_s, %d0_scr ], [ %v0_r, %d0_raw ], [ %v1_s, %d1_scr ], [ %v1_r, %d1_raw ], [ %vg, %gen_done ], [ %vs, %do_scr ]
  switch i32 %mode, label %finish [ i32 1, label %permute  i32 3, label %owen ]
permute:
  %vp = xor i32 %word, %seed
  br label %finish
owen:
  %vo = call i32 @lml_owen_scramble(i32 %word, i32 %seed)
  br label %finish
finish:
  %vf = phi i32 [ %word, %to_double ], [ %vp, %permute ], [ %vo, %owen ]
  %d0 = uitofp i32 %vf to double
  %d = fmul double %d0, 0x3DF0000000000000
  %over = fcmp ogt double %d, 0x3fefffffffffffff
  %res = select i1 %over, double 0x3fefffffffffffff, double %d
  ret double %res
}

; API: FP64: Evaluate an eight-wide prepared Sobol block returning eight doubles.
define dso_local <8 x double> @lml_sobol_sample_prepared_block8_f64(ptr captures(none) %reversed, i64 %a_in, i32 %dim_block, <8 x i32> %seeds, i32 %do_scramble) nounwind memory(read) {
entry:
  %a0 = and i64 %a_in, 4503599627370495
  %blk = and i32 %dim_block, 127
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
  %vs = call <8 x i32> @seq64_fast_owen_rev8(<8 x i32> %vg, <8 x i32> %seeds)
  br label %to_double
do_raw:
  %vr = call <8 x i32> @llvm.bitreverse.v8i32(<8 x i32> %vg)
  br label %to_double
to_double:
  %vf = phi <8 x i32> [ %vs, %do_scr ], [ %vr, %do_raw ]
  %d0 = uitofp <8 x i32> %vf to <8 x double>
  %d = fmul <8 x double> %d0, splat (double 0x3DF0000000000000)
  %over = fcmp ogt <8 x double> %d, splat (double 0x3fefffffffffffff)
  %res = select <8 x i1> %over, <8 x double> splat (double 0x3fefffffffffffff), <8 x double> %d
  ret <8 x double> %res
}

; API: FP64: Compute indexed radical inverse in full double precision.
define dso_local double @lml_radical_inverse_indexed_f64(i32 %base_idx, i64 %a_in) nounwind memory(read) {
entry:
  %bi = urem i32 %base_idx, 1000
  %is_b0 = icmp eq i32 %bi, 0
  br i1 %is_b0, label %fast_b2, label %gen_init
fast_b2:
  %rev64 = call i64 @llvm.bitreverse.i64(i64 %a_in)
  %top53 = lshr i64 %rev64, 11
  %d2 = sitofp i64 %top53 to double
  %vd2 = fmul double %d2, 0x3CA0000000000000
  %ov2 = fcmp ogt double %vd2, 0x3fefffffffffffff
  %res2 = select i1 %ov2, double 0x3fefffffffffffff, double %vd2
  ret double %res2
gen_init:
  %bi64 = zext i32 %bi to i64
  %pp = getelementptr [1000 x i32], ptr @g_primes, i64 0, i64 %bi64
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
  %rd = sitofp i64 %rev to double
  %vd = fmul double %rd, %inv_n
  %over = fcmp ogt double %vd, 0x3fefffffffffffff
  %res = select i1 %over, double 0x3fefffffffffffff, double %vd
  ret double %res
}

; API: FP64: Compute Owen-scrambled indexed radical inverse in full double precision.
define dso_local double @lml_owen_scrambled_radical_inverse_indexed_f64(i32 %base_idx, i64 %a_in, i32 %hash) nounwind memory(read) {
entry:
  %bi = urem i32 %base_idx, 1000
  %bi64 = zext i32 %bi to i64
  %pp = getelementptr [1000 x i32], ptr @g_primes, i64 0, i64 %bi64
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
  %prec_ok = fcmp ogt double %inv_n, 0x3C90000000000000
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
  %over = fcmp ogt double %vd, 0x3fefffffffffffff
  %res = select i1 %over, double 0x3fefffffffffffff, double %vd
  ret double %res
}

; API: FP64: Compute Halton digit-permuted scrambled radical inverse in full double precision.
define dso_local double @lml_halton_scrambled_radical_inverse_f64(i32 %base_idx, i64 %a_in, i32 %seed) nounwind memory(read) {
entry:
  %bi = urem i32 %base_idx, 1000
  %bi64 = zext i32 %bi to i64
  %pp = getelementptr [1000 x i32], ptr @g_primes, i64 0, i64 %bi64
  %base32 = load i32, ptr %pp, align 4
  %base = zext i32 %base32 to i64
  %bm1 = sub i32 %base32, 1
  %bd = uitofp i32 %base32 to double
  %bm1d = uitofp i32 %bm1 to double
  %inv_b = fdiv double 1.0, %bd
  %lim_div = udiv i64 9223372036854775807, %base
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
  %dseed = call i32 @seq64_murmur_3x32(i32 %base32, i32 %di, i32 %seed)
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
  %over = fcmp ogt double %v, 0x3fefffffffffffff
  %res = select i1 %over, double 0x3fefffffffffffff, double %v
  ret double %res
}

; API: FP64: Halton scrambled radical inverse entry point matching the preinitialized signature in double precision.
define dso_local double @lml_halton_scrambled_radical_inverse_preinitialized_f64(i32 %base_idx, i64 %a_in, i32 %seed) nounwind memory(read) {
entry:
  %r = call double @lml_halton_scrambled_radical_inverse_f64(i32 %base_idx, i64 %a_in, i32 %seed)
  ret double %r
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
  %x = fmul double %f0, 0x3DF0000000000000
  %y = fmul double %f1, 0x3DF0000000000000
  %ox = fcmp ogt double %x, 0x3fefffffffffffff
  %oy = fcmp ogt double %y, 0x3fefffffffffffff
  %cx = select i1 %ox, double 0x3fefffffffffffff, double %x
  %cy = select i1 %oy, double 0x3fefffffffffffff, double %y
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
  %res = fmul double %vf, 0x3EF0001000100010
  ret double %res
}

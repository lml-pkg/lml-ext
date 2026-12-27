; Linear sampling and callback-based float to signed PCM mixing.

declare ptr @lml_alloc(i64) nounwind
declare void @lml_free(ptr) nounwind
declare ptr @memset(ptr, i32, i64) nounwind
declare double @lml_floor(double) nounwind memory(none)

; API: Wrap a finite sample position by a positive finite period.
define dso_local double @lml_audio_wrap_position(double %x, double %m) nounwind memory(none) {
entry:
  %q0 = fdiv double %x, %m
  %q = call double @lml_floor(double %q0)
  %qm = fmul double %q, %m
  %r0 = fsub double %x, %qm
  %lt0 = fcmp olt double %r0, 0.0
  %r0p = fadd double %r0, %m
  %r1 = select i1 %lt0, double %r0p, double %r0
  %ge_m = fcmp oge double %r1, %m
  %r1s = fsub double %r1, %m
  %r2 = select i1 %ge_m, double %r1s, double %r1
  %bad_lo = fcmp olt double %r2, 0.0
  %bad_hi = fcmp oge double %r2, %m
  %bad = or i1 %bad_lo, %bad_hi
  %res = select i1 %bad, double 0.0, double %r2
  ret double %res
}

; API: Interpolate a float buffer at a finite sample position, optionally wrapping at the ends. Empty input returns silence.
define dso_local float @lml_audio_sample_linear(ptr captures(address_is_null) %data, i32 %len, double %pos, i1 %wrap) nounwind memory(argmem: read) {
entry:
  %dn = icmp eq ptr %data, null
  %le0 = icmp sle i32 %len, 0
  %nodata = or i1 %dn, %le0
  %outside = fcmp uge double %pos, f0x4330000000000000
  %below = fcmp olt double %pos, f0xC330000000000000
  %invalid = or i1 %outside, %below
  %empty = or i1 %nodata, %invalid
  br i1 %empty, label %ret_zero, label %check_mode
ret_zero:
  ret float 0.0
check_mode:
  %len_f = sitofp i32 %len to double
  br i1 %wrap, label %do_wrap, label %do_nowrap
do_wrap:
  %p = call double @lml_audio_wrap_position(double %pos, double %len_f)
  %i0_raw = fptosi double %p to i32
  %i0_neg = icmp slt i32 %i0_raw, 0
  %i0_c0 = select i1 %i0_neg, i32 0, i32 %i0_raw
  %i0 = urem i32 %i0_c0, %len
  %i0p1 = add i32 %i0, 1
  %i1 = urem i32 %i0p1, %len
  %pf = call double @lml_floor(double %p)
  %fr_d = fsub double %p, %pf
  %frac = fptrunc double %fr_d to float
  br label %interp
do_nowrap:
  %lt0 = fcmp olt double %pos, 0.0
  %ge_l = fcmp oge double %pos, %len_f
  %oob = or i1 %lt0, %ge_l
  br i1 %oob, label %ret_zero, label %nowrap_idx
nowrap_idx:
  %ni0_raw = fptosi double %pos to i32
  %len_m1 = sub i32 %len, 1
  %ni0_hi = icmp sgt i32 %ni0_raw, %len_m1
  %ni0 = select i1 %ni0_hi, i32 %len_m1, i32 %ni0_raw
  %ni0p1 = add i32 %ni0, 1
  %ni1_hi = icmp sgt i32 %ni0p1, %len_m1
  %ni1 = select i1 %ni1_hi, i32 %len_m1, i32 %ni0p1
  %npf = call double @lml_floor(double %pos)
  %nfr_d = fsub double %pos, %npf
  %nfrac = fptrunc double %nfr_d to float
  br label %interp
interp:
  %idx0 = phi i32 [ %i0, %do_wrap ], [ %ni0, %nowrap_idx ]
  %idx1 = phi i32 [ %i1, %do_wrap ], [ %ni1, %nowrap_idx ]
  %fr = phi float [ %frac, %do_wrap ], [ %nfrac, %nowrap_idx ]
  %idx0_64 = zext i32 %idx0 to i64
  %idx1_64 = zext i32 %idx1 to i64
  %p0 = getelementptr float, ptr %data, i64 %idx0_64
  %p1 = getelementptr float, ptr %data, i64 %idx1_64
  %s0 = load float, ptr %p0, align 4
  %s1 = load float, ptr %p1, align 4
  %inv = fsub float 1.0, %fr
  %t0 = fmul float %s0, %inv
  %t1 = fmul float %s1, %fr
  %out = fadd float %t0, %t1
  ret float %out
}

; API: Call mix(ctx,floats,sampleCount,rate,channels) and convert its complete interleaved output to signed PCM16. Null mixer writes silence.
define dso_local void @lml_audio_mix_s16(ptr %mix, ptr %eng, ptr captures(address_is_null) %out_i16, i32 %frames, i32 %out_rate, i32 %channels) nounwind {
entry:
  %tmp = alloca [256 x float], align 4
  %on = icmp eq ptr %out_i16, null
  %le0 = icmp sle i32 %frames, 0
  %bad = or i1 %on, %le0
  br i1 %bad, label %done, label %prep
prep:
  %ch_gt1 = icmp sgt i32 %channels, 1
  %ch = select i1 %ch_gt1, i32 %channels, i32 1
  %en = icmp eq ptr %mix, null
  br i1 %en, label %zero_all, label %chk_ch
zero_all:
  %f64 = zext i32 %frames to i64
  %ch64 = zext i32 %ch to i64
  %ns = mul i64 %f64, %ch64
  %nb = mul i64 %ns, 2
  %zm = call ptr @memset(ptr %out_i16, i32 0, i64 %nb)
  ret void
chk_ch:
  %small_ch = icmp sle i32 %ch, 256
  br i1 %small_ch, label %fast_prep, label %big_ch
fast_prep:
  %max_chunk = udiv i32 256, %ch
  br label %chunk_loop
chunk_loop:
  %done_f = phi i32 [ 0, %fast_prep ], [ %ndone_f, %chunk_next ]
  %rem_f = sub i32 %frames, %done_f
  %gt_max = icmp sgt i32 %rem_f, %max_chunk
  %step_f = select i1 %gt_max, i32 %max_chunk, i32 %rem_f
  %nsmp = mul i32 %step_f, %ch
  call void %mix(ptr %eng, ptr %tmp, i32 %nsmp, i32 %out_rate, i32 %ch)
  %base = mul i32 %done_f, %ch
  br label %conv_loop
conv_loop:
  %i = phi i32 [ 0, %chunk_loop ], [ %ni, %conv_loop ]
  %i64 = zext i32 %i to i64
  %sp = getelementptr [256 x float], ptr %tmp, i64 0, i64 %i64
  %v0_raw = load float, ptr %sp, align 4
  %v0_ordered = fcmp ord float %v0_raw, %v0_raw
  %v0 = select i1 %v0_ordered, float %v0_raw, float 0.0
  %lo = fcmp olt float %v0, -1.0
  %v1 = select i1 %lo, float -1.0, float %v0
  %hi = fcmp ogt float %v1, 1.0
  %v2 = select i1 %hi, float 1.0, float %v1
  %sc = fmul float %v2, 32767.0
  %q = fptosi float %sc to i16
  %di = add i32 %base, %i
  %di64 = zext i32 %di to i64
  %dp = getelementptr i16, ptr %out_i16, i64 %di64
  store i16 %q, ptr %dp, align 2
  %ni = add i32 %i, 1
  %cmore = icmp slt i32 %ni, %nsmp
  br i1 %cmore, label %conv_loop, label %chunk_next
chunk_next:
  %ndone_f = add i32 %done_f, %step_f
  %fmore = icmp slt i32 %ndone_f, %frames
  br i1 %fmore, label %chunk_loop, label %done
big_ch:
  %ch_b64 = zext i32 %ch to i64
  %hb = mul i64 %ch_b64, 4
  %hbuf = call ptr @lml_alloc(i64 %hb)
  %hn = icmp eq ptr %hbuf, null
  br i1 %hn, label %done, label %big_loop
big_loop:
  %bf = phi i32 [ 0, %big_ch ], [ %nbf, %big_next ]
  call void %mix(ptr %eng, ptr %hbuf, i32 %ch, i32 %out_rate, i32 %ch)
  %bbase = mul i32 %bf, %ch
  br label %bconv
bconv:
  %bi = phi i32 [ 0, %big_loop ], [ %nbi, %bconv ]
  %bi64 = zext i32 %bi to i64
  %bsp = getelementptr float, ptr %hbuf, i64 %bi64
  %bv0_raw = load float, ptr %bsp, align 4
  %bv0_ordered = fcmp ord float %bv0_raw, %bv0_raw
  %bv0 = select i1 %bv0_ordered, float %bv0_raw, float 0.0
  %blo = fcmp olt float %bv0, -1.0
  %bv1 = select i1 %blo, float -1.0, float %bv0
  %bhi = fcmp ogt float %bv1, 1.0
  %bv2 = select i1 %bhi, float 1.0, float %bv1
  %bsc = fmul float %bv2, 32767.0
  %bq = fptosi float %bsc to i16
  %bdi = add i32 %bbase, %bi
  %bdi64 = zext i32 %bdi to i64
  %bdp = getelementptr i16, ptr %out_i16, i64 %bdi64
  store i16 %bq, ptr %bdp, align 2
  %nbi = add i32 %bi, 1
  %bmore = icmp slt i32 %nbi, %ch
  br i1 %bmore, label %bconv, label %big_next
big_next:
  %nbf = add i32 %bf, 1
  %bfmore = icmp slt i32 %nbf, %frames
  br i1 %bfmore, label %big_loop, label %big_free
big_free:
  call void @lml_free(ptr %hbuf)
  br label %done
done:
  ret void
}

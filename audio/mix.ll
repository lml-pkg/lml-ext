; Linear sampling and callback-based float to signed PCM mixing.

declare ptr @lml_alloc(i64) nounwind
declare void @lml_free(ptr) nounwind
declare void @llvm.memset.p0.i64(ptr writeonly captures(none), i8, i64, i1 immarg)
declare double @lml_lerp_f64(double, double, double) nounwind memory(none)
declare double @llvm.fabs.f64(double)
declare double @lml_fmod(double, double) nounwind memory(none)
declare i1 @llvm.is.fpclass.f64(double, i32 immarg)

; API: Wrap a finite sample position by a positive finite period.
define dso_local double @lml_audio_wrap_position(double %x, double %m) nounwind memory(none) {
entry:
  %low = fcmp olt double %x, 0.0
  %high = fcmp oge double %x, %m
  %outside = or i1 %low, %high
  br i1 %outside, label %reduce, label %direct
direct:
  ret double %x
reduce:
  ; Multiplying a rounded quotient back by the period loses low bits.
  %r = call double @lml_fmod(double %x, double %m)
  %neg = fcmp olt double %r, 0.0
  %shift = fadd double %r, %m
  %pos = select i1 %neg, double %shift, double %r
  ; A tiny negative remainder can round up to the period.
  %end = fcmp oge double %pos, %m
  %value = select i1 %end, double 0.0, double %pos
  ret double %value
}

; API: Interpolate a float buffer at a finite sample position, optionally wrapping at the ends. Empty input returns silence.
define dso_local float @lml_audio_sample_linear(ptr captures(address_is_null) %data, i32 %len, double %pos, i1 %wrap) nounwind memory(argmem: read) {
entry:
  %dn = icmp eq ptr %data, null
  %le0 = icmp sle i32 %len, 0
  %nodata = or i1 %dn, %le0
  %finite = call i1 @llvm.is.fpclass.f64(double %pos, i32 504)
  %valid = xor i1 %nodata, true
  %ok = and i1 %valid, %finite
  br i1 %ok, label %check, label %ret_zero
ret_zero:
  ret float 0.0
check:
  %len_f = sitofp i32 %len to double
  %lo = fcmp olt double %pos, 0.0
  %hi = fcmp oge double %pos, %len_f
  %outside = or i1 %lo, %hi
  br i1 %outside, label %edge, label %index
edge:
  br i1 %wrap, label %reduce, label %ret_zero
reduce:
  ; Adding a negative remainder to len can round away the fraction.
  ; Keep the distance positive and reverse only the sample indices.
  %distance = call double @llvm.fabs.f64(double %pos)
  %wrapped = call double @lml_fmod(double %distance, double %len_f)
  br label %index
index:
  %p = phi double [ %pos, %check ], [ %wrapped, %reduce ]
  %whole = fptosi double %p to i32
  %base = sitofp i32 %whole to double
  %delta = fsub double %p, %base
  br i1 %lo, label %reverse, label %forward
reverse:
  ; 0 <= whole < len, so from_end is in [1, len].
  %from_end = sub nsw i32 %len, %whole
  %first = icmp eq i32 %whole, 0
  %back0 = select i1 %first, i32 0, i32 %from_end
  %back1 = sub nsw i32 %from_end, 1
  br label %interp
forward:
  %next = add nsw i32 %whole, 1
  %last = icmp eq i32 %next, %len
  %tail = select i1 %wrap, i32 0, i32 %whole
  %ahead = select i1 %last, i32 %tail, i32 %next
  br label %interp
interp:
  %idx0 = phi i32 [ %whole, %forward ], [ %back0, %reverse ]
  %idx1 = phi i32 [ %ahead, %forward ], [ %back1, %reverse ]
  %idx0_64 = zext i32 %idx0 to i64
  %idx1_64 = zext i32 %idx1 to i64
  %p0 = getelementptr float, ptr %data, i64 %idx0_64
  %p1 = getelementptr float, ptr %data, i64 %idx1_64
  %s0 = load float, ptr %p0, align 4
  %s1 = load float, ptr %p1, align 4
  %a = fpext float %s0 to double
  %b = fpext float %s1 to double
  %inv = fsub double 1.0, %delta
  %t0 = fmul double %a, %inv
  %t1 = fmul double %b, %delta
  %v = fadd double %t0, %t1
  ; Binary64 usually leaves 29 spare precision bits before rounding.
  ; Preserve the residual if cancellation consumes most of them.
  %abs_v = call double @llvm.fabs.f64(double %v)
  %abs_a = call double @llvm.fabs.f64(double %a)
  %cut = fmul double %abs_a, f0x3EB0000000000000 ; 2^-20
  %small = fcmp olt double %abs_v, %cut
  br i1 %small, label %recover, label %done
recover:
  %refined = call double @lml_lerp_f64(double %delta, double %a, double %b)
  br label %done
done:
  %result = phi double [ %v, %interp ], [ %refined, %recover ]
  %out = fptrunc double %result to float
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
  call void @llvm.memset.p0.i64(ptr align 2 %out_i16, i8 0, i64 %nb, i1 false)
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
  %done_f64 = zext i32 %done_f to i64
  %ch_f64 = zext i32 %ch to i64
  %base64 = mul i64 %done_f64, %ch_f64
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
  %di64 = add i64 %base64, %i64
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
  br i1 %hn, label %zero_all, label %big_loop
big_loop:
  %bf = phi i32 [ 0, %big_ch ], [ %nbf, %big_next ]
  call void %mix(ptr %eng, ptr %hbuf, i32 %ch, i32 %out_rate, i32 %ch)
  %bf64 = zext i32 %bf to i64
  %bbase64 = mul i64 %bf64, %ch_b64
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
  %bdi64 = add i64 %bbase64, %bi64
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

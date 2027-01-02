; Native audio backend: win.

%struct.LmlThread = type { ptr, i64, i32, i32 }
%struct.WinWaveFormatEx = type { i16, i16, i32, i32, i16, i16, i16 }
%struct.WinWaveHdr = type { ptr, i32, i32, i64, i32, i32, ptr, i64 }
%struct.LmlWinAudio = type {
  ptr,                      ; 0: mix_cb
  ptr,                      ; 1: user_ctx
  i32,                      ; 2: rate
  i32,                      ; 3: channels
  i32,                      ; 4: stop_flag (atomic i32)
  i32,                      ; 5: pad
  ptr,                      ; 6: hwo (HWAVEOUT)
  ptr,                      ; 7: wake_event (HANDLE)
  [2 x %struct.WinWaveHdr], ; 8: ping-pong WAVEHDRs (96 bytes)
  [2 x ptr],                ; 9: ping-pong PCM buffers
  %struct.LmlThread         ; 10: worker thread
}

declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare i32 @lml_thread_spawn(ptr, ptr, ptr, i64)
declare void @lml_thread_join(ptr)
declare dllimport ptr @CreateEventW(ptr, i32, i32, ptr)
declare dllimport i32 @SetEvent(ptr)
declare dllimport i32 @WaitForSingleObject(ptr, i32)
declare dllimport i32 @CloseHandle(ptr)
declare dllimport i32 @waveOutOpen(ptr, i32, ptr, i64, i64, i32)
declare dllimport i32 @waveOutPrepareHeader(ptr, ptr, i32)
declare dllimport i32 @waveOutWrite(ptr, ptr, i32)
declare dllimport i32 @waveOutUnprepareHeader(ptr, ptr, i32)
declare dllimport i32 @waveOutReset(ptr)
declare dllimport i32 @waveOutClose(ptr)

define internal void @win_audio_worker(ptr %arg) nounwind {
entry:
  %cb_p = getelementptr %struct.LmlWinAudio, ptr %arg, i64 0, i32 0
  %ctx_p = getelementptr %struct.LmlWinAudio, ptr %arg, i64 0, i32 1
  %rate_p = getelementptr %struct.LmlWinAudio, ptr %arg, i64 0, i32 2
  %ch_p = getelementptr %struct.LmlWinAudio, ptr %arg, i64 0, i32 3
  %stop_p = getelementptr %struct.LmlWinAudio, ptr %arg, i64 0, i32 4
  %hwo_p = getelementptr %struct.LmlWinAudio, ptr %arg, i64 0, i32 6
  %ev_p = getelementptr %struct.LmlWinAudio, ptr %arg, i64 0, i32 7
  %hdr0 = getelementptr %struct.LmlWinAudio, ptr %arg, i64 0, i32 8, i64 0
  %hdr1 = getelementptr %struct.LmlWinAudio, ptr %arg, i64 0, i32 8, i64 1
  %buf0_p = getelementptr %struct.LmlWinAudio, ptr %arg, i64 0, i32 9, i64 0
  %buf1_p = getelementptr %struct.LmlWinAudio, ptr %arg, i64 0, i32 9, i64 1

  %mix_cb = load ptr, ptr %cb_p, align 8
  %user_ctx = load ptr, ptr %ctx_p, align 8
  %rate = load i32, ptr %rate_p, align 4
  %channels = load i32, ptr %ch_p, align 4
  %hwo = load ptr, ptr %hwo_p, align 8
  %wake_ev = load ptr, ptr %ev_p, align 8
  %buf0 = load ptr, ptr %buf0_p, align 8
  %buf1 = load ptr, ptr %buf1_p, align 8

  ; Prime both ping-pong buffers
  call void %mix_cb(ptr %user_ctx, ptr %buf0, i32 1024, i32 %rate, i32 %channels)
  %w0 = call i32 @waveOutWrite(ptr %hwo, ptr %hdr0, i32 48)
  %w0_ok = icmp eq i32 %w0, 0
  br i1 %w0_ok, label %prime_b1, label %done
prime_b1:
  call void %mix_cb(ptr %user_ctx, ptr %buf1, i32 1024, i32 %rate, i32 %channels)
  %w1 = call i32 @waveOutWrite(ptr %hwo, ptr %hdr1, i32 48)
  %w1_ok = icmp eq i32 %w1, 0
  br i1 %w1_ok, label %loop_init, label %done
loop_init:
  %fl0_p = getelementptr %struct.WinWaveHdr, ptr %hdr0, i64 0, i32 4
  %fl1_p = getelementptr %struct.WinWaveHdr, ptr %hdr1, i64 0, i32 4
  br label %loop

loop:
  %st = load atomic i32, ptr %stop_p acquire, align 4
  %stopping = icmp ne i32 %st, 0
  br i1 %stopping, label %done, label %chk_b0

chk_b0:
  %fl0 = load atomic i32, ptr %fl0_p acquire, align 4
  %d0 = and i32 %fl0, 1 ; WHDR_DONE = 1
  %b0_ready = icmp ne i32 %d0, 0
  br i1 %b0_ready, label %fill_b0, label %chk_b1

fill_b0:
  call void %mix_cb(ptr %user_ctx, ptr %buf0, i32 1024, i32 %rate, i32 %channels)
  %wr0 = call i32 @waveOutWrite(ptr %hwo, ptr %hdr0, i32 48)
  %wr0_ok = icmp eq i32 %wr0, 0
  br i1 %wr0_ok, label %chk_b1, label %done

chk_b1:
  %st2 = load atomic i32, ptr %stop_p acquire, align 4
  %stop2 = icmp ne i32 %st2, 0
  br i1 %stop2, label %done, label %chk_b1_fl

chk_b1_fl:
  %fl1 = load atomic i32, ptr %fl1_p acquire, align 4
  %d1 = and i32 %fl1, 1 ; WHDR_DONE = 1
  %b1_ready = icmp ne i32 %d1, 0
  br i1 %b1_ready, label %fill_b1, label %wait_ev

fill_b1:
  call void %mix_cb(ptr %user_ctx, ptr %buf1, i32 1024, i32 %rate, i32 %channels)
  %wr1 = call i32 @waveOutWrite(ptr %hwo, ptr %hdr1, i32 48)
  %wr1_ok = icmp eq i32 %wr1, 0
  br i1 %wr1_ok, label %wait_ev, label %done

wait_ev:
  %wf = call i32 @WaitForSingleObject(ptr %wake_ev, i32 20)
  br label %loop

done:
  ret void
}

; API: Start a worker calling mix(ctx,pcm16,frames,rate,channels) with 1 to 8 channels. Returns an owned handle or null; unavailable on macOS.
define dso_local ptr @lml_audio_start(ptr %mix_cb, ptr %user_ctx, i32 %rate, i32 %channels) nounwind {
entry:
  %wfx = alloca %struct.WinWaveFormatEx, align 4
  %hwo_out = alloca ptr, align 8
  %bad_cb = icmp eq ptr %mix_cb, null
  %bad_r0 = icmp sle i32 %rate, 0
  %bad_r1 = icmp sgt i32 %rate, 384000
  %bad_c0 = icmp sle i32 %channels, 0
  %bad_c1 = icmp sgt i32 %channels, 8
  %bad_r = or i1 %bad_r0, %bad_r1
  %bad0 = or i1 %bad_cb, %bad_r
  %bad1 = or i1 %bad_c0, %bad_c1
  %bad = or i1 %bad0, %bad1
  br i1 %bad, label %ret_null, label %alloc_st

alloc_st:
  %st = call ptr @lml_alloc_zero(i64 ptrtoint (ptr getelementptr (%struct.LmlWinAudio, ptr null, i64 1) to i64))
  %st_ok = icmp ne ptr %st, null
  br i1 %st_ok, label %mk_event, label %ret_null

mk_event:
  %ev = call ptr @CreateEventW(ptr null, i32 0, i32 0, ptr null)
  %ev_ok = icmp ne ptr %ev, null
  br i1 %ev_ok, label %open_wave, label %fail_st

open_wave:
  %blk_align = mul i32 %channels, 2
  %avg_bps = mul i32 %rate, %blk_align
  %wf0 = getelementptr %struct.WinWaveFormatEx, ptr %wfx, i64 0, i32 0
  %wf1 = getelementptr %struct.WinWaveFormatEx, ptr %wfx, i64 0, i32 1
  %wf2 = getelementptr %struct.WinWaveFormatEx, ptr %wfx, i64 0, i32 2
  %wf3 = getelementptr %struct.WinWaveFormatEx, ptr %wfx, i64 0, i32 3
  %wf4 = getelementptr %struct.WinWaveFormatEx, ptr %wfx, i64 0, i32 4
  %wf5 = getelementptr %struct.WinWaveFormatEx, ptr %wfx, i64 0, i32 5
  %wf6 = getelementptr %struct.WinWaveFormatEx, ptr %wfx, i64 0, i32 6
  %ch16 = trunc i32 %channels to i16
  %ba16 = trunc i32 %blk_align to i16
  store i16 1, ptr %wf0, align 2 ; WAVE_FORMAT_PCM
  store i16 %ch16, ptr %wf1, align 2
  store i32 %rate, ptr %wf2, align 4
  store i32 %avg_bps, ptr %wf3, align 4
  store i16 %ba16, ptr %wf4, align 2
  store i16 16, ptr %wf5, align 2 ; 16-bit PCM
  store i16 0, ptr %wf6, align 2
  store ptr null, ptr %hwo_out, align 8
  %ev_i = ptrtoint ptr %ev to i64
  ; WAVE_MAPPER = -1, CALLBACK_EVENT = 0x00050000 = 327680
  %rc = call i32 @waveOutOpen(ptr %hwo_out, i32 -1, ptr %wfx, i64 %ev_i, i64 0, i32 327680)
  %w_ok = icmp eq i32 %rc, 0
  br i1 %w_ok, label %alloc_bufs, label %fail_ev

alloc_bufs:
  %hwo = load ptr, ptr %hwo_out, align 8
  %buf_bytes = mul i32 2048, %channels ; 1024 frames * channels * 2
  %bb64 = zext i32 %buf_bytes to i64
  %b0 = call ptr @lml_alloc_zero(i64 %bb64)
  %b1 = call ptr @lml_alloc_zero(i64 %bb64)
  %b0_nn = icmp ne ptr %b0, null
  %b1_nn = icmp ne ptr %b1, null
  %b_ok = and i1 %b0_nn, %b1_nn
  br i1 %b_ok, label %prep_hdrs, label %fail_wave

prep_hdrs:
  %f0 = getelementptr %struct.LmlWinAudio, ptr %st, i64 0, i32 0
  %f1 = getelementptr %struct.LmlWinAudio, ptr %st, i64 0, i32 1
  %f2 = getelementptr %struct.LmlWinAudio, ptr %st, i64 0, i32 2
  %f3 = getelementptr %struct.LmlWinAudio, ptr %st, i64 0, i32 3
  %f4 = getelementptr %struct.LmlWinAudio, ptr %st, i64 0, i32 4
  %f6 = getelementptr %struct.LmlWinAudio, ptr %st, i64 0, i32 6
  %f7 = getelementptr %struct.LmlWinAudio, ptr %st, i64 0, i32 7
  %hdr0 = getelementptr %struct.LmlWinAudio, ptr %st, i64 0, i32 8, i64 0
  %hdr1 = getelementptr %struct.LmlWinAudio, ptr %st, i64 0, i32 8, i64 1
  %bp0 = getelementptr %struct.LmlWinAudio, ptr %st, i64 0, i32 9, i64 0
  %bp1 = getelementptr %struct.LmlWinAudio, ptr %st, i64 0, i32 9, i64 1
  %th_p = getelementptr %struct.LmlWinAudio, ptr %st, i64 0, i32 10

  store ptr %mix_cb, ptr %f0, align 8
  store ptr %user_ctx, ptr %f1, align 8
  store i32 %rate, ptr %f2, align 4
  store i32 %channels, ptr %f3, align 4
  store atomic i32 0, ptr %f4 release, align 4
  store ptr %hwo, ptr %f6, align 8
  store ptr %ev, ptr %f7, align 8
  store ptr %b0, ptr %bp0, align 8
  store ptr %b1, ptr %bp1, align 8

  %h0_d = getelementptr %struct.WinWaveHdr, ptr %hdr0, i64 0, i32 0
  %h0_l = getelementptr %struct.WinWaveHdr, ptr %hdr0, i64 0, i32 1
  store ptr %b0, ptr %h0_d, align 8
  store i32 %buf_bytes, ptr %h0_l, align 4
  %h1_d = getelementptr %struct.WinWaveHdr, ptr %hdr1, i64 0, i32 0
  %h1_l = getelementptr %struct.WinWaveHdr, ptr %hdr1, i64 0, i32 1
  store ptr %b1, ptr %h1_d, align 8
  store i32 %buf_bytes, ptr %h1_l, align 4

  %p0 = call i32 @waveOutPrepareHeader(ptr %hwo, ptr %hdr0, i32 48)
  %p1 = call i32 @waveOutPrepareHeader(ptr %hwo, ptr %hdr1, i32 48)
  %p0_ok = icmp eq i32 %p0, 0
  %p1_ok = icmp eq i32 %p1, 0
  %p_ok = and i1 %p0_ok, %p1_ok
  br i1 %p_ok, label %spawn_th, label %fail_unprep

spawn_th:
  %sp = call i32 @lml_thread_spawn(ptr %th_p, ptr @win_audio_worker, ptr %st, i64 262144)
  %sp_ok = icmp ne i32 %sp, 0
  br i1 %sp_ok, label %ret_st, label %fail_unprep

ret_st:
  ret ptr %st

fail_unprep:
  %u0 = call i32 @waveOutUnprepareHeader(ptr %hwo, ptr %hdr0, i32 48)
  %u1 = call i32 @waveOutUnprepareHeader(ptr %hwo, ptr %hdr1, i32 48)
  br label %fail_wave

fail_wave:
  %wc_r = call i32 @waveOutClose(ptr %hwo)
  call void @lml_free(ptr %b0)
  call void @lml_free(ptr %b1)
  br label %fail_ev

fail_ev:
  %ce = call i32 @CloseHandle(ptr %ev)
  br label %fail_st

fail_st:
  call void @lml_free(ptr %st)
  br label %ret_null

ret_null:
  ret ptr null
}

; API: Stop and join the worker and release its handle, or ignore null. Never call inside the mixer.
define dso_local void @lml_audio_stop(ptr %handle) nounwind {
entry:
  %is_null = icmp eq ptr %handle, null
  br i1 %is_null, label %done, label %do_stop

do_stop:
  %f4 = getelementptr %struct.LmlWinAudio, ptr %handle, i64 0, i32 4
  %f6 = getelementptr %struct.LmlWinAudio, ptr %handle, i64 0, i32 6
  %f7 = getelementptr %struct.LmlWinAudio, ptr %handle, i64 0, i32 7
  %hdr0 = getelementptr %struct.LmlWinAudio, ptr %handle, i64 0, i32 8, i64 0
  %hdr1 = getelementptr %struct.LmlWinAudio, ptr %handle, i64 0, i32 8, i64 1
  %bp0 = getelementptr %struct.LmlWinAudio, ptr %handle, i64 0, i32 9, i64 0
  %bp1 = getelementptr %struct.LmlWinAudio, ptr %handle, i64 0, i32 9, i64 1
  %th_p = getelementptr %struct.LmlWinAudio, ptr %handle, i64 0, i32 10

  %hwo = load ptr, ptr %f6, align 8
  %ev = load ptr, ptr %f7, align 8
  %b0 = load ptr, ptr %bp0, align 8
  %b1 = load ptr, ptr %bp1, align 8

  store atomic i32 1, ptr %f4 release, align 4
  %se = call i32 @SetEvent(ptr %ev)
  call void @lml_thread_join(ptr %th_p)
  %rst = call i32 @waveOutReset(ptr %hwo)
  %u0 = call i32 @waveOutUnprepareHeader(ptr %hwo, ptr %hdr0, i32 48)
  %u1 = call i32 @waveOutUnprepareHeader(ptr %hwo, ptr %hdr1, i32 48)
  %cls = call i32 @waveOutClose(ptr %hwo)
  call void @lml_free(ptr %b0)
  call void @lml_free(ptr %b1)
  %ce = call i32 @CloseHandle(ptr %ev)
  call void @lml_free(ptr %handle)
  br label %done

done:
  ret void
}

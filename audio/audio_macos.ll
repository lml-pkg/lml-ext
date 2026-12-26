; Native audio backend: macos.

; API: Start a worker calling mix(ctx,pcm16,frames,rate,channels) with 1 to 8 channels. Returns an owned handle or null; unavailable on macOS.
define dso_local ptr @lml_audio_start(ptr %mix_cb, ptr %user_ctx, i32 %rate, i32 %channels) nounwind {
entry:
  ret ptr null
}

; API: Stop and join the worker and release its handle, or ignore null. Never call inside the mixer.
define dso_local void @lml_audio_stop(ptr %handle) nounwind {
entry:
  ret void
}

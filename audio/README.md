# lml-ext/audio

`lml_audio_start(callback, ctx, rate, channels)` calls `void(ptr ctx, ptr pcm16, i32 frames, i32 rate, i32 channels)` on a worker. Fill every interleaved sample. Retain the context until `lml_audio_stop` returns. Use a positive rate and 1 to 8 channels. The backend uses WinMM or an external `pw-cat`, `paplay` or `aplay` process in `/usr/bin`. Handle creation does not guarantee playback. On macOS there is no output device implementation; start returns null.

The portable mixer works without a device. `lml_audio_mix_s16` supplies a float callback with the same parameter types but a **sample count**, not a frame count. Fill exactly that many floats; NaN becomes silence and other values are clamped to [-1,1] and scaled by 32767. Provide room for frames times channels samples, with the product fitting signed i32. Pass a null mixer for silence. See [API](../docs/api/audio.md).

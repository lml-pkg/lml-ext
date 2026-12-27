# lml-ext/audio

`lml_audio_start(callback, ctx, rate, channels)` calls `void(ptr ctx, ptr pcm16, i32 frames, i32 rate, i32 channels)` on a worker. Fill every interleaved sample. Retain the context until `lml_audio_stop` returns. Use a positive rate and 1 to 8 channels. The backend uses WinMM or an external `pw-cat`, `paplay` or `aplay` process in `/usr/bin`. Handle creation does not guarantee playback. On macOS there is no output device implementation; start returns null.

The portable mixer works without a device. `lml_audio_mix_s16` supplies a float callback with the same parameter types but a **sample count**, not a frame count. Fill exactly that many floats; NaN becomes silence and other values are clamped to [-1,1] and scaled by 32767. Provide room for frames times channels samples, with the product fitting signed i32. Pass a null mixer for silence. See [API](../docs/api/audio.md).

## Linux deployment

A static executable contains the mixer, **not a player or a sound server**.
Provide the session environment at startup and one compatible executable at the
absolute path below, including its libraries and access to a working output.
`PATH` is not searched. The worker pipes 1024 frames per callback, signed
16-bit little-endian interleaved PCM at the requested rate and channel count.

The worker tries the following in order **only until `execve` succeeds**. A
player that starts and then rejects the stream or cannot open a device prevents
fallback to later players. Its diagnostics normally go to `/dev/null`.

| Player | Required runtime | Isolated Linux x86-64 result |
| --- | --- | --- |
| `/usr/bin/pw-cat` | PipeWire session, routed sink, compatible raw stdin mode | 1.0.5 delivered PCM; 1.6.0 rejected headerless `-` as an unknown file format |
| `/usr/bin/paplay` | PulseAudio or PipeWire's Pulse server and a sink | PCM received on the sink monitor |
| `/usr/bin/aplay` | ALSA with a usable default PCM | PCM received in the default file PCM |
| No executable | none | non-null handle, zero callbacks, no output |
| Player present but server unreachable or ALSA device invalid | none usable | non-null handle, callbacks could start, no output |

Tested on KDE neon (Ubuntu 24.04 base) with a static client, one executable
visible at a time, 48 kHz stereo and a known sample pattern. Capture used a
private PipeWire 1.6 null sink monitor or ALSA file sink, **not speakers**.
Each unavailable-output case was also tested independently. With a broken
PipeWire connection and the other two players available, only `pw-cat` ran.

For deployment, test the actual player with the same headerless input. The
current command is `pw-cat --playback --format s16 --rate 48000 --channels 2 -`
for this example. Explicit `--raw` delivered PCM on 1.6.0 but was rejected by
1.0.5. In an application image, expose only a compatible player (for example,
`paplay` without `pw-cat`) or supply a version-specific launcher at the selected
path. Do not replace host system binaries. Changing `PATH` will not select a
working fallback.

Treat null as startup failure. A non-null handle means the worker started, not
that the player or device did. Never gate application progress on a callback.
Keep the context alive, stop each owned handle once outside its callback, and
allow silent operation or use `lml_audio_mix_s16` offline. Direct PCM output is
deferred: a separate backend would be justified for device selection, reliable
startup feedback or latency guarantees, not for headless mixing.

## macOS ARM64: device playback deferred

`lml_audio_start` returns null even with valid arguments. No callback runs;
`lml_audio_stop(null)` is harmless. Mixing and interpolation remain available.
[Headless CI](../tests/test_macos.ll) checks the stub separately from the
[portable mixer](../tests/test_native.ll). It cannot establish device playback.
No physical Mac audio tests have been performed. Keep the libSystem-only build
until device routing and callback shutdown can be verified on hardware.

A future opt-in backend would use Audio Queue Services (`-framework AudioToolbox`)
with a linear PCM stream description: requested positive sample rate in Hz,
1–8 channels, signed packed interleaved S16LE, one frame per packet and
`2 * channels` bytes per frame. Reject unsupported formats or unavailable
outputs cleanly. Let the queue own the buffers; the caller may write the PCM
pointer only during its callback. Pass **frames** to the device callback (e.g.
1024 stereo frames = 4096 bytes) and **samples** to the float mixer (2048).

On stop or partial initialization failure, prevent new fills and re-enqueues,
stop and dispose the queue synchronously off its callback thread, wait for any
in-flight callbacks and only then release state. Verify on physical Apple
Silicon: successful startup and channel order, missing device, injected setup
failures, repeated start/stop cycles, shutdown while filling and no context
access after return. A released handle is not reusable. Keep Windows and Linux
regressions independent of hardware results.

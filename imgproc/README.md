# lml-ext/imgproc

Cross-platform zero-CRT / zero-libc image processing in pure LLVM IR: **NVIDIA FLIP** perceptual error map, **MIPMap** pyramid with **EWA** anisotropic filtering (Float32 & compact U8 Linear/sRGB), separable **Gaussian filter**, **ACES** filmic tone mapping, and core image operations.

- **Spec**: `github:lml-pkg/lml-ext@main#imgproc`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`), macOS (`arm64`, `x86_64`)
- **Dependencies**: `lml/core`, `lml/math`, `lml-ext/img` (no dependency on `lml/thread`)

## Optional Parallelism Hook

All heavy loops (`@lml_flip_compute`, `@lml_mipmap_init`, `@lml_img_gaussian_filter`) default to a portable single-threaded fallback across all 6 targets. To enable multi-core execution (e.g. with `lml/thread`), register hooks once at startup:

- `@lml_imgproc_set_parallel_hooks(ptr %parallel_for_fn, ptr %num_threads_fn)`
  - `parallel_for_fn`: `void(i64 start, i64 end, i64 chunk, ptr fn, ptr ctx)` (matching `@lml_parallel_for`)
  - `num_threads_fn`: `i32()` (matching `@lml_parallel_num_threads`)
  - Passing `null` restores sequential execution.
- `@lml_imgproc_num_threads() -> i32`
- `@lml_imgproc_parallel_for(i64 %start, i64 %end, i64 %chunk, ptr %fn, ptr %ctx)`

## Key Types & APIs

- **NVIDIA FLIP** (`flip.ll`, portable `<8 x float>` SIMD):
  - `@lml_flip_compute(ptr %ref_rgb, ptr %tst_rgb, i32 %w, i32 %h, float %ppd, ptr %out_map, ptr %out_mean) -> i32`
    - Computes the perceptual FLIP difference map (`w * h` floats in `[0, 1]`) and mean error from interleaved sRGB `[0, 1]` RGB float buffers (`ref_rgb`, `tst_rgb`). `out_map` and/or `out_mean` may be `null`. Returns `1` on success, `0` on invalid input or allocation failure.

- **MIPMap & Anisotropic Filtering** (`mipmap.ll`):
  - `%struct.LmlMIPMap = type { i32, i32, i32, float, ptr }` — `n_levels`, `wrap_mode` (`0`=Black, `1`=Clamp, `2`=Repeat, `3`=Octahedral), `filter_mode` (`0`=Point, `1`=Bilinear, `2`=Trilinear, `3`=EWA), `max_aniso`, `levels` (`ptr` to `[n_levels x %struct.LmlImage]`).
  - **Compact U8 pyramid (Linear & sRGB)**: When `src` is 8-bit (`format == 0`), all pyramid levels are stored compactly as U8 preserving `encoding` (`0`=Linear or `1`=sRGB — 4x lower memory footprint and higher cache hit rate than Float32). U8 Linear levels (e.g. normal/roughness maps) downsample via exact `(a + b + c + d + 2) >> 2` box averaging and sample directly in float scaled by `1/255`. U8 sRGB levels average in linear light via a 256-entry sRGB-to-linear LUT and re-encode via a 4096-entry linear-to-sRGB LUT (exact 0/256 roundtrip; alpha stays linear). HDR/Float32/Half16 inputs use Float32 linear levels.
  - **Full MIP pyramid & LOD selection**: All filter modes (`0`=Point, `1`=Bilinear, `2`=Trilinear, `3`=EWA) build the full power-of-two MIP pyramid and select the appropriate LOD from texture coordinate differentials (`dsdx`, `dtdx`, `dsdy`, `dtdy`), with a zero-overhead level-0 fast path when differentials are zero.
  - `@lml_img_bilerp_channel(ptr %img, float %u, float %v, i32 %c, i32 %wrap) -> float`
  - `@lml_img_bilerp_rgb(ptr %img, float %u, float %v, i32 %wrap) -> { float, float, float }`
  - `@lml_mipmap_init(ptr %mm, ptr %src, i32 %wrap, i32 %filter_mode, float %max_aniso) -> i32`
  - `@lml_mipmap_free(ptr %mm)`
  - `@lml_mipmap_lookup_ewa(ptr %mm, float %s, float %t, float %dsdx, float %dtdx, float %dsdy, float %dtdy) -> { float, float, float }`
  - `@lml_mipmap_lookup_rgb(ptr %mm, float %s, float %t, float %dsdx, float %dtdx, float %dsdy, float %dtdy) -> { float, float, float }`
  - `@lml_mipmap_lookup_float(ptr %mm, float %u, float %v, float %du0, float %dv0, float %du1, float %dv1) -> float`

- **Image Operations & Tone Mapping** (`img_ops.ll`):
  - `@lml_img_clone(ptr %src, ptr %dst) -> i32`
  - `@lml_img_convert_format(ptr %src, i32 %new_fmt, i32 %new_enc, ptr %dst) -> i32`
  - `@lml_img_crop(ptr %src, i32 %x0, i32 %y0, i32 %x1, i32 %y1, ptr %dst) -> i32`
  - `@lml_img_select_channels(ptr %src, ptr %ch_idx, i32 %n_ch, ptr %dst) -> i32`
  - `@lml_img_flipy(ptr %img)`
  - `@lml_img_gaussian_filter(ptr %src, i32 %radius, float %sigma, ptr %dst) -> i32`
  - `@lml_img_average(ptr %img, ptr %out_avg) -> float`
  - `@lml_img_diff_metric(ptr %img, ptr %ref, i32 %metric, ptr %out_err_img, ptr %out_val) -> i32` (`0`=MAE, `1`=MSE, `2`=MRSE)
  - `@lml_aces_film(float %x) -> float`

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.

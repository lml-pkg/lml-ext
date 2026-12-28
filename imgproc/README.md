# lml-ext/imgproc

Cross-platform zero-CRT / zero-libc image processing in pure LLVM IR: **NVIDIA FLIP** perceptual error map, **MIPMap** pyramid with **EWA** anisotropic filtering (Float32 & compact U8 Linear/sRGB), separable **Gaussian filter**, **ACES** filmic tone mapping, and core image operations.

- **Spec**: `github:lml-pkg/lml-ext@main#imgproc`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`), macOS (`arm64`)
- **Dependencies**: `lml/core`, `lml/math`, `lml-ext/img` (no dependency on `lml/thread`)

## Optional Parallelism Hook

All heavy loops (`@lml_flip_compute`, `@lml_mipmap_init`, `@lml_img_gaussian_filter`) default to a portable single-threaded fallback across all 5 targets. To enable multi-core execution (e.g. with `lml/thread`), register hooks once at startup:

- `@lml_imgproc_set_global_parallel_hooks(ptr %parallel_for_fn, ptr %num_threads_fn)`
  - `parallel_for_fn`: `void(i64 start, i64 end, i64 chunk, ptr fn, ptr ctx)` (matching `@lml_parallel_for`)
  - `num_threads_fn`: `i32()` (matching `@lml_parallel_num_threads`)
  - Passing `null` restores sequential execution.
- `@lml_imgproc_num_threads() -> i32`
- `@lml_imgproc_parallel_for(i64 %start, i64 %end, i64 %chunk, ptr %fn, ptr %ctx)`

## Image storage and ownership

Input images must have positive dimensions and channel count, a non-null interleaved pixel buffer, and a positive `byte_len` covering every sample. U8 supports Linear and sRGB. Half and Float require Linear. Invalid images produce a failure status, zero for sampling and averaging, or no change for `@lml_img_flip_y_inplace`.

Pass empty, distinct output structs to clone, convert, crop, select channels, Gaussian filter, and the optional diff error image. These functions return `0` if an output image is the same struct as either input, leaving the input intact. Only `@lml_img_flip_y_inplace` operates in place. Free each owned output with `@lml_img_free` before reusing its struct. Diff metrics fail on NaN or infinite errors and release any newly allocated error image.

Use a separate, empty MIPMap for `@lml_mipmap_init`. The pyramid owns its levels independently of the source. Call `@lml_mipmap_free` before reinitializing it. A failed initialization leaves a non-null output struct zeroed and safe to free.

## Key Types & APIs

- **NVIDIA FLIP** (`flip.ll`, portable `<8 x float>` SIMD):
  - `@lml_flip_compute(ptr %ref_rgb, ptr %tst_rgb, i32 %w, i32 %h, float %ppd, ptr %out_map, ptr %out_mean) -> i32`
    - Computes the perceptual FLIP difference map (`w * h` floats in `[0, 1]`) and mean error from interleaved sRGB `[0, 1]` RGB float buffers (`ref_rgb`, `tst_rgb`). Either output may be `null`. With both outputs null the call skips computation. Non-finite samples or worker allocation failures during computation return `0` and clear the requested mean. Use the map only on success (`1`).

- **MIPMap & Anisotropic Filtering** (`mipmap.ll`):
  - `%struct.LmlMIPMap = type { i32, i32, i32, float, ptr }` — `n_levels`, `wrap_mode` (`0`=Black, `1`=Clamp, `2`=Repeat, `3`=Octahedral), `filter_mode` (`0`=Point, `1`=Bilinear, `2`=Trilinear, `3`=EWA), `max_aniso`, `levels` (`ptr` to `[n_levels x %struct.LmlImage]`).
  - **Compact U8 pyramid (Linear & sRGB)**: When `src` is 8-bit (`format == 0`), all pyramid levels are stored compactly as U8 preserving `encoding` (`0`=Linear or `1`=sRGB — 4x lower memory footprint and higher cache hit rate than Float32). U8 Linear levels (e.g. normal/roughness maps) downsample via exact `(a + b + c + d + 2) >> 2` box averaging and sample directly in float scaled by `1/255`. U8 sRGB levels average in linear light via a 256-entry sRGB-to-linear LUT and re-encode via a 4096-entry linear-to-sRGB LUT (exact 0/256 roundtrip; alpha stays linear). `lml_mipmap_init` stores HDR/Float32/Half16 inputs in linear Float32 levels. For Half storage with other initializers, see [Resizing and precise reductions](#resizing-and-precise-reductions).
  - **Level selection** scales UV derivatives by the width and height of level zero, including on rectangular textures. Pass normalized derivatives without an aspect correction. Point, Bilinear, and Trilinear use twice the largest absolute component. Trilinear blends adjacent levels for every fractional LOD, including values between zero and one.
  - **EWA** limits anisotropy to `[1, 64]`. The default filter measures the minor axis of the texel-space ellipse. The precision-specific `_f32` and `_f64` filters use the shorter of the two scaled derivative vectors and fall back to level-zero bilinear interpolation when either vector has zero length. This can produce different values for a skewed or degenerate footprint.
  - **Wrap and search limits** apply at every level, including 1×1. Non-finite UVs return black. Repeat and Octahedral reduce finite offsets before scaling, with periods of one and two UV units respectively. Octahedral mirrors both axes at each edge for each filter tap. Clamp applies to each EWA tap, so a footprint wholly beyond an edge samples only that edge. EWA retries at coarser levels until each search span is at most 64 texels. If even the 1×1 level exceeds this budget, Black wrap uses the sole texel's weight and estimates the total weight by integrating the filter over the ellipse. Other wrap modes return the sole texel.
  - `@lml_img_bilerp_channel(ptr %img, float %u, float %v, i32 %c, i32 %wrap) -> float`
  - `@lml_img_bilerp_rgb(ptr %img, float %u, float %v, i32 %wrap) -> { float, float, float }`
  - `@lml_mipmap_init(ptr %mm, ptr %src, i32 %wrap, i32 %filter_mode, float %max_aniso) -> i32`
  - `@lml_mipmap_free(ptr %mm)`
  - `@lml_mipmap_lookup_ewa(ptr %mm, float %s, float %t, float %dsdx, float %dtdx, float %dsdy, float %dtdy) -> { float, float, float }`
  - `@lml_mipmap_lookup_rgb(ptr %mm, float %s, float %t, float %dsdx, float %dtdx, float %dsdy, float %dtdy) -> { float, float, float }`
  - `@lml_mipmap_lookup_scalar(ptr %mm, float %u, float %v, float %du0, float %dv0, float %du1, float %dv1) -> float`

- **Image Operations & Tone Mapping** (`img_ops.ll`):
  - `@lml_img_clone(ptr %src, ptr %dst) -> i32`
  - `@lml_img_convert_format(ptr %src, i32 %new_fmt, i32 %new_enc, ptr %dst) -> i32`
  - `@lml_img_crop(ptr %src, i32 %x0, i32 %y0, i32 %x1, i32 %y1, ptr %dst) -> i32`
  - `@lml_img_select_channels(ptr %src, ptr %ch_idx, i32 %n_ch, ptr %dst) -> i32`
  - `@lml_img_flip_y_inplace(ptr %img)`
  - `@lml_img_gaussian_filter(ptr %src, i32 %radius, float %sigma, ptr %dst) -> i32`
  - `@lml_img_average(ptr %img, ptr %out_avg) -> float`
  - `@lml_img_diff_metric(ptr %img, ptr %ref, i32 %metric, ptr %out_err_img, ptr %out_val) -> i32` (`0`=MAE, `1`=MSE, `2`=MRSE)
  - `@lml_aces_filmic_fit(float %x) -> float`

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.

### Resizing and precise reductions

`i32 lml_img_resize_bilinear(src,w,h,wrap,dst)` and `lml_img_resize_lanczos` with the same arguments produce an owned linear FP32 image preserving channel count and color-space tag. Use a fresh, distinct destination; free successful outputs with `lml_img_free`. The latter is for enlargement (or equal dimensions): four taps per axis, radius and tau 2, signed intermediate values, nonnegative final samples. `lml_img_resize_ceil_pow2(src,wrap,filter,dst)` rounds each dimension up, using 0 for bilinear or 1 for Lanczos. All use the existing synchronous imgproc parallel hook.

`i32 lml_mipmap_init_with_flags(mm,src,wrap,filter_mode,max_aniso,flags)` adds one i32 to `lml_mipmap_init`. Bit 0 selects Lanczos enlargement for non-power-of-two images. Bit 1 enables linear FP32 reductions for U8 inputs (including linear alpha) before encoding the finished levels. For Half inputs, it preserves the original storage format at every level. Use `3` for both; `0` preserves the legacy path. Other bits are invalid.

For **Half (FP16) inputs**, all reductions use linear FP32. The builder finishes the entire pyramid before converting any level to Half, so storage rounding never feeds the next reduction.

| `flags` | Both dimensions are powers of two | At least one dimension is not a power of two |
| --- | --- | --- |
| `0` | FP32 | FP32 |
| `1` | FP32 | Half (after Lanczos enlargement) |
| `2` or `3` | Half | Half |

`lml_mipmap_init_f32` uses the storage policy of `flags=3` with sequential FP32 reduction. The `_f32` suffix describes arithmetic precision, not the storage format. Storage ownership, lookup/LOD semantics and `lml_mipmap_free` are unchanged. All initializers return 1 on success, 0 on failure.

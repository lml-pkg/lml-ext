# lml-ext/exr

Cross-platform zero-CRT / zero-libc pure LLVM IR **OpenEXR 2.0** decoder and encoder, operating directly on `%struct.LmlImage` from `lml-ext/img`.

- **Spec**: `github:lml-pkg/lml-ext@main#exr`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`), macOS (`arm64`, `x86_64`)
- **Dependencies**: `lml/core`, `lml/math`, `lml/compress`, `lml-ext/img` (no dependency on `lml/thread`)

## Supported Features

- **Decoder**:
  - Compression codecs: `NO_COMPRESSION` (`0`), `RLE` (`1`), `ZIPS` (`2`), `ZIP` (`3`), `PIZ` (`4`), `PXR24` (`5`), `DWAA` (`8`), `DWAB` (`9`)
  - Layouts: single-part scanline, level-0 tiled, and multipart (part 0 flat scanline or tiled)
  - Pixel types: `UINT` (`0`), `HALF` (`1`), `FLOAT` (`2`); canonical `R`/`G`/`B`/`A` or `Y` mapping plus arbitrary `1..64` channel images
  - Optional parallel scanline chunk decoding via portable runtime hooks (defaults to sequential with zero threading dependency)
- **Encoder**:
  - OpenEXR 2.0 scanline writer with `NO_COMPRESSION` (`0`), `ZIPS` (`2`), and `ZIP` (`3`, 16-scanline blocks)
  - `Half` (`format == 1`) and `Float` output, `1..64` channels (`1 -> Y`, `3 -> B/G/R`, `4 -> A/B/G/R`, others -> `C00..C63`), checked 64-bit growable buffer, and optional `renderTimeSeconds` attribute

## Key Types & APIs

- **Image buffer** (`lml-ext/img`): `%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }`
- **Channel descriptor** (`16` bytes, align `8`): `%struct.LmlExrChannelDesc = type { ptr, i32, i32 }` (`name`, `pixel_type` [`0`=UINT, `1`=HALF, `2`=FLOAT], `p_linear` [`0` or `1`])
- **High-level decode & encode**:
  - `@lml_exr_decode(ptr %buf, i64 %len, ptr %out_img) -> i32`
  - `@lml_exr_encode(ptr %img, ptr %out_buf, ptr %out_len) -> i32` (ZIP compression, uses `@lml_exr_set_render_time` value; free `*out_buf` with `@lml_free`)
  - `@lml_exr_encode_ex(ptr %img, i32 %compression, float %render_time, ptr %out_buf, ptr %out_len) -> i32` (`%compression` in `{0=NONE, 2=ZIPS, 3=ZIP}`; `%render_time >= 0.0` writes `renderTimeSeconds`, negative/NaN omits; free `*out_buf` with `@lml_free`)
  - `@lml_exr_set_render_time(float %sec)`
- **Portable parallel hooks**:
  - `@lml_exr_set_parallel_hooks(ptr %parallel_for_fn, ptr %num_threads_fn, ptr %yield_fn)`
    - `%parallel_for_fn`: `void (i64 %start, i64 %end, i64 %chunk, ptr %worker_fn, ptr %ctx)` where `%worker_fn` is `void (i64 %c0, i64 %c1, i32 %tid, ptr %ctx)` (matches `@lml_parallel_for` from `lml/thread`)
    - `%num_threads_fn`: optional `i32 ()` (matches `@lml_parallel_num_threads`; if `null`, `%parallel_for_fn` is used whenever `n_chunks > 1`)
    - `%yield_fn`: optional `void ()` (matches `@lml_thread_yield`; used during lazy DWA LUT initialization spin-wait; falls back to atomic `fence seq_cst` spin when `null`)
  - `@lml_exr_yield()` (invokes installed yield hook or `fence seq_cst`)
- **Low-level codec & raw decode primitives**:
  - `@lml_exr_lines_per_block(i32 %comp) -> i32`
  - `@lml_exr_huf_decompress(ptr %src, i64 %src_len, ptr %dst_u16, i64 %dst_count) -> i32`
  - `@lml_exr_wav2d_decode(ptr %buf, i64 %i0, i32 %nx, i32 %ox, i32 %ny, i32 %oy, i16 %mx)`
  - `@lml_exr_piz_decompress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_len, ptr %ch_types, i32 %n_ch, i32 %width, i32 %height) -> i32`
  - `@lml_exr_pxr24_decompress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_len, ptr %ch_types, i32 %n_ch, i32 %width, i32 %height) -> i32`
  - `@lml_exr_dwa_to_linear(i16 %h) -> i16`
  - `@lml_exr_dwa_idct8x8(ptr %data, i32 %zeroed_rows)`
  - `@lml_exr_dwa_decompress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_len, ptr %channels, i32 %n_ch, i32 %width, i32 %height) -> i32`
  - `@lml_exr_decompress_block(i32 %comp, ptr %src, i64 %src_len, ptr %dst, i64 %dst_len, ptr %channels, i32 %n_ch, i32 %width, i32 %height) -> i32`
  - `@lml_exr_decode_raw(ptr %buf, i64 %len, ptr %out_w, ptr %out_h, ptr %out_nch, ptr %out_fmt, ptr %out_pixels_f32) -> i32` (allocates `*out_pixels_f32` in file channel order; free with `@lml_free`)

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.

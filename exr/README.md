# lml-ext/exr

Cross-platform zero-CRT / zero-libc pure LLVM IR **OpenEXR 2.0** decoder and encoder, operating directly on `%struct.LmlImage` from `lml-ext/img`.

- **Spec**: `github:lml-pkg/lml-ext@main#exr`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`), macOS (`arm64`)
- **Dependencies**: `lml/core`, `lml/math`, `lml/compress`, `lml-ext/img` (no dependency on `lml/thread`)

## Supported Features

- **Decoder**:
  - Compression codecs: `NO_COMPRESSION` (`0`), `RLE` (`1`), `ZIPS` (`2`), `ZIP` (`3`), `PIZ` (`4`), `PXR24` (`5`), `DWAA` (`8`), `DWAB` (`9`)
  - Layouts: single-part scanline, level-0 tiled, and multipart (part 0 flat scanline or tiled)
  - All channels must use **1×1 sampling** (`xSampling == ySampling == 1`). Subsampled scanlines, including 2×2 chroma in Y/RY/BY images, are rejected. The reader checks every part header and the complete offset table, including mipmap and ripmap levels it skips.
  - Channel planes follow alphabetical name order regardless of declaration order. Duplicate channel names are rejected. Lossless HALF images retain all 16 bits per sample, including signaling NaN payloads. UINT samples convert to FLOAT and may lose precision above 2²⁴.
  - Pixel types: `UINT` (`0`), `HALF` (`1`), `FLOAT` (`2`); canonical `R`/`G`/`B`/`A` or `Y` mapping plus arbitrary `1..64` channel images
  - Optional parallel scanline chunk decoding via portable runtime hooks (defaults to sequential with zero threading dependency)
- **Encoder**:
  - OpenEXR 2.0 scanline writer with `NO_COMPRESSION` (`0`), `ZIPS` (`2`), and `ZIP` (`3`, 16-scanline blocks)
  - `Half` (`format == 1`) and `Float` output, `1..64` channels (`1 -> Y`, `3 -> B/G/R`, `4 -> A/B/G/R`, others -> `C00..C63`), checked 64-bit growable buffer, and optional `renderTimeSeconds` attribute
  - The input must have a non-null pixel buffer with `byte_len` covering all samples. U8 inputs use one byte per sample and expand to FLOAT on output.

## Multilayer DWAA and DWAB

Use `@lml_exr_dwa_set_global_csc_sort_mode(i32 %mode) -> void` to select how the decoder assigns color transform (CSC) groups to the AC and DC streams.

- **0 (default)** follows OpenEXRCore and visits prefixes in order of first appearance in the alphabetically sorted channel list.
- **1** follows legacy OpenEXR C++ writers such as 3.2.4 and visits prefixes in lexicographic order, starting with the empty prefix.

For channels `A.B, A.G, A.R, B, G, R`, mode 0 decodes layer `A` first and mode 1 decodes the unprefixed RGB group first. The DWA version does not distinguish these orders. Choosing the wrong mode can silently swap layers. Set this process-wide option before decoding and keep it unchanged until all concurrent decodes finish. Pass 0 to restore the default.

## Key Types & APIs

- **Image buffer** (`lml-ext/img`): `%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }`
- **Channel descriptor** (`16` bytes, align `8`): `%struct.LmlExrChannelDesc = type { ptr, i32, i32 }` (`name`, `pixel_type` [`0`=UINT, `1`=HALF, `2`=FLOAT], `p_linear` [`0` or `1`])
- **High-level decode & encode**:
  - `@lml_exr_decode(ptr %buf, i64 %len, ptr %out_img) -> i32`
  - `@lml_exr_encode(ptr %img, ptr %out_buf, ptr %out_len) -> i32` (ZIP compression, uses `@lml_exr_set_default_render_time_sec` value; free `*out_buf` with `@lml_free`)
  - `@lml_exr_encode_with_compression_and_time(ptr %img, i32 %compression, float %render_time, ptr %out_buf, ptr %out_len) -> i32` (`%compression` in `{0=NONE, 2=ZIPS, 3=ZIP}`; `%render_time >= 0.0` writes `renderTimeSeconds`, negative/NaN omits; free `*out_buf` with `@lml_free`)
  - `@lml_exr_set_default_render_time_sec(float %sec)`
- **Portable parallel hooks**:
  - `@lml_exr_set_global_parallel_hooks(ptr %parallel_for_fn, ptr %num_threads_fn, ptr %yield_fn)`
    - `%parallel_for_fn`: `void (i64 %start, i64 %end, i64 %chunk, ptr %worker_fn, ptr %ctx)` where `%worker_fn` is `void (i64 %c0, i64 %c1, i32 %tid, ptr %ctx)` (matches `@lml_parallel_for` from `lml/thread`)
    - `%num_threads_fn`: optional `i32 ()` (matches `@lml_parallel_num_threads`; if `null`, `%parallel_for_fn` is used whenever `n_chunks > 1`)
    - `%yield_fn`: optional `void ()` (matches `@lml_thread_yield`; used during lazy DWA LUT initialization spin-wait; falls back to atomic `fence seq_cst` spin when `null`)
  - `@lml_exr_yield()` (invokes installed yield hook or `fence seq_cst`)
- **Low-level codec & raw decode primitives**:
  - `@lml_exr_lines_per_block(i32 %comp) -> i32`
  - `@lml_exr_huffman_decompress_u16(ptr %src, i64 %src_len, ptr %dst_u16, i64 %dst_count) -> i32`
  - `@lml_exr_wav2d_decode_inplace(ptr %buf, i64 %i0, i32 %nx, i32 %ox, i32 %ny, i32 %oy, i16 %mx)`
  - `@lml_exr_piz_decompress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_len, ptr %ch_types, i32 %n_ch, i32 %width, i32 %height) -> i32`
  - `@lml_exr_pxr24_decompress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_len, ptr %ch_types, i32 %n_ch, i32 %width, i32 %height) -> i32`
  - `@lml_exr_dwa_to_linear(i16 %h) -> i16`
  - `@lml_exr_dwa_idct8x8_inplace(ptr %data, i32 %zeroed_rows)`
  - `@lml_exr_dwa_decompress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_len, ptr %channels, i32 %n_ch, i32 %width, i32 %height) -> i32`
  - `@lml_exr_decompress_block(i32 %comp, ptr %src, i64 %src_len, ptr %dst, i64 %dst_len, ptr %channels, i32 %n_ch, i32 %width, i32 %height) -> i32`
  - `@lml_exr_decode_interleaved_f32_alloc(ptr %buf, i64 %len, ptr %out_w, ptr %out_h, ptr %out_nch, ptr %out_fmt, ptr %out_pixels_f32) -> i32` (always allocates interleaved FLOAT in alphabetical channel order. Free with `@lml_free`. Use `@lml_exr_decode` for native HALF output.)

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.

### EXR part-zero metadata

`%struct.LmlExrMetadata = type { i32, i32, [4 x i32], [4 x i32], [8 x float], float, i32, float }` (84 bytes, align 4). Zero-initialize before writing. Fields: presence mask, source compression, data and display windows (inclusive xMin, yMin, xMax, yMax), chromaticities (xy pairs for R,G,B,white), render time in seconds, samples per pixel, MSE. Mask bits 0 through 5 correspond to fields 2 through 7. Values are copied; there are no borrowed pointers.

- `i32 lml_exr_read_metadata(buf,len,out)` needs the first complete header but no pixel data. It checks required attributes and framing, not the offset table or decodability. Unknown attributes are skipped.
- `i32 lml_exr_read_transforms(buf, len, world_to_camera, world_to_ndc)` checks the same first header. Each output may be null or point to 16 writable `float` values. The return value is -1 for an invalid or truncated header. Otherwise it is a mask of present matrices, even for null outputs (0 for neither, 1 for `worldToCamera`, 2 for `worldToNDC`, 3 for both). Only a 64-byte `m44f` is copied, in file order. Missing or differently typed or sized attributes leave their outputs untouched. A header error leaves both untouched.
- `i32 lml_exr_decode_with_metadata(buf,len,img,out)` shares the existing validated header walk. `out` may be null.
- `i32 lml_exr_encode_with_metadata(img,compression,metadata,out_buf,out_len)` accepts the encoder's existing 0/2/3 compression choices, independently of source compression. Missing windows default to the image rectangle; data extents must match the image. Negative or NaN render times are omitted. Null metadata means defaults. Release successful buffers with `lml_free`.
- `i32 lml_exr_encode_with_transforms(img, compression, metadata, world_to_camera, world_to_ndc, out_buf, out_len)` uses the same compression, metadata and ownership rules. Each matrix pointer is either null to omit that attribute or points to 16 borrowed `float` values in file order. The encoder copies each matrix verbatim as a 64-byte `m44f` attribute named `worldToCamera` or `worldToNDC`. Passing two null pointers produces the same bytes as `lml_exr_encode_with_metadata`. The matrices are separate from the 84-byte metadata structure.

Check for -1 before testing the transform mask. For the other functions above, only consume outputs on success (1).

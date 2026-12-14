# lml-ext/img

Cross-platform zero-CRT / zero-libc image buffer and memory-based codecs for **PNG**, **QOI**, **PFM**, and **Radiance RGBE (`.hdr`)** in pure LLVM IR.

- **Spec**: `github:lml-pkg/lml-ext@main#img`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`), macOS (`arm64`, `x86_64`)
- **Dependencies**: `lml/core`, `lml/math`, `lml/compress`

## Key Types & APIs

- **Image buffer** (`%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }` — `width`, `height`, `nchannels`, `format` [0=U8, 1=Half, 2=Float], `encoding` [0=Linear, 1=sRGB], `colorspace`, `pixels`, `byte_len`):
  - `@lml_img_format_bytes(i32 %fmt) -> i64`
  - `@lml_img_init(ptr %img, i32 %w, i32 %h, i32 %ch, i32 %fmt, i32 %enc) -> i32`
  - `@lml_img_free(ptr %img)`
  - `@lml_img_remap_coords(i32 %x, i32 %y, i32 %w, i32 %h, i32 %wrap, ptr %out_x, ptr %out_y) -> i32`
  - `@lml_img_get_channel(ptr %img, i32 %x, i32 %y, i32 %c, i32 %wrap) -> float`
  - `@lml_img_set_channel(ptr %img, i32 %x, i32 %y, i32 %c, float %val)`
- **Format dispatch**:
  - `@lml_img_decode(ptr %data, i64 %len, ptr %out_img) -> i32` (magic-byte auto-detection for PNG, QOI, PFM, HDR)
  - `@lml_img_encode(ptr %img, i32 %fmt_id, ptr %out_buf, ptr %out_len) -> i32` (`0`=PNG, `1`=QOI, `2`=PFM, `3`=HDR; free `*out_buf` with `@lml_free`)
- **Direct codecs**: `@lml_png_decode` / `@lml_png_encode`, `@lml_qoi_decode` / `@lml_qoi_encode`, `@lml_pfm_decode` / `@lml_pfm_encode`, `@lml_hdr_decode` / `@lml_hdr_encode`
  - **PNG output channels**: Gray (`ct=0`) -> 1ch, RGB/Indexed (`ct=2`/`3`) -> 3ch, Gray+Alpha (`ct=4`, 8-bit/16-bit) -> 4ch RGBA `(Y, Y, Y, A)` with linear alpha, RGBA (`ct=6`) and `tRNS`-active images -> 4ch RGBA with linear alpha.

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.

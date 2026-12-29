# lml-ext/img

Cross-platform zero-CRT / zero-libc image buffer and memory-based codecs for **PNG**, **QOI**, **PFM**, and **Radiance RGBE (`.hdr`)** in pure LLVM IR.

- **Spec**: `github:lml-pkg/lml-ext@main#img`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`), macOS (`arm64`)
- **Dependencies**: `lml/core`, `lml/math`, `lml/compress`

## Key Types & APIs

- **Image buffer** (`%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }` — `width`, `height`, `nchannels`, `format` [0=U8, 1=Half, 2=Float], `encoding` [0=Linear, 1=sRGB], `colorspace`, `pixels`, `byte_len`):
  - `@lml_img_bytes_per_channel(i32 %fmt) -> i64`
  - `@lml_img_init(ptr %img, i32 %w, i32 %h, i32 %ch, i32 %fmt, i32 %enc) -> i32`
  - `@lml_img_validate(ptr %img) -> i32`
  - `@lml_img_free(ptr %img)`
  - `@lml_img_remap_coords(i32 %x, i32 %y, i32 %w, i32 %h, i32 %wrap, ptr %out_x, ptr %out_y) -> i32`
  - `@lml_img_get_channel(ptr %img, i32 %x, i32 %y, i32 %c, i32 %wrap) -> float`
  - `@lml_img_set_channel(ptr %img, i32 %x, i32 %y, i32 %c, float %val)`
- **Format dispatch**:
  - `@lml_img_decode(ptr %data, i64 %len, ptr %out_img) -> i32` (magic-byte auto-detection for PNG, QOI, PFM, HDR)
  - `@lml_img_decode_with_flags(ptr %data, i64 %len, ptr %out_img, i32 %force_linear) -> i32` (same as `@lml_img_decode`; when `%force_linear != 0`, skips sRGB→linear conversion on 16-bit PNGs and tags PNG/QOI output encoding as Linear `0`)
  - `@lml_img_encode(ptr %img, i32 %fmt_id, ptr %out_buf, ptr %out_len) -> i32` (`0`=PNG, `1`=QOI, `2`=PFM, `3`=HDR; free `*out_buf` with `@lml_free`)
- **Direct codecs**: `@lml_png_decode` / `@lml_png_decode_with_flags` / `@lml_png_encode`, `@lml_qoi_decode` / `@lml_qoi_encode`, `@lml_pfm_decode` / `@lml_pfm_encode`, `@lml_hdr_decode` / `@lml_hdr_encode`
  - **PNG output channels**: Gray (`ct=0`) -> 1ch, RGB/Indexed (`ct=2`/`3`) -> 3ch, Gray+Alpha (`ct=4`, 8-bit/16-bit) -> 4ch RGBA `(Y, Y, Y, A)` with linear alpha, RGBA (`ct=6`) and `tRNS`-active images -> 4ch RGBA with linear alpha.

Run `lml decls` in your project to generate exact LLVM IR `declare` signatures.

## Image storage and ownership

`@lml_img_validate` returns 1 for a non-null 40-byte image descriptor with a non-null pixel pointer, positive dimensions and channel count, a supported format and encoding, and enough declared storage. It checks `width × height × nchannels × bytes_per_sample` for overflow against `byte_len`. Callers supplying their own storage must ensure the pointer and length describe a live, tightly packed buffer.

U8 supports Linear and sRGB. **Half and Float require Linear** (`encoding = 0`). Channel 3 is linear alpha whenever there are at least four channels. PNG and QOI encoders reject images with more than four channels. Coordinate wrapping accepts 0 (Black), 1 (Clamp), 2 (Repeat), and 3 (OctahedralSphere). Each octahedral edge crossing mirrors both coordinates. The pattern repeats every two widths and every two heights, including for negative coordinates.

Pass an empty output descriptor to initialization and decoding. Free any previous owned image with `@lml_img_free` before reusing the descriptor. On failure, decoders clear all 40 bytes of a non-null output. On success, the caller owns the image and releases it with `@lml_img_free`.

## Codec behavior

- **PNG** decodes plain and seven-pass Adam7 images. The decoder limits combined IDAT data, filtered scanlines, and expanded pixels to 256 MiB each. The encoder applies the same limits to filtered scanlines and compressed data. The decoder verifies chunk CRCs and the zlib checksum and tolerates unused bytes after the stream.
- **PNG color** uses sRGB when an `sRGB` chunk is present. Otherwise `gAMA=100000` selects Linear. Other gamma values and untagged images default to sRGB. Passing `force_linear != 0` to `@lml_png_decode_with_flags` or `@lml_img_decode_with_flags` overrides those tags to Linear before 16-bit sRGB→linear conversion. The decoder ignores `iCCP` and `cICP`. It stores 16-bit samples as linear Half and lower depths as U8. The encoder writes non-interlaced 8-bit PNGs with `gAMA=100000` for Linear U8 and `sRGB` for other inputs. Alpha stays linear. Two-channel input is exported as Gray+Alpha: the second channel is read as a linear value through the image accessor, not copied as an sRGB byte. This does not change the meaning of generic two-component images.
- **QOI** preserves U8 samples and marks Linear U8 with `colorspace=1`. Half and Float inputs are converted to sRGB U8 with linear alpha.
- **PFM** uses the scale sign to select byte order and applies the scale magnitude in double precision. A CR followed by LF consumes both bytes only when a full raster remains.
- **Radiance HDR** accepts all eight axis orders and sign combinations and returns top-down, left-to-right RGB Float. An omitted `FORMAT=` defaults to RGBE. If present, it must occur once and specify `32-bit_rle_rgbe`. The decoder applies cumulative exposure in double precision. The encoder covers all 255 nonzero RGBE exponents. It writes black for pixels with no channel reaching 2⁻¹²⁸ and clamps bright channels at 255 × 2¹¹⁹.

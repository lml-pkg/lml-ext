# lml-ext ABI & Struct Layouts

`lml-ext` targets **LLVM/Clang 23+** exclusively and follows the target triples, zero-CRT/zero-libc guarantees, and LLVM 23+ IR/lint rules defined in [`lml-std/docs/ABI.md`](https://github.com/lml-pkg/lml-std/blob/main/docs/ABI.md) (modern `memory(...)`, `captures(none)`, `poison`, exact `float` literals, entry-block `alloca` only).

See [API calling contracts](API.md) for ownership, units, failure modes and examples for the renamed functions.

## Runtime Guarantees by Package

| Package | Windows (`x64`/`arm64`) | Linux (`x86_64`/`aarch64`) | macOS (`arm64`) |
|---|---|---|---|
| `lml-ext/gfx` | Zero-CRT (`gdi32.lib`, `user32.lib`) | Static zero-libc | `-nostdlib -lSystem` |
| `lml-ext/img` | Zero-CRT | Static zero-libc | `-nostdlib -lSystem` |
| `lml-ext/exr`, `lml-ext/imgproc`, `lml-ext/linalg`, `lml-ext/ply` | Zero-CRT | Static zero-libc | `-nostdlib -lSystem` |
| `lml-ext/win` | Zero-CRT (`kernel32`, `user32`, `advapi32`, `shcore`, `dwmapi`) | — | — |
| `lml-ext/tray` | Zero-CRT (`user32.lib`, `shell32.lib`) | Dynamic (`"allowCrt": true`, `-lgio-2.0 -lgobject-2.0 -lglib-2.0`) | — |
| `lml-ext/linux` | — | Dynamic (`"allowCrt": true`, `-lc`, POSIX libc only, no GLib/GTK) | — |
| `lml-ext/cairo` | — | Dynamic (`"allowCrt": true`, `-lcairo -lpango-1.0 -lpangocairo-1.0 -lgobject-2.0`) | — |
| `lml-ext/portal` | — | Dynamic (`"allowCrt": true`, `-lgio-2.0 -lgobject-2.0 -lglib-2.0`) | — |
| `lml-ext/secret` | — | Dynamic (`"allowCrt": true`, `-lgio-2.0 -lgobject-2.0 -lglib-2.0`) | — |
| `lml-ext/wayland` | — | Dynamic (`"allowCrt": true`, `-lwayland-client`) | — |

## Shared Struct Layouts (LP64 / LLP64)

| Package | Type | Definition | Size |
|---|---|---|---|
| `lml-ext/gfx` | `%struct.LmlRect` | `{ i32, i32, i32, i32 }` (`left`, `top`, `right`, `bottom`) | 16 B |
| `lml-ext/gfx` | `%struct.LmlWorkArea` | `{ i32, i32, i32, i32, float, i32 }` (`left`, `top`, `right`, `bottom`, `scale`, `valid`) | 24 B |
| `lml-ext/gfx` | `%struct.LmlCanvas` | `{ ptr, i32, i32, i32, i32, i32, i32, i32 }` (`pixels`, `w`, `h`, `stride`, `clip_l`, `clip_t`, `clip_r`, `clip_b`) | 40 B |
| `lml-ext/gfx` | `%struct.LmlDib` | `{ ptr, ptr, ptr, ptr, i32, i32 }` (`mem_dc`, `bmp`, `old_bmp`, `bits`, `w`, `h`) | 40 B |
| `lml-ext/gfx` | `%struct.LmlFontSpec` | `{ ptr, float, i32 }` (`face_w`, `dip_size`, `weight`) | 16 B |
| `lml-ext/gfx` | `%struct.LmlFontSet` | `{ i32, [8 x ptr] }` (`dpi`, `fonts[8]`) | 72 B |
| `lml-ext/gfx` | `%struct.LmlFontCache` | `{ i32, i32, [4 x %struct.LmlFontSet] }` (`count`, `spec_count`, `slots[4]` in MRU-to-LRU order) | 296 B |
| `lml-ext/img` | `%struct.LmlImage` | `{ i32, i32, i32, i32, i32, i32, ptr, i64 }` (`width`, `height`, `nchannels`, `format`: `0`=U8/`1`=Half/`2`=Float, `encoding`: `0`=Linear/`1`=sRGB, `colorspace`, `pixels`, `byte_len`) | 40 B |
| `lml-ext/exr` | `%struct.LmlExrChannelDesc` | `{ ptr, i32, i32 }` (`name`, `pixel_type` [0 UINT, 1 HALF, 2 FLOAT], `p_linear` [0 or 1]) | 16 B |
| `lml-ext/exr` | `%struct.LmlExrMetadata` | `{ i32, i32, [4 x i32], [4 x i32], [8 x float], float, i32, float }` ([fields and mask](../exr/README.md#exr-part-zero-metadata)) | 84 B |
| `lml-ext/color`, `lml-ext/sampling` | `%struct.LmlVec2f` | `{ float, float }` (`x`, `y`) | 8 B |
| `lml-ext/color` | `%struct.LmlColorSpace` | Four xy pairs followed by two `%struct.LmlMat3` matrices (XYZ from RGB and its inverse) | 104 B |
| `lml-ext/sampling` | `%struct.LmlLinearWeights` | `{ float, float, float, float, float }` (scaled left, right, sum, left², right²; align 4) | 20 B |
| `lml-ext/sampling` | `%struct.LmlLinearWeightsd` | `{ double, double, double, double, double }` (same fields; align 8) | 40 B |
| `lml-ext/sampling` | `%struct.LmlPiecewiseConstant1D` | `{ ptr, ptr, float, float, float, i32 }` (weights, CDF, min, max, integral, count) | 32 B |
| `lml-ext/nanovdb` | `%struct.LmlNanoVDBGrid` | [Owned grid](../nanovdb/README.md), 8-byte alignment | 112 B |
| `lml-ext/nanovdb` | `%struct.LmlNanoVDBAccessor` | Per-thread cache borrowing a grid, 8-byte alignment | 72 B |
| `lml-ext/ptex` | `%struct.LmlPtex` | [Owned texture and lazy face cache](../ptex/README.md), 8-byte alignment | 112 B |
| `lml-ext/imgproc` | `%struct.LmlMIPMap` | `{ i32, i32, i32, float, ptr }` (`n_levels`, `wrap_mode`, `filter_mode`, `max_aniso`, `levels`) | 24 B |
| `lml-ext/linalg` | `%struct.LmlVec3f` | `{ float, float, float }` (`x`, `y`, `z`) | 12 B |
| `lml-ext/linalg` | `%struct.LmlBounds3f` | `{ %struct.LmlVec3f, %struct.LmlVec3f }` (minimum, maximum) | 24 B |
| `lml-ext/linalg` | `%struct.LmlMat3` | `{ [9 x float] }` (row-major) | 36 B |
| `lml-ext/linalg` | `%struct.LmlMat4` | `{ [4 x <4 x float>] }` (four SIMD rows, 16-byte alignment) | 64 B |
| `lml-ext/linalg` | `%struct.LmlTransform` | `{ %struct.LmlMat4, %struct.LmlMat4 }` (forward matrix, inverse matrix, 16-byte alignment) | 128 B |
| `lml-ext/ply` | `%struct.LmlPlyMesh` | `{ i32, i32, ptr, ptr, ptr, ptr }` (`n_verts`, `n_tris`, `p`, `n`, `uv`, `indices`) | 40 B |
| `lml-ext/ply` | `%struct.LmlPlyTriQuadMesh` | `{ i32, i32, ptr, ptr, ptr, i32, i32, ptr, i32, i32, ptr, i32, i32, ptr }` (`n_verts`, `v_cap`, `p`, `n`, `uv`, `n_tri_idx`, `tri_cap`, `tri_indices`, `n_quad_idx`, `quad_cap`, `quad_indices`, `n_face_idx`, `fi_cap`, `face_indices`) | 80 B |
| `lml-ext/cairo` | `%struct.LmlCairoSurface` | `{ ptr, ptr, i32, i32, i32 }` (`surf`, `cr`, `w`, `h`, `dpi`: `96..384` for `scale = dpi / 96.0`; `1..4` accepted as legacy integer scale) | 32 B |
| `lml-ext/win` | `%struct.LmlPoint` | `{ i32, i32 }` (`x`, `y`) | 8 B |
| `lml-ext/tray` | `%struct.LmlTray` | `{ ptr, i32, i32, i32, i32, ptr, [128 x i16] }` (Windows `NOTIFYICONDATAW` state) | 288 B |
| `lml-ext/tray` | `%struct.LmlTrayMenuItem` | `{ i32, i32, ptr }` (`id`, `is_sep`, `label_u8` — Linux DBusMenu) | 16 B |

## Image storage and validation

The image codecs, EXR and image processing packages share the 40-byte `%struct.LmlImage` layout. The additive API `i32 @lml_img_validate(ptr %img)` reads the descriptor and returns 1 on success or 0 on failure. It checks all of the following conditions.

- The descriptor and `pixels` are non-null. Width, height, channel count and `byte_len` are positive.
- U8 accepts Linear or sRGB. Half and Float require Linear. Unsupported format and encoding values fail validation.
- `byte_len` at offset 32 covers at least `width × height × nchannels × bytes_per_sample` bytes. U8, Half and Float use 1, 2 and 4 bytes per sample respectively. The validator rejects multiplication overflow.

Callers supplying storage must keep the buffer live and accurately report its capacity. Pixels are tightly packed and interleaved. Validation cannot verify the allocation behind a pointer. Release owned images with `@lml_img_free`.

`lml_img_init` allocates up to 64 channels. `lml_img_average` also accepts validated external images with more channels. Its optional output must be a separate array of at least `nchannels` floats. It accumulates each channel in double precision and computes the overall mean before rounding the channel means to floats.

### MIPMap ownership

`levels` at offset 16 points to an array of `n_levels` image descriptors. Wrap modes are 0 Black, 1 Clamp, 2 Repeat and 3 Octahedral. Filter modes are 0 Point, 1 Bilinear, 2 Trilinear and 3 EWA. Pass a separate empty descriptor to `@lml_mipmap_init`. The pyramid owns its levels independently of the source. Call `@lml_mipmap_free` before reusing the descriptor.

### OpenEXR DWA channel ordering

`void @lml_exr_dwa_set_global_csc_sort_mode(i32 %mode)` selects how DWAA and DWAB decoders assign color transform groups to AC and DC streams. Mode 0 (default) follows OpenEXRCore, visiting layer prefixes in order of first appearance in the alphabetically sorted channel list. Mode 1 follows legacy OpenEXR C++ writers, sorting prefixes lexicographically with the empty prefix first.

The stream version does not identify the ordering. A mismatch can silently swap layers. Set this process-wide option before decoding, keep it unchanged while any decode is active, and pass 0 to restore the default.

## PLY buffers and ownership

Both mesh types use 8-byte alignment. Positions (`p`) and optional normals (`n`) contain three floats per vertex. Optional texture coordinates (`uv`) contain two. Triangle meshes store three `i32` vertex indices per triangle.

In a mixed mesh, `n_tri_idx` and `n_quad_idx` count individual indices. Divide by 3 and 4 respectively to obtain face counts. The index pointers are at offsets 40 and 56. A file quad in perimeter order `0,1,2,3` uses bilinear order `0,1,3,2` in memory. Optional `face_indices` at offset 72 stores one `i32` ID per face, triangles first and quads second. Conversion to triangles duplicates each quad ID for its two triangles.

The file readers `@lml_ply_read_file_with_flags` and `@lml_ply_triquad_read_file_with_flags` take `(ptr path, ptr out_mesh, i32 flags)` and return 1 on success or 0 on failure. Flag value 0 preserves the corresponding ordinary reader's behavior. Value 1 retains only triangles and quads and fails if none remain. Other values fail. The triangle-only reader still splits retained quads. The mixed reader keeps them in bilinear order and stores IDs only for retained faces. Discarded lists must contain complete, correctly typed values, but their unused indices need not refer to vertices.

Read into fresh or empty storage. Failed reads leave the destination unchanged. Release successful reads with `@lml_ply_free` or `@lml_ply_triquad_free` as appropriate.

## Dynamic Linux Startup Contract (`@lml_linux_save_startup`)

Static zero-libc Linux binaries enter at `_start` and pass `(argc, argv, envp)` from the kernel stack into `@lml_linux_save_startup(i64 %argc, ptr %argv, ptr %envp)` (from `lml/core`).

Dynamic Linux executables linked via `clang` (`"allowCrt": true`, including any app depending on `lml-ext/linux`, `cairo`, `tray`, `portal`, `secret`, or `wayland`) enter at C `main(i32 %argc, ptr %argv, ptr %envp)` instead of `_start`. Callers that rely on `lml/core` startup globals (`@lml_os_argc`, `@lml_os_argv`, `@lml_os_envp`) or override the environment seen by `lml/fs` (e.g. `XDG_CONFIG_HOME` / `XDG_RUNTIME_DIR` for `lml-ext/linux` IPC and autostart) should invoke `@lml_linux_save_startup` at the beginning of `main` (see `tests/test_linux_dyn.ll`). When `@lml_os_envp` is not populated, `lml/fs` falls back to `@environ` / `/proc/self/environ`.

## Thread Safety & Reentrancy

- **Single-threaded UI/main-thread initialization**: The following modules perform non-atomic lazy global initialization or maintain process-wide global state and MUST be invoked from a single UI/main thread (or externally synchronized):
  - `lml-ext/gfx` (`gfx_win.ll`): `@g_lml_icon_checked`, `@g_lml_icon_fluent` (`@lml_icon_font_family`, `@lml_font_cache_borrow`).
  - `lml-ext/win` (`win.ll`): `@g_lml_ux_loaded`, `@g_lml_ux_set_mode`, `@g_lml_ux_flush`, `@g_lml_ux_applied` (`@lml_theme_set_menu_dark`).
  - `lml-ext/cairo` (`cairo.ll`): `@g_cairo_meas_surf`, `@g_cairo_meas_cr` (`@lml_cairo_measure_text_*` with `cr == null`, `@lml_cairo_shutdown`).
  - `lml-ext/portal` (`portal.ll`): shared GDBus session connection `@g_conn` and Settings (`color-scheme`, `accent-color`), GlobalShortcuts, and RemoteDesktop v2 state.
- **Wayland synchronous clipboard reads (`lml-ext/wayland`)**: `@lml_wl_clipboard_read_u8_alloc` and `@lml_wl_clipboard_capture_trigger_u8_alloc` open a temporary `wl_display_connect(NULL)` connection and block on the offer pipe (up to 300 ms idle / 1000 ms overall deadline). If the calling process itself owns the Wayland selection on the same thread's event loop, the event loop cannot service the compositor's `send` request synchronously and the read will time out and return `null`; check local ownership first or run capture off the UI thread.
- **Pure value / stateless packages**: `lml-ext/gfx` (`gfx_canvas.ll`, `gfx_place.ll`) and `lml-ext/img` (`img.ll`, `png.ll`, `pfm_qoi_hdr.ll`) hold no mutable global state and are safe to call concurrently on distinct `%struct.LmlCanvas` / `%struct.LmlImage` instances.

## Public API Coverage Notes

- **`lml-ext/img`**: `@lml_img_bytes_per_channel`, `@lml_img_init`, `@lml_img_free`, `@lml_img_remap_coords`, `@lml_img_get_channel`, `@lml_img_set_channel`, `@lml_img_decode`, `@lml_img_decode_with_flags`, `@lml_img_encode`, plus direct codecs `@lml_png_{decode,decode_with_flags,encode}` (Gray+Alpha `ct=4`, 8-bit & 16-bit, expands to 4-channel RGBA `(Y, Y, Y, A)` with linear alpha; `force_linear != 0` bypasses sRGB→linear conversion on 16-bit PNGs and tags PNG/QOI output encoding as Linear `0`), `@lml_qoi_{decode,encode}`, `@lml_pfm_{decode,encode}`, `@lml_hdr_{decode,encode}`.
- **`lml-ext/portal`**: Settings (`@lml_portal_color_scheme_dark`, `@lml_portal_watch_color_scheme`, `@lml_portal_accent_color_rgb`, `@lml_portal_watch_accent_color`), GlobalShortcuts (`@lml_portal_shortcuts_start`), RemoteDesktop v2 (`@lml_portal_rd_start`, `@lml_portal_rd_is_ready`, `@lml_portal_rd_send_key`, `@lml_portal_rd_send_ctrl_key`, `@lml_portal_rd_release_modifiers`), and lifecycle teardown (`@lml_portal_stop`).
- **`lml-ext/secret`**: `@lml_secret_load` (supports 0-length secrets; returns `0` if secret length `>= cap` to prevent silent truncation), `@lml_secret_save`, `@lml_secret_delete` (returns `1` only when absent or deleted without an interactive prompt; `0` on D-Bus error or prompt required).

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

### EXR part-zero metadata

`%struct.LmlExrMetadata = type { i32, i32, [4 x i32], [4 x i32], [8 x float], float, i32, float }` (84 bytes, align 4). Zero-initialize before writing. Fields: presence mask, source compression, data and display windows (inclusive xMin, yMin, xMax, yMax), chromaticities (xy pairs for R,G,B,white), render time in seconds, samples per pixel, MSE. Mask bits 0 through 5 correspond to fields 2 through 7. Values are copied; there are no borrowed pointers.

- `i32 lml_exr_read_metadata(buf,len,out)` needs the first complete header but no pixel data. It checks required attributes and framing, not the offset table or decodability. Unknown attributes are skipped.
- `i32 lml_exr_read_transforms(buf, len, world_to_camera, world_to_ndc)` checks the same first header. Each output may be null or point to 16 writable `float` values. The return value is -1 for an invalid or truncated header. Otherwise it is a mask of present matrices, even for null outputs (0 for neither, 1 for `worldToCamera`, 2 for `worldToNDC`, 3 for both). Only a 64-byte `m44f` is copied, in file order. Missing or differently typed or sized attributes leave their outputs untouched. A header error leaves both untouched.
- `i32 lml_exr_decode_with_metadata(buf,len,img,out)` shares the existing validated header walk. `out` may be null.
- `i32 lml_exr_encode_with_metadata(img,compression,metadata,out_buf,out_len)` accepts the encoder's existing 0/2/3 compression choices, independently of source compression. Missing windows default to the image rectangle; data extents must match the image. Negative or NaN render times are omitted. Null metadata means defaults. Release successful buffers with `lml_free`.
- `i32 lml_exr_encode_with_transforms(img, compression, metadata, world_to_camera, world_to_ndc, out_buf, out_len)` uses the same compression, metadata and ownership rules. Each matrix pointer is either null to omit that attribute or points to 16 borrowed `float` values in file order. The encoder copies each matrix verbatim as a 64-byte `m44f` attribute named `worldToCamera` or `worldToNDC`. Passing two null pointers produces the same bytes as `lml_exr_encode_with_metadata`. The matrices are separate from the 84-byte metadata structure.

Check for -1 before testing the transform mask. For the other functions above, only consume outputs on success (1).

### `lml-ext/color`

Linear RGB, CIE XYZ and Bradford white balance. See the [package ABI and usage](../color/README.md).

### `lml-ext/sampling`

Monte Carlo sampling, inverse CDFs, and scalar and SIMD low-discrepancy sequences. See the [package ABI and usage](../sampling/README.md).

### `lml-ext/nanovdb`

NanoVDB 32.x sparse grids, ZIP, read accessors and trilinear interpolation. See the [package ABI and usage](../nanovdb/README.md).

### `lml-ext/ptex`

Ptex v1 quad/triangle textures, lazy tile decoding and UV filters. See the [package ABI and usage](../ptex/README.md).

### `lml-ext/linalg`

`lml_bounds3_intersects_ray(bounds, origin, invDirection, tMax, signMask)`
returns `i32` 0 or 1. Pass the reciprocal ray direction and set bits 0, 1
and 2 for negative X, Y and Z directions. Entry at exactly `tMax` is excluded.
Both precisions handle finite slab offsets that overflow the coordinate type
and rescale the interval if the exit time would lose precision near zero.
Surface area uses the original thin dimensions even if another extent overflows.

The Perlin lattice repeats every 256 units on each axis, including at large
finite coordinates. A non-finite coordinate returns zero. Cubic Bézier evaluation
preserves constant coordinates and computes the optional derivative with
respect to the parameter in [0, 1].

### `lml-ext/mesh`

Loop subdivision, smooth normals, longest-edge refinement and image displacement. See the [package ABI and usage](../mesh/README.md).

## Opt-in FP32 arithmetic

Use the precision-based symbols below. This version no longer exports the
earlier compatibility aliases. Update declarations and rebuild callers when
upgrading the package.

These are separate symbols; they do not change a process-wide setting, the
shared layouts above, or the arithmetic of existing callers. The reference is
[pbrt-v4](https://github.com/mmp/pbrt-v4) with `Float = float`. The adapted
formulas in `imgproc`, `linalg` and `sampling` are based on its `util/image.h`,
`mipmap.cpp`, `math.h`, `vecmath.h`, `transform.cpp`, `sampling.h` and
`lowdiscrepancy.h` (Copyright 1998–2020 Matt Pharr, Wenzel Jakob and Greg
Humphreys; [Apache-2.0](../LICENSES/Apache-2.0.txt)).

* **imgproc:** pair `lml_mipmap_init_f32` with `lml_mipmap_lookup_rgb_f32`,
  `lml_mipmap_lookup_scalar_f32`, or `lml_mipmap_lookup_ewa_f32` (force EWA).
  Pass UV coordinates and derivatives in normalized units, **without** an
  external LOD bias or aspect correction. The `_f32` path uses sequential
  FP32 reduction, v4's EWA table, FP32 weighted sums and level interpolation.
  For a scalar lookup, texel fetches read channel 0; bilerp averages RGB or
  reads RGBA alpha. `lml_img_bilerp_rgb_f32` and `lml_img_bilerp_channel_f32`
  operate on a single image. Storage and release functions are unchanged.
  For extreme HDR data prefer the original API: a finite normalized value
  need not imply a finite FP32 numerator.
* **linalg:** the `_compensated` variants of `lml_mat{3,4}_{mul,invert}`,
  `lml_xform_{mul,look_at}`, `lml_mat4_swaps_handedness`, `lml_vec3_cross`,
  `lml_{diff,sum}_of_products` and `lml_quadratic` use compensated FP32
  operations. A portable fused multiply-add emulates the single binary32
  rounding with wider temporaries. If the second product overflows or
  enters the subnormal range, the product pair uses exact widened products
  and a final FP32 rounding. Matrix accumulation remains in FP32.
  `lml_vec3_{len,normalize}_f32`, `lml_angle_between_unit_vectors_rad_f32`,
  `lml_octahedral_decode_f32` and `lml_xform_rotate_deg_f32` and `lml_xform_perspective_fov_deg_f32` use
  FP32 intermediates. For squared lengths outside the binary32 range use
  the wider variants. The compensated FP32 inverse can retry using the
  scaled FP64 elimination path. Orientation can retry in FP64. When the
  compensated FP32 discriminant is zero, subnormal or non-finite, the
  quadratic solver recomputes the roots in FP64 before rounding to FP32.
* **Perspective transforms:** the constructors require a field of view
  strictly between 0 and 180 degrees and finite planes with `0 < near < far`.
  They build the inverse directly from the scale and depth coefficients.
  Invalid parameters or unrepresentable coefficients yield identity.
* **View transforms:** the look-at constructors invert the 3×3 camera
  basis independently of translation. The compensated FP32 path uses a
  wider length when a squared length loses range. A degenerate basis or
  unrepresentable translation yields identity.
* **Matrix inverse validity:** compensated 3×3 and 4×4 inverses stage the
  result and check the absolute row sums of `I - A*X` in double precision
  (maximum `2^-10` for FP32 results and `2^-30` for FP64). On failure
  they return 0 without writing the destination. The FP64 inverse and
  orientation test use positive row scales; orientation only inspects the
  linear 3×3 part. This is a numerical check, not an exact rank test.
* **sampling:** `lml_pc1d_init_f32_sequential` accumulates `(abs(value) * span) / n` in
  FP32 and shares the existing sample, PDF and release operations. For extreme
  ranges, all three constructors use the [scaled CDF fallback](../sampling/README.md#piecewise-constant-range-handling).
  `lml_radical_inverse_indexed_f32` and `lml_owen_scrambled_radical_inverse_indexed_f32`
  use a binary32 scale with the unsigned 64-bit digit-reversal limit.

## FP64 APIs

Separate `_f64` entry points provide full IEEE-754 `double` precision without changing
existing FP32 layouts or callers. All compensated matrix/vector operations use pure
Zero-CRT Veltkamp/Dekker `TwoProd` + `TwoSum` (no `llvm.fma.f64` CRT symbol).

* **linalg:** `vecmath_f64.ll` (`%struct.LmlVec3d`, `%struct.LmlBounds3d`, `%struct.LmlFramed`),
  `matrix_f64.ll` (`%struct.LmlMat3d`, `%struct.LmlMat4d`, `%struct.LmlTransformd`), and
  `noise_splines_f64.ll` (`lml_perlin_noise3_f64`, `lml_eval_cubic_bezier_f64`).
* **sampling:** `sampling_f64.ll` (`%struct.LmlVec2d`, `%struct.LmlPiecewiseConstant1Dd`,
  `lml_sampling_sincos_f64`, `lml_balance_heuristic_f64`, geometric samplers/PDFs,
  linear/bilinear samplers/inversions, `lml_pc1d_*_f64`), `sequences.ll`
  (`lml_sobol_sample_f64`, `lml_sobol_sample_prepared_block8_f64`,
  `lml_halton_scrambled_radical_inverse*_f64`) and `sequences_f64.ll`
  (`lml_radical_inverse_indexed_f64`, `lml_owen_scrambled_radical_inverse_indexed_f64`,
  `lml_get_pmj02bn_sample_f64`,
  `lml_bluenoise_unorm_f64`).
* **color:** `color_f64.ll` (`lml_color_matrices_f64`).
* **imgproc:** `mipmap_f64.ll` (`lml_img_bilerp_{channel,rgb}_f64`,
  `lml_mipmap_lookup_{rgb,ewa,scalar}_f64` wrapping FP32/U8 pyramid storage, and native
  FP64 `lml_aces_filmic_fit_f64`).
* **nanovdb:** thin FP64 wrappers in `nanovdb.ll`
  (`lml_nanovdb_world_to_index_{point,vector}_f64`,
  `lml_nanovdb_sample_trilinear_{world,index,index_with_accessor}_f64`).

# Extension API: calling contracts

[Full module reference](api/README.md) — signatures, contracts, targets, source and test links.

This guide covers the renamed entry points. See [ABI and layouts](ABI.md) for
field offsets and target support. The LLVM types are unchanged; update both
declarations and calls, then rebuild against the matching standard library and
extensions. No compatibility aliases are provided.

## PLY and [mesh processing](../mesh/README.md)

These functions cannot be selected by pointer type alone. The first two both
have type `i32 (ptr)` and **replace** the mesh's normal array. Check for success
(1) and reload any pointers into changed storage.

| Function | Required input and effect |
|---|---|
| `lml_ply_triquad_compute_smooth_normals` | A `LmlPlyTriQuadMesh`, including its separate triangle and quad index fields. |
| `lml_ply_triangle_mesh_compute_smooth_normals` | A `LmlPlyMesh` with triangle indices only. This layout is not interchangeable with the one above. |
| `lml_ply_triquad_triangulate_inplace` | Replace indices in a mixed mesh. The object still uses the mixed layout. |
| `lml_mesh_smooth_normals_alloc` | Borrow packed vertices and triangle indices. Pass an index count, not a triangle count. Free the returned normal array with `lml_free`. |
| `lml_mesh_refine_triquad_inplace` | Requires exclusive access to the mixed mesh. Can reallocate its buffers. |
| `lml_mesh_displace_triquad_from_image_inplace` | Refine and modify the mixed mesh, not the borrowed image. Requires UVs. |

If refinement or displacement fails, discard the partial result. Release a mixed
mesh with `lml_ply_triquad_free`, not the triangle-only `lml_ply_free`.

## [NanoVDB](../nanovdb/README.md)

| Function | Coordinate space and storage |
|---|---|
| `lml_nanovdb_world_bounds_f64` | Write two arrays of **three doubles each**, not two FP32 vectors. |
| `lml_nanovdb_world_to_index_point` | Transform a position including the translation. |
| `lml_nanovdb_world_to_index_vector` | Transform a direction without translation. |
| `lml_nanovdb_sample_trilinear_world` | Supply a world-space point. Do not convert it to index space first. |
| `lml_nanovdb_sample_trilinear_index` | Supply index coordinates. |
| `lml_nanovdb_sample_trilinear_index_with_accessor` | Supply index coordinates and a per-thread accessor that borrows the grid. |
| `lml_nanovdb_sample_trilinear_prevalidated_f32` | Supply scalar index coordinates, a private initialized accessor, a validated float grid, its backing bytes and the matching length. Keep all of them alive. |
| `lml_nanovdb_max_nonnegative_in_index_box` | Inclusive integer index bounds. Returns a scalar maximum with a floor of zero, not the coordinates of a corner. |

## [Sampling](../sampling/README.md)

- `lml_sample_exponential_with_inv_rate` multiplies by the **reciprocal** rate after clamping the draw to `[0, 1 − 2⁻²⁴]`. For a rate of 4 and a draw of 0.5, pass `(0.5, 0.25)` here, or `(0.5, 4.0)` to `lml_sample_exponential`.
- `lml_sample_uniform_triangle_barycentric` returns three weights, not an XYZ point. Interpolate the vertices with those weights.
- `lml_sobol_sample_prepared_block8` requires the 32-byte-aligned transposed and bit-reversed table from `lml_sobol_prepare8`. Block 1 selects dimensions 8–15 of **one** sample.
- `lml_radical_inverse_indexed`, `lml_owen_scrambled_radical_inverse_indexed` and `lml_owen_scrambled_radical_inverse_indexed_f32` take a prime-table index, not the base. `lml_owen_scrambled_radical_inverse_base3_f32` fixes the base at 3 and takes no prime index.
- `lml_bluenoise_texel_u16` reads the raw 16-bit texel. `lml_bluenoise_unorm_f32` scales by 1/65535, so a result of exactly 1 is possible.

## Linear algebra and [color](../color/README.md)

| Function | Meaning |
|---|---|
| `lml_angle_between_unit_vectors_rad`, `lml_angle_between_unit_vectors_rad_f32` | Inputs must already be normalized. The result is in radians. |
| `lml_xform_rotate_deg`, `lml_xform_rotate_deg_f32` | The rotation angle is in degrees. Convert a radian result before passing it here. |
| `lml_xform_perspective_fov_deg`, `lml_xform_perspective_fov_deg_f32` | Supply the field of view in degrees, not its half-angle. |
| `lml_orthonormal_basis_from_unit_vector` | Supply one unit vector; the outputs are the other two basis vectors. |
| `lml_frame_from_unit_z` | Supply a normalized Z axis, not an arbitrary direction. |
| `lml_bounds3_longest_axis` | Returns the axis index (0, 1 or 2), not its length. |
| `lml_perlin_noise3` | Evaluate Perlin noise at a 3D position. |
| `lml_color_rgb_conversion_matrix` | Construct a conversion matrix between RGB spaces. Does not transform a pixel. |
| `lml_color_white_balance_matrix` | Construct a chromatic adaptation matrix from two xy white points. |
| `lml_aces_filmic_fit` | Apply a fitted tone curve to one component, not a full ACES color pipeline. |

## [OpenEXR](../exr/README.md), images and [Ptex](../ptex/README.md)

| Function | Meaning |
|---|---|
| `lml_exr_decode_interleaved_f32_alloc` | On success (1), free the returned pixels with `lml_free`. Even HALF sources yield FP32 values in sorted channel order: B, G, R for a plain RGB file. |
| `lml_exr_huffman_decompress_u16` | The destination count is in 16-bit elements, not bytes. |
| `lml_exr_wav2d_decode_inplace` | The inverse wavelet transform overwrites the strided input buffer. |
| `lml_exr_dwa_idct8x8_inplace` | Overwrite one 8×8 coefficient block with the inverse transform. |
| `lml_img_bytes_per_channel` | U8, HALF and FLOAT occupy 1, 2 and 4 bytes per channel. Multiply by the channel count for packed pixel size. |
| `lml_img_resize_ceil_pow2` | Round each dimension up independently. An existing power of two stays unchanged. |
| `lml_mipmap_lookup_scalar`, `lml_mipmap_lookup_scalar_f32` | Both return one float. The suffix selects [FP32 arithmetic](ABI.md#opt-in-fp32-arithmetic), not the number of output channels. |
| `lml_ptex_eval_scalar` | Return one filtered value rather than an RGB triple. |
| `lml_ptex_face_resolution` | Write the U and V resolutions through two output pointers. |
| `lml_ptex_get_face_constant` | Read a range of channels from the face's constant data. Use the status before reading the output. |

### Shared settings

Set these before starting concurrent work. Keep callbacks alive until all users
finish. Changing one module's settings is not a per-file override.

| Function | Scope and reset |
|---|---|
| `lml_exr_set_default_render_time_sec` | Persistent default for `lml_exr_encode`. Pass −1 to omit the attribute, or use `lml_exr_encode_with_compression_and_time` for an individual file. |
| `lml_exr_dwa_set_global_csc_sort_mode` | Set 1 for legacy C++ layer order or 0 for the Core default. The wrong choice can swap layers. Do not change during decode. |
| `lml_exr_set_global_parallel_hooks` | Shared EXR dispatch, thread-count and yield callbacks. Pass three nulls to reset. |
| `lml_imgproc_set_global_parallel_hooks` | Shared image dispatch and thread-count callbacks. Pass two nulls to restore sequential execution. |
| `lml_ptex_set_global_yield_hook` | Shared wait callback for lazy face decoding. Do not re-enter the reader. Pass null to reset. |

## [Graphics](../gfx/README.md) and desktop integration

- `lml_gfx_srgb24_relative_luminance` takes packed sRGB `0xRRGGBB`, not a linear RGB vector.
- On Windows, `lml_font_cache_borrow` returns a cache-owned `HFONT`. Do not delete it or retain it across cache changes. `lml_gfx_draw_text_w` and `lml_gfx_measure_text_w` use a device context and UTF-16 text.
- `lml_win_system_dpi_scale` returns system DPI divided by 96, not per-monitor DPI. `lml_win_system_icon_sizes_px` writes small and large pixel sizes. `lml_tray_register_taskbar_created_message` registers the Windows `TaskbarCreated` message.
- `lml_tray_linux_set_scroll_callback` installs the Linux tray scroll handler.
- [Wayland](../wayland/README.md): `lml_wl_clipboard_read_u8_alloc` and `lml_wl_clipboard_capture_trigger_u8_alloc` return owned UTF-8 buffers. Release each with `lml_free`, including any previous snapshot returned even when capture fails.

## Maintaining the reference

Keep the `; API:` line immediately above each public definition up to date.
With a sibling checkout of `lml`, run `python3 ../lml/tools/api.py . --write`,
then `python3 ../lml/tools/api.py .` and the actual tests. The checker records
static calls, not runtime coverage. [Scope and limits](https://github.com/lml-pkg/lml/blob/main/tools/README.md).

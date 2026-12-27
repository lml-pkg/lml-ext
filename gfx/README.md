# lml-ext/gfx

Portable software SDF 2D canvas, color math, and window placement math, with Windows GDI double-buffering and multi-DPI font rendering.

- **Spec**: `github:lml-pkg/lml-ext@main#gfx`
- **Platforms**: Windows, Linux, macOS (`gfx_canvas.ll`, `gfx_place.ll`); Windows adds `gfx_win.ll` (`gdi32.lib`, `user32.lib`)
- **Dependencies**: `lml/core` (`github:lml-pkg/lml-std@main#core`)

## Portable Canvas & Placement (`gfx_canvas.ll`, `gfx_place.ll`)

- **Types**: `%struct.LmlCanvas` (40 B), `%struct.LmlRect` (16 B), `%struct.LmlWorkArea` (24 B)
- **Color & sRGB**: `@lml_color_to_colorref`, `@lml_color_scaled`, `@lml_color_over`, `@lml_blend_pixel`, `@lml_gfx_srgb_u8_to_linear_clamped` (clamps the `i32` input to 0–255 before lookup), `@lml_gfx_srgb24_relative_luminance`
- **Drawing**: `@lml_rounded_box_sdf`, `@lml_canvas_init`, `@lml_canvas_set_clip`, `@lml_canvas_reset_clip`, `@lml_canvas_clear`, `@lml_canvas_fill_rect`, `@lml_canvas_fill_rrect`, `@lml_canvas_stroke_rrect`, `@lml_canvas_fill_circle`, `@lml_canvas_stroke_circle`
- **Placement**: `@lml_point_in_rect`, `@lml_place_shift_into`, `@lml_place_center`, `@lml_place_near_point`

## Windows GDI Backend (`gfx_win.ll`)

- **Types**: `%struct.LmlDib`, `%struct.LmlFontSpec`, `%struct.LmlFontSet`, `%struct.LmlFontCache`
- **32-bit top-down DIB**: `@lml_dib_init`, `@lml_dib_destroy`, `@lml_dib_ensure`, `@lml_dib_begin_canvas`, `@lml_dib_present`
- **Fonts & ClearType text**: `@lml_icon_font_family`, `@lml_font_create`, `@lml_font_cache_init` / `_destroy` / `_get`, `@lml_gfx_measure_text_w`, `@lml_gfx_draw_text_w`, `@lml_draw_glyph`

For Linux Cairo/Pango rendering, pair `lml-ext/gfx` with [`lml-ext/cairo`](../cairo/README.md).

## Canvas and GDI lifetimes

- Supply storage for at least (height − 1) × stride + width 32-bit pixels. Null storage, nonpositive dimensions or a stride smaller than the width produce an empty canvas. Stride counts pixels.
- Use the DIB on one thread. After GDI drawing, call `@lml_dib_begin_canvas` before each new period of CPU access to flush pending GDI work. Finish CPU access before resuming GDI. An invalid extent or failed flush yields an empty canvas or a failed presentation. Discard borrowed pixels before resizing or destroying the DIB.
- Initialize a fresh cache once. Treat font specs, including family strings, as immutable while cached. The key uses DPI and spec count. Call `@lml_font_cache_destroy` before changing any spec, even at the same count, then reuse the emptied cache directly. Failed font creation returns null and can be retried.
- Cache fonts are borrowed. Deselect them from every DC before another cache lookup or destruction can evict them. Failed deletions retain handles for retry with destroy. Do not reinitialize over live handles. Text helpers ignore `DT_MODIFYSTRING`.

## Clipped pixel rasterizer

The `lml_fb_*` functions use `LmlFrameBuffer` (not `LmlCanvas`): width and height in i32, owned pointer to contiguous XRGB8888 pixels, i32 capacity in pixels, and a `LmlClipRect` of four i32 values (x, y, width, height). Use `lml_fb_init` and `lml_fb_free` exactly once per lifetime. Minimum dimensions are 1 by 1 and the pixel count must fit a signed i32. Failed initialization yields an empty buffer; failed resize leaves it unchanged. Coordinates and extents are signed i32. Rectangle and blit bounds are clipped before narrowing. Blits take tightly packed, non-aliasing RGBA8 with alpha at least 128 for visible pixels. Reads ignore the drawing clip and return -1 outside the framebuffer. See [contracts](../docs/api/gfx.md) for clipping, lines, polygon fill and ordered dithering.

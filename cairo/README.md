# lml-ext/cairo

Linux Cairo HiDPI backing surface (paired with [`lml-ext/gfx`](../gfx/README.md) software SDF canvas) and PangoCairo UTF-8 / UTF-16 text measurement and rendering (companion to Windows `gfx_win.ll`).

- **Spec**: `github:lml-pkg/lml-ext@main#cairo`
- **Platforms**: Linux (`x86_64`, `aarch64`)
- **Dependencies**: `lml/core`, [`lml-ext/gfx`](../gfx/README.md)
- **System libraries**: `-lcairo`, `-lpango-1.0`, `-lpangocairo-1.0`, `-lgobject-2.0`

## Key Types & APIs

- **Type**: `%struct.LmlCairoSurface = { ptr, ptr, i32, i32, i32 }` (`surf`, `cr`, `w`, `h`, `dpi` — 32 B; `dpi` in `96..384` supports fractional HiDPI scaling `dpi / 96.0`, with `1..4` accepted as legacy integer scale)
- **Backing surface & HiDPI blit**:
  - `@lml_cairo_surface_init`, `@lml_cairo_surface_destroy`
  - `@lml_cairo_surface_begin(cs, w_px, h_px, dpi, out_canvas) -> cairo_t*`
  - `@lml_cairo_surface_blit(cs, dst_cr)`
  - `@lml_cairo_surface_blit_rounded(cs, dst_cr, log_w, log_h, rad, border_rgb)`
  - `@lml_cairo_surface_blit_rounded_at(cs, dst_cr, dx, dy, log_w, log_h, rad, has_border, border_rgb)`
- **Clipping**: `@lml_cairo_clip_push`, `@lml_cairo_clip_pop`
- **PangoCairo text** (`flags`: bit 0 = center, bit 1 = right, bit 2 = vcenter, bit 4 = word-wrap, bit 15 = end-ellipsis):
  - `@lml_cairo_measure_text_u8`, `@lml_cairo_measure_text_w`
  - `@lml_cairo_draw_text_u8`, `@lml_cairo_draw_text_w`
  - `@lml_cairo_shutdown` (releases shared 1x1 off-paint measurement surface)

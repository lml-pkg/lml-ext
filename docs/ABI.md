# lml-ext ABI & Struct Layouts

`lml-ext` targets **LLVM/Clang 23+** exclusively and follows the target triples, zero-CRT/zero-libc guarantees, and LLVM 23+ IR/lint rules defined in [`lml-std/docs/ABI.md`](https://github.com/lml-pkg/lml-std/blob/main/docs/ABI.md) (modern `memory(...)`, `captures(none)`, `poison`, exact `float` literals, entry-block `alloca` only).

## Runtime Guarantees by Package

| Package | Windows (`x64`/`arm64`) | Linux (`x86_64`/`aarch64`) | macOS (`arm64`/`x86_64`) |
|---|---|---|---|
| `lml-ext/gfx` | Zero-CRT (`gdi32.lib`, `user32.lib`) | Static zero-libc | `-nostdlib -lSystem` |
| `lml-ext/img` | Zero-CRT | Static zero-libc | `-nostdlib -lSystem` |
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
| `lml-ext/cairo` | `%struct.LmlCairoSurface` | `{ ptr, ptr, i32, i32, i32 }` (`surf`, `cr`, `w`, `h`, `dpi`: `96..384` for `scale = dpi / 96.0`; `1..4` accepted as legacy integer scale) | 32 B |
| `lml-ext/win` | `%struct.LmlPoint` | `{ i32, i32 }` (`x`, `y`) | 8 B |
| `lml-ext/tray` | `%struct.LmlTray` | `{ ptr, i32, i32, i32, i32, ptr, [128 x i16] }` (Windows `NOTIFYICONDATAW` state) | 288 B |
| `lml-ext/tray` | `%struct.LmlTrayMenuItem` | `{ i32, i32, ptr }` (`id`, `is_sep`, `label_u8` — Linux DBusMenu) | 16 B |

## Dynamic Linux Startup Contract (`@lml_linux_save_startup`)

Static zero-libc Linux binaries enter at `_start` and pass `(argc, argv, envp)` from the kernel stack into `@lml_linux_save_startup(i64 %argc, ptr %argv, ptr %envp)` (from `lml/core`).

Dynamic Linux executables linked via `clang` (`"allowCrt": true`, including any app depending on `lml-ext/linux`, `cairo`, `tray`, `portal`, `secret`, or `wayland`) enter at C `main(i32 %argc, ptr %argv, ptr %envp)` instead of `_start`. Callers that rely on `lml/core` startup globals (`@lml_os_argc`, `@lml_os_argv`, `@lml_os_envp`) or override the environment seen by `lml/fs` (e.g. `XDG_CONFIG_HOME` / `XDG_RUNTIME_DIR` for `lml-ext/linux` IPC and autostart) should invoke `@lml_linux_save_startup` at the beginning of `main` (see `tests/test_linux_dyn.ll`). When `@lml_os_envp` is not populated, `lml/fs` falls back to `@environ` / `/proc/self/environ`.

## Thread Safety & Reentrancy

- **Single-threaded UI/main-thread initialization**: The following modules perform non-atomic lazy global initialization or maintain process-wide global state and MUST be invoked from a single UI/main thread (or externally synchronized):
  - `lml-ext/gfx` (`gfx_win.ll`): `@g_lml_icon_checked`, `@g_lml_icon_fluent` (`@lml_icon_font_family`, `@lml_font_cache_get`).
  - `lml-ext/win` (`win.ll`): `@g_lml_ux_loaded`, `@g_lml_ux_set_mode`, `@g_lml_ux_flush`, `@g_lml_ux_applied` (`@lml_theme_set_menu_dark`).
  - `lml-ext/cairo` (`cairo.ll`): `@g_cairo_meas_surf`, `@g_cairo_meas_cr` (`@lml_cairo_measure_text_*` with `cr == null`, `@lml_cairo_shutdown`).
  - `lml-ext/portal` (`portal.ll`): shared GDBus session connection `@g_conn` and Settings (`color-scheme`, `accent-color`), GlobalShortcuts, and RemoteDesktop v2 state.
- **Wayland synchronous clipboard reads (`lml-ext/wayland`)**: `@lml_wl_clipboard_read_u8` and `@lml_wl_clipboard_capture_trigger_u8` open a temporary `wl_display_connect(NULL)` connection and block on the offer pipe (up to 300 ms idle / 1000 ms overall deadline). If the calling process itself owns the Wayland selection on the same thread's event loop, the event loop cannot service the compositor's `send` request synchronously and the read will time out and return `null`; check local ownership first or run capture off the UI thread.
- **Pure value / stateless packages**: `lml-ext/gfx` (`gfx_canvas.ll`, `gfx_place.ll`) and `lml-ext/img` (`img.ll`, `png.ll`, `pfm_qoi_hdr.ll`) hold no mutable global state and are safe to call concurrently on distinct `%struct.LmlCanvas` / `%struct.LmlImage` instances.

## Public API Coverage Notes

- **`lml-ext/img`**: `@lml_img_format_bytes`, `@lml_img_init`, `@lml_img_free`, `@lml_img_remap_coords`, `@lml_img_get_channel`, `@lml_img_set_channel`, `@lml_img_decode`, `@lml_img_encode`, plus direct codecs `@lml_png_{decode,encode}` (Gray+Alpha `ct=4`, 8-bit & 16-bit, expands to 4-channel RGBA `(Y, Y, Y, A)` with linear alpha), `@lml_qoi_{decode,encode}`, `@lml_pfm_{decode,encode}`, `@lml_hdr_{decode,encode}`.
- **`lml-ext/portal`**: Settings (`@lml_portal_color_scheme_dark`, `@lml_portal_watch_color_scheme`, `@lml_portal_accent_color_rgb`, `@lml_portal_watch_accent_color`), GlobalShortcuts (`@lml_portal_shortcuts_start`), RemoteDesktop v2 (`@lml_portal_rd_start`, `@lml_portal_rd_is_ready`, `@lml_portal_rd_send_key`, `@lml_portal_rd_send_ctrl_key`, `@lml_portal_rd_release_modifiers`), and lifecycle teardown (`@lml_portal_stop`).
- **`lml-ext/secret`**: `@lml_secret_load` (supports 0-length secrets; returns `0` if secret length `>= cap` to prevent silent truncation), `@lml_secret_save`, `@lml_secret_delete` (returns `1` only when absent or deleted without an interactive prompt; `0` on D-Bus error or prompt required).

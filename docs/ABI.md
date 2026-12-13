# lml-ext ABI & Struct Layouts

`lml-ext` follows the target triples, zero-CRT/zero-libc guarantees, and LLVM 20+ lint rules defined in [`lml-std/docs/ABI.md`](https://github.com/lml-pkg/lml-std/blob/main/docs/ABI.md).

## Runtime Guarantees by Package

| Package | Windows (`x64`/`arm64`) | Linux (`x86_64`/`aarch64`) | macOS (`arm64`/`x86_64`) |
|---|---|---|---|
| `lml-ext/gfx` | Zero-CRT (`gdi32.lib`, `user32.lib`) | Static zero-libc | `-nostdlib -lSystem` |
| `lml-ext/win` | Zero-CRT (`kernel32`, `user32`, `advapi32`, `shcore`, `dwmapi`) | — | — |
| `lml-ext/tray` | Zero-CRT (`user32.lib`, `shell32.lib`) | Dynamic (`-lgio-2.0 -lgobject-2.0 -lglib-2.0`) | — |
| `lml-ext/linux` | — | Dynamic (POSIX libc only, no GLib/GTK) | — |
| `lml-ext/cairo` | — | Dynamic (`-lcairo -lpango-1.0 -lpangocairo-1.0 -lgobject-2.0`) | — |
| `lml-ext/portal` | — | Dynamic (`-lgio-2.0 -lgobject-2.0 -lglib-2.0`) | — |
| `lml-ext/secret` | — | Dynamic (`-lgio-2.0 -lgobject-2.0 -lglib-2.0`) | — |
| `lml-ext/wayland` | — | Dynamic (`-lwayland-client`) | — |

## Shared Struct Layouts (LP64 / LLP64)

| Package | Type | Definition | Size |
|---|---|---|---|
| `lml-ext/gfx` | `%struct.LmlRect` | `{ i32, i32, i32, i32 }` (`left`, `top`, `right`, `bottom`) | 16 B |
| `lml-ext/gfx` | `%struct.LmlWorkArea` | `{ i32, i32, i32, i32, float, i32 }` (`left`, `top`, `right`, `bottom`, `scale`, `valid`) | 24 B |
| `lml-ext/gfx` | `%struct.LmlCanvas` | `{ ptr, i32, i32, i32, i32, i32, i32, i32 }` (`pixels`, `w`, `h`, `stride`, `clip_l`, `clip_t`, `clip_r`, `clip_b`) | 40 B |
| `lml-ext/gfx` | `%struct.LmlDib` | `{ ptr, ptr, ptr, ptr, i32, i32 }` (`mem_dc`, `bmp`, `old_bmp`, `bits`, `w`, `h`) | 40 B |
| `lml-ext/gfx` | `%struct.LmlFontSpec` | `{ ptr, float, i32 }` (`face_w`, `dip_size`, `weight`) | 16 B |
| `lml-ext/gfx` | `%struct.LmlFontSet` | `{ i32, [8 x ptr] }` (`dpi`, `fonts[8]`) | 72 B |
| `lml-ext/gfx` | `%struct.LmlFontCache` | `{ i32, i32, [4 x %struct.LmlFontSet] }` (`count`, `clock`, `slots[4]`) | 296 B |
| `lml-ext/cairo` | `%struct.LmlCairoSurface` | `{ ptr, ptr, i32, i32, i32 }` (`surf`, `cr`, `w`, `h`, `scale`) | 32 B |
| `lml-ext/win` | `%struct.LmlPoint` | `{ i32, i32 }` (`x`, `y`) | 8 B |
| `lml-ext/tray` | `%struct.LmlTray` | `{ ptr, i32, i32, i32, i32, ptr, [128 x i16] }` (Windows `NOTIFYICONDATAW` state) | 288 B |
| `lml-ext/tray` | `%struct.LmlTrayMenuItem` | `{ i32, i32, ptr }` (`id`, `is_sep`, `label_u8` — Linux DBusMenu) | 16 B |

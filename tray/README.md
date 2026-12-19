# lml-ext/tray

System tray icon wrapper (`NOTIFYICONDATAW` v4 with taskbar recovery on Windows; KDE `org.kde.StatusNotifierItem` + `com.canonical.dbusmenu` over GDBus on Linux).

- **Spec**: `github:lml-pkg/lml-ext@main#tray`
- **Platforms**: Windows (`x64`, `arm64`), Linux (`x86_64`, `aarch64`)
- **Dependencies**: `lml/core` (`github:lml-pkg/lml-std@main#core`)
- **System libraries**: `user32.lib`, `shell32.lib` (Windows); `-lgio-2.0`, `-lgobject-2.0`, `-lglib-2.0` (Linux)

## Key Types & APIs

- **Windows**: `%struct.LmlRect`, `%struct.LmlTray`, `@lml_tray_init`, `@lml_tray_add`, `@lml_tray_remove`, `@lml_tray_set_icon`, `@lml_tray_set_tooltip`, `@lml_tray_get_rect`, `@lml_tray_register_taskbar_created_message`
- **Linux**: `%struct.LmlTrayMenuItem`, `@lml_tray_linux_create`, `@lml_tray_linux_destroy`, `@lml_tray_linux_set_icon_argb_be`, `@lml_tray_linux_set_tooltip`, `@lml_tray_linux_set_menu` (flat top-level DBusMenu items & separators), `@lml_tray_linux_set_scroll_callback` (`void cb(i32 delta, i32 is_vertical, ptr userdata)` for SNI wheel scroll)

Each Linux tray uses its own session bus connection. DBusMenu v3 supports grouped events, property filters and individual property queries. Use unique nonzero IDs for the first 16 items, including separators. Invalid IDs leave the previous menu intact. Only current, non-separator items can trigger clicks. Scroll directions are `horizontal` and `vertical`. Unsupported context and secondary activation requests return `UnknownMethod`.

Icon dimensions must each be 1–2048 pixels. The caller supplies at least `width * height * 4` bytes, up to 16 MiB. The pointer-only API cannot check the source allocation size.

Windows tray IDs must fit in 16 bits. A failed tooltip modification or removal leaves the previous state available for retry.

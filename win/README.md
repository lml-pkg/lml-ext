# lml-ext/win

Windows desktop helpers for single-instance locking, DPI/monitors, theme/accent queries, DWM styling, and startup registry entries.

- **Spec**: `github:lml-pkg/lml-ext@main#win`
- **Platforms**: Windows (`x64`, `arm64`)
- **Dependencies**: `lml/core`, [`lml-ext/gfx`](../gfx/README.md) (provides cross-platform `@lml_place_*` and `@lml_point_in_rect`)
- **System libraries**: `kernel32.lib`, `user32.lib`, `advapi32.lib`, `shcore.lib`, `dwmapi.lib`

## Key Types & APIs

- **Types**: `%struct.LmlRect`, `%struct.LmlPoint`, `%struct.LmlWorkArea`
- **Process**: `@lml_single_instance_acquire`, `@lml_single_instance_release`, `@lml_trim_working_set`, `@lml_bring_to_foreground`
- **DPI & Monitors**: `@lml_enable_per_monitor_dpi`, `@lml_win_system_dpi_scale`, `@lml_win_system_icon_sizes_px`, `@lml_work_area_for_point`, `@lml_work_area_near_cursor`
- **Theme & DWM**: `@lml_theme_apps_dark`, `@lml_theme_system_dark`, `@lml_theme_accent_rgb`, `@lml_theme_set_menu_dark`, `@lml_dwm_apply_window`
- **Startup & Input**: `@lml_startup_is_enabled`, `@lml_startup_set_enabled`, `@lml_key_is_down`, `@lml_cursor_in_rect`

## Failure handling

- Pass a nonempty UTF-16 mutex name and a writable handle output. Invalid arguments return -1. Release a successfully acquired handle when the instance exits.
- Foreground activation respects the OS focus policy and can return 0. If cursor lookup fails, the fallback work area has `valid = 0`.
- Menu theme switching uses SetPreferredAppMode only on Windows 10 1903 (build 18362) and later. Older builds are left unchanged.
- Startup helpers manage a quoted path to the current executable, compared case-insensitively without arguments. Both updates require a path of at most 258 UTF-16 units, leaving room for quotes within the 260-unit limit. A missing approval record defaults to enabled for a matching command. Read errors return 0. Updates change Run first, so an approval cleanup error returns 0 with Run already changed.

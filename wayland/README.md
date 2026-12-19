# lml-ext/wayland

Pure LLVM IR `libwayland-client` implementation of `ext_data_control_v1` (preferred) with `zwlr_data_control_v1` fallback for reading Wayland clipboard / primary-selection text and capturing clipboard changes triggered by a callback (e.g. synthetic `Ctrl+C` via `lml-ext/portal`).

- **Spec**: `github:lml-pkg/lml-ext@main#wayland`
- **Platforms**: Linux (`x86_64`, `aarch64`)
- **Dependencies**: `lml/core` (`github:lml-pkg/lml-std@main#core`)
- **System libraries**: `-lwayland-client` (zero GTK / GLib dependency)

## Key APIs

Returned strings are heap-allocated NUL-terminated UTF-8 buffers owned by the caller (free with `@lml_free`).

- `@lml_wl_clipboard_read_u8_alloc(primary, out_len) -> ptr` (`primary != 0` reads primary selection, `0` reads clipboard)
- `@lml_wl_clipboard_capture_trigger_u8_alloc(trigger_cb, userdata, timeout_ms, out_prev_u8, out_len) -> ptr`
  - Snapshots the current clipboard into `*out_prev_u8` (if non-null), invokes `trigger_cb(userdata)`, polls the Wayland fd up to `timeout_ms` (default 400 ms) for a new clipboard offer, and returns the new UTF-8 text (or `null` on timeout / unavailable / OOM).
  - MIME negotiation (`text/plain;charset=utf-8`, `UTF8_STRING`, `text/plain`) is case-insensitive and pipe reads enforce a 300 ms idle / 1000 ms overall monotonic deadline.
  - Only a nonempty transfer ending in EOF at or below 256 KiB succeeds. Timeout, overflow, display or pipe errors, and device removal return `null` with length zero. A completed previous snapshot remains caller-owned even if capture fails.
  - Each display synchronization has a 1000 ms deadline. Capture drains earlier selection events before the trigger. Connection discovery follows `wl_display_connect(NULL)`, including the default display and any inherited `WAYLAND_SOCKET` descriptor, which libwayland consumes.
  - Note: because this opens a temporary Wayland display connection synchronously, reading a selection owned by the same process on the same thread's event loop will time out and return `null`.

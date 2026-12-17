# lml-ext/portal

Linux `xdg-desktop-portal` client over GDBus:

- **`Settings`**: `org.freedesktop.appearance.color-scheme` and `accent-color` queries and live `SettingChanged` subscriptions.
- **`GlobalShortcuts`**: session creation, per-session `BindShortcuts` (compatible with `xdg-desktop-portal-kde` / KGlobalAccel), and `Activated` / `Deactivated` release-timed trigger callback.
- **`RemoteDesktop` v2**: keyboard-only session with `persist_mode=2`, caller-persisted `restore_token` rotation & single stale-token retry, and evdev keycode injection (`NotifyKeyboardKeycode`).

- **Spec**: `github:lml-pkg/lml-ext@main#portal`
- **Platforms**: Linux (`x86_64`, `aarch64`)
- **Dependencies**: `lml/core` (`github:lml-pkg/lml-std@main#core`)
- **System libraries**: `-lgio-2.0`, `-lgobject-2.0`, `-lglib-2.0`

## Key APIs

- `@lml_portal_color_scheme_dark() -> i32`
- `@lml_portal_watch_color_scheme(on_dark_cb, userdata)` (`void cb(i32 is_dark, ptr userdata)`)
- `@lml_portal_accent_color_rgb(dark_mode) -> i32`
- `@lml_portal_watch_accent_color(on_accent_cb, userdata)` (`void cb(i32 rgb, ptr userdata)`)
- `@lml_portal_shortcuts_start(id_u8, desc_u8, trigger_u8, on_trigger_cb, userdata)` (`void cb(ptr userdata)`)
- `@lml_portal_rd_start(restore_token_opt, on_token_cb, userdata)` (`void cb(ptr new_token_or_null, ptr userdata)`)
- `@lml_portal_rd_is_ready() -> i32`
- `@lml_portal_rd_send_key(evdev_keycode, pressed) -> i32`
- `@lml_portal_rd_send_ctrl_key(evdev_keycode) -> i32`
- `@lml_portal_rd_release_modifiers()`
- `@lml_portal_stop()`

Shortcut IDs must be nonempty UTF-8 strings of at most 63 bytes. Callbacks require a confirmed binding, matching session and matching ID. Each release queues one callback on the subscription context after a 30 ms delay. Holding the shortcut does not trigger it. A backend that omits `Deactivated` cannot deliver a release callback.

Restore tokens must fit in 255 UTF-8 bytes. RemoteDesktop becomes ready only when the portal grants keyboard access. Cancellation preserves the stored token. A Start error with response code 2 after using a token permits one fresh attempt. Token callbacks may call `lml_portal_stop` safely. Stopping closes pending requests and active sessions.

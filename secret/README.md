# lml-ext/secret

Keyring / secret storage over Linux freedesktop Secret Service (`org.freedesktop.secrets` via GDBus, supporting KWallet and GNOME Keyring).

- **Spec**: `github:lml-pkg/lml-ext@main#secret`
- **Platforms**: Linux (`x86_64`, `aarch64`)
- **Dependencies**: `lml/core` (`github:lml-pkg/lml-std@main#core`)
- **System libraries**: `-lgio-2.0`, `-lgobject-2.0`, `-lglib-2.0`

## Key APIs

Secrets are indexed by `("service", service_u8)` and `("account", account_u8)` attributes in the default Secret Service collection:

- `@lml_secret_load(service_u8, account_u8, out_buf, cap) -> i32` (`1` found including valid 0-length secrets, `0` not found/unavailable or secret length `>= cap`)
- `@lml_secret_save(service_u8, account_u8, label_u8, secret_u8, secret_len) -> i32` (`1` saved, `0` failed)
- `@lml_secret_delete(service_u8, account_u8) -> i32` (`1` deleted/absent, `0` D-Bus failure or interactive prompt required)

## Security & Transport Notes

- **Local session transport (`plain`)**: `lml-ext/secret` opens a `plain` Secret Service session (`OpenSession("plain", "")`) over the user's private local D-Bus session bus (`$DBUS_SESSION_BUS_ADDRESS`). Confidentiality on the bus relies on local Unix-socket peer-credential isolation rather than DH-IETF1024-SHA256-AES128-CBC transport encryption.
- **Buffer scrubbing**: Internal secret payload buffers and stack paths are explicitly zeroed with volatile `memset` before release on both success and error paths; callers remain responsible for scrubbing their own `out_buf` / `secret_u8` buffers after use.

# lml-ext/linux

Linux desktop application helpers (companion to `lml-ext/win`): non-blocking single-instance Unix socket IPC and XDG Autostart `.desktop` management.

- **Spec**: `github:lml-pkg/lml-ext@main#linux`
- **Platforms**: Linux (`x86_64`, `aarch64`)
- **Dependencies**: `lml/core`, `lml/fs`
- **System libraries**: POSIX libc only (no GLib/GTK dependency — IPC exposes a standard file descriptor you can watch with GLib, Qt, `epoll`, or `poll`)

## Key APIs

- **Single-instance Unix socket IPC**:
  - `@lml_linux_ipc_sock_path(app_id, out_path, cap)`
  - `@lml_linux_ipc_try_send(app_id, cmd_u8) -> i32`
  - `@lml_linux_ipc_listen(app_id, out_sock_path, path_cap) -> i32` (listening fd or `-1`)
  - `@lml_linux_ipc_accept_cmd(listen_fd, out_buf, buf_cap, timeout_ms) -> i32` (`accept4` non-blocking + bounded `poll` + `read`)
  - `@lml_linux_ipc_close(listen_fd, sock_path)`
- **XDG Autostart `.desktop`**:
  - `@lml_linux_startup_is_enabled(app_id) -> i32`
  - `@lml_linux_startup_set_enabled(app_id, app_name, enable) -> i32` (recursive `mkdir_p` + Desktop Entry Spec `Exec="..."` escaping + atomic write)

## IPC and autostart behavior

IPC uses an absolute `XDG_RUNTIME_DIR` or a private `/tmp/lml-ipc-<euid>` directory. A persistent sibling `.lock` file serializes listener setup and removal. A competing listener fails immediately if the lock is busy. Pass the full returned path and original descriptor to `lml_linux_ipc_close`. Linux assigns the descriptor and the filesystem node separate inode numbers, so close checks each against its bind-time identity.

The path output must have room for the terminating NUL. Sending and probing have a 250 ms deadline. Each accepted connection carries one command, terminated by LF or clean EOF. The returned length excludes LF. A timeout, read error or full buffer before termination returns zero and clears the output.

Autostart uses an absolute `XDG_CONFIG_HOME` or `$HOME/.config`. Paths of 1024 bytes or more are rejected. A desktop entry with `Hidden=true` is disabled. Names escape backslashes and tabs and reject embedded line breaks.

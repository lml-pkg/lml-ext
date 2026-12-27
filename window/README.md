# lml-ext/window

A local X11 socket on Linux and Win32/GDI on Windows. On macOS the same symbols are linkable but opening is unsupported (null). Initialize the standard startup state including the environment before opening. Use the owning thread for all calls and close once. Initial width and height must each be 1 to 32767. Present a contiguous client-sized array of `0x00RRGGBB` pixels.

`lml_window_poll_event` takes a 56-byte, 4-byte aligned `LmlOsEvent`. Read the event only for a positive return value. Its first three i32 fields are kind, width, height. Kinds are 1 close request, 2 resize, 3 key, 4 pointer, 5 expose. A key contains five i32 fields (kind, parameter, pressed, repeat, modifiers); a pointer contains kind, button, x, y, wheel delta (float), modifiers. Both records are stored in sequence, not a union.

Key kinds 0 through 16: unknown, character, enter, escape, backspace, tab, space, up, down, left, right, page up, page down, home, end, delete, function. The parameter carries the character or function number. Pointer kinds are 0 move, 1 down, 2 up, 3 wheel. This is a small physical-key mapping, not an IME or a full text input API.

## Linux deployment

A static binary still needs an accessible **local X server**. The backend speaks
X11 directly; it does not load libX11. Pass the real environment to
`lml_linux_save_startup` when providing your own entry point. For `DISPLAY=:N`
the client tries `/tmp/.X11-unix/XN`, then its Linux abstract socket equivalent.
It extracts the display number, not a remote hostname; this is not an X11 TCP
client. If authentication is required, provide the matching MIT-MAGIC-COOKIE-1
via `XAUTHORITY` or, when unset, `$HOME/.Xauthority`. Do not disable access control.

Observed on Linux x86-64 (KDE neon, Ubuntu 24.04 base), using the same static
probe with no shared-library dependencies:

| Environment | `lml_window_open` | Subsequent calls |
| --- | --- | --- |
| X11: Xvfb, 24-bit screen, valid cookie | handle | expose (5), 128×96 client, present succeeded, closed |
| KDE Wayland session with XWayland | handle | same result via the X11 socket |
| Xvfb with required cookie missing | null | no usable window |
| `DISPLAY` unset or display number with neither socket | null | no usable window |

`WAYLAND_DISPLAY` alone is insufficient. In a container check both the socket
and the session's authorization. Open does not distinguish missing display,
connection failure and rejected setup: on null, report the environment problem
or continue with an offscreen framebuffer. A poll timeout (`0`) is not failure;
on a negative poll result or failed present, stop drawing and close the owned
handle once. A successful present reports submission, not physical scanout.

Keep XWayland as the Wayland deployment path for now. A compositor that forbids
XWayland would need a separate native backend (xdg-shell, shared buffers and
input); the [clipboard package](../wayland/README.md) does not create windows.

## macOS ARM64: native window deferred

The current target links **stubs**, not AppKit. Even a valid open returns null;
size is zero, poll returns `-1`, present returns `0`, and close is a no-op. Keep
offscreen rendering available. [Headless tests](../tests/test_macos.ll) check
this contract, not a visible window. No physical Mac window/input test has been
performed. A real backend would introduce framework dependencies and must coexist
with the host's application event loop, neither covered by the libSystem-only job.

Before enabling it:

- Isolate the UI link from the existing headless build. For ARM64 add `-lobjc`,
  `-framework AppKit`, `-framework Foundation` and `-framework CoreGraphics` to
  that macOS target. Use a main-thread `NSApplication`, `NSWindow` and `NSView`.
- Pump events through `nextEventMatchingMask:untilDate:inMode:dequeue:` and
  `sendEvent:` within the poll timeout, with an autorelease pool. Do not take
  over the host loop with a nested `run`. Queue close requests for the owner;
  detach delegates, discard pending events and release window state on close.
- Keep the existing pixel ABI. Convert points to backing pixels on resize or
  scale changes, enforce the minimum content size, copy `0x00RRGGBB` into owned
  storage before returning and redraw on expose. Map physical key codes, repeats,
  modifiers, pointer coordinates and scrolling; do not turn IME text into keys.
- On a physical Apple Silicon desktop, verify open → keyboard/mouse → resize and
  minimum size → pixel colors and redraw → close/reopen without late events.
  Rerun Linux and Windows regressions separately from those interactive checks.

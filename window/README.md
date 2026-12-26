# lml-ext/window

A local X11 socket on Linux and Win32/GDI on Windows. On macOS the same symbols are linkable but opening is unsupported (null). Initialize the standard startup state including the environment before opening. Use the owning thread for all calls and close once. Initial width and height must each be 1 to 32767. Present a contiguous client-sized array of `0x00RRGGBB` pixels.

`lml_window_poll_event` takes a 56-byte, 4-byte aligned `LmlOsEvent`. Read the event only for a positive return value. Its first three i32 fields are kind, width, height. Kinds are 1 close request, 2 resize, 3 key, 4 pointer, 5 expose. A key contains five i32 fields (kind, parameter, pressed, repeat, modifiers); a pointer contains kind, button, x, y, wheel delta (float), modifiers. Both records are stored in sequence, not a union.

Key kinds 0 through 16: unknown, character, enter, escape, backspace, tab, space, up, down, left, right, page up, page down, home, end, delete, function. The parameter carries the character or function number. Pointer kinds are 0 move, 1 down, 2 up, 3 wheel. This is a small physical-key mapping, not an IME or a full text input API.

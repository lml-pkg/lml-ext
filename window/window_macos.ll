; Native window backend: macos.

declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)

; API: Open a native window using a UTF-8 title, initial and minimum sizes. Returns an owned handle or null, including on macOS.
define dso_local ptr @lml_window_open(ptr captures(address_is_null) %title, i32 %init_w, i32 %init_h, i32 %min_w, i32 %min_h) nounwind {
entry:
  ret ptr null
}

; API: Release an open window on its owning thread. Null is ignored.
define dso_local void @lml_window_close(ptr %win) nounwind {
entry:
  ret void
}

; API: Write the current client size in pixels to two i32 outputs. Null handle yields zeros.
define dso_local void @lml_window_size(ptr %win, ptr captures(none) %out_w, ptr captures(none) %out_h) nounwind {
entry:
  store i32 0, ptr %out_w, align 4
  store i32 0, ptr %out_h, align 4
  ret void
}

; API: Poll into a writable 56-byte event record with a millisecond timeout. Return 1 for an event, 0 for timeout, negative for failure.
define dso_local i32 @lml_window_poll_event(ptr %win, i32 %timeout_ms, ptr captures(none) %out_ev) nounwind {
entry:
  call void @llvm.memset.p0.i64(ptr align 4 %out_ev, i8 0, i64 56, i1 false)
  ret i32 -1
}

; API: Present width by height tightly packed XRGB8888 pixels. Return zero on failure.
define dso_local i32 @lml_window_present(ptr %win, ptr captures(address_is_null) %xrgb_u32, i32 %w, i32 %h) nounwind {
entry:
  ret i32 0
}

; tests/test_linux_dyn.ll -- Dynamic Linux integration & regression tests for lml-ext
; (linux IPC + autostart, gfx_canvas, cairo + PangoCairo, tray_linux, portal, secret, wayland).

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlCanvas = type { ptr, i32, i32, i32, i32, i32, i32, i32 }
%struct.LmlCairoSurface = type { ptr, ptr, i32, i32, i32 }
%struct.PollFd = type { i32, i16, i16 }
%struct.LmlTrayMenuItem = type { i32, i32, ptr }
%struct.LmlTrayLinux = type {
  ptr, ptr, ptr,
  i32, i32, i32, i32,
  ptr, ptr, ptr,
  i32, i32, ptr,
  i32, [16 x %struct.LmlTrayMenuItem], [16 x [128 x i8]],
  [128 x i8], [128 x i8], [256 x i8],
  ptr
}

; lml/core & lml/fs & lml/test
declare ptr @memset(ptr, i32, i64)
declare void @lml_linux_save_startup(i64, ptr, ptr)
declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_str_len(ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)
declare i32 @lml_str_append(ptr, i32, ptr)
declare i32 @lml_str_eq(ptr, ptr)
declare i32 @lml_str_find(ptr, ptr)
declare i32 @lml_fs_exists(ptr)
declare i32 @lml_fs_mkdir_p(ptr, i32)
declare i32 @lml_fs_remove(ptr)
declare i32 @lml_fs_read_file_append_to_buf(ptr, ptr, i32, ptr)
declare i32 @lml_fs_write_file_atomic(ptr, ptr, i32, i32, ptr)
declare i32 @lml_fs_exe_path(ptr, i32)
declare void @lml_test_reset()
declare void @lml_test_record(ptr, i32)
declare i32 @lml_test_finish()

; Optional static test suite entrypoint when linked with test_ext.ll + test_img.ll via `lml test`
declare extern_weak i32 @ext_test_run()

; POSIX libc
declare i32 @socket(i32, i32, i32)
declare i32 @accept4(i32, ptr, ptr, i32)
declare i32 @connect(i32, ptr, i32)
declare i32 @poll(ptr, i64, i32)
declare i64 @send(i32, ptr, i64, i32)
declare i32 @usleep(i32)
declare i32 @close(i32)
declare i32 @chmod(ptr, i32)
declare i32 @rmdir(ptr)
declare i32 @fork()
declare i32 @execv(ptr, ptr)
declare i32 @waitpid(i32, ptr, i32)
declare void @_exit(i32)

; GLib (UTF-8 & GVariant verification for tray_linux regressions)
declare i32 @g_utf8_validate(ptr, i64, ptr)
declare ptr @g_variant_new_string(ptr)
declare ptr @g_variant_ref_sink(ptr)
declare void @g_variant_unref(ptr)

; Cairo C API (destination surface for blit & pixel inspection tests)
declare ptr @cairo_image_surface_create(i32, i32, i32)
declare ptr @cairo_image_surface_get_data(ptr)
declare i32 @cairo_image_surface_get_stride(ptr)
declare void @cairo_surface_flush(ptr)
declare ptr @cairo_create(ptr)
declare void @cairo_destroy(ptr)
declare void @cairo_surface_destroy(ptr)

; lml-ext/gfx
declare i32 @lml_color_scaled(i32, float)
declare i32 @lml_color_over(i32, float, i32)
declare void @lml_canvas_init(ptr, ptr, i32, i32, i32)
declare void @lml_canvas_clear(ptr, i32)
declare void @lml_canvas_fill_rect(ptr, float, float, float, float, i32, float)
declare void @lml_canvas_fill_rrect(ptr, float, float, float, float, float, i32, float)
declare void @lml_canvas_stroke_rrect(ptr, float, float, float, float, float, float, i32, float)
declare void @lml_canvas_fill_circle(ptr, float, float, float, i32, float)
declare void @lml_canvas_stroke_circle(ptr, float, float, float, float, i32, float)

; lml-ext/linux
declare void @lml_linux_ipc_sock_path(ptr, ptr, i32)
declare i32 @lml_linux_ipc_try_send(ptr, ptr)
declare i32 @lml_linux_ipc_listen(ptr, ptr, i32)
declare i32 @lml_linux_ipc_accept_cmd(i32, ptr, i32, i32)
declare void @lml_linux_ipc_close(i32, ptr)
declare i32 @lml_linux_startup_is_enabled(ptr)
declare i32 @lml_linux_startup_set_enabled(ptr, ptr, i32)

; lml-ext/cairo
declare void @lml_cairo_surface_init(ptr)
declare void @lml_cairo_surface_destroy(ptr)
declare ptr @lml_cairo_surface_begin(ptr, i32, i32, i32, ptr)
declare void @lml_cairo_surface_blit(ptr, ptr)
declare void @lml_cairo_surface_blit_rounded(ptr, ptr, i32, i32, double, i32)
declare void @lml_cairo_surface_blit_rounded_at(ptr, ptr, double, double, i32, i32, double, i32, i32)
declare void @lml_cairo_clip_push(ptr, i32, i32, i32, i32)
declare void @lml_cairo_clip_pop(ptr)
declare void @lml_cairo_measure_text_u8(ptr, ptr, double, i32, ptr, i32, i32, ptr, ptr)
declare void @lml_cairo_measure_text_w(ptr, ptr, double, i32, ptr, i32, ptr, ptr)
declare void @lml_cairo_draw_text_u8(ptr, ptr, double, i32, ptr, i32, i32, i32, i32, i32, i32, i32)
declare void @lml_cairo_draw_text_w(ptr, ptr, double, i32, ptr, i32, i32, i32, i32, i32, i32)
declare void @lml_cairo_shutdown()

; lml-ext/tray (Linux), portal, secret, wayland
declare void @lml_tray_linux_set_icon_argb_be(ptr, i32, i32, ptr)
declare void @lml_tray_linux_set_tooltip(ptr, ptr)
declare void @lml_tray_linux_set_menu(ptr, i32, ptr)
declare void @lml_tray_linux_set_scroll_callback(ptr, ptr)
declare void @lml_tray_linux_destroy(ptr)
declare i32 @lml_portal_color_scheme_dark()
declare void @lml_portal_watch_color_scheme(ptr, ptr)
declare i32 @lml_portal_accent_color_rgb(i32)
declare void @lml_portal_watch_accent_color(ptr, ptr)
declare i32 @lml_portal_rd_is_ready()
declare void @lml_portal_stop()
declare i32 @lml_secret_load(ptr, ptr, ptr, i32)
declare i32 @lml_secret_save(ptr, ptr, ptr, ptr, i32)
declare i32 @lml_secret_delete(ptr, ptr)
declare ptr @lml_wl_clipboard_read_u8_alloc(i32, ptr)
declare ptr @lml_wl_clipboard_capture_trigger_u8_alloc(ptr, ptr, i32, ptr, ptr)

@g_dyn_tmp_dir = internal global [256 x i8] zeroinitializer, align 1

@t_ipc = private unnamed_addr constant [32 x i8] c"linux/ipc_roundtrip_and_timeout\00", align 1
@t_ipc_hard = private unnamed_addr constant [34 x i8] c"linux/ipc_nosigpipe_and_hardening\00", align 1
@t_auto = private unnamed_addr constant [31 x i8] c"linux/autostart_escape_desktop\00", align 1
@t_auto_sec = private unnamed_addr constant [36 x i8] c"linux/autostart_pct_and_inject_deny\00", align 1
@t_gfx_reg = private unnamed_addr constant [34 x i8] c"gfx/canvas_nan_and_offscreen_clip\00", align 1
@t_cairo = private unnamed_addr constant [25 x i8] c"cairo/surface_pango_blit\00", align 1
@t_cairo_reg = private unnamed_addr constant [35 x i8] c"cairo/null_out_r0_border_hidpi_144\00", align 1
@t_tray_reg = private unnamed_addr constant [31 x i8] c"tray/null_items_and_utf8_trunc\00", align 1
@t_cairo_ext = private unnamed_addr constant [37 x i8] c"cairo/ext_m2_dpi2_m3_40k_l2_long_wch\00", align 1
@t_ipc_ext = private unnamed_addr constant [35 x i8] c"linux/ext_m6_sunpath_l4_multichunk\00", align 1
@wl_fd = private constant [15 x i8] c"WAYLAND_SOCKET\00"
@wl_display = private constant [16 x i8] c"WAYLAND_DISPLAY\00"
@bus = private constant [25 x i8] c"DBUS_SESSION_BUS_ADDRESS\00"
@offline = private constant [10 x i8] c"/dev/null\00"
@no_bus = private constant [20 x i8] c"unix:path=/dev/null\00"
@t_syms = private unnamed_addr constant [26 x i8] c"ext/linux_desktop_symbols\00", align 1

@s_tmp_pfx = private unnamed_addr constant [24 x i8] c"/tmp/lml-ext-dyn-XXXXXX\00", align 1
@s_env_cfg = private unnamed_addr constant [17 x i8] c"XDG_CONFIG_HOME=\00", align 1
@s_env_run = private unnamed_addr constant [17 x i8] c"XDG_RUNTIME_DIR=\00", align 1
@s_app_ipc = private unnamed_addr constant [8 x i8] c"ext-ipc\00", align 1
@s_app_pipe = private unnamed_addr constant [13 x i8] c"ext-ipc-pipe\00", align 1
@s_app_chunk = private unnamed_addr constant [14 x i8] c"ext-ipc-chunk\00", align 1
@s_cmd_tog = private unnamed_addr constant [7 x i8] c"toggle\00", align 1
@s_chunk_p1 = private unnamed_addr constant [6 x i8] c"hello\00", align 1
@s_chunk_p2 = private unnamed_addr constant [6 x i8] c"world\00", align 1
@s_chunk_all = private unnamed_addr constant [11 x i8] c"helloworld\00", align 1
@s_app_auto = private unnamed_addr constant [9 x i8] c"ext-auto\00", align 1
@s_app_name = private unnamed_addr constant [9 x i8] c"Ext Auto\00", align 1
@s_app_pct = private unnamed_addr constant [8 x i8] c"ext-pct\00", align 1
@s_nm_pct = private unnamed_addr constant [8 x i8] c"Pct App\00", align 1
@s_auto_sub = private unnamed_addr constant [11 x i8] c"/autostart\00", align 1
@hidden = private constant [46 x i8] c"[Desktop Entry]\0AType=Application\0AHidden=true\0A\00"
@bad_group = private constant [21 x i8] c"[Desktop Entry Foo]\0A\00"
@s_auto_file = private unnamed_addr constant [28 x i8] c"/autostart/ext-auto.desktop\00", align 1
@s_pct_dir = private unnamed_addr constant [12 x i8] c"/dir%f_test\00", align 1
@s_pct_app = private unnamed_addr constant [16 x i8] c"/dir%f_test/app\00", align 1
@s_pct_desk = private unnamed_addr constant [27 x i8] c"/autostart/ext-pct.desktop\00", align 1
@s_needle_esc = private unnamed_addr constant [16 x i8] c"dir%%f_test/app\00", align 1
@s_needle_raw = private unnamed_addr constant [11 x i8] c"dir%f_test\00", align 1
@s_flag_pct = private unnamed_addr constant [12 x i8] c"--check-pct\00", align 1
@s_bad_trav = private unnamed_addr constant [8 x i8] c"../evil\00", align 1
@s_bad_sl = private unnamed_addr constant [4 x i8] c"a/b\00", align 1
@s_bad_dd = private unnamed_addr constant [5 x i8] c"a..b\00", align 1
@s_bad_nl = private unnamed_addr constant [28 x i8] c"SafeName\0AExec=/bin/injected\00", align 1
@s_bad_cr = private unnamed_addr constant [17 x i8] c"SafeName\0DFoo=bar\00", align 1
@s_sans = private unnamed_addr constant [5 x i8] c"Sans\00", align 1
@s_hello = private unnamed_addr constant [12 x i8] c"Hello Cairo\00", align 1
@s_empty = private unnamed_addr constant [1 x i8] c"\00", align 1
@w_hi = private unnamed_addr constant [3 x i16] [i16 72, i16 105, i16 0], align 2

declare i32 @clock_gettime(i32, ptr)
declare i32 @clock_nanosleep(i32, i32, ptr, ptr)
declare ptr @__errno_location()
declare i32 @kill(i32, i32)
declare i32 @getsockopt(i32, i32, i32, ptr, ptr)
declare ptr @mkdtemp(ptr)
declare i32 @faccessat(i32, ptr, i32, i32)
declare i32 @setenv(ptr, ptr, i32)
declare i32 @unsetenv(ptr)
declare i32 @cairo_surface_status(ptr)
declare i32 @cairo_status(ptr)
declare void @cairo_move_to(ptr, double, double)
declare void @cairo_get_current_point(ptr, ptr, ptr)
declare i32 @memcmp(ptr, ptr, i64) memory(read)

define internal i64 @test_now_ns() nounwind {
entry:
  %ts = alloca { i64, i64 }, align 8
  %r = call i32 @clock_gettime(i32 1, ptr %ts)
  %ok = icmp eq i32 %r, 0
  br i1 %ok, label %read, label %error
read:
  %t = load { i64, i64 }, ptr %ts, align 8
  %s = extractvalue { i64, i64 } %t, 0
  %ns = extractvalue { i64, i64 } %t, 1
  %base = mul i64 %s, 1000000000
  %now = add i64 %base, %ns
  ret i64 %now
error:
  ret i64 -1
}

define internal i1 @interrupted() nounwind {
entry:
  %p = call ptr @__errno_location()
  %v = load i32, ptr %p, align 4
  %intr = icmp eq i32 %v, 4
  ret i1 %intr
}

; Wait for POLLIN, recomputing the remaining timeout after interruptions.
define internal i1 @wait_readable(i32 %fd) nounwind {
entry:
  %p = alloca %struct.PollFd, align 4
  %f = insertvalue %struct.PollFd {i32 0, i16 1, i16 0}, i32 %fd, 0
  store %struct.PollFd %f, ptr %p, align 4
  %start = call i64 @test_now_ns()
  %end = add i64 %start, 2000000000
  br label %loop
loop:
  %now = call i64 @test_now_ns()
  %left = sub i64 %end, %now
  %live = icmp ult i64 %now, %end
  br i1 %live, label %wait, label %fail
wait:
  %round = add i64 %left, 999999
  %ms = udiv i64 %round, 1000000
  %timeout = trunc i64 %ms to i32
  %n = call i32 @poll(ptr %p, i64 1, i32 %timeout)
  switch i32 %n, label %fail [ i32 1, label %ready
                             i32 -1, label %retry ]
retry:
  %intr = call i1 @interrupted()
  br i1 %intr, label %loop, label %fail
ready:
  %rp = getelementptr %struct.PollFd, ptr %p, i64 0, i32 2
  %re = load i16, ptr %rp, align 2
  %in = and i16 %re, 1
  %readable = icmp ne i16 %in, 0
  ret i1 %readable
fail:
  ret i1 false
}

; WNOHANG keeps a broken child from hanging the runner. Only a normal
; exit with status zero passes. Never pass a process group to waitpid/kill.
define internal i1 @wait_child(i32 %pid) nounwind {
entry:
  %status = alloca i32, align 4
  %valid = icmp sgt i32 %pid, 0
  br i1 %valid, label %start, label %fail
start:
  %t = call i64 @test_now_ns()
  %deadline = add i64 %t, 5000000000
  br label %loop
loop:
  %wp = call i32 @waitpid(i32 %pid, ptr %status, i32 1)
  %done = icmp eq i32 %wp, %pid
  br i1 %done, label %check, label %pending
pending:
  %running = icmp eq i32 %wp, 0
  br i1 %running, label %pause, label %error
error:
  %intr = call i1 @interrupted()
  br i1 %intr, label %pause, label %fail
pause:
  %now = call i64 @test_now_ns()
  %time = icmp ult i64 %now, %deadline
  br i1 %time, label %sleep, label %stop
sleep:
  call i32 @usleep(i32 2000)
  br label %loop
stop:
  %k = call i32 @kill(i32 %pid, i32 9)
  %killed = icmp eq i32 %k, 0
  br i1 %killed, label %reap, label %fail
reap:
  %reaped = call i32 @waitpid(i32 %pid, ptr %status, i32 0)
  %err = icmp eq i32 %reaped, -1
  br i1 %err, label %retry, label %fail
retry:
  %again = call i1 @interrupted()
  br i1 %again, label %reap, label %fail
check:
  %st = load i32, ptr %status, align 4
  %success = icmp eq i32 %st, 0
  ret i1 %success
fail:
  ret i1 false
}

; Nonblocking five-byte fragments, including short writes and EINTR.
define internal i1 @send_chunk(i32 %fd, ptr %data) nounwind {
entry:
  %start = call i64 @test_now_ns()
  %end = add i64 %start, 250000000
  br label %loop
loop:
  %off = phi i64 [ 0, %entry ], [ %next, %advance ], [ %off, %retry ]
  %now = call i64 @test_now_ns()
  %time = icmp ult i64 %now, %end
  br i1 %time, label %write, label %fail
write:
  %p = getelementptr i8, ptr %data, i64 %off
  %rem = sub i64 5, %off
  %n = call i64 @send(i32 %fd, ptr %p, i64 %rem, i32 16448)
  %pos = icmp sgt i64 %n, 0
  br i1 %pos, label %advance, label %error
error:
  %neg = icmp eq i64 %n, -1
  br i1 %neg, label %retry, label %fail
retry:
  %intr = call i1 @interrupted()
  br i1 %intr, label %loop, label %fail
advance:
  %next = add i64 %off, %n
  %complete = icmp eq i64 %next, 5
  br i1 %complete, label %done, label %loop
done:
  ret i1 true
fail:
  ret i1 false
}

; The implementation deliberately retains lock inodes. Remove only the
; test's own locks once all clients, children and listeners have finished.
@lock_suffix = private constant [6 x i8] c".lock\00"
define internal void @remove_test_lock(ptr %app) nounwind {
entry:
  %path = alloca [128 x i8], align 1
  call void @lml_linux_ipc_sock_path(ptr %app, ptr %path, i32 128)
  %first = load i8, ptr %path
  %absolute = icmp eq i8 %first, 47
  br i1 %absolute, label %remove, label %done
remove:
  call i32 @lml_str_append(ptr %path, i32 128, ptr @lock_suffix)
  call i32 @lml_fs_remove(ptr %path)
  br label %done
done:
  ret void
}

@t_path = private constant [22 x i8] c"linux/ipc_path_guards\00"
define internal void @test_ipc_paths() nounwind {
entry:
  %path = alloca [128 x i8], align 1
  %tiny = alloca [4 x i8], align 1
  %contents = alloca %struct.LmlByteBuf, align 8
  call void @lml_linux_ipc_sock_path(ptr @s_app_ipc, ptr %path, i32 128)
  store i8 1, ptr %tiny
  %fd = call i32 @lml_linux_ipc_listen(ptr @s_app_ipc, ptr %tiny, i32 4)
  %head = load i8, ptr %tiny
  call void @lml_linux_ipc_close(i32 %fd, ptr %path)
  %short = icmp eq i32 %fd, -1
  %empty = icmp eq i8 %head, 0
  %cap = and i1 %short, %empty
  %wr = call i32 @lml_fs_write_file_atomic(ptr %path, ptr @s_cmd_tog, i32 6, i32 384, ptr null)
  %written = icmp eq i32 %wr, 1
  br i1 %written, label %probe, label %fail
probe:
  %other = call i32 @lml_linux_ipc_listen(ptr @s_app_ipc, ptr null, i32 0)
  call void @lml_linux_ipc_close(i32 %other, ptr %path)
  %refused = icmp eq i32 %other, -1
  call void @lml_buf_init(ptr %contents)
  %rd = call i32 @lml_fs_read_file_append_to_buf(ptr %path, ptr %contents, i32 64, ptr null)
  %data = load ptr, ptr %contents, align 8
  %same = call i32 @lml_str_eq(ptr %data, ptr @s_cmd_tog)
  call void @lml_buf_free(ptr %contents)
  %rm = call i32 @lml_fs_remove(ptr %path)
  %read = and i32 %rd, %same
  %intact = and i32 %read, %rm
  %both = and i1 %cap, %refused
  %rc = select i1 %both, i32 %intact, i32 0
  call void @lml_test_record(ptr @t_path, i32 %rc)
  ret void
fail:
  call void @lml_test_record(ptr @t_path, i32 0)
  ret void
}

define internal void @test_linux_ipc() nounwind {
entry:
  %sock_path = alloca [256 x i8], align 1
  %rbuf = alloca [64 x i8], align 1
  %sa = alloca [110 x i8], align 2

  %lfd = call i32 @lml_linux_ipc_listen(ptr @s_app_ipc, ptr %sock_path, i32 256)
  %l_ok = icmp sge i32 %lfd, 0
  br i1 %l_ok, label %send_cmd, label %fail

send_cmd:
  %sent = call i32 @lml_linux_ipc_try_send(ptr @s_app_ipc, ptr @s_cmd_tog)
  %n1 = call i32 @lml_linux_ipc_accept_cmd(i32 %lfd, ptr %rbuf, i32 64, i32 100)
  %eq1 = call i32 @lml_str_eq(ptr %rbuf, ptr @s_cmd_tog)

  ; Open a silent peer that never writes and verify accept_cmd times out cleanly.
  %z = call ptr @memset(ptr %sa, i32 0, i64 110)
  store i16 1, ptr %sa, align 2
  %sp = getelementptr i8, ptr %sa, i64 2
  %cp = call i32 @lml_str_copy(ptr %sp, i32 108, ptr %sock_path)
  %cfd = call i32 @socket(i32 1, i32 526337, i32 0)
  %cr = call i32 @connect(i32 %cfd, ptr %sa, i32 110)
  %start = call i64 @test_now_ns()
  %n_to = call i32 @lml_linux_ipc_accept_cmd(i32 %lfd, ptr %rbuf, i32 64, i32 30)
  %end = call i64 @test_now_ns()
  %elapsed = sub i64 %end, %start
  %clock = icmp sge i64 %start, 0
  %slow = icmp sge i64 %elapsed, 25000000
  %timed = and i1 %clock, %slow
  %cl = call i32 @close(i32 %cfd)

  ; Probe only after the timed accept so its EOF cannot satisfy the test.
  ; Live-instance protection (M4): second listen must fail (-1) without unlinking active socket.
  %dup_fd = call i32 @lml_linux_ipc_listen(ptr @s_app_ipc, ptr null, i32 0)
  %ex_live = call i32 @lml_fs_exists(ptr %sock_path)

  call void @lml_linux_ipc_close(i32 %dup_fd, ptr %sock_path)
  call void @lml_linux_ipc_close(i32 %lfd, ptr %sock_path)
  %ex = call i32 @lml_fs_exists(ptr %sock_path)

  %c1 = icmp eq i32 %sent, 1
  %c2 = icmp eq i32 %n1, 6
  %c3 = icmp ne i32 %eq1, 0
  %c4 = icmp eq i32 %cr, 0
  %none = icmp eq i32 %n_to, 0
  %c5 = and i1 %none, %timed
  %c6 = icmp eq i32 %ex, 0
  %c7 = icmp eq i32 %dup_fd, -1
  %c8 = icmp eq i32 %ex_live, 1
  %a1 = and i1 %c1, %c2
  %a2 = and i1 %c3, %c4
  %a3 = and i1 %c5, %c6
  %a4 = and i1 %c7, %c8
  %a12 = and i1 %a1, %a2
  %a34 = and i1 %a3, %a4
  %ok = and i1 %a12, %a34
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_ipc, i32 %oki)
  ret void

fail:
  call void @lml_test_record(ptr @t_ipc, i32 0)
  ret void
}

; Regression (M4/H9): ipc_try_send against a peer that closes immediately must NOT kill
; the process with SIGPIPE (MSG_NOSIGNAL), and invalid app_id traversal must be rejected.
define internal void @test_linux_ipc_hardening() nounwind {
entry:
  %sock_path = alloca [256 x i8], align 1
  %bad_path = alloca [256 x i8], align 1
  %snd = alloca i32, align 4
  %size = alloca i32, align 4

  ; Reject invalid app_id with '/' or '..'
  call void @lml_linux_ipc_sock_path(ptr @s_bad_trav, ptr %bad_path, i32 256)
  %bp0 = load i8, ptr %bad_path, align 1
  %bl_fd = call i32 @lml_linux_ipc_listen(ptr @s_bad_sl, ptr null, i32 0)
  %bs_r = call i32 @lml_linux_ipc_try_send(ptr @s_bad_dd, ptr @s_cmd_tog)

  ; The listener is ready before fork. Use the system AF_UNIX default
  ; SO_SNDBUF to force backpressure even on hosts with large buffers.
  %lfd = call i32 @lml_linux_ipc_listen(ptr @s_app_pipe, ptr %sock_path, i32 256)
  %lok = icmp sge i32 %lfd, 0
  br i1 %lok, label %get_size, label %fail
get_size:
  store i32 4, ptr %size, align 4
  store i32 0, ptr %snd, align 4
  %opt = call i32 @getsockopt(i32 %lfd, i32 1, i32 7, ptr %snd, ptr %size)
  %limit = load i32, ptr %snd, align 4
  %sz = load i32, ptr %size, align 4
  %complete = icmp eq i32 %sz, 4
  %success = icmp eq i32 %opt, 0
  %got = and i1 %success, %complete
  %positive = icmp sgt i32 %limit, 0
  %usable = and i1 %got, %positive
  br i1 %usable, label %alloc_big, label %fail_close
alloc_big:
  %capacity = zext i32 %limit to i64
  %bytes = shl i64 %capacity, 1
  %total = add i64 %bytes, 1
  %big = call ptr @lml_alloc_zero(i64 %total)
  %bok = icmp ne ptr %big, null
  br i1 %bok, label %fill_big, label %fail_close
fill_big:
  call ptr @memset(ptr %big, i32 65, i64 %bytes)
  %pid = call i32 @fork()
  %is_child = icmp eq i32 %pid, 0
  br i1 %is_child, label %child, label %chk_fork
child:
  ; A SIGPIPE in the sender must be reported as a failed child status.
  %sr = call i32 @lml_linux_ipc_try_send(ptr @s_app_pipe, ptr %big)
  call void @_exit(i32 %sr)
  unreachable
chk_fork:
  %fok = icmp sgt i32 %pid, 0
  br i1 %fok, label %parent, label %fail_free
parent:
  %ready = call i1 @wait_readable(i32 %lfd)
  br i1 %ready, label %accept, label %join
accept:
  %cfd = call i32 @accept4(i32 %lfd, ptr null, ptr null, i32 526336)
  %hc = icmp sge i32 %cfd, 0
  br i1 %hc, label %drop, label %join
drop:
  %cl = call i32 @close(i32 %cfd)
  %closed = icmp eq i32 %cl, 0
  br label %join
join:
  %dropped = phi i1 [ false, %parent ], [ false, %accept ], [ %closed, %drop ]
  %child_ok = call i1 @wait_child(i32 %pid)
  call void @lml_free(ptr %big)
  call void @lml_linux_ipc_close(i32 %lfd, ptr %sock_path)

  %k1 = icmp eq i8 %bp0, 0
  %k2 = icmp eq i32 %bl_fd, -1
  %k3 = icmp eq i32 %bs_r, 0
  %k4 = and i1 %dropped, %child_ok
  %a1 = and i1 %k1, %k2
  %a2 = and i1 %k3, %k4
  %ok = and i1 %a1, %a2
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_ipc_hard, i32 %oki)
  ret void

fail_free:
  call void @lml_free(ptr %big)
  br label %fail_close
fail_close:
  call void @lml_linux_ipc_close(i32 %lfd, ptr %sock_path)
  br label %fail
fail:
  call void @lml_test_record(ptr @t_ipc_hard, i32 0)
  ret void
}

define internal void @test_linux_autostart(ptr %tmp_dir) nounwind {
entry:
  %fpath = alloca [512 x i8], align 1
  %adir = alloca [512 x i8], align 1
  %fbuf = alloca %struct.LmlByteBuf, align 8
  %ferr = alloca i32, align 4

  %is0 = call i32 @lml_linux_startup_is_enabled(ptr @s_app_auto)
  %en = call i32 @lml_linux_startup_set_enabled(ptr @s_app_auto, ptr @s_app_name, i32 1)
  %is1 = call i32 @lml_linux_startup_is_enabled(ptr @s_app_auto)

  %c1 = call i32 @lml_str_copy(ptr %fpath, i32 512, ptr %tmp_dir)
  %c2 = call i32 @lml_str_append(ptr %fpath, i32 512, ptr @s_auto_file)
  call void @lml_buf_init(ptr %fbuf)
  %rok = call i32 @lml_fs_read_file_append_to_buf(ptr %fpath, ptr %fbuf, i32 8192, ptr %ferr)
  %fdp = getelementptr %struct.LmlByteBuf, ptr %fbuf, i64 0, i32 0
  %flp = getelementptr %struct.LmlByteBuf, ptr %fbuf, i64 0, i32 1
  %dp = load ptr, ptr %fdp, align 8
  %dl = load i32, ptr %flp, align 4
  %has_d = icmp ne ptr %dp, null
  %has_l = icmp sgt i32 %dl, 40
  %can_chk = and i1 %has_d, %has_l
  br i1 %can_chk, label %chk_hdr, label %after_read

chk_hdr:
  %b0 = load i8, ptr %dp, align 1
  %p1 = getelementptr i8, ptr %dp, i64 1
  %b1 = load i8, ptr %p1, align 1
  %h1 = icmp eq i8 %b0, 91 ; '['
  %h2 = icmp eq i8 %b1, 68 ; 'D'
  %hdr_ok = and i1 %h1, %h2
  br label %after_read

after_read:
  %h_ok = phi i1 [ false, %entry ], [ %hdr_ok, %chk_hdr ]
  call void @lml_buf_free(ptr %fbuf)

  ; Regression (M4): disable must return 0 when autostart dir is read-only and file remains.
  %c3 = call i32 @lml_str_copy(ptr %adir, i32 512, ptr %tmp_dir)
  %c4 = call i32 @lml_str_append(ptr %adir, i32 512, ptr @s_auto_sub)
  %ch_ro = call i32 @chmod(ptr %adir, i32 365) ; 0555
  %ro = icmp eq i32 %ch_ro, 0
  br i1 %ro, label %probe_access, label %restore
probe_access:
  ; AT_EACCESS checks effective credentials, including DAC overrides.
  %access = call i32 @faccessat(i32 -100, ptr %adir, i32 2, i32 512)
  %override = icmp eq i32 %access, 0
  br i1 %override, label %restore, label %check_errno
check_errno:
  %ep = call ptr @__errno_location()
  %errno = load i32, ptr %ep, align 4
  %denied = icmp eq i32 %errno, 13
  br i1 %denied, label %deny, label %restore
deny:
  %dis_ro = call i32 @lml_linux_startup_set_enabled(ptr @s_app_auto, ptr @s_app_name, i32 0)
  %exists = call i32 @lml_fs_exists(ptr %fpath)
  %blocked = icmp eq i32 %dis_ro, 0
  %remains = icmp eq i32 %exists, 1
  %deny_ok = and i1 %blocked, %remains
  br label %restore
restore:
  %permissions = phi i1 [ false, %after_read ], [ true, %probe_access ], [ false, %check_errno ], [ %deny_ok, %deny ]
  %ch_rw = call i32 @chmod(ptr %adir, i32 493)
  %rw = icmp eq i32 %ch_rw, 0
  %mode = and i1 %permissions, %rw
  %wr_hidden = call i32 @lml_fs_write_file_atomic(ptr %fpath, ptr @hidden, i32 45, i32 384, ptr null)
  %enabled = call i32 @lml_linux_startup_is_enabled(ptr @s_app_auto)
  %wrote = icmp eq i32 %wr_hidden, 1
  %disabled = icmp eq i32 %enabled, 0
  %wr_empty = call i32 @lml_fs_write_file_atomic(ptr %fpath, ptr @s_empty, i32 0, i32 384, ptr null)
  %en_empty = call i32 @lml_linux_startup_is_enabled(ptr @s_app_auto)
  %wr_bg = call i32 @lml_fs_write_file_atomic(ptr %fpath, ptr @bad_group, i32 20, i32 384, ptr null)
  %en_bg = call i32 @lml_linux_startup_is_enabled(ptr @s_app_auto)
  %empty_ok0 = icmp eq i32 %wr_empty, 1
  %empty_ok1 = icmp eq i32 %en_empty, 0
  %bg_ok0 = icmp eq i32 %wr_bg, 1
  %bg_ok1 = icmp eq i32 %en_bg, 0
  %e_ok = and i1 %empty_ok0, %empty_ok1
  %g_ok = and i1 %bg_ok0, %bg_ok1
  %hid0 = and i1 %wrote, %disabled
  %hid1 = and i1 %e_ok, %g_ok
  %hidden = and i1 %hid0, %hid1
  %dis = call i32 @lml_linux_startup_set_enabled(ptr @s_app_auto, ptr @s_app_name, i32 0)
  %is2 = call i32 @lml_linux_startup_is_enabled(ptr @s_app_auto)

  %rm1 = call i32 @rmdir(ptr %adir)

  %k1 = icmp eq i32 %is0, 0
  %k2 = icmp eq i32 %en, 1
  %k3 = icmp eq i32 %is1, 1
  %k4 = icmp eq i32 %rok, 1
  %k5 = icmp sgt i32 %dl, 40
  %k6 = icmp eq i32 %dis, 1
  %k7 = icmp eq i32 %is2, 0
  %k8 = and i1 %mode, %hidden
  %ka = and i1 %k1, %k2
  %kb = and i1 %k3, %k4
  %kc = and i1 %k5, %h_ok
  %kd = and i1 %k6, %k7
  %kab = and i1 %ka, %kb
  %kcd = and i1 %kc, %kd
  %k17 = and i1 %kab, %kcd
  %ok = and i1 %k17, %k8
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_auto, i32 %oki)
  ret void
}

; Regression (H9): .desktop % -> %% field-code escaping + newline/CR/traversal rejection.
define internal void @test_linux_autostart_security(ptr %tmp_dir) nounwind {
entry:
  %self_exe = alloca [512 x i8], align 1
  %pct_dir = alloca [512 x i8], align 1
  %pct_exe = alloca [512 x i8], align 1
  %pct_desk = alloca [512 x i8], align 1
  %adir = alloca [512 x i8], align 1
  %ebuf = alloca %struct.LmlByteBuf, align 8
  %dbuf = alloca %struct.LmlByteBuf, align 8
  %ferr = alloca i32, align 4
  %cargv = alloca [4 x ptr], align 8

  ; Reject traversal in app_id and newline/CR injection in app_name
  %r_trav = call i32 @lml_linux_startup_set_enabled(ptr @s_bad_trav, ptr @s_app_name, i32 1)
  %r_sl = call i32 @lml_linux_startup_set_enabled(ptr @s_bad_sl, ptr @s_app_name, i32 1)
  %r_dd = call i32 @lml_linux_startup_set_enabled(ptr @s_bad_dd, ptr @s_app_name, i32 1)
  %r_nl = call i32 @lml_linux_startup_set_enabled(ptr @s_app_auto, ptr @s_bad_nl, i32 1)
  %r_cr = call i32 @lml_linux_startup_set_enabled(ptr @s_app_auto, ptr @s_bad_cr, i32 1)
  %inj_ex = call i32 @lml_linux_startup_is_enabled(ptr @s_app_auto)

  ; Copy current test binary into <tmp_dir>/dir%f_test/app and exec it to verify % -> %% escaping.
  %eok = call i32 @lml_fs_exe_path(ptr %self_exe, i32 512)
  %eh = icmp ne i32 %eok, 0
  br i1 %eh, label %read_self, label %fail

read_self:
  call void @lml_buf_init(ptr %ebuf)
  %rself = call i32 @lml_fs_read_file_append_to_buf(ptr %self_exe, ptr %ebuf, i32 16777216, ptr %ferr)
  %rs_ok = icmp ne i32 %rself, 0
  br i1 %rs_ok, label %write_pct, label %fail_ebuf

write_pct:
  %d1 = call i32 @lml_str_copy(ptr %pct_dir, i32 512, ptr %tmp_dir)
  %d2 = call i32 @lml_str_append(ptr %pct_dir, i32 512, ptr @s_pct_dir)
  %mk1 = call i32 @lml_fs_mkdir_p(ptr %pct_dir, i32 493)
  %created = icmp eq i32 %mk1, 1
  br i1 %created, label %copy_pct, label %fail_ebuf
copy_pct:
  %p1 = call i32 @lml_str_copy(ptr %pct_exe, i32 512, ptr %tmp_dir)
  %p2 = call i32 @lml_str_append(ptr %pct_exe, i32 512, ptr @s_pct_app)
  %edp = getelementptr %struct.LmlByteBuf, ptr %ebuf, i64 0, i32 0
  %elp = getelementptr %struct.LmlByteBuf, ptr %ebuf, i64 0, i32 1
  %ed = load ptr, ptr %edp, align 8
  %el = load i32, ptr %elp, align 4
  %wrp = call i32 @lml_fs_write_file_atomic(ptr %pct_exe, ptr %ed, i32 %el, i32 493, ptr null)
  call void @lml_buf_free(ptr %ebuf)
  %wr_ok = icmp ne i32 %wrp, 0
  br i1 %wr_ok, label %run_pct, label %cleanup_fail

run_pct:
  %ca0 = getelementptr [4 x ptr], ptr %cargv, i64 0, i64 0
  %ca1 = getelementptr [4 x ptr], ptr %cargv, i64 0, i64 1
  %ca2 = getelementptr [4 x ptr], ptr %cargv, i64 0, i64 2
  %ca3 = getelementptr [4 x ptr], ptr %cargv, i64 0, i64 3
  store ptr %pct_exe, ptr %ca0, align 8
  store ptr @s_flag_pct, ptr %ca1, align 8
  store ptr %tmp_dir, ptr %ca2, align 8
  store ptr null, ptr %ca3, align 8
  %pid = call i32 @fork()
  %is_ch = icmp eq i32 %pid, 0
  br i1 %is_ch, label %do_exec, label %fork_check
fork_check:
  %forked = icmp sgt i32 %pid, 0
  br i1 %forked, label %do_wait, label %cleanup_fail

do_exec:
  %exr = call i32 @execv(ptr %pct_exe, ptr %cargv)
  call void @_exit(i32 127)
  unreachable

do_wait:
  %k7 = call i1 @wait_child(i32 %pid)
  %f1 = call i32 @lml_str_copy(ptr %pct_desk, i32 512, ptr %tmp_dir)
  %f2 = call i32 @lml_str_append(ptr %pct_desk, i32 512, ptr @s_pct_desk)
  call void @lml_buf_init(ptr %dbuf)
  %rdesk = call i32 @lml_fs_read_file_append_to_buf(ptr %pct_desk, ptr %dbuf, i32 8192, ptr %ferr)
  %ddp = getelementptr %struct.LmlByteBuf, ptr %dbuf, i64 0, i32 0
  %dd = load ptr, ptr %ddp, align 8
  %rd_ok = icmp ne i32 %rdesk, 0
  %hd = icmp ne ptr %dd, null
  %can_find = and i1 %rd_ok, %hd
  br i1 %can_find, label %chk_pct, label %after_pct

chk_pct:
  %f_esc = call i32 @lml_str_find(ptr %dd, ptr @s_needle_esc)
  %f_raw = call i32 @lml_str_find(ptr %dd, ptr @s_needle_raw)
  %esc_ok = icmp sge i32 %f_esc, 0
  %raw_no = icmp slt i32 %f_raw, 0
  %pct_ok = and i1 %esc_ok, %raw_no
  br label %after_pct

after_pct:
  %p_ok = phi i1 [ false, %do_wait ], [ %pct_ok, %chk_pct ]
  call void @lml_buf_free(ptr %dbuf)

  ; Cleanup temp files & directories
  %u1 = call i32 @lml_fs_remove(ptr %pct_desk)
  %u2 = call i32 @lml_fs_remove(ptr %pct_exe)
  %u3 = call i32 @rmdir(ptr %pct_dir)
  %a1 = call i32 @lml_str_copy(ptr %adir, i32 512, ptr %tmp_dir)
  %a2 = call i32 @lml_str_append(ptr %adir, i32 512, ptr @s_auto_sub)
  %u4 = call i32 @rmdir(ptr %adir)

  %k1 = icmp eq i32 %r_trav, 0
  %k2 = icmp eq i32 %r_sl, 0
  %k3 = icmp eq i32 %r_dd, 0
  %k4 = icmp eq i32 %r_nl, 0
  %k5 = icmp eq i32 %r_cr, 0
  %k6 = icmp eq i32 %inj_ex, 0
  %g1 = and i1 %k1, %k2
  %g2 = and i1 %k3, %k4
  %g3 = and i1 %k5, %k6
  %g4 = and i1 %k7, %p_ok
  %g12 = and i1 %g1, %g2
  %g34 = and i1 %g3, %g4
  %ok = and i1 %g12, %g34
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_auto_sec, i32 %oki)
  ret void

fail_ebuf:
  call void @lml_buf_free(ptr %ebuf)
  br label %fail
cleanup_fail:
  %cu1 = call i32 @lml_fs_remove(ptr %pct_exe)
  %cu2 = call i32 @rmdir(ptr %pct_dir)
  br label %fail
fail:
  call void @lml_test_record(ptr @t_auto_sec, i32 0)
  ret void
}

; Counts how many pixels in a 24x24 buffer match %target.
define internal i32 @count_px_24(ptr captures(none) %pixels, i32 %target) nounwind memory(read) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %loop ]
  %cnt = phi i32 [ 0, %entry ], [ %cnt1, %loop ]
  %i64 = zext i32 %i to i64
  %p = getelementptr i32, ptr %pixels, i64 %i64
  %v = load i32, ptr %p, align 4
  %eq = icmp eq i32 %v, %target
  %inc = zext i1 %eq to i32
  %cnt1 = add i32 %cnt, %inc
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, 576
  br i1 %more, label %loop, label %done
done:
  ret i32 %cnt1
}

; Regression (M2): gfx_canvas NaN/Inf guards + +-1e10f off-screen clipping + color_scaled overflow.
define internal void @test_gfx_canvas_regress() nounwind {
entry:
  %pixels = alloca [576 x i32], align 4
  %cv = alloca %struct.LmlCanvas, align 8
  %nan = fdiv float 0.0, 0.0
  %pinf = fdiv float 1.0, 0.0
  %ninf = fdiv float -1.0, 0.0

  call void @lml_canvas_init(ptr %cv, ptr %pixels, i32 24, i32 24, i32 24)

  ; 1. Huge negative left coord (-2^34 = -1.718e10f) must clip cleanly and draw 20x20 = 400 px
  call void @lml_canvas_clear(ptr %cv, i32 0)
  call void @lml_canvas_fill_rect(ptr %cv, float f0xD0800000, float 0.0, float 20.0, float 20.0, i32 16711680, float 1.0)
  %n_red = call i32 @count_px_24(ptr %pixels, i32 -65536)

  ; 2. Huge positive right coord (+2^34 = +1.718e10f) must clip cleanly and draw 24x20 = 480 px
  call void @lml_canvas_clear(ptr %cv, i32 0)
  call void @lml_canvas_fill_rect(ptr %cv, float 0.0, float 0.0, float f0x50800000, float 20.0, i32 65280, float 1.0)
  %n_grn = call i32 @count_px_24(ptr %pixels, i32 -16711936)

  ; 3. fill_rrect & stroke_rrect with huge off-screen left coord (-2^34)
  call void @lml_canvas_clear(ptr %cv, i32 0)
  call void @lml_canvas_fill_rrect(ptr %cv, float f0xD0800000, float 0.0, float 20.0, float 20.0, float 4.0, i32 255, float 1.0)
  %p_r_in = getelementptr i32, ptr %pixels, i64 245 ; (5, 10)
  %p_r_out = getelementptr i32, ptr %pixels, i64 262 ; (22, 10)
  %v_r_in = load i32, ptr %p_r_in, align 4
  %v_r_out = load i32, ptr %p_r_out, align 4

  call void @lml_canvas_clear(ptr %cv, i32 0)
  call void @lml_canvas_stroke_rrect(ptr %cv, float f0xD0800000, float 2.0, float 20.0, float 22.0, float 4.0, float 2.0, i32 16777215, float 1.0)
  %p_s_edg = getelementptr i32, ptr %pixels, i64 308 ; (20, 12)
  %p_s_mid = getelementptr i32, ptr %pixels, i64 298 ; (10, 12)
  %v_s_edg = load i32, ptr %p_s_edg, align 4
  %v_s_mid = load i32, ptr %p_s_mid, align 4

  ; 4. NaN inputs across all 5 drawing functions must be harmless no-ops (canvas untouched)
  call void @lml_canvas_clear(ptr %cv, i32 0)
  call void @lml_canvas_fill_rect(ptr %cv, float %nan, float 0.0, float 20.0, float 20.0, i32 16711680, float 1.0)
  call void @lml_canvas_fill_rect(ptr %cv, float 0.0, float 0.0, float 20.0, float 20.0, i32 16711680, float %nan)
  call void @lml_canvas_fill_rrect(ptr %cv, float %nan, float 0.0, float 20.0, float 20.0, float 4.0, i32 16711680, float 1.0)
  call void @lml_canvas_fill_rrect(ptr %cv, float 0.0, float 0.0, float 20.0, float 20.0, float %nan, i32 16711680, float 1.0)
  call void @lml_canvas_stroke_rrect(ptr %cv, float 0.0, float 0.0, float 20.0, float 20.0, float 4.0, float %nan, i32 16711680, float 1.0)
  call void @lml_canvas_fill_circle(ptr %cv, float %nan, float 12.0, float 8.0, i32 16711680, float 1.0)
  call void @lml_canvas_fill_circle(ptr %cv, float 12.0, float 12.0, float %pinf, i32 16711680, float 1.0)
  call void @lml_canvas_stroke_circle(ptr %cv, float 12.0, float 12.0, float 8.0, float %nan, i32 16711680, float 1.0)
  %n_blk = call i32 @count_px_24(ptr %pixels, i32 -16777216)

  ; 5. lml_color_scaled & lml_color_over NaN/Inf/huge factor safety
  %cs_nan = call i32 @lml_color_scaled(i32 8405024, float %nan)
  %cs_ni = call i32 @lml_color_scaled(i32 8405024, float %ninf)
  %cs_pi = call i32 @lml_color_scaled(i32 8405024, float %pinf)
  %cs_big = call i32 @lml_color_scaled(i32 8405024, float f0x50800000)
  %co_nan = call i32 @lml_color_over(i32 16777215, float %nan, i32 1122867)

  %k1 = icmp eq i32 %n_red, 400
  %k2 = icmp eq i32 %n_grn, 480
  %k3 = icmp eq i32 %v_r_in, -16776961
  %k4 = icmp eq i32 %v_r_out, -16777216
  %k5 = icmp ne i32 %v_s_edg, -16777216
  %k6 = icmp eq i32 %v_s_mid, -16777216
  %k7 = icmp eq i32 %n_blk, 576
  %k8 = icmp eq i32 %cs_nan, 0
  %k9 = icmp eq i32 %cs_ni, 0
  %k10 = icmp eq i32 %cs_pi, 16777215
  %k11 = icmp eq i32 %cs_big, 16777215
  %k12 = icmp eq i32 %co_nan, 1122867
  %a1 = and i1 %k1, %k2
  %a2 = and i1 %k3, %k4
  %a3 = and i1 %k5, %k6
  %a4 = and i1 %k7, %k8
  %a5 = and i1 %k9, %k10
  %a6 = and i1 %k11, %k12
  %a12 = and i1 %a1, %a2
  %a34 = and i1 %a3, %a4
  %a56 = and i1 %a5, %a6
  %a14 = and i1 %a12, %a34
  %ok = and i1 %a14, %a56
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_gfx_reg, i32 %oki)
  ret void
}

; Cairo returns an error surface on allocation failure. Never inspect its data.
define internal ptr @checked_pixels(ptr %surface) nounwind {
entry:
  call void @cairo_surface_flush(ptr %surface)
  %status = call i32 @cairo_surface_status(ptr %surface)
  %ok = icmp eq i32 %status, 0
  br i1 %ok, label %read, label %fail
read:
  %ptr = call ptr @cairo_image_surface_get_data(ptr %surface)
  ret ptr %ptr
fail:
  ret ptr null
}

define internal i1 @path_preserved(ptr %cr) nounwind {
entry:
  %x = alloca double, align 8
  %y = alloca double, align 8
  call void @cairo_get_current_point(ptr %cr, ptr %x, ptr %y)
  %a = load double, ptr %x, align 8
  %b = load double, ptr %y, align 8
  %left = fcmp oeq double %a, 3.0
  %top = fcmp oeq double %b, 7.0
  %ok = and i1 %left, %top
  ret i1 %ok
}

; Compare right-aligned text in a narrow box with a naturally sized line
; translated to the same right edge and clipped. Wrapping changes the ink.
@t_right = private constant [26 x i8] c"cairo/right_align_no_wrap\00"
define internal void @test_right_align() nounwind {
entry:
  %w = alloca i32, align 4
  %s = call ptr @cairo_image_surface_create(i32 0, i32 64, i32 64)
  %cr = call ptr @cairo_create(ptr %s)
  call void @lml_cairo_measure_text_u8(ptr %cr, ptr @s_sans, double 18.0, i32 400, ptr @s_hello, i32 11, i32 0, ptr %w, ptr null)
  %width = load i32, ptr %w, align 4
  %left = sub i32 64, %width
  call void @lml_cairo_draw_text_u8(ptr %cr, ptr @s_sans, double 18.0, i32 400, ptr @s_hello, i32 11, i32 0, i32 0, i32 32, i32 64, i32 16777215, i32 2)
  call void @lml_cairo_clip_push(ptr %cr, i32 32, i32 0, i32 64, i32 64)
  call void @lml_cairo_draw_text_u8(ptr %cr, ptr @s_sans, double 18.0, i32 400, ptr @s_hello, i32 11, i32 %left, i32 0, i32 64, i32 64, i32 16777215, i32 0)
  call void @lml_cairo_clip_pop(ptr %cr)
  %status = call i32 @cairo_status(ptr %cr)
  %drawn = icmp eq i32 %status, 0
  %narrow = icmp sgt i32 %width, 32
  %valid = and i1 %drawn, %narrow
  %p = call ptr @checked_pixels(ptr %s)
  %data = icmp ne ptr %p, null
  %ready = and i1 %valid, %data
  br i1 %ready, label %start, label %fail
start:
  %stride = call i32 @cairo_image_surface_get_stride(ptr %s)
  %step = sext i32 %stride to i64
  br label %row
row:
  %y = phi i64 [ 0, %start ], [ %next, %advance ]
  %ink = phi i1 [ false, %start ], [ %any, %advance ]
  %off = mul i64 %y, %step
  %a = getelementptr i8, ptr %p, i64 %off
  %b = getelementptr i8, ptr %a, i64 128
  %cmp = call i32 @memcmp(ptr %a, ptr %b, i64 128)
  %equal = icmp eq i32 %cmp, 0
  br i1 %equal, label %advance, label %fail
advance:
  %blank = call i32 @memcmp(ptr %a, ptr @empty_row, i64 128)
  %visible = icmp ne i32 %blank, 0
  %any = or i1 %ink, %visible
  %next = add i64 %y, 1
  %more = icmp ult i64 %next, 64
  br i1 %more, label %row, label %cleanup
fail:
  br label %cleanup
cleanup:
  %pass = phi i1 [ false, %fail ], [ %any, %advance ]
  call void @cairo_destroy(ptr %cr)
  call void @cairo_surface_destroy(ptr %s)
  %rc = zext i1 %pass to i32
  call void @lml_test_record(ptr @t_right, i32 %rc)
  ret void
}
@empty_row = private constant [128 x i8] zeroinitializer

define internal void @test_cairo() nounwind {
entry:
  %cs = alloca %struct.LmlCairoSurface, align 8
  %cv = alloca %struct.LmlCanvas, align 8
  %mw1 = alloca i32, align 4
  %mh1 = alloca i32, align 4
  %mw2 = alloca i32, align 4
  %mh2 = alloca i32, align 4

  call void @lml_cairo_surface_init(ptr %cs)
  %cr = call ptr @lml_cairo_surface_begin(ptr %cs, i32 160, i32 80, i32 192, ptr %cv)
  %ok_cr = icmp ne ptr %cr, null
  br i1 %ok_cr, label %draw, label %fail

draw:
  call void @lml_canvas_clear(ptr %cv, i32 16777215)
  call void @lml_canvas_fill_rrect(ptr %cv, float 4.0, float 4.0, float 156.0, float 76.0, float 8.0, i32 1122867, float 1.0)
  call void @lml_cairo_measure_text_u8(ptr %cr, ptr @s_sans, double 1.400000e+01, i32 400, ptr @s_hello, i32 11, i32 120, ptr %mw1, ptr %mh1)
  call void @lml_cairo_measure_text_w(ptr %cr, ptr @s_sans, double 1.400000e+01, i32 700, ptr @w_hi, i32 120, ptr %mw2, ptr %mh2)
  call void @lml_cairo_clip_push(ptr %cr, i32 0, i32 0, i32 80, i32 40)
  call void @lml_cairo_draw_text_u8(ptr %cr, ptr @s_sans, double 1.400000e+01, i32 400, ptr @s_hello, i32 11, i32 4, i32 4, i32 76, i32 36, i32 0, i32 0)
  call void @lml_cairo_draw_text_w(ptr %cr, ptr @s_sans, double 1.400000e+01, i32 700, ptr @w_hi, i32 4, i32 4, i32 76, i32 36, i32 0, i32 5)
  call void @lml_cairo_draw_text_w(ptr %cr, ptr @s_sans, double 1.400000e+01, i32 400, ptr @w_hi, i32 4, i32 4, i32 76, i32 36, i32 0, i32 6)
  call void @lml_cairo_clip_pop(ptr %cr)

  %ds = call ptr @cairo_image_surface_create(i32 0, i32 80, i32 40)
  %dcr = call ptr @cairo_create(ptr %ds)
  call void @lml_cairo_surface_blit(ptr %cs, ptr %dcr)
  call void @cairo_move_to(ptr %dcr, double 3.0, double 7.0)
  call void @lml_cairo_clip_push(ptr %dcr, i32 0, i32 0, i32 80, i32 40)
  call void @lml_cairo_clip_pop(ptr %dcr)
  %clip_path = call i1 @path_preserved(ptr %dcr)
  call void @lml_cairo_surface_blit_rounded(ptr %cs, ptr %dcr, i32 80, i32 40, double 8.0, i32 0)
  call void @lml_cairo_surface_blit_rounded_at(ptr %cs, ptr %dcr, double 0.0, double 0.0, i32 80, i32 40, double 8.0, i32 1, i32 2236962)
  %blit_path = call i1 @path_preserved(ptr %dcr)
  call void @cairo_destroy(ptr %dcr)
  call void @cairo_surface_destroy(ptr %ds)
  call void @lml_cairo_surface_destroy(ptr %cs)
  call void @lml_cairo_shutdown()

  %w1 = load i32, ptr %mw1, align 4
  %h1 = load i32, ptr %mh1, align 4
  %w2 = load i32, ptr %mw2, align 4
  %h2 = load i32, ptr %mh2, align 4
  %c1 = icmp sgt i32 %w1, 0
  %c2 = icmp sgt i32 %h1, 0
  %c3 = icmp sgt i32 %w2, 0
  %c4 = icmp sgt i32 %h2, 0
  %a1 = and i1 %c1, %c2
  %a2 = and i1 %c3, %c4
  %text = and i1 %a1, %a2
  %paths = and i1 %clip_path, %blit_path
  %ok = and i1 %text, %paths
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_cairo, i32 %oki)
  ret void

fail:
  call void @lml_cairo_surface_destroy(ptr %cs)
  call void @lml_cairo_shutdown()
  call void @lml_test_record(ptr @t_cairo, i32 0)
  ret void
}

; Regression (M3 & L2): null out_w/out_h in measure_text_{u8,w}, rad=0.0 border, and 144 DPI fractional HiDPI.
define internal void @test_cairo_regress() nounwind {
entry:
  %cs = alloca %struct.LmlCairoSurface, align 8
  %cv = alloca %struct.LmlCanvas, align 8
  %mw = alloca i32, align 4
  %mh = alloca i32, align 4

  ; 1. Null out_w / out_h on empty/null strings must not crash
  store i32 99, ptr %mw, align 4
  store i32 99, ptr %mh, align 4
  call void @lml_cairo_measure_text_u8(ptr null, ptr @s_sans, double 1.400000e+01, i32 400, ptr @s_empty, i32 0, i32 100, ptr %mw, ptr null)
  %w_z1 = load i32, ptr %mw, align 4
  call void @lml_cairo_measure_text_u8(ptr null, ptr @s_sans, double 1.400000e+01, i32 400, ptr @s_empty, i32 0, i32 100, ptr null, ptr %mh)
  %h_z1 = load i32, ptr %mh, align 4
  call void @lml_cairo_measure_text_u8(ptr null, ptr @s_sans, double 1.400000e+01, i32 400, ptr null, i32 0, i32 100, ptr null, ptr null)
  store i32 77, ptr %mw, align 4
  store i32 77, ptr %mh, align 4
  call void @lml_cairo_measure_text_w(ptr null, ptr @s_sans, double 1.400000e+01, i32 400, ptr null, i32 100, ptr %mw, ptr null)
  %w_z2 = load i32, ptr %mw, align 4
  call void @lml_cairo_measure_text_w(ptr null, ptr @s_sans, double 1.400000e+01, i32 400, ptr null, i32 100, ptr null, ptr %mh)
  %h_z2 = load i32, ptr %mh, align 4
  ; Null cr guards on clip push/pop must be safe no-ops.
  call void @lml_cairo_clip_push(ptr null, i32 0, i32 0, i32 10, i32 10)
  call void @lml_cairo_clip_pop(ptr null)

  ; 2. blit_rounded_at with rad=0.0, has_border=1 must draw full-opacity red border at (0,0) and (10,0)
  call void @lml_cairo_surface_init(ptr %cs)
  %cr1 = call ptr @lml_cairo_surface_begin(ptr %cs, i32 20, i32 20, i32 96, ptr %cv)
  %begun1 = icmp ne ptr %cr1, null
  br i1 %begun1, label %draw1, label %fail
draw1:
  call void @lml_canvas_clear(ptr %cv, i32 0)
  %ds1 = call ptr @cairo_image_surface_create(i32 0, i32 20, i32 20)
  %dcr1 = call ptr @cairo_create(ptr %ds1)
  call void @lml_cairo_surface_blit_rounded_at(ptr %cs, ptr %dcr1, double 0.0, double 0.0, i32 20, i32 20, double 0.0, i32 1, i32 16711680)
  %d1_ptr = call ptr @checked_pixels(ptr %ds1)
  %pixels1 = icmp ne ptr %d1_ptr, null
  br i1 %pixels1, label %read1, label %bad_surface1
bad_surface1:
  call void @cairo_destroy(ptr %dcr1)
  call void @cairo_surface_destroy(ptr %ds1)
  br label %fail
read1:
  %d1_st = call i32 @cairo_image_surface_get_stride(ptr %ds1)
  %px_tl = load i32, ptr %d1_ptr, align 4
  %p_top10 = getelementptr i32, ptr %d1_ptr, i64 10
  %px_top = load i32, ptr %p_top10, align 4
  %st1_64 = sext i32 %d1_st to i64
  %row10_b = mul i64 %st1_64, 10
  %row10_p = getelementptr i8, ptr %d1_ptr, i64 %row10_b
  %p_mid = getelementptr i32, ptr %row10_p, i64 10
  %px_mid = load i32, ptr %p_mid, align 4
  call void @cairo_destroy(ptr %dcr1)
  call void @cairo_surface_destroy(ptr %ds1)

  ; 3. Fractional HiDPI (144 DPI = 1.5x): physical x in [90..120) maps to logical x in [60..80).
  ;    Under the old integer dpi/96=1 bug, x>=90 was off-screen past 80.
  %cr2 = call ptr @lml_cairo_surface_begin(ptr %cs, i32 120, i32 60, i32 144, ptr %cv)
  %begun2 = icmp ne ptr %cr2, null
  br i1 %begun2, label %draw2, label %fail
draw2:
  call void @lml_canvas_clear(ptr %cv, i32 0)
  call void @lml_canvas_fill_rect(ptr %cv, float 9.000000e+01, float 0.0, float 1.200000e+02, float 6.000000e+01, i32 65280, float 1.0)
  %dpi_p = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 4
  %dpi_v = load i32, ptr %dpi_p, align 4
  %ds2 = call ptr @cairo_image_surface_create(i32 0, i32 80, i32 40)
  %dcr2 = call ptr @cairo_create(ptr %ds2)
  call void @lml_cairo_surface_blit(ptr %cs, ptr %dcr2)
  %d2_ptr = call ptr @checked_pixels(ptr %ds2)
  %pixels2 = icmp ne ptr %d2_ptr, null
  br i1 %pixels2, label %read2, label %bad_surface2
bad_surface2:
  call void @cairo_destroy(ptr %dcr2)
  call void @cairo_surface_destroy(ptr %ds2)
  br label %fail
read2:
  %d2_st = call i32 @cairo_image_surface_get_stride(ptr %ds2)
  %st2_64 = sext i32 %d2_st to i64
  %row20_b = mul i64 %st2_64, 20
  %row20_p = getelementptr i8, ptr %d2_ptr, i64 %row20_b
  %p_l50 = getelementptr i32, ptr %row20_p, i64 50
  %p_l70 = getelementptr i32, ptr %row20_p, i64 70
  %px_l50 = load i32, ptr %p_l50, align 4
  %px_l70 = load i32, ptr %p_l70, align 4
  call void @cairo_destroy(ptr %dcr2)
  call void @cairo_surface_destroy(ptr %ds2)
  call void @lml_cairo_surface_destroy(ptr %cs)
  call void @lml_cairo_shutdown()

  %k1 = icmp eq i32 %w_z1, 0
  %k2 = icmp eq i32 %h_z1, 0
  %k3 = icmp eq i32 %w_z2, 0
  %k4 = icmp eq i32 %h_z2, 0
  %k5 = icmp eq i32 %px_tl, -65536
  %k6 = icmp eq i32 %px_top, -65536
  %k7 = icmp eq i32 %px_mid, -16777216
  %k8 = icmp eq i32 %dpi_v, 144
  %k9 = icmp eq i32 %px_l50, -16777216
  %k10 = icmp eq i32 %px_l70, -16711936
  %a1 = and i1 %k1, %k2
  %a2 = and i1 %k3, %k4
  %a3 = and i1 %k5, %k6
  %a4 = and i1 %k7, %k8
  %a5 = and i1 %k9, %k10
  %a12 = and i1 %a1, %a2
  %a34 = and i1 %a3, %a4
  %a14 = and i1 %a12, %a34
  %ok = and i1 %a14, %a5
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_cairo_reg, i32 %oki)
  ret void
fail:
  call void @lml_cairo_surface_destroy(ptr %cs)
  call void @lml_cairo_shutdown()
  call void @lml_test_record(ptr @t_cairo_reg, i32 0)
  ret void
}

; Regression (H6 & H7): tray_linux set_menu(tray, >0, NULL) guard + UTF-8 boundary truncation
; verified directly with GLib g_utf8_validate & g_variant_new_string (no live D-Bus required).
define internal void @test_tray_regress() nounwind {
entry:
  %tray = alloca %struct.LmlTrayLinux, align 8
  %tip_src = alloca [280 x i8], align 1
  %tip4_src = alloca [264 x i8], align 1
  %lbl_src = alloca [140 x i8], align 1
  %item = alloca %struct.LmlTrayMenuItem, align 8

  %tsz_p = getelementptr %struct.LmlTrayLinux, ptr null, i64 1
  %tsz = ptrtoint ptr %tsz_p to i64
  %z = call ptr @memset(ptr %tray, i32 0, i64 %tsz)

  ; 1. H7: set_menu with count > 0 and items == NULL must not crash and must store item_cnt == 0
  call void @lml_tray_linux_set_menu(ptr %tray, i32 5, ptr null)
  %cnt_p = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 13
  %rev_p = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 6
  %cnt0 = load i32, ptr %cnt_p, align 4
  %rev0 = load i32, ptr %rev_p, align 4

  ; 2. H6: 271-byte Korean UTF-8 tooltip ("a" + 90 * "\xEA\xB0\x80") copied into 256-byte buffer
  ; must truncate cleanly at byte 253 (1 + 84*3), NOT 255 mid-codepoint.
  store i8 97, ptr %tip_src, align 1 ; 'a'
  br label %fill_tip

fill_tip:
  %ti = phi i32 [ 0, %entry ], [ %ti1, %fill_tip ]
  %to0 = mul i32 %ti, 3
  %to1 = add i32 %to0, 1
  %to1_64 = zext i32 %to1 to i64
  %to2_64 = add i64 %to1_64, 1
  %to3_64 = add i64 %to1_64, 2
  %tp1 = getelementptr i8, ptr %tip_src, i64 %to1_64
  %tp2 = getelementptr i8, ptr %tip_src, i64 %to2_64
  %tp3 = getelementptr i8, ptr %tip_src, i64 %to3_64
  store i8 -22, ptr %tp1, align 1 ; 0xEA
  store i8 -80, ptr %tp2, align 1 ; 0xB0
  store i8 -128, ptr %tp3, align 1 ; 0x80
  %ti1 = add i32 %ti, 1
  %tmore = icmp slt i32 %ti1, 90
  br i1 %tmore, label %fill_tip, label %after_tip

after_tip:
  %tend = getelementptr i8, ptr %tip_src, i64 271
  store i8 0, ptr %tend, align 1
  call void @lml_tray_linux_set_tooltip(ptr %tray, ptr %tip_src)
  %tray_tip = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 18, i64 0
  %tip_valid = call i32 @g_utf8_validate(ptr %tray_tip, i64 -1, ptr null)
  %tip_len = call i32 @lml_str_len(ptr %tray_tip)
  ; Re-passing the same over-length UTF-8 tooltip must compare against the truncated copy
  ; and skip D-Bus emission (invalid sentinel conn would crash if emit_signal ran).
  %conn_p = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 0
  store ptr inttoptr (i64 1 to ptr), ptr %conn_p, align 8
  call void @lml_tray_linux_set_tooltip(ptr %tray, ptr %tip_src)
  store ptr null, ptr %conn_p, align 8
  %tip_gv = call ptr @g_variant_new_string(ptr %tray_tip)
  %tip_gv_ok = icmp ne ptr %tip_gv, null
  br i1 %tip_gv_ok, label %unref_tgv, label %prep_tip4

unref_tgv:
  %tref = call ptr @g_variant_ref_sink(ptr %tip_gv)
  call void @g_variant_unref(ptr %tref)
  br label %prep_tip4

prep_tip4:
  ; 2b. 261-byte 4-byte UTF-8 tooltip ("a" + 65 * U+1F600) must truncate to 253 bytes (1 + 63*4)
  ;     and deduplicate on repeated calls without emitting D-Bus signals.
  store i8 97, ptr %tip4_src, align 1
  br label %fill_tip4

fill_tip4:
  %t4i = phi i32 [ 0, %prep_tip4 ], [ %t4i1, %fill_tip4 ]
  %t4o0 = shl i32 %t4i, 2
  %t4o1 = add i32 %t4o0, 1
  %t4o1_64 = zext i32 %t4o1 to i64
  %t4o2_64 = add i64 %t4o1_64, 1
  %t4o3_64 = add i64 %t4o1_64, 2
  %t4o4_64 = add i64 %t4o1_64, 3
  %t4p1 = getelementptr i8, ptr %tip4_src, i64 %t4o1_64
  %t4p2 = getelementptr i8, ptr %tip4_src, i64 %t4o2_64
  %t4p3 = getelementptr i8, ptr %tip4_src, i64 %t4o3_64
  %t4p4 = getelementptr i8, ptr %tip4_src, i64 %t4o4_64
  store i8 -16, ptr %t4p1, align 1 ; 0xF0
  store i8 -97, ptr %t4p2, align 1 ; 0x9F
  store i8 -104, ptr %t4p3, align 1 ; 0x98
  store i8 -128, ptr %t4p4, align 1 ; 0x80
  %t4i1 = add i32 %t4i, 1
  %t4more = icmp slt i32 %t4i1, 65
  br i1 %t4more, label %fill_tip4, label %after_tip4

after_tip4:
  %t4end = getelementptr i8, ptr %tip4_src, i64 261
  store i8 0, ptr %t4end, align 1
  call void @lml_tray_linux_set_tooltip(ptr %tray, ptr %tip4_src)
  %tip4_valid = call i32 @g_utf8_validate(ptr %tray_tip, i64 -1, ptr null)
  %tip4_len = call i32 @lml_str_len(ptr %tray_tip)
  store ptr inttoptr (i64 1 to ptr), ptr %conn_p, align 8
  call void @lml_tray_linux_set_tooltip(ptr %tray, ptr %tip4_src)
  store ptr null, ptr %conn_p, align 8
  br label %prep_lbl

prep_lbl:
  ; 3. H6: 135-byte Korean UTF-8 menu label (45 * 3 bytes) copied into 128-byte buffer
  ; must truncate cleanly at byte 126 (42*3), NOT 127 mid-codepoint.
  br label %fill_lbl

fill_lbl:
  %li = phi i32 [ 0, %prep_lbl ], [ %li1, %fill_lbl ]
  %lo0 = mul i32 %li, 3
  %lo0_64 = zext i32 %lo0 to i64
  %lo1_64 = add i64 %lo0_64, 1
  %lo2_64 = add i64 %lo0_64, 2
  %lp0 = getelementptr i8, ptr %lbl_src, i64 %lo0_64
  %lp1 = getelementptr i8, ptr %lbl_src, i64 %lo1_64
  %lp2 = getelementptr i8, ptr %lbl_src, i64 %lo2_64
  store i8 -22, ptr %lp0, align 1
  store i8 -80, ptr %lp1, align 1
  store i8 -128, ptr %lp2, align 1
  %li1 = add i32 %li, 1
  %lmore = icmp slt i32 %li1, 45
  br i1 %lmore, label %fill_lbl, label %after_lbl

after_lbl:
  %lend = getelementptr i8, ptr %lbl_src, i64 135
  store i8 0, ptr %lend, align 1
  %it_id = getelementptr %struct.LmlTrayMenuItem, ptr %item, i64 0, i32 0
  %it_sep = getelementptr %struct.LmlTrayMenuItem, ptr %item, i64 0, i32 1
  %it_lbl = getelementptr %struct.LmlTrayMenuItem, ptr %item, i64 0, i32 2
  store i32 7, ptr %it_id, align 4
  store i32 0, ptr %it_sep, align 4
  store ptr %lbl_src, ptr %it_lbl, align 8
  call void @lml_tray_linux_set_menu(ptr %tray, i32 1, ptr %item)
  %cnt1 = load i32, ptr %cnt_p, align 4
  %tray_lbl = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 15, i64 0, i64 0
  %lbl_valid = call i32 @g_utf8_validate(ptr %tray_lbl, i64 -1, ptr null)
  %lbl_len = call i32 @lml_str_len(ptr %tray_lbl)
  %lbl_gv = call ptr @g_variant_new_string(ptr %tray_lbl)
  %lbl_gv_ok = icmp ne ptr %lbl_gv, null
  br i1 %lbl_gv_ok, label %unref_lgv, label %finish

unref_lgv:
  %lref = call ptr @g_variant_ref_sink(ptr %lbl_gv)
  call void @g_variant_unref(ptr %lref)
  br label %finish

finish:
  ; Reuse the same slot with a null label. The old text must be cleared.
  store ptr null, ptr %it_lbl, align 8
  call void @lml_tray_linux_set_menu(ptr %tray, i32 1, ptr %item)
  %cleared = load i8, ptr %tray_lbl
  %empty = icmp eq i8 %cleared, 0
  %k1 = icmp eq i32 %cnt0, 0
  %k2 = icmp eq i32 %rev0, 1
  %k3 = icmp ne i32 %tip_valid, 0
  %k4 = icmp eq i32 %tip_len, 253
  %k5 = icmp eq i32 %cnt1, 1
  %k6 = icmp ne i32 %lbl_valid, 0
  %k7 = icmp eq i32 %lbl_len, 126
  %k8 = icmp ne i32 %tip4_valid, 0
  %k9 = icmp eq i32 %tip4_len, 253
  %a1 = and i1 %k1, %k2
  %a2 = and i1 %k3, %k4
  %a3 = and i1 %tip_gv_ok, %k5
  %a4 = and i1 %k6, %k7
  %a5 = and i1 %k8, %k9
  %a12 = and i1 %a1, %a2
  %a34 = and i1 %a3, %a4
  %a14 = and i1 %a12, %a34
  %label_ok = and i1 %a14, %lbl_gv_ok
  %tip4_ok = and i1 %label_ok, %a5
  %ok = and i1 %tip4_ok, %empty
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_tray_reg, i32 %oki)
  ret void
}

define internal void @test_desktop_symbols() nounwind {
entry:
  %len = alloca i32, align 4
  %prev = alloca ptr, align 8
  call void @lml_tray_linux_set_icon_argb_be(ptr null, i32 0, i32 0, ptr null)
  call void @lml_tray_linux_set_scroll_callback(ptr null, ptr null)
  call void @lml_tray_linux_destroy(ptr null)
  %rd0 = call i32 @lml_portal_rd_is_ready()
  call void @lml_portal_stop()

  %l = call i32 @lml_secret_load(ptr null, ptr null, ptr null, i32 0)
  %s = call i32 @lml_secret_save(ptr null, ptr null, ptr null, ptr null, i32 -1)
  %d = call i32 @lml_secret_delete(ptr null, ptr null)
  %ls = or i32 %l, %s
  %lsd = or i32 %ls, %d
  %state = or i32 %lsd, %rd0
  %safe = icmp eq i32 %state, 0

  ; Last test in the process. Force connection failure without ever reading
  ; the user's clipboard or contacting a session bus.
  %unset = call i32 @unsetenv(ptr @wl_fd)
  %display = call i32 @setenv(ptr @wl_display, ptr @offline, i32 1)
  %bus = call i32 @setenv(ptr @bus, ptr @no_bus, i32 1)
  %wl = or i32 %unset, %display
  %env = or i32 %wl, %bus
  %isolated = icmp eq i32 %env, 0
  br i1 %isolated, label %offline, label %fail
offline:
  store i32 -1, ptr %len
  %read = call ptr @lml_wl_clipboard_read_u8_alloc(i32 0, ptr %len)
  %n = load i32, ptr %len
  store i32 -1, ptr %len
  store ptr @s_empty, ptr %prev
  %capture = call ptr @lml_wl_clipboard_capture_trigger_u8_alloc(ptr null, ptr null, i32 1, ptr %prev, ptr %len)
  %old = load ptr, ptr %prev
  %m = load i32, ptr %len
  ; The process bus address is deliberately invalid. No session, input
  ; device or shell tray can be reached here.
  %tray_off = call ptr @lml_tray_linux_create(ptr @offline, ptr @offline, ptr null, ptr null, ptr null)
  %no_tray = icmp eq ptr %tray_off, null
  call void @lml_tray_linux_destroy(ptr %tray_off)
  call void @lml_portal_shortcuts_start(ptr null, ptr null, ptr null, ptr null, ptr null)
  call void @lml_portal_rd_start(ptr null, ptr null, ptr null)
  %key = call i32 @lml_portal_rd_send_key(i32 0, i32 0)
  %combo = call i32 @lml_portal_rd_send_ctrl_key(i32 0)
  call void @lml_portal_rd_release_modifiers()
  %ready_off = call i32 @lml_portal_rd_is_ready()
  %keys = or i32 %key, %combo
  %scheme = call i32 @lml_portal_color_scheme_dark()
  call void @lml_portal_watch_color_scheme(ptr null, ptr null)
  %unavailable = or i32 %scheme, %ready_off
  %sent = or i32 %keys, %unavailable
  %disconnected = icmp eq i32 %sent, 0
  %off = and i1 %no_tray, %disconnected
  %off_rc = zext i1 %off to i32
  call void @lml_test_record(ptr @t_offline, i32 %off_rc)
  %accent = call i32 @lml_portal_accent_color_rgb(i32 0)
  call void @lml_portal_watch_accent_color(ptr null, ptr null)
  call void @lml_portal_stop()
  %a = icmp eq ptr %read, null
  %b = icmp eq ptr %capture, null
  %c = icmp eq ptr %old, null
  %sizes = or i32 %n, %m
  %zero = icmp eq i32 %sizes, 0
  %default = icmp eq i32 %accent, 26560
  %ab = and i1 %a, %b
  %cz = and i1 %c, %zero
  %outputs = and i1 %ab, %cz
  %portal = and i1 %safe, %default
  %ok = and i1 %outputs, %portal
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_syms, i32 %oki)
  ret void
fail:
  call void @lml_test_record(ptr @t_syms, i32 0)
  ret void
}

; Regression (EXT-M2, EXT-M3, EXT-L2): legacy DPI=2 scale, 40000x40000 error surface,
; max_w*1024 overflow clamp, w<=0 blit_rounded_at guard, and >2048B UTF-16 text measurement/draw.
define internal void @test_cairo_ext_audit() nounwind {
entry:
  %cs = alloca %struct.LmlCairoSurface, align 8
  %cv = alloca %struct.LmlCanvas, align 8
  %long_u8 = alloca [2401 x i8], align 1
  %long_w = alloca [801 x i16], align 2
  %mw_big = alloca i32, align 4
  %mh_big = alloca i32, align 4
  %mw_l = alloca i32, align 4
  %mh_l = alloca i32, align 4

  ; 1. EXT-M2: legacy integer scale dpi=2 (160x80 -> 80x40 logical; physical x=[120..160) -> logical x=[60..80))
  call void @lml_cairo_surface_init(ptr %cs)
  %cr2 = call ptr @lml_cairo_surface_begin(ptr %cs, i32 160, i32 80, i32 2, ptr %cv)
  %cr2_ok = icmp ne ptr %cr2, null
  br i1 %cr2_ok, label %chk_m2, label %fail
chk_m2:
  call void @lml_canvas_clear(ptr %cv, i32 0)
  call void @lml_canvas_fill_rect(ptr %cv, float 1.200000e+02, float 0.0, float 1.600000e+02, float 8.000000e+01, i32 65280, float 1.0)
  %dpi_p = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 4
  %dpi_v = load i32, ptr %dpi_p, align 4
  %ds = call ptr @cairo_image_surface_create(i32 0, i32 80, i32 40)
  %dcr = call ptr @cairo_create(ptr %ds)
  call void @lml_cairo_surface_blit(ptr %cs, ptr %dcr)
  ; EXT-L2: w<=0 / h<=0 blit_rounded_at must be a safe no-op
  call void @lml_cairo_surface_blit_rounded_at(ptr %cs, ptr %dcr, double 0.0, double 0.0, i32 0, i32 40, double 8.0, i32 1, i32 16711680)
  call void @lml_cairo_surface_blit_rounded_at(ptr %cs, ptr %dcr, double 0.0, double 0.0, i32 40, i32 -5, double 8.0, i32 1, i32 16711680)
  %d_ptr = call ptr @checked_pixels(ptr %ds)
  %pixels = icmp ne ptr %d_ptr, null
  br i1 %pixels, label %read, label %bad_surface
bad_surface:
  call void @cairo_destroy(ptr %dcr)
  call void @cairo_surface_destroy(ptr %ds)
  br label %fail
read:
  %d_st = call i32 @cairo_image_surface_get_stride(ptr %ds)
  %st64 = sext i32 %d_st to i64
  %row20_b = mul i64 %st64, 20
  %row20_p = getelementptr i8, ptr %d_ptr, i64 %row20_b
  %p50 = getelementptr i32, ptr %row20_p, i64 50
  %p70 = getelementptr i32, ptr %row20_p, i64 70
  %px50 = load i32, ptr %p50, align 4
  %px70 = load i32, ptr %p70, align 4
  call void @cairo_destroy(ptr %dcr)
  call void @cairo_surface_destroy(ptr %ds)

  ; 2. EXT-L2: max_w = INT32_MAX must not wrap negative in Pango width; long >2048B UTF-16 string
  store i32 0, ptr %mw_big, align 4
  store i32 0, ptr %mh_big, align 4
  call void @lml_cairo_measure_text_u8(ptr %cr2, ptr @s_sans, double 1.400000e+01, i32 400, ptr @s_hello, i32 11, i32 2147483647, ptr %mw_big, ptr %mh_big)
  %wb = load i32, ptr %mw_big, align 4
  br label %fill_lw
fill_lw:
  %wi = phi i32 [ 0, %read ], [ %wi1, %fill_lw ]
  %wi64 = zext i32 %wi to i64
  %wp = getelementptr [801 x i16], ptr %long_w, i64 0, i64 %wi64
  ; U+AC00 ('가') = 3 UTF-8 bytes each -> 800 * 3 = 2400 bytes > 2048B stack buffer
  store i16 -21504, ptr %wp, align 2
  %u = getelementptr [3 x i8], ptr %long_u8, i64 %wi64
  store [3 x i8] c"\EA\B0\80", ptr %u, align 1
  %wi1 = add i32 %wi, 1
  %wmore = icmp slt i32 %wi1, 800
  br i1 %wmore, label %fill_lw, label %after_lw
after_lw:
  %nul = getelementptr i8, ptr %long_u8, i64 2400
  store i8 0, ptr %nul
  call void @lml_cairo_measure_text_u8(ptr %cr2, ptr @s_sans, double 12.0, i32 400, ptr %long_u8, i32 2400, i32 0, ptr %mw_l, ptr %mh_l)
  %u8_width = load i32, ptr %mw_l, align 4
  %wend = getelementptr [801 x i16], ptr %long_w, i64 0, i64 800
  store i16 0, ptr %wend, align 2
  store i32 0, ptr %mw_l, align 4
  store i32 0, ptr %mh_l, align 4
  call void @lml_cairo_measure_text_w(ptr %cr2, ptr @s_sans, double 1.200000e+01, i32 400, ptr %long_w, i32 0, ptr %mw_l, ptr %mh_l)
  call void @lml_cairo_draw_text_w(ptr %cr2, ptr @s_sans, double 1.200000e+01, i32 400, ptr %long_w, i32 0, i32 0, i32 160, i32 80, i32 0, i32 16)
  %wl = load i32, ptr %mw_l, align 4
  %hl = load i32, ptr %mh_l, align 4

  ; 3. EXT-M3: 40000x40000 exceeds Cairo's 32767 image surface limit -> must return NULL & clear cs/cv
  %cr_bad = call ptr @lml_cairo_surface_begin(ptr %cs, i32 40000, i32 40000, i32 96, ptr %cv)
  %cs_sp = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 0
  %cs_cp = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 1
  %cv_pp = getelementptr %struct.LmlCanvas, ptr %cv, i64 0, i32 0
  %cs_s = load ptr, ptr %cs_sp, align 8
  %cs_c = load ptr, ptr %cs_cp, align 8
  %cv_p = load ptr, ptr %cv_pp, align 8
  call void @lml_cairo_surface_destroy(ptr %cs)
  call void @lml_cairo_shutdown()

  %k1 = icmp eq i32 %dpi_v, 192
  %k2 = icmp eq i32 %px50, -16777216
  %k3 = icmp eq i32 %px70, -16711936
  %k4 = icmp sgt i32 %wb, 0
  %measured = icmp sgt i32 %wl, 0
  %same_width = icmp eq i32 %wl, %u8_width
  %k5 = and i1 %measured, %same_width
  %k6 = icmp sgt i32 %hl, 0
  %k7 = icmp eq ptr %cr_bad, null
  %k8 = icmp eq ptr %cs_s, null
  %k9 = icmp eq ptr %cs_c, null
  %k10 = icmp eq ptr %cv_p, null
  %a1 = and i1 %k1, %k2
  %a2 = and i1 %k3, %k4
  %a3 = and i1 %k5, %k6
  %a4 = and i1 %k7, %k8
  %a5 = and i1 %k9, %k10
  %a12 = and i1 %a1, %a2
  %a34 = and i1 %a3, %a4
  %a14 = and i1 %a12, %a34
  %ok = and i1 %a14, %a5
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_cairo_ext, i32 %oki)
  ret void
fail:
  call void @lml_cairo_surface_destroy(ptr %cs)
  call void @lml_cairo_shutdown()
  call void @lml_test_record(ptr @t_cairo_ext, i32 0)
  ret void
}

; Regression (EXT-M6, EXT-L4): reject sun_path > 107 bytes + full multi-chunk read in accept_cmd.
define internal void @test_linux_ipc_ext_audit() nounwind {
entry:
  %wake = alloca { i64, i64 }, align 8
  %long_id = alloca [108 x i8], align 1
  %out_p = alloca [256 x i8], align 1
  %sock_path = alloca [256 x i8], align 1
  %rbuf = alloca [64 x i8], align 1
  %sa = alloca [110 x i8], align 2

  ; 1. EXT-M6: 105-char app_id exceeds 107-byte sun_path limit -> must fail cleanly
  %zm = call ptr @memset(ptr %long_id, i32 97, i64 105)
  %end_id = getelementptr [108 x i8], ptr %long_id, i64 0, i64 105
  store i8 0, ptr %end_id, align 1
  call void @lml_linux_ipc_sock_path(ptr %long_id, ptr %out_p, i32 256)
  %op0 = load i8, ptr %out_p, align 1
  %l_bad = call i32 @lml_linux_ipc_listen(ptr %long_id, ptr null, i32 0)
  %s_bad = call i32 @lml_linux_ipc_try_send(ptr %long_id, ptr @s_cmd_tog)

  ; 2. EXT-L4: multi-chunk write ("hello" + 15ms delay + "world" + close) must be read in full
  %lfd = call i32 @lml_linux_ipc_listen(ptr @s_app_chunk, ptr %sock_path, i32 256)
  %lok = icmp sge i32 %lfd, 0
  br i1 %lok, label %do_fork, label %fail
do_fork:
  %pid = call i32 @fork()
  %is_ch = icmp eq i32 %pid, 0
  br i1 %is_ch, label %child, label %chk_pid
child:
  %zs = call ptr @memset(ptr %sa, i32 0, i64 110)
  store i16 1, ptr %sa, align 2
  %sp = getelementptr i8, ptr %sa, i64 2
  %cp = call i32 @lml_str_copy(ptr %sp, i32 108, ptr %sock_path)
  %cfd = call i32 @socket(i32 1, i32 526337, i32 0)
  %cr = call i32 @connect(i32 %cfd, ptr %sa, i32 110)
  %connected = icmp eq i32 %cr, 0
  br i1 %connected, label %first, label %child_fail
first:
  %sent1 = call i1 @send_chunk(i32 %cfd, ptr @s_chunk_p1)
  br i1 %sent1, label %delay, label %child_fail
delay:
  ; CLOCK_MONOTONIC + TIMER_ABSTIME keeps the gap bounded across EINTR.
  %now = call i64 @test_now_ns()
  %valid = icmp sge i64 %now, 0
  %when = add i64 %now, 15000000
  %sec = udiv i64 %when, 1000000000
  %ns = urem i64 %when, 1000000000
  %time = insertvalue { i64, i64 } poison, i64 %sec, 0
  %ts = insertvalue { i64, i64 } %time, i64 %ns, 1
  store { i64, i64 } %ts, ptr %wake, align 8
  br i1 %valid, label %sleep, label %child_fail
sleep:
  %slp = call i32 @clock_nanosleep(i32 1, i32 1, ptr %wake, ptr null)
  switch i32 %slp, label %child_fail [ i32 4, label %sleep
                                      i32 0, label %second ]
second:
  %sent2 = call i1 @send_chunk(i32 %cfd, ptr @s_chunk_p2)
  %ccl = call i32 @close(i32 %cfd)
  %closed = icmp eq i32 %ccl, 0
  %all = and i1 %sent2, %closed
  %status = select i1 %all, i32 0, i32 1
  call void @_exit(i32 %status)
  unreachable
child_fail:
  call void @_exit(i32 1)
  unreachable
chk_pid:
  %fok = icmp sgt i32 %pid, 0
  br i1 %fok, label %parent_wait, label %fail_close
parent_wait:
  store i8 0, ptr %rbuf, align 1
  %ready = call i1 @wait_readable(i32 %lfd)
  br i1 %ready, label %receive, label %join
receive:
  ; Exact-fit buf_cap=11 (10 bytes "helloworld" with no trailing newline) must succeed.
  %n = call i32 @lml_linux_ipc_accept_cmd(i32 %lfd, ptr %rbuf, i32 11, i32 1000)
  br label %join
join:
  %n_got = phi i32 [ 0, %parent_wait ], [ %n, %receive ]
  %child_ok = call i1 @wait_child(i32 %pid)
  call void @lml_linux_ipc_close(i32 %lfd, ptr %sock_path)
  %eq_all = call i32 @lml_str_eq(ptr %rbuf, ptr @s_chunk_all)

  %k1 = icmp eq i8 %op0, 0
  %k2 = icmp eq i32 %l_bad, -1
  %k3 = icmp eq i32 %s_bad, 0
  %k4 = icmp eq i32 %n_got, 10
  %matches = icmp ne i32 %eq_all, 0
  %k5 = and i1 %matches, %child_ok
  %a1 = and i1 %k1, %k2
  %a2 = and i1 %k3, %k4
  %a12 = and i1 %a1, %a2
  %ok = and i1 %a12, %k5
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_ipc_ext, i32 %oki)
  ret void
fail_close:
  call void @lml_linux_ipc_close(i32 %lfd, ptr %sock_path)
  br label %fail
fail:
  call void @lml_test_record(ptr @t_ipc_ext, i32 0)
  ret void
}

define dso_local void @test_ext_platform_extra() nounwind {
entry:
  call void @test_ipc_paths()
  call void @test_linux_ipc()
  call void @test_linux_ipc_hardening()
  call void @test_linux_ipc_ext_audit()
  call void @test_linux_autostart(ptr @g_dyn_tmp_dir)
  call void @test_linux_autostart_security(ptr @g_dyn_tmp_dir)
  call void @test_gfx_canvas_regress()
  call void @test_cairo()
  call void @test_right_align()
  call void @test_cairo_regress()
  call void @test_cairo_ext_audit()
  call void @test_tray_regress()
  call void @test_desktop_symbols()
  ret void
}

define dso_local i32 @main(i32 %argc, ptr %argv) nounwind {
entry:
  %env_cfg = alloca [300 x i8], align 1
  %env_run = alloca [300 x i8], align 1
  %envp = alloca [3 x ptr], align 8

  ; Child helper mode for % field-code escaping test: <exe> --check-pct <tmp_dir>
  %has_args = icmp sge i32 %argc, 3
  br i1 %has_args, label %chk_pct_flag, label %normal_run

chk_pct_flag:
  %a1p = getelementptr ptr, ptr %argv, i64 1
  %a1s = load ptr, ptr %a1p, align 8
  %is_pct = call i32 @lml_str_eq(ptr %a1s, ptr @s_flag_pct)
  %pct_b = icmp ne i32 %is_pct, 0
  br i1 %pct_b, label %run_pct_child, label %normal_run

run_pct_child:
  %a2p = getelementptr ptr, ptr %argv, i64 2
  %a2s = load ptr, ptr %a2p, align 8
  %ce1 = call i32 @lml_str_copy(ptr %env_cfg, i32 300, ptr @s_env_cfg)
  %ce2 = call i32 @lml_str_append(ptr %env_cfg, i32 300, ptr %a2s)
  %cep0 = getelementptr [3 x ptr], ptr %envp, i64 0, i64 0
  %cep1 = getelementptr [3 x ptr], ptr %envp, i64 0, i64 1
  store ptr %env_cfg, ptr %cep0, align 8
  store ptr null, ptr %cep1, align 8
  call void @lml_linux_save_startup(i64 0, ptr null, ptr %envp)
  %pen = call i32 @lml_linux_startup_set_enabled(ptr @s_app_pct, ptr @s_nm_pct, i32 1)
  %pok = icmp eq i32 %pen, 1
  %prc = select i1 %pok, i32 0, i32 1
  ret i32 %prc

normal_run:
  ; mkdtemp creates a fresh 0700 directory atomically, even after PID reuse.
  %template = load [24 x i8], ptr @s_tmp_pfx, align 1
  store [24 x i8] %template, ptr @g_dyn_tmp_dir, align 1
  %tmp = call ptr @mkdtemp(ptr @g_dyn_tmp_dir)
  %made = icmp ne ptr %tmp, null
  br i1 %made, label %setup, label %setup_fail
setup_fail:
  ret i32 1
setup:
  %e1 = call i32 @lml_str_copy(ptr %env_cfg, i32 300, ptr @s_env_cfg)
  %e2 = call i32 @lml_str_append(ptr %env_cfg, i32 300, ptr @g_dyn_tmp_dir)
  %e3 = call i32 @lml_str_copy(ptr %env_run, i32 300, ptr @s_env_run)
  %e4 = call i32 @lml_str_append(ptr %env_run, i32 300, ptr @g_dyn_tmp_dir)
  %ep0 = getelementptr [3 x ptr], ptr %envp, i64 0, i64 0
  %ep1 = getelementptr [3 x ptr], ptr %envp, i64 0, i64 1
  %ep2 = getelementptr [3 x ptr], ptr %envp, i64 0, i64 2
  store ptr %env_cfg, ptr %ep0, align 8
  store ptr %env_run, ptr %ep1, align 8
  store ptr null, ptr %ep2, align 8
  call void @lml_linux_save_startup(i64 0, ptr null, ptr %envp)

  %has_ext = icmp ne ptr @ext_test_run, null
  br i1 %has_ext, label %run_full, label %run_dyn_only

run_full:
  %rc_full = call i32 @ext_test_run()
  br label %finish

run_dyn_only:
  call void @lml_test_reset()
  call void @test_ext_platform_extra()
  %rc_dyn = call i32 @lml_test_finish()
  br label %finish

finish:
  %rc = phi i32 [ %rc_full, %run_full ], [ %rc_dyn, %run_dyn_only ]
  call void @remove_test_lock(ptr @s_app_ipc)
  call void @remove_test_lock(ptr @s_app_pipe)
  call void @remove_test_lock(ptr @s_app_chunk)
  %rm = call i32 @rmdir(ptr @g_dyn_tmp_dir)
  %removed = icmp eq i32 %rm, 0
  %exit = select i1 %removed, i32 %rc, i32 1
  ret i32 %exit
}

declare void @lml_portal_rd_release_modifiers()
declare i32 @lml_portal_rd_send_ctrl_key(i32)
declare i32 @lml_portal_rd_send_key(i32, i32)
declare void @lml_portal_rd_start(ptr, ptr, ptr)
declare void @lml_portal_shortcuts_start(ptr, ptr, ptr, ptr, ptr)
declare ptr @lml_tray_linux_create(ptr, ptr, ptr, ptr, ptr)
@t_offline = private unnamed_addr constant [32 x i8] c"desktop/offline portal and tray\00"

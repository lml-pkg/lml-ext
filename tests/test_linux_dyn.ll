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
declare i32 @lml_buf_push_cstr(ptr, ptr)
declare i32 @lml_buf_push_u32_dec(ptr, i32)
declare i32 @lml_str_len(ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)
declare i32 @lml_str_append(ptr, i32, ptr)
declare i32 @lml_str_eq(ptr, ptr)
declare i32 @lml_str_find(ptr, ptr)
declare i32 @lml_fs_exists(ptr)
declare i32 @lml_fs_mkdir_p(ptr, i32)
declare i32 @lml_fs_remove(ptr)
declare i32 @lml_fs_read_file(ptr, ptr, i32, ptr)
declare i32 @lml_fs_write_file_atomic(ptr, ptr, i32, i32, ptr)
declare i32 @lml_fs_exe_path(ptr, i32)
declare void @lml_test_reset()
declare void @lml_test_record(ptr, i32)
declare i32 @lml_test_finish()

; Optional static test suite entrypoint when linked with test_ext.ll + test_img.ll via `lml test`
declare extern_weak i32 @ext_test_run()

; POSIX libc
declare i32 @getpid()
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
declare void @lml_tray_linux_set_scroll_cb(ptr, ptr)
declare void @lml_tray_linux_destroy(ptr)
declare i32 @lml_portal_accent_color_rgb(i32)
declare void @lml_portal_watch_accent_color(ptr, ptr)
declare i32 @lml_portal_rd_is_ready()
declare void @lml_portal_stop()
declare i32 @lml_secret_load(ptr, ptr, ptr, i32)
declare i32 @lml_secret_save(ptr, ptr, ptr, ptr, i32)
declare i32 @lml_secret_delete(ptr, ptr)
declare ptr @lml_wl_clipboard_read_u8(i32, ptr)
declare ptr @lml_wl_clipboard_capture_trigger_u8(ptr, ptr, i32, ptr, ptr)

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
@t_syms = private unnamed_addr constant [26 x i8] c"ext/linux_desktop_symbols\00", align 1

@s_tmp_pfx = private unnamed_addr constant [18 x i8] c"/tmp/lml-ext-dyn-\00", align 1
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

define internal void @test_linux_ipc() minsize optsize nounwind {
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

  ; Live-instance protection (M4): second listen must fail (-1) without unlinking active socket.
  %dup_fd = call i32 @lml_linux_ipc_listen(ptr @s_app_ipc, ptr null, i32 0)
  %ex_live = call i32 @lml_fs_exists(ptr %sock_path)

  ; Open a silent peer that never writes and verify accept_cmd times out cleanly.
  %z = call ptr @memset(ptr %sa, i32 0, i64 110)
  store i16 1, ptr %sa, align 2
  %sp = getelementptr i8, ptr %sa, i64 2
  %cp = call i32 @lml_str_copy(ptr %sp, i32 108, ptr %sock_path)
  %cfd = call i32 @socket(i32 1, i32 524289, i32 0)
  %cr = call i32 @connect(i32 %cfd, ptr %sa, i32 110)
  %n_to = call i32 @lml_linux_ipc_accept_cmd(i32 %lfd, ptr %rbuf, i32 64, i32 30)
  %cl = call i32 @close(i32 %cfd)
  call void @lml_linux_ipc_close(i32 %lfd, ptr %sock_path)
  %ex = call i32 @lml_fs_exists(ptr %sock_path)

  %c1 = icmp eq i32 %sent, 1
  %c2 = icmp eq i32 %n1, 6
  %c3 = icmp ne i32 %eq1, 0
  %c4 = icmp eq i32 %cr, 0
  %c5 = icmp eq i32 %n_to, 0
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
define internal void @test_linux_ipc_hardening() minsize optsize nounwind {
entry:
  %sock_path = alloca [256 x i8], align 1
  %bad_path = alloca [256 x i8], align 1
  %pfd = alloca %struct.PollFd, align 4
  %wstat = alloca i32, align 4

  ; Reject invalid app_id with '/' or '..'
  call void @lml_linux_ipc_sock_path(ptr @s_bad_trav, ptr %bad_path, i32 256)
  %bp0 = load i8, ptr %bad_path, align 1
  %bl_fd = call i32 @lml_linux_ipc_listen(ptr @s_bad_sl, ptr null, i32 0)
  %bs_r = call i32 @lml_linux_ipc_try_send(ptr @s_bad_dd, ptr @s_cmd_tog)

  ; Open listening socket and fork a peer that accepts and immediately closes without reading.
  %lfd = call i32 @lml_linux_ipc_listen(ptr @s_app_pipe, ptr %sock_path, i32 256)
  %lok = icmp sge i32 %lfd, 0
  br i1 %lok, label %alloc_big, label %fail

alloc_big:
  ; 512 KiB payload exceeds Unix socket SO_SNDBUF so send() reliably hits EPIPE.
  %big = call ptr @lml_alloc_zero(i64 524289)
  %bok = icmp ne ptr %big, null
  br i1 %bok, label %fill_big, label %fail_close

fill_big:
  %mf = call ptr @memset(ptr %big, i32 65, i64 524288)
  %pid = call i32 @fork()
  %is_child = icmp eq i32 %pid, 0
  br i1 %is_child, label %child, label %chk_fork

child:
  %pf_fd = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 0
  %pf_ev = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 1
  %pf_re = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 2
  store i32 %lfd, ptr %pf_fd, align 4
  store i16 1, ptr %pf_ev, align 2
  store i16 0, ptr %pf_re, align 2
  %pv = call i32 @poll(ptr %pfd, i64 1, i32 2000)
  %cfd = call i32 @accept4(i32 %lfd, ptr null, ptr null, i32 526336)
  %hc = icmp sge i32 %cfd, 0
  br i1 %hc, label %child_cl, label %child_ex
child_cl:
  %c1 = call i32 @close(i32 %cfd)
  br label %child_ex
child_ex:
  call void @_exit(i32 0)
  unreachable

chk_fork:
  %fok = icmp sgt i32 %pid, 0
  br i1 %fok, label %parent, label %fail_free

parent:
  %sr = call i32 @lml_linux_ipc_try_send(ptr @s_app_pipe, ptr %big)
  store i32 0, ptr %wstat, align 4
  %wp = call i32 @waitpid(i32 %pid, ptr %wstat, i32 0)
  call void @lml_free(ptr %big)
  call void @lml_linux_ipc_close(i32 %lfd, ptr %sock_path)

  %k1 = icmp eq i8 %bp0, 0
  %k2 = icmp eq i32 %bl_fd, -1
  %k3 = icmp eq i32 %bs_r, 0
  %k4 = icmp eq i32 %sr, 0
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

define internal void @test_linux_autostart(ptr %tmp_dir) minsize optsize nounwind {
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
  %rok = call i32 @lml_fs_read_file(ptr %fpath, ptr %fbuf, i32 8192, ptr %ferr)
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
  %dis_ro = call i32 @lml_linux_startup_set_enabled(ptr @s_app_auto, ptr @s_app_name, i32 0)
  %ch_rw = call i32 @chmod(ptr %adir, i32 493) ; 0755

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
  %k8 = icmp eq i32 %dis_ro, 0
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
define internal void @test_linux_autostart_security(ptr %tmp_dir) minsize optsize nounwind {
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
  %wstat = alloca i32, align 4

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
  %rself = call i32 @lml_fs_read_file(ptr %self_exe, ptr %ebuf, i32 16777216, ptr %ferr)
  %rs_ok = icmp ne i32 %rself, 0
  br i1 %rs_ok, label %write_pct, label %fail_ebuf

write_pct:
  %d1 = call i32 @lml_str_copy(ptr %pct_dir, i32 512, ptr %tmp_dir)
  %d2 = call i32 @lml_str_append(ptr %pct_dir, i32 512, ptr @s_pct_dir)
  %mk1 = call i32 @lml_fs_mkdir_p(ptr %pct_dir, i32 493)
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
  br i1 %is_ch, label %do_exec, label %do_wait

do_exec:
  %exr = call i32 @execv(ptr %pct_exe, ptr %cargv)
  call void @_exit(i32 127)
  unreachable

do_wait:
  store i32 -1, ptr %wstat, align 4
  %wp = call i32 @waitpid(i32 %pid, ptr %wstat, i32 0)
  %st = load i32, ptr %wstat, align 4

  %f1 = call i32 @lml_str_copy(ptr %pct_desk, i32 512, ptr %tmp_dir)
  %f2 = call i32 @lml_str_append(ptr %pct_desk, i32 512, ptr @s_pct_desk)
  call void @lml_buf_init(ptr %dbuf)
  %rdesk = call i32 @lml_fs_read_file(ptr %pct_desk, ptr %dbuf, i32 8192, ptr %ferr)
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
  %k7 = icmp eq i32 %st, 0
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
define internal i32 @count_px_24(ptr captures(none) %pixels, i32 %target) minsize optsize nounwind memory(read) {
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
define internal void @test_gfx_canvas_regress() minsize optsize nounwind {
entry:
  %pixels = alloca [576 x i32], align 4
  %cv = alloca %struct.LmlCanvas, align 8
  %nan = fdiv float 0.0, 0.0
  %pinf = fdiv float 1.0, 0.0
  %ninf = fdiv float -1.0, 0.0

  call void @lml_canvas_init(ptr %cv, ptr %pixels, i32 24, i32 24, i32 24)

  ; 1. Huge negative left coord (-2^34 = -1.718e10f) must clip cleanly and draw 20x20 = 400 px
  call void @lml_canvas_clear(ptr %cv, i32 0)
  call void @lml_canvas_fill_rect(ptr %cv, float 0xC210000000000000, float 0.0, float 20.0, float 20.0, i32 16711680, float 1.0)
  %n_red = call i32 @count_px_24(ptr %pixels, i32 -65536)

  ; 2. Huge positive right coord (+2^34 = +1.718e10f) must clip cleanly and draw 24x20 = 480 px
  call void @lml_canvas_clear(ptr %cv, i32 0)
  call void @lml_canvas_fill_rect(ptr %cv, float 0.0, float 0.0, float 0x4210000000000000, float 20.0, i32 65280, float 1.0)
  %n_grn = call i32 @count_px_24(ptr %pixels, i32 -16711936)

  ; 3. fill_rrect & stroke_rrect with huge off-screen left coord (-2^34)
  call void @lml_canvas_clear(ptr %cv, i32 0)
  call void @lml_canvas_fill_rrect(ptr %cv, float 0xC210000000000000, float 0.0, float 20.0, float 20.0, float 4.0, i32 255, float 1.0)
  %p_r_in = getelementptr i32, ptr %pixels, i64 245 ; (5, 10)
  %p_r_out = getelementptr i32, ptr %pixels, i64 262 ; (22, 10)
  %v_r_in = load i32, ptr %p_r_in, align 4
  %v_r_out = load i32, ptr %p_r_out, align 4

  call void @lml_canvas_clear(ptr %cv, i32 0)
  call void @lml_canvas_stroke_rrect(ptr %cv, float 0xC210000000000000, float 2.0, float 20.0, float 22.0, float 4.0, float 2.0, i32 16777215, float 1.0)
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
  %cs_big = call i32 @lml_color_scaled(i32 8405024, float 0x4210000000000000)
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

define internal void @test_cairo() minsize optsize nounwind {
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
  call void @lml_cairo_surface_blit_rounded(ptr %cs, ptr %dcr, i32 80, i32 40, double 8.0, i32 0)
  call void @lml_cairo_surface_blit_rounded_at(ptr %cs, ptr %dcr, double 0.0, double 0.0, i32 80, i32 40, double 8.0, i32 1, i32 2236962)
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
  %ok = and i1 %a1, %a2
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
define internal void @test_cairo_regress() minsize optsize nounwind {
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

  ; 2. blit_rounded_at with rad=0.0, has_border=1 must draw full-opacity red border at (0,0) and (10,0)
  call void @lml_cairo_surface_init(ptr %cs)
  %cr1 = call ptr @lml_cairo_surface_begin(ptr %cs, i32 20, i32 20, i32 96, ptr %cv)
  call void @lml_canvas_clear(ptr %cv, i32 0)
  %ds1 = call ptr @cairo_image_surface_create(i32 0, i32 20, i32 20)
  %dcr1 = call ptr @cairo_create(ptr %ds1)
  call void @lml_cairo_surface_blit_rounded_at(ptr %cs, ptr %dcr1, double 0.0, double 0.0, i32 20, i32 20, double 0.0, i32 1, i32 16711680)
  call void @cairo_surface_flush(ptr %ds1)
  %d1_ptr = call ptr @cairo_image_surface_get_data(ptr %ds1)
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
  call void @lml_canvas_clear(ptr %cv, i32 0)
  call void @lml_canvas_fill_rect(ptr %cv, float 9.000000e+01, float 0.0, float 1.200000e+02, float 6.000000e+01, i32 65280, float 1.0)
  %dpi_p = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 4
  %dpi_v = load i32, ptr %dpi_p, align 4
  %ds2 = call ptr @cairo_image_surface_create(i32 0, i32 80, i32 40)
  %dcr2 = call ptr @cairo_create(ptr %ds2)
  call void @lml_cairo_surface_blit(ptr %cs, ptr %dcr2)
  call void @cairo_surface_flush(ptr %ds2)
  %d2_ptr = call ptr @cairo_image_surface_get_data(ptr %ds2)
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
}

; Regression (H6 & H7): tray_linux set_menu(tray, >0, NULL) guard + UTF-8 boundary truncation
; verified directly with GLib g_utf8_validate & g_variant_new_string (no live D-Bus required).
define internal void @test_tray_regress() minsize optsize nounwind {
entry:
  %tray = alloca %struct.LmlTrayLinux, align 8
  %tip_src = alloca [280 x i8], align 1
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
  %tip_gv = call ptr @g_variant_new_string(ptr %tray_tip)
  %tip_gv_ok = icmp ne ptr %tip_gv, null
  br i1 %tip_gv_ok, label %unref_tgv, label %prep_lbl

unref_tgv:
  %tref = call ptr @g_variant_ref_sink(ptr %tip_gv)
  call void @g_variant_unref(ptr %tref)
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
  %k1 = icmp eq i32 %cnt0, 0
  %k2 = icmp eq i32 %rev0, 1
  %k3 = icmp ne i32 %tip_valid, 0
  %k4 = icmp eq i32 %tip_len, 253
  %k5 = icmp eq i32 %cnt1, 1
  %k6 = icmp ne i32 %lbl_valid, 0
  %k7 = icmp eq i32 %lbl_len, 126
  %a1 = and i1 %k1, %k2
  %a2 = and i1 %k3, %k4
  %a3 = and i1 %tip_gv_ok, %k5
  %a4 = and i1 %k6, %k7
  %a12 = and i1 %a1, %a2
  %a34 = and i1 %a3, %a4
  %a14 = and i1 %a12, %a34
  %ok = and i1 %a14, %lbl_gv_ok
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_tray_reg, i32 %oki)
  ret void
}

define internal void @test_desktop_symbols() minsize optsize nounwind {
entry:
  call void @lml_tray_linux_set_icon_argb_be(ptr null, i32 0, i32 0, ptr null)
  call void @lml_tray_linux_set_scroll_cb(ptr null, ptr null)
  call void @lml_tray_linux_destroy(ptr null)
  %rd0 = call i32 @lml_portal_rd_is_ready()
  call void @lml_portal_stop()

  %p1 = icmp ne ptr @lml_secret_load, null
  %p2 = icmp ne ptr @lml_secret_save, null
  %p3 = icmp ne ptr @lml_secret_delete, null
  %p4 = icmp ne ptr @lml_wl_clipboard_read_u8, null
  %p5 = icmp ne ptr @lml_wl_clipboard_capture_trigger_u8, null
  %p6 = icmp eq i32 %rd0, 0
  %p7 = icmp ne ptr @lml_portal_accent_color_rgb, null
  %p8 = icmp ne ptr @lml_portal_watch_accent_color, null
  %a1 = and i1 %p1, %p2
  %a2 = and i1 %p3, %p4
  %a3 = and i1 %p5, %p6
  %a4 = and i1 %p7, %p8
  %a12 = and i1 %a1, %a2
  %a34 = and i1 %a3, %a4
  %ok = and i1 %a12, %a34
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_syms, i32 %oki)
  ret void
}

; Regression (EXT-M2, EXT-M3, EXT-L2): legacy DPI=2 scale, 40000x40000 error surface,
; max_w*1024 overflow clamp, w<=0 blit_rounded_at guard, and >2048B UTF-16 text measurement/draw.
define internal void @test_cairo_ext_audit() minsize optsize nounwind {
entry:
  %cs = alloca %struct.LmlCairoSurface, align 8
  %cv = alloca %struct.LmlCanvas, align 8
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
  call void @cairo_surface_flush(ptr %ds)
  %d_ptr = call ptr @cairo_image_surface_get_data(ptr %ds)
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
  %wi = phi i32 [ 0, %chk_m2 ], [ %wi1, %fill_lw ]
  %wi64 = zext i32 %wi to i64
  %wp = getelementptr [801 x i16], ptr %long_w, i64 0, i64 %wi64
  ; U+AC00 ('가') = 3 UTF-8 bytes each -> 800 * 3 = 2400 bytes > 2048B stack buffer
  store i16 -21504, ptr %wp, align 2
  %wi1 = add i32 %wi, 1
  %wmore = icmp slt i32 %wi1, 800
  br i1 %wmore, label %fill_lw, label %after_lw
after_lw:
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
  %k5 = icmp sgt i32 %wl, 2000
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
define internal void @test_linux_ipc_ext_audit() minsize optsize nounwind {
entry:
  %long_id = alloca [108 x i8], align 1
  %out_p = alloca [256 x i8], align 1
  %sock_path = alloca [256 x i8], align 1
  %rbuf = alloca [64 x i8], align 1
  %sa = alloca [110 x i8], align 2
  %wstat = alloca i32, align 4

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
  %cfd = call i32 @socket(i32 1, i32 524289, i32 0)
  %cr = call i32 @connect(i32 %cfd, ptr %sa, i32 110)
  %s1 = call i64 @send(i32 %cfd, ptr @s_chunk_p1, i64 5, i32 16384)
  %slp = call i32 @usleep(i32 15000)
  %s2 = call i64 @send(i32 %cfd, ptr @s_chunk_p2, i64 5, i32 16384)
  %ccl = call i32 @close(i32 %cfd)
  call void @_exit(i32 0)
  unreachable
chk_pid:
  %fok = icmp sgt i32 %pid, 0
  br i1 %fok, label %parent_wait, label %fail_close
parent_wait:
  ; Wait until child connects (accept_cmd returns 0 if no connection yet, retry briefly)
  br label %acc_retry
acc_retry:
  %try = phi i32 [ 0, %parent_wait ], [ %try1, %acc_sleep ]
  %n_got = call i32 @lml_linux_ipc_accept_cmd(i32 %lfd, ptr %rbuf, i32 64, i32 250)
  %got_any = icmp sgt i32 %n_got, 0
  br i1 %got_any, label %got_msg, label %acc_chk
acc_chk:
  %try1 = add i32 %try, 1
  %more_try = icmp slt i32 %try1, 100
  br i1 %more_try, label %acc_sleep, label %got_msg
acc_sleep:
  %slp2 = call i32 @usleep(i32 5000)
  br label %acc_retry
got_msg:
  store i32 0, ptr %wstat, align 4
  %wp = call i32 @waitpid(i32 %pid, ptr %wstat, i32 0)
  call void @lml_linux_ipc_close(i32 %lfd, ptr %sock_path)
  %eq_all = call i32 @lml_str_eq(ptr %rbuf, ptr @s_chunk_all)

  %k1 = icmp eq i8 %op0, 0
  %k2 = icmp eq i32 %l_bad, -1
  %k3 = icmp eq i32 %s_bad, 0
  %k4 = icmp eq i32 %n_got, 10
  %k5 = icmp ne i32 %eq_all, 0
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

define dso_local void @test_ext_platform_extra() minsize optsize nounwind {
entry:
  call void @test_linux_ipc()
  call void @test_linux_ipc_hardening()
  call void @test_linux_ipc_ext_audit()
  call void @test_linux_autostart(ptr @g_dyn_tmp_dir)
  call void @test_linux_autostart_security(ptr @g_dyn_tmp_dir)
  call void @test_gfx_canvas_regress()
  call void @test_cairo()
  call void @test_cairo_regress()
  call void @test_cairo_ext_audit()
  call void @test_tray_regress()
  call void @test_desktop_symbols()
  ret void
}

define dso_local i32 @main(i32 %argc, ptr %argv) minsize optsize nounwind {
entry:
  %tbuf = alloca %struct.LmlByteBuf, align 8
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
  call void @lml_buf_init(ptr %tbuf)
  %b1 = call i32 @lml_buf_push_cstr(ptr %tbuf, ptr @s_tmp_pfx)
  %pid = call i32 @getpid()
  %b2 = call i32 @lml_buf_push_u32_dec(ptr %tbuf, i32 %pid)
  %dp = getelementptr %struct.LmlByteBuf, ptr %tbuf, i64 0, i32 0
  %ds = load ptr, ptr %dp, align 8
  %c0 = call i32 @lml_str_copy(ptr @g_dyn_tmp_dir, i32 256, ptr %ds)
  call void @lml_buf_free(ptr %tbuf)

  %mk = call i32 @lml_fs_mkdir_p(ptr @g_dyn_tmp_dir, i32 448)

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
  %rm = call i32 @rmdir(ptr @g_dyn_tmp_dir)
  ret i32 %rc
}

; tests/test_linux_dyn.ll -- Dynamic Linux integration tests for lml-ext
; (linux IPC + autostart, cairo + PangoCairo, tray_linux, portal, secret, wayland).

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlCanvas = type { ptr, i32, i32, i32, i32, i32, i32, i32 }
%struct.LmlCairoSurface = type { ptr, ptr, i32, i32, i32 }

; lml/core & lml/fs & lml/test
declare ptr @memset(ptr, i32, i64)
declare void @lml_linux_save_startup(i64, ptr, ptr)
declare void @lml_free(ptr)
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_push_cstr(ptr, ptr)
declare i32 @lml_buf_push_u32_dec(ptr, i32)
declare i32 @lml_str_copy(ptr, i32, ptr)
declare i32 @lml_str_append(ptr, i32, ptr)
declare i32 @lml_str_eq(ptr, ptr)
declare i32 @lml_fs_exists(ptr)
declare i32 @lml_fs_mkdir_p(ptr, i32)
declare i32 @lml_fs_read_file(ptr, ptr, i32, ptr)
declare void @lml_test_reset()
declare void @lml_test_record(ptr, i32)
declare i32 @lml_test_finish()

; POSIX libc
declare i32 @getpid()
declare i32 @socket(i32, i32, i32)
declare i32 @connect(i32, ptr, i32)
declare i32 @close(i32)
declare i32 @rmdir(ptr)

; Cairo C API (destination surface for blit tests)
declare ptr @cairo_image_surface_create(i32, i32, i32)
declare ptr @cairo_create(ptr)
declare void @cairo_destroy(ptr)
declare void @cairo_surface_destroy(ptr)

; lml-ext/gfx
declare void @lml_canvas_clear(ptr, i32)
declare void @lml_canvas_fill_rrect(ptr, float, float, float, float, float, i32, float)

; lml-ext/linux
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

@t_ipc = private unnamed_addr constant [32 x i8] c"linux/ipc_roundtrip_and_timeout\00", align 1
@t_auto = private unnamed_addr constant [31 x i8] c"linux/autostart_escape_desktop\00", align 1
@t_cairo = private unnamed_addr constant [25 x i8] c"cairo/surface_pango_blit\00", align 1
@t_syms = private unnamed_addr constant [26 x i8] c"ext/linux_desktop_symbols\00", align 1

@s_tmp_pfx = private unnamed_addr constant [18 x i8] c"/tmp/lml-ext-dyn-\00", align 1
@s_env_cfg = private unnamed_addr constant [17 x i8] c"XDG_CONFIG_HOME=\00", align 1
@s_env_run = private unnamed_addr constant [17 x i8] c"XDG_RUNTIME_DIR=\00", align 1
@s_app_ipc = private unnamed_addr constant [8 x i8] c"ext-ipc\00", align 1
@s_cmd_tog = private unnamed_addr constant [7 x i8] c"toggle\00", align 1
@s_app_auto = private unnamed_addr constant [9 x i8] c"ext-auto\00", align 1
@s_app_name = private unnamed_addr constant [9 x i8] c"Ext Auto\00", align 1
@s_auto_sub = private unnamed_addr constant [11 x i8] c"/autostart\00", align 1
@s_auto_file = private unnamed_addr constant [28 x i8] c"/autostart/ext-auto.desktop\00", align 1
@s_sans = private unnamed_addr constant [5 x i8] c"Sans\00", align 1
@s_hello = private unnamed_addr constant [12 x i8] c"Hello Cairo\00", align 1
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
  %a1 = and i1 %c1, %c2
  %a2 = and i1 %c3, %c4
  %a3 = and i1 %c5, %c6
  %a12 = and i1 %a1, %a2
  %ok = and i1 %a12, %a3
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_ipc, i32 %oki)
  ret void

fail:
  call void @lml_test_record(ptr @t_ipc, i32 0)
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
  %dis = call i32 @lml_linux_startup_set_enabled(ptr @s_app_auto, ptr @s_app_name, i32 0)
  %is2 = call i32 @lml_linux_startup_is_enabled(ptr @s_app_auto)

  %c3 = call i32 @lml_str_copy(ptr %adir, i32 512, ptr %tmp_dir)
  %c4 = call i32 @lml_str_append(ptr %adir, i32 512, ptr @s_auto_sub)
  %rm1 = call i32 @rmdir(ptr %adir)

  %k1 = icmp eq i32 %is0, 0
  %k2 = icmp eq i32 %en, 1
  %k3 = icmp eq i32 %is1, 1
  %k4 = icmp eq i32 %rok, 1
  %k5 = icmp sgt i32 %dl, 40
  %k6 = icmp eq i32 %dis, 1
  %k7 = icmp eq i32 %is2, 0
  %ka = and i1 %k1, %k2
  %kb = and i1 %k3, %k4
  %kc = and i1 %k5, %h_ok
  %kd = and i1 %k6, %k7
  %kab = and i1 %ka, %kb
  %kcd = and i1 %kc, %kd
  %ok = and i1 %kab, %kcd
  %oki = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_auto, i32 %oki)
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

define dso_local i32 @main(i32 %argc, ptr %argv) minsize optsize nounwind {
entry:
  %tbuf = alloca %struct.LmlByteBuf, align 8
  %tmp_dir = alloca [256 x i8], align 1
  %env_cfg = alloca [300 x i8], align 1
  %env_run = alloca [300 x i8], align 1
  %envp = alloca [3 x ptr], align 8

  call void @lml_buf_init(ptr %tbuf)
  %b1 = call i32 @lml_buf_push_cstr(ptr %tbuf, ptr @s_tmp_pfx)
  %pid = call i32 @getpid()
  %b2 = call i32 @lml_buf_push_u32_dec(ptr %tbuf, i32 %pid)
  %dp = getelementptr %struct.LmlByteBuf, ptr %tbuf, i64 0, i32 0
  %ds = load ptr, ptr %dp, align 8
  %c0 = call i32 @lml_str_copy(ptr %tmp_dir, i32 256, ptr %ds)
  call void @lml_buf_free(ptr %tbuf)

  %mk = call i32 @lml_fs_mkdir_p(ptr %tmp_dir, i32 448)

  %e1 = call i32 @lml_str_copy(ptr %env_cfg, i32 300, ptr @s_env_cfg)
  %e2 = call i32 @lml_str_append(ptr %env_cfg, i32 300, ptr %tmp_dir)
  %e3 = call i32 @lml_str_copy(ptr %env_run, i32 300, ptr @s_env_run)
  %e4 = call i32 @lml_str_append(ptr %env_run, i32 300, ptr %tmp_dir)
  %ep0 = getelementptr [3 x ptr], ptr %envp, i64 0, i64 0
  %ep1 = getelementptr [3 x ptr], ptr %envp, i64 0, i64 1
  %ep2 = getelementptr [3 x ptr], ptr %envp, i64 0, i64 2
  store ptr %env_cfg, ptr %ep0, align 8
  store ptr %env_run, ptr %ep1, align 8
  store ptr null, ptr %ep2, align 8
  call void @lml_linux_save_startup(i64 0, ptr null, ptr %envp)

  call void @lml_test_reset()
  call void @test_linux_ipc()
  call void @test_linux_autostart(ptr %tmp_dir)
  call void @test_cairo()
  call void @test_desktop_symbols()
  %rc = call i32 @lml_test_finish()

  %rm = call i32 @rmdir(ptr %tmp_dir)
  ret i32 %rc
}

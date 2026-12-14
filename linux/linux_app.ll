; lml-ext/linux -- Linux desktop application helpers:
;   - Non-blocking single-instance Unix domain socket IPC (GLib/toolkit-agnostic)
;   - XDG Autostart .desktop entry management with Desktop Entry Spec Exec escaping

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.PollFd = type { i32, i16, i16 }
%struct.Timespec = type { i64, i64 }

; lml/core & lml/fs imports
declare ptr @memset(ptr, i32, i64)
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_push_u8(ptr, i8)
declare i32 @lml_buf_push_cstr(ptr, ptr)
declare i32 @lml_buf_push_u32_dec(ptr, i32)
declare i32 @lml_str_len(ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)
declare i32 @lml_str_append(ptr, i32, ptr)

declare i32 @lml_fs_exists(ptr)
declare i32 @lml_fs_mkdir_p(ptr, i32)
declare i32 @lml_fs_remove(ptr)
declare i32 @lml_fs_write_file_atomic(ptr, ptr, i32, i32, ptr)
declare i32 @lml_fs_get_env(ptr, ptr, i32)
declare i32 @lml_fs_user_config_dir(ptr, i32)
declare i32 @lml_fs_exe_path(ptr, i32)

; POSIX libc imports
declare ptr @__errno_location()
declare i32 @getuid()
declare i32 @socket(i32, i32, i32)
declare i32 @bind(i32, ptr, i32)
declare i32 @listen(i32, i32)
declare i32 @accept4(i32, ptr, ptr, i32)
declare i32 @connect(i32, ptr, i32)
declare i32 @poll(ptr, i64, i32)
declare i64 @read(i32, ptr, i64)
declare i64 @send(i32, ptr, i64, i32)
declare i32 @close(i32)
declare i32 @mkdir(ptr, i32)
declare i32 @chmod(ptr, i32)
declare i64 @readlink(ptr, ptr, i64)
declare i32 @clock_gettime(i32, ptr)

@s_env_xdg_run = private unnamed_addr constant [16 x i8] c"XDG_RUNTIME_DIR\00", align 1
@s_tmp_dir_pfx = private unnamed_addr constant [14 x i8] c"/tmp/lml-ipc-\00", align 1
@s_slash = private unnamed_addr constant [2 x i8] c"/\00", align 1
@s_dot_sock = private unnamed_addr constant [6 x i8] c".sock\00", align 1
@s_autostart_dir = private unnamed_addr constant [11 x i8] c"/autostart\00", align 1
@s_dot_desktop = private unnamed_addr constant [9 x i8] c".desktop\00", align 1

@s_de_hdr1 = private unnamed_addr constant [39 x i8] c"[Desktop Entry]\0AType=Application\0AName=\00", align 1
@s_de_hdr2 = private unnamed_addr constant [8 x i8] c"\0AExec=\22\00", align 1
@s_de_ftr = private unnamed_addr constant [49 x i8] c"\22\0ATerminal=false\0AX-GNOME-Autostart-enabled=true\0A\00", align 1

; ============================================================================
; Internal Validation & Timing Helpers
; ============================================================================

; Returns 1 iff app_id is non-empty, contains no '/', '\', '..', or ASCII control
; bytes (< 0x20 or 0x7F), and is not ".".
define internal i32 @is_valid_app_id(ptr %s) minsize optsize nounwind memory(read) {
entry:
  %ok = icmp ne ptr %s, null
  br i1 %ok, label %chk0, label %ret0
chk0:
  %c0 = load i8, ptr %s, align 1
  %ne = icmp ne i8 %c0, 0
  br i1 %ne, label %loop, label %ret0
loop:
  %i = phi i64 [ 0, %chk0 ], [ %i1, %step ]
  %prev = phi i8 [ 0, %chk0 ], [ %c, %step ]
  %p = getelementptr i8, ptr %s, i64 %i
  %c = load i8, ptr %p, align 1
  %end = icmp eq i8 %c, 0
  br i1 %end, label %chk_dot, label %chk_ch
chk_ch:
  %is_ctrl = icmp ult i8 %c, 32
  %is_del = icmp eq i8 %c, 127
  %is_sl = icmp eq i8 %c, 47  ; '/'
  %is_bs = icmp eq i8 %c, 92  ; '\'
  %p_dot = icmp eq i8 %prev, 46
  %c_dot = icmp eq i8 %c, 46
  %is_dd = and i1 %p_dot, %c_dot
  %b1 = or i1 %is_ctrl, %is_del
  %b2 = or i1 %is_sl, %is_bs
  %b12 = or i1 %b1, %b2
  %bad = or i1 %b12, %is_dd
  br i1 %bad, label %ret0, label %step
step:
  %i1 = add i64 %i, 1
  br label %loop
chk_dot:
  %len1 = icmp eq i64 %i, 1
  %is_d = icmp eq i8 %c0, 46
  %single_dot = and i1 %len1, %is_d
  br i1 %single_dot, label %ret0, label %ret1
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; Returns 1 if string contains any ASCII control character (< 0x20 or 0x7F).
define internal i32 @has_ctrl_chars(ptr %s) minsize optsize nounwind memory(read) {
entry:
  %ok = icmp ne ptr %s, null
  br i1 %ok, label %loop, label %ret0
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %step ]
  %p = getelementptr i8, ptr %s, i64 %i
  %c = load i8, ptr %p, align 1
  %end = icmp eq i8 %c, 0
  br i1 %end, label %ret0, label %chk
chk:
  %is_ctrl = icmp ult i8 %c, 32
  %is_del = icmp eq i8 %c, 127
  %bad = or i1 %is_ctrl, %is_del
  br i1 %bad, label %ret1, label %step
step:
  %i1 = add i64 %i, 1
  br label %loop
ret1:
  ret i32 1
ret0:
  ret i32 0
}

define internal i64 @monotonic_ms() minsize optsize nounwind {
entry:
  %ts = alloca %struct.Timespec, align 8
  %r = call i32 @clock_gettime(i32 1, ptr %ts) ; CLOCK_MONOTONIC = 1
  %ok = icmp eq i32 %r, 0
  br i1 %ok, label %calc, label %ret0
calc:
  %sp = getelementptr %struct.Timespec, ptr %ts, i64 0, i32 0
  %np = getelementptr %struct.Timespec, ptr %ts, i64 0, i32 1
  %sec = load i64, ptr %sp, align 8
  %nsec = load i64, ptr %np, align 8
  %ms_s = mul i64 %sec, 1000
  %ms_n = sdiv i64 %nsec, 1000000
  %tot = add i64 %ms_s, %ms_n
  ret i64 %tot
ret0:
  ret i64 0
}

; Builds private per-user fallback directory "/tmp/lml-ipc-<uid>".
define internal i32 @build_tmp_ipc_dir(ptr %out_dir, i32 %cap) minsize optsize nounwind {
entry:
  %ubuf = alloca %struct.LmlByteBuf, align 8
  call void @lml_buf_init(ptr %ubuf)
  %b1 = call i32 @lml_buf_push_cstr(ptr %ubuf, ptr @s_tmp_dir_pfx)
  %uid = call i32 @getuid()
  %b2 = call i32 @lml_buf_push_u32_dec(ptr %ubuf, i32 %uid)
  %ok = and i32 %b1, %b2
  %good = icmp ne i32 %ok, 0
  br i1 %good, label %copy, label %fail
copy:
  %dp = getelementptr %struct.LmlByteBuf, ptr %ubuf, i64 0, i32 0
  %ds = load ptr, ptr %dp, align 8
  %c = call i32 @lml_str_copy(ptr %out_dir, i32 %cap, ptr %ds)
  call void @lml_buf_free(ptr %ubuf)
  ret i32 1
fail:
  call void @lml_buf_free(ptr %ubuf)
  store i8 0, ptr %out_dir, align 1
  ret i32 0
}

; Ensures "/tmp/lml-ipc-<uid>" exists, is not a symlink, and is owner-only (0700).
define internal i32 @ensure_tmp_ipc_dir() minsize optsize nounwind {
entry:
  %dir = alloca [64 x i8], align 1
  %rl = alloca [2 x i8], align 1
  %ok_b = call i32 @build_tmp_ipc_dir(ptr %dir, i32 64)
  %hb = icmp ne i32 %ok_b, 0
  br i1 %hb, label %do_mk, label %ret0
do_mk:
  %mr = call i32 @mkdir(ptr %dir, i32 448) ; 0700
  %mok = icmp eq i32 %mr, 0
  br i1 %mok, label %chk_link, label %chk_eexist
chk_eexist:
  %ep = call ptr @__errno_location()
  %ev = load i32, ptr %ep, align 4
  %is_ex = icmp eq i32 %ev, 17 ; EEXIST
  br i1 %is_ex, label %chk_link, label %ret0
chk_link:
  %rr = call i64 @readlink(ptr %dir, ptr %rl, i64 1)
  %is_sym = icmp sge i64 %rr, 0
  br i1 %is_sym, label %ret0, label %do_chmod
do_chmod:
  %cr = call i32 @chmod(ptr %dir, i32 448) ; fails with EPERM if not owned by EUID
  %cok = icmp eq i32 %cr, 0
  %res = zext i1 %cok to i32
  ret i32 %res
ret0:
  ret i32 0
}

; ============================================================================
; Single-Instance Unix Domain Socket IPC
; ============================================================================

define dso_local void @lml_linux_ipc_sock_path(ptr %app_id, ptr %out_path, i32 %cap) minsize optsize nounwind {
entry:
  %rdir = alloca [256 x i8], align 1
  %tdir = alloca [64 x i8], align 1
  %ok2 = icmp ne ptr %out_path, null
  %ok3 = icmp sgt i32 %cap, 0
  %has_out = and i1 %ok2, %ok3
  br i1 %has_out, label %zero_out, label %done
zero_out:
  store i8 0, ptr %out_path, align 1
  %vid = call i32 @is_valid_app_id(ptr %app_id)
  %id_ok = icmp ne i32 %vid, 0
  br i1 %id_ok, label %chk_xdg, label %done
chk_xdg:
  %hx = call i32 @lml_fs_get_env(ptr @s_env_xdg_run, ptr %rdir, i32 256)
  %is_x0 = icmp ne i32 %hx, 0
  br i1 %is_x0, label %chk_xdg_ne, label %use_tmp
chk_xdg_ne:
  %rx0 = load i8, ptr %rdir, align 1
  %is_x = icmp ne i8 %rx0, 0
  br i1 %is_x, label %fmt_path, label %use_tmp
use_tmp:
  %tok = call i32 @build_tmp_ipc_dir(ptr %tdir, i32 64)
  %ht = icmp ne i32 %tok, 0
  br i1 %ht, label %fmt_path, label %done
fmt_path:
  %dir_p = phi ptr [ %rdir, %chk_xdg_ne ], [ %tdir, %use_tmp ]
  ; Reject paths exceeding sizeof(sockaddr_un.sun_path)-1 (107 bytes) or caller cap-1
  %dlen = call i32 @lml_str_len(ptr %dir_p)
  %ilen = call i32 @lml_str_len(ptr %app_id)
  %dl64 = sext i32 %dlen to i64
  %il64 = sext i32 %ilen to i64
  %cap64 = sext i32 %cap to i64
  %tot0 = add i64 %dl64, %il64
  %tot = add i64 %tot0, 6 ; "/" (1) + ".sock" (5)
  %fit_sun = icmp sle i64 %tot, 107
  %fit_cap = icmp slt i64 %tot, %cap64
  %fits = and i1 %fit_sun, %fit_cap
  br i1 %fits, label %do_fmt, label %done
do_fmt:
  %c1 = call i32 @lml_str_copy(ptr %out_path, i32 %cap, ptr %dir_p)
  %a2 = call i32 @lml_str_append(ptr %out_path, i32 %cap, ptr @s_slash)
  %a3 = call i32 @lml_str_append(ptr %out_path, i32 %cap, ptr %app_id)
  %a4 = call i32 @lml_str_append(ptr %out_path, i32 %cap, ptr @s_dot_sock)
  br label %done
done:
  ret void
}

define dso_local i32 @lml_linux_ipc_try_send(ptr %app_id, ptr %cmd_u8) minsize optsize nounwind {
entry:
  %sa = alloca [110 x i8], align 2
  %vid = call i32 @is_valid_app_id(ptr %app_id)
  %ok1 = icmp ne i32 %vid, 0
  %ok2 = icmp ne ptr %cmd_u8, null
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %prep, label %ret0
prep:
  %z = call ptr @memset(ptr %sa, i32 0, i64 110)
  store i16 1, ptr %sa, align 2 ; AF_UNIX = 1
  %sp = getelementptr i8, ptr %sa, i64 2
  call void @lml_linux_ipc_sock_path(ptr %app_id, ptr %sp, i32 108)
  %s0 = load i8, ptr %sp, align 1
  %has_p = icmp ne i8 %s0, 0
  br i1 %has_p, label %mk_sock, label %ret0
mk_sock:
  ; AF_UNIX(1), SOCK_STREAM(1)|SOCK_CLOEXEC(524288) = 524289
  %fd = call i32 @socket(i32 1, i32 524289, i32 0)
  %fok = icmp sge i32 %fd, 0
  br i1 %fok, label %do_conn, label %ret0
do_conn:
  %cr = call i32 @connect(i32 %fd, ptr %sa, i32 110)
  %cok = icmp eq i32 %cr, 0
  br i1 %cok, label %prep_send, label %chk_conn_err
chk_conn_err:
  %cep = call ptr @__errno_location()
  %cev = load i32, ptr %cep, align 4
  %c_intr = icmp eq i32 %cev, 4 ; EINTR
  br i1 %c_intr, label %do_conn, label %fail_cl
prep_send:
  %len = call i32 @lml_str_len(ptr %cmd_u8)
  %l64 = sext i32 %len to i64
  %has_b = icmp sgt i64 %l64, 0
  br i1 %has_b, label %send_loop, label %send_ok
send_loop:
  %off = phi i64 [ 0, %prep_send ], [ %off_next, %send_step ], [ %off, %send_intr ]
  %rem = sub i64 %l64, %off
  %ptr_cur = getelementptr i8, ptr %cmd_u8, i64 %off
  ; MSG_NOSIGNAL = 16384 (prevents SIGPIPE on closed peer)
  %wr = call i64 @send(i32 %fd, ptr %ptr_cur, i64 %rem, i32 16384)
  %pos = icmp sgt i64 %wr, 0
  br i1 %pos, label %send_step, label %chk_send_err
send_step:
  %off_next = add i64 %off, %wr
  %more = icmp slt i64 %off_next, %l64
  br i1 %more, label %send_loop, label %send_ok
chk_send_err:
  %is_neg = icmp slt i64 %wr, 0
  br i1 %is_neg, label %chk_send_eintr, label %fail_cl
chk_send_eintr:
  %sep = call ptr @__errno_location()
  %sev = load i32, ptr %sep, align 4
  %s_intr = icmp eq i32 %sev, 4 ; EINTR
  br i1 %s_intr, label %send_intr, label %fail_cl
send_intr:
  br label %send_loop
send_ok:
  %cl1 = call i32 @close(i32 %fd)
  ret i32 1
fail_cl:
  %cl0 = call i32 @close(i32 %fd)
  br label %ret0
ret0:
  ret i32 0
}

define dso_local i32 @lml_linux_ipc_listen(ptr %app_id, ptr %out_sock_path, i32 %path_cap) minsize optsize nounwind {
entry:
  %sa = alloca [110 x i8], align 2
  %rdir = alloca [256 x i8], align 1
  %rl = alloca [2 x i8], align 1
  %vid = call i32 @is_valid_app_id(ptr %app_id)
  %ok1 = icmp ne i32 %vid, 0
  br i1 %ok1, label %chk_dir, label %ret_neg
chk_dir:
  %hx = call i32 @lml_fs_get_env(ptr @s_env_xdg_run, ptr %rdir, i32 256)
  %is_x0 = icmp ne i32 %hx, 0
  br i1 %is_x0, label %chk_dir_ne, label %mk_tmp_dir
chk_dir_ne:
  %rd0 = load i8, ptr %rdir, align 1
  %is_x = icmp ne i8 %rd0, 0
  br i1 %is_x, label %prep, label %mk_tmp_dir
mk_tmp_dir:
  %dok = call i32 @ensure_tmp_ipc_dir()
  %dgood = icmp ne i32 %dok, 0
  br i1 %dgood, label %prep, label %ret_neg
prep:
  %z = call ptr @memset(ptr %sa, i32 0, i64 110)
  store i16 1, ptr %sa, align 2 ; AF_UNIX = 1
  %sp = getelementptr i8, ptr %sa, i64 2
  call void @lml_linux_ipc_sock_path(ptr %app_id, ptr %sp, i32 108)
  %s0 = load i8, ptr %sp, align 1
  %has_p = icmp ne i8 %s0, 0
  br i1 %has_p, label %mk_sock, label %ret_neg
mk_sock:
  ; SOCK_STREAM(1)|SOCK_CLOEXEC(524288)|SOCK_NONBLOCK(2048) = 526337
  %fd = call i32 @socket(i32 1, i32 526337, i32 0)
  %fok = icmp sge i32 %fd, 0
  br i1 %fok, label %do_bind, label %ret_neg
do_bind:
  %br = call i32 @bind(i32 %fd, ptr %sa, i32 110)
  %bok = icmp eq i32 %br, 0
  br i1 %bok, label %post_bind, label %chk_eaddr
chk_eaddr:
  %ep = call ptr @__errno_location()
  %ev = load i32, ptr %ep, align 4
  %inuse = icmp eq i32 %ev, 98 ; EADDRINUSE
  br i1 %inuse, label %probe_live, label %fail_cl
probe_live:
  ; Probe whether another live instance owns the socket before unlinking stale file.
  %pfd = call i32 @socket(i32 1, i32 524289, i32 0)
  %pok = icmp sge i32 %pfd, 0
  br i1 %pok, label %do_probe, label %fail_cl
do_probe:
  %pcr = call i32 @connect(i32 %pfd, ptr %sa, i32 110)
  %is_live = icmp eq i32 %pcr, 0
  br i1 %is_live, label %probe_live_close, label %probe_err
probe_live_close:
  %pcl_l = call i32 @close(i32 %pfd)
  br label %fail_cl
probe_err:
  %pep = call ptr @__errno_location()
  %pev = load i32, ptr %pep, align 4
  %p_intr = icmp eq i32 %pev, 4 ; EINTR
  br i1 %p_intr, label %do_probe, label %probe_done_err
probe_done_err:
  %pcl = call i32 @close(i32 %pfd)
  ; Only unlink when connect() definitively returned ECONNREFUSED (111)
  %is_refused = icmp eq i32 %pev, 111
  br i1 %is_refused, label %chk_sym_stale, label %fail_cl
chk_sym_stale:
  %rr = call i64 @readlink(ptr %sp, ptr %rl, i64 1)
  %is_sym = icmp sge i64 %rr, 0
  br i1 %is_sym, label %fail_cl, label %rm_stale
rm_stale:
  %ul = call i32 @lml_fs_remove(ptr %sp)
  %br2 = call i32 @bind(i32 %fd, ptr %sa, i32 110)
  %bok2 = icmp eq i32 %br2, 0
  br i1 %bok2, label %post_bind, label %fail_cl
post_bind:
  %chm = call i32 @chmod(ptr %sp, i32 384) ; 0600
  %lr = call i32 @listen(i32 %fd, i32 8)
  %lok = icmp eq i32 %lr, 0
  br i1 %lok, label %save_path, label %fail_unlink
save_path:
  %has_o = icmp ne ptr %out_sock_path, null
  %has_c = icmp sgt i32 %path_cap, 0
  %do_cp = and i1 %has_o, %has_c
  br i1 %do_cp, label %cp_path, label %ret_fd
cp_path:
  %c = call i32 @lml_str_copy(ptr %out_sock_path, i32 %path_cap, ptr %sp)
  br label %ret_fd
ret_fd:
  ret i32 %fd
fail_unlink:
  %ul_f = call i32 @lml_fs_remove(ptr %sp)
  br label %fail_cl
fail_cl:
  %cl = call i32 @close(i32 %fd)
  br label %ret_neg
ret_neg:
  ret i32 -1
}

define dso_local i32 @lml_linux_ipc_accept_cmd(i32 %listen_fd, ptr %out_buf, i32 %buf_cap, i32 %timeout_ms) minsize optsize nounwind {
entry:
  %pfd = alloca %struct.PollFd, align 4
  %ok1 = icmp sge i32 %listen_fd, 0
  %ok2 = icmp ne ptr %out_buf, null
  %ok3 = icmp sgt i32 %buf_cap, 1
  %a1 = and i1 %ok1, %ok2
  %ok = and i1 %a1, %ok3
  br i1 %ok, label %prep_acc, label %ret0
prep_acc:
  store i8 0, ptr %out_buf, align 1
  br label %acc
acc:
  ; SOCK_NONBLOCK(2048)|SOCK_CLOEXEC(524288) = 526336
  %cfd = call i32 @accept4(i32 %listen_fd, ptr null, ptr null, i32 526336)
  %ok_c = icmp sge i32 %cfd, 0
  br i1 %ok_c, label %wait_init, label %chk_acc_err
chk_acc_err:
  %aep = call ptr @__errno_location()
  %aev = load i32, ptr %aep, align 4
  %a_intr = icmp eq i32 %aev, 4 ; EINTR
  br i1 %a_intr, label %acc, label %ret0
wait_init:
  %has_to = icmp sgt i32 %timeout_ms, 0
  %to = select i1 %has_to, i32 %timeout_ms, i32 50
  %to64 = sext i32 %to to i64
  %t0 = call i64 @monotonic_ms()
  %dead = add i64 %t0, %to64
  %max32 = sub i32 %buf_cap, 1
  %max64 = sext i32 %max32 to i64
  %pf_fd = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 0
  %pf_ev = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 1
  %pf_re = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 2
  br label %wait_rd
wait_rd:
  %tot_w = phi i64 [ 0, %wait_init ], [ %tot_w, %poll_retry ], [ %tot_r, %rd_wait_more ]
  %now = call i64 @monotonic_ms()
  %diff = sub i64 %dead, %now
  %still = icmp sgt i64 %diff, 0
  br i1 %still, label %do_poll, label %rd_finish
do_poll:
  %too_big = icmp sgt i64 %diff, 2147483647
  %diff_c = select i1 %too_big, i64 2147483647, i64 %diff
  %rem32 = trunc i64 %diff_c to i32
  store i32 %cfd, ptr %pf_fd, align 4
  store i16 1, ptr %pf_ev, align 2 ; POLLIN
  store i16 0, ptr %pf_re, align 2
  %pv = call i32 @poll(ptr %pfd, i64 1, i32 %rem32)
  %ready = icmp sgt i32 %pv, 0
  br i1 %ready, label %rd_loop, label %chk_poll_err
chk_poll_err:
  %p_neg = icmp slt i32 %pv, 0
  br i1 %p_neg, label %chk_poll_eintr, label %rd_finish
chk_poll_eintr:
  %pep = call ptr @__errno_location()
  %pev = load i32, ptr %pep, align 4
  %p_intr = icmp eq i32 %pev, 4 ; EINTR
  br i1 %p_intr, label %poll_retry, label %rd_finish
poll_retry:
  br label %wait_rd
rd_loop:
  %tot_r = phi i64 [ %tot_w, %do_poll ], [ %tot_next, %rd_cont ], [ %tot_r, %rd_eintr ]
  %rem_b = sub i64 %max64, %tot_r
  %has_room = icmp sgt i64 %rem_b, 0
  br i1 %has_room, label %do_rd, label %rd_finish
do_rd:
  %dst_p = getelementptr i8, ptr %out_buf, i64 %tot_r
  %n = call i64 @read(i32 %cfd, ptr %dst_p, i64 %rem_b)
  %n_pos = icmp sgt i64 %n, 0
  br i1 %n_pos, label %scan_nl_init, label %chk_rd_end
scan_nl_init:
  %tot_next = add i64 %tot_r, %n
  br label %scan_nl
scan_nl:
  %si = phi i64 [ 0, %scan_nl_init ], [ %si1, %scan_nl_step ]
  %sp_c = getelementptr i8, ptr %dst_p, i64 %si
  %sc_b = load i8, ptr %sp_c, align 1
  %is_nl = icmp eq i8 %sc_b, 10 ; '\n'
  br i1 %is_nl, label %rd_finish, label %scan_nl_step
scan_nl_step:
  %si1 = add i64 %si, 1
  %smore = icmp slt i64 %si1, %n
  br i1 %smore, label %scan_nl, label %chk_cap_full
chk_cap_full:
  %full = icmp sge i64 %tot_next, %max64
  br i1 %full, label %rd_finish, label %rd_cont
rd_cont:
  br label %rd_loop
chk_rd_end:
  %r_neg = icmp slt i64 %n, 0
  br i1 %r_neg, label %chk_rd_err, label %rd_finish
chk_rd_err:
  %rep = call ptr @__errno_location()
  %rev = load i32, ptr %rep, align 4
  %r_intr = icmp eq i32 %rev, 4 ; EINTR
  br i1 %r_intr, label %rd_eintr, label %chk_rd_eagain
rd_eintr:
  br label %rd_loop
chk_rd_eagain:
  %r_ag = icmp eq i32 %rev, 11 ; EAGAIN/EWOULDBLOCK
  br i1 %r_ag, label %rd_wait_more, label %rd_finish
rd_wait_more:
  br label %wait_rd
rd_finish:
  %tot_fin = phi i64 [ %tot_w, %wait_rd ], [ %tot_w, %chk_poll_err ], [ %tot_w, %chk_poll_eintr ], [ %tot_r, %rd_loop ], [ %tot_next, %scan_nl ], [ %tot_next, %chk_cap_full ], [ %tot_r, %chk_rd_end ], [ %tot_r, %chk_rd_eagain ]
  %cl1 = call i32 @close(i32 %cfd)
  %pos = icmp sgt i64 %tot_fin, 0
  br i1 %pos, label %term, label %ret0
term:
  %np = getelementptr i8, ptr %out_buf, i64 %tot_fin
  store i8 0, ptr %np, align 1
  %n32 = trunc i64 %tot_fin to i32
  ret i32 %n32
ret0:
  ret i32 0
}

define dso_local void @lml_linux_ipc_close(i32 %listen_fd, ptr %sock_path) minsize optsize nounwind {
entry:
  %has_fd = icmp sge i32 %listen_fd, 0
  br i1 %has_fd, label %do_cl, label %chk_path
do_cl:
  %cl = call i32 @close(i32 %listen_fd)
  br label %chk_path
chk_path:
  %has_p = icmp ne ptr %sock_path, null
  br i1 %has_p, label %chk_p0, label %done
chk_p0:
  %c0 = load i8, ptr %sock_path, align 1
  %nz = icmp ne i8 %c0, 0
  br i1 %nz, label %do_ul, label %done
do_ul:
  %ul = call i32 @lml_fs_remove(ptr %sock_path)
  br label %done
done:
  ret void
}

; ============================================================================
; XDG Autostart .desktop Entry
; ============================================================================

define internal i32 @build_autostart_paths(ptr %app_id, ptr %dir, i32 %dcap, ptr %file, i32 %fcap) minsize optsize nounwind {
entry:
  %vid = call i32 @is_valid_app_id(ptr %app_id)
  %ok1 = icmp ne i32 %vid, 0
  br i1 %ok1, label %get_cfg, label %ret0
get_cfg:
  %okc = call i32 @lml_fs_user_config_dir(ptr %dir, i32 %dcap)
  %hc = icmp ne i32 %okc, 0
  br i1 %hc, label %finish, label %ret0
finish:
  %a1 = call i32 @lml_str_append(ptr %dir, i32 %dcap, ptr @s_autostart_dir)
  %f1 = call i32 @lml_str_copy(ptr %file, i32 %fcap, ptr %dir)
  %f2 = call i32 @lml_str_append(ptr %file, i32 %fcap, ptr @s_slash)
  %f3 = call i32 @lml_str_append(ptr %file, i32 %fcap, ptr %app_id)
  %f4 = call i32 @lml_str_append(ptr %file, i32 %fcap, ptr @s_dot_desktop)
  ret i32 1
ret0:
  store i8 0, ptr %dir, align 1
  store i8 0, ptr %file, align 1
  ret i32 0
}

; Escapes an executable path for a double-quoted Exec="..." argument per the
; freedesktop Desktop Entry Specification (string-value, quoted-arg, and % field-code escaping).
; Rejects ASCII control characters (< 0x20 or 0x7F).
define internal i32 @push_desktop_exec_escaped(ptr %buf, ptr captures(none) %exe) minsize optsize nounwind {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %step ]
  %p = getelementptr i8, ptr %exe, i64 %i
  %c = load i8, ptr %p, align 1
  %done = icmp eq i8 %c, 0
  br i1 %done, label %ret1, label %chk_ctrl
chk_ctrl:
  %is_ctrl = icmp ult i8 %c, 32
  %is_del = icmp eq i8 %c, 127
  %bad_c = or i1 %is_ctrl, %is_del
  br i1 %bad_c, label %ret0, label %chk_pct
chk_pct:
  %is_pct = icmp eq i8 %c, 37 ; '%'
  br i1 %is_pct, label %emit_pct2, label %chk_bs
emit_pct2:
  %p1 = call i32 @lml_buf_push_u8(ptr %buf, i8 37)
  %p2 = call i32 @lml_buf_push_u8(ptr %buf, i8 37)
  %ok_pct = and i32 %p1, %p2
  br label %chk_ok
chk_bs:
  %is_bs = icmp eq i8 %c, 92 ; '\'
  br i1 %is_bs, label %emit_bs4, label %chk_q
emit_bs4:
  %e1 = call i32 @lml_buf_push_u8(ptr %buf, i8 92)
  %e2 = call i32 @lml_buf_push_u8(ptr %buf, i8 92)
  %e3 = call i32 @lml_buf_push_u8(ptr %buf, i8 92)
  %e4 = call i32 @lml_buf_push_u8(ptr %buf, i8 92)
  %ok12 = and i32 %e1, %e2
  %ok34 = and i32 %e3, %e4
  %ok_bs = and i32 %ok12, %ok34
  br label %chk_ok
chk_q:
  %is_dq = icmp eq i8 %c, 34 ; '"'
  %is_dl = icmp eq i8 %c, 36 ; '$'
  %is_bt = icmp eq i8 %c, 96 ; '`'
  %q1 = or i1 %is_dq, %is_dl
  %need_esc = or i1 %q1, %is_bt
  br i1 %need_esc, label %emit_esc, label %emit_raw
emit_esc:
  %s1 = call i32 @lml_buf_push_u8(ptr %buf, i8 92)
  %s2 = call i32 @lml_buf_push_u8(ptr %buf, i8 92)
  %s3 = call i32 @lml_buf_push_u8(ptr %buf, i8 %c)
  %ok_s12 = and i32 %s1, %s2
  %ok_es = and i32 %ok_s12, %s3
  br label %chk_ok
emit_raw:
  %ok_rw = call i32 @lml_buf_push_u8(ptr %buf, i8 %c)
  br label %chk_ok
chk_ok:
  %ok = phi i32 [ %ok_pct, %emit_pct2 ], [ %ok_bs, %emit_bs4 ], [ %ok_es, %emit_esc ], [ %ok_rw, %emit_raw ]
  %good = icmp ne i32 %ok, 0
  br i1 %good, label %step, label %ret0
step:
  %i1 = add i64 %i, 1
  br label %loop
ret1:
  ret i32 1
ret0:
  ret i32 0
}

define dso_local i32 @lml_linux_startup_is_enabled(ptr %app_id) minsize optsize nounwind {
entry:
  %dir = alloca [1024 x i8], align 1
  %file = alloca [1024 x i8], align 1
  %ok = call i32 @build_autostart_paths(ptr %app_id, ptr %dir, i32 1024, ptr %file, i32 1024)
  %is_ok = icmp ne i32 %ok, 0
  br i1 %is_ok, label %chk, label %ret0
chk:
  %ex = call i32 @lml_fs_exists(ptr %file)
  ret i32 %ex
ret0:
  ret i32 0
}

define dso_local i32 @lml_linux_startup_set_enabled(ptr %app_id, ptr %app_name, i32 %enable) minsize optsize nounwind {
entry:
  %dir = alloca [1024 x i8], align 1
  %file = alloca [1024 x i8], align 1
  %exe = alloca [1024 x i8], align 1
  %buf = alloca %struct.LmlByteBuf, align 8
  %ok = call i32 @build_autostart_paths(ptr %app_id, ptr %dir, i32 1024, ptr %file, i32 1024)
  %is_ok = icmp ne i32 %ok, 0
  br i1 %is_ok, label %dispatch, label %ret0
dispatch:
  %en = icmp ne i32 %enable, 0
  br i1 %en, label %do_enable, label %do_disable
do_disable:
  %ul = call i32 @lml_fs_remove(ptr %file)
  %ul_ok = icmp ne i32 %ul, 0
  br i1 %ul_ok, label %ret1_dis, label %chk_gone
chk_gone:
  %still = call i32 @lml_fs_exists(ptr %file)
  %gone = icmp eq i32 %still, 0
  %dis_r = zext i1 %gone to i32
  ret i32 %dis_r
ret1_dis:
  ret i32 1
do_enable:
  %has_nm = icmp ne ptr %app_name, null
  %use_nm = select i1 %has_nm, ptr %app_name, ptr %app_id
  %nm_bad = call i32 @has_ctrl_chars(ptr %use_nm)
  %nm_ok = icmp eq i32 %nm_bad, 0
  br i1 %nm_ok, label %get_exe, label %ret0
get_exe:
  %eok = call i32 @lml_fs_exe_path(ptr %exe, i32 1024)
  %has_e = icmp ne i32 %eok, 0
  br i1 %has_e, label %chk_exe, label %ret0
chk_exe:
  %exe_bad = call i32 @has_ctrl_chars(ptr %exe)
  %exe_ok = icmp eq i32 %exe_bad, 0
  br i1 %exe_ok, label %mk_dir, label %ret0
mk_dir:
  %mk = call i32 @lml_fs_mkdir_p(ptr %dir, i32 493) ; 0755
  %mk_ok = icmp ne i32 %mk, 0
  br i1 %mk_ok, label %build_de, label %ret0
build_de:
  call void @lml_buf_init(ptr %buf)
  %b1 = call i32 @lml_buf_push_cstr(ptr %buf, ptr @s_de_hdr1)
  %b2 = call i32 @lml_buf_push_cstr(ptr %buf, ptr %use_nm)
  %b3 = call i32 @lml_buf_push_cstr(ptr %buf, ptr @s_de_hdr2)
  %b4 = call i32 @push_desktop_exec_escaped(ptr %buf, ptr %exe)
  %b5 = call i32 @lml_buf_push_cstr(ptr %buf, ptr @s_de_ftr)
  %b12 = and i32 %b1, %b2
  %b34 = and i32 %b3, %b4
  %b14 = and i32 %b12, %b34
  %bok = and i32 %b14, %b5
  %bgood = icmp ne i32 %bok, 0
  br i1 %bgood, label %do_write, label %fail_buf
do_write:
  %dp = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 0
  %lp = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 1
  %d = load ptr, ptr %dp, align 8
  %l = load i32, ptr %lp, align 4
  %wr = call i32 @lml_fs_write_file_atomic(ptr %file, ptr %d, i32 %l, i32 420, ptr null)
  call void @lml_buf_free(ptr %buf)
  ret i32 %wr
fail_buf:
  call void @lml_buf_free(ptr %buf)
  br label %ret0
ret0:
  ret i32 0
}

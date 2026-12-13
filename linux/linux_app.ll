; lml-ext/linux -- Linux desktop application helpers:
;   - Non-blocking single-instance Unix domain socket IPC (GLib/toolkit-agnostic)
;   - XDG Autostart .desktop entry management with Desktop Entry Spec Exec escaping

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.PollFd = type { i32, i16, i16 }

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
declare i32 @getuid()
declare i32 @socket(i32, i32, i32)
declare i32 @bind(i32, ptr, i32)
declare i32 @listen(i32, i32)
declare i32 @accept4(i32, ptr, ptr, i32)
declare i32 @connect(i32, ptr, i32)
declare i32 @poll(ptr, i64, i32)
declare i64 @read(i32, ptr, i64)
declare i64 @write(i32, ptr, i64)
declare i32 @close(i32)

@s_env_xdg_run = private unnamed_addr constant [16 x i8] c"XDG_RUNTIME_DIR\00", align 1
@s_tmp_pfx = private unnamed_addr constant [6 x i8] c"/tmp/\00", align 1
@s_slash = private unnamed_addr constant [2 x i8] c"/\00", align 1
@s_dash = private unnamed_addr constant [2 x i8] c"-\00", align 1
@s_dot_sock = private unnamed_addr constant [6 x i8] c".sock\00", align 1
@s_autostart_dir = private unnamed_addr constant [11 x i8] c"/autostart\00", align 1
@s_dot_desktop = private unnamed_addr constant [9 x i8] c".desktop\00", align 1

@s_de_hdr1 = private unnamed_addr constant [39 x i8] c"[Desktop Entry]\0AType=Application\0AName=\00", align 1
@s_de_hdr2 = private unnamed_addr constant [8 x i8] c"\0AExec=\22\00", align 1
@s_de_ftr = private unnamed_addr constant [49 x i8] c"\22\0ATerminal=false\0AX-GNOME-Autostart-enabled=true\0A\00", align 1

; ============================================================================
; Single-Instance Unix Domain Socket IPC
; ============================================================================

define dso_local void @lml_linux_ipc_sock_path(ptr %app_id, ptr %out_path, i32 %cap) minsize optsize nounwind {
entry:
  %rdir = alloca [256 x i8], align 1
  %ubuf = alloca %struct.LmlByteBuf, align 8
  %ok1 = icmp ne ptr %app_id, null
  %ok2 = icmp ne ptr %out_path, null
  %ok3 = icmp sgt i32 %cap, 0
  %a1 = and i1 %ok1, %ok2
  %ok = and i1 %a1, %ok3
  br i1 %ok, label %chk_xdg, label %done
chk_xdg:
  store i8 0, ptr %out_path, align 1
  %hx = call i32 @lml_fs_get_env(ptr @s_env_xdg_run, ptr %rdir, i32 256)
  %is_x = icmp ne i32 %hx, 0
  br i1 %is_x, label %use_xdg, label %use_tmp
use_xdg:
  %c1 = call i32 @lml_str_copy(ptr %out_path, i32 %cap, ptr %rdir)
  %a2 = call i32 @lml_str_append(ptr %out_path, i32 %cap, ptr @s_slash)
  %a3 = call i32 @lml_str_append(ptr %out_path, i32 %cap, ptr %app_id)
  %a4 = call i32 @lml_str_append(ptr %out_path, i32 %cap, ptr @s_dot_sock)
  br label %done
use_tmp:
  call void @lml_buf_init(ptr %ubuf)
  %b1 = call i32 @lml_buf_push_cstr(ptr %ubuf, ptr @s_tmp_pfx)
  %b2 = call i32 @lml_buf_push_cstr(ptr %ubuf, ptr %app_id)
  %b3 = call i32 @lml_buf_push_cstr(ptr %ubuf, ptr @s_dash)
  %uid = call i32 @getuid()
  %b4 = call i32 @lml_buf_push_u32_dec(ptr %ubuf, i32 %uid)
  %b5 = call i32 @lml_buf_push_cstr(ptr %ubuf, ptr @s_dot_sock)
  %dp = getelementptr %struct.LmlByteBuf, ptr %ubuf, i64 0, i32 0
  %ds = load ptr, ptr %dp, align 8
  %c2 = call i32 @lml_str_copy(ptr %out_path, i32 %cap, ptr %ds)
  call void @lml_buf_free(ptr %ubuf)
  br label %done
done:
  ret void
}

define dso_local i32 @lml_linux_ipc_try_send(ptr %app_id, ptr %cmd_u8) minsize optsize nounwind {
entry:
  %sa = alloca [110 x i8], align 2
  %ok1 = icmp ne ptr %app_id, null
  %ok2 = icmp ne ptr %cmd_u8, null
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %prep, label %ret0
prep:
  %z = call ptr @memset(ptr %sa, i32 0, i64 110)
  store i16 1, ptr %sa, align 2 ; AF_UNIX = 1
  %sp = getelementptr i8, ptr %sa, i64 2
  call void @lml_linux_ipc_sock_path(ptr %app_id, ptr %sp, i32 108)
  ; AF_UNIX(1), SOCK_STREAM(1)|SOCK_CLOEXEC(524288) = 524289
  %fd = call i32 @socket(i32 1, i32 524289, i32 0)
  %fok = icmp sge i32 %fd, 0
  br i1 %fok, label %do_conn, label %ret0
do_conn:
  %cr = call i32 @connect(i32 %fd, ptr %sa, i32 110)
  %cok = icmp eq i32 %cr, 0
  br i1 %cok, label %do_send, label %fail_cl
do_send:
  %len = call i32 @lml_str_len(ptr %cmd_u8)
  %l64 = sext i32 %len to i64
  %wr = call i64 @write(i32 %fd, ptr %cmd_u8, i64 %l64)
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
  %ok1 = icmp ne ptr %app_id, null
  br i1 %ok1, label %prep, label %ret_neg
prep:
  %z = call ptr @memset(ptr %sa, i32 0, i64 110)
  store i16 1, ptr %sa, align 2 ; AF_UNIX = 1
  %sp = getelementptr i8, ptr %sa, i64 2
  call void @lml_linux_ipc_sock_path(ptr %app_id, ptr %sp, i32 108)
  %ul = call i32 @lml_fs_remove(ptr %sp)
  ; SOCK_STREAM(1)|SOCK_CLOEXEC(524288)|SOCK_NONBLOCK(2048) = 526337
  %fd = call i32 @socket(i32 1, i32 526337, i32 0)
  %fok = icmp sge i32 %fd, 0
  br i1 %fok, label %do_bind, label %ret_neg
do_bind:
  %br = call i32 @bind(i32 %fd, ptr %sa, i32 110)
  %bok = icmp eq i32 %br, 0
  br i1 %bok, label %do_listen, label %fail_cl
do_listen:
  %lr = call i32 @listen(i32 %fd, i32 8)
  %lok = icmp eq i32 %lr, 0
  br i1 %lok, label %save_path, label %fail_cl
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
  br i1 %ok, label %acc, label %ret0
acc:
  store i8 0, ptr %out_buf, align 1
  ; SOCK_NONBLOCK(2048)|SOCK_CLOEXEC(524288) = 526336
  %cfd = call i32 @accept4(i32 %listen_fd, ptr null, ptr null, i32 526336)
  %ok_c = icmp sge i32 %cfd, 0
  br i1 %ok_c, label %wait_rd, label %ret0
wait_rd:
  %has_to = icmp sgt i32 %timeout_ms, 0
  %to = select i1 %has_to, i32 %timeout_ms, i32 50
  %pf_fd = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 0
  %pf_ev = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 1
  %pf_re = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 2
  store i32 %cfd, ptr %pf_fd, align 4
  store i16 1, ptr %pf_ev, align 2 ; POLLIN
  store i16 0, ptr %pf_re, align 2
  %pv = call i32 @poll(ptr %pfd, i64 1, i32 %to)
  %ready = icmp sgt i32 %pv, 0
  br i1 %ready, label %rd, label %close_idle
close_idle:
  %cl0 = call i32 @close(i32 %cfd)
  br label %ret0
rd:
  %max32 = sub i32 %buf_cap, 1
  %max64 = sext i32 %max32 to i64
  %n = call i64 @read(i32 %cfd, ptr %out_buf, i64 %max64)
  %cl1 = call i32 @close(i32 %cfd)
  %pos = icmp sgt i64 %n, 0
  br i1 %pos, label %term, label %ret0
term:
  %np = getelementptr i8, ptr %out_buf, i64 %n
  store i8 0, ptr %np, align 1
  %n32 = trunc i64 %n to i32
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
  %ok1 = icmp ne ptr %app_id, null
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
; freedesktop Desktop Entry Specification (string-value + quoted-arg escaping).
define internal i32 @push_desktop_exec_escaped(ptr %buf, ptr %exe) minsize optsize nounwind {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %step ]
  %p = getelementptr i8, ptr %exe, i64 %i
  %c = load i8, ptr %p, align 1
  %done = icmp eq i8 %c, 0
  br i1 %done, label %ret1, label %chk_bs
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
  %ok = phi i32 [ %ok_bs, %emit_bs4 ], [ %ok_es, %emit_esc ], [ %ok_rw, %emit_raw ]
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
  ret i32 1
do_enable:
  %mk = call i32 @lml_fs_mkdir_p(ptr %dir, i32 493) ; 0755
  %mk_ok = icmp ne i32 %mk, 0
  br i1 %mk_ok, label %get_exe, label %ret0
get_exe:
  %eok = call i32 @lml_fs_exe_path(ptr %exe, i32 1024)
  %has_e = icmp ne i32 %eok, 0
  br i1 %has_e, label %build_de, label %ret0
build_de:
  %has_nm = icmp ne ptr %app_name, null
  %use_nm = select i1 %has_nm, ptr %app_name, ptr %app_id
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

; lml-ext/linux -- Linux desktop application helpers:
;   - Non-blocking single-instance Unix domain socket IPC (GLib/toolkit-agnostic)
;   - XDG Autostart .desktop entry management with Desktop Entry Spec Exec escaping

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.PollFd = type { i32, i16, i16 }
%struct.Timespec = type { i64, i64 }

; lml/core & lml/fs imports
declare ptr @memset(ptr, i32, i64)
declare void @lml_cpu_relax()
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_push_u8(ptr, i8)
declare i32 @lml_buf_push_cstr(ptr, ptr)
declare i32 @lml_buf_push_u32_dec(ptr, i32)
declare i32 @lml_str_copy(ptr, i32, ptr)
declare i32 @lml_str_append(ptr, i32, ptr)

declare i32 @lml_fs_mkdir_p(ptr, i32)
declare i32 @lml_fs_write_file_atomic(ptr, ptr, i32, i32, ptr)
declare i32 @lml_fs_exe_path(ptr, i32)

; POSIX libc imports
declare ptr @__errno_location()
declare i32 @geteuid()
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
declare i64 @strlen(ptr)
declare i32 @statx(i32, ptr, i32, i32, ptr)
declare i32 @open(ptr, i32, ...)
declare i32 @flock(i32, i32)
declare i32 @unlink(ptr)
declare i32 @lml_sys_o_directory()
declare i32 @getsockopt(i32, i32, i32, ptr, ptr)
declare ptr @malloc(i64)
declare void @free(ptr)
@s_lock = private constant [6 x i8] c".lock\00"
@s_empty = private constant [1 x i8] zeroinitializer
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
define internal i32 @is_valid_app_id(ptr %s) nounwind memory(read) {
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
define internal i32 @has_ctrl_chars(ptr %s) nounwind memory(read) {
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

define internal i64 @monotonic_ms() nounwind {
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
define internal i32 @build_tmp_ipc_dir(ptr %out_dir, i32 %cap) nounwind {
entry:
  %ubuf = alloca %struct.LmlByteBuf, align 8
  call void @lml_buf_init(ptr %ubuf)
  %b1 = call i32 @lml_buf_push_cstr(ptr %ubuf, ptr @s_tmp_dir_pfx)
  %uid = call i32 @geteuid()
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

; statx uses the same layout on both Linux targets. AT_EMPTY_PATH gives
; fstat semantics on a descriptor, AT_SYMLINK_NOFOLLOW gives lstat on a path.
%FileId = type { i64, i64 }
define internal i1 @owned_node(i32 %fd, ptr %path, i16 %type, ptr captures(none) %id) nounwind {
entry:
  %st = alloca [256 x i8], align 8
  %r = call i32 @statx(i32 %fd, ptr %path, i32 4352, i32 265, ptr %st)
  %ok = icmp eq i32 %r, 0
  br i1 %ok, label %check, label %fail
check:
  %mask = load i32, ptr %st
  %bits = and i32 %mask, 265
  %valid = icmp eq i32 %bits, 265
  %up = getelementptr i8, ptr %st, i64 20
  %uid = load i32, ptr %up
  %me = call i32 @geteuid()
  %mine = icmp eq i32 %uid, %me
  %mp = getelementptr i8, ptr %st, i64 28
  %mode = load i16, ptr %mp
  %kind = and i16 %mode, -4096
  %match = icmp eq i16 %kind, %type
  %good = and i1 %mine, %match
  %accept = and i1 %good, %valid
  br i1 %accept, label %save, label %fail
save:
  %ip = getelementptr i8, ptr %st, i64 32
  %ino = load i64, ptr %ip
  %dp = getelementptr i8, ptr %st, i64 136
  %dev = load i64, ptr %dp
  store i64 %ino, ptr %id
  %out = getelementptr i64, ptr %id, i64 1
  store i64 %dev, ptr %out
  ret i1 true
fail:
  ret i1 false
}

define internal i1 @same_socket(i32 %fd, ptr %path, ptr captures(none) %expected) nounwind {
entry:
  %id = alloca %FileId, align 8
  %ok = call i1 @owned_node(i32 %fd, ptr %path, i16 49152, ptr %id)
  br i1 %ok, label %compare, label %fail
compare:
  %a = load i128, ptr %id, align 8
  %b = load i128, ptr %expected, align 8
  %match = icmp eq i128 %a, %b
  ret i1 %match
fail:
  ret i1 false
}

; Keep the lock file in place so every contender locks the same inode.
define internal i32 @ipc_lock(ptr %path) nounwind {
entry:
  %name = alloca [113 x i8], align 1
  %id = alloca %FileId, align 8
  %len = call i64 @strlen(ptr %path)
  %fits = icmp ult i64 %len, 108
  br i1 %fits, label %make, label %fail
make:
  call i32 @lml_str_copy(ptr %name, i32 113, ptr %path)
  call i32 @lml_str_append(ptr %name, i32 113, ptr @s_lock)
  %dir = call i32 @lml_sys_o_directory()
  %nofollow = shl i32 %dir, 1
  ; O_RDWR | O_CREAT | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW
  %flags = or i32 %nofollow, 526402
  %fd = call i32 (ptr, i32, ...) @open(ptr %name, i32 %flags, i32 384)
  %opened = icmp sge i32 %fd, 0
  br i1 %opened, label %validate, label %fail
validate:
  %regular = call i1 @owned_node(i32 %fd, ptr @s_empty, i16 32768, ptr %id)
  br i1 %regular, label %lock, label %unlock
lock:
  %r = call i32 @flock(i32 %fd, i32 6) ; LOCK_EX | LOCK_NB
  %ok = icmp eq i32 %r, 0
  br i1 %ok, label %done, label %unlock
done:
  ret i32 %fd
unlock:
  call i32 @close(i32 %fd)
  br label %fail
fail:
  ret i32 -1
}

; Linux sockfs and the bound filesystem node have distinct dev/ino pairs.
; Remember both under the same descriptor. Only list manipulation spins.
%Listener = type { ptr, i32, %FileId, %FileId }
@listeners = internal global ptr null
@list_busy = internal global i8 0

define internal ptr @listener_record(i32 %fd, ptr %insert) nounwind {
entry:
  br label %acquire
acquire:
  %busy = atomicrmw xchg ptr @list_busy, i8 1 acquire
  %locked = icmp eq i8 %busy, 0
  br i1 %locked, label %start, label %spin
spin:
  call void @lml_cpu_relax()
  br label %acquire
start:
  %head = load ptr, ptr @listeners
  %add = icmp ne ptr %insert, null
  br i1 %add, label %push, label %loop
push:
  store ptr %head, ptr %insert
  store ptr %insert, ptr @listeners
  br label %done
loop:
  %link = phi ptr [ @listeners, %start ], [ %cur, %test ]
  %cur = load ptr, ptr %link
  %empty = icmp eq ptr %cur, null
  br i1 %empty, label %done, label %test
test:
  %slot = getelementptr %Listener, ptr %cur, i32 0, i32 1
  %key = load i32, ptr %slot
  %found = icmp eq i32 %key, %fd
  br i1 %found, label %pop, label %loop
pop:
  %next = load ptr, ptr %cur
  store ptr %next, ptr %link
  br label %done
done:
  %result = phi ptr [ null, %push ], [ null, %loop ], [ %cur, %pop ]
  store atomic i8 0, ptr @list_busy release, align 1
  ret ptr %result
}

define internal i32 @ensure_tmp_ipc_dir() nounwind {
entry:
  %dir = alloca [64 x i8], align 1
  %id = alloca %FileId, align 8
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
  %owned = call i1 @owned_node(i32 -100, ptr %dir, i16 16384, ptr %id)
  br i1 %owned, label %do_chmod, label %ret0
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

; API: Construct the application socket pathname in caller storage of cap bytes. Does not open the socket.
define dso_local void @lml_linux_ipc_sock_path(ptr %app_id, ptr %out_path, i32 %cap) nounwind {
entry:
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
  %rdir = call ptr @absolute_env(ptr @s_env_xdg_run)
  %is_x = icmp ne ptr %rdir, null
  br i1 %is_x, label %fmt_path, label %use_tmp
use_tmp:
  %tok = call i32 @build_tmp_ipc_dir(ptr %tdir, i32 64)
  %ht = icmp ne i32 %tok, 0
  br i1 %ht, label %fmt_path, label %done
fmt_path:
  %dir_p = phi ptr [ %rdir, %chk_xdg ], [ %tdir, %use_tmp ]
  ; Reject paths exceeding sizeof(sockaddr_un.sun_path)-1 (107 bytes) or caller cap-1
  %dl64 = call i64 @strlen(ptr %dir_p)
  %il64 = call i64 @strlen(ptr %app_id)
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

define internal i1 @wait_writable(i32 %fd, i64 %deadline) nounwind {
entry:
  %p = alloca %struct.PollFd, align 4
  store i32 %fd, ptr %p
  %ev = getelementptr i8, ptr %p, i64 4
  store i16 4, ptr %ev
  br label %wait
wait:
  %now = call i64 @monotonic_ms()
  %left = sub i64 %deadline, %now
  %clock_ok = icmp ne i64 %now, 0
  %time_left = icmp sgt i64 %left, 0
  %time = and i1 %time_left, %clock_ok
  br i1 %time, label %poll, label %fail
poll:
  %ms = trunc i64 %left to i32
  %r = call i32 @poll(ptr %p, i64 1, i32 %ms)
  %error = icmp slt i32 %r, 0
  br i1 %error, label %check, label %done
check:
  %ep = call ptr @__errno_location()
  %e = load i32, ptr %ep
  %intr = icmp eq i32 %e, 4
  br i1 %intr, label %wait, label %fail
done:
  %ready = icmp sgt i32 %r, 0
  ret i1 %ready
fail:
  ret i1 false
}

; Only a definitive refusal permits stale recovery. AF_UNIX backlog
; exhaustion returns EAGAIN without initiating an asynchronous connection.
define internal i32 @ipc_connect(i32 %fd, ptr %sa, i64 %deadline, i1 %probe) nounwind {
entry:
  %err = alloca i32, align 4
  %len = alloca i32, align 4
  br label %attempt
attempt:
  %r = call i32 @connect(i32 %fd, ptr %sa, i32 110)
  %ok = icmp eq i32 %r, 0
  br i1 %ok, label %success, label %check
check:
  %ep = call ptr @__errno_location()
  %e = load i32, ptr %ep
  switch i32 %e, label %failed [
    i32 4, label %retry
    i32 11, label %backoff
    i32 115, label %pending
    i32 114, label %pending
    i32 106, label %success
  ]
backoff:
  br i1 %probe, label %failed, label %delay
delay:
  call i32 @poll(ptr null, i64 0, i32 1)
  br label %retry
retry:
  %now = call i64 @monotonic_ms()
  %clock_ok = icmp ne i64 %now, 0
  %time_left = icmp slt i64 %now, %deadline
  %more = and i1 %time_left, %clock_ok
  br i1 %more, label %attempt, label %timeout
pending:
  %ready = call i1 @wait_writable(i32 %fd, i64 %deadline)
  br i1 %ready, label %status, label %timeout
status:
  store i32 4, ptr %len
  %sr = call i32 @getsockopt(i32 %fd, i32 1, i32 4, ptr %err, ptr %len)
  %got = icmp eq i32 %sr, 0
  br i1 %got, label %result, label %timeout
result:
  %code = load i32, ptr %err
  ret i32 %code
success:
  ret i32 0
failed:
  ret i32 %e
timeout:
  ret i32 -1
}

; API: Attempt delivery of one UTF-8 command to the named local application. Check status; this is not an application-level acknowledgement.
define dso_local i32 @lml_linux_ipc_try_send(ptr %app_id, ptr %cmd_u8) nounwind {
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
  %fd = call i32 @socket(i32 1, i32 526337, i32 0)
  %fok = icmp sge i32 %fd, 0
  br i1 %fok, label %do_conn, label %ret0
do_conn:
  %start = call i64 @monotonic_ms()
  %deadline = add i64 %start, 250
  %cr = call i32 @ipc_connect(i32 %fd, ptr %sa, i64 %deadline, i1 false)
  %cok = icmp eq i32 %cr, 0
  br i1 %cok, label %prep_send, label %fail_cl
prep_send:
  %l64 = call i64 @strlen(ptr %cmd_u8)
  %has_b = icmp sgt i64 %l64, 0
  br i1 %has_b, label %send_loop, label %send_ok
send_loop:
  %off = phi i64 [ 0, %prep_send ], [ %off_next, %send_step ], [ %off, %send_intr ]
  %now = call i64 @monotonic_ms()
  %clock_ok = icmp ne i64 %now, 0
  %time_left = icmp slt i64 %now, %deadline
  %time = and i1 %time_left, %clock_ok
  br i1 %time, label %write, label %fail_cl
write:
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
  br i1 %s_intr, label %send_intr, label %blocked
blocked:
  %again = icmp eq i32 %sev, 11
  br i1 %again, label %wait, label %fail_cl
wait:
  %ready = call i1 @wait_writable(i32 %fd, i64 %deadline)
  br i1 %ready, label %send_intr, label %fail_cl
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

; API: Create the local listener and copy its path to caller storage. Keep both for linux_ipc_close after use.
define dso_local i32 @lml_linux_ipc_listen(ptr %app_id, ptr %out_sock_path, i32 %path_cap) nounwind {
entry:
  %sa = alloca [110 x i8], align 2
  %id = alloca %FileId, align 8
  %has_o = icmp ne ptr %out_sock_path, null
  br i1 %has_o, label %check_cap, label %validate
check_cap:
  %positive = icmp sgt i32 %path_cap, 0
  br i1 %positive, label %clear, label %ret_neg
clear:
  store i8 0, ptr %out_sock_path
  br label %validate
validate:
  %vid = call i32 @is_valid_app_id(ptr %app_id)
  %ok1 = icmp ne i32 %vid, 0
  br i1 %ok1, label %chk_dir, label %ret_neg
chk_dir:
  %rdir = call ptr @absolute_env(ptr @s_env_xdg_run)
  %is_x = icmp ne ptr %rdir, null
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
  %len = call i64 @strlen(ptr %sp)
  %cap = select i1 %has_o, i32 %path_cap, i32 108
  %cap64 = zext i32 %cap to i64
  %fits = icmp ult i64 %len, %cap64
  %valid = and i1 %has_p, %fits
  br i1 %valid, label %lock, label %ret_neg
lock:
  %lockfd = call i32 @ipc_lock(ptr %sp)
  %locked = icmp sge i32 %lockfd, 0
  br i1 %locked, label %mk_sock, label %ret_neg
mk_sock:
  ; SOCK_STREAM(1)|SOCK_CLOEXEC(524288)|SOCK_NONBLOCK(2048) = 526337
  %fd = call i32 @socket(i32 1, i32 526337, i32 0)
  %fok = icmp sge i32 %fd, 0
  br i1 %fok, label %do_bind, label %unlock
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
  %owned = call i1 @owned_node(i32 -100, ptr %sp, i16 49152, ptr %id)
  br i1 %owned, label %probe, label %fail_cl
probe:
  %pfd = call i32 @socket(i32 1, i32 526337, i32 0)
  %pok = icmp sge i32 %pfd, 0
  br i1 %pok, label %do_probe, label %fail_cl
do_probe:
  %t0 = call i64 @monotonic_ms()
  %deadline = add i64 %t0, 250
  %pev = call i32 @ipc_connect(i32 %pfd, ptr %sa, i64 %deadline, i1 true)
  call i32 @close(i32 %pfd)
  %refused = icmp eq i32 %pev, 111
  br i1 %refused, label %verify, label %fail_cl
verify:
  %stale = call i1 @same_socket(i32 -100, ptr %sp, ptr %id)
  br i1 %stale, label %rm_stale, label %fail_cl
rm_stale:
  %ul = call i32 @unlink(ptr %sp)
  %removed = icmp eq i32 %ul, 0
  br i1 %removed, label %rebind, label %fail_cl
rebind:
  %br2 = call i32 @bind(i32 %fd, ptr %sa, i32 110)
  %bok2 = icmp eq i32 %br2, 0
  br i1 %bok2, label %post_bind, label %fail_cl
post_bind:
  %bound = call i1 @owned_node(i32 -100, ptr %sp, i16 49152, ptr %id)
  br i1 %bound, label %permissions, label %fail_cl
permissions:
  %chm = call i32 @chmod(ptr %sp, i32 384) ; 0600
  %secure = icmp eq i32 %chm, 0
  br i1 %secure, label %start_listen, label %fail_unlink
start_listen:
  %lr = call i32 @listen(i32 %fd, i32 8)
  %lok = icmp eq i32 %lr, 0
  br i1 %lok, label %save_path, label %fail_unlink
save_path:
  %end = getelementptr %Listener, ptr null, i64 1
  %size = ptrtoint ptr %end to i64
  %node = call ptr @malloc(i64 %size)
  %alloc = icmp ne ptr %node, null
  br i1 %alloc, label %record, label %fail_unlink
record:
  %key = getelementptr %Listener, ptr %node, i32 0, i32 1
  store i32 %fd, ptr %key
  %socket = getelementptr %Listener, ptr %node, i32 0, i32 2
  %file = getelementptr %Listener, ptr %node, i32 0, i32 3
  %identity = load %FileId, ptr %id
  store %FileId %identity, ptr %file
  %known = call i1 @owned_node(i32 %fd, ptr @s_empty, i16 49152, ptr %socket)
  br i1 %known, label %register, label %discard
discard:
  call void @free(ptr %node)
  br label %fail_unlink
register:
  call ptr @listener_record(i32 %fd, ptr %node)
  br i1 %has_o, label %cp_path, label %ret_fd
cp_path:
  %c = call i32 @lml_str_copy(ptr %out_sock_path, i32 %path_cap, ptr %sp)
  br label %ret_fd
ret_fd:
  call i32 @close(i32 %lockfd)
  ret i32 %fd
fail_unlink:
  %ours = call i1 @same_socket(i32 -100, ptr %sp, ptr %id)
  br i1 %ours, label %remove, label %fail_cl
remove:
  call i32 @unlink(ptr %sp)
  br label %fail_cl
fail_cl:
  call i32 @close(i32 %fd)
  br label %unlock
unlock:
  call i32 @close(i32 %lockfd)
  br label %ret_neg
ret_neg:
  ret i32 -1
}

; API: Wait on the listener for a bounded UTF-8 command. Timeout is milliseconds; check the result before using output.
define dso_local i32 @lml_linux_ipc_accept_cmd(i32 %listen_fd, ptr %out_buf, i32 %buf_cap, i32 %timeout_ms) nounwind {
entry:
  %pfd = alloca %struct.PollFd, align 4
  %ucred = alloca [3 x i32], align 4
  %ulen = alloca i32, align 4
  %extra = alloca i8, align 1
  %ok1 = icmp sge i32 %listen_fd, 0
  %ok2 = icmp ne ptr %out_buf, null
  %ok3 = icmp sgt i32 %buf_cap, 0
  %ok = and i1 %ok2, %ok3
  br i1 %ok, label %prep_acc, label %ret0
prep_acc:
  store i8 0, ptr %out_buf, align 1
  %room = icmp sgt i32 %buf_cap, 1
  %valid = and i1 %ok1, %room
  br i1 %valid, label %acc_init, label %ret0
acc_init:
  %pf_fd = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 0
  %pf_ev = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 1
  %pf_re = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 2
  %has_to = icmp sgt i32 %timeout_ms, 0
  %t0_acc = call i64 @monotonic_ms()
  %to64_acc = sext i32 %timeout_ms to i64
  %acc_dead = add i64 %t0_acc, %to64_acc
  br i1 %has_to, label %acc_wait, label %acc
acc_wait:
  %now_a = call i64 @monotonic_ms()
  %diff_a = sub i64 %acc_dead, %now_a
  %clk_a = icmp ne i64 %now_a, 0
  %left_a = icmp sgt i64 %diff_a, 0
  %still_a = and i1 %left_a, %clk_a
  br i1 %still_a, label %acc_poll, label %ret0
acc_poll:
  %big_a = icmp sgt i64 %diff_a, 2147483647
  %diff_ac = select i1 %big_a, i64 2147483647, i64 %diff_a
  %rem_a = trunc i64 %diff_ac to i32
  store i32 %listen_fd, ptr %pf_fd, align 4
  store i16 1, ptr %pf_ev, align 2 ; POLLIN
  store i16 0, ptr %pf_re, align 2
  %pv_a = call i32 @poll(ptr %pfd, i64 1, i32 %rem_a)
  %ready_a = icmp sgt i32 %pv_a, 0
  br i1 %ready_a, label %acc, label %chk_ap_err
chk_ap_err:
  %ap_neg = icmp slt i32 %pv_a, 0
  br i1 %ap_neg, label %chk_ap_eintr, label %ret0
chk_ap_eintr:
  %apep = call ptr @__errno_location()
  %apev = load i32, ptr %apep, align 4
  %ap_intr = icmp eq i32 %apev, 4 ; EINTR
  br i1 %ap_intr, label %acc_wait, label %ret0
acc:
  ; SOCK_NONBLOCK(2048)|SOCK_CLOEXEC(524288) = 526336
  %cfd = call i32 @accept4(i32 %listen_fd, ptr null, ptr null, i32 526336)
  %ok_c = icmp sge i32 %cfd, 0
  br i1 %ok_c, label %chk_cred, label %chk_acc_err
chk_acc_err:
  %aep = call ptr @__errno_location()
  %aev = load i32, ptr %aep, align 4
  %a_intr = icmp eq i32 %aev, 4 ; EINTR
  br i1 %a_intr, label %acc, label %chk_acc_again
chk_acc_again:
  %a_ag = icmp eq i32 %aev, 11 ; EAGAIN
  %retry_acc = and i1 %a_ag, %has_to
  br i1 %retry_acc, label %acc_wait, label %ret0
chk_cred:
  ; Verify peer effective UID matches ours via SO_PEERCRED (SOL_SOCKET=1, SO_PEERCRED=17)
  store i32 12, ptr %ulen, align 4
  %gs = call i32 @getsockopt(i32 %cfd, i32 1, i32 17, ptr %ucred, ptr %ulen)
  %ul_got = load i32, ptr %ulen, align 4
  %uid_p = getelementptr [3 x i32], ptr %ucred, i64 0, i64 1
  %peer_uid = load i32, ptr %uid_p, align 4
  %my_uid = call i32 @geteuid()
  %gs_ok = icmp eq i32 %gs, 0
  %ul_ok = icmp eq i32 %ul_got, 12
  %uid_ok = icmp eq i32 %peer_uid, %my_uid
  %c_ok0 = and i1 %gs_ok, %ul_ok
  %cred_ok = and i1 %c_ok0, %uid_ok
  br i1 %cred_ok, label %wait_init, label %bad_peer
bad_peer:
  call i32 @close(i32 %cfd)
  br i1 %has_to, label %acc_wait, label %ret0
wait_init:
  %t0_rd = call i64 @monotonic_ms()
  %rd_def = add i64 %t0_rd, 50
  %dead = select i1 %has_to, i64 %acc_dead, i64 %rd_def
  %max32 = sub i32 %buf_cap, 1
  %max64 = sext i32 %max32 to i64
  br label %wait_rd
wait_rd:
  %tot_w = phi i64 [ 0, %wait_init ], [ %tot_w, %poll_retry ], [ %tot_w, %rd_wait_more ], [ %tot_next, %rd_cont ], [ %tot_w, %rd_eintr ], [ %tot_w, %ex_retry ]
  %now = call i64 @monotonic_ms()
  %diff = sub i64 %dead, %now
  %clock_ok = icmp ne i64 %now, 0
  %time_left = icmp sgt i64 %diff, 0
  %still = and i1 %time_left, %clock_ok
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
  %rem_b = sub i64 %max64, %tot_w
  %has_room = icmp sgt i64 %rem_b, 0
  br i1 %has_room, label %do_rd, label %rd_extra
rd_extra:
  ; Buffer holds exactly buf_cap - 1 bytes: accept only if terminated by EOF or '\n'.
  %en = call i64 @read(i32 %cfd, ptr %extra, i64 1)
  %en_eof = icmp eq i64 %en, 0
  br i1 %en_eof, label %rd_finish, label %rd_extra_nz
rd_extra_nz:
  %en_pos = icmp sgt i64 %en, 0
  br i1 %en_pos, label %rd_extra_ch, label %rd_extra_err
rd_extra_ch:
  %eb = load i8, ptr %extra, align 1
  %ex_nl = icmp eq i8 %eb, 10 ; '\n'
  br i1 %ex_nl, label %rd_finish, label %rd_oversize
rd_oversize:
  br label %rd_finish
rd_extra_err:
  %eep = call ptr @__errno_location()
  %eev = load i32, ptr %eep, align 4
  %ex_intr = icmp eq i32 %eev, 4 ; EINTR
  %ex_ag = icmp eq i32 %eev, 11 ; EAGAIN
  %ex_again = or i1 %ex_intr, %ex_ag
  br i1 %ex_again, label %ex_retry, label %rd_oversize
ex_retry:
  br label %wait_rd
do_rd:
  %dst_p = getelementptr i8, ptr %out_buf, i64 %tot_w
  %n = call i64 @read(i32 %cfd, ptr %dst_p, i64 %rem_b)
  %n_pos = icmp sgt i64 %n, 0
  br i1 %n_pos, label %scan_nl_init, label %chk_rd_end
scan_nl_init:
  %tot_next = add i64 %tot_w, %n
  br label %scan_nl
scan_nl:
  %si = phi i64 [ 0, %scan_nl_init ], [ %si1, %scan_nl_step ]
  %sp_c = getelementptr i8, ptr %dst_p, i64 %si
  %sc_b = load i8, ptr %sp_c, align 1
  %is_nl = icmp eq i8 %sc_b, 10 ; '\n'
  %line_len = add i64 %tot_w, %si
  br i1 %is_nl, label %rd_finish, label %scan_nl_step
scan_nl_step:
  %si1 = add i64 %si, 1
  %smore = icmp slt i64 %si1, %n
  br i1 %smore, label %scan_nl, label %rd_cont
rd_cont:
  br label %wait_rd
chk_rd_end:
  %r_neg = icmp slt i64 %n, 0
  br i1 %r_neg, label %chk_rd_err, label %rd_finish
chk_rd_err:
  %rep = call ptr @__errno_location()
  %rev = load i32, ptr %rep, align 4
  %r_intr = icmp eq i32 %rev, 4 ; EINTR
  br i1 %r_intr, label %rd_eintr, label %chk_rd_eagain
rd_eintr:
  br label %wait_rd
chk_rd_eagain:
  %r_ag = icmp eq i32 %rev, 11 ; EAGAIN/EWOULDBLOCK
  br i1 %r_ag, label %rd_wait_more, label %rd_finish
rd_wait_more:
  br label %wait_rd
rd_finish:
  %tot_fin = phi i64 [ 0, %wait_rd ], [ 0, %chk_poll_err ], [ 0, %chk_poll_eintr ], [ %tot_w, %rd_extra ], [ %tot_w, %rd_extra_ch ], [ 0, %rd_oversize ], [ %line_len, %scan_nl ], [ %tot_w, %chk_rd_end ], [ 0, %chk_rd_eagain ]
  call i32 @close(i32 %cfd)
  %np = getelementptr i8, ptr %out_buf, i64 %tot_fin
  store i8 0, ptr %np, align 1
  %n32 = trunc i64 %tot_fin to i32
  ret i32 %n32
ret0:
  ret i32 0
}

; API: Close the listening descriptor and clean up its socket path. Pass the pair returned by linux_ipc_listen.
define dso_local void @lml_linux_ipc_close(i32 %listen_fd, ptr %sock_path) nounwind {
entry:
  %has_fd = icmp sge i32 %listen_fd, 0
  br i1 %has_fd, label %lookup, label %done
lookup:
  %node = call ptr @listener_record(i32 %listen_fd, ptr null)
  %known = icmp ne ptr %node, null
  %provided = icmp ne ptr %sock_path, null
  %check = and i1 %known, %provided
  br i1 %check, label %path, label %finish
path:
  %first = load i8, ptr %sock_path
  %absolute = icmp eq i8 %first, 47
  br i1 %absolute, label %lock, label %finish
lock:
  %lf = call i32 @ipc_lock(ptr %sock_path)
  %locked = icmp sge i32 %lf, 0
  br i1 %locked, label %verify, label %finish
verify:
  %socket = getelementptr %Listener, ptr %node, i32 0, i32 2
  %file = getelementptr %Listener, ptr %node, i32 0, i32 3
  %live = call i1 @same_socket(i32 %listen_fd, ptr @s_empty, ptr %socket)
  %bound = call i1 @same_socket(i32 -100, ptr %sock_path, ptr %file)
  %ours = and i1 %live, %bound
  br i1 %ours, label %remove, label %unlock
remove:
  call i32 @unlink(ptr %sock_path)
  br label %unlock
unlock:
  call i32 @close(i32 %lf)
  br label %finish
finish:
  call void @free(ptr %node)
  call i32 @close(i32 %listen_fd)
  br label %done
done:
  ret void
}

; ============================================================================
; XDG Autostart .desktop Entry
; ============================================================================

declare ptr @lml_os_envp()
declare ptr @getenv(ptr)
declare i32 @strncmp(ptr, ptr, i64)
declare ptr @fopen(ptr, ptr)
declare i64 @getline(ptr, ptr, ptr)
declare i32 @fclose(ptr)
declare i32 @feof(ptr)
declare i64 @strspn(ptr, ptr)
@s_config = private constant [16 x i8] c"XDG_CONFIG_HOME\00"
@s_home = private constant [5 x i8] c"HOME\00"
@s_dot_cfg = private constant [9 x i8] c"/.config\00"
@s_read = private constant [3 x i8] c"re\00"
@s_space = private constant [5 x i8] c" \09\0D\0A\00"
@s_hidden = private constant [7 x i8] c"Hidden\00"
@s_true = private constant [5 x i8] c"true\00"
@s_group = private constant [16 x i8] c"[Desktop Entry]\00"

; Borrow the full value, respecting lml_linux_save_startup overrides.
define internal ptr @absolute_env(ptr %name) nounwind {
entry:
  %env = call ptr @lml_os_envp()
  %use_libc = icmp eq ptr %env, null
  br i1 %use_libc, label %libc, label %init
libc:
  %value = call ptr @getenv(ptr %name)
  %set = icmp ne ptr %value, null
  br i1 %set, label %check, label %fail
init:
  %len = call i64 @strlen(ptr %name)
  br label %loop
loop:
  %p = phi ptr [ %env, %init ], [ %next, %step ]
  %s = load ptr, ptr %p
  %end = icmp eq ptr %s, null
  br i1 %end, label %fail, label %compare
compare:
  %r = call i32 @strncmp(ptr %s, ptr %name, i64 %len)
  %match = icmp eq i32 %r, 0
  br i1 %match, label %delimiter, label %step
delimiter:
  %tail = getelementptr i8, ptr %s, i64 %len
  %c = load i8, ptr %tail
  %eq = icmp eq i8 %c, 61
  %v = getelementptr i8, ptr %tail, i64 1
  br i1 %eq, label %check, label %step
step:
  %next = getelementptr ptr, ptr %p, i64 1
  br label %loop
check:
  %val = phi ptr [ %v, %delimiter ], [ %value, %libc ]
  %first = load i8, ptr %val
  %abs = icmp eq i8 %first, 47
  %res = select i1 %abs, ptr %val, ptr null
  ret ptr %res
fail:
  ret ptr null
}

define internal i32 @build_autostart_paths(ptr %app_id, ptr %dir, i32 %dcap, ptr %file, i32 %fcap) nounwind {
entry:
  %vid = call i32 @is_valid_app_id(ptr %app_id)
  %ok1 = icmp ne i32 %vid, 0
  br i1 %ok1, label %get_cfg, label %ret0
get_cfg:
  %cfg = call ptr @absolute_env(ptr @s_config)
  %fallback = icmp eq ptr %cfg, null
  br i1 %fallback, label %home, label %measure
home:
  %base = call ptr @absolute_env(ptr @s_home)
  %valid = icmp ne ptr %base, null
  br i1 %valid, label %measure, label %ret0
measure:
  %src = phi ptr [ %cfg, %get_cfg ], [ %base, %home ]
  %extra = select i1 %fallback, i64 18, i64 10 ; /.config + /autostart
  %n = call i64 @strlen(ptr %src)
  %m = call i64 @strlen(ptr %app_id)
  %dl = add i64 %n, %extra
  %sum = add i64 %dl, %m
  %fl = add i64 %sum, 9 ; / + .desktop
  %dc = zext i32 %dcap to i64
  %fc = zext i32 %fcap to i64
  %df = icmp ult i64 %dl, %dc
  %ff = icmp ult i64 %fl, %fc
  %fits = and i1 %df, %ff
  br i1 %fits, label %copy, label %ret0
copy:
  call i32 @lml_str_copy(ptr %dir, i32 %dcap, ptr %src)
  br i1 %fallback, label %suffix, label %finish
suffix:
  call i32 @lml_str_append(ptr %dir, i32 %dcap, ptr @s_dot_cfg)
  br label %finish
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
define internal i32 @push_desktop_exec_escaped(ptr %buf, ptr captures(none) %exe) nounwind {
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

; API: Query user autostart for the application identifier. This does not indicate whether a process is running.
define dso_local i32 @lml_linux_startup_is_enabled(ptr %app_id) nounwind {
entry:
  %line = alloca ptr, align 8
  %size = alloca i64, align 8
  %dir = alloca [1024 x i8], align 1
  %file = alloca [1024 x i8], align 1
  %ok = call i32 @build_autostart_paths(ptr %app_id, ptr %dir, i32 1024, ptr %file, i32 1024)
  %is_ok = icmp ne i32 %ok, 0
  br i1 %is_ok, label %chk, label %ret0
chk:
  %stream = call ptr @fopen(ptr %file, ptr @s_read)
  %opened = icmp ne ptr %stream, null
  br i1 %opened, label %init, label %ret0
init:
  store ptr null, ptr %line
  store i64 0, ptr %size
  br label %read
read:
  %active = phi i1 [ false, %init ], [ %group, %hdr_done ], [ %active, %key ], [ %active, %equal ], [ %active, %value ], [ %active, %tail ]
  %saw_group = phi i1 [ false, %init ], [ %saw_g1, %hdr_done ], [ %saw_group, %key ], [ %saw_group, %equal ], [ %saw_group, %value ], [ %saw_group, %tail ]
  %n = call i64 @getline(ptr %line, ptr %size, ptr %stream)
  %end = icmp slt i64 %n, 0
  br i1 %end, label %eof, label %parse
parse:
  %p = load ptr, ptr %line
  %ws = call i64 @strspn(ptr %p, ptr @s_space)
  %start = getelementptr i8, ptr %p, i64 %ws
  %c = load i8, ptr %start
  %bracket = icmp eq i8 %c, 91
  br i1 %bracket, label %header, label %key
header:
  %cmp = call i32 @strncmp(ptr %start, ptr @s_group, i64 15)
  %eq15 = icmp eq i32 %cmp, 0
  br i1 %eq15, label %hdr_tail, label %hdr_done
hdr_tail:
  %hrest = getelementptr i8, ptr %start, i64 15
  %hws = call i64 @strspn(ptr %hrest, ptr @s_space)
  %hend = getelementptr i8, ptr %hrest, i64 %hws
  %hc = load i8, ptr %hend
  %h_exact = icmp eq i8 %hc, 0
  br label %hdr_done
hdr_done:
  %group = phi i1 [ false, %header ], [ %h_exact, %hdr_tail ]
  %saw_g1 = or i1 %saw_group, %group
  br label %read
key:
  %k = call i32 @strncmp(ptr %start, ptr @s_hidden, i64 6)
  %hidden = icmp eq i32 %k, 0
  %test = and i1 %hidden, %active
  br i1 %test, label %equal, label %read
equal:
  %a = getelementptr i8, ptr %start, i64 6
  %w1 = call i64 @strspn(ptr %a, ptr @s_space)
  %b = getelementptr i8, ptr %a, i64 %w1
  %ch = load i8, ptr %b
  %eq = icmp eq i8 %ch, 61
  br i1 %eq, label %value, label %read
value:
  %d = getelementptr i8, ptr %b, i64 1
  %w2 = call i64 @strspn(ptr %d, ptr @s_space)
  %v = getelementptr i8, ptr %d, i64 %w2
  %t = call i32 @strncmp(ptr %v, ptr @s_true, i64 4)
  %yes = icmp eq i32 %t, 0
  br i1 %yes, label %tail, label %read
tail:
  %e = getelementptr i8, ptr %v, i64 4
  %w3 = call i64 @strspn(ptr %e, ptr @s_space)
  %last = getelementptr i8, ptr %e, i64 %w3
  %z = load i8, ptr %last
  %done = icmp eq i8 %z, 0
  br i1 %done, label %close, label %read
eof:
  %status = call i32 @feof(ptr %stream)
  %clean = icmp ne i32 %status, 0
  %has_de = and i1 %clean, %saw_group
  br label %close
close:
  %enabled = phi i1 [ false, %tail ], [ %has_de, %eof ]
  %buf = load ptr, ptr %line
  call void @free(ptr %buf)
  call i32 @fclose(ptr %stream)
  %result = zext i1 %enabled to i32
  ret i32 %result
ret0:
  ret i32 0
}

; Keep the single-line Name contract. Escape tabs and literal backslashes.
define internal i32 @push_desktop_name(ptr %buf, ptr captures(none) %name) nounwind {
entry:
  br label %loop
loop:
  %p = phi ptr [ %name, %entry ], [ %next, %emit ]
  %c = load i8, ptr %p
  switch i8 %c, label %check [
    i8 0, label %done
    i8 9, label %escape
    i8 92, label %escape
  ]
escape:
  %tab = icmp eq i8 %c, 9
  %code = select i1 %tab, i8 116, i8 92
  %a = call i32 @lml_buf_push_u8(ptr %buf, i8 92)
  %ok = icmp ne i32 %a, 0
  br i1 %ok, label %emit, label %fail
check:
  %ctrl = icmp ult i8 %c, 32
  %del = icmp eq i8 %c, 127
  %bad = or i1 %ctrl, %del
  br i1 %bad, label %fail, label %emit
emit:
  %byte = phi i8 [ %code, %escape ], [ %c, %check ]
  %r = call i32 @lml_buf_push_u8(ptr %buf, i8 %byte)
  %good = icmp ne i32 %r, 0
  %next = getelementptr i8, ptr %p, i64 1
  br i1 %good, label %loop, label %fail
fail:
  ret i32 0
done:
  ret i32 1
}

; API: Change the user's autostart entry for the application. Use a valid ID and display name and check the result.
define dso_local i32 @lml_linux_startup_set_enabled(ptr %app_id, ptr %app_name, i32 %enable) nounwind {
entry:
  %dir = alloca [1024 x i8], align 1
  %file = alloca [1024 x i8], align 1
  %exe = alloca [1025 x i8], align 1
  %buf = alloca %struct.LmlByteBuf, align 8
  %ok = call i32 @build_autostart_paths(ptr %app_id, ptr %dir, i32 1024, ptr %file, i32 1024)
  %is_ok = icmp ne i32 %ok, 0
  br i1 %is_ok, label %dispatch, label %ret0
dispatch:
  %en = icmp ne i32 %enable, 0
  br i1 %en, label %do_enable, label %do_disable
do_disable:
  %ul = call i32 @unlink(ptr %file)
  %ul_ok = icmp eq i32 %ul, 0
  br i1 %ul_ok, label %ret1_dis, label %chk_gone
chk_gone:
  %ep = call ptr @__errno_location()
  %err = load i32, ptr %ep
  %gone = icmp eq i32 %err, 2
  %dis_r = zext i1 %gone to i32
  ret i32 %dis_r
ret1_dis:
  ret i32 1
do_enable:
  %has_nm = icmp ne ptr %app_name, null
  %use_nm = select i1 %has_nm, ptr %app_name, ptr %app_id
  %eok = call i32 @lml_fs_exe_path(ptr %exe, i32 1025)
  %has_e = icmp ne i32 %eok, 0
  br i1 %has_e, label %chk_exe, label %ret0
chk_exe:
  %exe_bad = call i32 @has_ctrl_chars(ptr %exe)
  %len = call i64 @strlen(ptr %exe)
  %fits = icmp ult i64 %len, 1024
  %safe = icmp eq i32 %exe_bad, 0
  %exe_ok = and i1 %fits, %safe
  br i1 %exe_ok, label %mk_dir, label %ret0
mk_dir:
  %mk = call i32 @lml_fs_mkdir_p(ptr %dir, i32 493) ; 0755
  %mk_ok = icmp ne i32 %mk, 0
  br i1 %mk_ok, label %build_de, label %ret0
build_de:
  call void @lml_buf_init(ptr %buf)
  %b1 = call i32 @lml_buf_push_cstr(ptr %buf, ptr @s_de_hdr1)
  %b2 = call i32 @push_desktop_name(ptr %buf, ptr %use_nm)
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

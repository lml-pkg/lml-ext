; Native window backend: linux.

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.PollFd = type { i32, i16, i16 }
%struct.TimeSpec = type { i64, i64 }
%struct.LmlKeyEvent = type { i32, i32, i32, i32, i32 }
%struct.LmlPointerEvent = type { i32, i32, i32, i32, float, i32 }
%struct.LmlOsEvent = type { i32, i32, i32, %struct.LmlKeyEvent, %struct.LmlPointerEvent }
%struct.LmlLinuxWin = type {
  i64,    ; 0: x11_fd
  i32,    ; 1: wid
  i32,    ; 2: gcid
  i32,    ; 3: root_depth
  i32,    ; 4: max_req_len (in 4-byte units)
  i32,    ; 5: wm_protocols_atom
  i32,    ; 6: wm_delete_atom
  i32,    ; 7: width
  i32,    ; 8: height
  i32,    ; 9: closed (0|1)
  i32,    ; 10: ev_pos
  i32,    ; 11: ev_len
  i32,    ; 12: ev_cap
  ptr,    ; 13: ev_buf (heap)
  ptr,    ; 14: send_buf (heap)
  i32,    ; 15: send_cap
  i32     ; 16: pad
}

declare ptr @lml_alloc(i64)
declare ptr @lml_alloc_zero(i64)
declare ptr @lml_realloc(ptr, i64)
declare void @lml_free(ptr)
declare void @lml_buf_init(ptr captures(none))
declare void @lml_buf_free(ptr captures(none))
declare i32 @lml_buf_push_bytes(ptr captures(none), ptr captures(address), i32)
declare i32 @lml_str_len(ptr captures(address_is_null))
declare i64 @lml_linux_syscall1_by_id(i32, i64)
declare i64 @lml_linux_syscall3_by_id(i32, i64, i64, i64)
declare i64 @lml_linux_syscall4_by_id(i32, i64, i64, i64, i64)
declare i64 @lml_linux_syscall6_by_id(i32, i64, i64, i64, i64, i64, i64)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare void @llvm.memmove.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)
declare i64 @lml_time_monotonic_ns()
declare i32 @lml_cli_env_read(ptr captures(address_is_null), ptr captures(address_is_null), i32)
declare i64 @lml_linux_sys_recvfrom(i64, i64, i64, i64, i64, i64)
declare i64 @lml_linux_sys_ppoll(i64, i64, i64, i64, i64)

@s_env_display  = private unnamed_addr constant [8 x i8]  c"DISPLAY\00", align 1
@s_env_xauth    = private unnamed_addr constant [11 x i8] c"XAUTHORITY\00", align 1
@s_env_home     = private unnamed_addr constant [5 x i8]  c"HOME\00", align 1
@s_dot_xauth    = private unnamed_addr constant [13 x i8] c"/.Xauthority\00", align 1
@s_x11_sock_pfx = private unnamed_addr constant [17 x i8] c"/tmp/.X11-unix/X\00", align 1
@s_mit_cookie   = private unnamed_addr constant [19 x i8] c"MIT-MAGIC-COOKIE-1\00", align 1
@s_wm_protocols = private unnamed_addr constant [13 x i8] c"WM_PROTOCOLS\00", align 1
@s_wm_delete    = private unnamed_addr constant [17 x i8] c"WM_DELETE_WINDOW\00", align 1
@k_evdev_lo = private unnamed_addr constant [64 x i8] [
  i8 0,   i8 0,   i8 49,  i8 50,  i8 51,  i8 52,  i8 53,  i8 54,
  i8 55,  i8 56,  i8 57,  i8 48,  i8 45,  i8 61,  i8 0,   i8 0,
  i8 113, i8 119, i8 101, i8 114, i8 116, i8 121, i8 117, i8 105,
  i8 111, i8 112, i8 91,  i8 93,  i8 0,   i8 0,   i8 97,  i8 115,
  i8 100, i8 102, i8 103, i8 104, i8 106, i8 107, i8 108, i8 59,
  i8 39,  i8 96,  i8 0,   i8 92,  i8 122, i8 120, i8 99,  i8 118,
  i8 98,  i8 110, i8 109, i8 44,  i8 46,  i8 47,  i8 0,   i8 0,
  i8 0,   i8 0,   i8 0,   i8 0,   i8 0,   i8 0,   i8 0,   i8 0
], align 1
@k_evdev_hi = private unnamed_addr constant [64 x i8] [
  i8 0,   i8 0,   i8 33,  i8 64,  i8 35,  i8 36,  i8 37,  i8 94,
  i8 38,  i8 42,  i8 40,  i8 41,  i8 95,  i8 43,  i8 0,   i8 0,
  i8 81,  i8 87,  i8 69,  i8 82,  i8 84,  i8 89,  i8 85,  i8 73,
  i8 79,  i8 80,  i8 123, i8 125, i8 0,   i8 0,   i8 65,  i8 83,
  i8 68,  i8 70,  i8 71,  i8 72,  i8 74,  i8 75,  i8 76,  i8 58,
  i8 34,  i8 126, i8 0,   i8 124, i8 90,  i8 88,  i8 67,  i8 86,
  i8 66,  i8 78,  i8 77,  i8 60,  i8 62,  i8 63,  i8 0,   i8 0,
  i8 0,   i8 0,   i8 0,   i8 0,   i8 0,   i8 0,   i8 0,   i8 0
], align 1

define internal i16 @rd_u16_le(ptr captures(none) %p) nounwind memory(argmem: read) {
entry:
  %v = load i16, ptr %p, align 1
  ret i16 %v
}

define internal i32 @rd_u32_le(ptr captures(none) %p) nounwind memory(argmem: read) {
entry:
  %v = load i32, ptr %p, align 1
  ret i32 %v
}

define internal i32 @rd_u16_be(ptr captures(none) %p) nounwind memory(argmem: read) {
entry:
  %b0 = load i8, ptr %p, align 1
  %p1 = getelementptr i8, ptr %p, i64 1
  %b1 = load i8, ptr %p1, align 1
  %h = zext i8 %b0 to i32
  %l = zext i8 %b1 to i32
  %hs = shl i32 %h, 8
  %v = or i32 %hs, %l
  ret i32 %v
}

define internal void @wr_u16_le(ptr captures(none) %p, i16 %v) nounwind memory(argmem: write) {
entry:
  store i16 %v, ptr %p, align 1
  ret void
}

define internal void @wr_u32_le(ptr captures(none) %p, i32 %v) nounwind memory(argmem: write) {
entry:
  store i32 %v, ptr %p, align 1
  ret void
}

define internal i32 @bytes_eq(ptr captures(none) %a, ptr captures(none) %b, i32 %n) nounwind memory(argmem: read) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %next ]
  %done = icmp sge i32 %i, %n
  br i1 %done, label %ret1, label %cmp
cmp:
  %i64 = zext i32 %i to i64
  %pa = getelementptr i8, ptr %a, i64 %i64
  %pb = getelementptr i8, ptr %b, i64 %i64
  %ca = load i8, ptr %pa, align 1
  %cb = load i8, ptr %pb, align 1
  %eq = icmp eq i8 %ca, %cb
  br i1 %eq, label %next, label %ret0
next:
  %i1 = add i32 %i, 1
  br label %loop
ret1:
  ret i32 1
ret0:
  ret i32 0
}

define internal i32 @x11_write_all(i64 %fd, ptr captures(none) %buf, i32 %len) nounwind {
entry:
  br label %loop
loop:
  %off = phi i32 [ 0, %entry ], [ %off_n, %adv ], [ %off, %retry ]
  %done = icmp sge i32 %off, %len
  br i1 %done, label %ok, label %step
step:
  %o64 = zext i32 %off to i64
  %p = getelementptr i8, ptr %buf, i64 %o64
  %pi = ptrtoint ptr %p to i64
  %rem = sub i32 %len, %off
  %r64 = zext i32 %rem to i64
  ; sys 34 = sendto, MSG_NOSIGNAL = 16384
  %n = call i64 @lml_linux_syscall6_by_id(i32 34, i64 %fd, i64 %pi, i64 %r64, i64 16384, i64 0, i64 0)
  %pos = icmp sgt i64 %n, 0
  br i1 %pos, label %adv, label %chk_err
adv:
  %n32 = trunc i64 %n to i32
  %off_n = add i32 %off, %n32
  br label %loop
chk_err:
  %is_ei = icmp eq i64 %n, -4
  br i1 %is_ei, label %retry, label %fail
retry:
  br label %loop
ok:
  ret i32 1
fail:
  ret i32 0
}

define internal i32 @x11_read_exact(i64 %fd, ptr captures(none) %buf, i32 %len) nounwind {
entry:
  br label %loop
loop:
  %off = phi i32 [ 0, %entry ], [ %off_n, %adv ], [ %off, %retry ]
  %done = icmp sge i32 %off, %len
  br i1 %done, label %ok, label %step
step:
  %o64 = zext i32 %off to i64
  %p = getelementptr i8, ptr %buf, i64 %o64
  %pi = ptrtoint ptr %p to i64
  %rem = sub i32 %len, %off
  %r64 = zext i32 %rem to i64
  %n = call i64 @lml_linux_sys_recvfrom(i64 %fd, i64 %pi, i64 %r64, i64 0, i64 0, i64 0)
  %pos = icmp sgt i64 %n, 0
  br i1 %pos, label %adv, label %chk_err
adv:
  %n32 = trunc i64 %n to i32
  %off_n = add i32 %off, %n32
  br label %loop
chk_err:
  %is_ei = icmp eq i64 %n, -4
  br i1 %is_ei, label %retry, label %fail
retry:
  br label %loop
ok:
  ret i32 1
fail:
  ret i32 0
}

define internal i32 @x11_read_file_buf(ptr %path, ptr captures(none) %out_buf) nounwind {
entry:
  %chunk = alloca [512 x i8], align 1
  %pi = ptrtoint ptr %path to i64
  ; sys 13 = openat(AT_FDCWD=-100, path, O_RDONLY|O_CLOEXEC=524288, 0)
  %fd = call i64 @lml_linux_syscall4_by_id(i32 13, i64 -100, i64 %pi, i64 524288, i64 0)
  %bad = icmp slt i64 %fd, 0
  br i1 %bad, label %fail, label %loop
loop:
  %tot = phi i32 [ 0, %entry ], [ %tot_n, %pushed ], [ %tot, %retry ]
  %ci = ptrtoint ptr %chunk to i64
  %n = call i64 @lml_linux_syscall3_by_id(i32 0, i64 %fd, i64 %ci, i64 512)
  %is_ei = icmp eq i64 %n, -4
  br i1 %is_ei, label %retry, label %chk_n
retry:
  br label %loop
chk_n:
  %pos = icmp sgt i64 %n, 0
  br i1 %pos, label %do_push, label %done_rd
do_push:
  %n32 = trunc i64 %n to i32
  %tot_n = add i32 %tot, %n32
  %too_big = icmp sgt i32 %tot_n, 65536
  br i1 %too_big, label %close_ok, label %push_it
push_it:
  %pr = call i32 @lml_buf_push_bytes(ptr %out_buf, ptr %chunk, i32 %n32)
  %pok = icmp ne i32 %pr, 0
  br i1 %pok, label %pushed, label %close_fail
pushed:
  br label %loop
done_rd:
  %is_eof = icmp eq i64 %n, 0
  br i1 %is_eof, label %close_ok, label %close_fail
close_ok:
  %c1 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %fd)
  ret i32 1
close_fail:
  %c2 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %fd)
  br label %fail
fail:
  ret i32 0
}

define internal i32 @x11_parse_display(ptr captures(none) %out_num) nounwind {
entry:
  %disp = alloca [128 x i8], align 1
  %len = call i32 @lml_cli_env_read(ptr @s_env_display, ptr %disp, i32 128)
  %ok = icmp sgt i32 %len, 0
  br i1 %ok, label %find_colon, label %fail
find_colon:
  %len_gt = icmp sgt i32 %len, 127
  %eff_len = select i1 %len_gt, i32 127, i32 %len
  br label %scan_c
scan_c:
  %i = phi i32 [ 0, %find_colon ], [ %i1, %scan_c_next ]
  %last_col = phi i32 [ -1, %find_colon ], [ %last_col_n, %scan_c_next ]
  %done = icmp sge i32 %i, %eff_len
  br i1 %done, label %after_scan, label %chk_c
chk_c:
  %i64 = zext i32 %i to i64
  %cp = getelementptr [128 x i8], ptr %disp, i64 0, i64 %i64
  %ch = load i8, ptr %cp, align 1
  %is_col = icmp eq i8 %ch, 58 ; ':'
  %last_col_n = select i1 %is_col, i32 %i, i32 %last_col
  br label %scan_c_next
scan_c_next:
  %i1 = add i32 %i, 1
  br label %scan_c
after_scan:
  %has_col = icmp sge i32 %last_col, 0
  br i1 %has_col, label %copy_digits, label %fail
copy_digits:
  %start = add i32 %last_col, 1
  br label %dloop
dloop:
  %di = phi i32 [ %start, %copy_digits ], [ %di1, %dstore ]
  %cnt = phi i32 [ 0, %copy_digits ], [ %cnt1, %dstore ]
  %doob = icmp sge i32 %di, %eff_len
  %full = icmp sge i32 %cnt, 15
  %stop = or i1 %doob, %full
  br i1 %stop, label %dfinish, label %dchk
dchk:
  %di64 = zext i32 %di to i64
  %dp = getelementptr [128 x i8], ptr %disp, i64 0, i64 %di64
  %dc = load i8, ptr %dp, align 1
  %ge0 = icmp uge i8 %dc, 48
  %le9 = icmp ule i8 %dc, 57
  %is_dig = and i1 %ge0, %le9
  br i1 %is_dig, label %dstore, label %dfinish
dstore:
  %c64 = zext i32 %cnt to i64
  %op = getelementptr i8, ptr %out_num, i64 %c64
  store i8 %dc, ptr %op, align 1
  %di1 = add i32 %di, 1
  %cnt1 = add i32 %cnt, 1
  br label %dloop
dfinish:
  %has_d = icmp sgt i32 %cnt, 0
  br i1 %has_d, label %term, label %fail
term:
  %ec64 = zext i32 %cnt to i64
  %ep = getelementptr i8, ptr %out_num, i64 %ec64
  store i8 0, ptr %ep, align 1
  ret i32 %cnt
fail:
  ret i32 0
}

define internal i64 @x11_connect_unix(ptr captures(none) %num_str, i32 %num_len) nounwind {
entry:
  %sun = alloca [112 x i8], align 2
  ; Try 0: filesystem path; Try 1: abstract socket
  br label %try_loop
try_loop:
  %abstract = phi i32 [ 0, %entry ], [ 1, %try_next ]
  ; socket(AF_UNIX=1, SOCK_STREAM|SOCK_CLOEXEC=524289, 0)
  %fd = call i64 @lml_linux_syscall3_by_id(i32 31, i64 1, i64 524289, i64 0)
  %bad_fd = icmp slt i64 %fd, 0
  br i1 %bad_fd, label %fail, label %fill_sun
fill_sun:
  call void @llvm.memset.p0.i64(ptr align 2 %sun, i8 0, i64 112, i1 false)
  store i16 1, ptr %sun, align 2 ; AF_UNIX = 1
  %is_abs = icmp ne i32 %abstract, 0
  %base_off = select i1 %is_abs, i64 3, i64 2
  %p_pfx = getelementptr [112 x i8], ptr %sun, i64 0, i64 %base_off
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_pfx, ptr align 1 @s_x11_sock_pfx, i64 16, i1 false)
  %num_off = add i64 %base_off, 16
  %p_num = getelementptr [112 x i8], ptr %sun, i64 0, i64 %num_off
  %n64 = zext i32 %num_len to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p_num, ptr align 1 %num_str, i64 %n64, i1 false)
  ; addrlen: filesystem = 2 + 16 + num_len + 1; abstract = 2 + 1 + 16 + num_len
  %alen = add i64 %n64, 19
  %sun_i = ptrtoint ptr %sun to i64
  ; sys 33 = connect(fd, &sun, addrlen)
  %cr = call i64 @lml_linux_syscall3_by_id(i32 33, i64 %fd, i64 %sun_i, i64 %alen)
  %ok = icmp eq i64 %cr, 0
  br i1 %ok, label %ret_fd, label %close_retry
ret_fd:
  ret i64 %fd
close_retry:
  %ig = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %fd)
  %was_fs = icmp eq i32 %abstract, 0
  br i1 %was_fs, label %try_next, label %fail
try_next:
  br label %try_loop
fail:
  ret i64 -1
}

define internal i32 @x11_find_xauth_cookie(ptr captures(none) %data, i32 %len, ptr captures(none) %num_str, i32 %num_len, ptr captures(none) %out_cookie) nounwind {
entry:
  br label %loop
loop:
  %pos = phi i32 [ 0, %entry ], [ %next_pos, %next_rec ]
  %fb_ptr = phi ptr [ null, %entry ], [ %fb_ptr_n, %next_rec ]
  %fb_len = phi i32 [ 0, %entry ], [ %fb_len_n, %next_rec ]
  %rem0 = sub i32 %len, %pos
  %can_hdr = icmp sge i32 %rem0, 4
  br i1 %can_hdr, label %read_fam, label %use_fallback
read_fam:
  %p0_64 = zext i32 %pos to i64
  %pfam = getelementptr i8, ptr %data, i64 %p0_64
  %fam = call i32 @rd_u16_be(ptr %pfam)
  %pal = getelementptr i8, ptr %pfam, i64 2
  %alen = call i32 @rd_u16_be(ptr %pal)
  %off1 = add i32 %pos, 4
  %off2 = add i32 %off1, %alen
  %chk2 = add i32 %off2, 2
  %oob2 = icmp sgt i32 %chk2, %len
  br i1 %oob2, label %use_fallback, label %read_num
read_num:
  %o2_64 = zext i32 %off2 to i64
  %pnl = getelementptr i8, ptr %data, i64 %o2_64
  %nlen = call i32 @rd_u16_be(ptr %pnl)
  %num_off = add i32 %off2, 2
  %off3 = add i32 %num_off, %nlen
  %chk3 = add i32 %off3, 2
  %oob3 = icmp sgt i32 %chk3, %len
  br i1 %oob3, label %use_fallback, label %read_name
read_name:
  %o3_64 = zext i32 %off3 to i64
  %pnamel = getelementptr i8, ptr %data, i64 %o3_64
  %namelen = call i32 @rd_u16_be(ptr %pnamel)
  %name_off = add i32 %off3, 2
  %off4 = add i32 %name_off, %namelen
  %chk4 = add i32 %off4, 2
  %oob4 = icmp sgt i32 %chk4, %len
  br i1 %oob4, label %use_fallback, label %read_data
read_data:
  %o4_64 = zext i32 %off4 to i64
  %pdl = getelementptr i8, ptr %data, i64 %o4_64
  %dlen = call i32 @rd_u16_be(ptr %pdl)
  %data_off = add i32 %off4, 2
  %next_pos = add i32 %data_off, %dlen
  %oob5 = icmp sgt i32 %next_pos, %len
  br i1 %oob5, label %use_fallback, label %chk_cookie
chk_cookie:
  %is_18 = icmp eq i32 %namelen, 18
  %d_ok0 = icmp sgt i32 %dlen, 0
  %d_ok1 = icmp sle i32 %dlen, 64
  %d_ok = and i1 %d_ok0, %d_ok1
  %try_nm = and i1 %is_18, %d_ok
  br i1 %try_nm, label %cmp_nm, label %no_match
cmp_nm:
  %nm_64 = zext i32 %name_off to i64
  %pnm = getelementptr i8, ptr %data, i64 %nm_64
  %nm_eq = call i32 @bytes_eq(ptr %pnm, ptr @s_mit_cookie, i32 18)
  %is_mit = icmp ne i32 %nm_eq, 0
  br i1 %is_mit, label %chk_disp_match, label %no_match
chk_disp_match:
  %d_64 = zext i32 %data_off to i64
  %pdata = getelementptr i8, ptr %data, i64 %d_64
  ; Check if num matches target display number or num_len == 0
  %n_empty = icmp eq i32 %nlen, 0
  %n_same_len = icmp eq i32 %nlen, %num_len
  br i1 %n_empty, label %exact_hit, label %chk_num_bytes
chk_num_bytes:
  br i1 %n_same_len, label %cmp_num, label %maybe_fb
cmp_num:
  %nu_64 = zext i32 %num_off to i64
  %pnu = getelementptr i8, ptr %data, i64 %nu_64
  %nu_eq = call i32 @bytes_eq(ptr %pnu, ptr %num_str, i32 %num_len)
  %nu_ok = icmp ne i32 %nu_eq, 0
  br i1 %nu_ok, label %exact_hit, label %maybe_fb
exact_hit:
  %dl64 = zext i32 %dlen to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %out_cookie, ptr align 1 %pdata, i64 %dl64, i1 false)
  ret i32 %dlen
maybe_fb:
  ; Record first MIT-MAGIC-COOKIE-1 with family 256 (Local), 0 (Internet), or 65535 (Wild)
  %no_fb = icmp eq ptr %fb_ptr, null
  %f_loc = icmp eq i32 %fam, 256
  %f_in = icmp eq i32 %fam, 0
  %f_wild = icmp eq i32 %fam, 65535
  %f01 = or i1 %f_loc, %f_in
  %f_ok = or i1 %f01, %f_wild
  %take_fb = and i1 %no_fb, %f_ok
  %fb_p2 = select i1 %take_fb, ptr %pdata, ptr %fb_ptr
  %fb_l2 = select i1 %take_fb, i32 %dlen, i32 %fb_len
  br label %next_rec
no_match:
  br label %next_rec
next_rec:
  %fb_ptr_n = phi ptr [ %fb_ptr, %no_match ], [ %fb_p2, %maybe_fb ]
  %fb_len_n = phi i32 [ %fb_len, %no_match ], [ %fb_l2, %maybe_fb ]
  br label %loop
use_fallback:
  %has_fb = icmp ne ptr %fb_ptr, null
  br i1 %has_fb, label %copy_fb, label %ret0
copy_fb:
  %fl64 = zext i32 %fb_len to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %out_cookie, ptr align 1 %fb_ptr, i64 %fl64, i1 false)
  ret i32 %fb_len
ret0:
  ret i32 0
}

define internal i32 @x11_load_xauth(ptr captures(none) %num_str, i32 %num_len, ptr captures(none) %out_cookie) nounwind {
entry:
  %path = alloca [512 x i8], align 1
  %fbuf = alloca %struct.LmlByteBuf, align 8
  call void @lml_buf_init(ptr %fbuf)
  %xl = call i32 @lml_cli_env_read(ptr @s_env_xauth, ptr %path, i32 512)
  %has_xa = icmp sgt i32 %xl, 0
  %xa_fit = icmp slt i32 %xl, 512
  %use_xa = and i1 %has_xa, %xa_fit
  br i1 %use_xa, label %try_read, label %try_home
try_home:
  %hl = call i32 @lml_cli_env_read(ptr @s_env_home, ptr %path, i32 496)
  %has_h = icmp sgt i32 %hl, 0
  %h_fit = icmp slt i32 %hl, 496
  %use_h = and i1 %has_h, %h_fit
  br i1 %use_h, label %append_xa, label %done0
append_xa:
  %hl64 = zext i32 %hl to i64
  %dest = getelementptr [512 x i8], ptr %path, i64 0, i64 %hl64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %dest, ptr align 1 @s_dot_xauth, i64 13, i1 false)
  br label %try_read
try_read:
  %ok = call i32 @x11_read_file_buf(ptr %path, ptr %fbuf)
  %rd_ok = icmp ne i32 %ok, 0
  br i1 %rd_ok, label %parse, label %done0
parse:
  %dp = getelementptr %struct.LmlByteBuf, ptr %fbuf, i64 0, i32 0
  %lp = getelementptr %struct.LmlByteBuf, ptr %fbuf, i64 0, i32 1
  %fdata = load ptr, ptr %dp, align 8
  %flen = load i32, ptr %lp, align 4
  %has_d = icmp ne ptr %fdata, null
  %pos_l = icmp sgt i32 %flen, 0
  %can_p = and i1 %has_d, %pos_l
  br i1 %can_p, label %do_find, label %done0
do_find:
  %clen = call i32 @x11_find_xauth_cookie(ptr %fdata, i32 %flen, ptr %num_str, i32 %num_len, ptr %out_cookie)
  call void @lml_buf_free(ptr %fbuf)
  ret i32 %clen
done0:
  call void @lml_buf_free(ptr %fbuf)
  ret i32 0
}

define internal i32 @x11_intern_atom(i64 %fd, ptr captures(none) %name, i32 %name_len) nounwind {
entry:
  %req = alloca [64 x i8], align 4
  %rep = alloca [32 x i8], align 4
  %bad_l = icmp sgt i32 %name_len, 48
  br i1 %bad_l, label %ret0, label %build
build:
  call void @llvm.memset.p0.i64(ptr align 4 %req, i8 0, i64 64, i1 false)
  %padded = add i32 %name_len, 3
  %pad_len = and i32 %padded, -4
  %words = lshr i32 %pad_len, 2
  %req_words = add i32 %words, 2
  %req_bytes = shl i32 %req_words, 2
  store i8 16, ptr %req, align 1 ; InternAtom
  %p1 = getelementptr i8, ptr %req, i64 1
  store i8 0, ptr %p1, align 1 ; only_if_exists = false
  %p2 = getelementptr i8, ptr %req, i64 2
  %rw16 = trunc i32 %req_words to i16
  call void @wr_u16_le(ptr %p2, i16 %rw16)
  %p4 = getelementptr i8, ptr %req, i64 4
  %nl16 = trunc i32 %name_len to i16
  call void @wr_u16_le(ptr %p4, i16 %nl16)
  %p8 = getelementptr i8, ptr %req, i64 8
  %n64 = zext i32 %name_len to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %p8, ptr align 1 %name, i64 %n64, i1 false)
  %wr = call i32 @x11_write_all(i64 %fd, ptr %req, i32 %req_bytes)
  %wok = icmp ne i32 %wr, 0
  br i1 %wok, label %rd_loop, label %ret0
rd_loop:
  %rr = call i32 @x11_read_exact(i64 %fd, ptr %rep, i32 32)
  %rok = icmp ne i32 %rr, 0
  br i1 %rok, label %chk_rep, label %ret0
chk_rep:
  %b0 = load i8, ptr %rep, align 1
  %is_rep = icmp eq i8 %b0, 1
  br i1 %is_rep, label %got_rep, label %chk_err
chk_err:
  %is_err = icmp eq i8 %b0, 0
  br i1 %is_err, label %ret0, label %rd_loop
got_rep:
  %pa = getelementptr i8, ptr %rep, i64 8
  %atom = call i32 @rd_u32_le(ptr %pa)
  ret i32 %atom
ret0:
  ret i32 0
}

define internal void @x11_fill_key_event(i32 %keycode, i32 %state, i32 %pressed, ptr captures(none) %out_ev) nounwind {
entry:
  call void @llvm.memset.p0.i64(ptr align 4 %out_ev, i8 0, i64 56, i1 false)
  %evdev = sub i32 %keycode, 8
  %sh_b = and i32 %state, 1
  %caps_b = and i32 %state, 2
  %ct_b = and i32 %state, 4
  %alt_b = and i32 %state, 8
  %sh_nz = icmp ne i32 %sh_b, 0
  %ct_nz = icmp ne i32 %ct_b, 0
  %al_nz = icmp ne i32 %alt_b, 0
  %m_sh = select i1 %sh_nz, i32 1, i32 0
  %m_ct = select i1 %ct_nz, i32 2, i32 0
  %m_al = select i1 %al_nz, i32 4, i32 0
  %m01 = or i32 %m_sh, %m_ct
  %mods = or i32 %m01, %m_al

  ; Switch on special evdev codes
  switch i32 %evdev, label %chk_fkey [
    i32 28,  label %k_enter
    i32 96,  label %k_enter
    i32 1,   label %k_esc
    i32 14,  label %k_bs
    i32 15,  label %k_tab
    i32 57,  label %k_space
    i32 103, label %k_up
    i32 108, label %k_down
    i32 105, label %k_left
    i32 106, label %k_right
    i32 104, label %k_pgup
    i32 109, label %k_pgdn
    i32 102, label %k_home
    i32 107, label %k_end
    i32 111, label %k_del
    i32 87,  label %k_f11
    i32 88,  label %k_f12
  ]

k_enter:
  br label %emit
k_esc:
  br label %emit
k_bs:
  br label %emit
k_tab:
  br label %emit
k_space:
  br label %emit
k_up:
  br label %emit
k_down:
  br label %emit
k_left:
  br label %emit
k_right:
  br label %emit
k_pgup:
  br label %emit
k_pgdn:
  br label %emit
k_home:
  br label %emit
k_end:
  br label %emit
k_del:
  br label %emit
k_f11:
  br label %emit
k_f12:
  br label %emit

chk_fkey:
  %ge_f1 = icmp sge i32 %evdev, 59
  %le_f10 = icmp sle i32 %evdev, 68
  %is_f10 = and i1 %ge_f1, %le_f10
  br i1 %is_f10, label %k_f1_10, label %chk_ascii

k_f1_10:
  %fn = sub i32 %evdev, 58
  br label %emit

chk_ascii:
  %in_tbl = icmp ult i32 %evdev, 64
  br i1 %in_tbl, label %lookup_ascii, label %k_other

lookup_ascii:
  %e64 = zext i32 %evdev to i64
  %plo = getelementptr [64 x i8], ptr @k_evdev_lo, i64 0, i64 %e64
  %phi_p = getelementptr [64 x i8], ptr @k_evdev_hi, i64 0, i64 %e64
  %clo = load i8, ptr %plo, align 1
  %chi = load i8, ptr %phi_p, align 1
  %has_ch = icmp ne i8 %clo, 0
  br i1 %has_ch, label %pick_case, label %k_other

pick_case:
  %is_lo_a = icmp uge i8 %clo, 97
  %is_lo_z = icmp ule i8 %clo, 122
  %is_letter = and i1 %is_lo_a, %is_lo_z
  %sh_on = icmp ne i32 %sh_b, 0
  %caps_on = icmp ne i32 %caps_b, 0
  %letter_hi = xor i1 %sh_on, %caps_on
  %use_hi = select i1 %is_letter, i1 %letter_hi, i1 %sh_on
  %ch = select i1 %use_hi, i8 %chi, i8 %clo
  %cp = zext i8 %ch to i32
  br label %emit

k_other:
  br label %emit

emit:
  %kind = phi i32 [ 2, %k_enter ], [ 3, %k_esc ], [ 4, %k_bs ], [ 5, %k_tab ],
                  [ 6, %k_space ], [ 7, %k_up ], [ 8, %k_down ], [ 9, %k_left ],
                  [ 10, %k_right ], [ 11, %k_pgup ], [ 12, %k_pgdn ], [ 13, %k_home ],
                  [ 14, %k_end ], [ 15, %k_del ], [ 16, %k_f11 ], [ 16, %k_f12 ],
                  [ 16, %k_f1_10 ], [ 1, %pick_case ], [ 0, %k_other ]
  %param = phi i32 [ 0, %k_enter ], [ 0, %k_esc ], [ 0, %k_bs ], [ 0, %k_tab ],
                   [ 0, %k_space ], [ 0, %k_up ], [ 0, %k_down ], [ 0, %k_left ],
                   [ 0, %k_right ], [ 0, %k_pgup ], [ 0, %k_pgdn ], [ 0, %k_home ],
                   [ 0, %k_end ], [ 0, %k_del ], [ 11, %k_f11 ], [ 12, %k_f12 ],
                   [ %fn, %k_f1_10 ], [ %cp, %pick_case ], [ 0, %k_other ]
  %t_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 0
  %k0 = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 3, i32 0
  %k1 = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 3, i32 1
  %k2 = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 3, i32 2
  %k3 = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 3, i32 3
  %k4 = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 3, i32 4
  store i32 3, ptr %t_p, align 4 ; Key
  store i32 %kind, ptr %k0, align 4
  store i32 %param, ptr %k1, align 4
  store i32 %pressed, ptr %k2, align 4
  store i32 0, ptr %k3, align 4
  store i32 %mods, ptr %k4, align 4
  ret void
}

define internal i32 @x11_decode_event(ptr %win, ptr captures(none) %pkt, ptr captures(none) %out_ev) nounwind {
entry:
  %raw = load i8, ptr %pkt, align 1
  %et = and i8 %raw, 127
  switch i8 %et, label %skip [
    i8 2,  label %ev_key_down
    i8 3,  label %ev_key_up
    i8 4,  label %ev_btn_down
    i8 5,  label %ev_btn_up
    i8 6,  label %ev_motion
    i8 12, label %ev_expose
    i8 22, label %ev_configure
    i8 33, label %ev_client
  ]

ev_key_down:
  %kd_p = getelementptr i8, ptr %pkt, i64 1
  %kd = load i8, ptr %kd_p, align 1
  %kd32 = zext i8 %kd to i32
  %ks_p = getelementptr i8, ptr %pkt, i64 28
  %ks16 = call i16 @rd_u16_le(ptr %ks_p)
  %ks32 = zext i16 %ks16 to i32
  call void @x11_fill_key_event(i32 %kd32, i32 %ks32, i32 1, ptr %out_ev)
  ret i32 1

ev_key_up:
  %ku_p = getelementptr i8, ptr %pkt, i64 1
  %ku = load i8, ptr %ku_p, align 1
  %ku32 = zext i8 %ku to i32
  %kus_p = getelementptr i8, ptr %pkt, i64 28
  %kus16 = call i16 @rd_u16_le(ptr %kus_p)
  %kus32 = zext i16 %kus16 to i32
  call void @x11_fill_key_event(i32 %ku32, i32 %kus32, i32 0, ptr %out_ev)
  ret i32 1

ev_btn_down:
  br label %ev_btn
ev_btn_up:
  br label %ev_btn
ev_btn:
  %is_down = phi i1 [ true, %ev_btn_down ], [ false, %ev_btn_up ]
  %bp = getelementptr i8, ptr %pkt, i64 1
  %bnum = load i8, ptr %bp, align 1
  %px_p = getelementptr i8, ptr %pkt, i64 24
  %py_p = getelementptr i8, ptr %pkt, i64 26
  %px16 = call i16 @rd_u16_le(ptr %px_p)
  %py16 = call i16 @rd_u16_le(ptr %py_p)
  %px = sext i16 %px16 to i32
  %py = sext i16 %py16 to i32
  %is_w4 = icmp eq i8 %bnum, 4
  %is_w5 = icmp eq i8 %bnum, 5
  %is_wheel = or i1 %is_w4, %is_w5
  br i1 %is_wheel, label %btn_wheel, label %btn_norm

btn_wheel:
  br i1 %is_down, label %emit_wheel, label %skip
emit_wheel:
  call void @llvm.memset.p0.i64(ptr align 4 %out_ev, i8 0, i64 56, i1 false)
  %dy = select i1 %is_w4, float 1.000000e+00, float -1.000000e+00
  %ws_p = getelementptr i8, ptr %pkt, i64 28
  %ws16 = call i16 @rd_u16_le(ptr %ws_p)
  %ws32 = zext i16 %ws16 to i32
  %wsh = and i32 %ws32, 1
  %wct = and i32 %ws32, 4
  %wal = and i32 %ws32, 8
  %wsh_b = icmp ne i32 %wsh, 0
  %wct_b = icmp ne i32 %wct, 0
  %wal_b = icmp ne i32 %wal, 0
  %wm_sh = select i1 %wsh_b, i32 1, i32 0
  %wm_ct = select i1 %wct_b, i32 2, i32 0
  %wm_al = select i1 %wal_b, i32 4, i32 0
  %wm01 = or i32 %wm_sh, %wm_ct
  %wmods = or i32 %wm01, %wm_al
  %wt_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 0
  %wk_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 4, i32 0
  %wx_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 4, i32 2
  %wy_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 4, i32 3
  %wdy_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 4, i32 4
  %wm_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 4, i32 5
  store i32 4, ptr %wt_p, align 4
  store i32 3, ptr %wk_p, align 4 ; Wheel
  store i32 %px, ptr %wx_p, align 4
  store i32 %py, ptr %wy_p, align 4
  store float %dy, ptr %wdy_p, align 4
  store i32 %wmods, ptr %wm_p, align 4
  ret i32 1

btn_norm:
  ; X11: 1=Left->0, 2=Middle->2, 3=Right->1
  %is_b1 = icmp eq i8 %bnum, 1
  %is_b2 = icmp eq i8 %bnum, 2
  %is_b3 = icmp eq i8 %bnum, 3
  %b01 = or i1 %is_b1, %is_b2
  %b_ok = or i1 %b01, %is_b3
  br i1 %b_ok, label %emit_btn, label %skip
emit_btn:
  call void @llvm.memset.p0.i64(ptr align 4 %out_ev, i8 0, i64 56, i1 false)
  %btn_id0 = select i1 %is_b3, i32 1, i32 2
  %btn_id = select i1 %is_b1, i32 0, i32 %btn_id0
  %pkind = select i1 %is_down, i32 1, i32 2
  %bt_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 0
  %bk_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 4, i32 0
  %bb_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 4, i32 1
  %bx_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 4, i32 2
  %by_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 4, i32 3
  store i32 4, ptr %bt_p, align 4
  store i32 %pkind, ptr %bk_p, align 4
  store i32 %btn_id, ptr %bb_p, align 4
  store i32 %px, ptr %bx_p, align 4
  store i32 %py, ptr %by_p, align 4
  ret i32 1

ev_motion:
  call void @llvm.memset.p0.i64(ptr align 4 %out_ev, i8 0, i64 56, i1 false)
  %mx_p = getelementptr i8, ptr %pkt, i64 24
  %my_p = getelementptr i8, ptr %pkt, i64 26
  %mx16 = call i16 @rd_u16_le(ptr %mx_p)
  %my16 = call i16 @rd_u16_le(ptr %my_p)
  %mx = sext i16 %mx16 to i32
  %my = sext i16 %my16 to i32
  %mt_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 0
  %mox_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 4, i32 2
  %moy_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 4, i32 3
  store i32 4, ptr %mt_p, align 4 ; Pointer (kind=0 Move)
  store i32 %mx, ptr %mox_p, align 4
  store i32 %my, ptr %moy_p, align 4
  ret i32 1

ev_expose:
  %ec_p = getelementptr i8, ptr %pkt, i64 16
  %ecnt = call i16 @rd_u16_le(ptr %ec_p)
  %is_last_exp = icmp eq i16 %ecnt, 0
  br i1 %is_last_exp, label %emit_expose, label %skip
emit_expose:
  call void @llvm.memset.p0.i64(ptr align 4 %out_ev, i8 0, i64 56, i1 false)
  %ext_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 0
  store i32 5, ptr %ext_p, align 4 ; Expose
  ret i32 1

ev_configure:
  %cw_p = getelementptr i8, ptr %pkt, i64 20
  %ch_p = getelementptr i8, ptr %pkt, i64 22
  %cw16 = call i16 @rd_u16_le(ptr %cw_p)
  %ch16 = call i16 @rd_u16_le(ptr %ch_p)
  %cw = zext i16 %cw16 to i32
  %ch = zext i16 %ch16 to i32
  %ww_p = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 7
  %wh_p = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 8
  %old_w = load i32, ptr %ww_p, align 4
  %old_h = load i32, ptr %wh_p, align 4
  %dw = icmp ne i32 %cw, %old_w
  %dh = icmp ne i32 %ch, %old_h
  %changed = or i1 %dw, %dh
  %cw_pos = icmp sgt i32 %cw, 0
  %ch_pos = icmp sgt i32 %ch, 0
  %pos_sz = and i1 %cw_pos, %ch_pos
  %do_rsz = and i1 %changed, %pos_sz
  br i1 %do_rsz, label %emit_resize, label %skip
emit_resize:
  store i32 %cw, ptr %ww_p, align 4
  store i32 %ch, ptr %wh_p, align 4
  call void @llvm.memset.p0.i64(ptr align 4 %out_ev, i8 0, i64 56, i1 false)
  %rt_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 0
  %rw_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 1
  %rh_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 2
  store i32 2, ptr %rt_p, align 4 ; Resize
  store i32 %cw, ptr %rw_p, align 4
  store i32 %ch, ptr %rh_p, align 4
  ret i32 1

ev_client:
  %cf_p = getelementptr i8, ptr %pkt, i64 1
  %cfmt = load i8, ptr %cf_p, align 1
  %is32 = icmp eq i8 %cfmt, 32
  br i1 %is32, label %chk_del_atom, label %skip
chk_del_atom:
  %da_p = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 6
  %del_atom = load i32, ptr %da_p, align 4
  %has_da = icmp ne i32 %del_atom, 0
  %d0_p = getelementptr i8, ptr %pkt, i64 12
  %d0 = call i32 @rd_u32_le(ptr %d0_p)
  %match_da = icmp eq i32 %d0, %del_atom
  %is_close = and i1 %has_da, %match_da
  br i1 %is_close, label %emit_close, label %skip
emit_close:
  call void @llvm.memset.p0.i64(ptr align 4 %out_ev, i8 0, i64 56, i1 false)
  %clt_p = getelementptr %struct.LmlOsEvent, ptr %out_ev, i64 0, i32 0
  store i32 1, ptr %clt_p, align 4 ; Close
  ret i32 1

skip:
  ret i32 0
}

; API: Open a native window using a UTF-8 title, initial and minimum sizes. Returns an owned handle or null, including on macOS.
define dso_local ptr @lml_window_open(ptr captures(address_is_null) %title, i32 %init_w, i32 %init_h, i32 %min_w, i32 %min_h) nounwind {
entry:
  %num_str = alloca [16 x i8], align 1
  %cookie = alloca [64 x i8], align 1
  %setup_req = alloca [128 x i8], align 4
  %setup_hdr = alloca [8 x i8], align 4
  %pkt = alloca [128 x i8], align 4
  %valid_w = icmp ult i32 %init_w, 32768
  %valid_h = icmp ult i32 %init_h, 32768
  %positive_w = icmp sgt i32 %init_w, 0
  %positive_h = icmp sgt i32 %init_h, 0
  %bounded = and i1 %valid_w, %valid_h
  %positive = and i1 %positive_w, %positive_h
  %valid_size = and i1 %bounded, %positive
  br i1 %valid_size, label %open_native, label %invalid_size
invalid_size:
  ret ptr null
open_native:
  %nlen = call i32 @x11_parse_display(ptr %num_str)
  %has_disp = icmp sgt i32 %nlen, 0
  br i1 %has_disp, label %do_conn, label %ret_null

do_conn:
  %fd = call i64 @x11_connect_unix(ptr %num_str, i32 %nlen)
  %conn_ok = icmp sge i64 %fd, 0
  br i1 %conn_ok, label %load_auth, label %ret_null

load_auth:
  %clen = call i32 @x11_load_xauth(ptr %num_str, i32 %nlen, ptr %cookie)
  %has_auth = icmp sgt i32 %clen, 0
  call void @llvm.memset.p0.i64(ptr align 4 %setup_req, i8 0, i64 128, i1 false)
  ; Little-endian X11 connection setup: 'l', 0, major=11, minor=0, auth_name_len, auth_data_len, 0
  store i8 108, ptr %setup_req, align 1 ; 'l'
  %sr2 = getelementptr i8, ptr %setup_req, i64 2
  call void @wr_u16_le(ptr %sr2, i16 11)
  %an_len = select i1 %has_auth, i32 18, i32 0
  %ad_len = select i1 %has_auth, i32 %clen, i32 0
  %sr6 = getelementptr i8, ptr %setup_req, i64 6
  %sr8 = getelementptr i8, ptr %setup_req, i64 8
  %an16 = trunc i32 %an_len to i16
  %ad16 = trunc i32 %ad_len to i16
  call void @wr_u16_le(ptr %sr6, i16 %an16)
  call void @wr_u16_le(ptr %sr8, i16 %ad16)
  br i1 %has_auth, label %copy_auth, label %send_setup

copy_auth:
  ; 18 padded to 4 = 20 bytes at offset 12..32
  %sr12 = getelementptr i8, ptr %setup_req, i64 12
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %sr12, ptr align 1 @s_mit_cookie, i64 18, i1 false)
  %sr32 = getelementptr i8, ptr %setup_req, i64 32
  %cl64 = zext i32 %clen to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %sr32, ptr align 1 %cookie, i64 %cl64, i1 false)
  %ad_p3 = add i32 %clen, 3
  %ad_pad = and i32 %ad_p3, -4
  %setup_sz_a = add i32 32, %ad_pad
  br label %send_setup

send_setup:
  %setup_sz = phi i32 [ 12, %load_auth ], [ %setup_sz_a, %copy_auth ]
  %sw = call i32 @x11_write_all(i64 %fd, ptr %setup_req, i32 %setup_sz)
  %sw_ok = icmp ne i32 %sw, 0
  br i1 %sw_ok, label %read_setup_hdr, label %fail_close

read_setup_hdr:
  %rh = call i32 @x11_read_exact(i64 %fd, ptr %setup_hdr, i32 8)
  %rh_ok = icmp ne i32 %rh, 0
  br i1 %rh_ok, label %chk_setup_status, label %fail_close

chk_setup_status:
  %st0 = load i8, ptr %setup_hdr, align 1
  %is_ok = icmp eq i8 %st0, 1
  %sl_p = getelementptr i8, ptr %setup_hdr, i64 6
  %add_words16 = call i16 @rd_u16_le(ptr %sl_p)
  %add_words = zext i16 %add_words16 to i32
  %add_bytes = shl i32 %add_words, 2
  %len_ok = icmp sge i32 %add_bytes, 72
  %hdr_good = and i1 %is_ok, %len_ok
  br i1 %hdr_good, label %alloc_setup_body, label %fail_close

alloc_setup_body:
  %ab64 = zext i32 %add_bytes to i64
  %sbody = call ptr @lml_alloc(i64 %ab64)
  %sb_ok = icmp ne ptr %sbody, null
  br i1 %sb_ok, label %read_setup_body, label %fail_close

read_setup_body:
  %rb = call i32 @x11_read_exact(i64 %fd, ptr %sbody, i32 %add_bytes)
  %rb_ok = icmp ne i32 %rb, 0
  br i1 %rb_ok, label %parse_setup_body, label %fail_sbody

parse_setup_body:
  %p_base = getelementptr i8, ptr %sbody, i64 4
  %res_base = call i32 @rd_u32_le(ptr %p_base)
  %p_vlen = getelementptr i8, ptr %sbody, i64 16
  %vlen16 = call i16 @rd_u16_le(ptr %p_vlen)
  %vlen = zext i16 %vlen16 to i32
  %p_maxr = getelementptr i8, ptr %sbody, i64 18
  %maxr16 = call i16 @rd_u16_le(ptr %p_maxr)
  %maxr0 = zext i16 %maxr16 to i32
  %maxr_z = icmp eq i32 %maxr0, 0
  %maxr = select i1 %maxr_z, i32 4096, i32 %maxr0
  %p_nroots = getelementptr i8, ptr %sbody, i64 20
  %nroots = load i8, ptr %p_nroots, align 1
  %p_nfmt = getelementptr i8, ptr %sbody, i64 21
  %nfmt = load i8, ptr %p_nfmt, align 1
  %vp3 = add i32 %vlen, 3
  %vpad = and i32 %vp3, -4
  %nfmt32 = zext i8 %nfmt to i32
  %fmt_bytes = shl i32 %nfmt32, 3
  %s0_off0 = add i32 32, %vpad
  %s0_off = add i32 %s0_off0, %fmt_bytes
  %s0_end = add i32 %s0_off, 40
  %has_root = icmp uge i8 %nroots, 1
  %s0_fit = icmp sle i32 %s0_end, %add_bytes
  %s0_ok = and i1 %has_root, %s0_fit
  br i1 %s0_ok, label %extract_screen, label %fail_sbody

extract_screen:
  %s0_64 = zext i32 %s0_off to i64
  %s0 = getelementptr i8, ptr %sbody, i64 %s0_64
  %root_win = call i32 @rd_u32_le(ptr %s0)
  %p_depth = getelementptr i8, ptr %s0, i64 38
  %rdepth8 = load i8, ptr %p_depth, align 1
  %rdepth0 = zext i8 %rdepth8 to i32
  %rd_z = icmp eq i32 %rdepth0, 0
  %rdepth = select i1 %rd_z, i32 24, i32 %rdepth0
  call void @lml_free(ptr %sbody)

  ; Intern WM_PROTOCOLS and WM_DELETE_WINDOW
  %atom_proto = call i32 @x11_intern_atom(i64 %fd, ptr @s_wm_protocols, i32 12)
  %atom_del = call i32 @x11_intern_atom(i64 %fd, ptr @s_wm_delete, i32 16)

  ; Clamp initial width/height to 1..32767
  %iw_lt1 = icmp slt i32 %init_w, 1
  %w0 = select i1 %iw_lt1, i32 640, i32 %init_w
  %w0_gt = icmp sgt i32 %w0, 32767
  %w1 = select i1 %w0_gt, i32 32767, i32 %w0
  %ih_lt1 = icmp slt i32 %init_h, 1
  %h0 = select i1 %ih_lt1, i32 480, i32 %init_h
  %h0_gt = icmp sgt i32 %h0, 32767
  %h1 = select i1 %h0_gt, i32 32767, i32 %h0

  %wid = or i32 %res_base, 1
  %gcid = or i32 %res_base, 2

  ; CreateWindow (opcode 1, 9 words = 36 bytes)
  call void @llvm.memset.p0.i64(ptr align 4 %pkt, i8 0, i64 128, i1 false)
  store i8 1, ptr %pkt, align 1 ; CreateWindow
  ; depth = 0 (CopyFromParent) at offset 1
  %cw2 = getelementptr i8, ptr %pkt, i64 2
  call void @wr_u16_le(ptr %cw2, i16 9)
  %cw4 = getelementptr i8, ptr %pkt, i64 4
  call void @wr_u32_le(ptr %cw4, i32 %wid)
  %cw8 = getelementptr i8, ptr %pkt, i64 8
  call void @wr_u32_le(ptr %cw8, i32 %root_win)
  %cw16 = getelementptr i8, ptr %pkt, i64 16
  %cw18 = getelementptr i8, ptr %pkt, i64 18
  %w16 = trunc i32 %w1 to i16
  %h16 = trunc i32 %h1 to i16
  call void @wr_u16_le(ptr %cw16, i16 %w16)
  call void @wr_u16_le(ptr %cw18, i16 %h16)
  %cw22 = getelementptr i8, ptr %pkt, i64 22
  call void @wr_u16_le(ptr %cw22, i16 1) ; InputOutput
  ; visual = 0 (CopyFromParent) at offset 24
  %cw28 = getelementptr i8, ptr %pkt, i64 28
  call void @wr_u32_le(ptr %cw28, i32 2048) ; CWEventMask = 0x0800
  %cw32 = getelementptr i8, ptr %pkt, i64 32
  call void @wr_u32_le(ptr %cw32, i32 163919) ; 0x0002804F
  %wr_cw = call i32 @x11_write_all(i64 %fd, ptr %pkt, i32 36)
  %cw_ok = icmp ne i32 %wr_cw, 0
  br i1 %cw_ok, label %set_title, label %fail_close

set_title:
  %has_title = icmp ne ptr %title, null
  br i1 %has_title, label %do_title, label %set_protocols
do_title:
  %tl0 = call i32 @lml_str_len(ptr %title)
  %tl_pos = icmp sgt i32 %tl0, 0
  br i1 %tl_pos, label %send_title, label %set_protocols
send_title:
  %tl_gt = icmp sgt i32 %tl0, 96
  %tl = select i1 %tl_gt, i32 96, i32 %tl0
  %tl_p3 = add i32 %tl, 3
  %tl_pad = and i32 %tl_p3, -4
  %tl_w = lshr i32 %tl_pad, 2
  %t_words = add i32 6, %tl_w
  %t_bytes = shl i32 %t_words, 2
  call void @llvm.memset.p0.i64(ptr align 4 %pkt, i8 0, i64 128, i1 false)
  store i8 18, ptr %pkt, align 1 ; ChangeProperty
  %tp2 = getelementptr i8, ptr %pkt, i64 2
  %tw16 = trunc i32 %t_words to i16
  call void @wr_u16_le(ptr %tp2, i16 %tw16)
  %tp4 = getelementptr i8, ptr %pkt, i64 4
  call void @wr_u32_le(ptr %tp4, i32 %wid)
  %tp8 = getelementptr i8, ptr %pkt, i64 8
  call void @wr_u32_le(ptr %tp8, i32 39) ; XA_WM_NAME
  %tp12 = getelementptr i8, ptr %pkt, i64 12
  call void @wr_u32_le(ptr %tp12, i32 31) ; XA_STRING
  %tp16 = getelementptr i8, ptr %pkt, i64 16
  store i8 8, ptr %tp16, align 1 ; format = 8
  %tp20 = getelementptr i8, ptr %pkt, i64 20
  call void @wr_u32_le(ptr %tp20, i32 %tl)
  %tp24 = getelementptr i8, ptr %pkt, i64 24
  %tl64 = zext i32 %tl to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 1 %tp24, ptr align 1 %title, i64 %tl64, i1 false)
  %wr_ti = call i32 @x11_write_all(i64 %fd, ptr %pkt, i32 %t_bytes)
  br label %set_protocols

set_protocols:
  %ap_nz = icmp ne i32 %atom_proto, 0
  %ad_nz = icmp ne i32 %atom_del, 0
  %has_wm = and i1 %ap_nz, %ad_nz
  br i1 %has_wm, label %send_protocols, label %set_min_hints
send_protocols:
  call void @llvm.memset.p0.i64(ptr align 4 %pkt, i8 0, i64 32, i1 false)
  store i8 18, ptr %pkt, align 1 ; ChangeProperty
  %pp2 = getelementptr i8, ptr %pkt, i64 2
  call void @wr_u16_le(ptr %pp2, i16 7) ; 6 + 1 = 7 words = 28 bytes
  %pp4 = getelementptr i8, ptr %pkt, i64 4
  call void @wr_u32_le(ptr %pp4, i32 %wid)
  %pp8 = getelementptr i8, ptr %pkt, i64 8
  call void @wr_u32_le(ptr %pp8, i32 %atom_proto)
  %pp12 = getelementptr i8, ptr %pkt, i64 12
  call void @wr_u32_le(ptr %pp12, i32 4) ; XA_ATOM
  %pp16 = getelementptr i8, ptr %pkt, i64 16
  store i8 32, ptr %pp16, align 1 ; format = 32
  %pp20 = getelementptr i8, ptr %pkt, i64 20
  call void @wr_u32_le(ptr %pp20, i32 1)
  %pp24 = getelementptr i8, ptr %pkt, i64 24
  call void @wr_u32_le(ptr %pp24, i32 %atom_del)
  %wr_pr = call i32 @x11_write_all(i64 %fd, ptr %pkt, i32 28)
  br label %set_min_hints

set_min_hints:
  %mw_pos = icmp sgt i32 %min_w, 0
  %mh_pos = icmp sgt i32 %min_h, 0
  %has_min = and i1 %mw_pos, %mh_pos
  br i1 %has_min, label %send_min_hints, label %create_gc
send_min_hints:
  ; WM_NORMAL_HINTS (40), type WM_SIZE_HINTS (41), format 32, 18 CARD32s (total 24 words = 96 bytes)
  call void @llvm.memset.p0.i64(ptr align 4 %pkt, i8 0, i64 96, i1 false)
  store i8 18, ptr %pkt, align 1 ; ChangeProperty
  %mp2 = getelementptr i8, ptr %pkt, i64 2
  call void @wr_u16_le(ptr %mp2, i16 24)
  %mp4 = getelementptr i8, ptr %pkt, i64 4
  call void @wr_u32_le(ptr %mp4, i32 %wid)
  %mp8 = getelementptr i8, ptr %pkt, i64 8
  call void @wr_u32_le(ptr %mp8, i32 40) ; XA_WM_NORMAL_HINTS
  %mp12 = getelementptr i8, ptr %pkt, i64 12
  call void @wr_u32_le(ptr %mp12, i32 41) ; XA_WM_SIZE_HINTS
  %mp16 = getelementptr i8, ptr %pkt, i64 16
  store i8 32, ptr %mp16, align 1
  %mp20 = getelementptr i8, ptr %pkt, i64 20
  call void @wr_u32_le(ptr %mp20, i32 18)
  ; data[0] = flags = PMinSize (16) at offset 24
  %mp24 = getelementptr i8, ptr %pkt, i64 24
  call void @wr_u32_le(ptr %mp24, i32 16)
  ; data[5] = min_width at offset 24 + 20 = 44; data[6] = min_height at offset 48
  %mp44 = getelementptr i8, ptr %pkt, i64 44
  %mp48 = getelementptr i8, ptr %pkt, i64 48
  call void @wr_u32_le(ptr %mp44, i32 %min_w)
  call void @wr_u32_le(ptr %mp48, i32 %min_h)
  %wr_mh = call i32 @x11_write_all(i64 %fd, ptr %pkt, i32 96)
  br label %create_gc

create_gc:
  ; CreateGC (opcode 55, 4 words = 16 bytes) + MapWindow (opcode 8, 2 words = 8 bytes)
  call void @llvm.memset.p0.i64(ptr align 4 %pkt, i8 0, i64 24, i1 false)
  store i8 55, ptr %pkt, align 1 ; CreateGC
  %gp2 = getelementptr i8, ptr %pkt, i64 2
  call void @wr_u16_le(ptr %gp2, i16 4)
  %gp4 = getelementptr i8, ptr %pkt, i64 4
  call void @wr_u32_le(ptr %gp4, i32 %gcid)
  %gp8 = getelementptr i8, ptr %pkt, i64 8
  call void @wr_u32_le(ptr %gp8, i32 %wid)
  ; MapWindow at offset 16
  %mw0 = getelementptr i8, ptr %pkt, i64 16
  store i8 8, ptr %mw0, align 1
  %mw2 = getelementptr i8, ptr %pkt, i64 18
  call void @wr_u16_le(ptr %mw2, i16 2)
  %mw4 = getelementptr i8, ptr %pkt, i64 20
  call void @wr_u32_le(ptr %mw4, i32 %wid)
  %wr_gm = call i32 @x11_write_all(i64 %fd, ptr %pkt, i32 24)
  %gm_ok = icmp ne i32 %wr_gm, 0
  br i1 %gm_ok, label %alloc_win, label %fail_close

alloc_win:
  %win = call ptr @lml_alloc_zero(i64 88)
  %ev_buf = call ptr @lml_alloc(i64 4096)
  %w_ok = icmp ne ptr %win, null
  %e_ok = icmp ne ptr %ev_buf, null
  %both_ok = and i1 %w_ok, %e_ok
  br i1 %both_ok, label %init_win, label %fail_alloc

init_win:
  %f0 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 0
  %f1 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 1
  %f2 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 2
  %f3 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 3
  %f4 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 4
  %f5 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 5
  %f6 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 6
  %f7 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 7
  %f8 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 8
  %f12 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 12
  %f13 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 13
  store i64 %fd, ptr %f0, align 8
  store i32 %wid, ptr %f1, align 4
  store i32 %gcid, ptr %f2, align 4
  store i32 %rdepth, ptr %f3, align 4
  store i32 %maxr, ptr %f4, align 4
  store i32 %atom_proto, ptr %f5, align 4
  store i32 %atom_del, ptr %f6, align 4
  store i32 %w1, ptr %f7, align 4
  store i32 %h1, ptr %f8, align 4
  store i32 4096, ptr %f12, align 4
  store ptr %ev_buf, ptr %f13, align 8
  ret ptr %win

fail_alloc:
  call void @lml_free(ptr %win)
  call void @lml_free(ptr %ev_buf)
  br label %fail_close

fail_sbody:
  call void @lml_free(ptr %sbody)
  br label %fail_close

fail_close:
  %cf = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %fd)
  br label %ret_null

ret_null:
  ret ptr null
}

; API: Release an open window on its owning thread. Null is ignored.
define dso_local void @lml_window_close(ptr %win) nounwind {
entry:
  %pkt = alloca [16 x i8], align 4
  %is_null = icmp eq ptr %win, null
  br i1 %is_null, label %done, label %cleanup
cleanup:
  %f0 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 0
  %f1 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 1
  %f2 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 2
  %f13 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 13
  %f14 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 14
  %fd = load i64, ptr %f0, align 8
  %valid_fd = icmp sge i64 %fd, 0
  br i1 %valid_fd, label %send_destroy, label %free_all
send_destroy:
  %wid = load i32, ptr %f1, align 4
  %gcid = load i32, ptr %f2, align 4
  call void @llvm.memset.p0.i64(ptr align 4 %pkt, i8 0, i64 16, i1 false)
  ; FreeGC (60, 2 words) + DestroyWindow (4, 2 words)
  store i8 60, ptr %pkt, align 1
  %p2 = getelementptr i8, ptr %pkt, i64 2
  call void @wr_u16_le(ptr %p2, i16 2)
  %p4 = getelementptr i8, ptr %pkt, i64 4
  call void @wr_u32_le(ptr %p4, i32 %gcid)
  %p8 = getelementptr i8, ptr %pkt, i64 8
  store i8 4, ptr %p8, align 1
  %p10 = getelementptr i8, ptr %pkt, i64 10
  call void @wr_u16_le(ptr %p10, i16 2)
  %p12 = getelementptr i8, ptr %pkt, i64 12
  call void @wr_u32_le(ptr %p12, i32 %wid)
  %ig1 = call i32 @x11_write_all(i64 %fd, ptr %pkt, i32 16)
  %ig2 = call i64 @lml_linux_syscall1_by_id(i32 2, i64 %fd)
  br label %free_all
free_all:
  %ev_b = load ptr, ptr %f13, align 8
  %sn_b = load ptr, ptr %f14, align 8
  call void @lml_free(ptr %ev_b)
  call void @lml_free(ptr %sn_b)
  call void @lml_free(ptr %win)
  br label %done
done:
  ret void
}

; API: Write the current client size in pixels to two i32 outputs. Null handle yields zeros.
define dso_local void @lml_window_size(ptr %win, ptr captures(none) %out_w, ptr captures(none) %out_h) nounwind {
entry:
  %is_null = icmp eq ptr %win, null
  br i1 %is_null, label %zero, label %read_sz
zero:
  store i32 0, ptr %out_w, align 4
  store i32 0, ptr %out_h, align 4
  ret void
read_sz:
  %f7 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 7
  %f8 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 8
  %w = load i32, ptr %f7, align 4
  %h = load i32, ptr %f8, align 4
  store i32 %w, ptr %out_w, align 4
  store i32 %h, ptr %out_h, align 4
  ret void
}

; API: Poll into a writable 56-byte event record with a millisecond timeout. Return 1 for an event, 0 for timeout, negative for failure.
define dso_local i32 @lml_window_poll_event(ptr %win, i32 %timeout_ms, ptr captures(none) %out_ev) nounwind {
entry:
  %pfd = alloca %struct.PollFd, align 4
  %ts = alloca %struct.TimeSpec, align 8
  call void @llvm.memset.p0.i64(ptr align 4 %out_ev, i8 0, i64 56, i1 false)
  %is_null = icmp eq ptr %win, null
  br i1 %is_null, label %ret_fatal, label %chk_closed

chk_closed:
  %f0 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 0
  %f9 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 9
  %f10 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 10
  %f11 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 11
  %f12 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 12
  %f13 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 13
  %cl = load i32, ptr %f9, align 4
  %fd = load i64, ptr %f0, align 8
  %cl_nz = icmp ne i32 %cl, 0
  %fd_neg = icmp slt i64 %fd, 0
  %bad = or i1 %cl_nz, %fd_neg
  br i1 %bad, label %ret_fatal, label %setup_time

setup_time:
  %has_to = icmp sgt i32 %timeout_ms, 0
  %now0 = call i64 @lml_time_monotonic_ns()
  %tms_z = zext i32 %timeout_ms to i64
  %tms64 = select i1 %has_to, i64 %tms_z, i64 0
  %t_ns = mul i64 %tms64, 1000000
  %deadline = add i64 %now0, %t_ns
  %fd32 = trunc i64 %fd to i32
  %pf0 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 0
  %pf1 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 1
  %pf2 = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 2
  %ts0 = getelementptr %struct.TimeSpec, ptr %ts, i64 0, i32 0
  %ts1 = getelementptr %struct.TimeSpec, ptr %ts, i64 0, i32 1
  %pfd_i = ptrtoint ptr %pfd to i64
  %ts_i = ptrtoint ptr %ts to i64
  %ev_buf = load ptr, ptr %f13, align 8
  %ev_cap = load i32, ptr %f12, align 4
  br label %main_loop

main_loop:
  %pos = load i32, ptr %f10, align 4
  %len = load i32, ptr %f11, align 4
  %avail = sub i32 %len, %pos
  %has_32 = icmp sge i32 %avail, 32
  br i1 %has_32, label %consume_pkt, label %need_read

consume_pkt:
  %pos64 = zext i32 %pos to i64
  %pkt = getelementptr i8, ptr %ev_buf, i64 %pos64
  ; Check for Reply (1) or GenericEvent (35) with trailing extra_words * 4 bytes
  %b0 = load i8, ptr %pkt, align 1
  %b0m = and i8 %b0, 127
  %is_rep = icmp eq i8 %b0, 1
  %is_ge = icmp eq i8 %b0m, 35
  %has_extra_hdr = or i1 %is_rep, %is_ge
  br i1 %has_extra_hdr, label %chk_extra, label %decode_32

chk_extra:
  %el_p = getelementptr i8, ptr %pkt, i64 4
  %ewords = call i32 @rd_u32_le(ptr %el_p)
  %too_many = icmp ugt i32 %ewords, 900
  %ebytes = shl i32 %ewords, 2
  %need_tot = add i32 32, %ebytes
  br i1 %too_many, label %ret_fatal, label %chk_extra_avail

chk_extra_avail:
  %have_tot = icmp sge i32 %avail, %need_tot
  br i1 %have_tot, label %skip_extra, label %need_read

skip_extra:
  %pos_ex = add i32 %pos, %need_tot
  store i32 %pos_ex, ptr %f10, align 4
  br label %main_loop

decode_32:
  %pos32 = add i32 %pos, 32
  store i32 %pos32, ptr %f10, align 4
  %emitted = call i32 @x11_decode_event(ptr %win, ptr %pkt, ptr %out_ev)
  %got_one = icmp ne i32 %emitted, 0
  br i1 %got_one, label %ret_ev, label %main_loop

need_read:
  ; Compact buffer if pos > 0
  %need_comp = icmp sgt i32 %pos, 0
  br i1 %need_comp, label %do_comp, label %prep_poll
do_comp:
  %av_pos = icmp sgt i32 %avail, 0
  br i1 %av_pos, label %do_move, label %comp_zero
do_move:
  %p64 = zext i32 %pos to i64
  %src = getelementptr i8, ptr %ev_buf, i64 %p64
  %av64 = zext i32 %avail to i64
  call void @llvm.memmove.p0.p0.i64(ptr align 1 %ev_buf, ptr align 1 %src, i64 %av64, i1 false)
  br label %comp_zero
comp_zero:
  store i32 0, ptr %f10, align 4
  store i32 %avail, ptr %f11, align 4
  br label %prep_poll

prep_poll:
  %cur_len = phi i32 [ %len, %need_read ], [ %avail, %comp_zero ], [ %cur_len, %poll_eintr ], [ %cur_len, %chk_ea_exp ]
  %now = call i64 @lml_time_monotonic_ns()
  %rem_ns0 = sub i64 %deadline, %now
  %expired = icmp uge i64 %now, %deadline
  %rem_ns = select i1 %expired, i64 0, i64 %rem_ns0
  store i32 %fd32, ptr %pf0, align 4
  store i16 1, ptr %pf1, align 2 ; POLLIN
  store i16 0, ptr %pf2, align 2
  %sec = udiv i64 %rem_ns, 1000000000
  %nsec = urem i64 %rem_ns, 1000000000
  store i64 %sec, ptr %ts0, align 8
  store i64 %nsec, ptr %ts1, align 8
  %pr = call i64 @lml_linux_sys_ppoll(i64 %pfd_i, i64 1, i64 %ts_i, i64 0, i64 8)
  %is_ei = icmp eq i64 %pr, -4
  br i1 %is_ei, label %poll_eintr, label %chk_poll
poll_eintr:
  br label %prep_poll
chk_poll:
  %is_to = icmp eq i64 %pr, 0
  br i1 %is_to, label %ret_none, label %chk_poll_err
chk_poll_err:
  %is_neg = icmp slt i64 %pr, 0
  br i1 %is_neg, label %mark_fatal, label %chk_rev
chk_rev:
  %rev = load i16, ptr %pf2, align 2
  %nval = and i16 %rev, 32
  %is_nval = icmp ne i16 %nval, 0
  br i1 %is_nval, label %mark_fatal, label %do_recv

do_recv:
  %space = sub i32 %ev_cap, %cur_len
  %no_space = icmp sle i32 %space, 0
  br i1 %no_space, label %mark_fatal, label %recv_call
recv_call:
  %cl64 = zext i32 %cur_len to i64
  %dst = getelementptr i8, ptr %ev_buf, i64 %cl64
  %dst_i = ptrtoint ptr %dst to i64
  %sp64 = zext i32 %space to i64
  %rn = call i64 @lml_linux_sys_recvfrom(i64 %fd, i64 %dst_i, i64 %sp64, i64 64, i64 0, i64 0)
  %r_ei = icmp eq i64 %rn, -4
  br i1 %r_ei, label %recv_call, label %chk_rn
chk_rn:
  %r_pos = icmp sgt i64 %rn, 0
  br i1 %r_pos, label %adv_len, label %chk_rn_err
adv_len:
  %rn32 = trunc i64 %rn to i32
  %new_len = add i32 %cur_len, %rn32
  store i32 %new_len, ptr %f11, align 4
  br label %main_loop
chk_rn_err:
  %is_ea = icmp eq i64 %rn, -11
  br i1 %is_ea, label %chk_ea_exp, label %mark_fatal
chk_ea_exp:
  %now2 = call i64 @lml_time_monotonic_ns()
  %exp2 = icmp uge i64 %now2, %deadline
  br i1 %exp2, label %ret_none, label %prep_poll

mark_fatal:
  store i32 1, ptr %f9, align 4
  br label %ret_fatal

ret_ev:
  ret i32 1
ret_none:
  ret i32 0
ret_fatal:
  ret i32 -1
}

; API: Present width by height tightly packed XRGB8888 pixels. Return zero on failure.
define dso_local i32 @lml_window_present(ptr %win, ptr captures(none) %xrgb_u32, i32 %w, i32 %h) nounwind {
entry:
  %is_null = icmp eq ptr %win, null
  %bad_w = icmp sle i32 %w, 0
  %bad_h = icmp sle i32 %h, 0
  %bad_sz = or i1 %bad_w, %bad_h
  %bad = or i1 %is_null, %bad_sz
  br i1 %bad, label %ret0, label %chk_open

chk_open:
  %f0 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 0
  %f1 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 1
  %f2 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 2
  %f3 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 3
  %f4 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 4
  %f9 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 9
  %f14 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 14
  %f15 = getelementptr %struct.LmlLinuxWin, ptr %win, i64 0, i32 15
  %fd = load i64, ptr %f0, align 8
  %cl = load i32, ptr %f9, align 4
  %fd_bad = icmp slt i64 %fd, 0
  %cl_nz = icmp ne i32 %cl, 0
  %not_open = or i1 %fd_bad, %cl_nz
  br i1 %not_open, label %ret0, label %calc_strip

calc_strip:
  %wid = load i32, ptr %f1, align 4
  %gcid = load i32, ptr %f2, align 4
  %rdepth = load i32, ptr %f3, align 4
  %rdepth8 = trunc i32 %rdepth to i8
  %maxr = load i32, ptr %f4, align 4
  %max_bytes0 = shl i32 %maxr, 2
  %mb_lt = icmp slt i32 %max_bytes0, 16384
  %max_bytes = select i1 %mb_lt, i32 16384, i32 %max_bytes0
  %row_bytes = shl i32 %w, 2
  %avail_bytes = sub i32 %max_bytes, 24
  %max_rows = sdiv i32 %avail_bytes, %row_bytes
  %can_fit = icmp sge i32 %max_rows, 1
  br i1 %can_fit, label %ensure_buf, label %ret0

ensure_buf:
  %mr_gt = icmp sgt i32 %max_rows, 16
  %strip_max = select i1 %mr_gt, i32 16, i32 %max_rows
  %max_data = mul i32 %strip_max, %row_bytes
  %need_cap = add i32 24, %max_data
  %cur_cap = load i32, ptr %f15, align 4
  %cur_buf = load ptr, ptr %f14, align 8
  %buf_nn = icmp ne ptr %cur_buf, null
  %cap_ge = icmp sge i32 %cur_cap, %need_cap
  %fits = and i1 %buf_nn, %cap_ge
  br i1 %fits, label %strip_loop_prep, label %grow_buf

grow_buf:
  %nc64 = zext i32 %need_cap to i64
  %nbuf = call ptr @lml_realloc(ptr %cur_buf, i64 %nc64)
  %nb_ok = icmp ne ptr %nbuf, null
  br i1 %nb_ok, label %save_buf, label %ret0
save_buf:
  store ptr %nbuf, ptr %f14, align 8
  store i32 %need_cap, ptr %f15, align 4
  br label %strip_loop_prep

strip_loop_prep:
  %sbuf = phi ptr [ %cur_buf, %ensure_buf ], [ %nbuf, %save_buf ]
  %w16 = trunc i32 %w to i16
  br label %strip_loop

strip_loop:
  %y = phi i32 [ 0, %strip_loop_prep ], [ %y_next, %strip_sent ]
  %done = icmp sge i32 %y, %h
  br i1 %done, label %ret1, label %send_strip

send_strip:
  %rem_rows = sub i32 %h, %y
  %rem_gt = icmp sgt i32 %rem_rows, %strip_max
  %rows = select i1 %rem_gt, i32 %strip_max, i32 %rem_rows
  %data_bytes = mul i32 %rows, %row_bytes
  %pkt_bytes = add i32 24, %data_bytes
  %req_words = lshr i32 %pkt_bytes, 2
  %req_w16 = trunc i32 %req_words to i16
  %rows16 = trunc i32 %rows to i16
  %y16 = trunc i32 %y to i16
  ; PutImage header (24 bytes)
  store i8 72, ptr %sbuf, align 1 ; PutImage
  %p1 = getelementptr i8, ptr %sbuf, i64 1
  store i8 2, ptr %p1, align 1 ; ZPixmap
  %p2 = getelementptr i8, ptr %sbuf, i64 2
  call void @wr_u16_le(ptr %p2, i16 %req_w16)
  %p4 = getelementptr i8, ptr %sbuf, i64 4
  call void @wr_u32_le(ptr %p4, i32 %wid)
  %p8 = getelementptr i8, ptr %sbuf, i64 8
  call void @wr_u32_le(ptr %p8, i32 %gcid)
  %p12 = getelementptr i8, ptr %sbuf, i64 12
  call void @wr_u16_le(ptr %p12, i16 %w16)
  %p14 = getelementptr i8, ptr %sbuf, i64 14
  call void @wr_u16_le(ptr %p14, i16 %rows16)
  %p16 = getelementptr i8, ptr %sbuf, i64 16
  call void @wr_u16_le(ptr %p16, i16 0) ; dst_x = 0
  %p18 = getelementptr i8, ptr %sbuf, i64 18
  call void @wr_u16_le(ptr %p18, i16 %y16) ; dst_y = y
  %p20 = getelementptr i8, ptr %sbuf, i64 20
  store i8 0, ptr %p20, align 1 ; left_pad = 0
  %p21 = getelementptr i8, ptr %sbuf, i64 21
  store i8 %rdepth8, ptr %p21, align 1
  %p22 = getelementptr i8, ptr %sbuf, i64 22
  call void @wr_u16_le(ptr %p22, i16 0)
  ; Copy pixel strip
  %dst_px = getelementptr i8, ptr %sbuf, i64 24
  %y64 = zext i32 %y to i64
  %rb64 = zext i32 %row_bytes to i64
  %src_off = mul i64 %y64, %rb64
  %src_px = getelementptr i8, ptr %xrgb_u32, i64 %src_off
  %db64 = zext i32 %data_bytes to i64
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %dst_px, ptr align 4 %src_px, i64 %db64, i1 false)
  %wr = call i32 @x11_write_all(i64 %fd, ptr %sbuf, i32 %pkt_bytes)
  %wok = icmp ne i32 %wr, 0
  br i1 %wok, label %strip_sent, label %write_fail

strip_sent:
  %y_next = add i32 %y, %rows
  br label %strip_loop

write_fail:
  store i32 1, ptr %f9, align 4
  br label %ret0

ret1:
  ret i32 1
ret0:
  ret i32 0
}

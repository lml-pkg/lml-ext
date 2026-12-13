; lml-ext/wayland -- Pure LLVM IR libwayland-client ext_data_control_v1 /
; zwlr_data_control_v1 clipboard & primary-selection reader and trigger-based capture.

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.PollFd = type { i32, i16, i16 }
%struct.WlMessage = type { ptr, ptr, ptr }
%struct.WlInterface = type { ptr, i32, i32, ptr, i32, ptr }
%struct.WlOfferSlot = type { ptr, i32, [64 x i8] }
; 0: seat_name, 1: has_seat, 2: ext_name, 3: has_ext, 4: wlr_name, 5: wlr_ver, 6: has_wlr,
; 7: offer_cnt, 8: prim_offer, 9: sel_offer, 10: sel_changed, 11: slots[8]
%struct.WlCapState = type { i32, i32, i32, i32, i32, i32, i32, i32, ptr, ptr, i32, [8 x %struct.WlOfferSlot] }

; lml/core imports
declare ptr @memset(ptr, i32, i64)
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)
declare i32 @lml_str_eq(ptr, ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)

; POSIX libc
declare ptr @getenv(ptr)
declare i32 @pipe(ptr)
declare i32 @poll(ptr, i64, i32)
declare i64 @read(i32, ptr, i64)
declare i32 @close(i32)

; libwayland-client imports
@wl_registry_interface = external constant %struct.WlInterface
@wl_seat_interface = external constant %struct.WlInterface
declare ptr @wl_display_connect(ptr)
declare void @wl_display_disconnect(ptr)
declare i32 @wl_display_roundtrip(ptr)
declare i32 @wl_display_flush(ptr)
declare i32 @wl_display_get_fd(ptr)
declare i32 @wl_display_dispatch(ptr)
declare i32 @wl_display_dispatch_pending(ptr)
declare ptr @wl_proxy_marshal_flags(ptr, i32, ptr, i32, i32, ...)
declare i32 @wl_proxy_add_listener(ptr, ptr, ptr)
declare void @wl_proxy_destroy(ptr)

@s_wl_dpy_env = private unnamed_addr constant [16 x i8] c"WAYLAND_DISPLAY\00", align 1
@s_wl_seat = private unnamed_addr constant [8 x i8] c"wl_seat\00", align 1
@s_ext_mgr = private unnamed_addr constant [28 x i8] c"ext_data_control_manager_v1\00", align 1
@s_ext_dev = private unnamed_addr constant [27 x i8] c"ext_data_control_device_v1\00", align 1
@s_ext_off = private unnamed_addr constant [26 x i8] c"ext_data_control_offer_v1\00", align 1
@s_wlr_mgr = private unnamed_addr constant [29 x i8] c"zwlr_data_control_manager_v1\00", align 1
@s_wlr_dev = private unnamed_addr constant [28 x i8] c"zwlr_data_control_device_v1\00", align 1
@s_wlr_off = private unnamed_addr constant [27 x i8] c"zwlr_data_control_offer_v1\00", align 1
@s_wl_m_cs = private unnamed_addr constant [19 x i8] c"create_data_source\00", align 1
@s_wl_m_gd = private unnamed_addr constant [16 x i8] c"get_data_device\00", align 1
@s_wl_m_des = private unnamed_addr constant [8 x i8] c"destroy\00", align 1
@s_wl_m_ss = private unnamed_addr constant [14 x i8] c"set_selection\00", align 1
@s_wl_m_sps = private unnamed_addr constant [22 x i8] c"set_primary_selection\00", align 1
@s_wl_m_rcv = private unnamed_addr constant [8 x i8] c"receive\00", align 1
@s_wl_e_do = private unnamed_addr constant [11 x i8] c"data_offer\00", align 1
@s_wl_e_sel = private unnamed_addr constant [10 x i8] c"selection\00", align 1
@s_wl_e_fin = private unnamed_addr constant [9 x i8] c"finished\00", align 1
@s_wl_e_pri = private unnamed_addr constant [18 x i8] c"primary_selection\00", align 1
@s_wl_e_off = private unnamed_addr constant [6 x i8] c"offer\00", align 1
@s_wl_sig_n = private unnamed_addr constant [2 x i8] c"n\00", align 1
@s_wl_sig_no = private unnamed_addr constant [3 x i8] c"no\00", align 1
@s_wl_sig_qo = private unnamed_addr constant [3 x i8] c"?o\00", align 1
@s_wl_sig_sh = private unnamed_addr constant [3 x i8] c"sh\00", align 1
@s_wl_sig_s = private unnamed_addr constant [2 x i8] c"s\00", align 1
@s_empty = private unnamed_addr constant [1 x i8] c"\00", align 1
@s_mime_utf8 = private unnamed_addr constant [25 x i8] c"text/plain;charset=utf-8\00", align 1
@s_mime_u8str = private unnamed_addr constant [12 x i8] c"UTF8_STRING\00", align 1
@s_mime_plain = private unnamed_addr constant [11 x i8] c"text/plain\00", align 1

; Wayland interface descriptors
@g_wl_null_types = private unnamed_addr constant [2 x ptr] [ptr null, ptr null], align 8
@g_wl_off_reqs = private unnamed_addr constant [2 x %struct.WlMessage] [
  %struct.WlMessage { ptr @s_wl_m_rcv, ptr @s_wl_sig_sh, ptr @g_wl_null_types },
  %struct.WlMessage { ptr @s_wl_m_des, ptr @s_empty, ptr @g_wl_null_types }
], align 8
@g_wl_off_evts = private unnamed_addr constant [1 x %struct.WlMessage] [
  %struct.WlMessage { ptr @s_wl_e_off, ptr @s_wl_sig_s, ptr @g_wl_null_types }
], align 8
@g_ext_off_iface = private unnamed_addr constant %struct.WlInterface {
  ptr @s_ext_off, i32 1, i32 2, ptr @g_wl_off_reqs, i32 1, ptr @g_wl_off_evts
}, align 8
@g_wlr_off_iface = private unnamed_addr constant %struct.WlInterface {
  ptr @s_wlr_off, i32 2, i32 2, ptr @g_wl_off_reqs, i32 1, ptr @g_wl_off_evts
}, align 8

@g_ext_off_types = private unnamed_addr constant [1 x ptr] [ptr @g_ext_off_iface], align 8
@g_wlr_off_types = private unnamed_addr constant [1 x ptr] [ptr @g_wlr_off_iface], align 8
@g_wl_dev_reqs = private unnamed_addr constant [3 x %struct.WlMessage] [
  %struct.WlMessage { ptr @s_wl_m_ss, ptr @s_wl_sig_qo, ptr @g_wl_null_types },
  %struct.WlMessage { ptr @s_wl_m_des, ptr @s_empty, ptr @g_wl_null_types },
  %struct.WlMessage { ptr @s_wl_m_sps, ptr @s_wl_sig_qo, ptr @g_wl_null_types }
], align 8
@g_ext_dev_evts = private unnamed_addr constant [4 x %struct.WlMessage] [
  %struct.WlMessage { ptr @s_wl_e_do, ptr @s_wl_sig_n, ptr @g_ext_off_types },
  %struct.WlMessage { ptr @s_wl_e_sel, ptr @s_wl_sig_qo, ptr @g_ext_off_types },
  %struct.WlMessage { ptr @s_wl_e_fin, ptr @s_empty, ptr @g_wl_null_types },
  %struct.WlMessage { ptr @s_wl_e_pri, ptr @s_wl_sig_qo, ptr @g_ext_off_types }
], align 8
@g_wlr_dev_evts = private unnamed_addr constant [4 x %struct.WlMessage] [
  %struct.WlMessage { ptr @s_wl_e_do, ptr @s_wl_sig_n, ptr @g_wlr_off_types },
  %struct.WlMessage { ptr @s_wl_e_sel, ptr @s_wl_sig_qo, ptr @g_wlr_off_types },
  %struct.WlMessage { ptr @s_wl_e_fin, ptr @s_empty, ptr @g_wl_null_types },
  %struct.WlMessage { ptr @s_wl_e_pri, ptr @s_wl_sig_qo, ptr @g_wlr_off_types }
], align 8
@g_ext_dev_iface = private unnamed_addr constant %struct.WlInterface {
  ptr @s_ext_dev, i32 1, i32 3, ptr @g_wl_dev_reqs, i32 4, ptr @g_ext_dev_evts
}, align 8
@g_wlr_dev_iface = private unnamed_addr constant %struct.WlInterface {
  ptr @s_wlr_dev, i32 2, i32 3, ptr @g_wl_dev_reqs, i32 4, ptr @g_wlr_dev_evts
}, align 8

@g_ext_gd_types = private unnamed_addr constant [2 x ptr] [ptr @g_ext_dev_iface, ptr @wl_seat_interface], align 8
@g_wlr_gd_types = private unnamed_addr constant [2 x ptr] [ptr @g_wlr_dev_iface, ptr @wl_seat_interface], align 8
@g_ext_mgr_reqs = private unnamed_addr constant [3 x %struct.WlMessage] [
  %struct.WlMessage { ptr @s_wl_m_cs, ptr @s_wl_sig_n, ptr @g_wl_null_types },
  %struct.WlMessage { ptr @s_wl_m_gd, ptr @s_wl_sig_no, ptr @g_ext_gd_types },
  %struct.WlMessage { ptr @s_wl_m_des, ptr @s_empty, ptr @g_wl_null_types }
], align 8
@g_wlr_mgr_reqs = private unnamed_addr constant [3 x %struct.WlMessage] [
  %struct.WlMessage { ptr @s_wl_m_cs, ptr @s_wl_sig_n, ptr @g_wl_null_types },
  %struct.WlMessage { ptr @s_wl_m_gd, ptr @s_wl_sig_no, ptr @g_wlr_gd_types },
  %struct.WlMessage { ptr @s_wl_m_des, ptr @s_empty, ptr @g_wl_null_types }
], align 8
@g_ext_mgr_iface = private unnamed_addr constant %struct.WlInterface {
  ptr @s_ext_mgr, i32 1, i32 3, ptr @g_ext_mgr_reqs, i32 0, ptr null
}, align 8
@g_wlr_mgr_iface = private unnamed_addr constant %struct.WlInterface {
  ptr @s_wlr_mgr, i32 2, i32 3, ptr @g_wlr_mgr_reqs, i32 0, ptr null
}, align 8

@g_wl_reg_listener = private unnamed_addr constant [2 x ptr] [ptr @wl_on_reg_global, ptr @wl_on_reg_remove], align 8
@g_wl_off_listener = private unnamed_addr constant [1 x ptr] [ptr @wl_on_offer_mime], align 8
@g_wl_dev_listener = private unnamed_addr constant [4 x ptr] [ptr @wl_on_dev_offer, ptr @wl_on_dev_sel, ptr @wl_on_dev_fin, ptr @wl_on_dev_prim], align 8

; ============================================================================
; Wayland Listener Callbacks
; ============================================================================

define internal void @wl_on_reg_global(ptr %data, ptr %reg, i32 %name, ptr %iface, i32 %ver) minsize optsize nounwind {
entry:
  %is_seat = call i32 @lml_str_eq(ptr %iface, ptr @s_wl_seat)
  %bs = icmp ne i32 %is_seat, 0
  br i1 %bs, label %got_seat, label %chk_ext
got_seat:
  %hs_p = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 1
  %hs = load i32, ptr %hs_p, align 4
  %no_s = icmp eq i32 %hs, 0
  br i1 %no_s, label %set_seat, label %done
set_seat:
  %sn_p = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 0
  store i32 %name, ptr %sn_p, align 4
  store i32 1, ptr %hs_p, align 4
  ret void
chk_ext:
  %is_ext = call i32 @lml_str_eq(ptr %iface, ptr @s_ext_mgr)
  %be = icmp ne i32 %is_ext, 0
  br i1 %be, label %got_ext, label %chk_wlr
got_ext:
  %en_p = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 2
  %he_p = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 3
  store i32 %name, ptr %en_p, align 4
  store i32 1, ptr %he_p, align 4
  ret void
chk_wlr:
  %is_wlr = call i32 @lml_str_eq(ptr %iface, ptr @s_wlr_mgr)
  %bw = icmp ne i32 %is_wlr, 0
  br i1 %bw, label %got_wlr, label %done
got_wlr:
  %wn_p = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 4
  %wv_p = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 5
  %hw_p = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 6
  %ge2 = icmp uge i32 %ver, 2
  %bind_v = select i1 %ge2, i32 2, i32 1
  store i32 %name, ptr %wn_p, align 4
  store i32 %bind_v, ptr %wv_p, align 4
  store i32 1, ptr %hw_p, align 4
  br label %done
done:
  ret void
}

define internal void @wl_on_reg_remove(ptr %data, ptr %reg, i32 %name) minsize optsize nounwind {
entry:
  ret void
}

define internal void @wl_on_offer_mime(ptr %data, ptr %offer, ptr %mime) minsize optsize nounwind {
entry:
  %e3 = call i32 @lml_str_eq(ptr %mime, ptr @s_mime_utf8)
  %b3 = icmp ne i32 %e3, 0
  br i1 %b3, label %got_rank, label %chk2
chk2:
  %e2 = call i32 @lml_str_eq(ptr %mime, ptr @s_mime_u8str)
  %b2 = icmp ne i32 %e2, 0
  br i1 %b2, label %got_rank, label %chk1
chk1:
  %e1 = call i32 @lml_str_eq(ptr %mime, ptr @s_mime_plain)
  %b1 = icmp ne i32 %e1, 0
  br i1 %b1, label %got_rank, label %done
got_rank:
  %rank = phi i32 [ 3, %entry ], [ 2, %chk2 ], [ 1, %chk1 ]
  %cnt_p = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 7
  %cnt = load i32, ptr %cnt_p, align 4
  br label %find
find:
  %i = phi i32 [ 0, %got_rank ], [ %i1, %next ]
  %more = icmp slt i32 %i, %cnt
  br i1 %more, label %chk_slot, label %done
chk_slot:
  %i64 = sext i32 %i to i64
  %op = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 11, i64 %i64, i32 0
  %ov = load ptr, ptr %op, align 8
  %match = icmp eq ptr %ov, %offer
  br i1 %match, label %upd, label %next
upd:
  %rp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 11, i64 %i64, i32 1
  %old_r = load i32, ptr %rp, align 4
  %better = icmp sgt i32 %rank, %old_r
  br i1 %better, label %store_m, label %done
store_m:
  store i32 %rank, ptr %rp, align 4
  %mp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 11, i64 %i64, i32 2
  %cp = call i32 @lml_str_copy(ptr %mp, i32 64, ptr %mime)
  ret void
next:
  %i1 = add i32 %i, 1
  br label %find
done:
  ret void
}

define internal void @wl_on_dev_offer(ptr %data, ptr %dev, ptr %offer) minsize optsize nounwind {
entry:
  %cnt_p = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 7
  %cnt = load i32, ptr %cnt_p, align 4
  %has_room = icmp slt i32 %cnt, 8
  br i1 %has_room, label %add, label %done
add:
  %i64 = sext i32 %cnt to i64
  %op = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 11, i64 %i64, i32 0
  %rp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 11, i64 %i64, i32 1
  store ptr %offer, ptr %op, align 8
  store i32 0, ptr %rp, align 4
  %cnt1 = add i32 %cnt, 1
  store i32 %cnt1, ptr %cnt_p, align 4
  %al = call i32 @wl_proxy_add_listener(ptr %offer, ptr @g_wl_off_listener, ptr %data)
  br label %done
done:
  ret void
}

define internal void @wl_on_dev_sel(ptr %data, ptr %dev, ptr %offer) minsize optsize nounwind {
entry:
  %sp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 9
  store ptr %offer, ptr %sp, align 8
  %nz = icmp ne ptr %offer, null
  br i1 %nz, label %mark, label %done
mark:
  %cp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 10
  store i32 1, ptr %cp, align 4
  br label %done
done:
  ret void
}

define internal void @wl_on_dev_fin(ptr %data, ptr %dev) minsize optsize nounwind {
entry:
  ret void
}

define internal void @wl_on_dev_prim(ptr %data, ptr %dev, ptr %offer) minsize optsize nounwind {
entry:
  %pp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 8
  store ptr %offer, ptr %pp, align 8
  ret void
}

; ============================================================================
; Internal Offer Receive & Common Session Driver
; ============================================================================

define internal ptr @wl_receive_offer_u8(ptr %dpy, ptr %st, ptr %offer, i32 %ver, ptr %out_len) minsize optsize nounwind {
entry:
  %fds = alloca [2 x i32], align 4
  %pfd = alloca %struct.PollFd, align 4
  %chunk = alloca [4096 x i8], align 1
  %buf = alloca %struct.LmlByteBuf, align 8
  %nul = alloca i8, align 1
  store i8 0, ptr %nul, align 1
  %has_ol = icmp ne ptr %out_len, null
  br i1 %has_ol, label %zero_ol, label %chk_o
zero_ol:
  store i32 0, ptr %out_len, align 4
  br label %chk_o
chk_o:
  %has_o = icmp ne ptr %offer, null
  br i1 %has_o, label %find_init, label %ret_null
find_init:
  %cnt_p = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 7
  %cnt = load i32, ptr %cnt_p, align 4
  br label %find
find:
  %i = phi i32 [ 0, %find_init ], [ %i1, %fnext ]
  %more = icmp slt i32 %i, %cnt
  br i1 %more, label %fchk, label %ret_null
fchk:
  %i64 = sext i32 %i to i64
  %op = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 11, i64 %i64, i32 0
  %ov = load ptr, ptr %op, align 8
  %eq = icmp eq ptr %ov, %offer
  br i1 %eq, label %found, label %fnext
fnext:
  %i1 = add i32 %i, 1
  br label %find
found:
  %rp = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 11, i64 %i64, i32 1
  %rk = load i32, ptr %rp, align 4
  %has_m = icmp sgt i32 %rk, 0
  br i1 %has_m, label %do_pipe, label %ret_null
do_pipe:
  %mime = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 11, i64 %i64, i32 2
  %pr = call i32 @pipe(ptr %fds)
  %pok = icmp eq i32 %pr, 0
  br i1 %pok, label %do_rcv, label %ret_null
do_rcv:
  %rfd = load i32, ptr %fds, align 4
  %wfd_p = getelementptr [2 x i32], ptr %fds, i64 0, i64 1
  %wfd = load i32, ptr %wfd_p, align 4
  %m0 = call ptr (ptr, i32, ptr, i32, i32, ...) @wl_proxy_marshal_flags(ptr %offer, i32 0, ptr null, i32 %ver, i32 0, ptr %mime, i32 %wfd)
  %fl = call i32 @wl_display_flush(ptr %dpy)
  %cw = call i32 @close(i32 %wfd)
  call void @lml_buf_init(ptr %buf)
  br label %rd_loop
rd_loop:
  %pf_fd = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 0
  %pf_ev = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 1
  %pf_re = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 2
  store i32 %rfd, ptr %pf_fd, align 4
  store i16 1, ptr %pf_ev, align 2 ; POLLIN
  store i16 0, ptr %pf_re, align 2
  %pv = call i32 @poll(ptr %pfd, i64 1, i32 300)
  %ready = icmp sgt i32 %pv, 0
  br i1 %ready, label %do_rd, label %done_rd
do_rd:
  %n = call i64 @read(i32 %rfd, ptr %chunk, i64 4096)
  %pos = icmp sgt i64 %n, 0
  br i1 %pos, label %push, label %done_rd
push:
  %n32 = trunc i64 %n to i32
  %lp0 = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 1
  %cur = load i32, ptr %lp0, align 4
  %big = icmp sgt i32 %cur, 262144
  br i1 %big, label %done_rd, label %do_push
do_push:
  %pb = call i32 @lml_buf_push_bytes(ptr %buf, ptr %chunk, i32 %n32)
  %pb_ok = icmp ne i32 %pb, 0
  br i1 %pb_ok, label %rd_loop, label %done_rd
done_rd:
  %cr = call i32 @close(i32 %rfd)
  %lp = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 1
  %len = load i32, ptr %lp, align 4
  %has = icmp sgt i32 %len, 0
  br i1 %has, label %add_nul, label %free_null
add_nul:
  %pn = call i32 @lml_buf_push_bytes(ptr %buf, ptr %nul, i32 1)
  %pn_ok = icmp ne i32 %pn, 0
  br i1 %pn_ok, label %ret_buf, label %free_null
ret_buf:
  br i1 %has_ol, label %st_ol, label %load_d
st_ol:
  store i32 %len, ptr %out_len, align 4
  br label %load_d
load_d:
  %dp = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 0
  %data = load ptr, ptr %dp, align 8
  ret ptr %data
free_null:
  call void @lml_buf_free(ptr %buf)
  br label %ret_null
ret_null:
  ret ptr null
}

; mode: 0 = read clipboard, 1 = read primary selection, 2 = snapshot + trigger + wait for new clipboard
define internal ptr @wl_run_session(i32 %mode, ptr %trigger_cb, ptr %userdata, i32 %timeout_ms, ptr %out_prev_u8, ptr %out_len) minsize optsize nounwind {
entry:
  %st = alloca %struct.WlCapState, align 8
  %pfd = alloca %struct.PollFd, align 4
  %has_prev_out = icmp ne ptr %out_prev_u8, null
  br i1 %has_prev_out, label %z_prev, label %chk_ol
z_prev:
  store ptr null, ptr %out_prev_u8, align 8
  br label %chk_ol
chk_ol:
  %has_ol = icmp ne ptr %out_len, null
  br i1 %has_ol, label %z_ol, label %chk_env
z_ol:
  store i32 0, ptr %out_len, align 4
  br label %chk_env
chk_env:
  %env = call ptr @getenv(ptr @s_wl_dpy_env)
  %he = icmp ne ptr %env, null
  br i1 %he, label %chk_e0, label %ret_null
chk_e0:
  %e0 = load i8, ptr %env, align 1
  %ne = icmp ne i8 %e0, 0
  br i1 %ne, label %conn, label %ret_null
conn:
  %dpy = call ptr @wl_display_connect(ptr null)
  %hd = icmp ne ptr %dpy, null
  br i1 %hd, label %reg_step, label %ret_null
reg_step:
  %z = call ptr @memset(ptr %st, i32 0, i64 696)
  %reg = call ptr (ptr, i32, ptr, i32, i32, ...) @wl_proxy_marshal_flags(ptr %dpy, i32 1, ptr @wl_registry_interface, i32 1, i32 0, ptr null)
  %hr = icmp ne ptr %reg, null
  br i1 %hr, label %reg_listen, label %disc_only
reg_listen:
  %rl = call i32 @wl_proxy_add_listener(ptr %reg, ptr @g_wl_reg_listener, ptr %st)
  %rt1 = call i32 @wl_display_roundtrip(ptr %dpy)
  %hs_p = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 1
  %he_p = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 3
  %hw_p = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 6
  %hs = load i32, ptr %hs_p, align 4
  %h_ext = load i32, ptr %he_p, align 4
  %h_wlr = load i32, ptr %hw_p, align 4
  %has_mgr = or i32 %h_ext, %h_wlr
  %ok1 = icmp ne i32 %hs, 0
  %ok2 = icmp ne i32 %has_mgr, 0
  %can_bind = and i1 %ok1, %ok2
  br i1 %can_bind, label %bind_objs, label %cleanup_reg

bind_objs:
  %sn_p = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 0
  %sn = load i32, ptr %sn_p, align 4
  %seat = call ptr (ptr, i32, ptr, i32, i32, ...) @wl_proxy_marshal_flags(ptr %reg, i32 0, ptr @wl_seat_interface, i32 1, i32 0, i32 %sn, ptr @s_wl_seat, i32 1, ptr null)
  %use_ext = icmp ne i32 %h_ext, 0
  %en_p = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 2
  %wn_p = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 4
  %wv_p = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 5
  %en = load i32, ptr %en_p, align 4
  %wn = load i32, ptr %wn_p, align 4
  %wv = load i32, ptr %wv_p, align 4
  %m_name = select i1 %use_ext, i32 %en, i32 %wn
  %m_ver = select i1 %use_ext, i32 1, i32 %wv
  %m_str = select i1 %use_ext, ptr @s_ext_mgr, ptr @s_wlr_mgr
  %m_if = select i1 %use_ext, ptr @g_ext_mgr_iface, ptr @g_wlr_mgr_iface
  %d_if = select i1 %use_ext, ptr @g_ext_dev_iface, ptr @g_wlr_dev_iface
  %mgr = call ptr (ptr, i32, ptr, i32, i32, ...) @wl_proxy_marshal_flags(ptr %reg, i32 0, ptr %m_if, i32 %m_ver, i32 0, i32 %m_name, ptr %m_str, i32 %m_ver, ptr null)
  %ok_sm1 = icmp ne ptr %seat, null
  %ok_sm2 = icmp ne ptr %mgr, null
  %ok_sm = and i1 %ok_sm1, %ok_sm2
  br i1 %ok_sm, label %get_dev, label %cleanup_sm

get_dev:
  %dev = call ptr (ptr, i32, ptr, i32, i32, ...) @wl_proxy_marshal_flags(ptr %mgr, i32 1, ptr %d_if, i32 %m_ver, i32 0, ptr null, ptr %seat)
  %hdev = icmp ne ptr %dev, null
  br i1 %hdev, label %dev_listen, label %cleanup_sm

dev_listen:
  %dl = call i32 @wl_proxy_add_listener(ptr %dev, ptr @g_wl_dev_listener, ptr %st)
  %rt2 = call i32 @wl_display_roundtrip(ptr %dpy)
  switch i32 %mode, label %do_read_sel [
    i32 1, label %do_read_prim
    i32 2, label %do_trigger
  ]

do_read_prim:
  %pp = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 8
  %po = load ptr, ptr %pp, align 8
  %u_prim = call ptr @wl_receive_offer_u8(ptr %dpy, ptr %st, ptr %po, i32 %m_ver, ptr %out_len)
  br label %cleanup_offers

do_read_sel:
  %sp = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 9
  %so = load ptr, ptr %sp, align 8
  %u_sel = call ptr @wl_receive_offer_u8(ptr %dpy, ptr %st, ptr %so, i32 %m_ver, ptr %out_len)
  br label %cleanup_offers

do_trigger:
  %sp_old = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 9
  br i1 %has_prev_out, label %snap_prev, label %run_trig
snap_prev:
  %so_old = load ptr, ptr %sp_old, align 8
  %prev_u8 = call ptr @wl_receive_offer_u8(ptr %dpy, ptr %st, ptr %so_old, i32 %m_ver, ptr null)
  store ptr %prev_u8, ptr %out_prev_u8, align 8
  br label %run_trig
run_trig:
  %chg_p = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 10
  store i32 0, ptr %chg_p, align 4
  %has_cb = icmp ne ptr %trigger_cb, null
  br i1 %has_cb, label %call_trig, label %prep_wait
call_trig:
  call void %trigger_cb(ptr %userdata)
  br label %prep_wait
prep_wait:
  %has_to = icmp sgt i32 %timeout_ms, 0
  %to_ms = select i1 %has_to, i32 %timeout_ms, i32 400
  %to_24 = add i32 %to_ms, 24
  %max_it = sdiv i32 %to_24, 25
  %wl_fd = call i32 @wl_display_get_fd(ptr %dpy)
  br label %wait_sel

wait_sel:
  %iter = phi i32 [ 0, %prep_wait ], [ %iter1, %wait_next ]
  %dp0 = call i32 @wl_display_dispatch_pending(ptr %dpy)
  %chg_v = load i32, ptr %chg_p, align 4
  %got_new = icmp ne i32 %chg_v, 0
  br i1 %got_new, label %got_new_sel, label %wait_poll
wait_poll:
  %done_w = icmp sge i32 %iter, %max_it
  br i1 %done_w, label %trig_timeout, label %do_poll
do_poll:
  %fl_w = call i32 @wl_display_flush(ptr %dpy)
  %pf_fd = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 0
  %pf_ev = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 1
  %pf_re = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 2
  store i32 %wl_fd, ptr %pf_fd, align 4
  store i16 1, ptr %pf_ev, align 2 ; POLLIN
  store i16 0, ptr %pf_re, align 2
  %pv = call i32 @poll(ptr %pfd, i64 1, i32 25)
  %has_ev = icmp sgt i32 %pv, 0
  br i1 %has_ev, label %disp_ev, label %wait_next
disp_ev:
  %dr = call i32 @wl_display_dispatch(ptr %dpy)
  br label %wait_next
wait_next:
  %iter1 = add i32 %iter, 1
  br label %wait_sel

got_new_sel:
  %rt3 = call i32 @wl_display_roundtrip(ptr %dpy)
  %so_new = load ptr, ptr %sp_old, align 8
  %u_new = call ptr @wl_receive_offer_u8(ptr %dpy, ptr %st, ptr %so_new, i32 %m_ver, ptr %out_len)
  br label %cleanup_offers

trig_timeout:
  br label %cleanup_offers

cleanup_offers:
  %res = phi ptr [ %u_prim, %do_read_prim ], [ %u_sel, %do_read_sel ], [ %u_new, %got_new_sel ], [ null, %trig_timeout ]
  %cnt_p = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 7
  %cnt = load i32, ptr %cnt_p, align 4
  br label %des_loop
des_loop:
  %di = phi i32 [ 0, %cleanup_offers ], [ %di1, %des_next ]
  %dmore = icmp slt i32 %di, %cnt
  br i1 %dmore, label %des_one, label %des_dev
des_one:
  %di64 = sext i32 %di to i64
  %dop = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 11, i64 %di64, i32 0
  %dov = load ptr, ptr %dop, align 8
  %hdov = icmp ne ptr %dov, null
  br i1 %hdov, label %do_des_o, label %des_next
do_des_o:
  %x1 = call ptr (ptr, i32, ptr, i32, i32, ...) @wl_proxy_marshal_flags(ptr %dov, i32 1, ptr null, i32 %m_ver, i32 1)
  br label %des_next
des_next:
  %di1 = add i32 %di, 1
  br label %des_loop
des_dev:
  %x2 = call ptr (ptr, i32, ptr, i32, i32, ...) @wl_proxy_marshal_flags(ptr %dev, i32 1, ptr null, i32 %m_ver, i32 1)
  br label %cleanup_sm

cleanup_sm:
  %res_f = phi ptr [ null, %bind_objs ], [ null, %get_dev ], [ %res, %des_dev ]
  %hmgr = icmp ne ptr %mgr, null
  br i1 %hmgr, label %des_mgr, label %chk_seat_d
des_mgr:
  %x3 = call ptr (ptr, i32, ptr, i32, i32, ...) @wl_proxy_marshal_flags(ptr %mgr, i32 2, ptr null, i32 %m_ver, i32 1)
  br label %chk_seat_d
chk_seat_d:
  %hseat = icmp ne ptr %seat, null
  br i1 %hseat, label %des_seat, label %cleanup_reg
des_seat:
  call void @wl_proxy_destroy(ptr %seat)
  br label %cleanup_reg

cleanup_reg:
  %res_r = phi ptr [ null, %reg_listen ], [ %res_f, %chk_seat_d ], [ %res_f, %des_seat ]
  call void @wl_proxy_destroy(ptr %reg)
  call void @wl_display_disconnect(ptr %dpy)
  ret ptr %res_r
disc_only:
  call void @wl_display_disconnect(ptr %dpy)
  br label %ret_null
ret_null:
  ret ptr null
}

; ============================================================================
; Public API
; ============================================================================

define dso_local ptr @lml_wl_clipboard_read_u8(i32 %primary, ptr %out_len) minsize optsize nounwind {
entry:
  %is_p = icmp ne i32 %primary, 0
  %mode = select i1 %is_p, i32 1, i32 0
  %r = call ptr @wl_run_session(i32 %mode, ptr null, ptr null, i32 0, ptr null, ptr %out_len)
  ret ptr %r
}

define dso_local ptr @lml_wl_clipboard_capture_trigger_u8(ptr %trigger_cb, ptr %userdata, i32 %timeout_ms, ptr %out_prev_u8, ptr %out_len) minsize optsize nounwind {
entry:
  %r = call ptr @wl_run_session(i32 2, ptr %trigger_cb, ptr %userdata, i32 %timeout_ms, ptr %out_prev_u8, ptr %out_len)
  ret ptr %r
}

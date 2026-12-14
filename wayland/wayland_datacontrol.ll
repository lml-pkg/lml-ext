; lml-ext/wayland -- Pure LLVM IR libwayland-client ext_data_control_v1 /
; zwlr_data_control_v1 clipboard & primary-selection reader and trigger-based capture.

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.PollFd = type { i32, i16, i16 }
%struct.Timespec = type { i64, i64 }
%struct.WlMessage = type { ptr, ptr, ptr }
%struct.WlInterface = type { ptr, i32, i32, ptr, i32, ptr }
%struct.WlOfferSlot = type { ptr, i32, [64 x i8] }
; 0: seat_name, 1: has_seat, 2: ext_name, 3: has_ext, 4: wlr_name, 5: wlr_ver, 6: has_wlr,
; 7: offer_cnt, 8: prim_offer, 9: sel_offer, 10: sel_changed, 11: m_ver, 12: evict_idx, 13: slots[64]
%struct.WlCapState = type { i32, i32, i32, i32, i32, i32, i32, i32, ptr, ptr, i32, i32, i32, [64 x %struct.WlOfferSlot] }

; lml/core imports
declare ptr @memset(ptr, i32, i64)
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)
declare i32 @lml_str_eq(ptr, ptr)
declare i32 @lml_str_eq_icase(ptr, ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)

; POSIX libc
declare ptr @__errno_location()
declare ptr @getenv(ptr)
declare i32 @pipe2(ptr, i32)
declare i32 @poll(ptr, i64, i32)
declare i64 @read(i32, ptr, i64)
declare i32 @close(i32)
declare i32 @clock_gettime(i32, ptr)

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

define internal void @wl_on_reg_remove(ptr captures(none) %data, ptr captures(none) %reg, i32 %name) minsize optsize nounwind memory(none) {
entry:
  ret void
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

define internal void @wl_on_offer_mime(ptr %data, ptr %offer, ptr %mime) minsize optsize nounwind {
entry:
  %has_m = icmp ne ptr %mime, null
  br i1 %has_m, label %chk3, label %done
chk3:
  %e3 = call i32 @lml_str_eq_icase(ptr %mime, ptr @s_mime_utf8)
  %b3 = icmp ne i32 %e3, 0
  br i1 %b3, label %got_rank, label %chk2
chk2:
  %e2 = call i32 @lml_str_eq_icase(ptr %mime, ptr @s_mime_u8str)
  %b2 = icmp ne i32 %e2, 0
  br i1 %b2, label %got_rank, label %chk1
chk1:
  %e1 = call i32 @lml_str_eq_icase(ptr %mime, ptr @s_mime_plain)
  %b1 = icmp ne i32 %e1, 0
  br i1 %b1, label %got_rank, label %done
got_rank:
  %rank = phi i32 [ 3, %chk3 ], [ 2, %chk2 ], [ 1, %chk1 ]
  %cnt_p = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 7
  %cnt = load i32, ptr %cnt_p, align 4
  br label %find
find:
  %i = phi i32 [ 0, %got_rank ], [ %i1, %next ]
  %more = icmp slt i32 %i, %cnt
  br i1 %more, label %chk_slot, label %done
chk_slot:
  %i64 = sext i32 %i to i64
  %op = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 13, i64 %i64, i32 0
  %ov = load ptr, ptr %op, align 8
  %match = icmp eq ptr %ov, %offer
  br i1 %match, label %upd, label %next
upd:
  %rp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 13, i64 %i64, i32 1
  %old_r = load i32, ptr %rp, align 4
  %better = icmp sgt i32 %rank, %old_r
  br i1 %better, label %store_m, label %done
store_m:
  store i32 %rank, ptr %rp, align 4
  %mp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 13, i64 %i64, i32 2
  %cp = call i32 @lml_str_copy(ptr %mp, i32 64, ptr %mime)
  ret void
next:
  %i1 = add i32 %i, 1
  br label %find
done:
  ret void
}

; Destroys a superseded offer proxy and frees its slot in WlCapState.slots[].
define internal void @wl_reclaim_offer(ptr captures(none) %data, ptr %old_offer) minsize optsize nounwind {
entry:
  %cnt_p = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 7
  %cnt = load i32, ptr %cnt_p, align 4
  br label %scan
scan:
  %i = phi i32 [ 0, %entry ], [ %i1, %next ]
  %more = icmp slt i32 %i, %cnt
  br i1 %more, label %chk, label %done
chk:
  %i64 = sext i32 %i to i64
  %op = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 13, i64 %i64, i32 0
  %ov = load ptr, ptr %op, align 8
  %eq = icmp eq ptr %ov, %old_offer
  br i1 %eq, label %reclaim, label %next
reclaim:
  %vp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 11
  %ver = load i32, ptr %vp, align 4
  %xd = call ptr (ptr, i32, ptr, i32, i32, ...) @wl_proxy_marshal_flags(ptr %old_offer, i32 1, ptr null, i32 %ver, i32 1)
  %rp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 13, i64 %i64, i32 1
  %mp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 13, i64 %i64, i32 2, i64 0
  store ptr null, ptr %op, align 8
  store i32 0, ptr %rp, align 4
  store i8 0, ptr %mp, align 1
  br label %done
next:
  %i1 = add i32 %i, 1
  br label %scan
done:
  ret void
}

define internal void @wl_on_dev_offer(ptr %data, ptr %dev, ptr %offer) minsize optsize nounwind {
entry:
  %cnt_p = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 7
  %cnt = load i32, ptr %cnt_p, align 4
  ; 1. Prefer any reclaimed free (NULL) slot before growing or evicting
  br label %free_scan
free_scan:
  %fi = phi i32 [ 0, %entry ], [ %fi1, %free_next ]
  %fmore = icmp slt i32 %fi, %cnt
  br i1 %fmore, label %free_chk, label %chk_room
free_chk:
  %fi64 = sext i32 %fi to i64
  %fop = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 13, i64 %fi64, i32 0
  %fov = load ptr, ptr %fop, align 8
  %is_free = icmp eq ptr %fov, null
  br i1 %is_free, label %use_free, label %free_next
use_free:
  %frp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 13, i64 %fi64, i32 1
  %fmp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 13, i64 %fi64, i32 2, i64 0
  store ptr %offer, ptr %fop, align 8
  store i32 0, ptr %frp, align 4
  store i8 0, ptr %fmp, align 1
  %alf = call i32 @wl_proxy_add_listener(ptr %offer, ptr @g_wl_off_listener, ptr %data)
  br label %done
free_next:
  %fi1 = add i32 %fi, 1
  br label %free_scan
chk_room:
  %has_room = icmp slt i32 %cnt, 64
  br i1 %has_room, label %add, label %evict_init
add:
  %i64 = sext i32 %cnt to i64
  %op = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 13, i64 %i64, i32 0
  %rp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 13, i64 %i64, i32 1
  %mp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 13, i64 %i64, i32 2, i64 0
  store ptr %offer, ptr %op, align 8
  store i32 0, ptr %rp, align 4
  store i8 0, ptr %mp, align 1
  %cnt1 = add i32 %cnt, 1
  store i32 %cnt1, ptr %cnt_p, align 4
  %al = call i32 @wl_proxy_add_listener(ptr %offer, ptr @g_wl_off_listener, ptr %data)
  br label %done
evict_init:
  ; Round-robin eviction over 64 slots so newly arrived pending offers are not immediately thrash-evicted
  %pp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 8
  %sp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 9
  %vp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 11
  %ep = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 12
  %prim_o = load ptr, ptr %pp, align 8
  %sel_o = load ptr, ptr %sp, align 8
  %ver = load i32, ptr %vp, align 4
  %e_start = load i32, ptr %ep, align 4
  br label %evict_scan
evict_scan:
  %step = phi i32 [ 0, %evict_init ], [ %step1, %evict_next ]
  %emore = icmp slt i32 %step, 64
  br i1 %emore, label %evict_chk, label %drop_new
evict_chk:
  %ei0 = add i32 %e_start, %step
  %ei = and i32 %ei0, 63
  %ei64 = zext i32 %ei to i64
  %eop = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 13, i64 %ei64, i32 0
  %eov = load ptr, ptr %eop, align 8
  %is_p = icmp eq ptr %eov, %prim_o
  %is_s = icmp eq ptr %eov, %sel_o
  %active = or i1 %is_p, %is_s
  br i1 %active, label %evict_next, label %evict_reuse
evict_reuse:
  %has_old = icmp ne ptr %eov, null
  br i1 %has_old, label %des_old, label %store_reused
des_old:
  %xd = call ptr (ptr, i32, ptr, i32, i32, ...) @wl_proxy_marshal_flags(ptr %eov, i32 1, ptr null, i32 %ver, i32 1)
  br label %store_reused
store_reused:
  %erp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 13, i64 %ei64, i32 1
  %emp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 13, i64 %ei64, i32 2, i64 0
  store ptr %offer, ptr %eop, align 8
  store i32 0, ptr %erp, align 4
  store i8 0, ptr %emp, align 1
  %ei_next0 = add i32 %ei, 1
  %ei_next = and i32 %ei_next0, 63
  store i32 %ei_next, ptr %ep, align 4
  %al2 = call i32 @wl_proxy_add_listener(ptr %offer, ptr @g_wl_off_listener, ptr %data)
  br label %done
evict_next:
  %step1 = add i32 %step, 1
  br label %evict_scan
drop_new:
  ; Defensive fallback: destroy excess offer proxy instead of leaking.
  %xnew = call ptr (ptr, i32, ptr, i32, i32, ...) @wl_proxy_marshal_flags(ptr %offer, i32 1, ptr null, i32 %ver, i32 1)
  br label %done
done:
  ret void
}

define internal void @wl_on_dev_sel(ptr captures(none) %data, ptr captures(none) %dev, ptr %offer) minsize optsize nounwind {
entry:
  %pp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 8
  %sp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 9
  %old = load ptr, ptr %sp, align 8
  %prim = load ptr, ptr %pp, align 8
  store ptr %offer, ptr %sp, align 8
  %nz_old = icmp ne ptr %old, null
  %diff_new = icmp ne ptr %old, %offer
  %diff_prim = icmp ne ptr %old, %prim
  %r0 = and i1 %nz_old, %diff_new
  %do_rec = and i1 %r0, %diff_prim
  br i1 %do_rec, label %reclaim, label %chk_mark
reclaim:
  call void @wl_reclaim_offer(ptr %data, ptr %old)
  br label %chk_mark
chk_mark:
  %nz = icmp ne ptr %offer, null
  br i1 %nz, label %mark, label %done
mark:
  %cp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 10
  store i32 1, ptr %cp, align 4
  br label %done
done:
  ret void
}

define internal void @wl_on_dev_fin(ptr captures(none) %data, ptr captures(none) %dev) minsize optsize nounwind memory(none) {
entry:
  ret void
}

define internal void @wl_on_dev_prim(ptr captures(none) %data, ptr captures(none) %dev, ptr %offer) minsize optsize nounwind {
entry:
  %pp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 8
  %sp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 9
  %old = load ptr, ptr %pp, align 8
  %sel = load ptr, ptr %sp, align 8
  store ptr %offer, ptr %pp, align 8
  %nz_old = icmp ne ptr %old, null
  %diff_new = icmp ne ptr %old, %offer
  %diff_sel = icmp ne ptr %old, %sel
  %r0 = and i1 %nz_old, %diff_new
  %do_rec = and i1 %r0, %diff_sel
  br i1 %do_rec, label %reclaim, label %done
reclaim:
  call void @wl_reclaim_offer(ptr %data, ptr %old)
  br label %done
done:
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
  %op = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 13, i64 %i64, i32 0
  %ov = load ptr, ptr %op, align 8
  %eq = icmp eq ptr %ov, %offer
  br i1 %eq, label %found, label %fnext
fnext:
  %i1 = add i32 %i, 1
  br label %find
found:
  %rp = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 13, i64 %i64, i32 1
  %rk = load i32, ptr %rp, align 4
  %has_m = icmp sgt i32 %rk, 0
  br i1 %has_m, label %do_pipe, label %ret_null
do_pipe:
  %mime = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 13, i64 %i64, i32 2
  ; O_CLOEXEC(524288) | O_NONBLOCK(2048) = 526336
  %pr = call i32 @pipe2(ptr %fds, i32 526336)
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
  %t_start = call i64 @monotonic_ms()
  %deadline = add i64 %t_start, 1000 ; 1s overall cap (prevents slow-drip stalls)
  %pf_fd = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 0
  %pf_ev = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 1
  %pf_re = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 2
  br label %rd_loop
rd_loop:
  %now = call i64 @monotonic_ms()
  %rem = sub i64 %deadline, %now
  %still = icmp sgt i64 %rem, 0
  br i1 %still, label %do_poll_rd, label %done_rd
do_poll_rd:
  %gt300 = icmp sgt i64 %rem, 300
  %pt64 = select i1 %gt300, i64 300, i64 %rem
  %pt = trunc i64 %pt64 to i32
  store i32 %rfd, ptr %pf_fd, align 4
  store i16 1, ptr %pf_ev, align 2 ; POLLIN
  store i16 0, ptr %pf_re, align 2
  %pv = call i32 @poll(ptr %pfd, i64 1, i32 %pt)
  %ready = icmp sgt i32 %pv, 0
  br i1 %ready, label %do_rd, label %chk_poll_err
chk_poll_err:
  %p_neg = icmp slt i32 %pv, 0
  br i1 %p_neg, label %chk_poll_eintr, label %done_rd
chk_poll_eintr:
  %pep = call ptr @__errno_location()
  %pev = load i32, ptr %pep, align 4
  %p_intr = icmp eq i32 %pev, 4 ; EINTR
  br i1 %p_intr, label %rd_loop, label %done_rd
do_rd:
  %n = call i64 @read(i32 %rfd, ptr %chunk, i64 4096)
  %pos = icmp sgt i64 %n, 0
  br i1 %pos, label %push, label %chk_rd_err
chk_rd_err:
  %r_neg = icmp slt i64 %n, 0
  br i1 %r_neg, label %chk_rd_retry, label %done_rd
chk_rd_retry:
  %rep = call ptr @__errno_location()
  %rev = load i32, ptr %rep, align 4
  %r_intr = icmp eq i32 %rev, 4  ; EINTR
  %r_ag = icmp eq i32 %rev, 11   ; EAGAIN/EWOULDBLOCK
  %r_ret = or i1 %r_intr, %r_ag
  br i1 %r_ret, label %rd_loop, label %done_rd
push:
  %n32 = trunc i64 %n to i32
  %lp0 = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 1
  %cur = load i32, ptr %lp0, align 4
  %at_cap = icmp sge i32 %cur, 262144
  br i1 %at_cap, label %done_rd, label %do_push
do_push:
  %room = sub i32 262144, %cur
  %gt_r = icmp sgt i32 %n32, %room
  %take = select i1 %gt_r, i32 %room, i32 %n32
  %pb = call i32 @lml_buf_push_bytes(ptr %buf, ptr %chunk, i32 %take)
  %pb_ok = icmp ne i32 %pb, 0
  br i1 %pb_ok, label %chk_full, label %fail_close
chk_full:
  %new_len = add i32 %cur, %take
  %full = icmp sge i32 %new_len, 262144
  br i1 %full, label %done_rd_trunc, label %rd_loop
fail_close:
  %cf = call i32 @close(i32 %rfd)
  br label %free_null
done_rd_trunc:
  br label %done_rd
done_rd:
  %was_trunc = phi i1 [ false, %rd_loop ], [ false, %chk_poll_err ], [ false, %chk_poll_eintr ], [ false, %chk_rd_err ], [ false, %chk_rd_retry ], [ true, %push ], [ true, %done_rd_trunc ]
  %cr = call i32 @close(i32 %rfd)
  %lp = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 1
  %len0 = load i32, ptr %lp, align 4
  %has0 = icmp sgt i32 %len0, 0
  br i1 %has0, label %chk_trim, label %free_null
chk_trim:
  br i1 %was_trunc, label %trim_init, label %add_nul
trim_init:
  ; Trim any incomplete trailing multi-byte UTF-8 sequence split by the 256 KiB cap
  %dp_t = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 0
  %d_t = load ptr, ptr %dp_t, align 8
  %k0 = sub i32 %len0, 1
  br label %trim_loop
trim_loop:
  %k = phi i32 [ %k0, %trim_init ], [ %k1, %trim_cont ]
  %steps = phi i32 [ 0, %trim_init ], [ %steps1, %trim_cont ]
  %k_neg = icmp slt i32 %k, 0
  br i1 %k_neg, label %trim_zero, label %trim_chk
trim_chk:
  %k64 = zext i32 %k to i64
  %kp = getelementptr i8, ptr %d_t, i64 %k64
  %kb = load i8, ptr %kp, align 1
  %km = and i8 %kb, -64
  %is_cont = icmp eq i8 %km, -128
  %can_step = icmp slt i32 %steps, 3
  %go_cont = and i1 %is_cont, %can_step
  br i1 %go_cont, label %trim_cont, label %trim_lead
trim_cont:
  %k1 = sub i32 %k, 1
  %steps1 = add i32 %steps, 1
  br label %trim_loop
trim_lead:
  %rem_u = sub i32 %len0, %k
  %m1 = and i8 %kb, -128
  %is_1 = icmp eq i8 %m1, 0
  %m2 = and i8 %kb, -32
  %is_2 = icmp eq i8 %m2, -64
  %m3 = and i8 %kb, -16
  %is_3 = icmp eq i8 %m3, -32
  %m4 = and i8 %kb, -8
  %is_4 = icmp eq i8 %m4, -16
  %e3 = select i1 %is_4, i32 4, i32 5
  %e2 = select i1 %is_3, i32 3, i32 %e3
  %e1 = select i1 %is_2, i32 2, i32 %e2
  %exp_u = select i1 %is_1, i32 1, i32 %e1
  %incomp = icmp slt i32 %rem_u, %exp_u
  %n_trim = select i1 %incomp, i32 %k, i32 %len0
  br label %trim_apply
trim_zero:
  br label %trim_apply
trim_apply:
  %len_t = phi i32 [ %n_trim, %trim_lead ], [ 0, %trim_zero ]
  store i32 %len_t, ptr %lp, align 4
  %has_t = icmp sgt i32 %len_t, 0
  br i1 %has_t, label %add_nul, label %free_null
add_nul:
  %len = phi i32 [ %len0, %chk_trim ], [ %len_t, %trim_apply ]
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
  %st_sz_p = getelementptr %struct.WlCapState, ptr null, i64 1
  %st_sz = ptrtoint ptr %st_sz_p to i64
  %z = call ptr @memset(ptr %st, i32 0, i64 %st_sz)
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
  %mv_p = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 11
  store i32 %m_ver, ptr %mv_p, align 4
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
  %to64 = sext i32 %to_ms to i64
  %w_start = call i64 @monotonic_ms()
  %w_dead = add i64 %w_start, %to64
  %wl_fd = call i32 @wl_display_get_fd(ptr %dpy)
  %pf_fd = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 0
  %pf_ev = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 1
  %pf_re = getelementptr %struct.PollFd, ptr %pfd, i64 0, i32 2
  br label %wait_sel

wait_sel:
  %dp0 = call i32 @wl_display_dispatch_pending(ptr %dpy)
  %dp_err = icmp slt i32 %dp0, 0
  br i1 %dp_err, label %trig_timeout, label %chk_chg
chk_chg:
  %chg_v = load i32, ptr %chg_p, align 4
  %got_new = icmp ne i32 %chg_v, 0
  br i1 %got_new, label %got_new_sel, label %wait_poll
wait_poll:
  %w_now = call i64 @monotonic_ms()
  %w_rem = sub i64 %w_dead, %w_now
  %w_done = icmp sle i64 %w_rem, 0
  br i1 %w_done, label %trig_timeout, label %do_poll
do_poll:
  %fl_w = call i32 @wl_display_flush(ptr %dpy)
  %fl_neg = icmp slt i32 %fl_w, 0
  br i1 %fl_neg, label %chk_fl_err, label %poll_now
chk_fl_err:
  %fep = call ptr @__errno_location()
  %fev = load i32, ptr %fep, align 4
  %f_ag = icmp eq i32 %fev, 11 ; EAGAIN
  br i1 %f_ag, label %poll_now, label %trig_timeout
poll_now:
  %gt25 = icmp sgt i64 %w_rem, 25
  %pt64 = select i1 %gt25, i64 25, i64 %w_rem
  %pt = trunc i64 %pt64 to i32
  store i32 %wl_fd, ptr %pf_fd, align 4
  store i16 1, ptr %pf_ev, align 2 ; POLLIN
  store i16 0, ptr %pf_re, align 2
  %pv = call i32 @poll(ptr %pfd, i64 1, i32 %pt)
  %has_ev = icmp sgt i32 %pv, 0
  br i1 %has_ev, label %disp_ev, label %chk_wp_err
chk_wp_err:
  %wp_neg = icmp slt i32 %pv, 0
  br i1 %wp_neg, label %chk_wp_eintr, label %wait_sel
chk_wp_eintr:
  %wep = call ptr @__errno_location()
  %wev = load i32, ptr %wep, align 4
  %w_intr = icmp eq i32 %wev, 4 ; EINTR
  br i1 %w_intr, label %wait_sel, label %trig_timeout
disp_ev:
  %dr = call i32 @wl_display_dispatch(ptr %dpy)
  %dr_err = icmp slt i32 %dr, 0
  br i1 %dr_err, label %trig_timeout, label %wait_sel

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
  %dop = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 13, i64 %di64, i32 0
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

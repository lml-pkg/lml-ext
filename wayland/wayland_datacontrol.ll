; lml-ext/wayland -- Pure LLVM IR libwayland-client ext_data_control_v1 /
; zwlr_data_control_v1 clipboard & primary-selection reader and trigger-based capture.

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.PollFd = type { i32, i16, i16 }
%struct.Timespec = type { i64, i64 }
%struct.WlMessage = type { ptr, ptr, ptr }
%struct.WlInterface = type { ptr, i32, i32, ptr, i32, ptr }
%struct.WlOfferSlot = type { ptr, i32, [64 x i8] }
; 0: seat_name, 1: seat state (0 missing, 1 present, -1 stopped), 2: ext_name, 3: has_ext, 4: wlr_name, 5: wlr_ver, 6: has_wlr,
; 7: offer_cnt, 8: prim_offer, 9: sel_offer, 10: selection generation, 11: bound manager, 12: evict_idx, 13: slots[64], 14: has_bound_mgr
%struct.WlCapState = type { i32, i32, i32, i32, i32, i32, i32, i32, ptr, ptr, i32, i32, i32, [64 x %struct.WlOfferSlot], i32 }

; lml/core imports
declare ptr @memset(ptr, i32, i64)
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)
declare i32 @lml_str_eq(ptr, ptr)
declare i32 @lml_str_eq_ascii_icase(ptr, ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)

; POSIX libc
declare ptr @__errno_location()
declare i32 @fcntl(i32, i32, ...)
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
@wl_callback_interface = external constant %struct.WlInterface
declare i32 @wl_display_prepare_read(ptr)
declare i32 @wl_display_read_events(ptr)
declare void @wl_display_cancel_read(ptr)
declare i32 @wl_display_flush(ptr)
declare i32 @wl_display_get_fd(ptr)
declare i32 @wl_display_dispatch_pending(ptr)
declare ptr @wl_proxy_marshal_flags(ptr, i32, ptr, i32, i32, ...)
declare i32 @wl_proxy_add_listener(ptr, ptr, ptr)
declare void @wl_proxy_destroy(ptr)

@s_wlr_sig_primary = private constant [4 x i8] c"2?o\00"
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
  ptr @s_wlr_off, i32 1, i32 2, ptr @g_wl_off_reqs, i32 1, ptr @g_wl_off_evts
}, align 8

@g_ext_off_types = private unnamed_addr constant [1 x ptr] [ptr @g_ext_off_iface], align 8
@g_wlr_off_types = private unnamed_addr constant [1 x ptr] [ptr @g_wlr_off_iface], align 8
@g_wl_dev_reqs = private unnamed_addr constant [3 x %struct.WlMessage] [
  %struct.WlMessage { ptr @s_wl_m_ss, ptr @s_wl_sig_qo, ptr @g_wl_null_types },
  %struct.WlMessage { ptr @s_wl_m_des, ptr @s_empty, ptr @g_wl_null_types },
  %struct.WlMessage { ptr @s_wl_m_sps, ptr @s_wl_sig_qo, ptr @g_wl_null_types }
], align 8
@g_wlr_dev_reqs = private unnamed_addr constant [3 x %struct.WlMessage] [
  %struct.WlMessage { ptr @s_wl_m_ss, ptr @s_wl_sig_qo, ptr @g_wl_null_types },
  %struct.WlMessage { ptr @s_wl_m_des, ptr @s_empty, ptr @g_wl_null_types },
  %struct.WlMessage { ptr @s_wl_m_sps, ptr @s_wlr_sig_primary, ptr @g_wl_null_types }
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
  %struct.WlMessage { ptr @s_wl_e_pri, ptr @s_wlr_sig_primary, ptr @g_wlr_off_types }
], align 8
@g_ext_dev_iface = private unnamed_addr constant %struct.WlInterface {
  ptr @s_ext_dev, i32 1, i32 3, ptr @g_wl_dev_reqs, i32 4, ptr @g_ext_dev_evts
}, align 8
@g_wlr_dev_iface = private unnamed_addr constant %struct.WlInterface {
  ptr @s_wlr_dev, i32 2, i32 3, ptr @g_wlr_dev_reqs, i32 4, ptr @g_wlr_dev_evts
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

define internal void @wl_on_reg_global(ptr %data, ptr %reg, i32 %name, ptr %iface, i32 %ver) nounwind {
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

define internal void @wl_on_reg_remove(ptr captures(none) %data, ptr captures(none) %reg, i32 %name) nounwind {
entry:
  %seat = load i32, ptr %data
  %hsp = getelementptr %struct.WlCapState, ptr %data, i32 0, i32 1
  %hs = load i32, ptr %hsp
  %mp = getelementptr %struct.WlCapState, ptr %data, i32 0, i32 11
  %mgr = load i32, ptr %mp
  %hmp = getelementptr %struct.WlCapState, ptr %data, i32 0, i32 14
  %hm = load i32, ptr %hmp
  %has_seat = icmp eq i32 %hs, 1
  %eq_seat = icmp eq i32 %seat, %name
  %is_seat = and i1 %has_seat, %eq_seat
  %has_mgr = icmp ne i32 %hm, 0
  %eq_mgr = icmp eq i32 %mgr, %name
  %is_mgr = and i1 %has_mgr, %eq_mgr
  %invalid = or i1 %is_seat, %is_mgr
  br i1 %invalid, label %stop, label %discovery
stop:
  call void @wl_on_dev_fin(ptr %data, ptr null)
  br label %done
discovery:
  %ep = getelementptr %struct.WlCapState, ptr %data, i32 0, i32 2
  %hep = getelementptr %struct.WlCapState, ptr %data, i32 0, i32 3
  %wp = getelementptr %struct.WlCapState, ptr %data, i32 0, i32 4
  %hwp = getelementptr %struct.WlCapState, ptr %data, i32 0, i32 6
  %ext = load i32, ptr %ep
  %he_v = load i32, ptr %hep
  %wlr = load i32, ptr %wp
  %hw_v = load i32, ptr %hwp
  %has_ext = icmp ne i32 %he_v, 0
  %eq_ext = icmp eq i32 %ext, %name
  %is_ext = and i1 %has_ext, %eq_ext
  %has_wlr = icmp ne i32 %hw_v, 0
  %eq_wlr = icmp eq i32 %wlr, %name
  %is_wlr = and i1 %has_wlr, %eq_wlr
  br i1 %is_ext, label %clear_ext, label %check_wlr
clear_ext:
  store i32 0, ptr %hep
  br label %done
check_wlr:
  br i1 %is_wlr, label %clear_wlr, label %done
clear_wlr:
  store i32 0, ptr %hwp
  br label %done
done:
  ret void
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

define internal void @wl_on_offer_mime(ptr %data, ptr %offer, ptr %mime) nounwind {
entry:
  %has_m = icmp ne ptr %mime, null
  br i1 %has_m, label %chk3, label %done
chk3:
  %e3 = call i32 @lml_str_eq_ascii_icase(ptr %mime, ptr @s_mime_utf8)
  %b3 = icmp ne i32 %e3, 0
  br i1 %b3, label %got_rank, label %chk2
chk2:
  %e2 = call i32 @lml_str_eq_ascii_icase(ptr %mime, ptr @s_mime_u8str)
  %b2 = icmp ne i32 %e2, 0
  br i1 %b2, label %got_rank, label %chk1
chk1:
  %e1 = call i32 @lml_str_eq_ascii_icase(ptr %mime, ptr @s_mime_plain)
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
define internal void @wl_reclaim_offer(ptr captures(none) %data, ptr %old_offer) nounwind {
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
  %xd = call ptr (ptr, i32, ptr, i32, i32, ...) @wl_proxy_marshal_flags(ptr %old_offer, i32 1, ptr null, i32 1, i32 1)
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

define internal void @wl_on_dev_offer(ptr %data, ptr %dev, ptr %offer) nounwind {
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
  %ep = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 12
  %prim_o = load ptr, ptr %pp, align 8
  %sel_o = load ptr, ptr %sp, align 8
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
  %xd = call ptr (ptr, i32, ptr, i32, i32, ...) @wl_proxy_marshal_flags(ptr %eov, i32 1, ptr null, i32 1, i32 1)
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
  %xnew = call ptr (ptr, i32, ptr, i32, i32, ...) @wl_proxy_marshal_flags(ptr %offer, i32 1, ptr null, i32 1, i32 1)
  br label %done
done:
  ret void
}

define internal void @wl_on_dev_sel(ptr captures(none) %data, ptr captures(none) %dev, ptr %offer) nounwind {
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
  %cp = getelementptr %struct.WlCapState, ptr %data, i64 0, i32 10
  %gen = load i32, ptr %cp
  %next = add i32 %gen, 1
  store i32 %next, ptr %cp
  br label %done
done:
  ret void
}

define internal void @wl_on_dev_fin(ptr captures(none) %data, ptr captures(none) %dev) nounwind {
entry:
  %flag = getelementptr %struct.WlCapState, ptr %data, i32 0, i32 1
  store i32 -1, ptr %flag
  ret void
}

define internal void @wl_on_dev_prim(ptr captures(none) %data, ptr captures(none) %dev, ptr %offer) nounwind {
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

; One private display per session. Each successful prepare is paired with
; read_events or cancel_read, including timeout and flush error paths.
define internal i1 @wl_pump(ptr %dpy, ptr %st, i32 %pipe, i64 %deadline) nounwind {
entry:
  %fds = alloca [2 x %struct.PollFd], align 4
  %fd = call i32 @wl_display_get_fd(ptr %dpy)
  store i32 %fd, ptr %fds
  %events = getelementptr i8, ptr %fds, i64 4
  %revents = getelementptr i8, ptr %fds, i64 6
  %pfd = getelementptr i8, ptr %fds, i64 8
  store i32 %pipe, ptr %pfd
  %pev = getelementptr i8, ptr %fds, i64 12
  store i16 1, ptr %pev
  %prev = getelementptr i8, ptr %fds, i64 14
  %flag = getelementptr %struct.WlCapState, ptr %st, i32 0, i32 1
  br label %loop
loop:
  %now = call i64 @monotonic_ms()
  %rem = sub i64 %deadline, %now
  %time = icmp sgt i64 %rem, 0
  %state = load i32, ptr %flag
  %active = icmp sge i32 %state, 0
  %clock_ok = icmp ne i64 %now, 0
  %before = and i1 %clock_ok, %time
  %go = and i1 %before, %active
  br i1 %go, label %prepare, label %fail
prepare:
  %prep = call i32 @wl_display_prepare_read(ptr %dpy)
  %prepared = icmp eq i32 %prep, 0
  br i1 %prepared, label %flush, label %dispatch
flush:
  %r = call i32 @wl_display_flush(ptr %dpy)
  %sent = icmp sge i32 %r, 0
  br i1 %sent, label %wait, label %flush_err
flush_err:
  %ep = call ptr @__errno_location()
  %e = load i32, ptr %ep
  switch i32 %e, label %abort [
    i32 11, label %wait
    i32 4, label %retry
  ]
wait:
  %mask = select i1 %sent, i16 1, i16 5
  store i16 %mask, ptr %events
  %ms = trunc i64 %rem to i32
  %n = call i32 @poll(ptr %fds, i64 2, i32 %ms)
  %neg = icmp slt i32 %n, 0
  br i1 %neg, label %poll_err, label %check
poll_err:
  %pep = call ptr @__errno_location()
  %pe = load i32, ptr %pep
  %intr = icmp eq i32 %pe, 4
  br i1 %intr, label %retry, label %abort
retry:
  call void @wl_display_cancel_read(ptr %dpy)
  br label %loop
check:
  %timeout = icmp eq i32 %n, 0
  %de = load i16, ptr %revents
  %re = load i16, ptr %prev
  %derr = and i16 %de, 56
  %rerr = and i16 %re, 40 ; pipe HUP still requires a read to confirm EOF
  %err = or i16 %derr, %rerr
  %bad = icmp ne i16 %err, 0
  %stop = or i1 %timeout, %bad
  br i1 %stop, label %abort, label %ready
ready:
  %in = and i16 %de, 1
  %readable = icmp ne i16 %in, 0
  br i1 %readable, label %read, label %cancel
cancel:
  call void @wl_display_cancel_read(ptr %dpy)
  br i1 %sent, label %dispatch, label %loop
read:
  %rd = call i32 @wl_display_read_events(ptr %dpy)
  %ok = icmp eq i32 %rd, 0
  br i1 %ok, label %dispatch, label %fail
dispatch:
  %count = call i32 @wl_display_dispatch_pending(ptr %dpy)
  %good = icmp sge i32 %count, 0
  %finished = load i32, ptr %flag
  %live = icmp sge i32 %finished, 0
  %valid = and i1 %good, %live
  %after = call i64 @monotonic_ms()
  %timely = icmp slt i64 %after, %deadline
  %success = and i1 %valid, %timely
  ret i1 %success
abort:
  call void @wl_display_cancel_read(ptr %dpy)
  br label %fail
fail:
  ret i1 false
}

@g_sync_listener = private constant [1 x ptr] [ptr @wl_synced]
define internal void @wl_synced(ptr captures(none) %done, ptr captures(none) %cb, i32 %serial) nounwind {
entry:
  store i8 1, ptr %done
  ret void
}

define internal i1 @wl_sync(ptr %dpy, ptr %st) nounwind {
entry:
  %done = alloca i8, align 1
  store i8 0, ptr %done
  %now = call i64 @monotonic_ms()
  %deadline = add i64 %now, 1000
  %cb = call ptr (ptr, i32, ptr, i32, i32, ...) @wl_proxy_marshal_flags(ptr %dpy, i32 0, ptr @wl_callback_interface, i32 1, i32 0, ptr null)
  %exists = icmp ne ptr %cb, null
  br i1 %exists, label %listen, label %fail
listen:
  %r = call i32 @wl_proxy_add_listener(ptr %cb, ptr @g_sync_listener, ptr %done)
  %ok = icmp eq i32 %r, 0
  br i1 %ok, label %loop, label %end
loop:
  %valid = call i1 @wl_pump(ptr %dpy, ptr %st, i32 -1, i64 %deadline)
  %v = load i8, ptr %done
  %complete = icmp ne i8 %v, 0
  %pending = icmp eq i8 %v, 0
  %more = and i1 %pending, %valid
  %success = and i1 %complete, %valid
  br i1 %more, label %loop, label %end
end:
  %result = phi i1 [ false, %listen ], [ %success, %loop ]
  call void @wl_proxy_destroy(ptr %cb)
  ret i1 %result
fail:
  ret i1 false
}

define internal ptr @wl_receive_offer_u8(ptr %dpy, ptr %st, ptr %offer, ptr %out_len) nounwind {
entry:
  %fds = alloca [2 x i32], align 4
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
  %pr = call i32 @pipe2(ptr %fds, i32 524288)
  %pok = icmp eq i32 %pr, 0
  br i1 %pok, label %do_rcv, label %ret_null
do_rcv:
  %rfd = load i32, ptr %fds, align 4
  %wfd_p = getelementptr [2 x i32], ptr %fds, i64 0, i64 1
  %wfd = load i32, ptr %wfd_p, align 4
  ; F_SETFL on the read end only. The sender gets a blocking pipe.
  %fc = call i32 (i32, i32, ...) @fcntl(i32 %rfd, i32 4, i32 2048)
  %configured = icmp eq i32 %fc, 0
  br i1 %configured, label %request, label %pipe_error
pipe_error:
  call i32 @close(i32 %wfd)
  call i32 @close(i32 %rfd)
  br label %ret_null
request:
  %m0 = call ptr (ptr, i32, ptr, i32, i32, ...) @wl_proxy_marshal_flags(ptr %offer, i32 0, ptr null, i32 1, i32 0, ptr %mime, i32 %wfd)
  %cw = call i32 @close(i32 %wfd)
  call void @lml_buf_init(ptr %buf)
  %t_start = call i64 @monotonic_ms()
  %deadline = add i64 %t_start, 1000 ; 1s overall cap (prevents slow-drip stalls)
  %initial = add i64 %t_start, 300
  br label %rd_loop
rd_loop:
  %idle = phi i64 [ %initial, %request ], [ %idle, %chk_rd_retry ], [ %next, %do_push ]
  %earlier = icmp ult i64 %idle, %deadline
  %until = select i1 %earlier, i64 %idle, i64 %deadline
  %ready = call i1 @wl_pump(ptr %dpy, ptr %st, i32 %rfd, i64 %until)
  br i1 %ready, label %do_rd, label %fail_close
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
  br i1 %r_ret, label %rd_loop, label %fail_close
push:
  %n32 = trunc i64 %n to i32
  %lp0 = getelementptr %struct.LmlByteBuf, ptr %buf, i64 0, i32 1
  %cur = load i32, ptr %lp0, align 4
  %new_len = add i32 %cur, %n32
  %overflow = icmp ugt i32 %new_len, 262144
  br i1 %overflow, label %fail_close, label %do_push
do_push:
  %last = call i64 @monotonic_ms()
  %next = add i64 %last, 300
  %pb = call i32 @lml_buf_push_bytes(ptr %buf, ptr %chunk, i32 %n32)
  %pb_ok = icmp ne i32 %pb, 0
  br i1 %pb_ok, label %rd_loop, label %fail_close
fail_close:
  call i32 @close(i32 %rfd)
  br label %free_null
done_rd:
  call i32 @close(i32 %rfd)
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
define internal ptr @wl_run_session(i32 %mode, ptr %trigger_cb, ptr %userdata, i32 %timeout_ms, ptr %out_prev_u8, ptr %out_len) nounwind {
entry:
  %st = alloca %struct.WlCapState, align 8
  %has_prev_out = icmp ne ptr %out_prev_u8, null
  br i1 %has_prev_out, label %z_prev, label %chk_ol
z_prev:
  store ptr null, ptr %out_prev_u8, align 8
  br label %chk_ol
chk_ol:
  %has_ol = icmp ne ptr %out_len, null
  br i1 %has_ol, label %z_ol, label %conn
z_ol:
  store i32 0, ptr %out_len, align 4
  br label %conn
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
  %rt1 = call i1 @wl_sync(ptr %dpy, ptr %st)
  %listening = icmp eq i32 %rl, 0
  %discovered = and i1 %rt1, %listening
  %hs_p = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 1
  %he_p = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 3
  %hw_p = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 6
  %hs = load i32, ptr %hs_p, align 4
  %h_ext = load i32, ptr %he_p, align 4
  %h_wlr = load i32, ptr %hw_p, align 4
  %has_mgr = or i32 %h_ext, %h_wlr
  %ok1 = icmp eq i32 %hs, 1
  %ok2 = icmp ne i32 %has_mgr, 0
  %both = and i1 %ok1, %ok2
  %can_bind = and i1 %both, %discovered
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
  store i32 %m_name, ptr %mv_p, align 4
  %hm_p = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 14
  store i32 1, ptr %hm_p, align 4
  %dev = call ptr (ptr, i32, ptr, i32, i32, ...) @wl_proxy_marshal_flags(ptr %mgr, i32 1, ptr %d_if, i32 %m_ver, i32 0, ptr null, ptr %seat)
  %hdev = icmp ne ptr %dev, null
  br i1 %hdev, label %dev_listen, label %cleanup_sm

dev_listen:
  %dl = call i32 @wl_proxy_add_listener(ptr %dev, ptr @g_wl_dev_listener, ptr %st)
  %watching = icmp eq i32 %dl, 0
  br i1 %watching, label %sync_device, label %trig_timeout
sync_device:
  %active = call i1 @wl_sync(ptr %dpy, ptr %st)
  br i1 %active, label %choose, label %trig_timeout
choose:
  switch i32 %mode, label %do_read_sel [
    i32 1, label %do_read_prim
    i32 2, label %do_trigger
  ]

do_read_prim:
  %pp = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 8
  %po = load ptr, ptr %pp, align 8
  %u_prim = call ptr @wl_receive_offer_u8(ptr %dpy, ptr %st, ptr %po, ptr %out_len)
  br label %cleanup_offers

do_read_sel:
  %sp = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 9
  %so = load ptr, ptr %sp, align 8
  %u_sel = call ptr @wl_receive_offer_u8(ptr %dpy, ptr %st, ptr %so, ptr %out_len)
  br label %cleanup_offers

do_trigger:
  %sp_old = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 9
  br i1 %has_prev_out, label %snap_prev, label %run_trig
snap_prev:
  %so_old = load ptr, ptr %sp_old, align 8
  %prev_u8 = call ptr @wl_receive_offer_u8(ptr %dpy, ptr %st, ptr %so_old, ptr null)
  store ptr %prev_u8, ptr %out_prev_u8, align 8
  br label %run_trig
run_trig:
  ; A sync barrier includes changes queued during the previous transfer.
  %seat_state = load i32, ptr %hs_p
  %running = icmp eq i32 %seat_state, 1
  br i1 %running, label %drain, label %trig_timeout
drain:
  %drained = call i1 @wl_sync(ptr %dpy, ptr %st)
  br i1 %drained, label %baseline, label %trig_timeout
baseline:
  %chg_p = getelementptr %struct.WlCapState, ptr %st, i64 0, i32 10
  %baseline_gen = load i32, ptr %chg_p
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
  br label %wait_sel
wait_sel:
  %event = call i1 @wl_pump(ptr %dpy, ptr %st, i32 -1, i64 %w_dead)
  br i1 %event, label %check_sel, label %trig_timeout
check_sel:
  %gen = load i32, ptr %chg_p
  %changed = icmp ne i32 %gen, %baseline_gen
  %so_new = load ptr, ptr %sp_old
  %offered = icmp ne ptr %so_new, null
  %got = and i1 %changed, %offered
  br i1 %got, label %got_new_sel, label %wait_sel
got_new_sel:
  %u_new = call ptr @wl_receive_offer_u8(ptr %dpy, ptr %st, ptr %so_new, ptr %out_len)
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
  %x1 = call ptr (ptr, i32, ptr, i32, i32, ...) @wl_proxy_marshal_flags(ptr %dov, i32 1, ptr null, i32 1, i32 1)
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

; API: Read primary selection for nonzero primary, otherwise clipboard. On success free the terminated UTF-8 allocation with `lml_free`.
define dso_local ptr @lml_wl_clipboard_read_u8_alloc(i32 %primary, ptr %out_len) nounwind {
entry:
  %is_p = icmp ne i32 %primary, 0
  %mode = select i1 %is_p, i32 1, i32 0
  %r = call ptr @wl_run_session(i32 %mode, ptr null, ptr null, i32 0, ptr null, ptr %out_len)
  ret ptr %r
}

; Free both results with lml_free. A snapshot can be returned even if capture fails.
; API: Capture text around a trigger callback with timeout in milliseconds. Free returned and previous UTF-8 allocations with `lml_free` when present.
define dso_local ptr @lml_wl_clipboard_capture_trigger_u8_alloc(ptr %trigger_cb, ptr %userdata, i32 %timeout_ms, ptr %out_prev_u8, ptr %out_len) nounwind {
entry:
  %r = call ptr @wl_run_session(i32 2, ptr %trigger_cb, ptr %userdata, i32 %timeout_ms, ptr %out_prev_u8, ptr %out_len)
  ret ptr %r
}

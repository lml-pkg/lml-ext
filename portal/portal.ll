; lml-ext/portal -- Linux xdg-desktop-portal client over GDBus:
;   - org.freedesktop.portal.Settings (color-scheme dark mode query & live watch)
;   - org.freedesktop.portal.GlobalShortcuts (session, BindShortcuts, Activated/Deactivated)
;   - org.freedesktop.portal.RemoteDesktop v2 (keyboard session, restore_token callback, keycode inject)

; lml/core imports
declare i32 @lml_str_len(ptr)
declare i32 @lml_str_eq(ptr, ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)

; POSIX libc
declare i32 @usleep(i32)

; GLib / GIO / GDBus imports
declare ptr @g_bus_get_sync(i32, ptr, ptr)
declare void @g_object_unref(ptr)
declare i32 @g_utf8_validate(ptr, i64, ptr)
declare i32 @g_variant_is_object_path(ptr)
declare i32 @g_timeout_add(i32, ptr, ptr)
declare i32 @g_source_remove(i32)
declare ptr @g_dbus_connection_call_sync(ptr, ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, ptr, ptr)
declare void @g_dbus_connection_call(ptr, ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, ptr, ptr, ptr)
declare i32 @g_dbus_connection_signal_subscribe(ptr, ptr, ptr, ptr, ptr, ptr, i32, ptr, ptr, ptr)
declare void @g_dbus_connection_signal_unsubscribe(ptr, i32)
declare ptr @g_variant_new_string(ptr)
declare ptr @g_variant_new_object_path(ptr)
declare ptr @g_variant_new_int32(i32)
declare ptr @g_variant_new_uint32(i32)
declare ptr @g_variant_new_variant(ptr)
declare ptr @g_variant_new_tuple(ptr, i64)
declare ptr @g_variant_new_dict_entry(ptr, ptr)
declare void @g_variant_builder_init(ptr, ptr)
declare void @g_variant_builder_add_value(ptr, ptr)
declare ptr @g_variant_builder_end(ptr)
declare i64 @g_variant_n_children(ptr)
declare ptr @g_variant_get_child_value(ptr, i64)
declare ptr @g_variant_get_variant(ptr)
declare ptr @g_variant_lookup_value(ptr, ptr, ptr)
declare i32 @g_variant_is_of_type(ptr, ptr)
declare ptr @g_variant_get_string(ptr, ptr)
declare i32 @g_variant_get_uint32(ptr)
declare double @g_variant_get_double(ptr)
declare void @g_variant_unref(ptr)

; D-Bus names & strings
@s_portal_bus = private unnamed_addr constant [31 x i8] c"org.freedesktop.portal.Desktop\00", align 1
@s_portal_path = private unnamed_addr constant [32 x i8] c"/org/freedesktop/portal/desktop\00", align 1
@s_portal_set = private unnamed_addr constant [32 x i8] c"org.freedesktop.portal.Settings\00", align 1
@s_portal_gs = private unnamed_addr constant [39 x i8] c"org.freedesktop.portal.GlobalShortcuts\00", align 1
@s_portal_rd = private unnamed_addr constant [37 x i8] c"org.freedesktop.portal.RemoteDesktop\00", align 1
@s_portal_req = private unnamed_addr constant [31 x i8] c"org.freedesktop.portal.Request\00", align 1
@s_portal_sess = private unnamed_addr constant [31 x i8] c"org.freedesktop.portal.Session\00", align 1

@s_m_readone = private unnamed_addr constant [8 x i8] c"ReadOne\00", align 1
@s_m_read = private unnamed_addr constant [5 x i8] c"Read\00", align 1
@s_m_csess = private unnamed_addr constant [14 x i8] c"CreateSession\00", align 1
@s_m_bshort = private unnamed_addr constant [14 x i8] c"BindShortcuts\00", align 1
@s_m_seldev = private unnamed_addr constant [14 x i8] c"SelectDevices\00", align 1
@s_m_start = private unnamed_addr constant [6 x i8] c"Start\00", align 1
@s_m_nkk = private unnamed_addr constant [22 x i8] c"NotifyKeyboardKeycode\00", align 1
@s_m_close = private unnamed_addr constant [6 x i8] c"Close\00", align 1

@s_sig_setchg = private unnamed_addr constant [15 x i8] c"SettingChanged\00", align 1
@s_sig_resp = private unnamed_addr constant [9 x i8] c"Response\00", align 1
@s_sig_act = private unnamed_addr constant [10 x i8] c"Activated\00", align 1
@s_sig_deact = private unnamed_addr constant [12 x i8] c"Deactivated\00", align 1
@s_sig_closed = private unnamed_addr constant [7 x i8] c"Closed\00", align 1

@s_ns_appear = private unnamed_addr constant [27 x i8] c"org.freedesktop.appearance\00", align 1
@s_k_scheme = private unnamed_addr constant [13 x i8] c"color-scheme\00", align 1
@s_k_accent = private unnamed_addr constant [13 x i8] c"accent-color\00", align 1
@s_k_htok = private unnamed_addr constant [13 x i8] c"handle_token\00", align 1
@s_k_stok = private unnamed_addr constant [21 x i8] c"session_handle_token\00", align 1
@s_k_shnd = private unnamed_addr constant [15 x i8] c"session_handle\00", align 1
@s_k_desc = private unnamed_addr constant [12 x i8] c"description\00", align 1
@s_k_ptrig = private unnamed_addr constant [18 x i8] c"preferred_trigger\00", align 1
@s_k_types = private unnamed_addr constant [6 x i8] c"types\00", align 1
@s_k_pmode = private unnamed_addr constant [13 x i8] c"persist_mode\00", align 1
@s_k_rtok = private unnamed_addr constant [14 x i8] c"restore_token\00", align 1
@s_k_devs = private unnamed_addr constant [8 x i8] c"devices\00", align 1

@s_pfx_gs_cs = private unnamed_addr constant [11 x i8] c"lml_gs_cs_\00", align 1
@s_pfx_gs_ss = private unnamed_addr constant [11 x i8] c"lml_gs_ss_\00", align 1
@s_pfx_gs_bs = private unnamed_addr constant [11 x i8] c"lml_gs_bs_\00", align 1
@s_pfx_rd_cs = private unnamed_addr constant [11 x i8] c"lml_rd_cs_\00", align 1
@s_pfx_rd_ss = private unnamed_addr constant [11 x i8] c"lml_rd_ss_\00", align 1
@s_pfx_rd_sd = private unnamed_addr constant [11 x i8] c"lml_rd_sd_\00", align 1
@s_pfx_rd_st = private unnamed_addr constant [11 x i8] c"lml_rd_st_\00", align 1
@s_empty = private unnamed_addr constant [1 x i8] c"\00", align 1

@vt_v = private unnamed_addr constant [2 x i8] c"v\00", align 1
@vt_u = private unnamed_addr constant [2 x i8] c"u\00", align 1
@vt_s = private unnamed_addr constant [2 x i8] c"s\00", align 1
@vt_o = private unnamed_addr constant [2 x i8] c"o\00", align 1
@vt_r = private unnamed_addr constant [2 x i8] c"r\00", align 1
@vt_unit = private unnamed_addr constant [3 x i8] c"()\00", align 1
@vt_tup_o = private unnamed_addr constant [4 x i8] c"(o)\00", align 1
@vt_tup_v = private unnamed_addr constant [4 x i8] c"(v)\00", align 1
@vt_ddd = private unnamed_addr constant [6 x i8] c"(ddd)\00", align 1
@vt_asv = private unnamed_addr constant [6 x i8] c"a{sv}\00", align 1
@vt_sig_setchg = private unnamed_addr constant [6 x i8] c"(ssv)\00", align 1
@vt_sig_resp = private unnamed_addr constant [9 x i8] c"(ua{sv})\00", align 1
@vt_gs_arr = private unnamed_addr constant [10 x i8] c"a(sa{sv})\00", align 1

; Monotonic portal request/session handle token sequence counter
@g_tok_seq = internal global i32 0, align 4

; Shared connection & Settings state
@g_conn = internal global ptr null, align 8
@g_theme_sub = internal global i32 0, align 4
@g_theme_cb = internal global ptr null, align 8
@g_theme_ud = internal global ptr null, align 8
@g_accent_cb = internal global ptr null, align 8
@g_accent_ud = internal global ptr null, align 8

; GlobalShortcuts state
@g_gs_act_sub = internal global i32 0, align 4
@g_gs_deact_sub = internal global i32 0, align 4
@g_gs_req_sub = internal global i32 0, align 4
@g_gs_fire_tm = internal global i32 0, align 4
@g_gs_cb = internal global ptr null, align 8
@g_gs_ud = internal global ptr null, align 8
@g_gs_id = internal global [64 x i8] zeroinitializer, align 1
@g_gs_desc = internal global [128 x i8] zeroinitializer, align 1
@g_gs_trig = internal global [64 x i8] zeroinitializer, align 1
@g_gs_cs_req = internal global [256 x i8] zeroinitializer, align 1
@g_gs_sess = internal global [256 x i8] zeroinitializer, align 1

; RemoteDesktop state
@g_rd_req_sub = internal global i32 0, align 4
@g_rd_cls_sub = internal global i32 0, align 4
@g_rd_cs_req = internal global [256 x i8] zeroinitializer, align 1
@g_rd_sd_req = internal global [256 x i8] zeroinitializer, align 1
@g_rd_st_req = internal global [256 x i8] zeroinitializer, align 1
@g_rd_sess = internal global [256 x i8] zeroinitializer, align 1
@g_rd_init_tok = internal global [256 x i8] zeroinitializer, align 1
@g_rd_tok_cb = internal global ptr null, align 8
@g_rd_tok_ud = internal global ptr null, align 8
@g_rd_tok_used = internal global i32 0, align 4
@g_rd_retried = internal global i32 0, align 4
@g_rd_ready = internal global i32 0, align 4

; ============================================================================
; Internal Helpers
; ============================================================================

define internal ptr @ensure_conn() minsize optsize nounwind {
entry:
  %c = load ptr, ptr @g_conn, align 8
  %ok = icmp ne ptr %c, null
  br i1 %ok, label %ret_c, label %open
open:
  %nc = call ptr @g_bus_get_sync(i32 2, ptr null, ptr null)
  store ptr %nc, ptr @g_conn, align 8
  ret ptr %nc
ret_c:
  ret ptr %c
}

; Copies src into dst[0..cap-1] without splitting a multi-byte UTF-8 sequence.
define internal i32 @utf8_copy_safe(ptr %dst, i32 %cap, ptr %src) minsize optsize nounwind {
entry:
  %ok_d = icmp ne ptr %dst, null
  %ok_c = icmp sgt i32 %cap, 0
  %ok = and i1 %ok_d, %ok_c
  br i1 %ok, label %chk_src, label %ret0
chk_src:
  %has_s = icmp ne ptr %src, null
  br i1 %has_s, label %copy_init, label %zero_empty
zero_empty:
  store i8 0, ptr %dst, align 1
  ret i32 0
copy_init:
  %max = sub i32 %cap, 1
  br label %cp_loop
cp_loop:
  %i = phi i32 [ 0, %copy_init ], [ %i1, %cp_step ]
  %at_max = icmp sge i32 %i, %max
  br i1 %at_max, label %chk_trunc, label %cp_load
cp_load:
  %i64 = zext i32 %i to i64
  %sp = getelementptr i8, ptr %src, i64 %i64
  %ch = load i8, ptr %sp, align 1
  %is_nul = icmp eq i8 %ch, 0
  br i1 %is_nul, label %store_nul, label %cp_step
cp_step:
  %dp = getelementptr i8, ptr %dst, i64 %i64
  store i8 %ch, ptr %dp, align 1
  %i1 = add i32 %i, 1
  br label %cp_loop
chk_trunc:
  %m64 = zext i32 %max to i64
  %sp_end = getelementptr i8, ptr %src, i64 %m64
  %next_ch = load i8, ptr %sp_end, align 1
  %was_trunc = icmp ne i8 %next_ch, 0
  br i1 %was_trunc, label %trim_init, label %store_nul
trim_init:
  %k0 = sub i32 %max, 1
  br label %trim_loop
trim_loop:
  %k = phi i32 [ %k0, %trim_init ], [ %k1, %trim_cont ]
  %k_neg = icmp slt i32 %k, 0
  br i1 %k_neg, label %trim_zero, label %trim_chk
trim_chk:
  %k64 = zext i32 %k to i64
  %kp = getelementptr i8, ptr %dst, i64 %k64
  %kb = load i8, ptr %kp, align 1
  %km = and i8 %kb, -64
  %is_cont = icmp eq i8 %km, -128
  br i1 %is_cont, label %trim_cont, label %trim_lead
trim_cont:
  %k1 = sub i32 %k, 1
  br label %trim_loop
trim_lead:
  %rem = sub i32 %max, %k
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
  %exp = select i1 %is_1, i32 1, i32 %e1
  %incomp = icmp slt i32 %rem, %exp
  %n_trim = select i1 %incomp, i32 %k, i32 %max
  br label %store_nul
trim_zero:
  br label %store_nul
store_nul:
  %n_fin = phi i32 [ %i, %cp_load ], [ %max, %chk_trunc ], [ %n_trim, %trim_lead ], [ 0, %trim_zero ]
  %nf64 = zext i32 %n_fin to i64
  %np = getelementptr i8, ptr %dst, i64 %nf64
  store i8 0, ptr %np, align 1
  ret i32 %n_fin
ret0:
  ret i32 0
}

define internal ptr @safe_variant_string(ptr %s) minsize optsize nounwind {
entry:
  %ok = icmp ne ptr %s, null
  br i1 %ok, label %chk_utf8, label %fallback
chk_utf8:
  %valid = call i32 @g_utf8_validate(ptr %s, i64 -1, ptr null)
  %is_v = icmp ne i32 %valid, 0
  br i1 %is_v, label %mk_str, label %fallback
mk_str:
  %v = call ptr @g_variant_new_string(ptr %s)
  %v_ok = icmp ne ptr %v, null
  br i1 %v_ok, label %ret_v, label %fallback
ret_v:
  ret ptr %v
fallback:
  %ve = call ptr @g_variant_new_string(ptr @s_empty)
  ret ptr %ve
}

; Copies a D-Bus object path only if non-empty, fits without truncation (< cap),
; and passes g_variant_is_object_path. Clears dst and returns 0 on failure.
define internal i32 @copy_obj_path_checked(ptr %dst, i32 %cap, ptr %src) minsize optsize nounwind {
entry:
  store i8 0, ptr %dst, align 1
  %has_s = icmp ne ptr %src, null
  br i1 %has_s, label %chk_len, label %ret0
chk_len:
  %len = call i32 @lml_str_len(ptr %src)
  %pos = icmp sgt i32 %len, 0
  %fits = icmp slt i32 %len, %cap
  %ok_l = and i1 %pos, %fits
  br i1 %ok_l, label %chk_op, label %ret0
chk_op:
  %valid = call i32 @g_variant_is_object_path(ptr %src)
  %is_v = icmp ne i32 %valid, 0
  br i1 %is_v, label %do_cp, label %ret0
do_cp:
  %cp = call i32 @lml_str_copy(ptr %dst, i32 %cap, ptr %src)
  ret i32 1
ret0:
  ret i32 0
}

define internal void @dict_str(ptr %builder, ptr %k, ptr %v) minsize optsize nounwind {
entry:
  %vk = call ptr @safe_variant_string(ptr %k)
  %vs = call ptr @safe_variant_string(ptr %v)
  %vv = call ptr @g_variant_new_variant(ptr %vs)
  %de = call ptr @g_variant_new_dict_entry(ptr %vk, ptr %vv)
  call void @g_variant_builder_add_value(ptr %builder, ptr %de)
  ret void
}

define internal void @dict_u32(ptr %builder, ptr %k, i32 %v) minsize optsize nounwind {
entry:
  %vk = call ptr @g_variant_new_string(ptr %k)
  %vu = call ptr @g_variant_new_uint32(i32 %v)
  %vv = call ptr @g_variant_new_variant(ptr %vu)
  %de = call ptr @g_variant_new_dict_entry(ptr %vk, ptr %vv)
  call void @g_variant_builder_add_value(ptr %builder, ptr %de)
  ret void
}

; Formats a unique monotonic D-Bus portal token "<prefix><seq>" into out_buf[0..cap-1].
define internal void @make_portal_token(ptr %pfx, ptr %out_buf, i32 %cap) minsize optsize nounwind {
entry:
  %digs = alloca [16 x i8], align 1
  %s0 = atomicrmw add ptr @g_tok_seq, i32 1 monotonic, align 4
  %seq = add i32 %s0, 1
  %pos0 = call i32 @lml_str_copy(ptr %out_buf, i32 %cap, ptr %pfx)
  br label %div_loop
div_loop:
  %v = phi i32 [ %seq, %entry ], [ %q, %div_loop ]
  %nd = phi i32 [ 0, %entry ], [ %nd1, %div_loop ]
  %rem = urem i32 %v, 10
  %q = udiv i32 %v, 10
  %ch32 = add i32 %rem, 48
  %ch = trunc i32 %ch32 to i8
  %nd64 = zext i32 %nd to i64
  %dp = getelementptr [16 x i8], ptr %digs, i64 0, i64 %nd64
  store i8 %ch, ptr %dp, align 1
  %nd1 = add i32 %nd, 1
  %more = icmp ne i32 %q, 0
  br i1 %more, label %div_loop, label %copy_init
copy_init:
  %lim = sub i32 %cap, 1
  br label %copy_loop
copy_loop:
  %k = phi i32 [ %nd1, %copy_init ], [ %k1, %copy_step ]
  %pos = phi i32 [ %pos0, %copy_init ], [ %pos1, %copy_step ]
  %has_k = icmp sgt i32 %k, 0
  %has_room = icmp slt i32 %pos, %lim
  %go = and i1 %has_k, %has_room
  br i1 %go, label %copy_step, label %finish
copy_step:
  %k1 = sub i32 %k, 1
  %k64 = zext i32 %k1 to i64
  %sp = getelementptr [16 x i8], ptr %digs, i64 0, i64 %k64
  %dc = load i8, ptr %sp, align 1
  %p64 = zext i32 %pos to i64
  %op = getelementptr i8, ptr %out_buf, i64 %p64
  store i8 %dc, ptr %op, align 1
  %pos1 = add i32 %pos, 1
  br label %copy_loop
finish:
  %pf64 = zext i32 %pos to i64
  %np = getelementptr i8, ptr %out_buf, i64 %pf64
  store i8 0, ptr %np, align 1
  ret void
}

define internal void @close_portal_session(ptr %conn, ptr %sess_buf) minsize optsize nounwind {
entry:
  %s0 = load i8, ptr %sess_buf, align 1
  %has = icmp ne i8 %s0, 0
  %hc = icmp ne ptr %conn, null
  %can = and i1 %has, %hc
  br i1 %can, label %chk_op, label %clr
chk_op:
  %valid = call i32 @g_variant_is_object_path(ptr %sess_buf)
  %is_v = icmp ne i32 %valid, 0
  br i1 %is_v, label %do_close, label %clr
do_close:
  %rep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_portal_bus, ptr %sess_buf, ptr @s_portal_sess, ptr @s_m_close, ptr null, ptr @vt_unit, i32 0, i32 1000, ptr null, ptr null)
  %hr = icmp ne ptr %rep, null
  br i1 %hr, label %unref_r, label %clr
unref_r:
  call void @g_variant_unref(ptr %rep)
  br label %clr
clr:
  store i8 0, ptr %sess_buf, align 1
  ret void
}

define internal void @gs_cleanup(ptr %conn) minsize optsize nounwind {
entry:
  call void @gs_cancel_fire_timer()
  call void @close_portal_session(ptr %conn, ptr @g_gs_sess)
  store i8 0, ptr @g_gs_cs_req, align 1
  %hc = icmp ne ptr %conn, null
  br i1 %hc, label %unsub_a, label %zero_subs
unsub_a:
  %a = load i32, ptr @g_gs_act_sub, align 4
  %ha = icmp ne i32 %a, 0
  br i1 %ha, label %ua, label %unsub_da
ua:
  call void @g_dbus_connection_signal_unsubscribe(ptr %conn, i32 %a)
  br label %unsub_da
unsub_da:
  %da = load i32, ptr @g_gs_deact_sub, align 4
  %hda = icmp ne i32 %da, 0
  br i1 %hda, label %uda, label %unsub_r
uda:
  call void @g_dbus_connection_signal_unsubscribe(ptr %conn, i32 %da)
  br label %unsub_r
unsub_r:
  %r = load i32, ptr @g_gs_req_sub, align 4
  %hr = icmp ne i32 %r, 0
  br i1 %hr, label %ur, label %zero_subs
ur:
  call void @g_dbus_connection_signal_unsubscribe(ptr %conn, i32 %r)
  br label %zero_subs
zero_subs:
  store i32 0, ptr @g_gs_act_sub, align 4
  store i32 0, ptr @g_gs_deact_sub, align 4
  store i32 0, ptr @g_gs_req_sub, align 4
  ret void
}

define internal void @rd_cleanup(ptr %conn) minsize optsize nounwind {
entry:
  store i32 0, ptr @g_rd_ready, align 4
  call void @close_portal_session(ptr %conn, ptr @g_rd_sess)
  store i8 0, ptr @g_rd_cs_req, align 1
  store i8 0, ptr @g_rd_sd_req, align 1
  store i8 0, ptr @g_rd_st_req, align 1
  %hc = icmp ne ptr %conn, null
  br i1 %hc, label %unsub_rr, label %zero_subs
unsub_rr:
  %rr = load i32, ptr @g_rd_req_sub, align 4
  %hrr = icmp ne i32 %rr, 0
  br i1 %hrr, label %urr, label %unsub_rc
urr:
  call void @g_dbus_connection_signal_unsubscribe(ptr %conn, i32 %rr)
  br label %unsub_rc
unsub_rc:
  %rc = load i32, ptr @g_rd_cls_sub, align 4
  %hrc = icmp ne i32 %rc, 0
  br i1 %hrc, label %urc, label %zero_subs
urc:
  call void @g_dbus_connection_signal_unsubscribe(ptr %conn, i32 %rc)
  br label %zero_subs
zero_subs:
  store i32 0, ptr @g_rd_req_sub, align 4
  store i32 0, ptr @g_rd_cls_sub, align 4
  ret void
}

; ============================================================================
; Settings Portal (color-scheme)
; ============================================================================

define internal i32 @unwrap_color_scheme(ptr %v_in) minsize optsize nounwind {
entry:
  %in_ok = icmp ne ptr %v_in, null
  br i1 %in_ok, label %loop, label %ret0_null
ret0_null:
  ret i32 0
loop:
  %cur = phi ptr [ %v_in, %entry ], [ %inner, %unwrap ], [ %inner, %unref_prev ]
  %owned = phi i32 [ 0, %entry ], [ 1, %unwrap ], [ 1, %unref_prev ]
  %depth = phi i32 [ 0, %entry ], [ %d1, %unwrap ], [ %d1, %unref_prev ]
  %d_ok = icmp slt i32 %depth, 8
  br i1 %d_ok, label %chk_v, label %fin_zero
chk_v:
  %is_v = call i32 @g_variant_is_of_type(ptr %cur, ptr @vt_v)
  %vb = icmp ne i32 %is_v, 0
  br i1 %vb, label %unwrap, label %chk_u
unwrap:
  %inner = call ptr @g_variant_get_variant(ptr %cur)
  %d1 = add i32 %depth, 1
  %was_own = icmp ne i32 %owned, 0
  br i1 %was_own, label %unref_prev, label %loop
unref_prev:
  call void @g_variant_unref(ptr %cur)
  br label %loop
chk_u:
  %is_u = call i32 @g_variant_is_of_type(ptr %cur, ptr @vt_u)
  %ub = icmp ne i32 %is_u, 0
  br i1 %ub, label %read_u, label %fin_zero
read_u:
  %val = call i32 @g_variant_get_uint32(ptr %cur)
  %dark = icmp eq i32 %val, 1
  %res_d = zext i1 %dark to i32
  br label %fin
fin_zero:
  br label %fin
fin:
  %res = phi i32 [ %res_d, %read_u ], [ 0, %fin_zero ]
  %own_end = icmp ne i32 %owned, 0
  br i1 %own_end, label %unref_end, label %ret_res
unref_end:
  call void @g_variant_unref(ptr %cur)
  br label %ret_res
ret_res:
  ret i32 %res
}

define dso_local i32 @lml_portal_color_scheme_dark() minsize optsize nounwind {
entry:
  %args = alloca [2 x ptr], align 8
  %conn = call ptr @ensure_conn()
  %cok = icmp ne ptr %conn, null
  br i1 %cok, label %call_p, label %ret0
call_p:
  %v1 = call ptr @g_variant_new_string(ptr @s_ns_appear)
  %v2 = call ptr @g_variant_new_string(ptr @s_k_scheme)
  %a0 = getelementptr [2 x ptr], ptr %args, i64 0, i64 0
  %a1 = getelementptr [2 x ptr], ptr %args, i64 0, i64 1
  store ptr %v1, ptr %a0, align 8
  store ptr %v2, ptr %a1, align 8
  %tup = call ptr @g_variant_new_tuple(ptr %args, i64 2)
  %rep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_portal_bus, ptr @s_portal_path, ptr @s_portal_set, ptr @s_m_readone, ptr %tup, ptr @vt_tup_v, i32 0, i32 1500, ptr null, ptr null)
  %rok = icmp ne ptr %rep, null
  br i1 %rok, label %parse, label %try_read
try_read:
  %v1b = call ptr @g_variant_new_string(ptr @s_ns_appear)
  %v2b = call ptr @g_variant_new_string(ptr @s_k_scheme)
  store ptr %v1b, ptr %a0, align 8
  store ptr %v2b, ptr %a1, align 8
  %tup2 = call ptr @g_variant_new_tuple(ptr %args, i64 2)
  %rep2 = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_portal_bus, ptr @s_portal_path, ptr @s_portal_set, ptr @s_m_read, ptr %tup2, ptr @vt_tup_v, i32 0, i32 1500, ptr null, ptr null)
  %r2ok = icmp ne ptr %rep2, null
  br i1 %r2ok, label %parse, label %ret0
parse:
  %r = phi ptr [ %rep, %call_p ], [ %rep2, %try_read ]
  %r_ty = call i32 @g_variant_is_of_type(ptr %r, ptr @vt_tup_v)
  %r_ok = icmp ne i32 %r_ty, 0
  br i1 %r_ok, label %parse_ok, label %unref_bad
parse_ok:
  %c0 = call ptr @g_variant_get_child_value(ptr %r, i64 0)
  %dark = call i32 @unwrap_color_scheme(ptr %c0)
  call void @g_variant_unref(ptr %c0)
  call void @g_variant_unref(ptr %r)
  ret i32 %dark
unref_bad:
  call void @g_variant_unref(ptr %r)
  br label %ret0
ret0:
  ret i32 0
}

define internal i32 @chan_d_to_u8(double %d, ptr captures(none) %out_ok) minsize optsize nounwind {
entry:
  %ge0 = fcmp oge double %d, 0.0
  %le1 = fcmp ole double %d, 1.0
  %ok = and i1 %ge0, %le1
  br i1 %ok, label %conv, label %bad
conv:
  store i32 1, ptr %out_ok, align 4
  %s0 = fmul double %d, 2.550000e+02
  %s1 = fadd double %s0, 5.000000e-01
  %vi = fptosi double %s1 to i32
  %lt0 = icmp slt i32 %vi, 0
  %v0 = select i1 %lt0, i32 0, i32 %vi
  %gt255 = icmp sgt i32 %v0, 255
  %v1 = select i1 %gt255, i32 255, i32 %v0
  ret i32 %v1
bad:
  store i32 0, ptr %out_ok, align 4
  ret i32 0
}

define internal i32 @unwrap_accent_rgb(ptr %v_in, ptr captures(none) %out_rgb) minsize optsize nounwind {
entry:
  %ok_r = alloca i32, align 4
  %ok_g = alloca i32, align 4
  %ok_b = alloca i32, align 4
  %in_ok = icmp ne ptr %v_in, null
  br i1 %in_ok, label %loop, label %ret0_null
ret0_null:
  ret i32 0
loop:
  %cur = phi ptr [ %v_in, %entry ], [ %inner, %unwrap ], [ %inner, %unref_prev ]
  %owned = phi i32 [ 0, %entry ], [ 1, %unwrap ], [ 1, %unref_prev ]
  %depth = phi i32 [ 0, %entry ], [ %d1, %unwrap ], [ %d1, %unref_prev ]
  %d_ok = icmp slt i32 %depth, 8
  br i1 %d_ok, label %chk_v, label %fin_fail
chk_v:
  %is_v = call i32 @g_variant_is_of_type(ptr %cur, ptr @vt_v)
  %vb = icmp ne i32 %is_v, 0
  br i1 %vb, label %unwrap, label %chk_t
unwrap:
  %inner = call ptr @g_variant_get_variant(ptr %cur)
  %d1 = add i32 %depth, 1
  %was_own = icmp ne i32 %owned, 0
  br i1 %was_own, label %unref_prev, label %loop
unref_prev:
  call void @g_variant_unref(ptr %cur)
  br label %loop
chk_t:
  %is_t = call i32 @g_variant_is_of_type(ptr %cur, ptr @vt_ddd)
  %tb = icmp ne i32 %is_t, 0
  br i1 %tb, label %read_t, label %fin_fail
read_t:
  %c0 = call ptr @g_variant_get_child_value(ptr %cur, i64 0)
  %c1 = call ptr @g_variant_get_child_value(ptr %cur, i64 1)
  %c2 = call ptr @g_variant_get_child_value(ptr %cur, i64 2)
  %dr = call double @g_variant_get_double(ptr %c0)
  %dg = call double @g_variant_get_double(ptr %c1)
  %db = call double @g_variant_get_double(ptr %c2)
  call void @g_variant_unref(ptr %c0)
  call void @g_variant_unref(ptr %c1)
  call void @g_variant_unref(ptr %c2)
  %rv = call i32 @chan_d_to_u8(double %dr, ptr %ok_r)
  %gv = call i32 @chan_d_to_u8(double %dg, ptr %ok_g)
  %bv = call i32 @chan_d_to_u8(double %db, ptr %ok_b)
  %or1 = load i32, ptr %ok_r, align 4
  %og1 = load i32, ptr %ok_g, align 4
  %ob1 = load i32, ptr %ok_b, align 4
  %o12 = and i32 %or1, %og1
  %o123 = and i32 %o12, %ob1
  %valid = icmp ne i32 %o123, 0
  br i1 %valid, label %store_rgb, label %fin_fail
store_rgb:
  %rs = shl i32 %rv, 16
  %gs = shl i32 %gv, 8
  %rg = or i32 %rs, %gs
  %rgb = or i32 %rg, %bv
  store i32 %rgb, ptr %out_rgb, align 4
  br label %fin
fin_fail:
  br label %fin
fin:
  %res = phi i32 [ 1, %store_rgb ], [ 0, %fin_fail ]
  %own_end = icmp ne i32 %owned, 0
  br i1 %own_end, label %unref_end, label %ret_res
unref_end:
  call void @g_variant_unref(ptr %cur)
  br label %ret_res
ret_res:
  ret i32 %res
}

define dso_local i32 @lml_portal_accent_color_rgb(i32 %dark_mode) minsize optsize nounwind {
entry:
  %args = alloca [2 x ptr], align 8
  %rgb = alloca i32, align 4
  %is_d = icmp ne i32 %dark_mode, 0
  %def_rgb = select i1 %is_d, i32 5030655, i32 26560 ; #4CC2FF dark / #0067C0 light
  %conn = call ptr @ensure_conn()
  %cok = icmp ne ptr %conn, null
  br i1 %cok, label %call_p, label %ret_def
call_p:
  %v1 = call ptr @g_variant_new_string(ptr @s_ns_appear)
  %v2 = call ptr @g_variant_new_string(ptr @s_k_accent)
  %a0 = getelementptr [2 x ptr], ptr %args, i64 0, i64 0
  %a1 = getelementptr [2 x ptr], ptr %args, i64 0, i64 1
  store ptr %v1, ptr %a0, align 8
  store ptr %v2, ptr %a1, align 8
  %tup = call ptr @g_variant_new_tuple(ptr %args, i64 2)
  %rep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_portal_bus, ptr @s_portal_path, ptr @s_portal_set, ptr @s_m_readone, ptr %tup, ptr @vt_tup_v, i32 0, i32 1500, ptr null, ptr null)
  %rok = icmp ne ptr %rep, null
  br i1 %rok, label %parse, label %try_read
try_read:
  %v1b = call ptr @g_variant_new_string(ptr @s_ns_appear)
  %v2b = call ptr @g_variant_new_string(ptr @s_k_accent)
  store ptr %v1b, ptr %a0, align 8
  store ptr %v2b, ptr %a1, align 8
  %tup2 = call ptr @g_variant_new_tuple(ptr %args, i64 2)
  %rep2 = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_portal_bus, ptr @s_portal_path, ptr @s_portal_set, ptr @s_m_read, ptr %tup2, ptr @vt_tup_v, i32 0, i32 1500, ptr null, ptr null)
  %r2ok = icmp ne ptr %rep2, null
  br i1 %r2ok, label %parse, label %ret_def
parse:
  %r = phi ptr [ %rep, %call_p ], [ %rep2, %try_read ]
  %r_ty = call i32 @g_variant_is_of_type(ptr %r, ptr @vt_tup_v)
  %r_ok = icmp ne i32 %r_ty, 0
  br i1 %r_ok, label %parse_ok, label %unref_bad
parse_ok:
  %c0 = call ptr @g_variant_get_child_value(ptr %r, i64 0)
  store i32 %def_rgb, ptr %rgb, align 4
  %ok_u = call i32 @unwrap_accent_rgb(ptr %c0, ptr %rgb)
  call void @g_variant_unref(ptr %c0)
  call void @g_variant_unref(ptr %r)
  %got = icmp ne i32 %ok_u, 0
  %rv = load i32, ptr %rgb, align 4
  %out = select i1 %got, i32 %rv, i32 %def_rgb
  ret i32 %out
unref_bad:
  call void @g_variant_unref(ptr %r)
  br label %ret_def
ret_def:
  ret i32 %def_rgb
}

define internal void @on_setting_changed(ptr %conn, ptr %sender, ptr %path, ptr %iface, ptr %sig, ptr %params, ptr %ud) minsize optsize nounwind {
entry:
  %rgb = alloca i32, align 4
  %has_p = icmp ne ptr %params, null
  br i1 %has_p, label %chk_ty, label %done
chk_ty:
  %is_t = call i32 @g_variant_is_of_type(ptr %params, ptr @vt_sig_setchg)
  %t_ok = icmp ne i32 %is_t, 0
  br i1 %t_ok, label %unpack, label %done
unpack:
  %c0 = call ptr @g_variant_get_child_value(ptr %params, i64 0)
  %c1 = call ptr @g_variant_get_child_value(ptr %params, i64 1)
  %ns = call ptr @g_variant_get_string(ptr %c0, ptr null)
  %key = call ptr @g_variant_get_string(ptr %c1, ptr null)
  %m_ns = call i32 @lml_str_eq(ptr %ns, ptr @s_ns_appear)
  %m_sc = call i32 @lml_str_eq(ptr %key, ptr @s_k_scheme)
  %m_ac = call i32 @lml_str_eq(ptr %key, ptr @s_k_accent)
  call void @g_variant_unref(ptr %c0)
  call void @g_variant_unref(ptr %c1)
  %is_ns = icmp ne i32 %m_ns, 0
  br i1 %is_ns, label %chk_sc, label %done
chk_sc:
  %is_sc = icmp ne i32 %m_sc, 0
  br i1 %is_sc, label %fire_sc, label %chk_ac
fire_sc:
  %c2 = call ptr @g_variant_get_child_value(ptr %params, i64 2)
  %dark = call i32 @unwrap_color_scheme(ptr %c2)
  call void @g_variant_unref(ptr %c2)
  %cb = load ptr, ptr @g_theme_cb, align 8
  %hcb = icmp ne ptr %cb, null
  br i1 %hcb, label %call_cb, label %done
call_cb:
  %u = load ptr, ptr @g_theme_ud, align 8
  call void %cb(i32 %dark, ptr %u)
  br label %done
chk_ac:
  %is_ac = icmp ne i32 %m_ac, 0
  br i1 %is_ac, label %fire_ac, label %done
fire_ac:
  %c2a = call ptr @g_variant_get_child_value(ptr %params, i64 2)
  store i32 0, ptr %rgb, align 4
  %ok_ac = call i32 @unwrap_accent_rgb(ptr %c2a, ptr %rgb)
  call void @g_variant_unref(ptr %c2a)
  %acb = load ptr, ptr @g_accent_cb, align 8
  %h1 = icmp ne i32 %ok_ac, 0
  %h2 = icmp ne ptr %acb, null
  %do_ac = and i1 %h1, %h2
  br i1 %do_ac, label %call_acb, label %done
call_acb:
  %rv = load i32, ptr %rgb, align 4
  %au = load ptr, ptr @g_accent_ud, align 8
  call void %acb(i32 %rv, ptr %au)
  br label %done
done:
  ret void
}

define internal void @ensure_settings_sub() minsize optsize nounwind {
entry:
  %conn = call ptr @ensure_conn()
  %cok = icmp ne ptr %conn, null
  br i1 %cok, label %chk_old, label %done
chk_old:
  %old = load i32, ptr @g_theme_sub, align 4
  %has_o = icmp ne i32 %old, 0
  br i1 %has_o, label %done, label %sub
sub:
  %sid = call i32 @g_dbus_connection_signal_subscribe(ptr %conn, ptr @s_portal_bus, ptr @s_portal_set, ptr @s_sig_setchg, ptr @s_portal_path, ptr null, i32 0, ptr @on_setting_changed, ptr null, ptr null)
  store i32 %sid, ptr @g_theme_sub, align 4
  br label %done
done:
  ret void
}

define dso_local void @lml_portal_watch_color_scheme(ptr %on_dark_cb, ptr %userdata) minsize optsize nounwind {
entry:
  store ptr %on_dark_cb, ptr @g_theme_cb, align 8
  store ptr %userdata, ptr @g_theme_ud, align 8
  call void @ensure_settings_sub()
  ret void
}

define dso_local void @lml_portal_watch_accent_color(ptr %on_accent_cb, ptr %userdata) minsize optsize nounwind {
entry:
  store ptr %on_accent_cb, ptr @g_accent_cb, align 8
  store ptr %userdata, ptr @g_accent_ud, align 8
  call void @ensure_settings_sub()
  ret void
}

; ============================================================================
; GlobalShortcuts Portal
; ============================================================================

define internal i32 @on_gs_fire_timer(ptr %ud) minsize optsize nounwind {
entry:
  store i32 0, ptr @g_gs_fire_tm, align 4
  %cb = load ptr, ptr @g_gs_cb, align 8
  %ok = icmp ne ptr %cb, null
  br i1 %ok, label %fire, label %done
fire:
  %u = load ptr, ptr @g_gs_ud, align 8
  call void %cb(ptr %u)
  br label %done
done:
  ret i32 0
}

define internal void @gs_cancel_fire_timer() minsize optsize nounwind {
entry:
  %t = load i32, ptr @g_gs_fire_tm, align 4
  %has = icmp ne i32 %t, 0
  br i1 %has, label %rm, label %done
rm:
  store i32 0, ptr @g_gs_fire_tm, align 4
  %r = call i32 @g_source_remove(i32 %t)
  br label %done
done:
  ret void
}

define internal void @on_gs_activated(ptr %conn, ptr %sender, ptr %path, ptr %iface, ptr %sig, ptr %params, ptr %ud) minsize optsize nounwind {
entry:
  %has_p = icmp ne ptr %params, null
  br i1 %has_p, label %chk_tup, label %done
chk_tup:
  %is_r = call i32 @g_variant_is_of_type(ptr %params, ptr @vt_r)
  %r_ok = icmp ne i32 %is_r, 0
  br i1 %r_ok, label %chk_nc, label %done
chk_nc:
  %nc = call i64 @g_variant_n_children(ptr %params)
  %has2 = icmp uge i64 %nc, 2
  br i1 %has2, label %chk_c1, label %done
chk_c1:
  %c1 = call ptr @g_variant_get_child_value(ptr %params, i64 1)
  %is_s = call i32 @g_variant_is_of_type(ptr %c1, ptr @vt_s)
  %s_ok = icmp ne i32 %is_s, 0
  br i1 %s_ok, label %cmp_id, label %unref_done
cmp_id:
  %sid = call ptr @g_variant_get_string(ptr %c1, ptr null)
  %eq = call i32 @lml_str_eq(ptr %sid, ptr @g_gs_id)
  call void @g_variant_unref(ptr %c1)
  %match = icmp ne i32 %eq, 0
  br i1 %match, label %sched, label %done
unref_done:
  call void @g_variant_unref(ptr %c1)
  br label %done
sched:
  call void @gs_cancel_fire_timer()
  %tid = call i32 @g_timeout_add(i32 300, ptr @on_gs_fire_timer, ptr null)
  store i32 %tid, ptr @g_gs_fire_tm, align 4
  br label %done
done:
  ret void
}

define internal void @on_gs_deactivated(ptr %conn, ptr %sender, ptr %path, ptr %iface, ptr %sig, ptr %params, ptr %ud) minsize optsize nounwind {
entry:
  %has_p = icmp ne ptr %params, null
  br i1 %has_p, label %chk_tup, label %done
chk_tup:
  %is_r = call i32 @g_variant_is_of_type(ptr %params, ptr @vt_r)
  %r_ok = icmp ne i32 %is_r, 0
  br i1 %r_ok, label %chk_nc, label %done
chk_nc:
  %nc = call i64 @g_variant_n_children(ptr %params)
  %has2 = icmp uge i64 %nc, 2
  br i1 %has2, label %chk_c1, label %done
chk_c1:
  %c1 = call ptr @g_variant_get_child_value(ptr %params, i64 1)
  %is_s = call i32 @g_variant_is_of_type(ptr %c1, ptr @vt_s)
  %s_ok = icmp ne i32 %is_s, 0
  br i1 %s_ok, label %cmp_id, label %unref_done
cmp_id:
  %sid = call ptr @g_variant_get_string(ptr %c1, ptr null)
  %eq = call i32 @lml_str_eq(ptr %sid, ptr @g_gs_id)
  call void @g_variant_unref(ptr %c1)
  %match = icmp ne i32 %eq, 0
  br i1 %match, label %chk_pend, label %done
unref_done:
  call void @g_variant_unref(ptr %c1)
  br label %done
chk_pend:
  %t = load i32, ptr @g_gs_fire_tm, align 4
  %pend = icmp ne i32 %t, 0
  br i1 %pend, label %accel, label %done
accel:
  call void @gs_cancel_fire_timer()
  %tid = call i32 @g_timeout_add(i32 30, ptr @on_gs_fire_timer, ptr null)
  store i32 %tid, ptr @g_gs_fire_tm, align 4
  br label %done
done:
  ret void
}

define internal void @gs_call_bind(ptr %conn) minsize optsize nounwind {
entry:
  %b_sopts = alloca [128 x i8], align 8
  %b_sarr = alloca [128 x i8], align 8
  %b_opts = alloca [128 x i8], align 8
  %s_tup = alloca [2 x ptr], align 8
  %args = alloca [4 x ptr], align 8
  %tok_bs = alloca [32 x i8], align 1

  %op_ok = call i32 @g_variant_is_object_path(ptr @g_gs_sess)
  %is_op = icmp ne i32 %op_ok, 0
  br i1 %is_op, label %build, label %done
build:
  call void @g_variant_builder_init(ptr %b_sopts, ptr @vt_asv)
  call void @dict_str(ptr %b_sopts, ptr @s_k_desc, ptr @g_gs_desc)
  %t0 = load i8, ptr @g_gs_trig, align 1
  %has_t = icmp ne i8 %t0, 0
  br i1 %has_t, label %add_trig, label %end_sopts
add_trig:
  call void @dict_str(ptr %b_sopts, ptr @s_k_ptrig, ptr @g_gs_trig)
  br label %end_sopts
end_sopts:
  %v_sopts = call ptr @g_variant_builder_end(ptr %b_sopts)
  %v_sid = call ptr @safe_variant_string(ptr @g_gs_id)
  %st0 = getelementptr [2 x ptr], ptr %s_tup, i64 0, i64 0
  %st1 = getelementptr [2 x ptr], ptr %s_tup, i64 0, i64 1
  store ptr %v_sid, ptr %st0, align 8
  store ptr %v_sopts, ptr %st1, align 8
  %v_se = call ptr @g_variant_new_tuple(ptr %s_tup, i64 2)

  call void @g_variant_builder_init(ptr %b_sarr, ptr @vt_gs_arr)
  call void @g_variant_builder_add_value(ptr %b_sarr, ptr %v_se)
  %v_sarr = call ptr @g_variant_builder_end(ptr %b_sarr)

  call void @make_portal_token(ptr @s_pfx_gs_bs, ptr %tok_bs, i32 32)
  call void @g_variant_builder_init(ptr %b_opts, ptr @vt_asv)
  call void @dict_str(ptr %b_opts, ptr @s_k_htok, ptr %tok_bs)
  %v_opts = call ptr @g_variant_builder_end(ptr %b_opts)

  %v_sess = call ptr @g_variant_new_object_path(ptr @g_gs_sess)
  %v_pwin = call ptr @g_variant_new_string(ptr @s_empty)
  %a0 = getelementptr [4 x ptr], ptr %args, i64 0, i64 0
  %a1 = getelementptr [4 x ptr], ptr %args, i64 0, i64 1
  %a2 = getelementptr [4 x ptr], ptr %args, i64 0, i64 2
  %a3 = getelementptr [4 x ptr], ptr %args, i64 0, i64 3
  store ptr %v_sess, ptr %a0, align 8
  store ptr %v_sarr, ptr %a1, align 8
  store ptr %v_pwin, ptr %a2, align 8
  store ptr %v_opts, ptr %a3, align 8
  %tup = call ptr @g_variant_new_tuple(ptr %args, i64 4)
  call void @g_dbus_connection_call(ptr %conn, ptr @s_portal_bus, ptr @s_portal_path, ptr @s_portal_gs, ptr @s_m_bshort, ptr %tup, ptr @vt_tup_o, i32 0, i32 10000, ptr null, ptr null, ptr null)
  br label %done
done:
  ret void
}

define internal void @on_gs_request_resp(ptr %conn, ptr %sender, ptr %path, ptr %iface, ptr %sig, ptr %params, ptr %ud) minsize optsize nounwind {
entry:
  %has_p = icmp ne ptr %params, null
  %has_path = icmp ne ptr %path, null
  %pre_ok = and i1 %has_p, %has_path
  br i1 %pre_ok, label %chk_ty, label %done
chk_ty:
  %is_t = call i32 @g_variant_is_of_type(ptr %params, ptr @vt_sig_resp)
  %t_ok = icmp ne i32 %is_t, 0
  br i1 %t_ok, label %unpack, label %done
unpack:
  %c0 = call ptr @g_variant_get_child_value(ptr %params, i64 0)
  %code = call i32 @g_variant_get_uint32(ptr %c0)
  call void @g_variant_unref(ptr %c0)
  %ok = icmp eq i32 %code, 0
  br i1 %ok, label %chk_cs, label %done
chk_cs:
  %is_cs = call i32 @lml_str_eq(ptr %path, ptr @g_gs_cs_req)
  %cs_b = icmp ne i32 %is_cs, 0
  br i1 %cs_b, label %handle_cs, label %done
handle_cs:
  store i8 0, ptr @g_gs_cs_req, align 1
  %res_cs = call ptr @g_variant_get_child_value(ptr %params, i64 1)
  %sh_v = call ptr @g_variant_lookup_value(ptr %res_cs, ptr @s_k_shnd, ptr @vt_s)
  call void @g_variant_unref(ptr %res_cs)
  %has_sh = icmp ne ptr %sh_v, null
  br i1 %has_sh, label %save_sess, label %done
save_sess:
  %sh_s = call ptr @g_variant_get_string(ptr %sh_v, ptr null)
  %cp_ok = call i32 @copy_obj_path_checked(ptr @g_gs_sess, i32 256, ptr %sh_s)
  call void @g_variant_unref(ptr %sh_v)
  %valid_s = icmp ne i32 %cp_ok, 0
  br i1 %valid_s, label %do_bind, label %done
do_bind:
  call void @gs_call_bind(ptr %conn)
  br label %done
done:
  ret void
}

define dso_local void @lml_portal_shortcuts_start(ptr %id_u8, ptr %desc_u8, ptr %trigger_u8, ptr %on_trigger_cb, ptr %userdata) minsize optsize nounwind {
entry:
  %b_opts = alloca [128 x i8], align 8
  %arg1 = alloca [1 x ptr], align 8
  %tok_cs = alloca [32 x i8], align 1
  %tok_ss = alloca [32 x i8], align 1
  %ok1 = icmp ne ptr %id_u8, null
  br i1 %ok1, label %setup, label %done
setup:
  %old_conn = load ptr, ptr @g_conn, align 8
  call void @gs_cleanup(ptr %old_conn)
  %c1 = call i32 @utf8_copy_safe(ptr @g_gs_id, i32 64, ptr %id_u8)
  %has_d = icmp ne ptr %desc_u8, null
  %use_d = select i1 %has_d, ptr %desc_u8, ptr %id_u8
  %c2 = call i32 @utf8_copy_safe(ptr @g_gs_desc, i32 128, ptr %use_d)
  %has_t = icmp ne ptr %trigger_u8, null
  %use_t = select i1 %has_t, ptr %trigger_u8, ptr @s_empty
  %c3 = call i32 @utf8_copy_safe(ptr @g_gs_trig, i32 64, ptr %use_t)
  store ptr %on_trigger_cb, ptr @g_gs_cb, align 8
  store ptr %userdata, ptr @g_gs_ud, align 8

  %conn = call ptr @ensure_conn()
  %cok = icmp ne ptr %conn, null
  br i1 %cok, label %sub, label %done
sub:
  %s1 = call i32 @g_dbus_connection_signal_subscribe(ptr %conn, ptr @s_portal_bus, ptr @s_portal_gs, ptr @s_sig_act, ptr @s_portal_path, ptr null, i32 0, ptr @on_gs_activated, ptr null, ptr null)
  store i32 %s1, ptr @g_gs_act_sub, align 4
  %s1b = call i32 @g_dbus_connection_signal_subscribe(ptr %conn, ptr @s_portal_bus, ptr @s_portal_gs, ptr @s_sig_deact, ptr @s_portal_path, ptr null, i32 0, ptr @on_gs_deactivated, ptr null, ptr null)
  store i32 %s1b, ptr @g_gs_deact_sub, align 4
  %s2 = call i32 @g_dbus_connection_signal_subscribe(ptr %conn, ptr @s_portal_bus, ptr @s_portal_req, ptr @s_sig_resp, ptr null, ptr null, i32 0, ptr @on_gs_request_resp, ptr null, ptr null)
  store i32 %s2, ptr @g_gs_req_sub, align 4

  call void @make_portal_token(ptr @s_pfx_gs_cs, ptr %tok_cs, i32 32)
  call void @make_portal_token(ptr @s_pfx_gs_ss, ptr %tok_ss, i32 32)
  call void @g_variant_builder_init(ptr %b_opts, ptr @vt_asv)
  call void @dict_str(ptr %b_opts, ptr @s_k_htok, ptr %tok_cs)
  call void @dict_str(ptr %b_opts, ptr @s_k_stok, ptr %tok_ss)
  %v_opts = call ptr @g_variant_builder_end(ptr %b_opts)
  %a0 = getelementptr [1 x ptr], ptr %arg1, i64 0, i64 0
  store ptr %v_opts, ptr %a0, align 8
  %tup = call ptr @g_variant_new_tuple(ptr %arg1, i64 1)
  %rep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_portal_bus, ptr @s_portal_path, ptr @s_portal_gs, ptr @s_m_csess, ptr %tup, ptr @vt_tup_o, i32 0, i32 3000, ptr null, ptr null)
  %rok = icmp ne ptr %rep, null
  br i1 %rok, label %chk_rep_ty, label %fail_cleanup
chk_rep_ty:
  %r_ty = call i32 @g_variant_is_of_type(ptr %rep, ptr @vt_tup_o)
  %r_tok = icmp ne i32 %r_ty, 0
  br i1 %r_tok, label %save_req, label %fail_unref
save_req:
  %r0 = call ptr @g_variant_get_child_value(ptr %rep, i64 0)
  %rs = call ptr @g_variant_get_string(ptr %r0, ptr null)
  %cp = call i32 @copy_obj_path_checked(ptr @g_gs_cs_req, i32 256, ptr %rs)
  call void @g_variant_unref(ptr %r0)
  call void @g_variant_unref(ptr %rep)
  %cp_ok = icmp ne i32 %cp, 0
  br i1 %cp_ok, label %done, label %fail_cleanup
fail_unref:
  call void @g_variant_unref(ptr %rep)
  br label %fail_cleanup
fail_cleanup:
  call void @gs_cleanup(ptr %conn)
  br label %done
done:
  ret void
}

; ============================================================================
; RemoteDesktop v2 Portal (Keyboard)
; ============================================================================

define internal void @on_rd_session_closed(ptr %conn, ptr %sender, ptr %path, ptr %iface, ptr %sig, ptr %params, ptr %ud) minsize optsize nounwind {
entry:
  store i32 0, ptr @g_rd_ready, align 4
  store i8 0, ptr @g_rd_sess, align 1
  ret void
}

define internal void @rd_begin_create_session(ptr %conn) minsize optsize nounwind {
entry:
  %b_opts = alloca [128 x i8], align 8
  %arg1 = alloca [1 x ptr], align 8
  %tok_cs = alloca [32 x i8], align 1
  %tok_ss = alloca [32 x i8], align 1
  call void @make_portal_token(ptr @s_pfx_rd_cs, ptr %tok_cs, i32 32)
  call void @make_portal_token(ptr @s_pfx_rd_ss, ptr %tok_ss, i32 32)
  call void @g_variant_builder_init(ptr %b_opts, ptr @vt_asv)
  call void @dict_str(ptr %b_opts, ptr @s_k_htok, ptr %tok_cs)
  call void @dict_str(ptr %b_opts, ptr @s_k_stok, ptr %tok_ss)
  %v_opts = call ptr @g_variant_builder_end(ptr %b_opts)
  %a0 = getelementptr [1 x ptr], ptr %arg1, i64 0, i64 0
  store ptr %v_opts, ptr %a0, align 8
  %tup = call ptr @g_variant_new_tuple(ptr %arg1, i64 1)
  %rep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_portal_bus, ptr @s_portal_path, ptr @s_portal_rd, ptr @s_m_csess, ptr %tup, ptr @vt_tup_o, i32 0, i32 3000, ptr null, ptr null)
  %rok = icmp ne ptr %rep, null
  br i1 %rok, label %chk_rep_ty, label %fail_cleanup
chk_rep_ty:
  %r_ty = call i32 @g_variant_is_of_type(ptr %rep, ptr @vt_tup_o)
  %r_tok = icmp ne i32 %r_ty, 0
  br i1 %r_tok, label %save_req, label %fail_unref
save_req:
  %r0 = call ptr @g_variant_get_child_value(ptr %rep, i64 0)
  %rs = call ptr @g_variant_get_string(ptr %r0, ptr null)
  %cp = call i32 @copy_obj_path_checked(ptr @g_rd_cs_req, i32 256, ptr %rs)
  call void @g_variant_unref(ptr %r0)
  call void @g_variant_unref(ptr %rep)
  %cp_ok = icmp ne i32 %cp, 0
  br i1 %cp_ok, label %done, label %fail_cleanup
fail_unref:
  call void @g_variant_unref(ptr %rep)
  br label %fail_cleanup
fail_cleanup:
  call void @rd_cleanup(ptr %conn)
  br label %done
done:
  ret void
}

define internal void @on_rd_request_resp(ptr %conn, ptr %sender, ptr %path, ptr %iface, ptr %sig, ptr %params, ptr %ud) minsize optsize nounwind {
entry:
  %b_opts = alloca [128 x i8], align 8
  %args2 = alloca [2 x ptr], align 8
  %args3 = alloca [3 x ptr], align 8
  %tok_sd = alloca [32 x i8], align 1
  %tok_st = alloca [32 x i8], align 1

  %has_p = icmp ne ptr %params, null
  %has_path = icmp ne ptr %path, null
  %pre_ok = and i1 %has_p, %has_path
  br i1 %pre_ok, label %chk_ty, label %done
chk_ty:
  %is_t = call i32 @g_variant_is_of_type(ptr %params, ptr @vt_sig_resp)
  %t_ok = icmp ne i32 %is_t, 0
  br i1 %t_ok, label %unpack, label %done
unpack:
  %c0 = call ptr @g_variant_get_child_value(ptr %params, i64 0)
  %code = call i32 @g_variant_get_uint32(ptr %c0)
  call void @g_variant_unref(ptr %c0)

  %is_cs = call i32 @lml_str_eq(ptr %path, ptr @g_rd_cs_req)
  %cs_b = icmp ne i32 %is_cs, 0
  br i1 %cs_b, label %handle_cs, label %chk_sd

handle_cs:
  store i8 0, ptr @g_rd_cs_req, align 1
  %ok_cs = icmp eq i32 %code, 0
  br i1 %ok_cs, label %cs_parse, label %done
cs_parse:
  %res_cs = call ptr @g_variant_get_child_value(ptr %params, i64 1)
  %sh_v = call ptr @g_variant_lookup_value(ptr %res_cs, ptr @s_k_shnd, ptr @vt_s)
  call void @g_variant_unref(ptr %res_cs)
  %has_sh = icmp ne ptr %sh_v, null
  br i1 %has_sh, label %cs_seldev, label %done
cs_seldev:
  %sh_s = call ptr @g_variant_get_string(ptr %sh_v, ptr null)
  %cp_sh = call i32 @copy_obj_path_checked(ptr @g_rd_sess, i32 256, ptr %sh_s)
  call void @g_variant_unref(ptr %sh_v)
  %sh_ok = icmp ne i32 %cp_sh, 0
  br i1 %sh_ok, label %chk_old_sub, label %done
chk_old_sub:
  %old_sub = load i32, ptr @g_rd_cls_sub, align 4
  %has_os = icmp ne i32 %old_sub, 0
  br i1 %has_os, label %unsub_old, label %sub_cls
unsub_old:
  call void @g_dbus_connection_signal_unsubscribe(ptr %conn, i32 %old_sub)
  br label %sub_cls
sub_cls:
  %csid = call i32 @g_dbus_connection_signal_subscribe(ptr %conn, ptr @s_portal_bus, ptr @s_portal_sess, ptr @s_sig_closed, ptr @g_rd_sess, ptr null, i32 0, ptr @on_rd_session_closed, ptr null, ptr null)
  store i32 %csid, ptr @g_rd_cls_sub, align 4

  %retried = load i32, ptr @g_rd_retried, align 4
  call void @make_portal_token(ptr @s_pfx_rd_sd, ptr %tok_sd, i32 32)
  call void @g_variant_builder_init(ptr %b_opts, ptr @vt_asv)
  call void @dict_str(ptr %b_opts, ptr @s_k_htok, ptr %tok_sd)
  call void @dict_u32(ptr %b_opts, ptr @s_k_types, i32 1) ; KEYBOARD
  call void @dict_u32(ptr %b_opts, ptr @s_k_pmode, i32 2) ; PERSIST_EXPLICITLY_REVOKED
  %t0 = load i8, ptr @g_rd_init_tok, align 1
  %has_tok = icmp ne i8 %t0, 0
  %not_ret = icmp eq i32 %retried, 0
  %do_tok = and i1 %has_tok, %not_ret
  br i1 %do_tok, label %add_tok, label %no_tok
add_tok:
  store i32 1, ptr @g_rd_tok_used, align 4
  call void @dict_str(ptr %b_opts, ptr @s_k_rtok, ptr @g_rd_init_tok)
  br label %call_sd
no_tok:
  store i32 0, ptr @g_rd_tok_used, align 4
  br label %call_sd
call_sd:
  %v_sdopts = call ptr @g_variant_builder_end(ptr %b_opts)
  %v_sess1 = call ptr @g_variant_new_object_path(ptr @g_rd_sess)
  %a20 = getelementptr [2 x ptr], ptr %args2, i64 0, i64 0
  %a21 = getelementptr [2 x ptr], ptr %args2, i64 0, i64 1
  store ptr %v_sess1, ptr %a20, align 8
  store ptr %v_sdopts, ptr %a21, align 8
  %tup_sd = call ptr @g_variant_new_tuple(ptr %args2, i64 2)
  %rep_sd = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_portal_bus, ptr @s_portal_path, ptr @s_portal_rd, ptr @s_m_seldev, ptr %tup_sd, ptr @vt_tup_o, i32 0, i32 3000, ptr null, ptr null)
  %rok_sd = icmp ne ptr %rep_sd, null
  br i1 %rok_sd, label %chk_sd_ty, label %rd_fail_clean
chk_sd_ty:
  %sd_ty = call i32 @g_variant_is_of_type(ptr %rep_sd, ptr @vt_tup_o)
  %sd_tok = icmp ne i32 %sd_ty, 0
  br i1 %sd_tok, label %save_sd, label %sd_unref_clean
save_sd:
  %sd0 = call ptr @g_variant_get_child_value(ptr %rep_sd, i64 0)
  %sds = call ptr @g_variant_get_string(ptr %sd0, ptr null)
  %cp_sd = call i32 @copy_obj_path_checked(ptr @g_rd_sd_req, i32 256, ptr %sds)
  call void @g_variant_unref(ptr %sd0)
  call void @g_variant_unref(ptr %rep_sd)
  %cp_sd_ok = icmp ne i32 %cp_sd, 0
  br i1 %cp_sd_ok, label %done, label %rd_fail_clean
sd_unref_clean:
  call void @g_variant_unref(ptr %rep_sd)
  br label %rd_fail_clean

chk_sd:
  %is_sd = call i32 @lml_str_eq(ptr %path, ptr @g_rd_sd_req)
  %sd_b = icmp ne i32 %is_sd, 0
  br i1 %sd_b, label %handle_sd, label %chk_st

handle_sd:
  store i8 0, ptr @g_rd_sd_req, align 1
  %ok_sd = icmp eq i32 %code, 0
  br i1 %ok_sd, label %chk_st_op, label %done
chk_st_op:
  %st_op = call i32 @g_variant_is_object_path(ptr @g_rd_sess)
  %st_op_ok = icmp ne i32 %st_op, 0
  br i1 %st_op_ok, label %call_start, label %done
call_start:
  call void @make_portal_token(ptr @s_pfx_rd_st, ptr %tok_st, i32 32)
  call void @g_variant_builder_init(ptr %b_opts, ptr @vt_asv)
  call void @dict_str(ptr %b_opts, ptr @s_k_htok, ptr %tok_st)
  %v_stopts = call ptr @g_variant_builder_end(ptr %b_opts)
  %v_sess2 = call ptr @g_variant_new_object_path(ptr @g_rd_sess)
  %v_pwin = call ptr @g_variant_new_string(ptr @s_empty)
  %a30 = getelementptr [3 x ptr], ptr %args3, i64 0, i64 0
  %a31 = getelementptr [3 x ptr], ptr %args3, i64 0, i64 1
  %a32 = getelementptr [3 x ptr], ptr %args3, i64 0, i64 2
  store ptr %v_sess2, ptr %a30, align 8
  store ptr %v_pwin, ptr %a31, align 8
  store ptr %v_stopts, ptr %a32, align 8
  %tup_st = call ptr @g_variant_new_tuple(ptr %args3, i64 3)
  %rep_st = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_portal_bus, ptr @s_portal_path, ptr @s_portal_rd, ptr @s_m_start, ptr %tup_st, ptr @vt_tup_o, i32 0, i32 5000, ptr null, ptr null)
  %rok_st = icmp ne ptr %rep_st, null
  br i1 %rok_st, label %chk_st_ty, label %rd_fail_clean
chk_st_ty:
  %st_ty = call i32 @g_variant_is_of_type(ptr %rep_st, ptr @vt_tup_o)
  %st_tok = icmp ne i32 %st_ty, 0
  br i1 %st_tok, label %save_st, label %st_unref_clean
save_st:
  %st0 = call ptr @g_variant_get_child_value(ptr %rep_st, i64 0)
  %sts = call ptr @g_variant_get_string(ptr %st0, ptr null)
  %cp_st = call i32 @copy_obj_path_checked(ptr @g_rd_st_req, i32 256, ptr %sts)
  call void @g_variant_unref(ptr %st0)
  call void @g_variant_unref(ptr %rep_st)
  %cp_st_ok = icmp ne i32 %cp_st, 0
  br i1 %cp_st_ok, label %done, label %rd_fail_clean
st_unref_clean:
  call void @g_variant_unref(ptr %rep_st)
  br label %rd_fail_clean
rd_fail_clean:
  call void @rd_cleanup(ptr %conn)
  br label %done

chk_st:
  %is_st = call i32 @lml_str_eq(ptr %path, ptr @g_rd_st_req)
  %st_b = icmp ne i32 %is_st, 0
  br i1 %st_b, label %handle_st, label %done

handle_st:
  store i8 0, ptr @g_rd_st_req, align 1
  %ok_st = icmp eq i32 %code, 0
  br i1 %ok_st, label %st_ok, label %st_fail
st_ok:
  %res_st = call ptr @g_variant_get_child_value(ptr %params, i64 1)
  %rt_v = call ptr @g_variant_lookup_value(ptr %res_st, ptr @s_k_rtok, ptr @vt_s)
  %has_rt = icmp ne ptr %rt_v, null
  br i1 %has_rt, label %emit_rt, label %chk_devs
emit_rt:
  %rt_s = call ptr @g_variant_get_string(ptr %rt_v, ptr null)
  %tcb = load ptr, ptr @g_rd_tok_cb, align 8
  %htcb = icmp ne ptr %tcb, null
  br i1 %htcb, label %call_tcb, label %unref_rt
call_tcb:
  %tud = load ptr, ptr @g_rd_tok_ud, align 8
  call void %tcb(ptr %rt_s, ptr %tud)
  br label %unref_rt
unref_rt:
  call void @g_variant_unref(ptr %rt_v)
  br label %chk_devs
chk_devs:
  %dv_v = call ptr @g_variant_lookup_value(ptr %res_st, ptr @s_k_devs, ptr @vt_u)
  call void @g_variant_unref(ptr %res_st)
  %has_dv = icmp ne ptr %dv_v, null
  br i1 %has_dv, label %chk_kbd, label %mark_rdy
chk_kbd:
  %dv = call i32 @g_variant_get_uint32(ptr %dv_v)
  call void @g_variant_unref(ptr %dv_v)
  %has_k = and i32 %dv, 1
  %k_ok = icmp ne i32 %has_k, 0
  br i1 %k_ok, label %mark_rdy, label %done
mark_rdy:
  store i32 1, ptr @g_rd_ready, align 4
  br label %done

st_fail:
  %used = load i32, ptr @g_rd_tok_used, align 4
  %ret3 = load i32, ptr @g_rd_retried, align 4
  %u_b = icmp ne i32 %used, 0
  %r_b = icmp eq i32 %ret3, 0
  %do_retry = and i1 %u_b, %r_b
  br i1 %do_retry, label %retry_fresh, label %done
retry_fresh:
  store i32 1, ptr @g_rd_retried, align 4
  store i8 0, ptr @g_rd_init_tok, align 1
  %tcb2 = load ptr, ptr @g_rd_tok_cb, align 8
  %htcb2 = icmp ne ptr %tcb2, null
  br i1 %htcb2, label %clear_cb, label %do_restart
clear_cb:
  %tud2 = load ptr, ptr @g_rd_tok_ud, align 8
  call void %tcb2(ptr null, ptr %tud2)
  br label %do_restart
do_restart:
  call void @close_portal_session(ptr %conn, ptr @g_rd_sess)
  call void @rd_begin_create_session(ptr %conn)
  br label %done
done:
  ret void
}

define dso_local void @lml_portal_rd_start(ptr %restore_token_opt, ptr %on_token_cb, ptr %userdata) minsize optsize nounwind {
entry:
  %old_conn = load ptr, ptr @g_conn, align 8
  call void @rd_cleanup(ptr %old_conn)
  store i32 0, ptr @g_rd_tok_used, align 4
  store i32 0, ptr @g_rd_retried, align 4
  store ptr %on_token_cb, ptr @g_rd_tok_cb, align 8
  store ptr %userdata, ptr @g_rd_tok_ud, align 8
  %has_t = icmp ne ptr %restore_token_opt, null
  br i1 %has_t, label %cp_tok, label %clr_tok
cp_tok:
  %c = call i32 @utf8_copy_safe(ptr @g_rd_init_tok, i32 256, ptr %restore_token_opt)
  br label %open_c
clr_tok:
  store i8 0, ptr @g_rd_init_tok, align 1
  br label %open_c
open_c:
  %conn = call ptr @ensure_conn()
  %cok = icmp ne ptr %conn, null
  br i1 %cok, label %sub, label %done
sub:
  %s = call i32 @g_dbus_connection_signal_subscribe(ptr %conn, ptr @s_portal_bus, ptr @s_portal_req, ptr @s_sig_resp, ptr null, ptr null, i32 0, ptr @on_rd_request_resp, ptr null, ptr null)
  store i32 %s, ptr @g_rd_req_sub, align 4
  call void @rd_begin_create_session(ptr %conn)
  br label %done
done:
  ret void
}

define dso_local i32 @lml_portal_rd_is_ready() minsize optsize nounwind memory(read) {
entry:
  %r = load i32, ptr @g_rd_ready, align 4
  ret i32 %r
}

define dso_local i32 @lml_portal_rd_send_key(i32 %keycode, i32 %state) minsize optsize nounwind {
entry:
  %b_opts = alloca [128 x i8], align 8
  %args = alloca [4 x ptr], align 8
  %rdy = load i32, ptr @g_rd_ready, align 4
  %ok_r = icmp ne i32 %rdy, 0
  br i1 %ok_r, label %chk_conn, label %ret0
chk_conn:
  %conn = load ptr, ptr @g_conn, align 8
  %hc = icmp ne ptr %conn, null
  %s0 = load i8, ptr @g_rd_sess, align 1
  %hs = icmp ne i8 %s0, 0
  %ok = and i1 %hc, %hs
  br i1 %ok, label %chk_op, label %ret0
chk_op:
  %op_ok = call i32 @g_variant_is_object_path(ptr @g_rd_sess)
  %is_op = icmp ne i32 %op_ok, 0
  br i1 %is_op, label %do_call, label %ret0
do_call:
  call void @g_variant_builder_init(ptr %b_opts, ptr @vt_asv)
  %v_opts = call ptr @g_variant_builder_end(ptr %b_opts)
  %v_sess = call ptr @g_variant_new_object_path(ptr @g_rd_sess)
  %v_kc = call ptr @g_variant_new_int32(i32 %keycode)
  %v_st = call ptr @g_variant_new_uint32(i32 %state)
  %a0 = getelementptr [4 x ptr], ptr %args, i64 0, i64 0
  %a1 = getelementptr [4 x ptr], ptr %args, i64 0, i64 1
  %a2 = getelementptr [4 x ptr], ptr %args, i64 0, i64 2
  %a3 = getelementptr [4 x ptr], ptr %args, i64 0, i64 3
  store ptr %v_sess, ptr %a0, align 8
  store ptr %v_opts, ptr %a1, align 8
  store ptr %v_kc, ptr %a2, align 8
  store ptr %v_st, ptr %a3, align 8
  %tup = call ptr @g_variant_new_tuple(ptr %args, i64 4)
  %rep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_portal_bus, ptr @s_portal_path, ptr @s_portal_rd, ptr @s_m_nkk, ptr %tup, ptr @vt_unit, i32 0, i32 1000, ptr null, ptr null)
  %hr = icmp ne ptr %rep, null
  br i1 %hr, label %ok_ret, label %ret0
ok_ret:
  call void @g_variant_unref(ptr %rep)
  ret i32 1
ret0:
  ret i32 0
}

define dso_local void @lml_portal_rd_release_modifiers() minsize optsize nounwind {
entry:
  %k0 = call i32 @lml_portal_rd_send_key(i32 42, i32 0)  ; KEY_LEFTSHIFT
  %k1 = call i32 @lml_portal_rd_send_key(i32 54, i32 0)  ; KEY_RIGHTSHIFT
  %k2 = call i32 @lml_portal_rd_send_key(i32 56, i32 0)  ; KEY_LEFTALT
  %k3 = call i32 @lml_portal_rd_send_key(i32 100, i32 0) ; KEY_RIGHTALT
  %k4 = call i32 @lml_portal_rd_send_key(i32 125, i32 0) ; KEY_LEFTMETA
  %k5 = call i32 @lml_portal_rd_send_key(i32 126, i32 0) ; KEY_RIGHTMETA
  %k6 = call i32 @lml_portal_rd_send_key(i32 29, i32 0)  ; KEY_LEFTCTRL
  %k7 = call i32 @lml_portal_rd_send_key(i32 97, i32 0)  ; KEY_RIGHTCTRL
  ret void
}

define dso_local i32 @lml_portal_rd_send_ctrl_key(i32 %keycode) minsize optsize nounwind {
entry:
  %r1 = call i32 @lml_portal_rd_send_key(i32 29, i32 1) ; KEY_LEFTCTRL down
  %ok1 = icmp ne i32 %r1, 0
  br i1 %ok1, label %s2, label %ret0
s2:
  %u1 = call i32 @usleep(i32 10000)
  %r2 = call i32 @lml_portal_rd_send_key(i32 %keycode, i32 1)
  %u2 = call i32 @usleep(i32 10000)
  %r3 = call i32 @lml_portal_rd_send_key(i32 %keycode, i32 0)
  %u3 = call i32 @usleep(i32 10000)
  %r4 = call i32 @lml_portal_rd_send_key(i32 29, i32 0) ; KEY_LEFTCTRL up
  ret i32 %r2
ret0:
  ret i32 0
}

define dso_local void @lml_portal_stop() minsize optsize nounwind {
entry:
  %conn = load ptr, ptr @g_conn, align 8
  call void @gs_cleanup(ptr %conn)
  call void @rd_cleanup(ptr %conn)

  ; Zero all callbacks, userdata, and cached parameters regardless of connection state.
  store ptr null, ptr @g_theme_cb, align 8
  store ptr null, ptr @g_theme_ud, align 8
  store ptr null, ptr @g_accent_cb, align 8
  store ptr null, ptr @g_accent_ud, align 8
  store ptr null, ptr @g_gs_cb, align 8
  store ptr null, ptr @g_gs_ud, align 8
  store i8 0, ptr @g_gs_id, align 1
  store i8 0, ptr @g_gs_desc, align 1
  store i8 0, ptr @g_gs_trig, align 1
  store ptr null, ptr @g_rd_tok_cb, align 8
  store ptr null, ptr @g_rd_tok_ud, align 8
  store i8 0, ptr @g_rd_init_tok, align 1
  store i32 0, ptr @g_rd_tok_used, align 4
  store i32 0, ptr @g_rd_retried, align 4

  %hc = icmp ne ptr %conn, null
  br i1 %hc, label %unsub_theme, label %zero_theme
unsub_theme:
  %t = load i32, ptr @g_theme_sub, align 4
  %ht = icmp ne i32 %t, 0
  br i1 %ht, label %u1, label %unref
u1:
  call void @g_dbus_connection_signal_unsubscribe(ptr %conn, i32 %t)
  br label %unref
unref:
  call void @g_object_unref(ptr %conn)
  store ptr null, ptr @g_conn, align 8
  br label %zero_theme
zero_theme:
  store i32 0, ptr @g_theme_sub, align 4
  ret void
}

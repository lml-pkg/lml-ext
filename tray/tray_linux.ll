; lml/tray (Linux backend) -- StatusNotifierItem (org.kde.StatusNotifierItem)
; and DBusMenu (com.canonical.dbusmenu) over GDBus (libgio-2.0).
; Supports ARGB32 big-endian IconPixmap (no external icon theme files needed),
; dynamic tooltip & menu updates, left-click Activate callback, and automatic
; re-registration when StatusNotifierWatcher restarts (e.g. plasmashell restart).

%struct.LmlTrayMenuItem = type { i32, i32, ptr } ; 0: id, 1: is_sep, 2: label_u8

; 0: conn, 1: sni_node, 2: menu_node,
; 3: sni_reg_id, 4: menu_reg_id, 5: watch_id, 6: menu_rev,
; 7: on_activate (void(*)(ptr)), 8: on_menu (void(*)(i32, ptr)), 9: userdata,
; 10: icon_w, 11: icon_h, 12: icon_px (heap copy, w*h*4 bytes ARGB big-endian),
; 13: item_cnt, 14: items[16], 15: labels[16][128],
; 16: id_u8[128], 17: title_u8[128], 18: tip_u8[256],
; 19: on_scroll (void(*)(i32 delta, i32 is_vertical, ptr userdata))
%struct.LmlTrayLinux = type {
  ptr, ptr, ptr,
  i32, i32, i32, i32,
  ptr, ptr, ptr,
  i32, i32, ptr,
  i32, [16 x %struct.LmlTrayMenuItem], [16 x [128 x i8]],
  [128 x i8], [128 x i8], [256 x i8],
  ptr
}

; GDBusInterfaceVTable (88 bytes: 3 fn ptrs + 8 ptr padding)
%struct.GDBusVTable = type { ptr, ptr, ptr, [8 x ptr] }

; lml/core imports
declare ptr @memset(ptr, i32, i64)
declare ptr @memcpy(ptr, ptr, i64)
declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare i32 @lml_str_eq(ptr, ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)

; GLib / GIO / GDBus imports
declare ptr @g_dbus_address_get_for_bus_sync(i32, ptr, ptr)
declare ptr @g_dbus_connection_new_for_address_sync(ptr, i32, ptr, ptr, ptr)
declare i32 @g_dbus_connection_close_sync(ptr, ptr, ptr)
declare i32 @g_dbus_connection_is_closed(ptr)
declare void @g_free(ptr)
declare void @g_dbus_method_invocation_return_dbus_error(ptr, ptr, ptr)
declare ptr @g_variant_lookup_value(ptr, ptr, ptr)
declare void @g_variant_builder_clear(ptr)
declare void @g_object_unref(ptr)
declare void @g_error_free(ptr)
declare i32 @g_dbus_error_quark()
declare void @g_set_error_literal(ptr, i32, i32, ptr)
declare i32 @g_utf8_validate(ptr, i64, ptr)
declare ptr @g_dbus_node_info_new_for_xml(ptr, ptr)
declare void @g_dbus_node_info_unref(ptr)
declare i32 @g_dbus_connection_register_object(ptr, ptr, ptr, ptr, ptr, ptr, ptr)
declare i32 @g_dbus_connection_unregister_object(ptr, i32)
declare void @g_dbus_connection_call(ptr, ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, ptr, ptr, ptr)
declare i32 @g_dbus_connection_emit_signal(ptr, ptr, ptr, ptr, ptr, ptr, ptr)
declare i32 @g_bus_watch_name_on_connection(ptr, ptr, i32, ptr, ptr, ptr, ptr)
declare void @g_bus_unwatch_name(i32)
declare void @g_dbus_method_invocation_return_value(ptr, ptr)

declare ptr @g_variant_new_string(ptr)
declare ptr @g_variant_new_object_path(ptr)
declare ptr @g_variant_new_uint32(i32)
declare ptr @g_variant_new_int32(i32)
declare ptr @g_variant_new_boolean(i32)
declare ptr @g_variant_new_variant(ptr)
declare ptr @g_variant_new_tuple(ptr, i64)
declare ptr @g_variant_new_dict_entry(ptr, ptr)
declare ptr @g_variant_new_fixed_array(ptr, ptr, i64, i64)
declare void @g_variant_builder_init(ptr, ptr)
declare void @g_variant_builder_add_value(ptr, ptr)
declare ptr @g_variant_builder_end(ptr)
declare i32 @g_variant_is_of_type(ptr, ptr)
declare ptr @g_variant_get_child_value(ptr, i64)
declare i32 @g_variant_get_int32(ptr)
declare ptr @g_variant_get_string(ptr, ptr)
declare i64 @g_variant_n_children(ptr)
declare ptr @g_variant_ref_sink(ptr)
declare void @g_variant_unref(ptr)

; Introspection XMLs
@s_sni_xml = private unnamed_addr constant [1431 x i8] c"<node><interface name='org.kde.StatusNotifierItem'><property name='Category' type='s' access='read'/><property name='Id' type='s' access='read'/><property name='Title' type='s' access='read'/><property name='Status' type='s' access='read'/><property name='WindowId' type='i' access='read'/><property name='IconName' type='s' access='read'/><property name='IconPixmap' type='a(iiay)' access='read'/><property name='OverlayIconName' type='s' access='read'/><property name='OverlayIconPixmap' type='a(iiay)' access='read'/><property name='AttentionIconName' type='s' access='read'/><property name='AttentionIconPixmap' type='a(iiay)' access='read'/><property name='ToolTip' type='(sa(iiay)ss)' access='read'/><property name='ItemIsMenu' type='b' access='read'/><property name='Menu' type='o' access='read'/><method name='Activate'><arg name='x' type='i' direction='in'/><arg name='y' type='i' direction='in'/></method><method name='SecondaryActivate'><arg name='x' type='i' direction='in'/><arg name='y' type='i' direction='in'/></method><method name='ContextMenu'><arg name='x' type='i' direction='in'/><arg name='y' type='i' direction='in'/></method><method name='Scroll'><arg name='delta' type='i' direction='in'/><arg name='orientation' type='s' direction='in'/></method><signal name='NewTitle'/><signal name='NewIcon'/><signal name='NewToolTip'/><signal name='NewStatus'><arg name='status' type='s'/></signal></interface></node>\00", align 1
@s_menu_xml = private unnamed_addr constant [1660 x i8] c"<node><interface name='com.canonical.dbusmenu'><property name='Version' type='u' access='read'/><property name='Status' type='s' access='read'/><property name='TextDirection' type='s' access='read'/><property name='IconThemePath' type='as' access='read'/><method name='GetLayout'><arg name='parentId' type='i' direction='in'/><arg name='recursionDepth' type='i' direction='in'/><arg name='propertyNames' type='as' direction='in'/><arg name='revision' type='u' direction='out'/><arg name='layout' type='(ia{sv}av)' direction='out'/></method><method name='GetGroupProperties'><arg name='ids' type='ai' direction='in'/><arg name='propertyNames' type='as' direction='in'/><arg name='properties' type='a(ia{sv})' direction='out'/></method><method name='Event'><arg name='id' type='i' direction='in'/><arg name='eventId' type='s' direction='in'/><arg name='data' type='v' direction='in'/><arg name='timestamp' type='u' direction='in'/></method><method name='AboutToShow'><arg name='id' type='i' direction='in'/><arg name='needUpdate' type='b' direction='out'/></method><method name='EventGroup'><arg name='events' type='a(isvu)' direction='in'/><arg name='idErrors' type='ai' direction='out'/></method><method name='AboutToShowGroup'><arg name='ids' type='ai' direction='in'/><arg name='updatesNeeded' type='ai' direction='out'/><arg name='idErrors' type='ai' direction='out'/></method><method name='GetProperty'><arg name='id' type='i' direction='in'/><arg name='name' type='s' direction='in'/><arg name='value' type='v' direction='out'/></method><signal name='LayoutUpdated'><arg name='revision' type='u'/><arg name='parent' type='i'/></signal></interface></node>\00", align 1

; D-Bus names, paths, properties, methods, and GVariant type strings
@s_sni_path = private unnamed_addr constant [20 x i8] c"/StatusNotifierItem\00", align 1
@s_menu_path = private unnamed_addr constant [9 x i8] c"/MenuBar\00", align 1
@s_sni_iface = private unnamed_addr constant [27 x i8] c"org.kde.StatusNotifierItem\00", align 1
@s_menu_iface = private unnamed_addr constant [23 x i8] c"com.canonical.dbusmenu\00", align 1
@s_watcher_bus = private unnamed_addr constant [30 x i8] c"org.kde.StatusNotifierWatcher\00", align 1
@s_watcher_path = private unnamed_addr constant [23 x i8] c"/StatusNotifierWatcher\00", align 1
@s_reg_method = private unnamed_addr constant [27 x i8] c"RegisterStatusNotifierItem\00", align 1

@s_sig_new_icon = private unnamed_addr constant [8 x i8] c"NewIcon\00", align 1
@s_sig_new_tip = private unnamed_addr constant [11 x i8] c"NewToolTip\00", align 1
@s_sig_layout = private unnamed_addr constant [14 x i8] c"LayoutUpdated\00", align 1

@s_p_cat = private unnamed_addr constant [9 x i8] c"Category\00", align 1
@s_p_id = private unnamed_addr constant [3 x i8] c"Id\00", align 1
@s_p_title = private unnamed_addr constant [6 x i8] c"Title\00", align 1
@s_p_status = private unnamed_addr constant [7 x i8] c"Status\00", align 1
@s_p_winid = private unnamed_addr constant [9 x i8] c"WindowId\00", align 1
@s_p_icon_n = private unnamed_addr constant [9 x i8] c"IconName\00", align 1
@s_p_icon_p = private unnamed_addr constant [11 x i8] c"IconPixmap\00", align 1
@s_p_ov_n = private unnamed_addr constant [16 x i8] c"OverlayIconName\00", align 1
@s_p_ov_p = private unnamed_addr constant [18 x i8] c"OverlayIconPixmap\00", align 1
@s_p_at_n = private unnamed_addr constant [18 x i8] c"AttentionIconName\00", align 1
@s_p_at_p = private unnamed_addr constant [20 x i8] c"AttentionIconPixmap\00", align 1
@s_p_tip = private unnamed_addr constant [8 x i8] c"ToolTip\00", align 1
@s_p_is_menu = private unnamed_addr constant [11 x i8] c"ItemIsMenu\00", align 1
@s_p_menu = private unnamed_addr constant [5 x i8] c"Menu\00", align 1
@s_m_activate = private unnamed_addr constant [9 x i8] c"Activate\00", align 1
@s_m_scroll = private unnamed_addr constant [7 x i8] c"Scroll\00", align 1

@s_mp_ver = private unnamed_addr constant [8 x i8] c"Version\00", align 1
@s_mp_dir = private unnamed_addr constant [14 x i8] c"TextDirection\00", align 1
@s_mp_ith = private unnamed_addr constant [14 x i8] c"IconThemePath\00", align 1
@s_mm_layout = private unnamed_addr constant [10 x i8] c"GetLayout\00", align 1
@s_mm_group = private unnamed_addr constant [19 x i8] c"GetGroupProperties\00", align 1
@s_mm_event = private unnamed_addr constant [6 x i8] c"Event\00", align 1

@s_v_appstat = private unnamed_addr constant [18 x i8] c"ApplicationStatus\00", align 1
@s_v_active = private unnamed_addr constant [7 x i8] c"Active\00", align 1
@s_v_normal = private unnamed_addr constant [7 x i8] c"normal\00", align 1
@s_v_ltr = private unnamed_addr constant [4 x i8] c"ltr\00", align 1
@s_v_empty = private unnamed_addr constant [1 x i8] c"\00", align 1
@s_v_chdisp = private unnamed_addr constant [17 x i8] c"children-display\00", align 1
@s_v_submenu = private unnamed_addr constant [8 x i8] c"submenu\00", align 1
@s_v_label = private unnamed_addr constant [6 x i8] c"label\00", align 1
@s_v_enabled = private unnamed_addr constant [8 x i8] c"enabled\00", align 1
@s_v_visible = private unnamed_addr constant [8 x i8] c"visible\00", align 1
@s_v_type = private unnamed_addr constant [5 x i8] c"type\00", align 1
@s_v_sep = private unnamed_addr constant [10 x i8] c"separator\00", align 1
@s_v_clicked = private unnamed_addr constant [8 x i8] c"clicked\00", align 1

@vt_y = private unnamed_addr constant [2 x i8] c"y\00", align 1
@vt_ai = private unnamed_addr constant [3 x i8] c"ai\00", align 1
@vt_as = private unnamed_addr constant [3 x i8] c"as\00", align 1
@vt_av = private unnamed_addr constant [3 x i8] c"av\00", align 1
@vt_tup_is = private unnamed_addr constant [5 x i8] c"(is)\00", align 1
@vt_asv = private unnamed_addr constant [6 x i8] c"a{sv}\00", align 1
@vt_pixmap = private unnamed_addr constant [8 x i8] c"a(iiay)\00", align 1
@vt_gprops = private unnamed_addr constant [10 x i8] c"a(ia{sv})\00", align 1
@s_err_unknown_prop = private unnamed_addr constant [17 x i8] c"Unknown property\00", align 1

@s_events = private constant [11 x i8] c"EventGroup\00"
@s_shows = private constant [17 x i8] c"AboutToShowGroup\00"
@s_property = private constant [12 x i8] c"GetProperty\00"
@s_vert = private constant [9 x i8] c"vertical\00"
@s_hor = private constant [11 x i8] c"horizontal\00"
@s_bad = private constant [39 x i8] c"org.freedesktop.DBus.Error.InvalidArgs\00"
@s_unknown = private constant [41 x i8] c"org.freedesktop.DBus.Error.UnknownMethod\00"
@s_bad_arg = private constant [40 x i8] c"Invalid menu item, property or argument\00"
@s_unsupported = private constant [19 x i8] c"Unsupported method\00"
; VTables (constant static structs)
@g_sni_vtable = private constant %struct.GDBusVTable {
  ptr @sni_method_call, ptr @sni_get_prop, ptr null, [8 x ptr] zeroinitializer
}, align 8
@g_menu_vtable = private constant %struct.GDBusVTable {
  ptr @menu_method_call, ptr @menu_get_prop, ptr null, [8 x ptr] zeroinitializer
}, align 8

; ============================================================================
; UTF-8 Safe Copy & GVariant Builders
; ============================================================================

; Copies src into dst[0..cap-1] without splitting a multi-byte UTF-8 sequence.
define internal i32 @utf8_copy_safe(ptr %dst, i32 %cap, ptr %src) nounwind {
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

; Validates UTF-8 and guards g_variant_new_string against NULL return (falls back to "").
define internal ptr @safe_variant_string(ptr %s) nounwind {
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
  %ve = call ptr @g_variant_new_string(ptr @s_v_empty)
  ret ptr %ve
}

; An empty propertyNames list (or null for GetProperty) requests all.
define internal i1 @menu_wants(ptr %names, ptr %key) nounwind {
entry:
  %all = icmp eq ptr %names, null
  br i1 %all, label %yes, label %count
count:
  %n = call i64 @g_variant_n_children(ptr %names)
  %empty = icmp eq i64 %n, 0
  br i1 %empty, label %yes, label %loop
loop:
  %i = phi i64 [ 0, %count ], [ %next, %step ]
  %v = call ptr @g_variant_get_child_value(ptr %names, i64 %i)
  %s = call ptr @g_variant_get_string(ptr %v, ptr null)
  %eq = call i32 @lml_str_eq(ptr %s, ptr %key)
  call void @g_variant_unref(ptr %v)
  %hit = icmp ne i32 %eq, 0
  br i1 %hit, label %yes, label %step
step:
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %no
yes:
  ret i1 true
no:
  ret i1 false
}

define internal void @dict_add_str(ptr %names, ptr %builder, ptr %key, ptr %val) nounwind {
entry:
  %want = call i1 @menu_wants(ptr %names, ptr %key)
  br i1 %want, label %add, label %skip
skip:
  ret void
add:
  %vk = call ptr @safe_variant_string(ptr %key)
  %vs = call ptr @safe_variant_string(ptr %val)
  %vv = call ptr @g_variant_new_variant(ptr %vs)
  %de = call ptr @g_variant_new_dict_entry(ptr %vk, ptr %vv)
  call void @g_variant_builder_add_value(ptr %builder, ptr %de)
  ret void
}

define internal void @dict_add_bool(ptr %names, ptr %builder, ptr %key, i32 %val) nounwind {
entry:
  %want = call i1 @menu_wants(ptr %names, ptr %key)
  br i1 %want, label %add, label %skip
skip:
  ret void
add:
  %vk = call ptr @g_variant_new_string(ptr %key)
  %vb = call ptr @g_variant_new_boolean(i32 %val)
  %vv = call ptr @g_variant_new_variant(ptr %vb)
  %de = call ptr @g_variant_new_dict_entry(ptr %vk, ptr %vv)
  call void @g_variant_builder_add_value(ptr %builder, ptr %de)
  ret void
}

define internal ptr @build_empty_pixmap_array() nounwind {
entry:
  %b = alloca [128 x i8], align 8
  call void @g_variant_builder_init(ptr %b, ptr @vt_pixmap)
  %v = call ptr @g_variant_builder_end(ptr %b)
  ret ptr %v
}

define internal ptr @build_icon_pixmap_array(ptr captures(none) %tray) nounwind {
entry:
  %b = alloca [128 x i8], align 8
  %tup = alloca [3 x ptr], align 8
  call void @g_variant_builder_init(ptr %b, ptr @vt_pixmap)
  %wp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 10
  %hp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 11
  %pp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 12
  %w = load i32, ptr %wp, align 4
  %h = load i32, ptr %hp, align 4
  %px = load ptr, ptr %pp, align 8
  %ok1 = icmp sgt i32 %w, 0
  %ok2 = icmp sgt i32 %h, 0
  %ok3 = icmp ne ptr %px, null
  %ok12 = and i1 %ok1, %ok2
  %ok = and i1 %ok12, %ok3
  br i1 %ok, label %add_one, label %done
add_one:
  %w64 = sext i32 %w to i64
  %h64 = sext i32 %h to i64
  %wh = mul i64 %w64, %h64
  %bytes = mul i64 %wh, 4
  %vw = call ptr @g_variant_new_int32(i32 %w)
  %vh = call ptr @g_variant_new_int32(i32 %h)
  %vay = call ptr @g_variant_new_fixed_array(ptr @vt_y, ptr %px, i64 %bytes, i64 1)
  %t0 = getelementptr [3 x ptr], ptr %tup, i64 0, i64 0
  %t1 = getelementptr [3 x ptr], ptr %tup, i64 0, i64 1
  %t2 = getelementptr [3 x ptr], ptr %tup, i64 0, i64 2
  store ptr %vw, ptr %t0, align 8
  store ptr %vh, ptr %t1, align 8
  store ptr %vay, ptr %t2, align 8
  %entry_v = call ptr @g_variant_new_tuple(ptr %tup, i64 3)
  call void @g_variant_builder_add_value(ptr %b, ptr %entry_v)
  br label %done
done:
  %arr = call ptr @g_variant_builder_end(ptr %b)
  ret ptr %arr
}

define internal ptr @build_item_props(ptr %tray, i32 %idx, ptr %names) nounwind {
entry:
  %b = alloca [128 x i8], align 8
  call void @g_variant_builder_init(ptr %b, ptr @vt_asv)
  %i64 = zext i32 %idx to i64
  %sp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 14, i64 %i64, i32 1
  %is_sep = load i32, ptr %sp, align 4
  %sep_b = icmp ne i32 %is_sep, 0
  br i1 %sep_b, label %mk_sep, label %mk_norm
mk_sep:
  call void @dict_add_str(ptr %names, ptr %b, ptr @s_v_type, ptr @s_v_sep)
  call void @dict_add_bool(ptr %names, ptr %b, ptr @s_v_visible, i32 1)
  br label %done
mk_norm:
  %lbl_p = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 15, i64 %i64, i64 0
  call void @dict_add_str(ptr %names, ptr %b, ptr @s_v_label, ptr %lbl_p)
  call void @dict_add_bool(ptr %names, ptr %b, ptr @s_v_enabled, i32 1)
  call void @dict_add_bool(ptr %names, ptr %b, ptr @s_v_visible, i32 1)
  br label %done
done:
  %v = call ptr @g_variant_builder_end(ptr %b)
  ret ptr %v
}

; ============================================================================
; StatusNotifierItem D-Bus Handlers
; ============================================================================

define internal void @sni_method_call(ptr %conn, ptr %sender, ptr %path, ptr %iface, ptr %method, ptr %params, ptr %inv, ptr %ud) nounwind {
entry:
  %is_act = call i32 @lml_str_eq(ptr %method, ptr @s_m_activate)
  %act_b = icmp ne i32 %is_act, 0
  br i1 %act_b, label %do_act, label %chk_scr
do_act:
  %cbp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 7
  %cb = load ptr, ptr %cbp, align 8
  %has_cb = icmp ne ptr %cb, null
  br i1 %has_cb, label %invoke_cb, label %reply
invoke_cb:
  %udp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 9
  %user = load ptr, ptr %udp, align 8
  call void %cb(ptr %user)
  br label %reply
chk_scr:
  %is_scr = call i32 @lml_str_eq(ptr %method, ptr @s_m_scroll)
  %scr_b = icmp ne i32 %is_scr, 0
  br i1 %scr_b, label %do_scr, label %unsupported
unsupported:
  call void @g_dbus_method_invocation_return_dbus_error(ptr %inv, ptr @s_unknown, ptr @s_unsupported)
  ret void
do_scr:
  %scbp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 19
  %scb = load ptr, ptr %scbp, align 8
  %has_scb = icmp ne ptr %scb, null
  %has_p = icmp ne ptr %params, null
  br i1 %has_p, label %chk_scr_ty, label %reply
chk_scr_ty:
  %scr_ty = call i32 @g_variant_is_of_type(ptr %params, ptr @vt_tup_is)
  %scr_ok = icmp ne i32 %scr_ty, 0
  br i1 %scr_ok, label %read_scr, label %reply
read_scr:
  %c0 = call ptr @g_variant_get_child_value(ptr %params, i64 0)
  %c1 = call ptr @g_variant_get_child_value(ptr %params, i64 1)
  %delta = call i32 @g_variant_get_int32(ptr %c0)
  %os = call ptr @g_variant_get_string(ptr %c1, ptr null)
  %vert_i = call i32 @lml_str_eq(ptr %os, ptr @s_vert)
  %hor = call i32 @lml_str_eq(ptr %os, ptr @s_hor)
  call void @g_variant_unref(ptr %c0)
  call void @g_variant_unref(ptr %c1)
  %valid = or i32 %hor, %vert_i
  %known = icmp ne i32 %valid, 0
  br i1 %known, label %check_cb, label %invalid
check_cb:
  br i1 %has_scb, label %scroll, label %reply
invalid:
  call void @g_dbus_method_invocation_return_dbus_error(ptr %inv, ptr @s_bad, ptr @s_bad_arg)
  ret void
scroll:
  %sudp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 9
  %suser = load ptr, ptr %sudp, align 8
  call void %scb(i32 %delta, i32 %vert_i, ptr %suser)
  br label %reply

reply:
  call void @g_dbus_method_invocation_return_value(ptr %inv, ptr null)
  ret void
}

define internal ptr @sni_get_prop(ptr %conn, ptr %sender, ptr %path, ptr %iface, ptr %prop, ptr %err, ptr %ud) nounwind {
entry:
  %tip_t = alloca [4 x ptr], align 8
  %c1 = call i32 @lml_str_eq(ptr %prop, ptr @s_p_cat)
  %b1 = icmp ne i32 %c1, 0
  br i1 %b1, label %p_cat, label %chk2
p_cat:
  %v1 = call ptr @g_variant_new_string(ptr @s_v_appstat)
  %r1 = call ptr @g_variant_ref_sink(ptr %v1)
  ret ptr %r1
chk2:
  %c2 = call i32 @lml_str_eq(ptr %prop, ptr @s_p_id)
  %b2 = icmp ne i32 %c2, 0
  br i1 %b2, label %p_id, label %chk3
p_id:
  %idp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 16, i64 0
  %v2 = call ptr @safe_variant_string(ptr %idp)
  %r2 = call ptr @g_variant_ref_sink(ptr %v2)
  ret ptr %r2
chk3:
  %c3 = call i32 @lml_str_eq(ptr %prop, ptr @s_p_title)
  %b3 = icmp ne i32 %c3, 0
  br i1 %b3, label %p_title, label %chk4
p_title:
  %tp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 17, i64 0
  %v3 = call ptr @safe_variant_string(ptr %tp)
  %r3 = call ptr @g_variant_ref_sink(ptr %v3)
  ret ptr %r3
chk4:
  %c4 = call i32 @lml_str_eq(ptr %prop, ptr @s_p_status)
  %b4 = icmp ne i32 %c4, 0
  br i1 %b4, label %p_status, label %chk5
p_status:
  %v4 = call ptr @g_variant_new_string(ptr @s_v_active)
  %r4 = call ptr @g_variant_ref_sink(ptr %v4)
  ret ptr %r4
chk5:
  %c5 = call i32 @lml_str_eq(ptr %prop, ptr @s_p_winid)
  %b5 = icmp ne i32 %c5, 0
  br i1 %b5, label %p_winid, label %chk6
p_winid:
  %v5 = call ptr @g_variant_new_int32(i32 0)
  %r5 = call ptr @g_variant_ref_sink(ptr %v5)
  ret ptr %r5
chk6:
  %c6a = call i32 @lml_str_eq(ptr %prop, ptr @s_p_icon_n)
  %c6b = call i32 @lml_str_eq(ptr %prop, ptr @s_p_ov_n)
  %c6c = call i32 @lml_str_eq(ptr %prop, ptr @s_p_at_n)
  %c6ab = or i32 %c6a, %c6b
  %c6 = or i32 %c6ab, %c6c
  %b6 = icmp ne i32 %c6, 0
  br i1 %b6, label %p_empty_str, label %chk7
p_empty_str:
  %v6 = call ptr @g_variant_new_string(ptr @s_v_empty)
  %r6 = call ptr @g_variant_ref_sink(ptr %v6)
  ret ptr %r6
chk7:
  %c7 = call i32 @lml_str_eq(ptr %prop, ptr @s_p_icon_p)
  %b7 = icmp ne i32 %c7, 0
  br i1 %b7, label %p_icon_p, label %chk8
p_icon_p:
  %v7 = call ptr @build_icon_pixmap_array(ptr %ud)
  %r7 = call ptr @g_variant_ref_sink(ptr %v7)
  ret ptr %r7
chk8:
  %c8a = call i32 @lml_str_eq(ptr %prop, ptr @s_p_ov_p)
  %c8b = call i32 @lml_str_eq(ptr %prop, ptr @s_p_at_p)
  %c8 = or i32 %c8a, %c8b
  %b8 = icmp ne i32 %c8, 0
  br i1 %b8, label %p_empty_px, label %chk9
p_empty_px:
  %v8 = call ptr @build_empty_pixmap_array()
  %r8 = call ptr @g_variant_ref_sink(ptr %v8)
  ret ptr %r8
chk9:
  %c9 = call i32 @lml_str_eq(ptr %prop, ptr @s_p_tip)
  %b9 = icmp ne i32 %c9, 0
  br i1 %b9, label %p_tip, label %chk10
p_tip:
  %t_icon = call ptr @g_variant_new_string(ptr @s_v_empty)
  %t_px = call ptr @build_empty_pixmap_array()
  %tip_p = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 18, i64 0
  %t_title = call ptr @safe_variant_string(ptr %tip_p)
  %t_desc = call ptr @g_variant_new_string(ptr @s_v_empty)
  %tt0 = getelementptr [4 x ptr], ptr %tip_t, i64 0, i64 0
  %tt1 = getelementptr [4 x ptr], ptr %tip_t, i64 0, i64 1
  %tt2 = getelementptr [4 x ptr], ptr %tip_t, i64 0, i64 2
  %tt3 = getelementptr [4 x ptr], ptr %tip_t, i64 0, i64 3
  store ptr %t_icon, ptr %tt0, align 8
  store ptr %t_px, ptr %tt1, align 8
  store ptr %t_title, ptr %tt2, align 8
  store ptr %t_desc, ptr %tt3, align 8
  %v9 = call ptr @g_variant_new_tuple(ptr %tip_t, i64 4)
  %r9 = call ptr @g_variant_ref_sink(ptr %v9)
  ret ptr %r9
chk10:
  %c10 = call i32 @lml_str_eq(ptr %prop, ptr @s_p_is_menu)
  %b10 = icmp ne i32 %c10, 0
  br i1 %b10, label %p_ismenu, label %chk11
p_ismenu:
  %v10 = call ptr @g_variant_new_boolean(i32 0)
  %r10 = call ptr @g_variant_ref_sink(ptr %v10)
  ret ptr %r10
chk11:
  %c11 = call i32 @lml_str_eq(ptr %prop, ptr @s_p_menu)
  %b11 = icmp ne i32 %c11, 0
  br i1 %b11, label %p_menu, label %ret_null
p_menu:
  %v11 = call ptr @g_variant_new_object_path(ptr @s_menu_path)
  %r11 = call ptr @g_variant_ref_sink(ptr %v11)
  ret ptr %r11
ret_null:
  %q = call i32 @g_dbus_error_quark()
  call void @g_set_error_literal(ptr %err, i32 %q, i32 43, ptr @s_err_unknown_prop)
  ret ptr null
}

; ============================================================================
; com.canonical.dbusmenu D-Bus Handlers
; ============================================================================

define internal ptr @build_root_props(ptr %names) nounwind {
entry:
  %b = alloca [128 x i8], align 8
  call void @g_variant_builder_init(ptr %b, ptr @vt_asv)
  call void @dict_add_str(ptr %names, ptr %b, ptr @s_v_chdisp, ptr @s_v_submenu)
  %v = call ptr @g_variant_builder_end(ptr %b)
  ret ptr %v
}

define internal i32 @find_item_idx(ptr captures(none) %tray, i32 %id) nounwind memory(read) {
entry:
  %cntp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 13
  %cnt = load i32, ptr %cntp, align 4
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %next ]
  %more = icmp slt i32 %i, %cnt
  br i1 %more, label %chk, label %not_found
chk:
  %i64 = zext i32 %i to i64
  %idp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 14, i64 %i64, i32 0
  %cur = load i32, ptr %idp, align 4
  %eq = icmp eq i32 %cur, %id
  br i1 %eq, label %found, label %next
found:
  ret i32 %i
next:
  %i1 = add i32 %i, 1
  br label %loop
not_found:
  ret i32 -1
}

; Validate against the current menu for each event, including after a
; preceding callback which may replace the menu or destroy the tray.
define internal i1 @menu_event(ptr %tray, i32 %id, ptr %tuple) nounwind {
entry:
  %idx = call i32 @find_item_idx(ptr %tray, i32 %id)
  %found = icmp sge i32 %idx, 0
  %root = icmp eq i32 %id, 0
  %exists = or i1 %root, %found
  %about = icmp eq ptr %tuple, null
  br i1 %about, label %result, label %event
event:
  %v = call ptr @g_variant_get_child_value(ptr %tuple, i64 1)
  %s = call ptr @g_variant_get_string(ptr %v, ptr null)
  %clicked = call i32 @lml_str_eq(ptr %s, ptr @s_v_clicked)
  call void @g_variant_unref(ptr %v)
  %click = icmp ne i32 %clicked, 0
  br i1 %click, label %item, label %result
item:
  br i1 %found, label %check, label %invalid
check:
  %p = getelementptr %struct.LmlTrayLinux, ptr %tray, i32 0, i32 14, i32 %idx, i32 1
  %sep = load i32, ptr %p
  %normal = icmp eq i32 %sep, 0
  br i1 %normal, label %callback, label %invalid
callback:
  %cp = getelementptr %struct.LmlTrayLinux, ptr %tray, i32 0, i32 8
  %cb = load ptr, ptr %cp
  %set = icmp ne ptr %cb, null
  br i1 %set, label %invoke, label %result
invoke:
  %up = getelementptr %struct.LmlTrayLinux, ptr %tray, i32 0, i32 9
  %user = load ptr, ptr %up
  call void %cb(i32 %id, ptr %user)
  br label %result
result:
  ret i1 %exists
invalid:
  ret i1 false
}

define internal void @menu_method_call(ptr %conn, ptr %sender, ptr %path, ptr %iface, ptr %method, ptr %params, ptr %inv, ptr %ud) nounwind {
entry:
  %b_children = alloca [128 x i8], align 8
  %b_empty_ch = alloca [128 x i8], align 8
  %b_gprops = alloca [128 x i8], align 8
  %item_tup = alloca [3 x ptr], align 8
  %root_tup = alloca [3 x ptr], align 8
  %ret2 = alloca [2 x ptr], align 8
  %ret1 = alloca [1 x ptr], align 8
  %gp_tup = alloca [2 x ptr], align 8

  %m1 = call i32 @lml_str_eq(ptr %method, ptr @s_mm_layout)
  %b1 = icmp ne i32 %m1, 0
  br i1 %b1, label %do_layout, label %chk_group

do_layout:
  ; GDBus validates incoming tuples against the registered XML.
  %c_pid = call ptr @g_variant_get_child_value(ptr %params, i64 0)
  %c_dep = call ptr @g_variant_get_child_value(ptr %params, i64 1)
  %lnames = call ptr @g_variant_get_child_value(ptr %params, i64 2)
  %parent_id = call i32 @g_variant_get_int32(ptr %c_pid)
  %rec_depth = call i32 @g_variant_get_int32(ptr %c_dep)
  call void @g_variant_unref(ptr %c_pid)
  call void @g_variant_unref(ptr %c_dep)
  call void @g_variant_builder_init(ptr %b_children, ptr @vt_av)
  %is_root = icmp eq i32 %parent_id, 0
  br i1 %is_root, label %layout_root, label %layout_child

layout_root:
  %v_rprops_r = call ptr @build_root_props(ptr %lnames)
  %cntp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 13
  %cnt = load i32, ptr %cntp, align 4
  %want_ch = icmp ne i32 %rec_depth, 0
  %has_it = icmp sgt i32 %cnt, 0
  %emit_ch = and i1 %want_ch, %has_it
  br i1 %emit_ch, label %it_loop, label %finish_layout

layout_child:
  %lidx = call i32 @find_item_idx(ptr %ud, i32 %parent_id)
  %lfound = icmp sge i32 %lidx, 0
  br i1 %lfound, label %layout_child_hit, label %layout_child_miss
layout_child_hit:
  %v_cprops_h = call ptr @build_item_props(ptr %ud, i32 %lidx, ptr %lnames)
  br label %finish_layout
layout_child_miss:
  call void @g_variant_builder_clear(ptr %b_children)
  call void @g_variant_unref(ptr %lnames)
  br label %invalid

it_loop:
  %i = phi i32 [ 0, %layout_root ], [ %i1, %it_loop ]
  %i64 = zext i32 %i to i64
  %idp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 14, i64 %i64, i32 0
  %item_id = load i32, ptr %idp, align 4
  %vid = call ptr @g_variant_new_int32(i32 %item_id)
  %vpr = call ptr @build_item_props(ptr %ud, i32 %i, ptr %lnames)
  call void @g_variant_builder_init(ptr %b_empty_ch, ptr @vt_av)
  %vech = call ptr @g_variant_builder_end(ptr %b_empty_ch)
  %it0 = getelementptr [3 x ptr], ptr %item_tup, i64 0, i64 0
  %it1 = getelementptr [3 x ptr], ptr %item_tup, i64 0, i64 1
  %it2 = getelementptr [3 x ptr], ptr %item_tup, i64 0, i64 2
  store ptr %vid, ptr %it0, align 8
  store ptr %vpr, ptr %it1, align 8
  store ptr %vech, ptr %it2, align 8
  %vit = call ptr @g_variant_new_tuple(ptr %item_tup, i64 3)
  %vvit = call ptr @g_variant_new_variant(ptr %vit)
  call void @g_variant_builder_add_value(ptr %b_children, ptr %vvit)
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, %cnt
  br i1 %more, label %it_loop, label %finish_layout

finish_layout:
  %v_rprops = phi ptr [ %v_rprops_r, %layout_root ], [ %v_rprops_r, %it_loop ], [ %v_cprops_h, %layout_child_hit ]
  call void @g_variant_unref(ptr %lnames)
  %v_ch = call ptr @g_variant_builder_end(ptr %b_children)
  %v_pid = call ptr @g_variant_new_int32(i32 %parent_id)
  %rt0 = getelementptr [3 x ptr], ptr %root_tup, i64 0, i64 0
  %rt1 = getelementptr [3 x ptr], ptr %root_tup, i64 0, i64 1
  %rt2 = getelementptr [3 x ptr], ptr %root_tup, i64 0, i64 2
  store ptr %v_pid, ptr %rt0, align 8
  store ptr %v_rprops, ptr %rt1, align 8
  store ptr %v_ch, ptr %rt2, align 8
  %v_root = call ptr @g_variant_new_tuple(ptr %root_tup, i64 3)

  %revp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 6
  %rev = load i32, ptr %revp, align 4
  %v_rev = call ptr @g_variant_new_uint32(i32 %rev)
  %r20 = getelementptr [2 x ptr], ptr %ret2, i64 0, i64 0
  %r21 = getelementptr [2 x ptr], ptr %ret2, i64 0, i64 1
  store ptr %v_rev, ptr %r20, align 8
  store ptr %v_root, ptr %r21, align 8
  %v_res = call ptr @g_variant_new_tuple(ptr %ret2, i64 2)
  call void @g_dbus_method_invocation_return_value(ptr %inv, ptr %v_res)
  ret void

chk_group:
  %m2 = call i32 @lml_str_eq(ptr %method, ptr @s_mm_group)
  %b2 = icmp ne i32 %m2, 0
  br i1 %b2, label %do_group, label %chk_event

do_group:
  call void @g_variant_builder_init(ptr %b_gprops, ptr @vt_gprops)
  %gp0 = getelementptr [2 x ptr], ptr %gp_tup, i64 0, i64 0
  %gp1 = getelementptr [2 x ptr], ptr %gp_tup, i64 0, i64 1
  %gnames = call ptr @g_variant_get_child_value(ptr %params, i64 1)
  %c_ids = call ptr @g_variant_get_child_value(ptr %params, i64 0)
  %n_ids = call i64 @g_variant_n_children(ptr %c_ids)
  %has_filter = icmp ugt i64 %n_ids, 0
  br i1 %has_filter, label %gp_filt_loop, label %gp_unref_all

gp_filt_loop:
  %fi = phi i64 [ 0, %do_group ], [ %fi1, %gp_filt_next ]
  %c_id_el = call ptr @g_variant_get_child_value(ptr %c_ids, i64 %fi)
  %req_id = call i32 @g_variant_get_int32(ptr %c_id_el)
  call void @g_variant_unref(ptr %c_id_el)
  %req_root = icmp eq i32 %req_id, 0
  br i1 %req_root, label %gp_filt_root, label %gp_filt_item
gp_filt_root:
  %v_fr0 = call ptr @g_variant_new_int32(i32 0)
  %v_frp = call ptr @build_root_props(ptr %gnames)
  store ptr %v_fr0, ptr %gp0, align 8
  store ptr %v_frp, ptr %gp1, align 8
  %v_fre = call ptr @g_variant_new_tuple(ptr %gp_tup, i64 2)
  call void @g_variant_builder_add_value(ptr %b_gprops, ptr %v_fre)
  br label %gp_filt_next
gp_filt_item:
  %fidx = call i32 @find_item_idx(ptr %ud, i32 %req_id)
  %fhit = icmp sge i32 %fidx, 0
  br i1 %fhit, label %gp_filt_add, label %gp_filt_next
gp_filt_add:
  %v_fi0 = call ptr @g_variant_new_int32(i32 %req_id)
  %v_fip = call ptr @build_item_props(ptr %ud, i32 %fidx, ptr %gnames)
  store ptr %v_fi0, ptr %gp0, align 8
  store ptr %v_fip, ptr %gp1, align 8
  %v_fie = call ptr @g_variant_new_tuple(ptr %gp_tup, i64 2)
  call void @g_variant_builder_add_value(ptr %b_gprops, ptr %v_fie)
  br label %gp_filt_next
gp_filt_next:
  %fi1 = add i64 %fi, 1
  %fmore = icmp ult i64 %fi1, %n_ids
  br i1 %fmore, label %gp_filt_loop, label %gp_filt_done
gp_filt_done:
  call void @g_variant_unref(ptr %c_ids)
  br label %gp_done

gp_unref_all:
  call void @g_variant_unref(ptr %c_ids)
  br label %gp_all_root
gp_all_root:
  %v_ar0 = call ptr @g_variant_new_int32(i32 0)
  %v_arp = call ptr @build_root_props(ptr %gnames)
  store ptr %v_ar0, ptr %gp0, align 8
  store ptr %v_arp, ptr %gp1, align 8
  %v_are = call ptr @g_variant_new_tuple(ptr %gp_tup, i64 2)
  call void @g_variant_builder_add_value(ptr %b_gprops, ptr %v_are)
  %gcntp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 13
  %gcnt = load i32, ptr %gcntp, align 4
  %ghas = icmp sgt i32 %gcnt, 0
  br i1 %ghas, label %gp_loop, label %gp_done
gp_loop:
  %gi = phi i32 [ 0, %gp_all_root ], [ %gi1, %gp_loop ]
  %gi64 = zext i32 %gi to i64
  %gidp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 14, i64 %gi64, i32 0
  %gid = load i32, ptr %gidp, align 4
  %vgid = call ptr @g_variant_new_int32(i32 %gid)
  %vgpr = call ptr @build_item_props(ptr %ud, i32 %gi, ptr %gnames)
  store ptr %vgid, ptr %gp0, align 8
  store ptr %vgpr, ptr %gp1, align 8
  %vge = call ptr @g_variant_new_tuple(ptr %gp_tup, i64 2)
  call void @g_variant_builder_add_value(ptr %b_gprops, ptr %vge)
  %gi1 = add i32 %gi, 1
  %gmore = icmp slt i32 %gi1, %gcnt
  br i1 %gmore, label %gp_loop, label %gp_done
gp_done:
  call void @g_variant_unref(ptr %gnames)
  %v_ga = call ptr @g_variant_builder_end(ptr %b_gprops)
  %r1g = getelementptr [1 x ptr], ptr %ret1, i64 0, i64 0
  store ptr %v_ga, ptr %r1g, align 8
  %v_gres = call ptr @g_variant_new_tuple(ptr %ret1, i64 1)
  call void @g_dbus_method_invocation_return_value(ptr %inv, ptr %v_gres)
  ret void

chk_event:
  %prop = call i32 @lml_str_eq(ptr %method, ptr @s_property)
  %get = icmp ne i32 %prop, 0
  br i1 %get, label %property, label %check_group
property:
  %key_id = call ptr @g_variant_get_child_value(ptr %params, i64 0)
  %id = call i32 @g_variant_get_int32(ptr %key_id)
  call void @g_variant_unref(ptr %key_id)
  %root = icmp eq i32 %id, 0
  br i1 %root, label %get_root, label %get_item
get_root:
  %rp = call ptr @build_root_props(ptr null)
  br label %lookup
get_item:
  %idx = call i32 @find_item_idx(ptr %ud, i32 %id)
  %exists = icmp sge i32 %idx, 0
  br i1 %exists, label %props, label %invalid
props:
  %ip = call ptr @build_item_props(ptr %ud, i32 %idx, ptr null)
  br label %lookup
lookup:
  %dict = phi ptr [ %rp, %get_root ], [ %ip, %props ]
  %name = call ptr @g_variant_get_child_value(ptr %params, i64 1)
  %key = call ptr @g_variant_get_string(ptr %name, ptr null)
  %value = call ptr @g_variant_lookup_value(ptr %dict, ptr %key, ptr null)
  call void @g_variant_unref(ptr %name)
  call void @g_variant_unref(ptr %dict)
  %hit = icmp ne ptr %value, null
  br i1 %hit, label %wrap, label %invalid
wrap:
  %boxed = call ptr @g_variant_new_variant(ptr %value)
  call void @g_variant_unref(ptr %value)
  br label %single
check_group:
  %evs = call i32 @lml_str_eq(ptr %method, ptr @s_events)
  %shows = call i32 @lml_str_eq(ptr %method, ptr @s_shows)
  %either = or i32 %evs, %shows
  %batch = icmp ne i32 %either, 0
  %arg = call ptr @g_variant_get_child_value(ptr %params, i64 0)
  br i1 %batch, label %init, label %one
one:
  %eid = call i32 @g_variant_get_int32(ptr %arg)
  call void @g_variant_unref(ptr %arg)
  %ev = call i32 @lml_str_eq(ptr %method, ptr @s_mm_event)
  %event = icmp ne i32 %ev, 0
  %tuple = select i1 %event, ptr %params, ptr null
  %valid = call i1 @menu_event(ptr %ud, i32 %eid, ptr %tuple)
  br i1 %valid, label %respond, label %invalid
respond:
  br i1 %event, label %unit, label %about
unit:
  call void @g_dbus_method_invocation_return_value(ptr %inv, ptr null)
  ret void
about:
  %no_update = call ptr @g_variant_new_boolean(i32 0)
  br label %single
init:
  %events = icmp ne i32 %evs, 0
  call void @g_variant_builder_init(ptr %b_gprops, ptr @vt_ai)
  %length = call i64 @g_variant_n_children(ptr %arg)
  br label %loop
loop:
  %j = phi i64 [ 0, %init ], [ %next, %step ]
  %end = icmp eq i64 %j, %length
  br i1 %end, label %finish, label %element
element:
  %entry_v = call ptr @g_variant_get_child_value(ptr %arg, i64 %j)
  br i1 %events, label %extract, label %number
extract:
  %ev_id = call ptr @g_variant_get_child_value(ptr %entry_v, i64 0)
  %item = call i32 @g_variant_get_int32(ptr %ev_id)
  call void @g_variant_unref(ptr %ev_id)
  br label %handle
number:
  %num = call i32 @g_variant_get_int32(ptr %entry_v)
  br label %handle
handle:
  %target = phi i32 [ %item, %extract ], [ %num, %number ]
  %args = select i1 %events, ptr %entry_v, ptr null
  %ok = call i1 @menu_event(ptr %ud, i32 %target, ptr %args)
  call void @g_variant_unref(ptr %entry_v)
  %closed = call i32 @g_dbus_connection_is_closed(ptr %conn)
  %alive = icmp eq i32 %closed, 0
  br i1 %alive, label %record, label %finish
record:
  br i1 %ok, label %step, label %error_id
error_id:
  %bad = call ptr @g_variant_new_int32(i32 %target)
  call void @g_variant_builder_add_value(ptr %b_gprops, ptr %bad)
  br label %step
step:
  %next = add i64 %j, 1
  br label %loop
finish:
  call void @g_variant_unref(ptr %arg)
  %errors = call ptr @g_variant_builder_end(ptr %b_gprops)
  br i1 %events, label %single, label %show_group
show_group:
  call void @g_variant_builder_init(ptr %b_children, ptr @vt_ai)
  %updates = call ptr @g_variant_builder_end(ptr %b_children)
  %second = getelementptr ptr, ptr %ret2, i64 1
  store ptr %updates, ptr %ret2
  store ptr %errors, ptr %second
  %pair = call ptr @g_variant_new_tuple(ptr %ret2, i64 2)
  call void @g_dbus_method_invocation_return_value(ptr %inv, ptr %pair)
  ret void
single:
  %out = phi ptr [ %boxed, %wrap ], [ %no_update, %about ], [ %errors, %finish ]
  store ptr %out, ptr %ret1
  %reply = call ptr @g_variant_new_tuple(ptr %ret1, i64 1)
  call void @g_dbus_method_invocation_return_value(ptr %inv, ptr %reply)
  ret void
invalid:
  call void @g_dbus_method_invocation_return_dbus_error(ptr %inv, ptr @s_bad, ptr @s_bad_arg)
  ret void
}

define internal ptr @menu_get_prop(ptr %conn, ptr %sender, ptr %path, ptr %iface, ptr %prop, ptr %err, ptr %ud) nounwind {
entry:
  %b_as = alloca [128 x i8], align 8
  %c1 = call i32 @lml_str_eq(ptr %prop, ptr @s_mp_ver)
  %b1 = icmp ne i32 %c1, 0
  br i1 %b1, label %p_ver, label %chk2
p_ver:
  %v1 = call ptr @g_variant_new_uint32(i32 3)
  %r1 = call ptr @g_variant_ref_sink(ptr %v1)
  ret ptr %r1
chk2:
  %c2 = call i32 @lml_str_eq(ptr %prop, ptr @s_p_status)
  %b2 = icmp ne i32 %c2, 0
  br i1 %b2, label %p_st, label %chk3
p_st:
  %v2 = call ptr @g_variant_new_string(ptr @s_v_normal)
  %r2 = call ptr @g_variant_ref_sink(ptr %v2)
  ret ptr %r2
chk3:
  %c3 = call i32 @lml_str_eq(ptr %prop, ptr @s_mp_dir)
  %b3 = icmp ne i32 %c3, 0
  br i1 %b3, label %p_dir, label %chk4
p_dir:
  %v3 = call ptr @g_variant_new_string(ptr @s_v_ltr)
  %r3 = call ptr @g_variant_ref_sink(ptr %v3)
  ret ptr %r3
chk4:
  %c4 = call i32 @lml_str_eq(ptr %prop, ptr @s_mp_ith)
  %b4 = icmp ne i32 %c4, 0
  br i1 %b4, label %p_ith, label %ret_null
p_ith:
  call void @g_variant_builder_init(ptr %b_as, ptr @vt_as)
  %v4 = call ptr @g_variant_builder_end(ptr %b_as)
  %r4 = call ptr @g_variant_ref_sink(ptr %v4)
  ret ptr %r4
ret_null:
  %q = call i32 @g_dbus_error_quark()
  call void @g_set_error_literal(ptr %err, i32 %q, i32 43, ptr @s_err_unknown_prop)
  ret ptr null
}

; ============================================================================
; StatusNotifierWatcher Registration (auto-recovers on plasmashell restart)
; ============================================================================

define internal void @on_watcher_appeared(ptr %conn, ptr %name, ptr %owner, ptr %ud) nounwind {
entry:
  %arg1 = alloca [1 x ptr], align 8
  %vs = call ptr @g_variant_new_string(ptr @s_sni_path)
  %p0 = getelementptr [1 x ptr], ptr %arg1, i64 0, i64 0
  store ptr %vs, ptr %p0, align 8
  %tup = call ptr @g_variant_new_tuple(ptr %arg1, i64 1)
  call void @g_dbus_connection_call(ptr %conn, ptr @s_watcher_bus, ptr @s_watcher_path, ptr @s_watcher_bus, ptr @s_reg_method, ptr %tup, ptr null, i32 0, i32 5000, ptr null, ptr null, ptr null)
  ret void
}

; ============================================================================
; Public API
; ============================================================================

; API: Create a status notifier with UTF-8 ID and title. Null on failure. Retain callbacks and context until tray_linux_destroy.
define dso_local ptr @lml_tray_linux_create(ptr %id_u8, ptr %title_u8, ptr %on_activate, ptr %on_menu, ptr %userdata) nounwind {
entry:
  %err = alloca ptr, align 8
  store ptr null, ptr %err, align 8
  ; A private message bus connection gives each pair of objects its own
  ; unique bus name. Closing it tells watchers that the item has gone.
  %address = call ptr @g_dbus_address_get_for_bus_sync(i32 2, ptr null, ptr null)
  %available = icmp ne ptr %address, null
  br i1 %available, label %connect, label %ret_null
connect:
  %conn = call ptr @g_dbus_connection_new_for_address_sync(ptr %address, i32 9, ptr null, ptr null, ptr %err)
  call void @g_free(ptr %address)
  %has_err = load ptr, ptr %err, align 8
  %herr = icmp ne ptr %has_err, null
  br i1 %herr, label %clr_e0, label %chk_conn
clr_e0:
  call void @g_error_free(ptr %has_err)
  store ptr null, ptr %err, align 8
  br label %chk_conn
chk_conn:
  %cok = icmp ne ptr %conn, null
  br i1 %cok, label %alloc, label %ret_null

alloc:
  ; Derive the allocation size from the full tray layout.
  %sz_p = getelementptr %struct.LmlTrayLinux, ptr null, i64 1
  %sz = ptrtoint ptr %sz_p to i64
  %tray = call ptr @lml_alloc_zero(i64 %sz)
  %tok = icmp ne ptr %tray, null
  br i1 %tok, label %init_fields, label %fail_conn

init_fields:
  %f0 = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 0
  %f6 = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 6
  %f7 = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 7
  %f8 = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 8
  %f9 = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 9
  %f16 = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 16, i64 0
  %f17 = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 17, i64 0
  %f18 = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 18, i64 0
  store ptr %conn, ptr %f0, align 8
  store i32 1, ptr %f6, align 4
  store ptr %on_activate, ptr %f7, align 8
  store ptr %on_menu, ptr %f8, align 8
  store ptr %userdata, ptr %f9, align 8
  %c1 = call i32 @utf8_copy_safe(ptr %f16, i32 128, ptr %id_u8)
  %c2 = call i32 @utf8_copy_safe(ptr %f17, i32 128, ptr %title_u8)
  %c3 = call i32 @utf8_copy_safe(ptr %f18, i32 256, ptr %title_u8)

  ; Parse introspection XMLs
  %sn = call ptr @g_dbus_node_info_new_for_xml(ptr @s_sni_xml, ptr null)
  %mn = call ptr @g_dbus_node_info_new_for_xml(ptr @s_menu_xml, ptr null)
  %f1 = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 1
  %f2 = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 2
  store ptr %sn, ptr %f1, align 8
  store ptr %mn, ptr %f2, align 8
  %ok_n1 = icmp ne ptr %sn, null
  %ok_n2 = icmp ne ptr %mn, null
  %ok_ns = and i1 %ok_n1, %ok_n2
  br i1 %ok_ns, label %reg_objs, label %fail_destroy

reg_objs:
  ; GDBusNodeInfo.interfaces is at offset 16 (GDBusInterfaceInfo**)
  %sn_ifpp = getelementptr i8, ptr %sn, i64 16
  %sn_ifp = load ptr, ptr %sn_ifpp, align 8
  %sn_if0 = load ptr, ptr %sn_ifp, align 8
  %sreg = call i32 @g_dbus_connection_register_object(ptr %conn, ptr @s_sni_path, ptr %sn_if0, ptr @g_sni_vtable, ptr %tray, ptr null, ptr null)
  %f3 = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 3
  store i32 %sreg, ptr %f3, align 4

  %mn_ifpp = getelementptr i8, ptr %mn, i64 16
  %mn_ifp = load ptr, ptr %mn_ifpp, align 8
  %mn_if0 = load ptr, ptr %mn_ifp, align 8
  %mreg = call i32 @g_dbus_connection_register_object(ptr %conn, ptr @s_menu_path, ptr %mn_if0, ptr @g_menu_vtable, ptr %tray, ptr null, ptr null)
  %f4 = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 4
  store i32 %mreg, ptr %f4, align 4

  %ok_r1 = icmp ne i32 %sreg, 0
  %ok_r2 = icmp ne i32 %mreg, 0
  %ok_reg = and i1 %ok_r1, %ok_r2
  br i1 %ok_reg, label %watch_nm, label %fail_destroy

watch_nm:
  ; Watch org.kde.StatusNotifierWatcher for initial registration and restarts
  %wid = call i32 @g_bus_watch_name_on_connection(ptr %conn, ptr @s_watcher_bus, i32 0, ptr @on_watcher_appeared, ptr null, ptr %tray, ptr null)
  %f5 = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 5
  store i32 %wid, ptr %f5, align 4
  ret ptr %tray

fail_destroy:
  call void @lml_tray_linux_destroy(ptr %tray)
  ret ptr null
fail_conn:
  call i32 @g_dbus_connection_close_sync(ptr %conn, ptr null, ptr null)
  call void @g_object_unref(ptr %conn)
  ret ptr null
ret_null:
  ret ptr null
}

; Sets icon pixmap (width x height, ARGB32 big-endian / network byte order) and emits NewIcon.
; API: Supply width × height pixels in big-endian ARGB byte order. This is not native little-endian u32 memory order.
define dso_local void @lml_tray_linux_set_icon_argb_be(ptr %tray, i32 %w, i32 %h, ptr %pixels) nounwind {
entry:
  %ok_t = icmp ne ptr %tray, null
  %ok_w = icmp sgt i32 %w, 0
  %ok_h = icmp sgt i32 %h, 0
  %ok_p = icmp ne ptr %pixels, null
  %a1 = and i1 %ok_t, %ok_w
  %a2 = and i1 %ok_h, %ok_p
  %ok = and i1 %a1, %a2
  br i1 %ok, label %upd, label %done
upd:
  %w64 = sext i32 %w to i64
  %h64 = sext i32 %h to i64
  %wh = mul i64 %w64, %h64
  %bytes = mul i64 %wh, 4
  %limit = icmp ule i64 %bytes, 16777216
  %width = icmp ule i32 %w, 2048
  %height = icmp ule i32 %h, 2048
  %dims = and i1 %width, %height
  %fits = and i1 %dims, %limit
  br i1 %fits, label %allocate, label %done
allocate:
  %buf = call ptr @lml_alloc_zero(i64 %bytes)
  %bok = icmp ne ptr %buf, null
  br i1 %bok, label %copy, label %done
copy:
  %cm = call ptr @memcpy(ptr %buf, ptr %pixels, i64 %bytes)
  %pp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 12
  %old = load ptr, ptr %pp, align 8
  call void @lml_free(ptr %old)
  %wp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 10
  %hp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 11
  store i32 %w, ptr %wp, align 4
  store i32 %h, ptr %hp, align 4
  store ptr %buf, ptr %pp, align 8
  %cp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 0
  %conn = load ptr, ptr %cp, align 8
  %hc = icmp ne ptr %conn, null
  br i1 %hc, label %emit, label %done
emit:
  %em = call i32 @g_dbus_connection_emit_signal(ptr %conn, ptr null, ptr @s_sni_path, ptr @s_sni_iface, ptr @s_sig_new_icon, ptr null, ptr null)
  br label %done
done:
  ret void
}

; API: Update a live notifier's tooltip from terminated UTF-8 text. Use the desktop event thread.
define dso_local void @lml_tray_linux_set_tooltip(ptr %tray, ptr %tip_u8) nounwind {
entry:
  %ok1 = icmp ne ptr %tray, null
  %ok2 = icmp ne ptr %tip_u8, null
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %upd, label %done
upd:
  %tp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 18, i64 0
  %same = call i32 @lml_str_eq(ptr %tp, ptr %tip_u8)
  %is_same = icmp ne i32 %same, 0
  br i1 %is_same, label %done, label %store_tip
store_tip:
  %c = call i32 @utf8_copy_safe(ptr %tp, i32 256, ptr %tip_u8)
  %cp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 0
  %conn = load ptr, ptr %cp, align 8
  %hc = icmp ne ptr %conn, null
  br i1 %hc, label %emit, label %done
emit:
  %em = call i32 @g_dbus_connection_emit_signal(ptr %conn, ptr null, ptr @s_sni_path, ptr @s_sni_iface, ptr @s_sig_new_tip, ptr null, ptr null)
  br label %done
done:
  ret void
}

; Replaces menu items (max 16) and emits DBusMenu LayoutUpdated.
; API: Replace the menu using count LmlTrayMenuItem records. Keep callbacks and their targets valid while installed.
define dso_local void @lml_tray_linux_set_menu(ptr %tray, i32 %count, ptr %items) nounwind {
entry:
  %sig_t = alloca [2 x ptr], align 8
  %ok_t = icmp ne ptr %tray, null
  br i1 %ok_t, label %clamp, label %done
clamp:
  %has_items = icmp ne ptr %items, null
  %c_in = select i1 %has_items, i32 %count, i32 0
  %neg = icmp slt i32 %c_in, 0
  %c0 = select i1 %neg, i32 0, i32 %c_in
  %over = icmp sgt i32 %c0, 16
  %n = select i1 %over, i32 16, i32 %c0
  br label %validate
validate:
  %vi = phi i32 [ 0, %clamp ], [ %vi1, %unique ]
  %end = icmp eq i32 %vi, %n
  br i1 %end, label %apply, label %check_id
check_id:
  %item = getelementptr %struct.LmlTrayMenuItem, ptr %items, i32 %vi
  %id = load i32, ptr %item
  %root = icmp eq i32 %id, 0
  br i1 %root, label %done, label %scan
scan:
  %j = phi i32 [ 0, %check_id ], [ %j1, %compare ]
  %all = icmp eq i32 %j, %vi
  br i1 %all, label %unique, label %compare
compare:
  %other = getelementptr %struct.LmlTrayMenuItem, ptr %items, i32 %j
  %prior = load i32, ptr %other
  %dup = icmp eq i32 %prior, %id
  %j1 = add i32 %j, 1
  br i1 %dup, label %done, label %scan
unique:
  %vi1 = add i32 %vi, 1
  br label %validate
apply:
  %cntp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 13
  store i32 %n, ptr %cntp, align 4
  %any = icmp sgt i32 %n, 0
  br i1 %any, label %loop, label %bump_rev
loop:
  %i = phi i32 [ 0, %apply ], [ %i1, %next ]
  %i64 = zext i32 %i to i64
  %s_id = getelementptr %struct.LmlTrayMenuItem, ptr %items, i64 %i64, i32 0
  %s_sep = getelementptr %struct.LmlTrayMenuItem, ptr %items, i64 %i64, i32 1
  %s_lbl = getelementptr %struct.LmlTrayMenuItem, ptr %items, i64 %i64, i32 2
  %idv = load i32, ptr %s_id, align 4
  %sepv = load i32, ptr %s_sep, align 4
  %lblp = load ptr, ptr %s_lbl, align 8
  %d_id = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 14, i64 %i64, i32 0
  %d_sep = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 14, i64 %i64, i32 1
  %d_lbl = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 15, i64 %i64, i64 0
  store i32 %idv, ptr %d_id, align 4
  store i32 %sepv, ptr %d_sep, align 4
  %has_l = icmp ne ptr %lblp, null
  br i1 %has_l, label %cp_l, label %clr_l
cp_l:
  %cl = call i32 @utf8_copy_safe(ptr %d_lbl, i32 128, ptr %lblp)
  br label %next
clr_l:
  store i8 0, ptr %d_lbl, align 1
  br label %next
next:
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, %n
  br i1 %more, label %loop, label %bump_rev
bump_rev:
  %revp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 6
  %r0 = load i32, ptr %revp, align 4
  %r1 = add i32 %r0, 1
  store i32 %r1, ptr %revp, align 4
  %cp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 0
  %conn = load ptr, ptr %cp, align 8
  %hc = icmp ne ptr %conn, null
  br i1 %hc, label %emit, label %done
emit:
  %vr = call ptr @g_variant_new_uint32(i32 %r1)
  %vp = call ptr @g_variant_new_int32(i32 0)
  %t0 = getelementptr [2 x ptr], ptr %sig_t, i64 0, i64 0
  %t1 = getelementptr [2 x ptr], ptr %sig_t, i64 0, i64 1
  store ptr %vr, ptr %t0, align 8
  store ptr %vp, ptr %t1, align 8
  %vt = call ptr @g_variant_new_tuple(ptr %sig_t, i64 2)
  %em = call i32 @g_dbus_connection_emit_signal(ptr %conn, ptr null, ptr @s_menu_path, ptr @s_menu_iface, ptr @s_sig_layout, ptr %vt, ptr null)
  br label %done
done:
  ret void
}

; API: Install a scroll callback for the notifier. Keep the callback live for as long as it is registered.
define dso_local void @lml_tray_linux_set_scroll_callback(ptr %tray, ptr %on_scroll_cb) nounwind {
entry:
  %ok = icmp ne ptr %tray, null
  br i1 %ok, label %set, label %done
set:
  %p = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 19
  store ptr %on_scroll_cb, ptr %p, align 8
  br label %done
done:
  ret void
}

; API: Unregister the notifier and release its owned state. No operations may race destruction.
define dso_local void @lml_tray_linux_destroy(ptr %tray) nounwind {
entry:
  %ok = icmp ne ptr %tray, null
  br i1 %ok, label %clean, label %done
clean:
  %cp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 0
  %conn = load ptr, ptr %cp, align 8
  %wp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 5
  %wid = load i32, ptr %wp, align 4
  %has_w = icmp ne i32 %wid, 0
  br i1 %has_w, label %unwatch, label %chk_reg
unwatch:
  call void @g_bus_unwatch_name(i32 %wid)
  br label %chk_reg
chk_reg:
  %hc = icmp ne ptr %conn, null
  br i1 %hc, label %unreg, label %free_nodes
unreg:
  %sp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 3
  %sid = load i32, ptr %sp, align 4
  %hs = icmp ne i32 %sid, 0
  br i1 %hs, label %un_s, label %chk_m
un_s:
  %u1 = call i32 @g_dbus_connection_unregister_object(ptr %conn, i32 %sid)
  br label %chk_m
chk_m:
  %mp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 4
  %mid = load i32, ptr %mp, align 4
  %hm = icmp ne i32 %mid, 0
  br i1 %hm, label %un_m, label %unref_c
un_m:
  %u2 = call i32 @g_dbus_connection_unregister_object(ptr %conn, i32 %mid)
  br label %unref_c
unref_c:
  call i32 @g_dbus_connection_close_sync(ptr %conn, ptr null, ptr null)
  call void @g_object_unref(ptr %conn)
  br label %free_nodes
free_nodes:
  %snp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 1
  %sn = load ptr, ptr %snp, align 8
  %hsn = icmp ne ptr %sn, null
  br i1 %hsn, label %un_sn, label %chk_mn
un_sn:
  call void @g_dbus_node_info_unref(ptr %sn)
  br label %chk_mn
chk_mn:
  %mnp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 2
  %mn = load ptr, ptr %mnp, align 8
  %hmn = icmp ne ptr %mn, null
  br i1 %hmn, label %un_mn, label %free_px
un_mn:
  call void @g_dbus_node_info_unref(ptr %mn)
  br label %free_px
free_px:
  %pxp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 12
  %px = load ptr, ptr %pxp, align 8
  call void @lml_free(ptr %px)
  call void @lml_free(ptr %tray)
  br label %done
done:
  ret void
}

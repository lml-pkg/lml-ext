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
declare ptr @g_bus_get_sync(i32, ptr, ptr)
declare void @g_object_unref(ptr)
declare void @g_error_free(ptr)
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
declare ptr @g_variant_get_child_value(ptr, i64)
declare i32 @g_variant_get_int32(ptr)
declare ptr @g_variant_get_string(ptr, ptr)
declare i64 @g_variant_n_children(ptr)
declare ptr @g_variant_ref_sink(ptr)
declare void @g_variant_unref(ptr)

; Introspection XMLs
@s_sni_xml = private unnamed_addr constant [1431 x i8] c"<node><interface name='org.kde.StatusNotifierItem'><property name='Category' type='s' access='read'/><property name='Id' type='s' access='read'/><property name='Title' type='s' access='read'/><property name='Status' type='s' access='read'/><property name='WindowId' type='u' access='read'/><property name='IconName' type='s' access='read'/><property name='IconPixmap' type='a(iiay)' access='read'/><property name='OverlayIconName' type='s' access='read'/><property name='OverlayIconPixmap' type='a(iiay)' access='read'/><property name='AttentionIconName' type='s' access='read'/><property name='AttentionIconPixmap' type='a(iiay)' access='read'/><property name='ToolTip' type='(sa(iiay)ss)' access='read'/><property name='ItemIsMenu' type='b' access='read'/><property name='Menu' type='o' access='read'/><method name='Activate'><arg name='x' type='i' direction='in'/><arg name='y' type='i' direction='in'/></method><method name='SecondaryActivate'><arg name='x' type='i' direction='in'/><arg name='y' type='i' direction='in'/></method><method name='ContextMenu'><arg name='x' type='i' direction='in'/><arg name='y' type='i' direction='in'/></method><method name='Scroll'><arg name='delta' type='i' direction='in'/><arg name='orientation' type='s' direction='in'/></method><signal name='NewTitle'/><signal name='NewIcon'/><signal name='NewToolTip'/><signal name='NewStatus'><arg name='status' type='s'/></signal></interface></node>\00", align 1
@s_menu_xml = private unnamed_addr constant [1181 x i8] c"<node><interface name='com.canonical.dbusmenu'><property name='Version' type='u' access='read'/><property name='Status' type='s' access='read'/><property name='TextDirection' type='s' access='read'/><property name='IconThemePath' type='as' access='read'/><method name='GetLayout'><arg name='parentId' type='i' direction='in'/><arg name='recursionDepth' type='i' direction='in'/><arg name='propertyNames' type='as' direction='in'/><arg name='revision' type='u' direction='out'/><arg name='layout' type='(ia{sv}av)' direction='out'/></method><method name='GetGroupProperties'><arg name='ids' type='ai' direction='in'/><arg name='propertyNames' type='as' direction='in'/><arg name='properties' type='a(ia{sv})' direction='out'/></method><method name='Event'><arg name='id' type='i' direction='in'/><arg name='eventId' type='s' direction='in'/><arg name='data' type='v' direction='in'/><arg name='timestamp' type='u' direction='in'/></method><method name='AboutToShow'><arg name='id' type='i' direction='in'/><arg name='needUpdate' type='b' direction='out'/></method><signal name='LayoutUpdated'><arg name='revision' type='u'/><arg name='parent' type='i'/></signal></interface></node>\00", align 1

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
@s_mm_about = private unnamed_addr constant [12 x i8] c"AboutToShow\00", align 1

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
@vt_as = private unnamed_addr constant [3 x i8] c"as\00", align 1
@vt_av = private unnamed_addr constant [3 x i8] c"av\00", align 1
@vt_asv = private unnamed_addr constant [6 x i8] c"a{sv}\00", align 1
@vt_pixmap = private unnamed_addr constant [8 x i8] c"a(iiay)\00", align 1
@vt_gprops = private unnamed_addr constant [10 x i8] c"a(ia{sv})\00", align 1

; VTables (constant static structs)
@g_sni_vtable = private constant %struct.GDBusVTable {
  ptr @sni_method_call, ptr @sni_get_prop, ptr null, [8 x ptr] zeroinitializer
}, align 8
@g_menu_vtable = private constant %struct.GDBusVTable {
  ptr @menu_method_call, ptr @menu_get_prop, ptr null, [8 x ptr] zeroinitializer
}, align 8

; ============================================================================
; GVariant Builders
; ============================================================================

define internal void @dict_add_str(ptr %builder, ptr %key, ptr %val) minsize optsize nounwind {
entry:
  %vk = call ptr @g_variant_new_string(ptr %key)
  %vs = call ptr @g_variant_new_string(ptr %val)
  %vv = call ptr @g_variant_new_variant(ptr %vs)
  %de = call ptr @g_variant_new_dict_entry(ptr %vk, ptr %vv)
  call void @g_variant_builder_add_value(ptr %builder, ptr %de)
  ret void
}

define internal void @dict_add_bool(ptr %builder, ptr %key, i32 %val) minsize optsize nounwind {
entry:
  %vk = call ptr @g_variant_new_string(ptr %key)
  %vb = call ptr @g_variant_new_boolean(i32 %val)
  %vv = call ptr @g_variant_new_variant(ptr %vb)
  %de = call ptr @g_variant_new_dict_entry(ptr %vk, ptr %vv)
  call void @g_variant_builder_add_value(ptr %builder, ptr %de)
  ret void
}

define internal ptr @build_empty_pixmap_array() minsize optsize nounwind {
entry:
  %b = alloca [128 x i8], align 8
  call void @g_variant_builder_init(ptr %b, ptr @vt_pixmap)
  %v = call ptr @g_variant_builder_end(ptr %b)
  ret ptr %v
}

define internal ptr @build_icon_pixmap_array(ptr %tray) minsize optsize nounwind {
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

define internal ptr @build_item_props(ptr %tray, i32 %idx) minsize optsize nounwind {
entry:
  %b = alloca [128 x i8], align 8
  call void @g_variant_builder_init(ptr %b, ptr @vt_asv)
  %i64 = zext i32 %idx to i64
  %sp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 14, i64 %i64, i32 1
  %is_sep = load i32, ptr %sp, align 4
  %sep_b = icmp ne i32 %is_sep, 0
  br i1 %sep_b, label %mk_sep, label %mk_norm
mk_sep:
  call void @dict_add_str(ptr %b, ptr @s_v_type, ptr @s_v_sep)
  call void @dict_add_bool(ptr %b, ptr @s_v_visible, i32 1)
  br label %done
mk_norm:
  %lbl_p = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 15, i64 %i64, i64 0
  call void @dict_add_str(ptr %b, ptr @s_v_label, ptr %lbl_p)
  call void @dict_add_bool(ptr %b, ptr @s_v_enabled, i32 1)
  call void @dict_add_bool(ptr %b, ptr @s_v_visible, i32 1)
  br label %done
done:
  %v = call ptr @g_variant_builder_end(ptr %b)
  ret ptr %v
}

; ============================================================================
; StatusNotifierItem D-Bus Handlers
; ============================================================================

define internal void @sni_method_call(ptr %conn, ptr %sender, ptr %path, ptr %iface, ptr %method, ptr %params, ptr %inv, ptr %ud) minsize optsize nounwind {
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
  br i1 %scr_b, label %do_scr, label %reply
do_scr:
  %scbp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 19
  %scb = load ptr, ptr %scbp, align 8
  %has_scb = icmp ne ptr %scb, null
  br i1 %has_scb, label %parse_scr, label %reply
parse_scr:
  %nc = call i64 @g_variant_n_children(ptr %params)
  %has2 = icmp uge i64 %nc, 2
  br i1 %has2, label %read_scr, label %reply
read_scr:
  %c0 = call ptr @g_variant_get_child_value(ptr %params, i64 0)
  %c1 = call ptr @g_variant_get_child_value(ptr %params, i64 1)
  %delta = call i32 @g_variant_get_int32(ptr %c0)
  %os = call ptr @g_variant_get_string(ptr %c1, ptr null)
  %b0 = load i8, ptr %os, align 1
  call void @g_variant_unref(ptr %c0)
  call void @g_variant_unref(ptr %c1)
  %is_lh = icmp eq i8 %b0, 104 ; 'h'
  %is_uh = icmp eq i8 %b0, 72  ; 'H'
  %is_h = or i1 %is_lh, %is_uh
  %is_v = xor i1 %is_h, true
  %vert_i = zext i1 %is_v to i32
  %sudp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 9
  %suser = load ptr, ptr %sudp, align 8
  call void %scb(i32 %delta, i32 %vert_i, ptr %suser)
  br label %reply
reply:
  call void @g_dbus_method_invocation_return_value(ptr %inv, ptr null)
  ret void
}

define internal ptr @sni_get_prop(ptr %conn, ptr %sender, ptr %path, ptr %iface, ptr %prop, ptr %err, ptr %ud) minsize optsize nounwind {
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
  %v2 = call ptr @g_variant_new_string(ptr %idp)
  %r2 = call ptr @g_variant_ref_sink(ptr %v2)
  ret ptr %r2
chk3:
  %c3 = call i32 @lml_str_eq(ptr %prop, ptr @s_p_title)
  %b3 = icmp ne i32 %c3, 0
  br i1 %b3, label %p_title, label %chk4
p_title:
  %tp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 17, i64 0
  %v3 = call ptr @g_variant_new_string(ptr %tp)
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
  %v5 = call ptr @g_variant_new_uint32(i32 0)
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
  %t_title = call ptr @g_variant_new_string(ptr %tip_p)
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
  ret ptr null
}

; ============================================================================
; com.canonical.dbusmenu D-Bus Handlers
; ============================================================================

define internal void @menu_method_call(ptr %conn, ptr %sender, ptr %path, ptr %iface, ptr %method, ptr %params, ptr %inv, ptr %ud) minsize optsize nounwind {
entry:
  %b_root_props = alloca [128 x i8], align 8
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
  ; Build root properties: {"children-display": <"submenu">}
  call void @g_variant_builder_init(ptr %b_root_props, ptr @vt_asv)
  call void @dict_add_str(ptr %b_root_props, ptr @s_v_chdisp, ptr @s_v_submenu)
  %v_rprops = call ptr @g_variant_builder_end(ptr %b_root_props)

  ; Build children array av
  call void @g_variant_builder_init(ptr %b_children, ptr @vt_av)
  %cntp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 13
  %cnt = load i32, ptr %cntp, align 4
  %has_it = icmp sgt i32 %cnt, 0
  br i1 %has_it, label %it_loop, label %finish_layout

it_loop:
  %i = phi i32 [ 0, %do_layout ], [ %i1, %it_loop ]
  %i64 = zext i32 %i to i64
  %idp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 14, i64 %i64, i32 0
  %item_id = load i32, ptr %idp, align 4
  %vid = call ptr @g_variant_new_int32(i32 %item_id)
  %vpr = call ptr @build_item_props(ptr %ud, i32 %i)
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
  %v_ch = call ptr @g_variant_builder_end(ptr %b_children)
  %v_zero = call ptr @g_variant_new_int32(i32 0)
  %rt0 = getelementptr [3 x ptr], ptr %root_tup, i64 0, i64 0
  %rt1 = getelementptr [3 x ptr], ptr %root_tup, i64 0, i64 1
  %rt2 = getelementptr [3 x ptr], ptr %root_tup, i64 0, i64 2
  store ptr %v_zero, ptr %rt0, align 8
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
  %gcntp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 13
  %gcnt = load i32, ptr %gcntp, align 4
  %ghas = icmp sgt i32 %gcnt, 0
  br i1 %ghas, label %gp_loop, label %gp_done
gp_loop:
  %gi = phi i32 [ 0, %do_group ], [ %gi1, %gp_loop ]
  %gi64 = zext i32 %gi to i64
  %gidp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 14, i64 %gi64, i32 0
  %gid = load i32, ptr %gidp, align 4
  %vgid = call ptr @g_variant_new_int32(i32 %gid)
  %vgpr = call ptr @build_item_props(ptr %ud, i32 %gi)
  %gp0 = getelementptr [2 x ptr], ptr %gp_tup, i64 0, i64 0
  %gp1 = getelementptr [2 x ptr], ptr %gp_tup, i64 0, i64 1
  store ptr %vgid, ptr %gp0, align 8
  store ptr %vgpr, ptr %gp1, align 8
  %vge = call ptr @g_variant_new_tuple(ptr %gp_tup, i64 2)
  call void @g_variant_builder_add_value(ptr %b_gprops, ptr %vge)
  %gi1 = add i32 %gi, 1
  %gmore = icmp slt i32 %gi1, %gcnt
  br i1 %gmore, label %gp_loop, label %gp_done
gp_done:
  %v_ga = call ptr @g_variant_builder_end(ptr %b_gprops)
  %r1g = getelementptr [1 x ptr], ptr %ret1, i64 0, i64 0
  store ptr %v_ga, ptr %r1g, align 8
  %v_gres = call ptr @g_variant_new_tuple(ptr %ret1, i64 1)
  call void @g_dbus_method_invocation_return_value(ptr %inv, ptr %v_gres)
  ret void

chk_event:
  %m3 = call i32 @lml_str_eq(ptr %method, ptr @s_mm_event)
  %b3 = icmp ne i32 %m3, 0
  br i1 %b3, label %do_event, label %chk_about

do_event:
  %c_id = call ptr @g_variant_get_child_value(ptr %params, i64 0)
  %c_ev = call ptr @g_variant_get_child_value(ptr %params, i64 1)
  %ev_id = call i32 @g_variant_get_int32(ptr %c_id)
  %ev_str = call ptr @g_variant_get_string(ptr %c_ev, ptr null)
  %is_clk = call i32 @lml_str_eq(ptr %ev_str, ptr @s_v_clicked)
  call void @g_variant_unref(ptr %c_id)
  call void @g_variant_unref(ptr %c_ev)
  %clk_b = icmp ne i32 %is_clk, 0
  br i1 %clk_b, label %fire_menu, label %ev_reply
fire_menu:
  %mcbp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 8
  %mcb = load ptr, ptr %mcbp, align 8
  %has_mcb = icmp ne ptr %mcb, null
  br i1 %has_mcb, label %invoke_mcb, label %ev_reply
invoke_mcb:
  %mudp = getelementptr %struct.LmlTrayLinux, ptr %ud, i64 0, i32 9
  %muser = load ptr, ptr %mudp, align 8
  call void %mcb(i32 %ev_id, ptr %muser)
  br label %ev_reply
ev_reply:
  call void @g_dbus_method_invocation_return_value(ptr %inv, ptr null)
  ret void

chk_about:
  %m4 = call i32 @lml_str_eq(ptr %method, ptr @s_mm_about)
  %b4 = icmp ne i32 %m4, 0
  br i1 %b4, label %do_about, label %def_reply
do_about:
  %v_f = call ptr @g_variant_new_boolean(i32 0)
  %r1a = getelementptr [1 x ptr], ptr %ret1, i64 0, i64 0
  store ptr %v_f, ptr %r1a, align 8
  %v_ares = call ptr @g_variant_new_tuple(ptr %ret1, i64 1)
  call void @g_dbus_method_invocation_return_value(ptr %inv, ptr %v_ares)
  ret void

def_reply:
  call void @g_dbus_method_invocation_return_value(ptr %inv, ptr null)
  ret void
}

define internal ptr @menu_get_prop(ptr %conn, ptr %sender, ptr %path, ptr %iface, ptr %prop, ptr %err, ptr %ud) minsize optsize nounwind {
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
  ret ptr null
}

; ============================================================================
; StatusNotifierWatcher Registration (auto-recovers on plasmashell restart)
; ============================================================================

define internal void @on_watcher_appeared(ptr %conn, ptr %name, ptr %owner, ptr %ud) minsize optsize nounwind {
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

define dso_local ptr @lml_tray_linux_create(ptr %id_u8, ptr %title_u8, ptr %on_activate, ptr %on_menu, ptr %userdata) minsize optsize nounwind {
entry:
  %err = alloca ptr, align 8
  store ptr null, ptr %err, align 8
  %conn = call ptr @g_bus_get_sync(i32 2, ptr null, ptr %err) ; G_BUS_TYPE_SESSION = 2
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
  ; sizeof(%struct.LmlTrayLinux) = 8*3 + 4*4 + 8*3 + 4+4+8 + 4 + (pad4) + 16*16 + 16*128 + 128 + 128 + 256
  ; Use safe over-allocated size via GEP from null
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
  %c1 = call i32 @lml_str_copy(ptr %f16, i32 128, ptr %id_u8)
  %c2 = call i32 @lml_str_copy(ptr %f17, i32 128, ptr %title_u8)
  %c3 = call i32 @lml_str_copy(ptr %f18, i32 256, ptr %title_u8)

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

  ; Watch org.kde.StatusNotifierWatcher for initial registration and restarts
  %wid = call i32 @g_bus_watch_name_on_connection(ptr %conn, ptr @s_watcher_bus, i32 0, ptr @on_watcher_appeared, ptr null, ptr %tray, ptr null)
  %f5 = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 5
  store i32 %wid, ptr %f5, align 4
  ret ptr %tray

fail_destroy:
  call void @lml_tray_linux_destroy(ptr %tray)
  ret ptr null
fail_conn:
  call void @g_object_unref(ptr %conn)
  ret ptr null
ret_null:
  ret ptr null
}

; Sets icon pixmap (width x height, ARGB32 big-endian / network byte order) and emits NewIcon.
define dso_local void @lml_tray_linux_set_icon_argb_be(ptr %tray, i32 %w, i32 %h, ptr %pixels) minsize optsize nounwind {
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

define dso_local void @lml_tray_linux_set_tooltip(ptr %tray, ptr %tip_u8) minsize optsize nounwind {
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
  %c = call i32 @lml_str_copy(ptr %tp, i32 256, ptr %tip_u8)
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
define dso_local void @lml_tray_linux_set_menu(ptr %tray, i32 %count, ptr %items) minsize optsize nounwind {
entry:
  %sig_t = alloca [2 x ptr], align 8
  %ok_t = icmp ne ptr %tray, null
  br i1 %ok_t, label %clamp, label %done
clamp:
  %neg = icmp slt i32 %count, 0
  %c0 = select i1 %neg, i32 0, i32 %count
  %over = icmp sgt i32 %c0, 16
  %n = select i1 %over, i32 16, i32 %c0
  %cntp = getelementptr %struct.LmlTrayLinux, ptr %tray, i64 0, i32 13
  store i32 %n, ptr %cntp, align 4
  %any = icmp sgt i32 %n, 0
  br i1 %any, label %loop, label %bump_rev
loop:
  %i = phi i32 [ 0, %clamp ], [ %i1, %next ]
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
  %cl = call i32 @lml_str_copy(ptr %d_lbl, i32 128, ptr %lblp)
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

define dso_local void @lml_tray_linux_set_scroll_cb(ptr %tray, ptr %on_scroll_cb) minsize optsize nounwind {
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

define dso_local void @lml_tray_linux_destroy(ptr %tray) minsize optsize nounwind {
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

; lml-ext/secret (Linux backend) -- freedesktop Secret Service (org.freedesktop.secrets)
; client over GDBus (KWallet / GNOME Keyring).

; lml/core imports
declare ptr @memcpy(ptr, ptr, i64)
declare i32 @lml_str_len(ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)

; GLib / GIO / GDBus imports
declare ptr @g_bus_get_sync(i32, ptr, ptr)
declare void @g_object_unref(ptr)
declare ptr @g_dbus_connection_call_sync(ptr, ptr, ptr, ptr, ptr, ptr, ptr, i32, i32, ptr, ptr)
declare ptr @g_variant_new_string(ptr)
declare ptr @g_variant_new_object_path(ptr)
declare ptr @g_variant_new_boolean(i32)
declare ptr @g_variant_new_variant(ptr)
declare ptr @g_variant_new_tuple(ptr, i64)
declare ptr @g_variant_new_dict_entry(ptr, ptr)
declare ptr @g_variant_new_fixed_array(ptr, ptr, i64, i64)
declare void @g_variant_builder_init(ptr, ptr)
declare void @g_variant_builder_add_value(ptr, ptr)
declare ptr @g_variant_builder_end(ptr)
declare i64 @g_variant_n_children(ptr)
declare ptr @g_variant_get_child_value(ptr, i64)
declare ptr @g_variant_get_string(ptr, ptr)
declare ptr @g_variant_get_fixed_array(ptr, ptr, i64)
declare void @g_variant_unref(ptr)

@s_ss_bus = private unnamed_addr constant [24 x i8] c"org.freedesktop.secrets\00", align 1
@s_ss_path = private unnamed_addr constant [25 x i8] c"/org/freedesktop/secrets\00", align 1
@s_ss_def_col = private unnamed_addr constant [41 x i8] c"/org/freedesktop/secrets/aliases/default\00", align 1
@s_ss_if_svc = private unnamed_addr constant [31 x i8] c"org.freedesktop.Secret.Service\00", align 1
@s_ss_if_col = private unnamed_addr constant [34 x i8] c"org.freedesktop.Secret.Collection\00", align 1
@s_ss_if_item = private unnamed_addr constant [28 x i8] c"org.freedesktop.Secret.Item\00", align 1
@s_ss_if_sess = private unnamed_addr constant [31 x i8] c"org.freedesktop.Secret.Session\00", align 1
@s_ss_m_open = private unnamed_addr constant [12 x i8] c"OpenSession\00", align 1
@s_ss_m_search = private unnamed_addr constant [12 x i8] c"SearchItems\00", align 1
@s_ss_m_unlock = private unnamed_addr constant [7 x i8] c"Unlock\00", align 1
@s_ss_m_getsec = private unnamed_addr constant [11 x i8] c"GetSecrets\00", align 1
@s_ss_m_create = private unnamed_addr constant [11 x i8] c"CreateItem\00", align 1
@s_ss_m_delete = private unnamed_addr constant [7 x i8] c"Delete\00", align 1
@s_ss_m_close = private unnamed_addr constant [6 x i8] c"Close\00", align 1
@s_ss_plain = private unnamed_addr constant [6 x i8] c"plain\00", align 1
@s_ss_empty = private unnamed_addr constant [1 x i8] c"\00", align 1
@s_ss_mime = private unnamed_addr constant [11 x i8] c"text/plain\00", align 1
@s_ss_k_svc = private unnamed_addr constant [8 x i8] c"service\00", align 1
@s_ss_k_acc = private unnamed_addr constant [8 x i8] c"account\00", align 1
@s_ss_p_lbl = private unnamed_addr constant [34 x i8] c"org.freedesktop.Secret.Item.Label\00", align 1
@s_ss_p_att = private unnamed_addr constant [39 x i8] c"org.freedesktop.Secret.Item.Attributes\00", align 1
@vt_ss_y = private unnamed_addr constant [2 x i8] c"y\00", align 1
@vt_ss_ao = private unnamed_addr constant [3 x i8] c"ao\00", align 1
@vt_ss_ass = private unnamed_addr constant [6 x i8] c"a{ss}\00", align 1
@vt_ss_asv = private unnamed_addr constant [6 x i8] c"a{sv}\00", align 1

define internal ptr @ss_build_attrs(ptr %service_u8, ptr %account_u8) minsize optsize nounwind {
entry:
  %b = alloca [128 x i8], align 8
  call void @g_variant_builder_init(ptr %b, ptr @vt_ss_ass)
  %k1 = call ptr @g_variant_new_string(ptr @s_ss_k_svc)
  %v1 = call ptr @g_variant_new_string(ptr %service_u8)
  %d1 = call ptr @g_variant_new_dict_entry(ptr %k1, ptr %v1)
  call void @g_variant_builder_add_value(ptr %b, ptr %d1)
  %k2 = call ptr @g_variant_new_string(ptr @s_ss_k_acc)
  %v2 = call ptr @g_variant_new_string(ptr %account_u8)
  %d2 = call ptr @g_variant_new_dict_entry(ptr %k2, ptr %v2)
  call void @g_variant_builder_add_value(ptr %b, ptr %d2)
  %res = call ptr @g_variant_builder_end(ptr %b)
  ret ptr %res
}

define internal i32 @ss_open_session(ptr %conn, ptr %out_sess, i32 %cap) minsize optsize nounwind {
entry:
  %args = alloca [2 x ptr], align 8
  %va = call ptr @g_variant_new_string(ptr @s_ss_plain)
  %ve = call ptr @g_variant_new_string(ptr @s_ss_empty)
  %vv = call ptr @g_variant_new_variant(ptr %ve)
  %a0 = getelementptr [2 x ptr], ptr %args, i64 0, i64 0
  %a1 = getelementptr [2 x ptr], ptr %args, i64 0, i64 1
  store ptr %va, ptr %a0, align 8
  store ptr %vv, ptr %a1, align 8
  %tup = call ptr @g_variant_new_tuple(ptr %args, i64 2)
  %rep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_ss_bus, ptr @s_ss_path, ptr @s_ss_if_svc, ptr @s_ss_m_open, ptr %tup, ptr null, i32 0, i32 3000, ptr null, ptr null)
  %ok = icmp ne ptr %rep, null
  br i1 %ok, label %extract, label %ret0
extract:
  %cs = call ptr @g_variant_get_child_value(ptr %rep, i64 1)
  %sp = call ptr @g_variant_get_string(ptr %cs, ptr null)
  %cp = call i32 @lml_str_copy(ptr %out_sess, i32 %cap, ptr %sp)
  call void @g_variant_unref(ptr %cs)
  call void @g_variant_unref(ptr %rep)
  %pos = icmp sgt i32 %cp, 0
  %r = zext i1 %pos to i32
  ret i32 %r
ret0:
  ret i32 0
}

define internal void @ss_close_session(ptr %conn, ptr %sess_path) minsize optsize nounwind {
entry:
  %rep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_ss_bus, ptr %sess_path, ptr @s_ss_if_sess, ptr @s_ss_m_close, ptr null, ptr null, i32 0, i32 1000, ptr null, ptr null)
  %ok = icmp ne ptr %rep, null
  br i1 %ok, label %unref, label %done
unref:
  call void @g_variant_unref(ptr %rep)
  br label %done
done:
  ret void
}

define internal i32 @ss_find_item(ptr %conn, ptr %service_u8, ptr %account_u8, ptr %out_item, i32 %cap) minsize optsize nounwind {
entry:
  %arg1 = alloca [1 x ptr], align 8
  %b_ao = alloca [128 x i8], align 8
  %attrs = call ptr @ss_build_attrs(ptr %service_u8, ptr %account_u8)
  %p0 = getelementptr [1 x ptr], ptr %arg1, i64 0, i64 0
  store ptr %attrs, ptr %p0, align 8
  %tup = call ptr @g_variant_new_tuple(ptr %arg1, i64 1)
  %rep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_ss_bus, ptr @s_ss_path, ptr @s_ss_if_svc, ptr @s_ss_m_search, ptr %tup, ptr null, i32 0, i32 3000, ptr null, ptr null)
  %ok = icmp ne ptr %rep, null
  br i1 %ok, label %inspect, label %ret0
inspect:
  %unl = call ptr @g_variant_get_child_value(ptr %rep, i64 0)
  %nu = call i64 @g_variant_n_children(ptr %unl)
  %has_u = icmp ugt i64 %nu, 0
  br i1 %has_u, label %take_u, label %chk_locked
take_u:
  %u0 = call ptr @g_variant_get_child_value(ptr %unl, i64 0)
  %us = call ptr @g_variant_get_string(ptr %u0, ptr null)
  %cu = call i32 @lml_str_copy(ptr %out_item, i32 %cap, ptr %us)
  call void @g_variant_unref(ptr %u0)
  call void @g_variant_unref(ptr %unl)
  call void @g_variant_unref(ptr %rep)
  ret i32 1
chk_locked:
  call void @g_variant_unref(ptr %unl)
  %lck = call ptr @g_variant_get_child_value(ptr %rep, i64 1)
  %nl = call i64 @g_variant_n_children(ptr %lck)
  %has_l = icmp ugt i64 %nl, 0
  br i1 %has_l, label %try_unlock, label %free_none
try_unlock:
  %l0 = call ptr @g_variant_get_child_value(ptr %lck, i64 0)
  %ls = call ptr @g_variant_get_string(ptr %l0, ptr null)
  %cl = call i32 @lml_str_copy(ptr %out_item, i32 %cap, ptr %ls)
  call void @g_variant_unref(ptr %l0)
  call void @g_variant_unref(ptr %lck)
  call void @g_variant_unref(ptr %rep)
  call void @g_variant_builder_init(ptr %b_ao, ptr @vt_ss_ao)
  %vo = call ptr @g_variant_new_object_path(ptr %out_item)
  call void @g_variant_builder_add_value(ptr %b_ao, ptr %vo)
  %vao = call ptr @g_variant_builder_end(ptr %b_ao)
  store ptr %vao, ptr %p0, align 8
  %utup = call ptr @g_variant_new_tuple(ptr %arg1, i64 1)
  %urep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_ss_bus, ptr @s_ss_path, ptr @s_ss_if_svc, ptr @s_ss_m_unlock, ptr %utup, ptr null, i32 0, i32 3000, ptr null, ptr null)
  %uok = icmp ne ptr %urep, null
  br i1 %uok, label %chk_u_res, label %ret0
chk_u_res:
  %uu = call ptr @g_variant_get_child_value(ptr %urep, i64 0)
  %nun = call i64 @g_variant_n_children(ptr %uu)
  call void @g_variant_unref(ptr %uu)
  call void @g_variant_unref(ptr %urep)
  %got_u = icmp ugt i64 %nun, 0
  %res = zext i1 %got_u to i32
  ret i32 %res
free_none:
  call void @g_variant_unref(ptr %lck)
  call void @g_variant_unref(ptr %rep)
  br label %ret0
ret0:
  ret i32 0
}

define dso_local i32 @lml_secret_load(ptr %service_u8, ptr %account_u8, ptr %out_u8, i32 %cap) minsize optsize nounwind {
entry:
  %sess = alloca [256 x i8], align 1
  %item = alloca [256 x i8], align 1
  %b_ao = alloca [128 x i8], align 8
  %args = alloca [2 x ptr], align 8
  %nbytes = alloca i64, align 8
  %ok1 = icmp ne ptr %service_u8, null
  %ok2 = icmp ne ptr %account_u8, null
  %ok3 = icmp ne ptr %out_u8, null
  %ok4 = icmp sgt i32 %cap, 1
  %a1 = and i1 %ok1, %ok2
  %a2 = and i1 %ok3, %ok4
  %ok = and i1 %a1, %a2
  br i1 %ok, label %open_bus, label %ret0
open_bus:
  store i8 0, ptr %out_u8, align 1
  %conn = call ptr @g_bus_get_sync(i32 2, ptr null, ptr null)
  %cok = icmp ne ptr %conn, null
  br i1 %cok, label %find, label %ret0
find:
  %found = call i32 @ss_find_item(ptr %conn, ptr %service_u8, ptr %account_u8, ptr %item, i32 256)
  %fok = icmp ne i32 %found, 0
  br i1 %fok, label %open_s, label %close_conn0
open_s:
  %sok = call i32 @ss_open_session(ptr %conn, ptr %sess, i32 256)
  %sb = icmp ne i32 %sok, 0
  br i1 %sb, label %get_sec, label %close_conn0
get_sec:
  call void @g_variant_builder_init(ptr %b_ao, ptr @vt_ss_ao)
  %vi = call ptr @g_variant_new_object_path(ptr %item)
  call void @g_variant_builder_add_value(ptr %b_ao, ptr %vi)
  %vao = call ptr @g_variant_builder_end(ptr %b_ao)
  %vs = call ptr @g_variant_new_object_path(ptr %sess)
  %a0 = getelementptr [2 x ptr], ptr %args, i64 0, i64 0
  %a1p = getelementptr [2 x ptr], ptr %args, i64 0, i64 1
  store ptr %vao, ptr %a0, align 8
  store ptr %vs, ptr %a1p, align 8
  %tup = call ptr @g_variant_new_tuple(ptr %args, i64 2)
  %rep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_ss_bus, ptr @s_ss_path, ptr @s_ss_if_svc, ptr @s_ss_m_getsec, ptr %tup, ptr null, i32 0, i32 3000, ptr null, ptr null)
  call void @ss_close_session(ptr %conn, ptr %sess)
  %rok = icmp ne ptr %rep, null
  br i1 %rok, label %parse_sec, label %close_conn0
parse_sec:
  %dict = call ptr @g_variant_get_child_value(ptr %rep, i64 0)
  %nd = call i64 @g_variant_n_children(ptr %dict)
  %has_d = icmp ugt i64 %nd, 0
  br i1 %has_d, label %read_ent, label %free_rep0
read_ent:
  %ent = call ptr @g_variant_get_child_value(ptr %dict, i64 0)
  %sec_tup = call ptr @g_variant_get_child_value(ptr %ent, i64 1)
  %val_ay = call ptr @g_variant_get_child_value(ptr %sec_tup, i64 2)
  store i64 0, ptr %nbytes, align 8
  %raw = call ptr @g_variant_get_fixed_array(ptr %val_ay, ptr %nbytes, i64 1)
  %nb = load i64, ptr %nbytes, align 8
  %has_b = icmp ugt i64 %nb, 0
  %has_r = icmp ne ptr %raw, null
  %good = and i1 %has_b, %has_r
  br i1 %good, label %copy_sec, label %free_ent0
copy_sec:
  %cap1 = sub i32 %cap, 1
  %cap64 = sext i32 %cap1 to i64
  %lt = icmp ult i64 %nb, %cap64
  %cn = select i1 %lt, i64 %nb, i64 %cap64
  %cm = call ptr @memcpy(ptr %out_u8, ptr %raw, i64 %cn)
  %np = getelementptr i8, ptr %out_u8, i64 %cn
  store i8 0, ptr %np, align 1
  call void @g_variant_unref(ptr %val_ay)
  call void @g_variant_unref(ptr %sec_tup)
  call void @g_variant_unref(ptr %ent)
  call void @g_variant_unref(ptr %dict)
  call void @g_variant_unref(ptr %rep)
  call void @g_object_unref(ptr %conn)
  ret i32 1
free_ent0:
  call void @g_variant_unref(ptr %val_ay)
  call void @g_variant_unref(ptr %sec_tup)
  call void @g_variant_unref(ptr %ent)
  br label %free_rep0
free_rep0:
  call void @g_variant_unref(ptr %dict)
  call void @g_variant_unref(ptr %rep)
  br label %close_conn0
close_conn0:
  call void @g_object_unref(ptr %conn)
  br label %ret0
ret0:
  ret i32 0
}

define dso_local i32 @lml_secret_save(ptr %service_u8, ptr %account_u8, ptr %label_u8, ptr %secret_u8, i32 %secret_len) minsize optsize nounwind {
entry:
  %sess = alloca [256 x i8], align 1
  %b_props = alloca [128 x i8], align 8
  %sec_tup = alloca [4 x ptr], align 8
  %args = alloca [3 x ptr], align 8
  %ok1 = icmp ne ptr %service_u8, null
  %ok2 = icmp ne ptr %account_u8, null
  %ok3 = icmp ne ptr %secret_u8, null
  %a1 = and i1 %ok1, %ok2
  %ok = and i1 %a1, %ok3
  br i1 %ok, label %open_bus, label %ret0
open_bus:
  %has_len = icmp sge i32 %secret_len, 0
  br i1 %has_len, label %have_len, label %calc_len
calc_len:
  %slen0 = call i32 @lml_str_len(ptr %secret_u8)
  br label %have_len
have_len:
  %use_len = phi i32 [ %secret_len, %open_bus ], [ %slen0, %calc_len ]
  %conn = call ptr @g_bus_get_sync(i32 2, ptr null, ptr null)
  %cok = icmp ne ptr %conn, null
  br i1 %cok, label %open_s, label %ret0
open_s:
  %sok = call i32 @ss_open_session(ptr %conn, ptr %sess, i32 256)
  %sb = icmp ne i32 %sok, 0
  br i1 %sb, label %build_create, label %close_c0
build_create:
  %has_lbl = icmp ne ptr %label_u8, null
  %use_lbl = select i1 %has_lbl, ptr %label_u8, ptr %service_u8
  call void @g_variant_builder_init(ptr %b_props, ptr @vt_ss_asv)
  %kl = call ptr @g_variant_new_string(ptr @s_ss_p_lbl)
  %vl0 = call ptr @g_variant_new_string(ptr %use_lbl)
  %vl = call ptr @g_variant_new_variant(ptr %vl0)
  %dl = call ptr @g_variant_new_dict_entry(ptr %kl, ptr %vl)
  call void @g_variant_builder_add_value(ptr %b_props, ptr %dl)
  %ka = call ptr @g_variant_new_string(ptr @s_ss_p_att)
  %va0 = call ptr @ss_build_attrs(ptr %service_u8, ptr %account_u8)
  %va = call ptr @g_variant_new_variant(ptr %va0)
  %da = call ptr @g_variant_new_dict_entry(ptr %ka, ptr %va)
  call void @g_variant_builder_add_value(ptr %b_props, ptr %da)
  %v_props = call ptr @g_variant_builder_end(ptr %b_props)

  %vs = call ptr @g_variant_new_object_path(ptr %sess)
  %vpar = call ptr @g_variant_new_fixed_array(ptr @vt_ss_y, ptr null, i64 0, i64 1)
  %kl64 = sext i32 %use_len to i64
  %vval = call ptr @g_variant_new_fixed_array(ptr @vt_ss_y, ptr %secret_u8, i64 %kl64, i64 1)
  %vmime = call ptr @g_variant_new_string(ptr @s_ss_mime)
  %s0 = getelementptr [4 x ptr], ptr %sec_tup, i64 0, i64 0
  %s1 = getelementptr [4 x ptr], ptr %sec_tup, i64 0, i64 1
  %s2 = getelementptr [4 x ptr], ptr %sec_tup, i64 0, i64 2
  %s3 = getelementptr [4 x ptr], ptr %sec_tup, i64 0, i64 3
  store ptr %vs, ptr %s0, align 8
  store ptr %vpar, ptr %s1, align 8
  store ptr %vval, ptr %s2, align 8
  store ptr %vmime, ptr %s3, align 8
  %v_sec = call ptr @g_variant_new_tuple(ptr %sec_tup, i64 4)
  %v_rep = call ptr @g_variant_new_boolean(i32 1)

  %a0 = getelementptr [3 x ptr], ptr %args, i64 0, i64 0
  %a1p = getelementptr [3 x ptr], ptr %args, i64 0, i64 1
  %a2p = getelementptr [3 x ptr], ptr %args, i64 0, i64 2
  store ptr %v_props, ptr %a0, align 8
  store ptr %v_sec, ptr %a1p, align 8
  store ptr %v_rep, ptr %a2p, align 8
  %tup = call ptr @g_variant_new_tuple(ptr %args, i64 3)
  %rep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_ss_bus, ptr @s_ss_def_col, ptr @s_ss_if_col, ptr @s_ss_m_create, ptr %tup, ptr null, i32 0, i32 3000, ptr null, ptr null)
  call void @ss_close_session(ptr %conn, ptr %sess)
  %rok = icmp ne ptr %rep, null
  br i1 %rok, label %check_created, label %close_c0
check_created:
  %c_item = call ptr @g_variant_get_child_value(ptr %rep, i64 0)
  %is_p = call ptr @g_variant_get_string(ptr %c_item, ptr null)
  %b1 = getelementptr i8, ptr %is_p, i64 1
  %c1 = load i8, ptr %b1, align 1
  %created = icmp ne i8 %c1, 0
  call void @g_variant_unref(ptr %c_item)
  call void @g_variant_unref(ptr %rep)
  call void @g_object_unref(ptr %conn)
  %res = zext i1 %created to i32
  ret i32 %res
close_c0:
  call void @g_object_unref(ptr %conn)
  br label %ret0
ret0:
  ret i32 0
}

define dso_local i32 @lml_secret_delete(ptr %service_u8, ptr %account_u8) minsize optsize nounwind {
entry:
  %item = alloca [256 x i8], align 1
  %ok1 = icmp ne ptr %service_u8, null
  %ok2 = icmp ne ptr %account_u8, null
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %open_bus, label %ret0
open_bus:
  %conn = call ptr @g_bus_get_sync(i32 2, ptr null, ptr null)
  %cok = icmp ne ptr %conn, null
  br i1 %cok, label %find, label %ret0
find:
  %found = call i32 @ss_find_item(ptr %conn, ptr %service_u8, ptr %account_u8, ptr %item, i32 256)
  %fok = icmp ne i32 %found, 0
  br i1 %fok, label %del, label %unref_ok
del:
  %rep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_ss_bus, ptr %item, ptr @s_ss_if_item, ptr @s_ss_m_delete, ptr null, ptr null, i32 0, i32 3000, ptr null, ptr null)
  %rok = icmp ne ptr %rep, null
  br i1 %rok, label %unref_r, label %unref_ok
unref_r:
  call void @g_variant_unref(ptr %rep)
  br label %unref_ok
unref_ok:
  call void @g_object_unref(ptr %conn)
  ret i32 1
ret0:
  ret i32 0
}

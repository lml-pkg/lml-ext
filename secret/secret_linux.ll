; lml-ext/secret (Linux backend) -- freedesktop Secret Service (org.freedesktop.secrets)
; client over GDBus (KWallet / GNOME Keyring).

; lml/core imports
declare ptr @memcpy(ptr, ptr, i64)
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1)
declare i32 @lml_str_len(ptr)
declare i32 @lml_str_copy(ptr, i32, ptr)

; GLib / GIO / GDBus imports
declare ptr @g_bus_get_sync(i32, ptr, ptr)
declare void @g_object_unref(ptr)
declare i32 @g_utf8_validate(ptr, i64, ptr)
declare i32 @g_variant_is_object_path(ptr)
declare i32 @g_variant_is_of_type(ptr, ptr)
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
declare ptr @g_variant_new_from_data(ptr, ptr, i64, i32, ptr, ptr)
declare ptr @g_try_malloc(i64)
declare void @g_free(ptr)
declare i32 @lml_str_eq(ptr, ptr)
@s_ss_if_prompt = private constant [30 x i8] c"org.freedesktop.Secret.Prompt\00"
@s_ss_dismiss = private constant [8 x i8] c"Dismiss\00"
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
@vt_ss_o = private unnamed_addr constant [2 x i8] c"o\00", align 1
@vt_ss_ay = private unnamed_addr constant [3 x i8] c"ay\00", align 1
@vt_ss_ao = private unnamed_addr constant [3 x i8] c"ao\00", align 1
@vt_ss_unit = private unnamed_addr constant [3 x i8] c"()\00", align 1
@vt_ss_tup_o = private unnamed_addr constant [4 x i8] c"(o)\00", align 1
@vt_ss_tup_vo = private unnamed_addr constant [5 x i8] c"(vo)\00", align 1
@vt_ss_tup_oo = private unnamed_addr constant [5 x i8] c"(oo)\00", align 1
@vt_ss_tup_aoo = private unnamed_addr constant [6 x i8] c"(aoo)\00", align 1
@vt_ss_tup_ao = private unnamed_addr constant [5 x i8] c"(ao)\00", align 1
@vt_ss_tup_secs = private unnamed_addr constant [15 x i8] c"(a{o(oayays)})\00", align 1
@vt_ss_ass = private unnamed_addr constant [6 x i8] c"a{ss}\00", align 1
@vt_ss_asv = private unnamed_addr constant [6 x i8] c"a{sv}\00", align 1

; Explicitly scrubs sensitive memory with a volatile memset so the optimizer cannot elide it.
define internal void @ss_scrub(ptr %p, i64 %n) nounwind {
entry:
  %ok_p = icmp ne ptr %p, null
  %ok_n = icmp sgt i64 %n, 0
  %ok = and i1 %ok_p, %ok_n
  br i1 %ok, label %do_z, label %done
do_z:
  call void @llvm.memset.p0.i8.i64(ptr %p, i8 0, i64 %n, i1 true)
  br label %done
done:
  ret void
}

define internal i32 @copy_obj_path_checked(ptr %dst, i32 %cap, ptr %src) nounwind {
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

define internal ptr @ss_build_attrs(ptr %service_u8, ptr %account_u8) nounwind {
entry:
  %b = alloca [128 x i8], align 8
  %v_s = call i32 @g_utf8_validate(ptr %service_u8, i64 -1, ptr null)
  %v_a = call i32 @g_utf8_validate(ptr %account_u8, i64 -1, ptr null)
  %ok_s = icmp ne i32 %v_s, 0
  %ok_a = icmp ne i32 %v_a, 0
  %ok = and i1 %ok_s, %ok_a
  br i1 %ok, label %build, label %ret_null
build:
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
ret_null:
  ret ptr null
}

define internal i32 @ss_open_session(ptr %conn, ptr %out_sess, i32 %cap) nounwind {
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
  %rep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_ss_bus, ptr @s_ss_path, ptr @s_ss_if_svc, ptr @s_ss_m_open, ptr %tup, ptr @vt_ss_tup_vo, i32 0, i32 3000, ptr null, ptr null)
  %ok = icmp ne ptr %rep, null
  br i1 %ok, label %chk_ty, label %ret0
chk_ty:
  %ty_ok = call i32 @g_variant_is_of_type(ptr %rep, ptr @vt_ss_tup_vo)
  %is_ty = icmp ne i32 %ty_ok, 0
  br i1 %is_ty, label %extract, label %unref_ret0
extract:
  %cs = call ptr @g_variant_get_child_value(ptr %rep, i64 1)
  %sp = call ptr @g_variant_get_string(ptr %cs, ptr null)
  %cp = call i32 @copy_obj_path_checked(ptr %out_sess, i32 %cap, ptr %sp)
  %fits = icmp ne i32 %cp, 0
  br i1 %fits, label %release, label %close
close:
  ; The borrowed path remains valid until cs is released.
  call void @ss_close_session(ptr %conn, ptr %sp)
  br label %release
release:
  call void @g_variant_unref(ptr %cs)
  call void @g_variant_unref(ptr %rep)
  ret i32 %cp
unref_ret0:
  call void @g_variant_unref(ptr %rep)
  br label %ret0
ret0:
  ret i32 0
}

define internal void @ss_close_session(ptr %conn, ptr %sess_path) nounwind {
entry:
  %rep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_ss_bus, ptr %sess_path, ptr @s_ss_if_sess, ptr @s_ss_m_close, ptr null, ptr @vt_ss_unit, i32 0, i32 1000, ptr null, ptr null)
  %ok = icmp ne ptr %rep, null
  br i1 %ok, label %unref, label %done
unref:
  call void @g_variant_unref(ptr %rep)
  br label %done
done:
  ret void
}

; This API is non-interactive. Dismiss any outstanding prompt and fail.
define internal i1 @ss_no_prompt(ptr %conn, ptr %reply, i64 %idx) nounwind {
entry:
  %obj = call ptr @g_variant_get_child_value(ptr %reply, i64 %idx)
  %path = call ptr @g_variant_get_string(ptr %obj, ptr null)
  %p = getelementptr i8, ptr %path, i64 1
  %c = load i8, ptr %p
  %none = icmp eq i8 %c, 0
  br i1 %none, label %done, label %dismiss
dismiss:
  %r = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_ss_bus, ptr %path, ptr @s_ss_if_prompt, ptr @s_ss_dismiss, ptr null, ptr @vt_ss_unit, i32 0, i32 1000, ptr null, ptr null)
  %ok = icmp ne ptr %r, null
  br i1 %ok, label %release, label %done
release:
  call void @g_variant_unref(ptr %r)
  br label %done
done:
  call void @g_variant_unref(ptr %obj)
  ret i1 %none
}

define internal i1 @ss_matches(ptr %container, ptr %expected) nounwind {
entry:
  %child = call ptr @g_variant_get_child_value(ptr %container, i64 0)
  %path = call ptr @g_variant_get_string(ptr %child, ptr null)
  %eq = call i32 @lml_str_eq(ptr %path, ptr %expected)
  call void @g_variant_unref(ptr %child)
  %match = icmp ne i32 %eq, 0
  ret i1 %match
}

; Returns: 1 = found (valid path in out_item), 0 = genuinely absent, -1 = error/invalid/unlock-failed.
define internal i32 @ss_find_item(ptr %conn, ptr %service_u8, ptr %account_u8, ptr %out_item, i32 %cap) nounwind {
entry:
  %arg1 = alloca [1 x ptr], align 8
  %b_ao = alloca [128 x i8], align 8
  %attrs = call ptr @ss_build_attrs(ptr %service_u8, ptr %account_u8)
  %has_at = icmp ne ptr %attrs, null
  br i1 %has_at, label %do_search, label %ret_err
do_search:
  %p0 = getelementptr [1 x ptr], ptr %arg1, i64 0, i64 0
  store ptr %attrs, ptr %p0, align 8
  %tup = call ptr @g_variant_new_tuple(ptr %arg1, i64 1)
  %rep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_ss_bus, ptr @s_ss_def_col, ptr @s_ss_if_col, ptr @s_ss_m_search, ptr %tup, ptr @vt_ss_tup_ao, i32 0, i32 3000, ptr null, ptr null)
  %ok = icmp ne ptr %rep, null
  br i1 %ok, label %chk_sr_ty, label %ret_err
chk_sr_ty:
  %sr_ty = call i32 @g_variant_is_of_type(ptr %rep, ptr @vt_ss_tup_ao)
  %sr_ok = icmp ne i32 %sr_ty, 0
  br i1 %sr_ok, label %inspect, label %unref_sr_err
unref_sr_err:
  call void @g_variant_unref(ptr %rep)
  br label %ret_err
inspect:
  %lck = call ptr @g_variant_get_child_value(ptr %rep, i64 0)
  %nl = call i64 @g_variant_n_children(ptr %lck)
  switch i64 %nl, label %ambiguous [
    i64 0, label %free_none
    i64 1, label %try_unlock
  ]
ambiguous:
  call void @g_variant_unref(ptr %lck)
  br label %unref_sr_err
try_unlock:
  ; Collection.SearchItems includes locked items. Unlock is idempotent.
  %l0 = call ptr @g_variant_get_child_value(ptr %lck, i64 0)
  %ls = call ptr @g_variant_get_string(ptr %l0, ptr null)
  %cl = call i32 @copy_obj_path_checked(ptr %out_item, i32 %cap, ptr %ls)
  call void @g_variant_unref(ptr %l0)
  call void @g_variant_unref(ptr %lck)
  call void @g_variant_unref(ptr %rep)
  %cl_ok = icmp ne i32 %cl, 0
  br i1 %cl_ok, label %do_unlock, label %ret_err
do_unlock:
  call void @g_variant_builder_init(ptr %b_ao, ptr @vt_ss_ao)
  %vo = call ptr @g_variant_new_object_path(ptr %out_item)
  call void @g_variant_builder_add_value(ptr %b_ao, ptr %vo)
  %vao = call ptr @g_variant_builder_end(ptr %b_ao)
  store ptr %vao, ptr %p0, align 8
  %utup = call ptr @g_variant_new_tuple(ptr %arg1, i64 1)
  %urep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_ss_bus, ptr @s_ss_path, ptr @s_ss_if_svc, ptr @s_ss_m_unlock, ptr %utup, ptr @vt_ss_tup_aoo, i32 0, i32 3000, ptr null, ptr null)
  %uok = icmp ne ptr %urep, null
  br i1 %uok, label %chk_u_ty, label %ret_err
chk_u_ty:
  %u_ty = call i32 @g_variant_is_of_type(ptr %urep, ptr @vt_ss_tup_aoo)
  %u_tok = icmp ne i32 %u_ty, 0
  br i1 %u_tok, label %chk_u_res, label %unref_u_err
unref_u_err:
  call void @g_variant_unref(ptr %urep)
  br label %ret_err
chk_u_res:
  %no_prompt = call i1 @ss_no_prompt(ptr %conn, ptr %urep, i64 1)
  br i1 %no_prompt, label %inspect_unlock, label %unref_u_err
inspect_unlock:
  %uu = call ptr @g_variant_get_child_value(ptr %urep, i64 0)
  %nun = call i64 @g_variant_n_children(ptr %uu)
  %one = icmp eq i64 %nun, 1
  br i1 %one, label %compare, label %finish
compare:
  %matches = call i1 @ss_matches(ptr %uu, ptr %out_item)
  br label %finish
finish:
  %got_u = phi i1 [ false, %inspect_unlock ], [ %matches, %compare ]
  call void @g_variant_unref(ptr %uu)
  call void @g_variant_unref(ptr %urep)
  %res = select i1 %got_u, i32 1, i32 -1
  ret i32 %res
free_none:
  call void @g_variant_unref(ptr %lck)
  call void @g_variant_unref(ptr %rep)
  ret i32 0
ret_err:
  ret i32 -1
}

; API: Look up service and account into cap bytes. Returns 1 even for an empty stored value, 0 for missing, unavailable or too large.
define dso_local i32 @lml_secret_load(ptr %service_u8, ptr %account_u8, ptr %out_u8, i32 %cap) nounwind {
entry:
  %sess = alloca [256 x i8], align 1
  %item = alloca [256 x i8], align 1
  %b_ao = alloca [128 x i8], align 8
  %args = alloca [2 x ptr], align 8
  %nbytes = alloca i64, align 8
  %ok1 = icmp ne ptr %service_u8, null
  %ok2 = icmp ne ptr %account_u8, null
  %ok3 = icmp ne ptr %out_u8, null
  %ok4 = icmp sgt i32 %cap, 0
  %a1 = and i1 %ok1, %ok2
  %a2 = and i1 %ok3, %ok4
  %ok = and i1 %a1, %a2
  br i1 %ok, label %open_bus, label %ret0
open_bus:
  %cap64 = sext i32 %cap to i64
  call void @ss_scrub(ptr %out_u8, i64 %cap64)
  %conn = call ptr @g_bus_get_sync(i32 2, ptr null, ptr null)
  %cok = icmp ne ptr %conn, null
  br i1 %cok, label %find, label %ret0
find:
  %found = call i32 @ss_find_item(ptr %conn, ptr %service_u8, ptr %account_u8, ptr %item, i32 256)
  %fok = icmp eq i32 %found, 1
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
  %rep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_ss_bus, ptr @s_ss_path, ptr @s_ss_if_svc, ptr @s_ss_m_getsec, ptr %tup, ptr @vt_ss_tup_secs, i32 0, i32 3000, ptr null, ptr null)
  call void @ss_close_session(ptr %conn, ptr %sess)
  %rok = icmp ne ptr %rep, null
  br i1 %rok, label %chk_sec_ty, label %close_conn0
chk_sec_ty:
  %sec_ty = call i32 @g_variant_is_of_type(ptr %rep, ptr @vt_ss_tup_secs)
  %sec_tok = icmp ne i32 %sec_ty, 0
  br i1 %sec_tok, label %parse_sec, label %free_rep_only0
parse_sec:
  %dict = call ptr @g_variant_get_child_value(ptr %rep, i64 0)
  %nd = call i64 @g_variant_n_children(ptr %dict)
  %has_d = icmp eq i64 %nd, 1
  br i1 %has_d, label %read_ent, label %free_rep0
read_ent:
  %ent = call ptr @g_variant_get_child_value(ptr %dict, i64 0)
  %sec_tup = call ptr @g_variant_get_child_value(ptr %ent, i64 1)
  %val_ay = call ptr @g_variant_get_child_value(ptr %sec_tup, i64 2)
  %right_item = call i1 @ss_matches(ptr %ent, ptr %item)
  %right_session = call i1 @ss_matches(ptr %sec_tup, ptr %sess)
  %matches = and i1 %right_item, %right_session
  br i1 %matches, label %read_raw, label %free_ent0
read_raw:
  store i64 0, ptr %nbytes, align 8
  %raw = call ptr @g_variant_get_fixed_array(ptr %val_ay, ptr %nbytes, i64 1)
  %nb = load i64, ptr %nbytes, align 8
  %fits = icmp ult i64 %nb, %cap64
  br i1 %fits, label %chk_empty, label %free_ent0
chk_empty:
  %is_zero = icmp eq i64 %nb, 0
  br i1 %is_zero, label %store_empty, label %chk_raw
chk_raw:
  %has_r = icmp ne ptr %raw, null
  br i1 %has_r, label %copy_sec, label %free_ent0
copy_sec:
  %cm = call ptr @memcpy(ptr %out_u8, ptr %raw, i64 %nb)
  %np = getelementptr i8, ptr %out_u8, i64 %nb
  store i8 0, ptr %np, align 1
  br label %load_ok
store_empty:
  store i8 0, ptr %out_u8, align 1
  br label %load_ok
load_ok:
  call void @g_variant_unref(ptr %val_ay)
  call void @g_variant_unref(ptr %sec_tup)
  call void @g_variant_unref(ptr %ent)
  call void @g_variant_unref(ptr %dict)
  call void @g_variant_unref(ptr %rep)
  call void @g_object_unref(ptr %conn)
  call void @ss_scrub(ptr %sess, i64 256)
  call void @ss_scrub(ptr %item, i64 256)
  ret i32 1
free_ent0:
  call void @g_variant_unref(ptr %val_ay)
  call void @g_variant_unref(ptr %sec_tup)
  call void @g_variant_unref(ptr %ent)
  br label %free_rep0
free_rep0:
  call void @g_variant_unref(ptr %dict)
  br label %free_rep_only0
free_rep_only0:
  call void @g_variant_unref(ptr %rep)
  br label %close_conn0
close_conn0:
  call void @g_object_unref(ptr %conn)
  call void @ss_scrub(ptr %out_u8, i64 %cap64)
  call void @ss_scrub(ptr %sess, i64 256)
  call void @ss_scrub(ptr %item, i64 256)
  br label %ret0
ret0:
  ret i32 0
}

; GDestroyNotify receives our allocation only after GLib stops using it.
define internal void @ss_release_payload(ptr %block) nounwind {
entry:
  %n = load i64, ptr %block
  %data = getelementptr i8, ptr %block, i64 8
  call void @ss_scrub(ptr %data, i64 %n)
  call void @g_free(ptr %block)
  ret void
}

; API: Store the specified byte length under service and account. Returns 1 on success. Input memory remains caller-owned.
define dso_local i32 @lml_secret_save(ptr %service_u8, ptr %account_u8, ptr %label_u8, ptr %secret_u8, i32 %secret_len) nounwind {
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
  %slen_ok = icmp sge i32 %slen0, 0
  br i1 %slen_ok, label %have_len, label %ret0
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
  %v_lbl = call i32 @g_utf8_validate(ptr %use_lbl, i64 -1, ptr null)
  %lbl_ok = icmp ne i32 %v_lbl, 0
  br i1 %lbl_ok, label %build_attrs, label %close_s0
build_attrs:
  %va0 = call ptr @ss_build_attrs(ptr %service_u8, ptr %account_u8)
  %at_ok = icmp ne ptr %va0, null
  br i1 %at_ok, label %build_props, label %close_s0
build_props:
  %kl64 = zext i32 %use_len to i64
  %size = add i64 %kl64, 8
  %block = call ptr @g_try_malloc(i64 %size)
  %allocated = icmp ne ptr %block, null
  br i1 %allocated, label %payload, label %oom
oom:
  call void @g_variant_unref(ptr %va0)
  br label %close_s0
payload:
  store i64 %kl64, ptr %block
  %data = getelementptr i8, ptr %block, i64 8
  call ptr @memcpy(ptr %data, ptr %secret_u8, i64 %kl64)
  %vval = call ptr @g_variant_new_from_data(ptr @vt_ss_ay, ptr %data, i64 %kl64, i32 1, ptr @ss_release_payload, ptr %block)
  call void @g_variant_builder_init(ptr %b_props, ptr @vt_ss_asv)
  %kl = call ptr @g_variant_new_string(ptr @s_ss_p_lbl)
  %vl0 = call ptr @g_variant_new_string(ptr %use_lbl)
  %vl = call ptr @g_variant_new_variant(ptr %vl0)
  %dl = call ptr @g_variant_new_dict_entry(ptr %kl, ptr %vl)
  call void @g_variant_builder_add_value(ptr %b_props, ptr %dl)
  %ka = call ptr @g_variant_new_string(ptr @s_ss_p_att)
  %va = call ptr @g_variant_new_variant(ptr %va0)
  %da = call ptr @g_variant_new_dict_entry(ptr %ka, ptr %va)
  call void @g_variant_builder_add_value(ptr %b_props, ptr %da)
  %v_props = call ptr @g_variant_builder_end(ptr %b_props)

  %vs = call ptr @g_variant_new_object_path(ptr %sess)
  %vpar = call ptr @g_variant_new_fixed_array(ptr @vt_ss_y, ptr null, i64 0, i64 1)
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
  %rep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_ss_bus, ptr @s_ss_def_col, ptr @s_ss_if_col, ptr @s_ss_m_create, ptr %tup, ptr @vt_ss_tup_oo, i32 0, i32 3000, ptr null, ptr null)
  call void @ss_close_session(ptr %conn, ptr %sess)
  %rok = icmp ne ptr %rep, null
  br i1 %rok, label %chk_cr_ty, label %close_c0
chk_cr_ty:
  %cr_ty = call i32 @g_variant_is_of_type(ptr %rep, ptr @vt_ss_tup_oo)
  %cr_tok = icmp ne i32 %cr_ty, 0
  br i1 %cr_tok, label %check_created, label %unref_cr_fail
unref_cr_fail:
  call void @g_variant_unref(ptr %rep)
  br label %close_c0
check_created:
  %no_prompt = call i1 @ss_no_prompt(ptr %conn, ptr %rep, i64 1)
  br i1 %no_prompt, label %created_path, label %unref_cr_fail
created_path:
  %c_item = call ptr @g_variant_get_child_value(ptr %rep, i64 0)
  %is_p = call ptr @g_variant_get_string(ptr %c_item, ptr null)
  %has_ip = icmp ne ptr %is_p, null
  br i1 %has_ip, label %chk_c0, label %fin_created
chk_c0:
  %c0 = load i8, ptr %is_p, align 1
  %is_csl = icmp eq i8 %c0, 47 ; '/'
  br i1 %is_csl, label %chk_c1, label %fin_created
chk_c1:
  %b1 = getelementptr i8, ptr %is_p, i64 1
  %c1 = load i8, ptr %b1, align 1
  %has_c1 = icmp ne i8 %c1, 0
  br label %fin_created
fin_created:
  %created = phi i1 [ false, %created_path ], [ false, %chk_c0 ], [ %has_c1, %chk_c1 ]
  call void @g_variant_unref(ptr %c_item)
  call void @g_variant_unref(ptr %rep)
  call void @g_object_unref(ptr %conn)
  call void @ss_scrub(ptr %sess, i64 256)
  %res = zext i1 %created to i32
  ret i32 %res
close_s0:
  call void @ss_close_session(ptr %conn, ptr %sess)
  br label %close_c0
close_c0:
  call void @g_object_unref(ptr %conn)
  call void @ss_scrub(ptr %sess, i64 256)
  br label %ret0
ret0:
  ret i32 0
}

; API: Delete the named entry. Returns 1 for deletion or absence, 0 when unavailable or prompting is required.
define dso_local i32 @lml_secret_delete(ptr %service_u8, ptr %account_u8) nounwind {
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
  %is_found = icmp eq i32 %found, 1
  br i1 %is_found, label %del, label %chk_absent
chk_absent:
  %is_absent = icmp eq i32 %found, 0
  br i1 %is_absent, label %unref_ok, label %unref_fail
del:
  %rep = call ptr @g_dbus_connection_call_sync(ptr %conn, ptr @s_ss_bus, ptr %item, ptr @s_ss_if_item, ptr @s_ss_m_delete, ptr null, ptr @vt_ss_tup_o, i32 0, i32 3000, ptr null, ptr null)
  %rok = icmp ne ptr %rep, null
  br i1 %rok, label %chk_prompt, label %unref_fail
chk_prompt:
  ; Item.Delete returns (o prompt); "/" means deleted immediately, any other path means prompt required.
  %pr_ty = call i32 @g_variant_is_of_type(ptr %rep, ptr @vt_ss_tup_o)
  %pr_ok = icmp ne i32 %pr_ty, 0
  br i1 %pr_ok, label %read_prompt, label %unref_rep_fail
read_prompt:
  %no_prompt = call i1 @ss_no_prompt(ptr %conn, ptr %rep, i64 0)
  call void @g_variant_unref(ptr %rep)
  call void @g_object_unref(ptr %conn)
  call void @ss_scrub(ptr %item, i64 256)
  %res = zext i1 %no_prompt to i32
  ret i32 %res
unref_rep_fail:
  call void @g_variant_unref(ptr %rep)
  br label %unref_fail
unref_fail:
  call void @g_object_unref(ptr %conn)
  call void @ss_scrub(ptr %item, i64 256)
  ret i32 0
unref_ok:
  call void @g_object_unref(ptr %conn)
  call void @ss_scrub(ptr %item, i64 256)
  ret i32 1
ret0:
  ret i32 0
}

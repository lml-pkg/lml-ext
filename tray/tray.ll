; lml/tray -- Windows system tray icon wrapper.
; Context-based NOTIFYICONDATAW (976 bytes, v4), tooltip & icon updates,
; Shell_NotifyIconGetRect query, and TaskbarCreated recovery helper.

%struct.LmlRect = type { i32, i32, i32, i32 }

; Context-owned tray icon state
; 0: hwnd (ptr), 1: uid (i32), 2: cb_msg (i32), 3: shown (i32),
; 4: is_v4 (i32), 5: cur_icon (ptr), 6: tip ([128 x i16])
%struct.LmlTray = type { ptr, i32, i32, i32, i32, ptr, [128 x i16] }

; lml/core imports
declare ptr @memset(ptr, i32, i64)
declare i32 @lml_wstr_copy(ptr, i32, ptr)
declare i32 @lml_wstr_eq(ptr, ptr)

; Win32 imports
declare dllimport i32 @Shell_NotifyIconW(i32, ptr)
declare dllimport i32 @Shell_NotifyIconGetRect(ptr, ptr)
declare dllimport i32 @RegisterWindowMessageW(ptr)
declare dllimport i32 @ChangeWindowMessageFilterEx(ptr, i32, i32, ptr)

; "TaskbarCreated"
@w_lml_taskbar_created = private unnamed_addr constant [15 x i16] [i16 84, i16 97, i16 115, i16 107, i16 98, i16 97, i16 114, i16 67, i16 114, i16 101, i16 97, i16 116, i16 101, i16 100, i16 0], align 2

define internal void @lml_tray_fill_nid_hdr(ptr captures(none) %nid, ptr captures(none) %tray) minsize optsize nounwind {
entry:
  %z = call ptr @memset(ptr %nid, i32 0, i64 976)
  store i32 976, ptr %nid, align 4
  %hp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 0
  %up = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 1
  %hwnd = load ptr, ptr %hp, align 8
  %uid = load i32, ptr %up, align 4
  %p8 = getelementptr i8, ptr %nid, i64 8
  store ptr %hwnd, ptr %p8, align 8
  %p16 = getelementptr i8, ptr %nid, i64 16
  store i32 %uid, ptr %p16, align 4
  ret void
}

define dso_local void @lml_tray_init(ptr captures(none) %tray, ptr %hwnd, i32 %uid, i32 %cb_msg) minsize optsize nounwind {
entry:
  ; sizeof(LmlTray): 8 + 4 + 4 + 4 + 4 + 8 + 256 = 288 bytes
  %z = call ptr @memset(ptr %tray, i32 0, i64 288)
  %p0 = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 0
  %p1 = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 1
  %p2 = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 2
  store ptr %hwnd, ptr %p0, align 8
  store i32 %uid, ptr %p1, align 4
  store i32 %cb_msg, ptr %p2, align 4
  ret void
}

define dso_local i32 @lml_tray_add(ptr %tray, ptr %hicon, ptr %tip_w) minsize optsize nounwind {
entry:
  %nid = alloca [976 x i8], align 8
  %hp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 0
  %hwnd = load ptr, ptr %hp, align 8
  %ok_h = icmp ne ptr %hwnd, null
  br i1 %ok_h, label %prep, label %fail
prep:
  %icp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 5
  store ptr %hicon, ptr %icp, align 8
  %tip_dst = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 6
  %has_tip = icmp ne ptr %tip_w, null
  br i1 %has_tip, label %copy_tip, label %clear_tip
copy_tip:
  %ct = call i32 @lml_wstr_copy(ptr %tip_dst, i32 128, ptr %tip_w)
  br label %do_add
clear_tip:
  store i16 0, ptr %tip_dst, align 2
  br label %do_add
do_add:
  call void @lml_tray_fill_nid_hdr(ptr %nid, ptr %tray)
  %mp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 2
  %cb_msg = load i32, ptr %mp, align 4
  %p20 = getelementptr i8, ptr %nid, i64 20
  store i32 135, ptr %p20, align 4 ; NIF_MESSAGE|NIF_ICON|NIF_TIP|NIF_SHOWTIP
  %p24 = getelementptr i8, ptr %nid, i64 24
  store i32 %cb_msg, ptr %p24, align 4
  %p32 = getelementptr i8, ptr %nid, i64 32
  store ptr %hicon, ptr %p32, align 8
  %p40 = getelementptr i8, ptr %nid, i64 40
  %c2 = call i32 @lml_wstr_copy(ptr %p40, i32 128, ptr %tip_dst)
  %ok = call i32 @Shell_NotifyIconW(i32 0, ptr %nid) ; NIM_ADD
  %added = icmp ne i32 %ok, 0
  br i1 %added, label %set_ver, label %fail
set_ver:
  call void @lml_tray_fill_nid_hdr(ptr %nid, ptr %tray)
  %p816 = getelementptr i8, ptr %nid, i64 816
  store i32 4, ptr %p816, align 4 ; NOTIFYICON_VERSION_4
  %v4 = call i32 @Shell_NotifyIconW(i32 4, ptr %nid) ; NIM_SETVERSION
  %is_v4 = icmp ne i32 %v4, 0
  %v4_i = zext i1 %is_v4 to i32
  %sp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 3
  %vp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 4
  store i32 1, ptr %sp, align 4
  store i32 %v4_i, ptr %vp, align 4
  ret i32 1
fail:
  ret i32 0
}

define dso_local i32 @lml_tray_set_icon(ptr captures(none) %tray, ptr %hicon) minsize optsize nounwind {
entry:
  %nid = alloca [976 x i8], align 8
  %icp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 5
  store ptr %hicon, ptr %icp, align 8
  %sp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 3
  %hp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 0
  %shown = load i32, ptr %sp, align 4
  %hwnd = load ptr, ptr %hp, align 8
  %ok1 = icmp ne i32 %shown, 0
  %ok2 = icmp ne ptr %hwnd, null
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %mod, label %ret1
mod:
  call void @lml_tray_fill_nid_hdr(ptr %nid, ptr %tray)
  %vp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 4
  %v4 = load i32, ptr %vp, align 4
  %is_v4 = icmp ne i32 %v4, 0
  %flags = select i1 %is_v4, i32 130, i32 2 ; NIF_ICON | (NIF_SHOWTIP if v4)
  %p20 = getelementptr i8, ptr %nid, i64 20
  store i32 %flags, ptr %p20, align 4
  %p32 = getelementptr i8, ptr %nid, i64 32
  store ptr %hicon, ptr %p32, align 8
  %r = call i32 @Shell_NotifyIconW(i32 1, ptr %nid) ; NIM_MODIFY
  %rb = icmp ne i32 %r, 0
  %ri = zext i1 %rb to i32
  ret i32 %ri
ret1:
  ret i32 1
}

define dso_local i32 @lml_tray_set_tooltip(ptr %tray, ptr %tip_w) minsize optsize nounwind {
entry:
  %nid = alloca [976 x i8], align 8
  %tip_dst = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 6
  %same = call i32 @lml_wstr_eq(ptr %tip_dst, ptr %tip_w)
  %is_same = icmp ne i32 %same, 0
  br i1 %is_same, label %ret1, label %upd
upd:
  %cp = call i32 @lml_wstr_copy(ptr %tip_dst, i32 128, ptr %tip_w)
  %sp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 3
  %hp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 0
  %shown = load i32, ptr %sp, align 4
  %hwnd = load ptr, ptr %hp, align 8
  %ok1 = icmp ne i32 %shown, 0
  %ok2 = icmp ne ptr %hwnd, null
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %mod, label %ret1
mod:
  call void @lml_tray_fill_nid_hdr(ptr %nid, ptr %tray)
  %vp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 4
  %v4 = load i32, ptr %vp, align 4
  %is_v4 = icmp ne i32 %v4, 0
  %flags = select i1 %is_v4, i32 132, i32 4 ; NIF_TIP | (NIF_SHOWTIP if v4)
  %p20 = getelementptr i8, ptr %nid, i64 20
  store i32 %flags, ptr %p20, align 4
  %p40 = getelementptr i8, ptr %nid, i64 40
  %c2 = call i32 @lml_wstr_copy(ptr %p40, i32 128, ptr %tip_dst)
  %r = call i32 @Shell_NotifyIconW(i32 1, ptr %nid) ; NIM_MODIFY
  %rb = icmp ne i32 %r, 0
  %ri = zext i1 %rb to i32
  ret i32 %ri
ret1:
  ret i32 1
}

define dso_local i32 @lml_tray_remove(ptr captures(none) %tray) minsize optsize nounwind {
entry:
  %nid = alloca [976 x i8], align 8
  %sp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 3
  %hp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 0
  %shown = load i32, ptr %sp, align 4
  %hwnd = load ptr, ptr %hp, align 8
  %ok1 = icmp ne i32 %shown, 0
  %ok2 = icmp ne ptr %hwnd, null
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %del, label %ret0
del:
  call void @lml_tray_fill_nid_hdr(ptr %nid, ptr %tray)
  %r = call i32 @Shell_NotifyIconW(i32 2, ptr %nid) ; NIM_DELETE
  store i32 0, ptr %sp, align 4
  %rb = icmp ne i32 %r, 0
  %ri = zext i1 %rb to i32
  ret i32 %ri
ret0:
  ret i32 0
}

define dso_local i32 @lml_tray_get_rect(ptr captures(none) %tray, ptr %out_rect) minsize optsize nounwind {
entry:
  %id = alloca [40 x i8], align 8
  %hp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 0
  %up = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 1
  %hwnd = load ptr, ptr %hp, align 8
  %ok = icmp ne ptr %hwnd, null
  br i1 %ok, label %query, label %fail
query:
  %uid = load i32, ptr %up, align 4
  %z = call ptr @memset(ptr %id, i32 0, i64 40)
  store i32 40, ptr %id, align 4
  %p8 = getelementptr i8, ptr %id, i64 8
  store ptr %hwnd, ptr %p8, align 8
  %p16 = getelementptr i8, ptr %id, i64 16
  store i32 %uid, ptr %p16, align 4
  %hr = call i32 @Shell_NotifyIconGetRect(ptr %id, ptr %out_rect)
  %good = icmp sge i32 %hr, 0
  %res = zext i1 %good to i32
  ret i32 %res
fail:
  ret i32 0
}

; Registers "TaskbarCreated" and allows it through UIPI on hwnd (if non-null).
define dso_local i32 @lml_tray_register_taskbar_msg(ptr %hwnd) minsize optsize nounwind {
entry:
  %msg = call i32 @RegisterWindowMessageW(ptr @w_lml_taskbar_created)
  %ok1 = icmp ne i32 %msg, 0
  %ok2 = icmp ne ptr %hwnd, null
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %allow, label %done
allow:
  ; MSGFLT_ALLOW = 1
  %r = call i32 @ChangeWindowMessageFilterEx(ptr %hwnd, i32 %msg, i32 1, ptr null)
  br label %done
done:
  ret i32 %msg
}

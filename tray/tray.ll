; lml/tray -- Windows system tray icon wrapper.
; Context-based NOTIFYICONDATAW (976 bytes, v4), tooltip & icon updates,
; Shell_NotifyIconGetRect query, and TaskbarCreated recovery helper.

%struct.LmlRect = type { i32, i32, i32, i32 }

; Context-owned tray icon state
; 0: hwnd (ptr), 1: uid (i32), 2: cb_msg (i32), 3: shown (i32),
; 4: is_v4 (i32), 5: cur_icon (ptr), 6: tip ([128 x i16])
%struct.LmlTray = type { ptr, i32, i32, i32, i32, ptr, [128 x i16] }

; lml/core imports
declare void @llvm.memset.p0.i64(ptr writeonly captures(none), i8, i64, i1 immarg)
declare i32 @lml_wstr_copy(ptr, i32, ptr)
declare i32 @lml_wstr_eq(ptr, ptr)

; Win32 imports
declare dllimport i32 @Shell_NotifyIconW(i32, ptr)
declare dllimport i32 @Shell_NotifyIconGetRect(ptr, ptr)
declare dllimport i32 @RegisterWindowMessageW(ptr)
declare dllimport i32 @ChangeWindowMessageFilterEx(ptr, i32, i32, ptr)

; "TaskbarCreated"
@w_lml_taskbar_created = private unnamed_addr constant [15 x i16] [i16 84, i16 97, i16 115, i16 107, i16 98, i16 97, i16 114, i16 67, i16 114, i16 101, i16 97, i16 116, i16 101, i16 100, i16 0], align 2

define internal void @lml_tray_fill_nid_hdr(ptr captures(none) %nid, ptr captures(none) %tray) nounwind {
entry:
  call void @llvm.memset.p0.i64(ptr align 8 %nid, i8 0, i64 976, i1 false)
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

; API: Bind a new descriptor to HWND, icon ID and callback message. This does not register an icon.
define dso_local void @lml_tray_init(ptr captures(none) %tray, ptr %hwnd, i32 %uid, i32 %cb_msg) nounwind {
entry:
  ; sizeof(LmlTray): 8 + 4 + 4 + 4 + 4 + 8 + 256 = 288 bytes
  call void @llvm.memset.p0.i64(ptr align 8 %tray, i8 0, i64 288, i1 false)
  %p0 = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 0
  %p1 = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 1
  %p2 = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 2
  store ptr %hwnd, ptr %p0, align 8
  store i32 %uid, ptr %p1, align 4
  store i32 %cb_msg, ptr %p2, align 4
  ret void
}

; API: Add the icon for the bound window with UTF-16 tooltip. Keep the icon handle valid and remove before destroying the window.
define dso_local i32 @lml_tray_add(ptr %tray, ptr %hicon, ptr %tip_w) nounwind {
entry:
  %nid = alloca [976 x i8], align 8
  %hp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 0
  %hwnd = load ptr, ptr %hp, align 8
  %ok_h = icmp ne ptr %hwnd, null
  %uidp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 1
  %uid = load i32, ptr %uidp
  %fits = icmp ule i32 %uid, 65535
  %valid = and i1 %ok_h, %fits
  br i1 %valid, label %prep, label %fail
prep:
  %icp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 5
  %tip_dst = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 6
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
  %c2 = call i32 @lml_wstr_copy(ptr %p40, i32 128, ptr %tip_w)
  %ok = call i32 @Shell_NotifyIconW(i32 0, ptr %nid) ; NIM_ADD
  %added = icmp ne i32 %ok, 0
  br i1 %added, label %set_ver, label %fail
set_ver:
  store ptr %hicon, ptr %icp, align 8
  call i32 @lml_wstr_copy(ptr %tip_dst, i32 128, ptr %p40)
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

; API: Update the cached borrowed HICON. An update before registration need not result in a visible icon.
define dso_local i32 @lml_tray_set_icon(ptr captures(none) %tray, ptr %hicon) nounwind {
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

; API: Update the cached UTF-16 tooltip. An unregistered icon can accept text without a shell notification.
define dso_local i32 @lml_tray_set_tooltip(ptr %tray, ptr %tip_w) nounwind {
entry:
  %nid = alloca [976 x i8], align 8
  %tip_tmp = alloca [128 x i16], align 2
  %tip_dst = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 6
  %c1 = call i32 @lml_wstr_copy(ptr %tip_tmp, i32 128, ptr %tip_w)
  %same = call i32 @lml_wstr_eq(ptr %tip_dst, ptr %tip_tmp)
  %is_same = icmp ne i32 %same, 0
  br i1 %is_same, label %ret1, label %upd
upd:
  %sp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 3
  %hp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 0
  %shown = load i32, ptr %sp, align 4
  %hwnd = load ptr, ptr %hp, align 8
  %ok1 = icmp ne i32 %shown, 0
  %ok2 = icmp ne ptr %hwnd, null
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %mod, label %cache
mod:
  call void @lml_tray_fill_nid_hdr(ptr %nid, ptr %tray)
  %vp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 4
  %v4 = load i32, ptr %vp, align 4
  %is_v4 = icmp ne i32 %v4, 0
  %flags = select i1 %is_v4, i32 132, i32 4 ; NIF_TIP | (NIF_SHOWTIP if v4)
  %p20 = getelementptr i8, ptr %nid, i64 20
  store i32 %flags, ptr %p20, align 4
  %p40 = getelementptr i8, ptr %nid, i64 40
  %c2 = call i32 @lml_wstr_copy(ptr %p40, i32 128, ptr %tip_tmp)
  %r = call i32 @Shell_NotifyIconW(i32 1, ptr %nid) ; NIM_MODIFY
  %rb = icmp ne i32 %r, 0
  br i1 %rb, label %cache, label %failed
failed:
  ret i32 0
cache:
  %c3 = call i32 @lml_wstr_copy(ptr %tip_dst, i32 128, ptr %tip_tmp)
  br label %ret1
ret1:
  ret i32 1
}

; API: Remove the shell icon if registered. The caller retains ownership of the window and icon handle.
define dso_local i32 @lml_tray_remove(ptr captures(none) %tray) nounwind {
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
  %rb = icmp ne i32 %r, 0
  br i1 %rb, label %removed, label %ret0
removed:
  store i32 0, ptr %sp, align 4
  ret i32 1
ret0:
  ret i32 0
}

; API: Query a registered icon's screen rectangle. Ignore the output on failure (0).
define dso_local i32 @lml_tray_get_rect(ptr captures(none) %tray, ptr %out_rect) nounwind {
entry:
  %id = alloca [40 x i8], align 8
  %hp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 0
  %up = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 1
  %hwnd = load ptr, ptr %hp, align 8
  %ok = icmp ne ptr %hwnd, null
  br i1 %ok, label %query, label %fail
query:
  %uid = load i32, ptr %up, align 4
  call void @llvm.memset.p0.i64(ptr align 8 %id, i8 0, i64 40, i1 false)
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
; API: Register the shell restart notification for this window. Use its message ID to re-add the icon.
define dso_local i32 @lml_tray_register_taskbar_created_message(ptr %hwnd) nounwind {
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

; Native window backend: win.

%struct.LmlKeyEvent = type { i32, i32, i32, i32, i32 }
%struct.LmlPointerEvent = type { i32, i32, i32, i32, float, i32 }
%struct.LmlOsEvent = type { i32, i32, i32, %struct.LmlKeyEvent, %struct.LmlPointerEvent }
%struct.WinWndClassExW = type { i32, i32, ptr, i32, i32, ptr, ptr, ptr, ptr, ptr, ptr, ptr }
%struct.WinRect = type { i32, i32, i32, i32 }
%struct.WinPoint = type { i32, i32 }
%struct.WinMsg = type { ptr, i32, i64, i64, i32, i32, i32 }
%struct.WinBitmapInfoHeader = type { i32, i32, i32, i16, i16, i32, i32, i32, i32, i32, i32 }
%struct.WinBitmapInfo = type { %struct.WinBitmapInfoHeader, i32 }
%struct.LmlWinGui = type {
  ptr,                          ; 0: hwnd
  i32,                          ; 1: width
  i32,                          ; 2: height
  i32,                          ; 3: min_outer_w
  i32,                          ; 4: min_outer_h
  i32,                          ; 5: q_head (0..63)
  i32,                          ; 6: q_tail (0..63)
  i32,                          ; 7: q_count (0..64)
  i32,                          ; 8: closed (0|1)
  [64 x %struct.LmlOsEvent]  ; 9: event ring buffer (64 * 56 = 3584 bytes)
}

declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare ptr @lml_utf8_to_utf16_alloc(ptr captures(address_is_null), i32)
declare i64 @lml_time_monotonic_ns()
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)
declare dllimport ptr @GetModuleHandleW(ptr)
declare dllimport i32 @GetLastError()
declare dllimport i16 @RegisterClassExW(ptr)
declare dllimport ptr @CreateWindowExW(i32, ptr, ptr, i32, i32, i32, i32, i32, ptr, ptr, ptr, ptr)
declare dllimport i64 @DefWindowProcW(ptr, i32, i64, i64)
declare dllimport i32 @ShowWindow(ptr, i32)
declare dllimport i32 @DestroyWindow(ptr)
declare dllimport i32 @GetClientRect(ptr, ptr)
declare dllimport i32 @AdjustWindowRectEx(ptr, i32, i32, i32)
declare dllimport i32 @PeekMessageW(ptr, ptr, i32, i32, i32)
declare dllimport i32 @TranslateMessage(ptr)
declare dllimport i64 @DispatchMessageW(ptr)
declare dllimport i32 @MsgWaitForMultipleObjects(i32, ptr, i32, i32, i32)
declare dllimport ptr @GetDC(ptr)
declare dllimport i32 @ReleaseDC(ptr, ptr)
declare dllimport i16 @GetKeyState(i32)
declare dllimport i64 @SetWindowLongPtrW(ptr, i32, i64)
declare dllimport i64 @GetWindowLongPtrW(ptr, i32)
declare dllimport ptr @LoadCursorW(ptr, ptr)
declare dllimport i32 @ValidateRect(ptr, ptr)
declare dllimport i32 @ScreenToClient(ptr, ptr)
declare dllimport i32 @StretchDIBits(ptr, i32, i32, i32, i32, i32, i32, i32, i32, ptr, ptr, i32, i32)

@w_cls_name = private unnamed_addr constant [16 x i16] [i16 76, i16 77, i16 76, i16 78, i16 97, i16 116, i16 105, i16 118, i16 101, i16 87, i16 105, i16 110, i16 100, i16 111, i16 119, i16 0], align 2
@w_def_title = private unnamed_addr constant [4 x i16] [i16 76, i16 77, i16 76, i16 0], align 2
@k_win_digit_hi = private unnamed_addr constant [10 x i8] [
  i8 41, i8 33, i8 64, i8 35, i8 36, i8 37, i8 94, i8 38, i8 42, i8 40
], align 1
@g_win_cls_reg = internal global i32 0, align 4

; The allocation includes target padding, including the complete event ring.
define hidden ptr @lml_win_gui_alloc() nounwind {
entry:
  %bytes = ptrtoint ptr getelementptr (%struct.LmlWinGui, ptr null, i64 1) to i64
  %win = call ptr @lml_alloc_zero(i64 %bytes)
  ret ptr %win
}

define hidden void @lml_win_queue_push(ptr %win, ptr captures(none) %ev) nounwind {
entry:
  %cnt_p = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 7
  %tail_p = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 6
  %cnt = load i32, ptr %cnt_p, align 4
  %full = icmp sge i32 %cnt, 64
  br i1 %full, label %done, label %push
push:
  %tail = load i32, ptr %tail_p, align 4
  %t64 = zext i32 %tail to i64
  %slot = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 9, i64 %t64
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %slot, ptr align 4 %ev, i64 ptrtoint (ptr getelementptr (%struct.LmlOsEvent, ptr null, i64 1) to i64), i1 false)
  %tail1 = add i32 %tail, 1
  %tail_n = and i32 %tail1, 63
  %cnt1 = add i32 %cnt, 1
  store i32 %tail_n, ptr %tail_p, align 4
  store i32 %cnt1, ptr %cnt_p, align 4
  br label %done
done:
  ret void
}

define hidden i32 @lml_win_queue_pop(ptr %win, ptr captures(none) %out_ev) nounwind {
entry:
  %cnt_p = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 7
  %head_p = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 5
  %cnt = load i32, ptr %cnt_p, align 4
  %empty = icmp sle i32 %cnt, 0
  br i1 %empty, label %ret0, label %pop
pop:
  %head = load i32, ptr %head_p, align 4
  %h64 = zext i32 %head to i64
  %slot = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 9, i64 %h64
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %out_ev, ptr align 4 %slot, i64 ptrtoint (ptr getelementptr (%struct.LmlOsEvent, ptr null, i64 1) to i64), i1 false)
  %head1 = add i32 %head, 1
  %head_n = and i32 %head1, 63
  %cnt1 = sub i32 %cnt, 1
  store i32 %head_n, ptr %head_p, align 4
  store i32 %cnt1, ptr %cnt_p, align 4
  ret i32 1
ret0:
  ret i32 0
}

define internal void @win_push_key(ptr %win, i32 %vk, i32 %pressed, i32 %repeat) nounwind {
entry:
  %ev = alloca %struct.LmlOsEvent, align 4
  call void @llvm.memset.p0.i64(ptr align 4 %ev, i8 0, i64 ptrtoint (ptr getelementptr (%struct.LmlOsEvent, ptr null, i64 1) to i64), i1 false)
  %ks_sh = call i16 @GetKeyState(i32 16) ; VK_SHIFT
  %ks_ct = call i16 @GetKeyState(i32 17) ; VK_CONTROL
  %ks_al = call i16 @GetKeyState(i32 18) ; VK_MENU
  %ks_cp = call i16 @GetKeyState(i32 20) ; VK_CAPITAL
  %sh_on = icmp slt i16 %ks_sh, 0
  %ct_on = icmp slt i16 %ks_ct, 0
  %al_on = icmp slt i16 %ks_al, 0
  %cp_b = and i16 %ks_cp, 1
  %cp_on = icmp ne i16 %cp_b, 0
  %m_sh = select i1 %sh_on, i32 1, i32 0
  %m_ct = select i1 %ct_on, i32 2, i32 0
  %m_al = select i1 %al_on, i32 4, i32 0
  %m01 = or i32 %m_sh, %m_ct
  %mods = or i32 %m01, %m_al

  switch i32 %vk, label %chk_ranges [
    i32 13,  label %k_enter
    i32 27,  label %k_esc
    i32 8,   label %k_bs
    i32 9,   label %k_tab
    i32 32,  label %k_space
    i32 38,  label %k_up
    i32 40,  label %k_down
    i32 37,  label %k_left
    i32 39,  label %k_right
    i32 33,  label %k_pgup
    i32 34,  label %k_pgdn
    i32 36,  label %k_home
    i32 35,  label %k_end
    i32 46,  label %k_del
    i32 186, label %k_oem_semi
    i32 187, label %k_oem_eq
    i32 188, label %k_oem_comma
    i32 189, label %k_oem_minus
    i32 190, label %k_oem_dot
    i32 191, label %k_oem_slash
    i32 192, label %k_oem_grave
    i32 219, label %k_oem_lbr
    i32 220, label %k_oem_bslash
    i32 221, label %k_oem_rbr
    i32 222, label %k_oem_quote
  ]

k_enter:
  br label %emit
k_esc:
  br label %emit
k_bs:
  br label %emit
k_tab:
  br label %emit
k_space:
  br label %emit
k_up:
  br label %emit
k_down:
  br label %emit
k_left:
  br label %emit
k_right:
  br label %emit
k_pgup:
  br label %emit
k_pgdn:
  br label %emit
k_home:
  br label %emit
k_end:
  br label %emit
k_del:
  br label %emit

k_oem_semi:
  %c_semi = select i1 %sh_on, i32 58, i32 59
  br label %emit_char
k_oem_eq:
  %c_eq = select i1 %sh_on, i32 43, i32 61
  br label %emit_char
k_oem_comma:
  %c_comma = select i1 %sh_on, i32 60, i32 44
  br label %emit_char
k_oem_minus:
  %c_minus = select i1 %sh_on, i32 95, i32 45
  br label %emit_char
k_oem_dot:
  %c_dot = select i1 %sh_on, i32 62, i32 46
  br label %emit_char
k_oem_slash:
  %c_slash = select i1 %sh_on, i32 63, i32 47
  br label %emit_char
k_oem_grave:
  %c_grave = select i1 %sh_on, i32 126, i32 96
  br label %emit_char
k_oem_lbr:
  %c_lbr = select i1 %sh_on, i32 123, i32 91
  br label %emit_char
k_oem_bslash:
  %c_bsl = select i1 %sh_on, i32 124, i32 92
  br label %emit_char
k_oem_rbr:
  %c_rbr = select i1 %sh_on, i32 125, i32 93
  br label %emit_char
k_oem_quote:
  %c_qt = select i1 %sh_on, i32 34, i32 39
  br label %emit_char

chk_ranges:
  ; F1..F12 (112..123)
  %ge_f1 = icmp sge i32 %vk, 112
  %le_f12 = icmp sle i32 %vk, 123
  %is_fk = and i1 %ge_f1, %le_f12
  br i1 %is_fk, label %k_fkey, label %chk_alpha

k_fkey:
  %fnum = sub i32 %vk, 111
  br label %emit

chk_alpha:
  ; 'A'..'Z' (65..90)
  %ge_a = icmp sge i32 %vk, 65
  %le_z = icmp sle i32 %vk, 90
  %is_alpha = and i1 %ge_a, %le_z
  br i1 %is_alpha, label %k_alpha, label %chk_digit

k_alpha:
  %upper = xor i1 %sh_on, %cp_on
  %lo_ch = add i32 %vk, 32
  %c_alpha = select i1 %upper, i32 %vk, i32 %lo_ch
  br label %emit_char

chk_digit:
  ; '0'..'9' (48..57)
  %ge_0 = icmp sge i32 %vk, 48
  %le_9 = icmp sle i32 %vk, 57
  %is_dig = and i1 %ge_0, %le_9
  br i1 %is_dig, label %k_digit, label %k_other

k_digit:
  %didx = sub i32 %vk, 48
  %di64 = zext i32 %didx to i64
  %dp = getelementptr [10 x i8], ptr @k_win_digit_hi, i64 0, i64 %di64
  %dhi8 = load i8, ptr %dp, align 1
  %dhi = zext i8 %dhi8 to i32
  %c_dig = select i1 %sh_on, i32 %dhi, i32 %vk
  br label %emit_char

k_other:
  br label %emit

emit_char:
  %ch_val = phi i32 [ %c_semi, %k_oem_semi ], [ %c_eq, %k_oem_eq ], [ %c_comma, %k_oem_comma ],
                    [ %c_minus, %k_oem_minus ], [ %c_dot, %k_oem_dot ], [ %c_slash, %k_oem_slash ],
                    [ %c_grave, %k_oem_grave ], [ %c_lbr, %k_oem_lbr ], [ %c_bsl, %k_oem_bslash ],
                    [ %c_rbr, %k_oem_rbr ], [ %c_qt, %k_oem_quote ], [ %c_alpha, %k_alpha ],
                    [ %c_dig, %k_digit ]
  br label %emit

emit:
  %kind = phi i32 [ 2, %k_enter ], [ 3, %k_esc ], [ 4, %k_bs ], [ 5, %k_tab ],
                  [ 6, %k_space ], [ 7, %k_up ], [ 8, %k_down ], [ 9, %k_left ],
                  [ 10, %k_right ], [ 11, %k_pgup ], [ 12, %k_pgdn ], [ 13, %k_home ],
                  [ 14, %k_end ], [ 15, %k_del ], [ 16, %k_fkey ], [ 1, %emit_char ],
                  [ 0, %k_other ]
  %param = phi i32 [ 0, %k_enter ], [ 0, %k_esc ], [ 0, %k_bs ], [ 0, %k_tab ],
                   [ 0, %k_space ], [ 0, %k_up ], [ 0, %k_down ], [ 0, %k_left ],
                   [ 0, %k_right ], [ 0, %k_pgup ], [ 0, %k_pgdn ], [ 0, %k_home ],
                   [ 0, %k_end ], [ 0, %k_del ], [ %fnum, %k_fkey ], [ %ch_val, %emit_char ],
                   [ 0, %k_other ]
  %t_p = getelementptr %struct.LmlOsEvent, ptr %ev, i64 0, i32 0
  %k0 = getelementptr %struct.LmlOsEvent, ptr %ev, i64 0, i32 3, i32 0
  %k1 = getelementptr %struct.LmlOsEvent, ptr %ev, i64 0, i32 3, i32 1
  %k2 = getelementptr %struct.LmlOsEvent, ptr %ev, i64 0, i32 3, i32 2
  %k3 = getelementptr %struct.LmlOsEvent, ptr %ev, i64 0, i32 3, i32 3
  %k4 = getelementptr %struct.LmlOsEvent, ptr %ev, i64 0, i32 3, i32 4
  store i32 3, ptr %t_p, align 4
  store i32 %kind, ptr %k0, align 4
  store i32 %param, ptr %k1, align 4
  store i32 %pressed, ptr %k2, align 4
  store i32 %repeat, ptr %k3, align 4
  store i32 %mods, ptr %k4, align 4
  call void @lml_win_queue_push(ptr %win, ptr %ev)
  ret void
}

define internal void @win_push_ptr(ptr %win, i32 %pkind, i32 %btn, i32 %x, i32 %y, float %dy, i32 %mods) nounwind {
entry:
  %ev = alloca %struct.LmlOsEvent, align 4
  call void @llvm.memset.p0.i64(ptr align 4 %ev, i8 0, i64 ptrtoint (ptr getelementptr (%struct.LmlOsEvent, ptr null, i64 1) to i64), i1 false)
  %t_p = getelementptr %struct.LmlOsEvent, ptr %ev, i64 0, i32 0
  %p0 = getelementptr %struct.LmlOsEvent, ptr %ev, i64 0, i32 4, i32 0
  %p1 = getelementptr %struct.LmlOsEvent, ptr %ev, i64 0, i32 4, i32 1
  %p2 = getelementptr %struct.LmlOsEvent, ptr %ev, i64 0, i32 4, i32 2
  %p3 = getelementptr %struct.LmlOsEvent, ptr %ev, i64 0, i32 4, i32 3
  %p4 = getelementptr %struct.LmlOsEvent, ptr %ev, i64 0, i32 4, i32 4
  %p5 = getelementptr %struct.LmlOsEvent, ptr %ev, i64 0, i32 4, i32 5
  store i32 4, ptr %t_p, align 4
  store i32 %pkind, ptr %p0, align 4
  store i32 %btn, ptr %p1, align 4
  store i32 %x, ptr %p2, align 4
  store i32 %y, ptr %p3, align 4
  store float %dy, ptr %p4, align 4
  store i32 %mods, ptr %p5, align 4
  call void @lml_win_queue_push(ptr %win, ptr %ev)
  ret void
}

define internal i64 @lml_win_wndproc(ptr %hwnd, i32 %msg, i64 %wparam, i64 %lparam) nounwind {
entry:
  %ev = alloca %struct.LmlOsEvent, align 4
  %pt = alloca %struct.WinPoint, align 4
  %ud = call i64 @GetWindowLongPtrW(ptr %hwnd, i32 -21) ; GWLP_USERDATA = -21
  %has_win = icmp ne i64 %ud, 0
  br i1 %has_win, label %dispatch, label %def_proc

dispatch:
  %win = inttoptr i64 %ud to ptr
  switch i32 %msg, label %def_proc [
    i32 5,   label %on_size
    i32 15,  label %on_paint
    i32 16,  label %on_close
    i32 36,  label %on_minmax
    i32 256, label %on_keydown
    i32 257, label %on_keyup
    i32 260, label %on_syskeydown
    i32 261, label %on_syskeyup
    i32 512, label %on_mousemove
    i32 513, label %on_lbtn_down
    i32 514, label %on_lbtn_up
    i32 516, label %on_rbtn_down
    i32 517, label %on_rbtn_up
    i32 519, label %on_mbtn_down
    i32 520, label %on_mbtn_up
    i32 522, label %on_wheel
  ]

on_size:
  %w64 = and i64 %lparam, 65535
  %h64s = lshr i64 %lparam, 16
  %h64 = and i64 %h64s, 65535
  %nw = trunc i64 %w64 to i32
  %nh = trunc i64 %h64 to i32
  %wp = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 1
  %hp = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 2
  store i32 %nw, ptr %wp, align 4
  store i32 %nh, ptr %hp, align 4
  %nw_pos = icmp sgt i32 %nw, 0
  %nh_pos = icmp sgt i32 %nh, 0
  %sz_pos = and i1 %nw_pos, %nh_pos
  br i1 %sz_pos, label %push_size, label %ret_zero
push_size:
  call void @llvm.memset.p0.i64(ptr align 4 %ev, i8 0, i64 ptrtoint (ptr getelementptr (%struct.LmlOsEvent, ptr null, i64 1) to i64), i1 false)
  %st_p = getelementptr %struct.LmlOsEvent, ptr %ev, i64 0, i32 0
  %sw_p = getelementptr %struct.LmlOsEvent, ptr %ev, i64 0, i32 1
  %sh_p = getelementptr %struct.LmlOsEvent, ptr %ev, i64 0, i32 2
  store i32 2, ptr %st_p, align 4 ; Resize
  store i32 %nw, ptr %sw_p, align 4
  store i32 %nh, ptr %sh_p, align 4
  call void @lml_win_queue_push(ptr %win, ptr %ev)
  br label %ret_zero

on_paint:
  %vr = call i32 @ValidateRect(ptr %hwnd, ptr null)
  call void @llvm.memset.p0.i64(ptr align 4 %ev, i8 0, i64 ptrtoint (ptr getelementptr (%struct.LmlOsEvent, ptr null, i64 1) to i64), i1 false)
  %pt_p = getelementptr %struct.LmlOsEvent, ptr %ev, i64 0, i32 0
  store i32 5, ptr %pt_p, align 4 ; Expose
  call void @lml_win_queue_push(ptr %win, ptr %ev)
  br label %ret_zero

on_close:
  call void @llvm.memset.p0.i64(ptr align 4 %ev, i8 0, i64 ptrtoint (ptr getelementptr (%struct.LmlOsEvent, ptr null, i64 1) to i64), i1 false)
  %cl_p = getelementptr %struct.LmlOsEvent, ptr %ev, i64 0, i32 0
  store i32 1, ptr %cl_p, align 4 ; Close
  call void @lml_win_queue_push(ptr %win, ptr %ev)
  br label %ret_zero

on_minmax:
  %mw_p = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 3
  %mh_p = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 4
  %mw = load i32, ptr %mw_p, align 4
  %mh = load i32, ptr %mh_p, align 4
  %mw_pos = icmp sgt i32 %mw, 0
  %mh_pos = icmp sgt i32 %mh, 0
  %has_min = and i1 %mw_pos, %mh_pos
  br i1 %has_min, label %set_minmax, label %def_proc
set_minmax:
  %mmi = inttoptr i64 %lparam to ptr
  %mmi_x = getelementptr i8, ptr %mmi, i64 24
  %mmi_y = getelementptr i8, ptr %mmi, i64 28
  store i32 %mw, ptr %mmi_x, align 4
  store i32 %mh, ptr %mmi_y, align 4
  br label %ret_zero

on_keydown:
  %vk_d = trunc i64 %wparam to i32
  %rep_b = lshr i64 %lparam, 30
  %rep_m = and i64 %rep_b, 1
  %rep_d = trunc i64 %rep_m to i32
  call void @win_push_key(ptr %win, i32 %vk_d, i32 1, i32 %rep_d)
  br label %ret_zero

on_keyup:
  %vk_u = trunc i64 %wparam to i32
  call void @win_push_key(ptr %win, i32 %vk_u, i32 0, i32 0)
  br label %ret_zero

on_syskeydown:
  %vk_sd = trunc i64 %wparam to i32
  %srep_b = lshr i64 %lparam, 30
  %srep_m = and i64 %srep_b, 1
  %srep_d = trunc i64 %srep_m to i32
  call void @win_push_key(ptr %win, i32 %vk_sd, i32 1, i32 %srep_d)
  br label %def_proc

on_syskeyup:
  %vk_su = trunc i64 %wparam to i32
  call void @win_push_key(ptr %win, i32 %vk_su, i32 0, i32 0)
  br label %def_proc

on_mousemove:
  %mmx16 = trunc i64 %lparam to i16
  %mmy_sh = lshr i64 %lparam, 16
  %mmy16 = trunc i64 %mmy_sh to i16
  %mmx = sext i16 %mmx16 to i32
  %mmy = sext i16 %mmy16 to i32
  call void @win_push_ptr(ptr %win, i32 0, i32 0, i32 %mmx, i32 %mmy, float 0.000000e+00, i32 0)
  br label %ret_zero

on_lbtn_down:
  %ldx16 = trunc i64 %lparam to i16
  %ldy_sh = lshr i64 %lparam, 16
  %ldy16 = trunc i64 %ldy_sh to i16
  %ldx = sext i16 %ldx16 to i32
  %ldy = sext i16 %ldy16 to i32
  call void @win_push_ptr(ptr %win, i32 1, i32 0, i32 %ldx, i32 %ldy, float 0.000000e+00, i32 0)
  br label %ret_zero

on_lbtn_up:
  %lux16 = trunc i64 %lparam to i16
  %luy_sh = lshr i64 %lparam, 16
  %luy16 = trunc i64 %luy_sh to i16
  %lux = sext i16 %lux16 to i32
  %luy = sext i16 %luy16 to i32
  call void @win_push_ptr(ptr %win, i32 2, i32 0, i32 %lux, i32 %luy, float 0.000000e+00, i32 0)
  br label %ret_zero

on_rbtn_down:
  %rdx16 = trunc i64 %lparam to i16
  %rdy_sh = lshr i64 %lparam, 16
  %rdy16 = trunc i64 %rdy_sh to i16
  %rdx = sext i16 %rdx16 to i32
  %rdy = sext i16 %rdy16 to i32
  call void @win_push_ptr(ptr %win, i32 1, i32 1, i32 %rdx, i32 %rdy, float 0.000000e+00, i32 0)
  br label %ret_zero

on_rbtn_up:
  %rux16 = trunc i64 %lparam to i16
  %ruy_sh = lshr i64 %lparam, 16
  %ruy16 = trunc i64 %ruy_sh to i16
  %rux = sext i16 %rux16 to i32
  %ruy = sext i16 %ruy16 to i32
  call void @win_push_ptr(ptr %win, i32 2, i32 1, i32 %rux, i32 %ruy, float 0.000000e+00, i32 0)
  br label %ret_zero

on_mbtn_down:
  %mdx16 = trunc i64 %lparam to i16
  %mdy_sh = lshr i64 %lparam, 16
  %mdy16 = trunc i64 %mdy_sh to i16
  %mdx = sext i16 %mdx16 to i32
  %mdy = sext i16 %mdy16 to i32
  call void @win_push_ptr(ptr %win, i32 1, i32 2, i32 %mdx, i32 %mdy, float 0.000000e+00, i32 0)
  br label %ret_zero

on_mbtn_up:
  %mux16 = trunc i64 %lparam to i16
  %muy_sh = lshr i64 %lparam, 16
  %muy16 = trunc i64 %muy_sh to i16
  %mux = sext i16 %mux16 to i32
  %muy = sext i16 %muy16 to i32
  call void @win_push_ptr(ptr %win, i32 2, i32 2, i32 %mux, i32 %muy, float 0.000000e+00, i32 0)
  br label %ret_zero

on_wheel:
  %wd_sh = lshr i64 %wparam, 16
  %wd16 = trunc i64 %wd_sh to i16
  %wd32 = sext i16 %wd16 to i32
  %wdf = sitofp i32 %wd32 to float
  %wdy = fdiv float %wdf, 1.200000e+02
  %wx16 = trunc i64 %lparam to i16
  %wy_sh = lshr i64 %lparam, 16
  %wy16 = trunc i64 %wy_sh to i16
  %wx32 = sext i16 %wx16 to i32
  %wy32 = sext i16 %wy16 to i32
  %pt0 = getelementptr %struct.WinPoint, ptr %pt, i64 0, i32 0
  %pt1 = getelementptr %struct.WinPoint, ptr %pt, i64 0, i32 1
  store i32 %wx32, ptr %pt0, align 4
  store i32 %wy32, ptr %pt1, align 4
  %sc = call i32 @ScreenToClient(ptr %hwnd, ptr %pt)
  %cx = load i32, ptr %pt0, align 4
  %cy = load i32, ptr %pt1, align 4
  %wlo = trunc i64 %wparam to i32
  %wsh_m = and i32 %wlo, 4 ; MK_SHIFT
  %wct_m = and i32 %wlo, 8 ; MK_CONTROL
  %wal_ks = call i16 @GetKeyState(i32 18) ; VK_MENU
  %wsh_b = icmp ne i32 %wsh_m, 0
  %wct_b = icmp ne i32 %wct_m, 0
  %wal_b = icmp slt i16 %wal_ks, 0
  %wm_sh = select i1 %wsh_b, i32 1, i32 0
  %wm_ct = select i1 %wct_b, i32 2, i32 0
  %wm_al = select i1 %wal_b, i32 4, i32 0
  %wm01 = or i32 %wm_sh, %wm_ct
  %wmods = or i32 %wm01, %wm_al
  call void @win_push_ptr(ptr %win, i32 3, i32 0, i32 %cx, i32 %cy, float %wdy, i32 %wmods)
  br label %ret_zero

ret_zero:
  ret i64 0

def_proc:
  %r = call i64 @DefWindowProcW(ptr %hwnd, i32 %msg, i64 %wparam, i64 %lparam)
  ret i64 %r
}

; API: Open a native window using a UTF-8 title, initial and minimum sizes. Returns an owned handle or null, including on macOS.
define dso_local ptr @lml_window_open(ptr captures(address_is_null) %title, i32 %init_w, i32 %init_h, i32 %min_w, i32 %min_h) nounwind {
entry:
  %wc = alloca %struct.WinWndClassExW, align 8
  %rc = alloca %struct.WinRect, align 4
  %valid_w = icmp ult i32 %init_w, 32768
  %valid_h = icmp ult i32 %init_h, 32768
  %positive_w = icmp sgt i32 %init_w, 0
  %positive_h = icmp sgt i32 %init_h, 0
  %bounded = and i1 %valid_w, %valid_h
  %positive = and i1 %positive_w, %positive_h
  %valid_size = and i1 %bounded, %positive
  br i1 %valid_size, label %open_native, label %invalid_size
invalid_size:
  ret ptr null
open_native:
  %hinst = call ptr @GetModuleHandleW(ptr null)
  %reg = load atomic i32, ptr @g_win_cls_reg acquire, align 4
  %need_reg = icmp eq i32 %reg, 0
  br i1 %need_reg, label %do_reg, label %after_reg

do_reg:
  call void @llvm.memset.p0.i64(ptr align 8 %wc, i8 0, i64 80, i1 false)
  %c0 = getelementptr %struct.WinWndClassExW, ptr %wc, i64 0, i32 0
  %c1 = getelementptr %struct.WinWndClassExW, ptr %wc, i64 0, i32 1
  %c2 = getelementptr %struct.WinWndClassExW, ptr %wc, i64 0, i32 2
  %c5 = getelementptr %struct.WinWndClassExW, ptr %wc, i64 0, i32 5
  %c7 = getelementptr %struct.WinWndClassExW, ptr %wc, i64 0, i32 7
  %c10 = getelementptr %struct.WinWndClassExW, ptr %wc, i64 0, i32 10
  store i32 80, ptr %c0, align 4
  store i32 35, ptr %c1, align 4 ; CS_VREDRAW | CS_HREDRAW | CS_OWNDC
  store ptr @lml_win_wndproc, ptr %c2, align 8
  store ptr %hinst, ptr %c5, align 8
  %cur = call ptr @LoadCursorW(ptr null, ptr inttoptr (i64 32512 to ptr)) ; IDC_ARROW
  store ptr %cur, ptr %c7, align 8
  store ptr @w_cls_name, ptr %c10, align 8
  %atom = call i16 @RegisterClassExW(ptr %wc)
  %reg_ok = icmp ne i16 %atom, 0
  br i1 %reg_ok, label %reg_done, label %reg_err
reg_err:
  %gle = call i32 @GetLastError()
  %exists = icmp eq i32 %gle, 1410 ; ERROR_CLASS_ALREADY_EXISTS
  br i1 %exists, label %reg_done, label %ret_null
reg_done:
  store atomic i32 1, ptr @g_win_cls_reg release, align 4
  br label %after_reg

after_reg:
  %win = call ptr @lml_win_gui_alloc()
  %w_ok = icmp ne ptr %win, null
  br i1 %w_ok, label %calc_rects, label %ret_null

calc_rects:
  %r0 = getelementptr %struct.WinRect, ptr %rc, i64 0, i32 0
  %r1 = getelementptr %struct.WinRect, ptr %rc, i64 0, i32 1
  %r2 = getelementptr %struct.WinRect, ptr %rc, i64 0, i32 2
  %r3 = getelementptr %struct.WinRect, ptr %rc, i64 0, i32 3
  store i32 0, ptr %r0, align 4
  store i32 0, ptr %r1, align 4
  store i32 %init_w, ptr %r2, align 4
  store i32 %init_h, ptr %r3, align 4
  ; WS_OVERLAPPEDWINDOW = 0x00CF0000 = 13565952
  %ar1 = call i32 @AdjustWindowRectEx(ptr %rc, i32 13565952, i32 0, i32 0)
  %rl1 = load i32, ptr %r0, align 4
  %rt1 = load i32, ptr %r1, align 4
  %rr1 = load i32, ptr %r2, align 4
  %rb1 = load i32, ptr %r3, align 4
  %out_w = sub i32 %rr1, %rl1
  %out_h = sub i32 %rb1, %rt1

  %mw_pos = icmp sgt i32 %min_w, 0
  %mh_pos = icmp sgt i32 %min_h, 0
  %has_min = and i1 %mw_pos, %mh_pos
  br i1 %has_min, label %calc_min, label %conv_title

calc_min:
  %mw_gt = icmp sgt i32 %min_w, 32767
  %mw_c = select i1 %mw_gt, i32 32767, i32 %min_w
  %mh_gt = icmp sgt i32 %min_h, 32767
  %mh_c = select i1 %mh_gt, i32 32767, i32 %min_h
  store i32 0, ptr %r0, align 4
  store i32 0, ptr %r1, align 4
  store i32 %mw_c, ptr %r2, align 4
  store i32 %mh_c, ptr %r3, align 4
  %ar2 = call i32 @AdjustWindowRectEx(ptr %rc, i32 13565952, i32 0, i32 0)
  %ml = load i32, ptr %r0, align 4
  %mt = load i32, ptr %r1, align 4
  %mr = load i32, ptr %r2, align 4
  %mb = load i32, ptr %r3, align 4
  %mw_out = sub i32 %mr, %ml
  %mh_out = sub i32 %mb, %mt
  %f3 = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 3
  %f4 = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 4
  store i32 %mw_out, ptr %f3, align 4
  store i32 %mh_out, ptr %f4, align 4
  br label %conv_title

conv_title:
  %has_t = icmp ne ptr %title, null
  br i1 %has_t, label %alloc_title, label %create_win
alloc_title:
  %wt_alloc = call ptr @lml_utf8_to_utf16_alloc(ptr %title, i32 -1)
  br label %create_win

create_win:
  %wt_raw = phi ptr [ null, %conv_title ], [ %wt_alloc, %alloc_title ]
  %wt_nn = icmp ne ptr %wt_raw, null
  %wt_use = select i1 %wt_nn, ptr %wt_raw, ptr @w_def_title
  ; CW_USEDEFAULT = -2147483648
  %hwnd = call ptr @CreateWindowExW(i32 0, ptr @w_cls_name, ptr %wt_use, i32 13565952, i32 -2147483648, i32 -2147483648, i32 %out_w, i32 %out_h, ptr null, ptr null, ptr %hinst, ptr null)
  call void @lml_free(ptr %wt_raw)
  %h_ok = icmp ne ptr %hwnd, null
  br i1 %h_ok, label %finish_open, label %fail_free

finish_open:
  %f0 = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 0
  %f1 = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 1
  %f2 = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 2
  store ptr %hwnd, ptr %f0, align 8
  store i32 %init_w, ptr %f1, align 4
  store i32 %init_h, ptr %f2, align 4
  %win_i = ptrtoint ptr %win to i64
  %prev = call i64 @SetWindowLongPtrW(ptr %hwnd, i32 -21, i64 %win_i)
  %sw = call i32 @ShowWindow(ptr %hwnd, i32 5) ; SW_SHOW
  %gcr = call i32 @GetClientRect(ptr %hwnd, ptr %rc)
  %gcr_ok = icmp ne i32 %gcr, 0
  br i1 %gcr_ok, label %upd_sz, label %ret_win

upd_sz:
  %cl = load i32, ptr %r0, align 4
  %ct = load i32, ptr %r1, align 4
  %cr = load i32, ptr %r2, align 4
  %cb = load i32, ptr %r3, align 4
  %cw = sub i32 %cr, %cl
  %ch = sub i32 %cb, %ct
  %cw_pos = icmp sgt i32 %cw, 0
  %ch_pos = icmp sgt i32 %ch, 0
  %c_ok = and i1 %cw_pos, %ch_pos
  br i1 %c_ok, label %store_sz, label %ret_win
store_sz:
  store i32 %cw, ptr %f1, align 4
  store i32 %ch, ptr %f2, align 4
  br label %ret_win

ret_win:
  ret ptr %win

fail_free:
  call void @lml_free(ptr %win)
  br label %ret_null

ret_null:
  ret ptr null
}

; API: Release an open window on its owning thread. Null is ignored.
define dso_local void @lml_window_close(ptr %win) nounwind {
entry:
  %is_null = icmp eq ptr %win, null
  br i1 %is_null, label %done, label %cleanup
cleanup:
  %f0 = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 0
  %hwnd = load ptr, ptr %f0, align 8
  %has_h = icmp ne ptr %hwnd, null
  br i1 %has_h, label %do_destroy, label %do_free
do_destroy:
  %ig1 = call i64 @SetWindowLongPtrW(ptr %hwnd, i32 -21, i64 0)
  %ig2 = call i32 @DestroyWindow(ptr %hwnd)
  store ptr null, ptr %f0, align 8
  br label %do_free
do_free:
  call void @lml_free(ptr %win)
  br label %done
done:
  ret void
}

; API: Write the current client size in pixels to two i32 outputs. Null handle yields zeros.
define dso_local void @lml_window_size(ptr %win, ptr captures(none) %out_w, ptr captures(none) %out_h) nounwind {
entry:
  %rc = alloca %struct.WinRect, align 4
  %is_null = icmp eq ptr %win, null
  br i1 %is_null, label %zero, label %chk_hwnd
zero:
  store i32 0, ptr %out_w, align 4
  store i32 0, ptr %out_h, align 4
  ret void
chk_hwnd:
  %f0 = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 0
  %f1 = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 1
  %f2 = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 2
  %hwnd = load ptr, ptr %f0, align 8
  %has_h = icmp ne ptr %hwnd, null
  br i1 %has_h, label %query_rect, label %stored
query_rect:
  %ok = call i32 @GetClientRect(ptr %hwnd, ptr %rc)
  %r_ok = icmp ne i32 %ok, 0
  br i1 %r_ok, label %use_rect, label %stored
use_rect:
  %r0 = getelementptr %struct.WinRect, ptr %rc, i64 0, i32 0
  %r1 = getelementptr %struct.WinRect, ptr %rc, i64 0, i32 1
  %r2 = getelementptr %struct.WinRect, ptr %rc, i64 0, i32 2
  %r3 = getelementptr %struct.WinRect, ptr %rc, i64 0, i32 3
  %l = load i32, ptr %r0, align 4
  %t = load i32, ptr %r1, align 4
  %r = load i32, ptr %r2, align 4
  %b = load i32, ptr %r3, align 4
  %w = sub i32 %r, %l
  %h = sub i32 %b, %t
  store i32 %w, ptr %f1, align 4
  store i32 %h, ptr %f2, align 4
  store i32 %w, ptr %out_w, align 4
  store i32 %h, ptr %out_h, align 4
  ret void
stored:
  %sw = load i32, ptr %f1, align 4
  %sh = load i32, ptr %f2, align 4
  store i32 %sw, ptr %out_w, align 4
  store i32 %sh, ptr %out_h, align 4
  ret void
}

; API: Poll into a writable 56-byte event record with a millisecond timeout. Return 1 for an event, 0 for timeout, negative for failure.
define dso_local i32 @lml_window_poll_event(ptr %win, i32 %timeout_ms, ptr captures(none) %out_ev) nounwind {
entry:
  %msg = alloca %struct.WinMsg, align 8
  call void @llvm.memset.p0.i64(ptr align 4 %out_ev, i8 0, i64 ptrtoint (ptr getelementptr (%struct.LmlOsEvent, ptr null, i64 1) to i64), i1 false)
  %is_null = icmp eq ptr %win, null
  br i1 %is_null, label %ret_fatal, label %prep

prep:
  %cnt_p = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 7
  %cl_p = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 8
  %now0 = call i64 @lml_time_monotonic_ns()
  %has_to = icmp sgt i32 %timeout_ms, 0
  %tms_z = zext i32 %timeout_ms to i64
  %tms64 = select i1 %has_to, i64 %tms_z, i64 0
  %dur_ns = mul i64 %tms64, 1000000
  %deadline = add i64 %now0, %dur_ns
  br label %pump_loop

pump_loop:
  %qcnt = load i32, ptr %cnt_p, align 4
  %qroom = icmp slt i32 %qcnt, 56
  br i1 %qroom, label %do_peek, label %try_pop

do_peek:
  %got_m = call i32 @PeekMessageW(ptr %msg, ptr null, i32 0, i32 0, i32 1) ; PM_REMOVE = 1
  %has_m = icmp ne i32 %got_m, 0
  br i1 %has_m, label %handle_msg, label %try_pop

handle_msg:
  %m_id_p = getelementptr %struct.WinMsg, ptr %msg, i64 0, i32 1
  %m_id = load i32, ptr %m_id_p, align 4
  %is_quit = icmp eq i32 %m_id, 18 ; WM_QUIT
  br i1 %is_quit, label %mark_quit, label %disp_msg

mark_quit:
  store i32 1, ptr %cl_p, align 4
  br label %try_pop

disp_msg:
  %tr = call i32 @TranslateMessage(ptr %msg)
  %dr = call i64 @DispatchMessageW(ptr %msg)
  br label %pump_loop

try_pop:
  %popped = call i32 @lml_win_queue_pop(ptr %win, ptr %out_ev)
  %got_ev = icmp ne i32 %popped, 0
  br i1 %got_ev, label %ret_ev, label %chk_closed

chk_closed:
  %cl = load i32, ptr %cl_p, align 4
  %is_cl = icmp ne i32 %cl, 0
  br i1 %is_cl, label %ret_fatal, label %chk_wait

chk_wait:
  br i1 %has_to, label %calc_wait, label %ret_none

calc_wait:
  %now = call i64 @lml_time_monotonic_ns()
  %expired = icmp uge i64 %now, %deadline
  br i1 %expired, label %ret_none, label %do_wait

do_wait:
  %rem_ns = sub i64 %deadline, %now
  %rem_ms64 = udiv i64 %rem_ns, 1000000
  %rem_pos = icmp ugt i64 %rem_ms64, 0
  %wait_ms64 = select i1 %rem_pos, i64 %rem_ms64, i64 1
  %wait_gt = icmp ugt i64 %wait_ms64, 60000
  %wait_cl = select i1 %wait_gt, i64 60000, i64 %wait_ms64
  %wait_ms = trunc i64 %wait_cl to i32
  ; QS_ALLINPUT = 0x04FF = 1279
  %wr = call i32 @MsgWaitForMultipleObjects(i32 0, ptr null, i32 0, i32 %wait_ms, i32 1279)
  br label %pump_loop

ret_ev:
  ret i32 1
ret_none:
  ret i32 0
ret_fatal:
  ret i32 -1
}

; API: Present width by height tightly packed XRGB8888 pixels. Return zero on failure.
define dso_local i32 @lml_window_present(ptr %win, ptr captures(address_is_null) %xrgb_u32, i32 %w, i32 %h) nounwind {
entry:
  %bmi = alloca %struct.WinBitmapInfo, align 4
  %bad_w0 = icmp sle i32 %w, 0
  %bad_w1 = icmp sgt i32 %w, 32767
  %bad_w = or i1 %bad_w0, %bad_w1
  %bad_h0 = icmp sle i32 %h, 0
  %bad_h1 = icmp sgt i32 %h, 32767
  %bad_h = or i1 %bad_h0, %bad_h1
  %is_null = icmp eq ptr %win, null
  %pix_null = icmp eq ptr %xrgb_u32, null
  %bad0 = or i1 %bad_w, %bad_h
  %bad1 = or i1 %is_null, %pix_null
  %bad = or i1 %bad0, %bad1
  br i1 %bad, label %ret0, label %get_dc

get_dc:
  %f0 = getelementptr %struct.LmlWinGui, ptr %win, i64 0, i32 0
  %hwnd = load ptr, ptr %f0, align 8
  %no_h = icmp eq ptr %hwnd, null
  br i1 %no_h, label %ret0, label %do_blit

do_blit:
  %hdc = call ptr @GetDC(ptr %hwnd)
  %no_dc = icmp eq ptr %hdc, null
  br i1 %no_dc, label %ret0, label %fill_bmi

fill_bmi:
  call void @llvm.memset.p0.i64(ptr align 4 %bmi, i8 0, i64 44, i1 false)
  %b0 = getelementptr %struct.WinBitmapInfo, ptr %bmi, i64 0, i32 0, i32 0
  %b1 = getelementptr %struct.WinBitmapInfo, ptr %bmi, i64 0, i32 0, i32 1
  %b2 = getelementptr %struct.WinBitmapInfo, ptr %bmi, i64 0, i32 0, i32 2
  %b3 = getelementptr %struct.WinBitmapInfo, ptr %bmi, i64 0, i32 0, i32 3
  %b4 = getelementptr %struct.WinBitmapInfo, ptr %bmi, i64 0, i32 0, i32 4
  %neg_h = sub i32 0, %h
  store i32 40, ptr %b0, align 4 ; sizeof(BITMAPINFOHEADER)
  store i32 %w, ptr %b1, align 4
  store i32 %neg_h, ptr %b2, align 4 ; top-down DIB
  store i16 1, ptr %b3, align 2 ; biPlanes = 1
  store i16 32, ptr %b4, align 2 ; biBitCount = 32
  ; DIB_RGB_COLORS = 0, SRCCOPY = 0x00CC0020 = 13369376
  %lines = call i32 @StretchDIBits(ptr %hdc, i32 0, i32 0, i32 %w, i32 %h, i32 0, i32 0, i32 %w, i32 %h, ptr %xrgb_u32, ptr %bmi, i32 0, i32 13369376)
  %rel = call i32 @ReleaseDC(ptr %hwnd, ptr %hdc)
  %ok = icmp sgt i32 %lines, 0
  %res = select i1 %ok, i32 1, i32 0
  ret i32 %res

ret0:
  ret i32 0
}

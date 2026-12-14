; lml/win -- Windows platform helpers: single-instance mutex,
; Per-Monitor V2 DPI, work area & popup placement, dark/light theme & accent,
; uxtheme dark context menus, DWM window styling, startup registry, and input.

%struct.LmlRect = type { i32, i32, i32, i32 }
%struct.LmlPoint = type { i32, i32 }
; 0: left, 1: top, 2: right, 3: bottom, 4: scale (float), 5: valid (i32)
%struct.LmlWorkArea = type { i32, i32, i32, i32, float, i32 }

; lml/core & lml-ext/gfx imports
declare ptr @memset(ptr, i32, i64)
declare i64 @lml_pack_point(i32, i32)
declare i32 @lml_wstr_copy(ptr, i32, ptr)
declare i32 @lml_wstr_append(ptr, i32, ptr)
declare i32 @lml_point_in_rect(i32, i32, ptr)

; Win32 imports
declare dllimport i32 @GetLastError()
declare dllimport ptr @GetCurrentProcess()
declare dllimport i32 @GetCurrentThreadId()
declare dllimport i32 @SetProcessWorkingSetSize(ptr, i64, i64)
declare dllimport i32 @GetModuleFileNameW(ptr, ptr, i32)
declare dllimport ptr @LoadLibraryW(ptr)
declare dllimport ptr @GetProcAddress(ptr, ptr)
declare dllimport ptr @CreateMutexW(ptr, i32, ptr)
declare dllimport i32 @CloseHandle(ptr)

declare dllimport i32 @SetProcessDpiAwarenessContext(ptr)
declare dllimport i32 @GetDpiForSystem()
declare dllimport i32 @GetSystemMetricsForDpi(i32, i32)
declare dllimport i32 @GetDpiForMonitor(ptr, i32, ptr, ptr)
declare dllimport i32 @GetCursorPos(ptr)
declare dllimport ptr @MonitorFromPoint(i64, i32)
declare dllimport i32 @GetMonitorInfoW(ptr, ptr)
declare dllimport ptr @GetForegroundWindow()
declare dllimport i32 @IsWindow(ptr)
declare dllimport i32 @GetWindowThreadProcessId(ptr, ptr)
declare dllimport i32 @AttachThreadInput(i32, i32, i32)
declare dllimport i32 @BringWindowToTop(ptr)
declare dllimport i32 @SetForegroundWindow(ptr)
declare dllimport i16 @GetAsyncKeyState(i32)

declare dllimport i32 @RegGetValueW(ptr, ptr, ptr, i32, ptr, ptr, ptr)
declare dllimport i32 @RegSetKeyValueW(ptr, ptr, ptr, i32, ptr, i32)
declare dllimport i32 @RegDeleteKeyValueW(ptr, ptr, ptr)

declare dllimport i32 @DwmSetWindowAttribute(ptr, i32, ptr, i32)

; UTF-16 registry & DLL constants
; "Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
@w_lml_personalize = private unnamed_addr constant [61 x i16] [i16 83, i16 111, i16 102, i16 116, i16 119, i16 97, i16 114, i16 101, i16 92, i16 77, i16 105, i16 99, i16 114, i16 111, i16 115, i16 111, i16 102, i16 116, i16 92, i16 87, i16 105, i16 110, i16 100, i16 111, i16 119, i16 115, i16 92, i16 67, i16 117, i16 114, i16 114, i16 101, i16 110, i16 116, i16 86, i16 101, i16 114, i16 115, i16 105, i16 111, i16 110, i16 92, i16 84, i16 104, i16 101, i16 109, i16 101, i16 115, i16 92, i16 80, i16 101, i16 114, i16 115, i16 111, i16 110, i16 97, i16 108, i16 105, i16 122, i16 101, i16 0], align 2
; "AppsUseLightTheme"
@w_lml_apps_light = private unnamed_addr constant [18 x i16] [i16 65, i16 112, i16 112, i16 115, i16 85, i16 115, i16 101, i16 76, i16 105, i16 103, i16 104, i16 116, i16 84, i16 104, i16 101, i16 109, i16 101, i16 0], align 2
; "SystemUsesLightTheme"
@w_lml_sys_light = private unnamed_addr constant [21 x i16] [i16 83, i16 121, i16 115, i16 116, i16 101, i16 109, i16 85, i16 115, i16 101, i16 115, i16 76, i16 105, i16 103, i16 104, i16 116, i16 84, i16 104, i16 101, i16 109, i16 101, i16 0], align 2
; "Software\Microsoft\Windows\CurrentVersion\Explorer\Accent"
@w_lml_accent_key = private unnamed_addr constant [58 x i16] [i16 83, i16 111, i16 102, i16 116, i16 119, i16 97, i16 114, i16 101, i16 92, i16 77, i16 105, i16 99, i16 114, i16 111, i16 115, i16 111, i16 102, i16 116, i16 92, i16 87, i16 105, i16 110, i16 100, i16 111, i16 119, i16 115, i16 92, i16 67, i16 117, i16 114, i16 114, i16 101, i16 110, i16 116, i16 86, i16 101, i16 114, i16 115, i16 105, i16 111, i16 110, i16 92, i16 69, i16 120, i16 112, i16 108, i16 111, i16 114, i16 101, i16 114, i16 92, i16 65, i16 99, i16 99, i16 101, i16 110, i16 116, i16 0], align 2
; "AccentPalette"
@w_lml_accent_pal = private unnamed_addr constant [14 x i16] [i16 65, i16 99, i16 99, i16 101, i16 110, i16 116, i16 80, i16 97, i16 108, i16 101, i16 116, i16 116, i16 101, i16 0], align 2
; "uxtheme.dll"
@w_lml_uxtheme = private unnamed_addr constant [12 x i16] [i16 117, i16 120, i16 116, i16 104, i16 101, i16 109, i16 101, i16 46, i16 100, i16 108, i16 108, i16 0], align 2
; "Software\Microsoft\Windows\CurrentVersion\Run"
@w_lml_run_key = private unnamed_addr constant [46 x i16] [i16 83, i16 111, i16 102, i16 116, i16 119, i16 97, i16 114, i16 101, i16 92, i16 77, i16 105, i16 99, i16 114, i16 111, i16 115, i16 111, i16 102, i16 116, i16 92, i16 87, i16 105, i16 110, i16 100, i16 111, i16 119, i16 115, i16 92, i16 67, i16 117, i16 114, i16 114, i16 101, i16 110, i16 116, i16 86, i16 101, i16 114, i16 115, i16 105, i16 111, i16 110, i16 92, i16 82, i16 117, i16 110, i16 0], align 2
; "Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run"
@w_lml_approved_key = private unnamed_addr constant [71 x i16] [i16 83, i16 111, i16 102, i16 116, i16 119, i16 97, i16 114, i16 101, i16 92, i16 77, i16 105, i16 99, i16 114, i16 111, i16 115, i16 111, i16 102, i16 116, i16 92, i16 87, i16 105, i16 110, i16 100, i16 111, i16 119, i16 115, i16 92, i16 67, i16 117, i16 114, i16 114, i16 101, i16 110, i16 116, i16 86, i16 101, i16 114, i16 115, i16 105, i16 111, i16 110, i16 92, i16 69, i16 120, i16 112, i16 108, i16 111, i16 114, i16 101, i16 114, i16 92, i16 83, i16 116, i16 97, i16 114, i16 116, i16 117, i16 112, i16 65, i16 112, i16 112, i16 114, i16 111, i16 118, i16 101, i16 100, i16 92, i16 82, i16 117, i16 110, i16 0], align 2
@w_lml_quote = private unnamed_addr constant [2 x i16] [i16 34, i16 0], align 2

; Cached uxtheme dark-menu state (leak-free one-time load)
@g_lml_ux_loaded = internal global i32 0, align 4
@g_lml_ux_set_mode = internal global ptr null, align 8
@g_lml_ux_flush = internal global ptr null, align 8
@g_lml_ux_applied = internal global i32 0, align 4 ; 0=unset, 1=light, 2=dark

; ============================================================================
; Single Instance & Process Helpers
; ============================================================================

; Acquires a named mutex. Stores handle in *out_handle if non-null.
; Returns: 1 = acquired (owner), 0 = already running, -1 = OS error.
define dso_local i32 @lml_single_instance_acquire(ptr %mutex_name_w, ptr %out_handle) minsize optsize nounwind {
entry:
  %has_out = icmp ne ptr %out_handle, null
  br i1 %has_out, label %zero_out, label %create
zero_out:
  store ptr null, ptr %out_handle, align 8
  br label %create
create:
  %h = call ptr @CreateMutexW(ptr null, i32 0, ptr %mutex_name_w)
  %is_null = icmp eq ptr %h, null
  br i1 %is_null, label %err, label %chk
chk:
  %le = call i32 @GetLastError()
  %exists = icmp eq i32 %le, 183 ; ERROR_ALREADY_EXISTS
  br i1 %exists, label %dup, label %ok
dup:
  %c = call i32 @CloseHandle(ptr %h)
  ret i32 0
ok:
  br i1 %has_out, label %store_h, label %ret1
store_h:
  store ptr %h, ptr %out_handle, align 8
  br label %ret1
ret1:
  ret i32 1
err:
  ret i32 -1
}

define dso_local void @lml_single_instance_release(ptr %handle) minsize optsize nounwind {
entry:
  %ok = icmp ne ptr %handle, null
  br i1 %ok, label %do_close, label %done
do_close:
  %c = call i32 @CloseHandle(ptr %handle)
  br label %done
done:
  ret void
}

define dso_local void @lml_trim_working_set() minsize optsize nounwind {
entry:
  %p = call ptr @GetCurrentProcess()
  %r = call i32 @SetProcessWorkingSetSize(ptr %p, i64 -1, i64 -1)
  ret void
}

; ============================================================================
; DPI, Monitors & Window Placement
; ============================================================================

define dso_local void @lml_enable_per_monitor_dpi() minsize optsize nounwind {
entry:
  %r = call i32 @SetProcessDpiAwarenessContext(ptr inttoptr (i64 -4 to ptr)) ; PER_MONITOR_AWARE_V2
  ret void
}

define dso_local float @lml_system_scale() minsize optsize nounwind {
entry:
  %dpi = call i32 @GetDpiForSystem()
  %ok = icmp ugt i32 %dpi, 0
  br i1 %ok, label %calc, label %def
calc:
  %df = uitofp i32 %dpi to float
  %s = fdiv float %df, 9.600000e+01
  ret float %s
def:
  ret float 1.0
}

define dso_local void @lml_icon_sizes(ptr %out_small, ptr %out_large) minsize optsize nounwind {
entry:
  %dpi = call i32 @GetDpiForSystem()
  %sm0 = call i32 @GetSystemMetricsForDpi(i32 49, i32 %dpi) ; SM_CXSMICON
  %lg0 = call i32 @GetSystemMetricsForDpi(i32 11, i32 %dpi) ; SM_CXICON
  %sm_lt = icmp slt i32 %sm0, 16
  %sm = select i1 %sm_lt, i32 16, i32 %sm0
  %lg_lt = icmp slt i32 %lg0, 32
  %lg = select i1 %lg_lt, i32 32, i32 %lg0
  %has_s = icmp ne ptr %out_small, null
  br i1 %has_s, label %st_s, label %chk_l
st_s:
  store i32 %sm, ptr %out_small, align 4
  br label %chk_l
chk_l:
  %has_l = icmp ne ptr %out_large, null
  br i1 %has_l, label %st_l, label %done
st_l:
  store i32 %lg, ptr %out_large, align 4
  br label %done
done:
  ret void
}

define dso_local void @lml_work_area_for_point(i32 %x, i32 %y, ptr captures(none) %out_wa) minsize optsize nounwind {
entry:
  %mi = alloca [40 x i8], align 4
  %dx = alloca i32, align 4
  %dy = alloca i32, align 4
  %pt = call i64 @lml_pack_point(i32 %x, i32 %y)
  %mon = call ptr @MonitorFromPoint(i64 %pt, i32 2) ; MONITOR_DEFAULTTONEAREST
  %z = call ptr @memset(ptr %mi, i32 0, i64 40)
  store i32 40, ptr %mi, align 4
  %mon_ok = icmp ne ptr %mon, null
  br i1 %mon_ok, label %get_info, label %fallback
get_info:
  %ok = call i32 @GetMonitorInfoW(ptr %mon, ptr %mi)
  %info_ok = icmp ne i32 %ok, 0
  br i1 %info_ok, label %get_dpi, label %fallback
get_dpi:
  store i32 96, ptr %dx, align 4
  store i32 96, ptr %dy, align 4
  %hr = call i32 @GetDpiForMonitor(ptr %mon, i32 0, ptr %dx, ptr %dy) ; MDT_EFFECTIVE_DPI
  %dpi0 = load i32, ptr %dx, align 4
  %dok1 = icmp sge i32 %hr, 0
  %dok2 = icmp ugt i32 %dpi0, 0
  %dok = and i1 %dok1, %dok2
  %dpi = select i1 %dok, i32 %dpi0, i32 96
  %df = sitofp i32 %dpi to float
  %scale = fdiv float %df, 9.600000e+01
  ; MONITORINFO.rcWork @ offset 20
  %pl = getelementptr i8, ptr %mi, i64 20
  %pt2 = getelementptr i8, ptr %mi, i64 24
  %pr = getelementptr i8, ptr %mi, i64 28
  %pb = getelementptr i8, ptr %mi, i64 32
  %l = load i32, ptr %pl, align 4
  %t = load i32, ptr %pt2, align 4
  %r = load i32, ptr %pr, align 4
  %b = load i32, ptr %pb, align 4
  %o0 = getelementptr %struct.LmlWorkArea, ptr %out_wa, i64 0, i32 0
  %o1 = getelementptr %struct.LmlWorkArea, ptr %out_wa, i64 0, i32 1
  %o2 = getelementptr %struct.LmlWorkArea, ptr %out_wa, i64 0, i32 2
  %o3 = getelementptr %struct.LmlWorkArea, ptr %out_wa, i64 0, i32 3
  %o4 = getelementptr %struct.LmlWorkArea, ptr %out_wa, i64 0, i32 4
  %o5 = getelementptr %struct.LmlWorkArea, ptr %out_wa, i64 0, i32 5
  store i32 %l, ptr %o0, align 4
  store i32 %t, ptr %o1, align 4
  store i32 %r, ptr %o2, align 4
  store i32 %b, ptr %o3, align 4
  store float %scale, ptr %o4, align 4
  store i32 1, ptr %o5, align 4
  ret void
fallback:
  %f0 = getelementptr %struct.LmlWorkArea, ptr %out_wa, i64 0, i32 0
  %f1 = getelementptr %struct.LmlWorkArea, ptr %out_wa, i64 0, i32 1
  %f2 = getelementptr %struct.LmlWorkArea, ptr %out_wa, i64 0, i32 2
  %f3 = getelementptr %struct.LmlWorkArea, ptr %out_wa, i64 0, i32 3
  %f4 = getelementptr %struct.LmlWorkArea, ptr %out_wa, i64 0, i32 4
  %f5 = getelementptr %struct.LmlWorkArea, ptr %out_wa, i64 0, i32 5
  store i32 0, ptr %f0, align 4
  store i32 0, ptr %f1, align 4
  store i32 1920, ptr %f2, align 4
  store i32 1080, ptr %f3, align 4
  store float 1.0, ptr %f4, align 4
  store i32 0, ptr %f5, align 4
  ret void
}

define dso_local void @lml_work_area_near_cursor(ptr captures(none) %out_wa) minsize optsize nounwind {
entry:
  %pt = alloca %struct.LmlPoint, align 4
  store i32 0, ptr %pt, align 4
  %py = getelementptr %struct.LmlPoint, ptr %pt, i64 0, i32 1
  store i32 0, ptr %py, align 4
  %ok = call i32 @GetCursorPos(ptr %pt)
  %x = load i32, ptr %pt, align 4
  %y = load i32, ptr %py, align 4
  call void @lml_work_area_for_point(i32 %x, i32 %y, ptr %out_wa)
  ret void
}

; ============================================================================
; Theme, Accent, uxtheme Dark Menus & DWM Window Styling
; ============================================================================

define internal i32 @lml_personalize_is_dark(ptr %val_name) minsize optsize nounwind {
entry:
  %val = alloca i32, align 4
  %vtype = alloca i32, align 4
  %vsz = alloca i32, align 4
  store i32 1, ptr %val, align 4
  store i32 0, ptr %vtype, align 4
  store i32 4, ptr %vsz, align 4
  ; HKEY_CURRENT_USER = 0xFFFFFFFF80000001 (-2147483647), RRF_RT_REG_DWORD = 16
  %r = call i32 @RegGetValueW(ptr inttoptr (i64 -2147483647 to ptr), ptr @w_lml_personalize, ptr %val_name, i32 16, ptr %vtype, ptr %val, ptr %vsz)
  %ok = icmp eq i32 %r, 0
  %vt = load i32, ptr %vtype, align 4
  %is_dw = icmp eq i32 %vt, 4
  %v = load i32, ptr %val, align 4
  %is_z = icmp eq i32 %v, 0
  %a = and i1 %ok, %is_dw
  %b = and i1 %a, %is_z
  %res = zext i1 %b to i32
  ret i32 %res
}

define dso_local i32 @lml_theme_apps_dark() minsize optsize nounwind {
entry:
  %r = call i32 @lml_personalize_is_dark(ptr @w_lml_apps_light)
  ret i32 %r
}

define dso_local i32 @lml_theme_system_dark() minsize optsize nounwind {
entry:
  %r = call i32 @lml_personalize_is_dark(ptr @w_lml_sys_light)
  ret i32 %r
}

; Returns packed 0x00RRGGBB accent color from Explorer\Accent\AccentPalette.
define dso_local i32 @lml_theme_accent_rgb(i32 %dark_mode) minsize optsize nounwind {
entry:
  %buf = alloca [32 x i8], align 4
  %sz = alloca i32, align 4
  store i32 32, ptr %sz, align 4
  ; RRF_RT_REG_BINARY = 8
  %st = call i32 @RegGetValueW(ptr inttoptr (i64 -2147483647 to ptr), ptr @w_lml_accent_key, ptr @w_lml_accent_pal, i32 8, ptr null, ptr %buf, ptr %sz)
  %len = load i32, ptr %sz, align 4
  %ok1 = icmp eq i32 %st, 0
  %ok2 = icmp eq i32 %len, 32
  %ok = and i1 %ok1, %ok2
  %is_dark = icmp ne i32 %dark_mode, 0
  br i1 %ok, label %from_pal, label %fallback
from_pal:
  %off = select i1 %is_dark, i64 4, i64 16
  %p0 = getelementptr [32 x i8], ptr %buf, i64 0, i64 %off
  %off1 = add i64 %off, 1
  %off2 = add i64 %off, 2
  %p1 = getelementptr [32 x i8], ptr %buf, i64 0, i64 %off1
  %p2 = getelementptr [32 x i8], ptr %buf, i64 0, i64 %off2
  %r8 = load i8, ptr %p0, align 1
  %g8 = load i8, ptr %p1, align 1
  %b8 = load i8, ptr %p2, align 1
  %r32 = zext i8 %r8 to i32
  %g32 = zext i8 %g8 to i32
  %b32 = zext i8 %b8 to i32
  %rs = shl i32 %r32, 16
  %gs = shl i32 %g32, 8
  %rg = or i32 %rs, %gs
  %rgb = or i32 %rg, %b32
  ret i32 %rgb
fallback:
  ; Dark fallback #4CC2FF (5030655), Light fallback #0067C0 (26560)
  %def = select i1 %is_dark, i32 5030655, i32 26560
  ret i32 %def
}

define dso_local void @lml_theme_set_menu_dark(i32 %dark_mode) minsize optsize nounwind {
entry:
  %is_dark = icmp ne i32 %dark_mode, 0
  %target = select i1 %is_dark, i32 2, i32 1
  %prev = load i32, ptr @g_lml_ux_applied, align 4
  %same = icmp eq i32 %prev, %target
  br i1 %same, label %done, label %ensure_ux
ensure_ux:
  %loaded = load i32, ptr @g_lml_ux_loaded, align 4
  %has_l = icmp ne i32 %loaded, 0
  br i1 %has_l, label %apply, label %do_load
do_load:
  store i32 1, ptr @g_lml_ux_loaded, align 4
  %hm = call ptr @LoadLibraryW(ptr @w_lml_uxtheme)
  %hm_ok = icmp ne ptr %hm, null
  br i1 %hm_ok, label %resolve, label %apply
resolve:
  %f1 = call ptr @GetProcAddress(ptr %hm, ptr inttoptr (i64 135 to ptr))
  %f2 = call ptr @GetProcAddress(ptr %hm, ptr inttoptr (i64 136 to ptr))
  store ptr %f1, ptr @g_lml_ux_set_mode, align 8
  store ptr %f2, ptr @g_lml_ux_flush, align 8
  br label %apply
apply:
  %fn_mode = load ptr, ptr @g_lml_ux_set_mode, align 8
  %has_m = icmp ne ptr %fn_mode, null
  br i1 %has_m, label %call_m, label %chk_f
call_m:
  %arg = select i1 %is_dark, i32 2, i32 3 ; ForceDark=2, ForceLight=3
  %mr = call i32 %fn_mode(i32 %arg)
  br label %chk_f
chk_f:
  %fn_flush = load ptr, ptr @g_lml_ux_flush, align 8
  %has_f = icmp ne ptr %fn_flush, null
  br i1 %has_f, label %call_f, label %save
call_f:
  call void %fn_flush()
  br label %save
save:
  store i32 %target, ptr @g_lml_ux_applied, align 4
  br label %done
done:
  ret void
}

; Applies DWM immersive dark mode, corner preference (e.g., 2=DWMWCP_ROUND, -1=skip),
; and optional border color (0x00RRGGBB, -1=skip, -2=DWMWA_COLOR_NONE).
; Returns 1 if corner preference succeeded (Win11+), else 0.
define dso_local i32 @lml_dwm_apply_window(ptr %hwnd, i32 %dark_mode, i32 %corner_pref, i32 %border_rgb) minsize optsize nounwind {
entry:
  %v_dark = alloca i32, align 4
  %v_corner = alloca i32, align 4
  %v_border = alloca i32, align 4
  %has = icmp ne ptr %hwnd, null
  br i1 %has, label %do_dark, label %ret0
do_dark:
  %d = icmp ne i32 %dark_mode, 0
  %dv = select i1 %d, i32 1, i32 0
  store i32 %dv, ptr %v_dark, align 4
  %r1 = call i32 @DwmSetWindowAttribute(ptr %hwnd, i32 20, ptr %v_dark, i32 4)
  %do_c = icmp sge i32 %corner_pref, 0
  br i1 %do_c, label %set_corner, label %chk_border
set_corner:
  store i32 %corner_pref, ptr %v_corner, align 4
  %r2 = call i32 @DwmSetWindowAttribute(ptr %hwnd, i32 33, ptr %v_corner, i32 4)
  %c_ok = icmp sge i32 %r2, 0
  %c_i = zext i1 %c_ok to i32
  br label %chk_border
chk_border:
  %rounded = phi i32 [ 0, %do_dark ], [ %c_i, %set_corner ]
  %skip_b = icmp eq i32 %border_rgb, -1
  br i1 %skip_b, label %done, label %set_border
set_border:
  %is_none = icmp eq i32 %border_rgb, -2
  br i1 %is_none, label %border_none, label %border_rgb_conv
border_none:
  store i32 -2, ptr %v_border, align 4 ; DWMWA_COLOR_NONE = 0xFFFFFFFE
  br label %apply_border
border_rgb_conv:
  %br = lshr i32 %border_rgb, 16
  %br8 = and i32 %br, 255
  %bg = lshr i32 %border_rgb, 8
  %bg8 = and i32 %bg, 255
  %bb8 = and i32 %border_rgb, 255
  %bs = shl i32 %bb8, 16
  %gs = shl i32 %bg8, 8
  %bgs = or i32 %bs, %gs
  %cref = or i32 %bgs, %br8
  store i32 %cref, ptr %v_border, align 4
  br label %apply_border
apply_border:
  %r3 = call i32 @DwmSetWindowAttribute(ptr %hwnd, i32 34, ptr %v_border, i32 4)
  br label %done
done:
  ret i32 %rounded
ret0:
  ret i32 0
}

; ============================================================================
; Foreground, Startup Registry & Input Helpers
; ============================================================================

define dso_local i32 @lml_bring_to_foreground(ptr %hwnd) minsize optsize nounwind {
entry:
  %valid = call i32 @IsWindow(ptr %hwnd)
  %is_v = icmp ne i32 %valid, 0
  br i1 %is_v, label %chk_fg, label %ret0
chk_fg:
  %fg = call ptr @GetForegroundWindow()
  %already = icmp eq ptr %fg, %hwnd
  br i1 %already, label %ret1, label %switch_fg
switch_fg:
  %cur_tid = call i32 @GetCurrentThreadId()
  %fg_tid = call i32 @GetWindowThreadProcessId(ptr %fg, ptr null)
  %has_fg = icmp ne i32 %fg_tid, 0
  %diff_t = icmp ne i32 %fg_tid, %cur_tid
  %try_att = and i1 %has_fg, %diff_t
  br i1 %try_att, label %do_att, label %do_set
do_att:
  %att_r = call i32 @AttachThreadInput(i32 %cur_tid, i32 %fg_tid, i32 1)
  br label %do_set
do_set:
  %attached = phi i32 [ %att_r, %do_att ], [ 0, %switch_fg ]
  %bt = call i32 @BringWindowToTop(ptr %hwnd)
  %sf = call i32 @SetForegroundWindow(ptr %hwnd)
  %was_att = icmp ne i32 %attached, 0
  br i1 %was_att, label %do_det, label %finish
do_det:
  %det = call i32 @AttachThreadInput(i32 %cur_tid, i32 %fg_tid, i32 0)
  br label %finish
finish:
  %fg2 = call ptr @GetForegroundWindow()
  %ok1 = icmp ne i32 %sf, 0
  %ok2 = icmp eq ptr %fg2, %hwnd
  %ok = or i1 %ok1, %ok2
  %res = zext i1 %ok to i32
  ret i32 %res
ret1:
  ret i32 1
ret0:
  ret i32 0
}

define dso_local i32 @lml_startup_is_enabled(ptr %value_name_w) minsize optsize nounwind {
entry:
  %sz = alloca i32, align 4
  %appr = alloca [12 x i8], align 1
  %asz = alloca i32, align 4
  %has_nm = icmp ne ptr %value_name_w, null
  br i1 %has_nm, label %chk_nm0, label %ret0
chk_nm0:
  %nm0 = load i16, ptr %value_name_w, align 2
  %nm_ok = icmp ne i16 %nm0, 0
  br i1 %nm_ok, label %query_run, label %ret0
query_run:
  store i32 0, ptr %sz, align 4
  ; RRF_RT_REG_SZ = 2
  %r1 = call i32 @RegGetValueW(ptr inttoptr (i64 -2147483647 to ptr), ptr @w_lml_run_key, ptr %value_name_w, i32 2, ptr null, ptr null, ptr %sz)
  %ok1 = icmp eq i32 %r1, 0
  %more1 = icmp eq i32 %r1, 234 ; ERROR_MORE_DATA
  %reg = or i1 %ok1, %more1
  br i1 %reg, label %chk_appr, label %ret0
chk_appr:
  store i32 12, ptr %asz, align 4
  ; RRF_RT_REG_BINARY = 8
  %r2 = call i32 @RegGetValueW(ptr inttoptr (i64 -2147483647 to ptr), ptr @w_lml_approved_key, ptr %value_name_w, i32 8, ptr null, ptr %appr, ptr %asz)
  %r2_ok = icmp eq i32 %r2, 0
  br i1 %r2_ok, label %chk_byte, label %ret1
chk_byte:
  %as = load i32, ptr %asz, align 4
  %has_b = icmp ugt i32 %as, 0
  br i1 %has_b, label %chk_bit, label %ret1
chk_bit:
  %b0 = load i8, ptr %appr, align 1
  %bit = and i8 %b0, 1
  %enabled = icmp eq i8 %bit, 0
  %res = zext i1 %enabled to i32
  ret i32 %res
ret1:
  ret i32 1
ret0:
  ret i32 0
}

define dso_local i32 @lml_startup_set_enabled(ptr %value_name_w, i32 %enabled) minsize optsize nounwind {
entry:
  %exe_w = alloca [520 x i16], align 2
  %cmd_w = alloca [540 x i16], align 2
  %has_nm = icmp ne ptr %value_name_w, null
  br i1 %has_nm, label %chk_nm0, label %fail
chk_nm0:
  %nm0 = load i16, ptr %value_name_w, align 2
  %nm_ok = icmp ne i16 %nm0, 0
  br i1 %nm_ok, label %clr_appr, label %fail
clr_appr:
  %c1 = call i32 @RegDeleteKeyValueW(ptr inttoptr (i64 -2147483647 to ptr), ptr @w_lml_approved_key, ptr %value_name_w)
  %c1_ok = icmp eq i32 %c1, 0
  %c1_nf = icmp eq i32 %c1, 2 ; ERROR_FILE_NOT_FOUND
  %c1_pnf = icmp eq i32 %c1, 3 ; ERROR_PATH_NOT_FOUND
  %c1_a = or i1 %c1_ok, %c1_nf
  %cleared = or i1 %c1_a, %c1_pnf
  br i1 %cleared, label %chk_en, label %fail
chk_en:
  %en = icmp ne i32 %enabled, 0
  br i1 %en, label %do_enable, label %do_disable
do_disable:
  %c2 = call i32 @RegDeleteKeyValueW(ptr inttoptr (i64 -2147483647 to ptr), ptr @w_lml_run_key, ptr %value_name_w)
  %c2_ok = icmp eq i32 %c2, 0
  %c2_nf = icmp eq i32 %c2, 2
  %c2_pnf = icmp eq i32 %c2, 3
  %c2_a = or i1 %c2_ok, %c2_nf
  %rem = or i1 %c2_a, %c2_pnf
  br i1 %rem, label %ok, label %fail
do_enable:
  %n = call i32 @GetModuleFileNameW(ptr null, ptr %exe_w, i32 520)
  %n_gt = icmp ugt i32 %n, 0
  %n_lt = icmp ult i32 %n, 518
  %n_ok = and i1 %n_gt, %n_lt
  br i1 %n_ok, label %write_reg, label %fail
write_reg:
  %q1 = call i32 @lml_wstr_copy(ptr %cmd_w, i32 540, ptr @w_lml_quote)
  %q2 = call i32 @lml_wstr_append(ptr %cmd_w, i32 540, ptr %exe_w)
  %q3 = call i32 @lml_wstr_append(ptr %cmd_w, i32 540, ptr @w_lml_quote)
  %chars1 = add i32 %q3, 1
  %bytes = mul i32 %chars1, 2
  ; REG_SZ = 1
  %w = call i32 @RegSetKeyValueW(ptr inttoptr (i64 -2147483647 to ptr), ptr @w_lml_run_key, ptr %value_name_w, i32 1, ptr %cmd_w, i32 %bytes)
  %w_ok = icmp eq i32 %w, 0
  br i1 %w_ok, label %ok, label %fail
ok:
  ret i32 1
fail:
  ret i32 0
}

define dso_local i32 @lml_key_is_down(i32 %vk) minsize optsize nounwind {
entry:
  %s = call i16 @GetAsyncKeyState(i32 %vk)
  %down = icmp slt i16 %s, 0
  %r = zext i1 %down to i32
  ret i32 %r
}

define dso_local i32 @lml_cursor_in_rect(ptr captures(none) %rect) minsize optsize nounwind {
entry:
  %pt = alloca %struct.LmlPoint, align 4
  %ok = call i32 @GetCursorPos(ptr %pt)
  %is_ok = icmp ne i32 %ok, 0
  br i1 %is_ok, label %chk, label %ret0
chk:
  %x = load i32, ptr %pt, align 4
  %py = getelementptr %struct.LmlPoint, ptr %pt, i64 0, i32 1
  %y = load i32, ptr %py, align 4
  %r = call i32 @lml_point_in_rect(i32 %x, i32 %y, ptr %rect)
  ret i32 %r
ret0:
  ret i32 0
}

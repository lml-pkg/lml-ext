; lml/win -- Windows platform helpers: single-instance mutex,
; Per-Monitor V2 DPI, work area & popup placement, dark/light theme & accent,
; uxtheme dark context menus, DWM window styling, startup registry, and input.

%struct.LmlRect = type { i32, i32, i32, i32 }
%struct.LmlPoint = type { i32, i32 }
; 0: left, 1: top, 2: right, 3: bottom, 4: scale (float), 5: valid (i32)
%struct.LmlWorkArea = type { i32, i32, i32, i32, float, i32 }

; lml/core & lml-ext/gfx imports
declare ptr @memset(ptr, i32, i64)
declare i64 @lml_pack_win32_point(i32, i32)
declare i32 @lml_point_in_rect(i32, i32, ptr)

; Win32 imports
declare dllimport i32 @GetLastError()
declare dllimport ptr @GetCurrentProcess()
declare dllimport i32 @SetProcessWorkingSetSize(ptr, i64, i64)
declare dllimport i32 @GetModuleFileNameW(ptr, ptr, i32)
declare dllimport ptr @GetModuleHandleW(ptr)
declare dllimport i32 @CompareStringOrdinal(ptr, i32, ptr, i32, i32)
declare dllimport ptr @LoadLibraryExW(ptr, ptr, i32)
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
@w_lml_ntdll = private unnamed_addr constant [10 x i16] [i16 110, i16 116, i16 100, i16 108, i16 108, i16 46, i16 100, i16 108, i16 108, i16 0], align 2
@lml_version_proc = private unnamed_addr constant [14 x i8] c"RtlGetVersion\00"

; Cached uxtheme dark-menu state (leak-free one-time load)
@g_lml_ux_loaded = internal global i32 0, align 4
@g_lml_ux_set_mode = internal global ptr null, align 8
@g_lml_ux_flush = internal global ptr null, align 8
@g_lml_ux_applied = internal global i32 0, align 4 ; 0=unset, 1=light, 2=dark

; ============================================================================
; Single Instance & Process Helpers
; ============================================================================

; Acquires a named mutex. Requires a nonempty name and an output handle.
; Returns: 1 = acquired (owner), 0 = already running, -1 = invalid argument or OS error.
; API: Request a named Win32 mutex with a UTF-16 name. Check status and retain the resulting handle until single_instance_release.
define dso_local i32 @lml_single_instance_acquire(ptr %mutex_name_w, ptr %out_handle) nounwind {
entry:
  %has_out = icmp ne ptr %out_handle, null
  br i1 %has_out, label %zero_out, label %err
zero_out:
  store ptr null, ptr %out_handle, align 8
  %named = icmp ne ptr %mutex_name_w, null
  br i1 %named, label %check_name, label %err
check_name:
  %first = load i16, ptr %mutex_name_w, align 2
  %nonempty = icmp ne i16 %first, 0
  br i1 %nonempty, label %create, label %err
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
  store ptr %h, ptr %out_handle, align 8
  ret i32 1
err:
  ret i32 -1
}

; API: Release the owned single-instance handle once. A name alone cannot be used as the handle.
define dso_local void @lml_single_instance_release(ptr %handle) nounwind {
entry:
  %ok = icmp ne ptr %handle, null
  br i1 %ok, label %do_close, label %done
do_close:
  %c = call i32 @CloseHandle(ptr %handle)
  br label %done
done:
  ret void
}

; API: Ask Windows to trim this process's resident pages. No guarantee of a particular memory reduction.
define dso_local void @lml_trim_working_set() nounwind {
entry:
  %p = call ptr @GetCurrentProcess()
  %r = call i32 @SetProcessWorkingSetSize(ptr %p, i64 -1, i64 -1)
  ret void
}

; ============================================================================
; DPI, Monitors & Window Placement
; ============================================================================

; API: Set process DPI awareness early, before creating application windows. Not a per-window scaling operation.
define dso_local void @lml_enable_per_monitor_dpi() nounwind {
entry:
  %r = call i32 @SetProcessDpiAwarenessContext(ptr inttoptr (i64 -4 to ptr)) ; PER_MONITOR_AWARE_V2
  ret void
}

; API: Return the system scaling factor relative to 96 DPI. Not the DPI value itself.
define dso_local float @lml_win_system_dpi_scale() nounwind {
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

; API: Write small and large icon sizes in physical pixels to two caller slots.
define dso_local void @lml_win_system_icon_sizes_px(ptr %out_small, ptr %out_large) nounwind {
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

; API: Select the monitor for screen coordinates and write its work-area and DPI information to caller storage.
define dso_local void @lml_work_area_for_point(i32 %x, i32 %y, ptr captures(none) %out_wa) nounwind {
entry:
  %mi = alloca [40 x i8], align 4
  %dx = alloca i32, align 4
  %dy = alloca i32, align 4
  %pt = call i64 @lml_pack_win32_point(i32 %x, i32 %y)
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
  %df = uitofp i32 %dpi to float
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
  call void @work_area_fallback(ptr %out_wa)
  ret void
}

define internal void @work_area_fallback(ptr captures(none) %out_wa) nounwind {
entry:
  store %struct.LmlWorkArea { i32 0, i32 0, i32 1920, i32 1080, float 1.0, i32 0 }, ptr %out_wa, align 4
  ret void
}

; API: Write work-area and DPI information near the current cursor. This can differ from the primary display.
define dso_local void @lml_work_area_near_cursor(ptr captures(none) %out_wa) nounwind {
entry:
  %pt = alloca %struct.LmlPoint, align 4
  %py = getelementptr %struct.LmlPoint, ptr %pt, i64 0, i32 1
  %ok = call i32 @GetCursorPos(ptr %pt)
  %got_pos = icmp ne i32 %ok, 0
  br i1 %got_pos, label %lookup, label %fallback
fallback:
  call void @work_area_fallback(ptr %out_wa)
  ret void
lookup:
  %x = load i32, ptr %pt, align 4
  %y = load i32, ptr %py, align 4
  call void @lml_work_area_for_point(i32 %x, i32 %y, ptr %out_wa)
  ret void
}

; ============================================================================
; Theme, Accent, uxtheme Dark Menus & DWM Window Styling
; ============================================================================

define internal i32 @lml_personalize_is_dark(ptr %val_name) nounwind {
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

; API: Read the Windows application theme preference as a dark-mode flag. Separate from the system shell preference.
define dso_local i32 @lml_theme_apps_dark() nounwind {
entry:
  %r = call i32 @lml_personalize_is_dark(ptr @w_lml_apps_light)
  ret i32 %r
}

; API: Read the Windows shell theme preference as a dark-mode flag. Separate from application theme.
define dso_local i32 @lml_theme_system_dark() nounwind {
entry:
  %r = call i32 @lml_personalize_is_dark(ptr @w_lml_sys_light)
  ret i32 %r
}

; Returns packed 0x00RRGGBB accent color from Explorer\Accent\AccentPalette.
; API: Return a packed accent color using the supplied dark-mode preference for fallback selection.
define dso_local i32 @lml_theme_accent_rgb(i32 %dark_mode) nounwind {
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

; Ordinal 135 changed from AllowDarkModeForApp(bool) in 1809 to
; SetPreferredAppMode(PreferredAppMode) in 1903. Avoid manifest version lies.
define internal i1 @supports_preferred_app_mode() nounwind {
entry:
  %info = alloca [276 x i8], align 4 ; RTL_OSVERSIONINFOW
  %nt = call ptr @GetModuleHandleW(ptr @w_lml_ntdll)
  %found = icmp ne ptr %nt, null
  br i1 %found, label %lookup, label %fail
lookup:
  %fn = call ptr @GetProcAddress(ptr %nt, ptr @lml_version_proc)
  %available = icmp ne ptr %fn, null
  br i1 %available, label %query, label %fail
query:
  store i32 276, ptr %info, align 4
  %status = call i32 %fn(ptr %info)
  %success = icmp eq i32 %status, 0
  br i1 %success, label %check, label %fail
check:
  %bp = getelementptr i32, ptr %info, i64 3
  %build = load i32, ptr %bp, align 4
  %supported = icmp uge i32 %build, 18362
  ret i1 %supported
fail:
  ret i1 false
}

; API: Request dark or light menus for this process. Does not set the global desktop theme.
define dso_local void @lml_theme_set_menu_dark(i32 %dark_mode) nounwind {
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
  %supported = call i1 @supports_preferred_app_mode()
  br i1 %supported, label %load_ux, label %done
load_ux:
  ; LOAD_LIBRARY_SEARCH_SYSTEM32 = 0x0800 (2048) prevents CWD DLL hijacking
  %hm = call ptr @LoadLibraryExW(ptr @w_lml_uxtheme, ptr null, i32 2048)
  %hm_ok = icmp ne ptr %hm, null
  br i1 %hm_ok, label %resolve, label %done
resolve:
  store i32 1, ptr @g_lml_ux_loaded, align 4
  %f1 = call ptr @GetProcAddress(ptr %hm, ptr inttoptr (i64 135 to ptr))
  %f2 = call ptr @GetProcAddress(ptr %hm, ptr inttoptr (i64 136 to ptr))
  store ptr %f1, ptr @g_lml_ux_set_mode, align 8
  store ptr %f2, ptr @g_lml_ux_flush, align 8
  br label %apply
apply:
  %fn_mode = load ptr, ptr @g_lml_ux_set_mode, align 8
  %has_m = icmp ne ptr %fn_mode, null
  br i1 %has_m, label %call_m, label %done
call_m:
  %arg = select i1 %is_dark, i32 2, i32 3 ; ForceDark=2, ForceLight=3
  %mr = call i32 %fn_mode(i32 %arg)
  ; Returns the previous mode (Default = 0 is valid).
  %valid_prev = icmp ult i32 %mr, 4
  br i1 %valid_prev, label %chk_f, label %done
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
; API: Apply the requested composition preferences to a valid HWND. Check status; support depends on the Windows version.
define dso_local i32 @lml_dwm_apply_window(ptr %hwnd, i32 %dark_mode, i32 %corner_pref, i32 %border_rgb) nounwind {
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

; API: Request foreground activation for a live window. The OS can reject the request; check the result.
define dso_local i32 @lml_bring_to_foreground(ptr %hwnd) nounwind {
entry:
  %valid = call i32 @IsWindow(ptr %hwnd)
  %is_v = icmp ne i32 %valid, 0
  br i1 %is_v, label %chk_fg, label %ret0
chk_fg:
  %fg = call ptr @GetForegroundWindow()
  %already = icmp eq ptr %fg, %hwnd
  br i1 %already, label %ret1, label %switch_fg
switch_fg:
  %sf = call i32 @SetForegroundWindow(ptr %hwnd)
  %activated = icmp ne i32 %sf, 0
  br i1 %activated, label %raise, label %ret0
raise:
  %bt = call i32 @BringWindowToTop(ptr %hwnd)
  %raised = icmp ne i32 %bt, 0
  br i1 %raised, label %ret1, label %check
check:
  %fg2 = call ptr @GetForegroundWindow()
  %ok = icmp eq ptr %fg2, %hwnd
  %res = zext i1 %ok to i32
  ret i32 %res
ret1:
  ret i32 1
ret0:
  ret i32 0
}

; Format directly in a 261-unit buffer. The Run limit includes both
; quotes but excludes the terminator. Return the REG_SZ byte count or zero.
define internal i32 @startup_command(ptr %cmd) nounwind {
entry:
  %path = getelementptr i16, ptr %cmd, i64 1
  %n = call i32 @GetModuleFileNameW(ptr null, ptr %path, i32 259)
  %nonempty = icmp ugt i32 %n, 0
  %fits = icmp ult i32 %n, 259
  %ok = and i1 %nonempty, %fits
  br i1 %ok, label %format, label %fail
format:
  %end = getelementptr i16, ptr %path, i32 %n
  %nul = getelementptr i16, ptr %end, i64 1
  store i16 34, ptr %cmd, align 2
  store i16 34, ptr %end, align 2
  store i16 0, ptr %nul, align 2
  %units = add i32 %n, 3
  %bytes = mul i32 %units, 2
  ret i32 %bytes
fail:
  ret i32 0
}

; API: Test the user's Windows startup value by UTF-16 name, not whether its process is running.
define dso_local i32 @lml_startup_is_enabled(ptr %value_name_w) nounwind {
entry:
  %sz = alloca i32, align 4
  %cmd = alloca [261 x i16], align 2
  %actual = alloca [261 x i16], align 2
  %appr = alloca [12 x i8], align 1
  %asz = alloca i32, align 4
  %has_nm = icmp ne ptr %value_name_w, null
  br i1 %has_nm, label %chk_nm0, label %ret0
chk_nm0:
  %nm0 = load i16, ptr %value_name_w, align 2
  %nm_ok = icmp ne i16 %nm0, 0
  br i1 %nm_ok, label %query_run, label %ret0
query_run:
  %expected = call i32 @startup_command(ptr %cmd)
  %valid = icmp ne i32 %expected, 0
  br i1 %valid, label %read_run, label %ret0
read_run:
  store i32 522, ptr %sz, align 4
  %r1 = call i32 @RegGetValueW(ptr inttoptr (i64 -2147483647 to ptr), ptr @w_lml_run_key, ptr %value_name_w, i32 2, ptr null, ptr %actual, ptr %sz)
  %ok1 = icmp eq i32 %r1, 0
  %bytes = load i32, ptr %sz, align 4
  %exact = icmp eq i32 %bytes, %expected
  %read = and i1 %ok1, %exact
  br i1 %read, label %compare, label %ret0
compare:
  %units = lshr i32 %expected, 1
  %cmp = call i32 @CompareStringOrdinal(ptr %actual, i32 %units, ptr %cmd, i32 %units, i32 1)
  %matches = icmp eq i32 %cmp, 2 ; CSTR_EQUAL
  br i1 %matches, label %chk_appr, label %ret0
chk_appr:
  store i32 12, ptr %asz, align 4
  ; RRF_RT_REG_BINARY = 8
  %r2 = call i32 @RegGetValueW(ptr inttoptr (i64 -2147483647 to ptr), ptr @w_lml_approved_key, ptr %value_name_w, i32 8, ptr null, ptr %appr, ptr %asz)
  %r2_ok = icmp eq i32 %r2, 0
  br i1 %r2_ok, label %chk_byte, label %check_missing
check_missing:
  %missing = icmp eq i32 %r2, 2 ; ERROR_FILE_NOT_FOUND only
  br i1 %missing, label %ret1, label %ret0
chk_byte:
  %as = load i32, ptr %asz, align 4
  %has_b = icmp ugt i32 %as, 0
  br i1 %has_b, label %chk_bit, label %ret0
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

; API: Change a named user startup entry. A nonempty UTF-16 name is required. Check the result before updating UI state.
define dso_local i32 @lml_startup_set_enabled(ptr %value_name_w, i32 %enabled) nounwind {
entry:
  %cmd_w = alloca [261 x i16], align 2
  %has_nm = icmp ne ptr %value_name_w, null
  br i1 %has_nm, label %chk_nm0, label %fail
chk_nm0:
  %nm0 = load i16, ptr %value_name_w, align 2
  %nm_ok = icmp ne i16 %nm0, 0
  br i1 %nm_ok, label %chk_en, label %fail
; Never remove a disabled flag until Run has been updated successfully.
clr_appr:
  %c1 = call i32 @RegDeleteKeyValueW(ptr inttoptr (i64 -2147483647 to ptr), ptr @w_lml_approved_key, ptr %value_name_w)
  %c1_ok = icmp eq i32 %c1, 0
  %c1_nf = icmp eq i32 %c1, 2 ; ERROR_FILE_NOT_FOUND
  %c1_pnf = icmp eq i32 %c1, 3 ; ERROR_PATH_NOT_FOUND
  %c1_a = or i1 %c1_ok, %c1_nf
  %cleared = or i1 %c1_a, %c1_pnf
  %result = zext i1 %cleared to i32
  ret i32 %result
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
  br i1 %rem, label %clr_appr, label %fail
do_enable:
  %bytes = call i32 @startup_command(ptr %cmd_w)
  %valid = icmp ne i32 %bytes, 0
  br i1 %valid, label %set_run, label %fail
set_run:
  ; REG_SZ = 1
  %w = call i32 @RegSetKeyValueW(ptr inttoptr (i64 -2147483647 to ptr), ptr @w_lml_run_key, ptr %value_name_w, i32 1, ptr %cmd_w, i32 %bytes)
  %w_ok = icmp eq i32 %w, 0
  br i1 %w_ok, label %clr_appr, label %fail
fail:
  ret i32 0
}

; API: Query the current state of a virtual key code. The flag is a snapshot, not a queued key event.
define dso_local i32 @lml_key_is_down(i32 %vk) nounwind {
entry:
  %s = call i16 @GetAsyncKeyState(i32 %vk)
  %down = icmp slt i16 %s, 0
  %r = zext i1 %down to i32
  ret i32 %r
}

; API: Test the current pointer against a screen-coordinate rectangle, not client-local coordinates.
define dso_local i32 @lml_cursor_in_rect(ptr captures(none) %rect) nounwind {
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

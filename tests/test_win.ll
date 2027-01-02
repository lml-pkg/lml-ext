; tests/test_win.ll -- Windows-specific lml-ext tests (gfx_win, win, tray) + mainCRTStartup.

%struct.LmlDib = type { ptr, ptr, ptr, ptr, i32, i32 }
%struct.LmlFontSpec = type { ptr, float, i32 }
%struct.LmlFontSet = type { i32, [8 x ptr] }
%struct.LmlFontCache = type { i32, i32, [4 x %struct.LmlFontSet] }
%struct.LmlTray = type { ptr, i32, i32, i32, i32, ptr, [128 x i16] }

declare void @lml_test_record(ptr, i32)
declare void @lml_exit(i32)
declare i32 @ext_test_run()
declare dllimport i32 @GetCurrentProcessId()

; lml-ext/gfx (Windows GDI)
@win_label = private constant [3 x i16] [i16 76, i16 937, i16 0]
declare void @lml_gfx_draw_text_w(ptr, ptr, ptr, i32, i32, i32, i32, i32, i32)
declare void @lml_gfx_measure_text_w(ptr, ptr, ptr, i32, i32, ptr, ptr)
declare void @lml_dib_init(ptr)
declare i32 @lml_dib_ensure(ptr, i32, i32, i32)
declare void @lml_dib_destroy(ptr)
declare void @lml_font_cache_init(ptr)
declare ptr @lml_font_cache_borrow(ptr, ptr, i32, ptr, i32, i32)
declare void @lml_font_cache_destroy(ptr)

; lml-ext/win
declare i32 @lml_single_instance_acquire(ptr, ptr)
declare void @lml_single_instance_release(ptr)
declare float @lml_win_system_dpi_scale()
declare void @lml_win_system_icon_sizes_px(ptr, ptr)
declare i32 @lml_theme_accent_rgb(i32)

; lml-ext/tray
declare void @lml_tray_init(ptr, ptr, i32, i32)
declare i32 @lml_tray_register_taskbar_created_message(ptr)

@t_gfx_dib = private unnamed_addr constant [20 x i8] c"gfx/dib_and_fontset\00", align 1
@t_win_dpi = private unnamed_addr constant [21 x i8] c"win/dpi_icons_accent\00", align 1
@t_win_mtx = private unnamed_addr constant [20 x i8] c"win/single_instance\00", align 1
@t_tray = private unnamed_addr constant [20 x i8] c"tray/init_and_tbmsg\00", align 1

@w_test_mutex = private unnamed_addr constant [31 x i16] [
  i16 76, i16 111, i16 99, i16 97, i16 108, i16 92,
  i16 76, i16 109, i16 108, i16 69, i16 120, i16 116, i16 84,
  i16 101, i16 115, i16 116, i16 77, i16 117, i16 116, i16 101, i16 120, i16 46,
  i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0
], align 2

define dso_local void @test_ext_platform_extra() nounwind {
entry:
  call void @win_contract()
  call void @test_win_ring()
  call void @test_win_tray_and_audio()
  %name = alloca [31 x i16], align 2
  %dib = alloca %struct.LmlDib, align 8
  %fc = alloca %struct.LmlFontCache, align 8
  %specs = alloca [2 x %struct.LmlFontSpec], align 8
  %sm = alloca i32, align 4
  %lg = alloca i32, align 4
  %hm1 = alloca ptr, align 8
  %hm2 = alloca ptr, align 8
  %tw = alloca i32, align 4
  %th = alloca i32, align 4
  %tray = alloca %struct.LmlTray, align 8

  call void @lml_dib_init(ptr %dib)
  %d1 = call i32 @lml_dib_ensure(ptr %dib, i32 64, i32 48, i32 1)
  %d2 = call i32 @lml_dib_ensure(ptr %dib, i32 32, i32 32, i32 1)
  %dwp = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 4
  %dw = load i32, ptr %dwp, align 4
  %dhp = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 5
  %dh = load i32, ptr %dhp, align 4
  %dc = load ptr, ptr %dib, align 8

  call void @lml_font_cache_init(ptr %fc)
  %sp0_0 = getelementptr [2 x %struct.LmlFontSpec], ptr %specs, i64 0, i64 0, i32 0
  %sp0_1 = getelementptr [2 x %struct.LmlFontSpec], ptr %specs, i64 0, i64 0, i32 1
  %sp0_2 = getelementptr [2 x %struct.LmlFontSpec], ptr %specs, i64 0, i64 0, i32 2
  store ptr null, ptr %sp0_0, align 8
  store float 1.400000e+01, ptr %sp0_1, align 4
  store i32 400, ptr %sp0_2, align 4
  %sp1_0 = getelementptr [2 x %struct.LmlFontSpec], ptr %specs, i64 0, i64 1, i32 0
  %sp1_1 = getelementptr [2 x %struct.LmlFontSpec], ptr %specs, i64 0, i64 1, i32 1
  %sp1_2 = getelementptr [2 x %struct.LmlFontSpec], ptr %specs, i64 0, i64 1, i32 2
  store ptr inttoptr (i64 1 to ptr), ptr %sp1_0, align 8
  store float 1.600000e+01, ptr %sp1_1, align 4
  store i32 400, ptr %sp1_2, align 4
  %hf0 = call ptr @lml_font_cache_borrow(ptr %fc, ptr null, i32 96, ptr %specs, i32 1, i32 0)
  %hf1 = call ptr @lml_font_cache_borrow(ptr %fc, ptr null, i32 96, ptr %specs, i32 2, i32 0)
  %hf2 = call ptr @lml_font_cache_borrow(ptr %fc, ptr null, i32 96, ptr %specs, i32 2, i32 0)
  ; Use the borrowed font before the cache switches DPI or releases the slot.
  call void @lml_gfx_measure_text_w(ptr %dc, ptr %hf2, ptr @win_label, i32 64, i32 32, ptr %tw, ptr %th)
  call void @lml_gfx_draw_text_w(ptr %dc, ptr %hf2, ptr @win_label, i32 0, i32 0, i32 64, i32 48, i32 16777215, i32 32)
  %wt = load i32, ptr %tw, align 4
  %ht = load i32, ptr %th, align 4
  %width_ok = icmp sgt i32 %wt, 0
  %height_ok = icmp sgt i32 %ht, 0
  %family = call ptr @lml_icon_font_family(ptr %dc)
  %owned = call ptr @lml_font_create(ptr %family, float 14.0, i32 400, i32 96)
  call void @lml_draw_glyph(ptr %dc, ptr %owned, i16 65, i32 0, i32 0, i32 16, i32 16, i32 16777215)
  %released = call i32 @DeleteObject(ptr %owned)
  %deleted = icmp ne i32 %released, 0
  %measure_ok = and i1 %width_ok, %height_ok
  %text_ok = and i1 %measure_ok, %deleted
  call void @lml_dib_destroy(ptr %dib)
  %hf_s1 = call ptr @lml_font_cache_borrow(ptr %fc, ptr null, i32 96, ptr %specs, i32 2, i32 1)
  %hf3 = call ptr @lml_font_cache_borrow(ptr %fc, ptr null, i32 144, ptr %specs, i32 2, i32 1)
  call void @lml_font_cache_destroy(ptr %fc)

  %df1 = icmp ne i32 %d1, 0
  %df2 = icmp eq i32 %dw, 64
  %df3 = icmp ne ptr %hf1, null
  %df4 = icmp eq ptr %hf1, %hf2
  %df5 = icmp ne ptr %hf3, null
  %df6 = icmp ne ptr %hf_s1, %hf3
  %df7 = icmp ne ptr %hf0, null
  %df8 = icmp ne ptr %hf_s1, null
  %grown = icmp ne i32 %d2, 0
  %height = icmp eq i32 %dh, 48
  %size = and i1 %df2, %height
  %ensured = and i1 %df1, %grown
  %dfa = and i1 %ensured, %size
  %dfb = and i1 %df3, %df4
  %dfc = and i1 %df5, %df6
  %dfd = and i1 %df7, %df8
  %dfab = and i1 %dfa, %dfb
  %dfcd = and i1 %dfc, %dfd
  %handles = and i1 %dfab, %dfcd
  %dfok = and i1 %handles, %text_ok
  %dfoki = zext i1 %dfok to i32
  call void @lml_test_record(ptr @t_gfx_dib, i32 %dfoki)

  %sc = call float @lml_win_system_dpi_scale()
  call void @lml_win_system_icon_sizes_px(ptr %sm, ptr %lg)
  %smv = load i32, ptr %sm, align 4
  %lgv = load i32, ptr %lg, align 4
  %acc = call i32 @lml_theme_accent_rgb(i32 1)
  %p1 = fcmp ogt float %sc, 0.0
  %p2 = icmp sge i32 %smv, 16
  %p3 = icmp sge i32 %lgv, 32
  %p4 = icmp ne i32 %acc, 0
  %pa = and i1 %p1, %p2
  %pb = and i1 %p3, %p4
  %pok = and i1 %pa, %pb
  %poki = zext i1 %pok to i32
  call void @lml_test_record(ptr @t_win_dpi, i32 %poki)

  ; Append eight base-16 PID digits (A..P) to the UTF-16 prefix.
  %prefix = load [31 x i16], ptr @w_test_mutex, align 2
  store [31 x i16] %prefix, ptr %name, align 2
  %pid = call i32 @GetCurrentProcessId()
  br label %suffix
suffix:
  %i = phi i32 [ 22, %entry ], [ %next, %suffix ]
  %val = phi i32 [ %pid, %entry ], [ %rest, %suffix ]
  %digit = and i32 %val, 15
  %wide = trunc i32 %digit to i16
  %letter = add i16 %wide, 65
  %dst = getelementptr i16, ptr %name, i32 %i
  store i16 %letter, ptr %dst, align 2
  %rest = lshr i32 %val, 4
  %next = add i32 %i, 1
  %more = icmp ult i32 %next, 30
  br i1 %more, label %suffix, label %mutex
mutex:
  %a1 = call i32 @lml_single_instance_acquire(ptr %name, ptr %hm1)
  %a2 = call i32 @lml_single_instance_acquire(ptr %name, ptr %hm2)
  %duplicate = load ptr, ptr %hm2, align 8
  call void @lml_single_instance_release(ptr %duplicate)
  %h1 = load ptr, ptr %hm1, align 8
  call void @lml_single_instance_release(ptr %h1)
  %a3 = call i32 @lml_single_instance_acquire(ptr %name, ptr %hm2)
  %h2 = load ptr, ptr %hm2, align 8
  call void @lml_single_instance_release(ptr %h2)
  %m1 = icmp eq i32 %a1, 1
  %m2 = icmp eq i32 %a2, 0
  %m3 = icmp eq i32 %a3, 1
  %ma = and i1 %m1, %m2
  %mok = and i1 %ma, %m3
  %moki = zext i1 %mok to i32
  call void @lml_test_record(ptr @t_win_mtx, i32 %moki)

  call void @lml_tray_init(ptr %tray, ptr null, i32 1, i32 32769)
  %tmsg = call i32 @lml_tray_register_taskbar_created_message(ptr null)
  %tok = icmp ne i32 %tmsg, 0
  %toki = zext i1 %tok to i32
  call void @lml_test_record(ptr @t_tray, i32 %toki)
  ret void
}

define dso_local void @mainCRTStartup() nounwind {
entry:
  %rc = call i32 @ext_test_run()
  call void @lml_exit(i32 %rc)
  unreachable
}

declare i32 @lml_bring_to_foreground(ptr)
declare i32 @lml_cursor_in_rect(ptr)
declare void @lml_dib_begin_canvas(ptr, ptr, i32, i32)
declare i32 @lml_dib_present(ptr, ptr, i32, i32)
declare i32 @lml_dwm_apply_window(ptr, i32, i32, i32)
declare void @lml_enable_per_monitor_dpi()
declare i32 @lml_key_is_down(i32)
declare i32 @lml_startup_is_enabled(ptr)
declare i32 @lml_startup_set_enabled(ptr, i32)
declare i32 @lml_theme_apps_dark()
declare void @lml_theme_set_menu_dark(i32)
declare i32 @lml_theme_system_dark()
declare i32 @lml_tray_add(ptr, ptr, ptr)
declare i32 @lml_tray_get_rect(ptr, ptr)
declare i32 @lml_tray_remove(ptr)
declare i32 @lml_tray_set_icon(ptr, ptr)
declare i32 @lml_tray_set_tooltip(ptr, ptr)
declare void @lml_trim_working_set()
declare void @lml_work_area_for_point(i32, i32, ptr)
declare void @lml_work_area_near_cursor(ptr)
@t_win = private unnamed_addr constant [23 x i8] c"win/platform contracts\00"
@empty_name = private constant i16 0
define internal void @win_contract() nounwind {
entry:
  %area = alloca {i32, i32, i32, i32, float, i32}, align 8
  %rect = alloca [4 x i32], align 4
  %tray = alloca %struct.LmlTray, align 8
  %dib = alloca %struct.LmlDib, align 8
  %canvas = alloca {ptr, i32, i32, i32, i32, i32, i32, i32}, align 8
  ; Process-local options. Empty names fail before any registry write.
  call void @lml_enable_per_monitor_dpi()
  call void @lml_trim_working_set()
  %startup = call i32 @lml_startup_is_enabled(ptr @empty_name)
  %write = call i32 @lml_startup_set_enabled(ptr @empty_name, i32 1)
  %reg = or i32 %startup, %write
  %dwm = call i32 @lml_dwm_apply_window(ptr null, i32 0, i32 0, i32 0)
  %front = call i32 @lml_bring_to_foreground(ptr null)
  %window = or i32 %dwm, %front
  %invalid = or i32 %reg, %window
  %apps = call i32 @lml_theme_apps_dark()
  %sys = call i32 @lml_theme_system_dark()
  call void @lml_theme_set_menu_dark(i32 %apps)
  %dark = or i32 %apps, %sys
  call void @lml_work_area_for_point(i32 0, i32 0, ptr %area)
  call void @lml_work_area_near_cursor(ptr %area)
  %state = call i32 @lml_key_is_down(i32 0)
  %bits = or i32 %dark, %state
  %boolean = icmp ule i32 %bits, 1
  store [4 x i32] zeroinitializer, ptr %rect, align 4
  %inside = call i32 @lml_cursor_in_rect(ptr %rect)
  ; No HWND: never add or remove an actual tray icon.
  call void @lml_tray_init(ptr %tray, ptr null, i32 1, i32 32769)
  %added = call i32 @lml_tray_add(ptr %tray, ptr null, ptr @empty_name)
  %icon = call i32 @lml_tray_set_icon(ptr %tray, ptr null)
  %tip = call i32 @lml_tray_set_tooltip(ptr %tray, ptr @empty_name)
  %del = call i32 @lml_tray_remove(ptr %tray)
  %place = call i32 @lml_tray_get_rect(ptr %tray, ptr %rect)
  %cache = and i32 %icon, %tip
  %updated = icmp eq i32 %cache, 1
  %actions = or i32 %added, %del
  %points = or i32 %place, %inside
  %tray_fail = or i32 %actions, %points
  %fail = or i32 %tray_fail, %invalid
  ; Empty DIB must not draw into a desktop DC.
  store %struct.LmlDib zeroinitializer, ptr %dib, align 8
  call void @lml_dib_begin_canvas(ptr %dib, ptr %canvas, i32 1, i32 1)
  %data = load ptr, ptr %canvas, align 8
  %empty = icmp eq ptr %data, null
  %show = call i32 @lml_dib_present(ptr %dib, ptr null, i32 1, i32 1)
  %all = or i32 %fail, %show
  %rejected = icmp eq i32 %all, 0
  %valid = and i1 %boolean, %updated
  %safe = and i1 %empty, %rejected
  %passed = and i1 %safe, %valid
  %result = zext i1 %passed to i32
  call void @lml_test_record(ptr @t_win, i32 %result)
  ret void
}

declare void @lml_draw_glyph(ptr, ptr, i16, i32, i32, i32, i32, i32)
declare ptr @lml_font_create(ptr, float, i32, i32)
declare ptr @lml_icon_font_family(ptr)
declare dllimport i32 @DeleteObject(ptr)

@t_ring = private unnamed_addr constant [42 x i8] c"win/ring storage, capacity and wraparound\00"

declare hidden ptr @lml_win_gui_alloc()
declare hidden void @lml_win_queue_push(ptr, ptr)
declare hidden i32 @lml_win_queue_pop(ptr, ptr)
declare void @lml_free(ptr)
declare dllimport ptr @GetProcessHeap()
declare dllimport i64 @HeapSize(ptr, i32, ptr)

; No HWND or input device required. Check the backing allocation before
; touching the last slot, then fill, overfill and drain the real queue twice.
define internal void @test_win_ring() nounwind {
entry:
  %ev = alloca [14 x i32], align 4
  %last = getelementptr i32, ptr %ev, i64 13
  %win = call ptr @lml_win_gui_alloc()
  %valid = icmp ne ptr %win, null
  br i1 %valid, label %size, label %fail
size:
  %heap = call ptr @GetProcessHeap()
  %bytes = call i64 @HeapSize(ptr %heap, i32 0, ptr %win)
  %fits = icmp sge i64 %bytes, 3624 ; header + 64 events of 56 bytes
  br i1 %fits, label %round, label %fail
round:
  %base = phi i32 [ 0, %size ], [ 64, %empty ]
  br label %fill
fill:
  %i = phi i32 [ 0, %round ], [ %inc, %fill ]
  store [14 x i32] zeroinitializer, ptr %ev, align 4
  %value = add i32 %base, %i
  store i32 %value, ptr %last, align 4
  call void @lml_win_queue_push(ptr %win, ptr %ev)
  %inc = add i32 %i, 1
  %full = icmp eq i32 %inc, 65
  br i1 %full, label %pop, label %fill
pop:
  %j = phi i32 [ 0, %fill ], [ %next, %advance ]
  store i32 -1, ptr %last, align 4
  %read = call i32 @lml_win_queue_pop(ptr %win, ptr %ev)
  %got = load i32, ptr %last, align 4
  %want = add i32 %base, %j
  %same = icmp eq i32 %got, %want
  %one = icmp eq i32 %read, 1
  %ok = and i1 %same, %one
  br i1 %ok, label %advance, label %fail
advance:
  %next = add i32 %j, 1
  %drained = icmp eq i32 %next, 64
  br i1 %drained, label %check, label %pop
check:
  %extra = call i32 @lml_win_queue_pop(ptr %win, ptr %ev)
  %none = icmp eq i32 %extra, 0
  br i1 %none, label %empty, label %fail
empty:
  %done = icmp eq i32 %base, 64
  br i1 %done, label %finish, label %round
fail:
  br label %finish
finish:
  %passed = phi i32 [ 1, %empty ], [ 0, %fail ]
  call void @lml_free(ptr %win)
  call void @lml_test_record(ptr @t_ring, i32 %passed)
  ret void
}

@t_tray_tip = private unnamed_addr constant [47 x i8] c"tray/unregistered tooltip cache and long dedup\00"
@t_audio_rate = private unnamed_addr constant [27 x i8] c"audio/win rate upper bound\00"
declare ptr @lml_audio_start(ptr, ptr, i32, i32)

define internal void @win_dummy_mix(ptr %ctx, ptr %pcm, i32 %frames, i32 %rate, i32 %ch) nounwind {
entry:
  ret void
}

define internal void @test_win_tray_and_audio() nounwind {
entry:
  %tray = alloca %struct.LmlTray, align 8
  %long_tip = alloca [140 x i16], align 2
  br label %fill
fill:
  %i = phi i32 [ 0, %entry ], [ %ni, %fill ]
  %i64 = zext i32 %i to i64
  %tp = getelementptr [140 x i16], ptr %long_tip, i64 0, i64 %i64
  store i16 65, ptr %tp, align 2 ; 'A'
  %ni = add i32 %i, 1
  %more = icmp slt i32 %ni, 139
  br i1 %more, label %fill, label %run
run:
  %tend = getelementptr [140 x i16], ptr %long_tip, i64 0, i64 139
  store i16 0, ptr %tend, align 2
  ; 1. Unregistered tray must cache truncated tooltip and return 1 without shell notification.
  call void @lml_tray_init(ptr %tray, ptr null, i32 1, i32 32769)
  %r_unreg = call i32 @lml_tray_set_tooltip(ptr %tray, ptr %long_tip)
  %tip0_p = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 6, i64 0
  %tip126_p = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 6, i64 126
  %tip127_p = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 6, i64 127
  %c0 = load i16, ptr %tip0_p, align 2
  %c126 = load i16, ptr %tip126_p, align 2
  %c127 = load i16, ptr %tip127_p, align 2
  ; 2. With shown=1 and invalid sentinel HWND, re-passing same >127-unit tooltip must
  ;    compare against truncated copy and return 1 without calling Shell_NotifyIconW.
  %hp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 0
  %sp = getelementptr %struct.LmlTray, ptr %tray, i64 0, i32 3
  store ptr inttoptr (i64 1 to ptr), ptr %hp, align 8
  store i32 1, ptr %sp, align 4
  %r_dedup = call i32 @lml_tray_set_tooltip(ptr %tray, ptr %long_tip)
  store ptr null, ptr %hp, align 8
  store i32 0, ptr %sp, align 4
  %k0 = icmp eq i32 %r_unreg, 1
  %k1 = icmp eq i16 %c0, 65
  %k2 = icmp eq i16 %c126, 65
  %k3 = icmp eq i16 %c127, 0
  %k4 = icmp eq i32 %r_dedup, 1
  %a0 = and i1 %k0, %k1
  %a1 = and i1 %k2, %k3
  %a01 = and i1 %a0, %a1
  %tip_ok = and i1 %a01, %k4
  %tip_i = zext i1 %tip_ok to i32
  call void @lml_test_record(ptr @t_tray_tip, i32 %tip_i)

  ; 3. Excessive sample rates must be rejected before rate * blk_align can overflow i32.
  %a_hi = call ptr @lml_audio_start(ptr @win_dummy_mix, ptr null, i32 384001, i32 2)
  %a_max = call ptr @lml_audio_start(ptr @win_dummy_mix, ptr null, i32 2147483647, i32 8)
  %r0 = icmp eq ptr %a_hi, null
  %r1 = icmp eq ptr %a_max, null
  %rate_ok = and i1 %r0, %r1
  %rate_i = zext i1 %rate_ok to i32
  call void @lml_test_record(ptr @t_audio_rate, i32 %rate_i)
  ret void
}

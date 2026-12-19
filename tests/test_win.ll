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
declare dllimport i32 @SetConsoleOutputCP(i32)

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
  %text_ok = and i1 %width_ok, %height_ok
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
  %cp = call i32 @SetConsoleOutputCP(i32 65001)
  %rc = call i32 @ext_test_run()
  call void @lml_exit(i32 %rc)
  unreachable
}

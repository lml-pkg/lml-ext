; tests/test_ext.ll -- Portable lml-ext/gfx unit tests (Windows, Linux, macOS).

%struct.LmlCanvas = type { ptr, i32, i32, i32, i32, i32, i32, i32 }
%struct.LmlRect = type { i32, i32, i32, i32 }
%struct.LmlWorkArea = type { i32, i32, i32, i32, float, i32 }

; lml/test
declare void @lml_test_reset()
declare void @lml_test_record(ptr, i32)
declare i32 @lml_test_finish()

; lml-ext/gfx (canvas)
declare i32 @lml_color_to_colorref(i32)
declare i32 @lml_color_scaled(i32, float)
declare i32 @lml_color_over(i32, float, i32)
declare float @lml_relative_luminance(i32)
declare void @lml_canvas_init(ptr, ptr, i32, i32, i32)
declare void @lml_canvas_set_clip(ptr, i32, i32, i32, i32)
declare void @lml_canvas_clear(ptr, i32)
declare void @lml_canvas_fill_rect(ptr, float, float, float, float, i32, float)
declare void @lml_canvas_stroke_rrect(ptr, float, float, float, float, float, float, i32, float)

; lml-ext/gfx (placement)
declare i32 @lml_point_in_rect(i32, i32, ptr)
declare void @lml_place_shift_into(ptr, i32, i32, i32, i32, i32, ptr, ptr)
declare void @lml_place_center(ptr, i32, i32, ptr, ptr)
declare void @lml_place_near_point(ptr, i32, i32, i32, i32, i32, i32, ptr, ptr)

; Platform-specific extra tests (implemented in test_win.ll / test_linux.ll / test_macos.ll)
declare void @test_ext_platform_extra()
declare void @test_img_all()

@t_gfx_col = private unnamed_addr constant [18 x i8] c"gfx/color_and_lum\00", align 1
@t_gfx_sdf = private unnamed_addr constant [23 x i8] c"gfx/sdf_canvas_clipped\00", align 1
@t_gfx_r0 = private unnamed_addr constant [20 x i8] c"gfx/stroke_rrect_r0\00", align 1
@t_gfx_plc = private unnamed_addr constant [23 x i8] c"gfx/placement_and_rect\00", align 1

define internal void @test_gfx() minsize optsize nounwind {
entry:
  %pixels = alloca [1024 x i32], align 4
  %cv = alloca %struct.LmlCanvas, align 8
  %wa = alloca %struct.LmlWorkArea, align 4
  %rc = alloca %struct.LmlRect, align 4
  %ox = alloca i32, align 4
  %oy = alloca i32, align 4
  %ox2 = alloca i32, align 4
  %oy2 = alloca i32, align 4
  %sx = alloca i32, align 4
  %sy = alloca i32, align 4

  %cr = call i32 @lml_color_to_colorref(i32 1122867)
  %sc = call i32 @lml_color_scaled(i32 8405024, float 5.000000e-01)
  %ov = call i32 @lml_color_over(i32 16777215, float 5.000000e-01, i32 0)
  %l0 = call float @lml_relative_luminance(i32 0)
  %l1 = call float @lml_relative_luminance(i32 16777215)
  %k1 = icmp eq i32 %cr, 3351057
  %k2 = icmp eq i32 %sc, 4202512
  %k3 = icmp eq i32 %ov, 8421504
  %k4 = fcmp oeq float %l0, 0.0
  %k5 = fcmp ogt float %l1, 0x3FEE666660000000
  %ka = and i1 %k1, %k2
  %kb = and i1 %k3, %k4
  %kc = and i1 %ka, %kb
  %kok = and i1 %kc, %k5
  %koki = zext i1 %kok to i32
  call void @lml_test_record(ptr @t_gfx_col, i32 %koki)

  call void @lml_canvas_init(ptr %cv, ptr %pixels, i32 24, i32 24, i32 32)
  call void @lml_canvas_clear(ptr %cv, i32 0)
  call void @lml_canvas_stroke_rrect(ptr %cv, float 2.0, float 2.0, float 22.0, float 22.0, float 4.0, float 2.0, i32 16777215, float 1.0)
  %p_ctr = getelementptr i32, ptr %pixels, i64 396
  %v_ctr = load i32, ptr %p_ctr, align 4
  %p_edg = getelementptr i32, ptr %pixels, i64 76
  %v_edg = load i32, ptr %p_edg, align 4
  call void @lml_canvas_set_clip(ptr %cv, i32 0, i32 0, i32 8, i32 8)
  call void @lml_canvas_fill_rect(ptr %cv, float 0.0, float 0.0, float 24.0, float 24.0, i32 16711680, float 1.0)
  %v_ctr2 = load i32, ptr %p_ctr, align 4
  %p_in = getelementptr i32, ptr %pixels, i64 33
  %v_in = load i32, ptr %p_in, align 4
  %g1 = icmp eq i32 %v_ctr, -16777216
  %g2 = icmp eq i32 %v_edg, -1
  %g3 = icmp eq i32 %v_ctr2, -16777216
  %g4 = icmp eq i32 %v_in, -65536
  %ga = and i1 %g1, %g2
  %gb = and i1 %g3, %g4
  %gok = and i1 %ga, %gb
  %goki = zext i1 %gok to i32
  call void @lml_test_record(ptr @t_gfx_sdf, i32 %goki)

  ; Regression: stroke_rrect with r=0 (< margin) must draw top & bottom edge centers
  call void @lml_canvas_init(ptr %cv, ptr %pixels, i32 24, i32 24, i32 32)
  call void @lml_canvas_clear(ptr %cv, i32 0)
  call void @lml_canvas_stroke_rrect(ptr %cv, float 2.0, float 2.0, float 22.0, float 22.0, float 0.0, float 2.0, i32 16777215, float 1.0)
  %r0_top = load i32, ptr %p_edg, align 4
  %p_bot = getelementptr i32, ptr %pixels, i64 684
  %r0_bot = load i32, ptr %p_bot, align 4
  %r0_mid = load i32, ptr %p_ctr, align 4
  %rk1 = icmp eq i32 %r0_top, -1
  %rk2 = icmp eq i32 %r0_bot, -1
  %rk3 = icmp eq i32 %r0_mid, -16777216
  %rka = and i1 %rk1, %rk2
  %rkok = and i1 %rka, %rk3
  %rkoki = zext i1 %rkok to i32
  call void @lml_test_record(ptr @t_gfx_r0, i32 %rkoki)

  ; Cross-platform placement & rect math
  %w0 = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 0
  %w1 = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 1
  %w2 = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 2
  %w3 = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 3
  store i32 0, ptr %w0, align 4
  store i32 0, ptr %w1, align 4
  store i32 1000, ptr %w2, align 4
  store i32 600, ptr %w3, align 4
  call void @lml_place_center(ptr %wa, i32 200, i32 100, ptr %ox, ptr %oy)
  call void @lml_place_near_point(ptr %wa, i32 500, i32 580, i32 200, i32 100, i32 10, i32 10, ptr %ox2, ptr %oy2)
  call void @lml_place_shift_into(ptr %wa, i32 950, i32 -20, i32 200, i32 100, i32 12, ptr %sx, ptr %sy)
  %r0 = getelementptr %struct.LmlRect, ptr %rc, i64 0, i32 0
  %r1 = getelementptr %struct.LmlRect, ptr %rc, i64 0, i32 1
  %r2 = getelementptr %struct.LmlRect, ptr %rc, i64 0, i32 2
  %r3 = getelementptr %struct.LmlRect, ptr %rc, i64 0, i32 3
  store i32 10, ptr %r0, align 4
  store i32 20, ptr %r1, align 4
  store i32 30, ptr %r2, align 4
  store i32 40, ptr %r3, align 4
  %pin1 = call i32 @lml_point_in_rect(i32 10, i32 20, ptr %rc)
  %pin2 = call i32 @lml_point_in_rect(i32 30, i32 20, ptr %rc)
  %cx = load i32, ptr %ox, align 4
  %cy = load i32, ptr %oy, align 4
  %ny = load i32, ptr %oy2, align 4
  %shx = load i32, ptr %sx, align 4
  %shy = load i32, ptr %sy, align 4
  %p1 = icmp eq i32 %cx, 400
  %p2 = icmp eq i32 %cy, 250
  %p3 = icmp eq i32 %ny, 470
  %p4 = icmp eq i32 %shx, 788
  %p5 = icmp eq i32 %shy, 12
  %p6 = icmp eq i32 %pin1, 1
  %p7 = icmp eq i32 %pin2, 0
  %pa = and i1 %p1, %p2
  %pb = and i1 %p3, %p4
  %pc = and i1 %p5, %p6
  %pab = and i1 %pa, %pb
  %pabc = and i1 %pab, %pc
  %pok = and i1 %pabc, %p7
  %poki = zext i1 %pok to i32
  call void @lml_test_record(ptr @t_gfx_plc, i32 %poki)
  ret void
}

define dso_local i32 @ext_test_run() minsize optsize nounwind {
entry:
  call void @lml_test_reset()
  call void @test_gfx()
  call void @test_img_all()
  call void @test_ext_platform_extra()
  %rc = call i32 @lml_test_finish()
  ret i32 %rc
}

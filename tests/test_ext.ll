; tests/test_ext.ll -- Portable lml-ext unit tests (Windows, Linux, macOS).

%struct.LmlCanvas = type { ptr, i32, i32, i32, i32, i32, i32, i32 }
%struct.LmlRect = type { i32, i32, i32, i32 }
%struct.LmlWorkArea = type { i32, i32, i32, i32, float, i32 }

; lml/test
declare void @test_sample_geometry()
declare void @test_image_contracts()
declare void @test_f64_all()
declare void @lml_test_reset()
declare void @test_native()
declare void @lml_test_record(ptr, i32)
declare i32 @lml_test_finish()

; lml-ext/gfx (canvas)
declare i32 @lml_color_to_colorref(i32)
declare i32 @lml_color_scaled(i32, float)
declare i32 @lml_color_over(i32, float, i32)
declare float @lml_gfx_srgb24_relative_luminance(i32)
declare float @lml_gfx_srgb_u8_to_linear_clamped(i32) nounwind memory(none)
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
declare void @test_sampling_all()
declare void @test_nanovdb_all()
declare void @test_ptex_all()
declare void @test_mesh_all()
declare void @test_img_all()

@t_gfx_col = private unnamed_addr constant [18 x i8] c"gfx/color_and_lum\00", align 1
@t_srgb_clamp = private unnamed_addr constant [22 x i8] c"gfx/clamped sRGB byte\00"
@t_gfx_sdf = private unnamed_addr constant [23 x i8] c"gfx/sdf_canvas_clipped\00", align 1
@t_gfx_r0 = private unnamed_addr constant [20 x i8] c"gfx/stroke_rrect_r0\00", align 1
@t_gfx_plc = private unnamed_addr constant [23 x i8] c"gfx/placement_and_rect\00", align 1

define internal void @test_gfx() nounwind {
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
  %l0 = call float @lml_gfx_srgb24_relative_luminance(i32 0)
  %l1 = call float @lml_gfx_srgb24_relative_luminance(i32 16777215)
  %k1 = icmp eq i32 %cr, 3351057
  %k2 = icmp eq i32 %sc, 4202512
  %k3 = icmp eq i32 %ov, 8421504
  %k4 = fcmp oeq float %l0, 0.0
  %k5 = fcmp ogt float %l1, f0x3F733333
  %ka = and i1 %k1, %k2
  %kb = and i1 %k3, %k4
  %kc = and i1 %ka, %kb
  %kok = and i1 %kc, %k5
  %koki = zext i1 %kok to i32
  call void @lml_test_record(ptr @t_gfx_col, i32 %koki)

  ; Out-of-range i32 inputs must clamp, not wrap modulo 256.
  %srgb_below = call float @lml_gfx_srgb_u8_to_linear_clamped(i32 -1)
  %srgb_above = call float @lml_gfx_srgb_u8_to_linear_clamped(i32 256)
  %srgb_low = fcmp oeq float %srgb_below, 0.0
  %srgb_high = fcmp oeq float %srgb_above, 1.0
  %srgb_clamped = and i1 %srgb_low, %srgb_high
  %srgb_clamped_i = zext i1 %srgb_clamped to i32
  call void @lml_test_record(ptr @t_srgb_clamp, i32 %srgb_clamped_i)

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
  %nx = load i32, ptr %ox2, align 4
  %nxok = icmp eq i32 %nx, 400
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
  %pall = and i1 %pabc, %p7
  %pok = and i1 %pall, %nxok
  %poki = zext i1 %pok to i32
  call void @lml_test_record(ptr @t_gfx_plc, i32 %poki)

  ; Only 10 and 6 pixels remain, so shrink the margins independently.
  call void @lml_place_near_point(ptr %wa, i32 0, i32 0, i32 990, i32 594, i32 10, i32 20, ptr %ox, ptr %oy)
  %mx = load i32, ptr %ox, align 4
  %my = load i32, ptr %oy, align 4
  %mxok = icmp eq i32 %mx, 5
  %myok = icmp eq i32 %my, 3
  %margin = and i1 %mxok, %myok
  %mi = zext i1 %margin to i32
  call void @lml_test_record(ptr @t_margin, i32 %mi)

  call void @lml_canvas_init(ptr %cv, ptr %pixels, i32 24, i32 24, i32 23)
  %buf = load ptr, ptr %cv, align 8
  %empty = icmp eq ptr %buf, null
  %ei = zext i1 %empty to i32
  call void @lml_test_record(ptr @t_stride, i32 %ei)

  ; Pixel center on the stroke centerline. Coverage is capped at 1/4.
  call void @lml_canvas_init(ptr %cv, ptr %pixels, i32 24, i32 24, i32 32)
  call void @lml_canvas_clear(ptr %cv, i32 0)
  call void @lml_canvas_stroke_rrect(ptr %cv, float 2.5, float 2.5, float 22.5, float 22.5, float 0.0, float 0.25, i32 16777215, float 1.0)
  %edge = load i32, ptr %p_edg, align 4
  %quarter = icmp eq i32 %edge, -12566464
  %qi = zext i1 %quarter to i32
  call void @lml_test_record(ptr @t_thin, i32 %qi)

  ; #747474 against black has relative luminance ~0.174647.
  %lum = call float @lml_gfx_srgb24_relative_luminance(i32 7631988)
  %bias = fadd float %lum, f0x3D4CCCCD
  %contrast = fmul float %bias, 20.0
  %below = fcmp olt float %contrast, 4.5
  %above = fcmp ogt float %contrast, 4.4921875
  %wcag = and i1 %below, %above
  %wi = zext i1 %wcag to i32
  call void @lml_test_record(ptr @t_wcag, i32 %wi)
  ret void
}

define dso_local i32 @ext_test_run() nounwind {
entry:
  call void @lml_test_reset()
  call void @test_native()
  call void @test_gfx()
  call void @test_linalg()
  %axes = call i32 @test_axes()
  call void @lml_test_record(ptr @t_axes, i32 %axes)
  %normals = call i32 @test_normal_layouts()
  call void @lml_test_record(ptr @t_normals, i32 %normals)
  %mixed = call i32 @test_mixed_mesh()
  call void @lml_test_record(ptr @t_mixed, i32 %mixed)
  %ears = call i32 @test_pentagon()
  call void @lml_test_record(ptr @t_ears, i32 %ears)
  %dq = call i32 @test_degen_quad()
  call void @lml_test_record(ptr @t_degen_quad, i32 %dq)
  call void @test_sample_geometry()
  call void @test_image_contracts()
  call void @test_f64_all()
  call void @test_sampling_all()
  call void @test_nanovdb_all()
  call void @test_ptex_all()
  call void @test_mesh_all()
  call void @test_img_all()
  call void @test_ext_platform_extra()
  %rc = call i32 @lml_test_finish()
  ret i32 %rc
}

@t_margin = private constant [11 x i8] c"gfx/margin\00"
@t_stride = private constant [11 x i8] c"gfx/stride\00"
@t_thin = private constant [9 x i8] c"gfx/thin\00"
@t_wcag = private constant [9 x i8] c"gfx/wcag\00"
@t_singular = private constant [16 x i8] c"linalg/singular\00"
@t_ray_box = private unnamed_addr constant [25 x i8] c"linalg/ray entry at tMax\00"
@t_bounds = private constant [14 x i8] c"linalg/bounds\00"
@t_projection = private constant [18 x i8] c"linalg/projection\00"
@t_normalize = private constant [17 x i8] c"linalg/normalize\00"
@t_derivative = private constant [18 x i8] c"linalg/derivative\00"
@t_mixed = private constant [10 x i8] c"ply/mixed\00"
@t_ears = private constant [9 x i8] c"ply/ears\00"
@t_degen_quad = private unnamed_addr constant [20 x i8] c"ply/degenerate_quad\00", align 1
@ply_collinear = private constant [188 x i8] c"ply\0Aformat ascii 1.0\0Aelement vertex 4\0Aproperty float x\0Aproperty float y\0Aproperty float z\0Aelement face 1\0Aproperty list uchar int vertex_indices\0Aend_header\0A0 0 0\0A1 0 0\0A2 0 0\0A3 0 0\0A4 0 1 2 3\0A"
@ply_bowtie = private constant [188 x i8] c"ply\0Aformat ascii 1.0\0Aelement vertex 4\0Aproperty float x\0Aproperty float y\0Aproperty float z\0Aelement face 1\0Aproperty list uchar int vertex_indices\0Aend_header\0A0 0 0\0A2 2 0\0A2 0 0\0A0 2 0\0A4 0 1 2 3\0A"

%struct.LmlVec3f = type { float, float, float }
%struct.LmlBounds3f = type { %struct.LmlVec3f, %struct.LmlVec3f }
%struct.LmlMat4 = type { [4 x <4 x float>] }
%struct.LmlTransform = type { %struct.LmlMat4, %struct.LmlMat4 }

declare i32 @lml_mat3_invert(ptr captures(none), ptr captures(none))
declare i32 @lml_mat4_invert(ptr captures(none), ptr captures(none))
declare %struct.LmlVec3f @lml_vec3_normalize(%struct.LmlVec3f) memory(none)
declare i32 @lml_bounds3_intersects_ray(ptr captures(none), %struct.LmlVec3f, %struct.LmlVec3f, float, i32) nounwind memory(argmem: read)
declare %struct.LmlBounds3f @lml_bounds3_empty() memory(none)
declare %struct.LmlBounds3f @lml_bounds3_union_box(%struct.LmlBounds3f, %struct.LmlBounds3f) memory(none)
declare float @lml_bounds3_surface_area(%struct.LmlBounds3f) memory(none)
declare void @lml_xform_perspective_fov_deg(float, float, float, ptr captures(none))
declare %struct.LmlBounds3f @lml_xform_apply_bounds(ptr captures(none), %struct.LmlBounds3f) nounwind memory(argmem: read)
declare %struct.LmlVec3f @lml_eval_cubic_bezier(ptr captures(none), float, ptr)

; Duplicate rows can leave a nonzero pivot after rounded elimination.
@singular3 = private constant [9 x float] [
  float 1.0, float 1.0, float 1.0,
  float 1.0, float 1.0, float 1.0,
  float 0.0, float f0x24000000, float 1.0], align 4
@singular4 = private constant [16 x float] [
  float 5.0, float 3.0, float 0.0, float 0.0,
  float 5.0, float 3.0, float 0.0, float 0.0,
  float 0.0, float 0.0, float 1.0, float 0.0,
  float 0.0, float 0.0, float 0.0, float 1.0], align 16
@controls = private constant [4 x %struct.LmlVec3f] [
  %struct.LmlVec3f {float 8388608.0, float 0.0, float 0.0},
  %struct.LmlVec3f {float 8388608.0, float 0.0, float 0.0},
  %struct.LmlVec3f {float 8388609.0, float 0.0, float 0.0},
  %struct.LmlVec3f {float 8388609.0, float 0.0, float 0.0}]

; Check all six coordinates, including both ends of a projected interval.
define internal i1 @is_cube(%struct.LmlBounds3f %box, float %min, float %max) nounwind memory(none) {
entry:
  %a = extractvalue %struct.LmlBounds3f %box, 0, 0
  %b = extractvalue %struct.LmlBounds3f %box, 0, 1
  %c = extractvalue %struct.LmlBounds3f %box, 0, 2
  %d = extractvalue %struct.LmlBounds3f %box, 1, 0
  %e = extractvalue %struct.LmlBounds3f %box, 1, 1
  %f = extractvalue %struct.LmlBounds3f %box, 1, 2
  %ax = fcmp oeq float %a, %min
  %ay = fcmp oeq float %b, %min
  %az = fcmp oeq float %c, %min
  %bx = fcmp oeq float %d, %max
  %by = fcmp oeq float %e, %max
  %bz = fcmp oeq float %f, %max
  %x = and i1 %ax, %bx
  %y = and i1 %ay, %by
  %z = and i1 %az, %bz
  %xy = and i1 %x, %y
  %all = and i1 %xy, %z
  ret i1 %all
}

define internal void @test_linalg() nounwind {
entry:
  call void @test_matrix_range()
  call void @test_projection_range()
  call void @test_quadratic_range()
  %ray_box = alloca %struct.LmlBounds3f, align 4
  %out = alloca %struct.LmlMat4, align 16
  %xf = alloca %struct.LmlTransform, align 16
  %deriv = alloca %struct.LmlVec3f, align 4
  %a = call i32 @lml_mat3_invert(ptr @singular3, ptr %out)
  %b = call i32 @lml_mat4_invert(ptr @singular4, ptr %out)
  %either = or i32 %a, %b
  %reject = icmp eq i32 %either, 0
  %ri = zext i1 %reject to i32
  call void @lml_test_record(ptr @t_singular, i32 %ri)
  %comp = call i32 @test_comp()
  call void @lml_test_record(ptr @t_comp, i32 %comp)
  %geom32 = call i32 @test_geom32()
  call void @lml_test_record(ptr @t_geom, i32 %geom32)
  call void @test_coordinate_range()
  %empty = call %struct.LmlBounds3f @lml_bounds3_empty()
  %area = call float @lml_bounds3_surface_area(%struct.LmlBounds3f %empty)
  %zero = fcmp oeq float %area, 0.0
  %box = insertvalue %struct.LmlBounds3f { %struct.LmlVec3f { float -1.0, float -1.0, float -1.0 }, %struct.LmlVec3f poison }, %struct.LmlVec3f { float 1.0, float 1.0, float 1.0 }, 1
  %union = call %struct.LmlBounds3f @lml_bounds3_union_box(%struct.LmlBounds3f %box, %struct.LmlBounds3f %empty)
  %reverse = call %struct.LmlBounds3f @lml_bounds3_union_box(%struct.LmlBounds3f %empty, %struct.LmlBounds3f %box)
  %lhs = call i1 @is_cube(%struct.LmlBounds3f %union, float -1.0, float 1.0)
  %rhs = call i1 @is_cube(%struct.LmlBounds3f %reverse, float -1.0, float 1.0)
  %same = and i1 %lhs, %rhs
  %bounds = and i1 %zero, %same
  %bi = zext i1 %bounds to i32
  call void @lml_test_record(ptr @t_bounds, i32 %bi)

  ; Negative x direction: enter the unit cube at t=1, strictly before tMax.
  store %struct.LmlBounds3f %box, ptr %ray_box, align 4
  %in = call i32 @lml_bounds3_intersects_ray(ptr %ray_box, %struct.LmlVec3f { float 2.0, float 0.0, float 0.0 }, %struct.LmlVec3f { float -1.0, float 4.0, float 4.0 }, float 2.0, i32 1)
  %edge = call i32 @lml_bounds3_intersects_ray(ptr %ray_box, %struct.LmlVec3f { float 2.0, float 0.0, float 0.0 }, %struct.LmlVec3f { float -1.0, float 4.0, float 4.0 }, float 1.0, i32 1)
  %miss = icmp eq i32 %edge, 0
  %ray_ok = select i1 %miss, i32 %in, i32 0
  call void @lml_test_record(ptr @t_ray_box, i32 %ray_ok)

  call void @lml_xform_perspective_fov_deg(float 90.0, float 0.5, float 10.0, ptr %xf)
  %project = call %struct.LmlBounds3f @lml_xform_apply_bounds(ptr %xf, %struct.LmlBounds3f %box)
  %full = call i1 @is_cube(%struct.LmlBounds3f %project, float f0xFF800000, float f0x7F800000)
  %fi = zext i1 %full to i32
  call void @lml_test_record(ptr @t_projection, i32 %fi)

  %big = call %struct.LmlVec3f @lml_vec3_normalize(%struct.LmlVec3f {float f0x7F000000, float 0.0, float 0.0})
  %tiny = call %struct.LmlVec3f @lml_vec3_normalize(%struct.LmlVec3f {float 0.0, float f0x03800000, float 0.0})
  %x = extractvalue %struct.LmlVec3f %big, 0
  %y = extractvalue %struct.LmlVec3f %tiny, 1
  %ux = fcmp oeq float %x, 1.0
  %uy = fcmp oeq float %y, 1.0
  %unit = and i1 %ux, %uy
  %ui = zext i1 %unit to i32
  call void @lml_test_record(ptr @t_normalize, i32 %ui)

  %point = call %struct.LmlVec3f @lml_eval_cubic_bezier(ptr @controls, float 0.5, ptr %deriv)
  %dx = load float, ptr %deriv, align 4
  %exact = fcmp oeq float %dx, 1.5
  %di = zext i1 %exact to i32
  call void @lml_test_record(ptr @t_derivative, i32 %di)
  ret void
}

%struct.LmlPlyTriQuadMesh = type { i32, i32, ptr, ptr, ptr, i32, i32, ptr, i32, i32, ptr, i32, i32, ptr }
%struct.LmlPlyMesh = type { i32, i32, ptr, ptr, ptr, ptr }
%struct.LmlByteBuf = type { ptr, i32, i32 }
declare i32 @lml_ply_triquad_read_buf(ptr, i64, ptr)
declare i32 @lml_ply_triquad_read_file(ptr, ptr)
declare i32 @lml_ply_triquad_write_file(ptr, ptr)
declare i32 @lml_ply_triquad_triangulate_inplace(ptr)
declare void @lml_ply_triquad_free(ptr)
declare i32 @lml_ply_read_buf(ptr, i64, ptr)
declare void @lml_ply_free(ptr)
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_push_cstr(ptr, ptr)
declare i32 @lml_buf_push_u64_hex16(ptr, i64)
declare i32 @lml_fs_remove(ptr)
declare i32 @lml_fs_exists(ptr)
declare i1 @llvm.vector.reduce.and.v4i1(<4 x i1>)
declare i1 @llvm.vector.reduce.and.v3i1(<3 x i1>)

@ply_prefix = private constant [10 x i8] c".lml-ply-\00"
@mixed = private constant [228 x i8] c"ply\0Aformat ascii 1.0\0Aelement vertex 4\0Aproperty float x\0Aproperty float y\0Aproperty float z\0Aelement face 2\0Aproperty list uchar int vertex_indices\0Aproperty int face_indices\0Aend_header\0A0 0 0\0A3 0 0\0A3 3 0\0A0 3 0\0A4 0 1 2 3 42\0A3 0 1 2 17\0A"
@concave = private constant [196 x i8] c"ply\0Aformat ascii 1.0\0Aelement vertex 5\0Aproperty float x\0Aproperty float y\0Aproperty float z\0Aelement face 1\0Aproperty list uchar int vertex_indices\0Aend_header\0A0 0 0\0A3 0 0\0A3 3 0\0A2 1 0\0A0 3 0\0A5 0 1 2 3 4\0A"

; The file puts the quad first. In memory IDs follow triangle, quad order.
define internal i1 @check_mixed(ptr captures(none) %mesh) nounwind memory(read) {
entry:
  %m = load %struct.LmlPlyTriQuadMesh, ptr %mesh, align 8
  %t = extractvalue %struct.LmlPlyTriQuadMesh %m, 5
  %q = extractvalue %struct.LmlPlyTriQuadMesh %m, 8
  %n = extractvalue %struct.LmlPlyTriQuadMesh %m, 11
  %quad = extractvalue %struct.LmlPlyTriQuadMesh %m, 10
  %ids = extractvalue %struct.LmlPlyTriQuadMesh %m, 13
  %t1 = icmp eq i32 %t, 3
  %q1 = icmp eq i32 %q, 4
  %n2 = icmp eq i32 %n, 2
  %hasq = icmp ne ptr %quad, null
  %hasids = icmp ne ptr %ids, null
  %counts = and i1 %t1, %q1
  %sizes = and i1 %counts, %n2
  %data = and i1 %hasq, %hasids
  %ok = and i1 %sizes, %data
  br i1 %ok, label %check, label %fail
check:
  %v = load <4 x i32>, ptr %quad, align 4
  %cmp = icmp eq <4 x i32> %v, <i32 0, i32 1, i32 3, i32 2>
  %order = call i1 @llvm.vector.reduce.and.v4i1(<4 x i1> %cmp)
  %id0 = load i32, ptr %ids, align 4
  %p1 = getelementptr i32, ptr %ids, i64 1
  %id1 = load i32, ptr %p1, align 4
  %tri = icmp eq i32 %id0, 17
  %four = icmp eq i32 %id1, 42
  %both = and i1 %tri, %four
  %valid = and i1 %order, %both
  ret i1 %valid
fail:
  ret i1 false
}

@t_normals = private unnamed_addr constant [36 x i8] c"ply/replace normals in both layouts\00"

declare i32 @lml_ply_triquad_compute_smooth_normals(ptr)
declare i32 @lml_ply_triangle_mesh_compute_smooth_normals(ptr)

define internal i1 @check_normal(ptr captures(none) %slot) nounwind memory(argmem: read) {
entry:
  %normals = load ptr, ptr %slot, align 8
  %empty = icmp eq ptr %normals, null
  br i1 %empty, label %fail, label %read
read:
  %v = load <3 x float>, ptr %normals, align 4
  %match = fcmp oeq <3 x float> %v, <float 0.0, float 0.0, float 1.0>
  %ok = call i1 @llvm.vector.reduce.and.v3i1(<3 x i1> %match)
  ret i1 %ok
fail:
  ret i1 false
}

; Both entry points are i32(ptr) but their count and index fields differ.
define internal i32 @test_normal_layouts() nounwind {
entry:
  %mixed_mesh = alloca %struct.LmlPlyTriQuadMesh, align 8
  %tri_mesh = alloca %struct.LmlPlyMesh, align 8
  store %struct.LmlPlyTriQuadMesh zeroinitializer, ptr %mixed_mesh, align 8
  store %struct.LmlPlyMesh zeroinitializer, ptr %tri_mesh, align 8
  %read_m = call i32 @lml_ply_triquad_read_buf(ptr @mixed, i64 228, ptr %mixed_mesh)
  %read_t = call i32 @lml_ply_read_buf(ptr @concave, i64 196, ptr %tri_mesh)
  %read = and i32 %read_m, %read_t
  %ok = icmp eq i32 %read, 1
  br i1 %ok, label %compute, label %done
compute:
  %m = call i32 @lml_ply_triquad_compute_smooth_normals(ptr %mixed_mesh)
  %t = call i32 @lml_ply_triangle_mesh_compute_smooth_normals(ptr %tri_mesh)
  %a = and i32 %m, %t
  %ready = icmp eq i32 %a, 1
  br i1 %ready, label %replace, label %done
replace:
  %mn = getelementptr %struct.LmlPlyTriQuadMesh, ptr %mixed_mesh, i32 0, i32 3
  %tn = getelementptr %struct.LmlPlyMesh, ptr %tri_mesh, i32 0, i32 3
  %mp = load ptr, ptr %mn, align 8
  %tp = load ptr, ptr %tn, align 8
  store float 1.0, ptr %mp, align 4
  store float 1.0, ptr %tp, align 4
  %mr = call i32 @lml_ply_triquad_compute_smooth_normals(ptr %mixed_mesh)
  %tr = call i32 @lml_ply_triangle_mesh_compute_smooth_normals(ptr %tri_mesh)
  %b = and i32 %mr, %tr
  %m_ok = call i1 @check_normal(ptr %mn)
  %t_ok = call i1 @check_normal(ptr %tn)
  %both = and i1 %m_ok, %t_ok
  %result = select i1 %both, i32 %b, i32 0
  br label %done
done:
  %rc = phi i32 [ 0, %entry ], [ 0, %compute ], [ %result, %replace ]
  call void @lml_ply_triquad_free(ptr %mixed_mesh)
  call void @lml_ply_free(ptr %tri_mesh)
  ret i32 %rc
}

define internal i32 @test_mixed_mesh() nounwind {
entry:
  %mesh = alloca %struct.LmlPlyTriQuadMesh, align 8
  %buf = alloca %struct.LmlByteBuf, align 8
  store %struct.LmlPlyTriQuadMesh zeroinitializer, ptr %mesh, align 8
  call void @lml_buf_init(ptr %buf)
  %read = call i32 @lml_ply_triquad_read_buf(ptr @mixed, i64 228, ptr %mesh)
  %parsed = icmp eq i32 %read, 1
  %initial = call i1 @check_mixed(ptr %mesh)
  %good = and i1 %parsed, %initial
  br i1 %good, label %name, label %fail
name:
  %token = ptrtoaddr ptr %mesh to i64
  %prefix = call i32 @lml_buf_push_cstr(ptr %buf, ptr @ply_prefix)
  %suffix = call i32 @lml_buf_push_u64_hex16(ptr %buf, i64 %token)
  %pushed = and i32 %prefix, %suffix
  %named = icmp eq i32 %pushed, 1
  br i1 %named, label %check_path, label %fail
check_path:
  %path = load ptr, ptr %buf, align 8
  %exists = call i32 @lml_fs_exists(ptr %path)
  %free = icmp eq i32 %exists, 0
  br i1 %free, label %write, label %fail
write:
  %wr = call i32 @lml_ply_triquad_write_file(ptr %path, ptr %mesh)
  call void @lml_ply_triquad_free(ptr %mesh)
  %rd = call i32 @lml_ply_triquad_read_file(ptr %path, ptr %mesh)
  %rm = call i32 @lml_fs_remove(ptr %path)
  %io = and i32 %wr, %rd
  %done = and i32 %io, %rm
  %roundtrip = icmp eq i32 %done, 1
  %again = call i1 @check_mixed(ptr %mesh)
  %valid = and i1 %roundtrip, %again
  br i1 %valid, label %boundary, label %fail
boundary:
  %stream = call i32 @test_ply_large(ptr %path)
  call void @lml_test_record(ptr @t_ply_bulk, i32 %stream)
  call void @test_ply_file_flags(ptr %path)

  %converted = call i32 @lml_ply_triquad_triangulate_inplace(ptr %mesh)
  %m = load %struct.LmlPlyTriQuadMesh, ptr %mesh, align 8
  %n = extractvalue %struct.LmlPlyTriQuadMesh %m, 11
  %ids = extractvalue %struct.LmlPlyTriQuadMesh %m, 13
  %success = icmp eq i32 %converted, 1
  %three = icmp eq i32 %n, 3
  %present = icmp ne ptr %ids, null
  %count = and i1 %three, %present
  %check = and i1 %count, %success
  br i1 %check, label %verify, label %fail
verify:
  %values = load <3 x i32>, ptr %ids, align 4
  %matches = icmp eq <3 x i32> %values, <i32 17, i32 42, i32 42>
  %ok = call i1 @llvm.vector.reduce.and.v3i1(<3 x i1> %matches)
  br label %cleanup
fail:
  br label %cleanup
cleanup:
  %pass = phi i1 [ false, %fail ], [ %ok, %verify ]
  call void @lml_ply_triquad_free(ptr %mesh)
  call void @lml_buf_free(ptr %buf)
  %rc = zext i1 %pass to i32
  ret i32 %rc
}

; The fan from vertex 0 has a reversed triangle. Require three CCW
; triangles whose signed double areas sum to 12, independent of ear order.
@xy = private constant [5 x <2 x i32>] [<2 x i32> <i32 0, i32 0>, <2 x i32> <i32 3, i32 0>, <2 x i32> <i32 3, i32 3>, <2 x i32> <i32 2, i32 1>, <2 x i32> <i32 0, i32 3>]

define internal i32 @test_pentagon() nounwind {
entry:
  %mesh = alloca %struct.LmlPlyMesh, align 8
  store %struct.LmlPlyMesh zeroinitializer, ptr %mesh, align 8
  %r = call i32 @lml_ply_read_buf(ptr @concave, i64 196, ptr %mesh)
  %m = load %struct.LmlPlyMesh, ptr %mesh, align 8
  %n = extractvalue %struct.LmlPlyMesh %m, 1
  %indices = extractvalue %struct.LmlPlyMesh %m, 5
  %parsed = icmp eq i32 %r, 1
  %count = icmp eq i32 %n, 3
  %has = icmp ne ptr %indices, null
  %data = and i1 %count, %has
  %ready = and i1 %parsed, %data
  br i1 %ready, label %tri, label %fail
tri:
  %i = phi i64 [ 0, %entry ], [ %next, %advance ]
  %sum = phi i32 [ 0, %entry ], [ %total, %advance ]
  %p = getelementptr [3 x i32], ptr %indices, i64 %i
  %v = load <3 x i32>, ptr %p, align 4
  %range = icmp ult <3 x i32> %v, splat (i32 5)
  %safe = call i1 @llvm.vector.reduce.and.v3i1(<3 x i1> %range)
  br i1 %safe, label %area, label %fail
area:
  %a = extractelement <3 x i32> %v, i32 0
  %b = extractelement <3 x i32> %v, i32 1
  %c = extractelement <3 x i32> %v, i32 2
  %ap = getelementptr <2 x i32>, ptr @xy, i32 %a
  %bp = getelementptr <2 x i32>, ptr @xy, i32 %b
  %cp = getelementptr <2 x i32>, ptr @xy, i32 %c
  %av = load <2 x i32>, ptr %ap, align 4
  %bv = load <2 x i32>, ptr %bp, align 4
  %cv = load <2 x i32>, ptr %cp, align 4
  %u = sub <2 x i32> %bv, %av
  %w = sub <2 x i32> %cv, %av
  %rev = shufflevector <2 x i32> %w, <2 x i32> poison, <2 x i32> <i32 1, i32 0>
  %products = mul <2 x i32> %u, %rev
  %lhs = extractelement <2 x i32> %products, i32 0
  %rhs = extractelement <2 x i32> %products, i32 1
  %cross = sub i32 %lhs, %rhs
  %positive = icmp sgt i32 %cross, 0
  br i1 %positive, label %advance, label %fail
advance:
  %total = add i32 %sum, %cross
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 3
  br i1 %more, label %tri, label %cleanup
fail:
  br label %cleanup
cleanup:
  %area2 = phi i32 [ 0, %fail ], [ %total, %advance ]
  call void @lml_ply_free(ptr %mesh)
  %ok = icmp eq i32 %area2, 12
  %rc = zext i1 %ok to i32
  ret i32 %rc
}

define internal i32 @test_degen_quad() nounwind {
entry:
  %tm0 = alloca %struct.LmlPlyMesh, align 8
  %tm1 = alloca %struct.LmlPlyMesh, align 8
  %qm = alloca %struct.LmlPlyTriQuadMesh, align 8
  store %struct.LmlPlyMesh zeroinitializer, ptr %tm0, align 8
  store %struct.LmlPlyMesh zeroinitializer, ptr %tm1, align 8
  store %struct.LmlPlyTriQuadMesh zeroinitializer, ptr %qm, align 8
  %r0 = call i32 @lml_ply_read_buf(ptr @ply_collinear, i64 188, ptr %tm0)
  %n0p = getelementptr %struct.LmlPlyMesh, ptr %tm0, i64 0, i32 1
  %n0 = load i32, ptr %n0p, align 4
  call void @lml_ply_free(ptr %tm0)
  %r1 = call i32 @lml_ply_read_buf(ptr @ply_bowtie, i64 188, ptr %tm1)
  %n1p = getelementptr %struct.LmlPlyMesh, ptr %tm1, i64 0, i32 1
  %n1 = load i32, ptr %n1p, align 4
  call void @lml_ply_free(ptr %tm1)
  %rq = call i32 @lml_ply_triquad_read_buf(ptr @ply_collinear, i64 188, ptr %qm)
  %rt = call i32 @lml_ply_triquad_triangulate_inplace(ptr %qm)
  %nqp = getelementptr %struct.LmlPlyTriQuadMesh, ptr %qm, i64 0, i32 5
  %nq = load i32, ptr %nqp, align 4
  call void @lml_ply_triquad_free(ptr %qm)
  %k0 = icmp eq i32 %r0, 1
  %k1 = icmp eq i32 %n0, 2
  %k2 = icmp eq i32 %r1, 1
  %k3 = icmp eq i32 %n1, 2
  %k4 = icmp eq i32 %rq, 1
  %k5 = icmp eq i32 %rt, 1
  %k6 = icmp eq i32 %nq, 6
  %a0 = and i1 %k0, %k1
  %a1 = and i1 %k2, %k3
  %a2 = and i1 %k4, %k5
  %a01 = and i1 %a0, %a1
  %a26 = and i1 %a2, %k6
  %all = and i1 %a01, %a26
  %res = zext i1 %all to i32
  ret i32 %res
}

@t_comp = private unnamed_addr constant [28 x i8] c"linalg/compensated binary32\00"

declare void @lml_mat3_mul_compensated(ptr, ptr, ptr)
declare i32 @lml_mat3_invert_compensated(ptr, ptr)
declare i32 @lml_mat4_invert_compensated(ptr, ptr)
; This dot product loses its middle term in an ordinary binary32 sum.
@lhs3 = private constant [9 x float] [float 67108864.0, float 1.0, float -67108864.0,
                                    float 0.0, float 1.0, float 0.0, float 0.0, float 0.0, float 1.0]
@rhs3 = private constant [9 x float] [float 1.0, float 0.0, float 0.0,
                                    float 1.0, float 1.0, float 0.0, float 1.0, float 0.0, float 1.0]

define internal i32 @test_comp() nounwind {
entry:
  %a = alloca [9 x float], align 4
  %b = alloca [16 x float], align 4
  %r = call i32 @lml_mat3_invert_compensated(ptr @rhs3, ptr %a)
  %ok = icmp eq i32 %r, 1
  br i1 %ok, label %check, label %fail
check:
  %q = getelementptr float, ptr %a, i64 6
  %f = load float, ptr %q, align 4
  %cofactor = fcmp oeq float %f, -1.0
  call void @lml_mat3_mul_compensated(ptr @rhs3, ptr %a, ptr %a)
  %z = load float, ptr %q, align 4
  %alias = fcmp oeq float %z, 0.0
  call void @lml_mat3_mul_compensated(ptr @lhs3, ptr @rhs3, ptr %a)
  %v = load float, ptr %a, align 4
  %one = fcmp oeq float %v, 1.0
  store [16 x float] zeroinitializer, ptr %b, align 4
  %p = getelementptr float, ptr %b, i64 3
  store float 8.0, ptr %p, align 4
  %r4 = call i32 @lml_mat4_invert_compensated(ptr %b, ptr %b)
  %singular = icmp eq i32 %r4, 0
  %keep = load float, ptr %p, align 4
  %unchanged = fcmp oeq float %keep, 8.0
  %a1 = and i1 %cofactor, %alias
  %a2 = and i1 %singular, %unchanged
  %a3 = and i1 %a1, %a2
  %a4 = and i1 %a3, %one
  %res = zext i1 %a4 to i32
  ret i32 %res
fail:
  ret i32 0
}

@t_geom = private unnamed_addr constant [25 x i8] c"linalg/binary32 geometry\00"
declare float @lml_vec3_len_f32(%struct.LmlVec3f)
declare %struct.LmlVec3f @lml_vec3_normalize_f32(%struct.LmlVec3f)
declare %struct.LmlVec3f @lml_vec3_cross_compensated(%struct.LmlVec3f, %struct.LmlVec3f)
declare i32 @lml_quadratic_compensated(float, float, float, ptr, ptr)
declare void @lml_xform_perspective_fov_deg_f32(float, float, float, ptr)
declare i32 @lml_mat4_swaps_handedness_compensated(ptr)

@t_axes = private unnamed_addr constant [33 x i8] c"linalg/degrees, radians and axes\00"

%struct.LmlFrame = type { %struct.LmlVec3f, %struct.LmlVec3f, %struct.LmlVec3f }
declare float @lml_angle_between_unit_vectors_rad(%struct.LmlVec3f, %struct.LmlVec3f)
declare float @lml_angle_between_unit_vectors_rad_f32(%struct.LmlVec3f, %struct.LmlVec3f)
declare void @lml_xform_rotate_deg(float, %struct.LmlVec3f, ptr)
declare void @lml_xform_rotate_deg_f32(float, %struct.LmlVec3f, ptr)
declare void @lml_orthonormal_basis_from_unit_vector(%struct.LmlVec3f, ptr, ptr)
declare %struct.LmlFrame @lml_frame_from_unit_z(%struct.LmlVec3f)
declare i32 @lml_bounds3_longest_axis(%struct.LmlBounds3f)
declare float @lml_perlin_noise3(float, float, float)

define internal i32 @test_axes() nounwind {
entry:
  %u = alloca %struct.LmlVec3f, align 4
  %v = alloca %struct.LmlVec3f, align 4
  %a = alloca %struct.LmlTransform, align 16
  %b = alloca %struct.LmlTransform, align 16
  %z = insertvalue %struct.LmlVec3f zeroinitializer, float 1.0, 2
  call void @lml_orthonormal_basis_from_unit_vector(%struct.LmlVec3f %z, ptr %u, ptr %v)
  %x = load %struct.LmlVec3f, ptr %u, align 4
  %y = load %struct.LmlVec3f, ptr %v, align 4
  %fr = call %struct.LmlFrame @lml_frame_from_unit_z(%struct.LmlVec3f %z)
  %fx = extractvalue %struct.LmlFrame %fr, 0, 0
  %fy = extractvalue %struct.LmlFrame %fr, 1, 1
  %xx = fcmp oeq float %fx, 1.0
  %yy = fcmp oeq float %fy, 1.0
  %basis = and i1 %xx, %yy
  %rad = call float @lml_angle_between_unit_vectors_rad(%struct.LmlVec3f %x, %struct.LmlVec3f %y)
  %rad32 = call float @lml_angle_between_unit_vectors_rad_f32(%struct.LmlVec3f %x, %struct.LmlVec3f %y)
  %lo = fcmp ogt float %rad, 1.5703125
  %hi = fcmp olt float %rad, 1.5712890625
  %lo32 = fcmp ogt float %rad32, 1.5703125
  %hi32 = fcmp olt float %rad32, 1.5712890625
  %p = and i1 %lo, %hi
  %q = and i1 %lo32, %hi32
  %angles = and i1 %p, %q
  call void @lml_xform_rotate_deg(float 90.0, %struct.LmlVec3f %z, ptr %a)
  call void @lml_xform_rotate_deg_f32(float 90.0, %struct.LmlVec3f %z, ptr %b)
  %ay = getelementptr float, ptr %a, i32 4
  %by = getelementptr float, ptr %b, i32 4
  %s = load float, ptr %ay, align 4
  %t = load float, ptr %by, align 4
  %sok = fcmp ogt float %s, 0.9999847412109375
  %tok = fcmp ogt float %t, 0.9999847412109375
  %rotate = and i1 %sok, %tok
  %box = insertvalue %struct.LmlBounds3f zeroinitializer, %struct.LmlVec3f %y, 1
  %axis = call i32 @lml_bounds3_longest_axis(%struct.LmlBounds3f %box)
  %longest = icmp eq i32 %axis, 1
  %noise = call float @lml_perlin_noise3(float -1.0, float 1.0, float 2.0)
  %lattice = fcmp oeq float %noise, 0.0
  %checks = and i1 %lattice, %longest
  %r = and i1 %basis, %angles
  %w = and i1 %rotate, %checks
  %ok = and i1 %r, %w
  %rc = zext i1 %ok to i32
  ret i32 %rc
}

define internal i32 @test_geom32() nounwind {
entry:
  %lo = alloca float, align 4
  %hi = alloca float, align 4
  %proj = alloca [32 x float], align 16
  ; The dot product rounds 2^24 + 1 + 1 down twice, before sqrt.
  %l = call float @lml_vec3_len_f32(%struct.LmlVec3f {float 4096.0, float 1.0, float 1.0})
  %exact = fcmp oeq float %l, 4096.0
  %n = call %struct.LmlVec3f @lml_vec3_normalize_f32(%struct.LmlVec3f {float 3.0, float 4.0, float 0.0})
  %ny = extractvalue %struct.LmlVec3f %n, 1
  %unit = fcmp oeq float %ny, f0x3F4CCCCD
  %v = call %struct.LmlVec3f @lml_vec3_cross_compensated(%struct.LmlVec3f {float 4097.0, float 4096.0, float 0.0}, %struct.LmlVec3f {float 4098.0, float 4097.0, float 0.0})
  %vz = extractvalue %struct.LmlVec3f %v, 2
  %resid = fcmp oeq float %vz, 1.0
  %r = call i32 @lml_quadratic_compensated(float 1.0, float 5.0, float 6.0, ptr %lo, ptr %hi)
  %bad = call i32 @lml_quadratic_compensated(float 1.0, float 0.0, float 1.0, ptr %lo, ptr %hi)
  %a = load float, ptr %lo, align 4
  %b = load float, ptr %hi, align 4
  %sorted0 = fcmp oeq float %a, -3.0
  %sorted1 = fcmp oeq float %b, -2.0
  %success = icmp eq i32 %r, 1
  %fail = icmp eq i32 %bad, 0
  call void @lml_xform_perspective_fov_deg_f32(float 90.0, float 1.0, float 2.0, ptr %proj)
  %m23 = getelementptr float, ptr %proj, i64 11
  %z = load float, ptr %m23, align 4
  %depth = fcmp oeq float %z, -2.0
  store float -1.0, ptr %proj, align 4
  %swaps = call i32 @lml_mat4_swaps_handedness_compensated(ptr %proj)
  %left = icmp eq i32 %swaps, 1
  %c0 = and i1 %exact, %unit
  %c1 = and i1 %c0, %resid
  %c2 = and i1 %sorted0, %sorted1
  %c3 = and i1 %success, %fail
  %c4 = and i1 %c2, %c3
  %c5 = and i1 %c1, %c4
  %c6 = and i1 %depth, %left
  %ok = and i1 %c5, %c6
  %rc = zext i1 %ok to i32
  ret i32 %rc
}

; Each last row is a copy of the first. Rounded cofactors alone can
; leave an apparently nonzero determinant. Failure must not publish X.
@dependent3 = private constant [9 x float] [
  float f0x3F4CCCCD, float f0x3F19999A, float f0x3F000000,
  float f0x3E99999A, float f0x3E99999A, float f0x3DCCCCCD,
  float f0x3F4CCCCD, float f0x3F19999A, float f0x3F000000], align 16
@dependent4 = private constant [16 x float] [
  float f0x3F4CCCCD, float f0x3F19999A, float f0x3F000000, float f0x3E99999A,
  float f0x3E99999A, float f0x3DCCCCCD, float f0x3F19999A, float f0x3F4CCCCD,
  float f0x3E4CCCCD, float f0x3F19999A, float f0x3DCCCCCD, float f0x3F333333,
  float f0x3F4CCCCD, float f0x3F19999A, float f0x3F000000, float f0x3E99999A], align 16
@large3 = private constant [9 x float] [
  float f0x5D800000, float 0.0, float 0.0,
  float 0.0, float f0x5D800000, float 0.0,
  float 0.0, float 0.0, float f0x5D800000], align 16
@reflect4 = private constant [16 x float] [
  float f0xA1800000, float 0.0, float 0.0, float 0.0,
  float 0.0, float f0x21800000, float 0.0, float 0.0,
  float 0.0, float 0.0, float f0x21800000, float 0.0,
  float 0.0, float 0.0, float 0.0, float f0x21800000], align 16
; A small but nonzero cofactor loses bits before the FP32 divide.
@mixed3 = private constant [9 x float] [
  float f0xEFB1092D, float 0.0, float 0.0,
  float 0.0, float f0x9D89CB11, float 0.0,
  float 0.0, float 0.0, float f0x9E36778B], align 16
@t_projection_range = private constant [30 x i8] c"linalg/FP32 scaled projection\00"

; For far = 2*near, the exact depth rows are [2, -2*near] and
; [1, 0]. Check the inverse as well when the plane product loses range.
define internal i1 @scaled_projection(float %near) nounwind {
entry:
  %xf = alloca [32 x float], align 16
  %far = fmul float %near, 2.0
  call void @lml_xform_perspective_fov_deg_f32(float 80.0, float %near, float %far, ptr %xf)
  %ratiop = getelementptr float, ptr %xf, i64 10
  %ratio = load float, ptr %ratiop, align 4
  %offsetp = getelementptr float, ptr %xf, i64 11
  %offset = load float, ptr %offsetp, align 4
  %wp = getelementptr float, ptr %xf, i64 14
  %w = load float, ptr %wp, align 4
  %iwp = getelementptr float, ptr %xf, i64 27
  %iw = load float, ptr %iwp, align 4
  %idp = getelementptr float, ptr %xf, i64 30
  %id = load float, ptr %idp, align 4
  %ibp = getelementptr float, ptr %xf, i64 31
  %ib = load float, ptr %ibp, align 4
  %minus_far = fneg float %far
  %x = fmul float %id, %near
  %y = fmul float %ib, %near
  %a = fcmp oeq float %ratio, 2.0
  %b = fcmp oeq float %offset, %minus_far
  %c = fcmp oeq float %w, 1.0
  %d = fcmp oeq float %iw, 1.0
  %e = fcmp oeq float %x, -0.5
  %f = fcmp oeq float %y, 1.0
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %ef = and i1 %e, %f
  %abcd = and i1 %ab, %cd
  %valid = and i1 %abcd, %ef
  ret i1 %valid
}

define internal void @test_projection_range() nounwind {
entry:
  %small = call i1 @scaled_projection(float f0x0D800000)
  %large = call i1 @scaled_projection(float f0x71800000)
  %both = and i1 %small, %large
  %result = zext i1 %both to i32
  call void @lml_test_record(ptr @t_projection_range, i32 %result)
  ret void
}

@t_quadratic_range = private constant [30 x i8] c"linalg/scaled quadratic roots\00"

define internal i1 @scaled_roots(float %k) nounwind {
entry:
  %lo = alloca float, align 4
  %hi = alloca float, align 4
  store float -1.0, ptr %lo, align 4
  store float -1.0, ptr %hi, align 4
  %b = fmul float %k, -3.0
  %c = fmul float %k, 2.0
  %r = call i32 @lml_quadratic_compensated(float %k, float %b, float %c, ptr %lo, ptr %hi)
  ; x*x + x + 1 has no real roots. Rejection preserves both earlier roots.
  %bad = call i32 @lml_quadratic_compensated(float %k, float %k, float %k, ptr %lo, ptr %hi)
  %x = load float, ptr %lo, align 4
  %y = load float, ptr %hi, align 4
  %a = fcmp oeq float %x, 1.0
  %z = fcmp oeq float %y, 2.0
  %root = and i1 %a, %z
  %pass = icmp eq i32 %r, 1
  %fail = icmp eq i32 %bad, 0
  %flags = and i1 %pass, %fail
  %valid = and i1 %root, %flags
  ret i1 %valid
}

define internal void @test_quadratic_range() nounwind {
entry:
  %tiny = call i1 @scaled_roots(float f0x00000001)
  %small = call i1 @scaled_roots(float f0x0D800000)
  %large = call i1 @scaled_roots(float f0x71800000)
  %pair = and i1 %small, %large
  %valid = and i1 %pair, %tiny
  %result = zext i1 %valid to i32
  call void @lml_test_record(ptr @t_quadratic_range, i32 %result)
  ret void
}

@t_reject = private constant [33 x i8] c"linalg/FP32 compensated singular\00"
@t_range = private constant [36 x i8] c"linalg/FP32 scaled inverse and sign\00"

define internal void @test_matrix_range() nounwind {
entry:
  call void @test_view()
  %out = alloca [16 x float], align 16
  store float 17.0, ptr %out, align 4
  %r3 = call i32 @lml_mat3_invert_compensated(ptr @dependent3, ptr %out)
  %x3 = load float, ptr %out, align 4
  %keep3 = fcmp oeq float %x3, 17.0
  %r4 = call i32 @lml_mat4_invert_compensated(ptr @dependent4, ptr %out)
  %x4 = load float, ptr %out, align 4
  %keep4 = fcmp oeq float %x4, 17.0
  %keep = and i1 %keep3, %keep4
  %either = or i32 %r3, %r4
  %rejected = icmp eq i32 %either, 0
  %ok = and i1 %keep, %rejected
  %pass = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_reject, i32 %pass)
  %large = call i32 @lml_mat3_invert_compensated(ptr @large3, ptr %out)
  %a = load float, ptr %out, align 4
  %small = call i32 @lml_mat4_invert_compensated(ptr @reflect4, ptr %out)
  %b = load float, ptr %out, align 4
  %neg = call i32 @lml_mat4_swaps_handedness_compensated(ptr @reflect4)
  %va = fcmp oeq float %a, f0x21800000
  %vb = fcmp oeq float %b, f0xDD800000
  %values = and i1 %va, %vb
  %valid = zext i1 %values to i32
  %both = and i32 %large, %small
  %sign = and i32 %both, %neg
  %scaled = and i32 %sign, %valid
  %mix = call i32 @lml_mat3_invert_compensated(ptr @mixed3, ptr %out)
  %p = getelementptr float, ptr %out, i64 4
  %xx = load float, ptr %p, align 4
  %diag = fmul float %xx, f0x9D89CB11
  %lo = fcmp ogt float %diag, f0x3F7FFFE0
  %hi = fcmp olt float %diag, f0x3F800010
  %close = and i1 %lo, %hi
  %accurate = zext i1 %close to i32
  %retry = and i32 %mix, %accurate
  %result = and i32 %scaled, %retry
  call void @lml_test_record(ptr @t_range, i32 %result)
  ret void
}

@t_view = private constant [25 x i8] c"linalg/FP32 distant view\00"

declare void @lml_xform_look_at(%struct.LmlVec3f, %struct.LmlVec3f, %struct.LmlVec3f, ptr)
declare void @lml_xform_look_at_compensated(%struct.LmlVec3f, %struct.LmlVec3f, %struct.LmlVec3f, ptr)

; The origin is sqrt(14)*k units ahead. The inverse must place the
; camera back at the original world position, even for large k.
define internal i1 @distant_view(ptr %xf) nounwind memory(argmem: read) {
entry:
  %zp = getelementptr float, ptr %xf, i64 11
  %ip = getelementptr float, ptr %xf, i64 23
  %z = load float, ptr %zp, align 4
  %iy = load float, ptr %ip, align 4
  %lo = fcmp ogt float %z, 374165.0
  %hi = fcmp olt float %z, 374166.0
  %depth = and i1 %lo, %hi
  %back = fcmp oeq float %iy, -200000.0
  %ok = and i1 %depth, %back
  ret i1 %ok
}

define internal void @test_view() nounwind {
entry:
  %xf = alloca [32 x float], align 16
  %p0 = insertvalue %struct.LmlVec3f poison, float 100000.0, 0
  %p1 = insertvalue %struct.LmlVec3f %p0, float -200000.0, 1
  %pos = insertvalue %struct.LmlVec3f %p1, float 300000.0, 2
  %up = insertvalue %struct.LmlVec3f zeroinitializer, float 1.0, 1
  call void @lml_xform_look_at(%struct.LmlVec3f %pos, %struct.LmlVec3f zeroinitializer, %struct.LmlVec3f %up, ptr %xf)
  %a = call i1 @distant_view(ptr %xf)
  call void @lml_xform_look_at_compensated(%struct.LmlVec3f %pos, %struct.LmlVec3f zeroinitializer, %struct.LmlVec3f %up, ptr %xf)
  %b = call i1 @distant_view(ptr %xf)
  %ok = and i1 %a, %b
  ; Looking along (1,1,1), the last two products overflow when
  ; summed before the negative first term. The final depth fits.
  call void @lml_xform_look_at_compensated(
      %struct.LmlVec3f { float f0xFEE00000, float f0x7F600000, float f0x7F600000 },
      %struct.LmlVec3f { float f0xFEC00000, float f0x7F700000, float f0x7F700000 }, %struct.LmlVec3f %up, ptr %xf)
  %zp = getelementptr float, ptr %xf, i64 11
  %depth = load float, ptr %zp, align 4
  %scaled = fdiv float %depth, f0x7F600000
  %lo = fcmp ogt float %scaled, -0.875
  %hi = fcmp olt float %scaled, -0.859375
  %within = and i1 %lo, %hi
  %all = and i1 %ok, %within
  %rc = zext i1 %all to i32
  call void @lml_test_record(ptr @t_view, i32 %rc)
  ret void
}

@t_ply_bulk = private constant [19 x i8] c"ply/large_transfer\00"
@bulk_faces = private constant [3 x i32] [i32 0, i32 1, i32 5999], align 4
declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare i32 @lml_ply_write_file(ptr, ptr)
declare i32 @lml_ply_read_file(ptr, ptr)

; 72,000 position bytes bypass the 64 KiB staging buffer. The triangle
; after the direct write must still reach the file in the right order.
define internal i32 @test_ply_large(ptr %path) nounwind {
entry:
  %in = alloca %struct.LmlPlyMesh, align 8
  %out = alloca %struct.LmlPlyMesh, align 8
  store %struct.LmlPlyMesh zeroinitializer, ptr %out, align 8
  %data = call ptr @lml_alloc_zero(i64 72000)
  %allocated = icmp ne ptr %data, null
  br i1 %allocated, label %setup, label %fail
setup:
  %second = getelementptr float, ptr %data, i32 3
  %last = getelementptr float, ptr %data, i32 17999
  store float 1.0, ptr %second, align 4
  store float 42.5, ptr %last, align 4
  %mesh = insertvalue %struct.LmlPlyMesh {i32 6000, i32 1, ptr null, ptr null, ptr null, ptr @bulk_faces}, ptr %data, 2
  store %struct.LmlPlyMesh %mesh, ptr %in, align 8
  %w = call i32 @lml_ply_write_file(ptr %path, ptr %in)
  call void @lml_free(ptr %data)
  %r = call i32 @lml_ply_read_file(ptr %path, ptr %out)
  %rm = call i32 @lml_fs_remove(ptr %path)
  %rw = and i32 %r, %w
  %all = and i32 %rw, %rm
  %valid = icmp eq i32 %all, 1
  br i1 %valid, label %shape, label %cleanup
shape:
  %result = load %struct.LmlPlyMesh, ptr %out, align 8
  %nv = extractvalue %struct.LmlPlyMesh %result, 0
  %nt = extractvalue %struct.LmlPlyMesh %result, 1
  %points = extractvalue %struct.LmlPlyMesh %result, 2
  %faces = extractvalue %struct.LmlPlyMesh %result, 5
  %many = icmp eq i32 %nv, 6000
  %one = icmp eq i32 %nt, 1
  %match = and i1 %many, %one
  br i1 %match, label %values, label %cleanup
values:
  %zptr = getelementptr float, ptr %points, i32 17999
  %iptr = getelementptr i32, ptr %faces, i32 2
  %z = load float, ptr %zptr, align 4
  %i = load i32, ptr %iptr, align 4
  %position = fcmp oeq float %z, 42.5
  %triangle = icmp eq i32 %i, 5999
  %ok = and i1 %position, %triangle
  br label %cleanup
cleanup:
  %success = phi i1 [ false, %setup ], [ false, %shape ], [ %ok, %values ]
  call void @lml_ply_free(ptr %out)
  %pass = zext i1 %success to i32
  ret i32 %pass
fail:
  ret i32 0
}

declare float @lml_sum_of_products_compensated(float, float, float, float)

@tag_small_parameter = private constant [35 x i8] c"linalg/Bezier small parameter FP32\00"
@small_parameter_cp = private constant [4 x %struct.LmlVec3f] [
  %struct.LmlVec3f zeroinitializer,
  %struct.LmlVec3f zeroinitializer,
  %struct.LmlVec3f { float f0x7F000000, float 0.0, float 0.0 },
  %struct.LmlVec3f zeroinitializer
], align 4
@near_tie_cp = private constant [4 x %struct.LmlVec3f] [
  %struct.LmlVec3f zeroinitializer,
  %struct.LmlVec3f zeroinitializer,
  %struct.LmlVec3f { float f0x7E800000, float f0xFE800000, float f0x29800000 },
  %struct.LmlVec3f { float 0.0, float 0.0, float f0x29800000 }
], align 4
@curve_extreme = private constant [4 x %struct.LmlVec3f] [
  %struct.LmlVec3f { float f0x00000001, float f0x7F7FFFFF, float 0.0 },
  %struct.LmlVec3f { float f0x00000001, float f0xFF7FFFFF, float 1.0 },
  %struct.LmlVec3f { float f0x00000001, float f0x7F7FFFFF, float f0xFF7FFFFF },
  %struct.LmlVec3f { float f0x00000001, float f0xFF7FFFFF, float f0x7F7FFFFF }
], align 4
@tag_noise = private constant [34 x i8] c"linalg/Perlin lattice period FP32\00"
@tag_curve = private constant [46 x i8] c"linalg/cubic Bezier point and derivative FP32\00"
@tiny_box = private constant %struct.LmlBounds3f { %struct.LmlVec3f { float 0.0, float 0.0, float 0.0 }, %struct.LmlVec3f { float f0x00000001, float 1.0, float 1.0 } }, align 4
@disjoint_box = private constant %struct.LmlBounds3f { %struct.LmlVec3f { float 0.0, float f0x00000001, float 0.0 }, %struct.LmlVec3f { float f0x00000001, float 1.0, float 1.0 } }, align 4
@constant_cp = private constant [4 x %struct.LmlVec3f] [%struct.LmlVec3f { float f0x7F7FFFFF, float 0.0, float 0.0 }, %struct.LmlVec3f { float f0x7F7FFFFF, float 0.0, float 0.0 }, %struct.LmlVec3f { float f0x7F7FFFFF, float 0.0, float 0.0 }, %struct.LmlVec3f { float f0x7F7FFFFF, float 0.0, float 0.0 }], align 4
@wide_box = private constant %struct.LmlBounds3f { %struct.LmlVec3f { float f0x7F000000, float -1.0, float -1.0 }, %struct.LmlVec3f { float f0x7F7FFFFF, float 1.0, float 1.0 } }, align 4
@tag_slab = private constant [51 x i8] c"linalg/finite ray interval across wide bounds FP32\00"
@tag_area = private constant [46 x i8] c"linalg/wide and subnormal box dimensions FP32\00"
@tag_cross = private constant [52 x i8] c"linalg/overflow cancellation in cross products FP32\00"

define internal void @test_coordinate_range() nounwind {
entry:
  %deriv = alloca %struct.LmlVec3f, align 4
  %regular = call float @lml_perlin_noise3(float 0.0, float 0.5, float 0.25)
  %large = call float @lml_perlin_noise3(float 1073741824.0, float 0.5, float 0.25)
  %limit = call float @lml_perlin_noise3(float f0xFF7FFFFF, float 0.5, float 0.25)
  %nonfinite = call float @lml_perlin_noise3(float +inf, float 0.5, float 0.25)
  %nonzero = fcmp one float %regular, 0.0
  %same = fcmp oeq float %regular, %large
  %same_limit = fcmp oeq float %regular, %limit
  %ignored = fcmp oeq float %nonfinite, 0.0
  %a0 = and i1 %nonzero, %same
  %a1 = and i1 %same_limit, %ignored
  %periodic = and i1 %a0, %a1
  %test_noise = zext i1 %periodic to i32
  call void @lml_test_record(ptr @tag_noise, i32 %test_noise)
  %pt = call %struct.LmlVec3f @lml_eval_cubic_bezier(ptr @curve_extreme, float 0.5, ptr %deriv)
  %x = extractvalue %struct.LmlVec3f %pt, 0
  %y = extractvalue %struct.LmlVec3f %pt, 1
  %dyv = load %struct.LmlVec3f, ptr %deriv, align 4
  %dy = extractvalue %struct.LmlVec3f %dyv, 1
  %start = call %struct.LmlVec3f @lml_eval_cubic_bezier(ptr @curve_extreme, float 0.0, ptr %deriv)
  %dzv = load %struct.LmlVec3f, ptr %deriv, align 4
  %dz = extractvalue %struct.LmlVec3f %dzv, 2
  %constant = fcmp oeq float %x, f0x00000001
  %center = fcmp oeq float %y, 0.0
  %flat = fcmp oeq float %dy, 0.0
  %tangent = fcmp oeq float %dz, 3.0
  %b0 = and i1 %constant, %center
  %b1 = and i1 %flat, %tangent
  %curve = and i1 %b0, %b1
  %high = call %struct.LmlVec3f @lml_eval_cubic_bezier(ptr @constant_cp, float 0.375, ptr null)
  %hx = extractvalue %struct.LmlVec3f %high, 0
  %high_ok = fcmp oeq float %hx, f0x7F7FFFFF
  %curves = and i1 %curve, %high_ok
  %test_curve = zext i1 %curves to i32
  call void @lml_test_record(ptr @tag_curve, i32 %test_curve)
  ; 3*(1-t)*t^2*p2 rounds to one minimum-subnormal unit.
  %small_pt = call %struct.LmlVec3f @lml_eval_cubic_bezier(ptr @small_parameter_cp, float f0x00000400, ptr null)
  %small_x = extractvalue %struct.LmlVec3f %small_pt, 0
  %point_ok = fcmp oeq float %small_x, f0x00000001
  ; A factor of (1-t) puts each magnitude just below 1.5 units.
  %tie_pt = call %struct.LmlVec3f @lml_eval_cubic_bezier(ptr @near_tie_cp, float f0x00000800, ptr null)
  %tie_x = extractvalue %struct.LmlVec3f %tie_pt, 0
  %tie_y = extractvalue %struct.LmlVec3f %tie_pt, 1
  %tie_pos = fcmp oeq float %tie_x, f0x00000001
  %tie_neg = fcmp oeq float %tie_y, f0x80000001
  %tie_ok = and i1 %tie_pos, %tie_neg
  %tiny_values = and i1 %point_ok, %tie_ok
  ; The z controls form a smooth step. Test the final addition's
  ; rounding error and a derivative just below a subnormal tie.
  %step_pt = call %struct.LmlVec3f @lml_eval_cubic_bezier(ptr @near_tie_cp, float f0x25000000, ptr null)
  %step_z = extractvalue %struct.LmlVec3f %step_pt, 2
  %step_point_ok = fcmp oeq float %step_z, f0x00000001
  %step_der = call %struct.LmlVec3f @lml_eval_cubic_bezier(ptr @near_tie_cp, float f0x0A000000, ptr %deriv)
  %step_vec = load %struct.LmlVec3f, ptr %deriv, align 4
  %step_dz = extractvalue %struct.LmlVec3f %step_vec, 2
  %step_slope_ok = fcmp oeq float %step_dz, f0x00000001
  %step_ok = and i1 %step_point_ok, %step_slope_ok
  %all_tiny = and i1 %tiny_values, %step_ok
  %small_rc = zext i1 %all_tiny to i32
  call void @lml_test_record(ptr @tag_small_parameter, i32 %small_rc)
  %hit = call i32 @lml_bounds3_intersects_ray(ptr @wide_box, %struct.LmlVec3f { float f0xFF000000, float 0.0, float 0.0 }, %struct.LmlVec3f { float f0x00400000, float +inf, float +inf }, float 3.0, i32 0)
  %cut = call i32 @lml_bounds3_intersects_ray(ptr @wide_box, %struct.LmlVec3f { float f0xFF000000, float 0.0, float 0.0 }, %struct.LmlVec3f { float f0x00400000, float +inf, float +inf }, float 2.0, i32 0)
  %hit_ok = icmp eq i32 %hit, 1
  %cut_ok = icmp eq i32 %cut, 0
  %rays = and i1 %hit_ok, %cut_ok
  ; Both x exit and y entry can round to zero, with disjoint intervals.
  %inside = call i32 @lml_bounds3_intersects_ray(ptr @tiny_box, %struct.LmlVec3f zeroinitializer, %struct.LmlVec3f { float 0.5, float 1.0, float 1.0 }, float 1.0, i32 0)
  %miss = call i32 @lml_bounds3_intersects_ray(ptr @disjoint_box, %struct.LmlVec3f zeroinitializer, %struct.LmlVec3f { float 0.25, float 0.5, float 1.0 }, float 1.0, i32 0)
  %inside_ok = icmp eq i32 %inside, 1
  %miss_ok = icmp eq i32 %miss, 0
  %small_rays = and i1 %inside_ok, %miss_ok
  %both = and i1 %rays, %small_rays
  %test_slab = zext i1 %both to i32
  call void @lml_test_record(ptr @tag_slab, i32 %test_slab)
  %axis = call i32 @lml_bounds3_longest_axis(%struct.LmlBounds3f { %struct.LmlVec3f { float f0xFF7FFFFF, float f0xFF000000, float 0.0 }, %struct.LmlVec3f { float f0x7F7FFFFF, float f0x7F000000, float 0.0 } })
  %area = call float @lml_bounds3_surface_area(%struct.LmlBounds3f { %struct.LmlVec3f { float f0xFF000000, float 0.0, float 0.0 }, %struct.LmlVec3f { float f0x7F000000, float f0x00400000, float 0.0 } })
  %line = call float @lml_bounds3_surface_area(%struct.LmlBounds3f { %struct.LmlVec3f { float f0xFF000000, float 0.0, float 0.0 }, %struct.LmlVec3f { float f0x7F000000, float 0.0, float 0.0 } })
  %tiny = call float @lml_bounds3_surface_area(%struct.LmlBounds3f { %struct.LmlVec3f { float 0.0, float 0.0, float 0.0 }, %struct.LmlVec3f { float f0x00000001, float 0.5, float 0.0 } })
  %axis_ok = icmp eq i32 %axis, 0
  %area_ok = fcmp oeq float %area, 4.0
  %line_ok = fcmp oeq float %line, 0.0
  %tiny_ok = fcmp oeq float %tiny, f0x00000001
  %c0 = and i1 %axis_ok, %area_ok
  %c1 = and i1 %line_ok, %tiny_ok
  %bounds = and i1 %c0, %c1
  %test_area = zext i1 %bounds to i32
  call void @lml_test_record(ptr @tag_area, i32 %test_area)
  %cross = call %struct.LmlVec3f @lml_vec3_cross_compensated(%struct.LmlVec3f { float f0x7F7FFFFF, float f0x7F7FFFFF, float 0.0 }, %struct.LmlVec3f { float 2.0, float 2.0, float 0.0 })
  %cx = extractvalue %struct.LmlVec3f %cross, 2
  %cross_ok = fcmp oeq float %cx, 0.0
  %small = call float @lml_sum_of_products_compensated(float f0x00000001, float 0.5, float f0x00000001, float 0.5)
  %small_ok = fcmp oeq float %small, f0x00000001
  %combined = and i1 %cross_ok, %small_ok
  %test_cross = zext i1 %combined to i32
  call void @lml_test_record(ptr @tag_cross, i32 %test_cross)
  ret void
}

; File filtering consumes every record but stages only triangles and quads.
declare i32 @lml_ply_read_file_with_flags(ptr, ptr, i32)
declare i32 @lml_ply_triquad_read_file_with_flags(ptr, ptr, i32)
declare i32 @lml_fs_write_file_direct_status(ptr, ptr, i64)
declare i1 @llvm.vector.reduce.and.v9i1(<9 x i1>)

; Both files interleave unsupported faces before, between and after a
; quad (ID 42) and a triangle (ID 17). Discarded indices can be out of
; range. The binary file places faces before vertices and IDs last.
@filter_ascii = private constant [293 x i8] c"ply\0Aformat ascii 1.0\0Aelement vertex 4\0Aproperty uchar x\0Aproperty uchar y\0Aproperty uchar z\0Aelement face 5\0Aproperty int face_indices\0Aproperty list uchar int vertex_indices\0Aproperty uchar red\0Aend_header\0A0 0 0\0A3 0 0\0A3 3 0\0A0 3 0\0A13 5 -1 19 20 21 22 0\0A42 4 0 1 2 3 1\0A14 0 2\0A17 3 2 3 1 3\0A15 2 18 22 4\0A"
@filter_le = private constant [272 x i8] c"ply\0Aformat binary_little_endian 1.0\0Aelement face 5\0Aproperty list uchar short vertex_indices\0Aproperty int face_indices\0Aelement vertex 4\0Aproperty uchar x\0Aproperty uchar y\0Aproperty uchar z\0Aend_header\0A\01\08\00\0D\00\00\00\04\00\00\01\00\02\00\03\00*\00\00\00\06\09\00\0A\00\0B\00\0C\00\0D\00\0E\00\0E\00\00\00\03\02\00\03\00\01\00\11\00\00\00\05\02\00\01\00\00\00\FF\FF\FE\FF\0F\00\00\00\00\00\00\03\00\00\03\03\00\00\03\00"
@filter_be = private constant [204 x i8] c"ply\0Aformat binary_big_endian 1.0\0Aelement vertex 5\0Aproperty uchar x\0Aproperty uchar y\0Aproperty uchar z\0Aelement face 1\0Aproperty list ushort int vertex_indices\0Aend_header\0A\00\00\00\03\00\00\03\03\00\02\01\00\00\03\00\00\05\00\00\00\00\00\00\00\01\00\00\00\02\00\00\00\03\00\00\00\04"
@filter_bad = private constant [200 x i8] c"ply\0Aformat ascii 1.0\0Aelement vertex 4\0Aproperty uchar x\0Aproperty uchar y\0Aproperty uchar z\0Aelement face 2\0Aproperty list uchar int vertex_indices\0Aend_header\0A0 0 0\0A3 0 0\0A3 3 0\0A0 3 0\0A3 0 1 2\0A5 3 1 0 2 1.5\0A"
@filter_points = private constant [124 x i8] c"ply\0Aformat ascii 1.0\0Aelement vertex 4\0Aproperty uchar x\0Aproperty uchar y\0Aproperty uchar z\0Aend_header\0A0 0 0\0A3 0 0\0A3 3 0\0A0 3 0\0A"

; A failed read preserves the count sentinel and every other field.
; Releasing either output must leave its entire descriptor clear.
define internal i1 @ply_empty_fields(ptr captures(none) %mesh, i64 %words, i64 %first) nounwind memory(argmem: read) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %advance ]
  %expected = phi i64 [ %first, %entry ], [ 0, %advance ]
  %p = getelementptr i64, ptr %mesh, i64 %i
  %value = load i64, ptr %p, align 8
  %match = icmp eq i64 %value, %expected
  br i1 %match, label %advance, label %fail
advance:
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %words
  br i1 %more, label %loop, label %done
done:
  ret i1 true
fail:
  ret i1 false
}

; Accepted fixtures produce three triangles in the triangle-only
; layout. The mixed reader either clips a pentagon or retains a quad.
define internal i32 @ply_file_case(ptr %path, ptr %data, i64 %len, i32 %flags, i1 %accept, i1 %pentagon) nounwind {
entry:
  %tri = alloca %struct.LmlPlyMesh, align 8
  %tq = alloca %struct.LmlPlyTriQuadMesh, align 8
  store %struct.LmlPlyMesh zeroinitializer, ptr %tri, align 8
  store %struct.LmlPlyTriQuadMesh zeroinitializer, ptr %tq, align 8
  store i64 123, ptr %tri, align 8
  store i64 123, ptr %tq, align 8
  %w = call i32 @lml_fs_write_file_direct_status(ptr %path, ptr %data, i64 %len)
  %written = icmp eq i32 %w, 0
  br i1 %written, label %read, label %cleanup
read:
  %t = call i32 @lml_ply_read_file_with_flags(ptr %path, ptr %tri, i32 %flags)
  %q = call i32 @lml_ply_triquad_read_file_with_flags(ptr %path, ptr %tq, i32 %flags)
  %want = zext i1 %accept to i32
  %t_ok = icmp eq i32 %t, %want
  %q_ok = icmp eq i32 %q, %want
  %status = and i1 %t_ok, %q_ok
  br i1 %status, label %verify, label %cleanup
verify:
  br i1 %accept, label %shape, label %unchanged
unchanged:
  %same_t = call i1 @ply_empty_fields(ptr %tri, i64 5, i64 123)
  %same_q = call i1 @ply_empty_fields(ptr %tq, i64 10, i64 123)
  %same = and i1 %same_t, %same_q
  br label %cleanup
shape:
  %a = load %struct.LmlPlyMesh, ptr %tri, align 8
  %b = load %struct.LmlPlyTriQuadMesh, ptr %tq, align 8
  %nt = extractvalue %struct.LmlPlyMesh %a, 1
  %ti = extractvalue %struct.LmlPlyMesh %a, 5
  %ni = extractvalue %struct.LmlPlyTriQuadMesh %b, 5
  %mi = extractvalue %struct.LmlPlyTriQuadMesh %b, 7
  %three = icmp eq i32 %nt, 3
  %has_ti = icmp ne ptr %ti, null
  %has_mi = icmp ne ptr %mi, null
  %arrays = and i1 %has_ti, %has_mi
  %ready = and i1 %three, %arrays
  br i1 %ready, label %faces, label %cleanup
faces:
  br i1 %pentagon, label %clipped, label %mixed_faces
clipped:
  %nine = icmp eq i32 %ni, 9
  br label %cleanup
mixed_faces:
  %tagged = call i1 @check_mixed(ptr %tq)
  br i1 %tagged, label %indices, label %cleanup
indices:
  %plain = load <9 x i32>, ptr %ti, align 4
  %mixed = load <3 x i32>, ptr %mi, align 4
  %plain_eq = icmp eq <9 x i32> %plain, <i32 0, i32 1, i32 2, i32 0, i32 2, i32 3, i32 2, i32 3, i32 1>
  %mixed_eq = icmp eq <3 x i32> %mixed, <i32 2, i32 3, i32 1>
  %plain_ok = call i1 @llvm.vector.reduce.and.v9i1(<9 x i1> %plain_eq)
  %mixed_ok = call i1 @llvm.vector.reduce.and.v3i1(<3 x i1> %mixed_eq)
  %ordered = and i1 %plain_ok, %mixed_ok
  br label %cleanup
cleanup:
  %valid = phi i1 [ false, %entry ], [ false, %read ], [ %same, %unchanged ], [ false, %shape ], [ %nine, %clipped ], [ false, %mixed_faces ], [ %ordered, %indices ]
  call void @lml_ply_free(ptr %tri)
  call void @lml_ply_triquad_free(ptr %tq)
  %empty_t = call i1 @ply_empty_fields(ptr %tri, i64 5, i64 0)
  %empty_q = call i1 @ply_empty_fields(ptr %tq, i64 10, i64 0)
  %empty = and i1 %empty_t, %empty_q
  %ok = and i1 %valid, %empty
  %pass = zext i1 %ok to i32
  %removed = call i32 @lml_fs_remove(ptr %path)
  %result = and i32 %pass, %removed
  ret i32 %result
}

@t_filter_defaults = private constant [32 x i8] c"ply/file flags polygon defaults\00"
@t_filter_ascii = private constant [37 x i8] c"ply/file flags ASCII filter and tags\00"
@t_filter_binary = private constant [38 x i8] c"ply/file flags binary filter and tags\00"
@t_filter_empty = private constant [39 x i8] c"ply/file flags requires retained faces\00"
@t_filter_invalid = private constant [29 x i8] c"ply/file flags invalid flags\00"
@t_filter_broken = private constant [46 x i8] c"ply/file flags truncated or malformed records\00"

define internal void @test_ply_file_flags(ptr %path) nounwind {
entry:
  %defaults0 = call i32 @ply_file_case(ptr %path, ptr @concave, i64 196, i32 0, i1 true, i1 true)
  %defaults1 = call i32 @ply_file_case(ptr %path, ptr @filter_be, i64 204, i32 0, i1 true, i1 true)
  %defaults1_ok = and i32 %defaults0, %defaults1
  call void @lml_test_record(ptr @t_filter_defaults, i32 %defaults1_ok)
  %ascii0 = call i32 @ply_file_case(ptr %path, ptr @filter_ascii, i64 293, i32 1, i1 true, i1 false)
  call void @lml_test_record(ptr @t_filter_ascii, i32 %ascii0)
  %binary0 = call i32 @ply_file_case(ptr %path, ptr @filter_le, i64 272, i32 1, i1 true, i1 false)
  call void @lml_test_record(ptr @t_filter_binary, i32 %binary0)
  %empty0 = call i32 @ply_file_case(ptr %path, ptr @concave, i64 196, i32 1, i1 false, i1 false)
  %empty1 = call i32 @ply_file_case(ptr %path, ptr @filter_be, i64 204, i32 1, i1 false, i1 false)
  %empty1_ok = and i32 %empty0, %empty1
  %empty2 = call i32 @ply_file_case(ptr %path, ptr @filter_points, i64 124, i32 1, i1 false, i1 false)
  %empty2_ok = and i32 %empty1_ok, %empty2
  call void @lml_test_record(ptr @t_filter_empty, i32 %empty2_ok)
  %invalid0 = call i32 @ply_file_case(ptr %path, ptr @mixed, i64 228, i32 2, i1 false, i1 false)
  %invalid1 = call i32 @ply_file_case(ptr %path, ptr @mixed, i64 228, i32 -1, i1 false, i1 false)
  %invalid1_ok = and i32 %invalid0, %invalid1
  call void @lml_test_record(ptr @t_filter_invalid, i32 %invalid1_ok)
  %broken0 = call i32 @ply_file_case(ptr %path, ptr @filter_ascii, i64 290, i32 1, i1 false, i1 false)
  %broken1 = call i32 @ply_file_case(ptr %path, ptr @filter_le, i64 255, i32 1, i1 false, i1 false)
  %broken1_ok = and i32 %broken0, %broken1
  %broken2 = call i32 @ply_file_case(ptr %path, ptr @filter_le, i64 259, i32 1, i1 false, i1 false)
  %broken2_ok = and i32 %broken1_ok, %broken2
  %broken3 = call i32 @ply_file_case(ptr %path, ptr @filter_bad, i64 200, i32 1, i1 false, i1 false)
  %broken3_ok = and i32 %broken2_ok, %broken3
  call void @lml_test_record(ptr @t_filter_broken, i32 %broken3_ok)
  call void @test_ply_long_comment()
  ret void
}

@t_ply_long_comment = private constant [37 x i8] c"ply/long comment and obj_info tokens\00"
@ply_long_comment = private constant [407 x i8] c"ply\0Aformat ascii 1.0\0Acomment https://example.com/datasets/meshes/2026/very-long-single-token-url-exceeding-sixty-three-bytes-easily/model.ply\0Aobj_info provenance_token_without_spaces_012345678901234567890123456789012345678901234567890123456789_end\0Aelement vertex 3\0Aproperty float x\0Aproperty float y\0Aproperty float z\0Aelement face 1\0Aproperty list uchar int vertex_indices\0Aend_header\0A0 0 0\0A1 0 0\0A0 1 0\0A3 0 1 2\0A"
@ply_nul_comment = private constant [196 x i8] c"ply\0Aformat ascii 1.0\0Acomment bad\00nul\0Aelement vertex 3\0Aproperty float x\0Aproperty float y\0Aproperty float z\0Aelement face 1\0Aproperty list uchar int vertex_indices\0Aend_header\0A0 0 0\0A1 0 0\0A0 1 0\0A3 0 1 2\0A"

define internal void @test_ply_long_comment() nounwind {
entry:
  %mesh = alloca %struct.LmlPlyMesh, align 8
  %bad = alloca %struct.LmlPlyMesh, align 8
  store %struct.LmlPlyMesh zeroinitializer, ptr %mesh, align 8
  store %struct.LmlPlyMesh zeroinitializer, ptr %bad, align 8
  %ok_long = call i32 @lml_ply_read_buf(ptr @ply_long_comment, i64 407, ptr %mesh)
  %nv_p = getelementptr %struct.LmlPlyMesh, ptr %mesh, i64 0, i32 0
  %nt_p = getelementptr %struct.LmlPlyMesh, ptr %mesh, i64 0, i32 1
  %nv = load i32, ptr %nv_p, align 4
  %nt = load i32, ptr %nt_p, align 4
  call void @lml_ply_free(ptr %mesh)
  %ok_nul = call i32 @lml_ply_read_buf(ptr @ply_nul_comment, i64 196, ptr %bad)
  call void @lml_ply_free(ptr %bad)
  %c0 = icmp eq i32 %ok_long, 1
  %c1 = icmp eq i32 %nv, 3
  %c2 = icmp eq i32 %nt, 1
  %c3 = icmp eq i32 %ok_nul, 0
  %a0 = and i1 %c0, %c1
  %a1 = and i1 %c2, %c3
  %pass = and i1 %a0, %a1
  %rc = zext i1 %pass to i32
  call void @lml_test_record(ptr @t_ply_long_comment, i32 %rc)
  ret void
}

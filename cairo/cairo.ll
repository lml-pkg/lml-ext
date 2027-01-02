; lml-ext/cairo -- Linux Cairo RGB24 HiDPI backing surface (paired with lml-ext/gfx
; software SDF canvas) and PangoCairo UTF-8 / UTF-16 text measurement & rendering.

%struct.LmlCanvas = type { ptr, i32, i32, i32, i32, i32, i32, i32 }
; 0: cairo_surface_t*, 1: cairo_t*, 2: w (px), 3: h (px), 4: dpi (96..384; <=4 treated as integer scale)
%struct.LmlCairoSurface = type { ptr, ptr, i32, i32, i32 }

; lml/core & lml-ext/gfx imports
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1)
declare void @lml_free(ptr)
declare i32 @lml_iclamp(i32, i32, i32)
declare i32 @lml_wstr_len(ptr)
declare i32 @lml_utf16_to_utf8_buf(ptr, i32, ptr, i32)
declare ptr @lml_utf16_to_utf8_alloc(ptr, ptr)
declare void @lml_canvas_init(ptr, ptr, i32, i32, i32)

; Cairo imports
declare ptr @cairo_image_surface_create(i32, i32, i32)
declare ptr @cairo_image_surface_get_data(ptr)
declare i32 @cairo_image_surface_get_stride(ptr)
declare i32 @cairo_surface_status(ptr)
declare void @cairo_surface_flush(ptr)
declare void @cairo_surface_mark_dirty(ptr)
declare void @cairo_surface_destroy(ptr)
declare ptr @cairo_create(ptr)
declare i32 @cairo_status(ptr)
declare ptr @cairo_get_target(ptr)
declare void @cairo_destroy(ptr)
declare void @cairo_save(ptr)
declare void @cairo_restore(ptr)
declare void @cairo_translate(ptr, double, double)
declare void @cairo_scale(ptr, double, double)
declare void @cairo_set_source_rgb(ptr, double, double, double)
declare void @cairo_set_source_surface(ptr, ptr, double, double)
declare void @cairo_set_operator(ptr, i32)
declare void @cairo_paint(ptr)
declare void @cairo_rectangle(ptr, double, double, double, double)
declare void @cairo_clip(ptr)
declare void @cairo_new_sub_path(ptr)
declare void @cairo_new_path(ptr)
declare ptr @cairo_copy_path(ptr)
declare void @cairo_append_path(ptr, ptr)
declare void @cairo_path_destroy(ptr)
declare void @cairo_close_path(ptr)
declare void @cairo_arc(ptr, double, double, double, double, double)
declare void @cairo_move_to(ptr, double, double)
declare void @cairo_set_line_width(ptr, double)
declare void @cairo_stroke(ptr)

; Pango / PangoCairo / GObject imports
declare ptr @pango_cairo_create_layout(ptr)
declare void @pango_cairo_show_layout(ptr, ptr)
declare ptr @pango_font_description_new()
declare void @pango_font_description_free(ptr)
declare void @pango_font_description_set_family(ptr, ptr)
declare void @pango_font_description_set_weight(ptr, i32)
declare void @pango_font_description_set_absolute_size(ptr, double)
declare void @pango_layout_set_font_description(ptr, ptr)
declare void @pango_layout_set_text(ptr, ptr, i32)
declare void @pango_layout_set_width(ptr, i32)
declare void @pango_layout_set_height(ptr, i32)
declare void @pango_layout_set_auto_dir(ptr, i32)
declare void @pango_layout_set_wrap(ptr, i32)
declare void @pango_layout_set_alignment(ptr, i32)
declare void @pango_layout_set_ellipsize(ptr, i32)
declare void @pango_layout_get_pixel_size(ptr, ptr, ptr)
declare void @g_object_unref(ptr)

@s_cairo_def_font = private unnamed_addr constant [5 x i8] c"Sans\00", align 1

; Shared 1x1 off-paint measurement surface
@g_cairo_meas_surf = internal global ptr null, align 8
@g_cairo_meas_cr = internal global ptr null, align 8

; ============================================================================
; Backing Surface Lifecycle & HiDPI Blit
; ============================================================================

define internal ptr @ensure_meas_cr() nounwind {
entry:
  %c = load ptr, ptr @g_cairo_meas_cr, align 8
  %ok = icmp ne ptr %c, null
  br i1 %ok, label %ret_c, label %mk
mk:
  %s = call ptr @cairo_image_surface_create(i32 1, i32 1, i32 1) ; CAIRO_FORMAT_RGB24 = 1
  %hs = icmp ne ptr %s, null
  br i1 %hs, label %chk_s, label %ret_null
chk_s:
  %sst = call i32 @cairo_surface_status(ptr %s)
  %s_ok = icmp eq i32 %sst, 0
  br i1 %s_ok, label %mk_cr, label %fail_s
mk_cr:
  %nc = call ptr @cairo_create(ptr %s)
  %hnc = icmp ne ptr %nc, null
  br i1 %hnc, label %chk_cr, label %fail_s
chk_cr:
  %cst = call i32 @cairo_status(ptr %nc)
  %c_ok = icmp eq i32 %cst, 0
  br i1 %c_ok, label %save, label %fail_c
save:
  store ptr %s, ptr @g_cairo_meas_surf, align 8
  store ptr %nc, ptr @g_cairo_meas_cr, align 8
  ret ptr %nc
fail_c:
  call void @cairo_destroy(ptr %nc)
  br label %fail_s
fail_s:
  call void @cairo_surface_destroy(ptr %s)
  br label %ret_null
ret_null:
  ret ptr null
ret_c:
  ret ptr %c
}

; API: Initialize fresh surface state. Pair with cairo_surface_destroy after the last use.
define dso_local void @lml_cairo_surface_init(ptr captures(none) %cs) nounwind {
entry:
  %p0 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 0
  %p1 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 1
  %p2 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 2
  %p3 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 3
  %p4 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 4
  store ptr null, ptr %p0, align 8
  store ptr null, ptr %p1, align 8
  store i32 0, ptr %p2, align 4
  store i32 0, ptr %p3, align 4
  store i32 96, ptr %p4, align 4
  ret void
}

; API: Release owned surface resources after drawing. Previously borrowed contexts and canvases become invalid.
define dso_local void @lml_cairo_surface_destroy(ptr %cs) nounwind {
entry:
  %ok = icmp ne ptr %cs, null
  br i1 %ok, label %chk_cr, label %done
chk_cr:
  %p0 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 0
  %p1 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 1
  %p2 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 2
  %p3 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 3
  %p4 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 4
  %c = load ptr, ptr %p1, align 8
  %hc = icmp ne ptr %c, null
  br i1 %hc, label %del_c, label %chk_s
del_c:
  call void @cairo_destroy(ptr %c)
  store ptr null, ptr %p1, align 8
  br label %chk_s
chk_s:
  %s = load ptr, ptr %p0, align 8
  %hs = icmp ne ptr %s, null
  br i1 %hs, label %del_s, label %zero_sz
del_s:
  call void @cairo_surface_destroy(ptr %s)
  store ptr null, ptr %p0, align 8
  br label %zero_sz
zero_sz:
  store i32 0, ptr %p2, align 4
  store i32 0, ptr %p3, align 4
  store i32 96, ptr %p4, align 4
  br label %done
done:
  ret void
}

; API: Release shared drawing resources only after all rendering has stopped. Do not race active drawing or measurement.
define dso_local void @lml_cairo_shutdown() nounwind {
entry:
  %mc = load ptr, ptr @g_cairo_meas_cr, align 8
  %hmc = icmp ne ptr %mc, null
  br i1 %hmc, label %del_mc, label %chk_ms
del_mc:
  call void @cairo_destroy(ptr %mc)
  store ptr null, ptr @g_cairo_meas_cr, align 8
  br label %chk_ms
chk_ms:
  %ms = load ptr, ptr @g_cairo_meas_surf, align 8
  %hms = icmp ne ptr %ms, null
  br i1 %hms, label %del_ms, label %done
del_ms:
  call void @cairo_surface_destroy(ptr %ms)
  store ptr null, ptr @g_cairo_meas_surf, align 8
  br label %done
done:
  ret void
}

; API: Prepare width and height in pixels at the requested DPI. Borrow the returned context and canvas only while the backing surface remains live.
define dso_local ptr @lml_cairo_surface_begin(ptr %cs, i32 %w, i32 %h, i32 %dpi, ptr %out_canvas) nounwind {
entry:
  %ok0 = icmp ne ptr %cs, null
  %ok1 = icmp sgt i32 %w, 0
  %ok2 = icmp sgt i32 %h, 0
  %a1 = and i1 %ok0, %ok1
  %ok = and i1 %a1, %ok2
  br i1 %ok, label %chk_cur, label %fail_zero_cv
chk_cur:
  %p0 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 0
  %p1 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 1
  %p2 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 2
  %p3 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 3
  %p4 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 4
  %s0 = load ptr, ptr %p0, align 8
  %c0 = load ptr, ptr %p1, align 8
  %cw = load i32, ptr %p2, align 4
  %ch = load i32, ptr %p3, align 4
  %hs = icmp ne ptr %s0, null
  %hc = icmp ne ptr %c0, null
  %eqw = icmp eq i32 %cw, %w
  %eqh = icmp eq i32 %ch, %h
  %r0 = and i1 %hs, %hc
  %r1 = and i1 %r0, %eqw
  %reuse = and i1 %r1, %eqh
  br i1 %reuse, label %prep, label %recreate
recreate:
  call void @lml_cairo_surface_destroy(ptr %cs)
  %ns = call ptr @cairo_image_surface_create(i32 1, i32 %w, i32 %h) ; RGB24
  %ns_ok = icmp ne ptr %ns, null
  br i1 %ns_ok, label %chk_ns, label %fail_zero_cv
chk_ns:
  %ns_st = call i32 @cairo_surface_status(ptr %ns)
  %ns_good = icmp eq i32 %ns_st, 0
  br i1 %ns_good, label %mk_nc, label %fail_ns
mk_nc:
  %nc = call ptr @cairo_create(ptr %ns)
  %nc_ok = icmp ne ptr %nc, null
  br i1 %nc_ok, label %chk_nc, label %fail_ns
chk_nc:
  %nc_st = call i32 @cairo_status(ptr %nc)
  %nc_good = icmp eq i32 %nc_st, 0
  br i1 %nc_good, label %store_new, label %fail_nc
store_new:
  store ptr %ns, ptr %p0, align 8
  store ptr %nc, ptr %p1, align 8
  store i32 %w, ptr %p2, align 4
  store i32 %h, ptr %p3, align 4
  br label %prep
fail_nc:
  call void @cairo_destroy(ptr %nc)
  br label %fail_ns
fail_ns:
  call void @cairo_surface_destroy(ptr %ns)
  br label %fail_zero_cv
prep:
  %surf = load ptr, ptr %p0, align 8
  %cr = load ptr, ptr %p1, align 8
  %sst = call i32 @cairo_surface_status(ptr %surf)
  %cst = call i32 @cairo_status(ptr %cr)
  %s_good = icmp eq i32 %sst, 0
  %c_good = icmp eq i32 %cst, 0
  %sc_good = and i1 %s_good, %c_good
  br i1 %sc_good, label %get_px, label %fail_destroy
get_px:
  call void @cairo_surface_flush(ptr %surf)
  %px = call ptr @cairo_image_surface_get_data(ptr %surf)
  %sb = call i32 @cairo_image_surface_get_stride(ptr %surf)
  %px_ok = icmp ne ptr %px, null
  %sb_ok = icmp sgt i32 %sb, 0
  %data_ok = and i1 %px_ok, %sb_ok
  br i1 %data_ok, label %apply_dpi, label %fail_destroy
apply_dpi:
  ; Accept legacy integer scale 1..4 (converted to 96..384 DPI) or DPI in 96..384
  %leg_lo = icmp sge i32 %dpi, 1
  %leg_hi = icmp sle i32 %dpi, 4
  %is_leg = and i1 %leg_lo, %leg_hi
  %leg_dpi = mul i32 %dpi, 96
  %dpi_norm = select i1 %is_leg, i32 %leg_dpi, i32 %dpi
  %d_cl = call i32 @lml_iclamp(i32 %dpi_norm, i32 96, i32 384)
  store i32 %d_cl, ptr %p4, align 4
  %sp = ashr i32 %sb, 2
  %has_cv = icmp ne ptr %out_canvas, null
  br i1 %has_cv, label %init_cv, label %ret_cr
init_cv:
  call void @lml_canvas_init(ptr %out_canvas, ptr %px, i32 %w, i32 %h, i32 %sp)
  br label %ret_cr
ret_cr:
  ret ptr %cr
fail_destroy:
  call void @lml_cairo_surface_destroy(ptr %cs)
  br label %fail_zero_cv
fail_zero_cv:
  %has_cv_f = icmp ne ptr %out_canvas, null
  br i1 %has_cv_f, label %zero_cv, label %ret_null
zero_cv:
  call void @llvm.memset.p0.i8.i64(ptr %out_canvas, i8 0, i64 40, i1 false)
  br label %ret_null
ret_null:
  ret ptr null
}

; Converts stored dpi (96..384) or legacy integer scale (1..4) to inverse scale (1.0 / scale).
define internal double @surface_inv_scale(i32 %v) nounwind memory(none) {
entry:
  %is_dpi = icmp sgt i32 %v, 4
  br i1 %is_dpi, label %from_dpi, label %from_scale
from_dpi:
  %dd = sitofp i32 %v to double
  %inv_d = fdiv double 9.600000e+01, %dd
  ret double %inv_d
from_scale:
  %sc = call i32 @lml_iclamp(i32 %v, i32 1, i32 4)
  %sd = sitofp i32 %sc to double
  %inv_s = fdiv double 1.0, %sd
  ret double %inv_s
}

; API: Copy the current surface to the borrowed destination Cairo context, without transferring its ownership.
define dso_local void @lml_cairo_surface_blit(ptr %cs, ptr %dst_cr) nounwind {
entry:
  %ok0 = icmp ne ptr %cs, null
  %ok1 = icmp ne ptr %dst_cr, null
  %ok = and i1 %ok0, %ok1
  br i1 %ok, label %chk_s, label %done
chk_s:
  %p0 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 0
  %p4 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 4
  %surf = load ptr, ptr %p0, align 8
  %hs = icmp ne ptr %surf, null
  br i1 %hs, label %blit, label %done
blit:
  call void @cairo_surface_mark_dirty(ptr %surf)
  %sf = load i32, ptr %p4, align 4
  %inv = call double @surface_inv_scale(i32 %sf)
  call void @cairo_save(ptr %dst_cr)
  call void @cairo_scale(ptr %dst_cr, double %inv, double %inv)
  call void @cairo_set_source_surface(ptr %dst_cr, ptr %surf, double 0.0, double 0.0)
  call void @cairo_paint(ptr %dst_cr)
  call void @cairo_restore(ptr %dst_cr)
  br label %done
done:
  ret void
}

define internal void @stroke_rrect_border(ptr %dst_cr, double %dx, double %dy, double %wd, double %hd, double %rad, i32 %border_rgb) nounwind {
entry:
  %bad_w = fcmp ule double %wd, 1.0
  %bad_h = fcmp ule double %hd, 1.0
  %bad = or i1 %bad_w, %bad_h
  br i1 %bad, label %done, label %setup
setup:
  call void @cairo_save(ptr %dst_cr)
  call void @cairo_translate(ptr %dst_cr, double %dx, double %dy)
  %r8 = lshr i32 %border_rgb, 16
  %rv = and i32 %r8, 255
  %g8 = lshr i32 %border_rgb, 8
  %gv = and i32 %g8, 255
  %bv = and i32 %border_rgb, 255
  %rd0 = sitofp i32 %rv to double
  %gd0 = sitofp i32 %gv to double
  %bd0 = sitofp i32 %bv to double
  %rd = fdiv double %rd0, 2.550000e+02
  %gd = fdiv double %gd0, 2.550000e+02
  %bd = fdiv double %bd0, 2.550000e+02
  call void @cairo_set_source_rgb(ptr %dst_cr, double %rd, double %gd, double %bd)
  call void @cairo_set_line_width(ptr %dst_cr, double 1.0)
  %is_rect = fcmp ule double %rad, 5.000000e-01
  br i1 %is_rect, label %do_rect, label %do_rrect
do_rect:
  %rw = fsub double %wd, 1.0
  %rh = fsub double %hd, 1.0
  call void @cairo_rectangle(ptr %dst_cr, double 5.000000e-01, double 5.000000e-01, double %rw, double %rh)
  br label %do_stroke
do_rrect:
  %hw = fmul double %wd, 5.000000e-01
  %hh = fmul double %hd, 5.000000e-01
  %w_lt_h = fcmp olt double %hw, %hh
  %hmin = select i1 %w_lt_h, double %hw, double %hh
  %gt_m = fcmp ogt double %rad, %hmin
  %rad_c = select i1 %gt_m, double %hmin, double %rad
  %rb0 = fsub double %rad_c, 5.000000e-01
  %rb_neg = fcmp ule double %rb0, 0.0
  %rb = select i1 %rb_neg, double 0.0, double %rb0
  %x0 = fadd double 5.000000e-01, %rb
  %y0 = fadd double 5.000000e-01, %rb
  %x1 = fsub double %wd, %x0
  %y1 = fsub double %hd, %y0
  call void @cairo_new_sub_path(ptr %dst_cr)
  call void @cairo_arc(ptr %dst_cr, double %x1, double %y0, double %rb, double f0xBFF921FB54442D18, double 0.0)
  call void @cairo_arc(ptr %dst_cr, double %x1, double %y1, double %rb, double 0.0, double f0x3FF921FB54442D18)
  call void @cairo_arc(ptr %dst_cr, double %x0, double %y1, double %rb, double f0x3FF921FB54442D18, double f0x400921FB54442D18)
  call void @cairo_arc(ptr %dst_cr, double %x0, double %y0, double %rb, double f0x400921FB54442D18, double f0x4012D97C7F3321D2)
  call void @cairo_close_path(ptr %dst_cr)
  br label %do_stroke
do_stroke:
  call void @cairo_stroke(ptr %dst_cr)
  call void @cairo_restore(ptr %dst_cr)
  br label %done
done:
  ret void
}

; cairo_save does not include the current path. Restore it in the same
; coordinate system after clipping or drawing, including the current point.
define internal ptr @begin_path(ptr %cr) nounwind {
entry:
  %path = call ptr @cairo_copy_path(ptr %cr)
  call void @cairo_new_path(ptr %cr)
  ret ptr %path
}

define internal void @end_path(ptr %cr, ptr %path) nounwind {
entry:
  call void @cairo_new_path(ptr %cr)
  call void @cairo_append_path(ptr %cr, ptr %path)
  call void @cairo_path_destroy(ptr %path)
  ret void
}

; API: Copy to an explicit pixel origin with rounded clipping. Set has_border to request a packed RGB outline.
define dso_local void @lml_cairo_surface_blit_rounded_at(ptr %cs, ptr %dst_cr, double %dx, double %dy, i32 %w, i32 %h, double %rad, i32 %has_border, i32 %border_rgb) nounwind {
entry:
  call void @blit_rounded(ptr %cs, ptr %dst_cr, double %dx, double %dy, i32 %w, i32 %h, double %rad, i32 %has_border, i32 %border_rgb, i1 false)
  ret void
}

define internal void @blit_rounded(ptr %cs, ptr %dst_cr, double %dx, double %dy, i32 %w, i32 %h, double %rad, i32 %has_border, i32 %border_rgb, i1 %clear) nounwind {
entry:
  %ok0 = icmp ne ptr %cs, null
  %ok1 = icmp ne ptr %dst_cr, null
  %ok2 = icmp sgt i32 %w, 0
  %ok3 = icmp sgt i32 %h, 0
  %a0 = and i1 %ok0, %ok1
  %a1 = and i1 %ok2, %ok3
  %ok = and i1 %a0, %a1
  br i1 %ok, label %chk_s, label %done
chk_s:
  %p0 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 0
  %p4 = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 4
  %surf = load ptr, ptr %p0, align 8
  %hs = icmp ne ptr %surf, null
  %wp = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 2
  %hp = getelementptr %struct.LmlCairoSurface, ptr %cs, i64 0, i32 3
  %sw = load i32, ptr %wp, align 4
  %sh = load i32, ptr %hp, align 4
  %positive_w = icmp sgt i32 %sw, 0
  %positive_h = icmp sgt i32 %sh, 0
  %nonempty = and i1 %positive_w, %positive_h
  %source_ok = and i1 %hs, %nonempty
  br i1 %source_ok, label %check_status, label %done
check_status:
  call void @cairo_surface_mark_dirty(ptr %surf)
  %status = call i32 @cairo_surface_status(ptr %surf)
  %valid = icmp eq i32 %status, 0
  br i1 %valid, label %prepare, label %done
prepare:
  %path = call ptr @begin_path(ptr %dst_cr)
  br i1 %clear, label %do_clear, label %draw
do_clear:
  call void @cairo_save(ptr %dst_cr)
  call void @cairo_set_operator(ptr %dst_cr, i32 0) ; CAIRO_OPERATOR_CLEAR
  call void @cairo_paint(ptr %dst_cr)
  call void @cairo_restore(ptr %dst_cr)
  br label %draw
draw:
  %sf = load i32, ptr %p4, align 4
  %inv = call double @surface_inv_scale(i32 %sf)
  %wd = sitofp i32 %w to double
  %hd = sitofp i32 %h to double

  call void @cairo_save(ptr %dst_cr)
  call void @cairo_translate(ptr %dst_cr, double %dx, double %dy)
  %clip_rect = fcmp ule double %rad, 0.0
  br i1 %clip_rect, label %clip_box, label %clip_arc
clip_box:
  call void @cairo_rectangle(ptr %dst_cr, double 0.0, double 0.0, double %wd, double %hd)
  br label %do_clip
clip_arc:
  %chw = fmul double %wd, 5.000000e-01
  %chh = fmul double %hd, 5.000000e-01
  %cw_lt = fcmp olt double %chw, %chh
  %chmin = select i1 %cw_lt, double %chw, double %chh
  %cgt = fcmp ogt double %rad, %chmin
  %crad = select i1 %cgt, double %chmin, double %rad
  %xr = fsub double %wd, %crad
  %yb = fsub double %hd, %crad
  call void @cairo_arc(ptr %dst_cr, double %xr, double %crad, double %crad, double f0xBFF921FB54442D18, double 0.0)
  call void @cairo_arc(ptr %dst_cr, double %xr, double %yb, double %crad, double 0.0, double f0x3FF921FB54442D18)
  call void @cairo_arc(ptr %dst_cr, double %crad, double %yb, double %crad, double f0x3FF921FB54442D18, double f0x400921FB54442D18)
  call void @cairo_arc(ptr %dst_cr, double %crad, double %crad, double %crad, double f0x400921FB54442D18, double f0x4012D97C7F3321D2)
  call void @cairo_close_path(ptr %dst_cr)
  br label %do_clip
do_clip:
  call void @cairo_clip(ptr %dst_cr)
  call void @cairo_scale(ptr %dst_cr, double %inv, double %inv)
  call void @cairo_set_source_surface(ptr %dst_cr, ptr %surf, double 0.0, double 0.0)
  call void @cairo_paint(ptr %dst_cr)
  call void @cairo_restore(ptr %dst_cr)

  %hb = icmp ne i32 %has_border, 0
  br i1 %hb, label %draw_bdr, label %restore_path
draw_bdr:
  call void @stroke_rrect_border(ptr %dst_cr, double %dx, double %dy, double %wd, double %hd, double %rad, i32 %border_rgb)
  br label %restore_path
restore_path:
  call void @end_path(ptr %dst_cr, ptr %path)
  br label %done
done:
  ret void
}

; API: Copy with rounded clipping at the default origin, using width, height and radius in pixels.
define dso_local void @lml_cairo_surface_blit_rounded(ptr %cs, ptr %dst_cr, i32 %w, i32 %h, double %rad, i32 %border_rgb) nounwind {
entry:
  call void @blit_rounded(ptr %cs, ptr %dst_cr, double 0.0, double 0.0, i32 %w, i32 %h, double %rad, i32 1, i32 %border_rgb, i1 true)
  ret void
}

; API: Save drawing state and apply the rectangular clip. Pair with cairo_clip_pop on the same context.
define dso_local void @lml_cairo_clip_push(ptr %cr, i32 %l, i32 %t, i32 %r, i32 %b) nounwind {
entry:
  %ok = icmp ne ptr %cr, null
  br i1 %ok, label %go, label %done
go:
  call void @cairo_save(ptr %cr)
  %path = call ptr @begin_path(ptr %cr)
  %x_ok = icmp sgt i32 %r, %l
  %y_ok = icmp sgt i32 %b, %t
  %valid = and i1 %x_ok, %y_ok
  br i1 %valid, label %rect, label %empty
empty:
  call void @cairo_rectangle(ptr %cr, double 0.0, double 0.0, double 0.0, double 0.0)
  br label %clip
rect:
  %l64 = sext i32 %l to i64
  %t64 = sext i32 %t to i64
  %r64 = sext i32 %r to i64
  %b64 = sext i32 %b to i64
  %wi = sub i64 %r64, %l64
  %hi = sub i64 %b64, %t64
  %ld = sitofp i32 %l to double
  %td = sitofp i32 %t to double
  %wd = sitofp i64 %wi to double
  %hd = sitofp i64 %hi to double
  call void @cairo_rectangle(ptr %cr, double %ld, double %td, double %wd, double %hd)
  br label %clip
clip:
  call void @cairo_clip(ptr %cr)
  call void @end_path(ptr %cr, ptr %path)
  br label %done
done:
  ret void
}

; API: Restore the most recently pushed clip and drawing state. Only call after a matching push.
define dso_local void @lml_cairo_clip_pop(ptr %cr) nounwind {
entry:
  %ok = icmp ne ptr %cr, null
  br i1 %ok, label %go, label %done
go:
  call void @cairo_restore(ptr %cr)
  br label %done
done:
  ret void
}

; ============================================================================
; PangoCairo Text Measurement & Rendering (UTF-8 & UTF-16)
; ============================================================================

define internal ptr @make_font_desc(ptr %family_u8, double %px_size, i32 %weight) nounwind {
entry:
  %pango_sz = fmul double %px_size, 1024.0
  %positive = fcmp ogt double %px_size, 0.0
  %fits = fcmp ole double %pango_sz, 2147483647.0
  %valid = and i1 %positive, %fits
  br i1 %valid, label %create, label %invalid
invalid:
  ret ptr null
create:
  %fd = call ptr @pango_font_description_new()
  %has_f = icmp ne ptr %family_u8, null
  %fam = select i1 %has_f, ptr %family_u8, ptr @s_cairo_def_font
  call void @pango_font_description_set_family(ptr %fd, ptr %fam)
  %has_w = icmp sgt i32 %weight, 0
  %w = select i1 %has_w, i32 %weight, i32 400
  call void @pango_font_description_set_weight(ptr %fd, i32 %w)
  call void @pango_font_description_set_absolute_size(ptr %fd, double %pango_sz)
  ret ptr %fd
}

; API: Measure a UTF-8 byte span up to max_w pixels. Family is UTF-8. Supply separate width and height slots.
define dso_local void @lml_cairo_measure_text_u8(ptr %cr_in, ptr %family_u8, double %px_size, i32 %weight, ptr %u8, i32 %u8len, i32 %max_w, ptr %out_w, ptr %out_h) nounwind {
entry:
  %ok1 = icmp ne ptr %u8, null
  %ok2 = icmp sgt i32 %u8len, 0
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %prep, label %zero
zero:
  %has_ow = icmp ne ptr %out_w, null
  br i1 %has_ow, label %z_w, label %z_chk_h
z_w:
  store i32 0, ptr %out_w, align 4
  br label %z_chk_h
z_chk_h:
  %has_oh = icmp ne ptr %out_h, null
  br i1 %has_oh, label %z_h, label %z_ret
z_h:
  store i32 0, ptr %out_h, align 4
  br label %z_ret
z_ret:
  ret void
prep:
  %has_cr = icmp ne ptr %cr_in, null
  br i1 %has_cr, label %use_cr, label %get_mcr
get_mcr:
  %mcr = call ptr @ensure_meas_cr()
  br label %use_cr
use_cr:
  %cr = phi ptr [ %cr_in, %prep ], [ %mcr, %get_mcr ]
  %cr_ok = icmp ne ptr %cr, null
  br i1 %cr_ok, label %do_lay, label %zero
do_lay:
  %fd = call ptr @make_font_desc(ptr %family_u8, double %px_size, i32 %weight)
  %font_ok = icmp ne ptr %fd, null
  br i1 %font_ok, label %layout, label %zero
layout:
  %lay = call ptr @pango_cairo_create_layout(ptr %cr)
  call void @pango_layout_set_font_description(ptr %lay, ptr %fd)
  call void @pango_layout_set_text(ptr %lay, ptr %u8, i32 %u8len)
  %wrap = icmp sgt i32 %max_w, 0
  br i1 %wrap, label %set_wrap, label %meas
set_wrap:
  %mw_hi = icmp sgt i32 %max_w, 2097151
  %mw_cl = select i1 %mw_hi, i32 2097151, i32 %max_w
  %mw_p = mul i32 %mw_cl, 1024
  call void @pango_layout_set_width(ptr %lay, i32 %mw_p)
  call void @pango_layout_set_wrap(ptr %lay, i32 2) ; PANGO_WRAP_WORD_CHAR
  br label %meas
meas:
  call void @pango_layout_get_pixel_size(ptr %lay, ptr %out_w, ptr %out_h)
  call void @pango_font_description_free(ptr %fd)
  call void @g_object_unref(ptr %lay)
  ret void
}

; API: Measure terminated UTF-16 text up to max_w pixels. Family is UTF-8. Supply separate width and height slots.
define dso_local void @lml_cairo_measure_text_w(ptr %cr_in, ptr %family_u8, double %px_size, i32 %weight, ptr %wstr, i32 %max_w, ptr %out_w, ptr %out_h) nounwind {
entry:
  %u8_stk = alloca [2048 x i8], align 1
  %alloc_len = alloca i32, align 4
  %has = icmp ne ptr %wstr, null
  br i1 %has, label %conv, label %zero
zero:
  %has_ow = icmp ne ptr %out_w, null
  br i1 %has_ow, label %z_w, label %z_chk_h
z_w:
  store i32 0, ptr %out_w, align 4
  br label %z_chk_h
z_chk_h:
  %has_oh = icmp ne ptr %out_h, null
  br i1 %has_oh, label %z_h, label %z_ret
z_h:
  store i32 0, ptr %out_h, align 4
  br label %z_ret
z_ret:
  ret void
conv:
  %wlen = call i32 @lml_wstr_len(ptr %wstr)
  %pos = icmp sgt i32 %wlen, 0
  br i1 %pos, label %chk_stk, label %zero
chk_stk:
  ; Worst-case UTF-16 -> UTF-8 expansion is 3 bytes/unit: 682 * 3 = 2046 <= 2047
  %fit_stk = icmp sle i32 %wlen, 682
  br i1 %fit_stk, label %do_m_stk, label %do_m_heap
do_m_stk:
  %u8len = call i32 @lml_utf16_to_utf8_buf(ptr %wstr, i32 %wlen, ptr %u8_stk, i32 2048)
  call void @lml_cairo_measure_text_u8(ptr %cr_in, ptr %family_u8, double %px_size, i32 %weight, ptr %u8_stk, i32 %u8len, i32 %max_w, ptr %out_w, ptr %out_h)
  ret void
do_m_heap:
  store i32 0, ptr %alloc_len, align 4
  %u8_hp = call ptr @lml_utf16_to_utf8_alloc(ptr %wstr, ptr %alloc_len)
  %hp_ok = icmp ne ptr %u8_hp, null
  br i1 %hp_ok, label %do_m_heap_call, label %zero
do_m_heap_call:
  %hlen = load i32, ptr %alloc_len, align 4
  call void @lml_cairo_measure_text_u8(ptr %cr_in, ptr %family_u8, double %px_size, i32 %weight, ptr %u8_hp, i32 %hlen, i32 %max_w, ptr %out_w, ptr %out_h)
  call void @lml_free(ptr %u8_hp)
  ret void
}

; API: Draw a UTF-8 byte span inside pixel bounds. Font family is UTF-8, size is pixels. The drawing context is borrowed.
define dso_local void @lml_cairo_draw_text_u8(ptr %cr, ptr %family_u8, double %px_size, i32 %weight, ptr %u8, i32 %u8len, i32 %l, i32 %t, i32 %r, i32 %b, i32 %rgb, i32 %flags) nounwind {
entry:
  %pw = alloca i32, align 4
  %ph = alloca i32, align 4
  %ok0 = icmp ne ptr %cr, null
  %ok1 = icmp ne ptr %u8, null
  %ok2 = icmp sgt i32 %u8len, 0
  %ok3 = icmp sgt i32 %r, %l
  %ok4 = icmp sgt i32 %b, %t
  %a1 = and i1 %ok0, %ok1
  %a2 = and i1 %ok2, %ok3
  %a3 = and i1 %a1, %a2
  %ok = and i1 %a3, %ok4
  br i1 %ok, label %draw, label %done
draw:
  %surf = call ptr @cairo_get_target(ptr %cr)
  %hs = icmp ne ptr %surf, null
  br i1 %hs, label %mark_d, label %mk_lay
mark_d:
  call void @cairo_surface_mark_dirty(ptr %surf)
  br label %mk_lay
mk_lay:
  %fd = call ptr @make_font_desc(ptr %family_u8, double %px_size, i32 %weight)
  %font_ok = icmp ne ptr %fd, null
  br i1 %font_ok, label %layout, label %done
layout:
  %lay = call ptr @pango_cairo_create_layout(ptr %cr)
  call void @pango_layout_set_font_description(ptr %lay, ptr %fd)
  call void @pango_layout_set_text(ptr %lay, ptr %u8, i32 %u8len)

  %l64 = sext i32 %l to i64
  %t64 = sext i32 %t to i64
  %r64 = sext i32 %r to i64
  %b64 = sext i32 %b to i64
  %box_w64 = sub i64 %r64, %l64
  %box_h64 = sub i64 %b64, %t64
  %bw_hi = icmp sgt i64 %box_w64, 2097151
  %bw_cl64 = select i1 %bw_hi, i64 2097151, i64 %box_w64
  %bw_cl = trunc i64 %bw_cl64 to i32
  %bw_p = mul i32 %bw_cl, 1024

  ; DT_END_ELLIPSIS = 32768
  %f_ell = and i32 %flags, 32768
  %has_ell = icmp ne i32 %f_ell, 0
  %f_wb = and i32 %flags, 16 ; DT_WORDBREAK
  %has_wb = icmp ne i32 %f_wb, 0
  %constrained = or i1 %has_ell, %has_wb
  %width = select i1 %constrained, i32 %bw_p, i32 -1
  call void @pango_layout_set_width(ptr %lay, i32 %width)
  call void @pango_layout_set_auto_dir(ptr %lay, i32 0)
  br i1 %has_wb, label %wrap, label %check_ell
wrap:
  call void @pango_layout_set_wrap(ptr %lay, i32 2) ; PANGO_WRAP_WORD_CHAR
  br label %check_ell
check_ell:
  br i1 %has_ell, label %ellipsize, label %align
ellipsize:
  call void @pango_layout_set_ellipsize(ptr %lay, i32 3) ; PANGO_ELLIPSIZE_END
  br i1 %has_wb, label %limit_height, label %align
limit_height:
  %bh_hi = icmp sgt i64 %box_h64, 2097151
  %bh_cl64 = select i1 %bh_hi, i64 2097151, i64 %box_h64
  %bh_cl = trunc i64 %bh_cl64 to i32
  %bh_p = mul i32 %bh_cl, 1024
  call void @pango_layout_set_height(ptr %lay, i32 %bh_p)
  br label %align
align:
  %f_ctr = and i32 %flags, 1 ; DT_CENTER
  %has_ctr = icmp ne i32 %f_ctr, 0
  %f_rgt = and i32 %flags, 2 ; DT_RIGHT
  %has_rgt = icmp ne i32 %f_rgt, 0
  %side = select i1 %has_rgt, i32 2, i32 0
  %alignment = select i1 %has_ctr, i32 1, i32 %side
  call void @pango_layout_set_alignment(ptr %lay, i32 %alignment)
  call void @pango_layout_get_pixel_size(ptr %lay, ptr %pw, ptr %ph)
  ; Unconstrained layouts align explicit lines within the widest line.
  ; Position the resulting block ourselves without enabling word wrap.
  %pwv = load i32, ptr %pw, align 4
  %pw64 = sext i32 %pwv to i64
  %space = sub i64 %box_w64, %pw64
  %half = sdiv i64 %space, 2
  %edge = select i1 %has_rgt, i64 %space, i64 0
  %offset = select i1 %has_ctr, i64 %half, i64 %edge
  %dx = select i1 %constrained, i64 0, i64 %offset
  %xi64 = add i64 %l64, %dx
  %phv = load i32, ptr %ph, align 4
  %ph64 = sext i32 %phv to i64
  ; DT_VCENTER = 4
  %f_vc = and i32 %flags, 4
  %has_vc = icmp ne i32 %f_vc, 0
  %dy0 = sub i64 %box_h64, %ph64
  %dy1 = sdiv i64 %dy0, 2
  %dy = select i1 %has_vc, i64 %dy1, i64 0
  %yi64 = add i64 %t64, %dy

  call void @cairo_save(ptr %cr)
  %path = call ptr @begin_path(ptr %cr)
  %ld = sitofp i64 %l64 to double
  %td = sitofp i64 %t64 to double
  %wd = sitofp i64 %box_w64 to double
  %hd = sitofp i64 %box_h64 to double
  call void @cairo_rectangle(ptr %cr, double %ld, double %td, double %wd, double %hd)
  call void @cairo_clip(ptr %cr)

  %r8 = lshr i32 %rgb, 16
  %rv = and i32 %r8, 255
  %g8 = lshr i32 %rgb, 8
  %gv = and i32 %g8, 255
  %bv = and i32 %rgb, 255
  %rd0 = sitofp i32 %rv to double
  %gd0 = sitofp i32 %gv to double
  %bd0 = sitofp i32 %bv to double
  %rd = fdiv double %rd0, 2.550000e+02
  %gd = fdiv double %gd0, 2.550000e+02
  %bd = fdiv double %bd0, 2.550000e+02
  call void @cairo_set_source_rgb(ptr %cr, double %rd, double %gd, double %bd)
  %yd = sitofp i64 %yi64 to double
  %xd = sitofp i64 %xi64 to double
  call void @cairo_move_to(ptr %cr, double %xd, double %yd)
  call void @pango_cairo_show_layout(ptr %cr, ptr %lay)
  call void @cairo_restore(ptr %cr)
  call void @end_path(ptr %cr, ptr %path)

  call void @pango_font_description_free(ptr %fd)
  call void @g_object_unref(ptr %lay)
  br i1 %hs, label %do_flush, label %done
do_flush:
  call void @cairo_surface_flush(ptr %surf)
  br label %done
done:
  ret void
}

; API: Draw terminated UTF-16 text inside pixel bounds. Font family is UTF-8, size is pixels. The drawing context is borrowed.
define dso_local void @lml_cairo_draw_text_w(ptr %cr, ptr %family_u8, double %px_size, i32 %weight, ptr %wstr, i32 %l, i32 %t, i32 %r, i32 %b, i32 %rgb, i32 %flags) nounwind {
entry:
  %u8_stk = alloca [2048 x i8], align 1
  %alloc_len = alloca i32, align 4
  %has = icmp ne ptr %wstr, null
  br i1 %has, label %conv, label %done
conv:
  %wlen = call i32 @lml_wstr_len(ptr %wstr)
  %pos = icmp sgt i32 %wlen, 0
  br i1 %pos, label %chk_stk, label %done
chk_stk:
  %fit_stk = icmp sle i32 %wlen, 682
  br i1 %fit_stk, label %do_d_stk, label %do_d_heap
do_d_stk:
  %u8len = call i32 @lml_utf16_to_utf8_buf(ptr %wstr, i32 %wlen, ptr %u8_stk, i32 2048)
  call void @lml_cairo_draw_text_u8(ptr %cr, ptr %family_u8, double %px_size, i32 %weight, ptr %u8_stk, i32 %u8len, i32 %l, i32 %t, i32 %r, i32 %b, i32 %rgb, i32 %flags)
  br label %done
do_d_heap:
  store i32 0, ptr %alloc_len, align 4
  %u8_hp = call ptr @lml_utf16_to_utf8_alloc(ptr %wstr, ptr %alloc_len)
  %hp_ok = icmp ne ptr %u8_hp, null
  br i1 %hp_ok, label %do_d_heap_call, label %done
do_d_heap_call:
  %hlen = load i32, ptr %alloc_len, align 4
  call void @lml_cairo_draw_text_u8(ptr %cr, ptr %family_u8, double %px_size, i32 %weight, ptr %u8_hp, i32 %hlen, i32 %l, i32 %t, i32 %r, i32 %b, i32 %rgb, i32 %flags)
  call void @lml_free(ptr %u8_hp)
  br label %done
done:
  ret void
}

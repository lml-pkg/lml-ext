declare i32 @lml_bitmap_prefix(ptr %lookup, ptr %ctx, ptr %text, i32 %len, i32 %limit, i32 %scale) nounwind memory(read)
declare i32 @lml_bitmap_fit(ptr %lookup, ptr %ctx, ptr %text, i32 %len, i32 %limit, i32 %scale, ptr captures(none) %dots) nounwind
declare i32 @lml_bitmap_align(i32 %span, i32 %width, i32 %scale, i32 %mode) nounwind memory(none)
declare i32 @lml_hex_field_to_grid(ptr %f, i32 %cols, i32 %rows, ptr %costs, ptr %ox, ptr %oy) nounwind
@multi = private constant [5 x i8] c"\E2\82\ACa\00"
%struct.LmlIVec2 = type { i32, i32 }
%struct.LmlClipRect = type { i32, i32, i32, i32 }
%struct.LmlFrameBuffer = type { i32, i32, ptr, i32, %struct.LmlClipRect }
%struct.LmlBakedGlyph = type { i32, i8, i8, i8, i8, i8, i8, i16, i32 }
%struct.LmlBitmap = type { ptr, ptr, ptr, ptr }
%struct.LmlIVec3 = type { i32, i32, i32 }
%struct.LmlHexField = type { i32, i32, i32, i32, ptr, ptr, ptr, ptr, i32, i32 }

declare void @lml_audio_mix_s16(ptr %mix, ptr %eng, ptr captures(address_is_null) %out_i16, i32 %frames, i32 %out_rate, i32 %channels) nounwind
declare float @lml_audio_sample_linear(ptr captures(address_is_null) %data, i32 %len, double %pos, i1 %wrap) nounwind memory(argmem: read)
declare ptr @lml_audio_start(ptr %mix_cb, ptr %user_ctx, i32 %rate, i32 %channels) nounwind
declare void @lml_audio_stop(ptr %handle) nounwind
declare double @lml_audio_wrap_position(double %x, double %m) nounwind memory(none)
declare i32 @lml_bitmap_draw(ptr captures(none) %table, i32 %scale, ptr captures(none) %fb, i32 %cx, i32 %y, i32 %cp, i32 %xrgb) nounwind
declare ptr @lml_bitmap_lookup(ptr captures(none) %table, i32 %cp) nounwind memory(read)
declare i32 @lml_bitmap_width(ptr %lookup, ptr %ctx, ptr captures(address_is_null) %text, i32 %len) nounwind memory(read)
declare void @lml_bitmap_wrap(ptr %lookup, ptr %fa, ptr %cdata, i32 %clen, i32 %limit, i32 %space_width, ptr %emit, ptr %out_strlist) nounwind
declare %struct.LmlClipRect @lml_clip_intersect(%struct.LmlClipRect %a, %struct.LmlClipRect %b) nounwind memory(none)
declare void @lml_fb_blit_rgba(ptr captures(none) %fb, ptr captures(none) %rgba, i32 %w, i32 %h, i32 %dx, i32 %dy, i32 %scale) nounwind
declare void @lml_fb_blit_rgba_silhouette(ptr captures(none) %fb, ptr captures(none) %rgba, i32 %w, i32 %h, i32 %dx, i32 %dy, i32 %scale, i32 %xrgb) nounwind
declare void @lml_fb_clear(ptr captures(none) %fb, i32 %xrgb) nounwind
declare void @lml_fb_draw_hline(ptr captures(none) %fb, i32 %x, i32 %y, i32 %len, i32 %xrgb) nounwind
declare void @lml_fb_draw_line(ptr captures(none) %fb, i32 %x0, i32 %y0, i32 %x1, i32 %y1, i32 %xrgb) nounwind
declare void @lml_fb_draw_line_dashed(ptr captures(none) %fb, i32 %x0, i32 %y0, i32 %x1, i32 %y1, i32 %on, i32 %off, i32 %xrgb) nounwind
declare void @lml_fb_draw_rect_outline(ptr captures(none) %fb, i32 %x, i32 %y, i32 %w, i32 %h, i32 %xrgb) nounwind
declare void @lml_fb_draw_vline(ptr captures(none) %fb, i32 %x, i32 %y, i32 %len, i32 %xrgb) nounwind
declare void @lml_fb_fill_polygon(ptr captures(none) %fb, ptr captures(none) %pts_ivec2, i32 %n, i32 %xrgb) nounwind
declare void @lml_fb_fill_rect(ptr captures(none) %fb, i32 %x, i32 %y, i32 %w, i32 %h, i32 %xrgb) nounwind
declare void @lml_fb_fill_rect_checker(ptr captures(none) %fb, i32 %x, i32 %y, i32 %w, i32 %h, i32 %xrgb) nounwind
declare void @lml_fb_fill_rect_dither(ptr captures(none) %fb, i32 %x, i32 %y, i32 %w, i32 %h, i32 %a_xrgb, i32 %b_xrgb, float %t, i32 %ox, i32 %oy) nounwind
declare void @lml_fb_free(ptr captures(none) %fb) nounwind
declare i32 @lml_fb_get_pixel(ptr captures(none) %fb, i32 %x, i32 %y) nounwind memory(read)
declare void @lml_fb_init(ptr captures(none) %fb, i32 %w, i32 %h) nounwind
declare void @lml_fb_put_pixel(ptr captures(none) %fb, i32 %x, i32 %y, i32 %xrgb) nounwind
declare void @lml_fb_resize(ptr captures(none) %fb, i32 %w, i32 %h) nounwind
declare void @lml_fb_set_clip(ptr captures(none) %fb, ptr captures(address_is_null) %rect_or_null) nounwind
declare i32 @lml_hex_area(i32 %cx, i32 %cy, i32 %radius, ptr captures(address_is_null) %out_buf, i32 %out_cap) nounwind memory(argmem: write)
declare void @lml_hex_back_dirs(i32 %facing, ptr captures(none) %out3) nounwind memory(argmem: write)
declare i32 @lml_hex_direction(i32 %fx, i32 %fy, i32 %tx, i32 %ty) nounwind memory(read)
declare i32 @lml_hex_distance(i32 %ax, i32 %ay, i32 %bx, i32 %by) nounwind memory(none)
declare i32 @lml_hex_field_cost_to(ptr captures(none) %f, i32 %cx, i32 %cy) nounwind memory(read)
declare void @lml_hex_field_free(ptr captures(none) %f) nounwind
declare i32 @lml_hex_field_has(ptr captures(none) %f, i32 %cx, i32 %cy) nounwind memory(read)
declare void @lml_hex_field_init(ptr captures(none) %f, i32 %sx, i32 %sy) nounwind memory(argmem: write)
declare i32 @lml_hex_field_path_to(ptr captures(none) %f, i32 %gx, i32 %gy, ptr captures(address_is_null) %out_buf, i32 %out_cap) nounwind
declare void @lml_hex_flood(i32 %sx, i32 %sy, i32 %budget, ptr %step_cost_fn, ptr %ctx, i32 %gx, i32 %gy, ptr captures(none) %out_field) nounwind
declare i32 @lml_hex_floor_div(i32 %a, i32 %b) nounwind memory(none)
declare %struct.LmlIVec2 @lml_hex_from_axial(i32 %q, i32 %r) nounwind memory(none)
declare %struct.LmlIVec2 @lml_hex_from_cube(i32 %x, i32 %y, i32 %z) nounwind memory(none)
declare void @lml_hex_front_dirs(i32 %facing, ptr captures(none) %out3) nounwind memory(argmem: write)
declare i32 @lml_hex_is_adjacent(i32 %ax, i32 %ay, i32 %bx, i32 %by) nounwind memory(none)
declare i32 @lml_hex_is_back(i32 %fx, i32 %fy, i32 %facing, i32 %tx, i32 %ty) nounwind memory(read)
declare i32 @lml_hex_is_front(i32 %fx, i32 %fy, i32 %facing, i32 %tx, i32 %ty) nounwind memory(read)
declare i32 @lml_hex_line(i32 %ax, i32 %ay, i32 %bx, i32 %by, i32 %side, ptr captures(address_is_null) %out_buf, i32 %out_cap) nounwind memory(argmem: write)
declare %struct.LmlIVec2 @lml_hex_neighbor(i32 %cx, i32 %cy, i32 %dir, i32 %steps) nounwind memory(read)
declare void @lml_hex_neighbors(i32 %cx, i32 %cy, ptr captures(none) %out6) nounwind
declare i32 @lml_hex_opposite(i32 %dir) nounwind memory(none)
declare i32 @lml_hex_path_cost(i32 %fx, i32 %fy, ptr captures(none) %path, i32 %path_len, ptr %step_cost_fn, ptr %ctx) nounwind
declare i32 @lml_hex_rem_euclid(i32 %a, i32 %b) nounwind memory(none)
declare i32 @lml_hex_ring(i32 %cx, i32 %cy, i32 %radius, ptr captures(address_is_null) %out_buf, i32 %out_cap) nounwind memory(argmem: readwrite)
declare i32 @lml_hex_rotate(i32 %dir, i32 %steps) nounwind memory(none)
declare %struct.LmlIVec2 @lml_hex_to_axial(i32 %cx, i32 %cy) nounwind memory(none)
declare %struct.LmlIVec3 @lml_hex_to_cube(i32 %cx, i32 %cy) nounwind memory(none)
declare i32 @lml_hex_turn_steps(i32 %from_dir, i32 %to_dir) nounwind memory(none)
declare void @lml_test_record(ptr %name, i32 %ok) nounwind
declare void @lml_window_close(ptr %win) nounwind
declare ptr @lml_window_open(ptr captures(address_is_null) %title, i32 %init_w, i32 %init_h, i32 %min_w, i32 %min_h) nounwind
declare i32 @lml_window_poll_event(ptr %win, i32 %timeout_ms, ptr captures(none) %out_ev) nounwind
declare i32 @lml_window_present(ptr %win, ptr captures(address_is_null) %xrgb_u32, i32 %w, i32 %h) nounwind
declare void @lml_window_size(ptr %win, ptr captures(none) %out_w, ptr captures(none) %out_h) nounwind

@a_native = private unnamed_addr constant [27 x i8] c"native: device guard paths\00"
@a_mix = private unnamed_addr constant [42 x i8] c"native: interleaved PCM and interpolation\00"
@a_font = private unnamed_addr constant [43 x i8] c"native: scaled fallback glyph and wrapping\00"
@a_raster = private unnamed_addr constant [31 x i8] c"native: clip, polygon and RGBA\00"
@a_hex = private unnamed_addr constant [49 x i8] c"native: odd rows, rotation and axial coordinates\00"
@a_path = private unnamed_addr constant [40 x i8] c"native: cost field, path, disk and ring\00"
@text = private unnamed_addr constant [4 x i8] c"A A\00"

@one = private constant i32 1
@bits = private constant i8 -1
@glyph = private constant %struct.LmlBakedGlyph { i32 65, i8 1, i8 1, i8 0, i8 0, i8 2, i8 0, i16 0, i32 0 }
@table = private constant %struct.LmlBitmap { ptr @glyph, ptr @one, ptr @glyph, ptr @bits }
@samples = private constant [2 x float] [float 0.0, float 1.0]
@a_lines = private unnamed_addr constant [41 x i8] c"native: clipped line step and dash phase\00"
@a_bounds = private unnamed_addr constant [41 x i8] c"native: wide clip, blits and read bounds\00"
@edge_rgba = private constant [8 x i8] [i8 4, i8 5, i8 6, i8 127, i8 1, i8 2, i8 3, i8 -128]
@a_polygon = private unnamed_addr constant [38 x i8] c"native: polygon winding and half ties\00"
@forward = private constant [6 x i32] [i32 11, i32 1, i32 0, i32 12, i32 11, i32 4]
@reverse = private constant [6 x i32] [i32 11, i32 4, i32 0, i32 12, i32 11, i32 1]
@triangle = private constant [6 x i32] [i32 1,i32 1,i32 6,i32 1,i32 4,i32 6]
@pixel = private constant [4 x i8] [i8 1,i8 2,i8 3,i8 -1]

define internal void @mix_pair(ptr %ctx, ptr %samples, i32 %count, i32 %rate, i32 %ch) nounwind {
entry:
  store float 2.0, ptr %samples, align 4
  %right = getelementptr float, ptr %samples, i64 1
  store float -2.0, ptr %right, align 4
  ret void
}

define internal void @count_line(ptr %ctx, ptr %line) nounwind {
entry:
  %n = load i32, ptr %ctx, align 4
  %next = add i32 %n, 1
  store i32 %next, ptr %ctx, align 4
  ret void
}

define internal i32 @large_cost(i32 %x, i32 %y, i32 %nx, i32 %ny, ptr %ctx) nounwind memory(none) {
entry:
  ret i32 2147483647
}

define internal i32 @unit_cost(i32 %x, i32 %y, i32 %nx, i32 %ny, ptr %ctx) nounwind memory(none) {
entry:
  ret i32 1
}

define dso_local void @test_native() nounwind {
entry:
  %ev = alloca [56 x i8], align 8
  %w = alloca i32, align 4
  %h = alloca i32, align 4
  %out = alloca [2 x i16], align 4
  %fb = alloca %struct.LmlFrameBuffer, align 8
  %clip = alloca %struct.LmlClipRect, align 4
  %cells = alloca [8 x %struct.LmlIVec2], align 8
  %costs = alloca [3 x i32], align 4
  %xs = alloca [3 x i32], align 4
  %ys = alloca [3 x i32], align 4
  %field = alloca %struct.LmlHexField, align 8
  %win = call ptr @lml_window_open(ptr @text, i32 0, i32 0, i32 0, i32 0)
  call void @lml_window_size(ptr %win, ptr %w, ptr %h)
  %evrc = call i32 @lml_window_poll_event(ptr %win, i32 0, ptr %ev)
  %prc = call i32 @lml_window_present(ptr %win, ptr @pixel, i32 1, i32 1)
  ; Non-null dummy handle must still reject null pixels and overflow widths before dereferencing win.
  %prc_np = call i32 @lml_window_present(ptr @pixel, ptr null, i32 1, i32 1)
  %prc_ov = call i32 @lml_window_present(ptr @pixel, ptr @pixel, i32 1073741824, i32 1)
  %prc_ov2 = call i32 @lml_window_present(ptr @pixel, ptr @pixel, i32 1073741825, i32 1)
  call void @lml_window_close(ptr %win)
  %audio = call ptr @lml_audio_start(ptr null, ptr null, i32 0, i32 0)
  call void @lml_audio_stop(ptr %audio)
  %wa = icmp eq ptr %win, null
  %aa = icmp eq ptr %audio, null
  %p_or0 = or i32 %prc, %prc_np
  %p_or1 = or i32 %prc_ov, %prc_ov2
  %p_or = or i32 %p_or0, %p_or1
  %ps = icmp eq i32 %p_or, 0
  %es = icmp slt i32 %evrc, 1
  %native0 = and i1 true, %wa
  %native1 = and i1 %native0, %aa
  %native2 = and i1 %native1, %ps
  %native3 = and i1 %native2, %es
  %nativeok = zext i1 %native3 to i32
  call void @lml_test_record(ptr @a_native, i32 %nativeok)

  %pos = call double @lml_audio_wrap_position(double -0.5, double 2.0)
  %sample = call float @lml_audio_sample_linear(ptr @samples, i32 2, double %pos, i1 true)
  call void @lml_audio_mix_s16(ptr @mix_pair, ptr null, ptr %out, i32 1, i32 48000, i32 2)
  %left = load i16, ptr %out, align 2
  %rightptr = getelementptr i16, ptr %out, i64 1
  %right = load i16, ptr %rightptr, align 2
  %sa = fcmp oeq float %sample, 0.5
  %sl = icmp eq i16 %left, 32767
  %sr = icmp eq i16 %right, -32767
  %mix0 = and i1 true, %sa
  %mix1 = and i1 %mix0, %sl
  %mix2 = and i1 %mix1, %sr
  %mixok = zext i1 %mix2 to i32
  call void @lml_test_record(ptr @a_mix, i32 %mixok)

  call void @lml_fb_init(ptr %fb, i32 65536, i32 65536)
  %empty = load i32, ptr %fb, align 4
  %rejected = icmp eq i32 %empty, 0
  call void @lml_fb_free(ptr %fb)
  call void @lml_fb_init(ptr %fb, i32 4, i32 4)
  call void @lml_fb_resize(ptr %fb, i32 8, i32 8)
  call void @lml_fb_clear(ptr %fb, i32 0)
  %fallback = call ptr @lml_bitmap_lookup(ptr @table, i32 66)
  %pen = call i32 @lml_bitmap_draw(ptr @table, i32 2, ptr %fb, i32 2, i32 3, i32 65, i32 123)
  call void @lml_fb_resize(ptr %fb, i32 65536, i32 65536)
  %ink = call i32 @lml_fb_get_pixel(ptr %fb, i32 3, i32 4)
  %width = call i32 @lml_bitmap_width(ptr @lml_bitmap_lookup, ptr @table, ptr @text, i32 3)
  store i32 0, ptr %w, align 4
  call void @lml_bitmap_wrap(ptr @lml_bitmap_lookup, ptr @table, ptr @text, i32 3, i32 2, i32 2, ptr @count_line, ptr %w)
  %lines = load i32, ptr %w, align 4
  %fa = icmp eq ptr %fallback, @glyph
  %pfx = call i32 @lml_bitmap_prefix(ptr @lml_bitmap_lookup, ptr @table, ptr @multi, i32 4, i32 4, i32 2)
  %fit = call i32 @lml_bitmap_fit(ptr @lml_bitmap_lookup, ptr @table, ptr @text, i32 3, i32 3, i32 1, ptr %w)
  %dots = load i32, ptr %w
  %align = call i32 @lml_bitmap_align(i32 20, i32 6, i32 2, i32 1)
  %font_a = icmp eq i32 %align, 4
  %font_b = icmp eq i32 %dots, 1
  %font_c = icmp eq i32 %pfx, 3
  %font_d = icmp eq i32 %fit, 0
  %font_e = and i1 %font_a, %font_b
  %font_f = and i1 %font_c, %font_d
  %font_g = and i1 %font_e, %font_f
  %font_h = icmp eq i32 %width, 6
  %fw = and i1 %font_g, %font_h
  %fl = icmp eq i32 %lines, 2
  %fi = icmp eq i32 %ink, 123
  %fp = icmp eq i32 %pen, 6
  %font0 = and i1 %rejected, %fa
  %font1 = and i1 %font0, %fw
  %font2 = and i1 %font1, %fl
  %font3 = and i1 %font2, %fi
  %font4 = and i1 %font3, %fp
  %fontok = zext i1 %font4 to i32
  call void @lml_test_record(ptr @a_font, i32 %fontok)

  ; At y=5.5 the left edge crosses x=6.5, so only column 7 is inside.
  call void @lml_fb_clear(ptr %fb, i32 0)
  call void @lml_fb_fill_polygon(ptr %fb, ptr @forward, i32 3, i32 1)
  %f6 = call i32 @lml_fb_get_pixel(ptr %fb, i32 6, i32 5)
  %f7 = call i32 @lml_fb_get_pixel(ptr %fb, i32 7, i32 5)
  call void @lml_fb_clear(ptr %fb, i32 0)
  call void @lml_fb_fill_polygon(ptr %fb, ptr @reverse, i32 3, i32 1)
  %r6 = call i32 @lml_fb_get_pixel(ptr %fb, i32 6, i32 5)
  %r7 = call i32 @lml_fb_get_pixel(ptr %fb, i32 7, i32 5)
  %outer = or i32 %f6, %r6
  %inner = and i32 %f7, %r7
  %outer_ok = icmp eq i32 %outer, 0
  %inner_ok = icmp eq i32 %inner, 1
  %winding = and i1 %outer_ok, %inner_ok
  %winding_ok = zext i1 %winding to i32
  call void @lml_test_record(ptr @a_polygon, i32 %winding_ok)
  call void @lml_fb_clear(ptr %fb, i32 0)

  %rect = call %struct.LmlClipRect @lml_clip_intersect(%struct.LmlClipRect {i32 1,i32 1,i32 6,i32 6}, %struct.LmlClipRect {i32 0,i32 0,i32 8,i32 8})
  store %struct.LmlClipRect %rect, ptr %clip, align 4
  call void @lml_fb_set_clip(ptr %fb, ptr %clip)
  call void @lml_fb_fill_rect(ptr %fb, i32 0, i32 0, i32 8, i32 8, i32 7)
  call void @lml_fb_fill_rect_checker(ptr %fb, i32 0, i32 0, i32 8, i32 8, i32 4)
  call void @lml_fb_fill_rect_dither(ptr %fb, i32 0, i32 0, i32 8, i32 8, i32 1, i32 2, float 0.5, i32 0, i32 0)
  call void @lml_fb_draw_hline(ptr %fb, i32 0, i32 0, i32 8, i32 7)
  call void @lml_fb_draw_vline(ptr %fb, i32 0, i32 0, i32 8, i32 7)
  call void @lml_fb_draw_rect_outline(ptr %fb, i32 0, i32 0, i32 8, i32 8, i32 7)
  call void @lml_fb_draw_line(ptr %fb, i32 0, i32 0, i32 7, i32 7, i32 8)
  call void @lml_fb_draw_line_dashed(ptr %fb, i32 0, i32 0, i32 6, i32 6, i32 1, i32 1, i32 3)
  call void @lml_fb_fill_polygon(ptr %fb, ptr @triangle, i32 3, i32 16)
  call void @lml_fb_put_pixel(ptr %fb, i32 0, i32 0, i32 9)
  call void @lml_fb_blit_rgba(ptr %fb, ptr @pixel, i32 1, i32 1, i32 1, i32 1, i32 1)
  call void @lml_fb_blit_rgba_silhouette(ptr %fb, ptr @pixel, i32 1, i32 1, i32 2, i32 2, i32 1, i32 99)
  %outside = call i32 @lml_fb_get_pixel(ptr %fb, i32 0, i32 0)
  %rgba = call i32 @lml_fb_get_pixel(ptr %fb, i32 1, i32 1)
  %tint = call i32 @lml_fb_get_pixel(ptr %fb, i32 2, i32 2)
  %inside = call i32 @lml_fb_get_pixel(ptr %fb, i32 4, i32 3)
  call void @test_clipped_pixels(ptr %fb)
  call void @lml_fb_free(ptr %fb)
  %ra = icmp eq i32 %outside, 0
  %rb = icmp eq i32 %rgba, 66051
  %rc = icmp eq i32 %tint, 99
  %rd = icmp eq i32 %inside, 16
  %raster0 = and i1 true, %ra
  %raster1 = and i1 %raster0, %rb
  %raster2 = and i1 %raster1, %rc
  %raster3 = and i1 %raster2, %rd
  %rasterok = zext i1 %raster3 to i32
  call void @lml_test_record(ptr @a_raster, i32 %rasterok)

  %rem = call i32 @lml_hex_rem_euclid(i32 -1, i32 6)
  %div = call i32 @lml_hex_floor_div(i32 -1, i32 2)
  %ax = call %struct.LmlIVec2 @lml_hex_to_axial(i32 1, i32 -1)
  %q = extractvalue %struct.LmlIVec2 %ax, 0
  %a = call %struct.LmlIVec2 @lml_hex_from_axial(i32 %q, i32 -1)
  %cx = extractvalue %struct.LmlIVec2 %a, 0
  %cube = call %struct.LmlIVec3 @lml_hex_to_cube(i32 1, i32 -1)
  %x = extractvalue %struct.LmlIVec3 %cube, 0
  %y = extractvalue %struct.LmlIVec3 %cube, 1
  %z = extractvalue %struct.LmlIVec3 %cube, 2
  %b = call %struct.LmlIVec2 @lml_hex_from_cube(i32 %x, i32 %y, i32 %z)
  %bx = extractvalue %struct.LmlIVec2 %b, 0
  %rot = call i32 @lml_hex_rotate(i32 1, i32 -1)
  %opp = call i32 @lml_hex_opposite(i32 %rot)
  %ts = call i32 @lml_hex_turn_steps(i32 0, i32 %opp)
  %n = call %struct.LmlIVec2 @lml_hex_neighbor(i32 0, i32 1, i32 0, i32 1)
  %nx = extractvalue %struct.LmlIVec2 %n, 0
  call void @lml_hex_neighbors(i32 0, i32 1, ptr %cells)
  %first = load i32, ptr %cells, align 4
  %dist = call i32 @lml_hex_distance(i32 0, i32 1, i32 %nx, i32 1)
  %adj = call i32 @lml_hex_is_adjacent(i32 0, i32 1, i32 %nx, i32 1)
  %dir = call i32 @lml_hex_direction(i32 0, i32 1, i32 %nx, i32 1)
  %front = call i32 @lml_hex_is_front(i32 0, i32 1, i32 0, i32 1, i32 1)
  %back = call i32 @lml_hex_is_back(i32 0, i32 1, i32 0, i32 -1, i32 1)
  call void @lml_hex_front_dirs(i32 0, ptr %cells)
  call void @lml_hex_back_dirs(i32 0, ptr %cells)
  %hex0eq = icmp eq i32 %rem, 5
  %hex0 = and i1 true, %hex0eq
  %hex1eq = icmp eq i32 %div, -1
  %hex1 = and i1 %hex0, %hex1eq
  %hex2eq = icmp eq i32 %cx, 1
  %hex2 = and i1 %hex1, %hex2eq
  %hex3eq = icmp eq i32 %bx, 1
  %hex3 = and i1 %hex2, %hex3eq
  %hex4eq = icmp eq i32 %ts, 3
  %hex4 = and i1 %hex3, %hex4eq
  %hex5eq = icmp eq i32 %first, 1
  %hex5 = and i1 %hex4, %hex5eq
  %hex6eq = icmp eq i32 %dist, 1
  %hex6 = and i1 %hex5, %hex6eq
  %hex7eq = icmp eq i32 %adj, 1
  %hex7 = and i1 %hex6, %hex7eq
  %hex8eq = icmp eq i32 %dir, 0
  %hex8 = and i1 %hex7, %hex8eq
  %hex9eq = icmp eq i32 %front, 1
  %hex9 = and i1 %hex8, %hex9eq
  %hex10eq = icmp eq i32 %back, 1
  %hex10 = and i1 %hex9, %hex10eq
  %hexok = zext i1 %hex10 to i32
  call void @lml_test_record(ptr @a_hex, i32 %hexok)

  %line = call i32 @lml_hex_line(i32 0, i32 0, i32 2, i32 0, i32 0, ptr %cells, i32 8)
  %area = call i32 @lml_hex_area(i32 0, i32 0, i32 1, ptr %cells, i32 8)
  %ring = call i32 @lml_hex_ring(i32 0, i32 0, i32 1, ptr %cells, i32 8)
  call void @lml_hex_field_init(ptr %field, i32 0, i32 0)
  call void @lml_hex_field_free(ptr %field)
  call void @lml_hex_flood(i32 0, i32 0, i32 3, ptr @unit_cost, ptr null, i32 2, i32 0, ptr %field)
  %count = call i32 @lml_hex_field_to_grid(ptr %field, i32 3, i32 1, ptr %costs, ptr %xs, ptr %ys)
  %invalid = call i32 @lml_hex_field_to_grid(ptr %field, i32 65536, i32 65536, ptr null, ptr null, ptr null)
  %endp = getelementptr i32, ptr %costs, i64 2
  %endcost = load i32, ptr %endp
  %has = call i32 @lml_hex_field_has(ptr %field, i32 2, i32 0)
  %cost = call i32 @lml_hex_field_cost_to(ptr %field, i32 2, i32 0)
  %len = call i32 @lml_hex_field_path_to(ptr %field, i32 2, i32 0, ptr %cells, i32 8)
  %overflow = call i32 @lml_hex_path_cost(i32 0, i32 0, ptr %cells, i32 %len, ptr @large_cost, ptr null)
  %overflow_ok = icmp eq i32 %overflow, -1
  %price = call i32 @lml_hex_path_cost(i32 0, i32 0, ptr %cells, i32 %len, ptr @unit_cost, ptr null)
  call void @lml_hex_field_free(ptr %field)
  %path0eq = icmp eq i32 %line, 3
  %projection = icmp eq i32 %count, 3
  %bounds = icmp eq i32 %invalid, -1
  %costok = icmp eq i32 %endcost, 2
  %bothok = and i1 %projection, %bounds
  %dense = and i1 %bothok, %costok
  %pathok0 = and i1 %overflow_ok, %path0eq
  %path0 = and i1 %pathok0, %dense
  %path1eq = icmp eq i32 %area, 7
  %path1 = and i1 %path0, %path1eq
  %path2eq = icmp eq i32 %ring, 6
  %path2 = and i1 %path1, %path2eq
  %path3eq = icmp eq i32 %has, 1
  %path3 = and i1 %path2, %path3eq
  %path4eq = icmp eq i32 %cost, 2
  %path4 = and i1 %path3, %path4eq
  %path5eq = icmp eq i32 %len, 2
  %path5 = and i1 %path4, %path5eq
  %path6eq = icmp eq i32 %price, 2
  %path6 = and i1 %path5, %path6eq
  %pathok = zext i1 %path6 to i32
  call void @lml_test_record(ptr @a_path, i32 %pathok)
  call void @test_audio_loop()
  call void @test_audio_precision()
  call void @test_audio_reverse()
  call void @test_audio_wide_mix()
  call void @test_wrap_width()
  call void @test_hex_arithmetic()
  call void @test_hex_line_ties()
  call void @test_hex_prefix()

  ret void
}

@a_precision = private constant [34 x i8] c"audio/precise_fractional_position\00"
@wave = private constant [5 x float] [float 0.5, float -1.0, float 1.0, float 0.0, float f0x00000001]

define internal void @test_audio_precision() nounwind {
entry:
  ; The nearest double to one third is slightly less than the crossing.
  %crossing = call float @lml_audio_sample_linear(ptr @wave, i32 5, double f0x3FD5555555555555, i1 false)
  %rising = call float @lml_audio_sample_linear(ptr @wave, i32 5, double f0x3FF8000004000000, i1 false)
  %falling = call float @lml_audio_sample_linear(ptr @wave, i32 5, double f0x4007FFFFFC000000, i1 false)
  %tail = call float @lml_audio_sample_linear(ptr @wave, i32 5, double 4.5, i1 false)
  %wrapped = call float @lml_audio_sample_linear(ptr @samples, i32 2, double f0x3FFFFFFFF8000000, i1 true)
  %a = fcmp oeq float %crossing, f0x24000000
  %b = fcmp oeq float %rising, f0x33000000
  %c = fcmp oeq float %falling, f0x33000000
  %d = fcmp oeq float %tail, f0x00000001
  %e = fcmp oeq float %wrapped, f0x33000000
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %abcd = and i1 %ab, %cd
  %ok = and i1 %abcd, %e
  %rc = zext i1 %ok to i32
  call void @lml_test_record(ptr @a_precision, i32 %rc)
  ret void
}

@loop_samples = private constant [3 x float] [float 0.125, float 0.5, float 0.875], align 4
@a_loop = private constant [19 x i8] c"audio/loop_offsets\00"

@a_reverse = private constant [30 x i8] c"audio/reverse_fractional_loop\00"
@reverse_pair = private constant [2 x float] [float 1.0, float -1.0]

define internal void @test_audio_reverse() nounwind {
entry:
  ; Adjacent doubles on either side of -0.5 must retain opposite signs.
  %below = call float @lml_audio_sample_linear(ptr @reverse_pair, i32 2, double f0xBFE0000000000001, i1 true)
  %above = call float @lml_audio_sample_linear(ptr @reverse_pair, i32 2, double f0xBFDFFFFFFFFFFFFF, i1 true)
  %tiny = call float @lml_audio_sample_linear(ptr @samples, i32 2, double f0xBC50000000000000, i1 true)
  %third = call float @lml_audio_sample_linear(ptr @wave, i32 2, double f0xBFD5555555555555, i1 true)
  %shifted = call float @lml_audio_sample_linear(ptr @loop_samples, i32 3, double -4.25, i1 true)
  %multiple = call float @lml_audio_sample_linear(ptr @loop_samples, i32 3, double -6.0, i1 true)
  %a = fcmp oeq float %below, f0xA5800000
  %b = fcmp oeq float %above, f0x25000000
  %c = fcmp oeq float %tiny, f0x22800000
  %d = fcmp oeq float %third, f0x24000000
  %e = fcmp oeq float %shifted, 0.78125
  %f = fcmp oeq float %multiple, 0.125
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %ef = and i1 %e, %f
  %abcd = and i1 %ab, %cd
  %ok = and i1 %abcd, %ef
  %rc = zext i1 %ok to i32
  call void @lml_test_record(ptr @a_reverse, i32 %rc)
  ret void
}

define internal void @test_audio_loop() nounwind {
entry:
  %pos = call double @lml_audio_wrap_position(double 1.0e20, double 3.0)
  %neg = call double @lml_audio_wrap_position(double -1.0e20, double 3.0)
  %a = call float @lml_audio_sample_linear(ptr @loop_samples, i32 3, double 4503599627370496.0, i1 true)
  %b = call float @lml_audio_sample_linear(ptr @loop_samples, i32 3, double 9007199254740992.0, i1 true)
  %c = call float @lml_audio_sample_linear(ptr @loop_samples, i32 3, double -0.25, i1 true)
  %d = call float @lml_audio_sample_linear(ptr @loop_samples, i32 3, double 2.75, i1 false)
  %e = call float @lml_audio_sample_linear(ptr @loop_samples, i32 3, double 4503599627370496.0, i1 false)
  %f = call float @lml_audio_sample_linear(ptr @loop_samples, i32 3, double +inf, i1 true)
  %p0 = fcmp oeq double %pos, 1.0
  %p1 = fcmp oeq double %neg, 2.0
  %a0 = fcmp oeq float %a, 0.5
  %a1 = fcmp oeq float %b, 0.875
  %b0 = fcmp oeq float %c, 0.3125
  %b1 = fcmp oeq float %d, 0.875
  %c0 = fcmp oeq float %e, 0.0
  %c1 = fcmp oeq float %f, 0.0
  %wrapped = and i1 %p0, %p1
  %large = and i1 %a0, %a1
  %edges = and i1 %b0, %b1
  %silent = and i1 %c0, %c1
  %r0 = and i1 %wrapped, %large
  %r1 = and i1 %edges, %silent
  %ok = and i1 %r0, %r1
  %pass = zext i1 %ok to i32
  call void @lml_test_record(ptr @a_loop, i32 %pass)
  ret void
}

declare i32 @lml_str_len(ptr captures(address_is_null)) nounwind

@wrap_name = private constant [23 x i8] c"bitmap/wrap_boundaries\00"

; Pack the byte lengths of these short lines in emission order.
define internal void @record_line_width(ptr %ctx, ptr %line) nounwind {
entry:
  %prior = load i32, ptr %ctx, align 4
  %shift = shl i32 %prior, 8
  %bytes = call i32 @lml_str_len(ptr %line)
  %next = or i32 %shift, %bytes
  store i32 %next, ptr %ctx, align 4
  ret void
}

define internal void @test_wrap_width() nounwind {
entry:
  %lengths = alloca i32, align 4
  ; Two 2-pixel letters plus the gap fit exactly, then miss by one.
  store i32 0, ptr %lengths, align 4
  call void @lml_bitmap_wrap(ptr @lml_bitmap_lookup, ptr @table, ptr @text, i32 3, i32 2147483647, i32 2147483643, ptr @record_line_width, ptr %lengths)
  %one = load i32, ptr %lengths, align 4
  %fits = icmp eq i32 %one, 3
  store i32 0, ptr %lengths, align 4
  call void @lml_bitmap_wrap(ptr @lml_bitmap_lookup, ptr @table, ptr @text, i32 3, i32 2147483647, i32 2147483644, ptr @record_line_width, ptr %lengths)
  %two = load i32, ptr %lengths, align 4
  %split = icmp eq i32 %two, 257
  ; A glyph wider than the limit must still advance by an entire scalar.
  store i32 0, ptr %lengths, align 4
  call void @lml_bitmap_wrap(ptr @lml_bitmap_lookup, ptr @table, ptr @multi, i32 4, i32 1, i32 2, ptr @record_line_width, ptr %lengths)
  %utf = load i32, ptr %lengths, align 4
  %whole = icmp eq i32 %utf, 769
  %bound = and i1 %fits, %split
  %ok = and i1 %bound, %whole
  %result = zext i1 %ok to i32
  call void @lml_test_record(ptr @wrap_name, i32 %result)
  ret void
}

@hex_arithmetic_name = private constant [15 x i8] c"hex/arithmetic\00"

define internal void @test_hex_arithmetic() nounwind {
entry:
  %q = call i32 @lml_hex_floor_div(i32 -2147483648, i32 3)
  %r = call i32 @lml_hex_rotate(i32 5, i32 2147483647)
  %o = call i32 @lml_hex_opposite(i32 2147483647)
  %t = call i32 @lml_hex_turn_steps(i32 -2147483648, i32 2147483647)
  %d = call i32 @lml_hex_distance(i32 0, i32 0, i32 1073741824, i32 0)
  %max = call i32 @lml_hex_distance(i32 -2147483648, i32 0, i32 2147483647, i32 0)
  %east = call i32 @lml_hex_direction(i32 0, i32 0, i32 1073741824, i32 0)
  %f = call i32 @lml_hex_is_front(i32 -2147483648, i32 0, i32 0, i32 2147483647, i32 0)
  %b = call i32 @lml_hex_is_back(i32 2147483647, i32 0, i32 0, i32 -2147483648, i32 0)
  %qok = icmp eq i32 %q, -715827883
  %rok = icmp eq i32 %r, 0
  %ook = icmp eq i32 %o, 4
  %tok = icmp eq i32 %t, 3
  %dok = icmp eq i32 %d, 1073741824
  %mok = icmp eq i32 %max, 2147483647
  %eok = icmp eq i32 %east, 0
  %fok = icmp eq i32 %f, 1
  %bok = icmp eq i32 %b, 1
  %a = and i1 %qok, %rok
  %c = and i1 %ook, %tok
  %dist = and i1 %dok, %mok
  %half = and i1 %fok, %bok
  %angles = and i1 %a, %c
  %grid = and i1 %dist, %half
  %correct = and i1 %grid, %eok
  %ok = and i1 %angles, %correct
  %result = zext i1 %ok to i32
  call void @lml_test_record(ptr @hex_arithmetic_name, i32 %result)
  ret void
}

@hex_line_name = private constant [14 x i8] c"hex/line_ties\00"

; First step of a nearly half-way line and of a true tie. A small
; prefix must suffice even when the full line spans a million cells.
define internal i1 @check_hex_step(i32 %bx, i32 %side, i32 %x, i32 %y) nounwind {
entry:
  %cells = alloca [4 x i32], align 4
  %n = call i32 @lml_hex_line(i32 0, i32 0, i32 %bx, i32 -500000, i32 %side, ptr %cells, i32 2)
  %xp = getelementptr i32, ptr %cells, i32 2
  %yp = getelementptr i32, ptr %cells, i32 3
  %actual_x = load i32, ptr %xp, align 4
  %actual_y = load i32, ptr %yp, align 4
  %length = add i32 %bx, 250001
  %count_ok = icmp eq i32 %n, %length
  %x_ok = icmp eq i32 %actual_x, %x
  %y_ok = icmp eq i32 %actual_y, %y
  %cell_ok = and i1 %x_ok, %y_ok
  %ok = and i1 %cell_ok, %count_ok
  ret i1 %ok
}

define internal void @test_hex_line_ties() nounwind {
entry:
  %a = call i1 @check_hex_step(i32 750001, i32 0, i32 1, i32 0)
  %b = call i1 @check_hex_step(i32 750001, i32 -1, i32 1, i32 0)
  %c = call i1 @check_hex_step(i32 750000, i32 0, i32 0, i32 -1)
  %d = call i1 @check_hex_step(i32 750000, i32 -1, i32 1, i32 0)
  %strict = and i1 %a, %b
  %tie = and i1 %c, %d
  %ok = and i1 %strict, %tie
  %result = zext i1 %ok to i32
  call void @lml_test_record(ptr @hex_line_name, i32 %result)
  ret void
}

@hex_prefix_name = private constant [11 x i8] c"hex/prefix\00"

define internal void @test_hex_prefix() nounwind {
entry:
  %cells = alloca [6 x i32], align 4
  %x1 = getelementptr i32, ptr %cells, i32 2
  %guard = getelementptr i32, ptr %cells, i32 4
  store i32 99, ptr %guard, align 4
  %n = call i32 @lml_hex_line(i32 0, i32 0, i32 2147483646, i32 0, i32 0, ptr %cells, i32 2)
  %x = load i32, ptr %x1, align 4
  %a = call i32 @lml_hex_area(i32 0, i32 0, i32 26754, ptr null, i32 0)
  %r = call i32 @lml_hex_ring(i32 0, i32 0, i32 357913941, ptr %cells, i32 1)
  %prefix = load i32, ptr %cells, align 4
  %end = load i32, ptr %guard, align 4
  %bad_line = call i32 @lml_hex_line(i32 0, i32 0, i32 2147483647, i32 0, i32 0, ptr %cells, i32 1)
  %bad_disk = call i32 @lml_hex_area(i32 0, i32 0, i32 26755, ptr %cells, i32 1)
  %bad_ring = call i32 @lml_hex_ring(i32 0, i32 0, i32 357913942, ptr %cells, i32 1)
  %neg_ring = call i32 @lml_hex_ring(i32 0, i32 0, i32 -1, ptr %cells, i32 1)
  %after = load i32, ptr %cells, align 4
  %line = icmp eq i32 %n, 2147483647
  %second = icmp eq i32 %x, 1
  %disk = icmp eq i32 %a, 2147409811
  %ring = icmp eq i32 %r, 2147483646
  %first = icmp eq i32 %prefix, -178956971
  %sentinel = icmp eq i32 %end, 99
  %preserved = icmp eq i32 %after, %prefix
  %bad = or i32 %bad_line, %bad_disk
  %any0 = or i32 %bad, %bad_ring
  %any = or i32 %any0, %neg_ring
  %rejected = icmp eq i32 %any, 0
  %b0 = and i1 %line, %second
  %b1 = and i1 %disk, %ring
  %b2 = and i1 %first, %sentinel
  %b3 = and i1 %preserved, %rejected
  %counts = and i1 %b0, %b1
  %writes = and i1 %b2, %b3
  %ok = and i1 %counts, %writes
  %result = zext i1 %ok to i32
  call void @lml_test_record(ptr @hex_prefix_name, i32 %result)
  ret void
}

; Caller supplies an 8x8 buffer with clip [1,7) in both dimensions.
define internal void @test_clipped_pixels(ptr captures(none) %fb) nounwind {
entry:
  call void @lml_fb_clear(ptr %fb, i32 0)
  call void @lml_fb_draw_line(ptr %fb, i32 7, i32 9, i32 3, i32 1, i32 11)
  %tie = call i32 @lml_fb_get_pixel(ptr %fb, i32 5, i32 6)
  call void @lml_fb_draw_line_dashed(ptr %fb, i32 -10003, i32 2, i32 10002, i32 2, i32 2, i32 3, i32 12)
  %off = call i32 @lml_fb_get_pixel(ptr %fb, i32 1, i32 2)
  %on = call i32 @lml_fb_get_pixel(ptr %fb, i32 2, i32 2)
  call void @lml_fb_draw_line_dashed(ptr %fb, i32 1, i32 4, i32 6, i32 4, i32 2, i32 2147483647, i32 13)
  %gap = call i32 @lml_fb_get_pixel(ptr %fb, i32 3, i32 4)
  call void @lml_fb_draw_line(ptr %fb, i32 6, i32 6, i32 6, i32 6, i32 14)
  %point = call i32 @lml_fb_get_pixel(ptr %fb, i32 6, i32 6)
  %a = icmp eq i32 %tie, 11
  %b = icmp eq i32 %on, 12
  %c = icmp eq i32 %point, 14
  %blank = or i32 %off, %gap
  %d = icmp eq i32 %blank, 0
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %lines = and i1 %ab, %cd
  %lines_ok = zext i1 %lines to i32
  call void @lml_test_record(ptr @a_lines, i32 %lines_ok)

  call void @lml_fb_clear(ptr %fb, i32 7)
  call void @lml_fb_fill_rect(ptr %fb, i32 1, i32 1, i32 2147483647, i32 2147483647, i32 8)
  %edge = call i32 @lml_fb_get_pixel(ptr %fb, i32 6, i32 6)
  %outside = call i32 @lml_fb_get_pixel(ptr %fb, i32 7, i32 7)
  %oob = call i32 @lml_fb_get_pixel(ptr %fb, i32 8, i32 7)
  call void @lml_fb_blit_rgba(ptr %fb, ptr @edge_rgba, i32 2, i32 1, i32 -2147483648, i32 0, i32 2147483647)
  %rgb = call i32 @lml_fb_get_pixel(ptr %fb, i32 6, i32 4)
  call void @lml_fb_blit_rgba_silhouette(ptr %fb, ptr @edge_rgba, i32 2, i32 1, i32 1, i32 1, i32 2, i32 9)
  %masked = call i32 @lml_fb_get_pixel(ptr %fb, i32 2, i32 1)
  %tint = call i32 @lml_fb_get_pixel(ptr %fb, i32 3, i32 1)
  %e = icmp eq i32 %edge, 8
  %f = icmp eq i32 %outside, 7
  %g = icmp eq i32 %oob, -1
  %h = icmp eq i32 %rgb, 66051
  %i = icmp eq i32 %masked, 66051
  %j = icmp eq i32 %tint, 9
  %ef = and i1 %e, %f
  %gh = and i1 %g, %h
  %ij = and i1 %i, %j
  %efgh = and i1 %ef, %gh
  %bounds = and i1 %efgh, %ij
  %bounds_ok = zext i1 %bounds to i32
  call void @lml_test_record(ptr @a_bounds, i32 %bounds_ok)
  ret void
}

@a_wide_mix = private constant [35 x i8] c"audio/wide_channel_mix_and_silence\00"

define internal void @mix_fill_half(ptr %ctx, ptr %out, i32 %nsmp, i32 %rate, i32 %ch) nounwind {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %ni, %loop ]
  %i64 = zext i32 %i to i64
  %p = getelementptr float, ptr %out, i64 %i64
  store float 0.5, ptr %p, align 4
  %ni = add i32 %i, 1
  %more = icmp slt i32 %ni, %nsmp
  br i1 %more, label %loop, label %done
done:
  ret void
}

define internal void @test_audio_wide_mix() nounwind {
entry:
  %buf = alloca [260 x i16], align 2
  ; Exercise the heap-backed channels > 256 path (260 channels, 1 frame).
  call void @lml_audio_mix_s16(ptr @mix_fill_half, ptr null, ptr %buf, i32 1, i32 48000, i32 260)
  %p0 = getelementptr [260 x i16], ptr %buf, i64 0, i64 0
  %p259 = getelementptr [260 x i16], ptr %buf, i64 0, i64 259
  %v0 = load i16, ptr %p0, align 2
  %v259 = load i16, ptr %p259, align 2
  ; Null mixer must zero-fill all 260 samples cleanly.
  call void @lml_audio_mix_s16(ptr null, ptr null, ptr %buf, i32 1, i32 48000, i32 260)
  %z0 = load i16, ptr %p0, align 2
  %z259 = load i16, ptr %p259, align 2
  %k0 = icmp eq i16 %v0, 16383
  %k1 = icmp eq i16 %v259, 16383
  %k2 = icmp eq i16 %z0, 0
  %k3 = icmp eq i16 %z259, 0
  %a0 = and i1 %k0, %k1
  %a1 = and i1 %k2, %k3
  %ok = and i1 %a0, %a1
  %rc = zext i1 %ok to i32
  call void @lml_test_record(ptr @a_wide_mix, i32 %rc)
  ret void
}

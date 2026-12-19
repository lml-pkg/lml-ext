; lml-ext/gfx -- Cross-platform zero-CRT/zero-libc window placement and rect math.
; Shared by lml-ext/win (Windows), Linux, and macOS desktop applications.

%struct.LmlRect = type { i32, i32, i32, i32 }
; 0: left, 1: top, 2: right, 3: bottom, 4: scale (float), 5: valid (i32)
%struct.LmlWorkArea = type { i32, i32, i32, i32, float, i32 }

declare i64 @llvm.smin.i64(i64, i64)
declare i64 @llvm.smax.i64(i64, i64)

; API: Test a point against the supplied integer rectangle. Use coordinates in the same space as the rectangle.
define dso_local i32 @lml_point_in_rect(i32 %x, i32 %y, ptr captures(none) %rect) nounwind memory(read) {
entry:
  %pl = getelementptr %struct.LmlRect, ptr %rect, i64 0, i32 0
  %pt = getelementptr %struct.LmlRect, ptr %rect, i64 0, i32 1
  %pr = getelementptr %struct.LmlRect, ptr %rect, i64 0, i32 2
  %pb = getelementptr %struct.LmlRect, ptr %rect, i64 0, i32 3
  %l = load i32, ptr %pl, align 4
  %t = load i32, ptr %pt, align 4
  %r = load i32, ptr %pr, align 4
  %b = load i32, ptr %pb, align 4
  %c1 = icmp sge i32 %x, %l
  %c2 = icmp slt i32 %x, %r
  %c3 = icmp sge i32 %y, %t
  %c4 = icmp slt i32 %y, %b
  %cx = and i1 %c1, %c2
  %cy = and i1 %c3, %c4
  %in = and i1 %cx, %cy
  %res = zext i1 %in to i32
  ret i32 %res
}

; Limit the symmetric margin to half the spare space on each axis.
; Anchor oversized popups at the beginning of the work area.
define internal i32 @place_axis(i64 %pos, i64 %start, i64 %end, i64 %size, i64 %margin) nounwind memory(none) {
entry:
  %extent = call i64 @llvm.smax.i64(i64 %size, i64 0)
  %last = sub i64 %end, %extent
  %space = sub i64 %last, %start
  %half = sdiv i64 %space, 2
  %limited = call i64 @llvm.smin.i64(i64 %margin, i64 %half)
  %pad = call i64 @llvm.smax.i64(i64 %limited, i64 0)
  %lo = add i64 %start, %pad
  %hi = sub i64 %last, %pad
  %bounded = call i64 @llvm.smin.i64(i64 %pos, i64 %hi)
  %result = call i64 @llvm.smax.i64(i64 %bounded, i64 %lo)
  %value = trunc i64 %result to i32
  ret i32 %value
}

; API: Adjust requested window origin against a work area and margin. Writes two coordinates and does not move the OS window.
define dso_local void @lml_place_shift_into(ptr captures(none) %wa, i32 %x, i32 %y, i32 %w, i32 %h, i32 %margin, ptr captures(none) %out_x, ptr captures(none) %out_y) nounwind {
entry:
  %x64 = sext i32 %x to i64
  %y64 = sext i32 %y to i64
  %w64 = sext i32 %w to i64
  %h64 = sext i32 %h to i64
  %margin64 = sext i32 %margin to i64
  call void @shift_into(ptr %wa, i64 %x64, i64 %y64, i64 %w64, i64 %h64, i64 %margin64, ptr %out_x, ptr %out_y)
  ret void
}

define internal void @shift_into(ptr captures(none) %wa, i64 %x, i64 %y, i64 %w, i64 %h, i64 %margin, ptr captures(none) %out_x, ptr captures(none) %out_y) nounwind {
entry:
  %pl = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 0
  %pt = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 1
  %pr = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 2
  %pb = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 3
  %wl = load i32, ptr %pl, align 4
  %wt = load i32, ptr %pt, align 4
  %wr = load i32, ptr %pr, align 4
  %wb = load i32, ptr %pb, align 4

  %wl64 = sext i32 %wl to i64
  %wr64 = sext i32 %wr to i64
  %wt64 = sext i32 %wt to i64
  %wb64 = sext i32 %wb to i64

  %rx = call i32 @place_axis(i64 %x, i64 %wl64, i64 %wr64, i64 %w, i64 %margin)
  %ry = call i32 @place_axis(i64 %y, i64 %wt64, i64 %wb64, i64 %h, i64 %margin)
  store i32 %rx, ptr %out_x, align 4
  store i32 %ry, ptr %out_y, align 4
  ret void
}

; API: Compute the centered window origin for the work area. Write x and y to separate slots; no OS operation.
define dso_local void @lml_place_center(ptr captures(none) %wa, i32 %w, i32 %h, ptr captures(none) %out_x, ptr captures(none) %out_y) nounwind {
entry:
  %pl = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 0
  %pt = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 1
  %pr = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 2
  %pb = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 3
  %wl = load i32, ptr %pl, align 4
  %wt = load i32, ptr %pt, align 4
  %wr = load i32, ptr %pr, align 4
  %wb = load i32, ptr %pb, align 4

  %wl64 = sext i32 %wl to i64
  %wr64 = sext i32 %wr to i64
  %wt64 = sext i32 %wt to i64
  %wb64 = sext i32 %wb to i64
  %w64 = sext i32 %w to i64
  %h64 = sext i32 %h to i64
  %aw = sub i64 %wr64, %wl64
  %ah = sub i64 %wb64, %wt64
  %dx0 = sub i64 %aw, %w64
  %dy0 = sub i64 %ah, %h64
  %dx = sdiv i64 %dx0, 2
  %dy = sdiv i64 %dy0, 2
  %x = add i64 %wl64, %dx
  %y = add i64 %wt64, %dy
  call void @shift_into(ptr %wa, i64 %x, i64 %y, i64 %w64, i64 %h64, i64 0, ptr %out_x, ptr %out_y)
  ret void
}

; API: Compute a window origin near an anchor with gap and margins. Output slots receive coordinates, not dimensions.
define dso_local void @lml_place_near_point(ptr captures(none) %wa, i32 %ax, i32 %ay, i32 %w, i32 %h, i32 %gap, i32 %margin, ptr captures(none) %out_x, ptr captures(none) %out_y) nounwind {
entry:
  %pt = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 1
  %pb = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 3
  %wt = load i32, ptr %pt, align 4
  %wb = load i32, ptr %pb, align 4

  %wt64 = sext i32 %wt to i64
  %wb64 = sext i32 %wb to i64
  %ax64 = sext i32 %ax to i64
  %ay64 = sext i32 %ay to i64
  %w64 = sext i32 %w to i64
  %h64 = sext i32 %h to i64
  %gap64 = sext i32 %gap to i64
  %margin64 = sext i32 %margin to i64
  %hw = sdiv i64 %w64, 2
  %x = sub i64 %ax64, %hw

  %y_below = add i64 %ay64, %gap64
  %bot_below = add i64 %y_below, %h64
  %lim_b = sub i64 %wb64, %margin64
  %fits_below = icmp sle i64 %bot_below, %lim_b
  %y_a0 = sub i64 %ay64, %gap64
  %y_above = sub i64 %y_a0, %h64
  %lim_t = add i64 %wt64, %margin64
  %fits_above = icmp sge i64 %y_above, %lim_t
  %room_above = sub i64 %ay64, %wt64
  %room_below = sub i64 %wb64, %ay64
  %prefer_above = icmp sgt i64 %room_above, %room_below
  %use_above = or i1 %fits_above, %prefer_above
  %fallback = select i1 %use_above, i64 %y_above, i64 %y_below
  %y_pick = select i1 %fits_below, i64 %y_below, i64 %fallback
  call void @shift_into(ptr %wa, i64 %x, i64 %y_pick, i64 %w64, i64 %h64, i64 %margin64, ptr %out_x, ptr %out_y)
  ret void
}

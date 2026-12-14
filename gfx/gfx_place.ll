; lml-ext/gfx -- Cross-platform zero-CRT/zero-libc window placement and rect math.
; Shared by lml-ext/win (Windows), Linux, and macOS desktop applications.

%struct.LmlRect = type { i32, i32, i32, i32 }
; 0: left, 1: top, 2: right, 3: bottom, 4: scale (float), 5: valid (i32)
%struct.LmlWorkArea = type { i32, i32, i32, i32, float, i32 }

declare i32 @lml_iclamp(i32, i32, i32)

define dso_local i32 @lml_point_in_rect(i32 %x, i32 %y, ptr captures(none) %rect) minsize optsize nounwind memory(read) {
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

define dso_local void @lml_place_shift_into(ptr captures(none) %wa, i32 %x, i32 %y, i32 %w, i32 %h, i32 %margin, ptr captures(none) %out_x, ptr captures(none) %out_y) minsize optsize nounwind {
entry:
  %pl = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 0
  %pt = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 1
  %pr = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 2
  %pb = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 3
  %wl = load i32, ptr %pl, align 4
  %wt = load i32, ptr %pt, align 4
  %wr = load i32, ptr %pr, align 4
  %wb = load i32, ptr %pb, align 4

  %min_x = add i32 %wl, %margin
  %rm = sub i32 %wr, %margin
  %max_x = sub i32 %rm, %w
  %x_fit = icmp sge i32 %max_x, %min_x
  %cx = call i32 @lml_iclamp(i32 %x, i32 %min_x, i32 %max_x)
  %rx = select i1 %x_fit, i32 %cx, i32 %min_x

  %min_y = add i32 %wt, %margin
  %bm = sub i32 %wb, %margin
  %max_y = sub i32 %bm, %h
  %y_fit = icmp sge i32 %max_y, %min_y
  %cy = call i32 @lml_iclamp(i32 %y, i32 %min_y, i32 %max_y)
  %ry = select i1 %y_fit, i32 %cy, i32 %min_y

  store i32 %rx, ptr %out_x, align 4
  store i32 %ry, ptr %out_y, align 4
  ret void
}

define dso_local void @lml_place_center(ptr captures(none) %wa, i32 %w, i32 %h, ptr captures(none) %out_x, ptr captures(none) %out_y) minsize optsize nounwind {
entry:
  %pl = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 0
  %pt = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 1
  %pr = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 2
  %pb = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 3
  %wl = load i32, ptr %pl, align 4
  %wt = load i32, ptr %pt, align 4
  %wr = load i32, ptr %pr, align 4
  %wb = load i32, ptr %pb, align 4

  %aw = sub i32 %wr, %wl
  %ah = sub i32 %wb, %wt
  %dx0 = sub i32 %aw, %w
  %dy0 = sub i32 %ah, %h
  %dx = sdiv i32 %dx0, 2
  %dy = sdiv i32 %dy0, 2
  %x = add i32 %wl, %dx
  %y = add i32 %wt, %dy
  call void @lml_place_shift_into(ptr %wa, i32 %x, i32 %y, i32 %w, i32 %h, i32 0, ptr %out_x, ptr %out_y)
  ret void
}

define dso_local void @lml_place_near_point(ptr captures(none) %wa, i32 %ax, i32 %ay, i32 %w, i32 %h, i32 %gap, i32 %margin, ptr captures(none) %out_x, ptr captures(none) %out_y) minsize optsize nounwind {
entry:
  %pt = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 1
  %pb = getelementptr %struct.LmlWorkArea, ptr %wa, i64 0, i32 3
  %wt = load i32, ptr %pt, align 4
  %wb = load i32, ptr %pb, align 4

  %hw = sdiv i32 %w, 2
  %x = sub i32 %ax, %hw

  %y_below = add i32 %ay, %gap
  %bot_below = add i32 %y_below, %h
  %lim_b = sub i32 %wb, %margin
  %fits_below = icmp sle i32 %bot_below, %lim_b
  br i1 %fits_below, label %use_below, label %try_above
use_below:
  call void @lml_place_shift_into(ptr %wa, i32 %x, i32 %y_below, i32 %w, i32 %h, i32 %margin, ptr %out_x, ptr %out_y)
  ret void
try_above:
  %y_a0 = sub i32 %ay, %gap
  %y_above = sub i32 %y_a0, %h
  %lim_t = add i32 %wt, %margin
  %fits_above = icmp sge i32 %y_above, %lim_t
  br i1 %fits_above, label %use_above, label %pick_more
use_above:
  call void @lml_place_shift_into(ptr %wa, i32 %x, i32 %y_above, i32 %w, i32 %h, i32 %margin, ptr %out_x, ptr %out_y)
  ret void
pick_more:
  %room_above = sub i32 %ay, %wt
  %room_below = sub i32 %wb, %ay
  %prefer_above = icmp sgt i32 %room_above, %room_below
  %y_pick = select i1 %prefer_above, i32 %y_above, i32 %y_below
  call void @lml_place_shift_into(ptr %wa, i32 %x, i32 %y_pick, i32 %w, i32 %h, i32 %margin, ptr %out_x, ptr %out_y)
  ret void
}

; Clipped XRGB8888 drawing, independent of the palette and PNG writer.

%struct.LmlIVec2 = type { i32, i32 }
%struct.LmlClipRect = type { i32, i32, i32, i32 }
%struct.LmlFrameBuffer = type { i32, i32, ptr, i32, %struct.LmlClipRect }

declare ptr @lml_alloc(i64) nounwind
declare ptr @lml_alloc_zero(i64) nounwind
declare ptr @lml_realloc(ptr, i64) nounwind
declare void @lml_free(ptr) nounwind
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1 immarg)
declare i32 @lml_round_f32_to_i32_saturating(float) nounwind memory(none)

@bayer_4x4 = private constant [16 x i8] [
  i8 0,  i8 8,  i8 2,  i8 10,
  i8 12, i8 4,  i8 14, i8 6,
  i8 3,  i8 11, i8 1,  i8 9,
  i8 15, i8 7,  i8 13, i8 5
], align 1

define internal i32 @fb_abs_i32(i32 %v) nounwind memory(none) {
entry:
  %neg = sub i32 0, %v
  %is_neg = icmp slt i32 %v, 0
  %out = select i1 %is_neg, i32 %neg, i32 %v
  ret i32 %out
}

define internal void @fb_i32_sift_down(ptr captures(none) %arr, i32 %start, i32 %end_excl) nounwind memory(argmem: readwrite) {
entry:
  br label %loop
loop:
  %root = phi i32 [ %start, %entry ], [ %swap_idx, %do_swap ]
  %r2 = shl i32 %root, 1
  %left = add i32 %r2, 1
  %has_left = icmp slt i32 %left, %end_excl
  br i1 %has_left, label %chk_left, label %done
chk_left:
  %r64 = sext i32 %root to i64
  %l64 = sext i32 %left to i64
  %pr = getelementptr i32, ptr %arr, i64 %r64
  %pl = getelementptr i32, ptr %arr, i64 %l64
  %vr = load i32, ptr %pr, align 4
  %vl = load i32, ptr %pl, align 4
  %l_gt = icmp sgt i32 %vl, %vr
  %best0 = select i1 %l_gt, i32 %left, i32 %root
  %vbest0 = select i1 %l_gt, i32 %vl, i32 %vr
  %right = add i32 %left, 1
  %has_right = icmp slt i32 %right, %end_excl
  br i1 %has_right, label %chk_right, label %chk_swap
chk_right:
  %rg64 = sext i32 %right to i64
  %prg = getelementptr i32, ptr %arr, i64 %rg64
  %vrg = load i32, ptr %prg, align 4
  %rg_gt = icmp sgt i32 %vrg, %vbest0
  %best1 = select i1 %rg_gt, i32 %right, i32 %best0
  %vbest1 = select i1 %rg_gt, i32 %vrg, i32 %vbest0
  br label %chk_swap
chk_swap:
  %swap_idx = phi i32 [ %best0, %chk_left ], [ %best1, %chk_right ]
  %vswap = phi i32 [ %vbest0, %chk_left ], [ %vbest1, %chk_right ]
  %same = icmp eq i32 %swap_idx, %root
  br i1 %same, label %done, label %do_swap
do_swap:
  %s64 = sext i32 %swap_idx to i64
  %ps = getelementptr i32, ptr %arr, i64 %s64
  store i32 %vswap, ptr %pr, align 4
  store i32 %vr, ptr %ps, align 4
  br label %loop
done:
  ret void
}

define internal void @fb_i32_heapsort(ptr captures(none) %arr, i32 %n) nounwind memory(argmem: readwrite) {
entry:
  %le1 = icmp sle i32 %n, 1
  br i1 %le1, label %done, label %build_init
build_init:
  %half = sdiv i32 %n, 2
  %s0 = sub i32 %half, 1
  br label %build_loop
build_loop:
  %s = phi i32 [ %s0, %build_init ], [ %sn, %build_loop ]
  call void @fb_i32_sift_down(ptr %arr, i32 %s, i32 %n)
  %sn = sub i32 %s, 1
  %bmore = icmp sge i32 %sn, 0
  br i1 %bmore, label %build_loop, label %sort_init
sort_init:
  %e0 = sub i32 %n, 1
  br label %sort_loop
sort_loop:
  %end = phi i32 [ %e0, %sort_init ], [ %en, %sort_loop ]
  %e64 = sext i32 %end to i64
  %pe = getelementptr i32, ptr %arr, i64 %e64
  %v0 = load i32, ptr %arr, align 4
  %ve = load i32, ptr %pe, align 4
  store i32 %ve, ptr %arr, align 4
  store i32 %v0, ptr %pe, align 4
  call void @fb_i32_sift_down(ptr %arr, i32 0, i32 %end)
  %en = sub i32 %end, 1
  %smore = icmp sgt i32 %en, 0
  br i1 %smore, label %sort_loop, label %done
done:
  ret void
}

; API: Intersect two half-open rectangles in pixel coordinates, clamping empty extents to zero.
define dso_local %struct.LmlClipRect @lml_clip_intersect(%struct.LmlClipRect %a, %struct.LmlClipRect %b) nounwind memory(none) {
entry:
  %ax = extractvalue %struct.LmlClipRect %a, 0
  %ay = extractvalue %struct.LmlClipRect %a, 1
  %aw = extractvalue %struct.LmlClipRect %a, 2
  %ah = extractvalue %struct.LmlClipRect %a, 3
  %bx = extractvalue %struct.LmlClipRect %b, 0
  %by = extractvalue %struct.LmlClipRect %b, 1
  %bw = extractvalue %struct.LmlClipRect %b, 2
  %bh = extractvalue %struct.LmlClipRect %b, 3

  %aw_pos = icmp sgt i32 %aw, 0
  %aw0 = select i1 %aw_pos, i32 %aw, i32 0
  %ah_pos = icmp sgt i32 %ah, 0
  %ah0 = select i1 %ah_pos, i32 %ah, i32 0
  %bw_pos = icmp sgt i32 %bw, 0
  %bw0 = select i1 %bw_pos, i32 %bw, i32 0
  %bh_pos = icmp sgt i32 %bh, 0
  %bh0 = select i1 %bh_pos, i32 %bh, i32 0

  %x0_gt = icmp sgt i32 %ax, %bx
  %x0 = select i1 %x0_gt, i32 %ax, i32 %bx
  %y0_gt = icmp sgt i32 %ay, %by
  %y0 = select i1 %y0_gt, i32 %ay, i32 %by

  %ax1 = add i32 %ax, %aw0
  %bx1 = add i32 %bx, %bw0
  %x1_lt = icmp slt i32 %ax1, %bx1
  %x1 = select i1 %x1_lt, i32 %ax1, i32 %bx1

  %ay1 = add i32 %ay, %ah0
  %by1 = add i32 %by, %bh0
  %y1_lt = icmp slt i32 %ay1, %by1
  %y1 = select i1 %y1_lt, i32 %ay1, i32 %by1

  %dw = sub i32 %x1, %x0
  %dw_pos = icmp sgt i32 %dw, 0
  %rw = select i1 %dw_pos, i32 %dw, i32 0

  %dh = sub i32 %y1, %y0
  %dh_pos = icmp sgt i32 %dh, 0
  %rh = select i1 %dh_pos, i32 %dh, i32 0

  %r0 = insertvalue %struct.LmlClipRect poison, i32 %x0, 0
  %r1 = insertvalue %struct.LmlClipRect %r0, i32 %y0, 1
  %r2 = insertvalue %struct.LmlClipRect %r1, i32 %rw, 2
  %r3 = insertvalue %struct.LmlClipRect %r2, i32 %rh, 3
  ret %struct.LmlClipRect %r3
}

; API: Initialize fresh LmlFrameBuffer storage and allocate zeroed XRGB pixels. Free once after use.
define dso_local void @lml_fb_init(ptr captures(none) %fb, i32 %w, i32 %h) nounwind {
entry:
  %w_lt1 = icmp slt i32 %w, 1
  %ew = select i1 %w_lt1, i32 1, i32 %w
  %h_lt1 = icmp slt i32 %h, 1
  %eh = select i1 %h_lt1, i32 1, i32 %h
  %w64 = zext i32 %ew to i64
  %h64 = zext i32 %eh to i64
  %npix64 = mul i64 %w64, %h64
  %pw = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 0
  %ph = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 1
  %pp = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 2
  %pc = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 3
  %pcl = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 4
  %too_large = icmp ugt i64 %npix64, 2147483647
  br i1 %too_large, label %init_fail, label %allocate
allocate:
  %bytes = shl i64 %npix64, 2
  %pix = call ptr @lml_alloc_zero(i64 %bytes)
  %oom = icmp eq ptr %pix, null
  br i1 %oom, label %init_fail, label %init_ok
init_fail:
  store i32 0, ptr %pw, align 4
  store i32 0, ptr %ph, align 4
  store ptr null, ptr %pp, align 8
  store i32 0, ptr %pc, align 4
  store %struct.LmlClipRect zeroinitializer, ptr %pcl, align 4
  ret void
init_ok:
  %npix32 = trunc i64 %npix64 to i32
  store i32 %ew, ptr %pw, align 4
  store i32 %eh, ptr %ph, align 4
  store ptr %pix, ptr %pp, align 8
  store i32 %npix32, ptr %pc, align 4
  %c0 = insertvalue %struct.LmlClipRect poison, i32 0, 0
  %c1 = insertvalue %struct.LmlClipRect %c0, i32 0, 1
  %c2 = insertvalue %struct.LmlClipRect %c1, i32 %ew, 2
  %c3 = insertvalue %struct.LmlClipRect %c2, i32 %eh, 3
  store %struct.LmlClipRect %c3, ptr %pcl, align 4
  ret void
}

; API: Release the pixel allocation and clear the framebuffer fields.
define dso_local void @lml_fb_free(ptr captures(none) %fb) nounwind {
entry:
  %pw = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 0
  %ph = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 1
  %pp = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 2
  %pc = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 3
  %pcl = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 4
  %pix = load ptr, ptr %pp, align 8
  %has = icmp ne ptr %pix, null
  br i1 %has, label %do_free, label %zero_fb
do_free:
  call void @lml_free(ptr %pix)
  br label %zero_fb
zero_fb:
  store i32 0, ptr %pw, align 4
  store i32 0, ptr %ph, align 4
  store ptr null, ptr %pp, align 8
  store i32 0, ptr %pc, align 4
  store %struct.LmlClipRect zeroinitializer, ptr %pcl, align 4
  ret void
}

; API: Resize an initialized framebuffer and reset its clip. Pixel storage can move.
define dso_local void @lml_fb_resize(ptr captures(none) %fb, i32 %w, i32 %h) nounwind {
entry:
  %w_lt1 = icmp slt i32 %w, 1
  %ew = select i1 %w_lt1, i32 1, i32 %w
  %h_lt1 = icmp slt i32 %h, 1
  %eh = select i1 %h_lt1, i32 1, i32 %h
  %pw = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 0
  %ph = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 1
  %pp = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 2
  %pc = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 3
  %pcl = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 4
  %old_w = load i32, ptr %pw, align 4
  %old_h = load i32, ptr %ph, align 4
  %dw = icmp ne i32 %old_w, %ew
  %dh = icmp ne i32 %old_h, %eh
  %changed = or i1 %dw, %dh
  br i1 %changed, label %do_resize, label %reset_clip

do_resize:
  %ow_pos = icmp sgt i32 %old_w, 0
  %ow0 = select i1 %ow_pos, i32 %old_w, i32 0
  %oh_pos = icmp sgt i32 %old_h, 0
  %oh0 = select i1 %oh_pos, i32 %old_h, i32 0
  %ow64 = zext i32 %ow0 to i64
  %oh64 = zext i32 %oh0 to i64
  %old_len = mul i64 %ow64, %oh64
  %ew64 = zext i32 %ew to i64
  %eh64 = zext i32 %eh to i64
  %new_len = mul i64 %ew64, %eh64
  %too_large = icmp ugt i64 %new_len, 2147483647
  br i1 %too_large, label %ret_done, label %check_capacity
check_capacity:
  %old_pix = load ptr, ptr %pp, align 8
  %old_cap = load i32, ptr %pc, align 4
  %old_cap64 = zext i32 %old_cap to i64
  %null_pix = icmp eq ptr %old_pix, null
  %need_alloc = icmp ugt i64 %new_len, %old_cap64
  %must_grow = or i1 %null_pix, %need_alloc
  br i1 %must_grow, label %grow_buf, label %chk_zero_tail

grow_buf:
  %new_bytes = shl i64 %new_len, 2
  br i1 %null_pix, label %fresh_alloc, label %do_realloc

fresh_alloc:
  %fpix = call ptr @lml_alloc_zero(i64 %new_bytes)
  %foom = icmp eq ptr %fpix, null
  br i1 %foom, label %ret_done, label %store_fresh

store_fresh:
  %nc32_f = trunc i64 %new_len to i32
  store ptr %fpix, ptr %pp, align 8
  store i32 %nc32_f, ptr %pc, align 4
  store i32 %ew, ptr %pw, align 4
  store i32 %eh, ptr %ph, align 4
  br label %reset_clip

do_realloc:
  %rpix = call ptr @lml_realloc(ptr %old_pix, i64 %new_bytes)
  %room = icmp eq ptr %rpix, null
  br i1 %room, label %ret_done, label %store_realloc

store_realloc:
  %nc32_r = trunc i64 %new_len to i32
  store ptr %rpix, ptr %pp, align 8
  store i32 %nc32_r, ptr %pc, align 4
  br label %chk_zero_tail

chk_zero_tail:
  %cur_pix = phi ptr [ %old_pix, %check_capacity ], [ %rpix, %store_realloc ]
  store i32 %ew, ptr %pw, align 4
  store i32 %eh, ptr %ph, align 4
  %grew = icmp ugt i64 %new_len, %old_len
  br i1 %grew, label %zero_tail, label %reset_clip

zero_tail:
  %tail_n = sub i64 %new_len, %old_len
  %tail_bytes = shl i64 %tail_n, 2
  %tail_ptr = getelementptr i32, ptr %cur_pix, i64 %old_len
  call void @llvm.memset.p0.i8.i64(ptr %tail_ptr, i8 0, i64 %tail_bytes, i1 false)
  br label %reset_clip

reset_clip:
  %c0 = insertvalue %struct.LmlClipRect poison, i32 0, 0
  %c1 = insertvalue %struct.LmlClipRect %c0, i32 0, 1
  %c2 = insertvalue %struct.LmlClipRect %c1, i32 %ew, 2
  %c3 = insertvalue %struct.LmlClipRect %c2, i32 %eh, 3
  store %struct.LmlClipRect %c3, ptr %pcl, align 4
  br label %ret_done

ret_done:
  ret void
}

; API: Limit subsequent drawing to the intersection with a pixel rectangle. Pass null to reset.
define dso_local void @lml_fb_set_clip(ptr captures(none) %fb, ptr captures(address_is_null) %rect_or_null) nounwind {
entry:
  %pw = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 0
  %ph = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 1
  %pcl = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 4
  %w = load i32, ptr %pw, align 4
  %h = load i32, ptr %ph, align 4
  %f0 = insertvalue %struct.LmlClipRect poison, i32 0, 0
  %f1 = insertvalue %struct.LmlClipRect %f0, i32 0, 1
  %f2 = insertvalue %struct.LmlClipRect %f1, i32 %w, 2
  %f3 = insertvalue %struct.LmlClipRect %f2, i32 %h, 3
  %is_null = icmp eq ptr %rect_or_null, null
  br i1 %is_null, label %use_full, label %do_inter
use_full:
  store %struct.LmlClipRect %f3, ptr %pcl, align 4
  ret void
do_inter:
  %r = load %struct.LmlClipRect, ptr %rect_or_null, align 4
  %inter = call %struct.LmlClipRect @lml_clip_intersect(%struct.LmlClipRect %f3, %struct.LmlClipRect %r)
  store %struct.LmlClipRect %inter, ptr %pcl, align 4
  ret void
}

; API: Overwrite the entire pixel storage with a packed XRGB value, ignoring clipping.
define dso_local void @lml_fb_clear(ptr captures(none) %fb, i32 %xrgb) nounwind {
entry:
  %pw = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 0
  %ph = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 1
  %pp = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 2
  %w = load i32, ptr %pw, align 4
  %h = load i32, ptr %ph, align 4
  %pix = load ptr, ptr %pp, align 8
  %bw = icmp sle i32 %w, 0
  %bh = icmp sle i32 %h, 0
  %bn = icmp eq ptr %pix, null
  %b0 = or i1 %bw, %bh
  %bad = or i1 %b0, %bn
  br i1 %bad, label %done, label %prep
prep:
  %px = and i32 %xrgb, 16777215
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %n = mul i64 %w64, %h64
  br label %loop
loop:
  %i = phi i64 [ 0, %prep ], [ %ni, %loop ]
  %p = getelementptr i32, ptr %pix, i64 %i
  store i32 %px, ptr %p, align 4
  %ni = add nuw i64 %i, 1
  %more = icmp ult i64 %ni, %n
  br i1 %more, label %loop, label %done
done:
  ret void
}

; API: Set a single in-bounds pixel inside the current clip.
define dso_local void @lml_fb_put_pixel(ptr captures(none) %fb, i32 %x, i32 %y, i32 %xrgb) nounwind {
entry:
  %pcl = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 4
  %cxp = getelementptr %struct.LmlClipRect, ptr %pcl, i64 0, i32 0
  %cyp = getelementptr %struct.LmlClipRect, ptr %pcl, i64 0, i32 1
  %cwp = getelementptr %struct.LmlClipRect, ptr %pcl, i64 0, i32 2
  %chp = getelementptr %struct.LmlClipRect, ptr %pcl, i64 0, i32 3
  %cx = load i32, ptr %cxp, align 4
  %cy = load i32, ptr %cyp, align 4
  %cw = load i32, ptr %cwp, align 4
  %ch = load i32, ptr %chp, align 4
  %cx1 = add i32 %cx, %cw
  %cy1 = add i32 %cy, %ch
  %ok_x0 = icmp sge i32 %x, %cx
  %ok_y0 = icmp sge i32 %y, %cy
  %ok_x1 = icmp slt i32 %x, %cx1
  %ok_y1 = icmp slt i32 %y, %cy1
  %ok0 = and i1 %ok_x0, %ok_y0
  %ok1 = and i1 %ok_x1, %ok_y1
  %in = and i1 %ok0, %ok1
  br i1 %in, label %write_px, label %done
write_px:
  %pp = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 2
  %pix = load ptr, ptr %pp, align 8
  %has = icmp ne ptr %pix, null
  br i1 %has, label %do_store, label %done
do_store:
  %pw = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 0
  %w = load i32, ptr %pw, align 4
  %y64 = zext i32 %y to i64
  %w64 = zext i32 %w to i64
  %x64 = zext i32 %x to i64
  %row = mul i64 %y64, %w64
  %idx = add i64 %row, %x64
  %dst = getelementptr i32, ptr %pix, i64 %idx
  %px = and i32 %xrgb, 16777215
  store i32 %px, ptr %dst, align 4
  br label %done
done:
  ret void
}

; API: Read an XRGB pixel by coordinates, returning zero outside the framebuffer.
define dso_local i32 @lml_fb_get_pixel(ptr captures(none) %fb, i32 %x, i32 %y) nounwind memory(read) {
entry:
  %pw = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 0
  %ph = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 1
  %w = load i32, ptr %pw, align 4
  %h = load i32, ptr %ph, align 4
  %xlo = icmp slt i32 %x, 0
  %ylo = icmp slt i32 %y, 0
  %xhi = icmp sge i32 %x, %w
  %yhi = icmp sge i32 %y, %h
  %b0 = or i1 %xlo, %ylo
  %b1 = or i1 %xhi, %yhi
  %oob = or i1 %b0, %b1
  br i1 %oob, label %ret_none, label %load_px
ret_none:
  ret i32 -1
load_px:
  %pp = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 2
  %pix = load ptr, ptr %pp, align 8
  %is_null = icmp eq ptr %pix, null
  br i1 %is_null, label %ret_none, label %read_ok
read_ok:
  %y64 = zext i32 %y to i64
  %w64 = zext i32 %w to i64
  %x64 = zext i32 %x to i64
  %row = mul i64 %y64, %w64
  %idx = add i64 %row, %x64
  %sp = getelementptr i32, ptr %pix, i64 %idx
  %v = load i32, ptr %sp, align 4
  %out = and i32 %v, 16777215
  ret i32 %out
}

; API: Paint a clipped rectangle specified by origin and positive extents.
define dso_local void @lml_fb_fill_rect(ptr captures(none) %fb, i32 %x, i32 %y, i32 %w, i32 %h, i32 %xrgb) nounwind {
entry:
  %pcl = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 4
  %clip = load %struct.LmlClipRect, ptr %pcl, align 4
  %r0 = insertvalue %struct.LmlClipRect poison, i32 %x, 0
  %r1 = insertvalue %struct.LmlClipRect %r0, i32 %y, 1
  %r2 = insertvalue %struct.LmlClipRect %r1, i32 %w, 2
  %r3 = insertvalue %struct.LmlClipRect %r2, i32 %h, 3
  %vis = call %struct.LmlClipRect @lml_clip_intersect(%struct.LmlClipRect %clip, %struct.LmlClipRect %r3)
  %vx = extractvalue %struct.LmlClipRect %vis, 0
  %vy = extractvalue %struct.LmlClipRect %vis, 1
  %vw = extractvalue %struct.LmlClipRect %vis, 2
  %vh = extractvalue %struct.LmlClipRect %vis, 3
  %ew = icmp sle i32 %vw, 0
  %eh = icmp sle i32 %vh, 0
  %emp = or i1 %ew, %eh
  br i1 %emp, label %done, label %prep
prep:
  %pp = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 2
  %pix = load ptr, ptr %pp, align 8
  %is_null = icmp eq ptr %pix, null
  br i1 %is_null, label %done, label %setup
setup:
  %pw = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 0
  %stride32 = load i32, ptr %pw, align 4
  %stride = zext i32 %stride32 to i64
  %px = and i32 %xrgb, 16777215
  %vy_end = add i32 %vy, %vh
  %vx_end = add i32 %vx, %vw
  br label %row_loop
row_loop:
  %row = phi i32 [ %vy, %setup ], [ %row_n, %row_next ]
  %row64 = zext i32 %row to i64
  %row_off = mul i64 %row64, %stride
  br label %col_loop
col_loop:
  %col = phi i32 [ %vx, %row_loop ], [ %col_n, %col_loop ]
  %col64 = zext i32 %col to i64
  %idx = add i64 %row_off, %col64
  %dst = getelementptr i32, ptr %pix, i64 %idx
  store i32 %px, ptr %dst, align 4
  %col_n = add i32 %col, 1
  %cmore = icmp slt i32 %col_n, %vx_end
  br i1 %cmore, label %col_loop, label %row_next
row_next:
  %row_n = add i32 %row, 1
  %rmore = icmp slt i32 %row_n, %vy_end
  br i1 %rmore, label %row_loop, label %done
done:
  ret void
}

; API: Paint alternate pixels of a clipped rectangle, leaving remaining pixels untouched.
define dso_local void @lml_fb_fill_rect_checker(ptr captures(none) %fb, i32 %x, i32 %y, i32 %w, i32 %h, i32 %xrgb) nounwind {
entry:
  %pcl = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 4
  %clip = load %struct.LmlClipRect, ptr %pcl, align 4
  %r0 = insertvalue %struct.LmlClipRect poison, i32 %x, 0
  %r1 = insertvalue %struct.LmlClipRect %r0, i32 %y, 1
  %r2 = insertvalue %struct.LmlClipRect %r1, i32 %w, 2
  %r3 = insertvalue %struct.LmlClipRect %r2, i32 %h, 3
  %vis = call %struct.LmlClipRect @lml_clip_intersect(%struct.LmlClipRect %clip, %struct.LmlClipRect %r3)
  %vx = extractvalue %struct.LmlClipRect %vis, 0
  %vy = extractvalue %struct.LmlClipRect %vis, 1
  %vw = extractvalue %struct.LmlClipRect %vis, 2
  %vh = extractvalue %struct.LmlClipRect %vis, 3
  %ew = icmp sle i32 %vw, 0
  %eh = icmp sle i32 %vh, 0
  %emp = or i1 %ew, %eh
  br i1 %emp, label %done, label %prep
prep:
  %pp = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 2
  %pix = load ptr, ptr %pp, align 8
  %is_null = icmp eq ptr %pix, null
  br i1 %is_null, label %done, label %setup
setup:
  %pw = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 0
  %stride32 = load i32, ptr %pw, align 4
  %stride = zext i32 %stride32 to i64
  %px = and i32 %xrgb, 16777215
  %vy_end = add i32 %vy, %vh
  %vx_end = add i32 %vx, %vw
  br label %row_loop
row_loop:
  %row = phi i32 [ %vy, %setup ], [ %row_n, %row_next ]
  %row64 = zext i32 %row to i64
  %row_off = mul i64 %row64, %stride
  br label %col_loop
col_loop:
  %col = phi i32 [ %vx, %row_loop ], [ %col_n, %col_next ]
  %sum = add i32 %col, %row
  %odd = and i32 %sum, 1
  %even = icmp eq i32 %odd, 0
  br i1 %even, label %put, label %col_next
put:
  %col64 = zext i32 %col to i64
  %idx = add i64 %row_off, %col64
  %dst = getelementptr i32, ptr %pix, i64 %idx
  store i32 %px, ptr %dst, align 4
  br label %col_next
col_next:
  %col_n = add i32 %col, 1
  %cmore = icmp slt i32 %col_n, %vx_end
  br i1 %cmore, label %col_loop, label %row_next
row_next:
  %row_n = add i32 %row, 1
  %rmore = icmp slt i32 %row_n, %vy_end
  br i1 %rmore, label %row_loop, label %done
done:
  ret void
}

; API: Fill a clipped rectangle using a 4 by 4 ordered threshold matrix, blend in [0,1] and phase offset.
define dso_local void @lml_fb_fill_rect_dither(ptr captures(none) %fb, i32 %x, i32 %y, i32 %w, i32 %h, i32 %a_xrgb, i32 %b_xrgb, float %t, i32 %ox, i32 %oy) nounwind {
entry:
  %pcl = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 4
  %clip = load %struct.LmlClipRect, ptr %pcl, align 4
  %r0 = insertvalue %struct.LmlClipRect poison, i32 %x, 0
  %r1 = insertvalue %struct.LmlClipRect %r0, i32 %y, 1
  %r2 = insertvalue %struct.LmlClipRect %r1, i32 %w, 2
  %r3 = insertvalue %struct.LmlClipRect %r2, i32 %h, 3
  %vis = call %struct.LmlClipRect @lml_clip_intersect(%struct.LmlClipRect %clip, %struct.LmlClipRect %r3)
  %vx = extractvalue %struct.LmlClipRect %vis, 0
  %vy = extractvalue %struct.LmlClipRect %vis, 1
  %vw = extractvalue %struct.LmlClipRect %vis, 2
  %vh = extractvalue %struct.LmlClipRect %vis, 3
  %ew = icmp sle i32 %vw, 0
  %eh = icmp sle i32 %vh, 0
  %emp = or i1 %ew, %eh
  br i1 %emp, label %done, label %prep
prep:
  %pp = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 2
  %pix = load ptr, ptr %pp, align 8
  %is_null = icmp eq ptr %pix, null
  br i1 %is_null, label %done, label %setup
setup:
  %pw = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 0
  %stride32 = load i32, ptr %pw, align 4
  %stride = zext i32 %stride32 to i64
  %pa = and i32 %a_xrgb, 16777215
  %pb = and i32 %b_xrgb, 16777215
  %vy_end = add i32 %vy, %vh
  %vx_end = add i32 %vx, %vw
  br label %row_loop
row_loop:
  %row = phi i32 [ %vy, %setup ], [ %row_n, %row_next ]
  %row64 = zext i32 %row to i64
  %row_off = mul i64 %row64, %stride
  %ry0 = sub i32 %row, %oy
  %py = and i32 %ry0, 3
  %py4 = shl i32 %py, 2
  br label %col_loop
col_loop:
  %col = phi i32 [ %vx, %row_loop ], [ %col_n, %col_loop ]
  %rx0 = sub i32 %col, %ox
  %px_x = and i32 %rx0, 3
  %k = add nuw i32 %px_x, %py4
  %k64 = zext i32 %k to i64
  %bp = getelementptr [16 x i8], ptr @bayer_4x4, i64 0, i64 %k64
  %bv = load i8, ptr %bp, align 1
  %bf = uitofp i8 %bv to float
  %bhalf = fadd float %bf, 0.5
  %thresh = fdiv float %bhalf, 16.0
  %use_b = fcmp ogt float %t, %thresh
  %out_c = select i1 %use_b, i32 %pb, i32 %pa
  %col64 = zext i32 %col to i64
  %idx = add i64 %row_off, %col64
  %dst = getelementptr i32, ptr %pix, i64 %idx
  store i32 %out_c, ptr %dst, align 4
  %col_n = add i32 %col, 1
  %cmore = icmp slt i32 %col_n, %vx_end
  br i1 %cmore, label %col_loop, label %row_next
row_next:
  %row_n = add i32 %row, 1
  %rmore = icmp slt i32 %row_n, %vy_end
  br i1 %rmore, label %row_loop, label %done
done:
  ret void
}

; API: Draw a clipped horizontal run starting at x,y with a positive pixel count.
define dso_local void @lml_fb_draw_hline(ptr captures(none) %fb, i32 %x, i32 %y, i32 %len, i32 %xrgb) nounwind {
entry:
  %pos = icmp sgt i32 %len, 0
  br i1 %pos, label %draw, label %done
draw:
  call void @lml_fb_fill_rect(ptr %fb, i32 %x, i32 %y, i32 %len, i32 1, i32 %xrgb)
  br label %done
done:
  ret void
}

; API: Draw a clipped vertical run starting at x,y with a positive pixel count.
define dso_local void @lml_fb_draw_vline(ptr captures(none) %fb, i32 %x, i32 %y, i32 %len, i32 %xrgb) nounwind {
entry:
  %pos = icmp sgt i32 %len, 0
  br i1 %pos, label %draw, label %done
draw:
  call void @lml_fb_fill_rect(ptr %fb, i32 %x, i32 %y, i32 1, i32 %len, i32 %xrgb)
  br label %done
done:
  ret void
}

; API: Stroke the inside edge of a rectangle with a one pixel line.
define dso_local void @lml_fb_draw_rect_outline(ptr captures(none) %fb, i32 %x, i32 %y, i32 %w, i32 %h, i32 %xrgb) nounwind {
entry:
  %bw = icmp sle i32 %w, 0
  %bh = icmp sle i32 %h, 0
  %bad = or i1 %bw, %bh
  br i1 %bad, label %done, label %top
top:
  call void @lml_fb_draw_hline(ptr %fb, i32 %x, i32 %y, i32 %w, i32 %xrgb)
  %hgt1 = icmp sgt i32 %h, 1
  br i1 %hgt1, label %sides, label %done
sides:
  %ybot0 = add i32 %y, %h
  %ybot = sub i32 %ybot0, 1
  call void @lml_fb_draw_hline(ptr %fb, i32 %x, i32 %ybot, i32 %w, i32 %xrgb)
  call void @lml_fb_draw_vline(ptr %fb, i32 %x, i32 %y, i32 %h, i32 %xrgb)
  %wgt1 = icmp sgt i32 %w, 1
  br i1 %wgt1, label %right, label %done
right:
  %xr0 = add i32 %x, %w
  %xr = sub i32 %xr0, 1
  call void @lml_fb_draw_vline(ptr %fb, i32 %xr, i32 %y, i32 %h, i32 %xrgb)
  br label %done
done:
  ret void
}

; API: Draw a clipped integer segment including both endpoints.
define dso_local void @lml_fb_draw_line(ptr captures(none) %fb, i32 %x0, i32 %y0, i32 %x1, i32 %y1, i32 %xrgb) nounwind {
entry:
  %dx0 = sub i32 %x1, %x0
  %dx = call i32 @fb_abs_i32(i32 %dx0)
  %dy0 = sub i32 %y1, %y0
  %ady = call i32 @fb_abs_i32(i32 %dy0)
  %dy = sub i32 0, %ady
  %lt_x = icmp slt i32 %x0, %x1
  %sx = select i1 %lt_x, i32 1, i32 -1
  %lt_y = icmp slt i32 %y0, %y1
  %sy = select i1 %lt_y, i32 1, i32 -1
  %err0 = add i32 %dx, %dy
  br label %loop
loop:
  %x = phi i32 [ %x0, %entry ], [ %xn, %step ]
  %y = phi i32 [ %y0, %entry ], [ %yn, %step ]
  %err = phi i32 [ %err0, %entry ], [ %err2, %step ]
  call void @lml_fb_put_pixel(ptr %fb, i32 %x, i32 %y, i32 %xrgb)
  %ex = icmp eq i32 %x, %x1
  %ey = icmp eq i32 %y, %y1
  %at_end = and i1 %ex, %ey
  br i1 %at_end, label %done, label %step
step:
  %e2 = shl i32 %err, 1
  %ge_dy = icmp sge i32 %e2, %dy
  %err_dy = add i32 %err, %dy
  %x_sx = add i32 %x, %sx
  %err1 = select i1 %ge_dy, i32 %err_dy, i32 %err
  %xn = select i1 %ge_dy, i32 %x_sx, i32 %x
  %le_dx = icmp sle i32 %e2, %dx
  %err_dx = add i32 %err1, %dx
  %y_sy = add i32 %y, %sy
  %err2 = select i1 %le_dx, i32 %err_dx, i32 %err1
  %yn = select i1 %le_dx, i32 %y_sy, i32 %y
  br label %loop
done:
  ret void
}

; API: Draw a clipped segment alternating positive on and off pixel counts.
define dso_local void @lml_fb_draw_line_dashed(ptr captures(none) %fb, i32 %x0, i32 %y0, i32 %x1, i32 %y1, i32 %on, i32 %off, i32 %xrgb) nounwind {
entry:
  %on_lt1 = icmp slt i32 %on, 1
  %on1 = select i1 %on_lt1, i32 1, i32 %on
  %off_lt0 = icmp slt i32 %off, 0
  %off0 = select i1 %off_lt0, i32 0, i32 %off
  %p_raw = add i32 %on1, %off0
  %p_lt1 = icmp slt i32 %p_raw, 1
  %period = select i1 %p_lt1, i32 1, i32 %p_raw
  %dx0 = sub i32 %x1, %x0
  %dx = call i32 @fb_abs_i32(i32 %dx0)
  %dy0 = sub i32 %y1, %y0
  %ady = call i32 @fb_abs_i32(i32 %dy0)
  %dy = sub i32 0, %ady
  %lt_x = icmp slt i32 %x0, %x1
  %sx = select i1 %lt_x, i32 1, i32 -1
  %lt_y = icmp slt i32 %y0, %y1
  %sy = select i1 %lt_y, i32 1, i32 -1
  %err0 = add i32 %dx, %dy
  br label %loop
loop:
  %x = phi i32 [ %x0, %entry ], [ %xn, %step ]
  %y = phi i32 [ %y0, %entry ], [ %yn, %step ]
  %err = phi i32 [ %err0, %entry ], [ %err2, %step ]
  %cnt = phi i32 [ 0, %entry ], [ %cnt_n, %step ]
  %phase = srem i32 %cnt, %period
  %draw = icmp slt i32 %phase, %on1
  br i1 %draw, label %do_put, label %chk_end
do_put:
  call void @lml_fb_put_pixel(ptr %fb, i32 %x, i32 %y, i32 %xrgb)
  br label %chk_end
chk_end:
  %ex = icmp eq i32 %x, %x1
  %ey = icmp eq i32 %y, %y1
  %at_end = and i1 %ex, %ey
  br i1 %at_end, label %done, label %step
step:
  %e2 = shl i32 %err, 1
  %ge_dy = icmp sge i32 %e2, %dy
  %err_dy = add i32 %err, %dy
  %x_sx = add i32 %x, %sx
  %err1 = select i1 %ge_dy, i32 %err_dy, i32 %err
  %xn = select i1 %ge_dy, i32 %x_sx, i32 %x
  %le_dx = icmp sle i32 %e2, %dx
  %err_dx = add i32 %err1, %dx
  %y_sy = add i32 %y, %sy
  %err2 = select i1 %le_dx, i32 %err_dx, i32 %err1
  %yn = select i1 %le_dx, i32 %y_sy, i32 %y
  %cnt_n = add i32 %cnt, 1
  br label %loop
done:
  ret void
}

; API: Scan-convert n contiguous signed coordinate pairs; supply at least three vertices.
define dso_local void @lml_fb_fill_polygon(ptr captures(none) %fb, ptr captures(none) %pts_ivec2, i32 %n, i32 %xrgb) nounwind {
entry:
  %xs_stk = alloca [64 x i32], align 4
  %lt3 = icmp slt i32 %n, 3
  br i1 %lt3, label %done, label %chk_clip

chk_clip:
  %pcl = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 4
  %cxp = getelementptr %struct.LmlClipRect, ptr %pcl, i64 0, i32 0
  %cyp = getelementptr %struct.LmlClipRect, ptr %pcl, i64 0, i32 1
  %cwp = getelementptr %struct.LmlClipRect, ptr %pcl, i64 0, i32 2
  %chp = getelementptr %struct.LmlClipRect, ptr %pcl, i64 0, i32 3
  %cx = load i32, ptr %cxp, align 4
  %cy = load i32, ptr %cyp, align 4
  %cw = load i32, ptr %cwp, align 4
  %ch = load i32, ptr %chp, align 4
  %ew = icmp sle i32 %cw, 0
  %eh = icmp sle i32 %ch, 0
  %emp = or i1 %ew, %eh
  br i1 %emp, label %done, label %minmax_init

minmax_init:
  %p0y = getelementptr %struct.LmlIVec2, ptr %pts_ivec2, i64 0, i32 1
  %y_init = load i32, ptr %p0y, align 4
  br label %minmax_loop

minmax_loop:
  %mi = phi i32 [ 1, %minmax_init ], [ %mi_n, %minmax_loop ]
  %miny = phi i32 [ %y_init, %minmax_init ], [ %miny_n, %minmax_loop ]
  %maxy = phi i32 [ %y_init, %minmax_init ], [ %maxy_n, %minmax_loop ]
  %mi64 = zext i32 %mi to i64
  %pyp = getelementptr %struct.LmlIVec2, ptr %pts_ivec2, i64 %mi64, i32 1
  %pyv = load i32, ptr %pyp, align 4
  %lt_m = icmp slt i32 %pyv, %miny
  %miny_n = select i1 %lt_m, i32 %pyv, i32 %miny
  %gt_m = icmp sgt i32 %pyv, %maxy
  %maxy_n = select i1 %gt_m, i32 %pyv, i32 %maxy
  %mi_n = add i32 %mi, 1
  %mmore = icmp slt i32 %mi_n, %n
  br i1 %mmore, label %minmax_loop, label %clamp_y

clamp_y:
  %y_lo_lt = icmp slt i32 %miny_n, %cy
  %y_start = select i1 %y_lo_lt, i32 %cy, i32 %miny_n
  %cy_end0 = add i32 %cy, %ch
  %cy_end = sub i32 %cy_end0, 1
  %y_hi_gt = icmp sgt i32 %maxy_n, %cy_end
  %y_end = select i1 %y_hi_gt, i32 %cy_end, i32 %maxy_n
  %no_rows = icmp sgt i32 %y_start, %y_end
  br i1 %no_rows, label %done, label %prep_xs

prep_xs:
  %cx_end0 = add i32 %cx, %cw
  %cx_end = sub i32 %cx_end0, 1
  %need_heap = icmp sgt i32 %n, 64
  br i1 %need_heap, label %alloc_xs, label %scan_init

alloc_xs:
  %n64 = zext i32 %n to i64
  %xbytes = shl i64 %n64, 2
  %xs_heap = call ptr @lml_alloc(i64 %xbytes)
  %xoom = icmp eq ptr %xs_heap, null
  br i1 %xoom, label %done, label %scan_init

scan_init:
  %xs_buf = phi ptr [ %xs_stk, %prep_xs ], [ %xs_heap, %alloc_xs ]
  %is_heap = phi i1 [ false, %prep_xs ], [ true, %alloc_xs ]
  br label %y_loop

y_loop:
  %y = phi i32 [ %y_start, %scan_init ], [ %y_n, %y_next ]
  %yf0 = sitofp i32 %y to float
  %yf = fadd float %yf0, 0.5
  br label %edge_loop

edge_loop:
  %ei = phi i32 [ 0, %y_loop ], [ %ei_n, %edge_next ]
  %xlen = phi i32 [ 0, %y_loop ], [ %xlen_n, %edge_next ]
  %ei_p1 = add i32 %ei, 1
  %wrap = icmp eq i32 %ei_p1, %n
  %ej = select i1 %wrap, i32 0, i32 %ei_p1
  %ei64 = zext i32 %ei to i64
  %ej64 = zext i32 %ej to i64
  %px0p = getelementptr %struct.LmlIVec2, ptr %pts_ivec2, i64 %ei64, i32 0
  %py0p = getelementptr %struct.LmlIVec2, ptr %pts_ivec2, i64 %ei64, i32 1
  %px1p = getelementptr %struct.LmlIVec2, ptr %pts_ivec2, i64 %ej64, i32 0
  %py1p = getelementptr %struct.LmlIVec2, ptr %pts_ivec2, i64 %ej64, i32 1
  %x0 = load i32, ptr %px0p, align 4
  %y0 = load i32, ptr %py0p, align 4
  %x1 = load i32, ptr %px1p, align 4
  %y1 = load i32, ptr %py1p, align 4
  %y0f = sitofp i32 %y0 to float
  %y1f = sitofp i32 %y1 to float
  %c1a = fcmp ole float %y0f, %yf
  %c1b = fcmp ogt float %y1f, %yf
  %c1 = and i1 %c1a, %c1b
  %c2a = fcmp ole float %y1f, %yf
  %c2b = fcmp ogt float %y0f, %yf
  %c2 = and i1 %c2a, %c2b
  %cross = or i1 %c1, %c2
  br i1 %cross, label %push_x, label %edge_next

push_x:
  %num = fsub float %yf, %y0f
  %den = fsub float %y1f, %y0f
  %t = fdiv float %num, %den
  %dx_i = sub i32 %x1, %x0
  %dx_f = sitofp i32 %dx_i to float
  %x0_f = sitofp i32 %x0 to float
  %tdx = fmul float %t, %dx_f
  %xf = fadd float %x0_f, %tdx
  %xi = call i32 @lml_round_f32_to_i32_saturating(float %xf)
  %xl64 = zext i32 %xlen to i64
  %xslot = getelementptr i32, ptr %xs_buf, i64 %xl64
  store i32 %xi, ptr %xslot, align 4
  %xlen1 = add i32 %xlen, 1
  br label %edge_next

edge_next:
  %xlen_n = phi i32 [ %xlen, %edge_loop ], [ %xlen1, %push_x ]
  %ei_n = add i32 %ei, 1
  %emore = icmp slt i32 %ei_n, %n
  br i1 %emore, label %edge_loop, label %sort_xs

sort_xs:
  call void @fb_i32_heapsort(ptr %xs_buf, i32 %xlen_n)
  %has_pair = icmp sge i32 %xlen_n, 2
  br i1 %has_pair, label %span_loop, label %y_next

span_loop:
  %k = phi i32 [ 0, %sort_xs ], [ %k2, %span_next ]
  %k64 = zext i32 %k to i64
  %kp1_64 = add nuw i64 %k64, 1
  %pka = getelementptr i32, ptr %xs_buf, i64 %k64
  %pkb = getelementptr i32, ptr %xs_buf, i64 %kp1_64
  %xa = load i32, ptr %pka, align 4
  %xb = load i32, ptr %pkb, align 4
  %xa_lt = icmp slt i32 %xa, %cx
  %x_start = select i1 %xa_lt, i32 %cx, i32 %xa
  %xb_gt = icmp sgt i32 %xb, %cx_end
  %x_end = select i1 %xb_gt, i32 %cx_end, i32 %xb
  %valid_span = icmp sge i32 %x_end, %x_start
  br i1 %valid_span, label %draw_span, label %span_next

draw_span:
  %slen0 = sub i32 %x_end, %x_start
  %slen = add i32 %slen0, 1
  call void @lml_fb_draw_hline(ptr %fb, i32 %x_start, i32 %y, i32 %slen, i32 %xrgb)
  br label %span_next

span_next:
  %k2 = add i32 %k, 2
  %k2_p1 = add i32 %k2, 1
  %smore = icmp slt i32 %k2_p1, %xlen_n
  br i1 %smore, label %span_loop, label %y_next

y_next:
  %y_n = add i32 %y, 1
  %ymore = icmp sle i32 %y_n, %y_end
  br i1 %ymore, label %y_loop, label %cleanup

cleanup:
  br i1 %is_heap, label %free_xs, label %done

free_xs:
  call void @lml_free(ptr %xs_buf)
  br label %done

done:
  ret void
}

; API: Draw tightly packed RGBA8 texels with integer magnification and alpha masking.
define dso_local void @lml_fb_blit_rgba(ptr captures(none) %fb, ptr captures(none) %rgba, i32 %w, i32 %h, i32 %dx, i32 %dy, i32 %scale) nounwind {
entry:
  %bw = icmp sle i32 %w, 0
  %bh = icmp sle i32 %h, 0
  %bad_dim = or i1 %bw, %bh
  br i1 %bad_dim, label %done, label %chk_clip

chk_clip:
  %pcl = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 4
  %clip = load %struct.LmlClipRect, ptr %pcl, align 4
  %cw = extractvalue %struct.LmlClipRect %clip, 2
  %ch = extractvalue %struct.LmlClipRect %clip, 3
  %cew = icmp sle i32 %cw, 0
  %ceh = icmp sle i32 %ch, 0
  %cemp = or i1 %cew, %ceh
  br i1 %cemp, label %done, label %vis_calc

vis_calc:
  %sc_lt1 = icmp slt i32 %scale, 1
  %sc = select i1 %sc_lt1, i32 1, i32 %scale
  %dest_w = mul i32 %w, %sc
  %dest_h = mul i32 %h, %sc
  %dr0 = insertvalue %struct.LmlClipRect poison, i32 %dx, 0
  %dr1 = insertvalue %struct.LmlClipRect %dr0, i32 %dy, 1
  %dr2 = insertvalue %struct.LmlClipRect %dr1, i32 %dest_w, 2
  %dr3 = insertvalue %struct.LmlClipRect %dr2, i32 %dest_h, 3
  %vis = call %struct.LmlClipRect @lml_clip_intersect(%struct.LmlClipRect %clip, %struct.LmlClipRect %dr3)
  %vx = extractvalue %struct.LmlClipRect %vis, 0
  %vy = extractvalue %struct.LmlClipRect %vis, 1
  %vw = extractvalue %struct.LmlClipRect %vis, 2
  %vh = extractvalue %struct.LmlClipRect %vis, 3
  %vew = icmp sle i32 %vw, 0
  %veh = icmp sle i32 %vh, 0
  %vemp = or i1 %vew, %veh
  br i1 %vemp, label %done, label %prep_fb

prep_fb:
  %pp = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 2
  %fb_pix = load ptr, ptr %pp, align 8
  %fb_null = icmp eq ptr %fb_pix, null
  br i1 %fb_null, label %done, label %setup

setup:
  %pw = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 0
  %fb_w = load i32, ptr %pw, align 4
  %stride_fb = zext i32 %fb_w to i64
  %stride_sp = zext i32 %w to i64
  %vy_end = add i32 %vy, %vh
  %vx_end = add i32 %vx, %vw
  br label %y_loop

y_loop:
  %py = phi i32 [ %vy, %setup ], [ %py_n, %y_next ]
  %rdy = sub i32 %py, %dy
  %src_y = sdiv i32 %rdy, %sc
  %sy64 = zext i32 %src_y to i64
  %sp_row = mul i64 %sy64, %stride_sp
  %py64 = zext i32 %py to i64
  %fb_row = mul i64 %py64, %stride_fb
  br label %x_loop

x_loop:
  %px = phi i32 [ %vx, %y_loop ], [ %px_n, %x_next ]
  %rdx = sub i32 %px, %dx
  %src_x = sdiv i32 %rdx, %sc
  %sx64 = zext i32 %src_x to i64
  %si = add i64 %sp_row, %sx64
  %ri = shl i64 %si, 2
  %ri3 = add nuw i64 %ri, 3
  %ap = getelementptr i8, ptr %rgba, i64 %ri3
  %a8 = load i8, ptr %ap, align 1
  %a_low = icmp ult i8 %a8, -128 ; unsigned < 128
  br i1 %a_low, label %x_next, label %put_px

put_px:
  %rp0 = getelementptr i8, ptr %rgba, i64 %ri
  %ri1 = add nuw i64 %ri, 1
  %rp1 = getelementptr i8, ptr %rgba, i64 %ri1
  %ri2 = add nuw i64 %ri, 2
  %rp2 = getelementptr i8, ptr %rgba, i64 %ri2
  %r8 = load i8, ptr %rp0, align 1
  %g8 = load i8, ptr %rp1, align 1
  %b8 = load i8, ptr %rp2, align 1
  %r32 = zext i8 %r8 to i32
  %g32 = zext i8 %g8 to i32
  %b32 = zext i8 %b8 to i32
  %rs = shl i32 %r32, 16
  %gs = shl i32 %g32, 8
  %rg = or i32 %rs, %gs
  %rgb = or i32 %rg, %b32
  %px64 = zext i32 %px to i64
  %fbi = add i64 %fb_row, %px64
  %dst = getelementptr i32, ptr %fb_pix, i64 %fbi
  store i32 %rgb, ptr %dst, align 4
  br label %x_next

x_next:
  %px_n = add i32 %px, 1
  %xmore = icmp slt i32 %px_n, %vx_end
  br i1 %xmore, label %x_loop, label %y_next

y_next:
  %py_n = add i32 %py, 1
  %ymore = icmp slt i32 %py_n, %vy_end
  br i1 %ymore, label %y_loop, label %done

done:
  ret void
}

; API: Replace visible RGBA8 texels by a flat XRGB tint at positive integer scale.
define dso_local void @lml_fb_blit_rgba_silhouette(ptr captures(none) %fb, ptr captures(none) %rgba, i32 %w, i32 %h, i32 %dx, i32 %dy, i32 %scale, i32 %xrgb) nounwind {
entry:
  %bw = icmp sle i32 %w, 0
  %bh = icmp sle i32 %h, 0
  %bad_dim = or i1 %bw, %bh
  br i1 %bad_dim, label %done, label %chk_clip

chk_clip:
  %pcl = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 4
  %clip = load %struct.LmlClipRect, ptr %pcl, align 4
  %cw = extractvalue %struct.LmlClipRect %clip, 2
  %ch = extractvalue %struct.LmlClipRect %clip, 3
  %cew = icmp sle i32 %cw, 0
  %ceh = icmp sle i32 %ch, 0
  %cemp = or i1 %cew, %ceh
  br i1 %cemp, label %done, label %vis_calc

vis_calc:
  %sc_lt1 = icmp slt i32 %scale, 1
  %sc = select i1 %sc_lt1, i32 1, i32 %scale
  %dest_w = mul i32 %w, %sc
  %dest_h = mul i32 %h, %sc
  %dr0 = insertvalue %struct.LmlClipRect poison, i32 %dx, 0
  %dr1 = insertvalue %struct.LmlClipRect %dr0, i32 %dy, 1
  %dr2 = insertvalue %struct.LmlClipRect %dr1, i32 %dest_w, 2
  %dr3 = insertvalue %struct.LmlClipRect %dr2, i32 %dest_h, 3
  %vis = call %struct.LmlClipRect @lml_clip_intersect(%struct.LmlClipRect %clip, %struct.LmlClipRect %dr3)
  %vx = extractvalue %struct.LmlClipRect %vis, 0
  %vy = extractvalue %struct.LmlClipRect %vis, 1
  %vw = extractvalue %struct.LmlClipRect %vis, 2
  %vh = extractvalue %struct.LmlClipRect %vis, 3
  %vew = icmp sle i32 %vw, 0
  %veh = icmp sle i32 %vh, 0
  %vemp = or i1 %vew, %veh
  br i1 %vemp, label %done, label %prep_fb

prep_fb:
  %pp = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 2
  %fb_pix = load ptr, ptr %pp, align 8
  %fb_null = icmp eq ptr %fb_pix, null
  br i1 %fb_null, label %done, label %setup

setup:
  %pw = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 0
  %fb_w = load i32, ptr %pw, align 4
  %stride_fb = zext i32 %fb_w to i64
  %stride_sp = zext i32 %w to i64
  %px_col = and i32 %xrgb, 16777215
  %vy_end = add i32 %vy, %vh
  %vx_end = add i32 %vx, %vw
  br label %y_loop

y_loop:
  %py = phi i32 [ %vy, %setup ], [ %py_n, %y_next ]
  %rdy = sub i32 %py, %dy
  %src_y = sdiv i32 %rdy, %sc
  %sy64 = zext i32 %src_y to i64
  %sp_row = mul i64 %sy64, %stride_sp
  %py64 = zext i32 %py to i64
  %fb_row = mul i64 %py64, %stride_fb
  br label %x_loop

x_loop:
  %px = phi i32 [ %vx, %y_loop ], [ %px_n, %x_next ]
  %rdx = sub i32 %px, %dx
  %src_x = sdiv i32 %rdx, %sc
  %sx64 = zext i32 %src_x to i64
  %si = add i64 %sp_row, %sx64
  %ri = shl i64 %si, 2
  %ri3 = add nuw i64 %ri, 3
  %ap = getelementptr i8, ptr %rgba, i64 %ri3
  %a8 = load i8, ptr %ap, align 1
  %a_low = icmp ult i8 %a8, -128 ; unsigned < 128
  br i1 %a_low, label %x_next, label %put_px

put_px:
  %px64 = zext i32 %px to i64
  %fbi = add i64 %fb_row, %px64
  %dst = getelementptr i32, ptr %fb_pix, i64 %fbi
  store i32 %px_col, ptr %dst, align 4
  br label %x_next

x_next:
  %px_n = add i32 %px, 1
  %xmore = icmp slt i32 %px_n, %vx_end
  br i1 %xmore, label %x_loop, label %y_next

y_next:
  %py_n = add i32 %py, 1
  %ymore = icmp slt i32 %py_n, %vy_end
  br i1 %ymore, label %y_loop, label %done

done:
  ret void
}

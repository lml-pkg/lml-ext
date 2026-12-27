; Clipped XRGB8888 drawing, independent of the palette and PNG writer.

%struct.LmlIVec2 = type { i32, i32 }
%struct.LmlClipRect = type { i32, i32, i32, i32 }
%struct.LmlFrameBuffer = type { i32, i32, ptr, i32, %struct.LmlClipRect }

declare ptr @lml_alloc(i64) nounwind
declare ptr @lml_alloc_zero(i64) nounwind
declare ptr @lml_realloc(ptr, i64) nounwind
declare void @lml_free(ptr) nounwind
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1 immarg)

declare i64 @llvm.abs.i64(i64, i1 immarg) nounwind memory(none)
declare i64 @llvm.smax.i64(i64, i64) nounwind memory(none)
declare i64 @llvm.smin.i64(i64, i64) nounwind memory(none)
declare i32 @llvm.smax.i32(i32, i32) nounwind memory(none)

@bayer_4x4 = private constant [16 x i8] [
  i8 0,  i8 8,  i8 2,  i8 10,
  i8 12, i8 4,  i8 14, i8 6,
  i8 3,  i8 11, i8 1,  i8 9,
  i8 15, i8 7,  i8 13, i8 5
], align 1

define internal void @fb_i32_sift_down(ptr captures(none) %arr, i32 %start, i32 %end_excl) nounwind memory(argmem: readwrite) {
entry:
  br label %loop
loop:
  %root = phi i32 [ %start, %entry ], [ %swap_idx, %do_swap ]
  %r2 = shl i32 %root, 1
  %left = add i32 %r2, 1
  ; A leaf of a large heap can have a child index above INT_MAX.
  %has_left = icmp ult i32 %left, %end_excl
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

; Intersect before narrowing. A nonempty result is bounded by the first
; rectangle, even when a scaled edge lies beyond either signed i32 limit.
define internal i32 @fb_extent(i32 %lo, i32 %a, i32 %aw, i32 %b, i32 %bw, i64 %scale) nounwind memory(none) {
entry:
  %from = sext i32 %lo to i64
  %a0 = sext i32 %a to i64
  %b0 = sext i32 %b to i64
  %an = sext i32 %aw to i64
  %bn = sext i32 %bw to i64
  %size = mul i64 %bn, %scale
  %a1 = add i64 %a0, %an
  %b1 = add i64 %b0, %size
  %hi = call i64 @llvm.smin.i64(i64 %a1, i64 %b1)
  %diff = sub i64 %hi, %from
  %len = call i64 @llvm.smax.i64(i64 %diff, i64 0)
  %out = trunc i64 %len to i32
  ret i32 %out
}

; API: Intersect two half-open rectangles in pixel coordinates, clamping empty extents to zero.
define dso_local %struct.LmlClipRect @lml_clip_intersect(%struct.LmlClipRect %a, %struct.LmlClipRect %b) nounwind memory(none) {
entry:
  %bx = extractvalue %struct.LmlClipRect %b, 0
  %by = extractvalue %struct.LmlClipRect %b, 1
  %bw = extractvalue %struct.LmlClipRect %b, 2
  %bh = extractvalue %struct.LmlClipRect %b, 3
  %r = call %struct.LmlClipRect @fb_clip_scaled(%struct.LmlClipRect %a, i32 %bx, i32 %by, i32 %bw, i32 %bh, i32 1)
  ret %struct.LmlClipRect %r
}

define internal %struct.LmlClipRect @fb_clip_scaled(%struct.LmlClipRect %a, i32 %bx, i32 %by, i32 %bw, i32 %bh, i32 %scale) nounwind memory(none) {
entry:
  %ax = extractvalue %struct.LmlClipRect %a, 0
  %ay = extractvalue %struct.LmlClipRect %a, 1
  %aw = extractvalue %struct.LmlClipRect %a, 2
  %ah = extractvalue %struct.LmlClipRect %a, 3
  %x0 = call i32 @llvm.smax.i32(i32 %ax, i32 %bx)
  %y0 = call i32 @llvm.smax.i32(i32 %ay, i32 %by)
  %sc = zext i32 %scale to i64
  %rw = call i32 @fb_extent(i32 %x0, i32 %ax, i32 %aw, i32 %bx, i32 %bw, i64 %sc)
  %rh = call i32 @fb_extent(i32 %y0, i32 %ay, i32 %ah, i32 %by, i32 %bh, i64 %sc)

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

; API: Read an XRGB pixel regardless of the drawing clip. Return -1 outside the framebuffer or when storage is absent.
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

; At step i, an axis has advanced floor((i * distance + steps/2) / steps).
; Invert that rule to find the first step reaching a clip boundary. Return
; steps+1 for a boundary beyond the endpoint, including a stationary axis.
define internal i64 @fb_first_step(i64 %limit, i64 %distance, i64 %steps) nounwind memory(none) {
entry:
  %early = icmp sle i64 %limit, 0
  br i1 %early, label %zero, label %check_end
zero:
  ret i64 0
check_end:
  %late = icmp ugt i64 %limit, %distance
  br i1 %late, label %past, label %inside
past:
  %end = add nuw i64 %steps, 1
  ret i64 %end
inside:
  %major = icmp eq i64 %distance, %steps
  br i1 %major, label %direct, label %invert
direct:
  ret i64 %limit
invert:
  ; 1 <= limit <= distance <= steps <= UINT32_MAX, so the product fits.
  %product = mul nuw i64 %limit, %steps
  %half = lshr i64 %steps, 1
  %num = sub nuw i64 %product, %half
  %prev = sub nuw i64 %num, 1
  %q = udiv i64 %prev, %distance
  %first = add nuw i64 %q, 1
  ret i64 %first
}

; Map a half-open coordinate range to a half-open interval of step indices.
define internal { i64, i64 } @fb_axis_steps(i64 %origin, i1 %reverse, i64 %distance, i64 %steps, i32 %lo, i32 %size) nounwind memory(none) {
entry:
  %start = sext i32 %lo to i64
  %len = sext i32 %size to i64
  %delta = sub i64 %start, %origin
  %end = add i64 %delta, %len
  %back = sub i64 1, %end
  %lower = select i1 %reverse, i64 %back, i64 %delta
  %upper = add i64 %lower, %len
  %first = call i64 @fb_first_step(i64 %lower, i64 %distance, i64 %steps)
  %stop = call i64 @fb_first_step(i64 %upper, i64 %distance, i64 %steps)
  %r = insertvalue { i64, i64 } poison, i64 %first, 0
  %out = insertvalue { i64, i64 } %r, i64 %stop, 1
  ret { i64, i64 } %out
}

; API: Draw a clipped integer segment including both endpoints.
define dso_local void @lml_fb_draw_line(ptr captures(none) %fb, i32 %x0, i32 %y0, i32 %x1, i32 %y1, i32 %xrgb) nounwind {
entry:
  call void @lml_fb_draw_line_dashed(ptr %fb, i32 %x0, i32 %y0, i32 %x1, i32 %y1, i32 1, i32 0, i32 %xrgb)
  ret void
}

; API: Draw a clipped segment with dash phase anchored at the first endpoint. Clamp on to at least one and off to at least zero.
define dso_local void @lml_fb_draw_line_dashed(ptr captures(none) %fb, i32 %x0, i32 %y0, i32 %x1, i32 %y1, i32 %on, i32 %off, i32 %xrgb) nounwind {
entry:
  %x = sext i32 %x0 to i64
  %y = sext i32 %y0 to i64
  %xe = sext i32 %x1 to i64
  %ye = sext i32 %y1 to i64
  %vx = sub i64 %xe, %x
  %vy = sub i64 %ye, %y
  %rx = icmp slt i64 %vx, 0
  %ry = icmp slt i64 %vy, 0
  %dx = call i64 @llvm.abs.i64(i64 %vx, i1 true)
  %dy = call i64 @llvm.abs.i64(i64 %vy, i1 true)
  %horizontal = icmp uge i64 %dx, %dy
  %steps = select i1 %horizontal, i64 %dx, i64 %dy
  %minor = select i1 %horizontal, i64 %dy, i64 %dx
  ; A point or a pair of adjacent pixels cannot need an intermediate step.
  %short = icmp ule i64 %steps, 1
  br i1 %short, label %first_pixel, label %clip_steps

first_pixel:
  call void @lml_fb_put_pixel(ptr %fb, i32 %x0, i32 %y0, i32 %xrgb)
  %pair = icmp eq i64 %steps, 1
  %solid = icmp sle i32 %off, 0
  %long_run = icmp sgt i32 %on, 1
  %lit_second = or i1 %solid, %long_run
  %second = and i1 %pair, %lit_second
  br i1 %second, label %last_pixel, label %done
last_pixel:
  call void @lml_fb_put_pixel(ptr %fb, i32 %x1, i32 %y1, i32 %xrgb)
  br label %done

clip_steps:
  %pcl = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 4
  %clip = load %struct.LmlClipRect, ptr %pcl, align 4
  %cx = extractvalue %struct.LmlClipRect %clip, 0
  %cy = extractvalue %struct.LmlClipRect %clip, 1
  %cw = extractvalue %struct.LmlClipRect %clip, 2
  %ch = extractvalue %struct.LmlClipRect %clip, 3
  %xs = call { i64, i64 } @fb_axis_steps(i64 %x, i1 %rx, i64 %dx, i64 %steps, i32 %cx, i32 %cw)
  %ys = call { i64, i64 } @fb_axis_steps(i64 %y, i1 %ry, i64 %dy, i64 %steps, i32 %cy, i32 %ch)
  %xa = extractvalue { i64, i64 } %xs, 0
  %ya = extractvalue { i64, i64 } %ys, 0
  %xb = extractvalue { i64, i64 } %xs, 1
  %yb = extractvalue { i64, i64 } %ys, 1
  %first = call i64 @llvm.smax.i64(i64 %xa, i64 %ya)
  %stop = call i64 @llvm.smin.i64(i64 %xb, i64 %yb)
  %empty = icmp uge i64 %first, %stop
  %pp = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 2
  %pix = load ptr, ptr %pp, align 8
  %missing = icmp eq ptr %pix, null
  %skip = or i1 %empty, %missing
  br i1 %skip, label %done, label %setup

setup:
  %lit = call i32 @llvm.smax.i32(i32 %on, i32 1)
  %gap = call i32 @llvm.smax.i32(i32 %off, i32 0)
  %period = add nuw i32 %lit, %gap
  %half = lshr i64 %steps, 1
  %at_start = icmp eq i64 %first, 0
  br i1 %at_start, label %begin, label %advance

advance:
  ; Seek to the first visible pixel without restarting the error or dash.
  ; first > 0 implies steps > 0. The product plus half fits unsigned i64.
  %product = mul nuw i64 %first, %minor
  %acc = add nuw i64 %product, %half
  %offset = udiv i64 %acc, %steps
  %error = urem i64 %acc, %steps
  %first32 = trunc i64 %first to i32
  %phase0 = urem i32 %first32, %period
  br label %begin

begin:
  %other = phi i64 [ 0, %setup ], [ %offset, %advance ]
  %err0 = phi i64 [ %half, %setup ], [ %error, %advance ]
  %dash0 = phi i32 [ 0, %setup ], [ %phase0, %advance ]
  %w = load i32, ptr %fb, align 4
  %stride = zext i32 %w to i64
  %up = sub i64 0, %stride
  %sx = select i1 %rx, i64 -1, i64 1
  %sy = select i1 %ry, i64 %up, i64 %stride
  %along = select i1 %horizontal, i64 %sx, i64 %sy
  %across = select i1 %horizontal, i64 %sy, i64 %sx
  %diagonal = add i64 %along, %across
  %row = mul i64 %y, %stride
  %base = add i64 %row, %x
  %da = mul i64 %along, %first
  %db = mul i64 %across, %other
  %delta = add i64 %da, %db
  %idx = add i64 %base, %delta
  %start = getelementptr i32, ptr %pix, i64 %idx
  %color = and i32 %xrgb, 16777215
  br label %loop

loop:
  %i = phi i64 [ %first, %begin ], [ %next, %step ]
  %dst = phi ptr [ %start, %begin ], [ %dst_n, %step ]
  %err = phi i64 [ %err0, %begin ], [ %err_n, %step ]
  %phase = phi i32 [ %dash0, %begin ], [ %phase_n, %step ]
  %draw = icmp ult i32 %phase, %lit
  br i1 %draw, label %put, label %check
put:
  store i32 %color, ptr %dst, align 4
  br label %check
check:
  %next = add nuw i64 %i, 1
  %last = icmp eq i64 %next, %stop
  br i1 %last, label %done, label %step
step:
  %sum = add nuw i64 %err, %minor
  %carry = icmp uge i64 %sum, %steps
  %reduced = sub i64 %sum, %steps
  %err_n = select i1 %carry, i64 %reduced, i64 %sum
  %inc = select i1 %carry, i64 %diagonal, i64 %along
  %dst_n = getelementptr i32, ptr %dst, i64 %inc
  %count = add nuw i32 %phase, 1
  %repeat = icmp eq i32 %count, %period
  %phase_n = select i1 %repeat, i32 0, i32 %count
  br label %loop
done:
  ret void
}

; The edge straddles y+1/2. Measure from its left endpoint, so the result
; is independent of winding. Distances fit unsigned i32 even across zero.
define internal i32 @fb_edge_x(i32 %x0, i32 %y0, i32 %x1, i32 %y1, i32 %y) nounwind memory(none) {
entry:
  %first = icmp sle i32 %x0, %x1
  %left = select i1 %first, i32 %x0, i32 %x1
  %right = select i1 %first, i32 %x1, i32 %x0
  %start = select i1 %first, i32 %y0, i32 %y1
  %end = select i1 %first, i32 %y1, i32 %y0
  %forward = icmp slt i32 %start, %end
  %rise = sub i32 %end, %start
  %fall = sub i32 %start, %end
  %height = select i1 %forward, i32 %rise, i32 %fall
  %width = sub i32 %right, %left
  %down = sub i32 %y, %start
  %back = sub i32 %start, %y
  %up = sub i32 %back, 1
  %row = select i1 %forward, i32 %down, i32 %up

  ; Interpolate (row + 1/2) * width / height. Split off the half bit
  ; before multiplying to avoid a 65-bit numerator. row < height.
  %h = zext i32 %height to i64
  %w = zext i32 %width to i64
  %r = zext i32 %row to i64
  %prod = mul nuw i64 %r, %w
  %half = lshr i64 %w, 1
  %num = add nuw i64 %prod, %half
  %q = udiv i64 %num, %h
  %rem = urem i64 %num, %h
  %dx = trunc i64 %q to i32
  %base = add i32 %left, %dx

  ; Restore the half bit and round to nearest, ties away from zero.
  %odd = and i64 %w, 1
  %twice = shl i64 %rem, 1
  %frac = or i64 %twice, %odd
  %above = icmp ugt i64 %frac, %h
  %tie = icmp eq i64 %frac, %h
  %positive = icmp sge i32 %base, 0
  %tie_up = and i1 %tie, %positive
  %round = or i1 %above, %tie_up
  %inc = zext i1 %round to i32
  %x = add i32 %base, %inc
  ret i32 %x
}

; API: Fill vertex pairs using even-odd spans at y + 0.5 with inclusive, nearest-integer endpoints (ties away from zero). Supply at least three vertices.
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
  %cy_end = add i32 %cy, %ch
  %y_hi_gt = icmp sgt i32 %maxy_n, %cy_end
  %y_end = select i1 %y_hi_gt, i32 %cy_end, i32 %maxy_n
  %no_rows = icmp sge i32 %y_start, %y_end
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
  %low0 = icmp sle i32 %y0, %y
  %low1 = icmp sle i32 %y1, %y
  %cross = xor i1 %low0, %low1
  br i1 %cross, label %push_x, label %edge_next

push_x:
  %xi = call i32 @fb_edge_x(i32 %x0, i32 %y0, i32 %x1, i32 %y1, i32 %y)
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
  %ymore = icmp slt i32 %y_n, %y_end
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
  call void @fb_blit(ptr %fb, ptr %rgba, i32 %w, i32 %h, i32 %dx, i32 %dy, i32 %scale, i32 0, i1 false)
  ret void
}

; API: Replace visible RGBA8 texels by a flat XRGB tint at positive integer scale.
define dso_local void @lml_fb_blit_rgba_silhouette(ptr captures(none) %fb, ptr captures(none) %rgba, i32 %w, i32 %h, i32 %dx, i32 %dy, i32 %scale, i32 %xrgb) nounwind {
entry:
  call void @fb_blit(ptr %fb, ptr %rgba, i32 %w, i32 %h, i32 %dx, i32 %dy, i32 %scale, i32 %xrgb, i1 true)
  ret void
}

define internal void @fb_blit(ptr captures(none) %fb, ptr captures(none) %rgba, i32 %w, i32 %h, i32 %dx, i32 %dy, i32 %scale, i32 %xrgb, i1 %tint) nounwind {
entry:
  %pcl = getelementptr %struct.LmlFrameBuffer, ptr %fb, i64 0, i32 4
  %clip = load %struct.LmlClipRect, ptr %pcl, align 4
  %sc = call i32 @llvm.smax.i32(i32 %scale, i32 1)
  %vis = call %struct.LmlClipRect @fb_clip_scaled(%struct.LmlClipRect %clip, i32 %dx, i32 %dy, i32 %w, i32 %h, i32 %sc)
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
  %flat = and i32 %xrgb, 16777215
  %vy_end = add i32 %vy, %vh
  %vx_end = add i32 %vx, %vw
  br label %y_loop

y_loop:
  %py = phi i32 [ %vy, %setup ], [ %py_n, %y_next ]
  ; Visible coordinates are at or beyond the origin. Their differences
  ; can exceed INT_MAX but always fit unsigned i32.
  %rdy = sub i32 %py, %dy
  %src_y = udiv i32 %rdy, %sc
  %sy64 = zext i32 %src_y to i64
  %sp_row = mul i64 %sy64, %stride_sp
  %py64 = zext i32 %py to i64
  %fb_row = mul i64 %py64, %stride_fb
  br label %x_loop

x_loop:
  %px = phi i32 [ %vx, %y_loop ], [ %px_n, %x_next ]
  %rdx = sub i32 %px, %dx
  %src_x = udiv i32 %rdx, %sc
  %sx64 = zext i32 %src_x to i64
  %si = add i64 %sp_row, %sx64
  %ri = shl i64 %si, 2
  %ri3 = add nuw i64 %ri, 3
  %ap = getelementptr i8, ptr %rgba, i64 %ri3
  %a8 = load i8, ptr %ap, align 1
  %a_low = icmp ult i8 %a8, -128 ; unsigned < 128
  br i1 %a_low, label %x_next, label %put_px

put_px:
  br i1 %tint, label %store, label %read_rgb

read_rgb:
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
  br label %store

store:
  %color = phi i32 [ %flat, %put_px ], [ %rgb, %read_rgb ]
  %px64 = zext i32 %px to i64
  %fbi = add i64 %fb_row, %px64
  %dst = getelementptr i32, ptr %fb_pix, i64 %fbi
  store i32 %color, ptr %dst, align 4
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

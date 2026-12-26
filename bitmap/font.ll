; Caller-owned 1-bit glyphs and UTF-8 word wrapping.

%struct.LmlByteBuf = type { ptr, i32, i32 }
%struct.LmlBakedGlyph = type { i32, i8, i8, i8, i8, i8, i8, i16, i32 }
%struct.LmlUtf8Step = type { i32, i32 }
%struct.LmlBitmap = type { ptr, ptr, ptr, ptr }

declare i32 @lml_str_len(ptr captures(address_is_null)) nounwind memory(read)
declare void @lml_buf_init(ptr captures(none)) nounwind memory(argmem: write)
declare void @lml_buf_clear(ptr captures(none)) nounwind
declare void @lml_buf_free(ptr captures(none)) nounwind
declare i32 @lml_buf_push_u8(ptr captures(none), i8) nounwind
declare i32 @lml_buf_push_bytes(ptr captures(none), ptr captures(address), i32) nounwind
declare void @lml_fb_put_pixel(ptr captures(none), i32, i32, i32) nounwind
declare void @lml_fb_fill_rect(ptr captures(none), i32, i32, i32, i32, i32) nounwind
declare %struct.LmlUtf8Step @lml_utf8_next(ptr captures(none) %s, i32 %len, i32 %pos) nounwind memory(argmem: read)

@str_empty = private unnamed_addr constant [1 x i8] c"\00", align 1

; API: Binary-search a sorted bitmap descriptor, returning a borrowed glyph or its fallback.
define dso_local ptr @lml_bitmap_lookup(ptr captures(none) %table, i32 %cp) nounwind memory(read) {
entry:
  %glyphs = load ptr, ptr %table, align 8
  %count_slot = getelementptr %struct.LmlBitmap, ptr %table, i64 0, i32 1
  %count_ptr = load ptr, ptr %count_slot, align 8
  %count = load i32, ptr %count_ptr, align 4
  br label %loop
loop:
  %lo = phi i32 [ 0, %entry ], [ %nlo, %narrow ]
  %hi = phi i32 [ %count, %entry ], [ %nhi, %narrow ]
  %more = icmp slt i32 %lo, %hi
  br i1 %more, label %probe, label %miss
probe:
  %diff = sub i32 %hi, %lo
  %half = lshr i32 %diff, 1
  %mid = add i32 %lo, %half
  %mid64 = zext i32 %mid to i64
  %gp = getelementptr [0 x %struct.LmlBakedGlyph], ptr %glyphs, i64 0, i64 %mid64
  %gcp = load i32, ptr %gp, align 4
  %eq = icmp eq i32 %gcp, %cp
  br i1 %eq, label %hit, label %narrow
hit:
  ret ptr %gp
narrow:
  %lt = icmp ult i32 %gcp, %cp
  %mid1 = add i32 %mid, 1
  %nlo = select i1 %lt, i32 %mid1, i32 %lo
  %nhi = select i1 %lt, i32 %hi, i32 %mid
  br label %loop
miss:
  %slot = getelementptr %struct.LmlBitmap, ptr %table, i64 0, i32 2
  %fallback = load ptr, ptr %slot, align 8
  ret ptr %fallback
}

; API: Draw a packed 1-bit glyph on a framebuffer at a positive integer scale. Return the next pen x.
define dso_local i32 @lml_bitmap_draw(ptr captures(none) %table, i32 %scale, ptr captures(none) %fb, i32 %cx, i32 %y, i32 %cp, i32 %xrgb) nounwind {
entry:
  %bslot = getelementptr %struct.LmlBitmap, ptr %table, i64 0, i32 3
  %bits = load ptr, ptr %bslot, align 8
  %g = call ptr @lml_bitmap_lookup(ptr %table, i32 %cp)
  %p_w = getelementptr %struct.LmlBakedGlyph, ptr %g, i64 0, i32 1
  %p_h = getelementptr %struct.LmlBakedGlyph, ptr %g, i64 0, i32 2
  %p_ox = getelementptr %struct.LmlBakedGlyph, ptr %g, i64 0, i32 3
  %p_oy = getelementptr %struct.LmlBakedGlyph, ptr %g, i64 0, i32 4
  %p_adv = getelementptr %struct.LmlBakedGlyph, ptr %g, i64 0, i32 5
  %p_off = getelementptr %struct.LmlBakedGlyph, ptr %g, i64 0, i32 8
  %wb = load i8, ptr %p_w, align 1
  %hb = load i8, ptr %p_h, align 1
  %oxb = load i8, ptr %p_ox, align 1
  %oyb = load i8, ptr %p_oy, align 1
  %advb = load i8, ptr %p_adv, align 1
  %bit_off = load i32, ptr %p_off, align 4
  %gw = zext i8 %wb to i32
  %gh = zext i8 %hb to i32
  %ox = sext i8 %oxb to i32
  %oy = sext i8 %oyb to i32
  %adv = zext i8 %advb to i32
  %ox2 = mul i32 %ox, %scale
  %oy2 = mul i32 %oy, %scale
  %gx = add i32 %cx, %ox2
  %gy = add i32 %y, %oy2
  %has_w = icmp sgt i32 %gw, 0
  %has_h = icmp sgt i32 %gh, 0
  %has_px = and i1 %has_w, %has_h
  br i1 %has_px, label %row_loop, label %done
row_loop:
  %row = phi i32 [ 0, %entry ], [ %nrow, %row_next ]
  %row2 = mul i32 %row, %scale
  %py = add i32 %gy, %row2
  %row_off = mul i32 %row, %gw
  br label %col_loop
col_loop:
  %col = phi i32 [ 0, %row_loop ], [ %ncol, %col_next ]
  %k = add i32 %row_off, %col
  %bidx0 = lshr i32 %k, 3
  %bidx = add i32 %bit_off, %bidx0
  %bidx64 = zext i32 %bidx to i64
  %bp = getelementptr [0 x i8], ptr %bits, i64 0, i64 %bidx64
  %byte_r = load i8, ptr %bp, align 1
  %byte_u = zext i8 %byte_r to i32
  %bit_pos = and i32 %k, 7
  %sh = lshr i32 %byte_u, %bit_pos
  %on = and i32 %sh, 1
  %is_on = icmp ne i32 %on, 0
  br i1 %is_on, label %put, label %col_next
put:
  %col2 = mul i32 %col, %scale
  %px = add i32 %gx, %col2
  %unit = icmp eq i32 %scale, 1
  br i1 %unit, label %pixel, label %block
pixel:
  call void @lml_fb_put_pixel(ptr %fb, i32 %px, i32 %py, i32 %xrgb)
  br label %col_next
block:
  call void @lml_fb_fill_rect(ptr %fb, i32 %px, i32 %py, i32 %scale, i32 %scale, i32 %xrgb)
  br label %col_next
col_next:
  %ncol = add i32 %col, 1
  %cmore = icmp slt i32 %ncol, %gw
  br i1 %cmore, label %col_loop, label %row_next
row_next:
  %nrow = add i32 %row, 1
  %rmore = icmp slt i32 %nrow, %gh
  br i1 %rmore, label %row_loop, label %done
done:
  %adv2 = mul i32 %adv, %scale
  %ncx = add i32 %cx, %adv2
  ret i32 %ncx
}

define internal i32 @font_eff_len(ptr captures(address_is_null) %text, i32 %len) nounwind memory(read) {
entry:
  %is_null = icmp eq ptr %text, null
  br i1 %is_null, label %ret0, label %chk_len
ret0:
  ret i32 0
chk_len:
  %neg = icmp slt i32 %len, 0
  br i1 %neg, label %meas, label %ret_len
meas:
  %n = call i32 @lml_str_len(ptr %text)
  %n_neg = icmp slt i32 %n, 0
  %out = select i1 %n_neg, i32 0, i32 %n
  ret i32 %out
ret_len:
  ret i32 %len
}

; API: Measure UTF-8 advances using a read-only lookup(ctx,scalar) callback. Negative length selects a C string.
define dso_local i32 @lml_bitmap_width(ptr %lookup, ptr %ctx, ptr captures(address_is_null) %text, i32 %len) nounwind memory(read) {
entry:
  %elen = call i32 @font_eff_len(ptr %text, i32 %len)
  %empty = icmp sle i32 %elen, 0
  br i1 %empty, label %ret0, label %loop
ret0:
  ret i32 0
loop:
  %pos = phi i32 [ 0, %entry ], [ %npos, %loop ]
  %w = phi i32 [ 0, %entry ], [ %nw, %loop ]
  %st = call %struct.LmlUtf8Step @lml_utf8_next(ptr %text, i32 %elen, i32 %pos)
  %raw_cp = extractvalue %struct.LmlUtf8Step %st, 0
  %npos = extractvalue %struct.LmlUtf8Step %st, 1
  %g = call ptr %lookup(ptr %ctx, i32 %raw_cp)
  %p_adv = getelementptr %struct.LmlBakedGlyph, ptr %g, i64 0, i32 5
  %advb = load i8, ptr %p_adv, align 1
  %adv = zext i8 %advb to i32
  %sum = add i32 %w, %adv
  %wrap = icmp slt i32 %sum, 0
  %nw = select i1 %wrap, i32 2147483647, i32 %sum
  %more = icmp slt i32 %npos, %elen
  br i1 %more, label %loop, label %done
done:
  ret i32 %nw
}

define internal void @font_flush_line(ptr captures(none) %line_buf, ptr %emit, ptr %out_strlist) nounwind {
entry:
  %p_data = getelementptr %struct.LmlByteBuf, ptr %line_buf, i64 0, i32 0
  %p_len = getelementptr %struct.LmlByteBuf, ptr %line_buf, i64 0, i32 1
  %len = load i32, ptr %p_len, align 4
  %empty = icmp sle i32 %len, 0
  br i1 %empty, label %push_empty, label %push_data
push_empty:
  call void %emit(ptr %out_strlist, ptr @str_empty)
  br label %clr
push_data:
  %data = load ptr, ptr %p_data, align 8
  %is_null = icmp eq ptr %data, null
  %s = select i1 %is_null, ptr @str_empty, ptr %data
  call void %emit(ptr %out_strlist, ptr %s)
  br label %clr
clr:
  call void @lml_buf_clear(ptr %line_buf)
  ret void
}

; API: Wrap a UTF-8 slice at a positive pixel limit. Emit borrowed C strings to emit(ctx,line) synchronously, including the final line.
define dso_local void @lml_bitmap_wrap(ptr %lookup, ptr %fa, ptr %cdata, i32 %clen, i32 %limit, i32 %space_width, ptr %emit, ptr %out_strlist) nounwind {
entry:
  %line_buf = alloca %struct.LmlByteBuf, align 8
  call void @lml_buf_init(ptr %line_buf)
  %p_llen = getelementptr %struct.LmlByteBuf, ptr %line_buf, i64 0, i32 1
  br label %para_loop

para_loop:
  %p_start = phi i32 [ 0, %entry ], [ %p_next, %para_next ]
  br label %find_nl

find_nl:
  %scan = phi i32 [ %p_start, %para_loop ], [ %scan_n, %find_nl_step ]
  %at_end = icmp sge i32 %scan, %clen
  br i1 %at_end, label %para_found, label %chk_nl
chk_nl:
  %sc64 = sext i32 %scan to i64
  %sp = getelementptr i8, ptr %cdata, i64 %sc64
  %sb = load i8, ptr %sp, align 1
  %is_nl = icmp eq i8 %sb, 10
  br i1 %is_nl, label %para_found, label %find_nl_step
find_nl_step:
  %scan_n = add i32 %scan, 1
  br label %find_nl

para_found:
  %p_end = phi i32 [ %scan, %find_nl ], [ %scan, %chk_nl ]
  %p_empty = icmp eq i32 %p_end, %p_start
  br i1 %p_empty, label %emit_empty_para, label %para_words

emit_empty_para:
  call void %emit(ptr %out_strlist, ptr @str_empty)
  br label %para_next

para_words:
  call void @lml_buf_clear(ptr %line_buf)
  br label %skip_sp

skip_sp:
  %wpos = phi i32 [ %p_start, %para_words ], [ %wpos_s, %skip_sp_step ], [ %w_end, %word_done ]
  %line_w = phi i32 [ 0, %para_words ], [ %line_w, %skip_sp_step ], [ %line_w_after, %word_done ]
  %w_at_end = icmp sge i32 %wpos, %p_end
  br i1 %w_at_end, label %para_flush, label %chk_sp
chk_sp:
  %wp64 = sext i32 %wpos to i64
  %wptr = getelementptr i8, ptr %cdata, i64 %wp64
  %wb = load i8, ptr %wptr, align 1
  %is_sp = icmp eq i8 %wb, 32
  br i1 %is_sp, label %skip_sp_step, label %scan_word
skip_sp_step:
  %wpos_s = add i32 %wpos, 1
  br label %skip_sp

scan_word:
  %wscan = phi i32 [ %wpos, %chk_sp ], [ %wscan_n, %scan_word_step ]
  %ws_end = icmp sge i32 %wscan, %p_end
  br i1 %ws_end, label %have_word, label %chk_word_sp
chk_word_sp:
  %ws64 = sext i32 %wscan to i64
  %wsp = getelementptr i8, ptr %cdata, i64 %ws64
  %wsb = load i8, ptr %wsp, align 1
  %is_wsp = icmp eq i8 %wsb, 32
  br i1 %is_wsp, label %have_word, label %scan_word_step
scan_word_step:
  %wscan_n = add i32 %wscan, 1
  br label %scan_word

have_word:
  %w_end = phi i32 [ %wscan, %scan_word ], [ %wscan, %chk_word_sp ]
  %w_len = sub i32 %w_end, %wpos
  %wstart64 = sext i32 %wpos to i64
  %word_ptr = getelementptr i8, ptr %cdata, i64 %wstart64
  %word_w = call i32 @lml_bitmap_width(ptr %lookup, ptr %fa, ptr %word_ptr, i32 %w_len)
  %cur_llen = load i32, ptr %p_llen, align 4
  %line_empty = icmp sle i32 %cur_llen, 0
  br i1 %line_empty, label %place_empty, label %try_append

try_append:
  %lw_sp = add i32 %line_w, %space_width
  %lw_tot = add i32 %lw_sp, %word_w
  %can_app = icmp sle i32 %lw_tot, %limit
  br i1 %can_app, label %do_append, label %flush_then_place

do_append:
  %pa0 = call i32 @lml_buf_push_u8(ptr %line_buf, i8 32)
  %pa1 = call i32 @lml_buf_push_bytes(ptr %line_buf, ptr %word_ptr, i32 %w_len)
  br label %word_done

flush_then_place:
  call void @font_flush_line(ptr %line_buf, ptr %emit, ptr %out_strlist)
  br label %place_empty

place_empty:
  %word_fits = icmp sle i32 %word_w, %limit
  br i1 %word_fits, label %put_whole_word, label %split_chars

put_whole_word:
  %pw = call i32 @lml_buf_push_bytes(ptr %line_buf, ptr %word_ptr, i32 %w_len)
  br label %word_done

split_chars:
  br label %ch_loop
ch_loop:
  %cpos = phi i32 [ 0, %split_chars ], [ %ncpos, %ch_next ]
  %clw = phi i32 [ 0, %split_chars ], [ %nclw, %ch_next ]
  %cst = call %struct.LmlUtf8Step @lml_utf8_next(ptr %word_ptr, i32 %w_len, i32 %cpos)
  %ccp = extractvalue %struct.LmlUtf8Step %cst, 0
  %ncpos = extractvalue %struct.LmlUtf8Step %cst, 1
  %cg = call ptr %lookup(ptr %fa, i32 %ccp)
  %cp_adv = getelementptr %struct.LmlBakedGlyph, ptr %cg, i64 0, i32 5
  %cadvb = load i8, ptr %cp_adv, align 1
  %cw = zext i8 %cadvb to i32
  %ll_now = load i32, ptr %p_llen, align 4
  %ll_ne = icmp sgt i32 %ll_now, 0
  %clw_plus = add i32 %clw, %cw
  %c_over = icmp sgt i32 %clw_plus, %limit
  %need_br = and i1 %ll_ne, %c_over
  br i1 %need_br, label %ch_flush, label %ch_push
ch_flush:
  call void @font_flush_line(ptr %line_buf, ptr %emit, ptr %out_strlist)
  br label %ch_push
ch_push:
  %clw_base = phi i32 [ %clw, %ch_loop ], [ 0, %ch_flush ]
  %cpos64 = sext i32 %cpos to i64
  %cptr = getelementptr i8, ptr %word_ptr, i64 %cpos64
  %cbytes = sub i32 %ncpos, %cpos
  %pc = call i32 @lml_buf_push_bytes(ptr %line_buf, ptr %cptr, i32 %cbytes)
  %nclw = add i32 %clw_base, %cw
  br label %ch_next
ch_next:
  %cmore = icmp slt i32 %ncpos, %w_len
  br i1 %cmore, label %ch_loop, label %word_done

word_done:
  %line_w_after = phi i32 [ %lw_tot, %do_append ], [ %word_w, %put_whole_word ], [ %nclw, %ch_next ]
  br label %skip_sp

para_flush:
  call void @font_flush_line(ptr %line_buf, ptr %emit, ptr %out_strlist)
  br label %para_next

para_next:
  %has_more_para = icmp slt i32 %p_end, %clen
  %p_next = add i32 %p_end, 1
  br i1 %has_more_para, label %para_loop, label %cleanup

cleanup:
  call void @lml_buf_free(ptr %line_buf)
  ret void
}

; API: Return UTF-8 prefix length in bytes fitting limit pixels at positive integer scale, or zero for invalid bounds. Use the width callback contract.
define dso_local i32 @lml_bitmap_prefix(ptr %lookup, ptr %ctx, ptr %text, i32 %len, i32 %limit, i32 %scale) nounwind memory(read) {
entry:
  %n = call i32 @font_eff_len(ptr %text, i32 %len)
  %has = icmp sgt i32 %n, 0
  %pos = icmp sgt i32 %scale, 0
  %bounds = icmp sge i32 %limit, 0
  %ok = and i1 %has, %pos
  %go = and i1 %bounds, %ok
  br i1 %go, label %setup, label %empty
empty:
  ret i32 0
setup:
  %budget = udiv i32 %limit, %scale
  br label %loop
loop:
  %i = phi i32 [ 0, %setup ], [ %next, %advance ]
  %left = phi i32 [ %budget, %setup ], [ %remain, %advance ]
  %step = call %struct.LmlUtf8Step @lml_utf8_next(ptr %text, i32 %n, i32 %i)
  %cp = extractvalue %struct.LmlUtf8Step %step, 0
  %next = extractvalue %struct.LmlUtf8Step %step, 1
  %g = call ptr %lookup(ptr %ctx, i32 %cp)
  %p = getelementptr %struct.LmlBakedGlyph, ptr %g, i64 0, i32 5
  %w = load i8, ptr %p
  %adv = zext i8 %w to i32
  %fits = icmp ule i32 %adv, %left
  br i1 %fits, label %advance, label %stop
advance:
  %remain = sub i32 %left, %adv
  %more = icmp slt i32 %next, %n
  br i1 %more, label %loop, label %done
stop:
  ret i32 %i
done:
  ret i32 %n
}

; API: Return byte length of a fitting prefix and store the number of trailing ASCII dots (0 to 2) for truncation. Negative limits or nonpositive scales return zero with no dots.
define dso_local i32 @lml_bitmap_fit(ptr %lookup, ptr %ctx, ptr %text, i32 %len, i32 %limit, i32 %scale, ptr captures(none) %dots) nounwind {
entry:
  store i32 0, ptr %dots
  %n = call i32 @font_eff_len(ptr %text, i32 %len)
  %prefix = call i32 @lml_bitmap_prefix(ptr %lookup, ptr %ctx, ptr %text, i32 %n, i32 %limit, i32 %scale)
  %cut = icmp slt i32 %prefix, %n
  %valid = icmp sgt i32 %scale, 0
  %nonneg = icmp sge i32 %limit, 0
  %ok = and i1 %nonneg, %valid
  %go = and i1 %cut, %ok
  br i1 %go, label %measure, label %done
measure:
  %budget = udiv i32 %limit, %scale
  %g = call ptr %lookup(ptr %ctx, i32 46)
  %p = getelementptr %struct.LmlBakedGlyph, ptr %g, i64 0, i32 5
  %w = load i8, ptr %p
  %adv = zext i8 %w to i32
  %both = shl i32 %adv, 1
  %fits = icmp uge i32 %budget, %both
  br i1 %fits, label %trim, label %tiny
tiny:
  %one = icmp uge i32 %budget, %adv
  %value = zext i1 %one to i32
  store i32 %value, ptr %dots
  ret i32 0
trim:
  store i32 2, ptr %dots
  %left = sub i32 %budget, %both
  %bytes = call i32 @lml_bitmap_prefix(ptr %lookup, ptr %ctx, ptr %text, i32 %n, i32 %left, i32 1)
  ret i32 %bytes
done:
  ret i32 %prefix
}

; API: Offset within a pixel span for unscaled width and positive scale. Mode 0/1/2 means left/center/right. Invalid or oversized text is left aligned.
define dso_local i32 @lml_bitmap_align(i32 %span, i32 %width, i32 %scale, i32 %mode) nounwind memory(none) {
entry:
  %w = zext i32 %width to i64
  %s = zext i32 %scale to i64
  %px = mul i64 %w, %s
  %max = sext i32 %span to i64
  %positive = icmp sgt i32 %scale, 0
  %within = icmp ult i64 %px, %max
  %room = icmp sgt i32 %span, 0
  %fits = and i1 %within, %room
  %valid = and i1 %positive, %fits
  %len = trunc i64 %px to i32
  %diff = sub i32 %span, %len
  %gap = select i1 %valid, i32 %diff, i32 0
  %half = lshr i32 %gap, 1
  %center = icmp eq i32 %mode, 1
  %right = icmp eq i32 %mode, 2
  %off = select i1 %right, i32 %gap, i32 0
  %result = select i1 %center, i32 %half, i32 %off
  ret i32 %result
}

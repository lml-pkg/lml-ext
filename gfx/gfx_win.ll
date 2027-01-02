; lml/gfx (Windows GDI backend) -- 32-bit top-down DIB double-buffer,
; 4-slot multi-DPI GDI ClearType font cache, and text/glyph rendering.

%struct.LmlRect = type { i32, i32, i32, i32 }
%struct.LmlCanvas = type { ptr, i32, i32, i32, i32, i32, i32, i32 }
%struct.LmlDib = type { ptr, ptr, ptr, ptr, i32, i32 }
%struct.LmlFontSpec = type { ptr, float, i32 }
%struct.LmlFontSet = type { i32, [8 x ptr] }
%struct.LmlFontCache = type { i32, i32, [4 x %struct.LmlFontSet] }

; lml/core & lml/gfx (canvas) imports
declare void @llvm.memset.p0.i64(ptr writeonly captures(none), i8, i64, i1 immarg)
declare ptr @memcpy(ptr, ptr, i64)
declare ptr @memmove(ptr, ptr, i64)
declare i32 @lml_iclamp(i32, i32, i32)
declare i32 @lml_round_f32_to_i32_saturating(float)
declare i32 @lml_wstr_copy(ptr, i32, ptr)
declare i32 @lml_color_to_colorref(i32)
declare void @lml_canvas_init(ptr, ptr, i32, i32, i32)

; Win32 GDI & User32 imports
declare dllimport ptr @CreateCompatibleDC(ptr)
declare dllimport i32 @DeleteDC(ptr)
declare dllimport ptr @CreateDIBSection(ptr, ptr, i32, ptr, ptr, i32)
declare dllimport ptr @SelectObject(ptr, ptr)
declare dllimport i32 @DeleteObject(ptr)
declare dllimport i32 @BitBlt(ptr, i32, i32, i32, i32, ptr, i32, i32, i32)
declare dllimport ptr @CreateFontW(i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, i32, ptr)
declare dllimport i32 @EnumFontFamiliesExW(ptr, ptr, ptr, i64, i32)
declare dllimport i32 @GdiFlush()
declare dllimport i32 @SaveDC(ptr)
declare dllimport i32 @RestoreDC(ptr, i32)
declare dllimport i32 @SetBkMode(ptr, i32)
declare dllimport i32 @SetTextColor(ptr, i32)
declare dllimport i32 @DrawTextW(ptr, ptr, i32, ptr, i32)

; Internal icon-font detection cache
@g_lml_icon_checked = internal global i32 0, align 4
@g_lml_icon_fluent = internal global i32 0, align 4

; "Segoe UI"
@w_lml_segoe_ui = private unnamed_addr constant [9 x i16] [i16 83, i16 101, i16 103, i16 111, i16 101, i16 32, i16 85, i16 73, i16 0], align 2
; "Segoe Fluent Icons"
@w_lml_fluent_icons = private unnamed_addr constant [19 x i16] [i16 83, i16 101, i16 103, i16 111, i16 101, i16 32, i16 70, i16 108, i16 117, i16 101, i16 110, i16 116, i16 32, i16 73, i16 99, i16 111, i16 110, i16 115, i16 0], align 2
; "Segoe MDL2 Assets"
@w_lml_mdl2_icons = private unnamed_addr constant [18 x i16] [i16 83, i16 101, i16 103, i16 111, i16 101, i16 32, i16 77, i16 68, i16 76, i16 50, i16 32, i16 65, i16 115, i16 115, i16 101, i16 116, i16 115, i16 0], align 2
; ============================================================================
; 32-bit Top-Down DIB Double-Buffer Lifecycle
; ============================================================================

; API: Initialize a fresh Win32 DIB descriptor. Call dib_ensure before drawing and dib_destroy at shutdown.
define dso_local void @lml_dib_init(ptr captures(none) %dib) nounwind {
entry:
  call void @llvm.memset.p0.i64(ptr align 8 %dib, i8 0, i64 40, i1 false)
  ret void
}

; API: Release owned drawing resources; stop using the borrowed pixel buffer and DC first.
define dso_local void @lml_dib_destroy(ptr captures(none) %dib) nounwind {
entry:
  %released = call i1 @dib_release(ptr %dib)
  ret void
}

; Invalidate the drawable extent immediately. Keep each handle until
; restoration/deletion succeeds, so ensure or destroy can retry cleanup.
define internal i1 @dib_release(ptr captures(none) %dib) nounwind {
entry:
  %p0 = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 0
  %p1 = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 1
  %p2 = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 2
  %bits = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 3
  %width = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 4
  %height = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 5
  store ptr null, ptr %bits, align 8
  store i32 0, ptr %width, align 4
  store i32 0, ptr %height, align 4
  %dc = load ptr, ptr %p0, align 8
  %bmp = load ptr, ptr %p1, align 8
  %old = load ptr, ptr %p2, align 8
  %has_dc = icmp ne ptr %dc, null
  %has_old = icmp ne ptr %old, null
  %do_sel = and i1 %has_dc, %has_old
  br i1 %do_sel, label %sel_old, label %del_bmp
sel_old:
  %s = call ptr @SelectObject(ptr %dc, ptr %old)
  %restored = icmp ne ptr %s, null
  br i1 %restored, label %unbound, label %failed
unbound:
  store ptr null, ptr %p2, align 8
  br label %del_bmp
del_bmp:
  %has_bmp = icmp ne ptr %bmp, null
  br i1 %has_bmp, label %do_del_bmp, label %del_dc
do_del_bmp:
  %db = call i32 @DeleteObject(ptr %bmp)
  %deleted = icmp ne i32 %db, 0
  br i1 %deleted, label %free_bmp, label %failed
free_bmp:
  store ptr null, ptr %p1, align 8
  br label %del_dc
del_dc:
  br i1 %has_dc, label %do_del_dc, label %clear
do_del_dc:
  %dd = call i32 @DeleteDC(ptr %dc)
  %released = icmp ne i32 %dd, 0
  br i1 %released, label %clear, label %failed
clear:
  store ptr null, ptr %p0, align 8
  ret i1 true
failed:
  ret i1 false
}

; API: Ensure the requested backing dimensions; grow_only permits reuse of larger storage. Reload borrowed views after a resize.
define dso_local i32 @lml_dib_ensure(ptr captures(none) %dib, i32 %w, i32 %h, i32 %grow_only) nounwind {
entry:
  %bmi = alloca [44 x i8], align 4
  %raw_bits = alloca ptr, align 8
  %bad1 = icmp sle i32 %w, 0
  %bad2 = icmp sle i32 %h, 0
  %bad = or i1 %bad1, %bad2
  br i1 %bad, label %ret0, label %chk_cur
chk_cur:
  %p0 = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 0
  %p4 = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 4
  %p5 = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 5
  %cur_dc = load ptr, ptr %p0, align 8
  %cur_w = load i32, ptr %p4, align 4
  %cur_h = load i32, ptr %p5, align 4
  %ok_dc = icmp ne ptr %cur_dc, null
  %grow = icmp ne i32 %grow_only, 0
  br i1 %grow, label %chk_grow, label %chk_exact
chk_grow:
  %gw = icmp sge i32 %cur_w, %w
  %gh = icmp sge i32 %cur_h, %h
  %g1 = and i1 %ok_dc, %gw
  %gfits = and i1 %g1, %gh
  br i1 %gfits, label %ret1, label %calc_grow
calc_grow:
  %gtw = icmp sgt i32 %w, %cur_w
  %gth = icmp sgt i32 %h, %cur_h
  %nw_g = select i1 %gtw, i32 %w, i32 %cur_w
  %nh_g = select i1 %gth, i32 %h, i32 %cur_h
  br label %recreate
chk_exact:
  %ew = icmp eq i32 %cur_w, %w
  %eh = icmp eq i32 %cur_h, %h
  %e1 = and i1 %ok_dc, %ew
  %efits = and i1 %e1, %eh
  br i1 %efits, label %ret1, label %recreate
recreate:
  %nw = phi i32 [ %nw_g, %calc_grow ], [ %w, %chk_exact ]
  %nh = phi i32 [ %nh_g, %calc_grow ], [ %h, %chk_exact ]
  %released = call i1 @dib_release(ptr %dib)
  br i1 %released, label %create_dc, label %ret0
create_dc:
  %dc = call ptr @CreateCompatibleDC(ptr null)
  %dc_null = icmp eq ptr %dc, null
  br i1 %dc_null, label %ret0, label %create_dib
create_dib:
  call void @llvm.memset.p0.i64(ptr align 4 %bmi, i8 0, i64 44, i1 false)
  store i32 40, ptr %bmi, align 4
  %b4 = getelementptr i8, ptr %bmi, i64 4
  store i32 %nw, ptr %b4, align 4
  %neg_h = sub i32 0, %nh
  %b8 = getelementptr i8, ptr %bmi, i64 8
  store i32 %neg_h, ptr %b8, align 4
  %b12 = getelementptr i8, ptr %bmi, i64 12
  store i16 1, ptr %b12, align 2
  %b14 = getelementptr i8, ptr %bmi, i64 14
  store i16 32, ptr %b14, align 2
  store ptr null, ptr %raw_bits, align 8
  %bmp = call ptr @CreateDIBSection(ptr %dc, ptr %bmi, i32 0, ptr %raw_bits, ptr null, i32 0)
  %bits = load ptr, ptr %raw_bits, align 8
  %b_ok = icmp ne ptr %bmp, null
  %p_ok = icmp ne ptr %bits, null
  %both = and i1 %b_ok, %p_ok
  %d1 = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 1
  store ptr %dc, ptr %p0, align 8
  store ptr %bmp, ptr %d1, align 8
  br i1 %both, label %bind, label %fail_dib
fail_dib:
  call void @lml_dib_destroy(ptr %dib)
  ret i32 0
bind:
  %old = call ptr @SelectObject(ptr %dc, ptr %bmp)
  %selected = icmp ne ptr %old, null
  br i1 %selected, label %ready, label %fail_dib
ready:
  %bm = call i32 @SetBkMode(ptr %dc, i32 1) ; TRANSPARENT
  %d2 = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 2
  %d3 = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 3
  store ptr %old, ptr %d2, align 8
  store ptr %bits, ptr %d3, align 8
  store i32 %nw, ptr %p4, align 4
  store i32 %nh, ptr %p5, align 4
  ret i32 1
ret1:
  ret i32 1
ret0:
  ret i32 0
}

define internal i1 @dib_fits(ptr captures(none) %dib, i32 %w, i32 %h) nounwind memory(read) {
entry:
  %wp = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 4
  %hp = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 5
  %width = load i32, ptr %wp, align 4
  %height = load i32, ptr %hp, align 4
  %pos_w = icmp sgt i32 %w, 0
  %pos_h = icmp sgt i32 %h, 0
  %fits_w = icmp sle i32 %w, %width
  %fits_h = icmp sle i32 %h, %height
  %positive = and i1 %pos_w, %pos_h
  %fits = and i1 %fits_w, %fits_h
  %valid = and i1 %positive, %fits
  ret i1 %valid
}

; API: Borrow the live bitmap in a canvas. Use dimensions within its allocation and stop drawing before resizing or destroying it.
define dso_local void @lml_dib_begin_canvas(ptr captures(none) %dib, ptr captures(none) %canvas, i32 %w, i32 %h) nounwind {
entry:
  %fits = call i1 @dib_fits(ptr %dib, i32 %w, i32 %h)
  br i1 %fits, label %sync, label %empty
sync:
  %fl = call i32 @GdiFlush()
  %ok = icmp ne i32 %fl, 0
  br i1 %ok, label %begin, label %empty
empty:
  call void @lml_canvas_init(ptr %canvas, ptr null, i32 0, i32 0, i32 0)
  ret void
begin:
  %p3 = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 3
  %p4 = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 4
  %bits = load ptr, ptr %p3, align 8
  %stride = load i32, ptr %p4, align 4
  call void @lml_canvas_init(ptr %canvas, ptr %bits, i32 %w, i32 %h, i32 %stride)
  ret void
}

; API: Copy the requested pixel dimensions to a borrowed destination DC. Check status; no ownership transfer.
define dso_local i32 @lml_dib_present(ptr captures(none) %dib, ptr %dst_dc, i32 %w, i32 %h) nounwind {
entry:
  %p0 = getelementptr %struct.LmlDib, ptr %dib, i64 0, i32 0
  %src_dc = load ptr, ptr %p0, align 8
  %has_dc = icmp ne ptr %src_dc, null
  %fits = call i1 @dib_fits(ptr %dib, i32 %w, i32 %h)
  %ok = and i1 %has_dc, %fits
  br i1 %ok, label %blit, label %ret0
blit:
  %fl = call i32 @GdiFlush()
  %synced = icmp ne i32 %fl, 0
  br i1 %synced, label %copy, label %ret0
copy:
  ; SRCCOPY = 0x00CC0020 (13369376)
  %r = call i32 @BitBlt(ptr %dst_dc, i32 0, i32 0, i32 %w, i32 %h, ptr %src_dc, i32 0, i32 0, i32 13369376)
  %res_b = icmp ne i32 %r, 0
  %res = zext i1 %res_b to i32
  ret i32 %res
ret0:
  ret i32 0
}

; ============================================================================
; Multi-DPI GDI ClearType Fonts & Text Drawing
; ============================================================================

define internal i32 @lml_enum_font_cb(ptr captures(none) %lf, ptr captures(none) %tm, i32 %ft, i64 %lparam) nounwind {
entry:
  %p = inttoptr i64 %lparam to ptr
  store i32 1, ptr %p, align 4
  ret i32 0
}

; API: Borrow the selected UTF-16 family name for the supplied DC. Do not release it as a font object.
define dso_local ptr @lml_icon_font_family(ptr %dc) nounwind {
entry:
  %lf = alloca [92 x i8], align 4
  %found = alloca i32, align 4
  %chk = load i32, ptr @g_lml_icon_checked, align 4
  %done = icmp ne i32 %chk, 0
  br i1 %done, label %pick, label %probe
probe:
  %need_dc = icmp eq ptr %dc, null
  br i1 %need_dc, label %mk_dc, label %have_dc
mk_dc:
  %ndc = call ptr @CreateCompatibleDC(ptr null)
  %ndc_ok = icmp ne ptr %ndc, null
  br i1 %ndc_ok, label %have_dc, label %pick
have_dc:
  %use_dc = phi ptr [ %dc, %probe ], [ %ndc, %mk_dc ]
  store i32 1, ptr @g_lml_icon_checked, align 4
  call void @llvm.memset.p0.i64(ptr align 4 %lf, i8 0, i64 92, i1 false)
  %csp = getelementptr i8, ptr %lf, i64 23
  store i8 1, ptr %csp, align 1 ; DEFAULT_CHARSET
  %face = getelementptr i8, ptr %lf, i64 28
  %c = call i32 @lml_wstr_copy(ptr %face, i32 32, ptr @w_lml_fluent_icons)
  store i32 0, ptr %found, align 4
  %fp = ptrtoint ptr %found to i64
  %er = call i32 @EnumFontFamiliesExW(ptr %use_dc, ptr %lf, ptr @lml_enum_font_cb, i64 %fp, i32 0)
  %f = load i32, ptr %found, align 4
  store i32 %f, ptr @g_lml_icon_fluent, align 4
  br i1 %need_dc, label %del_dc, label %pick
del_dc:
  %dd = call i32 @DeleteDC(ptr %use_dc)
  br label %pick
pick:
  %fl = load i32, ptr @g_lml_icon_fluent, align 4
  %has = icmp ne i32 %fl, 0
  %fam = select i1 %has, ptr @w_lml_fluent_icons, ptr @w_lml_mdl2_icons
  ret ptr %fam
}

; API: Create a font from a UTF-16 family name, size in DIPs and DPI. On success release with DeleteObject after deselection.
define dso_local ptr @lml_font_create(ptr %family_w, float %dip_size, i32 %weight, i32 %dpi) nounwind {
entry:
  %dpif = sitofp i32 %dpi to float
  %sc = fdiv float %dpif, 9.600000e+01
  %px = fmul float %dip_size, %sc
  %ri0 = call i32 @lml_round_f32_to_i32_saturating(float %px)
  %ri = call i32 @lml_iclamp(i32 %ri0, i32 1, i32 400)
  %neg = sub i32 0, %ri
  %is_null = icmp eq ptr %family_w, null
  %fam = select i1 %is_null, ptr @w_lml_segoe_ui, ptr %family_w
  ; CLEARTYPE_QUALITY = 5, DEFAULT_CHARSET = 1
  %f = call ptr @CreateFontW(i32 %neg, i32 0, i32 0, i32 0, i32 %weight, i32 0, i32 0, i32 0, i32 1, i32 0, i32 0, i32 5, i32 0, ptr %fam)
  ret ptr %f
}

; API: Initialize a new cache before obtaining fonts. Destroy the cache when all borrowers have finished.
define dso_local void @lml_font_cache_init(ptr captures(none) %fc) nounwind {
entry:
  ; sizeof(LmlFontCache): i32(4) + i32(4) + 4 * (i32(4)+pad(4)+8*8(64) = 72) = 296 bytes
  call void @llvm.memset.p0.i64(ptr align 8 %fc, i8 0, i64 296, i1 false)
  ret void
}

define internal i1 @lml_font_cache_destroy_slot(ptr captures(none) %fc, i32 %slot) nounwind {
entry:
  %s64 = zext i32 %slot to i64
  %dp = getelementptr %struct.LmlFontCache, ptr %fc, i64 0, i32 2, i64 %s64, i32 0
  store i32 0, ptr %dp, align 4
  br label %loop
loop:
  %ok = phi i1 [ true, %entry ], [ %clean, %next ]
  %i = phi i32 [ 0, %entry ], [ %i1, %next ]
  %i64 = zext i32 %i to i64
  %fp = getelementptr %struct.LmlFontCache, ptr %fc, i64 0, i32 2, i64 %s64, i32 1, i64 %i64
  %f = load ptr, ptr %fp, align 8
  %has = icmp ne ptr %f, null
  br i1 %has, label %del, label %next
del:
  %r = call i32 @DeleteObject(ptr %f)
  %deleted = icmp ne i32 %r, 0
  br i1 %deleted, label %clear, label %next
clear:
  store ptr null, ptr %fp, align 8
  br label %next
next:
  %clean = phi i1 [ %ok, %loop ], [ false, %del ], [ %ok, %clear ]
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, 8
  br i1 %more, label %loop, label %done
done:
  ret i1 %clean
}

; API: Release cache-owned fonts. Borrowed handles must no longer be selected into a DC.
define dso_local void @lml_font_cache_destroy(ptr captures(none) %fc) nounwind {
entry:
  br label %loop
loop:
  %s = phi i32 [ 0, %entry ], [ %s1, %loop ]
  %released = call i1 @lml_font_cache_destroy_slot(ptr %fc, i32 %s)
  %s1 = add i32 %s, 1
  %more = icmp slt i32 %s1, 4
  br i1 %more, label %loop, label %done
done:
  %p0 = getelementptr %struct.LmlFontCache, ptr %fc, i64 0, i32 0
  %p1 = getelementptr %struct.LmlFontCache, ptr %fc, i64 0, i32 1
  store i32 0, ptr %p0, align 4
  store i32 0, ptr %p1, align 4
  ret void
}

; API: Borrow a cached font by slot. Keep immutable specs and strings alive. Do not DeleteObject or use the font across cache invalidation.
define dso_local ptr @lml_font_cache_borrow(ptr %fc, ptr %dc, i32 %dpi_in, ptr %specs, i32 %spec_count_in, i32 %slot_idx) nounwind {
entry:
  %tmp_set = alloca %struct.LmlFontSet, align 8
  %sc_ok = call i32 @lml_iclamp(i32 %spec_count_in, i32 0, i32 8)
  %bad1 = icmp slt i32 %slot_idx, 0
  %bad2 = icmp sge i32 %slot_idx, %sc_ok
  %bad3 = icmp eq ptr %fc, null
  %bad4 = icmp eq ptr %specs, null
  %b12 = or i1 %bad1, %bad2
  %b34 = or i1 %bad3, %bad4
  %bad = or i1 %b12, %b34
  br i1 %bad, label %ret_null, label %search
search:
  %dpi = call i32 @lml_iclamp(i32 %dpi_in, i32 96, i32 384)
  %cntp = getelementptr %struct.LmlFontCache, ptr %fc, i64 0, i32 0
  %scp0 = getelementptr %struct.LmlFontCache, ptr %fc, i64 0, i32 1
  %cnt0 = load i32, ptr %cntp, align 4
  %stored_sc = load i32, ptr %scp0, align 4
  %has_any0 = icmp sgt i32 %cnt0, 0
  %sc_diff = icmp ne i32 %stored_sc, %sc_ok
  %need_rst = and i1 %has_any0, %sc_diff
  br i1 %need_rst, label %reset_cache, label %chk_scan
reset_cache:
  call void @lml_font_cache_destroy(ptr %fc)
  br label %chk_scan
chk_scan:
  %cnt = phi i32 [ %cnt0, %search ], [ 0, %reset_cache ]
  %has_any = icmp sgt i32 %cnt, 0
  br i1 %has_any, label %scan, label %alloc_slot
scan:
  %si = phi i32 [ 0, %chk_scan ], [ %si1, %scan_next ]
  %si64 = zext i32 %si to i64
  %dp = getelementptr %struct.LmlFontCache, ptr %fc, i64 0, i32 2, i64 %si64, i32 0
  %sdpi = load i32, ptr %dp, align 4
  %hit = icmp eq i32 %sdpi, %dpi
  br i1 %hit, label %hit_promote, label %scan_next
scan_next:
  %si1 = add i32 %si, 1
  %more = icmp slt i32 %si1, %cnt
  br i1 %more, label %scan, label %alloc_slot
hit_promote:
  %index = phi i32 [ %si, %scan ], [ %slot, %publish ]
  %index64 = zext i32 %index to i64
  ; Move hit slot to index 0 (MRU) so index 3 is always true LRU.
  %need_mv = icmp sgt i32 %index, 0
  br i1 %need_mv, label %do_promote, label %ret_slot0
do_promote:
  %slot0_p = getelementptr %struct.LmlFontCache, ptr %fc, i64 0, i32 2, i64 0
  %slot1_p = getelementptr %struct.LmlFontCache, ptr %fc, i64 0, i32 2, i64 1
  %sloti_p = getelementptr %struct.LmlFontCache, ptr %fc, i64 0, i32 2, i64 %index64
  %mv_bytes = mul i64 %index64, 72
  %cp1 = call ptr @memcpy(ptr %tmp_set, ptr %sloti_p, i64 72)
  %mm1 = call ptr @memmove(ptr %slot1_p, ptr %slot0_p, i64 %mv_bytes)
  %cp2 = call ptr @memcpy(ptr %slot0_p, ptr %tmp_set, i64 72)
  br label %ret_slot0
alloc_slot:
  ; Build in the first unused slot (or evict the LRU). A failed cleanup
  ; leaves the slot outside count, with any live handles available for retry.
  %has_room = icmp slt i32 %cnt, 4
  %slot = select i1 %has_room, i32 %cnt, i32 3
  %slot64 = zext i32 %slot to i64
  store i32 %slot, ptr %cntp, align 4
  %clean = call i1 @lml_font_cache_destroy_slot(ptr %fc, i32 %slot)
  br i1 %clean, label %build, label %ret_null
build:
  %set = getelementptr %struct.LmlFontCache, ptr %fc, i64 0, i32 2, i64 %slot64
  br label %build_loop
build_loop:
  %fi = phi i32 [ 0, %build ], [ %fi1, %build_store ]
  %fi64 = zext i32 %fi to i64
  %sp_el = getelementptr %struct.LmlFontSpec, ptr %specs, i64 %fi64
  %sp_fam_p = getelementptr %struct.LmlFontSpec, ptr %sp_el, i64 0, i32 0
  %sp_sz_p = getelementptr %struct.LmlFontSpec, ptr %sp_el, i64 0, i32 1
  %sp_wt_p = getelementptr %struct.LmlFontSpec, ptr %sp_el, i64 0, i32 2
  %raw_fam = load ptr, ptr %sp_fam_p, align 8
  %dip_sz = load float, ptr %sp_sz_p, align 4
  %wt = load i32, ptr %sp_wt_p, align 4
  %is_icon = icmp eq ptr %raw_fam, inttoptr (i64 1 to ptr)
  br i1 %is_icon, label %resolve_icon, label %mk_font
resolve_icon:
  %ic_fam = call ptr @lml_icon_font_family(ptr %dc)
  br label %mk_font
mk_font:
  %use_fam = phi ptr [ %raw_fam, %build_loop ], [ %ic_fam, %resolve_icon ]
  %hf = call ptr @lml_font_create(ptr %use_fam, float %dip_sz, i32 %wt, i32 %dpi)
  %created = icmp ne ptr %hf, null
  br i1 %created, label %build_store, label %discard
discard:
  %released = call i1 @lml_font_cache_destroy_slot(ptr %fc, i32 %slot)
  ret ptr null
build_store:
  %dst_fp = getelementptr %struct.LmlFontSet, ptr %set, i64 0, i32 1, i64 %fi64
  store ptr %hf, ptr %dst_fp, align 8
  %fi1 = add i32 %fi, 1
  %fmore = icmp slt i32 %fi1, %sc_ok
  br i1 %fmore, label %build_loop, label %publish
publish:
  store i32 %dpi, ptr %set, align 4
  store i32 %sc_ok, ptr %scp0, align 4
  %new_count = add i32 %slot, 1
  store i32 %new_count, ptr %cntp, align 4
  br label %hit_promote
ret_slot0:
  %idx64 = zext i32 %slot_idx to i64
  %fp_out = getelementptr %struct.LmlFontCache, ptr %fc, i64 0, i32 2, i64 0, i32 1, i64 %idx64
  %res = load ptr, ptr %fp_out, align 8
  ret ptr %res
ret_null:
  ret ptr null
}

; API: Measure terminated UTF-16 text with a borrowed DC and font, constrained by pixel width. Supply width and height slots.
define dso_local void @lml_gfx_measure_text_w(ptr %dc, ptr %hfont, ptr %text_w, i32 %max_w, i32 %flags, ptr %out_w, ptr %out_h) nounwind {
entry:
  %rc = alloca %struct.LmlRect, align 4
  %has_txt = icmp ne ptr %text_w, null
  br i1 %has_txt, label %chk_dc, label %zero_out
zero_out:
  %z_ow = icmp ne ptr %out_w, null
  br i1 %z_ow, label %z_st_w, label %z_chk_h
z_st_w:
  store i32 0, ptr %out_w, align 4
  br label %z_chk_h
z_chk_h:
  %z_oh = icmp ne ptr %out_h, null
  br i1 %z_oh, label %z_st_h, label %done
z_st_h:
  store i32 0, ptr %out_h, align 4
  br label %done
chk_dc:
  %need_dc = icmp eq ptr %dc, null
  br i1 %need_dc, label %mk_dc, label %have_dc
mk_dc:
  %ndc = call ptr @CreateCompatibleDC(ptr null)
  %ndc_ok = icmp ne ptr %ndc, null
  br i1 %ndc_ok, label %have_dc, label %zero_out
have_dc:
  %use_dc = phi ptr [ %dc, %chk_dc ], [ %ndc, %mk_dc ]
  %old = call ptr @SelectObject(ptr %use_dc, ptr %hfont)
  %r0 = getelementptr %struct.LmlRect, ptr %rc, i64 0, i32 0
  %r1 = getelementptr %struct.LmlRect, ptr %rc, i64 0, i32 1
  %r2 = getelementptr %struct.LmlRect, ptr %rc, i64 0, i32 2
  %r3 = getelementptr %struct.LmlRect, ptr %rc, i64 0, i32 3
  %selected = icmp ne ptr %old, null
  br i1 %selected, label %measure, label %cleanup
measure:
  store i32 0, ptr %r0, align 4
  store i32 0, ptr %r1, align 4
  store i32 %max_w, ptr %r2, align 4
  store i32 0, ptr %r3, align 4
  ; DT_CALCRECT = 0x400 (1024), DT_NOPREFIX = 0x800 (2048)
  %safe = and i32 %flags, -65537 ; strip DT_MODIFYSTRING
  %fl = or i32 %safe, 3072
  %dh = call i32 @DrawTextW(ptr %use_dc, ptr %text_w, i32 -1, ptr %rc, i32 %fl)
  %restore = call ptr @SelectObject(ptr %use_dc, ptr %old)
  %restored = icmp ne ptr %restore, null
  %measured = icmp ne i32 %dh, 0
  %success = and i1 %restored, %measured
  br label %cleanup
cleanup:
  %valid = phi i1 [ false, %have_dc ], [ %success, %measure ]
  br i1 %need_dc, label %del_dc, label %result
del_dc:
  %dd = call i32 @DeleteDC(ptr %use_dc)
  br label %result
result:
  br i1 %valid, label %store_out, label %zero_out
store_out:
  %w = load i32, ptr %r2, align 4
  %h = load i32, ptr %r3, align 4
  %has_ow = icmp ne ptr %out_w, null
  br i1 %has_ow, label %st_w, label %chk_h
st_w:
  store i32 %w, ptr %out_w, align 4
  br label %chk_h
chk_h:
  %has_oh = icmp ne ptr %out_h, null
  br i1 %has_oh, label %st_h, label %done
st_h:
  store i32 %h, ptr %out_h, align 4
  br label %done
done:
  ret void
}

; API: Draw terminated UTF-16 text in the destination pixel rectangle with borrowed DC and font. Does not release either handle.
define dso_local void @lml_gfx_draw_text_w(ptr %dc, ptr %hfont, ptr %text_w, i32 %l, i32 %t, i32 %r, i32 %b, i32 %rgb, i32 %flags) nounwind {
entry:
  %rc = alloca %struct.LmlRect, align 4
  %ok1 = icmp ne ptr %dc, null
  %ok2 = icmp ne ptr %text_w, null
  %ok = and i1 %ok1, %ok2
  br i1 %ok, label %draw, label %done
draw:
  %r0 = getelementptr %struct.LmlRect, ptr %rc, i64 0, i32 0
  %r1 = getelementptr %struct.LmlRect, ptr %rc, i64 0, i32 1
  %r2 = getelementptr %struct.LmlRect, ptr %rc, i64 0, i32 2
  %r3 = getelementptr %struct.LmlRect, ptr %rc, i64 0, i32 3
  store i32 %l, ptr %r0, align 4
  store i32 %t, ptr %r1, align 4
  store i32 %r, ptr %r2, align 4
  store i32 %b, ptr %r3, align 4
  %state = call i32 @SaveDC(ptr %dc)
  %saved = icmp ne i32 %state, 0
  br i1 %saved, label %select_font, label %done
select_font:
  %old = call ptr @SelectObject(ptr %dc, ptr %hfont)
  %selected = icmp ne ptr %old, null
  br i1 %selected, label %configure, label %cancel
cancel:
  %pop = call i32 @RestoreDC(ptr %dc, i32 %state)
  br label %done
configure:
  %cref = call i32 @lml_color_to_colorref(i32 %rgb)
  %tc = call i32 @SetTextColor(ptr %dc, i32 %cref)
  %bm = call i32 @SetBkMode(ptr %dc, i32 1) ; TRANSPARENT
  %color_ok = icmp ne i32 %tc, -1
  %mode_ok = icmp ne i32 %bm, 0
  %configured = and i1 %color_ok, %mode_ok
  br i1 %configured, label %render, label %restore
render:
  %safe = and i32 %flags, -65537 ; strip DT_MODIFYSTRING
  %fl = or i32 %safe, 2048 ; DT_NOPREFIX
  %dr = call i32 @DrawTextW(ptr %dc, ptr %text_w, i32 -1, ptr %rc, i32 %fl)
  br label %restore
restore:
  %rest = call i32 @RestoreDC(ptr %dc, i32 %state)
  %failed = icmp eq i32 %rest, 0
  br i1 %failed, label %fallback, label %done
fallback:
  ; Restore each successful change if the saved state could not be popped.
  br i1 %mode_ok, label %restore_mode, label %check_color
restore_mode:
  %mode = call i32 @SetBkMode(ptr %dc, i32 %bm)
  br label %check_color
check_color:
  br i1 %color_ok, label %restore_color, label %restore_font
restore_color:
  %color = call i32 @SetTextColor(ptr %dc, i32 %tc)
  br label %restore_font
restore_font:
  %previous = call ptr @SelectObject(ptr %dc, ptr %old)
  %restored = icmp ne ptr %previous, null
  br i1 %restored, label %done, label %retry
retry:
  %retry_restore = call i32 @RestoreDC(ptr %dc, i32 %state)
  br label %done
done:
  ret void
}

; API: Draw one i16 character in the pixel rectangle, not an arbitrary Unicode string. Borrow the DC and font.
define dso_local void @lml_draw_glyph(ptr %dc, ptr %hfont, i16 %codepoint, i32 %l, i32 %t, i32 %r, i32 %b, i32 %rgb) nounwind {
entry:
  %buf = alloca [2 x i16], align 2
  store i16 %codepoint, ptr %buf, align 2
  %p1 = getelementptr i16, ptr %buf, i64 1
  store i16 0, ptr %p1, align 2
  ; DT_CENTER(1) | DT_VCENTER(4) | DT_SINGLELINE(32) = 37
  call void @lml_gfx_draw_text_w(ptr %dc, ptr %hfont, ptr %buf, i32 %l, i32 %t, i32 %r, i32 %b, i32 %rgb, i32 37)
  ret void
}

; lml-ext/img (png.ll) -- Portable Zero-CRT PNG decoder & encoder.
; Decoder: IHDR, PLTE, tRNS, multi-IDAT, IEND; bit depths 1/2/4/8/16;
;          color types 0 (Gray), 2 (RGB), 3 (Indexed), 4 (Gray+A), 6 (RGBA);
;          all 5 PNG scanline filters (None, Sub, Up, Average, Paeth).
; Encoder: 8-bit sRGB PNG with Sub row filter + zlib DEFLATE + IEEE CRC32.

%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }
%struct.LmlByteBuf = type { ptr, i32, i32 }

declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare i32 @llvm.bswap.i32(i32)

declare i32 @lml_crc32(ptr, i64, i32)
declare i32 @lml_zlib_decompress(ptr, i64, ptr, i64, ptr)
declare i32 @lml_zlib_compress(ptr, i64, ptr, i64, ptr)
declare i32 @lml_img_init(ptr, i32, i32, i32, i32, i32)
declare float @lml_img_get_channel(ptr, i32, i32, i32, i32)
declare float @lml_linear_to_srgb(float)
declare float @lml_srgb_to_linear(float)
declare i16 @lml_f32_to_half(float)
declare float @lml_fclamp(float, float, float)
declare float @llvm.fmuladd.f32(float, float, float)

@c_png_sig = private constant [8 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10 ], align 1
@c_ihdr = private constant [4 x i8] c"IHDR", align 1
@c_srgb = private constant [4 x i8] c"sRGB", align 1
@c_idat = private constant [4 x i8] c"IDAT", align 1
@c_iend = private constant [4 x i8] c"IEND", align 1

; ============================================================================
; PNG Scanline Unfilter Helpers (Paeth predictor + row unfilter)
; ============================================================================

define internal i32 @paeth_pred(i32 %a, i32 %b, i32 %c) nounwind memory(none) {
entry:
  %ab = add i32 %a, %b
  %p = sub i32 %ab, %c
  %pa0 = sub i32 %p, %a
  %pa_n = sub i32 0, %pa0
  %pa_neg = icmp slt i32 %pa0, 0
  %pa = select i1 %pa_neg, i32 %pa_n, i32 %pa0
  %pb0 = sub i32 %p, %b
  %pb_n = sub i32 0, %pb0
  %pb_neg = icmp slt i32 %pb0, 0
  %pb = select i1 %pb_neg, i32 %pb_n, i32 %pb0
  %pc0 = sub i32 %p, %c
  %pc_n = sub i32 0, %pc0
  %pc_neg = icmp slt i32 %pc0, 0
  %pc = select i1 %pc_neg, i32 %pc_n, i32 %pc0
  %le_ab = icmp sle i32 %pa, %pb
  %le_ac = icmp sle i32 %pa, %pc
  %pick_a = and i1 %le_ab, %le_ac
  %le_bc = icmp sle i32 %pb, %pc
  %bc = select i1 %le_bc, i32 %b, i32 %c
  %res = select i1 %pick_a, i32 %a, i32 %bc
  ret i32 %res
}

define internal void @png_unfilter_row(ptr %cur, ptr %prev, i64 %row_bytes, i64 %bpp, i8 %ftype) nounwind {
entry:
  %is0 = icmp eq i8 %ftype, 0
  br i1 %is0, label %done, label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %store_b ]
  %end = icmp sge i64 %i, %row_bytes
  br i1 %end, label %done, label %load_abc
load_abc:
  %cp = getelementptr i8, ptr %cur, i64 %i
  %raw8 = load i8, ptr %cp, align 1
  %raw = zext i8 %raw8 to i32
  %has_a = icmp sge i64 %i, %bpp
  br i1 %has_a, label %ld_a, label %no_a
ld_a:
  %ia = sub i64 %i, %bpp
  %ap = getelementptr i8, ptr %cur, i64 %ia
  %a8 = load i8, ptr %ap, align 1
  %av = zext i8 %a8 to i32
  br label %chk_b
no_a:
  br label %chk_b
chk_b:
  %a = phi i32 [ %av, %ld_a ], [ 0, %no_a ]
  %has_prev = icmp ne ptr %prev, null
  br i1 %has_prev, label %ld_b, label %no_b
ld_b:
  %bp = getelementptr i8, ptr %prev, i64 %i
  %b8 = load i8, ptr %bp, align 1
  %bv = zext i8 %b8 to i32
  br i1 %has_a, label %ld_c, label %no_c
ld_c:
  %ic = sub i64 %i, %bpp
  %c_p = getelementptr i8, ptr %prev, i64 %ic
  %c8 = load i8, ptr %c_p, align 1
  %cv = zext i8 %c8 to i32
  br label %apply
no_c:
  br label %apply
no_b:
  br label %apply
apply:
  %b = phi i32 [ %bv, %ld_c ], [ %bv, %no_c ], [ 0, %no_b ]
  %c = phi i32 [ %cv, %ld_c ], [ 0, %no_c ], [ 0, %no_b ]
  %is1 = icmp eq i8 %ftype, 1
  br i1 %is1, label %f_sub, label %chk2
f_sub:
  %r1 = add i32 %raw, %a
  br label %store_b
chk2:
  %is2 = icmp eq i8 %ftype, 2
  br i1 %is2, label %f_up, label %chk3
f_up:
  %r2 = add i32 %raw, %b
  br label %store_b
chk3:
  %is3 = icmp eq i8 %ftype, 3
  br i1 %is3, label %f_avg, label %f_paeth
f_avg:
  %ab = add i32 %a, %b
  %avg = lshr i32 %ab, 1
  %r3 = add i32 %raw, %avg
  br label %store_b
f_paeth:
  %pp = call i32 @paeth_pred(i32 %a, i32 %b, i32 %c)
  %r4 = add i32 %raw, %pp
  br label %store_b
store_b:
  %rv = phi i32 [ %r1, %f_sub ], [ %r2, %f_up ], [ %r3, %f_avg ], [ %r4, %f_paeth ]
  %rb = trunc i32 %rv to i8
  store i8 %rb, ptr %cp, align 1
  %i1 = add i64 %i, 1
  br label %loop
done:
  ret void
}

; ============================================================================
; PNG Decoder
; ============================================================================

define dso_local i32 @lml_png_decode(ptr %buf, i64 %len, ptr %out_img) nounwind {
entry:
  %idat = alloca %struct.LmlByteBuf, align 8
  %dec_len = alloca i64, align 8
  %ge33 = icmp sge i64 %len, 33
  br i1 %ge33, label %chk_sig, label %fail

chk_sig:
  br label %sig_loop
sig_loop:
  %si = phi i64 [ 0, %chk_sig ], [ %si1, %sig_ok ]
  %sp = getelementptr i8, ptr %buf, i64 %si
  %ep = getelementptr [8 x i8], ptr @c_png_sig, i64 0, i64 %si
  %sb = load i8, ptr %sp, align 1
  %eb = load i8, ptr %ep, align 1
  %eq = icmp eq i8 %sb, %eb
  br i1 %eq, label %sig_ok, label %fail
sig_ok:
  %si1 = add i64 %si, 1
  %smore = icmp slt i64 %si1, 8
  br i1 %smore, label %sig_loop, label %parse_chunks

parse_chunks:
  call void @lml_buf_init(ptr %idat)
  br label %chunk_loop

chunk_loop:
  %pos = phi i64 [ 8, %parse_chunks ], [ %next_pos, %chunk_next ]
  %w_cur = phi i32 [ 0, %parse_chunks ], [ %w_n, %chunk_next ]
  %h_cur = phi i32 [ 0, %parse_chunks ], [ %h_n, %chunk_next ]
  %bd_cur = phi i32 [ 0, %parse_chunks ], [ %bd_n, %chunk_next ]
  %ct_cur = phi i32 [ 0, %parse_chunks ], [ %ct_n, %chunk_next ]
  %plte_p = phi ptr [ null, %parse_chunks ], [ %plte_n, %chunk_next ]
  %plte_n_cur = phi i32 [ 0, %parse_chunks ], [ %plte_cnt_n, %chunk_next ]
  %trns_p = phi ptr [ null, %parse_chunks ], [ %trns_n, %chunk_next ]
  %trns_l_cur = phi i32 [ 0, %parse_chunks ], [ %trns_len_n, %chunk_next ]

  %need12 = add i64 %pos, 12
  %has_hdr = icmp sle i64 %need12, %len
  br i1 %has_hdr, label %rd_chunk, label %chunks_done

rd_chunk:
  %clp = getelementptr i8, ptr %buf, i64 %pos
  %cl_be = load i32, ptr %clp, align 1
  %cl32 = call i32 @llvm.bswap.i32(i32 %cl_be)
  %cl64 = zext i32 %cl32 to i64
  %tp_off = add i64 %pos, 4
  %tp = getelementptr i8, ptr %buf, i64 %tp_off
  %ctype_le = load i32, ptr %tp, align 1
  %ctype = call i32 @llvm.bswap.i32(i32 %ctype_le)
  %data_off = add i64 %pos, 8
  %next_pos0 = add i64 %data_off, %cl64
  %next_pos = add i64 %next_pos0, 4
  %fit_c = icmp sle i64 %next_pos, %len
  br i1 %fit_c, label %dispatch_c, label %fail_buf

dispatch_c:
  %cdata = getelementptr i8, ptr %buf, i64 %data_off
  ; 'IHDR' = 0x49484452 = 1229472850
  %is_ihdr = icmp eq i32 %ctype, 1229472850
  br i1 %is_ihdr, label %c_ihdr, label %chk_plte

c_ihdr:
  %ok_ih = icmp sge i64 %cl64, 13
  br i1 %ok_ih, label %rd_ihdr, label %fail_buf
rd_ihdr:
  %wp = getelementptr i8, ptr %cdata, i64 0
  %hp = getelementptr i8, ptr %cdata, i64 4
  %bdp = getelementptr i8, ptr %cdata, i64 8
  %ctp = getelementptr i8, ptr %cdata, i64 9
  %cmpp = getelementptr i8, ptr %cdata, i64 10
  %fltp = getelementptr i8, ptr %cdata, i64 11
  %intp = getelementptr i8, ptr %cdata, i64 12
  %w_be = load i32, ptr %wp, align 1
  %h_be = load i32, ptr %hp, align 1
  %w_v = call i32 @llvm.bswap.i32(i32 %w_be)
  %h_v = call i32 @llvm.bswap.i32(i32 %h_be)
  %bd8 = load i8, ptr %bdp, align 1
  %ct8 = load i8, ptr %ctp, align 1
  %cmp8 = load i8, ptr %cmpp, align 1
  %flt8 = load i8, ptr %fltp, align 1
  %int8 = load i8, ptr %intp, align 1
  %c_z = icmp eq i8 %cmp8, 0
  %f_z = icmp eq i8 %flt8, 0
  %i_z = icmp eq i8 %int8, 0
  %cf_z = and i1 %c_z, %f_z
  %cfi_z = and i1 %cf_z, %i_z
  br i1 %cfi_z, label %rd_ihdr_ok, label %fail_buf
rd_ihdr_ok:
  %bd_v = zext i8 %bd8 to i32
  %ct_v = zext i8 %ct8 to i32
  br label %chunk_next

chk_plte:
  ; 'PLTE' = 0x504C5445 = 1347179589
  %is_plte = icmp eq i32 %ctype, 1347179589
  br i1 %is_plte, label %c_plte, label %chk_trns
c_plte:
  %pcnt = udiv i32 %cl32, 3
  br label %chunk_next

chk_trns:
  ; 'tRNS' = 0x74524E53 = 1951551059
  %is_trns = icmp eq i32 %ctype, 1951551059
  br i1 %is_trns, label %c_trns, label %chk_idat
c_trns:
  br label %chunk_next

chk_idat:
  ; 'IDAT' = 0x49444154 = 1229209940
  %is_idat = icmp eq i32 %ctype, 1229209940
  br i1 %is_idat, label %c_idat, label %chk_iend
c_idat:
  %pok = call i32 @lml_buf_push_bytes(ptr %idat, ptr %cdata, i32 %cl32)
  br label %chunk_next

chk_iend:
  ; 'IEND' = 0x49454E44 = 1229278788
  %is_iend = icmp eq i32 %ctype, 1229278788
  br i1 %is_iend, label %chunks_done, label %chunk_next

chunk_next:
  %w_n = phi i32 [ %w_v, %rd_ihdr_ok ], [ %w_cur, %c_plte ], [ %w_cur, %c_trns ], [ %w_cur, %c_idat ], [ %w_cur, %chk_iend ]
  %h_n = phi i32 [ %h_v, %rd_ihdr_ok ], [ %h_cur, %c_plte ], [ %h_cur, %c_trns ], [ %h_cur, %c_idat ], [ %h_cur, %chk_iend ]
  %bd_n = phi i32 [ %bd_v, %rd_ihdr_ok ], [ %bd_cur, %c_plte ], [ %bd_cur, %c_trns ], [ %bd_cur, %c_idat ], [ %bd_cur, %chk_iend ]
  %ct_n = phi i32 [ %ct_v, %rd_ihdr_ok ], [ %ct_cur, %c_plte ], [ %ct_cur, %c_trns ], [ %ct_cur, %c_idat ], [ %ct_cur, %chk_iend ]
  %plte_n = phi ptr [ %plte_p, %rd_ihdr_ok ], [ %cdata, %c_plte ], [ %plte_p, %c_trns ], [ %plte_p, %c_idat ], [ %plte_p, %chk_iend ]
  %plte_cnt_n = phi i32 [ %plte_n_cur, %rd_ihdr_ok ], [ %pcnt, %c_plte ], [ %plte_n_cur, %c_trns ], [ %plte_n_cur, %c_idat ], [ %plte_n_cur, %chk_iend ]
  %trns_n = phi ptr [ %trns_p, %rd_ihdr_ok ], [ %trns_p, %c_plte ], [ %cdata, %c_trns ], [ %trns_p, %c_idat ], [ %trns_p, %chk_iend ]
  %trns_len_n = phi i32 [ %trns_l_cur, %rd_ihdr_ok ], [ %trns_l_cur, %c_plte ], [ %cl32, %c_trns ], [ %trns_l_cur, %c_idat ], [ %trns_l_cur, %chk_iend ]
  br label %chunk_loop

chunks_done:
  %wh_ok0 = icmp sgt i32 %w_cur, 0
  %wh_ok1 = icmp sgt i32 %h_cur, 0
  %is_ct0 = icmp eq i32 %ct_cur, 0
  %is_ct2 = icmp eq i32 %ct_cur, 2
  %is_ct3 = icmp eq i32 %ct_cur, 3
  %is_ct4 = icmp eq i32 %ct_cur, 4
  %is_ct6 = icmp eq i32 %ct_cur, 6
  %ct_ok0 = or i1 %is_ct0, %is_ct2
  %ct_ok1 = or i1 %is_ct3, %is_ct4
  %ct_ok2 = or i1 %ct_ok0, %ct_ok1
  %ct_ok = or i1 %ct_ok2, %is_ct6
  %is_bd1 = icmp eq i32 %bd_cur, 1
  %is_bd2 = icmp eq i32 %bd_cur, 2
  %is_bd4 = icmp eq i32 %bd_cur, 4
  %is_bd8 = icmp eq i32 %bd_cur, 8
  %is_bd16 = icmp eq i32 %bd_cur, 16
  %bd_sub = or i1 %is_bd1, %is_bd2
  %bd_sub4 = or i1 %bd_sub, %is_bd4
  %bd_ok0 = or i1 %bd_sub4, %is_bd8
  %bd_ok = or i1 %bd_ok0, %is_bd16
  ; Indexed (ct=3) must have valid palette and bd <= 8; ct in {2,4,6} require bd in {8,16}
  %pal_has = icmp ne ptr %plte_p, null
  %pal_cnt = icmp sgt i32 %plte_n_cur, 0
  %pal_valid0 = and i1 %pal_has, %pal_cnt
  %not_bd16 = xor i1 %is_bd16, true
  %pal_valid = and i1 %pal_valid0, %not_bd16
  %not_ct3 = xor i1 %is_ct3, true
  %ct3_ok = or i1 %not_ct3, %pal_valid
  %sub_allowed = or i1 %is_ct0, %is_ct3
  %not_sub = xor i1 %bd_sub4, true
  %sub_ok = or i1 %not_sub, %sub_allowed
  %wh_ok = and i1 %wh_ok0, %wh_ok1
  %hdr_ok0 = and i1 %wh_ok, %ct_ok
  %hdr_ok1 = and i1 %hdr_ok0, %bd_ok
  %hdr_ok2 = and i1 %hdr_ok1, %ct3_ok
  %hdr_ok = and i1 %hdr_ok2, %sub_ok
  br i1 %hdr_ok, label %inflate_data, label %fail_buf

inflate_data:
  ; Samples per pixel: ct 0->1, 2->3, 3->1, 4->2, 6->4
  %spp0 = select i1 %is_ct2, i32 3, i32 1
  %spp1 = select i1 %is_ct4, i32 2, i32 %spp0
  %spp = select i1 %is_ct6, i32 4, i32 %spp1

  %w64 = sext i32 %w_cur to i64
  %h64 = sext i32 %h_cur to i64
  %spp64 = sext i32 %spp to i64
  %bd64 = sext i32 %bd_cur to i64
  %bits_px = mul i64 %spp64, %bd64
  %bits_row = mul i64 %w64, %bits_px
  %br7 = add i64 %bits_row, 7
  %row_bytes = lshr i64 %br7, 3
  %bpp0 = add i64 %bits_px, 7
  %bpp1 = lshr i64 %bpp0, 3
  %bpp_z = icmp eq i64 %bpp1, 0
  %bpp = select i1 %bpp_z, i64 1, i64 %bpp1
  %stride = add i64 %row_bytes, 1
  %raw_sz = mul i64 %h64, %stride
  %raw = call ptr @lml_alloc_zero(i64 %raw_sz)
  %raw_null = icmp eq ptr %raw, null
  br i1 %raw_null, label %fail_buf, label %do_zlib

do_zlib:
  %idp = getelementptr %struct.LmlByteBuf, ptr %idat, i64 0, i32 0
  %ilp = getelementptr %struct.LmlByteBuf, ptr %idat, i64 0, i32 1
  %idata = load ptr, ptr %idp, align 8
  %ilen32 = load i32, ptr %ilp, align 4
  %ilen = zext i32 %ilen32 to i64
  %zok = call i32 @lml_zlib_decompress(ptr %idata, i64 %ilen, ptr %raw, i64 %raw_sz, ptr %dec_len)
  call void @lml_buf_free(ptr %idat)
  %z_good = icmp ne i32 %zok, 0
  br i1 %z_good, label %unfilter, label %fail_raw

unfilter:
  br label %uf_loop
uf_loop:
  %uy = phi i64 [ 0, %unfilter ], [ %uy1, %uf_loop ]
  %uoff = mul i64 %uy, %stride
  %fp = getelementptr i8, ptr %raw, i64 %uoff
  %ftype = load i8, ptr %fp, align 1
  %c_off = add i64 %uoff, 1
  %cur_row = getelementptr i8, ptr %raw, i64 %c_off
  %is_y0 = icmp eq i64 %uy, 0
  %pm1 = sub i64 %uy, 1
  %poff0 = mul i64 %pm1, %stride
  %poff = add i64 %poff0, 1
  %prev_cand = getelementptr i8, ptr %raw, i64 %poff
  %prev_row = select i1 %is_y0, ptr null, ptr %prev_cand
  call void @png_unfilter_row(ptr %cur_row, ptr %prev_row, i64 %row_bytes, i64 %bpp, i8 %ftype)
  %uy1 = add i64 %uy, 1
  %umore = icmp slt i64 %uy1, %h64
  br i1 %umore, label %uf_loop, label %expand

expand:
  ; Match pbrt-v4 ReadPNG:
  ;   ct=0 or ct=4 (Gray / Gray+Alpha) -> 1 channel ("Y")
  ;   ct=2 or ct=3 (RGB / Paletted)    -> 3 channels ("R","G","B")
  ;   ct=6 (RGBA)                      -> 4 channels ("R","G","B","A")
  ;   bd=16 -> PixelFormat::Half (fmt=1) with linear encoding (enc=0, sRGB->linear applied)
  ;   bd<=8 -> PixelFormat::U256 (fmt=0) with sRGB encoding (enc=1)
  %is_gray = or i1 %is_ct0, %is_ct4
  %ch_non_gray = select i1 %is_ct6, i32 4, i32 3
  %out_ch = select i1 %is_gray, i32 1, i32 %ch_non_gray
  %out_fmt = select i1 %is_bd16, i32 1, i32 0
  %out_enc = select i1 %is_bd16, i32 0, i32 1
  %iok = call i32 @lml_img_init(ptr %out_img, i32 %w_cur, i32 %h_cur, i32 %out_ch, i32 %out_fmt, i32 %out_enc)
  %ok_i = icmp ne i32 %iok, 0
  br i1 %ok_i, label %copy_pixels, label %fail_raw

copy_pixels:
  %pixp = getelementptr %struct.LmlImage, ptr %out_img, i64 0, i32 6
  %dst = load ptr, ptr %pixp, align 8
  %och64 = sext i32 %out_ch to i64
  %not_ct4 = xor i1 %is_ct4, true
  %can_fast_ct = and i1 %not_ct3, %not_ct4
  %can_memcpy = and i1 %is_bd8, %can_fast_ct
  br label %py_loop

py_loop:
  %y = phi i64 [ 0, %copy_pixels ], [ %y1, %py_next ]
  %ydone = icmp sge i64 %y, %h64
  br i1 %ydone, label %done_ok, label %px_init

px_init:
  %roff0 = mul i64 %y, %stride
  %roff = add i64 %roff0, 1
  %srow = getelementptr i8, ptr %raw, i64 %roff
  %drow_px = mul i64 %y, %w64
  %drow_off = mul i64 %drow_px, %och64
  %drow8 = getelementptr i8, ptr %dst, i64 %drow_off
  %drow16 = getelementptr i16, ptr %dst, i64 %drow_off
  br i1 %can_memcpy, label %row_memcpy, label %px_loop

row_memcpy:
  call void @llvm.memcpy.p0.p0.i64(ptr %drow8, ptr %srow, i64 %row_bytes, i1 false)
  br label %py_next

px_loop:
  %x = phi i64 [ 0, %px_init ], [ %x1, %px_next ]
  %xdone = icmp sge i64 %x, %w64
  br i1 %xdone, label %py_next, label %px_body

px_body:
  %doff = mul i64 %x, %och64
  %dp = getelementptr i8, ptr %drow8, i64 %doff
  br i1 %is_ct3, label %do_pal, label %do_nonpal

do_pal:
  ; Extract palette index (supports bd=1,2,4,8); output 3 RGB channels (matches pbrt-v4 ReadPNG)
  %bit_pos = mul i64 %x, %bd64
  %byte_i = lshr i64 %bit_pos, 3
  %sub_b = and i64 %bit_pos, 7
  %sbp = getelementptr i8, ptr %srow, i64 %byte_i
  %psb = load i8, ptr %sbp, align 1
  %sb32 = zext i8 %psb to i32
  %rem_sh0 = sub i64 8, %bd64
  %rem_sh = sub i64 %rem_sh0, %sub_b
  %sh32 = trunc i64 %rem_sh to i32
  %shifted = lshr i32 %sb32, %sh32
  %bd32_sh = shl i32 1, %bd_cur
  %mask = sub i32 %bd32_sh, 1
  %pidx = and i32 %shifted, %mask
  %p_inb = icmp slt i32 %pidx, %plte_n_cur
  br i1 %p_inb, label %pal_ld, label %pal_oob
pal_ld:
  %pidx64 = zext i32 %pidx to i64
  %p3 = mul i64 %pidx64, 3
  %pp0 = getelementptr i8, ptr %plte_p, i64 %p3
  %p3_1 = add i64 %p3, 1
  %p3_2 = add i64 %p3, 2
  %pp1 = getelementptr i8, ptr %plte_p, i64 %p3_1
  %pp2 = getelementptr i8, ptr %plte_p, i64 %p3_2
  %pr = load i8, ptr %pp0, align 1
  %pg = load i8, ptr %pp1, align 1
  %pb = load i8, ptr %pp2, align 1
  br label %pal_st
pal_oob:
  br label %pal_st
pal_st:
  %sr = phi i8 [ %pr, %pal_ld ], [ 0, %pal_oob ]
  %sg = phi i8 [ %pg, %pal_ld ], [ 0, %pal_oob ]
  %sb_v = phi i8 [ %pb, %pal_ld ], [ 0, %pal_oob ]
  %dp1 = getelementptr i8, ptr %dp, i64 1
  %dp2 = getelementptr i8, ptr %dp, i64 2
  store i8 %sr, ptr %dp, align 1
  store i8 %sg, ptr %dp1, align 1
  store i8 %sb_v, ptr %dp2, align 1
  br label %px_next

do_nonpal:
  br i1 %is_bd16, label %do_16, label %chk_ga8

chk_ga8:
  ; 8-bit Gray+Alpha (ct=4): keep gray channel only (sample 0 of 2)
  br i1 %is_bd8, label %do_ga8, label %do_sub8

do_ga8:
  %ga_off = shl i64 %x, 1
  %ga_p = getelementptr i8, ptr %srow, i64 %ga_off
  %ga_v = load i8, ptr %ga_p, align 1
  store i8 %ga_v, ptr %dp, align 1
  br label %px_next

do_16:
  %dp16_base = getelementptr i16, ptr %drow16, i64 %doff
  br label %c16_loop
c16_loop:
  %ci = phi i64 [ 0, %do_16 ], [ %ci1, %c16_loop ]
  %xs = mul i64 %x, %spp64
  %xsc = add i64 %xs, %ci
  %soff = shl i64 %xsc, 1
  %soff1 = add i64 %soff, 1
  %sp_hi = getelementptr i8, ptr %srow, i64 %soff
  %sp_lo = getelementptr i8, ptr %srow, i64 %soff1
  %hi8 = load i8, ptr %sp_hi, align 1
  %lo8 = load i8, ptr %sp_lo, align 1
  %hi32 = zext i8 %hi8 to i32
  %lo32 = zext i8 %lo8 to i32
  %hi_sh = shl i32 %hi32, 8
  %u16v = or i32 %hi_sh, %lo32
  %vf = uitofp i32 %u16v to float
  %v0 = fdiv float %vf, 65535.0
  %vlin = call float @lml_srgb_to_linear(float %v0)
  %h16 = call i16 @lml_f32_to_half(float %vlin)
  %dp16 = getelementptr i16, ptr %dp16_base, i64 %ci
  store i16 %h16, ptr %dp16, align 2
  %ci1 = add i64 %ci, 1
  %cmore = icmp slt i64 %ci1, %och64
  br i1 %cmore, label %c16_loop, label %px_next

do_sub8:
  %gbp = mul i64 %x, %bd64
  %gbi = lshr i64 %gbp, 3
  %gsub = and i64 %gbp, 7
  %gsp = getelementptr i8, ptr %srow, i64 %gbi
  %gsb = load i8, ptr %gsp, align 1
  %gsb32 = zext i8 %gsb to i32
  %gsh0 = sub i64 8, %bd64
  %gsh = sub i64 %gsh0, %gsub
  %gsh32 = trunc i64 %gsh to i32
  %gval0 = lshr i32 %gsb32, %gsh32
  %gmax0 = shl i32 1, %bd_cur
  %gmax = sub i32 %gmax0, 1
  %gval = and i32 %gval0, %gmax
  %gsc0 = mul i32 %gval, 255
  %gsc = udiv i32 %gsc0, %gmax
  %gb = trunc i32 %gsc to i8
  store i8 %gb, ptr %dp, align 1
  br label %px_next

px_next:
  %x1 = add i64 %x, 1
  br label %px_loop

py_next:
  %y1 = add i64 %y, 1
  br label %py_loop

done_ok:
  call void @lml_free(ptr %raw)
  ret i32 1

fail_raw:
  call void @lml_free(ptr %raw)
  ret i32 0

fail_buf:
  call void @lml_buf_free(ptr %idat)
  br label %fail
fail:
  ret i32 0
}

; ============================================================================
; PNG Encoder (8-bit sRGB + Sub Filter + zlib + CRC32)
; ============================================================================

define internal void @png_push_chunk(ptr %bb, ptr %type4, ptr %data, i32 %len) nounwind {
entry:
  %len_be = alloca i32, align 4
  %crc_be = alloca i32, align 4
  %lb = call i32 @llvm.bswap.i32(i32 %len)
  store i32 %lb, ptr %len_be, align 4
  %e0 = call i32 @lml_buf_push_bytes(ptr %bb, ptr %len_be, i32 4)
  %e1 = call i32 @lml_buf_push_bytes(ptr %bb, ptr %type4, i32 4)
  %c1 = call i32 @lml_crc32(ptr %type4, i64 4, i32 0)
  %has_d = icmp sgt i32 %len, 0
  br i1 %has_d, label %push_d, label %finish
push_d:
  %e2 = call i32 @lml_buf_push_bytes(ptr %bb, ptr %data, i32 %len)
  %l64 = zext i32 %len to i64
  %c2 = call i32 @lml_crc32(ptr %data, i64 %l64, i32 %c1)
  br label %finish
finish:
  %crc = phi i32 [ %c1, %entry ], [ %c2, %push_d ]
  %cb = call i32 @llvm.bswap.i32(i32 %crc)
  store i32 %cb, ptr %crc_be, align 4
  %e3 = call i32 @lml_buf_push_bytes(ptr %bb, ptr %crc_be, i32 4)
  ret void
}

define internal i8 @png_f32_to_u8(float %v, i32 %srgb) nounwind memory(none) {
entry:
  %do_s = icmp ne i32 %srgb, 0
  br i1 %do_s, label %to_s, label %quant
to_s:
  %vs = call float @lml_linear_to_srgb(float %v)
  br label %quant
quant:
  %vq = phi float [ %vs, %to_s ], [ %v, %entry ]
  %vc = call float @lml_fclamp(float %vq, float 0.0, float 1.0)
  %f = call float @llvm.fmuladd.f32(float %vc, float 255.0, float 0.5)
  %i = fptosi float %f to i32
  %b = trunc i32 %i to i8
  ret i8 %b
}

define dso_local i32 @lml_png_encode(ptr %img, ptr %out_buf, ptr %out_len) nounwind {
entry:
  %ihdr = alloca [13 x i8], align 1
  %srgb_d = alloca [1 x i8], align 1
  %bb = alloca %struct.LmlByteBuf, align 8
  %zlen = alloca i64, align 8

  %p0 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %w = load i32, ptr %p0, align 4
  %h = load i32, ptr %p1, align 4
  %ch0 = load i32, ptr %p2, align 4
  %is1 = icmp eq i32 %ch0, 1
  %is4 = icmp sge i32 %ch0, 4
  %out_ch0 = select i1 %is4, i32 4, i32 3
  %out_ch = select i1 %is1, i32 1, i32 %out_ch0
  %ctype0 = select i1 %is4, i8 6, i8 2
  %ctype = select i1 %is1, i8 0, i8 %ctype0

  %w64 = sext i32 %w to i64
  %h64 = sext i32 %h to i64
  %ch64 = sext i32 %out_ch to i64
  %row_bytes = mul i64 %w64, %ch64
  %stride = add i64 %row_bytes, 1
  %raw_sz = mul i64 %h64, %stride
  %raw = call ptr @lml_alloc_zero(i64 %raw_sz)
  %row_tmp = call ptr @lml_alloc_zero(i64 %row_bytes)

  br label %yloop
yloop:
  %y = phi i32 [ 0, %entry ], [ %y1, %ynext ]
  %ydone = icmp sge i32 %y, %h
  br i1 %ydone, label %compress, label %xloop
xloop:
  %x = phi i32 [ 0, %yloop ], [ %x1, %xnext ]
  %xdone = icmp sge i32 %x, %w
  br i1 %xdone, label %filter_row, label %cloop
cloop:
  %c = phi i32 [ 0, %xloop ], [ %c1, %cloop ]
  %fv = call float @lml_img_get_channel(ptr %img, i32 %x, i32 %y, i32 %c, i32 1)
  %is_alpha = icmp eq i32 %c, 3
  %use_srgb = select i1 %is_alpha, i32 0, i32 1
  %b8 = call i8 @png_f32_to_u8(float %fv, i32 %use_srgb)
  %x64 = sext i32 %x to i64
  %c64 = sext i32 %c to i64
  %xc = mul i64 %x64, %ch64
  %off = add i64 %xc, %c64
  %tp = getelementptr i8, ptr %row_tmp, i64 %off
  store i8 %b8, ptr %tp, align 1
  %c1 = add i32 %c, 1
  %cmore = icmp slt i32 %c1, %out_ch
  br i1 %cmore, label %cloop, label %xnext
xnext:
  %x1 = add i32 %x, 1
  br label %xloop

filter_row:
  ; Apply PNG Filter 1 (Sub) for compact compression
  %y64 = sext i32 %y to i64
  %roff = mul i64 %y64, %stride
  %fp = getelementptr i8, ptr %raw, i64 %roff
  store i8 1, ptr %fp, align 1
  %d_off = add i64 %roff, 1
  %dp_row = getelementptr i8, ptr %raw, i64 %d_off
  br label %floop
floop:
  %fi = phi i64 [ 0, %filter_row ], [ %fi1, %floop ]
  %sp_f = getelementptr i8, ptr %row_tmp, i64 %fi
  %cur_b = load i8, ptr %sp_f, align 1
  %has_left = icmp sge i64 %fi, %ch64
  %li = sub i64 %fi, %ch64
  %li_safe = select i1 %has_left, i64 %li, i64 0
  %lp_f = getelementptr i8, ptr %row_tmp, i64 %li_safe
  %lb_raw = load i8, ptr %lp_f, align 1
  %left_b = select i1 %has_left, i8 %lb_raw, i8 0
  %diff_b = sub i8 %cur_b, %left_b
  %dp_f = getelementptr i8, ptr %dp_row, i64 %fi
  store i8 %diff_b, ptr %dp_f, align 1
  %fi1 = add i64 %fi, 1
  %fmore = icmp slt i64 %fi1, %row_bytes
  br i1 %fmore, label %floop, label %ynext

ynext:
  %y1 = add i32 %y, 1
  br label %yloop

compress:
  call void @lml_free(ptr %row_tmp)
  ; Allocate worst-case zlib buffer: raw_sz + raw_sz/1000 + 64
  %pad0 = lshr i64 %raw_sz, 8
  %zcap0 = add i64 %raw_sz, %pad0
  %zcap = add i64 %zcap0, 128
  %zbuf = call ptr @lml_alloc_zero(i64 %zcap)
  %zok = call i32 @lml_zlib_compress(ptr %raw, i64 %raw_sz, ptr %zbuf, i64 %zcap, ptr %zlen)
  call void @lml_free(ptr %raw)
  %z_good = icmp ne i32 %zok, 0
  br i1 %z_good, label %emit_png, label %fail_z

emit_png:
  call void @lml_buf_init(ptr %bb)
  %e_sig = call i32 @lml_buf_push_bytes(ptr %bb, ptr @c_png_sig, i32 8)

  ; IHDR (13 bytes)
  %w_be = call i32 @llvm.bswap.i32(i32 %w)
  %h_be = call i32 @llvm.bswap.i32(i32 %h)
  %ih0 = getelementptr [13 x i8], ptr %ihdr, i64 0, i64 0
  %ih4 = getelementptr [13 x i8], ptr %ihdr, i64 0, i64 4
  %ih8 = getelementptr [13 x i8], ptr %ihdr, i64 0, i64 8
  %ih9 = getelementptr [13 x i8], ptr %ihdr, i64 0, i64 9
  %ih10 = getelementptr [13 x i8], ptr %ihdr, i64 0, i64 10
  %ih11 = getelementptr [13 x i8], ptr %ihdr, i64 0, i64 11
  %ih12 = getelementptr [13 x i8], ptr %ihdr, i64 0, i64 12
  store i32 %w_be, ptr %ih0, align 1
  store i32 %h_be, ptr %ih4, align 1
  store i8 8, ptr %ih8, align 1
  store i8 %ctype, ptr %ih9, align 1
  store i8 0, ptr %ih10, align 1
  store i8 0, ptr %ih11, align 1
  store i8 0, ptr %ih12, align 1
  call void @png_push_chunk(ptr %bb, ptr @c_ihdr, ptr %ih0, i32 13)

  ; sRGB (1 byte = 0 perceptual)
  %s0 = getelementptr [1 x i8], ptr %srgb_d, i64 0, i64 0
  store i8 0, ptr %s0, align 1
  call void @png_push_chunk(ptr %bb, ptr @c_srgb, ptr %s0, i32 1)

  ; IDAT
  %zl64 = load i64, ptr %zlen, align 8
  %zl32 = trunc i64 %zl64 to i32
  call void @png_push_chunk(ptr %bb, ptr @c_idat, ptr %zbuf, i32 %zl32)
  call void @lml_free(ptr %zbuf)

  ; IEND
  call void @png_push_chunk(ptr %bb, ptr @c_iend, ptr null, i32 0)

  ; Copy out buffer cleanly
  %bdp = getelementptr %struct.LmlByteBuf, ptr %bb, i64 0, i32 0
  %blp = getelementptr %struct.LmlByteBuf, ptr %bb, i64 0, i32 1
  %bd = load ptr, ptr %bdp, align 8
  %bl32 = load i32, ptr %blp, align 4
  %bl = zext i32 %bl32 to i64
  %final = call ptr @lml_alloc_zero(i64 %bl)
  call void @llvm.memcpy.p0.p0.i64(ptr %final, ptr %bd, i64 %bl, i1 false)
  call void @lml_buf_free(ptr %bb)
  store ptr %final, ptr %out_buf, align 8
  store i64 %bl, ptr %out_len, align 8
  ret i32 1

fail_z:
  call void @lml_free(ptr %zbuf)
  ret i32 0
}

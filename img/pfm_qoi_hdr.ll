; lml-ext/img (pfm_qoi_hdr.ll) -- Portable Zero-CRT PFM, QOI, and Radiance RGBE (.hdr) codecs.

%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }
%struct.LmlByteBuf = type { ptr, i32, i32 }

declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare void @lml_buf_init(ptr)
declare void @lml_buf_free(ptr)
declare i32 @lml_buf_push_u8(ptr, i8)
declare i32 @lml_buf_push_cstr(ptr, ptr)
declare i32 @lml_buf_push_bytes(ptr, ptr, i32)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1)
declare i32 @llvm.bswap.i32(i32)
declare float @llvm.fabs.f32(float)
declare float @llvm.fmuladd.f32(float, float, float)
declare { i64, i1 } @llvm.umul.with.overflow.i64(i64, i64)
declare { i64, i1 } @llvm.uadd.with.overflow.i64(i64, i64)

declare float @lml_ldexpf(float, i32)
declare float @lml_frexpf(float, ptr)
declare float @lml_fclamp(float, float, float)
declare float @lml_linear_to_srgb(float)
declare float @lml_srgb_to_linear(float)
declare i32 @lml_parse_i64_n(ptr, i64, ptr, ptr)
declare i32 @lml_parse_f64_n(ptr, i64, ptr, ptr)
declare void @lml_fmt_i64(ptr, i64)
declare i32 @lml_img_init(ptr, i32, i32, i32, i32, i32)
declare void @lml_img_free(ptr)
declare float @lml_img_get_channel(ptr, i32, i32, i32, i32)

@s_pfm_rgb = private unnamed_addr constant [4 x i8] c"PF\0A\00", align 1
@s_pfm_gray = private unnamed_addr constant [4 x i8] c"Pf\0A\00", align 1
@s_pfm_scale = private unnamed_addr constant [7 x i8] c"\0A-1.0\0A\00", align 1
@s_sp = private unnamed_addr constant [2 x i8] c" \00", align 1
@s_hdr_head = private unnamed_addr constant [39 x i8] c"#?RADIANCE\0AFORMAT=32-bit_rle_rgbe\0A\0A-Y \00", align 1
@s_hdr_mid = private unnamed_addr constant [5 x i8] c" +X \00", align 1
@s_nl = private unnamed_addr constant [2 x i8] c"\0A\00", align 1

; ============================================================================
; PFM Decoder & Encoder (bottom-to-top rows matching pbrt-v4)
; ============================================================================

define internal i64 @skip_ws(ptr captures(none) %buf, i64 %len, i64 %pos0) nounwind memory(read) {
entry:
  br label %loop
loop:
  %p = phi i64 [ %pos0, %entry ], [ %p1, %chk ]
  %end = icmp sge i64 %p, %len
  br i1 %end, label %done, label %chk
chk:
  %bp = getelementptr i8, ptr %buf, i64 %p
  %b = load i8, ptr %bp, align 1
  %w0 = icmp eq i8 %b, 32
  %w1 = icmp eq i8 %b, 10
  %w2 = icmp eq i8 %b, 13
  %w3 = icmp eq i8 %b, 9
  %a0 = or i1 %w0, %w1
  %a1 = or i1 %w2, %w3
  %ws = or i1 %a0, %a1
  %p1 = add i64 %p, 1
  br i1 %ws, label %loop, label %done
done:
  ret i64 %p
}

define dso_local i32 @lml_pfm_decode(ptr %buf, i64 %len, ptr %out_img) nounwind {
entry:
  %w_val = alloca i64, align 8
  %h_val = alloca i64, align 8
  %sc_val = alloca double, align 8
  %end_p = alloca ptr, align 8
  %null_b = icmp eq ptr %buf, null
  %null_o = icmp eq ptr %out_img, null
  %lt8 = icmp slt i64 %len, 8
  %bad0 = or i1 %null_b, %null_o
  %bad = or i1 %bad0, %lt8
  br i1 %bad, label %fail, label %chk_m

chk_m:
  %b0 = load i8, ptr %buf, align 1
  %p1 = getelementptr i8, ptr %buf, i64 1
  %b1 = load i8, ptr %p1, align 1
  %isP = icmp eq i8 %b0, 80
  %isF = icmp eq i8 %b1, 70
  %isf = icmp eq i8 %b1, 102
  %isFf = or i1 %isF, %isf
  %mok = and i1 %isP, %isFf
  br i1 %mok, label %parse_hdr, label %fail

parse_hdr:
  %ch = select i1 %isF, i32 3, i32 1
  %buf_i = ptrtoint ptr %buf to i64
  %pos1 = call i64 @skip_ws(ptr %buf, i64 %len, i64 2)
  %ws1_ok = icmp sgt i64 %pos1, 2
  %p1_in = icmp slt i64 %pos1, %len
  %ok_p1 = and i1 %ws1_ok, %p1_in
  br i1 %ok_p1, label %parse_w, label %fail

parse_w:
  %rem1 = sub i64 %len, %pos1
  %wp = getelementptr i8, ptr %buf, i64 %pos1
  %wok = call i32 @lml_parse_i64_n(ptr %wp, i64 %rem1, ptr %end_p, ptr %w_val)
  %w_ok = icmp ne i32 %wok, 0
  br i1 %w_ok, label %parse_h, label %fail

parse_h:
  %ep1 = load ptr, ptr %end_p, align 8
  %ep1_i = ptrtoint ptr %ep1 to i64
  %off1 = sub i64 %ep1_i, %buf_i
  %pos2 = call i64 @skip_ws(ptr %buf, i64 %len, i64 %off1)
  %ws2_ok = icmp sgt i64 %pos2, %off1
  %p2_in = icmp slt i64 %pos2, %len
  %ok_p2 = and i1 %ws2_ok, %p2_in
  br i1 %ok_p2, label %parse_h2, label %fail

parse_h2:
  %rem2 = sub i64 %len, %pos2
  %hp = getelementptr i8, ptr %buf, i64 %pos2
  %hok = call i32 @lml_parse_i64_n(ptr %hp, i64 %rem2, ptr %end_p, ptr %h_val)
  %h_ok = icmp ne i32 %hok, 0
  br i1 %h_ok, label %parse_sc, label %fail

parse_sc:
  %ep2 = load ptr, ptr %end_p, align 8
  %ep2_i = ptrtoint ptr %ep2 to i64
  %off2 = sub i64 %ep2_i, %buf_i
  %pos3 = call i64 @skip_ws(ptr %buf, i64 %len, i64 %off2)
  %ws3_ok = icmp sgt i64 %pos3, %off2
  %p3_in = icmp slt i64 %pos3, %len
  %ok_p3 = and i1 %ws3_ok, %p3_in
  br i1 %ok_p3, label %parse_sc2, label %fail

parse_sc2:
  %rem3 = sub i64 %len, %pos3
  %sp = getelementptr i8, ptr %buf, i64 %pos3
  %sok = call i32 @lml_parse_f64_n(ptr %sp, i64 %rem3, ptr %end_p, ptr %sc_val)
  %s_ok = icmp ne i32 %sok, 0
  br i1 %s_ok, label %chk_term, label %fail

chk_term:
  %ep3 = load ptr, ptr %end_p, align 8
  %ep3_i = ptrtoint ptr %ep3 to i64
  %off3 = sub i64 %ep3_i, %buf_i
  %has_tr = icmp slt i64 %off3, %len
  br i1 %has_tr, label %rd_term, label %fail

rd_term:
  ; Accept single LF/whitespace or Windows CRLF ("\r\n") after scale line
  %trp0 = getelementptr i8, ptr %buf, i64 %off3
  %tr0 = load i8, ptr %trp0, align 1
  %tw0 = icmp eq i8 %tr0, 10
  %tw1 = icmp eq i8 %tr0, 13
  %tw2 = icmp eq i8 %tr0, 32
  %tw3 = icmp eq i8 %tr0, 9
  %ta0 = or i1 %tw0, %tw1
  %ta1 = or i1 %tw2, %tw3
  %tr_ws = or i1 %ta0, %ta1
  br i1 %tr_ws, label %chk_crlf, label %fail

chk_crlf:
  %off3_1 = add i64 %off3, 1
  %has_tr1 = icmp slt i64 %off3_1, %len
  %try_crlf = and i1 %tw1, %has_tr1
  br i1 %try_crlf, label %rd_lf, label %alloc_im

rd_lf:
  %trp1 = getelementptr i8, ptr %buf, i64 %off3_1
  %tr1 = load i8, ptr %trp1, align 1
  %is_lf = icmp eq i8 %tr1, 10
  %off3_2 = add i64 %off3, 2
  %doff_cr = select i1 %is_lf, i64 %off3_2, i64 %off3_1
  br label %alloc_im

alloc_im:
  %data_off = phi i64 [ %off3_1, %chk_crlf ], [ %doff_cr, %rd_lf ]
  %w64 = load i64, ptr %w_val, align 8
  %h64 = load i64, ptr %h_val, align 8
  %sc = load double, ptr %sc_val, align 8
  %w_pos = icmp sgt i64 %w64, 0
  %h_pos = icmp sgt i64 %h64, 0
  %w_fit = icmp sle i64 %w64, 2147483647
  %h_fit = icmp sle i64 %h64, 2147483647
  %wh_ok0 = and i1 %w_pos, %h_pos
  %wh_ok1 = and i1 %w_fit, %h_fit
  %wh_ok = and i1 %wh_ok0, %wh_ok1
  %doff_ok = icmp sle i64 %data_off, %len
  %sc_f = fptrunc double %sc to float
  %abs_sc = call float @llvm.fabs.f32(float %sc_f)
  %sc_pos = fcmp ogt float %abs_sc, 0.0
  %sc_fin = fcmp olt float %abs_sc, 0x7FF0000000000000
  %sc_ok = and i1 %sc_pos, %sc_fin
  %pre0 = and i1 %wh_ok, %doff_ok
  %pre_ok = and i1 %pre0, %sc_ok
  br i1 %pre_ok, label %chk_pfm_sz, label %fail

chk_pfm_sz:
  %is_be = fcmp ogt double %sc, 0.0
  %need_sc = fcmp one float %abs_sc, 1.0
  %w32 = trunc i64 %w64 to i32
  %h32 = trunc i64 %h64 to i32
  %ch64 = zext i32 %ch to i64
  %rf_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %w64, i64 %ch64)
  %row_floats = extractvalue { i64, i1 } %rf_ov, 0
  %ov1 = extractvalue { i64, i1 } %rf_ov, 1
  %tf_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %row_floats, i64 %h64)
  %tot_floats = extractvalue { i64, i1 } %tf_ov, 0
  %ov2 = extractvalue { i64, i1 } %tf_ov, 1
  %tb_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %tot_floats, i64 4)
  %tot_bytes = extractvalue { i64, i1 } %tb_ov, 0
  %ov3 = extractvalue { i64, i1 } %tb_ov, 1
  %ov12 = or i1 %ov1, %ov2
  %any_ov = or i1 %ov12, %ov3
  %no_ov = xor i1 %any_ov, true
  %rem_bytes = sub i64 %len, %data_off
  %fit_rem = icmp ule i64 %tot_bytes, %rem_bytes
  %fit = and i1 %no_ov, %fit_rem
  br i1 %fit, label %do_init, label %fail

do_init:
  %iok = call i32 @lml_img_init(ptr %out_img, i32 %w32, i32 %h32, i32 %ch, i32 2, i32 0)
  %ok_i = icmp ne i32 %iok, 0
  br i1 %ok_i, label %copy_rows, label %fail

copy_rows:
  %pixp = getelementptr %struct.LmlImage, ptr %out_img, i64 0, i32 6
  %dst = load ptr, ptr %pixp, align 8
  %src = getelementptr i8, ptr %buf, i64 %data_off
  br label %yloop
yloop:
  %y = phi i64 [ 0, %copy_rows ], [ %y1, %ynext ]
  %ydone = icmp sge i64 %y, %h64
  br i1 %ydone, label %done, label %xloop
xloop:
  %x = phi i64 [ 0, %yloop ], [ %x1, %xloop ]
  %hm1 = sub i64 %h64, 1
  %src_y = sub i64 %hm1, %y
  %srow = mul i64 %src_y, %row_floats
  %drow = mul i64 %y, %row_floats
  %sidx = add i64 %srow, %x
  %didx = add i64 %drow, %x
  %sbp = getelementptr i32, ptr %src, i64 %sidx
  %dbp = getelementptr float, ptr %dst, i64 %didx
  %raw = load i32, ptr %sbp, align 1
  %swp = call i32 @llvm.bswap.i32(i32 %raw)
  %val = select i1 %is_be, i32 %swp, i32 %raw
  %fv0 = bitcast i32 %val to float
  %fv_sc = fmul float %fv0, %abs_sc
  %fv = select i1 %need_sc, float %fv_sc, float %fv0
  store float %fv, ptr %dbp, align 4
  %x1 = add i64 %x, 1
  %xmore = icmp slt i64 %x1, %row_floats
  br i1 %xmore, label %xloop, label %ynext
ynext:
  %y1 = add i64 %y, 1
  br label %yloop
done:
  ret i32 1
fail:
  ret i32 0
}

define dso_local i32 @lml_pfm_encode(ptr %img, ptr %out_buf, ptr %out_len) nounwind {
entry:
  %hdr = alloca %struct.LmlByteBuf, align 8
  %n0 = icmp eq ptr %img, null
  %n1 = icmp eq ptr %out_buf, null
  %n2 = icmp eq ptr %out_len, null
  %na = or i1 %n0, %n1
  %nb = or i1 %na, %n2
  br i1 %nb, label %fail, label %chk_meta

chk_meta:
  %p0 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %p6 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 6
  %w = load i32, ptr %p0, align 4
  %h = load i32, ptr %p1, align 4
  %ch0 = load i32, ptr %p2, align 4
  %pix = load ptr, ptr %p6, align 8
  %bad_w = icmp sle i32 %w, 0
  %bad_h = icmp sle i32 %h, 0
  %bad_c = icmp sle i32 %ch0, 0
  %bad_p = icmp eq ptr %pix, null
  %bm0 = or i1 %bad_w, %bad_h
  %bm1 = or i1 %bad_c, %bad_p
  %bad_m = or i1 %bm0, %bm1
  br i1 %bad_m, label %fail, label %build_hdr

build_hdr:
  %is1 = icmp eq i32 %ch0, 1
  %out_ch = select i1 %is1, i32 1, i32 3

  call void @lml_buf_init(ptr %hdr)
  %mg = select i1 %is1, ptr @s_pfm_gray, ptr @s_pfm_rgb
  %e0 = call i32 @lml_buf_push_cstr(ptr %hdr, ptr %mg)
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  call void @lml_fmt_i64(ptr %hdr, i64 %w64)
  %e1 = call i32 @lml_buf_push_cstr(ptr %hdr, ptr @s_sp)
  call void @lml_fmt_i64(ptr %hdr, i64 %h64)
  %e2 = call i32 @lml_buf_push_cstr(ptr %hdr, ptr @s_pfm_scale)

  %hdp = getelementptr %struct.LmlByteBuf, ptr %hdr, i64 0, i32 0
  %hlp = getelementptr %struct.LmlByteBuf, ptr %hdr, i64 0, i32 1
  %hd = load ptr, ptr %hdp, align 8
  %hl32 = load i32, ptr %hlp, align 4
  %ok0 = icmp ne i32 %e0, 0
  %ok1 = icmp ne i32 %e1, 0
  %ok2 = icmp ne i32 %e2, 0
  %ok_hd = icmp ne ptr %hd, null
  %ok_hl = icmp sgt i32 %hl32, 0
  %ha = and i1 %ok0, %ok1
  %hb = and i1 %ok2, %ok_hd
  %hc = and i1 %ha, %hb
  %hdr_ok = and i1 %hc, %ok_hl
  br i1 %hdr_ok, label %calc_sz, label %fail_hdr

calc_sz:
  %hl = zext i32 %hl32 to i64
  %ch64 = zext i32 %out_ch to i64
  %wh_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %w64, i64 %h64)
  %wh = extractvalue { i64, i1 } %wh_ov, 0
  %ov1 = extractvalue { i64, i1 } %wh_ov, 1
  %nf_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %wh, i64 %ch64)
  %nf = extractvalue { i64, i1 } %nf_ov, 0
  %ov2 = extractvalue { i64, i1 } %nf_ov, 1
  %fb_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %nf, i64 4)
  %fbytes = extractvalue { i64, i1 } %fb_ov, 0
  %ov3 = extractvalue { i64, i1 } %fb_ov, 1
  %tot_ov = call { i64, i1 } @llvm.uadd.with.overflow.i64(i64 %hl, i64 %fbytes)
  %tot = extractvalue { i64, i1 } %tot_ov, 0
  %ov4 = extractvalue { i64, i1 } %tot_ov, 1
  %oa = or i1 %ov1, %ov2
  %ob = or i1 %ov3, %ov4
  %any_ov = or i1 %oa, %ob
  br i1 %any_ov, label %fail_hdr, label %alloc_buf

alloc_buf:
  %buf = call ptr @lml_alloc_zero(i64 %tot)
  %buf_null = icmp eq ptr %buf, null
  br i1 %buf_null, label %fail_hdr, label %copy_hdr

copy_hdr:
  call void @llvm.memcpy.p0.p0.i64(ptr %buf, ptr %hd, i64 %hl, i1 false)
  call void @lml_buf_free(ptr %hdr)

  %dst = getelementptr i8, ptr %buf, i64 %hl
  br label %yloop
yloop:
  %y = phi i32 [ 0, %copy_hdr ], [ %y1, %ynext ]
  %ydone = icmp sge i32 %y, %h
  br i1 %ydone, label %done, label %xloop
xloop:
  %x = phi i32 [ 0, %yloop ], [ %x1, %xnext ]
  %xdone = icmp sge i32 %x, %w
  br i1 %xdone, label %ynext, label %cloop
cloop:
  %c = phi i32 [ 0, %xloop ], [ %c1, %cloop ]
  %hm1 = sub i32 %h, 1
  %sy = sub i32 %hm1, %y
  %fv = call float @lml_img_get_channel(ptr %img, i32 %x, i32 %sy, i32 %c, i32 1)
  %y64 = zext i32 %y to i64
  %x64 = zext i32 %x to i64
  %c64 = zext i32 %c to i64
  %yw = mul i64 %y64, %w64
  %px = add i64 %yw, %x64
  %pc = mul i64 %px, %ch64
  %idx = add i64 %pc, %c64
  %fp = getelementptr float, ptr %dst, i64 %idx
  store float %fv, ptr %fp, align 1
  %c1 = add i32 %c, 1
  %cmore = icmp slt i32 %c1, %out_ch
  br i1 %cmore, label %cloop, label %xnext
xnext:
  %x1 = add i32 %x, 1
  br label %xloop
ynext:
  %y1 = add i32 %y, 1
  br label %yloop
done:
  store ptr %buf, ptr %out_buf, align 8
  store i64 %tot, ptr %out_len, align 8
  ret i32 1
fail_hdr:
  call void @lml_buf_free(ptr %hdr)
  ret i32 0
fail:
  ret i32 0
}

; ============================================================================
; QOI (Quite OK Image) Decoder & Encoder
; ============================================================================

define internal i32 @qoi_hash(i8 %r, i8 %g, i8 %b, i8 %a) nounwind memory(none) {
entry:
  %r32 = zext i8 %r to i32
  %g32 = zext i8 %g to i32
  %b32 = zext i8 %b to i32
  %a32 = zext i8 %a to i32
  %t0 = mul i32 %r32, 3
  %t1 = mul i32 %g32, 5
  %t2 = mul i32 %b32, 7
  %t3 = mul i32 %a32, 11
  %s0 = add i32 %t0, %t1
  %s1 = add i32 %t2, %t3
  %s = add i32 %s0, %s1
  %res = and i32 %s, 63
  ret i32 %res
}

define dso_local i32 @lml_qoi_decode(ptr %buf, i64 %len, ptr %out_img) nounwind {
entry:
  %idx_arr = alloca [64 x i32], align 4
  %null_b = icmp eq ptr %buf, null
  %null_o = icmp eq ptr %out_img, null
  %lt22 = icmp slt i64 %len, 22
  %bad0 = or i1 %null_b, %null_o
  %bad = or i1 %bad0, %lt22
  br i1 %bad, label %fail, label %chk_hdr

chk_hdr:
  %m0 = load i8, ptr %buf, align 1
  %p1 = getelementptr i8, ptr %buf, i64 1
  %p2 = getelementptr i8, ptr %buf, i64 2
  %p3 = getelementptr i8, ptr %buf, i64 3
  %m1 = load i8, ptr %p1, align 1
  %m2 = load i8, ptr %p2, align 1
  %m3 = load i8, ptr %p3, align 1
  %ok0 = icmp eq i8 %m0, 113
  %ok1 = icmp eq i8 %m1, 111
  %ok2 = icmp eq i8 %m2, 105
  %ok3 = icmp eq i8 %m3, 102
  %a0 = and i1 %ok0, %ok1
  %a1 = and i1 %ok2, %ok3
  %mok = and i1 %a0, %a1
  br i1 %mok, label %chk_end_marker, label %fail

chk_end_marker:
  ; Verify 8-byte QOI end marker: 00 00 00 00 00 00 00 01
  %end_src = sub i64 %len, 8
  br label %em_loop
em_loop:
  %ei = phi i64 [ 0, %chk_end_marker ], [ %ei1, %em_ok ]
  %eoff = add i64 %end_src, %ei
  %ep = getelementptr i8, ptr %buf, i64 %eoff
  %eb = load i8, ptr %ep, align 1
  %is7 = icmp eq i64 %ei, 7
  %exp_eb = select i1 %is7, i8 1, i8 0
  %em_eq = icmp eq i8 %eb, %exp_eb
  br i1 %em_eq, label %em_ok, label %fail
em_ok:
  %ei1 = add i64 %ei, 1
  %emore = icmp slt i64 %ei1, 8
  br i1 %emore, label %em_loop, label %read_hdr

read_hdr:
  %wp = getelementptr i8, ptr %buf, i64 4
  %hp = getelementptr i8, ptr %buf, i64 8
  %cp = getelementptr i8, ptr %buf, i64 12
  %csp = getelementptr i8, ptr %buf, i64 13
  %w_be = load i32, ptr %wp, align 1
  %h_be = load i32, ptr %hp, align 1
  %w = call i32 @llvm.bswap.i32(i32 %w_be)
  %h = call i32 @llvm.bswap.i32(i32 %h_be)
  %ch8 = load i8, ptr %cp, align 1
  %cs8 = load i8, ptr %csp, align 1
  %ch = zext i8 %ch8 to i32
  %cs_ok = icmp ule i8 %cs8, 1
  %is_lin = icmp eq i8 %cs8, 1
  %enc_v = select i1 %is_lin, i32 0, i32 1
  %ch_ok = icmp uge i32 %ch, 3
  %ch_ok2 = icmp ule i32 %ch, 4
  %wh_ok = icmp sgt i32 %w, 0
  %h_ok = icmp sgt i32 %h, 0
  %v0 = and i1 %ch_ok, %ch_ok2
  %v1 = and i1 %wh_ok, %h_ok
  %v2 = and i1 %v0, %v1
  %vok = and i1 %v2, %cs_ok
  br i1 %vok, label %init_im, label %fail

init_im:
  %iok = call i32 @lml_img_init(ptr %out_img, i32 %w, i32 %h, i32 %ch, i32 0, i32 %enc_v)
  %ok_i = icmp ne i32 %iok, 0
  br i1 %ok_i, label %prep, label %fail

prep:
  call void @llvm.memset.p0.i8.i64(ptr %idx_arr, i8 0, i64 256, i1 false)
  %pixp = getelementptr %struct.LmlImage, ptr %out_img, i64 0, i32 6
  %dst = load ptr, ptr %pixp, align 8
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %npix = mul i64 %w64, %h64
  %ch64 = zext i32 %ch to i64
  br label %loop

loop:
  %pi = phi i64 [ 0, %prep ], [ %pi1, %next_px ]
  %sp = phi i64 [ 14, %prep ], [ %sp_n, %next_px ]
  %run = phi i32 [ 0, %prep ], [ %run_n, %next_px ]
  %pr = phi i8 [ 0, %prep ], [ %nr, %next_px ]
  %pg = phi i8 [ 0, %prep ], [ %ng, %next_px ]
  %pb = phi i8 [ 0, %prep ], [ %nb, %next_px ]
  %pa = phi i8 [ -1, %prep ], [ %na, %next_px ]
  %done = icmp sge i64 %pi, %npix
  br i1 %done, label %chk_done, label %chk_run

chk_run:
  %in_run = icmp sgt i32 %run, 0
  br i1 %in_run, label %dec_run, label %read_op
dec_run:
  %run_m1 = sub i32 %run, 1
  br label %store_px

read_op:
  ; Reject truncated QOI streams (never silently pad remaining pixels)
  %has_src = icmp slt i64 %sp, %end_src
  br i1 %has_src, label %load_b1, label %fail_img
load_b1:
  %bp0 = getelementptr i8, ptr %buf, i64 %sp
  %b1 = load i8, ptr %bp0, align 1
  %sp1 = add i64 %sp, 1
  %is_rgb = icmp eq i8 %b1, -2 ; 0xFE
  br i1 %is_rgb, label %op_rgb_chk, label %chk_rgba
op_rgb_chk:
  %sp_rgb = add i64 %sp1, 3
  %rgb_ok = icmp sle i64 %sp_rgb, %end_src
  br i1 %rgb_ok, label %op_rgb, label %fail_img
op_rgb:
  %rp = getelementptr i8, ptr %buf, i64 %sp1
  %sp2 = add i64 %sp1, 1
  %sp3 = add i64 %sp1, 2
  %gp = getelementptr i8, ptr %buf, i64 %sp2
  %bp = getelementptr i8, ptr %buf, i64 %sp3
  %r_rgb = load i8, ptr %rp, align 1
  %g_rgb = load i8, ptr %gp, align 1
  %b_rgb = load i8, ptr %bp, align 1
  br label %upd_idx

chk_rgba:
  %is_rgba = icmp eq i8 %b1, -1 ; 0xFF
  br i1 %is_rgba, label %op_rgba_chk, label %chk_tag
op_rgba_chk:
  %sp_rgba = add i64 %sp1, 4
  %rgba_ok = icmp sle i64 %sp_rgba, %end_src
  br i1 %rgba_ok, label %op_rgba, label %fail_img
op_rgba:
  %rap = getelementptr i8, ptr %buf, i64 %sp1
  %sa2 = add i64 %sp1, 1
  %sa3 = add i64 %sp1, 2
  %sa4 = add i64 %sp1, 3
  %gap = getelementptr i8, ptr %buf, i64 %sa2
  %bap = getelementptr i8, ptr %buf, i64 %sa3
  %aap = getelementptr i8, ptr %buf, i64 %sa4
  %r_rgba = load i8, ptr %rap, align 1
  %g_rgba = load i8, ptr %gap, align 1
  %b_rgba = load i8, ptr %bap, align 1
  %a_rgba = load i8, ptr %aap, align 1
  br label %upd_idx

chk_tag:
  %tag = and i8 %b1, -64 ; 0xC0
  %is_idx = icmp eq i8 %tag, 0
  br i1 %is_idx, label %op_idx, label %chk_diff
op_idx:
  %ix = zext i8 %b1 to i64
  %ip = getelementptr [64 x i32], ptr %idx_arr, i64 0, i64 %ix
  %pk = load i32, ptr %ip, align 4
  %r_ix = trunc i32 %pk to i8
  %pk8 = lshr i32 %pk, 8
  %g_ix = trunc i32 %pk8 to i8
  %pk16 = lshr i32 %pk, 16
  %b_ix = trunc i32 %pk16 to i8
  %pk24 = lshr i32 %pk, 24
  %a_ix = trunc i32 %pk24 to i8
  br label %upd_idx

chk_diff:
  %is_diff = icmp eq i8 %tag, 64 ; 0x40
  br i1 %is_diff, label %op_diff, label %chk_luma
op_diff:
  %b1_32 = zext i8 %b1 to i32
  %dr0 = lshr i32 %b1_32, 4
  %dr1 = and i32 %dr0, 3
  %dr = sub i32 %dr1, 2
  %dg0 = lshr i32 %b1_32, 2
  %dg1 = and i32 %dg0, 3
  %dg = sub i32 %dg1, 2
  %db1 = and i32 %b1_32, 3
  %db = sub i32 %db1, 2
  %dr8 = trunc i32 %dr to i8
  %dg8 = trunc i32 %dg to i8
  %db8 = trunc i32 %db to i8
  %r_df = add i8 %pr, %dr8
  %g_df = add i8 %pg, %dg8
  %b_df = add i8 %pb, %db8
  br label %upd_idx

chk_luma:
  %is_luma = icmp eq i8 %tag, -128 ; 0x80
  br i1 %is_luma, label %op_luma_chk, label %op_run
op_luma_chk:
  %sp_luma = add i64 %sp1, 1
  %luma_ok = icmp sle i64 %sp_luma, %end_src
  br i1 %luma_ok, label %op_luma, label %fail_img
op_luma:
  %b2p = getelementptr i8, ptr %buf, i64 %sp1
  %b2 = load i8, ptr %b2p, align 1
  %l1 = and i8 %b1, 63
  %l1_32 = zext i8 %l1 to i32
  %vg = sub i32 %l1_32, 32
  %b2_32 = zext i8 %b2 to i32
  %lr0 = lshr i32 %b2_32, 4
  %lr1 = and i32 %lr0, 15
  %lr2 = sub i32 %lr1, 8
  %vr = add i32 %vg, %lr2
  %lb1 = and i32 %b2_32, 15
  %lb2 = sub i32 %lb1, 8
  %vb = add i32 %vg, %lb2
  %vr8 = trunc i32 %vr to i8
  %vg8 = trunc i32 %vg to i8
  %vb8 = trunc i32 %vb to i8
  %r_lm = add i8 %pr, %vr8
  %g_lm = add i8 %pg, %vg8
  %b_lm = add i8 %pb, %vb8
  br label %upd_idx

op_run:
  %rl = and i8 %b1, 63
  %run_v = zext i8 %rl to i32
  br label %store_px

upd_idx:
  %ur = phi i8 [ %r_rgb, %op_rgb ], [ %r_rgba, %op_rgba ], [ %r_ix, %op_idx ], [ %r_df, %op_diff ], [ %r_lm, %op_luma ]
  %ug = phi i8 [ %g_rgb, %op_rgb ], [ %g_rgba, %op_rgba ], [ %g_ix, %op_idx ], [ %g_df, %op_diff ], [ %g_lm, %op_luma ]
  %ub = phi i8 [ %b_rgb, %op_rgb ], [ %b_rgba, %op_rgba ], [ %b_ix, %op_idx ], [ %b_df, %op_diff ], [ %b_lm, %op_luma ]
  %ua = phi i8 [ %pa, %op_rgb ], [ %a_rgba, %op_rgba ], [ %a_ix, %op_idx ], [ %pa, %op_diff ], [ %pa, %op_luma ]
  %sp_u = phi i64 [ %sp_rgb, %op_rgb ], [ %sp_rgba, %op_rgba ], [ %sp1, %op_idx ], [ %sp1, %op_diff ], [ %sp_luma, %op_luma ]
  %hidx = call i32 @qoi_hash(i8 %ur, i8 %ug, i8 %ub, i8 %ua)
  %hidx64 = zext i32 %hidx to i64
  %ur32 = zext i8 %ur to i32
  %ug32 = zext i8 %ug to i32
  %ub32 = zext i8 %ub to i32
  %ua32 = zext i8 %ua to i32
  %ug_s = shl i32 %ug32, 8
  %ub_s = shl i32 %ub32, 16
  %ua_s = shl i32 %ua32, 24
  %p01 = or i32 %ur32, %ug_s
  %p23 = or i32 %ub_s, %ua_s
  %pk_u = or i32 %p01, %p23
  %hp_u = getelementptr [64 x i32], ptr %idx_arr, i64 0, i64 %hidx64
  store i32 %pk_u, ptr %hp_u, align 4
  br label %store_px

store_px:
  %nr = phi i8 [ %pr, %dec_run ], [ %pr, %op_run ], [ %ur, %upd_idx ]
  %ng = phi i8 [ %pg, %dec_run ], [ %pg, %op_run ], [ %ug, %upd_idx ]
  %nb = phi i8 [ %pb, %dec_run ], [ %pb, %op_run ], [ %ub, %upd_idx ]
  %na = phi i8 [ %pa, %dec_run ], [ %pa, %op_run ], [ %ua, %upd_idx ]
  %sp_n = phi i64 [ %sp, %dec_run ], [ %sp1, %op_run ], [ %sp_u, %upd_idx ]
  %run_n = phi i32 [ %run_m1, %dec_run ], [ %run_v, %op_run ], [ 0, %upd_idx ]

  %doff = mul i64 %pi, %ch64
  %d0 = getelementptr i8, ptr %dst, i64 %doff
  %do1 = add i64 %doff, 1
  %do2 = add i64 %doff, 2
  %d1 = getelementptr i8, ptr %dst, i64 %do1
  %d2 = getelementptr i8, ptr %dst, i64 %do2
  store i8 %nr, ptr %d0, align 1
  store i8 %ng, ptr %d1, align 1
  store i8 %nb, ptr %d2, align 1
  %has_a = icmp eq i32 %ch, 4
  br i1 %has_a, label %st_a, label %next_px
st_a:
  %do3 = add i64 %doff, 3
  %d3 = getelementptr i8, ptr %dst, i64 %do3
  store i8 %na, ptr %d3, align 1
  br label %next_px
next_px:
  %pi1 = add i64 %pi, 1
  br label %loop

chk_done:
  %run_z = icmp eq i32 %run, 0
  %sp_at_end = icmp eq i64 %sp, %end_src
  %fin_ok = and i1 %run_z, %sp_at_end
  br i1 %fin_ok, label %ok, label %fail_img

ok:
  ret i32 1
fail_img:
  call void @lml_img_free(ptr %out_img)
  ret i32 0
fail:
  ret i32 0
}

define internal i8 @to_srgb_u8(float %v) nounwind memory(none) {
entry:
  %s = call float @lml_linear_to_srgb(float %v)
  %c = call float @lml_fclamp(float %s, float 0.0, float 1.0)
  %f = call float @llvm.fmuladd.f32(float %c, float 255.0, float 0.5)
  %i = fptosi float %f to i32
  %b = trunc i32 %i to i8
  ret i8 %b
}

define dso_local i32 @lml_qoi_encode(ptr %img, ptr %out_buf, ptr %out_len) nounwind {
entry:
  %idx_arr = alloca [64 x i32], align 4
  %n0 = icmp eq ptr %img, null
  %n1 = icmp eq ptr %out_buf, null
  %n2 = icmp eq ptr %out_len, null
  %na = or i1 %n0, %n1
  %nb = or i1 %na, %n2
  br i1 %nb, label %fail, label %chk_meta

chk_meta:
  %p0 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %p6 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 6
  %w = load i32, ptr %p0, align 4
  %h = load i32, ptr %p1, align 4
  %ch0 = load i32, ptr %p2, align 4
  %pix = load ptr, ptr %p6, align 8
  %bad_w = icmp sle i32 %w, 0
  %bad_h = icmp sle i32 %h, 0
  %bad_c = icmp sle i32 %ch0, 0
  %bad_p = icmp eq ptr %pix, null
  %bm0 = or i1 %bad_w, %bad_h
  %bm1 = or i1 %bad_c, %bad_p
  %bad_m = or i1 %bm0, %bm1
  br i1 %bad_m, label %fail, label %calc_sz

calc_sz:
  %has_a = icmp sge i32 %ch0, 4
  %ch = select i1 %has_a, i32 4, i32 3

  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %np_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %w64, i64 %h64)
  %npix = extractvalue { i64, i1 } %np_ov, 0
  %ov1 = extractvalue { i64, i1 } %np_ov, 1
  %m0_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %npix, i64 5)
  %max_sz0 = extractvalue { i64, i1 } %m0_ov, 0
  %ov2 = extractvalue { i64, i1 } %m0_ov, 1
  %ms_ov = call { i64, i1 } @llvm.uadd.with.overflow.i64(i64 %max_sz0, i64 24)
  %max_sz = extractvalue { i64, i1 } %ms_ov, 0
  %ov3 = extractvalue { i64, i1 } %ms_ov, 1
  %ov12 = or i1 %ov1, %ov2
  %any_ov = or i1 %ov12, %ov3
  br i1 %any_ov, label %fail, label %alloc_buf

alloc_buf:
  %buf = call ptr @lml_alloc_zero(i64 %max_sz)
  %buf_null = icmp eq ptr %buf, null
  br i1 %buf_null, label %fail, label %write_hdr

write_hdr:
  call void @llvm.memset.p0.i8.i64(ptr %idx_arr, i8 0, i64 256, i1 false)

  ; Header: 'q','o','i','f', w(BE), h(BE), ch, colorspace=0 (sRGB + linear alpha)
  store i8 113, ptr %buf, align 1
  %h1 = getelementptr i8, ptr %buf, i64 1
  %h2 = getelementptr i8, ptr %buf, i64 2
  %h3 = getelementptr i8, ptr %buf, i64 3
  store i8 111, ptr %h1, align 1
  store i8 105, ptr %h2, align 1
  store i8 102, ptr %h3, align 1
  %w_be = call i32 @llvm.bswap.i32(i32 %w)
  %h_be = call i32 @llvm.bswap.i32(i32 %h)
  %wp = getelementptr i8, ptr %buf, i64 4
  %hp = getelementptr i8, ptr %buf, i64 8
  %cp = getelementptr i8, ptr %buf, i64 12
  %csp = getelementptr i8, ptr %buf, i64 13
  store i32 %w_be, ptr %wp, align 1
  store i32 %h_be, ptr %hp, align 1
  %ch8 = trunc i32 %ch to i8
  store i8 %ch8, ptr %cp, align 1
  store i8 0, ptr %csp, align 1
  br label %loop

loop:
  %pi = phi i64 [ 0, %write_hdr ], [ %pi1, %next ]
  %op = phi i64 [ 14, %write_hdr ], [ %op_n, %next ]
  %run = phi i32 [ 0, %write_hdr ], [ %run_n, %next ]
  %pr = phi i8 [ 0, %write_hdr ], [ %r, %next ]
  %pg = phi i8 [ 0, %write_hdr ], [ %g, %next ]
  %pb = phi i8 [ 0, %write_hdr ], [ %b, %next ]
  %pa = phi i8 [ -1, %write_hdr ], [ %a, %next ]
  %done = icmp sge i64 %pi, %npix
  br i1 %done, label %finish, label %pixel

pixel:
  %y64 = udiv i64 %pi, %w64
  %x64 = urem i64 %pi, %w64
  %x = trunc i64 %x64 to i32
  %y = trunc i64 %y64 to i32
  %rf = call float @lml_img_get_channel(ptr %img, i32 %x, i32 %y, i32 0, i32 1)
  %gf = call float @lml_img_get_channel(ptr %img, i32 %x, i32 %y, i32 1, i32 1)
  %bf = call float @lml_img_get_channel(ptr %img, i32 %x, i32 %y, i32 2, i32 1)
  %r = call i8 @to_srgb_u8(float %rf)
  %g = call i8 @to_srgb_u8(float %gf)
  %b = call i8 @to_srgb_u8(float %bf)
  br i1 %has_a, label %get_a, label %no_a
get_a:
  %af = call float @lml_img_get_channel(ptr %img, i32 %x, i32 %y, i32 3, i32 1)
  %ac = call float @lml_fclamp(float %af, float 0.0, float 1.0)
  %a255 = call float @llvm.fmuladd.f32(float %ac, float 255.0, float 0.5)
  %ai = fptosi float %a255 to i32
  %ab = trunc i32 %ai to i8
  br label %chk_same
no_a:
  br label %chk_same
chk_same:
  %a = phi i8 [ %ab, %get_a ], [ -1, %no_a ]
  %er = icmp eq i8 %r, %pr
  %eg = icmp eq i8 %g, %pg
  %eb = icmp eq i8 %b, %pb
  %ea = icmp eq i8 %a, %pa
  %s0 = and i1 %er, %eg
  %s1 = and i1 %eb, %ea
  %same = and i1 %s0, %s1
  %pi1 = add i64 %pi, 1
  %is_last = icmp eq i64 %pi1, %npix
  br i1 %same, label %do_run, label %flush_run

do_run:
  %run1 = add i32 %run, 1
  %max_r = icmp eq i32 %run1, 62
  %emit_r = or i1 %max_r, %is_last
  br i1 %emit_r, label %emit_run_now, label %next
emit_run_now:
  %rm1 = sub i32 %run1, 1
  %rb32 = or i32 %rm1, 192 ; 0xC0
  %rb = trunc i32 %rb32 to i8
  %orp = getelementptr i8, ptr %buf, i64 %op
  store i8 %rb, ptr %orp, align 1
  %op_r = add i64 %op, 1
  br label %next

flush_run:
  %has_r = icmp sgt i32 %run, 0
  br i1 %has_r, label %do_flush_r, label %encode_px
do_flush_r:
  %frm1 = sub i32 %run, 1
  %frb32 = or i32 %frm1, 192
  %frb = trunc i32 %frb32 to i8
  %forp = getelementptr i8, ptr %buf, i64 %op
  store i8 %frb, ptr %forp, align 1
  %op_fr = add i64 %op, 1
  br label %encode_px

encode_px:
  %op0 = phi i64 [ %op, %flush_run ], [ %op_fr, %do_flush_r ]
  %hidx = call i32 @qoi_hash(i8 %r, i8 %g, i8 %b, i8 %a)
  %hidx64 = zext i32 %hidx to i64
  %r32 = zext i8 %r to i32
  %g32 = zext i8 %g to i32
  %b32 = zext i8 %b to i32
  %a32 = zext i8 %a to i32
  %gs = shl i32 %g32, 8
  %bs = shl i32 %b32, 16
  %as = shl i32 %a32, 24
  %q01 = or i32 %r32, %gs
  %q23 = or i32 %bs, %as
  %pk = or i32 %q01, %q23
  %ip = getelementptr [64 x i32], ptr %idx_arr, i64 0, i64 %hidx64
  %old_pk = load i32, ptr %ip, align 4
  %hit = icmp eq i32 %old_pk, %pk
  br i1 %hit, label %emit_idx, label %store_h

emit_idx:
  %ib = trunc i32 %hidx to i8
  %oip = getelementptr i8, ptr %buf, i64 %op0
  store i8 %ib, ptr %oip, align 1
  %op_ix = add i64 %op0, 1
  br label %next

store_h:
  store i32 %pk, ptr %ip, align 4
  %same_a = icmp eq i8 %a, %pa
  br i1 %same_a, label %emit_rgb, label %emit_rgba

emit_rgb:
  %ep0 = getelementptr i8, ptr %buf, i64 %op0
  %o1 = add i64 %op0, 1
  %o2 = add i64 %op0, 2
  %o3 = add i64 %op0, 3
  %ep1 = getelementptr i8, ptr %buf, i64 %o1
  %ep2 = getelementptr i8, ptr %buf, i64 %o2
  %ep3 = getelementptr i8, ptr %buf, i64 %o3
  store i8 -2, ptr %ep0, align 1 ; 0xFE
  store i8 %r, ptr %ep1, align 1
  store i8 %g, ptr %ep2, align 1
  store i8 %b, ptr %ep3, align 1
  %op_rgb = add i64 %op0, 4
  br label %next

emit_rgba:
  %ap0 = getelementptr i8, ptr %buf, i64 %op0
  %ao1 = add i64 %op0, 1
  %ao2 = add i64 %op0, 2
  %ao3 = add i64 %op0, 3
  %ao4 = add i64 %op0, 4
  %ap1 = getelementptr i8, ptr %buf, i64 %ao1
  %ap2 = getelementptr i8, ptr %buf, i64 %ao2
  %ap3 = getelementptr i8, ptr %buf, i64 %ao3
  %ap4 = getelementptr i8, ptr %buf, i64 %ao4
  store i8 -1, ptr %ap0, align 1 ; 0xFF
  store i8 %r, ptr %ap1, align 1
  store i8 %g, ptr %ap2, align 1
  store i8 %b, ptr %ap3, align 1
  store i8 %a, ptr %ap4, align 1
  %op_rgba = add i64 %op0, 5
  br label %next

next:
  %op_n = phi i64 [ %op, %do_run ], [ %op_r, %emit_run_now ], [ %op_ix, %emit_idx ], [ %op_rgb, %emit_rgb ], [ %op_rgba, %emit_rgba ]
  %run_n = phi i32 [ %run1, %do_run ], [ 0, %emit_run_now ], [ 0, %emit_idx ], [ 0, %emit_rgb ], [ 0, %emit_rgba ]
  br label %loop

finish:
  ; 8-byte QOI end marker: 0,0,0,0,0,0,0,1
  %endp = getelementptr i8, ptr %buf, i64 %op
  call void @llvm.memset.p0.i8.i64(ptr %endp, i8 0, i64 7, i1 false)
  %o7 = add i64 %op, 7
  %p7 = getelementptr i8, ptr %buf, i64 %o7
  store i8 1, ptr %p7, align 1
  %tot = add i64 %op, 8
  store ptr %buf, ptr %out_buf, align 8
  store i64 %tot, ptr %out_len, align 8
  ret i32 1
fail:
  ret i32 0
}

; ============================================================================
; Radiance RGBE (.hdr) Decoder & Encoder
; ============================================================================

define dso_local i32 @lml_hdr_decode(ptr %buf, i64 %len, ptr %out_img) nounwind {
entry:
  %h_val = alloca i64, align 8
  %w_val = alloca i64, align 8
  %end_p = alloca ptr, align 8
  %null_b = icmp eq ptr %buf, null
  %null_o = icmp eq ptr %out_img, null
  %lt12 = icmp slt i64 %len, 12
  %bad0 = or i1 %null_b, %null_o
  %bad = or i1 %bad0, %lt12
  br i1 %bad, label %fail, label %chk_magic

chk_magic:
  %m0 = load i8, ptr %buf, align 1
  %mp1 = getelementptr i8, ptr %buf, i64 1
  %m1 = load i8, ptr %mp1, align 1
  %is_h0 = icmp eq i8 %m0, 35 ; '#'
  %is_h1 = icmp eq i8 %m1, 63 ; '?'
  %magic_ok = and i1 %is_h0, %is_h1
  br i1 %magic_ok, label %find_hdr, label %fail

find_hdr:
  ; Find blank line ("\n\n", "\r\n\r\n", "\n\r\n", "\r\n\n") separating header from resolution line
  %i = phi i64 [ 0, %chk_magic ], [ %i1, %find_hdr_next ]
  %i1 = add i64 %i, 1
  %oob = icmp sge i64 %i1, %len
  br i1 %oob, label %fail, label %chk_nl
chk_nl:
  %p0 = getelementptr i8, ptr %buf, i64 %i
  %c0 = load i8, ptr %p0, align 1
  %is0 = icmp eq i8 %c0, 10
  br i1 %is0, label %chk_nl2, label %find_hdr_next
chk_nl2:
  %p1 = getelementptr i8, ptr %buf, i64 %i1
  %c1 = load i8, ptr %p1, align 1
  %is_lflf = icmp eq i8 %c1, 10
  %res_lf = add i64 %i, 2
  br i1 %is_lflf, label %parse_res, label %chk_cr
chk_cr:
  %is_cr = icmp eq i8 %c1, 13
  %i2 = add i64 %i, 2
  %has_i2 = icmp slt i64 %i2, %len
  %try_crlf = and i1 %is_cr, %has_i2
  br i1 %try_crlf, label %chk_crlf2, label %find_hdr_next
chk_crlf2:
  %p2 = getelementptr i8, ptr %buf, i64 %i2
  %c2 = load i8, ptr %p2, align 1
  %is_lf2 = icmp eq i8 %c2, 10
  %res_crlf = add i64 %i, 3
  br i1 %is_lf2, label %parse_res, label %find_hdr_next
find_hdr_next:
  br label %find_hdr

parse_res:
  %res_pos = phi i64 [ %res_lf, %chk_nl2 ], [ %res_crlf, %chk_crlf2 ]
  ; Validate "-Y <H> +X <W>\n" (or "\r\n")
  %pos_h0 = add i64 %res_pos, 3
  %ok_p = icmp slt i64 %pos_h0, %len
  br i1 %ok_p, label %chk_neg_y, label %fail
chk_neg_y:
  %ry0p = getelementptr i8, ptr %buf, i64 %res_pos
  %ry1_off = add i64 %res_pos, 1
  %ry2_off = add i64 %res_pos, 2
  %ry1p = getelementptr i8, ptr %buf, i64 %ry1_off
  %ry2p = getelementptr i8, ptr %buf, i64 %ry2_off
  %ry0 = load i8, ptr %ry0p, align 1
  %ry1 = load i8, ptr %ry1p, align 1
  %ry2 = load i8, ptr %ry2p, align 1
  %y_c0 = icmp eq i8 %ry0, 45 ; '-'
  %y_c1 = icmp eq i8 %ry1, 89 ; 'Y'
  %y_c2 = icmp eq i8 %ry2, 32 ; ' '
  %y_ok0 = and i1 %y_c0, %y_c1
  %y_ok = and i1 %y_ok0, %y_c2
  br i1 %y_ok, label %do_parse_h, label %fail

do_parse_h:
  %buf_i = ptrtoint ptr %buf to i64
  %rem_h = sub i64 %len, %pos_h0
  %hp = getelementptr i8, ptr %buf, i64 %pos_h0
  %hok = call i32 @lml_parse_i64_n(ptr %hp, i64 %rem_h, ptr %end_p, ptr %h_val)
  %h_ok = icmp ne i32 %hok, 0
  br i1 %h_ok, label %chk_mid_sp, label %fail

chk_mid_sp:
  %ep1 = load ptr, ptr %end_p, align 8
  %ep1_i = ptrtoint ptr %ep1 to i64
  %off1 = sub i64 %ep1_i, %buf_i
  %has_sp1 = icmp slt i64 %off1, %len
  br i1 %has_sp1, label %rd_sp1, label %fail
rd_sp1:
  %sp1p = getelementptr i8, ptr %buf, i64 %off1
  %sp1c = load i8, ptr %sp1p, align 1
  %is_sp1 = icmp eq i8 %sp1c, 32 ; ' '
  br i1 %is_sp1, label %skip_mid_sp, label %fail
skip_mid_sp:
  %mp = phi i64 [ %off1, %rd_sp1 ], [ %mp1_next, %skip_mid_adv ]
  %mp_in = icmp slt i64 %mp, %len
  br i1 %mp_in, label %skip_mid_ld, label %fail
skip_mid_ld:
  %mpp = getelementptr i8, ptr %buf, i64 %mp
  %mpc = load i8, ptr %mpp, align 1
  %is_msp = icmp eq i8 %mpc, 32
  br i1 %is_msp, label %skip_mid_adv, label %chk_pos_x
skip_mid_adv:
  %mp1_next = add i64 %mp, 1
  br label %skip_mid_sp

chk_pos_x:
  %pos_w0 = add i64 %mp, 3
  %pw_ok = icmp slt i64 %pos_w0, %len
  br i1 %pw_ok, label %chk_pos_x2, label %fail
chk_pos_x2:
  %rx1_off = add i64 %mp, 1
  %rx2_off = add i64 %mp, 2
  %rx1p = getelementptr i8, ptr %buf, i64 %rx1_off
  %rx2p = getelementptr i8, ptr %buf, i64 %rx2_off
  %rx1 = load i8, ptr %rx1p, align 1
  %rx2 = load i8, ptr %rx2p, align 1
  %x_c0 = icmp eq i8 %mpc, 43 ; '+'
  %x_c1 = icmp eq i8 %rx1, 88 ; 'X'
  %x_c2 = icmp eq i8 %rx2, 32 ; ' '
  %x_ok0 = and i1 %x_c0, %x_c1
  %x_ok = and i1 %x_ok0, %x_c2
  br i1 %x_ok, label %do_parse_w2, label %fail

do_parse_w2:
  %rem_w = sub i64 %len, %pos_w0
  %wp = getelementptr i8, ptr %buf, i64 %pos_w0
  %wok = call i32 @lml_parse_i64_n(ptr %wp, i64 %rem_w, ptr %end_p, ptr %w_val)
  %w_ok = icmp ne i32 %wok, 0
  br i1 %w_ok, label %chk_res_eol, label %fail

chk_res_eol:
  %ep2 = load ptr, ptr %end_p, align 8
  %ep2_i = ptrtoint ptr %ep2 to i64
  %off2 = sub i64 %ep2_i, %buf_i
  %has_eol = icmp slt i64 %off2, %len
  br i1 %has_eol, label %rd_eol, label %fail
rd_eol:
  %eolp0 = getelementptr i8, ptr %buf, i64 %off2
  %eol0 = load i8, ptr %eolp0, align 1
  %eol_lf = icmp eq i8 %eol0, 10
  %dp_lf = add i64 %off2, 1
  br i1 %eol_lf, label %init_hdr, label %chk_eol_cr
chk_eol_cr:
  %eol_cr = icmp eq i8 %eol0, 13
  %off2_1 = add i64 %off2, 1
  %has_eol1 = icmp slt i64 %off2_1, %len
  %try_eol_crlf = and i1 %eol_cr, %has_eol1
  br i1 %try_eol_crlf, label %rd_eol_lf, label %fail
rd_eol_lf:
  %eolp1 = getelementptr i8, ptr %buf, i64 %off2_1
  %eol1 = load i8, ptr %eolp1, align 1
  %eol_lf2 = icmp eq i8 %eol1, 10
  %dp_crlf = add i64 %off2, 2
  br i1 %eol_lf2, label %init_hdr, label %fail

init_hdr:
  %data_pos0 = phi i64 [ %dp_lf, %rd_eol ], [ %dp_crlf, %rd_eol_lf ]
  %w64 = load i64, ptr %w_val, align 8
  %h64 = load i64, ptr %h_val, align 8
  %w_pos = icmp sgt i64 %w64, 0
  %h_pos = icmp sgt i64 %h64, 0
  %w_fit = icmp sle i64 %w64, 2147483647
  %h_fit = icmp sle i64 %h64, 2147483647
  %dp_ok = icmp sle i64 %data_pos0, %len
  %wh_h0 = and i1 %w_pos, %h_pos
  %wh_h1 = and i1 %w_fit, %h_fit
  %wh_h2 = and i1 %wh_h0, %wh_h1
  %hdr_vok = and i1 %wh_h2, %dp_ok
  br i1 %hdr_vok, label %init_hdr_ok, label %fail

init_hdr_ok:
  %w32 = trunc i64 %w64 to i32
  %h32 = trunc i64 %h64 to i32
  %iok = call i32 @lml_img_init(ptr %out_img, i32 %w32, i32 %h32, i32 3, i32 2, i32 0)
  %ok_i = icmp ne i32 %iok, 0
  br i1 %ok_i, label %alloc_scan, label %fail

alloc_scan:
  %scan_bytes = shl i64 %w64, 2
  %scan = call ptr @lml_alloc_zero(i64 %scan_bytes)
  %scan_null = icmp eq ptr %scan, null
  br i1 %scan_null, label %fail_img, label %setup_hdr

setup_hdr:
  %pixp = getelementptr %struct.LmlImage, ptr %out_img, i64 0, i32 6
  %dst = load ptr, ptr %pixp, align 8
  ; Radiance spec: new-style RLE is valid only when 8 <= width <= 32767
  %w_rle_lo = icmp sge i32 %w32, 8
  %w_rle_hi = icmp sle i32 %w32, 32767
  %w_rle_ok = and i1 %w_rle_lo, %w_rle_hi
  br label %yloop

yloop:
  %y = phi i64 [ 0, %setup_hdr ], [ %y1, %conv_done ]
  %sp = phi i64 [ %data_pos0, %setup_hdr ], [ %sp_after, %conv_done ]
  %ydone = icmp sge i64 %y, %h64
  br i1 %ydone, label %ok, label %read_row

read_row:
  %has4 = add i64 %sp, 4
  %ok4 = icmp sle i64 %has4, %len
  br i1 %ok4, label %chk_rle, label %fail_free
chk_rle:
  %r0p = getelementptr i8, ptr %buf, i64 %sp
  %sp1 = add i64 %sp, 1
  %sp2 = add i64 %sp, 2
  %sp3 = add i64 %sp, 3
  %r1p = getelementptr i8, ptr %buf, i64 %sp1
  %r2p = getelementptr i8, ptr %buf, i64 %sp2
  %r3p = getelementptr i8, ptr %buf, i64 %sp3
  %rb0 = load i8, ptr %r0p, align 1
  %rb1 = load i8, ptr %r1p, align 1
  %rb2 = load i8, ptr %r2p, align 1
  %rb3 = load i8, ptr %r3p, align 1
  %is2a = icmp eq i8 %rb0, 2
  %is2b = icmp eq i8 %rb1, 2
  %rb2_lo = icmp ult i8 %rb2, 128
  %r2_32 = zext i8 %rb2 to i32
  %r3_32 = zext i8 %rb3 to i32
  %r2s = shl i32 %r2_32, 8
  %rw = or i32 %r2s, %r3_32
  %eqw = icmp eq i32 %rw, %w32
  %a0 = and i1 %is2a, %is2b
  %a1 = and i1 %rb2_lo, %w_rle_ok
  %a2 = and i1 %a0, %a1
  %is_new_rle = and i1 %a2, %eqw
  br i1 %is_new_rle, label %dec_rle, label %dec_flat

dec_flat:
  %rem_fl = sub i64 %len, %sp
  %ok_fl = icmp ule i64 %scan_bytes, %rem_fl
  %end_fl = add i64 %sp, %scan_bytes
  br i1 %ok_fl, label %copy_fl, label %fail_free
copy_fl:
  br label %fl_loop
fl_loop:
  %fx = phi i64 [ 0, %copy_fl ], [ %fx1, %fl_loop ]
  %fx4 = shl i64 %fx, 2
  %s0 = add i64 %sp, %fx4
  %s1 = add i64 %s0, 1
  %s2 = add i64 %s0, 2
  %s3 = add i64 %s0, 3
  %fp0 = getelementptr i8, ptr %buf, i64 %s0
  %fp1 = getelementptr i8, ptr %buf, i64 %s1
  %fp2 = getelementptr i8, ptr %buf, i64 %s2
  %fp3 = getelementptr i8, ptr %buf, i64 %s3
  %v0 = load i8, ptr %fp0, align 1
  %v1 = load i8, ptr %fp1, align 1
  %v2 = load i8, ptr %fp2, align 1
  %v3 = load i8, ptr %fp3, align 1
  %sc0 = getelementptr i8, ptr %scan, i64 %fx
  %o1 = add i64 %fx, %w64
  %w2 = shl i64 %w64, 1
  %o2 = add i64 %fx, %w2
  %w3 = add i64 %w2, %w64
  %o3 = add i64 %fx, %w3
  %sc1 = getelementptr i8, ptr %scan, i64 %o1
  %sc2 = getelementptr i8, ptr %scan, i64 %o2
  %sc3 = getelementptr i8, ptr %scan, i64 %o3
  store i8 %v0, ptr %sc0, align 1
  store i8 %v1, ptr %sc1, align 1
  store i8 %v2, ptr %sc2, align 1
  store i8 %v3, ptr %sc3, align 1
  %fx1 = add i64 %fx, 1
  %fmore = icmp slt i64 %fx1, %w64
  br i1 %fmore, label %fl_loop, label %row_conv

dec_rle:
  br label %rle_ch
rle_ch:
  %ch_i = phi i64 [ 0, %dec_rle ], [ %ch1, %rle_ch_next ]
  %rsp = phi i64 [ %has4, %dec_rle ], [ %rsp_c, %rle_ch_next ]
  %ch_done = icmp sge i64 %ch_i, 4
  br i1 %ch_done, label %row_conv, label %rle_x
rle_x:
  %rx = phi i64 [ 0, %rle_ch ], [ %rx_n, %rle_step_done ]
  %rsp_c = phi i64 [ %rsp, %rle_ch ], [ %rsp_n, %rle_step_done ]
  %rx_done = icmp sge i64 %rx, %w64
  br i1 %rx_done, label %rle_ch_next, label %rle_cmd
rle_cmd:
  %cmd_ok = icmp slt i64 %rsp_c, %len
  br i1 %cmd_ok, label %rle_ld, label %fail_free
rle_ld:
  %cmdp = getelementptr i8, ptr %buf, i64 %rsp_c
  %cmd8 = load i8, ptr %cmdp, align 1
  %cmd = zext i8 %cmd8 to i64
  %rsp1 = add i64 %rsp_c, 1
  %cmd_z = icmp eq i64 %cmd, 0
  br i1 %cmd_z, label %fail_free, label %rle_disp
rle_disp:
  %is_run = icmp sgt i64 %cmd, 128
  br i1 %is_run, label %rle_run_chk, label %rle_lit_chk
rle_run_chk:
  %rcnt = sub i64 %cmd, 128
  %rx_r = add i64 %rx, %rcnt
  %rsp_r = add i64 %rsp1, 1
  %rok0 = icmp sle i64 %rsp_r, %len
  %rok1 = icmp sle i64 %rx_r, %w64
  %rok = and i1 %rok0, %rok1
  br i1 %rok, label %rle_run, label %fail_free
rle_run:
  %rvp = getelementptr i8, ptr %buf, i64 %rsp1
  %rval = load i8, ptr %rvp, align 1
  %coff_r = mul i64 %ch_i, %w64
  %doff_r = add i64 %coff_r, %rx
  %dp_r = getelementptr i8, ptr %scan, i64 %doff_r
  call void @llvm.memset.p0.i8.i64(ptr %dp_r, i8 %rval, i64 %rcnt, i1 false)
  br label %rle_step_done
rle_lit_chk:
  %rx_l = add i64 %rx, %cmd
  %rsp_l = add i64 %rsp1, %cmd
  %lok0 = icmp sle i64 %rsp_l, %len
  %lok1 = icmp sle i64 %rx_l, %w64
  %lok = and i1 %lok0, %lok1
  br i1 %lok, label %rle_lit, label %fail_free
rle_lit:
  %coff_l = mul i64 %ch_i, %w64
  %doff_l = add i64 %coff_l, %rx
  %dp_l = getelementptr i8, ptr %scan, i64 %doff_l
  %sp_l = getelementptr i8, ptr %buf, i64 %rsp1
  call void @llvm.memcpy.p0.p0.i64(ptr %dp_l, ptr %sp_l, i64 %cmd, i1 false)
  br label %rle_step_done
rle_step_done:
  %rx_n = phi i64 [ %rx_r, %rle_run ], [ %rx_l, %rle_lit ]
  %rsp_n = phi i64 [ %rsp_r, %rle_run ], [ %rsp_l, %rle_lit ]
  br label %rle_x
rle_ch_next:
  %ch1 = add i64 %ch_i, 1
  br label %rle_ch

row_conv:
  %sp_after = phi i64 [ %end_fl, %fl_loop ], [ %rsp, %rle_ch ]
  %w2_c = shl i64 %w64, 1
  %w3_c = add i64 %w2_c, %w64
  br label %conv_x
conv_x:
  %cx = phi i64 [ 0, %row_conv ], [ %cx1, %conv_x ]
  %p_r = getelementptr i8, ptr %scan, i64 %cx
  %og = add i64 %cx, %w64
  %ob = add i64 %cx, %w2_c
  %oe = add i64 %cx, %w3_c
  %p_g = getelementptr i8, ptr %scan, i64 %og
  %p_b = getelementptr i8, ptr %scan, i64 %ob
  %p_e = getelementptr i8, ptr %scan, i64 %oe
  %br = load i8, ptr %p_r, align 1
  %bg = load i8, ptr %p_g, align 1
  %bb = load i8, ptr %p_b, align 1
  %be = load i8, ptr %p_e, align 1
  %ez = icmp eq i8 %be, 0
  %e32 = zext i8 %be to i32
  %exp = sub i32 %e32, 136 ; e - 128 - 8
  %sc_f = call float @lml_ldexpf(float 1.0, i32 %exp)
  %r_i = zext i8 %br to i32
  %g_i = zext i8 %bg to i32
  %b_i = zext i8 %bb to i32
  %r_f0 = sitofp i32 %r_i to float
  %g_f0 = sitofp i32 %g_i to float
  %b_f0 = sitofp i32 %b_i to float
  %r_f1 = fmul float %r_f0, %sc_f
  %g_f1 = fmul float %g_f0, %sc_f
  %b_f1 = fmul float %b_f0, %sc_f
  %rf = select i1 %ez, float 0.0, float %r_f1
  %gf = select i1 %ez, float 0.0, float %g_f1
  %bf = select i1 %ez, float 0.0, float %b_f1

  %yw = mul i64 %y, %w64
  %px = add i64 %yw, %cx
  %p3 = mul i64 %px, 3
  %p3_1 = add i64 %p3, 1
  %p3_2 = add i64 %p3, 2
  %d0 = getelementptr float, ptr %dst, i64 %p3
  %d1 = getelementptr float, ptr %dst, i64 %p3_1
  %d2 = getelementptr float, ptr %dst, i64 %p3_2
  store float %rf, ptr %d0, align 4
  store float %gf, ptr %d1, align 4
  store float %bf, ptr %d2, align 4
  %cx1 = add i64 %cx, 1
  %cmore = icmp slt i64 %cx1, %w64
  br i1 %cmore, label %conv_x, label %conv_done
conv_done:
  %y1 = add i64 %y, 1
  br label %yloop

ok:
  call void @lml_free(ptr %scan)
  ret i32 1
fail_free:
  call void @lml_free(ptr %scan)
  br label %fail_img
fail_img:
  call void @lml_img_free(ptr %out_img)
  ret i32 0
fail:
  ret i32 0
}

define dso_local i32 @lml_hdr_encode(ptr %img, ptr %out_buf, ptr %out_len) nounwind {
entry:
  %hdr = alloca %struct.LmlByteBuf, align 8
  %exp_v = alloca i32, align 4
  %n0 = icmp eq ptr %img, null
  %n1 = icmp eq ptr %out_buf, null
  %n2 = icmp eq ptr %out_len, null
  %na = or i1 %n0, %n1
  %nb = or i1 %na, %n2
  br i1 %nb, label %fail, label %chk_meta

chk_meta:
  %p0 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %p6 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 6
  %w = load i32, ptr %p0, align 4
  %h = load i32, ptr %p1, align 4
  %ch0 = load i32, ptr %p2, align 4
  %pix = load ptr, ptr %p6, align 8
  %bad_w = icmp sle i32 %w, 0
  %bad_h = icmp sle i32 %h, 0
  %bad_c = icmp sle i32 %ch0, 0
  %bad_p = icmp eq ptr %pix, null
  %bm0 = or i1 %bad_w, %bad_h
  %bm1 = or i1 %bad_c, %bad_p
  %bad_m = or i1 %bm0, %bm1
  br i1 %bad_m, label %fail, label %build_hdr

build_hdr:
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64

  call void @lml_buf_init(ptr %hdr)
  %e0 = call i32 @lml_buf_push_cstr(ptr %hdr, ptr @s_hdr_head)
  call void @lml_fmt_i64(ptr %hdr, i64 %h64)
  %e1 = call i32 @lml_buf_push_cstr(ptr %hdr, ptr @s_hdr_mid)
  call void @lml_fmt_i64(ptr %hdr, i64 %w64)
  %e2 = call i32 @lml_buf_push_cstr(ptr %hdr, ptr @s_nl)

  %hdp = getelementptr %struct.LmlByteBuf, ptr %hdr, i64 0, i32 0
  %hlp = getelementptr %struct.LmlByteBuf, ptr %hdr, i64 0, i32 1
  %hd = load ptr, ptr %hdp, align 8
  %hl32 = load i32, ptr %hlp, align 4
  %ok0 = icmp ne i32 %e0, 0
  %ok1 = icmp ne i32 %e1, 0
  %ok2 = icmp ne i32 %e2, 0
  %ok_hd = icmp ne ptr %hd, null
  %ok_hl = icmp sgt i32 %hl32, 0
  %ha = and i1 %ok0, %ok1
  %hb = and i1 %ok2, %ok_hd
  %hc = and i1 %ha, %hb
  %hdr_ok = and i1 %hc, %ok_hl
  br i1 %hdr_ok, label %calc_sz, label %fail_hdr

calc_sz:
  %hl = zext i32 %hl32 to i64
  %np_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %w64, i64 %h64)
  %npix = extractvalue { i64, i1 } %np_ov, 0
  %ov1 = extractvalue { i64, i1 } %np_ov, 1
  %pb_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %npix, i64 4)
  %pbytes = extractvalue { i64, i1 } %pb_ov, 0
  %ov2 = extractvalue { i64, i1 } %pb_ov, 1
  %tot_ov = call { i64, i1 } @llvm.uadd.with.overflow.i64(i64 %hl, i64 %pbytes)
  %tot = extractvalue { i64, i1 } %tot_ov, 0
  %ov3 = extractvalue { i64, i1 } %tot_ov, 1
  %ov12 = or i1 %ov1, %ov2
  %any_ov = or i1 %ov12, %ov3
  br i1 %any_ov, label %fail_hdr, label %alloc_buf

alloc_buf:
  %buf = call ptr @lml_alloc_zero(i64 %tot)
  %buf_null = icmp eq ptr %buf, null
  br i1 %buf_null, label %fail_hdr, label %copy_hdr

copy_hdr:
  call void @llvm.memcpy.p0.p0.i64(ptr %buf, ptr %hd, i64 %hl, i1 false)
  call void @lml_buf_free(ptr %hdr)

  %dst = getelementptr i8, ptr %buf, i64 %hl
  br label %yloop
yloop:
  %y = phi i32 [ 0, %copy_hdr ], [ %y1, %ynext ]
  %ydone = icmp sge i32 %y, %h
  br i1 %ydone, label %done, label %xloop
xloop:
  %x = phi i32 [ 0, %yloop ], [ %x1, %px_store ]
  %xdone = icmp sge i32 %x, %w
  br i1 %xdone, label %ynext, label %xbody
xbody:
  %rf0 = call float @lml_img_get_channel(ptr %img, i32 %x, i32 %y, i32 0, i32 1)
  %gf0 = call float @lml_img_get_channel(ptr %img, i32 %x, i32 %y, i32 1, i32 1)
  %bf0 = call float @lml_img_get_channel(ptr %img, i32 %x, i32 %y, i32 2, i32 1)
  ; Clamp NaN and negative channels to 0.0
  %r_bad = fcmp ule float %rf0, 0.0
  %g_bad = fcmp ule float %gf0, 0.0
  %b_bad = fcmp ule float %bf0, 0.0
  %rf = select i1 %r_bad, float 0.0, float %rf0
  %gf = select i1 %g_bad, float 0.0, float %gf0
  %bf = select i1 %b_bad, float 0.0, float %bf0
  %gt1 = fcmp ogt float %gf, %rf
  %m0 = select i1 %gt1, float %gf, float %rf
  %gt2 = fcmp ogt float %bf, %m0
  %mv = select i1 %gt2, float %bf, float %m0
  %tiny = fcmp ule float %mv, 0x3950000000000000 ; <= 2^-106
  br i1 %tiny, label %px_store, label %chk_ovf_hi

chk_ovf_hi:
  ; Values >= 2^127 (incl. +Inf) would wrap exponent 256 -> 0; clamp to E=255 (scale 2^-119)
  %ovf_hi = fcmp uge float %mv, 0x47E0000000000000 ; 2^127
  br i1 %ovf_hi, label %px_ovf, label %px_norm

px_ovf:
  %rs_o = fmul float %rf, 0x3880000000000000 ; 2^-119
  %gs_o = fmul float %gf, 0x3880000000000000
  %bs_o = fmul float %bf, 0x3880000000000000
  %rc_o = call float @lml_fclamp(float %rs_o, float 0.0, float 255.0)
  %gc_o = call float @lml_fclamp(float %gs_o, float 0.0, float 255.0)
  %bc_o = call float @lml_fclamp(float %bs_o, float 0.0, float 255.0)
  %ri_o = fptosi float %rc_o to i32
  %gi_o = fptosi float %gc_o to i32
  %bi_o = fptosi float %bc_o to i32
  %rb_o = trunc i32 %ri_o to i8
  %gb_o = trunc i32 %gi_o to i8
  %bb_o = trunc i32 %bi_o to i8
  br label %px_store

px_norm:
  %mant = call float @lml_frexpf(float %mv, ptr %exp_v)
  %ev = load i32, ptr %exp_v, align 4
  %m256 = fmul float %mant, 256.0
  %sc = fdiv float %m256, %mv
  %rs = fmul float %rf, %sc
  %gs = fmul float %gf, %sc
  %bs = fmul float %bf, %sc
  %rc = call float @lml_fclamp(float %rs, float 0.0, float 255.0)
  %gc = call float @lml_fclamp(float %gs, float 0.0, float 255.0)
  %bc = call float @lml_fclamp(float %bs, float 0.0, float 255.0)
  %ri = fptosi float %rc to i32
  %gi = fptosi float %gc to i32
  %bi = fptosi float %bc to i32
  %e_enc0 = add i32 %ev, 128
  %e_hi = icmp sgt i32 %e_enc0, 255
  %e_enc1 = select i1 %e_hi, i32 255, i32 %e_enc0
  %e_lo = icmp slt i32 %e_enc1, 1
  %e_enc = select i1 %e_lo, i32 1, i32 %e_enc1
  %rb_n = trunc i32 %ri to i8
  %gb_n = trunc i32 %gi to i8
  %bb_n = trunc i32 %bi to i8
  %eb_n = trunc i32 %e_enc to i8
  br label %px_store

px_store:
  %rb = phi i8 [ 0, %xbody ], [ %rb_o, %px_ovf ], [ %rb_n, %px_norm ]
  %gb = phi i8 [ 0, %xbody ], [ %gb_o, %px_ovf ], [ %gb_n, %px_norm ]
  %bb = phi i8 [ 0, %xbody ], [ %bb_o, %px_ovf ], [ %bb_n, %px_norm ]
  %eb = phi i8 [ 0, %xbody ], [ -1, %px_ovf ], [ %eb_n, %px_norm ]

  %y64 = zext i32 %y to i64
  %x64 = zext i32 %x to i64
  %yw = mul i64 %y64, %w64
  %px = add i64 %yw, %x64
  %o0 = shl i64 %px, 2
  %o1 = add i64 %o0, 1
  %o2 = add i64 %o0, 2
  %o3 = add i64 %o0, 3
  %d0 = getelementptr i8, ptr %dst, i64 %o0
  %d1 = getelementptr i8, ptr %dst, i64 %o1
  %d2 = getelementptr i8, ptr %dst, i64 %o2
  %d3 = getelementptr i8, ptr %dst, i64 %o3
  store i8 %rb, ptr %d0, align 1
  store i8 %gb, ptr %d1, align 1
  store i8 %bb, ptr %d2, align 1
  store i8 %eb, ptr %d3, align 1
  %x1 = add i32 %x, 1
  br label %xloop
ynext:
  %y1 = add i32 %y, 1
  br label %yloop
done:
  store ptr %buf, ptr %out_buf, align 8
  store i64 %tot, ptr %out_len, align 8
  ret i32 1
fail_hdr:
  call void @lml_buf_free(ptr %hdr)
  ret i32 0
fail:
  ret i32 0
}

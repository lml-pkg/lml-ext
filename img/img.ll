; lml-ext/img (img.ll) -- Portable Zero-CRT image buffer (U8/Half/Float, Linear/sRGB)
; and format dispatch for PNG, QOI, PFM, and Radiance RGBE (.hdr).

%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }
; 0: width (i32), 1: height (i32), 2: nchannels (i32),
; 3: format (i32: 0=U8, 1=Half, 2=Float),
; 4: encoding (i32: 0=Linear, 1=sRGB),
; 5: colorspace (i32), 6: pixels (ptr), 7: byte_len (i64)

declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1)
declare float @lml_fclamp(float, float, float)
declare float @lml_half_to_f32(i16)
declare i16 @lml_f32_to_half(float)
declare float @lml_srgb_to_linear(float)
declare float @lml_linear_to_srgb(float)

declare i32 @lml_png_decode(ptr, i64, ptr)
declare i32 @lml_png_encode(ptr, ptr, ptr)
declare i32 @lml_qoi_decode(ptr, i64, ptr)
declare i32 @lml_qoi_encode(ptr, ptr, ptr)
declare i32 @lml_pfm_decode(ptr, i64, ptr)
declare i32 @lml_pfm_encode(ptr, ptr, ptr)
declare i32 @lml_hdr_decode(ptr, i64, ptr)
declare i32 @lml_hdr_encode(ptr, ptr, ptr)

define dso_local i64 @lml_img_format_bytes(i32 %fmt) nounwind memory(none) {
entry:
  %is_f = icmp eq i32 %fmt, 2
  %is_h = icmp eq i32 %fmt, 1
  %b0 = select i1 %is_h, i64 2, i64 1
  %b = select i1 %is_f, i64 4, i64 %b0
  ret i64 %b
}

define dso_local i32 @lml_img_init(ptr %img, i32 %w, i32 %h, i32 %ch, i32 %fmt, i32 %enc) nounwind {
entry:
  %w64 = sext i32 %w to i64
  %h64 = sext i32 %h to i64
  %c64 = sext i32 %ch to i64
  %bps = call i64 @lml_img_format_bytes(i32 %fmt)
  %wh = mul i64 %w64, %h64
  %whc = mul i64 %wh, %c64
  %bad_dim = icmp sle i32 %w, 0
  %bad_h = icmp sle i32 %h, 0
  %bad_c = icmp sle i32 %ch, 0
  %bad_c2 = icmp sgt i32 %ch, 64
  %bd0 = or i1 %bad_dim, %bad_h
  %bd1 = or i1 %bad_c, %bad_c2
  %bd = or i1 %bd0, %bd1
  br i1 %bd, label %fail, label %chk_ovf
chk_ovf:
  %max_el = udiv i64 4611686018427387904, %bps
  %too_big = icmp ugt i64 %whc, %max_el
  br i1 %too_big, label %fail, label %do_alloc
do_alloc:
  %bytes = mul i64 %whc, %bps
  %pix = call ptr @lml_alloc_zero(i64 %bytes)
  %bad = icmp eq ptr %pix, null
  br i1 %bad, label %fail, label %ok
ok:
  %p0 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %p3 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 3
  %p4 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 4
  %p5 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 5
  %p6 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 6
  %p7 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 7
  store i32 %w, ptr %p0, align 4
  store i32 %h, ptr %p1, align 4
  store i32 %ch, ptr %p2, align 4
  store i32 %fmt, ptr %p3, align 4
  store i32 %enc, ptr %p4, align 4
  store i32 0, ptr %p5, align 4
  store ptr %pix, ptr %p6, align 8
  store i64 %bytes, ptr %p7, align 8
  ret i32 1
fail:
  ret i32 0
}

define dso_local void @lml_img_free(ptr %img) nounwind {
entry:
  %p6 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 6
  %pix = load ptr, ptr %p6, align 8
  %nz = icmp ne ptr %pix, null
  br i1 %nz, label %do_free, label %zero
do_free:
  call void @lml_free(ptr %pix)
  br label %zero
zero:
  call void @llvm.memset.p0.i8.i64(ptr %img, i8 0, i64 40, i1 false)
  ret void
}

; Remap integer pixel coordinate with WrapMode (0=Black, 1=Clamp, 2=Repeat, 3=OctahedralSphere)
; Returns 1 if valid (writes *out_x, *out_y), 0 if Black out-of-bounds.
define dso_local i32 @lml_img_remap_coords(i32 %x_in, i32 %y_in, i32 %w, i32 %h, i32 %wrap, ptr %out_x, ptr %out_y) nounwind {
entry:
  %is_oct = icmp eq i32 %wrap, 3
  br i1 %is_oct, label %do_oct, label %do_sep

do_oct:
  ; Mirror flip when crossing octahedral boundary
  %x_lo = icmp slt i32 %x_in, 0
  %x_hi = icmp sge i32 %x_in, %w
  %x_oob = or i1 %x_lo, %x_hi
  %y_lo = icmp slt i32 %y_in, 0
  %y_hi = icmp sge i32 %y_in, %h
  %y_oob = or i1 %y_lo, %y_hi
  %wm1 = sub i32 %w, 1
  %hm1 = sub i32 %h, 1
  %x_neg = sub i32 -1, %x_in
  %x_ovr0 = sub i32 %w, 1
  %x_ovr1 = mul i32 2, %w
  %x_ovr = sub i32 %x_ovr1, 1
  %x_ovr2 = sub i32 %x_ovr, %x_in
  %x1 = select i1 %x_lo, i32 %x_neg, i32 %x_in
  %x2 = select i1 %x_hi, i32 %x_ovr2, i32 %x1
  %y_flip = sub i32 %hm1, %y_in
  %y1 = select i1 %x_oob, i32 %y_flip, i32 %y_in
  %y1_lo = icmp slt i32 %y1, 0
  %y1_hi = icmp sge i32 %y1, %h
  %y1_oob = or i1 %y1_lo, %y1_hi
  %y_neg = sub i32 -1, %y1
  %y_ovr1 = mul i32 2, %h
  %y_ovr = sub i32 %y_ovr1, 1
  %y_ovr2 = sub i32 %y_ovr, %y1
  %y2 = select i1 %y1_lo, i32 %y_neg, i32 %y1
  %y3 = select i1 %y1_hi, i32 %y_ovr2, i32 %y2
  %x_flip = sub i32 %wm1, %x2
  %x3 = select i1 %y1_oob, i32 %x_flip, i32 %x2
  ; Clamp safeguard
  %xc0 = icmp slt i32 %x3, 0
  %xc1 = icmp sgt i32 %x3, %wm1
  %xf0 = select i1 %xc0, i32 0, i32 %x3
  %xf = select i1 %xc1, i32 %wm1, i32 %xf0
  %yc0 = icmp slt i32 %y3, 0
  %yc1 = icmp sgt i32 %y3, %hm1
  %yf0 = select i1 %yc0, i32 0, i32 %y3
  %yf = select i1 %yc1, i32 %hm1, i32 %yf0
  store i32 %xf, ptr %out_x, align 4
  store i32 %yf, ptr %out_y, align 4
  ret i32 1

do_sep:
  %is_blk = icmp eq i32 %wrap, 0
  br i1 %is_blk, label %do_black, label %chk_clamp

do_black:
  %xb0 = icmp slt i32 %x_in, 0
  %xb1 = icmp sge i32 %x_in, %w
  %yb0 = icmp slt i32 %y_in, 0
  %yb1 = icmp sge i32 %y_in, %h
  %b01 = or i1 %xb0, %xb1
  %b23 = or i1 %yb0, %yb1
  %oob = or i1 %b01, %b23
  br i1 %oob, label %ret_black, label %ret_in
ret_black:
  ret i32 0
ret_in:
  store i32 %x_in, ptr %out_x, align 4
  store i32 %y_in, ptr %out_y, align 4
  ret i32 1

chk_clamp:
  %is_cl = icmp eq i32 %wrap, 1
  br i1 %is_cl, label %do_clamp, label %do_repeat

do_clamp:
  %wm1c = sub i32 %w, 1
  %hm1c = sub i32 %h, 1
  %xlc = icmp slt i32 %x_in, 0
  %xhc = icmp sgt i32 %x_in, %wm1c
  %xc_a = select i1 %xlc, i32 0, i32 %x_in
  %xc_b = select i1 %xhc, i32 %wm1c, i32 %xc_a
  %ylc = icmp slt i32 %y_in, 0
  %yhc = icmp sgt i32 %y_in, %hm1c
  %yc_a = select i1 %ylc, i32 0, i32 %y_in
  %yc_b = select i1 %yhc, i32 %hm1c, i32 %yc_a
  store i32 %xc_b, ptr %out_x, align 4
  store i32 %yc_b, ptr %out_y, align 4
  ret i32 1

do_repeat:
  ; Euclidean modulo: ((x % w) + w) % w
  %xr0 = srem i32 %x_in, %w
  %xr_neg = icmp slt i32 %xr0, 0
  %xr1 = add i32 %xr0, %w
  %xr = select i1 %xr_neg, i32 %xr1, i32 %xr0
  %yr0 = srem i32 %y_in, %h
  %yr_neg = icmp slt i32 %yr0, 0
  %yr1 = add i32 %yr0, %h
  %yr = select i1 %yr_neg, i32 %yr1, i32 %yr0
  store i32 %xr, ptr %out_x, align 4
  store i32 %yr, ptr %out_y, align 4
  ret i32 1
}

define dso_local float @lml_img_get_channel(ptr %img, i32 %x_in, i32 %y_in, i32 %c, i32 %wrap) nounwind {
entry:
  %rx = alloca i32, align 4
  %ry = alloca i32, align 4
  %p0 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %p3 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 3
  %p4 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 4
  %p6 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 6
  %w = load i32, ptr %p0, align 4
  %h = load i32, ptr %p1, align 4
  %ch = load i32, ptr %p2, align 4
  %fmt = load i32, ptr %p3, align 4
  %enc = load i32, ptr %p4, align 4
  %pix = load ptr, ptr %p6, align 8

  %ok = call i32 @lml_img_remap_coords(i32 %x_in, i32 %y_in, i32 %w, i32 %h, i32 %wrap, ptr %rx, ptr %ry)
  %inb = icmp ne i32 %ok, 0
  br i1 %inb, label %load_val, label %ret0
ret0:
  ret float 0.0

load_val:
  %x = load i32, ptr %rx, align 4
  %y = load i32, ptr %ry, align 4
  %c_oob = icmp sge i32 %c, %ch
  %cc = select i1 %c_oob, i32 0, i32 %c
  %y64 = sext i32 %y to i64
  %w64 = sext i32 %w to i64
  %x64 = sext i32 %x to i64
  %ch64 = sext i32 %ch to i64
  %c64 = sext i32 %cc to i64
  %yw = mul i64 %y64, %w64
  %px = add i64 %yw, %x64
  %pc = mul i64 %px, %ch64
  %idx = add i64 %pc, %c64

  %is_f = icmp eq i32 %fmt, 2
  br i1 %is_f, label %rd_f32, label %chk_h
rd_f32:
  %fp = getelementptr float, ptr %pix, i64 %idx
  %fv = load float, ptr %fp, align 4
  ret float %fv
chk_h:
  %is_h = icmp eq i32 %fmt, 1
  br i1 %is_h, label %rd_f16, label %rd_u8
rd_f16:
  %hp = getelementptr i16, ptr %pix, i64 %idx
  %hv = load i16, ptr %hp, align 2
  %hf = call float @lml_half_to_f32(i16 %hv)
  ret float %hf
rd_u8:
  %bp = getelementptr i8, ptr %pix, i64 %idx
  %bv = load i8, ptr %bp, align 1
  %bi = zext i8 %bv to i32
  %bf = sitofp i32 %bi to float
  %vn = fdiv float %bf, 255.0
  %is_srgb = icmp eq i32 %enc, 1
  br i1 %is_srgb, label %do_srgb, label %ret_lin
do_srgb:
  %vl = call float @lml_srgb_to_linear(float %vn)
  ret float %vl
ret_lin:
  ret float %vn
}

define dso_local void @lml_img_set_channel(ptr %img, i32 %x, i32 %y, i32 %c, float %val) nounwind {
entry:
  %p0 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %p3 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 3
  %p4 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 4
  %p6 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 6
  %w = load i32, ptr %p0, align 4
  %h = load i32, ptr %p1, align 4
  %ch = load i32, ptr %p2, align 4
  %fmt = load i32, ptr %p3, align 4
  %enc = load i32, ptr %p4, align 4
  %pix = load ptr, ptr %p6, align 8

  %x_ok0 = icmp sge i32 %x, 0
  %x_ok1 = icmp slt i32 %x, %w
  %y_ok0 = icmp sge i32 %y, 0
  %y_ok1 = icmp slt i32 %y, %h
  %c_ok0 = icmp sge i32 %c, 0
  %c_ok1 = icmp slt i32 %c, %ch
  %a0 = and i1 %x_ok0, %x_ok1
  %a1 = and i1 %y_ok0, %y_ok1
  %a2 = and i1 %c_ok0, %c_ok1
  %a01 = and i1 %a0, %a1
  %ok = and i1 %a01, %a2
  br i1 %ok, label %do_set, label %ret_done

do_set:
  %y64 = sext i32 %y to i64
  %w64 = sext i32 %w to i64
  %x64 = sext i32 %x to i64
  %ch64 = sext i32 %ch to i64
  %c64 = sext i32 %c to i64
  %yw = mul i64 %y64, %w64
  %px = add i64 %yw, %x64
  %pc = mul i64 %px, %ch64
  %idx = add i64 %pc, %c64

  %is_f = icmp eq i32 %fmt, 2
  br i1 %is_f, label %st_f32, label %chk_h
st_f32:
  %fp = getelementptr float, ptr %pix, i64 %idx
  store float %val, ptr %fp, align 4
  ret void
chk_h:
  %is_h = icmp eq i32 %fmt, 1
  br i1 %is_h, label %st_f16, label %st_u8
st_f16:
  %hv = call i16 @lml_f32_to_half(float %val)
  %hp = getelementptr i16, ptr %pix, i64 %idx
  store i16 %hv, ptr %hp, align 2
  ret void
st_u8:
  %is_srgb = icmp eq i32 %enc, 1
  br i1 %is_srgb, label %enc_srgb, label %enc_lin
enc_srgb:
  %vs = call float @lml_linear_to_srgb(float %val)
  br label %quant
enc_lin:
  br label %quant
quant:
  %vq = phi float [ %vs, %enc_srgb ], [ %val, %enc_lin ]
  %vc = call float @lml_fclamp(float %vq, float 0.0, float 1.0)
  %v255 = call float @llvm.fmuladd.f32(float %vc, float 255.0, float 0.5)
  %vi = fptosi float %v255 to i32
  %vb = trunc i32 %vi to i8
  %bp = getelementptr i8, ptr %pix, i64 %idx
  store i8 %vb, ptr %bp, align 1
  ret void
ret_done:
  ret void
}


; Magic-byte format detection & decode (PNG, QOI, PFM, Radiance HDR).
; Returns 1 on success, 0 on unsupported/invalid input.
define dso_local i32 @lml_img_decode(ptr %data, i64 %len, ptr %out_img) nounwind {
entry:
  %null_d = icmp eq ptr %data, null
  %too_sm = icmp slt i64 %len, 4
  %bad = or i1 %null_d, %too_sm
  br i1 %bad, label %fail, label %peek
peek:
  %b0 = load i8, ptr %data, align 1
  %p1 = getelementptr i8, ptr %data, i64 1
  %p2 = getelementptr i8, ptr %data, i64 2
  %p3 = getelementptr i8, ptr %data, i64 3
  %b1 = load i8, ptr %p1, align 1
  %b2 = load i8, ptr %p2, align 1
  %b3 = load i8, ptr %p3, align 1

  ; PNG: 89 50 4E 47
  %png0 = icmp eq i8 %b0, -119
  %png1 = icmp eq i8 %b1, 80
  %png2 = icmp eq i8 %b2, 78
  %png3 = icmp eq i8 %b3, 71
  %pa = and i1 %png0, %png1
  %pb = and i1 %png2, %png3
  %is_png = and i1 %pa, %pb
  br i1 %is_png, label %do_png, label %chk_qoi
do_png:
  %rp = call i32 @lml_png_decode(ptr %data, i64 %len, ptr %out_img)
  ret i32 %rp

chk_qoi:
  ; QOI: "qoif"
  %q0 = icmp eq i8 %b0, 113
  %q1 = icmp eq i8 %b1, 111
  %q2 = icmp eq i8 %b2, 105
  %q3 = icmp eq i8 %b3, 102
  %qa = and i1 %q0, %q1
  %qb = and i1 %q2, %q3
  %is_qoi = and i1 %qa, %qb
  br i1 %is_qoi, label %do_qoi, label %chk_pfm
do_qoi:
  %rq = call i32 @lml_qoi_decode(ptr %data, i64 %len, ptr %out_img)
  ret i32 %rq

chk_pfm:
  ; PFM: "PF" or "Pf"
  %pf0 = icmp eq i8 %b0, 80
  %pf_F = icmp eq i8 %b1, 70
  %pf_f = icmp eq i8 %b1, 102
  %pf1 = or i1 %pf_F, %pf_f
  %is_pfm = and i1 %pf0, %pf1
  br i1 %is_pfm, label %do_pfm, label %chk_hdr
do_pfm:
  %rpf = call i32 @lml_pfm_decode(ptr %data, i64 %len, ptr %out_img)
  ret i32 %rpf

chk_hdr:
  ; Radiance HDR: "#?"
  %h0 = icmp eq i8 %b0, 35
  %h1 = icmp eq i8 %b1, 63
  %is_hdr = and i1 %h0, %h1
  br i1 %is_hdr, label %do_hdr, label %fail
do_hdr:
  %rh = call i32 @lml_hdr_decode(ptr %data, i64 %len, ptr %out_img)
  ret i32 %rh

fail:
  ret i32 0
}

; Encode LmlImage into memory buffer (caller frees *out_buf with @lml_free).
; fmt_id: 0=PNG, 1=QOI, 2=PFM, 3=HDR.
define dso_local i32 @lml_img_encode(ptr %img, i32 %fmt_id, ptr %out_buf, ptr %out_len) nounwind {
entry:
  switch i32 %fmt_id, label %fail [
    i32 0, label %do_png
    i32 1, label %do_qoi
    i32 2, label %do_pfm
    i32 3, label %do_hdr
  ]
do_png:
  %rp = call i32 @lml_png_encode(ptr %img, ptr %out_buf, ptr %out_len)
  ret i32 %rp
do_qoi:
  %rq = call i32 @lml_qoi_encode(ptr %img, ptr %out_buf, ptr %out_len)
  ret i32 %rq
do_pfm:
  %rpf = call i32 @lml_pfm_encode(ptr %img, ptr %out_buf, ptr %out_len)
  ret i32 %rpf
do_hdr:
  %rh = call i32 @lml_hdr_encode(ptr %img, ptr %out_buf, ptr %out_len)
  ret i32 %rh
fail:
  ret i32 0
}

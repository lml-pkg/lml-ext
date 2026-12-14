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
declare float @llvm.fmuladd.f32(float, float, float)
declare { i64, i1 } @llvm.umul.with.overflow.i64(i64, i64)
declare float @lml_fclamp(float, float, float)
declare float @lml_half_to_f32(i16)
declare i16 @lml_f32_to_half(float)
declare float @lml_linear_to_srgb(float)

declare i32 @lml_png_decode(ptr, i64, ptr)
declare i32 @lml_png_encode(ptr, ptr, ptr)
declare i32 @lml_qoi_decode(ptr, i64, ptr)
declare i32 @lml_qoi_encode(ptr, ptr, ptr)
declare i32 @lml_pfm_decode(ptr, i64, ptr)
declare i32 @lml_pfm_encode(ptr, ptr, ptr)
declare i32 @lml_hdr_decode(ptr, i64, ptr)
declare i32 @lml_hdr_encode(ptr, ptr, ptr)

; Precomputed 256-entry U8 sRGB -> linear float LUT matching @lml_srgb_to_linear(i / 255.0) bit-for-bit.
@g_srgb_u8_to_linear = private unnamed_addr constant [256 x float] [
  float 0.0, float 0x3F33E45680000000, float 0x3F43E45680000000, float 0x3F4DD681C0000000,
  float 0x3F53E45680000000, float 0x3F58DD6C20000000, float 0x3F5DD681C0000000, float 0x3F6167CBA0000000,
  float 0x3F63E45680000000, float 0x3F6660E160000000, float 0x3F68DD6C20000000, float 0x3F6B6A31A0000000,
  float 0x3F6E1E31A0000000, float 0x3F707C38C0000000, float 0x3F71FCC2C0000000, float 0x3F7390FFA0000000,
  float 0x3F753936E0000000, float 0x3F76F5ADE0000000, float 0x3F78C6A920000000, float 0x3F7AAC6C20000000,
  float 0x3F7CA73820000000, float 0x3F7EB74E00000000, float 0x3F806E76A0000000, float 0x3F818C2A40000000,
  float 0x3F82B4E060000000, float 0x3F83E8B7C0000000, float 0x3F8527CD60000000, float 0x3F86723EE0000000,
  float 0x3F87C82920000000, float 0x3F8929A860000000, float 0x3F8A96D8E0000000, float 0x3F8C0FD620000000,
  float 0x3F8D94BBE0000000, float 0x3F8F25A440000000, float 0x3F90615500000000, float 0x3F9135F3E0000000,
  float 0x3F9210BB60000000, float 0x3F92F1B8A0000000, float 0x3F93D8F840000000, float 0x3F94C68660000000,
  float 0x3F95BA6FA0000000, float 0x3F96B4C020000000, float 0x3F97B58400000000, float 0x3F98BCC720000000,
  float 0x3F99CA9560000000, float 0x3F9ADEFAA0000000, float 0x3F9BFA0200000000, float 0x3F9D1BB720000000,
  float 0x3F9E442580000000, float 0x3F9F735820000000, float 0x3FA054AD20000000, float 0x3FA0F31B80000000,
  float 0x3FA194FCC0000000, float 0x3FA23A55E0000000, float 0x3FA2E32C60000000, float 0x3FA38F85C0000000,
  float 0x3FA43F6780000000, float 0x3FA4F2D640000000, float 0x3FA5A9D760000000, float 0x3FA6647000000000,
  float 0x3FA722A560000000, float 0x3FA7E47C60000000, float 0x3FA8A9FA20000000, float 0x3FA9732380000000,
  float 0x3FAA3FFDE0000000, float 0x3FAB108D40000000, float 0x3FABE4D6E0000000, float 0x3FACBCDFC0000000,
  float 0x3FAD98AC80000000, float 0x3FAE7841E0000000, float 0x3FAF5BA520000000, float 0x3FB0216CE0000000,
  float 0x3FB096F2A0000000, float 0x3FB10E6600000000, float 0x3FB187C940000000, float 0x3FB2031EC0000000,
  float 0x3FB28068A0000000, float 0x3FB2FFA940000000, float 0x3FB380E2C0000000, float 0x3FB4041760000000,
  float 0x3FB4894960000000, float 0x3FB5107AE0000000, float 0x3FB599AE00000000, float 0x3FB624E500000000,
  float 0x3FB6B22240000000, float 0x3FB7416760000000, float 0x3FB7D2B6A0000000, float 0x3FB8661240000000,
  float 0x3FB8FB7C40000000, float 0x3FB992F6C0000000, float 0x3FBA2C83E0000000, float 0x3FBAC82580000000,
  float 0x3FBB65DDE0000000, float 0x3FBC05AEE0000000, float 0x3FBCA79AA0000000, float 0x3FBD4BA320000000,
  float 0x3FBDF1CA40000000, float 0x3FBE9A1220000000, float 0x3FBF447D00000000, float 0x3FBFF10C20000000,
  float 0x3FC04FE0E0000000, float 0x3FC0A85000000000, float 0x3FC101D460000000, float 0x3FC15C6F00000000,
  float 0x3FC1B820A0000000, float 0x3FC214EA80000000, float 0x3FC272CD60000000, float 0x3FC2D1CA40000000,
  float 0x3FC331E200000000, float 0x3FC39315A0000000, float 0x3FC3F56600000000, float 0x3FC458D460000000,
  float 0x3FC4BD6120000000, float 0x3FC5230D80000000, float 0x3FC589DA00000000, float 0x3FC5F1C820000000,
  float 0x3FC65AD880000000, float 0x3FC6C50C20000000, float 0x3FC73063C0000000, float 0x3FC79CE060000000,
  float 0x3FC80A82C0000000, float 0x3FC8794BE0000000, float 0x3FC8E93C80000000, float 0x3FC95A55C0000000,
  float 0x3FC9CC9840000000, float 0x3FCA4004E0000000, float 0x3FCAB49CC0000000, float 0x3FCB2A6060000000,
  float 0x3FCBA15160000000, float 0x3FCC196F80000000, float 0x3FCC92BC00000000, float 0x3FCD0D37E0000000,
  float 0x3FCD88E400000000, float 0x3FCE05C180000000, float 0x3FCE83D080000000, float 0x3FCF031200000000,
  float 0x3FCF838700000000, float 0x3FD0029840000000, float 0x3FD0440780000000, float 0x3FD08611A0000000,
  float 0x3FD0C8B740000000, float 0x3FD10BF8A0000000, float 0x3FD14FD640000000, float 0x3FD1945060000000,
  float 0x3FD1D967A0000000, float 0x3FD21F1C20000000, float 0x3FD2656E80000000, float 0x3FD2AC5F00000000,
  float 0x3FD2F3EE20000000, float 0x3FD33C1C40000000, float 0x3FD384E9C0000000, float 0x3FD3CE56E0000000,
  float 0x3FD4186440000000, float 0x3FD4631240000000, float 0x3FD4AE6100000000, float 0x3FD4FA5120000000,
  float 0x3FD546E300000000, float 0x3FD59416E0000000, float 0x3FD5E1ED20000000, float 0x3FD6306660000000,
  float 0x3FD67F8300000000, float 0x3FD6CF4300000000, float 0x3FD71FA6E0000000, float 0x3FD770AF20000000,
  float 0x3FD7C25C20000000, float 0x3FD814AE20000000, float 0x3FD867A5A0000000, float 0x3FD8BB42E0000000,
  float 0x3FD90F8660000000, float 0x3FD9647060000000, float 0x3FD9BA0160000000, float 0x3FDA1039A0000000,
  float 0x3FDA671980000000, float 0x3FDABEA160000000, float 0x3FDB16D1A0000000, float 0x3FDB6FAA80000000,
  float 0x3FDBC92CA0000000, float 0x3FDC235820000000, float 0x3FDC7E2D60000000, float 0x3FDCD9ACE0000000,
  float 0x3FDD35D6C0000000, float 0x3FDD92ABA0000000, float 0x3FDDF02BA0000000, float 0x3FDE4E5740000000,
  float 0x3FDEAD2EC0000000, float 0x3FDF0CB280000000, float 0x3FDF6CE2E0000000, float 0x3FDFCDC040000000,
  float 0x3FE017A5A0000000, float 0x3FE048C1C0000000, float 0x3FE07A34E0000000, float 0x3FE0ABFF20000000,
  float 0x3FE0DE20C0000000, float 0x3FE11099E0000000, float 0x3FE1436AC0000000, float 0x3FE1769360000000,
  float 0x3FE1AA1400000000, float 0x3FE1DDECE0000000, float 0x3FE2121E20000000, float 0x3FE246A7C0000000,
  float 0x3FE27B8A20000000, float 0x3FE2B0C560000000, float 0x3FE2E659A0000000, float 0x3FE31C4720000000,
  float 0x3FE3528DE0000000, float 0x3FE3892E20000000, float 0x3FE3C02820000000, float 0x3FE3F77BE0000000,
  float 0x3FE42F29C0000000, float 0x3FE46731C0000000, float 0x3FE49F9400000000, float 0x3FE4D850C0000000,
  float 0x3FE5116820000000, float 0x3FE54ADA60000000, float 0x3FE584A7A0000000, float 0x3FE5BED000000000,
  float 0x3FE5F953C0000000, float 0x3FE63432E0000000, float 0x3FE66F6D80000000, float 0x3FE6AB0400000000,
  float 0x3FE6E6F660000000, float 0x3FE72344C0000000, float 0x3FE75FEF80000000, float 0x3FE79CF6A0000000,
  float 0x3FE7DA5A40000000, float 0x3FE8181A80000000, float 0x3FE85637C0000000, float 0x3FE894B200000000,
  float 0x3FE8D38960000000, float 0x3FE912BE20000000, float 0x3FE9525040000000, float 0x3FE9924020000000,
  float 0x3FE9D28DC0000000, float 0x3FEA133960000000, float 0x3FEA544300000000, float 0x3FEA95AAE0000000,
  float 0x3FEAD77140000000, float 0x3FEB199600000000, float 0x3FEB5C19A0000000, float 0x3FEB9EFC00000000,
  float 0x3FEBE23D80000000, float 0x3FEC25DDC0000000, float 0x3FEC69DDE0000000, float 0x3FECAE3D20000000,
  float 0x3FECF2FC60000000, float 0x3FED381AC0000000, float 0x3FED7D99A0000000, float 0x3FEDC377E0000000,
  float 0x3FEE09B700000000, float 0x3FEE5055E0000000, float 0x3FEE9755C0000000, float 0x3FEEDEB5C0000000,
  float 0x3FEF267720000000, float 0x3FEF6E98C0000000, float 0x3FEFB71C00000000, float 1.0
], align 16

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
  %img_null = icmp eq ptr %img, null
  br i1 %img_null, label %fail_null, label %chk_dim
chk_dim:
  %bad_w = icmp sle i32 %w, 0
  %bad_h = icmp sle i32 %h, 0
  %bad_c = icmp sle i32 %ch, 0
  %bad_c2 = icmp sgt i32 %ch, 64
  %bd0 = or i1 %bad_w, %bad_h
  %bd1 = or i1 %bad_c, %bad_c2
  %bd = or i1 %bd0, %bd1
  br i1 %bd, label %fail, label %chk_ovf
chk_ovf:
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %c64 = zext i32 %ch to i64
  %bps = call i64 @lml_img_format_bytes(i32 %fmt)
  %wh_r = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %w64, i64 %h64)
  %wh = extractvalue { i64, i1 } %wh_r, 0
  %ov1 = extractvalue { i64, i1 } %wh_r, 1
  %whc_r = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %wh, i64 %c64)
  %whc = extractvalue { i64, i1 } %whc_r, 0
  %ov2 = extractvalue { i64, i1 } %whc_r, 1
  %bytes_r = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %whc, i64 %bps)
  %bytes = extractvalue { i64, i1 } %bytes_r, 0
  %ov3 = extractvalue { i64, i1 } %bytes_r, 1
  %ov12 = or i1 %ov1, %ov2
  %any_ov = or i1 %ov12, %ov3
  %too_big = icmp ugt i64 %bytes, 4611686018427387904
  %bad_sz = or i1 %any_ov, %too_big
  br i1 %bad_sz, label %fail, label %do_alloc
do_alloc:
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
  call void @llvm.memset.p0.i8.i64(ptr %img, i8 0, i64 40, i1 false)
  ret i32 0
fail_null:
  ret i32 0
}

define dso_local void @lml_img_free(ptr %img) nounwind {
entry:
  %is_null = icmp eq ptr %img, null
  br i1 %is_null, label %ret_done, label %chk_pix
chk_pix:
  %p6 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 6
  %pix = load ptr, ptr %p6, align 8
  %nz = icmp ne ptr %pix, null
  br i1 %nz, label %do_free, label %zero
do_free:
  call void @lml_free(ptr %pix)
  br label %zero
zero:
  call void @llvm.memset.p0.i8.i64(ptr %img, i8 0, i64 40, i1 false)
  br label %ret_done
ret_done:
  ret void
}

; Remap integer pixel coordinate with WrapMode (0=Black, 1=Clamp, 2=Repeat, 3=OctahedralSphere)
; Returns 1 if valid (writes *out_x, *out_y), 0 if Black out-of-bounds or invalid args.
define dso_local i32 @lml_img_remap_coords(i32 %x_in, i32 %y_in, i32 %w, i32 %h, i32 %wrap, ptr %out_x, ptr %out_y) nounwind {
entry:
  %bad_w = icmp sle i32 %w, 0
  %bad_h = icmp sle i32 %h, 0
  %bad_ox = icmp eq ptr %out_x, null
  %bad_oy = icmp eq ptr %out_y, null
  %bad0 = or i1 %bad_w, %bad_h
  %bad1 = or i1 %bad_ox, %bad_oy
  %bad = or i1 %bad0, %bad1
  br i1 %bad, label %ret_black, label %dispatch

dispatch:
  %is_oct = icmp eq i32 %wrap, 3
  br i1 %is_oct, label %do_oct, label %do_sep

do_oct:
  ; Mirror flip when crossing octahedral boundary (computed in i64 to avoid i32 overflow)
  %x64 = sext i32 %x_in to i64
  %y64 = sext i32 %y_in to i64
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %x_lo = icmp slt i64 %x64, 0
  %x_hi = icmp sge i64 %x64, %w64
  %x_oob = or i1 %x_lo, %x_hi
  %wm1 = sub i64 %w64, 1
  %hm1 = sub i64 %h64, 1
  %x_neg = sub i64 -1, %x64
  %x_ovr1 = shl i64 %w64, 1
  %x_ovr = sub i64 %x_ovr1, 1
  %x_ovr2 = sub i64 %x_ovr, %x64
  %x1 = select i1 %x_lo, i64 %x_neg, i64 %x64
  %x2 = select i1 %x_hi, i64 %x_ovr2, i64 %x1
  %y_flip = sub i64 %hm1, %y64
  %y1 = select i1 %x_oob, i64 %y_flip, i64 %y64
  %y1_lo = icmp slt i64 %y1, 0
  %y1_hi = icmp sge i64 %y1, %h64
  %y1_oob = or i1 %y1_lo, %y1_hi
  %y_neg = sub i64 -1, %y1
  %y_ovr1 = shl i64 %h64, 1
  %y_ovr = sub i64 %y_ovr1, 1
  %y_ovr2 = sub i64 %y_ovr, %y1
  %y2 = select i1 %y1_lo, i64 %y_neg, i64 %y1
  %y3 = select i1 %y1_hi, i64 %y_ovr2, i64 %y2
  %x_flip = sub i64 %wm1, %x2
  %x3 = select i1 %y1_oob, i64 %x_flip, i64 %x2
  ; Clamp safeguard
  %xc0 = icmp slt i64 %x3, 0
  %xc1 = icmp sgt i64 %x3, %wm1
  %xf0 = select i1 %xc0, i64 0, i64 %x3
  %xf64 = select i1 %xc1, i64 %wm1, i64 %xf0
  %yc0 = icmp slt i64 %y3, 0
  %yc1 = icmp sgt i64 %y3, %hm1
  %yf0 = select i1 %yc0, i64 0, i64 %y3
  %yf64 = select i1 %yc1, i64 %hm1, i64 %yf0
  %xf = trunc i64 %xf64 to i32
  %yf = trunc i64 %yf64 to i32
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

define dso_local float @lml_img_get_channel(ptr %img, i32 %x_in, i32 %y_in, i32 %c, i32 %wrap) nounwind memory(read) {
entry:
  %rx = alloca i32, align 4
  %ry = alloca i32, align 4
  %img_null = icmp eq ptr %img, null
  %c_neg = icmp slt i32 %c, 0
  %pre_bad = or i1 %img_null, %c_neg
  br i1 %pre_bad, label %ret0, label %load_meta

load_meta:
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

  %bad_w = icmp sle i32 %w, 0
  %bad_h = icmp sle i32 %h, 0
  %bad_ch = icmp sle i32 %ch, 0
  %bad_p = icmp eq ptr %pix, null
  %bm0 = or i1 %bad_w, %bad_h
  %bm1 = or i1 %bad_ch, %bad_p
  %bad_m = or i1 %bm0, %bm1
  br i1 %bad_m, label %ret0, label %do_remap

do_remap:
  %ok = call i32 @lml_img_remap_coords(i32 %x_in, i32 %y_in, i32 %w, i32 %h, i32 %wrap, ptr %rx, ptr %ry)
  %inb = icmp ne i32 %ok, 0
  br i1 %inb, label %load_val, label %ret0
ret0:
  ret float 0.0

load_val:
  %x = load i32, ptr %rx, align 4
  %y = load i32, ptr %ry, align 4
  ; Negative c already rejected above; c >= ch broadcasts channel 0 (e.g. Gray -> RGB)
  %c_oob = icmp uge i32 %c, %ch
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
  ; Keep RGBA alpha channel (ch == 4 && c == 3) linear even in sRGB images
  %is_srgb0 = icmp eq i32 %enc, 1
  %is_ch4 = icmp eq i32 %ch, 4
  %is_c3 = icmp eq i32 %cc, 3
  %is_alpha = and i1 %is_ch4, %is_c3
  %not_alpha = xor i1 %is_alpha, true
  %is_srgb = and i1 %is_srgb0, %not_alpha
  br i1 %is_srgb, label %do_srgb, label %ret_lin
do_srgb:
  %b64 = zext i8 %bv to i64
  %lp = getelementptr inbounds [256 x float], ptr @g_srgb_u8_to_linear, i64 0, i64 %b64
  %vl = load float, ptr %lp, align 4
  ret float %vl
ret_lin:
  %bi = zext i8 %bv to i32
  %bf = sitofp i32 %bi to float
  %vn = fdiv float %bf, 255.0
  ret float %vn
}

define dso_local void @lml_img_set_channel(ptr %img, i32 %x, i32 %y, i32 %c, float %val) nounwind {
entry:
  %img_null = icmp eq ptr %img, null
  br i1 %img_null, label %ret_done, label %load_meta

load_meta:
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

  %bad_w = icmp sle i32 %w, 0
  %bad_h = icmp sle i32 %h, 0
  %bad_ch = icmp sle i32 %ch, 0
  %bad_p = icmp eq ptr %pix, null
  %bm0 = or i1 %bad_w, %bad_h
  %bm1 = or i1 %bad_ch, %bad_p
  %bad_m = or i1 %bm0, %bm1
  br i1 %bad_m, label %ret_done, label %chk_bounds

chk_bounds:
  %x_oob = icmp uge i32 %x, %w
  %y_oob = icmp uge i32 %y, %h
  %c_oob = icmp uge i32 %c, %ch
  %o0 = or i1 %x_oob, %y_oob
  %oob = or i1 %o0, %c_oob
  br i1 %oob, label %ret_done, label %do_set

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
  ; Keep RGBA alpha channel (ch == 4 && c == 3) linear even in sRGB images
  %is_srgb0 = icmp eq i32 %enc, 1
  %is_ch4 = icmp eq i32 %ch, 4
  %is_c3 = icmp eq i32 %c, 3
  %is_alpha = and i1 %is_ch4, %is_c3
  %not_alpha = xor i1 %is_alpha, true
  %is_srgb = and i1 %is_srgb0, %not_alpha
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
  %null_o = icmp eq ptr %out_img, null
  %too_sm = icmp slt i64 %len, 4
  %bad0 = or i1 %null_d, %null_o
  %bad = or i1 %bad0, %too_sm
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
  %n0 = icmp eq ptr %img, null
  %n1 = icmp eq ptr %out_buf, null
  %n2 = icmp eq ptr %out_len, null
  %na = or i1 %n0, %n1
  %nb = or i1 %na, %n2
  br i1 %nb, label %fail, label %disp
disp:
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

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
declare i32 @lml_png_decode_with_flags(ptr, i64, ptr, i32)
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
  float 0x3F63E45680000000, float 0x3F6660E160000000, float 0x3F68DD6C20000000, float 0x3F6B6A3140000000,
  float 0x3F6E1E3140000000, float 0x3F707C3860000000, float 0x3F71FCC260000000, float 0x3F7390FF60000000,
  float 0x3F753936A0000000, float 0x3F76F5ADA0000000, float 0x3F78C6A8E0000000, float 0x3F7AAC6BA0000000,
  float 0x3F7CA737A0000000, float 0x3F7EB74D60000000, float 0x3F806E76A0000000, float 0x3F818C2A40000000,
  float 0x3F82B4E060000000, float 0x3F83E8B780000000, float 0x3F8527CD00000000, float 0x3F86723E80000000,
  float 0x3F87C828C0000000, float 0x3F8929A800000000, float 0x3F8A96D8E0000000, float 0x3F8C0FD620000000,
  float 0x3F8D94BB80000000, float 0x3F8F25A3E0000000, float 0x3F906154E0000000, float 0x3F9135F3A0000000,
  float 0x3F9210BB20000000, float 0x3F92F1B8A0000000, float 0x3F93D8F800000000, float 0x3F94C68620000000,
  float 0x3F95BA6F60000000, float 0x3F96B4BFE0000000, float 0x3F97B583C0000000, float 0x3F98BCC6E0000000,
  float 0x3F99CA9560000000, float 0x3F9ADEFA60000000, float 0x3F9BFA01C0000000, float 0x3F9D1BB6E0000000,
  float 0x3F9E442520000000, float 0x3F9F7357E0000000, float 0x3FA054AD00000000, float 0x3FA0F31B60000000,
  float 0x3FA194FC80000000, float 0x3FA23A55C0000000, float 0x3FA2E32C60000000, float 0x3FA38F85C0000000,
  float 0x3FA43F6720000000, float 0x3FA4F2D5E0000000, float 0x3FA5A9D700000000, float 0x3FA6646FA0000000,
  float 0x3FA722A560000000, float 0x3FA7E47C60000000, float 0x3FA8A9FA20000000, float 0x3FA9732380000000,
  float 0x3FAA3FFD60000000, float 0x3FAB108CC0000000, float 0x3FABE4D680000000, float 0x3FACBCDF60000000,
  float 0x3FAD98AC20000000, float 0x3FAE784180000000, float 0x3FAF5BA420000000, float 0x3FB0216C80000000,
  float 0x3FB096F220000000, float 0x3FB10E65C0000000, float 0x3FB187C900000000, float 0x3FB2031E80000000,
  float 0x3FB2806860000000, float 0x3FB2FFA900000000, float 0x3FB380E280000000, float 0x3FB4041720000000,
  float 0x3FB4894920000000, float 0x3FB5107AA0000000, float 0x3FB599ADC0000000, float 0x3FB624E4C0000000,
  float 0x3FB6B221A0000000, float 0x3FB74166C0000000, float 0x3FB7D2B600000000, float 0x3FB86611A0000000,
  float 0x3FB8FB7C00000000, float 0x3FB992F680000000, float 0x3FBA2C8380000000, float 0x3FBAC82540000000,
  float 0x3FBB65DDA0000000, float 0x3FBC05AEA0000000, float 0x3FBCA79A60000000, float 0x3FBD4BA2C0000000,
  float 0x3FBDF1C9E0000000, float 0x3FBE9A11C0000000, float 0x3FBF447C40000000, float 0x3FBFF10B60000000,
  float 0x3FC04FE080000000, float 0x3FC0A84FA0000000, float 0x3FC101D400000000, float 0x3FC15C6EA0000000,
  float 0x3FC1B82080000000, float 0x3FC214EA40000000, float 0x3FC272CD20000000, float 0x3FC2D1CA00000000,
  float 0x3FC331E1C0000000, float 0x3FC3931560000000, float 0x3FC3F565E0000000, float 0x3FC458D400000000,
  float 0x3FC4BD60C0000000, float 0x3FC5230D00000000, float 0x3FC589D9C0000000, float 0x3FC5F1C800000000,
  float 0x3FC65AD860000000, float 0x3FC6C50BE0000000, float 0x3FC7306380000000, float 0x3FC79CE020000000,
  float 0x3FC80A82C0000000, float 0x3FC8794BE0000000, float 0x3FC8E93C80000000, float 0x3FC95A55C0000000,
  float 0x3FC9CC9840000000, float 0x3FCA4004E0000000, float 0x3FCAB49CC0000000, float 0x3FCB2A6060000000,
  float 0x3FCBA15160000000, float 0x3FCC196F80000000, float 0x3FCC92BC00000000, float 0x3FCD0D37E0000000,
  float 0x3FCD88E400000000, float 0x3FCE05C100000000, float 0x3FCE83CFE0000000, float 0x3FCF031180000000,
  float 0x3FCF838680000000, float 0x3FD00297E0000000, float 0x3FD0440720000000, float 0x3FD0861160000000,
  float 0x3FD0C8B700000000, float 0x3FD10BF860000000, float 0x3FD14FD600000000, float 0x3FD1945020000000,
  float 0x3FD1D96740000000, float 0x3FD21F1C20000000, float 0x3FD2656E80000000, float 0x3FD2AC5F00000000,
  float 0x3FD2F3EE20000000, float 0x3FD33C1C40000000, float 0x3FD384E9C0000000, float 0x3FD3CE56E0000000,
  float 0x3FD4186440000000, float 0x3FD4631240000000, float 0x3FD4AE6100000000, float 0x3FD4FA5120000000,
  float 0x3FD546E300000000, float 0x3FD59416E0000000, float 0x3FD5E1ED20000000, float 0x3FD6306660000000,
  float 0x3FD67F82C0000000, float 0x3FD6CF42A0000000, float 0x3FD71FA680000000, float 0x3FD770AEC0000000,
  float 0x3FD7C25BC0000000, float 0x3FD814ADC0000000, float 0x3FD867A540000000, float 0x3FD8BB4280000000,
  float 0x3FD90F8600000000, float 0x3FD9647000000000, float 0x3FD9BA0100000000, float 0x3FDA103940000000,
  float 0x3FDA671920000000, float 0x3FDABEA100000000, float 0x3FDB16D140000000, float 0x3FDB6FAA20000000,
  float 0x3FDBC92CA0000000, float 0x3FDC235820000000, float 0x3FDC7E2D60000000, float 0x3FDCD9ACE0000000,
  float 0x3FDD35D6C0000000, float 0x3FDD92ABA0000000, float 0x3FDDF02BA0000000, float 0x3FDE4E5740000000,
  float 0x3FDEAD2EC0000000, float 0x3FDF0CB280000000, float 0x3FDF6CE2E0000000, float 0x3FDFCDC040000000,
  float 0x3FE017A560000000, float 0x3FE048C180000000, float 0x3FE07A34A0000000, float 0x3FE0ABFF00000000,
  float 0x3FE0DE20A0000000, float 0x3FE11099C0000000, float 0x3FE1436A80000000, float 0x3FE1769320000000,
  float 0x3FE1AA13E0000000, float 0x3FE1DDECA0000000, float 0x3FE2121DE0000000, float 0x3FE246A7A0000000,
  float 0x3FE27B8A00000000, float 0x3FE2B0C540000000, float 0x3FE2E65980000000, float 0x3FE31C46E0000000,
  float 0x3FE3528DA0000000, float 0x3FE3892E00000000, float 0x3FE3C027E0000000, float 0x3FE3F77BC0000000,
  float 0x3FE42F29C0000000, float 0x3FE46731C0000000, float 0x3FE49F9400000000, float 0x3FE4D850C0000000,
  float 0x3FE5116820000000, float 0x3FE54ADA60000000, float 0x3FE584A7A0000000, float 0x3FE5BED000000000,
  float 0x3FE5F95380000000, float 0x3FE63432A0000000, float 0x3FE66F6D40000000, float 0x3FE6AB03C0000000,
  float 0x3FE6E6F620000000, float 0x3FE7234480000000, float 0x3FE75FEF40000000, float 0x3FE79CF660000000,
  float 0x3FE7DA5A00000000, float 0x3FE8181A40000000, float 0x3FE8563780000000, float 0x3FE894B1C0000000,
  float 0x3FE8D38920000000, float 0x3FE912BDE0000000, float 0x3FE9525000000000, float 0x3FE9923FE0000000,
  float 0x3FE9D28D80000000, float 0x3FEA133900000000, float 0x3FEA5442C0000000, float 0x3FEA95AAA0000000,
  float 0x3FEAD770E0000000, float 0x3FEB1995C0000000, float 0x3FEB5C1960000000, float 0x3FEB9EFBC0000000,
  float 0x3FEBE23D80000000, float 0x3FEC25DE00000000, float 0x3FEC69DDE0000000, float 0x3FECAE3D20000000,
  float 0x3FECF2FC20000000, float 0x3FED381AC0000000, float 0x3FED7D9960000000, float 0x3FEDC377E0000000,
  float 0x3FEE09B6C0000000, float 0x3FEE5055E0000000, float 0x3FEE975580000000, float 0x3FEEDEB5C0000000,
  float 0x3FEF2676C0000000, float 0x3FEF6E98C0000000, float 0x3FEFB71BC0000000, float 1.0
], align 16

; API: Decode an unsigned sRGB byte to a normalized linear float. Alpha is not color encoded.
define dso_local float @lml_img_srgb_u8_to_linear(i8 %b) nounwind memory(none) {
entry:
  %idx = zext i8 %b to i64
  %p = getelementptr inbounds [256 x float], ptr @g_srgb_u8_to_linear, i64 0, i64 %idx
  %v = load float, ptr %p, align 4
  ret float %v
}

; Returns a component width, not a pixel stride or a format validity check.
; API: Return bytes per channel (U8:1, HALF:2, FLOAT:4). Multiply by channel count for a packed pixel.
define dso_local i64 @lml_img_bytes_per_channel(i32 %fmt) nounwind memory(none) {
entry:
  %is_f = icmp eq i32 %fmt, 2
  %is_h = icmp eq i32 %fmt, 1
  %b0 = select i1 %is_h, i64 2, i64 1
  %b = select i1 %is_f, i64 4, i64 %b0
  ret i64 %b
}

; Zero denotes invalid layout or arithmetic overflow.
define internal i64 @img_required_bytes(i32 %w, i32 %h, i32 %ch, i32 %fmt, i32 %enc) nounwind memory(none) {
entry:
  %bad_w = icmp sle i32 %w, 0
  %bad_h = icmp sle i32 %h, 0
  %bad_c = icmp sle i32 %ch, 0
  %bad_fmt = icmp ugt i32 %fmt, 2
  %bad_enc = icmp ugt i32 %enc, 1
  %fp = icmp ne i32 %fmt, 0
  %nonlinear = icmp ne i32 %enc, 0
  %bad_pair = and i1 %fp, %nonlinear
  %bad_enum = or i1 %bad_fmt, %bad_enc
  %bad_type = or i1 %bad_enum, %bad_pair
  %bd0 = or i1 %bad_w, %bad_h
  %bd1 = or i1 %bad_c, %bad_type
  %bd = or i1 %bd0, %bd1
  br i1 %bd, label %fail, label %chk_ovf
chk_ovf:
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %c64 = zext i32 %ch to i64
  %bps = call i64 @lml_img_bytes_per_channel(i32 %fmt)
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
  br i1 %any_ov, label %fail, label %ok
ok:
  ret i64 %bytes
fail:
  ret i64 0
}

; API: Check consistency of dimensions, format, storage and encoding. Does not take ownership or inspect pixel finiteness.
define dso_local i32 @lml_img_validate(ptr captures(address_is_null) %img) nounwind memory(argmem: read) {
entry:
  %missing = icmp eq ptr %img, null
  br i1 %missing, label %fail, label %check
check:
  %p0 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 0
  %w = load i32, ptr %p0, align 4
  %p1 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %h = load i32, ptr %p1, align 4
  %p2 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %ch = load i32, ptr %p2, align 4
  %p3 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 3
  %fmt = load i32, ptr %p3, align 4
  %p4 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 4
  %enc = load i32, ptr %p4, align 4
  %p6 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 6
  %pix = load ptr, ptr %p6, align 8
  %p7 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 7
  %len = load i64, ptr %p7, align 8
  %bytes = call i64 @img_required_bytes(i32 %w, i32 %h, i32 %ch, i32 %fmt, i32 %enc)
  %present = icmp ne ptr %pix, null
  %valid = icmp ne i64 %bytes, 0
  %fits = icmp ule i64 %bytes, %len
  %positive = icmp sgt i64 %len, 0
  %layout = and i1 %present, %valid
  %capacity = and i1 %positive, %fits
  %ok = and i1 %layout, %capacity
  %result = zext i1 %ok to i32
  ret i32 %result
fail:
  ret i32 0
}

; API: Allocate storage for a fresh image descriptor. Fill before reading. On success (1) release with `lml_img_free`.
define dso_local i32 @lml_img_init(ptr %img, i32 %w, i32 %h, i32 %ch, i32 %fmt, i32 %enc) nounwind {
entry:
  %img_null = icmp eq ptr %img, null
  br i1 %img_null, label %fail_null, label %chk_dim
chk_dim:
  %bytes = call i64 @img_required_bytes(i32 %w, i32 %h, i32 %ch, i32 %fmt, i32 %enc)
  %bad_size = icmp eq i64 %bytes, 0
  %too_big = icmp ugt i64 %bytes, 4611686018427387904
  %too_many = icmp sgt i32 %ch, 64
  %bad_alloc = or i1 %too_big, %too_many
  %invalid = or i1 %bad_size, %bad_alloc
  br i1 %invalid, label %fail, label %do_alloc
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

; API: Release owned image storage, not the caller's descriptor. Existing pixel views become invalid.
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
; API: Rewrite pixel coordinates according to wrap mode. Check the result before accessing storage at the remapped location.
define dso_local i32 @lml_img_remap_coords(i32 %x_in, i32 %y_in, i32 %w, i32 %h, i32 %wrap, ptr %out_x, ptr %out_y) nounwind {
entry:
  %bad_w = icmp sle i32 %w, 0
  %bad_h = icmp sle i32 %h, 0
  %bad_ox = icmp eq ptr %out_x, null
  %bad_oy = icmp eq ptr %out_y, null
  %bad0 = or i1 %bad_w, %bad_h
  %bad1 = or i1 %bad_ox, %bad_oy
  %bad = or i1 %bad0, %bad1
  %bad_wrap = icmp ugt i32 %wrap, 3
  %invalid = or i1 %bad, %bad_wrap
  br i1 %invalid, label %ret_black, label %dispatch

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
  %xb = icmp uge i32 %x_in, %w
  %yb = icmp uge i32 %y_in, %h
  %oob = or i1 %xb, %yb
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
  ; Fast path: in-bounds unsigned check skips srem completely
  %rx_inb = icmp ult i32 %x_in, %w
  %ry_inb = icmp ult i32 %y_in, %h
  %r_both = and i1 %rx_inb, %ry_inb
  br i1 %r_both, label %ret_in, label %rep_x

rep_x:
  br i1 %rx_inb, label %rep_y, label %rep_x_oob
rep_x_oob:
  %wm1r = sub i32 %w, 1
  %w_p2a = and i32 %w, %wm1r
  %w_p2 = icmp eq i32 %w_p2a, 0
  br i1 %w_p2, label %rep_x_p2, label %rep_x_rem
rep_x_p2:
  %xr_p2 = and i32 %x_in, %wm1r
  br label %rep_y
rep_x_rem:
  %xr0 = srem i32 %x_in, %w
  %xr_neg = icmp slt i32 %xr0, 0
  %xr1 = add i32 %xr0, %w
  %xr_rem = select i1 %xr_neg, i32 %xr1, i32 %xr0
  br label %rep_y

rep_y:
  %xr = phi i32 [ %x_in, %rep_x ], [ %xr_p2, %rep_x_p2 ], [ %xr_rem, %rep_x_rem ]
  br i1 %ry_inb, label %rep_done, label %rep_y_oob
rep_y_oob:
  %hm1r = sub i32 %h, 1
  %h_p2a = and i32 %h, %hm1r
  %h_p2 = icmp eq i32 %h_p2a, 0
  br i1 %h_p2, label %rep_y_p2, label %rep_y_rem
rep_y_p2:
  %yr_p2 = and i32 %y_in, %hm1r
  br label %rep_done
rep_y_rem:
  %yr0 = srem i32 %y_in, %h
  %yr_neg = icmp slt i32 %yr0, 0
  %yr1 = add i32 %yr0, %h
  %yr_rem = select i1 %yr_neg, i32 %yr1, i32 %yr0
  br label %rep_done

rep_done:
  %yr = phi i32 [ %y_in, %rep_y ], [ %yr_p2, %rep_y_p2 ], [ %yr_rem, %rep_y_rem ]
  store i32 %xr, ptr %out_x, align 4
  store i32 %yr, ptr %out_y, align 4
  ret i32 1
}

; API: Read one channel at integer pixel coordinates under the requested wrap mode. Channel indices start at zero.
define dso_local float @lml_img_get_channel(ptr %img, i32 %x_in, i32 %y_in, i32 %c, i32 %wrap) nounwind memory(read) {
entry:
  %rx = alloca i32, align 4
  %ry = alloca i32, align 4
  %valid = call i32 @lml_img_validate(ptr %img)
  %invalid = icmp eq i32 %valid, 0
  %c_neg = icmp slt i32 %c, 0
  %pre_bad = or i1 %invalid, %c_neg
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
  ; Keep RGBA alpha channel (ch >= 4 && c == 3) linear even in sRGB images
  %is_srgb0 = icmp eq i32 %enc, 1
  %is_ch4 = icmp sge i32 %ch, 4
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
  %bd = uitofp i8 %bv to double
  %vd = fmul double %bd, 0x3F70101010101010 ; 1.0 / 255.0 (bit-exact with float fdiv for all 0..255)
  %vn = fptrunc double %vd to float
  ret float %vn
}

; Bulk RGB texel fetch: 1 coordinate remap + 1 format/encoding dispatch per texel.
; API: Read a wrapped pixel into three caller-provided floats in RGB order. Supply room for all three components.
define dso_local void @lml_img_get_channels_rgb(ptr %img, i32 %x_in, i32 %y_in, i32 %wrap, ptr %out_rgb3) nounwind {
entry:
  %rx = alloca i32, align 4
  %ry = alloca i32, align 4
  %out_null = icmp eq ptr %out_rgb3, null
  br i1 %out_null, label %ret_done, label %chk_img

chk_img:
  %valid = call i32 @lml_img_validate(ptr %img)
  %invalid = icmp eq i32 %valid, 0
  br i1 %invalid, label %ret_zero, label %load_meta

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

  %ok = call i32 @lml_img_remap_coords(i32 %x_in, i32 %y_in, i32 %w, i32 %h, i32 %wrap, ptr %rx, ptr %ry)
  %inb = icmp ne i32 %ok, 0
  br i1 %inb, label %load_val, label %ret_zero

ret_zero:
  %z1 = getelementptr float, ptr %out_rgb3, i64 1
  %z2 = getelementptr float, ptr %out_rgb3, i64 2
  store float 0.0, ptr %out_rgb3, align 4
  store float 0.0, ptr %z1, align 4
  store float 0.0, ptr %z2, align 4
  ret void

load_val:
  %x = load i32, ptr %rx, align 4
  %y = load i32, ptr %ry, align 4
  %y64 = sext i32 %y to i64
  %w64 = sext i32 %w to i64
  %x64 = sext i32 %x to i64
  %ch64 = sext i32 %ch to i64
  %yw = mul i64 %y64, %w64
  %px = add i64 %yw, %x64
  %base = mul i64 %px, %ch64
  %ge2 = icmp sge i32 %ch, 2
  %ge3 = icmp sge i32 %ch, 3
  %o1 = select i1 %ge2, i64 1, i64 0
  %o2 = select i1 %ge3, i64 2, i64 0
  %is_f = icmp eq i32 %fmt, 2
  br i1 %is_f, label %rd_f32, label %chk_h

rd_f32:
  %fp0 = getelementptr float, ptr %pix, i64 %base
  %fp1 = getelementptr float, ptr %fp0, i64 %o1
  %fp2 = getelementptr float, ptr %fp0, i64 %o2
  %fr = load float, ptr %fp0, align 4
  %fg = load float, ptr %fp1, align 4
  %fb = load float, ptr %fp2, align 4
  br label %store_out

chk_h:
  %is_h = icmp eq i32 %fmt, 1
  br i1 %is_h, label %rd_f16, label %rd_u8

rd_f16:
  %hp0 = getelementptr i16, ptr %pix, i64 %base
  %hv0 = load i16, ptr %hp0, align 2
  %hr = call float @lml_half_to_f32(i16 %hv0)
  br i1 %ge2, label %rd_f16_g, label %store_out_h1
store_out_h1:
  br label %store_out
rd_f16_g:
  %hp1 = getelementptr i16, ptr %hp0, i64 1
  %hv1 = load i16, ptr %hp1, align 2
  %hg = call float @lml_half_to_f32(i16 %hv1)
  br i1 %ge3, label %rd_f16_b, label %store_out_h2
store_out_h2:
  br label %store_out
rd_f16_b:
  %hp2 = getelementptr i16, ptr %hp0, i64 2
  %hv2 = load i16, ptr %hp2, align 2
  %hb = call float @lml_half_to_f32(i16 %hv2)
  br label %store_out

rd_u8:
  %bp0 = getelementptr i8, ptr %pix, i64 %base
  %bp1 = getelementptr i8, ptr %bp0, i64 %o1
  %bp2 = getelementptr i8, ptr %bp0, i64 %o2
  %b0 = load i8, ptr %bp0, align 1
  %b1 = load i8, ptr %bp1, align 1
  %b2 = load i8, ptr %bp2, align 1
  %is_srgb = icmp eq i32 %enc, 1
  br i1 %is_srgb, label %rd_u8_srgb, label %rd_u8_lin

rd_u8_srgb:
  %i0 = zext i8 %b0 to i64
  %i1 = zext i8 %b1 to i64
  %i2 = zext i8 %b2 to i64
  %lp0 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_to_linear, i64 0, i64 %i0
  %lp1 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_to_linear, i64 0, i64 %i1
  %lp2 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_to_linear, i64 0, i64 %i2
  %sr = load float, ptr %lp0, align 4
  %sg = load float, ptr %lp1, align 4
  %sb = load float, ptr %lp2, align 4
  br label %store_out

rd_u8_lin:
  %d0 = uitofp i8 %b0 to double
  %d1 = uitofp i8 %b1 to double
  %d2 = uitofp i8 %b2 to double
  %m0 = fmul double %d0, 0x3F70101010101010
  %m1 = fmul double %d1, 0x3F70101010101010
  %m2 = fmul double %d2, 0x3F70101010101010
  %lr = fptrunc double %m0 to float
  %lg = fptrunc double %m1 to float
  %lb = fptrunc double %m2 to float
  br label %store_out

store_out:
  %or = phi float [ %fr, %rd_f32 ], [ %hr, %store_out_h1 ], [ %hr, %store_out_h2 ], [ %hr, %rd_f16_b ], [ %sr, %rd_u8_srgb ], [ %lr, %rd_u8_lin ]
  %og = phi float [ %fg, %rd_f32 ], [ %hr, %store_out_h1 ], [ %hg, %store_out_h2 ], [ %hg, %rd_f16_b ], [ %sg, %rd_u8_srgb ], [ %lg, %rd_u8_lin ]
  %ob = phi float [ %fb, %rd_f32 ], [ %hr, %store_out_h1 ], [ %hr, %store_out_h2 ], [ %hb, %rd_f16_b ], [ %sb, %rd_u8_srgb ], [ %lb, %rd_u8_lin ]
  %out1 = getelementptr float, ptr %out_rgb3, i64 1
  %out2 = getelementptr float, ptr %out_rgb3, i64 2
  store float %or, ptr %out_rgb3, align 4
  store float %og, ptr %out1, align 4
  store float %ob, ptr %out2, align 4
  br label %ret_done

ret_done:
  ret void
}

; Bulk RGBA texel fetch: returns <4 x float> {r, g, b, a}, with a=1.0 if ch < 4 and r=g=b=c0 if ch == 1.
; API: Read one pixel as four float lanes under the selected wrap policy. No allocation or ownership transfer.
define dso_local <4 x float> @lml_img_get_channels_rgba(ptr %img, i32 %x_in, i32 %y_in, i32 %wrap) nounwind memory(read) {
entry:
  %rx = alloca i32, align 4
  %ry = alloca i32, align 4
  %valid = call i32 @lml_img_validate(ptr %img)
  %invalid = icmp eq i32 %valid, 0
  br i1 %invalid, label %ret_zero, label %load_meta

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

  %ok = call i32 @lml_img_remap_coords(i32 %x_in, i32 %y_in, i32 %w, i32 %h, i32 %wrap, ptr %rx, ptr %ry)
  %inb = icmp ne i32 %ok, 0
  br i1 %inb, label %load_val, label %ret_zero

ret_zero:
  ret <4 x float> zeroinitializer

load_val:
  %x = load i32, ptr %rx, align 4
  %y = load i32, ptr %ry, align 4
  %y64 = sext i32 %y to i64
  %w64 = sext i32 %w to i64
  %x64 = sext i32 %x to i64
  %ch64 = sext i32 %ch to i64
  %yw = mul i64 %y64, %w64
  %px = add i64 %yw, %x64
  %base = mul i64 %px, %ch64
  %ge2 = icmp sge i32 %ch, 2
  %ge3 = icmp sge i32 %ch, 3
  %has_a = icmp sge i32 %ch, 4
  %o1 = select i1 %ge2, i64 1, i64 0
  %o2 = select i1 %ge3, i64 2, i64 0
  %is_f = icmp eq i32 %fmt, 2
  br i1 %is_f, label %rd_f32, label %chk_h

rd_f32:
  %fp0 = getelementptr float, ptr %pix, i64 %base
  %fp1 = getelementptr float, ptr %fp0, i64 %o1
  %fp2 = getelementptr float, ptr %fp0, i64 %o2
  %fr = load float, ptr %fp0, align 4
  %fg = load float, ptr %fp1, align 4
  %fb = load float, ptr %fp2, align 4
  br i1 %has_a, label %rd_f32_a, label %pack_res
rd_f32_a:
  %fp3 = getelementptr float, ptr %fp0, i64 3
  %fa = load float, ptr %fp3, align 4
  br label %pack_res

chk_h:
  %is_h = icmp eq i32 %fmt, 1
  br i1 %is_h, label %rd_f16, label %rd_u8

rd_f16:
  %hp0 = getelementptr i16, ptr %pix, i64 %base
  %hv0 = load i16, ptr %hp0, align 2
  %hr = call float @lml_half_to_f32(i16 %hv0)
  br i1 %ge2, label %rd_f16_g, label %pack_h1
pack_h1:
  br label %pack_res
rd_f16_g:
  %hp1 = getelementptr i16, ptr %hp0, i64 1
  %hv1 = load i16, ptr %hp1, align 2
  %hg = call float @lml_half_to_f32(i16 %hv1)
  br i1 %ge3, label %rd_f16_b, label %pack_h2
pack_h2:
  br label %pack_res
rd_f16_b:
  %hp2 = getelementptr i16, ptr %hp0, i64 2
  %hv2 = load i16, ptr %hp2, align 2
  %hb = call float @lml_half_to_f32(i16 %hv2)
  br i1 %has_a, label %rd_f16_a, label %pack_res
rd_f16_a:
  %hp3 = getelementptr i16, ptr %hp0, i64 3
  %hv3 = load i16, ptr %hp3, align 2
  %ha = call float @lml_half_to_f32(i16 %hv3)
  br label %pack_res

rd_u8:
  %bp0 = getelementptr i8, ptr %pix, i64 %base
  %bp1 = getelementptr i8, ptr %bp0, i64 %o1
  %bp2 = getelementptr i8, ptr %bp0, i64 %o2
  %b0 = load i8, ptr %bp0, align 1
  %b1 = load i8, ptr %bp1, align 1
  %b2 = load i8, ptr %bp2, align 1
  %is_srgb = icmp eq i32 %enc, 1
  br i1 %is_srgb, label %rd_u8_srgb, label %rd_u8_lin

rd_u8_srgb:
  %i0 = zext i8 %b0 to i64
  %i1 = zext i8 %b1 to i64
  %i2 = zext i8 %b2 to i64
  %lp0 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_to_linear, i64 0, i64 %i0
  %lp1 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_to_linear, i64 0, i64 %i1
  %lp2 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_to_linear, i64 0, i64 %i2
  %sr = load float, ptr %lp0, align 4
  %sg = load float, ptr %lp1, align 4
  %sb = load float, ptr %lp2, align 4
  br i1 %has_a, label %rd_u8_srgb_a, label %pack_res
rd_u8_srgb_a:
  %bp3s = getelementptr i8, ptr %bp0, i64 3
  %b3s = load i8, ptr %bp3s, align 1
  %d3s = uitofp i8 %b3s to double
  %m3s = fmul double %d3s, 0x3F70101010101010
  %sa_lin = fptrunc double %m3s to float
  br label %pack_res
rd_u8_lin:
  %d0 = uitofp i8 %b0 to double
  %d1 = uitofp i8 %b1 to double
  %d2 = uitofp i8 %b2 to double
  %m0 = fmul double %d0, 0x3F70101010101010
  %m1 = fmul double %d1, 0x3F70101010101010
  %m2 = fmul double %d2, 0x3F70101010101010
  %lr = fptrunc double %m0 to float
  %lg = fptrunc double %m1 to float
  %lb = fptrunc double %m2 to float
  br i1 %has_a, label %rd_u8_lin_a, label %pack_res
rd_u8_lin_a:
  %bp3l = getelementptr i8, ptr %bp0, i64 3
  %b3l = load i8, ptr %bp3l, align 1
  %d3l = uitofp i8 %b3l to double
  %m3l = fmul double %d3l, 0x3F70101010101010
  %la = fptrunc double %m3l to float
  br label %pack_res

pack_res:
  %or = phi float [ %fr, %rd_f32 ], [ %fr, %rd_f32_a ], [ %hr, %pack_h1 ], [ %hr, %pack_h2 ], [ %hr, %rd_f16_b ], [ %hr, %rd_f16_a ], [ %sr, %rd_u8_srgb ], [ %sr, %rd_u8_srgb_a ], [ %lr, %rd_u8_lin ], [ %lr, %rd_u8_lin_a ]
  %og = phi float [ %fg, %rd_f32 ], [ %fg, %rd_f32_a ], [ %hr, %pack_h1 ], [ %hg, %pack_h2 ], [ %hg, %rd_f16_b ], [ %hg, %rd_f16_a ], [ %sg, %rd_u8_srgb ], [ %sg, %rd_u8_srgb_a ], [ %lg, %rd_u8_lin ], [ %lg, %rd_u8_lin_a ]
  %ob = phi float [ %fb, %rd_f32 ], [ %fb, %rd_f32_a ], [ %hr, %pack_h1 ], [ %hr, %pack_h2 ], [ %hb, %rd_f16_b ], [ %hb, %rd_f16_a ], [ %sb, %rd_u8_srgb ], [ %sb, %rd_u8_srgb_a ], [ %lb, %rd_u8_lin ], [ %lb, %rd_u8_lin_a ]
  %oa = phi float [ 1.0, %rd_f32 ], [ %fa, %rd_f32_a ], [ 1.0, %pack_h1 ], [ 1.0, %pack_h2 ], [ 1.0, %rd_f16_b ], [ %ha, %rd_f16_a ], [ 1.0, %rd_u8_srgb ], [ %sa_lin, %rd_u8_srgb_a ], [ 1.0, %rd_u8_lin ], [ %la, %rd_u8_lin_a ]
  %v0 = insertelement <4 x float> poison, float %or, i64 0
  %v1 = insertelement <4 x float> %v0, float %og, i64 1
  %v2 = insertelement <4 x float> %v1, float %ob, i64 2
  %v3 = insertelement <4 x float> %v2, float %oa, i64 3
  ret <4 x float> %v3
}

; API: Store a float at integer pixel coordinates. Use a valid channel; destination format and encoding control quantization.
define dso_local void @lml_img_set_channel(ptr %img, i32 %x, i32 %y, i32 %c, float %val) nounwind {
entry:
  %valid = call i32 @lml_img_validate(ptr %img)
  %invalid = icmp eq i32 %valid, 0
  br i1 %invalid, label %ret_done, label %load_meta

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
  ; Keep RGBA alpha channel (ch >= 4 && c == 3) linear even in sRGB images
  %is_srgb0 = icmp eq i32 %enc, 1
  %is_ch4 = icmp sge i32 %ch, 4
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
; Preserve the original ABI for callers that still declare the old symbol.
@lml_img_decode_ex = alias i32 (ptr, i64, ptr, i32), ptr @lml_img_decode_with_flags

; API: Decode the selected image format bytes into a fresh LmlImage, optionally forcing linear decoding (`force_linear != 0`). On success (1) release pixels with `lml_img_free`; input bytes remain caller-owned.
define dso_local i32 @lml_img_decode_with_flags(ptr %data, i64 %len, ptr %out_img, i32 %force_linear) nounwind {
entry:
  %null_d = icmp eq ptr %data, null
  %null_o = icmp eq ptr %out_img, null
  br i1 %null_o, label %fail, label %clear
clear:
  call void @llvm.memset.p0.i8.i64(ptr %out_img, i8 0, i64 40, i1 false)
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
  %rp = call i32 @lml_png_decode_with_flags(ptr %data, i64 %len, ptr %out_img, i32 %force_linear)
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
  %qoi_ok = icmp ne i32 %rq, 0
  %flin = icmp ne i32 %force_linear, 0
  %qoi_lin = and i1 %qoi_ok, %flin
  br i1 %qoi_lin, label %qoi_set_lin, label %qoi_ret
qoi_set_lin:
  %q_encp = getelementptr %struct.LmlImage, ptr %out_img, i64 0, i32 4
  store i32 0, ptr %q_encp, align 4
  br label %qoi_ret
qoi_ret:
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

; API: Decode the selected image format bytes into a fresh LmlImage. On success (1) release pixels with `lml_img_free`; input bytes remain caller-owned.
define dso_local i32 @lml_img_decode(ptr %data, i64 %len, ptr %out_img) nounwind {
entry:
  %r = call i32 @lml_img_decode_with_flags(ptr %data, i64 %len, ptr %out_img, i32 0)
  ret i32 %r
}

; Encode LmlImage into memory buffer (caller frees *out_buf with @lml_free).
; fmt_id: 0=PNG, 1=QOI, 2=PFM, 3=HDR.
; API: Encode a borrowed image as the selected image format. On success (1) use the byte length and release the resulting allocation with `lml_free`.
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

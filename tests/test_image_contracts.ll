; Portable image, codec and drawing contracts.

%struct.LmlImage = type {i32, i32, i32, i32, i32, i32, ptr, i64}
%struct.LmlCanvas = type {ptr, i32, i32, i32, i32, i32, i32, i32}
%struct.LmlPlyMesh = type {i32, i32, ptr, ptr, ptr, ptr}
@blue = private constant i32 2
@half = private constant i32 1
@empty = private constant i8 0
@ab = private constant [3 x i8] c"ab\00"

define internal void @count_span(i64 %lo, i64 %hi, i32 %worker, ptr captures(none) %ctx) nounwind {
entry:
  %n = sub i64 %hi, %lo
  %old = atomicrmw add ptr %ctx, i64 %n monotonic, align 8
  ret void
}

@label_range = private unnamed_addr constant [39 x i8] c"imgproc/half-open span and empty range\00"

@label_pixel = private unnamed_addr constant [62 x i8] c"img/RGBA, channel order, interpolation and transfer endpoints\00"

@label_stats = private unnamed_addr constant [69 x i8] c"imgproc/clone independence, zero vs nonzero MAE and channel averages\00"

@label_ops = private unnamed_addr constant [59 x i8] c"imgproc/crop, select, convert and Gaussian DC preservation\00"

@label_codec = private unnamed_addr constant [37 x i8] c"img/encoded signatures and ownership\00"
@label_hdr_low = private unnamed_addr constant [38 x i8] c"img/HDR normalized RGBE low exponents\00"

@label_exr = private unnamed_addr constant [55 x i8] c"exr/DWAB block size, transfer black and invalid blocks\00"

@label_dwa_bitexact = private unnamed_addr constant [49 x i8] c"exr/DWA LUT CRC32, IDCT8x8 zr=0..7 and Huffman15\00"

@dwa_idct_crc = private unnamed_addr constant [8 x i32] [
  i32 1999894210, i32 -1849482277, i32 -891978170, i32 97694608,
  i32 -1196060257, i32 791507982, i32 -172707947, i32 -179957585
], align 4

@dwa_huf_pkt = private unnamed_addr constant [40 x i8] c"\00\00\00\00\0F\00\00\00\0C\00\00\00\40\00\00\00\00\00\00\00\04\20\C4\14\61\C8\24\A2\CC\34\E3\CF\A0\00\00\00\81\83\80\00", align 1
@dwa_huf_exp = private unnamed_addr constant [10 x i16] [
  i16 0, i16 1, i16 14, i16 14, i16 14, i16 14, i16 5, i16 0, i16 0, i16 14
], align 2

@label_canvas = private unnamed_addr constant [52 x i8] c"gfx/clip reset, alpha endpoints and signed distance\00"

@label_files = private unnamed_addr constant [67 x i8] c"assets/error status vs boolean; empty paths cannot name user files\00"

declare i32 @lml_blend_pixel(i32, i32, float, float)
declare void @lml_canvas_init(ptr, ptr, i32, i32, i32)
declare void @lml_canvas_reset_clip(ptr)
declare void @lml_canvas_set_clip(ptr, i32, i32, i32, i32)
declare ptr @lml_alloc_zero(i64)
declare i32 @lml_crc32(ptr, i64, i32)
declare i32 @lml_exr_decompress_block(i32, ptr, i64, ptr, i64, ptr, i32, i32, i32)
declare void @lml_exr_dwa_idct8x8_inplace(ptr, i32)
declare i16 @lml_exr_dwa_to_linear(i16)
declare i32 @lml_exr_huffman_decompress_u16(ptr, i64, ptr, i64)
declare i32 @lml_exr_lines_per_block(i32)
declare i32 @lml_exr_piz_decompress(ptr, i64, ptr, i64, ptr, i32, i32, i32)
declare i32 @lml_exr_pxr24_decompress(ptr, i64, ptr, i64, ptr, i32, i32, i32)
declare void @lml_free(ptr)
declare i32 @lml_hdr_encode(ptr, ptr, ptr)
declare i32 @lml_slice_eq(ptr, i32, ptr, i32, i32)
declare float @lml_img_average(ptr, ptr)
declare float @lml_img_bilerp_channel(ptr, float, float, i32, i32)
declare { float, float, float } @lml_img_bilerp_rgb(ptr, float, float, i32)
declare i32 @lml_img_clone(ptr, ptr)
declare i32 @lml_img_convert_format(ptr, i32, i32, ptr)
declare i32 @lml_img_crop(ptr, i32, i32, i32, i32, ptr)
declare i32 @lml_img_diff_metric(ptr, ptr, i32, ptr, ptr)
declare void @lml_img_free(ptr)
declare i32 @lml_img_gaussian_filter(ptr, i32, float, ptr)
declare float @lml_img_get_channel(ptr, i32, i32, i32, i32)
declare void @lml_img_get_channels_rgb(ptr, i32, i32, i32, ptr)
declare <4 x float> @lml_img_get_channels_rgba(ptr, i32, i32, i32)
declare i32 @lml_img_init(ptr, i32, i32, i32, i32, i32)
declare i32 @lml_img_select_channels(ptr, ptr, i32, ptr)
declare void @lml_img_set_channel(ptr, i32, i32, i32, float)
declare float @lml_img_srgb_u8_to_linear(i8)
declare void @lml_imgproc_parallel_for(i64, i64, i64, ptr, ptr)
declare i32 @lml_nanovdb_read_file(ptr, ptr, ptr)
declare i32 @lml_nanovdb_read_file_status(ptr, ptr, ptr)
declare i64 @lml_nanovdb_string_hash(ptr)
declare i32 @lml_pfm_encode(ptr, ptr, ptr)
declare i32 @lml_ply_read_file(ptr, ptr)
declare i32 @lml_ply_write_file(ptr, ptr)
declare i32 @lml_png_encode(ptr, ptr, ptr)
declare i32 @lml_ptex_open(ptr, ptr)
declare float @lml_rounded_box_sdf(float, float, float)
declare void @lml_test_record(ptr, i32)

define dso_local void @test_image_contracts() nounwind {
entry:
  %averages = call i32 @check_average_paths()
  call void @lml_test_record(ptr @label_average_paths, i32 %averages)
  %range = call i1 @check_range()
  %rc_range = zext i1 %range to i32
  call void @lml_test_record(ptr @label_range, i32 %rc_range)
  %pixel = call i1 @check_pixel()
  %rc_pixel = zext i1 %pixel to i32
  call void @lml_test_record(ptr @label_pixel, i32 %rc_pixel)
  %stats = call i1 @check_stats()
  %rc_stats = zext i1 %stats to i32
  call void @lml_test_record(ptr @label_stats, i32 %rc_stats)
  %ops = call i1 @check_ops()
  %rc_ops = zext i1 %ops to i32
  call void @lml_test_record(ptr @label_ops, i32 %rc_ops)
  %codec = call i1 @check_codec()
  %rc_codec = zext i1 %codec to i32
  call void @lml_test_record(ptr @label_codec, i32 %rc_codec)
  %hdr_low = call i32 @check_hdr_low()
  call void @lml_test_record(ptr @label_hdr_low, i32 %hdr_low)
  %exr = call i1 @check_exr()
  %rc_exr = zext i1 %exr to i32
  call void @lml_test_record(ptr @label_exr, i32 %rc_exr)
  %dwa_be = call i1 @check_exr_dwa_bitexact()
  %rc_dwa_be = zext i1 %dwa_be to i32
  call void @lml_test_record(ptr @label_dwa_bitexact, i32 %rc_dwa_be)
  %canvas = call i1 @check_canvas()
  %rc_canvas = zext i1 %canvas to i32
  call void @lml_test_record(ptr @label_canvas, i32 %rc_canvas)
  %files = call i1 @check_files()
  %rc_files = zext i1 %files to i32
  call void @lml_test_record(ptr @label_files, i32 %rc_files)
  ret void
}

define internal i1 @check_range() nounwind {
entry:
  %sum = alloca i64, align 8
  store i64 0, ptr %sum, align 8
  call void @lml_imgproc_parallel_for(i64 2, i64 2, i64 1, ptr @count_span, ptr %sum)
  call void @lml_imgproc_parallel_for(i64 3, i64 12, i64 4, ptr @count_span, ptr %sum)
  %value = load atomic i64, ptr %sum monotonic, align 8
  %count = icmp eq i64 %value, 9
  ret i1 %count
}

define internal i1 @check_pixel() nounwind {
entry:
  %image = alloca %struct.LmlImage, align 8
  %rgb = alloca [3 x float], align 4
  %new = call i32 @lml_img_init(ptr %image, i32 2, i32 1, i32 3, i32 2, i32 0)
  %allocated = icmp eq i32 %new, 1
  br i1 %allocated, label %write, label %fail
fail:
  ret i1 false
write:
  ; Two RGB pixels, [0, .5, 1] and [1, .5, 0].
  call void @lml_img_set_channel(ptr %image, i32 0, i32 0, i32 0, float 0.0)
  call void @lml_img_set_channel(ptr %image, i32 0, i32 0, i32 1, float 0.5)
  call void @lml_img_set_channel(ptr %image, i32 0, i32 0, i32 2, float 1.0)
  call void @lml_img_set_channel(ptr %image, i32 1, i32 0, i32 0, float 1.0)
  call void @lml_img_set_channel(ptr %image, i32 1, i32 0, i32 1, float 0.5)
  call void @lml_img_set_channel(ptr %image, i32 1, i32 0, i32 2, float 0.0)
  %white = call float @lml_img_srgb_u8_to_linear(i8 -1)
  %max = fcmp oeq float %white, 1.0
  call void @lml_img_get_channels_rgb(ptr %image, i32 1, i32 0, i32 1, ptr %rgb)
  %r = load float, ptr %rgb, align 4
  %red = fcmp oeq float %r, 1.0
  %p = call <4 x float> @lml_img_get_channels_rgba(ptr %image, i32 0, i32 0, i32 1)
  %b = extractelement <4 x float> %p, i32 2
  %blue = fcmp oeq float %b, 1.0
  %single = call float @lml_img_bilerp_channel(ptr %image, float 0.5, float 0.5, i32 0, i32 1)
  %half = fcmp oeq float %single, 0.5
  %three = call {float, float, float} @lml_img_bilerp_rgb(ptr %image, float 0.5, float 0.5, i32 1)
  %third = extractvalue {float, float, float} %three, 2
  %mid = fcmp oeq float %third, 0.5
  call void @lml_img_free(ptr %image)
  %pass1 = and i1 %max, %red
  %pass2 = and i1 %pass1, %blue
  %pass3 = and i1 %pass2, %half
  %pass4 = and i1 %pass3, %mid
  ret i1 %pass4
}

define internal i1 @check_stats() nounwind {
entry:
  %image = alloca %struct.LmlImage, align 8
  %rgb = alloca [3 x float], align 4
  %val = alloca float, align 4
  %copy = alloca %struct.LmlImage, align 8
  %new = call i32 @lml_img_init(ptr %image, i32 2, i32 1, i32 3, i32 2, i32 0)
  %allocated = icmp eq i32 %new, 1
  br i1 %allocated, label %write, label %fail
fail:
  ret i1 false
write:
  ; Two RGB pixels, [0, .5, 1] and [1, .5, 0].
  call void @lml_img_set_channel(ptr %image, i32 0, i32 0, i32 0, float 0.0)
  call void @lml_img_set_channel(ptr %image, i32 0, i32 0, i32 1, float 0.5)
  call void @lml_img_set_channel(ptr %image, i32 0, i32 0, i32 2, float 1.0)
  call void @lml_img_set_channel(ptr %image, i32 1, i32 0, i32 0, float 1.0)
  call void @lml_img_set_channel(ptr %image, i32 1, i32 0, i32 1, float 0.5)
  call void @lml_img_set_channel(ptr %image, i32 1, i32 0, i32 2, float 0.0)
  %m = call float @lml_img_average(ptr %image, ptr %rgb)
  %avg = fcmp oeq float %m, 0.5
  %red = load float, ptr %rgb, align 4
  %channel = fcmp oeq float %red, 0.5
  %clone = call i32 @lml_img_clone(ptr %image, ptr %copy)
  %a = call i32 @lml_img_diff_metric(ptr %copy, ptr %image, i32 0, ptr null, ptr %val)
  %same = load float, ptr %val, align 4
  %zero = fcmp oeq float %same, 0.0
  call void @lml_img_set_channel(ptr %copy, i32 0, i32 0, i32 0, float 0.75)
  %b = call i32 @lml_img_diff_metric(ptr %copy, ptr %image, i32 0, ptr null, ptr %val)
  %mae = load float, ptr %val, align 4
  %nonzero = fcmp oeq float %mae, 0.125
  %both = and i32 %a, %b
  %all = and i32 %both, %clone
  %ok = icmp eq i32 %all, 1
  call void @lml_img_free(ptr %copy)
  call void @lml_img_free(ptr %image)
  %pass1 = and i1 %ok, %avg
  %pass2 = and i1 %pass1, %channel
  %pass3 = and i1 %pass2, %zero
  %pass4 = and i1 %pass3, %nonzero
  ret i1 %pass4
}

@alpha_ch = private constant [1 x i32] [i32 3], align 4

define internal i1 @check_ops() nounwind {
entry:
  %image = alloca %struct.LmlImage, align 8
  %copy = alloca %struct.LmlImage, align 8
  %srgb_src = alloca %struct.LmlImage, align 8
  %new = call i32 @lml_img_init(ptr %image, i32 2, i32 1, i32 3, i32 2, i32 0)
  %allocated = icmp eq i32 %new, 1
  br i1 %allocated, label %write, label %fail
fail:
  ret i1 false
write:
  ; Two RGB pixels, [0, .5, 1] and [1, .5, 0].
  call void @lml_img_set_channel(ptr %image, i32 0, i32 0, i32 0, float 0.0)
  call void @lml_img_set_channel(ptr %image, i32 0, i32 0, i32 1, float 0.5)
  call void @lml_img_set_channel(ptr %image, i32 0, i32 0, i32 2, float 1.0)
  call void @lml_img_set_channel(ptr %image, i32 1, i32 0, i32 0, float 1.0)
  call void @lml_img_set_channel(ptr %image, i32 1, i32 0, i32 1, float 0.5)
  call void @lml_img_set_channel(ptr %image, i32 1, i32 0, i32 2, float 0.0)
  %rc_crop = call i32 @lml_img_crop(ptr %image, i32 1, i32 0, i32 2, i32 1, ptr %copy)
  %ok_crop = icmp eq i32 %rc_crop, 1
  %v_crop = call float @lml_img_get_channel(ptr %copy, i32 0, i32 0, i32 0, i32 1)
  %crop = fcmp oeq float %v_crop, 1.0
  call void @lml_img_free(ptr %copy)
  %rc_select_channels = call i32 @lml_img_select_channels(ptr %image, ptr @blue, i32 1, ptr %copy)
  %ok_select_channels = icmp eq i32 %rc_select_channels, 1
  %v_select_channels = call float @lml_img_get_channel(ptr %copy, i32 0, i32 0, i32 0, i32 1)
  %select_channels = fcmp oeq float %v_select_channels, 1.0
  call void @lml_img_free(ptr %copy)
  ; Verify raw sample copy on U8 sRGB RGBA selecting alpha (byte 128 must stay 128, not gamma-encoded).
  %srgb_ok = call i32 @lml_img_init(ptr %srgb_src, i32 1, i32 1, i32 4, i32 0, i32 1)
  %srgb_p6 = getelementptr %struct.LmlImage, ptr %srgb_src, i64 0, i32 6
  %srgb_pix = load ptr, ptr %srgb_p6, align 8
  %srgb_a = getelementptr i8, ptr %srgb_pix, i64 3
  store i8 -128, ptr %srgb_a, align 1
  %rc_sel_u8 = call i32 @lml_img_select_channels(ptr %srgb_src, ptr @alpha_ch, i32 1, ptr %copy)
  %copy_p6 = getelementptr %struct.LmlImage, ptr %copy, i64 0, i32 6
  %copy_pix = load ptr, ptr %copy_p6, align 8
  %raw_b = load i8, ptr %copy_pix, align 1
  call void @lml_img_free(ptr %copy)
  call void @lml_img_free(ptr %srgb_src)
  %raw_ok0 = icmp eq i32 %srgb_ok, 1
  %raw_ok1 = icmp eq i32 %rc_sel_u8, 1
  %raw_ok2 = icmp eq i8 %raw_b, -128
  %raw_ok01 = and i1 %raw_ok0, %raw_ok1
  %raw_ok = and i1 %raw_ok01, %raw_ok2
  %select_all = and i1 %select_channels, %raw_ok
  %rc_convert_format = call i32 @lml_img_convert_format(ptr %image, i32 1, i32 0, ptr %copy)
  %ok_convert_format = icmp eq i32 %rc_convert_format, 1
  %v_convert_format = call float @lml_img_get_channel(ptr %copy, i32 1, i32 0, i32 1, i32 1)
  %convert_format = fcmp oeq float %v_convert_format, 0.5
  call void @lml_img_free(ptr %copy)
  %rc_gaussian_filter = call i32 @lml_img_gaussian_filter(ptr %image, i32 2, float 1.0, ptr %copy)
  %ok_gaussian_filter = icmp eq i32 %rc_gaussian_filter, 1
  %v_gaussian_filter = call float @lml_img_get_channel(ptr %copy, i32 0, i32 0, i32 1, i32 1)
  %gaussian_filter = fcmp oeq float %v_gaussian_filter, 0.5
  call void @lml_img_free(ptr %copy)
  call void @lml_img_free(ptr %image)
  %pass1 = and i1 %ok_crop, %crop
  %pass2 = and i1 %pass1, %ok_select_channels
  %pass3 = and i1 %pass2, %select_all
  %pass4 = and i1 %pass3, %ok_convert_format
  %pass5 = and i1 %pass4, %convert_format
  %pass6 = and i1 %pass5, %ok_gaussian_filter
  %pass7 = and i1 %pass6, %gaussian_filter
  ret i1 %pass7
}

; Each nonzero RGBE channel represents mantissa * 2^(E-136). Check the
; underflow boundary, the two sides of the scale transition and 2^-106.
@hdr_low_pixels = private constant [15 x float] [
  float f0x001FFFFF, float 0.0, float 0.0,
  float f0x00200000, float f0x00004000, float f0x00100000,
  float f0x037F0000, float 0.0, float f0x00200000,
  float 0.0, float f0x03800000, float f0x00400000,
  float f0x07000000, float f0x07800000, float f0x0A800000
], align 4
@hdr_low_img = private constant %struct.LmlImage {
  i32 5, i32 1, i32 3, i32 2, i32 0, i32 0, ptr @hdr_low_pixels, i64 60
}
@hdr_low_bytes = private constant [20 x i8] c"\00\00\00\00\80\01\40\01\FF\00\01\08\00\80\01\09\01\02\80\17"

define internal i32 @check_hdr_low() nounwind {
entry:
  %data = alloca ptr, align 8
  %len = alloca i64, align 8
  %rc = call i32 @lml_hdr_encode(ptr @hdr_low_img, ptr %data, ptr %len)
  %ok = icmp eq i32 %rc, 1
  br i1 %ok, label %check, label %fail
check:
  %buf = load ptr, ptr %data, align 8
  %n = load i64, ptr %len, align 8
  %fits = icmp sge i64 %n, 20
  br i1 %fits, label %compare, label %cleanup
compare:
  %offset = sub i64 %n, 20
  %raster = getelementptr i8, ptr %buf, i64 %offset
  %same = call i32 @lml_slice_eq(ptr %raster, i32 20, ptr @hdr_low_bytes, i32 20, i32 0)
  br label %cleanup
cleanup:
  %result = phi i32 [ 0, %check ], [ %same, %compare ]
  call void @lml_free(ptr %buf)
  ret i32 %result
fail:
  ret i32 0
}

define internal i1 @check_codec() nounwind {
entry:
  %bytes = alloca ptr, align 8
  %length = alloca i64, align 8
  %image = alloca %struct.LmlImage, align 8
  %new = call i32 @lml_img_init(ptr %image, i32 2, i32 1, i32 3, i32 2, i32 0)
  %allocated = icmp eq i32 %new, 1
  br i1 %allocated, label %write, label %fail
fail:
  ret i1 false
write:
  ; Two RGB pixels, [0, .5, 1] and [1, .5, 0].
  call void @lml_img_set_channel(ptr %image, i32 0, i32 0, i32 0, float 0.0)
  call void @lml_img_set_channel(ptr %image, i32 0, i32 0, i32 1, float 0.5)
  call void @lml_img_set_channel(ptr %image, i32 0, i32 0, i32 2, float 1.0)
  call void @lml_img_set_channel(ptr %image, i32 1, i32 0, i32 0, float 1.0)
  call void @lml_img_set_channel(ptr %image, i32 1, i32 0, i32 1, float 0.5)
  call void @lml_img_set_channel(ptr %image, i32 1, i32 0, i32 2, float 0.0)
  %rc_png = call i32 @lml_png_encode(ptr %image, ptr %bytes, ptr %length)
  %ok_png = icmp eq i32 %rc_png, 1
  br i1 %ok_png, label %read_png, label %cleanup
read_png:
  %buffer_png = load ptr, ptr %bytes, align 8
  %tag_png = load i8, ptr %buffer_png, align 1
  %png = icmp eq i8 %tag_png, 137
  call void @lml_free(ptr %buffer_png)
  %rc_pfm = call i32 @lml_pfm_encode(ptr %image, ptr %bytes, ptr %length)
  %ok_pfm = icmp eq i32 %rc_pfm, 1
  br i1 %ok_pfm, label %read_pfm, label %cleanup
read_pfm:
  %buffer_pfm = load ptr, ptr %bytes, align 8
  %tag_pfm = load i8, ptr %buffer_pfm, align 1
  %pfm = icmp eq i8 %tag_pfm, 80
  call void @lml_free(ptr %buffer_pfm)
  %rc_hdr = call i32 @lml_hdr_encode(ptr %image, ptr %bytes, ptr %length)
  %ok_hdr = icmp eq i32 %rc_hdr, 1
  br i1 %ok_hdr, label %read_hdr, label %cleanup
read_hdr:
  %buffer_hdr = load ptr, ptr %bytes, align 8
  %tag_hdr = load i8, ptr %buffer_hdr, align 1
  %hdr = icmp eq i8 %tag_hdr, 35
  call void @lml_free(ptr %buffer_hdr)
  call void @lml_img_free(ptr %image)
  %pass1 = and i1 %png, %pfm
  %pass2 = and i1 %pass1, %hdr
  ret i1 %pass2
cleanup:
  call void @lml_img_free(ptr %image)
  ret i1 false
}

define internal i1 @check_exr() nounwind {
entry:
  %dst = alloca i16, align 2
  %scan = call i32 @lml_exr_lines_per_block(i32 9)
  %dwab = icmp eq i32 %scan, 256
  %linear = call i16 @lml_exr_dwa_to_linear(i16 0)
  %black = icmp eq i16 %linear, 0
  %piz = call i32 @lml_exr_piz_decompress(ptr @empty, i64 1, ptr %dst, i64 2, ptr @half, i32 1, i32 1, i32 1)
  %pxr = call i32 @lml_exr_pxr24_decompress(ptr @empty, i64 1, ptr %dst, i64 2, ptr @half, i32 1, i32 1, i32 1)
  %missing = call i32 @lml_exr_decompress_block(i32 4, ptr @empty, i64 1, ptr %dst, i64 2, ptr null, i32 1, i32 1, i32 1)
  %short = or i32 %piz, %pxr
  %all = or i32 %short, %missing
  %rejected = icmp eq i32 %all, 0
  %pass1 = and i1 %dwab, %black
  %pass2 = and i1 %pass1, %rejected
  ret i1 %pass2
}

define internal i1 @check_canvas() nounwind {
entry:
  %canvas = alloca %struct.LmlCanvas, align 8
  %surface = alloca [6 x i32], align 4
  call void @lml_canvas_init(ptr %canvas, ptr %surface, i32 3, i32 2, i32 3)
  call void @lml_canvas_set_clip(ptr %canvas, i32 0, i32 0, i32 1, i32 1)
  call void @lml_canvas_reset_clip(ptr %canvas)
  %right = getelementptr %struct.LmlCanvas, ptr %canvas, i32 0, i32 6
  %w = load i32, ptr %right, align 4
  %clip = icmp eq i32 %w, 3
  %a = call i32 @lml_blend_pixel(i32 7, i32 0, float 0.0, float 1.0)
  %b = call i32 @lml_blend_pixel(i32 7, i32 0, float 1.0, float 1.0)
  %none = icmp eq i32 %a, 7
  %full = icmp eq i32 %b, -16777216
  %d = call float @lml_rounded_box_sdf(float 3.0, float 4.0, float 4.0)
  %corner = fcmp oeq float %d, 1.0
  %pass1 = and i1 %clip, %none
  %pass2 = and i1 %pass1, %full
  %pass3 = and i1 %pass2, %corner
  ret i1 %pass3
}

define internal i1 @check_files() nounwind {
entry:
  %grid = alloca [14 x i64], align 8
  %ptex = alloca [112 x i8], align 8
  %mesh = alloca %struct.LmlPlyMesh, align 8
  %a = call i32 @lml_nanovdb_read_file_status(ptr @empty, ptr null, ptr %grid)
  %b = call i32 @lml_nanovdb_read_file(ptr @empty, ptr null, ptr %grid)
  %status = icmp eq i32 %a, -1
  %hash = call i64 @lml_nanovdb_string_hash(ptr @ab)
  %known = icmp eq i64 %hash, 6597
  %c = call i32 @lml_ptex_open(ptr @empty, ptr %ptex)
  %r = call i32 @lml_ply_read_file(ptr @empty, ptr %mesh)
  store %struct.LmlPlyMesh zeroinitializer, ptr %mesh, align 8
  %w = call i32 @lml_ply_write_file(ptr @empty, ptr %mesh)
  %bc = or i32 %b, %c
  %rw = or i32 %r, %w
  %any = or i32 %bc, %rw
  %failed = icmp eq i32 %any, 0
  %pass1 = and i1 %status, %known
  %pass2 = and i1 %pass1, %failed
  ret i1 %pass2
}

define internal i1 @check_exr_dwa_bitexact() nounwind {
entry:
  %blk = alloca [64 x float], align 32
  %blk0 = alloca [64 x float], align 32
  %huf_out = alloca [10 x i16], align 2
  ; 1. Full 65536-entry DwaToLinear LUT CRC32 == 0xFEF3FF96 (-17563754)
  %lut = call ptr @lml_alloc_zero(i64 131072)
  %lut_ok = icmp ne ptr %lut, null
  br i1 %lut_ok, label %lut_loop, label %ret_fail
lut_loop:
  %li = phi i64 [ 0, %entry ], [ %li1, %lut_loop ]
  %h = trunc i64 %li to i16
  %lv = call i16 @lml_exr_dwa_to_linear(i16 %h)
  %lp = getelementptr i16, ptr %lut, i64 %li
  store i16 %lv, ptr %lp, align 2
  %li1 = add i64 %li, 1
  %lmore = icmp ult i64 %li1, 65536
  br i1 %lmore, label %lut_loop, label %lut_chk
lut_chk:
  %lcrc = call i32 @lml_crc32(ptr %lut, i64 131072, i32 0)
  call void @lml_free(ptr %lut)
  %ok_lut = icmp eq i32 %lcrc, -17563754
  br label %zr_loop
zr_loop:
  %zr = phi i32 [ 0, %lut_chk ], [ %zr1, %zr_next ]
  %ok_idct = phi i1 [ true, %lut_chk ], [ %ok_idct1, %zr_next ]
  %nz = sub i32 8, %zr
  br label %fill_loop
fill_loop:
  %idx = phi i32 [ 0, %zr_loop ], [ %idx1, %fill_loop ]
  %r = sdiv i32 %idx, 8
  %c = srem i32 %idx, 8
  %r7 = mul i32 %r, 7
  %c11 = mul i32 %c, 11
  %rc = add i32 %r7, %c11
  %rc3 = add i32 %rc, 3
  %mod17 = srem i32 %rc3, 17
  %sh = sub i32 %mod17, 8
  %shf = sitofp i32 %sh to float
  %val0 = fmul float %shf, 0.25
  %in_nz = icmp slt i32 %r, %nz
  %val = select i1 %in_nz, float %val0, float 0.0
  %idx64 = zext i32 %idx to i64
  %bp = getelementptr [64 x float], ptr %blk, i64 0, i64 %idx64
  %b0p = getelementptr [64 x float], ptr %blk0, i64 0, i64 %idx64
  store float %val, ptr %bp, align 4
  store float %val, ptr %b0p, align 4
  %idx1 = add i32 %idx, 1
  %fmore = icmp ult i32 %idx1, 64
  br i1 %fmore, label %fill_loop, label %run_idct
run_idct:
  call void @lml_exr_dwa_idct8x8_inplace(ptr %blk, i32 %zr)
  call void @lml_exr_dwa_idct8x8_inplace(ptr %blk0, i32 0)
  %crc_zr = call i32 @lml_crc32(ptr %blk, i64 256, i32 0)
  %crc_0 = call i32 @lml_crc32(ptr %blk0, i64 256, i32 0)
  %zr64 = zext i32 %zr to i64
  %ep = getelementptr [8 x i32], ptr @dwa_idct_crc, i64 0, i64 %zr64
  %exp_c = load i32, ptr %ep, align 4
  %m0 = icmp eq i32 %crc_zr, %exp_c
  %m1 = icmp eq i32 %crc_zr, %crc_0
  %m01 = and i1 %m0, %m1
  %ok_idct1 = and i1 %ok_idct, %m01
  br label %zr_next
zr_next:
  %zr1 = add i32 %zr, 1
  %zmore = icmp ult i32 %zr1, 8
  br i1 %zmore, label %zr_loop, label %huf_chk
huf_chk:
  %hrc = call i32 @lml_exr_huffman_decompress_u16(ptr @dwa_huf_pkt, i64 40, ptr %huf_out, i64 10)
  %hbad = call i32 @lml_exr_huffman_decompress_u16(ptr @dwa_huf_pkt, i64 39, ptr %huf_out, i64 10)
  %ok_h0 = icmp eq i32 %hrc, 1
  %ok_h1 = icmp eq i32 %hbad, 0
  %ok_hh = and i1 %ok_h0, %ok_h1
  br label %huf_loop
huf_loop:
  %hi = phi i64 [ 0, %huf_chk ], [ %hi1, %huf_loop ]
  %ok_hv = phi i1 [ %ok_hh, %huf_chk ], [ %ok_hv1, %huf_loop ]
  %hp0 = getelementptr [10 x i16], ptr %huf_out, i64 0, i64 %hi
  %hp1 = getelementptr [10 x i16], ptr @dwa_huf_exp, i64 0, i64 %hi
  %hv0 = load i16, ptr %hp0, align 2
  %hv1 = load i16, ptr %hp1, align 2
  %heq = icmp eq i16 %hv0, %hv1
  %ok_hv1 = and i1 %ok_hv, %heq
  %hi1 = add i64 %hi, 1
  %hmore = icmp ult i64 %hi1, 10
  br i1 %hmore, label %huf_loop, label %done
done:
  %p0 = and i1 %ok_lut, %ok_idct1
  %p1 = and i1 %p0, %ok_hv1
  ret i1 %p1
ret_fail:
  ret i1 false
}

@label_average_paths = private unnamed_addr constant [59 x i8] c"imgproc/FP32 RGB accumulation and external 65-channel mean\00"
@avg_rgb_data = private constant [12 x float] [
  float 16777216.0, float 2.0, float 0.0, float 1.0, float 0.0, float 1.0,
  float -16777216.0, float 0.0, float 2.0, float 0.0, float 0.0, float 0.0]
@avg_rgb = private constant %struct.LmlImage { i32 2, i32 2, i32 3, i32 2, i32 0, i32 0, ptr @avg_rgb_data, i64 48 }

define internal i32 @check_average_paths() nounwind {
entry:
  %out = alloca [65 x float], align 4
  %data = alloca [130 x float], align 4
  %wide = alloca %struct.LmlImage, align 8
  ; 2^24 + 1 - 2^24 must not lose the middle sample to a float accumulator.
  %mean = call float @lml_img_average(ptr @avg_rgb, ptr %out)
  %mean_ok = fcmp oeq float %mean, 0.5
  %gp = getelementptr float, ptr %out, i64 1
  %bp = getelementptr float, ptr %out, i64 2
  %r = load float, ptr %out
  %g = load float, ptr %gp
  %b = load float, ptr %bp
  %r_ok = fcmp oeq float %r, 0.25
  %g_ok = fcmp oeq float %g, 0.5
  %b_ok = fcmp oeq float %b, 0.75
  %rg = and i1 %r_ok, %g_ok
  %rgb = and i1 %rg, %b_ok
  %fast = and i1 %rgb, %mean_ok
  ; A separate last channel straddles the upper edge of the scratch window.
  store [130 x float] zeroinitializer, ptr %data, align 4
  store float 4.0, ptr %data
  %last = getelementptr float, ptr %data, i64 129
  store float 256.0, ptr %last
  %desc = insertvalue %struct.LmlImage { i32 2, i32 1, i32 65, i32 2, i32 0, i32 0, ptr null, i64 520 }, ptr %data, 6
  store %struct.LmlImage %desc, ptr %wide
  %lp = getelementptr float, ptr %out, i64 64
  store float -1.0, ptr %lp
  %avg = call float @lml_img_average(ptr %wide, ptr %out)
  %scalar = call float @lml_img_average(ptr %wide, ptr null)
  %avg_ok = fcmp oeq float %avg, 2.0
  %same = fcmp oeq float %avg, %scalar
  %first_c = load float, ptr %out
  %last_c = load float, ptr %lp
  %first_ok = fcmp oeq float %first_c, 2.0
  %last_ok = fcmp oeq float %last_c, 128.0
  %ends = and i1 %first_ok, %last_ok
  %both = and i1 %avg_ok, %same
  %general = and i1 %ends, %both
  %ok = and i1 %fast, %general
  %rc = zext i1 %ok to i32
  ret i32 %rc
}

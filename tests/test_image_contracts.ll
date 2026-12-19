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

@label_exr = private unnamed_addr constant [55 x i8] c"exr/DWAB block size, transfer black and invalid blocks\00"

@label_canvas = private unnamed_addr constant [52 x i8] c"gfx/clip reset, alpha endpoints and signed distance\00"

@label_files = private unnamed_addr constant [67 x i8] c"assets/error status vs boolean; empty paths cannot name user files\00"

declare i32 @lml_blend_pixel(i32, i32, float, float)
declare void @lml_canvas_init(ptr, ptr, i32, i32, i32)
declare void @lml_canvas_reset_clip(ptr)
declare void @lml_canvas_set_clip(ptr, i32, i32, i32, i32)
declare i32 @lml_exr_decompress_block(i32, ptr, i64, ptr, i64, ptr, i32, i32, i32)
declare i16 @lml_exr_dwa_to_linear(i16)
declare i32 @lml_exr_lines_per_block(i32)
declare i32 @lml_exr_piz_decompress(ptr, i64, ptr, i64, ptr, i32, i32, i32)
declare i32 @lml_exr_pxr24_decompress(ptr, i64, ptr, i64, ptr, i32, i32, i32)
declare void @lml_free(ptr)
declare i32 @lml_hdr_encode(ptr, ptr, ptr)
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
  %exr = call i1 @check_exr()
  %rc_exr = zext i1 %exr to i32
  call void @lml_test_record(ptr @label_exr, i32 %rc_exr)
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

define internal i1 @check_ops() nounwind {
entry:
  %image = alloca %struct.LmlImage, align 8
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
  %pass3 = and i1 %pass2, %select_channels
  %pass4 = and i1 %pass3, %ok_convert_format
  %pass5 = and i1 %pass4, %convert_format
  %pass6 = and i1 %pass5, %ok_gaussian_filter
  %pass7 = and i1 %pass6, %gaussian_filter
  ret i1 %pass7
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

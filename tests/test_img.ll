; tests/test_img.ll -- Portable Zero-CRT unit & regression tests for lml-ext/img
; Covers PNG, QOI, PFM, Radiance HDR, EXR, MIPMap and FLIP.

%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }
%struct.LmlMIPMap = type { i32, i32, i32, float, ptr }

declare void @lml_test_record(ptr, i32)
declare void @lml_free(ptr)
declare i32 @lml_img_init(ptr, i32, i32, i32, i32, i32)
declare void @lml_img_free(ptr)
declare i32 @lml_img_remap_coords(i32, i32, i32, i32, i32, ptr, ptr)
declare float @lml_img_get_channel(ptr, i32, i32, i32, i32)
declare void @lml_img_set_channel(ptr, i32, i32, i32, float)
declare i32 @lml_img_decode(ptr, i64, ptr)
declare i32 @lml_img_decode_with_flags(ptr, i64, ptr, i32)
declare i32 @lml_img_encode(ptr, i32, ptr, ptr)
declare i32 @lml_png_decode(ptr, i64, ptr)
declare i32 @lml_png_decode_with_flags(ptr, i64, ptr, i32)
declare i32 @lml_crc32(ptr, i64, i32)
declare i32 @lml_qoi_decode(ptr, i64, ptr)
declare i32 @lml_pfm_decode(ptr, i64, ptr)
declare i32 @lml_hdr_decode(ptr, i64, ptr)
declare i32 @lml_mipmap_init(ptr, ptr, i32, i32, float)
declare void @lml_mipmap_free(ptr)
declare { float, float, float } @lml_mipmap_lookup_rgb(ptr, float, float, float, float, float, float)
declare float @lml_mipmap_lookup_scalar(ptr, float, float, float, float, float, float)
declare float @lml_srgb_to_linear(float)
declare float @llvm.fabs.f32(float)
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1)

@t_img_png = private unnamed_addr constant [21 x i8] c"img/png_roundtrip_ok\00", align 1
@t_img_qoi = private unnamed_addr constant [21 x i8] c"img/qoi_roundtrip_ok\00", align 1
@t_img_pfm_hdr = private unnamed_addr constant [25 x i8] c"img/pfm_hdr_roundtrip_ok\00", align 1
@t_img_guard = private unnamed_addr constant [23 x i8] c"img/invalid_and_bounds\00", align 1
@t_png_force_lin = private unnamed_addr constant [21 x i8] c"img/png_force_linear\00", align 1
@t_png_ga_enc = private unnamed_addr constant [18 x i8] c"img/png_ga_encode\00", align 1
@t_exr_dwa_tiles = private unnamed_addr constant [28 x i8] c"img/exr_dwa_nonraw_and_tile\00", align 1
declare i32 @lml_exr_decompress_block(i32, ptr, i64, ptr, i64, ptr, i32, i32, i32)
@s_ch_y = private unnamed_addr constant [2 x i8] c"Y\00", align 1
@c_exr_tiled_decy = private constant [433 x i8] c"\76\2F\31\01\02\02\00\00\63\68\61\6E\6E\65\6C\73\00\63\68\6C\69\73\74\00\13\00\00\00\59\00\02\00\00\00\00\00\00\00\01\00\00\00\01\00\00\00\00\63\6F\6D\70\72\65\73\73\69\6F\6E\00\63\6F\6D\70\72\65\73\73\69\6F\6E\00\01\00\00\00\00\64\61\74\61\57\69\6E\64\6F\77\00\62\6F\78\32\69\00\10\00\00\00\00\00\00\00\00\00\00\00\01\00\00\00\01\00\00\00\64\69\73\70\6C\61\79\57\69\6E\64\6F\77\00\62\6F\78\32\69\00\10\00\00\00\00\00\00\00\00\00\00\00\01\00\00\00\01\00\00\00\6C\69\6E\65\4F\72\64\65\72\00\6C\69\6E\65\4F\72\64\65\72\00\01\00\00\00\01\70\69\78\65\6C\41\73\70\65\63\74\52\61\74\69\6F\00\66\6C\6F\61\74\00\04\00\00\00\00\00\80\3F\73\63\72\65\65\6E\57\69\6E\64\6F\77\43\65\6E\74\65\72\00\76\32\66\00\08\00\00\00\00\00\00\00\00\00\00\00\73\63\72\65\65\6E\57\69\6E\64\6F\77\57\69\64\74\68\00\66\6C\6F\61\74\00\04\00\00\00\00\00\80\3F\74\69\6C\65\73\00\74\69\6C\65\64\65\73\63\00\09\00\00\00\01\00\00\00\01\00\00\00\00\00\51\01\00\00\00\00\00\00\69\01\00\00\00\00\00\00\81\01\00\00\00\00\00\00\99\01\00\00\00\00\00\00\00\00\00\00\01\00\00\00\00\00\00\00\00\00\00\00\04\00\00\00\00\00\40\40\01\00\00\00\01\00\00\00\00\00\00\00\00\00\00\00\04\00\00\00\00\00\80\40\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\04\00\00\00\00\00\80\3F\01\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\04\00\00\00\00\00\00\40", align 1
@c_exr_tiled_rndy = private constant [433 x i8] c"\76\2F\31\01\02\02\00\00\63\68\61\6E\6E\65\6C\73\00\63\68\6C\69\73\74\00\13\00\00\00\59\00\02\00\00\00\00\00\00\00\01\00\00\00\01\00\00\00\00\63\6F\6D\70\72\65\73\73\69\6F\6E\00\63\6F\6D\70\72\65\73\73\69\6F\6E\00\01\00\00\00\00\64\61\74\61\57\69\6E\64\6F\77\00\62\6F\78\32\69\00\10\00\00\00\00\00\00\00\00\00\00\00\01\00\00\00\01\00\00\00\64\69\73\70\6C\61\79\57\69\6E\64\6F\77\00\62\6F\78\32\69\00\10\00\00\00\00\00\00\00\00\00\00\00\01\00\00\00\01\00\00\00\6C\69\6E\65\4F\72\64\65\72\00\6C\69\6E\65\4F\72\64\65\72\00\01\00\00\00\02\70\69\78\65\6C\41\73\70\65\63\74\52\61\74\69\6F\00\66\6C\6F\61\74\00\04\00\00\00\00\00\80\3F\73\63\72\65\65\6E\57\69\6E\64\6F\77\43\65\6E\74\65\72\00\76\32\66\00\08\00\00\00\00\00\00\00\00\00\00\00\73\63\72\65\65\6E\57\69\6E\64\6F\77\57\69\64\74\68\00\66\6C\6F\61\74\00\04\00\00\00\00\00\80\3F\74\69\6C\65\73\00\74\69\6C\65\64\65\73\63\00\09\00\00\00\01\00\00\00\01\00\00\00\00\00\51\01\00\00\00\00\00\00\69\01\00\00\00\00\00\00\81\01\00\00\00\00\00\00\99\01\00\00\00\00\00\00\01\00\00\00\01\00\00\00\00\00\00\00\00\00\00\00\04\00\00\00\00\00\80\40\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\04\00\00\00\00\00\80\3F\01\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\04\00\00\00\00\00\00\40\00\00\00\00\01\00\00\00\00\00\00\00\00\00\00\00\04\00\00\00\00\00\40\40", align 1
@c_exr_tiled_dup = private constant [433 x i8] c"\76\2F\31\01\02\02\00\00\63\68\61\6E\6E\65\6C\73\00\63\68\6C\69\73\74\00\13\00\00\00\59\00\02\00\00\00\00\00\00\00\01\00\00\00\01\00\00\00\00\63\6F\6D\70\72\65\73\73\69\6F\6E\00\63\6F\6D\70\72\65\73\73\69\6F\6E\00\01\00\00\00\00\64\61\74\61\57\69\6E\64\6F\77\00\62\6F\78\32\69\00\10\00\00\00\00\00\00\00\00\00\00\00\01\00\00\00\01\00\00\00\64\69\73\70\6C\61\79\57\69\6E\64\6F\77\00\62\6F\78\32\69\00\10\00\00\00\00\00\00\00\00\00\00\00\01\00\00\00\01\00\00\00\6C\69\6E\65\4F\72\64\65\72\00\6C\69\6E\65\4F\72\64\65\72\00\01\00\00\00\02\70\69\78\65\6C\41\73\70\65\63\74\52\61\74\69\6F\00\66\6C\6F\61\74\00\04\00\00\00\00\00\80\3F\73\63\72\65\65\6E\57\69\6E\64\6F\77\43\65\6E\74\65\72\00\76\32\66\00\08\00\00\00\00\00\00\00\00\00\00\00\73\63\72\65\65\6E\57\69\6E\64\6F\77\57\69\64\74\68\00\66\6C\6F\61\74\00\04\00\00\00\00\00\80\3F\74\69\6C\65\73\00\74\69\6C\65\64\65\73\63\00\09\00\00\00\01\00\00\00\01\00\00\00\00\00\51\01\00\00\00\00\00\00\69\01\00\00\00\00\00\00\81\01\00\00\00\00\00\00\99\01\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\04\00\00\00\00\00\80\3F\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\04\00\00\00\00\00\80\3F\01\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\04\00\00\00\00\00\00\40\00\00\00\00\01\00\00\00\00\00\00\00\00\00\00\00\04\00\00\00\00\00\40\40", align 1
@c_exr_tiled_rndy_mip = private constant [465 x i8] c"\76\2F\31\01\02\02\00\00\63\68\61\6E\6E\65\6C\73\00\63\68\6C\69\73\74\00\13\00\00\00\59\00\02\00\00\00\00\00\00\00\01\00\00\00\01\00\00\00\00\63\6F\6D\70\72\65\73\73\69\6F\6E\00\63\6F\6D\70\72\65\73\73\69\6F\6E\00\01\00\00\00\00\64\61\74\61\57\69\6E\64\6F\77\00\62\6F\78\32\69\00\10\00\00\00\00\00\00\00\00\00\00\00\01\00\00\00\01\00\00\00\64\69\73\70\6C\61\79\57\69\6E\64\6F\77\00\62\6F\78\32\69\00\10\00\00\00\00\00\00\00\00\00\00\00\01\00\00\00\01\00\00\00\6C\69\6E\65\4F\72\64\65\72\00\6C\69\6E\65\4F\72\64\65\72\00\01\00\00\00\02\70\69\78\65\6C\41\73\70\65\63\74\52\61\74\69\6F\00\66\6C\6F\61\74\00\04\00\00\00\00\00\80\3F\73\63\72\65\65\6E\57\69\6E\64\6F\77\43\65\6E\74\65\72\00\76\32\66\00\08\00\00\00\00\00\00\00\00\00\00\00\73\63\72\65\65\6E\57\69\6E\64\6F\77\57\69\64\74\68\00\66\6C\6F\61\74\00\04\00\00\00\00\00\80\3F\74\69\6C\65\73\00\74\69\6C\65\64\65\73\63\00\09\00\00\00\01\00\00\00\01\00\00\00\01\00\59\01\00\00\00\00\00\00\71\01\00\00\00\00\00\00\89\01\00\00\00\00\00\00\A1\01\00\00\00\00\00\00\B9\01\00\00\00\00\00\00\00\00\00\00\00\00\00\00\01\00\00\00\01\00\00\00\04\00\00\00\00\00\10\41\01\00\00\00\01\00\00\00\00\00\00\00\00\00\00\00\04\00\00\00\00\00\80\40\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\04\00\00\00\00\00\80\3F\01\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\04\00\00\00\00\00\00\40\00\00\00\00\01\00\00\00\00\00\00\00\00\00\00\00\04\00\00\00\00\00\40\40", align 1
@t_img_c1 = private unnamed_addr constant [26 x i8] c"img/c1_png_overflow_guard\00", align 1
@t_img_c2 = private unnamed_addr constant [27 x i8] c"img/c2_init_overflow_guard\00", align 1
@t_img_h1 = private unnamed_addr constant [27 x i8] c"img/h1_bounded_slice_parse\00", align 1
@t_img_h2 = private unnamed_addr constant [26 x i8] c"img/h2_neg_chan_and_remap\00", align 1
@t_img_h3 = private unnamed_addr constant [25 x i8] c"img/h3_rgba_alpha_linear\00", align 1
@t_img_h4 = private unnamed_addr constant [22 x i8] c"img/h4_encoder_guards\00", align 1
@t_img_h5 = private unnamed_addr constant [24 x i8] c"img/h5_err_path_cleanup\00", align 1
@t_img_h8 = private unnamed_addr constant [27 x i8] c"img/h8_hdr_bright_and_wide\00", align 1
@t_img_m1_png = private unnamed_addr constant [27 x i8] c"img/m1_l2_png_val_and_trns\00", align 1
@t_img_m1_misc = private unnamed_addr constant [27 x i8] c"img/m1_qoi_pfm_hdr_spec_ok\00", align 1
@t_img_ext_h1 = private unnamed_addr constant [28 x i8] c"img/ext_h1_qoi_hdr_oom_bomb\00", align 1
@t_img_ext_m1 = private unnamed_addr constant [27 x i8] c"img/ext_m1_qoi_op_run_hash\00", align 1
@t_img_ext_m4 = private unnamed_addr constant [29 x i8] c"img/ext_m4_png_ct4_gray_rgba\00", align 1
@t_img_ext_m9 = private unnamed_addr constant [31 x i8] c"img/ext_m9_hdr_old_rle_fmt_exp\00", align 1
@t_img_ext_l1_l7 = private unnamed_addr constant [32 x i8] c"img/ext_l1_png_ord_l7_remap_i64\00", align 1
@t_img_srgb_lut = private unnamed_addr constant [22 x i8] c"img/srgb_u8_lut_4ulps\00", align 1
@t_img_paeth16 = private unnamed_addr constant [25 x i8] c"img/png_paeth16_tie_wrap\00", align 1
@t_mip_u8l_1ch = private unnamed_addr constant [29 x i8] c"imgproc/mipmap_u8_linear_1ch\00", align 1
@t_mip_u8l_3ch = private unnamed_addr constant [29 x i8] c"imgproc/mipmap_u8_linear_3ch\00", align 1
@t_mip_u8l_4ch = private unnamed_addr constant [34 x i8] c"imgproc/mipmap_u8_linear_4ch_npot\00", align 1
@t_mip_srgb_nl = private unnamed_addr constant [33 x i8] c"imgproc/mipmap_srgb_and_n_levels\00", align 1

@s_bad_magic = private unnamed_addr constant [8 x i8] c"NOTIMG!\00", align 1

; Non-NUL slices embedded inside digit-filled arrays to verify bounded parsing
@c_pfm_ws_only = private constant [12 x i8] c"PF      9999", align 1
@c_pfm_non_nul = private constant [20 x i8] c"PF\0A12345 1\0A-1.0\0AXXXX", align 1
@c_hdr_non_nul = private constant [24 x i8] c"#?\0A\0A-Y 1 +X 1234\0AXXXXXXX", align 1

; C1: 67-byte PNG overflow PoC (w=1073753409, h=2147460478, bd=16, ct=6, valid CRCs)
@c_png_c1_ovf = private constant [67 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10, i8 0, i8 0, i8 0, i8 13, i8 73, i8 72, i8 68, i8 82, i8 64, i8 0, i8 45, i8 65, i8 127, i8 -1, i8 -91, i8 126, i8 16, i8 6, i8 0, i8 0, i8 0, i8 -57, i8 12, i8 5, i8 46, i8 0, i8 0, i8 0, i8 10, i8 73, i8 68, i8 65, i8 84, i8 120, i8 -100, i8 99, i8 100, i8 0, i8 0, i8 0, i8 4, i8 0, i8 2, i8 33, i8 100, i8 -83, i8 106, i8 0, i8 0, i8 0, i8 0, i8 73, i8 69, i8 78, i8 68, i8 -82, i8 66, i8 96, i8 -126 ], align 1

; H3: 1x1 16-bit RGBA PNG (R=G=B=A=0x8000 -> R~0.214 linear, A~0.500 linear)
@c_png_16_rgba = private constant [69 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10, i8 0, i8 0, i8 0, i8 13, i8 73, i8 72, i8 68, i8 82, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 1, i8 16, i8 6, i8 0, i8 0, i8 0, i8 79, i8 -123, i8 24, i8 -54, i8 0, i8 0, i8 0, i8 12, i8 73, i8 68, i8 65, i8 84, i8 120, i8 -100, i8 99, i8 104, i8 96, i8 -128, i8 64, i8 0, i8 10, i8 9, i8 2, i8 1, i8 20, i8 100, i8 39, i8 -125, i8 0, i8 0, i8 0, i8 0, i8 73, i8 69, i8 78, i8 68, i8 -82, i8 66, i8 96, i8 -126 ], align 1

; M1/L2: PNG bad filter (99), short zlib (0-byte), bad IHDR len (14)
@c_png_bad_flt = private constant [69 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10, i8 0, i8 0, i8 0, i8 13, i8 73, i8 72, i8 68, i8 82, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 1, i8 8, i8 2, i8 0, i8 0, i8 0, i8 -112, i8 119, i8 83, i8 -34, i8 0, i8 0, i8 0, i8 12, i8 73, i8 68, i8 65, i8 84, i8 120, i8 -100, i8 75, i8 110, i8 104, i8 104, i8 0, i8 0, i8 4, i8 -112, i8 1, i8 -28, i8 62, i8 86, i8 85, i8 -4, i8 0, i8 0, i8 0, i8 0, i8 73, i8 69, i8 78, i8 68, i8 -82, i8 66, i8 96, i8 -126 ], align 1
@c_png_short_z = private constant [65 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10, i8 0, i8 0, i8 0, i8 13, i8 73, i8 72, i8 68, i8 82, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 1, i8 8, i8 2, i8 0, i8 0, i8 0, i8 -112, i8 119, i8 83, i8 -34, i8 0, i8 0, i8 0, i8 8, i8 73, i8 68, i8 65, i8 84, i8 120, i8 -100, i8 3, i8 0, i8 0, i8 0, i8 0, i8 1, i8 72, i8 6, i8 -119, i8 -46, i8 0, i8 0, i8 0, i8 0, i8 73, i8 69, i8 78, i8 68, i8 -82, i8 66, i8 96, i8 -126 ], align 1
@c_png_bad_ihdr_len = private constant [70 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10, i8 0, i8 0, i8 0, i8 14, i8 73, i8 72, i8 68, i8 82, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 1, i8 8, i8 2, i8 0, i8 0, i8 0, i8 0, i8 -77, i8 -7, i8 103, i8 13, i8 0, i8 0, i8 0, i8 12, i8 73, i8 68, i8 65, i8 84, i8 120, i8 -100, i8 99, i8 104, i8 104, i8 104, i8 0, i8 0, i8 3, i8 4, i8 1, i8 -127, i8 75, i8 -45, i8 -46, i8 16, i8 0, i8 0, i8 0, i8 0, i8 73, i8 69, i8 78, i8 68, i8 -82, i8 66, i8 96, i8 -126 ], align 1

; M1: PNG tRNS test vectors (ct=3 indexed, ct=2 RGB, ct=0 Grayscale)
@c_png_trns_pal = private constant [100 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10, i8 0, i8 0, i8 0, i8 13, i8 73, i8 72, i8 68, i8 82, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 1, i8 8, i8 3, i8 0, i8 0, i8 0, i8 -61, i8 -4, i8 -113, i8 -72, i8 0, i8 0, i8 0, i8 6, i8 80, i8 76, i8 84, i8 69, i8 -1, i8 0, i8 0, i8 0, i8 -1, i8 0, i8 -46, i8 -121, i8 -17, i8 113, i8 0, i8 0, i8 0, i8 2, i8 116, i8 82, i8 78, i8 83, i8 -128, i8 -1, i8 96, i8 18, i8 -70, i8 -2, i8 0, i8 0, i8 0, i8 11, i8 73, i8 68, i8 65, i8 84, i8 120, i8 -100, i8 99, i8 96, i8 96, i8 4, i8 0, i8 0, i8 4, i8 0, i8 2, i8 -65, i8 122, i8 63, i8 74, i8 0, i8 0, i8 0, i8 0, i8 73, i8 69, i8 78, i8 68, i8 -82, i8 66, i8 96, i8 -126 ], align 1
@c_png_trns_rgb = private constant [88 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10, i8 0, i8 0, i8 0, i8 13, i8 73, i8 72, i8 68, i8 82, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 1, i8 8, i8 2, i8 0, i8 0, i8 0, i8 123, i8 64, i8 -24, i8 -35, i8 0, i8 0, i8 0, i8 6, i8 116, i8 82, i8 78, i8 83, i8 0, i8 -1, i8 0, i8 0, i8 0, i8 0, i8 -92, i8 -62, i8 -64, i8 29, i8 0, i8 0, i8 0, i8 13, i8 73, i8 68, i8 65, i8 84, i8 120, i8 -100, i8 99, i8 -8, i8 -49, i8 0, i8 4, i8 -1, i8 1, i8 7, i8 0, i8 1, i8 -1, i8 -30, i8 35, i8 -98, i8 89, i8 0, i8 0, i8 0, i8 0, i8 73, i8 69, i8 78, i8 68, i8 -82, i8 66, i8 96, i8 -126 ], align 1
@c_png_trns_gray = private constant [82 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10, i8 0, i8 0, i8 0, i8 13, i8 73, i8 72, i8 68, i8 82, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 1, i8 8, i8 0, i8 0, i8 0, i8 0, i8 -47, i8 73, i8 32, i8 86, i8 0, i8 0, i8 0, i8 2, i8 116, i8 82, i8 78, i8 83, i8 0, i8 64, i8 0, i8 79, i8 -116, i8 -88, i8 0, i8 0, i8 0, i8 11, i8 73, i8 68, i8 65, i8 84, i8 120, i8 -100, i8 99, i8 112, i8 104, i8 0, i8 0, i8 1, i8 3, i8 0, i8 -63, i8 -44, i8 33, i8 -32, i8 -6, i8 0, i8 0, i8 0, i8 0, i8 73, i8 69, i8 78, i8 68, i8 -82, i8 66, i8 96, i8 -126 ], align 1

; H8 / M1 / H5: HDR RLE, HDR CRLF, PFM CRLF, PFM BE, truncated QOI & HDR
@c_hdr_rle = private constant [57 x i8] [ i8 35, i8 63, i8 82, i8 65, i8 68, i8 73, i8 65, i8 78, i8 67, i8 69, i8 10, i8 70, i8 79, i8 82, i8 77, i8 65, i8 84, i8 61, i8 51, i8 50, i8 45, i8 98, i8 105, i8 116, i8 95, i8 114, i8 108, i8 101, i8 95, i8 114, i8 103, i8 98, i8 101, i8 10, i8 10, i8 45, i8 89, i8 32, i8 49, i8 32, i8 43, i8 88, i8 32, i8 56, i8 10, i8 2, i8 2, i8 0, i8 8, i8 -120, i8 -128, i8 -120, i8 64, i8 -120, i8 -64, i8 -120, i8 -127 ], align 1
@c_hdr_crlf = private constant [53 x i8] [ i8 35, i8 63, i8 82, i8 65, i8 68, i8 73, i8 65, i8 78, i8 67, i8 69, i8 13, i8 10, i8 70, i8 79, i8 82, i8 77, i8 65, i8 84, i8 61, i8 51, i8 50, i8 45, i8 98, i8 105, i8 116, i8 95, i8 114, i8 108, i8 101, i8 95, i8 114, i8 103, i8 98, i8 101, i8 13, i8 10, i8 13, i8 10, i8 45, i8 89, i8 32, i8 49, i8 32, i8 43, i8 88, i8 32, i8 49, i8 13, i8 10, i8 -128, i8 64, i8 -64, i8 -127 ], align 1
@c_pfm_crlf = private constant [27 x i8] [ i8 80, i8 70, i8 13, i8 10, i8 49, i8 32, i8 49, i8 13, i8 10, i8 45, i8 49, i8 46, i8 48, i8 13, i8 10, i8 0, i8 0, i8 -128, i8 62, i8 0, i8 0, i8 0, i8 63, i8 0, i8 0, i8 64, i8 63 ], align 1
@c_pfm_be = private constant [23 x i8] [ i8 80, i8 70, i8 10, i8 49, i8 32, i8 49, i8 10, i8 49, i8 46, i8 48, i8 10, i8 62, i8 -128, i8 0, i8 0, i8 63, i8 0, i8 0, i8 0, i8 63, i8 64, i8 0, i8 0 ], align 1
@c_qoi_trunc = private constant [26 x i8] [ i8 113, i8 111, i8 105, i8 102, i8 0, i8 0, i8 0, i8 4, i8 0, i8 0, i8 0, i8 4, i8 4, i8 0, i8 -2, i8 10, i8 20, i8 30, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1 ], align 1
; 16-byte minimum met. Three flat RGBE pixels in row 0, only one in row 1.
@c_hdr_trunc = private constant [61 x i8] c"#?RADIANCE\0AFORMAT=32-bit_rle_rgbe\0A\0A-Y 2 +X 3\0A\80@ \81\80@ \81\80@ \81\80@ \81"

; EXT-H1 / EXT-M1 / EXT-M4 / EXT-M9 / EXT-L1 audit regression vectors
@c_qoi_oom_bomb = private constant [22 x i8] [ i8 113, i8 111, i8 105, i8 102, i8 0, i8 1, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 4, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1 ], align 1
@c_qoi_run_idx = private constant [24 x i8] [ i8 113, i8 111, i8 105, i8 102, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 1, i8 4, i8 0, i8 -64, i8 53, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1 ], align 1
@c_hdr_oom_big = private constant [24 x i8] [ i8 35, i8 63, i8 10, i8 10, i8 45, i8 89, i8 32, i8 54, i8 53, i8 53, i8 51, i8 54, i8 32, i8 43, i8 88, i8 32, i8 54, i8 53, i8 53, i8 51, i8 54, i8 10, i8 65, i8 65 ], align 1
@c_hdr_oom_med = private constant [24 x i8] [ i8 35, i8 63, i8 10, i8 10, i8 45, i8 89, i8 32, i8 49, i8 48, i8 48, i8 48, i8 32, i8 43, i8 88, i8 32, i8 49, i8 48, i8 48, i8 48, i8 10, i8 65, i8 65, i8 65, i8 65 ], align 1
@c_hdr_old_rle = private constant [53 x i8] [ i8 35, i8 63, i8 82, i8 65, i8 68, i8 73, i8 65, i8 78, i8 67, i8 69, i8 10, i8 70, i8 79, i8 82, i8 77, i8 65, i8 84, i8 61, i8 51, i8 50, i8 45, i8 98, i8 105, i8 116, i8 95, i8 114, i8 108, i8 101, i8 95, i8 114, i8 103, i8 98, i8 101, i8 10, i8 10, i8 45, i8 89, i8 32, i8 49, i8 32, i8 43, i8 88, i8 32, i8 52, i8 10, i8 -128, i8 64, i8 -64, i8 -127, i8 1, i8 1, i8 1, i8 3 ], align 1
@c_hdr_old_rle_bad = private constant [30 x i8] [ i8 35, i8 63, i8 82, i8 65, i8 68, i8 73, i8 65, i8 78, i8 67, i8 69, i8 10, i8 10, i8 45, i8 89, i8 32, i8 49, i8 32, i8 43, i8 88, i8 32, i8 52, i8 10, i8 1, i8 1, i8 1, i8 3, i8 -128, i8 64, i8 -64, i8 -127 ], align 1

; 16-bit SIMD Paeth unfilter edge-case vectors (tie-breaking pa==pb, pa==pc, pb==pc, pa==pb==pc & 0/255 wraparound):
; 17x4 RGB direct, 18x4 RGBA direct, and 17x4 RGB+tRNS (exercises in-place dst==src unfilter path)
@c_png_paeth_rgb = private constant [249 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10, i8 0, i8 0, i8 0, i8 13, i8 73, i8 72, i8 68, i8 82, i8 0, i8 0, i8 0, i8 17, i8 0, i8 0, i8 0, i8 4, i8 8, i8 2, i8 0, i8 0, i8 0, i8 -25, i8 20, i8 67, i8 -123, i8 0, i8 0, i8 0, i8 -64, i8 73, i8 68, i8 65, i8 84, i8 120, i8 -38, i8 99, i8 97, i8 -8, i8 -49, i8 -112, i8 50, i8 39, i8 -123, i8 -127, i8 -127, i8 65, i8 -28, i8 13, i8 8, i8 -34, i8 -48, i8 -72, i8 -31, i8 -78, i8 -57, i8 -123, i8 1, i8 12, i8 26, i8 26, i8 26, i8 -128, i8 -28, i8 127, i8 -58, i8 -1, i8 64, i8 -110, i8 -15, i8 63, i8 35, i8 -100, i8 -51, i8 2, i8 -44, i8 -80, i8 48, i8 126, i8 -95, i8 -7, i8 73, i8 -13, i8 125, i8 78, i8 -5, i8 -22, i8 -102, i8 -22, i8 78, i8 -101, i8 -98, i8 6, i8 -22, i8 -87, i8 111, i8 -84, i8 -121, i8 107, i8 99, i8 -5, i8 5, i8 -126, i8 64, i8 -60, i8 -6, i8 -101, i8 -107, i8 -23, i8 31, i8 19, i8 80, i8 27, i8 11, i8 3, i8 67, i8 121, i8 113, i8 111, i8 -25, i8 -111, i8 74, i8 -111, i8 -84, i8 -1, i8 -110, i8 34, i8 -116, i8 34, i8 63, i8 42, i8 -116, i8 25, i8 27, i8 -49, i8 -44, i8 -1, i8 -113, i8 103, i8 100, i8 16, i8 -5, i8 -49, i8 40, i8 -40, i8 -48, i8 -108, i8 -8, i8 -5, i8 -17, i8 122, i8 6, i8 6, i8 11, i8 22, i8 -93, i8 -21, i8 76, i8 41, i8 -42, i8 -1, i8 58, i8 -13, i8 79, i8 -38, i8 -52, i8 98, i8 -71, i8 -95, i8 -31, i8 -95, i8 97, i8 35, i8 98, i8 83, i8 121, i8 -14, i8 8, i8 -93, i8 -16, i8 -111, i8 -1, i8 -109, i8 -38, i8 27, i8 68, i8 -2, i8 -41, i8 -117, i8 48, i8 50, i8 10, i8 52, i8 -4, i8 23, i8 105, i8 -4, i8 39, i8 -14, i8 -97, i8 -39, i8 -107, i8 -111, i8 73, i8 -111, i8 -23, i8 -65, i8 -23, i8 -33, i8 115, i8 49, i8 -1, i8 -66, i8 93, i8 103, i8 -68, i8 113, i8 -47, i8 -24, i8 -120, i8 39, i8 0, i8 -109, i8 123, i8 80, i8 -40, i8 -111, i8 2, i8 -26, i8 41, i8 0, i8 0, i8 0, i8 0, i8 73, i8 69, i8 78, i8 68, i8 -82, i8 66, i8 96, i8 -126 ], align 1
@c_png_paeth_rgba = private constant [315 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10, i8 0, i8 0, i8 0, i8 13, i8 73, i8 72, i8 68, i8 82, i8 0, i8 0, i8 0, i8 18, i8 0, i8 0, i8 0, i8 4, i8 8, i8 6, i8 0, i8 0, i8 0, i8 -125, i8 65, i8 111, i8 -47, i8 0, i8 0, i8 1, i8 2, i8 73, i8 68, i8 65, i8 84, i8 120, i8 -38, i8 99, i8 97, i8 -8, i8 -49, i8 -16, i8 63, i8 101, i8 78, i8 -54, i8 28, i8 6, i8 32, i8 16, i8 121, i8 35, i8 -14, i8 6, i8 -120, i8 68, i8 110, i8 104, i8 -36, i8 -48, i8 112, i8 -39, i8 -29, i8 -78, i8 -121, i8 1, i8 10, i8 26, i8 -128, i8 0, i8 68, i8 -1, i8 103, i8 -4, i8 -49, i8 8, i8 -94, i8 -127, i8 -44, i8 127, i8 116, i8 62, i8 11, i8 -56, i8 -112, i8 -123, i8 -15, i8 11, i8 -29, i8 -51, i8 79, i8 -102, i8 -97, i8 -36, i8 -25, i8 -76, i8 -49, i8 -87, i8 -82, i8 -87, i8 -82, i8 -23, i8 -76, i8 -23, i8 105, i8 83, i8 -112, i8 65, i8 -11, i8 -115, i8 -11, i8 -115, i8 -56, i8 -122, i8 -79, i8 -3, i8 98, i8 -5, i8 -11, i8 -117, i8 13, i8 2, i8 89, i8 127, i8 -77, i8 -2, i8 102, i8 -6, i8 -57, i8 -12, i8 15, i8 100, i8 24, i8 8, i8 -78, i8 48, i8 48, i8 -108, i8 -17, i8 42, i8 -18, i8 -19, i8 -28, i8 63, i8 82, i8 41, i8 -62, i8 -112, i8 -11, i8 95, i8 50, i8 64, i8 -124, i8 81, i8 -28, i8 -20, i8 -113, i8 10, i8 -29, i8 -51, i8 -116, i8 -115, i8 103, i8 -82, i8 -43, i8 -1, i8 -113, i8 79, i8 98, i8 100, i8 16, i8 -69, i8 -11, i8 -97, i8 81, i8 -48, i8 -65, i8 -95, i8 41, i8 -15, i8 -14, i8 -17, i8 -65, i8 15, i8 -113, i8 48, i8 48, i8 -88, i8 -100, i8 99, i8 49, i8 82, i8 103, i8 97, i8 50, i8 -70, i8 -34, i8 -4, i8 111, i8 110, i8 -12, i8 -102, i8 -109, i8 111, i8 -44, i8 87, i8 79, i8 63, i8 44, i8 -73, i8 -118, i8 -27, i8 -122, i8 -122, i8 -57, i8 85, i8 13, i8 27, i8 17, i8 6, i8 -101, i8 -54, i8 -109, i8 -95, i8 71, i8 24, i8 -123, i8 -61, i8 -114, i8 -4, i8 -97, i8 -76, i8 -78, i8 -67, i8 65, i8 100, i8 -43, i8 -1, i8 122, i8 -111, i8 80, i8 70, i8 70, i8 -127, i8 119, i8 13, i8 -1, i8 69, i8 62, i8 55, i8 -2, i8 19, i8 57, i8 -15, i8 -97, i8 -39, i8 -43, i8 -126, i8 -111, i8 -23, i8 -127, i8 13, i8 -45, i8 -1, i8 -128, i8 35, i8 127, i8 -49, i8 -103, i8 -118, i8 -4, i8 51, i8 -114, i8 97, i8 96, i8 60, i8 124, i8 125, i8 -75, i8 -47, i8 -115, i8 -117, i8 -95, i8 103, i8 -113, i8 120, i8 54, i8 0, i8 0, i8 -3, i8 51, i8 119, i8 63, i8 -123, i8 -55, i8 -81, i8 85, i8 0, i8 0, i8 0, i8 0, i8 73, i8 69, i8 78, i8 68, i8 -82, i8 66, i8 96, i8 -126 ], align 1
@c_png_paeth_rgb_trns = private constant [267 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10, i8 0, i8 0, i8 0, i8 13, i8 73, i8 72, i8 68, i8 82, i8 0, i8 0, i8 0, i8 17, i8 0, i8 0, i8 0, i8 4, i8 8, i8 2, i8 0, i8 0, i8 0, i8 -25, i8 20, i8 67, i8 -123, i8 0, i8 0, i8 0, i8 6, i8 116, i8 82, i8 78, i8 83, i8 0, i8 0, i8 0, i8 -1, i8 0, i8 0, i8 -48, i8 62, i8 51, i8 124, i8 0, i8 0, i8 0, i8 -64, i8 73, i8 68, i8 65, i8 84, i8 120, i8 -38, i8 99, i8 97, i8 -8, i8 -49, i8 -112, i8 50, i8 39, i8 -123, i8 -127, i8 -127, i8 65, i8 -28, i8 13, i8 8, i8 -34, i8 -48, i8 -72, i8 -31, i8 -78, i8 -57, i8 -123, i8 1, i8 12, i8 26, i8 26, i8 26, i8 -128, i8 -28, i8 127, i8 -58, i8 -1, i8 64, i8 -110, i8 -15, i8 63, i8 35, i8 -100, i8 -51, i8 2, i8 -44, i8 -80, i8 48, i8 126, i8 -95, i8 -7, i8 73, i8 -13, i8 125, i8 78, i8 -5, i8 -22, i8 -102, i8 -22, i8 78, i8 -101, i8 -98, i8 6, i8 -22, i8 -87, i8 111, i8 -84, i8 -121, i8 107, i8 99, i8 -5, i8 5, i8 -126, i8 64, i8 -60, i8 -6, i8 -101, i8 -107, i8 -23, i8 31, i8 19, i8 80, i8 27, i8 11, i8 3, i8 67, i8 121, i8 113, i8 111, i8 -25, i8 -111, i8 74, i8 -111, i8 -84, i8 -1, i8 -110, i8 34, i8 -116, i8 34, i8 63, i8 42, i8 -116, i8 25, i8 27, i8 -49, i8 -44, i8 -1, i8 -113, i8 103, i8 100, i8 16, i8 -5, i8 -49, i8 40, i8 -40, i8 -48, i8 -108, i8 -8, i8 -5, i8 -17, i8 122, i8 6, i8 6, i8 11, i8 22, i8 -93, i8 -21, i8 76, i8 41, i8 -42, i8 -1, i8 58, i8 -13, i8 79, i8 -38, i8 -52, i8 98, i8 -71, i8 -95, i8 -31, i8 -95, i8 97, i8 35, i8 98, i8 83, i8 121, i8 -14, i8 8, i8 -93, i8 -16, i8 -111, i8 -1, i8 -109, i8 -38, i8 27, i8 68, i8 -2, i8 -41, i8 -117, i8 48, i8 50, i8 10, i8 52, i8 -4, i8 23, i8 105, i8 -4, i8 39, i8 -14, i8 -97, i8 -39, i8 -107, i8 -111, i8 73, i8 -111, i8 -23, i8 -65, i8 -23, i8 -33, i8 115, i8 49, i8 -1, i8 -66, i8 93, i8 103, i8 -68, i8 113, i8 -47, i8 -24, i8 -120, i8 39, i8 0, i8 -109, i8 123, i8 80, i8 -40, i8 -111, i8 2, i8 -26, i8 41, i8 0, i8 0, i8 0, i8 0, i8 73, i8 69, i8 78, i8 68, i8 -82, i8 66, i8 96, i8 -126 ], align 1
@c_hdr_xyze = private constant [49 x i8] [ i8 35, i8 63, i8 82, i8 65, i8 68, i8 73, i8 65, i8 78, i8 67, i8 69, i8 10, i8 70, i8 79, i8 82, i8 77, i8 65, i8 84, i8 61, i8 51, i8 50, i8 45, i8 98, i8 105, i8 116, i8 95, i8 114, i8 108, i8 101, i8 95, i8 120, i8 121, i8 122, i8 101, i8 10, i8 10, i8 45, i8 89, i8 32, i8 49, i8 32, i8 43, i8 88, i8 32, i8 49, i8 10, i8 -128, i8 64, i8 -64, i8 -127 ], align 1
@c_hdr_exp2 = private constant [62 x i8] [ i8 35, i8 63, i8 82, i8 65, i8 68, i8 73, i8 65, i8 78, i8 67, i8 69, i8 10, i8 70, i8 79, i8 82, i8 77, i8 65, i8 84, i8 61, i8 51, i8 50, i8 45, i8 98, i8 105, i8 116, i8 95, i8 114, i8 108, i8 101, i8 95, i8 114, i8 103, i8 98, i8 101, i8 10, i8 69, i8 88, i8 80, i8 79, i8 83, i8 85, i8 82, i8 69, i8 61, i8 50, i8 46, i8 48, i8 10, i8 10, i8 45, i8 89, i8 32, i8 49, i8 32, i8 43, i8 88, i8 32, i8 49, i8 10, i8 -128, i8 64, i8 -64, i8 -127 ], align 1
@c_hdr_exp0 = private constant [39 x i8] [ i8 35, i8 63, i8 82, i8 65, i8 68, i8 73, i8 65, i8 78, i8 67, i8 69, i8 10, i8 69, i8 88, i8 80, i8 79, i8 83, i8 85, i8 82, i8 69, i8 61, i8 48, i8 46, i8 48, i8 10, i8 10, i8 45, i8 89, i8 32, i8 49, i8 32, i8 43, i8 88, i8 32, i8 49, i8 10, i8 -128, i8 64, i8 -64, i8 -127 ], align 1
@c_png_ga8 = private constant [70 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10, i8 0, i8 0, i8 0, i8 13, i8 73, i8 72, i8 68, i8 82, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 1, i8 8, i8 4, i8 0, i8 0, i8 0, i8 94, i8 43, i8 -73, i8 1, i8 0, i8 0, i8 0, i8 13, i8 73, i8 68, i8 65, i8 84, i8 120, i8 -100, i8 99, i8 -8, i8 -33, i8 -64, i8 -16, i8 31, i8 0, i8 6, i8 -128, i8 2, i8 127, i8 16, i8 76, i8 27, i8 -31, i8 0, i8 0, i8 0, i8 0, i8 73, i8 69, i8 78, i8 68, i8 -82, i8 66, i8 96, i8 -126 ], align 1
@c_png_ga16 = private constant [70 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10, i8 0, i8 0, i8 0, i8 13, i8 73, i8 72, i8 68, i8 82, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 1, i8 16, i8 4, i8 0, i8 0, i8 0, i8 -27, i8 -116, i8 -48, i8 65, i8 0, i8 0, i8 0, i8 13, i8 73, i8 68, i8 65, i8 84, i8 120, i8 -100, i8 99, i8 104, i8 96, i8 104, i8 96, i8 0, i8 0, i8 3, i8 5, i8 1, i8 1, i8 110, i8 106, i8 -128, i8 -82, i8 0, i8 0, i8 0, i8 0, i8 73, i8 69, i8 78, i8 68, i8 -82, i8 66, i8 96, i8 -126 ], align 1
@c_png_idat_before_ihdr = private constant [67 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10, i8 0, i8 0, i8 0, i8 10, i8 73, i8 68, i8 65, i8 84, i8 120, i8 -100, i8 99, i8 104, i8 0, i8 0, i8 0, i8 -126, i8 0, i8 -127, i8 119, i8 -51, i8 114, i8 -74, i8 0, i8 0, i8 0, i8 13, i8 73, i8 72, i8 68, i8 82, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 1, i8 8, i8 0, i8 0, i8 0, i8 0, i8 58, i8 126, i8 -101, i8 85, i8 0, i8 0, i8 0, i8 0, i8 73, i8 69, i8 78, i8 68, i8 -82, i8 66, i8 96, i8 -126 ], align 1
@c_png_noncontig_idat = private constant [94 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10, i8 0, i8 0, i8 0, i8 13, i8 73, i8 72, i8 68, i8 82, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 1, i8 8, i8 0, i8 0, i8 0, i8 0, i8 58, i8 126, i8 -101, i8 85, i8 0, i8 0, i8 0, i8 4, i8 73, i8 68, i8 65, i8 84, i8 120, i8 -100, i8 99, i8 104, i8 -67, i8 24, i8 -1, i8 -18, i8 0, i8 0, i8 0, i8 3, i8 116, i8 69, i8 88, i8 116, i8 107, i8 0, i8 118, i8 -53, i8 4, i8 -13, i8 -112, i8 0, i8 0, i8 0, i8 6, i8 73, i8 68, i8 65, i8 84, i8 0, i8 0, i8 0, i8 -126, i8 0, i8 -127, i8 72, i8 -8, i8 101, i8 -104, i8 0, i8 0, i8 0, i8 0, i8 73, i8 69, i8 78, i8 68, i8 -82, i8 66, i8 96, i8 -126 ], align 1
@c_png_unk_crit = private constant [81 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10, i8 0, i8 0, i8 0, i8 13, i8 73, i8 72, i8 68, i8 82, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 1, i8 8, i8 0, i8 0, i8 0, i8 0, i8 58, i8 126, i8 -101, i8 85, i8 0, i8 0, i8 0, i8 2, i8 70, i8 65, i8 75, i8 69, i8 1, i8 2, i8 -64, i8 1, i8 -7, i8 81, i8 0, i8 0, i8 0, i8 10, i8 73, i8 68, i8 65, i8 84, i8 120, i8 -100, i8 99, i8 104, i8 0, i8 0, i8 0, i8 -126, i8 0, i8 -127, i8 119, i8 -51, i8 114, i8 -74, i8 0, i8 0, i8 0, i8 0, i8 73, i8 69, i8 78, i8 68, i8 -82, i8 66, i8 96, i8 -126 ], align 1
@c_png_oob_pal = private constant [82 x i8] [ i8 -119, i8 80, i8 78, i8 71, i8 13, i8 10, i8 26, i8 10, i8 0, i8 0, i8 0, i8 13, i8 73, i8 72, i8 68, i8 82, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 0, i8 1, i8 8, i8 3, i8 0, i8 0, i8 0, i8 40, i8 -53, i8 52, i8 -69, i8 0, i8 0, i8 0, i8 3, i8 80, i8 76, i8 84, i8 69, i8 -1, i8 0, i8 0, i8 25, i8 -30, i8 9, i8 55, i8 0, i8 0, i8 0, i8 10, i8 73, i8 68, i8 65, i8 84, i8 120, i8 -100, i8 99, i8 96, i8 4, i8 0, i8 0, i8 3, i8 0, i8 2, i8 75, i8 -11, i8 -35, i8 -22, i8 0, i8 0, i8 0, i8 0, i8 73, i8 69, i8 78, i8 68, i8 -82, i8 66, i8 96, i8 -126 ], align 1

define internal i1 @img_near(float %a, float %b, float %tol) nounwind memory(none) {
entry:
  %d = fsub float %a, %b
  %ad = call float @llvm.fabs.f32(float %d)
  %ok = fcmp ole float %ad, %tol
  ret i1 %ok
}

define internal i32 @check_roundtrip(i32 %fmt_id, float %tol) nounwind {
entry:
  %src = alloca %struct.LmlImage, align 8
  %dst = alloca %struct.LmlImage, align 8
  %buf = alloca ptr, align 8
  %len = alloca i64, align 8

  %iok = call i32 @lml_img_init(ptr %src, i32 4, i32 3, i32 3, i32 2, i32 0) ; 4x3 RGB Float Linear
  %ib = icmp ne i32 %iok, 0
  br i1 %ib, label %fill, label %fail
fill:
  call void @lml_img_set_channel(ptr %src, i32 0, i32 0, i32 0, float 0.75)
  call void @lml_img_set_channel(ptr %src, i32 0, i32 0, i32 1, float 0.25)
  call void @lml_img_set_channel(ptr %src, i32 0, i32 0, i32 2, float 0.5)
  call void @lml_img_set_channel(ptr %src, i32 3, i32 2, i32 0, float 0.125)
  call void @lml_img_set_channel(ptr %src, i32 3, i32 2, i32 1, float 0.875)
  call void @lml_img_set_channel(ptr %src, i32 3, i32 2, i32 2, float 0.25)

  %eok = call i32 @lml_img_encode(ptr %src, i32 %fmt_id, ptr %buf, ptr %len)
  call void @lml_img_free(ptr %src)
  %eb = icmp ne i32 %eok, 0
  br i1 %eb, label %dec, label %fail
dec:
  %bp = load ptr, ptr %buf, align 8
  %bl = load i64, ptr %len, align 8
  %dok = call i32 @lml_img_decode(ptr %bp, i64 %bl, ptr %dst)
  call void @lml_free(ptr %bp)
  %db = icmp ne i32 %dok, 0
  br i1 %db, label %verify, label %fail
verify:
  %w = load i32, ptr %dst, align 4
  %hp = getelementptr %struct.LmlImage, ptr %dst, i64 0, i32 1
  %h = load i32, ptr %hp, align 4
  %r0 = call float @lml_img_get_channel(ptr %dst, i32 0, i32 0, i32 0, i32 1)
  %g0 = call float @lml_img_get_channel(ptr %dst, i32 0, i32 0, i32 1, i32 1)
  %b0 = call float @lml_img_get_channel(ptr %dst, i32 0, i32 0, i32 2, i32 1)
  %r1 = call float @lml_img_get_channel(ptr %dst, i32 3, i32 2, i32 0, i32 1)
  %g1 = call float @lml_img_get_channel(ptr %dst, i32 3, i32 2, i32 1, i32 1)
  call void @lml_img_free(ptr %dst)

  %k0 = icmp eq i32 %w, 4
  %k1 = icmp eq i32 %h, 3
  %k2 = call i1 @img_near(float %r0, float 0.75, float %tol)
  %k3 = call i1 @img_near(float %g0, float 0.25, float %tol)
  %k4 = call i1 @img_near(float %b0, float 0.5, float %tol)
  %k5 = call i1 @img_near(float %r1, float 0.125, float %tol)
  %k6 = call i1 @img_near(float %g1, float 0.875, float %tol)
  %a0 = and i1 %k0, %k1
  %a1 = and i1 %k2, %k3
  %a2 = and i1 %k4, %k5
  %a3 = and i1 %a0, %a1
  %a4 = and i1 %a2, %k6
  %ok = and i1 %a3, %a4
  %oki = zext i1 %ok to i32
  ret i32 %oki
fail:
  ret i32 0
}

; H3 helper: 2x RGBA roundtrip verifying alpha stays linear (~0.5, NOT 0.214/0.735)
define internal i32 @check_rgba_2x_roundtrip(i32 %fmt_id) nounwind {
entry:
  %src = alloca %struct.LmlImage, align 8
  %im1 = alloca %struct.LmlImage, align 8
  %im2 = alloca %struct.LmlImage, align 8
  %buf1 = alloca ptr, align 8
  %len1 = alloca i64, align 8
  %buf2 = alloca ptr, align 8
  %len2 = alloca i64, align 8

  %iok = call i32 @lml_img_init(ptr %src, i32 2, i32 2, i32 4, i32 2, i32 0)
  %ib = icmp ne i32 %iok, 0
  br i1 %ib, label %fill, label %fail
fill:
  call void @lml_img_set_channel(ptr %src, i32 0, i32 0, i32 0, float 0.5)
  call void @lml_img_set_channel(ptr %src, i32 0, i32 0, i32 1, float 0.25)
  call void @lml_img_set_channel(ptr %src, i32 0, i32 0, i32 2, float 0.75)
  call void @lml_img_set_channel(ptr %src, i32 0, i32 0, i32 3, float 0.5)
  %e1 = call i32 @lml_img_encode(ptr %src, i32 %fmt_id, ptr %buf1, ptr %len1)
  call void @lml_img_free(ptr %src)
  %eb1 = icmp ne i32 %e1, 0
  br i1 %eb1, label %dec1, label %fail
dec1:
  %bp1 = load ptr, ptr %buf1, align 8
  %bl1 = load i64, ptr %len1, align 8
  %d1 = call i32 @lml_img_decode(ptr %bp1, i64 %bl1, ptr %im1)
  call void @lml_free(ptr %bp1)
  %db1 = icmp ne i32 %d1, 0
  br i1 %db1, label %chk1, label %fail
chk1:
  %a1 = call float @lml_img_get_channel(ptr %im1, i32 0, i32 0, i32 3, i32 1)
  %r1 = call float @lml_img_get_channel(ptr %im1, i32 0, i32 0, i32 0, i32 1)
  ; Re-encode decoded U8 sRGB RGBA image and decode again to verify zero gamma decay
  %e2 = call i32 @lml_img_encode(ptr %im1, i32 %fmt_id, ptr %buf2, ptr %len2)
  call void @lml_img_free(ptr %im1)
  %eb2 = icmp ne i32 %e2, 0
  br i1 %eb2, label %dec2, label %fail
dec2:
  %bp2 = load ptr, ptr %buf2, align 8
  %bl2 = load i64, ptr %len2, align 8
  %d2 = call i32 @lml_img_decode(ptr %bp2, i64 %bl2, ptr %im2)
  call void @lml_free(ptr %bp2)
  %db2 = icmp ne i32 %d2, 0
  br i1 %db2, label %chk2, label %fail
chk2:
  %a2 = call float @lml_img_get_channel(ptr %im2, i32 0, i32 0, i32 3, i32 1)
  %r2 = call float @lml_img_get_channel(ptr %im2, i32 0, i32 0, i32 0, i32 1)
  call void @lml_img_free(ptr %im2)
  %ka1 = call i1 @img_near(float %a1, float 0.5, float f0x3C23D70A) ; 0.01
  %ka2 = call i1 @img_near(float %a2, float 0.5, float f0x3C23D70A) ; 0.01
  %kr1 = call i1 @img_near(float %r1, float 0.5, float f0x3CA3D70A) ; 0.02
  %kr2 = call i1 @img_near(float %r2, float 0.5, float f0x3CA3D70A) ; 0.02
  %p0 = and i1 %ka1, %ka2
  %p1 = and i1 %kr1, %kr2
  %ok = and i1 %p0, %p1
  %oki = zext i1 %ok to i32
  ret i32 %oki
fail:
  ret i32 0
}

; H3: Test 8-bit PNG/QOI RGBA, 16-bit RGBA PNG, and U8 sRGB set/get_channel alpha
define internal i32 @test_h3_alpha() nounwind {
entry:
  %im16 = alloca %struct.LmlImage, align 8
  %imu8 = alloca %struct.LmlImage, align 8
  %rp = call i32 @check_rgba_2x_roundtrip(i32 0)
  %rq = call i32 @check_rgba_2x_roundtrip(i32 1)
  %r16 = call i32 @lml_png_decode(ptr @c_png_16_rgba, i64 69, ptr %im16)
  %ok16 = icmp ne i32 %r16, 0
  br i1 %ok16, label %chk16, label %fail
chk16:
  %r_lin = call float @lml_img_get_channel(ptr %im16, i32 0, i32 0, i32 0, i32 1)
  %a_lin = call float @lml_img_get_channel(ptr %im16, i32 0, i32 0, i32 3, i32 1)
  call void @lml_img_free(ptr %im16)
  ; R=0x8000 sRGB->linear ~0.214; A=0x8000 linear ~0.500
  %kr = call i1 @img_near(float %r_lin, float f0x3E5B22D1, float f0x3C23D70A) ; ~0.214 +- 0.01
  %ka = call i1 @img_near(float %a_lin, float 0.5, float f0x3C23D70A) ; 0.5 +- 0.01
  ; Direct U8 sRGB RGBA set_channel/get_channel
  %iu = call i32 @lml_img_init(ptr %imu8, i32 1, i32 1, i32 4, i32 0, i32 1)
  %iu_ok = icmp ne i32 %iu, 0
  br i1 %iu_ok, label %chku8, label %fail
chku8:
  call void @lml_img_set_channel(ptr %imu8, i32 0, i32 0, i32 3, float 0.5)
  %pp = getelementptr %struct.LmlImage, ptr %imu8, i64 0, i32 6
  %px = load ptr, ptr %pp, align 8
  %p3 = getelementptr i8, ptr %px, i64 3
  %raw_a = load i8, ptr %p3, align 1
  %au = call float @lml_img_get_channel(ptr %imu8, i32 0, i32 0, i32 3, i32 1)
  call void @lml_img_free(ptr %imu8)
  %kraw = icmp eq i8 %raw_a, -128 ; 128
  %kau = call i1 @img_near(float %au, float 0.5, float f0x3C23D70A)
  %kp = icmp ne i32 %rp, 0
  %kq = icmp ne i32 %rq, 0
  %c0 = and i1 %kp, %kq
  %c1 = and i1 %kr, %ka
  %c2 = and i1 %kraw, %kau
  %c01 = and i1 %c0, %c1
  %all = and i1 %c01, %c2
  %res = zext i1 %all to i32
  ret i32 %res
fail:
  ret i32 0
}

declare i32 @lml_png_encode(ptr, ptr, ptr)
declare i32 @lml_qoi_encode(ptr, ptr, ptr)
declare i32 @lml_pfm_encode(ptr, ptr, ptr)
declare i32 @lml_hdr_encode(ptr, ptr, ptr)
declare i32 @lml_img_validate(ptr captures(address_is_null)) nounwind memory(argmem: read)
declare i32 @lml_exr_encode_with_compression_and_time(ptr, i32, float, ptr, ptr)
declare i32 @lml_exr_decode(ptr, i64, ptr)
declare i32 @lml_flip_compute(ptr, ptr, i32, i32, float, ptr, ptr)

@encoders = private constant [4 x ptr] [ptr @lml_png_encode, ptr @lml_qoi_encode, ptr @lml_pfm_encode, ptr @lml_hdr_encode]
@linear_pixels = private constant [6 x i8] c"\01\02\03\7F\80\FE"
@linear_rgb = private constant %struct.LmlImage {i32 2, i32 1, i32 3, i32 0, i32 0, i32 0, ptr @linear_pixels, i64 6}

; H4: Dispatcher argument checks are independent of direct codec checks.
define internal i32 @test_dispatch_null() nounwind {
entry:
  %buf = alloca ptr, align 8
  %len = alloca i64, align 8
  %a = call i32 @lml_img_encode(ptr null, i32 0, ptr %buf, ptr %len)
  %b = call i32 @lml_img_encode(ptr @linear_rgb, i32 0, ptr null, ptr %len)
  %c = call i32 @lml_img_encode(ptr @linear_rgb, i32 0, ptr %buf, ptr null)
  %ab = or i32 %a, %b
  %any = or i32 %ab, %c
  %ok = icmp eq i32 %any, 0
  %rc = zext i1 %ok to i32
  ret i32 %rc
}

define internal i32 @test_h4_encoders() nounwind {
entry:
  %bad = alloca %struct.LmlImage, align 8
  %obuf = alloca ptr, align 8
  %olen = alloca i64, align 8

  br label %fmt_loop
fmt_loop:
  %f = phi i32 [ 0, %entry ], [ %f1, %fmt_next ]
  %ok_acc = phi i1 [ true, %entry ], [ %ok_n, %fmt_next ]
  %done = icmp sge i32 %f, 4
  br i1 %done, label %ret_res, label %fmt_body
fmt_body:
  %slot = getelementptr ptr, ptr @encoders, i32 %f
  %encode = load ptr, ptr %slot, align 8
  %r0 = call i32 %encode(ptr null, ptr %obuf, ptr %olen)
  %r1 = call i32 %encode(ptr @linear_rgb, ptr null, ptr %olen)
  %r2 = call i32 %encode(ptr @linear_rgb, ptr %obuf, ptr null)
  %base = load %struct.LmlImage, ptr @linear_rgb, align 8
  %zero = insertvalue %struct.LmlImage %base, i32 0, 0
  store %struct.LmlImage %zero, ptr %bad, align 8
  %r3 = call i32 %encode(ptr %bad, ptr %obuf, ptr %olen)
  %missing = insertvalue %struct.LmlImage %base, ptr null, 6
  store %struct.LmlImage %missing, ptr %bad, align 8
  %r4 = call i32 %encode(ptr %bad, ptr %obuf, ptr %olen)
  %short = insertvalue %struct.LmlImage %base, i64 5, 7
  store %struct.LmlImage %short, ptr %bad, align 8
  %r5 = call i32 %encode(ptr %bad, ptr %obuf, ptr %olen)
  ; Float RGBA requires 16 * INT_MAX^2 bytes, overflowing even u64.
  store %struct.LmlImage {i32 2147483647, i32 2147483647, i32 4, i32 2, i32 0, i32 0, ptr @linear_pixels, i64 6}, ptr %bad, align 8
  %r6 = call i32 %encode(ptr %bad, ptr %obuf, ptr %olen)
  %z0 = icmp eq i32 %r0, 0
  %z1 = icmp eq i32 %r1, 0
  %z2 = icmp eq i32 %r2, 0
  %z3 = icmp eq i32 %r3, 0
  %z4 = icmp eq i32 %r4, 0
  %z5 = icmp eq i32 %r5, 0
  %z6 = icmp eq i32 %r6, 0
  %a0 = and i1 %z0, %z1
  %a1 = and i1 %z2, %z3
  %a2 = and i1 %z4, %z5
  %a01 = and i1 %a0, %a1
  %a26 = and i1 %a2, %z6
  %all_f = and i1 %a01, %a26
  %ok_n = and i1 %ok_acc, %all_f
  br label %fmt_next
fmt_next:
  %f1 = add i32 %f, 1
  br label %fmt_loop
ret_res:
  %res = zext i1 %ok_acc to i32
  ret i32 %res
}

; H8: HDR >= 2^127 / +Inf bright pixel clamp, wide scanline w=32896, and valid RLE 8x1
define internal i32 @test_h8_hdr() nounwind {
entry:
  %src = alloca %struct.LmlImage, align 8
  %dst = alloca %struct.LmlImage, align 8
  %wsrc = alloca %struct.LmlImage, align 8
  %wdst = alloca %struct.LmlImage, align 8
  %rdst = alloca %struct.LmlImage, align 8
  %buf = alloca ptr, align 8
  %len = alloca i64, align 8
  %wbuf = alloca ptr, align 8
  %wlen = alloca i64, align 8

  ; 1. Bright pixel 2.0e38f & +Inf
  %i0 = call i32 @lml_img_init(ptr %src, i32 2, i32 1, i32 3, i32 2, i32 0)
  %ok0 = icmp ne i32 %i0, 0
  br i1 %ok0, label %fill_bright, label %fail
fill_bright:
  ; 2.0e38f ~ 2^127.23, +Inf = 0x7FF0000000000000
  call void @lml_img_set_channel(ptr %src, i32 0, i32 0, i32 0, float f0x7F167C04) ; ~2.0e38
  call void @lml_img_set_channel(ptr %src, i32 0, i32 0, i32 1, float f0x7F167C04)
  call void @lml_img_set_channel(ptr %src, i32 0, i32 0, i32 2, float f0x7F167C04)
  call void @lml_img_set_channel(ptr %src, i32 1, i32 0, i32 0, float f0x7F800000) ; +Inf
  call void @lml_img_set_channel(ptr %src, i32 1, i32 0, i32 1, float 0.0)
  call void @lml_img_set_channel(ptr %src, i32 1, i32 0, i32 2, float 0.0)
  %e0 = call i32 @lml_img_encode(ptr %src, i32 3, ptr %buf, ptr %len)
  call void @lml_img_free(ptr %src)
  %eb0 = icmp ne i32 %e0, 0
  br i1 %eb0, label %dec_bright, label %fail
dec_bright:
  %bp = load ptr, ptr %buf, align 8
  %bl = load i64, ptr %len, align 8
  %d0 = call i32 @lml_img_decode(ptr %bp, i64 %bl, ptr %dst)
  call void @lml_free(ptr %bp)
  %db0 = icmp ne i32 %d0, 0
  br i1 %db0, label %chk_bright, label %fail
chk_bright:
  %br0 = call float @lml_img_get_channel(ptr %dst, i32 0, i32 0, i32 0, i32 1)
  %br1 = call float @lml_img_get_channel(ptr %dst, i32 1, i32 0, i32 0, i32 1)
  %bg1 = call float @lml_img_get_channel(ptr %dst, i32 1, i32 0, i32 1, i32 1)
  call void @lml_img_free(ptr %dst)
  ; Maximum finite RGBE value is exactly 255 * 2^119.
  %kb0 = fcmp oeq float %br0, f0x7EFF0000
  %kb1 = fcmp oeq float %br1, f0x7EFF0000
  %kb2 = fcmp oeq float %bg1, 0.0
  %kba = and i1 %kb0, %kb1
  %kb_ok = and i1 %kba, %kb2
  br i1 %kb_ok, label %do_wide, label %fail

do_wide:
  ; 2. Wide scanline w=32896, pixel 0 = (2/256, 2/256, 0.5) -> RGBE (2,2,128,128)
  %iw = call i32 @lml_img_init(ptr %wsrc, i32 32896, i32 1, i32 3, i32 2, i32 0)
  %okw = icmp ne i32 %iw, 0
  br i1 %okw, label %fill_wide, label %fail
fill_wide:
  call void @lml_img_set_channel(ptr %wsrc, i32 0, i32 0, i32 0, float f0x3C000000) ; 1/128 = 2/256
  call void @lml_img_set_channel(ptr %wsrc, i32 0, i32 0, i32 1, float f0x3C000000)
  call void @lml_img_set_channel(ptr %wsrc, i32 0, i32 0, i32 2, float 0.5)
  %ew = call i32 @lml_img_encode(ptr %wsrc, i32 3, ptr %wbuf, ptr %wlen)
  call void @lml_img_free(ptr %wsrc)
  %ebw = icmp ne i32 %ew, 0
  br i1 %ebw, label %dec_wide, label %fail
dec_wide:
  %wbp = load ptr, ptr %wbuf, align 8
  %wbl = load i64, ptr %wlen, align 8
  %dw = call i32 @lml_img_decode(ptr %wbp, i64 %wbl, ptr %wdst)
  call void @lml_free(ptr %wbp)
  %dbw = icmp ne i32 %dw, 0
  br i1 %dbw, label %chk_wide, label %fail
chk_wide:
  %wb = call float @lml_img_get_channel(ptr %wdst, i32 0, i32 0, i32 2, i32 1)
  call void @lml_img_free(ptr %wdst)
  %kw = call i1 @img_near(float %wb, float 0.5, float f0x3C23D70A)
  br i1 %kw, label %do_rle, label %fail

do_rle:
  ; 3. Valid new-style RLE 8x1 HDR -> (1.0, 0.5, 1.5)
  %dr = call i32 @lml_hdr_decode(ptr @c_hdr_rle, i64 57, ptr %rdst)
  %dbr = icmp ne i32 %dr, 0
  br i1 %dbr, label %chk_rle, label %fail
chk_rle:
  %rr = call float @lml_img_get_channel(ptr %rdst, i32 7, i32 0, i32 0, i32 1)
  %rg = call float @lml_img_get_channel(ptr %rdst, i32 7, i32 0, i32 1, i32 1)
  %rb = call float @lml_img_get_channel(ptr %rdst, i32 7, i32 0, i32 2, i32 1)
  call void @lml_img_free(ptr %rdst)
  %kr0 = call i1 @img_near(float %rr, float 1.0, float f0x3C23D70A)
  %kr1 = call i1 @img_near(float %rg, float 0.5, float f0x3C23D70A)
  %kr2 = call i1 @img_near(float %rb, float 1.5, float f0x3C23D70A)
  %kra = and i1 %kr0, %kr1
  %krok = and i1 %kra, %kr2
  %res = zext i1 %krok to i32
  ret i32 %res
fail:
  ret i32 0
}

; M1 / L2: PNG bad filter, short zlib, bad IHDR len, bad CRC32, and tRNS (ct=3/2/0)
define internal i32 @test_m1_l2_png() nounwind {
entry:
  %im = alloca %struct.LmlImage, align 8
  %src = alloca %struct.LmlImage, align 8
  %buf = alloca ptr, align 8
  %len = alloca i64, align 8

  ; Negative checks: bad filter, short zlib, bad IHDR len
  %n0 = call i32 @lml_png_decode(ptr @c_png_bad_flt, i64 69, ptr %im)
  %n1 = call i32 @lml_png_decode(ptr @c_png_short_z, i64 65, ptr %im)
  %n2 = call i32 @lml_png_decode(ptr @c_png_bad_ihdr_len, i64 70, ptr %im)
  %kn0 = icmp eq i32 %n0, 0
  %kn1 = icmp eq i32 %n1, 0
  %kn2 = icmp eq i32 %n2, 0
  %kna = and i1 %kn0, %kn1
  %kn_ok = and i1 %kna, %kn2
  br i1 %kn_ok, label %chk_crc, label %fail

chk_crc:
  ; Flip 1 bit in a valid encoded PNG's IHDR CRC32 -> must fail
  %ic = call i32 @lml_img_init(ptr %src, i32 2, i32 2, i32 3, i32 2, i32 0)
  %ic_ok = icmp ne i32 %ic, 0
  br i1 %ic_ok, label %enc_crc, label %fail
enc_crc:
  %ec = call i32 @lml_img_encode(ptr %src, i32 0, ptr %buf, ptr %len)
  call void @lml_img_free(ptr %src)
  %ec_ok = icmp ne i32 %ec, 0
  br i1 %ec_ok, label %corrupt_crc, label %fail
corrupt_crc:
  %bp = load ptr, ptr %buf, align 8
  %bl = load i64, ptr %len, align 8
  ; IHDR CRC sits at bytes 29..32
  %crcp = getelementptr i8, ptr %bp, i64 32
  %cb = load i8, ptr %crcp, align 1
  %cb_bad = xor i8 %cb, 1
  store i8 %cb_bad, ptr %crcp, align 1
  %dc = call i32 @lml_png_decode(ptr %bp, i64 %bl, ptr %im)
  call void @lml_free(ptr %bp)
  %kcrc = icmp eq i32 %dc, 0
  br i1 %kcrc, label %chk_trns_pal, label %fail

chk_trns_pal:
  ; tRNS Indexed (ct=3): px0=(255,0,0,128), px1=(0,255,0,255)
  %tp = call i32 @lml_png_decode(ptr @c_png_trns_pal, i64 100, ptr %im)
  %tp_ok = icmp ne i32 %tp, 0
  br i1 %tp_ok, label %v_trns_pal, label %fail
v_trns_pal:
  %chp_p = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 2
  %ch_pal = load i32, ptr %chp_p, align 4
  %pa0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 3, i32 1)
  %pa1 = call float @lml_img_get_channel(ptr %im, i32 1, i32 0, i32 3, i32 1)
  call void @lml_img_free(ptr %im)
  %kp0 = icmp eq i32 %ch_pal, 4
  %kp1 = call i1 @img_near(float %pa0, float 0.5, float f0x3C23D70A)
  %kp2 = call i1 @img_near(float %pa1, float 1.0, float f0x3C23D70A)
  %kpa = and i1 %kp0, %kp1
  %kp_ok = and i1 %kpa, %kp2
  br i1 %kp_ok, label %chk_trns_rgb, label %fail

chk_trns_rgb:
  ; tRNS RGB (ct=2): px0=(255,0,0)->A=0.0, px1=(0,0,255)->A=1.0
  %tr = call i32 @lml_png_decode(ptr @c_png_trns_rgb, i64 88, ptr %im)
  %tr_ok = icmp ne i32 %tr, 0
  br i1 %tr_ok, label %v_trns_rgb, label %fail
v_trns_rgb:
  %chr_p = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 2
  %ch_rgb = load i32, ptr %chr_p, align 4
  %ra0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 3, i32 1)
  %ra1 = call float @lml_img_get_channel(ptr %im, i32 1, i32 0, i32 3, i32 1)
  call void @lml_img_free(ptr %im)
  %kr0 = icmp eq i32 %ch_rgb, 4
  %kr1 = fcmp oeq float %ra0, 0.0
  %kr2 = fcmp oeq float %ra1, 1.0
  %kra = and i1 %kr0, %kr1
  %kr_ok = and i1 %kra, %kr2
  br i1 %kr_ok, label %chk_trns_gray, label %fail

chk_trns_gray:
  ; tRNS Gray (ct=0): px0=64->A=0.0, px1=128->A=1.0
  %tg = call i32 @lml_png_decode(ptr @c_png_trns_gray, i64 82, ptr %im)
  %tg_ok = icmp ne i32 %tg, 0
  br i1 %tg_ok, label %v_trns_gray, label %fail
v_trns_gray:
  %chg_p = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 2
  %ch_gray = load i32, ptr %chg_p, align 4
  %ga0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 3, i32 1)
  %ga1 = call float @lml_img_get_channel(ptr %im, i32 1, i32 0, i32 3, i32 1)
  call void @lml_img_free(ptr %im)
  %kg0 = icmp eq i32 %ch_gray, 4
  %kg1 = fcmp oeq float %ga0, 0.0
  %kg2 = fcmp oeq float %ga1, 1.0
  %kga = and i1 %kg0, %kg1
  %kg_ok = and i1 %kga, %kg2
  %res = zext i1 %kg_ok to i32
  ret i32 %res
fail:
  ret i32 0
}

; M1: QOI bad end marker + PFM CRLF & big-endian + HDR CRLF
define internal i32 @test_m1_qoi_pfm_hdr() nounwind {
entry:
  %src = alloca %struct.LmlImage, align 8
  %im = alloca %struct.LmlImage, align 8
  %buf = alloca ptr, align 8
  %len = alloca i64, align 8

  ; 1. QOI corrupted end marker must fail
  %iq = call i32 @lml_img_init(ptr %src, i32 2, i32 2, i32 3, i32 2, i32 0)
  %iq_ok = icmp ne i32 %iq, 0
  br i1 %iq_ok, label %enc_qoi, label %fail
enc_qoi:
  %eq = call i32 @lml_img_encode(ptr %src, i32 1, ptr %buf, ptr %len)
  call void @lml_img_free(ptr %src)
  %eq_ok = icmp ne i32 %eq, 0
  br i1 %eq_ok, label %bad_qoi_em, label %fail
bad_qoi_em:
  %bp = load ptr, ptr %buf, align 8
  %bl = load i64, ptr %len, align 8
  %last_i = sub i64 %bl, 1
  %lp = getelementptr i8, ptr %bp, i64 %last_i
  store i8 2, ptr %lp, align 1 ; corrupt trailing 0x01 -> 0x02
  %dq = call i32 @lml_qoi_decode(ptr %bp, i64 %bl, ptr %im)
  call void @lml_free(ptr %bp)
  %kq = icmp eq i32 %dq, 0
  br i1 %kq, label %chk_pfm_crlf, label %fail

chk_pfm_crlf:
  %dpc = call i32 @lml_pfm_decode(ptr @c_pfm_crlf, i64 27, ptr %im)
  %dpc_ok = icmp ne i32 %dpc, 0
  br i1 %dpc_ok, label %v_pfm_crlf, label %fail
v_pfm_crlf:
  %pr0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 0, i32 1)
  %pg0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 1, i32 1)
  %pb0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 2, i32 1)
  call void @lml_img_free(ptr %im)
  %kc0 = fcmp oeq float %pr0, 0.25
  %kc1 = fcmp oeq float %pg0, 0.5
  %kc2 = fcmp oeq float %pb0, 0.75
  %kca = and i1 %kc0, %kc1
  %kc_ok = and i1 %kca, %kc2
  br i1 %kc_ok, label %chk_pfm_be, label %fail

chk_pfm_be:
  %dpb = call i32 @lml_pfm_decode(ptr @c_pfm_be, i64 23, ptr %im)
  %dpb_ok = icmp ne i32 %dpb, 0
  br i1 %dpb_ok, label %v_pfm_be, label %fail
v_pfm_be:
  %br0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 0, i32 1)
  %bg0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 1, i32 1)
  %bb0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 2, i32 1)
  call void @lml_img_free(ptr %im)
  %kb0 = fcmp oeq float %br0, 0.25
  %kb1 = fcmp oeq float %bg0, 0.5
  %kb2 = fcmp oeq float %bb0, 0.75
  %kba = and i1 %kb0, %kb1
  %kb_ok = and i1 %kba, %kb2
  br i1 %kb_ok, label %chk_hdr_crlf, label %fail

chk_hdr_crlf:
  %dhc = call i32 @lml_hdr_decode(ptr @c_hdr_crlf, i64 53, ptr %im)
  %dhc_ok = icmp ne i32 %dhc, 0
  br i1 %dhc_ok, label %v_hdr_crlf, label %fail
v_hdr_crlf:
  %hr0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 0, i32 1)
  %hg0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 1, i32 1)
  %hb0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 2, i32 1)
  call void @lml_img_free(ptr %im)
  %kh0 = call i1 @img_near(float %hr0, float 1.0, float f0x3C23D70A)
  %kh1 = call i1 @img_near(float %hg0, float 0.5, float f0x3C23D70A)
  %kh2 = call i1 @img_near(float %hb0, float 1.5, float f0x3C23D70A)
  %kha = and i1 %kh0, %kh1
  %kh_ok = and i1 %kha, %kh2
  %res = zext i1 %kh_ok to i32
  ret i32 %res
fail:
  ret i32 0
}

; EXT-H1: QOI 22-byte & HDR 24-byte pre-decode OOM bomb guards
define internal i32 @test_ext_h1_oom() nounwind {
entry:
  %im = alloca %struct.LmlImage, align 8
  %pixp = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 6
  %rq = call i32 @lml_qoi_decode(ptr @c_qoi_oom_bomb, i64 22, ptr %im)
  %pq = load ptr, ptr %pixp, align 8
  %rh1 = call i32 @lml_hdr_decode(ptr @c_hdr_oom_big, i64 24, ptr %im)
  %ph1 = load ptr, ptr %pixp, align 8
  %rh2 = call i32 @lml_hdr_decode(ptr @c_hdr_oom_med, i64 24, ptr %im)
  %ph2 = load ptr, ptr %pixp, align 8
  %k0 = icmp eq i32 %rq, 0
  %k1 = icmp eq ptr %pq, null
  %k2 = icmp eq i32 %rh1, 0
  %k3 = icmp eq ptr %ph1, null
  %k4 = icmp eq i32 %rh2, 0
  %k5 = icmp eq ptr %ph2, null
  %a0 = and i1 %k0, %k1
  %a1 = and i1 %k2, %k3
  %a2 = and i1 %k4, %k5
  %a01 = and i1 %a0, %a1
  %ok = and i1 %a01, %a2
  %res = zext i1 %ok to i32
  ret i32 %res
}

; EXT-M1: QOI_OP_RUN must update idx_arr[hash(pr,pg,pb,pa)] so subsequent QOI_OP_INDEX(53) preserves alpha=255
define internal i32 @test_ext_m1_qoi_run() nounwind {
entry:
  %im = alloca %struct.LmlImage, align 8
  %d = call i32 @lml_qoi_decode(ptr @c_qoi_run_idx, i64 24, ptr %im)
  %dok = icmp ne i32 %d, 0
  br i1 %dok, label %chk, label %fail
chk:
  %a0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 3, i32 1)
  %a1 = call float @lml_img_get_channel(ptr %im, i32 1, i32 0, i32 3, i32 1)
  %r1 = call float @lml_img_get_channel(ptr %im, i32 1, i32 0, i32 0, i32 1)
  call void @lml_img_free(ptr %im)
  %k0 = fcmp oeq float %a0, 1.0
  %k1 = fcmp oeq float %a1, 1.0
  %k2 = fcmp oeq float %r1, 0.0
  %ka = and i1 %k0, %k1
  %ok = and i1 %ka, %k2
  %res = zext i1 %ok to i32
  ret i32 %res
fail:
  ret i32 0
}

; EXT-M4: PNG Gray+Alpha (ct=4, 8-bit and 16-bit) expands to 4-channel RGBA (Y,Y,Y,A) with linear alpha
define internal i32 @test_ext_m4_png_ct4() nounwind {
entry:
  %im = alloca %struct.LmlImage, align 8
  %d8 = call i32 @lml_png_decode(ptr @c_png_ga8, i64 70, ptr %im)
  %ok8 = icmp ne i32 %d8, 0
  br i1 %ok8, label %chk8, label %fail
chk8:
  %chp8 = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 2
  %ch8 = load i32, ptr %chp8, align 4
  %r0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 0, i32 1)
  %g0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 1, i32 1)
  %b0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 2, i32 1)
  %a0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 3, i32 1)
  %r1 = call float @lml_img_get_channel(ptr %im, i32 1, i32 0, i32 0, i32 1)
  %a1 = call float @lml_img_get_channel(ptr %im, i32 1, i32 0, i32 3, i32 1)
  call void @lml_img_free(ptr %im)
  %k0 = icmp eq i32 %ch8, 4
  %k1 = call i1 @img_near(float %r0, float 1.0, float f0x3C23D70A)
  %k2 = call i1 @img_near(float %g0, float 1.0, float f0x3C23D70A)
  %k3 = call i1 @img_near(float %b0, float 1.0, float f0x3C23D70A)
  %k4 = call i1 @img_near(float %a0, float 0.5, float f0x3C23D70A)
  %k5 = fcmp oeq float %r1, 0.0
  %k6 = fcmp oeq float %a1, 1.0
  %p0 = and i1 %k0, %k1
  %p1 = and i1 %k2, %k3
  %p2 = and i1 %k4, %k5
  %p01 = and i1 %p0, %p1
  %p26 = and i1 %p2, %k6
  %g8_ok = and i1 %p01, %p26
  br i1 %g8_ok, label %dec16, label %fail
dec16:
  %d16 = call i32 @lml_png_decode(ptr @c_png_ga16, i64 70, ptr %im)
  %ok16 = icmp ne i32 %d16, 0
  br i1 %ok16, label %chk16, label %fail
chk16:
  %chp16 = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 2
  %fmtp16 = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 3
  %ch16 = load i32, ptr %chp16, align 4
  %fmt16 = load i32, ptr %fmtp16, align 4
  %y16 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 0, i32 1)
  %b16 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 2, i32 1)
  %a16 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 3, i32 1)
  call void @lml_img_free(ptr %im)
  %q0 = icmp eq i32 %ch16, 4
  %q1 = icmp eq i32 %fmt16, 1
  %q2 = call i1 @img_near(float %y16, float f0x3E5B22D1, float f0x3C23D70A) ; ~0.214
  %q3 = call i1 @img_near(float %b16, float f0x3E5B22D1, float f0x3C23D70A)
  %q4 = call i1 @img_near(float %a16, float 0.5, float f0x3C23D70A)
  %qa = and i1 %q0, %q1
  %qb = and i1 %q2, %q3
  %qab = and i1 %qa, %qb
  %qok = and i1 %qab, %q4
  %res = zext i1 %qok to i32
  ret i32 %res
fail:
  ret i32 0
}

; EXT-M9: HDR old-style RLE (1,1,1,count), FORMAT=xyze rejection, and EXPOSURE= scaling & validation
define internal i32 @test_ext_m9_hdr() nounwind {
entry:
  %im = alloca %struct.LmlImage, align 8
  %d1 = call i32 @lml_hdr_decode(ptr @c_hdr_old_rle, i64 53, ptr %im)
  %ok1 = icmp ne i32 %d1, 0
  br i1 %ok1, label %chk_orle, label %fail
chk_orle:
  %r0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 0, i32 1)
  %r3 = call float @lml_img_get_channel(ptr %im, i32 3, i32 0, i32 0, i32 1)
  %g3 = call float @lml_img_get_channel(ptr %im, i32 3, i32 0, i32 1, i32 1)
  %b3 = call float @lml_img_get_channel(ptr %im, i32 3, i32 0, i32 2, i32 1)
  call void @lml_img_free(ptr %im)
  %k0 = call i1 @img_near(float %r0, float 1.0, float f0x3C23D70A)
  %k1 = call i1 @img_near(float %r3, float 1.0, float f0x3C23D70A)
  %k2 = call i1 @img_near(float %g3, float 0.5, float f0x3C23D70A)
  %k3 = call i1 @img_near(float %b3, float 1.5, float f0x3C23D70A)
  %ka = and i1 %k0, %k1
  %kb = and i1 %k2, %k3
  %orle_ok = and i1 %ka, %kb
  br i1 %orle_ok, label %chk_rej, label %fail
chk_rej:
  %bad_o = call i32 @lml_hdr_decode(ptr @c_hdr_old_rle_bad, i64 30, ptr %im)
  %bad_x = call i32 @lml_hdr_decode(ptr @c_hdr_xyze, i64 49, ptr %im)
  %bad_e = call i32 @lml_hdr_decode(ptr @c_hdr_exp0, i64 39, ptr %im)
  %r0_b = icmp eq i32 %bad_o, 0
  %r1_b = icmp eq i32 %bad_x, 0
  %r2_b = icmp eq i32 %bad_e, 0
  %rb0 = and i1 %r0_b, %r1_b
  %rb = and i1 %rb0, %r2_b
  br i1 %rb, label %chk_exp2, label %fail
chk_exp2:
  %d2 = call i32 @lml_hdr_decode(ptr @c_hdr_exp2, i64 62, ptr %im)
  %ok2 = icmp ne i32 %d2, 0
  br i1 %ok2, label %v_exp2, label %fail
v_exp2:
  %er = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 0, i32 1)
  %eg = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 1, i32 1)
  %eb = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 2, i32 1)
  call void @lml_img_free(ptr %im)
  %e0 = call i1 @img_near(float %er, float 0.5, float f0x3C23D70A)
  %e1 = call i1 @img_near(float %eg, float 0.25, float f0x3C23D70A)
  %e2 = call i1 @img_near(float %eb, float 0.75, float f0x3C23D70A)
  %ea = and i1 %e0, %e1
  %eok = and i1 %ea, %e2
  %res = zext i1 %eok to i32
  ret i32 %res
fail:
  ret i32 0
}

; EXT-L1 & EXT-L7: PNG chunk ordering / unknown critical chunk / OOB palette + remap_coords i64 overflow
define internal i32 @test_ext_l1_l7() nounwind {
entry:
  %im = alloca %struct.LmlImage, align 8
  %ox = alloca i32, align 4
  %oy = alloca i32, align 4
  %pixp = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 6

  %p0 = call i32 @lml_png_decode(ptr @c_png_idat_before_ihdr, i64 67, ptr %im)
  %p1 = call i32 @lml_png_decode(ptr @c_png_noncontig_idat, i64 94, ptr %im)
  %p2 = call i32 @lml_png_decode(ptr @c_png_unk_crit, i64 81, ptr %im)
  %p3 = call i32 @lml_png_decode(ptr @c_png_oob_pal, i64 82, ptr %im)
  %pp3 = load ptr, ptr %pixp, align 8

  ; EXT-L7: wrap == 3 with w = 1500000000 (2*w = 3000000000 would overflow signed i32)
  %rm = call i32 @lml_img_remap_coords(i32 1500000000, i32 0, i32 1500000000, i32 10, i32 3, ptr %ox, ptr %oy)
  %rx = load i32, ptr %ox, align 4
  %ry = load i32, ptr %oy, align 4

  %k0 = icmp eq i32 %p0, 0
  %k1 = icmp eq i32 %p1, 0
  %k2 = icmp eq i32 %p2, 0
  %k3 = icmp eq i32 %p3, 0
  %k4 = icmp eq ptr %pp3, null
  %k5 = icmp eq i32 %rm, 1
  %k6 = icmp eq i32 %rx, 1499999999
  %k7 = icmp eq i32 %ry, 9
  %a0 = and i1 %k0, %k1
  %a1 = and i1 %k2, %k3
  %a2 = and i1 %k4, %k5
  %a3 = and i1 %k6, %k7
  %b0 = and i1 %a0, %a1
  %b1 = and i1 %a2, %a3
  %ok = and i1 %b0, %b1
  %res = zext i1 %ok to i32
  ret i32 %res
}

; Verify all 256 U8 sRGB LUT reads match @lml_srgb_to_linear(i / 255.0) within four ULPs,
; while linear U8 and sRGB RGBA alpha stay bit-exact linear (i / 255.0).
define internal i32 @test_srgb_u8_lut() nounwind {
entry:
  %im_s = alloca %struct.LmlImage, align 8
  %im_l = alloca %struct.LmlImage, align 8
  %im_a = alloca %struct.LmlImage, align 8

  %is = call i32 @lml_img_init(ptr %im_s, i32 256, i32 1, i32 1, i32 0, i32 1)
  %is_ok = icmp ne i32 %is, 0
  br i1 %is_ok, label %init_l, label %fail
init_l:
  %il = call i32 @lml_img_init(ptr %im_l, i32 256, i32 1, i32 1, i32 0, i32 0)
  %il_ok = icmp ne i32 %il, 0
  br i1 %il_ok, label %init_a, label %fail_s
init_a:
  %ia = call i32 @lml_img_init(ptr %im_a, i32 256, i32 1, i32 4, i32 0, i32 1)
  %ia_ok = icmp ne i32 %ia, 0
  br i1 %ia_ok, label %fill_prep, label %fail_sl

fill_prep:
  %ps_p = getelementptr %struct.LmlImage, ptr %im_s, i64 0, i32 6
  %pl_p = getelementptr %struct.LmlImage, ptr %im_l, i64 0, i32 6
  %pa_p = getelementptr %struct.LmlImage, ptr %im_a, i64 0, i32 6
  %ps = load ptr, ptr %ps_p, align 8
  %pl = load ptr, ptr %pl_p, align 8
  %pa = load ptr, ptr %pa_p, align 8
  br label %fill_loop
fill_loop:
  %fi = phi i64 [ 0, %fill_prep ], [ %fi1, %fill_loop ]
  %fb = trunc i64 %fi to i8
  %sp = getelementptr i8, ptr %ps, i64 %fi
  %lp = getelementptr i8, ptr %pl, i64 %fi
  store i8 %fb, ptr %sp, align 1
  store i8 %fb, ptr %lp, align 1
  %a0_off = shl i64 %fi, 2
  %a1_off = add i64 %a0_off, 1
  %a2_off = add i64 %a0_off, 2
  %a3_off = add i64 %a0_off, 3
  %ap0 = getelementptr i8, ptr %pa, i64 %a0_off
  %ap1 = getelementptr i8, ptr %pa, i64 %a1_off
  %ap2 = getelementptr i8, ptr %pa, i64 %a2_off
  %ap3 = getelementptr i8, ptr %pa, i64 %a3_off
  store i8 %fb, ptr %ap0, align 1
  store i8 %fb, ptr %ap1, align 1
  store i8 %fb, ptr %ap2, align 1
  store i8 %fb, ptr %ap3, align 1
  %fi1 = add i64 %fi, 1
  %fmore = icmp slt i64 %fi1, 256
  br i1 %fmore, label %fill_loop, label %chk_loop

chk_loop:
  %i = phi i32 [ 0, %fill_loop ], [ %i1, %chk_loop ]
  %ok_acc = phi i1 [ true, %fill_loop ], [ %ok_n, %chk_loop ]
  %vf = sitofp i32 %i to float
  %vn = fdiv float %vf, 255.0
  %exp_srgb = call float @lml_srgb_to_linear(float %vn)
  %got_s = call float @lml_img_get_channel(ptr %im_s, i32 %i, i32 0, i32 0, i32 1)
  %got_l = call float @lml_img_get_channel(ptr %im_l, i32 %i, i32 0, i32 0, i32 1)
  %got_ar = call float @lml_img_get_channel(ptr %im_a, i32 %i, i32 0, i32 0, i32 1)
  %got_aa = call float @lml_img_get_channel(ptr %im_a, i32 %i, i32 0, i32 3, i32 1)
  %b_exp_s = bitcast float %exp_srgb to i32
  %b_exp_l = bitcast float %vn to i32
  %b_got_s = bitcast float %got_s to i32
  %b_got_l = bitcast float %got_l to i32
  %b_got_ar = bitcast float %got_ar to i32
  %b_got_aa = bitcast float %got_aa to i32
  ; Positive values have monotonic bit patterns. Allow fused rounding.
  %ds = sub i32 %b_got_s, %b_exp_s
  %ds4 = add i32 %ds, 4
  %k0 = icmp ule i32 %ds4, 8
  %k1 = icmp eq i32 %b_got_l, %b_exp_l
  %dr = sub i32 %b_got_ar, %b_exp_s
  %dr4 = add i32 %dr, 4
  %k2 = icmp ule i32 %dr4, 8
  %k3 = icmp eq i32 %b_got_aa, %b_exp_l
  %ka = and i1 %k0, %k1
  %kb = and i1 %k2, %k3
  %ki = and i1 %ka, %kb
  %ok_n = and i1 %ok_acc, %ki
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, 256
  br i1 %more, label %chk_loop, label %done

done:
  call void @lml_img_free(ptr %im_a)
  call void @lml_img_free(ptr %im_l)
  call void @lml_img_free(ptr %im_s)
  %res = zext i1 %ok_n to i32
  ret i32 %res

fail_sl:
  call void @lml_img_free(ptr %im_l)
  br label %fail_s
fail_s:
  call void @lml_img_free(ptr %im_s)
  br label %fail
fail:
  ret i32 0
}

; ============================================================================
; MIPMap Compact U8 Linear & Single-Level Point/Bilinear Unit Tests
; ============================================================================

define internal i1 @mip_check_storage(ptr captures(none) %mm, i32 %exp_nl, i32 %exp_ch, i32 %exp_fmt, i32 %exp_enc) nounwind memory(read) {
entry:
  %m0 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 0
  %m4 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 4
  %nl = load i32, ptr %m0, align 4
  %lvls = load ptr, ptr %m4, align 8
  %nl_ok = icmp eq i32 %nl, %exp_nl
  %lv_ok = icmp ne ptr %lvls, null
  %hd_ok = and i1 %nl_ok, %lv_ok
  br i1 %hd_ok, label %loop, label %fail

loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %loop_next ]
  %done = icmp sge i32 %i, %exp_nl
  br i1 %done, label %pass, label %body

body:
  %i64 = sext i32 %i to i64
  %im = getelementptr %struct.LmlImage, ptr %lvls, i64 %i64
  %p2 = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 2
  %p3 = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 3
  %p4 = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 4
  %p6 = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 6
  %ch = load i32, ptr %p2, align 4
  %fmt = load i32, ptr %p3, align 4
  %enc = load i32, ptr %p4, align 4
  %pix = load ptr, ptr %p6, align 8
  %k0 = icmp eq i32 %ch, %exp_ch
  %k1 = icmp eq i32 %fmt, %exp_fmt
  %k2 = icmp eq i32 %enc, %exp_enc
  %k3 = icmp ne ptr %pix, null
  %a0 = and i1 %k0, %k1
  %a1 = and i1 %k2, %k3
  %ok = and i1 %a0, %a1
  br i1 %ok, label %loop_next, label %fail

loop_next:
  %i1 = add i32 %i, 1
  br label %loop

pass:
  ret i1 true
fail:
  ret i1 false
}

define internal i1 @mip_compare_grid(ptr %mm_u8, ptr %mm_ref, float %dsdx, float %dtdx, float %dsdy, float %dtdy, float %tol) nounwind {
entry:
  br label %yloop
yloop:
  %iy = phi i32 [ 0, %entry ], [ %iy1, %ynext ]
  %ydone = icmp sge i32 %iy, 5
  br i1 %ydone, label %pass, label %ybody
ybody:
  %iyf = sitofp i32 %iy to float
  %v0 = fmul float %iyf, 0.25
  %v = fsub float %v0, 0.0625
  br label %xloop
xloop:
  %ix = phi i32 [ 0, %ybody ], [ %ix1, %xnext ]
  %xdone = icmp sge i32 %ix, 5
  br i1 %xdone, label %ynext, label %xbody
xbody:
  %ixf = sitofp i32 %ix to float
  %u0 = fmul float %ixf, 0.25
  %u1 = fsub float %u0, 0.0625
  %u_jit = fmul float %iyf, f0x3D000000 ; 0.03125
  %u = fadd float %u1, %u_jit

  %c_u = call { float, float, float } @lml_mipmap_lookup_rgb(ptr %mm_u8, float %u, float %v, float %dsdx, float %dtdx, float %dsdy, float %dtdy)
  %c_r = call { float, float, float } @lml_mipmap_lookup_rgb(ptr %mm_ref, float %u, float %v, float %dsdx, float %dtdx, float %dsdy, float %dtdy)
  %ur = extractvalue { float, float, float } %c_u, 0
  %ug = extractvalue { float, float, float } %c_u, 1
  %ub = extractvalue { float, float, float } %c_u, 2
  %rr = extractvalue { float, float, float } %c_r, 0
  %rg = extractvalue { float, float, float } %c_r, 1
  %rb = extractvalue { float, float, float } %c_r, 2
  %fu = call float @lml_mipmap_lookup_scalar(ptr %mm_u8, float %u, float %v, float %dsdx, float %dtdx, float %dsdy, float %dtdy)
  %fr = call float @lml_mipmap_lookup_scalar(ptr %mm_ref, float %u, float %v, float %dsdx, float %dtdx, float %dsdy, float %dtdy)

  %kr = call i1 @img_near(float %ur, float %rr, float %tol)
  %kg = call i1 @img_near(float %ug, float %rg, float %tol)
  %kb = call i1 @img_near(float %ub, float %rb, float %tol)
  %kf = call i1 @img_near(float %fu, float %fr, float %tol)
  %k01 = and i1 %kr, %kg
  %k23 = and i1 %kb, %kf
  %kok = and i1 %k01, %k23
  br i1 %kok, label %xnext, label %fail
xnext:
  %ix1 = add i32 %ix, 1
  br label %xloop
ynext:
  %iy1 = add i32 %iy, 1
  br label %yloop
pass:
  ret i1 true
fail:
  ret i1 false
}

; Verify 1-ch U8 Linear MIPMap across Point/Bilinear/Trilinear/EWA (Repeat & Clamp)
define internal i32 @test_mipmap_u8_linear_1ch() nounwind {
entry:
  %src_u8 = alloca %struct.LmlImage, align 8
  %src_f32 = alloca %struct.LmlImage, align 8
  %mm_u = alloca %struct.LmlMIPMap, align 8
  %mm_r = alloca %struct.LmlMIPMap, align 8

  %i0 = call i32 @lml_img_init(ptr %src_u8, i32 16, i32 16, i32 1, i32 0, i32 0)
  %i1 = call i32 @lml_img_init(ptr %src_f32, i32 16, i32 16, i32 1, i32 2, i32 0)
  %i0b = icmp ne i32 %i0, 0
  %i1b = icmp ne i32 %i1, 0
  %ib = and i1 %i0b, %i1b
  br i1 %ib, label %fill_prep, label %fail_init

fill_prep:
  %pu_p = getelementptr %struct.LmlImage, ptr %src_u8, i64 0, i32 6
  %pf_p = getelementptr %struct.LmlImage, ptr %src_f32, i64 0, i32 6
  %pu = load ptr, ptr %pu_p, align 8
  %pf = load ptr, ptr %pf_p, align 8
  br label %fy_loop

fy_loop:
  %y = phi i32 [ 0, %fill_prep ], [ %y1, %fy_next ]
  %yd = icmp sge i32 %y, 16
  br i1 %yd, label %run_point, label %fx_loop

fx_loop:
  %x = phi i32 [ 0, %fy_loop ], [ %x1, %fx_loop ]
  ; v = 8*x + 4*y + 32 + ((x&1)==0 && (y&1)==0 ? 1 : 0)
  %x8 = shl i32 %x, 3
  %y4 = shl i32 %y, 2
  %s0 = add i32 %x8, %y4
  %s1 = add i32 %s0, 32
  %xo = or i32 %x, %y
  %xob = and i32 %xo, 1
  %is_ee = icmp eq i32 %xob, 0
  %q1 = zext i1 %is_ee to i32
  %val_i = add i32 %s1, %q1
  %val_b = trunc i32 %val_i to i8
  %val_f0 = sitofp i32 %val_i to float
  %val_f = fdiv float %val_f0, 255.0
  %y16 = shl i32 %y, 4
  %idx32 = add i32 %y16, %x
  %idx64 = zext i32 %idx32 to i64
  %up = getelementptr i8, ptr %pu, i64 %idx64
  %fp = getelementptr float, ptr %pf, i64 %idx64
  store i8 %val_b, ptr %up, align 1
  store float %val_f, ptr %fp, align 4
  %x1 = add i32 %x, 1
  %xm = icmp slt i32 %x1, 16
  br i1 %xm, label %fx_loop, label %fy_next

fy_next:
  %y1 = add i32 %y, 1
  br label %fy_loop

run_point:
  ; 1. Point (mode=0, Repeat): full pyramid (n_levels == 5), fmt==0, enc==0, err < 1e-3 at top LOD
  %mp_u = call i32 @lml_mipmap_init(ptr %mm_u, ptr %src_u8, i32 2, i32 0, float 8.0)
  %mp_r = call i32 @lml_mipmap_init(ptr %mm_r, ptr %src_f32, i32 2, i32 0, float 8.0)
  %mp_st = call i1 @mip_check_storage(ptr %mm_u, i32 5, i32 1, i32 0, i32 0)
  %mp_sr = call i1 @mip_check_storage(ptr %mm_r, i32 5, i32 1, i32 2, i32 0)
  %mp_cmp = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float 1.0, float 0.0, float 0.0, float 1.0, float f0x3A83126F) ; 1e-3
  call void @lml_mipmap_free(ptr %mm_u)
  call void @lml_mipmap_free(ptr %mm_r)
  %p0 = icmp ne i32 %mp_u, 0
  %p1 = icmp ne i32 %mp_r, 0
  %p2 = and i1 %p0, %p1
  %p3 = and i1 %mp_st, %mp_sr
  %p4 = and i1 %p2, %p3
  %pok = and i1 %p4, %mp_cmp
  br i1 %pok, label %run_bilerp_rep, label %fail_free

run_bilerp_rep:
  ; 2. Bilinear (mode=1, Repeat): full pyramid (n_levels == 5), fmt==0, enc==0, err < 1e-3 at top LOD
  %mb_u = call i32 @lml_mipmap_init(ptr %mm_u, ptr %src_u8, i32 2, i32 1, float 8.0)
  %mb_r = call i32 @lml_mipmap_init(ptr %mm_r, ptr %src_f32, i32 2, i32 1, float 8.0)
  %mb_st = call i1 @mip_check_storage(ptr %mm_u, i32 5, i32 1, i32 0, i32 0)
  %mb_cmp = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float 1.0, float 0.0, float 0.0, float 1.0, float f0x3A83126F) ; 1e-3
  call void @lml_mipmap_free(ptr %mm_u)
  call void @lml_mipmap_free(ptr %mm_r)
  %b0 = icmp ne i32 %mb_u, 0
  %b1 = icmp ne i32 %mb_r, 0
  %b2 = and i1 %b0, %b1
  %b3 = and i1 %b2, %mb_st
  %bok = and i1 %b3, %mb_cmp
  br i1 %bok, label %run_bilerp_clamp, label %fail_free

run_bilerp_clamp:
  ; 3. Bilinear (mode=1, Clamp): exercises slow_lerp path, n_levels == 5, level 0 err < 1e-5
  %mbc_u = call i32 @lml_mipmap_init(ptr %mm_u, ptr %src_u8, i32 1, i32 1, float 8.0)
  %mbc_r = call i32 @lml_mipmap_init(ptr %mm_r, ptr %src_f32, i32 1, i32 1, float 8.0)
  %mbc_st = call i1 @mip_check_storage(ptr %mm_u, i32 5, i32 1, i32 0, i32 0)
  %mbc_cmp = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float 0.0, float 0.0, float 0.0, float 0.0, float f0x3727C5AC) ; 1e-5
  call void @lml_mipmap_free(ptr %mm_u)
  call void @lml_mipmap_free(ptr %mm_r)
  %bc0 = icmp ne i32 %mbc_u, 0
  %bc1 = icmp ne i32 %mbc_r, 0
  %bc2 = and i1 %bc0, %bc1
  %bc3 = and i1 %bc2, %mbc_st
  %bcok = and i1 %bc3, %mbc_cmp
  br i1 %bcok, label %run_trilin, label %fail_free

run_trilin:
  ; 4. Trilinear (mode=2, Repeat): n_levels == 5 (all fmt==0, enc==0), err < 1e-3 across LODs
  %mt_u = call i32 @lml_mipmap_init(ptr %mm_u, ptr %src_u8, i32 2, i32 2, float 8.0)
  %mt_r = call i32 @lml_mipmap_init(ptr %mm_r, ptr %src_f32, i32 2, i32 2, float 8.0)
  %mt_st = call i1 @mip_check_storage(ptr %mm_u, i32 5, i32 1, i32 0, i32 0)
  %mt_c0 = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float f0x3D000000, float 0.0, float 0.0, float f0x3D000000, float f0x3727C5AC) ; lvl0 < 1e-5
  %mt_c1 = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float f0x3E000000, float 0.0, float 0.0, float f0x3E000000, float f0x3A83126F) ; mid < 1e-3
  %mt_c2 = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float 1.0, float 0.0, float 0.0, float 1.0, float f0x3A83126F) ; top < 1e-3
  call void @lml_mipmap_free(ptr %mm_u)
  call void @lml_mipmap_free(ptr %mm_r)
  %t0 = icmp ne i32 %mt_u, 0
  %t1 = icmp ne i32 %mt_r, 0
  %t2 = and i1 %t0, %t1
  %t3 = and i1 %mt_st, %mt_c0
  %t4 = and i1 %mt_c1, %mt_c2
  %t23 = and i1 %t2, %t3
  %tok = and i1 %t23, %t4
  br i1 %tok, label %run_ewa, label %fail_free

run_ewa:
  ; 5. EWA (mode=3, Repeat & Clamp): n_levels == 5 (all fmt==0, enc==0), err < 1e-3
  %me_u = call i32 @lml_mipmap_init(ptr %mm_u, ptr %src_u8, i32 2, i32 3, float 8.0)
  %me_r = call i32 @lml_mipmap_init(ptr %mm_r, ptr %src_f32, i32 2, i32 3, float 8.0)
  %me_st = call i1 @mip_check_storage(ptr %mm_u, i32 5, i32 1, i32 0, i32 0)
  %me_c0 = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float f0x3E000000, float 0.0, float 0.0, float f0x3E000000, float f0x3A83126F) ; iso < 1e-3
  %me_c1 = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float f0x3D000000, float 0.0, float 0.0, float 0.25, float f0x3A83126F) ; aniso < 1e-3
  call void @lml_mipmap_free(ptr %mm_u)
  call void @lml_mipmap_free(ptr %mm_r)

  %mec_u = call i32 @lml_mipmap_init(ptr %mm_u, ptr %src_u8, i32 1, i32 3, float 8.0)
  %mec_r = call i32 @lml_mipmap_init(ptr %mm_r, ptr %src_f32, i32 1, i32 3, float 8.0)
  %mec_c = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float f0x3D800000, float f0x3D000000, float 0.0, float f0x3E400000, float f0x3A83126F) ; clamp aniso < 1e-3
  call void @lml_mipmap_free(ptr %mm_u)
  call void @lml_mipmap_free(ptr %mm_r)

  call void @lml_img_free(ptr %src_u8)
  call void @lml_img_free(ptr %src_f32)
  %e0 = icmp ne i32 %me_u, 0
  %e1 = icmp ne i32 %me_r, 0
  %e2 = icmp ne i32 %mec_u, 0
  %e3 = icmp ne i32 %mec_r, 0
  %ea = and i1 %e0, %e1
  %eb = and i1 %e2, %e3
  %ec = and i1 %me_st, %me_c0
  %ed = and i1 %me_c1, %mec_c
  %eab = and i1 %ea, %eb
  %ecd = and i1 %ec, %ed
  %eok = and i1 %eab, %ecd
  %res = zext i1 %eok to i32
  ret i32 %res

fail_free:
  call void @lml_img_free(ptr %src_u8)
  call void @lml_img_free(ptr %src_f32)
  ret i32 0
fail_init:
  call void @lml_img_free(ptr %src_u8)
  call void @lml_img_free(ptr %src_f32)
  ret i32 0
}

; Verify 3-ch U8 Linear MIPMap (e.g. normal maps) across Point/Bilinear/Trilinear/EWA
define internal i32 @test_mipmap_u8_linear_3ch() nounwind {
entry:
  %src_u8 = alloca %struct.LmlImage, align 8
  %src_f32 = alloca %struct.LmlImage, align 8
  %src_128 = alloca %struct.LmlImage, align 8
  %mm_u = alloca %struct.LmlMIPMap, align 8
  %mm_r = alloca %struct.LmlMIPMap, align 8

  %i0 = call i32 @lml_img_init(ptr %src_u8, i32 16, i32 16, i32 3, i32 0, i32 0)
  %i1 = call i32 @lml_img_init(ptr %src_f32, i32 16, i32 16, i32 3, i32 2, i32 0)
  %i2 = call i32 @lml_img_init(ptr %src_128, i32 4, i32 4, i32 3, i32 0, i32 0)
  %i0b = icmp ne i32 %i0, 0
  %i1b = icmp ne i32 %i1, 0
  %i2b = icmp ne i32 %i2, 0
  %ib0 = and i1 %i0b, %i1b
  %ib = and i1 %ib0, %i2b
  br i1 %ib, label %fill_prep, label %fail_free

fill_prep:
  %pu_p = getelementptr %struct.LmlImage, ptr %src_u8, i64 0, i32 6
  %pf_p = getelementptr %struct.LmlImage, ptr %src_f32, i64 0, i32 6
  %p128_p = getelementptr %struct.LmlImage, ptr %src_128, i64 0, i32 6
  %pu = load ptr, ptr %pu_p, align 8
  %pf = load ptr, ptr %pf_p, align 8
  %p128 = load ptr, ptr %p128_p, align 8
  call void @llvm.memset.p0.i8.i64(ptr %p128, i8 -128, i64 48, i1 false) ; 128 across 4x4x3
  br label %fy_loop

fy_loop:
  %y = phi i32 [ 0, %fill_prep ], [ %y1, %fy_next ]
  %yd = icmp sge i32 %y, 16
  br i1 %yd, label %run_modes, label %fx_loop

fx_loop:
  %x = phi i32 [ 0, %fy_loop ], [ %x1, %fx_loop ]
  %xm7 = and i32 %x, 7
  %ym7 = and i32 %y, 7
  %x_or_y = or i32 %x, %y
  %x_and_y = and i32 %x, %y
  %ee_bit = and i32 %x_or_y, 1
  %is_ee = icmp eq i32 %ee_bit, 0
  %oo_bit = and i32 %x_and_y, 1
  %is_oo = icmp ne i32 %oo_bit, 0
  %q1_ee = zext i1 %is_ee to i32
  %q1_oo = zext i1 %is_oo to i32
  %q3_ee = select i1 %is_ee, i32 3, i32 0

  ; R = 16*(x&7) + 8*(y&7) + 40 + q1_ee
  %r0 = shl i32 %xm7, 4
  %r1 = shl i32 %ym7, 3
  %r2 = add i32 %r0, %r1
  %r3 = add i32 %r2, 40
  %ri = add i32 %r3, %q1_ee

  ; G = 200 - 8*x + 4*(y&7) + q1_oo
  %g0 = shl i32 %x, 3
  %g1 = sub i32 200, %g0
  %g2 = shl i32 %ym7, 2
  %g3 = add i32 %g1, %g2
  %gi = add i32 %g3, %q1_oo

  ; B = 64 + 8*y + 4*(15-x) + q3_ee
  %b0 = shl i32 %y, 3
  %b1 = add i32 64, %b0
  %b2 = sub i32 15, %x
  %b3 = shl i32 %b2, 2
  %b4 = add i32 %b1, %b3
  %bi = add i32 %b4, %q3_ee

  %rb = trunc i32 %ri to i8
  %gb = trunc i32 %gi to i8
  %bb = trunc i32 %bi to i8
  %rf0 = sitofp i32 %ri to float
  %gf0 = sitofp i32 %gi to float
  %bf0 = sitofp i32 %bi to float
  %rf = fdiv float %rf0, 255.0
  %gf = fdiv float %gf0, 255.0
  %bf = fdiv float %bf0, 255.0

  %y16 = shl i32 %y, 4
  %px = add i32 %y16, %x
  %px64 = zext i32 %px to i64
  %o0 = mul i64 %px64, 3
  %o1 = add i64 %o0, 1
  %o2 = add i64 %o0, 2
  %up0 = getelementptr i8, ptr %pu, i64 %o0
  %up1 = getelementptr i8, ptr %pu, i64 %o1
  %up2 = getelementptr i8, ptr %pu, i64 %o2
  store i8 %rb, ptr %up0, align 1
  store i8 %gb, ptr %up1, align 1
  store i8 %bb, ptr %up2, align 1
  %fp0 = getelementptr float, ptr %pf, i64 %o0
  %fp1 = getelementptr float, ptr %pf, i64 %o1
  %fp2 = getelementptr float, ptr %pf, i64 %o2
  store float %rf, ptr %fp0, align 4
  store float %gf, ptr %fp1, align 4
  store float %bf, ptr %fp2, align 4

  %x1 = add i32 %x, 1
  %xm = icmp slt i32 %x1, 16
  br i1 %xm, label %fx_loop, label %fy_next

fy_next:
  %y1 = add i32 %y, 1
  br label %fy_loop

run_modes:
  ; 1. Point (0, Repeat): full pyramid (n_levels == 5), fmt==0, enc==0, err < 1e-3 at top LOD
  %mp_u = call i32 @lml_mipmap_init(ptr %mm_u, ptr %src_u8, i32 2, i32 0, float 8.0)
  %mp_r = call i32 @lml_mipmap_init(ptr %mm_r, ptr %src_f32, i32 2, i32 0, float 8.0)
  %mp_st = call i1 @mip_check_storage(ptr %mm_u, i32 5, i32 3, i32 0, i32 0)
  %mp_cmp = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float 1.0, float 0.0, float 0.0, float 1.0, float f0x3A83126F)
  call void @lml_mipmap_free(ptr %mm_u)
  call void @lml_mipmap_free(ptr %mm_r)
  %p0 = icmp ne i32 %mp_u, 0
  %p1 = icmp ne i32 %mp_r, 0
  %p2 = and i1 %p0, %p1
  %p3 = and i1 %p2, %mp_st
  %pok = and i1 %p3, %mp_cmp
  br i1 %pok, label %run_bilerp, label %fail_free

run_bilerp:
  ; 2. Bilinear (1, Repeat & Clamp): full pyramid (n_levels == 5), fmt==0, enc==0
  %mb_u = call i32 @lml_mipmap_init(ptr %mm_u, ptr %src_u8, i32 2, i32 1, float 8.0)
  %mb_r = call i32 @lml_mipmap_init(ptr %mm_r, ptr %src_f32, i32 2, i32 1, float 8.0)
  %mb_st = call i1 @mip_check_storage(ptr %mm_u, i32 5, i32 3, i32 0, i32 0)
  %mb_cmp = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float 1.0, float 0.0, float 0.0, float 1.0, float f0x3A83126F)
  call void @lml_mipmap_free(ptr %mm_u)
  call void @lml_mipmap_free(ptr %mm_r)

  %mbc_u = call i32 @lml_mipmap_init(ptr %mm_u, ptr %src_u8, i32 1, i32 1, float 8.0)
  %mbc_r = call i32 @lml_mipmap_init(ptr %mm_r, ptr %src_f32, i32 1, i32 1, float 8.0)
  %mbc_cmp = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float 0.0, float 0.0, float 0.0, float 0.0, float f0x3727C5AC)
  call void @lml_mipmap_free(ptr %mm_u)
  call void @lml_mipmap_free(ptr %mm_r)

  %mb0 = icmp ne i32 %mb_u, 0
  %mb1 = icmp ne i32 %mb_r, 0
  %mb2 = icmp ne i32 %mbc_u, 0
  %mb3 = icmp ne i32 %mbc_r, 0
  %mba = and i1 %mb0, %mb1
  %mbb = and i1 %mb2, %mb3
  %mbc = and i1 %mb_st, %mb_cmp
  %mbab = and i1 %mba, %mbb
  %mbcc = and i1 %mbc, %mbc_cmp
  %bok = and i1 %mbab, %mbcc
  br i1 %bok, label %run_trilin, label %fail_free

run_trilin:
  ; 3. Trilinear (2, Repeat): n_levels == 5 (all fmt==0, enc==0), err < 1e-3 across all LODs
  %mt_u = call i32 @lml_mipmap_init(ptr %mm_u, ptr %src_u8, i32 2, i32 2, float 8.0)
  %mt_r = call i32 @lml_mipmap_init(ptr %mm_r, ptr %src_f32, i32 2, i32 2, float 8.0)
  %mt_st = call i1 @mip_check_storage(ptr %mm_u, i32 5, i32 3, i32 0, i32 0)
  %mt_c0 = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float f0x3D000000, float 0.0, float 0.0, float f0x3D000000, float f0x3727C5AC) ; lvl0 < 1e-5
  %mt_c1 = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float f0x3E000000, float 0.0, float 0.0, float f0x3E000000, float f0x3A83126F) ; mid < 1e-3
  %mt_c2 = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float 1.0, float 0.0, float 0.0, float 1.0, float f0x3A83126F) ; top < 1e-3
  call void @lml_mipmap_free(ptr %mm_u)
  call void @lml_mipmap_free(ptr %mm_r)
  %t0 = icmp ne i32 %mt_u, 0
  %t1 = icmp ne i32 %mt_r, 0
  %t2 = and i1 %t0, %t1
  %t3 = and i1 %mt_st, %mt_c0
  %t4 = and i1 %mt_c1, %mt_c2
  %t23 = and i1 %t2, %t3
  %tok = and i1 %t23, %t4
  br i1 %tok, label %run_ewa, label %fail_free

run_ewa:
  ; 4. EWA (3, Repeat & Clamp): n_levels == 5 (all fmt==0, enc==0), err < 1e-3
  %me_u = call i32 @lml_mipmap_init(ptr %mm_u, ptr %src_u8, i32 2, i32 3, float 8.0)
  %me_r = call i32 @lml_mipmap_init(ptr %mm_r, ptr %src_f32, i32 2, i32 3, float 8.0)
  %me_st = call i1 @mip_check_storage(ptr %mm_u, i32 5, i32 3, i32 0, i32 0)
  %me_c0 = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float f0x3E000000, float 0.0, float 0.0, float f0x3E000000, float f0x3A83126F) ; iso < 1e-3
  %me_c1 = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float f0x3D000000, float 0.0, float 0.0, float 0.25, float f0x3A83126F) ; aniso < 1e-3
  %me_c2 = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float 0.5, float f0x3E000000, float f0x3D000000, float f0x3D800000, float f0x3A83126F) ; rotated aniso < 1e-3
  call void @lml_mipmap_free(ptr %mm_u)
  call void @lml_mipmap_free(ptr %mm_r)

  %mec_u = call i32 @lml_mipmap_init(ptr %mm_u, ptr %src_u8, i32 1, i32 3, float 8.0)
  %mec_r = call i32 @lml_mipmap_init(ptr %mm_r, ptr %src_f32, i32 1, i32 3, float 8.0)
  %mec_c = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float f0x3D800000, float f0x3D000000, float 0.0, float f0x3E400000, float f0x3A83126F)
  call void @lml_mipmap_free(ptr %mm_u)
  call void @lml_mipmap_free(ptr %mm_r)

  ; 5. Explicitly verify constant 128 decodes linearly (128/255 = 0.5019608), NOT sRGB (~0.21586)
  %m128 = call i32 @lml_mipmap_init(ptr %mm_u, ptr %src_128, i32 2, i32 3, float 8.0)
  %c128 = call { float, float, float } @lml_mipmap_lookup_rgb(ptr %mm_u, float 0.5, float 0.5, float f0x3E000000, float 0.0, float 0.0, float f0x3E000000)
  call void @lml_mipmap_free(ptr %mm_u)
  %r128 = extractvalue { float, float, float } %c128, 0
  %k128 = call i1 @img_near(float %r128, float f0x3F008081, float f0x3727C5AC) ; 128/255 +- 1e-5

  call void @lml_img_free(ptr %src_u8)
  call void @lml_img_free(ptr %src_f32)
  call void @lml_img_free(ptr %src_128)

  %e0 = icmp ne i32 %me_u, 0
  %e1 = icmp ne i32 %me_r, 0
  %e2 = icmp ne i32 %mec_u, 0
  %e3 = icmp ne i32 %mec_r, 0
  %e4 = icmp ne i32 %m128, 0
  %ea = and i1 %e0, %e1
  %eb = and i1 %e2, %e3
  %ec = and i1 %me_st, %me_c0
  %ed = and i1 %me_c1, %me_c2
  %ee_f = and i1 %mec_c, %e4
  %eab = and i1 %ea, %eb
  %ecd = and i1 %ec, %ed
  %efg = and i1 %ee_f, %k128
  %e14 = and i1 %eab, %ecd
  %eok = and i1 %e14, %efg
  %res = zext i1 %eok to i32
  ret i32 %res

fail_free:
  call void @lml_img_free(ptr %src_u8)
  call void @lml_img_free(ptr %src_f32)
  call void @lml_img_free(ptr %src_128)
  ret i32 0
}

; Verify 4-ch U8 Linear (kept & opaque-stripped) and NPOT 6x6->8x8 resampling (Repeat/Clamp/Octahedral)
define internal i32 @test_mipmap_u8_linear_4ch_npot() nounwind {
entry:
  %src4_u = alloca %struct.LmlImage, align 8
  %src4_f = alloca %struct.LmlImage, align 8
  %src4_op = alloca %struct.LmlImage, align 8
  %npot_u = alloca %struct.LmlImage, align 8
  %npot_f = alloca %struct.LmlImage, align 8
  %mm_u = alloca %struct.LmlMIPMap, align 8
  %mm_r = alloca %struct.LmlMIPMap, align 8

  %i0 = call i32 @lml_img_init(ptr %src4_u, i32 16, i32 16, i32 4, i32 0, i32 0)
  %i1 = call i32 @lml_img_init(ptr %src4_f, i32 16, i32 16, i32 4, i32 2, i32 0)
  %i2 = call i32 @lml_img_init(ptr %src4_op, i32 8, i32 8, i32 4, i32 0, i32 0)
  %i3 = call i32 @lml_img_init(ptr %npot_u, i32 6, i32 6, i32 3, i32 0, i32 0)
  %i4 = call i32 @lml_img_init(ptr %npot_f, i32 6, i32 6, i32 3, i32 2, i32 0)
  %b0 = icmp ne i32 %i0, 0
  %b1 = icmp ne i32 %i1, 0
  %b2 = icmp ne i32 %i2, 0
  %b3 = icmp ne i32 %i3, 0
  %b4 = icmp ne i32 %i4, 0
  %ba = and i1 %b0, %b1
  %bb = and i1 %b2, %b3
  %bab = and i1 %ba, %bb
  %ball = and i1 %bab, %b4
  br i1 %ball, label %fill4_prep, label %fail_free

fill4_prep:
  %p4u_p = getelementptr %struct.LmlImage, ptr %src4_u, i64 0, i32 6
  %p4f_p = getelementptr %struct.LmlImage, ptr %src4_f, i64 0, i32 6
  %p4o_p = getelementptr %struct.LmlImage, ptr %src4_op, i64 0, i32 6
  %pnu_p = getelementptr %struct.LmlImage, ptr %npot_u, i64 0, i32 6
  %pnf_p = getelementptr %struct.LmlImage, ptr %npot_f, i64 0, i32 6
  %p4u = load ptr, ptr %p4u_p, align 8
  %p4f = load ptr, ptr %p4f_p, align 8
  %p4o = load ptr, ptr %p4o_p, align 8
  %pnu = load ptr, ptr %pnu_p, align 8
  %pnf = load ptr, ptr %pnf_p, align 8
  br label %f4y_loop

f4y_loop:
  %y = phi i32 [ 0, %fill4_prep ], [ %y1, %f4y_next ]
  %yd = icmp sge i32 %y, 16
  br i1 %yd, label %fill_op, label %f4x_loop

f4x_loop:
  %x = phi i32 [ 0, %f4y_loop ], [ %x1, %f4x_loop ]
  %r_sh = shl i32 %x, 3
  %rv = add i32 40, %r_sh
  %g_sh = shl i32 %y, 3
  %gv = add i32 32, %g_sh
  %b_sh = add i32 %x, %y
  %b_sh2 = shl i32 %b_sh, 2
  %bv = add i32 64, %b_sh2
  %ax = shl i32 %x, 3
  %ay0 = sub i32 15, %y
  %ay = shl i32 %ay0, 2
  %a0 = add i32 20, %ax
  %av = add i32 %a0, %ay

  %rb = trunc i32 %rv to i8
  %gb = trunc i32 %gv to i8
  %bb_v = trunc i32 %bv to i8
  %ab = trunc i32 %av to i8
  %rf0 = sitofp i32 %rv to float
  %gf0 = sitofp i32 %gv to float
  %bf0 = sitofp i32 %bv to float
  %af0 = sitofp i32 %av to float
  %rf = fdiv float %rf0, 255.0
  %gf = fdiv float %gf0, 255.0
  %bf = fdiv float %bf0, 255.0
  %af = fdiv float %af0, 255.0

  %y16 = shl i32 %y, 4
  %px = add i32 %y16, %x
  %px64 = zext i32 %px to i64
  %o0 = shl i64 %px64, 2
  %o1 = or i64 %o0, 1
  %o2 = or i64 %o0, 2
  %o3 = or i64 %o0, 3
  %u0 = getelementptr i8, ptr %p4u, i64 %o0
  %u1 = getelementptr i8, ptr %p4u, i64 %o1
  %u2 = getelementptr i8, ptr %p4u, i64 %o2
  %u3 = getelementptr i8, ptr %p4u, i64 %o3
  store i8 %rb, ptr %u0, align 1
  store i8 %gb, ptr %u1, align 1
  store i8 %bb_v, ptr %u2, align 1
  store i8 %ab, ptr %u3, align 1
  %f0 = getelementptr float, ptr %p4f, i64 %o0
  %f1 = getelementptr float, ptr %p4f, i64 %o1
  %f2 = getelementptr float, ptr %p4f, i64 %o2
  %f3 = getelementptr float, ptr %p4f, i64 %o3
  store float %rf, ptr %f0, align 4
  store float %gf, ptr %f1, align 4
  store float %bf, ptr %f2, align 4
  store float %af, ptr %f3, align 4

  %x1 = add i32 %x, 1
  %xm = icmp slt i32 %x1, 16
  br i1 %xm, label %f4x_loop, label %f4y_next

f4y_next:
  %y1 = add i32 %y, 1
  br label %f4y_loop

fill_op:
  ; 8x8 all-opaque 4-ch U8 Linear: R=64, G=128, B=192, A=255
  br label %op_loop
op_loop:
  %oi = phi i64 [ 0, %fill_op ], [ %oi1, %op_loop ]
  %oo0 = shl i64 %oi, 2
  %oo1 = or i64 %oo0, 1
  %oo2 = or i64 %oo0, 2
  %oo3 = or i64 %oo0, 3
  %op0 = getelementptr i8, ptr %p4o, i64 %oo0
  %op1 = getelementptr i8, ptr %p4o, i64 %oo1
  %op2 = getelementptr i8, ptr %p4o, i64 %oo2
  %op3 = getelementptr i8, ptr %p4o, i64 %oo3
  store i8 64, ptr %op0, align 1
  store i8 -128, ptr %op1, align 1
  store i8 -64, ptr %op2, align 1
  store i8 -1, ptr %op3, align 1
  %oi1 = add i64 %oi, 1
  %om = icmp slt i64 %oi1, 64
  br i1 %om, label %op_loop, label %fill_npot

fill_npot:
  ; 6x6 NPOT 3-ch U8 Linear & Float32 Linear
  br label %ny_loop
ny_loop:
  %ny = phi i32 [ 0, %fill_npot ], [ %ny1, %ny_next ]
  %nyd = icmp sge i32 %ny, 6
  br i1 %nyd, label %chk_4ch, label %nx_loop
nx_loop:
  %nx = phi i32 [ 0, %ny_loop ], [ %nx1, %nx_loop ]
  %nr0 = mul i32 %nx, 36
  %nrv = add i32 30, %nr0
  %ng0 = mul i32 %ny, 36
  %ngv = add i32 25, %ng0
  %nb0 = add i32 %nx, %ny
  %nb1 = mul i32 %nb0, 16
  %nbv = add i32 40, %nb1
  %nrb = trunc i32 %nrv to i8
  %ngb = trunc i32 %ngv to i8
  %nbb = trunc i32 %nbv to i8
  %nrf0 = sitofp i32 %nrv to float
  %ngf0 = sitofp i32 %ngv to float
  %nbf0 = sitofp i32 %nbv to float
  %nrf = fdiv float %nrf0, 255.0
  %ngf = fdiv float %ngf0, 255.0
  %nbf = fdiv float %nbf0, 255.0
  %ny6 = mul i32 %ny, 6
  %npx = add i32 %ny6, %nx
  %npx64 = zext i32 %npx to i64
  %no0 = mul i64 %npx64, 3
  %no1 = add i64 %no0, 1
  %no2 = add i64 %no0, 2
  %nup0 = getelementptr i8, ptr %pnu, i64 %no0
  %nup1 = getelementptr i8, ptr %pnu, i64 %no1
  %nup2 = getelementptr i8, ptr %pnu, i64 %no2
  store i8 %nrb, ptr %nup0, align 1
  store i8 %ngb, ptr %nup1, align 1
  store i8 %nbb, ptr %nup2, align 1
  %nfp0 = getelementptr float, ptr %pnf, i64 %no0
  %nfp1 = getelementptr float, ptr %pnf, i64 %no1
  %nfp2 = getelementptr float, ptr %pnf, i64 %no2
  store float %nrf, ptr %nfp0, align 4
  store float %ngf, ptr %nfp1, align 4
  store float %nbf, ptr %nfp2, align 4
  %nx1 = add i32 %nx, 1
  %nxm = icmp slt i32 %nx1, 6
  br i1 %nxm, label %nx_loop, label %ny_next
ny_next:
  %ny1 = add i32 %ny, 1
  br label %ny_loop

chk_4ch:
  ; A. 4-ch non-opaque Bilinear (nl==5, ch==4, fmt==0, enc==0, tol 1e-3 at top LOD) + EWA (nl==5, ch==4, tol 1e-3)
  %m4b_u = call i32 @lml_mipmap_init(ptr %mm_u, ptr %src4_u, i32 2, i32 1, float 8.0)
  %m4b_r = call i32 @lml_mipmap_init(ptr %mm_r, ptr %src4_f, i32 2, i32 1, float 8.0)
  %m4b_st = call i1 @mip_check_storage(ptr %mm_u, i32 5, i32 4, i32 0, i32 0)
  %m4b_cmp = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float 1.0, float 0.0, float 0.0, float 1.0, float f0x3A83126F)
  call void @lml_mipmap_free(ptr %mm_u)
  call void @lml_mipmap_free(ptr %mm_r)

  %m4e_u = call i32 @lml_mipmap_init(ptr %mm_u, ptr %src4_u, i32 2, i32 3, float 8.0)
  %m4e_r = call i32 @lml_mipmap_init(ptr %mm_r, ptr %src4_f, i32 2, i32 3, float 8.0)
  %m4e_st = call i1 @mip_check_storage(ptr %mm_u, i32 5, i32 4, i32 0, i32 0)
  %m4e_cmp = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float f0x3E000000, float 0.0, float 0.0, float 0.25, float f0x3A83126F)
  call void @lml_mipmap_free(ptr %mm_u)
  call void @lml_mipmap_free(ptr %mm_r)

  %a_k0 = icmp ne i32 %m4b_u, 0
  %a_k1 = icmp ne i32 %m4b_r, 0
  %a_k2 = icmp ne i32 %m4e_u, 0
  %a_k3 = icmp ne i32 %m4e_r, 0
  %a_01 = and i1 %a_k0, %a_k1
  %a_23 = and i1 %a_k2, %a_k3
  %a_st = and i1 %m4b_st, %m4e_st
  %a_cm = and i1 %m4b_cmp, %m4e_cmp
  %a_ok0 = and i1 %a_01, %a_23
  %a_ok1 = and i1 %a_st, %a_cm
  %a_ok = and i1 %a_ok0, %a_ok1
  br i1 %a_ok, label %chk_strip, label %fail_free

chk_strip:
  ; B. 4-ch all-opaque alpha stripped to 3-ch, fmt==0, enc==0, nl==4 (full pyramid for Bilinear)
  ; Scalar lookup on stripped 4-ch opaque RGBA must still return alpha (1.0), not RGB average.
  %mop = call i32 @lml_mipmap_init(ptr %mm_u, ptr %src4_op, i32 2, i32 1, float 8.0)
  %mop_st = call i1 @mip_check_storage(ptr %mm_u, i32 4, i32 3, i32 0, i32 0)
  %cop = call { float, float, float } @lml_mipmap_lookup_rgb(ptr %mm_u, float 0.5, float 0.5, float 0.0, float 0.0, float 0.0, float 0.0)
  %sop = call float @lml_mipmap_lookup_scalar(ptr %mm_u, float 0.5, float 0.5, float 0.0, float 0.0, float 0.0, float 0.0)
  %sop32 = call float @lml_mipmap_lookup_scalar_f32(ptr %mm_u, float 0.5, float 0.5, float 0.0, float 0.0, float 0.0, float 0.0)
  call void @lml_mipmap_free(ptr %mm_u)
  %op_g = extractvalue { float, float, float } %cop, 1
  %op_gk = call i1 @img_near(float %op_g, float f0x3F008081, float f0x3727C5AC) ; 128/255 +- 1e-5
  %op_sk = call i1 @img_near(float %sop, float 1.0, float f0x3727C5AC)
  %op_s32k = call i1 @img_near(float %sop32, float 1.0, float f0x3727C5AC)
  %op_ok0 = icmp ne i32 %mop, 0
  %op_ok1 = and i1 %op_ok0, %mop_st
  %op_ok2 = and i1 %op_ok1, %op_gk
  %op_ok3 = and i1 %op_ok2, %op_sk
  %op_ok = and i1 %op_ok3, %op_s32k
  br i1 %op_ok, label %chk_npot, label %fail_free

chk_npot:
  ; C. NPOT 6x6 -> 8x8 U8 Linear resample under Repeat(2), Clamp(1), Octahedral(3)
  %mn2_u = call i32 @lml_mipmap_init(ptr %mm_u, ptr %npot_u, i32 2, i32 2, float 8.0)
  %mn2_r = call i32 @lml_mipmap_init(ptr %mm_r, ptr %npot_f, i32 2, i32 2, float 8.0)
  %mn2_st = call i1 @mip_check_storage(ptr %mm_u, i32 4, i32 3, i32 0, i32 0)
  %mn2_cmp = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float f0x3E000000, float 0.0, float 0.0, float f0x3E000000, float f0x3B83126F) ; < 0.004
  call void @lml_mipmap_free(ptr %mm_u)
  call void @lml_mipmap_free(ptr %mm_r)

  %mn3_u = call i32 @lml_mipmap_init(ptr %mm_u, ptr %npot_u, i32 3, i32 1, float 8.0)
  %mn3_r = call i32 @lml_mipmap_init(ptr %mm_r, ptr %npot_f, i32 3, i32 1, float 8.0)
  %mn3_st = call i1 @mip_check_storage(ptr %mm_u, i32 4, i32 3, i32 0, i32 0)
  %mn3_cmp = call i1 @mip_compare_grid(ptr %mm_u, ptr %mm_r, float 0.0, float 0.0, float 0.0, float 0.0, float f0x3B83126F) ; < 0.004
  call void @lml_mipmap_free(ptr %mm_u)
  call void @lml_mipmap_free(ptr %mm_r)

  call void @lml_img_free(ptr %src4_u)
  call void @lml_img_free(ptr %src4_f)
  call void @lml_img_free(ptr %src4_op)
  call void @lml_img_free(ptr %npot_u)
  call void @lml_img_free(ptr %npot_f)

  %n0 = icmp ne i32 %mn2_u, 0
  %n1 = icmp ne i32 %mn2_r, 0
  %n2 = icmp ne i32 %mn3_u, 0
  %n3 = icmp ne i32 %mn3_r, 0
  %na = and i1 %n0, %n1
  %nb = and i1 %n2, %n3
  %nc = and i1 %mn2_st, %mn2_cmp
  %nd = and i1 %mn3_st, %mn3_cmp
  %nab = and i1 %na, %nb
  %ncd = and i1 %nc, %nd
  %nok = and i1 %nab, %ncd
  %res = zext i1 %nok to i32
  ret i32 %res

fail_free:
  call void @lml_img_free(ptr %src4_u)
  call void @lml_img_free(ptr %src4_f)
  call void @lml_img_free(ptr %src4_op)
  call void @lml_img_free(ptr %npot_u)
  call void @lml_img_free(ptr %npot_f)
  ret i32 0
}

; Verify U8 sRGB regression (sRGB RGB + linear alpha) & n_levels == 1 vs > 1 across formats
define internal i32 @test_mipmap_srgb_and_n_levels() nounwind {
entry:
  %src_srgb = alloca %struct.LmlImage, align 8
  %src_f32 = alloca %struct.LmlImage, align 8
  %mm = alloca %struct.LmlMIPMap, align 8

  %i0 = call i32 @lml_img_init(ptr %src_srgb, i32 8, i32 8, i32 4, i32 0, i32 1)
  %i1 = call i32 @lml_img_init(ptr %src_f32, i32 8, i32 8, i32 3, i32 2, i32 0)
  %b0 = icmp ne i32 %i0, 0
  %b1 = icmp ne i32 %i1, 0
  %both = and i1 %b0, %b1
  br i1 %both, label %fill, label %fail_free

fill:
  %ps_p = getelementptr %struct.LmlImage, ptr %src_srgb, i64 0, i32 6
  %ps = load ptr, ptr %ps_p, align 8
  call void @llvm.memset.p0.i8.i64(ptr %ps, i8 -128, i64 256, i1 false) ; 128 in all RGBA channels

  ; U8 sRGB Point(0) -> full pyramid nl == 4, fmt == 0, enc == 1
  %ms0 = call i32 @lml_mipmap_init(ptr %mm, ptr %src_srgb, i32 2, i32 0, float 8.0)
  %ks0 = call i1 @mip_check_storage(ptr %mm, i32 4, i32 4, i32 0, i32 1)
  call void @lml_mipmap_free(ptr %mm)

  ; U8 sRGB Bilinear(1) -> full pyramid nl == 4, fmt == 0, enc == 1
  %ms1 = call i32 @lml_mipmap_init(ptr %mm, ptr %src_srgb, i32 2, i32 1, float 8.0)
  %ks1 = call i1 @mip_check_storage(ptr %mm, i32 4, i32 4, i32 0, i32 1)
  %c1 = call { float, float, float } @lml_mipmap_lookup_rgb(ptr %mm, float 0.5, float 0.5, float 0.0, float 0.0, float 0.0, float 0.0)
  %a1 = call float @lml_mipmap_lookup_scalar(ptr %mm, float 0.5, float 0.5, float 0.0, float 0.0, float 0.0, float 0.0)
  call void @lml_mipmap_free(ptr %mm)
  %r1 = extractvalue { float, float, float } %c1, 0
  %kr1 = call i1 @img_near(float %r1, float f0x3E5D0A89, float f0x3B83126F) ; sRGB(128/255) ~ 0.21586
  %ka1 = call i1 @img_near(float %a1, float f0x3F008081, float f0x3727C5AC) ; linear alpha 128/255 ~ 0.50196

  ; U8 sRGB Trilinear(2) & EWA(3) -> nl == 4, fmt == 0, enc == 1
  %ms2 = call i32 @lml_mipmap_init(ptr %mm, ptr %src_srgb, i32 2, i32 2, float 8.0)
  %ks2 = call i1 @mip_check_storage(ptr %mm, i32 4, i32 4, i32 0, i32 1)
  call void @lml_mipmap_free(ptr %mm)

  %ms3 = call i32 @lml_mipmap_init(ptr %mm, ptr %src_srgb, i32 2, i32 3, float 8.0)
  %ks3 = call i1 @mip_check_storage(ptr %mm, i32 4, i32 4, i32 0, i32 1)
  %c3 = call { float, float, float } @lml_mipmap_lookup_rgb(ptr %mm, float 0.5, float 0.5, float 0.25, float 0.0, float 0.0, float 0.25)
  %a3 = call float @lml_mipmap_lookup_scalar(ptr %mm, float 0.5, float 0.5, float 0.25, float 0.0, float 0.0, float 0.25)
  call void @lml_mipmap_free(ptr %mm)
  %r3 = extractvalue { float, float, float } %c3, 0
  %kr3 = call i1 @img_near(float %r3, float f0x3E5D0A89, float f0x3B83126F)
  %ka3 = call i1 @img_near(float %a3, float f0x3F008081, float f0x3A83126F)

  ; Float32 Point(0)/Bilinear(1)/Trilinear(2)/EWA(3) -> all nl == 4 + verify LOD selection on Bilinear
  %pf_p = getelementptr %struct.LmlImage, ptr %src_f32, i64 0, i32 6
  %pf = load ptr, ptr %pf_p, align 8
  ; Fill left half (x < 4) with 1.0, right half (x >= 4) with 0.0 -> lvl0 at u=0.25 is 1.0, top lvl (1x1) is 0.5
  call void @llvm.memset.p0.i8.i64(ptr %pf, i8 0, i64 768, i1 false)
  br label %f32_fill_y
f32_fill_y:
  %fy = phi i32 [ 0, %fill ], [ %fy1, %f32_fill_yn ]
  %fyd = icmp sge i32 %fy, 8
  br i1 %fyd, label %f32_modes, label %f32_fill_x
f32_fill_x:
  %fx = phi i32 [ 0, %f32_fill_y ], [ %fx1, %f32_fill_x ]
  %fidx0 = shl i32 %fy, 3
  %fidx1 = add i32 %fidx0, %fx
  %fidx64 = zext i32 %fidx1 to i64
  %fo0 = mul i64 %fidx64, 3
  %fp0 = getelementptr float, ptr %pf, i64 %fo0
  store float 1.0, ptr %fp0, align 4
  %fx1 = add i32 %fx, 1
  %fxm = icmp slt i32 %fx1, 4
  br i1 %fxm, label %f32_fill_x, label %f32_fill_yn
f32_fill_yn:
  %fy1 = add i32 %fy, 1
  br label %f32_fill_y
f32_modes:
  %mf0 = call i32 @lml_mipmap_init(ptr %mm, ptr %src_f32, i32 2, i32 0, float 8.0)
  %kf0 = call i1 @mip_check_storage(ptr %mm, i32 4, i32 3, i32 2, i32 0)
  %p_lo = call { float, float, float } @lml_mipmap_lookup_rgb(ptr %mm, float 0.25, float 0.5, float 0.0, float 0.0, float 0.0, float 0.0)
  %p_hi = call { float, float, float } @lml_mipmap_lookup_rgb(ptr %mm, float 0.25, float 0.5, float 1.0, float 0.0, float 0.0, float 1.0)
  call void @lml_mipmap_free(ptr %mm)
  %pr_lo = extractvalue { float, float, float } %p_lo, 0
  %pr_hi = extractvalue { float, float, float } %p_hi, 0
  %kp_lo = call i1 @img_near(float %pr_lo, float 1.0, float f0x3727C5AC)
  %kp_hi = call i1 @img_near(float %pr_hi, float 0.5, float f0x3727C5AC)

  %mf1 = call i32 @lml_mipmap_init(ptr %mm, ptr %src_f32, i32 2, i32 1, float 8.0)
  %kf1 = call i1 @mip_check_storage(ptr %mm, i32 4, i32 3, i32 2, i32 0)
  %b_lo = call { float, float, float } @lml_mipmap_lookup_rgb(ptr %mm, float 0.25, float 0.5, float 0.0, float 0.0, float 0.0, float 0.0)
  %b_hi = call { float, float, float } @lml_mipmap_lookup_rgb(ptr %mm, float 0.25, float 0.5, float 1.0, float 0.0, float 0.0, float 1.0)
  call void @lml_mipmap_free(ptr %mm)
  %br_lo = extractvalue { float, float, float } %b_lo, 0
  %br_hi = extractvalue { float, float, float } %b_hi, 0
  %kb_lo = call i1 @img_near(float %br_lo, float 1.0, float f0x3727C5AC)
  %kb_hi = call i1 @img_near(float %br_hi, float 0.5, float f0x3727C5AC)

  %mf2 = call i32 @lml_mipmap_init(ptr %mm, ptr %src_f32, i32 2, i32 2, float 8.0)
  %kf2 = call i1 @mip_check_storage(ptr %mm, i32 4, i32 3, i32 2, i32 0)
  call void @lml_mipmap_free(ptr %mm)
  %mf3 = call i32 @lml_mipmap_init(ptr %mm, ptr %src_f32, i32 2, i32 3, float 8.0)
  %kf3 = call i1 @mip_check_storage(ptr %mm, i32 4, i32 3, i32 2, i32 0)
  call void @lml_mipmap_free(ptr %mm)

  call void @lml_img_free(ptr %src_srgb)
  call void @lml_img_free(ptr %src_f32)

  %m_ok0 = and i32 %ms0, %ms1
  %m_ok1 = and i32 %ms2, %ms3
  %m_ok2 = and i32 %mf0, %mf1
  %m_ok3 = and i32 %mf2, %mf3
  %m_ok01 = and i32 %m_ok0, %m_ok1
  %m_ok23 = and i32 %m_ok2, %m_ok3
  %m_ok_all = and i32 %m_ok01, %m_ok23
  %m_ok_b = icmp ne i32 %m_ok_all, 0
  %k01 = and i1 %ks0, %ks1
  %k23 = and i1 %ks2, %ks3
  %k45 = and i1 %kr1, %ka1
  %k67 = and i1 %kr3, %ka3
  %k89 = and i1 %kf0, %kf1
  %kab = and i1 %kf2, %kf3
  %klod0 = and i1 %kp_lo, %kp_hi
  %klod1 = and i1 %kb_lo, %kb_hi
  %klod = and i1 %klod0, %klod1
  %p0 = and i1 %k01, %k23
  %p1 = and i1 %k45, %k67
  %p2 = and i1 %k89, %kab
  %p01 = and i1 %p0, %p1
  %p2m0 = and i1 %p2, %m_ok_b
  %p2m = and i1 %p2m0, %klod
  %ok = and i1 %p01, %p2m
  %res = zext i1 %ok to i32
  ret i32 %res

fail_free:
  call void @lml_img_free(ptr %src_srgb)
  call void @lml_img_free(ptr %src_f32)
  ret i32 0
}

define dso_local void @test_img_all() nounwind {
entry:
  %im = alloca %struct.LmlImage, align 8
  %im2 = alloca %struct.LmlImage, align 8
  %ox = alloca i32, align 4
  %oy = alloca i32, align 4

  ; Baseline codec roundtrips
  %rp = call i32 @check_roundtrip(i32 0, float f0x3CA3D70A) ; 0.02
  call void @lml_test_record(ptr @t_img_png, i32 %rp)

  %rq = call i32 @check_roundtrip(i32 1, float f0x3CA3D70A) ; 0.02
  call void @lml_test_record(ptr @t_img_qoi, i32 %rq)

  %rpf = call i32 @check_roundtrip(i32 2, float f0x3727C5AC) ; 1e-5
  %rhd = call i32 @check_roundtrip(i32 3, float f0x3CA3D70A) ; 0.02
  %ph_ok = and i32 %rpf, %rhd
  call void @lml_test_record(ptr @t_img_pfm_hdr, i32 %ph_ok)

  ; Invalid input & negative dimensions
  %b0 = call i32 @lml_img_decode(ptr @s_bad_magic, i64 7, ptr %im)
  %b1 = call i32 @lml_img_decode(ptr null, i64 0, ptr %im)
  %b2 = call i32 @lml_img_init(ptr %im, i32 -4, i32 4, i32 3, i32 2, i32 0)
  %b3 = call i32 @lml_img_init(ptr %im, i32 4, i32 4, i32 99, i32 2, i32 0)
  %g0 = icmp eq i32 %b0, 0
  %g1 = icmp eq i32 %b1, 0
  %g2 = icmp eq i32 %b2, 0
  %g3 = icmp eq i32 %b3, 0
  %ga = and i1 %g0, %g1
  %gb = and i1 %g2, %g3
  %gok = and i1 %ga, %gb
  %goki = zext i1 %gok to i32
  call void @lml_test_record(ptr @t_img_guard, i32 %goki)

  ; C1: 67-byte PNG 64-bit stride*h overflow PoC must fail cleanly
  %c1r = call i32 @lml_png_decode(ptr @c_png_c1_ovf, i64 67, ptr %im)
  %c1ok = icmp eq i32 %c1r, 0
  %c1i = zext i1 %c1ok to i32
  call void @lml_test_record(ptr @t_img_c1, i32 %c1i)

  ; C2: lml_img_init 64-bit multiplication overflow PoC must fail cleanly
  %c2a = call i32 @lml_img_init(ptr %im, i32 536838145, i32 536903681, i32 64, i32 0, i32 0)
  %c2_pixp = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 6
  %c2_pix = load ptr, ptr %c2_pixp, align 8
  %c2b = call i32 @lml_img_init(ptr %im, i32 536838145, i32 536903681, i32 16, i32 2, i32 0)
  %c2k0 = icmp eq i32 %c2a, 0
  %c2k1 = icmp eq ptr %c2_pix, null
  %c2k2 = icmp eq i32 %c2b, 0
  %c2ka = and i1 %c2k0, %c2k1
  %c2ok = and i1 %c2ka, %c2k2
  %c2i = zext i1 %c2ok to i32
  call void @lml_test_record(ptr @t_img_c2, i32 %c2i)

  ; H1 / XR-5: Bounded non-NUL slice parsing in PFM and HDR
  %h1a = call i32 @lml_pfm_decode(ptr @c_pfm_ws_only, i64 8, ptr %im)
  %h1b = call i32 @lml_pfm_decode(ptr @c_pfm_non_nul, i64 8, ptr %im)
  %h1c = call i32 @lml_pfm_decode(ptr @c_pfm_non_nul, i64 15, ptr %im)
  %h1d = call i32 @lml_hdr_decode(ptr @c_hdr_non_nul, i64 8, ptr %im)
  %h1e = call i32 @lml_hdr_decode(ptr @c_hdr_non_nul, i64 12, ptr %im)
  %h1f = call i32 @lml_hdr_decode(ptr @c_hdr_non_nul, i64 16, ptr %im)
  %h1k0 = icmp eq i32 %h1a, 0
  %h1k1 = icmp eq i32 %h1b, 0
  %h1k2 = icmp eq i32 %h1c, 0
  %h1k3 = icmp eq i32 %h1d, 0
  %h1k4 = icmp eq i32 %h1e, 0
  %h1k5 = icmp eq i32 %h1f, 0
  %h1ka = and i1 %h1k0, %h1k1
  %h1kb = and i1 %h1k2, %h1k3
  %h1kc = and i1 %h1k4, %h1k5
  %h1kab = and i1 %h1ka, %h1kb
  %h1ok = and i1 %h1kab, %h1kc
  %h1i = zext i1 %h1ok to i32
  call void @lml_test_record(ptr @t_img_h1, i32 %h1i)

  ; H2: Negative channel OOB guard & remap_coords w<=0/h<=0 no-SIGFPE guard
  %h2_init = call i32 @lml_img_init(ptr %im2, i32 2, i32 2, i32 3, i32 2, i32 0)
  call void @lml_img_set_channel(ptr %im2, i32 0, i32 0, i32 0, float 0.75)
  call void @lml_img_set_channel(ptr %im2, i32 0, i32 0, i32 -1, float 0.25)
  %h2_vneg1 = call float @lml_img_get_channel(ptr %im2, i32 0, i32 0, i32 -10000000, i32 1)
  %h2_vneg2 = call float @lml_img_get_channel(ptr %im2, i32 0, i32 0, i32 -1, i32 1)
  %h2_v0 = call float @lml_img_get_channel(ptr %im2, i32 0, i32 0, i32 0, i32 1)
  call void @lml_img_free(ptr %im2)
  %h2_vzero = call float @lml_img_get_channel(ptr %im2, i32 0, i32 0, i32 0, i32 2)
  %h2_rm0 = call i32 @lml_img_remap_coords(i32 5, i32 5, i32 0, i32 10, i32 2, ptr %ox, ptr %oy)
  %h2_rm1 = call i32 @lml_img_remap_coords(i32 5, i32 5, i32 10, i32 0, i32 1, ptr %ox, ptr %oy)
  %h2_rm2 = call i32 @lml_img_remap_coords(i32 5, i32 5, i32 4, i32 4, i32 2, ptr null, ptr %oy)
  %h2k0 = icmp ne i32 %h2_init, 0
  %h2k1 = fcmp oeq float %h2_vneg1, 0.0
  %h2k2 = fcmp oeq float %h2_vneg2, 0.0
  %h2k3 = fcmp oeq float %h2_v0, 0.75
  %h2k4 = fcmp oeq float %h2_vzero, 0.0
  %h2k5 = icmp eq i32 %h2_rm0, 0
  %h2k6 = icmp eq i32 %h2_rm1, 0
  %h2k7 = icmp eq i32 %h2_rm2, 0
  %h2a0 = and i1 %h2k0, %h2k1
  %h2a1 = and i1 %h2k2, %h2k3
  %h2a2 = and i1 %h2k4, %h2k5
  %h2a3 = and i1 %h2k6, %h2k7
  %h2b0 = and i1 %h2a0, %h2a1
  %h2b1 = and i1 %h2a2, %h2a3
  %h2ok = and i1 %h2b0, %h2b1
  %h2i = zext i1 %h2ok to i32
  call void @lml_test_record(ptr @t_img_h2, i32 %h2i)

  ; H3: RGBA alpha linear roundtrip (8-bit PNG/QOI, 16-bit PNG, U8 sRGB accessors)
  %h3r = call i32 @test_h3_alpha()
  call void @lml_test_record(ptr @t_img_h3, i32 %h3r)

  %img_dispatch_null = call i32 @test_dispatch_null()
  call void @lml_test_record(ptr @t_img_dispatch_null, i32 %img_dispatch_null)
  %gray1 = call i32 @check_decode(ptr @lml_png_decode, ptr @png_gray1, i64 68, ptr @gray1_pixels, i32 9, i32 1, i32 1, i32 0, i32 1, i64 9)
  call void @lml_test_record(ptr @t_gray1, i32 %gray1)
  %png_lowbit_trns = call i32 @check_decode(ptr @lml_png_decode, ptr @png_lowbit_trns, i64 81, ptr @png_lowbit_trns_pixels, i32 4, i32 1, i32 4, i32 0, i32 1, i64 16)
  call void @lml_test_record(ptr @t_png_lowbit_trns, i32 %png_lowbit_trns)
  %png_up_avg_linear_multi = call i32 @check_decode(ptr @lml_png_decode, ptr @png_up_avg_linear_multi, i64 157, ptr @png_up_avg_linear_multi_pixels, i32 33, i32 3, i32 1, i32 0, i32 0, i64 99)
  call void @lml_test_record(ptr @t_png_up_avg_linear_multi, i32 %png_up_avg_linear_multi)
  %png_adam7 = call i32 @check_decode(ptr @lml_png_decode, ptr @png_adam7, i64 164, ptr @png_adam7_pixels, i32 9, i32 9, i32 1, i32 0, i32 1, i64 81)
  call void @lml_test_record(ptr @t_png_adam7, i32 %png_adam7)
  %qoi_diff_luma = call i32 @check_decode(ptr @lml_qoi_decode, ptr @qoi_diff_luma, i64 25, ptr @qoi_diff_luma_pixels, i32 2, i32 1, i32 3, i32 0, i32 0, i64 6)
  call void @lml_test_record(ptr @t_qoi_diff_luma, i32 %qoi_diff_luma)
  %pfm_scale_cr = call i32 @check_decode(ptr @lml_pfm_decode, ptr @pfm_scale_cr, i64 16, ptr @pfm_scale_cr_pixels, i32 1, i32 1, i32 1, i32 2, i32 0, i64 4)
  call void @lml_test_record(ptr @t_pfm_scale_cr, i32 %pfm_scale_cr)
  %qoi_linear = call i32 @test_qoi_linear()
  call void @lml_test_record(ptr @t_qoi_linear, i32 %qoi_linear)
  %img_validation = call i32 @test_img_validation()
  call void @lml_test_record(ptr @t_img_validation, i32 %img_validation)
  %hooks = call i32 @test_image_hooks()
  call void @lml_test_record(ptr @t_hooks, i32 %hooks)
  %order = call i32 @test_dwa_order()
  call void @lml_test_record(ptr @t_dwa_sort, i32 %order)
  %units = call i32 @test_decode_units()
  call void @lml_test_record(ptr @t_decode_units, i32 %units)
  %owned = call i32 @test_interleaved()
  call void @lml_test_record(ptr @t_interleaved, i32 %owned)
  %exr_half = call i32 @test_exr_half()
  call void @lml_test_record(ptr @t_exr_half, i32 %exr_half)
  %imgproc_mip_edges = call i32 @test_imgproc_mip_edges()
  call void @lml_test_record(ptr @t_imgproc_mip_edges, i32 %imgproc_mip_edges)
  %flip_y = call i32 @test_flip_y_inplace()
  call void @lml_test_record(ptr @t_flip_y, i32 %flip_y)
  %imgproc_flip = call i32 @test_imgproc_flip()
  call void @lml_test_record(ptr @t_imgproc_flip, i32 %imgproc_flip)

  ; H4: Direct encoder metadata and output argument guards
  %h4r = call i32 @test_h4_encoders()
  call void @lml_test_record(ptr @t_img_h4, i32 %h4r)
  call void @test_exr_transforms()
  ; H5: QOI & HDR error-path cleanup (must free out_img and zero pixels ptr)
  %h5_pixp = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 6
  %h5_q = call i32 @lml_qoi_decode(ptr @c_qoi_trunc, i64 26, ptr %im)
  %h5_qp = load ptr, ptr %h5_pixp, align 8
  %h5_h = call i32 @lml_hdr_decode(ptr @c_hdr_trunc, i64 61, ptr %im)
  %h5_hp = load ptr, ptr %h5_pixp, align 8
  %h5k0 = icmp eq i32 %h5_q, 0
  %h5k1 = icmp eq ptr %h5_qp, null
  %h5k2 = icmp eq i32 %h5_h, 0
  %h5k3 = icmp eq ptr %h5_hp, null
  %h5a0 = and i1 %h5k0, %h5k1
  %h5a1 = and i1 %h5k2, %h5k3
  %h5ok = and i1 %h5a0, %h5a1
  %h5i = zext i1 %h5ok to i32
  call void @lml_test_record(ptr @t_img_h5, i32 %h5i)

  ; H8: HDR >= 2^127 / +Inf bright clamp, wide scanline w=32896, and valid RLE
  %h8r = call i32 @test_h8_hdr()
  call void @lml_test_record(ptr @t_img_h8, i32 %h8r)

  ; M1 / L2: PNG bad filter, short zlib, bad IHDR len, CRC32 check, and tRNS
  %m1p = call i32 @test_m1_l2_png()
  call void @lml_test_record(ptr @t_img_m1_png, i32 %m1p)

  ; M1: QOI bad end marker, PFM CRLF & big-endian, HDR CRLF
  %m1m = call i32 @test_m1_qoi_pfm_hdr()
  call void @lml_test_record(ptr @t_img_m1_misc, i32 %m1m)

  ; Audit regressions: EXT-H1, EXT-M1, EXT-M4, EXT-M9, EXT-L1, EXT-L7
  %eh1 = call i32 @test_ext_h1_oom()
  call void @lml_test_record(ptr @t_img_ext_h1, i32 %eh1)
  %em1 = call i32 @test_ext_m1_qoi_run()
  call void @lml_test_record(ptr @t_img_ext_m1, i32 %em1)
  %em4 = call i32 @test_ext_m4_png_ct4()
  call void @lml_test_record(ptr @t_img_ext_m4, i32 %em4)
  %em9 = call i32 @test_ext_m9_hdr()
  call void @lml_test_record(ptr @t_img_ext_m9, i32 %em9)
  %el17 = call i32 @test_ext_l1_l7()
  call void @lml_test_record(ptr @t_img_ext_l1_l7, i32 %el17)

  ; Verify 256-entry U8 sRGB LUT matches @lml_srgb_to_linear within four ULPs
  %slut = call i32 @test_srgb_u8_lut()
  call void @lml_test_record(ptr @t_img_srgb_lut, i32 %slut)

  ; Verify 16-bit SIMD Paeth RGB/RGBA/tRNS tie-breaking and 0/255 wraparound
  %p16 = call i32 @test_png_paeth16_tie_wrap()
  call void @lml_test_record(ptr @t_img_paeth16, i32 %p16)

  ; Verify MIPMap Compact U8 Linear (1-ch, 3-ch, 4-ch, NPOT) & Single-Level Point/Bilinear
  %m1 = call i32 @test_mipmap_u8_linear_1ch()
  call void @lml_test_record(ptr @t_mip_u8l_1ch, i32 %m1)
  %m3 = call i32 @test_mipmap_u8_linear_3ch()
  call void @lml_test_record(ptr @t_mip_u8l_3ch, i32 %m3)
  %m4 = call i32 @test_mipmap_u8_linear_4ch_npot()
  call void @lml_test_record(ptr @t_mip_u8l_4ch, i32 %m4)
  %resize = call i32 @test_resize()
  call void @lml_test_record(ptr @t_resize, i32 %resize)
  call void @test_half_storage()
  %oct = call i32 @test_oct_wrap()
  call void @lml_test_record(ptr @t_oct_wrap, i32 %oct)
  %f32_bilerp = call i32 @test_bilerp_f32()
  call void @lml_test_record(ptr @t_bilerp_f32, i32 %f32_bilerp)
  %fp32_ewa = call i32 @test_fp32_ewa()
  call void @lml_test_record(ptr @t_fp32_ewa, i32 %fp32_ewa)
  %exr_metadata = call i32 @test_exr_metadata()
  call void @lml_test_record(ptr @t_exr_metadata, i32 %exr_metadata)
  %color = call i32 @test_color()
  call void @lml_test_record(ptr @t_color, i32 %color)
  %ms = call i32 @test_mipmap_srgb_and_n_levels()
  call void @lml_test_record(ptr @t_mip_srgb_nl, i32 %ms)
  %flin = call i32 @test_png_force_linear()
  call void @lml_test_record(ptr @t_png_force_lin, i32 %flin)
  %sga = call i32 @test_png_ga_srgb()
  call void @lml_test_record(ptr @t_ga_srgb, i32 %sga)
  %pga = call i32 @test_png_ga_encode()
  call void @lml_test_record(ptr @t_png_ga_enc, i32 %pga)
  %exr_dt = call i32 @test_exr_dwa_and_tiles()
  call void @lml_test_record(ptr @t_exr_dwa_tiles, i32 %exr_dt)
  ret void
}

define internal i32 @test_png_paeth16_tie_wrap() nounwind {
entry:
  %im = alloca %struct.LmlImage, align 8
  %wp = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 0
  %hp = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 1
  %cp = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 2
  %pp = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 6
  %np = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 7

  ; 1. 17x4 8-bit RGB Paeth (direct backward compaction; 7 SIMD 2-pixel iters + 2 tail pixels)
  %ok1 = call i32 @lml_png_decode(ptr @c_png_paeth_rgb, i64 249, ptr %im)
  %is_ok1 = icmp ne i32 %ok1, 0
  br i1 %is_ok1, label %chk1, label %fail

chk1:
  %w1 = load i32, ptr %wp, align 4
  %h1 = load i32, ptr %hp, align 4
  %c1 = load i32, ptr %cp, align 4
  %p1 = load ptr, ptr %pp, align 8
  %n1 = load i64, ptr %np, align 8
  %crc1 = call i32 @lml_crc32(ptr %p1, i64 %n1, i32 0)
  call void @lml_img_free(ptr %im)
  %k1a = icmp eq i32 %w1, 17
  %k1b = icmp eq i32 %h1, 4
  %k1c = icmp eq i32 %c1, 3
  %k1d = icmp eq i64 %n1, 204
  %k1e = icmp eq i32 %crc1, 2056864457
  %k1_01 = and i1 %k1a, %k1b
  %k1_23 = and i1 %k1c, %k1d
  %k1_03 = and i1 %k1_01, %k1_23
  %k1_ok = and i1 %k1_03, %k1e
  br i1 %k1_ok, label %step2, label %fail

step2:
  ; 2. 18x4 8-bit RGBA Paeth (direct backward compaction; 8 SIMD 2-pixel iters + 1 tail pixel)
  %ok2 = call i32 @lml_png_decode(ptr @c_png_paeth_rgba, i64 315, ptr %im)
  %is_ok2 = icmp ne i32 %ok2, 0
  br i1 %is_ok2, label %chk2, label %fail

chk2:
  %w2 = load i32, ptr %wp, align 4
  %h2 = load i32, ptr %hp, align 4
  %c2 = load i32, ptr %cp, align 4
  %p2 = load ptr, ptr %pp, align 8
  %n2 = load i64, ptr %np, align 8
  %crc2 = call i32 @lml_crc32(ptr %p2, i64 %n2, i32 0)
  call void @lml_img_free(ptr %im)
  %k2a = icmp eq i32 %w2, 18
  %k2b = icmp eq i32 %h2, 4
  %k2c = icmp eq i32 %c2, 4
  %k2d = icmp eq i64 %n2, 288
  %k2e = icmp eq i32 %crc2, -689427822
  %k2_01 = and i1 %k2a, %k2b
  %k2_23 = and i1 %k2c, %k2d
  %k2_03 = and i1 %k2_01, %k2_23
  %k2_ok = and i1 %k2_03, %k2e
  br i1 %k2_ok, label %step3, label %fail

step3:
  ; 3. 17x4 8-bit RGB+tRNS Paeth (non-direct in-place dst==src unfilter + tRNS alpha expansion)
  %ok3 = call i32 @lml_png_decode(ptr @c_png_paeth_rgb_trns, i64 267, ptr %im)
  %is_ok3 = icmp ne i32 %ok3, 0
  br i1 %is_ok3, label %chk3, label %fail

chk3:
  %w3 = load i32, ptr %wp, align 4
  %h3 = load i32, ptr %hp, align 4
  %c3 = load i32, ptr %cp, align 4
  %p3 = load ptr, ptr %pp, align 8
  %n3 = load i64, ptr %np, align 8
  %crc3 = call i32 @lml_crc32(ptr %p3, i64 %n3, i32 0)
  call void @lml_img_free(ptr %im)
  %k3a = icmp eq i32 %w3, 17
  %k3b = icmp eq i32 %h3, 4
  %k3c = icmp eq i32 %c3, 4
  %k3d = icmp eq i64 %n3, 272
  %k3e = icmp eq i32 %crc3, 42539032
  %k3_01 = and i1 %k3a, %k3b
  %k3_23 = and i1 %k3c, %k3d
  %k3_03 = and i1 %k3_01, %k3_23
  %k3_ok = and i1 %k3_03, %k3e
  %retv = zext i1 %k3_ok to i32
  ret i32 %retv

fail:
  ret i32 0
}

; Compare decoded storage including metadata before dereferencing any pixels.
define internal i32 @check_decode(ptr %decode, ptr %data, i64 %len, ptr captures(none) %expected, i32 %w, i32 %h, i32 %ch, i32 %fmt, i32 %enc, i64 %size) nounwind {
entry:
  %out = alloca %struct.LmlImage, align 8
  store %struct.LmlImage zeroinitializer, ptr %out, align 8
  %r = call i32 %decode(ptr %data, i64 %len, ptr %out)
  %v = call i32 @lml_img_validate(ptr %out)
  %valid = and i32 %r, %v
  %ok = icmp eq i32 %valid, 1
  br i1 %ok, label %layout, label %fail
layout:
  %im = load %struct.LmlImage, ptr %out, align 8
  %w0 = extractvalue %struct.LmlImage %im, 0
  %w1 = icmp eq i32 %w0, %w
  %wok = and i1 %ok, %w1
  %h0 = extractvalue %struct.LmlImage %im, 1
  %h1 = icmp eq i32 %h0, %h
  %hok = and i1 %wok, %h1
  %ch0 = extractvalue %struct.LmlImage %im, 2
  %ch1 = icmp eq i32 %ch0, %ch
  %chok = and i1 %hok, %ch1
  %fmt0 = extractvalue %struct.LmlImage %im, 3
  %fmt1 = icmp eq i32 %fmt0, %fmt
  %fmtok = and i1 %chok, %fmt1
  %enc0 = extractvalue %struct.LmlImage %im, 4
  %enc1 = icmp eq i32 %enc0, %enc
  %encok = and i1 %fmtok, %enc1
  %size0 = extractvalue %struct.LmlImage %im, 7
  %size1 = icmp eq i64 %size0, %size
  %sizeok = and i1 %encok, %size1
  %pixels = extractvalue %struct.LmlImage %im, 6
  br i1 %sizeok, label %compare, label %fail
compare:
  %i = phi i64 [ 0, %layout ], [ %next, %advance ]
  %p = getelementptr i8, ptr %pixels, i64 %i
  %q = getelementptr i8, ptr %expected, i64 %i
  %a = load i8, ptr %p, align 1
  %b = load i8, ptr %q, align 1
  %same = icmp eq i8 %a, %b
  br i1 %same, label %advance, label %fail
advance:
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %size
  br i1 %more, label %compare, label %finish
fail:
  br label %finish
finish:
  %rc = phi i32 [ 0, %fail ], [ 1, %advance ]
  call void @lml_img_free(ptr %out)
  ret i32 %rc
}
@t_img_dispatch_null = private constant [18 x i8] c"img/dispatch_null\00"

; Nine 1-bit grayscale samples cross the packed-byte boundary.
@png_gray1 = private constant [68 x i8] c"\89\50\4E\47\0D\0A\1A\0A\00\00\00\0D\49\48\44\52\00\00\00\09\00\00\00\01\01\00\00\00\00\24\B9\B9\D0\00\00\00\0B\49\44\41\54\78\9C\63\08\6D\00\00\01\2D\00\D6\48\AC\AB\55\00\00\00\00\49\45\4E\44\AE\42\60\82"
@gray1_pixels = private constant [9 x i8] c"\00\FF\00\FF\00\FF\00\FF\FF"
@t_gray1 = private constant [10 x i8] c"png/gray1\00"

; Packed gray 0,1,2,3. Only the low two bits of the tRNS key count.
@png_lowbit_trns = private constant [81 x i8] c"\89PNG\0D\0A\1A\0A\00\00\00\0DIHDR\00\00\00\04\00\00\00\01\02\00\00\00\00\96\E7H\B0\00\00\00\02tRNS\FF\FE\BF\B2\EFQ\00\00\00\0AIDATx\9Cc\90\06\00\00\1D\00\1C\8E\F4\F5!\00\00\00\00IEND\AEB`\82"
@png_lowbit_trns_pixels = private constant [16 x i8] c"\00\00\00\FFUUU\FF\AA\AA\AA\00\FF\FF\FF\FF"
@t_png_lowbit_trns = private constant [16 x i8] c"png/lowbit_trns\00"

; 33 bytes per row exercise vector blocks and a tail. Split the zlib header across IDATs.
@png_up_avg_linear_multi = private constant [157 x i8] c"\89PNG\0D\0A\1A\0A\00\00\00\0DIHDR\00\00\00!\00\00\00\03\08\00\00\00\008\EB9\8E\00\00\00\04gAMA\00\01\86\A01\E8\96_\00\00\00\01IDATxv\E6\84\E6\00\00\00\08IDAT\9Cc`\E0\95R7q^\BAh\12\00\00\003IDAT\F4\8B\CE(m\EA\9F\B3r\DB\E1\0Bw_}g\11\94\D3\B6p\0D\8A\CF\A9l\9B\BC\80\C9\9D\10`\CE\D6\82\81U \A0\85\0AV\ADZ\05\00\F0~ \A8\85e\E4<\00\00\00\00IEND\AEB`\82"
@png_up_avg_linear_multi_pixels = private constant [99 x i8] c"\00\0D\1A'4AN[hu\82\8F\9C\A9\B6\C3\D0\DD\EA\F7\04\11\1E+8ER_ly\86\93\A0GTan{\88\95\A2\AF\BC\C9\D6\E3\F0\FD\0A\17$1>KXer\7F\8C\99\A6\B3\C0\CD\DA\E7\8E\9B\A8\B5\C2\CF\DC\E9\F6\03\10\1D*7DQ^kx\85\92\9F\AC\B9\C6\D3\E0\ED\FA\07\14!."
@t_png_up_avg_linear_multi = private constant [24 x i8] c"png/up_avg_linear_multi\00"

; Adam7 with all seven passes nonempty. Raster order is 0..80.
@png_adam7 = private constant [164 x i8] c"\89PNG\0D\0A\1A\0A\00\00\00\0DIHDR\00\00\00\09\00\00\00\09\08\00\00\00\01\B2\FDiZ\00\00\00kIDATx\9C\05\C1\87\02\81\00\00@\C1g\93\11EdTVd\8F\CC\EC\9D\11\FF\FF5\EE \CA\E3G\907\8Dv\0F\7F\18\B3\C3\D3C\CA*\85\22\F3\E5z\B3\C3\17\08E\90sy\95f\CB\EA\B2X9[\DC\D7\E7KL\88'\92)1\9D\A1T\AEh\BAQ\AD\D5\E9\0F\86\A3\F1dj\CF\D8\1F\8E\A7\F3\E5z\BB\FF\01\1F\0A\0C\A9\D7\22\AD\A4\00\00\00\00IEND\AEB`\82"
@png_adam7_pixels = private constant [81 x i8] c"\00\01\02\03\04\05\06\07\08\09\0A\0B\0C\0D\0E\0F\10\11\12\13\14\15\16\17\18\19\1A\1B\1C\1D\1E\1F !\22#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOP"
@t_png_adam7 = private constant [10 x i8] c"png/adam7\00"

; DIFF (+1,0,-1) wraps blue. LUMA adds (+7,+5,+2).
@qoi_diff_luma = private constant [25 x i8] c"qoif\00\00\00\02\00\00\00\01\03\01y\A5\A5\00\00\00\00\00\00\00\01"
@qoi_diff_luma_pixels = private constant [6 x i8] c"\01\00\FF\08\05\01"
@t_qoi_diff_luma = private constant [14 x i8] c"qoi/diff_luma\00"
@overrun = private constant [23 x i8] c"qoif\00\00\00\02\00\00\00\01\03\01\C2\00\00\00\00\00\00\00\01"
@trailing = private constant [24 x i8] c"qoif\00\00\00\02\00\00\00\01\03\01\C1\00\00\00\00\00\00\00\00\01"

; CR terminates the scale. The following 0A belongs to the sample.
@pfm_scale_cr = private constant [16 x i8] c"Pf\0D1 1\0D-2.0\0D\0A\00\80>"
@pfm_scale_cr_pixels = private constant [4 x i8] c"\0A\00\00?"
@t_pfm_scale_cr = private constant [13 x i8] c"pfm/scale_cr\00"
@t_qoi_linear = private constant [11 x i8] c"qoi/linear\00"
@t_img_validation = private constant [15 x i8] c"img/validation\00"
@t_exr_half = private constant [9 x i8] c"exr/half\00"
@t_imgproc_mip_edges = private constant [18 x i8] c"imgproc/mip_edges\00"
@t_imgproc_flip = private constant [13 x i8] c"imgproc/flip\00"

define internal i32 @test_qoi_linear() nounwind {
entry:
  %buf = alloca ptr, align 8
  %len = alloca i64, align 8
  %im = alloca %struct.LmlImage, align 8
  %run = call i32 @lml_qoi_decode(ptr @overrun, i64 23, ptr %im)
  call void @lml_img_free(ptr %im)
  %extra = call i32 @lml_qoi_decode(ptr @trailing, i64 24, ptr %im)
  call void @lml_img_free(ptr %im)
  %bad = or i32 %run, %extra
  %reject = icmp eq i32 %bad, 0
  br i1 %reject, label %encode, label %fail
encode:
  %r = call i32 @lml_qoi_encode(ptr @linear_rgb, ptr %buf, ptr %len)
  %ok = icmp eq i32 %r, 1
  br i1 %ok, label %decode, label %fail
decode:
  %p = load ptr, ptr %buf, align 8
  %n = load i64, ptr %len, align 8
  %rc = call i32 @check_decode(ptr @lml_qoi_decode, ptr %p, i64 %n, ptr @linear_pixels, i32 2, i32 1, i32 3, i32 0, i32 0, i64 6)
  call void @lml_free(ptr %p)
  ret i32 %rc
fail:
  ret i32 0
}

define internal i32 @test_img_validation() nounwind {
entry:
  %im = alloca %struct.LmlImage, align 8
  %mm = alloca %struct.LmlMIPMap, align 8
  %buf = alloca ptr, align 8
  %len = alloca i64, align 8
  %storage = alloca [6 x i8], align 1
  store [6 x i8] c"\01\02\03\7F\80\FE", ptr %storage, align 1
  %valid = call i32 @lml_img_validate(ptr @linear_rgb)
  %rgb = load %struct.LmlImage, ptr @linear_rgb, align 8
  %local = insertvalue %struct.LmlImage %rgb, ptr %storage, 6
  %short = insertvalue %struct.LmlImage %local, i64 5, 7
  store %struct.LmlImage %short, ptr %im, align 8
  %invalid = call i32 @lml_img_validate(ptr %im)
  ; The sixth byte exists physically but lies outside the declared storage.
  %sample = call float @lml_img_get_channel(ptr %im, i32 1, i32 0, i32 2, i32 1)
  call void @lml_img_set_channel(ptr %im, i32 1, i32 0, i32 2, float 0.0)
  %last = getelementptr i8, ptr %storage, i64 5
  %guard = load i8, ptr %last, align 1
  %unread = fcmp oeq float %sample, 0.0
  %unchanged = icmp eq i8 %guard, -2
  %safe = and i1 %unread, %unchanged
  %mip = call i32 @lml_mipmap_init(ptr %mm, ptr %im, i32 1, i32 1, float 1.0)
  call void @lml_mipmap_free(ptr %mm)
  store ptr null, ptr %buf, align 8
  %exr = call i32 @lml_exr_encode_with_compression_and_time(ptr %im, i32 0, float -1.0, ptr %buf, ptr %len)
  %data = load ptr, ptr %buf, align 8
  call void @lml_free(ptr %data)
  %half = call i32 @lml_img_init(ptr %im, i32 1, i32 1, i32 3, i32 1, i32 1)
  call void @lml_img_free(ptr %im)
  %float = call i32 @lml_img_init(ptr %im, i32 1, i32 1, i32 3, i32 2, i32 1)
  call void @lml_img_free(ptr %im)
  %a = or i32 %invalid, %mip
  %b = or i32 %half, %float
  %c = or i32 %a, %b
  %any = or i32 %c, %exr
  %reject = icmp eq i32 %any, 0
  %pass = and i1 %reject, %safe
  %rc = select i1 %pass, i32 %valid, i32 0
  ret i32 %rc
}

; Signaling HALF NaNs 0x7c01 and 0xfc02 must survive without quieting.
@half_rgb = private constant [6 x i16] [i16 31745, i16 15360, i16 0, i16 16384, i16 14336, i16 -1022]
@half_image = private constant %struct.LmlImage {i32 1, i32 2, i32 3, i32 1, i32 0, i32 0, ptr @half_rgb, i64 12}

define internal i32 @test_exr_half() nounwind {
entry:
  %buf = alloca ptr, align 8
  %len = alloca i64, align 8
  %im = alloca %struct.LmlImage, align 8
  %r = call i32 @lml_exr_encode_with_compression_and_time(ptr @half_image, i32 0, float -1.0, ptr %buf, ptr %len)
  %ok = icmp eq i32 %r, 1
  br i1 %ok, label %decode, label %fail
decode:
  %p = load ptr, ptr %buf, align 8
  %n = load i64, ptr %len, align 8
  %normal = call i32 @check_decode(ptr @lml_exr_decode, ptr %p, i64 %n, ptr @half_rgb, i32 1, i32 2, i32 3, i32 1, i32 0, i64 12)
  %long = icmp uge i64 %n, 128
  br i1 %long, label %check_names, label %bad
check_names:
  ; First attribute is channels/chlist. Each single-letter record is 18 bytes.
  %blue = getelementptr i8, ptr %p, i64 28
  %red = getelementptr i8, ptr %p, i64 64
  %b = load i8, ptr %blue, align 1
  %a = load i8, ptr %red, align 1
  %is_b = icmp eq i8 %b, 66
  %is_r = icmp eq i8 %a, 82
  %names = and i1 %is_b, %is_r
  br i1 %names, label %mutate, label %bad
mutate:
  ; Descriptors are otherwise identical. Leave the B,G,R planes in file order.
  store i8 82, ptr %blue, align 1
  store i8 66, ptr %red, align 1
  %unsorted = call i32 @check_decode(ptr @lml_exr_decode, ptr %p, i64 %n, ptr @half_rgb, i32 1, i32 2, i32 3, i32 1, i32 0, i64 12)
  store i8 66, ptr %blue, align 1
  store i8 82, ptr %red, align 1
  ; Two uncompressed chunks of 8+6 bytes. Duplicate scanline zero.
  %off = sub i64 %n, 14
  %y = getelementptr i8, ptr %p, i64 %off
  %orig = load i32, ptr %y, align 1
  %row1 = icmp eq i32 %orig, 1
  store i32 0, ptr %y, align 1
  %duplicate = call i32 @lml_exr_decode(ptr %p, i64 %n, ptr %im)
  call void @lml_img_free(ptr %im)
  %reject = icmp eq i32 %duplicate, 0
  %checked = and i1 %row1, %reject
  %both = and i32 %normal, %unsorted
  %result = select i1 %checked, i32 %both, i32 0
  br label %cleanup
bad:
  br label %cleanup
cleanup:
  %rc = phi i32 [ 0, %bad ], [ %result, %mutate ]
  call void @lml_free(ptr %p)
  ret i32 %rc
fail:
  ret i32 0
}

; Two white texels then six black. One texel per derivative selects level 1.
@bars = private constant [8 x i8] c"\FF\FF\00\00\00\00\00\00"
@wide = private constant %struct.LmlImage {i32 8, i32 1, i32 1, i32 0, i32 0, i32 0, ptr @bars, i64 8}

define internal i32 @test_imgproc_mip_edges() nounwind {
entry:
  %mm = alloca %struct.LmlMIPMap, align 8
  %src = alloca %struct.LmlImage, align 8
  %r = call i32 @lml_mipmap_init(ptr %mm, ptr @wide, i32 0, i32 2, float 8.0)
  %ok = icmp eq i32 %r, 1
  br i1 %ok, label %sample, label %fail
sample:
  %near = call float @lml_mipmap_lookup_scalar(ptr %mm, float 0.125, float 0.5, float 0.125, float 0.0, float 0.0, float 1.0)
  %far = call float @lml_mipmap_lookup_scalar(ptr %mm, float -2.0, float 0.5, float 2.0, float 0.0, float 0.0, float 2.0)
  call void @lml_mipmap_free(ptr %mm)
  %white = fcmp oeq float %near, 1.0
  %black = fcmp oeq float %far, 0.0
  %rect = and i1 %white, %black
  %init = call i32 @lml_img_init(ptr %src, i32 128, i32 128, i32 1, i32 0, i32 0)
  %ready = icmp eq i32 %init, 1
  br i1 %ready, label %fill, label %fail
fill:
  %pp = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 6
  %pixels = load ptr, ptr %pp, align 8
  br label %loop
loop:
  %i = phi i64 [ 0, %fill ], [ %next, %loop ]
  %dst = getelementptr i16, ptr %pixels, i64 %i
  store i16 -256, ptr %dst, align 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 8192
  br i1 %more, label %loop, label %build
build:
  %e = call i32 @lml_mipmap_init(ptr %mm, ptr %src, i32 2, i32 3, float 64.0)
  call void @lml_img_free(ptr %src)
  %built = icmp eq i32 %e, 1
  br i1 %built, label %ewa, label %fail
ewa:
  ; At a black texel center the 128-wide footprint must still average stripes.
  %v = call float @lml_mipmap_lookup_scalar(ptr %mm, float 0.50390625, float 0.5, float 0.5, float 0.0, float 0.0, float 0.0078125)
  ; +/-2^30 texel bounds have a span of 2^31. Even at 1x1 use bounded work.
  %huge = call { float, float, float } @lml_mipmap_lookup_rgb(ptr %mm, float 0.5, float 0.5, float 1073741824.0, float 0.0, float 0.0, float 1073741824.0)
  %red = extractvalue { float, float, float } %huge, 0
  call void @lml_mipmap_free(ptr %mm)
  %filtered = call i1 @img_near(float %v, float 0.5, float 0.0078125)
  %bounded = call i1 @img_near(float %red, float 0.5, float 0.0078125)
  %both = and i1 %filtered, %bounded
  %all = and i1 %rect, %both
  %rc = zext i1 %all to i32
  ret i32 %rc
fail:
  ret i32 0
}

@uniform = private constant [48 x float] zeroinitializer, align 16
@nan_rgb = private constant [3 x float] [float 0.0, float f0x7FC00000, float 0.0]

@t_flip_y = private unnamed_addr constant [24 x i8] c"imgproc/flip Y in place\00"
declare void @lml_img_flip_y_inplace(ptr)

define internal i32 @test_flip_y_inplace() nounwind {
entry:
  %im = alloca %struct.LmlImage, align 8
  %pixels = alloca <6 x i8>, align 8
  store <6 x i8> <i8 1, i8 2, i8 3, i8 4, i8 5, i8 6>, ptr %pixels, align 8
  %img = insertvalue %struct.LmlImage { i32 2, i32 3, i32 1, i32 0, i32 0, i32 0, ptr null, i64 6 }, ptr %pixels, 6
  store %struct.LmlImage %img, ptr %im, align 8
  call void @lml_img_flip_y_inplace(ptr %im)
  ; The middle row stays in place; both outer rows change in the original buffer.
  %rows = load <6 x i8>, ptr %pixels, align 8
  %eq = icmp eq <6 x i8> %rows, <i8 5, i8 6, i8 3, i8 4, i8 1, i8 2>
  %mask = bitcast <6 x i1> %eq to i6
  %all = icmp eq i6 %mask, -1
  %ok = zext i1 %all to i32
  ret i32 %ok
}

define internal i32 @test_imgproc_flip() nounwind {
entry:
  %mean = alloca float, align 4
  store float 1.0, ptr %mean, align 4
  %r = call i32 @lml_flip_compute(ptr @uniform, ptr @uniform, i32 4, i32 4, float 1.0, ptr null, ptr %mean)
  %v = load float, ptr %mean, align 4
  %zero = fcmp oeq float %v, 0.0
  store float 1.0, ptr %mean, align 4
  %bad = call i32 @lml_flip_compute(ptr @uniform, ptr @nan_rgb, i32 1, i32 1, float 64.0, ptr null, ptr %mean)
  %reset = load float, ptr %mean, align 4
  %clear = fcmp oeq float %reset, 0.0
  %reject = icmp eq i32 %bad, 0
  %invalid = and i1 %clear, %reject
  %pass = and i1 %zero, %invalid
  %rc = select i1 %pass, i32 %r, i32 0
  ret i32 %rc
}

@t_resize = private unnamed_addr constant [35 x i8] c"imgproc/resize and FP32 mip levels\00", align 1
; SPDX-License-Identifier: Apache-2.0 (see LICENSES/Apache-2.0.txt)
; Adapted and modified from pbrt-ports/ll/tests/test_io.ll.
; pbrt is Copyright(c) 1998-2020 Matt Pharr, Wenzel Jakob, and Greg Humphreys.

@impulse = private constant [9 x float] [float 1.0, float 0.0, float 0.0, float 0.0, float 0.0, float 0.0, float 0.0, float 0.0, float 0.0]
@impulse_image = private constant %struct.LmlImage { i32 3, i32 3, i32 1, i32 2, i32 0, i32 1, ptr @impulse, i64 36 }
@u8_codes = private constant [16 x i8] c"\01\01\00\00\00\00\00\00\01\01\00\00\00\00\00\00"
@u8_image = private constant %struct.LmlImage { i32 4, i32 4, i32 1, i32 0, i32 0, i32 1, ptr @u8_codes, i64 16 }
@half_pot_vals = private constant [16 x i16] [
  i16 15360, i16 15360, i16 16384, i16 16384,
  i16 15360, i16 15360, i16 16384, i16 16384,
  i16 15360, i16 15360, i16 16384, i16 16384,
  i16 15360, i16 15360, i16 16384, i16 16384
] ; 1.0 on left half, 2.0 on right half => top level mean 1.5
@half_pot_image = private constant %struct.LmlImage { i32 4, i32 4, i32 1, i32 1, i32 0, i32 1, ptr @half_pot_vals, i64 32 }

declare i32 @lml_img_resize_ceil_pow2(ptr, i32, i32, ptr)
declare i32 @lml_img_resize_lanczos(ptr, i32, i32, i32, ptr)
declare i32 @lml_img_resize_bilinear(ptr, i32, i32, i32, ptr)
declare i32 @lml_mipmap_init_with_flags(ptr, ptr, i32, i32, float, i32)

define internal i32 @test_resize() nounwind {
entry:
  %im = alloca %struct.LmlImage, align 8
  %mm = alloca %struct.LmlMIPMap, align 8
  %invalid = call i32 @lml_img_resize_ceil_pow2(ptr null, i32 2, i32 0, ptr %im)
  %shrink = call i32 @lml_img_resize_lanczos(ptr @impulse_image, i32 2, i32 2, i32 2, ptr %im)
  %bad = or i32 %invalid, %shrink
  %reject = icmp eq i32 %bad, 0
  %a = call i32 @lml_img_resize_ceil_pow2(ptr @impulse_image, i32 2, i32 1, ptr %im)
  %ok = icmp ne i32 %a, 0
  br i1 %ok, label %read, label %fail
read:
  ; Two negative lobes must give a positive diagonal sample.
  %v = call float @lml_img_get_channel(ptr %im, i32 2, i32 2, i32 0, i32 2)
  %d = fsub float %v, f0x3C6AFAAD
  %err = call float @llvm.fabs.f32(float %d)
  %tail = fcmp olt float %err, f0x360637BD
  call void @lml_img_free(ptr %im)
  %b = call i32 @lml_img_resize_bilinear(ptr @impulse_image, i32 4, i32 4, i32 1, ptr %im)
  %ok2 = icmp ne i32 %b, 0
  br i1 %ok2, label %linear, label %fail
linear:
  %s = call float @lml_img_get_channel(ptr %im, i32 1, i32 1, i32 0, i32 1)
  %correct = fcmp oeq float %s, 0.140625
  call void @lml_img_free(ptr %im)
  %m = call i32 @lml_mipmap_init_with_flags(ptr %mm, ptr @u8_image, i32 2, i32 2, float 8.0, i32 2)
  %built = icmp ne i32 %m, 0
  br i1 %built, label %levels, label %fail
levels:
  %lp = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 4
  %base = load ptr, ptr %lp, align 8
  %top = getelementptr %struct.LmlImage, ptr %base, i64 2
  %code = call float @lml_img_get_channel(ptr %top, i32 0, i32 0, i32 0, i32 1)
  %zero = fcmp oeq float %code, 0.0
  call void @lml_mipmap_free(ptr %mm)
  ; POT Half image with high-precision flag must re-encode all pyramid levels back to Half (fmt == 1)
  %mh = call i32 @lml_mipmap_init_with_flags(ptr %mm, ptr @half_pot_image, i32 2, i32 2, float 8.0, i32 3)
  %hbuilt = icmp ne i32 %mh, 0
  br i1 %hbuilt, label %half_chk, label %fail
half_chk:
  %hlp = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 4
  %hbase = load ptr, ptr %hlp, align 8
  %hf0p = getelementptr %struct.LmlImage, ptr %hbase, i64 0, i32 3
  %hf0 = load i32, ptr %hf0p, align 4
  %htop = getelementptr %struct.LmlImage, ptr %hbase, i64 2
  %hf2p = getelementptr %struct.LmlImage, ptr %htop, i64 0, i32 3
  %hf2 = load i32, ptr %hf2p, align 4
  %hmean = call float @lml_img_get_channel(ptr %htop, i32 0, i32 0, i32 0, i32 1)
  call void @lml_mipmap_free(ptr %mm)
  %hf0_ok = icmp eq i32 %hf0, 1
  %hf2_ok = icmp eq i32 %hf2, 1
  %hval_ok = fcmp oeq float %hmean, 1.5
  %h_ok0 = and i1 %hf0_ok, %hf2_ok
  %h_ok = and i1 %h_ok0, %hval_ok
  %p = and i1 %reject, %tail
  %q = and i1 %correct, %zero
  %r0 = and i1 %p, %q
  %r = and i1 %r0, %h_ok
  %z = zext i1 %r to i32
  ret i32 %z
fail:
  ret i32 0
}

@t_exr_metadata = private unnamed_addr constant [29 x i8] c"exr/metadata shifted windows\00", align 1
%struct.LmlExrMetadata = type { i32, i32, [4 x i32], [4 x i32], [8 x float], float, i32, float }
@md_sample = private constant %struct.LmlExrMetadata {
  i32 63, i32 2, [4 x i32] [i32 9, i32 -4, i32 9, i32 -3],
  [4 x i32] [i32 -30, i32 -20, i32 50, i32 70],
  [8 x float] [float 0.5, float 0.25, float 0.125, float 0.75, float 0.25, float 0.125, float 0.375, float 0.25],
  float 1.25, i32 64, float 0.0078125
}

declare i32 @lml_exr_encode_with_metadata(ptr, i32, ptr, ptr, ptr)
declare i32 @lml_exr_decode_with_metadata(ptr, i64, ptr, ptr)
declare i32 @lml_exr_read_metadata(ptr, i64, ptr)

@t_interleaved = private unnamed_addr constant [42 x i8] c"exr/owned float channels and default time\00"
@t_decode_units = private unnamed_addr constant [39 x i8] c"exr/in-place transforms and u16 counts\00"
@t_hooks = private unnamed_addr constant [43 x i8] c"image/global hook reset and channel widths\00"

declare i32 @lml_exr_decode_interleaved_f32_alloc(ptr, i64, ptr, ptr, ptr, ptr, ptr)
declare void @lml_exr_set_default_render_time_sec(float)
declare i32 @lml_exr_encode(ptr, ptr, ptr)
declare void @lml_exr_set_global_parallel_hooks(ptr, ptr, ptr)
declare void @lml_exr_yield()
declare void @lml_exr_dwa_set_global_csc_sort_mode(i32)
declare i32 @lml_exr_huffman_decompress_u16(ptr, i64, ptr, i64)
declare void @lml_exr_wav2d_decode_inplace(ptr, i64, i32, i32, i32, i32, i16)
declare void @lml_exr_dwa_idct8x8_inplace(ptr, i32)
declare void @lml_imgproc_set_global_parallel_hooks(ptr, ptr)
declare i32 @lml_imgproc_num_threads()
declare i64 @lml_img_bytes_per_channel(i32)
declare float @lml_aces_filmic_fit(float)
declare void @lml_color_rgb_conversion_matrix(ptr, ptr, ptr)

@half_unit = private constant [3 x i16] [i16 15360, i16 14336, i16 13312]
@rgb_unit = private constant %struct.LmlImage {i32 1, i32 1, i32 3, i32 1, i32 0, i32 0, ptr @half_unit, i64 6}

; The format describes the source, not the width or ordering of the returned array.
define internal i32 @test_interleaved() nounwind {
entry:
  %buf = alloca ptr, align 8
  %len = alloca i64, align 8
  %pixels = alloca ptr, align 8
  %w = alloca i32, align 4
  %h = alloca i32, align 4
  %nc = alloca i32, align 4
  %fmt = alloca i32, align 4
  %md = alloca %struct.LmlExrMetadata, align 4
  call void @lml_exr_set_default_render_time_sec(float 1.25)
  %enc = call i32 @lml_exr_encode(ptr @rgb_unit, ptr %buf, ptr %len)
  call void @lml_exr_set_default_render_time_sec(float -1.0)
  %ok = icmp eq i32 %enc, 1
  br i1 %ok, label %decode, label %fail
decode:
  %p = load ptr, ptr %buf, align 8
  %n = load i64, ptr %len, align 8
  %meta = call i32 @lml_exr_read_metadata(ptr %p, i64 %n, ptr %md)
  store ptr %p, ptr %pixels, align 8
  %short = call i32 @lml_exr_decode_interleaved_f32_alloc(ptr %p, i64 8, ptr %w, ptr %h, ptr %nc, ptr %fmt, ptr %pixels)
  %none = load ptr, ptr %pixels, align 8
  %cleared = icmp eq ptr %none, null
  %reject = icmp eq i32 %short, 0
  %truncated = and i1 %cleared, %reject
  %rc = call i32 @lml_exr_decode_interleaved_f32_alloc(ptr %p, i64 %n, ptr %w, ptr %h, ptr %nc, ptr %fmt, ptr %pixels)
  call void @lml_free(ptr %p)
  %decoded = icmp eq i32 %rc, 1
  br i1 %decoded, label %check, label %fail
check:
  %out = load ptr, ptr %pixels, align 8
  %bgr = load <3 x float>, ptr %out, align 4
  call void @lml_free(ptr %out)
  %match = fcmp oeq <3 x float> %bgr, <float 0.25, float 0.5, float 1.0>
  %same = call i1 @llvm.vector.reduce.and.v3i1(<3 x i1> %match)
  %format = load i32, ptr %fmt, align 4
  %channels = load i32, ptr %nc, align 4
  %half = icmp eq i32 %format, 1
  %rgb = icmp eq i32 %channels, 3
  %shape = and i1 %half, %rgb
  %values = and i1 %same, %truncated
  %pass = and i1 %values, %shape
  %got = icmp eq i32 %meta, 1
  %ready = and i1 %pass, %got
  br i1 %ready, label %time, label %fail
time:
  %tp = getelementptr %struct.LmlExrMetadata, ptr %md, i32 0, i32 5
  %sec = load float, ptr %tp, align 4
  %seconds = fcmp oeq float %sec, 1.25
  %result = zext i1 %seconds to i32
  ret i32 %result
fail:
  ret i32 0
}

; With only the DC coefficient, both inverse transforms give constant blocks.
define internal i32 @test_decode_units() nounwind {
entry:
  %wave = alloca [4 x i16], align 8
  %dct = alloca [64 x float], align 32
  %empty = call i32 @lml_exr_huffman_decompress_u16(ptr null, i64 0, ptr null, i64 0)
  %bad = call i32 @lml_exr_huffman_decompress_u16(ptr null, i64 0, ptr %wave, i64 1)
  %empty_ok = icmp eq i32 %empty, 1
  %rejected = icmp eq i32 %bad, 0
  %huf = and i1 %empty_ok, %rejected
  store [4 x i16] [i16 7, i16 0, i16 0, i16 0], ptr %wave, align 8
  call void @lml_exr_wav2d_decode_inplace(ptr %wave, i64 0, i32 2, i32 1, i32 2, i32 2, i16 7)
  %pixels = load <4 x i16>, ptr %wave, align 8
  %eq = icmp eq <4 x i16> %pixels, <i16 7, i16 7, i16 7, i16 7>
  %haar = call i1 @llvm.vector.reduce.and.v4i1(<4 x i1> %eq)
  store [64 x float] zeroinitializer, ptr %dct, align 32
  store float 8.0, ptr %dct, align 32
  call void @lml_exr_dwa_idct8x8_inplace(ptr %dct, i32 7)
  %end = getelementptr float, ptr %dct, i64 63
  %v = load float, ptr %end, align 4
  %dc = call i1 @img_near(float %v, float 1.0, float 0.0000019073486328125)
  %both = and i1 %haar, %dc
  %ok = and i1 %both, %huf
  %rc = zext i1 %ok to i32
  ret i32 %rc
}

@yield_calls = internal global i32 0, align 4

define internal void @count_yield() nounwind {
entry:
  %i = load i32, ptr @yield_calls, align 4
  %next = add i32 %i, 1
  store i32 %next, ptr @yield_calls, align 4
  ret void
}

define internal i32 @three_workers() nounwind memory(none) {
entry:
  ret i32 3
}

define internal i32 @test_image_hooks() nounwind {
entry:
  store i32 0, ptr @yield_calls, align 4
  call void @lml_exr_set_global_parallel_hooks(ptr null, ptr null, ptr @count_yield)
  call void @lml_exr_yield()
  call void @lml_exr_set_global_parallel_hooks(ptr null, ptr null, ptr null)
  call void @lml_exr_yield()
  %calls = load i32, ptr @yield_calls, align 4
  %yielded = icmp eq i32 %calls, 1
  call void @lml_imgproc_set_global_parallel_hooks(ptr null, ptr @three_workers)
  %custom = call i32 @lml_imgproc_num_threads()
  call void @lml_imgproc_set_global_parallel_hooks(ptr null, ptr null)
  %default = call i32 @lml_imgproc_num_threads()
  %three = icmp eq i32 %custom, 3
  %one = icmp eq i32 %default, 1
  %workers = and i1 %three, %one
  %global = and i1 %workers, %yielded
  %u = call i64 @lml_img_bytes_per_channel(i32 0)
  %h = call i64 @lml_img_bytes_per_channel(i32 1)
  %f = call i64 @lml_img_bytes_per_channel(i32 2)
  %u8 = icmp eq i64 %u, 1
  %half = icmp eq i64 %h, 2
  %full = icmp eq i64 %f, 4
  %floats = and i1 %half, %full
  %sizes = and i1 %u8, %floats
  %fit = call float @lml_aces_filmic_fit(float 1.0)
  %close = call i1 @img_near(float %fit, float 0.8037109375, float 0.000244140625)
  %channels = and i1 %sizes, %close
  %pass = and i1 %global, %channels
  %rc = zext i1 %pass to i32
  ret i32 %rc
}

declare i1 @llvm.vector.reduce.and.v3i1(<3 x i1>)
declare i1 @llvm.vector.reduce.and.v4i1(<4 x i1>)

@t_dwa_sort = private unnamed_addr constant [30 x i8] c"exr/DWA layer order and reset\00"

; Single 8x8 DWAA chunk from OpenEXR 3.1.5. All channels HALF, layer A
; white and the unprefixed RGB black. Only compressed bytes (no file header).
%struct.LmlExrChannelDesc = type { ptr, i32, i32 }
declare i32 @lml_exr_dwa_decompress(ptr, i64, ptr, i64, ptr, i32, i32, i32)
@dwa_block = private constant [139 x i8] c"\02\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\17\00\00\00\00\00\00\00\0E\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\06\00\00\00\00\00\00\00\06\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\0E\00\52\00\14\01\47\00\24\01\42\00\34\01\00\FF\00\00\01\FF\00\00\02\00\00\00\06\00\00\00\00\00\00\00\04\10\00\78\5E\63\68\80\82\13\16\0D\00\21\54\05\81"
@dwa_block_first_match = private constant [143 x i8] c"\02\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\17\00\00\00\00\00\00\00\0E\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\06\00\00\00\00\00\00\00\06\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\12\00\52\00\14\01\47\00\24\01\42\00\34\01\52\00\08\01\00\FF\00\00\01\FF\00\00\02\00\00\00\06\00\00\00\00\00\00\00\04\10\00\78\5E\63\68\80\82\13\16\0D\00\21\54\05\81", align 1
@dwa_block_bad_csc_scheme = private constant [139 x i8] c"\02\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\17\00\00\00\00\00\00\00\0E\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\06\00\00\00\00\00\00\00\06\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\0E\00\52\00\18\01\47\00\24\01\42\00\34\01\00\FF\00\00\01\FF\00\00\02\00\00\00\06\00\00\00\00\00\00\00\04\10\00\78\5E\63\68\80\82\13\16\0D\00\21\54\05\81", align 1
@dwa_name0 = private unnamed_addr constant [4 x i8] c"A.B\00"
@dwa_name1 = private unnamed_addr constant [4 x i8] c"A.G\00"
@dwa_name2 = private unnamed_addr constant [4 x i8] c"A.R\00"
@dwa_name3 = private unnamed_addr constant [2 x i8] c"B\00"
@dwa_name4 = private unnamed_addr constant [2 x i8] c"G\00"
@dwa_name5 = private unnamed_addr constant [2 x i8] c"R\00"
@dwa_rgb = private constant [6 x %struct.LmlExrChannelDesc] [
  %struct.LmlExrChannelDesc {ptr @dwa_name0, i32 1, i32 0},
  %struct.LmlExrChannelDesc {ptr @dwa_name1, i32 1, i32 0},
  %struct.LmlExrChannelDesc {ptr @dwa_name2, i32 1, i32 0},
  %struct.LmlExrChannelDesc {ptr @dwa_name3, i32 1, i32 0},
  %struct.LmlExrChannelDesc {ptr @dwa_name4, i32 1, i32 0},
  %struct.LmlExrChannelDesc {ptr @dwa_name5, i32 1, i32 0}
], align 8

define internal i1 @check_dwa_layer(i1 %legacy) nounwind {
entry:
  %row = alloca [384 x i16], align 8
  %rc = call i32 @lml_exr_dwa_decompress(ptr @dwa_block, i64 139, ptr %row, i64 768, ptr @dwa_rgb, i32 6, i32 8, i32 8)
  %ok = icmp eq i32 %rc, 1
  br i1 %ok, label %check, label %fail
check:
  ; Each scanline contains six planes of eight samples, in channel name order.
  %second = getelementptr i16, ptr %row, i64 24
  %bright = select i1 %legacy, ptr %row, ptr %second
  %dark = select i1 %legacy, ptr %second, ptr %row
  %a = load i16, ptr %bright, align 2
  %b = load i16, ptr %dark, align 2
  %white = call float @lml_half_to_f32(i16 %a)
  %black = call float @lml_half_to_f32(i16 %b)
  %high = call i1 @img_near(float %white, float 1.0, float 0.015625)
  %low = call i1 @img_near(float %black, float 0.0, float 0.015625)
  %match = and i1 %high, %low
  ret i1 %match
fail:
  ret i1 false
}

define internal i32 @test_dwa_order() nounwind {
entry:
  %row = alloca [384 x i16], align 8
  call void @lml_exr_dwa_set_global_csc_sort_mode(i32 1)
  %legacy = call i1 @check_dwa_layer(i1 true)
  call void @lml_exr_dwa_set_global_csc_sort_mode(i32 0)
  %default = call i1 @check_dwa_layer(i1 false)
  ; First matching rule wins (trailing RLE rule for R must not overwrite LossyDCT/CSC).
  %fm_rc = call i32 @lml_exr_dwa_decompress(ptr @dwa_block_first_match, i64 143, ptr %row, i64 768, ptr @dwa_rgb, i32 6, i32 8, i32 8)
  %fm_ok = icmp eq i32 %fm_rc, 1
  ; Invalid v2 rule with CSC index >= 0 and non-LossyDCT scheme must be rejected.
  %bad_rc = call i32 @lml_exr_dwa_decompress(ptr @dwa_block_bad_csc_scheme, i64 139, ptr %row, i64 768, ptr @dwa_rgb, i32 6, i32 8, i32 8)
  %bad_ok = icmp eq i32 %bad_rc, 0
  %both = and i1 %legacy, %default
  %rules = and i1 %fm_ok, %bad_ok
  %all = and i1 %both, %rules
  %rc = zext i1 %all to i32
  ret i32 %rc
}

declare float @lml_half_to_f32(i16)

define internal i32 @test_exr_metadata() nounwind {
entry:
  %buf = alloca ptr, align 8
  %len = alloca i64, align 8
  %out = alloca %struct.LmlImage, align 8
  %raw = alloca %struct.LmlExrMetadata, align 4
  %peek = alloca %struct.LmlExrMetadata, align 4
  %bad = call i32 @lml_exr_encode_with_metadata(ptr @impulse_image, i32 3, ptr @md_sample, ptr %buf, ptr %len)
  %reject = icmp eq i32 %bad, 0
  br i1 %reject, label %encode, label %fail
encode:
  %a = call i32 @lml_exr_encode_with_metadata(ptr @half_image, i32 2, ptr @md_sample, ptr %buf, ptr %len)
  %ok = icmp ne i32 %a, 0
  br i1 %ok, label %read, label %fail
read:
  %p = load ptr, ptr %buf, align 8
  %n = load i64, ptr %len, align 8
  %trunc = call i32 @lml_exr_read_metadata(ptr %p, i64 33, ptr %peek)
  %r = call i32 @lml_exr_read_metadata(ptr %p, i64 %n, ptr %peek)
  %d = call i32 @lml_exr_decode_with_metadata(ptr %p, i64 %n, ptr %out, ptr %raw)
  call void @lml_free(ptr %p)
  %decoded = icmp ne i32 %d, 0
  br i1 %decoded, label %check, label %fail
check:
  call void @lml_img_free(ptr %out)
  %yes = icmp eq i32 %r, 1
  %no = icmp eq i32 %trunc, 0
  %valid = and i1 %yes, %no
  br i1 %valid, label %compare, label %fail
compare:
  %i = phi i64 [ 0, %check ], [ %next, %advance ]
  %p0 = getelementptr i32, ptr @md_sample, i64 %i
  %p1 = getelementptr i32, ptr %raw, i64 %i
  %p2 = getelementptr i32, ptr %peek, i64 %i
  %x = load i32, ptr %p0, align 4
  %y = load i32, ptr %p1, align 4
  %z = load i32, ptr %p2, align 4
  %eq1 = icmp eq i32 %x, %y
  %eq2 = icmp eq i32 %x, %z
  %both = and i1 %eq1, %eq2
  br i1 %both, label %advance, label %fail
advance:
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 21
  br i1 %more, label %compare, label %done
done:
  ret i32 1
fail:
  ret i32 0
}

@t_color = private unnamed_addr constant [30 x i8] c"color/xy RGB XYZ AP0 Bradford\00", align 1
%struct.LmlVec3f = type { float, float, float }
declare ptr @lml_color_chromaticities(i32)
declare i32 @lml_color_identify(ptr)
declare i32 @lml_color_init(ptr, ptr)
declare %struct.LmlVec3f @lml_color_rgb_to_xyz(ptr, %struct.LmlVec3f)
declare %struct.LmlVec3f @lml_color_xyz_to_rgb(ptr, %struct.LmlVec3f)
declare void @lml_color_white_balance_matrix(float, float, float, float, ptr)
@degenerate = private constant [8 x float] [float 0.5, float 0.5, float 0.5, float 0.5, float 0.25, float 0.125, float 0.25, float 0.25]

define internal i32 @test_color() nounwind {
entry:
  %cs = alloca [26 x float], align 4
  %mat = alloca [9 x float], align 4
  %bad = call i32 @lml_color_init(ptr @degenerate, ptr %cs)
  %rejected = icmp eq i32 %bad, 0
  br i1 %rejected, label %loop, label %fail
loop:
  %id = phi i32 [ 1, %entry ], [ %next, %advance ]
  %xy = call ptr @lml_color_chromaticities(i32 %id)
  %k = call i32 @lml_color_identify(ptr %xy)
  %ok = call i32 @lml_color_init(ptr %xy, ptr %cs)
  %valid = icmp eq i32 %ok, 1
  %match = icmp eq i32 %id, %k
  %both = and i1 %valid, %match
  br i1 %both, label %roundtrip, label %fail
roundtrip:
  call void @lml_color_rgb_conversion_matrix(ptr %cs, ptr %cs, ptr %mat)
  %col0 = load <3 x float>, ptr %mat, align 4
  %ident = fcmp oeq <3 x float> %col0, <float 1.0, float 0.0, float 0.0>
  %row_ok = call i1 @llvm.vector.reduce.and.v3i1(<3 x i1> %ident)
  %v = call %struct.LmlVec3f @lml_color_rgb_to_xyz(ptr %cs, %struct.LmlVec3f {float 0.5, float -0.25, float 1.5})
  %w = call %struct.LmlVec3f @lml_color_xyz_to_rgb(ptr %cs, %struct.LmlVec3f %v)
  %r = extractvalue %struct.LmlVec3f %w, 0
  %g = extractvalue %struct.LmlVec3f %w, 1
  %b = extractvalue %struct.LmlVec3f %w, 2
  %dr = fsub float %r, 0.5
  %dg = fadd float %g, 0.25
  %db = fsub float %b, 1.5
  %ar = call float @llvm.fabs.f32(float %dr)
  %ag = call float @llvm.fabs.f32(float %dg)
  %ab = call float @llvm.fabs.f32(float %db)
  %a = fadd float %ar, %ag
  %e = fadd float %a, %ab
  %roundtrip_ok = fcmp olt float %e, 0.0000152587890625
  %close = and i1 %roundtrip_ok, %row_ok
  br i1 %close, label %advance, label %fail
advance:
  %next = add i32 %id, 1
  %more = icmp ule i32 %next, 4
  br i1 %more, label %loop, label %adapt
adapt:
  call void @lml_color_white_balance_matrix(float 0.25, float 0.5, float 0.25, float 0.5, ptr %mat)
  %m = load float, ptr %mat, align 4
  %d = fsub float %m, 1.0
  %abs = call float @llvm.fabs.f32(float %d)
  %pass = fcmp olt float %abs, 0.0000152587890625
  %res = zext i1 %pass to i32
  ret i32 %res
fail:
  ret i32 0
}

@t_fp32_ewa = private unnamed_addr constant [17 x i8] c"imgproc/FP32 EWA\00"

; Equal-radius taps: the second red contribution disappears in FP32 but
; survives in the general HDR path. Green and blue distinguish channel 0
; (Texel) from RGB average (Bilerp at a degenerate footprint).
@ewa_f32_texels = private constant [12 x float] [float 67108864.0, float 2.0, float 4.0,
    float 1.0, float 2.0, float 4.0, float -67108864.0, float 2.0, float 4.0,
    float 0.0, float 2.0, float 4.0]
@ewa_f32_image = private constant %struct.LmlImage { i32 2, i32 2, i32 3, i32 2, i32 0, i32 1, ptr @ewa_f32_texels, i64 48 }
declare i32 @lml_mipmap_init_f32(ptr, ptr, i32, i32, float)
declare float @lml_mipmap_lookup_scalar_f32(ptr, float, float, float, float, float, float)
declare {float, float, float} @lml_mipmap_lookup_ewa(ptr, float, float, float, float, float, float)
declare {float, float, float} @lml_mipmap_lookup_ewa_f32(ptr, float, float, float, float, float, float)

declare {float, float, float} @lml_img_bilerp_rgb_f32(ptr, float, float, i32)
declare float @lml_img_bilerp_channel_f32(ptr, float, float, i32, i32)
declare {float, float, float} @lml_mipmap_lookup_rgb_f32(ptr, float, float, float, float, float, float)

@t_oct_wrap = private unnamed_addr constant [35 x i8] c"img/oct wrap across multiple seams\00"
declare float @lml_img_bilerp_channel(ptr, float, float, i32, i32)
declare double @lml_img_bilerp_channel_f64(ptr, double, double, i32, i32)

define internal i32 @test_oct_wrap() nounwind {
entry:
  %x = alloca i32, align 4
  %y = alloca i32, align 4
  ; Two horizontal folds return to the original row on a rectangular map.
  %a = call i32 @lml_img_remap_coords(i32 8, i32 0, i32 4, i32 3, i32 3, ptr %x, ptr %y)
  %ax = load i32, ptr %x, align 4
  %ay = load i32, ptr %y, align 4
  %xy = or i32 %ax, %ay
  %origin = icmp eq i32 %xy, 0
  ; Both tile numbers are odd, so the local coordinates are unchanged.
  %b = call i32 @lml_img_remap_coords(i32 -2147483648, i32 2147483647, i32 3, i32 2, i32 3, ptr %x, ptr %y)
  %bx = load i32, ptr %x, align 4
  %by = load i32, ptr %y, align 4
  %bxok = icmp eq i32 %bx, 1
  %byok = icmp eq i32 %by, 1
  %both = and i1 %bxok, %byok
  %ints = and i1 %origin, %both
  ; These are all the red texel at (0.75, 0.25) on the 2x2 map.
  %c = call float @lml_img_bilerp_channel(ptr @ewa_f32_image, float 2.75, float 0.25, i32 0, i32 3)
  %d = call float @lml_img_bilerp_channel_f32(ptr @ewa_f32_image, float -1.25, float 4.25, i32 0, i32 3)
  %e = call double @lml_img_bilerp_channel_f64(ptr @ewa_f32_image, double 4294967296.75, double -1.75, i32 0, i32 3)
  %cok = fcmp oeq float %c, 1.0
  %dok = fcmp oeq float %d, 1.0
  %eok = fcmp oeq double %e, 1.0
  %cd = and i1 %cok, %dok
  %uv = and i1 %cd, %eok
  %ok = and i1 %uv, %ints
  %valid = and i32 %a, %b
  %result = select i1 %ok, i32 %valid, i32 0
  ret i32 %result
}

@t_bilerp_f32 = private unnamed_addr constant [32 x i8] c"imgproc/FP32 bilerp and mip RGB\00"

; At (3/4, 1/2) the two right-hand texels have equal weights. The
; zero-footprint mip lookup should select the same bilinear result.
define internal i32 @test_bilerp_f32() nounwind {
entry:
  %mm = alloca %struct.LmlMIPMap, align 8
  %rc = call i32 @lml_mipmap_init_f32(ptr %mm, ptr @ewa_f32_image, i32 1, i32 3, float 8.0)
  %ok = icmp eq i32 %rc, 1
  br i1 %ok, label %read, label %fail
read:
  %rgb = call {float, float, float} @lml_img_bilerp_rgb_f32(ptr @ewa_f32_image, float 0.75, float 0.5, i32 1)
  %ch = call float @lml_img_bilerp_channel_f32(ptr @ewa_f32_image, float 0.75, float 0.5, i32 2, i32 1)
  %mip = call {float, float, float} @lml_mipmap_lookup_rgb_f32(ptr %mm, float 0.75, float 0.5, float 0.0, float 0.0, float 0.0, float 0.0)
  call void @lml_mipmap_free(ptr %mm)
  %r = extractvalue {float, float, float} %rgb, 0
  %g = extractvalue {float, float, float} %rgb, 1
  %b = extractvalue {float, float, float} %rgb, 2
  %mr = extractvalue {float, float, float} %mip, 0
  %mg = extractvalue {float, float, float} %mip, 1
  %mb = extractvalue {float, float, float} %mip, 2
  %r_ok = fcmp oeq float %r, 0.5
  %g_ok = fcmp oeq float %g, 2.0
  %b_ok = fcmp oeq float %b, 4.0
  %ch_ok = fcmp oeq float %ch, %b
  %mr_ok = fcmp oeq float %mr, %r
  %mg_ok = fcmp oeq float %mg, %g
  %mb_ok = fcmp oeq float %mb, %b
  %rg = and i1 %r_ok, %g_ok
  %bc = and i1 %b_ok, %ch_ok
  %image = and i1 %rg, %bc
  %mrg = and i1 %mr_ok, %mg_ok
  %all_mip = and i1 %mrg, %mb_ok
  %match = and i1 %image, %all_mip
  %res = zext i1 %match to i32
  ret i32 %res
fail:
  ret i32 0
}

define internal i32 @test_fp32_ewa() nounwind {
entry:
  %mm = alloca %struct.LmlMIPMap, align 8
  %rc = call i32 @lml_mipmap_init_f32(ptr %mm, ptr @ewa_f32_image, i32 1, i32 3, float 8.0)
  %ok = icmp eq i32 %rc, 1
  br i1 %ok, label %read, label %fail
read:
  %a = call {float, float, float} @lml_mipmap_lookup_ewa_f32(ptr %mm, float 0.5, float 0.5, float 0.25, float 0.0, float 0.0, float 0.25)
  %b = call {float, float, float} @lml_mipmap_lookup_ewa(ptr %mm, float 0.5, float 0.5, float 0.25, float 0.0, float 0.0, float 0.25)
  %c = call float @lml_mipmap_lookup_scalar_f32(ptr %mm, float 0.5, float 0.5, float 0.25, float 0.0, float 0.0, float 0.25)
  %d = call float @lml_mipmap_lookup_scalar_f32(ptr %mm, float 0.5, float 0.5, float 0.0, float 0.0, float 0.0, float 0.0)
  call void @lml_mipmap_free(ptr %mm)
  %v = extractvalue {float, float, float} %a, 0
  %g = extractvalue {float, float, float} %a, 1
  %h = extractvalue {float, float, float} %b, 0
  %zero = fcmp oeq float %v, 0.0
  %two = fcmp oeq float %g, 2.0
  %hdr = fcmp oeq float %h, 0.25
  %red = fcmp oeq float %c, 0.0
  %avg = fcmp oeq float %d, 2.0
  %x = and i1 %zero, %two
  %y = and i1 %red, %avg
  %z = and i1 %x, %y
  %all = and i1 %z, %hdr
  %res = zext i1 %all to i32
  ret i32 %res
fail:
  ret i32 0
}

; Verify force_linear overrides missing gAMA=100000 before 16-bit sRGB->linear
; conversion and tags 8-bit PNG output encoding as Linear (0).
define internal i32 @test_png_force_linear() nounwind {
entry:
  %im = alloca %struct.LmlImage, align 8
  %p0 = call i32 @lml_png_decode_with_flags(ptr @c_png_16_rgba, i64 69, ptr %im, i32 0)
  %ok0 = icmp ne i32 %p0, 0
  br i1 %ok0, label %chk0, label %fail
chk0:
  %r0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 0, i32 1)
  %a0 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 3, i32 1)
  call void @lml_img_free(ptr %im)
  %kr0 = call i1 @img_near(float %r0, float f0x3E5B22D1, float f0x3C23D70A)
  %ka0 = call i1 @img_near(float %a0, float 0.5, float f0x3C23D70A)
  %p1 = call i32 @lml_png_decode_with_flags(ptr @c_png_16_rgba, i64 69, ptr %im, i32 1)
  %ok1 = icmp ne i32 %p1, 0
  br i1 %ok1, label %chk1, label %fail
chk1:
  %ep1 = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 4
  %e1 = load i32, ptr %ep1, align 4
  %r1 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 0, i32 1)
  %a1 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 3, i32 1)
  call void @lml_img_free(ptr %im)
  %ke1 = icmp eq i32 %e1, 0
  %kr1 = call i1 @img_near(float %r1, float 0.5, float f0x3C23D70A)
  %ka1 = call i1 @img_near(float %a1, float 0.5, float f0x3C23D70A)
  %p2 = call i32 @lml_img_decode_with_flags(ptr @c_png_16_rgba, i64 69, ptr %im, i32 1)
  %ok2 = icmp ne i32 %p2, 0
  br i1 %ok2, label %chk2, label %fail
chk2:
  %ep2 = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 4
  %e2 = load i32, ptr %ep2, align 4
  %r2 = call float @lml_img_get_channel(ptr %im, i32 0, i32 0, i32 0, i32 1)
  call void @lml_img_free(ptr %im)
  %ke2 = icmp eq i32 %e2, 0
  %kr2 = call i1 @img_near(float %r2, float 0.5, float f0x3C23D70A)
  %p3 = call i32 @lml_img_decode_with_flags(ptr @c_png_ga8, i64 70, ptr %im, i32 1)
  %ok3 = icmp ne i32 %p3, 0
  br i1 %ok3, label %chk3, label %fail
chk3:
  %ep3 = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 4
  %e3 = load i32, ptr %ep3, align 4
  call void @lml_img_free(ptr %im)
  %ke3 = icmp eq i32 %e3, 0
  %p4 = call i32 @lml_img_decode_with_flags(ptr @c_png_ga8, i64 70, ptr %im, i32 0)
  %ok4 = icmp ne i32 %p4, 0
  br i1 %ok4, label %chk4, label %fail
chk4:
  %ep4 = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 4
  %e4 = load i32, ptr %ep4, align 4
  call void @lml_img_free(ptr %im)
  %ke4 = icmp eq i32 %e4, 1
  %c0 = and i1 %kr0, %ka0
  %c1 = and i1 %ke1, %kr1
  %c2 = and i1 %ka1, %ke2
  %c3 = and i1 %kr2, %ke3
  %c01 = and i1 %c0, %c1
  %c23 = and i1 %c2, %c3
  %c0123 = and i1 %c01, %c23
  %all = and i1 %c0123, %ke4
  %res = zext i1 %all to i32
  ret i32 %res
fail:
  ret i32 0
}

; ISS-48: 2-channel Gray+Alpha PNG encode preserves ctype=4 and linear alpha.
define internal i32 @test_png_ga_encode() nounwind {
entry:
  %src = alloca %struct.LmlImage, align 8
  %dst = alloca %struct.LmlImage, align 8
  %buf = alloca ptr, align 8
  %len = alloca i64, align 8
  %i0 = call i32 @lml_img_init(ptr %src, i32 2, i32 1, i32 2, i32 2, i32 0)
  %ok_i0 = icmp ne i32 %i0, 0
  br i1 %ok_i0, label %f32_fill, label %fail
f32_fill:
  call void @lml_img_set_channel(ptr %src, i32 0, i32 0, i32 0, float 0.5)
  call void @lml_img_set_channel(ptr %src, i32 0, i32 0, i32 1, float 0.25)
  call void @lml_img_set_channel(ptr %src, i32 1, i32 0, i32 0, float 0.125)
  call void @lml_img_set_channel(ptr %src, i32 1, i32 0, i32 1, float 0.75)
  %e0 = call i32 @lml_img_encode(ptr %src, i32 0, ptr %buf, ptr %len)
  call void @lml_img_free(ptr %src)
  %ok_e0 = icmp ne i32 %e0, 0
  br i1 %ok_e0, label %f32_dec, label %fail
f32_dec:
  %bp0 = load ptr, ptr %buf, align 8
  %bl0 = load i64, ptr %len, align 8
  %ctp0 = getelementptr i8, ptr %bp0, i64 25
  %ct0 = load i8, ptr %ctp0, align 1
  %k_ct0 = icmp eq i8 %ct0, 4
  %d0 = call i32 @lml_png_decode(ptr %bp0, i64 %bl0, ptr %dst)
  call void @lml_free(ptr %bp0)
  %ok_d0 = icmp ne i32 %d0, 0
  %ok_hdr0 = and i1 %k_ct0, %ok_d0
  br i1 %ok_hdr0, label %f32_chk, label %fail
f32_chk:
  %chp0 = getelementptr %struct.LmlImage, ptr %dst, i64 0, i32 2
  %ch0 = load i32, ptr %chp0, align 4
  %g0 = call float @lml_img_get_channel(ptr %dst, i32 0, i32 0, i32 0, i32 1)
  %a0 = call float @lml_img_get_channel(ptr %dst, i32 0, i32 0, i32 3, i32 1)
  %g1 = call float @lml_img_get_channel(ptr %dst, i32 1, i32 0, i32 0, i32 1)
  %a1 = call float @lml_img_get_channel(ptr %dst, i32 1, i32 0, i32 3, i32 1)
  call void @lml_img_free(ptr %dst)
  %kc0 = icmp eq i32 %ch0, 4
  %kg0 = call i1 @img_near(float %g0, float 0.5, float f0x3C23D70A)
  %ka0 = call i1 @img_near(float %a0, float 0.25, float f0x3C23D70A)
  %kg1 = call i1 @img_near(float %g1, float 0.125, float f0x3C23D70A)
  %ka1 = call i1 @img_near(float %a1, float 0.75, float f0x3C23D70A)
  %p0 = and i1 %kc0, %kg0
  %p1 = and i1 %ka0, %kg1
  %p2 = and i1 %p0, %p1
  %ok0 = and i1 %p2, %ka1
  %i1 = call i32 @lml_img_init(ptr %src, i32 2, i32 1, i32 2, i32 0, i32 0)
  %ok_i1 = icmp ne i32 %i1, 0
  br i1 %ok_i1, label %u8_fill, label %fail
u8_fill:
  %pxp = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 6
  %px = load ptr, ptr %pxp, align 8
  store i8 64, ptr %px, align 1
  %px1 = getelementptr i8, ptr %px, i64 1
  store i8 192, ptr %px1, align 1
  %e1 = call i32 @lml_img_encode(ptr %src, i32 0, ptr %buf, ptr %len)
  call void @lml_img_free(ptr %src)
  %ok_e1 = icmp ne i32 %e1, 0
  br i1 %ok_e1, label %u8_dec, label %fail
u8_dec:
  %bp1 = load ptr, ptr %buf, align 8
  %bl1 = load i64, ptr %len, align 8
  %ctp1 = getelementptr i8, ptr %bp1, i64 25
  %ct1 = load i8, ptr %ctp1, align 1
  %k_ct1 = icmp eq i8 %ct1, 4
  %d1 = call i32 @lml_png_decode(ptr %bp1, i64 %bl1, ptr %dst)
  call void @lml_free(ptr %bp1)
  %ok_d1 = icmp ne i32 %d1, 0
  %ok_hdr1 = and i1 %k_ct1, %ok_d1
  br i1 %ok_hdr1, label %u8_chk, label %fail
u8_chk:
  %chp1 = getelementptr %struct.LmlImage, ptr %dst, i64 0, i32 2
  %ch1 = load i32, ptr %chp1, align 4
  %dpxp = getelementptr %struct.LmlImage, ptr %dst, i64 0, i32 6
  %dpx = load ptr, ptr %dpxp, align 8
  %dg = load i8, ptr %dpx, align 1
  %dpa = getelementptr i8, ptr %dpx, i64 3
  %da = load i8, ptr %dpa, align 1
  call void @lml_img_free(ptr %dst)
  %kc1 = icmp eq i32 %ch1, 4
  %kdg = icmp eq i8 %dg, 64
  %kda = icmp eq i8 %da, -64
  %q0 = and i1 %kc1, %kdg
  %q1 = and i1 %q0, %kda
  %all = and i1 %ok0, %q1
  %res = zext i1 %all to i32
  ret i32 %res
fail:
  ret i32 0
}

; ISS-48: DWAA/DWAB must not take raw-block shortcut; DECREASING_Y/RANDOM_Y tiled EXRs decode; duplicate tiles fail.
define internal i32 @test_exr_dwa_and_tiles() nounwind {
entry:
  %src = alloca [16 x i8], align 4
  %dst = alloca [16 x i8], align 4
  %ch = alloca %struct.LmlExrChannelDesc, align 8
  %w = alloca i32, align 4
  %h = alloca i32, align 4
  %nc = alloca i32, align 4
  %fmt = alloca i32, align 4
  %pix = alloca ptr, align 8
  store [16 x i8] zeroinitializer, ptr %src, align 4
  store [16 x i8] zeroinitializer, ptr %dst, align 4
  %ch0 = getelementptr %struct.LmlExrChannelDesc, ptr %ch, i64 0, i32 0
  %ch1 = getelementptr %struct.LmlExrChannelDesc, ptr %ch, i64 0, i32 1
  %ch2 = getelementptr %struct.LmlExrChannelDesc, ptr %ch, i64 0, i32 2
  store ptr @s_ch_y, ptr %ch0, align 8
  store i32 1, ptr %ch1, align 4
  store i32 0, ptr %ch2, align 4
  %d8 = call i32 @lml_exr_decompress_block(i32 8, ptr %src, i64 16, ptr %dst, i64 16, ptr %ch, i32 1, i32 4, i32 2)
  %d9 = call i32 @lml_exr_decompress_block(i32 9, ptr %src, i64 16, ptr %dst, i64 16, ptr %ch, i32 1, i32 4, i32 2)
  %k8 = icmp eq i32 %d8, 0
  %k9 = icmp eq i32 %d9, 0
  %r_dec = call i32 @lml_exr_decode_interleaved_f32_alloc(ptr @c_exr_tiled_decy, i64 433, ptr %w, ptr %h, ptr %nc, ptr %fmt, ptr %pix)
  %ok_dec = icmp eq i32 %r_dec, 1
  br i1 %ok_dec, label %chk_dec, label %fail
chk_dec:
  %p_dec = load ptr, ptr %pix, align 8
  %v0 = load float, ptr %p_dec, align 4
  %p1 = getelementptr float, ptr %p_dec, i64 1
  %p2 = getelementptr float, ptr %p_dec, i64 2
  %p3 = getelementptr float, ptr %p_dec, i64 3
  %v1 = load float, ptr %p1, align 4
  %v2 = load float, ptr %p2, align 4
  %v3 = load float, ptr %p3, align 4
  call void @lml_free(ptr %p_dec)
  %kd0 = fcmp oeq float %v0, 1.0
  %kd1 = fcmp oeq float %v1, 2.0
  %kd2 = fcmp oeq float %v2, 3.0
  %kd3 = fcmp oeq float %v3, 4.0
  %kd01 = and i1 %kd0, %kd1
  %kd23 = and i1 %kd2, %kd3
  %kd = and i1 %kd01, %kd23
  %r_rnd = call i32 @lml_exr_decode_interleaved_f32_alloc(ptr @c_exr_tiled_rndy, i64 433, ptr %w, ptr %h, ptr %nc, ptr %fmt, ptr %pix)
  %ok_rnd = icmp eq i32 %r_rnd, 1
  br i1 %ok_rnd, label %chk_rnd, label %fail
chk_rnd:
  %p_rnd = load ptr, ptr %pix, align 8
  %rv0 = load float, ptr %p_rnd, align 4
  %rp1 = getelementptr float, ptr %p_rnd, i64 1
  %rp2 = getelementptr float, ptr %p_rnd, i64 2
  %rp3 = getelementptr float, ptr %p_rnd, i64 3
  %rv1 = load float, ptr %rp1, align 4
  %rv2 = load float, ptr %rp2, align 4
  %rv3 = load float, ptr %rp3, align 4
  call void @lml_free(ptr %p_rnd)
  %kr0 = fcmp oeq float %rv0, 1.0
  %kr1 = fcmp oeq float %rv1, 2.0
  %kr2 = fcmp oeq float %rv2, 3.0
  %kr3 = fcmp oeq float %rv3, 4.0
  %kr01 = and i1 %kr0, %kr1
  %kr23 = and i1 %kr2, %kr3
  %kr = and i1 %kr01, %kr23
  %r_dup = call i32 @lml_exr_decode_interleaved_f32_alloc(ptr @c_exr_tiled_dup, i64 433, ptr %w, ptr %h, ptr %nc, ptr %fmt, ptr %pix)
  %kdup = icmp eq i32 %r_dup, 0
  ; RANDOM_Y MIPMAP tiled EXR with L1 tile placed before L0 tiles must decode L0 cleanly.
  %r_mip = call i32 @lml_exr_decode_interleaved_f32_alloc(ptr @c_exr_tiled_rndy_mip, i64 465, ptr %w, ptr %h, ptr %nc, ptr %fmt, ptr %pix)
  %ok_mip = icmp eq i32 %r_mip, 1
  br i1 %ok_mip, label %chk_mip, label %fail
chk_mip:
  %p_mip = load ptr, ptr %pix, align 8
  %mv0 = load float, ptr %p_mip, align 4
  %mp1 = getelementptr float, ptr %p_mip, i64 1
  %mp2 = getelementptr float, ptr %p_mip, i64 2
  %mp3 = getelementptr float, ptr %p_mip, i64 3
  %mv1 = load float, ptr %mp1, align 4
  %mv2 = load float, ptr %mp2, align 4
  %mv3 = load float, ptr %mp3, align 4
  call void @lml_free(ptr %p_mip)
  %km0 = fcmp oeq float %mv0, 1.0
  %km1 = fcmp oeq float %mv1, 2.0
  %km2 = fcmp oeq float %mv2, 3.0
  %km3 = fcmp oeq float %mv3, 4.0
  %km01 = and i1 %km0, %km1
  %km23 = and i1 %km2, %km3
  %kmip = and i1 %km01, %km23
  %a0 = and i1 %k8, %k9
  %a1 = and i1 %kd, %kr
  %a2 = and i1 %a0, %a1
  %a3 = and i1 %a2, %kdup
  %all = and i1 %a3, %kmip
  %res = zext i1 %all to i32
  ret i32 %res
fail:
  ret i32 0
}

@t_half_pot = private unnamed_addr constant [25 x i8] c"imgproc/Half storage POT\00"
@t_half_npot = private unnamed_addr constant [26 x i8] c"imgproc/Half storage NPOT\00"
@t_half_f32 = private unnamed_addr constant [25 x i8] c"imgproc/Half storage f32\00"

; Three 2x2 blocks average to 1 + 2^-12; the fourth is 0.5 + 2^-11.
; The FP32 mean 0.87530517578125 rounds to 0.87548828125 in Half.
; Feeding the stored Half blocks back into the reduction gives 0.875 instead.
@half_round_pixels = private constant [16 x i16] [
  i16 15361, i16 15360, i16 15361, i16 15360,
  i16 15360, i16 15360, i16 15360, i16 15360,
  i16 15361, i16 15360, i16 14337, i16 14337,
  i16 15360, i16 15360, i16 14337, i16 14337
]
@half_round = private constant %struct.LmlImage { i32 4, i32 4, i32 1, i32 1, i32 0, i32 1, ptr @half_round_pixels, i64 32 }
; Only the width needs enlargement. A constant image isolates storage from filtering.
@half_npot_pixels = private constant [12 x i16] [
  i16 15360, i16 15360, i16 15360, i16 15360, i16 15360, i16 15360,
  i16 15360, i16 15360, i16 15360, i16 15360, i16 15360, i16 15360
]
@half_npot = private constant %struct.LmlImage { i32 3, i32 4, i32 1, i32 1, i32 0, i32 1, ptr @half_npot_pixels, i64 24 }

define internal i1 @check_half_chain(ptr %src, i32 %flags, i1 %use_f32, i32 %format, float %middle, float %mean) nounwind {
entry:
  %mm = alloca %struct.LmlMIPMap, align 8
  br i1 %use_f32, label %f32, label %flagged
f32:
  %a = call i32 @lml_mipmap_init_f32(ptr %mm, ptr %src, i32 1, i32 2, float 8.0)
  br label %built
flagged:
  %b = call i32 @lml_mipmap_init_with_flags(ptr %mm, ptr %src, i32 1, i32 2, float 8.0, i32 %flags)
  br label %built
built:
  %rc = phi i32 [ %a, %f32 ], [ %b, %flagged ]
  %ok = icmp eq i32 %rc, 1
  br i1 %ok, label %check, label %fail
check:
  %n = load i32, ptr %mm, align 4
  %lp = getelementptr %struct.LmlMIPMap, ptr %mm, i32 0, i32 4
  %levels = load ptr, ptr %lp, align 8
  %three = icmp eq i32 %n, 3
  %present = icmp ne ptr %levels, null
  %valid = and i1 %three, %present
  br i1 %valid, label %formats, label %free
formats:
  %i = phi i32 [ 0, %check ], [ %next, %advance ]
  %fp = getelementptr %struct.LmlImage, ptr %levels, i32 %i, i32 3
  %fmt = load i32, ptr %fp, align 4
  %match = icmp eq i32 %fmt, %format
  br i1 %match, label %advance, label %free
advance:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 3
  br i1 %done, label %samples, label %formats
samples:
  %mid = getelementptr %struct.LmlImage, ptr %levels, i32 1
  %top = getelementptr %struct.LmlImage, ptr %levels, i32 2
  %m = call float @lml_img_get_channel(ptr %mid, i32 0, i32 0, i32 0, i32 1)
  %t = call float @lml_img_get_channel(ptr %top, i32 0, i32 0, i32 0, i32 1)
  %mid_ok = fcmp oeq float %m, %middle
  %top_ok = fcmp oeq float %t, %mean
  %both = and i1 %mid_ok, %top_ok
  br label %free
free:
  %pass = phi i1 [ false, %check ], [ false, %formats ], [ %both, %samples ]
  call void @lml_mipmap_free(ptr %mm)
  ret i1 %pass
fail:
  ret i1 false
}

define internal void @test_half_storage() nounwind {
entry:
  ; POT: only bit 1 selects Half storage (format 1 instead of FP32 format 2).
  %p0 = call i1 @check_half_chain(ptr @half_round, i32 0, i1 false, i32 2, float 1.000244140625, float 0.87530517578125)
  %p1 = call i1 @check_half_chain(ptr @half_round, i32 1, i1 false, i32 2, float 1.000244140625, float 0.87530517578125)
  %p2 = call i1 @check_half_chain(ptr @half_round, i32 2, i1 false, i32 1, float 1.0, float 0.87548828125)
  %p3 = call i1 @check_half_chain(ptr @half_round, i32 3, i1 false, i32 1, float 1.0, float 0.87548828125)
  %p01 = and i1 %p0, %p1
  %p23 = and i1 %p2, %p3
  %pot = and i1 %p01, %p23
  %pr = zext i1 %pot to i32
  call void @lml_test_record(ptr @t_half_pot, i32 %pr)

  ; NPOT: Lanczos enlargement also restores the original format.
  %n0 = call i1 @check_half_chain(ptr @half_npot, i32 0, i1 false, i32 2, float 1.0, float 1.0)
  %n1 = call i1 @check_half_chain(ptr @half_npot, i32 1, i1 false, i32 1, float 1.0, float 1.0)
  %n2 = call i1 @check_half_chain(ptr @half_npot, i32 2, i1 false, i32 1, float 1.0, float 1.0)
  %n3 = call i1 @check_half_chain(ptr @half_npot, i32 3, i1 false, i32 1, float 1.0, float 1.0)
  %n01 = and i1 %n0, %n1
  %n23 = and i1 %n2, %n3
  %npot = and i1 %n01, %n23
  %nr = zext i1 %npot to i32
  call void @lml_test_record(ptr @t_half_npot, i32 %nr)

  %fp = call i1 @check_half_chain(ptr @half_round, i32 3, i1 true, i32 1, float 1.0, float 0.87548828125)
  %fn = call i1 @check_half_chain(ptr @half_npot, i32 3, i1 true, i32 1, float 1.0, float 1.0)
  %both = and i1 %fp, %fn
  %fr = zext i1 %both to i32
  call void @lml_test_record(ptr @t_half_f32, i32 %fr)
  ret void
}


@t_ga_srgb = private constant [19 x i8] c"png/sRGB GA export\00"

; The generic image accessor decodes both sRGB components, but PNG
; must carry the second component as linear alpha.
define internal i32 @test_png_ga_srgb() nounwind {
entry:
  %src = alloca %struct.LmlImage, align 8
  %dst = alloca %struct.LmlImage, align 8
  %buf = alloca ptr, align 8
  %len = alloca i64, align 8
  %init = call i32 @lml_img_init(ptr %src, i32 1, i32 1, i32 2, i32 0, i32 1)
  %ok = icmp ne i32 %init, 0
  br i1 %ok, label %encode, label %fail
encode:
  call void @lml_img_set_channel(ptr %src, i32 0, i32 0, i32 0, float 0.25)
  call void @lml_img_set_channel(ptr %src, i32 0, i32 0, i32 1, float 0.5)
  %e = call i32 @lml_img_encode(ptr %src, i32 0, ptr %buf, ptr %len)
  call void @lml_img_free(ptr %src)
  %encoded = icmp ne i32 %e, 0
  br i1 %encoded, label %decode, label %fail
decode:
  %p = load ptr, ptr %buf, align 8
  %n = load i64, ptr %len, align 8
  %d = call i32 @lml_png_decode(ptr %p, i64 %n, ptr %dst)
  call void @lml_free(ptr %p)
  %decoded = icmp ne i32 %d, 0
  br i1 %decoded, label %check, label %fail
check:
  %g = call float @lml_img_get_channel(ptr %dst, i32 0, i32 0, i32 0, i32 1)
  %a = call float @lml_img_get_channel(ptr %dst, i32 0, i32 0, i32 3, i32 1)
  call void @lml_img_free(ptr %dst)
  %gray = call i1 @img_near(float %g, float 0.25, float 0.00390625)
  %alpha = call i1 @img_near(float %a, float 0.5, float 0.00390625)
  %both = and i1 %gray, %alpha
  %result = zext i1 %both to i32
  ret i32 %result
fail:
  ret i32 0
}

; Distinct non-symmetric matrices reveal transposition and swapped attributes.
@camera_matrix = private constant [16 x float] [
  float 1.0, float -0.0, float -2.0, float 3.0,
  float 4.0, float -5.0, float 6.0, float 7.0,
  float 8.0, float 9.0, float -10.0, float 11.0,
  float -12.0, float 13.0, float 14.0, float 1.0
]
@ndc_matrix = private constant [16 x float] [
  float -0.25, float 0.5, float 0.125, float 1.0,
  float 2.0, float 4.0, float 8.0, float 16.0,
  float 32.0, float 64.0, float 128.0, float 256.0,
  float 512.0, float 1024.0, float 2048.0, float -0.0
]
@camera_attr = private constant [23 x i8] c"worldToCamera\00m44f\00\40\00\00\00"
@ndc_attr = private constant [20 x i8] c"worldToNDC\00m44f\00\40\00\00\00"
@t_exr_transforms = private constant [22 x i8] c"exr/camera transforms\00"

declare i32 @lml_exr_encode_with_transforms(ptr, i32, ptr, ptr, ptr, ptr, ptr)
declare i32 @lml_slice_eq(ptr captures(address_is_null), i32, ptr captures(address_is_null), i32, i32) nounwind memory(argmem: read)

; Search the small fixture for the complete name, type and byte count.
; Compare all 64 payload bytes, including the sign bit of each zero.
define internal i32 @check_exr_matrix(ptr captures(address_is_null) %data, i64 %len, ptr captures(address_is_null) %tag, i32 %size, ptr captures(address_is_null) %expected) nounwind memory(argmem: read) {
entry:
  %header = zext i32 %size to i64
  %extent = add i64 %header, 64
  %absent = icmp eq ptr %expected, null
  br label %loop
loop:
  %at = phi i64 [ 8, %entry ], [ %next, %match ]
  %end = add i64 %at, %extent
  %fits = icmp ule i64 %end, %len
  br i1 %fits, label %match, label %missing
match:
  %p = getelementptr i8, ptr %data, i64 %at
  %same = call i32 @lml_slice_eq(ptr %p, i32 %size, ptr %tag, i32 %size, i32 0)
  %found = icmp ne i32 %same, 0
  %next = add i64 %at, 1
  br i1 %found, label %value, label %loop
value:
  %matrix = getelementptr i8, ptr %p, i64 %header
  %ok = call i32 @lml_slice_eq(ptr %matrix, i32 64, ptr %expected, i32 64, i32 0)
  ret i32 %ok
missing:
  %omitted = zext i1 %absent to i32
  ret i32 %omitted
}

define internal i32 @check_exr_transforms(i32 %compression, ptr %md, ptr %camera, ptr %ndc) nounwind {
entry:
  %buf = alloca ptr, align 8
  %len = alloca i64, align 8
  %r = call i32 @lml_exr_encode_with_metadata(ptr @half_image, i32 %compression, ptr %md, ptr %buf, ptr %len)
  %encoded = icmp eq i32 %r, 1
  br i1 %encoded, label %encode, label %fail
encode:
  %base = load ptr, ptr %buf, align 8
  %n = load i64, ptr %len, align 8
  %rw = call i32 @lml_exr_encode_with_transforms(ptr @half_image, i32 %compression, ptr %md, ptr %camera, ptr %ndc, ptr %buf, ptr %len)
  %written = icmp eq i32 %rw, 1
  br i1 %written, label %check, label %free_base
check:
  %p = load ptr, ptr %buf, align 8
  %bytes = load i64, ptr %len, align 8
  %has_camera = icmp ne ptr %camera, null
  %has_ndc = icmp ne ptr %ndc, null
  %a = select i1 %has_camera, i64 87, i64 0
  %b = select i1 %has_ndc, i64 84, i64 0
  %extra = add i64 %a, %b
  %total = add i64 %n, %extra
  %size = icmp eq i64 %total, %bytes
  br i1 %size, label %compare, label %free_output
compare:
  %no_transforms = icmp eq i64 %extra, 0
  br i1 %no_transforms, label %unchanged, label %transforms
unchanged:
  %count = trunc i64 %n to i32
  %same = call i32 @lml_slice_eq(ptr %p, i32 %count, ptr %base, i32 %count, i32 0)
  br label %decode
transforms:
  %cam = call i32 @check_exr_matrix(ptr %p, i64 %bytes, ptr @camera_attr, i32 23, ptr %camera)
  %screen = call i32 @check_exr_matrix(ptr %p, i64 %bytes, ptr @ndc_attr, i32 20, ptr %ndc)
  %attrs = and i32 %cam, %screen
  br label %decode
decode:
  %header = phi i32 [ %same, %unchanged ], [ %attrs, %transforms ]
  %pixels = call i32 @check_decode(ptr @lml_exr_decode, ptr %p, i64 %bytes, ptr @half_rgb, i32 1, i32 2, i32 3, i32 1, i32 0, i64 12)
  %ok = and i32 %header, %pixels
  br label %free_output
free_output:
  %checked = phi i32 [ 0, %check ], [ %ok, %decode ]
  call void @lml_free(ptr %p)
  br label %free_base
free_base:
  %result = phi i32 [ 0, %encode ], [ %checked, %free_output ]
  call void @lml_free(ptr %base)
  ret i32 %result
fail:
  ret i32 0
}

define internal void @test_exr_transforms() nounwind {
entry:
  %buf = alloca ptr, align 8
  %len = alloca i64, align 8
  %bad = call i32 @lml_exr_encode_with_transforms(ptr @half_image, i32 1, ptr null, ptr @camera_matrix, ptr @ndc_matrix, ptr %buf, ptr %len)
  %rejected = icmp eq i32 %bad, 0
  %none = call i32 @check_exr_transforms(i32 3, ptr @md_sample, ptr null, ptr null)
  %camera = call i32 @check_exr_transforms(i32 0, ptr null, ptr @camera_matrix, ptr null)
  %ndc = call i32 @check_exr_transforms(i32 2, ptr null, ptr null, ptr @ndc_matrix)
  %both = call i32 @check_exr_transforms(i32 3, ptr @md_sample, ptr @camera_matrix, ptr @ndc_matrix)
  %singles = and i32 %camera, %ndc
  %pairs = and i32 %none, %both
  %valid = and i32 %singles, %pairs
  %passed = select i1 %rejected, i32 %valid, i32 0
  call void @lml_test_record(ptr @t_exr_transforms, i32 %passed)
  call void @test_exr_read_transforms()
  ret void
}

@t_exr_read_transforms = private constant [20 x i8] c"exr/read transforms\00"

declare i32 @lml_exr_read_transforms(ptr, i64, ptr, ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)

; Seed each destination with the opposite matrix to detect unwanted writes.
define internal i32 @check_exr_read_transforms(ptr %buf, i64 %len, i32 %mask) nounwind {
entry:
  %camera = alloca [16 x float], align 4
  %ndc = alloca [16 x float], align 4
  call void @llvm.memcpy.p0.p0.i64(ptr %camera, ptr @ndc_matrix, i64 64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %ndc, ptr @camera_matrix, i64 64, i1 false)
  %query = call i32 @lml_exr_read_transforms(ptr %buf, i64 %len, ptr null, ptr null)
  %got = call i32 @lml_exr_read_transforms(ptr %buf, i64 %len, ptr %camera, ptr %ndc)
  %qa = icmp eq i32 %query, %mask
  %qb = icmp eq i32 %got, %mask
  %both = and i1 %qa, %qb
  %valid = icmp sge i32 %mask, 0
  %bits = select i1 %valid, i32 %mask, i32 0
  %has_camera = trunc i32 %bits to i1
  %has_ndc = icmp uge i32 %bits, 2
  %c = select i1 %has_camera, ptr @camera_matrix, ptr @ndc_matrix
  %d = select i1 %has_ndc, ptr @ndc_matrix, ptr @camera_matrix
  %ok_c = call i32 @lml_slice_eq(ptr %camera, i32 64, ptr %c, i32 64, i32 0)
  %ok_d = call i32 @lml_slice_eq(ptr %ndc, i32 64, ptr %d, i32 64, i32 0)
  %values = and i32 %ok_c, %ok_d
  %ok = select i1 %both, i32 %values, i32 0
  ret i32 %ok
}

; Append the two attributes before the tiled fixture's header terminator.
; No offset table or pixels are supplied to the reader.
define internal void @test_exr_read_transforms() nounwind {
entry:
  %buf = alloca [476 x i8], align 4
  call void @llvm.memcpy.p0.p0.i64(ptr %buf, ptr @c_exr_tiled_decy, i64 304, i1 false)
  %c = getelementptr i8, ptr %buf, i64 304
  %camera = getelementptr i8, ptr %c, i64 23
  %d = getelementptr i8, ptr %camera, i64 64
  %ndc = getelementptr i8, ptr %d, i64 20
  %end = getelementptr i8, ptr %ndc, i64 64
  call void @llvm.memcpy.p0.p0.i64(ptr %c, ptr @camera_attr, i64 23, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %camera, ptr @camera_matrix, i64 64, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %d, ptr @ndc_attr, i64 20, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %ndc, ptr @ndc_matrix, i64 64, i1 false)
  store i8 0, ptr %end, align 1
  %none = call i32 @check_exr_read_transforms(ptr @c_exr_tiled_decy, i64 305, i32 0)
  %both = call i32 @check_exr_read_transforms(ptr %buf, i64 476, i32 3)
  %missing_end = call i32 @check_exr_read_transforms(ptr %buf, i64 475, i32 -1)
  %truncated = call i32 @check_exr_read_transforms(ptr %buf, i64 474, i32 -1)

  ; A nonstandard type must not hide the other, correctly typed attribute.
  %ct = getelementptr i8, ptr %c, i64 17
  %dt = getelementptr i8, ptr %d, i64 14
  store i8 100, ptr %ct, align 1
  %only_ndc = call i32 @check_exr_read_transforms(ptr %buf, i64 476, i32 2)
  store i8 102, ptr %ct, align 1
  store i8 100, ptr %dt, align 1
  %only_camera = call i32 @check_exr_read_transforms(ptr %buf, i64 476, i32 1)
  store i8 102, ptr %dt, align 1

  ; A complete but undersized m44f is optional. An invalid extent is fatal.
  %size = getelementptr i8, ptr %d, i64 16
  %short_end = getelementptr i8, ptr %ndc, i64 63
  store i32 63, ptr %size, align 1
  store i8 0, ptr %short_end, align 1
  %short = call i32 @check_exr_read_transforms(ptr %buf, i64 475, i32 1)
  store i32 -1, ptr %size, align 1
  %bad = call i32 @check_exr_read_transforms(ptr %buf, i64 475, i32 -1)
  %a = and i32 %none, %both
  %b = and i32 %missing_end, %truncated
  %e = and i32 %only_camera, %only_ndc
  %f = and i32 %short, %bad
  %ab = and i32 %a, %b
  %ef = and i32 %e, %f
  %passed = and i32 %ab, %ef
  call void @lml_test_record(ptr @t_exr_read_transforms, i32 %passed)
  call void @test_exr_fail_preserves_metadata()
  call void @test_qoi_hdr_early_zero()
  ret void
}

@t_exr_fail_md = private constant [42 x i8] c"exr/failed header read preserves metadata\00"
@t_qoi_hdr_zero = private constant [46 x i8] c"img/qoi and hdr zero out_img on early failure\00"
@img_zero_40 = private constant [40 x i8] zeroinitializer
@short_bad_hdr = private constant [4 x i8] c"BAD!"

define internal void @test_exr_fail_preserves_metadata() nounwind {
entry:
  %md = alloca %struct.LmlExrMetadata, align 4
  %out = alloca %struct.LmlImage, align 8
  call void @llvm.memcpy.p0.p0.i64(ptr %md, ptr @md_sample, i64 84, i1 false)
  call void @llvm.memset.p0.i8.i64(ptr %out, i8 0, i64 40, i1 false)
  ; 310 bytes of @c_exr_tiled_decy has a valid header (305 bytes) but truncated offset table.
  %rc = call i32 @lml_exr_decode_with_metadata(ptr @c_exr_tiled_decy, i64 310, ptr %out, ptr %md)
  %same = call i32 @lml_slice_eq(ptr %md, i32 84, ptr @md_sample, i32 84, i32 0)
  %k0 = icmp eq i32 %rc, 0
  %k1 = icmp eq i32 %same, 1
  %ok = and i1 %k0, %k1
  %res = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_exr_fail_md, i32 %res)
  ret void
}

define internal void @test_qoi_hdr_early_zero() nounwind {
entry:
  %im = alloca %struct.LmlImage, align 8
  call void @llvm.memset.p0.i8.i64(ptr %im, i8 90, i64 40, i1 false)
  %q0 = call i32 @lml_qoi_decode(ptr null, i64 0, ptr %im)
  %qz0 = call i32 @lml_slice_eq(ptr %im, i32 40, ptr @img_zero_40, i32 40, i32 0)
  call void @llvm.memset.p0.i8.i64(ptr %im, i8 90, i64 40, i1 false)
  %q1 = call i32 @lml_qoi_decode(ptr @short_bad_hdr, i64 4, ptr %im)
  %qz1 = call i32 @lml_slice_eq(ptr %im, i32 40, ptr @img_zero_40, i32 40, i32 0)
  call void @llvm.memset.p0.i8.i64(ptr %im, i8 90, i64 40, i1 false)
  %h0 = call i32 @lml_hdr_decode(ptr null, i64 0, ptr %im)
  %hz0 = call i32 @lml_slice_eq(ptr %im, i32 40, ptr @img_zero_40, i32 40, i32 0)
  call void @llvm.memset.p0.i8.i64(ptr %im, i8 90, i64 40, i1 false)
  %h1 = call i32 @lml_hdr_decode(ptr @short_bad_hdr, i64 4, ptr %im)
  %hz1 = call i32 @lml_slice_eq(ptr %im, i32 40, ptr @img_zero_40, i32 40, i32 0)
  %r01 = or i32 %q0, %q1
  %r23 = or i32 %h0, %h1
  %rall = or i32 %r01, %r23
  %z01 = and i32 %qz0, %qz1
  %z23 = and i32 %hz0, %hz1
  %zall = and i32 %z01, %z23
  %rok = icmp eq i32 %rall, 0
  %zok = icmp eq i32 %zall, 1
  %ok = and i1 %rok, %zok
  %res = zext i1 %ok to i32
  call void @lml_test_record(ptr @t_qoi_hdr_zero, i32 %res)
  ret void
}

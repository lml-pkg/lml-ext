; tests/test_img.ll -- Portable Zero-CRT unit & regression tests for lml-ext/img
; Covers PNG, QOI, PFM, Radiance HDR roundtrips plus all C1/C2/H1-H5/H8/M1/L2 fixes.

%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }

declare void @lml_test_record(ptr, i32)
declare void @lml_free(ptr)
declare i32 @lml_img_init(ptr, i32, i32, i32, i32, i32)
declare void @lml_img_free(ptr)
declare i32 @lml_img_remap_coords(i32, i32, i32, i32, i32, ptr, ptr)
declare float @lml_img_get_channel(ptr, i32, i32, i32, i32)
declare void @lml_img_set_channel(ptr, i32, i32, i32, float)
declare i32 @lml_img_decode(ptr, i64, ptr)
declare i32 @lml_img_encode(ptr, i32, ptr, ptr)
declare i32 @lml_png_decode(ptr, i64, ptr)
declare i32 @lml_qoi_decode(ptr, i64, ptr)
declare i32 @lml_pfm_decode(ptr, i64, ptr)
declare i32 @lml_hdr_decode(ptr, i64, ptr)
declare float @lml_srgb_to_linear(float)
declare float @llvm.fabs.f32(float)
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1)

@t_img_png = private unnamed_addr constant [21 x i8] c"img/png_roundtrip_ok\00", align 1
@t_img_qoi = private unnamed_addr constant [21 x i8] c"img/qoi_roundtrip_ok\00", align 1
@t_img_pfm_hdr = private unnamed_addr constant [25 x i8] c"img/pfm_hdr_roundtrip_ok\00", align 1
@t_img_guard = private unnamed_addr constant [23 x i8] c"img/invalid_and_bounds\00", align 1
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
@t_img_srgb_lut = private unnamed_addr constant [22 x i8] c"img/srgb_u8_lut_exact\00", align 1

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
@c_hdr_trunc = private constant [26 x i8] [ i8 35, i8 63, i8 82, i8 65, i8 68, i8 73, i8 65, i8 78, i8 67, i8 69, i8 10, i8 10, i8 45, i8 89, i8 32, i8 49, i8 48, i8 32, i8 43, i8 88, i8 32, i8 49, i8 48, i8 10, i8 0, i8 0 ], align 1

; EXT-H1 / EXT-M1 / EXT-M4 / EXT-M9 / EXT-L1 audit regression vectors
@c_qoi_oom_bomb = private constant [22 x i8] [ i8 113, i8 111, i8 105, i8 102, i8 0, i8 1, i8 0, i8 0, i8 0, i8 1, i8 0, i8 0, i8 4, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1 ], align 1
@c_qoi_run_idx = private constant [24 x i8] [ i8 113, i8 111, i8 105, i8 102, i8 0, i8 0, i8 0, i8 2, i8 0, i8 0, i8 0, i8 1, i8 4, i8 0, i8 -64, i8 53, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 1 ], align 1
@c_hdr_oom_big = private constant [24 x i8] [ i8 35, i8 63, i8 10, i8 10, i8 45, i8 89, i8 32, i8 54, i8 53, i8 53, i8 51, i8 54, i8 32, i8 43, i8 88, i8 32, i8 54, i8 53, i8 53, i8 51, i8 54, i8 10, i8 65, i8 65 ], align 1
@c_hdr_oom_med = private constant [24 x i8] [ i8 35, i8 63, i8 10, i8 10, i8 45, i8 89, i8 32, i8 49, i8 48, i8 48, i8 48, i8 32, i8 43, i8 88, i8 32, i8 49, i8 48, i8 48, i8 48, i8 10, i8 65, i8 65, i8 65, i8 65 ], align 1
@c_hdr_old_rle = private constant [53 x i8] [ i8 35, i8 63, i8 82, i8 65, i8 68, i8 73, i8 65, i8 78, i8 67, i8 69, i8 10, i8 70, i8 79, i8 82, i8 77, i8 65, i8 84, i8 61, i8 51, i8 50, i8 45, i8 98, i8 105, i8 116, i8 95, i8 114, i8 108, i8 101, i8 95, i8 114, i8 103, i8 98, i8 101, i8 10, i8 10, i8 45, i8 89, i8 32, i8 49, i8 32, i8 43, i8 88, i8 32, i8 52, i8 10, i8 -128, i8 64, i8 -64, i8 -127, i8 1, i8 1, i8 1, i8 3 ], align 1
@c_hdr_old_rle_bad = private constant [30 x i8] [ i8 35, i8 63, i8 82, i8 65, i8 68, i8 73, i8 65, i8 78, i8 67, i8 69, i8 10, i8 10, i8 45, i8 89, i8 32, i8 49, i8 32, i8 43, i8 88, i8 32, i8 52, i8 10, i8 1, i8 1, i8 1, i8 3, i8 -128, i8 64, i8 -64, i8 -127 ], align 1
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
  %ka1 = call i1 @img_near(float %a1, float 0.5, float 0x3F847AE140000000) ; 0.01
  %ka2 = call i1 @img_near(float %a2, float 0.5, float 0x3F847AE140000000) ; 0.01
  %kr1 = call i1 @img_near(float %r1, float 0.5, float 0x3F947AE140000000) ; 0.02
  %kr2 = call i1 @img_near(float %r2, float 0.5, float 0x3F947AE140000000) ; 0.02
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
  %kr = call i1 @img_near(float %r_lin, float 0x3FCB645A20000000, float 0x3F847AE140000000) ; ~0.214 +- 0.01
  %ka = call i1 @img_near(float %a_lin, float 0.5, float 0x3F847AE140000000) ; 0.5 +- 0.01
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
  %kau = call i1 @img_near(float %au, float 0.5, float 0x3F847AE140000000)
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

; H4: Invalid dimensions, null pointers, and OOM/overflow across all 4 encoders
define internal i32 @test_h4_encoders() nounwind {
entry:
  %bad = alloca %struct.LmlImage, align 8
  %dummy_px = alloca [16 x i8], align 4
  %obuf = alloca ptr, align 8
  %olen = alloca i64, align 8

  br label %fmt_loop
fmt_loop:
  %f = phi i32 [ 0, %entry ], [ %f1, %fmt_next ]
  %ok_acc = phi i1 [ true, %entry ], [ %ok_n, %fmt_next ]
  %done = icmp sge i32 %f, 4
  br i1 %done, label %ret_res, label %fmt_body
fmt_body:
  ; 1. Null img/out_buf/out_len
  %r0 = call i32 @lml_img_encode(ptr null, i32 %f, ptr %obuf, ptr %olen)
  %r1 = call i32 @lml_img_encode(ptr %bad, i32 %f, ptr null, ptr %olen)
  %r2 = call i32 @lml_img_encode(ptr %bad, i32 %f, ptr %obuf, ptr null)
  ; 2. w=0, h=1, ch=3, pix=nonnull (tests HDR xloop guard + dimension guard)
  call void @llvm.memset.p0.i8.i64(ptr %bad, i8 0, i64 40, i1 false)
  %p0 = getelementptr %struct.LmlImage, ptr %bad, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %bad, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %bad, i64 0, i32 2
  %p6 = getelementptr %struct.LmlImage, ptr %bad, i64 0, i32 6
  store i32 0, ptr %p0, align 4
  store i32 1, ptr %p1, align 4
  store i32 3, ptr %p2, align 4
  store ptr %dummy_px, ptr %p6, align 8
  %r3 = call i32 @lml_img_encode(ptr %bad, i32 %f, ptr %obuf, ptr %olen)
  ; 3. w=1, h=1, ch=3, pix=null
  store i32 1, ptr %p0, align 4
  store ptr null, ptr %p6, align 8
  %r4 = call i32 @lml_img_encode(ptr %bad, i32 %f, ptr %obuf, ptr %olen)
  ; 4. Huge OOM dimensions (w=100000000, h=100000000, ch=3)
  store i32 100000000, ptr %p0, align 4
  store i32 100000000, ptr %p1, align 4
  store ptr %dummy_px, ptr %p6, align 8
  %r5 = call i32 @lml_img_encode(ptr %bad, i32 %f, ptr %obuf, ptr %olen)
  ; 5. 64-bit overflow dimensions (w=2147483647, h=2147483647, ch=4)
  store i32 2147483647, ptr %p0, align 4
  store i32 2147483647, ptr %p1, align 4
  store i32 4, ptr %p2, align 4
  %r6 = call i32 @lml_img_encode(ptr %bad, i32 %f, ptr %obuf, ptr %olen)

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
  call void @lml_img_set_channel(ptr %src, i32 0, i32 0, i32 0, float 0x47E2CF8080000000) ; ~2.0e38
  call void @lml_img_set_channel(ptr %src, i32 0, i32 0, i32 1, float 0x47E2CF8080000000)
  call void @lml_img_set_channel(ptr %src, i32 0, i32 0, i32 2, float 0x47E2CF8080000000)
  call void @lml_img_set_channel(ptr %src, i32 1, i32 0, i32 0, float 0x7FF0000000000000) ; +Inf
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
  ; Must clamp to ~1.69e38 (> 1e38), NOT wrap to 0.0 black
  %kb0 = fcmp ogt float %br0, 0x47D2CED320000000 ; > 1.0e38
  %kb1 = fcmp ogt float %br1, 0x47D2CED320000000 ; > 1.0e38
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
  call void @lml_img_set_channel(ptr %wsrc, i32 0, i32 0, i32 0, float 0x3F80000000000000) ; 1/128 = 2/256
  call void @lml_img_set_channel(ptr %wsrc, i32 0, i32 0, i32 1, float 0x3F80000000000000)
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
  %kw = call i1 @img_near(float %wb, float 0.5, float 0x3F847AE140000000)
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
  %kr0 = call i1 @img_near(float %rr, float 1.0, float 0x3F847AE140000000)
  %kr1 = call i1 @img_near(float %rg, float 0.5, float 0x3F847AE140000000)
  %kr2 = call i1 @img_near(float %rb, float 1.5, float 0x3F847AE140000000)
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
  %kp1 = call i1 @img_near(float %pa0, float 0.5, float 0x3F847AE140000000)
  %kp2 = call i1 @img_near(float %pa1, float 1.0, float 0x3F847AE140000000)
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
  %kh0 = call i1 @img_near(float %hr0, float 1.0, float 0x3F847AE140000000)
  %kh1 = call i1 @img_near(float %hg0, float 0.5, float 0x3F847AE140000000)
  %kh2 = call i1 @img_near(float %hb0, float 1.5, float 0x3F847AE140000000)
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
  %k1 = call i1 @img_near(float %r0, float 1.0, float 0x3F847AE140000000)
  %k2 = call i1 @img_near(float %g0, float 1.0, float 0x3F847AE140000000)
  %k3 = call i1 @img_near(float %b0, float 1.0, float 0x3F847AE140000000)
  %k4 = call i1 @img_near(float %a0, float 0.5, float 0x3F847AE140000000)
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
  %q2 = call i1 @img_near(float %y16, float 0x3FCB645A20000000, float 0x3F847AE140000000) ; ~0.214
  %q3 = call i1 @img_near(float %b16, float 0x3FCB645A20000000, float 0x3F847AE140000000)
  %q4 = call i1 @img_near(float %a16, float 0.5, float 0x3F847AE140000000)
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
  %k0 = call i1 @img_near(float %r0, float 1.0, float 0x3F847AE140000000)
  %k1 = call i1 @img_near(float %r3, float 1.0, float 0x3F847AE140000000)
  %k2 = call i1 @img_near(float %g3, float 0.5, float 0x3F847AE140000000)
  %k3 = call i1 @img_near(float %b3, float 1.5, float 0x3F847AE140000000)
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
  %e0 = call i1 @img_near(float %er, float 0.5, float 0x3F847AE140000000)
  %e1 = call i1 @img_near(float %eg, float 0.25, float 0x3F847AE140000000)
  %e2 = call i1 @img_near(float %eb, float 0.75, float 0x3F847AE140000000)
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

; Verify all 256 U8 sRGB LUT reads match @lml_srgb_to_linear(i / 255.0) bit-for-bit,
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
  %k0 = icmp eq i32 %b_got_s, %b_exp_s
  %k1 = icmp eq i32 %b_got_l, %b_exp_l
  %k2 = icmp eq i32 %b_got_ar, %b_exp_s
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

define dso_local void @test_img_all() nounwind {
entry:
  %im = alloca %struct.LmlImage, align 8
  %im2 = alloca %struct.LmlImage, align 8
  %ox = alloca i32, align 4
  %oy = alloca i32, align 4

  ; Baseline codec roundtrips
  %rp = call i32 @check_roundtrip(i32 0, float 0x3F947AE140000000) ; 0.02
  call void @lml_test_record(ptr @t_img_png, i32 %rp)

  %rq = call i32 @check_roundtrip(i32 1, float 0x3F947AE140000000) ; 0.02
  call void @lml_test_record(ptr @t_img_qoi, i32 %rq)

  %rpf = call i32 @check_roundtrip(i32 2, float 0x3EE4F8B580000000) ; 1e-5
  %rhd = call i32 @check_roundtrip(i32 3, float 0x3F947AE140000000) ; 0.02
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

  ; H4: Encoder invalid-args / OOM / overflow / w=0 guards
  %h4r = call i32 @test_h4_encoders()
  call void @lml_test_record(ptr @t_img_h4, i32 %h4r)

  ; H5: QOI & HDR error-path cleanup (must free out_img and zero pixels ptr)
  %h5_pixp = getelementptr %struct.LmlImage, ptr %im, i64 0, i32 6
  %h5_q = call i32 @lml_qoi_decode(ptr @c_qoi_trunc, i64 26, ptr %im)
  %h5_qp = load ptr, ptr %h5_pixp, align 8
  %h5_h = call i32 @lml_hdr_decode(ptr @c_hdr_trunc, i64 26, ptr %im)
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

  ; Verify 256-entry U8 sRGB LUT matches @lml_srgb_to_linear bit-for-bit
  %slut = call i32 @test_srgb_u8_lut()
  call void @lml_test_record(ptr @t_img_srgb_lut, i32 %slut)

  ret void
}

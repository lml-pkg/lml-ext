; lml-ext/exr (exr_dwa.ll) -- Zero-CRT pure LLVM IR OpenEXR extended decompression codecs:
;   - OpenEXR canonical Huffman decoder (@lml_exr_huffman_decompress_u16)
;   - OpenEXR PIZ 2D Haar wavelet + LUT + Huffman (@lml_exr_wav2d_decode_inplace, @lml_exr_piz_decompress)
;   - OpenEXR PXR24 24-bit float / half / uint delta+zlib (@lml_exr_pxr24_decompress)
;   - OpenEXR DWAA/DWAB SIMD <4xf32>/<8xf32> AVX-order iDCT, CSC709, DwaToLinear LUT,
;     RLE/UNKNOWN/LossyDCT block decoder (@lml_exr_dwa_decompress)
;   - Unified block dispatcher (@lml_exr_decompress_block) & scanline/tiled/multipart raw decoder

; Private part-0 metadata shared by the two readers (see also the companion module).
; Table start/end, width, height, ymin, channel count, compression, tile width/height
; (zero for scanlines), multipart flag, preferred image format.
%struct.LmlExrMetadata = type { i32, i32, [4 x i32], [4 x i32], [8 x float], float, i32, float }
%struct.ExrHeader = type { i64, i64, i32, i32, i32, i32, i32, i32, i32, i32, i32, i64 }

; Channel descriptor passed to DWA & unified block decompressor (16 bytes, align 8)
%struct.LmlExrChannelDesc = type { ptr, i32, i32 }
; 0: name (null-terminated C string)
; 1: pixel_type (0=UINT, 1=HALF, 2=FLOAT)
; 2: p_linear (0 or 1)

; Huffman bit reader (48 bytes, align 16)
%struct.HufBitReader = type { ptr, i64, i64, i128, i32, i32 }
; 0: data, 1: len, 2: pos, 3: bitbuf (u128), 4: bitcnt (i32), 5: err

; Huffman primary decode table entry (16 bytes)
%struct.HufDecEntry = type { i32, i32, i32, i32 }
; 0: len (0 if long code bucket or empty), 1: lit (or long count), 2: long_off, 3: long_cursor

; DWA classification rule (24 bytes, align 8)
%struct.DwaRule = type { ptr, i32, i32, i32, i32 }
; 0: suffix (null-terminated), 1: scheme (0=Unknown,1=LossyDct,2=Rle), 2: pixel_type, 3: csc_idx (-1..2), 4: case_insensitive

; DWA prefix CSC grouping slot (24 bytes, align 8)
%struct.DwaPrefixSlot = type { ptr, i32, [3 x i32] }
; 0: prefix_ptr, 1: prefix_len, 2: idx[3] (-1 if unset)

declare i32 @lml_slice_eq(ptr captures(address_is_null), i32, ptr captures(address_is_null), i32, i32) nounwind memory(argmem: read)
declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare i32 @lml_str_len(ptr)
declare i32 @lml_str_eq(ptr, ptr)
declare i32 @lml_str_cmp(ptr captures(none), ptr captures(none)) nounwind memory(read)
declare void @llvm.memmove.p0.p0.i64(ptr, ptr, i64, i1)
declare { i64, i1 } @llvm.uadd.with.overflow.i64(i64, i64)
declare i32 @lml_str_eq_ascii_icase(ptr, ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1)
declare float @llvm.fabs.f32(float)
declare { i64, i1 } @llvm.umul.with.overflow.i64(i64, i64)

declare i32 @lml_zlib_decompress(ptr, i64, ptr, i64, ptr)
declare float @lml_half_to_f32(i16)
declare float @lml_powf(float, float)
declare void @lml_exr_yield()

; Bounded string length: returns offset of first NUL in [0, max_len), or -1 if none found.
define internal i64 @exr_strnlen(ptr captures(none) %p, i64 %max_len) nounwind memory(read) {
entry:
  %ok = icmp sgt i64 %max_len, 0
  br i1 %ok, label %loop, label %not_found
loop:
  %i = phi i64 [ 0, %entry ], [ %i1, %step ]
  %cp = getelementptr i8, ptr %p, i64 %i
  %c = load i8, ptr %cp, align 1
  %is_z = icmp eq i8 %c, 0
  br i1 %is_z, label %found, label %step
step:
  %i1 = add i64 %i, 1
  %more = icmp slt i64 %i1, %max_len
  br i1 %more, label %loop, label %not_found
found:
  ret i64 %i
not_found:
  ret i64 -1
}

; ============================================================================
; Static Tables & Legacy DWA Rules
; ============================================================================

@c_dwa_zigzag = private constant [64 x i8] [
  i8 0,  i8 1,  i8 5,  i8 6,  i8 14, i8 15, i8 27, i8 28,
  i8 2,  i8 4,  i8 7,  i8 13, i8 16, i8 26, i8 29, i8 42,
  i8 3,  i8 8,  i8 12, i8 17, i8 25, i8 30, i8 41, i8 43,
  i8 9,  i8 11, i8 18, i8 24, i8 31, i8 40, i8 44, i8 53,
  i8 10, i8 19, i8 23, i8 32, i8 39, i8 45, i8 52, i8 54,
  i8 20, i8 22, i8 33, i8 38, i8 46, i8 51, i8 55, i8 60,
  i8 21, i8 34, i8 37, i8 47, i8 50, i8 56, i8 59, i8 61,
  i8 35, i8 36, i8 48, i8 49, i8 57, i8 58, i8 62, i8 63
], align 16

@s_dwa_r = private unnamed_addr constant [2 x i8] c"r\00", align 1
@s_dwa_red = private unnamed_addr constant [4 x i8] c"red\00", align 1
@s_dwa_g = private unnamed_addr constant [2 x i8] c"g\00", align 1
@s_dwa_grn = private unnamed_addr constant [4 x i8] c"grn\00", align 1
@s_dwa_green = private unnamed_addr constant [6 x i8] c"green\00", align 1
@s_dwa_b = private unnamed_addr constant [2 x i8] c"b\00", align 1
@s_dwa_blu = private unnamed_addr constant [4 x i8] c"blu\00", align 1
@s_dwa_blue = private unnamed_addr constant [5 x i8] c"blue\00", align 1
@s_dwa_y = private unnamed_addr constant [2 x i8] c"y\00", align 1
@s_dwa_by = private unnamed_addr constant [3 x i8] c"by\00", align 1
@s_dwa_ry = private unnamed_addr constant [3 x i8] c"ry\00", align 1
@s_dwa_a = private unnamed_addr constant [2 x i8] c"a\00", align 1

@s_exr_channels = private unnamed_addr constant [9 x i8] c"channels\00", align 1
@s_exr_chlist = private unnamed_addr constant [7 x i8] c"chlist\00", align 1
@s_exr_compression = private unnamed_addr constant [12 x i8] c"compression\00", align 1
@s_exr_dataWindow = private unnamed_addr constant [11 x i8] c"dataWindow\00", align 1
@s_exr_box2i = private unnamed_addr constant [6 x i8] c"box2i\00", align 1
@s_exr_displayWindow = private unnamed_addr constant [14 x i8] c"displayWindow\00", align 1
@s_exr_lineOrder = private unnamed_addr constant [10 x i8] c"lineOrder\00", align 1
@s_exr_pixelAspectRatio = private unnamed_addr constant [17 x i8] c"pixelAspectRatio\00", align 1
@s_exr_float = private unnamed_addr constant [6 x i8] c"float\00", align 1
@s_exr_screenWindowCenter = private unnamed_addr constant [19 x i8] c"screenWindowCenter\00", align 1
@s_exr_v2f = private unnamed_addr constant [4 x i8] c"v2f\00", align 1
@s_exr_screenWindowWidth = private unnamed_addr constant [18 x i8] c"screenWindowWidth\00", align 1
@s_exr_tiles = private unnamed_addr constant [6 x i8] c"tiles\00", align 1
@s_exr_tiledesc = private unnamed_addr constant [9 x i8] c"tiledesc\00", align 1
@s_exr_type = private unnamed_addr constant [5 x i8] c"type\00", align 1
@s_exr_string = private unnamed_addr constant [7 x i8] c"string\00", align 1
@s_exr_name = private unnamed_addr constant [5 x i8] c"name\00", align 1
@s_exr_chunkCount = private unnamed_addr constant [11 x i8] c"chunkCount\00", align 1
@s_exr_int = private unnamed_addr constant [4 x i8] c"int\00", align 1
@s_exr_tiledimage = private unnamed_addr constant [11 x i8] c"tiledimage\00", align 1
@s_exr_scanlineimage = private unnamed_addr constant [14 x i8] c"scanlineimage\00", align 1
@s_exr_deeptile = private unnamed_addr constant [9 x i8] c"deeptile\00", align 1
@s_exr_deepscanline = private unnamed_addr constant [13 x i8] c"deepscanline\00", align 1

; Indices are also presence-mask bits. Size 0 denotes a variable-length value.
%struct.ExrAttr = type { ptr, ptr, i32 }
@md_chromaticities = private unnamed_addr constant [15 x i8] c"chromaticities\00", align 1
@md_renderTimeSeconds = private unnamed_addr constant [18 x i8] c"renderTimeSeconds\00", align 1
@md_samplesPerPixel = private unnamed_addr constant [16 x i8] c"samplesPerPixel\00", align 1
@md_MSE = private unnamed_addr constant [4 x i8] c"MSE\00", align 1
@md_worldToCamera = private unnamed_addr constant [14 x i8] c"worldToCamera\00", align 1
@md_worldToNDC = private unnamed_addr constant [11 x i8] c"worldToNDC\00", align 1
@md_m44f = private unnamed_addr constant [5 x i8] c"m44f\00", align 1
@exr_attrs = private constant [18 x %struct.ExrAttr] [
  %struct.ExrAttr { ptr @s_exr_channels, ptr @s_exr_chlist, i32 0 },
  %struct.ExrAttr { ptr @s_exr_compression, ptr @s_exr_compression, i32 1 },
  %struct.ExrAttr { ptr @s_exr_dataWindow, ptr @s_exr_box2i, i32 16 },
  %struct.ExrAttr { ptr @s_exr_displayWindow, ptr @s_exr_box2i, i32 16 },
  %struct.ExrAttr { ptr @s_exr_lineOrder, ptr @s_exr_lineOrder, i32 1 },
  %struct.ExrAttr { ptr @s_exr_pixelAspectRatio, ptr @s_exr_float, i32 4 },
  %struct.ExrAttr { ptr @s_exr_screenWindowCenter, ptr @s_exr_v2f, i32 8 },
  %struct.ExrAttr { ptr @s_exr_screenWindowWidth, ptr @s_exr_float, i32 4 },
  %struct.ExrAttr { ptr @s_exr_tiles, ptr @s_exr_tiledesc, i32 9 },
  %struct.ExrAttr { ptr @s_exr_type, ptr @s_exr_string, i32 0 },
  %struct.ExrAttr { ptr @s_exr_name, ptr @s_exr_string, i32 0 },
  %struct.ExrAttr { ptr @s_exr_chunkCount, ptr @s_exr_int, i32 4 },
  %struct.ExrAttr { ptr @md_chromaticities, ptr @md_chromaticities, i32 32 },
  %struct.ExrAttr { ptr @md_renderTimeSeconds, ptr @s_exr_float, i32 4 },
  %struct.ExrAttr { ptr @md_samplesPerPixel, ptr @s_exr_int, i32 4 },
  %struct.ExrAttr { ptr @md_MSE, ptr @s_exr_float, i32 4 },
  %struct.ExrAttr { ptr @md_worldToCamera, ptr @md_m44f, i32 64 },
  %struct.ExrAttr { ptr @md_worldToNDC, ptr @md_m44f, i32 64 }
]

; Lazy-initialized 65536-entry dwaCompressorToLinear half LUT
@g_dwa_to_linear = internal global [65536 x i16] zeroinitializer, align 16
@g_dwa_lut_ready = internal global i32 0, align 4

; ============================================================================
; Shared OpenEXR Utilities: LinesPerBlock, Exact FloatToHalf, RLE, Predictor
; ============================================================================

; API: Return scanlines per compression block (DWAB: 256). Zero marks an unsupported compression code.
define dso_local i32 @lml_exr_lines_per_block(i32 %comp) nounwind memory(none) {
entry:
  switch i32 %comp, label %ret0 [
    i32 0, label %ret1
    i32 1, label %ret1
    i32 2, label %ret1
    i32 3, label %ret16
    i32 4, label %ret32
    i32 5, label %ret16
    i32 8, label %ret32
    i32 9, label %ret256
  ]
ret0:
  ret i32 0
ret1:
  ret i32 1
ret16:
  ret i32 16
ret32:
  ret i32 32
ret256:
  ret i32 256
}

; Exact OpenEXR float_to_half (round-to-nearest-even) & optional F16C quiet-NaN mode.
define internal i16 @exr_dwa_f32_to_half(float %fv, i32 %f16c_nan) nounwind memory(none) {
entry:
  %vi = bitcast float %fv to i32
  %ui = and i32 %vi, 2147483647 ; 0x7FFFFFFF
  %sh16 = lshr i32 %vi, 16
  %ret0 = and i32 %sh16, 32768 ; 0x8000

  %ge_norm = icmp uge i32 %ui, 947912704 ; 0x38800000
  br i1 %ge_norm, label %chk_inf, label %chk_sub

chk_inf:
  %ge_inf = icmp uge i32 %ui, 2139095040 ; 0x7F800000
  br i1 %ge_inf, label %do_inf_nan, label %chk_ovf

do_inf_nan:
  %is_inf = icmp eq i32 %ui, 2139095040
  br i1 %is_inf, label %ret_inf, label %do_nan

ret_inf:
  %ri = or i32 %ret0, 31744 ; 0x7C00
  %ri16 = trunc i32 %ri to i16
  ret i16 %ri16

do_nan:
  %m0 = and i32 %ui, 8388607
  %m = lshr i32 %m0, 13
  %use_f16c = icmp ne i32 %f16c_nan, 0
  br i1 %use_f16c, label %nan_f16c, label %nan_std

nan_f16c:
  %nf0 = or i32 %ret0, 32256 ; 0x7E00
  %nf1 = or i32 %nf0, %m
  %nf16 = trunc i32 %nf1 to i16
  ret i16 %nf16

nan_std:
  %m_z = icmp eq i32 %m, 0
  %m_fix = select i1 %m_z, i32 1, i32 %m
  %ns0 = or i32 %ret0, 31744
  %ns1 = or i32 %ns0, %m_fix
  %ns16 = trunc i32 %ns1 to i16
  ret i16 %ns16

chk_ovf:
  %is_ovf = icmp ugt i32 %ui, 1199566847 ; 0x477FEFFF
  br i1 %is_ovf, label %ret_inf, label %do_norm

do_norm:
  %u1 = sub i32 %ui, 939524096 ; 0x38000000
  %lsb0 = lshr i32 %u1, 13
  %lsb = and i32 %lsb0, 1
  %u2 = add i32 %u1, 4095 ; 0x0FFF
  %u3 = add i32 %u2, %lsb
  %u4 = lshr i32 %u3, 13
  %rn = or i32 %ret0, %u4
  %rn16 = trunc i32 %rn to i16
  ret i16 %rn16

chk_sub:
  %under = icmp ult i32 %ui, 855638017 ; 0x33000001
  br i1 %under, label %ret_z, label %do_sub

ret_z:
  %rz16 = trunc i32 %ret0 to i16
  ret i16 %rz16

do_sub:
  %e = lshr i32 %ui, 23
  %shift = sub i32 126, %e ; 0x7E - e
  %m_lo = and i32 %ui, 8388607
  %mm = or i32 %m_lo, 8388608
  %rsh = sub i32 32, %shift
  %r = shl i32 %mm, %rsh
  %m_s = lshr i32 %mm, %shift
  %ret1 = or i32 %ret0, %m_s
  %gt_h = icmp ugt i32 %r, -2147483648 ; 0x80000000
  %eq_h = icmp eq i32 %r, -2147483648
  %odd0 = and i32 %ret1, 1
  %odd = icmp ne i32 %odd0, 0
  %tie = and i1 %eq_h, %odd
  %inc = or i1 %gt_h, %tie
  %inc32 = zext i1 %inc to i32
  %ret2 = add i32 %ret1, %inc32
  %rs16 = trunc i32 %ret2 to i16
  ret i16 %rs16
}

; OpenEXR RLE decompress with exact output length verification.
define internal i32 @exr_dwa_rle_decompress(ptr captures(none) %src, i64 %src_len, ptr captures(none) %dst, i64 %dst_len) nounwind {
entry:
  br label %loop
loop:
  %sp = phi i64 [ 0, %entry ], [ %sp_n, %next ]
  %dp = phi i64 [ 0, %entry ], [ %dp_n, %next ]
  %done = icmp sge i64 %sp, %src_len
  br i1 %done, label %chk_end, label %read_n
read_n:
  %np = getelementptr i8, ptr %src, i64 %sp
  %n8 = load i8, ptr %np, align 1
  %n = sext i8 %n8 to i64
  %sp1 = add i64 %sp, 1
  %is_lit = icmp slt i64 %n, 0
  br i1 %is_lit, label %do_lit, label %do_run
do_lit:
  %cnt_l = sub i64 0, %n
  %sp_l = add i64 %sp1, %cnt_l
  %dp_l = add i64 %dp, %cnt_l
  %ok_l0 = icmp sle i64 %sp_l, %src_len
  %ok_l1 = icmp sle i64 %dp_l, %dst_len
  %ok_l = and i1 %ok_l0, %ok_l1
  br i1 %ok_l, label %cpy_l, label %fail
cpy_l:
  %src_p = getelementptr i8, ptr %src, i64 %sp1
  %dst_p = getelementptr i8, ptr %dst, i64 %dp
  call void @llvm.memcpy.p0.p0.i64(ptr %dst_p, ptr %src_p, i64 %cnt_l, i1 false)
  br label %next
do_run:
  %cnt_r = add i64 %n, 1
  %sp_r = add i64 %sp1, 1
  %dp_r = add i64 %dp, %cnt_r
  %ok_r0 = icmp sle i64 %sp_r, %src_len
  %ok_r1 = icmp sle i64 %dp_r, %dst_len
  %ok_r = and i1 %ok_r0, %ok_r1
  br i1 %ok_r, label %fill_r, label %fail
fill_r:
  %vp = getelementptr i8, ptr %src, i64 %sp1
  %val = load i8, ptr %vp, align 1
  %rdst = getelementptr i8, ptr %dst, i64 %dp
  call void @llvm.memset.p0.i8.i64(ptr %rdst, i8 %val, i64 %cnt_r, i1 false)
  br label %next
next:
  %sp_n = phi i64 [ %sp_l, %cpy_l ], [ %sp_r, %fill_r ]
  %dp_n = phi i64 [ %dp_l, %cpy_l ], [ %dp_r, %fill_r ]
  br label %loop
chk_end:
  %exact = icmp eq i64 %dp, %dst_len
  %r = zext i1 %exact to i32
  ret i32 %r
fail:
  ret i32 0
}

; OpenEXR delta predictor undo (in-place on %tmp) + even/odd byte re-interleave to %dst.
define internal void @exr_dwa_unpredict_reorder(ptr captures(none) %tmp, ptr captures(none) %dst, i64 %n) nounwind {
entry:
  %gt1 = icmp sgt i64 %n, 1
  br i1 %gt1, label %p_loop, label %reinter
p_loop:
  %i = phi i64 [ 1, %entry ], [ %i1, %p_loop ]
  %im1 = sub i64 %i, 1
  %pm = getelementptr i8, ptr %tmp, i64 %im1
  %pc = getelementptr i8, ptr %tmp, i64 %i
  %a8 = load i8, ptr %pm, align 1
  %b8 = load i8, ptr %pc, align 1
  %a = zext i8 %a8 to i32
  %b = zext i8 %b8 to i32
  %s0 = add i32 %a, %b
  %s1 = sub i32 %s0, 128
  %sb = trunc i32 %s1 to i8
  store i8 %sb, ptr %pc, align 1
  %i1 = add i64 %i, 1
  %pmore = icmp slt i64 %i1, %n
  br i1 %pmore, label %p_loop, label %reinter
reinter:
  %np1 = add i64 %n, 1
  %half = lshr i64 %np1, 1
  br label %r_loop
r_loop:
  %di = phi i64 [ 0, %reinter ], [ %di2, %r_odd ]
  %t1 = phi i64 [ 0, %reinter ], [ %t1_n, %r_odd ]
  %t2 = phi i64 [ %half, %reinter ], [ %t2_n, %r_odd ]
  %done = icmp sge i64 %di, %n
  br i1 %done, label %fin, label %r_even
r_even:
  %p1 = getelementptr i8, ptr %tmp, i64 %t1
  %v1 = load i8, ptr %p1, align 1
  %dp0 = getelementptr i8, ptr %dst, i64 %di
  store i8 %v1, ptr %dp0, align 1
  %di1 = add i64 %di, 1
  %t1_n = add i64 %t1, 1
  %has_odd = icmp slt i64 %di1, %n
  br i1 %has_odd, label %r_odd, label %fin
r_odd:
  %p2 = getelementptr i8, ptr %tmp, i64 %t2
  %v2 = load i8, ptr %p2, align 1
  %dp1 = getelementptr i8, ptr %dst, i64 %di1
  store i8 %v2, ptr %dp1, align 1
  %t2_n = add i64 %t2, 1
  %di2 = add i64 %di, 2
  br label %r_loop
fin:
  ret void
}

; ============================================================================
; OpenEXR Canonical Huffman Decoder (internal_huf.c)
; ============================================================================

define internal i64 @huf_get_bits(i32 %nbits, ptr captures(none) %br) nounwind {
entry:
  %dp = getelementptr %struct.HufBitReader, ptr %br, i64 0, i32 0
  %lp = getelementptr %struct.HufBitReader, ptr %br, i64 0, i32 1
  %pp = getelementptr %struct.HufBitReader, ptr %br, i64 0, i32 2
  %cp = getelementptr %struct.HufBitReader, ptr %br, i64 0, i32 3
  %lcp = getelementptr %struct.HufBitReader, ptr %br, i64 0, i32 4
  %ep = getelementptr %struct.HufBitReader, ptr %br, i64 0, i32 5
  %data = load ptr, ptr %dp, align 8
  %len = load i64, ptr %lp, align 8
  %pos0 = load i64, ptr %pp, align 8
  %c0 = load i128, ptr %cp, align 16
  %lc0 = load i32, ptr %lcp, align 4
  br label %loop

loop:
  %pos = phi i64 [ %pos0, %entry ], [ %pos1, %take ]
  %c = phi i128 [ %c0, %entry ], [ %c1, %take ]
  %lc = phi i32 [ %lc0, %entry ], [ %lc1, %take ]
  %need = icmp slt i32 %lc, %nbits
  br i1 %need, label %chk_inb, label %extract

chk_inb:
  %inb = icmp slt i64 %pos, %len
  br i1 %inb, label %take, label %eof_err

take:
  %bp = getelementptr i8, ptr %data, i64 %pos
  %b8 = load i8, ptr %bp, align 1
  %b128 = zext i8 %b8 to i128
  %cs = shl i128 %c, 8
  %c1 = or i128 %cs, %b128
  %pos1 = add i64 %pos, 1
  %lc1 = add i32 %lc, 8
  br label %loop

eof_err:
  store i64 %pos, ptr %pp, align 8
  store i128 %c, ptr %cp, align 16
  store i32 %lc, ptr %lcp, align 4
  store i32 1, ptr %ep, align 4
  ret i64 0

extract:
  %nlc = sub i32 %lc, %nbits
  store i64 %pos, ptr %pp, align 8
  store i128 %c, ptr %cp, align 16
  store i32 %nlc, ptr %lcp, align 4
  %nlc128 = zext i32 %nlc to i128
  %nb64 = zext i32 %nbits to i64
  %sh128 = lshr i128 %c, %nlc128
  %sh = trunc i128 %sh128 to i64
  %one = shl i64 1, %nb64
  %mask = sub i64 %one, 1
  %val = and i64 %sh, %mask
  ret i64 %val
}

; Output symbol %po or RLE repeat if %po == %rlc. Returns 1 on success, 0 on error.
define internal i32 @huf_emit_code(i32 %po, i32 %rlc, ptr captures(none) %br, ptr captures(none) %in_buf, i64 %ie, ptr captures(none) %out_u16, i64 %out_len, ptr captures(none) %o_ptr) nounwind {
entry:
  %o = load i64, ptr %o_ptr, align 8
  %is_rlc = icmp eq i32 %po, %rlc
  br i1 %is_rlc, label %do_rlc, label %do_lit

do_lit:
  %inb = icmp slt i64 %o, %out_len
  br i1 %inb, label %st_lit, label %fail
st_lit:
  %op = getelementptr i16, ptr %out_u16, i64 %o
  %v16 = trunc i32 %po to i16
  store i16 %v16, ptr %op, align 2
  %o1 = add i64 %o, 1
  store i64 %o1, ptr %o_ptr, align 8
  ret i32 1

do_rlc:
  %pp = getelementptr %struct.HufBitReader, ptr %br, i64 0, i32 2
  %cp = getelementptr %struct.HufBitReader, ptr %br, i64 0, i32 3
  %lcp = getelementptr %struct.HufBitReader, ptr %br, i64 0, i32 4
  %pos0 = load i64, ptr %pp, align 8
  %c0 = load i128, ptr %cp, align 16
  %lc0 = load i32, ptr %lcp, align 4
  %need8 = icmp slt i32 %lc0, 8
  br i1 %need8, label %refill8, label %read_cs

refill8:
  %has_b = icmp slt i64 %pos0, %ie
  br i1 %has_b, label %take8, label %fail
take8:
  %bp = getelementptr i8, ptr %in_buf, i64 %pos0
  %b8 = load i8, ptr %bp, align 1
  %b128 = zext i8 %b8 to i128
  %cs0 = shl i128 %c0, 8
  %c1 = or i128 %cs0, %b128
  %pos1 = add i64 %pos0, 1
  %lc1 = add i32 %lc0, 8
  store i64 %pos1, ptr %pp, align 8
  store i128 %c1, ptr %cp, align 16
  br label %read_cs

read_cs:
  %c_use = phi i128 [ %c0, %do_rlc ], [ %c1, %take8 ]
  %lc_use = phi i32 [ %lc0, %do_rlc ], [ %lc1, %take8 ]
  %nlc = sub i32 %lc_use, 8
  store i32 %nlc, ptr %lcp, align 4
  %nlc128 = zext i32 %nlc to i128
  %sh128 = lshr i128 %c_use, %nlc128
  %sh = trunc i128 %sh128 to i64
  %cs = and i64 %sh, 255

  %has_prev = icmp sgt i64 %o, 0
  %o_end = add i64 %o, %cs
  %fit = icmp sle i64 %o_end, %out_len
  %ok = and i1 %has_prev, %fit
  br i1 %ok, label %chk_cs, label %fail

chk_cs:
  %cs_z = icmp eq i64 %cs, 0
  br i1 %cs_z, label %ok_ret, label %fill_init

fill_init:
  %om1 = sub i64 %o, 1
  %prevp = getelementptr i16, ptr %out_u16, i64 %om1
  %s = load i16, ptr %prevp, align 2
  br label %fill_loop

fill_loop:
  %oi = phi i64 [ %o, %fill_init ], [ %oi1, %fill_loop ]
  %dp = getelementptr i16, ptr %out_u16, i64 %oi
  store i16 %s, ptr %dp, align 2
  %oi1 = add i64 %oi, 1
  %more = icmp slt i64 %oi1, %o_end
  br i1 %more, label %fill_loop, label %fill_done

fill_done:
  store i64 %o_end, ptr %o_ptr, align 8
  br label %ok_ret

ok_ret:
  ret i32 1
fail:
  ret i32 0
}

; API: Unpack Huffman data into caller storage. The destination count is in u16 elements, the source length in bytes. Check status before use.
define dso_local i32 @lml_exr_huffman_decompress_u16(ptr %src, i64 %src_len, ptr %dst_u16, i64 %dst_count) nounwind {
entry:
  %br = alloca %struct.HufBitReader, align 16
  %ncnt = alloca [59 x i64], align 8
  %o_var = alloca i64, align 8

  %nn_s = icmp sge i64 %src_len, 0
  %nn_d = icmp sge i64 %dst_count, 0
  %need_s = icmp sgt i64 %src_len, 0
  %s_null = icmp eq ptr %src, null
  %bad_s = and i1 %need_s, %s_null
  %need_d = icmp sgt i64 %dst_count, 0
  %d_null = icmp eq ptr %dst_u16, null
  %bad_d = and i1 %need_d, %d_null
  %ok_p0 = xor i1 %bad_s, true
  %ok_p1 = xor i1 %bad_d, true
  %nn0 = and i1 %nn_s, %nn_d
  %nn1 = and i1 %ok_p0, %ok_p1
  %nn_ok = and i1 %nn0, %nn1
  br i1 %nn_ok, label %chk_len, label %fail

chk_len:
  %lt20 = icmp slt i64 %src_len, 20
  br i1 %lt20, label %chk_empty, label %read_hdr

chk_empty:
  %is0 = icmp eq i64 %dst_count, 0
  %er = zext i1 %is0 to i32
  ret i32 %er

read_hdr:
  %p_im = getelementptr i8, ptr %src, i64 0
  %p_iM = getelementptr i8, ptr %src, i64 4
  %p_table = getelementptr i8, ptr %src, i64 8
  %table32 = load i32, ptr %p_table, align 1
  %declared_table = zext i32 %table32 to i64
  %p_nb = getelementptr i8, ptr %src, i64 12
  %im32 = load i32, ptr %p_im, align 1
  %iM32 = load i32, ptr %p_iM, align 1
  %nb32 = load i32, ptr %p_nb, align 1
  %im = zext i32 %im32 to i64
  %iM = zext i32 %iM32 to i64
  %nbits = zext i32 %nb32 to i64

  %ok_im = icmp ult i64 %im, 65537 ; HUF_ENCSIZE
  %ok_iM = icmp ult i64 %iM, 65537
  %ok_ord = icmp ule i64 %im, %iM
  %nb7 = add i64 %nbits, 7
  %nbytes = lshr i64 %nb7, 3
  %min_sz = add i64 20, %nbytes
  %ok_sz = icmp sle i64 %min_sz, %src_len
  %a0 = and i1 %ok_im, %ok_iM
  %a1 = and i1 %ok_ord, %ok_sz
  %hdr_ok = and i1 %a0, %a1
  br i1 %hdr_ok, label %alloc_tbls, label %fail

alloc_tbls:
  ; hcode: 65537 * 8 = 524296 bytes; hdec: 16384 * 16 = 262144 bytes
  %hcode = call ptr @lml_alloc_zero(i64 524296)
  %hdec = call ptr @lml_alloc_zero(i64 262144)
  %hc_ok = icmp ne ptr %hcode, null
  %hd_ok = icmp ne ptr %hdec, null
  %al_ok = and i1 %hc_ok, %hd_ok
  br i1 %al_ok, label %unpack_init, label %fail_free2

unpack_init:
  %tbl_src = getelementptr i8, ptr %src, i64 20
  %tbl_max = sub i64 %src_len, 20
  %br0 = getelementptr %struct.HufBitReader, ptr %br, i64 0, i32 0
  %br1 = getelementptr %struct.HufBitReader, ptr %br, i64 0, i32 1
  %br2 = getelementptr %struct.HufBitReader, ptr %br, i64 0, i32 2
  %br3 = getelementptr %struct.HufBitReader, ptr %br, i64 0, i32 3
  %br4 = getelementptr %struct.HufBitReader, ptr %br, i64 0, i32 4
  %br5 = getelementptr %struct.HufBitReader, ptr %br, i64 0, i32 5
  store ptr %tbl_src, ptr %br0, align 8
  store i64 %tbl_max, ptr %br1, align 8
  store i64 0, ptr %br2, align 8
  store i128 0, ptr %br3, align 16
  store i32 0, ptr %br4, align 4
  store i32 0, ptr %br5, align 4
  %iMp1 = add i64 %iM, 1
  br label %unp_loop

unp_loop:
  %cur = phi i64 [ %im, %unpack_init ], [ %cur_n, %unp_next ]
  %u_done = icmp ugt i64 %cur, %iM
  br i1 %u_done, label %after_unpack, label %unp_step

unp_step:
  %lv = call i64 @huf_get_bits(i32 6, ptr %br)
  %uerr0 = load i32, ptr %br5, align 4
  %u_bad0 = icmp ne i32 %uerr0, 0
  br i1 %u_bad0, label %fail_free2, label %unp_chk

unp_chk:
  %is_long = icmp eq i64 %lv, 63 ; LONG_ZEROCODE_RUN
  br i1 %is_long, label %unp_long, label %unp_chk_short

unp_long:
  %zb = call i64 @huf_get_bits(i32 8, ptr %br)
  %uerr1 = load i32, ptr %br5, align 4
  %u_bad1 = icmp ne i32 %uerr1, 0
  br i1 %u_bad1, label %fail_free2, label %unp_long_ok
unp_long_ok:
  %zrun_l = add i64 %zb, 6 ; SHORTEST_LONG_RUN
  %cur_l = add i64 %cur, %zrun_l
  %ok_zl = icmp ule i64 %cur_l, %iMp1
  br i1 %ok_zl, label %unp_next, label %fail_free2

unp_chk_short:
  %is_short = icmp uge i64 %lv, 59 ; SHORT_ZEROCODE_RUN
  br i1 %is_short, label %unp_short, label %unp_lit

unp_short:
  %zrun_s = sub i64 %lv, 57 ; l - 59 + 2
  %cur_s = add i64 %cur, %zrun_s
  %ok_zs = icmp ule i64 %cur_s, %iMp1
  br i1 %ok_zs, label %unp_next, label %fail_free2

unp_lit:
  %hcp = getelementptr i64, ptr %hcode, i64 %cur
  store i64 %lv, ptr %hcp, align 8
  %cur_1 = add i64 %cur, 1
  br label %unp_next

unp_next:
  %cur_n = phi i64 [ %cur_l, %unp_long_ok ], [ %cur_s, %unp_short ], [ %cur_1, %unp_lit ]
  br label %unp_loop

after_unpack:
  %tbl_bytes = load i64, ptr %br2, align 8
  %nleft = sub i64 %tbl_max, %tbl_bytes
  ; Some writers leave tableLength zero. Otherwise it must account for
  ; exactly the bytes consumed, including the last partial byte.
  %unspecified = icmp eq i64 %declared_table, 0
  %table_exact = icmp eq i64 %declared_table, %tbl_bytes
  %table_ok = or i1 %unspecified, %table_exact
  %data_fit = icmp ule i64 %nbytes, %nleft
  %bits_fit = and i1 %table_ok, %data_fit
  br i1 %bits_fit, label %canon_init, label %fail_free2

canon_init:
  ; Build canonical Huffman code table (hufCanonicalCodeTable)
  %nc0 = getelementptr [59 x i64], ptr %ncnt, i64 0, i64 0
  call void @llvm.memset.p0.i8.i64(ptr %nc0, i8 0, i64 472, i1 false)
  br label %cn_cnt

cn_cnt:
  %ci = phi i64 [ 0, %canon_init ], [ %ci1, %cn_cnt ]
  %cp = getelementptr i64, ptr %hcode, i64 %ci
  %cl = load i64, ptr %cp, align 8
  %np = getelementptr [59 x i64], ptr %ncnt, i64 0, i64 %cl
  %nv = load i64, ptr %np, align 8
  %nv1 = add i64 %nv, 1
  store i64 %nv1, ptr %np, align 8
  %ci1 = add i64 %ci, 1
  %cm = icmp ult i64 %ci1, 65537
  br i1 %cm, label %cn_cnt, label %cn_code

cn_code:
  br label %cn_rev

cn_rev:
  %ri = phi i64 [ 58, %cn_code ], [ %ri1, %cn_pair ]
  %cc = phi i64 [ 0, %cn_code ], [ %ncc, %cn_pair ]
  %rnp = getelementptr [59 x i64], ptr %ncnt, i64 0, i64 %ri
  %rnv = load i64, ptr %rnp, align 8
  %sum_c = add i64 %cc, %rnv
  ; Every canonical level must pair exactly into parents. Dropping an
  ; unmatched node here would allow a shorter code to prefix a longer one.
  %odd = and i64 %sum_c, 1
  %paired = icmp eq i64 %odd, 0
  br i1 %paired, label %cn_pair, label %fail_free2
cn_pair:
  %ncc = lshr i64 %sum_c, 1
  store i64 %cc, ptr %rnp, align 8
  %ri1 = sub i64 %ri, 1
  %rm = icmp sgt i64 %ri1, 0
  br i1 %rm, label %cn_rev, label %cn_root
cn_root:
  %one_root = icmp eq i64 %ncc, 1
  br i1 %one_root, label %cn_assign, label %fail_free2

cn_assign:
  br label %cn_aloop

cn_aloop:
  %ai = phi i64 [ 0, %cn_assign ], [ %ai1, %cn_anext ]
  %ap = getelementptr i64, ptr %hcode, i64 %ai
  %al = load i64, ptr %ap, align 8
  %nz = icmp ugt i64 %al, 0
  br i1 %nz, label %cn_aset, label %cn_anext
cn_aset:
  %anp = getelementptr [59 x i64], ptr %ncnt, i64 0, i64 %al
  %ac = load i64, ptr %anp, align 8
  %ac1 = add i64 %ac, 1
  store i64 %ac1, ptr %anp, align 8
  %acs = shl i64 %ac, 6
  %ent = or i64 %al, %acs
  store i64 %ent, ptr %ap, align 8
  br label %cn_anext
cn_anext:
  %ai1 = add i64 %ai, 1
  %am = icmp ult i64 %ai1, 65537
  br i1 %am, label %cn_aloop, label %bdec_p1

; Build 14-bit decode table (Pass 1: populate short codes, count long codes)
bdec_p1:
  br label %bp1_loop

bp1_loop:
  %bi = phi i64 [ %im, %bdec_p1 ], [ %bi1, %bp1_next ]
  %tot_long = phi i64 [ 0, %bdec_p1 ], [ %tot_long_n, %bp1_next ]
  %bp1_done = icmp ugt i64 %bi, %iM
  br i1 %bp1_done, label %bdec_alloc_long, label %bp1_step

bp1_step:
  %bhcp = getelementptr i64, ptr %hcode, i64 %bi
  %bhcv = load i64, ptr %bhcp, align 8
  %bc = lshr i64 %bhcv, 6
  %bl64 = and i64 %bhcv, 63
  %bl = trunc i64 %bl64 to i32
  %chk_sh = lshr i64 %bc, %bl64
  %valid_c = icmp eq i64 %chk_sh, 0
  br i1 %valid_c, label %bp1_chk_len, label %fail_free2

bp1_chk_len:
  %is_lcode = icmp sgt i32 %bl, 14
  br i1 %is_lcode, label %bp1_long, label %bp1_chk_short

bp1_long:
  %lsh = sub i64 %bl64, 14
  %buck = lshr i64 %bc, %lsh
  %b_lenp = getelementptr %struct.HufDecEntry, ptr %hdec, i64 %buck, i32 0
  %b_cntp = getelementptr %struct.HufDecEntry, ptr %hdec, i64 %buck, i32 1
  %b_len = load i32, ptr %b_lenp, align 4
  %no_scol = icmp eq i32 %b_len, 0
  br i1 %no_scol, label %bp1_long_ok, label %fail_free2
bp1_long_ok:
  %b_cnt = load i32, ptr %b_cntp, align 4
  %b_cnt1 = add i32 %b_cnt, 1
  store i32 %b_cnt1, ptr %b_cntp, align 4
  %tl1 = add i64 %tot_long, 1
  br label %bp1_next

bp1_chk_short:
  %is_nz = icmp ne i32 %bl, 0
  br i1 %is_nz, label %bp1_short, label %bp1_next

bp1_short:
  %ssh = sub i64 14, %bl64
  %pl0 = shl i64 %bc, %ssh
  %scnt = shl i64 1, %ssh
  %pl_end = add i64 %pl0, %scnt
  %bi32 = trunc i64 %bi to i32
  br label %bp1_sloop

bp1_sloop:
  %pl = phi i64 [ %pl0, %bp1_short ], [ %pl1, %bp1_sok ]
  %slp = getelementptr %struct.HufDecEntry, ptr %hdec, i64 %pl, i32 0
  %svp = getelementptr %struct.HufDecEntry, ptr %hdec, i64 %pl, i32 1
  %ex_l = load i32, ptr %slp, align 4
  %ex_v = load i32, ptr %svp, align 4
  %c_l = icmp eq i32 %ex_l, 0
  %c_v = icmp eq i32 %ex_v, 0
  %no_col = and i1 %c_l, %c_v
  br i1 %no_col, label %bp1_sok, label %fail_free2
bp1_sok:
  store i32 %bl, ptr %slp, align 4
  store i32 %bi32, ptr %svp, align 4
  %pl1 = add i64 %pl, 1
  %sm = icmp ult i64 %pl1, %pl_end
  br i1 %sm, label %bp1_sloop, label %bp1_next

bp1_next:
  %tot_long_n = phi i64 [ %tl1, %bp1_long_ok ], [ %tot_long, %bp1_chk_short ], [ %tot_long, %bp1_sok ]
  %bi1 = add i64 %bi, 1
  br label %bp1_loop

bdec_alloc_long:
  %has_long = icmp ugt i64 %tot_long, 0
  br i1 %has_long, label %prefix_long, label %decode_init

prefix_long:
  %lbytes = shl i64 %tot_long, 2
  %lsyms_a = call ptr @lml_alloc_zero(i64 %lbytes)
  %ls_null = icmp eq ptr %lsyms_a, null
  br i1 %ls_null, label %fail_free2, label %pfx_loop

pfx_loop:
  %pk = phi i64 [ 0, %prefix_long ], [ %pk1, %pfx_next ]
  %poff = phi i32 [ 0, %prefix_long ], [ %poff_n, %pfx_next ]
  %p_lenp = getelementptr %struct.HufDecEntry, ptr %hdec, i64 %pk, i32 0
  %p_cntp = getelementptr %struct.HufDecEntry, ptr %hdec, i64 %pk, i32 1
  %p_len = load i32, ptr %p_lenp, align 4
  %p_cnt = load i32, ptr %p_cntp, align 4
  %is_lb0 = icmp eq i32 %p_len, 0
  %is_lb1 = icmp sgt i32 %p_cnt, 0
  %is_lb = and i1 %is_lb0, %is_lb1
  br i1 %is_lb, label %pfx_set, label %pfx_next
pfx_set:
  %p_offp = getelementptr %struct.HufDecEntry, ptr %hdec, i64 %pk, i32 2
  %p_curp = getelementptr %struct.HufDecEntry, ptr %hdec, i64 %pk, i32 3
  store i32 %poff, ptr %p_offp, align 4
  store i32 %poff, ptr %p_curp, align 4
  %poff1 = add i32 %poff, %p_cnt
  br label %pfx_next
pfx_next:
  %poff_n = phi i32 [ %poff1, %pfx_set ], [ %poff, %pfx_loop ]
  %pk1 = add i64 %pk, 1
  %pmore = icmp ult i64 %pk1, 16384
  br i1 %pmore, label %pfx_loop, label %bp2_loop

; Pass 2: populate flat long_syms array
bp2_loop:
  %b2i = phi i64 [ %im, %pfx_next ], [ %b2i1, %bp2_next ]
  %b2_done = icmp ugt i64 %b2i, %iM
  br i1 %b2_done, label %decode_init, label %bp2_step
bp2_step:
  %b2p = getelementptr i64, ptr %hcode, i64 %b2i
  %b2v = load i64, ptr %b2p, align 8
  %b2l = and i64 %b2v, 63
  %b2_is_l = icmp ugt i64 %b2l, 14
  br i1 %b2_is_l, label %bp2_put, label %bp2_next
bp2_put:
  %b2c = lshr i64 %b2v, 6
  %b2sh = sub i64 %b2l, 14
  %b2bk = lshr i64 %b2c, %b2sh
  %b2cp = getelementptr %struct.HufDecEntry, ptr %hdec, i64 %b2bk, i32 3
  %b2pos = load i32, ptr %b2cp, align 4
  %b2pos1 = add i32 %b2pos, 1
  store i32 %b2pos1, ptr %b2cp, align 4
  %b2pos64 = zext i32 %b2pos to i64
  %lsp = getelementptr i32, ptr %lsyms_a, i64 %b2pos64
  %b2i32 = trunc i64 %b2i to i32
  store i32 %b2i32, ptr %lsp, align 4
  br label %bp2_next
bp2_next:
  %b2i1 = add i64 %b2i, 1
  br label %bp2_loop

; Main Huffman Bitstream Decode (hufDecode)
decode_init:
  %long_syms = phi ptr [ null, %bdec_alloc_long ], [ %lsyms_a, %bp2_loop ]
  %data_off = add i64 20, %tbl_bytes
  %in_buf = getelementptr i8, ptr %src, i64 %data_off
  %ie = add i64 %nbytes, 0
  store ptr %in_buf, ptr %br0, align 8
  store i64 %ie, ptr %br1, align 8
  store i64 0, ptr %br2, align 8
  store i128 0, ptr %br3, align 16
  store i32 0, ptr %br4, align 4
  store i32 0, ptr %br5, align 4
  store i64 0, ptr %o_var, align 8
  br label %dec_outer

dec_outer:
  %dpos = load i64, ptr %br2, align 8
  %d_more = icmp slt i64 %dpos, %ie
  br i1 %d_more, label %dec_read_byte, label %dec_tail

dec_read_byte:
  %dbp = getelementptr i8, ptr %in_buf, i64 %dpos
  %db8 = load i8, ptr %dbp, align 1
  %db128 = zext i8 %db8 to i128
  %dc0 = load i128, ptr %br3, align 16
  %dlc0 = load i32, ptr %br4, align 4
  %dcs = shl i128 %dc0, 8
  %dc1 = or i128 %dcs, %db128
  %dpos1 = add i64 %dpos, 1
  %dlc1 = add i32 %dlc0, 8
  store i64 %dpos1, ptr %br2, align 8
  store i128 %dc1, ptr %br3, align 16
  store i32 %dlc1, ptr %br4, align 4
  br label %dec_inner

dec_inner:
  %ilc = load i32, ptr %br4, align 4
  %ge14 = icmp sge i32 %ilc, 14
  br i1 %ge14, label %dec_lookup, label %dec_outer

dec_lookup:
  %ic = load i128, ptr %br3, align 16
  %ish = sub i32 %ilc, 14
  %ish128 = zext i32 %ish to i128
  %doff0_128 = lshr i128 %ic, %ish128
  %doff0 = trunc i128 %doff0_128 to i64
  %doff = and i64 %doff0, 16383
  %d_lenp = getelementptr %struct.HufDecEntry, ptr %hdec, i64 %doff, i32 0
  %d_litp = getelementptr %struct.HufDecEntry, ptr %hdec, i64 %doff, i32 1
  %d_len = load i32, ptr %d_lenp, align 4
  %d_lit = load i32, ptr %d_litp, align 4
  %is_sc = icmp ne i32 %d_len, 0
  br i1 %is_sc, label %dec_short, label %dec_long

dec_short:
  %s_fit = icmp sle i32 %d_len, %ilc
  br i1 %s_fit, label %dec_short_ok, label %fail_free3
dec_short_ok:
  %nlc_s = sub i32 %ilc, %d_len
  store i32 %nlc_s, ptr %br4, align 4
  %eok_s = call i32 @huf_emit_code(i32 %d_lit, i32 %iM32, ptr %br, ptr %in_buf, i64 %ie, ptr %dst_u16, i64 %dst_count, ptr %o_var)
  %es_good = icmp ne i32 %eok_s, 0
  br i1 %es_good, label %dec_inner, label %fail_free3

dec_long:
  %has_ls = icmp sgt i32 %d_lit, 0
  br i1 %has_ls, label %dec_long_init, label %fail_free3

dec_long_init:
  %d_offp = getelementptr %struct.HufDecEntry, ptr %hdec, i64 %doff, i32 2
  %lbase = load i32, ptr %d_offp, align 4
  %lbase64 = zext i32 %lbase to i64
  %lcnt64 = zext i32 %d_lit to i64
  br label %dl_loop

dl_loop:
  %lj = phi i64 [ 0, %dec_long_init ], [ %lj1, %dl_next ]
  %l_miss = icmp uge i64 %lj, %lcnt64
  br i1 %l_miss, label %fail_free3, label %dl_step

dl_step:
  %lidx = add i64 %lbase64, %lj
  %lsymp = getelementptr i32, ptr %long_syms, i64 %lidx
  %lsym = load i32, ptr %lsymp, align 4
  %lsym64 = zext i32 %lsym to i64
  %lhcp = getelementptr i64, ptr %hcode, i64 %lsym64
  %lhcv = load i64, ptr %lhcp, align 8
  %ll64 = and i64 %lhcv, 63
  %ll = trunc i64 %ll64 to i32
  %lcode = lshr i64 %lhcv, 6
  br label %dl_refill

dl_refill:
  %rlc = load i32, ptr %br4, align 4
  %rpos = load i64, ptr %br2, align 8
  %need_l = icmp slt i32 %rlc, %ll
  %has_in = icmp slt i64 %rpos, %ie
  %do_ref = and i1 %need_l, %has_in
  br i1 %do_ref, label %dl_take, label %dl_cmp

dl_take:
  %rbp = getelementptr i8, ptr %in_buf, i64 %rpos
  %rb8 = load i8, ptr %rbp, align 1
  %rb128 = zext i8 %rb8 to i128
  %rc0 = load i128, ptr %br3, align 16
  %rcs = shl i128 %rc0, 8
  %rc1 = or i128 %rcs, %rb128
  %rpos1 = add i64 %rpos, 1
  %rlc1 = add i32 %rlc, 8
  store i64 %rpos1, ptr %br2, align 8
  store i128 %rc1, ptr %br3, align 16
  store i32 %rlc1, ptr %br4, align 4
  br label %dl_refill

dl_cmp:
  %enough = icmp sge i32 %rlc, %ll
  br i1 %enough, label %dl_chk_match, label %dl_next

dl_chk_match:
  %rc_m = load i128, ptr %br3, align 16
  %msh = sub i32 %rlc, %ll
  %msh128 = zext i32 %msh to i128
  %mb0_128 = lshr i128 %rc_m, %msh128
  %mb0 = trunc i128 %mb0_128 to i64
  %mone = shl i64 1, %ll64
  %mmask = sub i64 %mone, 1
  %mb = and i64 %mb0, %mmask
  %matched = icmp eq i64 %mb, %lcode
  br i1 %matched, label %dl_found, label %dl_next

dl_found:
  store i32 %msh, ptr %br4, align 4
  %eok_l = call i32 @huf_emit_code(i32 %lsym, i32 %iM32, ptr %br, ptr %in_buf, i64 %ie, ptr %dst_u16, i64 %dst_count, ptr %o_var)
  %el_good = icmp ne i32 %eok_l, 0
  br i1 %el_good, label %dec_inner, label %fail_free3

dl_next:
  %lj1 = add i64 %lj, 1
  br label %dl_loop

; Remaining trailing short codes
dec_tail:
  %ni_rem = and i64 %nbits, 7
  %pad_b0 = sub i64 8, %ni_rem
  %pad_b = and i64 %pad_b0, 7
  %pad_b32 = trunc i64 %pad_b to i32
  %pad_b128 = zext i64 %pad_b to i128
  %tc0 = load i128, ptr %br3, align 16
  %tlc0 = load i32, ptr %br4, align 4
  %pad_ok = icmp sge i32 %tlc0, %pad_b32
  br i1 %pad_ok, label %dec_tail_go, label %fail_free3
dec_tail_go:
  %tc1 = lshr i128 %tc0, %pad_b128
  %tlc1 = sub i32 %tlc0, %pad_b32
  store i128 %tc1, ptr %br3, align 16
  store i32 %tlc1, ptr %br4, align 4
  br label %tail_loop

tail_loop:
  %tlc = load i32, ptr %br4, align 4
  %t_more = icmp sgt i32 %tlc, 0
  br i1 %t_more, label %tail_step, label %dec_check_done

tail_step:
  %tc = load i128, ptr %br3, align 16
  %t_lt14 = icmp slt i32 %tlc, 14
  br i1 %t_lt14, label %tail_short, label %fail_free3
tail_short:
  %tsh = sub i32 14, %tlc
  %tsh128 = zext i32 %tsh to i128
  %toff0_128 = shl i128 %tc, %tsh128
  %toff0 = trunc i128 %toff0_128 to i64
  %toff = and i64 %toff0, 16383
  %t_lenp = getelementptr %struct.HufDecEntry, ptr %hdec, i64 %toff, i32 0
  %t_litp = getelementptr %struct.HufDecEntry, ptr %hdec, i64 %toff, i32 1
  %t_len = load i32, ptr %t_lenp, align 4
  %t_lit = load i32, ptr %t_litp, align 4
  %t_ok0 = icmp ne i32 %t_len, 0
  %t_ok1 = icmp sle i32 %t_len, %tlc
  %t_ok = and i1 %t_ok0, %t_ok1
  br i1 %t_ok, label %tail_emit, label %fail_free3

tail_emit:
  %nlc_t = sub i32 %tlc, %t_len
  store i32 %nlc_t, ptr %br4, align 4
  %eok_t = call i32 @huf_emit_code(i32 %t_lit, i32 %iM32, ptr %br, ptr %in_buf, i64 %ie, ptr %dst_u16, i64 %dst_count, ptr %o_var)
  %et_good = icmp ne i32 %eok_t, 0
  br i1 %et_good, label %tail_loop, label %fail_free3

dec_check_done:
  %final_o = load i64, ptr %o_var, align 8
  %exact_o = icmp eq i64 %final_o, %dst_count
  %ls_nz = icmp ne ptr %long_syms, null
  br i1 %ls_nz, label %free_ls_ok, label %free_2_ok
free_ls_ok:
  call void @lml_free(ptr %long_syms)
  br label %free_2_ok
free_2_ok:
  call void @lml_free(ptr %hcode)
  call void @lml_free(ptr %hdec)
  %res = zext i1 %exact_o to i32
  ret i32 %res

fail_free3:
  %ls_nz_f = icmp ne ptr %long_syms, null
  br i1 %ls_nz_f, label %free_ls_f, label %fail_free2
free_ls_f:
  call void @lml_free(ptr %long_syms)
  br label %fail_free2

fail_free2:
  %hc_nz = icmp ne ptr %hcode, null
  br i1 %hc_nz, label %fr_hc, label %chk_hd_f
fr_hc:
  call void @lml_free(ptr %hcode)
  br label %chk_hd_f
chk_hd_f:
  %hd_nz = icmp ne ptr %hdec, null
  br i1 %hd_nz, label %fr_hd, label %fail
fr_hd:
  call void @lml_free(ptr %hdec)
  br label %fail

fail:
  ret i32 0
}

; ============================================================================
; OpenEXR PIZ 2D Wavelet Transform & Block Decompressor (internal_piz.c)
; ============================================================================

define internal void @piz_wdec14(i16 %l, i16 %h, ptr captures(none) %out_a, ptr captures(none) %out_b) nounwind {
entry:
  %li = sext i16 %l to i32
  %hi = sext i16 %h to i32
  %hb = and i32 %hi, 1
  %hs = ashr i32 %hi, 1
  %a0 = add i32 %li, %hb
  %ai = add i32 %a0, %hs
  %bi = sub i32 %ai, %hi
  %a16 = trunc i32 %ai to i16
  %b16 = trunc i32 %bi to i16
  store i16 %a16, ptr %out_a, align 2
  store i16 %b16, ptr %out_b, align 2
  ret void
}

define internal void @piz_wdec16(i16 %l, i16 %h, ptr captures(none) %out_a, ptr captures(none) %out_b) nounwind {
entry:
  %m = zext i16 %l to i32
  %d = zext i16 %h to i32
  %ds = lshr i32 %d, 1
  %bb0 = sub i32 %m, %ds
  %bb = and i32 %bb0, 65535
  %aa0 = add i32 %d, %bb
  %aa1 = sub i32 %aa0, 32768
  %aa = and i32 %aa1, 65535
  %a16 = trunc i32 %aa to i16
  %b16 = trunc i32 %bb to i16
  store i16 %a16, ptr %out_a, align 2
  store i16 %b16, ptr %out_b, align 2
  ret void
}

define internal void @exr_wav2d_decode_i64(ptr captures(none) %buf, i64 %i0, i32 %nx, i64 %ox64, i32 %ny, i64 %oy64, i16 %mx) nounwind {
entry:
  %t00 = alloca i16, align 2
  %t01 = alloca i16, align 2
  %t10 = alloca i16, align 2
  %t11 = alloca i16, align 2

  %mx32 = zext i16 %mx to i32
  %w14 = icmp ult i32 %mx32, 16384 ; 1 << 14
  %gt = icmp sgt i32 %nx, %ny
  %n = select i1 %gt, i32 %ny, i32 %nx
  %n_ok = icmp sgt i32 %n, 1
  br i1 %n_ok, label %find_p_init, label %fin

find_p_init:
  %n64 = zext i32 %n to i64
  br label %find_p

find_p:
  %pf = phi i64 [ 1, %find_p_init ], [ %pf1, %find_p ]
  %le_n = icmp ule i64 %pf, %n64
  %pf1 = shl i64 %pf, 1
  br i1 %le_n, label %find_p, label %init_lvl

init_lvl:
  %p2_64_0 = lshr i64 %pf, 1
  %p_64_0 = lshr i64 %p2_64_0, 1
  %p2_0 = trunc i64 %p2_64_0 to i32
  %p_0 = trunc i64 %p_64_0 to i32
  %nx64 = sext i32 %nx to i64
  %ny64 = sext i32 %ny to i64
  br label %lvl_loop

lvl_loop:
  %p = phi i32 [ %p_0, %init_lvl ], [ %p_next, %lvl_next ]
  %p2 = phi i32 [ %p2_0, %init_lvl ], [ %p, %lvl_next ]
  %ge1 = icmp sge i32 %p, 1
  br i1 %ge1, label %lvl_body, label %fin

lvl_body:
  %p64 = sext i32 %p to i64
  %p2_64 = sext i32 %p2 to i64
  %ny_m = sub i64 %ny64, %p2_64
  %ey_off = mul i64 %oy64, %ny_m
  %ey = add i64 %i0, %ey_off
  %oy1 = mul i64 %oy64, %p64
  %oy2 = mul i64 %oy64, %p2_64
  %ox1 = mul i64 %ox64, %p64
  %ox2 = mul i64 %ox64, %p2_64
  %nx_m = sub i64 %nx64, %p2_64
  %ex_span = mul i64 %ox64, %nx_m
  br label %y_loop

y_loop:
  %py = phi i64 [ %i0, %lvl_body ], [ %py_n, %y_next ]
  %y_in = icmp sle i64 %py, %ey
  br i1 %y_in, label %x_init, label %odd_line_chk

x_init:
  %ex = add i64 %py, %ex_span
  br label %x_loop

x_loop:
  %px = phi i64 [ %py, %x_init ], [ %px_n, %x_next ]
  %x_in = icmp sle i64 %px, %ex
  br i1 %x_in, label %x_body, label %odd_col_chk

x_body:
  %p01 = add i64 %px, %ox1
  %p10 = add i64 %px, %oy1
  %p11 = add i64 %p10, %ox1
  %q00 = getelementptr i16, ptr %buf, i64 %px
  %q01 = getelementptr i16, ptr %buf, i64 %p01
  %q10 = getelementptr i16, ptr %buf, i64 %p10
  %q11 = getelementptr i16, ptr %buf, i64 %p11
  %v00 = load i16, ptr %q00, align 2
  %v01 = load i16, ptr %q01, align 2
  %v10 = load i16, ptr %q10, align 2
  %v11 = load i16, ptr %q11, align 2
  br i1 %w14, label %do_w14, label %do_w16

do_w14:
  call void @piz_wdec14(i16 %v00, i16 %v10, ptr %t00, ptr %t10)
  call void @piz_wdec14(i16 %v01, i16 %v11, ptr %t01, ptr %t11)
  %a00 = load i16, ptr %t00, align 2
  %a01 = load i16, ptr %t01, align 2
  %a10 = load i16, ptr %t10, align 2
  %a11 = load i16, ptr %t11, align 2
  call void @piz_wdec14(i16 %a00, i16 %a01, ptr %q00, ptr %q01)
  call void @piz_wdec14(i16 %a10, i16 %a11, ptr %q10, ptr %q11)
  br label %x_next

do_w16:
  call void @piz_wdec16(i16 %v00, i16 %v10, ptr %t00, ptr %t10)
  call void @piz_wdec16(i16 %v01, i16 %v11, ptr %t01, ptr %t11)
  %b00 = load i16, ptr %t00, align 2
  %b01 = load i16, ptr %t01, align 2
  %b10 = load i16, ptr %t10, align 2
  %b11 = load i16, ptr %t11, align 2
  call void @piz_wdec16(i16 %b00, i16 %b01, ptr %q00, ptr %q01)
  call void @piz_wdec16(i16 %b10, i16 %b11, ptr %q10, ptr %q11)
  br label %x_next

x_next:
  %px_n = add i64 %px, %ox2
  br label %x_loop

odd_col_chk:
  %nx_odd = and i32 %nx, %p
  %has_oc = icmp ne i32 %nx_odd, 0
  br i1 %has_oc, label %do_odd_col, label %y_next

do_odd_col:
  %oc_p10 = add i64 %px, %oy1
  %oc_q0 = getelementptr i16, ptr %buf, i64 %px
  %oc_q1 = getelementptr i16, ptr %buf, i64 %oc_p10
  %oc_v0 = load i16, ptr %oc_q0, align 2
  %oc_v1 = load i16, ptr %oc_q1, align 2
  br i1 %w14, label %oc_14, label %oc_16
oc_14:
  call void @piz_wdec14(i16 %oc_v0, i16 %oc_v1, ptr %oc_q0, ptr %oc_q1)
  br label %y_next
oc_16:
  call void @piz_wdec16(i16 %oc_v0, i16 %oc_v1, ptr %oc_q0, ptr %oc_q1)
  br label %y_next

y_next:
  %py_n = add i64 %py, %oy2
  br label %y_loop

odd_line_chk:
  %ny_odd = and i32 %ny, %p
  %has_ol = icmp ne i32 %ny_odd, 0
  br i1 %has_ol, label %ol_init, label %lvl_next

ol_init:
  %ol_ex = add i64 %py, %ex_span
  br label %ol_loop

ol_loop:
  %ol_px = phi i64 [ %py, %ol_init ], [ %ol_px_n, %ol_next ]
  %ol_in = icmp sle i64 %ol_px, %ol_ex
  br i1 %ol_in, label %ol_body, label %lvl_next

ol_body:
  %ol_p01 = add i64 %ol_px, %ox1
  %ol_q0 = getelementptr i16, ptr %buf, i64 %ol_px
  %ol_q1 = getelementptr i16, ptr %buf, i64 %ol_p01
  %ol_v0 = load i16, ptr %ol_q0, align 2
  %ol_v1 = load i16, ptr %ol_q1, align 2
  br i1 %w14, label %ol_14, label %ol_16
ol_14:
  call void @piz_wdec14(i16 %ol_v0, i16 %ol_v1, ptr %ol_q0, ptr %ol_q1)
  br label %ol_next
ol_16:
  call void @piz_wdec16(i16 %ol_v0, i16 %ol_v1, ptr %ol_q0, ptr %ol_q1)
  br label %ol_next

ol_next:
  %ol_px_n = add i64 %ol_px, %ox2
  br label %ol_loop

lvl_next:
  %p_next = lshr i32 %p, 1
  br label %lvl_loop

fin:
  ret void
}

; Public ABI wrapper delegating to 64-bit stride implementation
; API: Overwrite the strided wavelet buffer with reconstructed values. Supply element offsets and strides, not byte counts.
define dso_local void @lml_exr_wav2d_decode_inplace(ptr %buf, i64 %i0, i32 %nx, i32 %ox, i32 %ny, i32 %oy, i16 %mx) nounwind {
entry:
  %b_nn = icmp ne ptr %buf, null
  %ox_p = icmp sgt i32 %ox, 0
  %oy_p = icmp sgt i32 %oy, 0
  %ok0 = and i1 %b_nn, %ox_p
  %ok = and i1 %ok0, %oy_p
  br i1 %ok, label %go, label %ret_v
go:
  %ox64 = sext i32 %ox to i64
  %oy64 = sext i32 %oy to i64
  call void @exr_wav2d_decode_i64(ptr %buf, i64 %i0, i32 %nx, i64 %ox64, i32 %ny, i64 %oy64, i16 %mx)
  ret void
ret_v:
  ret void
}

; API: Decode PIZ with channel types. Supply the exact output byte size and block dimensions. Use output only on success.
define dso_local i32 @lml_exr_piz_decompress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_len, ptr %ch_types, i32 %n_ch, i32 %width, i32 %height) nounwind {
entry:
  %bitmap = alloca [8192 x i8], align 16
  %s_nn = icmp ne ptr %src, null
  %d_nn = icmp ne ptr %dst, null
  %c_nn = icmp ne ptr %ch_types, null
  %ge4 = icmp sge i64 %src_len, 4
  %odd_dst = and i64 %dst_len, 1
  %even_dst = icmp eq i64 %odd_dst, 0
  %ok_w0 = icmp sgt i32 %width, 0
  %ok_w1 = icmp sle i32 %width, 1073741824 ; <= 2^30
  %ok_h0 = icmp sgt i32 %height, 0
  %ok_h1 = icmp sle i32 %height, 1073741824
  %ok_nc0 = icmp sgt i32 %n_ch, 0
  %ok_nc1 = icmp sle i32 %n_ch, 64
  %p0 = and i1 %s_nn, %d_nn
  %p1 = and i1 %p0, %c_nn
  %a0 = and i1 %ge4, %even_dst
  %ok_w = and i1 %ok_w0, %ok_w1
  %ok_h = and i1 %ok_h0, %ok_h1
  %ok_nc = and i1 %ok_nc0, %ok_nc1
  %a1 = and i1 %ok_w, %ok_h
  %a2 = and i1 %a0, %a1
  %a3 = and i1 %a2, %ok_nc
  %ok0 = and i1 %a3, %p1
  br i1 %ok0, label %verify_sz, label %fail

verify_sz:
  br label %sz_loop
sz_loop:
  %si = phi i32 [ 0, %verify_sz ], [ %si1, %sz_acc ]
  %bpp = phi i64 [ 0, %verify_sz ], [ %bpp1, %sz_acc ]
  %si64 = sext i32 %si to i64
  %tp = getelementptr i32, ptr %ch_types, i64 %si64
  %tv = load i32, ptr %tp, align 4
  %tv_ok = icmp ule i32 %tv, 2
  br i1 %tv_ok, label %sz_acc, label %fail
sz_acc:
  %is_h = icmp eq i32 %tv, 1
  %cb = select i1 %is_h, i64 2, i64 4
  %bpp1 = add i64 %bpp, %cb
  %si1 = add i32 %si, 1
  %sm = icmp slt i32 %si1, %n_ch
  br i1 %sm, label %sz_loop, label %chk_sz

chk_sz:
  %w64 = sext i32 %width to i64
  %h64 = sext i32 %height to i64
  %wh_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %w64, i64 %h64)
  %wh = extractvalue { i64, i1 } %wh_ov, 0
  %ov1 = extractvalue { i64, i1 } %wh_ov, 1
  %ex_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %wh, i64 %bpp1)
  %exp_sz = extractvalue { i64, i1 } %ex_ov, 0
  %ov2 = extractvalue { i64, i1 } %ex_ov, 1
  %any_ov = or i1 %ov1, %ov2
  %no_ov = xor i1 %any_ov, true
  %eq_sz = icmp eq i64 %exp_sz, %dst_len
  %sz_ok = and i1 %no_ov, %eq_sz
  br i1 %sz_ok, label %read_bmap, label %fail

read_bmap:
  %bm0 = getelementptr [8192 x i8], ptr %bitmap, i64 0, i64 0
  call void @llvm.memset.p0.i8.i64(ptr %bm0, i8 0, i64 8192, i1 false)
  %min_nz16 = load i16, ptr %src, align 1
  %max_p = getelementptr i8, ptr %src, i64 2
  %max_nz16 = load i16, ptr %max_p, align 1
  %min_nz = zext i16 %min_nz16 to i64
  %max_nz = zext i16 %max_nz16 to i64
  %max_ok = icmp ult i64 %max_nz, 8192
  br i1 %max_ok, label %chk_range, label %fail

chk_range:
  %has_bm = icmp ule i64 %min_nz, %max_nz
  br i1 %has_bm, label %copy_bm, label %after_bm

copy_bm:
  %bm_d = sub i64 %max_nz, %min_nz
  %bm_cnt = add i64 %bm_d, 1
  %bm_end = add i64 4, %bm_cnt
  %bm_fit = icmp sle i64 %bm_end, %src_len
  br i1 %bm_fit, label %do_copy_bm, label %fail

do_copy_bm:
  %bm_src = getelementptr i8, ptr %src, i64 4
  %bm_dst = getelementptr [8192 x i8], ptr %bitmap, i64 0, i64 %min_nz
  call void @llvm.memcpy.p0.p0.i64(ptr %bm_dst, ptr %bm_src, i64 %bm_cnt, i1 false)
  br label %after_bm

after_bm:
  %nbytes = phi i64 [ 4, %chk_range ], [ %bm_end, %do_copy_bm ]
  %hb_end = add i64 %nbytes, 4
  %hb_fit = icmp sle i64 %hb_end, %src_len
  br i1 %hb_fit, label %read_hufsz, label %fail

read_hufsz:
  %hbp = getelementptr i8, ptr %src, i64 %nbytes
  %hufbytes32 = load i32, ptr %hbp, align 1
  %hufbytes = sext i32 %hufbytes32 to i64
  %rem_h = sub i64 %src_len, %hb_end
  %hf_ok = icmp ule i64 %hufbytes, %rem_h
  br i1 %hf_ok, label %build_lut, label %fail

build_lut:
  %lut = call ptr @lml_alloc_zero(i64 131072) ; 65536 * 2
  %wavbuf = call ptr @lml_alloc_zero(i64 %dst_len)
  %l_ok = icmp ne ptr %lut, null
  %w_ok = icmp ne ptr %wavbuf, null
  %lw_ok = and i1 %l_ok, %w_ok
  br i1 %lw_ok, label %lut_loop, label %fail_free

lut_loop:
  %li = phi i64 [ 0, %build_lut ], [ %li1, %lut_next ]
  %lk = phi i64 [ 0, %build_lut ], [ %lk_n, %lut_next ]
  %is0 = icmp eq i64 %li, 0
  br i1 %is0, label %lut_set, label %lut_chk
lut_chk:
  %bidx = lshr i64 %li, 3
  %bbit = and i64 %li, 7
  %bbit32 = trunc i64 %bbit to i32
  %bmp = getelementptr [8192 x i8], ptr %bitmap, i64 0, i64 %bidx
  %bmv = load i8, ptr %bmp, align 1
  %bm32 = zext i8 %bmv to i32
  %sh_b = lshr i32 %bm32, %bbit32
  %on = and i32 %sh_b, 1
  %is_on = icmp ne i32 %on, 0
  br i1 %is_on, label %lut_set, label %lut_next
lut_set:
  %lp = getelementptr i16, ptr %lut, i64 %lk
  %li16 = trunc i64 %li to i16
  store i16 %li16, ptr %lp, align 2
  %lk1 = add i64 %lk, 1
  br label %lut_next
lut_next:
  %lk_n = phi i64 [ %lk1, %lut_set ], [ %lk, %lut_chk ]
  %li1 = add i64 %li, 1
  %lmore = icmp ult i64 %li1, 65536
  br i1 %lmore, label %lut_loop, label %run_huf

run_huf:
  %max_v64 = sub i64 %lk_n, 1
  %max_v = trunc i64 %max_v64 to i16
  %n_u16 = lshr i64 %dst_len, 1
  %huf_src = getelementptr i8, ptr %src, i64 %hb_end
  %hok = call i32 @lml_exr_huffman_decompress_u16(ptr %huf_src, i64 %hufbytes, ptr %wavbuf, i64 %n_u16)
  %h_good = icmp ne i32 %hok, 0
  br i1 %h_good, label %wav_init, label %fail_free

wav_init:
  br label %wav_ch

wav_ch:
  %ci = phi i32 [ 0, %wav_init ], [ %ci1, %wav_ch_next ]
  %wpos = phi i64 [ 0, %wav_init ], [ %wpos_n, %wav_ch_next ]
  %c_done = icmp sge i32 %ci, %n_ch
  br i1 %c_done, label %apply_lut, label %wav_ch_body

wav_ch_body:
  %ci64 = sext i32 %ci to i64
  %ctp = getelementptr i32, ptr %ch_types, i64 %ci64
  %ctv = load i32, ptr %ctp, align 4
  %c_is_h = icmp eq i32 %ctv, 1
  %wcnt = select i1 %c_is_h, i32 1, i32 2
  %wcnt64 = sext i32 %wcnt to i64
  %oy_c64 = mul i64 %wcnt64, %w64
  br label %wav_j

wav_j:
  %wj = phi i32 [ 0, %wav_ch_body ], [ %wj1, %wav_j ]
  %wj64 = sext i32 %wj to i64
  %base_j = add i64 %wpos, %wj64
  call void @exr_wav2d_decode_i64(ptr %wavbuf, i64 %base_j, i32 %width, i64 %wcnt64, i32 %height, i64 %oy_c64, i16 %max_v)
  %wj1 = add i32 %wj, 1
  %wjm = icmp slt i32 %wj1, %wcnt
  br i1 %wjm, label %wav_j, label %wav_ch_next

wav_ch_next:
  %ch_u16 = mul i64 %wh, %wcnt64
  %wpos_n = add i64 %wpos, %ch_u16
  %ci1 = add i32 %ci, 1
  br label %wav_ch

apply_lut:
  br label %al_loop
al_loop:
  %ai = phi i64 [ 0, %apply_lut ], [ %ai1, %al_store ]
  %wp = getelementptr i16, ptr %wavbuf, i64 %ai
  %wv = load i16, ptr %wp, align 2
  %in_lut = icmp ule i16 %wv, %max_v
  br i1 %in_lut, label %al_store, label %fail_free
al_store:
  %wv64 = zext i16 %wv to i64
  %lup = getelementptr i16, ptr %lut, i64 %wv64
  %lv = load i16, ptr %lup, align 2
  store i16 %lv, ptr %wp, align 2
  %ai1 = add i64 %ai, 1
  %am = icmp ult i64 %ai1, %n_u16
  br i1 %am, label %al_loop, label %rearrange

rearrange:
  br label %ry_loop
ry_loop:
  %ry = phi i64 [ 0, %rearrange ], [ %ry1, %ry_next ]
  %doff = phi i64 [ 0, %rearrange ], [ %doff_after, %ry_next ]
  %ry_done = icmp sge i64 %ry, %h64
  br i1 %ry_done, label %ok_free, label %rc_loop

rc_loop:
  %rc = phi i32 [ 0, %ry_loop ], [ %rc1, %rc_loop ]
  %scr = phi i64 [ 0, %ry_loop ], [ %scr1, %rc_loop ]
  %d_cur = phi i64 [ %doff, %ry_loop ], [ %d_nxt, %rc_loop ]
  %rc64 = sext i32 %rc to i64
  %rtp = getelementptr i32, ptr %ch_types, i64 %rc64
  %rtv = load i32, ptr %rtp, align 4
  %r_is_h = icmp eq i32 %rtv, 1
  %rwc = select i1 %r_is_h, i64 1, i64 2
  %row_u16 = mul i64 %w64, %rwc
  %row_b = shl i64 %row_u16, 1
  %y_off_u = mul i64 %ry, %row_u16
  %src_u = add i64 %scr, %y_off_u
  %src_p = getelementptr i16, ptr %wavbuf, i64 %src_u
  %dst_p = getelementptr i8, ptr %dst, i64 %d_cur
  call void @llvm.memcpy.p0.p0.i64(ptr %dst_p, ptr %src_p, i64 %row_b, i1 false)
  %d_nxt = add i64 %d_cur, %row_b
  %blk_u = mul i64 %h64, %row_u16
  %scr1 = add i64 %scr, %blk_u
  %rc1 = add i32 %rc, 1
  %rcm = icmp slt i32 %rc1, %n_ch
  br i1 %rcm, label %rc_loop, label %ry_next

ry_next:
  %doff_after = phi i64 [ %d_nxt, %rc_loop ]
  %ry1 = add i64 %ry, 1
  br label %ry_loop

ok_free:
  call void @lml_free(ptr %lut)
  call void @lml_free(ptr %wavbuf)
  ret i32 1

fail_free:
  %l_nz = icmp ne ptr %lut, null
  br i1 %l_nz, label %fl, label %cw_f
fl:
  call void @lml_free(ptr %lut)
  br label %cw_f
cw_f:
  %w_nz = icmp ne ptr %wavbuf, null
  br i1 %w_nz, label %fw, label %fail
fw:
  call void @lml_free(ptr %wavbuf)
  br label %fail

fail:
  ret i32 0
}

; ============================================================================
; OpenEXR PXR24 Decompressor (internal_pxr24.c)
; ============================================================================

; API: Decode PXR24 with channel types. Supply the exact output byte size and block dimensions. Use output only on success.
define dso_local i32 @lml_exr_pxr24_decompress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_len, ptr %ch_types, i32 %n_ch, i32 %width, i32 %height) nounwind {
entry:
  %zlen = alloca i64, align 8
  %s_nn = icmp ne ptr %src, null
  %d_nn = icmp ne ptr %dst, null
  %c_nn = icmp ne ptr %ch_types, null
  %ok_sl = icmp sge i64 %src_len, 0
  %ok_w0 = icmp sgt i32 %width, 0
  %ok_w1 = icmp sle i32 %width, 1073741824
  %ok_h0 = icmp sgt i32 %height, 0
  %ok_h1 = icmp sle i32 %height, 1073741824
  %ok_c0 = icmp sgt i32 %n_ch, 0
  %ok_c1 = icmp sle i32 %n_ch, 64
  %p0 = and i1 %s_nn, %d_nn
  %p1 = and i1 %p0, %c_nn
  %ok_w = and i1 %ok_w0, %ok_w1
  %ok_h = and i1 %ok_h0, %ok_h1
  %ok_c = and i1 %ok_c0, %ok_c1
  %ok0 = and i1 %ok_w, %ok_h
  %ok1 = and i1 %ok0, %ok_c
  %ok2 = and i1 %ok1, %ok_sl
  %ok = and i1 %ok2, %p1
  br i1 %ok, label %calc_sz, label %fail

calc_sz:
  %w64 = sext i32 %width to i64
  %h64 = sext i32 %height to i64
  %wh_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %w64, i64 %h64)
  %wh = extractvalue { i64, i1 } %wh_ov, 0
  %ov_wh = extractvalue { i64, i1 } %wh_ov, 1
  br i1 %ov_wh, label %fail, label %sz_loop

sz_loop:
  %si = phi i32 [ 0, %calc_sz ], [ %si1, %sz_acc ]
  %dec_bpp = phi i64 [ 0, %calc_sz ], [ %db1, %sz_acc ]
  %out_bpp = phi i64 [ 0, %calc_sz ], [ %ob1, %sz_acc ]
  %si64 = sext i32 %si to i64
  %tp = getelementptr i32, ptr %ch_types, i64 %si64
  %tv = load i32, ptr %tp, align 4
  %tv_ok = icmp ule i32 %tv, 2
  br i1 %tv_ok, label %sz_acc, label %fail
sz_acc:
  %is_h = icmp eq i32 %tv, 1
  %is_f = icmp eq i32 %tv, 2
  %cb_dec0 = select i1 %is_h, i64 2, i64 4
  %cb_dec = select i1 %is_f, i64 3, i64 %cb_dec0
  %cb_out = select i1 %is_h, i64 2, i64 4
  %db1 = add i64 %dec_bpp, %cb_dec
  %ob1 = add i64 %out_bpp, %cb_out
  %si1 = add i32 %si, 1
  %sm = icmp slt i32 %si1, %n_ch
  br i1 %sm, label %sz_loop, label %chk_sz

chk_sz:
  %dec_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %wh, i64 %db1)
  %dec_sz = extractvalue { i64, i1 } %dec_ov, 0
  %ov_dec = extractvalue { i64, i1 } %dec_ov, 1
  %out_ov = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %wh, i64 %ob1)
  %exp_out = extractvalue { i64, i1 } %out_ov, 0
  %ov_out = extractvalue { i64, i1 } %out_ov, 1
  %any_ov = or i1 %ov_dec, %ov_out
  %no_ov = xor i1 %any_ov, true
  %eq0 = icmp eq i64 %exp_out, %dst_len
  %eq_out = and i1 %no_ov, %eq0
  br i1 %eq_out, label %alloc_scr, label %fail

alloc_scr:
  %scr = call ptr @lml_alloc_zero(i64 %dec_sz)
  %s_null = icmp eq ptr %scr, null
  br i1 %s_null, label %fail, label %run_inf

run_inf:
  store i64 0, ptr %zlen, align 8
  %inf = call i32 @lml_zlib_decompress(ptr %src, i64 %src_len, ptr %scr, i64 %dec_sz, ptr %zlen)
  %dl = load i64, ptr %zlen, align 8
  %ig0 = icmp ne i32 %inf, 0
  %ig1 = icmp eq i64 %dl, %dec_sz
  %ig = and i1 %ig0, %ig1
  br i1 %ig, label %y_loop, label %fail_free

y_loop:
  %y = phi i32 [ 0, %run_inf ], [ %y1, %y_next ]
  %o = phi i64 [ 0, %run_inf ], [ %o_after, %y_next ]
  %li = phi i64 [ 0, %run_inf ], [ %li_after, %y_next ]
  %y_done = icmp sge i32 %y, %height
  br i1 %y_done, label %ok_free, label %c_loop

c_loop:
  %c = phi i32 [ 0, %y_loop ], [ %c1, %c_next ]
  %oc = phi i64 [ %o, %y_loop ], [ %oc_n, %c_next ]
  %lic = phi i64 [ %li, %y_loop ], [ %lic_n, %c_next ]
  %c64 = sext i32 %c to i64
  %ctp = getelementptr i32, ptr %ch_types, i64 %c64
  %ct = load i32, ptr %ctp, align 4
  %is_cu = icmp eq i32 %ct, 0
  br i1 %is_cu, label %do_uint, label %chk_ch

do_uint:
  %u_p0 = add i64 %lic, 0
  %u_p1 = add i64 %u_p0, %w64
  %u_p2 = add i64 %u_p1, %w64
  %u_p3 = add i64 %u_p2, %w64
  %u_lic_n = add i64 %u_p3, %w64
  br label %u_loop
u_loop:
  %ux = phi i64 [ 0, %do_uint ], [ %ux1, %u_loop ]
  %upx = phi i32 [ 0, %do_uint ], [ %upx1, %u_loop ]
  %uo = phi i64 [ %oc, %do_uint ], [ %uo1, %u_loop ]
  %u0i = add i64 %u_p0, %ux
  %u1i = add i64 %u_p1, %ux
  %u2i = add i64 %u_p2, %ux
  %u3i = add i64 %u_p3, %ux
  %ub0p = getelementptr i8, ptr %scr, i64 %u0i
  %ub1p = getelementptr i8, ptr %scr, i64 %u1i
  %ub2p = getelementptr i8, ptr %scr, i64 %u2i
  %ub3p = getelementptr i8, ptr %scr, i64 %u3i
  %ub0 = load i8, ptr %ub0p, align 1
  %ub1 = load i8, ptr %ub1p, align 1
  %ub2 = load i8, ptr %ub2p, align 1
  %ub3 = load i8, ptr %ub3p, align 1
  %u0_32 = zext i8 %ub0 to i32
  %u1_32 = zext i8 %ub1 to i32
  %u2_32 = zext i8 %ub2 to i32
  %u3_32 = zext i8 %ub3 to i32
  %us0 = shl i32 %u0_32, 24
  %us1 = shl i32 %u1_32, 16
  %us2 = shl i32 %u2_32, 8
  %ud01 = or i32 %us0, %us1
  %ud23 = or i32 %us2, %u3_32
  %udiff = or i32 %ud01, %ud23
  %upx1 = add i32 %upx, %udiff
  %udp = getelementptr i8, ptr %dst, i64 %uo
  store i32 %upx1, ptr %udp, align 1
  %uo1 = add i64 %uo, 4
  %ux1 = add i64 %ux, 1
  %um = icmp slt i64 %ux1, %w64
  br i1 %um, label %u_loop, label %c_next

chk_ch:
  %is_ch = icmp eq i32 %ct, 1
  br i1 %is_ch, label %do_half, label %do_float

do_half:
  %h_p0 = add i64 %lic, 0
  %h_p1 = add i64 %h_p0, %w64
  %h_lic_n = add i64 %h_p1, %w64
  br label %h_loop
h_loop:
  %hx = phi i64 [ 0, %do_half ], [ %hx1, %h_loop ]
  %hpx = phi i32 [ 0, %do_half ], [ %hpx1, %h_loop ]
  %ho = phi i64 [ %oc, %do_half ], [ %ho1, %h_loop ]
  %h0i = add i64 %h_p0, %hx
  %h1i = add i64 %h_p1, %hx
  %hb0p = getelementptr i8, ptr %scr, i64 %h0i
  %hb1p = getelementptr i8, ptr %scr, i64 %h1i
  %hb0 = load i8, ptr %hb0p, align 1
  %hb1 = load i8, ptr %hb1p, align 1
  %h0_32 = zext i8 %hb0 to i32
  %h1_32 = zext i8 %hb1 to i32
  %hs0 = shl i32 %h0_32, 8
  %hdiff = or i32 %hs0, %h1_32
  %hpx1 = add i32 %hpx, %hdiff
  %hpx16 = trunc i32 %hpx1 to i16
  %hdp = getelementptr i8, ptr %dst, i64 %ho
  store i16 %hpx16, ptr %hdp, align 1
  %ho1 = add i64 %ho, 2
  %hx1 = add i64 %hx, 1
  %hm = icmp slt i64 %hx1, %w64
  br i1 %hm, label %h_loop, label %c_next

do_float:
  %f_p0 = add i64 %lic, 0
  %f_p1 = add i64 %f_p0, %w64
  %f_p2 = add i64 %f_p1, %w64
  %f_lic_n = add i64 %f_p2, %w64
  br label %f_loop
f_loop:
  %fx = phi i64 [ 0, %do_float ], [ %fx1, %f_loop ]
  %fpx = phi i32 [ 0, %do_float ], [ %fpx1, %f_loop ]
  %fo = phi i64 [ %oc, %do_float ], [ %fo1, %f_loop ]
  %f0i = add i64 %f_p0, %fx
  %f1i = add i64 %f_p1, %fx
  %f2i = add i64 %f_p2, %fx
  %fb0p = getelementptr i8, ptr %scr, i64 %f0i
  %fb1p = getelementptr i8, ptr %scr, i64 %f1i
  %fb2p = getelementptr i8, ptr %scr, i64 %f2i
  %fb0 = load i8, ptr %fb0p, align 1
  %fb1 = load i8, ptr %fb1p, align 1
  %fb2 = load i8, ptr %fb2p, align 1
  %f0_32 = zext i8 %fb0 to i32
  %f1_32 = zext i8 %fb1 to i32
  %f2_32 = zext i8 %fb2 to i32
  %fs0 = shl i32 %f0_32, 24
  %fs1 = shl i32 %f1_32, 16
  %fs2 = shl i32 %f2_32, 8
  %fd01 = or i32 %fs0, %fs1
  %fdiff = or i32 %fd01, %fs2
  %fpx1 = add i32 %fpx, %fdiff
  %fdp = getelementptr i8, ptr %dst, i64 %fo
  store i32 %fpx1, ptr %fdp, align 1
  %fo1 = add i64 %fo, 4
  %fx1 = add i64 %fx, 1
  %fm = icmp slt i64 %fx1, %w64
  br i1 %fm, label %f_loop, label %c_next

c_next:
  %oc_n = phi i64 [ %uo1, %u_loop ], [ %ho1, %h_loop ], [ %fo1, %f_loop ]
  %lic_n = phi i64 [ %u_lic_n, %u_loop ], [ %h_lic_n, %h_loop ], [ %f_lic_n, %f_loop ]
  %c1 = add i32 %c, 1
  %cm = icmp slt i32 %c1, %n_ch
  br i1 %cm, label %c_loop, label %y_next

y_next:
  %o_after = phi i64 [ %oc_n, %c_next ]
  %li_after = phi i64 [ %lic_n, %c_next ]
  %y1 = add i32 %y, 1
  br label %y_loop

ok_free:
  call void @lml_free(ptr %scr)
  ret i32 1

fail_free:
  call void @lml_free(ptr %scr)
  br label %fail
fail:
  ret i32 0
}

; ============================================================================
; OpenEXR DWAA / DWAB: DwaToLinear LUT, SIMD AVX-order iDCT, CSC709, Block Decoder
; ============================================================================

; Thread-safe 3-state lazy init (0=uninit, 1=building, 2=ready) for @g_dwa_to_linear.
define internal void @dwa_lut_init() nounwind {
entry:
  br label %check

check:
  %r = load atomic i32, ptr @g_dwa_lut_ready acquire, align 4
  %done = icmp eq i32 %r, 2
  br i1 %done, label %ret_ok, label %chk_busy

chk_busy:
  %busy = icmp eq i32 %r, 1
  br i1 %busy, label %wait_yield, label %try_claim

wait_yield:
  call void @lml_exr_yield()
  br label %check

try_claim:
  %cx = cmpxchg ptr @g_dwa_lut_ready, i32 0, i32 1 acq_rel acquire, align 4
  %won = extractvalue { i32, i1 } %cx, 1
  br i1 %won, label %build, label %check

build:
  %p0 = getelementptr [65536 x i16], ptr @g_dwa_to_linear, i64 0, i64 0
  store i16 0, ptr %p0, align 2
  br label %loop

loop:
  %i = phi i64 [ 1, %build ], [ %i1, %next ]
  %exp_b = and i64 %i, 31744 ; 0x7C00
  %is_special = icmp eq i64 %exp_b, 31744
  br i1 %is_special, label %st_zero, label %compute

st_zero:
  %pz = getelementptr [65536 x i16], ptr @g_dwa_to_linear, i64 0, i64 %i
  store i16 0, ptr %pz, align 2
  br label %next

compute:
  %h16 = trunc i64 %i to i16
  %hf = call float @lml_half_to_f32(i16 %h16)
  %neg = fcmp olt float %hf, 0.0
  %sgn = select i1 %neg, float -1.0, float 1.0
  %ah = call float @llvm.fabs.f32(float %hf)
  %le1 = fcmp ole float %ah, 1.0
  br i1 %le1, label %gamma_br, label %exp_br

gamma_br:
  %gp = call float @lml_powf(float %ah, float f0x400CCCCD) ; 2.2f
  %gv = fmul float %sgn, %gp
  br label %conv_h

exp_br:
  %ex = fsub float %ah, 1.0
  %huge = fcmp ogt float %ex, 45.0
  br i1 %huge, label %ovf_br, label %pow_br

ovf_br:
  %inf_v = fmul float %sgn, f0x7F800000
  br label %conv_h

pow_br:
  ; pow(2.7182818, 2.2) in f32 = 0x40220CCE80000000
  %ep = call float @lml_powf(float f0x41106674, float %ex)
  %ev = fmul float %sgn, %ep
  br label %conv_h

conv_h:
  %val = phi float [ %gv, %gamma_br ], [ %inf_v, %ovf_br ], [ %ev, %pow_br ]
  %res16 = call i16 @exr_dwa_f32_to_half(float %val, i32 0)
  %pr = getelementptr [65536 x i16], ptr @g_dwa_to_linear, i64 0, i64 %i
  store i16 %res16, ptr %pr, align 2
  br label %next

next:
  %i1 = add i64 %i, 1
  %more = icmp ult i64 %i1, 65536
  br i1 %more, label %loop, label %finish

finish:
  store atomic i32 2, ptr @g_dwa_lut_ready release, align 4
  ret void

ret_ok:
  ret void
}

; API: Convert DWA nonlinear half bits to linear half bits. The i16 result is not an integer intensity.
define dso_local i16 @lml_exr_dwa_to_linear(i16 %h) nounwind {
entry:
  call void @dwa_lut_init()
  %idx = zext i16 %h to i64
  %p = getelementptr [65536 x i16], ptr @g_dwa_to_linear, i64 0, i64 %idx
  %v = load i16, ptr %p, align 2
  ret i16 %v
}

; SIMD <4 x float> 1D inverse DCT on one 8-float row (exact AVX operation order).
define internal void @dwa_idct_row_avx(ptr captures(none) %row) nounwind {
entry:
  %p0 = getelementptr float, ptr %row, i64 0
  %p1 = getelementptr float, ptr %row, i64 1
  %p2 = getelementptr float, ptr %row, i64 2
  %p3 = getelementptr float, ptr %row, i64 3
  %p4 = getelementptr float, ptr %row, i64 4
  %p5 = getelementptr float, ptr %row, i64 5
  %p6 = getelementptr float, ptr %row, i64 6
  %p7 = getelementptr float, ptr %row, i64 7
  %r0 = load float, ptr %p0, align 4
  %r1 = load float, ptr %p1, align 4
  %r2 = load float, ptr %p2, align 4
  %r3 = load float, ptr %p3, align 4
  %r4 = load float, ptr %p4, align 4
  %r5 = load float, ptr %p5, align 4
  %r6 = load float, ptr %p6, align 4
  %r7 = load float, ptr %p7, align 4

  %v0_0 = insertelement <4 x float> poison, float %r0, i32 0
  %v0 = shufflevector <4 x float> %v0_0, <4 x float> poison, <4 x i32> zeroinitializer
  %v1_0 = insertelement <4 x float> poison, float %r1, i32 0
  %v1 = shufflevector <4 x float> %v1_0, <4 x float> poison, <4 x i32> zeroinitializer
  %v2_0 = insertelement <4 x float> poison, float %r2, i32 0
  %v2 = shufflevector <4 x float> %v2_0, <4 x float> poison, <4 x i32> zeroinitializer
  %v3_0 = insertelement <4 x float> poison, float %r3, i32 0
  %v3 = shufflevector <4 x float> %v3_0, <4 x float> poison, <4 x i32> zeroinitializer
  %v4_0 = insertelement <4 x float> poison, float %r4, i32 0
  %v4 = shufflevector <4 x float> %v4_0, <4 x float> poison, <4 x i32> zeroinitializer
  %v5_0 = insertelement <4 x float> poison, float %r5, i32 0
  %v5 = shufflevector <4 x float> %v5_0, <4 x float> poison, <4 x i32> zeroinitializer
  %v6_0 = insertelement <4 x float> poison, float %r6, i32 0
  %v6 = shufflevector <4 x float> %v6_0, <4 x float> poison, <4 x i32> zeroinitializer
  %v7_0 = insertelement <4 x float> poison, float %r7, i32 0
  %v7 = shufflevector <4 x float> %v7_0, <4 x float> poison, <4 x i32> zeroinitializer

  ; DctA..DctG exact f32 hex:
  ; A=0x3FD6A09F40000000, B=0x3FDF629820000000, C=0x3FDD906C00000000,
  ; D=0x3FDA9B6680000000, E=0x3FD1C73CE0000000, F=0x3FC87DE6C0000000, G=0x3FB8F8C1C0000000
  %e0 = fmul <4 x float> %v0, <float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA>
  %e2 = fmul <4 x float> %v2, <float f0x3EEC8360, float f0x3E43EF36, float f0xBE43EF36, float f0xBEEC8360>
  %e4 = fmul <4 x float> %v4, <float f0x3EB504FA, float f0xBEB504FA, float f0xBEB504FA, float f0x3EB504FA>
  %e6 = fmul <4 x float> %v6, <float f0x3E43EF36, float f0xBEEC8360, float f0x3EEC8360, float f0xBE43EF36>
  %ea = fadd <4 x float> %e0, %e2
  %eb = fadd <4 x float> %e4, %e6
  %even = fadd <4 x float> %ea, %eb

  %o1 = fmul <4 x float> %v1, <float f0x3EFB14C1, float f0x3ED4DB34, float f0x3E8E39E7, float f0x3DC7C60E>
  %o3 = fmul <4 x float> %v3, <float f0x3ED4DB34, float f0xBDC7C60E, float f0xBEFB14C1, float f0xBE8E39E7>
  %o5 = fmul <4 x float> %v5, <float f0x3E8E39E7, float f0xBEFB14C1, float f0x3DC7C60E, float f0x3ED4DB34>
  %o7 = fmul <4 x float> %v7, <float f0x3DC7C60E, float f0xBE8E39E7, float f0x3ED4DB34, float f0xBEFB14C1>
  %oa = fadd <4 x float> %o1, %o3
  %ob = fadd <4 x float> %o5, %o7
  %odd = fadd <4 x float> %oa, %ob

  %lo = fadd <4 x float> %even, %odd
  %hi0 = fsub <4 x float> %even, %odd
  %hi = shufflevector <4 x float> %hi0, <4 x float> poison, <4 x i32> <i32 3, i32 2, i32 1, i32 0>
  store <4 x float> %lo, ptr %p0, align 4
  store <4 x float> %hi, ptr %p4, align 4
  ret void
}

; SIMD <8 x float> 8x8 inverse DCT matching OpenEXR dctInverse8x8_avx_<zeroedRows> bit-for-bit.
; API: Overwrite one 8×8 coefficient block with its inverse transform. Only mark rows zeroed if they contain no data.
define dso_local void @lml_exr_dwa_idct8x8_inplace(ptr captures(none) %data, i32 %zeroed_rows) nounwind {
entry:
  %is7 = icmp eq i32 %zeroed_rows, 7
  br i1 %is7, label %fast7, label %full_rows

fast7:
  call void @dwa_idct_row_avx(ptr %data)
  %r0v = load <8 x float>, ptr %data, align 4
  %sc0 = fmul <8 x float> %r0v, <float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA>
  %d0 = getelementptr <8 x float>, ptr %data, i64 0
  %d1 = getelementptr <8 x float>, ptr %data, i64 1
  %d2 = getelementptr <8 x float>, ptr %data, i64 2
  %d3 = getelementptr <8 x float>, ptr %data, i64 3
  %d4 = getelementptr <8 x float>, ptr %data, i64 4
  %d5 = getelementptr <8 x float>, ptr %data, i64 5
  %d6 = getelementptr <8 x float>, ptr %data, i64 6
  %d7 = getelementptr <8 x float>, ptr %data, i64 7
  store <8 x float> %sc0, ptr %d0, align 4
  store <8 x float> %sc0, ptr %d1, align 4
  store <8 x float> %sc0, ptr %d2, align 4
  store <8 x float> %sc0, ptr %d3, align 4
  store <8 x float> %sc0, ptr %d4, align 4
  store <8 x float> %sc0, ptr %d5, align 4
  store <8 x float> %sc0, ptr %d6, align 4
  store <8 x float> %sc0, ptr %d7, align 4
  ret void

full_rows:
  %nz = sub i32 8, %zeroed_rows
  br label %row_loop

row_loop:
  %rw = phi i32 [ 0, %full_rows ], [ %rw2, %row_next ]
  %rw_done = icmp sge i32 %rw, 8
  br i1 %rw_done, label %col_pass, label %row_chk

row_chk:
  %rw_lt_nz = icmp slt i32 %rw, %nz
  br i1 %rw_lt_nz, label %row_do, label %row_next

row_do:
  %rw64 = sext i32 %rw to i64
  %off_a = shl i64 %rw64, 3
  %off_b = add i64 %off_a, 8
  %pa = getelementptr float, ptr %data, i64 %off_a
  %pb = getelementptr float, ptr %data, i64 %off_b
  call void @dwa_idct_row_avx(ptr %pa)
  call void @dwa_idct_row_avx(ptr %pb)
  br label %row_next

row_next:
  %rw2 = add i32 %rw, 2
  br label %row_loop

col_pass:
  %p0 = getelementptr <8 x float>, ptr %data, i64 0
  %p1 = getelementptr <8 x float>, ptr %data, i64 1
  %p2 = getelementptr <8 x float>, ptr %data, i64 2
  %p3 = getelementptr <8 x float>, ptr %data, i64 3
  %p4 = getelementptr <8 x float>, ptr %data, i64 4
  %p5 = getelementptr <8 x float>, ptr %data, i64 5
  %p6 = getelementptr <8 x float>, ptr %data, i64 6
  %p7 = getelementptr <8 x float>, ptr %data, i64 7
  %y0 = load <8 x float>, ptr %p0, align 4
  %y1 = load <8 x float>, ptr %p1, align 4
  %y2 = load <8 x float>, ptr %p2, align 4
  %y3 = load <8 x float>, ptr %p3, align 4
  %y4 = load <8 x float>, ptr %p4, align 4
  %y5 = load <8 x float>, ptr %p5, align 4
  %y6 = load <8 x float>, ptr %p6, align 4
  %y7 = load <8 x float>, ptr %p7, align 4

  %c_lt2 = icmp slt i32 2, %nz
  %c_lt3 = icmp slt i32 3, %nz
  %c_lt4 = icmp slt i32 4, %nz
  %c_lt5 = icmp slt i32 5, %nz
  %c_lt6 = icmp slt i32 6, %nz
  %c_lt7 = icmp slt i32 7, %nz

  ; Precompute scaled terms
  %va_y0 = fmul <8 x float> %y0, <float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA>
  %va_y4 = fmul <8 x float> %y4, <float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA, float f0x3EB504FA>
  %vb_y1 = fmul <8 x float> %y1, <float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1>
  %vb_y3 = fmul <8 x float> %y3, <float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1>
  %vb_y5 = fmul <8 x float> %y5, <float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1>
  %vb_y7 = fmul <8 x float> %y7, <float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1, float f0x3EFB14C1>
  %vc_y2 = fmul <8 x float> %y2, <float f0x3EEC8360, float f0x3EEC8360, float f0x3EEC8360, float f0x3EEC8360, float f0x3EEC8360, float f0x3EEC8360, float f0x3EEC8360, float f0x3EEC8360>
  %vc_y6 = fmul <8 x float> %y6, <float f0x3EEC8360, float f0x3EEC8360, float f0x3EEC8360, float f0x3EEC8360, float f0x3EEC8360, float f0x3EEC8360, float f0x3EEC8360, float f0x3EEC8360>
  %vd_y1 = fmul <8 x float> %y1, <float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34>
  %vd_y3 = fmul <8 x float> %y3, <float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34>
  %vd_y5 = fmul <8 x float> %y5, <float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34>
  %vd_y7 = fmul <8 x float> %y7, <float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34, float f0x3ED4DB34>
  %ve_y1 = fmul <8 x float> %y1, <float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7>
  %ve_y3 = fmul <8 x float> %y3, <float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7>
  %ve_y5 = fmul <8 x float> %y5, <float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7>
  %ve_y7 = fmul <8 x float> %y7, <float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7, float f0x3E8E39E7>
  %vf_y2 = fmul <8 x float> %y2, <float f0x3E43EF36, float f0x3E43EF36, float f0x3E43EF36, float f0x3E43EF36, float f0x3E43EF36, float f0x3E43EF36, float f0x3E43EF36, float f0x3E43EF36>
  %vf_y6 = fmul <8 x float> %y6, <float f0x3E43EF36, float f0x3E43EF36, float f0x3E43EF36, float f0x3E43EF36, float f0x3E43EF36, float f0x3E43EF36, float f0x3E43EF36, float f0x3E43EF36>
  %vg_y1 = fmul <8 x float> %y1, <float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E>
  %vg_y3 = fmul <8 x float> %y3, <float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E>
  %vg_y5 = fmul <8 x float> %y5, <float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E>
  %vg_y7 = fmul <8 x float> %y7, <float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E, float f0x3DC7C60E>

  ; o0 = b*y1 + (3<nz ? d*y3) + (5<nz ? (e*y5 + (7<nz ? g*y7)))
  %o0_a = fadd <8 x float> %vb_y1, %vd_y3
  %o0_1 = select i1 %c_lt3, <8 x float> %o0_a, <8 x float> %vb_y1
  %t14_a = fadd <8 x float> %ve_y5, %vg_y7
  %t14 = select i1 %c_lt7, <8 x float> %t14_a, <8 x float> %ve_y5
  %o0_b = fadd <8 x float> %o0_1, %t14
  %o0 = select i1 %c_lt5, <8 x float> %o0_b, <8 x float> %o0_1

  ; o1 = d*y1 - (3<nz ? (g*y3 + (5<nz ? b*y5))) - (7<nz ? e*y7)
  %u14_a = fadd <8 x float> %vg_y3, %vb_y5
  %u14 = select i1 %c_lt5, <8 x float> %u14_a, <8 x float> %vg_y3
  %o1_a = fsub <8 x float> %vd_y1, %u14
  %o1_1 = select i1 %c_lt3, <8 x float> %o1_a, <8 x float> %vd_y1
  %o1_b = fsub <8 x float> %o1_1, %ve_y7
  %o1 = select i1 %c_lt7, <8 x float> %o1_b, <8 x float> %o1_1

  ; o2 = e*y1 - (3<nz ? b*y3) + (5<nz ? g*y5) + (7<nz ? d*y7)
  %o2_a = fsub <8 x float> %ve_y1, %vb_y3
  %o2_1 = select i1 %c_lt3, <8 x float> %o2_a, <8 x float> %ve_y1
  %o2_b = fadd <8 x float> %o2_1, %vg_y5
  %o2_2 = select i1 %c_lt5, <8 x float> %o2_b, <8 x float> %o2_1
  %o2_c = fadd <8 x float> %o2_2, %vd_y7
  %o2 = select i1 %c_lt7, <8 x float> %o2_c, <8 x float> %o2_2

  ; o3 = g*y1 + (5<nz ? d*y5) - (3<nz ? (e*y3 + (7<nz ? b*y7)))
  %o3_a = fadd <8 x float> %vg_y1, %vd_y5
  %o3_1 = select i1 %c_lt5, <8 x float> %o3_a, <8 x float> %vg_y1
  %v3_a = fadd <8 x float> %ve_y3, %vb_y7
  %v3 = select i1 %c_lt7, <8 x float> %v3_a, <8 x float> %ve_y3
  %o3_b = fsub <8 x float> %o3_1, %v3
  %o3 = select i1 %c_lt3, <8 x float> %o3_b, <8 x float> %o3_1

  ; Even part
  %e11_a = fadd <8 x float> %va_y0, %va_y4
  %e1_a = fsub <8 x float> %va_y0, %va_y4
  %e11_0 = select i1 %c_lt4, <8 x float> %e11_a, <8 x float> %va_y0
  %e1 = select i1 %c_lt4, <8 x float> %e1_a, <8 x float> %va_y0

  %c7_a = fadd <8 x float> %vc_y2, %vf_y6
  %c7 = select i1 %c_lt6, <8 x float> %c7_a, <8 x float> %vc_y2
  %e8_a = fadd <8 x float> %e11_0, %c7
  %e11_b = fsub <8 x float> %e11_0, %c7
  %e8 = select i1 %c_lt2, <8 x float> %e8_a, <8 x float> %e11_0
  %e11 = select i1 %c_lt2, <8 x float> %e11_b, <8 x float> %e11_0

  %cd7_a = fsub <8 x float> %vf_y2, %vc_y6
  %cd7 = select i1 %c_lt6, <8 x float> %cd7_a, <8 x float> %vf_y2
  %e9_a = fadd <8 x float> %e1, %cd7
  %e10_a = fsub <8 x float> %e1, %cd7
  %e9 = select i1 %c_lt2, <8 x float> %e9_a, <8 x float> %e1
  %e10 = select i1 %c_lt2, <8 x float> %e10_a, <8 x float> %e1

  %r0 = fadd <8 x float> %e8, %o0
  %r1 = fadd <8 x float> %e9, %o1
  %r2 = fadd <8 x float> %e10, %o2
  %r3 = fadd <8 x float> %e11, %o3
  %r4 = fsub <8 x float> %e11, %o3
  %r5 = fsub <8 x float> %e10, %o2
  %r6 = fsub <8 x float> %e9, %o1
  %r7 = fsub <8 x float> %e8, %o0

  store <8 x float> %r0, ptr %p0, align 4
  store <8 x float> %r1, ptr %p1, align 4
  store <8 x float> %r2, ptr %p2, align 4
  store <8 x float> %r3, ptr %p3, align 4
  store <8 x float> %r4, ptr %p4, align 4
  store <8 x float> %r5, ptr %p5, align 4
  store <8 x float> %r6, ptr %p6, align 4
  store <8 x float> %r7, ptr %p7, align 4
  ret void
}

; Populate the 25 legacy DWA v0/v1 rules into %rules (must have capacity >= 25).
define internal void @dwa_fill_legacy_rules(ptr captures(none) %rules) nounwind {
entry:
  call void @dwa_set_rule_pair(ptr %rules, i64 0, ptr @s_dwa_r, i32 0)
  call void @dwa_set_rule_pair(ptr %rules, i64 2, ptr @s_dwa_red, i32 0)
  call void @dwa_set_rule_pair(ptr %rules, i64 4, ptr @s_dwa_g, i32 1)
  call void @dwa_set_rule_pair(ptr %rules, i64 6, ptr @s_dwa_grn, i32 1)
  call void @dwa_set_rule_pair(ptr %rules, i64 8, ptr @s_dwa_green, i32 1)
  call void @dwa_set_rule_pair(ptr %rules, i64 10, ptr @s_dwa_b, i32 2)
  call void @dwa_set_rule_pair(ptr %rules, i64 12, ptr @s_dwa_blu, i32 2)
  call void @dwa_set_rule_pair(ptr %rules, i64 14, ptr @s_dwa_blue, i32 2)
  call void @dwa_set_rule_pair(ptr %rules, i64 16, ptr @s_dwa_y, i32 -1)
  call void @dwa_set_rule_pair(ptr %rules, i64 18, ptr @s_dwa_by, i32 -1)
  call void @dwa_set_rule_pair(ptr %rules, i64 20, ptr @s_dwa_ry, i32 -1)
  call void @dwa_set_rule(ptr %rules, i64 22, ptr @s_dwa_a, i32 2, i32 0, i32 -1, i32 1)
  call void @dwa_set_rule(ptr %rules, i64 23, ptr @s_dwa_a, i32 2, i32 1, i32 -1, i32 1)
  call void @dwa_set_rule(ptr %rules, i64 24, ptr @s_dwa_a, i32 2, i32 2, i32 -1, i32 1)
  ret void
}

define internal void @dwa_set_rule(ptr captures(none) %rules, i64 %idx, ptr %suf, i32 %scheme, i32 %pt, i32 %csc, i32 %ci) nounwind {
entry:
  %p0 = getelementptr %struct.DwaRule, ptr %rules, i64 %idx, i32 0
  %p1 = getelementptr %struct.DwaRule, ptr %rules, i64 %idx, i32 1
  %p2 = getelementptr %struct.DwaRule, ptr %rules, i64 %idx, i32 2
  %p3 = getelementptr %struct.DwaRule, ptr %rules, i64 %idx, i32 3
  %p4 = getelementptr %struct.DwaRule, ptr %rules, i64 %idx, i32 4
  store ptr %suf, ptr %p0, align 8
  store i32 %scheme, ptr %p1, align 4
  store i32 %pt, ptr %p2, align 4
  store i32 %csc, ptr %p3, align 4
  store i32 %ci, ptr %p4, align 4
  ret void
}

define internal void @dwa_set_rule_pair(ptr captures(none) %rules, i64 %idx, ptr %suf, i32 %csc) nounwind {
entry:
  call void @dwa_set_rule(ptr %rules, i64 %idx, ptr %suf, i32 1, i32 1, i32 %csc, i32 1)
  %idx1 = add i64 %idx, 1
  call void @dwa_set_rule(ptr %rules, i64 %idx1, ptr %suf, i32 1, i32 2, i32 %csc, i32 1)
  ret void
}

; Decode 1 or 3 LossyDCT channels into %dst.
; %ch_idx[0..num_comp-1]: channel indices; %ch_types[c]: PixelType; %row_offs: [n_ch * height x i64] row offsets.
; Updates *%ac_pos_p, *%dc_pos_p, *%rem_dc_p. Returns 1 on success, 0 on corrupt.
define internal i32 @dwa_lossy_dct_decode(i32 %num_comp, ptr captures(none) %ch_idx, ptr captures(none) %channels, ptr captures(none) %row_offs, ptr captures(none) %packed_ac, i64 %ac_end, ptr captures(none) %ac_pos_p, ptr captures(none) %packed_dc, ptr captures(none) %dc_pos_p, ptr captures(none) %rem_dc_p, i32 %use_to_linear, i32 %width, i32 %height, ptr captures(none) %dst) nounwind {
entry:
  %dct_data = alloca [3 x [64 x float]], align 32
  %half_zig = alloca [64 x i16], align 16
  %curr_dc = alloca [3 x i64], align 8
  %row_blk = alloca [3 x ptr], align 8

  %w64_d = sext i32 %width to i64
  %h64_d = sext i32 %height to i64
  %w7 = add i64 %w64_d, 7
  %h7 = add i64 %h64_d, 7
  %nbx64 = lshr i64 %w7, 3
  %nby64 = lshr i64 %h7, 3
  %nbx = trunc i64 %nbx64 to i32
  %nby = trunc i64 %nby64 to i32
  %nbx_m1_64 = sub i64 %nbx64, 1
  %nby_m1_64 = sub i64 %nby64, 1
  %nbx_m1 = trunc i64 %nbx_m1_64 to i32
  %nby_m1 = trunc i64 %nby_m1_64 to i32
  %nbx_m1_8 = shl i64 %nbx_m1_64, 3
  %nby_m1_8 = shl i64 %nby_m1_64, 3
  %left_x64 = sub i64 %w64_d, %nbx_m1_8
  %left_y64 = sub i64 %h64_d, %nby_m1_8
  %left_x = trunc i64 %left_x64 to i32
  %left_y = trunc i64 %left_y64 to i32
  %nfull_x64 = lshr i64 %w64_d, 3
  %nfull_x = trunc i64 %nfull_x64 to i32

  %nc64 = sext i32 %num_comp to i64
  %nb_xy = mul i64 %nbx64, %nby64
  %need_dc = mul i64 %nc64, %nb_xy
  %rem_dc = load i64, ptr %rem_dc_p, align 8
  %dc_ok = icmp sge i64 %rem_dc, %need_dc
  br i1 %dc_ok, label %alloc_rb, label %fail

alloc_rb:
  %dc_start = load i64, ptr %dc_pos_p, align 8
  %rb_u16 = shl i64 %nbx64, 6 ; nbx * 64
  %rb_bytes = shl i64 %rb_u16, 1
  store [3 x ptr] zeroinitializer, ptr %row_blk, align 8
  br label %rb_init

rb_init:
  %ci = phi i32 [ 0, %alloc_rb ], [ %ci1, %rb_init_ok ]
  %ci64 = sext i32 %ci to i64
  %rb_p = call ptr @lml_alloc_zero(i64 %rb_bytes)
  %rb_null = icmp eq ptr %rb_p, null
  br i1 %rb_null, label %fail_free, label %rb_init_ok
rb_init_ok:
  %rbp_s = getelementptr [3 x ptr], ptr %row_blk, i64 0, i64 %ci64
  store ptr %rb_p, ptr %rbp_s, align 8
  %dc_off_c = mul i64 %ci64, %nb_xy
  %dc_c0 = add i64 %dc_start, %dc_off_c
  %dcp_s = getelementptr [3 x i64], ptr %curr_dc, i64 0, i64 %ci64
  store i64 %dc_c0, ptr %dcp_s, align 8
  %ci1 = add i32 %ci, 1
  %cm = icmp slt i32 %ci1, %num_comp
  br i1 %cm, label %rb_init, label %by_init

by_init:
  %ac_pos0 = load i64, ptr %ac_pos_p, align 8
  %h64 = sext i32 %height to i64
  br label %by_loop

by_loop:
  %by = phi i32 [ 0, %by_init ], [ %by1, %by_next ]
  %ac_p_y = phi i64 [ %ac_pos0, %by_init ], [ %ac_p_x, %by_next ]
  %by_done = icmp sge i32 %by, %nby
  br i1 %by_done, label %after_blocks, label %by_body

by_body:
  %is_last_y = icmp eq i32 %by, %nby_m1
  %max_y = select i1 %is_last_y, i32 %left_y, i32 8
  br label %bx_loop

bx_loop:
  %bx = phi i32 [ 0, %by_body ], [ %bx1, %bx_next ]
  %ac_p_x = phi i64 [ %ac_p_y, %by_body ], [ %ac_p_c, %bx_next ]
  %bx_done = icmp sge i32 %bx, %nbx
  br i1 %bx_done, label %unblock_rows, label %bx_body

bx_body:
  %is_last_x = icmp eq i32 %bx, %nbx_m1
  %max_x = select i1 %is_last_x, i32 %left_x, i32 8
  br label %comp_loop

comp_loop:
  %comp = phi i32 [ 0, %bx_body ], [ %comp1, %comp_next ]
  %blk_const = phi i32 [ 1, %bx_body ], [ %blk_const_n, %comp_next ]
  %ac_p_c = phi i64 [ %ac_p_x, %bx_body ], [ %ac_after_rle, %comp_next ]
  %comp_done = icmp sge i32 %comp, %num_comp
  br i1 %comp_done, label %maybe_csc, label %comp_body

comp_body:
  %comp64 = sext i32 %comp to i64
  %hz0 = getelementptr [64 x i16], ptr %half_zig, i64 0, i64 0
  call void @llvm.memset.p0.i8.i64(ptr %hz0, i8 0, i64 128, i1 false)

  %dcp_c = getelementptr [3 x i64], ptr %curr_dc, i64 0, i64 %comp64
  %dci = load i64, ptr %dcp_c, align 8
  %dci1 = add i64 %dci, 1
  store i64 %dci1, ptr %dcp_c, align 8
  %pdcp = getelementptr i16, ptr %packed_dc, i64 %dci
  %dc_val = load i16, ptr %pdcp, align 2
  store i16 %dc_val, ptr %hz0, align 2
  br label %ac_rle

ac_rle:
  %dcomp = phi i32 [ 1, %comp_body ], [ %dcomp_n, %ac_step ]
  %last_nz = phi i32 [ 0, %comp_body ], [ %last_nz_n, %ac_step ]
  %acp = phi i64 [ %ac_p_c, %comp_body ], [ %acp1, %ac_step ]
  %rle_done = icmp sge i32 %dcomp, 64
  br i1 %rle_done, label %ac_done, label %ac_read

ac_read:
  %ac_inb = icmp slt i64 %acp, %ac_end
  br i1 %ac_inb, label %ac_load, label %fail_free

ac_load:
  %pacp = getelementptr i16, ptr %packed_ac, i64 %acp
  %av16 = load i16, ptr %pacp, align 2
  %av = zext i16 %av16 to i32
  %acp1 = add i64 %acp, 1
  %is_eob = icmp eq i32 %av, 65280 ; 0xFF00
  br i1 %is_eob, label %ac_eob, label %ac_chk_run

ac_eob:
  br label %ac_step

ac_chk_run:
  %hi8 = lshr i32 %av, 8
  %is_run = icmp eq i32 %hi8, 255 ; 0xFF
  br i1 %is_run, label %ac_run, label %ac_val

ac_run:
  %rlen = and i32 %av, 255
  %remaining = sub i32 64, %dcomp
  %run_fits = icmp ule i32 %rlen, %remaining
  %dc_run = add i32 %dcomp, %rlen
  br i1 %run_fits, label %ac_step, label %fail_free

ac_val:
  %dc64 = sext i32 %dcomp to i64
  %hzp = getelementptr [64 x i16], ptr %half_zig, i64 0, i64 %dc64
  store i16 %av16, ptr %hzp, align 2
  %dc_inc = add i32 %dcomp, 1
  br label %ac_step

ac_step:
  %dcomp_n = phi i32 [ 64, %ac_eob ], [ %dc_run, %ac_run ], [ %dc_inc, %ac_val ]
  %last_nz_n = phi i32 [ %last_nz, %ac_eob ], [ %last_nz, %ac_run ], [ %dcomp, %ac_val ]
  br label %ac_rle

ac_done:
  %ac_after_rle = phi i64 [ %acp, %ac_rle ]
  %dct_c = getelementptr [3 x [64 x float]], ptr %dct_data, i64 0, i64 %comp64, i64 0
  %is_dc_only = icmp eq i32 %last_nz, 0
  br i1 %is_dc_only, label %dc_only_blk, label %full_idct_blk

dc_only_blk:
  %dcf = call float @lml_half_to_f32(i16 %dc_val)
  %dcf1 = fmul float %dcf, f0x3EB504FA ; DctA
  %dcf2 = fmul float %dcf1, f0x3EB504FA ; DctA
  br label %dc_fill
dc_fill:
  %fi = phi i64 [ 0, %dc_only_blk ], [ %fi1, %dc_fill ]
  %dfp = getelementptr float, ptr %dct_c, i64 %fi
  store float %dcf2, ptr %dfp, align 4
  %fi1 = add i64 %fi, 1
  %fm = icmp ult i64 %fi1, 64
  br i1 %fm, label %dc_fill, label %comp_next

full_idct_blk:
  br label %unzig_loop
unzig_loop:
  %zi = phi i64 [ 0, %full_idct_blk ], [ %zi1, %unzig_loop ]
  %zp = getelementptr [64 x i8], ptr @c_dwa_zigzag, i64 0, i64 %zi
  %zidx8 = load i8, ptr %zp, align 1
  %zidx = zext i8 %zidx8 to i64
  %hz_z = getelementptr [64 x i16], ptr %half_zig, i64 0, i64 %zidx
  %h16_z = load i16, ptr %hz_z, align 2
  %f_z = call float @lml_half_to_f32(i16 %h16_z)
  %dp_z = getelementptr float, ptr %dct_c, i64 %zi
  store float %f_z, ptr %dp_z, align 4
  %zi1 = add i64 %zi, 1
  %zm = icmp ult i64 %zi1, 64
  br i1 %zm, label %unzig_loop, label %run_idct

run_idct:
  %l_lt2 = icmp slt i32 %last_nz, 2
  %l_lt3 = icmp slt i32 %last_nz, 3
  %l_lt9 = icmp slt i32 %last_nz, 9
  %l_lt10 = icmp slt i32 %last_nz, 10
  %l_lt20 = icmp slt i32 %last_nz, 20
  %l_lt21 = icmp slt i32 %last_nz, 21
  %l_lt35 = icmp slt i32 %last_nz, 35
  %zr0 = select i1 %l_lt35, i32 1, i32 0
  %zr1 = select i1 %l_lt21, i32 2, i32 %zr0
  %zr2 = select i1 %l_lt20, i32 3, i32 %zr1
  %zr3 = select i1 %l_lt10, i32 4, i32 %zr2
  %zr4 = select i1 %l_lt9, i32 5, i32 %zr3
  %zr5 = select i1 %l_lt3, i32 6, i32 %zr4
  %zrows = select i1 %l_lt2, i32 7, i32 %zr5
  call void @lml_exr_dwa_idct8x8_inplace(ptr %dct_c, i32 %zrows)
  br label %comp_next

comp_next:
  %blk_const_n = phi i32 [ %blk_const, %dc_fill ], [ 0, %run_idct ]
  %comp1 = add i32 %comp, 1
  br label %comp_loop

maybe_csc:
  %is3 = icmp eq i32 %num_comp, 3
  br i1 %is3, label %do_csc, label %f2h_init

do_csc:
  %c0_base = getelementptr [3 x [64 x float]], ptr %dct_data, i64 0, i64 0, i64 0
  %c1_base = getelementptr [3 x [64 x float]], ptr %dct_data, i64 0, i64 1, i64 0
  %c2_base = getelementptr [3 x [64 x float]], ptr %dct_data, i64 0, i64 2, i64 0
  %is_bc = icmp ne i32 %blk_const, 0
  br i1 %is_bc, label %csc_const, label %csc_simd

csc_const:
  %s0 = load float, ptr %c0_base, align 4
  %s1 = load float, ptr %c1_base, align 4
  %s2 = load float, ptr %c2_base, align 4
  %m0 = fmul float f0x3FC98FC5, %s2 ; 1.5747
  %r_c = fadd float %s0, %m0
  %m1 = fmul float f0x3E3FCB92, %s1 ; 0.1873
  %m2 = fmul float f0x3EEFB7E9, %s2 ; 0.4682
  %g_0 = fsub float %s0, %m1
  %g_c = fsub float %g_0, %m2
  %m3 = fmul float f0x3FED844D, %s1 ; 1.8556
  %b_c = fadd float %s0, %m3
  store float %r_c, ptr %c0_base, align 4
  store float %g_c, ptr %c1_base, align 4
  store float %b_c, ptr %c2_base, align 4
  br label %f2h_init

csc_simd:
  br label %csc_loop
csc_loop:
  %vi = phi i64 [ 0, %csc_simd ], [ %vi1, %csc_loop ]
  %q0 = getelementptr <8 x float>, ptr %c0_base, i64 %vi
  %q1 = getelementptr <8 x float>, ptr %c1_base, i64 %vi
  %q2 = getelementptr <8 x float>, ptr %c2_base, i64 %vi
  %vs0 = load <8 x float>, ptr %q0, align 4
  %vs1 = load <8 x float>, ptr %q1, align 4
  %vs2 = load <8 x float>, ptr %q2, align 4
  %vm0 = fmul <8 x float> %vs2, <float f0x3FC98FC5, float f0x3FC98FC5, float f0x3FC98FC5, float f0x3FC98FC5, float f0x3FC98FC5, float f0x3FC98FC5, float f0x3FC98FC5, float f0x3FC98FC5>
  %vr = fadd <8 x float> %vs0, %vm0
  %vm1 = fmul <8 x float> %vs1, <float f0x3E3FCB92, float f0x3E3FCB92, float f0x3E3FCB92, float f0x3E3FCB92, float f0x3E3FCB92, float f0x3E3FCB92, float f0x3E3FCB92, float f0x3E3FCB92>
  %vm2 = fmul <8 x float> %vs2, <float f0x3EEFB7E9, float f0x3EEFB7E9, float f0x3EEFB7E9, float f0x3EEFB7E9, float f0x3EEFB7E9, float f0x3EEFB7E9, float f0x3EEFB7E9, float f0x3EEFB7E9>
  %vg0 = fsub <8 x float> %vs0, %vm1
  %vg = fsub <8 x float> %vg0, %vm2
  %vm3 = fmul <8 x float> %vs1, <float f0x3FED844D, float f0x3FED844D, float f0x3FED844D, float f0x3FED844D, float f0x3FED844D, float f0x3FED844D, float f0x3FED844D, float f0x3FED844D>
  %vb = fadd <8 x float> %vs0, %vm3
  store <8 x float> %vr, ptr %q0, align 4
  store <8 x float> %vg, ptr %q1, align 4
  store <8 x float> %vb, ptr %q2, align 4
  %vi1 = add i64 %vi, 1
  %vm = icmp ult i64 %vi1, 8
  br i1 %vm, label %csc_loop, label %f2h_init

f2h_init:
  %bx64 = sext i32 %bx to i64
  %blk_off = shl i64 %bx64, 6 ; bx * 64
  %is_bc2 = icmp ne i32 %blk_const, 0
  br label %f2h_comp

f2h_comp:
  %fc = phi i32 [ 0, %f2h_init ], [ %fc1, %f2h_cnext ]
  %fc64 = sext i32 %fc to i64
  %frbp = getelementptr [3 x ptr], ptr %row_blk, i64 0, i64 %fc64
  %frb = load ptr, ptr %frbp, align 8
  %bdst = getelementptr i16, ptr %frb, i64 %blk_off
  %fdct = getelementptr [3 x [64 x float]], ptr %dct_data, i64 0, i64 %fc64, i64 0
  br i1 %is_bc2, label %f2h_const, label %f2h_all

f2h_const:
  %fv0 = load float, ptr %fdct, align 4
  %hv0 = call i16 @exr_dwa_f32_to_half(float %fv0, i32 0)
  br label %f2h_cloop
f2h_cloop:
  %fci = phi i64 [ 0, %f2h_const ], [ %fci1, %f2h_cloop ]
  %cp_h = getelementptr i16, ptr %bdst, i64 %fci
  store i16 %hv0, ptr %cp_h, align 2
  %fci1 = add i64 %fci, 1
  %fcm = icmp ult i64 %fci1, 64
  br i1 %fcm, label %f2h_cloop, label %f2h_cnext

f2h_all:
  br label %f2h_aloop
f2h_aloop:
  %fai = phi i64 [ 0, %f2h_all ], [ %fai1, %f2h_aloop ]
  %fp_a = getelementptr float, ptr %fdct, i64 %fai
  %fv_a = load float, ptr %fp_a, align 4
  %hv_a = call i16 @exr_dwa_f32_to_half(float %fv_a, i32 1)
  %hp_a = getelementptr i16, ptr %bdst, i64 %fai
  store i16 %hv_a, ptr %hp_a, align 2
  %fai1 = add i64 %fai, 1
  %fam = icmp ult i64 %fai1, 64
  br i1 %fam, label %f2h_aloop, label %f2h_cnext

f2h_cnext:
  %fc1 = add i32 %fc, 1
  %fcmore = icmp slt i32 %fc1, %num_comp
  br i1 %fcmore, label %f2h_comp, label %bx_next

bx_next:
  %bx1 = add i32 %bx, 1
  br label %bx_loop

; Unblock 8 rows into dst (as halfs, applying DwaToLinear LUT if enabled)
unblock_rows:
  %by8 = shl i32 %by, 3
  %y_end = add i32 %by8, %max_y
  %nf_ne = icmp ne i32 %nfull_x, %nbx
  %nfull8 = shl i32 %nfull_x, 3
  %nx_part = add i32 %nfull8, %left_x
  %nx = select i1 %nf_ne, i32 %nx_part, i32 %nfull8
  %do_lut = icmp ne i32 %use_to_linear, 0
  br label %ub_comp

ub_comp:
  %uc = phi i32 [ 0, %unblock_rows ], [ %uc1, %ub_cnext ]
  %uc64 = sext i32 %uc to i64
  %uc_idxp = getelementptr i32, ptr %ch_idx, i64 %uc64
  %uc_ch = load i32, ptr %uc_idxp, align 4
  %uc_ch64 = sext i32 %uc_ch to i64
  %row_base_c = mul i64 %uc_ch64, %h64
  %urbp = getelementptr [3 x ptr], ptr %row_blk, i64 0, i64 %uc64
  %urb = load ptr, ptr %urbp, align 8
  br label %ub_y

ub_y:
  %uy = phi i32 [ %by8, %ub_comp ], [ %uy1, %ub_ynext ]
  %uy_done = icmp sge i32 %uy, %y_end
  br i1 %uy_done, label %ub_cnext, label %ub_xinit

ub_xinit:
  %uy64 = sext i32 %uy to i64
  %ro_idx = add i64 %row_base_c, %uy64
  %rop = getelementptr i64, ptr %row_offs, i64 %ro_idx
  %dst0 = load i64, ptr %rop, align 8
  %ym7 = and i32 %uy, 7
  %ym7_8 = shl i32 %ym7, 3
  %ym7_64 = sext i32 %ym7_8 to i64
  br label %ub_x

ub_x:
  %ux = phi i32 [ 0, %ub_xinit ], [ %ux1, %ub_xnext ]
  %ux_done = icmp sge i32 %ux, %nx
  br i1 %ux_done, label %ub_ynext, label %ub_xbody

ub_xbody:
  %ux64 = sext i32 %ux to i64
  %xb = lshr i64 %ux64, 3
  %xb64 = shl i64 %xb, 6
  %xm7 = and i64 %ux64, 7
  %rb_idx0 = add i64 %xb64, %ym7_64
  %rb_idx = add i64 %rb_idx0, %xm7
  %hp_in = getelementptr i16, ptr %urb, i64 %rb_idx
  %hval0 = load i16, ptr %hp_in, align 2
  br i1 %do_lut, label %ub_lut, label %ub_store

ub_lut:
  %hl_idx = zext i16 %hval0 to i64
  %lutp = getelementptr [65536 x i16], ptr @g_dwa_to_linear, i64 0, i64 %hl_idx
  %hval_l = load i16, ptr %lutp, align 2
  br label %ub_store

ub_store:
  %hval = phi i16 [ %hval_l, %ub_lut ], [ %hval0, %ub_xbody ]
  %ux2 = shl i64 %ux64, 1
  %doff_x = add i64 %dst0, %ux2
  %dp_x = getelementptr i8, ptr %dst, i64 %doff_x
  store i16 %hval, ptr %dp_x, align 1
  br label %ub_xnext

ub_xnext:
  %ux1 = add i32 %ux, 1
  br label %ub_x

ub_ynext:
  %uy1 = add i32 %uy, 1
  br label %ub_y

ub_cnext:
  %uc1 = add i32 %uc, 1
  %ucm = icmp slt i32 %uc1, %num_comp
  br i1 %ucm, label %ub_comp, label %by_next

by_next:
  %by1 = add i32 %by, 1
  br label %by_loop

; Expand FLOAT channels in-place from HALF -> FLOAT in reverse x order
after_blocks:
  store i64 %ac_p_y, ptr %ac_pos_p, align 8
  %dc_new = add i64 %dc_start, %need_dc
  store i64 %dc_new, ptr %dc_pos_p, align 8
  %rem_new = sub i64 %rem_dc, %need_dc
  store i64 %rem_new, ptr %rem_dc_p, align 8
  br label %exp_c

exp_c:
  %ec = phi i32 [ 0, %after_blocks ], [ %ec1, %exp_cnext ]
  %ec64 = sext i32 %ec to i64
  %ec_idxp = getelementptr i32, ptr %ch_idx, i64 %ec64
  %ec_ch = load i32, ptr %ec_idxp, align 4
  %ec_ch64 = sext i32 %ec_ch to i64
  %ec_ptp = getelementptr %struct.LmlExrChannelDesc, ptr %channels, i64 %ec_ch64, i32 1
  %ec_pt = load i32, ptr %ec_ptp, align 4
  %is_fl = icmp eq i32 %ec_pt, 2
  br i1 %is_fl, label %exp_yinit, label %exp_cnext

exp_yinit:
  %e_rbase = mul i64 %ec_ch64, %h64
  br label %exp_y

exp_y:
  %ey = phi i32 [ 0, %exp_yinit ], [ %ey1, %exp_ynext ]
  %ey_done = icmp sge i32 %ey, %height
  br i1 %ey_done, label %exp_cnext, label %exp_xinit

exp_xinit:
  %ey64 = sext i32 %ey to i64
  %e_roidx = add i64 %e_rbase, %ey64
  %e_rop = getelementptr i64, ptr %row_offs, i64 %e_roidx
  %erow = load i64, ptr %e_rop, align 8
  %wm1 = sub i32 %width, 1
  br label %exp_x

exp_x:
  %ex = phi i32 [ %wm1, %exp_xinit ], [ %ex1, %exp_x ]
  %ex64 = sext i32 %ex to i64
  %ex2 = shl i64 %ex64, 1
  %ex4 = shl i64 %ex64, 2
  %hp_off = add i64 %erow, %ex2
  %fp_off = add i64 %erow, %ex4
  %ehp = getelementptr i8, ptr %dst, i64 %hp_off
  %efp = getelementptr i8, ptr %dst, i64 %fp_off
  %eh16 = load i16, ptr %ehp, align 1
  %ef32 = call float @lml_half_to_f32(i16 %eh16)
  store float %ef32, ptr %efp, align 1
  %ex1 = sub i32 %ex, 1
  %exm = icmp sge i32 %ex1, 0
  br i1 %exm, label %exp_x, label %exp_ynext

exp_ynext:
  %ey1 = add i32 %ey, 1
  br label %exp_y

exp_cnext:
  %ec1 = add i32 %ec, 1
  %ecm = icmp slt i32 %ec1, %num_comp
  br i1 %ecm, label %exp_c, label %ok_free

ok_free:
  br label %fr_loop_ok
fr_loop_ok:
  %fi_ok = phi i32 [ 0, %ok_free ], [ %fi_ok1, %fr_ok_n ]
  %fi_ok64 = sext i32 %fi_ok to i64
  %frp_ok = getelementptr [3 x ptr], ptr %row_blk, i64 0, i64 %fi_ok64
  %fv_ok = load ptr, ptr %frp_ok, align 8
  %fnz_ok = icmp ne ptr %fv_ok, null
  br i1 %fnz_ok, label %fr_ok_do, label %fr_ok_n
fr_ok_do:
  call void @lml_free(ptr %fv_ok)
  br label %fr_ok_n
fr_ok_n:
  %fi_ok1 = add i32 %fi_ok, 1
  %fm_ok = icmp slt i32 %fi_ok1, %num_comp
  br i1 %fm_ok, label %fr_loop_ok, label %ret1

ret1:
  ret i32 1

fail_free:
  br label %fr_loop_f
fr_loop_f:
  %fi_f = phi i32 [ 0, %fail_free ], [ %fi_f1, %fr_f_n ]
  %fi_f64 = sext i32 %fi_f to i64
  %frp_f = getelementptr [3 x ptr], ptr %row_blk, i64 0, i64 %fi_f64
  %fv_f = load ptr, ptr %frp_f, align 8
  %fnz_f = icmp ne ptr %fv_f, null
  br i1 %fnz_f, label %fr_f_do, label %fr_f_n
fr_f_do:
  call void @lml_free(ptr %fv_f)
  br label %fr_f_n
fr_f_n:
  %fi_f1 = add i32 %fi_f, 1
  %fm_f = icmp slt i32 %fi_f1, 3
  br i1 %fm_f, label %fr_loop_f, label %fail

fail:
  ret i32 0
}

; OpenEXRCore groups prefixes by appearance. Older C++ writers traversed
; a sorted map instead. Configure once before decoding a file.
@exr_csc_sort_mode = internal global i32 0, align 4

; Set before any concurrent decode. Mode 0 follows Core, 1 legacy C++ layer order.
; API: Select Core default (0) or legacy C++ ordering (1) while idle. A mismatch can swap layers.
define dso_local void @lml_exr_dwa_set_global_csc_sort_mode(i32 %mode) nounwind {
entry:
  store atomic i32 %mode, ptr @exr_csc_sort_mode release, align 4
  ret void
}

; Legacy map keys exclude the final separator. For example, "A" sorts
; before "A!" even though "A!.R" precedes "A.R" in the channel list.
define internal i1 @dwa_prefix_less(ptr captures(none) %a, i32 %alen, ptr captures(none) %b, i32 %blen) nounwind memory(read) {
entry:
  %a_empty = icmp eq i32 %alen, 0
  %b_empty = icmp eq i32 %blen, 0
  %a_end = sub i32 %alen, 1
  %b_end = sub i32 %blen, 1
  %an = select i1 %a_empty, i32 0, i32 %a_end
  %bn = select i1 %b_empty, i32 0, i32 %b_end
  %shorter = icmp ult i32 %an, %bn
  %limit = select i1 %shorter, i32 %an, i32 %bn
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %next, %compare ]
  %done = icmp eq i32 %i, %limit
  br i1 %done, label %equal, label %compare
compare:
  %pa = getelementptr i8, ptr %a, i32 %i
  %pb = getelementptr i8, ptr %b, i32 %i
  %av = load i8, ptr %pa, align 1
  %bv = load i8, ptr %pb, align 1
  %same = icmp eq i8 %av, %bv
  %next = add i32 %i, 1
  br i1 %same, label %loop, label %different
different:
  %less = icmp ult i8 %av, %bv
  ret i1 %less
equal:
  ret i1 %shorter
}

; Full OpenEXR DWAA / DWAB chunk decompressor (DwaCompressor_uncompress).
; API: Decode DWA with channel descriptors. Supply the exact output byte size and block dimensions. Use output only on success.
define dso_local i32 @lml_exr_dwa_decompress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_len, ptr %channels, i32 %n_ch, i32 %width, i32 %height) nounwind {
entry:
  %zlen = alloca i64, align 8
  %rules = alloca [64 x %struct.DwaRule], align 8
  %ac_pos_v = alloca i64, align 8
  %dc_pos_v = alloca i64, align 8
  %rem_dc_v = alloca i64, align 8
  %one_ch = alloca i32, align 4
  %rle_planes = alloca [4 x i64], align 8

  %s_nn = icmp ne ptr %src, null
  %d_nn = icmp ne ptr %dst, null
  %c_nn = icmp ne ptr %channels, null
  %ok_len = icmp sge i64 %src_len, 88 ; 11 * 8
  %ok_w0 = icmp sgt i32 %width, 0
  %ok_w1 = icmp sle i32 %width, 1073741824
  %ok_h0 = icmp sgt i32 %height, 0
  %ok_h1 = icmp sle i32 %height, 1073741824
  %ok_c0 = icmp sgt i32 %n_ch, 0
  %ok_c1 = icmp sle i32 %n_ch, 64
  %p0 = and i1 %s_nn, %d_nn
  %p1 = and i1 %p0, %c_nn
  %ok_w = and i1 %ok_w0, %ok_w1
  %ok_h = and i1 %ok_h0, %ok_h1
  %ok_c = and i1 %ok_c0, %ok_c1
  %a0 = and i1 %ok_len, %ok_w
  %a1 = and i1 %ok_h, %ok_c
  %a2 = and i1 %a0, %a1
  %ok0 = and i1 %a2, %p1
  %h64 = sext i32 %height to i64
  %w64 = sext i32 %width to i64
  %pix_cnt = mul i64 %w64, %h64
  %cap = icmp ule i64 %pix_cnt, 1073741824
  %valid_size = and i1 %ok0, %cap
  br i1 %valid_size, label %read_hdr, label %fail

read_hdr:
  %p_c0 = getelementptr i64, ptr %src, i64 0
  %p_c1 = getelementptr i64, ptr %src, i64 1
  %p_c2 = getelementptr i64, ptr %src, i64 2
  %p_c3 = getelementptr i64, ptr %src, i64 3
  %p_c4 = getelementptr i64, ptr %src, i64 4
  %p_c5 = getelementptr i64, ptr %src, i64 5
  %p_c6 = getelementptr i64, ptr %src, i64 6
  %p_c7 = getelementptr i64, ptr %src, i64 7
  %p_c8 = getelementptr i64, ptr %src, i64 8
  %p_c9 = getelementptr i64, ptr %src, i64 9
  %p_c10 = getelementptr i64, ptr %src, i64 10

  %version = load i64, ptr %p_c0, align 1
  %unk_uncomp = load i64, ptr %p_c1, align 1
  %unk_comp = load i64, ptr %p_c2, align 1
  %ac_comp = load i64, ptr %p_c3, align 1
  %dc_comp = load i64, ptr %p_c4, align 1
  %rle_comp = load i64, ptr %p_c5, align 1
  %rle_uncomp = load i64, ptr %p_c6, align 1
  %rle_raw = load i64, ptr %p_c7, align 1
  %tot_ac = load i64, ptr %p_c8, align 1
  %tot_dc = load i64, ptr %p_c9, align 1
  %ac_mode = load i64, ptr %p_c10, align 1

  ; Sanity check version <= 2, non-negative counters, sizes within src_len
  %ok_v = icmp ule i64 %version, 2
  %ok_1 = icmp sge i64 %unk_uncomp, 0
  %ok_2 = icmp sge i64 %unk_comp, 0
  %ok_3 = icmp sge i64 %ac_comp, 0
  %ok_4 = icmp sge i64 %dc_comp, 0
  %ok_5 = icmp sge i64 %rle_comp, 0
  %ok_6 = icmp sge i64 %rle_uncomp, 0
  %ok_7 = icmp sge i64 %rle_raw, 0
  %ok_8 = icmp sge i64 %tot_ac, 0
  %ok_9 = icmp sge i64 %tot_dc, 0
  %le_2 = icmp sle i64 %unk_comp, %src_len
  %le_3 = icmp sle i64 %ac_comp, %src_len
  %le_4 = icmp sle i64 %dc_comp, %src_len
  %le_5 = icmp sle i64 %rle_comp, %src_len
  %s01 = add i64 %unk_comp, %ac_comp
  %s23 = add i64 %dc_comp, %rle_comp
  ; Each pair fits unsigned i64 after the sign checks. Test the sum
  ; against remaining bytes so adding the header cannot wrap.
  %sum = call { i64, i1 } @llvm.uadd.with.overflow.i64(i64 %s01, i64 %s23)
  %comp_sum = extractvalue { i64, i1 } %sum, 0
  %sum_wrap = extractvalue { i64, i1 } %sum, 1
  %payload = sub i64 %src_len, 88
  %fits = icmp ule i64 %comp_sum, %payload
  %fit_all = select i1 %sum_wrap, i1 false, i1 %fits

  %b0 = and i1 %ok_v, %ok_1
  %b1 = and i1 %ok_2, %ok_3
  %b2 = and i1 %ok_4, %ok_5
  %b3 = and i1 %ok_6, %ok_7
  %b4 = and i1 %ok_8, %ok_9
  %b5 = and i1 %le_2, %le_3
  %b6 = and i1 %le_4, %le_5
  %c01 = and i1 %b0, %b1
  %c23 = and i1 %b2, %b3
  %c45 = and i1 %b4, %b5
  %c67 = and i1 %b6, %fit_all
  %d01 = and i1 %c01, %c23
  %d23 = and i1 %c45, %c67
  %hdr_ok = and i1 %d01, %d23
  br i1 %hdr_ok, label %parse_rules, label %fail

parse_rules:
  %rules0 = getelementptr [64 x %struct.DwaRule], ptr %rules, i64 0, i64 0
  %is_legacy = icmp ult i64 %version, 2
  br i1 %is_legacy, label %use_legacy, label %read_v2_rules

use_legacy:
  call void @dwa_fill_legacy_rules(ptr %rules0)
  br label %after_rules

read_v2_rules:
  %left0 = sub i64 %src_len, 88
  %has_r2 = icmp sgt i64 %left0, 2
  br i1 %has_r2, label %rd_rsz, label %fail
rd_rsz:
  %rsz_p = getelementptr i8, ptr %src, i64 88
  %rsz16 = load i16, ptr %rsz_p, align 1
  %rsz = zext i16 %rsz16 to i64
  %rsz_ok0 = icmp sge i64 %rsz, 2
  %rsz_ok1 = icmp sle i64 %rsz, %left0
  %rsz_ok = and i1 %rsz_ok0, %rsz_ok1
  br i1 %rsz_ok, label %v2_cnt_init, label %fail

; Pass 1: validate all v2 rules and count exact rule count
v2_cnt_init:
  %dptr_v2 = add i64 88, %rsz
  %rem_r0 = sub i64 %rsz, 2
  br label %v2_cloop

v2_cloop:
  %crp = phi i64 [ 90, %v2_cnt_init ], [ %crp_n, %v2_cnext ]
  %crem = phi i64 [ %rem_r0, %v2_cnt_init ], [ %crem_n, %v2_cnext ]
  %crn = phi i32 [ 0, %v2_cnt_init ], [ %crn1, %v2_cnext ]
  %cdone = icmp sle i64 %crem, 0
  br i1 %cdone, label %v2_alloc_rules, label %v2_cstep

v2_cstep:
  %cgt3 = icmp sgt i64 %crem, 3
  br i1 %cgt3, label %v2_cscan, label %fail

v2_cscan:
  %cmax_sl = sub i64 %crem, 3
  br label %v2_csloop

v2_csloop:
  %csl = phi i64 [ 0, %v2_cscan ], [ %csl1, %v2_csnext ]
  %csl_ok0 = icmp sle i64 %csl, 128
  %csl_ok1 = icmp sle i64 %csl, %cmax_sl
  %csl_ok = and i1 %csl_ok0, %csl_ok1
  br i1 %csl_ok, label %v2_csload, label %fail
v2_csload:
  %cs_off = add i64 %crp, %csl
  %cstrp = getelementptr i8, ptr %src, i64 %cs_off
  %csb = load i8, ptr %cstrp, align 1
  %cis_nul = icmp eq i8 %csb, 0
  br i1 %cis_nul, label %v2_csfound, label %v2_csnext
v2_csnext:
  %csl1 = add i64 %csl, 1
  br label %v2_csloop

v2_csfound:
  %cslp1 = add i64 %csl, 1
  %cneed = add i64 %cslp1, 2
  %cfit = icmp sge i64 %crem, %cneed
  br i1 %cfit, label %v2_cval, label %fail

v2_cval:
  %cvo = add i64 %crp, %cslp1
  %cto = add i64 %cvo, 1
  %cvp = getelementptr i8, ptr %src, i64 %cvo
  %ctp = getelementptr i8, ptr %src, i64 %cto
  %cv8 = load i8, ptr %cvp, align 1
  %ct8 = load i8, ptr %ctp, align 1
  %cv32 = zext i8 %cv8 to i32
  %ct32 = zext i8 %ct8 to i32
  %ccsc0 = lshr i32 %cv32, 4
  %ccsc = sub i32 %ccsc0, 1
  %cvsch0 = lshr i32 %cv32, 2
  %cvsch = and i32 %cvsch0, 3
  %cok_c0 = icmp sge i32 %ccsc, -1
  %cok_c1 = icmp slt i32 %ccsc, 3
  %cok_s = icmp slt i32 %cvsch, 3
  %cok_t = icmp slt i32 %ct32, 3
  ; Reject LossyDct (scheme 1) on UINT (pixel type 0)
  %is_ld_r = icmp eq i32 %cvsch, 1
  %is_u_r = icmp eq i32 %ct32, 0
  %bad_ldu = and i1 %is_ld_r, %is_u_r
  %ok_ldu = xor i1 %bad_ldu, true
  ; Reject CSC index (0..2) on non-LossyDct scheme (0=Unknown, 2=Rle)
  %has_csc_r = icmp sge i32 %ccsc, 0
  %not_ld_r = icmp ne i32 %cvsch, 1
  %bad_csc_sch = and i1 %has_csc_r, %not_ld_r
  %ok_csc_sch = xor i1 %bad_csc_sch, true
  %cok_01 = and i1 %cok_c0, %cok_c1
  %cok_23 = and i1 %cok_s, %cok_t
  %cok_vt0 = and i1 %cok_01, %cok_23
  %cok_vt1 = and i1 %cok_vt0, %ok_ldu
  %cok_vt = and i1 %cok_vt1, %ok_csc_sch
  br i1 %cok_vt, label %v2_cnext, label %fail

v2_cnext:
  %crn1 = add i32 %crn, 1
  %crp_n = add i64 %crp, %cneed
  %crem_n = sub i64 %crem, %cneed
  br label %v2_cloop

v2_alloc_rules:
  %need_heap_r = icmp sgt i32 %crn, 64
  br i1 %need_heap_r, label %v2_heap_r, label %v2_rloop_init

v2_heap_r:
  %crn64 = sext i32 %crn to i64
  %hr_bytes = mul i64 %crn64, 24
  %hr_ptr = call ptr @lml_alloc_zero(i64 %hr_bytes)
  %hr_null = icmp eq ptr %hr_ptr, null
  br i1 %hr_null, label %fail, label %v2_rloop_init

; Pass 2: populate validated rules into %r_buf (stack if <= 64, heap if > 64)
v2_rloop_init:
  %r_buf_v2 = phi ptr [ %rules0, %v2_alloc_rules ], [ %hr_ptr, %v2_heap_r ]
  %r_heap_v2 = phi ptr [ null, %v2_alloc_rules ], [ %hr_ptr, %v2_heap_r ]
  br label %v2_rloop

v2_rloop:
  %rp = phi i64 [ 90, %v2_rloop_init ], [ %rp_n, %v2_rnext ]
  %rrem = phi i64 [ %rem_r0, %v2_rloop_init ], [ %rrem_n, %v2_rnext ]
  %rn = phi i32 [ 0, %v2_rloop_init ], [ %rn1, %v2_rnext ]
  %rdone = icmp sle i64 %rrem, 0
  br i1 %rdone, label %after_rules, label %v2_sloop_init

v2_sloop_init:
  %suf_p = getelementptr i8, ptr %src, i64 %rp
  %sl = call i64 @exr_strnlen(ptr %suf_p, i64 %rrem)
  %slp1 = add i64 %sl, 1
  %need_r = add i64 %slp1, 2
  %vo_off = add i64 %rp, %slp1
  %to_off = add i64 %vo_off, 1
  %vp = getelementptr i8, ptr %src, i64 %vo_off
  %tp = getelementptr i8, ptr %src, i64 %to_off
  %val8 = load i8, ptr %vp, align 1
  %typ8 = load i8, ptr %tp, align 1
  %val32 = zext i8 %val8 to i32
  %typ32 = zext i8 %typ8 to i32
  %csc0 = lshr i32 %val32, 4
  %csc = sub i32 %csc0, 1
  %sch0 = lshr i32 %val32, 2
  %sch = and i32 %sch0, 3
  %ci_fl = and i32 %val32, 1
  %rn64 = sext i32 %rn to i64
  call void @dwa_set_rule(ptr %r_buf_v2, i64 %rn64, ptr %suf_p, i32 %sch, i32 %typ32, i32 %csc, i32 %ci_fl)
  br label %v2_rnext

v2_rnext:
  %rn1 = add i32 %rn, 1
  %rp_n = add i64 %rp, %need_r
  %rrem_n = sub i64 %rrem, %need_r
  br label %v2_rloop

after_rules:
  %data_ptr = phi i64 [ 88, %use_legacy ], [ %dptr_v2, %v2_rloop ]
  %n_rules = phi i32 [ 25, %use_legacy ], [ %rn, %v2_rloop ]
  %rules_ptr = phi ptr [ %rules0, %use_legacy ], [ %r_buf_v2, %v2_rloop ]
  %rules_heap = phi ptr [ null, %use_legacy ], [ %r_heap_v2, %v2_rloop ]

  ; Validate 4 sub-stream offsets fit in src_len
  %off_unk = add i64 %data_ptr, 0
  %off_ac = add i64 %off_unk, %unk_comp
  %off_dc = add i64 %off_ac, %ac_comp
  %off_rle = add i64 %off_dc, %dc_comp
  %off_end = add i64 %off_rle, %rle_comp
  %fit_streams = icmp ule i64 %off_end, %src_len
  br i1 %fit_streams, label %alloc_class, label %fail_rules

alloc_class:
  %sort_mode = load atomic i32, ptr @exr_csc_sort_mode acquire, align 4
  %legacy_order = icmp eq i32 %sort_mode, 1
  ; Allocate per-channel arrays: schemes[n_ch], processed[n_ch], prefix_slots[n_ch]
  %nch64 = sext i32 %n_ch to i64
  %sch_bytes = shl i64 %nch64, 2
  %ch_schemes = call ptr @lml_alloc_zero(i64 %sch_bytes)
  %ch_proc = call ptr @lml_alloc_zero(i64 %sch_bytes)
  %pfx_bytes = mul i64 %nch64, 24 ; sizeof(DwaPrefixSlot) == 24
  %pfx_slots = call ptr @lml_alloc_zero(i64 %pfx_bytes)
  %ac_0 = icmp ne ptr %ch_schemes, null
  %ac_1 = icmp ne ptr %ch_proc, null
  %ac_2 = icmp ne ptr %pfx_slots, null
  %ac_01 = and i1 %ac_0, %ac_1
  %ac_all = and i1 %ac_01, %ac_2
  br i1 %ac_all, label %cls_loop, label %fail_cls

; Classify each channel against channelRules & build prefixMap for CSC709
cls_loop:
  %c = phi i32 [ 0, %alloc_class ], [ %c1, %cls_next ]
  %n_pfx = phi i32 [ 0, %alloc_class ], [ %n_pfx_n, %cls_next ]
  %c_done = icmp sge i32 %c, %n_ch
  br i1 %c_done, label %calc_bufs, label %cls_body

cls_body:
  %c64 = sext i32 %c to i64
  %cn_p = getelementptr %struct.LmlExrChannelDesc, ptr %channels, i64 %c64, i32 0
  %ct_p = getelementptr %struct.LmlExrChannelDesc, ptr %channels, i64 %c64, i32 1
  %cname = load ptr, ptr %cn_p, align 8
  %ctype = load i32, ptr %ct_p, align 4
  %name_ok = icmp ne ptr %cname, null
  %type_ok = icmp ule i32 %ctype, 2
  %desc_ok = and i1 %name_ok, %type_ok
  br i1 %desc_ok, label %read_name, label %fail_cls
read_name:
  %cnlen = call i32 @lml_str_len(ptr %cname)
  ; Find last '.' in cname
  br label %dot_loop

dot_loop:
  %di = phi i32 [ 0, %read_name ], [ %di1, %dot_chk ]
  %last_dot = phi i32 [ -1, %read_name ], [ %ld_n, %dot_chk ]
  %d_done = icmp sge i32 %di, %cnlen
  br i1 %d_done, label %dot_done, label %dot_chk
dot_chk:
  %di64 = sext i32 %di to i64
  %dcp = getelementptr i8, ptr %cname, i64 %di64
  %dcb = load i8, ptr %dcp, align 1
  %is_dot = icmp eq i8 %dcb, 46 ; '.'
  %ld_n = select i1 %is_dot, i32 %di, i32 %last_dot
  %di1 = add i32 %di, 1
  br label %dot_loop

dot_done:
  %has_dot = icmp sge i32 %last_dot, 0
  %dot_p1 = add i32 %last_dot, 1
  %pfx_len = select i1 %has_dot, i32 %dot_p1, i32 0
  %pfx_len64 = sext i32 %pfx_len to i64
  %suf_ptr = getelementptr i8, ptr %cname, i64 %pfx_len64

  ; Find or create prefix slot
  br label %pfx_find

pfx_find:
  %mi = phi i32 [ 0, %dot_done ], [ %mi1, %pfx_fnext ]
  %mi_end = icmp sge i32 %mi, %n_pfx
  br i1 %mi_end, label %pfx_add, label %pfx_fcmp
pfx_fcmp:
  %mi64 = sext i32 %mi to i64
  %sp_p = getelementptr %struct.DwaPrefixSlot, ptr %pfx_slots, i64 %mi64, i32 0
  %sp_l = getelementptr %struct.DwaPrefixSlot, ptr %pfx_slots, i64 %mi64, i32 1
  %sp_ptr = load ptr, ptr %sp_p, align 8
  %sp_len = load i32, ptr %sp_l, align 4
  %peq = call i32 @lml_slice_eq(ptr %sp_ptr, i32 %sp_len, ptr %cname, i32 %pfx_len, i32 0)
  %is_peq = icmp ne i32 %peq, 0
  br i1 %is_peq, label %pfx_found, label %pfx_order
pfx_order:
  br i1 %legacy_order, label %pfx_compare, label %pfx_fnext
pfx_compare:
  %before = call i1 @dwa_prefix_less(ptr %cname, i32 %pfx_len, ptr %sp_ptr, i32 %sp_len)
  br i1 %before, label %pfx_shift, label %pfx_fnext
pfx_shift:
  ; At most one new slot per channel, so the tail fits in n_ch slots.
  %next_slot = getelementptr %struct.DwaPrefixSlot, ptr %sp_p, i64 1
  %tail_count = sub i32 %n_pfx, %mi
  %tail64 = zext i32 %tail_count to i64
  %tail_bytes = mul i64 %tail64, 24
  call void @llvm.memmove.p0.p0.i64(ptr %next_slot, ptr %sp_p, i64 %tail_bytes, i1 false)
  br label %pfx_add
pfx_fnext:
  %mi1 = add i32 %mi, 1
  br label %pfx_find

pfx_add:
  %np64 = sext i32 %mi to i64
  %ap0 = getelementptr %struct.DwaPrefixSlot, ptr %pfx_slots, i64 %np64, i32 0
  %ap1 = getelementptr %struct.DwaPrefixSlot, ptr %pfx_slots, i64 %np64, i32 1
  %ai0 = getelementptr %struct.DwaPrefixSlot, ptr %pfx_slots, i64 %np64, i32 2, i64 0
  %ai1 = getelementptr %struct.DwaPrefixSlot, ptr %pfx_slots, i64 %np64, i32 2, i64 1
  %ai2 = getelementptr %struct.DwaPrefixSlot, ptr %pfx_slots, i64 %np64, i32 2, i64 2
  store ptr %cname, ptr %ap0, align 8
  store i32 %pfx_len, ptr %ap1, align 4
  store i32 -1, ptr %ai0, align 4
  store i32 -1, ptr %ai1, align 4
  store i32 -1, ptr %ai2, align 4
  %n_pfx1 = add i32 %n_pfx, 1
  br label %pfx_found

pfx_found:
  %n_pfx_n = phi i32 [ %n_pfx, %pfx_fcmp ], [ %n_pfx1, %pfx_add ]
  %slot64 = sext i32 %mi to i64
  br label %rule_match

rule_match:
  %ri = phi i32 [ 0, %pfx_found ], [ %ri1, %rm_next ]
  %rm_done = icmp sge i32 %ri, %n_rules
  br i1 %rm_done, label %cls_next, label %rm_chk

rm_chk:
  %ri64 = sext i32 %ri to i64
  %rp_suf = getelementptr %struct.DwaRule, ptr %rules_ptr, i64 %ri64, i32 0
  %rp_sch = getelementptr %struct.DwaRule, ptr %rules_ptr, i64 %ri64, i32 1
  %rp_pt = getelementptr %struct.DwaRule, ptr %rules_ptr, i64 %ri64, i32 2
  %rp_csc = getelementptr %struct.DwaRule, ptr %rules_ptr, i64 %ri64, i32 3
  %rp_ci = getelementptr %struct.DwaRule, ptr %rules_ptr, i64 %ri64, i32 4
  %r_pt = load i32, ptr %rp_pt, align 4
  %pt_eq = icmp eq i32 %r_pt, %ctype
  br i1 %pt_eq, label %rm_str, label %rm_next

rm_str:
  %r_suf = load ptr, ptr %rp_suf, align 8
  %r_ci = load i32, ptr %rp_ci, align 4
  %use_ic = icmp ne i32 %r_ci, 0
  br i1 %use_ic, label %rm_ic, label %rm_cs
rm_ic:
  %m_ic = call i32 @lml_str_eq_ascii_icase(ptr %suf_ptr, ptr %r_suf)
  br label %rm_res
rm_cs:
  %m_cs = call i32 @lml_str_eq(ptr %suf_ptr, ptr %r_suf)
  br label %rm_res
rm_res:
  %m_val = phi i32 [ %m_ic, %rm_ic ], [ %m_cs, %rm_cs ]
  %matched = icmp ne i32 %m_val, 0
  br i1 %matched, label %rm_apply, label %rm_next

rm_apply:
  %r_sch = load i32, ptr %rp_sch, align 4
  %r_csc = load i32, ptr %rp_csc, align 4
  %csp = getelementptr i32, ptr %ch_schemes, i64 %c64
  store i32 %r_sch, ptr %csp, align 4
  %has_csc = icmp sge i32 %r_csc, 0
  br i1 %has_csc, label %rm_set_csc, label %cls_next
rm_set_csc:
  %rcsc64 = sext i32 %r_csc to i64
  %idx_p = getelementptr %struct.DwaPrefixSlot, ptr %pfx_slots, i64 %slot64, i32 2, i64 %rcsc64
  %prev_c = load i32, ptr %idx_p, align 4
  %slot_free = icmp slt i32 %prev_c, 0
  br i1 %slot_free, label %rm_store_csc, label %cls_next
rm_store_csc:
  store i32 %c, ptr %idx_p, align 4
  br label %cls_next

rm_next:
  %ri1 = add i32 %ri, 1
  br label %rule_match

cls_next:
  %c1 = add i32 %c, 1
  br label %cls_loop

; Calculate buffer bounds & row offsets in dst
calc_bufs:
  %w7 = add i64 %w64, 7
  %h7 = add i64 %h64, 7
  %nbx = lshr i64 %w7, 3
  %nby = lshr i64 %h7, 3
  %blocks = mul i64 %nbx, %nby
  %max_ac_b = mul i64 %blocks, 126 ; blocks * 63 * 2
  %max_dc_b = shl i64 %blocks, 1   ; blocks * 2
  br label %cb_loop

cb_loop:
  %bc = phi i32 [ 0, %calc_bufs ], [ %bc1, %cb_next ]
  %n_dct = phi i64 [ 0, %calc_bufs ], [ %n_dct_n, %cb_next ]
  %rle_bsz = phi i64 [ 0, %calc_bufs ], [ %rle_bsz_n, %cb_next ]
  %unk_bsz = phi i64 [ 0, %calc_bufs ], [ %unk_bsz_n, %cb_next ]
  %exp_row = phi i64 [ 0, %calc_bufs ], [ %exp_row_n, %cb_next ]
  %bc_done = icmp sge i32 %bc, %n_ch
  br i1 %bc_done, label %cb_done, label %cb_step

cb_step:
  %bc64 = sext i32 %bc to i64
  %bpt_p = getelementptr %struct.LmlExrChannelDesc, ptr %channels, i64 %bc64, i32 1
  %bpt = load i32, ptr %bpt_p, align 4
  %b_is_h = icmp eq i32 %bpt, 1
  %bps = select i1 %b_is_h, i64 2, i64 4
  ; One row fits by the dimension cap. Check aggregate buffer sizes.
  %row_b_c = mul i64 %w64, %bps
  %exp_row_n_pair = call { i64, i1 } @llvm.uadd.with.overflow.i64(i64 %exp_row, i64 %row_b_c)
  %exp_row_n = extractvalue { i64, i1 } %exp_row_n_pair, 0
  %exp_row_n_ov = extractvalue { i64, i1 } %exp_row_n_pair, 1
  %pix_b_pair = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %pix_cnt, i64 %bps)
  %pix_b = extractvalue { i64, i1 } %pix_b_pair, 0
  %pix_b_ov = extractvalue { i64, i1 } %pix_b_pair, 1
  %bsch_p = getelementptr i32, ptr %ch_schemes, i64 %bc64
  %bsch = load i32, ptr %bsch_p, align 4
  %is_ld = icmp eq i32 %bsch, 1
  %is_rl = icmp eq i32 %bsch, 2
  %n_dct1 = add i64 %n_dct, 1
  %n_dct_n = select i1 %is_ld, i64 %n_dct1, i64 %n_dct
  %pix_b2 = shl i64 %pix_b, 1
  %rle_inc = select i1 %is_rl, i64 %pix_b2, i64 0
  %is_unk = icmp eq i32 %bsch, 0
  %unk_inc = select i1 %is_unk, i64 %pix_b, i64 0
  %rle_bsz_n_pair = call { i64, i1 } @llvm.uadd.with.overflow.i64(i64 %rle_bsz, i64 %rle_inc)
  %rle_bsz_n = extractvalue { i64, i1 } %rle_bsz_n_pair, 0
  %rle_bsz_n_ov = extractvalue { i64, i1 } %rle_bsz_n_pair, 1
  %unk_bsz_n_pair = call { i64, i1 } @llvm.uadd.with.overflow.i64(i64 %unk_bsz, i64 %unk_inc)
  %unk_bsz_n = extractvalue { i64, i1 } %unk_bsz_n_pair, 0
  %unk_bsz_n_ov = extractvalue { i64, i1 } %unk_bsz_n_pair, 1
  %row_wrap = or i1 %exp_row_n_ov, %pix_b_ov
  %plane_wrap = or i1 %rle_bsz_n_ov, %unk_bsz_n_ov
  %overflow = or i1 %row_wrap, %plane_wrap
  br i1 %overflow, label %fail_cls, label %cb_next

cb_next:
  %bc1 = add i32 %bc, 1
  br label %cb_loop

cb_done:
  %exp_dst_pair = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %exp_row, i64 %h64)
  %exp_dst = extractvalue { i64, i1 } %exp_dst_pair, 0
  %exp_dst_ov = extractvalue { i64, i1 } %exp_dst_pair, 1
  %packed_ac_sz_pair = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %max_ac_b, i64 %n_dct)
  %packed_ac_sz = extractvalue { i64, i1 } %packed_ac_sz_pair, 0
  %packed_ac_sz_ov = extractvalue { i64, i1 } %packed_ac_sz_pair, 1
  %packed_dc_sz_pair = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %max_dc_b, i64 %n_dct)
  %packed_dc_sz = extractvalue { i64, i1 } %packed_dc_sz_pair, 0
  %packed_dc_sz_ov = extractvalue { i64, i1 } %packed_dc_sz_pair, 1
  %packed_wrap = or i1 %packed_ac_sz_ov, %packed_dc_sz_ov
  %size_wrap = or i1 %packed_wrap, %exp_dst_ov
  br i1 %size_wrap, label %fail_cls, label %check_dst
check_dst:
  %dst_ok = icmp eq i64 %exp_dst, %dst_len
  ; Reject inconsistent sizes before allocating any pixel-dependent buffers.
  %packed_ac_len = lshr i64 %packed_ac_sz, 1
  %packed_dc_len = lshr i64 %packed_dc_sz, 1
  %rle_expected = lshr i64 %rle_bsz, 1
  %unk_match = icmp eq i64 %unk_uncomp, %unk_bsz
  %rle_match = icmp eq i64 %rle_raw, %rle_expected
  %ac_fit = icmp ule i64 %tot_ac, %packed_ac_len
  %dc_match = icmp eq i64 %tot_dc, %packed_dc_len
  %planes_ok = and i1 %unk_match, %rle_match
  %coeffs_ok = and i1 %ac_fit, %dc_match
  %streams_ok = and i1 %planes_ok, %coeffs_ok
  %sizes_ok = and i1 %streams_ok, %dst_ok
  br i1 %sizes_ok, label %alloc_rows, label %fail_cls

alloc_rows:
  ; n_ch <= 64 and height <= 2^30.
  %n_rows_tot = mul i64 %nch64, %h64
  %ro_bytes = shl i64 %n_rows_tot, 3
  %row_offs = call ptr @lml_alloc_zero(i64 %ro_bytes)
  %rows_ok = icmp ne ptr %row_offs, null
  br i1 %rows_ok, label %alloc_streams, label %fail_cls

alloc_streams:
  call void @dwa_lut_init()
  ; Allocate & decompress the 4 sub-streams
  ; 1. UNKNOWN
  %has_ub = icmp ne i64 %unk_bsz, 0
  %unk_alloc = select i1 %has_ub, i64 %unk_bsz, i64 1
  %planar_unk = call ptr @lml_alloc_zero(i64 %unk_alloc)
  %unk_null = icmp eq ptr %planar_unk, null
  br i1 %unk_null, label %fail_rows, label %chk_unk_c

chk_unk_c:
  %has_unk_c = icmp sgt i64 %unk_comp, 0
  br i1 %has_unk_c, label %dec_unk, label %chk_unk_z

chk_unk_z:
  %unk_z = icmp eq i64 %unk_uncomp, 0
  br i1 %unk_z, label %prep_ac, label %fail_s1

dec_unk:
  store i64 0, ptr %zlen, align 8
  %unk_src = getelementptr i8, ptr %src, i64 %off_unk
  %uinf = call i32 @lml_zlib_decompress(ptr %unk_src, i64 %unk_comp, ptr %planar_unk, i64 %unk_uncomp, ptr %zlen)
  %udl = load i64, ptr %zlen, align 8
  %ug0 = icmp ne i32 %uinf, 0
  %ug1 = icmp eq i64 %udl, %unk_uncomp
  %ug = and i1 %ug0, %ug1
  br i1 %ug, label %prep_ac, label %fail_s1

prep_ac:
  ; 2. AC
  %ac_alloc_z = icmp eq i64 %packed_ac_sz, 0
  %ac_alloc = select i1 %ac_alloc_z, i64 2, i64 %packed_ac_sz
  %packed_ac = call ptr @lml_alloc_zero(i64 %ac_alloc)
  %pac_null = icmp eq ptr %packed_ac, null
  br i1 %pac_null, label %fail_s1, label %chk_ac_c

chk_ac_c:
  %has_ac_c = icmp sgt i64 %ac_comp, 0
  br i1 %has_ac_c, label %dec_ac, label %chk_ac_z

chk_ac_z:
  %ac_z = icmp eq i64 %tot_ac, 0
  br i1 %ac_z, label %prep_dc, label %fail_s2

dec_ac:
  ; Check tot_ac <= packed_ac_len BEFORE multiplying by 2 (prevents shl wraparound!)
  %ac_ok0 = icmp sgt i64 %packed_ac_sz, 0
  %ac_ok1 = icmp ule i64 %tot_ac, %packed_ac_len
  %ac_ok = and i1 %ac_ok0, %ac_ok1
  br i1 %ac_ok, label %chk_ac_mode, label %fail_s2

chk_ac_mode:
  %ac_bytes = shl i64 %tot_ac, 1
  %ac_src = getelementptr i8, ptr %src, i64 %off_ac
  %is_huf = icmp eq i64 %ac_mode, 0
  br i1 %is_huf, label %ac_huf, label %chk_ac_def

ac_huf:
  %ah_ok = call i32 @lml_exr_huffman_decompress_u16(ptr %ac_src, i64 %ac_comp, ptr %packed_ac, i64 %tot_ac)
  %ah_g = icmp ne i32 %ah_ok, 0
  br i1 %ah_g, label %prep_dc, label %fail_s2

chk_ac_def:
  %is_def = icmp eq i64 %ac_mode, 1
  br i1 %is_def, label %ac_def, label %fail_s2

ac_def:
  store i64 0, ptr %zlen, align 8
  %ad_ok = call i32 @lml_zlib_decompress(ptr %ac_src, i64 %ac_comp, ptr %packed_ac, i64 %ac_bytes, ptr %zlen)
  %adl = load i64, ptr %zlen, align 8
  %adg0 = icmp ne i32 %ad_ok, 0
  %adg1 = icmp eq i64 %adl, %ac_bytes
  %adg = and i1 %adg0, %adg1
  br i1 %adg, label %prep_dc, label %fail_s2

prep_dc:
  ; 3. DC
  %dc_alloc_z = icmp eq i64 %packed_dc_sz, 0
  %dc_alloc = select i1 %dc_alloc_z, i64 2, i64 %packed_dc_sz
  %packed_dc = call ptr @lml_alloc_zero(i64 %dc_alloc)
  %pdc_null = icmp eq ptr %packed_dc, null
  br i1 %pdc_null, label %fail_s2, label %chk_dc_c

chk_dc_c:
  %has_dc_c = icmp sgt i64 %dc_comp, 0
  br i1 %has_dc_c, label %dec_dc, label %chk_dc_z

chk_dc_z:
  %dc_z = icmp eq i64 %tot_dc, 0
  br i1 %dc_z, label %prep_rle, label %fail_s3

dec_dc:
  ; Check tot_dc <= packed_dc_len BEFORE multiplying by 2 (prevents shl wraparound!)
  %dc_fit0 = icmp sgt i64 %tot_dc, 0
  %dc_fit1 = icmp ule i64 %tot_dc, %packed_dc_len
  %dc_fit = and i1 %dc_fit0, %dc_fit1
  br i1 %dc_fit, label %do_dec_dc, label %fail_s3
do_dec_dc:
  %dc_bytes = shl i64 %tot_dc, 1
  %dc_tmp = call ptr @lml_alloc_zero(i64 %dc_bytes)
  %dct_null = icmp eq ptr %dc_tmp, null
  br i1 %dct_null, label %fail_s3, label %do_dec_dc_run
do_dec_dc_run:
  store i64 0, ptr %zlen, align 8
  %dc_src = getelementptr i8, ptr %src, i64 %off_dc
  %dinf = call i32 @lml_zlib_decompress(ptr %dc_src, i64 %dc_comp, ptr %dc_tmp, i64 %dc_bytes, ptr %zlen)
  %ddl = load i64, ptr %zlen, align 8
  %dg0 = icmp ne i32 %dinf, 0
  %dg1 = icmp eq i64 %ddl, %dc_bytes
  %dg = and i1 %dg0, %dg1
  br i1 %dg, label %dc_unpred, label %fail_dc_tmp
dc_unpred:
  call void @exr_dwa_unpredict_reorder(ptr %dc_tmp, ptr %packed_dc, i64 %dc_bytes)
  call void @lml_free(ptr %dc_tmp)
  br label %prep_rle
fail_dc_tmp:
  call void @lml_free(ptr %dc_tmp)
  br label %fail_s3

prep_rle:
  ; 4. RLE
  %rle_alloc_z = icmp eq i64 %rle_bsz, 0
  %rle_alloc = select i1 %rle_alloc_z, i64 1, i64 %rle_bsz
  %planar_rle = call ptr @lml_alloc_zero(i64 %rle_alloc)
  %prle_null = icmp eq ptr %planar_rle, null
  br i1 %prle_null, label %fail_s3, label %chk_rle_c

chk_rle_c:
  %has_rle = icmp sgt i64 %rle_raw, 0
  br i1 %has_rle, label %dec_rle, label %build_rows

dec_rle:
  %r_ok0 = icmp sgt i64 %rle_uncomp, 0
  %r_ok1 = icmp sgt i64 %rle_comp, 0
  %r_ok2 = icmp sle i64 %rle_uncomp, %rle_bsz
  %r_ok3 = icmp sle i64 %rle_raw, %rle_bsz
  %r_ok01 = and i1 %r_ok0, %r_ok1
  %r_ok23 = and i1 %r_ok2, %r_ok3
  %r_ok = and i1 %r_ok01, %r_ok23
  br i1 %r_ok, label %do_dec_rle, label %fail_s4
do_dec_rle:
  %rle_tmp = call ptr @lml_alloc_zero(i64 %rle_uncomp)
  %rt_null = icmp eq ptr %rle_tmp, null
  br i1 %rt_null, label %fail_s4, label %do_dec_rle_run
do_dec_rle_run:
  store i64 0, ptr %zlen, align 8
  %rle_src = getelementptr i8, ptr %src, i64 %off_rle
  %rinf = call i32 @lml_zlib_decompress(ptr %rle_src, i64 %rle_comp, ptr %rle_tmp, i64 %rle_uncomp, ptr %zlen)
  %rdl = load i64, ptr %zlen, align 8
  %rg0 = icmp ne i32 %rinf, 0
  %rg1 = icmp eq i64 %rdl, %rle_uncomp
  %rg = and i1 %rg0, %rg1
  br i1 %rg, label %run_rle_dec, label %fail_rle_tmp
run_rle_dec:
  %rok = call i32 @exr_dwa_rle_decompress(ptr %rle_tmp, i64 %rle_uncomp, ptr %planar_rle, i64 %rle_raw)
  call void @lml_free(ptr %rle_tmp)
  %r_good = icmp ne i32 %rok, 0
  br i1 %r_good, label %build_rows, label %fail_s4
fail_rle_tmp:
  call void @lml_free(ptr %rle_tmp)
  br label %fail_s4

; Compute row_offs[c * height + y] in dst
build_rows:
  br label %br_y
br_y:
  %ry = phi i64 [ 0, %build_rows ], [ %ry1, %br_ynext ]
  %opos = phi i64 [ 0, %build_rows ], [ %opos1, %br_ynext ]
  %ry_done = icmp sge i64 %ry, %h64
  br i1 %ry_done, label %decode_csc_init, label %br_c
br_c:
  %rc = phi i32 [ 0, %br_y ], [ %rc1, %br_c ]
  %opos_c = phi i64 [ %opos, %br_y ], [ %opos1, %br_c ]
  %rc64 = sext i32 %rc to i64
  %rc_h = mul i64 %rc64, %h64
  %ro_i = add i64 %rc_h, %ry
  %rop = getelementptr i64, ptr %row_offs, i64 %ro_i
  store i64 %opos_c, ptr %rop, align 8
  %rptp = getelementptr %struct.LmlExrChannelDesc, ptr %channels, i64 %rc64, i32 1
  %rpt = load i32, ptr %rptp, align 4
  %r_is_h = icmp eq i32 %rpt, 1
  %rbps = select i1 %r_is_h, i64 2, i64 4
  %r_stride = mul i64 %w64, %rbps
  %opos1 = add i64 %opos_c, %r_stride
  %rc1 = add i32 %rc, 1
  %rcm = icmp slt i32 %rc1, %n_ch
  br i1 %rcm, label %br_c, label %br_ynext
br_ynext:
  %ry1 = add i64 %ry, 1
  br label %br_y

; Decode each 3-channel CSC709 set
decode_csc_init:
  store i64 0, ptr %ac_pos_v, align 8
  store i64 0, ptr %dc_pos_v, align 8
  store i64 %tot_dc, ptr %rem_dc_v, align 8
  br label %csc_set_loop

csc_set_loop:
  %pi = phi i32 [ 0, %decode_csc_init ], [ %pi1, %csc_set_next ]
  %pi_done = icmp sge i32 %pi, %n_pfx
  br i1 %pi_done, label %rem_ch_init, label %csc_set_chk

csc_set_chk:
  %pi64 = sext i32 %pi to i64
  %ip0 = getelementptr %struct.DwaPrefixSlot, ptr %pfx_slots, i64 %pi64, i32 2, i64 0
  %ip1 = getelementptr %struct.DwaPrefixSlot, ptr %pfx_slots, i64 %pi64, i32 2, i64 1
  %ip2 = getelementptr %struct.DwaPrefixSlot, ptr %pfx_slots, i64 %pi64, i32 2, i64 2
  %c0 = load i32, ptr %ip0, align 4
  %c1_s = load i32, ptr %ip1, align 4
  %c2 = load i32, ptr %ip2, align 4
  %v0 = icmp sge i32 %c0, 0
  %v1 = icmp sge i32 %c1_s, 0
  %v2 = icmp sge i32 %c2, 0
  %v01 = and i1 %v0, %v1
  %has_set = and i1 %v01, %v2
  br i1 %has_set, label %csc_set_run, label %csc_set_next

csc_set_run:
  %c0_64 = sext i32 %c0 to i64
  %c1_64 = sext i32 %c1_s to i64
  %c2_64 = sext i32 %c2 to i64
  %s0p = getelementptr i32, ptr %ch_schemes, i64 %c0_64
  %s1p = getelementptr i32, ptr %ch_schemes, i64 %c1_64
  %s2p = getelementptr i32, ptr %ch_schemes, i64 %c2_64
  %sc0 = load i32, ptr %s0p, align 4
  %sc1 = load i32, ptr %s1p, align 4
  %sc2 = load i32, ptr %s2p, align 4
  %ld0 = icmp eq i32 %sc0, 1
  %ld1 = icmp eq i32 %sc1, 1
  %ld2 = icmp eq i32 %sc2, 1
  %ld01 = and i1 %ld0, %ld1
  %all_ld = and i1 %ld01, %ld2
  br i1 %all_ld, label %csc_call, label %fail_s4

csc_call:
  %dok = call i32 @dwa_lossy_dct_decode(i32 3, ptr %ip0, ptr %channels, ptr %row_offs, ptr %packed_ac, i64 %tot_ac, ptr %ac_pos_v, ptr %packed_dc, ptr %dc_pos_v, ptr %rem_dc_v, i32 1, i32 %width, i32 %height, ptr %dst)
  %d_good = icmp ne i32 %dok, 0
  br i1 %d_good, label %csc_mark, label %fail_s4

csc_mark:
  %pr0 = getelementptr i32, ptr %ch_proc, i64 %c0_64
  %pr1 = getelementptr i32, ptr %ch_proc, i64 %c1_64
  %pr2 = getelementptr i32, ptr %ch_proc, i64 %c2_64
  store i32 1, ptr %pr0, align 4
  store i32 1, ptr %pr1, align 4
  store i32 1, ptr %pr2, align 4
  br label %csc_set_next

csc_set_next:
  %pi1 = add i32 %pi, 1
  br label %csc_set_loop

; Decode remaining individual channels (LossyDCT / RLE / UNKNOWN)
rem_ch_init:
  br label %rem_loop

rem_loop:
  %ch = phi i32 [ 0, %rem_ch_init ], [ %ch1, %rem_next ]
  %rle_pl = phi i64 [ 0, %rem_ch_init ], [ %rle_pl_n, %rem_next ]
  %unk_pos = phi i64 [ 0, %rem_ch_init ], [ %unk_pos_n, %rem_next ]
  %rem_done = icmp sge i32 %ch, %n_ch
  br i1 %rem_done, label %check_consumption, label %rem_body

check_consumption:
  ; Counters describe inner streams only. Reference writers may leave an
  ; extra byte after the final compressed stream in the enclosing chunk.
  %used_ac = load i64, ptr %ac_pos_v, align 8
  %dc_left = load i64, ptr %rem_dc_v, align 8
  %ac_exact = icmp eq i64 %used_ac, %tot_ac
  %dc_exact = icmp eq i64 %dc_left, 0
  %unk_exact = icmp eq i64 %unk_pos, %unk_uncomp
  %rle_exact = icmp eq i64 %rle_pl, %rle_raw
  %dct_exact = and i1 %ac_exact, %dc_exact
  %planes_exact = and i1 %unk_exact, %rle_exact
  %all_exact = and i1 %dct_exact, %planes_exact
  br i1 %all_exact, label %ok_all, label %fail_s4

rem_body:
  %ch64 = sext i32 %ch to i64
  %cpt_p = getelementptr %struct.LmlExrChannelDesc, ptr %channels, i64 %ch64, i32 1
  %cpl_p = getelementptr %struct.LmlExrChannelDesc, ptr %channels, i64 %ch64, i32 2
  %cpt = load i32, ptr %cpt_p, align 4
  %cpl = load i32, ptr %cpl_p, align 4
  %c_is_h = icmp eq i32 %cpt, 1
  %cbps = select i1 %c_is_h, i64 2, i64 4
  %unc_sz = mul i64 %pix_cnt, %cbps
  %csch_p = getelementptr i32, ptr %ch_schemes, i64 %ch64
  %csch = load i32, ptr %csch_p, align 4
  %is_rle_c = icmp eq i32 %csch, 2
  %rle_pl_add = add i64 %rle_pl, %unc_sz
  %rle_pl_n = select i1 %is_rle_c, i64 %rle_pl_add, i64 %rle_pl

  %cpr_p = getelementptr i32, ptr %ch_proc, i64 %ch64
  %already = load i32, ptr %cpr_p, align 4
  %skip = icmp ne i32 %already, 0
  br i1 %skip, label %rem_skip, label %rem_disp

rem_skip:
  br label %rem_next

rem_disp:
  %is_ld_c = icmp eq i32 %csch, 1
  br i1 %is_ld_c, label %rem_ld, label %rem_chk_rle

rem_ld:
  store i32 %ch, ptr %one_ch, align 4
  %use_lin = icmp eq i32 %cpl, 0
  %use_lin32 = zext i1 %use_lin to i32
  %dok1 = call i32 @dwa_lossy_dct_decode(i32 1, ptr %one_ch, ptr %channels, ptr %row_offs, ptr %packed_ac, i64 %tot_ac, ptr %ac_pos_v, ptr %packed_dc, ptr %dc_pos_v, ptr %rem_dc_v, i32 %use_lin32, i32 %width, i32 %height, ptr %dst)
  %d1_ok = icmp ne i32 %dok1, 0
  br i1 %d1_ok, label %rem_ld_done, label %fail_s4
rem_ld_done:
  br label %rem_next

rem_chk_rle:
  br i1 %is_rle_c, label %rem_rle, label %rem_unk

rem_rle:
  ; Rearrange byte planes from planar_rle[rle_pl + b * pix_cnt] into dst
  %rle_end_chk = add i64 %rle_pl, %unc_sz
  %rle_inb0 = icmp sle i64 %rle_end_chk, %rle_bsz
  %rle_inb1 = icmp sle i64 %rle_end_chk, %rle_raw
  %rle_inb = and i1 %rle_inb0, %rle_inb1
  br i1 %rle_inb, label %rle_pinit, label %fail_s4
rle_pinit:
  br label %rle_bset
rle_bset:
  %bi = phi i64 [ 0, %rle_pinit ], [ %bi1, %rle_bset ]
  %boff = mul i64 %bi, %pix_cnt
  %bstart = add i64 %rle_pl, %boff
  %bp_s = getelementptr [4 x i64], ptr %rle_planes, i64 0, i64 %bi
  store i64 %bstart, ptr %bp_s, align 8
  %bi1 = add i64 %bi, 1
  %bm = icmp slt i64 %bi1, %cbps
  br i1 %bm, label %rle_bset, label %rle_yinit

rle_yinit:
  %r_rbase = mul i64 %ch64, %h64
  br label %rle_y
rle_y:
  %rly = phi i64 [ 0, %rle_yinit ], [ %rly1, %rle_ynext ]
  %rly_done = icmp sge i64 %rly, %h64
  br i1 %rly_done, label %rem_next, label %rle_xinit
rle_xinit:
  %rl_ri = add i64 %r_rbase, %rly
  %rl_rop = getelementptr i64, ptr %row_offs, i64 %rl_ri
  %rl_d0 = load i64, ptr %rl_rop, align 8
  br label %rle_x
rle_x:
  %rlx = phi i64 [ 0, %rle_xinit ], [ %rlx1, %rle_xnext ]
  %rl_d = phi i64 [ %rl_d0, %rle_xinit ], [ %rl_d_b, %rle_xnext ]
  %rlx_done = icmp sge i64 %rlx, %w64
  br i1 %rlx_done, label %rle_ynext, label %rle_b
rle_b:
  %rb = phi i64 [ 0, %rle_x ], [ %rb1, %rle_b ]
  %rld = phi i64 [ %rl_d, %rle_x ], [ %rld1, %rle_b ]
  %rbp_p = getelementptr [4 x i64], ptr %rle_planes, i64 0, i64 %rb
  %rpos_b = load i64, ptr %rbp_p, align 8
  %rpos_b1 = add i64 %rpos_b, 1
  store i64 %rpos_b1, ptr %rbp_p, align 8
  %rsp = getelementptr i8, ptr %planar_rle, i64 %rpos_b
  %rv = load i8, ptr %rsp, align 1
  %rdp = getelementptr i8, ptr %dst, i64 %rld
  store i8 %rv, ptr %rdp, align 1
  %rld1 = add i64 %rld, 1
  %rb1 = add i64 %rb, 1
  %rbm = icmp slt i64 %rb1, %cbps
  br i1 %rbm, label %rle_b, label %rle_xnext
rle_xnext:
  %rl_d_b = phi i64 [ %rld1, %rle_b ]
  %rlx1 = add i64 %rlx, 1
  br label %rle_x
rle_ynext:
  %rly1 = add i64 %rly, 1
  br label %rle_y

rem_unk:
  %u_rbase = mul i64 %ch64, %h64
  %u_scan = mul i64 %w64, %cbps
  br label %unk_y
unk_y:
  %uy = phi i64 [ 0, %rem_unk ], [ %uy1, %unk_ynext ]
  %up = phi i64 [ %unk_pos, %rem_unk ], [ %up1, %unk_ynext ]
  %uy_done = icmp sge i64 %uy, %h64
  br i1 %uy_done, label %rem_next, label %unk_copy
unk_copy:
  %up1 = add i64 %up, %u_scan
  %u_fit = icmp sle i64 %up1, %unk_uncomp
  br i1 %u_fit, label %unk_do, label %fail_s4
unk_do:
  %u_ri = add i64 %u_rbase, %uy
  %u_rop = getelementptr i64, ptr %row_offs, i64 %u_ri
  %u_doff = load i64, ptr %u_rop, align 8
  %usrc = getelementptr i8, ptr %planar_unk, i64 %up
  %udst = getelementptr i8, ptr %dst, i64 %u_doff
  call void @llvm.memcpy.p0.p0.i64(ptr %udst, ptr %usrc, i64 %u_scan, i1 false)
  br label %unk_ynext
unk_ynext:
  %uy1 = add i64 %uy, 1
  br label %unk_y

rem_next:
  %unk_pos_n = phi i64 [ %unk_pos, %rem_skip ], [ %unk_pos, %rem_ld_done ], [ %unk_pos, %rle_y ], [ %up, %unk_y ]
  %ch1 = add i32 %ch, 1
  br label %rem_loop

ok_all:
  call void @lml_free(ptr %planar_rle)
  call void @lml_free(ptr %packed_dc)
  call void @lml_free(ptr %packed_ac)
  call void @lml_free(ptr %planar_unk)
  call void @lml_free(ptr %ch_schemes)
  call void @lml_free(ptr %ch_proc)
  call void @lml_free(ptr %pfx_slots)
  call void @lml_free(ptr %row_offs)
  %rh_ok_nz = icmp ne ptr %rules_heap, null
  br i1 %rh_ok_nz, label %ok_free_rh, label %ret_ok1
ok_free_rh:
  call void @lml_free(ptr %rules_heap)
  br label %ret_ok1
ret_ok1:
  ret i32 1

fail_s4:
  call void @lml_free(ptr %planar_rle)
  br label %fail_s3
fail_s3:
  call void @lml_free(ptr %packed_dc)
  br label %fail_s2
fail_s2:
  call void @lml_free(ptr %packed_ac)
  br label %fail_s1
fail_s1:
  call void @lml_free(ptr %planar_unk)
  br label %fail_rows
fail_rows:
  call void @lml_free(ptr %row_offs)
  br label %fail_cls
fail_cls:
  %f_cs = icmp ne ptr %ch_schemes, null
  br i1 %f_cs, label %fc_0, label %fc_1
fc_0:
  call void @lml_free(ptr %ch_schemes)
  br label %fc_1
fc_1:
  %f_cp = icmp ne ptr %ch_proc, null
  br i1 %f_cp, label %fc_2, label %fc_3
fc_2:
  call void @lml_free(ptr %ch_proc)
  br label %fc_3
fc_3:
  %f_pf = icmp ne ptr %pfx_slots, null
  br i1 %f_pf, label %fc_4, label %fail_rules
fc_4:
  call void @lml_free(ptr %pfx_slots)
  br label %fail_rules
fail_rules:
  %rh_f_nz = icmp ne ptr %rules_heap, null
  br i1 %rh_f_nz, label %fr_rh, label %fail
fr_rh:
  call void @lml_free(ptr %rules_heap)
  br label %fail
fail:
  ret i32 0
}

; ============================================================================
; Unified Block Dispatcher & Scanline/Tiled/Multipart EXR Raw Reader
; ============================================================================

; Unified OpenEXR block decompressor exported for exr.ll (NONE/RLE/ZIPS/ZIP/PIZ/PXR24/DWAA/DWAB).
; API: Decode one block using compression code and channel descriptors. Supply the exact output byte size and block dimensions. Use output only on success.
define dso_local i32 @lml_exr_decompress_block(i32 %comp, ptr %src, i64 %src_len, ptr %dst, i64 %dst_len, ptr %channels, i32 %n_ch, i32 %width, i32 %height) nounwind {
entry:
  %zlen = alloca i64, align 8
  %ch_types = alloca [64 x i32], align 4

  %nn_s = icmp sge i64 %src_len, 0
  %nn_d = icmp sge i64 %dst_len, 0
  %need_s = icmp sgt i64 %src_len, 0
  %s_null = icmp eq ptr %src, null
  %bad_s = and i1 %need_s, %s_null
  %need_d = icmp sgt i64 %dst_len, 0
  %d_null = icmp eq ptr %dst, null
  %bad_d = and i1 %need_d, %d_null
  %need_c = icmp sgt i32 %n_ch, 0
  %c_null = icmp eq ptr %channels, null
  %bad_c = and i1 %need_c, %c_null
  %p_ok0 = xor i1 %bad_s, true
  %p_ok1 = xor i1 %bad_d, true
  %p_ok2 = xor i1 %bad_c, true
  %lpb_chk = call i32 @lml_exr_lines_per_block(i32 %comp)
  %comp_ok = icmp sgt i32 %lpb_chk, 0
  %a0 = and i1 %nn_s, %nn_d
  %a1 = and i1 %p_ok0, %p_ok1
  %a2 = and i1 %p_ok2, %comp_ok
  %a3 = and i1 %a0, %a1
  %nn_ok = and i1 %a3, %a2
  br i1 %nn_ok, label %chk_raw, label %fail

chk_raw:
  ; Raw block shortcut (only for validated non-DWA compression IDs): comp == 0 OR src_len == dst_len
  %is_none = icmp eq i32 %comp, 0
  %is_dwa8 = icmp eq i32 %comp, 8
  %is_dwa9 = icmp eq i32 %comp, 9
  %is_dwa_r = or i1 %is_dwa8, %is_dwa9
  %not_dwa_r = xor i1 %is_dwa_r, true
  %eq_same = icmp eq i64 %src_len, %dst_len
  %is_same = and i1 %eq_same, %not_dwa_r
  %is_raw = or i1 %is_none, %is_same
  br i1 %is_raw, label %do_raw, label %chk_rle

do_raw:
  %eq_raw = icmp eq i64 %src_len, %dst_len
  br i1 %eq_raw, label %cpy_raw, label %fail
cpy_raw:
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 %dst_len, i1 false)
  ret i32 1

chk_rle:
  %is_rle = icmp eq i32 %comp, 1
  br i1 %is_rle, label %do_rle, label %chk_zip

do_rle:
  %rtmp = call ptr @lml_alloc_zero(i64 %dst_len)
  %rt_null = icmp eq ptr %rtmp, null
  br i1 %rt_null, label %fail, label %do_rle_run
do_rle_run:
  %rok = call i32 @exr_dwa_rle_decompress(ptr %src, i64 %src_len, ptr %rtmp, i64 %dst_len)
  %rg = icmp ne i32 %rok, 0
  br i1 %rg, label %rle_recon, label %rle_fail
rle_recon:
  call void @exr_dwa_unpredict_reorder(ptr %rtmp, ptr %dst, i64 %dst_len)
  call void @lml_free(ptr %rtmp)
  ret i32 1
rle_fail:
  call void @lml_free(ptr %rtmp)
  ret i32 0

chk_zip:
  %is_zips = icmp eq i32 %comp, 2
  %is_zip = icmp eq i32 %comp, 3
  %any_zip = or i1 %is_zips, %is_zip
  br i1 %any_zip, label %do_zip, label %chk_dwa

do_zip:
  %ztmp = call ptr @lml_alloc_zero(i64 %dst_len)
  %zt_null = icmp eq ptr %ztmp, null
  br i1 %zt_null, label %fail, label %do_zip_run
do_zip_run:
  store i64 0, ptr %zlen, align 8
  %zok = call i32 @lml_zlib_decompress(ptr %src, i64 %src_len, ptr %ztmp, i64 %dst_len, ptr %zlen)
  %zdl = load i64, ptr %zlen, align 8
  %zg0 = icmp ne i32 %zok, 0
  %zg1 = icmp eq i64 %zdl, %dst_len
  %zg = and i1 %zg0, %zg1
  br i1 %zg, label %zip_recon, label %zip_fail
zip_recon:
  call void @exr_dwa_unpredict_reorder(ptr %ztmp, ptr %dst, i64 %dst_len)
  call void @lml_free(ptr %ztmp)
  ret i32 1
zip_fail:
  call void @lml_free(ptr %ztmp)
  ret i32 0

chk_dwa:
  %is_dwaa = icmp eq i32 %comp, 8
  %is_dwab = icmp eq i32 %comp, 9
  %is_dwa = or i1 %is_dwaa, %is_dwab
  br i1 %is_dwa, label %do_dwa, label %extract_types

do_dwa:
  %dok = call i32 @lml_exr_dwa_decompress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_len, ptr %channels, i32 %n_ch, i32 %width, i32 %height)
  ret i32 %dok

extract_types:
  %nc_ok0 = icmp sgt i32 %n_ch, 0
  %nc_ok1 = icmp sle i32 %n_ch, 64
  %nc_ok = and i1 %nc_ok0, %nc_ok1
  br i1 %nc_ok, label %et_loop, label %fail

et_loop:
  %ei = phi i32 [ 0, %extract_types ], [ %ei1, %et_loop ]
  %ei64 = sext i32 %ei to i64
  %ept_p = getelementptr %struct.LmlExrChannelDesc, ptr %channels, i64 %ei64, i32 1
  %ept = load i32, ptr %ept_p, align 4
  %ed_p = getelementptr [64 x i32], ptr %ch_types, i64 0, i64 %ei64
  store i32 %ept, ptr %ed_p, align 4
  %ei1 = add i32 %ei, 1
  %em = icmp slt i32 %ei1, %n_ch
  br i1 %em, label %et_loop, label %chk_piz

chk_piz:
  %ct0 = getelementptr [64 x i32], ptr %ch_types, i64 0, i64 0
  %is_piz = icmp eq i32 %comp, 4
  br i1 %is_piz, label %do_piz, label %chk_pxr

do_piz:
  %pok = call i32 @lml_exr_piz_decompress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_len, ptr %ct0, i32 %n_ch, i32 %width, i32 %height)
  ret i32 %pok

chk_pxr:
  %is_pxr = icmp eq i32 %comp, 5
  br i1 %is_pxr, label %do_pxr, label %fail

do_pxr:
  %xok = call i32 @lml_exr_pxr24_decompress(ptr %src, i64 %src_len, ptr %dst, i64 %dst_len, ptr %ct0, i32 %n_ch, i32 %width, i32 %height)
  ret i32 %xok

fail:
  ret i32 0
}

; Bound the scan itself as well as the accepted length.
define internal i64 @exr_name_length(ptr captures(none) %p, i64 %remaining, i64 %limit) nounwind memory(read) {
entry:
  %cap = add i64 %limit, 1
  %short = icmp ult i64 %remaining, %cap
  %bound = select i1 %short, i64 %remaining, i64 %cap
  %len = call i64 @exr_strnlen(ptr %p, i64 %bound)
  ret i64 %len
}

; Insert each descriptor in unsigned byte order. The sample planes and all
; compression-specific channel state follow this order, even for unsorted headers.
define internal i32 @exr_channels(ptr %val_p, i64 %asz, i64 %limit, ptr captures(none) %chs) nounwind {
entry:
  br label %chl_loop
chl_loop:
  %cp = phi i64 [ 0, %entry ], [ %cp_n, %save ]
  %ci = phi i32 [ 0, %entry ], [ %ci1, %save ]
  %c_inb = icmp slt i64 %cp, %asz
  br i1 %c_inb, label %chl_chk, label %fail
chl_chk:
  %cnp = getelementptr i8, ptr %val_p, i64 %cp
  %cb0 = load i8, ptr %cnp, align 1
  %c_end = icmp eq i8 %cb0, 0
  br i1 %c_end, label %terminator, label %chl_step
chl_step:
  %rem_cn = sub i64 %asz, %cp
  %cnl = call i64 @exr_name_length(ptr %cnp, i64 %rem_cn, i64 %limit)
  %cnl_ok = icmp ule i64 %cnl, %limit
  br i1 %cnl_ok, label %chl_chk16, label %fail
chl_chk16:
  %pto0 = add i64 %cp, %cnl
  %pto = add i64 %pto0, 1
  %rem_c16 = sub i64 %asz, %pto
  %fit_c16 = icmp sge i64 %rem_c16, 16
  %slot_ok = icmp slt i32 %ci, 64
  %c_ok0 = and i1 %fit_c16, %slot_ok
  br i1 %c_ok0, label %chl_read, label %fail
chl_read:
  %cp_n = add i64 %pto, 16
  %ptp = getelementptr i8, ptr %val_p, i64 %pto
  %pl_off = add i64 %pto, 4
  %xs_off = add i64 %pto, 8
  %ys_off = add i64 %pto, 12
  %plp = getelementptr i8, ptr %val_p, i64 %pl_off
  %xsp = getelementptr i8, ptr %val_p, i64 %xs_off
  %ysp = getelementptr i8, ptr %val_p, i64 %ys_off
  %ptv = load i32, ptr %ptp, align 1
  %pl8 = load i8, ptr %plp, align 1
  %xsv = load i32, ptr %xsp, align 1
  %ysv = load i32, ptr %ysp, align 1
  %pt_ok = icmp ule i32 %ptv, 2
  %xs_ok = icmp eq i32 %xsv, 1
  %ys_ok = icmp eq i32 %ysv, 1
  %xy_ok = and i1 %xs_ok, %ys_ok
  %ch_valid = and i1 %pt_ok, %xy_ok
  br i1 %ch_valid, label %chl_store, label %fail
chl_store:
  %plv0 = icmp ne i8 %pl8, 0
  %plv = zext i1 %plv0 to i32
  %ci64 = sext i32 %ci to i64
  br label %insert
insert:
  %j = phi i64 [ %ci64, %chl_store ], [ %prev, %shift ]
  %slot = getelementptr %struct.LmlExrChannelDesc, ptr %chs, i64 %j
  %first = icmp eq i64 %j, 0
  br i1 %first, label %save, label %compare
compare:
  %prev = sub i64 %j, 1
  %prior = getelementptr %struct.LmlExrChannelDesc, ptr %chs, i64 %prev
  %prev_name = load ptr, ptr %prior, align 8
  %cmp = call i32 @lml_str_cmp(ptr %prev_name, ptr %cnp)
  %dup = icmp eq i32 %cmp, 0
  br i1 %dup, label %fail, label %order
order:
  %greater = icmp sgt i32 %cmp, 0
  br i1 %greater, label %shift, label %save
shift:
  %desc = load %struct.LmlExrChannelDesc, ptr %prior, align 8
  store %struct.LmlExrChannelDesc %desc, ptr %slot, align 8
  br label %insert
save:
  %cd0 = getelementptr [64 x %struct.LmlExrChannelDesc], ptr %chs, i64 0, i64 %j, i32 0
  %cd1 = getelementptr [64 x %struct.LmlExrChannelDesc], ptr %chs, i64 0, i64 %j, i32 1
  %cd2 = getelementptr [64 x %struct.LmlExrChannelDesc], ptr %chs, i64 0, i64 %j, i32 2
  store ptr %cnp, ptr %cd0, align 8
  store i32 %ptv, ptr %cd1, align 4
  store i32 %plv, ptr %cd2, align 4
  %ci1 = add i32 %ci, 1
  br label %chl_loop

terminator:
  %end = add i64 %cp, 1
  %exact = icmp eq i64 %end, %asz
  %count = select i1 %exact, i32 %ci, i32 0
  ret i32 %count
fail:
  ret i32 0
}

; Return the byte after one header, or zero. Unknown attributes are skipped
; only after checking both names and the complete value extent.
define internal i64 @exr_attributes(ptr %buf, i64 %len, i64 %start, i64 %limit, i1 %mp, ptr captures(none) %values, ptr captures(none) %sizes) nounwind {
entry:
  store [18 x ptr] zeroinitializer, ptr %values, align 8
  store [18 x i32] zeroinitializer, ptr %sizes, align 4
  br label %attr_loop
attr_loop:
  %pos = phi i64 [ %start, %entry ], [ %next_pos, %next ], [ %next_pos, %unexpected ], [ %next_pos, %save ]
  %seen = phi i32 [ 0, %entry ], [ %seen, %next ], [ %seen, %unexpected ], [ %mask, %save ]
  %ainb = icmp slt i64 %pos, %len
  br i1 %ainb, label %chk_ahdr, label %fail

chk_ahdr:
  %aname_p = getelementptr i8, ptr %buf, i64 %pos
  %ab0 = load i8, ptr %aname_p, align 1
  %part_end = icmp eq i8 %ab0, 0
  br i1 %part_end, label %done, label %read_attr

read_attr:
  %rem_an = sub i64 %len, %pos
  %nl = call i64 @exr_name_length(ptr %aname_p, i64 %rem_an, i64 %limit)
  %nl_ok = icmp ule i64 %nl, %limit
  br i1 %nl_ok, label %chk_type_b, label %fail
chk_type_b:
  %toff0 = add i64 %pos, %nl
  %toff = add i64 %toff0, 1
  %fit_t = icmp slt i64 %toff, %len
  br i1 %fit_t, label %rd_type, label %fail
rd_type:
  %type_p = getelementptr i8, ptr %buf, i64 %toff
  %rem_ty = sub i64 %len, %toff
  %tl = call i64 @exr_name_length(ptr %type_p, i64 %rem_ty, i64 %limit)
  %tl_fit = icmp ule i64 %tl, %limit
  %tl_nonempty = icmp ne i64 %tl, 0
  %tl_ok = and i1 %tl_fit, %tl_nonempty
  br i1 %tl_ok, label %chk_sz_b, label %fail
chk_sz_b:
  %soff0 = add i64 %toff, %tl
  %soff = add i64 %soff0, 1
  %rem_s = sub i64 %len, %soff
  %fit_s = icmp sge i64 %rem_s, 4
  br i1 %fit_s, label %rd_asz, label %fail
rd_asz:
  %voff = add i64 %soff, 4
  %szp = getelementptr i8, ptr %buf, i64 %soff
  %asz32 = load i32, ptr %szp, align 1
  %asz = sext i32 %asz32 to i64
  %rem_v = sub i64 %len, %voff
  %v_ok = icmp ule i64 %asz, %rem_v
  %next_pos = add i64 %voff, %asz
  br i1 %v_ok, label %lookup, label %fail

lookup:
  %i = phi i64 [ 0, %rd_asz ], [ %i1, %next ]
  %rule = getelementptr %struct.ExrAttr, ptr @exr_attrs, i64 %i
  %key = load ptr, ptr %rule, align 8
  %eq = call i32 @lml_str_eq(ptr %aname_p, ptr %key)
  %found = icmp ne i32 %eq, 0
  br i1 %found, label %check, label %next
next:
  %i1 = add i64 %i, 1
  %more = icmp ult i64 %i1, 18
  br i1 %more, label %lookup, label %attr_loop

check:
  %idx = trunc i64 %i to i32
  %bit = shl i32 1, %idx
  %mask = or i32 %seen, %bit
  %fresh = icmp ne i32 %mask, %seen
  %tp = getelementptr %struct.ExrAttr, ptr %rule, i64 0, i32 1
  %sp = getelementptr %struct.ExrAttr, ptr %rule, i64 0, i32 2
  %type = load ptr, ptr %tp, align 8
  %size = load i32, ptr %sp, align 4
  %teq = call i32 @lml_str_eq(ptr %type_p, ptr %type)
  %type_ok = icmp ne i32 %teq, 0
  %fixed = icmp eq i32 %asz32, %size
  %variable = icmp eq i32 %size, 0
  %size_ok = or i1 %fixed, %variable
  %a = and i1 %type_ok, %fresh
  %valid = and i1 %a, %size_ok
  br i1 %valid, label %save, label %unexpected
unexpected:
  ; These names are ancillary. Preserve the decoder's historical
  ; behavior for files using a different type or a nonstandard size.
  %optional = icmp uge i64 %i, 12
  br i1 %optional, label %attr_loop, label %fail
save:
  %value = getelementptr i8, ptr %buf, i64 %voff
  %vp = getelementptr ptr, ptr %values, i64 %i
  %sz = getelementptr i32, ptr %sizes, i64 %i
  store ptr %value, ptr %vp, align 8
  store i32 %asz32, ptr %sz, align 4
  br label %attr_loop
done:
  ; Base eight attributes plus type, name and chunkCount for multipart.
  %required = select i1 %mp, i32 3839, i32 255
  %present = and i32 %seen, %required
  %complete = icmp eq i32 %present, %required
  %end = add i64 %pos, 1
  %result = select i1 %complete, i64 %end, i64 0
  ret i64 %result
fail:
  ret i64 0
}

; Level 0 has at most 2^30 pixels. At most 31 levels per axis, so
; even the ripmap sum of all pairwise products fits comfortably in i64.
define internal i64 @exr_tile_count(i64 %w, i64 %h, i64 %tw, i64 %th, i8 %mode) nounwind memory(none) {
entry:
  %levels = and i8 %mode, 15
  %single = icmp eq i8 %levels, 0
  %rip = icmp eq i8 %levels, 2
  %round = lshr i8 %mode, 4
  %bias = zext i8 %round to i64
  br label %level
level:
  %x = phi i64 [ %w, %entry ], [ %xn, %next ]
  %y = phi i64 [ %h, %entry ], [ %yn, %next ]
  %mip = phi i64 [ 0, %entry ], [ %mip1, %next ]
  %sx = phi i64 [ 0, %entry ], [ %sx1, %next ]
  %sy = phi i64 [ 0, %entry ], [ %sy1, %next ]
  ; An exhausted axis contributes one tile to a mip level but no new
  ; levels to the independent ripmap axis sum.
  %xd = icmp eq i64 %x, 0
  %yd = icmp eq i64 %y, 0
  %wx = add i64 %x, %tw
  %hy = add i64 %y, %th
  %wx1 = sub i64 %wx, 1
  %hy1 = sub i64 %hy, 1
  %nx = udiv i64 %wx1, %tw
  %ny = udiv i64 %hy1, %th
  %sx1 = add i64 %sx, %nx
  %sy1 = add i64 %sy, %ny
  %mx = select i1 %xd, i64 1, i64 %nx
  %my = select i1 %yd, i64 1, i64 %ny
  %tiles = mul i64 %mx, %my
  %mip1 = add i64 %mip, %tiles
  %last_x = icmp ule i64 %x, 1
  %last_y = icmp ule i64 %y, 1
  %both = and i1 %last_x, %last_y
  %done = or i1 %single, %both
  br i1 %done, label %finish, label %next
next:
  %xb = add i64 %x, %bias
  %yb = add i64 %y, %bias
  %xh = lshr i64 %xb, 1
  %yh = lshr i64 %yb, 1
  %xn = select i1 %last_x, i64 0, i64 %xh
  %yn = select i1 %last_y, i64 0, i64 %yh
  br label %level
finish:
  %pairs = mul i64 %sx1, %sy1
  %count = select i1 %rip, i64 %pairs, i64 %mip1
  ret i64 %count
}

; Check every part before exposing any chunk to a decoder. Keep only part 0.
define hidden i32 @exr_read_headers(ptr %buf, i64 %len, ptr captures(none) %header, ptr captures(none) %chs, ptr %metadata) nounwind {
entry:
  %values = alloca [18 x ptr], align 8
  %sizes = alloca [18 x i32], align 4
  %scratch = alloca [64 x %struct.LmlExrChannelDesc], align 8
  %meta_tmp = alloca %struct.LmlExrMetadata, align 4
  %nn = icmp ne ptr %buf, null
  %enough = icmp sge i64 %len, 16
  %in = and i1 %nn, %enough
  br i1 %in, label %magic, label %fail
magic:
  %id = load i32, ptr %buf, align 1
  %vp = getelementptr i8, ptr %buf, i64 4
  %ver = load i32, ptr %vp, align 1
  %magic_ok = icmp eq i32 %id, 20000630
  ; Only flags 0x200, 0x400, 0x800 and 0x1000 are defined.
  %fixed = and i32 %ver, -7681
  %version_ok = icmp eq i32 %fixed, 2
  %mp_bit = and i32 %ver, 4096
  %mp = icmp ne i32 %mp_bit, 0
  %tile_bit = and i32 %ver, 512
  %tile_flag = icmp ne i32 %tile_bit, 0
  %deep_bit = and i32 %ver, 2048
  %deep = icmp ne i32 %deep_bit, 0
  %names = and i32 %ver, 1024
  %long = icmp ne i32 %names, 0
  %limit = select i1 %long, i64 255, i64 31
  %bad_flags = select i1 %mp, i1 %tile_flag, i1 %deep
  %flags_ok = xor i1 %bad_flags, true
  %ok0 = and i1 %magic_ok, %version_ok
  %ok = and i1 %ok0, %flags_ok
  br i1 %ok, label %part, label %fail

part:
  %start = phi i64 [ 8, %magic ], [ %end, %peek ]
  %prior = phi i64 [ 0, %magic ], [ %total, %peek ]
  %first = icmp eq i64 %prior, 0
  %descs = select i1 %first, ptr %chs, ptr %scratch
  %end = call i64 @exr_attributes(ptr %buf, i64 %len, i64 %start, i64 %limit, i1 %mp, ptr %values, ptr %sizes)
  %fits = icmp ult i64 %end, %len
  %parsed = icmp ne i64 %end, 0
  %header_ok = and i1 %parsed, %fits
  br i1 %header_ok, label %maybe_copy, label %fail
maybe_copy:
  %requested = icmp ne ptr %metadata, null
  %collect = and i1 %requested, %first
  br i1 %collect, label %copy, label %check_part
copy:
  call void @copy_metadata(ptr %values, ptr %meta_tmp)
  br label %check_part
check_part:
  %list_p = getelementptr ptr, ptr %values, i64 0
  %list = load ptr, ptr %list_p, align 8
  %compression_p = getelementptr ptr, ptr %values, i64 1
  %compression = load ptr, ptr %compression_p, align 8
  %window_p = getelementptr ptr, ptr %values, i64 2
  %window = load ptr, ptr %window_p, align 8
  %display_p = getelementptr ptr, ptr %values, i64 3
  %display = load ptr, ptr %display_p, align 8
  %order_p = getelementptr ptr, ptr %values, i64 4
  %order = load ptr, ptr %order_p, align 8
  %aspect_p = getelementptr ptr, ptr %values, i64 5
  %aspect = load ptr, ptr %aspect_p, align 8
  %screen_p = getelementptr ptr, ptr %values, i64 7
  %screen = load ptr, ptr %screen_p, align 8
  %tiles_p = getelementptr ptr, ptr %values, i64 8
  %tiles = load ptr, ptr %tiles_p, align 8
  %type_p = getelementptr ptr, ptr %values, i64 9
  %type = load ptr, ptr %type_p, align 8
  %count_p = getelementptr ptr, ptr %values, i64 11
  %count = load ptr, ptr %count_p, align 8
  %list_sp = getelementptr i32, ptr %sizes, i64 0
  %list_size = load i32, ptr %list_sp, align 4
  %type_sp = getelementptr i32, ptr %sizes, i64 9
  %type_size = load i32, ptr %type_sp, align 4
  %name_sp = getelementptr i32, ptr %sizes, i64 10
  %name_size = load i32, ptr %name_sp, align 4
  %list_len = zext i32 %list_size to i64
  %nch = call i32 @exr_channels(ptr %list, i64 %list_len, i64 %limit, ptr %descs)
  %has_ch = icmp sgt i32 %nch, 0
  %comp8 = load i8, ptr %compression, align 1
  %comp = zext i8 %comp8 to i32
  %lines = call i32 @lml_exr_lines_per_block(i32 %comp)
  ; Later parts can use B44 or B44A even though part 0 cannot.
  %b44 = and i32 %comp, -2
  %other_b44 = icmp eq i32 %b44, 6
  %skip_b44 = select i1 %first, i1 false, i1 %other_b44
  %lpb = select i1 %skip_b44, i32 32, i32 %lines
  %supported = icmp sgt i32 %lpb, 0
  %channels_ok = and i1 %has_ch, %supported
  %name_present = icmp sgt i32 %name_size, 0
  %name_ok = select i1 %mp, i1 %name_present, i1 true
  ; Match the reference header's 1e-6 to 1e6 pixel aspect ratio range.
  %ratio = load float, ptr %aspect, align 1
  %ratio_min = fcmp oge float %ratio, f0x358637BD
  %ratio_max = fcmp ole float %ratio, 1000000.0
  %ratio_ok = and i1 %ratio_min, %ratio_max
  %screen_width = load float, ptr %screen, align 1
  %screen_ok = fcmp oge float %screen_width, 0.0
  %view_ok = and i1 %ratio_ok, %screen_ok
  %fields_ok = and i1 %channels_ok, %name_ok
  %part_ok = and i1 %fields_ok, %view_ok
  br i1 %part_ok, label %dimensions, label %fail
dimensions:
  %dxmin_p = getelementptr i32, ptr %display, i64 0
  %dxmin = load i32, ptr %dxmin_p, align 1
  %dymin_p = getelementptr i32, ptr %display, i64 1
  %dymin = load i32, ptr %dymin_p, align 1
  %dxmax_p = getelementptr i32, ptr %display, i64 2
  %dxmax = load i32, ptr %dxmax_p, align 1
  %dymax_p = getelementptr i32, ptr %display, i64 3
  %dymax = load i32, ptr %dymax_p, align 1
  %xmin_p = getelementptr i32, ptr %window, i64 0
  %xmin = load i32, ptr %xmin_p, align 1
  %xmin64 = sext i32 %xmin to i64
  %ymin_p = getelementptr i32, ptr %window, i64 1
  %ymin = load i32, ptr %ymin_p, align 1
  %ymin64 = sext i32 %ymin to i64
  %xmax_p = getelementptr i32, ptr %window, i64 2
  %xmax = load i32, ptr %xmax_p, align 1
  %xmax64 = sext i32 %xmax to i64
  %ymax_p = getelementptr i32, ptr %window, i64 3
  %ymax = load i32, ptr %ymax_p, align 1
  %ymax64 = sext i32 %ymax to i64
  %dx = icmp sge i32 %dxmax, %dxmin
  %dy = icmp sge i32 %dymax, %dymin
  %display_ok = and i1 %dx, %dy
  %wm1 = sub i64 %xmax64, %xmin64
  %hm1 = sub i64 %ymax64, %ymin64
  %w_ok = icmp ult i64 %wm1, 1073741824
  %h_ok = icmp ult i64 %hm1, 1073741824
  %w = add i64 %wm1, 1
  %h = add i64 %hm1, 1
  %pixels = mul i64 %w, %h
  %cap = icmp ule i64 %pixels, 1073741824
  %axes = and i1 %w_ok, %h_ok
  %windows = and i1 %axes, %display_ok
  %size_ok = and i1 %windows, %cap
  br i1 %size_ok, label %layout, label %fail
layout:
  %has_tiles = icmp ne ptr %tiles, null
  %consistent = icmp eq i1 %tile_flag, %has_tiles
  %tile_ok = or i1 %mp, %consistent
  %line = load i8, ptr %order, align 1
  %max_order = select i1 %has_tiles, i8 2, i8 1
  %line_ok = icmp ule i8 %line, %max_order
  %layout_ok = and i1 %line_ok, %tile_ok
  br i1 %layout_ok, label %part_type, label %fail
part_type:
  %has_type = icmp ne ptr %type, null
  br i1 %has_type, label %check_type, label %chunks
check_type:
  %flat_type = select i1 %has_tiles, ptr @s_exr_tiledimage, ptr @s_exr_scanlineimage
  %flat_size = select i1 %has_tiles, i32 10, i32 13
  %flat_match = call i32 @lml_slice_eq(ptr %type, i32 %type_size, ptr %flat_type, i32 %flat_size, i32 0)
  %flat = icmp ne i32 %flat_match, 0
  %deep_type = select i1 %has_tiles, ptr @s_exr_deeptile, ptr @s_exr_deepscanline
  %deep_size = select i1 %has_tiles, i32 8, i32 12
  %deep_match = call i32 @lml_slice_eq(ptr %type, i32 %type_size, ptr %deep_type, i32 %deep_size, i32 0)
  %is_deep = icmp ne i32 %deep_match, 0
  %deep_allowed = select i1 %first, i1 false, i1 %deep
  %skip_deep = and i1 %is_deep, %deep_allowed
  %type_ok = or i1 %flat, %skip_deep
  br i1 %type_ok, label %chunks, label %fail
chunks:
  br i1 %has_tiles, label %tile_info, label %scan
scan:
  %lpb64 = zext i32 %lpb to i64
  %blocks0 = udiv i64 %hm1, %lpb64
  %blocks = add i64 %blocks0, 1
  br label %check_count
tile_info:
  %thp = getelementptr i8, ptr %tiles, i64 4
  %modep = getelementptr i8, ptr %tiles, i64 8
  %tw = load i32, ptr %tiles, align 1
  %th = load i32, ptr %thp, align 1
  %mode = load i8, ptr %modep, align 1
  %tw_ok = icmp sgt i32 %tw, 0
  %th_ok = icmp sgt i32 %th, 0
  %ts_ok = and i1 %tw_ok, %th_ok
  %level = and i8 %mode, 15
  %level_ok = icmp ule i8 %level, 2
  %round_ok = icmp ult i8 %mode, 32
  %mode_ok = and i1 %level_ok, %round_ok
  %tiles_ok = and i1 %ts_ok, %mode_ok
  br i1 %tiles_ok, label %tile_count, label %fail
tile_count:
  %tw64 = zext i32 %tw to i64
  %th64 = zext i32 %th to i64
  %tile_total = call i64 @exr_tile_count(i64 %w, i64 %h, i64 %tw64, i64 %th64, i8 %mode)
  br label %check_count
check_count:
  %entries = phi i64 [ %blocks, %scan ], [ %tile_total, %tile_count ]
  %tile_w = phi i32 [ 0, %scan ], [ %tw, %tile_count ]
  %tile_h = phi i32 [ 0, %scan ], [ %th, %tile_count ]
  %has_count = icmp ne ptr %count, null
  br i1 %has_count, label %declared, label %add_count
declared:
  %n = load i32, ptr %count, align 1
  %n64 = sext i32 %n to i64
  %matches = icmp eq i64 %entries, %n64
  br i1 %matches, label %add_count, label %fail
add_count:
  ; Prior count already fits len/8 and this part has at most 31^2 * 2^30 entries.
  %total = add i64 %prior, %entries
  %available = sub i64 %len, %end
  %capacity = lshr i64 %available, 3
  %fit = icmp ule i64 %total, %capacity
  br i1 %fit, label %keep, label %fail
keep:
  br i1 %first, label %format, label %part_done
format:
  %ci = phi i32 [ 0, %keep ], [ %ci1, %format ]
  %tp = getelementptr %struct.LmlExrChannelDesc, ptr %chs, i32 %ci, i32 1
  %pt = load i32, ptr %tp, align 4
  %half = icmp eq i32 %pt, 1
  %ci1 = add i32 %ci, 1
  %more = icmp ult i32 %ci1, %nch
  %again = and i1 %half, %more
  br i1 %again, label %format, label %save
save:
  %fmt = select i1 %half, i32 1, i32 2
  %width = trunc i64 %w to i32
  %height = trunc i64 %h to i32
  %multi = zext i1 %mp to i32
  %h2 = insertvalue %struct.ExrHeader zeroinitializer, i32 %width, 2
  %h3 = insertvalue %struct.ExrHeader %h2, i32 %height, 3
  %h4 = insertvalue %struct.ExrHeader %h3, i32 %ymin, 4
  %h5 = insertvalue %struct.ExrHeader %h4, i32 %nch, 5
  %h6 = insertvalue %struct.ExrHeader %h5, i32 %comp, 6
  %h7 = insertvalue %struct.ExrHeader %h6, i32 %tile_w, 7
  %h8 = insertvalue %struct.ExrHeader %h7, i32 %tile_h, 8
  %h9 = insertvalue %struct.ExrHeader %h8, i32 %multi, 9
  %h10 = insertvalue %struct.ExrHeader %h9, i32 %fmt, 10
  %h11 = insertvalue %struct.ExrHeader %h10, i64 %entries, 11
  store %struct.ExrHeader %h11, ptr %header, align 8
  br label %part_done
part_done:
  br i1 %mp, label %peek, label %table
peek:
  %p = getelementptr i8, ptr %buf, i64 %end
  %byte = load i8, ptr %p, align 1
  %last = icmp eq i8 %byte, 0
  br i1 %last, label %table, label %part
table:
  %extra = zext i1 %mp to i64
  %offset = add i64 %end, %extra
  %bytes = shl i64 %total, 3
  %table_end = add i64 %offset, %bytes
  %valid = icmp ule i64 %table_end, %len
  br i1 %valid, label %validate, label %fail
; Include even skipped parts and nonzero levels in the offset bounds check.
validate:
  %pos = phi i64 [ %offset, %table ], [ %next, %advance ]
  %op = getelementptr i8, ptr %buf, i64 %pos
  %off = load i64, ptr %op, align 1
  %lower = icmp uge i64 %off, %table_end
  %upper = icmp ult i64 %off, %len
  %bounds = and i1 %lower, %upper
  br i1 %bounds, label %advance, label %fail
advance:
  %next = add i64 %pos, 8
  %done = icmp eq i64 %next, %table_end
  br i1 %done, label %success, label %validate
success:
  %ep = getelementptr %struct.ExrHeader, ptr %header, i64 0, i32 1
  store i64 %offset, ptr %header, align 8
  store i64 %table_end, ptr %ep, align 8
  %write_md = icmp ne ptr %metadata, null
  br i1 %write_md, label %commit_md, label %ret_ok
commit_md:
  %md_val = load %struct.LmlExrMetadata, ptr %meta_tmp, align 4
  store %struct.LmlExrMetadata %md_val, ptr %metadata, align 4
  br label %ret_ok
ret_ok:
  ret i32 1
fail:
  ret i32 0
}

; Full OpenEXR 2.0 reader (scanline, level-0 tiled, multipart part 0) supporting
; NONE, RLE, ZIPS, ZIP, PIZ, PXR24, DWAA, DWAB.
; Allocates *out_pixels_f32 (w * h * n_ch floats, channel-interleaved in sorted channel order).
; Caller frees *out_pixels_f32 via @lml_free. Returns 1 on success, 0 on error.
; API: Decode to allocated interleaved floats, even for HALF input, in sorted channel order (plain RGB: B,G,R). On 1 free pixels with `lml_free`.
define dso_local i32 @lml_exr_decode_interleaved_f32_alloc(ptr %buf, i64 %len, ptr %out_w, ptr %out_h, ptr %out_nch, ptr %out_fmt, ptr %out_pixels_f32) nounwind {
entry:
  %header = alloca %struct.ExrHeader, align 8
  %chs = alloca [64 x %struct.LmlExrChannelDesc], align 8
  %ow_nn = icmp ne ptr %out_w, null
  %oh_nn = icmp ne ptr %out_h, null
  %oc_nn = icmp ne ptr %out_nch, null
  %of_nn = icmp ne ptr %out_fmt, null
  %op_nn = icmp ne ptr %out_pixels_f32, null
  %o01 = and i1 %ow_nn, %oh_nn
  %o23 = and i1 %oc_nn, %of_nn
  %o03 = and i1 %o01, %o23
  %o_all = and i1 %o03, %op_nn
  br i1 %o_all, label %init_out, label %fail

init_out:
  store ptr null, ptr %out_pixels_f32, align 8

  %read = call i32 @exr_read_headers(ptr %buf, i64 %len, ptr %header, ptr %chs, ptr null)
  %valid = icmp ne i32 %read, 0
  br i1 %valid, label %allocate, label %fail
allocate:
  %meta = load %struct.ExrHeader, ptr %header, align 8
  %w = extractvalue %struct.ExrHeader %meta, 2
  %h = extractvalue %struct.ExrHeader %meta, 3
  %nch = extractvalue %struct.ExrHeader %meta, 5
  %fmt = extractvalue %struct.ExrHeader %meta, 10
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  %c64 = zext i32 %nch to i64
  %pixels = mul i64 %w64, %h64
  %samples = mul i64 %pixels, %c64
  %bytes = shl i64 %samples, 2
  %out = call ptr @lml_alloc_zero(i64 %bytes)
  %allocated = icmp ne ptr %out, null
  br i1 %allocated, label %decode, label %fail
decode:
  %status = call i32 @exr_scatter_chunks(ptr %buf, i64 %len, ptr %header, ptr %chs, ptr null, ptr %out, i1 false)
  %ok = icmp ne i32 %status, 0
  br i1 %ok, label %success, label %release
success:
  store i32 %w, ptr %out_w, align 4
  store i32 %h, ptr %out_h, align 4
  store i32 %nch, ptr %out_nch, align 4
  store i32 %fmt, ptr %out_fmt, align 4
  store ptr %out, ptr %out_pixels_f32, align 8
  ret i32 1
release:
  call void @lml_free(ptr %out)
  br label %fail
fail:
  ret i32 0
}

; Raw callers request interleaved FLOAT in alphabetical order. Image callers
; supply the channel map and can request direct, bit-exact HALF stores.
define hidden i32 @exr_scatter_chunks(ptr %buf, i64 %len, ptr captures(none) %header, ptr %chs, ptr %map, ptr captures(none) %out_pix, i1 %native_half) nounwind {
entry:
  %meta = load %struct.ExrHeader, ptr %header, align 8
  %otbl_off = extractvalue %struct.ExrHeader %meta, 0
  %otbl_end = extractvalue %struct.ExrHeader %meta, 1
  %w = extractvalue %struct.ExrHeader %meta, 2
  %h = extractvalue %struct.ExrHeader %meta, 3
  %fy0 = extractvalue %struct.ExrHeader %meta, 4
  %f_nch = extractvalue %struct.ExrHeader %meta, 5
  %f_comp = extractvalue %struct.ExrHeader %meta, 6
  %f_tw = extractvalue %struct.ExrHeader %meta, 7
  %f_th = extractvalue %struct.ExrHeader %meta, 8
  %multi = extractvalue %struct.ExrHeader %meta, 9
  %part0_entries = extractvalue %struct.ExrHeader %meta, 11
  %is_mp = icmp ne i32 %multi, 0
  %is_tiled = icmp ne i32 %f_tw, 0
  %mapped = icmp ne ptr %map, null
  %fy0_64 = sext i32 %fy0 to i64
  %w64 = zext i32 %w to i64
  %h64 = zext i32 %h to i64
  br label %bpp_loop
bpp_loop:
  %bi = phi i32 [ 0, %entry ], [ %bi1, %bpp_loop ]
  %bpp = phi i64 [ 0, %entry ], [ %bpp1, %bpp_loop ]
  %bi64 = sext i32 %bi to i64
  %btp = getelementptr [64 x %struct.LmlExrChannelDesc], ptr %chs, i64 0, i64 %bi64, i32 1
  %bt = load i32, ptr %btp, align 4
  %b_is_h = icmp eq i32 %bt, 1
  %cb = select i1 %b_is_h, i64 2, i64 4
  %bpp1 = add i64 %bpp, %cb
  %bi1 = add i32 %bi, 1
  %bm = icmp slt i32 %bi1, %f_nch
  br i1 %bm, label %bpp_loop, label %setup_chunks

setup_chunks:
  %lpb = call i32 @lml_exr_lines_per_block(i32 %f_comp)
  %blk_w = select i1 %is_tiled, i32 %f_tw, i32 %w
  %blk_h = select i1 %is_tiled, i32 %f_th, i32 %lpb
  %bw64 = sext i32 %blk_w to i64
  %bh64 = sext i32 %blk_h to i64
  %wm1_bw = add i64 %w64, %bw64
  %wm1_bw1 = sub i64 %wm1_bw, 1
  %nx_t64 = sdiv i64 %wm1_bw1, %bw64
  %hm1_bh = add i64 %h64, %bh64
  %hm1_bh1 = sub i64 %hm1_bh, 1
  %ny_t64 = sdiv i64 %hm1_bh1, %bh64
  %n_chunks64 = mul i64 %nx_t64, %ny_t64
  %n_chunks = trunc i64 %n_chunks64 to i32
  %fnch64 = sext i32 %f_nch to i64
  ; Clamp effective block dims to min(blk, img) to prevent memory amplification
  %bw_gt = icmp sgt i64 %bw64, %w64
  %bh_gt = icmp sgt i64 %bh64, %h64
  %eff_bw = select i1 %bw_gt, i64 %w64, i64 %bw64
  %eff_bh = select i1 %bh_gt, i64 %h64, i64 %bh64
  %max_b0 = mul i64 %eff_bw, %eff_bh
  %max_blk = mul i64 %max_b0, %bpp1
  %raw_blk = call ptr @lml_alloc_zero(i64 %max_blk)
  %rb_ok = icmp ne ptr %raw_blk, null
  br i1 %rb_ok, label %alloc_seen_chk, label %fail

alloc_seen_chk:
  br i1 %is_tiled, label %alloc_seen, label %ck_init

alloc_seen:
  %n_ck_pad = add i64 %n_chunks64, 7
  %seen_bytes = lshr i64 %n_ck_pad, 3
  %seen_alloc = call ptr @lml_alloc_zero(i64 %seen_bytes)
  %seen_ok = icmp ne ptr %seen_alloc, null
  br i1 %seen_ok, label %ck_init, label %fail_raw_only

fail_raw_only:
  call void @lml_free(ptr %raw_blk)
  br label %fail

ck_init:
  %seen = phi ptr [ null, %alloc_seen_chk ], [ %seen_alloc, %alloc_seen ]
  %chs0 = getelementptr [64 x %struct.LmlExrChannelDesc], ptr %chs, i64 0, i64 0
  br label %ck_loop

ck_loop:
  %ck = phi i64 [ 0, %ck_init ], [ %ck1, %ck_next ]
  %seen_l0 = phi i64 [ 0, %ck_init ], [ %seen_l0_n, %ck_next ]
  %ck_done = icmp sge i64 %ck, %part0_entries
  br i1 %ck_done, label %chk_complete, label %ck_read

ck_read:
  %ck8 = shl i64 %ck, 3
  %op_off = add i64 %otbl_off, %ck8
  %op_p = getelementptr i8, ptr %buf, i64 %op_off
  %boff0 = load i64, ptr %op_p, align 1
  %boff_in = icmp ule i64 %boff0, %len
  %boff_pos = icmp uge i64 %boff0, %otbl_end
  %boff_rem = sub i64 %len, %boff0
  %boff_fit8 = icmp sge i64 %boff_rem, 8
  %boff_a = and i1 %boff_in, %boff_pos
  %boff_ok = and i1 %boff_a, %boff_fit8
  br i1 %boff_ok, label %ck_mp, label %fail_free

ck_mp:
  br i1 %is_mp, label %ck_rd_part, label %ck_coords

ck_rd_part:
  %pn_p = getelementptr i8, ptr %buf, i64 %boff0
  %pnum = load i32, ptr %pn_p, align 1
  %pnum0 = icmp eq i32 %pnum, 0
  %boff_mp = add i64 %boff0, 4
  br i1 %pnum0, label %ck_coords, label %fail_free

ck_coords:
  %cpos = phi i64 [ %boff0, %ck_mp ], [ %boff_mp, %ck_rd_part ]
  br i1 %is_tiled, label %ck_tile_hdr, label %ck_scan_hdr

ck_tile_hdr:
  %th_rem = sub i64 %len, %cpos
  %th_fit = icmp sge i64 %th_rem, 20
  br i1 %th_fit, label %ck_tile_rd, label %fail_free
ck_tile_rd:
  %th_end = add i64 %cpos, 20
  %txp = getelementptr i8, ptr %buf, i64 %cpos
  %typ_o = add i64 %cpos, 4
  %lxp_o = add i64 %cpos, 8
  %lyp_o = add i64 %cpos, 12
  %tsp_o = add i64 %cpos, 16
  %typ = getelementptr i8, ptr %buf, i64 %typ_o
  %lxp = getelementptr i8, ptr %buf, i64 %lxp_o
  %lyp = getelementptr i8, ptr %buf, i64 %lyp_o
  %tsp = getelementptr i8, ptr %buf, i64 %tsp_o
  %tx = load i32, ptr %txp, align 1
  %ty = load i32, ptr %typ, align 1
  %lx = load i32, ptr %lxp, align 1
  %ly = load i32, ptr %lyp, align 1
  %tsz32 = load i32, ptr %tsp, align 1
  %lx0 = icmp eq i32 %lx, 0
  %ly0 = icmp eq i32 %ly, 0
  %l0_a = and i1 %lx0, %ly0
  br i1 %l0_a, label %ck_tile_l0, label %ck_tile_nonl0
ck_tile_nonl0:
  ; Non-zero MIP/RIP level tile (e.g. RANDOM_Y order): validate bounds and skip.
  %nl_lx = icmp sge i32 %lx, 0
  %nl_ly = icmp sge i32 %ly, 0
  %nl_tx = icmp sge i32 %tx, 0
  %nl_ty = icmp sge i32 %ty, 0
  %nl_psz = sext i32 %tsz32 to i64
  %nl_rem = sub i64 %len, %th_end
  %nl_fit = icmp ule i64 %nl_psz, %nl_rem
  %nl_0 = and i1 %nl_lx, %nl_ly
  %nl_1 = and i1 %nl_tx, %nl_ty
  %nl_01 = and i1 %nl_0, %nl_1
  %nl_ok = and i1 %nl_01, %nl_fit
  br i1 %nl_ok, label %ck_next, label %fail_free
ck_tile_l0:
  %tx64 = sext i32 %tx to i64
  %ty64 = sext i32 %ty to i64
  %tx_ok = icmp ult i64 %tx64, %nx_t64
  %ty_ok = icmp ult i64 %ty64, %ny_t64
  %txy_ok = and i1 %tx_ok, %ty_ok
  br i1 %txy_ok, label %ck_tile_seen, label %fail_free
ck_tile_seen:
  %ty_nx = mul i64 %ty64, %nx_t64
  %tidx = add i64 %ty_nx, %tx64
  %tbyte = lshr i64 %tidx, 3
  %tbit64 = and i64 %tidx, 7
  %tbit = trunc i64 %tbit64 to i8
  %tmask = shl i8 1, %tbit
  %seen_p = getelementptr i8, ptr %seen, i64 %tbyte
  %seen_b = load i8, ptr %seen_p, align 1
  %seen_and = and i8 %seen_b, %tmask
  %is_dup = icmp ne i8 %seen_and, 0
  br i1 %is_dup, label %fail_free, label %ck_tile_mark
ck_tile_mark:
  %seen_new = or i8 %seen_b, %tmask
  store i8 %seen_new, ptr %seen_p, align 1
  %seen_l0_inc = add i64 %seen_l0, 1
  br label %ck_tile_ok
ck_tile_ok:
  %tx0_64 = mul i64 %tx64, %bw64
  %ty0_64 = mul i64 %ty64, %bh64
  %tx0 = trunc i64 %tx0_64 to i32
  %ty0 = trunc i64 %ty0_64 to i32
  br label %ck_decomp

ck_scan_hdr:
  %sh_rem = sub i64 %len, %cpos
  %sh_fit = icmp sge i64 %sh_rem, 8
  br i1 %sh_fit, label %ck_scan_rd, label %fail_free
ck_scan_rd:
  %sh_end = add i64 %cpos, 8
  %syp = getelementptr i8, ptr %buf, i64 %cpos
  %ssp_o = add i64 %cpos, 4
  %ssp = getelementptr i8, ptr %buf, i64 %ssp_o
  %sy_raw = load i32, ptr %syp, align 1
  %ssz32 = load i32, ptr %ssp, align 1
  %sy_raw64 = sext i32 %sy_raw to i64
  %sy0_64 = sub i64 %sy_raw64, %fy0_64
  %expected_row = mul i64 %ck, %bh64
  %sy_in = icmp eq i64 %sy0_64, %expected_row
  br i1 %sy_in, label %ck_scan_ok, label %fail_free
ck_scan_ok:
  %sy0 = trunc i64 %sy0_64 to i32
  br label %ck_decomp

ck_decomp:
  %x0 = phi i32 [ %tx0, %ck_tile_ok ], [ 0, %ck_scan_ok ]
  %y0 = phi i32 [ %ty0, %ck_tile_ok ], [ %sy0, %ck_scan_ok ]
  %psize32 = phi i32 [ %tsz32, %ck_tile_ok ], [ %ssz32, %ck_scan_ok ]
  %d_off = phi i64 [ %th_end, %ck_tile_ok ], [ %sh_end, %ck_scan_ok ]
  %seen_l0_d = phi i64 [ %seen_l0_inc, %ck_tile_ok ], [ %seen_l0, %ck_scan_ok ]
  %psize = sext i32 %psize32 to i64
  %d_rem = sub i64 %len, %d_off
  %d_fit = icmp ule i64 %psize, %d_rem
  %rem_x = sub i32 %w, %x0
  %rem_y = sub i32 %h, %y0
  %gt_x = icmp sgt i32 %rem_x, %blk_w
  %gt_y = icmp sgt i32 %rem_y, %blk_h
  %cur_bw = select i1 %gt_x, i32 %blk_w, i32 %rem_x
  %cur_bh = select i1 %gt_y, i32 %blk_h, i32 %rem_y
  %ok_cbw = icmp sgt i32 %cur_bw, 0
  %ok_cbh = icmp sgt i32 %cur_bh, 0
  %ok_x0 = icmp sge i32 %x0, 0
  %ok_y0 = icmp sge i32 %y0, 0
  %ck_o1 = and i1 %ok_cbw, %ok_cbh
  %ck_o2 = and i1 %ok_x0, %ok_y0
  %ck_o01 = and i1 %d_fit, %ck_o1
  %ck_ok = and i1 %ck_o01, %ck_o2
  br i1 %ck_ok, label %run_decomp, label %fail_free

run_decomp:
  %cbw64 = sext i32 %cur_bw to i64
  %cbh64 = sext i32 %cur_bh to i64
  %cwh = mul i64 %cbw64, %cbh64
  %uncomp = mul i64 %cwh, %bpp1
  %src_p = getelementptr i8, ptr %buf, i64 %d_off
  %dok = call i32 @lml_exr_decompress_block(i32 %f_comp, ptr %src_p, i64 %psize, ptr %raw_blk, i64 %uncomp, ptr %chs0, i32 %f_nch, i32 %cur_bw, i32 %cur_bh)
  %d_good = icmp ne i32 %dok, 0
  br i1 %d_good, label %scatter_init, label %fail_free

scatter_init:
  br label %sc_y

sc_y:
  %sy = phi i32 [ 0, %scatter_init ], [ %sy1, %sc_ynext ]
  %bpos_y = phi i64 [ 0, %scatter_init ], [ %bpos_c_end, %sc_ynext ]
  %sy_done = icmp sge i32 %sy, %cur_bh
  br i1 %sy_done, label %ck_next, label %sc_c

sc_c:
  %sc = phi i32 [ 0, %sc_y ], [ %sc1, %sc_cnext ]
  %bpos_c = phi i64 [ %bpos_y, %sc_y ], [ %bpos_x_end, %sc_cnext ]
  %sc_done = icmp sge i32 %sc, %f_nch
  br i1 %sc_done, label %sc_ynext, label %sc_xinit

sc_xinit:
  %sc64 = sext i32 %sc to i64
  %spt_p = getelementptr [64 x %struct.LmlExrChannelDesc], ptr %chs, i64 0, i64 %sc64, i32 1
  %spt = load i32, ptr %spt_p, align 4
  %s_is_h = icmp eq i32 %spt, 1
  %s_is_u = icmp eq i32 %spt, 0
  %sbps = select i1 %s_is_h, i64 2, i64 4
  %dy_tot = add i32 %y0, %sy
  %dy64 = sext i32 %dy_tot to i64
  %x0_64 = sext i32 %x0 to i64
  %row_px = mul i64 %dy64, %w64
  br i1 %mapped, label %remap, label %destination
remap:
  %map_p = getelementptr i32, ptr %map, i64 %sc64
  %mapped_idx = load i32, ptr %map_p, align 4
  %dst_idx = zext i32 %mapped_idx to i64
  br label %destination
destination:
  %dst_ch = phi i64 [ %sc64, %sc_xinit ], [ %dst_idx, %remap ]
  br label %sc_x

sc_x:
  %sx = phi i64 [ 0, %destination ], [ %sx1, %sc_xnext ]
  %bp = phi i64 [ %bpos_c, %destination ], [ %bp1, %sc_xnext ]
  %sx_done = icmp sge i64 %sx, %cbw64
  br i1 %sx_done, label %sc_cnext, label %sc_val

sc_val:
  %dx_tot = add i64 %x0_64, %sx
  %px_idx = add i64 %row_px, %dx_tot
  %px_ch = mul i64 %px_idx, %fnch64
  %out_idx = add i64 %px_ch, %dst_ch
  %vp_b = getelementptr i8, ptr %raw_blk, i64 %bp
  br i1 %s_is_h, label %sc_ld_h, label %sc_chk_u

sc_ld_h:
  %hv = load i16, ptr %vp_b, align 1
  br i1 %native_half, label %sc_st_h, label %sc_convert
sc_st_h:
  %op_h = getelementptr i16, ptr %out_pix, i64 %out_idx
  store i16 %hv, ptr %op_h, align 2
  br label %sc_xnext
sc_convert:
  %fh = call float @lml_half_to_f32(i16 %hv)
  br label %sc_st

sc_chk_u:
  br i1 %s_is_u, label %sc_ld_u, label %sc_ld_f

sc_ld_u:
  %uv = load i32, ptr %vp_b, align 1
  %fu = uitofp i32 %uv to float
  br label %sc_st

sc_ld_f:
  %ff = load float, ptr %vp_b, align 1
  br label %sc_st

sc_st:
  %fval = phi float [ %fh, %sc_convert ], [ %fu, %sc_ld_u ], [ %ff, %sc_ld_f ]
  %op_f = getelementptr float, ptr %out_pix, i64 %out_idx
  store float %fval, ptr %op_f, align 4
  br label %sc_xnext

sc_xnext:
  %bp1 = add i64 %bp, %sbps
  %sx1 = add i64 %sx, 1
  br label %sc_x

sc_cnext:
  %bpos_x_end = phi i64 [ %bp, %sc_x ]
  %sc1 = add i32 %sc, 1
  br label %sc_c

sc_ynext:
  %bpos_c_end = phi i64 [ %bpos_c, %sc_c ]
  %sy1 = add i32 %sy, 1
  br label %sc_y

ck_next:
  %seen_l0_n = phi i64 [ %seen_l0, %ck_tile_nonl0 ], [ %seen_l0_d, %sc_y ]
  %ck1 = add i64 %ck, 1
  br label %ck_loop

chk_complete:
  %l0_all = icmp eq i64 %seen_l0, %n_chunks64
  %complete = select i1 %is_tiled, i1 %l0_all, i1 true
  br i1 %complete, label %decode_ok, label %fail_free

decode_ok:
  call void @lml_free(ptr %seen)
  call void @lml_free(ptr %raw_blk)
  ret i32 1
fail_free:
  call void @lml_free(ptr %seen)
  call void @lml_free(ptr %raw_blk)
  br label %fail
fail:
  ret i32 0
}

; Collect typed values while the validated header is still live. All values
; are copied, so no pointer into the input buffer escapes to the caller.
define internal void @copy_metadata(ptr captures(none) %values, ptr captures(none) %out) nounwind {
entry:
  store %struct.LmlExrMetadata zeroinitializer, ptr %out, align 4
  %cp = getelementptr ptr, ptr %values, i64 1
  %c = load ptr, ptr %cp, align 8
  %byte = load i8, ptr %c, align 1
  %comp = zext i8 %byte to i32
  %oc = getelementptr %struct.LmlExrMetadata, ptr %out, i64 0, i32 1
  store i32 %comp, ptr %oc, align 4
  store i32 3, ptr %out, align 4
  %p2 = getelementptr ptr, ptr %values, i64 2
  %s2 = load ptr, ptr %p2, align 8
  %d2 = getelementptr %struct.LmlExrMetadata, ptr %out, i64 0, i32 2
  call void @llvm.memcpy.p0.p0.i64(ptr %d2, ptr %s2, i64 16, i1 false)
  %p3 = getelementptr ptr, ptr %values, i64 3
  %s3 = load ptr, ptr %p3, align 8
  %d3 = getelementptr %struct.LmlExrMetadata, ptr %out, i64 0, i32 3
  call void @llvm.memcpy.p0.p0.i64(ptr %d3, ptr %s3, i64 16, i1 false)
  %p4 = getelementptr ptr, ptr %values, i64 12
  %s4 = load ptr, ptr %p4, align 8
  %d4 = getelementptr %struct.LmlExrMetadata, ptr %out, i64 0, i32 4
  %has4 = icmp ne ptr %s4, null
  br i1 %has4, label %copy4, label %next4
copy4:
  %old4 = load i32, ptr %out, align 4
  %flags4 = or i32 %old4, 4
  store i32 %flags4, ptr %out, align 4
  call void @llvm.memcpy.p0.p0.i64(ptr %d4, ptr %s4, i64 32, i1 false)
  br label %next4
next4:
  %p5 = getelementptr ptr, ptr %values, i64 13
  %s5 = load ptr, ptr %p5, align 8
  %d5 = getelementptr %struct.LmlExrMetadata, ptr %out, i64 0, i32 5
  %has5 = icmp ne ptr %s5, null
  br i1 %has5, label %copy5, label %next5
copy5:
  %old5 = load i32, ptr %out, align 4
  %flags5 = or i32 %old5, 8
  store i32 %flags5, ptr %out, align 4
  call void @llvm.memcpy.p0.p0.i64(ptr %d5, ptr %s5, i64 4, i1 false)
  br label %next5
next5:
  %p6 = getelementptr ptr, ptr %values, i64 14
  %s6 = load ptr, ptr %p6, align 8
  %d6 = getelementptr %struct.LmlExrMetadata, ptr %out, i64 0, i32 6
  %has6 = icmp ne ptr %s6, null
  br i1 %has6, label %copy6, label %next6
copy6:
  %old6 = load i32, ptr %out, align 4
  %flags6 = or i32 %old6, 16
  store i32 %flags6, ptr %out, align 4
  call void @llvm.memcpy.p0.p0.i64(ptr %d6, ptr %s6, i64 4, i1 false)
  br label %next6
next6:
  %p7 = getelementptr ptr, ptr %values, i64 15
  %s7 = load ptr, ptr %p7, align 8
  %d7 = getelementptr %struct.LmlExrMetadata, ptr %out, i64 0, i32 7
  %has7 = icmp ne ptr %s7, null
  br i1 %has7, label %copy7, label %next7
copy7:
  %old7 = load i32, ptr %out, align 4
  %flags7 = or i32 %old7, 32
  store i32 %flags7, ptr %out, align 4
  call void @llvm.memcpy.p0.p0.i64(ptr %d7, ptr %s7, i64 4, i1 false)
  br label %next7
next7:
  ret void
}

; Part zero, complete header only: no offset table or pixel payload needed.
define internal i1 @exr_read_part_zero(ptr %buf, i64 %len, ptr captures(none) %values) nounwind {
entry:
  %sizes = alloca [18 x i32], align 4
  %nn = icmp ne ptr %buf, null
  %enough = icmp sge i64 %len, 16
  %in = and i1 %nn, %enough
  br i1 %in, label %magic, label %fail
magic:
  %id = load i32, ptr %buf, align 1
  %vp = getelementptr i8, ptr %buf, i64 4
  %ver = load i32, ptr %vp, align 1
  %magic_ok = icmp eq i32 %id, 20000630
  ; Only flags 0x200, 0x400, 0x800 and 0x1000 are defined.
  %fixed = and i32 %ver, -7681
  %version_ok = icmp eq i32 %fixed, 2
  %mp_bit = and i32 %ver, 4096
  %mp = icmp ne i32 %mp_bit, 0
  %tile_bit = and i32 %ver, 512
  %tile_flag = icmp ne i32 %tile_bit, 0
  %deep_bit = and i32 %ver, 2048
  %deep = icmp ne i32 %deep_bit, 0
  %names = and i32 %ver, 1024
  %long = icmp ne i32 %names, 0
  %limit = select i1 %long, i64 255, i64 31
  %bad_flags = select i1 %mp, i1 %tile_flag, i1 %deep
  %flags_ok = xor i1 %bad_flags, true
  %ok0 = and i1 %magic_ok, %version_ok
  %ok = and i1 %ok0, %flags_ok
  br i1 %ok, label %read, label %fail
read:
  %end = call i64 @exr_attributes(ptr %buf, i64 %len, i64 8, i64 %limit, i1 %mp, ptr %values, ptr %sizes)
  %parsed = icmp ne i64 %end, 0
  ret i1 %parsed
fail:
  ret i1 false
}

; API: Inspect part-zero metadata in borrowed EXR bytes. Supply a writable LmlExrMetadata and check success before use.
define dso_local i32 @lml_exr_read_metadata(ptr %buf, i64 %len, ptr %out) nounwind {
entry:
  %values = alloca [18 x ptr], align 8
  %missing = icmp eq ptr %out, null
  br i1 %missing, label %fail, label %validate
validate:
  %parsed = call i1 @exr_read_part_zero(ptr %buf, i64 %len, ptr %values)
  br i1 %parsed, label %copy, label %fail
copy:
  call void @copy_metadata(ptr %values, ptr %out)
  ret i32 1
fail:
  ret i32 0
}

; The presence bit is independent of whether the caller requested a copy.
define internal i1 @copy_transform(ptr captures(address_is_null) %src, ptr captures(address_is_null) %dst) nounwind memory(argmem: readwrite) {
entry:
  %present = icmp ne ptr %src, null
  %requested = icmp ne ptr %dst, null
  %copy = and i1 %present, %requested
  br i1 %copy, label %write, label %done
write:
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 64, i1 false)
  br label %done
done:
  ret i1 %present
}

; API: Inspect the first header in borrowed EXR bytes. Return -1 on error or a presence mask (1 for worldToCamera, 2 for worldToNDC). Each output is null or 16 writable floats in file order. Absent attributes leave their outputs untouched.
define dso_local i32 @lml_exr_read_transforms(ptr %buf, i64 %len, ptr captures(address_is_null) %world_to_camera, ptr captures(address_is_null) %world_to_ndc) nounwind {
entry:
  %values = alloca [18 x ptr], align 8
  %parsed = call i1 @exr_read_part_zero(ptr %buf, i64 %len, ptr %values)
  br i1 %parsed, label %copy, label %fail
copy:
  %cp = getelementptr ptr, ptr %values, i64 16
  %np = getelementptr ptr, ptr %values, i64 17
  %camera = load ptr, ptr %cp, align 8
  %ndc = load ptr, ptr %np, align 8
  %has_camera = call i1 @copy_transform(ptr %camera, ptr %world_to_camera)
  %has_ndc = call i1 @copy_transform(ptr %ndc, ptr %world_to_ndc)
  %lo = zext i1 %has_camera to i32
  %hi = select i1 %has_ndc, i32 2, i32 0
  %mask = or i32 %lo, %hi
  ret i32 %mask
fail:
  ret i32 -1
}

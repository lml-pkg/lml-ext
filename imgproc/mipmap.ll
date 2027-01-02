; lml-ext/imgproc (mipmap.ll) -- Cross-platform zero-CRT MIPMap pyramid
; (Float32 Linear & Compact U8 Linear/sRGB), Bilinear/Point/Trilinear/EWA
; anisotropic texture filtering.
;
; Compact U8 MIPMap optimization:
;   When the source LmlImage is 8-bit (format == 0), all pyramid levels are
;   stored compactly as U8 preserving the source encoding (enc == 0 Linear or
;   enc == 1 sRGB — 4x less RAM and 4x better L3 cache residency than Float32):
;     - U8 Linear (fmt == 0, enc == 0, e.g. normal/roughness maps): sampled via
;       linear uitofp interpolation scaled once by 1.0/255.0; downsampled via
;       exact linear 2x2 box average (a + b + c + d + 2) >> 2.
;     - U8 sRGB (fmt == 0, enc == 1): downsampled in linear space via the
;       256-entry sRGB->linear LUT and re-encoded via a 4096-entry L1-resident
;       linear->sRGB U8 LUT (0/256 roundtrip mismatches, < 0.0045 max linear
;       error; alpha stays linear for 4-channel RGBA).
;   Float32/Half16 inputs use Float32 Linear pyramid levels for full HDR range.
;
; All filter modes use the full power-of-two pyramid.

%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }
; 0: width, 1: height, 2: nchannels, 3: format (0=U8,1=Half,2=Float),
; 4: encoding (0=Linear,1=sRGB), 5: colorspace, 6: pixels, 7: byte_len

%struct.LmlMIPMap = type { i32, i32, i32, float, ptr }
; 0: n_levels, 1: wrap_mode (0=Black,1=Clamp,2=Repeat,3=Octahedral),
; 2: filter_mode (0=Point,1=Bilinear,2=Trilinear,3=EWA),
; 3: max_aniso, 4: levels (ptr -> [n_levels x %struct.LmlImage])

%struct.MipL0Ctx = type {
  ptr, ptr, ptr,
  i32, i32, i32, i32, i32, i32, i32, i32, i32, i32
}
; 0: src_img, 1: src_pix, 2: dst_pix, 3: sw, 4: sh, 5: pw, 6: ph,
; 7: src_ch, 8: dst_ch, 9: src_fmt, 10: dst_enc, 11: wrap, 12: dst_u8

%struct.MipPyrCtx = type {
  ptr, ptr, i32, i32, i32, i32, i32, i32
}
; 0: prev_pix, 1: cur_pix, 2: prev_w, 3: prev_h, 4: cur_w, 5: cur_h,
; 6: ch, 7: pyr_mode (0=wide sums, 1=U8 Linear, 2=U8 sRGB, 3=sequential FP32)

declare i32 @lml_img_validate(ptr captures(address_is_null)) nounwind memory(argmem: read)

declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare float @lml_fclamp(float, float, float) nounwind memory(none)

declare i32 @lml_img_init(ptr, i32, i32, i32, i32, i32)
declare void @lml_img_free(ptr)
declare float @lml_img_get_channel(ptr, i32, i32, i32, i32) nounwind memory(read)

declare void @lml_imgproc_parallel_for(i64, i64, i64, ptr, ptr)
declare i32 @lml_imgproc_num_threads()

declare float @lml_log2f(float) nounwind memory(none)
declare float @lml_lerpf(float, float, float) nounwind memory(none)
declare float @lml_half_to_f32(i16) nounwind memory(none)

declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1)
declare float @llvm.fmuladd.f32(float, float, float)

; Exact 128-entry Gaussian EWA filter LUT: max(0, exp(-2 * i / 127) - exp(-2))
@g_ewa_lut = private unnamed_addr constant [128 x float] [
  float f0x3F5D5AAB, float f0x3F595AB0, float f0x3F556AB5, float f0x3F518A7A,
  float f0x3F4DB9C0, float f0x3F49F849, float f0x3F4645D7, float f0x3F42A230,
  float f0x3F3F0D16, float f0x3F3B8651, float f0x3F380DA7, float f0x3F34A2E0,
  float f0x3F3145C4, float f0x3F2DF61C, float f0x3F2AB3B2, float f0x3F277E53,
  float f0x3F2455C8, float f0x3F2139E0, float f0x3F1E2A67, float f0x3F1B272C,
  float f0x3F182FFE, float f0x3F1544AD, float f0x3F126509, float f0x3F0F90E3,
  float f0x3F0CC80E, float f0x3F0A0A5C, float f0x3F0757A1, float f0x3F04AFB1,
  float f0x3F021260, float f0x3EFEFF09, float f0x3EF9EDE9, float f0x3EF4F10E,
  float f0x3EF00826, float f0x3EEB32E1, float f0x3EE670F1, float f0x3EE1C209,
  float f0x3EDD25DC, float f0x3ED89C20, float f0x3ED4248B, float f0x3ECFBED4,
  float f0x3ECB6AB4, float f0x3EC727E4, float f0x3EC2F620, float f0x3EBED522,
  float f0x3EBAC4A8, float f0x3EB6C470, float f0x3EB2D439, float f0x3EAEF3C3,
  float f0x3EAB22CE, float f0x3EA7611E, float f0x3EA3AE73, float f0x3EA00A94,
  float f0x3E9C7544, float f0x3E98EE49, float f0x3E957569, float f0x3E920A6E,
  float f0x3E8EAD1E, float f0x3E8B5D43, float f0x3E881AA8, float f0x3E84E517,
  float f0x3E81BC5C, float f0x3E7D4088, float f0x3E772139, float f0x3E711A67,
  float f0x3E6B2BB0, float f0x3E6554B4, float f0x3E5F9513, float f0x3E59EC71,
  float f0x3E545A72, float f0x3E4EDEBA, float f0x3E4978F1, float f0x3E4428BF,
  float f0x3E3EEDCE, float f0x3E39C7C8, float f0x3E34B65B, float f0x3E2FB933,
  float f0x3E2ACFFF, float f0x3E25FA70, float f0x3E213838, float f0x3E1C8908,
  float f0x3E17EC94, float f0x3E136293, float f0x3E0EEAB9, float f0x3E0A84BF,
  float f0x3E06305C, float f0x3E01ED4B, float f0x3DFB768D, float f0x3DF33413,
  float f0x3DEB12A3, float f0x3DE311B9, float f0x3DDB30D2, float f0x3DD36F6E,
  float f0x3DCBCD10, float f0x3DC4493B, float f0x3DBCE376, float f0x3DB59B47,
  float f0x3DAE7039, float f0x3DA761D7, float f0x3DA06FAE, float f0x3D99994E,
  float f0x3D92DE47, float f0x3D8C3E2C, float f0x3D85B892, float f0x3D7E9A1B,
  float f0x3D71F66E, float f0x3D65854F, float f0x3D5945F5, float f0x3D4D3798,
  float f0x3D415975, float f0x3D35AAC9, float f0x3D2A2AD8, float f0x3D1ED8E7,
  float f0x3D13B43D, float f0x3D08BC25, float f0x3CFBDFDC, float f0x3CE69DCE,
  float f0x3CD1B0C8, float f0x3CBD1776, float f0x3CA8D089, float f0x3C94DAB7,
  float f0x3C8134BC, float f0x3C5BBAB1, float f0x3C35A6A4, float f0x3C102AE7,
  float f0x3BD68A2E, float f0x3B8DE5BD, float f0x3B0CC7B7, float 0.0
], align 16

; Keep bit-identical to the decode table in img/img.ll.
@g_srgb_u8_lut = private unnamed_addr constant [256 x float] [
  float 0.0, float f0x399F22B4, float f0x3A1F22B4, float f0x3A6EB40E,
  float f0x3A9F22B4, float f0x3AC6EB61, float f0x3AEEB40E, float f0x3B0B3E5D,
  float f0x3B1F22B4, float f0x3B33070B, float f0x3B46EB61, float f0x3B5B518A,
  float f0x3B70F18A, float f0x3B83E1C3, float f0x3B8FE613, float f0x3B9C87FB,
  float f0x3BA9C9B5, float f0x3BB7AD6D, float f0x3BC63547, float f0x3BD5635D,
  float f0x3BE539BD, float f0x3BF5BA6B, float f0x3C0373B5, float f0x3C0C6152,
  float f0x3C15A703, float f0x3C1F45BC, float f0x3C293E68, float f0x3C3391F4,
  float f0x3C3E4146, float f0x3C494D40, float f0x3C54B6C7, float f0x3C607EB1,
  float f0x3C6CA5DC, float f0x3C792D1F, float f0x3C830AA7, float f0x3C89AF9D,
  float f0x3C9085D9, float f0x3C978DC5, float f0x3C9EC7C0, float f0x3CA63431,
  float f0x3CADD37B, float f0x3CB5A5FF, float f0x3CBDAC1E, float f0x3CC5E637,
  float f0x3CCE54AB, float f0x3CD6F7D3, float f0x3CDFD00E, float f0x3CE8DDB7,
  float f0x3CF22129, float f0x3CFB9ABF, float f0x3D02A568, float f0x3D0798DB,
  float f0x3D0CA7E4, float f0x3D11D2AE, float f0x3D171963, float f0x3D1C7C2E,
  float f0x3D21FB39, float f0x3D2796AF, float f0x3D2D4EB8, float f0x3D33237D,
  float f0x3D39152B, float f0x3D3F23E3, float f0x3D454FD1, float f0x3D4B991C,
  float f0x3D51FFEB, float f0x3D588466, float f0x3D5F26B4, float f0x3D65E6FB,
  float f0x3D6CC561, float f0x3D73C20C, float f0x3D7ADD21, float f0x3D810B64,
  float f0x3D84B791, float f0x3D88732E, float f0x3D8C3E48, float f0x3D9018F4,
  float f0x3D940343, float f0x3D97FD48, float f0x3D9C0714, float f0x3DA020B9,
  float f0x3DA44A49, float f0x3DA883D5, float f0x3DACCD6E, float f0x3DB12726,
  float f0x3DB5910D, float f0x3DBA0B36, float f0x3DBE95B0, float f0x3DC3308D,
  float f0x3DC7DBE0, float f0x3DCC97B4, float f0x3DD1641C, float f0x3DD6412A,
  float f0x3DDB2EED, float f0x3DE02D75, float f0x3DE53CD3, float f0x3DEA5D16,
  float f0x3DEF8E4F, float f0x3DF4D08E, float f0x3DFA23E2, float f0x3DFF885B,
  float f0x3E027F04, float f0x3E05427D, float f0x3E080EA0, float f0x3E0AE375,
  float f0x3E0DC104, float f0x3E10A752, float f0x3E139669, float f0x3E168E50,
  float f0x3E198F0E, float f0x3E1C98AB, float f0x3E1FAB2F, float f0x3E22C6A0,
  float f0x3E25EB06, float f0x3E291868, float f0x3E2C4ECE, float f0x3E2F8E40,
  float f0x3E32D6C3, float f0x3E36285F, float f0x3E39831C, float f0x3E3CE701,
  float f0x3E405416, float f0x3E43CA5F, float f0x3E4749E4, float f0x3E4AD2AE,
  float f0x3E4E64C2, float f0x3E520027, float f0x3E55A4E6, float f0x3E595303,
  float f0x3E5D0A8B, float f0x3E60CB7C, float f0x3E6495E0, float f0x3E6869BF,
  float f0x3E6C4720, float f0x3E702E08, float f0x3E741E7F, float f0x3E78188C,
  float f0x3E7C1C34, float f0x3E8014BF, float f0x3E822039, float f0x3E84308B,
  float f0x3E8645B8, float f0x3E885FC3, float f0x3E8A7EB0, float f0x3E8CA281,
  float f0x3E8ECB3A, float f0x3E90F8E1, float f0x3E932B74, float f0x3E9562F8,
  float f0x3E979F71, float f0x3E99E0E2, float f0x3E9C274E, float f0x3E9E72B7,
  float f0x3EA0C322, float f0x3EA31892, float f0x3EA57308, float f0x3EA7D289,
  float f0x3EAA3718, float f0x3EACA0B7, float f0x3EAF0F69, float f0x3EB18333,
  float f0x3EB3FC16, float f0x3EB67A15, float f0x3EB8FD34, float f0x3EBB8576,
  float f0x3EBE12DE, float f0x3EC0A56E, float f0x3EC33D2A, float f0x3EC5DA14,
  float f0x3EC87C30, float f0x3ECB2380, float f0x3ECDD008, float f0x3ED081CA,
  float f0x3ED338C9, float f0x3ED5F508, float f0x3ED8B68A, float f0x3EDB7D51,
  float f0x3EDE4965, float f0x3EE11AC1, float f0x3EE3F16B, float f0x3EE6CD67,
  float f0x3EE9AEB6, float f0x3EEC955D, float f0x3EEF815D, float f0x3EF272BA,
  float f0x3EF56976, float f0x3EF86594, float f0x3EFB6717, float f0x3EFE6E02,
  float f0x3F00BD2B, float f0x3F02460C, float f0x3F03D1A5, float f0x3F055FF8,
  float f0x3F06F105, float f0x3F0884CE, float f0x3F0A1B54, float f0x3F0BB499,
  float f0x3F0D509F, float f0x3F0EEF65, float f0x3F1090EF, float f0x3F12353D,
  float f0x3F13DC50, float f0x3F15862A, float f0x3F1732CC, float f0x3F18E237,
  float f0x3F1A946D, float f0x3F1C4970, float f0x3F1E013F, float f0x3F1FBBDE,
  float f0x3F21794E, float f0x3F23398E, float f0x3F24FCA0, float f0x3F26C286,
  float f0x3F288B41, float f0x3F2A56D3, float f0x3F2C253D, float f0x3F2DF680,
  float f0x3F2FCA9C, float f0x3F31A195, float f0x3F337B6A, float f0x3F35581E,
  float f0x3F3737B1, float f0x3F391A24, float f0x3F3AFF7A, float f0x3F3CE7B3,
  float f0x3F3ED2D0, float f0x3F40C0D2, float f0x3F42B1BC, float f0x3F44A58E,
  float f0x3F469C49, float f0x3F4895EF, float f0x3F4A9280, float f0x3F4C91FF,
  float f0x3F4E946C, float f0x3F5099C8, float f0x3F52A216, float f0x3F54AD55,
  float f0x3F56BB87, float f0x3F58CCAE, float f0x3F5AE0CB, float f0x3F5CF7DE,
  float f0x3F5F11EC, float f0x3F612EF0, float f0x3F634EEF, float f0x3F6571E9,
  float f0x3F6797E1, float f0x3F69C0D6, float f0x3F6BECCB, float f0x3F6E1BBF,
  float f0x3F704DB6, float f0x3F7282AF, float f0x3F74BAAC, float f0x3F76F5AE,
  float f0x3F7933B6, float f0x3F7B74C6, float f0x3F7DB8DE, float 1.0
], align 16

; Exact 4096-entry linear [0, 1] -> U8 sRGB LUT (0/256 roundtrip mismatches, L1-hot 4 KiB)
@g_linear_to_srgb_u8 = internal unnamed_addr constant [4096 x i8] [
  i8 0, i8 1, i8 2, i8 2, i8 3, i8 4, i8 5, i8 6, i8 6, i8 7, i8 8, i8 9, i8 10, i8 10, i8 11, i8 12,
  i8 13, i8 13, i8 14, i8 15, i8 15, i8 16, i8 16, i8 17, i8 18, i8 18, i8 19, i8 19, i8 20, i8 20, i8 21, i8 21,
  i8 22, i8 22, i8 23, i8 23, i8 23, i8 24, i8 24, i8 25, i8 25, i8 25, i8 26, i8 26, i8 27, i8 27, i8 27, i8 28,
  i8 28, i8 29, i8 29, i8 29, i8 30, i8 30, i8 30, i8 31, i8 31, i8 31, i8 32, i8 32, i8 32, i8 33, i8 33, i8 33,
  i8 34, i8 34, i8 34, i8 34, i8 35, i8 35, i8 35, i8 36, i8 36, i8 36, i8 37, i8 37, i8 37, i8 37, i8 38, i8 38,
  i8 38, i8 38, i8 39, i8 39, i8 39, i8 40, i8 40, i8 40, i8 40, i8 41, i8 41, i8 41, i8 41, i8 42, i8 42, i8 42,
  i8 42, i8 43, i8 43, i8 43, i8 43, i8 43, i8 44, i8 44, i8 44, i8 44, i8 45, i8 45, i8 45, i8 45, i8 46, i8 46,
  i8 46, i8 46, i8 46, i8 47, i8 47, i8 47, i8 47, i8 48, i8 48, i8 48, i8 48, i8 48, i8 49, i8 49, i8 49, i8 49,
  i8 49, i8 50, i8 50, i8 50, i8 50, i8 50, i8 51, i8 51, i8 51, i8 51, i8 51, i8 52, i8 52, i8 52, i8 52, i8 52,
  i8 53, i8 53, i8 53, i8 53, i8 53, i8 54, i8 54, i8 54, i8 54, i8 54, i8 55, i8 55, i8 55, i8 55, i8 55, i8 55,
  i8 56, i8 56, i8 56, i8 56, i8 56, i8 57, i8 57, i8 57, i8 57, i8 57, i8 57, i8 58, i8 58, i8 58, i8 58, i8 58,
  i8 58, i8 59, i8 59, i8 59, i8 59, i8 59, i8 59, i8 60, i8 60, i8 60, i8 60, i8 60, i8 60, i8 61, i8 61, i8 61,
  i8 61, i8 61, i8 61, i8 62, i8 62, i8 62, i8 62, i8 62, i8 62, i8 63, i8 63, i8 63, i8 63, i8 63, i8 63, i8 64,
  i8 64, i8 64, i8 64, i8 64, i8 64, i8 64, i8 65, i8 65, i8 65, i8 65, i8 65, i8 65, i8 66, i8 66, i8 66, i8 66,
  i8 66, i8 66, i8 66, i8 67, i8 67, i8 67, i8 67, i8 67, i8 67, i8 67, i8 68, i8 68, i8 68, i8 68, i8 68, i8 68,
  i8 68, i8 69, i8 69, i8 69, i8 69, i8 69, i8 69, i8 69, i8 70, i8 70, i8 70, i8 70, i8 70, i8 70, i8 70, i8 71,
  i8 71, i8 71, i8 71, i8 71, i8 71, i8 71, i8 72, i8 72, i8 72, i8 72, i8 72, i8 72, i8 72, i8 72, i8 73, i8 73,
  i8 73, i8 73, i8 73, i8 73, i8 73, i8 74, i8 74, i8 74, i8 74, i8 74, i8 74, i8 74, i8 74, i8 75, i8 75, i8 75,
  i8 75, i8 75, i8 75, i8 75, i8 75, i8 76, i8 76, i8 76, i8 76, i8 76, i8 76, i8 76, i8 77, i8 77, i8 77, i8 77,
  i8 77, i8 77, i8 77, i8 77, i8 78, i8 78, i8 78, i8 78, i8 78, i8 78, i8 78, i8 78, i8 78, i8 79, i8 79, i8 79,
  i8 79, i8 79, i8 79, i8 79, i8 79, i8 80, i8 80, i8 80, i8 80, i8 80, i8 80, i8 80, i8 80, i8 81, i8 81, i8 81,
  i8 81, i8 81, i8 81, i8 81, i8 81, i8 81, i8 82, i8 82, i8 82, i8 82, i8 82, i8 82, i8 82, i8 82, i8 83, i8 83,
  i8 83, i8 83, i8 83, i8 83, i8 83, i8 83, i8 83, i8 84, i8 84, i8 84, i8 84, i8 84, i8 84, i8 84, i8 84, i8 84,
  i8 85, i8 85, i8 85, i8 85, i8 85, i8 85, i8 85, i8 85, i8 85, i8 86, i8 86, i8 86, i8 86, i8 86, i8 86, i8 86,
  i8 86, i8 86, i8 87, i8 87, i8 87, i8 87, i8 87, i8 87, i8 87, i8 87, i8 87, i8 88, i8 88, i8 88, i8 88, i8 88,
  i8 88, i8 88, i8 88, i8 88, i8 88, i8 89, i8 89, i8 89, i8 89, i8 89, i8 89, i8 89, i8 89, i8 89, i8 90, i8 90,
  i8 90, i8 90, i8 90, i8 90, i8 90, i8 90, i8 90, i8 90, i8 91, i8 91, i8 91, i8 91, i8 91, i8 91, i8 91, i8 91,
  i8 91, i8 91, i8 92, i8 92, i8 92, i8 92, i8 92, i8 92, i8 92, i8 92, i8 92, i8 92, i8 93, i8 93, i8 93, i8 93,
  i8 93, i8 93, i8 93, i8 93, i8 93, i8 93, i8 94, i8 94, i8 94, i8 94, i8 94, i8 94, i8 94, i8 94, i8 94, i8 94,
  i8 95, i8 95, i8 95, i8 95, i8 95, i8 95, i8 95, i8 95, i8 95, i8 95, i8 96, i8 96, i8 96, i8 96, i8 96, i8 96,
  i8 96, i8 96, i8 96, i8 96, i8 96, i8 97, i8 97, i8 97, i8 97, i8 97, i8 97, i8 97, i8 97, i8 97, i8 97, i8 98,
  i8 98, i8 98, i8 98, i8 98, i8 98, i8 98, i8 98, i8 98, i8 98, i8 98, i8 99, i8 99, i8 99, i8 99, i8 99, i8 99,
  i8 99, i8 99, i8 99, i8 99, i8 99, i8 100, i8 100, i8 100, i8 100, i8 100, i8 100, i8 100, i8 100, i8 100, i8 100, i8 100,
  i8 101, i8 101, i8 101, i8 101, i8 101, i8 101, i8 101, i8 101, i8 101, i8 101, i8 101, i8 102, i8 102, i8 102, i8 102, i8 102,
  i8 102, i8 102, i8 102, i8 102, i8 102, i8 102, i8 103, i8 103, i8 103, i8 103, i8 103, i8 103, i8 103, i8 103, i8 103, i8 103,
  i8 103, i8 103, i8 104, i8 104, i8 104, i8 104, i8 104, i8 104, i8 104, i8 104, i8 104, i8 104, i8 104, i8 105, i8 105, i8 105,
  i8 105, i8 105, i8 105, i8 105, i8 105, i8 105, i8 105, i8 105, i8 105, i8 106, i8 106, i8 106, i8 106, i8 106, i8 106, i8 106,
  i8 106, i8 106, i8 106, i8 106, i8 106, i8 107, i8 107, i8 107, i8 107, i8 107, i8 107, i8 107, i8 107, i8 107, i8 107, i8 107,
  i8 107, i8 108, i8 108, i8 108, i8 108, i8 108, i8 108, i8 108, i8 108, i8 108, i8 108, i8 108, i8 108, i8 109, i8 109, i8 109,
  i8 109, i8 109, i8 109, i8 109, i8 109, i8 109, i8 109, i8 109, i8 109, i8 110, i8 110, i8 110, i8 110, i8 110, i8 110, i8 110,
  i8 110, i8 110, i8 110, i8 110, i8 110, i8 111, i8 111, i8 111, i8 111, i8 111, i8 111, i8 111, i8 111, i8 111, i8 111, i8 111,
  i8 111, i8 111, i8 112, i8 112, i8 112, i8 112, i8 112, i8 112, i8 112, i8 112, i8 112, i8 112, i8 112, i8 112, i8 113, i8 113,
  i8 113, i8 113, i8 113, i8 113, i8 113, i8 113, i8 113, i8 113, i8 113, i8 113, i8 113, i8 114, i8 114, i8 114, i8 114, i8 114,
  i8 114, i8 114, i8 114, i8 114, i8 114, i8 114, i8 114, i8 114, i8 115, i8 115, i8 115, i8 115, i8 115, i8 115, i8 115, i8 115,
  i8 115, i8 115, i8 115, i8 115, i8 115, i8 116, i8 116, i8 116, i8 116, i8 116, i8 116, i8 116, i8 116, i8 116, i8 116, i8 116,
  i8 116, i8 116, i8 117, i8 117, i8 117, i8 117, i8 117, i8 117, i8 117, i8 117, i8 117, i8 117, i8 117, i8 117, i8 117, i8 117,
  i8 118, i8 118, i8 118, i8 118, i8 118, i8 118, i8 118, i8 118, i8 118, i8 118, i8 118, i8 118, i8 118, i8 119, i8 119, i8 119,
  i8 119, i8 119, i8 119, i8 119, i8 119, i8 119, i8 119, i8 119, i8 119, i8 119, i8 119, i8 120, i8 120, i8 120, i8 120, i8 120,
  i8 120, i8 120, i8 120, i8 120, i8 120, i8 120, i8 120, i8 120, i8 120, i8 121, i8 121, i8 121, i8 121, i8 121, i8 121, i8 121,
  i8 121, i8 121, i8 121, i8 121, i8 121, i8 121, i8 122, i8 122, i8 122, i8 122, i8 122, i8 122, i8 122, i8 122, i8 122, i8 122,
  i8 122, i8 122, i8 122, i8 122, i8 122, i8 123, i8 123, i8 123, i8 123, i8 123, i8 123, i8 123, i8 123, i8 123, i8 123, i8 123,
  i8 123, i8 123, i8 123, i8 124, i8 124, i8 124, i8 124, i8 124, i8 124, i8 124, i8 124, i8 124, i8 124, i8 124, i8 124, i8 124,
  i8 124, i8 125, i8 125, i8 125, i8 125, i8 125, i8 125, i8 125, i8 125, i8 125, i8 125, i8 125, i8 125, i8 125, i8 125, i8 125,
  i8 126, i8 126, i8 126, i8 126, i8 126, i8 126, i8 126, i8 126, i8 126, i8 126, i8 126, i8 126, i8 126, i8 126, i8 127, i8 127,
  i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 127, i8 128, i8 128, i8 128,
  i8 128, i8 128, i8 128, i8 128, i8 128, i8 128, i8 128, i8 128, i8 128, i8 128, i8 128, i8 128, i8 129, i8 129, i8 129, i8 129,
  i8 129, i8 129, i8 129, i8 129, i8 129, i8 129, i8 129, i8 129, i8 129, i8 129, i8 129, i8 130, i8 130, i8 130, i8 130, i8 130,
  i8 130, i8 130, i8 130, i8 130, i8 130, i8 130, i8 130, i8 130, i8 130, i8 130, i8 131, i8 131, i8 131, i8 131, i8 131, i8 131,
  i8 131, i8 131, i8 131, i8 131, i8 131, i8 131, i8 131, i8 131, i8 131, i8 131, i8 132, i8 132, i8 132, i8 132, i8 132, i8 132,
  i8 132, i8 132, i8 132, i8 132, i8 132, i8 132, i8 132, i8 132, i8 132, i8 133, i8 133, i8 133, i8 133, i8 133, i8 133, i8 133,
  i8 133, i8 133, i8 133, i8 133, i8 133, i8 133, i8 133, i8 133, i8 133, i8 134, i8 134, i8 134, i8 134, i8 134, i8 134, i8 134,
  i8 134, i8 134, i8 134, i8 134, i8 134, i8 134, i8 134, i8 134, i8 134, i8 135, i8 135, i8 135, i8 135, i8 135, i8 135, i8 135,
  i8 135, i8 135, i8 135, i8 135, i8 135, i8 135, i8 135, i8 135, i8 135, i8 136, i8 136, i8 136, i8 136, i8 136, i8 136, i8 136,
  i8 136, i8 136, i8 136, i8 136, i8 136, i8 136, i8 136, i8 136, i8 136, i8 137, i8 137, i8 137, i8 137, i8 137, i8 137, i8 137,
  i8 137, i8 137, i8 137, i8 137, i8 137, i8 137, i8 137, i8 137, i8 137, i8 138, i8 138, i8 138, i8 138, i8 138, i8 138, i8 138,
  i8 138, i8 138, i8 138, i8 138, i8 138, i8 138, i8 138, i8 138, i8 138, i8 139, i8 139, i8 139, i8 139, i8 139, i8 139, i8 139,
  i8 139, i8 139, i8 139, i8 139, i8 139, i8 139, i8 139, i8 139, i8 139, i8 139, i8 140, i8 140, i8 140, i8 140, i8 140, i8 140,
  i8 140, i8 140, i8 140, i8 140, i8 140, i8 140, i8 140, i8 140, i8 140, i8 140, i8 140, i8 141, i8 141, i8 141, i8 141, i8 141,
  i8 141, i8 141, i8 141, i8 141, i8 141, i8 141, i8 141, i8 141, i8 141, i8 141, i8 141, i8 141, i8 142, i8 142, i8 142, i8 142,
  i8 142, i8 142, i8 142, i8 142, i8 142, i8 142, i8 142, i8 142, i8 142, i8 142, i8 142, i8 142, i8 142, i8 143, i8 143, i8 143,
  i8 143, i8 143, i8 143, i8 143, i8 143, i8 143, i8 143, i8 143, i8 143, i8 143, i8 143, i8 143, i8 143, i8 143, i8 144, i8 144,
  i8 144, i8 144, i8 144, i8 144, i8 144, i8 144, i8 144, i8 144, i8 144, i8 144, i8 144, i8 144, i8 144, i8 144, i8 144, i8 145,
  i8 145, i8 145, i8 145, i8 145, i8 145, i8 145, i8 145, i8 145, i8 145, i8 145, i8 145, i8 145, i8 145, i8 145, i8 145, i8 145,
  i8 145, i8 146, i8 146, i8 146, i8 146, i8 146, i8 146, i8 146, i8 146, i8 146, i8 146, i8 146, i8 146, i8 146, i8 146, i8 146,
  i8 146, i8 146, i8 147, i8 147, i8 147, i8 147, i8 147, i8 147, i8 147, i8 147, i8 147, i8 147, i8 147, i8 147, i8 147, i8 147,
  i8 147, i8 147, i8 147, i8 147, i8 148, i8 148, i8 148, i8 148, i8 148, i8 148, i8 148, i8 148, i8 148, i8 148, i8 148, i8 148,
  i8 148, i8 148, i8 148, i8 148, i8 148, i8 148, i8 149, i8 149, i8 149, i8 149, i8 149, i8 149, i8 149, i8 149, i8 149, i8 149,
  i8 149, i8 149, i8 149, i8 149, i8 149, i8 149, i8 149, i8 149, i8 150, i8 150, i8 150, i8 150, i8 150, i8 150, i8 150, i8 150,
  i8 150, i8 150, i8 150, i8 150, i8 150, i8 150, i8 150, i8 150, i8 150, i8 150, i8 150, i8 151, i8 151, i8 151, i8 151, i8 151,
  i8 151, i8 151, i8 151, i8 151, i8 151, i8 151, i8 151, i8 151, i8 151, i8 151, i8 151, i8 151, i8 151, i8 152, i8 152, i8 152,
  i8 152, i8 152, i8 152, i8 152, i8 152, i8 152, i8 152, i8 152, i8 152, i8 152, i8 152, i8 152, i8 152, i8 152, i8 152, i8 152,
  i8 153, i8 153, i8 153, i8 153, i8 153, i8 153, i8 153, i8 153, i8 153, i8 153, i8 153, i8 153, i8 153, i8 153, i8 153, i8 153,
  i8 153, i8 153, i8 154, i8 154, i8 154, i8 154, i8 154, i8 154, i8 154, i8 154, i8 154, i8 154, i8 154, i8 154, i8 154, i8 154,
  i8 154, i8 154, i8 154, i8 154, i8 154, i8 155, i8 155, i8 155, i8 155, i8 155, i8 155, i8 155, i8 155, i8 155, i8 155, i8 155,
  i8 155, i8 155, i8 155, i8 155, i8 155, i8 155, i8 155, i8 155, i8 156, i8 156, i8 156, i8 156, i8 156, i8 156, i8 156, i8 156,
  i8 156, i8 156, i8 156, i8 156, i8 156, i8 156, i8 156, i8 156, i8 156, i8 156, i8 156, i8 156, i8 157, i8 157, i8 157, i8 157,
  i8 157, i8 157, i8 157, i8 157, i8 157, i8 157, i8 157, i8 157, i8 157, i8 157, i8 157, i8 157, i8 157, i8 157, i8 157, i8 158,
  i8 158, i8 158, i8 158, i8 158, i8 158, i8 158, i8 158, i8 158, i8 158, i8 158, i8 158, i8 158, i8 158, i8 158, i8 158, i8 158,
  i8 158, i8 158, i8 159, i8 159, i8 159, i8 159, i8 159, i8 159, i8 159, i8 159, i8 159, i8 159, i8 159, i8 159, i8 159, i8 159,
  i8 159, i8 159, i8 159, i8 159, i8 159, i8 159, i8 160, i8 160, i8 160, i8 160, i8 160, i8 160, i8 160, i8 160, i8 160, i8 160,
  i8 160, i8 160, i8 160, i8 160, i8 160, i8 160, i8 160, i8 160, i8 160, i8 160, i8 161, i8 161, i8 161, i8 161, i8 161, i8 161,
  i8 161, i8 161, i8 161, i8 161, i8 161, i8 161, i8 161, i8 161, i8 161, i8 161, i8 161, i8 161, i8 161, i8 161, i8 162, i8 162,
  i8 162, i8 162, i8 162, i8 162, i8 162, i8 162, i8 162, i8 162, i8 162, i8 162, i8 162, i8 162, i8 162, i8 162, i8 162, i8 162,
  i8 162, i8 162, i8 163, i8 163, i8 163, i8 163, i8 163, i8 163, i8 163, i8 163, i8 163, i8 163, i8 163, i8 163, i8 163, i8 163,
  i8 163, i8 163, i8 163, i8 163, i8 163, i8 163, i8 164, i8 164, i8 164, i8 164, i8 164, i8 164, i8 164, i8 164, i8 164, i8 164,
  i8 164, i8 164, i8 164, i8 164, i8 164, i8 164, i8 164, i8 164, i8 164, i8 164, i8 164, i8 165, i8 165, i8 165, i8 165, i8 165,
  i8 165, i8 165, i8 165, i8 165, i8 165, i8 165, i8 165, i8 165, i8 165, i8 165, i8 165, i8 165, i8 165, i8 165, i8 165, i8 165,
  i8 166, i8 166, i8 166, i8 166, i8 166, i8 166, i8 166, i8 166, i8 166, i8 166, i8 166, i8 166, i8 166, i8 166, i8 166, i8 166,
  i8 166, i8 166, i8 166, i8 166, i8 167, i8 167, i8 167, i8 167, i8 167, i8 167, i8 167, i8 167, i8 167, i8 167, i8 167, i8 167,
  i8 167, i8 167, i8 167, i8 167, i8 167, i8 167, i8 167, i8 167, i8 167, i8 168, i8 168, i8 168, i8 168, i8 168, i8 168, i8 168,
  i8 168, i8 168, i8 168, i8 168, i8 168, i8 168, i8 168, i8 168, i8 168, i8 168, i8 168, i8 168, i8 168, i8 168, i8 168, i8 169,
  i8 169, i8 169, i8 169, i8 169, i8 169, i8 169, i8 169, i8 169, i8 169, i8 169, i8 169, i8 169, i8 169, i8 169, i8 169, i8 169,
  i8 169, i8 169, i8 169, i8 169, i8 170, i8 170, i8 170, i8 170, i8 170, i8 170, i8 170, i8 170, i8 170, i8 170, i8 170, i8 170,
  i8 170, i8 170, i8 170, i8 170, i8 170, i8 170, i8 170, i8 170, i8 170, i8 171, i8 171, i8 171, i8 171, i8 171, i8 171, i8 171,
  i8 171, i8 171, i8 171, i8 171, i8 171, i8 171, i8 171, i8 171, i8 171, i8 171, i8 171, i8 171, i8 171, i8 171, i8 171, i8 172,
  i8 172, i8 172, i8 172, i8 172, i8 172, i8 172, i8 172, i8 172, i8 172, i8 172, i8 172, i8 172, i8 172, i8 172, i8 172, i8 172,
  i8 172, i8 172, i8 172, i8 172, i8 172, i8 173, i8 173, i8 173, i8 173, i8 173, i8 173, i8 173, i8 173, i8 173, i8 173, i8 173,
  i8 173, i8 173, i8 173, i8 173, i8 173, i8 173, i8 173, i8 173, i8 173, i8 173, i8 173, i8 174, i8 174, i8 174, i8 174, i8 174,
  i8 174, i8 174, i8 174, i8 174, i8 174, i8 174, i8 174, i8 174, i8 174, i8 174, i8 174, i8 174, i8 174, i8 174, i8 174, i8 174,
  i8 174, i8 175, i8 175, i8 175, i8 175, i8 175, i8 175, i8 175, i8 175, i8 175, i8 175, i8 175, i8 175, i8 175, i8 175, i8 175,
  i8 175, i8 175, i8 175, i8 175, i8 175, i8 175, i8 175, i8 176, i8 176, i8 176, i8 176, i8 176, i8 176, i8 176, i8 176, i8 176,
  i8 176, i8 176, i8 176, i8 176, i8 176, i8 176, i8 176, i8 176, i8 176, i8 176, i8 176, i8 176, i8 176, i8 176, i8 177, i8 177,
  i8 177, i8 177, i8 177, i8 177, i8 177, i8 177, i8 177, i8 177, i8 177, i8 177, i8 177, i8 177, i8 177, i8 177, i8 177, i8 177,
  i8 177, i8 177, i8 177, i8 177, i8 178, i8 178, i8 178, i8 178, i8 178, i8 178, i8 178, i8 178, i8 178, i8 178, i8 178, i8 178,
  i8 178, i8 178, i8 178, i8 178, i8 178, i8 178, i8 178, i8 178, i8 178, i8 178, i8 178, i8 179, i8 179, i8 179, i8 179, i8 179,
  i8 179, i8 179, i8 179, i8 179, i8 179, i8 179, i8 179, i8 179, i8 179, i8 179, i8 179, i8 179, i8 179, i8 179, i8 179, i8 179,
  i8 179, i8 179, i8 180, i8 180, i8 180, i8 180, i8 180, i8 180, i8 180, i8 180, i8 180, i8 180, i8 180, i8 180, i8 180, i8 180,
  i8 180, i8 180, i8 180, i8 180, i8 180, i8 180, i8 180, i8 180, i8 180, i8 181, i8 181, i8 181, i8 181, i8 181, i8 181, i8 181,
  i8 181, i8 181, i8 181, i8 181, i8 181, i8 181, i8 181, i8 181, i8 181, i8 181, i8 181, i8 181, i8 181, i8 181, i8 181, i8 181,
  i8 182, i8 182, i8 182, i8 182, i8 182, i8 182, i8 182, i8 182, i8 182, i8 182, i8 182, i8 182, i8 182, i8 182, i8 182, i8 182,
  i8 182, i8 182, i8 182, i8 182, i8 182, i8 182, i8 182, i8 182, i8 183, i8 183, i8 183, i8 183, i8 183, i8 183, i8 183, i8 183,
  i8 183, i8 183, i8 183, i8 183, i8 183, i8 183, i8 183, i8 183, i8 183, i8 183, i8 183, i8 183, i8 183, i8 183, i8 183, i8 184,
  i8 184, i8 184, i8 184, i8 184, i8 184, i8 184, i8 184, i8 184, i8 184, i8 184, i8 184, i8 184, i8 184, i8 184, i8 184, i8 184,
  i8 184, i8 184, i8 184, i8 184, i8 184, i8 184, i8 184, i8 185, i8 185, i8 185, i8 185, i8 185, i8 185, i8 185, i8 185, i8 185,
  i8 185, i8 185, i8 185, i8 185, i8 185, i8 185, i8 185, i8 185, i8 185, i8 185, i8 185, i8 185, i8 185, i8 185, i8 185, i8 186,
  i8 186, i8 186, i8 186, i8 186, i8 186, i8 186, i8 186, i8 186, i8 186, i8 186, i8 186, i8 186, i8 186, i8 186, i8 186, i8 186,
  i8 186, i8 186, i8 186, i8 186, i8 186, i8 186, i8 186, i8 187, i8 187, i8 187, i8 187, i8 187, i8 187, i8 187, i8 187, i8 187,
  i8 187, i8 187, i8 187, i8 187, i8 187, i8 187, i8 187, i8 187, i8 187, i8 187, i8 187, i8 187, i8 187, i8 187, i8 187, i8 187,
  i8 188, i8 188, i8 188, i8 188, i8 188, i8 188, i8 188, i8 188, i8 188, i8 188, i8 188, i8 188, i8 188, i8 188, i8 188, i8 188,
  i8 188, i8 188, i8 188, i8 188, i8 188, i8 188, i8 188, i8 188, i8 189, i8 189, i8 189, i8 189, i8 189, i8 189, i8 189, i8 189,
  i8 189, i8 189, i8 189, i8 189, i8 189, i8 189, i8 189, i8 189, i8 189, i8 189, i8 189, i8 189, i8 189, i8 189, i8 189, i8 189,
  i8 189, i8 190, i8 190, i8 190, i8 190, i8 190, i8 190, i8 190, i8 190, i8 190, i8 190, i8 190, i8 190, i8 190, i8 190, i8 190,
  i8 190, i8 190, i8 190, i8 190, i8 190, i8 190, i8 190, i8 190, i8 190, i8 190, i8 191, i8 191, i8 191, i8 191, i8 191, i8 191,
  i8 191, i8 191, i8 191, i8 191, i8 191, i8 191, i8 191, i8 191, i8 191, i8 191, i8 191, i8 191, i8 191, i8 191, i8 191, i8 191,
  i8 191, i8 191, i8 192, i8 192, i8 192, i8 192, i8 192, i8 192, i8 192, i8 192, i8 192, i8 192, i8 192, i8 192, i8 192, i8 192,
  i8 192, i8 192, i8 192, i8 192, i8 192, i8 192, i8 192, i8 192, i8 192, i8 192, i8 192, i8 192, i8 193, i8 193, i8 193, i8 193,
  i8 193, i8 193, i8 193, i8 193, i8 193, i8 193, i8 193, i8 193, i8 193, i8 193, i8 193, i8 193, i8 193, i8 193, i8 193, i8 193,
  i8 193, i8 193, i8 193, i8 193, i8 193, i8 194, i8 194, i8 194, i8 194, i8 194, i8 194, i8 194, i8 194, i8 194, i8 194, i8 194,
  i8 194, i8 194, i8 194, i8 194, i8 194, i8 194, i8 194, i8 194, i8 194, i8 194, i8 194, i8 194, i8 194, i8 194, i8 195, i8 195,
  i8 195, i8 195, i8 195, i8 195, i8 195, i8 195, i8 195, i8 195, i8 195, i8 195, i8 195, i8 195, i8 195, i8 195, i8 195, i8 195,
  i8 195, i8 195, i8 195, i8 195, i8 195, i8 195, i8 195, i8 195, i8 196, i8 196, i8 196, i8 196, i8 196, i8 196, i8 196, i8 196,
  i8 196, i8 196, i8 196, i8 196, i8 196, i8 196, i8 196, i8 196, i8 196, i8 196, i8 196, i8 196, i8 196, i8 196, i8 196, i8 196,
  i8 196, i8 196, i8 197, i8 197, i8 197, i8 197, i8 197, i8 197, i8 197, i8 197, i8 197, i8 197, i8 197, i8 197, i8 197, i8 197,
  i8 197, i8 197, i8 197, i8 197, i8 197, i8 197, i8 197, i8 197, i8 197, i8 197, i8 197, i8 197, i8 198, i8 198, i8 198, i8 198,
  i8 198, i8 198, i8 198, i8 198, i8 198, i8 198, i8 198, i8 198, i8 198, i8 198, i8 198, i8 198, i8 198, i8 198, i8 198, i8 198,
  i8 198, i8 198, i8 198, i8 198, i8 198, i8 198, i8 199, i8 199, i8 199, i8 199, i8 199, i8 199, i8 199, i8 199, i8 199, i8 199,
  i8 199, i8 199, i8 199, i8 199, i8 199, i8 199, i8 199, i8 199, i8 199, i8 199, i8 199, i8 199, i8 199, i8 199, i8 199, i8 199,
  i8 200, i8 200, i8 200, i8 200, i8 200, i8 200, i8 200, i8 200, i8 200, i8 200, i8 200, i8 200, i8 200, i8 200, i8 200, i8 200,
  i8 200, i8 200, i8 200, i8 200, i8 200, i8 200, i8 200, i8 200, i8 200, i8 200, i8 200, i8 201, i8 201, i8 201, i8 201, i8 201,
  i8 201, i8 201, i8 201, i8 201, i8 201, i8 201, i8 201, i8 201, i8 201, i8 201, i8 201, i8 201, i8 201, i8 201, i8 201, i8 201,
  i8 201, i8 201, i8 201, i8 201, i8 201, i8 201, i8 202, i8 202, i8 202, i8 202, i8 202, i8 202, i8 202, i8 202, i8 202, i8 202,
  i8 202, i8 202, i8 202, i8 202, i8 202, i8 202, i8 202, i8 202, i8 202, i8 202, i8 202, i8 202, i8 202, i8 202, i8 202, i8 202,
  i8 202, i8 203, i8 203, i8 203, i8 203, i8 203, i8 203, i8 203, i8 203, i8 203, i8 203, i8 203, i8 203, i8 203, i8 203, i8 203,
  i8 203, i8 203, i8 203, i8 203, i8 203, i8 203, i8 203, i8 203, i8 203, i8 203, i8 203, i8 203, i8 204, i8 204, i8 204, i8 204,
  i8 204, i8 204, i8 204, i8 204, i8 204, i8 204, i8 204, i8 204, i8 204, i8 204, i8 204, i8 204, i8 204, i8 204, i8 204, i8 204,
  i8 204, i8 204, i8 204, i8 204, i8 204, i8 204, i8 204, i8 205, i8 205, i8 205, i8 205, i8 205, i8 205, i8 205, i8 205, i8 205,
  i8 205, i8 205, i8 205, i8 205, i8 205, i8 205, i8 205, i8 205, i8 205, i8 205, i8 205, i8 205, i8 205, i8 205, i8 205, i8 205,
  i8 205, i8 205, i8 206, i8 206, i8 206, i8 206, i8 206, i8 206, i8 206, i8 206, i8 206, i8 206, i8 206, i8 206, i8 206, i8 206,
  i8 206, i8 206, i8 206, i8 206, i8 206, i8 206, i8 206, i8 206, i8 206, i8 206, i8 206, i8 206, i8 206, i8 206, i8 207, i8 207,
  i8 207, i8 207, i8 207, i8 207, i8 207, i8 207, i8 207, i8 207, i8 207, i8 207, i8 207, i8 207, i8 207, i8 207, i8 207, i8 207,
  i8 207, i8 207, i8 207, i8 207, i8 207, i8 207, i8 207, i8 207, i8 207, i8 207, i8 208, i8 208, i8 208, i8 208, i8 208, i8 208,
  i8 208, i8 208, i8 208, i8 208, i8 208, i8 208, i8 208, i8 208, i8 208, i8 208, i8 208, i8 208, i8 208, i8 208, i8 208, i8 208,
  i8 208, i8 208, i8 208, i8 208, i8 208, i8 209, i8 209, i8 209, i8 209, i8 209, i8 209, i8 209, i8 209, i8 209, i8 209, i8 209,
  i8 209, i8 209, i8 209, i8 209, i8 209, i8 209, i8 209, i8 209, i8 209, i8 209, i8 209, i8 209, i8 209, i8 209, i8 209, i8 209,
  i8 209, i8 209, i8 210, i8 210, i8 210, i8 210, i8 210, i8 210, i8 210, i8 210, i8 210, i8 210, i8 210, i8 210, i8 210, i8 210,
  i8 210, i8 210, i8 210, i8 210, i8 210, i8 210, i8 210, i8 210, i8 210, i8 210, i8 210, i8 210, i8 210, i8 210, i8 211, i8 211,
  i8 211, i8 211, i8 211, i8 211, i8 211, i8 211, i8 211, i8 211, i8 211, i8 211, i8 211, i8 211, i8 211, i8 211, i8 211, i8 211,
  i8 211, i8 211, i8 211, i8 211, i8 211, i8 211, i8 211, i8 211, i8 211, i8 211, i8 212, i8 212, i8 212, i8 212, i8 212, i8 212,
  i8 212, i8 212, i8 212, i8 212, i8 212, i8 212, i8 212, i8 212, i8 212, i8 212, i8 212, i8 212, i8 212, i8 212, i8 212, i8 212,
  i8 212, i8 212, i8 212, i8 212, i8 212, i8 212, i8 212, i8 213, i8 213, i8 213, i8 213, i8 213, i8 213, i8 213, i8 213, i8 213,
  i8 213, i8 213, i8 213, i8 213, i8 213, i8 213, i8 213, i8 213, i8 213, i8 213, i8 213, i8 213, i8 213, i8 213, i8 213, i8 213,
  i8 213, i8 213, i8 213, i8 213, i8 214, i8 214, i8 214, i8 214, i8 214, i8 214, i8 214, i8 214, i8 214, i8 214, i8 214, i8 214,
  i8 214, i8 214, i8 214, i8 214, i8 214, i8 214, i8 214, i8 214, i8 214, i8 214, i8 214, i8 214, i8 214, i8 214, i8 214, i8 214,
  i8 214, i8 215, i8 215, i8 215, i8 215, i8 215, i8 215, i8 215, i8 215, i8 215, i8 215, i8 215, i8 215, i8 215, i8 215, i8 215,
  i8 215, i8 215, i8 215, i8 215, i8 215, i8 215, i8 215, i8 215, i8 215, i8 215, i8 215, i8 215, i8 215, i8 215, i8 216, i8 216,
  i8 216, i8 216, i8 216, i8 216, i8 216, i8 216, i8 216, i8 216, i8 216, i8 216, i8 216, i8 216, i8 216, i8 216, i8 216, i8 216,
  i8 216, i8 216, i8 216, i8 216, i8 216, i8 216, i8 216, i8 216, i8 216, i8 216, i8 216, i8 217, i8 217, i8 217, i8 217, i8 217,
  i8 217, i8 217, i8 217, i8 217, i8 217, i8 217, i8 217, i8 217, i8 217, i8 217, i8 217, i8 217, i8 217, i8 217, i8 217, i8 217,
  i8 217, i8 217, i8 217, i8 217, i8 217, i8 217, i8 217, i8 217, i8 217, i8 218, i8 218, i8 218, i8 218, i8 218, i8 218, i8 218,
  i8 218, i8 218, i8 218, i8 218, i8 218, i8 218, i8 218, i8 218, i8 218, i8 218, i8 218, i8 218, i8 218, i8 218, i8 218, i8 218,
  i8 218, i8 218, i8 218, i8 218, i8 218, i8 218, i8 219, i8 219, i8 219, i8 219, i8 219, i8 219, i8 219, i8 219, i8 219, i8 219,
  i8 219, i8 219, i8 219, i8 219, i8 219, i8 219, i8 219, i8 219, i8 219, i8 219, i8 219, i8 219, i8 219, i8 219, i8 219, i8 219,
  i8 219, i8 219, i8 219, i8 219, i8 220, i8 220, i8 220, i8 220, i8 220, i8 220, i8 220, i8 220, i8 220, i8 220, i8 220, i8 220,
  i8 220, i8 220, i8 220, i8 220, i8 220, i8 220, i8 220, i8 220, i8 220, i8 220, i8 220, i8 220, i8 220, i8 220, i8 220, i8 220,
  i8 220, i8 220, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221,
  i8 221, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221, i8 221,
  i8 221, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222,
  i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 222, i8 223,
  i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 223,
  i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 223, i8 224, i8 224,
  i8 224, i8 224, i8 224, i8 224, i8 224, i8 224, i8 224, i8 224, i8 224, i8 224, i8 224, i8 224, i8 224, i8 224, i8 224, i8 224,
  i8 224, i8 224, i8 224, i8 224, i8 224, i8 224, i8 224, i8 224, i8 224, i8 224, i8 224, i8 224, i8 225, i8 225, i8 225, i8 225,
  i8 225, i8 225, i8 225, i8 225, i8 225, i8 225, i8 225, i8 225, i8 225, i8 225, i8 225, i8 225, i8 225, i8 225, i8 225, i8 225,
  i8 225, i8 225, i8 225, i8 225, i8 225, i8 225, i8 225, i8 225, i8 225, i8 225, i8 225, i8 226, i8 226, i8 226, i8 226, i8 226,
  i8 226, i8 226, i8 226, i8 226, i8 226, i8 226, i8 226, i8 226, i8 226, i8 226, i8 226, i8 226, i8 226, i8 226, i8 226, i8 226,
  i8 226, i8 226, i8 226, i8 226, i8 226, i8 226, i8 226, i8 226, i8 226, i8 226, i8 227, i8 227, i8 227, i8 227, i8 227, i8 227,
  i8 227, i8 227, i8 227, i8 227, i8 227, i8 227, i8 227, i8 227, i8 227, i8 227, i8 227, i8 227, i8 227, i8 227, i8 227, i8 227,
  i8 227, i8 227, i8 227, i8 227, i8 227, i8 227, i8 227, i8 227, i8 227, i8 227, i8 228, i8 228, i8 228, i8 228, i8 228, i8 228,
  i8 228, i8 228, i8 228, i8 228, i8 228, i8 228, i8 228, i8 228, i8 228, i8 228, i8 228, i8 228, i8 228, i8 228, i8 228, i8 228,
  i8 228, i8 228, i8 228, i8 228, i8 228, i8 228, i8 228, i8 228, i8 228, i8 229, i8 229, i8 229, i8 229, i8 229, i8 229, i8 229,
  i8 229, i8 229, i8 229, i8 229, i8 229, i8 229, i8 229, i8 229, i8 229, i8 229, i8 229, i8 229, i8 229, i8 229, i8 229, i8 229,
  i8 229, i8 229, i8 229, i8 229, i8 229, i8 229, i8 229, i8 229, i8 229, i8 230, i8 230, i8 230, i8 230, i8 230, i8 230, i8 230,
  i8 230, i8 230, i8 230, i8 230, i8 230, i8 230, i8 230, i8 230, i8 230, i8 230, i8 230, i8 230, i8 230, i8 230, i8 230, i8 230,
  i8 230, i8 230, i8 230, i8 230, i8 230, i8 230, i8 230, i8 230, i8 230, i8 231, i8 231, i8 231, i8 231, i8 231, i8 231, i8 231,
  i8 231, i8 231, i8 231, i8 231, i8 231, i8 231, i8 231, i8 231, i8 231, i8 231, i8 231, i8 231, i8 231, i8 231, i8 231, i8 231,
  i8 231, i8 231, i8 231, i8 231, i8 231, i8 231, i8 231, i8 231, i8 231, i8 232, i8 232, i8 232, i8 232, i8 232, i8 232, i8 232,
  i8 232, i8 232, i8 232, i8 232, i8 232, i8 232, i8 232, i8 232, i8 232, i8 232, i8 232, i8 232, i8 232, i8 232, i8 232, i8 232,
  i8 232, i8 232, i8 232, i8 232, i8 232, i8 232, i8 232, i8 232, i8 232, i8 233, i8 233, i8 233, i8 233, i8 233, i8 233, i8 233,
  i8 233, i8 233, i8 233, i8 233, i8 233, i8 233, i8 233, i8 233, i8 233, i8 233, i8 233, i8 233, i8 233, i8 233, i8 233, i8 233,
  i8 233, i8 233, i8 233, i8 233, i8 233, i8 233, i8 233, i8 233, i8 233, i8 233, i8 234, i8 234, i8 234, i8 234, i8 234, i8 234,
  i8 234, i8 234, i8 234, i8 234, i8 234, i8 234, i8 234, i8 234, i8 234, i8 234, i8 234, i8 234, i8 234, i8 234, i8 234, i8 234,
  i8 234, i8 234, i8 234, i8 234, i8 234, i8 234, i8 234, i8 234, i8 234, i8 234, i8 235, i8 235, i8 235, i8 235, i8 235, i8 235,
  i8 235, i8 235, i8 235, i8 235, i8 235, i8 235, i8 235, i8 235, i8 235, i8 235, i8 235, i8 235, i8 235, i8 235, i8 235, i8 235,
  i8 235, i8 235, i8 235, i8 235, i8 235, i8 235, i8 235, i8 235, i8 235, i8 235, i8 235, i8 236, i8 236, i8 236, i8 236, i8 236,
  i8 236, i8 236, i8 236, i8 236, i8 236, i8 236, i8 236, i8 236, i8 236, i8 236, i8 236, i8 236, i8 236, i8 236, i8 236, i8 236,
  i8 236, i8 236, i8 236, i8 236, i8 236, i8 236, i8 236, i8 236, i8 236, i8 236, i8 236, i8 236, i8 237, i8 237, i8 237, i8 237,
  i8 237, i8 237, i8 237, i8 237, i8 237, i8 237, i8 237, i8 237, i8 237, i8 237, i8 237, i8 237, i8 237, i8 237, i8 237, i8 237,
  i8 237, i8 237, i8 237, i8 237, i8 237, i8 237, i8 237, i8 237, i8 237, i8 237, i8 237, i8 237, i8 237, i8 238, i8 238, i8 238,
  i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 238,
  i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 238, i8 239, i8 239,
  i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239,
  i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239, i8 239,
  i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240,
  i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240, i8 240,
  i8 240, i8 240, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241,
  i8 241, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241, i8 241,
  i8 241, i8 241, i8 241, i8 241, i8 242, i8 242, i8 242, i8 242, i8 242, i8 242, i8 242, i8 242, i8 242, i8 242, i8 242, i8 242,
  i8 242, i8 242, i8 242, i8 242, i8 242, i8 242, i8 242, i8 242, i8 242, i8 242, i8 242, i8 242, i8 242, i8 242, i8 242, i8 242,
  i8 242, i8 242, i8 242, i8 242, i8 242, i8 242, i8 243, i8 243, i8 243, i8 243, i8 243, i8 243, i8 243, i8 243, i8 243, i8 243,
  i8 243, i8 243, i8 243, i8 243, i8 243, i8 243, i8 243, i8 243, i8 243, i8 243, i8 243, i8 243, i8 243, i8 243, i8 243, i8 243,
  i8 243, i8 243, i8 243, i8 243, i8 243, i8 243, i8 243, i8 243, i8 244, i8 244, i8 244, i8 244, i8 244, i8 244, i8 244, i8 244,
  i8 244, i8 244, i8 244, i8 244, i8 244, i8 244, i8 244, i8 244, i8 244, i8 244, i8 244, i8 244, i8 244, i8 244, i8 244, i8 244,
  i8 244, i8 244, i8 244, i8 244, i8 244, i8 244, i8 244, i8 244, i8 244, i8 244, i8 245, i8 245, i8 245, i8 245, i8 245, i8 245,
  i8 245, i8 245, i8 245, i8 245, i8 245, i8 245, i8 245, i8 245, i8 245, i8 245, i8 245, i8 245, i8 245, i8 245, i8 245, i8 245,
  i8 245, i8 245, i8 245, i8 245, i8 245, i8 245, i8 245, i8 245, i8 245, i8 245, i8 245, i8 245, i8 245, i8 246, i8 246, i8 246,
  i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246,
  i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246, i8 246,
  i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247,
  i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247, i8 247,
  i8 247, i8 247, i8 247, i8 248, i8 248, i8 248, i8 248, i8 248, i8 248, i8 248, i8 248, i8 248, i8 248, i8 248, i8 248, i8 248,
  i8 248, i8 248, i8 248, i8 248, i8 248, i8 248, i8 248, i8 248, i8 248, i8 248, i8 248, i8 248, i8 248, i8 248, i8 248, i8 248,
  i8 248, i8 248, i8 248, i8 248, i8 248, i8 248, i8 249, i8 249, i8 249, i8 249, i8 249, i8 249, i8 249, i8 249, i8 249, i8 249,
  i8 249, i8 249, i8 249, i8 249, i8 249, i8 249, i8 249, i8 249, i8 249, i8 249, i8 249, i8 249, i8 249, i8 249, i8 249, i8 249,
  i8 249, i8 249, i8 249, i8 249, i8 249, i8 249, i8 249, i8 249, i8 249, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250,
  i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250,
  i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 250, i8 251, i8 251, i8 251,
  i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251,
  i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251, i8 251,
  i8 251, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252,
  i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252, i8 252,
  i8 252, i8 252, i8 252, i8 252, i8 252, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253,
  i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253,
  i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 253, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254,
  i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254,
  i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 254, i8 255, i8 255, i8 255,
  i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255, i8 255
], align 16

; ============================================================================
; Fast Zero-CRT Inline Helpers (No @llvm.floor.f32 / CRT libm calls!)
; ============================================================================

define internal { float, float, float } @make_rgb(float %r, float %g, float %b) nounwind memory(none) alwaysinline {
entry:
  %v0 = insertvalue { float, float, float } poison, float %r, 0
  %v1 = insertvalue { float, float, float } %v0, float %g, 1
  %v2 = insertvalue { float, float, float } %v1, float %b, 2
  ret { float, float, float } %v2
}

; Exact 3-instruction zero-CRT floor for finite x in [-2^30, 2^30].
; Returns { (i32)floor(x), (float)floor(x) }.
define internal { i32, float } @fast_floor_inrange(float %x) nounwind memory(none) alwaysinline {
entry:
  %i0 = fptosi float %x to i32
  %f0 = sitofp i32 %i0 to float
  %gt = fcmp ogt float %f0, %x
  %im1 = sub i32 %i0, 1
  %fm1 = fsub float %f0, 1.0
  %i = select i1 %gt, i32 %im1, i32 %i0
  %f = select i1 %gt, float %fm1, float %f0
  %r0 = insertvalue { i32, float } poison, i32 %i, 0
  %r1 = insertvalue { i32, float } %r0, float %f, 1
  ret { i32, float } %r1
}

; Fast L1-cached linear float [0, 1] -> U8 sRGB via 4096-entry LUT (NaN/range safe)
define internal i8 @encode_lin_to_srgb_u8(float %v) nounwind memory(read) alwaysinline {
entry:
  %gt0 = fcmp ogt float %v, 0.0
  %v0 = select i1 %gt0, float %v, float 0.0
  %lt1 = fcmp olt float %v0, 1.0
  %vc = select i1 %lt1, float %v0, float 1.0
  %scaled = call float @llvm.fmuladd.f32(float %vc, float 4095.0, float 0.5)
  %idx32 = fptosi float %scaled to i32
  %idx64 = zext i32 %idx32 to i64
  %lp = getelementptr inbounds [4096 x i8], ptr @g_linear_to_srgb_u8, i64 0, i64 %idx64
  %b = load i8, ptr %lp, align 1
  ret i8 %b
}

; Fast linear float [0, 1] -> linear U8 (for RGBA alpha channel; NaN/range safe)
define internal i8 @encode_lin_to_u8(float %v) nounwind memory(none) alwaysinline {
entry:
  %gt0 = fcmp ogt float %v, 0.0
  %v0 = select i1 %gt0, float %v, float 0.0
  %lt1 = fcmp olt float %v0, 1.0
  %vc = select i1 %lt1, float %v0, float 1.0
  %scaled = call float @llvm.fmuladd.f32(float %vc, float 255.0, float 0.5)
  %i32v = fptosi float %scaled to i32
  %b = trunc i32 %i32v to i8
  ret i8 %b
}

; Load 3 U8 sRGB bytes at pix+off -> linear <3 x float> via 256-entry LUT
define internal <3 x float> @load_u8_srgb_vec3(ptr captures(none) %pix, i64 %off) nounwind memory(read) alwaysinline {
entry:
  %o1 = add i64 %off, 1
  %o2 = add i64 %off, 2
  %p0 = getelementptr i8, ptr %pix, i64 %off
  %p1 = getelementptr i8, ptr %pix, i64 %o1
  %p2 = getelementptr i8, ptr %pix, i64 %o2
  %b0 = load i8, ptr %p0, align 1
  %b1 = load i8, ptr %p1, align 1
  %b2 = load i8, ptr %p2, align 1
  %i0 = zext i8 %b0 to i64
  %i1 = zext i8 %b1 to i64
  %i2 = zext i8 %b2 to i64
  %l0 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %i0
  %l1 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %i1
  %l2 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %i2
  %f0 = load float, ptr %l0, align 4
  %f1 = load float, ptr %l1, align 4
  %f2 = load float, ptr %l2, align 4
  %v0 = insertelement <3 x float> poison, float %f0, i32 0
  %v1 = insertelement <3 x float> %v0, float %f1, i32 1
  %v2 = insertelement <3 x float> %v1, float %f2, i32 2
  ret <3 x float> %v2
}

; Load 3 U8 linear bytes at pix+off -> raw <3 x float> in [0.0, 255.0]
; (caller scales final interpolated result once by 1.0/255.0 = 0x3F70101020000000)
define internal <3 x float> @load_u8_raw_vec3(ptr captures(none) %pix, i64 %off) nounwind memory(read) alwaysinline {
entry:
  %o1 = add i64 %off, 1
  %o2 = add i64 %off, 2
  %p0 = getelementptr i8, ptr %pix, i64 %off
  %p1 = getelementptr i8, ptr %pix, i64 %o1
  %p2 = getelementptr i8, ptr %pix, i64 %o2
  %b0 = load i8, ptr %p0, align 1
  %b1 = load i8, ptr %p1, align 1
  %b2 = load i8, ptr %p2, align 1
  %v0 = insertelement <3 x i8> poison, i8 %b0, i32 0
  %v1 = insertelement <3 x i8> %v0, i8 %b1, i32 1
  %v2 = insertelement <3 x i8> %v1, i8 %b2, i32 2
  %f = uitofp <3 x i8> %v2 to <3 x float>
  ret <3 x float> %f
}

; ============================================================================
; Core Image Sampling (Bilinear Channel & RGB, Point, Float32 + Compact U8)
; ============================================================================

declare i1 @llvm.is.fpclass.f32(float, i32 immarg)
declare i1 @llvm.is.fpclass.f64(double, i32 immarg)
declare double @llvm.sqrt.f64(double)
declare double @llvm.fabs.f64(double)

declare hidden double @lml_oct_reduce_uv(double) nounwind memory(none)

; Normalize each axis before scaling. Non-finite UVs fail the ordered
; range checks below. Binary32 coordinates beyond 2^23 are integral.
define internal double @wrap_axis(double %x, i32 %wrap) nounwind memory(none) alwaysinline {
entry:
  %finite = call i1 @llvm.is.fpclass.f64(double %x, i32 504)
  br i1 %finite, label %dispatch, label %other
dispatch:
  switch i32 %wrap, label %other [ i32 1, label %clamp
                                     i32 2, label %repeat
                                     i32 3, label %oct ]
oct:
  %folded = call double @lml_oct_reduce_uv(double %x)
  ret double %folded
clamp:
  %neg = fcmp olt double %x, 0.0
  %lo = select i1 %neg, double 0.0, double %x
  %high = fcmp ogt double %lo, 1.0
  %v = select i1 %high, double 1.0, double %lo
  ret double %v
repeat:
  %abs = call double @llvm.fabs.f64(double %x)
  %small = fcmp olt double %abs, 8388608.0
  %bounded = select i1 %small, double %x, double 0.0
  %i = fptosi double %bounded to i32
  %d = sitofp i32 %i to double
  %rem = fsub double %bounded, %d
  %below = fcmp olt double %rem, 0.0
  %adj = fadd double %rem, 1.0
  %frac = select i1 %below, double %adj, double %rem
  ret double %frac
other:
  ret double %x
}

; In-range floor and fractional part, retaining the half-texel offset.
define internal { i32, float } @split_texel(double %x) nounwind memory(none) alwaysinline {
entry:
  %i = fptosi double %x to i32
  %d = sitofp i32 %i to double
  %below = fcmp olt double %x, %d
  %adj = sext i1 %below to i32
  %idx = add i32 %i, %adj
  %base = sitofp i32 %idx to double
  %frac = fsub double %x, %base
  %f = fptrunc double %frac to float
  %a = insertvalue { i32, float } poison, i32 %idx, 0
  %b = insertvalue { i32, float } %a, float %f, 1
  ret { i32, float } %b
}

define internal float @bilerp_values(float %dx, float %dy, float %a, float %b, float %c, float %d) nounwind memory(none) alwaysinline {
entry:
  %x = fpext float %dx to double
  %y = fpext float %dy to double
  %ix = fsub double 1.0, %x
  %iy = fsub double 1.0, %y
  %ad = fpext float %a to double
  %bd = fpext float %b to double
  %cd = fpext float %c to double
  %dd = fpext float %d to double
  %a0 = fmul double %ix, %ad
  %a1 = fmul double %x, %bd
  %b0 = fmul double %ix, %cd
  %b1 = fmul double %x, %dd
  %top = fadd double %a0, %a1
  %bottom = fadd double %b0, %b1
  %t = fmul double %iy, %top
  %u = fmul double %y, %bottom
  %sum = fadd double %t, %u
  %res = fptrunc double %sum to float
  ret float %res
}

; API: Interpolate one selected channel at normalized UV with explicit wrap and default arithmetic. Not a mip-level lookup.
define dso_local float @lml_img_bilerp_channel(ptr %img, float %u, float %v, i32 %c, i32 %wrap) nounwind memory(read) {
entry:
  %valid_code = call i32 @lml_img_validate(ptr %img)
  %valid = icmp ne i32 %valid_code, 0
  br i1 %valid, label %sample, label %ret0
sample:
  %ud = fpext float %u to double
  %vd = fpext float %v to double
  %val = call float @bilerp_channel_impl(ptr %img, double %ud, double %vd, i32 %c, i32 %wrap)
  ret float %val
ret0:
  ret float 0.0
}

define internal float @bilerp_channel_impl(ptr %img, double %ud, double %vd, i32 %c, i32 %wrap) nounwind memory(read) {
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
  %wf = sitofp i32 %w to double
  %hf = sitofp i32 %h to double
  %su = call double @wrap_axis(double %ud, i32 %wrap)
  %sv = call double @wrap_axis(double %vd, i32 %wrap)
  %xp = fmul double %su, %wf
  %yp = fmul double %sv, %hf
  %x0 = fsub double %xp, 0.5
  %y0 = fsub double %yp, 0.5
  %x_ge = fcmp oge double %x0, -2147483647.0
  %x_le = fcmp ole double %x0, 2147483646.5
  %y_ge = fcmp oge double %y0, -2147483647.0
  %y_le = fcmp ole double %y0, 2147483646.5
  %x_ok = and i1 %x_ge, %x_le
  %y_ok = and i1 %y_ge, %y_le
  %xy_ok = and i1 %x_ok, %y_ok
  br i1 %xy_ok, label %coords, label %ret0
coords:
  %fx = call { i32, float } @split_texel(double %x0)
  %fy = call { i32, float } @split_texel(double %y0)
  %xi = extractvalue { i32, float } %fx, 0
  %yi = extractvalue { i32, float } %fy, 0
  %dx = extractvalue { i32, float } %fx, 1
  %dy = extractvalue { i32, float } %fy, 1
  ; Check pow2 Repeat fast paths (Float32 Linear or Compact U8 Linear/sRGB)
  %wm1 = sub i32 %w, 1
  %hm1 = sub i32 %h, 1
  %wp2 = and i32 %w, %wm1
  %hp2 = and i32 %h, %hm1
  %is_wp2 = icmp eq i32 %wp2, 0
  %is_hp2 = icmp eq i32 %hp2, 0
  %is_rep = icmp eq i32 %wrap, 2
  %c_ge0 = icmp sge i32 %c, 0
  %c_lt = icmp slt i32 %c, %ch
  %p2_ok0 = and i1 %is_wp2, %is_hp2
  %c_ok = and i1 %c_ge0, %c_lt
  %rep_ok0 = and i1 %p2_ok0, %is_rep
  %rep_ok = and i1 %rep_ok0, %c_ok
  br i1 %rep_ok, label %chk_fast_fmt, label %slow_lerp

chk_fast_fmt:
  %is_f = icmp eq i32 %fmt, 2
  %is_lin = icmp eq i32 %enc, 0
  %fast_f32 = and i1 %is_f, %is_lin
  br i1 %fast_f32, label %fast_f32_do, label %chk_fast_u8

chk_fast_u8:
  %is_u8 = icmp eq i32 %fmt, 0
  br i1 %is_u8, label %fast_u8_do, label %slow_lerp

fast_f32_do:
  %ix0 = and i32 %xi, %wm1
  %xi1 = add i32 %xi, 1
  %ix1 = and i32 %xi1, %wm1
  %iy0 = and i32 %yi, %hm1
  %yi1 = add i32 %yi, 1
  %iy1 = and i32 %yi1, %hm1
  %w64 = zext i32 %w to i64
  %ch64 = zext i32 %ch to i64
  %c64 = zext i32 %c to i64
  %stride = mul i64 %w64, %ch64
  %iy0_64 = zext i32 %iy0 to i64
  %iy1_64 = zext i32 %iy1 to i64
  %ix0_64 = zext i32 %ix0 to i64
  %ix1_64 = zext i32 %ix1 to i64
  %row0 = mul i64 %iy0_64, %stride
  %row1 = mul i64 %iy1_64, %stride
  %cx0_0 = mul i64 %ix0_64, %ch64
  %cx1_0 = mul i64 %ix1_64, %ch64
  %cx0 = add i64 %cx0_0, %c64
  %cx1 = add i64 %cx1_0, %c64
  %o00 = add i64 %row0, %cx0
  %o10 = add i64 %row0, %cx1
  %o01 = add i64 %row1, %cx0
  %o11 = add i64 %row1, %cx1
  %q00 = getelementptr float, ptr %pix, i64 %o00
  %q10 = getelementptr float, ptr %pix, i64 %o10
  %q01 = getelementptr float, ptr %pix, i64 %o01
  %q11 = getelementptr float, ptr %pix, i64 %o11
  %v00 = load float, ptr %q00, align 4
  %v10 = load float, ptr %q10, align 4
  %v01 = load float, ptr %q01, align 4
  %v11 = load float, ptr %q11, align 4
  %res_f = call float @bilerp_values(float %dx, float %dy, float %v00, float %v10, float %v01, float %v11)
  ret float %res_f

fast_u8_do:
  %uix0 = and i32 %xi, %wm1
  %uxi1 = add i32 %xi, 1
  %uix1 = and i32 %uxi1, %wm1
  %uiy0 = and i32 %yi, %hm1
  %uyi1 = add i32 %yi, 1
  %uiy1 = and i32 %uyi1, %hm1
  %uw64 = zext i32 %w to i64
  %uch64 = zext i32 %ch to i64
  %uc64 = zext i32 %c to i64
  %ustride = mul i64 %uw64, %uch64
  %uiy0_64 = zext i32 %uiy0 to i64
  %uiy1_64 = zext i32 %uiy1 to i64
  %uix0_64 = zext i32 %uix0 to i64
  %uix1_64 = zext i32 %uix1 to i64
  %urow0 = mul i64 %uiy0_64, %ustride
  %urow1 = mul i64 %uiy1_64, %ustride
  %ucx0_0 = mul i64 %uix0_64, %uch64
  %ucx1_0 = mul i64 %uix1_64, %uch64
  %ucx0 = add i64 %ucx0_0, %uc64
  %ucx1 = add i64 %ucx1_0, %uc64
  %uo00 = add i64 %urow0, %ucx0
  %uo10 = add i64 %urow0, %ucx1
  %uo01 = add i64 %urow1, %ucx0
  %uo11 = add i64 %urow1, %ucx1
  %uq00 = getelementptr i8, ptr %pix, i64 %uo00
  %uq10 = getelementptr i8, ptr %pix, i64 %uo10
  %uq01 = getelementptr i8, ptr %pix, i64 %uo01
  %uq11 = getelementptr i8, ptr %pix, i64 %uo11
  %ub00 = load i8, ptr %uq00, align 1
  %ub10 = load i8, ptr %uq10, align 1
  %ub01 = load i8, ptr %uq01, align 1
  %ub11 = load i8, ptr %uq11, align 1
  %is_srgb0 = icmp eq i32 %enc, 1
  %is_ch4 = icmp eq i32 %ch, 4
  %is_c3 = icmp eq i32 %c, 3
  %is_alpha = and i1 %is_ch4, %is_c3
  %not_alpha = xor i1 %is_alpha, true
  %use_srgb = and i1 %is_srgb0, %not_alpha
  br i1 %use_srgb, label %fast_u8_srgb, label %fast_u8_lin

fast_u8_lin:
  %af00 = uitofp i8 %ub00 to float
  %af10 = uitofp i8 %ub10 to float
  %af01 = uitofp i8 %ub01 to float
  %af11 = uitofp i8 %ub11 to float
  %araw = call float @bilerp_values(float %dx, float %dy, float %af00, float %af10, float %af01, float %af11)
  %ares = fmul float %araw, f0x3B808081 ; 1.0 / 255.0
  ret float %ares

fast_u8_srgb:
  %ui00 = zext i8 %ub00 to i64
  %ui10 = zext i8 %ub10 to i64
  %ui01 = zext i8 %ub01 to i64
  %ui11 = zext i8 %ub11 to i64
  %ul00 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %ui00
  %ul10 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %ui10
  %ul01 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %ui01
  %ul11 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %ui11
  %uv00 = load float, ptr %ul00, align 4
  %uv10 = load float, ptr %ul10, align 4
  %uv01 = load float, ptr %ul01, align 4
  %uv11 = load float, ptr %ul11, align 4
  %ures = call float @bilerp_values(float %dx, float %dy, float %uv00, float %uv10, float %uv01, float %uv11)
  ret float %ures

slow_lerp:
  %sxi1 = add i32 %xi, 1
  %syi1 = add i32 %yi, 1
  %sv00 = call float @lml_img_get_channel(ptr %img, i32 %xi, i32 %yi, i32 %c, i32 %wrap)
  %sv10 = call float @lml_img_get_channel(ptr %img, i32 %sxi1, i32 %yi, i32 %c, i32 %wrap)
  %sv01 = call float @lml_img_get_channel(ptr %img, i32 %xi, i32 %syi1, i32 %c, i32 %wrap)
  %sv11 = call float @lml_img_get_channel(ptr %img, i32 %sxi1, i32 %syi1, i32 %c, i32 %wrap)
  %sres = call float @bilerp_values(float %dx, float %dy, float %sv00, float %sv10, float %sv01, float %sv11)
  ret float %sres

ret0:
  ret float 0.0
}

; API: Interpolate three RGB components at normalized UV with explicit wrap and default arithmetic. Not a mip-level lookup.
define dso_local { float, float, float } @lml_img_bilerp_rgb(ptr %img, float %u, float %v, i32 %wrap) nounwind memory(read) {
entry:
  %valid_code = call i32 @lml_img_validate(ptr %img)
  %valid = icmp ne i32 %valid_code, 0
  %ud = fpext float %u to double
  %vd = fpext float %v to double
  br i1 %valid, label %chk_fast, label %ret_z
chk_fast:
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

  %ge3 = icmp sge i32 %ch, 3
  %wm1 = sub i32 %w, 1
  %hm1 = sub i32 %h, 1
  %wp2 = and i32 %w, %wm1
  %hp2 = and i32 %h, %hm1
  %is_wp2 = icmp eq i32 %wp2, 0
  %is_hp2 = icmp eq i32 %hp2, 0
  %is_rep = icmp eq i32 %wrap, 2
  %pow2 = and i1 %is_wp2, %is_hp2
  %fast_rgb = and i1 %ge3, %pow2
  %base_fast = and i1 %fast_rgb, %is_rep
  br i1 %base_fast, label %chk_fmt, label %slow_path

chk_fmt:
  %is_f = icmp eq i32 %fmt, 2
  %is_lin = icmp eq i32 %enc, 0
  %fast_f32 = and i1 %is_f, %is_lin
  %is_u8 = icmp eq i32 %fmt, 0
  %any_fast = or i1 %fast_f32, %is_u8
  br i1 %any_fast, label %fast_uv, label %slow_path

fast_uv:
  %wf = sitofp i32 %w to double
  %hf = sitofp i32 %h to double
  %su = call double @wrap_axis(double %ud, i32 %wrap)
  %sv = call double @wrap_axis(double %vd, i32 %wrap)
  %xp = fmul double %su, %wf
  %yp = fmul double %sv, %hf
  %x0 = fsub double %xp, 0.5
  %y0 = fsub double %yp, 0.5
  %x_ge = fcmp oge double %x0, -2147483647.0
  %x_le = fcmp ole double %x0, 2147483646.5
  %y_ge = fcmp oge double %y0, -2147483647.0
  %y_le = fcmp ole double %y0, 2147483646.5
  %x_ok = and i1 %x_ge, %x_le
  %y_ok = and i1 %y_ge, %y_le
  %xy_ok = and i1 %x_ok, %y_ok
  br i1 %xy_ok, label %coords, label %ret_z
coords:
  %fx = call { i32, float } @split_texel(double %x0)
  %fy = call { i32, float } @split_texel(double %y0)
  %xi = extractvalue { i32, float } %fx, 0
  %yi = extractvalue { i32, float } %fy, 0
  %dx = extractvalue { i32, float } %fx, 1
  %dy = extractvalue { i32, float } %fy, 1
  %ix0 = and i32 %xi, %wm1
  %xi1 = add i32 %xi, 1
  %ix1 = and i32 %xi1, %wm1
  %iy0 = and i32 %yi, %hm1
  %yi1 = add i32 %yi, 1
  %iy1 = and i32 %yi1, %hm1

  %w64 = zext i32 %w to i64
  %ch64 = zext i32 %ch to i64
  %stride = mul i64 %w64, %ch64
  %iy0_64 = zext i32 %iy0 to i64
  %iy1_64 = zext i32 %iy1 to i64
  %ix0_64 = zext i32 %ix0 to i64
  %ix1_64 = zext i32 %ix1 to i64
  %row0 = mul i64 %iy0_64, %stride
  %row1 = mul i64 %iy1_64, %stride
  %cx0 = mul i64 %ix0_64, %ch64
  %cx1 = mul i64 %ix1_64, %ch64
  %o00 = add i64 %row0, %cx0
  %o10 = add i64 %row0, %cx1
  %o01 = add i64 %row1, %cx0
  %o11 = add i64 %row1, %cx1
  br i1 %fast_f32, label %load_f32, label %load_u8_chk

load_f32:
  %q00 = getelementptr float, ptr %pix, i64 %o00
  %q10 = getelementptr float, ptr %pix, i64 %o10
  %q01 = getelementptr float, ptr %pix, i64 %o01
  %q11 = getelementptr float, ptr %pix, i64 %o11
  %f00 = load <3 x float>, ptr %q00, align 4
  %f10 = load <3 x float>, ptr %q10, align 4
  %f01 = load <3 x float>, ptr %q01, align 4
  %f11 = load <3 x float>, ptr %q11, align 4
  br label %do_vec_lerp

load_u8_chk:
  %is_srgb = icmp eq i32 %enc, 1
  br i1 %is_srgb, label %load_u8_srgb, label %load_u8_lin

load_u8_srgb:
  %u00 = call <3 x float> @load_u8_srgb_vec3(ptr %pix, i64 %o00)
  %u10 = call <3 x float> @load_u8_srgb_vec3(ptr %pix, i64 %o10)
  %u01 = call <3 x float> @load_u8_srgb_vec3(ptr %pix, i64 %o01)
  %u11 = call <3 x float> @load_u8_srgb_vec3(ptr %pix, i64 %o11)
  br label %do_vec_lerp

load_u8_lin:
  %l00 = call <3 x float> @load_u8_raw_vec3(ptr %pix, i64 %o00)
  %l10 = call <3 x float> @load_u8_raw_vec3(ptr %pix, i64 %o10)
  %l01 = call <3 x float> @load_u8_raw_vec3(ptr %pix, i64 %o01)
  %l11 = call <3 x float> @load_u8_raw_vec3(ptr %pix, i64 %o11)
  br label %do_vec_lerp

do_vec_lerp:
  %v00 = phi <3 x float> [ %f00, %load_f32 ], [ %u00, %load_u8_srgb ], [ %l00, %load_u8_lin ]
  %v10 = phi <3 x float> [ %f10, %load_f32 ], [ %u10, %load_u8_srgb ], [ %l10, %load_u8_lin ]
  %v01 = phi <3 x float> [ %f01, %load_f32 ], [ %u01, %load_u8_srgb ], [ %l01, %load_u8_lin ]
  %v11 = phi <3 x float> [ %f11, %load_f32 ], [ %u11, %load_u8_srgb ], [ %l11, %load_u8_lin ]
  %scale = phi float [ 1.0, %load_f32 ], [ 1.0, %load_u8_srgb ], [ f0x3B808081, %load_u8_lin ]
  %dxd = fpext float %dx to double
  %dyd = fpext float %dy to double
  %vd00 = fpext <3 x float> %v00 to <3 x double>
  %vd01 = fpext <3 x float> %v01 to <3 x double>
  %vd10 = fpext <3 x float> %v10 to <3 x double>
  %vd11 = fpext <3 x float> %v11 to <3 x double>
  %omx = fsub double 1.0, %dxd
  %omy = fsub double 1.0, %dyd
  %dxa = insertelement <3 x double> poison, double %dxd, i32 0
  %vdx = shufflevector <3 x double> %dxa, <3 x double> poison, <3 x i32> zeroinitializer
  %omxa = insertelement <3 x double> poison, double %omx, i32 0
  %vomx = shufflevector <3 x double> %omxa, <3 x double> poison, <3 x i32> zeroinitializer
  %dya = insertelement <3 x double> poison, double %dyd, i32 0
  %vdy = shufflevector <3 x double> %dya, <3 x double> poison, <3 x i32> zeroinitializer
  %omya = insertelement <3 x double> poison, double %omy, i32 0
  %vomy = shufflevector <3 x double> %omya, <3 x double> poison, <3 x i32> zeroinitializer

  %b0a = fmul <3 x double> %vomx, %vd00
  %b0b = fmul <3 x double> %vdx, %vd10
  %b0 = fadd <3 x double> %b0a, %b0b
  %b1a = fmul <3 x double> %vomx, %vd01
  %b1b = fmul <3 x double> %vdx, %vd11
  %b1 = fadd <3 x double> %b1a, %b1b
  %ra = fmul <3 x double> %vomy, %b0
  %rb = fmul <3 x double> %vdy, %b1
  %rvd = fadd <3 x double> %ra, %rb
  %rv0 = fptrunc <3 x double> %rvd to <3 x float>
  %sca = insertelement <3 x float> poison, float %scale, i32 0
  %vsc = shufflevector <3 x float> %sca, <3 x float> poison, <3 x i32> zeroinitializer
  %rv = fmul <3 x float> %rv0, %vsc
  %fr = extractelement <3 x float> %rv, i32 0
  %fg = extractelement <3 x float> %rv, i32 1
  %fb = extractelement <3 x float> %rv, i32 2
  %fres = call { float, float, float } @make_rgb(float %fr, float %fg, float %fb)
  ret { float, float, float } %fres

slow_path:
  %r = call float @bilerp_channel_impl(ptr %img, double %ud, double %vd, i32 0, i32 %wrap)
  %is1 = icmp eq i32 %ch, 1
  br i1 %is1, label %gray, label %rgb
gray:
  %gr = call { float, float, float } @make_rgb(float %r, float %r, float %r)
  ret { float, float, float } %gr
rgb:
  %g = call float @bilerp_channel_impl(ptr %img, double %ud, double %vd, i32 1, i32 %wrap)
  %b = call float @bilerp_channel_impl(ptr %img, double %ud, double %vd, i32 2, i32 %wrap)
  %res = call { float, float, float } @make_rgb(float %r, float %g, float %b)
  ret { float, float, float } %res

ret_z:
  %z = call { float, float, float } @make_rgb(float 0.0, float 0.0, float 0.0)
  ret { float, float, float } %z
}

define internal { float, float, float } @image_point_rgb(ptr %img, float %u, float %v, i32 %wrap) nounwind memory(read) {
entry:
  %valid_code = call i32 @lml_img_validate(ptr %img)
  %valid = icmp ne i32 %valid_code, 0
  %ud = fpext float %u to double
  %vd = fpext float %v to double
  br i1 %valid, label %load_wh, label %ret_z
load_wh:
  %p0 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %w = load i32, ptr %p0, align 4
  %h = load i32, ptr %p1, align 4
  %ch = load i32, ptr %p2, align 4
  %wf = sitofp i32 %w to double
  %hf = sitofp i32 %h to double
  %su = call double @wrap_axis(double %ud, i32 %wrap)
  %sv = call double @wrap_axis(double %vd, i32 %wrap)
  %xp = fmul double %su, %wf
  %yp = fmul double %sv, %hf
  %x_ge = fcmp oge double %xp, -2147483647.0
  %x_le = fcmp ole double %xp, 2147483647.0
  %y_ge = fcmp oge double %yp, -2147483647.0
  %y_le = fcmp ole double %yp, 2147483647.0
  %x_ok = and i1 %x_ge, %x_le
  %y_ok = and i1 %y_ge, %y_le
  %xy_ok = and i1 %x_ok, %y_ok
  br i1 %xy_ok, label %coords, label %ret_z
coords:
  %fx = call { i32, float } @split_texel(double %xp)
  %fy = call { i32, float } @split_texel(double %yp)
  %xi = extractvalue { i32, float } %fx, 0
  %yi = extractvalue { i32, float } %fy, 0
  %r = call float @lml_img_get_channel(ptr %img, i32 %xi, i32 %yi, i32 0, i32 %wrap)
  %is1 = icmp eq i32 %ch, 1
  br i1 %is1, label %gray, label %rgb
gray:
  %gr = call { float, float, float } @make_rgb(float %r, float %r, float %r)
  ret { float, float, float } %gr
rgb:
  %g = call float @lml_img_get_channel(ptr %img, i32 %xi, i32 %yi, i32 1, i32 %wrap)
  %b = call float @lml_img_get_channel(ptr %img, i32 %xi, i32 %yi, i32 2, i32 %wrap)
  %res = call { float, float, float } @make_rgb(float %r, float %g, float %b)
  ret { float, float, float } %res
ret_z:
  %z = call { float, float, float } @make_rgb(float 0.0, float 0.0, float 0.0)
  ret { float, float, float } %z
}

define internal float @image_point_ch(ptr %img, float %u, float %v, i32 %c, i32 %wrap) nounwind memory(read) {
entry:
  %valid_code = call i32 @lml_img_validate(ptr %img)
  %valid = icmp ne i32 %valid_code, 0
  %ud = fpext float %u to double
  %vd = fpext float %v to double
  br i1 %valid, label %load_wh, label %ret0
load_wh:
  %p0 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %w = load i32, ptr %p0, align 4
  %h = load i32, ptr %p1, align 4
  %wf = sitofp i32 %w to double
  %hf = sitofp i32 %h to double
  %su = call double @wrap_axis(double %ud, i32 %wrap)
  %sv = call double @wrap_axis(double %vd, i32 %wrap)
  %xp = fmul double %su, %wf
  %yp = fmul double %sv, %hf
  %x_ge = fcmp oge double %xp, -2147483647.0
  %x_le = fcmp ole double %xp, 2147483647.0
  %y_ge = fcmp oge double %yp, -2147483647.0
  %y_le = fcmp ole double %yp, 2147483647.0
  %x_ok = and i1 %x_ge, %x_le
  %y_ok = and i1 %y_ge, %y_le
  %xy_ok = and i1 %x_ok, %y_ok
  br i1 %xy_ok, label %coords, label %ret0
coords:
  %fx = call { i32, float } @split_texel(double %xp)
  %fy = call { i32, float } @split_texel(double %yp)
  %xi = extractvalue { i32, float } %fx, 0
  %yi = extractvalue { i32, float } %fy, 0
  %val = call float @lml_img_get_channel(ptr %img, i32 %xi, i32 %yi, i32 %c, i32 %wrap)
  ret float %val
ret0:
  ret float 0.0
}

; ============================================================================
; MIPMap Pyramid Construction Helpers (Float32 Linear & Compact U8 sRGB)
; ============================================================================

; Returns next power of two <= 2^30, or 0 on overflow (> 2^30)
define internal i32 @round_up_pow2(i32 %v_in) nounwind memory(none) {
entry:
  %le1 = icmp sle i32 %v_in, 1
  br i1 %le1, label %ret1, label %chk_max
ret1:
  ret i32 1
chk_max:
  %too_big = icmp sgt i32 %v_in, 1073741824 ; > 2^30
  br i1 %too_big, label %ret0, label %calc
ret0:
  ret i32 0
calc:
  %v0 = sub i32 %v_in, 1
  %s1 = lshr i32 %v0, 1
  %v1 = or i32 %v0, %s1
  %s2 = lshr i32 %v1, 2
  %v2 = or i32 %v1, %s2
  %s4 = lshr i32 %v2, 4
  %v3 = or i32 %v2, %s4
  %s8 = lshr i32 %v3, 8
  %v4 = or i32 %v3, %s8
  %s16 = lshr i32 %v4, 16
  %v5 = or i32 %v4, %s16
  %res = add i32 %v5, 1
  ret i32 %res
}

; Branchless 1D coordinate remap for WrapMode 0=Black, 1=Clamp, 2=Repeat (idx in [-1, dim])
define internal { i32, i1 } @mipmap_remap_1d(i32 %idx, i32 %dim, i32 %dim_m1, i32 %wrap) nounwind memory(none) alwaysinline {
entry:
  %lt0 = icmp slt i32 %idx, 0
  %ge = icmp sge i32 %idx, %dim
  %oob = or i1 %lt0, %ge
  %cl0 = select i1 %lt0, i32 0, i32 %idx
  %cl = select i1 %ge, i32 %dim_m1, i32 %cl0
  %is_rep = icmp eq i32 %wrap, 2
  %rp_lo = add i32 %idx, %dim
  %rp_hi = sub i32 %idx, %dim
  %rp0 = select i1 %lt0, i32 %rp_lo, i32 %idx
  %rp1 = select i1 %ge, i32 %rp_hi, i32 %rp0
  %rp_lt = icmp slt i32 %rp1, 0
  %rp_gt = icmp sgt i32 %rp1, %dim_m1
  %rp2 = select i1 %rp_lt, i32 0, i32 %rp1
  %rp = select i1 %rp_gt, i32 %dim_m1, i32 %rp2
  %out_idx = select i1 %is_rep, i32 %rp, i32 %cl
  %is_blk = icmp eq i32 %wrap, 0
  %blk_oob = and i1 %is_blk, %oob
  %valid = xor i1 %blk_oob, true
  %r0 = insertvalue { i32, i1 } poison, i32 %out_idx, 0
  %r1 = insertvalue { i32, i1 } %r0, i1 %valid, 1
  ret { i32, i1 } %r1
}

; Parallel/serial Level-0 worker supporting both Float32 Linear and Compact U8 sRGB targets
define internal void @mipmap_l0_worker(i64 %y_start, i64 %y_end, i32 %tid, ptr captures(none) %ctx) nounwind {
entry:
  %p0 = getelementptr %struct.MipL0Ctx, ptr %ctx, i64 0, i32 0
  %p1 = getelementptr %struct.MipL0Ctx, ptr %ctx, i64 0, i32 1
  %p2 = getelementptr %struct.MipL0Ctx, ptr %ctx, i64 0, i32 2
  %p3 = getelementptr %struct.MipL0Ctx, ptr %ctx, i64 0, i32 3
  %p4 = getelementptr %struct.MipL0Ctx, ptr %ctx, i64 0, i32 4
  %p5 = getelementptr %struct.MipL0Ctx, ptr %ctx, i64 0, i32 5
  %p6 = getelementptr %struct.MipL0Ctx, ptr %ctx, i64 0, i32 6
  %p7 = getelementptr %struct.MipL0Ctx, ptr %ctx, i64 0, i32 7
  %p8 = getelementptr %struct.MipL0Ctx, ptr %ctx, i64 0, i32 8
  %p9 = getelementptr %struct.MipL0Ctx, ptr %ctx, i64 0, i32 9
  %p10 = getelementptr %struct.MipL0Ctx, ptr %ctx, i64 0, i32 10
  %p11 = getelementptr %struct.MipL0Ctx, ptr %ctx, i64 0, i32 11
  %p12 = getelementptr %struct.MipL0Ctx, ptr %ctx, i64 0, i32 12
  %src_img = load ptr, ptr %p0, align 8
  %src_pix = load ptr, ptr %p1, align 8
  %dst_pix = load ptr, ptr %p2, align 8
  %sw = load i32, ptr %p3, align 4
  %sh = load i32, ptr %p4, align 4
  %pw = load i32, ptr %p5, align 4
  %ph = load i32, ptr %p6, align 4
  %src_ch = load i32, ptr %p7, align 4
  %dst_ch = load i32, ptr %p8, align 4
  %fmt = load i32, ptr %p9, align 4
  %enc = load i32, ptr %p10, align 4
  %wrap = load i32, ptr %p11, align 4
  %dst_u8 = load i32, ptr %p12, align 4

  %sw64 = sext i32 %sw to i64
  %pw64 = sext i32 %pw to i64
  %sch64 = sext i32 %src_ch to i64
  %dch64 = sext i32 %dst_ch to i64
  %src_stride = mul i64 %sw64, %sch64
  %dst_stride = mul i64 %pw64, %dch64

  %eq_w = icmp eq i32 %sw, %pw
  %eq_h = icmp eq i32 %sh, %ph
  %is_direct = and i1 %eq_w, %eq_h
  %is_u8_dst = icmp ne i32 %dst_u8, 0
  br i1 %is_u8_dst, label %u8_disp, label %f32_disp

; ==================== COMPACT U8 (LINEAR / sRGB) LEVEL-0 PATH ====================
u8_disp:
  br i1 %is_direct, label %u8_dir, label %u8_res_prep

u8_dir:
  %u8_nrows = sub i64 %y_end, %y_start
  %u8_npix = mul i64 %u8_nrows, %pw64
  %u8_soff = mul i64 %y_start, %src_stride
  %u8_doff = mul i64 %y_start, %dst_stride
  %u8_sp = getelementptr i8, ptr %src_pix, i64 %u8_soff
  %u8_dp = getelementptr i8, ptr %dst_pix, i64 %u8_doff
  %u8_same_ch = icmp eq i32 %src_ch, %dst_ch
  br i1 %u8_same_ch, label %u8_dir_cpy, label %u8_dir_strip

u8_dir_cpy:
  %u8_nb = mul i64 %u8_npix, %dch64
  call void @llvm.memcpy.p0.p0.i64(ptr %u8_dp, ptr %u8_sp, i64 %u8_nb, i1 false)
  ret void

u8_dir_strip:
  ; src_ch == 4 -> dst_ch == 3 (opaque alpha stripped)
  br label %u8_strip_loop
u8_strip_loop:
  %upx = phi i64 [ 0, %u8_dir_strip ], [ %upx1, %u8_strip_body ]
  %udone = icmp sge i64 %upx, %u8_npix
  br i1 %udone, label %ret_done, label %u8_strip_body
u8_strip_body:
  %uso = shl i64 %upx, 2
  %uso1 = or i64 %uso, 1
  %uso2 = or i64 %uso, 2
  %udo = mul i64 %upx, 3
  %udo1 = add i64 %udo, 1
  %udo2 = add i64 %udo, 2
  %usp0 = getelementptr i8, ptr %u8_sp, i64 %uso
  %usp1 = getelementptr i8, ptr %u8_sp, i64 %uso1
  %usp2 = getelementptr i8, ptr %u8_sp, i64 %uso2
  %usb0 = load i8, ptr %usp0, align 1
  %usb1 = load i8, ptr %usp1, align 1
  %usb2 = load i8, ptr %usp2, align 1
  %udp0 = getelementptr i8, ptr %u8_dp, i64 %udo
  %udp1 = getelementptr i8, ptr %u8_dp, i64 %udo1
  %udp2 = getelementptr i8, ptr %u8_dp, i64 %udo2
  store i8 %usb0, ptr %udp0, align 1
  store i8 %usb1, ptr %udp1, align 1
  store i8 %usb2, ptr %udp2, align 1
  %upx1 = add i64 %upx, 1
  br label %u8_strip_loop

u8_res_prep:
  %upwf = sitofp i32 %pw to double
  %uphf = sitofp i32 %ph to double
  %uinv_pw = fdiv double 1.0, %upwf
  %uinv_ph = fdiv double 1.0, %uphf
  %u_is_oct = icmp eq i32 %wrap, 3
  %u_src4 = icmp eq i32 %src_ch, 4
  %u_is_srgb = icmp eq i32 %enc, 1
  br i1 %u_is_oct, label %u8_oct_y, label %u8_fast_init

u8_oct_y:
  %uoy = phi i64 [ %y_start, %u8_res_prep ], [ %uoy1, %u8_oct_yn ]
  %uoy_done = icmp sge i64 %uoy, %y_end
  br i1 %uoy_done, label %ret_done, label %u8_oct_yb
u8_oct_yb:
  %uoyf = sitofp i64 %uoy to double
  %uoyf5 = fadd double %uoyf, 0.5
  %uov = fmul double %uoyf5, %uinv_ph
  %uod_off = mul i64 %uoy, %dst_stride
  %uod_row = getelementptr i8, ptr %dst_pix, i64 %uod_off
  br label %u8_oct_x
u8_oct_x:
  %uox = phi i64 [ 0, %u8_oct_yb ], [ %uox1, %u8_oct_xn ]
  %uox_done = icmp sge i64 %uox, %pw64
  br i1 %uox_done, label %u8_oct_yn, label %u8_oct_xb
u8_oct_xb:
  %uoxf = sitofp i64 %uox to double
  %uoxf5 = fadd double %uoxf, 0.5
  %uou = fmul double %uoxf5, %uinv_pw
  %uod_xo = mul i64 %uox, %dch64
  %uodp = getelementptr i8, ptr %uod_row, i64 %uod_xo
  br label %u8_oct_c
u8_oct_c:
  %uoc = phi i32 [ 0, %u8_oct_xb ], [ %uoc1, %u8_oct_c ]
  %uoc64 = zext i32 %uoc to i64
  %uoval = call float @bilerp_channel_impl(ptr %src_img, double %uou, double %uov, i32 %uoc, i32 3)
  %uoc_is3 = icmp eq i32 %uoc, 3
  %uoc_a = and i1 %u_src4, %uoc_is3
  %uoc_not_a = xor i1 %uoc_a, true
  %uoc_use_srgb = and i1 %u_is_srgb, %uoc_not_a
  %uob_s = call i8 @encode_lin_to_srgb_u8(float %uoval)
  %uob_l = call i8 @encode_lin_to_u8(float %uoval)
  %uob = select i1 %uoc_use_srgb, i8 %uob_s, i8 %uob_l
  %uocp = getelementptr i8, ptr %uodp, i64 %uoc64
  store i8 %uob, ptr %uocp, align 1
  %uoc1 = add i32 %uoc, 1
  %uocm = icmp slt i32 %uoc1, %dst_ch
  br i1 %uocm, label %u8_oct_c, label %u8_oct_xn
u8_oct_xn:
  %uox1 = add i64 %uox, 1
  br label %u8_oct_x
u8_oct_yn:
  %uoy1 = add i64 %uoy, 1
  br label %u8_oct_y

u8_fast_init:
  %uswf = sitofp i32 %sw to double
  %ushf = sitofp i32 %sh to double
  %uswm1 = sub i32 %sw, 1
  %ushm1 = sub i32 %sh, 1
  br label %u8_ry_loop

u8_ry_loop:
  %ury = phi i64 [ %y_start, %u8_fast_init ], [ %ury1, %u8_ry_next ]
  %ury_done = icmp sge i64 %ury, %y_end
  br i1 %ury_done, label %ret_done, label %u8_ry_body

u8_ry_body:
  %uryf = sitofp i64 %ury to double
  %uryf5 = fadd double %uryf, 0.5
  %urv = fmul double %uryf5, %uinv_ph
  %usy_center = fmul double %urv, %ushf
  %usy0 = fsub double %usy_center, 0.5
  %usplit_y = call { i32, float } @split_texel(double %usy0)
  %uyi0 = extractvalue { i32, float } %usplit_y, 0
  %uty = extractvalue { i32, float } %usplit_y, 1
  %uyi1 = add i32 %uyi0, 1
  %ury0_r = call { i32, i1 } @mipmap_remap_1d(i32 %uyi0, i32 %sh, i32 %ushm1, i32 %wrap)
  %ury1_r = call { i32, i1 } @mipmap_remap_1d(i32 %uyi1, i32 %sh, i32 %ushm1, i32 %wrap)
  %usy0_i = extractvalue { i32, i1 } %ury0_r, 0
  %uy0_ok = extractvalue { i32, i1 } %ury0_r, 1
  %usy1_i = extractvalue { i32, i1 } %ury1_r, 0
  %uy1_ok = extractvalue { i32, i1 } %ury1_r, 1
  %usy0_64 = zext i32 %usy0_i to i64
  %usy1_64 = zext i32 %usy1_i to i64
  %urow0_b = mul i64 %usy0_64, %src_stride
  %urow1_b = mul i64 %usy1_64, %src_stride
  %urd_off = mul i64 %ury, %dst_stride
  %urd_row = getelementptr i8, ptr %dst_pix, i64 %urd_off
  br label %u8_rx_loop

u8_rx_loop:
  %urx = phi i64 [ 0, %u8_ry_body ], [ %urx1, %u8_rx_next ]
  %urx_done = icmp sge i64 %urx, %pw64
  br i1 %urx_done, label %u8_ry_next, label %u8_rx_body

u8_rx_body:
  %urxf = sitofp i64 %urx to double
  %urxf5 = fadd double %urxf, 0.5
  %uru = fmul double %urxf5, %uinv_pw
  %usx_center = fmul double %uru, %uswf
  %usx0 = fsub double %usx_center, 0.5
  %usplit_x = call { i32, float } @split_texel(double %usx0)
  %uxi0 = extractvalue { i32, float } %usplit_x, 0
  %utx = extractvalue { i32, float } %usplit_x, 1
  %uxi1 = add i32 %uxi0, 1
  %urx0_r = call { i32, i1 } @mipmap_remap_1d(i32 %uxi0, i32 %sw, i32 %uswm1, i32 %wrap)
  %urx1_r = call { i32, i1 } @mipmap_remap_1d(i32 %uxi1, i32 %sw, i32 %uswm1, i32 %wrap)
  %usx0_i = extractvalue { i32, i1 } %urx0_r, 0
  %ux0_ok = extractvalue { i32, i1 } %urx0_r, 1
  %usx1_i = extractvalue { i32, i1 } %urx1_r, 0
  %ux1_ok = extractvalue { i32, i1 } %urx1_r, 1

  %uok00 = and i1 %ux0_ok, %uy0_ok
  %uok10 = and i1 %ux1_ok, %uy0_ok
  %uok01 = and i1 %ux0_ok, %uy1_ok
  %uok11 = and i1 %ux1_ok, %uy1_ok

  %usx0_64 = zext i32 %usx0_i to i64
  %usx1_64 = zext i32 %usx1_i to i64
  %ucx0_r = mul i64 %usx0_64, %sch64
  %ucx1_r = mul i64 %usx1_64, %sch64
  %uo00_r = add i64 %urow0_b, %ucx0_r
  %uo10_r = add i64 %urow0_b, %ucx1_r
  %uo01_r = add i64 %urow1_b, %ucx0_r
  %uo11_r = add i64 %urow1_b, %ucx1_r
  %udx_off = mul i64 %urx, %dch64
  %urdp = getelementptr i8, ptr %urd_row, i64 %udx_off
  br label %u8_rc_loop

u8_rc_loop:
  %urc = phi i32 [ 0, %u8_rx_body ], [ %urc1, %u8_rc_store ]
  %urc64 = zext i32 %urc to i64
  %uco00 = add i64 %uo00_r, %urc64
  %uco10 = add i64 %uo10_r, %urc64
  %uco01 = add i64 %uo01_r, %urc64
  %uco11 = add i64 %uo11_r, %urc64
  %ucp00 = getelementptr i8, ptr %src_pix, i64 %uco00
  %ucp10 = getelementptr i8, ptr %src_pix, i64 %uco10
  %ucp01 = getelementptr i8, ptr %src_pix, i64 %uco01
  %ucp11 = getelementptr i8, ptr %src_pix, i64 %uco11
  %ucb00 = load i8, ptr %ucp00, align 1
  %ucb10 = load i8, ptr %ucp10, align 1
  %ucb01 = load i8, ptr %ucp01, align 1
  %ucb11 = load i8, ptr %ucp11, align 1
  %urc_is3 = icmp eq i32 %urc, 3
  %urc_a = and i1 %u_src4, %urc_is3
  %urc_not_a = xor i1 %urc_a, true
  %urc_use_srgb = and i1 %u_is_srgb, %urc_not_a
  br i1 %urc_use_srgb, label %u8_rc_srgb, label %u8_rc_lin

u8_rc_srgb:
  %uci00 = zext i8 %ucb00 to i64
  %uci10 = zext i8 %ucb10 to i64
  %uci01 = zext i8 %ucb01 to i64
  %uci11 = zext i8 %ucb11 to i64
  %ucl00 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %uci00
  %ucl10 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %uci10
  %ucl01 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %uci01
  %ucl11 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %uci11
  %ucv00 = load float, ptr %ucl00, align 4
  %ucv10 = load float, ptr %ucl10, align 4
  %ucv01 = load float, ptr %ucl01, align 4
  %ucv11 = load float, ptr %ucl11, align 4
  %ucv00_m = select i1 %uok00, float %ucv00, float 0.0
  %ucv10_m = select i1 %uok10, float %ucv10, float 0.0
  %ucv01_m = select i1 %uok01, float %ucv01, float 0.0
  %ucv11_m = select i1 %uok11, float %ucv11, float 0.0
  %ucv_lin = call float @bilerp_values(float %utx, float %uty, float %ucv00_m, float %ucv10_m, float %ucv01_m, float %ucv11_m)
  %uc_enc = call i8 @encode_lin_to_srgb_u8(float %ucv_lin)
  br label %u8_rc_store

u8_rc_lin:
  %uaf00 = uitofp i8 %ucb00 to float
  %uaf10 = uitofp i8 %ucb10 to float
  %uaf01 = uitofp i8 %ucb01 to float
  %uaf11 = uitofp i8 %ucb11 to float
  %uaf00_m = select i1 %uok00, float %uaf00, float 0.0
  %uaf10_m = select i1 %uok10, float %uaf10, float 0.0
  %uaf01_m = select i1 %uok01, float %uaf01, float 0.0
  %uaf11_m = select i1 %uok11, float %uaf11, float 0.0
  %uas3 = call float @bilerp_values(float %utx, float %uty, float %uaf00_m, float %uaf10_m, float %uaf01_m, float %uaf11_m)
  %uas_r = fadd float %uas3, 0.5
  %uas_i = fptosi float %uas_r to i32
  %uas_lt = icmp slt i32 %uas_i, 0
  %uas_c0 = select i1 %uas_lt, i32 0, i32 %uas_i
  %uas_gt = icmp sgt i32 %uas_c0, 255
  %uas_c = select i1 %uas_gt, i32 255, i32 %uas_c0
  %uc_a_enc = trunc i32 %uas_c to i8
  br label %u8_rc_store

u8_rc_store:
  %u8_out = phi i8 [ %uc_enc, %u8_rc_srgb ], [ %uc_a_enc, %u8_rc_lin ]
  %urdp_c = getelementptr i8, ptr %urdp, i64 %urc64
  store i8 %u8_out, ptr %urdp_c, align 1
  %urc1 = add i32 %urc, 1
  %urcm = icmp slt i32 %urc1, %dst_ch
  br i1 %urcm, label %u8_rc_loop, label %u8_rx_next

u8_rx_next:
  %urx1 = add i64 %urx, 1
  br label %u8_rx_loop

u8_ry_next:
  %ury1 = add i64 %ury, 1
  br label %u8_ry_loop

; ==================== FLOAT32 LINEAR LEVEL-0 PATH ====================
f32_disp:
  br i1 %is_direct, label %dir_prep, label %res_prep

dir_prep:
  %nrows = sub i64 %y_end, %y_start
  %npix = mul i64 %nrows, %pw64
  %src_off0 = mul i64 %y_start, %src_stride
  %dst_off0 = mul i64 %y_start, %dst_stride
  %dst_base = getelementptr float, ptr %dst_pix, i64 %dst_off0
  %same_ch = icmp eq i32 %src_ch, %dst_ch
  %df_is_f32 = icmp eq i32 %fmt, 2
  br i1 %df_is_f32, label %dir_f32, label %dir_chk_h

dir_f32:
  %sfp = getelementptr float, ptr %src_pix, i64 %src_off0
  br i1 %same_ch, label %dir_f32_cpy, label %dir_f32_strip
dir_f32_cpy:
  %nf_cpy = mul i64 %npix, %dch64
  %nb_cpy = shl i64 %nf_cpy, 2
  call void @llvm.memcpy.p0.p0.i64(ptr %dst_base, ptr %sfp, i64 %nb_cpy, i1 false)
  ret void
dir_f32_strip:
  br label %dir_f32s_loop
dir_f32s_loop:
  %fpx = phi i64 [ 0, %dir_f32_strip ], [ %fpx1, %dir_f32s_body ]
  %fdone = icmp sge i64 %fpx, %npix
  br i1 %fdone, label %ret_done, label %dir_f32s_body
dir_f32s_body:
  %fs_o = shl i64 %fpx, 2
  %fd_o = mul i64 %fpx, 3
  %fsp = getelementptr float, ptr %sfp, i64 %fs_o
  %fdp = getelementptr float, ptr %dst_base, i64 %fd_o
  %fv3 = load <3 x float>, ptr %fsp, align 4
  store <3 x float> %fv3, ptr %fdp, align 4
  %fpx1 = add i64 %fpx, 1
  br label %dir_f32s_loop

dir_chk_h:
  %df_is_h16 = icmp eq i32 %fmt, 1
  br i1 %df_is_h16, label %dir_h16, label %dir_u8_lin

dir_h16:
  %shp = getelementptr i16, ptr %src_pix, i64 %src_off0
  br i1 %same_ch, label %dir_h16_flat_init, label %dir_h16_strip
dir_h16_flat_init:
  %nh_flat = mul i64 %npix, %dch64
  br label %dir_h16_flat
dir_h16_flat:
  %hk = phi i64 [ 0, %dir_h16_flat_init ], [ %hk1, %dir_h16_flat_body ]
  %hdone = icmp sge i64 %hk, %nh_flat
  br i1 %hdone, label %ret_done, label %dir_h16_flat_body
dir_h16_flat_body:
  %hsp = getelementptr i16, ptr %shp, i64 %hk
  %hdp = getelementptr float, ptr %dst_base, i64 %hk
  %hv = load i16, ptr %hsp, align 2
  %hf = call float @lml_half_to_f32(i16 %hv)
  store float %hf, ptr %hdp, align 4
  %hk1 = add i64 %hk, 1
  br label %dir_h16_flat
dir_h16_strip:
  br label %dir_h16s_loop
dir_h16s_loop:
  %hspx = phi i64 [ 0, %dir_h16_strip ], [ %hspx1, %dir_h16s_body ]
  %hsdone = icmp sge i64 %hspx, %npix
  br i1 %hsdone, label %ret_done, label %dir_h16s_body
dir_h16s_body:
  %hs_o = shl i64 %hspx, 2
  %hd_o = mul i64 %hspx, 3
  %hs_o1 = or i64 %hs_o, 1
  %hs_o2 = or i64 %hs_o, 2
  %hd_o1 = add i64 %hd_o, 1
  %hd_o2 = add i64 %hd_o, 2
  %hsp0 = getelementptr i16, ptr %shp, i64 %hs_o
  %hsp1 = getelementptr i16, ptr %shp, i64 %hs_o1
  %hsp2 = getelementptr i16, ptr %shp, i64 %hs_o2
  %hdp0 = getelementptr float, ptr %dst_base, i64 %hd_o
  %hdp1 = getelementptr float, ptr %dst_base, i64 %hd_o1
  %hdp2 = getelementptr float, ptr %dst_base, i64 %hd_o2
  %hv0 = load i16, ptr %hsp0, align 2
  %hv1 = load i16, ptr %hsp1, align 2
  %hv2 = load i16, ptr %hsp2, align 2
  %hf0 = call float @lml_half_to_f32(i16 %hv0)
  %hf1 = call float @lml_half_to_f32(i16 %hv1)
  %hf2 = call float @lml_half_to_f32(i16 %hv2)
  store float %hf0, ptr %hdp0, align 4
  store float %hf1, ptr %hdp1, align 4
  store float %hf2, ptr %hdp2, align 4
  %hspx1 = add i64 %hspx, 1
  br label %dir_h16s_loop

dir_u8_lin:
  %sbp = getelementptr i8, ptr %src_pix, i64 %src_off0
  br i1 %same_ch, label %dir_u8l_flat_init, label %dir_u8l_strip_loop
dir_u8l_flat_init:
  %nl_flat = mul i64 %npix, %dch64
  br label %dir_u8l_flat
dir_u8l_flat:
  %lk = phi i64 [ 0, %dir_u8l_flat_init ], [ %lk1, %dir_u8l_flat_body ]
  %ldone = icmp sge i64 %lk, %nl_flat
  br i1 %ldone, label %ret_done, label %dir_u8l_flat_body
dir_u8l_flat_body:
  %lsp = getelementptr i8, ptr %sbp, i64 %lk
  %ldp = getelementptr float, ptr %dst_base, i64 %lk
  %lb = load i8, ptr %lsp, align 1
  %lbf = uitofp i8 %lb to float
  %lf = fdiv float %lbf, 255.0
  store float %lf, ptr %ldp, align 4
  %lk1 = add i64 %lk, 1
  br label %dir_u8l_flat
dir_u8l_strip_loop:
  %lspx = phi i64 [ 0, %dir_u8_lin ], [ %lspx1, %dir_u8l_strip_body ]
  %lsdone = icmp sge i64 %lspx, %npix
  br i1 %lsdone, label %ret_done, label %dir_u8l_strip_body
dir_u8l_strip_body:
  %ls_o = shl i64 %lspx, 2
  %ls_o1 = or i64 %ls_o, 1
  %ls_o2 = or i64 %ls_o, 2
  %ld_o = mul i64 %lspx, 3
  %ld_o1 = add i64 %ld_o, 1
  %ld_o2 = add i64 %ld_o, 2
  %lsp0 = getelementptr i8, ptr %sbp, i64 %ls_o
  %lsp1 = getelementptr i8, ptr %sbp, i64 %ls_o1
  %lsp2 = getelementptr i8, ptr %sbp, i64 %ls_o2
  %lsb0 = load i8, ptr %lsp0, align 1
  %lsb1 = load i8, ptr %lsp1, align 1
  %lsb2 = load i8, ptr %lsp2, align 1
  %lsf0_0 = uitofp i8 %lsb0 to float
  %lsf1_0 = uitofp i8 %lsb1 to float
  %lsf2_0 = uitofp i8 %lsb2 to float
  %lsf0 = fdiv float %lsf0_0, 255.0
  %lsf1 = fdiv float %lsf1_0, 255.0
  %lsf2 = fdiv float %lsf2_0, 255.0
  %ldp0 = getelementptr float, ptr %dst_base, i64 %ld_o
  %ldp1 = getelementptr float, ptr %dst_base, i64 %ld_o1
  %ldp2 = getelementptr float, ptr %dst_base, i64 %ld_o2
  store float %lsf0, ptr %ldp0, align 4
  store float %lsf1, ptr %ldp1, align 4
  store float %lsf2, ptr %ldp2, align 4
  %lspx1 = add i64 %lspx, 1
  br label %dir_u8l_strip_loop

res_prep:
  %pwf = sitofp i32 %pw to double
  %phf = sitofp i32 %ph to double
  %inv_pw = fdiv double 1.0, %pwf
  %inv_ph = fdiv double 1.0, %phf
  %is_oct = icmp eq i32 %wrap, 3
  br i1 %is_oct, label %oct_y_loop, label %res_fast_init

oct_y_loop:
  %oy = phi i64 [ %y_start, %res_prep ], [ %oy1, %oct_y_next ]
  %oy_done = icmp sge i64 %oy, %y_end
  br i1 %oy_done, label %ret_done, label %oct_y_body
oct_y_body:
  %oyf = sitofp i64 %oy to double
  %oyf5 = fadd double %oyf, 0.5
  %ov = fmul double %oyf5, %inv_ph
  %od_row_off = mul i64 %oy, %dst_stride
  %od_row = getelementptr float, ptr %dst_pix, i64 %od_row_off
  br label %oct_x_loop
oct_x_loop:
  %ox = phi i64 [ 0, %oct_y_body ], [ %ox1, %oct_x_next ]
  %ox_done = icmp sge i64 %ox, %pw64
  br i1 %ox_done, label %oct_y_next, label %oct_x_body
oct_x_body:
  %oxf = sitofp i64 %ox to double
  %oxf5 = fadd double %oxf, 0.5
  %ou = fmul double %oxf5, %inv_pw
  %od_x_off = mul i64 %ox, %dch64
  %odp = getelementptr float, ptr %od_row, i64 %od_x_off
  br label %oct_c_loop
oct_c_loop:
  %oc = phi i32 [ 0, %oct_x_body ], [ %oc1, %oct_c_loop ]
  %oc64 = zext i32 %oc to i64
  %oval = call float @bilerp_channel_impl(ptr %src_img, double %ou, double %ov, i32 %oc, i32 3)
  %ocp = getelementptr float, ptr %odp, i64 %oc64
  store float %oval, ptr %ocp, align 4
  %oc1 = add i32 %oc, 1
  %ocm = icmp slt i32 %oc1, %dst_ch
  br i1 %ocm, label %oct_c_loop, label %oct_x_next
oct_x_next:
  %ox1 = add i64 %ox, 1
  br label %oct_x_loop
oct_y_next:
  %oy1 = add i64 %oy, 1
  br label %oct_y_loop

res_fast_init:
  %swf = sitofp i32 %sw to double
  %shf = sitofp i32 %sh to double
  %swm1 = sub i32 %sw, 1
  %shm1 = sub i32 %sh, 1
  %rf_is_f32 = icmp eq i32 %fmt, 2
  %rf_is_h16 = icmp eq i32 %fmt, 1
  br label %res_y_loop

res_y_loop:
  %ry = phi i64 [ %y_start, %res_fast_init ], [ %ry1, %res_y_next ]
  %ry_done = icmp sge i64 %ry, %y_end
  br i1 %ry_done, label %ret_done, label %res_y_body

res_y_body:
  %ryf = sitofp i64 %ry to double
  %ryf5 = fadd double %ryf, 0.5
  %rv = fmul double %ryf5, %inv_ph
  %sy_center = fmul double %rv, %shf
  %sy0 = fsub double %sy_center, 0.5
  %split_y = call { i32, float } @split_texel(double %sy0)
  %yi0 = extractvalue { i32, float } %split_y, 0
  %ty = extractvalue { i32, float } %split_y, 1
  %yi1 = add i32 %yi0, 1
  %ry0_r = call { i32, i1 } @mipmap_remap_1d(i32 %yi0, i32 %sh, i32 %shm1, i32 %wrap)
  %ry1_r = call { i32, i1 } @mipmap_remap_1d(i32 %yi1, i32 %sh, i32 %shm1, i32 %wrap)
  %sy0_i = extractvalue { i32, i1 } %ry0_r, 0
  %y0_ok = extractvalue { i32, i1 } %ry0_r, 1
  %sy1_i = extractvalue { i32, i1 } %ry1_r, 0
  %y1_ok = extractvalue { i32, i1 } %ry1_r, 1
  %sy0_64 = zext i32 %sy0_i to i64
  %sy1_64 = zext i32 %sy1_i to i64
  %row0_base = mul i64 %sy0_64, %src_stride
  %row1_base = mul i64 %sy1_64, %src_stride
  %rd_row_off = mul i64 %ry, %dst_stride
  %rd_row = getelementptr float, ptr %dst_pix, i64 %rd_row_off
  br label %res_x_loop

res_x_loop:
  %rx = phi i64 [ 0, %res_y_body ], [ %rx1, %res_x_next ]
  %rx_done = icmp sge i64 %rx, %pw64
  br i1 %rx_done, label %res_y_next, label %res_x_body

res_x_body:
  %rxf = sitofp i64 %rx to double
  %rxf5 = fadd double %rxf, 0.5
  %ru = fmul double %rxf5, %inv_pw
  %sx_center = fmul double %ru, %swf
  %sx0 = fsub double %sx_center, 0.5
  %split_x = call { i32, float } @split_texel(double %sx0)
  %xi0 = extractvalue { i32, float } %split_x, 0
  %tx = extractvalue { i32, float } %split_x, 1
  %xi1 = add i32 %xi0, 1
  %rx0_r = call { i32, i1 } @mipmap_remap_1d(i32 %xi0, i32 %sw, i32 %swm1, i32 %wrap)
  %rx1_r = call { i32, i1 } @mipmap_remap_1d(i32 %xi1, i32 %sw, i32 %swm1, i32 %wrap)
  %sx0_i = extractvalue { i32, i1 } %rx0_r, 0
  %x0_ok = extractvalue { i32, i1 } %rx0_r, 1
  %sx1_i = extractvalue { i32, i1 } %rx1_r, 0
  %x1_ok = extractvalue { i32, i1 } %rx1_r, 1

  %ok00 = and i1 %x0_ok, %y0_ok
  %ok10 = and i1 %x1_ok, %y0_ok
  %ok01 = and i1 %x0_ok, %y1_ok
  %ok11 = and i1 %x1_ok, %y1_ok

  %sx0_64 = zext i32 %sx0_i to i64
  %sx1_64 = zext i32 %sx1_i to i64
  %cx0 = mul i64 %sx0_64, %sch64
  %cx1 = mul i64 %sx1_64, %sch64
  %o00 = add i64 %row0_base, %cx0
  %o10 = add i64 %row0_base, %cx1
  %o01 = add i64 %row1_base, %cx0
  %o11 = add i64 %row1_base, %cx1
  %dx_off = mul i64 %rx, %dch64
  %rdp = getelementptr float, ptr %rd_row, i64 %dx_off

  br i1 %rf_is_f32, label %res_f32_loop, label %res_chk_h

res_chk_h:
  br i1 %rf_is_h16, label %res_h16_loop, label %res_u8_loop

res_u8_loop:
  %uc = phi i32 [ 0, %res_chk_h ], [ %uc1, %res_u8_loop ]
  %uc64 = zext i32 %uc to i64
  %uo00 = add i64 %o00, %uc64
  %uo10 = add i64 %o10, %uc64
  %uo01 = add i64 %o01, %uc64
  %uo11 = add i64 %o11, %uc64
  %up00 = getelementptr i8, ptr %src_pix, i64 %uo00
  %up10 = getelementptr i8, ptr %src_pix, i64 %uo10
  %up01 = getelementptr i8, ptr %src_pix, i64 %uo01
  %up11 = getelementptr i8, ptr %src_pix, i64 %uo11
  %ub00 = load i8, ptr %up00, align 1
  %ub10 = load i8, ptr %up10, align 1
  %ub01 = load i8, ptr %up01, align 1
  %ub11 = load i8, ptr %up11, align 1
  %lf00 = uitofp i8 %ub00 to float
  %lf10 = uitofp i8 %ub10 to float
  %lf01 = uitofp i8 %ub01 to float
  %lf11 = uitofp i8 %ub11 to float
  %lf00_m = select i1 %ok00, float %lf00, float 0.0
  %lf10_m = select i1 %ok10, float %lf10, float 0.0
  %lf01_m = select i1 %ok01, float %lf01, float 0.0
  %lf11_m = select i1 %ok11, float %lf11, float 0.0
  %ls3 = call float @bilerp_values(float %tx, float %ty, float %lf00_m, float %lf10_m, float %lf01_m, float %lf11_m)
  %uv_lin = fdiv float %ls3, 255.0
  %udp_c = getelementptr float, ptr %rdp, i64 %uc64
  store float %uv_lin, ptr %udp_c, align 4
  %uc1 = add i32 %uc, 1
  %ucm = icmp slt i32 %uc1, %dst_ch
  br i1 %ucm, label %res_u8_loop, label %res_x_next

res_h16_loop:
  %hc = phi i32 [ 0, %res_chk_h ], [ %hc1, %res_h16_loop ]
  %hc64 = zext i32 %hc to i64
  %ho00 = add i64 %o00, %hc64
  %ho10 = add i64 %o10, %hc64
  %ho01 = add i64 %o01, %hc64
  %ho11 = add i64 %o11, %hc64
  %hp00 = getelementptr i16, ptr %src_pix, i64 %ho00
  %hp10 = getelementptr i16, ptr %src_pix, i64 %ho10
  %hp01 = getelementptr i16, ptr %src_pix, i64 %ho01
  %hp11 = getelementptr i16, ptr %src_pix, i64 %ho11
  %hb00 = load i16, ptr %hp00, align 2
  %hb10 = load i16, ptr %hp10, align 2
  %hb01 = load i16, ptr %hp01, align 2
  %hb11 = load i16, ptr %hp11, align 2
  %hv00_r = call float @lml_half_to_f32(i16 %hb00)
  %hv10_r = call float @lml_half_to_f32(i16 %hb10)
  %hv01_r = call float @lml_half_to_f32(i16 %hb01)
  %hv11_r = call float @lml_half_to_f32(i16 %hb11)
  %hv00 = select i1 %ok00, float %hv00_r, float 0.0
  %hv10 = select i1 %ok10, float %hv10_r, float 0.0
  %hv01 = select i1 %ok01, float %hv01_r, float 0.0
  %hv11 = select i1 %ok11, float %hv11_r, float 0.0
  %hval = call float @bilerp_values(float %tx, float %ty, float %hv00, float %hv10, float %hv01, float %hv11)
  %hdp_c = getelementptr float, ptr %rdp, i64 %hc64
  store float %hval, ptr %hdp_c, align 4
  %hc1 = add i32 %hc, 1
  %hcm = icmp slt i32 %hc1, %dst_ch
  br i1 %hcm, label %res_h16_loop, label %res_x_next

res_f32_loop:
  %fc = phi i32 [ 0, %res_x_body ], [ %fc1, %res_f32_loop ]
  %fc64 = zext i32 %fc to i64
  %fo00 = add i64 %o00, %fc64
  %fo10 = add i64 %o10, %fc64
  %fo01 = add i64 %o01, %fc64
  %fo11 = add i64 %o11, %fc64
  %fp00 = getelementptr float, ptr %src_pix, i64 %fo00
  %fp10 = getelementptr float, ptr %src_pix, i64 %fo10
  %fp01 = getelementptr float, ptr %src_pix, i64 %fo01
  %fp11 = getelementptr float, ptr %src_pix, i64 %fo11
  %fv00_r = load float, ptr %fp00, align 4
  %fv10_r = load float, ptr %fp10, align 4
  %fv01_r = load float, ptr %fp01, align 4
  %fv11_r = load float, ptr %fp11, align 4
  %fv00 = select i1 %ok00, float %fv00_r, float 0.0
  %fv10 = select i1 %ok10, float %fv10_r, float 0.0
  %fv01 = select i1 %ok01, float %fv01_r, float 0.0
  %fv11 = select i1 %ok11, float %fv11_r, float 0.0
  %fval = call float @bilerp_values(float %tx, float %ty, float %fv00, float %fv10, float %fv01, float %fv11)
  %fdp_c = getelementptr float, ptr %rdp, i64 %fc64
  store float %fval, ptr %fdp_c, align 4
  %fc1 = add i32 %fc, 1
  %fcm = icmp slt i32 %fc1, %dst_ch
  br i1 %fcm, label %res_f32_loop, label %res_x_next

res_x_next:
  %rx1 = add i64 %rx, 1
  br label %res_x_loop

res_y_next:
  %ry1 = add i64 %ry, 1
  br label %res_y_loop

ret_done:
  ret void
}

; Parallel/serial pyramid 2x2 box downsample worker (Float32 Linear & Compact U8 Linear/sRGB)
define internal void @mipmap_pyr_worker(i64 %y_start, i64 %y_end, i32 %tid, ptr captures(none) %ctx) nounwind {
entry:
  %p0 = getelementptr %struct.MipPyrCtx, ptr %ctx, i64 0, i32 0
  %p1 = getelementptr %struct.MipPyrCtx, ptr %ctx, i64 0, i32 1
  %p2 = getelementptr %struct.MipPyrCtx, ptr %ctx, i64 0, i32 2
  %p3 = getelementptr %struct.MipPyrCtx, ptr %ctx, i64 0, i32 3
  %p4 = getelementptr %struct.MipPyrCtx, ptr %ctx, i64 0, i32 4
  %p6 = getelementptr %struct.MipPyrCtx, ptr %ctx, i64 0, i32 6
  %p7 = getelementptr %struct.MipPyrCtx, ptr %ctx, i64 0, i32 7
  %prev_pix = load ptr, ptr %p0, align 8
  %cur_pix = load ptr, ptr %p1, align 8
  %prev_w = load i32, ptr %p2, align 4
  %prev_h = load i32, ptr %p3, align 4
  %cur_w = load i32, ptr %p4, align 4
  %ch = load i32, ptr %p6, align 4
  %pyr_mode = load i32, ptr %p7, align 4

  %pw64 = sext i32 %prev_w to i64
  %cw64 = sext i32 %cur_w to i64
  %ch64 = sext i32 %ch to i64
  %prev_stride = mul i64 %pw64, %ch64
  %cur_stride = mul i64 %cw64, %ch64
  %has_x1 = icmp sgt i32 %prev_w, 1
  %dx_step = select i1 %has_x1, i64 %ch64, i64 0
  %has_y1 = icmp sgt i32 %prev_h, 1
  %dy_step = select i1 %has_y1, i64 %prev_stride, i64 0
  %wide = icmp eq i32 %pyr_mode, 0
  %sequential = icmp eq i32 %pyr_mode, 3
  %is_f32 = or i1 %wide, %sequential
  br i1 %is_f32, label %y_loop, label %chk_u8_mode

chk_u8_mode:
  %is_u8_lin = icmp eq i32 %pyr_mode, 1
  br i1 %is_u8_lin, label %u8l_y_loop, label %u8_y_loop

; ---- Compact U8 Linear 2x2 Box Filter: exact floor((a+b+c+d)/4 + 0.5) = (a+b+c+d+2) >> 2 ----
u8l_y_loop:
  %ulyy = phi i64 [ %y_start, %chk_u8_mode ], [ %ulyy1, %u8l_y_next ]
  %ulydone = icmp sge i64 %ulyy, %y_end
  br i1 %ulydone, label %done, label %u8l_y_body
u8l_y_body:
  %ulsy0 = shl i64 %ulyy, 1
  %ulr0_off = mul i64 %ulsy0, %prev_stride
  %ulr1_off = add i64 %ulr0_off, %dy_step
  %uld_off = mul i64 %ulyy, %cur_stride
  %ulrow0 = getelementptr i8, ptr %prev_pix, i64 %ulr0_off
  %ulrow1 = getelementptr i8, ptr %prev_pix, i64 %ulr1_off
  %uldrow = getelementptr i8, ptr %cur_pix, i64 %uld_off
  br label %u8l_x_loop
u8l_x_loop:
  %ulxx = phi i64 [ 0, %u8l_y_body ], [ %ulxx1, %u8l_x_next ]
  %ulxdone = icmp sge i64 %ulxx, %cw64
  br i1 %ulxdone, label %u8l_y_next, label %u8l_x_body
u8l_x_body:
  %ulsx0 = shl i64 %ulxx, 1
  %ulsx0_off = mul i64 %ulsx0, %ch64
  %ulsx1_off = add i64 %ulsx0_off, %dx_step
  %uldx_off = mul i64 %ulxx, %ch64
  %ulp00 = getelementptr i8, ptr %ulrow0, i64 %ulsx0_off
  %ulp10 = getelementptr i8, ptr %ulrow0, i64 %ulsx1_off
  %ulp01 = getelementptr i8, ptr %ulrow1, i64 %ulsx0_off
  %ulp11 = getelementptr i8, ptr %ulrow1, i64 %ulsx1_off
  %uldp = getelementptr i8, ptr %uldrow, i64 %uldx_off
  br label %u8l_c_loop
u8l_c_loop:
  %ulc = phi i64 [ 0, %u8l_x_body ], [ %ulc1, %u8l_c_loop ]
  %ulq00 = getelementptr i8, ptr %ulp00, i64 %ulc
  %ulq10 = getelementptr i8, ptr %ulp10, i64 %ulc
  %ulq01 = getelementptr i8, ptr %ulp01, i64 %ulc
  %ulq11 = getelementptr i8, ptr %ulp11, i64 %ulc
  %ulb00 = load i8, ptr %ulq00, align 1
  %ulb10 = load i8, ptr %ulq10, align 1
  %ulb01 = load i8, ptr %ulq01, align 1
  %ulb11 = load i8, ptr %ulq11, align 1
  %uli00 = zext i8 %ulb00 to i32
  %uli10 = zext i8 %ulb10 to i32
  %uli01 = zext i8 %ulb01 to i32
  %uli11 = zext i8 %ulb11 to i32
  %uls0 = add i32 %uli00, %uli10
  %uls1 = add i32 %uli01, %uli11
  %uls2 = add i32 %uls0, %uls1
  %uls3 = add i32 %uls2, 2
  %ul_avg = lshr i32 %uls3, 2
  %ul_out = trunc i32 %ul_avg to i8
  %ulqd = getelementptr i8, ptr %uldp, i64 %ulc
  store i8 %ul_out, ptr %ulqd, align 1
  %ulc1 = add i64 %ulc, 1
  %ulcm = icmp slt i64 %ulc1, %ch64
  br i1 %ulcm, label %u8l_c_loop, label %u8l_x_next
u8l_x_next:
  %ulxx1 = add i64 %ulxx, 1
  br label %u8l_x_loop
u8l_y_next:
  %ulyy1 = add i64 %ulyy, 1
  br label %u8l_y_loop

; ---- Compact U8 sRGB 2x2 Linear-Space Box Filter ----
u8_y_loop:
  %uyy = phi i64 [ %y_start, %chk_u8_mode ], [ %uyy1, %u8_y_next ]
  %uydone = icmp sge i64 %uyy, %y_end
  br i1 %uydone, label %done, label %u8_y_body
u8_y_body:
  %usy0 = shl i64 %uyy, 1
  %ur0_off = mul i64 %usy0, %prev_stride
  %ur1_off = add i64 %ur0_off, %dy_step
  %ud_off = mul i64 %uyy, %cur_stride
  %urow0 = getelementptr i8, ptr %prev_pix, i64 %ur0_off
  %urow1 = getelementptr i8, ptr %prev_pix, i64 %ur1_off
  %udrow = getelementptr i8, ptr %cur_pix, i64 %ud_off
  %is_ch4 = icmp eq i32 %ch, 4
  br label %u8_x_loop
u8_x_loop:
  %uxx = phi i64 [ 0, %u8_y_body ], [ %uxx1, %u8_x_next ]
  %uxdone = icmp sge i64 %uxx, %cw64
  br i1 %uxdone, label %u8_y_next, label %u8_x_body
u8_x_body:
  %usx0 = shl i64 %uxx, 1
  %usx0_off = mul i64 %usx0, %ch64
  %usx1_off = add i64 %usx0_off, %dx_step
  %udx_off = mul i64 %uxx, %ch64
  %up00 = getelementptr i8, ptr %urow0, i64 %usx0_off
  %up10 = getelementptr i8, ptr %urow0, i64 %usx1_off
  %up01 = getelementptr i8, ptr %urow1, i64 %usx0_off
  %up11 = getelementptr i8, ptr %urow1, i64 %usx1_off
  %udp = getelementptr i8, ptr %udrow, i64 %udx_off
  br label %u8_c_loop
u8_c_loop:
  %uc = phi i64 [ 0, %u8_x_body ], [ %uc1, %u8_c_store ]
  %uq00 = getelementptr i8, ptr %up00, i64 %uc
  %uq10 = getelementptr i8, ptr %up10, i64 %uc
  %uq01 = getelementptr i8, ptr %up01, i64 %uc
  %uq11 = getelementptr i8, ptr %up11, i64 %uc
  %ub00 = load i8, ptr %uq00, align 1
  %ub10 = load i8, ptr %uq10, align 1
  %ub01 = load i8, ptr %uq01, align 1
  %ub11 = load i8, ptr %uq11, align 1
  %uc_is3 = icmp eq i64 %uc, 3
  %uc_alpha = and i1 %is_ch4, %uc_is3
  br i1 %uc_alpha, label %u8_c_alpha, label %u8_c_srgb
u8_c_alpha:
  %ia00 = zext i8 %ub00 to i32
  %ia10 = zext i8 %ub10 to i32
  %ia01 = zext i8 %ub01 to i32
  %ia11 = zext i8 %ub11 to i32
  %ias0 = add i32 %ia00, %ia10
  %ias1 = add i32 %ia01, %ia11
  %ias2 = add i32 %ias0, %ias1
  %ias3 = add i32 %ias2, 2
  %ia_avg = lshr i32 %ias3, 2
  %ub_alpha = trunc i32 %ia_avg to i8
  br label %u8_c_store
u8_c_srgb:
  %ui00 = zext i8 %ub00 to i64
  %ui10 = zext i8 %ub10 to i64
  %ui01 = zext i8 %ub01 to i64
  %ui11 = zext i8 %ub11 to i64
  %ul00 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %ui00
  %ul10 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %ui10
  %ul01 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %ui01
  %ul11 = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %ui11
  %ua00 = load float, ptr %ul00, align 4
  %ua10 = load float, ptr %ul10, align 4
  %ua01 = load float, ptr %ul01, align 4
  %ua11 = load float, ptr %ul11, align 4
  %uad00 = fpext float %ua00 to double
  %uad01 = fpext float %ua01 to double
  %uad10 = fpext float %ua10 to double
  %uad11 = fpext float %ua11 to double
  %us01 = fadd double %uad00, %uad10
  %us23 = fadd double %uad01, %uad11
  %usall = fadd double %us01, %us23
  %uavg_d = fmul double %usall, 0.25
  %uavg = fptrunc double %uavg_d to float
  %ub_srgb = call i8 @encode_lin_to_srgb_u8(float %uavg)
  br label %u8_c_store
u8_c_store:
  %ub_out = phi i8 [ %ub_alpha, %u8_c_alpha ], [ %ub_srgb, %u8_c_srgb ]
  %uqd = getelementptr i8, ptr %udp, i64 %uc
  store i8 %ub_out, ptr %uqd, align 1
  %uc1 = add i64 %uc, 1
  %ucm = icmp slt i64 %uc1, %ch64
  br i1 %ucm, label %u8_c_loop, label %u8_x_next
u8_x_next:
  %uxx1 = add i64 %uxx, 1
  br label %u8_x_loop
u8_y_next:
  %uyy1 = add i64 %uyy, 1
  br label %u8_y_loop

; ---- Float32 Linear 2x2 Box Filter ----
y_loop:
  %yy = phi i64 [ %y_start, %entry ], [ %yy1, %y_next ]
  %ydone = icmp sge i64 %yy, %y_end
  br i1 %ydone, label %done, label %y_body
y_body:
  %sy0 = shl i64 %yy, 1
  %r0_off = mul i64 %sy0, %prev_stride
  %r1_off = add i64 %r0_off, %dy_step
  %d_off = mul i64 %yy, %cur_stride
  %row0 = getelementptr float, ptr %prev_pix, i64 %r0_off
  %row1 = getelementptr float, ptr %prev_pix, i64 %r1_off
  %drow = getelementptr float, ptr %cur_pix, i64 %d_off
  br label %x_loop
x_loop:
  %xx = phi i64 [ 0, %y_body ], [ %xx1, %x_next ]
  %xdone = icmp sge i64 %xx, %cw64
  br i1 %xdone, label %y_next, label %x_body
x_body:
  %sx0 = shl i64 %xx, 1
  %sx0_off = mul i64 %sx0, %ch64
  %sx1_off = add i64 %sx0_off, %dx_step
  %dx_off = mul i64 %xx, %ch64
  %p00 = getelementptr float, ptr %row0, i64 %sx0_off
  %p10 = getelementptr float, ptr %row0, i64 %sx1_off
  %p01 = getelementptr float, ptr %row1, i64 %sx0_off
  %p11 = getelementptr float, ptr %row1, i64 %sx1_off
  %dp = getelementptr float, ptr %drow, i64 %dx_off
  br label %c_loop
c_loop:
  %c = phi i64 [ 0, %x_body ], [ %c1, %c_loop ]
  %q00 = getelementptr float, ptr %p00, i64 %c
  %q10 = getelementptr float, ptr %p10, i64 %c
  %q01 = getelementptr float, ptr %p01, i64 %c
  %q11 = getelementptr float, ptr %p11, i64 %c
  %qd = getelementptr float, ptr %dp, i64 %c
  %a00 = load float, ptr %q00, align 4
  %a10 = load float, ptr %q10, align 4
  %a01 = load float, ptr %q01, align 4
  %a11 = load float, ptr %q11, align 4
  %ad00 = fpext float %a00 to double
  %ad01 = fpext float %a01 to double
  %ad10 = fpext float %a10 to double
  %ad11 = fpext float %a11 to double
  %s01 = fadd double %ad00, %ad10
  %s23 = fadd double %ad01, %ad11
  %sall = fadd double %s01, %s23
  %avg_d = fmul double %sall, 0.25
  %avg_wide = fptrunc double %avg_d to float
  ; Image::GeneratePyramid: left-to-right, not a pairwise sum.
  %ab = fadd float %a00, %a10
  %abc = fadd float %ab, %a01
  %abcd = fadd float %abc, %a11
  %avg_f32 = fmul float %abcd, 0.25
  %avg = select i1 %sequential, float %avg_f32, float %avg_wide
  store float %avg, ptr %qd, align 4
  %c1 = add i64 %c, 1
  %cm = icmp slt i64 %c1, %ch64
  br i1 %cm, label %c_loop, label %x_next
x_next:
  %xx1 = add i64 %xx, 1
  br label %x_loop
y_next:
  %yy1 = add i64 %yy, 1
  br label %y_loop

done:
  ret void
}

; ============================================================================
; Public MIPMap Init / Free
; ============================================================================

; API: Build an owned chain from the borrowed image. Select wrap, filter and anisotropy; on success destroy with `lml_mipmap_free`.
define dso_local i32 @lml_mipmap_init(ptr %mm, ptr %src, i32 %wrap, i32 %filter_mode, float %max_aniso) nounwind {
entry:
  %r = call i32 @lml_mipmap_build_linear(ptr %mm, ptr %src, i32 %wrap, i32 %filter_mode, float %max_aniso, i1 false)
  ret i32 %r
}

; Internal bridge for resize.ll. The mode travels with the job, never a global.
define hidden i32 @lml_mipmap_build_linear(ptr %mm, ptr %src, i32 %wrap, i32 %filter_mode, float %max_aniso, i1 %sequential) nounwind {
entry:
  %l0_ctx = alloca %struct.MipL0Ctx, align 8
  %pyr_ctx = alloca %struct.MipPyrCtx, align 8
  %mm_null = icmp eq ptr %mm, null
  br i1 %mm_null, label %fail, label %zero_mm

zero_mm:
  call void @llvm.memset.p0.i8.i64(ptr %mm, i8 0, i64 24, i1 false)
  %valid_code = call i32 @lml_img_validate(ptr %src)
  %valid = icmp ne i32 %valid_code, 0
  br i1 %valid, label %load_src, label %fail
load_src:
  %sp0 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 0
  %sp1 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 1
  %sp2 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 2
  %sp3 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 3
  %sp4 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 4
  %sp5 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 5
  %sp6 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 6
  %sw = load i32, ptr %sp0, align 4
  %sh = load i32, ptr %sp1, align 4
  %ch = load i32, ptr %sp2, align 4
  %sfmt = load i32, ptr %sp3, align 4
  %senc = load i32, ptr %sp4, align 4
  %scs = load i32, ptr %sp5, align 4
  %spix = load ptr, ptr %sp6, align 8
  %sw_ok = icmp sle i32 %sw, 1073741824
  %sh_ok = icmp sle i32 %sh, 1073741824
  %ch_ok = icmp sle i32 %ch, 64
  %size_ok = and i1 %sw_ok, %sh_ok
  %dims_ok = and i1 %size_ok, %ch_ok
  br i1 %dims_ok, label %calc_p2, label %fail

calc_p2:
  %pw = call i32 @round_up_pow2(i32 %sw)
  %ph = call i32 @round_up_pow2(i32 %sh)
  %pw_ok = icmp sgt i32 %pw, 0
  %ph_ok = icmp sgt i32 %ph, 0
  %pw64 = sext i32 %pw to i64
  %ph64 = sext i32 %ph to i64
  %pwh64 = mul i64 %pw64, %ph64
  %pwh_ok = icmp sle i64 %pwh64, 1073741824 ; <= 2^30 pixels
  %p_ok0 = and i1 %pw_ok, %ph_ok
  %p_ok = and i1 %p_ok0, %pwh_ok
  br i1 %p_ok, label %chk_strip_alpha, label %fail

; Strip redundant all-opaque alpha on 4-channel images
chk_strip_alpha:
  %is_ch4 = icmp eq i32 %ch, 4
  br i1 %is_ch4, label %alpha_scan_init, label %cnt_init

alpha_scan_init:
  %sw64_a = sext i32 %sw to i64
  %sh64_a = sext i32 %sh to i64
  %swh64 = mul i64 %sw64_a, %sh64_a
  %is_f_a = icmp eq i32 %sfmt, 2
  br i1 %is_f_a, label %as_f32_loop, label %as_chk_h

as_chk_h:
  %is_h_a = icmp eq i32 %sfmt, 1
  br i1 %is_h_a, label %as_f16_loop, label %as_u8_loop

as_u8_loop:
  %ai_u = phi i64 [ 0, %as_chk_h ], [ %ai_u1, %as_u8_next ]
  %ad_u = icmp sge i64 %ai_u, %swh64
  br i1 %ad_u, label %alpha_all_one, label %as_u8_body
as_u8_body:
  %ao_u0 = shl i64 %ai_u, 2
  %ao_u = or i64 %ao_u0, 3
  %ap_u = getelementptr i8, ptr %spix, i64 %ao_u
  %av_u = load i8, ptr %ap_u, align 1
  %ane_u = icmp ne i8 %av_u, -1
  br i1 %ane_u, label %alpha_keep4, label %as_u8_next
as_u8_next:
  %ai_u1 = add i64 %ai_u, 1
  br label %as_u8_loop

as_f16_loop:
  %ai_h = phi i64 [ 0, %as_chk_h ], [ %ai_h1, %as_f16_next ]
  %ad_h = icmp sge i64 %ai_h, %swh64
  br i1 %ad_h, label %alpha_all_one, label %as_f16_body
as_f16_body:
  %ao_h0 = shl i64 %ai_h, 2
  %ao_h = or i64 %ao_h0, 3
  %ap_h = getelementptr i16, ptr %spix, i64 %ao_h
  %av_h = load i16, ptr %ap_h, align 2
  %ane_h = icmp ne i16 %av_h, 15360 ; 0x3C00 = Half(1.0)
  br i1 %ane_h, label %alpha_keep4, label %as_f16_next
as_f16_next:
  %ai_h1 = add i64 %ai_h, 1
  br label %as_f16_loop

as_f32_loop:
  %ai_f = phi i64 [ 0, %alpha_scan_init ], [ %ai_f1, %as_f32_next ]
  %ad_f = icmp sge i64 %ai_f, %swh64
  br i1 %ad_f, label %alpha_all_one, label %as_f32_body
as_f32_body:
  %ao_f0 = shl i64 %ai_f, 2
  %ao_f = or i64 %ao_f0, 3
  %ap_f = getelementptr float, ptr %spix, i64 %ao_f
  %av_f = load float, ptr %ap_f, align 4
  %ane_f = fcmp une float %av_f, 1.0
  br i1 %ane_f, label %alpha_keep4, label %as_f32_next
as_f32_next:
  %ai_f1 = add i64 %ai_f, 1
  br label %as_f32_loop

alpha_all_one:
  br label %cnt_init
alpha_keep4:
  br label %cnt_init

cnt_init:
  %dst_ch = phi i32 [ %ch, %chk_strip_alpha ], [ 3, %alpha_all_one ], [ 4, %alpha_keep4 ]
  %stripped_alpha = phi i1 [ false, %chk_strip_alpha ], [ true, %alpha_all_one ], [ false, %alpha_keep4 ]
  %scs_marked = or i32 %scs, 1073741824 ; bit 30 preserves 4-ch opaque-alpha semantics for scalar queries
  %lvl_cs = select i1 %stripped_alpha, i32 %scs_marked, i32 %scs
  ; Use compact U8 pyramid for all 8-bit sources (fmt == 0: both Linear enc==0 and sRGB enc==1)
  %s_is_u8 = icmp eq i32 %sfmt, 0
  %s_is_srgb = icmp eq i32 %senc, 1
  %u8_flag = zext i1 %s_is_u8 to i32
  %lvl_fmt = select i1 %s_is_u8, i32 0, i32 2
  %u8_enc = select i1 %s_is_srgb, i32 1, i32 0
  %lvl_enc = select i1 %s_is_u8, i32 %u8_enc, i32 0
  %u8_pmode = select i1 %s_is_srgb, i32 2, i32 1
  %linear_mode = select i1 %sequential, i32 3, i32 0
  %pyr_mode = select i1 %s_is_u8, i32 %u8_pmode, i32 %linear_mode

  ; Build full MIP pyramid for all filter modes (Point/Bilinear/Trilinear/EWA)
  %gt = icmp sgt i32 %pw, %ph
  %max_d = select i1 %gt, i32 %pw, i32 %ph
  br label %cnt_lvl

cnt_lvl:
  %d = phi i32 [ %max_d, %cnt_init ], [ %d1, %cnt_lvl ]
  %nl_c = phi i32 [ 1, %cnt_init ], [ %nl1, %cnt_lvl ]
  %gt1 = icmp sgt i32 %d, 1
  %d1 = lshr i32 %d, 1
  %nl1 = add i32 %nl_c, 1
  br i1 %gt1, label %cnt_lvl, label %alloc_lvls

alloc_lvls:
  %nl = phi i32 [ %nl_c, %cnt_lvl ]
  %nl64 = sext i32 %nl to i64
  %arr_bytes = mul i64 %nl64, 40 ; sizeof(%struct.LmlImage) = 40
  %lvls = call ptr @lml_alloc_zero(i64 %arr_bytes)
  %lvls_null = icmp eq ptr %lvls, null
  br i1 %lvls_null, label %fail, label %init_l0

init_l0:
  %ok0 = call i32 @lml_img_init(ptr %lvls, i32 %pw, i32 %ph, i32 %dst_ch, i32 %lvl_fmt, i32 %lvl_enc)
  %ok0_b = icmp ne i32 %ok0, 0
  br i1 %ok0_b, label %l0_start, label %fail_free_arr

l0_start:
  %l0_p5 = getelementptr %struct.LmlImage, ptr %lvls, i64 0, i32 5
  store i32 %lvl_cs, ptr %l0_p5, align 4
  %l0_p6 = getelementptr %struct.LmlImage, ptr %lvls, i64 0, i32 6
  %l0_pix = load ptr, ptr %l0_p6, align 8
  %lc0 = getelementptr %struct.MipL0Ctx, ptr %l0_ctx, i64 0, i32 0
  %lc1 = getelementptr %struct.MipL0Ctx, ptr %l0_ctx, i64 0, i32 1
  %lc2 = getelementptr %struct.MipL0Ctx, ptr %l0_ctx, i64 0, i32 2
  %lc3 = getelementptr %struct.MipL0Ctx, ptr %l0_ctx, i64 0, i32 3
  %lc4 = getelementptr %struct.MipL0Ctx, ptr %l0_ctx, i64 0, i32 4
  %lc5 = getelementptr %struct.MipL0Ctx, ptr %l0_ctx, i64 0, i32 5
  %lc6 = getelementptr %struct.MipL0Ctx, ptr %l0_ctx, i64 0, i32 6
  %lc7 = getelementptr %struct.MipL0Ctx, ptr %l0_ctx, i64 0, i32 7
  %lc8 = getelementptr %struct.MipL0Ctx, ptr %l0_ctx, i64 0, i32 8
  %lc9 = getelementptr %struct.MipL0Ctx, ptr %l0_ctx, i64 0, i32 9
  %lc10 = getelementptr %struct.MipL0Ctx, ptr %l0_ctx, i64 0, i32 10
  %lc11 = getelementptr %struct.MipL0Ctx, ptr %l0_ctx, i64 0, i32 11
  %lc12 = getelementptr %struct.MipL0Ctx, ptr %l0_ctx, i64 0, i32 12
  store ptr %src, ptr %lc0, align 8
  store ptr %spix, ptr %lc1, align 8
  store ptr %l0_pix, ptr %lc2, align 8
  store i32 %sw, ptr %lc3, align 4
  store i32 %sh, ptr %lc4, align 4
  store i32 %pw, ptr %lc5, align 4
  store i32 %ph, ptr %lc6, align 4
  store i32 %ch, ptr %lc7, align 4
  store i32 %dst_ch, ptr %lc8, align 4
  store i32 %sfmt, ptr %lc9, align 4
  store i32 %lvl_enc, ptr %lc10, align 4
  store i32 %wrap, ptr %lc11, align 4
  store i32 %u8_flag, ptr %lc12, align 4

  %nt = call i32 @lml_imgproc_num_threads()
  %par_t = icmp sgt i32 %nt, 1
  %l0_big = icmp sge i64 %pwh64, 65536
  %l0_rows2 = icmp sge i64 %ph64, 2
  %l0_p0 = and i1 %par_t, %l0_big
  %l0_par = and i1 %l0_p0, %l0_rows2
  br i1 %l0_par, label %l0_run_par, label %l0_run_ser

l0_run_par:
  %l0_ck0 = lshr i64 %ph64, 5
  %l0_ck_lo = icmp slt i64 %l0_ck0, 1
  %l0_ck1 = select i1 %l0_ck_lo, i64 1, i64 %l0_ck0
  %l0_ck_hi = icmp sgt i64 %l0_ck1, 16
  %l0_chunk = select i1 %l0_ck_hi, i64 16, i64 %l0_ck1
  call void @lml_imgproc_parallel_for(i64 0, i64 %ph64, i64 %l0_chunk, ptr @mipmap_l0_worker, ptr %l0_ctx)
  br label %build_pyr

l0_run_ser:
  call void @mipmap_l0_worker(i64 0, i64 %ph64, i32 0, ptr %l0_ctx)
  br label %build_pyr

build_pyr:
  %has_more = icmp sgt i32 %nl, 1
  br i1 %has_more, label %pyr_loop, label %finish

pyr_loop:
  %lv = phi i32 [ 1, %build_pyr ], [ %lv1, %pyr_next ]
  %pm1 = sub i32 %lv, 1
  %pm1_64 = sext i32 %pm1 to i64
  %lv64 = sext i32 %lv to i64
  %prev_img = getelementptr %struct.LmlImage, ptr %lvls, i64 %pm1_64
  %cur_img = getelementptr %struct.LmlImage, ptr %lvls, i64 %lv64
  %pp0 = getelementptr %struct.LmlImage, ptr %prev_img, i64 0, i32 0
  %pp1 = getelementptr %struct.LmlImage, ptr %prev_img, i64 0, i32 1
  %pp6 = getelementptr %struct.LmlImage, ptr %prev_img, i64 0, i32 6
  %prev_w = load i32, ptr %pp0, align 4
  %prev_h = load i32, ptr %pp1, align 4
  %prev_pix = load ptr, ptr %pp6, align 8
  %hw0 = lshr i32 %prev_w, 1
  %hh0 = lshr i32 %prev_h, 1
  %cw_z = icmp eq i32 %hw0, 0
  %ch_z = icmp eq i32 %hh0, 0
  %cur_w = select i1 %cw_z, i32 1, i32 %hw0
  %cur_h = select i1 %ch_z, i32 1, i32 %hh0
  %ok_lv = call i32 @lml_img_init(ptr %cur_img, i32 %cur_w, i32 %cur_h, i32 %dst_ch, i32 %lvl_fmt, i32 %lvl_enc)
  %ok_lv_b = icmp ne i32 %ok_lv, 0
  br i1 %ok_lv_b, label %py_run, label %fail_free_lvls

py_run:
  %cp5 = getelementptr %struct.LmlImage, ptr %cur_img, i64 0, i32 5
  store i32 %lvl_cs, ptr %cp5, align 4
  %cp6 = getelementptr %struct.LmlImage, ptr %cur_img, i64 0, i32 6
  %cur_pix = load ptr, ptr %cp6, align 8
  %pc0 = getelementptr %struct.MipPyrCtx, ptr %pyr_ctx, i64 0, i32 0
  %pc1 = getelementptr %struct.MipPyrCtx, ptr %pyr_ctx, i64 0, i32 1
  %pc2 = getelementptr %struct.MipPyrCtx, ptr %pyr_ctx, i64 0, i32 2
  %pc3 = getelementptr %struct.MipPyrCtx, ptr %pyr_ctx, i64 0, i32 3
  %pc4 = getelementptr %struct.MipPyrCtx, ptr %pyr_ctx, i64 0, i32 4
  %pc5 = getelementptr %struct.MipPyrCtx, ptr %pyr_ctx, i64 0, i32 5
  %pc6 = getelementptr %struct.MipPyrCtx, ptr %pyr_ctx, i64 0, i32 6
  %pc7 = getelementptr %struct.MipPyrCtx, ptr %pyr_ctx, i64 0, i32 7
  store ptr %prev_pix, ptr %pc0, align 8
  store ptr %cur_pix, ptr %pc1, align 8
  store i32 %prev_w, ptr %pc2, align 4
  store i32 %prev_h, ptr %pc3, align 4
  store i32 %cur_w, ptr %pc4, align 4
  store i32 %cur_h, ptr %pc5, align 4
  store i32 %dst_ch, ptr %pc6, align 4
  store i32 %pyr_mode, ptr %pc7, align 4

  %cw64 = sext i32 %cur_w to i64
  %ch64 = sext i32 %cur_h to i64
  %cwh64 = mul i64 %cw64, %ch64
  %py_big = icmp sge i64 %cwh64, 65536
  %py_rows2 = icmp sge i64 %ch64, 2
  %py_p0 = and i1 %par_t, %py_big
  %py_par = and i1 %py_p0, %py_rows2
  br i1 %py_par, label %py_run_par, label %py_run_ser

py_run_par:
  %py_ck0 = lshr i64 %ch64, 5
  %py_ck_lo = icmp slt i64 %py_ck0, 1
  %py_ck1 = select i1 %py_ck_lo, i64 1, i64 %py_ck0
  %py_ck_hi = icmp sgt i64 %py_ck1, 16
  %py_chunk = select i1 %py_ck_hi, i64 16, i64 %py_ck1
  call void @lml_imgproc_parallel_for(i64 0, i64 %ch64, i64 %py_chunk, ptr @mipmap_pyr_worker, ptr %pyr_ctx)
  br label %pyr_next

py_run_ser:
  call void @mipmap_pyr_worker(i64 0, i64 %ch64, i32 0, ptr %pyr_ctx)
  br label %pyr_next

pyr_next:
  %lv1 = add i32 %lv, 1
  %lmore = icmp slt i32 %lv1, %nl
  br i1 %lmore, label %pyr_loop, label %finish

finish:
  %m0 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 0
  %m1 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 1
  %m2 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 2
  %m3 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 3
  %m4 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 4
  store i32 %nl, ptr %m0, align 4
  store i32 %wrap, ptr %m1, align 4
  store i32 %filter_mode, ptr %m2, align 4
  store float %max_aniso, ptr %m3, align 4
  store ptr %lvls, ptr %m4, align 8
  ret i32 1

fail_free_lvls:
  br label %fl_loop
fl_loop:
  %fi = phi i32 [ 0, %fail_free_lvls ], [ %fi1, %fl_step ]
  %fdone = icmp sge i32 %fi, %lv
  br i1 %fdone, label %fail_free_arr, label %fl_step
fl_step:
  %fi64 = sext i32 %fi to i64
  %fim = getelementptr %struct.LmlImage, ptr %lvls, i64 %fi64
  call void @lml_img_free(ptr %fim)
  %fi1 = add i32 %fi, 1
  br label %fl_loop
fail_free_arr:
  call void @lml_free(ptr %lvls)
  br label %fail
fail:
  ret i32 0
}

; API: Release the chain after all readers finish. Invalidates level views; the original input image remains caller-owned.
define dso_local void @lml_mipmap_free(ptr %mm) nounwind {
entry:
  %mm_null = icmp eq ptr %mm, null
  br i1 %mm_null, label %done, label %chk_lvls
chk_lvls:
  %m0 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 0
  %m4 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 4
  %nl = load i32, ptr %m0, align 4
  %lvls = load ptr, ptr %m4, align 8
  %has = icmp ne ptr %lvls, null
  br i1 %has, label %chk_nl, label %done
chk_nl:
  %nl_pos = icmp sgt i32 %nl, 0
  br i1 %nl_pos, label %loop, label %free_arr
loop:
  %i = phi i32 [ 0, %chk_nl ], [ %i1, %loop ]
  %i64 = sext i32 %i to i64
  %im = getelementptr %struct.LmlImage, ptr %lvls, i64 %i64
  call void @lml_img_free(ptr %im)
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, %nl
  br i1 %more, label %loop, label %free_arr
free_arr:
  call void @lml_free(ptr %lvls)
  store ptr null, ptr %m4, align 8
  store i32 0, ptr %m0, align 4
  br label %done
done:
  ret void
}

; ============================================================================
; EWA (Elliptically Weighted Average) Single-Level Filtering (RGB & Channel)
; ============================================================================

; Common Jacobian in level-zero texels, including rectangular pyramids.
%Jacobian = type { double, double, double, double, double, double }
; Symmetric covariance (ss, st, tt) in UV space and minor length in texels.
%EwaFootprint = type { double, double, double, float }
; Level, center, inverse quadratic coefficients and inclusive search bounds.
%EwaBox = type { i32, double, double, float, float, float, i32, i32, i32, i32 }

define internal %Jacobian @texel_jacobian(ptr captures(none) %lvls, float %dsdx, float %dtdx, float %dsdy, float %dtdy) nounwind memory(read) alwaysinline {
entry:
  %hp = getelementptr %struct.LmlImage, ptr %lvls, i64 0, i32 1
  %w = load i32, ptr %lvls, align 4
  %h = load i32, ptr %hp, align 4
  %wd = sitofp i32 %w to double
  %hd = sitofp i32 %h to double
  %sx = fpext float %dsdx to double
  %tx = fpext float %dtdx to double
  %sy = fpext float %dsdy to double
  %ty = fpext float %dtdy to double
  %a = fmul double %sx, %wd
  %b = fmul double %tx, %hd
  %c = fmul double %sy, %wd
  %d = fmul double %ty, %hd
  %j0 = insertvalue %Jacobian poison, double %a, 0
  %j1 = insertvalue %Jacobian %j0, double %b, 1
  %j2 = insertvalue %Jacobian %j1, double %c, 2
  %j3 = insertvalue %Jacobian %j2, double %d, 3
  %j4 = insertvalue %Jacobian %j3, double %wd, 4
  %j5 = insertvalue %Jacobian %j4, double %hd, 5
  ret %Jacobian %j5
}

; Preserve the 2x maximum-component policy. The level-zero threshold of
; one texel now corresponds to 2^-(n_levels-1) along the longer axis.
define internal float @mipmap_lod(ptr captures(none) %lvls, float %dsdx, float %dtdx, float %dsdy, float %dtdy) nounwind memory(read) {
entry:
  %j = call %Jacobian @texel_jacobian(ptr %lvls, float %dsdx, float %dtdx, float %dsdy, float %dtdy)
  %a = extractvalue %Jacobian %j, 0
  %b = extractvalue %Jacobian %j, 1
  %c = extractvalue %Jacobian %j, 2
  %d = extractvalue %Jacobian %j, 3
  %ax = call double @llvm.fabs.f64(double %a)
  %ay = call double @llvm.fabs.f64(double %b)
  %bx = call double @llvm.fabs.f64(double %c)
  %by = call double @llvm.fabs.f64(double %d)
  %gt1 = fcmp ogt double %ax, %ay
  %m1 = select i1 %gt1, double %ax, double %ay
  %gt2 = fcmp ogt double %bx, %by
  %m2 = select i1 %gt2, double %bx, double %by
  %gt3 = fcmp ogt double %m1, %m2
  %max = select i1 %gt3, double %m1, double %m2
  %tiny = fcmp ule double %max, 0.5
  br i1 %tiny, label %zero, label %calc
zero:
  ret float 0.0
calc:
  %width = fmul double %max, 2.0
  %wf = fptrunc double %width to float
  %lod = call float @lml_log2f(float %wf)
  ret float %lod
}

; Eigenvalues of J J^T are squared axis lengths. Clamp by adding the
; missing variance along the minor eigenspace, even for rank-one J.
define internal %EwaFootprint @ewa_footprint(ptr captures(none) %lvls, float %max_aniso, float %dsdx, float %dtdx, float %dsdy, float %dtdy) nounwind memory(read) alwaysinline {
entry:
  %j = call %Jacobian @texel_jacobian(ptr %lvls, float %dsdx, float %dtdx, float %dsdy, float %dtdy)
  %a = extractvalue %Jacobian %j, 0
  %b = extractvalue %Jacobian %j, 1
  %c = extractvalue %Jacobian %j, 2
  %d = extractvalue %Jacobian %j, 3
  %w = extractvalue %Jacobian %j, 4
  %h = extractvalue %Jacobian %j, 5
  %aa = fmul double %a, %a
  %bb = fmul double %b, %b
  %cc = fmul double %c, %c
  %dd = fmul double %d, %d
  %ab = fmul double %a, %b
  %cd = fmul double %c, %d
  %xx = fadd double %aa, %cc
  %yy = fadd double %bb, %dd
  %xy = fadd double %ab, %cd
  %trace = fadd double %xx, %yy
  %positive = call i1 @llvm.is.fpclass.f64(double %trace, i32 384)
  br i1 %positive, label %axes, label %zero
zero:
  ret %EwaFootprint zeroinitializer
axes:
  %diff = fsub double %xx, %yy
  %diff2 = fmul double %diff, %diff
  %xy2 = fmul double %xy, %xy
  %four = fmul double %xy2, 4.0
  %disc = fadd double %diff2, %four
  %gap = call double @llvm.sqrt.f64(double %disc)
  %plus = fadd double %trace, %gap
  %minus = fsub double %trace, %gap
  %major2 = fmul double %plus, 0.5
  %minor2 = fmul double %minus, 0.5
  %ok = fcmp oge float %max_aniso, 1.0
  %lo = select i1 %ok, float %max_aniso, float 1.0
  %hi = fcmp ogt float %lo, 64.0
  %an = select i1 %hi, float 64.0, float %lo
  %an_d = fpext float %an to double
  %an2 = fmul double %an_d, %an_d
  %limit = fdiv double %major2, %an2
  %clamp = fcmp olt double %minor2, %limit
  br i1 %clamp, label %widen, label %normalize
widen:
  ; P_minor = (major^2 I - J J^T) / gap. A strict clamp implies gap > 0.
  %delta = fsub double %limit, %minor2
  %k = fdiv double %delta, %gap
  %px = fsub double %major2, %xx
  %py = fsub double %major2, %yy
  %dx = fmul double %k, %px
  %dy = fmul double %k, %py
  %mix = fsub double 1.0, %k
  %xx1 = fadd double %xx, %dx
  %yy1 = fadd double %yy, %dy
  %xy1 = fmul double %xy, %mix
  br label %normalize
normalize:
  %vx = phi double [ %xx, %axes ], [ %xx1, %widen ]
  %vy = phi double [ %yy, %axes ], [ %yy1, %widen ]
  %cov = phi double [ %xy, %axes ], [ %xy1, %widen ]
  %min2 = phi double [ %minor2, %axes ], [ %limit, %widen ]
  %minor = call double @llvm.sqrt.f64(double %min2)
  %len = fptrunc double %minor to float
  %ww = fmul double %w, %w
  %hh = fmul double %h, %h
  %wh = fmul double %w, %h
  %ss = fdiv double %vx, %ww
  %st = fdiv double %cov, %wh
  %tt = fdiv double %vy, %hh
  %r0 = insertvalue %EwaFootprint poison, double %ss, 0
  %r1 = insertvalue %EwaFootprint %r0, double %st, 1
  %r2 = insertvalue %EwaFootprint %r1, double %tt, 2
  %r3 = insertvalue %EwaFootprint %r2, float %len, 3
  ret %EwaFootprint %r3
}

declare hidden double @lml_ewa_clamp_axis(double, double) nounwind memory(none)

; Reproject the clamped covariance at each candidate level. The diagonal
; of the covariance plus the unit reconstruction filter gives squared radii.
define internal %EwaBox @ewa_box(ptr captures(none) %lvls, i32 %nl, i32 %start, float %s, float %t, %EwaFootprint %fp, i32 %wrap) nounwind memory(read) {
entry:
  %ss = extractvalue %EwaFootprint %fp, 0
  %st = extractvalue %EwaFootprint %fp, 1
  %tt = extractvalue %EwaFootprint %fp, 2
  %sd = fpext float %s to double
  %td = fpext float %t to double
  %clamp = icmp eq i32 %wrap, 1
  %axis_wrap = select i1 %clamp, i32 0, i32 %wrap
  %u = call double @wrap_axis(double %sd, i32 %axis_wrap)
  %v = call double @wrap_axis(double %td, i32 %axis_wrap)
  br label %attempt
attempt:
  %level = phi i32 [ %start, %entry ], [ %next, %coarser ]
  %li = zext i32 %level to i64
  %img = getelementptr %struct.LmlImage, ptr %lvls, i64 %li
  %hp = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %wi = load i32, ptr %img, align 4
  %hi = load i32, ptr %hp, align 4
  %w = sitofp i32 %wi to double
  %h = sitofp i32 %hi to double
  br i1 %clamp, label %bound, label %scale
bound:
  %cx = call double @lml_ewa_clamp_axis(double %u, double %w)
  %cy = call double @lml_ewa_clamp_axis(double %v, double %h)
  br label %center
scale:
  %px = fmul double %u, %w
  %py = fmul double %v, %h
  br label %center
center:
  %x = phi double [ %cx, %bound ], [ %px, %scale ]
  %y = phi double [ %cy, %bound ], [ %py, %scale ]
  %sx = fsub double %x, 0.5
  %ty = fsub double %y, 0.5
  %ww = fmul double %w, %w
  %hh = fmul double %h, %h
  %wh = fmul double %w, %h
  %vx = fmul double %ss, %ww
  %vy = fmul double %tt, %hh
  %cov = fmul double %st, %wh
  %xx = fadd double %vx, 1.0
  %yy = fadd double %vy, 1.0
  %du = call double @llvm.sqrt.f64(double %xx)
  %dv = call double @llvm.sqrt.f64(double %yy)
  %sf0 = fsub double %sx, %du
  %sf1 = fadd double %sx, %du
  %tf0 = fsub double %ty, %dv
  %tf1 = fadd double %ty, %dv
  %a = fcmp oge double %sf0, -1073741824.0
  %b = fcmp ole double %sf1, 1073741824.0
  %c = fcmp oge double %tf0, -1073741824.0
  %d = fcmp ole double %tf1, 1073741824.0
  %ab = and i1 %a, %b
  %cd = and i1 %c, %d
  %safe = and i1 %ab, %cd
  br i1 %safe, label %bounds, label %coarser
bounds:
  %sneg = fneg double %sf0
  %slo = call { i32, float } @split_texel(double %sneg)
  %shi = call { i32, float } @split_texel(double %sf1)
  %sinv = extractvalue { i32, float } %slo, 0
  %s0 = sub i32 0, %sinv
  %s1 = extractvalue { i32, float } %shi, 0
  %s0_64 = sext i32 %s0 to i64
  %s1_64 = sext i32 %s1 to i64
  %span_s = sub i64 %s1_64, %s0_64
  ; Unsigned comparison rejects negative spans too.
  %ok_s = icmp ule i64 %span_s, 64
  %tneg = fneg double %tf0
  %tlo = call { i32, float } @split_texel(double %tneg)
  %thi = call { i32, float } @split_texel(double %tf1)
  %tinv = extractvalue { i32, float } %tlo, 0
  %t0 = sub i32 0, %tinv
  %t1 = extractvalue { i32, float } %thi, 0
  %t0_64 = sext i32 %t0 to i64
  %t1_64 = sext i32 %t1 to i64
  %span_t = sub i64 %t1_64, %t0_64
  ; Unsigned comparison rejects negative spans too.
  %ok_t = icmp ule i64 %span_t, 64
  %fits = and i1 %ok_s, %ok_t
  br i1 %fits, label %inverse, label %coarser
coarser:
  %next = add i32 %level, 1
  %more = icmp slt i32 %next, %nl
  br i1 %more, label %attempt, label %exhausted
exhausted:
  ; No finite search box fits even at 1x1. Signal the terminal case.
  ret %EwaBox { i32 -1, double 0.0, double 0.0, float 0.0, float 0.0, float 0.0, i32 0, i32 0, i32 0, i32 0 }
inverse:
  %prod = fmul double %xx, %yy
  %sq = fmul double %cov, %cov
  %det = fsub double %prod, %sq
  %cross = fmul double %cov, -2.0
  %ad = fdiv double %yy, %det
  %bd = fdiv double %cross, %det
  %cd2 = fdiv double %xx, %det
  %A = fptrunc double %ad to float
  %B = fptrunc double %bd to float
  %C = fptrunc double %cd2 to float
  %b0 = insertvalue %EwaBox poison, i32 %level, 0
  %b1 = insertvalue %EwaBox %b0, double %sx, 1
  %b2 = insertvalue %EwaBox %b1, double %ty, 2
  %b3 = insertvalue %EwaBox %b2, float %A, 3
  %b4 = insertvalue %EwaBox %b3, float %B, 4
  %b5 = insertvalue %EwaBox %b4, float %C, 5
  %b6 = insertvalue %EwaBox %b5, i32 %s0, 6
  %b7 = insertvalue %EwaBox %b6, i32 %s1, 7
  %b8 = insertvalue %EwaBox %b7, i32 %t0, 8
  %b9 = insertvalue %EwaBox %b8, i32 %t1, 9
  ret %EwaBox %b9
}

; If even the 1x1 level exceeds the search budget, all remapped
; taps have the same value except under Black wrap. There only (0,0)
; contributes. Approximate the denominator by integrating the LUT
; over the ellipse: pi * mean(lut[0..126]) * sqrt(det).
define internal double @ewa_terminal_weight(float %s, float %t, i32 %wrap, %EwaFootprint %fp) nounwind memory(read) {
entry:
  %sd = fpext float %s to double
  %td = fpext float %t to double
  %sf = call i1 @llvm.is.fpclass.f64(double %sd, i32 504)
  %tf = call i1 @llvm.is.fpclass.f64(double %td, i32 504)
  %finite = and i1 %sf, %tf
  br i1 %finite, label %check, label %zero
check:
  %black = icmp eq i32 %wrap, 0
  br i1 %black, label %ellipse, label %full
full:
  ret double 1.0
ellipse:
  %x = fsub double %sd, 0.5
  %y = fsub double %td, 0.5
  %ss = extractvalue %EwaFootprint %fp, 0
  %st = extractvalue %EwaFootprint %fp, 1
  %tt = extractvalue %EwaFootprint %fp, 2
  %xx = fadd double %ss, 1.0
  %yy = fadd double %tt, 1.0
  %prod = fmul double %xx, %yy
  %sq = fmul double %st, %st
  %det = fsub double %prod, %sq
  %x2 = fmul double %x, %x
  %y2 = fmul double %y, %y
  %xy = fmul double %x, %y
  %a = fmul double %x2, %yy
  %c = fmul double %y2, %xx
  %b = fmul double %xy, %st
  %cross = fmul double %b, 2.0
  %sum = fadd double %a, %c
  %num = fsub double %sum, %cross
  %r2 = fdiv double %num, %det
  %inside = fcmp olt double %r2, 1.0
  br i1 %inside, label %weight, label %zero
weight:
  %positive = fcmp ogt double %r2, 0.0
  %r = select i1 %positive, double %r2, double 0.0
  %scaled = fmul double %r, 127.0
  %i = fptoui double %scaled to i64
  %p = getelementptr [128 x float], ptr @g_ewa_lut, i64 0, i64 %i
  %w = load float, ptr %p, align 4
  %wd = fpext float %w to double
  %area = call double @llvm.sqrt.f64(double %det)
  %den = fmul double %area, 0.9437664771768348
  %result = fdiv double %wd, %den
  ret double %result
zero:
  ret double 0.0
}

define internal double @ewa_add(double %acc, double %weight, float %sample) nounwind memory(none) alwaysinline {
entry:
  %d = fpext float %sample to double
  %term = fmul double %weight, %d
  %sum = fadd double %acc, %term
  ret double %sum
}

define internal { float, float, float } @mipmap_ewa_level_rgb(ptr %lvls, i32 %nl, i32 %start, float %s, float %t, %EwaFootprint %fp_ewa, i32 %wrap) nounwind memory(read) {
entry:
  %box = call %EwaBox @ewa_box(ptr %lvls, i32 %nl, i32 %start, float %s, float %t, %EwaFootprint %fp_ewa, i32 %wrap)
  %level = extractvalue %EwaBox %box, 0
  %sx = extractvalue %EwaBox %box, 1
  %ty = extractvalue %EwaBox %box, 2
  %A = extractvalue %EwaBox %box, 3
  %B = extractvalue %EwaBox %box, 4
  %C = extractvalue %EwaBox %box, 5
  %s0 = extractvalue %EwaBox %box, 6
  %s1 = extractvalue %EwaBox %box, 7
  %t0 = extractvalue %EwaBox %box, 8
  %t1 = extractvalue %EwaBox %box, 9
  %exhausted = icmp slt i32 %level, 0
  %last = sub i32 %nl, 1
  %selected = select i1 %exhausted, i32 %last, i32 %level
  %idx = zext i32 %selected to i64
  %img = getelementptr %struct.LmlImage, ptr %lvls, i64 %idx
  %valid_code = call i32 @lml_img_validate(ptr %img)
  %valid = icmp ne i32 %valid_code, 0
  br i1 %valid, label %check_budget, label %invalid
check_budget:
  br i1 %exhausted, label %terminal, label %ewa_init
terminal:
  %factor = call double @ewa_terminal_weight(float %s, float %t, i32 %wrap, %EwaFootprint %fp_ewa)
  %channels_p = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %channels = load i32, ptr %channels_p, align 4
  %gray = icmp eq i32 %channels, 1
  %cg = select i1 %gray, i32 0, i32 1
  %cb = select i1 %gray, i32 0, i32 2
  %only_r = call float @lml_img_get_channel(ptr %img, i32 0, i32 0, i32 0, i32 %wrap)
  %only_rd = fpext float %only_r to double
  %weighted_r = fmul double %only_rd, %factor
  %result_r = fptrunc double %weighted_r to float
  %only_g = call float @lml_img_get_channel(ptr %img, i32 0, i32 0, i32 %cg, i32 %wrap)
  %only_gd = fpext float %only_g to double
  %weighted_g = fmul double %only_gd, %factor
  %result_g = fptrunc double %weighted_g to float
  %only_b = call float @lml_img_get_channel(ptr %img, i32 0, i32 0, i32 %cb, i32 %wrap)
  %only_bd = fpext float %only_b to double
  %weighted_b = fmul double %only_bd, %factor
  %result_b = fptrunc double %weighted_b to float
  %result = call { float, float, float } @make_rgb(float %result_r, float %result_g, float %result_b)
  ret { float, float, float } %result
invalid:
  ret { float, float, float } zeroinitializer

ewa_init:
  %p0 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %w = load i32, ptr %p0, align 4
  %h = load i32, ptr %p1, align 4
  %ch = load i32, ptr %p2, align 4
  %is_gray = icmp eq i32 %ch, 1
  %ef3 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 3
  %ef4 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 4
  %ef6 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 6
  %efmt = load i32, ptr %ef3, align 4
  %eenc = load i32, ptr %ef4, align 4
  %epix = load ptr, ptr %ef6, align 8
  %ewm1 = sub i32 %w, 1
  %ehm1 = sub i32 %h, 1
  %ewp2 = and i32 %w, %ewm1
  %ehp2 = and i32 %h, %ehm1
  %ef_ok2 = icmp eq i32 %wrap, 2
  %ef_ok3 = icmp sge i32 %ch, 3
  %ef_ok4 = icmp ne ptr %epix, null
  %ef_ok5 = icmp eq i32 %ewp2, 0
  %ef_ok6 = icmp eq i32 %ehp2, 0
  %ea1 = and i1 %ef_ok2, %ef_ok3
  %ea2 = and i1 %ef_ok4, %ef_ok5
  %ea12 = and i1 %ea1, %ea2
  %base_fast = and i1 %ea12, %ef_ok6
  br i1 %base_fast, label %chk_ewa_fmt, label %t_loop

chk_ewa_fmt:
  %ef_f32 = icmp eq i32 %efmt, 2
  %ef_lin = icmp eq i32 %eenc, 0
  %ewa_f32 = and i1 %ef_f32, %ef_lin
  br i1 %ewa_f32, label %fast_ewa_prep, label %chk_ewa_u8

chk_ewa_u8:
  %ef_u8 = icmp eq i32 %efmt, 0
  br i1 %ef_u8, label %chk_ewa_u8_enc, label %t_loop

chk_ewa_u8_enc:
  %ef_srgb = icmp eq i32 %eenc, 1
  br i1 %ef_srgb, label %u8_ewa_prep, label %u8l_ewa_prep

; ---- Fast Float32 Linear Repeat EWA ----
fast_ewa_prep:
  %ew64 = zext i32 %w to i64
  %ech64 = zext i32 %ch to i64
  %estride = mul i64 %ew64, %ech64
  br label %ft_loop

ft_loop:
  %fit = phi i32 [ %t0, %fast_ewa_prep ], [ %fit1, %ft_next ]
  %fsr_t = phi double [ 0.0, %fast_ewa_prep ], [ %fsr_s, %ft_next ]
  %fsg_t = phi double [ 0.0, %fast_ewa_prep ], [ %fsg_s, %ft_next ]
  %fsb_t = phi double [ 0.0, %fast_ewa_prep ], [ %fsb_s, %ft_next ]
  %fsw_t = phi double [ 0.0, %fast_ewa_prep ], [ %fsw_s, %ft_next ]
  %ftdone = icmp sgt i32 %fit, %t1
  br i1 %ftdone, label %ewa_done, label %ft_body

ft_body:
  %fitf = sitofp i32 %fit to double
  %ftt_d = fsub double %fitf, %ty
  %ftt = fptrunc double %ftt_d to float
  %fCtt2 = fmul float %C, %ftt
  %fCtt2_v = fmul float %fCtt2, %ftt
  %fBtt = fmul float %B, %ftt
  %fiy = and i32 %fit, %ehm1
  %fiy64 = zext i32 %fiy to i64
  %frow_off = mul i64 %fiy64, %estride
  %frow_ptr = getelementptr float, ptr %epix, i64 %frow_off
  br label %fs_loop

fs_loop:
  %fis = phi i32 [ %s0, %ft_body ], [ %fis1, %fs_next ]
  %fsr_s = phi double [ %fsr_t, %ft_body ], [ %fsr_n, %fs_next ]
  %fsg_s = phi double [ %fsg_t, %ft_body ], [ %fsg_n, %fs_next ]
  %fsb_s = phi double [ %fsb_t, %ft_body ], [ %fsb_n, %fs_next ]
  %fsw_s = phi double [ %fsw_t, %ft_body ], [ %fsw_n, %fs_next ]
  %fsdone = icmp sgt i32 %fis, %s1
  br i1 %fsdone, label %ft_next, label %fs_body

fs_body:
  %fisf = sitofp i32 %fis to double
  %fss_d = fsub double %fisf, %sx
  %fss = fptrunc double %fss_d to float
  %fAss = fmul float %A, %fss
  %fr2_0 = call float @llvm.fmuladd.f32(float %fAss, float %fss, float %fCtt2_v)
  %fr2 = call float @llvm.fmuladd.f32(float %fBtt, float %fss, float %fr2_0)
  %fin_e = fcmp olt float %fr2, 1.0
  br i1 %fin_e, label %fs_acc, label %fs_next

fs_acc:
  %fr2_p = fcmp ogt float %fr2, 0.0
  %fr2_c = select i1 %fr2_p, float %fr2, float 0.0
  %flut_f = fmul float %fr2_c, 127.0
  %flut_i0 = fptosi float %flut_f to i32
  %flut_gt = icmp sgt i32 %flut_i0, 127
  %flut_i = select i1 %flut_gt, i32 127, i32 %flut_i0
  %flut64 = zext i32 %flut_i to i64
  %flut_p = getelementptr [128 x float], ptr @g_ewa_lut, i64 0, i64 %flut64
  %fwt_f = load float, ptr %flut_p, align 4
  %fwt = fpext float %fwt_f to double
  %fix = and i32 %fis, %ewm1
  %fix64 = zext i32 %fix to i64
  %fpoff = mul i64 %fix64, %ech64
  %fp = getelementptr float, ptr %frow_ptr, i64 %fpoff
  %fvr = load float, ptr %fp, align 4
  %fp1 = getelementptr float, ptr %fp, i64 1
  %fp2 = getelementptr float, ptr %fp, i64 2
  %fvg = load float, ptr %fp1, align 4
  %fvb = load float, ptr %fp2, align 4
  %fsr_c = call double @ewa_add(double %fsr_s, double %fwt, float %fvr)
  %fsg_c = call double @ewa_add(double %fsg_s, double %fwt, float %fvg)
  %fsb_c = call double @ewa_add(double %fsb_s, double %fwt, float %fvb)
  %fsw_c = fadd double %fsw_s, %fwt
  br label %fs_next

fs_next:
  %fsr_n = phi double [ %fsr_s, %fs_body ], [ %fsr_c, %fs_acc ]
  %fsg_n = phi double [ %fsg_s, %fs_body ], [ %fsg_c, %fs_acc ]
  %fsb_n = phi double [ %fsb_s, %fs_body ], [ %fsb_c, %fs_acc ]
  %fsw_n = phi double [ %fsw_s, %fs_body ], [ %fsw_c, %fs_acc ]
  %fis1 = add i32 %fis, 1
  br label %fs_loop

ft_next:
  %fit1 = add i32 %fit, 1
  br label %ft_loop

; ---- Fast Compact U8 sRGB Repeat EWA (1-cycle LUT load, 4x smaller footprint!) ----
u8_ewa_prep:
  %uew64 = zext i32 %w to i64
  %uech64 = zext i32 %ch to i64
  %uestride = mul i64 %uew64, %uech64
  br label %ut_loop

ut_loop:
  %uit = phi i32 [ %t0, %u8_ewa_prep ], [ %uit1, %ut_next ]
  %usr_t = phi double [ 0.0, %u8_ewa_prep ], [ %usr_s, %ut_next ]
  %usg_t = phi double [ 0.0, %u8_ewa_prep ], [ %usg_s, %ut_next ]
  %usb_t = phi double [ 0.0, %u8_ewa_prep ], [ %usb_s, %ut_next ]
  %usw_t = phi double [ 0.0, %u8_ewa_prep ], [ %usw_s, %ut_next ]
  %utdone = icmp sgt i32 %uit, %t1
  br i1 %utdone, label %ewa_done, label %ut_body

ut_body:
  %uitf = sitofp i32 %uit to double
  %utt_d = fsub double %uitf, %ty
  %utt = fptrunc double %utt_d to float
  %uCtt2 = fmul float %C, %utt
  %uCtt2_v = fmul float %uCtt2, %utt
  %uBtt = fmul float %B, %utt
  %uiy = and i32 %uit, %ehm1
  %uiy64 = zext i32 %uiy to i64
  %urow_off = mul i64 %uiy64, %uestride
  %urow_ptr = getelementptr i8, ptr %epix, i64 %urow_off
  br label %us_loop

us_loop:
  %uis = phi i32 [ %s0, %ut_body ], [ %uis1, %us_next ]
  %usr_s = phi double [ %usr_t, %ut_body ], [ %usr_n, %us_next ]
  %usg_s = phi double [ %usg_t, %ut_body ], [ %usg_n, %us_next ]
  %usb_s = phi double [ %usb_t, %ut_body ], [ %usb_n, %us_next ]
  %usw_s = phi double [ %usw_t, %ut_body ], [ %usw_n, %us_next ]
  %usdone = icmp sgt i32 %uis, %s1
  br i1 %usdone, label %ut_next, label %us_body

us_body:
  %uisf = sitofp i32 %uis to double
  %uss_d = fsub double %uisf, %sx
  %uss = fptrunc double %uss_d to float
  %uAss = fmul float %A, %uss
  %ur2_0 = call float @llvm.fmuladd.f32(float %uAss, float %uss, float %uCtt2_v)
  %ur2 = call float @llvm.fmuladd.f32(float %uBtt, float %uss, float %ur2_0)
  %uin_e = fcmp olt float %ur2, 1.0
  br i1 %uin_e, label %us_acc, label %us_next

us_acc:
  %ur2_p = fcmp ogt float %ur2, 0.0
  %ur2_c = select i1 %ur2_p, float %ur2, float 0.0
  %ulut_f = fmul float %ur2_c, 127.0
  %ulut_i0 = fptosi float %ulut_f to i32
  %ulut_gt = icmp sgt i32 %ulut_i0, 127
  %ulut_i = select i1 %ulut_gt, i32 127, i32 %ulut_i0
  %ulut64 = zext i32 %ulut_i to i64
  %ulut_p = getelementptr [128 x float], ptr @g_ewa_lut, i64 0, i64 %ulut64
  %uwt_f = load float, ptr %ulut_p, align 4
  %uwt = fpext float %uwt_f to double
  %uix = and i32 %uis, %ewm1
  %uix64 = zext i32 %uix to i64
  %upoff = mul i64 %uix64, %uech64
  %up0 = getelementptr i8, ptr %urow_ptr, i64 %upoff
  %up1 = getelementptr i8, ptr %up0, i64 1
  %up2 = getelementptr i8, ptr %up0, i64 2
  %ubr = load i8, ptr %up0, align 1
  %ubg = load i8, ptr %up1, align 1
  %ubb = load i8, ptr %up2, align 1
  %uir = zext i8 %ubr to i64
  %uig = zext i8 %ubg to i64
  %uib = zext i8 %ubb to i64
  %ulr = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %uir
  %ulg = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %uig
  %ulb = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %uib
  %uvr = load float, ptr %ulr, align 4
  %uvg = load float, ptr %ulg, align 4
  %uvb = load float, ptr %ulb, align 4
  %usr_c = call double @ewa_add(double %usr_s, double %uwt, float %uvr)
  %usg_c = call double @ewa_add(double %usg_s, double %uwt, float %uvg)
  %usb_c = call double @ewa_add(double %usb_s, double %uwt, float %uvb)
  %usw_c = fadd double %usw_s, %uwt
  br label %us_next

us_next:
  %usr_n = phi double [ %usr_s, %us_body ], [ %usr_c, %us_acc ]
  %usg_n = phi double [ %usg_s, %us_body ], [ %usg_c, %us_acc ]
  %usb_n = phi double [ %usb_s, %us_body ], [ %usb_c, %us_acc ]
  %usw_n = phi double [ %usw_s, %us_body ], [ %usw_c, %us_acc ]
  %uis1 = add i32 %uis, 1
  br label %us_loop

ut_next:
  %uit1 = add i32 %uit, 1
  br label %ut_loop

; ---- Fast Compact U8 Linear Repeat EWA (zero LUT loads, single 255x weight scale at end) ----
u8l_ewa_prep:
  %ulew64 = zext i32 %w to i64
  %ulech64 = zext i32 %ch to i64
  %ulestride = mul i64 %ulew64, %ulech64
  br label %ult_loop

ult_loop:
  %ulit = phi i32 [ %t0, %u8l_ewa_prep ], [ %ulit1, %ult_next ]
  %ulsr_t = phi double [ 0.0, %u8l_ewa_prep ], [ %ulsr_s, %ult_next ]
  %ulsg_t = phi double [ 0.0, %u8l_ewa_prep ], [ %ulsg_s, %ult_next ]
  %ulsb_t = phi double [ 0.0, %u8l_ewa_prep ], [ %ulsb_s, %ult_next ]
  %ulsw_t = phi double [ 0.0, %u8l_ewa_prep ], [ %ulsw_s, %ult_next ]
  %ultdone = icmp sgt i32 %ulit, %t1
  br i1 %ultdone, label %u8l_ewa_done, label %ult_body

ult_body:
  %ulitf = sitofp i32 %ulit to double
  %ultt_d = fsub double %ulitf, %ty
  %ultt = fptrunc double %ultt_d to float
  %ulCtt2 = fmul float %C, %ultt
  %ulCtt2_v = fmul float %ulCtt2, %ultt
  %ulBtt = fmul float %B, %ultt
  %uliy = and i32 %ulit, %ehm1
  %uliy64 = zext i32 %uliy to i64
  %ulrow_off = mul i64 %uliy64, %ulestride
  %ulrow_ptr = getelementptr i8, ptr %epix, i64 %ulrow_off
  br label %uls_loop

uls_loop:
  %ulis = phi i32 [ %s0, %ult_body ], [ %ulis1, %uls_next ]
  %ulsr_s = phi double [ %ulsr_t, %ult_body ], [ %ulsr_n, %uls_next ]
  %ulsg_s = phi double [ %ulsg_t, %ult_body ], [ %ulsg_n, %uls_next ]
  %ulsb_s = phi double [ %ulsb_t, %ult_body ], [ %ulsb_n, %uls_next ]
  %ulsw_s = phi double [ %ulsw_t, %ult_body ], [ %ulsw_n, %uls_next ]
  %ulsdone = icmp sgt i32 %ulis, %s1
  br i1 %ulsdone, label %ult_next, label %uls_body

uls_body:
  %ulisf = sitofp i32 %ulis to double
  %ulss_d = fsub double %ulisf, %sx
  %ulss = fptrunc double %ulss_d to float
  %ulAss = fmul float %A, %ulss
  %ulr2_0 = call float @llvm.fmuladd.f32(float %ulAss, float %ulss, float %ulCtt2_v)
  %ulr2 = call float @llvm.fmuladd.f32(float %ulBtt, float %ulss, float %ulr2_0)
  %ulin_e = fcmp olt float %ulr2, 1.0
  br i1 %ulin_e, label %uls_acc, label %uls_next

uls_acc:
  %ulr2_p = fcmp ogt float %ulr2, 0.0
  %ulr2_c = select i1 %ulr2_p, float %ulr2, float 0.0
  %ullut_f = fmul float %ulr2_c, 127.0
  %ullut_i0 = fptosi float %ullut_f to i32
  %ullut_gt = icmp sgt i32 %ullut_i0, 127
  %ullut_i = select i1 %ullut_gt, i32 127, i32 %ullut_i0
  %ullut64 = zext i32 %ullut_i to i64
  %ullut_p = getelementptr [128 x float], ptr @g_ewa_lut, i64 0, i64 %ullut64
  %ulwt_f = load float, ptr %ullut_p, align 4
  %ulwt = fpext float %ulwt_f to double
  %ulix = and i32 %ulis, %ewm1
  %ulix64 = zext i32 %ulix to i64
  %ulpoff = mul i64 %ulix64, %ulech64
  %ulp0 = getelementptr i8, ptr %ulrow_ptr, i64 %ulpoff
  %ulp1 = getelementptr i8, ptr %ulp0, i64 1
  %ulp2 = getelementptr i8, ptr %ulp0, i64 2
  %ulbr = load i8, ptr %ulp0, align 1
  %ulbg = load i8, ptr %ulp1, align 1
  %ulbb = load i8, ptr %ulp2, align 1
  %ulvr = uitofp i8 %ulbr to float
  %ulvg = uitofp i8 %ulbg to float
  %ulvb = uitofp i8 %ulbb to float
  %ulsr_c = call double @ewa_add(double %ulsr_s, double %ulwt, float %ulvr)
  %ulsg_c = call double @ewa_add(double %ulsg_s, double %ulwt, float %ulvg)
  %ulsb_c = call double @ewa_add(double %ulsb_s, double %ulwt, float %ulvb)
  %ulsw_c = fadd double %ulsw_s, %ulwt
  br label %uls_next

uls_next:
  %ulsr_n = phi double [ %ulsr_s, %uls_body ], [ %ulsr_c, %uls_acc ]
  %ulsg_n = phi double [ %ulsg_s, %uls_body ], [ %ulsg_c, %uls_acc ]
  %ulsb_n = phi double [ %ulsb_s, %uls_body ], [ %ulsb_c, %uls_acc ]
  %ulsw_n = phi double [ %ulsw_s, %uls_body ], [ %ulsw_c, %uls_acc ]
  %ulis1 = add i32 %ulis, 1
  br label %uls_loop

ult_next:
  %ulit1 = add i32 %ulit, 1
  br label %ult_loop

u8l_ewa_done:
  %ulsw_fin = fmul double %ulsw_t, 255.0
  br label %ewa_done

; ---- General EWA Path (Clamp/Black/Octahedral/Gray/Half16) ----
t_loop:
  %it = phi i32 [ %t0, %ewa_init ], [ %t0, %chk_ewa_u8 ], [ %it1, %t_next ]
  %sr_t = phi double [ 0.0, %ewa_init ], [ 0.0, %chk_ewa_u8 ], [ %sr_s, %t_next ]
  %sg_t = phi double [ 0.0, %ewa_init ], [ 0.0, %chk_ewa_u8 ], [ %sg_s, %t_next ]
  %sb_t = phi double [ 0.0, %ewa_init ], [ 0.0, %chk_ewa_u8 ], [ %sb_s, %t_next ]
  %sw_t = phi double [ 0.0, %ewa_init ], [ 0.0, %chk_ewa_u8 ], [ %sw_s, %t_next ]
  %tdone = icmp sgt i32 %it, %t1
  br i1 %tdone, label %ewa_done, label %t_body

t_body:
  %itf = sitofp i32 %it to double
  %tt_d = fsub double %itf, %ty
  %tt = fptrunc double %tt_d to float
  %Ctt2 = fmul float %C, %tt
  %Ctt2_v = fmul float %Ctt2, %tt
  %Btt = fmul float %B, %tt
  br label %s_loop

s_loop:
  %is = phi i32 [ %s0, %t_body ], [ %is1, %s_next ]
  %sr_s = phi double [ %sr_t, %t_body ], [ %sr_n, %s_next ]
  %sg_s = phi double [ %sg_t, %t_body ], [ %sg_n, %s_next ]
  %sb_s = phi double [ %sb_t, %t_body ], [ %sb_n, %s_next ]
  %sw_s = phi double [ %sw_t, %t_body ], [ %sw_n, %s_next ]
  %sdone = icmp sgt i32 %is, %s1
  br i1 %sdone, label %t_next, label %s_body

s_body:
  %isf = sitofp i32 %is to double
  %ss_d = fsub double %isf, %sx
  %ss = fptrunc double %ss_d to float
  %Ass = fmul float %A, %ss
  %r2_0 = call float @llvm.fmuladd.f32(float %Ass, float %ss, float %Ctt2_v)
  %r2 = call float @llvm.fmuladd.f32(float %Btt, float %ss, float %r2_0)
  %in_e = fcmp olt float %r2, 1.0
  br i1 %in_e, label %s_acc, label %s_skip

s_acc:
  %r2_p = fcmp ogt float %r2, 0.0
  %r2_c = select i1 %r2_p, float %r2, float 0.0
  %lut_f = fmul float %r2_c, 127.0
  %lut_i0 = fptosi float %lut_f to i32
  %lut_gt = icmp sgt i32 %lut_i0, 127
  %lut_i = select i1 %lut_gt, i32 127, i32 %lut_i0
  %lut64 = zext i32 %lut_i to i64
  %lut_p = getelementptr [128 x float], ptr @g_ewa_lut, i64 0, i64 %lut64
  %wt_f = load float, ptr %lut_p, align 4
  %wt = fpext float %wt_f to double
  %vr = call float @lml_img_get_channel(ptr %img, i32 %is, i32 %it, i32 0, i32 %wrap)
  br i1 %is_gray, label %acc_gray, label %acc_rgb
acc_gray:
  %sr_g = call double @ewa_add(double %sr_s, double %wt, float %vr)
  %sw_g = fadd double %sw_s, %wt
  br label %s_next
acc_rgb:
  %vg = call float @lml_img_get_channel(ptr %img, i32 %is, i32 %it, i32 1, i32 %wrap)
  %vb = call float @lml_img_get_channel(ptr %img, i32 %is, i32 %it, i32 2, i32 %wrap)
  %sr_c = call double @ewa_add(double %sr_s, double %wt, float %vr)
  %sg_c = call double @ewa_add(double %sg_s, double %wt, float %vg)
  %sb_c = call double @ewa_add(double %sb_s, double %wt, float %vb)
  %sw_c = fadd double %sw_s, %wt
  br label %s_next
s_skip:
  br label %s_next

s_next:
  %sr_n = phi double [ %sr_s, %s_skip ], [ %sr_g, %acc_gray ], [ %sr_c, %acc_rgb ]
  %sg_n = phi double [ %sg_s, %s_skip ], [ %sr_g, %acc_gray ], [ %sg_c, %acc_rgb ]
  %sb_n = phi double [ %sb_s, %s_skip ], [ %sr_g, %acc_gray ], [ %sb_c, %acc_rgb ]
  %sw_n = phi double [ %sw_s, %s_skip ], [ %sw_g, %acc_gray ], [ %sw_c, %acc_rgb ]
  %is1 = add i32 %is, 1
  br label %s_loop

t_next:
  %it1 = add i32 %it, 1
  br label %t_loop

ewa_done:
  %sr_fin = phi double [ %fsr_t, %ft_loop ], [ %usr_t, %ut_loop ], [ %ulsr_t, %u8l_ewa_done ], [ %sr_t, %t_loop ]
  %sg_fin = phi double [ %fsg_t, %ft_loop ], [ %usg_t, %ut_loop ], [ %ulsg_t, %u8l_ewa_done ], [ %sg_t, %t_loop ]
  %sb_fin = phi double [ %fsb_t, %ft_loop ], [ %usb_t, %ut_loop ], [ %ulsb_t, %u8l_ewa_done ], [ %sb_t, %t_loop ]
  %sw_fin = phi double [ %fsw_t, %ft_loop ], [ %usw_t, %ut_loop ], [ %ulsw_fin, %u8l_ewa_done ], [ %sw_t, %t_loop ]
  %has_w = fcmp ogt double %sw_fin, 0.0
  br i1 %has_w, label %norm_out, label %fallback
norm_out:
  %ord = fdiv double %sr_fin, %sw_fin
  %or = fptrunc double %ord to float
  %ogd = fdiv double %sg_fin, %sw_fin
  %og = fptrunc double %ogd to float
  %obd = fdiv double %sb_fin, %sw_fin
  %ob = fptrunc double %obd to float
  %out = call { float, float, float } @make_rgb(float %or, float %og, float %ob)
  ret { float, float, float } %out

fallback:
  %fb = call { float, float, float } @lml_img_bilerp_rgb(ptr %img, float %s, float %t, i32 %wrap)
  ret { float, float, float } %fb
}

define internal float @mipmap_ewa_level_ch(ptr %lvls, i32 %nl, i32 %start, float %s, float %t, %EwaFootprint %fp_ewa, i32 %c, i32 %wrap) nounwind memory(read) {
entry:
  %box = call %EwaBox @ewa_box(ptr %lvls, i32 %nl, i32 %start, float %s, float %t, %EwaFootprint %fp_ewa, i32 %wrap)
  %level = extractvalue %EwaBox %box, 0
  %sx = extractvalue %EwaBox %box, 1
  %ty = extractvalue %EwaBox %box, 2
  %A = extractvalue %EwaBox %box, 3
  %B = extractvalue %EwaBox %box, 4
  %C = extractvalue %EwaBox %box, 5
  %s0 = extractvalue %EwaBox %box, 6
  %s1 = extractvalue %EwaBox %box, 7
  %t0 = extractvalue %EwaBox %box, 8
  %t1 = extractvalue %EwaBox %box, 9
  %exhausted = icmp slt i32 %level, 0
  %last = sub i32 %nl, 1
  %selected = select i1 %exhausted, i32 %last, i32 %level
  %idx = zext i32 %selected to i64
  %img = getelementptr %struct.LmlImage, ptr %lvls, i64 %idx
  %valid_code = call i32 @lml_img_validate(ptr %img)
  %valid = icmp ne i32 %valid_code, 0
  br i1 %valid, label %check_budget, label %invalid
check_budget:
  br i1 %exhausted, label %terminal, label %ewa_init
terminal:
  %factor = call double @ewa_terminal_weight(float %s, float %t, i32 %wrap, %EwaFootprint %fp_ewa)
  %only = call float @lml_img_get_channel(ptr %img, i32 0, i32 0, i32 %c, i32 %wrap)
  %only_d = fpext float %only to double
  %weighted = fmul double %only_d, %factor
  %result = fptrunc double %weighted to float
  ret float %result
invalid:
  ret float 0.0

ewa_init:
  %p0 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 0
  %p1 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %p2 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %w = load i32, ptr %p0, align 4
  %h = load i32, ptr %p1, align 4
  %ch = load i32, ptr %p2, align 4
  %ef3 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 3
  %ef4 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 4
  %ef6 = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 6
  %efmt = load i32, ptr %ef3, align 4
  %eenc = load i32, ptr %ef4, align 4
  %epix = load ptr, ptr %ef6, align 8
  %ewm1 = sub i32 %w, 1
  %ehm1 = sub i32 %h, 1
  %ewp2 = and i32 %w, %ewm1
  %ehp2 = and i32 %h, %ehm1
  %ef_ok2 = icmp eq i32 %wrap, 2
  %ec_ok0 = icmp sge i32 %c, 0
  %ec_ok1 = icmp slt i32 %c, %ch
  %ef_ok3 = and i1 %ec_ok0, %ec_ok1
  %ef_ok4 = icmp ne ptr %epix, null
  %ef_ok5 = icmp eq i32 %ewp2, 0
  %ef_ok6 = icmp eq i32 %ehp2, 0
  %ea1 = and i1 %ef_ok2, %ef_ok3
  %ea2 = and i1 %ef_ok4, %ef_ok5
  %ea12 = and i1 %ea1, %ea2
  %base_fast = and i1 %ea12, %ef_ok6
  br i1 %base_fast, label %chk_ewa_fmt, label %t_loop

chk_ewa_fmt:
  %ef_f32 = icmp eq i32 %efmt, 2
  %ef_lin = icmp eq i32 %eenc, 0
  %ewa_f32 = and i1 %ef_f32, %ef_lin
  br i1 %ewa_f32, label %fast_ewa_prep, label %chk_ewa_u8

chk_ewa_u8:
  %ef_u8 = icmp eq i32 %efmt, 0
  br i1 %ef_u8, label %u8_ewa_prep, label %t_loop

fast_ewa_prep:
  %ew64 = zext i32 %w to i64
  %ech64 = zext i32 %ch to i64
  %ec64 = zext i32 %c to i64
  %estride = mul i64 %ew64, %ech64
  br label %ft_loop

ft_loop:
  %fit = phi i32 [ %t0, %fast_ewa_prep ], [ %fit1, %ft_next ]
  %fsv_t = phi double [ 0.0, %fast_ewa_prep ], [ %fsv_s, %ft_next ]
  %fsw_t = phi double [ 0.0, %fast_ewa_prep ], [ %fsw_s, %ft_next ]
  %ftdone = icmp sgt i32 %fit, %t1
  br i1 %ftdone, label %ewa_done, label %ft_body

ft_body:
  %fitf = sitofp i32 %fit to double
  %ftt_d = fsub double %fitf, %ty
  %ftt = fptrunc double %ftt_d to float
  %fCtt2 = fmul float %C, %ftt
  %fCtt2_v = fmul float %fCtt2, %ftt
  %fBtt = fmul float %B, %ftt
  %fiy = and i32 %fit, %ehm1
  %fiy64 = zext i32 %fiy to i64
  %frow_off = mul i64 %fiy64, %estride
  %frow_ptr = getelementptr float, ptr %epix, i64 %frow_off
  br label %fs_loop

fs_loop:
  %fis = phi i32 [ %s0, %ft_body ], [ %fis1, %fs_next ]
  %fsv_s = phi double [ %fsv_t, %ft_body ], [ %fsv_n, %fs_next ]
  %fsw_s = phi double [ %fsw_t, %ft_body ], [ %fsw_n, %fs_next ]
  %fsdone = icmp sgt i32 %fis, %s1
  br i1 %fsdone, label %ft_next, label %fs_body

fs_body:
  %fisf = sitofp i32 %fis to double
  %fss_d = fsub double %fisf, %sx
  %fss = fptrunc double %fss_d to float
  %fAss = fmul float %A, %fss
  %fr2_0 = call float @llvm.fmuladd.f32(float %fAss, float %fss, float %fCtt2_v)
  %fr2 = call float @llvm.fmuladd.f32(float %fBtt, float %fss, float %fr2_0)
  %fin_e = fcmp olt float %fr2, 1.0
  br i1 %fin_e, label %fs_acc, label %fs_next

fs_acc:
  %fr2_p = fcmp ogt float %fr2, 0.0
  %fr2_c = select i1 %fr2_p, float %fr2, float 0.0
  %flut_f = fmul float %fr2_c, 127.0
  %flut_i0 = fptosi float %flut_f to i32
  %flut_gt = icmp sgt i32 %flut_i0, 127
  %flut_i = select i1 %flut_gt, i32 127, i32 %flut_i0
  %flut64 = zext i32 %flut_i to i64
  %flut_p = getelementptr [128 x float], ptr @g_ewa_lut, i64 0, i64 %flut64
  %fwt_f = load float, ptr %flut_p, align 4
  %fwt = fpext float %fwt_f to double
  %fix = and i32 %fis, %ewm1
  %fix64 = zext i32 %fix to i64
  %fpoff0 = mul i64 %fix64, %ech64
  %fpoff = add i64 %fpoff0, %ec64
  %fp = getelementptr float, ptr %frow_ptr, i64 %fpoff
  %fv = load float, ptr %fp, align 4
  %fsv_c = call double @ewa_add(double %fsv_s, double %fwt, float %fv)
  %fsw_c = fadd double %fsw_s, %fwt
  br label %fs_next

fs_next:
  %fsv_n = phi double [ %fsv_s, %fs_body ], [ %fsv_c, %fs_acc ]
  %fsw_n = phi double [ %fsw_s, %fs_body ], [ %fsw_c, %fs_acc ]
  %fis1 = add i32 %fis, 1
  br label %fs_loop

ft_next:
  %fit1 = add i32 %fit, 1
  br label %ft_loop

u8_ewa_prep:
  %uew64 = zext i32 %w to i64
  %uech64 = zext i32 %ch to i64
  %uec64 = zext i32 %c to i64
  %uestride = mul i64 %uew64, %uech64
  %u_is_srgb0 = icmp eq i32 %eenc, 1
  %u_ch4 = icmp eq i32 %ch, 4
  %u_c3 = icmp eq i32 %c, 3
  %u_is_alpha = and i1 %u_ch4, %u_c3
  %u_not_alpha = xor i1 %u_is_alpha, true
  %u_use_srgb = and i1 %u_is_srgb0, %u_not_alpha
  br label %ut_loop

ut_loop:
  %uit = phi i32 [ %t0, %u8_ewa_prep ], [ %uit1, %ut_next ]
  %usv_t = phi double [ 0.0, %u8_ewa_prep ], [ %usv_s, %ut_next ]
  %usw_t = phi double [ 0.0, %u8_ewa_prep ], [ %usw_s, %ut_next ]
  %utdone = icmp sgt i32 %uit, %t1
  br i1 %utdone, label %u8_ewa_done, label %ut_body

ut_body:
  %uitf = sitofp i32 %uit to double
  %utt_d = fsub double %uitf, %ty
  %utt = fptrunc double %utt_d to float
  %uCtt2 = fmul float %C, %utt
  %uCtt2_v = fmul float %uCtt2, %utt
  %uBtt = fmul float %B, %utt
  %uiy = and i32 %uit, %ehm1
  %uiy64 = zext i32 %uiy to i64
  %urow_off = mul i64 %uiy64, %uestride
  %urow_ptr = getelementptr i8, ptr %epix, i64 %urow_off
  br label %us_loop

us_loop:
  %uis = phi i32 [ %s0, %ut_body ], [ %uis1, %us_next ]
  %usv_s = phi double [ %usv_t, %ut_body ], [ %usv_n, %us_next ]
  %usw_s = phi double [ %usw_t, %ut_body ], [ %usw_n, %us_next ]
  %usdone = icmp sgt i32 %uis, %s1
  br i1 %usdone, label %ut_next, label %us_body

us_body:
  %uisf = sitofp i32 %uis to double
  %uss_d = fsub double %uisf, %sx
  %uss = fptrunc double %uss_d to float
  %uAss = fmul float %A, %uss
  %ur2_0 = call float @llvm.fmuladd.f32(float %uAss, float %uss, float %uCtt2_v)
  %ur2 = call float @llvm.fmuladd.f32(float %uBtt, float %uss, float %ur2_0)
  %uin_e = fcmp olt float %ur2, 1.0
  br i1 %uin_e, label %us_acc, label %us_next

us_acc:
  %ur2_p = fcmp ogt float %ur2, 0.0
  %ur2_c = select i1 %ur2_p, float %ur2, float 0.0
  %ulut_f = fmul float %ur2_c, 127.0
  %ulut_i0 = fptosi float %ulut_f to i32
  %ulut_gt = icmp sgt i32 %ulut_i0, 127
  %ulut_i = select i1 %ulut_gt, i32 127, i32 %ulut_i0
  %ulut64 = zext i32 %ulut_i to i64
  %ulut_p = getelementptr [128 x float], ptr @g_ewa_lut, i64 0, i64 %ulut64
  %uwt_f = load float, ptr %ulut_p, align 4
  %uwt = fpext float %uwt_f to double
  %uix = and i32 %uis, %ewm1
  %uix64 = zext i32 %uix to i64
  %upoff0 = mul i64 %uix64, %uech64
  %upoff = add i64 %upoff0, %uec64
  %up = getelementptr i8, ptr %urow_ptr, i64 %upoff
  %ub = load i8, ptr %up, align 1
  br i1 %u_use_srgb, label %us_srgb, label %us_lin
us_lin:
  %uv_l = uitofp i8 %ub to float
  br label %us_merge
us_srgb:
  %ui = zext i8 %ub to i64
  %ul = getelementptr inbounds [256 x float], ptr @g_srgb_u8_lut, i64 0, i64 %ui
  %uv_s = load float, ptr %ul, align 4
  br label %us_merge
us_merge:
  %uv = phi float [ %uv_l, %us_lin ], [ %uv_s, %us_srgb ]
  %usv_c = call double @ewa_add(double %usv_s, double %uwt, float %uv)
  %usw_c = fadd double %usw_s, %uwt
  br label %us_next

us_next:
  %usv_n = phi double [ %usv_s, %us_body ], [ %usv_c, %us_merge ]
  %usw_n = phi double [ %usw_s, %us_body ], [ %usw_c, %us_merge ]
  %uis1 = add i32 %uis, 1
  br label %us_loop

ut_next:
  %uit1 = add i32 %uit, 1
  br label %ut_loop

u8_ewa_done:
  %usw_sc = select i1 %u_use_srgb, double 1.0, double 255.0
  %usw_fin = fmul double %usw_t, %usw_sc
  br label %ewa_done

t_loop:
  %it = phi i32 [ %t0, %ewa_init ], [ %t0, %chk_ewa_u8 ], [ %it1, %t_next ]
  %sv_t = phi double [ 0.0, %ewa_init ], [ 0.0, %chk_ewa_u8 ], [ %sv_s, %t_next ]
  %sw_t = phi double [ 0.0, %ewa_init ], [ 0.0, %chk_ewa_u8 ], [ %sw_s, %t_next ]
  %tdone = icmp sgt i32 %it, %t1
  br i1 %tdone, label %ewa_done, label %t_body

t_body:
  %itf = sitofp i32 %it to double
  %tt_d = fsub double %itf, %ty
  %tt = fptrunc double %tt_d to float
  %Ctt2 = fmul float %C, %tt
  %Ctt2_v = fmul float %Ctt2, %tt
  %Btt = fmul float %B, %tt
  br label %s_loop

s_loop:
  %is = phi i32 [ %s0, %t_body ], [ %is1, %s_next ]
  %sv_s = phi double [ %sv_t, %t_body ], [ %sv_n, %s_next ]
  %sw_s = phi double [ %sw_t, %t_body ], [ %sw_n, %s_next ]
  %sdone = icmp sgt i32 %is, %s1
  br i1 %sdone, label %t_next, label %s_body

s_body:
  %isf = sitofp i32 %is to double
  %ss_d = fsub double %isf, %sx
  %ss = fptrunc double %ss_d to float
  %Ass = fmul float %A, %ss
  %r2_0 = call float @llvm.fmuladd.f32(float %Ass, float %ss, float %Ctt2_v)
  %r2 = call float @llvm.fmuladd.f32(float %Btt, float %ss, float %r2_0)
  %in_e = fcmp olt float %r2, 1.0
  br i1 %in_e, label %s_acc, label %s_next

s_acc:
  %r2_p = fcmp ogt float %r2, 0.0
  %r2_c = select i1 %r2_p, float %r2, float 0.0
  %lut_f = fmul float %r2_c, 127.0
  %lut_i0 = fptosi float %lut_f to i32
  %lut_gt = icmp sgt i32 %lut_i0, 127
  %lut_i = select i1 %lut_gt, i32 127, i32 %lut_i0
  %lut64 = zext i32 %lut_i to i64
  %lut_p = getelementptr [128 x float], ptr @g_ewa_lut, i64 0, i64 %lut64
  %wt_f = load float, ptr %lut_p, align 4
  %wt = fpext float %wt_f to double
  %val = call float @lml_img_get_channel(ptr %img, i32 %is, i32 %it, i32 %c, i32 %wrap)
  %sv_c = call double @ewa_add(double %sv_s, double %wt, float %val)
  %sw_c = fadd double %sw_s, %wt
  br label %s_next

s_next:
  %sv_n = phi double [ %sv_s, %s_body ], [ %sv_c, %s_acc ]
  %sw_n = phi double [ %sw_s, %s_body ], [ %sw_c, %s_acc ]
  %is1 = add i32 %is, 1
  br label %s_loop

t_next:
  %it1 = add i32 %it, 1
  br label %t_loop

ewa_done:
  %sv_fin = phi double [ %fsv_t, %ft_loop ], [ %usv_t, %u8_ewa_done ], [ %sv_t, %t_loop ]
  %sw_fin = phi double [ %fsw_t, %ft_loop ], [ %usw_fin, %u8_ewa_done ], [ %sw_t, %t_loop ]
  %has_w = fcmp ogt double %sw_fin, 0.0
  br i1 %has_w, label %norm_out, label %fallback
norm_out:
  %out_d = fdiv double %sv_fin, %sw_fin
  %out = fptrunc double %out_d to float
  ret float %out

fallback:
  %fb = call float @lml_img_bilerp_channel(ptr %img, float %s, float %t, i32 %c, i32 %wrap)
  ret float %fb
}

; ============================================================================
; Public MIPMap Lookups (EWA, RGB, Float)
; ============================================================================

define internal { float, float, float } @mipmap_trilin_rgb_impl(ptr %lvls, i32 %nl, i32 %wrap, float %s, float %t, float %dsdx, float %dtdx, float %dsdy, float %dtdy) nounwind memory(read) {
entry:
  %only1 = icmp sle i32 %nl, 1
  br i1 %only1, label %lvl0, label %tri_calc
lvl0:
  %r0 = call { float, float, float } @lml_img_bilerp_rgb(ptr %lvls, float %s, float %t, i32 %wrap)
  ret { float, float, float } %r0
tri_calc:
  %nl_m1 = sub i32 %nl, 1
  %nl_m1f = sitofp i32 %nl_m1 to float
  %lvf0 = call float @mipmap_lod(ptr %lvls, float %dsdx, float %dtdx, float %dsdy, float %dtdy)
  %le0 = fcmp ule float %lvf0, 0.0
  br i1 %le0, label %lvl0, label %chk_top
chk_top:
  %ge_top = fcmp uge float %lvf0, %nl_m1f
  br i1 %ge_top, label %top_lvl, label %blend
top_lvl:
  %top64 = sext i32 %nl_m1 to i64
  %top_img = getelementptr %struct.LmlImage, ptr %lvls, i64 %top64
  %rt = call { float, float, float } @lml_img_bilerp_rgb(ptr %top_img, float %s, float %t, i32 %wrap)
  ret { float, float, float } %rt
blend:
  %fl_r = call { i32, float } @fast_floor_inrange(float %lvf0)
  %li_raw = extractvalue { i32, float } %fl_r, 0
  %fl = extractvalue { i32, float } %fl_r, 1
  %nl_m2 = sub i32 %nl, 2
  %li_lo = icmp slt i32 %li_raw, 0
  %li_c0 = select i1 %li_lo, i32 0, i32 %li_raw
  %li_hi = icmp sgt i32 %li_c0, %nl_m2
  %li = select i1 %li_hi, i32 %nl_m2, i32 %li_c0
  %li1 = add i32 %li, 1
  %dt0 = fsub float %lvf0, %fl
  %dt = call float @lml_fclamp(float %dt0, float 0.0, float 1.0)
  %li64 = sext i32 %li to i64
  %li1_64 = sext i32 %li1 to i64
  %im0 = getelementptr %struct.LmlImage, ptr %lvls, i64 %li64
  %im1 = getelementptr %struct.LmlImage, ptr %lvls, i64 %li1_64
  %c0 = call { float, float, float } @lml_img_bilerp_rgb(ptr %im0, float %s, float %t, i32 %wrap)
  %c1 = call { float, float, float } @lml_img_bilerp_rgb(ptr %im1, float %s, float %t, i32 %wrap)
  %r_a = extractvalue { float, float, float } %c0, 0
  %g_a = extractvalue { float, float, float } %c0, 1
  %b_a = extractvalue { float, float, float } %c0, 2
  %r_b = extractvalue { float, float, float } %c1, 0
  %g_b = extractvalue { float, float, float } %c1, 1
  %b_b = extractvalue { float, float, float } %c1, 2
  %rr = call float @lml_lerpf(float %dt, float %r_a, float %r_b)
  %rg = call float @lml_lerpf(float %dt, float %g_a, float %g_b)
  %rb = call float @lml_lerpf(float %dt, float %b_a, float %b_b)
  %res = call { float, float, float } @make_rgb(float %rr, float %rg, float %rb)
  ret { float, float, float } %res
}

; Direct anisotropic EWA lookup (always uses EWA regardless of mm->filter_mode)
; API: Return an EWA RGB footprint using default arithmetic. Pass normalized UV and two derivative pairs, not texel offsets. Borrow a live chain.
define dso_local { float, float, float } @lml_mipmap_lookup_ewa(ptr %mm, float %s, float %t, float %dsdx, float %dtdx, float %dsdy, float %dtdy) nounwind memory(read) {
entry:
  %mm_null = icmp eq ptr %mm, null
  br i1 %mm_null, label %ret_z, label %load_mm
load_mm:
  %m0 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 0
  %m1 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 1
  %m3 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 3
  %m4 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 4
  %nl = load i32, ptr %m0, align 4
  %wrap = load i32, ptr %m1, align 4
  %max_aniso_raw = load float, ptr %m3, align 4
  %lvls = load ptr, ptr %m4, align 8
  %nl_bad = icmp sle i32 %nl, 0
  %lv_null = icmp eq ptr %lvls, null
  %bad = or i1 %nl_bad, %lv_null
  br i1 %bad, label %ret_z, label %chk_diffs

chk_diffs:
  %nan0 = fcmp uno float %dsdx, %dtdx
  %nan1 = fcmp uno float %dsdy, %dtdy
  %any_nan = or i1 %nan0, %nan1
  br i1 %any_nan, label %lvl0_bi, label %mode_ewa

lvl0_bi:
  %rb0 = call { float, float, float } @lml_img_bilerp_rgb(ptr %lvls, float %s, float %t, i32 %wrap)
  ret { float, float, float } %rb0

mode_ewa:
  %nl_m1 = sub i32 %nl, 1
  %nl_m1f = sitofp i32 %nl_m1 to float
  %fp = call %EwaFootprint @ewa_footprint(ptr %lvls, float %max_aniso_raw, float %dsdx, float %dtdx, float %dsdy, float %dtdy)
  %minor = extractvalue %EwaFootprint %fp, 3
  %zero = fcmp ule float %minor, 0.0
  br i1 %zero, label %lvl0_bi, label %ewa_lod
ewa_lod:
  %small = fcmp ole float %minor, 1.0
  br i1 %small, label %ewa_lvl0, label %ewa_calc_lod
ewa_lvl0:
  %re0 = call { float, float, float } @mipmap_ewa_level_rgb(ptr %lvls, i32 %nl, i32 0, float %s, float %t, %EwaFootprint %fp, i32 %wrap)
  ret { float, float, float } %re0
ewa_calc_lod:
  %elvf = call float @lml_log2f(float %minor)
  %ege_top = fcmp uge float %elvf, %nl_m1f
  br i1 %ege_top, label %ewa_top, label %ewa_blend
ewa_top:
  %etop = call { float, float, float } @mipmap_ewa_level_rgb(ptr %lvls, i32 %nl, i32 %nl_m1, float %s, float %t, %EwaFootprint %fp, i32 %wrap)
  ret { float, float, float } %etop
ewa_blend:
  %efl_r = call { i32, float } @fast_floor_inrange(float %elvf)
  %eli_raw = extractvalue { i32, float } %efl_r, 0
  %efl = extractvalue { i32, float } %efl_r, 1
  %enl_m2 = sub i32 %nl, 2
  %eli_lo = icmp slt i32 %eli_raw, 0
  %eli_c0 = select i1 %eli_lo, i32 0, i32 %eli_raw
  %eli_hi = icmp sgt i32 %eli_c0, %enl_m2
  %eli = select i1 %eli_hi, i32 %enl_m2, i32 %eli_c0
  %eli1 = add i32 %eli, 1
  %edt0 = fsub float %elvf, %efl
  %edt = call float @lml_fclamp(float %edt0, float 0.0, float 1.0)
  %ec0 = call { float, float, float } @mipmap_ewa_level_rgb(ptr %lvls, i32 %nl, i32 %eli, float %s, float %t, %EwaFootprint %fp, i32 %wrap)
  %ec1 = call { float, float, float } @mipmap_ewa_level_rgb(ptr %lvls, i32 %nl, i32 %eli1, float %s, float %t, %EwaFootprint %fp, i32 %wrap)
  %er_a = extractvalue { float, float, float } %ec0, 0
  %eg_a = extractvalue { float, float, float } %ec0, 1
  %eb_a = extractvalue { float, float, float } %ec0, 2
  %er_b = extractvalue { float, float, float } %ec1, 0
  %eg_b = extractvalue { float, float, float } %ec1, 1
  %eb_b = extractvalue { float, float, float } %ec1, 2
  %err = call float @lml_lerpf(float %edt, float %er_a, float %er_b)
  %erg = call float @lml_lerpf(float %edt, float %eg_a, float %eg_b)
  %erb = call float @lml_lerpf(float %edt, float %eb_a, float %eb_b)
  %eres = call { float, float, float } @make_rgb(float %err, float %erg, float %erb)
  ret { float, float, float } %eres

ret_z:
  %z = call { float, float, float } @make_rgb(float 0.0, float 0.0, float 0.0)
  ret { float, float, float } %z
}

; Select discrete MIP level for Point / Bilinear filtering matching pbrt-v4 MIPMap::Filter
define internal i32 @mipmap_select_level(ptr captures(none) %lvls, i32 %nl, float %dsdx, float %dtdx, float %dsdy, float %dtdy) nounwind memory(read) alwaysinline {
entry:
  %only1 = icmp sle i32 %nl, 1
  br i1 %only1, label %ret0, label %chk_nan
chk_nan:
  %nan0 = fcmp uno float %dsdx, %dtdx
  %nan1 = fcmp uno float %dsdy, %dtdy
  %any_nan = or i1 %nan0, %nan1
  br i1 %any_nan, label %ret0, label %calc_w
calc_w:
  %nl_m1 = sub i32 %nl, 1
  %nl_m1f = sitofp i32 %nl_m1 to float
  %lvf = call float @mipmap_lod(ptr %lvls, float %dsdx, float %dtdx, float %dsdy, float %dtdy)
  %le0 = fcmp ule float %lvf, 0.0
  br i1 %le0, label %ret0, label %chk_top
chk_top:
  %ge_top = fcmp uge float %lvf, %nl_m1f
  br i1 %ge_top, label %ret_top, label %fl_lv
fl_lv:
  %fl_r = call { i32, float } @fast_floor_inrange(float %lvf)
  %li0 = extractvalue { i32, float } %fl_r, 0
  %lo = icmp slt i32 %li0, 0
  %li1 = select i1 %lo, i32 0, i32 %li0
  %hi = icmp sgt i32 %li1, %nl_m1
  %li = select i1 %hi, i32 %nl_m1, i32 %li1
  ret i32 %li
ret_top:
  ret i32 %nl_m1
ret0:
  ret i32 0
}

; API: Return a filtered RGB footprint using default arithmetic. Pass normalized UV and two derivative pairs, not texel offsets. Borrow a live chain.
define dso_local { float, float, float } @lml_mipmap_lookup_rgb(ptr %mm, float %s, float %t, float %dsdx, float %dtdx, float %dsdy, float %dtdy) nounwind memory(read) {
entry:
  %mm_null = icmp eq ptr %mm, null
  br i1 %mm_null, label %ret_z, label %load_mm
load_mm:
  %m0 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 0
  %m1 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 1
  %m2 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 2
  %m4 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 4
  %nl = load i32, ptr %m0, align 4
  %wrap = load i32, ptr %m1, align 4
  %fmode = load i32, ptr %m2, align 4
  %lvls = load ptr, ptr %m4, align 8
  %nl_bad = icmp sle i32 %nl, 0
  %lv_null = icmp eq ptr %lvls, null
  %bad = or i1 %nl_bad, %lv_null
  br i1 %bad, label %ret_z, label %disp_mode

disp_mode:
  ; Filter mode: 0=Point, 1=Bilinear, 2=Trilinear, 3=EWA
  %is_pt = icmp eq i32 %fmode, 0
  br i1 %is_pt, label %mode_point, label %chk_bilerp
mode_point:
  %plv = call i32 @mipmap_select_level(ptr %lvls, i32 %nl, float %dsdx, float %dtdx, float %dsdy, float %dtdy)
  %plv64 = sext i32 %plv to i64
  %p_img = getelementptr %struct.LmlImage, ptr %lvls, i64 %plv64
  %rp = call { float, float, float } @image_point_rgb(ptr %p_img, float %s, float %t, i32 %wrap)
  ret { float, float, float } %rp

chk_bilerp:
  %is_bi = icmp eq i32 %fmode, 1
  br i1 %is_bi, label %mode_bilerp, label %chk_ewa
mode_bilerp:
  %blv = call i32 @mipmap_select_level(ptr %lvls, i32 %nl, float %dsdx, float %dtdx, float %dsdy, float %dtdy)
  %blv64 = sext i32 %blv to i64
  %b_img = getelementptr %struct.LmlImage, ptr %lvls, i64 %blv64
  %rb = call { float, float, float } @lml_img_bilerp_rgb(ptr %b_img, float %s, float %t, i32 %wrap)
  ret { float, float, float } %rb

chk_ewa:
  %is_ewa = icmp eq i32 %fmode, 3
  br i1 %is_ewa, label %mode_ewa, label %chk_diffs

mode_ewa:
  %rew = call { float, float, float } @lml_mipmap_lookup_ewa(ptr %mm, float %s, float %t, float %dsdx, float %dtdx, float %dsdy, float %dtdy)
  ret { float, float, float } %rew

chk_diffs:
  %nan0 = fcmp uno float %dsdx, %dtdx
  %nan1 = fcmp uno float %dsdy, %dtdy
  %any_nan = or i1 %nan0, %nan1
  br i1 %any_nan, label %lvl0, label %mode_trilin

lvl0:
  %r0 = call { float, float, float } @lml_img_bilerp_rgb(ptr %lvls, float %s, float %t, i32 %wrap)
  ret { float, float, float } %r0

mode_trilin:
  %rtri = call { float, float, float } @mipmap_trilin_rgb_impl(ptr %lvls, i32 %nl, i32 %wrap, float %s, float %t, float %dsdx, float %dtdx, float %dsdy, float %dtdy)
  ret { float, float, float } %rtri

ret_z:
  %z = call { float, float, float } @make_rgb(float 0.0, float 0.0, float 0.0)
  ret { float, float, float } %z
}

; ============================================================================
; Single-Channel & Float MIPMap Lookup
; ============================================================================

define internal float @mipmap_lookup_channel(ptr captures(none) %mm, i32 %c, float %s, float %t, float %dsdx, float %dtdx, float %dsdy, float %dtdy) nounwind memory(read) {
entry:
  %m0 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 0
  %m1 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 1
  %m2 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 2
  %m3 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 3
  %m4 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 4
  %nl = load i32, ptr %m0, align 4
  %wrap = load i32, ptr %m1, align 4
  %fmode = load i32, ptr %m2, align 4
  %max_aniso_raw = load float, ptr %m3, align 4
  %lvls = load ptr, ptr %m4, align 8

  %is_pt = icmp eq i32 %fmode, 0
  br i1 %is_pt, label %mode_point, label %chk_bilerp
mode_point:
  %plv = call i32 @mipmap_select_level(ptr %lvls, i32 %nl, float %dsdx, float %dtdx, float %dsdy, float %dtdy)
  %plv64 = sext i32 %plv to i64
  %p_img = getelementptr %struct.LmlImage, ptr %lvls, i64 %plv64
  %rp = call float @image_point_ch(ptr %p_img, float %s, float %t, i32 %c, i32 %wrap)
  ret float %rp

chk_bilerp:
  %is_bi = icmp eq i32 %fmode, 1
  br i1 %is_bi, label %mode_bilerp, label %chk_diffs
mode_bilerp:
  %blv = call i32 @mipmap_select_level(ptr %lvls, i32 %nl, float %dsdx, float %dtdx, float %dsdy, float %dtdy)
  %blv64 = sext i32 %blv to i64
  %b_img = getelementptr %struct.LmlImage, ptr %lvls, i64 %blv64
  %rb = call float @lml_img_bilerp_channel(ptr %b_img, float %s, float %t, i32 %c, i32 %wrap)
  ret float %rb

chk_diffs:
  %nan0 = fcmp uno float %dsdx, %dtdx
  %nan1 = fcmp uno float %dsdy, %dtdy
  %any_nan = or i1 %nan0, %nan1
  br i1 %any_nan, label %lvl0, label %chk_ewa

chk_ewa:
  %nl_m1 = sub i32 %nl, 1
  %nl_m1f = sitofp i32 %nl_m1 to float
  %is_ewa = icmp eq i32 %fmode, 3
  br i1 %is_ewa, label %mode_ewa, label %mode_trilin

lvl0:
  %r0 = call float @lml_img_bilerp_channel(ptr %lvls, float %s, float %t, i32 %c, i32 %wrap)
  ret float %r0

mode_trilin:
  %only1 = icmp sle i32 %nl, 1
  br i1 %only1, label %lvl0, label %tri_calc
tri_calc:
  %lvf0 = call float @mipmap_lod(ptr %lvls, float %dsdx, float %dtdx, float %dsdy, float %dtdy)
  %le0 = fcmp ule float %lvf0, 0.0
  br i1 %le0, label %lvl0, label %chk_top
chk_top:
  %ge_top = fcmp uge float %lvf0, %nl_m1f
  br i1 %ge_top, label %top_lvl, label %blend
top_lvl:
  %top64 = sext i32 %nl_m1 to i64
  %top_img = getelementptr %struct.LmlImage, ptr %lvls, i64 %top64
  %rt = call float @lml_img_bilerp_channel(ptr %top_img, float %s, float %t, i32 %c, i32 %wrap)
  ret float %rt
blend:
  %fl_r = call { i32, float } @fast_floor_inrange(float %lvf0)
  %li_raw = extractvalue { i32, float } %fl_r, 0
  %fl = extractvalue { i32, float } %fl_r, 1
  %nl_m2 = sub i32 %nl, 2
  %li_lo = icmp slt i32 %li_raw, 0
  %li_c0 = select i1 %li_lo, i32 0, i32 %li_raw
  %li_hi = icmp sgt i32 %li_c0, %nl_m2
  %li = select i1 %li_hi, i32 %nl_m2, i32 %li_c0
  %li1 = add i32 %li, 1
  %dt0 = fsub float %lvf0, %fl
  %dt = call float @lml_fclamp(float %dt0, float 0.0, float 1.0)
  %li64 = sext i32 %li to i64
  %li1_64 = sext i32 %li1 to i64
  %im0 = getelementptr %struct.LmlImage, ptr %lvls, i64 %li64
  %im1 = getelementptr %struct.LmlImage, ptr %lvls, i64 %li1_64
  %v0 = call float @lml_img_bilerp_channel(ptr %im0, float %s, float %t, i32 %c, i32 %wrap)
  %v1 = call float @lml_img_bilerp_channel(ptr %im1, float %s, float %t, i32 %c, i32 %wrap)
  %res = call float @lml_lerpf(float %dt, float %v0, float %v1)
  ret float %res

mode_ewa:
  %fp = call %EwaFootprint @ewa_footprint(ptr %lvls, float %max_aniso_raw, float %dsdx, float %dtdx, float %dsdy, float %dtdy)
  %minor = extractvalue %EwaFootprint %fp, 3
  %zero = fcmp ule float %minor, 0.0
  br i1 %zero, label %lvl0, label %ewa_lod
ewa_lod:
  %small = fcmp ole float %minor, 1.0
  br i1 %small, label %ewa_lvl0, label %ewa_calc_lod
ewa_lvl0:
  %re0 = call float @mipmap_ewa_level_ch(ptr %lvls, i32 %nl, i32 0, float %s, float %t, %EwaFootprint %fp, i32 %c, i32 %wrap)
  ret float %re0
ewa_calc_lod:
  %elvf = call float @lml_log2f(float %minor)
  %ege_top = fcmp uge float %elvf, %nl_m1f
  br i1 %ege_top, label %ewa_top, label %ewa_blend
ewa_top:
  %etop = call float @mipmap_ewa_level_ch(ptr %lvls, i32 %nl, i32 %nl_m1, float %s, float %t, %EwaFootprint %fp, i32 %c, i32 %wrap)
  ret float %etop
ewa_blend:
  %efl_r = call { i32, float } @fast_floor_inrange(float %elvf)
  %eli_raw = extractvalue { i32, float } %efl_r, 0
  %efl = extractvalue { i32, float } %efl_r, 1
  %enl_m2 = sub i32 %nl, 2
  %eli_lo = icmp slt i32 %eli_raw, 0
  %eli_c0 = select i1 %eli_lo, i32 0, i32 %eli_raw
  %eli_hi = icmp sgt i32 %eli_c0, %enl_m2
  %eli = select i1 %eli_hi, i32 %enl_m2, i32 %eli_c0
  %eli1 = add i32 %eli, 1
  %edt0 = fsub float %elvf, %efl
  %edt = call float @lml_fclamp(float %edt0, float 0.0, float 1.0)
  %ec0 = call float @mipmap_ewa_level_ch(ptr %lvls, i32 %nl, i32 %eli, float %s, float %t, %EwaFootprint %fp, i32 %c, i32 %wrap)
  %ec1 = call float @mipmap_ewa_level_ch(ptr %lvls, i32 %nl, i32 %eli1, float %s, float %t, %EwaFootprint %fp, i32 %c, i32 %wrap)
  %eres = call float @lml_lerpf(float %edt, float %ec0, float %ec1)
  ret float %eres
}

; API: Return one filtered component using default arithmetic. Pass normalized UV and two derivative pairs, not texel offsets. Borrow a live chain.
define dso_local float @lml_mipmap_lookup_scalar(ptr %mm, float %u, float %v, float %du0, float %dv0, float %du1, float %dv1) nounwind memory(read) {
entry:
  %mm_null = icmp eq ptr %mm, null
  %uv_uno = fcmp uno float %u, %v
  %bad0 = or i1 %mm_null, %uv_uno
  br i1 %bad0, label %ret0, label %load_mm
load_mm:
  %m0 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 0
  %m4 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 4
  %nl = load i32, ptr %m0, align 4
  %lvls = load ptr, ptr %m4, align 8
  %nl_bad = icmp sle i32 %nl, 0
  %lv_null = icmp eq ptr %lvls, null
  %bad1 = or i1 %nl_bad, %lv_null
  br i1 %bad1, label %ret0, label %load_ch
load_ch:
  %p2 = getelementptr %struct.LmlImage, ptr %lvls, i64 0, i32 2
  %p5 = getelementptr %struct.LmlImage, ptr %lvls, i64 0, i32 5
  %ch = load i32, ptr %p2, align 4
  %cs_m = load i32, ptr %p5, align 4
  %ch_bad = icmp sle i32 %ch, 0
  br i1 %ch_bad, label %ret0, label %disp_ch
disp_ch:
  %st_bit = and i32 %cs_m, 1073741824
  %was4 = icmp ne i32 %st_bit, 0
  br i1 %was4, label %stripped_a, label %chk_ch1
stripped_a:
  %u_fin = call i1 @llvm.is.fpclass.f32(float %u, i32 504)
  %v_fin = call i1 @llvm.is.fpclass.f32(float %v, i32 504)
  %uv_fin = and i1 %u_fin, %v_fin
  br i1 %uv_fin, label %stripped_wrap, label %ret0
stripped_wrap:
  %m1 = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 1
  %wrap_s = load i32, ptr %m1, align 4
  %solid_a = icmp ne i32 %wrap_s, 0
  br i1 %solid_a, label %ret_one, label %black_a
ret_one:
  ret float 1.0
black_a:
  %pa = call <4 x float> @mipmap_filter_f32(ptr %mm, float %u, float %v, float %du0, float %dv0, float %du1, float %dv1, i1 false, i1 false)
  %av = extractelement <4 x float> %pa, i32 3
  ret float %av
chk_ch1:
  %is1 = icmp eq i32 %ch, 1
  br i1 %is1, label %ch1, label %chk4
ch1:
  %v1 = call float @mipmap_lookup_channel(ptr %mm, i32 0, float %u, float %v, float %du0, float %dv0, float %du1, float %dv1)
  ret float %v1
chk4:
  %is4 = icmp eq i32 %ch, 4
  br i1 %is4, label %ch4, label %chk2
ch4:
  %va = call float @mipmap_lookup_channel(ptr %mm, i32 3, float %u, float %v, float %du0, float %dv0, float %du1, float %dv1)
  ret float %va
chk2:
  %is2 = icmp eq i32 %ch, 2
  br i1 %is2, label %ch2, label %ch_rgb
ch2:
  %c0 = call float @mipmap_lookup_channel(ptr %mm, i32 0, float %u, float %v, float %du0, float %dv0, float %du1, float %dv1)
  %c1 = call float @mipmap_lookup_channel(ptr %mm, i32 1, float %u, float %v, float %du0, float %dv0, float %du1, float %dv1)
  %c0d = fpext float %c0 to double
  %c1d = fpext float %c1 to double
  %s2 = fadd double %c0d, %c1d
  %avg2d = fmul double %s2, 0.5
  %avg2 = fptrunc double %avg2d to float
  ret float %avg2
ch_rgb:
  %rgb = call { float, float, float } @lml_mipmap_lookup_rgb(ptr %mm, float %u, float %v, float %du0, float %dv0, float %du1, float %dv1)
  %r = extractvalue { float, float, float } %rgb, 0
  %g = extractvalue { float, float, float } %rgb, 1
  %b = extractvalue { float, float, float } %rgb, 2
  %rd = fpext float %r to double
  %gd = fpext float %g to double
  %bd = fpext float %b to double
  %rg = fadd double %rd, %gd
  %sum3 = fadd double %rg, %bd
  %avg3d = fdiv double %sum3, 3.0
  %avg3 = fptrunc double %avg3d to float
  ret float %avg3
ret0:
  ret float 0.0
}

; FP32 filtering adapted from pbrt-v4 (util/image.h and util/mipmap.cpp, Apache-2.0;
; Copyright 1998-2020 Matt Pharr, Wenzel Jakob and Greg Humphreys).
; The ordinary entry points above deliberately retain their wider HDR sums.
; The EWA table was rounded to binary32 when generated, not after evaluating
; the analytic expression in binary64.
@g_ewa_weights_f32 = private unnamed_addr constant [128 x float] [
  float f0x3F5D5AAB, float f0x3F595AB0, float f0x3F556AB6, float f0x3F518A7B,
  float f0x3F4DB9C1, float f0x3F49F849, float f0x3F4645D8, float f0x3F42A230,
  float f0x3F3F0D17, float f0x3F3B8652, float f0x3F380DA8, float f0x3F34A2E0,
  float f0x3F3145C4, float f0x3F2DF61C, float f0x3F2AB3B3, float f0x3F277E53,
  float f0x3F2455C9, float f0x3F2139E0, float f0x3F1E2A67, float f0x3F1B272D,
  float f0x3F182FFF, float f0x3F1544AD, float f0x3F126509, float f0x3F0F90E3,
  float f0x3F0CC80E, float f0x3F0A0A5C, float f0x3F0757A1, float f0x3F04AFB1,
  float f0x3F021260, float f0x3EFEFF0A, float f0x3EF9EDEA, float f0x3EF4F10E,
  float f0x3EF00826, float f0x3EEB32E2, float f0x3EE670F2, float f0x3EE1C20A,
  float f0x3EDD25DC, float f0x3ED89C20, float f0x3ED4248C, float f0x3ECFBED4,
  float f0x3ECB6AB4, float f0x3EC727E4, float f0x3EC2F620, float f0x3EBED524,
  float f0x3EBAC4A8, float f0x3EB6C470, float f0x3EB2D43A, float f0x3EAEF3C2,
  float f0x3EAB22CE, float f0x3EA7611E, float f0x3EA3AE74, float f0x3EA00A94,
  float f0x3E9C7544, float f0x3E98EE48, float f0x3E95756A, float f0x3E920A6E,
  float f0x3E8EAD1E, float f0x3E8B5D44, float f0x3E881AA8, float f0x3E84E518,
  float f0x3E81BC5C, float f0x3E7D4089, float f0x3E772139, float f0x3E711A67,
  float f0x3E6B2BB1, float f0x3E6554B5, float f0x3E5F9515, float f0x3E59EC73,
  float f0x3E545A73, float f0x3E4EDEBB, float f0x3E4978F3, float f0x3E4428C1,
  float f0x3E3EEDCD, float f0x3E39C7C7, float f0x3E34B659, float f0x3E2FB931,
  float f0x3E2ACFFF, float f0x3E25FA6F, float f0x3E213837, float f0x3E1C8907,
  float f0x3E17EC95, float f0x3E136293, float f0x3E0EEAB9, float f0x3E0A84BF,
  float f0x3E06305D, float f0x3E01ED4D, float f0x3DFB768E, float f0x3DF33416,
  float f0x3DEB12A2, float f0x3DE311B8, float f0x3DDB30D0, float f0x3DD36F6E,
  float f0x3DCBCD10, float f0x3DC4493A, float f0x3DBCE376, float f0x3DB59B48,
  float f0x3DAE703A, float f0x3DA761D8, float f0x3DA06FAE, float f0x3D99994E,
  float f0x3D92DE48, float f0x3D8C3E2E, float f0x3D85B894, float f0x3D7E9A20,
  float f0x3D71F66C, float f0x3D65854C, float f0x3D5945F4, float f0x3D4D3798,
  float f0x3D415974, float f0x3D35AAC8, float f0x3D2A2AD8, float f0x3D1ED8E8,
  float f0x3D13B43C, float f0x3D08BC28, float f0x3CFBDFE0, float f0x3CE69DD0,
  float f0x3CD1B0D0, float f0x3CBD1778, float f0x3CA8D090, float f0x3C94DAC0,
  float f0x3C8134B8, float f0x3C5BBAB0, float f0x3C35A6A0, float f0x3C102AE0,
  float f0x3BD68A20, float f0x3B8DE5C0, float f0x3B0CC7C0, float f0x00000000
]

declare float @lml_logf(float) nounwind memory(none)
declare float @lml_floorf(float) nounwind memory(none)
declare float @lml_ceilf(float) nounwind memory(none)
declare float @llvm.fabs.f32(float)
declare float @llvm.maxnum.f32(float, float)
declare float @llvm.sqrt.f32(float)
declare <4 x float> @lml_img_get_channels_rgba(ptr, i32, i32, i32) nounwind memory(read)

define internal <4 x float> @scale_rgba_f32(<4 x float> %v, float %w) nounwind memory(none) alwaysinline {
entry:
  %s = insertelement <4 x float> poison, float %w, i32 0
  %scale = shufflevector <4 x float> %s, <4 x float> poison, <4 x i32> zeroinitializer
  %r = fmul <4 x float> %v, %scale
  ret <4 x float> %r
}

; Normalize before multiplying by the image dimensions. Preserve non-finite
; inputs for rejection by the ordered conversion checks. EWA needs space
; beyond the edge for its footprint, unlike direct bilinear interpolation.
define internal float @wrap_uv_f32(float %x, i32 %wrap, i1 %clamp_unit) nounwind memory(none) alwaysinline {
entry:
  %finite = call i1 @llvm.is.fpclass.f32(float %x, i32 504)
  %low = fcmp olt float %x, 0.0
  %high = fcmp oge float %x, 1.0
  %outside = or i1 %low, %high
  %adjust = and i1 %finite, %outside
  br i1 %adjust, label %dispatch, label %pass
dispatch:
  switch i32 %wrap, label %pass [ i32 1, label %clamp
                                  i32 2, label %repeat
                                  i32 3, label %oct ]
oct:
  %wide = fpext float %x to double
  %reduced = call double @lml_oct_reduce_uv(double %wide)
  %folded = fptrunc double %reduced to float
  ret float %folded
clamp:
  %edge = select i1 %low, float 0.0, float 1.0
  %cl = select i1 %clamp_unit, float %edge, float %x
  ret float %cl
repeat:
  %fl = call float @lml_floorf(float %x)
  %frac = fsub float %x, %fl
  ret float %frac
pass:
  ret float %x
}

; Match floor on negative coordinates and keep all four weights independent.
; The guard makes conversions and the following one-texel offsets defined.
define internal i1 @texel_index_in_range(float %x) nounwind memory(none) alwaysinline {
entry:
  %a = call float @llvm.fabs.f32(float %x)
  %ok = fcmp olt float %a, 2147483648.0
  ret i1 %ok
}

define internal <4 x float> @bilerp_rgba_f32(ptr %img, float %u_in, float %v_in, i32 %wrap) nounwind memory(read) {
entry:
  %valid_code = call i32 @lml_img_validate(ptr %img)
  %valid = icmp ne i32 %valid_code, 0
  br i1 %valid, label %coords, label %zero
coords:
  %u = call float @wrap_uv_f32(float %u_in, i32 %wrap, i1 true)
  %v = call float @wrap_uv_f32(float %v_in, i32 %wrap, i1 true)
  %w = load i32, ptr %img, align 4
  %hp = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %h = load i32, ptr %hp, align 4
  %wf = sitofp i32 %w to float
  %hf = sitofp i32 %h to float
  %su = fmul float %u, %wf
  %sv = fmul float %v, %hf
  %x = fsub float %su, 0.5
  %y = fsub float %sv, 0.5
  %xok = call i1 @texel_index_in_range(float %x)
  %yok = call i1 @texel_index_in_range(float %y)
  %ok = and i1 %xok, %yok
  br i1 %ok, label %read, label %zero
read:
  %xi = call float @lml_floorf(float %x)
  %yi = call float @lml_floorf(float %y)
  %x0 = fptosi float %xi to i32
  %y0 = fptosi float %yi to i32
  %x1 = add i32 %x0, 1
  %y1 = add i32 %y0, 1
  %dx = fsub float %x, %xi
  %dy = fsub float %y, %yi
  %mx = fsub float 1.0, %dx
  %my = fsub float 1.0, %dy
  %p0 = call <4 x float> @lml_img_get_channels_rgba(ptr %img, i32 %x0, i32 %y0, i32 %wrap)
  %w0 = fmul float %mx, %my
  %v0 = call <4 x float> @scale_rgba_f32(<4 x float> %p0, float %w0)
  %p1 = call <4 x float> @lml_img_get_channels_rgba(ptr %img, i32 %x1, i32 %y0, i32 %wrap)
  %w1 = fmul float %dx, %my
  %v1 = call <4 x float> @scale_rgba_f32(<4 x float> %p1, float %w1)
  %p2 = call <4 x float> @lml_img_get_channels_rgba(ptr %img, i32 %x0, i32 %y1, i32 %wrap)
  %w2 = fmul float %mx, %dy
  %v2 = call <4 x float> @scale_rgba_f32(<4 x float> %p2, float %w2)
  %p3 = call <4 x float> @lml_img_get_channels_rgba(ptr %img, i32 %x1, i32 %y1, i32 %wrap)
  %w3 = fmul float %dx, %dy
  %v3 = call <4 x float> @scale_rgba_f32(<4 x float> %p3, float %w3)
  %ab = fadd <4 x float> %v0, %v1
  %abc = fadd <4 x float> %ab, %v2
  %abcd = fadd <4 x float> %abc, %v3
  ret <4 x float> %abcd
zero:
  ret <4 x float> zeroinitializer
}

define internal { float, float, float } @rgb_from_rgba_f32(<4 x float> %v) nounwind memory(none) alwaysinline {
entry:
  %r = extractelement <4 x float> %v, i32 0
  %g = extractelement <4 x float> %v, i32 1
  %b = extractelement <4 x float> %v, i32 2
  %rgb = call { float, float, float } @make_rgb(float %r, float %g, float %b)
  ret { float, float, float } %rgb
}

; API: Interpolate three RGB components at normalized UV with explicit wrap and the FP32 rounding path. Not a mip-level lookup.
define dso_local { float, float, float } @lml_img_bilerp_rgb_f32(ptr %img, float %u, float %v, i32 %wrap) nounwind memory(read) {
entry:
  %p = call <4 x float> @bilerp_rgba_f32(ptr %img, float %u, float %v, i32 %wrap)
  %rgb = call { float, float, float } @rgb_from_rgba_f32(<4 x float> %p)
  ret { float, float, float } %rgb
}

; API: Interpolate one selected channel at normalized UV with explicit wrap and the FP32 rounding path. Not a mip-level lookup.
define dso_local float @lml_img_bilerp_channel_f32(ptr %img, float %u, float %v, i32 %c, i32 %wrap) nounwind memory(read) {
entry:
  %bad = icmp eq ptr %img, null
  br i1 %bad, label %zero, label %check
check:
  %cp = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %n = load i32, ptr %cp, align 4
  %exists = icmp ult i32 %c, %n
  %supported = icmp ult i32 %c, 4
  %ok = and i1 %exists, %supported
  br i1 %ok, label %lookup, label %zero
lookup:
  %p = call <4 x float> @bilerp_rgba_f32(ptr %img, float %u, float %v, i32 %wrap)
  %s = extractelement <4 x float> %p, i32 %c
  ret float %s
zero:
  ret float 0.0
}

; Bilerp<Float> uses RGB average / RGBA alpha. Point, EWA and the
; constant 1x1 fast path read channel zero.
define internal <4 x float> @mip_bilerp_f32(ptr %img, float %u, float %v, i32 %wrap, i1 %scalar) nounwind memory(read) {
entry:
  %p = call <4 x float> @bilerp_rgba_f32(ptr %img, float %u, float %v, i32 %wrap)
  br i1 %scalar, label %select, label %rgb
rgb:
  ret <4 x float> %p
select:
  %cp = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %csp = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 5
  %n = load i32, ptr %cp, align 4
  %cs_v = load i32, ptr %csp, align 4
  %st_b = and i32 %cs_v, 1073741824
  %was4 = icmp ne i32 %st_b, 0
  %r = extractelement <4 x float> %p, i32 0
  %g = extractelement <4 x float> %p, i32 1
  %b = extractelement <4 x float> %p, i32 2
  %a = extractelement <4 x float> %p, i32 3
  %rg = fadd float %r, %g
  %rgb_sum = fadd float %rg, %b
  %avg = fdiv float %rgb_sum, 3.0
  %avg2 = fmul float %rg, 0.5
  %one = icmp eq i32 %n, 1
  %two = icmp eq i32 %n, 2
  %n4 = icmp eq i32 %n, 4
  %four = or i1 %n4, %was4
  %color = select i1 %four, float %a, float %avg
  %multi = select i1 %two, float %avg2, float %color
  %ch = select i1 %one, float %r, float %multi
  %s = insertelement <4 x float> zeroinitializer, float %ch, i32 0
  ret <4 x float> %s
}

declare hidden double @lml_ewa_black_weight(double, double, double, double, double, double) nounwind memory(read)

; Retry large EWA searches at coarser levels. Never convert a non-finite bound.
define internal <4 x float> @ewa_level_f32(ptr %first, ptr %top, i32 %wrap, float %u, float %v, float %ux, float %vx, float %uy, float %vy) nounwind memory(read) {
entry:
  %solid = icmp ne i32 %wrap, 0
  br label %attempt
attempt:
  %img = phi ptr [ %first, %entry ], [ %coarser, %retry ]
  %last = icmp eq ptr %img, %top
  %constant = and i1 %last, %solid
  br i1 %constant, label %sole, label %ellipse
sole:
  %pixel = call <4 x float> @lml_img_get_channels_rgba(ptr %top, i32 0, i32 0, i32 %wrap)
  ret <4 x float> %pixel
ellipse:
  %w = load i32, ptr %img, align 4
  %hp = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %h = load i32, ptr %hp, align 4
  %wf = sitofp i32 %w to float
  %hf = sitofp i32 %h to float
  %clamp = icmp eq i32 %wrap, 1
  br i1 %clamp, label %bound, label %scale
bound:
  %ud0 = fpext float %u to double
  %vd0 = fpext float %v to double
  %wd = fpext float %wf to double
  %hd = fpext float %hf to double
  %cx64 = call double @lml_ewa_clamp_axis(double %ud0, double %wd)
  %cy64 = call double @lml_ewa_clamp_axis(double %vd0, double %hd)
  %cx = fptrunc double %cx64 to float
  %cy = fptrunc double %cy64 to float
  br label %center
scale:
  %px = fmul float %u, %wf
  %py = fmul float %v, %hf
  br label %center
center:
  %sx = phi float [ %cx, %bound ], [ %px, %scale ]
  %ty = phi float [ %cy, %bound ], [ %py, %scale ]
  %s = fsub float %sx, 0.5
  %t = fsub float %ty, 0.5
  %x0 = fmul float %ux, %wf
  %y0 = fmul float %vx, %hf
  %x1 = fmul float %uy, %wf
  %y1 = fmul float %vy, %hf
  %yy0 = fmul float %y0, %y0
  %yy1 = fmul float %y1, %y1
  %yy = fadd float %yy0, %yy1
  %a0 = fadd float %yy, 1.0
  %xy0 = fmul float %x0, %y0
  %xy1 = fmul float %x1, %y1
  %xy = fadd float %xy0, %xy1
  %b0 = fmul float -2.0, %xy
  %xx0 = fmul float %x0, %x0
  %xx1 = fmul float %x1, %x1
  %xx = fadd float %xx0, %xx1
  %c0 = fadd float %xx, 1.0
  %ac = fmul float %a0, %c0
  %bb = fmul float %b0, %b0
  %q = fmul float %bb, 0.25
  %f = fsub float %ac, %q
  %inv = fdiv float 1.0, %f
  %a = fmul float %a0, %inv
  %b = fmul float %b0, %inv
  %c = fmul float %c0, %inv
  %b2 = fmul float %b, %b
  %fa = fmul float 4.0, %a
  %fac = fmul float %fa, %c
  %det = fsub float %fac, %b2
  %id = fdiv float 1.0, %det
  %sd = fmul float %det, %c
  %td = fmul float %a, %det
  %sr = call float @llvm.sqrt.f32(float %sd)
  %tr = call float @llvm.sqrt.f32(float %td)
  %diam = fmul float 2.0, %id
  %ds = fmul float %diam, %sr
  %dt = fmul float %diam, %tr
  %sl = fsub float %s, %ds
  %sh = fadd float %s, %ds
  %tl = fsub float %t, %dt
  %th = fadd float %t, %dt
  %ok0 = call i1 @texel_index_in_range(float %sl)
  %ok1 = call i1 @texel_index_in_range(float %sh)
  %ok2 = call i1 @texel_index_in_range(float %tl)
  %ok3 = call i1 @texel_index_in_range(float %th)
  %oks = and i1 %ok0, %ok1
  %okt = and i1 %ok2, %ok3
  %ok = and i1 %oks, %okt
  br i1 %ok, label %bounds, label %oversize
bounds:
  %sf0 = call float @lml_ceilf(float %sl)
  %sf1 = call float @lml_floorf(float %sh)
  %tf0 = call float @lml_ceilf(float %tl)
  %tf1 = call float @lml_floorf(float %th)
  %s0 = fptosi float %sf0 to i32
  %s1 = fptosi float %sf1 to i32
  %t0 = fptosi float %tf0 to i32
  %t1 = fptosi float %tf1 to i32
  ; As in the default filter, retry spans over 64 at coarser levels.
  ; Unsigned comparisons also reject reversed integer bounds.
  %span_s = sub i32 %s1, %s0
  %span_t = sub i32 %t1, %t0
  %fits_s = icmp ule i32 %span_s, 64
  %fits_t = icmp ule i32 %span_t, 64
  %scan = and i1 %fits_s, %fits_t
  br i1 %scan, label %row, label %oversize
oversize:
  br i1 %last, label %terminal, label %retry
retry:
  %coarser = getelementptr %struct.LmlImage, ptr %img, i64 1
  br label %attempt
terminal:
  %ud = fpext float %u to double
  %vd = fpext float %v to double
  %uxd = fpext float %ux to double
  %vxd = fpext float %vx to double
  %uyd = fpext float %uy to double
  %vyd = fpext float %vy to double
  %ratio = call double @lml_ewa_black_weight(double %ud, double %vd, double %uxd, double %vxd, double %uyd, double %vyd)
  %factor = fptrunc double %ratio to float
  %value = call <4 x float> @lml_img_get_channels_rgba(ptr %top, i32 0, i32 0, i32 0)
  %weighted = call <4 x float> @scale_rgba_f32(<4 x float> %value, float %factor)
  ret <4 x float> %weighted
row:
  %j = phi i32 [ %t0, %bounds ], [ %jn, %next ]
  %row_sum = phi <4 x float> [ zeroinitializer, %bounds ], [ %sum1, %next ]
  %row_w = phi float [ 0.0, %bounds ], [ %w1, %next ]
  %jf = sitofp i32 %j to float
  %tt = fsub float %jf, %t
  %tt2 = fmul float %tt, %tt
  %ctt = fmul float %c, %tt2
  br label %col
col:
  %i = phi i32 [ %s0, %row ], [ %in, %advance ]
  %sum = phi <4 x float> [ %row_sum, %row ], [ %sum1, %advance ]
  %wt = phi float [ %row_w, %row ], [ %w1, %advance ]
  %fi = sitofp i32 %i to float
  %ss = fsub float %fi, %s
  %ss2 = fmul float %ss, %ss
  %ass = fmul float %a, %ss2
  %bs = fmul float %b, %ss
  %bst = fmul float %bs, %tt
  %ab = fadd float %ass, %bst
  %r2 = fadd float %ab, %ctt
  %inside = fcmp olt float %r2, 1.0
  br i1 %inside, label %sample, label %advance
sample:
  %safe = call float @llvm.maxnum.f32(float %r2, float 0.0)
  %index = fmul float %safe, 128.0
  %ix = fptoui float %index to i32
  %addr = getelementptr [128 x float], ptr @g_ewa_weights_f32, i64 0, i32 %ix
  %weight = load float, ptr %addr, align 4
  %rgba = call <4 x float> @lml_img_get_channels_rgba(ptr %img, i32 %i, i32 %j, i32 %wrap)
  %term = call <4 x float> @scale_rgba_f32(<4 x float> %rgba, float %weight)
  %added = fadd <4 x float> %sum, %term
  %wadd = fadd float %wt, %weight
  br label %advance
advance:
  %sum1 = phi <4 x float> [ %sum, %col ], [ %added, %sample ]
  %w1 = phi float [ %wt, %col ], [ %wadd, %sample ]
  %in = add i32 %i, 1
  %morex = icmp slt i32 %i, %s1
  br i1 %morex, label %col, label %next
next:
  %jn = add i32 %j, 1
  %morey = icmp slt i32 %j, %t1
  br i1 %morey, label %row, label %finish
finish:
  %positive = fcmp ogt float %w1, 0.0
  br i1 %positive, label %normalize, label %fallback
normalize:
  %den = insertelement <4 x float> poison, float %w1, i32 0
  %all = shufflevector <4 x float> %den, <4 x float> poison, <4 x i32> zeroinitializer
  %r = fdiv <4 x float> %sum1, %all
  ret <4 x float> %r
fallback:
  %linear = call <4 x float> @bilerp_rgba_f32(ptr %img, float %u, float %v, i32 %wrap)
  ret <4 x float> %linear
}

; round(x), ties away from zero, without a libm symbol or first adding 0.5f
; to a value that is just short of a tie.
define internal i32 @round_texel_index(float %x) nounwind memory(none) alwaysinline {
entry:
  %i = fptosi float %x to i32
  %f = sitofp i32 %i to float
  %d = fsub float %x, %f
  %neg = fcmp ole float %d, -0.5
  %pos = fcmp oge float %d, 0.5
  %dec = sext i1 %neg to i32
  %inc = zext i1 %pos to i32
  %offset = add i32 %inc, %dec
  %r = add i32 %i, %offset
  ret i32 %r
}

define internal <4 x float> @lerp_rgba_f32(float %t, <4 x float> %a, <4 x float> %b) nounwind memory(none) alwaysinline {
entry:
  %s = fsub float 1.0, %t
  %p = call <4 x float> @scale_rgba_f32(<4 x float> %a, float %s)
  %q = call <4 x float> @scale_rgba_f32(<4 x float> %b, float %t)
  %r = fadd <4 x float> %p, %q
  ret <4 x float> %r
}

; All derivatives are in UV units here. Convert to texels only inside EWA.
define internal <4 x float> @mipmap_filter_f32(ptr %mm, float %u_in, float %v_in, float %sx, float %tx, float %sy, float %ty, i1 %scalar, i1 %force_ewa) nounwind memory(read) {
entry:
  ; The coarsest-level shortcut fetches a texel without inspecting UV again.
  %present = icmp ne ptr %mm, null
  %u_ok = call i1 @llvm.is.fpclass.f32(float %u_in, i32 504)
  %v_ok = call i1 @llvm.is.fpclass.f32(float %v_in, i32 504)
  %finite = and i1 %u_ok, %v_ok
  %valid = and i1 %present, %finite
  br i1 %valid, label %validate, label %zero
validate:
  %n = load i32, ptr %mm, align 4
  %p = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 4
  %levels = load ptr, ptr %p, align 8
  %empty = icmp sle i32 %n, 0
  %absent = icmp eq ptr %levels, null
  %bad = or i1 %empty, %absent
  br i1 %bad, label %zero, label %dispatch
dispatch:
  %last = sub i32 %n, 1
  %top = getelementptr %struct.LmlImage, ptr %levels, i32 %last
  %lastf = sitofp i32 %last to float
  %wp = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 1
  %wrap = load i32, ptr %wp, align 4
  %mp = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 2
  %mode = load i32, ptr %mp, align 4
  ; Normalize the shorter axis to the longer one. This keeps the original
  ; log and level offset for square chains, including the FP32 FMA.
  %bw = load i32, ptr %levels, align 4
  %bhp = getelementptr %struct.LmlImage, ptr %levels, i64 0, i32 1
  %bh = load i32, ptr %bhp, align 4
  %wide = icmp ugt i32 %bw, %bh
  %major_dim = select i1 %wide, i32 %bw, i32 %bh
  %minor_dim = select i1 %wide, i32 %bh, i32 %bw
  %larger = sitofp i32 %major_dim to float
  %smaller = sitofp i32 %minor_dim to float
  %aspect = fdiv float %smaller, %larger
  %us = select i1 %wide, float 1.0, float %aspect
  %vs = select i1 %wide, float %aspect, float 1.0
  %ux = fmul float %sx, %us
  %vx = fmul float %tx, %vs
  %uy = fmul float %sy, %us
  %vy = fmul float %ty, %vs
  %solid = icmp ne i32 %wrap, 0
  %ewa = icmp eq i32 %mode, 3
  %use_ewa = or i1 %force_ewa, %ewa
  %clamp_unit = xor i1 %use_ewa, true
  %u = call float @wrap_uv_f32(float %u_in, i32 %wrap, i1 %clamp_unit)
  %v = call float @wrap_uv_f32(float %v_in, i32 %wrap, i1 %clamp_unit)
  br i1 %use_ewa, label %axes, label %isotropic
isotropic:
  %sx_abs = call float @llvm.fabs.f32(float %ux)
  %tx_abs = call float @llvm.fabs.f32(float %vx)
  %sy_abs = call float @llvm.fabs.f32(float %uy)
  %ty_abs = call float @llvm.fabs.f32(float %vy)
  %x = call float @llvm.maxnum.f32(float %sx_abs, float %tx_abs)
  %y = call float @llvm.maxnum.f32(float %sy_abs, float %ty_abs)
  %size = call float @llvm.maxnum.f32(float %x, float %y)
  %span = fmul float %size, 2.0
  %width = call float @llvm.maxnum.f32(float %span, float f0x322BCC77)
  %ln = call float @lml_logf(float %width)
  ; Like the reference native build, allow Log2 and the level offset to
  ; contract at a mip boundary. The non-FMA fallback remains libc-free.
  %lod = call float @llvm.fmuladd.f32(float %ln, float f0x3FB8AA3B, float %lastf)
  %terminal = fcmp uge float %lod, %lastf
  ; Only non-Black modes can ignore the location at the last level.
  %shortcut = and i1 %terminal, %solid
  br i1 %shortcut, label %coarse, label %select
select:
  %capped = select i1 %terminal, float %lastf, float %lod
  %nonneg = call float @llvm.maxnum.f32(float %capped, float 0.0)
  %i = fptosi float %nonneg to i32
  %img = getelementptr %struct.LmlImage, ptr %levels, i32 %i
  %point = icmp eq i32 %mode, 0
  br i1 %point, label %nearest, label %bilerp
nearest:
  %w = load i32, ptr %img, align 4
  %hp = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %h = load i32, ptr %hp, align 4
  %wf = sitofp i32 %w to float
  %hf = sitofp i32 %h to float
  %su = fmul float %u, %wf
  %sv = fmul float %v, %hf
  %stx = fsub float %su, 0.5
  %sty = fsub float %sv, 0.5
  %xok = call i1 @texel_index_in_range(float %stx)
  %yok = call i1 @texel_index_in_range(float %sty)
  %ok = and i1 %xok, %yok
  br i1 %ok, label %texel, label %zero
texel:
  %xi = call i32 @round_texel_index(float %stx)
  %yi = call i32 @round_texel_index(float %sty)
  %px = call <4 x float> @lml_img_get_channels_rgba(ptr %img, i32 %xi, i32 %yi, i32 %wrap)
  ret <4 x float> %px
bilerp:
  %a = call <4 x float> @mip_bilerp_f32(ptr %img, float %u, float %v, i32 %wrap, i1 %scalar)
  %tri = icmp eq i32 %mode, 2
  %base = sitofp i32 %i to float
  %delta = fsub float %nonneg, %base
  %fractional = fcmp ogt float %delta, 0.0
  %blend = and i1 %tri, %fractional
  br i1 %blend, label %trilinear, label %single
single:
  ret <4 x float> %a
trilinear:
  %next = getelementptr %struct.LmlImage, ptr %img, i64 1
  %b = call <4 x float> @mip_bilerp_f32(ptr %next, float %u, float %v, i32 %wrap, i1 %scalar)
  %result = call <4 x float> @lerp_rgba_f32(float %delta, <4 x float> %a, <4 x float> %b)
  ret <4 x float> %result
axes:
  %xx = fmul float %ux, %ux
  %xy = fmul float %vx, %vx
  %yx = fmul float %uy, %uy
  %yy = fmul float %vy, %vy
  %len0 = fadd float %xx, %xy
  %len1 = fadd float %yx, %yy
  %swap = fcmp olt float %len0, %len1
  %long = select i1 %swap, float %len1, float %len0
  %short = select i1 %swap, float %len0, float %len1
  %major = call float @llvm.sqrt.f32(float %long)
  %minor = call float @llvm.sqrt.f32(float %short)
  %nonzero = fcmp ogt float %minor, 0.0
  br i1 %nonzero, label %aniso, label %fine
aniso:
  %sx0 = select i1 %swap, float %sy, float %sx
  %tx0 = select i1 %swap, float %ty, float %tx
  %sx1 = select i1 %swap, float %sx, float %sy
  %tx1 = select i1 %swap, float %tx, float %ty
  %ap = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 3
  %an = load float, ptr %ap, align 4
  %aniso_min = call float @llvm.maxnum.f32(float %an, float 1.0)
  %above_limit = fcmp ogt float %aniso_min, 64.0
  %aniso_limit = select i1 %above_limit, float 64.0, float %aniso_min
  %limit = fmul float %minor, %aniso_limit
  %adjust = fcmp olt float %limit, %major
  %ratio = fdiv float %major, %limit
  %scale = select i1 %adjust, float %ratio, float 1.0
  %sx2 = fmul float %sx1, %scale
  %tx2 = fmul float %tx1, %scale
  %radius = fmul float %minor, %scale
  %log = call float @lml_logf(float %radius)
  %level = call float @llvm.fmuladd.f32(float %log, float f0x3FB8AA3B, float %lastf)
  %lod_ewa = call float @llvm.maxnum.f32(float %level, float 0.0)
  %at_last = fcmp uge float %lod_ewa, %lastf
  %constant = and i1 %at_last, %solid
  br i1 %constant, label %coarse, label %lower
lower:
  %clamped = select i1 %at_last, float %lastf, float %lod_ewa
  %lo = fptosi float %clamped to i32
  %level0 = getelementptr %struct.LmlImage, ptr %levels, i32 %lo
  %e0 = call <4 x float> @ewa_level_f32(ptr %level0, ptr %top, i32 %wrap, float %u, float %v, float %sx0, float %tx0, float %sx2, float %tx2)
  %lod_base = sitofp i32 %lo to float
  %t = fsub float %clamped, %lod_base
  %interpolate = fcmp ogt float %t, 0.0
  br i1 %interpolate, label %upper, label %one_level
one_level:
  ret <4 x float> %e0
upper:
  %level1 = getelementptr %struct.LmlImage, ptr %level0, i64 1
  %e1 = call <4 x float> @ewa_level_f32(ptr %level1, ptr %top, i32 %wrap, float %u, float %v, float %sx0, float %tx0, float %sx2, float %tx2)
  %filtered = call <4 x float> @lerp_rgba_f32(float %t, <4 x float> %e0, <4 x float> %e1)
  ret <4 x float> %filtered
fine:
  %first = call <4 x float> @mip_bilerp_f32(ptr %levels, float %u, float %v, i32 %wrap, i1 %scalar)
  ret <4 x float> %first
coarse:
  %last_px = call <4 x float> @lml_img_get_channels_rgba(ptr %top, i32 0, i32 0, i32 %wrap)
  ret <4 x float> %last_px
zero:
  ret <4 x float> zeroinitializer
}

; API: Return a filtered RGB footprint using the FP32 rounding path. Pass normalized UV and two derivative pairs, not texel offsets. Borrow a live chain.
define dso_local { float, float, float } @lml_mipmap_lookup_rgb_f32(ptr %mm, float %u, float %v, float %sx, float %tx, float %sy, float %ty) nounwind memory(read) {
entry:
  %p = call <4 x float> @mipmap_filter_f32(ptr %mm, float %u, float %v, float %sx, float %tx, float %sy, float %ty, i1 false, i1 false)
  %v0 = call { float, float, float } @rgb_from_rgba_f32(<4 x float> %p)
  ret { float, float, float } %v0
}

; API: Return an EWA RGB footprint using the FP32 rounding path. Pass normalized UV and two derivative pairs, not texel offsets. Borrow a live chain.
define dso_local { float, float, float } @lml_mipmap_lookup_ewa_f32(ptr %mm, float %u, float %v, float %sx, float %tx, float %sy, float %ty) nounwind memory(read) {
entry:
  %p = call <4 x float> @mipmap_filter_f32(ptr %mm, float %u, float %v, float %sx, float %tx, float %sy, float %ty, i1 false, i1 true)
  %v0 = call { float, float, float } @rgb_from_rgba_f32(<4 x float> %p)
  ret { float, float, float } %v0
}

; API: Return one filtered component using the FP32 rounding path. Pass normalized UV and two derivative pairs, not texel offsets. Borrow a live chain.
define dso_local float @lml_mipmap_lookup_scalar_f32(ptr %mm, float %u, float %v, float %sx, float %tx, float %sy, float %ty) nounwind memory(read) {
entry:
  %p = call <4 x float> @mipmap_filter_f32(ptr %mm, float %u, float %v, float %sx, float %tx, float %sy, float %ty, i1 true, i1 false)
  %v0 = extractelement <4 x float> %p, i32 0
  ret float %v0
}

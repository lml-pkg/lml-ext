; SPDX-License-Identifier: Apache-2.0 (see LICENSES/Apache-2.0.txt)
; Adapted and modified from pbrt-ports/ll/lib/io/ptex.ll.
; pbrt is Copyright(c) 1998-2020 Matt Pharr, Wenzel Jakob, and Greg Humphreys.

; Ptex format reference: Copyright 2014 Disney Enterprises, Inc.
; See LICENSES/Ptex.txt for the notice, conditions and disclaimer.
; lml-ext/ptex -- Zero-CRT pure LLVM IR Disney Ptex reader & UV filter.
; Supports Ptex v1 Quad & Triangle meshes, UInt8/UInt16/Half/Float texels,
; Constant/Zipped/DiffZipped/Tiled face encodings, face edits, border modes
; (Clamp/Black/Periodic), cross-edge adjacent face lookups, point/bilinear/filtered eval.

%struct.LmlVec3f = type { float, float, float }

; On-disk 20-byte FaceInfo record (identical layout in memory)
%struct.LmlPtexFaceInfo = type { i8, i8, i8, i8, i32, i32, i32, i32 }
; 0: ulog2 (i8), 1: vlog2 (i8), 2: adjedges (u8), 3: flags (u8)
; 4: adjface0, 5: adjface1, 6: adjface2, 7: adjface3

; On-disk 16-byte LevelInfo record
%struct.LmlPtexLevelInfo = type { i64, i32, i32 }
; 0: leveldatasize, 1: levelheadersize, 2: nfaces

; Lazily decoded per-face cache entry (16 bytes)
%struct.LmlPtexFaceData = type { ptr, i32, i8, i8, i8, i8 }
; 0: data, 1: data_bytes, 2: ulog2, 3: vlog2, 4: is_constant, 5: atomic state (0 empty, 1 loading, 2 borrowed, 3 owned, 4 failed)

; Main Ptex texture handle (112 bytes, align 8)
%struct.LmlPtex = type {
  ptr, i64,       ; 0: file_buf, 1: file_len
  i32, i32,       ; 2: meshtype (0=Tri,1=Quad), 3: datatype (0=U8,1=U16,2=Half,3=Float)
  i32, i32,       ; 4: alphachan, 5: nchannels
  i32, i32,       ; 6: nlevels, 7: nfaces
  i32, i32,       ; 8: pixelsize, 9: ubordermode (0=Clamp,1=Black,2=Periodic)
  i32, i32,       ; 10: vbordermode, 11: edgefiltermode
  ptr,            ; 12: faceinfos (%struct.LmlPtexFaceInfo[nfaces])
  ptr,            ; 13: constdata (u8[nfaces * pixelsize])
  ptr,            ; 14: levelinfos (%struct.LmlPtexLevelInfo[nlevels])
  ptr,            ; 15: level_offsets (i64[nlevels])
  ptr,            ; 16: l0_fdh (u32[l0_nfaces])
  ptr,            ; 17: l0_offsets (i64[l0_nfaces])
  ptr             ; 18: l0_faces (%struct.LmlPtexFaceData[nfaces], followed by 32-byte %struct.PtexMipStore trailer)
}

; Internal MIP storage structures (stored in trailer after l0_faces[nfaces] to preserve 112-byte ABI)
%struct.PtexMipLevel = type { i32, i32, ptr, ptr, ptr }
; 0: atomic state (0=uninit, 1=loading, 2=ready, 3=error), 1: nfaces, 2: fdh, 3: offsets, 4: faces

%struct.PtexRedEntry = type { ptr, i32, i8, i8, i8, i8, %struct.LmlPtexFaceData }
; 0: next, 1: faceid, 2: ulog2, 3: vlog2, 4: pad, 5: pad, 6: fd

%struct.PtexMipStore = type { ptr, ptr, ptr, i32, i32 }
; 0: rfaceids (i32[nfaces]), 1: levels (%struct.PtexMipLevel[nlevels]), 2: red_head, 3: red_lock, 4: pad

%struct.PtexKernel = type { i32, i32, i32, i32, i32, i32, [10 x float], [10 x float], i32, i32, i32 }
; 0: ulog2, 1: vlog2, 2: u, 3: v, 4: uw, 5: vw, 6: ku[10], 7: kv[10], 8: kuo, 9: kvo, 10: rot

%struct.PtexFilterCtx = type { ptr, ptr, ptr, i32, i32, i32, i32, i32, i32, i32, i32 }
; 0: ptex, 1: result, 2: weight_p, 3: first_chan_off, 4: nchan, 5: ntxchan, 6: dt, 7: umode, 8: vmode, 9: efm, 10: pxsz

declare ptr @lml_alloc_zero(i64)
declare void @lml_free(ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1)
declare float @llvm.fabs.f32(float)
declare float @llvm.fmuladd.f32(float, float, float)
declare float @lml_floorf(float)
declare float @lml_ceilf(float)
declare i1 @llvm.expect.i1(i1, i1)

declare ptr @lml_fs_read_file_alloc(ptr, ptr)
declare i32 @lml_zlib_decompress(ptr, i64, ptr, i64, ptr)
declare float @lml_fclamp(float, float, float)
declare %struct.LmlVec3f @lml_vec3_make(float, float, float)
declare float @lml_half_to_f32(i16) nounwind memory(none)
declare i16 @lml_f32_to_half(float) nounwind memory(none)

; Optional scheduler integration. The callback must stay live while in use.
@ptex_yield = internal global ptr null, align 8

; API: Register a shared non-reentrant callback for lazy face waits while idle. Pass null to reset.
define dso_local void @lml_ptex_set_global_yield_hook(ptr %yield_fn) nounwind {
entry:
  store atomic ptr %yield_fn, ptr @ptex_yield release, align 8
  ret void
}

; ============================================================================
; Internal Helpers: DataSize, DecodeDifference, Interleave, Texel Conversion
; ============================================================================

define internal i32 @ptex_data_size(i32 %dt) nounwind memory(none) {
entry:
  %is0 = icmp eq i32 %dt, 0
  %is3 = icmp eq i32 %dt, 3
  %s0 = select i1 %is3, i32 4, i32 2
  %s1 = select i1 %is0, i32 1, i32 %s0
  ret i32 %s1
}

define internal void @ptex_decode_diff(ptr %data, i64 %size, i32 %dt) nounwind {
entry:
  %is_u8 = icmp eq i32 %dt, 0
  br i1 %is_u8, label %u8_chk, label %chk_u16

u8_chk:
  %u8_ok = icmp sgt i64 %size, 0
  br i1 %u8_ok, label %u8_loop, label %done
u8_loop:
  %i = phi i64 [ 0, %u8_chk ], [ %i1, %u8_loop ]
  %prev8 = phi i8 [ 0, %u8_chk ], [ %v8, %u8_loop ]
  %p8 = getelementptr i8, ptr %data, i64 %i
  %cur8 = load i8, ptr %p8, align 1
  %v8 = add i8 %cur8, %prev8
  store i8 %v8, ptr %p8, align 1
  %i1 = add i64 %i, 1
  %m8 = icmp slt i64 %i1, %size
  br i1 %m8, label %u8_loop, label %done

chk_u16:
  %is_u16 = icmp eq i32 %dt, 1
  br i1 %is_u16, label %u16_chk, label %done
u16_chk:
  %n16 = lshr i64 %size, 1
  %u16_ok = icmp sgt i64 %n16, 0
  br i1 %u16_ok, label %u16_loop, label %done
u16_loop:
  %j = phi i64 [ 0, %u16_chk ], [ %j1, %u16_loop ]
  %prev16 = phi i16 [ 0, %u16_chk ], [ %v16, %u16_loop ]
  %p16 = getelementptr i16, ptr %data, i64 %j
  %cur16 = load i16, ptr %p16, align 1
  %v16 = add i16 %cur16, %prev16
  store i16 %v16, ptr %p16, align 1
  %j1 = add i64 %j, 1
  %m16 = icmp slt i64 %j1, %n16
  br i1 %m16, label %u16_loop, label %done

done:
  ret void
}

; Interleave planar channel block (src) into interleaved row-major dst with byte stride dstride.
; src layout: channel c, row y, col x -> element index ((c * vw + y) * uw + x).
define internal void @ptex_interleave(ptr %src, i32 %uw, i32 %vw, ptr %dst, i64 %dstride, i32 %dt, i32 %nchan) nounwind {
entry:
  %dsz32 = call i32 @ptex_data_size(i32 %dt)
  %dsz = sext i32 %dsz32 to i64
  %uw64 = sext i32 %uw to i64
  %vw64 = sext i32 %vw to i64
  %nc64 = sext i32 %nchan to i64
  %pxsz = mul i64 %nc64, %dsz
  %plane_elems = mul i64 %uw64, %vw64
  %plane_bytes = mul i64 %plane_elems, %dsz
  %row_src_bytes = mul i64 %uw64, %dsz
  br label %c_loop

c_loop:
  %c = phi i64 [ 0, %entry ], [ %c1, %c_next ]
  %c_done = icmp sge i64 %c, %nc64
  br i1 %c_done, label %fin, label %y_init

y_init:
  %src_c_off = mul i64 %c, %plane_bytes
  %dst_c_off = mul i64 %c, %dsz
  br label %y_loop

y_loop:
  %y = phi i64 [ 0, %y_init ], [ %y1, %y_next ]
  %y_done = icmp sge i64 %y, %vw64
  br i1 %y_done, label %c_next, label %x_init

x_init:
  %sy_off = mul i64 %y, %row_src_bytes
  %srow_off = add i64 %src_c_off, %sy_off
  %dy_off = mul i64 %y, %dstride
  %drow_off = add i64 %dy_off, %dst_c_off
  br label %x_loop

x_loop:
  %x = phi i64 [ 0, %x_init ], [ %x1, %x_next ]
  %x_done = icmp sge i64 %x, %uw64
  br i1 %x_done, label %y_next, label %x_copy

x_copy:
  %sx_off = mul i64 %x, %dsz
  %s_off = add i64 %srow_off, %sx_off
  %dx_off = mul i64 %x, %pxsz
  %d_off = add i64 %drow_off, %dx_off
  %sp = getelementptr i8, ptr %src, i64 %s_off
  %dp = getelementptr i8, ptr %dst, i64 %d_off
  %is1 = icmp eq i64 %dsz, 1
  br i1 %is1, label %cp1, label %chk2
cp1:
  %v1 = load i8, ptr %sp, align 1
  store i8 %v1, ptr %dp, align 1
  br label %x_next
chk2:
  %is2 = icmp eq i64 %dsz, 2
  br i1 %is2, label %cp2, label %cp4
cp2:
  %v2 = load i16, ptr %sp, align 1
  store i16 %v2, ptr %dp, align 1
  br label %x_next
cp4:
  %v4 = load i32, ptr %sp, align 1
  store i32 %v4, ptr %dp, align 1
  br label %x_next

x_next:
  %x1 = add i64 %x, 1
  br label %x_loop

y_next:
  %y1 = add i64 %y, 1
  br label %y_loop

c_next:
  %c1 = add i64 %c, 1
  br label %c_loop

fin:
  ret void
}

; Convert one interleaved pixel at %px_bytes to normalized float values in %out_floats.
define internal void @ptex_convert_pixel(ptr noalias captures(none) %px_bytes, i32 %dt, i32 %total_ch, i32 %first_chan, i32 %n_out, ptr noalias captures(none) %out_floats) nounwind {
entry:
  %n_ok = icmp sgt i32 %n_out, 0
  br i1 %n_ok, label %zero_loop, label %ret_done

zero_loop:
  %zi = phi i32 [ 0, %entry ], [ %zi1, %zero_loop ]
  %zi64 = zext nneg i32 %zi to i64
  %zp = getelementptr inbounds float, ptr %out_floats, i64 %zi64
  store float 0.0, ptr %zp, align 4
  %zi1 = add nuw nsw i32 %zi, 1
  %zm = icmp slt i32 %zi1, %n_out
  br i1 %zm, label %zero_loop, label %chk_range

chk_range:
  %fc_ok = icmp sge i32 %first_chan, 0
  %rem = sub i32 %total_ch, %first_chan
  %has_rem = icmp sgt i32 %rem, 0
  %go = and i1 %fc_ok, %has_rem
  br i1 %go, label %conv_init, label %ret_done

conv_init:
  %lt_rem = icmp slt i32 %n_out, %rem
  %cnt = select i1 %lt_rem, i32 %n_out, i32 %rem
  %dsz32 = call i32 @ptex_data_size(i32 %dt)
  %dsz = zext nneg i32 %dsz32 to i64
  %fc64 = zext nneg i32 %first_chan to i64
  %base_off = mul nuw nsw i64 %fc64, %dsz
  %base_p = getelementptr inbounds i8, ptr %px_bytes, i64 %base_off
  br label %conv_loop

conv_loop:
  %i = phi i32 [ 0, %conv_init ], [ %i1, %conv_next ]
  %i64 = zext nneg i32 %i to i64
  %off = mul nuw nsw i64 %i64, %dsz
  %sp = getelementptr inbounds i8, ptr %base_p, i64 %off
  %is_u8 = icmp eq i32 %dt, 0
  br i1 %is_u8, label %ld_u8, label %chk_u16

ld_u8:
  %b8 = load i8, ptr %sp, align 1
  %u8f = uitofp i8 %b8 to float
  %v_u8 = fmul contract nsz float %u8f, f0x3B808081 ; 1/255
  br label %st_val

chk_u16:
  %is_u16 = icmp eq i32 %dt, 1
  br i1 %is_u16, label %ld_u16, label %chk_half

ld_u16:
  %b16 = load i16, ptr %sp, align 1
  %u16f = uitofp i16 %b16 to float
  %v_u16 = fmul contract nsz float %u16f, f0x37800080 ; 1/65535
  br label %st_val

chk_half:
  %is_half = icmp eq i32 %dt, 2
  br i1 %is_half, label %ld_half, label %ld_f32

ld_half:
  %h16 = load i16, ptr %sp, align 1
  %v_half = call float @lml_half_to_f32(i16 %h16)
  br label %st_val

ld_f32:
  %v_f32 = load float, ptr %sp, align 1
  br label %st_val

st_val:
  %val = phi float [ %v_u8, %ld_u8 ], [ %v_u16, %ld_u16 ], [ %v_half, %ld_half ], [ %v_f32, %ld_f32 ]
  %dp = getelementptr inbounds float, ptr %out_floats, i64 %i64
  store float %val, ptr %dp, align 4
  br label %conv_next

conv_next:
  %i1 = add nuw nsw i32 %i, 1
  %more = icmp slt i32 %i1, %cnt
  br i1 %more, label %conv_loop, label %ret_done

ret_done:
  ret void
}

; Convert single channel %ch of pixel at %px to float (inlined into interior fast paths)
define internal float @ptex_load_chan(ptr noalias captures(none) %px, i32 %dt, i64 %ch) nounwind memory(read) alwaysinline {
entry:
  switch i32 %dt, label %ld_f32 [
    i32 0, label %ld_u8
    i32 1, label %ld_u16
    i32 2, label %ld_half
  ]
ld_u8:
  %p8 = getelementptr inbounds i8, ptr %px, i64 %ch
  %b8 = load i8, ptr %p8, align 1
  %u8f = uitofp i8 %b8 to float
  %v8 = fmul contract nsz float %u8f, f0x3B808081
  ret float %v8
ld_u16:
  %p16 = getelementptr inbounds i16, ptr %px, i64 %ch
  %b16 = load i16, ptr %p16, align 1
  %u16f = uitofp i16 %b16 to float
  %v16 = fmul contract nsz float %u16f, f0x37800080
  ret float %v16
ld_half:
  %ph = getelementptr inbounds i16, ptr %px, i64 %ch
  %bh = load i16, ptr %ph, align 1
  %vh = call float @lml_half_to_f32(i16 %bh)
  ret float %vh
ld_f32:
  %pf = getelementptr inbounds float, ptr %px, i64 %ch
  %vf = load float, ptr %pf, align 1
  ret float %vf
}

; Direct 4-tap bilinear interpolation of channel %ch across 4 in-tile pixel pointers
define internal float @ptex_bilerp_chan(ptr captures(none) %p00, ptr captures(none) %p10, ptr captures(none) %p01, ptr captures(none) %p11, i32 %dt, i64 %ch, float %w00, float %w10, float %w01, float %w11) nounwind memory(read) alwaysinline {
entry:
  switch i32 %dt, label %b_f32 [
    i32 0, label %b_u8
    i32 1, label %b_u16
    i32 2, label %b_half
  ]
b_u8:
  %u8p00 = getelementptr inbounds i8, ptr %p00, i64 %ch
  %u8p10 = getelementptr inbounds i8, ptr %p10, i64 %ch
  %u8p01 = getelementptr inbounds i8, ptr %p01, i64 %ch
  %u8p11 = getelementptr inbounds i8, ptr %p11, i64 %ch
  %u8_00 = load i8, ptr %u8p00, align 1
  %u8_10 = load i8, ptr %u8p10, align 1
  %u8_01 = load i8, ptr %u8p01, align 1
  %u8_11 = load i8, ptr %u8p11, align 1
  %f8_00 = uitofp i8 %u8_00 to float
  %f8_10 = uitofp i8 %u8_10 to float
  %f8_01 = uitofp i8 %u8_01 to float
  %f8_11 = uitofp i8 %u8_11 to float
  %s8_0 = fmul contract nsz float %w00, %f8_00
  %s8_1 = call contract nsz float @llvm.fmuladd.f32(float %w10, float %f8_10, float %s8_0)
  %s8_2 = call contract nsz float @llvm.fmuladd.f32(float %w01, float %f8_01, float %s8_1)
  %s8_3 = call contract nsz float @llvm.fmuladd.f32(float %w11, float %f8_11, float %s8_2)
  %r8 = fmul contract nsz float %s8_3, f0x3B808081
  ret float %r8
b_u16:
  %u16p00 = getelementptr inbounds i16, ptr %p00, i64 %ch
  %u16p10 = getelementptr inbounds i16, ptr %p10, i64 %ch
  %u16p01 = getelementptr inbounds i16, ptr %p01, i64 %ch
  %u16p11 = getelementptr inbounds i16, ptr %p11, i64 %ch
  %u16_00 = load i16, ptr %u16p00, align 1
  %u16_10 = load i16, ptr %u16p10, align 1
  %u16_01 = load i16, ptr %u16p01, align 1
  %u16_11 = load i16, ptr %u16p11, align 1
  %f16_00 = uitofp i16 %u16_00 to float
  %f16_10 = uitofp i16 %u16_10 to float
  %f16_01 = uitofp i16 %u16_01 to float
  %f16_11 = uitofp i16 %u16_11 to float
  %s16_0 = fmul contract nsz float %w00, %f16_00
  %s16_1 = call contract nsz float @llvm.fmuladd.f32(float %w10, float %f16_10, float %s16_0)
  %s16_2 = call contract nsz float @llvm.fmuladd.f32(float %w01, float %f16_01, float %s16_1)
  %s16_3 = call contract nsz float @llvm.fmuladd.f32(float %w11, float %f16_11, float %s16_2)
  %r16 = fmul contract nsz float %s16_3, f0x37800080
  ret float %r16
b_half:
  %hp00 = getelementptr inbounds i16, ptr %p00, i64 %ch
  %hp10 = getelementptr inbounds i16, ptr %p10, i64 %ch
  %hp01 = getelementptr inbounds i16, ptr %p01, i64 %ch
  %hp11 = getelementptr inbounds i16, ptr %p11, i64 %ch
  %h00 = load i16, ptr %hp00, align 1
  %h10 = load i16, ptr %hp10, align 1
  %h01 = load i16, ptr %hp01, align 1
  %h11 = load i16, ptr %hp11, align 1
  %fh00 = call float @lml_half_to_f32(i16 %h00)
  %fh10 = call float @lml_half_to_f32(i16 %h10)
  %fh01 = call float @lml_half_to_f32(i16 %h01)
  %fh11 = call float @lml_half_to_f32(i16 %h11)
  %sh0 = fmul contract nsz float %w00, %fh00
  %sh1 = call contract nsz float @llvm.fmuladd.f32(float %w10, float %fh10, float %sh0)
  %sh2 = call contract nsz float @llvm.fmuladd.f32(float %w01, float %fh01, float %sh1)
  %sh3 = call contract nsz float @llvm.fmuladd.f32(float %w11, float %fh11, float %sh2)
  ret float %sh3
b_f32:
  %fp00 = getelementptr inbounds float, ptr %p00, i64 %ch
  %fp10 = getelementptr inbounds float, ptr %p10, i64 %ch
  %fp01 = getelementptr inbounds float, ptr %p01, i64 %ch
  %fp11 = getelementptr inbounds float, ptr %p11, i64 %ch
  %ff00 = load float, ptr %fp00, align 1
  %ff10 = load float, ptr %fp10, align 1
  %ff01 = load float, ptr %fp01, align 1
  %ff11 = load float, ptr %fp11, align 1
  %sf0 = fmul contract nsz float %w00, %ff00
  %sf1 = call contract nsz float @llvm.fmuladd.f32(float %w10, float %ff10, float %sf0)
  %sf2 = call contract nsz float @llvm.fmuladd.f32(float %w01, float %ff01, float %sf1)
  %sf3 = call contract nsz float @llvm.fmuladd.f32(float %w11, float %ff11, float %sf2)
  ret float %sf3
}

; ============================================================================
; Open & Close Ptex File / Memory Buffer
; ============================================================================

define internal i32 @ptex_open_impl(ptr %buf, i64 %len, ptr %out_ptex, i1 %take_ownership) nounwind {
entry:
  %zlen = alloca i64, align 8
  %ext_buf = alloca [40 x i8], align 8
  %op_null = icmp eq ptr %out_ptex, null
  br i1 %op_null, label %fail, label %init_out

init_out:
  call void @llvm.memset.p0.i8.i64(ptr %out_ptex, i8 0, i64 112, i1 false)

  %buf_ok = icmp ne ptr %buf, null
  %ge64 = icmp sge i64 %len, 64
  %in_ok = and i1 %buf_ok, %ge64
  br i1 %in_ok, label %chk_hdr, label %fail

chk_hdr:
  %magic = load i32, ptr %buf, align 1
  %p_ver = getelementptr i8, ptr %buf, i64 4
  %p_mt = getelementptr i8, ptr %buf, i64 8
  %p_dt = getelementptr i8, ptr %buf, i64 12
  %p_ac = getelementptr i8, ptr %buf, i64 16
  %p_nc = getelementptr i8, ptr %buf, i64 20
  %p_nl = getelementptr i8, ptr %buf, i64 22
  %p_nf = getelementptr i8, ptr %buf, i64 24
  %p_ehs = getelementptr i8, ptr %buf, i64 28
  %p_fis = getelementptr i8, ptr %buf, i64 32
  %p_cds = getelementptr i8, ptr %buf, i64 36
  %p_lis = getelementptr i8, ptr %buf, i64 40
  %p_lds = getelementptr i8, ptr %buf, i64 48
  %p_mdz = getelementptr i8, ptr %buf, i64 56

  %ver = load i32, ptr %p_ver, align 1
  %mt = load i32, ptr %p_mt, align 1
  %dt = load i32, ptr %p_dt, align 1
  %ac = load i32, ptr %p_ac, align 1
  %nc16 = load i16, ptr %p_nc, align 1
  %nl16 = load i16, ptr %p_nl, align 1
  %nf = load i32, ptr %p_nf, align 1
  %ehs = load i32, ptr %p_ehs, align 1
  %fis = load i32, ptr %p_fis, align 1
  %cds = load i32, ptr %p_cds, align 1
  %lis = load i32, ptr %p_lis, align 1
  %lds = load i64, ptr %p_lds, align 1
  %mdz = load i32, ptr %p_mdz, align 1

  %ok_m = icmp eq i32 %magic, 2019914832 ; 'Ptex' LE 0x78657450
  %ok_v = icmp eq i32 %ver, 1
  %ok_mt = icmp ule i32 %mt, 1
  %ok_dt = icmp ule i32 %dt, 3
  %nc = zext i16 %nc16 to i32
  %nl = zext i16 %nl16 to i32
  ; Conservative DoS caps: 1 <= nchans <= 64, 1 <= nfaces <= 16777216
  %ok_nc0 = icmp sgt i32 %nc, 0
  %ok_nc1 = icmp sle i32 %nc, 64
  %ok_nc = and i1 %ok_nc0, %ok_nc1
  %ok_nl = icmp sgt i32 %nl, 0
  %ok_nf0 = icmp sgt i32 %nf, 0
  %ok_nf1 = icmp sle i32 %nf, 16777216
  %ok_nf = and i1 %ok_nf0, %ok_nf1
  %a0 = and i1 %ok_m, %ok_v
  %a1 = and i1 %ok_mt, %ok_dt
  %a2 = and i1 %ok_nc, %ok_nl
  %a01 = and i1 %a0, %a1
  %a23 = and i1 %a2, %ok_nf
  %hdr_ok = and i1 %a01, %a23
  br i1 %hdr_ok, label %read_ext, label %fail

read_ext:
  ; Copy extended header (up to 40 bytes)
  %ext_p0 = getelementptr [40 x i8], ptr %ext_buf, i64 0, i64 0
  call void @llvm.memset.p0.i8.i64(ptr %ext_p0, i8 0, i64 40, i1 false)
  %ehs64 = zext i32 %ehs to i64
  %rem_eh = sub i64 %len, 64
  %eh_fit = icmp ule i64 %ehs64, %rem_eh
  br i1 %eh_fit, label %copy_ext, label %fail

copy_ext:
  %gt40 = icmp ugt i64 %ehs64, 40
  %eh_cpy = select i1 %gt40, i64 40, i64 %ehs64
  %eh_src = getelementptr i8, ptr %buf, i64 64
  call void @llvm.memcpy.p0.p0.i64(ptr %ext_p0, ptr %eh_src, i64 %eh_cpy, i1 false)

  %ub_p = getelementptr i8, ptr %ext_p0, i64 0
  %vb_p = getelementptr i8, ptr %ext_p0, i64 4
  %ef_p = getelementptr i8, ptr %ext_p0, i64 6
  %lmdhz_p = getelementptr i8, ptr %ext_p0, i64 8
  %lmdd_p = getelementptr i8, ptr %ext_p0, i64 16
  %eds_p = getelementptr i8, ptr %ext_p0, i64 24
  %edp_p = getelementptr i8, ptr %ext_p0, i64 32

  %ub16 = load i16, ptr %ub_p, align 1
  %vb16 = load i16, ptr %vb_p, align 1
  %ef16 = load i16, ptr %ef_p, align 1
  %lmdhz32 = load i32, ptr %lmdhz_p, align 1
  %lmdd = load i64, ptr %lmdd_p, align 1
  %eds = load i64, ptr %eds_p, align 1
  %edp_hdr = load i64, ptr %edp_p, align 1

  %ub = zext i16 %ub16 to i32
  %vb = zext i16 %vb16 to i32
  %ef = zext i16 %ef16 to i32

  ; Compute section file offsets & validate bounds without signed overflow
  %fis64 = zext i32 %fis to i64
  %cds64 = zext i32 %cds to i64
  %lis64 = zext i32 %lis to i64
  %mdz64 = zext i32 %mdz to i64
  %lmdhz64 = zext i32 %lmdhz32 to i64

  %fi_pos = add i64 64, %ehs64
  %rem_fi = sub i64 %len, %fi_pos
  %ok_fi_b = icmp ule i64 %fis64, %rem_fi
  br i1 %ok_fi_b, label %chk_cd_b, label %fail

chk_cd_b:
  %cd_pos = add i64 %fi_pos, %fis64
  %rem_cd = sub i64 %len, %cd_pos
  %ok_cd_b = icmp ule i64 %cds64, %rem_cd
  br i1 %ok_cd_b, label %chk_li_b, label %fail

chk_li_b:
  %li_pos = add i64 %cd_pos, %cds64
  %rem_li = sub i64 %len, %li_pos
  %nl64 = sext i32 %nl to i64
  %need_lis = mul i64 %nl64, 16
  %ok_lis0 = icmp uge i64 %lis64, %need_lis
  %ok_lis1 = icmp ule i64 %lis64, %rem_li
  %ok_li_b = and i1 %ok_lis0, %ok_lis1
  br i1 %ok_li_b, label %chk_ld_b, label %fail

chk_ld_b:
  %ld_pos = add i64 %li_pos, %lis64
  %rem_ld = sub i64 %len, %ld_pos
  %ok_lds = icmp ule i64 %lds, %rem_ld
  br i1 %ok_lds, label %alloc_core, label %fail

alloc_core:
  %ld_end = add i64 %ld_pos, %lds
  br i1 %take_ownership, label %use_owned, label %copy_buf

copy_buf:
  ; Copy input buffer so LmlPtex owns its backing bytes cleanly
  %fcopy_alloc = call ptr @lml_alloc_zero(i64 %len)
  %fc_null = icmp eq ptr %fcopy_alloc, null
  br i1 %fc_null, label %fail, label %do_copy_buf

do_copy_buf:
  call void @llvm.memcpy.p0.p0.i64(ptr %fcopy_alloc, ptr %buf, i64 %len, i1 false)
  br label %use_owned

use_owned:
  %fcopy = phi ptr [ %buf, %alloc_core ], [ %fcopy_alloc, %do_copy_buf ]
  br label %init_fields

init_fields:
  %dsz = call i32 @ptex_data_size(i32 %dt)
  %pxsz = mul i32 %dsz, %nc

  %o0 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 0
  %o1 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 1
  %o2 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 2
  %o3 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 3
  %o4 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 4
  %o5 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 5
  %o6 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 6
  %o7 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 7
  %o8 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 8
  %o9 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 9
  %o10 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 10
  %o11 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 11
  store ptr %fcopy, ptr %o0, align 8
  store i64 %len, ptr %o1, align 8
  store i32 %mt, ptr %o2, align 4
  store i32 %dt, ptr %o3, align 4
  store i32 %ac, ptr %o4, align 4
  store i32 %nc, ptr %o5, align 4
  store i32 %nl, ptr %o6, align 4
  store i32 %nf, ptr %o7, align 4
  store i32 %pxsz, ptr %o8, align 4
  store i32 %ub, ptr %o9, align 4
  store i32 %vb, ptr %o10, align 4
  store i32 %ef, ptr %o11, align 4

  ; 1. Decompress FaceInfo array (nfaces * 20 bytes)
  %nf64 = sext i32 %nf to i64
  %fi_uncomp = mul i64 %nf64, 20
  %fi_arr = call ptr @lml_alloc_zero(i64 %fi_uncomp)
  %o12 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 12
  store ptr %fi_arr, ptr %o12, align 8
  %fi_null = icmp eq ptr %fi_arr, null
  br i1 %fi_null, label %fail_free, label %decomp_fi

decomp_fi:
  store i64 0, ptr %zlen, align 8
  %fi_src = getelementptr i8, ptr %fcopy, i64 %fi_pos
  %fi_ok = call i32 @lml_zlib_decompress(ptr %fi_src, i64 %fis64, ptr %fi_arr, i64 %fi_uncomp, ptr %zlen)
  %fi_dl = load i64, ptr %zlen, align 8
  %fi_g0 = icmp ne i32 %fi_ok, 0
  %fi_g1 = icmp eq i64 %fi_dl, %fi_uncomp
  %fi_good = and i1 %fi_g0, %fi_g1
  br i1 %fi_good, label %read_const, label %fail_free

read_const:
  ; 2. Decompress ConstData (nfaces * pixelsize bytes; cap at 256 MiB)
  %pxsz64 = sext i32 %pxsz to i64
  %cd_uncomp = mul i64 %nf64, %pxsz64
  %cd_cap_ok = icmp sle i64 %cd_uncomp, 268435456
  br i1 %cd_cap_ok, label %alloc_cd, label %fail_free
alloc_cd:
  %cd_arr = call ptr @lml_alloc_zero(i64 %cd_uncomp)
  %o13 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 13
  store ptr %cd_arr, ptr %o13, align 8
  %cd_null = icmp eq ptr %cd_arr, null
  br i1 %cd_null, label %fail_free, label %decomp_cd

decomp_cd:
  store i64 0, ptr %zlen, align 8
  %cd_src = getelementptr i8, ptr %fcopy, i64 %cd_pos
  %cd_ok = call i32 @lml_zlib_decompress(ptr %cd_src, i64 %cds64, ptr %cd_arr, i64 %cd_uncomp, ptr %zlen)
  %cd_dl = load i64, ptr %zlen, align 8
  %cd_g0 = icmp ne i32 %cd_ok, 0
  %cd_g1 = icmp eq i64 %cd_dl, %cd_uncomp
  %cd_good = and i1 %cd_g0, %cd_g1
  br i1 %cd_good, label %read_levels, label %fail_free

read_levels:
  ; 3. Read LevelInfo array & compute per-level file offsets
  %li_arr = call ptr @lml_alloc_zero(i64 %need_lis)
  %lo_bytes = shl i64 %nl64, 3
  %lo_arr = call ptr @lml_alloc_zero(i64 %lo_bytes)
  %o14 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 14
  %o15 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 15
  store ptr %li_arr, ptr %o14, align 8
  store ptr %lo_arr, ptr %o15, align 8
  %li_ok = icmp ne ptr %li_arr, null
  %lo_ok = icmp ne ptr %lo_arr, null
  %lilo_ok = and i1 %li_ok, %lo_ok
  br i1 %lilo_ok, label %copy_levels, label %fail_free

copy_levels:
  %li_src = getelementptr i8, ptr %fcopy, i64 %li_pos
  call void @llvm.memcpy.p0.p0.i64(ptr %li_arr, ptr %li_src, i64 %need_lis, i1 false)
  br label %lv_loop

lv_loop:
  %li = phi i64 [ 0, %copy_levels ], [ %li1, %lv_next ]
  %lpos = phi i64 [ %ld_pos, %copy_levels ], [ %lpos1, %lv_next ]
  %lop = getelementptr i64, ptr %lo_arr, i64 %li
  store i64 %lpos, ptr %lop, align 8
  %lip_sz = getelementptr %struct.LmlPtexLevelInfo, ptr %li_arr, i64 %li, i32 0
  %lv_sz = load i64, ptr %lip_sz, align 1
  %lv_nn = icmp sge i64 %lv_sz, 0
  %lv_rem = sub i64 %ld_end, %lpos
  %lv_fit = icmp ule i64 %lv_sz, %lv_rem
  %lv_ok = and i1 %lv_nn, %lv_fit
  br i1 %lv_ok, label %lv_next, label %fail_free
lv_next:
  %lpos1 = add i64 %lpos, %lv_sz
  %li1 = add i64 %li, 1
  %lmore = icmp slt i64 %li1, %nl64
  br i1 %lmore, label %lv_loop, label %read_l0

read_l0:
  ; 4. Read Level 0 FaceDataHeaders & compute Level 0 face data offsets
  %l0_lhs_p = getelementptr %struct.LmlPtexLevelInfo, ptr %li_arr, i64 0, i32 1
  %l0_nf_p = getelementptr %struct.LmlPtexLevelInfo, ptr %li_arr, i64 0, i32 2
  %l0_lhs32 = load i32, ptr %l0_lhs_p, align 1
  %l0_nf32 = load i32, ptr %l0_nf_p, align 1
  %l0_lhs = zext i32 %l0_lhs32 to i64
  %l0_nf = zext i32 %l0_nf32 to i64
  %l0_ok_nf = icmp eq i64 %l0_nf, %nf64
  %rem_l0 = sub i64 %len, %ld_pos
  %l0_ok_b = icmp ule i64 %l0_lhs, %rem_l0
  %l0_ok = and i1 %l0_ok_nf, %l0_ok_b
  br i1 %l0_ok, label %decomp_l0, label %fail_free

decomp_l0:
  %l0_hdr_end = add i64 %ld_pos, %l0_lhs
  %fdh_bytes = shl i64 %nf64, 2
  %fdh_arr = call ptr @lml_alloc_zero(i64 %fdh_bytes)
  %off_bytes = shl i64 %nf64, 3
  %off_arr = call ptr @lml_alloc_zero(i64 %off_bytes)
  %faces_bytes0 = shl i64 %nf64, 4 ; sizeof(LmlPtexFaceData) == 16
  %faces_bytes = add i64 %faces_bytes0, 32 ; + sizeof(%struct.PtexMipStore) trailer
  %faces_arr = call ptr @lml_alloc_zero(i64 %faces_bytes)
  %o16 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 16
  %o17 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 17
  %o18 = getelementptr %struct.LmlPtex, ptr %out_ptex, i64 0, i32 18
  store ptr %fdh_arr, ptr %o16, align 8
  store ptr %off_arr, ptr %o17, align 8
  store ptr %faces_arr, ptr %o18, align 8
  %al_f0 = icmp ne ptr %fdh_arr, null
  %al_f1 = icmp ne ptr %off_arr, null
  %al_f2 = icmp ne ptr %faces_arr, null
  %al_f01 = and i1 %al_f0, %al_f1
  %al_all = and i1 %al_f01, %al_f2
  br i1 %al_all, label %decomp_l0_run, label %fail_free

decomp_l0_run:
  store i64 0, ptr %zlen, align 8
  %l0_src = getelementptr i8, ptr %fcopy, i64 %ld_pos
  %fdh_ok = call i32 @lml_zlib_decompress(ptr %l0_src, i64 %l0_lhs, ptr %fdh_arr, i64 %fdh_bytes, ptr %zlen)
  %fdh_dl = load i64, ptr %zlen, align 8
  %fdh_g0 = icmp ne i32 %fdh_ok, 0
  %fdh_g1 = icmp eq i64 %fdh_dl, %fdh_bytes
  %fdh_good = and i1 %fdh_g0, %fdh_g1
  br i1 %fdh_good, label %comp_offs, label %fail_free

comp_offs:
  br label %off_loop
off_loop:
  %oi = phi i64 [ 0, %comp_offs ], [ %oi1, %off_loop ]
  %cur_off = phi i64 [ %l0_hdr_end, %comp_offs ], [ %next_off, %off_loop ]
  %ofp = getelementptr i64, ptr %off_arr, i64 %oi
  store i64 %cur_off, ptr %ofp, align 8
  %fdp = getelementptr i32, ptr %fdh_arr, i64 %oi
  %fdv = load i32, ptr %fdp, align 4
  %bsz32 = and i32 %fdv, 1073741823 ; 0x3FFFFFFF
  %bsz64 = zext i32 %bsz32 to i64
  %next_off = add i64 %cur_off, %bsz64
  %oi1 = add i64 %oi, 1
  %omore = icmp slt i64 %oi1, %nf64
  br i1 %omore, label %off_loop, label %init_mip_store

init_mip_store:
  ; Build rfaceids from original on-disk FaceInfo before EditData overwrites fi_arr.
  %mi_ok = call i32 @ptex_mip_store_init(ptr %out_ptex)
  %mi_good = icmp ne i32 %mi_ok, 0
  br i1 %mi_good, label %scan_edits, label %fail_free

scan_edits:
  ; 5. Apply optional EditData section safely without signed overflow or negative offsets
  %rem_e0 = sub i64 %len, %ld_end
  %fit_md = icmp ule i64 %mdz64, %rem_e0
  br i1 %fit_md, label %se_s1, label %se_no_base
se_s1:
  %rem_e1 = sub i64 %rem_e0, %mdz64
  %fit_bar = icmp uge i64 %rem_e1, 8
  br i1 %fit_bar, label %se_s2, label %se_no_base
se_s2:
  %rem_e2 = sub i64 %rem_e1, 8
  %fit_lmdh = icmp ule i64 %lmdhz64, %rem_e2
  br i1 %fit_lmdh, label %se_s3, label %se_no_base
se_s3:
  %rem_e3 = sub i64 %rem_e2, %lmdhz64
  %fit_lmdd = icmp ule i64 %lmdd, %rem_e3
  br i1 %fit_lmdd, label %se_have_base, label %se_no_base
se_have_base:
  %rem_e4 = sub i64 %rem_e3, %lmdd
  %p_a3_ok = sub i64 %len, %rem_e4
  br label %se_pick_start
se_no_base:
  br label %se_pick_start

se_pick_start:
  %p_a3 = phi i64 [ %p_a3_ok, %se_have_base ], [ %len, %se_no_base ]
  ; Reject negative or out-of-range edp_hdr; only advance ed_start if edp_hdr in (p_a3, len]
  %edp_in_range0 = icmp ule i64 %edp_hdr, %len
  %edp_gt_base = icmp ugt i64 %edp_hdr, %p_a3
  %use_hdr_edp = and i1 %edp_in_range0, %edp_gt_base
  %ed_start = select i1 %use_hdr_edp, i64 %edp_hdr, i64 %p_a3
  ; If edp_hdr < 0 or edp_hdr > len, skip edits cleanly (corrupt extheader editdatapos)
  %edp_bad = icmp ugt i64 %edp_hdr, %len
  br i1 %edp_bad, label %ok_ret, label %se_pick_end

se_pick_end:
  %has_ed_sz = icmp ugt i64 %edp_hdr, 0
  %rem_ed = sub i64 %len, %ed_start
  %eds_fits = icmp ule i64 %eds, %rem_ed
  %ed_hdr_end = add i64 %ed_start, %eds
  %ed_lim = select i1 %eds_fits, i64 %ed_hdr_end, i64 %len
  %ed_end = select i1 %has_ed_sz, i64 %ed_lim, i64 %len
  br label %ed_loop

ed_loop:
  %ep = phi i64 [ %ed_start, %se_pick_end ], [ %ep_next, %ed_step_done ]
  %ep_rem = sub i64 %ed_end, %ep
  %ed_inb = icmp sge i64 %ep_rem, 5
  br i1 %ed_inb, label %ed_read, label %ok_ret

ed_read:
  %ep5 = add i64 %ep, 5
  %et_p = getelementptr i8, ptr %fcopy, i64 %ep
  %et = load i8, ptr %et_p, align 1
  %es_off = add i64 %ep, 1
  %es_p = getelementptr i8, ptr %fcopy, i64 %es_off
  %es32 = load i32, ptr %es_p, align 1
  %es_z = icmp eq i32 %es32, 0
  br i1 %es_z, label %ok_ret, label %ed_body

ed_body:
  %es64 = zext i32 %es32 to i64
  %rem_body = sub i64 %ed_end, %ep5
  %fit_ed = icmp ule i64 %es64, %rem_body
  %ep_next = add i64 %ep5, %es64
  br i1 %fit_ed, label %ed_chk_face, label %ok_ret

ed_chk_face:
  %is_fe = icmp eq i8 %et, 0
  br i1 %is_fe, label %ed_face, label %ed_step_done

ed_face:
  %need_fe = add i64 28, %pxsz64
  %fe_end = add i64 %ep5, %need_fe
  %fe_fit = icmp sle i64 %fe_end, %ep_next
  br i1 %fe_fit, label %ed_face_apply, label %ed_step_done

ed_face_apply:
  %fid_p = getelementptr i8, ptr %fcopy, i64 %ep5
  %efid = load i32, ptr %fid_p, align 1
  %efid_ok = icmp ult i32 %efid, %nf
  br i1 %efid_ok, label %ed_face_do, label %ed_step_done

ed_face_do:
  %efid64 = zext i32 %efid to i64
  %efi_src_off = add i64 %ep5, 4
  %efi_src = getelementptr i8, ptr %fcopy, i64 %efi_src_off
  %efi_dst = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %efid64
  call void @llvm.memcpy.p0.p0.i64(ptr %efi_dst, ptr %efi_src, i64 20, i1 false)
  %efl_p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %efid64, i32 3
  %efl0 = load i8, ptr %efl_p, align 1
  %efl1 = or i8 %efl0, 2 ; flag_hasedits
  store i8 %efl1, ptr %efl_p, align 1

  %ecd_src_off = add i64 %ep5, 28
  %ecd_src = getelementptr i8, ptr %fcopy, i64 %ecd_src_off
  %ecd_dst_off = mul i64 %efid64, %pxsz64
  %ecd_dst = getelementptr i8, ptr %cd_arr, i64 %ecd_dst_off
  call void @llvm.memcpy.p0.p0.i64(ptr %ecd_dst, ptr %ecd_src, i64 %pxsz64, i1 false)

  %e_const = and i8 %efl1, 1
  %e_not_const = icmp eq i8 %e_const, 0
  br i1 %e_not_const, label %ed_face_data, label %ed_step_done

ed_face_data:
  %efdh_off = add i64 %ep5, 24
  %efdh_p = getelementptr i8, ptr %fcopy, i64 %efdh_off
  %efdh_v = load i32, ptr %efdh_p, align 1
  %efdh_dst = getelementptr i32, ptr %fdh_arr, i64 %efid64
  store i32 %efdh_v, ptr %efdh_dst, align 4
  %eoff_dst = getelementptr i64, ptr %off_arr, i64 %efid64
  store i64 %fe_end, ptr %eoff_dst, align 8
  br label %ed_step_done

ed_step_done:
  br label %ed_loop

ok_ret:
  ret i32 1

fail_free:
  call void @lml_ptex_free(ptr %out_ptex)
  ret i32 0

fail:
  br i1 %take_ownership, label %fail_owned, label %ret_fail0
fail_owned:
  call void @lml_free(ptr %buf)
  br label %ret_fail0
ret_fail0:
  ret i32 0
}

; API: Copy borrowed bytes into a fresh 112-byte, 8-aligned handle. On success (1) close with `lml_ptex_free`.
define dso_local i32 @lml_ptex_open_mem(ptr %buf, i64 %len, ptr %out_ptex) nounwind {
entry:
  %ok = call i32 @ptex_open_impl(ptr %buf, i64 %len, ptr %out_ptex, i1 false)
  ret i32 %ok
}

; API: Open a terminated UTF-8 path into a fresh 112-byte, 8-aligned handle. On success (1) close with `lml_ptex_free`.
define dso_local i32 @lml_ptex_open(ptr %path, ptr %out_ptex) nounwind {
entry:
  %flen = alloca i64, align 8
  %op_null = icmp eq ptr %out_ptex, null
  br i1 %op_null, label %ret0_raw, label %do_rd
do_rd:
  %buf = call ptr @lml_fs_read_file_alloc(ptr %path, ptr %flen)
  %is_null = icmp eq ptr %buf, null
  br i1 %is_null, label %fail, label %do_open
do_open:
  %len = load i64, ptr %flen, align 8
  %ok = call i32 @ptex_open_impl(ptr %buf, i64 %len, ptr %out_ptex, i1 true)
  ret i32 %ok
fail:
  call void @llvm.memset.p0.i8.i64(ptr %out_ptex, i8 0, i64 112, i1 false)
  br label %ret0_raw
ret0_raw:
  ret i32 0
}

; API: Close the handle after all sampling threads finish. Cached face data becomes invalid.
define dso_local void @lml_ptex_free(ptr %ptex) nounwind {
entry:
  %pt_null = icmp eq ptr %ptex, null
  br i1 %pt_null, label %ret_void, label %start_free
start_free:
  %p_nf = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 7
  %p_faces = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 18
  %nf = load i32, ptr %p_nf, align 4
  %faces = load ptr, ptr %p_faces, align 8
  %has_f = icmp ne ptr %faces, null
  %pos_nf = icmp sgt i32 %nf, 0
  %do_f = and i1 %has_f, %pos_nf
  br i1 %do_f, label %floop, label %free_arrs

floop:
  %i = phi i32 [ 0, %start_free ], [ %i1, %fnext ]
  %i64 = sext i32 %i to i64
  %dp = getelementptr %struct.LmlPtexFaceData, ptr %faces, i64 %i64, i32 0
  %op = getelementptr %struct.LmlPtexFaceData, ptr %faces, i64 %i64, i32 5
  %d = load ptr, ptr %dp, align 8
  %state = load i8, ptr %op, align 1
  %nz_d = icmp ne ptr %d, null
  %is_o = icmp eq i8 %state, 3 ; 3 = ready_owned
  %do_fr = and i1 %nz_d, %is_o
  br i1 %do_fr, label %fr_one, label %fnext
fr_one:
  call void @lml_free(ptr %d)
  br label %fnext
fnext:
  %i1 = add i32 %i, 1
  %more = icmp slt i32 %i1, %nf
  br i1 %more, label %floop, label %free_arrs

free_arrs:
  %p0 = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 0
  %p12 = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 12
  %p13 = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 13
  %p14 = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 14
  %p15 = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 15
  %p16 = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 16
  %p17 = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 17
  %v0 = load ptr, ptr %p0, align 8
  %v12 = load ptr, ptr %p12, align 8
  %v13 = load ptr, ptr %p13, align 8
  %v14 = load ptr, ptr %p14, align 8
  %v15 = load ptr, ptr %p15, align 8
  %v16 = load ptr, ptr %p16, align 8
  %v17 = load ptr, ptr %p17, align 8
  %c0 = icmp ne ptr %v0, null
  br i1 %c0, label %f0, label %s12
f0:
  call void @lml_free(ptr %v0)
  br label %s12
s12:
  %c12 = icmp ne ptr %v12, null
  br i1 %c12, label %f12, label %s13
f12:
  call void @lml_free(ptr %v12)
  br label %s13
s13:
  %c13 = icmp ne ptr %v13, null
  br i1 %c13, label %f13, label %s14
f13:
  call void @lml_free(ptr %v13)
  br label %s14
s14:
  %c14 = icmp ne ptr %v14, null
  br i1 %c14, label %f14, label %s15
f14:
  call void @lml_free(ptr %v14)
  br label %s15
s15:
  %c15 = icmp ne ptr %v15, null
  br i1 %c15, label %f15, label %s16
f15:
  call void @lml_free(ptr %v15)
  br label %s16
s16:
  %c16 = icmp ne ptr %v16, null
  br i1 %c16, label %f16, label %s17
f16:
  call void @lml_free(ptr %v16)
  br label %s17
s17:
  %c17 = icmp ne ptr %v17, null
  br i1 %c17, label %f17, label %s17_mip
f17:
  call void @lml_free(ptr %v17)
  br label %s17_mip
s17_mip:
  %p_nl_f = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 6
  %nl_f = load i32, ptr %p_nl_f, align 4
  br i1 %has_f, label %free_mip_tr, label %s18
free_mip_tr:
  call void @ptex_mip_store_free(ptr %faces, i32 %nf, i32 %nl_f)
  br label %s18
s18:
  br i1 %has_f, label %f18, label %fin
f18:
  call void @lml_free(ptr %faces)
  br label %fin
fin:
  call void @llvm.memset.p0.i8.i64(ptr %ptex, i8 0, i64 112, i1 false)
  br label %ret_void
ret_void:
  ret void
}

; ============================================================================
; Accessors
; ============================================================================

; API: Return the number of faces in the open handle. Valid indices start at zero and exclude this count.
define dso_local i32 @lml_ptex_num_faces(ptr captures(address_is_null) %ptex) nounwind memory(read) {
entry:
  %pn = icmp eq ptr %ptex, null
  br i1 %pn, label %ret0, label %go
go:
  %p = getelementptr inbounds %struct.LmlPtex, ptr %ptex, i64 0, i32 7
  %v = load i32, ptr %p, align 4
  ret i32 %v
ret0:
  ret i32 0
}

; API: Read the channel count (1–64) before choosing a channel range for lookup.
define dso_local i32 @lml_ptex_num_channels(ptr captures(address_is_null) %ptex) nounwind memory(read) {
entry:
  %pn = icmp eq ptr %ptex, null
  br i1 %pn, label %ret0, label %go
go:
  %p = getelementptr inbounds %struct.LmlPtex, ptr %ptex, i64 0, i32 5
  %v = load i32, ptr %p, align 4
  ret i32 %v
ret0:
  ret i32 0
}

; API: Identify triangle (0) versus quad (1) face layout; affects interpolation at boundaries.
define dso_local i32 @lml_ptex_mesh_type(ptr captures(address_is_null) %ptex) nounwind memory(read) {
entry:
  %pn = icmp eq ptr %ptex, null
  br i1 %pn, label %ret0, label %go
go:
  %p = getelementptr inbounds %struct.LmlPtex, ptr %ptex, i64 0, i32 2
  %v = load i32, ptr %p, align 4
  ret i32 %v
ret0:
  ret i32 0
}

; API: Return stored scalar encoding: 0=u8, 1=u16, 2=binary16, 3=float. Evaluation outputs floats.
define dso_local i32 @lml_ptex_data_type(ptr captures(address_is_null) %ptex) nounwind memory(read) {
entry:
  %pn = icmp eq ptr %ptex, null
  br i1 %pn, label %ret0, label %go
go:
  %p = getelementptr inbounds %struct.LmlPtex, ptr %ptex, i64 0, i32 3
  %v = load i32, ptr %p, align 4
  ret i32 %v
ret0:
  ret i32 0
}

; API: Write U and V resolution to two i32 slots for the specified face. Pass a valid face index.
define dso_local i32 @lml_ptex_face_resolution(ptr %ptex, i32 %faceid, ptr %out_u, ptr %out_v) nounwind {
entry:
  %pn = icmp eq ptr %ptex, null
  %un = icmp eq ptr %out_u, null
  %vn = icmp eq ptr %out_v, null
  %b0 = or i1 %pn, %un
  %bad_arg = or i1 %b0, %vn
  br i1 %bad_arg, label %fail_raw, label %chk_fid
chk_fid:
  %p_nf = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 7
  %nf = load i32, ptr %p_nf, align 4
  %ok0 = icmp sge i32 %faceid, 0
  %ok1 = icmp slt i32 %faceid, %nf
  %ok = and i1 %ok0, %ok1
  br i1 %ok, label %do_get, label %fail
do_get:
  %p_fi = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 12
  %fi = load ptr, ptr %p_fi, align 8
  %fi_null = icmp eq ptr %fi, null
  br i1 %fi_null, label %fail, label %rd_fi
rd_fi:
  %f64 = sext i32 %faceid to i64
  %up = getelementptr %struct.LmlPtexFaceInfo, ptr %fi, i64 %f64, i32 0
  %vp = getelementptr %struct.LmlPtexFaceInfo, ptr %fi, i64 %f64, i32 1
  %ul = load i8, ptr %up, align 1
  %vl = load i8, ptr %vp, align 1
  %ul_ok = icmp ule i8 %ul, 20
  %vl_ok = icmp ule i8 %vl, 20
  %res_ok = and i1 %ul_ok, %vl_ok
  br i1 %res_ok, label %res_valid, label %fail
res_valid:
  %ul32 = zext i8 %ul to i32
  %vl32 = zext i8 %vl to i32
  %ru = shl i32 1, %ul32
  %rv = shl i32 1, %vl32
  store i32 %ru, ptr %out_u, align 4
  store i32 %rv, ptr %out_v, align 4
  ret i32 1
fail:
  store i32 0, ptr %out_u, align 4
  store i32 0, ptr %out_v, align 4
  ret i32 0
fail_raw:
  ret i32 0
}

; API: Test whether this face is encoded as constant data; this is not a content comparison.
define dso_local i32 @lml_ptex_face_is_constant(ptr %ptex, i32 %faceid) nounwind memory(read) {
entry:
  %pn = icmp eq ptr %ptex, null
  br i1 %pn, label %ret0, label %chk_fid
chk_fid:
  %p_nf = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 7
  %nf = load i32, ptr %p_nf, align 4
  %ok0 = icmp sge i32 %faceid, 0
  %ok1 = icmp slt i32 %faceid, %nf
  %ok = and i1 %ok0, %ok1
  br i1 %ok, label %do_get, label %ret0
do_get:
  %p_fi = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 12
  %fi = load ptr, ptr %p_fi, align 8
  %fi_null = icmp eq ptr %fi, null
  br i1 %fi_null, label %ret0, label %rd_fl
rd_fl:
  %f64 = sext i32 %faceid to i64
  %fp = getelementptr %struct.LmlPtexFaceInfo, ptr %fi, i64 %f64, i32 3
  %fl = load i8, ptr %fp, align 1
  %c = and i8 %fl, 1
  %r = zext i8 %c to i32
  ret i32 %r
ret0:
  ret i32 0
}

; ============================================================================
; Lazy Face Decoder (Constant / Zipped / DiffZipped / Tiled)
; ============================================================================

; Decode one non-tiled block (Constant/Zipped/DiffZipped) into dst with byte stride dstride.
define internal i32 @ptex_decode_block_into(ptr %ptex, i64 %file_off, i32 %fdh, i32 %uw, i32 %vw, ptr %dst, i64 %dstride) nounwind {
entry:
  %zlen = alloca i64, align 8
  %p_buf = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 0
  %p_len = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 1
  %p_dt = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 3
  %p_nc = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 5
  %p_px = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 8
  %fbuf = load ptr, ptr %p_buf, align 8
  %flen = load i64, ptr %p_len, align 8
  %dt = load i32, ptr %p_dt, align 4
  %nc = load i32, ptr %p_nc, align 4
  %pxsz = load i32, ptr %p_px, align 4
  %pxsz64 = sext i32 %pxsz to i64

  %bsz32 = and i32 %fdh, 1073741823
  %bsz = zext i32 %bsz32 to i64
  %enc = lshr i32 %fdh, 30
  %off_ok = icmp ule i64 %file_off, %flen
  %rem_f = sub i64 %flen, %file_off
  %bsz_ok = icmp ule i64 %bsz, %rem_f
  %inb = and i1 %off_ok, %bsz_ok
  br i1 %inb, label %dispatch, label %fail

dispatch:
  %src = getelementptr i8, ptr %fbuf, i64 %file_off
  %is_const = icmp eq i32 %enc, 0
  br i1 %is_const, label %do_const, label %chk_zip

do_const:
  %c_fit = icmp sge i64 %bsz, %pxsz64
  br i1 %c_fit, label %fill_const, label %fail
fill_const:
  %uw64c = sext i32 %uw to i64
  %vw64c = sext i32 %vw to i64
  br label %cy_loop
cy_loop:
  %cy = phi i64 [ 0, %fill_const ], [ %cy1, %cy_next ]
  %cy_done = icmp sge i64 %cy, %vw64c
  br i1 %cy_done, label %ok, label %cx_init
cx_init:
  %crow = mul i64 %cy, %dstride
  br label %cx_loop
cx_loop:
  %cx = phi i64 [ 0, %cx_init ], [ %cx1, %cx_loop ]
  %cx_off = mul i64 %cx, %pxsz64
  %cd_off = add i64 %crow, %cx_off
  %cdp = getelementptr i8, ptr %dst, i64 %cd_off
  call void @llvm.memcpy.p0.p0.i64(ptr %cdp, ptr %src, i64 %pxsz64, i1 false)
  %cx1 = add i64 %cx, 1
  %cx_m = icmp slt i64 %cx1, %uw64c
  br i1 %cx_m, label %cx_loop, label %cy_next
cy_next:
  %cy1 = add i64 %cy, 1
  br label %cy_loop

chk_zip:
  %is_z = icmp eq i32 %enc, 1
  %is_dz = icmp eq i32 %enc, 2
  %ok_z = or i1 %is_z, %is_dz
  br i1 %ok_z, label %do_zip, label %fail

do_zip:
  %uw64 = sext i32 %uw to i64
  %vw64 = sext i32 %vw to i64
  %npix = mul i64 %uw64, %vw64
  %unpacked = mul i64 %npix, %pxsz64
  %tmp = call ptr @lml_alloc_zero(i64 %unpacked)
  %t_null = icmp eq ptr %tmp, null
  br i1 %t_null, label %fail, label %run_inf

run_inf:
  store i64 0, ptr %zlen, align 8
  %inf_ok = call i32 @lml_zlib_decompress(ptr %src, i64 %bsz, ptr %tmp, i64 %unpacked, ptr %zlen)
  %dl = load i64, ptr %zlen, align 8
  %ig0 = icmp ne i32 %inf_ok, 0
  %ig1 = icmp eq i64 %dl, %unpacked
  %ig = and i1 %ig0, %ig1
  br i1 %ig, label %maybe_diff, label %fail_tmp

maybe_diff:
  br i1 %is_dz, label %run_diff, label %run_il

run_diff:
  call void @ptex_decode_diff(ptr %tmp, i64 %unpacked, i32 %dt)
  br label %run_il

run_il:
  call void @ptex_interleave(ptr %tmp, i32 %uw, i32 %vw, ptr %dst, i64 %dstride, i32 %dt, i32 %nc)
  call void @lml_free(ptr %tmp)
  br label %ok

fail_tmp:
  call void @lml_free(ptr %tmp)
  br label %fail

ok:
  ret i32 1
fail:
  ret i32 0
}

; Decode one face (Constant/Zipped/DiffZipped/Tiled) at (ul8, vl8) into entry_p.
; Caller owns the atomic state transition (state_p is 1=loading).
define internal ptr @ptex_decode_face_into_slot(ptr %ptex, i32 %fdh, i64 %foff, i8 %ul8, i8 %vl8, ptr %entry_p) nounwind {
entry:
  %zlen = alloca i64, align 8
  %dp = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 0
  %state_p = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 5
  %p_buf = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 0
  %p_len = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 1
  %p_px = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 8
  %fbuf = load ptr, ptr %p_buf, align 8
  %flen = load i64, ptr %p_len, align 8
  %pxsz = load i32, ptr %p_px, align 4
  %pxsz64 = sext i32 %pxsz to i64
  %enc = lshr i32 %fdh, 30
  %ul32 = zext i8 %ul8 to i32
  %vl32 = zext i8 %vl8 to i32
  %ul_ok = icmp ule i32 %ul32, 20
  %vl_ok = icmp ule i32 %vl32, 20
  %uv_sum = add i32 %ul32, %vl32
  %uv_cap = icmp ule i32 %uv_sum, 24 ; <= 16M pixels per face
  %uv_ok0 = and i1 %ul_ok, %vl_ok
  %uv_ok = and i1 %uv_ok0, %uv_cap
  br i1 %uv_ok, label %decode_sz, label %decode_fail

decode_sz:
  %uw = shl i32 1, %ul32
  %vw = shl i32 1, %vl32
  %uw64 = sext i32 %uw to i64
  %vw64 = sext i32 %vw to i64
  %stride = mul i64 %uw64, %pxsz64
  %tot_bytes = mul i64 %stride, %vw64
  %tot_ok = icmp sle i64 %tot_bytes, 268435456
  br i1 %tot_ok, label %chk_const_enc, label %decode_fail

chk_const_enc:
  %is_const_enc = icmp eq i32 %enc, 0
  br i1 %is_const_enc, label %dec_const_enc, label %chk_tiled

dec_const_enc:
  %ce_bsz32 = and i32 %fdh, 1073741823
  %ce_bsz = zext i32 %ce_bsz32 to i64
  %ce_off_ok = icmp ule i64 %foff, %flen
  %ce_rem = sub i64 %flen, %foff
  %ce_blk_ge = icmp uge i64 %ce_bsz, %pxsz64
  %ce_blk_in = icmp ule i64 %ce_bsz, %ce_rem
  %ce_ok0 = and i1 %ce_off_ok, %ce_blk_ge
  %ce_ok = and i1 %ce_ok0, %ce_blk_in
  br i1 %ce_ok, label %ce_copy, label %decode_fail
ce_copy:
  %cbuf = call ptr @lml_alloc_zero(i64 %pxsz64)
  %cb_null = icmp eq ptr %cbuf, null
  br i1 %cb_null, label %decode_fail, label %ce_store
ce_store:
  %csrc = getelementptr i8, ptr %fbuf, i64 %foff
  call void @llvm.memcpy.p0.p0.i64(ptr %cbuf, ptr %csrc, i64 %pxsz64, i1 false)
  %ce1 = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 1
  %ce2 = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 2
  %ce3 = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 3
  %ce4 = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 4
  store ptr %cbuf, ptr %dp, align 8
  store i32 %pxsz, ptr %ce1, align 4
  store i8 0, ptr %ce2, align 1
  store i8 0, ptr %ce3, align 1
  store i8 1, ptr %ce4, align 1
  store atomic i8 3, ptr %state_p release, align 1
  ret ptr %entry_p

chk_tiled:
  %is_tiled = icmp eq i32 %enc, 3
  br i1 %is_tiled, label %dec_tiled, label %dec_packed

dec_packed:
  %pbuf = call ptr @lml_alloc_zero(i64 %tot_bytes)
  %pb_null = icmp eq ptr %pbuf, null
  br i1 %pb_null, label %decode_fail, label %run_packed
run_packed:
  %pok = call i32 @ptex_decode_block_into(ptr %ptex, i64 %foff, i32 %fdh, i32 %uw, i32 %vw, ptr %pbuf, i64 %stride)
  %pb_ok = icmp ne i32 %pok, 0
  br i1 %pb_ok, label %store_packed, label %free_packed
free_packed:
  call void @lml_free(ptr %pbuf)
  br label %decode_fail
store_packed:
  %pe1 = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 1
  %pe2 = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 2
  %pe3 = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 3
  %pe4 = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 4
  %tot32 = trunc i64 %tot_bytes to i32
  store ptr %pbuf, ptr %dp, align 8
  store i32 %tot32, ptr %pe1, align 4
  store i8 %ul8, ptr %pe2, align 1
  store i8 %vl8, ptr %pe3, align 1
  store i8 0, ptr %pe4, align 1
  store atomic i8 3, ptr %state_p release, align 1
  ret ptr %entry_p

dec_tiled:
  %th_off_ok = icmp ule i64 %foff, %flen
  %th_rem = sub i64 %flen, %foff
  %th_sz_ok = icmp uge i64 %th_rem, 6
  %th_fit = and i1 %th_off_ok, %th_sz_ok
  br i1 %th_fit, label %read_thdr, label %decode_fail
read_thdr:
  %th_hdr_end = add i64 %foff, 6
  %tr_p = getelementptr i8, ptr %fbuf, i64 %foff
  %tr16 = load i16, ptr %tr_p, align 1
  %ths_off = add i64 %foff, 2
  %ths_p = getelementptr i8, ptr %fbuf, i64 %ths_off
  %ths32 = load i32, ptr %ths_p, align 1
  %ths64 = zext i32 %ths32 to i64
  %tul = and i16 %tr16, 255
  %tvl = lshr i16 %tr16, 8
  %tul32 = zext i16 %tul to i32
  %tvl32 = zext i16 %tvl to i32
  %ok_tu = icmp ule i32 %tul32, %ul32
  %ok_tv = icmp ule i32 %tvl32, %vl32
  %th_rem2 = sub i64 %flen, %th_hdr_end
  %ok_tb = icmp ule i64 %ths64, %th_rem2
  %t01 = and i1 %ok_tu, %ok_tv
  %t_ok = and i1 %t01, %ok_tb
  br i1 %t_ok, label %decomp_tfdh, label %decode_fail

decomp_tfdh:
  %th_data_start = add i64 %th_hdr_end, %ths64
  %du_l = sub i32 %ul32, %tul32
  %dv_l = sub i32 %vl32, %tvl32
  %ntu = shl i32 1, %du_l
  %ntv = shl i32 1, %dv_l
  %ntiles = mul i32 %ntu, %ntv
  %tw = shl i32 1, %tul32
  %th = shl i32 1, %tvl32
  %nt64 = zext i32 %ntiles to i64
  %tfdh_bytes = shl i64 %nt64, 2
  %tfdh_arr = call ptr @lml_alloc_zero(i64 %tfdh_bytes)
  %tbuf = call ptr @lml_alloc_zero(i64 %tot_bytes)
  %tf_ok0 = icmp ne ptr %tfdh_arr, null
  %tf_ok1 = icmp ne ptr %tbuf, null
  %tf_al = and i1 %tf_ok0, %tf_ok1
  br i1 %tf_al, label %decomp_tfdh_run, label %tile_fail

decomp_tfdh_run:
  store i64 0, ptr %zlen, align 8
  %th_src = getelementptr i8, ptr %fbuf, i64 %th_hdr_end
  %th_inf = call i32 @lml_zlib_decompress(ptr %th_src, i64 %ths64, ptr %tfdh_arr, i64 %tfdh_bytes, ptr %zlen)
  %th_dl = load i64, ptr %zlen, align 8
  %th_g0 = icmp ne i32 %th_inf, 0
  %th_g1 = icmp eq i64 %th_dl, %tfdh_bytes
  %th_good = and i1 %th_g0, %th_g1
  br i1 %th_good, label %tile_loop, label %tile_fail

tile_loop:
  %ti = phi i32 [ 0, %decomp_tfdh_run ], [ %ti1, %tile_next ]
  %toff = phi i64 [ %th_data_start, %decomp_tfdh_run ], [ %toff_n, %tile_next ]
  %t_done = icmp sge i32 %ti, %ntiles
  br i1 %t_done, label %tile_ok, label %tile_step

tile_step:
  %ti64 = sext i32 %ti to i64
  %tfdp = getelementptr i32, ptr %tfdh_arr, i64 %ti64
  %tfdv = load i32, ptr %tfdp, align 4
  %tbsz32 = and i32 %tfdv, 1073741823
  %tbsz64 = zext i32 %tbsz32 to i64
  %toff_n = add i64 %toff, %tbsz64
  %tv_i = sdiv i32 %ti, %ntu
  %tu_i = srem i32 %ti, %ntu
  %bx = mul i32 %tu_i, %tw
  %by = mul i32 %tv_i, %th
  %bx64 = sext i32 %bx to i64
  %by64 = sext i32 %by to i64
  %by_off = mul i64 %by64, %stride
  %bx_off = mul i64 %bx64, %pxsz64
  %t_dst_off = add i64 %by_off, %bx_off
  %t_dst = getelementptr i8, ptr %tbuf, i64 %t_dst_off
  %tok = call i32 @ptex_decode_block_into(ptr %ptex, i64 %toff, i32 %tfdv, i32 %tw, i32 %th, ptr %t_dst, i64 %stride)
  %tb_ok = icmp ne i32 %tok, 0
  br i1 %tb_ok, label %tile_next, label %tile_fail

tile_next:
  %ti1 = add i32 %ti, 1
  br label %tile_loop

tile_ok:
  call void @lml_free(ptr %tfdh_arr)
  %te1 = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 1
  %te2 = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 2
  %te3 = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 3
  %te4 = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 4
  %ttot32 = trunc i64 %tot_bytes to i32
  store ptr %tbuf, ptr %dp, align 8
  store i32 %ttot32, ptr %te1, align 4
  store i8 %ul8, ptr %te2, align 1
  store i8 %vl8, ptr %te3, align 1
  store i8 0, ptr %te4, align 1
  store atomic i8 3, ptr %state_p release, align 1
  ret ptr %entry_p

tile_fail:
  %tfa_nz = icmp ne ptr %tfdh_arr, null
  br i1 %tfa_nz, label %tf_fr0, label %tf_chk1
tf_fr0:
  call void @lml_free(ptr %tfdh_arr)
  br label %tf_chk1
tf_chk1:
  %tfb_nz = icmp ne ptr %tbuf, null
  br i1 %tfb_nz, label %tf_fr1, label %decode_fail
tf_fr1:
  call void @lml_free(ptr %tbuf)
  br label %decode_fail

decode_fail:
  store atomic i8 4, ptr %state_p release, align 1
  ret ptr null
}

; Wait helper for atomic state locks
define internal void @ptex_spin_yield() nounwind {
entry:
  %yield = load atomic ptr, ptr @ptex_yield acquire, align 8
  %hooked = icmp ne ptr %yield, null
  br i1 %hooked, label %inv, label %done
inv:
  call void %yield() nounwind
  br label %done
done:
  ret void
}

define internal ptr @ptex_get_mip_store(ptr %ptex) nounwind memory(read) {
entry:
  %p_nf = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 7
  %p_faces = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 18
  %nf = load i32, ptr %p_nf, align 4
  %faces = load ptr, ptr %p_faces, align 8
  %nf64 = sext i32 %nf to i64
  %st_p = getelementptr %struct.LmlPtexFaceData, ptr %faces, i64 %nf64
  ret ptr %st_p
}

; Compute PtexUtils::genRfaceids (stable descending sort by key = isConst ? 1 : min(ulog2, vlog2))
; and allocate PtexMipLevel[nlevels].
define internal i32 @ptex_mip_store_init(ptr %ptex) nounwind {
entry:
  %counts = alloca [32 x i32], align 4
  %offs = alloca [32 x i32], align 4
  %p_nl = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 6
  %p_nf = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 7
  %p_fi = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 12
  %p_faces = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 18
  %nl = load i32, ptr %p_nl, align 4
  %nf = load i32, ptr %p_nf, align 4
  %fi_arr = load ptr, ptr %p_fi, align 8
  %faces = load ptr, ptr %p_faces, align 8
  %has_f = icmp sgt i32 %nf, 0
  br i1 %has_f, label %alloc_store, label %ok
alloc_store:
  %nf64 = sext i32 %nf to i64
  %st_p = getelementptr %struct.LmlPtexFaceData, ptr %faces, i64 %nf64
  %rf_bytes = shl i64 %nf64, 2
  %rf_arr = call ptr @lml_alloc_zero(i64 %rf_bytes)
  %nl_pos = icmp sgt i32 %nl, 0
  %nl_use = select i1 %nl_pos, i32 %nl, i32 1
  %nl64 = sext i32 %nl_use to i64
  %lv_bytes = mul i64 %nl64, 32
  %lv_arr = call ptr @lml_alloc_zero(i64 %lv_bytes)
  %s0 = getelementptr %struct.PtexMipStore, ptr %st_p, i64 0, i32 0
  %s1 = getelementptr %struct.PtexMipStore, ptr %st_p, i64 0, i32 1
  store ptr %rf_arr, ptr %s0, align 8
  store ptr %lv_arr, ptr %s1, align 8
  %ok0 = icmp ne ptr %rf_arr, null
  %ok1 = icmp ne ptr %lv_arr, null
  %ok_al = and i1 %ok0, %ok1
  br i1 %ok_al, label %init_cnt, label %fail
init_cnt:
  call void @llvm.memset.p0.i8.i64(ptr %counts, i8 0, i64 128, i1 false)
  br label %cnt_loop
cnt_loop:
  %i = phi i64 [ 0, %init_cnt ], [ %i1, %cnt_loop ]
  %ul_p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %i, i32 0
  %vl_p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %i, i32 1
  %fl_p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %i, i32 3
  %ul = load i8, ptr %ul_p, align 1
  %vl = load i8, ptr %vl_p, align 1
  %fl = load i8, ptr %fl_p, align 1
  %ul32 = zext i8 %ul to i32
  %vl32 = zext i8 %vl to i32
  %u_lt_v = icmp slt i32 %ul32, %vl32
  %mn0 = select i1 %u_lt_v, i32 %ul32, i32 %vl32
  %isc = and i8 %fl, 1
  %is_cb = icmp ne i8 %isc, 0
  %key0 = select i1 %is_cb, i32 1, i32 %mn0
  %k_hi = icmp ugt i32 %key0, 31
  %key = select i1 %k_hi, i32 31, i32 %key0
  %key64 = zext i32 %key to i64
  %cp = getelementptr [32 x i32], ptr %counts, i64 0, i64 %key64
  %cv = load i32, ptr %cp, align 4
  %cv1 = add i32 %cv, 1
  store i32 %cv1, ptr %cp, align 4
  %i1 = add i64 %i, 1
  %cmore = icmp slt i64 %i1, %nf64
  br i1 %cmore, label %cnt_loop, label %pfx_init
pfx_init:
  br label %pfx_loop
pfx_loop:
  %bk = phi i32 [ 31, %pfx_init ], [ %bk1, %pfx_loop ]
  %acc = phi i32 [ 0, %pfx_init ], [ %acc1, %pfx_loop ]
  %bk64 = zext i32 %bk to i64
  %cp_p = getelementptr [32 x i32], ptr %counts, i64 0, i64 %bk64
  %op_p = getelementptr [32 x i32], ptr %offs, i64 0, i64 %bk64
  store i32 %acc, ptr %op_p, align 4
  %cnt_b = load i32, ptr %cp_p, align 4
  %acc1 = add i32 %acc, %cnt_b
  %bk1 = sub i32 %bk, 1
  %pmore = icmp sge i32 %bk1, 0
  br i1 %pmore, label %pfx_loop, label %fill_loop
fill_loop:
  %j = phi i64 [ 0, %pfx_loop ], [ %j1, %fill_loop ]
  %ul_pj = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %j, i32 0
  %vl_pj = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %j, i32 1
  %fl_pj = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %j, i32 3
  %ulj = load i8, ptr %ul_pj, align 1
  %vlj = load i8, ptr %vl_pj, align 1
  %flj = load i8, ptr %fl_pj, align 1
  %ulj32 = zext i8 %ulj to i32
  %vlj32 = zext i8 %vlj to i32
  %uj_lt_vj = icmp slt i32 %ulj32, %vlj32
  %mnj = select i1 %uj_lt_vj, i32 %ulj32, i32 %vlj32
  %iscj = and i8 %flj, 1
  %is_cbj = icmp ne i8 %iscj, 0
  %keyj0 = select i1 %is_cbj, i32 1, i32 %mnj
  %kj_hi = icmp ugt i32 %keyj0, 31
  %keyj = select i1 %kj_hi, i32 31, i32 %keyj0
  %keyj64 = zext i32 %keyj to i64
  %op_j = getelementptr [32 x i32], ptr %offs, i64 0, i64 %keyj64
  %rf_id = load i32, ptr %op_j, align 4
  %rf_id1 = add i32 %rf_id, 1
  store i32 %rf_id1, ptr %op_j, align 4
  %rf_dst = getelementptr i32, ptr %rf_arr, i64 %j
  store i32 %rf_id, ptr %rf_dst, align 4
  %j1 = add i64 %j, 1
  %fmore = icmp slt i64 %j1, %nf64
  br i1 %fmore, label %fill_loop, label %ok
ok:
  ret i32 1
fail:
  ret i32 0
}

define internal void @ptex_mip_store_free(ptr %faces, i32 %nf, i32 %nl) nounwind {
entry:
  %pos_nf = icmp sgt i32 %nf, 0
  br i1 %pos_nf, label %go, label %ret_v
go:
  %nf64 = sext i32 %nf to i64
  %st_p = getelementptr %struct.LmlPtexFaceData, ptr %faces, i64 %nf64
  %s0 = getelementptr %struct.PtexMipStore, ptr %st_p, i64 0, i32 0
  %s1 = getelementptr %struct.PtexMipStore, ptr %st_p, i64 0, i32 1
  %s2 = getelementptr %struct.PtexMipStore, ptr %st_p, i64 0, i32 2
  %rf = load ptr, ptr %s0, align 8
  %lvs = load ptr, ptr %s1, align 8
  %rhead = load ptr, ptr %s2, align 8
  %has_rf = icmp ne ptr %rf, null
  br i1 %has_rf, label %fr_rf, label %chk_lvs
fr_rf:
  call void @lml_free(ptr %rf)
  br label %chk_lvs
chk_lvs:
  %has_lvs = icmp ne ptr %lvs, null
  %has_nl = icmp sgt i32 %nl, 1
  %do_lvs = and i1 %has_lvs, %has_nl
  br i1 %do_lvs, label %lv_loop, label %maybe_fr_lvs
lv_loop:
  %li = phi i32 [ 1, %chk_lvs ], [ %li1, %lv_next ]
  %li64 = sext i32 %li to i64
  %lv_p = getelementptr %struct.PtexMipLevel, ptr %lvs, i64 %li64
  %l_nf_p = getelementptr %struct.PtexMipLevel, ptr %lv_p, i64 0, i32 1
  %l_fdh_p = getelementptr %struct.PtexMipLevel, ptr %lv_p, i64 0, i32 2
  %l_off_p = getelementptr %struct.PtexMipLevel, ptr %lv_p, i64 0, i32 3
  %l_f_p = getelementptr %struct.PtexMipLevel, ptr %lv_p, i64 0, i32 4
  %l_nf = load i32, ptr %l_nf_p, align 4
  %l_fdh = load ptr, ptr %l_fdh_p, align 8
  %l_off = load ptr, ptr %l_off_p, align 8
  %l_f = load ptr, ptr %l_f_p, align 8
  %lf_ok0 = icmp ne ptr %l_f, null
  %lf_ok1 = icmp sgt i32 %l_nf, 0
  %lf_ok = and i1 %lf_ok0, %lf_ok1
  br i1 %lf_ok, label %lf_loop, label %lv_fr_arrs
lf_loop:
  %fi = phi i32 [ 0, %lv_loop ], [ %fi1, %lf_next ]
  %fi64 = sext i32 %fi to i64
  %fd_d_p = getelementptr %struct.LmlPtexFaceData, ptr %l_f, i64 %fi64, i32 0
  %fd_s_p = getelementptr %struct.LmlPtexFaceData, ptr %l_f, i64 %fi64, i32 5
  %fd_d = load ptr, ptr %fd_d_p, align 8
  %fd_s = load i8, ptr %fd_s_p, align 1
  %fd_o0 = icmp ne ptr %fd_d, null
  %fd_o1 = icmp eq i8 %fd_s, 3
  %fd_o = and i1 %fd_o0, %fd_o1
  br i1 %fd_o, label %lf_fr_d, label %lf_next
lf_fr_d:
  call void @lml_free(ptr %fd_d)
  br label %lf_next
lf_next:
  %fi1 = add i32 %fi, 1
  %lf_m = icmp slt i32 %fi1, %l_nf
  br i1 %lf_m, label %lf_loop, label %lv_fr_arrs
lv_fr_arrs:
  %h_fdh = icmp ne ptr %l_fdh, null
  br i1 %h_fdh, label %fr_lfdh, label %chk_loff
fr_lfdh:
  call void @lml_free(ptr %l_fdh)
  br label %chk_loff
chk_loff:
  %h_loff = icmp ne ptr %l_off, null
  br i1 %h_loff, label %fr_loff, label %chk_lf
fr_loff:
  call void @lml_free(ptr %l_off)
  br label %chk_lf
chk_lf:
  %h_lf = icmp ne ptr %l_f, null
  br i1 %h_lf, label %fr_lf, label %lv_next
fr_lf:
  call void @lml_free(ptr %l_f)
  br label %lv_next
lv_next:
  %li1 = add i32 %li, 1
  %lv_m = icmp slt i32 %li1, %nl
  br i1 %lv_m, label %lv_loop, label %maybe_fr_lvs
maybe_fr_lvs:
  br i1 %has_lvs, label %fr_lvs, label %chk_red
fr_lvs:
  call void @lml_free(ptr %lvs)
  br label %chk_red
chk_red:
  br label %red_loop
red_loop:
  %rn = phi ptr [ %rhead, %chk_red ], [ %rn_next, %red_fr_node ]
  %rn_nz = icmp ne ptr %rn, null
  br i1 %rn_nz, label %red_body, label %ret_v
red_body:
  %rn_np = getelementptr %struct.PtexRedEntry, ptr %rn, i64 0, i32 0
  %rn_next = load ptr, ptr %rn_np, align 8
  %rn_dp = getelementptr %struct.PtexRedEntry, ptr %rn, i64 0, i32 6, i32 0
  %rn_sp = getelementptr %struct.PtexRedEntry, ptr %rn, i64 0, i32 6, i32 5
  %rn_d = load ptr, ptr %rn_dp, align 8
  %rn_s = load i8, ptr %rn_sp, align 1
  %r_own0 = icmp ne ptr %rn_d, null
  %r_own1 = icmp eq i8 %rn_s, 3
  %r_own = and i1 %r_own0, %r_own1
  br i1 %r_own, label %red_fr_d, label %red_fr_node
red_fr_d:
  call void @lml_free(ptr %rn_d)
  br label %red_fr_node
red_fr_node:
  call void @lml_free(ptr %rn)
  br label %red_loop
ret_v:
  ret void
}

; Lazily load a MIP level header (levelid in [1, nlevels)).
define internal ptr @ptex_get_level(ptr %ptex, i32 %levelid) nounwind {
entry:
  %zlen = alloca i64, align 8
  %st_p = call ptr @ptex_get_mip_store(ptr %ptex)
  %lvs_p = getelementptr %struct.PtexMipStore, ptr %st_p, i64 0, i32 1
  %lvs = load ptr, ptr %lvs_p, align 8
  %lvs_ok = icmp ne ptr %lvs, null
  br i1 %lvs_ok, label %chk_init, label %ret_null
chk_init:
  %li64 = sext i32 %levelid to i64
  %lv_p = getelementptr %struct.PtexMipLevel, ptr %lvs, i64 %li64
  %l_st_p = getelementptr %struct.PtexMipLevel, ptr %lv_p, i64 0, i32 0
  br label %poll
poll:
  %st = load atomic i32, ptr %l_st_p acquire, align 4
  %rdy = icmp eq i32 %st, 2
  br i1 %rdy, label %ret_lv, label %chk_err
chk_err:
  %err = icmp eq i32 %st, 3
  br i1 %err, label %ret_null, label %chk_busy
chk_busy:
  %busy = icmp eq i32 %st, 1
  br i1 %busy, label %wait, label %claim
wait:
  call void @ptex_spin_yield()
  br label %poll
claim:
  %cx = cmpxchg ptr %l_st_p, i32 0, i32 1 acq_rel acquire, align 4
  %won = extractvalue { i32, i1 } %cx, 1
  br i1 %won, label %load, label %poll
ret_lv:
  ret ptr %lv_p
load:
  %p_buf = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 0
  %p_len = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 1
  %p_nf = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 7
  %p_li = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 14
  %p_lo = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 15
  %fbuf = load ptr, ptr %p_buf, align 8
  %flen = load i64, ptr %p_len, align 8
  %hdr_nf32 = load i32, ptr %p_nf, align 4
  %hdr_nf = sext i32 %hdr_nf32 to i64
  %li_arr = load ptr, ptr %p_li, align 8
  %lo_arr = load ptr, ptr %p_lo, align 8
  %lhs_p = getelementptr %struct.LmlPtexLevelInfo, ptr %li_arr, i64 %li64, i32 1
  %lnf_p = getelementptr %struct.LmlPtexLevelInfo, ptr %li_arr, i64 %li64, i32 2
  %lhs32 = load i32, ptr %lhs_p, align 1
  %lnf32 = load i32, ptr %lnf_p, align 1
  %lhs = zext i32 %lhs32 to i64
  %lnf = zext i32 %lnf32 to i64
  %lof_p = getelementptr i64, ptr %lo_arr, i64 %li64
  %lof = load i64, ptr %lof_p, align 8
  %off_ok = icmp ule i64 %lof, %flen
  %rem = sub i64 %flen, %lof
  %sz_ok = icmp ule i64 %lhs, %rem
  %nf_gt0 = icmp ugt i64 %lnf, 0
  %nf_le_hdr = icmp ule i64 %lnf, %hdr_nf
  %nf_le_cap = icmp ule i64 %lnf, 67108864
  %nf_ok0 = and i1 %nf_gt0, %nf_le_hdr
  %nf_ok = and i1 %nf_ok0, %nf_le_cap
  %ok0 = and i1 %off_ok, %sz_ok
  %ok1 = and i1 %ok0, %nf_ok
  br i1 %ok1, label %alloc_lv, label %fail_lv
alloc_lv:
  %fdh_b = shl i64 %lnf, 2
  %off_b = shl i64 %lnf, 3
  %fac_b = shl i64 %lnf, 4
  %fdh_a = call ptr @lml_alloc_zero(i64 %fdh_b)
  %off_a = call ptr @lml_alloc_zero(i64 %off_b)
  %fac_a = call ptr @lml_alloc_zero(i64 %fac_b)
  %a0 = icmp ne ptr %fdh_a, null
  %a1 = icmp ne ptr %off_a, null
  %a2 = icmp ne ptr %fac_a, null
  %a01 = and i1 %a0, %a1
  %a_ok = and i1 %a01, %a2
  br i1 %a_ok, label %decomp_lv, label %fail_free_lv
decomp_lv:
  store i64 0, ptr %zlen, align 8
  %src = getelementptr i8, ptr %fbuf, i64 %lof
  %z_ok = call i32 @lml_zlib_decompress(ptr %src, i64 %lhs, ptr %fdh_a, i64 %fdh_b, ptr %zlen)
  %dl = load i64, ptr %zlen, align 8
  %zg0 = icmp ne i32 %z_ok, 0
  %zg1 = icmp eq i64 %dl, %fdh_b
  %zg = and i1 %zg0, %zg1
  br i1 %zg, label %offs_init, label %fail_free_lv
offs_init:
  %data_start = add i64 %lof, %lhs
  br label %offs_chk
offs_chk:
  %k = phi i64 [ 0, %offs_init ], [ %k1, %offs_loop ]
  %co = phi i64 [ %data_start, %offs_init ], [ %co1, %offs_loop ]
  %k_in = icmp ult i64 %k, %lnf
  br i1 %k_in, label %offs_loop, label %pub_lv
offs_loop:
  %ko_p = getelementptr i64, ptr %off_a, i64 %k
  store i64 %co, ptr %ko_p, align 8
  %kf_p = getelementptr i32, ptr %fdh_a, i64 %k
  %kf = load i32, ptr %kf_p, align 4
  %bsz32 = and i32 %kf, 1073741823
  %bsz = zext i32 %bsz32 to i64
  %co1 = add i64 %co, %bsz
  %k1 = add i64 %k, 1
  br label %offs_chk
pub_lv:
  %f1 = getelementptr %struct.PtexMipLevel, ptr %lv_p, i64 0, i32 1
  %f2 = getelementptr %struct.PtexMipLevel, ptr %lv_p, i64 0, i32 2
  %f3 = getelementptr %struct.PtexMipLevel, ptr %lv_p, i64 0, i32 3
  %f4 = getelementptr %struct.PtexMipLevel, ptr %lv_p, i64 0, i32 4
  store i32 %lnf32, ptr %f1, align 4
  store ptr %fdh_a, ptr %f2, align 8
  store ptr %off_a, ptr %f3, align 8
  store ptr %fac_a, ptr %f4, align 8
  store atomic i32 2, ptr %l_st_p release, align 4
  ret ptr %lv_p
fail_free_lv:
  %h0 = icmp ne ptr %fdh_a, null
  br i1 %h0, label %ff0, label %fc1
ff0:
  call void @lml_free(ptr %fdh_a)
  br label %fc1
fc1:
  %h1 = icmp ne ptr %off_a, null
  br i1 %h1, label %ff1, label %fc2
ff1:
  call void @lml_free(ptr %off_a)
  br label %fc2
fc2:
  %h2 = icmp ne ptr %fac_a, null
  br i1 %h2, label %ff2, label %fail_lv
ff2:
  call void @lml_free(ptr %fac_a)
  br label %fail_lv
fail_lv:
  store atomic i32 3, ptr %l_st_p release, align 4
  br label %ret_null
ret_null:
  ret ptr null
}

; PtexUtils::reduceu / reducev (exact averaging semantics matching upstream Ptex)
define internal void @ptex_reduce_pair_chan(ptr %p0, ptr %p1, i32 %dt, i64 %ch, ptr %dst) nounwind {
entry:
  switch i32 %dt, label %dt_f32 [
    i32 0, label %dt_u8
    i32 1, label %dt_u16
    i32 2, label %dt_f16
  ]
dt_u8:
  %u0p = getelementptr i8, ptr %p0, i64 %ch
  %u1p = getelementptr i8, ptr %p1, i64 %ch
  %u0 = load i8, ptr %u0p, align 1
  %u1 = load i8, ptr %u1p, align 1
  %u0z = zext i8 %u0 to i32
  %u1z = zext i8 %u1 to i32
  %usum = add i32 %u0z, %u1z
  %uavg = lshr i32 %usum, 1
  %ur = trunc i32 %uavg to i8
  %udp = getelementptr i8, ptr %dst, i64 %ch
  store i8 %ur, ptr %udp, align 1
  ret void
dt_u16:
  %w0p = getelementptr i16, ptr %p0, i64 %ch
  %w1p = getelementptr i16, ptr %p1, i64 %ch
  %w0 = load i16, ptr %w0p, align 1
  %w1 = load i16, ptr %w1p, align 1
  %w0z = zext i16 %w0 to i32
  %w1z = zext i16 %w1 to i32
  %wsum = add i32 %w0z, %w1z
  %wavg = lshr i32 %wsum, 1
  %wr = trunc i32 %wavg to i16
  %wdp = getelementptr i16, ptr %dst, i64 %ch
  store i16 %wr, ptr %wdp, align 1
  ret void
dt_f16:
  %h0p = getelementptr i16, ptr %p0, i64 %ch
  %h1p = getelementptr i16, ptr %p1, i64 %ch
  %h0 = load i16, ptr %h0p, align 1
  %h1 = load i16, ptr %h1p, align 1
  %hf0 = call float @lml_half_to_f32(i16 %h0)
  %hf1 = call float @lml_half_to_f32(i16 %h1)
  %hsum = fadd float %hf0, %hf1
  %havg = fmul float %hsum, 0.5
  %hr = call i16 @lml_f32_to_half(float %havg)
  %hdp = getelementptr i16, ptr %dst, i64 %ch
  store i16 %hr, ptr %hdp, align 1
  ret void
dt_f32:
  %f0p = getelementptr float, ptr %p0, i64 %ch
  %f1p = getelementptr float, ptr %p1, i64 %ch
  %f0 = load float, ptr %f0p, align 1
  %f1 = load float, ptr %f1p, align 1
  %fsum = fadd float %f0, %f1
  %favg = fmul float %fsum, 0.5
  %fdp = getelementptr float, ptr %dst, i64 %ch
  store float %favg, ptr %fdp, align 1
  ret void
}

define internal void @ptex_reduce_u(ptr %src, i32 %du, i32 %dv, i32 %dt, i32 %nc, i32 %pxsz, ptr %dst) nounwind {
entry:
  %su = shl i32 %du, 1
  %su64 = sext i32 %su to i64
  %du64 = sext i32 %du to i64
  %dv64 = sext i32 %dv to i64
  %px64 = sext i32 %pxsz to i64
  %nc64 = sext i32 %nc to i64
  %srow = mul i64 %su64, %px64
  %drow = mul i64 %du64, %px64
  br label %y_loop
y_loop:
  %y = phi i64 [ 0, %entry ], [ %y1, %y_next ]
  %yd = icmp sge i64 %y, %dv64
  br i1 %yd, label %done, label %x_loop
x_loop:
  %x = phi i64 [ 0, %y_loop ], [ %x1, %x_next ]
  %xd = icmp sge i64 %x, %du64
  br i1 %xd, label %y_next, label %ch_loop_init
ch_loop_init:
  %s_off0 = mul i64 %y, %srow
  %x2 = shl i64 %x, 1
  %s_off1 = mul i64 %x2, %px64
  %s_off = add i64 %s_off0, %s_off1
  %d_off0 = mul i64 %y, %drow
  %d_off1 = mul i64 %x, %px64
  %d_off = add i64 %d_off0, %d_off1
  %p0 = getelementptr i8, ptr %src, i64 %s_off
  %p1 = getelementptr i8, ptr %p0, i64 %px64
  %dp = getelementptr i8, ptr %dst, i64 %d_off
  br label %ch_loop
ch_loop:
  %c = phi i64 [ 0, %ch_loop_init ], [ %c1, %ch_loop ]
  call void @ptex_reduce_pair_chan(ptr %p0, ptr %p1, i32 %dt, i64 %c, ptr %dp)
  %c1 = add i64 %c, 1
  %cm = icmp slt i64 %c1, %nc64
  br i1 %cm, label %ch_loop, label %x_next
x_next:
  %x1 = add i64 %x, 1
  br label %x_loop
y_next:
  %y1 = add i64 %y, 1
  br label %y_loop
done:
  ret void
}

define internal void @ptex_reduce_v(ptr %src, i32 %du, i32 %dv, i32 %dt, i32 %nc, i32 %pxsz, ptr %dst) nounwind {
entry:
  %du64 = sext i32 %du to i64
  %dv64 = sext i32 %dv to i64
  %px64 = sext i32 %pxsz to i64
  %nc64 = sext i32 %nc to i64
  %row = mul i64 %du64, %px64
  br label %y_loop
y_loop:
  %y = phi i64 [ 0, %entry ], [ %y1, %y_next ]
  %yd = icmp sge i64 %y, %dv64
  br i1 %yd, label %done, label %x_loop
x_loop:
  %x = phi i64 [ 0, %y_loop ], [ %x1, %x_next ]
  %xd = icmp sge i64 %x, %du64
  br i1 %xd, label %y_next, label %ch_loop_init
ch_loop_init:
  %y2 = shl i64 %y, 1
  %s_off0 = mul i64 %y2, %row
  %x_off = mul i64 %x, %px64
  %s_off = add i64 %s_off0, %x_off
  %d_off0 = mul i64 %y, %row
  %d_off = add i64 %d_off0, %x_off
  %p0 = getelementptr i8, ptr %src, i64 %s_off
  %p1 = getelementptr i8, ptr %p0, i64 %row
  %dp = getelementptr i8, ptr %dst, i64 %d_off
  br label %ch_loop
ch_loop:
  %c = phi i64 [ 0, %ch_loop_init ], [ %c1, %ch_loop ]
  call void @ptex_reduce_pair_chan(ptr %p0, ptr %p1, i32 %dt, i64 %c, ptr %dp)
  %c1 = add i64 %c, 1
  %cm = icmp slt i64 %c1, %nc64
  br i1 %cm, label %ch_loop, label %x_next
x_next:
  %x1 = add i64 %x, 1
  br label %x_loop
y_next:
  %y1 = add i64 %y, 1
  br label %y_loop
done:
  ret void
}

; Lookup or generate face data at resolution (ulog2, vlog2) matching PtexReader::getData(faceid, res).
define internal ptr @ptex_get_data_res(ptr %ptex, i32 %faceid, i32 %ulog2, i32 %vlog2, ptr %const_fallback) nounwind {
entry:
  %src_cfb = alloca %struct.LmlPtexFaceData, align 8
  %p_dt = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 3
  %p_nc = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 5
  %p_nl = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 6
  %p_nf = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 7
  %p_px = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 8
  %p_fi = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 12
  %p_cd = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 13
  %nf = load i32, ptr %p_nf, align 4
  %ok0 = icmp sge i32 %faceid, 0
  %ok1 = icmp slt i32 %faceid, %nf
  %ok_u = icmp sge i32 %ulog2, 0
  %ok_v = icmp sge i32 %vlog2, 0
  %b0 = and i1 %ok0, %ok1
  %b1 = and i1 %ok_u, %ok_v
  %ok = and i1 %b0, %b1
  br i1 %ok, label %chk_face, label %ret_null
chk_face:
  %f64 = sext i32 %faceid to i64
  %fi_arr = load ptr, ptr %p_fi, align 8
  %ful_p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %f64, i32 0
  %fvl_p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %f64, i32 1
  %ffl_p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %f64, i32 3
  %ful8 = load i8, ptr %ful_p, align 1
  %fvl8 = load i8, ptr %fvl_p, align 1
  %ffl8 = load i8, ptr %ffl_p, align 1
  %ful = zext i8 %ful8 to i32
  %fvl = zext i8 %fvl8 to i32
  %is_cf = and i8 %ffl8, 1
  %b_cf = icmp ne i8 %is_cf, 0
  %r00_u = icmp eq i32 %ulog2, 0
  %r00_v = icmp eq i32 %vlog2, 0
  %r00 = and i1 %r00_u, %r00_v
  %use_const = or i1 %b_cf, %r00
  br i1 %use_const, label %ret_const, label %chk_redu
ret_const:
  %pxsz_c = load i32, ptr %p_px, align 4
  %pxsz64_c = sext i32 %pxsz_c to i64
  %cd_arr = load ptr, ptr %p_cd, align 8
  %cd_off = mul i64 %f64, %pxsz64_c
  %cd_ptr = getelementptr i8, ptr %cd_arr, i64 %cd_off
  %cf0 = getelementptr %struct.LmlPtexFaceData, ptr %const_fallback, i64 0, i32 0
  %cf1 = getelementptr %struct.LmlPtexFaceData, ptr %const_fallback, i64 0, i32 1
  %cf2 = getelementptr %struct.LmlPtexFaceData, ptr %const_fallback, i64 0, i32 2
  %cf3 = getelementptr %struct.LmlPtexFaceData, ptr %const_fallback, i64 0, i32 3
  %cf4 = getelementptr %struct.LmlPtexFaceData, ptr %const_fallback, i64 0, i32 4
  %cf5 = getelementptr %struct.LmlPtexFaceData, ptr %const_fallback, i64 0, i32 5
  store ptr %cd_ptr, ptr %cf0, align 8
  store i32 %pxsz_c, ptr %cf1, align 4
  store i8 0, ptr %cf2, align 1
  store i8 0, ptr %cf3, align 1
  store i8 1, ptr %cf4, align 1
  store i8 2, ptr %cf5, align 1
  ret ptr %const_fallback
chk_redu:
  %redu = sub i32 %ful, %ulog2
  %redv = sub i32 %fvl, %vlog2
  %neg_u = icmp slt i32 %redu, 0
  %neg_v = icmp slt i32 %redv, 0
  %is_enl = or i1 %neg_u, %neg_v
  br i1 %is_enl, label %ret_null, label %chk_l0
chk_l0:
  %z_u = icmp eq i32 %redu, 0
  %z_v = icmp eq i32 %redv, 0
  %is_l0 = and i1 %z_u, %z_v
  br i1 %is_l0, label %do_l0, label %chk_mip
do_l0:
  %l0_res = call ptr @ptex_load_face(ptr %ptex, i32 %faceid)
  ret ptr %l0_res
chk_mip:
  %nl = load i32, ptr %p_nl, align 4
  %eq_red = icmp eq i32 %redu, %redv
  %has_ed = and i8 %ffl8, 2
  %no_ed = icmp eq i8 %has_ed, 0
  %in_nl = icmp slt i32 %redu, %nl
  %m0 = and i1 %eq_red, %no_ed
  %use_mip = and i1 %m0, %in_nl
  br i1 %use_mip, label %try_mip, label %dyn_red
try_mip:
  %lv_p = call ptr @ptex_get_level(ptr %ptex, i32 %redu)
  %lv_ok = icmp ne ptr %lv_p, null
  br i1 %lv_ok, label %mip_rface, label %dyn_red
mip_rface:
  %st_p = call ptr @ptex_get_mip_store(ptr %ptex)
  %rf_p = getelementptr %struct.PtexMipStore, ptr %st_p, i64 0, i32 0
  %rf_arr = load ptr, ptr %rf_p, align 8
  %rfid_p = getelementptr i32, ptr %rf_arr, i64 %f64
  %rfid = load i32, ptr %rfid_p, align 4
  %l_nf_p = getelementptr %struct.PtexMipLevel, ptr %lv_p, i64 0, i32 1
  %l_nf = load i32, ptr %l_nf_p, align 4
  %rf_in = icmp ult i32 %rfid, %l_nf
  br i1 %rf_in, label %mip_load_init, label %dyn_red
mip_load_init:
  %l_fdh_p = getelementptr %struct.PtexMipLevel, ptr %lv_p, i64 0, i32 2
  %l_off_p = getelementptr %struct.PtexMipLevel, ptr %lv_p, i64 0, i32 3
  %l_fac_p = getelementptr %struct.PtexMipLevel, ptr %lv_p, i64 0, i32 4
  %l_fac = load ptr, ptr %l_fac_p, align 8
  %rf64 = zext i32 %rfid to i64
  %slot = getelementptr %struct.LmlPtexFaceData, ptr %l_fac, i64 %rf64
  %sl_st_p = getelementptr %struct.LmlPtexFaceData, ptr %slot, i64 0, i32 5
  br label %mip_poll
mip_poll:
  %mst = load atomic i8, ptr %sl_st_p acquire, align 1
  %mr2 = icmp eq i8 %mst, 2
  %mr3 = icmp eq i8 %mst, 3
  %mrdy = or i1 %mr2, %mr3
  br i1 %mrdy, label %mip_ret, label %mip_chk_err
mip_chk_err:
  %merr = icmp eq i8 %mst, 4
  br i1 %merr, label %ret_null, label %mip_chk_busy
mip_chk_busy:
  %mbusy = icmp eq i8 %mst, 1
  br i1 %mbusy, label %mip_wait, label %mip_claim
mip_wait:
  call void @ptex_spin_yield()
  br label %mip_poll
mip_claim:
  %mcx = cmpxchg ptr %sl_st_p, i8 0, i8 1 acq_rel acquire, align 1
  %mwon = extractvalue { i8, i1 } %mcx, 1
  br i1 %mwon, label %mip_decode, label %mip_poll
mip_decode:
  %l_fdh = load ptr, ptr %l_fdh_p, align 8
  %l_off = load ptr, ptr %l_off_p, align 8
  %mfdh_p = getelementptr i32, ptr %l_fdh, i64 %rf64
  %moff_p = getelementptr i64, ptr %l_off, i64 %rf64
  %mfdh = load i32, ptr %mfdh_p, align 4
  %moff = load i64, ptr %moff_p, align 8
  %ul8 = trunc i32 %ulog2 to i8
  %vl8 = trunc i32 %vlog2 to i8
  %mres = call ptr @ptex_decode_face_into_slot(ptr %ptex, i32 %mfdh, i64 %moff, i8 %ul8, i8 %vl8, ptr %slot)
  ret ptr %mres
mip_ret:
  ret ptr %slot

dyn_red:
  %st_pd = call ptr @ptex_get_mip_store(ptr %ptex)
  %rh_p = getelementptr %struct.PtexMipStore, ptr %st_pd, i64 0, i32 2
  %rlk_p = getelementptr %struct.PtexMipStore, ptr %st_pd, i64 0, i32 3
  %ul8_k = trunc i32 %ulog2 to i8
  %vl8_k = trunc i32 %vlog2 to i8
  %head0 = load atomic ptr, ptr %rh_p acquire, align 8
  br label %find_loop
find_loop:
  %cur = phi ptr [ %head0, %dyn_red ], [ %cur_n, %find_next ]
  %cur_nz = icmp ne ptr %cur, null
  br i1 %cur_nz, label %find_chk, label %miss
find_chk:
  %cf_p = getelementptr %struct.PtexRedEntry, ptr %cur, i64 0, i32 1
  %cu_p = getelementptr %struct.PtexRedEntry, ptr %cur, i64 0, i32 2
  %cv_p = getelementptr %struct.PtexRedEntry, ptr %cur, i64 0, i32 3
  %cf_v = load i32, ptr %cf_p, align 4
  %cu_v = load i8, ptr %cu_p, align 1
  %cv_v = load i8, ptr %cv_p, align 1
  %mf = icmp eq i32 %cf_v, %faceid
  %mu = icmp eq i8 %cu_v, %ul8_k
  %mv = icmp eq i8 %cv_v, %vl8_k
  %m01 = and i1 %mf, %mu
  %mall = and i1 %m01, %mv
  br i1 %mall, label %find_hit, label %find_next
find_hit:
  %hit_fd = getelementptr %struct.PtexRedEntry, ptr %cur, i64 0, i32 6
  ret ptr %hit_fd
find_next:
  %cn_p = getelementptr %struct.PtexRedEntry, ptr %cur, i64 0, i32 0
  %cur_n = load ptr, ptr %cn_p, align 8
  br label %find_loop
miss:
  ; Match PtexReader::getData reduction direction
  %ul_odd_i = and i32 %ulog2, 1
  %ul_odd = icmp ne i32 %ul_odd_i, 0
  %ru_gt_rv = icmp sgt i32 %redu, %redv
  %blendu = select i1 %eq_red, i1 %ul_odd, i1 %ru_gt_rv
  %su_l = add i32 %ulog2, 1
  %sv_l = add i32 %vlog2, 1
  %rec_u = select i1 %blendu, i32 %su_l, i32 %ulog2
  %rec_v = select i1 %blendu, i32 %vlog2, i32 %sv_l
  %src_fd = call ptr @ptex_get_data_res(ptr %ptex, i32 %faceid, i32 %rec_u, i32 %rec_v, ptr %src_cfb)
  %src_ok = icmp ne ptr %src_fd, null
  br i1 %src_ok, label %build_red, label %ret_null
build_red:
  %sd_p = getelementptr %struct.LmlPtexFaceData, ptr %src_fd, i64 0, i32 0
  %sc_p = getelementptr %struct.LmlPtexFaceData, ptr %src_fd, i64 0, i32 4
  %src_data = load ptr, ptr %sd_p, align 8
  %src_is_c = load i8, ptr %sc_p, align 1
  %src_cb = icmp ne i8 %src_is_c, 0
  br i1 %src_cb, label %ret_const, label %alloc_red
alloc_red:
  %dt = load i32, ptr %p_dt, align 4
  %nc = load i32, ptr %p_nc, align 4
  %pxsz = load i32, ptr %p_px, align 4
  %px64 = sext i32 %pxsz to i64
  %du = shl i32 1, %ulog2
  %dv = shl i32 1, %vlog2
  %du64 = sext i32 %du to i64
  %dv64 = sext i32 %dv to i64
  %drow = mul i64 %du64, %px64
  %dtot = mul i64 %drow, %dv64
  %dbuf = call ptr @lml_alloc_zero(i64 %dtot)
  %node = call ptr @lml_alloc_zero(i64 32)
  %ok_b0 = icmp ne ptr %dbuf, null
  %ok_b1 = icmp ne ptr %node, null
  %ok_b = and i1 %ok_b0, %ok_b1
  br i1 %ok_b, label %do_reduce, label %red_oom
red_oom:
  br i1 %ok_b0, label %ro_f0, label %ro_c1
ro_f0:
  call void @lml_free(ptr %dbuf)
  br label %ro_c1
ro_c1:
  br i1 %ok_b1, label %ro_f1, label %ret_null
ro_f1:
  call void @lml_free(ptr %node)
  br label %ret_null
do_reduce:
  br i1 %blendu, label %red_u, label %red_v
red_u:
  call void @ptex_reduce_u(ptr %src_data, i32 %du, i32 %dv, i32 %dt, i32 %nc, i32 %pxsz, ptr %dbuf)
  br label %red_pub
red_v:
  call void @ptex_reduce_v(ptr %src_data, i32 %du, i32 %dv, i32 %dt, i32 %nc, i32 %pxsz, ptr %dbuf)
  br label %red_pub
red_pub:
  %dtot32 = trunc i64 %dtot to i32
  %nf_p = getelementptr %struct.PtexRedEntry, ptr %node, i64 0, i32 1
  %nu_p = getelementptr %struct.PtexRedEntry, ptr %node, i64 0, i32 2
  %nv_p = getelementptr %struct.PtexRedEntry, ptr %node, i64 0, i32 3
  %nfd = getelementptr %struct.PtexRedEntry, ptr %node, i64 0, i32 6
  %nfd0 = getelementptr %struct.LmlPtexFaceData, ptr %nfd, i64 0, i32 0
  %nfd1 = getelementptr %struct.LmlPtexFaceData, ptr %nfd, i64 0, i32 1
  %nfd2 = getelementptr %struct.LmlPtexFaceData, ptr %nfd, i64 0, i32 2
  %nfd3 = getelementptr %struct.LmlPtexFaceData, ptr %nfd, i64 0, i32 3
  %nfd4 = getelementptr %struct.LmlPtexFaceData, ptr %nfd, i64 0, i32 4
  %nfd5 = getelementptr %struct.LmlPtexFaceData, ptr %nfd, i64 0, i32 5
  store i32 %faceid, ptr %nf_p, align 4
  store i8 %ul8_k, ptr %nu_p, align 1
  store i8 %vl8_k, ptr %nv_p, align 1
  store ptr %dbuf, ptr %nfd0, align 8
  store i32 %dtot32, ptr %nfd1, align 4
  store i8 %ul8_k, ptr %nfd2, align 1
  store i8 %vl8_k, ptr %nfd3, align 1
  store i8 0, ptr %nfd4, align 1
  store i8 3, ptr %nfd5, align 1
  br label %lk_try
lk_try:
  %lkx = cmpxchg ptr %rlk_p, i32 0, i32 1 acq_rel acquire, align 4
  %lkw = extractvalue { i32, i1 } %lkx, 1
  br i1 %lkw, label %lk_in, label %lk_wait
lk_wait:
  call void @ptex_spin_yield()
  br label %lk_try
lk_in:
  %head1 = load ptr, ptr %rh_p, align 8
  br label %rechk
rechk:
  %rcur = phi ptr [ %head1, %lk_in ], [ %rcur_n, %rechk_n ]
  %rc_nz = icmp ne ptr %rcur, null
  br i1 %rc_nz, label %rechk_c, label %insert
rechk_c:
  %rcf = getelementptr %struct.PtexRedEntry, ptr %rcur, i64 0, i32 1
  %rcu = getelementptr %struct.PtexRedEntry, ptr %rcur, i64 0, i32 2
  %rcv = getelementptr %struct.PtexRedEntry, ptr %rcur, i64 0, i32 3
  %rvf = load i32, ptr %rcf, align 4
  %rvu = load i8, ptr %rcu, align 1
  %rvv = load i8, ptr %rcv, align 1
  %rmf = icmp eq i32 %rvf, %faceid
  %rmu = icmp eq i8 %rvu, %ul8_k
  %rmv = icmp eq i8 %rvv, %vl8_k
  %rm01 = and i1 %rmf, %rmu
  %rmall = and i1 %rm01, %rmv
  br i1 %rmall, label %dup_hit, label %rechk_n
rechk_n:
  %rcn_p = getelementptr %struct.PtexRedEntry, ptr %rcur, i64 0, i32 0
  %rcur_n = load ptr, ptr %rcn_p, align 8
  br label %rechk
dup_hit:
  store atomic i32 0, ptr %rlk_p release, align 4
  call void @lml_free(ptr %dbuf)
  call void @lml_free(ptr %node)
  %dup_fd = getelementptr %struct.PtexRedEntry, ptr %rcur, i64 0, i32 6
  ret ptr %dup_fd
insert:
  %nn_p = getelementptr %struct.PtexRedEntry, ptr %node, i64 0, i32 0
  store ptr %head1, ptr %nn_p, align 8
  store atomic ptr %node, ptr %rh_p release, align 8
  store atomic i32 0, ptr %rlk_p release, align 4
  ret ptr %nfd
ret_null:
  ret ptr null
}

; Ensure level-0 face %faceid is decoded and cached in l0_faces[%faceid] (thread-safe).
; Field 5 state machine: 0=uninit, 1=loading, 2=ready_borrowed, 3=ready_owned, 4=error.
define internal ptr @ptex_load_face(ptr %ptex, i32 %faceid) nounwind {
entry:
  %p_nf = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 7
  %nf = load i32, ptr %p_nf, align 4
  %ok0 = icmp sge i32 %faceid, 0
  %ok1 = icmp slt i32 %faceid, %nf
  %ok = and i1 %ok0, %ok1
  br i1 %ok, label %chk_cache_init, label %ret_null
chk_cache_init:
  %p_faces = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 18
  %faces = load ptr, ptr %p_faces, align 8
  %f64 = sext i32 %faceid to i64
  %entry_p = getelementptr %struct.LmlPtexFaceData, ptr %faces, i64 %f64
  %dp = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 0
  %state_p = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 5
  br label %chk_cache
chk_cache:
  %st = load atomic i8, ptr %state_p acquire, align 1
  %is_rdy2 = icmp eq i8 %st, 2
  %is_rdy3 = icmp eq i8 %st, 3
  %is_rdy = or i1 %is_rdy2, %is_rdy3
  br i1 %is_rdy, label %ret_entry, label %chk_err
chk_err:
  %is_err = icmp eq i8 %st, 4
  br i1 %is_err, label %ret_null, label %chk_busy
chk_busy:
  %is_busy = icmp eq i8 %st, 1
  br i1 %is_busy, label %wait_yield, label %try_claim
wait_yield:
  call void @ptex_spin_yield()
  br label %chk_cache
try_claim:
  %cx = cmpxchg ptr %state_p, i8 0, i8 1 acq_rel acquire, align 1
  %won = extractvalue { i8, i1 } %cx, 1
  br i1 %won, label %decode, label %chk_cache
ret_entry:
  ret ptr %entry_p
decode:
  %p_px = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 8
  %p_fi = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 12
  %p_cd = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 13
  %p_fdh = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 16
  %p_off = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 17
  %pxsz = load i32, ptr %p_px, align 4
  %pxsz64 = sext i32 %pxsz to i64
  %fi_arr = load ptr, ptr %p_fi, align 8
  %cd_arr = load ptr, ptr %p_cd, align 8
  %fdh_arr = load ptr, ptr %p_fdh, align 8
  %off_arr = load ptr, ptr %p_off, align 8
  %ul_p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %f64, i32 0
  %vl_p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %f64, i32 1
  %fl_p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %f64, i32 3
  %ul8 = load i8, ptr %ul_p, align 1
  %vl8 = load i8, ptr %vl_p, align 1
  %fl8 = load i8, ptr %fl_p, align 1
  %is_cf = and i8 %fl8, 1
  %b_cf = icmp ne i8 %is_cf, 0
  %u0 = icmp eq i8 %ul8, 0
  %v0 = icmp eq i8 %vl8, 0
  %r00 = and i1 %u0, %v0
  %use_const = or i1 %b_cf, %r00
  br i1 %use_const, label %bind_const, label %decode_l0
bind_const:
  %cd_off = mul i64 %f64, %pxsz64
  %cd_ptr = getelementptr i8, ptr %cd_arr, i64 %cd_off
  %e1 = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 1
  %e2 = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 2
  %e3 = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 3
  %e4 = getelementptr %struct.LmlPtexFaceData, ptr %entry_p, i64 0, i32 4
  store ptr %cd_ptr, ptr %dp, align 8
  store i32 %pxsz, ptr %e1, align 4
  store i8 0, ptr %e2, align 1
  store i8 0, ptr %e3, align 1
  store i8 1, ptr %e4, align 1
  store atomic i8 2, ptr %state_p release, align 1
  ret ptr %entry_p
decode_l0:
  %fdp = getelementptr i32, ptr %fdh_arr, i64 %f64
  %ofp = getelementptr i64, ptr %off_arr, i64 %f64
  %fdh = load i32, ptr %fdp, align 4
  %foff = load i64, ptr %ofp, align 8
  %res = call ptr @ptex_decode_face_into_slot(ptr %ptex, i32 %fdh, i64 %foff, i8 %ul8, i8 %vl8, ptr %entry_p)
  ret ptr %res
ret_null:
  ret ptr null
}

; ============================================================================
; Pixel & Constant Lookups
; ============================================================================

; API: Read a channel range of face-average data into count floats. Check status before reading output.
define dso_local i32 @lml_ptex_get_face_constant(ptr %ptex, i32 %faceid, i32 %first_chan, i32 %n_chans, ptr %out_floats) nounwind {
entry:
  %pn = icmp eq ptr %ptex, null
  %on = icmp eq ptr %out_floats, null
  %bad_nc = icmp sle i32 %n_chans, 0
  %b0 = or i1 %pn, %on
  %bad_in = or i1 %b0, %bad_nc
  br i1 %bad_in, label %fail, label %chk_fid
chk_fid:
  %p_dt = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 3
  %p_nc = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 5
  %p_nf = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 7
  %p_px = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 8
  %p_cd = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 13
  %nf = load i32, ptr %p_nf, align 4
  %cd = load ptr, ptr %p_cd, align 8
  %ok0 = icmp sge i32 %faceid, 0
  %ok1 = icmp slt i32 %faceid, %nf
  %ok2 = icmp ne ptr %cd, null
  %ok01 = and i1 %ok0, %ok1
  %ok = and i1 %ok01, %ok2
  br i1 %ok, label %do_read, label %fail
do_read:
  %dt = load i32, ptr %p_dt, align 4
  %nc = load i32, ptr %p_nc, align 4
  %pxsz = load i32, ptr %p_px, align 4
  %f64 = sext i32 %faceid to i64
  %px64 = sext i32 %pxsz to i64
  %off = mul i64 %f64, %px64
  %pxp = getelementptr i8, ptr %cd, i64 %off
  call void @ptex_convert_pixel(ptr %pxp, i32 %dt, i32 %nc, i32 %first_chan, i32 %n_chans, ptr %out_floats)
  ret i32 1
fail:
  ret i32 0
}

; API: Read a channel range at integer texel coordinates. Supply count floats and check status before use.
define dso_local i32 @lml_ptex_get_pixel(ptr %ptex, i32 %faceid, i32 %u, i32 %v, i32 %first_chan, i32 %n_chans, ptr %out_floats) nounwind {
entry:
  %pn = icmp eq ptr %ptex, null
  %on = icmp eq ptr %out_floats, null
  %bad_nc = icmp sle i32 %n_chans, 0
  %b0 = or i1 %pn, %on
  %bad_in = or i1 %b0, %bad_nc
  br i1 %bad_in, label %fail, label %load_f
load_f:
  %fd = call ptr @ptex_load_face(ptr %ptex, i32 %faceid)
  %bad = icmp eq ptr %fd, null
  br i1 %bad, label %fail, label %read_px

read_px:
  %p_dt = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 3
  %p_nc = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 5
  %p_px = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 8
  %dt = load i32, ptr %p_dt, align 4
  %nc = load i32, ptr %p_nc, align 4
  %pxsz = load i32, ptr %p_px, align 4

  %dp = getelementptr %struct.LmlPtexFaceData, ptr %fd, i64 0, i32 0
  %up = getelementptr %struct.LmlPtexFaceData, ptr %fd, i64 0, i32 2
  %vp = getelementptr %struct.LmlPtexFaceData, ptr %fd, i64 0, i32 3
  %cp = getelementptr %struct.LmlPtexFaceData, ptr %fd, i64 0, i32 4
  %data = load ptr, ptr %dp, align 8
  %ul8 = load i8, ptr %up, align 1
  %vl8 = load i8, ptr %vp, align 1
  %isc = load i8, ptr %cp, align 1

  %is_const = icmp ne i8 %isc, 0
  br i1 %is_const, label %do_const, label %do_grid

do_const:
  call void @ptex_convert_pixel(ptr %data, i32 %dt, i32 %nc, i32 %first_chan, i32 %n_chans, ptr %out_floats)
  ret i32 1

do_grid:
  %ul = zext i8 %ul8 to i32
  %vl = zext i8 %vl8 to i32
  %resu = shl i32 1, %ul
  %resv = shl i32 1, %vl
  %um1 = sub i32 %resu, 1
  %vm1 = sub i32 %resv, 1
  %u_lt0 = icmp slt i32 %u, 0
  %u0 = select i1 %u_lt0, i32 0, i32 %u
  %u_gt = icmp sgt i32 %u0, %um1
  %uc = select i1 %u_gt, i32 %um1, i32 %u0
  %v_lt0 = icmp slt i32 %v, 0
  %v0 = select i1 %v_lt0, i32 0, i32 %v
  %v_gt = icmp sgt i32 %v0, %vm1
  %vc = select i1 %v_gt, i32 %vm1, i32 %v0

  %vc64 = sext i32 %vc to i64
  %ru64 = sext i32 %resu to i64
  %uc64 = sext i32 %uc to i64
  %px64 = sext i32 %pxsz to i64
  %vr = mul i64 %vc64, %ru64
  %idx = add i64 %vr, %uc64
  %boff = mul i64 %idx, %px64
  %pxp = getelementptr i8, ptr %data, i64 %boff
  call void @ptex_convert_pixel(ptr %pxp, i32 %dt, i32 %nc, i32 %first_chan, i32 %n_chans, ptr %out_floats)
  ret i32 1

fail:
  ret i32 0
}

; ============================================================================
; Point, Bilinear (with Cross-Edge Adjacent Face Lookup), and Filtered UV Eval
; ============================================================================

; API: Read at normalized face-local UV, not integer coordinates. Supply count floats for the chosen channel range.
define dso_local i32 @lml_ptex_eval_point(ptr %ptex, i32 %faceid, float %u, float %v, i32 %first_chan, i32 %n_chans, ptr %out_floats) nounwind {
entry:
  %ru_a = alloca i32, align 4
  %rv_a = alloca i32, align 4
  %pn = icmp eq ptr %ptex, null
  %on = icmp eq ptr %out_floats, null
  %bad_nc = icmp sle i32 %n_chans, 0
  %b0 = or i1 %pn, %on
  %bad_in = or i1 %b0, %bad_nc
  br i1 %bad_in, label %fail, label %chk_fin
chk_fin:
  ; Reject NaN / +-Inf UV before fptosi using ordered predicate
  %au = call float @llvm.fabs.f32(float %u)
  %av = call float @llvm.fabs.f32(float %v)
  %ufin = fcmp olt float %au, f0x7F800000
  %vfin = fcmp olt float %av, f0x7F800000
  %uvfin = and i1 %ufin, %vfin
  br i1 %uvfin, label %chk_res, label %fail_zero
chk_res:
  %ok_r = call i32 @lml_ptex_face_resolution(ptr %ptex, i32 %faceid, ptr %ru_a, ptr %rv_a)
  %rok = icmp ne i32 %ok_r, 0
  br i1 %rok, label %do_eval, label %fail_zero

do_eval:
  %resu = load i32, ptr %ru_a, align 4
  %resv = load i32, ptr %rv_a, align 4
  %p_mt = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 2
  %mt = load i32, ptr %p_mt, align 4
  %ruf = sitofp i32 %resu to float
  %rvf = sitofp i32 %resv to float
  %ut = fmul float %u, %ruf
  %vt = fmul float %v, %rvf
  %um1 = sub i32 %resu, 1
  %vm1 = sub i32 %resv, 1
  %um1f = sitofp i32 %um1 to float
  %vm1f = sitofp i32 %vm1 to float
  %uf_fl = call float @lml_floorf(float %ut)
  %vf_fl = call float @lml_floorf(float %vt)
  ; Clamp float floor into [0, res-1] before fptosi (completely UB-free for all finite floats)
  %uf_c0 = call float @lml_fclamp(float %uf_fl, float 0.0, float %um1f)
  %vf_c0 = call float @lml_fclamp(float %vf_fl, float 0.0, float %vm1f)
  %ui = fptosi float %uf_c0 to i32
  %vi = fptosi float %vf_c0 to i32

  %is_tri = icmp eq i32 %mt, 0
  br i1 %is_tri, label %tri_eval, label %quad_eval

tri_eval:
  %uif = sitofp i32 %ui to float
  %vif = sitofp i32 %vi to float
  %uf = fsub float %ut, %uif
  %vf = fsub float %vt, %vif
  %uvs = fadd float %uf, %vf
  %even = fcmp ole float %uvs, 1.0
  %odd_u = sub i32 %um1, %vi
  %odd_v = sub i32 %um1, %ui
  %fu = select i1 %even, i32 %ui, i32 %odd_u
  %fv = select i1 %even, i32 %vi, i32 %odd_v
  %rt = call i32 @lml_ptex_get_pixel(ptr %ptex, i32 %faceid, i32 %fu, i32 %fv, i32 %first_chan, i32 %n_chans, ptr %out_floats)
  ret i32 %rt

quad_eval:
  %rq = call i32 @lml_ptex_get_pixel(ptr %ptex, i32 %faceid, i32 %ui, i32 %vi, i32 %first_chan, i32 %n_chans, ptr %out_floats)
  ret i32 %rq

fail_zero:
  %nz64 = sext i32 %n_chans to i64
  %zb = shl i64 %nz64, 2
  call void @llvm.memset.p0.i8.i64(ptr %out_floats, i8 0, i64 %zb, i1 false)
  br label %fail
fail:
  ret i32 0
}

; Read adjacent face id and adjacent edge id for (%faceid, %eid) from FaceInfo array.
define internal void @ptex_get_adj(ptr %fi_arr, i32 %faceid, i32 %eid, ptr %out_afid, ptr %out_aeid) nounwind {
entry:
  %f64 = sext i32 %faceid to i64
  %ae_p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %f64, i32 2
  %adjedges = load i8, ptr %ae_p, align 1
  %ae32 = zext i8 %adjedges to i32
  %sh = shl i32 %eid, 1
  %ae_sh = lshr i32 %ae32, %sh
  %aeid = and i32 %ae_sh, 3

  %af0p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %f64, i32 4
  %af1p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %f64, i32 5
  %af2p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %f64, i32 6
  %af3p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %f64, i32 7
  %af0 = load i32, ptr %af0p, align 4
  %af1 = load i32, ptr %af1p, align 4
  %af2 = load i32, ptr %af2p, align 4
  %af3 = load i32, ptr %af3p, align 4
  %is_e1 = icmp eq i32 %eid, 1
  %is_e2 = icmp eq i32 %eid, 2
  %is_e3 = icmp eq i32 %eid, 3
  %af_a = select i1 %is_e1, i32 %af1, i32 %af0
  %af_b = select i1 %is_e2, i32 %af2, i32 %af_a
  %afid = select i1 %is_e3, i32 %af3, i32 %af_b
  store i32 %afid, ptr %out_afid, align 4
  store i32 %aeid, ptr %out_aeid, align 4
  ret void
}

; Fetch rotated tap (%wx, %wy) from adjacent face %afid (rot CCW steps),
; box-averaging (stride-capped to <= 16x16 taps) when %afid has higher resolution.
define internal i32 @ptex_fetch_rotated_tap(ptr %ptex, i32 %afid, i32 %wx, i32 %wy, i32 %resu, i32 %resv, i32 %rot_in, i32 %first_chan, i32 %n_chans, ptr %out_floats) nounwind {
entry:
  %af_ru_a = alloca i32, align 4
  %af_rv_a = alloca i32, align 4
  %tmp_px = alloca [64 x float], align 4
  %acc_px = alloca [64 x float], align 4

  %ok_af = call i32 @lml_ptex_face_resolution(ptr %ptex, i32 %afid, ptr %af_ru_a, ptr %af_rv_a)
  %af_ok = icmp ne i32 %ok_af, 0
  br i1 %af_ok, label %chk_const, label %fail

chk_const:
  %isc = call i32 @lml_ptex_face_is_constant(ptr %ptex, i32 %afid)
  %b_isc = icmp ne i32 %isc, 0
  br i1 %b_isc, label %do_const, label %do_rot

do_const:
  %rc0 = call i32 @lml_ptex_get_face_constant(ptr %ptex, i32 %afid, i32 %first_chan, i32 %n_chans, ptr %out_floats)
  ret i32 %rc0

do_rot:
  %rot = and i32 %rot_in, 3
  %rum1 = sub i32 %resu, 1
  %rvm1 = sub i32 %resv, 1
  %fx = sub i32 %rum1, %wx
  %fy = sub i32 %rvm1, %wy
  %r_is1 = icmp eq i32 %rot, 1
  %r_is2 = icmp eq i32 %rot, 2
  %r_is3 = icmp eq i32 %rot, 3

  %rx_a = select i1 %r_is1, i32 %wy, i32 %wx
  %rx_b = select i1 %r_is2, i32 %fx, i32 %rx_a
  %rx = select i1 %r_is3, i32 %fy, i32 %rx_b

  %ry_a = select i1 %r_is1, i32 %fx, i32 %wy
  %ry_b = select i1 %r_is2, i32 %fy, i32 %ry_a
  %ry = select i1 %r_is3, i32 %wx, i32 %ry_b

  %odd_rot = or i1 %r_is1, %r_is3
  %src_ru = select i1 %odd_rot, i32 %resv, i32 %resu
  %src_rv = select i1 %odd_rot, i32 %resu, i32 %resv

  %af_ru = load i32, ptr %af_ru_a, align 4
  %af_rv = load i32, ptr %af_rv_a, align 4
  ; Compute coordinate remapping in i64 to avoid rx * af_ru i32 overflow
  %rx64 = sext i32 %rx to i64
  %ry64 = sext i32 %ry to i64
  %af_ru64 = sext i32 %af_ru to i64
  %af_rv64 = sext i32 %af_rv to i64
  %src_ru64 = sext i32 %src_ru to i64
  %src_rv64 = sext i32 %src_rv to i64
  %hi_u = icmp sgt i32 %af_ru, %src_ru
  %hi_v = icmp sgt i32 %af_rv, %src_rv
  %need_box = or i1 %hi_u, %hi_v
  br i1 %need_box, label %box_avg, label %single_px

single_px:
  %tx_n64 = mul i64 %rx64, %af_ru64
  %tx64 = sdiv i64 %tx_n64, %src_ru64
  %ty_n64 = mul i64 %ry64, %af_rv64
  %ty64 = sdiv i64 %ty_n64, %src_rv64
  %tx = trunc i64 %tx64 to i32
  %ty = trunc i64 %ty64 to i32
  %rp = call i32 @lml_ptex_get_pixel(ptr %ptex, i32 %afid, i32 %tx, i32 %ty, i32 %first_chan, i32 %n_chans, ptr %out_floats)
  ret i32 %rp

box_avg:
  %du0 = sdiv i32 %af_ru, %src_ru
  %dv0 = sdiv i32 %af_rv, %src_rv
  %du = select i1 %hi_u, i32 %du0, i32 1
  %dv = select i1 %hi_v, i32 %dv0, i32 1
  %du64 = sext i32 %du to i64
  %dv64 = sext i32 %dv to i64
  %tx_hi64 = mul i64 %rx64, %du64
  %tx_lo_n64 = mul i64 %rx64, %af_ru64
  %tx_lo64 = sdiv i64 %tx_lo_n64, %src_ru64
  %tx0_64 = select i1 %hi_u, i64 %tx_hi64, i64 %tx_lo64
  %ty_hi64 = mul i64 %ry64, %dv64
  %ty_lo_n64 = mul i64 %ry64, %af_rv64
  %ty_lo64 = sdiv i64 %ty_lo_n64, %src_rv64
  %ty0_64 = select i1 %hi_v, i64 %ty_hi64, i64 %ty_lo64
  %tx0 = trunc i64 %tx0_64 to i32
  %ty0 = trunc i64 %ty0_64 to i32

  ; Cap box taps to <= 16x16 = 256 via power-of-2 stride sampling (prevents algorithmic DoS)
  %du_big = icmp sgt i32 %du, 16
  %du_sh = lshr i32 %du, 4
  %step_u = select i1 %du_big, i32 %du_sh, i32 1
  %su_cnt = select i1 %du_big, i32 16, i32 %du
  %dv_big = icmp sgt i32 %dv, 16
  %dv_sh = lshr i32 %dv, 4
  %step_v = select i1 %dv_big, i32 %dv_sh, i32 1
  %sv_cnt = select i1 %dv_big, i32 16, i32 %dv

  %gt64 = icmp sgt i32 %n_chans, 64
  %nc_use = select i1 %gt64, i32 64, i32 %n_chans
  %acc0 = getelementptr [64 x float], ptr %acc_px, i64 0, i64 0
  %tmp0 = getelementptr [64 x float], ptr %tmp_px, i64 0, i64 0
  call void @llvm.memset.p0.i8.i64(ptr %acc0, i8 0, i64 256, i1 false)
  br label %by_loop

by_loop:
  %sy = phi i32 [ 0, %box_avg ], [ %sy1, %by_next ]
  %by_done = icmp sge i32 %sy, %sv_cnt
  br i1 %by_done, label %box_norm, label %bx_loop

bx_loop:
  %sx = phi i32 [ 0, %by_loop ], [ %sx1, %bx_next ]
  %bx_done = icmp sge i32 %sx, %su_cnt
  br i1 %bx_done, label %by_next, label %b_tap

b_tap:
  %dx_off = mul i32 %sx, %step_u
  %dy_off = mul i32 %sy, %step_v
  %px_x = add i32 %tx0, %dx_off
  %px_y = add i32 %ty0, %dy_off
  %rb = call i32 @lml_ptex_get_pixel(ptr %ptex, i32 %afid, i32 %px_x, i32 %px_y, i32 %first_chan, i32 %nc_use, ptr %tmp0)
  %rb_ok = icmp ne i32 %rb, 0
  br i1 %rb_ok, label %b_acc, label %fail

b_acc:
  %ci = phi i32 [ 0, %b_tap ], [ %ci1, %b_acc ]
  %ci64 = sext i32 %ci to i64
  %ap = getelementptr [64 x float], ptr %acc_px, i64 0, i64 %ci64
  %tp = getelementptr [64 x float], ptr %tmp_px, i64 0, i64 %ci64
  %av = load float, ptr %ap, align 4
  %tv = load float, ptr %tp, align 4
  %nv = fadd float %av, %tv
  store float %nv, ptr %ap, align 4
  %ci1 = add i32 %ci, 1
  %cm = icmp slt i32 %ci1, %nc_use
  br i1 %cm, label %b_acc, label %bx_next

bx_next:
  %sx1 = add i32 %sx, 1
  br label %bx_loop

by_next:
  %sy1 = add i32 %sy, 1
  br label %by_loop

box_norm:
  %cnt_i = mul i32 %su_cnt, %sv_cnt
  %cnt_f = sitofp i32 %cnt_i to float
  %inv_cnt = fdiv float 1.0, %cnt_f
  br label %bn_loop

bn_loop:
  %ni = phi i32 [ 0, %box_norm ], [ %ni1, %bn_loop ]
  %ni64 = sext i32 %ni to i64
  %nap = getelementptr [64 x float], ptr %acc_px, i64 0, i64 %ni64
  %nav = load float, ptr %nap, align 4
  %scaled = fmul float %nav, %inv_cnt
  %op = getelementptr float, ptr %out_floats, i64 %ni64
  store float %scaled, ptr %op, align 4
  %ni1 = add i32 %ni, 1
  %nm = icmp slt i32 %ni1, %nc_use
  br i1 %nm, label %bn_loop, label %bn_tail

bn_tail:
  ; Zero-fill any extra requested channels beyond 64
  %has_extra = icmp sgt i32 %n_chans, %nc_use
  br i1 %has_extra, label %bn_zloop, label %ret1
bn_zloop:
  %zi = phi i32 [ %nc_use, %bn_tail ], [ %zi1, %bn_zloop ]
  %zi64 = sext i32 %zi to i64
  %zp = getelementptr float, ptr %out_floats, i64 %zi64
  store float 0.0, ptr %zp, align 4
  %zi1 = add i32 %zi, 1
  %zm = icmp slt i32 %zi1, %n_chans
  br i1 %zm, label %bn_zloop, label %ret1

ret1:
  ret i32 1
fail:
  ret i32 0
}

; Fetch a single quad texel tap (ix, iy) that may cross a face edge or corner,
; resolving adjacent faces (rotation + resolution remap), corner valence (exact Disney Ptex
; valence 2/3 weight exclusion, valence 4 diagonal face, valence 5+ average), or border modes.
; Returns 1 if tap is valid (wrote out_floats), or 0 if tap should be excluded from weight sum.
define internal i32 @ptex_fetch_quad_tap(ptr %ptex, i32 %faceid, i32 %resu, i32 %resv, i32 %ix, i32 %iy, i32 %first_chan, i32 %n_chans, ptr %out_floats) nounwind {
entry:
  %af_a = alloca i32, align 4
  %ae_a = alloca i32, align 4
  %afu_a = alloca i32, align 4
  %aeu_a = alloca i32, align 4
  %afv_a = alloca i32, align 4
  %aev_a = alloca i32, align 4
  %cfaces = alloca [10 x i32], align 4
  %cedges = alloca [10 x i32], align 4
  %c_tmp = alloca [64 x float], align 4
  %c_acc = alloca [64 x float], align 4

  %p_nf = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 7
  %p_ub = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 9
  %p_vb = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 10
  %p_fi = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 12
  %nf = load i32, ptr %p_nf, align 4
  %ub = load i32, ptr %p_ub, align 4
  %vb = load i32, ptr %p_vb, align 4
  %fi_arr = load ptr, ptr %p_fi, align 8

  %x_lo = icmp slt i32 %ix, 0
  %x_hi = icmp sge i32 %ix, %resu
  %y_lo = icmp slt i32 %iy, 0
  %y_hi = icmp sge i32 %iy, %resv
  %x_oob = or i1 %x_lo, %x_hi
  %y_oob = or i1 %y_lo, %y_hi
  %any_oob = or i1 %x_oob, %y_oob
  br i1 %any_oob, label %chk_near, label %local_tap

local_tap:
  %r0 = call i32 @lml_ptex_get_pixel(ptr %ptex, i32 %faceid, i32 %ix, i32 %iy, i32 %first_chan, i32 %n_chans, ptr %out_floats)
  ret i32 %r0

chk_near:
  ; Only cross into adjacent faces when tap is 1 texel outside [0, res-1]
  %x_m1 = icmp sge i32 %ix, -1
  %x_p1 = icmp sle i32 %ix, %resu
  %y_m1 = icmp sge i32 %iy, -1
  %y_p1 = icmp sle i32 %iy, %resv
  %nx_ok = and i1 %x_m1, %x_p1
  %ny_ok = and i1 %y_m1, %y_p1
  %near_ok = and i1 %nx_ok, %ny_ok
  br i1 %near_ok, label %chk_corner, label %border_fallback

chk_corner:
  %both_oob = and i1 %x_oob, %y_oob
  br i1 %both_oob, label %handle_corner, label %find_edge

find_edge:
  ; EdgeId: 0=Bottom (y<0), 1=Right (x>=resu), 2=Top (y>=resv), 3=Left (x<0)
  %e0 = select i1 %y_lo, i32 0, i32 2
  %e1 = select i1 %x_hi, i32 1, i32 %e0
  %eid = select i1 %x_lo, i32 3, i32 %e1
  call void @ptex_get_adj(ptr %fi_arr, i32 %faceid, i32 %eid, ptr %af_a, ptr %ae_a)
  %afid = load i32, ptr %af_a, align 4
  %aeid = load i32, ptr %ae_a, align 4
  %has_adj = icmp sge i32 %afid, 0
  br i1 %has_adj, label %do_single_cross, label %border_fallback

do_single_cross:
  %wx_lo = add i32 %ix, %resu
  %wx_hi = sub i32 %ix, %resu
  %wx0 = select i1 %x_lo, i32 %wx_lo, i32 %ix
  %wx = select i1 %x_hi, i32 %wx_hi, i32 %wx0
  %wy_lo = add i32 %iy, %resv
  %wy_hi = sub i32 %iy, %resv
  %wy0 = select i1 %y_lo, i32 %wy_lo, i32 %iy
  %wy = select i1 %y_hi, i32 %wy_hi, i32 %wy0
  %rot0 = sub i32 %eid, %aeid
  %rot = add i32 %rot0, 2
  %rok = call i32 @ptex_fetch_rotated_tap(ptr %ptex, i32 %afid, i32 %wx, i32 %wy, i32 %resu, i32 %resv, i32 %rot, i32 %first_chan, i32 %n_chans, ptr %out_floats)
  %r_good = icmp ne i32 %rok, 0
  br i1 %r_good, label %ret_valid, label %border_fallback

handle_corner:
  %u_eid = select i1 %x_hi, i32 1, i32 3 ; Right(1) or Left(3)
  %v_eid = select i1 %y_hi, i32 2, i32 0 ; Top(2) or Bottom(0)
  call void @ptex_get_adj(ptr %fi_arr, i32 %faceid, i32 %u_eid, ptr %afu_a, ptr %aeu_a)
  call void @ptex_get_adj(ptr %fi_arr, i32 %faceid, i32 %v_eid, ptr %afv_a, ptr %aev_a)
  %afu = load i32, ptr %afu_a, align 4
  %aeu = load i32, ptr %aeu_a, align 4
  %afv = load i32, ptr %afv_a, align 4
  %aev = load i32, ptr %aev_a, align 4
  %hu = icmp sge i32 %afu, 0
  %hv = icmp sge i32 %afv, 0
  %both_adj = and i1 %hu, %hv
  br i1 %both_adj, label %corner_walk_init, label %corner_partial

corner_partial:
  br i1 %hu, label %corner_only_u, label %chk_only_v

corner_only_u:
  %vb_is_blk = icmp eq i32 %vb, 1
  br i1 %vb_is_blk, label %ret_black, label %corner_u_cross
corner_u_cross:
  %wx_u = select i1 %x_lo, i32 %resu, i32 0
  %wx_u1 = sub i32 %wx_u, 1
  %wx_uf = select i1 %x_lo, i32 %wx_u1, i32 0
  %vm1_u = sub i32 %resv, 1
  %wy_uf = select i1 %y_lo, i32 0, i32 %vm1_u
  %rotu0 = sub i32 %u_eid, %aeu
  %rotu = add i32 %rotu0, 2
  %ru_ok = call i32 @ptex_fetch_rotated_tap(ptr %ptex, i32 %afu, i32 %wx_uf, i32 %wy_uf, i32 %resu, i32 %resv, i32 %rotu, i32 %first_chan, i32 %n_chans, ptr %out_floats)
  %ru_g = icmp ne i32 %ru_ok, 0
  br i1 %ru_g, label %ret_valid, label %border_fallback

chk_only_v:
  br i1 %hv, label %corner_only_v, label %border_fallback

corner_only_v:
  %ub_is_blk = icmp eq i32 %ub, 1
  br i1 %ub_is_blk, label %ret_black, label %corner_v_cross
corner_v_cross:
  %wy_v1 = sub i32 %resv, 1
  %wy_vf = select i1 %y_lo, i32 %wy_v1, i32 0
  %um1_v = sub i32 %resu, 1
  %wx_vf = select i1 %x_lo, i32 0, i32 %um1_v
  %rotv0 = sub i32 %v_eid, %aev
  %rotv = add i32 %rotv0, 2
  %rv_ok = call i32 @ptex_fetch_rotated_tap(ptr %ptex, i32 %afv, i32 %wx_vf, i32 %wy_vf, i32 %resu, i32 %resv, i32 %rotv, i32 %first_chan, i32 %n_chans, ptr %out_floats)
  %rv_g = icmp ne i32 %rv_ok, 0
  br i1 %rv_g, label %ret_valid, label %border_fallback

corner_walk_init:
  ; Match PtexSeparableFilter::applyToCorner starting edge id:
  ; Right+Top -> Top(2), Right+Bottom -> Right(1), Left+Top -> Left(3), Left+Bottom -> Bottom(0)
  %ce_r = select i1 %y_hi, i32 2, i32 1
  %ce_l = select i1 %y_hi, i32 3, i32 0
  %c_eid = select i1 %x_hi, i32 %ce_r, i32 %ce_l

  %c_um1 = sub i32 %resu, 1
  %c_vm1 = sub i32 %resv, 1
  %c_wx = select i1 %x_lo, i32 %c_um1, i32 0
  %c_wy = select i1 %y_lo, i32 %c_vm1, i32 0
  br label %cw_loop

cw_loop:
  %wi = phi i32 [ 0, %corner_walk_init ], [ %wi1, %cw_step ]
  %cur_f = phi i32 [ %faceid, %corner_walk_init ], [ %nxt_f, %cw_step ]
  %cur_e = phi i32 [ %c_eid, %corner_walk_init ], [ %nxt_e, %cw_step ]
  %w_done = icmp sge i32 %wi, 10
  br i1 %w_done, label %cw_after, label %cw_adv

cw_adv:
  call void @ptex_get_adj(ptr %fi_arr, i32 %cur_f, i32 %cur_e, ptr %af_a, ptr %ae_a)
  %nxt_f = load i32, ptr %af_a, align 4
  %nxt_ae0 = load i32, ptr %ae_a, align 4
  %nxt_ae1 = add i32 %nxt_ae0, 1
  %nxt_e = and i32 %nxt_ae1, 3
  %nf_bad0 = icmp slt i32 %nxt_f, 0
  %nf_bad1 = icmp sge i32 %nxt_f, %nf
  %back_f = icmp eq i32 %nxt_f, %faceid
  %back_e = icmp eq i32 %nxt_e, %c_eid
  %back = and i1 %back_f, %back_e
  %stop0 = or i1 %nf_bad0, %nf_bad1
  %stop = or i1 %stop0, %back
  br i1 %stop, label %cw_stopped, label %cw_step

cw_stopped:
  %nc_stop = sub i32 %wi, 2
  br label %cw_after

cw_step:
  %wi64 = sext i32 %wi to i64
  %cfp = getelementptr [10 x i32], ptr %cfaces, i64 0, i64 %wi64
  %cep = getelementptr [10 x i32], ptr %cedges, i64 0, i64 %wi64
  store i32 %nxt_f, ptr %cfp, align 4
  store i32 %nxt_e, ptr %cep, align 4
  %wi1 = add i32 %wi, 1
  br label %cw_loop

cw_after:
  %num_c = phi i32 [ 0, %cw_loop ], [ %nc_stop, %cw_stopped ]
  %is_val4 = icmp eq i32 %num_c, 1
  br i1 %is_val4, label %corner_val4, label %chk_val5

corner_val4:
  %cf1p = getelementptr [10 x i32], ptr %cfaces, i64 0, i64 1
  %ce1p = getelementptr [10 x i32], ptr %cedges, i64 0, i64 1
  %cf1 = load i32, ptr %cf1p, align 4
  %ce1 = load i32, ptr %ce1p, align 4
  %crot0 = sub i32 %c_eid, %ce1
  %crot = add i32 %crot0, 2
  %v4ok = call i32 @ptex_fetch_rotated_tap(ptr %ptex, i32 %cf1, i32 %c_wx, i32 %c_wy, i32 %resu, i32 %resv, i32 %crot, i32 %first_chan, i32 %n_chans, ptr %out_floats)
  %v4g = icmp ne i32 %v4ok, 0
  br i1 %v4g, label %ret_valid, label %ret_excluded

chk_val5:
  %is_val5 = icmp sgt i32 %num_c, 1
  br i1 %is_val5, label %corner_val5, label %ret_excluded

corner_val5:
  %gt64c = icmp sgt i32 %n_chans, 64
  %nc_c = select i1 %gt64c, i32 64, i32 %n_chans
  %ca0 = getelementptr [64 x float], ptr %c_acc, i64 0, i64 0
  %ct0 = getelementptr [64 x float], ptr %c_tmp, i64 0, i64 0
  call void @llvm.memset.p0.i8.i64(ptr %ca0, i8 0, i64 256, i1 false)
  br label %v5_loop

v5_loop:
  %vk = phi i32 [ 1, %corner_val5 ], [ %vk1, %v5_next ]
  %v5_cnt = phi i32 [ 0, %corner_val5 ], [ %v5_cnt_n, %v5_next ]
  %v5_done = icmp sgt i32 %vk, %num_c
  br i1 %v5_done, label %v5_norm, label %v5_step

v5_step:
  %vk64 = sext i32 %vk to i64
  %vk_fp = getelementptr [10 x i32], ptr %cfaces, i64 0, i64 %vk64
  %vk_ep = getelementptr [10 x i32], ptr %cedges, i64 0, i64 %vk64
  %vk_f = load i32, ptr %vk_fp, align 4
  %vk_e = load i32, ptr %vk_ep, align 4
  %v5_r0 = sub i32 %c_eid, %vk_e
  %v5_r = add i32 %v5_r0, 2
  %v5_ok = call i32 @ptex_fetch_rotated_tap(ptr %ptex, i32 %vk_f, i32 %c_wx, i32 %c_wy, i32 %resu, i32 %resv, i32 %v5_r, i32 %first_chan, i32 %nc_c, ptr %ct0)
  %v5_good = icmp ne i32 %v5_ok, 0
  br i1 %v5_good, label %v5_acc, label %v5_next

v5_acc:
  %vci = phi i32 [ 0, %v5_step ], [ %vci1, %v5_acc ]
  %vci64 = sext i32 %vci to i64
  %vap = getelementptr [64 x float], ptr %c_acc, i64 0, i64 %vci64
  %vtp = getelementptr [64 x float], ptr %c_tmp, i64 0, i64 %vci64
  %vav = load float, ptr %vap, align 4
  %vtv = load float, ptr %vtp, align 4
  %vnv = fadd float %vav, %vtv
  store float %vnv, ptr %vap, align 4
  %vci1 = add i32 %vci, 1
  %vcm = icmp slt i32 %vci1, %nc_c
  br i1 %vcm, label %v5_acc, label %v5_acc_done

v5_acc_done:
  %v5_cnt1 = add i32 %v5_cnt, 1
  br label %v5_next

v5_next:
  %v5_cnt_n = phi i32 [ %v5_cnt, %v5_step ], [ %v5_cnt1, %v5_acc_done ]
  %vk1 = add i32 %vk, 1
  br label %v5_loop

v5_norm:
  %v5_any = icmp sgt i32 %v5_cnt, 0
  br i1 %v5_any, label %v5_nloop, label %ret_excluded

v5_nloop:
  %vni = phi i32 [ 0, %v5_norm ], [ %vni1, %v5_nloop ]
  %vni64 = sext i32 %vni to i64
  %vnap = getelementptr [64 x float], ptr %c_acc, i64 0, i64 %vni64
  %vnav = load float, ptr %vnap, align 4
  %vop = getelementptr float, ptr %out_floats, i64 %vni64
  store float %vnav, ptr %vop, align 4
  %vni1 = add i32 %vni, 1
  %vnm = icmp slt i32 %vni1, %nc_c
  br i1 %vnm, label %v5_nloop, label %v5_tail

v5_tail:
  %v5_ext = icmp sgt i32 %n_chans, %nc_c
  br i1 %v5_ext, label %v5_zloop, label %ret_val5
v5_zloop:
  %vzi = phi i32 [ %nc_c, %v5_tail ], [ %vzi1, %v5_zloop ]
  %vzi64 = sext i32 %vzi to i64
  %vzp = getelementptr float, ptr %out_floats, i64 %vzi64
  store float 0.0, ptr %vzp, align 4
  %vzi1 = add i32 %vzi, 1
  %vzm = icmp slt i32 %vzi1, %n_chans
  br i1 %vzm, label %v5_zloop, label %ret_val5

ret_val5:
  ret i32 %v5_cnt

ret_excluded:
  ret i32 0

border_fallback:
  ; If either out-of-bounds axis has BorderMode::Black (1), output zero
  %ub_blk = icmp eq i32 %ub, 1
  %vb_blk = icmp eq i32 %vb, 1
  %xb = and i1 %x_oob, %ub_blk
  %yb = and i1 %y_oob, %vb_blk
  %is_blk = or i1 %xb, %yb
  br i1 %is_blk, label %ret_black, label %remap_border

ret_black:
  %n_pos = icmp sgt i32 %n_chans, 0
  br i1 %n_pos, label %blk_loop, label %ret_valid
blk_loop:
  %bi = phi i32 [ 0, %ret_black ], [ %bi1, %blk_loop ]
  %bi64 = sext i32 %bi to i64
  %bp = getelementptr float, ptr %out_floats, i64 %bi64
  store float 0.0, ptr %bp, align 4
  %bi1 = add i32 %bi, 1
  %bm = icmp slt i32 %bi1, %n_chans
  br i1 %bm, label %blk_loop, label %ret_valid

remap_border:
  ; Match Disney Ptex PtexSeparableKernel::mergeL/R/B/T: non-black border edges clamp
  %um1b = sub i32 %resu, 1
  %vm1b = sub i32 %resv, 1
  %x_cl0 = select i1 %x_lo, i32 0, i32 %ix
  %fx_b = select i1 %x_hi, i32 %um1b, i32 %x_cl0
  %y_cl0 = select i1 %y_lo, i32 0, i32 %iy
  %fy_b = select i1 %y_hi, i32 %vm1b, i32 %y_cl0

  %rb = call i32 @lml_ptex_get_pixel(ptr %ptex, i32 %faceid, i32 %fx_b, i32 %fy_b, i32 %first_chan, i32 %n_chans, ptr %out_floats)
  ret i32 %rb

ret_valid:
  ret i32 1
}

; API: Interpolate normalized face UVs into caller channel storage. Triangle faces use point lookup rather than quad adjacency.
define dso_local i32 @lml_ptex_eval_bilinear(ptr %ptex, i32 %faceid, float %u_in, float %v_in, i32 %first_chan, i32 %n_chans, ptr %out_floats) nounwind {
entry:
  %ru_a = alloca i32, align 4
  %rv_a = alloca i32, align 4
  %t00 = alloca [64 x float], align 4
  %t10 = alloca [64 x float], align 4
  %t01 = alloca [64 x float], align 4
  %t11 = alloca [64 x float], align 4

  %pn = icmp eq ptr %ptex, null
  %on = icmp eq ptr %out_floats, null
  %bad_nc = icmp sle i32 %n_chans, 0
  %b0 = or i1 %pn, %on
  %bad_in = or i1 %b0, %bad_nc
  br i1 %bad_in, label %fail, label %chk_fin

chk_fin:
  ; Reject NaN / +-Inf UV with ordered predicates before border/fptosi
  %au_i = call float @llvm.fabs.f32(float %u_in)
  %av_i = call float @llvm.fabs.f32(float %v_in)
  %ufin = fcmp olt float %au_i, f0x7F800000
  %vfin = fcmp olt float %av_i, f0x7F800000
  %uvfin = and i1 %ufin, %vfin
  br i1 %uvfin, label %chk_face, label %fail_zero

chk_face:
  %ok_r = call i32 @lml_ptex_face_resolution(ptr %ptex, i32 %faceid, ptr %ru_a, ptr %rv_a)
  %rok = icmp ne i32 %ok_r, 0
  br i1 %rok, label %apply_border, label %fail_zero

apply_border:
  %p_mt = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 2
  %p_ub = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 9
  %p_vb = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 10
  %p_fi = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 12
  %mt = load i32, ptr %p_mt, align 4
  %ub = load i32, ptr %p_ub, align 4
  %vb = load i32, ptr %p_vb, align 4
  %fi_arr = load ptr, ptr %p_fi, align 8

  ; Apply border modes BEFORE flag_nbconstant shortcut
  %ub_cl = icmp eq i32 %ub, 0
  %ub_pe = icmp eq i32 %ub, 2
  %u_cl = call float @lml_fclamp(float %u_in, float 0.0, float 1.0)
  %u_fl = call float @lml_floorf(float %u_in)
  %u_pe = fsub float %u_in, %u_fl
  %u0 = select i1 %ub_pe, float %u_pe, float %u_in
  %u = select i1 %ub_cl, float %u_cl, float %u0

  %vb_cl = icmp eq i32 %vb, 0
  %vb_pe = icmp eq i32 %vb, 2
  %v_cl = call float @lml_fclamp(float %v_in, float 0.0, float 1.0)
  %v_fl = call float @lml_floorf(float %v_in)
  %v_pe = fsub float %v_in, %v_fl
  %v0 = select i1 %vb_pe, float %v_pe, float %v_in
  %v = select i1 %vb_cl, float %v_cl, float %v0

  %ub_blk = icmp eq i32 %ub, 1
  %vb_blk = icmp eq i32 %vb, 1
  %u_bad0 = fcmp ule float %u, -1.0
  %u_bad1 = fcmp uge float %u, 2.0
  %u_bad = or i1 %u_bad0, %u_bad1
  %v_bad0 = fcmp ule float %v, -1.0
  %v_bad1 = fcmp uge float %v, 2.0
  %v_bad = or i1 %v_bad0, %v_bad1
  %blk_u = and i1 %ub_blk, %u_bad
  %blk_v = and i1 %vb_blk, %v_bad
  %ret_blk = or i1 %blk_u, %blk_v
  br i1 %ret_blk, label %out_zero, label %chk_const

out_zero:
  br label %oz_loop
oz_loop:
  %zi = phi i32 [ 0, %out_zero ], [ %zi1, %oz_loop ]
  %zi64 = sext i32 %zi to i64
  %zp = getelementptr float, ptr %out_floats, i64 %zi64
  store float 0.0, ptr %zp, align 4
  %zi1 = add i32 %zi, 1
  %zm = icmp slt i32 %zi1, %n_chans
  br i1 %zm, label %oz_loop, label %ret_ok

chk_const:
  %f64 = sext i32 %faceid to i64
  %fl_p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %f64, i32 3
  %fl = load i8, ptr %fl_p, align 1
  %nbc = and i8 %fl, 4 ; flag_nbconstant
  %is_nbc = icmp ne i8 %nbc, 0
  ; Only take constant fast-path when neither axis uses BorderMode::Black (so black border blends accurately)
  %any_blk_mode = or i1 %ub_blk, %vb_blk
  %no_blk_mode = xor i1 %any_blk_mode, true
  %use_nbc = and i1 %is_nbc, %no_blk_mode
  br i1 %use_nbc, label %ret_const, label %chk_mt

ret_const:
  %rc = call i32 @lml_ptex_get_face_constant(ptr %ptex, i32 %faceid, i32 %first_chan, i32 %n_chans, ptr %out_floats)
  ret i32 %rc

chk_mt:
  %is_tri = icmp eq i32 %mt, 0
  br i1 %is_tri, label %do_tri, label %do_quad

do_tri:
  %rt = call i32 @lml_ptex_eval_point(ptr %ptex, i32 %faceid, float %u, float %v, i32 %first_chan, i32 %n_chans, ptr %out_floats)
  ret i32 %rt

do_quad:
  %resu = load i32, ptr %ru_a, align 4
  %resv = load i32, ptr %rv_a, align 4
  %ruf = sitofp i32 %resu to float
  %rvf = sitofp i32 %resv to float
  %fu = call float @llvm.fmuladd.f32(float %u, float %ruf, float -0.5)
  %fv = call float @llvm.fmuladd.f32(float %v, float %rvf, float -0.5)
  %fu_fl = call float @lml_floorf(float %fu)
  %fv_fl = call float @lml_floorf(float %fv)
  ; Guard finite range [-2^30, 2^30] before fptosi
  %fu_ok0 = fcmp oge float %fu_fl, -1073741824.0
  %fu_ok1 = fcmp ole float %fu_fl, 1073741824.0
  %fv_ok0 = fcmp oge float %fv_fl, -1073741824.0
  %fv_ok1 = fcmp ole float %fv_fl, 1073741824.0
  %fu_ok = and i1 %fu_ok0, %fu_ok1
  %fv_ok = and i1 %fv_ok0, %fv_ok1
  %fuv_ok = and i1 %fu_ok, %fv_ok
  br i1 %fuv_ok, label %do_quad_taps, label %fail_zero

do_quad_taps:
  %iu0 = fptosi float %fu_fl to i32
  %iv0 = fptosi float %fv_fl to i32
  %iu1 = add nsw i32 %iu0, 1
  %iv1 = add nsw i32 %iv0, 1
  %du = fsub contract nsz float %fu, %fu_fl
  %dv = fsub contract nsz float %fv, %fv_fl
  %omdu = fsub contract nsz float 1.0, %du
  %omdv = fsub contract nsz float 1.0, %dv
  %w00 = fmul contract nsz float %omdu, %omdv
  %w10 = fmul contract nsz float %du, %omdv
  %w01 = fmul contract nsz float %omdu, %dv
  %w11 = fmul contract nsz float %du, %dv

  ; Interior (non-border) fast path: all 4 taps lie strictly inside [0,resu)x[0,resv) of this face
  ; Avoids 4x memset, 4x ptex_load_face atomic acquire, and border/corner dispatch
  %in_u0 = icmp sge i32 %iu0, 0
  %in_u1 = icmp slt i32 %iu1, %resu
  %in_v0 = icmp sge i32 %iv0, 0
  %in_v1 = icmp slt i32 %iv1, %resv
  %in_u = and i1 %in_u0, %in_u1
  %in_v = and i1 %in_v0, %in_v1
  %is_int_raw = and i1 %in_u, %in_v
  %is_int = call i1 @llvm.expect.i1(i1 %is_int_raw, i1 true)
  br i1 %is_int, label %int_fast, label %border_taps

int_fast:
  %fd_i = call ptr @ptex_load_face(ptr %ptex, i32 %faceid)
  %fd_null = icmp eq ptr %fd_i, null
  br i1 %fd_null, label %fail_zero, label %int_loaded

int_loaded:
  %p_dt_i = getelementptr inbounds %struct.LmlPtex, ptr %ptex, i64 0, i32 3
  %p_nc_i = getelementptr inbounds %struct.LmlPtex, ptr %ptex, i64 0, i32 5
  %p_px_i = getelementptr inbounds %struct.LmlPtex, ptr %ptex, i64 0, i32 8
  %dt_i = load i32, ptr %p_dt_i, align 4
  %nc_i = load i32, ptr %p_nc_i, align 4
  %pxsz_i = load i32, ptr %p_px_i, align 4
  %dp_i = getelementptr inbounds %struct.LmlPtexFaceData, ptr %fd_i, i64 0, i32 0
  %cp_i = getelementptr inbounds %struct.LmlPtexFaceData, ptr %fd_i, i64 0, i32 4
  %data_i = load ptr, ptr %dp_i, align 8
  %isc_i = load i8, ptr %cp_i, align 1
  %is_c_i = icmp ne i8 %isc_i, 0
  br i1 %is_c_i, label %int_const, label %int_grid

int_const:
  call void @ptex_convert_pixel(ptr %data_i, i32 %dt_i, i32 %nc_i, i32 %first_chan, i32 %n_chans, ptr %out_floats)
  ret i32 1

int_grid:
  %fc_ok_i = icmp sge i32 %first_chan, 0
  %rem_i = sub i32 %nc_i, %first_chan
  %has_rem_i = icmp sgt i32 %rem_i, 0
  %go_i = and i1 %fc_ok_i, %has_rem_i
  br i1 %go_i, label %int_grid_setup, label %out_zero

int_grid_setup:
  %lt_rem_i = icmp slt i32 %n_chans, %rem_i
  %cnt_i = select i1 %lt_rem_i, i32 %n_chans, i32 %rem_i
  %px64_i = zext nneg i32 %pxsz_i to i64
  %ru64_i = zext nneg i32 %resu to i64
  %row_b_i = mul nuw nsw i64 %ru64_i, %px64_i
  %iv0_64 = zext nneg i32 %iv0 to i64
  %iu0_64 = zext nneg i32 %iu0 to i64
  %r0_off_i = mul nuw nsw i64 %iv0_64, %row_b_i
  %u0_off_i = mul nuw nsw i64 %iu0_64, %px64_i
  %o00_i = add nuw nsw i64 %r0_off_i, %u0_off_i
  %o10_i = add nuw nsw i64 %o00_i, %px64_i
  %o01_i = add nuw nsw i64 %o00_i, %row_b_i
  %o11_i = add nuw nsw i64 %o01_i, %px64_i
  %ip00 = getelementptr inbounds i8, ptr %data_i, i64 %o00_i
  %ip10 = getelementptr inbounds i8, ptr %data_i, i64 %o10_i
  %ip01 = getelementptr inbounds i8, ptr %data_i, i64 %o01_i
  %ip11 = getelementptr inbounds i8, ptr %data_i, i64 %o11_i
  %fc64_i = zext nneg i32 %first_chan to i64
  br label %int_grid_loop

int_grid_loop:
  %ici = phi i32 [ 0, %int_grid_setup ], [ %ici1, %int_grid_loop ]
  %ici64 = zext nneg i32 %ici to i64
  %ch_i = add nuw nsw i64 %fc64_i, %ici64
  %bv_i = call float @ptex_bilerp_chan(ptr %ip00, ptr %ip10, ptr %ip01, ptr %ip11, i32 %dt_i, i64 %ch_i, float %w00, float %w10, float %w01, float %w11)
  %iop = getelementptr inbounds float, ptr %out_floats, i64 %ici64
  store float %bv_i, ptr %iop, align 4
  %ici1 = add nuw nsw i32 %ici, 1
  %icm = icmp slt i32 %ici1, %cnt_i
  br i1 %icm, label %int_grid_loop, label %int_grid_tail

int_grid_tail:
  %has_ext_i = icmp sgt i32 %n_chans, %cnt_i
  br i1 %has_ext_i, label %int_zloop, label %ret_ok

int_zloop:
  %izi = phi i32 [ %cnt_i, %int_grid_tail ], [ %izi1, %int_zloop ]
  %izi64 = zext nneg i32 %izi to i64
  %izp = getelementptr inbounds float, ptr %out_floats, i64 %izi64
  store float 0.0, ptr %izp, align 4
  %izi1 = add nuw nsw i32 %izi, 1
  %izm = icmp slt i32 %izi1, %n_chans
  br i1 %izm, label %int_zloop, label %ret_ok

border_taps:

  %gt64 = icmp sgt i32 %n_chans, 64
  %nc_use = select i1 %gt64, i32 64, i32 %n_chans
  %p00 = getelementptr [64 x float], ptr %t00, i64 0, i64 0
  %p10 = getelementptr [64 x float], ptr %t10, i64 0, i64 0
  %p01 = getelementptr [64 x float], ptr %t01, i64 0, i64 0
  %p11 = getelementptr [64 x float], ptr %t11, i64 0, i64 0
  ; Zero tap buffers so excluded/failed taps never contribute uninit NaN via 0.0*NaN
  %nc_bytes = shl i32 %nc_use, 2
  %nc_bytes64 = zext i32 %nc_bytes to i64
  call void @llvm.memset.p0.i8.i64(ptr %p00, i8 0, i64 %nc_bytes64, i1 false)
  call void @llvm.memset.p0.i8.i64(ptr %p10, i8 0, i64 %nc_bytes64, i1 false)
  call void @llvm.memset.p0.i8.i64(ptr %p01, i8 0, i64 %nc_bytes64, i1 false)
  call void @llvm.memset.p0.i8.i64(ptr %p11, i8 0, i64 %nc_bytes64, i1 false)

  %ok00 = call i32 @ptex_fetch_quad_tap(ptr %ptex, i32 %faceid, i32 %resu, i32 %resv, i32 %iu0, i32 %iv0, i32 %first_chan, i32 %nc_use, ptr %p00)
  %ok10 = call i32 @ptex_fetch_quad_tap(ptr %ptex, i32 %faceid, i32 %resu, i32 %resv, i32 %iu1, i32 %iv0, i32 %first_chan, i32 %nc_use, ptr %p10)
  %ok01 = call i32 @ptex_fetch_quad_tap(ptr %ptex, i32 %faceid, i32 %resu, i32 %resv, i32 %iu0, i32 %iv1, i32 %first_chan, i32 %nc_use, ptr %p01)
  %ok11 = call i32 @ptex_fetch_quad_tap(ptr %ptex, i32 %faceid, i32 %resu, i32 %resv, i32 %iu1, i32 %iv1, i32 %first_chan, i32 %nc_use, ptr %p11)

  %b00 = icmp ne i32 %ok00, 0
  %b10 = icmp ne i32 %ok10, 0
  %b01 = icmp ne i32 %ok01, 0
  %b11 = icmp ne i32 %ok11, 0
  %fw00 = select i1 %b00, float %w00, float 0.0
  %fw10 = select i1 %b10, float %w10, float 0.0
  %fw01 = select i1 %b01, float %w01, float 0.0
  %fw11 = select i1 %b11, float %w11, float 0.0
  %c00_f = sitofp i32 %ok00 to float
  %c10_f = sitofp i32 %ok10 to float
  %c01_f = sitofp i32 %ok01 to float
  %c11_f = sitofp i32 %ok11 to float
  %tw00 = fmul float %w00, %c00_f
  %tw10 = fmul float %w10, %c10_f
  %tw01 = fmul float %w01, %c01_f
  %tw11 = fmul float %w11, %c11_f
  %ws0 = fadd float %tw00, %tw10
  %ws1 = fadd float %tw01, %tw11
  %wsum = fadd float %ws0, %ws1
  %wsum_pos = fcmp ogt float %wsum, 0.0
  br i1 %wsum_pos, label %blend_init, label %fail_zero

blend_init:
  %inv_w = fdiv float 1.0, %wsum
  br label %blend_loop

blend_loop:
  %bi = phi i32 [ 0, %blend_init ], [ %bi1, %blend_loop ]
  %bi64 = sext i32 %bi to i64
  %q00 = getelementptr [64 x float], ptr %t00, i64 0, i64 %bi64
  %q10 = getelementptr [64 x float], ptr %t10, i64 0, i64 %bi64
  %q01 = getelementptr [64 x float], ptr %t01, i64 0, i64 %bi64
  %q11 = getelementptr [64 x float], ptr %t11, i64 0, i64 %bi64
  %v00 = load float, ptr %q00, align 4
  %v10 = load float, ptr %q10, align 4
  %v01 = load float, ptr %q01, align 4
  %v11 = load float, ptr %q11, align 4
  %s0 = fmul float %fw00, %v00
  %s1 = call float @llvm.fmuladd.f32(float %fw10, float %v10, float %s0)
  %s2 = call float @llvm.fmuladd.f32(float %fw01, float %v01, float %s1)
  %s3 = call float @llvm.fmuladd.f32(float %fw11, float %v11, float %s2)
  %s_fin = fmul float %s3, %inv_w
  %op = getelementptr float, ptr %out_floats, i64 %bi64
  store float %s_fin, ptr %op, align 4
  %bi1 = add i32 %bi, 1
  %bmore = icmp slt i32 %bi1, %nc_use
  br i1 %bmore, label %blend_loop, label %blend_tail

blend_tail:
  %bl_ext = icmp sgt i32 %n_chans, %nc_use
  br i1 %bl_ext, label %bl_zloop, label %ret_ok
bl_zloop:
  %bzi = phi i32 [ %nc_use, %blend_tail ], [ %bzi1, %bl_zloop ]
  %bzi64 = sext i32 %bzi to i64
  %bzp = getelementptr float, ptr %out_floats, i64 %bzi64
  store float 0.0, ptr %bzp, align 4
  %bzi1 = add i32 %bzi, 1
  %bzm = icmp slt i32 %bzi1, %n_chans
  br i1 %bzm, label %bl_zloop, label %ret_ok

ret_ok:
  ret i32 1
fail_zero:
  %fz64 = sext i32 %n_chans to i64
  %fzb = shl i64 %fz64, 2
  call void @llvm.memset.p0.i8.i64(ptr %out_floats, i8 0, i64 %fzb, i1 false)
  br label %fail
fail:
  ret i32 0
}

; ============================================================================
; Cubic B-spline Separable Filter (PtexFilter::f_bspline, lerp=false, sharpness=0)
; ============================================================================

define internal float @ptex_bspline_eval(float %x_in) nounwind memory(none) {
entry:
  %x = call float @llvm.fabs.f32(float %x_in)
  %lt1 = fcmp olt float %x, 1.0
  br i1 %lt1, label %inner, label %chk2
inner:
  ; (0.5*x - 1.0)*x*x + 2/3
  %a0 = call float @llvm.fmuladd.f32(float 0.5, float %x, float -1.0)
  %x2 = fmul float %x, %x
  %r0 = call float @llvm.fmuladd.f32(float %a0, float %x2, float f0x3F2AAAAB)
  ret float %r0
chk2:
  %lt2 = fcmp olt float %x, 2.0
  br i1 %lt2, label %outer, label %zero
outer:
  ; ((-1/6*x + 1.0)*x - 2.0)*x + 4/3
  %b0 = call float @llvm.fmuladd.f32(float f0xBE2AAAAB, float %x, float 1.0)
  %b1 = call float @llvm.fmuladd.f32(float %b0, float %x, float -2.0)
  %r1 = call float @llvm.fmuladd.f32(float %b1, float %x, float f0x3FAAAAAB)
  ret float %r1
zero:
  ret float 0.0
}

define internal float @ptex_blur_eval(float %x_in) nounwind memory(none) {
entry:
  %x = call float @llvm.fabs.f32(float %x_in)
  %lt1 = fcmp olt float %x, 1.0
  br i1 %lt1, label %inner, label %zero
inner:
  ; (2.0*x - 3.0)*x*x + 1.0
  %a0 = call float @llvm.fmuladd.f32(float 2.0, float %x, float -3.0)
  %x2 = fmul float %x, %x
  %r0 = call float @llvm.fmuladd.f32(float %a0, float %x2, float 1.0)
  ret float %r0
zero:
  ret float 0.0
}

define internal float @ptex_recip_pow2(i32 %p) nounwind memory(none) {
entry:
  %e = sub i32 127, %p
  %b = shl i32 %e, 23
  %f = bitcast i32 %b to float
  ret float %f
}

define internal i32 @ptex_calc_res_from_width(float %w) nounwind memory(none) {
entry:
  %bi = bitcast float %w to i32
  %s = lshr i32 %bi, 23
  %e = and i32 %s, 255
  %r = sub i32 127, %e
  ret i32 %r
}

; PtexWidth4Filter::buildKernelAxis with lerp=false
define internal void @ptex_build_kernel_axis(float %u, float %uw_in, i32 %f_ulog2, ptr %out_ulog2, ptr %out_u, ptr %out_uw, ptr %ku) nounwind {
entry:
  %min_w = call float @ptex_recip_pow2(i32 %f_ulog2)
  %lt_min = fcmp olt float %uw_in, %min_w
  %uw_is_nan = fcmp uno float %uw_in, %uw_in
  %use_min = or i1 %lt_min, %uw_is_nan
  %uw = select i1 %use_min, float %min_w, float %uw_in
  %ge025 = fcmp oge float %uw, 0.25
  br i1 %ge025, label %large, label %normal

large:
  %lt05 = fcmp olt float %uw, 0.5
  br i1 %lt05, label %l_r2, label %l_chk1

l_r2:
  store i32 2, ptr %out_ulog2, align 4
  %up2 = call float @llvm.fmuladd.f32(float %u, float 4.0, float -0.5)
  %um2 = fsub float %up2, 2.0
  %ua2 = fadd float %up2, 2.0
  %c1_2 = call float @lml_ceilf(float %um2)
  %c2_2 = call float @lml_ceilf(float %ua2)
  %i1_2a = fptosi float %c1_2 to i32
  %i2_2a = fptosi float %c2_2 to i32
  %i1_2 = and i32 %i1_2a, -2
  %i2_2p = add i32 %i2_2a, 1
  %i2_2 = and i32 %i2_2p, -2
  %kw_2r = sub i32 %i2_2, %i1_2
  %kw_2c = icmp sgt i32 %kw_2r, 10
  %kw_2 = select i1 %kw_2c, i32 10, i32 %kw_2r
  store i32 %i1_2, ptr %out_u, align 4
  store i32 %kw_2, ptr %out_uw, align 4
  %i1_2f = sitofp i32 %i1_2 to float
  %x1_2 = fsub float %i1_2f, %up2
  br label %l_r2_loop

l_r2_loop:
  %k2 = phi i32 [ 0, %l_r2 ], [ %k2_n, %l_r2_body ]
  %k2_done = icmp sge i32 %k2, %kw_2
  br i1 %k2_done, label %ret, label %l_r2_body
l_r2_body:
  %k2f = sitofp i32 %k2 to float
  %xa2 = fadd float %x1_2, %k2f
  %ka2 = call float @ptex_bspline_eval(float %xa2)
  %k2_64 = sext i32 %k2 to i64
  %kp2 = getelementptr float, ptr %ku, i64 %k2_64
  store float %ka2, ptr %kp2, align 4
  %k2_n = add i32 %k2, 1
  br label %l_r2_loop

l_chk1:
  %lt1 = fcmp olt float %uw, 1.0
  br i1 %lt1, label %l_r1, label %l_r0

l_r1:
  store i32 1, ptr %out_ulog2, align 4
  %up1 = call float @llvm.fmuladd.f32(float %u, float 2.0, float -0.5)
  %um05 = fsub float %u, 0.5
  %fl1 = call float @lml_floorf(float %um05)
  %fl1i = fptosi float %fl1 to i32
  %ku1 = shl i32 %fl1i, 1
  store i32 %ku1, ptr %out_u, align 4
  store i32 4, ptr %out_uw, align 4
  %ku1f = sitofp i32 %ku1 to float
  %x1_1 = fsub float %ku1f, %up1
  %sd0 = call float @llvm.fmuladd.f32(float %uw, float 1.5, float 0.5)
  %s1 = fdiv float 1.0, %sd0
  br label %l_r1_loop

l_r1_loop:
  %k1 = phi i32 [ 0, %l_r1 ], [ %k1_n, %l_r1_body ]
  %k1_done = icmp sge i32 %k1, 4
  br i1 %k1_done, label %ret, label %l_r1_body
l_r1_body:
  %k1f = sitofp i32 %k1 to float
  %xa1 = fadd float %x1_1, %k1f
  %xs1 = fmul float %xa1, %s1
  %ka1 = call float @ptex_blur_eval(float %xs1)
  %k1_64 = sext i32 %k1 to i64
  %kp1 = getelementptr float, ptr %ku, i64 %k1_64
  store float %ka1, ptr %kp1, align 4
  %k1_n = add i32 %k1, 1
  br label %l_r1_loop

l_r0:
  store i32 0, ptr %out_ulog2, align 4
  %up0 = fsub float %u, 0.5
  %ui0f = call float @lml_floorf(float %up0)
  %ui0 = fptosi float %ui0f to i32
  %dx0 = fsub float %up0, %ui0f
  %w0 = call float @ptex_blur_eval(float %dx0)
  %w1 = fsub float 1.0, %w0
  store i32 %ui0, ptr %out_u, align 4
  store i32 2, ptr %out_uw, align 4
  store float %w0, ptr %ku, align 4
  %kp01 = getelementptr float, ptr %ku, i64 1
  store float %w1, ptr %kp01, align 4
  ret void

normal:
  %res_l2 = call i32 @ptex_calc_res_from_width(float %uw)
  %rl_neg = icmp slt i32 %res_l2, 0
  %rl_c0 = select i1 %rl_neg, i32 0, i32 %res_l2
  %rl_hi = icmp sgt i32 %rl_c0, %f_ulog2
  %rl = select i1 %rl_hi, i32 %f_ulog2, i32 %rl_c0
  store i32 %rl, ptr %out_ulog2, align 4
  %resu = shl i32 1, %rl
  %ruf = sitofp i32 %resu to float
  %upn = call float @llvm.fmuladd.f32(float %u, float %ruf, float -0.5)
  %uwpix = fmul float %uw, %ruf
  %dupix = fmul float %uwpix, 2.0
  %nlo_f = fsub float %upn, %dupix
  %nhi_f = fadd float %upn, %dupix
  %nc1 = call float @lml_ceilf(float %nlo_f)
  %nc2 = call float @lml_ceilf(float %nhi_f)
  %u1n = fptosi float %nc1 to i32
  %u2n = fptosi float %nc2 to i32
  %kwn_r = sub i32 %u2n, %u1n
  %kwn_hi = icmp sgt i32 %kwn_r, 10
  %kwn_0 = select i1 %kwn_hi, i32 10, i32 %kwn_r
  %kwn_lo = icmp slt i32 %kwn_0, 1
  %kwn = select i1 %kwn_lo, i32 1, i32 %kwn_0
  store i32 %u1n, ptr %out_u, align 4
  store i32 %kwn, ptr %out_uw, align 4
  %u1nf = sitofp i32 %u1n to float
  %dxn = fsub float %u1nf, %upn
  %x1n = fdiv float %dxn, %uwpix
  %stepn = fdiv float 1.0, %uwpix
  br label %n_loop

n_loop:
  %kn = phi i32 [ 0, %normal ], [ %kn_n, %n_body ]
  %kn_done = icmp sge i32 %kn, %kwn
  br i1 %kn_done, label %ret, label %n_body
n_body:
  %knf = sitofp i32 %kn to float
  %xan = call float @llvm.fmuladd.f32(float %knf, float %stepn, float %x1n)
  %wn = call float @ptex_bspline_eval(float %xan)
  %kn64 = sext i32 %kn to i64
  %kpn = getelementptr float, ptr %ku, i64 %kn64
  store float %wn, ptr %kpn, align 4
  %kn_n = add i32 %kn, 1
  br label %n_loop

ret:
  ret void
}

define internal float @ptex_k_accum(ptr %arr, i32 %start, i32 %n) nounwind memory(read) {
entry:
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %body ]
  %s = phi float [ 0.0, %entry ], [ %s1, %body ]
  %done = icmp sge i32 %i, %n
  br i1 %done, label %ret, label %body
body:
  %idx = add i32 %start, %i
  %idx64 = sext i32 %idx to i64
  %p = getelementptr float, ptr %arr, i64 %idx64
  %v = load float, ptr %p, align 4
  %s1 = fadd float %s, %v
  %i1 = add i32 %i, 1
  br label %loop
ret:
  ret float %s
}

define internal float @ptex_k_weight(ptr %k) nounwind memory(read) {
entry:
  %uwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 4
  %vwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 5
  %ku = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 6, i64 0
  %kv = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 7, i64 0
  %kuop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 8
  %kvop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 9
  %uw = load i32, ptr %uwp, align 4
  %vw = load i32, ptr %vwp, align 4
  %kuo = load i32, ptr %kuop, align 4
  %kvo = load i32, ptr %kvop, align 4
  %su = call float @ptex_k_accum(ptr %ku, i32 %kuo, i32 %uw)
  %sv = call float @ptex_k_accum(ptr %kv, i32 %kvo, i32 %vw)
  %w = fmul float %su, %sv
  ret float %w
}

define internal void @ptex_k_strip_zeros(ptr %k) nounwind {
entry:
  %up = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 2
  %vp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 3
  %uwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 4
  %vwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 5
  %ku = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 6, i64 0
  %kv = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 7, i64 0
  %kuop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 8
  %kvop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 9
  br label %ul
ul:
  %uw0 = load i32, ptr %uwp, align 4
  %ug0 = icmp sgt i32 %uw0, 1
  br i1 %ug0, label %ul_c, label %ur
ul_c:
  %kuo0 = load i32, ptr %kuop, align 4
  %kuo0_64 = sext i32 %kuo0 to i64
  %p0 = getelementptr float, ptr %ku, i64 %kuo0_64
  %v0 = load float, ptr %p0, align 4
  %z0 = fcmp oeq float %v0, 0.0
  br i1 %z0, label %ul_s, label %ur
ul_s:
  %u0 = load i32, ptr %up, align 4
  %kuo0n = add i32 %kuo0, 1
  %u0n = add i32 %u0, 1
  %uw0n = sub i32 %uw0, 1
  store i32 %kuo0n, ptr %kuop, align 4
  store i32 %u0n, ptr %up, align 4
  store i32 %uw0n, ptr %uwp, align 4
  br label %ul
ur:
  %uw1 = load i32, ptr %uwp, align 4
  %ug1 = icmp sgt i32 %uw1, 1
  br i1 %ug1, label %ur_c, label %vl
ur_c:
  %kuo1 = load i32, ptr %kuop, align 4
  %idx1 = add i32 %kuo1, %uw1
  %idx1m = sub i32 %idx1, 1
  %idx1_64 = sext i32 %idx1m to i64
  %p1 = getelementptr float, ptr %ku, i64 %idx1_64
  %v1 = load float, ptr %p1, align 4
  %z1 = fcmp oeq float %v1, 0.0
  br i1 %z1, label %ur_s, label %vl
ur_s:
  %uw1n = sub i32 %uw1, 1
  store i32 %uw1n, ptr %uwp, align 4
  br label %ur
vl:
  %vw0 = load i32, ptr %vwp, align 4
  %vg0 = icmp sgt i32 %vw0, 1
  br i1 %vg0, label %vl_c, label %vr
vl_c:
  %kvo0 = load i32, ptr %kvop, align 4
  %kvo0_64 = sext i32 %kvo0 to i64
  %pv0 = getelementptr float, ptr %kv, i64 %kvo0_64
  %vv0 = load float, ptr %pv0, align 4
  %zv0 = fcmp oeq float %vv0, 0.0
  br i1 %zv0, label %vl_s, label %vr
vl_s:
  %vv0u = load i32, ptr %vp, align 4
  %kvo0n = add i32 %kvo0, 1
  %vv0un = add i32 %vv0u, 1
  %vw0n = sub i32 %vw0, 1
  store i32 %kvo0n, ptr %kvop, align 4
  store i32 %vv0un, ptr %vp, align 4
  store i32 %vw0n, ptr %vwp, align 4
  br label %vl
vr:
  %vw1 = load i32, ptr %vwp, align 4
  %vg1 = icmp sgt i32 %vw1, 1
  br i1 %vg1, label %vr_c, label %done
vr_c:
  %kvo1 = load i32, ptr %kvop, align 4
  %idxv1 = add i32 %kvo1, %vw1
  %idxv1m = sub i32 %idxv1, 1
  %idxv1_64 = sext i32 %idxv1m to i64
  %pv1 = getelementptr float, ptr %kv, i64 %idxv1_64
  %vv1 = load float, ptr %pv1, align 4
  %zv1 = fcmp oeq float %vv1, 0.0
  br i1 %zv1, label %vr_s, label %done
vr_s:
  %vw1n = sub i32 %vw1, 1
  store i32 %vw1n, ptr %vwp, align 4
  br label %vr
done:
  ret void
}

define internal void @ptex_k_set(ptr %dst, i32 %ul, i32 %vl, i32 %u, i32 %v, i32 %uw, i32 %vw, ptr %ku_s, i32 %kuo_s, ptr %kv_s, i32 %kvo_s, i32 %rot) nounwind {
entry:
  %tu = alloca [10 x float], align 4
  %tv = alloca [10 x float], align 4
  %uw_hi = icmp sgt i32 %uw, 10
  %uw_c = select i1 %uw_hi, i32 10, i32 %uw
  %vw_hi = icmp sgt i32 %vw, 10
  %vw_c = select i1 %vw_hi, i32 10, i32 %vw
  %uw64 = sext i32 %uw_c to i64
  %vw64 = sext i32 %vw_c to i64
  %uwb = shl i64 %uw64, 2
  %vwb = shl i64 %vw64, 2
  %kuo64 = sext i32 %kuo_s to i64
  %kvo64 = sext i32 %kvo_s to i64
  %sp_u = getelementptr float, ptr %ku_s, i64 %kuo64
  %sp_v = getelementptr float, ptr %kv_s, i64 %kvo64
  %u_pos = icmp sgt i32 %uw_c, 0
  br i1 %u_pos, label %cu, label %cv_chk
cu:
  call void @llvm.memcpy.p0.p0.i64(ptr %tu, ptr %sp_u, i64 %uwb, i1 false)
  br label %cv_chk
cv_chk:
  %v_pos = icmp sgt i32 %vw_c, 0
  br i1 %v_pos, label %cv, label %wr
cv:
  call void @llvm.memcpy.p0.p0.i64(ptr %tv, ptr %sp_v, i64 %vwb, i1 false)
  br label %wr
wr:
  %d0 = getelementptr %struct.PtexKernel, ptr %dst, i64 0, i32 0
  %d1 = getelementptr %struct.PtexKernel, ptr %dst, i64 0, i32 1
  %d2 = getelementptr %struct.PtexKernel, ptr %dst, i64 0, i32 2
  %d3 = getelementptr %struct.PtexKernel, ptr %dst, i64 0, i32 3
  %d4 = getelementptr %struct.PtexKernel, ptr %dst, i64 0, i32 4
  %d5 = getelementptr %struct.PtexKernel, ptr %dst, i64 0, i32 5
  %d6 = getelementptr %struct.PtexKernel, ptr %dst, i64 0, i32 6, i64 0
  %d7 = getelementptr %struct.PtexKernel, ptr %dst, i64 0, i32 7, i64 0
  %d8 = getelementptr %struct.PtexKernel, ptr %dst, i64 0, i32 8
  %d9 = getelementptr %struct.PtexKernel, ptr %dst, i64 0, i32 9
  %d10 = getelementptr %struct.PtexKernel, ptr %dst, i64 0, i32 10
  store i32 %ul, ptr %d0, align 4
  store i32 %vl, ptr %d1, align 4
  store i32 %u, ptr %d2, align 4
  store i32 %v, ptr %d3, align 4
  store i32 %uw_c, ptr %d4, align 4
  store i32 %vw_c, ptr %d5, align 4
  br i1 %u_pos, label %wu, label %wv_chk
wu:
  call void @llvm.memcpy.p0.p0.i64(ptr %d6, ptr %tu, i64 %uwb, i1 false)
  br label %wv_chk
wv_chk:
  br i1 %v_pos, label %wv, label %wmeta
wv:
  call void @llvm.memcpy.p0.p0.i64(ptr %d7, ptr %tv, i64 %vwb, i1 false)
  br label %wmeta
wmeta:
  store i32 0, ptr %d8, align 4
  store i32 0, ptr %d9, align 4
  store i32 %rot, ptr %d10, align 4
  ret void
}

define internal void @ptex_k_copy(ptr %dst, ptr %src) nounwind {
entry:
  %szp = getelementptr %struct.PtexKernel, ptr null, i64 1
  %sz = ptrtoint ptr %szp to i64
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 %sz, i1 false)
  ret void
}

define internal void @ptex_k_merge_L(ptr %k, i32 %mode) nounwind {
entry:
  %up = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 2
  %uwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 4
  %ku = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 6, i64 0
  %kuop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 8
  %u = load i32, ptr %up, align 4
  %uw = load i32, ptr %uwp, align 4
  %kuo = load i32, ptr %kuop, align 4
  %w = sub i32 0, %u
  %not_blk = icmp ne i32 %mode, 1
  %in_k = icmp slt i32 %w, %uw
  %do_add = and i1 %not_blk, %in_k
  br i1 %do_add, label %add_w, label %upd
add_w:
  %sum = call float @ptex_k_accum(ptr %ku, i32 %kuo, i32 %w)
  %di = add i32 %kuo, %w
  %di64 = sext i32 %di to i64
  %dp = getelementptr float, ptr %ku, i64 %di64
  %dv = load float, ptr %dp, align 4
  %nv = fadd float %dv, %sum
  store float %nv, ptr %dp, align 4
  br label %upd
upd:
  %kuon = add i32 %kuo, %w
  %uwn = sub i32 %uw, %w
  store i32 %kuon, ptr %kuop, align 4
  store i32 %uwn, ptr %uwp, align 4
  store i32 0, ptr %up, align 4
  ret void
}

define internal void @ptex_k_merge_R(ptr %k, i32 %mode) nounwind {
entry:
  %ulp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 0
  %up = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 2
  %uwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 4
  %ku = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 6, i64 0
  %kuop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 8
  %ul = load i32, ptr %ulp, align 4
  %resu = shl i32 1, %ul
  %u = load i32, ptr %up, align 4
  %uw = load i32, ptr %uwp, align 4
  %kuo = load i32, ptr %kuop, align 4
  %end = add i32 %u, %uw
  %w = sub i32 %end, %resu
  %kp = add i32 %kuo, %uw
  %kpw = sub i32 %kp, %w
  %not_blk = icmp ne i32 %mode, 1
  %in_k = icmp slt i32 %w, %uw
  %do_add = and i1 %not_blk, %in_k
  br i1 %do_add, label %add_w, label %upd
add_w:
  %sum = call float @ptex_k_accum(ptr %ku, i32 %kpw, i32 %w)
  %di = sub i32 %kpw, 1
  %di64 = sext i32 %di to i64
  %dp = getelementptr float, ptr %ku, i64 %di64
  %dv = load float, ptr %dp, align 4
  %nv = fadd float %dv, %sum
  store float %nv, ptr %dp, align 4
  br label %upd
upd:
  %uwn = sub i32 %uw, %w
  store i32 %uwn, ptr %uwp, align 4
  ret void
}

define internal void @ptex_k_merge_B(ptr %k, i32 %mode) nounwind {
entry:
  %vp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 3
  %vwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 5
  %kv = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 7, i64 0
  %kvop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 9
  %v = load i32, ptr %vp, align 4
  %vw = load i32, ptr %vwp, align 4
  %kvo = load i32, ptr %kvop, align 4
  %w = sub i32 0, %v
  %not_blk = icmp ne i32 %mode, 1
  %in_k = icmp slt i32 %w, %vw
  %do_add = and i1 %not_blk, %in_k
  br i1 %do_add, label %add_w, label %upd
add_w:
  %sum = call float @ptex_k_accum(ptr %kv, i32 %kvo, i32 %w)
  %di = add i32 %kvo, %w
  %di64 = sext i32 %di to i64
  %dp = getelementptr float, ptr %kv, i64 %di64
  %dv = load float, ptr %dp, align 4
  %nv = fadd float %dv, %sum
  store float %nv, ptr %dp, align 4
  br label %upd
upd:
  %kvon = add i32 %kvo, %w
  %vwn = sub i32 %vw, %w
  store i32 %kvon, ptr %kvop, align 4
  store i32 %vwn, ptr %vwp, align 4
  store i32 0, ptr %vp, align 4
  ret void
}

define internal void @ptex_k_merge_T(ptr %k, i32 %mode) nounwind {
entry:
  %vlp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 1
  %vp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 3
  %vwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 5
  %kv = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 7, i64 0
  %kvop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 9
  %vl = load i32, ptr %vlp, align 4
  %resv = shl i32 1, %vl
  %v = load i32, ptr %vp, align 4
  %vw = load i32, ptr %vwp, align 4
  %kvo = load i32, ptr %kvop, align 4
  %end = add i32 %v, %vw
  %w = sub i32 %end, %resv
  %kp = add i32 %kvo, %vw
  %kpw = sub i32 %kp, %w
  %not_blk = icmp ne i32 %mode, 1
  %in_k = icmp slt i32 %w, %vw
  %do_add = and i1 %not_blk, %in_k
  br i1 %do_add, label %add_w, label %upd
add_w:
  %sum = call float @ptex_k_accum(ptr %kv, i32 %kpw, i32 %w)
  %di = sub i32 %kpw, 1
  %di64 = sext i32 %di to i64
  %dp = getelementptr float, ptr %kv, i64 %di64
  %dv = load float, ptr %dp, align 4
  %nv = fadd float %dv, %sum
  store float %nv, ptr %dp, align 4
  br label %upd
upd:
  %vwn = sub i32 %vw, %w
  store i32 %vwn, ptr %vwp, align 4
  ret void
}

define internal void @ptex_k_split_L(ptr %k, ptr %out) nounwind {
entry:
  %ulp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 0
  %vlp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 1
  %up = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 2
  %vp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 3
  %uwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 4
  %vwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 5
  %ku = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 6, i64 0
  %kv = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 7, i64 0
  %kuop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 8
  %kvop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 9
  %ul = load i32, ptr %ulp, align 4
  %vl = load i32, ptr %vlp, align 4
  %resu = shl i32 1, %ul
  %u = load i32, ptr %up, align 4
  %v = load i32, ptr %vp, align 4
  %uw = load i32, ptr %uwp, align 4
  %vw = load i32, ptr %vwp, align 4
  %kuo = load i32, ptr %kuop, align 4
  %kvo = load i32, ptr %kvop, align 4
  %w = sub i32 0, %u
  %part = icmp slt i32 %w, %uw
  br i1 %part, label %do_part, label %do_all
do_part:
  %ou = sub i32 %resu, %w
  call void @ptex_k_set(ptr %out, i32 %ul, i32 %vl, i32 %ou, i32 %v, i32 %w, i32 %vw, ptr %ku, i32 %kuo, ptr %kv, i32 %kvo, i32 0)
  %uwn = sub i32 %uw, %w
  %kuon = add i32 %kuo, %w
  store i32 0, ptr %up, align 4
  store i32 %uwn, ptr %uwp, align 4
  store i32 %kuon, ptr %kuop, align 4
  ret void
do_all:
  call void @ptex_k_copy(ptr %out, ptr %k)
  %oup = getelementptr %struct.PtexKernel, ptr %out, i64 0, i32 2
  %ou_a = add i32 %u, %resu
  store i32 %ou_a, ptr %oup, align 4
  store i32 0, ptr %up, align 4
  store i32 0, ptr %uwp, align 4
  ret void
}

define internal void @ptex_k_split_R(ptr %k, ptr %out) nounwind {
entry:
  %ulp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 0
  %vlp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 1
  %up = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 2
  %vp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 3
  %uwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 4
  %vwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 5
  %ku = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 6, i64 0
  %kv = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 7, i64 0
  %kuop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 8
  %kvop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 9
  %ul = load i32, ptr %ulp, align 4
  %vl = load i32, ptr %vlp, align 4
  %resu = shl i32 1, %ul
  %u = load i32, ptr %up, align 4
  %v = load i32, ptr %vp, align 4
  %uw = load i32, ptr %uwp, align 4
  %vw = load i32, ptr %vwp, align 4
  %kuo = load i32, ptr %kuop, align 4
  %kvo = load i32, ptr %kvop, align 4
  %end = add i32 %u, %uw
  %w = sub i32 %end, %resu
  %part = icmp slt i32 %w, %uw
  br i1 %part, label %do_part, label %do_all
do_part:
  %t0 = add i32 %kuo, %uw
  %oko = sub i32 %t0, %w
  call void @ptex_k_set(ptr %out, i32 %ul, i32 %vl, i32 0, i32 %v, i32 %w, i32 %vw, ptr %ku, i32 %oko, ptr %kv, i32 %kvo, i32 0)
  %uwn = sub i32 %uw, %w
  store i32 %uwn, ptr %uwp, align 4
  ret void
do_all:
  call void @ptex_k_copy(ptr %out, ptr %k)
  %oup = getelementptr %struct.PtexKernel, ptr %out, i64 0, i32 2
  %ou_a = sub i32 %u, %resu
  store i32 %ou_a, ptr %oup, align 4
  store i32 0, ptr %up, align 4
  store i32 0, ptr %uwp, align 4
  ret void
}

define internal void @ptex_k_split_B(ptr %k, ptr %out) nounwind {
entry:
  %ulp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 0
  %vlp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 1
  %up = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 2
  %vp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 3
  %uwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 4
  %vwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 5
  %ku = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 6, i64 0
  %kv = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 7, i64 0
  %kuop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 8
  %kvop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 9
  %ul = load i32, ptr %ulp, align 4
  %vl = load i32, ptr %vlp, align 4
  %resv = shl i32 1, %vl
  %u = load i32, ptr %up, align 4
  %v = load i32, ptr %vp, align 4
  %uw = load i32, ptr %uwp, align 4
  %vw = load i32, ptr %vwp, align 4
  %kuo = load i32, ptr %kuop, align 4
  %kvo = load i32, ptr %kvop, align 4
  %w = sub i32 0, %v
  %part = icmp slt i32 %w, %vw
  br i1 %part, label %do_part, label %do_all
do_part:
  %ov = sub i32 %resv, %w
  call void @ptex_k_set(ptr %out, i32 %ul, i32 %vl, i32 %u, i32 %ov, i32 %uw, i32 %w, ptr %ku, i32 %kuo, ptr %kv, i32 %kvo, i32 0)
  %vwn = sub i32 %vw, %w
  %kvon = add i32 %kvo, %w
  store i32 0, ptr %vp, align 4
  store i32 %vwn, ptr %vwp, align 4
  store i32 %kvon, ptr %kvop, align 4
  ret void
do_all:
  call void @ptex_k_copy(ptr %out, ptr %k)
  %ovp = getelementptr %struct.PtexKernel, ptr %out, i64 0, i32 3
  %ov_a = add i32 %v, %resv
  store i32 %ov_a, ptr %ovp, align 4
  store i32 0, ptr %vp, align 4
  store i32 0, ptr %vwp, align 4
  ret void
}

define internal void @ptex_k_split_T(ptr %k, ptr %out) nounwind {
entry:
  %ulp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 0
  %vlp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 1
  %up = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 2
  %vp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 3
  %uwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 4
  %vwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 5
  %ku = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 6, i64 0
  %kv = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 7, i64 0
  %kuop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 8
  %kvop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 9
  %ul = load i32, ptr %ulp, align 4
  %vl = load i32, ptr %vlp, align 4
  %resv = shl i32 1, %vl
  %u = load i32, ptr %up, align 4
  %v = load i32, ptr %vp, align 4
  %uw = load i32, ptr %uwp, align 4
  %vw = load i32, ptr %vwp, align 4
  %kuo = load i32, ptr %kuop, align 4
  %kvo = load i32, ptr %kvop, align 4
  %end = add i32 %v, %vw
  %w = sub i32 %end, %resv
  %part = icmp slt i32 %w, %vw
  br i1 %part, label %do_part, label %do_all
do_part:
  %t0 = add i32 %kvo, %vw
  %oko = sub i32 %t0, %w
  call void @ptex_k_set(ptr %out, i32 %ul, i32 %vl, i32 %u, i32 0, i32 %uw, i32 %w, ptr %ku, i32 %kuo, ptr %kv, i32 %oko, i32 0)
  %vwn = sub i32 %vw, %w
  store i32 %vwn, ptr %vwp, align 4
  ret void
do_all:
  call void @ptex_k_copy(ptr %out, ptr %k)
  %ovp = getelementptr %struct.PtexKernel, ptr %out, i64 0, i32 3
  %ov_a = sub i32 %v, %resv
  store i32 %ov_a, ptr %ovp, align 4
  store i32 0, ptr %vp, align 4
  store i32 0, ptr %vwp, align 4
  ret void
}

define internal void @ptex_reverse_f32(ptr %arr, i32 %start, i32 %len) nounwind {
entry:
  %end0 = add i32 %start, %len
  %hi0 = sub i32 %end0, 1
  br label %loop
loop:
  %lo = phi i32 [ %start, %entry ], [ %lo1, %swap ]
  %hi = phi i32 [ %hi0, %entry ], [ %hi1, %swap ]
  %go = icmp slt i32 %lo, %hi
  br i1 %go, label %swap, label %done
swap:
  %lo64 = sext i32 %lo to i64
  %hi64 = sext i32 %hi to i64
  %pl = getelementptr float, ptr %arr, i64 %lo64
  %ph = getelementptr float, ptr %arr, i64 %hi64
  %vl = load float, ptr %pl, align 4
  %vh = load float, ptr %ph, align 4
  store float %vh, ptr %pl, align 4
  store float %vl, ptr %ph, align 4
  %lo1 = add i32 %lo, 1
  %hi1 = sub i32 %hi, 1
  br label %loop
done:
  ret void
}

define internal void @ptex_k_flip_u(ptr %k) nounwind {
entry:
  %ulp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 0
  %up = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 2
  %uwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 4
  %ku = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 6, i64 0
  %kuop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 8
  %ul = load i32, ptr %ulp, align 4
  %resu = shl i32 1, %ul
  %u = load i32, ptr %up, align 4
  %uw = load i32, ptr %uwp, align 4
  %kuo = load i32, ptr %kuop, align 4
  %t0 = sub i32 %resu, %u
  %un = sub i32 %t0, %uw
  store i32 %un, ptr %up, align 4
  call void @ptex_reverse_f32(ptr %ku, i32 %kuo, i32 %uw)
  ret void
}

define internal void @ptex_k_flip_v(ptr %k) nounwind {
entry:
  %vlp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 1
  %vp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 3
  %vwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 5
  %kv = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 7, i64 0
  %kvop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 9
  %vl = load i32, ptr %vlp, align 4
  %resv = shl i32 1, %vl
  %v = load i32, ptr %vp, align 4
  %vw = load i32, ptr %vwp, align 4
  %kvo = load i32, ptr %kvop, align 4
  %t0 = sub i32 %resv, %v
  %vn = sub i32 %t0, %vw
  store i32 %vn, ptr %vp, align 4
  call void @ptex_reverse_f32(ptr %kv, i32 %kvo, i32 %vw)
  ret void
}

define internal void @ptex_k_swap_uv(ptr %k) nounwind {
entry:
  %tmp = alloca [10 x float], align 4
  %p0 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 0
  %p1 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 1
  %p2 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 2
  %p3 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 3
  %p4 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 4
  %p5 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 5
  %p6 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 6, i64 0
  %p7 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 7, i64 0
  %p8 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 8
  %p9 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 9
  %v0 = load i32, ptr %p0, align 4
  %v1 = load i32, ptr %p1, align 4
  %v2 = load i32, ptr %p2, align 4
  %v3 = load i32, ptr %p3, align 4
  %v4 = load i32, ptr %p4, align 4
  %v5 = load i32, ptr %p5, align 4
  %v8 = load i32, ptr %p8, align 4
  %v9 = load i32, ptr %p9, align 4
  store i32 %v1, ptr %p0, align 4
  store i32 %v0, ptr %p1, align 4
  store i32 %v3, ptr %p2, align 4
  store i32 %v2, ptr %p3, align 4
  store i32 %v5, ptr %p4, align 4
  store i32 %v4, ptr %p5, align 4
  store i32 %v9, ptr %p8, align 4
  store i32 %v8, ptr %p9, align 4
  call void @llvm.memcpy.p0.p0.i64(ptr %tmp, ptr %p6, i64 40, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %p6, ptr %p7, i64 40, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %p7, ptr %tmp, i64 40, i1 false)
  ret void
}

define internal void @ptex_k_rotate(ptr %k, i32 %rot_in) nounwind {
entry:
  %r = and i32 %rot_in, 3
  switch i32 %r, label %done [
    i32 1, label %r1
    i32 2, label %r2
    i32 3, label %r3
  ]
r1:
  call void @ptex_k_flip_u(ptr %k)
  call void @ptex_k_swap_uv(ptr %k)
  br label %upd
r2:
  call void @ptex_k_flip_u(ptr %k)
  call void @ptex_k_flip_v(ptr %k)
  br label %upd
r3:
  call void @ptex_k_flip_v(ptr %k)
  call void @ptex_k_swap_uv(ptr %k)
  br label %upd
upd:
  %rp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 10
  %or = load i32, ptr %rp, align 4
  %nr0 = add i32 %or, %rot_in
  %nr = and i32 %nr0, 3
  store i32 %nr, ptr %rp, align 4
  br label %done
done:
  ret void
}

define internal void @ptex_k_upres_u(ptr %k) nounwind {
entry:
  %ulp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 0
  %up = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 2
  %uwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 4
  %ku = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 6, i64 0
  %kuop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 8
  %uw = load i32, ptr %uwp, align 4
  %u = load i32, ptr %up, align 4
  %ul = load i32, ptr %ulp, align 4
  %kuo = load i32, ptr %kuop, align 4
  %uw_ok = icmp sle i32 %uw, 5
  br i1 %uw_ok, label %go, label %done
go:
  %src0 = add i32 %kuo, %uw
  %src1 = sub i32 %src0, 1
  %uw2 = shl i32 %uw, 1
  %dst0 = add i32 %kuo, %uw2
  %dst1 = sub i32 %dst0, 2
  br label %loop
loop:
  %rem = phi i32 [ %uw, %go ], [ %rem1, %body ]
  %sp = phi i32 [ %src1, %go ], [ %sp1, %body ]
  %dp = phi i32 [ %dst1, %go ], [ %dp1, %body ]
  %more = icmp sgt i32 %rem, 0
  br i1 %more, label %body, label %upd
body:
  %sp64 = sext i32 %sp to i64
  %dp64 = sext i32 %dp to i64
  %dp1_64 = add i64 %dp64, 1
  %sp_p = getelementptr float, ptr %ku, i64 %sp64
  %sv = load float, ptr %sp_p, align 4
  %hv = fmul float %sv, 0.5
  %dp_p = getelementptr float, ptr %ku, i64 %dp64
  %dp1_p = getelementptr float, ptr %ku, i64 %dp1_64
  store float %hv, ptr %dp_p, align 4
  store float %hv, ptr %dp1_p, align 4
  %rem1 = sub i32 %rem, 1
  %sp1 = sub i32 %sp, 1
  %dp1 = sub i32 %dp, 2
  br label %loop
upd:
  %un = shl i32 %u, 1
  %uln = add i32 %ul, 1
  store i32 %uw2, ptr %uwp, align 4
  store i32 %un, ptr %up, align 4
  store i32 %uln, ptr %ulp, align 4
  br label %done
done:
  ret void
}

define internal void @ptex_k_upres_v(ptr %k) nounwind {
entry:
  %vlp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 1
  %vp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 3
  %vwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 5
  %kv = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 7, i64 0
  %kvop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 9
  %vw = load i32, ptr %vwp, align 4
  %v = load i32, ptr %vp, align 4
  %vl = load i32, ptr %vlp, align 4
  %kvo = load i32, ptr %kvop, align 4
  %vw_ok = icmp sle i32 %vw, 5
  br i1 %vw_ok, label %go, label %done
go:
  %src0 = add i32 %kvo, %vw
  %src1 = sub i32 %src0, 1
  %vw2 = shl i32 %vw, 1
  %dst0 = add i32 %kvo, %vw2
  %dst1 = sub i32 %dst0, 2
  br label %loop
loop:
  %rem = phi i32 [ %vw, %go ], [ %rem1, %body ]
  %sp = phi i32 [ %src1, %go ], [ %sp1, %body ]
  %dp = phi i32 [ %dst1, %go ], [ %dp1, %body ]
  %more = icmp sgt i32 %rem, 0
  br i1 %more, label %body, label %upd
body:
  %sp64 = sext i32 %sp to i64
  %dp64 = sext i32 %dp to i64
  %dp1_64 = add i64 %dp64, 1
  %sp_p = getelementptr float, ptr %kv, i64 %sp64
  %sv = load float, ptr %sp_p, align 4
  %hv = fmul float %sv, 0.5
  %dp_p = getelementptr float, ptr %kv, i64 %dp64
  %dp1_p = getelementptr float, ptr %kv, i64 %dp1_64
  store float %hv, ptr %dp_p, align 4
  store float %hv, ptr %dp1_p, align 4
  %rem1 = sub i32 %rem, 1
  %sp1 = sub i32 %sp, 1
  %dp1 = sub i32 %dp, 2
  br label %loop
upd:
  %vn = shl i32 %v, 1
  %vln = add i32 %vl, 1
  store i32 %vw2, ptr %vwp, align 4
  store i32 %vn, ptr %vp, align 4
  store i32 %vln, ptr %vlp, align 4
  br label %done
done:
  ret void
}

define internal void @ptex_k_downres_u(ptr %k) nounwind {
entry:
  %ulp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 0
  %up = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 2
  %uwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 4
  %ku = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 6, i64 0
  %kuop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 8
  %ul = load i32, ptr %ulp, align 4
  %u = load i32, ptr %up, align 4
  %uw0 = load i32, ptr %uwp, align 4
  %kuo = load i32, ptr %kuop, align 4
  %u_odd = and i32 %u, 1
  %is_odd = icmp ne i32 %u_odd, 0
  %sd0 = zext i1 %is_odd to i32
  %src0 = add i32 %kuo, %sd0
  %dst0 = add i32 %kuo, %sd0
  %uw = sub i32 %uw0, %sd0
  %pairs = sdiv i32 %uw, 2
  br label %loop
loop:
  %rem = phi i32 [ %pairs, %entry ], [ %rem1, %body ]
  %sp = phi i32 [ %src0, %entry ], [ %sp1, %body ]
  %dp = phi i32 [ %dst0, %entry ], [ %dp1, %body ]
  %more = icmp sgt i32 %rem, 0
  br i1 %more, label %body, label %tail
body:
  %sp64 = sext i32 %sp to i64
  %sp1_64 = add i64 %sp64, 1
  %dp64 = sext i32 %dp to i64
  %a_p = getelementptr float, ptr %ku, i64 %sp64
  %b_p = getelementptr float, ptr %ku, i64 %sp1_64
  %d_p = getelementptr float, ptr %ku, i64 %dp64
  %a = load float, ptr %a_p, align 4
  %b = load float, ptr %b_p, align 4
  %ab = fadd float %a, %b
  store float %ab, ptr %d_p, align 4
  %rem1 = sub i32 %rem, 1
  %sp1 = add i32 %sp, 2
  %dp1 = add i32 %dp, 1
  br label %loop
tail:
  %t_odd = and i32 %uw, 1
  %has_t = icmp ne i32 %t_odd, 0
  br i1 %has_t, label %cp_t, label %upd
cp_t:
  %tsp64 = sext i32 %sp to i64
  %tdp64 = sext i32 %dp to i64
  %tp_s = getelementptr float, ptr %ku, i64 %tsp64
  %tp_d = getelementptr float, ptr %ku, i64 %tdp64
  %tv = load float, ptr %tp_s, align 4
  store float %tv, ptr %tp_d, align 4
  %dp_t = add i32 %dp, 1
  br label %upd
upd:
  %dp_f = phi i32 [ %dp, %tail ], [ %dp_t, %cp_t ]
  %un = sdiv i32 %u, 2
  %uwn = sub i32 %dp_f, %kuo
  %uln = sub i32 %ul, 1
  store i32 %un, ptr %up, align 4
  store i32 %uwn, ptr %uwp, align 4
  store i32 %uln, ptr %ulp, align 4
  ret void
}

define internal void @ptex_k_downres_v(ptr %k) nounwind {
entry:
  %vlp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 1
  %vp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 3
  %vwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 5
  %kv = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 7, i64 0
  %kvop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 9
  %vl = load i32, ptr %vlp, align 4
  %v = load i32, ptr %vp, align 4
  %vw0 = load i32, ptr %vwp, align 4
  %kvo = load i32, ptr %kvop, align 4
  %v_odd = and i32 %v, 1
  %is_odd = icmp ne i32 %v_odd, 0
  %sd0 = zext i1 %is_odd to i32
  %src0 = add i32 %kvo, %sd0
  %dst0 = add i32 %kvo, %sd0
  %vw = sub i32 %vw0, %sd0
  %pairs = sdiv i32 %vw, 2
  br label %loop
loop:
  %rem = phi i32 [ %pairs, %entry ], [ %rem1, %body ]
  %sp = phi i32 [ %src0, %entry ], [ %sp1, %body ]
  %dp = phi i32 [ %dst0, %entry ], [ %dp1, %body ]
  %more = icmp sgt i32 %rem, 0
  br i1 %more, label %body, label %tail
body:
  %sp64 = sext i32 %sp to i64
  %sp1_64 = add i64 %sp64, 1
  %dp64 = sext i32 %dp to i64
  %a_p = getelementptr float, ptr %kv, i64 %sp64
  %b_p = getelementptr float, ptr %kv, i64 %sp1_64
  %d_p = getelementptr float, ptr %kv, i64 %dp64
  %a = load float, ptr %a_p, align 4
  %b = load float, ptr %b_p, align 4
  %ab = fadd float %a, %b
  store float %ab, ptr %d_p, align 4
  %rem1 = sub i32 %rem, 1
  %sp1 = add i32 %sp, 2
  %dp1 = add i32 %dp, 1
  br label %loop
tail:
  %t_odd = and i32 %vw, 1
  %has_t = icmp ne i32 %t_odd, 0
  br i1 %has_t, label %cp_t, label %upd
cp_t:
  %tsp64 = sext i32 %sp to i64
  %tdp64 = sext i32 %dp to i64
  %tp_s = getelementptr float, ptr %kv, i64 %tsp64
  %tp_d = getelementptr float, ptr %kv, i64 %tdp64
  %tv = load float, ptr %tp_s, align 4
  store float %tv, ptr %tp_d, align 4
  %dp_t = add i32 %dp, 1
  br label %upd
upd:
  %dp_f = phi i32 [ %dp, %tail ], [ %dp_t, %cp_t ]
  %vn = sdiv i32 %v, 2
  %vwn = sub i32 %dp_f, %kvo
  %vln = sub i32 %vl, 1
  store i32 %vn, ptr %vp, align 4
  store i32 %vwn, ptr %vwp, align 4
  store i32 %vln, ptr %vlp, align 4
  ret void
}

define internal i1 @ptex_k_adjust_main_to_sub(ptr %k, i32 %eid) nounwind {
entry:
  %ulp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 0
  %vlp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 1
  %up = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 2
  %vp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 3
  %ul0 = load i32, ptr %ulp, align 4
  %need_u = icmp eq i32 %ul0, 0
  br i1 %need_u, label %up_u, label %chk_v
up_u:
  call void @ptex_k_upres_u(ptr %k)
  br label %chk_v
chk_v:
  %vl0 = load i32, ptr %vlp, align 4
  %need_v = icmp eq i32 %vl0, 0
  br i1 %need_v, label %up_v, label %dec
up_v:
  call void @ptex_k_upres_v(ptr %k)
  br label %dec
dec:
  %ul1 = load i32, ptr %ulp, align 4
  %vl1 = load i32, ptr %vlp, align 4
  %ul2 = sub i32 %ul1, 1
  %vl2 = sub i32 %vl1, 1
  store i32 %ul2, ptr %ulp, align 4
  store i32 %vl2, ptr %vlp, align 4
  %resu = shl i32 1, %ul2
  %resv = shl i32 1, %vl2
  %u = load i32, ptr %up, align 4
  %v = load i32, ptr %vp, align 4
  %e = and i32 %eid, 3
  switch i32 %e, label %e_left [
    i32 0, label %e_bot
    i32 1, label %e_right
    i32 2, label %e_top
  ]
e_bot:
  %pb = icmp slt i32 %u, %resu
  %vb = sub i32 %v, %resv
  %ub0 = sub i32 %u, %resu
  %ub = select i1 %pb, i32 %u, i32 %ub0
  store i32 %ub, ptr %up, align 4
  store i32 %vb, ptr %vp, align 4
  ret i1 %pb
e_right:
  %pr = icmp slt i32 %v, %resv
  %vr0 = sub i32 %v, %resv
  %vr = select i1 %pr, i32 %v, i32 %vr0
  store i32 %vr, ptr %vp, align 4
  ret i1 %pr
e_top:
  %pt = icmp sge i32 %u, %resu
  %ut0 = sub i32 %u, %resu
  %ut = select i1 %pt, i32 %ut0, i32 %u
  store i32 %ut, ptr %up, align 4
  ret i1 %pt
e_left:
  %pl = icmp sge i32 %v, %resv
  %ul_l = sub i32 %u, %resu
  %vl0_l = sub i32 %v, %resv
  %vl_l = select i1 %pl, i32 %vl0_l, i32 %v
  store i32 %ul_l, ptr %up, align 4
  store i32 %vl_l, ptr %vp, align 4
  ret i1 %pl
}

define internal void @ptex_k_adjust_sub_to_main(ptr %k, i32 %eid) nounwind {
entry:
  %ulp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 0
  %vlp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 1
  %up = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 2
  %vp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 3
  %ul = load i32, ptr %ulp, align 4
  %vl = load i32, ptr %vlp, align 4
  %resu = shl i32 1, %ul
  %resv = shl i32 1, %vl
  %u = load i32, ptr %up, align 4
  %v = load i32, ptr %vp, align 4
  %e = and i32 %eid, 3
  switch i32 %e, label %e_left [
    i32 0, label %e_bot
    i32 1, label %inc
    i32 2, label %e_top
  ]
e_bot:
  %vb = add i32 %v, %resv
  store i32 %vb, ptr %vp, align 4
  br label %inc
e_top:
  %ut = add i32 %u, %resu
  store i32 %ut, ptr %up, align 4
  br label %inc
e_left:
  %ul_l = add i32 %u, %resu
  %vl_l = add i32 %v, %resv
  store i32 %ul_l, ptr %up, align 4
  store i32 %vl_l, ptr %vp, align 4
  br label %inc
inc:
  %ul1 = add i32 %ul, 1
  %vl1 = add i32 %vl, 1
  store i32 %ul1, ptr %ulp, align 4
  store i32 %vl1, ptr %vlp, align 4
  ret void
}

define internal float @ptex_k_make_sym(ptr %k, float %init_w) nounwind {
entry:
  %ulp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 0
  %vlp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 1
  %uwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 4
  %vwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 5
  %ku = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 6, i64 0
  %kv = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 7, i64 0
  %kuop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 8
  %kvop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 9
  br label %du_chk
du_chk:
  %ul = load i32, ptr %ulp, align 4
  %vl = load i32, ptr %vlp, align 4
  %ug = icmp sgt i32 %ul, %vl
  br i1 %ug, label %du_do, label %dv_chk
du_do:
  call void @ptex_k_downres_u(ptr %k)
  br label %du_chk
dv_chk:
  %ul2 = load i32, ptr %ulp, align 4
  %vl2 = load i32, ptr %vlp, align 4
  %vg = icmp sgt i32 %vl2, %ul2
  br i1 %vg, label %dv_do, label %comb_init
dv_do:
  call void @ptex_k_downres_v(ptr %k)
  br label %dv_chk
comb_init:
  %uw0 = load i32, ptr %uwp, align 4
  %vw0 = load i32, ptr %vwp, align 4
  %u_lt_v = icmp slt i32 %uw0, %vw0
  %w = select i1 %u_lt_v, i32 %uw0, i32 %vw0
  store i32 %w, ptr %uwp, align 4
  store i32 %w, ptr %vwp, align 4
  %kuo = load i32, ptr %kuop, align 4
  %kvo = load i32, ptr %kvop, align 4
  br label %comb_loop
comb_loop:
  %i = phi i32 [ 0, %comb_init ], [ %i1, %comb_body ]
  %nw0 = phi float [ 0.0, %comb_init ], [ %nw1, %comb_body ]
  %more = icmp slt i32 %i, %w
  br i1 %more, label %comb_body, label %scale_calc
comb_body:
  %iu = add i32 %kuo, %i
  %iv = add i32 %kvo, %i
  %iu64 = sext i32 %iu to i64
  %iv64 = sext i32 %iv to i64
  %up_p = getelementptr float, ptr %ku, i64 %iu64
  %vp_p = getelementptr float, ptr %kv, i64 %iv64
  %uv = load float, ptr %up_p, align 4
  %vv = load float, ptr %vp_p, align 4
  %sm = fadd float %uv, %vv
  store float %sm, ptr %up_p, align 4
  store float %sm, ptr %vp_p, align 4
  %nw1 = fadd float %nw0, %sm
  %i1 = add i32 %i, 1
  br label %comb_loop
scale_calc:
  %nw = fmul float %nw0, %nw0
  %nw_z = fcmp oeq float %nw, 0.0
  %sc_raw = fdiv float %init_w, %nw
  %sc = select i1 %nw_z, float 1.0, float %sc_raw
  %ge1 = fcmp oge float %sc, 1.0
  br i1 %ge1, label %ret_nw, label %chk_neg
chk_neg:
  %ltm1 = fcmp olt float %sc, -1.0
  %sc_use = select i1 %ltm1, float -1.0, float %sc
  %nw_neg = fneg float %nw
  %ret_wf = select i1 %ltm1, float %nw_neg, float %init_w
  br label %sc_loop
sc_loop:
  %j = phi i32 [ 0, %chk_neg ], [ %j1, %sc_body ]
  %jmore = icmp slt i32 %j, %w
  br i1 %jmore, label %sc_body, label %ret_wf_b
sc_body:
  %ju = add i32 %kuo, %j
  %ju64 = sext i32 %ju to i64
  %jp = getelementptr float, ptr %ku, i64 %ju64
  %jv = load float, ptr %jp, align 4
  %jvn = fmul float %jv, %sc_use
  store float %jvn, ptr %jp, align 4
  %j1 = add i32 %j, 1
  br label %sc_loop
ret_wf_b:
  ret float %ret_wf
ret_nw:
  ret float %nw
}

define internal i32 @ptex_fi_adjface(ptr %fi, i32 %eid) nounwind memory(read) {
entry:
  %e = and i32 %eid, 3
  %off = add i32 1, %e
  %p = getelementptr i32, ptr %fi, i32 %off
  %v = load i32, ptr %p, align 4
  ret i32 %v
}

define internal i32 @ptex_fi_adjedge(ptr %fi, i32 %eid) nounwind memory(read) {
entry:
  %ae_p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi, i64 0, i32 2
  %ae8 = load i8, ptr %ae_p, align 1
  %ae = zext i8 %ae8 to i32
  %e = and i32 %eid, 3
  %sh = shl i32 %e, 1
  %r = lshr i32 %ae, %sh
  %m = and i32 %r, 3
  ret i32 %m
}

; Apply separable kernel to face %faceid at resolution <= f.res
define internal void @ptex_k_apply(ptr %ctx, ptr %k, i32 %faceid, ptr %fi) nounwind {
entry:
  %const_fd = alloca %struct.LmlPtexFaceData, align 8
  %row_acc = alloca [64 x float], align 4
  %tan_res = alloca [64 x float], align 4
  %uwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 4
  %vwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 5
  %uw0 = load i32, ptr %uwp, align 4
  %vw0 = load i32, ptr %vwp, align 4
  %empty_u = icmp sle i32 %uw0, 0
  %empty_v = icmp sle i32 %vw0, 0
  %empty = or i1 %empty_u, %empty_v
  br i1 %empty, label %done, label %chk_res
chk_res:
  %ulp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 0
  %vlp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 1
  %ful_p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi, i64 0, i32 0
  %fvl_p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi, i64 0, i32 1
  %ful8 = load i8, ptr %ful_p, align 1
  %fvl8 = load i8, ptr %fvl_p, align 1
  %ful = zext i8 %ful8 to i32
  %fvl = zext i8 %fvl8 to i32
  br label %du_loop
du_loop:
  %kul = load i32, ptr %ulp, align 4
  %du_gt = icmp sgt i32 %kul, %ful
  br i1 %du_gt, label %du_do, label %dv_loop
du_do:
  call void @ptex_k_downres_u(ptr %k)
  br label %du_loop
dv_loop:
  %kvl = load i32, ptr %vlp, align 4
  %dv_gt = icmp sgt i32 %kvl, %fvl
  br i1 %dv_gt, label %dv_do, label %load_data
dv_do:
  call void @ptex_k_downres_v(ptr %k)
  br label %dv_loop
load_data:
  %c_ptx_p = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 0
  %c_res_p = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 1
  %c_fco_p = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 3
  %c_nc_p = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 4
  %c_dt_p = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 6
  %c_efm_p = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 9
  %c_px_p = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 10
  %ptex = load ptr, ptr %c_ptx_p, align 8
  %res_main = load ptr, ptr %c_res_p, align 8
  %fco = load i32, ptr %c_fco_p, align 4
  %nchan = load i32, ptr %c_nc_p, align 4
  %dt = load i32, ptr %c_dt_p, align 4
  %efm = load i32, ptr %c_efm_p, align 4
  %pxsz = load i32, ptr %c_px_p, align 4
  %fd = call ptr @ptex_get_data_res(ptr %ptex, i32 %faceid, i32 %kul, i32 %kvl, ptr %const_fd)
  %fd_ok = icmp ne ptr %fd, null
  br i1 %fd_ok, label %got_fd, label %done
got_fd:
  %fd_d_p = getelementptr %struct.LmlPtexFaceData, ptr %fd, i64 0, i32 0
  %fd_c_p = getelementptr %struct.LmlPtexFaceData, ptr %fd, i64 0, i32 4
  %data = load ptr, ptr %fd_d_p, align 8
  %isc = load i8, ptr %fd_c_p, align 1
  %is_cb = icmp ne i8 %isc, 0
  %fco64 = sext i32 %fco to i64
  %data_c = getelementptr i8, ptr %data, i64 %fco64
  %nc64 = sext i32 %nchan to i64
  br i1 %is_cb, label %apply_const, label %apply_grid
apply_const:
  %kw = call float @ptex_k_weight(ptr %k)
  br label %ac_loop
ac_loop:
  %ac_i = phi i64 [ 0, %apply_const ], [ %ac_i1, %ac_loop ]
  %ac_v = call float @ptex_load_chan(ptr %data_c, i32 %dt, i64 %ac_i)
  %ac_rp = getelementptr float, ptr %res_main, i64 %ac_i
  %ac_old = load float, ptr %ac_rp, align 4
  %ac_new = call float @llvm.fmuladd.f32(float %ac_v, float %kw, float %ac_old)
  store float %ac_new, ptr %ac_rp, align 4
  %ac_i1 = add i64 %ac_i, 1
  %ac_m = icmp slt i64 %ac_i1, %nc64
  br i1 %ac_m, label %ac_loop, label %done
apply_grid:
  %rot_p = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 10
  %rot = load i32, ptr %rot_p, align 4
  %tv0 = icmp eq i32 %efm, 1
  %tv1 = icmp sge i32 %nchan, 2
  %tv2 = icmp sgt i32 %rot, 0
  %tv01 = and i1 %tv0, %tv1
  %tanvec = and i1 %tv01, %tv2
  br i1 %tanvec, label %tv_zero, label %grid_go
tv_zero:
  call void @llvm.memset.p0.i8.i64(ptr %tan_res, i8 0, i64 256, i1 false)
  br label %grid_go
grid_go:
  %dst = phi ptr [ %res_main, %apply_grid ], [ %tan_res, %tv_zero ]
  %up = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 2
  %vp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 3
  %ku_a = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 6, i64 0
  %kv_a = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 7, i64 0
  %kuop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 8
  %kvop = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 9
  %ku_v = load i32, ptr %up, align 4
  %kv_v = load i32, ptr %vp, align 4
  %kuw = load i32, ptr %uwp, align 4
  %kvw = load i32, ptr %vwp, align 4
  %kuo = load i32, ptr %kuop, align 4
  %kvo = load i32, ptr %kvop, align 4
  %resu = shl i32 1, %kul
  %resv = shl i32 1, %kvl
  %resu64 = sext i32 %resu to i64
  %px64 = sext i32 %pxsz to i64
  %row_b = mul i64 %resu64, %px64
  br label %vy_loop
vy_loop:
  %dy = phi i32 [ 0, %grid_go ], [ %dy1, %vy_next ]
  %vy_d = icmp sge i32 %dy, %kvw
  br i1 %vy_d, label %grid_done, label %vy_chk
vy_chk:
  %yv = add i32 %kv_v, %dy
  %yv_ok0 = icmp sge i32 %yv, 0
  %yv_ok1 = icmp slt i32 %yv, %resv
  %yv_ok = and i1 %yv_ok0, %yv_ok1
  br i1 %yv_ok, label %vy_init, label %vy_next
vy_init:
  %ra0 = getelementptr [64 x float], ptr %row_acc, i64 0, i64 0
  call void @llvm.memset.p0.i8.i64(ptr %ra0, i8 0, i64 256, i1 false)
  %yv64 = sext i32 %yv to i64
  %r_off = mul i64 %yv64, %row_b
  br label %vx_loop
vx_loop:
  %dx = phi i32 [ 0, %vy_init ], [ %dx1, %vx_next ]
  %vx_d = icmp sge i32 %dx, %kuw
  br i1 %vx_d, label %vy_accum, label %vx_chk
vx_chk:
  %xv = add i32 %ku_v, %dx
  %xv_ok0 = icmp sge i32 %xv, 0
  %xv_ok1 = icmp slt i32 %xv, %resu
  %xv_ok = and i1 %xv_ok0, %xv_ok1
  br i1 %xv_ok, label %vx_px, label %vx_next
vx_px:
  %kui = add i32 %kuo, %dx
  %kui64 = sext i32 %kui to i64
  %wup = getelementptr float, ptr %ku_a, i64 %kui64
  %wu = load float, ptr %wup, align 4
  %xv64 = sext i32 %xv to i64
  %x_off = mul i64 %xv64, %px64
  %poff = add i64 %r_off, %x_off
  %px_p = getelementptr i8, ptr %data_c, i64 %poff
  br label %vc_loop
vc_loop:
  %ci = phi i64 [ 0, %vx_px ], [ %ci1, %vc_loop ]
  %cv = call float @ptex_load_chan(ptr %px_p, i32 %dt, i64 %ci)
  %rp = getelementptr [64 x float], ptr %row_acc, i64 0, i64 %ci
  %ro = load float, ptr %rp, align 4
  %rn = call float @llvm.fmuladd.f32(float %cv, float %wu, float %ro)
  store float %rn, ptr %rp, align 4
  %ci1 = add i64 %ci, 1
  %cm = icmp slt i64 %ci1, %nc64
  br i1 %cm, label %vc_loop, label %vx_next
vx_next:
  %dx1 = add i32 %dx, 1
  br label %vx_loop
vy_accum:
  %kvi = add i32 %kvo, %dy
  %kvi64 = sext i32 %kvi to i64
  %wvp = getelementptr float, ptr %kv_a, i64 %kvi64
  %wv = load float, ptr %wvp, align 4
  br label %va_loop
va_loop:
  %ai = phi i64 [ 0, %vy_accum ], [ %ai1, %va_loop ]
  %arp = getelementptr [64 x float], ptr %row_acc, i64 0, i64 %ai
  %av = load float, ptr %arp, align 4
  %dp = getelementptr float, ptr %dst, i64 %ai
  %do = load float, ptr %dp, align 4
  %dn = call float @llvm.fmuladd.f32(float %av, float %wv, float %do)
  store float %dn, ptr %dp, align 4
  %ai1 = add i64 %ai, 1
  %am = icmp slt i64 %ai1, %nc64
  br i1 %am, label %va_loop, label %vy_next
vy_next:
  %dy1 = add i32 %dy, 1
  br label %vy_loop
grid_done:
  br i1 %tanvec, label %tv_apply, label %done
tv_apply:
  %t0_p = getelementptr [64 x float], ptr %tan_res, i64 0, i64 0
  %t1_p = getelementptr [64 x float], ptr %tan_res, i64 0, i64 1
  %tv_x = load float, ptr %t0_p, align 4
  %tv_y = load float, ptr %t1_p, align 4
  %rm0_p = getelementptr float, ptr %res_main, i64 0
  %rm1_p = getelementptr float, ptr %res_main, i64 1
  %rm0 = load float, ptr %rm0_p, align 4
  %rm1 = load float, ptr %rm1_p, align 4
  switch i32 %rot, label %tv_rest [
    i32 1, label %tv_r1
    i32 2, label %tv_r2
    i32 3, label %tv_r3
  ]
tv_r1:
  %n10 = fsub float %rm0, %tv_y
  %n11 = fadd float %rm1, %tv_x
  store float %n10, ptr %rm0_p, align 4
  store float %n11, ptr %rm1_p, align 4
  br label %tv_rest
tv_r2:
  %n20 = fsub float %rm0, %tv_x
  %n21 = fsub float %rm1, %tv_y
  store float %n20, ptr %rm0_p, align 4
  store float %n21, ptr %rm1_p, align 4
  br label %tv_rest
tv_r3:
  %n30 = fadd float %rm0, %tv_y
  %n31 = fsub float %rm1, %tv_x
  store float %n30, ptr %rm0_p, align 4
  store float %n31, ptr %rm1_p, align 4
  br label %tv_rest
tv_rest:
  %has_r2 = icmp sgt i32 %nchan, 2
  br i1 %has_r2, label %tv_rloop, label %done
tv_rloop:
  %ri = phi i64 [ 2, %tv_rest ], [ %ri1, %tv_rloop ]
  %rsp = getelementptr [64 x float], ptr %tan_res, i64 0, i64 %ri
  %rdp = getelementptr float, ptr %res_main, i64 %ri
  %rsv = load float, ptr %rsp, align 4
  %rdv = load float, ptr %rdp, align 4
  %rnv = fadd float %rdv, %rsv
  store float %rnv, ptr %rdp, align 4
  %ri1 = add i64 %ri, 1
  %rm = icmp slt i64 %ri1, %nc64
  br i1 %rm, label %tv_rloop, label %done
done:
  ret void
}

define internal void @ptex_k_apply_to_corner_face(ptr %ctx, ptr %k, ptr %f, i32 %eid, i32 %cfid, ptr %cf, i32 %ceid, i32 %depth) nounwind {
entry:
  %ff_p = getelementptr %struct.LmlPtexFaceInfo, ptr %f, i64 0, i32 3
  %cff_p = getelementptr %struct.LmlPtexFaceInfo, ptr %cf, i64 0, i32 3
  %ff = load i8, ptr %ff_p, align 1
  %cff = load i8, ptr %cff_p, align 1
  %fsub = and i8 %ff, 8
  %csub = and i8 %cff, 8
  %diff = icmp ne i8 %fsub, %csub
  br i1 %diff, label %adj, label %rot
adj:
  %ep3 = add i32 %eid, 3
  %c_is_sub = icmp ne i8 %csub, 0
  br i1 %c_is_sub, label %m2s, label %s2m
m2s:
  %ign = call i1 @ptex_k_adjust_main_to_sub(ptr %k, i32 %ep3)
  br label %rot
s2m:
  call void @ptex_k_adjust_sub_to_main(ptr %k, i32 %ep3)
  br label %rot
rot:
  %d0 = sub i32 %eid, %ceid
  %r = add i32 %d0, 2
  call void @ptex_k_rotate(ptr %k, i32 %r)
  %go_sub = icmp ne i8 %csub, 0
  br i1 %go_sub, label %do_split, label %do_app
do_split:
  call void @ptex_k_split_and_apply(ptr %ctx, ptr %k, i32 %cfid, ptr %cf, i32 %depth)
  ret void
do_app:
  call void @ptex_k_apply(ptr %ctx, ptr %k, i32 %cfid, ptr %cf)
  ret void
}

define internal void @ptex_k_apply_to_corner(ptr %ctx, ptr %k, i32 %faceid, ptr %f, i32 %eid, i32 %depth) nounwind {
entry:
  %cfid_a = alloca [10 x i32], align 4
  %ceid_a = alloca [10 x i32], align 4
  %cface_a = alloca [10 x ptr], align 8
  %kc = alloca %struct.PtexKernel, align 4
  %ptx_p = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 0
  %wp_p = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 2
  %ptex = load ptr, ptr %ptx_p, align 8
  %wp = load ptr, ptr %wp_p, align 8
  %p_nf = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 7
  %p_fi = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 12
  %nf = load i32, ptr %p_nf, align 4
  %fi_arr = load ptr, ptr %p_fi, align 8
  %ff_p = getelementptr %struct.LmlPtexFaceInfo, ptr %f, i64 0, i32 3
  %ff0 = load i8, ptr %ff_p, align 1
  %psub0 = and i8 %ff0, 8
  %psub0_b = icmp ne i8 %psub0, 0
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i1, %next ]
  %afid_c = phi i32 [ %faceid, %entry ], [ %nafid, %next ]
  %aeid_c = phi i32 [ %eid, %entry ], [ %naeid, %next ]
  %af_c = phi ptr [ %f, %entry ], [ %naf, %next ]
  %prev_sub = phi i1 [ %psub0_b, %entry ], [ %cur_sub, %next ]
  %lim = icmp slt i32 %i, 10
  br i1 %lim, label %step, label %after_loop
step:
  %nafid = call i32 @ptex_fi_adjface(ptr %af_c, i32 %aeid_c)
  %ae_raw = call i32 @ptex_fi_adjedge(ptr %af_c, i32 %aeid_c)
  %ae_p1 = add i32 %ae_raw, 1
  %naeid = and i32 %ae_p1, 3
  %neg = icmp slt i32 %nafid, 0
  %oob = icmp sge i32 %nafid, %nf
  %sf = icmp eq i32 %nafid, %faceid
  %se = icmp eq i32 %naeid, %eid
  %back = and i1 %sf, %se
  %s0 = or i1 %neg, %oob
  %stop = or i1 %s0, %back
  br i1 %stop, label %hit_end, label %rec
hit_end:
  %nc_end = sub i32 %i, 2
  br label %after_loop
rec:
  %nafid64 = sext i32 %nafid to i64
  %naf = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %nafid64
  %i64 = sext i32 %i to i64
  %p_cfi = getelementptr [10 x i32], ptr %cfid_a, i64 0, i64 %i64
  %p_cei = getelementptr [10 x i32], ptr %ceid_a, i64 0, i64 %i64
  %p_cfp = getelementptr [10 x ptr], ptr %cface_a, i64 0, i64 %i64
  store i32 %nafid, ptr %p_cfi, align 4
  store i32 %naeid, ptr %p_cei, align 4
  store ptr %naf, ptr %p_cfp, align 8
  %nfl_p = getelementptr %struct.LmlPtexFaceInfo, ptr %naf, i64 0, i32 3
  %nfl = load i8, ptr %nfl_p, align 1
  %csb = and i8 %nfl, 8
  %cur_sub = icmp ne i8 %csb, 0
  %not_cur = xor i1 %cur_sub, true
  %tee0 = and i1 %prev_sub, %not_cur
  br i1 %tee0, label %tee_chk, label %next
tee_chk:
  %ne3 = add i32 %naeid, 3
  %ta = call i32 @ptex_fi_adjface(ptr %naf, i32 %ne3)
  %is_tee = icmp eq i32 %ta, %afid_c
  br i1 %is_tee, label %do_tee, label %next
do_tee:
  %prim = icmp eq i32 %i, 1
  %prim_i = zext i1 %prim to i32
  %pm2 = shl i32 %prim_i, 1
  %e_adj = add i32 %eid, %pm2
  call void @ptex_k_adjust_sub_to_main(ptr %k, i32 %e_adj)
  %r0 = sub i32 %eid, %naeid
  %r1 = add i32 %r0, 3
  %r2 = sub i32 %r1, %prim_i
  call void @ptex_k_rotate(ptr %k, i32 %r2)
  call void @ptex_k_split_and_apply(ptr %ctx, ptr %k, i32 %nafid, ptr %naf, i32 %depth)
  ret void
next:
  %i1 = add i32 %i, 1
  br label %loop
after_loop:
  %num_c = phi i32 [ 0, %loop ], [ %nc_end, %hit_end ]
  %is_val4 = icmp eq i32 %num_c, 1
  br i1 %is_val4, label %val4, label %chk_val5
val4:
  %c1_id_p = getelementptr [10 x i32], ptr %cfid_a, i64 0, i64 1
  %c1_ed_p = getelementptr [10 x i32], ptr %ceid_a, i64 0, i64 1
  %c1_fp_p = getelementptr [10 x ptr], ptr %cface_a, i64 0, i64 1
  %c1_id = load i32, ptr %c1_id_p, align 4
  %c1_ed = load i32, ptr %c1_ed_p, align 4
  %c1_fp = load ptr, ptr %c1_fp_p, align 8
  call void @ptex_k_apply_to_corner_face(ptr %ctx, ptr %k, ptr %f, i32 %eid, i32 %c1_id, ptr %c1_fp, i32 %c1_ed, i32 %depth)
  ret void
chk_val5:
  %gt1 = icmp sgt i32 %num_c, 1
  br i1 %gt1, label %val5, label %val23
val5:
  %er = add i32 %eid, 2
  call void @ptex_k_rotate(ptr %k, i32 %er)
  %init_w = call float @ptex_k_weight(ptr %k)
  %new_w = call float @ptex_k_make_sym(ptr %k, float %init_w)
  br label %v5_loop
v5_loop:
  %vi = phi i32 [ 1, %val5 ], [ %vi1, %v5_body ]
  %vm = icmp sle i32 %vi, %num_c
  br i1 %vm, label %v5_body, label %v5_done
v5_body:
  call void @ptex_k_copy(ptr %kc, ptr %k)
  %vi64 = sext i32 %vi to i64
  %ci_p = getelementptr [10 x i32], ptr %cfid_a, i64 0, i64 %vi64
  %ce_p = getelementptr [10 x i32], ptr %ceid_a, i64 0, i64 %vi64
  %cf_p = getelementptr [10 x ptr], ptr %cface_a, i64 0, i64 %vi64
  %ci_v = load i32, ptr %ci_p, align 4
  %ce_v = load i32, ptr %ce_p, align 4
  %cf_v = load ptr, ptr %cf_p, align 8
  call void @ptex_k_apply_to_corner_face(ptr %ctx, ptr %kc, ptr %f, i32 2, i32 %ci_v, ptr %cf_v, i32 %ce_v, i32 %depth)
  %vi1 = add i32 %vi, 1
  br label %v5_loop
v5_done:
  %ncf = sitofp i32 %num_c to float
  %ow = load float, ptr %wp, align 4
  %dw0 = call float @llvm.fmuladd.f32(float %new_w, float %ncf, float %ow)
  %dw = fsub float %dw0, %init_w
  store float %dw, ptr %wp, align 4
  ret void
val23:
  %kw_s = call float @ptex_k_weight(ptr %k)
  %ow_s = load float, ptr %wp, align 4
  %nw_s = fsub float %ow_s, %kw_s
  store float %nw_s, ptr %wp, align 4
  ret void
}

define internal void @ptex_k_apply_across_edge(ptr %ctx, ptr %k, i32 %faceid, ptr %f, i32 %eid, i32 %depth) nounwind {
entry:
  %ptx_p = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 0
  %ptex = load ptr, ptr %ptx_p, align 8
  %p_nf = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 7
  %p_fi = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 12
  %nf = load i32, ptr %p_nf, align 4
  %fi_arr = load ptr, ptr %p_fi, align 8
  %afid0 = call i32 @ptex_fi_adjface(ptr %f, i32 %eid)
  %aeid0 = call i32 @ptex_fi_adjedge(ptr %f, i32 %eid)
  %ok0 = icmp sge i32 %afid0, 0
  %ok1 = icmp slt i32 %afid0, %nf
  %ok = and i1 %ok0, %ok1
  br i1 %ok, label %go, label %done
go:
  %afid0_64 = sext i32 %afid0 to i64
  %af0 = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %afid0_64
  %rot0_a = sub i32 %eid, %aeid0
  %rot0 = add i32 %rot0_a, 2
  %ff_p = getelementptr %struct.LmlPtexFaceInfo, ptr %f, i64 0, i32 3
  %aff_p = getelementptr %struct.LmlPtexFaceInfo, ptr %af0, i64 0, i32 3
  %ff = load i8, ptr %ff_p, align 1
  %aff = load i8, ptr %aff_p, align 1
  %fsub = and i8 %ff, 8
  %afsub = and i8 %aff, 8
  %diff = icmp ne i8 %fsub, %afsub
  br i1 %diff, label %sub_trans, label %rot_go
sub_trans:
  %af_is_sub = icmp ne i8 %afsub, 0
  br i1 %af_is_sub, label %m2s, label %s2m
m2s:
  %prim = call i1 @ptex_k_adjust_main_to_sub(ptr %k, i32 %eid)
  br i1 %prim, label %rot_go, label %m2s_sec
m2s_sec:
  %neid0 = add i32 %aeid0, 3
  %neid = and i32 %neid0, 3
  %afid1 = call i32 @ptex_fi_adjface(ptr %af0, i32 %neid)
  %aeid1 = call i32 @ptex_fi_adjedge(ptr %af0, i32 %neid)
  %ok1a = icmp sge i32 %afid1, 0
  %ok1b = icmp slt i32 %afid1, %nf
  %ok1_f = and i1 %ok1a, %ok1b
  br i1 %ok1_f, label %m2s_sec_ok, label %done
m2s_sec_ok:
  %afid1_64 = sext i32 %afid1 to i64
  %af1 = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %afid1_64
  %dr0 = sub i32 %neid, %aeid1
  %dr1 = add i32 %dr0, 2
  %rot1 = add i32 %rot0, %dr1
  br label %rot_go
s2m:
  %s2m_a = call i32 @ptex_fi_adjface(ptr %af0, i32 %aeid0)
  %s2m_p = icmp eq i32 %s2m_a, %faceid
  %s2m_pi = zext i1 %s2m_p to i32
  %s2m_e = sub i32 %eid, %s2m_pi
  call void @ptex_k_adjust_sub_to_main(ptr %k, i32 %s2m_e)
  br label %rot_go
rot_go:
  %afid_u = phi i32 [ %afid0, %go ], [ %afid0, %m2s ], [ %afid1, %m2s_sec_ok ], [ %afid0, %s2m ]
  %af_u = phi ptr [ %af0, %go ], [ %af0, %m2s ], [ %af1, %m2s_sec_ok ], [ %af0, %s2m ]
  %rot_u = phi i32 [ %rot0, %go ], [ %rot0, %m2s ], [ %rot1, %m2s_sec_ok ], [ %rot0, %s2m ]
  call void @ptex_k_rotate(ptr %k, i32 %rot_u)
  %afsub_b = icmp ne i8 %afsub, 0
  br i1 %afsub_b, label %do_split, label %do_app
do_split:
  call void @ptex_k_split_and_apply(ptr %ctx, ptr %k, i32 %afid_u, ptr %af_u, i32 %depth)
  ret void
do_app:
  call void @ptex_k_apply(ptr %ctx, ptr %k, i32 %afid_u, ptr %af_u)
  ret void
done:
  ret void
}

define internal void @ptex_k_split_and_apply(ptr %ctx, ptr %k, i32 %faceid, ptr %f, i32 %depth) nounwind {
entry:
  %ka = alloca %struct.PtexKernel, align 4
  %kc = alloca %struct.PtexKernel, align 4
  %ulp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 0
  %vlp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 1
  %up = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 2
  %vp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 3
  %uwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 4
  %vwp = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 5
  %um_p = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 7
  %vm_p = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 8
  %umode = load i32, ptr %um_p, align 4
  %vmode = load i32, ptr %vm_p, align 4
  %ul = load i32, ptr %ulp, align 4
  %vl = load i32, ptr %vlp, align 4
  %resu = shl i32 1, %ul
  %resv = shl i32 1, %vl
  %u = load i32, ptr %up, align 4
  %v = load i32, ptr %vp, align 4
  %uw = load i32, ptr %uwp, align 4
  %vw = load i32, ptr %vwp, align 4
  %ue = add i32 %u, %uw
  %ve = add i32 %v, %vw
  %splitR = icmp sgt i32 %ue, %resu
  %splitL = icmp slt i32 %u, 0
  %splitT = icmp sgt i32 %ve, %resv
  %splitB = icmp slt i32 %v, 0
  %too_deep = icmp sge i32 %depth, 16
  br i1 %too_deep, label %merge_all, label %chk_r
merge_all:
  br i1 %splitR, label %ma_r, label %ma_l_c
ma_r:
  call void @ptex_k_merge_R(ptr %k, i32 %umode)
  br label %ma_l_c
ma_l_c:
  br i1 %splitL, label %ma_l, label %ma_t_c
ma_l:
  call void @ptex_k_merge_L(ptr %k, i32 %umode)
  br label %ma_t_c
ma_t_c:
  br i1 %splitT, label %ma_t, label %ma_b_c
ma_t:
  call void @ptex_k_merge_T(ptr %k, i32 %vmode)
  br label %ma_b_c
ma_b_c:
  br i1 %splitB, label %ma_b, label %do_local
ma_b:
  call void @ptex_k_merge_B(ptr %k, i32 %vmode)
  br label %do_local

chk_r:
  %ndepth = add i32 %depth, 1
  br i1 %splitR, label %do_r, label %chk_l
do_r:
  %ar = call i32 @ptex_fi_adjface(ptr %f, i32 1)
  %has_ar = icmp sge i32 %ar, 0
  br i1 %has_ar, label %sr_adj, label %sr_mrg
sr_mrg:
  call void @ptex_k_merge_R(ptr %k, i32 %umode)
  br label %chk_l
sr_adj:
  call void @ptex_k_split_R(ptr %k, ptr %ka)
  br i1 %splitT, label %sr_t, label %sr_b_c
sr_t:
  %art = call i32 @ptex_fi_adjface(ptr %f, i32 2)
  %has_art = icmp sge i32 %art, 0
  br i1 %has_art, label %sr_t_c, label %sr_t_m
sr_t_c:
  call void @ptex_k_split_T(ptr %ka, ptr %kc)
  call void @ptex_k_apply_to_corner(ptr %ctx, ptr %kc, i32 %faceid, ptr %f, i32 2, i32 %ndepth)
  br label %sr_b_c
sr_t_m:
  call void @ptex_k_merge_T(ptr %ka, i32 %vmode)
  br label %sr_b_c
sr_b_c:
  br i1 %splitB, label %sr_b, label %sr_e
sr_b:
  %arb = call i32 @ptex_fi_adjface(ptr %f, i32 0)
  %has_arb = icmp sge i32 %arb, 0
  br i1 %has_arb, label %sr_b_c2, label %sr_b_m
sr_b_c2:
  call void @ptex_k_split_B(ptr %ka, ptr %kc)
  call void @ptex_k_apply_to_corner(ptr %ctx, ptr %kc, i32 %faceid, ptr %f, i32 1, i32 %ndepth)
  br label %sr_e
sr_b_m:
  call void @ptex_k_merge_B(ptr %ka, i32 %vmode)
  br label %sr_e
sr_e:
  call void @ptex_k_apply_across_edge(ptr %ctx, ptr %ka, i32 %faceid, ptr %f, i32 1, i32 %ndepth)
  br label %chk_l

chk_l:
  br i1 %splitL, label %do_l, label %chk_t
do_l:
  %al = call i32 @ptex_fi_adjface(ptr %f, i32 3)
  %has_al = icmp sge i32 %al, 0
  br i1 %has_al, label %sl_adj, label %sl_mrg
sl_mrg:
  call void @ptex_k_merge_L(ptr %k, i32 %umode)
  br label %chk_t
sl_adj:
  call void @ptex_k_split_L(ptr %k, ptr %ka)
  br i1 %splitT, label %sl_t, label %sl_b_c
sl_t:
  %alt = call i32 @ptex_fi_adjface(ptr %f, i32 2)
  %has_alt = icmp sge i32 %alt, 0
  br i1 %has_alt, label %sl_t_c, label %sl_t_m
sl_t_c:
  call void @ptex_k_split_T(ptr %ka, ptr %kc)
  call void @ptex_k_apply_to_corner(ptr %ctx, ptr %kc, i32 %faceid, ptr %f, i32 3, i32 %ndepth)
  br label %sl_b_c
sl_t_m:
  call void @ptex_k_merge_T(ptr %ka, i32 %vmode)
  br label %sl_b_c
sl_b_c:
  br i1 %splitB, label %sl_b, label %sl_e
sl_b:
  %alb = call i32 @ptex_fi_adjface(ptr %f, i32 0)
  %has_alb = icmp sge i32 %alb, 0
  br i1 %has_alb, label %sl_b_c2, label %sl_b_m
sl_b_c2:
  call void @ptex_k_split_B(ptr %ka, ptr %kc)
  call void @ptex_k_apply_to_corner(ptr %ctx, ptr %kc, i32 %faceid, ptr %f, i32 0, i32 %ndepth)
  br label %sl_e
sl_b_m:
  call void @ptex_k_merge_B(ptr %ka, i32 %vmode)
  br label %sl_e
sl_e:
  call void @ptex_k_apply_across_edge(ptr %ctx, ptr %ka, i32 %faceid, ptr %f, i32 3, i32 %ndepth)
  br label %chk_t

chk_t:
  br i1 %splitT, label %do_t, label %chk_b
do_t:
  %at = call i32 @ptex_fi_adjface(ptr %f, i32 2)
  %has_at = icmp sge i32 %at, 0
  br i1 %has_at, label %st_adj, label %st_mrg
st_mrg:
  call void @ptex_k_merge_T(ptr %k, i32 %vmode)
  br label %chk_b
st_adj:
  call void @ptex_k_split_T(ptr %k, ptr %ka)
  call void @ptex_k_apply_across_edge(ptr %ctx, ptr %ka, i32 %faceid, ptr %f, i32 2, i32 %ndepth)
  br label %chk_b

chk_b:
  br i1 %splitB, label %do_b, label %do_local
do_b:
  %ab = call i32 @ptex_fi_adjface(ptr %f, i32 0)
  %has_ab = icmp sge i32 %ab, 0
  br i1 %has_ab, label %sb_adj, label %sb_mrg
sb_mrg:
  call void @ptex_k_merge_B(ptr %k, i32 %vmode)
  br label %do_local
sb_adj:
  call void @ptex_k_split_B(ptr %k, ptr %ka)
  call void @ptex_k_apply_across_edge(ptr %ctx, ptr %ka, i32 %faceid, ptr %f, i32 0, i32 %ndepth)
  br label %do_local

do_local:
  call void @ptex_k_apply(ptr %ctx, ptr %k, i32 %faceid, ptr %f)
  ret void
}

; Filtered Ptex evaluation using upstream Disney Ptex cubic B-spline MIP filtering
; (PtexFilter::FilterType::f_bspline, lerp=false, sharpness=0, width=1, blur=0).
; API: Filter normalized UV and its footprint into the selected channel range. Supply count floats and check success.
define dso_local i32 @lml_ptex_eval_filtered(ptr %ptex, i32 %faceid, float %u_in, float %v_in, float %du1, float %dv1, float %du2, float %dv2, i32 %first_chan, i32 %n_chans, ptr %out_floats) nounwind {
entry:
  %k = alloca %struct.PtexKernel, align 4
  %ctx = alloca %struct.PtexFilterCtx, align 8
  %res_buf = alloca [64 x float], align 4
  %weight_a = alloca float, align 4
  %pn = icmp eq ptr %ptex, null
  %on = icmp eq ptr %out_floats, null
  %bad_nc = icmp sle i32 %n_chans, 0
  %bad_fc = icmp slt i32 %first_chan, 0
  %b0 = or i1 %pn, %on
  %b1 = or i1 %bad_nc, %bad_fc
  %bad_in = or i1 %b0, %b1
  br i1 %bad_in, label %fail, label %chk_fin

chk_fin:
  ; Reject NaN / +-Inf UV with ordered predicates before border/fptosi
  %au_f = call float @llvm.fabs.f32(float %u_in)
  %av_f = call float @llvm.fabs.f32(float %v_in)
  %ufin_f = fcmp olt float %au_f, f0x7F800000
  %vfin_f = fcmp olt float %av_f, f0x7F800000
  %uvfin_f = and i1 %ufin_f, %vfin_f
  br i1 %uvfin_f, label %chk_face, label %fail_zero

chk_face:
  %p_mt = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 2
  %p_dt = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 3
  %p_nc = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 5
  %p_nf = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 7
  %p_px = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 8
  %p_ub = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 9
  %p_vb = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 10
  %p_efm = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 11
  %p_fi = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 12
  %p_cd = getelementptr %struct.LmlPtex, ptr %ptex, i64 0, i32 13
  %nf = load i32, ptr %p_nf, align 4
  %fid_ok0 = icmp sge i32 %faceid, 0
  %fid_ok1 = icmp slt i32 %faceid, %nf
  %fid_ok = and i1 %fid_ok0, %fid_ok1
  br i1 %fid_ok, label %chk_chans, label %fail_zero

chk_chans:
  %ntxchan = load i32, ptr %p_nc, align 4
  %avail = sub i32 %ntxchan, %first_chan
  %no_avail = icmp sle i32 %avail, 0
  br i1 %no_avail, label %fail_zero, label %chk_nbc

chk_nbc:
  %nchan0 = icmp slt i32 %n_chans, %avail
  %nchan1 = select i1 %nchan0, i32 %n_chans, i32 %avail
  %gt64 = icmp sgt i32 %nchan1, 64
  %nchan = select i1 %gt64, i32 64, i32 %nchan1
  %mt = load i32, ptr %p_mt, align 4
  %dt = load i32, ptr %p_dt, align 4
  %pxsz = load i32, ptr %p_px, align 4
  %fi_arr = load ptr, ptr %p_fi, align 8
  %f64 = sext i32 %faceid to i64
  %fi = getelementptr %struct.LmlPtexFaceInfo, ptr %fi_arr, i64 %f64
  %fl_p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi, i64 0, i32 3
  %fl8 = load i8, ptr %fl_p, align 1
  %nbc = and i8 %fl8, 4
  %is_nbc = icmp ne i8 %nbc, 0
  br i1 %is_nbc, label %ret_const, label %chk_tri

ret_const:
  %cd_arr = load ptr, ptr %p_cd, align 8
  %px64 = sext i32 %pxsz to i64
  %cd_off = mul i64 %f64, %px64
  %cd_ptr = getelementptr i8, ptr %cd_arr, i64 %cd_off
  call void @ptex_convert_pixel(ptr %cd_ptr, i32 %dt, i32 %ntxchan, i32 %first_chan, i32 %nchan, ptr %out_floats)
  br label %tail_zero

chk_tri:
  %is_tri = icmp eq i32 %mt, 0
  br i1 %is_tri, label %do_tri, label %border_u

do_tri:
  %rt = call i32 @lml_ptex_eval_point(ptr %ptex, i32 %faceid, float %u_in, float %v_in, i32 %first_chan, i32 %n_chans, ptr %out_floats)
  ret i32 %rt

border_u:
  %ub = load i32, ptr %p_ub, align 4
  %vb = load i32, ptr %p_vb, align 4
  switch i32 %ub, label %bu_blk [
    i32 0, label %bu_clamp
    i32 2, label %bu_per
  ]
bu_clamp:
  %uc = call float @lml_fclamp(float %u_in, float 0.0, float 1.0)
  br label %border_v
bu_per:
  %uf = call float @lml_floorf(float %u_in)
  %up = fsub float %u_in, %uf
  br label %border_v
bu_blk:
  %ub_lo = fcmp ole float %u_in, -1.0
  %ub_hi = fcmp oge float %u_in, 2.0
  %ub_out = or i1 %ub_lo, %ub_hi
  br i1 %ub_out, label %ret_black, label %border_v

border_v:
  %u_use = phi float [ %uc, %bu_clamp ], [ %up, %bu_per ], [ %u_in, %bu_blk ]
  switch i32 %vb, label %bv_blk [
    i32 0, label %bv_clamp
    i32 2, label %bv_per
  ]
bv_clamp:
  %vc = call float @lml_fclamp(float %v_in, float 0.0, float 1.0)
  br label %build_k
bv_per:
  %vf = call float @lml_floorf(float %v_in)
  %vp = fsub float %v_in, %vf
  br label %build_k
bv_blk:
  %vb_lo = fcmp ole float %v_in, -1.0
  %vb_hi = fcmp oge float %v_in, 2.0
  %vb_out = or i1 %vb_lo, %vb_hi
  br i1 %vb_out, label %ret_black, label %build_k

ret_black:
  %bk64 = sext i32 %n_chans to i64
  %bkb = shl i64 %bk64, 2
  call void @llvm.memset.p0.i8.i64(ptr %out_floats, i8 0, i64 %bkb, i1 false)
  ret i32 1

build_k:
  %v_use = phi float [ %vc, %bv_clamp ], [ %vp, %bv_per ], [ %v_in, %bv_blk ]
  %dn0 = fcmp uno float %du1, %dv1
  %dn1 = fcmp uno float %du2, %dv2
  %dnan = or i1 %dn0, %dn1
  %au1 = call float @llvm.fabs.f32(float %du1)
  %au2 = call float @llvm.fabs.f32(float %du2)
  %av1 = call float @llvm.fabs.f32(float %dv1)
  %av2 = call float @llvm.fabs.f32(float %dv2)
  %uw0 = fadd float %au1, %au2
  %vw0 = fadd float %av1, %av2
  %uw_r = select i1 %dnan, float 0.0, float %uw0
  %vw_r = select i1 %dnan, float 0.0, float %vw0

  %ful_p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi, i64 0, i32 0
  %fvl_p = getelementptr %struct.LmlPtexFaceInfo, ptr %fi, i64 0, i32 1
  %ful8 = load i8, ptr %ful_p, align 1
  %fvl8 = load i8, ptr %fvl_p, align 1
  %ful32 = zext i8 %ful8 to i32
  %fvl32 = zext i8 %fvl8 to i32
  %ful_ok = icmp ule i32 %ful32, 20
  %fvl_ok = icmp ule i32 %fvl32, 20
  %fres_ok = and i1 %ful_ok, %fvl_ok
  br i1 %fres_ok, label %build_k_init, label %fail_zero

build_k_init:

  %k0 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 0
  %k1 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 1
  %k2 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 2
  %k3 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 3
  %k4 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 4
  %k5 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 5
  %k6 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 6, i64 0
  %k7 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 7, i64 0
  %k8 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 8
  %k9 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 9
  %k10 = getelementptr %struct.PtexKernel, ptr %k, i64 0, i32 10
  store i32 0, ptr %k8, align 4
  store i32 0, ptr %k9, align 4
  store i32 0, ptr %k10, align 4

  %sub_b = and i8 %fl8, 8
  %is_sub = icmp ne i8 %sub_b, 0
  br i1 %is_sub, label %build_sub, label %build_main

build_sub:
  %su = fmul float %u_use, 0.5
  %sv = fmul float %v_use, 0.5
  %suw = fmul float %uw_r, 0.5
  %svw = fmul float %vw_r, 0.5
  %sfu = add i32 %ful32, 1
  %sfv = add i32 %fvl32, 1
  call void @ptex_build_kernel_axis(float %su, float %suw, i32 %sfu, ptr %k0, ptr %k2, ptr %k4, ptr %k6)
  call void @ptex_build_kernel_axis(float %sv, float %svw, i32 %sfv, ptr %k1, ptr %k3, ptr %k5, ptr %k7)
  %s_ul = load i32, ptr %k0, align 4
  %s_nu = icmp eq i32 %s_ul, 0
  br i1 %s_nu, label %sub_upu, label %sub_cv
sub_upu:
  call void @ptex_k_upres_u(ptr %k)
  br label %sub_cv
sub_cv:
  %s_vl = load i32, ptr %k1, align 4
  %s_nv = icmp eq i32 %s_vl, 0
  br i1 %s_nv, label %sub_upv, label %sub_dec
sub_upv:
  call void @ptex_k_upres_v(ptr %k)
  br label %sub_dec
sub_dec:
  %sd_u = load i32, ptr %k0, align 4
  %sd_v = load i32, ptr %k1, align 4
  %sd_u1 = sub i32 %sd_u, 1
  %sd_v1 = sub i32 %sd_v, 1
  store i32 %sd_u1, ptr %k0, align 4
  store i32 %sd_v1, ptr %k1, align 4
  br label %run_filter

build_main:
  call void @ptex_build_kernel_axis(float %u_use, float %uw_r, i32 %ful32, ptr %k0, ptr %k2, ptr %k4, ptr %k6)
  call void @ptex_build_kernel_axis(float %v_use, float %vw_r, i32 %fvl32, ptr %k1, ptr %k3, ptr %k5, ptr %k7)
  br label %run_filter

run_filter:
  call void @ptex_k_strip_zeros(ptr %k)
  %kw_init = call float @ptex_k_weight(ptr %k)
  store float %kw_init, ptr %weight_a, align 4
  %rb0 = getelementptr [64 x float], ptr %res_buf, i64 0, i64 0
  call void @llvm.memset.p0.i8.i64(ptr %rb0, i8 0, i64 256, i1 false)

  %dt_sz = call i32 @ptex_data_size(i32 %dt)
  %fco = mul i32 %first_chan, %dt_sz
  %efm = load i32, ptr %p_efm, align 4
  %c0 = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 0
  %c1 = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 1
  %c2 = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 2
  %c3 = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 3
  %c4 = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 4
  %c5 = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 5
  %c6 = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 6
  %c7 = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 7
  %c8 = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 8
  %c9 = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 9
  %c10 = getelementptr %struct.PtexFilterCtx, ptr %ctx, i64 0, i32 10
  store ptr %ptex, ptr %c0, align 8
  store ptr %rb0, ptr %c1, align 8
  store ptr %weight_a, ptr %c2, align 8
  store i32 %fco, ptr %c3, align 4
  store i32 %nchan, ptr %c4, align 4
  store i32 %ntxchan, ptr %c5, align 4
  store i32 %dt, ptr %c6, align 4
  store i32 %ub, ptr %c7, align 4
  store i32 %vb, ptr %c8, align 4
  store i32 %efm, ptr %c9, align 4
  store i32 %pxsz, ptr %c10, align 4

  call void @ptex_k_split_and_apply(ptr %ctx, ptr %k, i32 %faceid, ptr %fi, i32 0)

  %w_fin = load float, ptr %weight_a, align 4
  %den_ok = fcmp one float %w_fin, 0.0
  %scale0 = fdiv float 1.0, %w_fin
  %scale = select i1 %den_ok, float %scale0, float 0.0
  %nc64 = sext i32 %nchan to i64
  br label %norm_loop

norm_loop:
  %ni = phi i64 [ 0, %run_filter ], [ %ni1, %norm_loop ]
  %rp = getelementptr [64 x float], ptr %res_buf, i64 0, i64 %ni
  %rv = load float, ptr %rp, align 4
  %ov = fmul float %rv, %scale
  %op = getelementptr float, ptr %out_floats, i64 %ni
  store float %ov, ptr %op, align 4
  %ni1 = add i64 %ni, 1
  %nm = icmp slt i64 %ni1, %nc64
  br i1 %nm, label %norm_loop, label %tail_zero

tail_zero:
  %f_ext = icmp sgt i32 %n_chans, %nchan
  br i1 %f_ext, label %tz_loop, label %ok
tz_loop:
  %tzi = phi i32 [ %nchan, %tail_zero ], [ %tzi1, %tz_loop ]
  %tzi64 = sext i32 %tzi to i64
  %tzp = getelementptr float, ptr %out_floats, i64 %tzi64
  store float 0.0, ptr %tzp, align 4
  %tzi1 = add i32 %tzi, 1
  %tzm = icmp slt i32 %tzi1, %n_chans
  br i1 %tzm, label %tz_loop, label %ok

ok:
  ret i32 1
fail_zero:
  %z64 = sext i32 %n_chans to i64
  %zb = shl i64 %z64, 2
  call void @llvm.memset.p0.i8.i64(ptr %out_floats, i8 0, i64 %zb, i1 false)
  br label %fail
fail:
  ret i32 0
}

; Convenience RGB evaluator using upstream Disney Ptex cubic B-spline MIP filtering.
; API: Return three filtered floats for normalized face coordinates and derivatives. No caller array needed.
define dso_local %struct.LmlVec3f @lml_ptex_eval_rgb(ptr captures(address_is_null) %ptex, i32 %faceid, float %u, float %v, float %du1, float %dv1, float %du2, float %dv2) nounwind {
entry:
  %rgb = alloca [3 x float], align 4
  %pn = icmp eq ptr %ptex, null
  br i1 %pn, label %ret_z, label %do_eval
do_eval:
  %p0 = getelementptr inbounds [3 x float], ptr %rgb, i64 0, i64 0
  %p1 = getelementptr inbounds [3 x float], ptr %rgb, i64 0, i64 1
  %p2 = getelementptr inbounds [3 x float], ptr %rgb, i64 0, i64 2
  store float 0.0, ptr %p0, align 4
  store float 0.0, ptr %p1, align 4
  store float 0.0, ptr %p2, align 4
  %nc_s = call i32 @lml_ptex_num_channels(ptr %ptex)
  %is1 = icmp eq i32 %nc_s, 1
  %req = select i1 %is1, i32 1, i32 3
  %ok = call i32 @lml_ptex_eval_filtered(ptr %ptex, i32 %faceid, float %u, float %v, float %du1, float %dv1, float %du2, float %dv2, i32 0, i32 %req, ptr %p0)
  %ok_b = icmp ne i32 %ok, 0
  br i1 %ok_b, label %emit, label %ret_z
emit:
  %r = load float, ptr %p0, align 4
  %g0 = load float, ptr %p1, align 4
  %b0 = load float, ptr %p2, align 4
  %g = select i1 %is1, float %r, float %g0
  %b = select i1 %is1, float %r, float %b0
  %res = call %struct.LmlVec3f @lml_vec3_make(float %r, float %g, float %b)
  ret %struct.LmlVec3f %res
ret_z:
  %z = call %struct.LmlVec3f @lml_vec3_make(float 0.0, float 0.0, float 0.0)
  ret %struct.LmlVec3f %z
}

; Dedicated scalar Ptex evaluator: 1-channel Ptex evaluates channel 0 directly
; without RGB broadcast or /3.0 averaging; multi-channel averages RGB.
; API: Return one filtered channel for normalized face UV and derivatives, not an RGB tuple.
define dso_local float @lml_ptex_eval_scalar(ptr captures(address_is_null) %ptex, i32 %faceid, float %u, float %v, float %du1, float %dv1, float %du2, float %dv2) nounwind {
entry:
  %val_a = alloca float, align 4
  %pn = icmp eq ptr %ptex, null
  br i1 %pn, label %ret_z, label %chk_nc
chk_nc:
  %p_nc = getelementptr inbounds %struct.LmlPtex, ptr %ptex, i64 0, i32 5
  %nc = load i32, ptr %p_nc, align 4
  %is1 = icmp eq i32 %nc, 1
  br i1 %is1, label %ch1, label %multi_ch
ch1:
  store float 0.0, ptr %val_a, align 4
  %ok = call i32 @lml_ptex_eval_filtered(ptr %ptex, i32 %faceid, float %u, float %v, float %du1, float %dv1, float %du2, float %dv2, i32 0, i32 1, ptr %val_a)
  %ok_b = icmp ne i32 %ok, 0
  br i1 %ok_b, label %ch1_emit, label %ret_z
ch1_emit:
  %sv = load float, ptr %val_a, align 4
  ret float %sv
multi_ch:
  %rgb_m = call %struct.LmlVec3f @lml_ptex_eval_rgb(ptr %ptex, i32 %faceid, float %u, float %v, float %du1, float %dv1, float %du2, float %dv2)
  %mr = extractvalue %struct.LmlVec3f %rgb_m, 0
  %mg = extractvalue %struct.LmlVec3f %rgb_m, 1
  %mb = extractvalue %struct.LmlVec3f %rgb_m, 2
  %ms0 = fadd float %mr, %mg
  %ms1 = fadd float %ms0, %mb
  %mavg = fdiv float %ms1, 3.0
  ret float %mavg
ret_z:
  ret float 0.0
}

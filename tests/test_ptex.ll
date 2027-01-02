%struct.LmlVec3f = type {float, float, float}
declare i32 @lml_ptex_data_type(ptr)
declare %struct.LmlVec3f @lml_ptex_eval_rgb(ptr, i32, float, float, float, float, float, float)
declare i32 @lml_ptex_face_is_constant(ptr, i32)
declare i32 @lml_ptex_mesh_type(ptr)
declare i32 @lml_ptex_num_channels(ptr)

declare void @lml_test_record(ptr, i32)

@t_tiles = private unnamed_addr constant [50 x i8] c"ptex/edited and tiled faces, lifetime and borders\00", align 1
@t_tri = private unnamed_addr constant [23 x i8] c"ptex/half subtriangles\00", align 1
@t_invalid = private unnamed_addr constant [32 x i8] c"ptex/truncation and channel cap\00", align 1
@t_bspline = private unnamed_addr constant [38 x i8] c"ptex/bspline mip aniso and cross edge\00", align 1
@t_mip_caps = private unnamed_addr constant [42 x i8] c"ptex/mip level bounds and face count caps\00", align 1
@t_res_cap = private unnamed_addr constant [40 x i8] c"ptex/ulog2 over 20 filtered eval safety\00", align 1
@t_edit_mip = private unnamed_addr constant [46 x i8] c"ptex/editdata preserves unedited mip rfaceids\00", align 1

declare float @llvm.fabs.f32(float)

define dso_local void @test_ptex_all() nounwind {
entry:
  %tiles = call i32 @test_tiles()
  call void @lml_test_record(ptr @t_tiles, i32 %tiles)
  %tri = call i32 @test_tri()
  call void @lml_test_record(ptr @t_tri, i32 %tri)
  %invalid = call i32 @test_invalid()
  call void @lml_test_record(ptr @t_invalid, i32 %invalid)
  %bspline = call i32 @test_bspline_mip()
  call void @lml_test_record(ptr @t_bspline, i32 %bspline)
  %mip_caps = call i32 @test_mip_level_caps()
  call void @lml_test_record(ptr @t_mip_caps, i32 %mip_caps)
  %res_cap = call i32 @test_bad_res_filtered()
  call void @lml_test_record(ptr @t_res_cap, i32 %res_cap)
  %edit_mip = call i32 @test_editdata_mip_rfaceids()
  call void @lml_test_record(ptr @t_edit_mip, i32 %edit_mip)
  ret void
}

; SPDX-License-Identifier: Apache-2.0 (see LICENSES/Apache-2.0.txt)
; Adapted and modified from pbrt-ports/ll/tests/test_io_ext.ll.
; pbrt is Copyright(c) 1998-2020 Matt Pharr, Wenzel Jakob, and Greg Humphreys.

@c_ptex_synth = private unnamed_addr constant [301 x i8] c"\50\74\65\78\01\00\00\00\01\00\00\00\00\00\00\00\FF\FF\FF\FF\02\00\01\00\02\00\00\00\28\00\00\00\12\00\00\00\0C\00\00\00\10\00\00\00\00\00\00\00\5D\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\02\00\00\00\01\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\32\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\78\9C\63\62\62\60\F8\8F\06\98\B0\88\01\00\4E\E2\1F\E9\78\9C\63\64\8C\8A\07\00\01\1E\00\BC\5D\00\00\00\00\00\00\00\10\00\00\00\02\00\00\00\78\9C\E3\66\60\68\70\62\60\38\00\00\04\A8\01\8E\78\9C\63\64\C0\0F\00\00\40\00\02\01\01\18\00\00\00\78\9C\63\62\60\60\10\60\60\70\10\60\60\68\60\62\60\60\00\00\06\38\00\E5\14\28\78\9C\33\B2\71\0B\98\B6\60\D5\16\00\0C\B0\03\99\78\9C\E3\12\11\11\91\13\11\11\01\00\02\B0\00\A1\C8\64\00\00\00\00\00\00\00\00\00\2D\00\00\00\00\00\00\00\02\02\00\00\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\0F\00\00\80\80\7F\78\9C\63\10\44\05\0C\EF\51\01\00\88\10\0F\01", align 4
@c_ptex_tri = private unnamed_addr constant [169 x i8] c"\50\74\65\78\01\00\00\00\00\00\00\00\02\00\00\00\FF\FF\FF\FF\01\00\01\00\01\00\00\00\28\00\00\00\0E\00\00\00\0A\00\00\00\10\00\00\00\00\00\00\00\19\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\78\9C\63\62\62\60\F8\8F\06\00\87\DA\0F\F5\78\9C\63\B0\00\00\00\3A\00\39\19\00\00\00\00\00\00\00\0C\00\00\00\01\00\00\00\78\9C\E3\65\60\70\00\00\00\78\00\4E\78\9C\63\B0\60\C0\07\AD\00\38\22\03\83", align 4
@c_ptex_cap_ch = private unnamed_addr constant [104 x i8] c"\50\74\65\78\01\00\00\00\01\00\00\00\02\00\00\00\FF\FF\FF\FF\41\00\01\00\01\00\00\00\28\00\00\00\10\00\00\00\10\00\00\00\10\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00", align 4
@c_ptex_bspline = private unnamed_addr constant [466 x i8] c"\50\74\65\78\01\00\00\00\01\00\00\00\00\00\00\00\FF\FF\FF\FF\03\00\01\00\02\00\00\00\28\00\00\00\1E\00\00\00\0E\00\00\00\10\00\00\00\00\00\00\00\2E\01\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\78\DA\63\66\E6\61\F8\0F\04\8C\0C\0C\60\1A\04\98\99\1D\E0\6C\10\00\4A\31\00\00\D2\35\18\42\78\DA\63\60\F8\7F\82\EB\03\00\07\5E\02\C2\2E\01\00\00\00\00\00\00\10\00\00\00\02\00\00\00\78\DA\9B\C8\C0\E0\D0\CB\C0\E0\00\00\08\44\01\9F\78\DA\63\60\E6\91\36\F0\CE\99\CC\CE\25\AC\64\1E\54\3C\8B\4F\50\4A\D3\2E\B2\6A\A1\A8\84\A2\81\6B\42\E3\0A\19\79\0D\73\9F\F4\8E\F5\CA\6A\FA\76\C1\79\FD\DB\B4\74\CD\5C\A3\4A\A7\ED\35\34\B1\F5\49\AC\99\7B\84\81\95\8B\5F\44\52\4E\99\85\93\4F\58\42\56\49\5D\40\54\4A\5E\45\53\CF\18\84\2D\6C\9D\DC\1D\5C\BD\FC\43\22\E3\92\53\32\F3\8A\2B\6A\9B\DA\27\4C\9D\35\7F\C9\CA\75\9B\8F\9C\3C\77\F9\C6\DD\47\CF\FF\8B\40\20\94\FA\4F\2A\1F\00\1E\39\4B\81\78\DA\3B\B1\73\D5\EC\9E\DA\BC\F8\8B\87\36\2F\99\DA\56\9E\71\EB\F4\9E\B5\F3\FA\1B\0A\1F\5F\39\BA\6D\F9\8C\CE\AA\37\77\CF\ED\DF\B0\70\52\F3\D7\67\D7\4F\80\94\FE\7B\FF\00\AC\94\FD\C7\4B\B0\52\2E\5E\01\61\31\49\19\79\39\45\15\75\2D\5D\03\63\23\53\0B\6B\3B\47\17\77\37\4F\1F\FF\A0\D0\88\E8\A8\D8\84\E4\B4\CC\9C\FC\BC\C2\92\F2\AA\DA\86\E6\A6\D6\8E\EE\BE\89\53\A6\4F\9B\39\67\FE\A2\A5\2B\56\7F\00\02\0D\20\20\97\06\00\93\79\65\61", align 4

declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memset.p0.i8.i64(ptr, i8, i64, i1)
declare i32 @lml_ptex_open_mem(ptr, i64, ptr)
declare void @lml_ptex_free(ptr)
declare i32 @lml_ptex_num_faces(ptr)
declare void @lml_ptex_set_global_yield_hook(ptr)
declare i32 @lml_ptex_face_resolution(ptr, i32, ptr, ptr)
declare i32 @lml_ptex_get_face_constant(ptr, i32, i32, i32, ptr)
declare float @lml_ptex_eval_scalar(ptr, i32, float, float, float, float, float, float)
declare i32 @lml_ptex_get_pixel(ptr, i32, i32, i32, i32, i32, ptr)
declare i32 @lml_ptex_eval_point(ptr, i32, float, float, i32, i32, ptr)
declare i32 @lml_ptex_eval_bilinear(ptr, i32, float, float, i32, i32, ptr)
declare i32 @lml_ptex_eval_filtered(ptr, i32, float, float, float, float, float, float, i32, i32, ptr)

define internal i32 @test_tiles() nounwind {
entry:
  %h = alloca [112 x i8], align 8
  %src = alloca [301 x i8], align 4
  %p = alloca float, align 4
  call void @llvm.memcpy.p0.p0.i64(ptr %src, ptr @c_ptex_synth, i64 301, i1 false)
  %open = call i32 @lml_ptex_open_mem(ptr %src, i64 301, ptr %h)
  ; Force subsequent lazy reads to rely on the owned copy.
  call void @llvm.memset.p0.i8.i64(ptr %src, i8 0, i64 301, i1 false)
  %ok = icmp eq i32 %open, 1
  br i1 %ok, label %read, label %fail
read:
  %n = call i32 @lml_ptex_num_faces(ptr %h)
  %two = icmp eq i32 %n, 2
  %r = call i32 @lml_ptex_get_pixel(ptr %h, i32 0, i32 3, i32 3, i32 0, i32 1, ptr %p)
  %v = load float, ptr %p, align 4
  %edited = fcmp oeq float %v, 1.0
  %s = call i32 @lml_ptex_get_pixel(ptr %h, i32 1, i32 1, i32 3, i32 0, i32 1, ptr %p)
  %w = load float, ptr %p, align 4
  %exp = fmul float 70.0, f0x3B808081
  %tile = fcmp oeq float %w, %exp
  %t = call i32 @lml_ptex_eval_bilinear(ptr %h, i32 1, float 1.125, float 0.125, i32 1, i32 1, ptr %p)
  %x = load float, ptr %p, align 4
  %expect = fmul float 40.0, f0x3B808081
  %periodic = fcmp oeq float %x, %expect
  %u = call i32 @lml_ptex_eval_filtered(ptr %h, i32 0, float 0.5, float 0.5, float 1.0, float 0.0, float 0.0, float 1.0, i32 0, i32 1, ptr %p)
  %y = load float, ptr %p, align 4
  %average = fmul float 128.0, f0x3B808081
  %avg_ok = fcmp oeq float %y, %average
  %face = call i32 @lml_ptex_get_face_constant(ptr %h, i32 0, i32 0, i32 1, ptr %p)
  %value = load float, ptr %p, align 4
  %has_channel = icmp eq i32 %face, 1
  %expected = fcmp oeq float %value, %average
  %chan = and i1 %has_channel, %expected
  %scalar = call float @lml_ptex_eval_scalar(ptr %h, i32 0, float 0.5, float 0.5, float 1.0, float 0.0, float 0.0, float 1.0)
  %range = fcmp ogt float %scalar, 0.0
  %channels = call i32 @lml_ptex_num_channels(ptr %h)
  %mesh = call i32 @lml_ptex_mesh_type(ptr %h)
  %dtype = call i32 @lml_ptex_data_type(ptr %h)
  %flag = call i32 @lml_ptex_face_is_constant(ptr %h, i32 1)
  %rgb = call %struct.LmlVec3f @lml_ptex_eval_rgb(ptr %h, i32 0, float 0.5, float 0.5, float 1.0, float 0.0, float 0.0, float 1.0)
  %red = extractvalue %struct.LmlVec3f %rgb, 0
  %color = fcmp oeq float %red, %average
  %tiled = icmp eq i32 %flag, 0
  %byte = icmp eq i32 %dtype, 0
  %quad = icmp eq i32 %mesh, 1
  %paired = icmp eq i32 %channels, 2
  %props = and i1 %byte, %quad
  %face_ok = and i1 %tiled, %paired
  %meta = and i1 %props, %face_ok
  %rgb_ok = and i1 %meta, %color
  %sampled = and i1 %range, %avg_ok
  %read_ok = and i1 %sampled, %chan
  %full = and i1 %read_ok, %rgb_ok
  call void @lml_ptex_free(ptr %h)
  %a = and i1 %two, %edited
  %b = and i1 %tile, %periodic
  %c = and i1 %a, %b
  %d = and i1 %c, %full
  %e = and i32 %r, %s
  %f = and i32 %t, %u
  %g = and i32 %e, %f
  %result = select i1 %d, i32 %g, i32 0
  ret i32 %result
fail:
  ret i32 0
}

define internal i32 @test_tri() nounwind {
entry:
  %h = alloca [112 x i8], align 8
  %p = alloca float, align 4
  %ru = alloca i32, align 4
  %rv = alloca i32, align 4
  call void @lml_ptex_set_global_yield_hook(ptr null)
  %open = call i32 @lml_ptex_open_mem(ptr @c_ptex_tri, i64 169, ptr %h)
  %ok = icmp eq i32 %open, 1
  br i1 %ok, label %read, label %fail
read:
  %r = call i32 @lml_ptex_eval_point(ptr %h, i32 0, float 0.0625, float 0.0625, i32 0, i32 1, ptr %p)
  %v = load float, ptr %p, align 4
  %even = fcmp oeq float %v, 0.5
  %s = call i32 @lml_ptex_eval_point(ptr %h, i32 0, float 0.1875, float 0.1875, i32 0, i32 1, ptr %p)
  %w = load float, ptr %p, align 4
  %odd = fcmp oeq float %w, 0.75
  %res = call i32 @lml_ptex_face_resolution(ptr %h, i32 0, ptr %ru, ptr %rv)
  %width = load i32, ptr %ru, align 4
  %height = load i32, ptr %rv, align 4
  %uok = icmp eq i32 %width, 4
  %vok = icmp eq i32 %height, 4
  %dims = and i1 %uok, %vok
  %valid = icmp eq i32 %res, 1
  %sizeok = and i1 %valid, %dims
  call void @lml_ptex_free(ptr %h)
  %points = and i1 %even, %odd
  %both = and i1 %points, %sizeok
  %rc = and i32 %r, %s
  %result = select i1 %both, i32 %rc, i32 0
  ret i32 %result
fail:
  ret i32 0
}

define internal i32 @test_invalid() nounwind {
entry:
  %h = alloca [112 x i8], align 8
  %a = call i32 @lml_ptex_open_mem(ptr @c_ptex_tri, i64 168, ptr %h)
  call void @lml_ptex_free(ptr %h)
  %b = call i32 @lml_ptex_open_mem(ptr @c_ptex_cap_ch, i64 104, ptr %h)
  call void @lml_ptex_free(ptr %h)
  %c = call i32 @lml_ptex_num_faces(ptr %h)
  %bad = or i32 %a, %b
  %any = or i32 %bad, %c
  %ok = icmp eq i32 %any, 0
  %rc = zext i1 %ok to i32
  ret i32 %rc
}

define internal i1 @ptex_near(float %a, float %b) nounwind memory(none) {
entry:
  %d = fsub float %a, %b
  %ad = call float @llvm.fabs.f32(float %d)
  %ok = fcmp olt float %ad, f0x3727C5AC
  ret i1 %ok
}

define internal i1 @ptex_check_rgb(ptr %h, i32 %face, float %u, float %v, float %du1, float %dv1, float %du2, float %dv2, float %er, float %eg, float %eb) nounwind {
entry:
  %out = alloca [3 x float], align 4
  %rc = call i32 @lml_ptex_eval_filtered(ptr %h, i32 %face, float %u, float %v, float %du1, float %dv1, float %du2, float %dv2, i32 0, i32 3, ptr %out)
  %ok_rc = icmp eq i32 %rc, 1
  %p0 = getelementptr [3 x float], ptr %out, i64 0, i64 0
  %p1 = getelementptr [3 x float], ptr %out, i64 0, i64 1
  %p2 = getelementptr [3 x float], ptr %out, i64 0, i64 2
  %r = load float, ptr %p0, align 4
  %g = load float, ptr %p1, align 4
  %b = load float, ptr %p2, align 4
  %ok0 = call i1 @ptex_near(float %r, float %er)
  %ok1 = call i1 @ptex_near(float %g, float %eg)
  %ok2 = call i1 @ptex_near(float %b, float %eb)
  %a0 = and i1 %ok_rc, %ok0
  %a1 = and i1 %ok1, %ok2
  %ok = and i1 %a0, %a1
  ret i1 %ok
}

define internal i32 @test_bspline_mip() nounwind {
entry:
  %h = alloca [112 x i8], align 8
  %bad_out = alloca [3 x float], align 4
  %open = call i32 @lml_ptex_open_mem(ptr @c_ptex_bspline, i64 466, ptr %h)
  %ok = icmp eq i32 %open, 1
  br i1 %ok, label %check, label %fail
check:
  ; Reference values from upstream Disney libPtex.a PtexFilter::f_bspline (lerp=false, sharpness=0).
  %c0 = call i1 @ptex_check_rgb(ptr %h, i32 0, float 0.5, float 0.5, float 0.0, float 0.0, float 0.0, float 0.0, float f0x3E79F9FB, float f0x3E8832DE, float f0x3F0A0A0B)
  %c1 = call i1 @ptex_check_rgb(ptr %h, i32 0, float 0.5, float 0.5, float 0.25, float 0.0, float 0.0, float 0.25, float f0x3E828283, float f0x3E913BE7, float f0x3F09898A)
  %c2 = call i1 @ptex_check_rgb(ptr %h, i32 0, float 0.5, float 0.5, float 0.25, float 0.0, float 0.0, float 0.0625, float f0x3E838384, float f0x3E8731DD, float f0x3F09898A)
  %c3 = call i1 @ptex_check_rgb(ptr %h, i32 0, float 0.5, float 0.5, float 0.0625, float 0.0, float 0.0, float 0.25, float f0x3E77F7FA, float f0x3E923CE7, float f0x3F09898A)
  %c4 = call i1 @ptex_check_rgb(ptr %h, i32 0, float 1.0, float 0.5, float f0x3DCCCCCD, float 0.0, float 0.0, float f0x3DCCCCCD, float f0x3F49292B, float f0x3EA5E5E7, float f0x3F3D7D7E)
  ; Non-finite UV must fail cleanly and zero outputs without UB.
  store float 1.0, ptr %bad_out, align 4
  %r_nan = call i32 @lml_ptex_eval_filtered(ptr %h, i32 0, float f0x7FC00000, float 0.5, float 0.25, float 0.0, float 0.0, float 0.25, i32 0, i32 3, ptr %bad_out)
  %z_nan = load float, ptr %bad_out, align 4
  store float 1.0, ptr %bad_out, align 4
  %r_pinf = call i32 @lml_ptex_eval_filtered(ptr %h, i32 0, float 0.5, float f0x7F800000, float 0.25, float 0.0, float 0.0, float 0.25, i32 0, i32 3, ptr %bad_out)
  %z_pinf = load float, ptr %bad_out, align 4
  store float 1.0, ptr %bad_out, align 4
  %r_ninf = call i32 @lml_ptex_eval_filtered(ptr %h, i32 0, float f0xFF800000, float 0.5, float 0.25, float 0.0, float 0.0, float 0.25, i32 0, i32 3, ptr %bad_out)
  %z_ninf = load float, ptr %bad_out, align 4
  call void @lml_ptex_free(ptr %h)
  %nf_rc0 = or i32 %r_nan, %r_pinf
  %nf_rc = or i32 %nf_rc0, %r_ninf
  %ok_nfrc = icmp eq i32 %nf_rc, 0
  %ok_zn0 = fcmp oeq float %z_nan, 0.0
  %ok_zn1 = fcmp oeq float %z_pinf, 0.0
  %ok_zn2 = fcmp oeq float %z_ninf, 0.0
  %ok_z01 = and i1 %ok_zn0, %ok_zn1
  %ok_z = and i1 %ok_z01, %ok_zn2
  %ok_nf = and i1 %ok_nfrc, %ok_z
  %a0 = and i1 %c0, %c1
  %a1 = and i1 %c2, %c3
  %a2 = and i1 %a0, %a1
  %a3 = and i1 %a2, %c4
  %all = and i1 %a3, %ok_nf
  %res = zext i1 %all to i32
  ret i32 %res
fail:
  ret i32 0
}

; 2-face, 2-level quad Ptex (u8, 1ch, clamp border):
;   Level 0: face 0 = 20 (4x4), face 1 = 100 (4x4)
;   Level 1: rfaceid 0 = 40 (2x2), rfaceid 1 = 200 (2x2)
;   EditData: edits face 0 from 4x4 to 2x2 (value 60)
;   Offsets: lv1.leveldatasize @ 148 (i64), lv1.nfaces @ 160 (i32)
@c_ptex_mip_edit = private unnamed_addr constant [243 x i8] c"\50\74\65\78\01\00\00\00\01\00\00\00\00\00\00\00\FF\FF\FF\FF\01\00\02\00\02\00\00\00\28\00\00\00\12\00\00\00\0A\00\00\00\20\00\00\00\00\00\00\00\24\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\23\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\78\9C\63\62\62\60\F8\8F\06\98\B0\88\01\00\4E\E2\1F\E9\78\9C\13\49\01\00\00\8E\00\79\12\00\00\00\00\00\00\00\10\00\00\00\02\00\00\00\12\00\00\00\00\00\00\00\10\00\00\00\02\00\00\00\78\9C\63\64\60\60\60\64\60\60\00\00\00\14\00\03\14\64\78\9C\63\64\60\60\60\64\60\60\00\00\00\14\00\03\28\C8\00\00\00\00\00\00\00\00\00\1E\00\00\00\00\00\00\00\01\01\00\00\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\01\00\00\00\3C\3C", align 4

; 3-face, 1-level quad Ptex with invalid resolutions > 20:
;   face 0: ulog2=25, vlog2=2, flags=0
;   face 1: ulog2=2, vlog2=25, flags=0
;   face 2: ulog2=21, vlog2=2, flags=8 (subface)
@c_ptex_bad_res = private unnamed_addr constant [172 x i8] c"\50\74\65\78\01\00\00\00\01\00\00\00\00\00\00\00\FF\FF\FF\FF\01\00\01\00\03\00\00\00\28\00\00\00\18\00\00\00\0B\00\00\00\10\00\00\00\00\00\00\00\11\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\78\9C\93\64\62\60\F8\8F\06\98\24\31\C5\44\99\18\38\D0\C5\00\5F\F2\30\26\78\9C\E3\12\91\03\00\00\67\00\3D\11\00\00\00\00\00\00\00\0E\00\00\00\03\00\00\00\78\9C\63\64\60\60\60\84\62\00\00\24\00\04\0A\14\1E", align 4

define internal i32 @test_mip_level_caps() nounwind {
entry:
  %h = alloca [112 x i8], align 8
  %buf = alloca [243 x i8], align 4
  %val = alloca float, align 4
  %exp_l0 = fmul float 100.0, f0x3B808081

  ; 1. Negative leveldatasize (-1) in LevelInfo[1] must fail open cleanly.
  call void @llvm.memcpy.p0.p0.i64(ptr %buf, ptr @c_ptex_mip_edit, i64 243, i1 false)
  %sz_p = getelementptr i8, ptr %buf, i64 148
  store i64 -1, ptr %sz_p, align 1
  %o_neg = call i32 @lml_ptex_open_mem(ptr %buf, i64 243, ptr %h)
  call void @lml_ptex_free(ptr %h)

  ; 2. Excess leveldatasize exceeding ld_end must fail open cleanly.
  store i64 999999, ptr %sz_p, align 1
  %o_big = call i32 @lml_ptex_open_mem(ptr %buf, i64 243, ptr %h)
  call void @lml_ptex_free(ptr %h)

  ; 3. lnf == 0 in LevelInfo[1]: must reject level header without OOB and fall back to dyn_red (100/255).
  call void @llvm.memcpy.p0.p0.i64(ptr %buf, ptr @c_ptex_mip_edit, i64 243, i1 false)
  %nf_p = getelementptr i8, ptr %buf, i64 160
  store i32 0, ptr %nf_p, align 1
  %o_z = call i32 @lml_ptex_open_mem(ptr %buf, i64 243, ptr %h)
  %oz_ok = icmp eq i32 %o_z, 1
  br i1 %oz_ok, label %eval_z, label %fail

eval_z:
  store float 0.0, ptr %val, align 4
  %rz = call i32 @lml_ptex_eval_filtered(ptr %h, i32 1, float 0.5, float 0.5, float 0.5, float 0.0, float 0.0, float 0.5, i32 0, i32 1, ptr %val)
  %vz = load float, ptr %val, align 4
  call void @lml_ptex_free(ptr %h)

  ; 4. lnf = 67108864 (> header.nfaces=2): must reject before 1.87 GiB alloc and fall back to dyn_red (100/255).
  store i32 67108864, ptr %nf_p, align 1
  %o_bomb = call i32 @lml_ptex_open_mem(ptr %buf, i64 243, ptr %h)
  %ob_ok = icmp eq i32 %o_bomb, 1
  br i1 %ob_ok, label %eval_bomb, label %fail

eval_bomb:
  store float 0.0, ptr %val, align 4
  %rb = call i32 @lml_ptex_eval_filtered(ptr %h, i32 1, float 0.5, float 0.5, float 0.5, float 0.0, float 0.0, float 0.5, i32 0, i32 1, ptr %val)
  %vb = load float, ptr %val, align 4
  call void @lml_ptex_free(ptr %h)

  %k0 = icmp eq i32 %o_neg, 0
  %k1 = icmp eq i32 %o_big, 0
  %k2 = icmp eq i32 %rz, 1
  %k3 = call i1 @ptex_near(float %vz, float %exp_l0)
  %k4 = icmp eq i32 %rb, 1
  %k5 = call i1 @ptex_near(float %vb, float %exp_l0)
  %a0 = and i1 %k0, %k1
  %a1 = and i1 %k2, %k3
  %a2 = and i1 %k4, %k5
  %a01 = and i1 %a0, %a1
  %all = and i1 %a01, %a2
  %res = zext i1 %all to i32
  ret i32 %res
fail:
  call void @lml_ptex_free(ptr %h)
  ret i32 0
}

define internal i32 @test_bad_res_filtered() nounwind {
entry:
  %h = alloca [112 x i8], align 8
  %out = alloca float, align 4
  %open = call i32 @lml_ptex_open_mem(ptr @c_ptex_bad_res, i64 172, ptr %h)
  %ok = icmp eq i32 %open, 1
  br i1 %ok, label %check, label %fail
check:
  store float 1.0, ptr %out, align 4
  %r0 = call i32 @lml_ptex_eval_filtered(ptr %h, i32 0, float 0.5, float 0.5, float 0.0, float 0.0, float 0.0, float 0.0, i32 0, i32 1, ptr %out)
  %v0 = load float, ptr %out, align 4
  store float 1.0, ptr %out, align 4
  %r1 = call i32 @lml_ptex_eval_filtered(ptr %h, i32 1, float 0.5, float 0.5, float 0.0, float 0.0, float 0.0, float 0.0, i32 0, i32 1, ptr %out)
  %v1 = load float, ptr %out, align 4
  store float 1.0, ptr %out, align 4
  %r2 = call i32 @lml_ptex_eval_filtered(ptr %h, i32 2, float 0.5, float 0.5, float 0.0, float 0.0, float 0.0, float 0.0, i32 0, i32 1, ptr %out)
  %v2 = load float, ptr %out, align 4
  call void @lml_ptex_free(ptr %h)

  %rc01 = or i32 %r0, %r1
  %rc_all = or i32 %rc01, %r2
  %rc_ok = icmp eq i32 %rc_all, 0
  %z0 = fcmp oeq float %v0, 0.0
  %z1 = fcmp oeq float %v1, 0.0
  %z2 = fcmp oeq float %v2, 0.0
  %z01 = and i1 %z0, %z1
  %z_all = and i1 %z01, %z2
  %all = and i1 %rc_ok, %z_all
  %res = zext i1 %all to i32
  ret i32 %res
fail:
  ret i32 0
}

define internal i32 @test_editdata_mip_rfaceids() nounwind {
entry:
  %h = alloca [112 x i8], align 8
  %v0 = alloca float, align 4
  %v1 = alloca float, align 4
  %open = call i32 @lml_ptex_open_mem(ptr @c_ptex_mip_edit, i64 243, ptr %h)
  %ok = icmp eq i32 %open, 1
  br i1 %ok, label %check, label %fail
check:
  ; Face 0 was edited to 2x2 value 60/255; Face 1 is unedited 4x4 whose on-disk
  ; MIP level 1 entry at rfaceids[1]=1 is 200/255 (rfaceids[0]=0 is 40/255).
  %r0 = call i32 @lml_ptex_eval_filtered(ptr %h, i32 0, float 0.5, float 0.5, float 0.0, float 0.0, float 0.0, float 0.0, i32 0, i32 1, ptr %v0)
  %r1 = call i32 @lml_ptex_eval_filtered(ptr %h, i32 1, float 0.5, float 0.5, float 0.5, float 0.0, float 0.0, float 0.5, i32 0, i32 1, ptr %v1)
  %f0 = load float, ptr %v0, align 4
  %f1 = load float, ptr %v1, align 4
  call void @lml_ptex_free(ptr %h)

  %exp0 = fmul float 60.0, f0x3B808081
  %exp1 = fmul float 200.0, f0x3B808081
  %k0 = icmp eq i32 %r0, 1
  %k1 = icmp eq i32 %r1, 1
  %k2 = call i1 @ptex_near(float %f0, float %exp0)
  %k3 = call i1 @ptex_near(float %f1, float %exp1)
  %a0 = and i1 %k0, %k1
  %a1 = and i1 %k2, %k3
  %all = and i1 %a0, %a1
  %res = zext i1 %all to i32
  ret i32 %res
fail:
  ret i32 0
}

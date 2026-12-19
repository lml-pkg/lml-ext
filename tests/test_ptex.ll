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

define dso_local void @test_ptex_all() nounwind {
entry:
  %tiles = call i32 @test_tiles()
  call void @lml_test_record(ptr @t_tiles, i32 %tiles)
  %tri = call i32 @test_tri()
  call void @lml_test_record(ptr @t_tri, i32 %tri)
  %invalid = call i32 @test_invalid()
  call void @lml_test_record(ptr @t_invalid, i32 %invalid)
  ret void
}

; SPDX-License-Identifier: Apache-2.0 (see LICENSES/Apache-2.0.txt)
; Adapted and modified from pbrt-ports/ll/tests/test_io_ext.ll.
; pbrt is Copyright(c) 1998-2020 Matt Pharr, Wenzel Jakob, and Greg Humphreys.

@c_ptex_synth = private unnamed_addr constant [301 x i8] c"\50\74\65\78\01\00\00\00\01\00\00\00\00\00\00\00\FF\FF\FF\FF\02\00\01\00\02\00\00\00\28\00\00\00\12\00\00\00\0C\00\00\00\10\00\00\00\00\00\00\00\5D\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\02\00\00\00\01\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\32\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\78\9C\63\62\62\60\F8\8F\06\98\B0\88\01\00\4E\E2\1F\E9\78\9C\63\64\8C\8A\07\00\01\1E\00\BC\5D\00\00\00\00\00\00\00\10\00\00\00\02\00\00\00\78\9C\E3\66\60\68\70\62\60\38\00\00\04\A8\01\8E\78\9C\63\64\C0\0F\00\00\40\00\02\01\01\18\00\00\00\78\9C\63\62\60\60\10\60\60\70\10\60\60\68\60\62\60\60\00\00\06\38\00\E5\14\28\78\9C\33\B2\71\0B\98\B6\60\D5\16\00\0C\B0\03\99\78\9C\E3\12\11\11\91\13\11\11\01\00\02\B0\00\A1\C8\64\00\00\00\00\00\00\00\00\00\2D\00\00\00\00\00\00\00\02\02\00\00\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\FF\0F\00\00\80\80\7F\78\9C\63\10\44\05\0C\EF\51\01\00\88\10\0F\01", align 4
@c_ptex_tri = private unnamed_addr constant [169 x i8] c"\50\74\65\78\01\00\00\00\00\00\00\00\02\00\00\00\FF\FF\FF\FF\01\00\01\00\01\00\00\00\28\00\00\00\0E\00\00\00\0A\00\00\00\10\00\00\00\00\00\00\00\19\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\78\9C\63\62\62\60\F8\8F\06\00\87\DA\0F\F5\78\9C\63\B0\00\00\00\3A\00\39\19\00\00\00\00\00\00\00\0C\00\00\00\01\00\00\00\78\9C\E3\65\60\70\00\00\00\78\00\4E\78\9C\63\B0\60\C0\07\AD\00\38\22\03\83", align 4
@c_ptex_cap_ch = private unnamed_addr constant [104 x i8] c"\50\74\65\78\01\00\00\00\01\00\00\00\02\00\00\00\FF\FF\FF\FF\41\00\01\00\01\00\00\00\28\00\00\00\10\00\00\00\10\00\00\00\10\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00\00", align 4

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
  %exp = fmul float 70.0, 0x3F70101020000000
  %tile = fcmp oeq float %w, %exp
  %t = call i32 @lml_ptex_eval_bilinear(ptr %h, i32 1, float 1.125, float 0.125, i32 1, i32 1, ptr %p)
  %x = load float, ptr %p, align 4
  %expect = fmul float 40.0, 0x3F70101020000000
  %periodic = fcmp oeq float %x, %expect
  %u = call i32 @lml_ptex_eval_filtered(ptr %h, i32 0, float 0.5, float 0.5, float 1.0, float 0.0, float 0.0, float 1.0, i32 0, i32 1, ptr %p)
  %y = load float, ptr %p, align 4
  %average = fmul float 128.0, 0x3F70101020000000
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

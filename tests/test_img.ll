; tests/test_img.ll -- Portable Zero-CRT unit tests for lml-ext/img
; (PNG, QOI, PFM, Radiance HDR encode -> magic-detect decode roundtrips & guards).

%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }

declare void @lml_test_record(ptr, i32)
declare void @lml_free(ptr)
declare i32 @lml_img_init(ptr, i32, i32, i32, i32, i32)
declare void @lml_img_free(ptr)
declare float @lml_img_get_channel(ptr, i32, i32, i32, i32)
declare void @lml_img_set_channel(ptr, i32, i32, i32, float)
declare i32 @lml_img_decode(ptr, i64, ptr)
declare i32 @lml_img_encode(ptr, i32, ptr, ptr)
declare float @llvm.fabs.f32(float)

@t_img_png = private unnamed_addr constant [21 x i8] c"img/png_roundtrip_ok\00", align 1
@t_img_qoi = private unnamed_addr constant [21 x i8] c"img/qoi_roundtrip_ok\00", align 1
@t_img_pfm_hdr = private unnamed_addr constant [25 x i8] c"img/pfm_hdr_roundtrip_ok\00", align 1
@t_img_guard = private unnamed_addr constant [23 x i8] c"img/invalid_and_bounds\00", align 1
@s_bad_magic = private unnamed_addr constant [8 x i8] c"NOTIMG!\00", align 1

define internal i1 @img_near(float %a, float %b, float %tol) nounwind {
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
  ; Pixel (0,0) = (0.75, 0.25, 0.5), Pixel (3,2) = (0.125, 0.875, 0.25)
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

define dso_local void @test_img_all() nounwind {
entry:
  ; PNG (8-bit sRGB quantizes within ~0.015 linear)
  %rp = call i32 @check_roundtrip(i32 0, float 0x3F947AE140000000) ; 0.02
  call void @lml_test_record(ptr @t_img_png, i32 %rp)

  ; QOI (8-bit sRGB quantizes within ~0.015 linear)
  %rq = call i32 @check_roundtrip(i32 1, float 0x3F947AE140000000) ; 0.02
  call void @lml_test_record(ptr @t_img_qoi, i32 %rq)

  ; PFM (exact float) + Radiance HDR (RGBE ~1% mantissa)
  %rpf = call i32 @check_roundtrip(i32 2, float 0x3EE4F8B580000000) ; 1e-5
  %rhd = call i32 @check_roundtrip(i32 3, float 0x3F947AE140000000) ; 0.02
  %ph_ok = and i32 %rpf, %rhd
  call void @lml_test_record(ptr @t_img_pfm_hdr, i32 %ph_ok)

  ; Invalid input & negative dimensions must fail cleanly
  %im = alloca %struct.LmlImage, align 8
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
  ret void
}

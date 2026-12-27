; lml-ext/imgproc (mipmap_f64.ll) -- Native FP64 image bilinear, MIPMap
; (Point, Bilinear, Trilinear, EWA) filtering over LmlImage texel storage,
; and native FP64 ACES filmic fit. No narrowing conversion to float is performed.

%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }
%struct.LmlMIPMap = type { i32, i32, i32, float, ptr }

; Binary64 EWA Gaussian weight LUT: exp(-2.0 * (i / 127.0)) - exp(-2.0), i = 0..126; LUT[127] = 0.0.
@g_ewa_weights_f64 = private unnamed_addr constant [128 x double] [
  double f0x3FEBAB5557101F8D, double f0x3FEB2B560311B9DA, double f0x3FEAAD56A9B34AF1, double f0x3FEA314F4B1512F4,
  double f0x3FE9B7380756A604, double f0x3FE93F091E16EF9F, double f0x3FE8C8BAEDF635E8, double f0x3FE85445F41A14E8,
  double f0x3FE7E1A2CBB369D8, double f0x3FE770CA2D8626BE, double f0x3FE701B4EF7306B7, double f0x3FE6945C04031B72,
  double f0x3FE628B879F52C6E, double f0x3FE5BEC37BCCE0BC, double f0x3FE556764F63AC15, double f0x3FE4EFCA557B7838,
  double f0x3FE48AB9095303A7, double f0x3FE4273C003BEEDE, double f0x3FE3C54CE932715D, double f0x3FE364E58C76AFCE,
  double f0x3FE305FFCB27ACDF, double f0x3FE2A8959EDFCE4B, double f0x3FE24CA11952EFD6, double f0x3FE1F21C63EDFDF2,
  double f0x3FE19901BF7811FF, double f0x3FE1414B83B50A10, double f0x3FE0EAF41F09965B, double f0x3FE095F61620B665,
  double f0x3FE0424C0392A03D, double f0x3FDFDFE12F1A1834, double f0x3FDF3DBD2EF9BD84, double f0x3FDE9E21BB725AA0,
  double f0x3FDE0104B25F29BC, double f0x3FDD665C1A23C1AC, double f0x3FDCCE1E2109F54A, double f0x3FDC38411CA23B60,
  double f0x3FDBA4BB892694E4, double f0x3FDB138408DFE7A6, double f0x3FDA8491638DC384, double f0x3FD9F7DA85D08894,
  double f0x3FD96D568095E49A, double f0x3FD8E4FC88879EA4, double f0x3FD85EC3F57CA75A, double f0x3FD7DAA441EC6520,
  double f0x3FD758950A6432EC, double f0x3FD6D88E0CFF0933, double f0x3FD65A8728DF4824, double f0x3FD5DE785DAA9AC0,
  double f0x3FD56459CB07EA57, double f0x3FD4EC23B01F5A3D, double f0x3FD475CE6B1C438D, double f0x3FD4015278B128F8,
  double f0x3FD38EA8739D9AC1, double f0x3FD31DC91436032A, double f0x3FD2AEAD2FED53A8, double f0x3FD2414DB8E08B69,
  double f0x3FD1D5A3BD640FB1, double f0x3FD16BA86792CEDB, double f0x3FD10354FCDF26CC, double f0x3FD09CA2DDA587C7,
  double f0x3FD0378B84C0CCB1, double f0x3FCFA8110E4083F4, double f0x3FCEE42726BEA8BC, double f0x3FCE234CE2BDC1E4,
  double f0x3FCD657603C03FD2, double f0x3FCCAA967C424758, double f0x3FCBF2A26EF5CBEC, double f0x3FCB3D8E2E01B96E,
  double f0x3FCA8B4E3A44214A, double f0x3FC9DBD742975EDC, double f0x3FC92F1E231A273C, double f0x3FC88517E47A78CA,
  double f0x3FC7DDB9BB435EFE, double f0x3FC738F9072D7F1A, double f0x3FC696CB527262AC, double f0x3FC5F726512274E4,
  double f0x3FC559FFE07DA7EC, double f0x3FC4BF4E064EB7AE, double f0x3FC42706F048FF7C, double f0x3FC39120F368D874,
  double f0x3FC2FD928B567658, double f0x3FC26C5259CB38F0, double f0x3FC1DD5725F9682E, double f0x3FC15097DBF6514E,
  double f0x3FC0C60B8C26BB8E, double f0x3FC03DA96AADAB08, double f0x3FBF6ED19DBAD0F8, double f0x3FBE6682655589F8,
  double f0x3FBD625464452108, double f0x3FBC623715C2756E, double f0x3FBB661A37192A28, double f0x3FBA6DEDC69F5C42,
  double f0x3FB979A202B17A46, double f0x3FB8892768B22C5A, double f0x3FB79C6EB40E3CA0, double f0x3FB6B368DD447000,
  double f0x3FB5CE0718F13F82, double f0x3FB4EC3AD6DE62CA, double f0x3FB40DF5C1161C54, double f0x3FB33329BAFA3880,
  double f0x3FB25BC8E05EB0A0, double f0x3FB187C584A7E384, double f0x3FB0B71231EC54F2, double f0x3FAFD3435033CC90,
  double f0x3FAE3ECDB83CF454, double f0x3FACB0A9EE27EB28, double f0x3FAB28BEAADF21D0, double f0x3FA9A6F30C68D774,
  double f0x3FA82B2E9452AC74, double f0x3FA6B55926238718, double f0x3FA5455B05D3B06C, double f0x3FA3DB1CD64B10BC,
  double f0x3FA2768797E57328, double f0x3FA11784A6FCB800, double f0x3F9F7BFB74F1BCC0, double f0x3F9CD3B9C4CB9B40,
  double f0x3F9A36190D1D8F20, double f0x3F97A2EECA3ED9C8, double f0x3F951A1122947B20, double f0x3F929B56E3E8FE10,
  double f0x3F90269780CEE5E8, double f0x3F8B77561C1B23D0, double f0x3F86B4D48030DAA0, double f0x3F82055CD12084F0,
  double f0x3F7AD145CF3A2240, double f0x3F71BCB799EA1180, double f0x3F6198F6D940A080, double f0x0000000000000000
]

declare double @llvm.fabs.f64(double)
declare double @llvm.maxnum.f64(double, double)
declare double @llvm.sqrt.f64(double)
declare double @llvm.fmuladd.f64(double, double, double)
declare i1 @llvm.is.fpclass.f64(double, i32)

declare double @lml_floor(double) nounwind memory(none)
declare double @lml_ceil(double) nounwind memory(none)
declare double @lml_log2(double) nounwind memory(none)
declare double @lml_dclamp(double, double, double) memory(none)

declare i32 @lml_img_validate(ptr captures(address_is_null)) nounwind memory(argmem: read)
declare <4 x float> @lml_img_get_channels_rgba(ptr, i32, i32, i32) nounwind memory(read)

; Reduce finite double UV coordinates so large Repeat/Clamp offsets (e.g., udelta=1e6)
; retain full fractional precision and avoid i32 overflow.
define internal double @wrap_uv_f64(double %x, i32 %wrap, i1 %clamp_unit) nounwind memory(none) alwaysinline {
entry:
  %finite = call i1 @llvm.is.fpclass.f64(double %x, i32 504)
  br i1 %finite, label %dispatch, label %pass
dispatch:
  %is_rep = icmp eq i32 %wrap, 2
  br i1 %is_rep, label %do_repeat, label %chk_clamp
do_repeat:
  %fl = call double @lml_floor(double %x)
  %frac = fsub double %x, %fl
  ret double %frac
chk_clamp:
  %is_clamp = icmp eq i32 %wrap, 1
  br i1 %is_clamp, label %do_clamp, label %pass
do_clamp:
  %lo = select i1 %clamp_unit, double 0.0, double -2.0
  %hi = select i1 %clamp_unit, double 1.0, double 3.0
  %cl = call double @lml_dclamp(double %x, double %lo, double %hi)
  ret double %cl
pass:
  ret double %x
}

define internal <4 x double> @texel_rgba_f64(ptr %img, i32 %x, i32 %y, i32 %wrap) nounwind memory(read) alwaysinline {
entry:
  %pf = call <4 x float> @lml_img_get_channels_rgba(ptr %img, i32 %x, i32 %y, i32 %wrap)
  %pd = fpext <4 x float> %pf to <4 x double>
  ret <4 x double> %pd
}

define internal <4 x double> @scale_rgba_f64(<4 x double> %v, double %w) nounwind memory(none) alwaysinline {
entry:
  %s = insertelement <4 x double> poison, double %w, i32 0
  %scale = shufflevector <4 x double> %s, <4 x double> poison, <4 x i32> zeroinitializer
  %r = fmul <4 x double> %v, %scale
  ret <4 x double> %r
}

define internal <4 x double> @lerp_rgba_f64(double %t, <4 x double> %a, <4 x double> %b) nounwind memory(none) alwaysinline {
entry:
  %s = fsub double 1.0, %t
  %p = call <4 x double> @scale_rgba_f64(<4 x double> %a, double %s)
  %q = call <4 x double> @scale_rgba_f64(<4 x double> %b, double %t)
  %r = fadd <4 x double> %p, %q
  ret <4 x double> %r
}

define internal { double, double, double } @rgb_from_rgba_f64(<4 x double> %v) nounwind memory(none) alwaysinline {
entry:
  %r = extractelement <4 x double> %v, i32 0
  %g = extractelement <4 x double> %v, i32 1
  %b = extractelement <4 x double> %v, i32 2
  %t0 = insertvalue { double, double, double } poison, double %r, 0
  %t1 = insertvalue { double, double, double } %t0, double %g, 1
  %t2 = insertvalue { double, double, double } %t1, double %b, 2
  ret { double, double, double } %t2
}

define internal i1 @texel_index_in_range_f64(double %x) nounwind memory(none) alwaysinline {
entry:
  %a = call double @llvm.fabs.f64(double %x)
  %ok = fcmp olt double %a, 2147483648.0
  ret i1 %ok
}

define internal i32 @round_texel_index_f64(double %x) nounwind memory(none) alwaysinline {
entry:
  %i = fptosi double %x to i32
  %f = sitofp i32 %i to double
  %d = fsub double %x, %f
  %neg = fcmp ole double %d, -0.5
  %pos = fcmp oge double %d, 0.5
  %dec = sext i1 %neg to i32
  %inc = zext i1 %pos to i32
  %offset = add i32 %inc, %dec
  %r = add i32 %i, %offset
  ret i32 %r
}

define internal <4 x double> @bilerp_rgba_f64(ptr captures(address_is_null) %img, double %u_in, double %v_in, i32 %wrap) nounwind memory(read) {
entry:
  %valid = call i32 @lml_img_validate(ptr %img)
  %ok_v = icmp ne i32 %valid, 0
  br i1 %ok_v, label %coords, label %zero
coords:
  %u = call double @wrap_uv_f64(double %u_in, i32 %wrap, i1 true)
  %v = call double @wrap_uv_f64(double %v_in, i32 %wrap, i1 true)
  %w = load i32, ptr %img, align 4
  %hp = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %h = load i32, ptr %hp, align 4
  %wd = sitofp i32 %w to double
  %hd = sitofp i32 %h to double
  %su = fmul double %u, %wd
  %sv = fmul double %v, %hd
  %x = fsub double %su, 0.5
  %y = fsub double %sv, 0.5
  %xok = call i1 @texel_index_in_range_f64(double %x)
  %yok = call i1 @texel_index_in_range_f64(double %y)
  %ok = and i1 %xok, %yok
  br i1 %ok, label %read, label %zero
read:
  %xi = call double @lml_floor(double %x)
  %yi = call double @lml_floor(double %y)
  %x0 = fptosi double %xi to i32
  %y0 = fptosi double %yi to i32
  %x1 = add i32 %x0, 1
  %y1 = add i32 %y0, 1
  %dx = fsub double %x, %xi
  %dy = fsub double %y, %yi
  %mx = fsub double 1.0, %dx
  %my = fsub double 1.0, %dy
  %p0 = call <4 x double> @texel_rgba_f64(ptr %img, i32 %x0, i32 %y0, i32 %wrap)
  %w0 = fmul double %mx, %my
  %v0 = call <4 x double> @scale_rgba_f64(<4 x double> %p0, double %w0)
  %p1 = call <4 x double> @texel_rgba_f64(ptr %img, i32 %x1, i32 %y0, i32 %wrap)
  %w1 = fmul double %dx, %my
  %v1 = call <4 x double> @scale_rgba_f64(<4 x double> %p1, double %w1)
  %p2 = call <4 x double> @texel_rgba_f64(ptr %img, i32 %x0, i32 %y1, i32 %wrap)
  %w2 = fmul double %mx, %dy
  %v2 = call <4 x double> @scale_rgba_f64(<4 x double> %p2, double %w2)
  %p3 = call <4 x double> @texel_rgba_f64(ptr %img, i32 %x1, i32 %y1, i32 %wrap)
  %w3 = fmul double %dx, %dy
  %v3 = call <4 x double> @scale_rgba_f64(<4 x double> %p3, double %w3)
  %ab = fadd <4 x double> %v0, %v1
  %abc = fadd <4 x double> %ab, %v2
  %abcd = fadd <4 x double> %abc, %v3
  ret <4 x double> %abcd
zero:
  ret <4 x double> zeroinitializer
}

define internal <4 x double> @mip_bilerp_f64(ptr %img, double %u, double %v, i32 %wrap, i1 %scalar) nounwind memory(read) {
entry:
  %p = call <4 x double> @bilerp_rgba_f64(ptr %img, double %u, double %v, i32 %wrap)
  br i1 %scalar, label %select, label %rgb
rgb:
  ret <4 x double> %p
select:
  %cp = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 2
  %n = load i32, ptr %cp, align 4
  %r = extractelement <4 x double> %p, i32 0
  %g = extractelement <4 x double> %p, i32 1
  %b = extractelement <4 x double> %p, i32 2
  %a = extractelement <4 x double> %p, i32 3
  %rg = fadd double %r, %g
  %rgb_sum = fadd double %rg, %b
  %avg = fdiv double %rgb_sum, 3.0
  %avg2 = fmul double %rg, 0.5
  %one = icmp eq i32 %n, 1
  %two = icmp eq i32 %n, 2
  %four = icmp eq i32 %n, 4
  %color = select i1 %four, double %a, double %avg
  %multi = select i1 %two, double %avg2, double %color
  %ch = select i1 %one, double %r, double %multi
  %s = insertelement <4 x double> zeroinitializer, double %ch, i32 0
  ret <4 x double> %s
}

define internal <4 x double> @ewa_level_f64(ptr %img, i32 %wrap, double %u, double %v, double %ux, double %vx, double %uy, double %vy) nounwind memory(read) {
entry:
  %w = load i32, ptr %img, align 4
  %hp = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %h = load i32, ptr %hp, align 4
  %wd = sitofp i32 %w to double
  %hd = sitofp i32 %h to double
  %sx = fmul double %u, %wd
  %ty = fmul double %v, %hd
  %s = fsub double %sx, 0.5
  %t = fsub double %ty, 0.5
  %x0 = fmul double %ux, %wd
  %y0 = fmul double %vx, %hd
  %x1 = fmul double %uy, %wd
  %y1 = fmul double %vy, %hd
  %yy0 = fmul double %y0, %y0
  %yy1 = fmul double %y1, %y1
  %yy = fadd double %yy0, %yy1
  %a0 = fadd double %yy, 1.0
  %xy0 = fmul double %x0, %y0
  %xy1 = fmul double %x1, %y1
  %xy = fadd double %xy0, %xy1
  %b0 = fmul double -2.0, %xy
  %xx0 = fmul double %x0, %x0
  %xx1 = fmul double %x1, %x1
  %xx = fadd double %xx0, %xx1
  %c0 = fadd double %xx, 1.0
  %ac = fmul double %a0, %c0
  %bb = fmul double %b0, %b0
  %q = fmul double %bb, 0.25
  %f = fsub double %ac, %q
  %inv = fdiv double 1.0, %f
  %a = fmul double %a0, %inv
  %b = fmul double %b0, %inv
  %c = fmul double %c0, %inv
  %b2 = fmul double %b, %b
  %fa = fmul double 4.0, %a
  %fac = fmul double %fa, %c
  %det = fsub double %fac, %b2
  %id = fdiv double 1.0, %det
  %sd0 = fmul double %det, %c
  %td0 = fmul double %a, %det
  %sd = call double @llvm.maxnum.f64(double %sd0, double 0.0)
  %td = call double @llvm.maxnum.f64(double %td0, double 0.0)
  %sr = call double @llvm.sqrt.f64(double %sd)
  %tr = call double @llvm.sqrt.f64(double %td)
  %diam = fmul double 2.0, %id
  %ds = fmul double %diam, %sr
  %dt = fmul double %diam, %tr
  %sl = fsub double %s, %ds
  %sh = fadd double %s, %ds
  %tl = fsub double %t, %dt
  %th = fadd double %t, %dt
  %ok0 = call i1 @texel_index_in_range_f64(double %sl)
  %ok1 = call i1 @texel_index_in_range_f64(double %sh)
  %ok2 = call i1 @texel_index_in_range_f64(double %tl)
  %ok3 = call i1 @texel_index_in_range_f64(double %th)
  %oks = and i1 %ok0, %ok1
  %okt = and i1 %ok2, %ok3
  %ok = and i1 %oks, %okt
  br i1 %ok, label %bounds, label %fallback
bounds:
  %sf0 = call double @lml_ceil(double %sl)
  %sf1 = call double @lml_floor(double %sh)
  %tf0 = call double @lml_ceil(double %tl)
  %tf1 = call double @lml_floor(double %th)
  %s0 = fptosi double %sf0 to i32
  %s1 = fptosi double %sf1 to i32
  %t0 = fptosi double %tf0 to i32
  %t1 = fptosi double %tf1 to i32
  %hasx = icmp sle i32 %s0, %s1
  %hasy = icmp sle i32 %t0, %t1
  %scan = and i1 %hasx, %hasy
  br i1 %scan, label %row, label %fallback
row:
  %j = phi i32 [ %t0, %bounds ], [ %jn, %next ]
  %row_sum = phi <4 x double> [ zeroinitializer, %bounds ], [ %sum1, %next ]
  %row_w = phi double [ 0.0, %bounds ], [ %w1, %next ]
  %jd = sitofp i32 %j to double
  %tt = fsub double %jd, %t
  %tt2 = fmul double %tt, %tt
  %ctt = fmul double %c, %tt2
  br label %col
col:
  %i = phi i32 [ %s0, %row ], [ %in, %advance ]
  %sum = phi <4 x double> [ %row_sum, %row ], [ %sum1, %advance ]
  %wt = phi double [ %row_w, %row ], [ %w1, %advance ]
  %idb = sitofp i32 %i to double
  %ss = fsub double %idb, %s
  %ss2 = fmul double %ss, %ss
  %ass = fmul double %a, %ss2
  %bs = fmul double %b, %ss
  %bst = fmul double %bs, %tt
  %ab = fadd double %ass, %bst
  %r2 = fadd double %ab, %ctt
  %inside = fcmp olt double %r2, 1.0
  br i1 %inside, label %sample, label %advance
sample:
  %safe = call double @llvm.maxnum.f64(double %r2, double 0.0)
  %index = fmul double %safe, 128.0
  %ix0 = fptoui double %index to i32
  %ix_hi = icmp ugt i32 %ix0, 127
  %ix = select i1 %ix_hi, i32 127, i32 %ix0
  %addr = getelementptr [128 x double], ptr @g_ewa_weights_f64, i64 0, i32 %ix
  %weight = load double, ptr %addr, align 8
  %rgba = call <4 x double> @texel_rgba_f64(ptr %img, i32 %i, i32 %j, i32 %wrap)
  %term = call <4 x double> @scale_rgba_f64(<4 x double> %rgba, double %weight)
  %added = fadd <4 x double> %sum, %term
  %wadd = fadd double %wt, %weight
  br label %advance
advance:
  %sum1 = phi <4 x double> [ %sum, %col ], [ %added, %sample ]
  %w1 = phi double [ %wt, %col ], [ %wadd, %sample ]
  %in = add i32 %i, 1
  %morex = icmp sle i32 %in, %s1
  br i1 %morex, label %col, label %next
next:
  %jn = add i32 %j, 1
  %morey = icmp sle i32 %jn, %t1
  br i1 %morey, label %row, label %finish
finish:
  %positive = fcmp ogt double %w1, 0.0
  br i1 %positive, label %normalize, label %fallback
normalize:
  %den = insertelement <4 x double> poison, double %w1, i32 0
  %all = shufflevector <4 x double> %den, <4 x double> poison, <4 x i32> zeroinitializer
  %r = fdiv <4 x double> %sum1, %all
  ret <4 x double> %r
fallback:
  %linear = call <4 x double> @bilerp_rgba_f64(ptr %img, double %u, double %v, i32 %wrap)
  ret <4 x double> %linear
}

define internal <4 x double> @mipmap_filter_f64(ptr captures(address_is_null) %mm, double %u_in, double %v_in, double %sx, double %tx, double %sy, double %ty, i1 %scalar, i1 %force_ewa) nounwind memory(read) {
entry:
  ; The coarsest-level shortcut fetches a texel without inspecting UV again.
  %present = icmp ne ptr %mm, null
  %u_ok = call i1 @llvm.is.fpclass.f64(double %u_in, i32 504)
  %v_ok = call i1 @llvm.is.fpclass.f64(double %v_in, i32 504)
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
  %wp = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 1
  %wrap = load i32, ptr %wp, align 4
  %u = call double @wrap_uv_f64(double %u_in, i32 %wrap, i1 false)
  %v = call double @wrap_uv_f64(double %v_in, i32 %wrap, i1 false)
  %last = sub i32 %n, 1
  %top = getelementptr %struct.LmlImage, ptr %levels, i32 %last
  %lastd = sitofp i32 %last to double
  %mp = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 2
  %mode = load i32, ptr %mp, align 4
  %ewa = icmp eq i32 %mode, 3
  %use_ewa = or i1 %force_ewa, %ewa
  br i1 %use_ewa, label %axes, label %isotropic
isotropic:
  %sx_abs = call double @llvm.fabs.f64(double %sx)
  %tx_abs = call double @llvm.fabs.f64(double %tx)
  %sy_abs = call double @llvm.fabs.f64(double %sy)
  %ty_abs = call double @llvm.fabs.f64(double %ty)
  %x = call double @llvm.maxnum.f64(double %sx_abs, double %tx_abs)
  %y = call double @llvm.maxnum.f64(double %sy_abs, double %ty_abs)
  %size = call double @llvm.maxnum.f64(double %x, double %y)
  %span = fmul double %size, 2.0
  %width = call double @llvm.maxnum.f64(double %span, double 1.0e-8)
  %lg = call double @lml_log2(double %width)
  %lod = fadd double %lg, %lastd
  %terminal = fcmp uge double %lod, %lastd
  br i1 %terminal, label %coarse, label %select
select:
  %nonneg = call double @llvm.maxnum.f64(double %lod, double 0.0)
  %i = fptosi double %nonneg to i32
  %img = getelementptr %struct.LmlImage, ptr %levels, i32 %i
  %point = icmp eq i32 %mode, 0
  br i1 %point, label %nearest, label %bilerp
nearest:
  %w = load i32, ptr %img, align 4
  %hp = getelementptr %struct.LmlImage, ptr %img, i64 0, i32 1
  %h = load i32, ptr %hp, align 4
  %wd = sitofp i32 %w to double
  %hd = sitofp i32 %h to double
  %su = fmul double %u, %wd
  %sv = fmul double %v, %hd
  %stx = fsub double %su, 0.5
  %sty = fsub double %sv, 0.5
  %xok = call i1 @texel_index_in_range_f64(double %stx)
  %yok = call i1 @texel_index_in_range_f64(double %sty)
  %ok = and i1 %xok, %yok
  br i1 %ok, label %texel, label %zero
texel:
  %xi = call i32 @round_texel_index_f64(double %stx)
  %yi = call i32 @round_texel_index_f64(double %sty)
  %px = call <4 x double> @texel_rgba_f64(ptr %img, i32 %xi, i32 %yi, i32 %wrap)
  ret <4 x double> %px
bilerp:
  %a = call <4 x double> @mip_bilerp_f64(ptr %img, double %u, double %v, i32 %wrap, i1 %scalar)
  %tri = icmp eq i32 %mode, 2
  %higher = icmp ne i32 %i, 0
  %blend = and i1 %tri, %higher
  br i1 %blend, label %trilinear, label %single
single:
  ret <4 x double> %a
trilinear:
  %next = getelementptr %struct.LmlImage, ptr %img, i64 1
  %b = call <4 x double> @mip_bilerp_f64(ptr %next, double %u, double %v, i32 %wrap, i1 %scalar)
  %base = sitofp i32 %i to double
  %delta = fsub double %lod, %base
  %result = call <4 x double> @lerp_rgba_f64(double %delta, <4 x double> %a, <4 x double> %b)
  ret <4 x double> %result
axes:
  %xx = fmul double %sx, %sx
  %xy = fmul double %tx, %tx
  %yx = fmul double %sy, %sy
  %yy = fmul double %ty, %ty
  %len0 = fadd double %xx, %xy
  %len1 = fadd double %yx, %yy
  %swap = fcmp olt double %len0, %len1
  %long = select i1 %swap, double %len1, double %len0
  %short = select i1 %swap, double %len0, double %len1
  %major = call double @llvm.sqrt.f64(double %long)
  %minor = call double @llvm.sqrt.f64(double %short)
  %nonzero = fcmp ogt double %minor, 0.0
  br i1 %nonzero, label %aniso, label %fine
aniso:
  %sx0 = select i1 %swap, double %sy, double %sx
  %tx0 = select i1 %swap, double %ty, double %tx
  %sx1 = select i1 %swap, double %sx, double %sy
  %tx1 = select i1 %swap, double %tx, double %ty
  %ap = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 3
  %anf = load float, ptr %ap, align 4
  %an = fpext float %anf to double
  %aniso_limit = call double @llvm.maxnum.f64(double %an, double 1.0)
  %limit = fmul double %minor, %aniso_limit
  %adjust = fcmp olt double %limit, %major
  %ratio = fdiv double %major, %limit
  %scale = select i1 %adjust, double %ratio, double 1.0
  %sx2 = fmul double %sx1, %scale
  %tx2 = fmul double %tx1, %scale
  %radius = fmul double %minor, %scale
  %lg_e = call double @lml_log2(double %radius)
  %level = fadd double %lg_e, %lastd
  %lod_ewa = call double @llvm.maxnum.f64(double %level, double 0.0)
  %nd = sitofp i32 %n to double
  %inside = fcmp olt double %lod_ewa, %nd
  br i1 %inside, label %lower, label %coarse
lower:
  %lo = fptosi double %lod_ewa to i32
  %level0 = getelementptr %struct.LmlImage, ptr %levels, i32 %lo
  %e0 = call <4 x double> @ewa_level_f64(ptr %level0, i32 %wrap, double %u, double %v, double %sx0, double %tx0, double %sx2, double %tx2)
  %at_last = icmp eq i32 %lo, %last
  br i1 %at_last, label %terminal_ewa, label %upper
terminal_ewa:
  %e_top = call <4 x double> @texel_rgba_f64(ptr %top, i32 0, i32 0, i32 %wrap)
  br label %weighted
upper:
  %level1 = getelementptr %struct.LmlImage, ptr %level0, i64 1
  %e_hi = call <4 x double> @ewa_level_f64(ptr %level1, i32 %wrap, double %u, double %v, double %sx0, double %tx0, double %sx2, double %tx2)
  br label %weighted
weighted:
  %e1 = phi <4 x double> [ %e_top, %terminal_ewa ], [ %e_hi, %upper ]
  %lod_base = sitofp i32 %lo to double
  %t = fsub double %lod_ewa, %lod_base
  %filtered = call <4 x double> @lerp_rgba_f64(double %t, <4 x double> %e0, <4 x double> %e1)
  ret <4 x double> %filtered
fine:
  %first = call <4 x double> @mip_bilerp_f64(ptr %levels, double %u, double %v, i32 %wrap, i1 %scalar)
  ret <4 x double> %first
coarse:
  %last_px = call <4 x double> @texel_rgba_f64(ptr %top, i32 0, i32 0, i32 %wrap)
  ret <4 x double> %last_px
zero:
  ret <4 x double> zeroinitializer
}

; API: FP64: Bilinearly sample one image channel accepting and returning double coordinates and values.
define dso_local double @lml_img_bilerp_channel_f64(ptr captures(address_is_null) %img, double %u, double %v, i32 %c, i32 %wrap) nounwind memory(read) {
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
  %p = call <4 x double> @bilerp_rgba_f64(ptr %img, double %u, double %v, i32 %wrap)
  %s = extractelement <4 x double> %p, i32 %c
  ret double %s
zero:
  ret double 0.0
}

; API: FP64: Bilinearly sample RGB channels accepting and returning double coordinates and values.
define dso_local { double, double, double } @lml_img_bilerp_rgb_f64(ptr captures(address_is_null) %img, double %u, double %v, i32 %wrap) nounwind memory(read) {
entry:
  %p = call <4 x double> @bilerp_rgba_f64(ptr %img, double %u, double %v, i32 %wrap)
  %rgb = call { double, double, double } @rgb_from_rgba_f64(<4 x double> %p)
  ret { double, double, double } %rgb
}

; API: FP64: Lookup filtered RGB from a live MIPMap accepting and returning double values.
define dso_local { double, double, double } @lml_mipmap_lookup_rgb_f64(ptr captures(address_is_null) %mm, double %u, double %v, double %sx, double %tx, double %sy, double %ty) nounwind memory(read) {
entry:
  %p = call <4 x double> @mipmap_filter_f64(ptr %mm, double %u, double %v, double %sx, double %tx, double %sy, double %ty, i1 false, i1 false)
  %rgb = call { double, double, double } @rgb_from_rgba_f64(<4 x double> %p)
  ret { double, double, double } %rgb
}

; API: FP64: Lookup EWA-filtered RGB from a live MIPMap accepting and returning double values.
define dso_local { double, double, double } @lml_mipmap_lookup_ewa_f64(ptr captures(address_is_null) %mm, double %u, double %v, double %sx, double %tx, double %sy, double %ty) nounwind memory(read) {
entry:
  %p = call <4 x double> @mipmap_filter_f64(ptr %mm, double %u, double %v, double %sx, double %tx, double %sy, double %ty, i1 false, i1 true)
  %rgb = call { double, double, double } @rgb_from_rgba_f64(<4 x double> %p)
  ret { double, double, double } %rgb
}

; API: FP64: Lookup a filtered scalar channel from a live MIPMap accepting and returning doubles.
define dso_local double @lml_mipmap_lookup_scalar_f64(ptr captures(address_is_null) %mm, double %u, double %v, double %sx, double %tx, double %sy, double %ty) nounwind memory(read) {
entry:
  %p = call <4 x double> @mipmap_filter_f64(ptr %mm, double %u, double %v, double %sx, double %tx, double %sy, double %ty, i1 true, i1 false)
  %v0 = extractelement <4 x double> %p, i32 0
  ret double %v0
}

; API: FP64: Apply the Narkowicz ACES filmic scalar curve in double precision.
define dso_local double @lml_aces_filmic_fit_f64(double %x) nounwind memory(none) {
entry:
  %le0 = fcmp ule double %x, 0.0
  br i1 %le0, label %ret0, label %chk_hi
ret0:
  ret double 0.0
chk_hi:
  %ge_hi = fcmp oge double %x, 1024.0
  br i1 %ge_hi, label %ret1, label %calc
ret1:
  ret double 1.0
calc:
  %axb = call double @llvm.fmuladd.f64(double 2.51, double %x, double 0.03)
  %num = fmul double %x, %axb
  %cxd = call double @llvm.fmuladd.f64(double 2.43, double %x, double 0.59)
  %den = call double @llvm.fmuladd.f64(double %x, double %cxd, double 0.14)
  %q = fdiv double %num, %den
  %r = call double @lml_dclamp(double %q, double 0.0, double 1.0)
  ret double %r
}

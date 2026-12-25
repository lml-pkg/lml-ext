; SPDX-License-Identifier: Apache-2.0 (see LICENSES/Apache-2.0.txt)
; Adapted and modified from pbrt-ports/ll/lib/io/image.ll.
; pbrt is Copyright(c) 1998-2020 Matt Pharr, Wenzel Jakob, and Greg Humphreys.

%struct.LmlImage = type { i32, i32, i32, i32, i32, i32, ptr, i64 }
%struct.LmlMIPMap = type { i32, i32, i32, float, ptr }

declare void @lml_free(ptr)
declare void @lml_imgproc_parallel_for(i64, i64, i64, ptr, ptr)
declare float @llvm.fabs.f32(float)
declare i32 @lml_img_init(ptr, i32, i32, i32, i32, i32)
declare void @lml_img_free(ptr)
declare <4 x float> @lml_img_get_channels_rgba(ptr captures(address_is_null), i32, i32, i32) nounwind memory(read)
declare float @lml_img_get_channel(ptr captures(address_is_null), i32, i32, i32, i32) nounwind memory(read)
declare i1 @llvm.vector.reduce.and.v3i1(<3 x i1>)
declare i32 @lml_img_convert_format(ptr, i32, i32, ptr)
declare i32 @lml_mipmap_init(ptr, ptr, i32, i32, float)
declare void @lml_mipmap_free(ptr)

; Image::FloatResizeUp: separable, normalized four-tap WindowedSinc with
; radius = tau = 2. The legacy MIPMap builder is unchanged.
%ResizeTap = type { i32, <4 x float> }
%ResizeCtx = type { ptr, ptr, ptr, ptr, i64, i64, i32, i32 }

declare float @lml_sinf(float) nounwind memory(none)
declare double @lml_floor(double)
declare float @llvm.maxnum.f32(float, float)
declare i32 @llvm.ctlz.i32(i32, i1)
declare ptr @lml_alloc(i64)
declare i32 @lml_img_validate(ptr captures(address_is_null)) nounwind memory(argmem: read)

define internal float @resize_sinc(float %x) nounwind memory(none) {
entry:
  %p = fmul float %x, 0x400921FB60000000
  %sq = fmul float %p, %p
  %test = fsub float 1.0, %sq
  %small = fcmp oeq float %test, 1.0
  br i1 %small, label %one, label %eval
one:
  ret float 1.0
eval:
  %sin = call float @lml_sinf(float %p)
  %v = fdiv float %sin, %p
  ret float %v
}

define internal %ResizeTap @resize_tap(i64 %i, i32 %old, i32 %new, i32 %count) nounwind memory(none) {
entry:
  ; Preserve v4's FP32 centers for ordinary images. Above 2^23, a float
  ; can lose the half texel or round the final center past the last row.
  ; Keep coordinates in double in that case, never the filter weights.
  %x = uitofp i64 %i to double
  %a = fadd double %x, 0.5
  %b = uitofp i32 %old to double
  %c = uitofp i32 %new to double
  %scaled = fmul double %a, %b
  %exact = fdiv double %scaled, %c
  %bilinear = icmp eq i32 %count, 2
  br i1 %bilinear, label %linear, label %lanczos
linear:
  %pos0 = fsub double %exact, 0.5
  %base = call double @lml_floor(double %pos0)
  %ix = fptosi double %base to i32
  %frac = fsub double %pos0, %base
  %right = fptrunc double %frac to float
  %left = fsub float 1.0, %right
  %u = insertelement <4 x float> zeroinitializer, float %left, i32 0
  %v = insertelement <4 x float> %u, float %right, i32 1
  %t0 = insertvalue %ResizeTap poison, i32 %ix, 0
  %t = insertvalue %ResizeTap %t0, <4 x float> %v, 1
  ret %ResizeTap %t
lanczos:
  %rounded = fptrunc double %exact to float
  %ordinary = fpext float %rounded to double
  %wide = icmp ugt i32 %new, 8388608
  %center = select i1 %wide, double %exact, double %ordinary
  %shift = fsub double %center, 1.5
  %start = call double @lml_floor(double %shift)
  %first = fptosi double %start to i32
  br label %tap
tap:
  %k = phi i32 [ 0, %lanczos ], [ %next, %store ]
  %sum = phi float [ 0.0, %lanczos ], [ %total, %store ]
  %weights = phi <4 x float> [ poison, %lanczos ], [ %values, %store ]
  %pixel = add i32 %first, %k
  %pos = sitofp i32 %pixel to double
  %offset = fadd double %pos, 0.5
  %delta = fsub double %offset, %center
  %distance = fptrunc double %delta to float
  %d = call float @llvm.fabs.f32(float %distance)
  %inside = fcmp ole float %d, 2.0
  br i1 %inside, label %filter, label %store
filter:
  %half = fmul float %d, 0.5
  %s1 = call float @resize_sinc(float %d)
  %s2 = call float @resize_sinc(float %half)
  %w = fmul float %s1, %s2
  br label %store
store:
  %weight = phi float [ %w, %filter ], [ 0.0, %tap ]
  %total = fadd float %sum, %weight
  %values = insertelement <4 x float> %weights, float %weight, i32 %k
  %next = add i32 %k, 1
  %more = icmp ult i32 %next, 4
  br i1 %more, label %tap, label %finish
finish:
  %inv = fdiv float 1.0, %total
  %lane = insertelement <4 x float> poison, float %inv, i32 0
  %factor = shufflevector <4 x float> %lane, <4 x float> poison, <4 x i32> zeroinitializer
  %norm = fmul <4 x float> %values, %factor
  %r0 = insertvalue %ResizeTap poison, i32 %first, 0
  %r = insertvalue %ResizeTap %r0, <4 x float> %norm, 1
  ret %ResizeTap %r
}

; Two extra source rows on either side let the horizontal pass resolve
; both coordinates together, including octahedral wrapping at a corner.
define internal void @resize_x(i64 %lo, i64 %hi, i32 %tid, ptr %ctx) nounwind {
entry:
  %args = load %ResizeCtx, ptr %ctx, align 8
  %count = extractvalue %ResizeCtx %args, 7
  %src = extractvalue %ResizeCtx %args, 0
  %taps = extractvalue %ResizeCtx %args, 1
  %tmp = extractvalue %ResizeCtx %args, 2
  %width = extractvalue %ResizeCtx %args, 4
  %channels = extractvalue %ResizeCtx %args, 5
  %wrap = extractvalue %ResizeCtx %args, 6
  %rgb = icmp eq i64 %channels, 3
  %rgba = icmp eq i64 %channels, 4
  %packed = or i1 %rgb, %rgba
  br label %row
row:
  %y = phi i64 [ %lo, %entry ], [ %yn, %endrow ]
  %in = icmp ult i64 %y, %hi
  br i1 %in, label %begin, label %done
begin:
  %y32 = trunc i64 %y to i32
  %sy = sub i32 %y32, 2
  %base = mul i64 %y, %width
  br label %col
col:
  %x = phi i64 [ 0, %begin ], [ %xn, %endcol ]
  %tp = getelementptr %ResizeTap, ptr %taps, i64 %x
  %tap = load %ResizeTap, ptr %tp, align 4
  %first = extractvalue %ResizeTap %tap, 0
  %w = extractvalue %ResizeTap %tap, 1
  %idx = add i64 %base, %x
  %off = mul i64 %idx, %channels
  br i1 %packed, label %color, label %channel
; Remap once per tap, not once per channel. Each lane keeps the scalar
; multiply/add order, sRGB decoding and linear alpha. The gathered fourth
; lane for RGB must not overwrite the next pixel (or the end of the row).
color:
  %k = phi i32 [ 0, %col ], [ %kn, %color ]
  %acc = phi <4 x float> [ zeroinitializer, %col ], [ %result, %color ]
  %px = add i32 %first, %k
  %texel = call <4 x float> @lml_img_get_channels_rgba(ptr %src, i32 %px, i32 %sy, i32 %wrap)
  %wk = extractelement <4 x float> %w, i32 %k
  %one = insertelement <4 x float> poison, float %wk, i32 0
  %weights = shufflevector <4 x float> %one, <4 x float> poison, <4 x i32> zeroinitializer
  %prod = fmul <4 x float> %texel, %weights
  %result = fadd <4 x float> %acc, %prod
  %kn = add i32 %k, 1
  %again = icmp ult i32 %kn, %count
  br i1 %again, label %color, label %store_color
store_color:
  %out = getelementptr float, ptr %tmp, i64 %off
  br i1 %rgba, label %store_rgba, label %store_rgb
store_rgba:
  store <4 x float> %result, ptr %out, align 4
  br label %endcol
store_rgb:
  %three = shufflevector <4 x float> %result, <4 x float> poison, <3 x i32> <i32 0, i32 1, i32 2>
  store <3 x float> %three, ptr %out, align 4
  br label %endcol
channel:
  %c = phi i64 [ 0, %col ], [ %cn, %save ]
  %c32 = trunc i64 %c to i32
  br label %filter
filter:
  %j = phi i32 [ 0, %channel ], [ %jn, %filter ]
  %sum = phi float [ 0.0, %channel ], [ %total, %filter ]
  %sx = add i32 %first, %j
  %v = call float @lml_img_get_channel(ptr %src, i32 %sx, i32 %sy, i32 %c32, i32 %wrap)
  %weight = extractelement <4 x float> %w, i32 %j
  %term = fmul float %v, %weight
  %total = fadd float %sum, %term
  %jn = add i32 %j, 1
  %more = icmp ult i32 %jn, %count
  br i1 %more, label %filter, label %save
save:
  %dst = add i64 %off, %c
  %p = getelementptr float, ptr %tmp, i64 %dst
  store float %total, ptr %p, align 4
  %cn = add i64 %c, 1
  %mc = icmp ult i64 %cn, %channels
  br i1 %mc, label %channel, label %endcol
endcol:
  %xn = add i64 %x, 1
  %mx = icmp ult i64 %xn, %width
  br i1 %mx, label %col, label %endrow
endrow:
  %yn = add i64 %y, 1
  br label %row
done:
  ret void
}

define internal void @resize_y(i64 %lo, i64 %hi, i32 %tid, ptr %ctx) nounwind {
entry:
  %args = load %ResizeCtx, ptr %ctx, align 8
  %count = extractvalue %ResizeCtx %args, 7
  %src = extractvalue %ResizeCtx %args, 0
  %tmp = extractvalue %ResizeCtx %args, 2
  %dst = extractvalue %ResizeCtx %args, 3
  %width = extractvalue %ResizeCtx %args, 4
  %channels = extractvalue %ResizeCtx %args, 5
  %ntaps = zext i32 %count to i64
  %clamp = icmp eq i32 %count, 4
  %stride = mul i64 %width, %channels
  %hp = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 1
  %old = load i32, ptr %hp, align 4
  %out = load %struct.LmlImage, ptr %dst, align 8
  %height = extractvalue %struct.LmlImage %out, 1
  %pixels = extractvalue %struct.LmlImage %out, 6
  br label %row
row:
  %y = phi i64 [ %lo, %entry ], [ %yn, %endrow ]
  %in = icmp ult i64 %y, %hi
  br i1 %in, label %begin, label %done
begin:
  %tap = call %ResizeTap @resize_tap(i64 %y, i32 %old, i32 %height, i32 %count)
  %first = extractvalue %ResizeTap %tap, 0
  %w = extractvalue %ResizeTap %tap, 1
  %start = add i32 %first, 2
  %row0 = zext i32 %start to i64
  %off = mul i64 %row0, %stride
  %dest = mul i64 %y, %stride
  br label %col
col:
  %i = phi i64 [ 0, %begin ], [ %next, %save ]
  %p = add i64 %off, %i
  br label %filter
filter:
  %j = phi i64 [ 0, %col ], [ %jn, %filter ]
  %sum = phi float [ 0.0, %col ], [ %total, %filter ]
  %delta = mul i64 %j, %stride
  %idx = add i64 %p, %delta
  %sp = getelementptr float, ptr %tmp, i64 %idx
  %v = load float, ptr %sp, align 4
  %weight = extractelement <4 x float> %w, i64 %j
  %term = fmul float %v, %weight
  %total = fadd float %sum, %term
  %jn = add i64 %j, 1
  %more = icmp ult i64 %jn, %ntaps
  br i1 %more, label %filter, label %save
save:
  %positive = call float @llvm.maxnum.f32(float 0.0, float %total)
  %value = select i1 %clamp, float %positive, float %total
  %di = add i64 %dest, %i
  %dp = getelementptr float, ptr %pixels, i64 %di
  store float %value, ptr %dp, align 4
  %next = add i64 %i, 1
  %mx = icmp ult i64 %next, %stride
  br i1 %mx, label %col, label %endrow
endrow:
  %yn = add i64 %y, 1
  br label %row
done:
  ret void
}

; API: Resample to the requested pixel dimensions with bilinear filtering. Borrow src; use fresh dst and on success release with `lml_img_free`.
define dso_local i32 @lml_img_resize_bilinear(ptr %src, i32 %w, i32 %h, i32 %wrap, ptr %dst) nounwind {
entry:
  %r = call i32 @resize(ptr %src, i32 %w, i32 %h, i32 %wrap, i32 2, ptr %dst)
  ret i32 %r
}

; Windowed sinc with fixed radius: enlargement only, not a decimator.
; API: Resample to the requested pixel dimensions with Lanczos filtering. Borrow src; use fresh dst and on success release with `lml_img_free`.
define dso_local i32 @lml_img_resize_lanczos(ptr %src, i32 %w, i32 %h, i32 %wrap, ptr %dst) nounwind {
entry:
  %r = call i32 @resize(ptr %src, i32 %w, i32 %h, i32 %wrap, i32 4, ptr %dst)
  ret i32 %r
}

define internal i32 @resize(ptr %src, i32 %pw, i32 %ph, i32 %wrap, i32 %count, ptr %dst) nounwind {
entry:
  %tmp = alloca %struct.LmlImage, align 8
  %ctx = alloca %ResizeCtx, align 8
  %none = icmp eq ptr %dst, null
  %alias = icmp eq ptr %src, %dst
  %bad = or i1 %none, %alias
  br i1 %bad, label %fail, label %validate
validate:
  store %struct.LmlImage zeroinitializer, ptr %dst, align 8
  %valid = call i32 @lml_img_validate(ptr %src)
  %ok = icmp ne i32 %valid, 0
  br i1 %ok, label %read, label %fail
read:
  %input = load %struct.LmlImage, ptr %src, align 8
  %w = extractvalue %struct.LmlImage %input, 0
  %h = extractvalue %struct.LmlImage %input, 1
  %ch = extractvalue %struct.LmlImage %input, 2
  %cs = extractvalue %struct.LmlImage %input, 5
  %wok = icmp ule i32 %w, 1073741824
  %hok = icmp ule i32 %h, 1073741824
  %dims = and i1 %wok, %hok
  %xup = icmp uge i32 %pw, %w
  %yup = icmp uge i32 %ph, %h
  %up = and i1 %xup, %yup
  %linear = icmp eq i32 %count, 2
  %allowed = or i1 %linear, %up
  %safe = and i1 %allowed, %dims
  %nzx = icmp ne i32 %pw, 0
  %nzy = icmp ne i32 %ph, 0
  %nz = and i1 %nzx, %nzy
  %yes = and i1 %safe, %nz
  br i1 %yes, label %size, label %fail
size:
  %width = zext i32 %pw to i64
  %height = zext i32 %ph to i64
  %area = mul i64 %width, %height
  %fits = icmp ule i64 %area, 1073741824
  br i1 %fits, label %alloc, label %fail
alloc:
  %rows = add i32 %h, 4
  %a = call i32 @lml_img_init(ptr %tmp, i32 %pw, i32 %rows, i32 %ch, i32 2, i32 0)
  %ta = icmp ne i32 %a, 0
  br i1 %ta, label %alloc_taps, label %fail
alloc_taps:
  %bytes = mul i64 %width, ptrtoint (ptr getelementptr (%ResizeTap, ptr null, i64 1) to i64)
  %taps = call ptr @lml_alloc(i64 %bytes)
  %null = icmp eq ptr %taps, null
  br i1 %null, label %free_tmp, label %alloc_out
alloc_out:
  %b = call i32 @lml_img_init(ptr %dst, i32 %pw, i32 %ph, i32 %ch, i32 2, i32 0)
  %tb = icmp ne i32 %b, 0
  br i1 %tb, label %weights, label %free_taps
weights:
  %x = phi i64 [ 0, %alloc_out ], [ %next, %weights ]
  %wt = call %ResizeTap @resize_tap(i64 %x, i32 %w, i32 %pw, i32 %count)
  %pt = getelementptr %ResizeTap, ptr %taps, i64 %x
  store %ResizeTap %wt, ptr %pt, align 4
  %next = add i64 %x, 1
  %more = icmp ult i64 %next, %width
  br i1 %more, label %weights, label %run
run:
  %cp = getelementptr %struct.LmlImage, ptr %dst, i64 0, i32 5
  store i32 %cs, ptr %cp, align 4
  %tp = getelementptr %struct.LmlImage, ptr %tmp, i64 0, i32 6
  %buf = load ptr, ptr %tp, align 8
  %n = zext i32 %ch to i64
  %nr = zext i32 %rows to i64
  %c0 = insertvalue %ResizeCtx poison, ptr %src, 0
  %c1 = insertvalue %ResizeCtx %c0, ptr %taps, 1
  %c2 = insertvalue %ResizeCtx %c1, ptr %buf, 2
  %c3 = insertvalue %ResizeCtx %c2, ptr %dst, 3
  %c4 = insertvalue %ResizeCtx %c3, i64 %width, 4
  %c5 = insertvalue %ResizeCtx %c4, i64 %n, 5
  %c6 = insertvalue %ResizeCtx %c5, i32 %wrap, 6
  %c7 = insertvalue %ResizeCtx %c6, i32 %count, 7
  store %ResizeCtx %c7, ptr %ctx, align 8
  call void @lml_imgproc_parallel_for(i64 0, i64 %nr, i64 16, ptr @resize_x, ptr %ctx)
  call void @lml_imgproc_parallel_for(i64 0, i64 %height, i64 16, ptr @resize_y, ptr %ctx)
  br label %free_taps
free_taps:
  call void @lml_free(ptr %taps)
  br label %free_tmp
free_tmp:
  %res = phi i32 [ 0, %alloc_taps ], [ %b, %free_taps ]
  call void @lml_img_free(ptr %tmp)
  ret i32 %res
fail:
  ret i32 0
}

; API: Round each dimension up to a power of two without increasing existing powers of two. Borrow src; use fresh dst and on success release with `lml_img_free`.
define dso_local i32 @lml_img_resize_ceil_pow2(ptr %src, i32 %wrap, i32 %filter, ptr %dst) nounwind {
entry:
  %v = call i32 @lml_img_validate(ptr %src)
  %ok = icmp ne i32 %v, 0
  %known = icmp ule i32 %filter, 1
  %both = and i1 %ok, %known
  br i1 %both, label %read, label %fail
read:
  %w = load i32, ptr %src, align 4
  %hp = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 1
  %h = load i32, ptr %hp, align 4
  %wok = icmp ule i32 %w, 1073741824
  %hok = icmp ule i32 %h, 1073741824
  %dims = and i1 %wok, %hok
  %safe = and i1 %ok, %dims
  br i1 %safe, label %size, label %fail
size:
  %wm = sub i32 %w, 1
  %hm = sub i32 %h, 1
  %cw = call i32 @llvm.ctlz.i32(i32 %wm, i1 false)
  %chz = call i32 @llvm.ctlz.i32(i32 %hm, i1 false)
  %lw = sub i32 32, %cw
  %lh = sub i32 32, %chz
  %pw = shl i32 1, %lw
  %ph = shl i32 1, %lh
  %sinc = icmp eq i32 %filter, 1
  %count = select i1 %sinc, i32 4, i32 2
  %r = call i32 @resize(ptr %src, i32 %pw, i32 %ph, i32 %wrap, i32 %count, ptr %dst)
  ret i32 %r
fail:
  ret i32 0
}

; Flags: 1 Lanczos NPOT enlargement, 2 linear FP32 reductions.
; API: Build an owned chain with explicit storage flags. Check success; free the chain with `lml_mipmap_free`, never the borrowed source.
define dso_local i32 @lml_mipmap_init_with_flags(ptr %mm, ptr %src, i32 %wrap, i32 %filter_mode, float %max_aniso, i32 %flags) nounwind {
entry:
  %r = call i32 @mipmap_init_impl(ptr %mm, ptr %src, i32 %wrap, i32 %filter_mode, float %max_aniso, i32 %flags, i1 false)
  ret i32 %r
}

; Opt in to Lanczos enlargement and sequential FP32 box reduction.
; API: Build the opt-in FP32 chain with sequential rounding. Check success, use matching f32 lookups and release with `lml_mipmap_free`.
define dso_local i32 @lml_mipmap_init_f32(ptr %mm, ptr %src, i32 %wrap, i32 %filter_mode, float %max_aniso) nounwind {
entry:
  %r = call i32 @mipmap_init_impl(ptr %mm, ptr %src, i32 %wrap, i32 %filter_mode, float %max_aniso, i32 3, i1 true)
  ret i32 %r
}

declare hidden i32 @lml_mipmap_build_linear(ptr, ptr, i32, i32, float, i1)

define internal i32 @mipmap_init_impl(ptr %mm, ptr %src, i32 %wrap, i32 %filter_mode, float %max_aniso, i32 %flags, i1 %sequential) nounwind {
entry:
  %linear = alloca %struct.LmlImage, align 8
  %encoded = alloca %struct.LmlImage, align 8
  %none = icmp eq ptr %mm, null
  %alias = icmp eq ptr %src, %mm
  %bad = or i1 %none, %alias
  br i1 %bad, label %fail, label %validate
validate:
  store %struct.LmlMIPMap zeroinitializer, ptr %mm, align 8
  %v = call i32 @lml_img_validate(ptr %src)
  %oksrc = icmp ne i32 %v, 0
  %known = icmp ule i32 %flags, 3
  %both = and i1 %oksrc, %known
  br i1 %both, label %format, label %fail
format:
  %fp = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 3
  %fmt = load i32, ptr %fp, align 4
  %u8 = icmp eq i32 %fmt, 0
  %w = load i32, ptr %src, align 4
  %hp = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 1
  %h = load i32, ptr %hp, align 4
  %wm = sub i32 %w, 1
  %hm = sub i32 %h, 1
  %xbits = and i32 %w, %wm
  %ybits = and i32 %h, %hm
  %bits = or i32 %xbits, %ybits
  %npot = icmp ne i32 %bits, 0
  %mode = and i32 %flags, 1
  %sinc = icmp ne i32 %mode, 0
  %use_sinc = and i1 %sinc, %npot
  %high = icmp uge i32 %flags, 2
  %precise = and i1 %high, %u8
  %prepare = or i1 %use_sinc, %precise
  br i1 %prepare, label %init, label %direct
direct:
  ; The library already builds Half and Float pyramids in linear FP32.
  %r = call i32 @lml_mipmap_build_linear(ptr %mm, ptr %src, i32 %wrap, i32 %filter_mode, float %max_aniso, i1 %sequential)
  %r_ok = icmp ne i32 %r, 0
  %is_half = icmp eq i32 %fmt, 1
  %reencode_half = and i1 %high, %is_half
  %go_storage = and i1 %r_ok, %reencode_half
  br i1 %go_storage, label %storage, label %direct_ret
direct_ret:
  ret i32 %r

init:
  ; As in Image::GeneratePyramid, no rounded texel may feed the next
  ; reduction. Force the FP32 path, then encode only the finished levels.
  br i1 %use_sinc, label %resize, label %decode
resize:
  %resized = call i32 @lml_img_resize_ceil_pow2(ptr %src, i32 %wrap, i32 1, ptr %linear)
  br label %check
decode:
  %converted_src = call i32 @lml_img_convert_format(ptr %src, i32 2, i32 0, ptr %linear)
  br label %check
check:
  %decoded = phi i32 [ %resized, %resize ], [ %converted_src, %decode ]
  %valid = icmp ne i32 %decoded, 0
  br i1 %valid, label %precision, label %fail
precision:
  %legacy = icmp eq i32 %flags, 1
  %compact = and i1 %legacy, %u8
  br i1 %compact, label %quantize, label %build
quantize:
  %ep0 = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 4
  %enc0 = load i32, ptr %ep0, align 4
  %q = call i32 @lml_img_convert_format(ptr %linear, i32 0, i32 %enc0, ptr %encoded)
  call void @lml_img_free(ptr %linear)
  %qok = icmp ne i32 %q, 0
  br i1 %qok, label %build_u8, label %fail
build_u8:
  %u = call i32 @lml_mipmap_init(ptr %mm, ptr %encoded, i32 %wrap, i32 %filter_mode, float %max_aniso)
  call void @lml_img_free(ptr %encoded)
  ret i32 %u
build:
  %built = call i32 @lml_mipmap_build_linear(ptr %mm, ptr %linear, i32 %wrap, i32 %filter_mode, float %max_aniso, i1 %sequential)
  call void @lml_img_free(ptr %linear)
  %ok = icmp ne i32 %built, 0
  br i1 %ok, label %storage, label %fail
storage:
  %fp32 = icmp eq i32 %fmt, 2
  br i1 %fp32, label %done, label %levels
levels:
  %ep = getelementptr %struct.LmlImage, ptr %src, i64 0, i32 4
  %enc = load i32, ptr %ep, align 4
  %count = load i32, ptr %mm, align 4
  %lp = getelementptr %struct.LmlMIPMap, ptr %mm, i64 0, i32 4
  %images = load ptr, ptr %lp, align 8
  ; Only the unchanged base can use the converter's byte-copy path.
  ; Compare width, height AND channels: the builder can resample NPOT
  ; images or strip opaque alpha. The copy must outlive the caller's image.
  %src_whc = load <3 x i32>, ptr %src, align 4
  %dst_whc = load <3 x i32>, ptr %images, align 4
  %same = icmp eq <3 x i32> %src_whc, %dst_whc
  %unchanged = call i1 @llvm.vector.reduce.and.v3i1(<3 x i1> %same)
  br label %encode
encode:
  %i = phi i32 [ 0, %levels ], [ %next, %replace ]
  %level = getelementptr %struct.LmlImage, ptr %images, i32 %i
  %base = icmp eq i32 %i, 0
  %copy = and i1 %base, %unchanged
  %input = select i1 %copy, ptr %src, ptr %level
  %converted = call i32 @lml_img_convert_format(ptr %input, i32 %fmt, i32 %enc, ptr %encoded)
  %success = icmp ne i32 %converted, 0
  br i1 %success, label %replace, label %cleanup
replace:
  call void @lml_img_free(ptr %level)
  %image = load %struct.LmlImage, ptr %encoded, align 8
  store %struct.LmlImage %image, ptr %level, align 8
  %next = add i32 %i, 1
  %more = icmp ult i32 %next, %count
  br i1 %more, label %encode, label %done
done:
  ret i32 1
cleanup:
  call void @lml_mipmap_free(ptr %mm)
  br label %fail
fail:
  ret i32 0
}

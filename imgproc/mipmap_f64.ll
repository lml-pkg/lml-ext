; lml-ext/imgproc (mipmap_f64.ll) -- FP64 wrappers over MIPMap/Image texel storage
; and native FP64 ACES filmic fit.

declare double @llvm.fmuladd.f64(double, double, double)
declare double @lml_dclamp(double, double, double) memory(none)
declare float @lml_img_bilerp_channel_f32(ptr captures(address_is_null), float, float, i32, i32) nounwind memory(read)
declare { float, float, float } @lml_img_bilerp_rgb_f32(ptr captures(address_is_null), float, float, i32) nounwind memory(read)
declare { float, float, float } @lml_mipmap_lookup_rgb_f32(ptr captures(address_is_null), float, float, float, float, float, float) nounwind memory(read)
declare { float, float, float } @lml_mipmap_lookup_ewa_f32(ptr captures(address_is_null), float, float, float, float, float, float) nounwind memory(read)
declare float @lml_mipmap_lookup_scalar_f32(ptr captures(address_is_null), float, float, float, float, float, float) nounwind memory(read)

; API: FP64: Bilinearly sample one image channel accepting and returning double coordinates and values.
define dso_local double @lml_img_bilerp_channel_f64(ptr captures(address_is_null) %img, double %u, double %v, i32 %c, i32 %wrap) nounwind memory(read) {
entry:
  %uf = fptrunc double %u to float
  %vf = fptrunc double %v to float
  %rf = call float @lml_img_bilerp_channel_f32(ptr %img, float %uf, float %vf, i32 %c, i32 %wrap)
  %rd = fpext float %rf to double
  ret double %rd
}

; API: FP64: Bilinearly sample RGB channels accepting and returning double coordinates and values.
define dso_local { double, double, double } @lml_img_bilerp_rgb_f64(ptr captures(address_is_null) %img, double %u, double %v, i32 %wrap) nounwind memory(read) {
entry:
  %uf = fptrunc double %u to float
  %vf = fptrunc double %v to float
  %rf = call { float, float, float } @lml_img_bilerp_rgb_f32(ptr %img, float %uf, float %vf, i32 %wrap)
  %r0 = extractvalue { float, float, float } %rf, 0
  %r1 = extractvalue { float, float, float } %rf, 1
  %r2 = extractvalue { float, float, float } %rf, 2
  %d0 = fpext float %r0 to double
  %d1 = fpext float %r1 to double
  %d2 = fpext float %r2 to double
  %t0 = insertvalue { double, double, double } poison, double %d0, 0
  %t1 = insertvalue { double, double, double } %t0, double %d1, 1
  %t2 = insertvalue { double, double, double } %t1, double %d2, 2
  ret { double, double, double } %t2
}

; API: FP64: Lookup filtered RGB from a live MIPMap accepting and returning double values.
define dso_local { double, double, double } @lml_mipmap_lookup_rgb_f64(ptr captures(address_is_null) %mm, double %u, double %v, double %sx, double %tx, double %sy, double %ty) nounwind memory(read) {
entry:
  %uf = fptrunc double %u to float
  %vf = fptrunc double %v to float
  %sxf = fptrunc double %sx to float
  %txf = fptrunc double %tx to float
  %syf = fptrunc double %sy to float
  %tyf = fptrunc double %ty to float
  %rf = call { float, float, float } @lml_mipmap_lookup_rgb_f32(ptr %mm, float %uf, float %vf, float %sxf, float %txf, float %syf, float %tyf)
  %r0 = extractvalue { float, float, float } %rf, 0
  %r1 = extractvalue { float, float, float } %rf, 1
  %r2 = extractvalue { float, float, float } %rf, 2
  %d0 = fpext float %r0 to double
  %d1 = fpext float %r1 to double
  %d2 = fpext float %r2 to double
  %t0 = insertvalue { double, double, double } poison, double %d0, 0
  %t1 = insertvalue { double, double, double } %t0, double %d1, 1
  %t2 = insertvalue { double, double, double } %t1, double %d2, 2
  ret { double, double, double } %t2
}

; API: FP64: Lookup EWA-filtered RGB from a live MIPMap accepting and returning double values.
define dso_local { double, double, double } @lml_mipmap_lookup_ewa_f64(ptr captures(address_is_null) %mm, double %u, double %v, double %sx, double %tx, double %sy, double %ty) nounwind memory(read) {
entry:
  %uf = fptrunc double %u to float
  %vf = fptrunc double %v to float
  %sxf = fptrunc double %sx to float
  %txf = fptrunc double %tx to float
  %syf = fptrunc double %sy to float
  %tyf = fptrunc double %ty to float
  %rf = call { float, float, float } @lml_mipmap_lookup_ewa_f32(ptr %mm, float %uf, float %vf, float %sxf, float %txf, float %syf, float %tyf)
  %r0 = extractvalue { float, float, float } %rf, 0
  %r1 = extractvalue { float, float, float } %rf, 1
  %r2 = extractvalue { float, float, float } %rf, 2
  %d0 = fpext float %r0 to double
  %d1 = fpext float %r1 to double
  %d2 = fpext float %r2 to double
  %t0 = insertvalue { double, double, double } poison, double %d0, 0
  %t1 = insertvalue { double, double, double } %t0, double %d1, 1
  %t2 = insertvalue { double, double, double } %t1, double %d2, 2
  ret { double, double, double } %t2
}

; API: FP64: Lookup a filtered scalar channel from a live MIPMap accepting and returning doubles.
define dso_local double @lml_mipmap_lookup_scalar_f64(ptr captures(address_is_null) %mm, double %u, double %v, double %sx, double %tx, double %sy, double %ty) nounwind memory(read) {
entry:
  %uf = fptrunc double %u to float
  %vf = fptrunc double %v to float
  %sxf = fptrunc double %sx to float
  %txf = fptrunc double %tx to float
  %syf = fptrunc double %sy to float
  %tyf = fptrunc double %ty to float
  %rf = call float @lml_mipmap_lookup_scalar_f32(ptr %mm, float %uf, float %vf, float %sxf, float %txf, float %syf, float %tyf)
  %rd = fpext float %rf to double
  ret double %rd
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

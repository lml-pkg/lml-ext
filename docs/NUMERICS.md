# Numerical API and code generation review

[Issue 20](https://github.com/lml-pkg/lml-ext/issues/20). Scope: `linalg`,
`sampling`, `color`, `imgproc` at `de08e33`. Public signatures are unchanged.
Choose the fastest validated implementation **within** each documented
contract. Client-specific evaluation order, sample sequences and output
matching are not additional constraints on the default kernels.

## LLVM 23.1.8 inspection

For example `clang -O3 -march=x86-64-v3 -Wno-override-module -S linalg/matrix.ll -o -`.
Repeat for `matrix_f64`, `vecmath` and `vecmath_f64`. Count packed and scalar
multiply, add and multiply-add instructions in the named symbol, excluding
subtractions, loads, shuffles and prologue. These are static observations,
not a throughput comparison or a promise for other targets or LTO.

| Entry | Packed | Scalar | Out-of-line calls |
|---|---:|---:|---:|
| `lml_mat4_mul` | 16 | 0 | 0 |
| `lml_mat4_mul_compensated` | 29 | 0 | 0 |
| `lml_mat4_mul_compensated_f64` | 49 | 4 | 0 |
| `lml_vec3_dot` / `lml_vec3_dot_f64` (each) | 0 | 3 | 0 |

Matrix rows already vectorize. A single three-component dot is a horizontal
reduction with scalar struct arguments, not three independent outputs.
Reassociation changes rounding; packing it is not automatically a speedup.
Compensated products require an explicit residual, not optional contraction.
The portable binary32 correction in `matrix_fma32` also supports processors
without native FMA; do not replace it with `llvm.fmuladd`.

## Contract boundaries

- `sampling/sampling.ll` contains 42 `nsz` instructions in seven functions:
  `lml_sampling_sincosf`, `lml_sample_uniform_disk_polar`,
  `lml_cosine_hemisphere_pdf`, `lml_sample_uniform_hemisphere`,
  `lml_sample_uniform_sphere`, `lml_sample_uniform_cone` and
  `lml_sample_exponential`. Do not depend on the sign of a zero from
  these fast paths. `contract` permits contraction; it does not guarantee
  fusion. This is not blanket permission for approximate reciprocals,
  reassociation or ignoring non-finite values elsewhere. For full-range
  scalar trigonometry use the standard math package, not an azimuth kernel.
- Sequential binary32 CDF construction is useful for reproducible discrete
  selection. Preserve its explicit precision variant alongside the default
  distribution API. Do not force every application through it.
- Compensated geometry, binary32 transform construction, and explicit
  precision image filtering have standalone numerical contracts independent
  of their origin. Keep them opt-in and ABI-stable. A client whose strict
  accumulation, rounding, or signed-zero policy is not met should implement
  that policy locally, not change a general-purpose kernel to match it.

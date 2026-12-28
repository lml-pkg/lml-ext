# lml-ext/sampling

Monte Carlo sampling, inverse CDFs, and scalar and SIMD low-discrepancy sequences.

Use `lml-ext/linalg` vector layouts (`{float,float}` and `{float,float,float}`). Unless noted, draws are in [0,1), rates are positive and weights nonnegative. No generator advances caller RNG state.

- `lml_sample_uniform_disk_polar`, `lml_sample_uniform_disk_concentric`, `lml_sample_cosine_hemisphere`, `lml_sample_uniform_hemisphere`, `lml_sample_uniform_sphere`, `lml_sample_uniform_triangle_barycentric` take a pair. Cone sampling additionally takes cos(max angle). `lml_sample_exponential(u, rate)` divides by the rate. `lml_sample_exponential_with_inv_rate(u, inv_rate)` clamps the draw and multiplies by the reciprocal rate. `lml_sampling_sincosf` returns sine and cosine for sampling angles (±2π). See [sampling.ll](sampling.ll) for PDFs, MIS heuristics and linear/bilinear inverses (four row-major weights).
- `i32 lml_pc1d_init(pc,values,n,min,max)` copies absolute weights into an owning `{ptr,ptr,float,float,float,i32}` (32 bytes, 8-aligned). Provide finite increasing bounds, finite weights with representable integral and 1..268435455 entries. On success (1), `float lml_pc1d_sample(pc,u,pdf?,offset?)` inverts the CDF. An all-zero table maps uniformly with PDF zero. Release with `lml_pc1d_free(pc)` before reuse.
- `lml_radical_inverse_indexed(baseIndex,index)` and `lml_owen_scrambled_radical_inverse_indexed(baseIndex,index,hash)` use double weights and prime indices modulo 1000. For FP32 step rounding use `lml_radical_inverse_with_base_f32(base,limit,invBase,index)` (integer base ≥2, limit ≤ UINT64_MAX/base−base) or `lml_owen_scrambled_radical_inverse_base3_f32(index,hash)`. `lml_halton_scrambled_radical_inverse(baseIndex,index,seed)` initializes the seed-zero digit tables lazily; call `lml_halton_lut_init()` before using `lml_halton_scrambled_radical_inverse_preinitialized`. `lml_permutation_element(i,n,seed)` expects i<n, `lml_encode_morton2(x,y)` interleaves two u32s.
- `lml_sobol_sample(directions,index,dim,seed,mode)` uses 52 index bits, dimensions modulo 1024, modes 0 raw / 1 XOR / 2 FastOwen / 3 Owen. Standard dimensions 0 and 1 are analytical (null table allowed); otherwise supply `[1024][52]` u32 directions. `lml_sobol_prepare8(directions,reversed,seed0)` transposes the full table into a separate 32-aligned 212992-byte buffer and stores 1024 32-bit dimension seeds in a separate 32-aligned buffer. `lml_sobol_sample_prepared_block8(reversed,index,block,<8 x i32> seeds,fastOwen)` returns eight consecutive draws, block modulo 128, nonzero flag for FastOwen. See [sequences.ll](sequences.ll).
- The caller also owns `lml_get_pmj02bn_sample(table,set,index)` u32 pairs `[5][65536]` and the u16 table used by `lml_bluenoise_unorm_f32` and `lml_bluenoise_texel_u16` with `(table,texture,x,y)`. The layout is `[48][128][128]` (y then x; normalized or raw). Indices wrap. No large asset tables are linked by this package.

### Finite weight range

Linear sampling, inversion and density evaluation skip rescaling for ordinary
weights and draws. At the extremes they share the same power-of-two
normalization as bilinear sampling for finite nonnegative weights. An all-zero
set still selects the uniform fallback. The balance heuristic also rescales
when the sum of the two count-weighted densities would overflow. Both
exponential entry points use `log1p(-u)` when rounding `1-u` loses part of
the draw, and the original sampling logarithm for exact complements.

Bilinear sampling and inversion rescale a conditional row separately when
its weights would lose precision relative to the other row. Near zero,
the inverse CDF and bilinear density compare the original terms to the
midpoint between zero and the least positive value. An exact tie rounds
to zero. A positive contribution above the midpoint rounds up.

The uniform sphere, hemisphere and cone samplers compute the radius from
the draw near a pole. The axial component can round to one even when the
direction still has a nonzero radial component.

The binary64 sampling kernel uses fused multiply-adds to evaluate reduced
angles through `3π`. This preserves the rounding order on targets with
and without hardware FMA. The `lml/math` manifest includes the zero-CRT
fallback. When linking IR files directly, include `math/compiler_rt.ll`
from `lml-std` along with the other math modules.

### Reuse a linear distribution

For a single query, use the ordinary three-argument functions. For many
queries on the same two finite, nonnegative weights, call
`lml_prepare_linear(dst,left,right)` once. It writes a caller-owned
`%struct.LmlLinearWeights` (five floats, 20 bytes, alignment 4). Then call:

- `lml_sample_linear_prepared(u,dst)` for a draw `u` in `[0,1)`;
- `lml_invert_linear_sample_prepared(x,dst)` for the CDF at `x` in `[0,1]`;
- `lml_linear_pdf_prepared(x,dst)` for the density (zero outside `[0,1]`).

For FP64 append `_f64` to all four functions and use `%struct.LmlLinearWeightsd`
(five doubles, 40 bytes, alignment 8). The stored endpoints, sum and squares
are **scaled**, not the input weights. Do not edit them. The object has no
pointers, requires no release, and can be shared read-only. Prepare it again
before querying different weights. Two zero weights give a uniform distribution.

### Piecewise-constant range handling

`lml_pc1d_init`, `lml_pc1d_init_f32_sequential` and
`lml_pc1d_init_sequential_f64` require finite weights and increasing finite
bounds. Use a fresh or released descriptor. The FP64 count limit is 134217727.
The regular paths keep their respective accumulation order. If the bin width
or accumulated area is out of range, or the total is too small to safely
normalize subnormal areas, the constructors rebuild the CDF from the absolute
weights using the power of two at their largest exponent and double
intermediates. Scaling by a power of two avoids perturbing exact ties. The
stored integral and sample density still use the original units. When the
integral is subnormal, the sampler computes density from the selected CDF
interval times the bin count divided by the domain width. This avoids using
a heavily rounded integral as a divisor. Tiny intervals
can still collapse at the precision of the stored CDF.

A zero table stays uniform with density zero. A nonzero integral which rounds
to zero or overflows in the descriptor's precision is rejected, as are
nonfinite inputs. Failure returns 0 and leaves a supplied descriptor empty.

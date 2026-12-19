// Host-only ABI calls. Never included in the published IR packages.
#include "microbench.h"
extern float lml_balance_heuristic(int32_t, float, int32_t, float);
extern float lml_power_heuristic(int32_t, float, int32_t, float);
extern float lml_radical_inverse_indexed_f32(int32_t, uint64_t);
extern float lml_gfx_srgb_u8_to_linear_clamped(int32_t);
extern void lml_mat4_mul_compensated(const float *, const float *, float *);
static inline float weight(size_t i) {
  return (float)((i & 4095) + 1) * 0x1p-12f;
}
static double balance(size_t n) {
  double sum = 0;
  for (size_t i = 0; i < n; i++)
    sum += lml_balance_heuristic(1, weight(i), 2, weight(i + 103));
  return sum;
}
static double power(size_t n) {
  double sum = 0;
  for (size_t i = 0; i < n; i++)
    sum += lml_power_heuristic(1, weight(i), 2, weight(i + 103));
  return sum;
}
static double inverse(size_t n) {
  double sum = 0;
  for (size_t i = 0; i < n; i++)
    sum += lml_radical_inverse_indexed_f32(i & 31, i);
  return sum;
}
static double srgb(size_t n) {
  double sum = 0;
  for (size_t i = 0; i < n; i++)
    sum += lml_gfx_srgb_u8_to_linear_clamped(i & 255);
  return sum;
}
static double multiply(size_t n) {
  _Alignas(16) float a[16] = {1, 2, 0, 1, 0, 1, 3, 0, 0, 0, 1, 4, 0, 0, 0, 1};
  _Alignas(16)
      const float b[16] = {2, 0, 1, 3, 0, 3, 0, 4, 0, 0, 4, 5, 0, 0, 0, 1};
  _Alignas(16) float c[16];
  double sum = 0;
  for (size_t i = 0; i < n; i++) {
    a[0] = weight(i);
    lml_mat4_mul_compensated(a, b, c);
    sum += c[i & 15];
  }
  return sum;
}
int check_results(void) {
  return lml_balance_heuristic(1, 1, 1, 1) == 0.5f &&
         lml_power_heuristic(1, 1, 1, 1) == 0.5f &&
         lml_gfx_srgb_u8_to_linear_clamped(255) == 1 &&
         lml_radical_inverse_indexed_f32(0, 1) == 0.5f &&
         multiply(1) == 2 * weight(0);
}
const struct kernel kernels[] = {
    {"balance_heuristic", 1u << 23, balance},
    {"power_heuristic", 1u << 23, power},
    {"radical_inverse_indexed_f32", 1u << 20, inverse},
    {"gfx_srgb_u8_to_linear_clamped", 1u << 24, srgb},
    {"mat4_mul_compensated", 1u << 17, multiply}};
const size_t num_kernels = sizeof(kernels) / sizeof(kernels[0]);

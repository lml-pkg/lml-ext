# Fixed-size memory operations (LLVM 23)

[Review #19](https://github.com/lml-pkg/lml-ext/issues/19) · source `afe267e` · Clang 23.1.8. This is a code-generation comparison, not a benchmark.

## Inventory

Count static calls in tracked `.ll` files, not dynamic executions. Include the
FP32 and FP64 modules and platform backends. The literal column includes tests;
the next column excludes `tests/`.

| Operation | Literal length | Literal outside tests | Other lengths |
|---|---:|---:|---:|
| `llvm.memcpy` | 34 | 33 | 55 |
| `llvm.memset` | 73 | 69 | 18 |
| `llvm.memmove` | 0 | 0 | 4 |
| Direct `memcpy` | 2 | 2 | 3 |
| Direct `memset` | 15 | 12 | 7 |
| Direct `memmove` | 0 | 0 | 1 |

## Controlled variants

In temporary IR only, replace the 107 literal-length copy and fill intrinsics
with their `.inline` counterparts, declaring the length `immarg`. Preserve
alignment, operand types and volatility. Leave moves and dynamic lengths alone.
Compile each affected module separately from stdin with `clang -x ir -O3
-march=x86-64-v3 -ffp-contract=off -Wno-override-module -c -` on Linux x64.
Compare `llvm-objcopy --dump-section .text=...` bytes. This uses the same
code-generation target even for OS-specific inputs; it is not a native Windows
execution test. There is no final renderer LTO in this module-level comparison.

| Module group | Result |
|---|---:|
| All 18 affected modules | 295,636 → 298,106 bytes (+2,470) |
| Byte-identical modules | 12/18 |
| `exr/exr_dwa.ll` (includes an 8,192-byte bitmap fill) | +2,240 bytes |
| `linalg/matrix_f64.ll` | +48 bytes |
| `window/window_linux.ll`, `window/window_win.ll` | +32, +1 bytes |
| `tests/test_img.ll`, `tests/test_ptex.ll` | +144, +5 bytes |

A separate variant changed only the 14 literal direct calls outside tests.
Preserve the result SSA value as the destination pointer, truncate the fill
value to a byte and make no stronger alignment assumption. Compared with
unmodified objects, `.text` changed by +16 bytes in `gfx/gfx_win.ll`, 0 in
`hex/hex.ll`, −16 in `linux/linux_app.ll`, +1,264 in `tray/tray.ll` and 0
in `win/win.ll`. Equal sizes do not imply identical instructions.

**Decision:** keep ordinary intrinsics and direct calls. Small constant lengths
can already lower to register operations. Forcing inline expansion everywhere
increases code size, especially in the EXR and tray modules. A smaller object
in isolation is not evidence of lower runtime cost. No changes to overlap
semantics, public APIs, sample precision or production IR were made.

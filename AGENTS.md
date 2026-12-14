# lml-ext Project Rules

This repository targets **LLVM/Clang 23+** exclusively. Do not maintain backward compatibility with LLVM 18–22 or legacy IR syntax.

## LLVM 23+ IR Rules

1. **Modern attributes only**:
   - Use `memory(none)` for pure arithmetic/value functions and `memory(read)` for read-only functions.
   - Use `captures(none)` on strictly non-escaping pointer parameters where sound (parameters that are never stored into escaping memory/globals, never returned, never passed to capturing calls, and whose nullness does not escape via `icmp eq ptr ..., null` branching/return values).
   - Never use deprecated pre-LLVM-23 attributes (`readonly`, `readnone`, `writeonly`, `nocapture`, `argmemonly`, `inaccessiblememonly`).
   - Always specify `nounwind` on every `define`.
2. **Modern values & intrinsics**:
   - Never use `undef` — use `poison` for uninitialized/placeholder SSA values.
   - Never use removed intrinsics (e.g., `@llvm.convert.to.fp16` / `@llvm.convert.from.fp16`); use `lml/math` helpers (`@lml_half_to_f32`, `@lml_f32_to_half`) or LLVM 23+ intrinsics.
   - Use opaque `ptr` exclusively.
3. **Lint & portability invariants**:
   - Omit hardcoded `target datalayout` and `target triple` from portable `.ll` modules (`clang` is invoked with `-target <triple> -Wno-override-module`).
   - Place all `alloca` instructions strictly in the function's `entry:` basic block.
   - Every `float` constant must be either an exact IEEE-754 dyadic decimal (`0.0`, `1.0`, `0.5`, integers) or an exact hex double literal (`0x...`) whose lower 29 bits are zero.
4. **Public ABI stability**:
   - Preserve all public function signatures and shared struct layouts documented in `docs/ABI.md` (`%struct.LmlImage`, `%struct.LmlCanvas`, `%struct.LmlRect`, `%struct.LmlWorkArea`, etc.).

## Zero-CRT / Runtime Contract

- **Windows** (`x86_64-pc-windows-msvc`, `aarch64-pc-windows-msvc`): `lml-ext/gfx`, `lml-ext/img`, `lml-ext/win`, and `lml-ext/tray` MUST link with `/NODEFAULTLIB` against Win32 system DLLs only (zero CRT imports: no `ucrt*`, `vcruntime*`, `msvcrt*`, `api-ms-win-crt*`).
- **Linux** (`x86_64-unknown-linux-gnu`, `aarch64-unknown-linux-gnu`):
  - `lml-ext/gfx` and `lml-ext/img` MUST remain strictly static zero-libc (`ld.lld -static -e _start`, empty `NeededLibraries`, no `libc`, `libstdc++`, `libgcc`, or `ld-linux`).
  - Desktop packages (`linux`, `cairo`, `tray`, `portal`, `secret`, `wayland`) opt into `"allowCrt": true` and link only the exact system libraries listed in their `lml-pkg.json`.
- **macOS** (`arm64-apple-macos11`, `x86_64-apple-macos11`): `lml-ext/gfx` and `lml-ext/img` link with `-nostdlib -lSystem` (`/usr/lib/libSystem.B.dylib` only; no `libc++`, `libstdc++`, `libgcc`, `/opt/homebrew`, or `/usr/local`).

## Verification

With LLVM/Clang 23+ on `PATH`, every change MUST pass:

```sh
# 1. Verify all IR modules with LLVM 23
for f in */*.ll; do opt -passes=verify -disable-output "$f"; done

# 2. Lint all packages and run manifest tests
lml lint
lml test
```

- Cross-compile all `.ll` modules with `clang -x ir -O0` and `-O2` across their supported target triples (`x86_64`/`aarch64` Windows, Linux, macOS) with zero warnings or errors.
- Verify static zero-libc `test_ext` + `test_img` binaries (`llvm-readobj --needed-libs` shows empty `NeededLibraries`) and dynamic Linux desktop tests (`test_linux_dyn`) at both `-O0` and `-O2`.
- Never commit personal paths or machine-specific references.

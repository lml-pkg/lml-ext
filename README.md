# lml-pkg/lml-ext

[Full module reference](docs/api/README.md) — signatures, contracts, targets, source and test links.
[LLVM 23 memory-operation review](docs/MEMORY.md) — fixed copies, fills and inline lowering.
[Numerical API and code generation review](docs/NUMERICS.md) — contraction, signed zero and vector arithmetic.

Non-standard ecosystem extension packages for [`lml`](https://github.com/lml-pkg/lml): image and mesh processing, color science, sampling, sparse volumes, graphics, windowing, and desktop integration.

Core standard-library packages (`lml/core`, `lml/json`, `lml/fs`, `lml/http`, `lml/test`) live in [`lml-pkg/lml-std`](https://github.com/lml-pkg/lml-std).

[Full API reference](docs/api/README.md) · [Contract notes](docs/API.md) · [ABI](docs/ABI.md)

To refresh the module pages after editing an `; API:` comment or signature,
run `python3 ../lml/tools/api.py . --write` with the sibling `lml` checkout.
Omit `--write` to check for drift and missing direct tests.

## Packages

| Package | Platforms | Description |
|---|---|---|
| [`lml-ext/linalg`](linalg/) | Windows, Linux, macOS | 3D vectors and transforms, matrices, noise and splines. |
| [`lml-ext/imgproc`](imgproc/README.md) | Windows, Linux, macOS | Bilinear and Lanczos resize, linear FP32 pyramid generation, EWA, FLIP and image operations. |
| [`lml-ext/exr`](exr/README.md) | Windows, Linux, macOS | OpenEXR codecs, data and display windows, chromaticities, render metadata and camera matrix output. |
| [`lml-ext/ply`](ply/) | Windows, Linux, macOS | ASCII and binary PLY meshes with triangle and quad face IDs. |
| [`lml-ext/color`](color/README.md) | Windows, Linux, macOS | Linear RGB, CIE XYZ and Bradford white balance. |
| [`lml-ext/sampling`](sampling/README.md) | Windows, Linux, macOS | Monte Carlo sampling, inverse CDFs, and scalar and SIMD low-discrepancy sequences. |
| [`lml-ext/nanovdb`](nanovdb/README.md) | Windows, Linux, macOS | NanoVDB 32.x sparse grids, ZIP, read accessors and trilinear interpolation. |
| [`lml-ext/ptex`](ptex/README.md) | Windows, Linux, macOS | Ptex v1 quad/triangle textures, lazy tile decoding and UV filters. |
| [`lml-ext/mesh`](mesh/README.md) | Windows, Linux, macOS | Loop subdivision, smooth normals, longest-edge refinement and image displacement. |
| [`lml-ext/window`](window/) | Windows, Linux | XRGB display and input events via Win32/GDI or a local X11 connection. |
| [`lml-ext/audio`](audio/) | Windows, Linux, macOS | PCM mixing and interpolation; output via WinMM or Linux player pipes, no macOS output. |
| [`lml-ext/bitmap`](bitmap/) | Windows, Linux, macOS | Packed monochrome glyphs and UTF-8 word wrapping. |
| [`lml-ext/hex`](hex/) | Windows, Linux, macOS | Odd-row hex maps, lines, rings and weighted paths. |
| [`lml-ext/gfx`](gfx/README.md) | Windows, Linux, macOS | Clipped XRGB rasterization, zero-CRT software SDF 2D canvas & placement math (`gfx_canvas`, `gfx_place`); Windows GDI DIB double-buffer & multi-DPI font cache (`gfx_win`) |
| [`lml-ext/img`](img/README.md) | Windows, Linux, macOS | Zero-CRT pure-IR image buffer and PNG, QOI, PFM, and Radiance RGBE (`.hdr`) codecs |
| [`lml-ext/cairo`](cairo/README.md) | Linux | Cairo HiDPI backing surface (paired with `lml-ext/gfx`) & PangoCairo UTF-8/UTF-16 text measurement and drawing |
| [`lml-ext/win`](win/README.md) | Windows | Zero-CRT Windows desktop helpers: single-instance mutex, DPI, monitors, theme/accent, DWM, startup, foreground |
| [`lml-ext/linux`](linux/README.md) | Linux | Linux desktop helpers: non-blocking single-instance Unix socket IPC & XDG Autostart `.desktop` management |
| [`lml-ext/tray`](tray/README.md) | Windows, Linux | System tray icon (`NOTIFYICONDATAW` v4 on Windows; StatusNotifierItem + DBusMenu over GDBus on Linux) |
| [`lml-ext/portal`](portal/README.md) | Linux | `xdg-desktop-portal` client over GDBus: Settings (`color-scheme`, `accent-color`), GlobalShortcuts, RemoteDesktop v2 keyboard |
| [`lml-ext/secret`](secret/README.md) | Linux | OS keyring / secret storage (`org.freedesktop.secrets` Secret Service over GDBus) |
| [`lml-ext/wayland`](wayland/README.md) | Linux | Pure-IR `libwayland-client` `ext_data_control_v1` / `zwlr_data_control_v1` clipboard & primary-selection capture |

## Runtime Contract

The portable `linalg`, `color`, `img`, `imgproc`, `exr`, `sampling`, `ply`, `mesh`, `nanovdb`, and `ptex` packages follow the same zero-CRT contract as `gfx`. They do not require a window system or a thread pool.

- **Windows** (`x64`, `arm64`): `/NODEFAULTLIB`, Win32 system DLLs only (zero CRT) for `gfx`, `img`, `win`, and `tray`.
- **Linux** (`x86_64`, `aarch64`): `lml-ext/gfx` and `lml-ext/img` are static zero-libc; desktop packages opt into `"allowCrt": true` and link only the exact system libraries they need (`linux`: `-lc` POSIX libc; `cairo`: Cairo + Pango; `tray`, `portal`, `secret`: GLib/GIO; `wayland`: `libwayland-client`).
- **macOS** (`arm64`): `-nostdlib -lSystem` for `lml-ext/gfx` and `lml-ext/img`.

See [docs/ABI.md](docs/ABI.md) for struct layouts, the dynamic Linux `@lml_linux_save_startup` contract, and single-threaded UI initialization requirements.

## Requirements

- **Requires LLVM 23+** (`clang`, `lld`, `opt`, `llvm-readobj`).

## Usage

```sh
lml add lml-ext/gfx github:lml-pkg/lml-ext@main#gfx
lml add lml-ext/tray github:lml-pkg/lml-ext@main#tray
lml decls -o build/deps.decls.ll
```

Run tests locally:

```sh
lml lint
lml test
```

See [docs/ABI.md](docs/ABI.md) for ABI and struct layout conventions.

## License

MIT — see [LICENSE](LICENSE), except where otherwise noted. Adaptations from pbrt-ports are distributed under [Apache-2.0](LICENSES/Apache-2.0.txt); see the source headers.

### Reproducible CI

`LML_BOOTSTRAP` in [CI](.github/workflows/ci.yml) selects an exact compiler
revision. Its **own** `lml.lock` supplies the bootstrap standard library in
`_lml/build/std`. The package under test still comes from this checkout with
its normal test dependencies. Update the compiler SHA only after verifying
that pair. [Upstream integration](https://github.com/lml-pkg/lml/actions/workflows/integration.yml)
checks all three branch tips independently.

## Optional Linux microbenchmarks

With Clang/LLVM 23 and a sibling `lml` checkout (or set `LML_DIR`)
plus `lml-std` (`LML_STD_DIR` defaults to `../lml-std`), run:

```sh
tools/build-bench.sh
build/microbench --check
```

The kernels cover balance/power MIS weights with varying PDFs, radical inverse
across 32 prime indices, clamped sRGB decoding and compensated 4×4 products.
`--check` verifies results without timing. To measure, replace `--check` with
separate verified physical performance-core IDs, one per worker, on an idle host.
See the [common runner](https://github.com/lml-pkg/lml/blob/main/tools/README.md#optional-linux-microbenchmarks)
for warm-up, units and interpretation. These host tools are not library dependencies.

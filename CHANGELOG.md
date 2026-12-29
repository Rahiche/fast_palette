## 0.1.1

* Fixed broken README images and doc links on `pub.dev` by switching to absolute GitHub URLs.
* Added zero-dependency native C99 streaming decoders for **GIF** (`GIF87a`/`GIF89a` LZW index counting) and uncompressed **BMP** (8/24/32-bit, strict `BI_BITFIELDS` BGRA mask validation).
* Added exact 256-level 1D grayscale quantization (`gray[256]`) on **encoded** grayscale inputs (matching the raw path; 4.4×–5.6× lower RMSE than 5-bit Wu at `K = 128`).
* Added `SOF2` Progressive JPEG guard returning `FP_ERR_UNSUPPORTED_FMT` when `forceFullJpegDecode` is set or both dimensions are `< 256px` so Flutter falls back cleanly.
* Fixed 4 UBSan signed-left-shift sites in `src/fp_jpeg.c` and added `_POSIX_C_SOURCE 200112L` in `src/fast_palette.c` for Linux `-std=c99` portability.
* Register-pinned `bitbuf`/`nbits`/`out_pos` in PNG inflate loop (`src/fp_png.c`), cutting idle macOS 4K RGBA8 PNG latency to `~57.5 ms` E2E (`55.9 ms` native C).
* Updated `PAPER.md`, `doc/BENCHMARKS.md`, and `doc/ARCHITECTURE.md` after two-model peer review with exact `CIEDE2000` (5-scene equal-weighted + 12-file tables), macOS `leaks` (`0 leaks`), `JCS_GRAYSCALE` `libjpeg-turbo` comparison, and cross-ecosystem / ambient TV lighting analysis.

## 0.1.0

* Initial release of `fast_palette`: zero-dependency C99 SIMD (`~84 KB`) palette extraction for Flutter & Dart via Dart 3.10+ Build Hooks.
* Compressed-domain JPEG DC-only decoder with 12-bit dual-symbol AC-skip automaton and Progressive JPEG `Al == 0` early exit.
* Streaming ~64 KB RAM PNG decoder with ARM64 NEON / x86-64 SSE2 scanline unfiltering and `PLTE` fast path.
* Default `PaletteMode.oklabPca` (L1-Oklab-PCA): 64 KB L1-resident AoS 4-bit exact-moment SIMD lattice + oblique Oklab Principal-Component Bipartitioning + automatic exact-palette, 256-level grayscale, and narrow-gamut guards.
* Classic fallback `PaletteMode.wuJancey` (5-bit Wu 3D moment cube + Oklab Hamerly-TIE Accelerated Jancey K-Means) and `PaletteMode.wuOnly`.
* Pure-Dart / WasmGC Web fallback, `AlignedPixelBuffer` for zero-copy 60fps streams, WCAG AA text contrast helpers, and Material 3 `ColorScheme` generation.

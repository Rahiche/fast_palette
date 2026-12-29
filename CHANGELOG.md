## Unreleased

* Rotate sample positions on large PNGs so repeating patterns retain more colors. Count every indexed pixel up to 16 MP and add `PaletteOptions.densePng` for full PNG sampling up to that limit.
* Preserve distinct colors in the parallel JPEG path when they fall into the same histogram bin. Let workers sleep while waiting for other threads and use the serial path on small machines.
* Add `PaletteOptions.refineProgressiveDc` to read progressive DC refinement scans. Honor full-resolution progressive JPEG requests in Flutter's asynchronous codec fallback.
* Check in decoder fixtures, run regression tests in CI and add a release benchmark that compares complete Material themes with cold and cached Flutter images.

## 0.2.1

* Streamlined README with real-hardware showcase visuals (living room OLED TV halo and iPhone 16 Pro demos), updated v0.2.0 Flutter benchmark chart, and moved advanced API & methodology notes to `doc/USAGE.md`.

## 0.2.0

* **DIN99d Perceptual Clustering (Default):** Switched default L1-PCA clustering coordinate space to Cui et al. (2002) `DIN99d` (`PaletteColorSpace.din99d`), cutting `K = 8/16` `CIEDE2000` RMSE by `-0.57` / `-0.44 ΔE₀₀` versus Oklab on unseen real DSLR photos — implemented identically in both the C99 SIMD engine and the pure-Dart Web fallback. (`PaletteColorSpace.oklab` remains selectable via `PaletteOptions(colorSpace: PaletteColorSpace.oklab)`.)
* **Direct-L1 64 KiB Histogram Fusion + Parallel 4-Thread `SyncDC-JPEG`:** Eliminated the intermediate `842 KiB` histogram and enabled bit-exact (`memcmp == 0`) 4-thread parallel decoding of non-restart Baseline JPEGs (`PaletteOptions(parallelJpeg: true)` by default), cutting 4K Baseline JPEG latency to `~2.0 ms` (`0.73 ms` at 1080p).
* **Single-Pass Zero-`dc_grid` Progressive JPEG `Al <= 1` Early Exit:** Decodes Scan 0 DC directly into `FpL1Hist` with `al_bias = 0` (exact grayscale neutrality) and skips ~87% of AC/refinement bytes, cutting 4K Progressive JPEG latency to `~1.5 ms` (`0.40 ms` at 1080p) at `+0.073 ΔE₀₀` mean difference.
* **120 Hz `AmbiL1Extractor` + `0.60 µs` Automatic 2.39:1 Cinema Letterbox Detection:** Added `AmbiL1Extractor`, `AmbiCrop`, `AmbiZone`, and `AmbiSmoother` for real-time 32-zone planar `NV12` ambient video/TV halos (`~88 µs` at 1080p = `11,310 FPS`, `~221 µs` at 4K) with NEON 4-lane trilinear mode (`0.44 ΔE₀₀`), automatic letterbox/pillarbox cropping (`autoCrop: true`), Oklab deadband-EMA scene-cut snapping, `NativeFinalizer` safety, and pure-Dart Web fallback.
* **Opt-In `SparseAC-DC` Micro-Accent Recovery:** Added `PaletteOptions(sparseAc: true)` for zero-double-count selective 8×8 IDCT on high-chroma micro-accents (`8.9×–34.7×` tighter recovery on small neon/UI accents at `< 0.12 ms` overhead).
* **NEON PNG Row Unfiltering & `INF_FAST_BITS=11`:** Upgraded the zero-framebuffer streaming PNG decoder with ARM NEON vector `Sub`/`Avg`/`Paeth` row unfiltering and Direct-L1 accumulation.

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

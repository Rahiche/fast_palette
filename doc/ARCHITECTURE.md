# Architecture & Trade-Offs

## Why Traditional Flutter Palette Extractors Stall

Flutter's default `ColorScheme.fromImageProvider` and classic palette packages pay four compounding costs:
1. **Full-resolution decode** (8.3M pixels on a 4K image) unless explicitly wrapped in `ResizeImage`.
2. **GPU texture upload & canvas rescale.**
3. **GPU-to-CPU pixel readback (`Image.toByteData()`),** which blocks or stalls frame pacing.
4. **Scalar Dart clustering** (often on the main UI isolate).

## How `fast_palette` Eliminates Every Bottleneck

1. **Compressed-Domain JPEG DC-Only Decoder (`src/fp_jpeg.c`):**
   * In ITU-T T.81 JPEG, each $8 \times 8$ block's unscaled DC coefficient equals $8\times$ the block's arithmetic mean (prior to DC quantization $Q_{00}$, $+128$ level shift, chroma subsampling, and `[0, 255]` RGB clamping).
   * For JPEGs where at least one dimension is $\ge 256\text{px}$, `fast_palette` decodes only the DC terms using a SWAR 64-bit bit-reader and a **12-bit Dual-Symbol Fused AC-Skip Automaton** (`skip2[4096]`, verified across 100,000 randomized AC blocks including `k = 47/48` ZRL boundaries and short-ZRL fusion with **0 mismatches**) — **zero IDCT**, beating single-threaded `libjpeg-turbo 3.1.3` NEON by **1.28×–1.42×** (`1/8 DCT`) and **1.40×–1.63×** (`read_coefficients`) on 4K/HD Baseline JPEGs, and **7.86×–8.67×** on 4K Progressive JPEGs.
   * For Progressive JPEGs (`SOF2`), non-DC bytes (`headers + Ss > 0`: **76.17%–93.05%**, median **84.04%**) are bypassed without Huffman decoding, and decoding exits immediately once exact DC precision (`Al == 0`) finishes (**30.22%–53.50%**, median **39.89%** of file bytes never scanned at all). Passing `forceFullJpegDecode: true` (or dimensions $< 256\text{px}$) on `SOF2` returns `FP_ERR_UNSUPPORTED_FMT` so Flutter falls back cleanly instead of returning DC-only.
   * Small baseline JPEGs (both dimensions $< 256\text{px}$) automatically switch to an integer $8 \times 8$ IDCT so thumbnails retain full spatial detail.
2. **Streaming Zero-Framebuffer Decoders for PNG, GIF, and BMP (`src/fp_png.c`, `src/fp_extra_formats.c`):**
   * **PNG (`src/fp_png.c`):** Self-contained RFC 1951 bulk-buffered inflate with register-pinned `bitbuf`/`nbits`/`out_pos` and 16-byte ARM64 NEON / x86-64 SSE2 vectorization for **filter 2 (`Up`)** (`None`, `Sub`, `Average`, and `Paeth` are scalar). Uses `65,600 B` `InfStream` + `2,168 B` `PngRowSink` + `30,720 B` 4K RGBA8 row buffers + `867,632 B` `FpHist` = **966,120 B (943.5 KiB) simultaneous peak heap** (**34.3× smaller** than a `31.6 MiB` 4K RGBA8 framebuffer; decode buffers are freed before `oklabPca` allocates `FpL1Bin[4096]`, so worst-case `m = 4,096` quantization peak is `998,704 B / 33.2× smaller`). Large non-interlaced PNGs apply a uniform `2×2` (1080p) / `4×4` (4K) sampling stride (`518,400` sampled pixels); sub-8-bit `PLTE`/Gray skips rows only.
   * **GIF (`src/fp_extra_formats.c`):** Streaming LZW index counter (`GIF87a`/`GIF89a`, first frame, transparency respected, zero RGBA framebuffer — `1.44 ms` native C, `1.52 ms` Flutter E2E vs. `63.27 ms` `palette_generator`).
   * **BMP (`src/fp_extra_formats.c`):** Streaming uncompressed 8/24/32-bit BMP reader with strict `BI_BITFIELDS` BGRA mask validation (`0.59–0.61 ms` native C, `0.91–1.20 ms` Flutter E2E vs. `70.9–72.7 ms` `palette_generator`).
3. **Default `L1-Oklab-PCA` Engine (`src/fp_oklab_pca.c`, `PaletteMode.oklabPca`):**
   * Replaces the `847.3 KiB` 5-bit SoA Wu cube + 3D prefix sum on raw pixel buffers with a **64.0 KiB L1-resident AoS 4-bit exact-moment lattice** (`4,096 × 16 B`). Every pixel updates `{w, sum_r, sum_g, sum_b}` in one cache-line touch using **ARM64 NEON `vaddq_u32` (scalar fallback; no SSE2 path yet)**, with zero `m2` array. *(On encoded images, `fp_quantize_encoded` decodes into `FpHist` first and then collapses into the `64 KiB` lattice.)*
   * Compacts non-empty exact-mean bins (48 encoded variants, incl. 7 gray: median **393.5**, p95 **809**, max **1,621**) into Oklab and performs **oblique Principal-Component Bipartitioning**, followed by a 3-iteration Jancey polish.
   * Three automatic guards: lossless exact-palette early exit ($\le K$ unique colors; `4 KiB` stack HT on raw path), exact **256-level 1D grayscale quantization** on both raw and encoded inputs via `gray[256]` (**4.4×–5.6× lower RMSE** than 5-bit Wu), and transparent 5-bit Wu fallback on narrow low-contrast gamuts.
   * Classic 5-bit Wu + Hamerly-TIE Accelerated Jancey K-Means remains available anytime via `PaletteOptions(mode: PaletteMode.wuJancey)`.
4. **Zero-Dependency Dart Build Hooks (`hook/build.dart`):**
   * Compiles into **`84,640 B` stripped (`-x`) / `85,864 B` unstripped** on macOS ARM64 with zero external dependencies (no Rust, no `libjpeg-turbo`, no `zlib`) and exports **7 C symbols** (`5` memory-buffer quantizers + `fp_aligned_alloc`/`fp_aligned_free`).
   * Includes `AlignedPixelBuffer` (64-byte aligned native buffer + `NativeFinalizer`) for zero-copy 60–120fps camera/video/TV ambient-lighting pipelines.

## System Requirements & Platform Support

* **SDK:** Dart `>= 3.10.0` / Flutter `>= 3.38.0` (for stable Dart Build Hooks).
* **Native Targets:** iOS, Android (`arm64-v8a`, `armeabi-v7a`, `x86_64`), macOS, Linux, and Windows build automatically with zero setup.
* **Flutter Web:** Because Flutter Web does not yet support Build Hooks native code assets, `fast_palette` automatically switches to an optimized flat-typed-array pure-Dart / WasmGC `oklabPca` engine (measured **34.6×–111.1× faster** than AOT `QuantizerCelebi`).

## Honest Technical Trade-Offs

* **Sub-8×8 Micro-Accents in JPEG DC-Only:** Elements smaller than a single `8×8` DCT block (e.g., block-aligned `3×3` px neon dots covering 14% of a block) are averaged with their surrounding block by the DC coefficient. Larger accents (`64×64` px) are preserved accurately ($\Delta E_{00} = 0.20$). Pass `forceFullJpegDecode: true` when micro-dot fidelity matters (supported natively for baseline JPEG; `SOF2` progressive falls back via Flutter codec).
* **Sequential DEFLATE Floor on 4K PNGs:** Because DEFLATE streams cannot be random-accessed or DC-skipped, 4K PNG native decode is `55.91 ms` (`57.48 ms` E2E on idle CPU vs. `68.30 ms` `ResizeImage(112)` and `70.00 ms` default `ColorScheme`), reducing peak heap **34.3×** (`33.2×` worst-case at `m = 4,096`) vs. a `31.6 MiB` framebuffer while avoiding UI-thread stalls.
* **Hardware-Codec Fallback for WebP / HEIC / AVIF:** These formats automatically fall back to Flutter's `ResizeImage(112)` codec followed by native SIMD quantization — still **1.6×–2.9× faster** than `ColorScheme` and **57.9×–75.5× faster** than `palette_generator` on 1080p–4K WebP.
* **Oklab vs. CIELAB Objective Alignment:** `fast_palette` optimizes perceptual error in **Oklab** (leading Oklab RMSE), while Material's `QuantizerCelebi` optimizes in **CIELAB** (leading `ΔE₀₀` RMSE by `0.33` on 5 unique scenes at `K = 16`, while `fast_palette` leads at `K = 64–128` vs. `Celebi 112px`).
* **Memory-Bytes ABI & SIMD Scope:** Currently accepts contiguous buffers only (no file-path, `row_stride`, YUV, or ROI API yet). `l1_add_pixel` uses NEON + scalar (no SSE2), and `fp_png.c` SIMD unfiltering accelerates filter 2 (`Up`) only.

## Academic References

* **Accelerated Jancey K-Means:** Bounds, Celebi, & Maxwell, *Journal of Electronic Imaging* (Oct 2024).
* **Hamerly's Triangle-Inequality K-Means:** G. Hamerly, *SIAM International Conference on Data Mining* (2010).
* **CIEDE2000 Color Difference:** Sharma, Wu, & Dalal, *Color Research & Application* (2005).
* **Wu's Color Quantizer:** X. Wu, *Graphics Gems II* (1991).
* **Oklab Perceptual Color Space:** B. Ottosson (2020).

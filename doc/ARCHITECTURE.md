# Architecture & Trade-Offs

## Why Traditional Flutter Palette Extractors Stall

Flutter's default `ColorScheme.fromImageProvider` and classic palette packages pay four compounding costs:
1. **Full-resolution decode** (8.3M pixels on a 4K image) unless explicitly wrapped in `ResizeImage`.
2. **GPU texture upload & canvas rescale.**
3. **GPU-to-CPU pixel readback (`Image.toByteData()`),** which blocks or stalls frame pacing.
4. **Scalar Dart clustering** (often on the main UI isolate).

## How `fast_palette` Eliminates Every Bottleneck

1. **Compressed-Domain JPEG DC-Only Decoder (`src/fp_jpeg.c`):**
   * By definition of the 2D DCT, the DC coefficient of each $8 \times 8$ block equals the exact arithmetic mean of its 64 pixels.
   * For JPEGs $\ge 256\text{px}$, `fast_palette` decodes only the DC terms using a SWAR 64-bit bit-reader and a **12-bit Double-Symbol Fused AC-Skip Automaton** (`skip2[4096]`, provably bit-exact for $k \le 47$ since max single-symbol advance is 16) that skips two consecutive AC coefficients (or AC + EOB) in a single lookup & shift — **zero IDCT**, beating `libjpeg-turbo 3.1.3` NEON 1/8 DCT by 1.25×–1.39× on Baseline JPEGs and 8.2× on Progressive JPEGs.
   * For Progressive JPEGs (`SOF2`), extraction terminates as soon as exact DC precision (`Al == 0`) is reached, skipping 85–95% of AC scan bytes.
   * For small JPEGs ($< 256\text{px}$), `fast_palette` automatically switches to an exact integer $8 \times 8$ IDCT so thumbnails retain full detail.
2. **Streaming Zero-Framebuffer PNG Decoder (`src/fp_png.c`):**
   * Self-contained RFC 1951 bulk inflate + ARM64 NEON / x86-64 SSE2 scanline unfiltering accumulates pixels directly into the 5-bit Wu histogram using only ~64 KB of RAM (avoiding a 33 MB RGBA framebuffer on 4K PNGs).
   * Indexed (`PLTE`) PNGs count palette indices directly before mapping the $\le 256$ entries.
3. **Cache-Resident Wu + Oklab Hamerly-TIE Jancey K-Means (`src/fp_quantize.c`):**
   * **Exact-palette early exit:** Images with $\le K$ unique colors return lossless exact colors with zero clustering.
   * **Grayscale 1D fast path:** Monochrome images skip the 3D prefix sum entirely.
   * **5-bit Wu 3D moment table (`33³`, ~842 KB):** Fits in L2 cache and compacts millions of pixels into exact-mean weighted bins.
   * **SIMD Oklab + Hamerly-TIE Accelerated Jancey K-Means:** 4-wide NEON/SSE2 sRGB → Oklab (branchless Newton-Raphson `cbrt`) paired with Hamerly's triangle-inequality pruning and safeguarded Jancey successive over-relaxation (Bounds, Celebi, & Maxwell, 2024).
4. **Experimental L1-Oklab-PCA Mode (`src/fp_oklab_pca.c`, `PaletteMode.experimentalOklabPca`):**
   * Replaces the 842 KB 5-bit SoA Wu cube + 3D prefix sum with a **64 KB L1-resident AoS 4-bit exact-moment lattice** (`4096 × 16 B`): every pixel updates `{w, sum_r, sum_g, sum_b}` in **one cache-line touch / one 128-bit NEON `vaddq_u32` instruction**, with zero `m2` array.
   * Compacts the ~200–500 non-empty exact-mean bins into Oklab and performs **oblique Principal-Component Bipartitioning** directly in Oklab (weighted $3 \times 3$ covariance eigenvector via power iteration + in-place hyperplane partition), followed by a 3-iteration SIMD Jancey polish.
   * Delivers **3.5×–5.3× further speedup** (`0.15 ms` at $K=16$, `0.28 ms` at $K=128$ on `256×256` — **205×–465× faster than `QuantizerCelebi`**) and **13× less RAM**, while still achieving **lower Oklab RMSE than both `QuantizerCelebi` and `palette_generator`**.

5. **Zero-Dependency Dart Build Hooks (`hook/build.dart`):**
   * Compiles cleanly into an ~83 KB native library via `native_toolchain_c` with zero external libraries (no Rust, no `libjpeg-turbo`, no `zlib`) and zero-copy `isLeaf: true` `TypedData.address` FFI calls.
   * Includes `AlignedPixelBuffer` (64-byte aligned native buffer + `NativeFinalizer`) for zero-copy 60fps camera/video pipelines.

## Honest Trade-Offs

* **4K PNGs:** Because DEFLATE streams are sequential, 4K PNG extraction (~70 ms) is only ~1.1× faster than Flutter's codec (~82 ms), though it still eliminates the 33 MB GPU/CPU framebuffer (~64 KB RAM) and runs completely off the UI thread.
* **WebP / HEIC / AVIF / GIF & `NetworkImage`:** Automatically fall back to Flutter's `ResizeImage` codec + off-thread native SIMD quantization.
* **Flutter Web:** Build Hooks do not auto-bundle native FFI on Web yet; `fast_palette` automatically switches to an optimized flat-typed-array pure-Dart / WasmGC fallback (still 7×–14.5× faster than `QuantizerCelebi`).
* **Minimum SDK:** Requires Dart `>= 3.10.0` / Flutter `>= 3.38.0` for stable Build Hooks.

## Academic References

* **Accelerated Jancey K-Means:** Bounds, Celebi, & Maxwell, *Journal of Electronic Imaging* (Oct 2024).
* **Hamerly's Triangle-Inequality K-Means:** G. Hamerly, *SIAM International Conference on Data Mining* (2010).
* **Wu's Color Quantizer:** X. Wu, *Graphics Gems II* (1991).
* **Oklab Perceptual Color Space:** B. Ottosson (2020).

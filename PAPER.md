# Sub-Millisecond Color Quantization and Compressed-Domain Palette Extraction for Mobile UI Engines

**Raouf Rahiche** · `fast_palette` Technical Note · 2026  
*Zero-Dependency C99 SIMD (`~84 KB`) · Dart 3.10+ Build Hooks · [Full Benchmark Suite](doc/BENCHMARKS.md) · [Architecture Notes](doc/ARCHITECTURE.md)*

---

## Abstract

Extracting dominant color palettes in mobile UI frameworks such as Flutter routinely takes **65–1,900 ms** on 4K photographs and stalls the UI thread, preventing real-time 60–120 Hz visual effects such as ambient video halos and fluid scrolling feeds. Profiling reveals that the dominant cost is not clustering alone, but an architectural pipeline that performs full-resolution decoding, GPU texture upload, synchronous GPU-to-CPU readback (`Image.toByteData()`), and scalar clustering on the main thread. We present **`fast_palette`**, an ~84 KB zero-dependency C99 SIMD engine bridged via Dart Build Hooks that bypasses full decoding and GPU readback altogether. By combining (1) a compressed-domain JPEG DC-only decoder accelerated with a **provably bit-exact 12-bit dual-symbol AC-skip automaton**, (2) a ~64 KB **zero-framebuffer streaming PNG accumulator**, and (3) a default **64 KB L1-resident AoS 4-bit exact-moment lattice with oblique Oklab Principal-Component Bipartitioning (`L1-Oklab-PCA`)** backed by automatic 256-level grayscale and narrow-gamut guards (plus a classic 5-bit Wu + Hamerly-TIE Jancey fallback), `fast_palette` extracts 4K Progressive JPEG palettes in **5.5 ms on iOS**, **5.7 ms on Android (AOT)**, and **3.7–3.9 ms on Apple M3** (**18×–650× faster** than existing Flutter packages) and quantizes `256×256` live frames in **0.15 ms (macOS)** to **0.56 ms (Android AOT)** while achieving **lower Oklab RMSE** than Material's `QuantizerCelebi`.

---

## 1. The Mobile Palette Bottleneck

Standard Flutter extractors (`ColorScheme.fromImageProvider`, `palette_generator`, `palette_generator_plus`, `palette_generator_master`) couple palette extraction to the rendering codec:

```mermaid
flowchart LR
  subgraph Legacy["Traditional Flutter Pipeline (65–1,900 ms)"]
    A1["Compressed Bytes"] --> A2["Full 8.3M Decode"] --> A3["33 MB GPU Upload"] --> A4["toByteData() Readback"] --> A5["Scalar Dart Clustering"]
  end
  subgraph Fast["fast_palette Native Bypass (3.9–5.7 ms, Off-Thread)"]
    B1["Compressed Bytes"] --> B2["DC-Only / Streaming Unfilter"] --> B3["L1/L2 Cache Lattice"] --> B4["NEON/SSE2 Oklab Quantizer"]
  end
```

Eliminating GPU readback and full pixel reconstruction yields an order-of-magnitude latency reduction before clustering even begins.

---

## 2. Core Contributions

### 2.1 Compressed-Domain JPEG DC-Only Decoder & 12-Bit Dual-Symbol AC-Skip Automaton (`src/fp_jpeg.c`)
By definition of the 2D Discrete Cosine Transform, the single DC coefficient of each $8 \times 8$ block equals the exact arithmetic mean of its 64 pixels. For JPEGs $\ge 256\text{px}$, `fast_palette` skips inverse DCT entirely and accumulates block DC means directly into the quantizer histogram:
* **12-Bit Dual-Symbol AC-Skip Automaton (`skip2[4096]`):** While skipping 63 AC coefficients per block, a 4,096-entry precomputed table collapses **two consecutive AC Huffman symbols** (or an AC symbol followed by EOB) into a single table lookup and bit-shift whenever zigzag index $k \le 47$ (provably bit-exact since the maximum single-symbol advance is 16, guaranteeing $k + 16 \le 63$).
* **Progressive JPEG Early Exit (`SOF2`):** Decoding halts the moment exact DC precision (`Al == 0`) is reached, skipping 85–95% of trailing AC scans.
* **Small-Image Fidelity Guard:** Images $< 256\text{px}$ automatically switch to an integer $8 \times 8$ IDCT so thumbnails retain full spatial detail.

### 2.2 Zero-Framebuffer Streaming PNG Accumulation (`src/fp_png.c`)
A self-contained RFC 1951 bulk-buffered inflate decoder paired with ARM64 NEON / x86-64 SSE2 scanline unfiltering feeds pixels directly into the quantizer histogram row-by-row using **~64 KB working memory**—eliminating 33 MB RGBA framebuffers on 4K PNGs—with an index-counting fast path for `PLTE` palettes.

### 2.3 Default `L1-Oklab-PCA` & Classic 5-Bit Wu Fallback (`src/fp_oklab_pca.c`, `src/fp_quantize.c`)
* **Default Engine (`PaletteMode.oklabPca`):** Replaces the 842 KB SoA Wu cube and 3D prefix sum with a **64 KB L1-resident AoS 4-bit exact-moment lattice** (`4,096 × 16 B`). Every pixel updates `{w, sum_r, sum_g, sum_b}` in **one cache-line touch / one 128-bit NEON `vaddq_u32`**. Non-empty exact-mean bins (~200–500 per frame) are projected into Oklab and recursively split along each cluster's **oblique principal eigenvector** (weighted $3 \times 3$ covariance power iteration + in-place hyperplane partition), followed by a 3-iteration SIMD Jancey polish. Three zero-overhead guards eliminate edge-case drawbacks: (a) lossless exact-palette early exit ($\le K$ unique colors), (b) exact 256-level 1D grayscale quantization when $K > 16$ (achieving 5.6× lower RMSE than 5-bit Wu on monochrome ramps), and (c) automatic 5-bit fallback if $> K$ distinct colors collapse into $< K$ 4-bit bins on ultra-narrow low-contrast gamuts.
* **Classic Fallback (`PaletteMode.wuJancey`):** Callers can opt into the L2-resident 5-bit Wu moment cube (`33³`, ~842 KB) + 4-wide NEON/SSE2 Oklab clustering with **Hamerly's $O(K^2)$ triangle-inequality pruning** and safeguarded **Jancey successive over-relaxation** (Bounds, Celebi, & Maxwell, 2024) at any time.

---

## 3. Experimental Results

All measurements were collected locally with cold `imageCache` via reproducible harnesses in [`benchmark/`](benchmark/) and [`example/integration_test/device_test.dart`](example/integration_test/device_test.dart).

### 3.1 End-to-End Mobile & Desktop Latency (4K Progressive JPEG, `3840×2160`, `K = 16`)

| Platform | `fast_palette` *(Isolate)* | Flutter `ColorScheme` | `ColorScheme` + `Resize(112)` | `palette_generator_plus` | `palette_generator` |
| :--- | ---: | ---: | ---: | ---: | ---: |
| **macOS (Apple M3)** | **3.91 ms** | 65.67 ms *(16.8×)* | 43.54 ms *(11.1×)* | 887.75 ms *(227×)* | 1,352.28 ms *(346×)* |
| **iOS 18.5 (Simulator)** | **5.54 ms** | 98.62 ms *(17.8×)* | 65.25 ms *(11.8×)* | 1,003.19 ms *(181×)* | 1,370.26 ms *(247×)* |
| **Android 17 (AOT Profile)** | **5.71 ms** | 241.15 ms *(42.2×)* | 127.13 ms *(22.3×)* | 3,715.78 ms *(651×)* | 1,893.72 ms *(332×)* |

### 3.2 Native C Shootout vs. `libjpeg-turbo 3.1.3` (Apple Silicon ARM64 NEON)

| Workload | `fast_palette` *(84 KB zero-dep C99)* | `libjpeg-turbo` NEON 1/8 DCT + Oklab | `libjpeg-turbo` NEON Full + Oklab |
| :--- | ---: | ---: | ---: |
| **4K Baseline JPEG** | **6.17 ms** | 7.68 ms *(1.25×)* | 36.99 ms *(6.0×)* |
| **4K Progressive JPEG** | **3.91 ms** | 32.18 ms *(8.2×)* | 60.70 ms *(15.5×)* |
| **HD Baseline JPEG** | **2.68 ms** | 3.72 ms *(1.39×)* | 7.31 ms *(2.7×)* |

### 3.3 Default `L1-Oklab-PCA` & Perceptual Quality Audit (`256×256` & 8 Full-Res Photos)

| Platform *(256×256, K = 16)* | `oklabPca` *(Default · 64 KB L1)* | `wuJancey` *(Fallback · 842 KB L2)* | `QuantizerCelebi` |
| :--- | ---: | ---: | ---: |
| **macOS (M3)** | **0.149 ms** | 0.516 ms *(3.5×)* | 69.53 ms *(465×)* |
| **iOS 18.5 (Simulator)** | **0.288 ms** | 0.528 ms *(1.8×)* | 19.80 ms *(69×)* |
| **Android 17 (AOT Profile)** | **0.557 ms** | 2.145 ms *(3.9×)* | 637.80 ms *(1,145×)* |

Across 8 full-resolution photographic benchmarks (nearest-palette RMSE against full-res ground truth, **lower is better**):
* **Full-res `fast_palette` (`K = 16`):** Oklab RMSE **`0.02243`** (JPEG DC-only: **`0.02320`**) vs. `QuantizerCelebi` (`0.02468`), `palette_generator` (`0.05433`), and `palette_generator_master` (`0.07940`).
* **Default `L1-Oklab-PCA` (`256×256`, `K = 16`):** Oklab RMSE **`0.03490`** vs. `QuantizerCelebi` **`0.03802`** — faster and perceptually tighter simultaneously, while delivering **8.3×–14.3× speedups** on worst-case 512×512 full-spectrum noise (`0.50–1.51 ms` vs `4.17–21.55 ms`) and **5.6× lower RMSE** on 256-level grayscale ramps (`0.00294` vs `0.01661`).

---

## 4. Honest Trade-Offs & Limitations

1. **Sequential DEFLATE on 4K PNGs:** `fast_palette` (~72.6 ms) is only ~1.1× faster than Flutter's native codec (~82.0 ms), though it still eliminates the 33 MB framebuffer (~64 KB RAM) and UI-thread stalls.
2. **Non-JPEG/PNG Formats:** WebP, HEIC, AVIF, GIF, and network streams fall back automatically to Flutter's `ResizeImage` codec followed by off-thread SIMD quantization.
3. **Flutter Web:** Build Hooks do not yet auto-bundle native FFI on Web; `fast_palette` switches transparently to a flat-typed-array pure-Dart / WasmGC fallback (still 7×–14× faster than `QuantizerCelebi`).
4. **SDK Requirement:** Requires Dart `>= 3.10.0` / Flutter `>= 3.38.0` for stable Build Hooks.

---

## 5. Reproducibility & References

```bash
flutter test                                                 # Unit + parity + edge-case tests
cd benchmark && flutter test test/benchmark_suite_test.dart  # End-to-end & RMSE benchmarks
cd benchmark && flutter test test/experimental_pca_bench_test.dart
```

* Bounds, S., Celebi, M. E., & Maxwell, J. (2024). *Accelerated Jancey K-Means*. Journal of Electronic Imaging.
* Hamerly, G. (2010). *Making k-means even faster*. SIAM International Conference on Data Mining (SDM).
* Ottosson, B. (2020). *A perceptual color space for image processing (Oklab)*.
* Wu, X. (1991). *Efficient statistical computations for optimal color quantization*. Graphics Gems II.

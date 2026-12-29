# Sub-Millisecond Color Quantization and Compressed-Domain Palette Extraction for Real-Time UI and Ambient Lighting Systems

> This paper documents v0.1.1. See the [release benchmark](doc/BENCHMARKS.md) for current DIN99d results, including theme creation and a cached-thumbnail comparison.

**Raouf Rahiche** · `fast_palette` Technical Paper (`v0.1.1`) · December 2026  
*Zero-Dependency C99 (`84.6 KB` stripped) · Dart 3.10+ Build Hooks · [Full Benchmark Tables](doc/BENCHMARKS.md) · [Architecture Notes](doc/ARCHITECTURE.md) · [Live Demo](https://rahiche.github.io/fast_palette/)*

---

## Abstract

Extracting dominant color palettes in mobile UI frameworks routinely takes **15.5–4,763 ms** on HD–4K images and frequently stalls the UI thread, making real-time 60–120 Hz experiences—such as scrolling media galleries, camera-reactive interfaces, and physical TV ambient bias lighting—impractical. Profiling shows that the dominant cost is architectural rather than algorithmic: standard extractors decode full-resolution bitmaps, upload textures to the GPU, perform synchronous GPU-to-CPU pixel readback (`Image.toByteData()`), and run scalar clustering in managed code.

We present **`fast_palette`**, a **zero-dependency C99 library** (`84,640 B` stripped `-x` / `85,864 B` unstripped on macOS ARM64) exporting **7 C symbols** (`src/fast_palette.h`: 5 quantization entrypoints + 2 64-byte aligned buffer helpers) bridged into Flutter via Dart Build Hooks. It combines: (1) a compressed-domain JPEG DC-only decoder with a **12-bit dual-symbol fused AC-skip automaton** (`skip2[4096]`, verified with **0 mismatches across 100,000 randomized AC blocks**, including short-ZRL `k = 47/48` fusion), (2) zero-framebuffer streaming decoders for **PNG** (register-pinned RFC 1951 inflate + NEON/SSE2 `Up`-filter unfiltering), **GIF** (`GIF87a`/`GIF89a` LZW index counting), and **BMP** (8/24/32-bit uncompressed, strict `BI_BITFIELDS` mask validation), and (3) a default **64 KiB L1-resident AoS 4-bit exact-moment lattice paired with oblique Oklab Principal-Component Bipartitioning (`L1-Oklab-PCA`)**, guarded against edge cases by lossless exact-palette exit, exact **256-level 1D grayscale quantization** (raw and encoded paths), and automatic 5-bit narrow-gamut fallback.

Across **macOS M3 (JIT debug with asserts vs. `-O3` C)**, **iOS 18.5 Simulator (virtualized JIT debug)**, and **Android 17 Emulator (virtualized AOT `--profile`)**, `fast_palette` extracts **4K Progressive JPEG** palettes in **4.26 ms (macOS)**, **4.67 ms (iOS Sim)**, and **7.54 ms (Android AOT)**—**15.0×–23.8× faster** than default `ColorScheme.fromImageProvider`, **9.9×–13.1× faster** than `ResizeImage(112)`, and **177×–510× faster** than `palette_generator` / `palette_generator_plus`. On raw `256×256` real-photo frames, `L1-Oklab-PCA` runs in **0.139 ms (Dart AOT)**, **0.218 ms (iOS Sim)**, and **0.319 ms (Android AOT)**—**101.5×–273.5× faster** than warmed-up `QuantizerCelebi` at `K = 16`, and **136.5×–522.0× faster** at `K = 128`. Against single-threaded **ARM64 NEON `libjpeg-turbo 3.1.3`**, our zero-dependency decoder is **1.28×–1.42× faster** than `1/8 DCT` (`JDCT_IFAST` or default) on 4K/HD Baseline JPEGs, **1.40×–1.63× faster** than `jpeg_read_coefficients()`, **7.86×–8.67× faster** than `1/8 DCT` / `read_coefficients` on 4K Progressive JPEGs, and **2.70×–16.06× faster** than full-resolution `IFAST` decode (`4.53×` on 4K grayscale using `JCS_GRAYSCALE`). We also report every unfavorable finding honestly, including **sub-8×8 micro-dot attenuation** in JPEG DC-only mode, a **0.27–0.33 $\Delta E_{00}$ RMSE edge** for CIELAB-optimizing `QuantizerCelebi` at `K = 16` (reversed at `K = 64–128` against `112px` `Celebi`), **5-scene provenance** of our 12-file quality corpus, and virtualized mobile caveats.

---

## 1. The Palette Pipeline Bottleneck

Conventional Flutter extractors (`ColorScheme.fromImageProvider`, discontinued `palette_generator`, `palette_generator_plus`, and `palette_generator_master`) couple color extraction to the rendering codec:

```mermaid
flowchart LR
  subgraph Legacy["Traditional Managed Pipeline (15.5–4,763 ms)"]
    A1["Compressed Bytes"] --> A2["Full 8.3M Decode"] --> A3["31.6 MiB GPU Upload"] --> A4["toByteData() Readback"] --> A5["Scalar Dart Clustering"]
  end
  subgraph Fast["fast_palette Native Bypass (2.9–7.5 ms JPEG, Off-Thread)"]
    B1["Compressed Bytes"] --> B2["DC-Only / Stream Unfilter"] --> B3["L1/L2 Cache Lattice"] --> B4["Oklab Quantizer (NEON / Scalar)"]
  end
```

Eliminating full pixel reconstruction and GPU readback removes the dominant latency before quantization even starts, while running the C call inside a worker isolate prevents UI-thread jank.

---

## 2. Core Architecture & Verified Properties

### 2.1 Compressed-Domain JPEG DC-Only Decoder (`src/fp_jpeg.c`)
In ITU-T T.81 JPEG, the unscaled DC coefficient of each $8 \times 8$ block equals **$8\times$ the block's arithmetic mean** (prior to DC quantization by $Q_{00}$, $+128$ level shifting, chroma subsampling such as 4:2:0/4:2:2, and `[0, 255]` RGB clamping). When at least one image dimension is $\ge 256\text{px}$ (and `forceFullJpegDecode` is false), `fast_palette` skips inverse DCT entirely and accumulates dequantized DC block averages directly into `FpHist`. Small JPEGs (both dimensions $< 256\text{px}$) automatically switch to an integer $8 \times 8$ IDCT.

* **12-Bit Dual-Symbol Fused AC-Skip Automaton (`skip2[4096]`):** Skipping the 63 AC coefficients per block dominates Baseline JPEG decode time. For zigzag index $k \le 47$, a 4,096-entry lookup table collapses **two consecutive AC Huffman symbols** (or an AC symbol followed by EOB) into one lookup and bit-shift. Because the maximum single-symbol zigzag advance is 16 (`ZRL`, `0xF0`), $k + k_1 \le 63 < 64$ holds for every non-EOB first symbol (fused two-symbol entries advance up to $k_1 + k_2 = 32$), falling back to a 9-bit single-symbol table for $k \in [48, 63]$. Verified against a reference 1-symbol `jhuff_decode` skipper across **100,000 randomized AC blocks**—including **1,249 `k = 47/48` ZRL boundary hits** and a custom **short-ZRL (3-bit `0xF0`)** Huffman table exercising true `ZRL + sym2` fusion: **0 mismatches, 0 edge mismatches, 0 short-ZRL-fused mismatches**.
* **Progressive JPEG (`SOF2`) Early Exit & Guard:** Non-DC scans (`Ss > 0`) are skipped using `memchr(0xFF)` without Huffman decoding until all components reach exact DC precision (`Al == 0`), at which point decoding exits immediately. When `FP_FLAG_FORCE_FULL_DECODE` is set or both dimensions are $< 256\text{px}$, `SOF2` now explicitly returns `FP_ERR_UNSUPPORTED_FMT` so Flutter falls back cleanly instead of silently returning DC-only. Across **10 libjpeg-turbo multi-scan Progressive JPEGs** (true even-`N` medians):
  * **Non-DC bytes (headers + `Ss > 0`):** `min = 76.17%`, **`median = 84.04%`**, `max = 93.05%`.
  * **Bytes never even scanned after `Al == 0`:** `min = 30.22%`, **`median = 39.89%`**, `max = 53.50%`.

### 2.2 Zero-Framebuffer Streaming Decoders: PNG, GIF, and BMP (`src/fp_png.c`, `src/fp_extra_formats.c`)
* **PNG (`src/fp_png.c`):** Self-contained RFC 1951 bulk-buffered inflate with register-pinned `bitbuf`/`nbits`/`out_pos` inside the hot LZ77 literal loop and 16-byte ARM64 NEON / x86-64 SSE2 vectorization for **filter 2 (`Up`)** (`None`, `Sub`, `Average`, and `Paeth` are scalar). Supports RGB8/16, RGBA8/16, Gray8/16, `PLTE` indexed (direct index counting), `tRNS`, and Adam7 interlacing. All rows of non-interlaced PNGs are unfiltered (required by PNG prediction); for histogram accumulation on large non-interlaced images ($> 512\times 512$), 8-bit/16-bit truecolor applies a uniform **`2×2` stride at 1080p** and **`4×4` stride at 4K** (`518,400` sampled pixels), while sub-8-bit `PLTE`/Gray skips rows only (not columns).
* **GIF (`src/fp_extra_formats.c`):** Streaming `GIF87a`/`GIF89a` LZW decoder counting first-frame palette indices directly into `counts[256]` (handling transparency and interlacing with zero RGBA framebuffer; dead `code_len` stack array removed in `v0.1.1`).
* **BMP (`src/fp_extra_formats.c`):** Streaming uncompressed 8-bit indexed, 24-bit BGR, and 32-bit BGRA/RGBX reader. `BI_BITFIELDS` (`compression == 3`) strictly validates standard BGRA masks (`0x00FF0000 / 0x0000FF00 / 0x000000FF`) and returns `FP_ERR_UNSUPPORTED_FMT` on non-standard masks.

### 2.3 Default `L1-Oklab-PCA` Engine & Exact Guards (`src/fp_oklab_pca.c`)
Replacing the 847.3 KiB 5-bit Wu SoA cube and 3D prefix sum on raw pixel inputs, `PaletteMode.oklabPca` (default) uses a **64.0 KiB L1-resident AoS 4-bit exact-moment lattice** (`4,096 × 16 B`). Each pixel updates `{w, sum_r, sum_g, sum_b}` in one cache-line touch using **ARM64 NEON `vaddq_u32` (scalar fallback on x86/other targets; no SSE2 path yet)** with zero `m2` array. *(Note: `fp_quantize_encoded` still decodes into `FpHist` first, then collapses into the `64 KiB` lattice for `oklabPca`.)* Across **48 encoded variants** derived from our 5 source scenes (incl. 7 grayscale variants; true even-`N` medians):
* **Non-empty 4-bit bins:** `min = 15` *(color-only `min = 119`)*, **`median = 393.5`**, `p95 = 809`, `max = 1,621`.
* **Non-empty 5-bit bins:** `min = 29` *(color-only `min = 188`)*, **`median = 1,510.5`**, `p95 = 2,840`, `max = 8,623`.

Non-empty exact-mean bins are projected to Oklab and recursively split along each cluster's **oblique principal eigenvector** (weighted $3 \times 3$ covariance via power iteration), followed by a 3-iteration 4-wide NEON/scalar Jancey polish. Three automatic guards handle edge cases:
1. **Exact-palette early exit:** Images with $\le K$ unique opaque colors return lossless exact colors (0 clustering iterations).
2. **Exact 256-level 1D grayscale path ($K > 16$):** Raw inputs AND encoded inputs (via `gray[256]` inside `FpHist`, added in `v0.1.1`) bypass the 16-bin 4-bit diagonal limit. On a synthetic 256-level grayscale ramp at `K = 128`, raw `oklabPca` achieves **Oklab RMSE `0.00294`** (**5.6× lower** than 5-bit Wu's `0.01661`), and encoded grayscale PNG achieves **`0.00251`** (**4.4× lower** than 5-bit Wu's `0.01107`).
3. **Narrow-gamut fallback:** If $> K$ distinct exact colors collapse into $< K$ 4-bit bins (e.g., low-contrast gradients), execution delegates transparently to 5-bit Wu + Hamerly-TIE Jancey (`PaletteMode.wuJancey`, still selectable directly).

### 2.4 API Surface, Memory Audit, and Safety Verification
`src/fast_palette.h` exports **7 C symbols** operating strictly on caller-provided **in-memory buffers** (no file-path, `row_stride`, YUV planar, or ROI API yet): `fp_quantize_rgba`, `fp_quantize_bgra`, `fp_quantize_rgb`, `fp_quantize_argb`, `fp_quantize_encoded`, `fp_aligned_alloc`, and `fp_aligned_free`.

Compiled cleanly under Apple Clang 17.0.0 (`-std=c99 -O3 -Wall -Wextra -Werror -Wshadow -pedantic`: **0 warnings**; `-D_POSIX_C_SOURCE=200112L` added in `src/fast_palette.c` for Linux `-std=c99` `posix_memalign` portability). Shared library size on macOS ARM64: **`85,864 B` unstripped**, **`84,640 B` stripped (`strip -x`)**. Verified under **AddressSanitizer + UndefinedBehaviorSanitizer (`halt_on_error=1`)** across **59/59 JPEG/PNG/synthetic corpus files**, **3/3 GIF/BMP files**, **100,000 randomized AC blocks**, **685 mutated/corrupt JPEG & PNG inputs**, and **300 mutated/truncated GIF & BMP inputs**: **0 ASan/UBSan errors**. Independently verified with macOS **`leaks --atExit`** on both `verify_c_claims` and `verify_extra_formats`: **`0 leaks for 0 total leaked bytes`**. *(Note: during this audit, UBSan caught 4 signed-left-shift sites in `src/fp_jpeg.c`—`(-1 << s)`, `fp_idct_8x8`, and `dc_pred << al`—all fixed using unsigned/multiplicative forms in `v0.1.1`.)*

| Structure / Working Buffer | Exact `sizeof` / Allocation | Location | Notes |
| :--- | ---: | :--- | :--- |
| `FpHist` (5-bit Wu + exact HT + `gray[256]`) | **867,632 B (847.3 KiB)** | Heap | Allocated on encoded decode & `wuJancey` |
| `FpL1Bin[4096]` (4-bit AoS L1 lattice) | **65,536 B (64.0 KiB)** | Heap | Used directly on raw `oklabPca` (+ after `FpHist` on encoded) |
| 32-bit exact hash table (raw `oklabPca`) | **4,096 B (4.0 KiB)** | Stack | Not heap-allocated |
| `JpegDec` (incl. 8 × `JpegHuff` = `10,644 B`) | **85,788 B (83.8 KiB)** | Heap | Transient during JPEG decode |
| `InfStream` (incl. `65,536 B` staging buf) | **65,600 B (64.1 KiB)** | Heap | 32 KiB LZ77 window + 32 KiB linear output chunk |
| `InfHuff × 3` (`2,660 B` each, in `inf_run`) | **7,980 B (7.8 KiB)** | Stack | Transient during inflate |
| `PngRowSink` | **2,168 B (2.1 KiB)** | Heap | Metadata + `plte_counts[256]` |
| PNG 4K RGBA8 2× row buffers | **30,720 B (30.0 KiB)** | Heap | `2 × 3,840 × 4 B` (`15,360 B` at 1080p) |
| **Total peak heap — 4K RGBA8 PNG (`wuJancey`)** | **966,120 B (943.5 KiB)** | Heap | **34.3× smaller** than `33,177,600 B (31.6 MiB)` framebuffer |
| **Total peak heap — 4K RGBA8 PNG (`oklabPca`)** | **966,120 B (943.5 KiB)**\* | Heap | Identical on 4K photo (`m=542`); `998,704 B` (`33.2×`) worst-case at `m=4,096` |
| 4K Progressive 4:2:0 `dc_grid` | **388,800 B (379.7 KiB)** | Heap | Transient during `SOF2` DC reconstruction |

*\*`fp_decode_png_to_hist` frees `InfStream`, `PngRowSink`, and `2× row bufs` (`98,488 B` total) before `fp_quantize_oklab_pca_hist` allocates `FpL1Bin[4096]` (`65,536 B`) + `FpOklabPt[m]` (`8,672 B` on `png_4k_rgba.png`, `m = 542`), so decode peak (`966,120 B`) exceeds quantization peak (`941,840 B`). Only on extreme high-bin images (`m > 2,059`) does quantization peak dominate, reaching `998,704 B (975.3 KiB)` at `m = 4,096`.*

---

## 3. Experimental Methodology & Results

**Test Environment:** Host **Apple M3**, macOS **26.3 (`25D5087f`)**, **Flutter 3.47.5 / Dart 3.13.4**, **Apple Clang 17.0.0**, **`libjpeg-turbo 3.1.3`** (Homebrew, ARM64 NEON, single-threaded). Mobile targets are **iOS 18.5 Simulator (`iPhone 16 Pro`, JIT debug with `-O3` C)** and **Android 17 Emulator (`Pixel_10a`, `arm64-v8a`, AOT `--profile`)**, both **virtualized on the Apple M3 host**—physical mobile silicon will exhibit different absolute latencies. All end-to-end Flutter benchmarks clear `imageCache` before every run. **macOS E2E benchmarks run Dart JIT debug (with asserts enabled) against `-O3` C**; standalone raw quantizer numbers use true AOT via `dart build cli`. All medians use exact even-`N` averaging (`0.5 × (t[N/2-1] + t[N/2])`).

### 3.1 End-to-End Compressed Image Latency (`K = 16`, Median ms, Cold Cache)
*(macOS runs `N = 15 / 3w` for `fast_palette` & `ColorScheme`, `N = 10 / 2w` for `palette_gen_master`, `N = 8 / 2w` for `palette_gen` & `plus`.)*

| Platform & Workload | `fast_palette` (`oklabPca`) | `fast_palette` (`wuJancey`) | `ColorScheme` (def) | `ColorScheme` (`Resize 112`) | `palette_gen_master` | `palette_gen_plus` | `palette_gen` *(disc.)* |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **macOS M3** *(JIT)* · 4K Prog JPEG | **4.26** *(p95 5.92)* | 4.08 | 63.98 *(15.0×)* | 42.27 *(9.9×)* | 95.85 *(22.5×)* | 753.36 *(176.8×)* | 1,870.77 *(439.0×)* |
| **macOS M3** *(JIT)* · 4K Base JPEG | **5.29** *(p95 6.16)* | 5.61 | 46.91 *(8.9×)* | 24.18 *(4.6×)* | 80.77 *(15.3×)* | 735.70 *(139.0×)* | 1,850.47 *(349.5×)* |
| **macOS M3** *(JIT)* · HD Base JPEG | **2.91** *(p95 4.96)* | 2.99 | 23.67 *(8.1×)* | 20.46 *(7.0×)* | 15.53 *(5.3×)* | 126.65 *(43.6×)* | 258.83 *(89.0×)* |
| **macOS M3** *(JIT)* · 1080p RGBA8 PNG | **19.40** *(p95 19.98)* | 19.62 | 33.61 *(1.7×)* | 33.37 *(1.7×)* | 30.66 *(1.6×)* | 235.02 *(12.1×)* | 507.25 *(26.1×)* |
| **macOS M3** *(JIT)* · 4K RGBA8 PNG | **57.48** *(p95 60.05)* | 57.60 | 70.00 *(1.2×)* | 68.30 *(1.2×)* | 101.22 *(1.8×)* | 764.38 *(13.3×)* | 1,881.72 *(32.7×)* |
| **iOS 18.5 Sim** · 4K Prog JPEG | **4.67** *(p95 4.94)* | 4.25 | 83.72 *(17.9×)* | 54.56 *(11.7×)* | — | 853.49 *(182.7×)* | 1,296.81 *(277.6×)* |
| **iOS 18.5 Sim** · 4K Base JPEG | **6.03** *(p95 6.81)* | 5.53 | 61.83 *(10.3×)* | 28.47 *(4.7×)* | — | 802.19 *(133.0×)* | 1,292.35 *(214.3×)* |
| **iOS 18.5 Sim** · HD Base JPEG | **3.77** *(p95 6.07)* | 3.25 | 29.55 *(7.8×)* | 28.26 *(7.5×)* | — | 157.83 *(41.8×)* | 188.30 *(49.9×)* |
| **iOS 18.5 Sim** · PNG (`640×360`) | **3.39** *(p95 4.36)* | 3.44 | 22.47 *(6.6×)* | 23.99 *(7.1×)* | — | 58.05 *(17.1×)* | 51.28 *(15.1×)* |
| **Android 17 AOT** · 4K Prog JPEG | **7.54** *(p95 9.04)* | 7.11 | 179.13 *(23.8×)* | 98.86 *(13.1×)* | — | 3,844.93 *(510.1×)* | 1,730.05 *(229.5×)* |
| **Android 17 AOT** · 4K Base JPEG | **7.34** *(p95 8.50)* | 7.10 | 123.02 *(16.8×)* | 44.01 *(6.0×)* | — | 4,763.46 *(649.3×)* | 1,788.79 *(243.8×)* |
| **Android 17 AOT** · HD Base JPEG | **3.51** *(p95 7.77)* | 3.67 | 71.79 *(20.5×)* | 50.29 *(14.3×)* | — | 526.27 *(150.1×)* | 333.41 *(95.1×)* |
| **Android 17 AOT** · PNG (`640×360`) | **3.91** *(p95 4.91)* | 4.50 | 37.46 *(9.6×)* | 46.97 *(12.0×)* | — | 110.33 *(28.2×)* | 65.36 *(16.7×)* |

*Note:* `palette_generator` (`0.3.3+7`) is officially **discontinued** on pub.dev. On encoded JPEGs, `wuJancey` edges `oklabPca` by ~0.2–0.5 ms on iOS Sim / Android AOT because `fp_quantize_oklab_pca_hist` performs an extra 5-bit → 4-bit collapse pass after decoding into `FpHist`; on raw pixel buffers (§3.4), `oklabPca` is **1.3×–5.5× faster**. On idle CPU, `4K RGBA8 PNG` E2E (`57.48 ms`) adds only **~1.6 ms** over native C (`55.91 ms`) via `Isolate.run` buffer transfer (under heavy background load earlier runs saw higher isolate-copy latency).

### 3.2 Extra Formats on macOS M3 (Idle CPU, Cold Cache)
*(`N = 12 / 3w` for `fast_palette`, `N = 10 / 2w` for `ColorScheme`, `N = 6 / 1w` for `palette_gen_master` & `palette_gen`.)*

| Workload & Path | `fast_palette` | `ColorScheme` (def) | `ColorScheme` (`Resize 112`) | `palette_gen_master` | `palette_gen` *(disc.)* |
| :--- | ---: | ---: | ---: | ---: | ---: |
| **GIF (`640×360`, native LZW)** | **1.52 ms** *(p95 1.78)* | 8.54 ms *(5.6×)* | 6.94 ms *(4.6×)* | 2.52 ms *(1.7×)* | 63.27 ms *(41.7×)* |
| **BMP 24-bit (`640×360`, native)** | **1.20 ms** *(p95 2.14)* | 17.84 ms *(14.8×)* | 17.83 ms *(14.8×)* | 2.57 ms *(2.1×)* | 72.73 ms *(60.4×)* |
| **BMP 32-bit (`640×360`, native)** | **0.91 ms** *(p95 2.87)* | 17.05 ms *(18.8×)* | 17.97 ms *(19.8×)* | 2.84 ms *(3.1×)* | 70.87 ms *(78.2×)* |
| **WebP 1080p (codec fallback)** | **8.19 ms** *(p95 8.71)* | 23.63 ms *(2.9×)* | 21.87 ms *(2.7×)* | 20.68 ms *(2.5×)* | 473.82 ms *(57.9×)* |
| **WebP 4K (codec fallback)** | **23.94 ms** *(p95 24.47)* | 43.90 ms *(1.8×)* | 37.35 ms *(1.6×)* | 74.89 ms *(3.1×)* | 1,807.93 ms *(75.5×)* |
| **PNG 4K RGBA8 (native stream)** | **58.00 ms** *(p95 61.68)* | 69.49 ms *(1.2×)* | 67.94 ms *(1.2×)* | 98.34 ms *(1.7×)* | 1,884.38 ms *(32.5×)* |

### 3.3 Fair Native C Shootout vs. `libjpeg-turbo 3.1.3` (Apple M3 NEON, Single-Threaded, `N = 40`, 5 Warmup)

| JPEG (`4K = 3840×2160`) | `fast_palette` (`oklabPca`, med / IQR) | `libjpeg-turbo` `1/8 DCT` (def) | `libjpeg-turbo` `1/8 DCT` (`IFAST`) | `read_coefficients` DC | Full Decode (`IFAST`, `N = 20`) |
| :--- | ---: | ---: | ---: | ---: | ---: |
| **4K Baseline Q75 4:2:0** | **4.82 ms** `[4.76..5.32]` | 6.47 ms *(1.34×)* | 6.29 ms *(1.31×)* | 7.27 ms *(1.51×)* | 34.02 ms *(7.06×)* |
| **4K Baseline Q90 4:2:0** | **5.07 ms** `[4.96..5.44]` | 6.82 ms *(1.35×)* | 6.78 ms *(1.34×)* | 7.50 ms *(1.48×)* | 34.89 ms *(6.88×)* |
| **4K Baseline Q85 4:4:4** | **7.18 ms** `[6.94..7.62]` | 9.29 ms *(1.29×)* | 9.17 ms *(1.28×)* | 10.03 ms *(1.40×)* | 38.97 ms *(5.43×)* |
| **4K Baseline Q85 Gray** | **3.55 ms** `[3.51..3.72]` | 5.04 ms *(1.42×)* | 5.04 ms *(1.42×)* | 5.80 ms *(1.63×)* | 16.09 ms *(4.53×)*\* |
| **4K Progressive Q75 4:2:0** | **3.57 ms** `[3.53..3.91]` | 28.05 ms *(7.86×)* | 28.11 ms *(7.88×)* | 28.18 ms *(7.90×)* | 55.14 ms *(15.46×)* |
| **4K Progressive Q90 4:2:0** | **3.69 ms** `[3.59..4.00]` | 31.94 ms *(8.65×)* | 32.02 ms *(8.67×)* | 31.95 ms *(8.66×)* | 59.27 ms *(16.06×)* |
| **HD Baseline (`1344×756`)** | **2.47 ms** `[2.44..2.61]` | 3.46 ms *(1.40×)* | 3.44 ms *(1.39×)* | 3.49 ms *(1.41×)* | 6.67 ms *(2.70×)* |

*\*Uses `JCS_GRAYSCALE` (fixing a prior run that unnecessarily expanded grayscale to RGB, which previously inflated full decode to `36.80 ms` / `10.48×`).*

### 3.4 Fair Raw-Pixel Quantizer Benchmarks (Real Photos, Warmed-Up AOT & Mobile)

| Platform & Input | `oklabPca` (C99) | `wuJancey` (C99) | Pure-Dart `oklabPca` | `QuantizerCelebi` |
| :--- | ---: | ---: | ---: | ---: |
| **Dart AOT (`dart build cli`)** · 4 photos, `112×112, K=16` | **0.070 ms** *(p95 0.086)* | 0.318 ms *(4.53×)* | 0.309 ms *(34.58× vs Celebi)* | 10.702 ms *(152.33×)* |
| **Dart AOT (`dart build cli`)** · 4 photos, `112×112, K=128` | **0.165 ms** *(p95 0.187)* | 0.737 ms *(4.46×)* | 0.658 ms *(66.03× vs Celebi)* | 43.428 ms *(262.60×)* |
| **Dart AOT (`dart build cli`)** · 4 photos, `256×256, K=16` | **0.139 ms** *(p95 0.168)* | 0.489 ms *(3.53×)* | 0.649 ms *(58.43× vs Celebi)* | 37.951 ms *(273.52×)* |
| **Dart AOT (`dart build cli`)** · 4 photos, `256×256, K=128` | **0.270 ms** *(p95 0.283)* | 1.486 ms *(5.51×)* | 1.138 ms *(111.12× vs Celebi)* | 126.428 ms *(468.68×)* |
| **iOS 18.5 Sim** · `hd_baseline.jpg`, `256×256, K=16` | **0.218 ms** *(p95 0.272)* | 0.456 ms *(2.1×)* | — | 22.177 ms *(101.5×)* |
| **iOS 18.5 Sim** · `hd_baseline.jpg`, `256×256, K=128` | **0.309 ms** *(p95 0.342)* | 0.738 ms *(2.4×)* | — | 42.240 ms *(136.5×)* |
| **Android 17 AOT** · `hd_baseline.jpg`, `256×256, K=16` | **0.319 ms** *(p95 3.787)*\* | 0.428 ms *(1.3×)* | — | 71.398 ms *(224.2×)* |
| **Android 17 AOT** · `hd_baseline.jpg`, `256×256, K=128` | **0.283 ms** *(p95 0.376)* | 0.837 ms *(3.0×)* | — | 147.998 ms *(522.0×)* |

*\*`D/ProfileInstaller: Installing profile` executed on the emulator immediately before the `K = 16` loop, causing the `p95 = 3.787 ms` tail spike (subsequent `K = 128` `p95` was `0.376 ms`).*

### 3.5 Perceptual Quality: Exact `CIEDE2000` (5 Unique Scenes & 12 Encoded Files, Lower Is Better)

**Dataset Provenance Disclosure:** Our 12-file evaluation set derives from **5 unique source scenes**: `photo_4k_baseline` accounts for **5/12 files** (incl. pre-quantized `pal8` `real_sample_indexed.png`), `tokyo` 2×, `wave` 2×, `aurora` 2× (incl. grayscale `base_aurora_q85_gray.jpg`), and `botanical` 1×. To prevent scene pseudoreplication, we report **both** the **equal-scene-weighted 5-scene mean** (zero duplicates, zero `pal8`) and the **12-file mean ± SD + per-pixel `p95` `ΔE₀₀`**, using exact CIE rational constants (`216/24389`, `841/108`), **exact `CIEDE2000` across ALL `K` (no shortcut)**, aspect-preserving linear `112px`/`256px` downscales, and same-resolution `fast_palette (112)` controls. Full `K = 8, 16, 64, 128` tables are in [doc/BENCHMARKS.md](doc/BENCHMARKS.md).

| Method (`K = 16`, **5 Unique Scenes Equal-Weighted**, RMSE) | Oklab RMSE | $\Delta E_{76}$ RMSE | $\Delta E_{00}$ RMSE ± SD | $\Delta E_{00}$ p95 | sRGB RMSE |
| :--- | ---: | ---: | ---: | ---: | ---: |
| **`fast_palette` `oklabPca` (Full-Res)** | **0.03258** | 8.034 | 6.089 ± 1.12 | 11.62 | 18.59 |
| **`fast_palette` `oklabPca` (`112px` ctrl)** | 0.03367 | 8.059 | 6.019 ± 1.18 | 11.21 | 19.06 |
| **`fast_palette` `oklabPca` (Encoded / DC)** | 0.03354 | 8.098 | 6.150 ± 1.31 | 11.48 | 18.84 |
| **`fast_palette` `wuJancey` (Full-Res)** | **0.03219** | 7.985 | 6.009 ± 1.15 | 11.42 | **18.13** |
| **`fast_palette` `wuJancey` (`112px` ctrl)** | 0.03414 | 7.902 | 5.997 ± 1.19 | 11.19 | 18.58 |
| `QuantizerCelebi` (`112px`) | 0.03736 | 7.583 | 5.761 ± 1.04 | 10.38 | 19.50 |
| `QuantizerCelebi` (`256px`) | 0.03682 | **7.415** | **5.662 ± 0.92** | **10.21** | 19.18 |
| `QuantizerWu` (`256px`) | 0.03527 | 7.881 | 5.890 ± 1.19 | 10.64 | 18.45 |
| `palette_generator` (`112px`, *disc.*) | 0.04852 | 11.071 | 8.121 ± 1.15 | 14.31 | 25.60 |
| `palette_generator_master` (`112px`) | 0.08197 | 14.316 | 11.461 ± 3.81 | 25.60 | 43.46 |
| `palette_generator_plus` (`112px`) | 0.08154 | 16.793 | 12.520 ± 7.91 | 20.52 | 44.72 |

**Objective Alignment & Accent Preservation:**
* Each quantizer leads slightly in its own optimization space: on 5 unique scenes at `K = 16`, `fast_palette` `oklabPca` wins **Oklab RMSE** (`0.03258` vs. `0.03736` for `Celebi 112px`), while CIELAB-optimizing `QuantizerCelebi (112px)` leads **$\Delta E_{00}$ RMSE by `0.328`** (`5.761` vs. `6.089`; `0.274` on the 12-file set: `4.883` vs. `5.157`). *(This is a difference in mean pixel-reconstruction RMSE—not a per-pixel JND guarantee.)* At higher palette sizes (`K = 64, 128`), `fast_palette` `oklabPca` (full-res) slightly edges `Celebi (112px)` on **$\Delta E_{00}$ RMSE too** (`K=64`: `3.547` vs. `3.571`; `K=128`: `2.783` vs. `2.852`).
* **DC-only vs. Full IDCT on real JPEGs (`K = 16`):** Across 6 real JPEGs (incl. `k4_base_q50_420.jpg`), DC-only differs from full IDCT by **`−0.127` to `+0.196` $\Delta E_{00}$ RMSE**.
* **Micro-accent stress test (`syn_neon_accent`, `K = 16`, block-aligned `3×3` cyan dots):** A `1.5%` vivid magenta block (`64×64` px) is preserved cleanly in DC-only mode ($\Delta E_{00} = 0.20$). However, sub-8×8 `3×3` px cyan dots (`14%` of one `8×8` DCT block) are averaged with the dark background in DC-only mode (**$\Delta E_{00} = 67.40$** on 4:4:4, **`72.86`** on 4:2:0). On raw pixels, `oklabPca` achieves **`1.94`** vs. `Celebi`'s **`1.27`** on 4:4:4, and **`5.50`** vs. `Celebi`'s **`7.52`** on 4:2:0.

---

## 4. System Requirements & Platform Support

* **SDK Requirements:** Dart `>= 3.10.0` / Flutter `>= 3.38.0` (for stable Dart Build Hooks & Code Assets).
* **Native Targets (Auto-Compiled, Zero Setup):** iOS, Android (`arm64-v8a`, `armeabi-v7a`, `x86_64`), macOS, Linux, and Windows.
* **Flutter Web:** Flutter Web does not currently support Build Hooks native code assets; `fast_palette` transparently runs a flat-typed-array pure-Dart / WasmGC `oklabPca` engine, measured at **0.309–1.138 ms** in Dart AOT (**34.6×–111.1× faster** than AOT `QuantizerCelebi`).

---

## 5. Honest Technical Trade-Offs & Limitations

1. **Sub-8×8 Micro-Dot Attenuation in JPEG DC-Only Mode:** Elements smaller than one `8×8` DCT block are attenuated by block averaging. Use `forceFullJpegDecode: true` when pixel-level micro-accent recall is required (`SOF2` progressive JPEGs return `FP_ERR_UNSUPPORTED_FMT` under this flag so Flutter falls back cleanly).
2. **Sequential DEFLATE Floor on 4K PNGs:** Because DEFLATE streams cannot be DC-skipped, raw native 4K PNG decode takes `55.91 ms` (`57.48 ms` E2E on idle CPU vs. `68.30 ms` `ResizeImage(112)` and `70.00 ms` default `ColorScheme`), cutting peak working heap **34.3×** (`33.2×` worst-case at `m = 4,096`) vs. a `31.6 MiB` framebuffer while avoiding UI-thread stalls.
3. **Hardware-Codec Fallback for WebP / HEIC / AVIF:** These formats fall back to Flutter's `ResizeImage(112)` codec + native SIMD quantization (`8.19 ms` 1080p WebP, `23.94 ms` 4K WebP — still `1.6×–2.9×` faster than `ColorScheme` and `57.9×–75.5×` faster than `palette_generator`).
4. **Memory-Bytes ABI & Unoptimized Non-`Up` Filters:** `src/fast_palette.h` accepts contiguous memory buffers only (no file-path, `row_stride`, YUV, or ROI API yet). `l1_add_pixel` uses NEON + scalar (no SSE2 yet), and `fp_png.c` SIMD unfiltering accelerates filter 2 (`Up`) only.
5. **Small Virtualized Corpus:** Quality metrics derive from 5 unique source scenes, and mobile measurements ran on virtualized Apple M3 simulators/emulators; physical mid-range/low-end mobile hardware remains unmeasured.

---

## 6. Cross-Ecosystem & Beyond-Mobile Applicability

Because the core engine is an **`84.6 KB` stripped, zero-dependency C99 library** exposing 7 plain-C symbols (`src/fast_palette.h`), none of its architectural wins are Flutter-specific. *(Cross-ecosystem figures beyond Section 3 are **architectural projections**, not yet benchmarked directly in those runtimes.)*

| Ecosystem / Domain | Existing Baseline & Bottleneck | Binding Path to `src/fast_palette.h` | Architectural Payoff |
| :--- | :--- | :--- | :--- |
| **React Native** | `react-native-image-colors` (bridge → Android `Palette` / iOS `UIImageColors`); `react-native-nitro-palette` (Nitro/JSI over bitmap/MMCQ) | **Nitro Modules / JSI C++ `HostObject`** calling `fp_quantize_encoded` on `ArrayBuffer` | Eliminates full `BitmapFactory`/`UIImage` decode and MMCQ RGB binning; single shared engine across iOS & Android |
| **Kotlin / Compose Multiplatform** | `kmpalette` (pure-Kotlin `IntArray` Median Cut + downscaling) feeding `material-kolor` | Kotlin/Native `cinterop` (Apple) + JNI (Android) + Project Panama FFM (JVM) | Replaces pure-Kotlin clustering & full bitmap decode; feeds Oklab seeds straight into `DynamicMaterialTheme` |
| **Native Android & iOS/Swift** | `androidx.palette` (requires `inSampleSize` tuning) & `UIImageColors` / `ColorThiefSwift` (CoreGraphics redraw) | Single **SPM C target** (iOS/macOS/tvOS/visionOS) + **Android NDK AAR** | Eliminates manual downscale boilerplate; enables zero-copy 60–120 Hz `CVPixelBuffer` / `CameraX` pipelines |
| **Smart TVs & Physical Ambient LED Bias Lighting** | Android TV / Google TV / tvOS media apps, HDMI capture boxes (Raspberry Pi / ARM SBCs), Hyperion / WLED / Philips Hue / Matter screen-sync daemons | Direct C link (zero deps, 64 B-aligned buffer) feeding directional edge-zone palettes over UDP/DDP/BLE | `0.07–0.32 ms`/frame = **0.8%–3.8% (`< 4%`) of an `8.33 ms` (120 Hz) budget on Apple M3–class cores once tightly-packed RGB/RGBA is in CPU RAM**.\* |
| **Web, Edge Workers & Server Pipelines** | `<canvas>` decode + `colorthief` / `node-vibrant`; server-side `sharp` / Pillow + `colorgram.py` | **Projected `wasm32-simd128` build** *(no `<wasm_simd128.h>` intrinsics in `src/` yet)* or `ctypes` / N-API / `cgo` / Rust `cc` | Bypasses full image decode on CDNs/workers (**2.70×–16.06× faster** than full `libjpeg-turbo` decode in §3.3) |

*\*Smart TV / SBC Caveats:* Low-power **Cortex-A53/A55** cores in TVs and Raspberry Pi–class SBCs typically have **32 KiB L1D caches** (so the `64 KiB` `FpL1Bin` lattice resides in L2 rather than L1) and lower SIMD throughput than Apple M3. End-to-end physical LED wall latency is dominated by HDMI/GPU/DRM capture, YUV→RGB conversion, and row-stride unpacking (a `row_stride`/YUV/ROI extension to `src/fast_palette.h` is recommended for direct capture paths), and physical LED strips require temporal smoothing/hysteresis across frames to prevent flicker.

---

## 7. Reproducibility & References

```bash
SRC="src/fast_palette.c src/fp_jpeg.c src/fp_png.c src/fp_extra_formats.c src/fp_quantize.c src/fp_oklab_pca.c"
python3 benchmark/tools/generate_corpus.py                           # Build 64-file corpus (38.1 MB)
clang -std=c99 -O1 -g -fsanitize=address,undefined -Isrc benchmark/verify_skip2.c -lm -o benchmark/verify_skip2_asan
clang -std=c99 -O1 -g -fsanitize=address,undefined -Isrc benchmark/verify_c_claims.c $SRC -lm -o benchmark/verify_c_claims_asan
clang -std=c99 -O3 -Isrc -I/opt/homebrew/opt/jpeg-turbo/include -L/opt/homebrew/opt/jpeg-turbo/lib benchmark/native_jpeg_bench.c $SRC -ljpeg -lm -o benchmark/native_jpeg_bench
./benchmark/verify_skip2_asan                                        # 100k-block + short-ZRL skip2 check
UBSAN_OPTIONS=halt_on_error=1 ./benchmark/verify_c_claims_asan       # 59/59 corpus + 685 fuzz inputs
leaks --atExit -- ./benchmark/verify_c_claims benchmark/corpus       # 0 leaks / 0 bytes
./benchmark/native_jpeg_bench                                        # N=40 libjpeg-turbo 3.1.3 shootout
cd benchmark && dart build cli -t aot_quantizer_bench.dart -o build_aot_cli && ./build_aot_cli/bundle/bin/aot_quantizer_bench
cd benchmark && flutter test test/paper_verification_test.dart       # Exact dE00 (5-scene & 12-file) + E2E
```

* Bounds, S., Celebi, M. E., & Maxwell, J. (2024). *Accelerated Jancey K-Means*. Journal of Electronic Imaging.
* Hamerly, G. (2010). *Making k-means even faster*. SIAM International Conference on Data Mining (SDM).
* Ottosson, B. (2020). *A perceptual color space for image processing (Oklab)*.
* Sharma, G., Wu, W., & Dalal, E. N. (2005). *The CIEDE2000 color-difference formula*. Color Research & Application, 30(1), 21–30.
* Wu, X. (1991). *Efficient statistical computations for optimal color quantization*. Graphics Gems II.

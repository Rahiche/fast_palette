# Benchmarks & Perceptual Quality Report

## Material themes in a macOS release build

The previous **24×** figure divided 179.13 ms by 7.54 ms on an Android emulator for a progressive 4K JPEG. The faster timer stopped at a palette. Flutter also selected a seed and built a Material theme. The comparison below times both through `ColorScheme` creation, with a separate palette-only column.

**Apple M3, macOS 26.3, Flutter 3.47.5, Dart 3.13.4, release AOT.** Each cell shows the median and nearest-rank p95 in milliseconds over 25 calls after 5 warmups. Lower is faster. [Download raw samples, SHA-256 hashes, decoder paths and output colors](../benchmark/theme_m3.json).

| Input | Palette 16 only | Theme 16 | Theme 128 | Flutter | Flutter 112 | Flutter 112 cached |
|---|---:|---:|---:|---:|---:|---:|
| Baseline JPEG 1344×756 | 1.48 (2.12) | 1.61 (2.18) | 1.66 (2.00) | 38.54 (45.12) | 35.75 (40.35) | 29.16 (33.30) |
| Baseline JPEG 3840×2160 | 2.24 (2.51) | 2.43 (2.76) | 2.53 (3.42) | 61.36 (70.30) | 37.51 (40.15) | 29.27 (35.13) |
| Progressive JPEG 3840×2160 | 1.64 (2.12) | 1.80 (2.05) | 1.88 (2.68) | 79.48 (85.38) | 55.14 (60.15) | 29.25 (35.80) |
| RGBA PNG 640×360 | 3.02 (3.26) | 3.19 (3.36) | 3.26 (3.69) | 29.72 (35.29) | 32.77 (38.01) | 29.49 (33.22) |
| RGBA PNG 3840×2160 | 52.63 (55.19) | 53.27 (56.48) | 52.92 (67.88) | 82.50 (93.73) | 82.34 (92.12) | 27.93 (32.50) |
| Indexed PNG 320×180 | 0.34 (0.47) | 0.53 (0.69) | 0.92 (1.55) | 21.55 (27.40) | 25.66 (31.74) | 25.13 (31.32) |
| Tiny JPEG 96×64 | 1.07 (3.85) | 1.93 (3.84) | 2.46 (4.13) | 129.82 (203.53) | 137.00 (216.14) | 157.34 (187.97) |

All six methods slowed down during the last workload (96×64). The table retains those samples. Treat the tiny JPEG row as an outlier when estimating thumbnail latency.

### Interpreting the differences

* **Work measured.** Input bytes are already in memory. The async native path includes isolate work and palette extraction. The theme columns add `toColorScheme()`. Flutter runs `ColorScheme.fromImageProvider` with a `MemoryImage` or the same provider wrapped in `ResizeImage(width: 112, allowUpscaling: false)`. File reads, network traffic and widget rendering are excluded.
* **Cache state.** The harness rotates the first method each round and clears decoded and live images outside the timer. The cached column runs separately after priming the thumbnail and checking cache membership before every call. Native extraction reads the encoded bytes again. A cached thumbnail wins on the large PNG. Caching a final theme would skip the work entirely.
* **Quality.** The default uses up to 16 colors with DIN99d clustering. The 128-color run matches Flutter's Celebi color budget. Flutter downsizes to at most 112×112 for quantization and uses a different seed selection process. The two default methods picked the same primary color on both 4K JPEGs (`#835415`), but differed on the 4K PNG (`#835415` vs `#855317`). One matching primary does not establish equal palettes or theme quality.
* **Format.** The 4K baseline JPEG used four threads and the progressive file used one. Both used 129,600 block samples. Progressive decoding can stop with one DC bit left, so the default may return a different palette. [Refinement or full decoding](USAGE.md#jpeg-quality-options) costs extra. The 4K PNG was generated from the baseline photo with ffmpeg. These are different encodings of the same scene. Timings vary with the image, device, cache and runtime. Small differences between independently timed columns can be noise.

### Reproduce the release run

From the repository root on macOS with Flutter desktop development configured, Xcode, Python 3 and ffmpeg installed, run

```sh
python3 benchmark/tools/run_theme.py
```

The [runner](../benchmark/tools/run_theme.py) stages the example in a temporary directory, builds the [release entry point](../example/benchmark/theme.dart) and saves new measurements in `benchmark/results/theme.json`. It leaves the reference data untouched.

### Test decoder and palette quality

The normal tests use checked-in images. To regenerate the small decoder fixtures, install Python 3, ffmpeg and cjpeg, then run `sh test/fixtures/generate.sh`. The extended benchmark suite also needs Python 3, ffmpeg and the libjpeg-turbo command-line tools on the path.

```sh
flutter pub get
flutter test
python3 benchmark/tools/generate_corpus.py
cd benchmark
flutter pub get
flutter test -j 1 -r expanded
```

The decoder regression tests compare ordered colors and populations between serial and parallel paths. They also require matching baseline and refined progressive palettes for paired encodings. For the approximate first scan the test uses a population-weighted mean nearest RGB distance below 6. This is a regression threshold on the fixtures, separate from the perceptual metrics below.

### Reading the web demo

The race replays the archived figures below. The mobile PNG is 640×360 and the macOS PNG is 1920×1080. Only methods with reported measurements appear. Changing the preview photo does not rerun native code. The video demo samples the same JavaScript colors at two refresh intervals chosen for illustration.

## Archived measurements

The rest of this report preserves previous results for context. The original local logs under `benchmark/results/` were excluded from version control. The mobile results were collected on virtualized devices. Older rows include Oklab-era measurements, different timing boundaries and debug runs. The current release run above covers macOS only.

> **Note:** `palette_generator` (`0.3.3+7`) is officially **discontinued** on pub.dev and included strictly for historical comparison.

---

## 1. End-to-End Compressed Image Latency (`K = 16`, Cold Cache, Median ms)

### iOS 18.5 Simulator (`iPhone 16 Pro`, Virtualized, JIT Debug + `-O3` C)

| Workload | `fast_palette` (`oklabPca`) | `fast_palette` (`wuJancey`) | `ColorScheme` (Default) | `ColorScheme` (`Resize 112`) | `palette_generator` *(disc.)* | `palette_generator_plus` |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| **HD Baseline JPEG (`1344×756`)** | **3.77 ms** *(p95 6.07)* | 3.25 ms | 29.55 ms *(7.8×)* | 28.26 ms *(7.5×)* | 188.30 ms *(49.9×)* | 157.83 ms *(41.8×)* |
| **4K Baseline JPEG (`3840×2160`)** | **6.03 ms** *(p95 6.81)* | 5.53 ms | 61.83 ms *(10.3×)* | 28.47 ms *(4.7×)* | 1,292.35 ms *(214.3×)* | 802.19 ms *(133.0×)* |
| **4K Progressive JPEG (`3840×2160`)** | **4.67 ms** *(p95 4.94)* | 4.25 ms | 83.72 ms *(17.9×)* | 54.56 ms *(11.7×)* | 1,296.81 ms *(277.6×)* | 853.49 ms *(182.7×)* |
| **RGBA PNG (`640×360`)** | **3.39 ms** *(p95 4.36)* | 3.44 ms | 22.47 ms *(6.6×)* | 23.99 ms *(7.1×)* | 51.28 ms *(15.1×)* | 58.05 ms *(17.1×)* |

### Android 17 Emulator (`Pixel_10a`, `arm64-v8a`, Virtualized, AOT `--profile`)

| Workload | `fast_palette` (`oklabPca`) | `fast_palette` (`wuJancey`) | `ColorScheme` (Default) | `ColorScheme` (`Resize 112`) | `palette_generator` *(disc.)* | `palette_generator_plus` |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| **HD Baseline JPEG (`1344×756`)** | **3.51 ms** *(p95 7.77)* | 3.67 ms | 71.79 ms *(20.5×)* | 50.29 ms *(14.3×)* | 333.41 ms *(95.1×)* | 526.27 ms *(150.1×)* |
| **4K Baseline JPEG (`3840×2160`)** | **7.34 ms** *(p95 8.50)* | 7.10 ms | 123.02 ms *(16.8×)* | 44.01 ms *(6.0×)* | 1,788.79 ms *(243.8×)* | 4,763.46 ms *(649.3×)* |
| **4K Progressive JPEG (`3840×2160`)** | **7.54 ms** *(p95 9.04)* | 7.11 ms | 179.13 ms *(23.8×)* | 98.86 ms *(13.1×)* | 1,730.05 ms *(229.5×)* | 3,844.93 ms *(510.1×)* |
| **RGBA PNG (`640×360`)** | **3.91 ms** *(p95 4.91)* | 4.50 ms | 37.46 ms *(9.6×)* | 46.97 ms *(12.0×)* | 65.36 ms *(16.7×)* | 110.33 ms *(28.2×)* |

### macOS Apple M3 (`flutter test`, Dart JIT Debug w/ Asserts vs. `-O3` C, Cold Cache)
*(`N = 15 / 3w` for `fast_palette` & `ColorScheme`, `N = 10 / 2w` for `palette_gen_master`, `N = 8 / 2w` for `palette_gen` & `plus`.)*

| Workload | `fast_palette` (`oklabPca`) | `fast_palette` (`wuJancey`) | `ColorScheme` (Default) | `ColorScheme` (`Resize 112`) | `palette_gen_master` | `palette_gen_plus` | `palette_gen` *(disc.)* |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **4K Progressive JPEG** | **4.26 ms** *(p95 5.92)* | 4.08 ms | 63.98 ms *(15.0×)* | 42.27 ms *(9.9×)* | 95.85 ms *(22.5×)* | 753.36 ms *(176.8×)* | 1,870.77 ms *(439.0×)* |
| **4K Baseline JPEG** | **5.29 ms** *(p95 6.16)* | 5.61 ms | 46.91 ms *(8.9×)* | 24.18 ms *(4.6×)* | 80.77 ms *(15.3×)* | 735.70 ms *(139.0×)* | 1,850.47 ms *(349.5×)* |
| **HD Baseline JPEG** | **2.91 ms** *(p95 4.96)* | 2.99 ms | 23.67 ms *(8.1×)* | 20.46 ms *(7.0×)* | 15.53 ms *(5.3×)* | 126.65 ms *(43.6×)* | 258.83 ms *(89.0×)* |
| **1080p RGBA8 PNG** | **19.40 ms** *(p95 19.98)* | 19.62 ms | 33.61 ms *(1.7×)* | 33.37 ms *(1.7×)* | 30.66 ms *(1.6×)* | 235.02 ms *(12.1×)* | 507.25 ms *(26.1×)* |
| **4K RGBA8 PNG** | **57.48 ms** *(p95 60.05)* | 57.60 ms | 70.00 ms *(1.2×)* | 68.30 ms *(1.2×)* | 101.22 ms *(1.8×)* | 764.38 ms *(13.3×)* | 1,881.72 ms *(32.7×)* |

### Extra Formats on macOS Apple M3 (Idle CPU, Cold Cache)
*(`N = 12 / 3w` for `fast_palette`, `N = 10 / 2w` for `ColorScheme`, `N = 6 / 1w` for `palette_gen_master` & `palette_gen`.)*

| Workload & Path | `fast_palette` | `ColorScheme` (Default) | `ColorScheme` (`Resize 112`) | `palette_gen_master` | `palette_gen` *(disc.)* |
| :--- | ---: | ---: | ---: | ---: | ---: |
| **GIF (`640×360`, native LZW)** | **1.52 ms** *(p95 1.78)* | 8.54 ms *(5.6×)* | 6.94 ms *(4.6×)* | 2.52 ms *(1.7×)* | 63.27 ms *(41.7×)* |
| **BMP 24-bit (`640×360`, native)** | **1.20 ms** *(p95 2.14)* | 17.84 ms *(14.8×)* | 17.83 ms *(14.8×)* | 2.57 ms *(2.1×)* | 72.73 ms *(60.4×)* |
| **BMP 32-bit (`640×360`, native)** | **0.91 ms** *(p95 2.87)* | 17.05 ms *(18.8×)* | 17.97 ms *(19.8×)* | 2.84 ms *(3.1×)* | 70.87 ms *(78.2×)* |
| **WebP 1080p (codec fallback)** | **8.19 ms** *(p95 8.71)* | 23.63 ms *(2.9×)* | 21.87 ms *(2.7×)* | 20.68 ms *(2.5×)* | 473.82 ms *(57.9×)* |
| **WebP 4K (codec fallback)** | **23.94 ms** *(p95 24.47)* | 43.90 ms *(1.8×)* | 37.35 ms *(1.6×)* | 74.89 ms *(3.1×)* | 1,807.93 ms *(75.5×)* |
| **PNG 4K RGBA8 (native stream)** | **58.00 ms** *(p95 61.68)* | 69.49 ms *(1.2×)* | 67.94 ms *(1.2×)* | 98.34 ms *(1.7×)* | 1,884.38 ms *(32.5×)* |

*Pure native C (`verify_extra_formats`, no isolate):* GIF `1.440 ms`, BMP 24-bit `0.585 ms`, BMP 32-bit `0.609 ms`, PNG 4K RGBA8 `55.91 ms`.

---

## 2. Raw-Pixel Quantizer Benchmarks (Real Photos, Warmed-Up)

| Platform & Input | `oklabPca` (C99) | `wuJancey` (C99) | `wuOnly` (C99) | Pure-Dart `oklabPca` | `QuantizerWu` | `QuantizerCelebi` |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| **Dart AOT (`dart build cli`)** · 4 photos, `112×112, K=16` | **0.070 ms** *(p95 0.086)* | 0.318 ms *(4.53×)* | 0.147 ms | 0.309 ms *(34.58× vs Celebi)* | 2.518 ms *(35.85×)* | 10.702 ms *(152.33×)* |
| **Dart AOT (`dart build cli`)** · 4 photos, `112×112, K=128` | **0.165 ms** *(p95 0.187)* | 0.737 ms *(4.46×)* | 0.200 ms | 0.658 ms *(66.03× vs Celebi)* | 2.812 ms *(17.01×)* | 43.428 ms *(262.60×)* |
| **Dart AOT (`dart build cli`)** · 4 photos, `256×256, K=16` | **0.139 ms** *(p95 0.168)* | 0.489 ms *(3.53×)* | 0.275 ms | 0.649 ms *(58.43× vs Celebi)* | 5.935 ms *(42.77×)* | 37.951 ms *(273.52×)* |
| **Dart AOT (`dart build cli`)** · 4 photos, `256×256, K=128` | **0.270 ms** *(p95 0.283)* | 1.486 ms *(5.51×)* | 0.322 ms | 1.138 ms *(111.12× vs Celebi)* | 6.189 ms *(22.94×)* | 126.428 ms *(468.68×)* |
| **iOS 18.5 Sim** · `hd_baseline.jpg`, `256×256, K=16` | **0.218 ms** *(p95 0.272)* | 0.456 ms *(2.1×)* | — | — | — | 22.177 ms *(101.5×)* |
| **iOS 18.5 Sim** · `hd_baseline.jpg`, `256×256, K=128` | **0.309 ms** *(p95 0.342)* | 0.738 ms *(2.4×)* | — | — | — | 42.240 ms *(136.5×)* |
| **Android 17 AOT** · `hd_baseline.jpg`, `256×256, K=16` | **0.319 ms** *(p95 3.787)*\* | 0.428 ms *(1.3×)* | — | — | — | 71.398 ms *(224.2×)* |
| **Android 17 AOT** · `hd_baseline.jpg`, `256×256, K=128` | **0.283 ms** *(p95 0.376)* | 0.837 ms *(3.0×)* | — | — | — | 147.998 ms *(522.0×)* |

*\*`D/ProfileInstaller: Installing profile` ran on the emulator immediately before `K = 16`, causing the `p95` spike (`K = 128` `p95` was `0.376 ms`).*

---

## 3. Native C vs. `libjpeg-turbo 3.1.3` (Apple M3 NEON, Single-Threaded, `N = 40`, 5 Warmup)

| JPEG | `fast_palette` (`oklabPca`, med / IQR) | `wuJancey` | `libjpeg-turbo` `1/8 DCT` (def) | `1/8 DCT` (`IFAST`) | `read_coefficients` DC | Full Decode (`IFAST`, `N=20`) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| **4K Baseline Q75 4:2:0** | **4.818 ms** `[4.762..5.316]` | 4.977 ms | 6.470 ms *(1.34×)* | 6.293 ms *(1.31×)* | 7.269 ms *(1.51×)* | 34.021 ms *(7.06×)* |
| **4K Baseline Q90 4:2:0** | **5.070 ms** `[4.963..5.440]` | 5.195 ms | 6.821 ms *(1.35×)* | 6.784 ms *(1.34×)* | 7.501 ms *(1.48×)* | 34.887 ms *(6.88×)* |
| **4K Baseline Q85 4:4:4** | **7.181 ms** `[6.940..7.622]` | 7.331 ms | 9.292 ms *(1.29×)* | 9.172 ms *(1.28×)* | 10.028 ms *(1.40×)* | 38.973 ms *(5.43×)* |
| **4K Baseline Q85 Gray** | **3.552 ms** `[3.511..3.723]` | 3.520 ms | 5.036 ms *(1.42×)* | 5.038 ms *(1.42×)* | 5.795 ms *(1.63×)* | 16.093 ms *(4.53×)*\* |
| **4K Prog Q75 4:2:0** | **3.567 ms** `[3.531..3.913]` | 3.701 ms | 28.054 ms *(7.86×)* | 28.111 ms *(7.88×)* | 28.181 ms *(7.90×)* | 55.140 ms *(15.46×)* |
| **4K Prog Q90 4:2:0** | **3.691 ms** `[3.590..3.999]` | 3.809 ms | 31.939 ms *(8.65×)* | 32.019 ms *(8.67×)* | 31.949 ms *(8.66×)* | 59.268 ms *(16.06×)* |
| **HD Base (`1344×756`)** | **2.468 ms** `[2.443..2.612]` | 2.516 ms | 3.459 ms *(1.40×)* | 3.443 ms *(1.39×)* | 3.491 ms *(1.41×)* | 6.667 ms *(2.70×)* |

*\*Decoded with `JCS_GRAYSCALE`.*

---

## 4. Full Multi-Metric Perceptual Quality (`K = 8, 16, 64, 128`, Exact `CIEDE2000`, Lower Is Better)

Measured against full-resolution ground-truth pixels using exact CIE rational constants (`216/24389`, `841/108`), **exact `CIEDE2000` across ALL `K`**, and aspect-preserving linear `112px`/`256px` downscales. `palette_generator_master` returned 0 colors on `base_aurora_q85_gray.jpg`, so its 12-file rows average the 11 color files.

### `K = 8` — 5 Unique Original Color Scenes (Equal-Weighted)

| Method | Oklab RMSE | $\Delta E_{76}$ RMSE | $\Delta E_{00}$ RMSE ± SD | $\Delta E_{00}$ p95 | sRGB RMSE |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `fp_oklabPca_full` | 0.04438 | 11.627 | 8.540 ± 1.38 | 16.59 | 25.17 |
| `fp_oklabPca_112` | 0.04547 | 11.071 | 8.249 ± 1.65 | 16.03 | 25.14 |
| `fp_oklabPca_dc` | 0.04488 | 11.945 | 8.676 ± 1.19 | 16.60 | 25.40 |
| `fp_wuJancey_full` | **0.04405** | 11.041 | 8.225 ± 1.53 | 15.43 | 24.51 |
| `fp_wuJancey_112` | 0.04452 | 10.638 | 7.922 ± 1.43 | 14.76 | 24.62 |
| `fp_wuJancey_dc` | 0.04451 | 10.833 | 8.207 ± 1.81 | 15.78 | **24.32** |
| `fp_wuOnly_full` | 0.04736 | 10.507 | 7.840 ± 1.25 | 14.21 | 25.09 |
| `celebi_112` | 0.05124 | 9.855 | 7.518 ± 1.09 | **13.80** | 26.78 |
| `celebi_256` | 0.05051 | **9.825** | **7.516 ± 1.09** | 13.84 | 26.54 |
| `wu_mcu_256` | 0.04759 | 10.622 | 7.934 ± 1.36 | 14.93 | 25.26 |
| `palette_gen_112` *(disc.)* | 0.06411 | 13.472 | 9.953 ± 1.57 | 16.72 | 32.83 |
| `palette_gen_plus_112` | 0.10965 | 20.766 | 15.845 ± 10.10 | 25.20 | 58.07 |
| `palette_gen_master_112` | 0.11075 | 18.146 | 14.487 ± 6.15 | 31.49 | 57.11 |

### `K = 8` — 12 Encoded Files (incl. variants & `pal8`)

| Method | n | Oklab RMSE | $\Delta E_{76}$ RMSE | $\Delta E_{00}$ RMSE ± SD | $\Delta E_{00}$ p95 | sRGB RMSE |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `fp_oklabPca_full` | 12 | 0.04117 | 10.276 | 7.350 ± 2.04 | 14.29 | 23.79 |
| `fp_oklabPca_112` | 12 | 0.04183 | 9.752 | 7.043 ± 2.11 | 13.80 | 23.40 |
| `fp_oklabPca_dc` | 12 | 0.04144 | 10.440 | 7.413 ± 2.02 | 14.26 | 23.94 |
| `fp_wuJancey_full` | 12 | **0.04062** | 9.377 | 6.871 ± 2.13 | 13.47 | 22.53 |
| `fp_wuJancey_112` | 12 | 0.04097 | 9.218 | 6.727 ± 2.02 | 13.09 | 22.63 |
| `fp_wuJancey_dc` | 12 | 0.04090 | 9.296 | 6.853 ± 2.23 | 13.55 | **22.47** |
| `fp_wuOnly_full` | 12 | 0.04341 | 9.130 | 6.705 ± 1.89 | 12.75 | 23.09 |
| `celebi_112` | 12 | 0.04787 | 8.494 | 6.514 ± 1.77 | **12.49** | 24.64 |
| `celebi_256` | 12 | 0.04684 | **8.460** | **6.498 ± 1.79** | 12.62 | 24.30 |
| `wu_mcu_256` | 12 | 0.04416 | 9.178 | 6.721 ± 1.99 | 12.97 | 23.31 |
| `palette_gen_112` *(disc.)* | 12 | 0.06693 | 13.443 | 9.971 ± 2.90 | 16.58 | 34.94 |
| `palette_gen_plus_112` | 12 | 0.14051 | 26.260 | 19.623 ± 11.20 | 28.81 | 75.14 |
| `palette_gen_master_112` | 11 | 0.10177 | 16.555 | 12.724 ± 5.19 | 26.98 | 51.63 |

### `K = 16` — 5 Unique Original Color Scenes (Equal-Weighted)

| Method | Oklab RMSE | $\Delta E_{76}$ RMSE | $\Delta E_{00}$ RMSE ± SD | $\Delta E_{00}$ p95 | sRGB RMSE |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `fp_oklabPca_full` | 0.03258 | 8.034 | 6.089 ± 1.12 | 11.62 | 18.59 |
| `fp_oklabPca_112` | 0.03367 | 8.059 | 6.019 ± 1.18 | 11.21 | 19.06 |
| `fp_oklabPca_dc` | 0.03354 | 8.098 | 6.150 ± 1.31 | 11.48 | 18.84 |
| `fp_wuJancey_full` | **0.03219** | 7.985 | 6.009 ± 1.15 | 11.42 | **18.13** |
| `fp_wuJancey_112` | 0.03414 | 7.902 | 5.997 ± 1.19 | 11.19 | 18.58 |
| `fp_wuJancey_dc` | 0.03303 | 7.931 | 6.014 ± 1.32 | 11.32 | 18.32 |
| `fp_wuOnly_full` | 0.03442 | 7.946 | 6.034 ± 1.14 | 11.02 | 18.22 |
| `celebi_112` | 0.03736 | 7.583 | 5.761 ± 1.04 | 10.38 | 19.50 |
| `celebi_256` | 0.03682 | **7.415** | **5.662 ± 0.92** | **10.21** | 19.18 |
| `wu_mcu_256` | 0.03527 | 7.881 | 5.890 ± 1.19 | 10.64 | 18.45 |
| `palette_gen_112` *(disc.)* | 0.04852 | 11.071 | 8.121 ± 1.15 | 14.31 | 25.60 |
| `palette_gen_plus_112` | 0.08154 | 16.793 | 12.520 ± 7.91 | 20.52 | 44.72 |
| `palette_gen_master_112` | 0.08197 | 14.316 | 11.461 ± 3.81 | 25.60 | 43.46 |

### `K = 16` — 12 Encoded Files (incl. variants & `pal8`)

| Method | n | Oklab RMSE | $\Delta E_{76}$ RMSE | $\Delta E_{00}$ RMSE ± SD | $\Delta E_{00}$ p95 | sRGB RMSE |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `fp_oklabPca_full` | 12 | **0.02894** | 6.824 | 5.157 ± 1.64 | 10.30 | 16.50 |
| `fp_oklabPca_112` | 12 | 0.03021 | 6.818 | 5.110 ± 1.66 | 10.19 | 16.93 |
| `fp_oklabPca_dc` | 12 | 0.02949 | 6.807 | 5.159 ± 1.72 | 10.24 | 16.67 |
| `fp_wuJancey_full` | 12 | 0.02896 | 6.772 | 5.119 ± 1.62 | 10.32 | **16.19** |
| `fp_wuJancey_112` | 12 | 0.03074 | 6.650 | 5.049 ± 1.65 | 9.85 | 16.59 |
| `fp_wuJancey_dc` | 12 | 0.02943 | 6.763 | 5.122 ± 1.67 | 10.34 | 16.27 |
| `fp_wuOnly_full` | 12 | 0.03032 | 6.718 | 5.104 ± 1.63 | 9.96 | 16.24 |
| `celebi_112` | 12 | 0.03309 | 6.390 | 4.883 ± 1.56 | 9.32 | 17.19 |
| `celebi_256` | 12 | 0.03265 | **6.344** | **4.857 ± 1.54** | **9.22** | 17.05 |
| `wu_mcu_256` | 12 | 0.03067 | 6.617 | 4.968 ± 1.70 | 9.57 | 16.22 |
| `palette_gen_112` *(disc.)* | 12 | 0.05178 | 11.003 | 8.087 ± 2.51 | 14.16 | 27.68 |
| `palette_gen_plus_112` | 12 | 0.10195 | 20.663 | 15.473 ± 8.90 | 23.92 | 56.38 |
| `palette_gen_master_112` | 11 | 0.06579 | 12.554 | 9.730 ± 3.62 | 21.60 | 36.17 |

### `K = 64` — 5 Unique Original Color Scenes (Equal-Weighted)

| Method | Oklab RMSE | $\Delta E_{76}$ RMSE | $\Delta E_{00}$ RMSE ± SD | $\Delta E_{00}$ p95 | sRGB RMSE |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `fp_oklabPca_full` | 0.01911 | 4.543 | 3.547 ± 0.77 | 6.36 | 10.32 |
| `fp_oklabPca_112` | 0.02033 | 4.772 | 3.679 ± 0.79 | 6.70 | 10.96 |
| `fp_oklabPca_dc` | 0.01961 | 4.633 | 3.570 ± 0.73 | 6.43 | 10.60 |
| `fp_wuJancey_full` | **0.01818** | 4.486 | 3.531 ± 0.71 | 6.46 | **9.97** |
| `fp_wuJancey_112` | 0.02036 | 4.680 | 3.596 ± 0.79 | 6.58 | 10.83 |
| `fp_wuJancey_dc` | 0.01896 | 4.564 | 3.535 ± 0.71 | 6.40 | 10.30 |
| `fp_wuOnly_full` | 0.01966 | 4.479 | 3.526 ± 0.72 | 6.22 | 10.16 |
| `celebi_112` | 0.02203 | 4.605 | 3.571 ± 0.76 | 6.48 | 11.29 |
| `celebi_256` | 0.02088 | **4.373** | **3.428 ± 0.71** | **6.12** | 10.70 |
| `wu_mcu_256` | 0.02025 | 4.512 | 3.544 ± 0.74 | 6.37 | 10.40 |
| `palette_gen_112` *(disc.)* | 0.03353 | 7.955 | 6.149 ± 1.84 | 11.10 | 18.17 |
| `palette_gen_plus_112` | 0.04725 | 10.358 | 7.867 ± 5.57 | 13.52 | 25.74 |
| `palette_gen_master_112` | 0.02878 | 6.378 | 4.758 ± 1.16 | 9.26 | 15.53 |

### `K = 64` — 12 Encoded Files (incl. variants & `pal8`)

| Method | n | Oklab RMSE | $\Delta E_{76}$ RMSE | $\Delta E_{00}$ RMSE ± SD | $\Delta E_{00}$ p95 | sRGB RMSE |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `fp_oklabPca_full` | 12 | 0.01603 | 3.746 | 2.936 ± 1.21 | 5.29 | 8.61 |
| `fp_oklabPca_112` | 12 | 0.01724 | 3.909 | 3.028 ± 1.23 | 5.55 | 9.18 |
| `fp_oklabPca_dc` | 12 | 0.01642 | 3.778 | 2.942 ± 1.19 | 5.32 | 8.80 |
| `fp_wuJancey_full` | 12 | **0.01571** | 3.725 | 2.949 ± 1.10 | 5.50 | **8.53** |
| `fp_wuJancey_112` | 12 | 0.01743 | 3.867 | 3.003 ± 1.13 | 5.58 | 9.16 |
| `fp_wuJancey_dc` | 12 | 0.01617 | 3.758 | 2.943 ± 1.10 | 5.49 | 8.72 |
| `fp_wuOnly_full` | 12 | 0.01670 | 3.713 | 2.935 ± 1.09 | 5.30 | 8.67 |
| `celebi_112` | 12 | 0.01874 | 3.779 | 2.959 ± 1.13 | 5.47 | 9.49 |
| `celebi_256` | 12 | 0.01767 | **3.614** | **2.850 ± 1.09** | **5.22** | 9.07 |
| `wu_mcu_256` | 12 | 0.01725 | 3.731 | 2.942 ± 1.09 | 5.41 | 8.88 |
| `palette_gen_112` *(disc.)* | 12 | 0.03124 | 7.711 | 5.938 ± 2.01 | 11.15 | 17.71 |
| `palette_gen_plus_112` | 12 | 0.05737 | 12.816 | 9.701 ± 5.96 | 16.28 | 31.92 |
| `palette_gen_master_112` | 11 | 0.02491 | 5.437 | 4.140 ± 1.43 | 8.10 | 13.22 |

### `K = 128` — 5 Unique Original Color Scenes (Equal-Weighted)

| Method | Oklab RMSE | $\Delta E_{76}$ RMSE | $\Delta E_{00}$ RMSE ± SD | $\Delta E_{00}$ p95 | sRGB RMSE |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `fp_oklabPca_full` | 0.01558 | 3.547 | 2.783 ± 0.58 | **4.73** | 7.99 |
| `fp_oklabPca_112` | 0.01659 | 3.699 | 2.883 ± 0.59 | 4.96 | 8.50 |
| `fp_oklabPca_dc` | 0.01599 | 3.616 | 2.824 ± 0.58 | 4.87 | 8.14 |
| `fp_wuJancey_full` | **0.01420** | **3.461** | 2.737 ± 0.59 | 4.90 | **7.66** |
| `fp_wuJancey_112` | 0.01603 | 3.704 | 2.884 ± 0.64 | 5.21 | 8.44 |
| `fp_wuJancey_dc` | 0.01497 | 3.602 | 2.799 ± 0.59 | 5.05 | 7.95 |
| `fp_wuOnly_full` | 0.01524 | 3.465 | 2.759 ± 0.61 | 4.82 | 7.72 |
| `celebi_112` | 0.01746 | 3.642 | 2.852 ± 0.62 | 5.14 | 8.79 |
| `celebi_256` | 0.01638 | 3.464 | **2.735 ± 0.59** | 4.83 | 8.20 |
| `wu_mcu_256` | 0.01570 | 3.572 | 2.811 ± 0.60 | 4.99 | 7.98 |
| `palette_gen_112` *(disc.)* | 0.02703 | 6.559 | 5.011 ± 1.32 | 9.88 | 14.21 |
| `palette_gen_plus_112` | 0.03666 | 8.601 | 6.500 ± 4.44 | 11.69 | 20.68 |
| `palette_gen_master_112` | 0.02069 | 4.326 | 3.280 ± 0.64 | 5.96 | 10.61 |

### `K = 128` — 12 Encoded Files (incl. variants & `pal8`)

| Method | n | Oklab RMSE | $\Delta E_{76}$ RMSE | $\Delta E_{00}$ RMSE ± SD | $\Delta E_{00}$ p95 | sRGB RMSE |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `fp_oklabPca_full` | 12 | 0.01278 | 2.858 | 2.275 ± 0.99 | **3.92** | 6.55 |
| `fp_oklabPca_112` | 12 | 0.01384 | 2.961 | 2.342 ± 1.01 | 4.10 | 6.95 |
| `fp_oklabPca_dc` | 12 | 0.01301 | 2.904 | 2.302 ± 1.00 | 4.01 | 6.65 |
| `fp_wuJancey_full` | 12 | **0.01231** | 2.851 | 2.283 ± 0.87 | 4.14 | **6.52** |
| `fp_wuJancey_112` | 12 | 0.01359 | 3.025 | 2.390 ± 0.93 | 4.35 | 7.09 |
| `fp_wuJancey_dc` | 12 | 0.01275 | 2.939 | 2.325 ± 0.89 | 4.24 | 6.69 |
| `fp_wuOnly_full` | 12 | 0.01303 | 2.858 | 2.303 ± 0.89 | 4.11 | 6.59 |
| `celebi_112` | 12 | 0.01463 | 2.967 | 2.349 ± 0.96 | 4.29 | 7.29 |
| `celebi_256` | 12 | 0.01376 | **2.832** | **2.261 ± 0.92** | 4.08 | 6.84 |
| `wu_mcu_256` | 12 | 0.01333 | 2.928 | 2.334 ± 0.89 | 4.19 | 6.76 |
| `palette_gen_112` *(disc.)* | 12 | 0.02699 | 6.802 | 5.155 ± 1.69 | 10.18 | 15.00 |
| `palette_gen_plus_112` | 12 | 0.04693 | 11.246 | 8.718 ± 5.71 | 14.75 | 27.42 |
| `palette_gen_master_112` | 11 | 0.01874 | 3.758 | 2.971 ± 0.73 | 5.35 | 9.36 |

---

## 5. Edge Cases: Grayscale Ramp, DC-Only Deviation & Accent Recall

* **256-Level Grayscale Ramp (Raw `256×256`):** `oklabPca` `K=128` RMSE **`0.00294`** (`n=128`) vs. `wuJancey` `0.01661` (`n=32`, **5.6× lower**); `K=64` **`0.00348`** vs. `0.01661` (**4.8× lower**).
* **256-Level Grayscale Ramp (Encoded PNG `256×64`):** `oklabPca` `K=128` RMSE **`0.00251`** (`n=128`) vs. `wuJancey` `0.01107` (`n=32`, **4.4× lower**); `K=64` **`0.00449`** vs. `0.01107` (**2.5× lower**).
* **Rainbow Noise (`512×512`, all 4,096 4-bit bins populated):** `K=16` `0.48 ms` vs. `4.25 ms`; `K=128` `1.03 ms` vs. `12.61 ms` (**12.2×**); `K=256` `1.52 ms` vs. `21.88 ms` (**14.4×**).
* **DC-Only vs. Full IDCT (`K = 16`, exact $\Delta E_{00}$):** `real_tokyo.jpg` `6.946` vs. `6.817`, `real_wave.jpg` `6.026` vs. `5.854`, `real_aurora.jpg` `6.754` vs. `6.881`, `real_botanical.jpg` `7.090` vs. `6.894`, `real_4k_baseline.jpg` `4.338` vs. `4.255`, `k4_base_q50_420.jpg` `4.495` vs. `4.421`.
* **Accent Preservation (`syn_neon_accent`, `K = 16`, block-aligned `3×3` cyan dots):**
  * `syn_neon_accent.png`: magenta `0.00`, cyan `0.00` (all methods).
  * `syn_neon_accent.jpg` (4:4:4): DC-only magenta `0.20`, cyan `67.40`; raw `oklabPca` magenta `0.00`, cyan `1.94`; raw `Celebi` magenta `0.00`, cyan `1.27`.
  * `syn_neon_accent_420.jpg` (4:2:0): DC-only magenta `0.20`, cyan `72.86`; raw `oklabPca` magenta `0.22`, cyan `5.50`; raw `Celebi` magenta `0.22`, cyan `7.52`.

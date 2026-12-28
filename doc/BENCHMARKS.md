# Benchmarks & Perceptual Quality Report

All measurements below were collected locally using reproducible harnesses in [`benchmark/`](../benchmark) and [`example/integration_test/device_test.dart`](../example/integration_test/device_test.dart), with Flutter's `imageCache` cleared between every run so all end-to-end numbers reflect cold extraction latency.

---

## 1. Mobile On-Device Results

### iOS Simulator (`iPhone 16 Pro`, iOS 18.5)

| Workload | `fast_palette` (Async Isolate) | Flutter `ColorScheme` (Default) | Flutter `ColorScheme` (`ResizeImage 112`) | `palette_generator` | `palette_generator_plus` |
| :--- | ---: | ---: | ---: | ---: | ---: |
| **Raw 256×256, K = 16** | **0.46 ms** | — | — | — | `QuantizerCelebi`: 17.70 ms *(38.6×)* |
| **Raw 256×256, K = 128** | **0.36 ms** | — | — | — | `QuantizerCelebi`: 23.05 ms *(64.2×)* |
| **HD JPEG (1344×756)** | **4.16 ms** | 31.32 ms *(7.5×)* | 26.68 ms *(6.4×)* | 200.99 ms *(48.4×)* | 213.01 ms *(51.2×)* |
| **4K Baseline JPEG (3840×2160)** | **9.08 ms** | 73.07 ms *(8.0×)* | 32.25 ms *(3.6×)* | 1,384.60 ms *(152.5×)* | 1,021.57 ms *(112.5×)* |
| **4K Progressive JPEG (3840×2160)** | **5.54 ms** | 98.62 ms *(17.8×)* | 65.25 ms *(11.8×)* | 1,370.26 ms *(247.3×)* | 1,003.19 ms *(181.1×)* |
| **RGBA PNG (640×360)** | **4.30 ms** | 30.42 ms *(7.1×)* | 27.07 ms *(6.3×)* | 56.61 ms *(13.2×)* | 62.37 ms *(14.5×)* |

### Android Emulator (`Pixel 10a`, `android-arm64`, Android 17 API 37 — AOT `--profile`)

Compiled in full AOT `--profile` mode (`libapp.so` + `-O3` ARM64 NEON `libfast_palette.so`) for a fair production comparison against pure-Dart packages:

| Workload | `fast_palette` (Async Isolate) | Flutter `ColorScheme` (Default) | Flutter `ColorScheme` (`ResizeImage 112`) | `palette_generator` | `palette_generator_plus` |
| :--- | ---: | ---: | ---: | ---: | ---: |
| **Raw 256×256, K = 16** | **5.25 ms** | — | — | — | `QuantizerCelebi`: 253.62 ms *(48.3×)* |
| **Raw 256×256, K = 128** | **0.68 ms** | — | — | — | `QuantizerCelebi`: 254.50 ms *(377.0×)* |
| **HD JPEG (1344×756)** | **16.09 ms** | 298.51 ms *(18.5×)* | 214.66 ms *(13.3×)* | 967.18 ms *(60.1×)* | 3,220.27 ms *(200.1×)* |
| **4K Baseline JPEG (3840×2160)** | **30.35 ms** | 567.94 ms *(18.7×)* | 280.98 ms *(9.3×)* | 6,769.99 ms *(223.0×)* | 5,221.16 ms *(172.0×)* |
| **4K Progressive JPEG (3840×2160)** | **5.71 ms** | 241.15 ms *(42.2×)* | 127.13 ms *(22.3×)* | 1,893.72 ms *(331.6×)* | 3,715.78 ms *(650.7×)* |
| **RGBA PNG (640×360)** | **5.33 ms** | 37.93 ms *(7.1×)* | 39.49 ms *(7.4×)* | 59.22 ms *(11.1×)* | 112.96 ms *(21.2×)* |

---

## 2. Desktop Results (Apple M3, Flutter 3.47.5 / Dart 3.13.4)

### End-to-End Compressed Image → Palette (`K = 16`, median ms)

| Workload | `fast_palette` (Async Isolate) | Flutter `ColorScheme` (Default) | Flutter `ColorScheme` (`ResizeImage 112`) | `palette_generator` | `palette_generator_plus` | `palette_generator_master` |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| **HD JPEG (1344×756)** | **3.25 ms** | 23.36 ms *(7.2×)* | 19.78 ms *(6.1×)* | 223.66 ms *(68.9×)* | 128.05 ms *(39.4×)* | 13.79 ms *(4.2×)* |
| **4K Baseline JPEG (3840×2160)** | **7.27 ms** | 47.38 ms *(6.5×)* | 24.25 ms *(3.3×)* | 1,296.17 ms *(178×)* | 654.75 ms *(90.0×)* | 71.28 ms *(9.8×)* |
| **4K Progressive JPEG (3840×2160)** | **3.91 ms** | 65.67 ms *(16.8×)* | 43.54 ms *(11.1×)* | 1,352.28 ms *(346×)* | 887.75 ms *(227×)* | 137.43 ms *(35.1×)* |
| **1080p RGBA8 PNG (1920×1080)** | **26.68 ms** | 48.60 ms *(1.8×)* | 37.72 ms *(1.4×)* | 378.04 ms *(14.2×)* | 230.06 ms *(8.6×)* | 32.96 ms *(1.2×)* |
| **4K RGBA8 PNG (3840×2160)** | **72.61 ms** | 82.02 ms *(1.1×)* | 71.70 ms *(1.0×)* | 1,267.34 ms *(17.5×)* | 768.78 ms *(10.6×)* | 101.57 ms *(1.4×)* |
| **20-Photo Gallery Batch (HD JPEGs)** | **16.92 ms** | 482.92 ms *(28.5×)* | 406.33 ms *(24.0×)* | — | — | — |

### Raw Pixel Quantizer Shootout (median ms)

| Input | `fast_palette` (C99 SIMD) | `fast_palette` (Pure Dart Web) | `QuantizerCelebi` | `QuantizerWu` | `palette_generator` | `palette_generator_plus` |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| **112×112, K = 16** | **0.39 ms** | 0.80 ms | 5.53 ms *(14.0×)* | 1.48 ms | 5.74 ms *(14.6×)* | 5.49 ms *(13.9×)* |
| **112×112, K = 128** | **0.45 ms** | 2.29 ms | 16.65 ms *(37.2×)* | 2.05 ms | 5.24 ms *(11.7×)* | 18.38 ms *(41.1×)* |
| **256×256, K = 16** | **0.32 ms** | 0.98 ms | 14.19 ms *(44.1×)* | 3.17 ms | 15.71 ms *(48.8×)* | 15.64 ms *(48.6×)* |
| **256×256, K = 128** | **0.71 ms** | 3.56 ms | 32.77 ms *(46.5×)* | 3.91 ms | 16.96 ms *(24.1×)* | 33.35 ms *(47.3×)* |
| **256×256 UI Icon (5 exact colors)** | **0.15 ms** | — | 4.97 ms *(34.3×)* | — | — | — |
| **256×256 Grayscale** | **0.13 ms** | — | 5.77 ms *(43.7×)* | — | — | — |

### Experimental `L1-Oklab-PCA` Mode (`256×256`, Verified Across All Targets)

| Platform | `K` | `experimentalOklabPca` (64 KB L1) | `standard` (842 KB L2) | `QuantizerCelebi` | Oklab RMSE (`PCA` vs `Celebi`) |
| :--- | ---: | ---: | ---: | ---: | ---: |
| **macOS (M3)** | 16 | **0.149 ms** | 0.516 ms *(3.5×)* | 69.53 ms *(465×)* | **0.03490** vs 0.03802 |
| **macOS (M3)** | 128 | **0.284 ms** | 1.510 ms *(5.3×)* | 58.45 ms *(206×)* | **0.01668** vs 0.01673 |
| **iOS (Simulator 18.5)** | 16 | **0.288 ms** | 0.528 ms *(1.8×)* | 19.80 ms *(69×)* | Verified `< 8` RGB vs `standard` |
| **iOS (Simulator 18.5)** | 128 | **0.266 ms** | 0.376 ms *(1.4×)* | 29.70 ms *(112×)* | Verified |
| **Android (AOT Profile)** | 16 | **0.557 ms** | 2.145 ms *(3.9×)* | 637.80 ms *(1,145×)* | Verified `< 8` RGB vs `standard` |
| **Android (AOT Profile)** | 128 | **0.332 ms** | 0.671 ms *(2.0×)* | 273.74 ms *(825×)* | Verified |

### Native C vs. `libjpeg-turbo 3.1.3` (Apple Silicon ARM64 NEON)

| Image | `fast_palette` (84 KB zero-dep C99 DC-only + 12-bit 2-Sym AC-Skip) | `libjpeg-turbo` NEON 1/8 DCT + Oklab | `libjpeg-turbo` NEON Full Decode + Oklab |
| :--- | ---: | ---: | ---: |
| **4K Baseline JPEG (3840×2160)** | **6.17 ms** *(5.47 ms Wu-only)* | 7.68 ms *(1.25×)* | 36.99 ms *(6.0×)* |
| **4K Progressive JPEG (3840×2160)** | **3.91 ms** | 32.18 ms *(8.2×)* | 60.70 ms *(15.5×)* |
| **HD Baseline JPEG (1344×756)** | **2.68 ms** | 3.72 ms *(1.39×)* | 7.31 ms *(2.7×)* |

---

## 3. Perceptual Quality Audit (8 Real Photos, Full-Res Ground Truth)

Measured as nearest-palette RMSE across full-resolution ground-truth pixels (**lower is better**):

| Method | K = 16 Oklab RMSE | K = 16 CIELAB RMSE | K = 16 sRGB RMSE | K = 128 Oklab RMSE | K = 128 CIELAB RMSE | K = 128 sRGB RMSE |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| **`fast_palette` (Full-Res Oklab TIE-Jancey)** | **0.02243** | 5.098 | **12.60** | **0.00904** | 2.075 | **4.79** |
| **`fast_palette` (JPEG DC-only, Zero IDCT)** | **0.02320** | 5.089 | **12.82** | **0.00982** | 2.177 | **5.08** |
| `fast_palette` (Pure Lloyd A/B control) | 0.02247 | — | — | 0.00906 | — | — |
| `material_color_utilities` (`QuantizerCelebi` 112×112) | 0.02468 | **4.745** | 13.04 | 0.00982 | **2.037** | 4.96 |
| `material_color_utilities` (`QuantizerWu` 112×112) | 0.02334 | 4.895 | 12.71 | 0.00937 | 2.087 | 4.91 |
| `palette_generator` (Median Cut 112×112) | 0.05433 | 11.843 | 30.59 | 0.02336 | 6.307 | 13.52 |
| `palette_generator_master` (112×112) | 0.07940 | 11.564 | 38.29 | 0.01338 | 2.518 | 6.03 |

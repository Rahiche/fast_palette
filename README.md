<p align="center">
  <img src="doc/assets/hero_showcase.png" alt="fast_palette — Color at 120Hz" width="100%" />
</p>

# fast_palette

**Dominant color & palette extraction for Flutter, rebuilt for 120Hz.**

**[Live Interactive Demo →](https://rahiche.github.io/fast_palette/)** · **[Short Technical Paper →](PAPER.md)** · **[Full Benchmarks →](doc/BENCHMARKS.md)**

Extract vivid, perceptually accurate **Oklab** palettes and Material 3 `ColorScheme`s in milliseconds — completely off the UI thread, with **zero GPU readback**, **zero external dependencies**, and an ~84 KB native engine that works out of the box on **iOS, Android, macOS, Linux, Windows, and Web**.

* **~4–9 ms on iOS · ~5–16 ms on Android (AOT)** for HD & 4K JPEGs — **up to 247×–650× faster** than legacy Flutter palette extractors.
* **Zero UI-thread jank** — bypasses Flutter's full-resolution GPU decode and `toByteData()` readback stalls.
* **Unlocks real-time color** — fast enough for **60 fps ambient video halos**, live camera streams, and butter-smooth 120Hz scrolling galleries.
* **Drop-in simple** — one line from bytes, files, assets, or any `ImageProvider`, with built-in WCAG text colors and Material 3 seed scoring.

---

## What Instant Color Unlocks

<p align="center">
  <img src="doc/assets/use_cases.png" alt="Real-world use cases: 60fps Video Halo, Fluid Media Theming, and 120Hz Photo Feeds" width="100%" />
</p>

* **Real-Time Video Halos (60 fps):** Drive YouTube Ambient / Apple TV+ style lighting around live video or camera feeds with zero-copy 64-byte aligned frame buffers.
* **Fluid Media & Music Players:** Transition full-bleed album-art gradients and WCAG-accessible controls with zero shimmer delay.
* **120Hz Photo Feeds:** Tint dozens of cards in parallel as the user scrolls — 20 HD photos in **~17 ms** total.

---

## Faster. Never Muddier.

<p align="center">
  <img src="doc/assets/speed_and_fidelity.png" alt="Speed and real palette fidelity comparison across Flutter packages" width="100%" />
</p>

| Platform *(4K Progressive JPEG)* | `fast_palette` | Flutter `ColorScheme` | `palette_generator_plus` | `palette_generator` |
| :--- | ---: | ---: | ---: | ---: |
| **iOS** *(Simulator)* | **5.5 ms** | 98.6 ms *(17.8×)* | 1.00 s *(181×)* | 1.37 s *(247×)* |
| **Android** *(AOT Profile)* | **5.7 ms** | 241.2 ms *(42.2×)* | 3.72 s *(650×)* | 1.89 s *(332×)* |

> Want the full numbers across 4K Baseline, HD JPEG, PNG, raw quantizers, `libjpeg-turbo`, and full-res perceptual RMSE? See the **[Benchmarks & Quality Report →](doc/BENCHMARKS.md)**.

---

## Default Engine: `L1-Oklab-PCA` (`PaletteMode.oklabPca`)

Out of the box, `fast_palette` runs **`PaletteMode.oklabPca`** — a **64 KB L1-resident AoS NEON lattice** paired with **oblique Oklab Principal-Component Bipartitioning** and automatic lossless exact-palette, 256-level grayscale, and narrow-gamut guards (13× less RAM, verified across macOS, iOS, Android AOT, and Web with lower Oklab RMSE than `QuantizerCelebi`). Need classic 5-bit Wu + Hamerly-TIE Jancey instead? Pass `PaletteOptions(mode: PaletteMode.wuJancey)` anytime:

| Platform *(256×256, K = 16)* | `oklabPca` *(Default)* | `wuJancey` *(Fallback)* | `QuantizerCelebi` |
| :--- | ---: | ---: | ---: |
| **macOS (M3)** | **0.15 ms** | 0.52 ms *(3.5×)* | 69.5 ms *(465×)* |
| **iOS (Simulator)** | **0.29 ms** | 0.53 ms *(1.8×)* | 19.8 ms *(69×)* |
| **Android (AOT Profile)** | **0.56 ms** | 2.15 ms *(3.9×)* | 637.8 ms *(1,145×)* |

---

## Quick Start

```yaml
dependencies:
  fast_palette: ^0.1.0
```

*Requires Dart `>= 3.10.0` / Flutter `>= 3.38.0`. No Rust toolchain or native setup required.*

```dart
import 'package:fast_palette/fast_palette.dart';

// 1. Extract from any ImageProvider, asset, file, or bytes (off the UI thread)
final palette = await FastPalette.fromImageProvider(
  const AssetImage('assets/photo.jpg'),
);

// 2. Use dominant color, semantic swatches, WCAG text colors, or Material 3 ColorScheme
final dominant = palette.dominant?.color;
final vibrant = palette.vibrant?.color;
final readableText = palette.dominant?.bodyTextColor; // WCAG AA >= 4.5:1
final colorScheme = palette.toColorScheme(brightness: Brightness.dark);

// 3. Real-time 60fps video / camera frame extraction (L1-Oklab-PCA is default: ~0.15 ms!)
final framePalette = extractPaletteFromRgba(rgba, width: 256, height: 256);

// 4. Optional classic 5-bit Wu + Hamerly-TIE Jancey fallback if ever needed
final classic = extractPaletteFromRgba(
  rgba,
  width: 256,
  height: 256,
  options: const PaletteOptions(mode: PaletteMode.wuJancey),
);
```

---

## Deep Dives

* **[Technical Paper (PAPER.md)](PAPER.md)** — Short, high-level technical paper summarizing the compressed-domain JPEG AC-skip automaton, streaming 64 KB PNG accumulator, experimental `L1-Oklab-PCA` mode, and key mobile/desktop results.
* **[Benchmarks & Perceptual Quality Report](doc/BENCHMARKS.md)** — Full iOS, Android AOT, macOS, `libjpeg-turbo`, and ground-truth RMSE tables.
* **[Architecture & Trade-Offs](doc/ARCHITECTURE.md)** — How compressed-domain decoding + Oklab SIMD work under the hood, plus honest trade-offs (4K PNG, WebP/HEIC fallback, Web WasmGC).
* **[Interactive Visual Demo](https://rahiche.github.io/fast_palette/)** — Live 60fps video halo race, scroll-scrubbed pipeline X-ray, and interactive fidelity split-curtain ([source](web_demo/index.html)).

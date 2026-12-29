![fast_palette — Color at 120Hz](https://raw.githubusercontent.com/Rahiche/fast_palette/main/doc/assets/hero_showcase.png)

# fast_palette

**Sub-2 ms 4K perceptual color palettes and 120Hz ambient video halos for Flutter.**

**[Try the Live Flutter Demo →](https://rahiche.github.io/fast_palette/)** · **[Live TV Halo Studio & 5-Ecosystem Shootout →](https://rahiche.github.io/libfastpalette/)**

Extract perceptually uniform **DIN99d** palettes, readable WCAG text colors, Material 3 themes, and **32-zone 120Hz ambient video halos** in milliseconds — without freezing your UI, without bloated dependencies, and without any native setup. Works out of the box on **iOS, Android, macOS, Linux, Windows, and Web**.

* **Sub-2 ms on 4K photos:** Extracts palettes from 4K Progressive JPEGs in **~1.5 ms** (`~0.4 ms` at 1080p) and 4K Baseline JPEGs in **~2.0 ms** via bit-exact 4-thread `SyncDC-JPEG` and Direct-L1 64 KiB fusion.\*
* **True-to-life `DIN99d` accuracy:** Defaults to Cui et al. `DIN99d` perceptual clustering (`−0.44` to `−0.57 ΔE₀₀` better than `Oklab` on real DSLR photos), with optional `sparseAc: true` micro-accent recovery (`8.9×–34.7×` tighter on small neon accents).\*
* **120Hz NV12 Ambient TV & Video Halos:** `AmbiL1Extractor` reads planar `NV12` camera/video frames directly in **~88 µs at 1080p (`11,310 FPS`)** with automatic **`0.60 µs` 2.39:1 cinema letterbox cropping** and Oklab scene-cut snapping.\*
* **Zero UI stutter:** Keeps animations and scrolling locked at 120Hz across large photo feeds.\*
* **Tiny & zero-setup:** Ships the zero-dependency [`libfastpalette`](https://github.com/Rahiche/libfastpalette) C99 SIMD engine for **JPEG, PNG, GIF & BMP**, compiling automatically via Dart Build Hooks on every native Flutter platform (with full pure-Dart / WasmGC parity on Web).\*

---

## What Instant Color Unlocks

![Real-world use cases: 60fps Video Halo, Fluid Media Theming, and 120Hz Photo Feeds](https://raw.githubusercontent.com/Rahiche/fast_palette/main/doc/assets/use_cases.png)

* **Real-Time Ambient TV & Video Halos:** Power YouTube Ambient / Philips Ambilight style 32-zone lighting around live video, camera streams, or physical LED strips — with automatic 2.39:1 black-bar detection so letterboxed movies never kill your top/bottom glow.
* **Instant Music & Media Players:** Fade into full-bleed album-art gradients and WCAG-readable controls the moment a track loads.
* **Effortless 120Hz Galleries:** Tint dozens of image cards in parallel while the user scrolls — no shimmer placeholders, no dropped frames.

---

## Faster. Never Muddier.

![Speed and real palette fidelity comparison across Flutter packages](https://raw.githubusercontent.com/Rahiche/fast_palette/main/doc/assets/speed_and_fidelity.png)

Other Flutter extractors either stall for over a second on high-resolution photos or trade away color accuracy to stay fast. **`fast_palette` gives you both** — sub-2 ms speed and higher perceptual accuracy (`DIN99d`) on every photo.\*

> Want the full 5-ecosystem benchmarks (`Swift`, `Python`, `Node.js`, `Java/Android`, `C/C++`), statistical tests across 33 unseen DSLR photos, and live TV halo demo? See the **[Conference Paper →](https://github.com/Rahiche/libfastpalette/blob/main/paper/CONFERENCE_PAPER.md)** or **[Live TV Halo Studio →](https://rahiche.github.io/libfastpalette/)**.

---

## Quick Start

```yaml
dependencies:
  fast_palette: ^0.2.0
```

```dart
import 'package:fast_palette/fast_palette.dart';

// Extract a DIN99d palette off-thread from any ImageProvider, asset, file, or bytes
final palette = await FastPalette.fromImageProvider(
  const AssetImage('assets/photo.jpg'),
);

// Ready for UI theming right away
final primary = palette.dominant?.color;
final accent = palette.vibrant?.color;
final textColor = palette.dominant?.bodyTextColor; // WCAG-readable contrast
final theme = palette.toColorScheme(brightness: Brightness.dark);
```

### Real-Time 120Hz Ambient Video Halo (`NV12` + Auto-Letterbox)

```dart
final ambi = AmbiL1Extractor(
  colorSpace: AmbiColorSpace.bt709,
  mode: AmbiMode.fast128K, // or AmbiMode.trilinear38K (0.44 ΔE₀₀)
);
final smoother = AmbiSmoother(); // Oklab deadband-EMA + instant scene-cut snap

// On each 60–120fps planar NV12 video/camera frame (~88 µs at 1080p):
final rawZones = ambi.extractNv12(
  nv12Bytes,
  width: 1920,
  height: 1080,
  autoCrop: true, // automatically skips 2.39:1 cinema black bars in 0.60 µs
);
final zones = smoother.step(rawZones); // 32 zones: 10 top, 10 bottom, 6 left, 6 right
final topLeftGlow = zones[0].color;

// When done:
ambi.dispose();
```

### Live RGBA Frames & Advanced Options

```dart
// Direct RGBA extraction for live frames:
final framePalette = extractPaletteFromRgba(rgba, width: 256, height: 256);

// Opt-in micro-accent recovery (small neon/UI dots) or custom color space:
final accentPalette = await FastPalette.fromBytes(
  jpegBytes,
  options: const PaletteOptions(
    colorSpace: PaletteColorSpace.din99d, // default (or PaletteColorSpace.oklab)
    sparseAc: true, // selective 8×8 IDCT micro-accent recovery (< 0.12 ms)
  ),
);
```

*(Prefer classic 5-bit Wu quantization as a fallback? Pass `options: const PaletteOptions(mode: PaletteMode.wuJancey)`.)*

---

## Learn More

* **[Live TV Halo Studio & 5-Ecosystem Shootout](https://rahiche.github.io/libfastpalette/)** — Real video playing with live 32-LED wall halo, split-screen 2.39:1 letterbox rescue, and interactive benchmarks.
* **[Live Flutter Web Demo](https://rahiche.github.io/fast_palette/)** — Compare Flutter palette packages in real time.
* **[Standalone Multi-Ecosystem Library (`libfastpalette`)](https://github.com/Rahiche/libfastpalette)** — The same zero-dependency C99 core for C/C++, Swift, Python, Node.js, Deno, Java/Kotlin, and Smart TVs.
* **[Conference Paper & Full Methodology](https://github.com/Rahiche/libfastpalette/blob/main/paper/CONFERENCE_PAPER.md)** — Complete statistical analysis (`n = 33` unseen DSLR photos), ablations, and negative results.

---

<sub>
\* <b>Notes &amp; methodology:</b> Native C99 benchmarks on Apple M3 (`K = 16`, `DIN99d` Direct-L1) measure `1.43 ms` on 4K Progressive JPEG (`0.40 ms` at 1080p, `+0.073 ΔE₀₀` via single-pass `Al <= 1` early exit), `1.99 ms` on 4K Baseline JPEG (`0.73 ms` at 1080p, `100/100` `memcmp == 0` bit-exact via 4-thread `SyncDC-JPEG`), `57.6 ms` on 4K RGBA8 PNG (zero framebuffer, NEON row unfiltering), and `88.4 µs` (`11,310 FPS`) on 1080p planar `NV12` `AmbiL1` (`220.7 µs` at 4K, `0.60 µs` automatic 2.39:1 letterbox detection). WebP/HEIC/AVIF automatically fall back to Flutter's codec + native SIMD quantization, and Flutter Web uses an equivalent pure-Dart / WasmGC engine (requires Dart 3.10+ / Flutter 3.38+). See the <a href="https://github.com/Rahiche/libfastpalette/blob/main/paper/CONFERENCE_PAPER.md">Conference Paper</a> for full hardware details and trade-offs.
</sub>

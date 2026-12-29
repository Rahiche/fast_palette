![fast_palette — Color at 120Hz](https://raw.githubusercontent.com/Rahiche/fast_palette/main/doc/assets/hero_showcase.png)

# fast_palette

**Instant, vivid color extraction for Flutter — built for 120Hz.**

**[Try the Live Interactive Demo →](https://rahiche.github.io/fast_palette/)**

Extract dominant colors, rich palettes, readable text colors, and Material 3 themes in milliseconds — without freezing your UI, without bloated dependencies, and without any native setup. Works out of the box on **iOS, Android, macOS, Linux, Windows, and Web**.

* **Blazing fast:** Extracts palettes from 4K photos in **~4–8 ms on iOS & Android** — **up to 649× faster** than legacy Flutter palette packages.\*
* **Zero UI stutter:** Keeps animations and scrolling locked at 120Hz, even across large photo feeds.\*
* **True-to-life colors:** Captures vibrant neons, golden highlights, and subtle tones instead of washed-out averages.\*
* **Built for live motion:** Fast enough to drive **60–120fps ambient video halos** and live camera lighting in real time.\*
* **Tiny & zero-setup:** Ships an **~85 KB** zero-dependency native engine for **JPEG, PNG, GIF & BMP**, compiling automatically on every native Flutter platform.\*

---

## What Instant Color Unlocks

![Real-world use cases: 60fps Video Halo, Fluid Media Theming, and 120Hz Photo Feeds](https://raw.githubusercontent.com/Rahiche/fast_palette/main/doc/assets/use_cases.png)

* **Real-Time Video Halos:** Power YouTube Ambient / Apple TV+ style lighting around live video, camera streams, or physical TV LED bias lighting with zero noticeable lag.
* **Instant Music & Media Players:** Fade into full-bleed album-art gradients and readable controls the moment a track loads.
* **Effortless 120Hz Galleries:** Tint dozens of image cards in parallel while the user scrolls — no shimmer placeholders, no dropped frames.

---

## Faster. Never Muddier.

![Speed and real palette fidelity comparison across Flutter packages](https://raw.githubusercontent.com/Rahiche/fast_palette/main/doc/assets/speed_and_fidelity.png)

Other Flutter extractors either stall for over a second on high-resolution photos or trade away color accuracy to stay fast. **`fast_palette` gives you both** — instant results and richer, more accurate palettes on every photo.\*

> Want the exact device numbers, perceptual accuracy scores, and head-to-head comparisons? Read the **[Full Benchmark Report →](https://github.com/Rahiche/fast_palette/blob/main/doc/BENCHMARKS.md)** or the **[Short Technical Paper →](https://github.com/Rahiche/fast_palette/blob/main/PAPER.md)**.

---

## Quick Start

```yaml
dependencies:
  fast_palette: ^0.1.1
```

```dart
import 'package:fast_palette/fast_palette.dart';

// Extract a full palette from any ImageProvider, asset, file, or bytes
final palette = await FastPalette.fromImageProvider(
  const AssetImage('assets/photo.jpg'),
);

// Ready for UI theming right away
final primary = palette.dominant?.color;
final accent = palette.vibrant?.color;
final textColor = palette.dominant?.bodyTextColor; // WCAG-readable contrast
final theme = palette.toColorScheme(brightness: Brightness.dark);
```

Want to extract directly from live video or camera frames?

```dart
final framePalette = extractPaletteFromRgba(rgba, width: 256, height: 256);
```

*(Prefer the classic quantization engine as a fallback? Pass `options: const PaletteOptions(mode: PaletteMode.wuJancey)`.)*

---

## Learn More

* **[Live Interactive Demo](https://rahiche.github.io/fast_palette/)** — Watch every Flutter package race in real time, compare visual color quality, and test live 60fps video halos.
* **[Short Technical Paper](https://github.com/Rahiche/fast_palette/blob/main/PAPER.md)** — Verified architecture, honest trade-offs, cross-ecosystem applicability, and ambient TV lighting notes.
* **[Full Benchmarks & Quality Report](https://github.com/Rahiche/fast_palette/blob/main/doc/BENCHMARKS.md)** — Complete iOS, Android, macOS, and exact `CIEDE2000` tables across `K = 8, 16, 64, 128`.
* **[Architecture & Trade-Offs](https://github.com/Rahiche/fast_palette/blob/main/doc/ARCHITECTURE.md)** — Under-the-hood details, system requirements, and honest notes on PNGs, WebP/HEIC, and micro-accents.

---

<sub>
\* <b>Notes &amp; methodology:</b> Headline speed figures (4.3–7.5 ms on 4K Progressive JPEGs across macOS M3, virtualized iOS 18.5 Simulator, and virtualized Android 17 AOT <code>--profile</code>; up to 649× faster vs. <code>palette_generator_plus</code> on 4K Baseline JPEG and up to 439× faster vs. discontinued <code>palette_generator</code> on 4K Progressive JPEG) reflect median cold extraction latency; raw live-frame quantization runs in 0.14–0.32 ms on 256×256 frames. 4K PNGs decode off-thread at ~57.5 ms (1.2× faster than Flutter's codec on idle CPU, ~34× less heap), WebP/HEIC/AVIF automatically fall back to Flutter's codec + native quantization, and Flutter Web uses a pure-Dart / WasmGC engine (requires Dart 3.10+ / Flutter 3.38+). For complete test hardware, edge cases, and perceptual accuracy numbers, see the <a href="https://github.com/Rahiche/fast_palette/blob/main/PAPER.md">Short Technical Paper</a>, <a href="https://github.com/Rahiche/fast_palette/blob/main/doc/BENCHMARKS.md">Benchmarks &amp; Quality Report</a>, and <a href="https://github.com/Rahiche/fast_palette/blob/main/doc/ARCHITECTURE.md">Architecture &amp; Trade-Offs</a>.
</sub>

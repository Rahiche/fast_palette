<p align="center">
  <img src="doc/assets/hero_showcase.png" alt="fast_palette — Color at 120Hz" width="100%" />
</p>

# fast_palette

**Instant, vivid color extraction for Flutter — built for 120Hz.**

**[Try the Live Interactive Demo →](https://rahiche.github.io/fast_palette/)**

Extract dominant colors, rich palettes, readable text colors, and Material 3 themes in milliseconds — without freezing your UI, without bloated dependencies, and without any native setup. Works out of the box on **iOS, Android, macOS, Linux, Windows, and Web**.

* **Blazing fast:** Extracts palettes from 4K photos in **~5 ms on iOS & Android** — **up to 650× faster** than legacy Flutter palette packages.\*
* **Zero UI stutter:** Keeps animations and scrolling locked at 120Hz, even across large photo feeds.\*
* **True-to-life colors:** Captures vibrant neons, golden highlights, and subtle tones instead of washed-out averages.\*
* **Built for live motion:** Fast enough to drive **60fps ambient video halos** and live camera lighting in real time.\*
* **Tiny & zero-setup:** Ships with zero external libraries and compiles automatically on every Flutter platform.\*

---

## What Instant Color Unlocks

<p align="center">
  <img src="doc/assets/use_cases.png" alt="Real-world use cases: 60fps Video Halo, Fluid Media Theming, and 120Hz Photo Feeds" width="100%" />
</p>

* **Real-Time Video Halos:** Power YouTube Ambient / Apple TV+ style lighting around live video or camera streams with zero noticeable lag.
* **Instant Music & Media Players:** Fade into full-bleed album-art gradients and readable controls the moment a track loads.
* **Effortless 120Hz Galleries:** Tint dozens of image cards in parallel while the user scrolls — no shimmer placeholders, no dropped frames.

---

## Faster. Never Muddier.

<p align="center">
  <img src="doc/assets/speed_and_fidelity.png" alt="Speed and real palette fidelity comparison across Flutter packages" width="100%" />
</p>

Other Flutter extractors either stall for over a second on high-resolution photos or trade away color accuracy to stay fast. **`fast_palette` gives you both** — instant results and richer, more accurate palettes on every photo.\*

> Want the exact device numbers, perceptual accuracy scores, and head-to-head comparisons? Read the **[Full Benchmark Report →](doc/BENCHMARKS.md)** or the **[Short Technical Paper →](PAPER.md)**.

---

## Quick Start

```yaml
dependencies:
  fast_palette: ^0.1.0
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
* **[Short Technical Paper](PAPER.md)** — High-level overview of how `fast_palette` achieves sub-millisecond extraction and its key findings.
* **[Full Benchmarks & Quality Report](doc/BENCHMARKS.md)** — Complete iOS, Android, macOS, and accuracy tables across every image format.
* **[Architecture & Trade-Offs](doc/ARCHITECTURE.md)** — Under-the-hood details and honest notes on PNGs, WebP/HEIC, and Flutter Web.

---

<sub>
\* <b>Notes & methodology:</b> Headline speed figures (~5 ms on iOS Simulator and Android AOT `--profile`, up to 650× faster vs. <code>palette_generator_plus</code> and up to 346× faster vs. <code>palette_generator</code>) reflect median cold extraction latency on 4K Progressive JPEGs; raw live-frame quantization runs in ~0.15–0.56 ms on 256×256 frames. 4K PNGs are ~1.1× faster than Flutter's built-in codec (with far lower memory and off-thread execution), non-JPEG/PNG formats automatically fall back to Flutter's codec, and Flutter Web uses a pure-Dart / WasmGC engine. Requires Dart 3.10+ / Flutter 3.38+. For complete test hardware, edge cases, and perceptual accuracy numbers, see the <a href="PAPER.md">Short Technical Paper</a>, <a href="doc/BENCHMARKS.md">Benchmarks &amp; Quality Report</a>, and <a href="doc/ARCHITECTURE.md">Architecture &amp; Trade-Offs</a>.
</sub>

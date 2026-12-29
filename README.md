![fast_palette — Color at 120Hz](https://raw.githubusercontent.com/Rahiche/fast_palette/main/doc/assets/hero_showcase.png)

# fast_palette

**2 ms perceptual color palettes and ambient video halos for Flutter.**

**[Try the Live Demo →](https://rahiche.github.io/fast_palette/)**

* **Fast:** Extracts dominant colors in milliseconds — up to 24× faster than Flutter's built-in extractor.
* **Accurate:** Perceptual `DIN99d` palettes with WCAG-readable text colors and Material 3 `ColorScheme` support.
* **Live Video Ready:** Drives real-time ambient halos directly from decoded video and camera frames.

---

## What Instant Color Unlocks

### Ambient TV Halos

![Ambient TV Halos](https://raw.githubusercontent.com/Rahiche/fast_palette/main/doc/assets/demo_tv_halo.jpg)

### Instant Media Theming

![Instant Media Theming](https://raw.githubusercontent.com/Rahiche/fast_palette/main/doc/assets/demo_media_theming.jpg)

### Fluid Photo Feeds

![Fluid Photo Feeds](https://raw.githubusercontent.com/Rahiche/fast_palette/main/doc/assets/demo_photo_feeds.jpg)

---

## Faster. Never Muddier.

![Flutter 4K photo extraction benchmark](https://raw.githubusercontent.com/Rahiche/fast_palette/main/doc/assets/speed_and_fidelity.png)

Milliseconds of latency without sacrificing color accuracy.

---

## Quick Start

```yaml
dependencies:
  fast_palette: ^0.2.1
```

```dart
import 'package:fast_palette/fast_palette.dart';

final palette = await FastPalette.fromImageProvider(
  const AssetImage('assets/photo.jpg'),
);

final primary = palette.dominant?.color;
final accent = palette.vibrant?.color;
final textColor = palette.dominant?.bodyTextColor;
final theme = palette.toColorScheme(brightness: Brightness.dark);
```

---

## Learn More

* **[Advanced Usage & Live Video API](https://github.com/Rahiche/fast_palette/blob/main/doc/USAGE.md)** — Ambient video halos, decoded RGBA frames, options, and notes.
* **[Benchmarks & Methodology](https://github.com/Rahiche/fast_palette/blob/main/doc/BENCHMARKS.md)** — Full cross-platform benchmarks, accuracy data, and research paper.

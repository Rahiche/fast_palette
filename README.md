![fast_palette — Palette and ambient lighting examples](https://raw.githubusercontent.com/Rahiche/fast_palette/main/doc/assets/hero_showcase.png)

# fast_palette

Extract perceptual color palettes from images, generate Material 3 themes and drive ambient lighting from decoded video frames in Flutter.

**[Try the Live Demo →](https://rahiche.github.io/fast_palette/)**

Large JPEGs are fast because the decoder can use one color per 8×8 block. This preserves broad color regions but can miss small accents. PNG still needs full decompression. See the [quality options](https://github.com/Rahiche/fast_palette/blob/main/doc/USAGE.md#jpeg-quality-options) when fine detail matters.

---

## New in 0.2.2

The parallel JPEG decoder now preserves distinct colors that share a histogram bin. Large PNGs sample different positions within repeating patterns. For more detail, set `PaletteOptions(refineProgressiveDc: true)` to read the remaining progressive JPEG block averages or `PaletteOptions(densePng: true)` to count every eligible PNG pixel up to 16 megapixels.

## What Instant Color Unlocks

### Ambient TV Halos

![Ambient TV Halos](https://raw.githubusercontent.com/Rahiche/fast_palette/main/doc/assets/demo_tv_halo.jpg)

### Instant Media Theming

![Instant Media Theming](https://raw.githubusercontent.com/Rahiche/fast_palette/main/doc/assets/demo_media_theming.jpg)

### Fluid Photo Feeds

![Fluid Photo Feeds](https://raw.githubusercontent.com/Rahiche/fast_palette/main/doc/assets/demo_photo_feeds.jpg)

---

## How fast is theme creation?

Median milliseconds from in-memory bytes to a Material `ColorScheme` for **one 4K photo** on an Apple M3, macOS release build. Lower is faster. The first three methods start with an empty decoded image cache. The last reuses a decoded 112 px thumbnail.

| 3840×2160 | fast_palette (16 colors) | Flutter default | Flutter resized | Flutter cached |
|---|---:|---:|---:|---:|
| Baseline JPEG | 2.43 | 61.36 | 37.51 | 29.27 |
| Progressive JPEG | 1.80 | 79.48 | 55.14 | 29.25 |
| RGBA PNG | 53.27 | 82.50 | 82.34 | 27.93 |

JPEG showed the largest gains. For this PNG, Flutter was faster with a cached thumbnail. The two algorithms can choose different theme colors. [See how to reproduce the comparison](https://github.com/Rahiche/fast_palette/blob/main/doc/BENCHMARKS.md) and [inspect all 25 samples per method](https://github.com/Rahiche/fast_palette/blob/main/benchmark/theme_m3.json).

---

## Quick Start

```yaml
dependencies:
  fast_palette: ^0.2.2
```

```dart
import 'package:fast_palette/fast_palette.dart';
import 'package:flutter/widgets.dart';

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

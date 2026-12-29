# Advanced Usage & Notes

## Real-Time 120Hz Ambient Video Halo (`NV12` + Auto-Letterbox)

`AmbiL1Extractor` reads planar `NV12` video or camera frames directly (~88 µs at 1080p, `11,310 FPS`) with zero RGB conversion, automatic 2.39:1 cinema letterbox cropping (`0.60 µs`), and Oklab scene-cut snapping:

```dart
import 'package:fast_palette/fast_palette.dart';

final ambi = AmbiL1Extractor(
  colorSpace: AmbiColorSpace.bt709,
  mode: AmbiMode.fast128K, // or AmbiMode.trilinear38K (0.44 ΔE₀₀)
);
final smoother = AmbiSmoother(); // Oklab deadband-EMA + instant scene-cut snap

final rawZones = ambi.extractNv12(
  nv12Bytes,
  width: 1920,
  height: 1080,
  autoCrop: true, // automatically skips 2.39:1 cinema black bars
);
final zones = smoother.step(rawZones); // 32 zones: 10 top, 10 bottom, 6 left, 6 right
final topLeftGlow = zones[0].color;

// Dispose when finished:
ambi.dispose();
```

## Already-Decoded RGBA Frames

When you already hold decoded `RGBA` pixels in memory, skip decoding completely (`0.14 ms` on `256×256` RGBA — up to `273×` faster than Flutter's `QuantizerCelebi`):

```dart
final framePalette = extractPaletteFromRgba(rgba, width: 256, height: 256);
```

## Palette Options & Micro-Accent Recovery

```dart
final palette = await FastPalette.fromBytes(
  jpegBytes,
  options: const PaletteOptions(
    colorSpace: PaletteColorSpace.din99d, // default (or PaletteColorSpace.oklab)
    sparseAc: true, // opt-in selective 8×8 IDCT micro-accent recovery
  ),
);
```

To use classic 5-bit Wu quantization as a fallback, pass `options: const PaletteOptions(mode: PaletteMode.wuJancey)`.

## Platform & Methodology Notes

* **Supported formats:** Native C99 SIMD compressed-domain/streaming decoders for **JPEG, PNG, GIF, and BMP** compiled automatically via Dart Build Hooks (requires Dart 3.10+ / Flutter 3.38+). WebP/HEIC/AVIF automatically fall back to Flutter's codec + native SIMD quantization. Flutter Web uses an equivalent pure-Dart / WasmGC engine.
* **Standalone C99 library:** Need the same engine for C/C++, Swift, Python, Node.js, Deno, Java, or Smart TVs? See [`libfastpalette`](https://github.com/Rahiche/libfastpalette), the [Live TV Halo Studio](https://rahiche.github.io/libfastpalette/), and the [Conference Paper](https://github.com/Rahiche/libfastpalette/blob/main/paper/CONFERENCE_PAPER.md).
* **Full benchmarks:** See [BENCHMARKS.md](BENCHMARKS.md) and [PAPER.md](../PAPER.md) for all macOS, iOS, and Android measurements, `CIEDE2000` perceptual accuracy tables, and trade-offs.

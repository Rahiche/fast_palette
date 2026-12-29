# Advanced Usage & Notes

## Ambient video halos from NV12

`AmbiL1Extractor` samples decoded NV12 camera or video buffers directly. It can crop black bars and smooth zone colors between scene changes. Measurements of this CPU step exclude capture, video decoding, frame transfer and display. A reciprocal extraction time in frames per second would overstate actual video throughput.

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

If the application already holds RGBA pixels, pass them directly to the quantizer. This skips image decoding. Include any GPU readback or pixel conversion in your own end-to-end timing.

```dart
final framePalette = extractPaletteFromRgba(rgba, width: 256, height: 256);
```

## PNG sampling

For large PNGs, the native decoder varies the sample position within 2×2 or 4×4 tiles. This reduces the risk of missing a repeated color. Indexed PNGs use exact index counts up to 16 megapixels.

When small accents or exact populations matter, use `PaletteOptions(densePng: true)` (available since 0.2.2). It includes every PNG pixel up to 16 megapixels, subject to the transparency setting. Larger images retain a sampling limit to keep histogram sums in range. Other formats are unaffected. PNG decompression still processes the full stream.

## JPEG quality options

The native fast path uses one average per 8×8 block on large JPEGs. Small accents may disappear. On eligible progressive files it can stop with the last DC bit still missing. Choose according to the detail you need.

* `PaletteOptions(refineProgressiveDc: true)` reads the available progressive DC refinement scans. It improves the precision of block averages and uses extra memory for the DC grid. It still skips fine AC detail. This option is available since 0.2.2.
* `PaletteOptions(forceFullJpegDecode: true)` requests full decoding. For progressive JPEG, use the asynchronous `FastPalette.fromBytes` API. The asynchronous fallback uses Flutter's codec at the original dimensions, which can require a full RGBA buffer. The synchronous native API only supports full IDCT for interleaved baseline JPEGs.
* `PaletteOptions(sparseAc: true)` selectively recovers detail in eligible baseline blocks. Try it when a small bright accent matters.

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

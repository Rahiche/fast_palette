// ignore_for_file: avoid_print

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fast_palette/fast_palette.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

double _srgbToLin(int c8) {
  final v = c8 / 255.0;
  return v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
}

(double, double, double) _argbToOklab(int argb) {
  final r = _srgbToLin((argb >> 16) & 0xFF);
  final g = _srgbToLin((argb >> 8) & 0xFF);
  final b = _srgbToLin(argb & 0xFF);
  final l = math.pow(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b, 1 / 3).toDouble();
  final m = math.pow(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b, 1 / 3).toDouble();
  final s = math.pow(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b, 1 / 3).toDouble();
  return (
    0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
    1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
    0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
  );
}

double _oklabRmse(Uint32List pixels, List<int> palette) {
  final pOk = palette.map(_argbToOklab).toList();
  var sum = 0.0, cnt = 0;
  final step = math.max(1, pixels.length ~/ 15000);
  for (var i = 0; i < pixels.length; i += step) {
    final (L, a, b) = _argbToOklab(pixels[i]);
    var best = double.infinity;
    for (final p in pOk) {
      final d = (L - p.$1) * (L - p.$1) + (a - p.$2) * (a - p.$2) + (b - p.$3) * (b - p.$3);
      if (d < best) best = d;
    }
    sum += best;
    cnt++;
  }
  return math.sqrt(sum / cnt);
}

double _bench(int runs, void Function() fn) {
  for (var i = 0; i < 3; i++) {
    fn();
  }
  final times = <double>[];
  for (var i = 0; i < runs; i++) {
    final sw = Stopwatch()..start();
    fn();
    sw.stop();
    times.add(sw.elapsedMicroseconds / 1000.0);
  }
  times.sort();
  return times[times.length ~/ 2];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Full audit of L1-Oklab-PCA vs Standard across photos, encoded 4K, grayscale, gradients, and rainbow noise', () {
    final photoPaths = [
      '/Users/raoufrahiche/.gemini/antigravity/scratch/fast_palette/web_demo/assets/tokyo.jpg',
      '/Users/raoufrahiche/.gemini/antigravity/scratch/fast_palette/web_demo/assets/wave.jpg',
      '/Users/raoufrahiche/.gemini/antigravity/scratch/fast_palette/web_demo/assets/aurora.jpg',
      '/Users/raoufrahiche/.gemini/antigravity/scratch/fast_palette/web_demo/assets/botanical.jpg',
      '/Users/raoufrahiche/.gemini/antigravity/scratch/fast_palette/example/assets/hd_baseline.jpg',
      '/Users/raoufrahiche/.gemini/antigravity/scratch/fast_palette/example/assets/photo_4k_baseline.jpg',
      '/Users/raoufrahiche/.gemini/antigravity/scratch/fast_palette/example/assets/photo_4k_progressive.jpg',
      '/Users/raoufrahiche/.gemini/antigravity/scratch/fast_palette/example/assets/sample_rgba.png',
    ];

    print('\n=== 1. ENCODED BYTES (JPEG & PNG) HEAD-TO-HEAD ===');
    for (final path in photoPaths) {
      final bytes = File(path).readAsBytesSync();
      final name = path.split('/').last;
      final dec = img.decodeImage(bytes)!;
      final argb = Uint32List(dec.width * dec.height);
      var kIdx = 0;
      for (var y = 0; y < dec.height; y++) {
        for (var x = 0; x < dec.width; x++) {
          final p = dec.getPixel(x, y);
          argb[kIdx++] = 0xFF000000 | (p.r.toInt() << 16) | (p.g.toInt() << 8) | p.b.toInt();
        }
      }
      for (final k in [16, 128]) {
        late PaletteResult rStd, rPca;
        final tStd = _bench(12, () => rStd = extractPaletteFromBytes(bytes, options: PaletteOptions(maxColors: k, mode: PaletteMode.standard)));
        final tPca = _bench(12, () => rPca = extractPaletteFromBytes(bytes, options: PaletteOptions(maxColors: k, mode: PaletteMode.experimentalOklabPca)));
        final eStd = _oklabRmse(argb, rStd.colors.map((c) => c.argb).toList());
        final ePca = _oklabRmse(argb, rPca.colors.map((c) => c.argb).toList());
        print('  ${name.padRight(24)} K=${k.toString().padLeft(3)} | Std ${tStd.toStringAsFixed(2)}ms (RMSE ${eStd.toStringAsFixed(5)}, n=${rStd.colors.length}) | PCA ${tPca.toStringAsFixed(2)}ms (RMSE ${ePca.toStringAsFixed(5)}, n=${rPca.colors.length})');
      }
    }

    print('\n=== 2. STRESS EDGE CASES ===');
    // A. Smooth 256-level grayscale ramp (256x256)
    final grayRgba = Uint8List(256 * 256 * 4);
    final grayArgb = Uint32List(256 * 256);
    for (var i = 0; i < 256 * 256; i++) {
      final v = i & 0xFF;
      grayRgba[i * 4] = v;
      grayRgba[i * 4 + 1] = v;
      grayRgba[i * 4 + 2] = v;
      grayRgba[i * 4 + 3] = 255;
      grayArgb[i] = 0xFF000000 | (v << 16) | (v << 8) | v;
    }
    for (final k in [16, 64, 128]) {
      final rStd = extractPaletteFromRgba(grayRgba, width: 256, height: 256, options: PaletteOptions(maxColors: k, mode: PaletteMode.standard));
      final rPca = extractPaletteFromRgba(grayRgba, width: 256, height: 256, options: PaletteOptions(maxColors: k, mode: PaletteMode.experimentalOklabPca));
      final eStd = _oklabRmse(grayArgb, rStd.colors.map((c) => c.argb).toList());
      final ePca = _oklabRmse(grayArgb, rPca.colors.map((c) => c.argb).toList());
      print('  Grayscale 256-ramp K=${k.toString().padLeft(3)} | Std n=${rStd.colors.length} RMSE=${eStd.toStringAsFixed(5)} | PCA n=${rPca.colors.length} RMSE=${ePca.toStringAsFixed(5)}');
    }

    // B. Subtle low-contrast dark gradient (RGB 10..42)
    final darkRgba = Uint8List(256 * 256 * 4);
    final darkArgb = Uint32List(256 * 256);
    for (var y = 0; y < 256; y++) {
      for (var x = 0; x < 256; x++) {
        final i = y * 256 + x;
        final r = 10 + (x >> 3);
        final g = 10 + (y >> 3);
        final b = 14 + ((x + y) >> 4);
        darkRgba[i * 4] = r;
        darkRgba[i * 4 + 1] = g;
        darkRgba[i * 4 + 2] = b;
        darkRgba[i * 4 + 3] = 255;
        darkArgb[i] = 0xFF000000 | (r << 16) | (g << 8) | b;
      }
    }
    for (final k in [16, 64]) {
      final rStd = extractPaletteFromRgba(darkRgba, width: 256, height: 256, options: PaletteOptions(maxColors: k, mode: PaletteMode.standard));
      final rPca = extractPaletteFromRgba(darkRgba, width: 256, height: 256, options: PaletteOptions(maxColors: k, mode: PaletteMode.experimentalOklabPca));
      final eStd = _oklabRmse(darkArgb, rStd.colors.map((c) => c.argb).toList());
      final ePca = _oklabRmse(darkArgb, rPca.colors.map((c) => c.argb).toList());
      print('  Dark subtle grad   K=${k.toString().padLeft(3)} | Std n=${rStd.colors.length} RMSE=${eStd.toStringAsFixed(5)} | PCA n=${rPca.colors.length} RMSE=${ePca.toStringAsFixed(5)}');
    }

    // C. Worst-case uniform RGB rainbow noise (all 4096 bins populated!) at K=256
    final noiseRgba = Uint8List(512 * 512 * 4);
    final noiseArgb = Uint32List(512 * 512);
    var seed = 123456789;
    for (var i = 0; i < 512 * 512; i++) {
      seed = (seed * 1664525 + 1013904223) & 0xFFFFFFFF;
      final r = (seed >> 16) & 0xFF;
      final g = (seed >> 8) & 0xFF;
      final b = seed & 0xFF;
      noiseRgba[i * 4] = r;
      noiseRgba[i * 4 + 1] = g;
      noiseRgba[i * 4 + 2] = b;
      noiseRgba[i * 4 + 3] = 255;
      noiseArgb[i] = 0xFF000000 | (r << 16) | (g << 8) | b;
    }
    for (final k in [16, 128, 256]) {
      late PaletteResult rStd, rPca;
      final tStd = _bench(8, () => rStd = extractPaletteFromRgba(noiseRgba, width: 512, height: 512, options: PaletteOptions(maxColors: k, mode: PaletteMode.standard)));
      final tPca = _bench(8, () => rPca = extractPaletteFromRgba(noiseRgba, width: 512, height: 512, options: PaletteOptions(maxColors: k, mode: PaletteMode.experimentalOklabPca)));
      final eStd = _oklabRmse(noiseArgb, rStd.colors.map((c) => c.argb).toList());
      final ePca = _oklabRmse(noiseArgb, rPca.colors.map((c) => c.argb).toList());
      print('  Rainbow noise 512  K=${k.toString().padLeft(3)} | Std ${tStd.toStringAsFixed(2)}ms RMSE=${eStd.toStringAsFixed(5)} | PCA ${tPca.toStringAsFixed(2)}ms RMSE=${ePca.toStringAsFixed(5)}');
    }
  });
}

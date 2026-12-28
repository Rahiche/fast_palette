// ignore_for_file: avoid_print

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fast_palette/fast_palette.dart';
import 'package:fast_palette/src/backend_pure.dart' as fp_pure;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_color_utilities/quantize/quantizer_celebi.dart';
import 'package:material_color_utilities/quantize/quantizer_wu.dart';
import 'package:palette_generator/palette_generator.dart' as pg;
import 'package:palette_generator_master/palette_generator_master.dart' as pgm;
import 'package:palette_generator_plus/palette_generator_plus.dart' as pgp;

// ================= Perceptual Color Metrics (Oklab, CIELAB, sRGB) =================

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

double _labF(double t) => t > 0.008856 ? math.pow(t, 1 / 3).toDouble() : (7.787 * t + 16.0 / 116.0);

(double, double, double) _argbToCielab(int argb) {
  final r = _srgbToLin((argb >> 16) & 0xFF);
  final g = _srgbToLin((argb >> 8) & 0xFF);
  final b = _srgbToLin(argb & 0xFF);
  final x = (0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047;
  final y = (0.2126729 * r + 0.7151522 * g + 0.0721750 * b) / 1.00000;
  final z = (0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883;
  final fx = _labF(x), fy = _labF(y), fz = _labF(z);
  return (116.0 * fy - 16.0, 500.0 * (fx - fy), 200.0 * (fy - fz));
}

class _QualityMetrics {
  final double oklabRmse;
  final double cielabRmse;
  final double srgbRmse;
  const _QualityMetrics(this.oklabRmse, this.cielabRmse, this.srgbRmse);
}

/// Computes exact ground-truth nearest-palette RMSE across a representative
/// grid of pixels from the full-resolution image.
_QualityMetrics _measureQuality(Uint32List groundTruthArgb, List<int> paletteArgb) {
  if (paletteArgb.isEmpty) return const _QualityMetrics(999, 999, 999);
  final pOk = paletteArgb.map(_argbToOklab).toList();
  final pLab = paletteArgb.map(_argbToCielab).toList();
  final pR = paletteArgb.map((c) => (c >> 16) & 0xFF).toList();
  final pG = paletteArgb.map((c) => (c >> 8) & 0xFF).toList();
  final pB = paletteArgb.map((c) => c & 0xFF).toList();

  var sumOk = 0.0;
  var sumLab = 0.0;
  var sumRgb = 0.0;
  var count = 0;

  // Stride evenly so evaluation over 8 full-res photos finishes in seconds
  final step = math.max(1, groundTruthArgb.length ~/ 12000);
  for (var i = 0; i < groundTruthArgb.length; i += step) {
    final px = groundTruthArgb[i];
    final (oL, oA, oB) = _argbToOklab(px);
    final (lL, lA, lB) = _argbToCielab(px);
    final r = (px >> 16) & 0xFF;
    final g = (px >> 8) & 0xFF;
    final b = px & 0xFF;

    var bestOk = double.infinity;
    var bestLab = double.infinity;
    var bestRgb = double.infinity;
    for (var j = 0; j < paletteArgb.length; j++) {
      final dOk = (oL - pOk[j].$1) * (oL - pOk[j].$1) +
          (oA - pOk[j].$2) * (oA - pOk[j].$2) +
          (oB - pOk[j].$3) * (oB - pOk[j].$3);
      if (dOk < bestOk) bestOk = dOk;

      final dLab = (lL - pLab[j].$1) * (lL - pLab[j].$1) +
          (lA - pLab[j].$2) * (lA - pLab[j].$2) +
          (lB - pLab[j].$3) * (lB - pLab[j].$3);
      if (dLab < bestLab) bestLab = dLab;

      final dr = r - pR[j], dg = g - pG[j], db = b - pB[j];
      final dRgb = (dr * dr + dg * dg + db * db).toDouble();
      if (dRgb < bestRgb) bestRgb = dRgb;
    }
    sumOk += bestOk;
    sumLab += bestLab;
    sumRgb += bestRgb;
    count++;
  }
  return _QualityMetrics(
    math.sqrt(sumOk / count),
    math.sqrt(sumLab / count),
    math.sqrt(sumRgb / count),
  );
}

Future<double> _benchAsync(String label, int warmup, int runs, Future<void> Function() fn) async {
  for (var i = 0; i < warmup; i++) {
    await fn();
  }
  final times = <double>[];
  for (var i = 0; i < runs; i++) {
    final sw = Stopwatch()..start();
    await fn();
    sw.stop();
    times.add(sw.elapsedMicroseconds / 1000.0);
  }
  times.sort();
  final median = times[times.length ~/ 2];
  final mean = times.reduce((a, b) => a + b) / times.length;
  print(
    '  ${label.padRight(52)} median: ${median.toStringAsFixed(3).padLeft(8)} ms  (mean: ${mean.toStringAsFixed(3).padLeft(8)} ms)',
  );
  return median;
}

double _benchSync(String label, int warmup, int runs, void Function() fn) {
  for (var i = 0; i < warmup; i++) {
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
  final median = times[times.length ~/ 2];
  final mean = times.reduce((a, b) => a + b) / times.length;
  print(
    '  ${label.padRight(52)} median: ${median.toStringAsFixed(3).padLeft(8)} ms  (mean: ${mean.toStringAsFixed(3).padLeft(8)} ms)',
  );
  return median;
}

(Uint8List rgba, Uint32List argb, int w, int h) _decodeToRaw(Uint8List bytes, {int? resizeW, int? resizeH}) {
  var decoded = img.decodeImage(bytes)!;
  if (resizeW != null && resizeH != null) {
    decoded = img.copyResize(decoded, width: resizeW, height: resizeH);
  }
  final w = decoded.width, h = decoded.height;
  final rgba = Uint8List(w * h * 4);
  final argb = Uint32List(w * h);
  var idx = 0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final p = decoded.getPixel(x, y);
      final r = p.r.toInt(), g = p.g.toInt(), b = p.b.toInt(), a = p.a.toInt();
      rgba[idx * 4] = r;
      rgba[idx * 4 + 1] = g;
      rgba[idx * 4 + 2] = b;
      rgba[idx * 4 + 3] = a;
      argb[idx] = (a << 24) | (r << 16) | (g << 8) | b;
      idx++;
    }
  }
  return (rgba, argb, w, h);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Full Head-to-Head Benchmark & Perceptual Quality Audit', () async {
    final rendersDir = Directory('/Users/raoufrahiche/.gemini/antigravity/scratch/30-harbord-square-3d/renders');
    final photoFiles = rendersDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.jpg'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(photoFiles.length, greaterThanOrEqualTo(4));

    final tmpDir = await Directory.systemTemp.createTemp('fp_bench_');
    try {
      final heroJpgPath = photoFiles.firstWhere((f) => f.path.endsWith('industrial.jpg')).path;
      final heroJpgBytes = File(heroJpgPath).readAsBytesSync();

      // Generate realistic 4K Baseline JPEG, 4K Progressive JPEG, 1080p PNG, 4K PNG via ffmpeg/cjpeg
      await Process.run('/opt/homebrew/bin/ffmpeg', [
        '-y', '-i', heroJpgPath, '-vf', 'scale=3840:2160:flags=lanczos', '${tmpDir.path}/4k.ppm',
      ]);
      await Process.run('/opt/homebrew/bin/cjpeg', [
        '-quality', '88', '-outfile', '${tmpDir.path}/4k_baseline.jpg', '${tmpDir.path}/4k.ppm',
      ]);
      await Process.run('/opt/homebrew/bin/cjpeg', [
        '-quality', '88', '-progressive', '-outfile', '${tmpDir.path}/4k_progressive.jpg', '${tmpDir.path}/4k.ppm',
      ]);
      await Process.run('/opt/homebrew/bin/ffmpeg', [
        '-y', '-i', heroJpgPath, '-vf', 'scale=1920:1080:flags=lanczos', '-pix_fmt', 'rgba', '${tmpDir.path}/1080p.png',
      ]);
      await Process.run('/opt/homebrew/bin/ffmpeg', [
        '-y', '-i', '${tmpDir.path}/4k.ppm', '-pix_fmt', 'rgba', '${tmpDir.path}/4k.png',
      ]);

      final jpg4kBase = File('${tmpDir.path}/4k_baseline.jpg').readAsBytesSync();
      final jpg4kProg = File('${tmpDir.path}/4k_progressive.jpg').readAsBytesSync();
      final png1080 = File('${tmpDir.path}/1080p.png').readAsBytesSync();
      final png4k = File('${tmpDir.path}/4k.png').readAsBytesSync();

      print('\n================================================================================');
      print('FAST_PALETTE HEAD-TO-HEAD BENCHMARK (Native Backend: $isUsingNativeBackend)');
      print('4K Baseline JPEG: ${(jpg4kBase.length / 1024).toStringAsFixed(0)} KB | '
          '4K Progressive JPEG: ${(jpg4kProg.length / 1024).toStringAsFixed(0)} KB | '
          '1080p PNG: ${(png1080.length / 1024).toStringAsFixed(0)} KB | '
          '4K PNG: ${(png4k.length / 1024).toStringAsFixed(0)} KB');
      print('================================================================================');

      // -----------------------------------------------------------------------
      // BENCHMARK A: Pure Quantizer Throughput (Raw Pixels -> Palette)
      // -----------------------------------------------------------------------
      for (final (dim, k) in [(112, 16), (112, 128), (256, 16), (256, 128)]) {
        final (rgba, argb, w, h) = _decodeToRaw(heroJpgBytes, resizeW: dim, resizeH: dim);
        final byteData = ByteData.sublistView(rgba);
        final encPg = pg.EncodedImage(byteData, width: w, height: h);
        final encPgp = pgp.EncodedImage(byteData, width: w, height: h);
        final encPgm = pgm.EncodedImageMaster(byteData, width: w, height: h);
        final opts = PaletteOptions(maxColors: k);
        final optsWu = PaletteOptions(maxColors: k, wuOnly: true);

        print('\n--- BENCHMARK A: Raw Pixel Quantization (${w}x$h, K=$k) ---');
        final tNative = _benchSync('fast_palette (C99 SIMD Oklab TIE-Jancey)', 5, 30, () {
          extractPaletteFromRgba(rgba, width: w, height: h, options: opts);
        });
        _benchSync('fast_palette (C99 SIMD Wu-only)', 5, 30, () {
          extractPaletteFromRgba(rgba, width: w, height: h, options: optsWu);
        });
        final tPure = _benchSync('fast_palette (Pure Dart Web/WasmGC fallback)', 3, 15, () {
          fp_pure.quantizeRgbaBackend(rgba, w, h, opts);
        });
        final tCelebi = await _benchAsync('material_color_utilities (QuantizerCelebi)', 2, 10, () async {
          await QuantizerCelebi().quantize(argb, k);
        });
        await _benchAsync('material_color_utilities (QuantizerWu)', 2, 10, () async {
          await QuantizerWu().quantize(argb, k);
        });
        final tPg = await _benchAsync('palette_generator (Median Cut)', 2, 10, () async {
          await pg.PaletteGenerator.fromByteData(encPg, maximumColorCount: k);
        });
        final tPgp = await _benchAsync('palette_generator_plus (Celebi, sync)', 2, 10, () async {
          await pgp.PaletteGenerator.fromByteData(encPgp, maximumColorCount: k, runInIsolate: false);
        });
        final tPgm = await _benchAsync('palette_generator_master (fromByteData)', 2, 10, () async {
          await pgm.PaletteGeneratorMaster.fromByteData(encPgm, maximumColorCount: k);
        });
        print(
          '  => Speedup vs QuantizerCelebi: ${(tCelebi / tNative).toStringAsFixed(1)}x | '
          'vs palette_generator: ${(tPg / tNative).toStringAsFixed(1)}x | '
          'vs palette_generator_plus: ${(tPgp / tNative).toStringAsFixed(1)}x | '
          'vs palette_generator_master: ${(tPgm / tNative).toStringAsFixed(1)}x | '
          'PureDart vs Celebi: ${(tCelebi / tPure).toStringAsFixed(1)}x',
        );
      }

      // -----------------------------------------------------------------------
      // BENCHMARK B: Specialized Fast Paths (UI Icon Exact & Grayscale)
      // -----------------------------------------------------------------------
      print('\n--- BENCHMARK B: Specialized Fast Paths (256x256, K=16) ---');
      final iconRgba = Uint8List(256 * 256 * 4);
      final iconArgb = Uint32List(256 * 256);
      const iconPalette = [0xFF1E88E5, 0xFFFFFFFF, 0xFF0D47A1, 0xFF90CAF9, 0xFF263238];
      for (var i = 0; i < 256 * 256; i++) {
        final c = iconPalette[i % iconPalette.length];
        iconArgb[i] = c;
        iconRgba[i * 4] = (c >> 16) & 0xFF;
        iconRgba[i * 4 + 1] = (c >> 8) & 0xFF;
        iconRgba[i * 4 + 2] = c & 0xFF;
        iconRgba[i * 4 + 3] = 255;
      }
      final tIconFp = _benchSync('fast_palette (Exact-Palette Early Exit, 5 colors)', 5, 40, () {
        extractPaletteFromRgba(iconRgba, width: 256, height: 256);
      });
      final tIconCelebi = await _benchAsync('material_color_utilities (QuantizerCelebi, icon)', 2, 10, () async {
        await QuantizerCelebi().quantize(iconArgb, 16);
      });
      print('  => Exact-Palette Speedup vs Celebi: ${(tIconCelebi / tIconFp).toStringAsFixed(1)}x');

      final grayRgba = Uint8List(256 * 256 * 4);
      final grayArgb = Uint32List(256 * 256);
      for (var i = 0; i < 256 * 256; i++) {
        final v = (i * 7 + (i >> 8) * 13) & 0xFF;
        grayArgb[i] = 0xFF000000 | (v << 16) | (v << 8) | v;
        grayRgba[i * 4] = v;
        grayRgba[i * 4 + 1] = v;
        grayRgba[i * 4 + 2] = v;
        grayRgba[i * 4 + 3] = 255;
      }
      final tGrayFp = _benchSync('fast_palette (Grayscale 1D Fast Path)', 5, 40, () {
        extractPaletteFromRgba(grayRgba, width: 256, height: 256);
      });
      final tGrayCelebi = await _benchAsync('material_color_utilities (QuantizerCelebi, gray)', 2, 10, () async {
        await QuantizerCelebi().quantize(grayArgb, 16);
      });
      print('  => Grayscale Speedup vs Celebi: ${(tGrayCelebi / tGrayFp).toStringAsFixed(1)}x');

      // -----------------------------------------------------------------------
      // BENCHMARK C: End-to-End Compressed Image -> Palette (Bypassing GPU)
      // -----------------------------------------------------------------------
      Future<void> runEndToEnd(String title, Uint8List bytes, {int runs = 5}) async {
        print('\n--- BENCHMARK C: End-to-End $title ---');
        // Clear Flutter's image cache before every iteration so we measure true cold extraction!
        final tFpSync = _benchSync('fast_palette (Sync C99 compressed-domain)', 2, runs * 2, () {
          extractPaletteFromBytes(bytes, options: const PaletteOptions(maxColors: 16));
        });
        final tFpAsync = await _benchAsync('fast_palette (Async Isolate, zero UI block)', 2, runs, () async {
          await FastPalette.fromBytes(bytes, options: const PaletteOptions(maxColors: 16));
        });
        final tFlutterDef = await _benchAsync('Flutter ColorScheme.fromImageProvider (default)', 1, runs, () async {
          PaintingBinding.instance.imageCache.clear();
          await ColorScheme.fromImageProvider(provider: MemoryImage(bytes));
        });
        final tFlutterResize = await _benchAsync('Flutter ColorScheme.fromImageProvider (Resize 112)', 1, runs, () async {
          PaintingBinding.instance.imageCache.clear();
          await ColorScheme.fromImageProvider(
            provider: ResizeImage(MemoryImage(bytes), width: 112),
          );
        });
        final tPg = await _benchAsync('palette_generator (fromImageProvider, size 112)', 1, runs, () async {
          PaintingBinding.instance.imageCache.clear();
          await pg.PaletteGenerator.fromImageProvider(
            MemoryImage(bytes),
            size: const Size(112, 112),
          );
        });
        final tPgp = await _benchAsync('palette_generator_plus (fromImageProvider, 112)', 1, runs, () async {
          PaintingBinding.instance.imageCache.clear();
          await pgp.PaletteGenerator.fromImageProvider(
            MemoryImage(bytes),
            size: const Size(112, 112),
          );
        });
        final tPgm = await _benchAsync('palette_generator_master (fromImageProvider, 112)', 1, runs, () async {
          PaintingBinding.instance.imageCache.clear();
          await pgm.PaletteGeneratorMaster.fromImageProvider(
            MemoryImage(bytes),
            size: const Size(112, 112),
          );
        });
        print(
          '  => fast_palette (sync/async) vs Flutter Default: ${(tFlutterDef / tFpSync).toStringAsFixed(1)}x / ${(tFlutterDef / tFpAsync).toStringAsFixed(1)}x\n'
          '     vs Flutter ResizeImage(112): ${(tFlutterResize / tFpSync).toStringAsFixed(1)}x / ${(tFlutterResize / tFpAsync).toStringAsFixed(1)}x\n'
          '     vs palette_generator: ${(tPg / tFpSync).toStringAsFixed(1)}x / ${(tPg / tFpAsync).toStringAsFixed(1)}x\n'
          '     vs palette_generator_plus: ${(tPgp / tFpSync).toStringAsFixed(1)}x / ${(tPgp / tFpAsync).toStringAsFixed(1)}x\n'
          '     vs palette_generator_master: ${(tPgm / tFpSync).toStringAsFixed(1)}x / ${(tPgm / tFpAsync).toStringAsFixed(1)}x',
        );
      }

      await runEndToEnd('HD Photo JPEG (1344x756)', heroJpgBytes, runs: 5);
      await runEndToEnd('4K Baseline JPEG (3840x2160)', jpg4kBase, runs: 5);
      await runEndToEnd('4K Progressive JPEG (3840x2160)', jpg4kProg, runs: 5);
      await runEndToEnd('1080p RGBA8 PNG (1920x1080)', png1080, runs: 5);
      await runEndToEnd('4K RGBA8 PNG (3840x2160)', png4k, runs: 3);

      // -----------------------------------------------------------------------
      // BENCHMARK D: 20-Photo Gallery Batch (Scrolling Feed Workload)
      // -----------------------------------------------------------------------
      print('\n--- BENCHMARK D: 20-Photo Gallery Batch (20 x 1344x756 JPEGs) ---');
      final batch = List.generate(20, (i) => photoFiles[i % photoFiles.length].readAsBytesSync());
      final tBatchFpSeq = _benchSync('fast_palette (20 photos sequential C99)', 1, 5, () {
        for (final b in batch) {
          extractPaletteFromBytes(b);
        }
      });
      final tBatchFpPar = await _benchAsync('fast_palette (20 photos parallel Isolates)', 1, 5, () async {
        await Future.wait(batch.map((b) => FastPalette.fromBytes(b)));
      });
      final tBatchFlutter = await _benchAsync('Flutter ColorScheme.fromImageProvider (20, default)', 1, 3, () async {
        PaintingBinding.instance.imageCache.clear();
        for (final b in batch) {
          await ColorScheme.fromImageProvider(provider: MemoryImage(b));
        }
      });
      final tBatchFlutterR = await _benchAsync('Flutter ColorScheme.fromImageProvider (20, Resize)', 1, 3, () async {
        PaintingBinding.instance.imageCache.clear();
        for (final b in batch) {
          await ColorScheme.fromImageProvider(
            provider: ResizeImage(MemoryImage(b), width: 112),
          );
        }
      });
      print(
        '  => 20-Photo Batch Speedup: '
        'vs Flutter Default = ${(tBatchFlutter / tBatchFpPar).toStringAsFixed(1)}x (seq: ${(tBatchFlutter / tBatchFpSeq).toStringAsFixed(1)}x) | '
        'vs Flutter Resize = ${(tBatchFlutterR / tBatchFpPar).toStringAsFixed(1)}x',
      );

      // -----------------------------------------------------------------------
      // BENCHMARK E: Perceptual Quality Audit across 8 Real Photos (Zero Downside Check!)
      // -----------------------------------------------------------------------
      print('\n--- BENCHMARK E: Perceptual Quality Audit (8 Real Photos, Full-Res Ground Truth) ---');
      for (final k in [16, 128]) {
        var fpRawOk = 0.0, fpRawLab = 0.0, fpRawRgb = 0.0;
        var fpDcOk = 0.0, fpDcLab = 0.0, fpDcRgb = 0.0;
        var fpLloydOk = 0.0, fpJanceyIters = 0, fpLloydIters = 0;
        var celebiOk = 0.0, celebiLab = 0.0, celebiRgb = 0.0;
        var wuOk = 0.0, wuLab = 0.0, wuRgb = 0.0;
        var pgOk = 0.0, pgLab = 0.0, pgRgb = 0.0;
        var pgmOk = 0.0, pgmLab = 0.0, pgmRgb = 0.0;

        for (final file in photoFiles) {
          final bytes = file.readAsBytesSync();
          final (fullRgba, fullArgb, fw, fh) = _decodeToRaw(bytes);
          final (smallRgba, smallArgb, sw, sh) = _decodeToRaw(bytes, resizeW: 112, resizeH: 112);

          // 1. fast_palette on full raw pixels (Jancey)
          final rFpRaw = extractPaletteFromRgba(
            fullRgba, width: fw, height: fh, options: PaletteOptions(maxColors: k),
          );
          fpJanceyIters += rFpRaw.info.kmeansIterations;
          final qFpRaw = _measureQuality(fullArgb, rFpRaw.colors.map((c) => c.argb).toList());
          fpRawOk += qFpRaw.oklabRmse;
          fpRawLab += qFpRaw.cielabRmse;
          fpRawRgb += qFpRaw.srgbRmse;

          // 2. fast_palette on full raw pixels (Pure Lloyd A/B check)
          final rFpLloyd = extractPaletteFromRgba(
            fullRgba, width: fw, height: fh, options: PaletteOptions(maxColors: k, usePureLloyd: true),
          );
          fpLloydIters += rFpLloyd.info.kmeansIterations;
          final qFpLloyd = _measureQuality(fullArgb, rFpLloyd.colors.map((c) => c.argb).toList());
          fpLloydOk += qFpLloyd.oklabRmse;

          // 3. fast_palette compressed-domain JPEG DC-only (NO IDCT!)
          final rFpDc = extractPaletteFromBytes(bytes, options: PaletteOptions(maxColors: k));
          final qFpDc = _measureQuality(fullArgb, rFpDc.colors.map((c) => c.argb).toList());
          fpDcOk += qFpDc.oklabRmse;
          fpDcLab += qFpDc.cielabRmse;
          fpDcRgb += qFpDc.srgbRmse;

          // 4. material_color_utilities QuantizerCelebi (on 112x112, exact Flutter pipeline)
          final rCelebi = await QuantizerCelebi().quantize(smallArgb, k);
          final qCelebi = _measureQuality(fullArgb, rCelebi.colorToCount.keys.toList());
          celebiOk += qCelebi.oklabRmse;
          celebiLab += qCelebi.cielabRmse;
          celebiRgb += qCelebi.srgbRmse;

          // 5. material_color_utilities QuantizerWu (on 112x112)
          final rWu = await QuantizerWu().quantize(smallArgb, k);
          final qWu = _measureQuality(fullArgb, rWu.colorToCount.keys.toList());
          wuOk += qWu.oklabRmse;
          wuLab += qWu.cielabRmse;
          wuRgb += qWu.srgbRmse;

          // 6. palette_generator Median Cut (on 112x112)
          final encPg = pg.EncodedImage(ByteData.sublistView(smallRgba), width: sw, height: sh);
          final rPg = await pg.PaletteGenerator.fromByteData(encPg, maximumColorCount: k);
          final qPg = _measureQuality(
            fullArgb,
            rPg.paletteColors.map((c) => c.color.toARGB32()).toList(),
          );
          pgOk += qPg.oklabRmse;
          pgLab += qPg.cielabRmse;
          pgRgb += qPg.srgbRmse;

          // 7. palette_generator_master (on 112x112)
          final encPgm = pgm.EncodedImageMaster(ByteData.sublistView(smallRgba), width: sw, height: sh);
          final rPgm = await pgm.PaletteGeneratorMaster.fromByteData(encPgm, maximumColorCount: k);
          final qPgm = _measureQuality(
            fullArgb,
            rPgm.paletteColors.map((c) => c.color.toARGB32()).toList(),
          );
          pgmOk += qPgm.oklabRmse;
          pgmLab += qPgm.cielabRmse;
          pgmRgb += qPgm.srgbRmse;
        }

        final n = photoFiles.length;
        print('\n  [K = $k colors, averaged over $n real photos — LOWER RMSE is BETTER]');
        print('  Method                                     Oklab RMSE   CIELAB RMSE   sRGB RMSE');
        print('  fast_palette (Full-Res Oklab TIE-Jancey)   ${(fpRawOk / n).toStringAsFixed(5).padLeft(10)}   ${(fpRawLab / n).toStringAsFixed(3).padLeft(11)}   ${(fpRawRgb / n).toStringAsFixed(2).padLeft(9)}  (avg iters: ${(fpJanceyIters / n).toStringAsFixed(1)})');
        print('  fast_palette (JPEG DC-only, ZERO IDCT)     ${(fpDcOk / n).toStringAsFixed(5).padLeft(10)}   ${(fpDcLab / n).toStringAsFixed(3).padLeft(11)}   ${(fpDcRgb / n).toStringAsFixed(2).padLeft(9)}');
        print('  fast_palette (Full-Res Pure Lloyd A/B)     ${(fpLloydOk / n).toStringAsFixed(5).padLeft(10)}        -           -      (avg iters: ${(fpLloydIters / n).toStringAsFixed(1)})');
        print('  material_color_utilities (Celebi 112x112)  ${(celebiOk / n).toStringAsFixed(5).padLeft(10)}   ${(celebiLab / n).toStringAsFixed(3).padLeft(11)}   ${(celebiRgb / n).toStringAsFixed(2).padLeft(9)}');
        print('  material_color_utilities (Wu 112x112)      ${(wuOk / n).toStringAsFixed(5).padLeft(10)}   ${(wuLab / n).toStringAsFixed(3).padLeft(11)}   ${(wuRgb / n).toStringAsFixed(2).padLeft(9)}');
        print('  palette_generator (Median Cut 112x112)     ${(pgOk / n).toStringAsFixed(5).padLeft(10)}   ${(pgLab / n).toStringAsFixed(3).padLeft(11)}   ${(pgRgb / n).toStringAsFixed(2).padLeft(9)}');
        print('  palette_generator_master (112x112)         ${(pgmOk / n).toStringAsFixed(5).padLeft(10)}   ${(pgmLab / n).toStringAsFixed(3).padLeft(11)}   ${(pgmRgb / n).toStringAsFixed(2).padLeft(9)}');
      }
      print('\n================================================================================');
    } finally {
      if (tmpDir.existsSync()) await tmpDir.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}

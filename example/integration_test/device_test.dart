// ignore_for_file: avoid_print

import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fast_palette/fast_palette.dart';
import 'package:fast_palette/src/backend_pure.dart' as fp_pure;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_color_utilities/quantize/quantizer_celebi.dart';
import 'package:palette_generator/palette_generator.dart' as pg;
import 'package:palette_generator_plus/palette_generator_plus.dart' as pgp;

Uint8List _makeSyntheticRgba(int w, int h) {
  final out = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final off = (y * w + x) * 4;
      if (x < w ~/ 2 && y < h ~/ 2) {
        out[off] = (200 + (x * 55) ~/ w).clamp(0, 255);
        out[off + 1] = (40 + (y * 60) ~/ h).clamp(0, 255);
        out[off + 2] = 50;
      } else if (x >= w ~/ 2 && y < h ~/ 2) {
        out[off] = 30;
        out[off + 1] = (140 + (x * 80) ~/ w).clamp(0, 255);
        out[off + 2] = (180 + (y * 70) ~/ h).clamp(0, 255);
      } else if (x < w ~/ 2 && y >= h ~/ 2) {
        out[off] = (230 - (y * 30) ~/ h).clamp(0, 255);
        out[off + 1] = (185 + (x * 40) ~/ w).clamp(0, 255);
        out[off + 2] = 35;
      } else {
        out[off] = (90 + (x * 50) ~/ w).clamp(0, 255);
        out[off + 1] = 45;
        out[off + 2] = (160 + (y * 60) ~/ h).clamp(0, 255);
      }
      out[off + 3] = 255;
    }
  }
  return out;
}

double _rgbDist(int a, int b) {
  final dr = ((a >> 16) & 0xFF) - ((b >> 16) & 0xFF);
  final dg = ((a >> 8) & 0xFF) - ((b >> 8) & 0xFF);
  final db = (a & 0xFF) - (b & 0xFF);
  return math.sqrt(dr * dr + dg * dg + db * db);
}

double _paletteDist(PaletteResult a, PaletteResult b) {
  var sum = 0.0;
  var w = 0.0;
  for (final ca in a.colors) {
    final best = b.colors.map((cb) => _rgbDist(ca.argb, cb.argb)).reduce(math.min);
    sum += best * ca.percentage;
    w += ca.percentage;
  }
  return w > 0 ? sum / w : 0.0;
}

Future<Uint8List> _loadAssetBytes(String key) async {
  final bd = await rootBundle.load(key);
  return bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
}

Future<Uint8List> _loadRealPhotoRgba256(String assetKey) async {
  final bytes = await _loadAssetBytes(assetKey);
  final codec = await ui.instantiateImageCodec(bytes, targetWidth: 256, targetHeight: 256);
  final frame = await codec.getNextFrame();
  final bd = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
  frame.image.dispose();
  codec.dispose();
  return bd!.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
}

Future<double> _benchAsync(String label, int warmup, int runs, Future<void> Function() fn) async {
  for (var i = 0; i < warmup; i++) {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await fn();
  }
  final times = <double>[];
  for (var i = 0; i < runs; i++) {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    final sw = Stopwatch()..start();
    await fn();
    sw.stop();
    times.add(sw.elapsedMicroseconds / 1000.0);
  }
  times.sort();
  final median = times.length.isOdd
      ? times[times.length ~/ 2]
      : 0.5 * (times[times.length ~/ 2 - 1] + times[times.length ~/ 2]);
  final p95 = times[(times.length * 0.95).ceil() - 1];
  print('  ${label.padRight(48)} med=${median.toStringAsFixed(3).padLeft(7)} ms  p95=${p95.toStringAsFixed(3).padLeft(7)} ms');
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
  final median = times.length.isOdd
      ? times[times.length ~/ 2]
      : 0.5 * (times[times.length ~/ 2 - 1] + times[times.length ~/ 2]);
  final p95 = times[(times.length * 0.95).ceil() - 1];
  print('  ${label.padRight(48)} med=${median.toStringAsFixed(3).padLeft(7)} ms  p95=${p95.toStringAsFixed(3).padLeft(7)} ms');
  return median;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('On-Device Mobile Integration Tests (${Platform.operatingSystem})', () {
    testWidgets('native C99 FFI CodeAsset loads and runs correctly on device', (tester) async {
      expect(isUsingNativeBackend, isTrue);

      const w = 128, h = 128;
      final rgba = _makeSyntheticRgba(w, h);
      final nativeRes = extractPaletteFromRgba(rgba, width: w, height: h);
      final pureRes = fp_pure.quantizeRgbaBackend(rgba, w, h, const PaletteOptions());

      expect(nativeRes.info.usedNativeBackend, isTrue);
      expect(nativeRes.colors.length, greaterThanOrEqualTo(8));
      expect(_paletteDist(nativeRes, pureRes), lessThan(2.0));
    });

    testWidgets('exact palette, grayscale, transparent, and AlignedPixelBuffer work on device', (tester) async {
      // Exact palette
      final argb = Uint32List.fromList(List.generate(4096, (i) => i.isEven ? 0xFFE63946 : 0xFF1D3557));
      final exact = extractPaletteFromArgb(argb);
      expect(exact.info.isExact, isTrue);
      expect(exact.colors.length, 2);
      expect(exact.colors.map((c) => c.argb).toSet(), {0xFFE63946, 0xFF1D3557});

      // Grayscale
      final gray = Uint8List(64 * 64 * 4);
      for (var i = 0; i < 64 * 64; i++) {
        final v = i & 0xFF;
        gray[i * 4] = v;
        gray[i * 4 + 1] = v;
        gray[i * 4 + 2] = v;
        gray[i * 4 + 3] = 255;
      }
      final grayRes = extractPaletteFromRgba(gray, width: 64, height: 64, options: const PaletteOptions(maxColors: 8));
      expect(grayRes.info.isGrayscale, isTrue);
      expect(grayRes.colors.length, 8);

      // 64-byte aligned native buffer + NativeFinalizer
      final aligned = AlignedPixelBuffer(64 * 64 * 4);
      try {
        aligned.bytes.setAll(0, _makeSyntheticRgba(64, 64));
        final alignedRes = extractPaletteFromRgba(aligned.bytes, width: 64, height: 64);
        expect(alignedRes.colors.length, greaterThanOrEqualTo(4));
      } finally {
        aligned.dispose();
        expect(aligned.isDisposed, isTrue);
      }
    });

    testWidgets('all compressed asset formats (HD/4K Baseline & Progressive JPEG, RGBA/Indexed PNG, tiny IDCT) & ImageProvider', (tester) async {
      final hd = await FastPalette.fromAsset('assets/hd_baseline.jpg');
      final k4Base = await FastPalette.fromAsset('assets/photo_4k_baseline.jpg');
      final k4Prog = await FastPalette.fromAsset('assets/photo_4k_progressive.jpg');
      final pngRgba = await FastPalette.fromAsset('assets/sample_rgba.png');
      final pngIdx = await FastPalette.fromAsset('assets/sample_indexed.png');
      final tiny = await FastPalette.fromAsset('assets/tiny_96x64.jpg');
      final viaProvider = await FastPalette.fromImageProvider(const AssetImage('assets/hd_baseline.jpg'));

      expect(hd.info.format, anyOf(PaletteDecodeFormat.jpegSyncDc, PaletteDecodeFormat.jpegDcOnly));
      expect(k4Base.info.format, anyOf(PaletteDecodeFormat.jpegSyncDc, PaletteDecodeFormat.jpegDcOnly));
      expect(k4Base.info.width, 3840);
      expect(k4Base.info.height, 2160);
      expect(k4Prog.info.format, PaletteDecodeFormat.jpegDcOnly);
      expect(pngRgba.info.format, PaletteDecodeFormat.pngStreaming);
      expect(pngIdx.info.format, PaletteDecodeFormat.pngIndexed);
      expect(tiny.info.format, PaletteDecodeFormat.jpegFullIdct);
      expect(viaProvider.colors, equals(hd.colors));

      // The default progressive scan omits one DC bit. With all refinements
      // these two encodings of the same photograph must agree exactly.
      final refined = await FastPalette.fromAsset(
        'assets/photo_4k_progressive.jpg',
        options: const PaletteOptions(refineProgressiveDc: true),
      );
      expect(refined.colors, k4Base.colors);
      expect(_paletteDist(k4Base, k4Prog), lessThan(6.0));
      expect(_paletteDist(hd, pngRgba), lessThan(8.0));

      // Flutter ColorScheme + WCAG contrast
      final scheme = hd.toColorScheme(brightness: Brightness.dark);
      expect(scheme.brightness, Brightness.dark);
      for (final c in hd.colors) {
        expect(contrastRatio(c.argb, c.bodyTextArgb), greaterThanOrEqualTo(4.5));
      }
    });

    testWidgets('concurrent 8-isolate extraction is thread-safe on mobile runtime', (tester) async {
      final bytes = await _loadAssetBytes('assets/hd_baseline.jpg');
      final results = await Future.wait(
        List.generate(8, (_) => FastPalette.fromBytes(bytes)),
      );
      for (final r in results) {
        expect(r.colors, equals(results.first.colors));
      }
    });

    testWidgets('on-device head-to-head benchmark vs Flutter ColorScheme, Celebi, palette_generator & plus', (tester) async {
      final hdBytes = await _loadAssetBytes('assets/hd_baseline.jpg');
      final k4BaseBytes = await _loadAssetBytes('assets/photo_4k_baseline.jpg');
      final k4ProgBytes = await _loadAssetBytes('assets/photo_4k_progressive.jpg');
      final pngBytes = await _loadAssetBytes('assets/sample_rgba.png');

      print('\n======================================================================');
      print('ON-DEVICE BENCHMARK: ${Platform.operatingSystem} (${Platform.operatingSystemVersion})');
      print('======================================================================');

      // 1. Raw quantizer on REAL DECODED PHOTO (assets/hd_baseline.jpg @ 256x256, K=16 & K=128)
      //    Wrap ui.instantiateImageCodec/toByteData in tester.runAsync so it never blocks in FakeAsync.
      //    Identical warmup (5) + timed runs (20-30) across all methods for apples-to-apples fairness.
      final rawRgba = (await tester.runAsync(() => _loadRealPhotoRgba256('assets/hd_baseline.jpg')))!;
      final rawArgb = Uint32List(256 * 256);
      for (var i = 0; i < 256 * 256; i++) {
        rawArgb[i] = 0xFF000000 | (rawRgba[i * 4] << 16) | (rawRgba[i * 4 + 1] << 8) | rawRgba[i * 4 + 2];
      }
      // Verify oklabPca (default) vs wuJancey (fallback) accuracy on real photo
      final pcaCheck = extractPaletteFromRgba(
        rawRgba, width: 256, height: 256,
        options: const PaletteOptions(maxColors: 16, mode: PaletteMode.oklabPca),
      );
      final wuCheck = extractPaletteFromRgba(
        rawRgba, width: 256, height: 256,
        options: const PaletteOptions(maxColors: 16, mode: PaletteMode.wuJancey),
      );
      expect(pcaCheck.colors.length, greaterThanOrEqualTo(12));
      expect(_paletteDist(wuCheck, pcaCheck), lessThan(12.0));

      print('\n--- Raw Quantizer: REAL Photo hd_baseline.jpg (256x256, K=16) ---');
      final tPca16 = _benchSync('fast_palette C99 SIMD (oklabPca default)', 5, 30, () {
        extractPaletteFromRgba(
          rawRgba, width: 256, height: 256,
          options: const PaletteOptions(maxColors: 16, mode: PaletteMode.oklabPca),
        );
      });
      final tWu16 = _benchSync('fast_palette C99 SIMD (wuJancey fallback)', 5, 30, () {
        extractPaletteFromRgba(
          rawRgba, width: 256, height: 256,
          options: const PaletteOptions(maxColors: 16, mode: PaletteMode.wuJancey),
        );
      });
      final tCel16 = await _benchAsync('material_color_utilities QuantizerCelebi', 5, 20, () async {
        await QuantizerCelebi().quantize(rawArgb, 16);
      });
      print(
        '  => wuJancey vs Celebi: ${(tCel16 / tWu16).toStringAsFixed(1)}x | '
        'oklabPca vs wuJancey: ${(tWu16 / tPca16).toStringAsFixed(1)}x | '
        'oklabPca vs Celebi: ${(tCel16 / tPca16).toStringAsFixed(1)}x',
      );

      print('\n--- Raw Quantizer: REAL Photo hd_baseline.jpg (256x256, K=128) ---');
      final tPca128 = _benchSync('fast_palette C99 SIMD (oklabPca default)', 5, 30, () {
        extractPaletteFromRgba(
          rawRgba, width: 256, height: 256,
          options: const PaletteOptions(maxColors: 128, mode: PaletteMode.oklabPca),
        );
      });
      final tWu128 = _benchSync('fast_palette C99 SIMD (wuJancey fallback)', 5, 30, () {
        extractPaletteFromRgba(
          rawRgba, width: 256, height: 256,
          options: const PaletteOptions(maxColors: 128, mode: PaletteMode.wuJancey),
        );
      });
      final tCel128 = await _benchAsync('material_color_utilities QuantizerCelebi', 5, 20, () async {
        await QuantizerCelebi().quantize(rawArgb, 128);
      });
      print(
        '  => wuJancey vs Celebi: ${(tCel128 / tWu128).toStringAsFixed(1)}x | '
        'oklabPca vs wuJancey: ${(tWu128 / tPca128).toStringAsFixed(1)}x | '
        'oklabPca vs Celebi: ${(tCel128 / tPca128).toStringAsFixed(1)}x',
      );

      // 2. End-to-End Compressed Images (2 warmup, 10 runs, cold imageCache every run)
      Future<void> benchImage(String name, Uint8List bytes) async {
        print('\n--- End-to-End $name ---');
        final tFp = await _benchAsync('fast_palette (oklabPca default, Isolate)', 2, 10, () async {
          await FastPalette.fromBytes(bytes, options: const PaletteOptions(mode: PaletteMode.oklabPca));
        });
        final tWu = await _benchAsync('fast_palette (wuJancey fallback, Isolate)', 2, 10, () async {
          await FastPalette.fromBytes(bytes, options: const PaletteOptions(mode: PaletteMode.wuJancey));
        });
        final tTheme = await _benchAsync('fast_palette (default + ColorScheme)', 2, 10, () async {
          (await FastPalette.fromImageProvider(MemoryImage(bytes))).toColorScheme();
        });
        final tFlDef = await _benchAsync('Flutter ColorScheme.fromImageProvider (default)', 2, 10, () async {
          await ColorScheme.fromImageProvider(provider: MemoryImage(bytes));
        });
        final tFlRes = await _benchAsync('Flutter ColorScheme.fromImageProvider (Res 112)', 2, 10, () async {
          await ColorScheme.fromImageProvider(provider: ResizeImage(MemoryImage(bytes), width: 112));
        });
        final tPg = await _benchAsync('palette_generator (fromImageProvider, 112)', 1, 5, () async {
          await pg.PaletteGenerator.fromImageProvider(MemoryImage(bytes), size: const Size(112, 112));
        });
        final tPgp = await _benchAsync('palette_generator_plus (fromImageProvider, 112)', 1, 5, () async {
          await pgp.PaletteGenerator.fromImageProvider(MemoryImage(bytes), size: const Size(112, 112));
        });
        print(
          '  => wuJancey/oklabPca: ${(tWu / tFp).toStringAsFixed(2)}x | '
          'themes vs Flutter Def: ${(tFlDef / tTheme).toStringAsFixed(1)}x | '
          'vs Resize112: ${(tFlRes / tTheme).toStringAsFixed(1)}x | '
          'vs palette_gen: ${(tPg / tFp).toStringAsFixed(1)}x | '
          'vs plus: ${(tPgp / tFp).toStringAsFixed(1)}x',
        );
      }

      await benchImage('HD JPEG (1344x756)', hdBytes);
      await benchImage('4K Baseline JPEG (3840x2160)', k4BaseBytes);
      await benchImage('4K Progressive JPEG (3840x2160)', k4ProgBytes);
      await benchImage('RGBA PNG (640x360)', pngBytes);
      print('======================================================================\n');
    });
  });
}

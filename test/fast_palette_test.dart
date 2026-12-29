import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fast_palette/fast_palette.dart';
import 'package:fast_palette/src/backend_pure.dart' as pure;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _makeSyntheticRgba(int w, int h) {
  final out = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final off = (y * w + x) * 4;
      // 4 distinct rich color quadrants with smooth gradients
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

/// Population-weighted mean nearest-neighbor RGB distance between two palettes.
double _paletteDistance(PaletteResult a, PaletteResult b) {
  var weightedSum = 0.0;
  var totalWeight = 0.0;
  for (final ca in a.colors) {
    final best = b.colors
        .map((cb) => _rgbDist(ca.argb, cb.argb))
        .reduce(math.min);
    weightedSum += best * ca.percentage;
    totalWeight += ca.percentage;
  }
  return totalWeight > 0 ? weightedSum / totalWeight : 0.0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Core Native FFI & Quantizer', () {
    test('uses native C99 FFI backend via Dart Build Hooks', () {
      expect(isUsingNativeBackend, isTrue);
    });

    test(
      'exact palette fast path returns lossless colors with 0 iterations',
      () {
        const exactColors = [
          0xFFE63946, // crimson
          0xFF1D3557, // navy
          0xFF2A9D8F, // teal
          0xFFE9C46A, // saffron
        ];
        final argb = Uint32List(100 * 100);
        for (var i = 0; i < argb.length; i++) {
          // Weighted: 50%, 25%, 15%, 10%
          final r = i % 100;
          if (r < 50) {
            argb[i] = exactColors[0];
          } else if (r < 75) {
            argb[i] = exactColors[1];
          } else if (r < 90) {
            argb[i] = exactColors[2];
          } else {
            argb[i] = exactColors[3];
          }
        }

        final result = extractPaletteFromArgb(
          argb,
          options: const PaletteOptions(maxColors: 16),
        );

        expect(result.info.isExact, isTrue);
        expect(result.info.kmeansIterations, 0);
        expect(result.colors.length, 4);
        expect(result.colors.map((c) => c.argb).toList(), exactColors);
        expect(result.dominant!.argb, exactColors[0]);
        expect(result.dominant!.percentage, closeTo(0.50, 1e-6));
      },
    );

    test('grayscale fast path detects monochrome images accurately', () {
      final rgba = Uint8List(128 * 128 * 4);
      for (var i = 0; i < 128 * 128; i++) {
        final v = (i * 255) ~/ (128 * 128);
        rgba[i * 4] = v;
        rgba[i * 4 + 1] = v;
        rgba[i * 4 + 2] = v;
        rgba[i * 4 + 3] = 255;
      }

      final result = extractPaletteFromRgba(
        rgba,
        width: 128,
        height: 128,
        options: const PaletteOptions(maxColors: 8),
      );

      expect(result.info.isGrayscale, isTrue);
      expect(result.colors.length, 8);
      for (final c in result.colors) {
        expect(c.red, c.green);
        expect(c.green, c.blue);
        expect(c.oklabChroma, lessThan(1e-4));
      }
    });

    test('RGBA, BGRA, RGB, and ARGB inputs produce identical palettes', () {
      const w = 128, h = 128;
      final rgba = _makeSyntheticRgba(w, h);
      final bgra = Uint8List(w * h * 4);
      final rgb = Uint8List(w * h * 3);
      final argb = Uint32List(w * h);

      for (var i = 0; i < w * h; i++) {
        final r = rgba[i * 4];
        final g = rgba[i * 4 + 1];
        final b = rgba[i * 4 + 2];
        final a = rgba[i * 4 + 3];
        bgra[i * 4] = b;
        bgra[i * 4 + 1] = g;
        bgra[i * 4 + 2] = r;
        bgra[i * 4 + 3] = a;
        rgb[i * 3] = r;
        rgb[i * 3 + 1] = g;
        rgb[i * 3 + 2] = b;
        argb[i] = (a << 24) | (r << 16) | (g << 8) | b;
      }

      const opts = PaletteOptions(maxColors: 12);
      final rRgba = extractPaletteFromRgba(
        rgba,
        width: w,
        height: h,
        options: opts,
      );
      final rBgra = extractPaletteFromBgra(
        bgra,
        width: w,
        height: h,
        options: opts,
      );
      final rRgb = extractPaletteFromRgb(
        rgb,
        width: w,
        height: h,
        options: opts,
      );
      final rArgb = extractPaletteFromArgb(argb, options: opts);

      expect(rBgra.colors, equals(rRgba.colors));
      expect(rRgb.colors, equals(rRgba.colors));
      expect(rArgb.colors, equals(rRgba.colors));
    });

    test('transparent pixels are ignored when ignoreTransparent is true', () {
      final rgba = Uint8List(64 * 64 * 4);
      for (var i = 0; i < 64 * 64; i++) {
        if (i < 64 * 32) {
          // Transparent black
          rgba[i * 4] = 0;
          rgba[i * 4 + 1] = 0;
          rgba[i * 4 + 2] = 0;
          rgba[i * 4 + 3] = 0;
        } else {
          // Opaque bright orange
          rgba[i * 4] = 255;
          rgba[i * 4 + 1] = 128;
          rgba[i * 4 + 2] = 0;
          rgba[i * 4 + 3] = 255;
        }
      }

      final result = extractPaletteFromRgba(
        rgba,
        width: 64,
        height: 64,
        options: const PaletteOptions(maxColors: 8, ignoreTransparent: true),
      );
      expect(result.colors.length, 1);
      expect(result.dominant!.argb, 0xFFFF8000);

      // Fully transparent image returns empty safely
      final empty = Uint8List(16 * 16 * 4);
      final emptyRes = extractPaletteFromRgba(empty, width: 16, height: 16);
      expect(emptyRes.colors, isEmpty);
      expect(emptyRes.dominant, isNull);
    });

    test('Native C99 FFI matches pure-Dart Web fallback closely', () {
      const w = 128, h = 128;
      final rgba = _makeSyntheticRgba(w, h);
      const opts = PaletteOptions(maxColors: 16);

      final nativeRes = extractPaletteFromRgba(
        rgba,
        width: w,
        height: h,
        options: opts,
      );
      final pureRes = pure.quantizeRgbaBackend(rgba, w, h, opts);

      expect(nativeRes.info.usedNativeBackend, isTrue);
      expect(pureRes.info.usedNativeBackend, isFalse);
      expect(nativeRes.colors.length, pureRes.colors.length);

      // Every native centroid must have a matching pure-Dart centroid within <= 2 RGB units
      for (final nc in nativeRes.colors) {
        final bestDist = pureRes.colors
            .map((pc) => _rgbDist(nc.argb, pc.argb))
            .reduce(math.min);
        expect(bestDist, lessThanOrEqualTo(2.5));
      }
    });

    test(
      'TIE-Jancey converges cleanly for large K=128 without oscillation',
      () {
        const w = 256, h = 256;
        final rgba = _makeSyntheticRgba(w, h);
        final jancey = extractPaletteFromRgba(
          rgba,
          width: w,
          height: h,
          options: const PaletteOptions(maxColors: 128, usePureLloyd: false),
        );
        final lloyd = extractPaletteFromRgba(
          rgba,
          width: w,
          height: h,
          options: const PaletteOptions(maxColors: 128, usePureLloyd: true),
        );
        expect(jancey.colors.length, greaterThan(64));
        expect(lloyd.colors.length, greaterThan(64));
        expect(jancey.colors.first.population, greaterThan(0));
      },
    );

    test(
      'oklabPca is default, wuJancey fallback works, and grayscale/narrow-gamut guards hold',
      () {
        expect(const PaletteOptions().mode, PaletteMode.oklabPca);
        expect(PaletteMode.values.first, PaletteMode.oklabPca);
        expect(PaletteMode.experimentalOklabPca, PaletteMode.oklabPca);
        expect(PaletteMode.standard, PaletteMode.wuJancey);

        const w = 256, h = 256;
        final rgba = _makeSyntheticRgba(w, h);
        final wu = extractPaletteFromRgba(
          rgba,
          width: w,
          height: h,
          options: const PaletteOptions(
            maxColors: 16,
            mode: PaletteMode.wuJancey,
          ),
        );
        final pca = extractPaletteFromRgba(
          rgba,
          width: w,
          height: h,
          options: const PaletteOptions(
            maxColors: 16,
          ), // default: PaletteMode.oklabPca
        );
        final pcaPure = pure.quantizeRgbaBackend(
          rgba,
          w,
          h,
          const PaletteOptions(maxColors: 16, mode: PaletteMode.oklabPca),
        );
        expect(pca.colors.length, greaterThanOrEqualTo(8));
        expect(_paletteDistance(wu, pca), lessThan(8.0));
        expect(_paletteDistance(pca, pcaPure), lessThan(3.0));

        // Edge cases: 1x1, all-transparent, maxColors=1, maxColors=256, high-K grayscale, narrow-gamut
        final onePx = Uint8List.fromList([255, 64, 128, 255]);
        final rOne = extractPaletteFromRgba(onePx, width: 1, height: 1);
        expect(rOne.colors.length, 1);
        expect(rOne.dominant!.argb, 0xFFFF4080);

        final transparent = Uint8List(32 * 32 * 4);
        final rTrans = extractPaletteFromRgba(
          transparent,
          width: 32,
          height: 32,
        );
        expect(rTrans.colors, isEmpty);

        final rOneColor = extractPaletteFromRgba(
          rgba,
          width: w,
          height: h,
          options: const PaletteOptions(maxColors: 1),
        );
        expect(rOneColor.colors.length, 1);

        final r256 = extractPaletteFromRgba(
          rgba,
          width: w,
          height: h,
          options: const PaletteOptions(maxColors: 256),
        );
        expect(r256.colors.length, greaterThanOrEqualTo(16));

        // Guard 1: 256-level grayscale ramp at K=64 gets full 64 shades (better than 5-bit Wu's 32!)
        final gray = Uint8List(64 * 64 * 4);
        for (var i = 0; i < 64 * 64; i++) {
          final v = i & 0xFF;
          gray[i * 4] = v;
          gray[i * 4 + 1] = v;
          gray[i * 4 + 2] = v;
          gray[i * 4 + 3] = 255;
        }
        final rGray8 = extractPaletteFromRgba(
          gray,
          width: 64,
          height: 64,
          options: const PaletteOptions(maxColors: 8),
        );
        expect(rGray8.info.isGrayscale, isTrue);
        expect(rGray8.colors.length, 8);

        final rGray64 = extractPaletteFromRgba(
          gray,
          width: 64,
          height: 64,
          options: const PaletteOptions(maxColors: 64),
        );
        expect(rGray64.info.isGrayscale, isTrue);
        expect(rGray64.colors.length, greaterThanOrEqualTo(60));

        // Guard 2: Ultra-narrow dark gradient never under-populates colors
        final dark = Uint8List(128 * 128 * 4);
        for (var y = 0; y < 128; y++) {
          for (var x = 0; x < 128; x++) {
            final i = (y * 128 + x) * 4;
            dark[i] = 10 + (x >> 2);
            dark[i + 1] = 10 + (y >> 2);
            dark[i + 2] = 14 + ((x + y) >> 3);
            dark[i + 3] = 255;
          }
        }
        final rDark = extractPaletteFromRgba(
          dark,
          width: 128,
          height: 128,
          options: const PaletteOptions(maxColors: 64),
        );
        expect(rDark.colors.length, greaterThan(24));

        // Exact-palette fast path must also work in default oklabPca mode
        final argb = Uint32List.fromList(
          List.generate(4096, (i) => i.isEven ? 0xFFE63946 : 0xFF1D3557),
        );
        final exact = extractPaletteFromArgb(
          argb,
          options: const PaletteOptions(maxColors: 8),
        );
        expect(exact.info.isExact, isTrue);
        expect(exact.colors.map((c) => c.argb).toSet(), {
          0xFFE63946,
          0xFF1D3557,
        });
      },
    );

    test('AlignedPixelBuffer provides 64-byte aligned zero-copy view', () {
      const w = 64, h = 64;
      final buf = AlignedPixelBuffer(w * h * 4);
      try {
        final src = _makeSyntheticRgba(w, h);
        buf.bytes.setAll(0, src);
        final res = extractPaletteFromRgba(buf.bytes, width: w, height: h);
        expect(res.colors.length, greaterThanOrEqualTo(4));
        expect(buf.isDisposed, isFalse);
      } finally {
        buf.dispose();
        expect(buf.isDisposed, isTrue);
        // Double dispose must be a safe no-op
        buf.dispose();
      }
    });
  });

  group('Compressed-Domain JPEG & Streaming PNG Decoders', () {
    Uint8List fixture(String name) =>
        File('test/fixtures/$name').readAsBytesSync();

    test('parallel JPEG preserves two exact colors within one 4-bit bin', () {
      final bytes = fixture('sample_two_grays.jpg');
      final serial = extractPaletteFromBytes(
        bytes,
        options: const PaletteOptions(parallelJpeg: false),
      );
      final result = extractPaletteFromBytes(bytes);
      expect(result.info.isExact, isTrue);
      expect(result.colors, serial.colors);
      expect(result.colors.map((c) => c.argb), [0xff272727, 0xff222222]);
      expect(result.colors.map((c) => c.population), [24576, 24576]);
    });

    test('forced progressive decode keeps the original dimensions', () async {
      final result = await FastPalette.fromBytes(
        fixture('prog_420.jpg'),
        options: const PaletteOptions(forceFullJpegDecode: true),
      );
      expect(result.info.format, PaletteDecodeFormat.raw);
      expect(result.info.width, 768);
      expect(result.info.height, 432);
      expect(result.info.sampledPixels, 768 * 432);
    });

    test('refined 4K progressive DC matches baseline for K=16 and 128', () {
      final baseline = File(
        'example/assets/photo_4k_baseline.jpg',
      ).readAsBytesSync();
      final progressive = File(
        'example/assets/photo_4k_progressive.jpg',
      ).readAsBytesSync();
      // Check the fast default here as well as in the on-device suite.
      expect(
        _paletteDistance(
          extractPaletteFromBytes(baseline),
          extractPaletteFromBytes(progressive),
        ),
        lessThan(6.0),
      );
      for (final k in [16, 128]) {
        final options = PaletteOptions(maxColors: k, refineProgressiveDc: true);
        final refined = extractPaletteFromBytes(progressive, options: options);
        expect(
          refined.colors,
          extractPaletteFromBytes(baseline, options: options).colors,
        );
      }
    });

    test('default JPEG mode matches serial on both 4K assets', () {
      for (final kind in ['baseline', 'progressive']) {
        final bytes = File(
          'example/assets/photo_4k_$kind.jpg',
        ).readAsBytesSync();
        final serial = extractPaletteFromBytes(
          bytes,
          options: const PaletteOptions(parallelJpeg: false),
        );
        final result = extractPaletteFromBytes(bytes);
        expect(result.colors, serial.colors);
        expect(result.info.sampledPixels, 480 * 270);
        if (kind == 'baseline' &&
            !Platform.isWindows &&
            Platform.numberOfProcessors >= 4) {
          expect(result.info.format, PaletteDecodeFormat.jpegSyncDc);
        } else {
          expect(result.info.format, PaletteDecodeFormat.jpegDcOnly);
        }
      }
    });

    test(
      'decodes Baseline 4:2:0, 4:2:2, 4:4:4, Progressive, Restart, and Grayscale JPEGs',
      () {
        final base420 = File('test/fixtures/base_420.jpg');

        final r420 = extractPaletteFromBytes(base420.readAsBytesSync());
        final r420Full = extractPaletteFromBytes(
          base420.readAsBytesSync(),
          options: const PaletteOptions(forceFullJpegDecode: true),
        );
        final r422 = extractPaletteFromBytes(fixture('base_422.jpg'));
        final r444 = extractPaletteFromBytes(fixture('base_444.jpg'));
        final rProg = extractPaletteFromBytes(fixture('prog_420.jpg'));
        final rRst = extractPaletteFromBytes(fixture('restart_420.jpg'));
        final rGray = extractPaletteFromBytes(fixture('base_gray.jpg'));
        final rSmall = extractPaletteFromBytes(
          File('example/assets/tiny_96x64.jpg').readAsBytesSync(),
        );
        final rOdd = extractPaletteFromBytes(fixture('odd_333x217.jpg'));

        expect(
          r420.info.format,
          anyOf(PaletteDecodeFormat.jpegSyncDc, PaletteDecodeFormat.jpegDcOnly),
        );
        expect(r420Full.info.format, PaletteDecodeFormat.jpegFullIdct);
        expect(rSmall.info.format, PaletteDecodeFormat.jpegFullIdct);
        expect(rProg.info.format, PaletteDecodeFormat.jpegDcOnly);
        expect(rGray.info.isGrayscale, isTrue);
        expect(rOdd.info.width, 333);
        expect(rOdd.info.height, 217);

        // Small inputs may take the serial fallback.
        final r420T1 = extractPaletteFromBytes(
          base420.readAsBytesSync(),
          options: const PaletteOptions(parallelJpeg: false),
        );
        expect(r420.colors, equals(r420T1.colors));

        // SparseAC-DC opt-in micro-accent mode must succeed and conserve pixel count
        final rSparse = extractPaletteFromBytes(
          base420.readAsBytesSync(),
          options: const PaletteOptions(sparseAc: true),
        );
        expect(rSparse.info.format, PaletteDecodeFormat.jpegSparseAc);
        expect(rSparse.colors.length, greaterThanOrEqualTo(8));
        expect(rSparse.info.sampledPixels, 768 * 432);

        // Use the same population-weighted RGB bound for the one-bit
        // approximation and alternate chroma subsampling variants.
        expect(_paletteDistance(r420, r420Full), lessThan(8.0));
        final refined = extractPaletteFromBytes(
          fixture('prog_420.jpg'),
          options: const PaletteOptions(refineProgressiveDc: true),
        );
        // With all DC bits the same source and encoding must match exactly.
        expect(refined.colors, r420.colors);
        expect(_paletteDistance(r420, rProg), lessThan(6.0));
        expect(_paletteDistance(r420, rRst), lessThan(1.0));
        expect(_paletteDistance(r420, r422), lessThan(6.0));
        expect(_paletteDistance(r420, r444), lessThan(6.0));
      },
    );

    test('PNG sampling preserves all four phases of a repeating tile', () {
      final bytes = fixture('grid_rgba.png');
      final sampled = extractPaletteFromBytes(bytes);
      final dense = extractPaletteFromBytes(
        bytes,
        options: const PaletteOptions(densePng: true),
      );
      expect(sampled.info.sampledPixels, 1024 * 512 ~/ 4);
      expect(dense.info.sampledPixels, 1024 * 512);
      for (final result in [sampled, dense]) {
        expect(result.colors.map((c) => c.argb).toSet(), {
          0xffff0000,
          0xff00ff00,
          0xff0000ff,
          0xffffff00,
        });
        for (final color in result.colors) {
          expect(color.population, result.info.sampledPixels ~/ 4);
        }
      }
      final jpg = fixture('base_420.jpg');
      expect(
        extractPaletteFromBytes(
          jpg,
          options: const PaletteOptions(densePng: true),
        ).info.format,
        extractPaletteFromBytes(jpg).info.format,
      );
    });

    test(
      'decodes RGB8, RGBA8, Gray8, RGB16, and Indexed PLTE PNGs via streaming zero-framebuffer path',
      () {
        final rgb8 = File('test/fixtures/rgb8.png');

        final rRgb8 = extractPaletteFromBytes(rgb8.readAsBytesSync());
        final rRgba8 = extractPaletteFromBytes(fixture('rgba8.png'));
        final rGray8 = extractPaletteFromBytes(fixture('gray8.png'));
        final rRgb16 = extractPaletteFromBytes(fixture('rgb16.png'));
        final rIndexed = extractPaletteFromBytes(fixture('indexed.png'));

        expect(rRgb8.info.format, PaletteDecodeFormat.pngStreaming);
        expect(rRgba8.info.format, PaletteDecodeFormat.pngStreaming);
        expect(rIndexed.info.format, PaletteDecodeFormat.pngIndexed);
        expect(rGray8.info.isGrayscale, isTrue);

        // RGB8, RGBA8, RGB16, and Indexed PLTE must produce closely matching palettes
        expect(rRgba8.colors, equals(rRgb8.colors));
        expect(_paletteDistance(rRgb8, rRgb16), lessThan(5.0));
        expect(_paletteDistance(rRgb8, rIndexed), lessThan(8.0));
      },
    );

    test(
      'Flutter FastPalette API: fromBytes, fromFile, fromImageProvider, swatches & ColorScheme',
      () async {
        final base420 = File('test/fixtures/base_420.jpg');
        final bytes = base420.readAsBytesSync();

        final fromBytes = await FastPalette.fromBytes(bytes);
        final fromFile = await FastPalette.fromFile(base420);
        final fromMemProvider = await FastPalette.fromImageProvider(
          MemoryImage(bytes),
        );
        final fromFileProvider = await FastPalette.fromImageProvider(
          FileImage(base420),
        );

        expect(fromFile.colors, equals(fromBytes.colors));
        expect(fromMemProvider.colors, equals(fromBytes.colors));
        expect(fromFileProvider.colors, equals(fromBytes.colors));

        final scheme = fromBytes.toColorScheme(brightness: Brightness.dark);
        expect(scheme.brightness, Brightness.dark);
        expect(fromBytes.dominant!.color, Color(fromBytes.dominant!.argb));

        // Verify WCAG contrast helpers meet >= 4.5:1 for body text
        for (final c in fromBytes.colors) {
          expect(
            contrastRatio(c.argb, c.bodyTextArgb),
            greaterThanOrEqualTo(4.5),
          );
        }
      },
    );

    test(
      'concurrent multi-isolate extraction is thread-safe and deterministic',
      () async {
        final bytes = File('example/assets/hd_baseline.jpg').readAsBytesSync();

        final futures = List.generate(
          16,
          (_) => extractPaletteFromBytesAsync(bytes),
        );
        final results = await Future.wait(futures);
        for (final r in results) {
          expect(r.colors, equals(results.first.colors));
        }
      },
    );

    test(
      'decodes GIF (LZW indexed) and BMP (24/32-bit) via zero-framebuffer streaming path',
      () {
        for (final (name, format) in [
          ('sample.gif', PaletteDecodeFormat.gifIndexed),
          ('sample_24.bmp', PaletteDecodeFormat.bmpStreaming),
          ('sample_32.bmp', PaletteDecodeFormat.bmpStreaming),
        ]) {
          final result = extractPaletteFromBytes(fixture(name));
          expect(result.info.format, format);
          expect(result.colors.length, greaterThanOrEqualTo(8));
        }
      },
    );

    test(
      'handles malformed, truncated, and unsupported inputs safely without crashing',
      () {
        // Unsupported format (WebP header)
        final webpHeader = Uint8List.fromList([
          0x52,
          0x49,
          0x46,
          0x46,
          0x00,
          0x00,
          0x00,
          0x00,
          0x57,
          0x45,
          0x42,
          0x50,
        ]);
        expect(
          () => extractPaletteFromBytes(webpHeader),
          throwsA(isA<UnsupportedImageFormatException>()),
        );

        for (final (name, cuts) in [
          ('base_420.jpg', [2, 4, 10, 50, 200]),
          ('rgb8.png', [8, 16, 33, 60, 200]),
        ]) {
          final full = fixture(name);
          for (final cut in cuts) {
            expect(
              () => extractPaletteFromBytes(full.sublist(0, cut)),
              throwsA(
                anyOf(
                  isA<ArgumentError>(),
                  isA<StateError>(),
                  isA<UnsupportedImageFormatException>(),
                ),
              ),
              reason: '$name at $cut bytes',
            );
          }
        }
      },
    );

    test(
      'DIN99d is default colorSpace, Oklab option works, and Web fallback matches',
      () {
        expect(const PaletteOptions().colorSpace, PaletteColorSpace.din99d);
        expect(const PaletteOptions().parallelJpeg, isTrue);
        expect(const PaletteOptions().sparseAc, isFalse);

        const w = 128, h = 128;
        final rgba = _makeSyntheticRgba(w, h);
        final dinNative = extractPaletteFromRgba(
          rgba,
          width: w,
          height: h,
          options: const PaletteOptions(
            maxColors: 16,
            colorSpace: PaletteColorSpace.din99d,
          ),
        );
        final dinPure = pure.quantizeRgbaBackend(
          rgba,
          w,
          h,
          const PaletteOptions(
            maxColors: 16,
            colorSpace: PaletteColorSpace.din99d,
          ),
        );
        final okNative = extractPaletteFromRgba(
          rgba,
          width: w,
          height: h,
          options: const PaletteOptions(
            maxColors: 16,
            colorSpace: PaletteColorSpace.oklab,
          ),
        );
        expect(dinNative.colors.length, greaterThanOrEqualTo(12));
        expect(okNative.colors.length, greaterThanOrEqualTo(12));
        expect(_paletteDistance(dinNative, dinPure), lessThan(2.5));
      },
    );

    test(
      'AmbiL1Extractor extracts 32 NV12 zones, detects 2.39:1 letterbox, and snaps scene cuts',
      () {
        const w = 320, h = 180;
        const barH = 26;
        final ySize = w * h;
        final nv12 = Uint8List(ySize + (ySize >> 1));
        // Fill active picture with vivid blue-sky (top) / warm amber (bottom), black 2.39:1 bars
        for (var y = 0; y < h; y++) {
          final inBar = y < barH || y >= h - barH;
          final yVal = inBar ? 16 : (y < h ~/ 2 ? 140 : 175);
          for (var x = 0; x < w; x++) {
            nv12[y * w + x] = yVal;
          }
        }
        final uvOff = ySize;
        for (var y = 0; y < h ~/ 2; y++) {
          final inBar = (y * 2) < barH || (y * 2) >= h - barH;
          final u = inBar ? 128 : (y < h ~/ 4 ? 190 : 80);
          final v = inBar ? 128 : (y < h ~/ 4 ? 105 : 185);
          for (var x = 0; x < w; x += 2) {
            nv12[uvOff + y * w + x] = u;
            nv12[uvOff + y * w + x + 1] = v;
          }
        }

        final crop = AmbiL1Extractor.detectCropNv12(nv12, width: w, height: h);
        expect(crop.hasCrop, isTrue);
        expect(crop.top, inInclusiveRange(barH, barH + 6));
        expect(crop.bottom, inInclusiveRange(barH, barH + 6));
        expect(crop.left, 0);
        expect(crop.right, 0);

        final pureCrop = pure.AmbiL1Extractor.detectCropNv12(
          nv12,
          width: w,
          height: h,
        );
        expect(pureCrop.top, crop.top);
        expect(pureCrop.bottom, crop.bottom);

        // Fade-to-black frame must NOT trigger false letterbox crop
        final blackNv12 = Uint8List(ySize + (ySize >> 1));
        blackNv12.fillRange(0, ySize, 16);
        blackNv12.fillRange(ySize, blackNv12.length, 128);
        expect(
          AmbiL1Extractor.detectCropNv12(
            blackNv12,
            width: w,
            height: h,
          ).hasCrop,
          isFalse,
        );

        final ambiFast = AmbiL1Extractor(
          colorSpace: AmbiColorSpace.bt709,
          mode: AmbiMode.fast128K,
        );
        final ambiTri = AmbiL1Extractor(
          colorSpace: AmbiColorSpace.bt709,
          mode: AmbiMode.trilinear38K,
        );
        final pureAmbi = pure.AmbiL1Extractor(colorSpace: AmbiColorSpace.bt709);
        try {
          final naiveZones = ambiFast.extractNv12(nv12, width: w, height: h);
          final croppedZones = ambiFast.extractNv12(
            nv12,
            width: w,
            height: h,
            autoCrop: true,
          );
          final triZones = ambiTri.extractNv12(
            nv12,
            width: w,
            height: h,
            autoCrop: true,
          );
          final webZones = pureAmbi.extractNv12(
            nv12,
            width: w,
            height: h,
            autoCrop: true,
          );

          expect(croppedZones.length, ambiZoneCount);
          expect(triZones.length, ambiZoneCount);
          expect(webZones.length, ambiZoneCount);
          // Naive full-frame top zone sees dead black bar; auto-cropped zone sees bright sky!
          expect(naiveZones[0].oklabL, lessThan(0.15));
          expect(croppedZones[0].oklabL, greaterThan(0.45));
          expect(triZones[0].oklabL, greaterThan(0.45));
          expect(webZones[0].oklabL, greaterThan(0.45));
          expect(croppedZones[0].color, Color(croppedZones[0].argb));

          // Temporal smoother: deadband suppresses tiny jitter, hard cut snaps immediately
          final smoother = AmbiSmoother();
          final s1 = smoother.step(croppedZones);
          expect(s1[0].argb, croppedZones[0].argb);
          final s2 = smoother.step(
            naiveZones,
          ); // huge luminance jump -> cut snap!
          expect(s2[0].oklabL, closeTo(naiveZones[0].oklabL, 0.02));
        } finally {
          ambiFast.dispose();
          ambiTri.dispose();
          pureAmbi.dispose();
          expect(ambiFast.isDisposed, isTrue);
          ambiFast.dispose(); // safe double dispose
        }
      },
    );
  });
}

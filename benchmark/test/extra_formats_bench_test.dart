// ignore_for_file: avoid_print

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fast_palette/fast_palette.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:palette_generator/palette_generator.dart' as pg;
import 'package:palette_generator_master/palette_generator_master.dart' as pgm;

double _exactMedian(List<double> sorted) {
  final n = sorted.length;
  return n.isOdd ? sorted[n ~/ 2] : 0.5 * (sorted[n ~/ 2 - 1] + sorted[n ~/ 2]);
}

Future<(double, double)> _benchStats(int warmup, int runs, Future<void> Function() fn) async {
  for (var i = 0; i < warmup; i++) {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await fn();
  }
  final t = <double>[];
  for (var i = 0; i < runs; i++) {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    final sw = Stopwatch()..start();
    await fn();
    sw.stop();
    t.add(sw.elapsedMicroseconds / 1000.0);
  }
  t.sort();
  return (_exactMedian(t), t[(t.length * 0.95).ceil() - 1]);
}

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PGM audit + encoded grayscale 256-level verification + extra formats benchmark', () async {
    const dir = 'corpus';
    final checkNames = [
      'real_tokyo.jpg',
      'real_wave.jpg',
      'real_aurora.jpg',
      'real_botanical.jpg',
      'real_hd_baseline.jpg',
      'real_4k_baseline.jpg',
      'real_4k_progressive.jpg',
      'base_tokyo_q85_444.jpg',
      'base_wave_q75_422.jpg',
      'base_aurora_q85_gray.jpg',
      'real_sample_rgba.png',
      'real_sample_indexed.png',
    ];
    print('=== 1. PALETTE_GENERATOR_MASTER PER-IMAGE COUNT AUDIT (K=8, 16) ===');
    for (final name in checkNames) {
      final bytes = File('$dir/$name').readAsBytesSync();
      final dec = img.decodeImage(bytes)!;
      final r112 = img.copyResize(dec, width: 112, interpolation: img.Interpolation.linear);
      final rgba = Uint8List(r112.width * r112.height * 4);
      var i = 0;
      for (var y = 0; y < r112.height; y++) {
        for (var x = 0; x < r112.width; x++) {
          final p = r112.getPixel(x, y);
          rgba[i * 4] = p.r.toInt();
          rgba[i * 4 + 1] = p.g.toInt();
          rgba[i * 4 + 2] = p.b.toInt();
          rgba[i * 4 + 3] = p.a.toInt();
          i++;
        }
      }
      final enc = pgm.EncodedImageMaster(ByteData.sublistView(rgba), width: r112.width, height: r112.height);
      final r8 = await pgm.PaletteGeneratorMaster.fromByteData(enc, maximumColorCount: 8);
      final r16 = await pgm.PaletteGeneratorMaster.fromByteData(enc, maximumColorCount: 16);
      if (r8.paletteColors.isEmpty || r16.paletteColors.isEmpty) {
        print('  EMPTY -> $name: K=8 n=${r8.paletteColors.length}, K=16 n=${r16.paletteColors.length}');
      }
    }

    print('\n=== 2. ENCODED GRAYSCALE RAMP 256-LEVEL PATH VERIFICATION ===');
    final grayImg = img.Image(width: 256, height: 64);
    for (var y = 0; y < 64; y++) {
      for (var x = 0; x < 256; x++) {
        grayImg.setPixelRgb(x, y, x, x, x);
      }
    }
    final grayPng = Uint8List.fromList(img.encodePng(grayImg));
    final grayArgbs = Uint32List(256 * 64);
    for (var y = 0; y < 64; y++) {
      for (var x = 0; x < 256; x++) {
        grayArgbs[y * 256 + x] = 0xFF000000 | (x << 16) | (x << 8) | x;
      }
    }
    for (final k in [16, 64, 128]) {
      final rPca = extractPaletteFromBytes(grayPng, options: PaletteOptions(maxColors: k, mode: PaletteMode.oklabPca));
      final rWu = extractPaletteFromBytes(grayPng, options: PaletteOptions(maxColors: k, mode: PaletteMode.wuJancey));
      double rmse(PaletteResult res) {
        final pOk = res.colors.map((c) => _argbToOklab(c.argb)).toList();
        var sum = 0.0;
        for (var v = 0; v < 256; v++) {
          final ok = _argbToOklab(0xFF000000 | (v << 16) | (v << 8) | v);
          var best = double.infinity;
          for (final p in pOk) {
            final dl = ok.$1 - p.$1, da = ok.$2 - p.$2, db = ok.$3 - p.$3;
            final d = dl * dl + da * da + db * db;
            if (d < best) best = d;
          }
          sum += best;
        }
        return math.sqrt(sum / 256.0);
      }
      print('  encoded gray PNG K=${k.toString().padLeft(3)} | oklabPca n=${rPca.colors.length.toString().padLeft(3)} RMSE=${rmse(rPca).toStringAsFixed(5)} | wuJancey n=${rWu.colors.length.toString().padLeft(3)} RMSE=${rmse(rWu).toStringAsFixed(5)}');
    }

    print('\n=== 3. IDLE-CPU EXTRA FORMAT BENCHMARK (N=12, 3 warmup, cold cache, exact median/p95) ===');
    final targets = [
      ('GIF (640x360, native LZW)', 'extra_tokyo.gif'),
      ('BMP 24-bit (640x360, native)', 'extra_wave_24.bmp'),
      ('BMP 32-bit (640x360, native)', 'extra_aurora_32.bmp'),
      ('WebP 1080p (codec fallback)', 'extra_1080p.webp'),
      ('WebP 4K (codec fallback)', 'extra_4k.webp'),
      ('PNG 4K RGBA8 (native stream)', 'png_4k_rgba.png'),
    ];
    for (final (label, fname) in targets) {
      final bytes = File('$dir/$fname').readAsBytesSync();
      PaletteResult? sample;
      final (tFp, p95Fp) = await _benchStats(3, 12, () async {
        sample = await FastPalette.fromBytes(bytes);
      });
      final (tTheme, p95Theme) = await _benchStats(2, 10, () async {
        (await FastPalette.fromImageProvider(MemoryImage(bytes))).toColorScheme();
      });
      final (tDef, p95Def) = await _benchStats(2, 10, () async {
        await ColorScheme.fromImageProvider(provider: MemoryImage(bytes));
      });
      final (tRes, p95Res) = await _benchStats(2, 10, () async {
        await ColorScheme.fromImageProvider(provider: ResizeImage(MemoryImage(bytes), width: 112));
      });
      final (tPg, p95Pg) = await _benchStats(1, 6, () async {
        await pg.PaletteGenerator.fromImageProvider(MemoryImage(bytes), size: const Size(112, 112));
      });
      final (tPgm, p95Pgm) = await _benchStats(1, 6, () async {
        await pgm.PaletteGeneratorMaster.fromImageProvider(MemoryImage(bytes), size: const Size(112, 112));
      });
      print('  $label [fmt=${sample!.info.format.name}]:');
      print('    fast_palette:     med=${tFp.toStringAsFixed(2)} ms (p95 ${p95Fp.toStringAsFixed(2)})');
      print('    fast_palette + scheme: med=${tTheme.toStringAsFixed(2)} ms (p95 ${p95Theme.toStringAsFixed(2)})');
      print('    ColorScheme(def): med=${tDef.toStringAsFixed(2)} ms (p95 ${p95Def.toStringAsFixed(2)}) [${(tDef / tTheme).toStringAsFixed(1)}x]');
      print('    Resize(112):      med=${tRes.toStringAsFixed(2)} ms (p95 ${p95Res.toStringAsFixed(2)}) [${(tRes / tTheme).toStringAsFixed(1)}x]');
      print('    palette_gen_mst:  med=${tPgm.toStringAsFixed(2)} ms (p95 ${p95Pgm.toStringAsFixed(2)}) [${(tPgm / tFp).toStringAsFixed(1)}x]');
      print('    palette_gen:      med=${tPg.toStringAsFixed(2)} ms (p95 ${p95Pg.toStringAsFixed(2)}) [${(tPg / tFp).toStringAsFixed(1)}x]');
    }
  }, timeout: const Timeout(Duration(minutes: 6)));
}

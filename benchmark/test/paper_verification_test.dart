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

// ================= Color Science Metrics: Oklab, CIELAB dE76, CIEDE2000, sRGB =================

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

// Exact CIE rational constants: epsilon = (6/29)^3 = 216/24389, kappa/116 = (29/6)^2 / 3 = 841/108.
const double _cieEps = 216.0 / 24389.0;
const double _cieSlope = 841.0 / 108.0;

double _labF(double t) => t > _cieEps ? math.pow(t, 1 / 3).toDouble() : (_cieSlope * t + 16.0 / 116.0);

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

/// Exact CIEDE2000 (Sharma, Wu, Dalal 2005) color difference formula.
double _ciede2000((double, double, double) c1, (double, double, double) c2) {
  final l1 = c1.$1, a1 = c1.$2, b1 = c1.$3;
  final l2 = c2.$1, a2 = c2.$2, b2 = c2.$3;
  final cp1 = math.sqrt(a1 * a1 + b1 * b1);
  final cp2 = math.sqrt(a2 * a2 + b2 * b2);
  final cBar = 0.5 * (cp1 + cp2);
  final cBar7 = math.pow(cBar, 7).toDouble();
  final g = 0.5 * (1.0 - math.sqrt(cBar7 / (cBar7 + 6103515625.0))); // 25^7
  final a1p = (1.0 + g) * a1;
  final a2p = (1.0 + g) * a2;
  final c1p = math.sqrt(a1p * a1p + b1 * b1);
  final c2p = math.sqrt(a2p * a2p + b2 * b2);

  double hueDeg(double ap, double b) {
    if (ap == 0 && b == 0) return 0.0;
    final h = math.atan2(b, ap) * 180.0 / math.pi;
    return h < 0 ? h + 360.0 : h;
  }

  final h1p = hueDeg(a1p, b1);
  final h2p = hueDeg(a2p, b2);
  final dLp = l2 - l1;
  final dCp = c2p - c1p;

  double dhp;
  if (c1p * c2p == 0) {
    dhp = 0.0;
  } else if ((h2p - h1p).abs() <= 180.0) {
    dhp = h2p - h1p;
  } else if (h2p - h1p > 180.0) {
    dhp = h2p - h1p - 360.0;
  } else {
    dhp = h2p - h1p + 360.0;
  }
  final dHp = 2.0 * math.sqrt(c1p * c2p) * math.sin((dhp * math.pi / 180.0) * 0.5);

  final lBarP = 0.5 * (l1 + l2);
  final cBarP = 0.5 * (c1p + c2p);
  double hBarP;
  if (c1p * c2p == 0) {
    hBarP = h1p + h2p;
  } else if ((h1p - h2p).abs() <= 180.0) {
    hBarP = 0.5 * (h1p + h2p);
  } else if (h1p + h2p < 360.0) {
    hBarP = 0.5 * (h1p + h2p + 360.0);
  } else {
    hBarP = 0.5 * (h1p + h2p - 360.0);
  }

  const deg2rad = math.pi / 180.0;
  final t = 1.0 -
      0.17 * math.cos((hBarP - 30.0) * deg2rad) +
      0.24 * math.cos((2.0 * hBarP) * deg2rad) +
      0.32 * math.cos((3.0 * hBarP + 6.0) * deg2rad) -
      0.20 * math.cos((4.0 * hBarP - 63.0) * deg2rad);
  final dTheta = 30.0 * math.exp(-math.pow((hBarP - 275.0) / 25.0, 2));
  final cBarP7 = math.pow(cBarP, 7).toDouble();
  final rC = 2.0 * math.sqrt(cBarP7 / (cBarP7 + 6103515625.0));
  final lm50 = lBarP - 50.0;
  final sL = 1.0 + (0.015 * lm50 * lm50) / math.sqrt(20.0 + lm50 * lm50);
  final sC = 1.0 + 0.045 * cBarP;
  final sH = 1.0 + 0.015 * cBarP * t;
  final rT = -math.sin(2.0 * dTheta * deg2rad) * rC;

  final tL = dLp / sL;
  final tC = dCp / sC;
  final tH = dHp / sH;
  return math.sqrt(math.max(0.0, tL * tL + tC * tC + tH * tH + rT * tC * tH));
}

class _Quality {
  final double okRmse, de76Rmse, de00Rmse, de00P95, rgbRmse;
  final bool empty;
  const _Quality(this.okRmse, this.de76Rmse, this.de00Rmse, this.de00P95, this.rgbRmse, {this.empty = false});
}

_Quality _measure(Uint32List gt, List<int> pal) {
  if (pal.isEmpty) return const _Quality(999, 999, 999, 999, 999, empty: true);
  final pOk = pal.map(_argbToOklab).toList();
  final pLab = pal.map(_argbToCielab).toList();
  final pR = pal.map((c) => (c >> 16) & 0xFF).toList();
  final pG = pal.map((c) => (c >> 8) & 0xFF).toList();
  final pB = pal.map((c) => c & 0xFF).toList();

  var sOk = 0.0, s76 = 0.0, s00 = 0.0, sRgb = 0.0, cnt = 0;
  final de00Samples = <double>[];
  final step = math.max(1, gt.length ~/ 6000);
  for (var i = 0; i < gt.length; i += step) {
    final px = gt[i];
    final ok = _argbToOklab(px);
    final lab = _argbToCielab(px);
    final r = (px >> 16) & 0xFF, g = (px >> 8) & 0xFF, b = px & 0xFF;

    var bestOk = double.infinity, best76 = double.infinity, bestRgb = double.infinity;
    var bestDe00 = double.infinity;
    for (var j = 0; j < pal.length; j++) {
      final dl = ok.$1 - pOk[j].$1, da = ok.$2 - pOk[j].$2, dbk = ok.$3 - pOk[j].$3;
      final dOk = dl * dl + da * da + dbk * dbk;
      if (dOk < bestOk) bestOk = dOk;

      final dl76 = lab.$1 - pLab[j].$1, da76 = lab.$2 - pLab[j].$2, db76 = lab.$3 - pLab[j].$3;
      final d76 = dl76 * dl76 + da76 * da76 + db76 * db76;
      if (d76 < best76) best76 = d76;

      final dr = r - pR[j], dg = g - pG[j], db = b - pB[j];
      final dRgb = (dr * dr + dg * dg + db * db).toDouble();
      if (dRgb < bestRgb) bestRgb = dRgb;

      // Exact CIEDE2000 nearest-neighbor search across ALL K (no shortcut).
      final d00 = _ciede2000(lab, pLab[j]);
      if (d00 < bestDe00) bestDe00 = d00;
    }
    sOk += bestOk;
    s76 += best76;
    s00 += bestDe00 * bestDe00;
    de00Samples.add(bestDe00);
    sRgb += bestRgb;
    cnt++;
  }
  de00Samples.sort();
  final p95 = de00Samples[((de00Samples.length - 1) * 0.95).floor()];
  return _Quality(math.sqrt(sOk / cnt), math.sqrt(s76 / cnt), math.sqrt(s00 / cnt), p95, math.sqrt(sRgb / cnt));
}

(Uint8List, Uint32List) _toBuffers(img.Image im) {
  final w = im.width, h = im.height;
  final rgba = Uint8List(w * h * 4);
  final argb = Uint32List(w * h);
  var i = 0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final p = im.getPixel(x, y);
      final r = p.r.toInt(), g = p.g.toInt(), b = p.b.toInt(), a = p.a.toInt();
      rgba[i * 4] = r;
      rgba[i * 4 + 1] = g;
      rgba[i * 4 + 2] = b;
      rgba[i * 4 + 3] = a;
      argb[i] = (a << 24) | (r << 16) | (g << 8) | b;
      i++;
    }
  }
  return (rgba, argb);
}

double _exactMedian(List<double> sorted) {
  final n = sorted.length;
  if (n == 0) return 0.0;
  return n.isOdd ? sorted[n ~/ 2] : 0.5 * (sorted[n ~/ 2 - 1] + sorted[n ~/ 2]);
}

double _mean(List<double> vals) => vals.isEmpty ? 0.0 : vals.reduce((a, b) => a + b) / vals.length;

double _sd(List<double> vals) {
  if (vals.length < 2) return 0.0;
  final m = _mean(vals);
  var s = 0.0;
  for (final v in vals) {
    final d = v - m;
    s += d * d;
  }
  return math.sqrt(s / (vals.length - 1));
}

class _Stats {
  final double med, p95;
  const _Stats(this.med, this.p95);
}

Future<_Stats> _benchAsync(int warmup, int runs, Future<void> Function() fn) async {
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
  return _Stats(_exactMedian(t), t[(t.length * 0.95).ceil() - 1]);
}

double _minDe00ToColor(List<int> pal, int targetArgb) {
  final tl = _argbToCielab(targetArgb);
  var best = double.infinity;
  for (final p in pal) {
    final d = _ciede2000(tl, _argbToCielab(p));
    if (d < best) best = d;
  }
  return best;
}

class _ImageItem {
  final String name;
  final Uint8List bytes;
  final int origW, origH;
  final Uint8List fullRgba;
  final Uint32List fullArgb;
  final int w112, h112;
  final Uint8List rgba112;
  final Uint32List argb112;
  final int w256, h256;
  final Uint8List rgba256;
  final Uint32List argb256;

  _ImageItem(
    this.name,
    this.bytes,
    this.origW,
    this.origH,
    this.fullRgba,
    this.fullArgb,
    this.w112,
    this.h112,
    this.rgba112,
    this.argb112,
    this.w256,
    this.h256,
    this.rgba256,
    this.argb256,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Unified 12-file + 5-scene equal-weighted quality (exact CIEDE2000) + Accent + End-to-End macOS', () async {
    const dir = 'corpus';
    final realNames = [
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
    // 5 unique original color scenes (equal-scene-weighted, no duplicate re-encodes, no pre-quantized pal8).
    const unique5Scenes = {
      'real_tokyo.jpg',
      'real_wave.jpg',
      'real_aurora.jpg',
      'real_botanical.jpg',
      'real_hd_baseline.jpg',
    };

    // Load ground truth + aspect-preserving linear 112px & 256px downscales.
    final items = <_ImageItem>[];
    for (final name in realNames) {
      final bytes = File('$dir/$name').readAsBytesSync();
      final dec = img.decodeImage(bytes)!;
      final (fr, fa) = _toBuffers(dec);
      final r112 = img.copyResize(dec, width: 112, interpolation: img.Interpolation.linear);
      final (r112b, a112b) = _toBuffers(r112);
      final r256 = img.copyResize(dec, width: 256, interpolation: img.Interpolation.linear);
      final (r256b, a256b) = _toBuffers(r256);
      items.add(_ImageItem(
        name,
        bytes,
        dec.width,
        dec.height,
        fr,
        fa,
        r112.width,
        r112.height,
        r112b,
        a112b,
        r256.width,
        r256.height,
        r256b,
        a256b,
      ));
    }

    print('\n=== 1. MULTI-METRIC PERCEPTUAL QUALITY (EXACT CIEDE2000 FOR ALL K, ASPECT-PRESERVING LINEAR 112/256px) ===');
    for (final k in [8, 16, 64, 128]) {
      final all12 = <String, List<_Quality>>{};
      final scene5 = <String, List<_Quality>>{};
      final methodOrder = [
        'fp_oklabPca_full',
        'fp_oklabPca_112',
        'fp_oklabPca_dc',
        'fp_wuJancey_full',
        'fp_wuJancey_112',
        'fp_wuJancey_dc',
        'fp_wuOnly_full',
        'celebi_112',
        'celebi_256',
        'wu_mcu_256',
        'palette_gen_112',
        'palette_gen_plus_112',
        'palette_gen_master_112',
      ];
      for (final m in methodOrder) {
        all12[m] = [];
        scene5[m] = [];
      }

      for (final it in items) {
        final pPcaFull = extractPaletteFromRgba(it.fullRgba, width: it.origW, height: it.origH, options: PaletteOptions(maxColors: k, mode: PaletteMode.oklabPca)).colors.map((c) => c.argb).toList();
        final pPca112 = extractPaletteFromRgba(it.rgba112, width: it.w112, height: it.h112, options: PaletteOptions(maxColors: k, mode: PaletteMode.oklabPca)).colors.map((c) => c.argb).toList();
        final pPcaDc = extractPaletteFromBytes(it.bytes, options: PaletteOptions(maxColors: k, mode: PaletteMode.oklabPca)).colors.map((c) => c.argb).toList();
        final pWuFull = extractPaletteFromRgba(it.fullRgba, width: it.origW, height: it.origH, options: PaletteOptions(maxColors: k, mode: PaletteMode.wuJancey)).colors.map((c) => c.argb).toList();
        final pWu112 = extractPaletteFromRgba(it.rgba112, width: it.w112, height: it.h112, options: PaletteOptions(maxColors: k, mode: PaletteMode.wuJancey)).colors.map((c) => c.argb).toList();
        final pWuDc = extractPaletteFromBytes(it.bytes, options: PaletteOptions(maxColors: k, mode: PaletteMode.wuJancey)).colors.map((c) => c.argb).toList();
        final pWuO = extractPaletteFromRgba(it.fullRgba, width: it.origW, height: it.origH, options: PaletteOptions(maxColors: k, mode: PaletteMode.wuOnly)).colors.map((c) => c.argb).toList();

        final c112 = (await QuantizerCelebi().quantize(it.argb112, k)).colorToCount.keys.toList();
        final c256 = (await QuantizerCelebi().quantize(it.argb256, k)).colorToCount.keys.toList();
        final w256 = (await QuantizerWu().quantize(it.argb256, k)).colorToCount.keys.toList();

        final pg112 = (await pg.PaletteGenerator.fromByteData(
          pg.EncodedImage(ByteData.sublistView(it.rgba112), width: it.w112, height: it.h112),
          maximumColorCount: k,
        )).paletteColors.map((c) => c.color.toARGB32()).toList();
        final pgp112 = (await pgp.PaletteGenerator.fromByteData(
          pgp.EncodedImage(ByteData.sublistView(it.rgba112), width: it.w112, height: it.h112),
          maximumColorCount: k,
        )).paletteColors.map((c) => c.color.toARGB32()).toList();
        final pgm112 = (await pgm.PaletteGeneratorMaster.fromByteData(
          pgm.EncodedImageMaster(ByteData.sublistView(it.rgba112), width: it.w112, height: it.h112),
          maximumColorCount: k,
        )).paletteColors.map((c) => c.color.toARGB32()).toList();

        final row = <String, _Quality>{
          'fp_oklabPca_full': _measure(it.fullArgb, pPcaFull),
          'fp_oklabPca_112': _measure(it.fullArgb, pPca112),
          'fp_oklabPca_dc': _measure(it.fullArgb, pPcaDc),
          'fp_wuJancey_full': _measure(it.fullArgb, pWuFull),
          'fp_wuJancey_112': _measure(it.fullArgb, pWu112),
          'fp_wuJancey_dc': _measure(it.fullArgb, pWuDc),
          'fp_wuOnly_full': _measure(it.fullArgb, pWuO),
          'celebi_112': _measure(it.fullArgb, c112),
          'celebi_256': _measure(it.fullArgb, c256),
          'wu_mcu_256': _measure(it.fullArgb, w256),
          'palette_gen_112': _measure(it.fullArgb, pg112),
          'palette_gen_plus_112': _measure(it.fullArgb, pgp112),
          'palette_gen_master_112': _measure(it.fullArgb, pgm112),
        };
        for (final e in row.entries) {
          all12[e.key]!.add(e.value);
          if (unique5Scenes.contains(it.name)) {
            scene5[e.key]!.add(e.value);
          }
        }
      }

      void printTable(String title, Map<String, List<_Quality>> map) {
        print('\n--- K = $k ($title, lower is better) ---');
        print('  Method                 |  n | Oklab RMSE | dE76 RMSE | dE00 RMSE +/- SD | dE00 p95 | sRGB RMSE');
        for (final m in methodOrder) {
          final valid = map[m]!.where((q) => !q.empty).toList();
          final skipped = map[m]!.length - valid.length;
          final ok = _mean(valid.map((q) => q.okRmse).toList());
          final l76 = _mean(valid.map((q) => q.de76Rmse).toList());
          final d00s = valid.map((q) => q.de00Rmse).toList();
          final d00 = _mean(d00s);
          final d00Sd = _sd(d00s);
          final p95 = _mean(valid.map((q) => q.de00P95).toList());
          final rgb = _mean(valid.map((q) => q.rgbRmse).toList());
          final note = skipped > 0 ? ' ($skipped empty)' : '';
          print(
            '  ${m.padRight(22)} | ${valid.length.toString().padLeft(2)} | ${ok.toStringAsFixed(5).padLeft(10)} | ${l76.toStringAsFixed(3).padLeft(9)} | ${d00.toStringAsFixed(3).padLeft(6)} +/- ${d00Sd.toStringAsFixed(2).padLeft(4)} | ${p95.toStringAsFixed(2).padLeft(8)} | ${rgb.toStringAsFixed(2).padLeft(9)}$note',
          );
        }
      }

      printTable('5 unique original color scenes, equal-weighted', scene5);
      printTable('12 encoded files, incl. variants & pal8', all12);
    }

    print('\n=== 2. SMALL HIGH-SATURATION ACCENT PRESERVATION (syn_neon_accent, K=16) ===');
    const magenta = 0xFFFF1493; // 1.5% 64x64 block
    const cyan = 0xFF00F5FF; // tiny 3x3 block-aligned dots
    for (final name in ['syn_neon_accent.png', 'syn_neon_accent.jpg', 'syn_neon_accent_420.jpg']) {
      final bytes = File('$dir/$name').readAsBytesSync();
      final dec = img.decodeImage(bytes)!;
      final (rgba, argb) = _toBuffers(dec);
      final pPcaEnc = extractPaletteFromBytes(bytes, options: const PaletteOptions(maxColors: 16, mode: PaletteMode.oklabPca)).colors.map((c) => c.argb).toList();
      final pWuEnc = extractPaletteFromBytes(bytes, options: const PaletteOptions(maxColors: 16, mode: PaletteMode.wuJancey)).colors.map((c) => c.argb).toList();
      final pPcaRaw = extractPaletteFromRgba(rgba, width: dec.width, height: dec.height, options: const PaletteOptions(maxColors: 16, mode: PaletteMode.oklabPca)).colors.map((c) => c.argb).toList();
      final pCel = (await QuantizerCelebi().quantize(argb, 16)).colorToCount.keys.toList();
      print('  $name (min dE2000 to accent, lower = preserved better):');
      print('    oklabPca (encoded): magenta=${_minDe00ToColor(pPcaEnc, magenta).toStringAsFixed(2)}  tiny_cyan_3x3=${_minDe00ToColor(pPcaEnc, cyan).toStringAsFixed(2)}  (n=${pPcaEnc.length})');
      print('    wuJancey (encoded): magenta=${_minDe00ToColor(pWuEnc, magenta).toStringAsFixed(2)}  tiny_cyan_3x3=${_minDe00ToColor(pWuEnc, cyan).toStringAsFixed(2)}  (n=${pWuEnc.length})');
      print('    oklabPca (raw px):  magenta=${_minDe00ToColor(pPcaRaw, magenta).toStringAsFixed(2)}  tiny_cyan_3x3=${_minDe00ToColor(pPcaRaw, cyan).toStringAsFixed(2)}  (n=${pPcaRaw.length})');
      print('    Celebi (raw px):    magenta=${_minDe00ToColor(pCel, magenta).toStringAsFixed(2)}  tiny_cyan_3x3=${_minDe00ToColor(pCel, cyan).toStringAsFixed(2)}  (n=${pCel.length})');
    }

    print('\n=== 3. DC-ONLY vs FULL-IDCT DEVIATION ON JPEGs (K=16, exact CIEDE2000) ===');
    for (final name in ['real_tokyo.jpg', 'real_wave.jpg', 'real_aurora.jpg', 'real_botanical.jpg', 'real_4k_baseline.jpg', 'k4_base_q50_420.jpg']) {
      final bytes = File('$dir/$name').readAsBytesSync();
      final dec = img.decodeImage(bytes)!;
      final (_, fa) = _toBuffers(dec);
      final dcP = extractPaletteFromBytes(bytes, options: const PaletteOptions(maxColors: 16, mode: PaletteMode.oklabPca)).colors.map((c) => c.argb).toList();
      final idctP = extractPaletteFromBytes(bytes, options: const PaletteOptions(maxColors: 16, mode: PaletteMode.oklabPca, forceFullJpegDecode: true)).colors.map((c) => c.argb).toList();
      final qDc = _measure(fa, dcP);
      final qId = _measure(fa, idctP);
      print('  ${name.padRight(24)} DC-only dE00=${qDc.de00Rmse.toStringAsFixed(3)} ok=${qDc.okRmse.toStringAsFixed(5)} | FullIDCT dE00=${qId.de00Rmse.toStringAsFixed(3)} ok=${qId.okRmse.toStringAsFixed(5)}');
    }

    print('\n=== 4. END-TO-END MACOS FLUTTER BENCHMARK (JIT debug + asserts vs -O3 C, N=15, 3 warmup, cold cache) ===');
    final benchFiles = [
      ('4K Progressive JPEG', 'real_4k_progressive.jpg'),
      ('4K Baseline JPEG', 'real_4k_baseline.jpg'),
      ('HD Baseline JPEG', 'real_hd_baseline.jpg'),
      ('1080p RGBA8 PNG', 'png_1080p_rgba.png'),
      ('4K RGBA8 PNG', 'png_4k_rgba.png'),
    ];
    for (final (label, fname) in benchFiles) {
      final bytes = File('$dir/$fname').readAsBytesSync();
      final sPca = await _benchAsync(3, 15, () async => await FastPalette.fromBytes(bytes, options: const PaletteOptions(mode: PaletteMode.oklabPca)));
      final sWu = await _benchAsync(3, 15, () async => await FastPalette.fromBytes(bytes, options: const PaletteOptions(mode: PaletteMode.wuJancey)));
      final sTheme = await _benchAsync(3, 15, () async {
        (await FastPalette.fromImageProvider(MemoryImage(bytes))).toColorScheme();
      });
      final sDef = await _benchAsync(3, 15, () async {
        await ColorScheme.fromImageProvider(provider: MemoryImage(bytes));
      });
      final sRes = await _benchAsync(3, 15, () async {
        await ColorScheme.fromImageProvider(provider: ResizeImage(MemoryImage(bytes), width: 112));
      });
      final sPg = await _benchAsync(2, 8, () async {
        await pg.PaletteGenerator.fromImageProvider(MemoryImage(bytes), size: const Size(112, 112));
      });
      final sPgp = await _benchAsync(2, 8, () async {
        await pgp.PaletteGenerator.fromImageProvider(MemoryImage(bytes), size: const Size(112, 112));
      });
      final sPgm = await _benchAsync(2, 10, () async {
        await pgm.PaletteGeneratorMaster.fromImageProvider(MemoryImage(bytes), size: const Size(112, 112));
      });
      print('\n  [$label]');
      print('    fast_palette (oklabPca):   med=${sPca.med.toStringAsFixed(2)} ms  p95=${sPca.p95.toStringAsFixed(2)} ms');
      print('    fast_palette (wuJancey):   med=${sWu.med.toStringAsFixed(2)} ms  p95=${sWu.p95.toStringAsFixed(2)} ms');
      print('    fast_palette + scheme:     med=${sTheme.med.toStringAsFixed(2)} ms  p95=${sTheme.p95.toStringAsFixed(2)} ms');
      print('    Flutter ColorScheme (def): med=${sDef.med.toStringAsFixed(2)} ms  p95=${sDef.p95.toStringAsFixed(2)} ms  (${(sDef.med / sTheme.med).toStringAsFixed(1)}x)');
      print('    Flutter ColorScheme (112): med=${sRes.med.toStringAsFixed(2)} ms  p95=${sRes.p95.toStringAsFixed(2)} ms  (${(sRes.med / sTheme.med).toStringAsFixed(1)}x)');
      print('    palette_generator_master:  med=${sPgm.med.toStringAsFixed(2)} ms  p95=${sPgm.p95.toStringAsFixed(2)} ms  (${(sPgm.med / sPca.med).toStringAsFixed(1)}x)');
      print('    palette_generator_plus:    med=${sPgp.med.toStringAsFixed(2)} ms  p95=${sPgp.p95.toStringAsFixed(2)} ms  (${(sPgp.med / sPca.med).toStringAsFixed(1)}x)');
      print('    palette_generator:         med=${sPg.med.toStringAsFixed(2)} ms  p95=${sPg.p95.toStringAsFixed(2)} ms  (${(sPg.med / sPca.med).toStringAsFixed(1)}x)');
    }

    // 5. Pure-Dart fallback parity check
    final tPure = fp_pure.quantizeRgbaBackend(items.first.rgba256, items.first.w256, items.first.h256, const PaletteOptions(maxColors: 16, mode: PaletteMode.oklabPca));
    expect(tPure.colors.length, greaterThanOrEqualTo(12));
  }, timeout: const Timeout(Duration(minutes: 12)));
}

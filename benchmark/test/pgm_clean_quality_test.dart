// ignore_for_file: avoid_print

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:palette_generator_master/palette_generator_master.dart' as pgm;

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

double _ciede2000((double, double, double) c1, (double, double, double) c2) {
  final l1 = c1.$1, a1 = c1.$2, b1 = c1.$3;
  final l2 = c2.$1, a2 = c2.$2, b2 = c2.$3;
  final cp1 = math.sqrt(a1 * a1 + b1 * b1);
  final cp2 = math.sqrt(a2 * a2 + b2 * b2);
  final cBar = 0.5 * (cp1 + cp2);
  final cBar7 = math.pow(cBar, 7).toDouble();
  final g = 0.5 * (1.0 - math.sqrt(cBar7 / (cBar7 + 6103515625.0)));
  final a1p = (1.0 + g) * a1, a2p = (1.0 + g) * a2;
  final c1p = math.sqrt(a1p * a1p + b1 * b1), c2p = math.sqrt(a2p * a2p + b2 * b2);
  double hue(double ap, double b) {
    if (ap == 0 && b == 0) return 0.0;
    final h = math.atan2(b, ap) * 180.0 / math.pi;
    return h < 0 ? h + 360.0 : h;
  }
  final h1p = hue(a1p, b1), h2p = hue(a2p, b2);
  final dLp = l2 - l1, dCp = c2p - c1p;
  double dhp = (c1p * c2p == 0) ? 0.0 : (h2p - h1p).abs() <= 180 ? h2p - h1p : (h2p - h1p > 180 ? h2p - h1p - 360 : h2p - h1p + 360);
  final dHp = 2.0 * math.sqrt(c1p * c2p) * math.sin((dhp * math.pi / 180.0) * 0.5);
  final lBarP = 0.5 * (l1 + l2), cBarP = 0.5 * (c1p + c2p);
  double hBarP = (c1p * c2p == 0) ? h1p + h2p : (h1p - h2p).abs() <= 180 ? 0.5 * (h1p + h2p) : (h1p + h2p < 360 ? 0.5 * (h1p + h2p + 360) : 0.5 * (h1p + h2p - 360));
  const d2r = math.pi / 180.0;
  final t = 1.0 - 0.17 * math.cos((hBarP - 30) * d2r) + 0.24 * math.cos(2 * hBarP * d2r) + 0.32 * math.cos((3 * hBarP + 6) * d2r) - 0.20 * math.cos((4 * hBarP - 63) * d2r);
  final dTheta = 30.0 * math.exp(-math.pow((hBarP - 275.0) / 25.0, 2));
  final cBarP7 = math.pow(cBarP, 7).toDouble();
  final rC = 2.0 * math.sqrt(cBarP7 / (cBarP7 + 6103515625.0));
  final lm50 = lBarP - 50.0;
  final sL = 1.0 + (0.015 * lm50 * lm50) / math.sqrt(20.0 + lm50 * lm50);
  final sC = 1.0 + 0.045 * cBarP, sH = 1.0 + 0.015 * cBarP * t;
  final rT = -math.sin(2.0 * dTheta * d2r) * rC;
  final tL = dLp / sL, tC = dCp / sC, tH = dHp / sH;
  return math.sqrt(math.max(0.0, tL * tL + tC * tC + tH * tH + rT * tC * tH));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Clean 11-color-image metrics for palette_generator_master', () async {
    final names = [
      'real_tokyo.jpg', 'real_wave.jpg', 'real_aurora.jpg', 'real_botanical.jpg',
      'real_hd_baseline.jpg', 'real_4k_baseline.jpg', 'real_4k_progressive.jpg',
      'base_tokyo_q85_444.jpg', 'base_wave_q75_422.jpg', 'real_sample_rgba.png', 'real_sample_indexed.png',
    ];
    for (final k in [8, 16, 64, 128]) {
      double sOk = 0, s76 = 0, s00 = 0, sRgb = 0;
      for (final n in names) {
        final dec = img.decodeImage(File('corpus/$n').readAsBytesSync())!;
        final r112 = img.copyResize(dec, width: 112, height: 112);
        final rgba = Uint8List(112 * 112 * 4);
        var i = 0;
        for (var y = 0; y < 112; y++) {
          for (var x = 0; x < 112; x++) {
            final p = r112.getPixel(x, y);
            rgba[i * 4] = p.r.toInt(); rgba[i * 4 + 1] = p.g.toInt(); rgba[i * 4 + 2] = p.b.toInt(); rgba[i * 4 + 3] = p.a.toInt(); i++;
          }
        }
        final pal = (await pgm.PaletteGeneratorMaster.fromByteData(
          pgm.EncodedImageMaster(ByteData.sublistView(rgba), width: 112, height: 112),
          maximumColorCount: k,
        )).paletteColors.map((c) => c.color.toARGB32()).toList();
        final pOk = pal.map(_argbToOklab).toList();
        final pLab = pal.map(_argbToCielab).toList();
        final total = dec.width * dec.height;
        final step = math.max(1, total ~/ 6000);
        double ok = 0, l76 = 0, d00 = 0, rgb = 0;
        int cnt = 0;
        for (var idx = 0; idx < total; idx += step) {
          final p = dec.getPixel(idx % dec.width, idx ~/ dec.width);
          final r = p.r.toInt(), g = p.g.toInt(), b = p.b.toInt();
          final px = 0xFF000000 | (r << 16) | (g << 8) | b;
          final po = _argbToOklab(px), pl = _argbToCielab(px);
          double bo = 1e9, bl = 1e9, br = 1e9; int bi = 0;
          for (var j = 0; j < pal.length; j++) {
            final do_ = (po.$1 - pOk[j].$1) * (po.$1 - pOk[j].$1) + (po.$2 - pOk[j].$2) * (po.$2 - pOk[j].$2) + (po.$3 - pOk[j].$3) * (po.$3 - pOk[j].$3);
            if (do_ < bo) bo = do_;
            final dl = (pl.$1 - pLab[j].$1) * (pl.$1 - pLab[j].$1) + (pl.$2 - pLab[j].$2) * (pl.$2 - pLab[j].$2) + (pl.$3 - pLab[j].$3) * (pl.$3 - pLab[j].$3);
            if (dl < bl) { bl = dl; bi = j; }
            final dr = r - ((pal[j] >> 16) & 0xFF), dg = g - ((pal[j] >> 8) & 0xFF), db = b - (pal[j] & 0xFF);
            final drgb = (dr * dr + dg * dg + db * db).toDouble();
            if (drgb < br) br = drgb;
          }
          double best00 = _ciede2000(pl, pLab[bi]);
          if (pal.length <= 32) {
            for (var j = 0; j < pal.length; j++) {
              final d = _ciede2000(pl, pLab[j]);
              if (d < best00) best00 = d;
            }
          }
          ok += bo; l76 += bl; d00 += best00 * best00; rgb += br; cnt++;
        }
        sOk += math.sqrt(ok / cnt); s76 += math.sqrt(l76 / cnt); s00 += math.sqrt(d00 / cnt); sRgb += math.sqrt(rgb / cnt);
      }
      print('pgm_112 (11 valid color imgs) K=${k.toString().padLeft(3)} | Oklab=${(sOk / names.length).toStringAsFixed(5)} | dE76=${(s76 / names.length).toStringAsFixed(3)} | dE00=${(s00 / names.length).toStringAsFixed(3)} | sRGB=${(sRgb / names.length).toStringAsFixed(2)}');
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}

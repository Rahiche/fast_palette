// ignore_for_file: avoid_print

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fast_palette/fast_palette.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_color_utilities/quantize/quantizer_celebi.dart';
import 'package:palette_generator/palette_generator.dart' as pg;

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
  final step = math.max(1, pixels.length ~/ 10000);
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
  for (var i = 0; i < 5; i++) {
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

  test('Experimental L1-Oklab-PCA vs Standard vs Celebi & Median Cut (Dart FFI)', () async {
    const dir = '/Users/raoufrahiche/.gemini/antigravity/scratch/fast_palette/web_demo/assets';
    final files = ['tokyo.jpg', 'wave.jpg', 'aurora.jpg', 'botanical.jpg'];

    for (final k in [16, 128]) {
      var sumStdMs = 0.0, sumPcaMs = 0.0, sumCelMs = 0.0, sumPgMs = 0.0;
      var sumStdErr = 0.0, sumPcaErr = 0.0, sumCelErr = 0.0, sumPgErr = 0.0;

      for (final name in files) {
        final decoded = img.copyResize(
          img.decodeImage(File('$dir/$name').readAsBytesSync())!,
          width: 256,
          height: 256,
        );
        final rgba = Uint8List(256 * 256 * 4);
        final argb = Uint32List(256 * 256);
        var idx = 0;
        for (var y = 0; y < 256; y++) {
          for (var x = 0; x < 256; x++) {
            final p = decoded.getPixel(x, y);
            final r = p.r.toInt(), g = p.g.toInt(), b = p.b.toInt();
            rgba[idx * 4] = r;
            rgba[idx * 4 + 1] = g;
            rgba[idx * 4 + 2] = b;
            rgba[idx * 4 + 3] = 255;
            argb[idx] = 0xFF000000 | (r << 16) | (g << 8) | b;
            idx++;
          }
        }

        final optStd = PaletteOptions(maxColors: k, mode: PaletteMode.standard);
        final optPca = PaletteOptions(maxColors: k, mode: PaletteMode.experimentalOklabPca);

        late PaletteResult rStd, rPca;
        sumStdMs += _bench(40, () => rStd = extractPaletteFromRgba(rgba, width: 256, height: 256, options: optStd));
        sumPcaMs += _bench(40, () => rPca = extractPaletteFromRgba(rgba, width: 256, height: 256, options: optPca));

        final swCel = Stopwatch()..start();
        final rCel = await QuantizerCelebi().quantize(argb, k);
        swCel.stop();
        sumCelMs += swCel.elapsedMicroseconds / 1000.0;

        final swPg = Stopwatch()..start();
        final rPg = await pg.PaletteGenerator.fromByteData(
          pg.EncodedImage(ByteData.sublistView(rgba), width: 256, height: 256),
          maximumColorCount: k,
        );
        swPg.stop();
        sumPgMs += swPg.elapsedMicroseconds / 1000.0;

        sumStdErr += _oklabRmse(argb, rStd.colors.map((c) => c.argb).toList());
        sumPcaErr += _oklabRmse(argb, rPca.colors.map((c) => c.argb).toList());
        sumCelErr += _oklabRmse(argb, rCel.colorToCount.keys.toList());
        sumPgErr += _oklabRmse(argb, rPg.paletteColors.map((c) => c.color.toARGB32()).toList());
      }

      final n = files.length;
      final tStd = sumStdMs / n, tPca = sumPcaMs / n, tCel = sumCelMs / n, tPg = sumPgMs / n;
      print('\n=== Dart FFI 256x256, K=$k (avg over 4 vivid photos) ===');
      print('  experimentalOklabPca (64KB L1 AoS NEON):  ${tPca.toStringAsFixed(3).padLeft(7)} ms | Oklab RMSE = ${(sumPcaErr / n).toStringAsFixed(5)}');
      print('  standard (842KB Wu + Hamerly Jancey):     ${tStd.toStringAsFixed(3).padLeft(7)} ms (${(tStd / tPca).toStringAsFixed(1)}x) | Oklab RMSE = ${(sumStdErr / n).toStringAsFixed(5)}');
      print('  material_color_utilities QuantizerCelebi: ${tCel.toStringAsFixed(3).padLeft(7)} ms (${(tCel / tPca).toStringAsFixed(1)}x) | Oklab RMSE = ${(sumCelErr / n).toStringAsFixed(5)}');
      print('  palette_generator (Median Cut):           ${tPg.toStringAsFixed(3).padLeft(7)} ms (${(tPg / tPca).toStringAsFixed(1)}x) | Oklab RMSE = ${(sumPgErr / n).toStringAsFixed(5)}');
    }
  });
}

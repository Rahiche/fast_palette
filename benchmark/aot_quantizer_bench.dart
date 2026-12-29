// ignore_for_file: avoid_print

import 'dart:io';
import 'dart:typed_data';

import 'package:fast_palette/core.dart';
import 'package:fast_palette/src/backend_pure.dart' as fp_pure;
import 'package:image/image.dart' as img;
import 'package:material_color_utilities/quantize/quantizer_celebi.dart';
import 'package:material_color_utilities/quantize/quantizer_wu.dart';

class _Stats {
  final double med, p25, p75, p95;
  const _Stats(this.med, this.p25, this.p75, this.p95);
}

_Stats _summarize(List<double> t) {
  t.sort();
  final n = t.length;
  final med = n.isOdd ? t[n ~/ 2] : 0.5 * (t[n ~/ 2 - 1] + t[n ~/ 2]);
  return _Stats(
    med,
    t[((n - 1) * 0.25).floor()],
    t[((n - 1) * 0.75).floor()],
    t[((n - 1) * 0.95).floor()],
  );
}

Future<_Stats> _benchAsync(int warmup, int runs, Future<void> Function() fn) async {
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
  return _summarize(times);
}

_Stats _benchSync(int warmup, int runs, void Function() fn) {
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
  return _summarize(times);
}

void main() async {
  const dir = 'corpus';
  final names = ['real_tokyo.jpg', 'real_wave.jpg', 'real_aurora.jpg', 'real_botanical.jpg'];
  final decoded = names
      .map((n) => img.decodeImage(File('$dir/$n').readAsBytesSync())!)
      .toList();

  print('=== STANDALONE DART AOT (dart build cli) RAW QUANTIZER BENCHMARK ===');
  print('4 real editorial photos (tokyo, wave, aurora, botanical), 5 warmup + 30/25 runs each');

  for (final dim in [112, 256]) {
    final rgbas = <Uint8List>[];
    final argbs = <Uint32List>[];
    for (final d in decoded) {
      final r = img.copyResize(d, width: dim, height: dim);
      final rgba = Uint8List(dim * dim * 4);
      final argb = Uint32List(dim * dim);
      var i = 0;
      for (var y = 0; y < dim; y++) {
        for (var x = 0; x < dim; x++) {
          final p = r.getPixel(x, y);
          final rv = p.r.toInt(), gv = p.g.toInt(), bv = p.b.toInt();
          rgba[i * 4] = rv;
          rgba[i * 4 + 1] = gv;
          rgba[i * 4 + 2] = bv;
          rgba[i * 4 + 3] = 255;
          argb[i] = 0xFF000000 | (rv << 16) | (gv << 8) | bv;
          i++;
        }
      }
      rgbas.add(rgba);
      argbs.add(argb);
    }

    for (final k in [16, 128]) {
      final optPca = PaletteOptions(maxColors: k, mode: PaletteMode.oklabPca);
      final optWu = PaletteOptions(maxColors: k, mode: PaletteMode.wuJancey);
      final optWuO = PaletteOptions(maxColors: k, mode: PaletteMode.wuOnly);

      double sPca = 0, sWu = 0, sWuO = 0, sPurePca = 0, sPureWu = 0, sCel = 0, sMcuWu = 0;
      double p95Pca = 0, p95Wu = 0, p95Cel = 0;
      for (var idx = 0; idx < rgbas.length; idx++) {
        final rgba = rgbas[idx];
        final argb = argbs[idx];
        final stPca = _benchSync(5, 30, () => extractPaletteFromRgba(rgba, width: dim, height: dim, options: optPca));
        final stWu = _benchSync(5, 30, () => extractPaletteFromRgba(rgba, width: dim, height: dim, options: optWu));
        final stWuO = _benchSync(5, 30, () => extractPaletteFromRgba(rgba, width: dim, height: dim, options: optWuO));
        final stPPca = _benchSync(5, 25, () => fp_pure.quantizeRgbaBackend(rgba, dim, dim, optPca));
        final stPWu = _benchSync(5, 25, () => fp_pure.quantizeRgbaBackend(rgba, dim, dim, optWu));
        final stCel = await _benchAsync(5, 25, () async => await QuantizerCelebi().quantize(argb, k));
        final stMWu = await _benchAsync(5, 25, () async => await QuantizerWu().quantize(argb, k));
        sPca += stPca.med; p95Pca += stPca.p95;
        sWu += stWu.med; p95Wu += stWu.p95;
        sWuO += stWuO.med;
        sPurePca += stPPca.med;
        sPureWu += stPWu.med;
        sCel += stCel.med; p95Cel += stCel.p95;
        sMcuWu += stMWu.med;
      }
      final n = rgbas.length;
      final tPca = sPca / n, tWu = sWu / n, tWuO = sWuO / n;
      final tPPca = sPurePca / n, tPWu = sPureWu / n, tCel = sCel / n, tMWu = sMcuWu / n;
      print('\n--- ${dim}x$dim, K=$k (mean of 4 photo medians; mean p95 shown) ---');
      print('  fast_palette C99 oklabPca (default):  med=${tPca.toStringAsFixed(3).padLeft(7)} ms  p95=${(p95Pca / n).toStringAsFixed(3)} ms');
      print('  fast_palette C99 wuJancey (fallback): med=${tWu.toStringAsFixed(3).padLeft(7)} ms  p95=${(p95Wu / n).toStringAsFixed(3)} ms (${(tWu / tPca).toStringAsFixed(2)}x)');
      print('  fast_palette C99 wuOnly:              med=${tWuO.toStringAsFixed(3).padLeft(7)} ms (${(tWuO / tPca).toStringAsFixed(2)}x)');
      print('  fast_palette Pure-Dart oklabPca:      med=${tPPca.toStringAsFixed(3).padLeft(7)} ms (${(tPPca / tPca).toStringAsFixed(2)}x vs C, ${(tCel / tPPca).toStringAsFixed(2)}x faster than Celebi)');
      print('  fast_palette Pure-Dart wuJancey:      med=${tPWu.toStringAsFixed(3).padLeft(7)} ms (${(tPWu / tPca).toStringAsFixed(2)}x vs C, ${(tCel / tPWu).toStringAsFixed(2)}x faster than Celebi)');
      print('  material QuantizerWu (AOT):           med=${tMWu.toStringAsFixed(3).padLeft(7)} ms (${(tMWu / tPca).toStringAsFixed(2)}x)');
      print('  material QuantizerCelebi (AOT):       med=${tCel.toStringAsFixed(3).padLeft(7)} ms  p95=${(p95Cel / n).toStringAsFixed(3)} ms (${(tCel / tPca).toStringAsFixed(2)}x)');
    }
  }
}

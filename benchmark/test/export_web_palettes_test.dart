// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fast_palette/fast_palette.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_color_utilities/quantize/quantizer_celebi.dart';
import 'package:palette_generator/palette_generator.dart' as pg;
import 'package:palette_generator_master/palette_generator_master.dart' as pgm;
import 'package:palette_generator_plus/palette_generator_plus.dart' as pgp;

String _hex(int argb) => '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Extract real palettes for web_demo photos', () async {
    const assetsDir = '/Users/raoufrahiche/.gemini/antigravity/scratch/fast_palette/web_demo/assets';
    final photos = [
      ('tokyo', 'Tokyo Rain', '$assetsDir/tokyo.jpg'),
      ('wave', 'Golden Wave', '$assetsDir/wave.jpg'),
      ('aurora', 'Iceland Aurora', '$assetsDir/aurora.jpg'),
      ('botanical', 'Glasshouse', '$assetsDir/botanical.jpg'),
    ];

    final outList = <Map<String, dynamic>>[];

    for (final (id, name, path) in photos) {
      final bytes = File(path).readAsBytesSync();
      // 1. fast_palette (C99 compressed-domain DC-only)
      final fp = extractPaletteFromBytes(bytes, options: const PaletteOptions(maxColors: 16));

      // Decode & resize to 112x112 for exact Flutter pipeline comparison
      final decoded = img.copyResize(img.decodeImage(bytes)!, width: 112, height: 112);
      final rgba = Uint8List(112 * 112 * 4);
      final argb = Uint32List(112 * 112);
      var i = 0;
      for (var y = 0; y < 112; y++) {
        for (var x = 0; x < 112; x++) {
          final p = decoded.getPixel(x, y);
          final r = p.r.toInt(), g = p.g.toInt(), b = p.b.toInt();
          rgba[i * 4] = r;
          rgba[i * 4 + 1] = g;
          rgba[i * 4 + 2] = b;
          rgba[i * 4 + 3] = 255;
          argb[i] = 0xFF000000 | (r << 16) | (g << 8) | b;
          i++;
        }
      }
      final bd = ByteData.sublistView(rgba);

      final celebi = await QuantizerCelebi().quantize(argb, 16);
      final celebiEntries = celebi.colorToCount.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));

      final pgRes = await pg.PaletteGenerator.fromByteData(
        pg.EncodedImage(bd, width: 112, height: 112),
        maximumColorCount: 16,
      );
      final pgColors = pgRes.paletteColors.toList()
        ..sort((a, b) => b.population.compareTo(a.population));

      final pgpRes = await pgp.PaletteGenerator.fromByteData(
        pgp.EncodedImage(bd, width: 112, height: 112),
        maximumColorCount: 16,
        runInIsolate: false,
      );
      final pgpColors = pgpRes.paletteColors.toList()
        ..sort((a, b) => b.population.compareTo(a.population));

      final pgmRes = await pgm.PaletteGeneratorMaster.fromByteData(
        pgm.EncodedImageMaster(bd, width: 112, height: 112),
        maximumColorCount: 16,
      );
      final pgmColors = pgmRes.paletteColors.toList()
        ..sort((a, b) => b.population.compareTo(a.population));

      outList.add({
        'id': id,
        'name': name,
        'src': 'assets/$id.jpg',
        'seed': _hex(fp.seedColors.first),
        'vibrant': _hex((fp.vibrant ?? fp.colors.first).argb),
        'palettes': {
          'fast_palette': fp.colors.map((c) => _hex(c.argb)).toList(),
          'flutter_resize': celebiEntries.map((e) => _hex(e.key)).toList(),
          'flutter_default': celebiEntries.map((e) => _hex(e.key)).toList(),
          'palette_generator_master': pgmColors.map((c) => _hex(c.color.toARGB32())).toList(),
          'palette_generator_plus': pgpColors.map((c) => _hex(c.color.toARGB32())).toList(),
          'palette_generator': pgColors.map((c) => _hex(c.color.toARGB32())).toList(),
        },
      });
    }

    final js = 'window.FAST_PALETTE_DATA = ${const JsonEncoder.withIndent('  ').convert(outList)};\n';
    File('/Users/raoufrahiche/.gemini/antigravity/scratch/fast_palette/web_demo/palette_data.js')
        .writeAsStringSync(js);
    print('Wrote real palette_data.js for ${outList.length} photos!');
  });
}

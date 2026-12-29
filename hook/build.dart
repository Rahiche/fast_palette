import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) {
      return;
    }

    final targetOS = input.config.code.targetOS;
    final needsLibm = targetOS == OS.linux || targetOS == OS.android;

    final cbuilder = CBuilder.library(
      name: 'fast_palette',
      assetName: 'src/fast_palette_bindings.dart',
      sources: [
        'src/fp_quantize.c',
        'src/fp_oklab_pca.c',
        'src/fp_jpeg.c',
        'src/fp_png.c',
        'src/fp_extra_formats.c',
        'src/fast_palette.c',
      ],
      includes: ['src'],
      std: 'c99',
      optimizationLevel: OptimizationLevel.o3,
      libraries: [if (needsLibm) 'm'],
    );

    await cbuilder.run(input: input, output: output);
  });
}

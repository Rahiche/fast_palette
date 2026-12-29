// Release entry point. Run via benchmark/tools/run_theme.py from the repo root.
import 'dart:convert';
import 'dart:io';

import 'package:fast_palette/fast_palette.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _warmup = 5;
const _runs = 25;

Future<Map<String, Object>> _measure(String asset) async {
  final data = await rootBundle.load('assets/$asset');
  final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  final provider = MemoryImage(bytes);
  final resized = ResizeImage(provider, width: 112, allowUpscaling: false);
  final cache = PaintingBinding.instance.imageCache;

  // The fast path bypasses Flutter's decoded image cache for MemoryImage.
  // Record the actual path and require a usable result before timing.
  final reference = await FastPalette.fromImageProvider(provider);
  if (reference.colors.isEmpty || !reference.info.usedNativeBackend) {
    throw StateError('Expected a native palette for $asset');
  }
  final methods = <String, Future<Object> Function()>{
    'palette16': () => FastPalette.fromImageProvider(provider),
    'theme16': () async =>
        (await FastPalette.fromImageProvider(provider)).toColorScheme(),
    'theme128': () async => (await FastPalette.fromImageProvider(
      provider,
      options: const PaletteOptions(maxColors: 128),
    )).toColorScheme(),
    'flutter': () => ColorScheme.fromImageProvider(provider: provider),
    'flutter112': () => ColorScheme.fromImageProvider(provider: resized),
  };

  final samples = <String, List<int>>{};
  final outputs = <String, String>{};
  Future<void> run(String name, Future<Object> Function() fn, int round) async {
    final timer = Stopwatch()..start();
    final result = await fn();
    timer.stop();
    if (round >= 0) {
      (samples[name] ??= []).add(timer.elapsedMicroseconds);
    }
    final color = switch (result) {
      ColorScheme scheme => scheme.primary,
      PaletteResult palette => palette.dominant!.color,
      _ => throw StateError('Unexpected output from $name'),
    };
    outputs[name] = color.toARGB32().toRadixString(16);
  }

  // Rotate the first method each round. Eviction is outside the stopwatch.
  final entries = methods.entries.toList();
  for (var round = -_warmup; round < _runs; round++) {
    for (var i = 0; i < entries.length; i++) {
      final method = entries[(round + i) % entries.length];
      cache.clear();
      cache.clearLiveImages();
      await run(method.key, method.value, round);
    }
  }

  // Also show the cost when a gallery already holds a decoded thumbnail.
  final key = await resized.obtainKey(ImageConfiguration.empty);
  await methods['flutter112']!();
  for (var round = -_warmup; round < _runs; round++) {
    if (!cache.containsKey(key)) throw StateError('Cache miss for $asset');
    await run('flutter112Cached', methods['flutter112']!, round);
  }
  return {
    'asset': asset,
    'bytes': bytes.length,
    'width': reference.info.width,
    'height': reference.info.height,
    'decoder': reference.info.format.name,
    'dominant_or_primary_argb': outputs,
    'samples_us': samples,
  };
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    if (!kReleaseMode) throw StateError('Build the benchmark with --release');
    final cases = [
      for (final asset in [
        'hd_baseline.jpg',
        'photo_4k_baseline.jpg',
        'photo_4k_progressive.jpg',
        'sample_rgba.png',
        if (const bool.fromEnvironment('BENCH_LARGE_PNG')) 'png_4k_rgba.png',
        'sample_indexed.png',
        'tiny_96x64.jpg',
      ])
        await _measure(asset),
    ];
    stdout.writeln(
      jsonEncode({
        'os': Platform.operatingSystemVersion,
        'dart': Platform.version,
        'mode': 'release',
        'warmup': _warmup,
        'runs': _runs,
        'cases': cases,
      }),
    );
    await stdout.flush();
    shutdownJpegPool();
    exit(0);
  } catch (error, stack) {
    stderr.writeln('$error\n$stack');
    await stderr.flush();
    exit(1);
  }
}

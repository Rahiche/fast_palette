import 'package:fast_palette/fast_palette.dart';
import 'package:flutter/material.dart';

void main() {
  runApp(const FastPaletteExampleApp());
}

class FastPaletteExampleApp extends StatefulWidget {
  const FastPaletteExampleApp({super.key});

  @override
  State<FastPaletteExampleApp> createState() => _FastPaletteExampleAppState();
}

class _FastPaletteExampleAppState extends State<FastPaletteExampleApp> {
  PaletteResult? _result;
  double? _elapsedMs;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final sw = Stopwatch()..start();
    final res = await FastPalette.fromAsset('assets/hd_baseline.jpg');
    sw.stop();
    if (!mounted) return;
    setState(() {
      _result = res;
      _elapsedMs = sw.elapsedMicroseconds / 1000.0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = _result?.toColorScheme() ?? ColorScheme.fromSeed(seedColor: Colors.blue);
    return MaterialApp(
      theme: ThemeData(colorScheme: scheme, useMaterial3: true),
      home: Scaffold(
        appBar: AppBar(title: const Text('fast_palette')),
        body: Center(
          child: _result == null
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Native FFI: $isUsingNativeBackend'),
                    Text('Extracted ${_result!.colors.length} colors in ${_elapsedMs!.toStringAsFixed(2)} ms'),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final c in _result!.colors.take(8))
                          Container(
                            width: 40,
                            height: 40,
                            color: c.color,
                          ),
                      ],
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

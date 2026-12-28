import 'dart:math' as math;

import 'models.dart';

class _Hsl {
  final double h; // 0..360
  final double s; // 0..1
  final double l; // 0..1
  const _Hsl(this.h, this.s, this.l);
}

_Hsl _argbToHsl(int argb) {
  final r = ((argb >> 16) & 0xFF) / 255.0;
  final g = ((argb >> 8) & 0xFF) / 255.0;
  final b = (argb & 0xFF) / 255.0;

  final maxC = math.max(r, math.max(g, b));
  final minC = math.min(r, math.min(g, b));
  final d = maxC - minC;
  final l = (maxC + minC) * 0.5;

  double h = 0.0;
  double s = 0.0;
  if (d > 1e-6) {
    s = l > 0.5 ? d / (2.0 - maxC - minC) : d / (maxC + minC);
    if (maxC == r) {
      h = ((g - b) / d) + (g < b ? 6.0 : 0.0);
    } else if (maxC == g) {
      h = ((b - r) / d) + 2.0;
    } else {
      h = ((r - g) / d) + 4.0;
    }
    h *= 60.0;
  }
  return _Hsl(h, s, l);
}

class _Target {
  final double minSat, targetSat, maxSat;
  final double minLuma, targetLuma, maxLuma;
  const _Target({
    required this.minSat,
    required this.targetSat,
    required this.maxSat,
    required this.minLuma,
    required this.targetLuma,
    required this.maxLuma,
  });
}

const _tVibrant = _Target(
  minSat: 0.35,
  targetSat: 1.0,
  maxSat: 1.0,
  minLuma: 0.30,
  targetLuma: 0.50,
  maxLuma: 0.70,
);
const _tLightVibrant = _Target(
  minSat: 0.35,
  targetSat: 1.0,
  maxSat: 1.0,
  minLuma: 0.55,
  targetLuma: 0.74,
  maxLuma: 1.0,
);
const _tDarkVibrant = _Target(
  minSat: 0.35,
  targetSat: 1.0,
  maxSat: 1.0,
  minLuma: 0.0,
  targetLuma: 0.26,
  maxLuma: 0.45,
);
const _tMuted = _Target(
  minSat: 0.0,
  targetSat: 0.30,
  maxSat: 0.40,
  minLuma: 0.30,
  targetLuma: 0.50,
  maxLuma: 0.70,
);
const _tLightMuted = _Target(
  minSat: 0.0,
  targetSat: 0.30,
  maxSat: 0.40,
  minLuma: 0.55,
  targetLuma: 0.74,
  maxLuma: 1.0,
);
const _tDarkMuted = _Target(
  minSat: 0.0,
  targetSat: 0.30,
  maxSat: 0.40,
  minLuma: 0.0,
  targetLuma: 0.26,
  maxLuma: 0.45,
);

/// Builds a full [PaletteResult] with semantic swatches and Material 3 seed colors.
PaletteResult buildPaletteResult(
  List<PaletteColor> colors,
  PaletteImageInfo info,
) {
  if (colors.isEmpty) {
    return PaletteResult(
      colors: const [],
      dominant: null,
      vibrant: null,
      lightVibrant: null,
      darkVibrant: null,
      muted: null,
      lightMuted: null,
      darkMuted: null,
      seedColors: const [0xFF4285F4],
      info: info,
    );
  }

  final hsls = List<_Hsl>.generate(
    colors.length,
    (i) => _argbToHsl(colors[i].argb),
  );
  final maxPop = colors.first.population;
  final used = <int>{};

  PaletteColor? pick(_Target target) {
    var bestScore = -1.0;
    var bestIdx = -1;
    for (var i = 0; i < colors.length; i++) {
      if (used.contains(i)) continue;
      final hsl = hsls[i];
      if (hsl.s < target.minSat || hsl.s > target.maxSat) continue;
      if (hsl.l < target.minLuma || hsl.l > target.maxLuma) continue;
      final satScore = 0.24 * (1.0 - (hsl.s - target.targetSat).abs());
      final lumaScore = 0.52 * (1.0 - (hsl.l - target.targetLuma).abs());
      final popScore = maxPop > 0
          ? 0.24 * (colors[i].population / maxPop)
          : 0.0;
      final score = satScore + lumaScore + popScore;
      if (score > bestScore) {
        bestScore = score;
        bestIdx = i;
      }
    }
    if (bestIdx >= 0) {
      used.add(bestIdx);
      return colors[bestIdx];
    }
    return null;
  }

  final vibrant = pick(_tVibrant);
  final lightVibrant = pick(_tLightVibrant);
  final darkVibrant = pick(_tDarkVibrant);
  final muted = pick(_tMuted);
  final lightMuted = pick(_tLightMuted);
  final darkMuted = pick(_tDarkMuted);

  final seeds = scoreSeedColors(colors);

  return PaletteResult(
    colors: colors,
    dominant: colors.first,
    vibrant: vibrant,
    lightVibrant: lightVibrant,
    darkVibrant: darkVibrant,
    muted: muted,
    lightMuted: lightMuted,
    darkMuted: darkMuted,
    seedColors: seeds,
    info: info,
  );
}

/// Scores and ranks candidate Material 3 seed colors using circular 360-degree
/// Oklab hue distribution, perceptual chroma weighting, and hue diversity.
List<int> scoreSeedColors(
  List<PaletteColor> colors, {
  int desired = 4,
  int fallbackColor = 0xFF4285F4,
}) {
  if (colors.isEmpty) return [fallbackColor];

  final huePop = List<double>.filled(360, 0.0);
  var totalPop = 0.0;
  for (final c in colors) {
    final h = c.oklabHue.floor() % 360;
    huePop[h] += c.population;
    totalPop += c.population;
  }
  if (totalPop <= 0.0) return [fallbackColor];

  // Excited hue proportion within +/- 15 degrees (mirrors Material 3 Score).
  final excited = List<double>.filled(360, 0.0);
  for (var h = 0; h < 360; h++) {
    final prop = huePop[h] / totalPop;
    if (prop == 0.0) continue;
    for (var d = -14; d <= 15; d++) {
      excited[(h + d + 360) % 360] += prop;
    }
  }

  const targetChroma = 0.16; // Oklab vibrant chroma (~M3 chroma 48)
  final scored = <(int argb, double hue, double score)>[];
  for (final c in colors) {
    // Filter out near-achromatic or extreme dark/light tones for seed selection
    if (c.oklabChroma < 0.025 || c.oklabL < 0.15 || c.oklabL > 0.92) continue;
    final h = c.oklabHue;
    final hIdx = h.floor() % 360;
    final propScore = excited[hIdx] * 100.0 * 0.70;
    final chromaDelta = c.oklabChroma - targetChroma;
    final chromaWeight = chromaDelta < 0 ? 0.15 : 0.35;
    final chromaScore = chromaDelta * 300.0 * chromaWeight;
    scored.add((c.argb, h, propScore + chromaScore));
  }

  if (scored.isEmpty) {
    return [colors.first.argb];
  }

  scored.sort((a, b) => b.$3.compareTo(a.$3));

  final chosen = <(int argb, double hue)>[];
  for (var minDiff = 90.0; minDiff >= 15.0; minDiff -= 1.0) {
    chosen.clear();
    for (final entry in scored) {
      var dup = false;
      for (final existing in chosen) {
        final diff = _hueDiff(entry.$2, existing.$2);
        if (diff < minDiff) {
          dup = true;
          break;
        }
      }
      if (!dup) {
        chosen.add((entry.$1, entry.$2));
        if (chosen.length >= desired) break;
      }
    }
    if (chosen.length >= desired) break;
  }

  if (chosen.isEmpty) return [fallbackColor];
  return chosen.map((e) => e.$1).toList(growable: false);
}

double _hueDiff(double a, double b) {
  final d = (a - b).abs();
  return d > 180.0 ? 360.0 - d : d;
}

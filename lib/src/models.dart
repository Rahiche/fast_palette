import 'dart:math' as math;

/// How the image pixels were decoded before quantization.
enum PaletteDecodeFormat {
  raw,
  jpegDcOnly,
  jpegFullIdct,
  pngStreaming,
  pngIndexed,
  gifIndexed,
  bmpStreaming,
}

/// Quantization engine mode.
enum PaletteMode {
  /// Default L1-Oklab-PCA mode: 64 KB L1-resident AoS 4-bit exact-moment SIMD
  /// lattice + oblique Oklab Principal-Component Bipartitioning + 3-step SIMD
  /// Jancey polish (with lossless exact-palette, 256-level grayscale, and
  /// narrow-gamut automatic guards). Up to 3.5x-14x faster and 13x less RAM.
  oklabPca,

  /// Classic fallback mode: 5-bit Wu 3D moment initialization (842 KB L2) +
  /// Hamerly-TIE Accelerated Jancey K-Means in Oklab.
  wuJancey,

  /// Ultra-fast 5-bit Wu 3D moment quantization without k-means refinement.
  wuOnly;

  /// Alias for [oklabPca] (promoted to default).
  static const PaletteMode experimentalOklabPca = oklabPca;

  /// Alias for [wuJancey] (classic 5-bit Wu + Hamerly-TIE Jancey fallback).
  static const PaletteMode standard = wuJancey;
}

/// Configuration options for palette extraction.
class PaletteOptions {
  /// Maximum number of palette colors to extract (`1..256`).
  final int maxColors;

  /// Quantizer algorithm mode ([PaletteMode.oklabPca] by default; switch to
  /// [PaletteMode.wuJancey] to fall back to classic 5-bit Wu + TIE-Jancey).
  final PaletteMode mode;

  /// Whether to skip pixels with alpha < 128 (recommended for icons/PNGs).
  final bool ignoreTransparent;

  /// Force full 8x8 IDCT decoding on JPEGs instead of compressed-domain DC-only.
  ///
  /// By default, JPEGs with width >= 256 or height >= 256 use exact 8x8
  /// block-averaged DC coefficients (zero IDCT, 10-30x faster) while smaller
  /// JPEGs automatically decode full IDCT.
  final bool forceFullJpegDecode;

  /// Skip Oklab k-means refinement and return initial centroids directly.
  final bool wuOnly;

  /// Disable Jancey over-relaxation and use pure TIE-Lloyd k-means (applies to
  /// [PaletteMode.wuJancey]).
  final bool usePureLloyd;

  /// Target resize dimension when falling back to Flutter's image codec
  /// (e.g. for WebP/HEIC/NetworkImage).
  final int fallbackResizeDimension;

  const PaletteOptions({
    this.maxColors = 16,
    this.mode = PaletteMode.oklabPca,
    this.ignoreTransparent = true,
    this.forceFullJpegDecode = false,
    this.wuOnly = false,
    this.usePureLloyd = false,
    this.fallbackResizeDimension = 112,
  }) : assert(maxColors >= 1 && maxColors <= 256);

  int toNativeFlags() {
    var flags = 0;
    if (ignoreTransparent) flags |= 1 << 0;
    if (forceFullJpegDecode) flags |= 1 << 1;
    if (wuOnly || mode == PaletteMode.wuOnly) flags |= 1 << 2;
    if (usePureLloyd) flags |= 1 << 3;
    if (mode == PaletteMode.oklabPca && !wuOnly) flags |= 1 << 4;
    return flags;
  }
}

/// A quantized color cluster with exact population and Oklab coordinates.
class PaletteColor {
  /// 32-bit `0xAARRGGBB` color value.
  final int argb;

  /// Number of pixels/samples assigned to this cluster.
  final int population;

  /// Fraction of sampled pixels in `[0.0, 1.0]`.
  final double percentage;

  /// Perceptual Oklab lightness `L` in `[0.0, 1.0]`.
  final double oklabL;

  /// Perceptual Oklab green-red opponent axis `a`.
  final double oklabA;

  /// Perceptual Oklab blue-yellow opponent axis `b`.
  final double oklabB;

  /// Perceptual Oklab chroma `sqrt(a^2 + b^2)`.
  final double oklabChroma;

  const PaletteColor({
    required this.argb,
    required this.population,
    required this.percentage,
    required this.oklabL,
    required this.oklabA,
    required this.oklabB,
    required this.oklabChroma,
  });

  int get red => (argb >> 16) & 0xFF;
  int get green => (argb >> 8) & 0xFF;
  int get blue => argb & 0xFF;

  /// Hue angle in degrees `[0, 360)` in Oklab.
  double get oklabHue {
    final deg = math.atan2(oklabB, oklabA) * (180.0 / math.pi);
    return deg < 0 ? deg + 360.0 : deg;
  }

  /// WCAG-accessible title text ARGB (high contrast black or white).
  int get titleTextArgb => _bestTextArgb(argb, minContrast: 3.0);

  /// WCAG-accessible body text ARGB (high contrast black or white).
  int get bodyTextArgb => _bestTextArgb(argb, minContrast: 4.5);

  @override
  bool operator ==(Object other) =>
      other is PaletteColor &&
      argb == other.argb &&
      population == other.population;

  @override
  int get hashCode => Object.hash(argb, population);

  @override
  String toString() =>
      'PaletteColor(#${argb.toRadixString(16).padLeft(8, '0').toUpperCase()}, '
      'pop=$population, ${(percentage * 100).toStringAsFixed(1)}%)';
}

/// Diagnostic metadata from the native or pure-Dart extraction pass.
class PaletteImageInfo {
  final int width;
  final int height;
  final int sampledPixels;
  final int uniqueBins;
  final PaletteDecodeFormat format;
  final bool isGrayscale;
  final bool isExact;
  final int kmeansIterations;
  final bool usedNativeBackend;

  const PaletteImageInfo({
    required this.width,
    required this.height,
    required this.sampledPixels,
    required this.uniqueBins,
    required this.format,
    required this.isGrayscale,
    required this.isExact,
    required this.kmeansIterations,
    required this.usedNativeBackend,
  });

  @override
  String toString() =>
      'PaletteImageInfo(${width}x$height, sampled=$sampledPixels, '
      'bins=$uniqueBins, format=$format, gray=$isGrayscale, exact=$isExact, '
      'iters=$kmeansIterations, native=$usedNativeBackend)';
}

/// Complete extracted palette including dominant colors, semantic swatches,
/// and Material 3 seed color candidates.
class PaletteResult {
  /// All quantized colors sorted descending by population.
  final List<PaletteColor> colors;

  /// Most populous color (if any).
  final PaletteColor? dominant;

  /// Semantic swatches (compatible with classic `palette_generator` roles).
  final PaletteColor? vibrant;
  final PaletteColor? lightVibrant;
  final PaletteColor? darkVibrant;
  final PaletteColor? muted;
  final PaletteColor? lightMuted;
  final PaletteColor? darkMuted;

  /// Ranked Material 3 seed colors (ARGB ints) suitable for `ColorScheme.fromSeed`.
  final List<int> seedColors;

  /// Extraction metadata.
  final PaletteImageInfo info;

  const PaletteResult({
    required this.colors,
    required this.dominant,
    required this.vibrant,
    required this.lightVibrant,
    required this.darkVibrant,
    required this.muted,
    required this.lightMuted,
    required this.darkMuted,
    required this.seedColors,
    required this.info,
  });

  /// Map of ARGB -> population (drop-in compatible with `material_color_utilities`).
  Map<int, int> toColorCountMap() => {
    for (final c in colors) c.argb: c.population,
  };
}

double _srgbChannelToRelativeLuminance(int c8) {
  final v = c8 / 255.0;
  return v <= 0.04045
      ? v / 12.92
      : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
}

/// Relative luminance per WCAG 2.1 `[0.0, 1.0]`.
double relativeLuminance(int argb) {
  final r = _srgbChannelToRelativeLuminance((argb >> 16) & 0xFF);
  final g = _srgbChannelToRelativeLuminance((argb >> 8) & 0xFF);
  final b = _srgbChannelToRelativeLuminance(argb & 0xFF);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

/// WCAG 2.1 contrast ratio in `[1.0, 21.0]`.
double contrastRatio(int argb1, int argb2) {
  final l1 = relativeLuminance(argb1);
  final l2 = relativeLuminance(argb2);
  final lighter = math.max(l1, l2);
  final darker = math.min(l1, l2);
  return (lighter + 0.05) / (darker + 0.05);
}

int _bestTextArgb(int backgroundArgb, {required double minContrast}) {
  const white = 0xFFFFFFFF;
  const black = 0xFF000000;
  final cw = contrastRatio(backgroundArgb, white);
  final cb = contrastRatio(backgroundArgb, black);
  if (cw >= minContrast && cw >= cb) return white;
  if (cb >= minContrast) return black;
  return cw >= cb ? white : black;
}

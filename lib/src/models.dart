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
  jpegSyncDc,
  jpegSparseAc,
}

/// Perceptual color space used for L1-PCA quantization clustering.
enum PaletteColorSpace {
  /// Cui et al. (2002) DIN99d perceptual Euclidean space (default).
  ///
  /// Cuts `K = 8/16` `CIEDE2000` RMSE by `-0.57` / `-0.44 ΔE₀₀` versus Oklab
  /// on unseen real DSLR photos inside the same 64 KiB L1 cache lattice.
  din99d,

  /// Ottosson (2020) Oklab perceptual space.
  oklab,
}

/// Quantization engine mode.
enum PaletteMode {
  /// Default L1-PCA mode: Direct-L1 64 KiB AoS 4-bit exact-moment SIMD lattice
  /// + oblique perceptual Principal-Component Bipartitioning (in [PaletteColorSpace.din99d]
  /// by default) + 3-step SIMD Jancey polish (with lossless exact-palette,
  /// 256-level grayscale, and narrow-gamut automatic guards).
  oklabPca,

  /// Classic fallback mode: 5-bit Wu 3D moment initialization (842 KiB L2) +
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

  /// Perceptual clustering coordinate space for L1-PCA mode
  /// ([PaletteColorSpace.din99d] by default for highest `CIEDE2000` fidelity).
  final PaletteColorSpace colorSpace;

  /// Enable bit-exact 4-thread parallel `SyncDC-JPEG` decoding on non-restart
  /// Baseline JPEGs (`true` by default; falls back cleanly on single-thread
  /// platforms, grayscale JPEGs, or small images).
  final bool parallelJpeg;

  /// Enable opt-in `SparseAC-DC` zero-double-count selective 8×8 IDCT (`cap=32`)
  /// to recover tiny sub-8×8 high-chroma neon/UI accents (`8.9×–34.7×` tighter
  /// recovery at `< 0.12 ms` overhead, neutral on natural photography).
  final bool sparseAc;

  /// Whether to skip pixels with alpha < 128 (recommended for icons/PNGs).
  final bool ignoreTransparent;

  /// Read available progressive JPEG DC refinement scans instead of stopping
  /// at an interleaved first scan with one bit left (Al=1). This can improve
  /// coarse JPEG colors at the cost of an extra scan and a DC grid.
  /// It still uses block averages and does not decode AC details.
  final bool refineProgressiveDc;

  /// Include every pixel in native PNG quantization up to 16 megapixels.
  /// Use this for thin lines and small accents. Larger PNGs keep a sampling
  /// limit to avoid overflowing histogram sums. JPEG decoding is unaffected.
  final bool densePng;

  /// Request full JPEG decoding instead of 8x8 block averages.
  ///
  /// Native full IDCT supports interleaved baseline images. For progressive
  /// images use the async Flutter API, which falls back to the full-size codec.
  /// The native flag also disables the usual PNG sampling up to 16 MP.
  final bool forceFullJpegDecode;

  /// Skip k-means refinement and return initial centroids directly.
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
    this.colorSpace = PaletteColorSpace.din99d,
    this.parallelJpeg = true,
    this.sparseAc = false,
    this.ignoreTransparent = true,
    this.forceFullJpegDecode = false,
    this.refineProgressiveDc = false,
    this.densePng = false,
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
    if (mode == PaletteMode.oklabPca && !wuOnly) {
      flags |= 1 << 4;
      if (colorSpace == PaletteColorSpace.din99d) flags |= 1 << 5;
    }
    if (parallelJpeg && !forceFullJpegDecode && !sparseAc) flags |= 1 << 6;
    if (sparseAc) flags |= 1 << 7;
    if (refineProgressiveDc) flags |= 1 << 8;
    if (densePng) flags |= 1 << 9;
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

/* ================= AmbiL1: 120 Hz Planar NV12 Ambient Video Halo ================= */

/// Number of border lighting zones produced by `AmbiL1Extractor`:
/// `0..9` top (left→right), `10..19` bottom (left→right),
/// `20..25` left (top→bottom), `26..31` right (top→bottom).
const int ambiZoneCount = 32;

/// YUV color matrix for planar NV12 frames.
enum AmbiColorSpace {
  /// SD / JPEG / default ffmpeg limited-range BT.601.
  bt601,

  /// HD / UHD broadcast limited-range BT.709.
  bt709,
}

/// Lookup table mode for `AmbiL1Extractor`.
enum AmbiMode {
  /// 128 KiB direct 16×32×32 LUT (`~88 µs` at 1080p, `1.45 ΔE₀₀`).
  fast128K,

  /// 38.4 KiB pure-integer NEON trilinear 17³ LUT (`~152 µs` at 1080p, `0.44 ΔE₀₀`).
  trilinear38K,
}

/// Detected active-picture crop margins (in pixels) for cinema letterbox
/// (e.g. 2.39:1 / 21:9) or 4:3 pillarbox black bars.
class AmbiCrop {
  final int top;
  final int bottom;
  final int left;
  final int right;

  const AmbiCrop({
    this.top = 0,
    this.bottom = 0,
    this.left = 0,
    this.right = 0,
  });

  bool get hasCrop => top > 0 || bottom > 0 || left > 0 || right > 0;

  @override
  bool operator ==(Object other) =>
      other is AmbiCrop &&
      top == other.top &&
      bottom == other.bottom &&
      left == other.left &&
      right == other.right;

  @override
  int get hashCode => Object.hash(top, bottom, left, right);

  @override
  String toString() =>
      'AmbiCrop(top=$top, bottom=$bottom, left=$left, right=$right)';
}

/// Single ambient lighting zone color in sRGB ARGB and perceptual Oklab.
class AmbiZone {
  /// `0xFFRRGGBB` color ready for Flutter widgets or LED controllers.
  final int argb;
  final double oklabL;
  final double oklabA;
  final double oklabB;

  const AmbiZone({
    required this.argb,
    required this.oklabL,
    required this.oklabA,
    required this.oklabB,
  });

  int get red => (argb >> 16) & 0xFF;
  int get green => (argb >> 8) & 0xFF;
  int get blue => argb & 0xFF;

  @override
  bool operator ==(Object other) => other is AmbiZone && argb == other.argb;

  @override
  int get hashCode => argb.hashCode;

  @override
  String toString() =>
      'AmbiZone(#${argb.toRadixString(16).padLeft(8, '0').toUpperCase()})';
}

/// Perceptual Oklab deadband-EMA temporal smoother with instant (`α = 1.0`)
/// hard scene-cut snapping for flicker-free 120 Hz ambient video halos.
class AmbiSmoother {
  final double deadband;
  final double emaAlpha;
  final double cutThreshold;

  List<AmbiZone>? _prev;

  AmbiSmoother({
    this.deadband = 0.006,
    this.emaAlpha = 0.25,
    this.cutThreshold = 0.08,
  });

  /// Resets smoother state so the next frame snaps immediately.
  void reset() => _prev = null;

  /// Smooths 32 ambient zones in perceptual Oklab space.
  List<AmbiZone> step(List<AmbiZone> zones) {
    if (zones.length != ambiZoneCount) {
      throw ArgumentError(
        'Expected $ambiZoneCount zones, got ${zones.length}.',
      );
    }
    final prev = _prev;
    if (prev == null) {
      final copy = List<AmbiZone>.of(zones, growable: false);
      _prev = copy;
      return List<AmbiZone>.of(copy, growable: false);
    }
    final out = List<AmbiZone>.generate(ambiZoneCount, (i) {
      final cur = zones[i];
      final p = prev[i];
      final dL = cur.oklabL - p.oklabL;
      final da = cur.oklabA - p.oklabA;
      final db = cur.oklabB - p.oklabB;
      final d = math.sqrt(dL * dL + da * da + db * db);
      final double alpha;
      if (d < deadband) {
        alpha = 0.0;
      } else if (d > cutThreshold) {
        alpha = 1.0;
      } else {
        alpha = emaAlpha;
      }
      final nL = p.oklabL + alpha * dL;
      final na = p.oklabA + alpha * da;
      final nb = p.oklabB + alpha * db;
      final z = AmbiZone(
        argb: _oklabToArgbModel(nL, na, nb),
        oklabL: nL,
        oklabA: na,
        oklabB: nb,
      );
      prev[i] = z;
      return z;
    }, growable: false);
    return out;
  }
}

int _linToSrgb8Model(double v) {
  if (v <= 0.0) return 0;
  if (v >= 1.0) return 255;
  final s = v <= 0.0031308 ? 12.92 * v : 1.055 * math.pow(v, 1.0 / 2.4) - 0.055;
  final iv = (s * 255.0 + 0.5).toInt();
  return iv < 0 ? 0 : (iv > 255 ? 255 : iv);
}

int _oklabToArgbModel(double L, double a, double b) {
  final l_ = L + 0.3963377774 * a + 0.2158037573 * b;
  final m_ = L - 0.1055613458 * a - 0.0638541728 * b;
  final s_ = L - 0.0894841775 * a - 1.2914855480 * b;
  final l = l_ * l_ * l_;
  final m = m_ * m_ * m_;
  final s = s_ * s_ * s_;
  final r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s;
  final g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s;
  final bl = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s;
  return 0xFF000000 |
      (_linToSrgb8Model(r) << 16) |
      (_linToSrgb8Model(g) << 8) |
      _linToSrgb8Model(bl);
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

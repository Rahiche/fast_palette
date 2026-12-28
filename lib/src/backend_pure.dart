import 'dart:math' as math;
import 'dart:typed_data';

import 'models.dart';
import 'scoring.dart';

/// Whether this runtime uses the native C99 SIMD FFI backend.
const bool isNativeBackend = false;

/// Exception thrown when an encoded image format is unsupported by the
/// compressed-domain fast path so callers can fall back to platform decoding.
class UnsupportedImageFormatException implements Exception {
  final String message;
  const UnsupportedImageFormatException(this.message);
  @override
  String toString() => 'UnsupportedImageFormatException: $message';
}

const int _histSide = 33;
const int _histMax = 32;
const int _histSize = 33 * 33 * 33;

final Float32List _srgbToLinear = _buildSrgbToLinearLut();

Float32List _buildSrgbToLinearLut() {
  final lut = Float32List(257);
  for (var i = 0; i < 256; i++) {
    final v = i / 255.0;
    lut[i] = v <= 0.04045
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  }
  lut[256] = 1.0;
  return lut;
}

double _srgbFToLinear(double v) {
  if (v <= 0.0) return 0.0;
  if (v >= 255.0) return 1.0;
  final idx = v.toInt();
  final frac = v - idx;
  return _srgbToLinear[idx] +
      frac * (_srgbToLinear[idx + 1] - _srgbToLinear[idx]);
}

double _cbrt(double x) => x <= 0.0 ? 0.0 : math.pow(x, 1.0 / 3.0).toDouble();

int _linearToSrgb8(double v) {
  if (v <= 0.0) return 0;
  if (v >= 1.0) return 255;
  final s = v <= 0.0031308 ? 12.92 * v : 1.055 * math.pow(v, 1.0 / 2.4) - 0.055;
  final iv = (s * 255.0 + 0.5).toInt();
  return iv < 0 ? 0 : (iv > 255 ? 255 : iv);
}

(double, double, double) _srgbToOklab(
  double rSrgb,
  double gSrgb,
  double bSrgb,
) {
  final r = _srgbFToLinear(rSrgb);
  final g = _srgbFToLinear(gSrgb);
  final b = _srgbFToLinear(bSrgb);
  final l = _cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  final m = _cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  final s = _cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  return (
    0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
    1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
    0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
  );
}

int _oklabToArgb(double L, double a, double b) {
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
      (_linearToSrgb8(r) << 16) |
      (_linearToSrgb8(g) << 8) |
      _linearToSrgb8(bl);
}

int _histIdx(int r, int g, int b) => (r * 33 + g) * 33 + b;

class _PureHist {
  final Uint32List wt = Uint32List(_histSize);
  final Uint32List mr = Uint32List(_histSize);
  final Uint32List mg = Uint32List(_histSize);
  final Uint32List mb = Uint32List(_histSize);
  final Float64List m2 = Float64List(_histSize);

  final Map<int, int> exact = {};
  final int exactLimit;
  bool exactOverflow = false;
  int totalPixels = 0;
  int chromaDiff = 0;

  _PureHist(this.exactLimit);

  void addRgb(int r, int g, int b) {
    final idx = _histIdx((r >> 3) + 1, (g >> 3) + 1, (b >> 3) + 1);
    wt[idx]++;
    mr[idx] += r;
    mg[idx] += g;
    mb[idx] += b;
    m2[idx] += (r * r + g * g + b * b).toDouble();
    totalPixels++;
    chromaDiff |= (r ^ g) | (g ^ b);
    if (!exactOverflow) {
      final key = 0xFF000000 | (r << 16) | (g << 8) | b;
      final prev = exact[key];
      if (prev != null) {
        exact[key] = prev + 1;
      } else if (exact.length < exactLimit) {
        exact[key] = 1;
      } else {
        exactOverflow = true;
      }
    }
  }
}

class _Box {
  int r0 = 0, r1 = 0, g0 = 0, g1 = 0, b0 = 0, b1 = 0, vol = 0;
}

int _volU32(_Box c, Uint32List m) =>
    m[_histIdx(c.r1, c.g1, c.b1)] -
    m[_histIdx(c.r1, c.g1, c.b0)] -
    m[_histIdx(c.r1, c.g0, c.b1)] +
    m[_histIdx(c.r1, c.g0, c.b0)] -
    m[_histIdx(c.r0, c.g1, c.b1)] +
    m[_histIdx(c.r0, c.g1, c.b0)] +
    m[_histIdx(c.r0, c.g0, c.b1)] -
    m[_histIdx(c.r0, c.g0, c.b0)];

double _volF64(_Box c, Float64List m) =>
    m[_histIdx(c.r1, c.g1, c.b1)] -
    m[_histIdx(c.r1, c.g1, c.b0)] -
    m[_histIdx(c.r1, c.g0, c.b1)] +
    m[_histIdx(c.r1, c.g0, c.b0)] -
    m[_histIdx(c.r0, c.g1, c.b1)] +
    m[_histIdx(c.r0, c.g1, c.b0)] +
    m[_histIdx(c.r0, c.g0, c.b1)] -
    m[_histIdx(c.r0, c.g0, c.b0)];

int _bottom(_Box c, int dir, Uint32List m) {
  if (dir == 0) {
    return -m[_histIdx(c.r0, c.g1, c.b1)] +
        m[_histIdx(c.r0, c.g1, c.b0)] +
        m[_histIdx(c.r0, c.g0, c.b1)] -
        m[_histIdx(c.r0, c.g0, c.b0)];
  }
  if (dir == 1) {
    return -m[_histIdx(c.r1, c.g0, c.b1)] +
        m[_histIdx(c.r1, c.g0, c.b0)] +
        m[_histIdx(c.r0, c.g0, c.b1)] -
        m[_histIdx(c.r0, c.g0, c.b0)];
  }
  return -m[_histIdx(c.r1, c.g1, c.b0)] +
      m[_histIdx(c.r1, c.g0, c.b0)] +
      m[_histIdx(c.r0, c.g1, c.b0)] -
      m[_histIdx(c.r0, c.g0, c.b0)];
}

int _top(_Box c, int dir, int pos, Uint32List m) {
  if (dir == 0) {
    return m[_histIdx(pos, c.g1, c.b1)] -
        m[_histIdx(pos, c.g1, c.b0)] -
        m[_histIdx(pos, c.g0, c.b1)] +
        m[_histIdx(pos, c.g0, c.b0)];
  }
  if (dir == 1) {
    return m[_histIdx(c.r1, pos, c.b1)] -
        m[_histIdx(c.r1, pos, c.b0)] -
        m[_histIdx(c.r0, pos, c.b1)] +
        m[_histIdx(c.r0, pos, c.b0)];
  }
  return m[_histIdx(c.r1, c.g1, pos)] -
      m[_histIdx(c.r1, c.g0, pos)] -
      m[_histIdx(c.r0, c.g1, pos)] +
      m[_histIdx(c.r0, c.g0, pos)];
}

PaletteResult _quantizeHistPure(
  _PureHist h,
  int width,
  int height,
  PaletteOptions options,
) {
  final maxColors = options.maxColors.clamp(1, 256);
  if (h.totalPixels == 0) {
    return buildPaletteResult(
      const [],
      PaletteImageInfo(
        width: width,
        height: height,
        sampledPixels: 0,
        uniqueBins: 0,
        format: PaletteDecodeFormat.raw,
        isGrayscale: false,
        isExact: false,
        kmeansIterations: 0,
        usedNativeBackend: false,
      ),
    );
  }

  // Exact fast path
  if (!h.exactOverflow && h.exact.length <= maxColors) {
    final inv = 1.0 / h.totalPixels;
    final list = h.exact.entries.map((e) {
      final argb = e.key;
      final (L, a, b) = _srgbToOklab(
        ((argb >> 16) & 0xFF).toDouble(),
        ((argb >> 8) & 0xFF).toDouble(),
        (argb & 0xFF).toDouble(),
      );
      return PaletteColor(
        argb: argb,
        population: e.value,
        percentage: e.value * inv,
        oklabL: L,
        oklabA: a,
        oklabB: b,
        oklabChroma: math.sqrt(a * a + b * b),
      );
    }).toList();
    list.sort((a, b) => b.population.compareTo(a.population));
    return buildPaletteResult(
      list,
      PaletteImageInfo(
        width: width,
        height: height,
        sampledPixels: h.totalPixels,
        uniqueBins: list.length,
        format: PaletteDecodeFormat.raw,
        isGrayscale: h.chromaDiff == 0,
        isExact: true,
        kmeansIterations: 0,
        usedNativeBackend: false,
      ),
    );
  }

  // Default L1-Oklab-PCA mode (with automatic high-K grayscale & narrow-gamut fallback to 5-bit Wu)
  if (options.mode == PaletteMode.oklabPca &&
      !options.wuOnly &&
      !(h.chromaDiff == 0 && maxColors > 16)) {
    final pcaRes = _quantizeOklabPcaPure(
      h,
      width,
      height,
      maxColors,
      options.wuOnly,
    );
    if (pcaRes != null) return pcaRes;
  }

  var m = 0;
  for (var r = 1; r < _histSide; r++) {
    for (var g = 1; g < _histSide; g++) {
      final base = _histIdx(r, g, 0);
      for (var b = 1; b < _histSide; b++) {
        if (h.wt[base + b] != 0) m++;
      }
    }
  }

  final pL = Float32List(m);
  final pa = Float32List(m);
  final pb = Float32List(m);
  final pw = Uint32List(m);
  var idxM = 0;
  for (var r = 1; r < _histSide; r++) {
    for (var g = 1; g < _histSide; g++) {
      final base = _histIdx(r, g, 0);
      for (var b = 1; b < _histSide; b++) {
        final idx = base + b;
        final w = h.wt[idx];
        if (w == 0) continue;
        final invW = 1.0 / w;
        final (L, a, ob) = _srgbToOklab(
          h.mr[idx] * invW,
          h.mg[idx] * invW,
          h.mb[idx] * invW,
        );
        pL[idxM] = L;
        pa[idxM] = a;
        pb[idxM] = ob;
        pw[idxM] = w;
        idxM++;
      }
    }
  }

  if (m <= maxColors) {
    return _emitPure(
      pL,
      pa,
      pb,
      pw,
      m,
      width,
      height,
      h.totalPixels,
      m,
      h.chromaDiff == 0,
      0,
    );
  }

  // Compute Wu 3D cumulative moments
  final areaW = Uint32List(_histSide);
  final areaR = Uint32List(_histSide);
  final areaG = Uint32List(_histSide);
  final areaB = Uint32List(_histSide);
  final area2 = Float64List(_histSide);

  for (var r = 1; r < _histSide; r++) {
    areaW.fillRange(0, _histSide, 0);
    areaR.fillRange(0, _histSide, 0);
    areaG.fillRange(0, _histSide, 0);
    areaB.fillRange(0, _histSide, 0);
    area2.fillRange(0, _histSide, 0.0);
    for (var g = 1; g < _histSide; g++) {
      var lw = 0, lr = 0, lg = 0, lb = 0;
      var l2 = 0.0;
      final base = _histIdx(r, g, 0);
      final prev = _histIdx(r - 1, g, 0);
      for (var b = 1; b < _histSide; b++) {
        final idx = base + b;
        final pidx = prev + b;
        lw += h.wt[idx];
        lr += h.mr[idx];
        lg += h.mg[idx];
        lb += h.mb[idx];
        l2 += h.m2[idx];
        areaW[b] += lw;
        areaR[b] += lr;
        areaG[b] += lg;
        areaB[b] += lb;
        area2[b] += l2;
        h.wt[idx] = h.wt[pidx] + areaW[b];
        h.mr[idx] = h.mr[pidx] + areaR[b];
        h.mg[idx] = h.mg[pidx] + areaG[b];
        h.mb[idx] = h.mb[pidx] + areaB[b];
        h.m2[idx] = h.m2[pidx] + area2[b];
      }
    }
  }

  double variance(_Box c) {
    final w = _volU32(c, h.wt);
    if (w <= 0) return 0.0;
    final dr = _volU32(c, h.mr).toDouble();
    final dg = _volU32(c, h.mg).toDouble();
    final db = _volU32(c, h.mb).toDouble();
    return _volF64(c, h.m2) - (dr * dr + dg * dg + db * db) / w;
  }

  (double, int) maximize(
    _Box c,
    int dir,
    int first,
    int last,
    int wr,
    int wg,
    int wb,
    int ww,
  ) {
    final br = _bottom(c, dir, h.mr);
    final bg = _bottom(c, dir, h.mg);
    final bb = _bottom(c, dir, h.mb);
    final bw = _bottom(c, dir, h.wt);
    var maxV = 0.0;
    var cut = -1;
    for (var i = first; i < last; i++) {
      final hr = br + _top(c, dir, i, h.mr);
      final hg = bg + _top(c, dir, i, h.mg);
      final hb = bb + _top(c, dir, i, h.mb);
      final hw = bw + _top(c, dir, i, h.wt);
      if (hw <= 0) continue;
      final rw = ww - hw;
      if (rw <= 0) continue;
      final t1 = (hr * hr + hg * hg + hb * hb) / hw;
      final rr = wr - hr, rg = wg - hg, rb = wb - hb;
      final t = t1 + (rr * rr + rg * rg + rb * rb) / rw;
      if (t > maxV) {
        maxV = t;
        cut = i;
      }
    }
    return (maxV, cut);
  }

  bool cutBox(_Box one, _Box two) {
    final wr = _volU32(one, h.mr);
    final wg = _volU32(one, h.mg);
    final wb = _volU32(one, h.mb);
    final ww = _volU32(one, h.wt);
    final (mr, cr) = maximize(one, 0, one.r0 + 1, one.r1, wr, wg, wb, ww);
    final (mg, cg) = maximize(one, 1, one.g0 + 1, one.g1, wr, wg, wb, ww);
    final (mb, cb) = maximize(one, 2, one.b0 + 1, one.b1, wr, wg, wb, ww);
    int dir;
    if (mr >= mg && mr >= mb) {
      if (cr < 0) return false;
      dir = 0;
    } else if (mg >= mr && mg >= mb) {
      if (cg < 0) return false;
      dir = 1;
    } else {
      if (cb < 0) return false;
      dir = 2;
    }
    two.r1 = one.r1;
    two.g1 = one.g1;
    two.b1 = one.b1;
    if (dir == 0) {
      one.r1 = cr;
      two.r0 = cr;
      two.g0 = one.g0;
      two.b0 = one.b0;
    } else if (dir == 1) {
      one.g1 = cg;
      two.r0 = one.r0;
      two.g0 = cg;
      two.b0 = one.b0;
    } else {
      one.b1 = cb;
      two.r0 = one.r0;
      two.g0 = one.g0;
      two.b0 = cb;
    }
    one.vol = (one.r1 - one.r0) * (one.g1 - one.g0) * (one.b1 - one.b0);
    two.vol = (two.r1 - two.r0) * (two.g1 - two.g0) * (two.b1 - two.b0);
    return true;
  }

  final cubes = List<_Box>.generate(maxColors, (_) => _Box());
  final vv = Float64List(maxColors);
  cubes[0]
    ..r1 = _histMax
    ..g1 = _histMax
    ..b1 = _histMax
    ..vol = _histMax * _histMax * _histMax;
  vv[0] = variance(cubes[0]);

  var next = 0;
  var boxCount = maxColors;
  for (var i = 1; i < maxColors; i++) {
    if (cutBox(cubes[next], cubes[i])) {
      vv[next] = cubes[next].vol > 1 ? variance(cubes[next]) : 0.0;
      vv[i] = cubes[i].vol > 1 ? variance(cubes[i]) : 0.0;
    } else {
      vv[next] = 0.0;
      i--;
    }
    next = 0;
    var best = vv[0];
    for (var j = 1; j <= i; j++) {
      if (vv[j] > best) {
        best = vv[j];
        next = j;
      }
    }
    if (best <= 0.0) {
      boxCount = i + 1;
      break;
    }
  }

  final cL = Float32List(boxCount);
  final ca = Float32List(boxCount);
  final cb = Float32List(boxCount);
  final pop = Uint32List(boxCount);
  var k = 0;
  for (var i = 0; i < boxCount; i++) {
    final w = _volU32(cubes[i], h.wt);
    if (w <= 0) continue;
    final invW = 1.0 / w;
    final (L, a, ob) = _srgbToOklab(
      _volU32(cubes[i], h.mr) * invW,
      _volU32(cubes[i], h.mg) * invW,
      _volU32(cubes[i], h.mb) * invW,
    );
    cL[k] = L;
    ca[k] = a;
    cb[k] = ob;
    pop[k] = w;
    k++;
  }

  if (options.wuOnly || k == 0) {
    return _emitPure(
      cL,
      ca,
      cb,
      pop,
      k,
      width,
      height,
      h.totalPixels,
      m,
      h.chromaDiff == 0,
      0,
    );
  }

  // Hamerly TIE-Accelerated Jancey K-Means in Oklab (flat typed lists, zero boxing)
  final assign = Uint16List(m);
  final sumL = Float64List(k);
  final suma = Float64List(k);
  final sumb = Float64List(k);
  final s2 = Float32List(k);

  var useJancey = !options.usePureLloyd;
  var prevSse = double.infinity;
  var itersRun = 0;
  var lastOverrelaxed = false;
  const maxIters = 12;

  for (var iter = 0; iter < maxIters; iter++) {
    itersRun = iter + 1;
    var moved = 0;
    var curSse = 0.0;
    sumL.fillRange(0, k, 0.0);
    suma.fillRange(0, k, 0.0);
    sumb.fillRange(0, k, 0.0);
    pop.fillRange(0, k, 0);

    if (iter == 0 || k <= 16) {
      for (var i = 0; i < m; i++) {
        final L = pL[i], a = pa[i], b = pb[i];
        var bestK = 0;
        var bestD2 = 1e30;
        for (var j = 0; j < k; j++) {
          final dL = L - cL[j], da = a - ca[j], db = b - cb[j];
          final d2 = dL * dL + da * da + db * db;
          if (d2 < bestD2) {
            bestD2 = d2;
            bestK = j;
          }
        }
        if (iter == 0 || assign[i] != bestK) {
          assign[i] = bestK;
          moved++;
        }
        final w = pw[i];
        curSse += bestD2 * w;
        sumL[bestK] += L * w;
        suma[bestK] += a * w;
        sumb[bestK] += b * w;
        pop[bestK] += w;
      }
    } else {
      s2.fillRange(0, k, 1e30);
      for (var ai = 0; ai < k; ai++) {
        if (cL[ai] > 1e5) continue;
        final aL = cL[ai], aA = ca[ai], aB = cb[ai];
        var minA = s2[ai];
        for (var bi = ai + 1; bi < k; bi++) {
          if (cL[bi] > 1e5) continue;
          final dL = aL - cL[bi], da = aA - ca[bi], db = aB - cb[bi];
          final d2 = dL * dL + da * da + db * db;
          if (d2 < minA) minA = d2;
          if (d2 < s2[bi]) s2[bi] = d2;
        }
        s2[ai] = minA;
      }

      for (var i = 0; i < m; i++) {
        final L = pL[i], a = pa[i], b = pb[i];
        final prevK = assign[i];
        final dL0 = L - cL[prevK], da0 = a - ca[prevK], db0 = b - cb[prevK];
        var bestD2 = dL0 * dL0 + da0 * da0 + db0 * db0;
        var bestK = prevK;
        if (4.0 * bestD2 > s2[prevK]) {
          for (var j = 0; j < k; j++) {
            final dL = L - cL[j], da = a - ca[j], db = b - cb[j];
            final d2 = dL * dL + da * da + db * db;
            if (d2 < bestD2) {
              bestD2 = d2;
              bestK = j;
            }
          }
          if (bestK != prevK) {
            assign[i] = bestK;
            moved++;
          }
        }
        final w = pw[i];
        curSse += bestD2 * w;
        sumL[bestK] += L * w;
        suma[bestK] += a * w;
        sumb[bestK] += b * w;
        pop[bestK] += w;
      }
    }

    if (moved == 0 && iter > 0) {
      if (lastOverrelaxed) {
        for (var j = 0; j < k; j++) {
          if (pop[j] > 0) {
            final inv = 1.0 / pop[j];
            cL[j] = sumL[j] * inv;
            ca[j] = suma[j] * inv;
            cb[j] = sumb[j] * inv;
          }
        }
      }
      break;
    }

    if (useJancey && iter > 1 && curSse > prevSse * 1.0005) {
      useJancey = false;
    }
    prevSse = curSse;

    final alpha = (useJancey && iter + 2 < maxIters)
        ? 1.55 - 0.45 * (iter / (maxIters - 2))
        : 1.0;
    lastOverrelaxed = alpha > 1.0;

    for (var j = 0; j < k; j++) {
      if (pop[j] == 0) {
        cL[j] = 1e10;
        ca[j] = 1e10;
        cb[j] = 1e10;
        continue;
      }
      final inv = 1.0 / pop[j];
      final meanL = sumL[j] * inv;
      final meana = suma[j] * inv;
      final meanb = sumb[j] * inv;
      if (alpha > 1.0) {
        cL[j] = (cL[j] + alpha * (meanL - cL[j])).clamp(0.0, 1.0);
        ca[j] = ca[j] + alpha * (meana - ca[j]);
        cb[j] = cb[j] + alpha * (meanb - cb[j]);
      } else {
        cL[j] = meanL;
        ca[j] = meana;
        cb[j] = meanb;
      }
    }
  }

  return _emitPure(
    cL,
    ca,
    cb,
    pop,
    k,
    width,
    height,
    h.totalPixels,
    m,
    h.chromaDiff == 0,
    itersRun,
  );
}

PaletteResult? _quantizeOklabPcaPure(
  _PureHist h,
  int width,
  int height,
  int maxColors,
  bool skipPolish,
) {
  final w4 = Uint32List(4096);
  final r4 = Uint32List(4096);
  final g4 = Uint32List(4096);
  final b4 = Uint32List(4096);

  for (var r = 1; r < _histSide; r++) {
    final ri = (r - 1) >> 1;
    for (var g = 1; g < _histSide; g++) {
      final gi = (g - 1) >> 1;
      final base = _histIdx(r, g, 0);
      for (var b = 1; b < _histSide; b++) {
        final wt = h.wt[base + b];
        if (wt == 0) continue;
        final idx4 = (ri << 8) | (gi << 4) | ((b - 1) >> 1);
        w4[idx4] += wt;
        r4[idx4] += h.mr[base + b];
        g4[idx4] += h.mg[base + b];
        b4[idx4] += h.mb[base + b];
      }
    }
  }

  var m = 0;
  for (var i = 0; i < 4096; i++) {
    if (w4[i] != 0) m++;
  }
  // Narrow-gamut guard: fall back to 5-bit Wu when > maxColors distinct colors collapse into < maxColors 4-bit bins
  if (h.exactOverflow && m < maxColors) {
    return null;
  }
  final pL = Float32List(m);
  final pa = Float32List(m);
  final pb = Float32List(m);
  final pw = Uint32List(m);
  var cur = 0;
  for (var i = 0; i < 4096; i++) {
    final wt = w4[i];
    if (wt == 0) continue;
    final inv = 1.0 / wt;
    final (L, a, ob) = _srgbToOklab(r4[i] * inv, g4[i] * inv, b4[i] * inv);
    pL[cur] = L;
    pa[cur] = a;
    pb[cur] = ob;
    pw[cur] = wt;
    cur++;
  }

  if (m <= maxColors) {
    return _emitPure(
      pL,
      pa,
      pb,
      pw,
      m,
      width,
      height,
      h.totalPixels,
      m,
      h.chromaDiff == 0,
      0,
    );
  }

  // Oblique Oklab Principal-Component Bipartitioning
  final bStart = Int32List(maxColors);
  final bCount = Int32List(maxColors);
  final bSse = Float64List(maxColors);
  final bML = Float32List(maxColors);
  final bMA = Float32List(maxColors);
  final bMB = Float32List(maxColors);
  final bVL = Float32List(maxColors);
  final bVA = Float32List(maxColors);
  final bVB = Float32List(maxColors);
  final pop = Uint32List(maxColors);

  void computeBox(int bi) {
    final s = bStart[bi], n = bCount[bi];
    var sL = 0.0, sa = 0.0, sb = 0.0, sw = 0.0;
    for (var i = s; i < s + n; i++) {
      final w = pw[i].toDouble();
      sw += w;
      sL += pL[i] * w;
      sa += pa[i] * w;
      sb += pb[i] * w;
    }
    pop[bi] = sw.toInt();
    if (sw <= 0 || n <= 1) {
      bML[bi] = n > 0 ? pL[s] : 0;
      bMA[bi] = n > 0 ? pa[s] : 0;
      bMB[bi] = n > 0 ? pb[s] : 0;
      bSse[bi] = 0;
      bVL[bi] = 1;
      bVA[bi] = 0;
      bVB[bi] = 0;
      return;
    }
    final mL = sL / sw, ma = sa / sw, mb = sb / sw;
    bML[bi] = mL;
    bMA[bi] = ma;
    bMB[bi] = mb;
    var c00 = 0.0, c01 = 0.0, c02 = 0.0, c11 = 0.0, c12 = 0.0, c22 = 0.0;
    for (var i = s; i < s + n; i++) {
      final w = pw[i].toDouble();
      final dL = pL[i] - mL, da = pa[i] - ma, db = pb[i] - mb;
      c00 += w * dL * dL;
      c01 += w * dL * da;
      c02 += w * dL * db;
      c11 += w * da * da;
      c12 += w * da * db;
      c22 += w * db * db;
    }
    bSse[bi] = c00 + c11 + c22;
    var v0 = (c00 >= c11 && c00 >= c22) ? 1.0 : 0.3;
    var v1 = (c11 > c00 && c11 >= c22) ? 1.0 : 0.3;
    var v2 = (c22 > c00 && c22 > c11) ? 1.0 : 0.3;
    for (var it = 0; it < 6; it++) {
      final n0 = c00 * v0 + c01 * v1 + c02 * v2;
      final n1 = c01 * v0 + c11 * v1 + c12 * v2;
      final n2 = c02 * v0 + c12 * v1 + c22 * v2;
      final norm = math.sqrt(n0 * n0 + n1 * n1 + n2 * n2);
      if (norm < 1e-15) break;
      v0 = n0 / norm;
      v1 = n1 / norm;
      v2 = n2 / norm;
    }
    bVL[bi] = v0;
    bVA[bi] = v1;
    bVB[bi] = v2;
  }

  var k = 1;
  bStart[0] = 0;
  bCount[0] = m;
  computeBox(0);

  while (k < maxColors) {
    var best = -1;
    var bestSse = 0.0;
    for (var i = 0; i < k; i++) {
      if (bCount[i] > 1 && bSse[i] > bestSse) {
        bestSse = bSse[i];
        best = i;
      }
    }
    if (best < 0) break;
    final lo = bStart[best], hi = lo + bCount[best];
    final mL = bML[best], ma = bMA[best], mb = bMB[best];
    final vL = bVL[best], va = bVA[best], vb = bVB[best];
    var mid = lo;
    for (var i = lo; i < hi; i++) {
      if ((pL[i] - mL) * vL + (pa[i] - ma) * va + (pb[i] - mb) * vb < 0.0) {
        final tL = pL[mid], ta = pa[mid], tb = pb[mid], tw = pw[mid];
        pL[mid] = pL[i];
        pa[mid] = pa[i];
        pb[mid] = pb[i];
        pw[mid] = pw[i];
        pL[i] = tL;
        pa[i] = ta;
        pb[i] = tb;
        pw[i] = tw;
        mid++;
      }
    }
    if (mid == lo || mid == hi) {
      bSse[best] = 0.0;
      continue;
    }
    bStart[k] = mid;
    bCount[k] = hi - mid;
    bCount[best] = mid - lo;
    computeBox(best);
    computeBox(k);
    k++;
  }

  final cL = Float32List.sublistView(bML, 0, k);
  final ca = Float32List.sublistView(bMA, 0, k);
  final cb = Float32List.sublistView(bMB, 0, k);
  final polish = skipPolish ? 0 : 3;
  final sumL = Float64List(k), suma = Float64List(k), sumb = Float64List(k);
  for (var it = 0; it < polish; it++) {
    sumL.fillRange(0, k, 0.0);
    suma.fillRange(0, k, 0.0);
    sumb.fillRange(0, k, 0.0);
    pop.fillRange(0, k, 0);
    for (var i = 0; i < m; i++) {
      final L = pL[i], a = pa[i], b = pb[i];
      var bestK = 0, bestD2 = 1e30;
      for (var j = 0; j < k; j++) {
        final dL = L - cL[j], da = a - ca[j], db = b - cb[j];
        final d2 = dL * dL + da * da + db * db;
        if (d2 < bestD2) {
          bestD2 = d2;
          bestK = j;
        }
      }
      final w = pw[i];
      sumL[bestK] += L * w;
      suma[bestK] += a * w;
      sumb[bestK] += b * w;
      pop[bestK] += w;
    }
    final alpha = (it + 1 < polish) ? 1.4 : 1.0;
    for (var j = 0; j < k; j++) {
      if (pop[j] == 0) {
        cL[j] = ca[j] = cb[j] = 1e10;
        continue;
      }
      final inv = 1.0 / pop[j];
      final mL = sumL[j] * inv, ma = suma[j] * inv, mb = sumb[j] * inv;
      cL[j] = (cL[j] + alpha * (mL - cL[j])).clamp(0.0, 1.0);
      ca[j] = ca[j] + alpha * (ma - ca[j]);
      cb[j] = cb[j] + alpha * (mb - cb[j]);
    }
  }

  return _emitPure(
    cL,
    ca,
    cb,
    pop,
    k,
    width,
    height,
    h.totalPixels,
    m,
    h.chromaDiff == 0,
    polish,
  );
}

PaletteResult _emitPure(
  Float32List cL,
  Float32List ca,
  Float32List cb,
  Uint32List pop,
  int k,
  int width,
  int height,
  int sampledPixels,
  int uniqueBins,
  bool isGrayscale,
  int iters,
) {
  final merged = <int, int>{};
  var totalPop = 0;
  for (var i = 0; i < k; i++) {
    if (pop[i] == 0) continue;
    final argb = _oklabToArgb(cL[i], ca[i], cb[i]);
    merged[argb] = (merged[argb] ?? 0) + pop[i];
    totalPop += pop[i];
  }
  final invTotal = totalPop > 0 ? 1.0 / totalPop : 0.0;
  final colors = merged.entries.map((e) {
    final argb = e.key;
    final (L, a, b) = _srgbToOklab(
      ((argb >> 16) & 0xFF).toDouble(),
      ((argb >> 8) & 0xFF).toDouble(),
      (argb & 0xFF).toDouble(),
    );
    return PaletteColor(
      argb: argb,
      population: e.value,
      percentage: e.value * invTotal,
      oklabL: L,
      oklabA: a,
      oklabB: b,
      oklabChroma: math.sqrt(a * a + b * b),
    );
  }).toList();
  colors.sort((a, b) {
    final cmp = b.population.compareTo(a.population);
    return cmp != 0 ? cmp : b.argb.compareTo(a.argb);
  });

  return buildPaletteResult(
    colors,
    PaletteImageInfo(
      width: width,
      height: height,
      sampledPixels: sampledPixels,
      uniqueBins: uniqueBins,
      format: PaletteDecodeFormat.raw,
      isGrayscale: isGrayscale,
      isExact: false,
      kmeansIterations: iters,
      usedNativeBackend: false,
    ),
  );
}

PaletteResult quantizeRgbaBackend(
  Uint8List rgba,
  int width,
  int height,
  PaletteOptions options,
) {
  final pixelCount = width * height;
  if (width <= 0 || height <= 0 || rgba.length < pixelCount * 4) {
    throw ArgumentError('Invalid RGBA buffer dimensions.');
  }
  final h = _PureHist(options.maxColors);
  final stride = pixelCount > 16000000 ? 1 + pixelCount ~/ 16000000 : 1;
  final byteStride = stride * 4;
  final totalBytes = pixelCount * 4;
  if (options.ignoreTransparent) {
    for (var i = 0; i < totalBytes; i += byteStride) {
      if (rgba[i + 3] < 128) continue;
      h.addRgb(rgba[i], rgba[i + 1], rgba[i + 2]);
    }
  } else {
    for (var i = 0; i < totalBytes; i += byteStride) {
      h.addRgb(rgba[i], rgba[i + 1], rgba[i + 2]);
    }
  }
  return _quantizeHistPure(h, width, height, options);
}

PaletteResult quantizeBgraBackend(
  Uint8List bgra,
  int width,
  int height,
  PaletteOptions options,
) {
  final pixelCount = width * height;
  if (width <= 0 || height <= 0 || bgra.length < pixelCount * 4) {
    throw ArgumentError('Invalid BGRA buffer dimensions.');
  }
  final h = _PureHist(options.maxColors);
  final stride = pixelCount > 16000000 ? 1 + pixelCount ~/ 16000000 : 1;
  final byteStride = stride * 4;
  final totalBytes = pixelCount * 4;
  if (options.ignoreTransparent) {
    for (var i = 0; i < totalBytes; i += byteStride) {
      if (bgra[i + 3] < 128) continue;
      h.addRgb(bgra[i + 2], bgra[i + 1], bgra[i]);
    }
  } else {
    for (var i = 0; i < totalBytes; i += byteStride) {
      h.addRgb(bgra[i + 2], bgra[i + 1], bgra[i]);
    }
  }
  return _quantizeHistPure(h, width, height, options);
}

PaletteResult quantizeRgbBackend(
  Uint8List rgb,
  int width,
  int height,
  PaletteOptions options,
) {
  final pixelCount = width * height;
  if (width <= 0 || height <= 0 || rgb.length < pixelCount * 3) {
    throw ArgumentError('Invalid RGB buffer dimensions.');
  }
  final h = _PureHist(options.maxColors);
  final stride = pixelCount > 16000000 ? 1 + pixelCount ~/ 16000000 : 1;
  final byteStride = stride * 3;
  final totalBytes = pixelCount * 3;
  for (var i = 0; i < totalBytes; i += byteStride) {
    h.addRgb(rgb[i], rgb[i + 1], rgb[i + 2]);
  }
  return _quantizeHistPure(h, width, height, options);
}

PaletteResult quantizeArgbBackend(Uint32List argb, PaletteOptions options) {
  final pixelCount = argb.length;
  if (pixelCount == 0) {
    throw ArgumentError('Empty ARGB pixel list.');
  }
  final h = _PureHist(options.maxColors);
  final stride = pixelCount > 16000000 ? 1 + pixelCount ~/ 16000000 : 1;
  if (options.ignoreTransparent) {
    for (var i = 0; i < pixelCount; i += stride) {
      final px = argb[i];
      if ((px >> 24) < 128) continue;
      h.addRgb((px >> 16) & 0xFF, (px >> 8) & 0xFF, px & 0xFF);
    }
  } else {
    for (var i = 0; i < pixelCount; i += stride) {
      final px = argb[i];
      h.addRgb((px >> 16) & 0xFF, (px >> 8) & 0xFF, px & 0xFF);
    }
  }
  return _quantizeHistPure(h, pixelCount, 1, options);
}

PaletteResult quantizeEncodedBackend(
  Uint8List encodedBytes,
  PaletteOptions options,
) {
  throw const UnsupportedImageFormatException(
    'Compressed-domain native decoding is unavailable on Web; use Flutter image codec fallback.',
  );
}

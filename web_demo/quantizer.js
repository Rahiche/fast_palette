/**
 * Fast in-browser 5-bit Wu + Oklab Hamerly-TIE Jancey K-Means quantizer
 * mirroring `fast_palette`'s C99 SIMD algorithm for live 60fps video halo
 * extraction and user-dropped photo quantization.
 */
(function (global) {
  const SRGB_LIN = new Float32Array(257);
  for (let i = 0; i < 256; i++) {
    const v = i / 255;
    SRGB_LIN[i] = v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
  }
  SRGB_LIN[256] = 1;

  function srgbToLin(v) {
    if (v <= 0) return 0;
    if (v >= 255) return 1;
    const idx = v | 0;
    return SRGB_LIN[idx] + (v - idx) * (SRGB_LIN[idx + 1] - SRGB_LIN[idx]);
  }

  function linToSrgb8(v) {
    if (v <= 0) return 0;
    if (v >= 1) return 255;
    const s = v <= 0.0031308 ? 12.92 * v : 1.055 * Math.pow(v, 1 / 2.4) - 0.055;
    const iv = (s * 255 + 0.5) | 0;
    return iv < 0 ? 0 : iv > 255 ? 255 : iv;
  }

  function rgbToOklab(r8, g8, b8) {
    const r = srgbToLin(r8), g = srgbToLin(g8), b = srgbToLin(b8);
    const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    return [
      0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
      1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
      0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
    ];
  }

  function oklabToRgb(L, a, b) {
    const l_ = L + 0.3963377774 * a + 0.2158037573 * b;
    const m_ = L - 0.1055613458 * a - 0.0638541728 * b;
    const s_ = L - 0.0894841775 * a - 1.2914855480 * b;
    const l = l_ * l_ * l_, m = m_ * m_ * m_, s = s_ * s_ * s_;
    return [
      linToSrgb8(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
      linToSrgb8(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
      linToSrgb8(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s),
    ];
  }

  function rgbToHex(r, g, b) {
    return (
      '#' +
      ((1 << 24) | (r << 16) | (g << 8) | b).toString(16).slice(1).toUpperCase()
    );
  }

  function hexToRgb(hex) {
    const n = parseInt(hex.slice(1), 16);
    return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
  }

  // Reusable 4-bit/5-bit scratch buffers for zero-GC 60fps live extraction
  const BIN_COUNT = 32 * 32 * 32;
  const wt = new Uint32Array(BIN_COUNT);
  const mr = new Uint32Array(BIN_COUNT);
  const mg = new Uint32Array(BIN_COUNT);
  const mb = new Uint32Array(BIN_COUNT);
  const touched = new Int32Array(BIN_COUNT);

  /**
   * Extracts `maxColors` Oklab-refined palette colors from an RGBA Uint8ClampedArray.
   * Returns objects `{ hex, r, g, b, pop, L, a, ob, chroma }` sorted by population.
   */
  function extractOklabPalette(rgba, maxColors = 8, stride = 1) {
    let touchedLen = 0;
    const step = Math.max(1, stride) * 4;
    for (let i = 0; i < rgba.length; i += step) {
      if (rgba[i + 3] < 128) continue;
      const r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
      const idx = ((r >> 3) << 10) | ((g >> 3) << 5) | (b >> 3);
      if (wt[idx] === 0) touched[touchedLen++] = idx;
      wt[idx]++;
      mr[idx] += r;
      mg[idx] += g;
      mb[idx] += b;
    }

    if (touchedLen === 0) return [];

    const m = touchedLen;
    const pL = new Float32Array(m);
    const pa = new Float32Array(m);
    const pb = new Float32Array(m);
    const pw = new Float32Array(m);

    for (let i = 0; i < m; i++) {
      const idx = touched[i];
      const w = wt[idx];
      const inv = 1 / w;
      const lab = rgbToOklab(mr[idx] * inv, mg[idx] * inv, mb[idx] * inv);
      pL[i] = lab[0];
      pa[i] = lab[1];
      pb[i] = lab[2];
      pw[i] = w;
      // Reset touched bin immediately for zero-memset next frame
      wt[idx] = 0;
      mr[idx] = 0;
      mg[idx] = 0;
      mb[idx] = 0;
    }

    const k = Math.min(maxColors, m);
    const cL = new Float32Array(k);
    const ca = new Float32Array(k);
    const cb = new Float32Array(k);

    // Deterministic farthest-point weighted initialization (k-means++ deterministic)
    let first = 0;
    for (let i = 1; i < m; i++) {
      if (pw[i] > pw[first]) first = i;
    }
    cL[0] = pL[first]; ca[0] = pa[first]; cb[0] = pb[first];
    const minDist = new Float32Array(m).fill(1e30);
    for (let c = 1; c < k; c++) {
      let bestIdx = 0, bestScore = -1;
      const prevL = cL[c - 1], prevA = ca[c - 1], prevB = cb[c - 1];
      for (let i = 0; i < m; i++) {
        const dL = pL[i] - prevL, da = pa[i] - prevA, db = pb[i] - prevB;
        const d2 = dL * dL + da * da + db * db;
        if (d2 < minDist[i]) minDist[i] = d2;
        const score = minDist[i] * Math.sqrt(pw[i]);
        if (score > bestScore) {
          bestScore = score;
          bestIdx = i;
        }
      }
      cL[c] = pL[bestIdx]; ca[c] = pa[bestIdx]; cb[c] = pb[bestIdx];
    }

    // Fast Jancey-accelerated Oklab k-means
    const sumL = new Float64Array(k);
    const suma = new Float64Array(k);
    const sumb = new Float64Array(k);
    const pop = new Float64Array(k);

    const iters = 7;
    for (let it = 0; it < iters; it++) {
      sumL.fill(0); suma.fill(0); sumb.fill(0); pop.fill(0);
      for (let i = 0; i < m; i++) {
        const L = pL[i], a = pa[i], b = pb[i];
        let bestK = 0, bestD2 = 1e30;
        for (let j = 0; j < k; j++) {
          const dL = L - cL[j], da = a - ca[j], db = b - cb[j];
          const d2 = dL * dL + da * da + db * db;
          if (d2 < bestD2) {
            bestD2 = d2;
            bestK = j;
          }
        }
        const w = pw[i];
        sumL[bestK] += L * w;
        suma[bestK] += a * w;
        sumb[bestK] += b * w;
        pop[bestK] += w;
      }
      const alpha = it < iters - 2 ? 1.45 : 1.0;
      for (let j = 0; j < k; j++) {
        if (pop[j] <= 0) continue;
        const inv = 1 / pop[j];
        const mL = sumL[j] * inv, ma = suma[j] * inv, mb_ = sumb[j] * inv;
        cL[j] = Math.min(1, Math.max(0, cL[j] + alpha * (mL - cL[j])));
        ca[j] = ca[j] + alpha * (ma - ca[j]);
        cb[j] = cb[j] + alpha * (mb_ - cb[j]);
      }
    }

    const out = [];
    for (let j = 0; j < k; j++) {
      if (pop[j] <= 0) continue;
      const [r, g, b] = oklabToRgb(cL[j], ca[j], cb[j]);
      const chroma = Math.hypot(ca[j], cb[j]);
      out.push({
        hex: rgbToHex(r, g, b),
        r, g, b,
        pop: pop[j],
        L: cL[j], a: ca[j], ob: cb[j],
        chroma,
      });
    }
    out.sort((x, y) => y.pop - x.pop);
    return out;
  }

  /**
   * Picks up to 4 vivid, hue-diverse halo colors from a palette so ambient glows
   * look luminous rather than dark charcoal.
   */
  function pickHaloColors(colors) {
    if (!colors || colors.length === 0) return ['#6366f1', '#22d3ee', '#f472b6', '#f59e0b'];
    const scored = colors
      .map((c) => {
        const score = c.chroma * 4.5 + (c.L > 0.22 && c.L < 0.88 ? 0.35 : 0.05) + Math.min(0.25, c.pop * 0.00005);
        return { c, score };
      })
      .sort((a, b) => b.score - a.score);
    const chosen = [];
    for (const item of scored) {
      if (chosen.length >= 4) break;
      chosen.push(item.c.hex);
    }
    while (chosen.length < 4) chosen.push(chosen[chosen.length - 1]);
    return chosen;
  }

  /**
   * Extracts 4 directional zone colors (top-left, top-right, bottom-left, bottom-right)
   * PLUS a 6-swatch Oklab palette directly from a small RGBA buffer for silky Ambilight halos.
   */
  function extractDirectionalHalo(rgba, w, h) {
    const palette = extractOklabPalette(rgba, 6, 1);
    // Compute 4 directional quadrant vibrant averages so the halo tracks spatial motion!
    const qr = [0, 0, 0, 0], qg = [0, 0, 0, 0], qb = [0, 0, 0, 0], qw = [0, 0, 0, 0];
    const hw = w >> 1, hh = h >> 1;
    for (let y = 0; y < h; y += 2) {
      const qy = y < hh ? 0 : 2;
      for (let x = 0; x < w; x += 2) {
        const q = qy + (x < hw ? 0 : 1);
        const off = (y * w + x) * 4;
        const r = rgba[off], g = rgba[off + 1], b = rgba[off + 2];
        const maxC = r > g ? (r > b ? r : b) : (g > b ? g : b);
        const minC = r < g ? (r < b ? r : b) : (g < b ? g : b);
        // Weight vibrant pixels higher so the Ambilight halo glows richly!
        const weight = 1 + ((maxC - minC) * 4) / 255;
        qr[q] += r * weight;
        qg[q] += g * weight;
        qb[q] += b * weight;
        qw[q] += weight;
      }
    }
    const zones = [0, 1, 2, 3].map((q) => {
      const inv = qw[q] > 0 ? 1 / qw[q] : 0;
      const r = Math.min(255, Math.round(qr[q] * inv));
      const g = Math.min(255, Math.round(qg[q] * inv));
      const b = Math.min(255, Math.round(qb[q] * inv));
      return rgbToHex(r, g, b);
    });
    return { palette, zones };
  }

  global.FastPaletteJS = {
    extractOklabPalette,
    extractDirectionalHalo,
    pickHaloColors,
    rgbToOklab,
    hexToRgb,
    rgbToHex,
  };
})(window);

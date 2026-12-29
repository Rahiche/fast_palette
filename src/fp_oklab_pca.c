#include "fp_internal.h"

#include <math.h>
#include <stdlib.h>

#if defined(__ARM_NEON) || defined(__ARM_NEON__)
#  include <arm_neon.h>
#  define FP_PCA_NEON 1
#elif defined(__SSE2__) || (defined(_MSC_VER) && (defined(_M_X64) || defined(_M_AMD64)))
#  include <emmintrin.h>
#  define FP_PCA_SSE2 1
#endif

/*
 * Experimental L1-Oklab-PCA Quantizer:
 * 1. 64 KB L1-resident AoS 4-bit exact-moment lattice (4096 x 16 bytes):
 *    single cache-line touch & single 128-bit NEON vector add per pixel, zero m2 array.
 * 2. Compact non-empty exact-mean bins -> perceptual Oklab coordinates.
 * 3. Oblique Principal-Component Bipartitioning directly in Oklab (weighted 3x3
 *    covariance eigenvector via power iteration + in-place hyperplane split).
 * 4. 3-iteration 4-wide SIMD Jancey K-Means polish in Oklab.
 */

typedef struct {
  uint32_t w;
  uint32_t r;
  uint32_t g;
  uint32_t b;
} FpL1Bin;

typedef struct {
  float L, a, b;
  uint32_t w;
} FpOklabPt;

typedef struct {
  uint32_t start;
  uint32_t count;
  double   sse;
  float    mL, ma, mb;
  float    vL, va, vb;
  uint32_t total_w;
} FpPcaBox;

static void fp_pca_sort_desc(FpColor* arr, uint32_t n) {
  for (uint32_t i = 1; i < n; ++i) {
    FpColor key = arr[i];
    uint32_t j = i;
    while (j > 0 && (arr[j - 1].population < key.population ||
                     (arr[j - 1].population == key.population && arr[j - 1].argb < key.argb))) {
      arr[j] = arr[j - 1];
      --j;
    }
    arr[j] = key;
  }
}

static void fp_pca_compute_box(const FpOklabPt* pts, FpPcaBox* box) {
  uint32_t s = box->start;
  uint32_t n = box->count;
  double sL = 0.0, sa = 0.0, sb = 0.0, sw = 0.0;
  for (uint32_t i = s; i < s + n; ++i) {
    double w = (double)pts[i].w;
    sw += w;
    sL += (double)pts[i].L * w;
    sa += (double)pts[i].a * w;
    sb += (double)pts[i].b * w;
  }
  box->total_w = (uint32_t)sw;
  if (sw <= 0.0 || n <= 1u) {
    box->mL = n > 0u ? pts[s].L : 0.0f;
    box->ma = n > 0u ? pts[s].a : 0.0f;
    box->mb = n > 0u ? pts[s].b : 0.0f;
    box->sse = 0.0;
    box->vL = 1.0f;
    box->va = 0.0f;
    box->vb = 0.0f;
    return;
  }

  double mL = sL / sw, ma = sa / sw, mb = sb / sw;
  box->mL = (float)mL;
  box->ma = (float)ma;
  box->mb = (float)mb;

  double c00 = 0.0, c01 = 0.0, c02 = 0.0, c11 = 0.0, c12 = 0.0, c22 = 0.0;
  for (uint32_t i = s; i < s + n; ++i) {
    double w = (double)pts[i].w;
    double dL = (double)pts[i].L - mL;
    double da = (double)pts[i].a - ma;
    double db = (double)pts[i].b - mb;
    c00 += w * dL * dL;
    c01 += w * dL * da;
    c02 += w * dL * db;
    c11 += w * da * da;
    c12 += w * da * db;
    c22 += w * db * db;
  }
  box->sse = c00 + c11 + c22;
  if (box->sse <= 1e-12) {
    box->vL = 1.0f;
    box->va = 0.0f;
    box->vb = 0.0f;
    return;
  }

  /* Power iteration for principal eigenvector of 3x3 symmetric covariance */
  double v0 = (c00 >= c11 && c00 >= c22) ? 1.0 : 0.3;
  double v1 = (c11 > c00 && c11 >= c22) ? 1.0 : 0.3;
  double v2 = (c22 > c00 && c22 > c11) ? 1.0 : 0.3;
  for (int it = 0; it < 6; ++it) {
    double n0 = c00 * v0 + c01 * v1 + c02 * v2;
    double n1 = c01 * v0 + c11 * v1 + c12 * v2;
    double n2 = c02 * v0 + c12 * v1 + c22 * v2;
    double norm = sqrt(n0 * n0 + n1 * n1 + n2 * n2);
    if (norm < 1e-15) break;
    v0 = n0 / norm;
    v1 = n1 / norm;
    v2 = n2 / norm;
  }
  box->vL = (float)v0;
  box->va = (float)v1;
  box->vb = (float)v2;
}

static int32_t fp_pca_cluster_points(
    FpOklabPt* pts,
    uint32_t m,
    uint32_t max_colors,
    uint32_t polish_iters,
    uint8_t is_grayscale,
    FpColor* out_colors,
    uint32_t* out_count,
    FpImageInfo* out_info) {
  if (m == 0u) {
    *out_count = 0u;
    return FP_ERR_NO_PIXELS;
  }
  if (max_colors > FP_MAX_COLORS) max_colors = FP_MAX_COLORS;

  float cL[FP_MAX_COLORS + 4];
  float ca[FP_MAX_COLORS + 4];
  float cb[FP_MAX_COLORS + 4];
  uint32_t pop[FP_MAX_COLORS];
  uint32_t k = 0u;

  if (m <= max_colors) {
    for (uint32_t i = 0; i < m; ++i) {
      cL[i] = pts[i].L;
      ca[i] = pts[i].a;
      cb[i] = pts[i].b;
      pop[i] = pts[i].w;
    }
    k = m;
    polish_iters = 0u;
  } else {
    FpPcaBox boxes[FP_MAX_COLORS];
    k = 1u;
    boxes[0].start = 0u;
    boxes[0].count = m;
    fp_pca_compute_box(pts, &boxes[0]);

    while (k < max_colors) {
      int best = -1;
      double best_sse = 0.0;
      for (uint32_t i = 0; i < k; ++i) {
        if (boxes[i].count > 1u && boxes[i].sse > best_sse) {
          best_sse = boxes[i].sse;
          best = (int)i;
        }
      }
      if (best < 0) break;

      FpPcaBox* b = &boxes[best];
      float mL = b->mL, ma = b->ma, mb = b->mb;
      float vL = b->vL, va = b->va, vb = b->vb;

      uint32_t lo = b->start;
      uint32_t hi = b->start + b->count;
      uint32_t mid = lo;
      for (uint32_t i = lo; i < hi; ++i) {
        float proj = (pts[i].L - mL) * vL + (pts[i].a - ma) * va + (pts[i].b - mb) * vb;
        if (proj < 0.0f) {
          FpOklabPt tmp = pts[mid];
          pts[mid] = pts[i];
          pts[i] = tmp;
          mid++;
        }
      }
      if (mid == lo || mid == hi) {
        b->sse = 0.0;
        continue;
      }

      boxes[k].start = mid;
      boxes[k].count = hi - mid;
      b->count = mid - lo;
      fp_pca_compute_box(pts, b);
      fp_pca_compute_box(pts, &boxes[k]);
      k++;
    }

    for (uint32_t j = 0; j < k; ++j) {
      cL[j] = boxes[j].mL;
      ca[j] = boxes[j].ma;
      cb[j] = boxes[j].mb;
      pop[j] = boxes[j].total_w;
    }
  }

  uint32_t k_pad = (k + 3u) & ~3u;
  for (uint32_t j = k; j < k_pad; ++j) {
    cL[j] = ca[j] = cb[j] = 1e10f;
  }

  /* Ultra-fast 3-iteration SIMD Jancey polish on compact Oklab points */
  double sumL[FP_MAX_COLORS];
  double suma[FP_MAX_COLORS];
  double sumb[FP_MAX_COLORS];
  for (uint32_t it = 0; it < polish_iters; ++it) {
    memset(sumL, 0, k * sizeof(double));
    memset(suma, 0, k * sizeof(double));
    memset(sumb, 0, k * sizeof(double));
    memset(pop, 0, k * sizeof(uint32_t));

    for (uint32_t i = 0; i < m; ++i) {
      float L = pts[i].L, a = pts[i].a, b = pts[i].b;
      uint32_t best_k = 0u;
      float best_d2 = 1e30f;

#if defined(FP_PCA_NEON)
      float32x4_t vL = vdupq_n_f32(L), va = vdupq_n_f32(a), vb = vdupq_n_f32(b);
      float32x4_t min_v = vdupq_n_f32(1e30f);
      uint32x4_t min_i = vdupq_n_u32(0), cur_i = {0, 1, 2, 3}, step = vdupq_n_u32(4);
      for (uint32_t j = 0; j < k_pad; j += 4u) {
        float32x4_t dL = vsubq_f32(vL, vld1q_f32(cL + j));
        float32x4_t da = vsubq_f32(va, vld1q_f32(ca + j));
        float32x4_t db = vsubq_f32(vb, vld1q_f32(cb + j));
        float32x4_t d2 = vfmaq_f32(vfmaq_f32(vmulq_f32(dL, dL), da, da), db, db);
        uint32x4_t mask = vcltq_f32(d2, min_v);
        min_v = vbslq_f32(mask, d2, min_v);
        min_i = vbslq_u32(mask, cur_i, min_i);
        cur_i = vaddq_u32(cur_i, step);
      }
      float ld[4];
      uint32_t li[4];
      vst1q_f32(ld, min_v);
      vst1q_u32(li, min_i);
      for (int lane = 0; lane < 4; ++lane) {
        if (li[lane] < k && ld[lane] < best_d2) {
          best_d2 = ld[lane];
          best_k = li[lane];
        }
      }
#elif defined(FP_PCA_SSE2)
      __m128 vL = _mm_set1_ps(L), va = _mm_set1_ps(a), vb = _mm_set1_ps(b);
      float ld[4];
      for (uint32_t j = 0; j < k_pad; j += 4u) {
        __m128 dL = _mm_sub_ps(vL, _mm_loadu_ps(cL + j));
        __m128 da = _mm_sub_ps(va, _mm_loadu_ps(ca + j));
        __m128 db = _mm_sub_ps(vb, _mm_loadu_ps(cb + j));
        __m128 d2 = _mm_add_ps(_mm_add_ps(_mm_mul_ps(dL, dL), _mm_mul_ps(da, da)), _mm_mul_ps(db, db));
        _mm_storeu_ps(ld, d2);
        for (uint32_t lane = 0; lane < 4u; ++lane) {
          if (j + lane < k && ld[lane] < best_d2) {
            best_d2 = ld[lane];
            best_k = j + lane;
          }
        }
      }
#else
      for (uint32_t j = 0; j < k; ++j) {
        float dL = L - cL[j], da = a - ca[j], db = b - cb[j];
        float d2 = dL * dL + da * da + db * db;
        if (d2 < best_d2) {
          best_d2 = d2;
          best_k = j;
        }
      }
#endif

      double w = (double)pts[i].w;
      sumL[best_k] += (double)L * w;
      suma[best_k] += (double)a * w;
      sumb[best_k] += (double)b * w;
      pop[best_k] += pts[i].w;
    }

    float alpha = (it + 1u < polish_iters) ? 1.4f : 1.0f;
    for (uint32_t j = 0; j < k; ++j) {
      if (pop[j] == 0u) {
        cL[j] = ca[j] = cb[j] = 1e10f;
        continue;
      }
      double inv = 1.0 / (double)pop[j];
      float mL = (float)(sumL[j] * inv);
      float ma = (float)(suma[j] * inv);
      float mb = (float)(sumb[j] * inv);
      if (alpha > 1.0f) {
        float nL = cL[j] + alpha * (mL - cL[j]);
        if (nL < 0.0f) nL = 0.0f;
        if (nL > 1.0f) nL = 1.0f;
        cL[j] = nL;
        ca[j] = ca[j] + alpha * (ma - ca[j]);
        cb[j] = cb[j] + alpha * (mb - cb[j]);
      } else {
        cL[j] = mL;
        ca[j] = ma;
        cb[j] = mb;
      }
    }
  }

  /* Deduplicate identical rounded 8-bit sRGB centroids and emit descending by population */
  uint32_t out_n = 0u;
  for (uint32_t j = 0; j < k; ++j) {
    if (pop[j] == 0u) continue;
    uint32_t argb = fp_oklab_to_argb(cL[j], ca[j], cb[j]);
    uint32_t found = out_n;
    for (uint32_t q = 0; q < out_n; ++q) {
      if (out_colors[q].argb == argb) {
        found = q;
        break;
      }
    }
    if (found < out_n) {
      out_colors[found].population += pop[j];
    } else {
      float L, a, b;
      fp_srgb_f32_to_oklab(
          (float)((argb >> 16) & 0xFFu),
          (float)((argb >> 8) & 0xFFu),
          (float)(argb & 0xFFu),
          &L, &a, &b);
      out_colors[out_n].argb = argb;
      out_colors[out_n].population = pop[j];
      out_colors[out_n].L = L;
      out_colors[out_n].a = a;
      out_colors[out_n].b = b;
      out_colors[out_n].chroma = sqrtf(a * a + b * b);
      out_n++;
    }
  }
  fp_pca_sort_desc(out_colors, out_n);
  *out_count = out_n;
  if (out_info) {
    out_info->unique_bins = m;
    out_info->is_grayscale = is_grayscale;
    out_info->is_exact = 0;
    out_info->iterations = (uint8_t)polish_iters;
  }
  return FP_OK;
}

static inline void l1_add_pixel(FpL1Bin* bins, uint8_t r, uint8_t g, uint8_t b, uint32_t* chroma_diff) {
  uint32_t idx = (((uint32_t)r >> 4) << 8) | (((uint32_t)g >> 4) << 4) | ((uint32_t)b >> 4);
#if defined(FP_PCA_NEON)
  uint32x4_t cur = vld1q_u32(&bins[idx].w);
  uint32x4_t add = {1u, (uint32_t)r, (uint32_t)g, (uint32_t)b};
  vst1q_u32(&bins[idx].w, vaddq_u32(cur, add));
#else
  bins[idx].w += 1u;
  bins[idx].r += (uint32_t)r;
  bins[idx].g += (uint32_t)g;
  bins[idx].b += (uint32_t)b;
#endif
  *chroma_diff |= (uint32_t)((r ^ g) | (g ^ b));
}

int32_t fp_quantize_oklab_pca_raw(
    const uint8_t* pixels,
    size_t len,
    uint32_t width,
    uint32_t height,
    int channel_fmt,
    uint32_t max_colors,
    uint32_t flags,
    FpColor* out_colors,
    uint32_t* out_count,
    FpImageInfo* out_info) {
  if (!pixels || !out_colors || !out_count || width == 0u || height == 0u || max_colors == 0u) {
    return FP_ERR_INVALID_ARGS;
  }
  if (max_colors > FP_MAX_COLORS) max_colors = FP_MAX_COLORS;

  size_t elem_bytes = (channel_fmt == 2) ? 3u : 4u;
  if ((size_t)width > len / elem_bytes || (size_t)height > (len / elem_bytes) / (size_t)width) {
    return FP_ERR_INVALID_ARGS;
  }
  size_t pixel_count = (size_t)width * (size_t)height;
  if (pixel_count == 0u) {
    return FP_ERR_INVALID_ARGS;
  }

  /* 64 KB L1-resident AoS lattice (fits in L1 cache; allocated on heap once for stack safety on 512KB mobile threads) */
  FpL1Bin* bins = (FpL1Bin*)calloc(4096u, sizeof(FpL1Bin));
  if (!bins) return FP_ERR_ALLOC;

  int ignore_alpha = (flags & FP_FLAG_IGNORE_TRANSPARENT) ? 1 : 0;
  uint32_t stride = (pixel_count <= 16000000u) ? 1u : (uint32_t)(1u + pixel_count / 16000000u);
  uint32_t chroma_diff = 0u;
  uint32_t sampled = 0u;

  /* Exact-palette L1 fast-path tracking (identical to standard mode for lossless icons) */
  uint32_t exact_keys[FP_EXACT_HT_SIZE];
  uint32_t exact_counts[FP_EXACT_HT_SIZE];
  memset(exact_keys, 0, sizeof(exact_keys));
  memset(exact_counts, 0, sizeof(exact_counts));
  uint32_t exact_unique = 0u;
  int exact_overflow = 0;

  if (channel_fmt == 0) {
    size_t step = (size_t)stride * 4u, total = pixel_count * 4u;
    for (size_t i = 0; i < total; i += step) {
      if (ignore_alpha && pixels[i + 3] < 128u) continue;
      uint8_t r = pixels[i], g = pixels[i + 1], b = pixels[i + 2];
      l1_add_pixel(bins, r, g, b, &chroma_diff);
      sampled++;
      if (!exact_overflow) {
        uint32_t key = 0xFF000000u | ((uint32_t)r << 16) | ((uint32_t)g << 8) | b;
        uint32_t slot = ((key * 2654435761u) >> 23) & FP_EXACT_HT_MASK;
        for (uint32_t p = 0; p < FP_EXACT_HT_SIZE; ++p) {
          if (exact_keys[slot] == key) { exact_counts[slot]++; break; }
          if (exact_keys[slot] == 0u) {
            if (exact_unique >= max_colors) { exact_overflow = 1; break; }
            exact_keys[slot] = key; exact_counts[slot] = 1u; exact_unique++; break;
          }
          slot = (slot + 1u) & FP_EXACT_HT_MASK;
        }
      }
    }
  } else if (channel_fmt == 1) {
    size_t step = (size_t)stride * 4u, total = pixel_count * 4u;
    for (size_t i = 0; i < total; i += step) {
      if (ignore_alpha && pixels[i + 3] < 128u) continue;
      uint8_t r = pixels[i + 2], g = pixels[i + 1], b = pixels[i];
      l1_add_pixel(bins, r, g, b, &chroma_diff);
      sampled++;
      if (!exact_overflow) {
        uint32_t key = 0xFF000000u | ((uint32_t)r << 16) | ((uint32_t)g << 8) | b;
        uint32_t slot = ((key * 2654435761u) >> 23) & FP_EXACT_HT_MASK;
        for (uint32_t p = 0; p < FP_EXACT_HT_SIZE; ++p) {
          if (exact_keys[slot] == key) { exact_counts[slot]++; break; }
          if (exact_keys[slot] == 0u) {
            if (exact_unique >= max_colors) { exact_overflow = 1; break; }
            exact_keys[slot] = key; exact_counts[slot] = 1u; exact_unique++; break;
          }
          slot = (slot + 1u) & FP_EXACT_HT_MASK;
        }
      }
    }
  } else if (channel_fmt == 2) {
    size_t step = (size_t)stride * 3u, total = pixel_count * 3u;
    for (size_t i = 0; i < total; i += step) {
      uint8_t r = pixels[i], g = pixels[i + 1], b = pixels[i + 2];
      l1_add_pixel(bins, r, g, b, &chroma_diff);
      sampled++;
      if (!exact_overflow) {
        uint32_t key = 0xFF000000u | ((uint32_t)r << 16) | ((uint32_t)g << 8) | b;
        uint32_t slot = ((key * 2654435761u) >> 23) & FP_EXACT_HT_MASK;
        for (uint32_t p = 0; p < FP_EXACT_HT_SIZE; ++p) {
          if (exact_keys[slot] == key) { exact_counts[slot]++; break; }
          if (exact_keys[slot] == 0u) {
            if (exact_unique >= max_colors) { exact_overflow = 1; break; }
            exact_keys[slot] = key; exact_counts[slot] = 1u; exact_unique++; break;
          }
          slot = (slot + 1u) & FP_EXACT_HT_MASK;
        }
      }
    }
  } else {
    const uint32_t* argb = (const uint32_t*)pixels;
    for (size_t i = 0; i < pixel_count; i += stride) {
      uint32_t px = argb[i];
      if (ignore_alpha && (px >> 24) < 128u) continue;
      uint8_t r = (uint8_t)((px >> 16) & 0xFFu);
      uint8_t g = (uint8_t)((px >> 8) & 0xFFu);
      uint8_t b = (uint8_t)(px & 0xFFu);
      l1_add_pixel(bins, r, g, b, &chroma_diff);
      sampled++;
      if (!exact_overflow) {
        uint32_t key = 0xFF000000u | (px & 0x00FFFFFFu);
        uint32_t slot = ((key * 2654435761u) >> 23) & FP_EXACT_HT_MASK;
        for (uint32_t p = 0; p < FP_EXACT_HT_SIZE; ++p) {
          if (exact_keys[slot] == key) { exact_counts[slot]++; break; }
          if (exact_keys[slot] == 0u) {
            if (exact_unique >= max_colors) { exact_overflow = 1; break; }
            exact_keys[slot] = key; exact_counts[slot] = 1u; exact_unique++; break;
          }
          slot = (slot + 1u) & FP_EXACT_HT_MASK;
        }
      }
    }
  }

  if (out_info) {
    out_info->width = width;
    out_info->height = height;
    out_info->sampled_pixels = sampled;
    out_info->format = FP_FMT_RAW;
  }

  if (sampled == 0u) {
    free(bins);
    *out_count = 0u;
    return FP_ERR_NO_PIXELS;
  }

  /* Lossless exact-palette early exit */
  if (!exact_overflow && exact_unique > 0u && exact_unique <= max_colors) {
    uint32_t n = 0u;
    for (uint32_t i = 0; i < FP_EXACT_HT_SIZE; ++i) {
      uint32_t key = exact_keys[i];
      if (key == 0u) continue;
      float L, a, b;
      fp_srgb_f32_to_oklab(
          (float)((key >> 16) & 0xFFu),
          (float)((key >> 8) & 0xFFu),
          (float)(key & 0xFFu),
          &L, &a, &b);
      out_colors[n].argb = key;
      out_colors[n].population = exact_counts[i];
      out_colors[n].L = L;
      out_colors[n].a = a;
      out_colors[n].b = b;
      out_colors[n].chroma = sqrtf(a * a + b * b);
      n++;
    }
    fp_pca_sort_desc(out_colors, n);
    *out_count = n;
    if (out_info) {
      out_info->unique_bins = n;
      out_info->is_grayscale = (chroma_diff == 0u) ? 1 : 0;
      out_info->is_exact = 1;
      out_info->iterations = 0;
    }
    free(bins);
    return FP_OK;
  }

  /* Guard 1: High-K pure grayscale (chroma_diff == 0 && max_colors > 16):
   * A 4-bit RGB cube only has 16 diagonal gray bins, so accumulate exact 256-level
   * luminance in 1 KB and cluster directly in 1D Oklab for full 8-bit gray fidelity. */
  if (chroma_diff == 0u && max_colors > 16u) {
    uint32_t gray[256];
    memset(gray, 0, sizeof(gray));
    if (channel_fmt == 0) {
      size_t step = (size_t)stride * 4u, total = pixel_count * 4u;
      for (size_t i = 0; i < total; i += step) {
        if (ignore_alpha && pixels[i + 3] < 128u) continue;
        gray[pixels[i]]++;
      }
    } else if (channel_fmt == 1) {
      size_t step = (size_t)stride * 4u, total = pixel_count * 4u;
      for (size_t i = 0; i < total; i += step) {
        if (ignore_alpha && pixels[i + 3] < 128u) continue;
        gray[pixels[i + 2]]++;
      }
    } else if (channel_fmt == 2) {
      size_t step = (size_t)stride * 3u, total = pixel_count * 3u;
      for (size_t i = 0; i < total; i += step) {
        gray[pixels[i]]++;
      }
    } else {
      const uint32_t* argb = (const uint32_t*)pixels;
      for (size_t i = 0; i < pixel_count; i += stride) {
        uint32_t px = argb[i];
        if (ignore_alpha && (px >> 24) < 128u) continue;
        gray[(px >> 16) & 0xFFu]++;
      }
    }
    free(bins);
    FpOklabPt gpts[256];
    uint32_t gm = 0u;
    for (uint32_t v = 0; v < 256u; ++v) {
      if (gray[v] == 0u) continue;
      float L, a, b;
      fp_srgb_f32_to_oklab((float)v, (float)v, (float)v, &L, &a, &b);
      gpts[gm].L = L;
      gpts[gm].a = a;
      gpts[gm].b = b;
      gpts[gm].w = gray[v];
      gm++;
    }
    uint32_t polish = (flags & FP_FLAG_WU_ONLY) ? 0u : 3u;
    return fp_pca_cluster_points(gpts, gm, max_colors, polish, 1, out_colors, out_count, out_info);
  }

  /* Compact non-empty bins to Oklab */
  uint32_t m = 0u;
  for (uint32_t i = 0; i < 4096u; ++i) {
    if (bins[i].w != 0u) m++;
  }

  /* Guard 2: Ultra-narrow low-contrast gamut (e.g. subtle gradient confined to a few
   * 4-bit cubes where > max_colors distinct exact colors collapsed into < max_colors bins).
   * Seamlessly fall back to 5-bit Wu + Oklab Jancey so we never under-populate colors. */
  if (exact_overflow && m < max_colors) {
    free(bins);
    uint32_t fb_flags = flags & ~FP_FLAG_EXPERIMENTAL_OKLAB_PCA;
    if (channel_fmt == 0) {
      return fp_quantize_rgba(pixels, len, width, height, max_colors, fb_flags, out_colors, out_count, out_info);
    } else if (channel_fmt == 1) {
      return fp_quantize_bgra(pixels, len, width, height, max_colors, fb_flags, out_colors, out_count, out_info);
    } else if (channel_fmt == 2) {
      return fp_quantize_rgb(pixels, len, width, height, max_colors, fb_flags, out_colors, out_count, out_info);
    } else {
      return fp_quantize_argb((const uint32_t*)pixels, pixel_count, max_colors, fb_flags, out_colors, out_count, out_info);
    }
  }

  FpOklabPt* pts = (FpOklabPt*)malloc((size_t)m * sizeof(FpOklabPt));
  if (!pts) {
    free(bins);
    return FP_ERR_ALLOC;
  }
  uint32_t cur = 0u;
  for (uint32_t i = 0; i < 4096u; ++i) {
    uint32_t wt = bins[i].w;
    if (wt == 0u) continue;
    float inv = 1.0f / (float)wt;
    float L, a, b;
    fp_srgb_f32_to_oklab((float)bins[i].r * inv, (float)bins[i].g * inv, (float)bins[i].b * inv, &L, &a, &b);
    pts[cur].L = L;
    pts[cur].a = a;
    pts[cur].b = b;
    pts[cur].w = wt;
    cur++;
  }
  free(bins);

  uint32_t polish = (flags & FP_FLAG_WU_ONLY) ? 0u : 3u;
  int32_t st = fp_pca_cluster_points(
      pts, m, max_colors, polish, (chroma_diff == 0u) ? 1 : 0, out_colors, out_count, out_info);
  free(pts);
  return st;
}

int32_t fp_quantize_oklab_pca_hist(
    FpHist* h,
    uint32_t max_colors,
    uint32_t flags,
    FpColor* out_colors,
    uint32_t* out_count,
    FpImageInfo* out_info) {
  if (!h || h->total_pixels == 0u) {
    *out_count = 0u;
    return FP_ERR_NO_PIXELS;
  }
  if (max_colors > FP_MAX_COLORS) max_colors = FP_MAX_COLORS;

  /* Exact-palette lossless fast path for compressed icons/graphics */
  if (!h->exact_overflow && h->exact_unique > 0u && h->exact_unique <= max_colors) {
    uint32_t n = 0u;
    for (uint32_t i = 0; i < FP_EXACT_HT_SIZE; ++i) {
      uint32_t key = h->exact_keys[i];
      if (key == 0u) continue;
      float L, a, b;
      fp_srgb_f32_to_oklab(
          (float)((key >> 16) & 0xFFu),
          (float)((key >> 8) & 0xFFu),
          (float)(key & 0xFFu),
          &L, &a, &b);
      out_colors[n].argb = key;
      out_colors[n].population = h->exact_counts[i];
      out_colors[n].L = L;
      out_colors[n].a = a;
      out_colors[n].b = b;
      out_colors[n].chroma = sqrtf(a * a + b * b);
      n++;
    }
    fp_pca_sort_desc(out_colors, n);
    *out_count = n;
    if (out_info) {
      out_info->unique_bins = n;
      out_info->is_grayscale = (h->chroma_diff == 0u) ? 1 : 0;
      out_info->is_exact = 1;
      out_info->iterations = 0;
    }
    return FP_OK;
  }

  /* High-K grayscale on compressed image: true exact 256-level 1D Oklab quantization! */
  if (h->chroma_diff == 0u && max_colors > 16u) {
    FpOklabPt gpts[256];
    uint32_t gm = 0u;
    for (uint32_t v = 0; v < 256u; ++v) {
      if (h->gray[v] == 0u) continue;
      float L, a, b;
      fp_srgb_f32_to_oklab((float)v, (float)v, (float)v, &L, &a, &b);
      gpts[gm].L = L;
      gpts[gm].a = a;
      gpts[gm].b = b;
      gpts[gm].w = h->gray[v];
      gm++;
    }
    if (gm > 0u) {
      uint32_t polish = (flags & FP_FLAG_WU_ONLY) ? 0u : 3u;
      return fp_pca_cluster_points(gpts, gm, max_colors, polish, 1, out_colors, out_count, out_info);
    }
  }

  /* Collapse 5-bit FpHist into 4-bit exact-moment Oklab points (skipping 3D Wu prefix sum!) */
  FpL1Bin* bins = (FpL1Bin*)calloc(4096u, sizeof(FpL1Bin));
  if (!bins) return FP_ERR_ALLOC;

  for (int r = 1; r < FP_HIST_SIDE; ++r) {
    uint32_t r4 = (uint32_t)((r - 1) >> 1);
    for (int g = 1; g < FP_HIST_SIDE; ++g) {
      uint32_t g4 = (uint32_t)((g - 1) >> 1);
      int base = fp_hist_index(r, g, 0);
      for (int b = 1; b < FP_HIST_SIDE; ++b) {
        int idx = base + b;
        uint32_t wt = h->wt[idx];
        if (wt == 0u) continue;
        uint32_t idx4 = (r4 << 8) | (g4 << 4) | (uint32_t)((b - 1) >> 1);
        bins[idx4].w += wt;
        bins[idx4].r += h->mr[idx];
        bins[idx4].g += h->mg[idx];
        bins[idx4].b += h->mb[idx];
      }
    }
  }

  uint32_t m = 0u;
  for (uint32_t i = 0; i < 4096u; ++i) {
    if (bins[i].w != 0u) m++;
  }

  /* Narrow low-contrast gamut guard on compressed images */
  if (h->exact_overflow && m < max_colors) {
    free(bins);
    return fp_quantize_hist(h, max_colors, flags & ~FP_FLAG_EXPERIMENTAL_OKLAB_PCA, out_colors, out_count, out_info);
  }

  FpOklabPt* pts = (FpOklabPt*)malloc((size_t)m * sizeof(FpOklabPt));
  if (!pts) {
    free(bins);
    return FP_ERR_ALLOC;
  }
  uint32_t cur = 0u;
  for (uint32_t i = 0; i < 4096u; ++i) {
    uint32_t wt = bins[i].w;
    if (wt == 0u) continue;
    float inv = 1.0f / (float)wt;
    float L, a, b;
    fp_srgb_f32_to_oklab((float)bins[i].r * inv, (float)bins[i].g * inv, (float)bins[i].b * inv, &L, &a, &b);
    pts[cur].L = L;
    pts[cur].a = a;
    pts[cur].b = b;
    pts[cur].w = wt;
    cur++;
  }
  free(bins);

  uint32_t polish = (flags & FP_FLAG_WU_ONLY) ? 0u : 3u;
  int32_t st = fp_pca_cluster_points(
      pts, m, max_colors, polish, (h->chroma_diff == 0u) ? 1 : 0, out_colors, out_count, out_info);
  free(pts);
  return st;
}

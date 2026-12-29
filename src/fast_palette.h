#ifndef FAST_PALETTE_H
#define FAST_PALETTE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32) || defined(__CYGWIN__)
#  define FP_EXPORT __declspec(dllexport)
#else
#  define FP_EXPORT __attribute__((visibility("default")))
#endif

/* Return status codes */
#define FP_OK                     0
#define FP_ERR_INVALID_ARGS      -1
#define FP_ERR_UNSUPPORTED_FMT   -2
#define FP_ERR_CORRUPT_DATA      -3
#define FP_ERR_ALLOC             -4
#define FP_ERR_NO_PIXELS         -5

/* Quantization flags */
#define FP_FLAG_NONE               0u
#define FP_FLAG_IGNORE_TRANSPARENT (1u << 0) /* Skip pixels with alpha < 128 */
#define FP_FLAG_FORCE_FULL_DECODE  (1u << 1) /* Force full IDCT on JPEG instead of DC-only */
#define FP_FLAG_WU_ONLY            (1u << 2) /* Skip Oklab k-means refinement */
#define FP_FLAG_USE_LLOYD            (1u << 3) /* Disable Jancey over-relaxation (pure TIE-Lloyd) */
#define FP_FLAG_EXPERIMENTAL_OKLAB_PCA (1u << 4) /* 64KB L1 AoS NEON lattice + Oblique Oklab-PCA split */

/* Decoded format identifiers reported in FpImageInfo.format */
#define FP_FMT_RAW           0
#define FP_FMT_JPEG_DC       1
#define FP_FMT_JPEG_IDCT     2
#define FP_FMT_PNG           3
#define FP_FMT_PNG_INDEXED   4
#define FP_FMT_GIF_INDEXED   5
#define FP_FMT_BMP_STREAMING 6

#define FP_MAX_COLORS 256u

typedef struct {
  uint32_t argb;       /* 0xFFRRGGBB */
  uint32_t population; /* pixel/sample weight assigned to this centroid */
  float    L;          /* Oklab lightness [0..1] */
  float    a;          /* Oklab green-red axis */
  float    b;          /* Oklab blue-yellow axis */
  float    chroma;     /* Oklab chroma sqrt(a^2 + b^2) */
} FpColor;

typedef struct {
  uint32_t width;
  uint32_t height;
  uint32_t sampled_pixels;
  uint32_t unique_bins;
  uint8_t  format;
  uint8_t  is_grayscale;
  uint8_t  is_exact;
  uint8_t  iterations;
} FpImageInfo;

FP_EXPORT int32_t fp_quantize_rgba(
    const uint8_t* rgba,
    size_t len,
    uint32_t width,
    uint32_t height,
    uint32_t max_colors,
    uint32_t flags,
    FpColor* out_colors,
    uint32_t* out_count,
    FpImageInfo* out_info);

FP_EXPORT int32_t fp_quantize_bgra(
    const uint8_t* bgra,
    size_t len,
    uint32_t width,
    uint32_t height,
    uint32_t max_colors,
    uint32_t flags,
    FpColor* out_colors,
    uint32_t* out_count,
    FpImageInfo* out_info);

FP_EXPORT int32_t fp_quantize_rgb(
    const uint8_t* rgb,
    size_t len,
    uint32_t width,
    uint32_t height,
    uint32_t max_colors,
    uint32_t flags,
    FpColor* out_colors,
    uint32_t* out_count,
    FpImageInfo* out_info);

FP_EXPORT int32_t fp_quantize_argb(
    const uint32_t* argb,
    size_t pixel_count,
    uint32_t max_colors,
    uint32_t flags,
    FpColor* out_colors,
    uint32_t* out_count,
    FpImageInfo* out_info);

FP_EXPORT int32_t fp_quantize_encoded(
    const uint8_t* data,
    size_t len,
    uint32_t max_colors,
    uint32_t flags,
    FpColor* out_colors,
    uint32_t* out_count,
    FpImageInfo* out_info);

/* 64-byte SIMD-aligned buffer allocator for zero-copy streaming pipelines */
FP_EXPORT void* fp_aligned_alloc(size_t size);
FP_EXPORT void  fp_aligned_free(void* ptr);

#ifdef __cplusplus
}
#endif

#endif /* FAST_PALETTE_H */

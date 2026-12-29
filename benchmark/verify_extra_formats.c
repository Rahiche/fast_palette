#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <time.h>

#include "../src/fp_internal.h"

static double now_ms(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (double)ts.tv_sec * 1000.0 + (double)ts.tv_nsec * 1e-6;
}

static uint8_t* read_all(const char* path, size_t* out_len) {
  FILE* f = fopen(path, "rb");
  if (!f) return NULL;
  fseek(f, 0, SEEK_END);
  long sz = ftell(f);
  fseek(f, 0, SEEK_SET);
  uint8_t* buf = (uint8_t*)malloc((size_t)sz);
  if (fread(buf, 1, (size_t)sz, f) != (size_t)sz) { free(buf); fclose(f); return NULL; }
  fclose(f);
  *out_len = (size_t)sz;
  return buf;
}

static uint32_t g_rng = 0x99887766u;
static uint32_t rng_next(void) {
  uint32_t x = g_rng;
  x ^= x << 13; x ^= x >> 17; x ^= x << 5;
  g_rng = x;
  return x;
}

static void test_file(const char* path, int expected_fmt) {
  size_t len = 0;
  uint8_t* data = read_all(path, &len);
  if (!data) { fprintf(stderr, "Missing %s\n", path); exit(1); }

  FpColor out[16];
  uint32_t cnt = 0;
  FpImageInfo info;
  memset(&info, 0, sizeof(info));

  double times[20];
  for (int r = -3; r < 20; ++r) {
    double t0 = now_ms();
    int32_t st = fp_quantize_encoded(data, len, 16, FP_FLAG_IGNORE_TRANSPARENT | FP_FLAG_EXPERIMENTAL_OKLAB_PCA, out, &cnt, &info);
    double dt = now_ms() - t0;
    if (st != FP_OK || info.format != expected_fmt || cnt == 0) {
      fprintf(stderr, "FAIL %s: st=%d fmt=%d (exp %d) cnt=%u\n", path, st, info.format, expected_fmt, cnt);
      exit(1);
    }
    if (r >= 0) times[r] = dt;
  }
  /* Simple sort for median */
  for (int i = 0; i < 20; ++i)
    for (int j = i + 1; j < 20; ++j)
      if (times[j] < times[i]) { double t = times[i]; times[i] = times[j]; times[j] = t; }
  printf("  OK  %-32s %4ux%-4u fmt=%d cnt=%2u sampled=%7u med=%6.3f ms top=#%06X\n",
         path, info.width, info.height, info.format, cnt, info.sampled_pixels, 0.5 * (times[9] + times[10]), out[0].argb & 0xFFFFFFu);

  /* Fuzz 100 truncated / bit-flipped variants */
  for (int i = 0; i < 100; ++i) {
    size_t flen = (i < 20) ? (len * (size_t)(i + 1)) / 21u : len;
    if (flen < 1) flen = 1;
    uint8_t* mut = (uint8_t*)malloc(flen);
    memcpy(mut, data, flen);
    if (i >= 20) {
      int nf = 1 + (int)(rng_next() % 10u);
      for (int f = 0; f < nf; ++f) {
        size_t off = (rng_next() % (uint32_t)flen);
        if (off < 6) continue;
        mut[off] ^= (uint8_t)(1u + (rng_next() % 255u));
      }
    }
    (void)fp_quantize_encoded(mut, flen, 16, FP_FLAG_IGNORE_TRANSPARENT | FP_FLAG_EXPERIMENTAL_OKLAB_PCA, out, &cnt, &info);
    free(mut);
  }
  free(data);
}

int main(void) {
  printf("=== NATIVE C99 GIF & BMP VERIFICATION + FUZZING (300 mutations) ===\n");
  test_file("benchmark/corpus/extra_tokyo.gif", FP_FMT_GIF_INDEXED);
  test_file("benchmark/corpus/extra_wave_24.bmp", FP_FMT_BMP_STREAMING);
  test_file("benchmark/corpus/extra_aurora_32.bmp", FP_FMT_BMP_STREAMING);

  /* Also verify raw 4K PNG baseline timing before/after */
  size_t plen = 0;
  uint8_t* pdata = read_all("benchmark/corpus/png_4k_rgba.png", &plen);
  double t[10];
  FpColor out[16];
  uint32_t cnt = 0;
  FpImageInfo info;
  for (int r = -2; r < 10; ++r) {
    double t0 = now_ms();
    int32_t st = fp_quantize_encoded(pdata, plen, 16, FP_FLAG_IGNORE_TRANSPARENT | FP_FLAG_EXPERIMENTAL_OKLAB_PCA, out, &cnt, &info);
    double dt = now_ms() - t0;
    if (st != FP_OK) { fprintf(stderr, "PNG 4K failed: %d\n", st); return 1; }
    if (r >= 0) t[r] = dt;
  }
  for (int i = 0; i < 10; ++i)
    for (int j = i + 1; j < 10; ++j)
      if (t[j] < t[i]) { double tmp = t[i]; t[i] = t[j]; t[j] = tmp; }
  printf("  PNG 4K RGBA8 native (oklabPca): med=%.2f ms (sampled=%u)\n", 0.5 * (t[4] + t[5]), info.sampled_pixels);
  free(pdata);

  /* Verify SOF2 Progressive JPEG returns FP_ERR_UNSUPPORTED_FMT with FP_FLAG_FORCE_FULL_DECODE */
  {
    size_t jlen = 0;
    uint8_t* jdata = read_all("benchmark/corpus/real_4k_progressive.jpg", &jlen);
    if (!jdata) { fprintf(stderr, "Missing real_4k_progressive.jpg\n"); return 1; }
    int32_t st_dc = fp_quantize_encoded(jdata, jlen, 16, FP_FLAG_IGNORE_TRANSPARENT | FP_FLAG_EXPERIMENTAL_OKLAB_PCA, out, &cnt, &info);
    int32_t st_full = fp_quantize_encoded(jdata, jlen, 16, FP_FLAG_IGNORE_TRANSPARENT | FP_FLAG_EXPERIMENTAL_OKLAB_PCA | FP_FLAG_FORCE_FULL_DECODE, out, &cnt, &info);
    free(jdata);
    if (st_dc != FP_OK || st_full != FP_ERR_UNSUPPORTED_FMT) {
      fprintf(stderr, "FAIL SOF2 forceFullJpegDecode guard: st_dc=%d st_full=%d\n", st_dc, st_full);
      return 1;
    }
    printf("  OK  SOF2 forceFullJpegDecode guard: default=%d, forceFull=%d (FP_ERR_UNSUPPORTED_FMT)\n", st_dc, st_full);
  }

  /* Verify BI_BITFIELDS non-standard mask rejection */
  {
    uint8_t bmp[14 + 40 + 16];
    memset(bmp, 0, sizeof(bmp));
    bmp[0] = 'B'; bmp[1] = 'M';
    uint32_t fsz = (uint32_t)sizeof(bmp), off = 54 + 12, dib = 40;
    int32_t w = 1, h = 1;
    uint16_t planes = 1, bpp = 32;
    uint32_t comp = 3; /* BI_BITFIELDS */
    uint32_t rmask = 0x0000FF00u, gmask = 0x00FF0000u, bmask = 0x000000FFu; /* swapped R/G */
    memcpy(bmp + 2, &fsz, 4);
    memcpy(bmp + 10, &off, 4);
    memcpy(bmp + 14, &dib, 4);
    memcpy(bmp + 18, &w, 4);
    memcpy(bmp + 22, &h, 4);
    memcpy(bmp + 26, &planes, 2);
    memcpy(bmp + 28, &bpp, 2);
    memcpy(bmp + 30, &comp, 4);
    memcpy(bmp + 54, &rmask, 4);
    memcpy(bmp + 58, &gmask, 4);
    memcpy(bmp + 62, &bmask, 4);
    int32_t st_bad = fp_quantize_encoded(bmp, sizeof(bmp), 16, 0, out, &cnt, &info);
    if (st_bad != FP_ERR_UNSUPPORTED_FMT) {
      fprintf(stderr, "FAIL BI_BITFIELDS swapped-mask guard: st=%d\n", st_bad);
      return 1;
    }
    /* Now verify exact standard BGRA masks succeed */
    rmask = 0x00FF0000u; gmask = 0x0000FF00u; bmask = 0x000000FFu;
    memcpy(bmp + 54, &rmask, 4);
    memcpy(bmp + 58, &gmask, 4);
    memcpy(bmp + 62, &bmask, 4);
    bmp[66] = 0x11; bmp[67] = 0x22; bmp[68] = 0x33; bmp[69] = 0xFF;
    int32_t st_ok = fp_quantize_encoded(bmp, sizeof(bmp), 16, 0, out, &cnt, &info);
    if (st_ok != FP_OK || cnt != 1 || (out[0].argb & 0xFFFFFFu) != 0x332211u) {
      fprintf(stderr, "FAIL BI_BITFIELDS standard-mask: st=%d cnt=%u rgb=%06X\n", st_ok, cnt, out[0].argb & 0xFFFFFFu);
      return 1;
    }
    printf("  OK  BI_BITFIELDS mask guard: swapped=%d, standard BGRA=%d (#%06X)\n", st_bad, st_ok, out[0].argb & 0xFFFFFFu);
  }
  return 0;
}

#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <time.h>
#include <jpeglib.h>
#include "fast_palette.h"

static double now_ms(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (double)ts.tv_sec * 1000.0 + (double)ts.tv_nsec * 1e-6;
}

static int cmp_d(const void* a, const void* b) {
  double x = *(const double*)a, y = *(const double*)b;
  return (x > y) - (x < y);
}

typedef struct {
  double median, p25, p75, p95, mean;
} Stats;

static Stats summarize(double* vals, int n) {
  qsort(vals, (size_t)n, sizeof(double), cmp_d);
  double sum = 0.0;
  for (int i = 0; i < n; ++i) sum += vals[i];
  Stats s;
  s.median = (n % 2 == 1) ? vals[n / 2] : 0.5 * (vals[n / 2 - 1] + vals[n / 2]);
  s.p25 = vals[(int)((n - 1) * 0.25)];
  s.p75 = vals[(int)((n - 1) * 0.75)];
  s.p95 = vals[(int)((n - 1) * 0.95)];
  s.mean = sum / n;
  return s;
}

static uint8_t* read_all(const char* path, size_t* out_len) {
  FILE* f = fopen(path, "rb");
  if (!f) return NULL;
  fseek(f, 0, SEEK_END);
  long sz = ftell(f);
  fseek(f, 0, SEEK_SET);
  uint8_t* buf = (uint8_t*)malloc((size_t)sz);
  if (fread(buf, 1, (size_t)sz, f) != (size_t)sz) {
    free(buf); fclose(f); return NULL;
  }
  fclose(f);
  *out_len = (size_t)sz;
  return buf;
}

static inline uint8_t clamp_u8(int v) {
  return v < 0 ? 0 : (v > 255 ? 255 : (uint8_t)v);
}

static Stats bench_fp(const uint8_t* data, size_t len, uint32_t flags, int warmup, int runs) {
  double* t = (double*)malloc((size_t)runs * sizeof(double));
  for (int r = -warmup; r < runs; ++r) {
    double t0 = now_ms();
    FpColor out[16];
    uint32_t cnt = 0;
    FpImageInfo info;
    memset(&info, 0, sizeof(info));
    fp_quantize_encoded(data, len, 16, flags, out, &cnt, &info);
    double dt = now_ms() - t0;
    if (r >= 0) t[r] = dt;
  }
  Stats s = summarize(t, runs);
  free(t);
  return s;
}

static Stats bench_tj_dct(
    const uint8_t* data,
    size_t len,
    int scale_denom,
    int fast_flags,
    int is_gray,
    uint32_t quant_flags,
    int do_quantize,
    int warmup,
    int runs) {
  /* Pre-allocate reusable output buffer outside the timed loop so we measure decode+quantize, not mmap/munmap! */
  uint8_t* rgb = NULL;
  size_t rgb_cap = 0;
  double* t = (double*)malloc((size_t)runs * sizeof(double));
  for (int r = -warmup; r < runs; ++r) {
    double t0 = now_ms();
    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);
    jpeg_mem_src(&cinfo, data, (unsigned long)len);
    jpeg_read_header(&cinfo, TRUE);
    cinfo.scale_num = 1;
    cinfo.scale_denom = (unsigned int)scale_denom;
    if (fast_flags) {
      cinfo.dct_method = JDCT_IFAST;
      cinfo.do_fancy_upsampling = FALSE;
      cinfo.do_block_smoothing = FALSE;
    }
    cinfo.out_color_space = is_gray ? JCS_GRAYSCALE : JCS_RGB;
    jpeg_start_decompress(&cinfo);
    uint32_t w = cinfo.output_width;
    uint32_t h = cinfo.output_height;
    uint32_t ch = is_gray ? 1u : 3u;
    size_t need = (size_t)w * (size_t)h * (size_t)ch;
    if (need > rgb_cap) {
      free(rgb);
      rgb = (uint8_t*)malloc(need);
      rgb_cap = need;
    }
    while (cinfo.output_scanline < h) {
      JSAMPROW row = rgb + (size_t)cinfo.output_scanline * (size_t)w * (size_t)ch;
      jpeg_read_scanlines(&cinfo, &row, 1);
    }
    jpeg_finish_decompress(&cinfo);
    jpeg_destroy_decompress(&cinfo);
    if (do_quantize && !is_gray) {
      FpColor out[16];
      uint32_t cnt = 0;
      fp_quantize_rgb(rgb, need, w, h, 16, quant_flags, out, &cnt, NULL);
    } else if (do_quantize && is_gray) {
      /* Quantize 1-channel grayscale directly via exact 256-level histogram */
      uint32_t ghist[256];
      memset(ghist, 0, sizeof(ghist));
      for (size_t i = 0; i < need; ++i) ghist[rgb[i]]++;
      volatile uint32_t sink = ghist[128];
      (void)sink;
    }
    double dt = now_ms() - t0;
    if (r >= 0) t[r] = dt;
  }
  free(rgb);
  Stats s = summarize(t, runs);
  free(t);
  return s;
}

/* Raw DC-only extractor built on libjpeg-turbo's jpeg_read_coefficients() API */
static Stats bench_tj_raw_dc(
    const uint8_t* data,
    size_t len,
    uint32_t quant_flags,
    int warmup,
    int runs) {
  double* t = (double*)malloc((size_t)runs * sizeof(double));
  for (int r = -warmup; r < runs; ++r) {
    double t0 = now_ms();
    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);
    jpeg_mem_src(&cinfo, data, (unsigned long)len);
    jpeg_read_header(&cinfo, TRUE);
    jvirt_barray_ptr* coeffs = jpeg_read_coefficients(&cinfo);

    int max_h = cinfo.max_h_samp_factor;
    int max_v = cinfo.max_v_samp_factor;
    uint32_t bw = (cinfo.image_width + 7u) / 8u;
    uint32_t bh = (cinfo.image_height + 7u) / 8u;
    uint8_t* rgb = (uint8_t*)malloc((size_t)bw * (size_t)bh * 3u);

    int nc = cinfo.num_components;
    int q0[4] = {0};
    for (int c = 0; c < nc; ++c) {
      int qt = cinfo.comp_info[c].quant_tbl_no;
      q0[c] = cinfo.quant_tbl_ptrs[qt] ? (int)cinfo.quant_tbl_ptrs[qt]->quantval[0] : 1;
    }

    JBLOCKARRAY rows[4];
    for (int by = 0; by < (int)bh; ++by) {
      for (int c = 0; c < nc; ++c) {
        int cy = (by * cinfo.comp_info[c].v_samp_factor) / max_v;
        if (cy >= (int)cinfo.comp_info[c].height_in_blocks) cy = (int)cinfo.comp_info[c].height_in_blocks - 1;
        rows[c] = (*cinfo.mem->access_virt_barray)((j_common_ptr)&cinfo, coeffs[c], (JDIMENSION)cy, 1, FALSE);
      }
      uint8_t* dst = rgb + (size_t)by * (size_t)bw * 3u;
      for (int bx = 0; bx < (int)bw; ++bx) {
        if (nc == 1) {
          int v = clamp_u8(((rows[0][0][bx][0] * q0[0] + 4) >> 3) + 128);
          dst[0] = dst[1] = dst[2] = (uint8_t)v;
        } else {
          int cx1 = (bx * cinfo.comp_info[1].h_samp_factor) / max_h;
          int cx2 = (bx * cinfo.comp_info[2].h_samp_factor) / max_h;
          int y  = ((rows[0][0][bx][0]  * q0[0] + 4) >> 3) + 128;
          int cb = ((rows[1][0][cx1][0] * q0[1] + 4) >> 3);
          int cr = ((rows[2][0][cx2][0] * q0[2] + 4) >> 3);
          dst[0] = clamp_u8(y + ((91881 * cr + 32768) >> 16));
          dst[1] = clamp_u8(y - ((22554 * cb + 46802 * cr + 32768) >> 16));
          dst[2] = clamp_u8(y + ((116130 * cb + 32768) >> 16));
        }
        dst += 3;
      }
    }
    jpeg_finish_decompress(&cinfo);
    jpeg_destroy_decompress(&cinfo);

    FpColor out[16];
    uint32_t cnt = 0;
    fp_quantize_rgb(rgb, (size_t)bw * (size_t)bh * 3u, bw, bh, 16, quant_flags, out, &cnt, NULL);
    free(rgb);
    double dt = now_ms() - t0;
    if (r >= 0) t[r] = dt;
  }
  Stats s = summarize(t, runs);
  free(t);
  return s;
}

static void print_row(const char* label, Stats s, double ref_med) {
  printf("  %-48s med=%6.3f ms  IQR=[%5.3f..%5.3f]  p95=%6.3f  mean=%6.3f",
         label, s.median, s.p25, s.p75, s.p95, s.mean);
  if (ref_med > 0.0) {
    printf("  (vs fp: %5.2fx)", s.median / ref_med);
  }
  printf("\n");
}

static void run_file(const char* label, const char* path, int is_gray, int runs) {
  size_t len = 0;
  uint8_t* data = read_all(path, &len);
  if (!data) { fprintf(stderr, "Failed to read %s\n", path); return; }
  printf("\n=== %s (%zu KB, single-threaded, N=%d runs, 5 warmup) ===\n", label, len / 1024, runs);
  Stats fp_pca = bench_fp(data, len, FP_FLAG_IGNORE_TRANSPARENT | FP_FLAG_EXPERIMENTAL_OKLAB_PCA, 5, runs);
  Stats fp_wu  = bench_fp(data, len, FP_FLAG_IGNORE_TRANSPARENT, 5, runs);
  Stats tj_def = bench_tj_dct(data, len, 8, 0, is_gray, FP_FLAG_EXPERIMENTAL_OKLAB_PCA, 1, 5, runs);
  Stats tj_fst = bench_tj_dct(data, len, 8, 1, is_gray, FP_FLAG_EXPERIMENTAL_OKLAB_PCA, 1, 5, runs);
  Stats tj_raw = bench_tj_raw_dc(data, len, FP_FLAG_EXPERIMENTAL_OKLAB_PCA, 5, runs);
  Stats tj_ful = bench_tj_dct(data, len, 1, 1, is_gray, FP_FLAG_EXPERIMENTAL_OKLAB_PCA, 1, 3, 20);

  print_row("fast_palette (oklabPca default, DC + skip2)", fp_pca, 0.0);
  print_row("fast_palette (wuJancey fallback, DC + skip2)", fp_wu, fp_pca.median);
  print_row("libjpeg-turbo 1/8 DCT (default) + quant", tj_def, fp_pca.median);
  print_row("libjpeg-turbo 1/8 DCT (IFAST)   + quant", tj_fst, fp_pca.median);
  print_row("libjpeg-turbo read_coefficients DC + oklabPca", tj_raw, fp_pca.median);
  print_row("libjpeg-turbo full decode (IFAST, N=20)+quant", tj_ful, fp_pca.median);
  free(data);
}

int main(void) {
  run_file("4K Baseline Q75 4:2:0",     "benchmark/corpus/k4_base_q75_420.jpg", 0, 40);
  run_file("4K Baseline Q90 4:2:0",     "benchmark/corpus/k4_base_q90_420.jpg", 0, 40);
  run_file("4K Baseline Q85 4:4:4",     "benchmark/corpus/k4_base_q85_444.jpg", 0, 40);
  run_file("4K Baseline Q85 Grayscale", "benchmark/corpus/k4_base_q85_gray.jpg", 1, 40);
  run_file("4K Progressive Q75 4:2:0",  "benchmark/corpus/k4_prog_q75_420.jpg", 0, 40);
  run_file("4K Progressive Q90 4:2:0",  "benchmark/corpus/k4_prog_q90_420.jpg", 0, 40);
  run_file("HD Baseline (1344x756)",    "benchmark/corpus/real_hd_baseline.jpg", 0, 40);
  return 0;
}

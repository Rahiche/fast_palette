#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <time.h>
#include <jpeglib.h>
#include "fast_palette.h"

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
  fread(buf, 1, (size_t)sz, f);
  fclose(f);
  *out_len = (size_t)sz;
  return buf;
}

static double bench_libjpeg_turbo(const uint8_t* data, size_t len, int scale_denom, int runs, int do_quantize) {
  double best = 1e9, sum = 0.0;
  for (int r = -2; r < runs; ++r) {
    double t0 = now_ms();
    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);
    jpeg_mem_src(&cinfo, data, (unsigned long)len);
    jpeg_read_header(&cinfo, TRUE);
    cinfo.scale_num = 1;
    cinfo.scale_denom = (unsigned int)scale_denom;
    cinfo.out_color_space = JCS_RGB;
    jpeg_start_decompress(&cinfo);
    uint32_t w = cinfo.output_width;
    uint32_t h = cinfo.output_height;
    uint8_t* rgb = (uint8_t*)malloc((size_t)w * (size_t)h * 3u);
    while (cinfo.output_scanline < h) {
      JSAMPROW row = rgb + (size_t)cinfo.output_scanline * (size_t)w * 3u;
      jpeg_read_scanlines(&cinfo, &row, 1);
    }
    jpeg_finish_decompress(&cinfo);
    jpeg_destroy_decompress(&cinfo);
    if (do_quantize) {
      FpColor out[16];
      uint32_t cnt = 0;
      fp_quantize_rgb(rgb, (size_t)w * (size_t)h * 3u, w, h, 16, 0, out, &cnt, NULL);
    }
    free(rgb);
    double dt = now_ms() - t0;
    if (r >= 0) {
      if (dt < best) best = dt;
      sum += dt;
    }
  }
  return sum / runs;
}

static double bench_fast_palette(const uint8_t* data, size_t len, uint32_t flags, int runs) {
  double sum = 0.0;
  for (int r = -2; r < runs; ++r) {
    double t0 = now_ms();
    FpColor out[16];
    uint32_t cnt = 0;
    FpImageInfo info = {0};
    fp_quantize_encoded(data, len, 16, flags, out, &cnt, &info);
    double dt = now_ms() - t0;
    if (r >= 0) sum += dt;
  }
  return sum / runs;
}

static void run_file(const char* label, const char* path) {
  size_t len = 0;
  uint8_t* data = read_all(path, &len);
  if (!data) { printf("Failed to read %s\n", path); return; }
  printf("\n=== %s (%zu KB) ===\n", label, len / 1024);
  double t_fp_dc   = bench_fast_palette(data, len, FP_FLAG_IGNORE_TRANSPARENT, 15);
  double t_fp_wu   = bench_fast_palette(data, len, FP_FLAG_IGNORE_TRANSPARENT | FP_FLAG_WU_ONLY, 15);
  double t_tj_1_8  = bench_libjpeg_turbo(data, len, 8, 15, 0);
  double t_tj_1_8q = bench_libjpeg_turbo(data, len, 8, 15, 1);
  double t_tj_full = bench_libjpeg_turbo(data, len, 1, 8, 0);
  double t_tj_fq   = bench_libjpeg_turbo(data, len, 1, 8, 1);
  printf("  fast_palette (zero-dep C99 DC-only + Oklab TIE-Jancey): %7.3f ms\n", t_fp_dc);
  printf("  fast_palette (zero-dep C99 DC-only + Wu-only):          %7.3f ms\n", t_fp_wu);
  printf("  libjpeg-turbo 3.1.3 (NEON 1/8 DCT decode only):         %7.3f ms\n", t_tj_1_8);
  printf("  libjpeg-turbo 3.1.3 (NEON 1/8 DCT + Oklab quantize):    %7.3f ms  (fast_palette %.2fx)\n", t_tj_1_8q, t_tj_1_8q / t_fp_dc);
  printf("  libjpeg-turbo 3.1.3 (NEON full decode only):            %7.3f ms\n", t_tj_full);
  printf("  libjpeg-turbo 3.1.3 (NEON full decode + Oklab quant):   %7.3f ms  (fast_palette %.2fx)\n", t_tj_fq, t_tj_fq / t_fp_dc);
  free(data);
}

int main(int argc, char** argv) {
  if (argc < 3) return 1;
  run_file("4K Baseline JPEG (3840x2160)", argv[1]);
  run_file("4K Progressive JPEG (3840x2160)", argv[2]);
  if (argc >= 4) run_file("HD Baseline JPEG (1344x756)", argv[3]);
  return 0;
}

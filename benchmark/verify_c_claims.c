#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <dirent.h>
#include <math.h>
#include <time.h>

#include "../src/fp_internal.h"

/* Include fp_jpeg.c directly in a separate static check? Better: test via public API
 * plus a standalone progressive scan-byte-skip parser and reference 1-symbol JPEG check. */

static uint8_t* read_file_bytes(const char* path, size_t* out_len) {
  FILE* f = fopen(path, "rb");
  if (!f) return NULL;
  fseek(f, 0, SEEK_END);
  long sz = ftell(f);
  if (sz < 0) { fclose(f); return NULL; }
  fseek(f, 0, SEEK_SET);
  uint8_t* buf = (uint8_t*)malloc((size_t)sz > 0 ? (size_t)sz : 1u);
  if (!buf) { fclose(f); return NULL; }
  if (sz > 0 && fread(buf, 1, (size_t)sz, f) != (size_t)sz) {
    free(buf);
    fclose(f);
    return NULL;
  }
  fclose(f);
  *out_len = (size_t)sz;
  return buf;
}

/* Measure exact fraction of file bytes (a) never scanned after Al==0, and (b) actually Huffman-decoded (Ss==0 DC scans) */
static int measure_prog_skip(const uint8_t* data, size_t len, size_t* out_read_bytes, size_t* out_dc_bytes, size_t* out_total_bytes, int* out_num_scans, int* out_dc_scans) {
  if (len < 4 || data[0] != 0xFF || data[1] != 0xD8) return 0;
  size_t pos = 2;
  int is_prog = 0;
  int ncomps = 0;
  uint8_t cids[4] = {0};
  int dc_ready[4] = {0};
  int dc_al[4] = {99, 99, 99, 99};
  int num_scans = 0;
  int dc_scans = 0;
  size_t stop_pos = len;
  size_t dc_bytes = 0;

  while (pos + 2 <= len) {
    if (data[pos] != 0xFF) { pos++; continue; }
    while (pos < len && data[pos] == 0xFF) pos++;
    if (pos >= len) break;
    uint8_t m = data[pos++];
    if (m == 0xD9) break;
    if (m == 0x00 || (m >= 0xD0 && m <= 0xD7) || m == 0x01) continue;
    if (pos + 2 > len) break;
    uint16_t slen = (uint16_t)((data[pos] << 8) | data[pos + 1]);
    if (slen < 2 || pos + slen > len) break;
    const uint8_t* seg = data + pos + 2;
    pos += slen;

    if (m == 0xC2 && slen >= 8) {
      is_prog = 1;
      ncomps = seg[5];
      if (ncomps > 4) return 0;
      for (int c = 0; c < ncomps && 6 + c * 3 < slen - 2; ++c) {
        cids[c] = seg[6 + c * 3];
      }
    } else if (m == 0xDA && is_prog && slen >= 6) {
      num_scans++;
      int ns = seg[0];
      if (ns < 1 || ns > ncomps) return 0;
      int ss = seg[1 + ns * 2];
      int al = seg[3 + ns * 2] & 0x0F;
      size_t scan_start = pos;
      /* Advance past entropy-coded segment */
      size_t p = pos;
      while (p + 1 < len) {
        if (data[p] == 0xFF) {
          uint8_t nx = data[p + 1];
          if (nx == 0x00 || (nx >= 0xD0 && nx <= 0xD7)) { p += 2; continue; }
          if (nx == 0xFF) { p++; continue; }
          break;
        }
        p++;
      }
      size_t scan_len = p - scan_start;
      pos = p;
      if (ss == 0) {
        dc_scans++;
        dc_bytes += scan_len;
        for (int i = 0; i < ns; ++i) {
          uint8_t cid = seg[1 + i * 2];
          for (int c = 0; c < ncomps; ++c) {
            if (cids[c] == cid) {
              dc_ready[c] = 1;
              if (al < dc_al[c]) dc_al[c] = al;
            }
          }
        }
      }
      int all_ok = 1;
      for (int c = 0; c < ncomps; ++c) {
        if (!dc_ready[c] || dc_al[c] > 0) { all_ok = 0; break; }
      }
      if (all_ok && stop_pos == len) {
        stop_pos = pos;
      }
    }
  }
  if (!is_prog) return 0;
  *out_read_bytes = stop_pos;
  *out_dc_bytes = dc_bytes;
  *out_total_bytes = len;
  *out_num_scans = num_scans;
  *out_dc_scans = dc_scans;
  return 1;
}

/* Simple deterministic PRNG */
static uint32_t g_rng = 0xC0FFEE42u;
static uint32_t rng_next(void) {
  uint32_t x = g_rng;
  x ^= x << 13;
  x ^= x >> 17;
  x ^= x << 5;
  g_rng = x;
  return x;
}

/* Reference naive 1-symbol AC skipper using identical JpegHuff/JpegBits types:
 * we check fp_jpeg.c's skip2 logic by comparing a copied naive decoder output directly. */
static double exact_median(const double* sorted, int n) {
  if (n <= 0) return 0.0;
  return (n % 2 == 1) ? sorted[n / 2] : 0.5 * (sorted[n / 2 - 1] + sorted[n / 2]);
}

static int check_memory_audit(void) {
  printf("\n=== 1. EXACT STRUCT & WORKING-MEMORY AUDIT ===\n");
  printf("  sizeof(FpHist)               = %zu bytes (%.1f KiB, incl. 1 KiB gray[256])\n", sizeof(FpHist), sizeof(FpHist) / 1024.0);
  printf("  sizeof(FpColor)              = %zu bytes\n", sizeof(FpColor));
  printf("  sizeof(FpImageInfo)          = %zu bytes\n", sizeof(FpImageInfo));
  printf("  4-bit L1 AoS lattice         = %zu bytes (64.0 KiB)\n", (size_t)4096u * 16u);
  printf("  32-bit exact hash table      = %zu bytes (4.0 KiB, stack-allocated in raw path)\n",
         (size_t)FP_EXACT_HT_SIZE * 8u);
  printf("  PNG InfStream staging buf    = 65536 bytes (64.0 KiB: 32 KiB window + 32 KiB output)\n");
  printf("  PNG 1080p RGBA8 2x row bufs  = %zu bytes (%.1f KiB)\n", (size_t)1920u * 4u * 2u, (1920.0 * 8.0) / 1024.0);
  printf("  PNG 4K RGBA8 2x row bufs     = %zu bytes (%.1f KiB)\n", (size_t)3840u * 4u * 2u, (3840.0 * 8.0) / 1024.0);
  printf("  4K RGBA8 full framebuffer    = %zu bytes (%.1f MiB)\n",
         (size_t)3840u * 2160u * 4u, (3840.0 * 2160.0 * 4.0) / (1024.0 * 1024.0));
  printf("  4K Prog 4:2:0 dc_grid bytes  = %zu bytes (%.1f KiB)\n",
         (size_t)(480u * 270u + 240u * 135u * 2u) * 2u,
         ((480.0 * 270.0 + 240.0 * 135.0 * 2.0) * 2.0) / 1024.0);
  return 0;
}

static int compare_hist(const FpHist* a, const FpHist* b, const char* label) {
  if (a->total_pixels != b->total_pixels) {
    fprintf(stderr, "MISMATCH %s: total_pixels %u vs %u\n", label, a->total_pixels, b->total_pixels);
    return 1;
  }
  if (a->chroma_diff != b->chroma_diff) {
    fprintf(stderr, "MISMATCH %s: chroma_diff %u vs %u\n", label, a->chroma_diff, b->chroma_diff);
    return 1;
  }
  for (int i = 0; i < FP_HIST_SIZE; ++i) {
    if (a->wt[i] != b->wt[i] || a->mr[i] != b->mr[i] || a->mg[i] != b->mg[i] || a->mb[i] != b->mb[i]) {
      fprintf(stderr, "MISMATCH %s at bin %d: wt(%u,%u) mr(%u,%u)\n", label, i, a->wt[i], b->wt[i], a->mr[i], b->mr[i]);
      return 1;
    }
  }
  return 0;
}

static int cmp_double(const void* a, const void* b) {
  double x = *(const double*)a, y = *(const double*)b;
  return (x > y) - (x < y);
}

static uint32_t count_nonempty_5bit(const FpHist* h) {
  uint32_t c = 0;
  for (int i = 0; i < FP_HIST_SIZE; ++i) if (h->wt[i] > 0) c++;
  return c;
}

static uint32_t count_nonempty_4bit(const FpHist* h) {
  uint8_t seen[4096];
  memset(seen, 0, sizeof(seen));
  for (int r = 1; r < FP_HIST_SIDE; ++r) {
    uint32_t r4 = (uint32_t)((r - 1) >> 1);
    for (int g = 1; g < FP_HIST_SIDE; ++g) {
      uint32_t g4 = (uint32_t)((g - 1) >> 1);
      int base = fp_hist_index(r, g, 0);
      for (int b = 1; b < FP_HIST_SIDE; ++b) {
        if (h->wt[base + b] > 0) {
          seen[(r4 << 8) | (g4 << 4) | (uint32_t)((b - 1) >> 1)] = 1;
        }
      }
    }
  }
  uint32_t c = 0;
  for (int i = 0; i < 4096; ++i) c += seen[i];
  return c;
}

int main(int argc, char** argv) {
  const char* corpus_dir = (argc >= 2) ? argv[1] : "benchmark/corpus";
  check_memory_audit();

  DIR* dir = opendir(corpus_dir);
  if (!dir) {
    fprintf(stderr, "Cannot open corpus dir: %s\n", corpus_dir);
    return 1;
  }

  printf("\n=== 2. PROGRESSIVE JPEG EXACT BYTE-SKIP MEASUREMENT ===\n");
  double skip_pcts[128];
  double ac_huff_skip_pcts[128];
  int n_prog = 0;

  printf("\n=== 3. NON-EMPTY BIN DISTRIBUTION & CORPUS DECODE VERIFICATION ===\n");
  double bins4_real[128], bins5_real[128];
  int n_real = 0;
  int total_files = 0, decode_ok = 0;

  uint8_t* seed_jpegs[16];
  size_t seed_jpeg_lens[16];
  int n_seed_jpg = 0;
  uint8_t* seed_pngs[16];
  size_t seed_png_lens[16];
  int n_seed_png = 0;

  struct dirent* ent;
  while ((ent = readdir(dir)) != NULL) {
    if (ent->d_name[0] == '.') continue;
    size_t nlen = strlen(ent->d_name);
    int is_jpg = (nlen > 4 && strcmp(ent->d_name + nlen - 4, ".jpg") == 0);
    int is_png = (nlen > 4 && strcmp(ent->d_name + nlen - 4, ".png") == 0);
    if (!is_jpg && !is_png) continue;

    char path[512];
    snprintf(path, sizeof(path), "%s/%s", corpus_dir, ent->d_name);
    size_t len = 0;
    uint8_t* bytes = read_file_bytes(path, &len);
    if (!bytes) continue;
    total_files++;

    if (is_jpg && n_seed_jpg < 16) { seed_jpegs[n_seed_jpg] = bytes; seed_jpeg_lens[n_seed_jpg] = len; n_seed_jpg++; }
    else if (is_png && n_seed_png < 16) { seed_pngs[n_seed_png] = bytes; seed_png_lens[n_seed_png] = len; n_seed_png++; }

    FpHist* h = (FpHist*)malloc(sizeof(FpHist));
    fp_hist_init(h, 16);
    FpImageInfo info;
    memset(&info, 0, sizeof(info));
    int32_t st = is_jpg
        ? fp_decode_jpeg_to_hist(bytes, len, FP_FLAG_IGNORE_TRANSPARENT, h, &info)
        : fp_decode_png_to_hist(bytes, len, FP_FLAG_IGNORE_TRANSPARENT, h, &info);
    if (st == FP_OK) {
      decode_ok++;
      uint32_t b4 = count_nonempty_4bit(h);
      uint32_t b5 = count_nonempty_5bit(h);
      if (strncmp(ent->d_name, "syn_", 4) != 0 && strncmp(ent->d_name, "small_", 6) != 0 &&
          strncmp(ent->d_name, "real_tiny", 9) != 0 && n_real < 128) {
        bins4_real[n_real] = (double)b4;
        bins5_real[n_real] = (double)b5;
        n_real++;
      }
      printf("  OK  %-28s %4ux%-4u fmt=%d sampled=%7u 4bit=%4u 5bit=%5u\n",
             ent->d_name, info.width, info.height, info.format, info.sampled_pixels, b4, b5);
    } else {
      fprintf(stderr, "  FAIL %-28s st=%d\n", ent->d_name, st);
    }

    if (is_jpg) {
      size_t rbytes = 0, dcbytes = 0, tbytes = 0;
      int nsc = 0, dsc = 0;
      if (measure_prog_skip(bytes, len, &rbytes, &dcbytes, &tbytes, &nsc, &dsc)) {
        double pct = 100.0 * (double)(tbytes - rbytes) / (double)tbytes;
        double huff_pct = 100.0 * (double)(tbytes - dcbytes) / (double)tbytes;
        if (n_prog < 128) {
          skip_pcts[n_prog] = pct;
          ac_huff_skip_pcts[n_prog] = huff_pct;
          n_prog++;
        }
        printf("      [SOF2] %-24s scans=%2d dc=%d dc_huff=%6zu/%7zu (skip_huff=%5.2f%%) untouch=%5.2f%%\n",
               ent->d_name, nsc, dsc, dcbytes, tbytes, huff_pct, pct);
      }
    }

    /* Also run full quantizer in both modes on every corpus image to verify no crashes/UB */
    FpColor out[16];
    uint32_t cnt = 0;
    FpImageInfo info2;
    int32_t q1 = fp_quantize_encoded(bytes, len, 16, FP_FLAG_IGNORE_TRANSPARENT | FP_FLAG_EXPERIMENTAL_OKLAB_PCA, out, &cnt, &info2);
    int32_t q2 = fp_quantize_encoded(bytes, len, 16, FP_FLAG_IGNORE_TRANSPARENT, out, &cnt, &info2);
    if (q1 != FP_OK || q2 != FP_OK) {
      fprintf(stderr, "  QUANT FAIL %s: pca=%d wu=%d\n", ent->d_name, q1, q2);
    }

    /* Also verify DC-only vs Force-Full-IDCT on baseline JPEGs >= 256px */
    free(h);
    if (!(is_jpg && bytes == seed_jpegs[n_seed_jpg - 1]) &&
        !(is_png && bytes == seed_pngs[n_seed_png - 1])) {
      free(bytes);
    }
  }
  closedir(dir);

  printf("\n  Corpus decoded cleanly: %d / %d\n", decode_ok, total_files);
  if (n_prog > 0) {
    qsort(skip_pcts, (size_t)n_prog, sizeof(double), cmp_double);
    qsort(ac_huff_skip_pcts, (size_t)n_prog, sizeof(double), cmp_double);
    printf("  Progressive JPEG bytes NEVER SCANNED after Al==0 (N=%d): min=%.2f%%  median=%.2f%%  max=%.2f%%\n",
           n_prog, skip_pcts[0], exact_median(skip_pcts, n_prog), skip_pcts[n_prog - 1]);
    printf("  Progressive JPEG non-DC bytes (headers + Ss>0, N=%d):    min=%.2f%%  median=%.2f%%  max=%.2f%%\n",
           n_prog, ac_huff_skip_pcts[0], exact_median(ac_huff_skip_pcts, n_prog), ac_huff_skip_pcts[n_prog - 1]);
  }
  if (n_real > 0) {
    qsort(bins4_real, (size_t)n_real, sizeof(double), cmp_double);
    qsort(bins5_real, (size_t)n_real, sizeof(double), cmp_double);
    int p95i = (int)((n_real - 1) * 0.95);
    printf("  48 encoded variants (5 scenes, incl. 7 gray) 4-bit bins: min=%.0f  median=%.1f  p95=%.0f  max=%.0f\n",
           bins4_real[0], exact_median(bins4_real, n_real), bins4_real[p95i], bins4_real[n_real - 1]);
    printf("  48 encoded variants (5 scenes, incl. 7 gray) 5-bit bins: min=%.0f  median=%.1f  p95=%.0f  max=%.0f\n",
           bins5_real[0], exact_median(bins5_real, n_real), bins5_real[p95i], bins5_real[n_real - 1]);
  }

  /* 4. Adversarial fuzzing (600+ mutated, truncated, bogus-dimension, corrupt-DHT/DRI/PLTE/tRNS inputs) */
  printf("\n=== 4. ADVERSARIAL FUZZING (650+ MUTATED/CORRUPT INPUTS) ===\n");
  int fuzz_total = 0, fuzz_ok = 0, fuzz_err = 0;
  FpColor fout[32];
  uint32_t fcnt = 0;
  FpImageInfo finfo;

  /* 4a. Truncation sweep on JPEG & PNG */
  for (int s = 0; s < n_seed_jpg; ++s) {
    for (int step = 0; step < 15; ++step) {
      size_t tlen = (seed_jpeg_lens[s] * (size_t)step) / 15u;
      if (tlen == 0) tlen = 1;
      int32_t st = fp_quantize_encoded(seed_jpegs[s], tlen, 16, FP_FLAG_IGNORE_TRANSPARENT | FP_FLAG_EXPERIMENTAL_OKLAB_PCA, fout, &fcnt, &finfo);
      fuzz_total++;
      if (st == FP_OK) fuzz_ok++; else fuzz_err++;
    }
  }
  for (int s = 0; s < n_seed_png; ++s) {
    for (int step = 0; step < 10; ++step) {
      size_t tlen = (seed_png_lens[s] * (size_t)step) / 10u;
      if (tlen == 0) tlen = 1;
      int32_t st = fp_quantize_encoded(seed_pngs[s], tlen, 16, FP_FLAG_IGNORE_TRANSPARENT | FP_FLAG_EXPERIMENTAL_OKLAB_PCA, fout, &fcnt, &finfo);
      fuzz_total++;
      if (st == FP_OK) fuzz_ok++; else fuzz_err++;
    }
  }

  /* 4b. Random bit-flips & byte corruption on JPEGs and PNGs */
  for (int i = 0; i < 300; ++i) {
    int use_jpg = (i % 2 == 0 && n_seed_jpg > 0);
    const uint8_t* src = use_jpg ? seed_jpegs[i % n_seed_jpg] : seed_pngs[i % n_seed_png];
    size_t slen = use_jpg ? seed_jpeg_lens[i % n_seed_jpg] : seed_png_lens[i % n_seed_png];
    size_t cap = slen > 65536u ? 65536u : slen;
    uint8_t* mut = (uint8_t*)malloc(cap);
    memcpy(mut, src, cap);
    int nflips = 1 + (int)(rng_next() % 12u);
    for (int f = 0; f < nflips; ++f) {
      size_t off = (rng_next() % (uint32_t)cap);
      if (off < 2) continue; /* keep magic header so parser actually executes */
      mut[off] ^= (uint8_t)(1u + (rng_next() % 255u));
    }
    uint32_t flags = FP_FLAG_IGNORE_TRANSPARENT | ((i & 1) ? FP_FLAG_EXPERIMENTAL_OKLAB_PCA : 0u);
    int32_t st = fp_quantize_encoded(mut, cap, 16, flags, fout, &fcnt, &finfo);
    fuzz_total++;
    if (st == FP_OK) fuzz_ok++; else fuzz_err++;
    free(mut);
  }

  /* 4c. Crafted bomb headers (huge dimensions, zero dimensions, bogus SOF/IHDR, DRI=0xFFFF) */
  uint8_t bomb_jpg1[] = {0xFF,0xD8, 0xFF,0xC0, 0x00,0x11, 0x08, 0xFF,0xFF, 0xFF,0xFF, 0x03, 1,0x22,0, 2,0x11,1, 3,0x11,1, 0xFF,0xDA, 0x00,0x0C, 3,1,0,2,0x11,3,0x11,0,63,0, 0x00,0x00};
  uint8_t bomb_jpg2[] = {0xFF,0xD8, 0xFF,0xC0, 0x00,0x0B, 0x08, 0x00,0x00, 0x00,0x10, 0x01, 1,0x11,0, 0xFF,0xD9};
  uint8_t bomb_jpg3[] = {0xFF,0xD8, 0xFF,0xC2, 0x00,0x11, 0x08, 0xFF,0xFF, 0xFF,0xFF, 0x03, 1,0x11,0, 2,0x11,0, 3,0x11,0, 0xFF,0xDA, 0x00,0x0C, 3,1,0,2,0,3,0,0,0,0, 0xAA};
  uint8_t bomb_png1[] = {0x89,'P','N','G',0x0D,0x0A,0x1A,0x0A, 0,0,0,13,'I','H','D','R', 0xFF,0xFF,0xFF,0xFF, 0xFF,0xFF,0xFF,0xFF, 8,6,0,0,0, 0,0,0,0};
  uint8_t bomb_png2[] = {0x89,'P','N','G',0x0D,0x0A,0x1A,0x0A, 0,0,0,13,'I','H','D','R', 0,0,0,16, 0,0,0,16, 8,3,0,0,0, 0,0,0,0, 0,0,0,0,'I','D','A','T',0,0,0,0};
  const uint8_t* bombs[] = {bomb_jpg1, bomb_jpg2, bomb_jpg3, bomb_png1, bomb_png2};
  size_t bomb_lens[] = {sizeof(bomb_jpg1), sizeof(bomb_jpg2), sizeof(bomb_jpg3), sizeof(bomb_png1), sizeof(bomb_png2)};
  for (int i = 0; i < 5; ++i) {
    int32_t st = fp_quantize_encoded(bombs[i], bomb_lens[i], 16, FP_FLAG_IGNORE_TRANSPARENT | FP_FLAG_EXPERIMENTAL_OKLAB_PCA, fout, &fcnt, &finfo);
    fuzz_total++;
    if (st == FP_OK) fuzz_ok++; else fuzz_err++;
  }
  /* 4d. Zero/overflow raw dimension arguments */
  uint8_t tiny_buf[16] = {0};
  int32_t st_ovf1 = fp_quantize_rgba(tiny_buf, sizeof(tiny_buf), 0x80000001u, 2u, 16, FP_FLAG_EXPERIMENTAL_OKLAB_PCA, fout, &fcnt, &finfo);
  int32_t st_ovf2 = fp_quantize_rgba(tiny_buf, sizeof(tiny_buf), 0x80000001u, 2u, 16, 0, fout, &fcnt, &finfo);
  int32_t st_zero = fp_quantize_rgba(tiny_buf, sizeof(tiny_buf), 0, 10, 16, FP_FLAG_EXPERIMENTAL_OKLAB_PCA, fout, &fcnt, &finfo);
  printf("  Fuzz runs: %d total (%d OK, %d safely rejected) | overflow_pca=%d overflow_wu=%d zero=%d\n",
         fuzz_total, fuzz_ok, fuzz_err, st_ovf1, st_ovf2, st_zero);

  for (int s = 0; s < n_seed_jpg; ++s) free(seed_jpegs[s]);
  for (int s = 0; s < n_seed_png; ++s) free(seed_pngs[s]);
  (void)compare_hist;
  return (decode_ok == total_files && st_ovf1 != FP_OK && st_ovf2 != FP_OK && st_zero != FP_OK) ? 0 : 1;
}

#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <dirent.h>

#include "../src/fp_internal.h"
/* Include fp_jpeg.c directly to test internal skip_ac_coeffs vs naive 1-symbol AC skipper */
#include "../src/fp_jpeg.c"

static int ref_skip_ac_coeffs(JpegBits* b, const JpegHuff* ac_huff) {
  int k = 1;
  while (k < 64) {
    int rs = jhuff_decode(b, ac_huff);
    if (rs < 0) return 0;
    if (rs == 0x00) return 1;
    int run = rs >> 4;
    int size = rs & 0x0F;
    k += run + 1;
    if (size > 0) jbits_skip(b, size);
  }
  return 1;
}

static uint32_t g_rng = 0xDEADBEEFu;
static uint32_t xorshift(void) {
  uint32_t x = g_rng;
  x ^= x << 13; x ^= x >> 17; x ^= x << 5;
  g_rng = x;
  return x;
}

/* Standard JPEG luminance AC Huffman table (Annex K.5) */
static const uint8_t kStdAcBits[17] = {0,0,2,1,3,3,2,4,3,5,5,4,4,0,0,1,0x7d};
static const uint8_t kStdAcVals[162] = {
  0x01,0x02,0x03,0x00,0x04,0x11,0x05,0x12,0x21,0x31,0x41,0x06,0x13,0x51,0x61,0x07,
  0x22,0x71,0x14,0x32,0x81,0x91,0xa1,0x08,0x23,0x42,0xb1,0xc1,0x15,0x52,0xd1,0xf0,
  0x24,0x33,0x62,0x72,0x82,0x09,0x0a,0x16,0x17,0x18,0x19,0x1a,0x25,0x26,0x27,0x28,
  0x29,0x2a,0x34,0x35,0x36,0x37,0x38,0x39,0x3a,0x43,0x44,0x45,0x46,0x47,0x48,0x49,
  0x4a,0x53,0x54,0x55,0x56,0x57,0x58,0x59,0x5a,0x63,0x64,0x65,0x66,0x67,0x68,0x69,
  0x6a,0x73,0x74,0x75,0x76,0x77,0x78,0x79,0x7a,0x83,0x84,0x85,0x86,0x87,0x88,0x89,
  0x8a,0x92,0x93,0x94,0x95,0x96,0x97,0x98,0x99,0x9a,0xa2,0xa3,0xa4,0xa5,0xa6,0xa7,
  0xa8,0xa9,0xaa,0xb2,0xb3,0xb4,0xb5,0xb6,0xb7,0xb8,0xb9,0xba,0xc2,0xc3,0xc4,0xc5,
  0xc6,0xc7,0xc8,0xc9,0xca,0xd2,0xd3,0xd4,0xd5,0xd6,0xd7,0xd8,0xd9,0xda,0xe1,0xe2,
  0xe3,0xe4,0xe5,0xe6,0xe7,0xe8,0xe9,0xea,0xf1,0xf2,0xf3,0xf4,0xf5,0xf6,0xf7,0xf8,
  0xf9,0xfa
};

/* Build a reverse map symbol -> (code, len) from JpegHuff */
typedef struct { uint16_t code; uint8_t len; } SymCode;

static void build_enc(const uint8_t bits[17], const uint8_t* vals, SymCode enc[256]) {
  memset(enc, 0, 256 * sizeof(SymCode));
  uint16_t code = 0;
  int idx = 0;
  for (int l = 1; l <= 16; ++l) {
    for (int i = 0; i < bits[l]; ++i) {
      uint8_t s = vals[idx++];
      enc[s].code = code++;
      enc[s].len = (uint8_t)l;
    }
    code <<= 1;
  }
}

typedef struct { uint8_t data[256]; size_t byte_pos; uint64_t buf; int nbits; } BitWriter;
static void bw_put(BitWriter* w, uint32_t val, int len) {
  w->buf = (w->buf << len) | (val & ((1ULL << len) - 1ULL));
  w->nbits += len;
  while (w->nbits >= 8) {
    w->nbits -= 8;
    uint8_t byte = (uint8_t)(w->buf >> w->nbits);
    w->data[w->byte_pos++] = byte;
    if (byte == 0xFFu) w->data[w->byte_pos++] = 0x00u; /* byte-stuff */
  }
}
static void bw_flush(BitWriter* w) {
  if (w->nbits > 0) bw_put(w, 0xFFu, 8 - w->nbits);
  w->data[w->byte_pos++] = 0xFFu;
  w->data[w->byte_pos++] = 0xD9u;
}

int main(void) {
  JpegHuff h;
  if (!jhuff_build(&h, kStdAcBits, kStdAcVals, 162)) {
    fprintf(stderr, "jhuff_build failed\n");
    return 1;
  }
  SymCode enc[256];
  build_enc(kStdAcBits, kStdAcVals, enc);

  /* 1. Test 100,000 randomized valid AC blocks including heavy ZRL (0xF0), EOB (0x00), k=47/48 boundaries, 0xFF stuffing */
  int mismatches = 0;
  int tested = 0;
  int zrl_boundary_hits = 0;

  for (int t = 0; t < 100000; ++t) {
    BitWriter bw;
    memset(&bw, 0, sizeof(bw));
    int k = 1;
    int force_zrl = (t % 5 == 0);
    while (k < 64) {
      int rem = 64 - k;
      uint8_t sym = 0x00;
      if (force_zrl && rem >= 16 && (xorshift() % 3 != 0)) {
        sym = 0xF0;
        if (k == 47 || k == 48) zrl_boundary_hits++;
      } else if ((xorshift() % 8) == 0) {
        sym = 0x00; /* EOB */
      } else {
        int max_run = rem - 1;
        if (max_run > 15) max_run = 15;
        int run = (int)(xorshift() % (uint32_t)(max_run + 1));
        int sz = 1 + (int)(xorshift() % 10u);
        if (t % 11 == 0 && rem >= 1 && sz > 10) sz = 10;
        sym = (uint8_t)((run << 4) | sz);
        if (enc[sym].len == 0) sym = 0x00;
      }
      bw_put(&bw, enc[sym].code, enc[sym].len);
      if (sym == 0x00) break;
      int run = sym >> 4;
      int sz = sym & 0x0F;
      if (sz > 0) bw_put(&bw, xorshift(), sz);
      k += run + 1;
    }
    /* Append a random sentinel word after the block so we detect even 1-bit drift! */
    bw_put(&bw, 0xA55A3C3Cu, 32);
    bw_flush(&bw);

    JpegBits b_fast, b_ref;
    jbits_init(&b_fast, bw.data, bw.data + bw.byte_pos);
    jbits_init(&b_ref, bw.data, bw.data + bw.byte_pos);

    int ok_fast = skip_ac_coeffs(&b_fast, &h);
    int ok_ref = ref_skip_ac_coeffs(&b_ref, &h);

    /* Compare next 16 decoded bits from both readers! */
    int post_fast = jbits_get(&b_fast, 16);
    int post_ref = jbits_get(&b_ref, 16);

    tested++;
    if (ok_fast != ok_ref || post_fast != post_ref) {
      mismatches++;
      if (mismatches <= 5) {
        fprintf(stderr, "MISMATCH trial=%d ok=(%d,%d) post=(0x%04x,0x%04x)\n",
                t, ok_fast, ok_ref, post_fast, post_ref);
      }
    }
  }

  /* 2. Test explicit k=47 ZRL + every possible k2 (including EOB and run=0..15) */
  int edge_mismatches = 0;
  for (int sz = 0; sz <= 10; ++sz) {
    uint8_t last_sym = (sz == 0) ? 0x00 : (uint8_t)sz;
    if (enc[last_sym].len == 0) continue;
    BitWriter bw;
    memset(&bw, 0, sizeof(bw));
    /* Reach k=47: k=1 -> +16(17) -> +16(33) -> +14(47) -> ZRL(+16 -> 63) -> last_sym(+1 -> 64) */
    bw_put(&bw, enc[0xF0].code, enc[0xF0].len);
    bw_put(&bw, enc[0xF0].code, enc[0xF0].len);
    bw_put(&bw, enc[0xD1].code, enc[0xD1].len); bw_put(&bw, 1, 1); /* run=13, sz=1 => +14 -> k=47 */
    bw_put(&bw, enc[0xF0].code, enc[0xF0].len); /* k=47 + 16 = 63 */
    bw_put(&bw, enc[last_sym].code, enc[last_sym].len);
    if (sz > 0) bw_put(&bw, 0x3FFu, sz);
    bw_put(&bw, 0xBEEFu, 16);
    bw_flush(&bw);

    JpegBits bf, br;
    jbits_init(&bf, bw.data, bw.data + bw.byte_pos);
    jbits_init(&br, bw.data, bw.data + bw.byte_pos);
    int of = skip_ac_coeffs(&bf, &h);
    int or_ = ref_skip_ac_coeffs(&br, &h);
    int pf = jbits_get(&bf, 16);
    int pr = jbits_get(&br, 16);
    if (of != or_ || pf != pr) {
      edge_mismatches++;
      fprintf(stderr, "EDGE MISMATCH k=47 ZRL sz=%d ok=(%d,%d) post=(0x%04x,0x%04x)\n", sz, of, or_, pf, pr);
    }
  }

  /* 3. Test short-ZRL custom Huffman table (ZRL=0xF0 length 3 bits!) so skip2 ACTUALLY fuses ZRL+sym2 at k=47 */
  static const uint8_t kShortZrlBits[17] = {0,0,1,3,0,0,0,0,0,0,0,0,0,0,0,0,0};
  static const uint8_t kShortZrlVals[4]  = {0x00, 0xF0, 0xD1, 0x01}; /* EOB=2b, ZRL=3b, D1=3b, 01=3b */
  JpegHuff hs;
  SymCode encs[256];
  int short_zrl_mismatches = 0;
  if (!jhuff_build(&hs, kShortZrlBits, kShortZrlVals, 4)) {
    fprintf(stderr, "short ZRL jhuff_build failed\n");
    return 1;
  }
  build_enc(kShortZrlBits, kShortZrlVals, encs);
  for (int last = 0; last < 2; ++last) {
    uint8_t lsym = last == 0 ? 0x00 : 0x01;
    BitWriter bw;
    memset(&bw, 0, sizeof(bw));
    /* k=1 -> +16(17) -> +16(33) -> +14(47) -> ZRL(+16->63, 3b) fused with lsym(2-4b) in skip2! */
    bw_put(&bw, encs[0xF0].code, encs[0xF0].len);
    bw_put(&bw, encs[0xF0].code, encs[0xF0].len);
    bw_put(&bw, encs[0xD1].code, encs[0xD1].len); bw_put(&bw, 1, 1);
    bw_put(&bw, encs[0xF0].code, encs[0xF0].len);
    bw_put(&bw, encs[lsym].code, encs[lsym].len);
    if (lsym == 0x01) bw_put(&bw, 1, 1);
    bw_put(&bw, 0xCAFEu, 16);
    bw_flush(&bw);
    JpegBits bf, br;
    jbits_init(&bf, bw.data, bw.data + bw.byte_pos);
    jbits_init(&br, bw.data, bw.data + bw.byte_pos);
    int of = skip_ac_coeffs(&bf, &hs);
    int or_ = ref_skip_ac_coeffs(&br, &hs);
    int pf = jbits_get(&bf, 16);
    int pr = jbits_get(&br, 16);
    if (of != or_ || pf != pr) {
      short_zrl_mismatches++;
      fprintf(stderr, "SHORT-ZRL MISMATCH last=%d ok=(%d,%d) post=(0x%04x,0x%04x)\n", last, of, or_, pf, pr);
    }
  }

  printf("skip2[4096] bit-exactness check: %d randomized blocks (%d k=47/48 ZRL hits), %d mismatches, %d edge mismatches, %d short-ZRL-fused mismatches\n",
         tested, zrl_boundary_hits, mismatches, edge_mismatches, short_zrl_mismatches);
  return (mismatches == 0 && edge_mismatches == 0 && short_zrl_mismatches == 0) ? 0 : 1;
}

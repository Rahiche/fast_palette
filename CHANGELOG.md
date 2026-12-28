## 0.1.0

* Initial release of `fast_palette`: zero-dependency C99 SIMD (`~84 KB`) palette extraction for Flutter & Dart via Dart 3.10+ Build Hooks.
* Compressed-domain JPEG DC-only decoder with 12-bit dual-symbol AC-skip automaton and Progressive JPEG `Al == 0` early exit.
* Streaming ~64 KB RAM PNG decoder with ARM64 NEON / x86-64 SSE2 scanline unfiltering and `PLTE` fast path.
* Default `PaletteMode.oklabPca` (L1-Oklab-PCA): 64 KB L1-resident AoS 4-bit exact-moment SIMD lattice + oblique Oklab Principal-Component Bipartitioning + automatic exact-palette, 256-level grayscale, and narrow-gamut guards.
* Classic fallback `PaletteMode.wuJancey` (5-bit Wu 3D moment cube + Oklab Hamerly-TIE Accelerated Jancey K-Means) and `PaletteMode.wuOnly`.
* Pure-Dart / WasmGC Web fallback, `AlignedPixelBuffer` for zero-copy 60fps streams, WCAG AA text contrast helpers, and Material 3 `ColorScheme` generation.

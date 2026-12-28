/// Ultra-fast dominant color and palette extraction for Flutter and Dart.
///
/// Powered by a zero-dependency C99 SIMD engine (ARM64 NEON / x86-64 SSE2 via
/// Dart Build Hooks), compressed-domain JPEG DC-only decoding, streaming
/// zero-framebuffer PNG decoding, and Oklab TIE-Jancey k-means, with an
/// optimized pure-Dart / WasmGC fallback for Web.
library;

export 'src/fast_palette_core.dart';
export 'src/fast_palette_flutter.dart';

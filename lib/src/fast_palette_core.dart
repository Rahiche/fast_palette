import 'dart:typed_data';

import 'backend_pure.dart' if (dart.library.ffi) 'backend_ffi.dart' as backend;
import 'isolate_runner_stub.dart'
    if (dart.library.isolate) 'isolate_runner_io.dart'
    as isolate_runner;
import 'models.dart';

export 'aligned_buffer_stub.dart'
    if (dart.library.ffi) 'aligned_buffer_io.dart';
export 'backend_pure.dart'
    if (dart.library.ffi) 'backend_ffi.dart'
    show AmbiL1Extractor, UnsupportedImageFormatException;
export 'models.dart';
export 'scoring.dart' show buildPaletteResult, scoreSeedColors;

/// Whether the runtime is using the native C99 SIMD FFI backend.
const bool isUsingNativeBackend = backend.isNativeBackend;

/// Extracts a color palette synchronously from compressed JPEG, PNG, GIF, or BMP bytes.
///
/// Uses the zero-dependency C99 compressed-domain engine (Direct-L1 64 KiB
/// `DIN99d`, bit-exact 4-thread `SyncDC-JPEG`, single-pass Progressive `Al <= 1`
/// early exit, streaming NEON PNG, GIF LZW, and BMP) without allocating a full
/// framebuffer.
///
/// Throws [UnsupportedImageFormatException] for formats outside JPEG/PNG/GIF/BMP
/// (e.g. WebP, AVIF, HEIC) or on Web where no native decoder exists.
PaletteResult extractPaletteFromBytes(
  Uint8List encodedBytes, {
  PaletteOptions options = const PaletteOptions(),
}) {
  return backend.quantizeEncodedBackend(encodedBytes, options);
}

/// Extracts a color palette asynchronously off the UI thread from compressed
/// JPEG, PNG, GIF, or BMP bytes.
Future<PaletteResult> extractPaletteFromBytesAsync(
  Uint8List encodedBytes, {
  PaletteOptions options = const PaletteOptions(),
}) {
  return isolate_runner.runOffMainThread(
    () => backend.quantizeEncodedBackend(encodedBytes, options),
  );
}

/// Extracts a color palette synchronously from raw RGBA8 bytes (zero-copy leaf FFI).
PaletteResult extractPaletteFromRgba(
  Uint8List rgba, {
  required int width,
  required int height,
  PaletteOptions options = const PaletteOptions(),
}) {
  return backend.quantizeRgbaBackend(rgba, width, height, options);
}

/// Extracts a color palette asynchronously off the UI thread from raw RGBA8 bytes.
Future<PaletteResult> extractPaletteFromRgbaAsync(
  Uint8List rgba, {
  required int width,
  required int height,
  PaletteOptions options = const PaletteOptions(),
}) {
  return isolate_runner.runOffMainThread(
    () => backend.quantizeRgbaBackend(rgba, width, height, options),
  );
}

/// Extracts a color palette synchronously from raw BGRA8 bytes (e.g. iOS/macOS camera frames).
PaletteResult extractPaletteFromBgra(
  Uint8List bgra, {
  required int width,
  required int height,
  PaletteOptions options = const PaletteOptions(),
}) {
  return backend.quantizeBgraBackend(bgra, width, height, options);
}

/// Extracts a color palette synchronously from raw RGB8 bytes.
PaletteResult extractPaletteFromRgb(
  Uint8List rgb, {
  required int width,
  required int height,
  PaletteOptions options = const PaletteOptions(),
}) {
  return backend.quantizeRgbBackend(rgb, width, height, options);
}

/// Extracts a color palette synchronously from packed `0xAARRGGBB` `Uint32List` pixels.
PaletteResult extractPaletteFromArgb(
  Uint32List argb, {
  PaletteOptions options = const PaletteOptions(),
}) {
  return backend.quantizeArgbBackend(argb, options);
}

/// Extracts a color palette asynchronously off the UI thread from packed `0xAARRGGBB` pixels.
Future<PaletteResult> extractPaletteFromArgbAsync(
  Uint32List argb, {
  PaletteOptions options = const PaletteOptions(),
}) {
  return isolate_runner.runOffMainThread(
    () => backend.quantizeArgbBackend(argb, options),
  );
}

/// Optionally shuts down the idle-safe native `SyncDC-JPEG` worker thread pool
/// (which already sleeps at `0%` CPU via `pthread_cond_wait`).
void shutdownJpegPool() {
  backend.shutdownJpegPoolBackend();
}

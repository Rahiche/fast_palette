import 'dart:ffi' as ffi;
import 'dart:typed_data';

import 'fast_palette_bindings.dart' as native;
import 'models.dart';
import 'scoring.dart';

/// Whether this runtime uses the native C99 SIMD FFI backend.
const bool isNativeBackend = true;

/// Exception thrown when an encoded image format is unsupported by the native
/// fast path (e.g. WebP, AVIF, HEIC, GIF) so callers can fall back cleanly.
class UnsupportedImageFormatException implements Exception {
  final String message;
  const UnsupportedImageFormatException(this.message);
  @override
  String toString() => 'UnsupportedImageFormatException: $message';
}

PaletteResult _parseResult(
  int status,
  Uint8List outColorsBytes,
  Uint32List outCountBuf,
  Uint8List outInfoBytes,
) {
  if (status == native.fpErrUnsupportedFmt) {
    throw const UnsupportedImageFormatException(
      'Encoded format is not supported by native compressed-domain fast path.',
    );
  }
  if (status == native.fpErrNoPixels) {
    return buildPaletteResult(const [], _parseInfo(outInfoBytes));
  }
  if (status != native.fpOk) {
    throw _errorFromCode(status);
  }

  final info = _parseInfo(outInfoBytes);
  final count = outCountBuf[0];
  final bd = ByteData.sublistView(outColorsBytes);
  var totalPop = 0;
  for (var i = 0; i < count; i++) {
    totalPop += bd.getUint32(i * native.fpColorStrideBytes + 4, Endian.host);
  }
  final invTotal = totalPop > 0 ? 1.0 / totalPop : 0.0;

  final colors = List<PaletteColor>.generate(count, (i) {
    final off = i * native.fpColorStrideBytes;
    final argb = bd.getUint32(off, Endian.host);
    final pop = bd.getUint32(off + 4, Endian.host);
    final L = bd.getFloat32(off + 8, Endian.host);
    final a = bd.getFloat32(off + 12, Endian.host);
    final b = bd.getFloat32(off + 16, Endian.host);
    final chroma = bd.getFloat32(off + 20, Endian.host);
    return PaletteColor(
      argb: argb,
      population: pop,
      percentage: pop * invTotal,
      oklabL: L,
      oklabA: a,
      oklabB: b,
      oklabChroma: chroma,
    );
  }, growable: false);

  return buildPaletteResult(colors, info);
}

PaletteImageInfo _parseInfo(Uint8List bytes) {
  final bd = ByteData.sublistView(bytes);
  final fmt = switch (bytes[16]) {
    1 => PaletteDecodeFormat.jpegDcOnly,
    2 => PaletteDecodeFormat.jpegFullIdct,
    3 => PaletteDecodeFormat.pngStreaming,
    4 => PaletteDecodeFormat.pngIndexed,
    5 => PaletteDecodeFormat.gifIndexed,
    6 => PaletteDecodeFormat.bmpStreaming,
    _ => PaletteDecodeFormat.raw,
  };
  return PaletteImageInfo(
    width: bd.getUint32(0, Endian.host),
    height: bd.getUint32(4, Endian.host),
    sampledPixels: bd.getUint32(8, Endian.host),
    uniqueBins: bd.getUint32(12, Endian.host),
    format: fmt,
    isGrayscale: bytes[17] != 0,
    isExact: bytes[18] != 0,
    kmeansIterations: bytes[19],
    usedNativeBackend: true,
  );
}

Error _errorFromCode(int code) {
  return switch (code) {
    native.fpErrInvalidArgs => ArgumentError(
      'Invalid arguments passed to fast_palette.',
    ),
    native.fpErrCorruptData => StateError('Corrupt or truncated image data.'),
    native.fpErrAlloc => StateError('Native memory allocation failed.'),
    _ => StateError('Native fast_palette error code $code.'),
  };
}

PaletteResult quantizeRgbaBackend(
  Uint8List rgba,
  int width,
  int height,
  PaletteOptions options,
) {
  final outColors = Uint8List(options.maxColors * native.fpColorStrideBytes);
  final outCount = Uint32List(1);
  final outInfo = Uint8List(native.fpImageInfoBytes);

  final status = native.fpQuantizeRgba(
    rgba.address,
    rgba.length,
    width,
    height,
    options.maxColors,
    options.toNativeFlags(),
    outColors.address,
    outCount.address,
    outInfo.address,
  );
  return _parseResult(status, outColors, outCount, outInfo);
}

PaletteResult quantizeBgraBackend(
  Uint8List bgra,
  int width,
  int height,
  PaletteOptions options,
) {
  final outColors = Uint8List(options.maxColors * native.fpColorStrideBytes);
  final outCount = Uint32List(1);
  final outInfo = Uint8List(native.fpImageInfoBytes);

  final status = native.fpQuantizeBgra(
    bgra.address,
    bgra.length,
    width,
    height,
    options.maxColors,
    options.toNativeFlags(),
    outColors.address,
    outCount.address,
    outInfo.address,
  );
  return _parseResult(status, outColors, outCount, outInfo);
}

PaletteResult quantizeRgbBackend(
  Uint8List rgb,
  int width,
  int height,
  PaletteOptions options,
) {
  final outColors = Uint8List(options.maxColors * native.fpColorStrideBytes);
  final outCount = Uint32List(1);
  final outInfo = Uint8List(native.fpImageInfoBytes);

  final status = native.fpQuantizeRgb(
    rgb.address,
    rgb.length,
    width,
    height,
    options.maxColors,
    options.toNativeFlags(),
    outColors.address,
    outCount.address,
    outInfo.address,
  );
  return _parseResult(status, outColors, outCount, outInfo);
}

PaletteResult quantizeArgbBackend(Uint32List argb, PaletteOptions options) {
  final outColors = Uint8List(options.maxColors * native.fpColorStrideBytes);
  final outCount = Uint32List(1);
  final outInfo = Uint8List(native.fpImageInfoBytes);

  final status = native.fpQuantizeArgb(
    argb.address,
    argb.length,
    options.maxColors,
    options.toNativeFlags(),
    outColors.address,
    outCount.address,
    outInfo.address,
  );
  return _parseResult(status, outColors, outCount, outInfo);
}

PaletteResult quantizeEncodedBackend(
  Uint8List encodedBytes,
  PaletteOptions options,
) {
  final outColors = Uint8List(options.maxColors * native.fpColorStrideBytes);
  final outCount = Uint32List(1);
  final outInfo = Uint8List(native.fpImageInfoBytes);

  final status = native.fpQuantizeEncoded(
    encodedBytes.address,
    encodedBytes.length,
    options.maxColors,
    options.toNativeFlags(),
    outColors.address,
    outCount.address,
    outInfo.address,
  );
  return _parseResult(status, outColors, outCount, outInfo);
}

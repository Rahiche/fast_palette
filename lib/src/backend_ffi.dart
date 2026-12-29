import 'dart:ffi' as ffi;
import 'dart:typed_data';

import 'fast_palette_bindings.dart' as native;
import 'models.dart';
import 'scoring.dart';

/// Whether this runtime uses the native C99 SIMD FFI backend.
const bool isNativeBackend = true;

/// Exception thrown when an encoded image format is unsupported by the native
/// fast path (e.g. WebP, AVIF, HEIC) so callers can fall back cleanly.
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
    7 => PaletteDecodeFormat.jpegSyncDc,
    8 => PaletteDecodeFormat.jpegSparseAc,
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

void shutdownJpegPoolBackend() {
  native.fpJpegPoolShutdown();
}

/// Real-time 120 Hz planar `NV12` → 32-zone perceptual Oklab ambient video
/// halo extractor backed by C99 ARM NEON / SSE2 LUTs (`~88 µs` at 1080p,
/// `~221 µs` at 4K) with `0.60 µs` automatic 2.39:1 cinema letterbox detection.
class AmbiL1Extractor implements ffi.Finalizable {
  static final ffi.NativeFinalizer _finalizer = ffi.NativeFinalizer(
    ffi.Native.addressOf<
      ffi.NativeFunction<ffi.Void Function(ffi.Pointer<ffi.Void>)>
    >(native.fpAmbil1DestroyFinalizer),
  );

  final AmbiColorSpace colorSpace;
  final AmbiMode mode;
  ffi.Pointer<ffi.Void> _ctx;
  final Uint8List _outZonesBytes = Uint8List(
    native.fpAmbiZonesCount * native.fpAmbiZoneBytes,
  );
  final Uint32List _cropBuf = Uint32List(4);

  AmbiL1Extractor({
    this.colorSpace = AmbiColorSpace.bt709,
    this.mode = AmbiMode.fast128K,
  }) : _ctx = native.fpAmbil1Create(
         colorSpace == AmbiColorSpace.bt709 ? 1 : 0,
         mode == AmbiMode.trilinear38K ? 1 : 0,
       ) {
    if (_ctx == ffi.nullptr) {
      throw StateError('Failed to initialize native AmbiL1Extractor.');
    }
    _finalizer.attach(this, _ctx, detach: this);
  }

  bool get isDisposed => _ctx == ffi.nullptr;

  /// Detects symmetric cinema letterbox (e.g. 2.39:1 / 21:9) or 4:3 pillarbox
  /// black bars directly on the NV12 Y-plane in `~0.6 µs`.
  static AmbiCrop detectCropNv12(
    Uint8List nv12, {
    required int width,
    required int height,
  }) {
    final cropBuf = Uint32List(4);
    final status = native.fpAmbil1DetectCropNv12(
      nv12.address,
      nv12.length,
      width,
      height,
      cropBuf.address,
    );
    if (status != native.fpOk) {
      throw _errorFromCode(status);
    }
    return AmbiCrop(
      top: cropBuf[0],
      bottom: cropBuf[1],
      left: cropBuf[2],
      right: cropBuf[3],
    );
  }

  /// Extracts 32 non-overlapping border zones (`10 top + 10 bottom + 6 left + 6 right`)
  /// directly from a planar `NV12` video or camera frame.
  ///
  /// Pass [crop] explicitly or set [autoCrop] to `true` to automatically skip
  /// 2.39:1 cinema letterbox / 4:3 pillarbox black bars (`~0.6 µs`).
  List<AmbiZone> extractNv12(
    Uint8List nv12, {
    required int width,
    required int height,
    int stride = 4,
    AmbiCrop? crop,
    bool autoCrop = false,
  }) {
    if (_ctx == ffi.nullptr) {
      throw StateError('AmbiL1Extractor has already been disposed.');
    }
    var useCrop = false;
    if (crop != null) {
      _cropBuf[0] = crop.top;
      _cropBuf[1] = crop.bottom;
      _cropBuf[2] = crop.left;
      _cropBuf[3] = crop.right;
      useCrop = true;
    } else if (autoCrop) {
      final st = native.fpAmbil1DetectCropNv12(
        nv12.address,
        nv12.length,
        width,
        height,
        _cropBuf.address,
      );
      if (st != native.fpOk) {
        throw _errorFromCode(st);
      }
      useCrop = true;
    }

    final status = useCrop
        ? native.fpAmbil1ExtractNv12Crop(
            _ctx,
            nv12.address,
            nv12.length,
            width,
            height,
            stride,
            _cropBuf.address,
            _outZonesBytes.address,
          )
        : native.fpAmbil1ExtractNv12Crop(
            _ctx,
            nv12.address,
            nv12.length,
            width,
            height,
            stride,
            ffi.nullptr,
            _outZonesBytes.address,
          );
    if (status != native.fpOk) {
      throw _errorFromCode(status);
    }

    final bd = ByteData.sublistView(_outZonesBytes);
    return List<AmbiZone>.generate(native.fpAmbiZonesCount, (i) {
      final off = i * native.fpAmbiZoneBytes;
      return AmbiZone(
        argb: bd.getUint32(off, Endian.host),
        oklabL: bd.getFloat32(off + 4, Endian.host),
        oklabA: bd.getFloat32(off + 8, Endian.host),
        oklabB: bd.getFloat32(off + 12, Endian.host),
      );
    }, growable: false);
  }

  /// Releases native LUT memory immediately (safe to call multiple times).
  void dispose() {
    if (_ctx != ffi.nullptr) {
      _finalizer.detach(this);
      native.fpAmbil1Destroy(_ctx);
      _ctx = ffi.nullptr;
    }
  }
}

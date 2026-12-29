import 'dart:async';
import 'dart:io' show File;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
// Flutter 3.38 clients use the SDK's ColorScheme. Switching this public
// return type to material_ui requires a coordinated SDK and API migration.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' show ColorScheme, DynamicSchemeVariant;
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

import 'fast_palette_core.dart';
import 'isolate_runner_stub.dart'
    if (dart.library.isolate) 'isolate_runner_io.dart'
    as isolate_runner;

/// Convenience Flutter `Color` getters for [PaletteColor].
extension PaletteColorFlutter on PaletteColor {
  Color get color => Color(argb);
  Color get titleTextColor => Color(titleTextArgb);
  Color get bodyTextColor => Color(bodyTextArgb);
}

/// Convenience Flutter `Color` getter for [AmbiZone].
extension AmbiZoneFlutter on AmbiZone {
  Color get color => Color(argb);
}

/// Convenience Flutter `ColorScheme` helpers for [PaletteResult].
extension PaletteResultFlutter on PaletteResult {
  /// Best Material 3 seed [Color] extracted from the image.
  Color get seedColor =>
      Color(seedColors.isNotEmpty ? seedColors.first : 0xFF4285F4);

  /// Generates a Material 3 [ColorScheme] from the top-ranked seed color.
  ColorScheme toColorScheme({
    Brightness brightness = Brightness.light,
    DynamicSchemeVariant dynamicSchemeVariant = DynamicSchemeVariant.tonalSpot,
    double contrastLevel = 0.0,
  }) {
    return ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
      dynamicSchemeVariant: dynamicSchemeVariant,
      contrastLevel: contrastLevel,
    );
  }
}

/// High-level Flutter entrypoints for ultra-fast off-thread palette extraction.
///
/// Automatically takes the compressed-domain C99 SIMD fast path (bypassing
/// full GPU decode and `toByteData()` readback) whenever compressed
/// JPEG/PNG/GIF/BMP bytes are available (`fromBytes`, `fromFile`, `fromAsset`,
/// `MemoryImage`, `FileImage`, `AssetImage`), and seamlessly falls back to
/// `ResizeImage` + native SIMD quantization for WebP/HEIC/AVIF/NetworkImage/Web.
abstract final class FastPalette {
  /// Extracts a palette off the UI thread from encoded image bytes
  /// (JPEG/PNG/GIF/BMP fast path on native; automatic Flutter codec fallback
  /// for WebP/HEIC/AVIF/Web).
  static Future<PaletteResult> fromBytes(
    Uint8List bytes, {
    PaletteOptions options = const PaletteOptions(),
  }) async {
    if (isUsingNativeBackend) {
      try {
        return await extractPaletteFromBytesAsync(bytes, options: options);
      } on UnsupportedImageFormatException {
        // Fall through to Flutter's resized codec for WebP/GIF/HEIC/AVIF.
      }
    }
    return _decodeViaFlutterCodec(bytes, options);
  }

  /// Extracts a palette synchronously on the calling thread from JPEG/PNG bytes.
  static PaletteResult fromBytesSync(
    Uint8List bytes, {
    PaletteOptions options = const PaletteOptions(),
  }) {
    return extractPaletteFromBytes(bytes, options: options);
  }

  /// Extracts a palette off the UI thread directly from a local [File],
  /// reading compressed bytes inside the worker isolate (zero UI-thread I/O,
  /// zero GPU decode, zero `toByteData()` readback).
  static Future<PaletteResult> fromFile(
    File file, {
    PaletteOptions options = const PaletteOptions(),
  }) async {
    if (!kIsWeb && isUsingNativeBackend) {
      final path = file.path;
      try {
        return await isolate_runner.runOffMainThread(() {
          final bytes = File(path).readAsBytesSync();
          return extractPaletteFromBytes(bytes, options: options);
        });
      } on UnsupportedImageFormatException {
        // Fall back to Flutter codec for non-JPEG/PNG files (e.g. WebP/HEIC).
      }
    }
    final bytes = await file.readAsBytes();
    return _decodeViaFlutterCodec(bytes, options);
  }

  /// Extracts a palette off the UI thread directly from a Flutter asset bundle,
  /// bypassing GPU decoding and `toByteData()` readback for JPEG/PNG assets.
  static Future<PaletteResult> fromAsset(
    String assetKey, {
    AssetBundle? bundle,
    PaletteOptions options = const PaletteOptions(),
  }) async {
    final data = await (bundle ?? rootBundle).load(assetKey);
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    return fromBytes(bytes, options: options);
  }

  /// Extracts a palette off the UI thread from any Flutter [ImageProvider].
  ///
  /// - [MemoryImage], [FileImage], and [AssetImage] (including when wrapped in
  ///   [ResizeImage]) bypass GPU decoding completely via the compressed-domain
  ///   native C99 fast path!
  /// - Other providers (e.g. [NetworkImage] or custom providers) use
  ///   [ResizeImage] to decode at a compact dimension and run native SIMD
  ///   quantization in a background isolate.
  static Future<PaletteResult> fromImageProvider(
    ImageProvider provider, {
    PaletteOptions options = const PaletteOptions(),
    ImageConfiguration configuration = ImageConfiguration.empty,
  }) async {
    final unwrapped = provider is ResizeImage
        ? provider.imageProvider
        : provider;

    if (unwrapped is MemoryImage) {
      return fromBytes(unwrapped.bytes, options: options);
    }
    if (!kIsWeb && unwrapped is FileImage) {
      return fromFile(unwrapped.file, options: options);
    }
    if (unwrapped is AssetImage) {
      try {
        final key = await unwrapped.obtainKey(configuration);
        return await fromAsset(key.name, bundle: key.bundle, options: options);
      } catch (_) {
        // Fall through to generic provider resolution if key/bundle fails.
      }
    }
    if (unwrapped is ExactAssetImage) {
      return fromAsset(
        unwrapped.assetName,
        bundle: unwrapped.bundle,
        options: options,
      );
    }

    // Generic ImageProvider fallback: codec-level downscale + off-thread SIMD quantization.
    final sizedProvider = provider is ResizeImage
        ? provider
        : ResizeImage(
            provider,
            width: options.fallbackResizeDimension,
            allowUpscaling: false,
          );

    final image = await _resolveProviderToImage(sizedProvider, configuration);
    try {
      return await fromUiImage(image, options: options);
    } finally {
      image.dispose();
    }
  }

  /// Extracts a palette off the UI thread from an already-decoded [ui.Image].
  static Future<PaletteResult> fromUiImage(
    ui.Image image, {
    PaletteOptions options = const PaletteOptions(),
  }) async {
    final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (byteData == null) {
      throw StateError('Failed to extract RGBA byte data from ui.Image.');
    }
    final rgba = byteData.buffer.asUint8List(
      byteData.offsetInBytes,
      byteData.lengthInBytes,
    );
    return extractPaletteFromRgbaAsync(
      rgba,
      width: image.width,
      height: image.height,
      options: options,
    );
  }

  /// Extracts a palette from raw RGBA8 bytes (off-thread by default).
  static Future<PaletteResult> fromRgba(
    Uint8List rgba, {
    required int width,
    required int height,
    PaletteOptions options = const PaletteOptions(),
  }) {
    return extractPaletteFromRgbaAsync(
      rgba,
      width: width,
      height: height,
      options: options,
    );
  }

  /// Extracts a palette from packed `0xAARRGGBB` `Uint32List` pixels.
  static Future<PaletteResult> fromArgb(
    Uint32List argb, {
    PaletteOptions options = const PaletteOptions(),
  }) {
    return extractPaletteFromArgbAsync(argb, options: options);
  }

  static Future<PaletteResult> _decodeViaFlutterCodec(
    Uint8List bytes,
    PaletteOptions options,
  ) async {
    // Progressive JPEG full decoding is delegated to Flutter. Resizing here
    // would silently discard the detail the caller requested.
    final fullJpeg =
        options.forceFullJpegDecode &&
        bytes.length >= 2 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8;
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: fullJpeg ? null : options.fallbackResizeDimension,
      allowUpscaling: false,
    );
    try {
      final frame = await codec.getNextFrame();
      try {
        return await fromUiImage(frame.image, options: options);
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  static Future<ui.Image> _resolveProviderToImage(
    ImageProvider provider,
    ImageConfiguration configuration,
  ) {
    final completer = Completer<ui.Image>();
    final stream = provider.resolve(configuration);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        stream.removeListener(listener);
        if (!completer.isCompleted) {
          completer.complete(info.image.clone());
        }
        info.dispose();
      },
      onError: (Object error, StackTrace? stackTrace) {
        stream.removeListener(listener);
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      },
    );
    stream.addListener(listener);
    return completer.future;
  }
}

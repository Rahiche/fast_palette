@ffi.DefaultAsset('package:fast_palette/src/fast_palette_bindings.dart')
library;

import 'dart:ffi' as ffi;

const int fpOk = 0;
const int fpErrInvalidArgs = -1;
const int fpErrUnsupportedFmt = -2;
const int fpErrCorruptData = -3;
const int fpErrAlloc = -4;
const int fpErrNoPixels = -5;

const int fpColorStrideBytes = 24;
const int fpImageInfoBytes = 20;
const int fpAmbiZoneBytes = 16;
const int fpAmbiCropBytes = 16;
const int fpAmbiZonesCount = 32;

@ffi.Native<
  ffi.Int32 Function(
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Uint32,
    ffi.Uint32,
    ffi.Uint32,
    ffi.Uint32,
    ffi.Pointer<ffi.Uint8>,
    ffi.Pointer<ffi.Uint32>,
    ffi.Pointer<ffi.Uint8>,
  )
>(symbol: 'fp_quantize_rgba', isLeaf: true)
external int fpQuantizeRgba(
  ffi.Pointer<ffi.Uint8> rgba,
  int len,
  int width,
  int height,
  int maxColors,
  int flags,
  ffi.Pointer<ffi.Uint8> outColors,
  ffi.Pointer<ffi.Uint32> outCount,
  ffi.Pointer<ffi.Uint8> outInfo,
);

@ffi.Native<
  ffi.Int32 Function(
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Uint32,
    ffi.Uint32,
    ffi.Uint32,
    ffi.Uint32,
    ffi.Pointer<ffi.Uint8>,
    ffi.Pointer<ffi.Uint32>,
    ffi.Pointer<ffi.Uint8>,
  )
>(symbol: 'fp_quantize_bgra', isLeaf: true)
external int fpQuantizeBgra(
  ffi.Pointer<ffi.Uint8> bgra,
  int len,
  int width,
  int height,
  int maxColors,
  int flags,
  ffi.Pointer<ffi.Uint8> outColors,
  ffi.Pointer<ffi.Uint32> outCount,
  ffi.Pointer<ffi.Uint8> outInfo,
);

@ffi.Native<
  ffi.Int32 Function(
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Uint32,
    ffi.Uint32,
    ffi.Uint32,
    ffi.Uint32,
    ffi.Pointer<ffi.Uint8>,
    ffi.Pointer<ffi.Uint32>,
    ffi.Pointer<ffi.Uint8>,
  )
>(symbol: 'fp_quantize_rgb', isLeaf: true)
external int fpQuantizeRgb(
  ffi.Pointer<ffi.Uint8> rgb,
  int len,
  int width,
  int height,
  int maxColors,
  int flags,
  ffi.Pointer<ffi.Uint8> outColors,
  ffi.Pointer<ffi.Uint32> outCount,
  ffi.Pointer<ffi.Uint8> outInfo,
);

@ffi.Native<
  ffi.Int32 Function(
    ffi.Pointer<ffi.Uint32>,
    ffi.Size,
    ffi.Uint32,
    ffi.Uint32,
    ffi.Pointer<ffi.Uint8>,
    ffi.Pointer<ffi.Uint32>,
    ffi.Pointer<ffi.Uint8>,
  )
>(symbol: 'fp_quantize_argb', isLeaf: true)
external int fpQuantizeArgb(
  ffi.Pointer<ffi.Uint32> argb,
  int pixelCount,
  int maxColors,
  int flags,
  ffi.Pointer<ffi.Uint8> outColors,
  ffi.Pointer<ffi.Uint32> outCount,
  ffi.Pointer<ffi.Uint8> outInfo,
);

@ffi.Native<
  ffi.Int32 Function(
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Uint32,
    ffi.Uint32,
    ffi.Pointer<ffi.Uint8>,
    ffi.Pointer<ffi.Uint32>,
    ffi.Pointer<ffi.Uint8>,
  )
>(symbol: 'fp_quantize_encoded', isLeaf: true)
external int fpQuantizeEncoded(
  ffi.Pointer<ffi.Uint8> data,
  int len,
  int maxColors,
  int flags,
  ffi.Pointer<ffi.Uint8> outColors,
  ffi.Pointer<ffi.Uint32> outCount,
  ffi.Pointer<ffi.Uint8> outInfo,
);

@ffi.Native<ffi.Void Function()>(symbol: 'fp_jpeg_pool_shutdown', isLeaf: true)
external void fpJpegPoolShutdown();

@ffi.Native<ffi.Pointer<ffi.Uint8> Function(ffi.Size)>(
  symbol: 'fp_aligned_alloc',
  isLeaf: true,
)
external ffi.Pointer<ffi.Uint8> fpAlignedAlloc(int size);

@ffi.Native<ffi.Void Function(ffi.Pointer<ffi.Void>)>(
  symbol: 'fp_aligned_free',
  isLeaf: true,
)
external void fpAlignedFree(ffi.Pointer<ffi.Void> ptr);

/// Native function pointer for `NativeFinalizer` on `AlignedPixelBuffer`.
@ffi.Native<ffi.Void Function(ffi.Pointer<ffi.Void>)>(symbol: 'fp_aligned_free')
external void fpAlignedFreeFinalizer(ffi.Pointer<ffi.Void> ptr);

/* ================= AmbiL1 Native Bindings ================= */

@ffi.Native<ffi.Pointer<ffi.Void> Function(ffi.Uint32, ffi.Uint32)>(
  symbol: 'fp_ambil1_create',
  isLeaf: true,
)
external ffi.Pointer<ffi.Void> fpAmbil1Create(int colorspace, int mode);

@ffi.Native<ffi.Void Function(ffi.Pointer<ffi.Void>)>(
  symbol: 'fp_ambil1_destroy',
  isLeaf: true,
)
external void fpAmbil1Destroy(ffi.Pointer<ffi.Void> ctx);

/// Native function pointer for `NativeFinalizer` on `AmbiL1Extractor`.
@ffi.Native<ffi.Void Function(ffi.Pointer<ffi.Void>)>(
  symbol: 'fp_ambil1_destroy',
)
external void fpAmbil1DestroyFinalizer(ffi.Pointer<ffi.Void> ctx);

@ffi.Native<
  ffi.Int32 Function(
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Uint32,
    ffi.Uint32,
    ffi.Pointer<ffi.Uint32>,
  )
>(symbol: 'fp_ambil1_detect_crop_nv12', isLeaf: true)
external int fpAmbil1DetectCropNv12(
  ffi.Pointer<ffi.Uint8> nv12,
  int len,
  int width,
  int height,
  ffi.Pointer<ffi.Uint32> outCrop,
);

@ffi.Native<
  ffi.Int32 Function(
    ffi.Pointer<ffi.Void>,
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Uint32,
    ffi.Uint32,
    ffi.Uint32,
    ffi.Pointer<ffi.Uint32>,
    ffi.Pointer<ffi.Uint8>,
  )
>(symbol: 'fp_ambil1_extract_nv12_crop', isLeaf: true)
external int fpAmbil1ExtractNv12Crop(
  ffi.Pointer<ffi.Void> ctx,
  ffi.Pointer<ffi.Uint8> nv12,
  int len,
  int width,
  int height,
  int stride,
  ffi.Pointer<ffi.Uint32> crop,
  ffi.Pointer<ffi.Uint8> outZones,
);

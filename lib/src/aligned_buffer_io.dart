import 'dart:ffi' as ffi;
import 'dart:typed_data';

import 'fast_palette_bindings.dart' as native;

/// 64-byte SIMD-aligned native pixel buffer exposed directly to Dart via a
/// zero-copy [Uint8List] view, with automatic `NativeFinalizer` cleanup.
///
/// Designed for 60 fps camera/video frame pipelines to eliminate per-frame
/// allocations and memory-bandwidth copies across the FFI boundary.
class AlignedPixelBuffer implements ffi.Finalizable {
  static final ffi.NativeFinalizer _finalizer = ffi.NativeFinalizer(
    ffi.Native.addressOf<ffi.NativeFunction<ffi.Void Function(ffi.Pointer<ffi.Void>)>>(
      native.fpAlignedFreeFinalizer,
    ),
  );

  final ffi.Pointer<ffi.Uint8> _ptr;

  /// Number of bytes allocated in this aligned buffer.
  final int byteLength;

  /// Zero-copy Dart view directly over the 64-byte aligned native memory.
  late final Uint8List bytes;

  bool _disposed = false;

  AlignedPixelBuffer(this.byteLength)
    : _ptr = native.fpAlignedAlloc(byteLength) {
    if (_ptr == ffi.nullptr) {
      throw StateError('Failed to allocate $byteLength-byte aligned buffer.');
    }
    bytes = _ptr.asTypedList(byteLength);
    _finalizer.attach(this, _ptr.cast<ffi.Void>(), detach: this);
  }

  /// Whether this buffer has been explicitly disposed.
  bool get isDisposed => _disposed;

  /// Explicitly frees the native memory immediately rather than waiting for GC.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _finalizer.detach(this);
    native.fpAlignedFree(_ptr.cast<ffi.Void>());
  }
}

import 'dart:typed_data';

/// Web fallback for [AlignedPixelBuffer] backed by a standard [Uint8List].
class AlignedPixelBuffer {
  final int byteLength;
  final Uint8List bytes;
  bool _disposed = false;

  AlignedPixelBuffer(this.byteLength) : bytes = Uint8List(byteLength);

  bool get isDisposed => _disposed;

  void dispose() {
    _disposed = true;
  }
}

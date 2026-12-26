import 'qr_image_picker_io.dart'
    if (dart.library.js_interop) 'qr_image_picker_web.dart' as impl;

/// An image file selected by the user from Gallery/Files for on-device QR
/// barcode decoding.
class PickedQrImage {
  const PickedQrImage({
    required this.fileName,
    required this.filePath,
  });

  final String fileName;
  final String filePath;
}

class QrImagePickerException implements Exception {
  const QrImagePickerException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => message;
}

/// Cross-platform QR image picker (Android SAF `image/*` + clean web fallback).
abstract final class QrImagePicker {
  static const int minMaxBytes = 1;
  static const int defaultMaxBytes = 15 * 1024 * 1024; // 15 MiB
  static const int maxAllowedBytes = 25 * 1024 * 1024; // 25 MiB

  /// Clamps [maxBytes] to `[minMaxBytes, maxAllowedBytes]` for Dart/Kotlin parity.
  static int clampMaxBytes(int maxBytes) =>
      maxBytes.clamp(minMaxBytes, maxAllowedBytes);

  /// Optional test hook to override [pickImage] in widget tests.
  static Future<PickedQrImage?> Function({int maxBytes})?
      debugPickImageOverride;

  /// Picks an image file from gallery/files. Returns `null` if cancelled.
  static Future<PickedQrImage?> pickImage({
    int maxBytes = defaultMaxBytes,
  }) {
    final bounded = clampMaxBytes(maxBytes);
    final override = debugPickImageOverride;
    if (override != null) {
      return override(maxBytes: bounded);
    }
    return impl.pickQrImage(maxBytes: bounded);
  }

  /// Best-effort cleanup of the temporary cache file created during import.
  static Future<void> cleanupTempFile(String filePath) {
    return impl.cleanupTempQrImage(filePath);
  }
}

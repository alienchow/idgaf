import 'dart:io';

import 'package:flutter/services.dart';

import 'qr_image_picker.dart';

const MethodChannel _filesChannel =
    MethodChannel('com.ironiq.ironiq_gym_app/files');

Future<PickedQrImage?> pickQrImage({required int maxBytes}) async {
  try {
    final result = await _filesChannel.invokeMapMethod<String, dynamic>(
      'pickImageFile',
      <String, Object>{'maxBytes': maxBytes},
    );
    if (result == null) return null;

    final rawPath = result['filePath'];
    if (rawPath is! String || rawPath.trim().isEmpty) {
      throw const QrImagePickerException(
        'READ_ERROR',
        'Selected image could not be opened.',
      );
    }
    final rawName = result['fileName'];
    final fileName = (rawName is String && rawName.trim().isNotEmpty)
        ? rawName.trim()
        : 'qr_image';

    return PickedQrImage(
      fileName: fileName,
      filePath: rawPath.trim(),
    );
  } on MissingPluginException {
    throw const QrImagePickerException(
      'UNSUPPORTED',
      'Image picker is unavailable on this platform.',
    );
  } on PlatformException catch (e) {
    throw QrImagePickerException(
      e.code,
      (e.message != null && e.message!.trim().isNotEmpty)
          ? e.message!.trim()
          : 'Could not open the selected image.',
    );
  }
}

Future<void> cleanupTempQrImage(String filePath) async {
  try {
    final file = File(filePath);
    if (await file.exists()) {
      await file.delete();
    }
  } catch (_) {
    // Best-effort temp cleanup.
  }
}

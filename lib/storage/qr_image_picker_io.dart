import 'dart:io';

import 'package:flutter/services.dart';

import 'qr_image_picker.dart';

const MethodChannel _filesChannel =
    MethodChannel('com.ironiq.ironiq_gym_app/files');

final RegExp _qrTempFileNamePattern = RegExp(r'^qr_import_[A-Za-z0-9_.-]+$');

bool _isAbsolutePath(String path) =>
    path.startsWith('/') || RegExp(r'^[A-Za-z]:[/\\]').hasMatch(path);

Future<PickedQrImage?> pickQrImage({required int maxBytes}) async {
  final bounded = QrImagePicker.clampMaxBytes(maxBytes);
  try {
    final result = await _filesChannel.invokeMapMethod<String, dynamic>(
      'pickImageFile',
      <String, Object>{'maxBytes': bounded},
    );
    if (result == null) return null;

    final rawPath = result['filePath'];
    final trimmedPath = rawPath is String ? rawPath.trim() : '';
    final pathSegments = trimmedPath.split(RegExp(r'[/\\]+'));
    if (trimmedPath.isEmpty ||
        trimmedPath.contains('\u0000') ||
        !_isAbsolutePath(trimmedPath) ||
        pathSegments.any((s) => s == '..')) {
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
      filePath: trimmedPath,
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

Future<bool> _isAllowedTempParent(Directory parent) async {
  try {
    final canonicalParent = await parent.resolveSymbolicLinks();
    final canonicalSysTemp = await Directory.systemTemp.resolveSymbolicLinks();
    if (canonicalParent == canonicalSysTemp ||
        canonicalParent.startsWith('$canonicalSysTemp${Platform.pathSeparator}')) {
      return true;
    }
    final segments = canonicalParent
        .split(RegExp(r'[/\\]+'))
        .where((s) => s.isNotEmpty)
        .toList();
    if (segments.isEmpty) return false;
    final leaf = segments.last.toLowerCase();
    return leaf == 'cache' || leaf == 'code_cache' || leaf == 'tmp' || leaf == 'temp';
  } catch (_) {
    return false;
  }
}

Future<void> cleanupTempQrImage(String filePath) async {
  try {
    final trimmed = filePath.trim();
    if (trimmed.isEmpty ||
        trimmed.contains('\u0000') ||
        !_isAbsolutePath(trimmed)) {
      return;
    }

    final segments = trimmed.split(RegExp(r'[/\\]+'));
    if (segments.any((s) => s == '..')) return;

    final baseName = segments.last;
    if (!_qrTempFileNamePattern.hasMatch(baseName)) return;

    final entityType = await FileSystemEntity.type(trimmed, followLinks: false);
    if (entityType != FileSystemEntityType.file) return;

    final file = File(trimmed);
    if (!await _isAllowedTempParent(file.parent)) return;

    await file.delete();
  } catch (_) {
    // Best-effort temp cleanup.
  }
}

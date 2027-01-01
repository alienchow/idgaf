import 'package:flutter/services.dart';

import 'text_file_picker.dart';

const MethodChannel _filesChannel =
    MethodChannel('com.ironiq.ironiq_gym_app/files');

Future<PickedTextFile?> pickTextFile({
  required List<String> mimeTypes,
  required String webAccept,
  required int maxBytes,
}) async {
  final clamped = TextFilePicker.clampMaxBytes(maxBytes);
  try {
    final result = await _filesChannel.invokeMapMethod<String, dynamic>(
      'pickTextFile',
      <String, Object>{
        'mimeTypes': mimeTypes,
        'maxBytes': clamped,
      },
    );
    if (result == null) return null;

    final rawContent = result['content'];
    if (rawContent is! String) {
      throw const TextFilePickerException(
        'READ_ERROR',
        'Selected file did not return readable UTF-8 text.',
      );
    }
    final rawName = result['fileName'];
    final fileName = (rawName is String && rawName.trim().isNotEmpty)
        ? rawName.trim()
        : 'selected_file';

    return PickedTextFile(
      fileName: fileName,
      content: TextFilePicker.stripUtf8Bom(rawContent),
    );
  } on MissingPluginException {
    throw const TextFilePickerException(
      'UNSUPPORTED',
      'File picker is unavailable on this platform. Paste the file contents below.',
    );
  } on PlatformException catch (e) {
    throw TextFilePickerException(
      e.code,
      (e.message != null && e.message!.trim().isNotEmpty)
          ? e.message!.trim()
          : 'Could not read the selected file.',
    );
  }
}

Future<String?> saveTextFile({
  required String suggestedFileName,
  required String content,
  required String mimeType,
}) async {
  try {
    final result = await _filesChannel.invokeMapMethod<String, dynamic>(
      'saveTextFile',
      <String, Object>{
        'fileName': suggestedFileName,
        'content': content,
        'mimeType': mimeType,
      },
    );
    if (result == null) return null;
    final rawName = result['fileName'];
    return (rawName is String && rawName.trim().isNotEmpty)
        ? rawName.trim()
        : suggestedFileName;
  } on MissingPluginException {
    throw const TextFilePickerException(
      'UNSUPPORTED',
      'File saving is unavailable on this platform. Use Copy instead.',
    );
  } on PlatformException catch (e) {
    throw TextFilePickerException(
      e.code,
      (e.message != null && e.message!.trim().isNotEmpty)
          ? e.message!.trim()
          : 'Could not save the file.',
    );
  }
}

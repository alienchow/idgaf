import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'text_file_picker.dart';

Future<PickedTextFile?> pickTextFile({
  required List<String> mimeTypes,
  required String webAccept,
  required int maxBytes,
}) {
  final clamped = TextFilePicker.clampMaxBytes(maxBytes);
  final completer = Completer<PickedTextFile?>();

  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = webAccept
    ..style.display = 'none';

  late final JSFunction onChangeJs;
  late final JSFunction onCancelJs;

  void cleanup() {
    input.removeEventListener('change', onChangeJs);
    input.removeEventListener('cancel', onCancelJs);
    input.remove();
  }

  void completeValue(PickedTextFile? value) {
    if (completer.isCompleted) return;
    cleanup();
    completer.complete(value);
  }

  void completeError(TextFilePickerException error) {
    if (completer.isCompleted) return;
    cleanup();
    completer.completeError(error);
  }

  onChangeJs = ((web.Event _) {
    final files = input.files;
    if (files == null || files.length == 0) {
      completeValue(null);
      return;
    }
    final file = files.item(0);
    if (file == null) {
      completeValue(null);
      return;
    }
    if (file.size > clamped) {
      completeError(
        TextFilePickerException(
          'FILE_TOO_LARGE',
          'Selected file exceeds the ${TextFilePicker.formatByteLimit(clamped)} limit.',
        ),
      );
      return;
    }
    final fileName =
        file.name.trim().isNotEmpty ? file.name.trim() : 'selected_file';
    file.text().toDart.then((jsText) {
      completeValue(
        PickedTextFile(
          fileName: fileName,
          content: TextFilePicker.stripUtf8Bom(jsText.toDart),
        ),
      );
    }).catchError((Object _) {
      completeError(
        const TextFilePickerException(
          'READ_ERROR',
          'Failed to read the selected file.',
        ),
      );
    });
  }).toJS;

  onCancelJs = ((web.Event _) {
    completeValue(null);
  }).toJS;

  input.addEventListener('change', onChangeJs);
  input.addEventListener('cancel', onCancelJs);
  (web.document.body ?? web.document.documentElement)?.append(input);
  try {
    input.click();
  } catch (_) {
    completeError(
      const TextFilePickerException(
        'PICKER_ERROR',
        'Unable to open file picker.',
      ),
    );
  }

  return completer.future;
}

import 'text_file_picker_io.dart'
    if (dart.library.js_interop) 'text_file_picker_web.dart' as impl;

/// A UTF-8 text file selected by the user via the native document picker
/// (Android Storage Access Framework) or Web `<input type="file">`.
class PickedTextFile {
  const PickedTextFile({
    required this.fileName,
    required this.content,
  });

  final String fileName;
  final String content;
}

/// Metadata returned after a verified non-empty UTF-8 file save.
class SavedTextFile {
  const SavedTextFile({
    required this.fileName,
    required this.bytesWritten,
  });

  final String fileName;
  final int bytesWritten;
}

/// Typed exception thrown when a selected file cannot be read or exceeds the
/// configured byte cap.
class TextFilePickerException implements Exception {
  const TextFilePickerException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => message;
}

/// Cross-platform UTF-8 text file picker (Android SAF + Flutter Web).
abstract final class TextFilePicker {
  static const int minMaxBytes = 1;
  static const int defaultMaxBytes = 5 * 1024 * 1024; // 5 MiB (matches AppStateSnapshot.maxImportBytes)
  static const int maxAllowedBytes = 10 * 1024 * 1024; // 10 MiB

  /// Broad CSV MIME list so `.csv` exports are never greyed out across
  /// Samsung My Files, Pixel, Xiaomi, Google Drive, OneDrive, Gmail/WhatsApp,
  /// Excel-associated devices, and AOSP document providers.
  static const List<String> csvMimeTypes = <String>[
    'text/csv',
    'text/comma-separated-values',
    'text/x-comma-separated-values',
    'text/x-csv',
    'application/csv',
    'application/x-csv',
    'application/vnd.ms-excel',
    'application/vnd.msexcel',
    'text/plain',
    'text/*',
    'application/octet-stream',
  ];

  static const List<String> jsonMimeTypes = <String>[
    'application/json',
    'text/json',
    'text/plain',
    'text/*',
    'application/octet-stream',
  ];

  static const String csvWebAccept =
      '.csv,.txt,text/csv,text/comma-separated-values,application/csv,application/vnd.ms-excel,text/plain';
  static const String jsonWebAccept = '.json,application/json';

  /// Optional test hook to override [pickCsv] in widget tests.
  static Future<PickedTextFile?> Function({int maxBytes})? debugPickCsvOverride;

  /// Optional test hook to override [pickJson] in widget tests.
  static Future<PickedTextFile?> Function({int maxBytes})?
      debugPickJsonOverride;

  /// Optional test hook to override [saveJson] in widget tests.
  static Future<String?> Function({
    required String suggestedFileName,
    required String content,
  })? debugSaveJsonOverride;

  /// Picks a CSV text file. Returns `null` if the user cancels.
  static Future<PickedTextFile?> pickCsv({
    int maxBytes = defaultMaxBytes,
  }) {
    final clamped = clampMaxBytes(maxBytes);
    final override = debugPickCsvOverride;
    if (override != null) {
      return override(maxBytes: clamped);
    }
    return impl.pickTextFile(
      mimeTypes: csvMimeTypes,
      webAccept: csvWebAccept,
      maxBytes: clamped,
    );
  }

  /// Picks a JSON text file. Returns `null` if the user cancels.
  static Future<PickedTextFile?> pickJson({
    int maxBytes = defaultMaxBytes,
  }) {
    final clamped = clampMaxBytes(maxBytes);
    final override = debugPickJsonOverride;
    if (override != null) {
      return override(maxBytes: clamped);
    }
    return impl.pickTextFile(
      mimeTypes: jsonMimeTypes,
      webAccept: jsonWebAccept,
      maxBytes: clamped,
    );
  }

  /// Saves a UTF-8 JSON file using Android SAF (`ACTION_CREATE_DOCUMENT`) or a
  /// browser download on Web. Returns the saved file name, or `null` if the
  /// user cancels. Throws [TextFilePickerException] if [content] is empty,
  /// exceeds [maxAllowedBytes], or fails byte-count verification.
  static Future<String?> saveJson({
    required String suggestedFileName,
    required String content,
  }) async {
    final saved = await saveJsonDetailed(
      suggestedFileName: suggestedFileName,
      content: content,
    );
    return saved?.fileName;
  }

  /// Saves a UTF-8 JSON file and returns both [SavedTextFile.fileName] and the
  /// verified [SavedTextFile.bytesWritten], or `null` if the user cancels.
  static Future<SavedTextFile?> saveJsonDetailed({
    required String suggestedFileName,
    required String content,
  }) async {
    if (content.trim().isEmpty) {
      throw const TextFilePickerException(
        'EMPTY_CONTENT',
        'Cannot save an empty JSON file.',
      );
    }
    final byteLen = utf8ByteLength(content);
    if (byteLen > maxAllowedBytes) {
      throw TextFilePickerException(
        'FILE_TOO_LARGE',
        'File content exceeds the ${formatByteLimit(maxAllowedBytes)} limit.',
      );
    }
    final safeName = suggestedFileName.trim().isNotEmpty
        ? suggestedFileName.trim()
        : 'idgaf-export.json';
    final override = debugSaveJsonOverride;
    if (override != null) {
      final savedName = await override(
        suggestedFileName: safeName,
        content: content,
      );
      if (savedName == null) return null;
      return SavedTextFile(fileName: savedName, bytesWritten: byteLen);
    }
    return impl.saveTextFile(
      suggestedFileName: safeName,
      content: content,
      mimeType: 'application/json',
    );
  }

  static int clampMaxBytes(int maxBytes) {
    if (maxBytes < minMaxBytes) return minMaxBytes;
    if (maxBytes > maxAllowedBytes) return maxAllowedBytes;
    return maxBytes;
  }

  static String stripUtf8Bom(String text) {
    if (text.isNotEmpty && text.codeUnitAt(0) == 0xFEFF) {
      return text.substring(1);
    }
    return text;
  }

  /// Zero-allocation line count over trimmed text (handles LF, CRLF, and CR).
  static int countLines(String text) {
    var start = 0;
    var end = text.length;
    while (start < end && _isWhitespace(text.codeUnitAt(start))) {
      start++;
    }
    while (end > start && _isWhitespace(text.codeUnitAt(end - 1))) {
      end--;
    }
    if (start >= end) return 0;

    var lines = 1;
    for (var i = start; i < end; i++) {
      final cu = text.codeUnitAt(i);
      if (cu == 0x0A) {
        lines++;
      } else if (cu == 0x0D) {
        lines++;
        if (i + 1 < end && text.codeUnitAt(i + 1) == 0x0A) {
          i++;
        }
      }
    }
    return lines;
  }

  /// Zero-allocation UTF-8 byte length calculation without buffering a `Uint8List`.
  static int utf8ByteLength(String text) {
    var bytes = 0;
    for (final rune in text.runes) {
      if (rune <= 0x7F) {
        bytes += 1;
      } else if (rune <= 0x7FF) {
        bytes += 2;
      } else if (rune <= 0xFFFF) {
        bytes += 3;
      } else {
        bytes += 4;
      }
    }
    return bytes;
  }

  static bool _isWhitespace(int codeUnit) {
    return codeUnit == 0x20 ||
        codeUnit == 0x09 ||
        codeUnit == 0x0A ||
        codeUnit == 0x0D;
  }

  static String formatByteLimit(int maxBytes) {
    if (maxBytes >= 1024 * 1024) {
      final mb = (maxBytes + 524288) ~/ (1024 * 1024);
      return '$mb MB';
    }
    if (maxBytes >= 1024) {
      final kb = (maxBytes + 512) ~/ 1024;
      return '$kb KB';
    }
    return '$maxBytes bytes';
  }
}

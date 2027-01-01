import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/storage/text_file_picker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.ironiq.ironiq_gym_app/files');

  tearDown(() {
    TextFilePicker.debugPickCsvOverride = null;
    TextFilePicker.debugPickJsonOverride = null;
    TextFilePicker.debugSaveJsonOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('pickCsv sends broad MIME list and clamped maxBytes, strips BOM', () async {
    MethodCall? captured;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      captured = call;
      return <String, dynamic>{
        'fileName': '  FitNotes_Export.csv  ',
        'content': '\uFEFFDate,Exercise\n2026-12-20,Squat',
      };
    });

    final picked = await TextFilePicker.pickCsv(maxBytes: 999999999);
    expect(captured, isNotNull);
    expect(captured!.method, 'pickTextFile');
    final args = Map<String, dynamic>.from(captured!.arguments as Map);
    expect(args['maxBytes'], TextFilePicker.maxAllowedBytes);
    final mimes = List<String>.from(args['mimeTypes'] as List);
    expect(mimes, containsAll(<String>[
      'text/csv',
      'text/comma-separated-values',
      'text/x-comma-separated-values',
      'application/vnd.ms-excel',
      'text/*',
      'application/octet-stream',
    ]));

    expect(picked, isNotNull);
    expect(picked!.fileName, 'FitNotes_Export.csv');
    expect(picked.content, 'Date,Exercise\n2026-12-20,Squat');
  });

  test('pickJson returns null when user cancels picker', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => null);

    final picked = await TextFilePicker.pickJson();
    expect(picked, isNull);
  });

  test('MissingPluginException maps to TextFilePickerException(UNSUPPORTED)', () async {
    // No handler registered -> MissingPluginException
    await expectLater(
      TextFilePicker.pickCsv(),
      throwsA(
        isA<TextFilePickerException>()
            .having((e) => e.code, 'code', 'UNSUPPORTED'),
      ),
    );
  });

  test('PlatformException(FILE_TOO_LARGE) maps to TextFilePickerException', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(
        code: 'FILE_TOO_LARGE',
        message: 'Selected file exceeds the 5 MB limit.',
      );
    });

    await expectLater(
      TextFilePicker.pickCsv(),
      throwsA(
        isA<TextFilePickerException>()
            .having((e) => e.code, 'code', 'FILE_TOO_LARGE')
            .having((e) => e.message, 'message', 'Selected file exceeds the 5 MB limit.'),
      ),
    );
  });

  test('PlatformException(PICKER_BUSY) maps to TextFilePickerException', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(
        code: 'PICKER_BUSY',
        message: 'A file picker request is already in progress.',
      );
    });

    await expectLater(
      TextFilePicker.pickCsv(),
      throwsA(
        isA<TextFilePickerException>()
            .having((e) => e.code, 'code', 'PICKER_BUSY'),
      ),
    );
  });

  test('malformed native payload maps to TextFilePickerException(READ_ERROR)', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      return <String, dynamic>{
        'fileName': 'bad.csv',
        'content': 12345,
      };
    });

    await expectLater(
      TextFilePicker.pickCsv(),
      throwsA(
        isA<TextFilePickerException>()
            .having((e) => e.code, 'code', 'READ_ERROR'),
      ),
    );
  });

  test('countLines and utf8ByteLength match exact expectations without allocation', () {
    expect(TextFilePicker.countLines(''), 0);
    expect(TextFilePicker.countLines('   \r\n  '), 0);
    expect(TextFilePicker.countLines('single'), 1);
    expect(TextFilePicker.countLines('a\nb\r\nc\rd\n'), 4);

    const sample = 'Bench Press 85kg — Café 🏋️';
    expect(TextFilePicker.utf8ByteLength(sample), utf8.encode(sample).length);
  });

  test('saveJsonDetailed sends content and verifies exact UTF-8 bytesWritten', () async {
    const payload = '{"note":"Caffè Latte ☕","ok":true}';
    final expectedBytes = utf8.encode(payload).length;
    MethodCall? captured;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      captured = call;
      return <String, dynamic>{
        'fileName': 'idgaf-state-2027-01-01.json',
        'bytesWritten': expectedBytes,
      };
    });

    final saved = await TextFilePicker.saveJsonDetailed(
      suggestedFileName: 'idgaf-state-2027-01-01.json',
      content: payload,
    );
    expect(captured, isNotNull);
    expect(captured!.method, 'saveTextFile');
    final args = Map<String, dynamic>.from(captured!.arguments as Map);
    expect(args['fileName'], 'idgaf-state-2027-01-01.json');
    expect(args['content'], payload);
    expect(args['mimeType'], 'application/json');

    expect(saved, isNotNull);
    expect(saved!.fileName, 'idgaf-state-2027-01-01.json');
    expect(saved.bytesWritten, expectedBytes);
  });

  test('saveJson returns null when user cancels SAF saver', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => null);

    final savedName = await TextFilePicker.saveJson(
      suggestedFileName: 'export.json',
      content: '{"ok":true}',
    );
    expect(savedName, isNull);
  });

  test('saveJson rejects empty or whitespace content with EMPTY_CONTENT without invoking native', () async {
    var invoked = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      invoked = true;
      return <String, dynamic>{'fileName': 'x.json', 'bytesWritten': 0};
    });

    await expectLater(
      TextFilePicker.saveJson(suggestedFileName: 'empty.json', content: '   \n\t  '),
      throwsA(
        isA<TextFilePickerException>()
            .having((e) => e.code, 'code', 'EMPTY_CONTENT'),
      ),
    );
    expect(invoked, isFalse);
  });

  test('saveJson rejects 0-byte, missing, or truncated bytesWritten from native with WRITE_ERROR', () async {
    for (final badPayload in <Map<String, dynamic>>[
      {'fileName': 'empty.json', 'bytesWritten': 0},
      {'fileName': 'missing.json'},
      {'fileName': 'truncated.json', 'bytesWritten': 4},
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => badPayload);

      await expectLater(
        TextFilePicker.saveJson(
          suggestedFileName: 'state.json',
          content: '{"ok":true,"data":[1,2,3]}',
        ),
        throwsA(
          isA<TextFilePickerException>()
              .having((e) => e.code, 'code', 'WRITE_ERROR'),
        ),
      );
    }
  });
}

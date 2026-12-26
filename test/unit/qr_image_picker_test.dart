import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/storage/qr_image_picker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.ironiq.ironiq_gym_app/files');

  tearDown(() {
    QrImagePicker.debugPickImageOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('pickImage invokes pickImageFile with clamped maxBytes and trims fileName',
      () async {
    MethodCall? captured;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      captured = call;
      return <String, dynamic>{
        'fileName': '  inbody_570.png  ',
        'filePath': '/tmp/qr_import_12345.png',
      };
    });

    final picked = await QrImagePicker.pickImage(maxBytes: 999_999_999);
    expect(captured, isNotNull);
    expect(captured!.method, 'pickImageFile');
    final args = Map<String, dynamic>.from(captured!.arguments as Map);
    expect(args['maxBytes'], QrImagePicker.maxAllowedBytes);
    expect(picked, isNotNull);
    expect(picked!.fileName, 'inbody_570.png');
    expect(picked.filePath, '/tmp/qr_import_12345.png');

    // Also clamp below minMaxBytes to 1
    await QrImagePicker.pickImage(maxBytes: -42);
    final minArgs = Map<String, dynamic>.from(captured!.arguments as Map);
    expect(minArgs['maxBytes'], QrImagePicker.minMaxBytes);
  });

  test('pickImage falls back to qr_image when fileName is blank or missing',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      return <String, dynamic>{
        'fileName': '   ',
        'filePath': '/tmp/qr_import_999.jpg',
      };
    });

    final picked = await QrImagePicker.pickImage();
    expect(picked, isNotNull);
    expect(picked!.fileName, 'qr_image');
  });

  test('pickImage returns null when user cancels picker', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => null);

    expect(await QrImagePicker.pickImage(), isNull);
  });

  test('pickImage rejects blank, malformed, relative, traversal, and NUL filePaths',
      () async {
    final badPaths = <Object?>[
      null,
      123,
      '',
      '   ',
      'relative/qr_import_1.png',
      '/tmp/../etc/passwd',
      '/tmp/qr_import_1.png\u0000.jpg',
    ];
    for (final badPath in badPaths) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        return <String, dynamic>{
          'fileName': 'sheet.png',
          'filePath': badPath,
        };
      });

      await expectLater(
        QrImagePicker.pickImage(),
        throwsA(
          isA<QrImagePickerException>()
              .having((e) => e.code, 'code', 'READ_ERROR'),
        ),
        reason: 'Should reject unsafe filePath: $badPath',
      );
    }
  });

  test('MissingPluginException maps to QrImagePickerException(UNSUPPORTED)',
      () async {
    await expectLater(
      QrImagePicker.pickImage(),
      throwsA(
        isA<QrImagePickerException>()
            .having((e) => e.code, 'code', 'UNSUPPORTED'),
      ),
    );
  });

  test('PlatformException maps FILE_TOO_LARGE, PICKER_BUSY, and blank message',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(
        code: 'FILE_TOO_LARGE',
        message: 'Selected file exceeds the 15 MB limit.',
      );
    });
    await expectLater(
      QrImagePicker.pickImage(),
      throwsA(
        isA<QrImagePickerException>()
            .having((e) => e.code, 'code', 'FILE_TOO_LARGE')
            .having((e) => e.message, 'message',
                'Selected file exceeds the 15 MB limit.'),
      ),
    );

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(
        code: 'PICKER_BUSY',
        message: 'A file picker request is already in progress.',
      );
    });
    await expectLater(
      QrImagePicker.pickImage(),
      throwsA(
        isA<QrImagePickerException>()
            .having((e) => e.code, 'code', 'PICKER_BUSY'),
      ),
    );

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'READ_ERROR', message: '   ');
    });
    await expectLater(
      QrImagePicker.pickImage(),
      throwsA(
        isA<QrImagePickerException>()
            .having((e) => e.code, 'code', 'READ_ERROR')
            .having((e) => e.message, 'message',
                'Could not open the selected image.'),
      ),
    );
  });

  test(
      'cleanupTempFile deletes real qr_import_* temp file and refuses non-qr_import_, traversal, and symlink paths',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('ironiq_qr_unit_');
    try {
      final validTemp = File('${tempDir.path}/qr_import_test123.png');
      await validTemp.writeAsBytes(const [1, 2, 3, 4]);
      expect(await validTemp.exists(), isTrue);

      await QrImagePicker.cleanupTempFile(validTemp.path);
      expect(await validTemp.exists(), isFalse);

      // Non-qr_import_ file must NOT be deleted
      final unrelated = File('${tempDir.path}/user_backup.json');
      await unrelated.writeAsString('{}');
      await QrImagePicker.cleanupTempFile(unrelated.path);
      expect(await unrelated.exists(), isTrue);

      // Traversal path containing '..' must NOT be deleted
      final traversalTarget = File('${tempDir.path}/qr_import_keep.png');
      await traversalTarget.writeAsBytes(const [9, 8, 7]);
      await QrImagePicker.cleanupTempFile(
        '${tempDir.path}/sub/../qr_import_keep.png',
      );
      expect(await traversalTarget.exists(), isTrue);

      // Relative qr_import_* path must NOT be deleted
      final originalCwd = Directory.current;
      try {
        Directory.current = tempDir;
        final relativeTarget = File('${tempDir.path}/qr_import_relative.png');
        await relativeTarget.writeAsBytes(const [5, 6, 7]);
        await QrImagePicker.cleanupTempFile('qr_import_relative.png');
        expect(await relativeTarget.exists(), isTrue);
      } finally {
        Directory.current = originalCwd;
      }

      // Symlink named qr_import_* pointing to unrelated file must NOT delete link or target
      final symlink = Link('${tempDir.path}/qr_import_symlink.png');
      await symlink.create(unrelated.path);
      await QrImagePicker.cleanupTempFile(symlink.path);
      expect(
        await FileSystemEntity.type(symlink.path, followLinks: false),
        FileSystemEntityType.link,
      );
      expect(await unrelated.exists(), isTrue);
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  });
}

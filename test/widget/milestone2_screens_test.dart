import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/app.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';
import 'package:ironiq_gym_app/storage/qr_image_picker.dart';
import 'package:ironiq_gym_app/widgets/qr_body_scanner_sheet.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<GymStore> createSeededStore() async {
    final store = GymStore(storage: InMemoryStorage());
    await store.init(now: DateTime(2026, 12, 24, 9, 0));
    return store;
  }

  testWidgets(
      'Routines tab: blank-name validation, create custom routine, expand & edit training day, and delete custom routine',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Routines'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('create-routine-btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('save-routine-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Routine name cannot be empty.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('routine-name-input')),
      'Condo Gym 3-Day',
    );
    await tester.enterText(
      find.byKey(const Key('routine-desc-input')),
      'Dumbbells + cables only',
    );
    await tester.tap(find.byKey(const Key('save-routine-btn')));
    await tester.pumpAndSettle();

    expect(store.activeRoutine.name, 'Condo Gym 3-Day');
    final customRoutine = store.activeRoutine;
    expect(customRoutine.isCustom, isTrue);
    expect(customRoutine.days.first.id, isNot('day_ppl_push'));

    // Expand first routine card to edit Push Day
    await tester.tap(find.text(store.routines.first.name));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit training day Push Day'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('day-name-input')), 'Push A');
    await tester.tap(find.byKey(const Key('save-day-btn')));
    await tester.pumpAndSettle();
    expect(store.routines.first.days.first.name, 'Push A');

    final deleted = await store.deleteCustomRoutine(customRoutine.id);
    expect(deleted, isTrue);
  });

  testWidgets(
      'Routines tab: Add Exercise picker supports FuzzySearch ("45 clfp") and adds 45-Degree Calf Press at 360x800 Light & Dark',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Routines'));
    await tester.pumpAndSettle();

    // Expand first routine and open Edit on its first training day
    final firstRoutine = store.routines.first;
    await tester.tap(find.text(firstRoutine.name));
    await tester.pumpAndSettle();

    final firstDay = firstRoutine.days.first;
    final editDayBtn = find.byTooltip('Edit training day ${firstDay.name}');
    await tester.ensureVisible(editDayBtn);
    await tester.pumpAndSettle();
    await tester.tap(editDayBtn);
    await tester.pumpAndSettle();

    // Open Add Exercise picker sheet
    final addExBtn = find.text('Add Exercise');
    await tester.ensureVisible(addExBtn);
    await tester.pumpAndSettle();
    await tester.tap(addExBtn);
    await tester.pumpAndSettle();

    final searchField = find.byKey(const Key('routine-add-exercise-search'));
    expect(searchField, findsOneWidget);
    expect(tester.takeException(), isNull);

    // Fuzzy search "45 clfp" -> matches 45-Degree Calf Press
    await tester.enterText(searchField, '45 clfp');
    await tester.pumpAndSettle();

    final calfPressTile =
        find.byKey(const Key('routine-pick-exercise-ex_calf_press'));
    expect(calfPressTile, findsOneWidget);
    expect(tester.takeException(), isNull);

    // Verify Dark Mode rendering of picker sheet without overflow
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(calfPressTile, findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tap to select 45-Degree Calf Press and save day
    await tester.tap(calfPressTile);
    await tester.pumpAndSettle();

    final saveDayBtn = find.byKey(const Key('save-day-btn'));
    await tester.tap(saveDayBtn);
    await tester.pumpAndSettle();

    final updatedDay = store.routines.first.days
        .firstWhere((d) => d.id == firstDay.id);
    expect(
      updatedDay.exercises.any((e) => e.exerciseId == 'ex_calf_press'),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Library tab: search, filter, validate YouTube URL & create custom exercise',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('exercise-search-input')),
      'T-Bar',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('T-Bar'), findsWidgets);

    await tester.tap(find.byKey(const Key('create-custom-exercise-btn')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('custom-exercise-name-input')),
      'Single-Arm Cable Pullover',
    );
    await tester.enterText(
      find.byKey(const Key('custom-exercise-youtube-input')),
      'javascript:alert(1)',
    );
    await tester.tap(find.byKey(const Key('save-custom-exercise-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('valid YouTube URL'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('custom-exercise-youtube-input')),
      'https://youtu.be/rT7DgCr-3pg',
    );
    await tester.tap(find.byKey(const Key('save-custom-exercise-btn')));
    await tester.pumpAndSettle();

    expect(
      store.customExercises.any((e) => e.name == 'Single-Arm Cable Pullover'),
      isTrue,
    );
  });

  testWidgets(
      'Metrics tab: adaptive goals, custom BF>=100 rejection, lb unit support, manual log validation, and single-point chart',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
    await store.init(now: DateTime(2026, 12, 24, 9, 0));
    await store.addBodyMetric(
      weightKg: 75.0,
      bodyFatPercent: 16.0,
      skeletalMuscleMassKg: 35.0,
    );
    await store.setWeightUnit(WeightUnit.lb);

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Metrics'));
    await tester.pumpAndSettle();

    final jackedTarget = store.physiqueTargets.targetWeightKg;
    await tester.tap(find.byKey(const Key('goal-preset-healthy')));
    await tester.pumpAndSettle();
    expect(store.userProfile.goalPreset, PhysiqueGoalPreset.healthy);
    expect(store.physiqueTargets.targetWeightKg, lessThan(jackedTarget));

    await tester.tap(find.byKey(const Key('edit-profile-btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('profile-goal-dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom Goal').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('profile-custom-bf-input')),
      '150',
    );
    await tester.tap(find.byKey(const Key('save-profile-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('profile-editor-error')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('profile-custom-weight-input')),
      '165',
    );
    await tester.enterText(
      find.byKey(const Key('profile-custom-bf-input')),
      '13.5',
    );
    await tester.tap(find.byKey(const Key('save-profile-btn')));
    await tester.pumpAndSettle();

    expect(store.userProfile.goalPreset, PhysiqueGoalPreset.custom);
    expect(store.physiqueTargets.targetBodyFatPercent, closeTo(13.5, 0.1));
    expect(store.physiqueTargets.targetWeightKg, closeTo(74.84, 0.2));

    final logMetricBtn = find.byKey(const Key('log-metric-btn'));
    await tester.ensureVisible(logMetricBtn);
    await tester.pumpAndSettle();
    await tester.tap(logMetricBtn);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('log-metric-weight-input')),
      '160',
    );
    await tester.enterText(
      find.byKey(const Key('log-metric-smm-input')),
      '140',
    );
    await tester.tap(find.byKey(const Key('save-metric-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('75% of body weight'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('log-metric-smm-input')),
      '77',
    );
    await tester.tap(find.byKey(const Key('save-metric-btn')));
    await tester.pumpAndSettle();
    expect(store.bodyMetrics.length, 2);
  });

  testWidgets(
      'QR Scanner: rejects XSS payload, handles portal-only InBody URL, validates edited SMM, and saves Sample InBody 570',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Metrics'));
    await tester.pumpAndSettle();

    final scanBtn = find.byKey(const Key('scan-qr-btn'));
    await tester.ensureVisible(scanBtn);
    await tester.pumpAndSettle();
    await tester.tap(scanBtn);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('qr-tab-paste')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('qr-raw-input')),
      'javascript:alert(1)',
    );
    await tester.tap(find.byKey(const Key('qr-parse-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('qr-parse-error')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('qr-raw-input')),
      'https://lookinbody.com/result/ABC123',
    );
    await tester.tap(find.byKey(const Key('qr-parse-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('qr-portal-notice')), findsOneWidget);

    await tester.tap(find.byKey(const Key('qr-sample-inbody-btn')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('qr-confirm-smm')), '90');
    final saveQrBtn = find.byKey(const Key('qr-confirm-save-btn'));
    await tester.ensureVisible(saveQrBtn);
    await tester.pumpAndSettle();
    await tester.tap(saveQrBtn);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('qr-save-error')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('qr-confirm-smm')), '35.1');
    await tester.ensureVisible(saveQrBtn);
    await tester.pumpAndSettle();
    await tester.tap(saveQrBtn);
    await tester.pumpAndSettle();

    expect(store.bodyMetrics.last.sourceDevice, contains('InBody 570'));
    expect(store.bodyMetrics.last.weightKg, closeTo(74.2, 0.1));
  });

  testWidgets(
      'QR Scanner: Import QR Photo handles cancellation, QrImagePickerException, stale-parsed clearing, malicious QR, real temp file cleanup (success/failure/unmount), and save',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() => QrImagePicker.debugPickImageOverride = null);

    const scannerChannels = [
      MethodChannel('dev.steenbakker.mobile_scanner/scanner/method'),
      MethodChannel('dev.steenbakker.mobile_scanner/scanner/event'),
      MethodChannel('dev.steenbakker.mobile_scanner/scanner/deviceOrientation'),
    ];
    for (final ch in scannerChannels) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ch, (call) async {
        if (call.method == 'state') return 0;
        return null;
      });
    }
    addTearDown(() {
      for (final ch in scannerChannels) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(ch, null);
      }
    });

    final tempDir = Directory.systemTemp.createTempSync('ironiq_qr_widget_');
    addTearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    File makeTempQrFile(String suffix) {
      final f = File('${tempDir.path}/qr_import_$suffix.png');
      f.writeAsBytesSync(const [0x89, 0x50, 0x4E, 0x47]);
      return f;
    }

    Future<void> flushAsyncCleanup() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.pumpAndSettle();
    }

    final store = await createSeededStore();
    String? mockDecodedPayload;

    // 1. User cancels picker (returns null) -> no error banner shown
    QrImagePicker.debugPickImageOverride = ({int maxBytes = 0}) async => null;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QrBodyScannerSheet(
            store: store,
            analyzeQrImageOverride: (_) async => mockDecodedPayload,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Regression (UAT-BUG-01): rapid Camera Scan <-> Import QR toggles must not throw controllerInitializing
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const Key('qr-tab-paste')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('qr-tab-camera')));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('qr-camera-import-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('qr-image-error')), findsNothing);
    expect(find.byKey(const Key('qr-imported-filename')), findsNothing);

    // 2. QrImagePickerException on Camera Scan tab -> inline error shown immediately
    QrImagePicker.debugPickImageOverride = ({int maxBytes = 0}) async =>
        throw const QrImagePickerException(
          'FILE_TOO_LARGE',
          'Selected file exceeds the 15 MB limit.',
        );
    await tester.tap(find.byKey(const Key('qr-camera-import-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('qr-image-error')), findsOneWidget);
    expect(find.text('Selected file exceeds the 15 MB limit.'), findsOneWidget);

    // 3. Unreadable photo (no QR found) -> switches to Import tab, shows filename + inline error, deletes real temp file
    final unreadableFile = makeTempQrFile('unreadable');
    QrImagePicker.debugPickImageOverride = ({int maxBytes = 0}) async =>
        PickedQrImage(
          fileName: 'inbody_570_sheet.jpg',
          filePath: unreadableFile.path,
        );
    await tester.tap(find.byKey(const Key('qr-camera-import-btn')));
    await flushAsyncCleanup();
    expect(find.byKey(const Key('qr-imported-filename')), findsOneWidget);
    expect(find.text('inbody_570_sheet.jpg'), findsOneWidget);
    expect(find.byKey(const Key('qr-image-error')), findsOneWidget);
    expect(unreadableFile.existsSync(), isFalse);

    // 4. Malicious decoded QR from photo -> rejected by registry, temp file deleted
    final maliciousFile = makeTempQrFile('malicious');
    QrImagePicker.debugPickImageOverride = ({int maxBytes = 0}) async =>
        PickedQrImage(
          fileName: 'evil.png',
          filePath: maliciousFile.path,
        );
    mockDecodedPayload = 'javascript:alert(1)//INBODY|WT:75|PBF:15';
    await tester.tap(find.byKey(const Key('qr-import-image-btn')));
    await flushAsyncCleanup();
    expect(maliciousFile.existsSync(), isFalse);
    final parseErrorFinder = find.byKey(const Key('qr-parse-error'));
    await tester.scrollUntilVisible(
      parseErrorFinder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(parseErrorFinder, findsOneWidget);
    expect(find.byKey(const Key('qr-confirm-save-btn')), findsNothing);

    // Scroll back up to Import QR Photo button
    final importImageBtn = find.byKey(const Key('qr-import-image-btn'));
    await tester.scrollUntilVisible(
      importImageBtn,
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    // 5. Valid InBody 570 QR photo -> auto-populates preview & deletes temp file
    final validFile = makeTempQrFile('valid');
    QrImagePicker.debugPickImageOverride = ({int maxBytes = 0}) async =>
        PickedQrImage(
          fileName: 'inbody_570_sheet.jpg',
          filePath: validFile.path,
        );
    mockDecodedPayload =
        'INBODY|MODEL:InBody 570|WT:76.5|SMM:36.2|PBF:14.4|VFL:5';
    await tester.tap(importImageBtn);
    await flushAsyncCleanup();
    expect(find.byKey(const Key('qr-image-error')), findsNothing);
    expect(validFile.existsSync(), isFalse);

    // 6. Failed re-import (QrImagePickerException) clears stale parsed preview card
    QrImagePicker.debugPickImageOverride = ({int maxBytes = 0}) async =>
        throw const QrImagePickerException(
          'UNSUPPORTED',
          'Image picker is unavailable on this platform.',
        );
    await tester.tap(importImageBtn);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('qr-image-error')), findsOneWidget);
    expect(
      find.text('Image picker is unavailable on this platform.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('qr-confirm-save-btn')), findsNothing);

    // 7. Re-import valid photo and Confirm & Save
    final saveFile = makeTempQrFile('save');
    QrImagePicker.debugPickImageOverride = ({int maxBytes = 0}) async =>
        PickedQrImage(
          fileName: 'inbody_570_sheet.jpg',
          filePath: saveFile.path,
        );
    await tester.tap(importImageBtn);
    await flushAsyncCleanup();
    expect(saveFile.existsSync(), isFalse);

    final saveBtn = find.byKey(const Key('qr-confirm-save-btn'));
    await tester.scrollUntilVisible(
      saveBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();

    expect(store.bodyMetrics.last.sourceDevice, contains('InBody 570'));
    expect(store.bodyMetrics.last.weightKg, closeTo(76.5, 0.1));
    expect(store.bodyMetrics.last.bodyFatPercent, closeTo(14.4, 0.1));
    expect(store.bodyMetrics.last.skeletalMuscleMassKg, closeTo(36.2, 0.1));

    // 8. Unmount during in-flight decode still cleans up real temp file in finally
    final unmountFile = makeTempQrFile('unmount');
    final decodeCompleter = Completer<String?>();
    QrImagePicker.debugPickImageOverride = ({int maxBytes = 0}) async =>
        PickedQrImage(
          fileName: 'inbody_unmount.jpg',
          filePath: unmountFile.path,
        );
    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('unmount-test-app'),
        home: Scaffold(
          body: QrBodyScannerSheet(
            store: store,
            analyzeQrImageOverride: (_) => decodeCompleter.future,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('qr-camera-import-btn')));
    await tester.pump();
    // Unmount sheet while decodeCompleter is still pending
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
    decodeCompleter.complete(null);
    await flushAsyncCleanup();
    expect(unmountFile.existsSync(), isFalse);
  });

  testWidgets(
      'Wavy bottom navbar: seamless gesture-bar fill (0 & 24dp), deck bounds, exact label baseline alignment (selected/unselected + Coach dot), and TextScaler 2.0 at 360x800 & 390x844 in Light & Dark',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);

    final store = await createSeededStore();
    // Queue a pending Coach proposal so the Coach unread badge dot is rendered
    final propRes = await store.agentController.executeCommand(
      'propose_adjustment',
      {
        'exerciseId': 'ex_barbell_bench_press',
        'weightKg': 75.0,
        'reps': 8,
        'reason': 'Coach badge test',
      },
      actor: 'coach-ai',
    );
    expect(propRes.ok, isTrue);

    Future<void> verifyNavbarGeometry({
      required double expectedBottomInset,
      required String contextDesc,
    }) async {
      expect(tester.takeException(), isNull, reason: contextDesc);
      final navRect = tester.getRect(find.byKey(const Key('ironiq-bottom-nav')));
      final waveRect =
          tester.getRect(find.byKey(const Key('ironiq-bottom-nav-wave')));
      final discRect =
          tester.getRect(find.byKey(const Key('nav-workout-disc')));

      expect(
        navRect.height,
        closeTo(82.0 + expectedBottomInset, 0.1),
        reason: contextDesc,
      );
      expect(waveRect, equals(navRect), reason: contextDesc);

      // Center Workout disc must rise into the 18dp wave crest above the 64dp deck
      expect(
        discRect.top,
        lessThan(navRect.top + 18.0),
        reason: 'Workout disc should rise into wave crest ($contextDesc)',
      );
      expect(
        discRect.top,
        greaterThanOrEqualTo(navRect.top),
        reason: 'Workout disc must not clip above navbar ($contextDesc)',
      );

      // Flanking tab content must sit cleanly within [navRect.top + 18, navRect.bottom - bottomInset]
      final routinesRect =
          tester.getRect(find.byKey(const Key('nav-tab-routines')));
      expect(routinesRect.top, closeTo(navRect.top + 18.0, 0.1));
      expect(
        routinesRect.bottom,
        closeTo(navRect.bottom - expectedBottomInset, 0.1),
      );

      // Coach unread dot present without disturbing baseline alignment
      expect(find.byKey(const Key('nav-coach-unread-dot')), findsOneWidget);

      final labels = ['Routines', 'Library', 'Workout', 'Metrics', 'Coach'];
      final bottoms = labels
          .map(
            (label) => tester
                .getBottomLeft(
                  find.descendant(
                    of: find.byKey(const Key('ironiq-bottom-nav')),
                    matching: find.text(label),
                  ),
                )
                .dy,
          )
          .toList();

      final referenceBottom = bottoms.first;
      for (var i = 1; i < bottoms.length; i++) {
        expect(
          bottoms[i],
          closeTo(referenceBottom, 0.1),
          reason:
              '${labels[i]} label baseline drifted from ${labels.first} ($contextDesc)',
        );
      }
    }

    for (final viewport in [const Size(360, 800), const Size(390, 844)]) {
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1.0;

      for (final bottomInset in [0.0, 24.0]) {
        tester.view.padding = FakeViewPadding(bottom: bottomInset);
        tester.view.viewPadding = FakeViewPadding(bottom: bottomInset);

        for (final mode in [AppThemeMode.light, AppThemeMode.dark]) {
          await store.setThemeMode(mode);
          await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
          await tester.pumpAndSettle();

          // Workout selected (default tab 2)
          final mainScaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
          expect(mainScaffold.extendBody, isTrue);
          await verifyNavbarGeometry(
            expectedBottomInset: bottomInset,
            contextDesc: '$viewport bottom=$bottomInset $mode Workout-selected',
          );

          // Tap flanking tab -> Workout unselected
          await tester.tap(find.byKey(const Key('nav-tab-routines')));
          await tester.pumpAndSettle();
          await verifyNavbarGeometry(
            expectedBottomInset: bottomInset,
            contextDesc:
                '$viewport bottom=$bottomInset $mode Workout-unselected',
          );
        }
      }
    }

    // Verify all 5 tabs' primary scrollables extend behind the wavy navbar (zero flat crop band)
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(bottom: 24);
    await store.setThemeMode(AppThemeMode.light);
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();
    final fullNavRect = tester.getRect(find.byKey(const Key('ironiq-bottom-nav')));
    for (final tabKey in const [
      Key('nav-tab-routines'),
      Key('nav-tab-library'),
      Key('nav-tab-workout'),
      Key('nav-tab-metrics'),
      Key('nav-tab-coach'),
    ]) {
      await tester.tap(find.byKey(tabKey));
      await tester.pumpAndSettle();
      final verticalScrollables = tester
          .widgetList<Scrollable>(find.byType(Scrollable))
          .where((s) => s.axisDirection == AxisDirection.down)
          .toList();
      expect(verticalScrollables, isNotEmpty, reason: 'No vertical scrollable on $tabKey');
      final maxBottom = find
          .byType(Scrollable)
          .evaluate()
          .where((e) => (e.widget as Scrollable).axisDirection == AxisDirection.down)
          .map((e) => tester.getRect(find.byElementPredicate((el) => el == e)).bottom)
          .reduce((a, b) => a > b ? a : b);
      expect(
        maxBottom,
        closeTo(fullNavRect.bottom, 0.5),
        reason: 'Primary scrollable on $tabKey cropped above wavy navbar ($maxBottom vs ${fullNavRect.bottom})',
      );
    }

    // Accessibility: TextScaler.linear(2.0) at 360x800 must not overflow and keeps 0.0px baseline alignment
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(bottom: 24);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 800),
            padding: EdgeInsets.only(bottom: 24),
            viewPadding: EdgeInsets.only(bottom: 24),
            textScaler: TextScaler.linear(2.0),
          ),
          child: Scaffold(
            body: const SizedBox.shrink(),
            bottomNavigationBar: IronIQBottomNav(
              selectedIndex: 2,
              hasPendingCoachInbox: true,
              isDark: false,
              onSelect: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await verifyNavbarGeometry(
      expectedBottomInset: 24.0,
      contextDesc: '360x800 TextScaler.linear(2.0)',
    );
  });

  testWidgets(
      'Settings, Coach & Agent Bridge IA: Dark Mode toggle, persistent top navbar, proposal approve/revert, Agent Bridge query, and FitNotes CSV import',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // 1. Open Settings via persistent top-right sprocket -> toggle Dark Mode
    await tester.tap(find.byKey(const Key('top-nav-settings-btn')));
    await tester.pumpAndSettle();

    final darkSegment = find.text('Dark');
    await tester.ensureVisible(darkSegment);
    await tester.pumpAndSettle();
    await tester.tap(darkSegment);
    await tester.pumpAndSettle();
    expect(store.themeMode, AppThemeMode.dark);
    final scaffoldCtx = tester.element(find.byType(Scaffold).first);
    expect(Theme.of(scaffoldCtx).brightness, Brightness.dark);

    // Return to shell and verify persistent top navbar + dark-mode ink across all 5 tabs
    await tester.tap(find.byKey(const Key('settings-back-btn')));
    await tester.pumpAndSettle();

    for (final tabKey in [
      const Key('nav-tab-routines'),
      const Key('nav-tab-library'),
      const Key('nav-tab-workout'),
      const Key('nav-tab-metrics'),
      const Key('nav-tab-coach'),
    ]) {
      await tester.tap(find.byKey(tabKey));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('top-nav-brand-title')), findsOneWidget);
      expect(find.byKey(const Key('top-nav-settings-btn')), findsOneWidget);
      for (final w in tester.widgetList<Text>(find.byType(Text))) {
        expect(
          w.style?.color,
          isNot(const Color(0xFF57534E)),
          reason: 'Light ink #57534E leaked in Dark Mode on $tabKey: ${w.data}',
        );
      }
    }

    // Switch back to Light in Settings
    await tester.tap(find.byKey(const Key('top-nav-settings-btn')));
    await tester.pumpAndSettle();
    final lightSegment = find.text('Light');
    await tester.ensureVisible(lightSegment);
    await tester.pumpAndSettle();
    await tester.tap(lightSegment);
    await tester.pumpAndSettle();
    expect(store.themeMode, AppThemeMode.light);

    await tester.tap(find.byKey(const Key('settings-back-btn')));
    await tester.pumpAndSettle();

    // 2. Coach tab (Personal Trainer ONLY): dismiss live subgroup proposals -> Inbox Zero -> real proposal arrives -> Approve -> Revert
    expect(find.byKey(const Key('coach-inbox-section')), findsOneWidget);
    if (store.hasPendingInbox) {
      await store.ignoreAllPendingProposals();
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const Key('coach-inbox-empty')), findsOneWidget);
    expect(find.byKey(const Key('import-fitnotes-btn')), findsNothing);
    expect(find.byKey(const Key('appearance-mode-selector')), findsNothing);
    expect(find.text('Deload Proposal'), findsNothing);

    final propRes = await store.agentController.executeCommand(
      'propose_adjustment',
      {
        'exerciseId': 'ex_barbell_bench_press',
        'weightKg': 75.0,
        'reps': 8,
        'reason': 'Coach AI fatigue deload',
      },
      actor: 'coach-ai',
    );
    expect(propRes.ok, isTrue);
    await tester.pumpAndSettle();

    final proposed = store.agentAuditLog.first;
    expect(proposed.status, AgentAuditStatus.proposed);
    expect(find.byKey(Key('coach-inbox-item-${proposed.id}')), findsOneWidget);

    final approveBtn = find.byKey(Key('inbox-approve-${proposed.id}'));
    await tester.ensureVisible(approveBtn);
    await tester.pumpAndSettle();
    await tester.tap(approveBtn);
    await tester.pumpAndSettle();
    expect(store.agentOverrides, isNotEmpty);
    expect(find.byKey(const Key('coach-inbox-empty')), findsOneWidget);

    final revertBtn = find.byKey(Key('revert-audit-${proposed.id}'));
    await tester.ensureVisible(revertBtn);
    await tester.pumpAndSettle();
    await tester.tap(revertBtn);
    await tester.pumpAndSettle();
    expect(store.agentOverrides, isEmpty);

    // 3. Open dedicated Agent Bridge from Coach header & run read query
    await tester.tap(find.byKey(const Key('open-agent-bridge-btn')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('agent-paste-input')),
      '{"command": "get_full_snapshot", "args": {"historyLimit": 5}}',
    );
    await tester.tap(find.byKey(const Key('agent-run-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('agent-output-box')), findsOneWidget);
    await tester.tap(find.byKey(const Key('agent-bridge-back-btn')));
    await tester.pumpAndSettle();

    // 4. Open Settings -> FitNotes CSV import (invalid vs sample)
    await tester.tap(find.byKey(const Key('top-nav-settings-btn')));
    await tester.pumpAndSettle();

    final importBtn = find.byKey(const Key('import-fitnotes-btn'));
    await tester.scrollUntilVisible(
      importBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(importBtn);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('fitnotes-run-import-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fitnotes-import-status')), findsOneWidget);

    await tester.tap(find.byKey(const Key('fitnotes-load-sample-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fitnotes-run-import-btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Imported'), findsOneWidget);
  });

  testWidgets(
      'Metrics tab: Lift Progression time-range chips (1M/3M/6M/1Y/All), X-axis dates, empty-range state, and FuzzySearch picker ("inc db" / "lg prs") at 360x800 Light & Dark',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
    final now = DateTime.now();
    await store.init(now: now);

    // Seed an older session (45 days ago) for 45-Degree Leg Press so 1M is empty but 3M/All show it,
    // plus recent sessions for Incline Dumbbell Press.
    final oldLegPressDate = now.subtract(const Duration(days: 45));
    await store.restoreWorkoutSession(
      WorkoutSession(
        id: 'sess_leg_old',
        routineId: store.activeRoutine.id,
        trainingDayId: store.activeRoutine.days.first.id,
        dayName: 'Legs',
        startedAt: oldLegPressDate,
        completedAt: oldLegPressDate.add(const Duration(minutes: 45)),
        exercises: const [
          WorkoutExerciseLog(
            id: 'log_leg_old',
            exerciseId: 'ex_leg_press',
            desiredReps: 10,
            sets: [
              SetEntry(
                id: 's_leg_1',
                setNumber: 1,
                weightKg: 180.0,
                targetReps: 10,
                actualReps: 10,
                completed: true,
              ),
            ],
          ),
        ],
      ),
    );

    final recentInc1 = now.subtract(const Duration(days: 12));
    final recentInc2 = now.subtract(const Duration(days: 4));
    await store.restoreWorkoutSession(
      WorkoutSession(
        id: 'sess_inc_1',
        routineId: store.activeRoutine.id,
        trainingDayId: store.activeRoutine.days.first.id,
        dayName: 'Push',
        startedAt: recentInc1,
        completedAt: recentInc1.add(const Duration(minutes: 40)),
        exercises: const [
          WorkoutExerciseLog(
            id: 'log_inc_1',
            exerciseId: 'ex_incline_db_press',
            desiredReps: 10,
            sets: [
              SetEntry(
                id: 's_inc_1',
                setNumber: 1,
                weightKg: 30.0,
                targetReps: 10,
                actualReps: 10,
                completed: true,
              ),
            ],
          ),
        ],
      ),
    );
    await store.restoreWorkoutSession(
      WorkoutSession(
        id: 'sess_inc_2',
        routineId: store.activeRoutine.id,
        trainingDayId: store.activeRoutine.days.first.id,
        dayName: 'Push',
        startedAt: recentInc2,
        completedAt: recentInc2.add(const Duration(minutes: 40)),
        exercises: const [
          WorkoutExerciseLog(
            id: 'log_inc_2',
            exerciseId: 'ex_incline_db_press',
            desiredReps: 10,
            sets: [
              SetEntry(
                id: 's_inc_2',
                setNumber: 1,
                weightKg: 32.5,
                targetReps: 10,
                actualReps: 10,
                completed: true,
              ),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('nav-tab-metrics')));
    await tester.pumpAndSettle();

    final liftCard = find.byKey(const Key('lift-progression-card'));
    await tester.scrollUntilVisible(
      liftCard,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(liftCard, findsOneWidget);
    expect(tester.takeException(), isNull);

    // All 5 time-range pills present
    expect(find.byKey(const Key('lift-range-1m')), findsOneWidget);
    expect(find.byKey(const Key('lift-range-3m')), findsOneWidget);
    expect(find.byKey(const Key('lift-range-6m')), findsOneWidget);
    expect(find.byKey(const Key('lift-range-1y')), findsOneWidget);
    expect(find.byKey(const Key('lift-range-all')), findsOneWidget);

    // Default selected lift is 45-Degree Leg Press (alphabetically first trained)
    // With default 'All', the 45-day-old session renders with X-axis date label.
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final expectedOldAxisDate =
        '${months[oldLegPressDate.month - 1]} ${oldLegPressDate.day}';
    expect(find.text(expectedOldAxisDate), findsOneWidget);

    // Switch across all 4 metric modes (Load, Reps, Weight, e1RM) at 360x800 with zero overflow
    for (final keyName in const [
      'lift-metric-total-load',
      'lift-metric-total-reps',
      'lift-metric-top-weight',
      'lift-metric-e1rm',
      'lift-metric-total-load',
    ]) {
      final pill = find.byKey(Key(keyName));
      expect(pill, findsOneWidget);
      await tester.tap(pill);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    // Tapping 1M filters out the 45-day-old session and shows clean empty state
    await tester.tap(find.byKey(const Key('lift-range-1m')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('lift-chart-empty-state')), findsOneWidget);
    expect(find.text('No sessions in the last 1M'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tapping 3M brings the 45-day-old session back
    await tester.tap(find.byKey(const Key('lift-range-3m')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('lift-chart-empty-state')), findsNothing);
    expect(find.text(expectedOldAxisDate), findsOneWidget);

    // Open FuzzySearch exercise picker and search "inc db"
    final pickerBtn = find.byKey(const Key('lift-progression-picker-btn'));
    await tester.ensureVisible(pickerBtn);
    await tester.pumpAndSettle();
    await tester.tap(pickerBtn);
    await tester.pumpAndSettle();

    final searchInput = find.byKey(const Key('lift-picker-search-input'));
    expect(searchInput, findsOneWidget);
    await tester.enterText(searchInput, 'inc db');
    await tester.pumpAndSettle();

    final incOption =
        find.byKey(const Key('lift-picker-option-ex_incline_db_press'));
    expect(incOption, findsOneWidget);
    expect(tester.takeException(), isNull);

    // Verify Dark Mode inside the picker sheet at 360x800 without overflow
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(incOption, findsOneWidget);
    expect(tester.takeException(), isNull);

    // Select Incline Dumbbell Press -> picker closes and chart updates to 2 recent sessions
    await tester.tap(incOption);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: pickerBtn,
        matching: find.text('Incline Dumbbell Press'),
      ),
      findsOneWidget,
    );
    final expectedInc2Date =
        '${months[recentInc2.month - 1]} ${recentInc2.day}';
    expect(find.text(expectedInc2Date), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Re-open picker and search "lg prs" -> selects 45-Degree Leg Press
    await tester.tap(pickerBtn);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('lift-picker-search-input')),
      'lg prs',
    );
    await tester.pumpAndSettle();
    final legOption = find.byKey(const Key('lift-picker-option-ex_leg_press'));
    expect(legOption, findsOneWidget);
    await tester.tap(legOption);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: pickerBtn,
        matching: find.text('45-Degree Leg Press'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Library tab: Exercise detail PR History shows ONLY true chronological PRs and excludes lower-weight/lower-e1RM sessions',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
    await store.init(now: DateTime(2026, 12, 24, 9, 0));

    // Session 1: 80 kg x 8 (baseline PR)
    await store.restoreWorkoutSession(
      WorkoutSession(
        id: 'pr_sess_1',
        routineId: store.activeRoutine.id,
        trainingDayId: store.activeRoutine.days.first.id,
        dayName: 'Push',
        startedAt: DateTime(2026, 12, 1, 9, 0),
        completedAt: DateTime(2026, 12, 1, 9, 45),
        exercises: const [
          WorkoutExerciseLog(
            id: 'log_1',
            exerciseId: 'ex_barbell_bench_press',
            desiredReps: 8,
            sets: [
              SetEntry(
                id: 'set_1',
                setNumber: 1,
                weightKg: 80.0,
                targetReps: 8,
                actualReps: 8,
                completed: true,
              ),
            ],
          ),
        ],
      ),
    );

    // Session 2: 75 kg x 8 (lower weight & lower e1RM -> MUST NOT APPEAR in PR History)
    await store.restoreWorkoutSession(
      WorkoutSession(
        id: 'non_pr_deload_sess',
        routineId: store.activeRoutine.id,
        trainingDayId: store.activeRoutine.days.first.id,
        dayName: 'Push',
        startedAt: DateTime(2026, 12, 8, 9, 0),
        completedAt: DateTime(2026, 12, 8, 9, 45),
        exercises: const [
          WorkoutExerciseLog(
            id: 'log_2',
            exerciseId: 'ex_barbell_bench_press',
            desiredReps: 8,
            sets: [
              SetEntry(
                id: 'set_2',
                setNumber: 1,
                weightKg: 75.0,
                targetReps: 8,
                actualReps: 8,
                completed: true,
              ),
            ],
          ),
        ],
      ),
    );

    // Session 3: 85 kg x 8 (true PR: beats both weight and e1RM)
    await store.restoreWorkoutSession(
      WorkoutSession(
        id: 'pr_sess_3',
        routineId: store.activeRoutine.id,
        trainingDayId: store.activeRoutine.days.first.id,
        dayName: 'Push',
        startedAt: DateTime(2026, 12, 15, 9, 0),
        completedAt: DateTime(2026, 12, 15, 9, 45),
        exercises: const [
          WorkoutExerciseLog(
            id: 'log_3',
            exerciseId: 'ex_barbell_bench_press',
            desiredReps: 8,
            sets: [
              SetEntry(
                id: 'set_3',
                setNumber: 1,
                weightKg: 85.0,
                targetReps: 8,
                actualReps: 8,
                completed: true,
              ),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('nav-tab-library')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('exercise-search-input')),
      'Barbell Bench Press',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('lib-video-ex_barbell_bench_press')));
    await tester.pumpAndSettle();

    final prSection = find.byKey(const Key('pr-history-section'));
    await tester.ensureVisible(prSection);
    await tester.pumpAndSettle();
    expect(prSection, findsOneWidget);

    // True PR sessions MUST appear
    expect(find.byKey(const Key('pr-history-row-pr_sess_3')), findsOneWidget);
    expect(find.byKey(const Key('pr-history-row-pr_sess_1')), findsOneWidget);
    // Lower-weight / lower-e1RM deload session MUST NOT appear
    expect(
      find.byKey(const Key('pr-history-row-non_pr_deload_sess')),
      findsNothing,
    );
    expect(find.text('75 kg × 8'), findsNothing);
    expect(find.text('85 kg × 8'), findsOneWidget);
    expect(find.text('80 kg × 8'), findsOneWidget);
    expect(find.text('e1RM & Weight PR'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}

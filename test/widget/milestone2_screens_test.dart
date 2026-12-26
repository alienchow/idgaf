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
      'QR Scanner: Import QR Photo decodes InBody image, populates fields, saves metric, and handles unreadable photo',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() => QrImagePicker.debugPickImageOverride = null);

    final store = await createSeededStore();
    String? mockDecodedPayload;

    QrImagePicker.debugPickImageOverride = ({int maxBytes = 0}) async =>
        const PickedQrImage(
          fileName: 'inbody_570_sheet.jpg',
          filePath: '/tmp/nonexistent_test_qr.jpg',
        );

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

    // 1. Unreadable photo (no QR found) -> clean inline error, switches to Import tab
    await tester.tap(find.byKey(const Key('qr-camera-import-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('qr-imported-filename')), findsOneWidget);
    expect(find.text('inbody_570_sheet.jpg'), findsOneWidget);
    expect(find.byKey(const Key('qr-image-error')), findsOneWidget);

    // 2. Valid InBody 570 QR photo -> auto-populates preview and saves
    mockDecodedPayload =
        'INBODY|MODEL:InBody 570|WT:76.5|SMM:36.2|PBF:14.4|VFL:5';
    await tester.tap(find.byKey(const Key('qr-import-image-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('qr-image-error')), findsNothing);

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

    // 2. Coach tab (Personal Trainer ONLY): Inbox Zero -> real proposal arrives -> Approve -> Revert
    expect(find.byKey(const Key('coach-inbox-section')), findsOneWidget);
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
}

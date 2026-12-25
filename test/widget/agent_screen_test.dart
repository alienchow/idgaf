import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/app.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';
import 'package:ironiq_gym_app/storage/text_file_picker.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<GymStore> createSeededStore() async {
    final store = GymStore(storage: InMemoryStorage());
    await store.init(now: DateTime(2026, 12, 24, 9, 0));
    return store;
  }

  testWidgets(
      'Coach AI tab renders Routine Stability & Evolution locked state in Light & Dark themes with zero overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.setThemeMode(AppThemeMode.light);
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Coach AI'));
    await tester.pumpAndSettle();

    final cardFinder = find.byKey(const Key('routine-evolution-card'));
    await tester.scrollUntilVisible(
      cardFinder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(cardFinder, findsOneWidget);
    expect(find.text('Routine Locked for Observable Progress'), findsOneWidget);
    expect(
      find.textContaining('mesocycle window — no random swaps'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Switch to Dark theme (Braun Matte Charcoal) -> zero overflow
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(cardFinder, findsOneWidget);
    expect(find.text('Routine Locked for Observable Progress'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Coach AI tab renders 3.5+ month plateau swap cards with Keep Current and audited Apply Swap in Light & Dark themes',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.switchRoutine('routine_full_body');
    final dayA = store.activeRoutine.days.first;
    final now = DateTime.now();

    // Seed 7 sessions spanning 120+ days up to 3 days ago where ex_leg_press stalls at 140 kg x 10 @ RPE 9.5
    final offsets = [125, 105, 85, 60, 40, 20, 3];
    for (final daysAgo in offsets) {
      final ts = now.subtract(Duration(days: daysAgo));
      await store.startWorkout(dayA);
      final legPressLog = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press');
      for (final s in legPressLog.sets) {
        await store.updateActiveSet(
          exerciseId: 'ex_leg_press',
          setId: s.id,
          weightKg: 140.0,
          actualReps: 10,
          rpe: 9.5,
          completed: true,
        );
      }
      await store.finishActiveWorkout(completedAt: ts);
    }

    final report = store.evaluateActiveRoutineEvolution();
    expect(report.hasSwapCandidates, isTrue);
    final legPressRec = report.swapCandidates
        .firstWhere((c) => c.exerciseId == 'ex_leg_press');
    final expectedReplacementId = legPressRec.recommendedReplacementId!;

    await store.setThemeMode(AppThemeMode.light);
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Coach AI'));
    await tester.pumpAndSettle();

    final swapCardFinder =
        find.byKey(const Key('routine-swap-card-day_fb_1-ex_leg_press'));
    await tester.scrollUntilVisible(
      swapCardFinder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('routine-evolution-card')), findsOneWidget);
    expect(swapCardFinder, findsOneWidget);
    expect(find.textContaining('d tenure'), findsWidgets);
    expect(find.textContaining('e1RM'), findsWidgets);
    expect(
      find.byKey(const Key('keep-routine-swap-day_fb_1-ex_leg_press')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('apply-routine-swap-day_fb_1-ex_leg_press')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Switch to Dark theme -> zero overflow
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(swapCardFinder, findsOneWidget);
    expect(tester.takeException(), isNull);

    // Test Keep Current -> dismisses card without mutating routine
    final keepBtn =
        find.byKey(const Key('keep-routine-swap-day_fb_1-ex_leg_press'));
    await tester.ensureVisible(keepBtn);
    await tester.pumpAndSettle();
    await tester.tap(keepBtn);
    await tester.pumpAndSettle();

    expect(swapCardFinder, findsNothing);
    expect(
      store.activeRoutine.days.first.exercises
          .any((e) => e.exerciseId == 'ex_leg_press'),
      isTrue,
    );

    // Remount fresh Coach AI tab to test Apply Swap (audited + revertible)
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Coach AI'));
    await tester.pumpAndSettle();

    final applyBtn =
        find.byKey(const Key('apply-routine-swap-day_fb_1-ex_leg_press'));
    await tester.scrollUntilVisible(
      applyBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(applyBtn);
    await tester.pumpAndSettle();

    // Routine day should now contain the recommended replacement
    final updatedIds =
        store.activeRoutine.days.first.exercises.map((e) => e.exerciseId).toList();
    expect(updatedIds, isNot(contains('ex_leg_press')));
    expect(updatedIds, contains(expectedReplacementId));

    // Swap must be audited in agentAuditLog and cleanly revertible
    final auditEntry = store.agentAuditLog.firstWhere(
      (e) => e.action == 'apply_routine_swap',
    );
    expect(auditEntry.status, AgentAuditStatus.applied);

    final revertRes = await store.agentController.executeCommand(
      'revert_audit_entry',
      {'auditId': auditEntry.id},
      actor: 'test',
    );
    expect(revertRes.ok, isTrue);
    expect(
      store.activeRoutine.days.first.exercises
          .any((e) => e.exerciseId == 'ex_leg_press'),
      isTrue,
    );
  });

  testWidgets(
      'FitNotes CSV file picker imports BOM-prefixed multi-session CSV with Replace toggle in Light & Dark at 360x800',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() => TextFilePicker.debugPickCsvOverride = null);

    const bomMultiSessionCsv =
        '\uFEFFDate,Exercise,Category,Weight,Weight Unit,Reps,Distance,Distance Unit,Time,Comment\n'
        '2026-12-18,Flat Barbell Bench Press,Chest,85,kgs,6,,,,Top set\n'
        '2026-12-18,Flat Barbell Bench Press,Chest,85,kgs,6,,,,\n'
        '2026-12-20,Barbell Back Squat,Legs,120,kgs,5,,,,Beltless\n'
        '2026-12-20,Incline Treadmill Walk,Cardio,,,,1500,m,00:15:00,Zone 2\n';

    TextFilePicker.debugPickCsvOverride = ({int maxBytes = TextFilePicker.defaultMaxBytes}) async {
      expect(maxBytes, TextFilePicker.defaultMaxBytes);
      return const PickedTextFile(
        fileName: 'FitNotes_Export_Sample.csv',
        content: bomMultiSessionCsv,
      );
    };

    final store = await createSeededStore();
    await store.setThemeMode(AppThemeMode.light);
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Coach AI'));
    await tester.pumpAndSettle();

    final openSheetBtn = find.text('Import FitNotes CSV');
    await tester.scrollUntilVisible(
      openSheetBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(openSheetBtn);
    await tester.pumpAndSettle();

    // Empty state: Choose CSV File button and secondary paste input both visible
    final pickBtn = find.byKey(const Key('pick-fitnotes-csv-file-btn'));
    expect(pickBtn, findsOneWidget);
    expect(find.byKey(const Key('fitnotes-csv-input')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Pick CSV file -> file confirmation banner appears, raw CSV wall hidden
    await tester.tap(pickBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('fitnotes-selected-file-banner')), findsOneWidget);
    expect(find.text('FitNotes_Export_Sample.csv'), findsOneWidget);
    expect(find.textContaining('4 rows'), findsOneWidget);
    expect(find.byKey(const Key('fitnotes-csv-input')), findsNothing);
    expect(tester.takeException(), isNull);

    // Switch to Dark theme while file is selected -> zero overflow
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fitnotes-selected-file-banner')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Toggle Replace existing workout history and run Import CSV
    await tester.tap(find.byKey(const Key('fitnotes-replace-existing-checkbox')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('fitnotes-run-import-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('fitnotes-import-status')), findsOneWidget);
    expect(find.textContaining('Imported 2 sessions, 4 set rows'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(store.sessions.length, 2);
    expect(
      store.sessions.any(
        (s) => s.exercises.any((e) => e.exerciseId.contains('bench')),
      ),
      isTrue,
    );
    expect(tester.takeException(), isNull);

    // Clear selected file restores empty state
    await tester.tap(find.byKey(const Key('fitnotes-clear-file-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fitnotes-selected-file-banner')), findsNothing);
    expect(find.byKey(const Key('fitnotes-csv-input')), findsOneWidget);
  });

  testWidgets(
      'FitNotes CSV file picker handles cancellation and oversized file errors gracefully',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() => TextFilePicker.debugPickCsvOverride = null);

    final store = await createSeededStore();
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Coach AI'));
    await tester.pumpAndSettle();

    final openSheetBtn = find.text('Import FitNotes CSV');
    await tester.scrollUntilVisible(
      openSheetBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(openSheetBtn);
    await tester.pumpAndSettle();

    // 1. Cancellation returns null -> no error, no banner, no crash
    TextFilePicker.debugPickCsvOverride = ({int maxBytes = TextFilePicker.defaultMaxBytes}) async => null;
    await tester.tap(find.byKey(const Key('pick-fitnotes-csv-file-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('fitnotes-selected-file-banner')), findsNothing);
    expect(find.byKey(const Key('fitnotes-import-status')), findsNothing);
    expect(tester.takeException(), isNull);

    // 2. Oversized file error -> displays graceful error message, no crash
    TextFilePicker.debugPickCsvOverride = ({int maxBytes = TextFilePicker.defaultMaxBytes}) async {
      throw const TextFilePickerException(
        'FILE_TOO_LARGE',
        'Selected file exceeds the 5 MB limit.',
      );
    };
    await tester.tap(find.byKey(const Key('pick-fitnotes-csv-file-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('fitnotes-selected-file-banner')), findsNothing);
    expect(find.byKey(const Key('fitnotes-import-status')), findsOneWidget);
    expect(find.text('Selected file exceeds the 5 MB limit.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'JSON backup file picker selects and restores backup cleanly at 360x800',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() => TextFilePicker.debugPickJsonOverride = null);

    final store = await createSeededStore();
    final backupJson = store.exportStateJson();

    TextFilePicker.debugPickJsonOverride =
        ({int maxBytes = TextFilePicker.defaultMaxBytes}) async {
      expect(maxBytes, TextFilePicker.defaultMaxBytes);
      return PickedTextFile(
        fileName: 'ironiq_backup_2026.json',
        content: '\uFEFF$backupJson',
      );
    };

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Coach AI'));
    await tester.pumpAndSettle();

    final openJsonBtn = find.byKey(const Key('import-json-btn'));
    await tester.scrollUntilVisible(
      openJsonBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(openJsonBtn);
    await tester.pumpAndSettle();

    final pickJsonBtn = find.byKey(const Key('pick-json-file-btn'));
    expect(pickJsonBtn, findsOneWidget);
    await tester.tap(pickJsonBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('json-selected-file-banner')), findsOneWidget);
    expect(find.text('ironiq_backup_2026.json'), findsOneWidget);
    expect(find.byKey(const Key('json-backup-input')), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('json-restore-backup-btn')));
    await tester.pumpAndSettle();

    expect(find.text('IDGAF backup restored successfully.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Large (>32 KB, 1,100+ row) FitNotes CSV imports smoothly without TextField, updates banner Ready -> Imported, and guards double-tap',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() => TextFilePicker.debugPickCsvOverride = null);

    // Build a realistic 1,120-row (~65 KB) FitNotes CSV spanning 40 workout days
    final buf = StringBuffer(
      'Date,Exercise,Category,Weight,Weight Unit,Reps,Distance,Distance Unit,Time,Comment\n',
    );
    final startDate = DateTime(2026, 1, 1);
    for (var day = 0; day < 40; day++) {
      final d = startDate.add(Duration(days: day * 3));
      final dateStr =
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      for (var setIdx = 0; setIdx < 28; setIdx++) {
        buf.writeln(
          '$dateStr,Flat Barbell Bench Press,Chest,${80 + (day % 5) * 2.5},kgs,8,,,,Working set #${setIdx + 1}',
        );
      }
    }
    final largeCsv = buf.toString();
    expect(TextFilePicker.utf8ByteLength(largeCsv), greaterThan(32 * 1024));

    TextFilePicker.debugPickCsvOverride =
        ({int maxBytes = TextFilePicker.defaultMaxBytes}) async {
      return PickedTextFile(
        fileName: 'FitNotes_Large_1120_Rows.csv',
        content: largeCsv,
      );
    };

    final store = await createSeededStore();
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Coach AI'));
    await tester.pumpAndSettle();

    final openSheetBtn = find.text('Import FitNotes CSV');
    await tester.scrollUntilVisible(
      openSheetBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(openSheetBtn);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pick-fitnotes-csv-file-btn')));
    await tester.pumpAndSettle();

    // Verify large file bypasses TextField and shows Ready to import
    expect(find.byKey(const Key('fitnotes-selected-file-banner')), findsOneWidget);
    expect(find.byKey(const Key('fitnotes-csv-input')), findsNothing);
    expect(find.textContaining('1120 rows'), findsOneWidget);
    expect(find.textContaining('Ready to import'), findsOneWidget);

    await tester.tap(find.byKey(const Key('fitnotes-replace-existing-checkbox')));
    await tester.pumpAndSettle();

    // Rapid double-tap on Import CSV should only run a single import
    final importBtn = find.byKey(const Key('fitnotes-run-import-btn'));
    await tester.tap(importBtn);
    await tester.tap(importBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('fitnotes-import-status')), findsOneWidget);
    expect(find.textContaining('Imported 40 sessions, 1120 set rows'), findsOneWidget);
    expect(find.textContaining('· Imported'), findsOneWidget);
    expect(find.textContaining('Ready to import'), findsNothing);
    expect(find.text('Done'), findsOneWidget);
    expect(store.sessions.length, 40);
    expect(tester.takeException(), isNull);

    // Tapping Done dismisses the sheet cleanly
    await tester.tap(importBtn);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('fitnotes-selected-file-banner')), findsNothing);
  });

  testWidgets(
      'Preferences & Data renders AI Recommendations switch, AI Progression Pace, and 2x2 data buttons without overflow at 360x800',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    expect(store.aiRecommendationsEnabled, isTrue);

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Coach AI'));
    await tester.pumpAndSettle();

    final aiSwitch = find.byKey(const Key('global-ai-recommendations-switch'));
    await tester.scrollUntilVisible(
      aiSwitch,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(aiSwitch, findsOneWidget);
    expect(find.text('AI Recommendations'), findsOneWidget);
    expect(find.text('AI Progression Pace'), findsOneWidget);
    expect(find.text('ML Progression Pace'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.tap(aiSwitch);
    await tester.pumpAndSettle();
    expect(store.aiRecommendationsEnabled, isFalse);

    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(aiSwitch, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Coach Inbox shows Inbox Zero with no infinite deload loop, and supports Approve, Reject, Ignore (persisted), and Mark all read in Light & Dark at 360x800',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final storage = InMemoryStorage();
    final store = GymStore(storage: storage, seedInitialData: true);
    await store.init(now: DateTime.utc(2026, 6, 15));

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // Dashboard Coach AI tile shows All Caught Up (no fake Deload Ready)
    expect(find.text('All Caught Up'), findsOneWidget);
    expect(find.text('Deload Ready'), findsNothing);

    await tester.tap(find.text('Coach AI').first);
    await tester.pumpAndSettle();

    // Inbox Zero initially — no hardcoded Deload Proposal
    expect(find.byKey(const Key('coach-inbox-section')), findsOneWidget);
    expect(find.byKey(const Key('coach-inbox-empty')), findsOneWidget);
    expect(find.text('Deload Proposal'), findsNothing);
    expect(find.text('Apply Deload & Start'), findsNothing);
    expect(tester.takeException(), isNull);

    // Send 3 proposals into Inbox
    final p1 = await store.agentController.executeCommand(
      'propose_adjustment',
      {
        'exerciseId': 'ex_barbell_bench_press',
        'weightKg': 75.0,
        'reps': 8,
        'reason': 'Deload bench press 10%',
      },
      actor: 'mobile-coach',
    );
    final p2 = await store.agentController.executeCommand(
      'propose_adjustment',
      {
        'exerciseId': 'ex_barbell_back_squat',
        'weightKg': 95.0,
        'reps': 5,
        'reason': 'Manage squat fatigue',
      },
      actor: 'mobile-coach',
    );
    final p3 = await store.agentController.executeCommand(
      'propose_adjustment',
      {
        'exerciseId': 'ex_barbell_row',
        'weightKg': 60.0,
        'reps': 10,
        'reason': 'Steady back volume',
      },
      actor: 'mobile-coach',
    );
    expect(p1.ok && p2.ok && p3.ok, isTrue);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('coach-inbox-empty')), findsNothing);
    expect(find.text('3 unread'), findsOneWidget);
    expect(find.byKey(const Key('inbox-mark-all-read-btn')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Check Dark Mode rendering with active Inbox items at 360x800
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(find.byKey(Key('coach-inbox-item-${p1.auditId}')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await store.setThemeMode(AppThemeMode.light);
    await tester.pumpAndSettle();

    // 1) Approve p1
    final approveP1 = find.byKey(Key('inbox-approve-${p1.auditId}'));
    await tester.ensureVisible(approveP1);
    await tester.pumpAndSettle();
    await tester.tap(approveP1);
    await tester.pumpAndSettle();
    expect(find.byKey(Key('coach-inbox-item-${p1.auditId}')), findsNothing);
    expect(store.agentOverrides.containsKey('ex_barbell_bench_press'), isTrue);
    expect(find.text('2 unread'), findsOneWidget);

    // 2) Reject p2
    final rejectP2 = find.byKey(Key('inbox-reject-${p2.auditId}'));
    await tester.ensureVisible(rejectP2);
    await tester.pumpAndSettle();
    await tester.tap(rejectP2);
    await tester.pumpAndSettle();
    expect(find.byKey(Key('coach-inbox-item-${p2.auditId}')), findsNothing);
    expect(find.text('1 unread'), findsOneWidget);

    // 3) Ignore (mark as read) p3
    final ignoreP3 = find.byKey(Key('inbox-ignore-${p3.auditId}'));
    await tester.ensureVisible(ignoreP3);
    await tester.pumpAndSettle();
    await tester.tap(ignoreP3);
    await tester.pumpAndSettle();
    expect(find.byKey(Key('coach-inbox-item-${p3.auditId}')), findsNothing);
    expect(find.byKey(const Key('coach-inbox-empty')), findsOneWidget);
    expect(find.text('Ignored'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Verify Ignored status persists across store reload and never returns to Inbox
    final reloaded = GymStore(storage: storage, seedInitialData: true);
    await reloaded.init(now: DateTime.utc(2026, 6, 15));
    expect(
      reloaded.agentAuditLog
          .where((e) => e.status == AgentAuditStatus.proposed),
      isEmpty,
    );
    expect(
      reloaded.agentAuditLog.firstWhere((e) => e.id == p3.auditId).status,
      AgentAuditStatus.ignored,
    );

    // 4) Mark all read clears multiple pending proposals at once
    await store.agentController.executeCommand(
      'propose_adjustment',
      {
        'exerciseId': 'ex_barbell_row',
        'weightKg': 62.5,
        'reps': 10,
        'reason': 'Batch unread #1',
      },
    );
    await store.agentController.executeCommand(
      'propose_adjustment',
      {
        'exerciseId': 'ex_barbell_back_squat',
        'weightKg': 92.5,
        'reps': 5,
        'reason': 'Batch unread #2',
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('2 unread'), findsOneWidget);

    final markAllBtn = find.byKey(const Key('inbox-mark-all-read-btn'));
    await tester.ensureVisible(markAllBtn);
    await tester.pumpAndSettle();
    await tester.tap(markAllBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('coach-inbox-empty')), findsOneWidget);
    expect(
      store.agentAuditLog.where((e) => e.status == AgentAuditStatus.proposed),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Mutating bulk deep link queues Bulk Update Proposal in Coach Inbox with bullet preview, applies on Approve, and reverts in 1 tap at 360x800',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    final initialRoutineId = store.activeRoutineId;
    final initialTheme = store.themeMode;

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Coach AI').first);
    await tester.pumpAndSettle();

    // Queue a 3-op mutating batch via deep link
    final batchRes = await store.agentController.executeCommand(
      'batch',
      {
        'ops': [
          {
            'command': 'switch_routine',
            'args': {'routineId': 'routine_full_body'},
          },
          {
            'command': 'update_routine_exercise',
            'args': {
              'routineId': 'routine_full_body',
              'dayId': 'day_fb_1',
              'exerciseId': 'ex_leg_press',
              'targetSets': 4,
              'targetReps': 10,
              'restSeconds': 120,
            },
          },
          {
            'command': 'update_settings',
            'args': {'themeMode': 'dark'},
          },
        ],
      },
      actor: 'bulk-agent',
    );
    expect(batchRes.ok, isTrue);
    expect(batchRes.data?['queuedForApproval'], isTrue);
    // Nothing applied yet before user confirmation
    expect(store.activeRoutineId, initialRoutineId);
    expect(store.themeMode, initialTheme);

    await tester.pumpAndSettle();

    // Renders Bulk Update Proposal (3 actions) + bullet preview
    expect(find.text('Bulk Update Proposal (3 actions)'), findsOneWidget);
    expect(
      find.byKey(Key('inbox-batch-preview-${batchRes.auditId}')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Tap Approve -> applies all 3 mutations & clears Inbox
    final approveBtn = find.byKey(Key('inbox-approve-${batchRes.auditId}'));
    await tester.ensureVisible(approveBtn);
    await tester.pumpAndSettle();
    await tester.tap(approveBtn);
    await tester.pumpAndSettle();

    expect(store.activeRoutineId, 'routine_full_body');
    expect(store.themeMode, AppThemeMode.dark);
    expect(find.byKey(const Key('coach-inbox-empty')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tap Revert Change on the batch Audit Log entry -> restores pre-batch state
    final revertBtn = find.byKey(Key('revert-audit-${batchRes.auditId}'));
    await tester.scrollUntilVisible(
      revertBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(revertBtn);
    await tester.pumpAndSettle();

    expect(store.activeRoutineId, initialRoutineId);
    expect(store.themeMode, initialTheme);
    expect(tester.takeException(), isNull);
  });
}

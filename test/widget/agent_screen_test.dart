import 'package:flutter/services.dart';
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

    await tester.tap(find.byKey(const Key('top-nav-settings-btn')));
    await tester.pumpAndSettle();

    final openSheetBtn = find.byKey(const Key('import-fitnotes-btn'));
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

    await tester.tap(find.byKey(const Key('top-nav-settings-btn')));
    await tester.pumpAndSettle();

    final openSheetBtn = find.byKey(const Key('import-fitnotes-btn'));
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

    await tester.tap(find.byKey(const Key('top-nav-settings-btn')));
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

    await tester.tap(find.byKey(const Key('top-nav-settings-btn')));
    await tester.pumpAndSettle();

    final openSheetBtn = find.byKey(const Key('import-fitnotes-btn'));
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
      'Settings renders AI Recommendations switch, AI Progression Pace, and Data & Imports buttons without overflow at 360x800',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    expect(store.aiRecommendationsEnabled, isTrue);

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('top-nav-settings-btn')));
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

    // Dashboard Coach AI tile reflects live subgroup proposals (no fake Deload Ready)
    expect(find.text('Deload Ready'), findsNothing);
    expect(store.activeSubgroupSuggestions(), isNotEmpty);

    await tester.tap(find.text('Coach AI').first);
    await tester.pumpAndSettle();

    // Live subgroup proposals appear directly at top of Inbox; 1-tap Mark all read reaches Inbox Zero
    expect(find.byKey(const Key('coach-inbox-section')), findsOneWidget);
    expect(find.text('Deload Proposal'), findsNothing);
    expect(find.text('Apply Deload & Start'), findsNothing);
    await store.ignoreAllPendingProposals();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('coach-inbox-empty')), findsOneWidget);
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
      'Mutating bulk batch queues Bulk Update Proposal in Coach Inbox with bullet preview, applies on Approve, and reverts in 1 tap at 360x800',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await createSeededStore();
    final initialRoutineId = store.activeRoutineId;
    final initialTheme = store.themeMode;

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Coach AI').first);
    await tester.pumpAndSettle();

    // Queue a 3-op mutating batch via AgentController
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
    expect(
      find.byKey(Key('coach-inbox-item-${batchRes.auditId}')),
      findsNothing,
    );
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

  testWidgets(
      'Persistent top navbar, baseline-aligned center-bulge Workout navbar, 3-surface separation, and tab wiring work in Light & Dark at 360x800 and 390x844',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final size in [const Size(360, 800), const Size(390, 844)]) {
      // Unmount previous shell so _IronIQShellState initializes fresh per viewport.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      final store = await createSeededStore();
      await store.setThemeMode(AppThemeMode.light);
      await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
      await tester.pumpAndSettle();

      // Default launch tab is center Workout (index 2)
      expect(find.byKey(const Key('dashboard-hero-card')), findsOneWidget);
      expect(find.byKey(const Key('ironiq-top-nav')), findsOneWidget);
      expect(find.byKey(const Key('top-nav-app-icon')), findsOneWidget);
      expect(find.byKey(const Key('top-nav-brand-title')), findsOneWidget);
      expect(find.byKey(const Key('top-nav-settings-btn')), findsOneWidget);
      expect(find.text('IDGAF'), findsOneWidget);

      // Verify exact center-bulge horizontal ordering: Routines < Library < Workout < Metrics < Coach
      final routinesX =
          tester.getCenter(find.byKey(const Key('nav-tab-routines'))).dx;
      final libraryX =
          tester.getCenter(find.byKey(const Key('nav-tab-library'))).dx;
      final workoutX =
          tester.getCenter(find.byKey(const Key('nav-tab-workout'))).dx;
      final metricsX =
          tester.getCenter(find.byKey(const Key('nav-tab-metrics'))).dx;
      final coachX =
          tester.getCenter(find.byKey(const Key('nav-tab-coach'))).dx;
      expect(routinesX, lessThan(libraryX));
      expect(libraryX, lessThan(workoutX));
      expect(workoutX, lessThan(metricsX));
      expect(metricsX, lessThan(coachX));

      // Verify all 5 bottom tab labels align on the exact same bottom Y coordinate (<= 0.5dp)
      final navBar = find.byKey(const Key('ironiq-bottom-nav'));
      final workoutLabelBottom = tester
          .getBottomLeft(
            find.descendant(of: navBar, matching: find.text('Workout')),
          )
          .dy;
      for (final label in ['Routines', 'Library', 'Metrics', 'Coach']) {
        final labelBottom = tester
            .getBottomLeft(
              find.descendant(of: navBar, matching: find.text(label)),
            )
            .dy;
        expect(
          (labelBottom - workoutLabelBottom).abs(),
          lessThanOrEqualTo(0.5),
          reason: '$label label bottom ($labelBottom) should align with Workout ($workoutLabelBottom)',
        );
      }

      // Sweep all 5 tabs in BOTH Light and Dark modes
      for (final mode in [AppThemeMode.light, AppThemeMode.dark]) {
        await store.setThemeMode(mode);
        await tester.pumpAndSettle();

        for (final tabKey in [
          const Key('nav-tab-routines'),
          const Key('nav-tab-library'),
          const Key('nav-tab-metrics'),
          const Key('nav-tab-coach'),
          const Key('nav-tab-workout'),
        ]) {
          await tester.tap(find.byKey(tabKey));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('ironiq-top-nav')), findsOneWidget);
          expect(find.byKey(const Key('top-nav-brand-title')), findsOneWidget);
          expect(find.byKey(const Key('top-nav-settings-btn')), findsOneWidget);

          // Full 3-surface separation check on Coach tab
          if (tabKey == const Key('nav-tab-coach')) {
            expect(find.byKey(const Key('open-agent-bridge-btn')), findsOneWidget);
            expect(find.byKey(const Key('import-fitnotes-btn')), findsNothing);
            expect(find.byKey(const Key('export-fitnotes-btn')), findsNothing);
            expect(find.byKey(const Key('import-json-btn')), findsNothing);
            expect(find.byKey(const Key('clear-workout-history-btn')), findsNothing);
            expect(find.byKey(const Key('appearance-mode-selector')), findsNothing);
            expect(find.byKey(const Key('agent-paste-input')), findsNothing);
          }
          expect(tester.takeException(), isNull);
        }

        // Verify Workout dashboard returned when tapping center bulge
        expect(find.byKey(const Key('dashboard-hero-card')), findsOneWidget);
      }

      // Navigation index wiring: Goal Progress on Workout dashboard -> Metrics (tab 3)
      final goalProgressTile = find.text('Goal Progress');
      await tester.ensureVisible(goalProgressTile);
      await tester.pumpAndSettle();
      await tester.tap(goalProgressTile);
      await tester.pumpAndSettle();
      expect(find.text('Adaptive Physique Goal'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Navigation index wiring: Routines -> Start Routine -> center Workout (tab 2)
      await tester.tap(find.byKey(const Key('nav-tab-routines')));
      await tester.pumpAndSettle();
      final startRoutineBtn = find.byKey(const Key('start-active-routine-btn'));
      await tester.ensureVisible(startRoutineBtn);
      await tester.pumpAndSettle();
      await tester.tap(startRoutineBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('active-workout-telemetry')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
      'Agent Bridge: Copy App State, Paste + read query (get_all_history), Copy Output, and Clear in Light & Dark at 360x800',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    String? clipboardText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map<dynamic, dynamic>;
        clipboardText = args['text'] as String?;
        return null;
      }
      if (call.method == 'Clipboard.getData') {
        return <String, dynamic>{'text': clipboardText};
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final store = await createSeededStore();
    await store.setThemeMode(AppThemeMode.light);
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // Open Agent Bridge from Settings -> External Agent Bridge card
    await tester.tap(find.byKey(const Key('top-nav-settings-btn')));
    await tester.pumpAndSettle();
    final bridgeCard = find.byKey(const Key('settings-agent-bridge-card'));
    await tester.scrollUntilVisible(
      bridgeCard,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(bridgeCard);
    await tester.pumpAndSettle();

    // 1. Copy App State -> populates clipboard with snapshot prompt & shows SnackBar
    await tester.tap(find.byKey(const Key('agent-copy-state-btn')));
    await tester.pumpAndSettle();
    expect(clipboardText, isNotNull);
    expect(clipboardText, contains('idgaf-agent-v2'));
    expect(clipboardText, contains('activeRoutine'));
    expect(find.textContaining('App state snapshot copied'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 2. Paste read query from clipboard & Run
    // Allow SnackBar to dismiss and ensure Paste/Run row is unobstructed at 360x800.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    final bridgeScrollable = find
        .descendant(
          of: find.byKey(const Key('agent-bridge-scroll')),
          matching: find.byType(Scrollable),
        )
        .first;
    final pasteBtn = find.byKey(const Key('agent-paste-btn'));
    await tester.scrollUntilVisible(
      pasteBtn,
      200,
      scrollable: bridgeScrollable,
    );
    await tester.pumpAndSettle();

    clipboardText = '{"command": "get_all_history", "args": {"limit": 5}}';
    await tester.tap(pasteBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('agent-run-btn')));
    await tester.pumpAndSettle();

    final outputBox = find.byKey(const Key('agent-output-box'));
    await tester.scrollUntilVisible(
      outputBox,
      200,
      scrollable: bridgeScrollable,
    );
    await tester.pumpAndSettle();
    expect(outputBox, findsOneWidget);
    expect(find.byKey(const Key('agent-paste-error')), findsNothing);
    expect(find.byKey(const Key('agent-queued-banner')), findsNothing);
    expect(tester.takeException(), isNull);

    // 3. Copy Output -> copies JSON query output to clipboard
    await tester.tap(find.byKey(const Key('agent-copy-output-btn')));
    await tester.pumpAndSettle();
    expect(clipboardText, contains('get_all_history'));
    expect(find.text('Agent output copied to clipboard.'), findsOneWidget);

    // 4. Verify Dark Mode rendering with output box -> zero overflow
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(outputBox, findsOneWidget);
    expect(tester.takeException(), isNull);

    // 5. Clear button resets input & output cleanly
    final clearBtn = find.byKey(const Key('agent-clear-input-btn'));
    await tester.scrollUntilVisible(
      clearBtn,
      -200,
      scrollable: bridgeScrollable,
    );
    await tester.pumpAndSettle();
    await tester.tap(clearBtn);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('agent-output-box')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Agent Bridge: Mutating batch queues in Coach Inbox with zero silent mutation, applies on Approve, and reverts in 1 tap',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.switchRoutine('routine_full_body');
    final initialMetricCount = store.bodyMetrics.length;
    final initialLegPressSets = store.activeRoutine.days.first.exercises
        .firstWhere((e) => e.exerciseId == 'ex_leg_press')
        .targetSets;

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // Go to Coach tab and tap Agent Bridge shortcut
    await tester.tap(find.byKey(const Key('nav-tab-coach')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-agent-bridge-btn')));
    await tester.pumpAndSettle();

    const mutatingBatch = '''
{
  "ops": [
    {
      "command": "log_body_measurement",
      "args": {
        "weightKg": 76.4,
        "bodyFatPercent": 15.2,
        "skeletalMuscleMassKg": 35.8,
        "sourceDevice": "Gemini Bridge Test"
      }
    },
    {
      "command": "update_routine_exercise",
      "args": {
        "routineId": "routine_full_body",
        "dayId": "day_fb_1",
        "exerciseId": "ex_leg_press",
        "targetSets": 4,
        "targetReps": 10,
        "restSeconds": 120
      }
    }
  ]
}
''';

    await tester.enterText(
      find.byKey(const Key('agent-paste-input')),
      mutatingBatch,
    );
    await tester.tap(find.byKey(const Key('agent-run-btn')));
    await tester.pumpAndSettle();

    // ZERO silent mutation before user approves!
    expect(store.bodyMetrics.length, initialMetricCount);
    expect(
      store.activeRoutine.days.first.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press')
          .targetSets,
      initialLegPressSets,
    );

    final queuedBanner = find.byKey(const Key('agent-queued-banner'));
    await tester.scrollUntilVisible(
      queuedBanner,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(queuedBanner, findsOneWidget);
    expect(
      find.textContaining('Queued 2 actions in Coach Inbox'),
      findsOneWidget,
    );

    // Tap Review in Coach Inbox -> navigates straight to Coach Inbox
    final reviewBtn = find.byKey(const Key('agent-review-inbox-btn'));
    await tester.ensureVisible(reviewBtn);
    await tester.pumpAndSettle();
    await tester.tap(reviewBtn);
    await tester.pumpAndSettle();

    final pending = store.agentAuditLog
        .firstWhere((e) => e.status == AgentAuditStatus.proposed);
    expect(find.byKey(Key('coach-inbox-item-${pending.id}')), findsOneWidget);
    expect(find.textContaining('Agent Bridge'), findsWidgets);

    // Approve -> applies BOTH body metric and routine edit
    final approveBtn = find.byKey(Key('inbox-approve-${pending.id}'));
    await tester.ensureVisible(approveBtn);
    await tester.pumpAndSettle();
    await tester.tap(approveBtn);
    await tester.pumpAndSettle();

    expect(store.bodyMetrics.length, initialMetricCount + 1);
    expect(
      store.activeRoutine.days.first.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press')
          .targetSets,
      4,
    );

    // Revert Change -> undoes BOTH cleanly
    final revertBtn = find.byKey(Key('revert-audit-${pending.id}'));
    await tester.scrollUntilVisible(
      revertBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(revertBtn);
    await tester.pumpAndSettle();

    expect(store.bodyMetrics.length, initialMetricCount);
    expect(
      store.activeRoutine.days.first.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press')
          .targetSets,
      initialLegPressSets,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Agent Bridge: Mixed read+write markdown-fenced reply shows BOTH output box and queued banner, and invalid JSON shows error banner',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    final initialMetricCount = store.bodyMetrics.length;

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('nav-tab-coach')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-agent-bridge-btn')));
    await tester.pumpAndSettle();

    // 1. Mixed read + write inside a markdown-fenced AI reply
    const mixedReply = '''
Here is your state check and updated body weight log:
```json
{
  "ops": [
    {"command": "get_state", "args": {}},
    {
      "command": "log_body_measurement",
      "args": {"weightKg": 75.5, "bodyFatPercent": 15.0}
    }
  ]
}
```
''';
    await tester.enterText(
      find.byKey(const Key('agent-paste-input')),
      mixedReply,
    );
    await tester.tap(find.byKey(const Key('agent-run-btn')));
    await tester.pumpAndSettle();

    expect(store.bodyMetrics.length, initialMetricCount);
    expect(find.byKey(const Key('agent-paste-error')), findsNothing);
    expect(find.byKey(const Key('agent-queued-banner')), findsOneWidget);

    final outputBox = find.byKey(const Key('agent-output-box'));
    await tester.scrollUntilVisible(
      outputBox,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(outputBox, findsOneWidget);
    expect(tester.takeException(), isNull);

    // 2. Invalid JSON shows agent-paste-error cleanly in Light & Dark
    final inputField = find.byKey(const Key('agent-paste-input'));
    await tester.scrollUntilVisible(
      inputField,
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.enterText(inputField, '{not valid json');
    await tester.tap(find.byKey(const Key('agent-run-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('agent-paste-error')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('agent-paste-error')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Settings -> Agent Bridge -> Review in Coach Inbox pops 2 routes to Coach tab and toggles unread dot in Light & Dark at 390x844',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await createSeededStore();
    await store.setThemeMode(AppThemeMode.light);
    await store.ignoreAllPendingProposals();
    final initialMetricCount = store.bodyMetrics.length;

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // Starts on default Workout tab (index 2) with no unread Coach dot
    expect(find.byKey(const Key('dashboard-hero-card')), findsOneWidget);
    expect(find.byKey(const Key('nav-coach-unread-dot')), findsNothing);

    // 1. Open Settings (route depth 1) and verify Light & Dark at 390x844
    await tester.tap(find.byKey(const Key('top-nav-settings-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-list-view')), findsOneWidget);
    expect(find.byKey(const Key('settings-preferences-card')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('appearance-mode-selector'))).height,
      greaterThanOrEqualTo(44.0),
    );
    expect(tester.takeException(), isNull);

    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-list-view')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await store.setThemeMode(AppThemeMode.light);
    await tester.pumpAndSettle();

    // 2. Open Agent Bridge from Settings (route depth 2) and verify Light & Dark at 390x844
    final bridgeCard = find.byKey(const Key('settings-agent-bridge-card'));
    await tester.scrollUntilVisible(
      bridgeCard,
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('settings-list-view')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(bridgeCard);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('agent-bridge-scroll')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('agent-bridge-scroll')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 3. Queue a mutating payload in Agent Bridge (zero silent mutation)
    const mutatingPayload = '''
{
  "ops": [
    {
      "command": "log_body_measurement",
      "args": {"weightKg": 74.8, "bodyFatPercent": 14.5}
    }
  ]
}
''';
    await tester.enterText(
      find.byKey(const Key('agent-paste-input')),
      mutatingPayload,
    );
    await tester.tap(find.byKey(const Key('agent-run-btn')));
    await tester.pumpAndSettle();

    expect(store.bodyMetrics.length, initialMetricCount);
    expect(find.byKey(const Key('agent-queued-banner')), findsOneWidget);
    final pendingProposal = store.agentAuditLog
        .firstWhere((e) => e.status == AgentAuditStatus.proposed);

    // 4. Tap Review in Coach Inbox -> pops BOTH AgentBridgeScreen and SettingsScreen to Coach tab (index 4)
    final reviewBtn = find.byKey(const Key('agent-review-inbox-btn'));
    await tester.scrollUntilVisible(
      reviewBtn,
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('agent-bridge-scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(reviewBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('agent-bridge-scroll')), findsNothing);
    expect(find.byKey(const Key('settings-list-view')), findsNothing);
    expect(find.byKey(const Key('coach-inbox-section')), findsOneWidget);
    expect(
      find.byKey(Key('coach-inbox-item-${pendingProposal.id}')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('nav-coach-unread-dot')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 5. Approve proposal -> applies mutation and clears Coach unread badge dot
    final approveBtn = find.byKey(Key('inbox-approve-${pendingProposal.id}'));
    await tester.ensureVisible(approveBtn);
    await tester.pumpAndSettle();
    await tester.tap(approveBtn);
    await tester.pumpAndSettle();

    expect(store.bodyMetrics.length, initialMetricCount + 1);
    expect(find.byKey(const Key('nav-coach-unread-dot')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Coach AI tab renders Phase, Deload & Nutrition card and Weekly Fractional Volume card with live Cut/Maintain/Bulk switching in Light & Dark at 360x800 & 390x844',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.setTrainingPhase('Cut Phase');
    await store.setThemeMode(AppThemeMode.light);

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Coach AI'));
    await tester.pumpAndSettle();

    // 1. Phase, Deload & Nutrition Card
    final phaseCard = find.byKey(const Key('coach-phase-science-card'));
    await tester.scrollUntilVisible(
      phaseCard,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(phaseCard, findsOneWidget);
    expect(find.byKey(const Key('coach-deload-status')), findsOneWidget);
    expect(find.byKey(const Key('coach-nutrition-targets')), findsOneWidget);
    expect(find.byKey(const Key('coach-protein-target')), findsOneWidget);
    expect(find.byKey(const Key('coach-fat-floor')), findsOneWidget);
    expect(find.byKey(const Key('coach-ergogenics-row')), findsOneWidget);
    expect(find.textContaining('Creatine'), findsOneWidget);
    expect(find.textContaining('Caffeine'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('coach-protein-target')),
        matching: find.textContaining('g/kg FFM'),
      ),
      findsOneWidget,
    );

    final cutKcalText =
        tester.widget<Text>(find.byKey(const Key('coach-calories-target'))).data!;
    final cutKcal = int.parse(cutKcalText.split(' ').first);

    // Switch to Maintain -> calories increase and delta becomes 0 kcal/d
    final maintainBtn = find.byKey(const Key('coach-phase-maintain'));
    await tester.ensureVisible(maintainBtn);
    await tester.pumpAndSettle();
    await tester.tap(maintainBtn);
    await tester.pumpAndSettle();
    expect(store.trainingPhase, 'Maintenance');
    expect(
      find.descendant(
        of: find.byKey(const Key('coach-energy-delta')),
        matching: find.text('0 kcal/d'),
      ),
      findsOneWidget,
    );

    // Switch to Lean Bulk -> calories increase above Cut, show positive surplus, and use g/kg BW
    final bulkBtn = find.byKey(const Key('coach-phase-bulk'));
    await tester.ensureVisible(bulkBtn);
    await tester.pumpAndSettle();
    await tester.tap(bulkBtn);
    await tester.pumpAndSettle();
    expect(store.trainingPhase, 'Lean Bulk');

    final bulkKcalText =
        tester.widget<Text>(find.byKey(const Key('coach-calories-target'))).data!;
    final bulkKcal = int.parse(bulkKcalText.split(' ').first);
    expect(bulkKcal, greaterThan(cutKcal));
    expect(
      find.descendant(
        of: find.byKey(const Key('coach-energy-delta')),
        matching: find.textContaining('+'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('coach-protein-target')),
        matching: find.textContaining('g/kg BW'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // 2. Weekly Fractional Volume Card
    final volumeCard = find.byKey(const Key('coach-fractional-volume-card'));
    await tester.scrollUntilVisible(
      volumeCard,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(volumeCard, findsOneWidget);
    expect(find.textContaining('1.0× direct'), findsOneWidget);
    expect(find.textContaining('×½'), findsWidgets);
    expect(find.byKey(const Key('fractional-vol-row-chest')), findsOneWidget);
    expect(find.byKey(const Key('fractional-vol-row-back')), findsOneWidget);
    expect(find.byKey(const Key('fractional-vol-row-legs')), findsOneWidget);

    // Toggle Planned -> Last 7d mode
    final actualToggle = find.byKey(const Key('volume-mode-actual'));
    await tester.ensureVisible(actualToggle);
    await tester.pumpAndSettle();
    await tester.tap(actualToggle);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Verify Dark theme at 360x800 and 390x844 with zero overflow
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(volumeCard, findsOneWidget);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(volumeCard, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Coach AI Weekly Fractional Volume expands anatomical subgroups, queues subgroup optimization to Inbox, and runs RPG Subgroup Bias sheet in Light & Dark at 360x800',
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

    final volumeCard = find.byKey(const Key('coach-fractional-volume-card'));
    await tester.scrollUntilVisible(
      volumeCard,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    // 1. Tap Shoulders & Legs macro rows to expand anatomical subgroups
    final shouldersRow = find.byKey(const Key('fractional-macro-row-shoulders'));
    await tester.ensureVisible(shouldersRow);
    await tester.pumpAndSettle();
    await tester.tap(shouldersRow);
    await tester.pumpAndSettle();

    final shouldersSub = find.byKey(const Key('fractional-subgroups-shoulders'));
    expect(shouldersSub, findsOneWidget);
    expect(
      find.descendant(of: shouldersSub, matching: find.text('Front Delts')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: shouldersSub, matching: find.text('Side Delts')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: shouldersSub, matching: find.text('Rear Delts')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    final legsRow = find.byKey(const Key('fractional-macro-row-legs'));
    await tester.ensureVisible(legsRow);
    await tester.pumpAndSettle();
    await tester.tap(legsRow);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('fractional-subgroups-legs')), findsOneWidget);
    expect(find.text('Quads'), findsOneWidget);
    expect(find.text('Hamstrings'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Switch Planned -> Last 7d while expanded (zero overflow)
    final actualBtn = find.byKey(const Key('volume-mode-actual'));
    await tester.ensureVisible(actualBtn);
    await tester.pumpAndSettle();
    await tester.tap(actualBtn);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('fractional-subgroups-shoulders')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Switch back to Planned and collapse Shoulders
    await tester.tap(find.byKey(const Key('volume-mode-planned')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(shouldersRow);
    await tester.pumpAndSettle();
    await tester.tap(shouldersRow);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('fractional-subgroups-shoulders')),
      findsNothing,
    );

    // 2. Verify redundant Subgroup Focus Opportunities / Queue in Inbox sub-panel is REMOVED
    expect(
      find.byKey(const Key('subgroup-optimization-callout')),
      findsNothing,
    );
    expect(find.text('Queue in Inbox'), findsNothing);

    // 3. Open RPG Subgroup Priority Bias sheet, tap + on Upper Chest, verify sibling rebalances live, Save, then Reset
    final biasBtn = find.byKey(const Key('coach-subgroup-bias-btn'));
    await tester.ensureVisible(biasBtn);
    await tester.pumpAndSettle();
    await tester.tap(biasBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('subgroup-bias-sheet')), findsOneWidget);
    expect(find.byKey(const Key('bias-mode-toggle')), findsOneWidget);
    expect(find.text('Auto Balance'), findsOneWidget);
    expect(find.text('Manual'), findsOneWidget);
    expect(find.textContaining('RPG'), findsNothing);

    await tester.tap(find.byKey(const Key('bias-inc-upperChest')));
    await tester.pumpAndSettle();

    // RPG Rebalance: upperChest -> 1.10x, sibling midLowerChest -> 0.90x
    expect(
      find.descendant(
        of: find.byKey(const Key('bias-value-upperChest')),
        matching: find.text('1.10×'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('bias-value-midLowerChest')),
        matching: find.text('0.90×'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Save biases and verify persisted + active Bias badge
    await tester.tap(find.byKey(const Key('bias-save-btn')));
    await tester.pumpAndSettle();

    expect(store.subgroupBiases['upperChest'], closeTo(1.10, 0.01));
    expect(store.subgroupBiases['midLowerChest'], closeTo(0.90, 0.01));
    expect(find.text('Bias · 2'), findsOneWidget);

    // Verify Dark theme at 360x800 with expanded subgroups + Bias sheet open -> zero overflow
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(biasBtn);
    await tester.pumpAndSettle();
    await tester.tap(biasBtn);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('subgroup-bias-sheet')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Reset + Save clears biases back to neutral
    await tester.tap(find.byKey(const Key('bias-reset-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bias-save-btn')));
    await tester.pumpAndSettle();

    expect(store.subgroupBiases, isEmpty);
    expect(find.text('Bias'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Coach AI Inbox surfaces live Subgroup Focus proposals at top with Approve (1-tap Revert), Reject, Ignore, Mark all read -> All caught up, and unread dot sync',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final storage = InMemoryStorage();
    final store = GymStore(storage: storage, seedInitialData: true);
    await store.init(now: DateTime.utc(2026, 6, 15));
    await store.setThemeMode(AppThemeMode.light);

    final initialSuggestions = store.activeSubgroupSuggestions();
    expect(initialSuggestions.length, greaterThanOrEqualTo(2));

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // Unread dot on Coach bottom-nav tab reflects live subgroup proposals
    expect(find.byKey(const Key('nav-coach-unread-dot')), findsOneWidget);

    await tester.tap(find.byKey(const Key('nav-tab-coach')));
    await tester.pumpAndSettle();

    // Subgroup proposals appear directly at top of Inbox, NOT as Queue in Inbox in volume card
    expect(find.byKey(const Key('coach-inbox-section')), findsOneWidget);
    expect(find.text('Coach AI · Subgroup Focus'), findsAtLeastNWidgets(1));
    expect(
      find.byKey(const Key('subgroup-optimization-callout')),
      findsNothing,
    );
    expect(find.text('Queue in Inbox'), findsNothing);
    expect(
      find.text('${initialSuggestions.length} unread'),
      findsOneWidget,
    );

    // 1. Approve first subgroup proposal -> directly applies routine edit, logs audited entry, 1-tap Revert restores routine
    final first = initialSuggestions.first;
    final dayBefore = store.activeRoutine.days
        .firstWhere((d) => d.id == first.targetDayId);
    final exCountBefore = dayBefore.exercises.length;

    final approveBtn =
        find.byKey(Key('inbox-subgroup-approve-${first.subgroup.name}'));
    await tester.ensureVisible(approveBtn);
    await tester.pumpAndSettle();
    await tester.tap(approveBtn);
    await tester.pumpAndSettle();

    final dayAfter = store.activeRoutine.days
        .firstWhere((d) => d.id == first.targetDayId);
    expect(
      dayAfter.exercises.any((e) => e.exerciseId == first.recommendedExerciseId),
      isTrue,
    );
    if (first.actionType == 'add') {
      expect(dayAfter.exercises.length, equals(exCountBefore + 1));
    }
    expect(store.agentAuditLog.first.status, equals(AgentAuditStatus.applied));
    final appliedAuditId = store.agentAuditLog.first.id;
    expect(tester.takeException(), isNull);

    // Dismiss SnackBar before scrolling to Audit Log Revert button
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // 1-tap Revert in Audit Log restores routine cleanly
    final agentScroll = find.descendant(
      of: find.byKey(const Key('agent-list-view')),
      matching: find.byType(Scrollable),
    );
    final revertBtn = find.byKey(Key('revert-audit-$appliedAuditId'));
    await tester.scrollUntilVisible(
      revertBtn,
      200,
      scrollable: agentScroll.first,
    );
    await tester.ensureVisible(revertBtn);
    await tester.pumpAndSettle();
    await tester.tap(revertBtn);
    await tester.pumpAndSettle();

    final dayReverted = store.activeRoutine.days
        .firstWhere((d) => d.id == first.targetDayId);
    expect(dayReverted.exercises.length, equals(exCountBefore));
    expect(tester.takeException(), isNull);

    // Scroll back to top of Coach AI Inbox
    await tester.drag(
      find.byKey(const Key('agent-list-view')),
      const Offset(0, 2000),
    );
    await tester.pumpAndSettle();

    // 2. Reject a subgroup proposal -> logs rejected audit entry + clears permanently
    final afterRevertSuggestions = store.activeSubgroupSuggestions();
    expect(afterRevertSuggestions, isNotEmpty);
    final toReject = afterRevertSuggestions.first;
    final rejectBtn =
        find.byKey(Key('inbox-subgroup-reject-${toReject.subgroup.name}'));
    await tester.ensureVisible(rejectBtn);
    await tester.pumpAndSettle();
    await tester.tap(rejectBtn);
    await tester.pumpAndSettle();

    expect(
      find.byKey(Key('inbox-subgroup-${toReject.subgroup.name}')),
      findsNothing,
    );
    expect(store.agentAuditLog.first.status, equals(AgentAuditStatus.rejected));

    // 3. Ignore next subgroup proposal -> clears without adding audit entry
    final afterRejectSuggestions = store.activeSubgroupSuggestions();
    if (afterRejectSuggestions.isNotEmpty) {
      final toIgnore = afterRejectSuggestions.first;
      final ignoreBtn =
          find.byKey(Key('inbox-subgroup-ignore-${toIgnore.subgroup.name}'));
      await tester.ensureVisible(ignoreBtn);
      await tester.pumpAndSettle();
      await tester.tap(ignoreBtn);
      await tester.pumpAndSettle();
      expect(
        find.byKey(Key('inbox-subgroup-${toIgnore.subgroup.name}')),
        findsNothing,
      );
    }

    // 4. Add a pending audit proposal + verify Mark all read clears BOTH to All caught up + hides unread dot
    await store.agentController.executeCommand(
      'propose_adjustment',
      {
        'exerciseId': 'ex_barbell_bench_press',
        'weightKg': 75.0,
        'reps': 8,
        'reason': 'Combined clear test',
      },
    );
    await store.agentController.executeCommand(
      'propose_adjustment',
      {
        'exerciseId': 'ex_barbell_row',
        'weightKg': 60.0,
        'reps': 10,
        'reason': 'Combined clear test #2',
      },
    );
    await tester.pumpAndSettle();

    final markAllBtn = find.byKey(const Key('inbox-mark-all-read-btn'));
    await tester.ensureVisible(markAllBtn);
    await tester.pumpAndSettle();
    await tester.tap(markAllBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('coach-inbox-empty')), findsOneWidget);
    expect(find.byKey(const Key('nav-coach-unread-dot')), findsNothing);
    expect(store.pendingInboxCount, equals(0));
    expect(tester.takeException(), isNull);

    // 5. Verify persistence across full store reload -> still 0 unread (zero infinite loop)
    final reloaded = GymStore(storage: storage, seedInitialData: true);
    await reloaded.init(now: DateTime.utc(2026, 6, 15));
    expect(reloaded.pendingInboxCount, equals(0));
    expect(reloaded.hasPendingInbox, isFalse);
    expect(reloaded.activeSubgroupSuggestions(), isEmpty);
  });

  testWidgets(
      'Coach AI Inbox surfaces volume-neutral Swap subgroup proposal when parent macro is saturated, applies swap on Approve, and restores original lift on 1-tap Revert',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final storage = InMemoryStorage();
    final store = GymStore(storage: storage, seedInitialData: false);
    await store.init(now: DateTime.utc(2026, 6, 15));
    await store.setThemeMode(AppThemeMode.light);

    // Create a custom routine with saturated Legs (32 sets, excess quads, 0 calves)
    final createRes = await store.agentController.executeCommand(
      'create_routine',
      {
        'name': 'Quad Saturated Split',
        'description': 'Triggers volume-neutral leg swap',
        'environment': 'gym',
        'days': [
          {
            'name': 'Lower A',
            'focus': 'Legs',
            'exercises': [
              {'exerciseId': 'ex_barbell_back_squat', 'targetSets': 6, 'targetReps': 6},
              {'exerciseId': 'ex_leg_press', 'targetSets': 6, 'targetReps': 10},
              {'exerciseId': 'ex_leg_extension', 'targetSets': 6, 'targetReps': 12},
              {'exerciseId': 'ex_hack_squat', 'targetSets': 6, 'targetReps': 8},
              {'exerciseId': 'ex_romanian_deadlift', 'targetSets': 6, 'targetReps': 8},
              {'exerciseId': 'ex_single_leg_extension', 'targetSets': 4, 'targetReps': 12},
            ],
          },
        ],
      },
    );
    expect(createRes.ok, isTrue);
    final routineId = store.routines
        .firstWhere((r) => r.name == 'Quad Saturated Split')
        .id;
    final switchRes = await store.agentController.executeCommand(
      'switch_routine',
      {'routineId': routineId},
    );
    expect(switchRes.ok, isTrue);
    await store.setSubgroupBiases({'calves': 1.50});

    final swapSuggestion = store.activeSubgroupSuggestions().firstWhere(
          (s) => s.actionType == 'swap',
        );
    expect(swapSuggestion.replaceExerciseId, isNotNull);

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('nav-tab-coach')));
    await tester.pumpAndSettle();

    // Swap proposal card renders in Coach AI Inbox
    expect(
      find.byKey(Key('inbox-subgroup-${swapSuggestion.subgroup.name}')),
      findsOneWidget,
    );
    expect(
      find.textContaining('Swap to ${swapSuggestion.recommendedExerciseName}'),
      findsOneWidget,
    );

    // Approve -> executes apply_routine_swap (volume-neutral: same exercise count)
    final dayBefore = store.activeRoutine.days.first;
    final countBefore = dayBefore.exercises.length;
    final approveBtn = find.byKey(
      Key('inbox-subgroup-approve-${swapSuggestion.subgroup.name}'),
    );
    await tester.ensureVisible(approveBtn);
    await tester.pumpAndSettle();
    await tester.tap(approveBtn);
    await tester.pumpAndSettle();

    final dayAfter = store.activeRoutine.days.first;
    expect(dayAfter.exercises.length, equals(countBefore));
    expect(
      dayAfter.exercises
          .any((e) => e.exerciseId == swapSuggestion.recommendedExerciseId),
      isTrue,
    );
    expect(
      dayAfter.exercises
          .any((e) => e.exerciseId == swapSuggestion.replaceExerciseId),
      isFalse,
    );
    final swapAudit = store.agentAuditLog.first;
    expect(swapAudit.action, equals('apply_routine_swap'));
    expect(swapAudit.status, equals(AgentAuditStatus.applied));

    // Dismiss SnackBar and tap 1-tap Revert Change in Audit Log
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    final agentScroll = find.descendant(
      of: find.byKey(const Key('agent-list-view')),
      matching: find.byType(Scrollable),
    );
    final revertBtn = find.byKey(Key('revert-audit-${swapAudit.id}'));
    await tester.scrollUntilVisible(
      revertBtn,
      200,
      scrollable: agentScroll.first,
    );
    await tester.ensureVisible(revertBtn);
    await tester.pumpAndSettle();
    await tester.tap(revertBtn);
    await tester.pumpAndSettle();

    final dayReverted = store.activeRoutine.days.first;
    expect(
      dayReverted.exercises
          .any((e) => e.exerciseId == swapSuggestion.replaceExerciseId),
      isTrue,
    );
    expect(
      dayReverted.exercises
          .any((e) => e.exerciseId == swapSuggestion.recommendedExerciseId),
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Bulk update proposals with >5 actions expand and collapse cleanly in both Inbox and Audit Log with readable day names',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await createSeededStore();
    final routine = store.activeRoutine;
    final day = routine.days.first;
    final reorderedIds =
        day.exercises.map((e) => e.exerciseId).toList().reversed.toList();

    final batchRes = await store.agentController.executeCommand(
      'batch',
      {
        'ops': [
          {'command': 'update_settings', 'args': {'themeMode': 'dark'}},
          {'command': 'update_settings', 'args': {'themeMode': 'light'}},
          {'command': 'update_settings', 'args': {'themeMode': 'dark'}},
          {'command': 'update_settings', 'args': {'themeMode': 'light'}},
          {'command': 'update_settings', 'args': {'themeMode': 'dark'}},
          {
            'command': 'reorder_routine_exercises',
            'args': {
              'routineId': routine.id,
              'dayId': day.id,
              'exerciseIds': reorderedIds,
            },
          },
          {'command': 'update_settings', 'args': {'unit': 'lb'}},
        ],
      },
      actor: 'agent-bridge',
    );
    expect(batchRes.ok, isTrue);
    final auditId = batchRes.auditId!;

    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('nav-tab-coach')));
    await tester.pumpAndSettle();

    // Collapsed by default: shows first 5 + expandable toggle
    expect(find.text('Bulk Update Proposal (7 actions)'), findsOneWidget);
    expect(find.text('Show all 7 actions (+2 more)'), findsOneWidget);
    expect(
      find.text('• Reorder exercises in "${day.name}"'),
      findsNothing,
    );

    // Tap toggle -> expands to show actions #6 and #7 (including human-readable day name)
    final inboxToggle = find.byKey(Key('inbox-batch-toggle-$auditId'));
    await tester.ensureVisible(inboxToggle);
    await tester.tap(inboxToggle);
    await tester.pumpAndSettle();

    expect(find.text('Show fewer actions'), findsOneWidget);
    expect(
      find.text('• Reorder exercises in "${day.name}"'),
      findsOneWidget,
    );
    expect(find.textContaining('unit: lb'), findsOneWidget);

    // Tap toggle again -> collapses back
    await tester.tap(inboxToggle);
    await tester.pumpAndSettle();
    expect(find.text('Show all 7 actions (+2 more)'), findsOneWidget);
    expect(
      find.text('• Reorder exercises in "${day.name}"'),
      findsNothing,
    );

    // Approve -> moves to Audit Log where full action list is also expandable
    final approveBtn = find.byKey(Key('inbox-approve-$auditId'));
    await tester.ensureVisible(approveBtn);
    await tester.tap(approveBtn);
    await tester.pumpAndSettle();

    final agentScroll = find.descendant(
      of: find.byKey(const Key('agent-list-view')),
      matching: find.byType(Scrollable),
    );
    final auditToggle = find.byKey(Key('audit-batch-toggle-$auditId'));
    await tester.scrollUntilVisible(
      auditToggle,
      200,
      scrollable: agentScroll.first,
    );
    await tester.ensureVisible(auditToggle);
    await tester.pumpAndSettle();

    expect(find.text('Show all 7 actions'), findsOneWidget);
    await tester.tap(auditToggle);
    await tester.pumpAndSettle();

    expect(find.text('Hide 7 actions'), findsOneWidget);
    expect(
      find.byKey(Key('audit-batch-list-$auditId')),
      findsOneWidget,
    );
    expect(
      find.text('• Reorder exercises in "${day.name}"'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}


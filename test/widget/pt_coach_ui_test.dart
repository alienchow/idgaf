import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/app.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/screens/agent_screen.dart';
import 'package:ironiq_gym_app/screens/settings_screen.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';
import 'package:ironiq_gym_app/theme/ironiq_theme.dart';
import 'package:ironiq_gym_app/widgets/store_scope.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<GymStore> createSeededStore() async {
    final store = GymStore(storage: InMemoryStorage());
    await store.init(now: DateTime(2026, 12, 30, 9, 0));
    return store;
  }

  Widget wrapSettings(
    GymStore store,
    ThemeMode mode, {
    double textScale = 1.0,
  }) {
    return GymStoreScope(
      store: store,
      child: MaterialApp(
        theme: IronIQTheme.lightTheme(),
        darkTheme: IronIQTheme.darkTheme(),
        themeMode: mode,
        builder: (ctx, child) => MediaQuery(
          data: MediaQuery.of(ctx).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: const SettingsScreen(),
      ),
    );
  }

  testWidgets(
      'Settings: Temporary Injuries (slider Mild/Moderate/Severe, edit, same-region/side dedupe, midline, 1-tap recovery), Guardrails & Session Budgets work in Light & Dark at 360x800 and 390x844',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.setTrainingPhase('Cut Phase');

    await tester.pumpWidget(wrapSettings(store, ThemeMode.light));
    await tester.pumpAndSettle();

    // Scroll to Temporary Injuries card
    final injuriesCard = find.byKey(const Key('settings-injuries-card'));
    await tester.scrollUntilVisible(
      injuriesCard,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(injuriesCard, findsOneWidget);
    expect(find.text('INJURY & RECOVERY'), findsOneWidget);
    expect(find.text('Joint Load Guard'), findsOneWidget);
    expect(find.byKey(const Key('settings-injuries-empty')), findsOneWidget);

    // 1. Add lateralized Left Wrist injury & drag slider across Mild/Moderate/Severe
    await tester.tap(find.byKey(const Key('add-injury-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('injury-editor-sheet')), findsOneWidget);
    expect(find.byKey(const Key('injury-side-left')), findsOneWidget);
    expect(find.textContaining('4–6 Moderate'), findsOneWidget);

    final sliderFinder = find.byKey(const Key('injury-severity-slider'));
    await tester.ensureVisible(sliderFinder);
    await tester.pumpAndSettle();
    // Drag left -> Mild (1–3)
    await tester.drag(sliderFinder, const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('1–3 Mild'), findsOneWidget);
    // Drag right -> Severe (7–10)
    await tester.drag(sliderFinder, const Offset(240, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('7–10 Severe'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('injury-notes-input')),
      'Sore on deep wrist extension',
    );
    await tester.tap(find.byKey(const Key('injury-save-btn')));
    await tester.pumpAndSettle();

    expect(store.userProfile.activeInjuries, hasLength(1));
    final wristInj = store.userProfile.activeInjuries.first;
    expect(wristInj.region, BodyRegion.wrist);
    expect(wristInj.side, InjurySide.left);
    expect(wristInj.severity, greaterThanOrEqualTo(7));
    expect(find.byKey(Key('active-injury-row-${wristInj.id}')), findsOneWidget);

    // 1b. Tap existing injury row to edit note & save in place
    await tester.tap(find.byKey(Key('active-injury-row-${wristInj.id}')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('injury-notes-input')),
      'Updated wrist note',
    );
    await tester.tap(find.byKey(const Key('injury-save-btn')));
    await tester.pumpAndSettle();
    expect(store.userProfile.activeInjuries, hasLength(1));
    expect(store.userProfile.activeInjuries.first.notes, 'Updated wrist note');

    // 1c. Adding Left Wrist again via + Add deduplicates in place (no duplicate row)
    await tester.tap(find.byKey(const Key('add-injury-btn')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('injury-notes-input')),
      'Deduped wrist update',
    );
    await tester.tap(find.byKey(const Key('injury-save-btn')));
    await tester.pumpAndSettle();
    expect(store.userProfile.activeInjuries, hasLength(1));
    expect(store.userProfile.activeInjuries.first.id, wristInj.id);
    expect(store.userProfile.activeInjuries.first.notes, 'Deduped wrist update');

    // 2. Add midline Lower Back injury -> Side selector hidden
    await tester.tap(find.byKey(const Key('add-injury-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('injury-region-lowerBack')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('injury-side-left')), findsNothing);
    await tester.tap(find.byKey(const Key('injury-save-btn')));
    await tester.pumpAndSettle();
    expect(store.userProfile.activeInjuries, hasLength(2));

    // 3. Mark Wrist injury recovered in 1 tap
    await tester.tap(find.byKey(Key('recover-injury-btn-${wristInj.id}')));
    await tester.pumpAndSettle();
    expect(store.userProfile.activeInjuries, hasLength(1));
    expect(
      store.userProfile.activeInjuries.first.region,
      BodyRegion.lowerBack,
    );

    // 4. Training Guardrails: toggle pattern + fuzzy-search excluded exercise
    final guardrailsCard = find.byKey(const Key('settings-guardrails-card'));
    await tester.scrollUntilVisible(
      guardrailsCard,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('guardrail-pattern-no_deep_squat')));
    await tester.pumpAndSettle();
    expect(store.userProfile.excludedPatterns, contains('no_deep_squat'));

    await tester.tap(find.byKey(const Key('add-excluded-exercise-btn')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('exclude-exercise-picker-sheet')),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const Key('exclude-exercise-search-input')),
      'Bulgarian',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('exclude-exercise-opt-ex_bulgarian_split_squat')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(
      store.userProfile.excludedExerciseIds,
      contains('ex_bulgarian_split_squat'),
    );
    expect(
      find.byKey(const Key('excluded-exercise-chip-ex_bulgarian_split_squat')),
      findsOneWidget,
    );

    // 5. Session Budget Caps + Cut Phase 0.75x indicator + custom non-preset value
    await store.setMaxSetsPerDay(18);
    final budgetCard = find.byKey(const Key('settings-budget-card'));
    await tester.scrollUntilVisible(
      budgetCard,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('settings-cut-phase-indicator')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('budget-sets-18')), findsOneWidget);
    await tester.tap(find.byKey(const Key('budget-sets-16')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('budget-mins-60')));
    await tester.pumpAndSettle();
    expect(store.maxSetsPerDay, 16);
    expect(store.maxSessionMinutes, 60);
    expect(tester.takeException(), isNull);

    // Verify Dark mode at 390x844 -> zero overflow
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpWidget(wrapSettings(store, ThemeMode.dark));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Verify TextScaler.linear(2.0) at 360x800 -> zero overflow
    tester.view.physicalSize = const Size(360, 800);
    await tester.pumpWidget(
      wrapSettings(store, ThemeMode.light, textScale: 2.0),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Coach AI: Active Injury Guard pill -> Settings navigation, Session Budget caps, Priority/Maintenance/Ignore + Reset, and TextScaler 2.0 at 360x800',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.setTrainingPhase('Cut Phase');
    await store.upsertActiveInjury(
      ActiveInjury(
        id: 'inj_wrist_test',
        region: BodyRegion.wrist,
        side: InjurySide.left,
        severity: 6,
        startedAt: DateTime(2026, 12, 30),
      ),
    );
    await store.setThemeMode(AppThemeMode.light);

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Coach AI'));
    await tester.pumpAndSettle();

    // Active Injury Guard pill at top of Coach AI -> tap navigates to SettingsScreen
    final injuryPill = find.byKey(const Key('coach-active-injury-pill'));
    expect(injuryPill, findsOneWidget);
    expect(
      find.descendant(
        of: injuryPill,
        matching: find.textContaining('Left Wrist (6/10)'),
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('Left Wrist (6/10) — Swap'),
      findsAtLeastNWidgets(1),
    );
    await tester.tap(injuryPill);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-list-view')), findsOneWidget);
    await tester.tap(find.byKey(const Key('settings-back-btn')));
    await tester.pumpAndSettle();

    // Session Budget Caps card + Cut Phase badge (including 30 sets parity)
    final budgetCard = find.byKey(const Key('coach-session-budget-card'));
    await tester.scrollUntilVisible(
      budgetCard,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('coach-cut-volume-badge')), findsOneWidget);
    expect(find.byKey(const Key('coach-budget-sets-30')), findsOneWidget);
    await tester.tap(find.byKey(const Key('coach-budget-sets-20')));
    await tester.pumpAndSettle();
    expect(store.maxSetsPerDay, 20);

    // Open Subgroup Priority Bias sheet -> zero RPG jargon, exercise Priority, toggle-off, Maintenance, Reset, Ignore
    final biasBtn = find.byKey(const Key('coach-subgroup-bias-btn'));
    await tester.scrollUntilVisible(
      biasBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(biasBtn);
    await tester.pumpAndSettle();

    expect(find.text('Auto Balance'), findsOneWidget);
    expect(find.text('Manual'), findsOneWidget);
    expect(find.textContaining('RPG'), findsNothing);

    // Toggle Manual mode so Priority/Maintenance toggle-off hits exact 1.00x
    await tester.tap(find.byKey(const Key('bias-mode-free')));
    await tester.pumpAndSettle();

    // Priority -> 1.25x, re-tap Priority -> toggles back to 1.00x
    await tester.tap(find.byKey(const Key('bias-priority-upperChest')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('bias-value-upperChest')),
        matching: find.text('1.25×'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('bias-priority-upperChest')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('bias-value-upperChest')),
        matching: find.text('1.00×'),
      ),
      findsOneWidget,
    );

    // Maintenance -> 0.70x, then Reset -> 1.00x
    await tester.tap(find.byKey(const Key('bias-maint-upperChest')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('bias-value-upperChest')),
        matching: find.text('0.70×'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('bias-reset-btn')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('bias-value-upperChest')),
        matching: find.text('1.00×'),
      ),
      findsOneWidget,
    );

    // Ignore upperChest -> Save -> Ignored badge in Weekly Fractional Volume
    await tester.tap(find.byKey(const Key('bias-ignore-upperChest')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bias-save-btn')));
    await tester.pumpAndSettle();

    expect(store.ignoredSubgroups, contains('upperChest'));

    final chestRow = find.byKey(const Key('fractional-macro-row-chest'));
    await tester.scrollUntilVisible(
      chestRow,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(chestRow);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('subgroup-ignored-badge-upperChest')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Switch to Dark theme -> zero overflow
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // TextScaler.linear(2.0) at 360x800 on Coach AI -> zero overflow
    await tester.pumpWidget(
      GymStoreScope(
        store: store,
        child: MaterialApp(
          theme: IronIQTheme.lightTheme(),
          darkTheme: IronIQTheme.darkTheme(),
          themeMode: ThemeMode.light,
          builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(
              textScaler: const TextScaler.linear(2.0),
            ),
            child: child!,
          ),
          home: const Scaffold(body: AgentScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('coach-active-injury-pill')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Routines & Active Workout: Routine Day Editor toggles Superset/Drop Set + preserves custom ID, separated lifting vs cardio duration, and inline Injury Guard chip work in Light & Dark at 360x800 & 390x844',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.setThemeMode(AppThemeMode.light);

    final routine = store.activeRoutine;
    final day0 = routine.days.first;
    final ex0Id = day0.exercises[0].exerciseId;
    final ex1Id = day0.exercises[1].exerciseId;

    // Seed postCardio + custom Agent Bridge superset ID 'SS1' on exercise 2
    final seededDay = day0.copyWith(
      exercises: [
        day0.exercises[0],
        day0.exercises[1],
        if (day0.exercises.length > 2)
          day0.exercises[2].copyWith(supersetGroupId: 'SS1'),
        ...day0.exercises.skip(3),
      ],
      postCardio: const CardioBlock(
        id: 'post_cardio_test',
        phase: CardioPhase.cooldown,
        type: CardioType.inclineWalk,
        targetMinutes: 15,
      ),
    );
    await store.updateTrainingDayInRoutine(routine.id, seededDay);

    await store.upsertActiveInjury(
      ActiveInjury(
        id: 'inj_shoulder_test',
        region: BodyRegion.shoulder,
        side: InjurySide.right,
        severity: 7,
        startedAt: DateTime(2026, 12, 30),
      ),
    );

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // 1. Idle Train screen Next Workout card shows separated lifting vs cardio duration
    expect(find.byKey(const Key('hero-day-duration-meta')), findsOneWidget);
    expect(find.textContaining('m lifting'), findsWidgets);
    expect(find.textContaining('+ 15m post-cardio'), findsWidgets);

    // 2. Routines tab -> expand -> edit day -> toggle Superset A & Drop Set (+1) in editor -> save
    await tester.tap(find.text('Routines'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(routine.name).first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byTooltip('Edit training day ${seededDay.name}').first,
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('day-editor-duration-preview')),
      findsOneWidget,
    );

    // Scroll to and tap Superset A + Drop Set (+1) on exercise 0, Superset A on exercise 1
    final sheetScrollable = find.byType(Scrollable).last;
    final ss0Chip = find.byKey(Key('day-ex-ss-$ex0Id-A'));
    await tester.scrollUntilVisible(ss0Chip, 200, scrollable: sheetScrollable);
    await tester.pumpAndSettle();
    await tester.tap(ss0Chip);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('day-ex-drop-$ex0Id')));
    await tester.pumpAndSettle();

    final ss1Chip = find.byKey(Key('day-ex-ss-$ex1Id-A'));
    await tester.scrollUntilVisible(ss1Chip, 200, scrollable: sheetScrollable);
    await tester.pumpAndSettle();
    await tester.tap(ss1Chip);
    await tester.pumpAndSettle();

    // Verify custom Agent Bridge superset ID 'SS1' chip is preserved on exercise 2
    if (seededDay.exercises.length > 2) {
      final ex2Id = seededDay.exercises[2].exerciseId;
      final customSsChip = find.byKey(Key('day-ex-ss-$ex2Id-SS1'));
      await tester.scrollUntilVisible(
        customSsChip,
        200,
        scrollable: sheetScrollable,
      );
      await tester.pumpAndSettle();
      expect(customSsChip, findsOneWidget);
    }

    await tester.tap(find.byKey(const Key('save-day-btn')));
    await tester.pumpAndSettle();

    // Assert persisted supersetGroupId & finalSetDrop + Routine Day badges
    final savedDay = store.activeRoutine.days.firstWhere((d) => d.id == day0.id);
    expect(savedDay.exercises[0].supersetGroupId, 'A');
    expect(savedDay.exercises[0].finalSetDrop, isTrue);
    expect(savedDay.exercises[1].supersetGroupId, 'A');
    expect(
      find.byKey(Key('routine-day-duration-${savedDay.id}')),
      findsOneWidget,
    );
    expect(
      find.byKey(Key('routine-day-superset-${savedDay.id}-A')),
      findsOneWidget,
    );
    expect(
      find.byKey(Key('routine-day-drop-${savedDay.id}')),
      findsOneWidget,
    );

    // 3. Start Active Workout -> verify separated header duration, Superset/Drop badges, and Injury Guard 1-tap swap
    await store.startWorkout(savedDay);
    await tester.tap(find.text('Workout'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('active-workout-duration-meta')),
      findsOneWidget,
    );
    expect(find.textContaining('Optional Warm-up'), findsOneWidget);
    expect(find.byKey(Key('active-ex-superset-$ex0Id')), findsOneWidget);
    expect(find.byKey(Key('active-ex-drop-$ex0Id')), findsOneWidget);

    expect(store.injuryAdjustmentForExercise(ex0Id).isAffected, isTrue);
    final injuryChip = find.byKey(Key('active-ex-injury-guard-$ex0Id'));
    expect(injuryChip, findsOneWidget);
    await tester.ensureVisible(injuryChip);
    await tester.pumpAndSettle();
    await tester.tap(injuryChip);
    await tester.pumpAndSettle();
    expect(find.byKey(Key('busy-gym-backups-$ex0Id')), findsOneWidget);
    expect(store.getBusyGymAlternatives(ex0Id), isEmpty);
    expect(
      find.byKey(Key('busy-gym-backups-injury-empty-$ex0Id')),
      findsOneWidget,
    );
    expect(
      find.textContaining('All same-muscle backups stress your injured'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Dark theme at 390x844 -> zero overflow
    tester.view.physicalSize = const Size(390, 844);
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Coach AI: 7-action expandable bulk update proposals expand/collapse cleanly at 360x800 Light and 390x844 Dark',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.setThemeMode(AppThemeMode.light);

    final day = store.activeRoutine.days.first;
    final ex = day.exercises.first;
    final res = await store.agentController.executeCommand('batch', {
      'reason': '7-step tune',
      'ops': [
        {
          'command': 'update_routine_exercise',
          'args': {
            'routineId': store.activeRoutine.id,
            'dayId': day.id,
            'exerciseId': ex.exerciseId,
            'targetSets': 4,
          },
        },
        {
          'command': 'update_settings',
          'args': {'maxSetsPerDay': 20},
        },
        {
          'command': 'update_settings',
          'args': {'maxSessionMinutes': 60},
        },
        {
          'command': 'update_settings',
          'args': {'trainingPhase': 'Cut Phase'},
        },
        {
          'command': 'update_profile',
          'args': {
            'excludedPatterns': ['no_deep_squat'],
          },
        },
        {
          'command': 'update_subgroup_bias',
          'args': {
            'ignoredSubgroups': ['obliques'],
          },
        },
        {
          'command': 'update_routine_cardio',
          'args': {
            'routineId': store.activeRoutine.id,
            'dayId': day.id,
            'postCardio': {'type': 'inclineWalk', 'targetMinutes': 15},
          },
        },
      ],
    });
    expect(res.ok, isTrue);
    final entryId = store.agentAuditLog.first.id;

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Coach AI'));
    await tester.pumpAndSettle();

    // Expand & collapse in Inbox at 360x800 Light
    final inboxToggle = find.byKey(Key('inbox-batch-toggle-$entryId'));
    expect(inboxToggle, findsOneWidget);
    await tester.ensureVisible(inboxToggle);
    await tester.pumpAndSettle();
    await tester.tap(inboxToggle);
    await tester.pumpAndSettle();
    expect(find.textContaining('Show fewer actions'), findsOneWidget);
    await tester.ensureVisible(inboxToggle);
    await tester.pumpAndSettle();
    await tester.tap(inboxToggle);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Approve -> moves to Audit Log -> expand & collapse at 390x844 Dark
    final approveBtn = find.byKey(Key('inbox-approve-$entryId'));
    await tester.ensureVisible(approveBtn);
    await tester.pumpAndSettle();
    await tester.tap(approveBtn);
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(390, 844);
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();

    final auditToggle = find.byKey(Key('audit-batch-toggle-$entryId'));
    await tester.scrollUntilVisible(
      auditToggle,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(auditToggle);
    await tester.pumpAndSettle();
    expect(find.textContaining('Hide 7 actions'), findsOneWidget);
    await tester.ensureVisible(auditToggle);
    await tester.pumpAndSettle();
    await tester.tap(auditToggle);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

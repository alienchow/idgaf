import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/app.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';
import 'package:ironiq_gym_app/widgets/workout_drag_reorder.dart';
import 'package:ironiq_gym_app/widgets/youtube_form_sheet.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<GymStore> createSeededStore() async {
    final store = GymStore(storage: InMemoryStorage());
    await store.init(now: DateTime(2026, 12, 24, 9, 0));
    return store;
  }

  testWidgets(
      'IDGAF Splash overlay renders centered wordmark + slogan and dismisses on tap',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await tester.pumpWidget(IronIQApp(store: store, showSplash: true));
    await tester.pump();

    expect(find.byKey(const Key('idgaf-splash-overlay')), findsOneWidget);
    expect(find.byKey(const Key('idgaf-splash-title')), findsOneWidget);
    expect(find.byKey(const Key('idgaf-splash-slogan')), findsOneWidget);

    await tester.tap(find.byKey(const Key('idgaf-splash-overlay')));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('idgaf-splash-overlay')), findsNothing);
    expect(find.byKey(const Key('dashboard-hero-card')), findsOneWidget);
  });

  testWidgets(
      'Routine switcher changes active routine and preserves history at 360x800',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    final initialSessions = store.sessions.length;
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('routine-switcher-btn')));
    await tester.pumpAndSettle();

    final hotelRoutine = store.routines.firstWhere(
      (r) => r.name.toLowerCase().contains('hotel'),
    );
    final hotelItem = find.byKey(Key('routine-switch-item-${hotelRoutine.id}'));
    await tester.ensureVisible(hotelItem);
    await tester.pumpAndSettle();
    await tester.tap(hotelItem);
    await tester.pumpAndSettle();

    expect(store.activeRoutineId, hotelRoutine.id);
    expect(store.sessions.length, initialSessions);
    expect(find.text(hotelRoutine.name), findsWidgets);
  });

  testWidgets(
      'Active workout: cardio log, One-Thumb ML rep/weight sheet, completed-set immutability, floating rest pill, Busy Gym day-only swap & restore, form video, and finish',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    final initialSessionCount = store.sessions.length;
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('quick-start-workout-btn')));
    await tester.pumpAndSettle();

    expect(store.activeSession, isNotNull);
    final firstExId = store.activeSession!.exercises.first.exerciseId;

    // 1. Warm-up cardio log
    expect(find.byKey(const Key('cardio-card-warmup')), findsOneWidget);
    await tester.tap(find.byKey(const Key('cardio-log-warmup')));
    await tester.pumpAndSettle();
    expect(store.activeSession!.warmupCardio?.completed, isTrue);

    // 2. Tap first working set weight to open One-Thumb Adjust Weight & Reps sheet -> select 15 reps -> strict weight drop
    final workingSetsInit = store.activeSession!.exercises.first.sets
        .where((s) => !s.isWarmup)
        .toList();
    final firstWorkingNum = workingSetsInit[0].setNumber;
    final secondWorkingNum = workingSetsInit[1].setNumber;
    final initialWeight = workingSetsInit[0].weightKg;
    final set1Btn = find.byKey(Key('set-weight-btn-$firstExId-$firstWorkingNum'));
    await tester.ensureVisible(set1Btn);
    await tester.pumpAndSettle();
    await tester.tap(set1Btn);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(Key('rep-preset-$firstExId-15')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-set-btn')));
    await tester.pumpAndSettle();

    final higherRepWeight = store.activeSession!.exercises.first.sets
        .firstWhere((s) => !s.isWarmup)
        .weightKg;
    expect(higherRepWeight, lessThan(initialWeight));

    // 3. Complete first working set -> opens Flighty floating rest timer pill
    final set1Check = find.byKey(Key('set-check-$firstExId-$firstWorkingNum'));
    await tester.ensureVisible(set1Check);
    await tester.pumpAndSettle();
    await tester.tap(set1Check);
    await tester.pump();

    expect(
      store.activeSession!.exercises.first.sets
          .firstWhere((s) => !s.isWarmup)
          .completed,
      isTrue,
    );
    expect(find.byKey(const Key('rest-timer-bar')), findsOneWidget);

    // Completed first working set remains immutable when second working set desired reps change to 5
    final set1CompletedWeight = store.activeSession!.exercises.first.sets
        .firstWhere((s) => !s.isWarmup)
        .weightKg;
    final set2Btn =
        find.byKey(Key('set-weight-btn-$firstExId-$secondWorkingNum'));
    await tester.ensureVisible(set2Btn);
    await tester.pumpAndSettle();
    await tester.tap(set2Btn);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('rep-preset-$firstExId-5')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-set-btn')));
    await tester.pumpAndSettle();

    final updatedWorkingSets = store.activeSession!.exercises.first.sets
        .where((s) => !s.isWarmup)
        .toList();
    expect(updatedWorkingSets[0].weightKg, set1CompletedWeight);
    expect(updatedWorkingSets[1].weightKg, greaterThan(set1CompletedWeight));

    // Dismiss rest timer
    await tester.tap(find.byKey(const Key('rest-timer-dismiss')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rest-timer-bar')), findsNothing);

    // 4. Busy Gym / Equipment Taken day-only swap & 1-tap restore
    final swapBtn = find.byKey(Key('swap-btn-$firstExId'));
    await tester.ensureVisible(swapBtn);
    await tester.pumpAndSettle();
    await tester.tap(swapBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(Key('busy-gym-backups-$firstExId')), findsOneWidget);
    final alts = store.getBusyGymAlternatives(firstExId, limit: 4);
    expect(alts, isNotEmpty);
    final chosenAltId = alts.first.exercise.id;

    final altRow = find.byKey(Key('swap-alt-$firstExId-$chosenAltId'));
    await tester.ensureVisible(altRow);
    await tester.pumpAndSettle();
    await tester.tap(altRow);
    await tester.pumpAndSettle();

    expect(store.activeSession!.exercises.first.exerciseId, chosenAltId);
    expect(store.activeSession!.exercises.first.isSwappedForToday, isTrue);
    expect(find.byKey(Key('swapped-banner-$chosenAltId')), findsOneWidget);

    // Restore original exercise
    final restoreBtn = find.byKey(Key('restore-swap-$chosenAltId'));
    await tester.ensureVisible(restoreBtn);
    await tester.pumpAndSettle();
    await tester.tap(restoreBtn);
    await tester.pumpAndSettle();
    expect(store.activeSession!.exercises.first.exerciseId, firstExId);

    // 5. Open YouTube Form Video sheet
    final formBtn = find.byKey(Key('video-btn-$firstExId'));
    await tester.ensureVisible(formBtn);
    await tester.pumpAndSettle();
    await tester.tap(formBtn);
    await tester.pumpAndSettle();

    expect(find.textContaining('Form Guide'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded).last);
    await tester.pumpAndSettle();

    // 6. Finish workout -> saves session to history
    await tester.tap(find.byKey(const Key('finish-workout-btn')));
    await tester.pumpAndSettle();

    expect(store.activeSession, isNull);
    expect(store.sessions.length, initialSessionCount + 1);
  });

  testWidgets(
      'Add Set / Remove Set and Discard workout dialog work cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('quick-start-workout-btn')));
    await tester.pumpAndSettle();

    final firstExId = store.activeSession!.exercises.first.exerciseId;
    final origSets = store.activeSession!.exercises.first.sets.length;

    final addSetBtn = find.byKey(Key('add-set-$firstExId'));
    await tester.ensureVisible(addSetBtn);
    await tester.pumpAndSettle();
    await tester.tap(addSetBtn);
    await tester.pumpAndSettle();
    expect(store.activeSession!.exercises.first.sets.length, origSets + 1);

    final removeBtn = find.byKey(Key('remove-set-$firstExId'));
    await tester.ensureVisible(removeBtn);
    await tester.pumpAndSettle();
    await tester.tap(removeBtn);
    await tester.pumpAndSettle();
    expect(store.activeSession!.exercises.first.sets.length, origSets);

    await tester.tap(find.byKey(const Key('discard-workout-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Discard active workout?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();

    expect(store.activeSession, isNull);
  });

  testWidgets(
      'Cardio timer Start/tick/Pause/Reset/Skip works cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.startWorkout(store.activeRoutine.days.first);

    await tester.pumpWidget(
      IronIQApp(
        store: store,
        showSplash: false,
        clock: tester.binding.clock.now,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('cardio-start-warmup')));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('00:02'), findsOneWidget);

    await tester.tap(find.byKey(const Key('cardio-start-warmup')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('cardio-skip-warmup')));
    await tester.pump();
    expect(find.text('Skipped'), findsOneWidget);
  });

  testWidgets(
      'YoutubeFormSheet shows graceful fallback when exercise has no video ID',
      (tester) async {
    final customNoVideo = Exercise(
      id: 'ex_custom_novid',
      name: 'Custom Zercher Hold',
      primaryMuscle: MuscleGroup.core,
      equipment: EquipmentType.barbell,
      formCues: const ['Brace abs tightly'],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: YoutubeFormSheet(exercise: customNoVideo),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('No YouTube form video linked'),
      findsOneWidget,
    );
    expect(find.text('Brace abs tightly'), findsOneWidget);
  });

  testWidgets(
      'Dashboard Next Workout advances from newest session and Recent Activity shows newest workout',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // Start & finish the suggested day (e.g. Push Day -> next should advance to Pull Day)
    final routine = store.activeRoutine;
    final lastSessionDayId = store.sessions.last.trainingDayId;
    final lastIdx = routine.days.indexWhere((d) => d.id == lastSessionDayId);
    final expectedFirstDay =
        routine.days[(lastIdx + 1) % routine.days.length];
    final expectedNextDay =
        routine.days[(lastIdx + 2) % routine.days.length];

    expect(find.text('Start ${expectedFirstDay.name}'), findsOneWidget);
    await tester.tap(find.byKey(const Key('quick-start-workout-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('finish-workout-btn')));
    await tester.pumpAndSettle();

    // Next Workout must now advance to expectedNextDay!
    expect(find.text('Start ${expectedNextDay.name}'), findsOneWidget);
    // Recent Activity ledger must show the newly finished session
    expect(
      find.descendant(
        of: find.byKey(const Key('recent-activity-ledger')),
        matching: find.text(expectedFirstDay.name),
      ),
      findsWidgets,
    );
  });

  testWidgets(
      'Active workout renders compact Coach AI consistent strip in Light & Dark themes and dismisses cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.switchRoutine('routine_full_body');
    final dayA = store.activeRoutine.days.first;
    await store.startWorkout(dayA);

    expect(store.activeDayAdjustmentPlan, isNotNull);
    expect(store.activeDayAdjustmentPlan!.hasRecommendedChanges, isFalse);

    await store.setThemeMode(AppThemeMode.light);
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('coach-day-consistent-banner')), findsOneWidget);
    expect(find.byKey(const Key('coach-day-adjustments-card')), findsNothing);
    expect(
      find.textContaining('kept consistent for measurable progress'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Verify Dark theme (Braun Matte Charcoal) renders cleanly with zero overflow
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('coach-day-consistent-banner')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Dismiss strip via tiny close icon
    await tester.tap(find.byKey(const Key('dismiss-day-consistent-banner-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('coach-day-consistent-banner')), findsNothing);
  });

  testWidgets(
      'Active workout renders Coach AI Readiness Card with before->after stat-diff, Keep Same, and Apply Adjustments in Light & Dark themes',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.switchRoutine('routine_full_body');
    final dayA = store.activeRoutine.days.first;
    final now = DateTime.now();

    // Seed 2 clean recent 2x10 @ 140kg RPE 7.0 sessions for ex_leg_press within 90d
    for (final daysAgo in [10, 3]) {
      final ts = now.subtract(Duration(days: daysAgo));
      await store.startWorkout(dayA);
      final legPressLog = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press');
      for (final s in legPressLog.sets.where((s) => !s.isWarmup)) {
        await store.updateActiveSet(
          exerciseId: 'ex_leg_press',
          setId: s.id,
          weightKg: 142.0,
          actualReps: 10,
          rpe: 7.0,
          completed: true,
        );
      }
      await store.finishActiveWorkout(completedAt: ts);
    }

    // Start Day A -> Readiness Card should recommend ex_leg_press 142 -> 147 kg (5 kg plate step on 47 kg sled)
    await store.startWorkout(dayA);
    expect(store.activeDayAdjustmentPlan, isNotNull);
    expect(store.activeDayAdjustmentPlan!.hasRecommendedChanges, isTrue);
    expect(
      store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press')
          .sets
          .firstWhere((s) => !s.isWarmup)
          .weightKg,
      142.0,
    );

    await store.setThemeMode(AppThemeMode.light);
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('coach-day-adjustments-card')), findsOneWidget);
    expect(find.byKey(const Key('coach-day-consistent-banner')), findsNothing);
    expect(find.text('2×10 @ 142 kg'), findsOneWidget);
    expect(find.text('2×10 @ 147 kg'), findsOneWidget);
    expect(find.textContaining('kept unchanged for measurable progress'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Switch to Dark theme -> zero overflow
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('coach-day-adjustments-card')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tap Keep Same -> card dismisses, baseline 142 kg preserved
    await tester.tap(find.byKey(const Key('dismiss-day-adjustments-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('coach-day-adjustments-card')), findsNothing);
    expect(
      store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press')
          .sets
          .firstWhere((s) => !s.isWarmup)
          .weightKg,
      142.0,
    );

    // Restart Day A -> tap Apply Adjustments -> working sets update to 147 kg
    await store.cancelActiveWorkout();
    await store.startWorkout(dayA);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('coach-day-adjustments-card')), findsOneWidget);

    await tester.tap(find.byKey(const Key('apply-day-adjustments-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('coach-day-adjustments-card')), findsNothing);
    expect(
      store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press')
          .sets
          .firstWhere((s) => !s.isWarmup)
          .weightKg,
      147.0,
    );

    // Restart Day A, complete all ex_leg_press working sets at baseline 142 kg, then tap Apply Adjustments
    // -> card dismisses cleanly with feedback and completed sets remain untouched
    await store.cancelActiveWorkout();
    await store.startWorkout(dayA);
    final completedLog = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == 'ex_leg_press');
    for (final s in completedLog.sets.where((s) => !s.isWarmup)) {
      await store.updateActiveSet(
        exerciseId: 'ex_leg_press',
        setId: s.id,
        weightKg: 142.0,
        actualReps: 10,
        completed: true,
      );
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('coach-day-adjustments-card')), findsOneWidget);

    await tester.tap(find.byKey(const Key('apply-day-adjustments-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('coach-day-adjustments-card')), findsNothing);
    expect(
      find.text('All recommended sets are already completed.'),
      findsOneWidget,
    );
    expect(
      store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press')
          .sets
          .where((s) => !s.isWarmup)
          .every((s) => s.completed && s.weightKg == 142.0),
      isTrue,
    );
  });

  testWidgets(
      'Active workout displays AI labels (zero ML), warm-up W1 badges & rationale, and triggers short warm-up rest timer in Light & Dark at 360x800',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.startWorkout(store.activeRoutine.days.first);

    final firstLog = store.activeSession!.exercises.first;
    final firstExId = firstLog.exerciseId;
    final warmupSets = firstLog.sets.where((s) => s.isWarmup).toList();
    final workingSets = firstLog.sets.where((s) => !s.isWarmup).toList();
    expect(warmupSets, isNotEmpty);
    expect(workingSets, isNotEmpty);

    final firstWarmup = warmupSets.first;
    final expectedWarmupRest = firstWarmup.restSeconds ?? 60;
    final expectedMm = (expectedWarmupRest ~/ 60).toString().padLeft(2, '0');
    final expectedSs = (expectedWarmupRest % 60).toString().padLeft(2, '0');

    await store.setThemeMode(AppThemeMode.light);
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // Zero "ML" labels anywhere in active workout UI
    expect(find.textContaining('ML'), findsNothing);
    // Warm-up W1 badge, Warm-up rest label, and Coach AI warm-up rationale render cleanly
    final w1Badge = find.byKey(Key('warmup-badge-$firstExId-1'));
    await tester.ensureVisible(w1Badge);
    await tester.pumpAndSettle();
    expect(w1Badge, findsOneWidget);
    expect(find.text('W1'), findsWidgets);
    expect(find.text('Warm-up · ${expectedWarmupRest}s'), findsWidgets);
    expect(find.byKey(Key('warmup-rationale-$firstExId')), findsOneWidget);
    expect(find.textContaining('AI'), findsWidgets);
    expect(tester.takeException(), isNull);

    // 1. Tap W1 warm-up set -> header shows 'Warm-up W1', stepping reps preserves warm-up weight (never jumps to working weight)
    final originalW1Weight = firstWarmup.weightKg;
    final w1Btn =
        find.byKey(Key('set-weight-btn-$firstExId-${firstWarmup.setNumber}'));
    await tester.ensureVisible(w1Btn);
    await tester.pumpAndSettle();
    await tester.tap(w1Btn);
    await tester.pumpAndSettle();
    expect(find.textContaining('Warm-up W1 ·'), findsOneWidget);
    expect(find.textContaining('AI estimate'), findsNothing);
    await tester.tap(find.byKey(Key('rep-inc-$firstExId')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-set-btn')));
    await tester.pumpAndSettle();
    expect(
      store.activeSession!.exercises.first.sets
          .firstWhere((s) => s.id == firstWarmup.id)
          .weightKg,
      closeTo(originalW1Weight, 0.01),
    );

    // 2. Open One-Thumb Adjust sheet on Working Set 1 -> header shows 'Set 1' (not 'Set 3'), 'AI estimate' (no 'ML estimate'), and real completion confidence (not '50% confidence')
    final firstWorkingBtn =
        find.byKey(Key('set-weight-btn-$firstExId-${workingSets.first.setNumber}'));
    await tester.ensureVisible(firstWorkingBtn);
    await tester.pumpAndSettle();
    await tester.tap(firstWorkingBtn);
    await tester.pumpAndSettle();
    expect(find.textContaining('Set 1 ·'), findsOneWidget);
    expect(find.textContaining('AI estimate'), findsOneWidget);
    expect(find.textContaining('ML estimate'), findsNothing);
    expect(find.textContaining('50% confidence'), findsNothing);
    await tester.tap(find.byKey(const Key('save-set-btn')));
    await tester.pumpAndSettle();

    // Verify Dark theme at 360x800 renders cleanly with zero overflow
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(find.byKey(Key('warmup-badge-$firstExId-1')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Complete W1 warm-up set -> rest timer must start with short warm-up restSeconds
    final w1Check =
        find.byKey(Key('set-check-$firstExId-${firstWarmup.setNumber}'));
    await tester.ensureVisible(w1Check);
    await tester.pumpAndSettle();
    await tester.tap(w1Check);
    await tester.pump();

    expect(find.byKey(const Key('rest-timer-bar')), findsOneWidget);
    final timerText = tester.widget<Text>(
      find.byKey(const Key('rest-timer-display')),
    );
    expect(timerText.data, equals('$expectedMm:$expectedSs'));
    expect(expectedWarmupRest, lessThanOrEqualTo(90));
  });

  testWidgets(
      'Per-exercise AI toggle reverts uncompleted working sets to previous workout numbers, preserves weight when stepping reps in Prev mode, shows honest AI vs AI +5 badges, and guards Remove Set working-set floor in Light & Dark at 360x800',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.switchRoutine('routine_full_body');
    final dayA = store.activeRoutine.days.first;
    final now = DateTime.now();

    // Seed 2 clean 142 kg x 10 RPE 7.0 sessions for ex_leg_press so AI recommends 147 kg
    for (final daysAgo in [10, 3]) {
      final ts = now.subtract(Duration(days: daysAgo));
      await store.startWorkout(dayA);
      final legPressLog = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press');
      for (final s in legPressLog.sets.where((s) => !s.isWarmup)) {
        await store.updateActiveSet(
          exerciseId: 'ex_leg_press',
          setId: s.id,
          weightKg: 142.0,
          actualReps: 10,
          rpe: 7.0,
          completed: true,
        );
      }
      await store.finishActiveWorkout(completedAt: ts);
    }

    // Start Day A at baseline (142 kg held) -> card shows 'AI' badge, NOT 'AI +5'
    await store.startWorkout(dayA);
    await store.setThemeMode(AppThemeMode.light);
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    final legPressCard = find.byKey(const Key('exercise-card-ex_leg_press'));
    await tester.ensureVisible(legPressCard);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: legPressCard, matching: find.text('AI')),
      findsWidgets,
    );
    expect(
      find.descendant(of: legPressCard, matching: find.text('AI +5')),
      findsNothing,
    );

    // Apply progression (+5 kg -> 147 kg) -> card now honestly shows 'AI +5'
    await store.applyActiveDayAdjustments();
    await tester.pumpAndSettle();
    expect(
      store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press')
          .sets
          .firstWhere((s) => !s.isWarmup)
          .weightKg,
      147.0,
    );
    expect(
      find.descendant(of: legPressCard, matching: find.text('AI +5')),
      findsWidgets,
    );

    // Verify One-Thumb Adjust Sheet shows high completion confidence for 145 kg x 10
    final firstWorkingLegPress = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == 'ex_leg_press')
        .sets
        .firstWhere((s) => !s.isWarmup);
    final workingBtn = find.byKey(
      Key('set-weight-btn-ex_leg_press-${firstWorkingLegPress.setNumber}'),
    );
    await tester.ensureVisible(workingBtn);
    await tester.pumpAndSettle();
    await tester.tap(workingBtn);
    await tester.pumpAndSettle();
    final aiEstimateFinder = find.textContaining('AI estimate ·');
    expect(aiEstimateFinder, findsOneWidget);
    final aiEstimateText = tester.widget<Text>(aiEstimateFinder).data!;
    final pctMatch = RegExp(r'AI estimate · (\d+)% confidence')
        .firstMatch(aiEstimateText);
    expect(pctMatch, isNotNull);
    expect(int.parse(pctMatch!.group(1)!), greaterThanOrEqualTo(85));
    await tester.tap(find.byKey(const Key('save-set-btn')));
    await tester.pumpAndSettle();

    final toggleKey = const Key('toggle-exercise-ai-ex_leg_press');
    final toggleFinder = find.byKey(toggleKey);
    await tester.ensureVisible(toggleFinder);
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: toggleFinder, matching: find.text('AI On')),
      findsOneWidget,
    );

    // Toggle AI OFF for ex_leg_press -> immediately reverts uncompleted working sets to 142.0 kg
    await tester.tap(toggleFinder);
    await tester.pumpAndSettle();

    expect(
      store.activeSessionAiDisabledExerciseIds.contains('ex_leg_press'),
      isTrue,
    );
    expect(
      store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press')
          .sets
          .firstWhere((s) => !s.isWarmup)
          .weightKg,
      142.0,
    );
    expect(
      find.descendant(of: toggleFinder, matching: find.text('Prev')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Stepping reps while AI is Prev must NOT overwrite 142.0 kg with AI prediction
    await tester.ensureVisible(workingBtn);
    await tester.pumpAndSettle();
    await tester.tap(workingBtn);
    await tester.pumpAndSettle();
    expect(find.textContaining('AI off'), findsOneWidget);
    expect(find.textContaining('AI estimate'), findsNothing);
    await tester.tap(find.byKey(const Key('rep-preset-ex_leg_press-5')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-set-btn')));
    await tester.pumpAndSettle();
    expect(
      store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press')
          .sets
          .firstWhere((s) => !s.isWarmup)
          .weightKg,
      142.0,
    );

    // Verify Dark theme at 360x800 renders Prev pill cleanly with zero overflow
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: toggleFinder, matching: find.text('Prev')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Toggle AI back ON -> restores AI-adjusted 147 kg
    await tester.ensureVisible(toggleFinder);
    await tester.pumpAndSettle();
    await tester.tap(toggleFinder);
    await tester.pumpAndSettle();
    expect(
      store.activeSessionAiDisabledExerciseIds.contains('ex_leg_press'),
      isFalse,
    );
    expect(
      store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press')
          .sets
          .firstWhere((s) => !s.isWarmup)
          .weightKg,
      147.0,
    );
    expect(
      find.descendant(of: toggleFinder, matching: find.text('AI On')),
      findsOneWidget,
    );

    // Remove Set button hides once totalWorkingSets reaches 1 (never deletes the sole working set even when warm-ups exist)
    final removeLegPressBtn = find.byKey(const Key('remove-set-ex_leg_press'));
    while (store.activeSession!.exercises
            .firstWhere((e) => e.exerciseId == 'ex_leg_press')
            .totalWorkingSets >
        1) {
      if (removeLegPressBtn.evaluate().isEmpty) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, 350));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(removeLegPressBtn);
      await tester.pumpAndSettle();
      await tester.tap(removeLegPressBtn);
      await tester.pumpAndSettle();
    }
    expect(
      store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press')
          .totalWorkingSets,
      1,
    );
    expect(removeLegPressBtn, findsNothing);

    // Global AI Off -> pill reflects AI Off cleanly
    await store.setAiRecommendationsEnabled(false);
    await tester.pumpAndSettle();
    if (toggleFinder.evaluate().isEmpty) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 350));
      await tester.pumpAndSettle();
    }
    expect(
      find.descendant(of: toggleFinder, matching: find.text('AI Off')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Active workout: 1-tap delete warm-up W1, edit warm-up weight/reps in sheet, delete set in sheet, and remove exercise from today without altering saved routine at 360x800 Light & Dark',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    final day = store.activeRoutine.days.first;
    final savedRoutineExCount = day.exercises.length;
    await store.startWorkout(day);

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    final firstLog = store.activeSession!.exercises.first;
    final exId = firstLog.exerciseId;
    final warmups = firstLog.sets.where((s) => s.isWarmup).toList();
    expect(warmups, isNotEmpty);
    final w1 = warmups.first;

    // 1) Edit W1 weight & reps in _OneThumbAdjustSheet
    final w1Btn = find.byKey(Key('set-weight-btn-$exId-${w1.setNumber}'));
    await tester.ensureVisible(w1Btn);
    await tester.pumpAndSettle();
    await tester.tap(w1Btn);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('delete-set-in-sheet-btn')), findsOneWidget);
    expect(find.text('Remove Warm-up'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('edit-set-weight-input')),
      '45',
    );
    await tester.tap(find.byKey(Key('rep-inc-$exId')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-set-btn')));
    await tester.pumpAndSettle();

    final updatedW1 = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == exId)
        .sets
        .firstWhere((s) => s.id == w1.id);
    expect(updatedW1.weightKg, closeTo(45.0, 0.01));
    expect(updatedW1.targetReps, equals(w1.targetReps + 1));

    // 2) Delete W1 via 1-tap × button
    final initialSetCount = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == exId)
        .sets
        .length;
    final deleteW1Btn = find.byKey(Key('delete-warmup-$exId-${w1.id}'));
    await tester.ensureVisible(deleteW1Btn);
    await tester.pumpAndSettle();
    await tester.tap(deleteW1Btn);
    await tester.pumpAndSettle();

    final afterDeleteW1 = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == exId)
        .sets;
    expect(afterDeleteW1.length, equals(initialSetCount - 1));
    expect(afterDeleteW1.any((s) => s.id == w1.id), isFalse);

    // 3) Delete a working set from inside _OneThumbAdjustSheet
    final workingBefore = afterDeleteW1.where((s) => !s.isWarmup).toList();
    expect(workingBefore.length, greaterThan(1));
    final targetWorking = workingBefore.last;
    final workingBtn =
        find.byKey(Key('set-weight-btn-$exId-${targetWorking.setNumber}'));
    await tester.ensureVisible(workingBtn);
    await tester.pumpAndSettle();
    await tester.tap(workingBtn);
    await tester.pumpAndSettle();

    expect(find.text('Delete Set'), findsOneWidget);
    final deleteInSheetBtn = find.byKey(const Key('delete-set-in-sheet-btn'));
    await tester.ensureVisible(deleteInSheetBtn);
    await tester.pumpAndSettle();
    await tester.tap(deleteInSheetBtn);
    await tester.pumpAndSettle();

    final workingAfter = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == exId)
        .sets
        .where((s) => !s.isWarmup)
        .toList();
    expect(workingAfter.length, equals(workingBefore.length - 1));

    // Guard: removing the last remaining working set is a no-op
    while (store.activeSession!.exercises
            .firstWhere((e) => e.exerciseId == exId)
            .totalWorkingSets >
        1) {
      final lastW = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == exId)
          .sets
          .lastWhere((s) => !s.isWarmup);
      await store.removeSetFromActiveExercise(exId, lastW.id);
    }
    final loneWorking = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == exId)
        .sets
        .firstWhere((s) => !s.isWarmup);
    await store.removeSetFromActiveExercise(exId, loneWorking.id);
    expect(
      store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == exId)
          .totalWorkingSets,
      1,
    );

    // 4) Remove an untouched exercise from today's active workout without altering saved routine
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final secondExId = store.activeSession!.exercises[1].exerciseId;
    final removeSecondBtn =
        find.byKey(Key('remove-active-exercise-$secondExId'));
    await tester.scrollUntilVisible(
      removeSecondBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(removeSecondBtn);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('confirm-remove-active-exercise-dialog')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('confirm-remove-active-exercise-btn')));
    await tester.pumpAndSettle();

    expect(
      store.activeSession!.exercises.any((e) => e.exerciseId == secondExId),
      isFalse,
    );
    expect(store.activeRoutine.days.first.exercises.length, savedRoutineExCount);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Drag-to-reorder: holding drag icon animates collapse of ALL cards, shows contrast+shadow proxy, moves drop indicator line + dotted outline up & down, recovers on cancel, and expands back in Light & Dark at 360x800',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.switchRoutine('routine_full_body');
    await store.startWorkout(store.activeRoutine.days.first);

    // Ensure at least 7 exercises in the active workout
    final extraCandidates = store
        .searchExercises(query: '')
        .where(
          (e) => !store.activeSession!.exercises
              .any((l) => l.exerciseId == e.id),
        )
        .toList();
    for (var i = 0;
        store.activeSession!.exercises.length < 7 && i < extraCandidates.length;
        i++) {
      await store.addExerciseToActiveSession(extraCandidates[i].id);
    }
    expect(store.activeSession!.exercises.length, greaterThanOrEqualTo(7));

    await store.setThemeMode(AppThemeMode.light);
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    final firstExId = store.activeSession!.exercises[0].exerciseId;
    final secondExId = store.activeSession!.exercises[1].exerciseId;
    final secondSetNum = store.activeSession!.exercises[1].sets.first.setNumber;

    // Scroll to the second exercise's drag handle so both the first card (above)
    // and second card's drag handle are mounted simultaneously in the viewport.
    final secondHandle = find.byKey(Key('drag-handle-$secondExId'));
    await tester.scrollUntilVisible(
      secondHandle,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(secondHandle);
    await tester.pumpAndSettle();

    expect(find.byKey(Key('set-row-$secondExId-$secondSetNum')), findsOneWidget);
    expect(find.byKey(Key('compact-drag-card-$secondExId')), findsNothing);
    expect(find.byKey(const Key('drag-drop-indicator-line')), findsNothing);
    expect(find.byKey(const Key('drag-drop-dotted-outline')), findsNothing);

    final firstCardFinder =
        find.byKey(ValueKey('active-ex-$firstExId'), skipOffstage: false);
    final expandedFirstHeight = tester.getSize(firstCardFinder).height;
    expect(expandedFirstHeight, greaterThan(150.0));

    // Tap and hold on the 2nd card's drag icon to enter drag mode
    final handleCenter = tester.getCenter(secondHandle);
    final gesture = await tester.startGesture(handleCenter);
    // 505ms triggers kLongPressTimeout (500ms); 60ms later AnimatedSize is mid-collapse
    await tester.pump(const Duration(milliseconds: 505));
    await tester.pump(const Duration(milliseconds: 60));

    final midCollapseHeight = tester.getSize(firstCardFinder).height;
    expect(midCollapseHeight, greaterThan(68.0));
    expect(midCollapseHeight, lessThan(expandedFirstHeight - 10.0));

    // Finish the 180ms collapse animation
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump(const Duration(milliseconds: 50));
    final collapsedFirstHeight = tester.getSize(firstCardFinder).height;
    expect(collapsedFirstHeight, lessThanOrEqualTo(68.0));

    // ALL cards (including dragged proxy) are collapsed into thin compact rows, hiding set rows
    final thirdExId = store.activeSession!.exercises[2].exerciseId;
    expect(
      find.byKey(Key('compact-drag-card-$firstExId'), skipOffstage: false),
      findsOneWidget,
    );
    expect(find.byKey(Key('compact-drag-card-$secondExId')), findsOneWidget);
    expect(find.byKey(Key('compact-drag-card-$thirdExId')), findsOneWidget);
    expect(find.byKey(Key('set-row-$secondExId-$secondSetNum')), findsNothing);

    // Assert dragged proxy styling in Light mode: 56dp height, #FFF4EC contrast surface, #FF4F00 border, shadow
    final lightProxyContainer = tester.widget<Container>(
      find.byKey(Key('compact-drag-card-$secondExId')),
    );
    expect(
      tester.getSize(find.byKey(Key('compact-drag-card-$secondExId'))).height,
      56.0,
    );
    final lightProxyDeco = lightProxyContainer.decoration! as BoxDecoration;
    expect(lightProxyDeco.color, const Color(0xFFFFF4EC));
    expect(
      (lightProxyDeco.border! as Border).top.color,
      const Color(0xFFFF4F00),
    );
    expect(find.byType(DraggedCardProxyShell), findsOneWidget);
    final shadowBox = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(DraggedCardProxyShell),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect((shadowBox.decoration as BoxDecoration).boxShadow, isNotEmpty);

    // Live drop indicator line AND dotted border outline are visible
    final indicatorFinder = find.byKey(const Key('drag-drop-indicator-line'));
    expect(indicatorFinder, findsOneWidget);
    expect(find.byKey(const Key('drag-drop-dotted-outline')), findsOneWidget);
    expect(tester.takeException(), isNull);

    final indicatorYStart = tester.getTopLeft(indicatorFinder).dy;

    // Drag downward past the 3rd & 4th compact cards -> indicator moves down
    await gesture.moveBy(const Offset(0, 70));
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.moveBy(const Offset(0, 80));
    await tester.pump(const Duration(milliseconds: 60));

    expect(indicatorFinder, findsOneWidget);
    expect(find.byKey(const Key('drag-drop-dotted-outline')), findsOneWidget);
    final indicatorYDown = tester.getTopLeft(indicatorFinder).dy;
    expect(indicatorYDown, greaterThan(indicatorYStart + 30.0));

    // Drag back up one slot -> indicator moves back up
    await gesture.moveBy(const Offset(0, -95));
    await tester.pump(const Duration(milliseconds: 60));
    final indicatorYUp = tester.getTopLeft(indicatorFinder).dy;
    expect(indicatorYUp, lessThan(indicatorYDown - 20.0));

    // Release -> animates expand-back (intermediate height at 60ms), locks into new position, clears drop indicators
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final midExpandHeight = tester.getSize(firstCardFinder).height;
    expect(midExpandHeight, greaterThan(68.0));
    expect(midExpandHeight, lessThan(expandedFirstHeight - 10.0));

    await tester.pumpAndSettle();

    final newIdx = store.activeSession!.exercises
        .indexWhere((e) => e.exerciseId == secondExId);
    expect(newIdx, greaterThan(1));
    expect(find.byKey(const Key('drag-drop-indicator-line')), findsNothing);
    expect(find.byKey(const Key('drag-drop-dotted-outline')), findsNothing);
    expect(find.byKey(Key('compact-drag-card-$secondExId')), findsNothing);
    expect(
      find.byKey(Key('set-row-$secondExId-$secondSetNum'), skipOffstage: false),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Verify gesture.cancel() cleanly recovers: expands all cards back, clears indicators, preserves order
    final orderBeforeCancel =
        store.activeSession!.exercises.map((e) => e.exerciseId).toList();
    final cancelTargetId = orderBeforeCancel.first;
    final cancelHandle = find.byKey(Key('drag-handle-$cancelTargetId'));
    await tester.ensureVisible(cancelHandle);
    await tester.pumpAndSettle();
    final cancelGesture =
        await tester.startGesture(tester.getCenter(cancelHandle));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 220));
    await cancelGesture.moveBy(const Offset(0, 90));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const Key('drag-drop-dotted-outline')), findsOneWidget);

    await cancelGesture.cancel();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('drag-drop-dotted-outline')), findsNothing);
    expect(find.byKey(const Key('drag-drop-indicator-line')), findsNothing);
    expect(find.byKey(Key('compact-drag-card-$cancelTargetId')), findsNothing);
    expect(
      store.activeSession!.exercises.map((e) => e.exerciseId).toList(),
      equals(orderBeforeCancel),
    );
    expect(tester.takeException(), isNull);

    // Verify Dark theme drag mode renders #282722 contrast proxy cleanly with zero overflow
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    final darkFirstId = store.activeSession!.exercises.first.exerciseId;
    final darkHandle = find.byKey(Key('drag-handle-$darkFirstId'));
    await tester.ensureVisible(darkHandle);
    await tester.pumpAndSettle();
    final darkGesture = await tester.startGesture(tester.getCenter(darkHandle));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 220));
    final darkProxyContainer = tester.widget<Container>(
      find.byKey(Key('compact-drag-card-$darkFirstId')),
    );
    final darkProxyDeco = darkProxyContainer.decoration! as BoxDecoration;
    expect(darkProxyDeco.color, const Color(0xFF282722));
    expect((darkProxyDeco.border! as Border).top.color, const Color(0xFFFF4F00));
    expect(find.byKey(const Key('drag-drop-indicator-line')), findsOneWidget);
    expect(find.byKey(const Key('drag-drop-dotted-outline')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await darkGesture.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('drag-drop-dotted-outline')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Routine Edit Training Day sheet supports collapsible drag-to-reorder with dotted drop outline & indicator line at 360x800',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // Navigate to Routines tab
    await tester.tap(find.text('Routines').last);
    await tester.pumpAndSettle();

    // Expand active routine card and open Edit on the first training day
    final activeRoutine = store.activeRoutine;
    final firstDay = activeRoutine.days.first;
    expect(firstDay.exercises.length, greaterThanOrEqualTo(3));
    final firstExId = firstDay.exercises[0].exerciseId;

    await tester.tap(find.text(activeRoutine.name));
    await tester.pumpAndSettle();

    final editDayBtn = find.byTooltip('Edit training day ${firstDay.name}');
    await tester.ensureVisible(editDayBtn);
    await tester.pumpAndSettle();
    await tester.tap(editDayBtn);
    await tester.pumpAndSettle();

    // Scroll so both the 1st and 2nd routine exercise handles are cleanly visible
    final routineHandle = find.byKey(Key('routine-drag-handle-$firstExId'));
    final secondRoutineHandle =
        find.byKey(Key('routine-drag-handle-${firstDay.exercises[1].exerciseId}'));
    final sheetScrollable = find
        .descendant(
          of: find.byType(CustomScrollView).last,
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      secondRoutineHandle,
      200,
      scrollable: sheetScrollable,
    );
    await tester.ensureVisible(secondRoutineHandle);
    await tester.ensureVisible(routineHandle);
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(tester.getCenter(routineHandle));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 220));

    // All routine exercise cards collapse, drop indicator line + dotted outline appear
    expect(find.byKey(Key('compact-routine-ex-$firstExId')), findsOneWidget);
    expect(find.byKey(const Key('drag-drop-indicator-line')), findsOneWidget);
    expect(find.byKey(const Key('drag-drop-dotted-outline')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Drag down directly past the 2nd collapsed exercise's midpoint and release
    final secondCompactFinder = find.byKey(
      Key('compact-routine-ex-${firstDay.exercises[1].exerciseId}'),
    );
    expect(secondCompactFinder, findsOneWidget);
    final secondCompactCenter = tester.getCenter(secondCompactFinder);
    await gesture.moveTo(secondCompactCenter + const Offset(0, 30));
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.up();
    await tester.pumpAndSettle();

    // Cards expand back, drop indicators clear
    expect(find.byKey(const Key('drag-drop-indicator-line')), findsNothing);
    expect(find.byKey(const Key('drag-drop-dotted-outline')), findsNothing);
    expect(find.byKey(Key('compact-routine-ex-$firstExId')), findsNothing);

    // Save training day and verify new order persisted
    await tester.tap(find.byKey(const Key('save-day-btn')));
    await tester.pumpAndSettle();
    final updatedDay =
        store.activeRoutine.days.firstWhere((d) => d.id == firstDay.id);
    expect(updatedDay.exercises.first.exerciseId, isNot(firstExId));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Drag-to-reorder edge auto-scroll scrolls CustomScrollView automatically near bottom and top edges on a 9-lift workout at 360x800',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.switchRoutine('routine_full_body');
    await store.startWorkout(store.activeRoutine.days.first);

    // Populate 10 exercises so even collapsed (10 x 64px + banners + cardio) exceeds the 360x800 viewport
    final extraCandidates = store
        .searchExercises(query: '')
        .where(
          (e) => !store.activeSession!.exercises
              .any((l) => l.exerciseId == e.id),
        )
        .toList();
    for (var i = 0;
        store.activeSession!.exercises.length < 10 &&
            i < extraCandidates.length;
        i++) {
      await store.addExerciseToActiveSession(extraCandidates[i].id);
    }
    expect(store.activeSession!.exercises.length, 10);

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    final scrollViewFinder = find.byKey(const Key('active-workout-scroll-view'));
    expect(scrollViewFinder, findsOneWidget);
    final customScrollView = tester.widget<CustomScrollView>(scrollViewFinder);
    final scrollCtrl = customScrollView.controller!;

    // 1. Hold first exercise drag handle and drag near the bottom edge -> auto-scrolls downward
    final firstExId = store.activeSession!.exercises.first.exerciseId;
    final firstHandle = find.byKey(Key('drag-handle-$firstExId'));
    await tester.ensureVisible(firstHandle);
    await tester.pumpAndSettle();

    final scrollViewRect = tester.getRect(scrollViewFinder);
    final startPos = tester.getCenter(firstHandle);
    final downGesture = await tester.startGesture(startPos);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 220));

    final offsetBeforeDownAutoScroll = scrollCtrl.offset;
    // Move pointer into the bottom edge auto-scroll zone
    await downGesture.moveTo(
      Offset(startPos.dx, scrollViewRect.bottom - 12),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(
      scrollCtrl.offset,
      greaterThan(offsetBeforeDownAutoScroll + 40),
    );
    await downGesture.up();
    await tester.pumpAndSettle();

    // First exercise should have moved significantly down the list
    final movedDownIdx = store.activeSession!.exercises
        .indexWhere((e) => e.exerciseId == firstExId);
    expect(movedDownIdx, greaterThan(3));

    // 2. Scroll to bottom, hold last exercise drag handle, and drag near top edge -> auto-scrolls upward
    final lastExId = store.activeSession!.exercises.last.exerciseId;
    final lastHandle = find.byKey(Key('drag-handle-$lastExId'));
    await tester.scrollUntilVisible(
      lastHandle,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(lastHandle);
    await tester.pumpAndSettle();

    final lastStartPos = tester.getCenter(lastHandle);
    final upGesture = await tester.startGesture(lastStartPos);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('drag-drop-dotted-outline')), findsOneWidget);

    final offsetBeforeUpAutoScroll = scrollCtrl.offset;
    expect(offsetBeforeUpAutoScroll, greaterThan(40));
    // Move pointer into the top edge auto-scroll zone
    await upGesture.moveTo(
      Offset(lastStartPos.dx, scrollViewRect.top + 12),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(
      scrollCtrl.offset,
      lessThan(offsetBeforeUpAutoScroll - 40),
    );
    await upGesture.up();
    await tester.pumpAndSettle();

    final movedUpIdx = store.activeSession!.exercises
        .indexWhere((e) => e.exerciseId == lastExId);
    expect(movedUpIdx, lessThan(store.activeSession!.exercises.length - 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Full Body A (8 exercises) at 360x800: single continuous drag moves index 7->0 and 0->7, and middle-item (index 3) hold+jitter release preserves order',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.switchRoutine('routine_full_body');
    await store.startWorkout(store.activeRoutine.days.first);
    expect(store.activeSession!.exercises.length, 8);

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    final scrollViewFinder = find.byKey(const Key('active-workout-scroll-view'));
    final scrollViewRect = tester.getRect(scrollViewFinder);

    // 1. Middle-item (index 3) hold + 2px micro-jitter + release preserves index 3
    final middleExId = store.activeSession!.exercises[3].exerciseId;
    final middleHandle = find.byKey(Key('drag-handle-$middleExId'));
    await tester.scrollUntilVisible(
      middleHandle,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(middleHandle);
    await tester.pumpAndSettle();

    final middleGesture =
        await tester.startGesture(tester.getCenter(middleHandle));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 220));
    await middleGesture.moveBy(const Offset(0, 2));
    await tester.pump(const Duration(milliseconds: 50));
    await middleGesture.up();
    await tester.pumpAndSettle();
    expect(
      store.activeSession!.exercises
          .indexWhere((e) => e.exerciseId == middleExId),
      3,
    );

    // 2. Single continuous drag moves bottom exercise (index 7) all the way to index 0
    final bottomExId = store.activeSession!.exercises[7].exerciseId;
    final bottomHandle = find.byKey(Key('drag-handle-$bottomExId'));
    await tester.scrollUntilVisible(
      bottomHandle,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(bottomHandle);
    await tester.pumpAndSettle();

    final bottomStart = tester.getCenter(bottomHandle);
    final toTopGesture = await tester.startGesture(bottomStart);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 220));
    await toTopGesture.moveTo(Offset(bottomStart.dx, scrollViewRect.top + 10));
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    await toTopGesture.up();
    await tester.pumpAndSettle();
    expect(
      store.activeSession!.exercises
          .indexWhere((e) => e.exerciseId == bottomExId),
      0,
    );

    // 3. Single continuous drag moves top exercise (index 0) all the way to index 7
    final topExId = store.activeSession!.exercises[0].exerciseId;
    final topHandle = find.byKey(Key('drag-handle-$topExId'));
    await tester.ensureVisible(topHandle);
    await tester.pumpAndSettle();

    final topStart = tester.getCenter(topHandle);
    final toBottomGesture = await tester.startGesture(topStart);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 220));
    await toBottomGesture
        .moveTo(Offset(topStart.dx, scrollViewRect.bottom - 10));
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    await toBottomGesture.up();
    await tester.pumpAndSettle();
    expect(
      store.activeSession!.exercises
          .indexWhere((e) => e.exerciseId == topExId),
      7,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Active workout displays per-set RIR & sequential fatigue back-off chips when AI is on, reverts cleanly when AI is toggled off, in Light & Dark at 360x800 & 390x844',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    // Create a custom day with chest overlap + 5 sets & 45s short rest to trigger sequential fatigue back-off
    const shortRestDay = TrainingDayTemplate(
      id: 'day_fatigue_test',
      name: 'Short-Rest Push',
      focus: 'Chest & Shoulders',
      exercises: [
        TrainingDayExercise(
          exerciseId: 'ex_barbell_bench_press',
          targetSets: 3,
          targetReps: 8,
          restSeconds: 90,
        ),
        TrainingDayExercise(
          exerciseId: 'ex_incline_db_press',
          targetSets: 5,
          targetReps: 12,
          restSeconds: 45,
        ),
        TrainingDayExercise(
          exerciseId: 'ex_cable_lateral_raise',
          targetSets: 3,
          targetReps: 12,
          restSeconds: 60,
        ),
      ],
    );

    await store.startWorkout(shortRestDay);
    await store.setThemeMode(AppThemeMode.light);
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    final benchLog = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == 'ex_barbell_bench_press');
    final benchWorking = benchLog.sets.where((s) => !s.isWarmup).toList();
    expect(benchWorking.length, 3);

    // Every working set on barbell compound should show '1–2 RIR'
    for (final s in benchWorking) {
      final rirKey = Key('set-rir-ex_barbell_bench_press-${s.setNumber}');
      expect(find.byKey(rirKey), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(rirKey), matching: find.text('1–2 RIR')),
        findsOneWidget,
      );
    }

    // Second chest press (5 sets, 45s rest, chest overlap) triggers sequential fatigue back-off chip
    final dbLog = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == 'ex_incline_db_press');
    final dbWorking = dbLog.sets.where((s) => !s.isWarmup).toList();
    final seqTargets = store.activeSessionSetTargets['ex_incline_db_press']!;
    final backoffTarget = seqTargets.firstWhere((t) => t.isBackoffForRepRange);
    final backoffSet = dbWorking[backoffTarget.setIndex];
    final backoffFinder = find.byKey(
      Key('set-fatigue-backoff-ex_incline_db_press-${backoffSet.setNumber}'),
    );
    await tester.scrollUntilVisible(
      backoffFinder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(backoffFinder, findsOneWidget);
    expect(find.textContaining('Fatigue −'), findsWidgets);
    expect(tester.takeException(), isNull);

    // Check isolation exercise shows '0–1 RIR'
    final latCard = find.byKey(const Key('exercise-card-ex_cable_lateral_raise'));
    await tester.scrollUntilVisible(
      latCard,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: latCard, matching: find.text('0–1 RIR')),
      findsWidgets,
    );
    expect(tester.takeException(), isNull);

    // Verify Dark theme at 360x800 and 390x844 with zero overflow
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Toggle AI OFF for incline DB press -> RIR/Fatigue chips disappear AND targets revert to previous workout numbers
    final prevDb = store.previousWorkoutNumbersFor(
      'ex_incline_db_press',
      fallbackReps: 12,
    );
    final toggleDb =
        find.byKey(const Key('toggle-exercise-ai-ex_incline_db_press'));
    await tester.scrollUntilVisible(
      toggleDb,
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(toggleDb);
    await tester.pumpAndSettle();

    expect(
      find.byKey(Key('set-rir-ex_incline_db_press-${dbWorking.first.setNumber}')),
      findsNothing,
    );
    expect(backoffFinder, findsNothing);
    final revertedDbWorking = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == 'ex_incline_db_press')
        .sets
        .where((s) => !s.isWarmup)
        .toList();
    for (final s in revertedDbWorking) {
      expect(s.weightKg, prevDb.weightKg);
      expect(s.targetReps, prevDb.reps);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Active workout weight +/- steppers use real equipment increments (5 kg leg press, 2/2.5 kg dumbbell rack 8<->10<->12.5, 1.25 kg isolation cable, 0<->2.5 kg weighted dip, disabled floor)',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    const equipDay = TrainingDayTemplate(
      id: 'day_equip_step_test',
      name: 'Equipment Increments',
      focus: 'Full Body',
      exercises: [
        TrainingDayExercise(
          exerciseId: 'ex_leg_press',
          targetSets: 2,
          targetReps: 10,
        ),
        TrainingDayExercise(
          exerciseId: 'ex_incline_db_press',
          targetSets: 2,
          targetReps: 10,
        ),
        TrainingDayExercise(
          exerciseId: 'ex_cable_lateral_raise',
          targetSets: 2,
          targetReps: 12,
        ),
        TrainingDayExercise(
          exerciseId: 'ex_weighted_dip',
          targetSets: 2,
          targetReps: 10,
        ),
      ],
    );

    await store.startWorkout(equipDay);
    // Set deterministic starting weights on first working set of each exercise
    final lpSet = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == 'ex_leg_press')
        .sets
        .firstWhere((s) => !s.isWarmup);
    await store.updateActiveSet(
      exerciseId: 'ex_leg_press',
      setId: lpSet.id,
      weightKg: 142.0,
    );
    final dbSet = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == 'ex_incline_db_press')
        .sets
        .firstWhere((s) => !s.isWarmup);
    await store.updateActiveSet(
      exerciseId: 'ex_incline_db_press',
      setId: dbSet.id,
      weightKg: 10.0,
    );
    final cabSet = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == 'ex_cable_lateral_raise')
        .sets
        .firstWhere((s) => !s.isWarmup);
    await store.updateActiveSet(
      exerciseId: 'ex_cable_lateral_raise',
      setId: cabSet.id,
      weightKg: 1.25,
    );
    final dipSet = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == 'ex_weighted_dip')
        .sets
        .firstWhere((s) => !s.isWarmup);
    await store.updateActiveSet(
      exerciseId: 'ex_weighted_dip',
      setId: dipSet.id,
      weightKg: 0.0,
    );

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // 1. Heavy machine (ex_leg_press): steps by +/- 5 kg (142 -> 147 on 47 kg sled)
    final lpBtn = find.byKey(Key('set-weight-btn-ex_leg_press-${lpSet.setNumber}'));
    await tester.scrollUntilVisible(
      lpBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(lpBtn);
    await tester.pumpAndSettle();

    expect(find.text('-5'), findsOneWidget);
    expect(find.text('+5'), findsOneWidget);
    await tester.tap(find.byKey(const Key('weight-step-up-ex_leg_press')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('edit-set-weight-input')))
          .controller!
          .text,
      '147',
    );
    await tester.tap(find.byKey(const Key('save-set-btn')));
    await tester.pumpAndSettle();

    // 2. Commercial dumbbell (ex_incline_db_press) at 10 kg:
    //    down steps -2 to 8 kg (NEVER 7.5!), up from 8 steps +2 to 10, up from 10 steps +2.5 to 12.5
    final dbBtn = find.byKey(
      Key('set-weight-btn-ex_incline_db_press-${dbSet.setNumber}'),
    );
    await tester.scrollUntilVisible(
      dbBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(dbBtn);
    await tester.pumpAndSettle();

    expect(find.text('-2'), findsOneWidget);
    expect(find.text('+2.5'), findsOneWidget);
    await tester.tap(find.byKey(const Key('weight-step-down-ex_incline_db_press')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('edit-set-weight-input')))
          .controller!
          .text,
      '8',
    );
    await tester.tap(find.byKey(const Key('weight-step-up-ex_incline_db_press')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('edit-set-weight-input')))
          .controller!
          .text,
      '10',
    );
    await tester.tap(find.byKey(const Key('weight-step-up-ex_incline_db_press')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('edit-set-weight-input')))
          .controller!
          .text,
      '12.5',
    );
    await tester.tap(find.byKey(const Key('save-set-btn')));
    await tester.pumpAndSettle();

    // 3. Isolation cable (ex_cable_lateral_raise) at 1.25 kg floor:
    //    '-' is disabled at floor (onTap == null), '+' steps +1.25 to 2.5
    final cabBtn = find.byKey(
      Key('set-weight-btn-ex_cable_lateral_raise-${cabSet.setNumber}'),
    );
    await tester.scrollUntilVisible(
      cabBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(cabBtn);
    await tester.pumpAndSettle();

    expect(find.text('-1.25'), findsOneWidget);
    expect(find.text('+1.25'), findsOneWidget);
    final cabDownInk = tester.widget<InkWell>(
      find.descendant(
        of: find.byKey(const Key('weight-step-down-ex_cable_lateral_raise')),
        matching: find.byType(InkWell),
      ),
    );
    expect(cabDownInk.onTap, isNull);
    await tester.tap(
      find.byKey(const Key('weight-step-up-ex_cable_lateral_raise')),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('edit-set-weight-input')))
          .controller!
          .text,
      '2.5',
    );
    // Enter 10 kg -> step +1.25 -> save 11.25 kg -> card displays exact '11.25 kg × 12' (never '11.3 kg')
    await tester.enterText(
      find.byKey(const Key('edit-set-weight-input')),
      '10',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('weight-step-up-ex_cable_lateral_raise')),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('edit-set-weight-input')))
          .controller!
          .text,
      '11.25',
    );
    await tester.tap(find.byKey(const Key('save-set-btn')));
    await tester.pumpAndSettle();

    expect(find.text('11.25 kg × 12'), findsOneWidget);
    expect(find.textContaining('11.3 kg'), findsNothing);

    // Re-open sheet -> preserves exact '11.25' and '-1.25' / '+1.25' steppers
    await tester.tap(cabBtn);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('edit-set-weight-input')))
          .controller!
          .text,
      '11.25',
    );
    expect(find.text('-1.25'), findsOneWidget);
    expect(find.text('+1.25'), findsOneWidget);
    await tester.tap(find.byKey(const Key('save-set-btn')));
    await tester.pumpAndSettle();

    // 4. Weighted dip (ex_weighted_dip) at 0 kg: '-' disabled, '+' -> 2.5, '-' -> 0
    final dipBtn = find.byKey(
      Key('set-weight-btn-ex_weighted_dip-${dipSet.setNumber}'),
    );
    await tester.scrollUntilVisible(
      dipBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(dipBtn);
    await tester.pumpAndSettle();

    final dipDownAtZero = tester.widget<InkWell>(
      find.descendant(
        of: find.byKey(const Key('weight-step-down-ex_weighted_dip')),
        matching: find.byType(InkWell),
      ),
    );
    expect(dipDownAtZero.onTap, isNull);
    await tester.tap(find.byKey(const Key('weight-step-up-ex_weighted_dip')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('edit-set-weight-input')))
          .controller!
          .text,
      '2.5',
    );
    await tester.tap(find.byKey(const Key('weight-step-down-ex_weighted_dip')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('edit-set-weight-input')))
          .controller!
          .text,
      '0',
    );
    await tester.tap(find.byKey(const Key('save-set-btn')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'FitNotes un-snapped 6.35 kg history emits clean snapped AI -1.25 delta badge on 5 kg back-off (never AI -1.35)',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    const cableDay = TrainingDayTemplate(
      id: 'day_fitnotes_cable_delta',
      name: 'Shoulders Isolation',
      focus: 'Shoulders',
      exercises: [
        TrainingDayExercise(
          exerciseId: 'ex_cable_lateral_raise',
          targetSets: 4,
          targetReps: 12,
          restSeconds: 45,
        ),
      ],
    );

    // Seed an un-snapped FitNotes lb->kg session (14 lb = 6.35 kg) for ex_cable_lateral_raise
    final now = DateTime.now();
    await store.startWorkout(cableDay, now: now.subtract(const Duration(days: 3)));
    final priorLog = store.activeSession!.exercises.first;
    for (final s in priorLog.sets.where((s) => !s.isWarmup)) {
      await store.updateActiveSet(
        exerciseId: 'ex_cable_lateral_raise',
        setId: s.id,
        weightKg: 6.35,
        actualReps: 12,
        rpe: 8.5,
        completed: true,
      );
    }
    await store.finishActiveWorkout(
      completedAt: now.subtract(const Duration(days: 3)),
    );

    // Start today's session -> Set 1 snaps to 6.25 kg, later fatigue back-off steps -1.25 kg to 5 kg
    await store.startWorkout(cableDay, now: now);
    final todayWorking = store.activeSession!.exercises.first.sets
        .where((s) => !s.isWarmup)
        .toList();
    // Ensure a 5.0 kg back-off set is present for deterministic badge verification
    await store.updateActiveSet(
      exerciseId: 'ex_cable_lateral_raise',
      setId: todayWorking.last.id,
      weightKg: 5.0,
    );

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    expect(find.text('AI -1.25'), findsWidgets);
    expect(find.text('AI -1.35'), findsNothing);
    expect(find.textContaining('6.35'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}





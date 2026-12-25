import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/app.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';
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

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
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

    // Seed 2 clean recent 4x10 @ 140kg RPE 7.5 sessions for ex_leg_press within 90d
    for (final daysAgo in [10, 3]) {
      final ts = now.subtract(Duration(days: daysAgo));
      await store.startWorkout(dayA);
      final legPressLog = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press');
      for (final s in legPressLog.sets.where((s) => !s.isWarmup)) {
        await store.updateActiveSet(
          exerciseId: 'ex_leg_press',
          setId: s.id,
          weightKg: 140.0,
          actualReps: 10,
          rpe: 7.5,
          completed: true,
        );
      }
      await store.finishActiveWorkout(completedAt: ts);
    }

    // Start Day A -> Readiness Card should recommend ex_leg_press 140 -> 142.5 kg
    await store.startWorkout(dayA);
    expect(store.activeDayAdjustmentPlan, isNotNull);
    expect(store.activeDayAdjustmentPlan!.hasRecommendedChanges, isTrue);
    expect(
      store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press')
          .sets
          .firstWhere((s) => !s.isWarmup)
          .weightKg,
      140.0,
    );

    await store.setThemeMode(AppThemeMode.light);
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('coach-day-adjustments-card')), findsOneWidget);
    expect(find.byKey(const Key('coach-day-consistent-banner')), findsNothing);
    expect(find.text('3×10 @ 140 kg'), findsOneWidget);
    expect(find.text('3×10 @ 142.5 kg'), findsOneWidget);
    expect(find.textContaining('kept unchanged for measurable progress'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Switch to Dark theme -> zero overflow
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('coach-day-adjustments-card')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tap Keep Same -> card dismisses, baseline 140 kg preserved
    await tester.tap(find.byKey(const Key('dismiss-day-adjustments-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('coach-day-adjustments-card')), findsNothing);
    expect(
      store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press')
          .sets
          .firstWhere((s) => !s.isWarmup)
          .weightKg,
      140.0,
    );

    // Restart Day A -> tap Apply Adjustments -> working sets update to 142.5 kg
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
      142.5,
    );

    // Restart Day A, complete all ex_leg_press working sets at baseline 140 kg, then tap Apply Adjustments
    // -> card dismisses cleanly with feedback and completed sets remain untouched
    await store.cancelActiveWorkout();
    await store.startWorkout(dayA);
    final completedLog = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == 'ex_leg_press');
    for (final s in completedLog.sets.where((s) => !s.isWarmup)) {
      await store.updateActiveSet(
        exerciseId: 'ex_leg_press',
        setId: s.id,
        weightKg: 140.0,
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
          .every((s) => s.completed && s.weightKg == 140.0),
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
      'Per-exercise AI toggle reverts uncompleted working sets to previous workout numbers, preserves weight when stepping reps in Prev mode, shows honest AI vs AI +2.5 badges, and guards Remove Set working-set floor in Light & Dark at 360x800',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.switchRoutine('routine_full_body');
    final dayA = store.activeRoutine.days.first;
    final now = DateTime.now();

    // Seed 2 clean 140 kg x 10 RPE 7.5 sessions for ex_leg_press so AI recommends 142.5 kg
    for (final daysAgo in [10, 3]) {
      final ts = now.subtract(Duration(days: daysAgo));
      await store.startWorkout(dayA);
      final legPressLog = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press');
      for (final s in legPressLog.sets.where((s) => !s.isWarmup)) {
        await store.updateActiveSet(
          exerciseId: 'ex_leg_press',
          setId: s.id,
          weightKg: 140.0,
          actualReps: 10,
          rpe: 7.5,
          completed: true,
        );
      }
      await store.finishActiveWorkout(completedAt: ts);
    }

    // Start Day A at baseline (140 kg held) -> card shows 'AI' badge, NOT 'AI +2.5'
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
      find.descendant(of: legPressCard, matching: find.text('AI +2.5')),
      findsNothing,
    );

    // Apply progression (+2.5 kg -> 142.5 kg) -> card now honestly shows 'AI +2.5'
    await store.applyActiveDayAdjustments();
    await tester.pumpAndSettle();
    expect(
      store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press')
          .sets
          .firstWhere((s) => !s.isWarmup)
          .weightKg,
      142.5,
    );
    expect(
      find.descendant(of: legPressCard, matching: find.text('AI +2.5')),
      findsWidgets,
    );

    // Verify One-Thumb Adjust Sheet shows >=90% completion confidence for 142.5 kg x 10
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
    expect(int.parse(pctMatch!.group(1)!), greaterThanOrEqualTo(90));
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

    // Toggle AI OFF for ex_leg_press -> immediately reverts uncompleted working sets to 140.0 kg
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
      140.0,
    );
    expect(
      find.descendant(of: toggleFinder, matching: find.text('Prev')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Stepping reps while AI is Prev must NOT overwrite 140.0 kg with AI prediction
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
      140.0,
    );

    // Verify Dark theme at 360x800 renders Prev pill cleanly with zero overflow
    await store.setThemeMode(AppThemeMode.dark);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: toggleFinder, matching: find.text('Prev')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // Toggle AI back ON -> restores AI-adjusted 142.5 kg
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
      142.5,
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
        await tester.drag(find.byType(ListView).first, const Offset(0, 350));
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
      await tester.drag(find.byType(ListView).first, const Offset(0, 350));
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
      store.activeSession!.exercises.any((e) => e.exerciseId == secondExId),
      isFalse,
    );
    expect(store.activeRoutine.days.first.exercises.length, savedRoutineExCount);
    expect(tester.takeException(), isNull);
  });
}




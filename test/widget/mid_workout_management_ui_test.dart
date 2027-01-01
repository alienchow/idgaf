import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/app.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/screens/train_screen.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';
import 'package:ironiq_gym_app/theme/ironiq_theme.dart';
import 'package:ironiq_gym_app/widgets/store_scope.dart';
import 'package:material_ui/material_ui.dart';

Future<GymStore> _createSeededStore() async {
  final store = GymStore(storage: InMemoryStorage());
  await store.init(now: DateTime(2026, 3, 28, 10, 0));
  return store;
}

void main() {
  testWidgets(
      'Mid-workout remove exercise always shows confirmation dialog, Cancel keeps exercise, Remove shows Undo SnackBar that restores exact index & completed sets, and last-exercise guard hides remove button',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await _createSeededStore();
    await store.startWorkout(store.activeRoutine.days.first);
    expect(store.activeSession!.exercises.length, greaterThanOrEqualTo(3));

    final targetIndex = 1;
    final targetExId = store.activeSession!.exercises[targetIndex].exerciseId;
    final targetEx = store.exerciseById(targetExId)!;
    final firstWorkingSet = store.activeSession!.exercises[targetIndex].sets
        .firstWhere((s) => !s.isWarmup);
    await store.updateActiveSet(
      exerciseId: targetExId,
      setId: firstWorkingSet.id,
      completed: true,
    );
    expect(
      store.activeSession!.exercises[targetIndex].completedWorkingSets,
      1,
    );

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // 1. Tap remove button on exercise with 1 completed set -> confirmation dialog opens
    final removeBtn = find.byKey(Key('remove-active-exercise-$targetExId'));
    await tester.scrollUntilVisible(
      removeBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(removeBtn);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('confirm-remove-active-exercise-dialog')),
      findsOneWidget,
    );
    expect(find.textContaining(targetEx.name), findsWidgets);
    expect(find.textContaining('1 working set'), findsOneWidget);

    // 2. Tap Cancel -> exercise remains at index 1 with completed set intact
    await tester.tap(find.byKey(const Key('cancel-remove-active-exercise-btn')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('confirm-remove-active-exercise-dialog')),
      findsNothing,
    );
    expect(store.activeSession!.exercises[targetIndex].exerciseId, targetExId);
    expect(
      store.activeSession!.exercises[targetIndex].completedWorkingSets,
      1,
    );

    // 3. Tap remove again -> confirm Remove -> removed + Undo SnackBar appears
    await tester.tap(removeBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-remove-active-exercise-btn')));
    await tester.pumpAndSettle();

    expect(
      store.activeSession!.exercises.any((e) => e.exerciseId == targetExId),
      isFalse,
    );
    final undoBtn = find.byKey(const Key('undo-remove-active-exercise-btn'));
    expect(undoBtn, findsOneWidget);

    // 4. Tap Undo -> restores exact original index with completed set intact
    await tester.tap(undoBtn);
    await tester.pumpAndSettle();

    expect(store.activeSession!.exercises[targetIndex].exerciseId, targetExId);
    expect(
      store.activeSession!.exercises[targetIndex].completedWorkingSets,
      1,
    );

    // 5. Exercise with 0 completed sets ALSO requires confirmation
    final untouchedExId = store.activeSession!.exercises.last.exerciseId;
    final removeUntouchedBtn =
        find.byKey(Key('remove-active-exercise-$untouchedExId'));
    await tester.scrollUntilVisible(
      removeUntouchedBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(removeUntouchedBtn);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('confirm-remove-active-exercise-dialog')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('cancel-remove-active-exercise-btn')));
    await tester.pumpAndSettle();
    expect(
      store.activeSession!.exercises.any((e) => e.exerciseId == untouchedExId),
      isTrue,
    );

    // 6. Last-exercise guard: remove until only 1 exercise remains -> remove button hidden
    while (store.activeSession!.exercises.length > 1) {
      await store.removeExerciseFromActiveSessionWithUndo(
        store.activeSession!.exercises.last.exerciseId,
      );
    }
    await tester.pumpAndSettle();
    final remainingId = store.activeSession!.exercises.single.exerciseId;
    expect(
      find.byKey(Key('remove-active-exercise-$remainingId')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Mid-workout + Add Exercise supports fuzzy search ("45 clfp" today-only, "lat pull" save-to-routine), muscle filter chips, duplicate prevention, and re-adding removed exercises',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await _createSeededStore();
    await store.startWorkout(store.activeRoutine.days.first);
    final routineDayId = store.activeRoutine.days.first.id;
    final initialRoutineCount =
        store.activeRoutine.days.first.exercises.length;
    final existingFirstId = store.activeSession!.exercises.first.exerciseId;

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // 1. Scroll to prominent bottom "+ Add Exercise" CTA and open Fuzzy Picker
    final bottomAddBtn = find.byKey(const Key('active-add-exercise-btn'));
    await tester.scrollUntilVisible(
      bottomAddBtn,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(bottomAddBtn, findsOneWidget);

    await tester.tap(bottomAddBtn);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('active-add-exercise-sheet')),
      findsOneWidget,
    );

    // 2. Duplicate prevention: tapping an already-added exercise does not duplicate it
    final existingEx = store.exerciseById(existingFirstId)!;
    await tester.enterText(
      find.byKey(const Key('add-exercise-search-input')),
      existingEx.name,
    );
    await tester.pumpAndSettle();
    expect(find.text('Added'), findsWidgets);
    final countBeforeDupTap = store.activeSession!.exercises.length;
    await tester.tap(find.byKey(Key('add-exercise-item-$existingFirstId')));
    await tester.pumpAndSettle();
    expect(store.activeSession!.exercises.length, countBeforeDupTap);
    expect(
      find.byKey(const Key('active-add-exercise-sheet')),
      findsOneWidget,
    );

    // 3. Muscle filter chip filters list to matching muscle group
    await tester.enterText(
      find.byKey(const Key('add-exercise-search-input')),
      '',
    );
    await tester.pumpAndSettle();
    final legsChip = find.byKey(const Key('add-exercise-muscle-chip-legs'));
    await tester.ensureVisible(legsChip);
    await tester.pumpAndSettle();
    await tester.tap(legsChip);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('add-exercise-item-ex_barbell_bench_press')),
      findsNothing,
    );
    final allChip = find.byKey(const Key('add-exercise-muscle-chip-all'));
    await tester.ensureVisible(allChip);
    await tester.pumpAndSettle();
    await tester.tap(allChip);
    await tester.pumpAndSettle();

    // 4. Fuzzy search "45 clfp" -> add today-only (switch defaults to false)
    final addSearchInput = find.byKey(const Key('add-exercise-search-input'));
    await tester.scrollUntilVisible(
      addSearchInput,
      -200,
      scrollable: find.descendant(
        of: find.byKey(const Key('active-add-exercise-sheet')),
        matching: find.byType(Scrollable),
      ).first,
    );
    await tester.pumpAndSettle();
    await tester.enterText(addSearchInput, '45 clfp');
    await tester.pumpAndSettle();

    final calfPressItem =
        find.byKey(const Key('add-exercise-item-ex_calf_press'));
    expect(calfPressItem, findsOneWidget);
    await tester.tap(calfPressItem);
    await tester.pumpAndSettle();

    expect(
      store.activeSession!.exercises.any((e) => e.exerciseId == 'ex_calf_press'),
      isTrue,
    );
    expect(
      store.activeRoutine.days
          .firstWhere((d) => d.id == routineDayId)
          .exercises
          .length,
      initialRoutineCount,
    );

    // 5. Tap header "+ Add" pill -> fuzzy search "lat pull" -> enable "Also save to routine day"
    final headerAddBtn = find.byKey(const Key('active-header-add-exercise-btn'));
    expect(headerAddBtn, findsOneWidget);
    await tester.tap(headerAddBtn);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('add-exercise-search-input')),
      'lat pull',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('add-exercise-save-routine-switch')));
    await tester.pumpAndSettle();

    final latPullItem =
        find.byKey(const Key('add-exercise-item-ex_lat_pulldown'));
    expect(latPullItem, findsOneWidget);
    await tester.tap(latPullItem);
    await tester.pumpAndSettle();

    expect(
      store.activeSession!.exercises
          .any((e) => e.exerciseId == 'ex_lat_pulldown'),
      isTrue,
    );
    expect(
      store.activeRoutine.days
          .firstWhere((d) => d.id == routineDayId)
          .exercises
          .any((e) => e.exerciseId == 'ex_lat_pulldown'),
      isTrue,
    );

    // 6. Delete ex_calf_press, then re-add it via the picker
    await store.removeExerciseFromActiveSessionWithUndo('ex_calf_press');
    await tester.pumpAndSettle();
    expect(
      store.activeSession!.exercises.any((e) => e.exerciseId == 'ex_calf_press'),
      isFalse,
    );

    await tester.tap(headerAddBtn);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('add-exercise-search-input')),
      '45 clfp',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-exercise-item-ex_calf_press')));
    await tester.pumpAndSettle();

    expect(
      store.activeSession!.exercises.any((e) => e.exerciseId == 'ex_calf_press'),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Busy Gym Swap sheet shows ranked alternatives, completed-sets warning, inline fuzzy-search swap to ANY library exercise, 1-tap restore, and duplicate-restore SnackBar feedback',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await _createSeededStore();
    await store.startWorkout(store.activeRoutine.days.first);
    final firstExId = store.activeSession!.exercises.first.exerciseId;
    final firstEx = store.exerciseById(firstExId)!;

    // Complete 1 working set so completed-sets replacement warning renders in swap sheet
    final workingSet = store.activeSession!.exercises.first.sets
        .firstWhere((s) => !s.isWarmup);
    await store.updateActiveSet(
      exerciseId: firstExId,
      setId: workingSet.id,
      completed: true,
    );

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // 1. Open Busy Gym Swap sheet -> verify completed-sets warning + ranked alternatives
    final swapBtn = find.byKey(Key('swap-btn-$firstExId'));
    await tester.ensureVisible(swapBtn);
    await tester.pumpAndSettle();
    await tester.tap(swapBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(Key('busy-gym-backups-$firstExId')), findsOneWidget);
    expect(
      find.byKey(Key('busy-gym-completed-sets-warning-$firstExId')),
      findsOneWidget,
    );
    expect(find.textContaining('Swapping replaces 1 logged set'), findsOneWidget);
    expect(find.text('SUGGESTED ALTERNATIVES'), findsOneWidget);

    final rankedAlts = store.getBusyGymAlternatives(firstExId, limit: 8);
    expect(rankedAlts.length, greaterThanOrEqualTo(3));
    expect(
      find.byKey(Key('swap-alt-$firstExId-${rankedAlts.first.exercise.id}')),
      findsOneWidget,
    );

    // 2. Fuzzy search an arbitrary exercise NOT in top suggestions ("45 clfp")
    final searchInput = find.byKey(const Key('busy-gym-search-input'));
    expect(searchInput, findsOneWidget);
    await tester.enterText(searchInput, '45 clfp');
    await tester.pumpAndSettle();

    final arbitraryRow =
        find.byKey(Key('swap-library-$firstExId-ex_calf_press'));
    expect(arbitraryRow, findsOneWidget);
    await tester.tap(arbitraryRow);
    await tester.pumpAndSettle();

    // 3. Verify active workout updated + swapped banner visible
    expect(store.activeSession!.exercises.first.exerciseId, 'ex_calf_press');
    expect(store.activeSession!.exercises.first.isSwappedForToday, isTrue);
    expect(find.byKey(const Key('swapped-banner-ex_calf_press')), findsOneWidget);

    // 4. Re-add original exercise mid-workout -> tapping Restore shows SnackBar feedback instead of silent failure
    await store.addExerciseToActiveSession(firstExId);
    await tester.pumpAndSettle();

    final restoreBtn = find.byKey(const Key('restore-swap-ex_calf_press'));
    await tester.ensureVisible(restoreBtn);
    await tester.pumpAndSettle();
    await tester.tap(restoreBtn);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('${firstEx.name} is already in today\'s workout'),
      findsOneWidget,
    );
    expect(store.activeSession!.exercises.first.exerciseId, 'ex_calf_press');

    // 5. Remove the duplicate original -> now Restore succeeds cleanly
    await store.removeExerciseFromActiveSessionWithUndo(firstExId);
    await tester.pumpAndSettle();
    await tester.tap(restoreBtn);
    await tester.pumpAndSettle();

    expect(store.activeSession!.exercises.first.exerciseId, firstExId);
    expect(store.activeSession!.exercises.first.isSwappedForToday, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Busy Gym Swap & Add Picker show honest Injury Safe vs Injury Caution / Injury Avoid / Excluded badges, and respect AI-OFF mode',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await _createSeededStore();
    // Switch to a routine day containing ex_barbell_back_squat or add it
    await store.startWorkout(store.activeRoutine.days.first);
    if (!store.activeSession!.exercises
        .any((e) => e.exerciseId == 'ex_barbell_back_squat')) {
      await store.addExerciseToActiveSession('ex_barbell_back_squat');
    }

    // Add moderate knee injury (severity 4) and exclude ex_calf_press
    await store.upsertActiveInjury(
      ActiveInjury(
        id: 'inj_knee_test',
        region: BodyRegion.knee,
        side: InjurySide.left,
        severity: 4,
        startedAt: DateTime(2026, 3, 28, 9, 0),
      ),
    );
    await store.toggleExcludedExerciseId('ex_calf_press');

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // 1. Open Busy Gym Swap sheet for ex_barbell_back_squat
    final squatSwapBtn = find.byKey(const Key('swap-btn-ex_barbell_back_squat'));
    await tester.scrollUntilVisible(
      squatSwapBtn,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(squatSwapBtn);
    await tester.pumpAndSettle();

    final backups = store.getBusyGymAlternatives(
      'ex_barbell_back_squat',
      limit: 8,
    );
    expect(backups, isNotEmpty);
    for (final alt in backups) {
      final adj = store.injuryAdjustmentForExercise(alt.exercise.id);
      if (adj.isAffected) {
        // Must NEVER stamp green Injury Safe on an injury-affected backup!
        expect(
          find.byKey(Key('safety-badge-injury-safe-${alt.exercise.id}')),
          findsNothing,
        );
      }
    }

    // Verify full-library search shows Excluded & Injury Avoid badges
    await tester.enterText(
      find.byKey(const Key('busy-gym-search-input')),
      '45 clfp',
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('safety-badge-excluded-ex_calf_press')),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const Key('busy-gym-search-input')),
      'leg extension',
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('safety-badge-injury-avoid-ex_leg_extension')),
      findsOneWidget,
    );

    // 2. Toggle AI OFF while sheet is open (verifies ListenableBuilder live reactivity + AI-OFF parity)
    await store.setAiRecommendationsEnabled(false);
    await tester.enterText(find.byKey(const Key('busy-gym-search-input')), '');
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Uses previous workout numbers'),
      findsOneWidget,
    );
    expect(
      find.textContaining('AI Coach load pre-calculated'),
      findsNothing,
    );

    await tester.tap(find.byTooltip('Close').last);
    await tester.pumpAndSettle();

    // 3. Open Add Exercise picker and verify Excluded + Injury Avoid badges appear
    await tester.tap(find.byKey(const Key('active-header-add-exercise-btn')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('add-exercise-search-input')),
      '45 clfp',
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('safety-badge-excluded-ex_calf_press')),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const Key('add-exercise-search-input')),
      'leg extension',
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('safety-badge-injury-avoid-ex_leg_extension')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Zero overflow across 360x800 & 390x844 in Light & Dark themes, 2.0x text scale on real TrainScreen, and simulated 320px software keyboard on both sheets',
      (tester) async {
    final store = await _createSeededStore();
    await store.startWorkout(store.activeRoutine.days.first);
    final firstExId = store.activeSession!.exercises.first.exerciseId;

    const sizes = [Size(360, 800), Size(390, 844)];
    const themes = [AppThemeMode.light, AppThemeMode.dark];

    for (final size in sizes) {
      for (final mode in themes) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        await store.setThemeMode(mode);

        // 1. Full IronIQApp at 1.0x
        await tester.pumpWidget(
          IronIQApp(
            key: ValueKey('app-$size-$mode'),
            store: store,
            showSplash: false,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'Full IronIQApp overflow at $size $mode 1.0x',
        );

        // 2. Real TrainScreen + IronIQTheme + TextScaler.linear(2.0)
        final theme = mode == AppThemeMode.dark
            ? IronIQTheme.darkTheme()
            : IronIQTheme.lightTheme();
        await tester.pumpWidget(
          GymStoreScope(
            store: store,
            child: MaterialApp(
              key: ValueKey('train-2x-$size-$mode'),
              theme: theme,
              builder: (ctx, child) => MediaQuery(
                data: MediaQuery.of(ctx).copyWith(
                  textScaler: const TextScaler.linear(2.0),
                ),
                child: child!,
              ),
              home: const Scaffold(body: TrainScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'Real TrainScreen overflow at $size $mode 2.0x',
        );

        // Open Add Exercise sheet from TrainScreen header at 2.0x
        await tester
            .tap(find.byKey(const Key('active-header-add-exercise-btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('active-add-exercise-sheet')),
          findsOneWidget,
        );
        expect(
          tester.takeException(),
          isNull,
          reason: 'Add Exercise sheet overflow at $size $mode 2.0x',
        );
        await tester.tap(find.byTooltip('Close').last);
        await tester.pumpAndSettle();

        // Open Busy Gym Swap sheet from TrainScreen card at 2.0x
        final swapBtn = find.byKey(Key('swap-btn-$firstExId'));
        await tester.scrollUntilVisible(
          swapBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(swapBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(Key('busy-gym-backups-$firstExId')),
          findsOneWidget,
        );
        expect(
          tester.takeException(),
          isNull,
          reason: 'Busy Gym Swap sheet overflow at $size $mode 2.0x',
        );
        await tester.tap(find.byTooltip('Close').last);
        await tester.pumpAndSettle();

        // Open Remove Exercise confirmation dialog at 2.0x
        final removeBtn = find.byKey(Key('remove-active-exercise-$firstExId'));
        await tester.ensureVisible(removeBtn);
        await tester.pumpAndSettle();
        await tester.tap(removeBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('confirm-remove-active-exercise-dialog')),
          findsOneWidget,
        );
        expect(
          tester.takeException(),
          isNull,
          reason: 'Remove dialog overflow at $size $mode 2.0x',
        );
        await tester.tap(
          find.byKey(const Key('cancel-remove-active-exercise-btn')),
        );
        await tester.pumpAndSettle();
      }
    }

    // 3. Simulated 320px software keyboard at 360x800 on BOTH modal sheets (zero overflow)
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    await tester.pumpWidget(
      GymStoreScope(
        store: store,
        child: MaterialApp(
          key: const ValueKey('keyboard-360'),
          theme: IronIQTheme.lightTheme(),
          builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(
              viewInsets: const EdgeInsets.only(bottom: 320),
            ),
            child: child!,
          ),
          home: const Scaffold(body: TrainScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('active-header-add-exercise-btn')));
    await tester.pumpAndSettle();
    expect(
      tester.takeException(),
      isNull,
      reason: 'Add Exercise sheet overflow with 320px software keyboard',
    );
    await tester.tap(find.byTooltip('Close').last);
    await tester.pumpAndSettle();

    final kbSwapBtn = find.byKey(Key('swap-btn-$firstExId'));
    await tester.scrollUntilVisible(
      kbSwapBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(kbSwapBtn);
    await tester.pumpAndSettle();
    expect(
      tester.takeException(),
      isNull,
      reason: 'Busy Gym Swap sheet overflow with 320px software keyboard',
    );
    await tester.tap(find.byTooltip('Close').last);
    await tester.pumpAndSettle();

    addTearDown(tester.view.resetPhysicalSize);
  });

  testWidgets(
      'Active-workout Undo SnackBar floats cleanly above active RestTimerBar with zero vertical overlap',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await _createSeededStore();
    await store.startWorkout(store.activeRoutine.days.first);
    final firstExId = store.activeSession!.exercises.first.exerciseId;
    final firstSetNum = store.activeSession!.exercises.first.sets.first.setNumber;

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // Complete first set to launch the floating RestTimerBar
    final checkBtn = find.byKey(Key('set-check-$firstExId-$firstSetNum'));
    await tester.scrollUntilVisible(
      checkBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(checkBtn);
    await tester.pumpAndSettle();

    final restBarFinder = find.byKey(const Key('rest-timer-bar'));
    expect(restBarFinder, findsOneWidget);

    // Remove the exercise -> Undo SnackBar must float above RestTimerBar (zero overlap)
    final removeBtn = find.byKey(Key('remove-active-exercise-$firstExId'));
    await tester.ensureVisible(removeBtn);
    await tester.pumpAndSettle();
    await tester.tap(removeBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-remove-active-exercise-btn')));
    await tester.pumpAndSettle();

    final snackBarWidget = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snackBarWidget.behavior, SnackBarBehavior.floating);
    final margin = snackBarWidget.margin as EdgeInsets?;
    expect(margin, isNotNull);
    expect(margin!.bottom, greaterThanOrEqualTo(84.0));

    final restRect = tester.getRect(restBarFinder);
    final visibleSnackSurface = find
        .descendant(
          of: find.byType(SnackBar),
          matching: find.byType(Material),
        )
        .first;
    final snackRect = tester.getRect(visibleSnackSurface);
    expect(
      snackRect.bottom,
      lessThanOrEqualTo(restRect.top),
      reason: 'Undo SnackBar surface must sit strictly above RestTimerBar without overlapping it',
    );
    expect(tester.takeException(), isNull);
  });
}

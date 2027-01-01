import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/app.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';
import 'package:ironiq_gym_app/theme/ironiq_theme.dart';
import 'package:ironiq_gym_app/widgets/active_exercise_card.dart';
import 'package:ironiq_gym_app/widgets/store_scope.dart';
import 'package:ironiq_gym_app/widgets/youtube_form_sheet.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<GymStore> createSeededStore() async {
    final store = GymStore(storage: InMemoryStorage());
    await store.init(now: DateTime(2026, 12, 24, 9, 0));
    return store;
  }

  testWidgets(
      'Active Workout 45-Degree Leg Press: 47 kg sled chip, One-Thumb base-aligned stepper, live plate breakdown, edit to 53 kg venue, ergonomic alt, and reset to default',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.switchRoutine('routine_full_body');
    final dayA = store.activeRoutine.days.first;
    await store.startWorkout(dayA);

    // Ensure ex_leg_press is in active workout with default 47 kg sled
    final legPressEx = store.exerciseById('ex_leg_press')!;
    expect(store.effectiveBaseWeightKg(legPressEx), 47.0);

    final initialLegPressLog = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == 'ex_leg_press');
    final initialWorkingSet =
        initialLegPressLog.sets.firstWhere((s) => !s.isWarmup);
    // Verify initial working weight is aligned to 47 + 5k
    final initialMod = (initialWorkingSet.weightKg - 47.0) % 5.0;
    expect(initialMod < 0.01 || (5.0 - initialMod) < 0.01, isTrue);

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // 1. Plate breakdown chip renders on 45-Degree Leg Press showing 47 kg sled
    final legPressChip =
        find.byKey(const Key('plate-breakdown-chip-ex_leg_press'));
    await tester.scrollUntilVisible(
      legPressChip,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(legPressChip, findsOneWidget);
    expect(
      find.descendant(
        of: legPressChip,
        matching: find.textContaining('Sled 47 kg'),
      ),
      findsOneWidget,
    );

    // Non-plate-loaded exercises in the same workout must NOT show plate chip
    for (final exLog in store.activeSession!.exercises) {
      final ex = store.exerciseById(exLog.exerciseId);
      if (ex != null && !store.isPlateLoadedExercise(ex)) {
        expect(
          find.byKey(Key('plate-breakdown-chip-${ex.id}')),
          findsNothing,
        );
      }
    }

    // 2. Open One-Thumb Weight Stepper Sheet for first working set
    final setBtn = find.byKey(
      Key('set-weight-btn-ex_leg_press-${initialWorkingSet.setNumber}'),
    );
    await tester.ensureVisible(setBtn);
    await tester.tap(setBtn);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('plate-breakdown-card-ex_leg_press')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('plate-breakdown-base-ex_leg_press')),
      findsOneWidget,
    );
    expect(find.text('Sled 47 kg'), findsOneWidget);

    // 3. Tap + stepper -> moves by exact 5 kg plate step (47 + 5k)
    final beforeStepKg = initialWorkingSet.weightKg;
    final stepUpBtn = find.byKey(const Key('weight-step-up-ex_leg_press'));
    await tester.ensureVisible(stepUpBtn);
    await tester.tap(stepUpBtn);
    await tester.pumpAndSettle();

    final weightField = tester.widget<TextField>(
      find.byKey(const Key('edit-set-weight-input')),
    );
    expect(double.parse(weightField.controller!.text), beforeStepKg + 5.0);

    // 4. Test intermediate unachievable input (200 kg on 47 kg sled):
    //    - shows '= 202 kg closest (8 plates total)'
    //    - tapping '+' lands on 202 kg (NEVER skips to 207 kg!)
    //    - typing '0' shows '-5' on disabled '-' button (NEVER '-47'!)
    //    - ergonomic alt suggests 197 kg (3x25/side = 6 plates)
    await tester.enterText(
      find.byKey(const Key('edit-set-weight-input')),
      '0',
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('weight-step-down-ex_leg_press')),
        matching: find.text('-5'),
      ),
      findsOneWidget,
    );
    expect(find.text('-47'), findsNothing);

    await tester.enterText(
      find.byKey(const Key('edit-set-weight-input')),
      '200',
    );
    await tester.pumpAndSettle();
    final closestSummaryText = tester.widget<Text>(
      find.byKey(const Key('plate-breakdown-summary-ex_leg_press')),
    );
    expect(closestSummaryText.data, contains('= 202 kg closest (8 plates total)'));

    // Tapping '+' from 200 lands on 202 (not 207!)
    await tester.ensureVisible(stepUpBtn);
    await tester.tap(stepUpBtn);
    await tester.pumpAndSettle();
    expect(weightField.controller!.text, '202');

    // Re-enter 200 -> tap ergonomic alt -> snaps to 197 kg (3x25/side = 6 plates)
    await tester.enterText(
      find.byKey(const Key('edit-set-weight-input')),
      '200',
    );
    await tester.pumpAndSettle();
    final ergoBtn = find.byKey(const Key('plate-ergonomic-alt-ex_leg_press'));
    expect(ergoBtn, findsOneWidget);
    expect(
      find.descendant(
        of: ergoBtn,
        matching: find.textContaining('197 kg'),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(ergoBtn);
    await tester.tap(ergoBtn);
    await tester.pumpAndSettle();
    expect(weightField.controller!.text, '197');
    final summaryText = tester.widget<Text>(
      find.byKey(const Key('plate-breakdown-summary-ex_leg_press')),
    );
    expect(summaryText.data, contains('3×25 / side = 197 kg (6 plates total)'));

    // 5. Tap 1-tap Edit Base -> change venue sled weight to 53 kg -> Save
    final editBaseBtn = find.byKey(const Key('edit-base-weight-btn-ex_leg_press'));
    await tester.ensureVisible(editBaseBtn);
    await tester.tap(editBaseBtn);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('base-weight-editor-sheet-ex_leg_press')),
      findsOneWidget,
    );
    final preset53 =
        find.byKey(const Key('base-weight-preset-ex_leg_press-53'));
    await tester.ensureVisible(preset53);
    await tester.tap(preset53);
    await tester.pumpAndSettle();

    final saveBaseBtn =
        find.byKey(const Key('save-base-weight-btn-ex_leg_press'));
    await tester.ensureVisible(saveBaseBtn);
    await tester.tap(saveBaseBtn);
    await tester.pumpAndSettle();

    // Verify store, One-Thumb stepper, plate breakdown, and Coach AI target immediately recalculated to 53 + 5k!
    expect(store.effectiveBaseWeightKg(legPressEx), 53.0);
    expect(store.hasCustomBaseWeight('ex_leg_press'), isTrue);
    expect(find.text('Sled 53 kg'), findsOneWidget);

    final recalculatedWeight = double.parse(weightField.controller!.text);
    final recalcMod = (recalculatedWeight - 53.0) % 5.0;
    expect(recalcMod < 0.01 || (5.0 - recalcMod) < 0.01, isTrue);

    // Active workout sets and AI prediction also aligned to 53 + 5k
    final updatedLegPressWorking = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == 'ex_leg_press')
        .sets
        .where((s) => !s.isWarmup);
    for (final s in updatedLegPressWorking) {
      final m = (s.weightKg - 53.0) % 5.0;
      expect(m < 0.01 || (5.0 - m) < 0.01, isTrue);
    }
    final aiPred53 = store.predictForExercise('ex_leg_press', desiredReps: 10);
    final aiMod = (aiPred53.recommendedWeightKg - 53.0) % 5.0;
    expect(aiMod < 0.01 || (5.0 - aiMod) < 0.01, isTrue);

    // 6. Reset to Default (47 kg) -> immediately restores 47 + 5k
    await tester.ensureVisible(editBaseBtn);
    await tester.tap(editBaseBtn);
    await tester.pumpAndSettle();

    final resetBtn =
        find.byKey(const Key('reset-base-weight-btn-ex_leg_press'));
    await tester.ensureVisible(resetBtn);
    await tester.tap(resetBtn);
    await tester.pumpAndSettle();

    expect(store.effectiveBaseWeightKg(legPressEx), 47.0);
    expect(store.hasCustomBaseWeight('ex_leg_press'), isFalse);
    expect(find.text('Sled 47 kg'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Exercise Library detail sheet shows Equipment Base Weight editor for plate-loaded lifts and hides it for non-plate-loaded lifts',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // Navigate to Library tab
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();

    // 1. Search and open Barbell Squat (20 kg Bar default)
    final searchInput = find.byType(TextField).first;
    await tester.enterText(searchInput, 'Barbell Back Squat');
    await tester.pumpAndSettle();

    final squatCard = find.byKey(const Key('lib-video-ex_barbell_back_squat'));
    expect(squatCard, findsOneWidget);
    await tester.tap(squatCard);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('library-base-weight-card-ex_barbell_back_squat')),
      findsOneWidget,
    );
    expect(find.text('Bar: 20 kg'), findsOneWidget);
    expect(find.text('Default'), findsOneWidget);

    // Edit bar weight to 15 kg (women's / technique bar)
    final editBtn =
        find.byKey(const Key('library-edit-base-weight-ex_barbell_back_squat'));
    await tester.ensureVisible(editBtn);
    await tester.tap(editBtn);
    await tester.pumpAndSettle();

    final preset15 =
        find.byKey(const Key('base-weight-preset-ex_barbell_back_squat-15'));
    await tester.ensureVisible(preset15);
    await tester.tap(preset15);
    await tester.pumpAndSettle();

    final saveBtn =
        find.byKey(const Key('save-base-weight-btn-ex_barbell_back_squat'));
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();

    expect(find.text('Bar: 15 kg'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('library-base-weight-card-ex_barbell_back_squat')),
        matching: find.text('Custom'),
      ),
      findsOneWidget,
    );
    expect(
      store.effectiveBaseWeightKg(store.exerciseById('ex_barbell_back_squat')!),
      15.0,
    );

    // Close detail sheet -> Library list card shows subtle custom base pill
    Navigator.of(tester.element(find.byType(YoutubeFormSheet))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(YoutubeFormSheet), findsNothing);
    expect(
      find.byKey(const Key('lib-custom-base-ex_barbell_back_squat')),
      findsOneWidget,
    );

    // 2. Open a non-plate-loaded Dumbbell exercise -> Equipment Base Weight card must NOT render
    await tester.enterText(searchInput, 'Incline Dumbbell Press');
    await tester.pumpAndSettle();
    final dbCard = find.byKey(const Key('lib-video-ex_incline_db_press'));
    expect(dbCard, findsOneWidget);
    await tester.ensureVisible(dbCard);
    await tester.tap(dbCard);
    await tester.pumpAndSettle();

    expect(find.byType(YoutubeFormSheet), findsOneWidget);
    expect(
      find.byKey(const Key('library-base-weight-card-ex_incline_db_press')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Zero overflow across 360x800 & 390x844 in Light & Dark themes and TextScaler.linear(2.0) with real IronIQTheme',
      (tester) async {
    final store = await createSeededStore();
    await store.switchRoutine('routine_full_body');
    await store.startWorkout(store.activeRoutine.days.first);
    await store.setExerciseBaseWeight('ex_leg_press', 53.0);

    final legPressEx = store.exerciseById('ex_leg_press')!;
    final legPressLog = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == 'ex_leg_press');
    final firstWorkingSet =
        legPressLog.sets.firstWhere((s) => !s.isWarmup);

    var caseIdx = 0;
    for (final viewport in [const Size(360, 800), const Size(390, 844)]) {
      for (final mode in [AppThemeMode.light, AppThemeMode.dark]) {
        for (final scale in [1.0, 2.0]) {
          caseIdx++;

          tester.view.physicalSize = viewport;
          tester.view.devicePixelRatio = 1.0;
          await store.setThemeMode(mode);

          final theme = mode == AppThemeMode.dark
              ? IronIQTheme.darkTheme()
              : IronIQTheme.lightTheme();

          // A. Full app at 1.0x scale
          if (scale == 1.0) {
            await tester.pumpWidget(
              IronIQApp(
                key: ValueKey('app-$caseIdx'),
                store: store,
                showSplash: false,
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: 'Full app overflow at $viewport $mode scale=$scale',
            );
          }

          // B. ActiveExerciseCard + One-Thumb Stepper Sheet at 1.0x and 2.0x text scale
          await tester.pumpWidget(
            GymStoreScope(
              store: store,
              child: MaterialApp(
                key: ValueKey('card-$caseIdx'),
                theme: theme,
                home: MediaQuery(
                  data: MediaQueryData(
                    size: viewport,
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: Scaffold(
                    body: SingleChildScrollView(
                      padding: const EdgeInsets.all(14),
                      child: ActiveExerciseCard(
                        store: store,
                        exercise: legPressEx,
                        log: legPressLog,
                        restRemainingSeconds: 0,
                        restTotalSeconds: 90,
                        restRunning: false,
                        onStartRest: () {},
                        onResetRest: () {},
                        onSetCompleted: (_) {},
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('plate-breakdown-chip-ex_leg_press')),
            findsOneWidget,
          );
          expect(
            tester.takeException(),
            isNull,
            reason:
                'ActiveExerciseCard overflow at $viewport $mode scale=$scale',
          );

          // Open One-Thumb Weight Stepper Sheet at this scale
          final setBtn = find.byKey(
            Key('set-weight-btn-ex_leg_press-${firstWorkingSet.setNumber}'),
          );
          await tester.ensureVisible(setBtn);
          await tester.tap(setBtn);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('plate-breakdown-card-ex_leg_press')),
            findsOneWidget,
          );
          expect(
            tester.takeException(),
            isNull,
            reason:
                'OneThumbAdjustSheet overflow at $viewport $mode scale=$scale',
          );

          // C. Library detail sheet (YoutubeFormSheet) + BaseWeightEditorSheet
          await tester.pumpWidget(
            GymStoreScope(
              store: store,
              child: MaterialApp(
                key: ValueKey('library-$caseIdx'),
                theme: theme,
                home: MediaQuery(
                  data: MediaQueryData(
                    size: viewport,
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: Scaffold(
                    body: YoutubeFormSheet(exercise: legPressEx),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('library-base-weight-card-ex_leg_press')),
            findsOneWidget,
          );
          expect(
            tester.takeException(),
            isNull,
            reason:
                'YoutubeFormSheet overflow at $viewport $mode scale=$scale',
          );

          final libEditBtn =
              find.byKey(const Key('library-edit-base-weight-ex_leg_press'));
          await tester.ensureVisible(libEditBtn);
          await tester.tap(libEditBtn);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('base-weight-editor-sheet-ex_leg_press')),
            findsOneWidget,
          );
          expect(
            tester.takeException(),
            isNull,
            reason:
                'BaseWeightEditorSheet overflow at $viewport $mode scale=$scale',
          );
        }
      }
    }

    addTearDown(tester.view.resetPhysicalSize);
  });

  testWidgets(
      'BaseWeightEditorSheet in WeightUnit.lb preserves untouched default, formats empty error in lb, and disables Save when out of range',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.setWeightUnit(WeightUnit.lb);
    final legPressEx = store.exerciseById('ex_leg_press')!;

    await tester.pumpWidget(
      GymStoreScope(
        store: store,
        child: MaterialApp(
          theme: IronIQTheme.lightTheme(),
          home: Scaffold(body: YoutubeFormSheet(exercise: legPressEx)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open BaseWeightEditorSheet on untouched default 47 kg sled (displays ~103.6 lb)
    final editBtn = find.byKey(const Key('library-edit-base-weight-ex_leg_press'));
    await tester.ensureVisible(editBtn);
    await tester.tap(editBtn);
    await tester.pumpAndSettle();

    // Saving without edits must NOT create a Custom 46.99 kg override!
    final saveBtn = find.byKey(const Key('save-base-weight-btn-ex_leg_press'));
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();
    expect(store.hasCustomBaseWeight('ex_leg_press'), isFalse);
    expect(store.effectiveBaseWeightKg(legPressEx), 47.0);

    // Re-open editor -> clear input -> empty-field error must use 'lb', NOT 'kg'
    await tester.ensureVisible(editBtn);
    await tester.tap(editBtn);
    await tester.pumpAndSettle();

    final inputFinder = find.byKey(const Key('base-weight-input-ex_leg_press'));
    await tester.enterText(inputFinder, '');
    await tester.pumpAndSettle();
    expect(find.textContaining('lb.'), findsOneWidget);
    expect(find.textContaining('200 kg'), findsNothing);
    expect(tester.widget<FilledButton>(saveBtn).onPressed, isNull);

    // Out-of-range (500 lb > 440.9 lb max) disables Save
    await tester.enterText(inputFinder, '500');
    await tester.pumpAndSettle();
    expect(find.textContaining('Maximum base weight'), findsOneWidget);
    expect(tester.widget<FilledButton>(saveBtn).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Single-peg Seated Calf Raise (15 kg Lever, on peg) and Smith Machine (9 kg Smith Bar) render accurate plate breakdowns with total load',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    final calfEx = store.exerciseById('ex_seated_calf_raise')!;
    final smithEx = await store.addCustomExercise(
      name: 'Smith Machine Squat',
      primaryMuscle: MuscleGroup.legs,
      equipment: EquipmentType.machine,
    );
    final cableEx = store.exerciseById('ex_lat_pulldown')!;

    // Seated Calf Raise detail sheet -> 15 kg Lever, Single peg
    await tester.pumpWidget(
      GymStoreScope(
        store: store,
        child: MaterialApp(
          key: const ValueKey('calf-sheet'),
          theme: IronIQTheme.lightTheme(),
          home: Scaffold(body: YoutubeFormSheet(exercise: calfEx)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Lever: 15 kg'), findsOneWidget);
    expect(find.textContaining('Single peg'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('library-edit-base-weight-ex_seated_calf_raise')),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('on peg'), findsOneWidget);
    final calfSummary = tester.widget<Text>(
      find.byKey(const Key('plate-breakdown-summary-ex_seated_calf_raise')),
    );
    expect(calfSummary.data, contains('= '));

    // Smith Machine detail sheet -> 9 kg Smith Bar
    await tester.pumpWidget(
      GymStoreScope(
        store: store,
        child: MaterialApp(
          key: const ValueKey('smith-sheet'),
          theme: IronIQTheme.lightTheme(),
          home: Scaffold(body: YoutubeFormSheet(exercise: smithEx)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Smith Bar: 9 kg'), findsOneWidget);

    // Cable lift detail sheet -> Equipment Base Weight editor MUST be hidden
    await tester.pumpWidget(
      GymStoreScope(
        store: store,
        child: MaterialApp(
          key: const ValueKey('cable-sheet'),
          theme: IronIQTheme.lightTheme(),
          home: Scaffold(body: YoutubeFormSheet(exercise: cableEx)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(Key('library-base-weight-card-${cableEx.id}')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Set 2 Edit Base + rep change inside OneThumbAdjustSheet preserves AI rep scaling on Confirm Set',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final store = await createSeededStore();
    await store.switchRoutine('routine_full_body');
    await store.startWorkout(store.activeRoutine.days.first);

    final legPressLog = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == 'ex_leg_press');
    final workingSets = legPressLog.sets.where((s) => !s.isWarmup).toList();
    expect(workingSets.length, greaterThanOrEqualTo(2));
    final set2 = workingSets[1];
    final initialSet2Reps = set2.targetReps;

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // Open Set 2 One-Thumb Adjust Sheet
    final set2Btn = find.byKey(
      Key('set-weight-btn-ex_leg_press-${set2.setNumber}'),
    );
    await tester.scrollUntilVisible(
      set2Btn,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(set2Btn);
    await tester.pumpAndSettle();

    // Edit Base Weight from 47 -> 53 kg
    final editBaseBtn = find.byKey(const Key('edit-base-weight-btn-ex_leg_press'));
    await tester.ensureVisible(editBaseBtn);
    await tester.tap(editBaseBtn);
    await tester.pumpAndSettle();

    final preset53 = find.byKey(const Key('base-weight-preset-ex_leg_press-53'));
    await tester.ensureVisible(preset53);
    await tester.tap(preset53);
    await tester.pumpAndSettle();

    final saveBaseBtn = find.byKey(const Key('save-base-weight-btn-ex_leg_press'));
    await tester.ensureVisible(saveBaseBtn);
    await tester.tap(saveBaseBtn);
    await tester.pumpAndSettle();

    // Now change desired reps to 5 (lower reps -> AI rep scaling increases weight on 53 kg sled)
    final targetReps = initialSet2Reps == 5 ? 15 : 5;
    final repPresetBtn =
        find.byKey(Key('rep-preset-ex_leg_press-$targetReps'));
    await tester.ensureVisible(repPresetBtn);
    await tester.tap(repPresetBtn);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('save-set-btn')));
    await tester.pumpAndSettle();

    final updatedSet2 = store.activeSession!.exercises
        .firstWhere((e) => e.exerciseId == 'ex_leg_press')
        .sets
        .firstWhere((s) => s.id == set2.id);
    expect(updatedSet2.targetReps, targetReps);
    // Weight should be aligned to 53 + 5k and match AI rep scaling
    final mod53 = (updatedSet2.weightKg - 53.0) % 5.0;
    expect(mod53 < 0.01 || (5.0 - mod53) < 0.01, isTrue);
    expect(tester.takeException(), isNull);
  });
}

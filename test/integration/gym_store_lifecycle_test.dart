import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/data/preset_templates.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';

void main() {
  group('GymStore full lifecycle integration', () {
    test(
        'workout logging, +1 rep stepping without rounding lock, completed-set immutability, cardio, and persistence',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: true);
      final now = DateTime.utc(2026, 6, 15, 9, 0);
      await store.init(now: now);

      final pushDay = store.activeRoutine.days.first;
      final session = await store.startWorkout(pushDay, now: now);
      expect(store.activeSession, isNotNull);
      expect(session.warmupCardio?.actualMinutes, isNull);
      expect(session.postCardio?.actualMinutes, isNull);

      final benchLogBefore = session.exercises
          .firstWhere((e) => e.exerciseId == 'ex_barbell_bench_press');
      final workingBefore =
          benchLogBefore.sets.where((s) => !s.isWarmup).toList();
      final set1 = workingBefore[0];
      final initialWeightAt6 = set1.weightKg;

      // Complete Set 1 at 6 reps
      await store.updateActiveSet(
        exerciseId: 'ex_barbell_bench_press',
        setId: set1.id,
        actualReps: 6,
        rpe: 8.0,
        completed: true,
      );

      // Step +1 rep repeatedly from 6 -> 7 -> 8 -> ... -> 12 (must drop weight, no rounding lock!)
      for (var r = 7; r <= 12; r++) {
        await store.updateDesiredRepsInActiveSession(
          'ex_barbell_bench_press',
          r,
        );
      }

      final logAt12 = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_barbell_bench_press');
      final workingAt12 = logAt12.sets.where((s) => !s.isWarmup).toList();
      // Completed Set 1 must remain completely immutable!
      expect(workingAt12[0].completed, isTrue);
      expect(workingAt12[0].weightKg, equals(initialWeightAt6));
      // Uncompleted Set 2 must have dropped meaningfully for 12 reps
      expect(workingAt12[1].weightKg, lessThan(initialWeightAt6));

      // Now step back 12 -> 6: uncompleted Set 2 must return cleanly to initialWeightAt6 (not inflate!)
      await store.updateDesiredRepsInActiveSession(
        'ex_barbell_bench_press',
        6,
      );
      final logBackAt6 = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_barbell_bench_press');
      final workingBackAt6 = logBackAt6.sets.where((s) => !s.isWarmup).toList();
      expect(workingBackAt6[1].weightKg, equals(initialWeightAt6));

      // Per-set rep edit updates only that uncompleted set
      await store.updateSetDesiredReps(
        exerciseId: 'ex_barbell_bench_press',
        setId: workingBackAt6[2].id,
        desiredReps: 12,
      );
      final logPerSet = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_barbell_bench_press');
      final workingPerSet = logPerSet.sets.where((s) => !s.isWarmup).toList();
      expect(workingPerSet[1].targetReps, equals(6));
      expect(workingPerSet[2].targetReps, equals(12));
      expect(workingPerSet[2].weightKg, lessThan(workingPerSet[1].weightKg));

      // Cardio check + uncheck clears actualMinutes
      await store.updateActiveCardio(
        phase: CardioPhase.warmup,
        actualMinutes: 7,
        completed: true,
      );
      expect(store.activeSession!.warmupCardio?.actualMinutes, equals(7));
      await store.updateActiveCardio(
        phase: CardioPhase.warmup,
        completed: false,
      );
      expect(store.activeSession!.warmupCardio?.actualMinutes, isNull);

      await store.updateActiveCardio(
        phase: CardioPhase.warmup,
        actualMinutes: 6,
        completed: true,
      );

      // Verify clearRpe clears RPE and unchecking a set clears stale actualReps
      await store.updateActiveSet(
        exerciseId: 'ex_barbell_bench_press',
        setId: set1.id,
        clearRpe: true,
        completed: false,
      );
      final uncheckedSet1 = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_barbell_bench_press')
          .sets
          .firstWhere((s) => s.id == set1.id);
      expect(uncheckedSet1.rpe, isNull);
      expect(uncheckedSet1.actualReps, isNull);
      expect(uncheckedSet1.completed, isFalse);

      // Re-adding an exercise already in the active session is a safe no-op
      final exCountBefore = store.activeSession!.exercises.length;
      await store.addExerciseToActiveSession('ex_barbell_bench_press');
      expect(store.activeSession!.exercises.length, equals(exCountBefore));

      final finished = await store.finishActiveWorkout(
        completedAt: now.add(const Duration(minutes: 55)),
      );
      expect(finished, isNotNull);
      expect(finished!.isCompleted, isTrue);

      final reloaded = GymStore(storage: storage, seedInitialData: false);
      await reloaded.init();
      expect(reloaded.sessions.any((s) => s.id == finished.id), isTrue);
    });

    test('agent approve_proposal and revert_audit_entry sync active workout live',
        () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
      await store.init(now: DateTime.utc(2026, 6, 15));

      final pushDay = store.activeRoutine.days.first;
      await store.startWorkout(pushDay);
      final originalWeight = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_barbell_bench_press')
          .sets
          .firstWhere((s) => !s.isWarmup)
          .weightKg;

      final prop = await store.agentController.executeCommand(
        'propose_adjustment',
        {
          'exerciseId': 'ex_barbell_bench_press',
          'weightKg': originalWeight - 7.5,
          'reps': 6,
          'reason': 'Fatigue trim',
        },
      );
      expect(prop.ok, isTrue);

      // Approve must immediately update uncompleted working sets in active workout
      final app = await store.agentController.executeCommand(
        'approve_proposal',
        {'auditId': prop.auditId!},
      );
      expect(app.ok, isTrue);
      final afterApprove = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_barbell_bench_press')
          .sets
          .firstWhere((s) => !s.isWarmup);
      expect(afterApprove.weightKg, equals(originalWeight - 7.5));
      expect(afterApprove.targetReps, equals(6));

      // Revert must immediately restore active workout uncompleted working sets
      final rev = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': prop.auditId!},
      );
      expect(rev.ok, isTrue);
      expect(store.agentOverrides.containsKey('ex_barbell_bench_press'), isFalse);
      final afterRevert = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_barbell_bench_press')
          .sets
          .firstWhere((s) => !s.isWarmup);
      expect(afterRevert.weightKg, equals(originalWeight));
    });

    test('switching routines preserves exercise history across routines',
        () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: true);
      await store.init(now: DateTime.utc(2026, 6, 15));

      final historyBefore = store.historyForExercise('ex_barbell_bench_press');
      final predBefore = store.predictForExercise(
        'ex_barbell_bench_press',
        desiredReps: 6,
        now: DateTime.utc(2026, 6, 15),
      );

      expect(await store.switchRoutine('routine_home_ul'), isTrue);
      expect(
        store.historyForExercise('ex_barbell_bench_press').length,
        equals(historyBefore.length),
      );
      expect(
        store
            .predictForExercise(
              'ex_barbell_bench_press',
              desiredReps: 6,
              now: DateTime.utc(2026, 6, 15),
            )
            .recommendedWeightKg,
        equals(predBefore.recommendedWeightKg),
      );
    });

    test('routine/day/exercise editors and body metrics persist cleanly',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: false);
      await store.init();

      expect(PresetTemplates.standaloneDayTemplates(), isNotEmpty);

      // Custom exercise add -> update -> override -> delete cleans up override
      final customEx = await store.addCustomExercise(
        name: 'Landmine Press',
        primaryMuscle: MuscleGroup.shoulders,
        equipment: EquipmentType.barbell,
        youtubeVideoInput: 'https://youtu.be/rT7DgCr-3pg',
      );
      expect(
        await store.updateCustomExercise(
          customEx.copyWith(name: 'Single-Arm Landmine Press'),
        ),
        isTrue,
      );
      expect(
        store.exerciseById(customEx.id)?.name,
        equals('Single-Arm Landmine Press'),
      );

      await store.agentController.executeCommand('apply_adjustment', {
        'exerciseId': customEx.id,
        'weightKg': 30.0,
        'reps': 8,
      });
      expect(store.agentOverrides.containsKey(customEx.id), isTrue);
      expect(await store.deleteCustomExercise(customEx.id), isTrue);
      expect(store.agentOverrides.containsKey(customEx.id), isFalse);

      // Routine & day edit APIs
      final routine = await store.addCustomRoutine(
        name: 'Travel Express',
        description: 'Quick travel split',
        environment: RoutineEnvironment.hotel,
        days: const [
          TrainingDayTemplate(
            id: 'day_t1',
            name: 'Day 1',
            focus: 'Upper',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_push_up',
                targetSets: 3,
                targetReps: 15,
              ),
            ],
          ),
        ],
      );
      expect(
        await store.updateRoutine(routine.copyWith(name: 'Travel Express v2')),
        isTrue,
      );
      expect(
        await store.updateTrainingDayInRoutine(
          routine.id,
          routine.days.first.copyWith(name: 'Day 1 Updated'),
        ),
        isTrue,
      );
      expect(
        store.routines.firstWhere((r) => r.id == routine.id).days.first.name,
        equals('Day 1 Updated'),
      );
      expect(
        await store.addTrainingDayToRoutine(
          routine.id,
          const TrainingDayTemplate(
            id: 'day_t2',
            name: 'Day 2',
            focus: 'Lower',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_leg_press',
                targetSets: 3,
                targetReps: 10,
              ),
            ],
          ),
        ),
        isTrue,
      );
      expect(
        await store.removeTrainingDayFromRoutine(routine.id, 'day_t1'),
        isTrue,
      );
      // Cannot remove the last remaining training day from a routine.
      expect(
        await store.removeTrainingDayFromRoutine(routine.id, 'day_t2'),
        isFalse,
      );

      // Body metrics add & delete persistence
      final m = await store.addBodyMetric(
        weightKg: 79.2,
        bodyFatPercent: 16.0,
        skeletalMuscleMassKg: 38.8,
      );
      expect(store.bodyMetrics.length, equals(1));
      expect(await store.deleteBodyMetric(m.id), isTrue);
      expect(store.bodyMetrics, isEmpty);
    });

    test(
        'AppThemeMode persists across storage reload and defaults safely to light on legacy snapshots',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: true);
      await store.init();
      expect(store.themeMode, equals(AppThemeMode.light));

      await store.setThemeMode(AppThemeMode.dark);
      expect(store.themeMode, equals(AppThemeMode.dark));

      final reloadedDark = GymStore(storage: storage, seedInitialData: false);
      await reloadedDark.init();
      expect(reloadedDark.themeMode, equals(AppThemeMode.dark));

      await reloadedDark.setThemeMode(AppThemeMode.system);
      final reloadedSystem = GymStore(storage: storage, seedInitialData: false);
      await reloadedSystem.init();
      expect(reloadedSystem.themeMode, equals(AppThemeMode.system));

      // Unrecognized themeMode value defaults safely to light.
      final invalidMap = reloadedSystem.createSnapshot().toJson()
        ..['themeMode'] = 'invalid_theme';
      final invalidParsed = AppStateSnapshot.tryFromJson(invalidMap);
      expect(invalidParsed, isNotNull);
      expect(invalidParsed!.themeMode, equals(AppThemeMode.light));
    });

    test(
        'built-in routines can be deleted, stay deleted across reload, keep at least 1 routine, and restore cleanly',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: true);
      await store.init();
      final initialCount = store.routines.length;
      expect(initialCount, greaterThan(2));
      expect(store.hasMissingBuiltInRoutines, isFalse);

      // Delete the currently active built-in routine.
      final activeId = store.activeRoutineId;
      expect(await store.deleteRoutine(activeId), isTrue);
      expect(store.routines.length, equals(initialCount - 1));
      expect(store.routines.any((r) => r.id == activeId), isFalse);
      expect(store.activeRoutineId, isNot(equals(activeId)));
      expect(store.hasMissingBuiltInRoutines, isTrue);

      // Reload from storage: deleted built-in routine must STAY deleted.
      final reloaded = GymStore(storage: storage, seedInitialData: false);
      await reloaded.init();
      expect(reloaded.routines.length, equals(initialCount - 1));
      expect(reloaded.routines.any((r) => r.id == activeId), isFalse);

      // Delete down to 1 remaining routine, then verify last routine cannot be deleted.
      while (reloaded.routines.length > 1) {
        expect(await reloaded.deleteRoutine(reloaded.routines.last.id), isTrue);
      }
      expect(reloaded.routines.length, equals(1));
      expect(await reloaded.deleteRoutine(reloaded.routines.first.id), isFalse);

      // Restore missing built-in presets cleanly.
      final restoredCount = await reloaded.restoreDefaultRoutines();
      expect(restoredCount, equals(initialCount - 1));
      expect(reloaded.routines.length, equals(initialCount));
      expect(reloaded.hasMissingBuiltInRoutines, isFalse);
    });

    test(
        'reorderTrainingDaysInRoutine and reorderExercisesInActiveSession adjust indices, validate bounds, and persist across reload',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: true);
      await store.init(now: DateTime.utc(2026, 6, 15));

      final routine = store.activeRoutine;
      expect(routine.days.length, greaterThanOrEqualTo(3));
      final origDayIds = routine.days.map((d) => d.id).toList();

      // Move first day (index 0) past second day (ReorderableListView newIndex = 2 -> targetIndex = 1)
      expect(
        await store.reorderTrainingDaysInRoutine(routine.id, 0, 2),
        isTrue,
      );
      expect(
        store.activeRoutine.days.map((d) => d.id).toList(),
        equals([origDayIds[1], origDayIds[0], ...origDayIds.sublist(2)]),
      );

      // Out-of-bounds / no-op rejected cleanly
      expect(
        await store.reorderTrainingDaysInRoutine('missing_routine', 0, 2),
        isFalse,
      );
      expect(
        await store.reorderTrainingDaysInRoutine(routine.id, -1, 1),
        isFalse,
      );
      expect(
        await store.reorderTrainingDaysInRoutine(routine.id, 0, 0),
        isFalse,
      );

      // Active session exercise reordering
      expect(await store.reorderExercisesInActiveSession(0, 2), isFalse);
      await store.startWorkout(store.activeRoutine.days.first);
      final origExIds =
          store.activeSession!.exercises.map((e) => e.exerciseId).toList();
      expect(origExIds.length, greaterThanOrEqualTo(3));

      expect(await store.reorderExercisesInActiveSession(0, 3), isTrue);
      expect(
        store.activeSession!.exercises.map((e) => e.exerciseId).toList(),
        equals([
          origExIds[1],
          origExIds[2],
          origExIds[0],
          ...origExIds.sublist(3),
        ]),
      );
      expect(await store.reorderExercisesInActiveSession(0, 0), isFalse);
      expect(await store.reorderExercisesInActiveSession(-1, 2), isFalse);

      // Verify both reorders persist across reload
      final reloaded = GymStore(storage: storage, seedInitialData: true);
      await reloaded.init(now: DateTime.utc(2026, 6, 15));
      expect(
        reloaded.activeRoutine.days.map((d) => d.id).toList(),
        equals([origDayIds[1], origDayIds[0], ...origDayIds.sublist(2)]),
      );
      expect(
        reloaded.activeSession!.exercises.map((e) => e.exerciseId).toList(),
        equals([
          origExIds[1],
          origExIds[2],
          origExIds[0],
          ...origExIds.sublist(3),
        ]),
      );
    });
  });
}

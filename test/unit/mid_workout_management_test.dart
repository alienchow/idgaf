import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/data/exercise_catalog.dart';
import 'package:ironiq_gym_app/engine/injury_load_engine.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';

void main() {
  group('Mid-workout Busy Gym alternatives', () {
    test(
        'every built-in exercise (all 77+) has valid curated alternatives and >= 3 biomechanically relevant backups with strict cardio/core isolation',
        () async {
      final store = GymStore(storage: InMemoryStorage());
      await store.init();

      final catalogIds =
          ExerciseCatalog.builtInExercises.map((e) => e.id).toSet();
      expect(catalogIds.length, greaterThanOrEqualTo(77));

      for (final exercise in ExerciseCatalog.builtInExercises) {
        final curated = ExerciseCatalog.alternativesFor(exercise.id);
        expect(
          curated.length,
          greaterThanOrEqualTo(3),
          reason: '${exercise.id} should have >= 3 curated alternatives',
        );
        expect(
          curated.toSet().length,
          curated.length,
          reason: '${exercise.id} curated alternatives must not duplicate IDs',
        );
        for (final altId in curated) {
          expect(
            altId,
            isNot(exercise.id),
            reason: '${exercise.id} must not curate itself',
          );
          expect(
            catalogIds.contains(altId),
            isTrue,
            reason: '${exercise.id} curated ID "$altId" missing from catalog',
          );
        }

        final alts = store.getBusyGymAlternatives(exercise.id);
        expect(
          alts.length,
          greaterThanOrEqualTo(3),
          reason:
              '${exercise.name} (${exercise.id}) must return >= 3 alternatives',
        );
        expect(alts.length, lessThanOrEqualTo(8));
        expect(
          alts.any((a) => a.exercise.id == exercise.id),
          isFalse,
          reason: '${exercise.id} must not suggest itself',
        );

        // Strict cardio isolation: cardio <-> resistance must never mix.
        if (exercise.primaryMuscle == MuscleGroup.cardio) {
          for (final alt in alts) {
            expect(
              alt.exercise.primaryMuscle,
              equals(MuscleGroup.cardio),
              reason:
                  'Cardio ${exercise.id} must never leak resistance ${alt.exercise.id}',
            );
          }
        } else {
          for (final alt in alts) {
            expect(
              alt.exercise.primaryMuscle,
              isNot(equals(MuscleGroup.cardio)),
              reason:
                  'Resistance ${exercise.id} must never leak cardio ${alt.exercise.id}',
            );
          }
        }

        // Core zero-pollution: core lifts must only return core alternatives (never calf/shrug padding).
        if (exercise.primaryMuscle == MuscleGroup.core) {
          for (final alt in alts) {
            expect(
              alt.exercise.primaryMuscle,
              equals(MuscleGroup.core),
              reason:
                  'Core ${exercise.id} must not pad with unrelated ${alt.exercise.id}',
            );
          }
        }

        // Non-tautological biomechanical relevance check on top alternative.
        final top = alts.first.exercise;
        final sourceMuscles = {
          exercise.primaryMuscle,
          ...exercise.secondaryMuscles,
        };
        final topMuscles = {top.primaryMuscle, ...top.secondaryMuscles};
        final sourceSubs = subgroupsForExercise(exercise);
        final topSubs = subgroupsForExercise(top);
        final sourceSubSet = {
          ...sourceSubs.directSubgroups,
          ...sourceSubs.synergistSubgroups,
        };
        final topSubSet = {
          ...topSubs.directSubgroups,
          ...topSubs.synergistSubgroups,
        };
        final biomechanicallyRelevant =
            sourceMuscles.intersection(topMuscles).isNotEmpty ||
                sourceSubSet.intersection(topSubSet).isNotEmpty;
        expect(
          biomechanicallyRelevant,
          isTrue,
          reason:
              'Top alternative ${top.id} for ${exercise.id} must share muscle or subgroup overlap',
        );
      }
    });

    test(
        'ranks exact subgroup + movement pattern + modality alternatives without antagonist or wrist-curl inversions',
        () async {
      final store = GymStore(storage: InMemoryStorage());
      await store.init();

      // Side-delt isolation ranks side-delt isolations #1-#2 and side-delt synergists ahead of face pull.
      final latRaiseAlts = store.getBusyGymAlternatives('ex_db_lateral_raise');
      expect(
        latRaiseAlts.take(2).map((a) => a.exercise.id).toSet(),
        containsAll(['ex_cable_lateral_raise', 'ex_machine_lateral_raise']),
      );
      final arnoldIdx =
          latRaiseAlts.indexWhere((a) => a.exercise.id == 'ex_arnold_press');
      final facePullIdx =
          latRaiseAlts.indexWhere((a) => a.exercise.id == 'ex_cable_face_pull');
      expect(arnoldIdx, greaterThanOrEqualTo(0));
      if (facePullIdx >= 0) {
        expect(arnoldIdx, lessThan(facePullIdx));
      }

      // Upper chest incline press ranks incline presses at the top.
      final inclineAlts = store.getBusyGymAlternatives('ex_incline_db_press');
      expect(
        inclineAlts.take(2).map((a) => a.exercise.id).toSet(),
        containsAll(['ex_incline_machine_press', 'ex_incline_barbell_bench']),
      );

      // Back squat ranks quad compounds ahead of calves/hamstrings.
      final squatAlts = store.getBusyGymAlternatives('ex_barbell_back_squat');
      final top3SquatIds = squatAlts.take(3).map((a) => a.exercise.id).toSet();
      expect(
        top3SquatIds.intersection({
          'ex_hack_squat',
          'ex_leg_press',
          'ex_pendulum_squat',
          'ex_bulgarian_split_squat',
          'ex_goblet_squat',
        }).length,
        equals(3),
      );

      // Vertical pull ranks Lat Pulldown #1.
      final pullUpAlts = store.getBusyGymAlternatives('ex_pull_up');
      expect(pullUpAlts.first.exercise.id, equals('ex_lat_pulldown'));

      // Overhead tricep extension ranks DB overhead extension ahead of close-grip bench.
      final ohTriAlts =
          store.getBusyGymAlternatives('ex_overhead_cable_extension');
      expect(ohTriAlts.first.exercise.id, equals('ex_db_overhead_tricep_ext'));

      // Hip abductor must NOT rank antagonist hip adductor #1 (glute/hip-extension top).
      final abductorAlts =
          store.getBusyGymAlternatives('ex_hip_abductor_machine');
      expect(
        abductorAlts.first.exercise.id,
        isNot(equals('ex_hip_adductor_machine')),
      );
      expect(
        abductorAlts.take(3).map((a) => a.exercise.id),
        isNot(contains('ex_hip_adductor_machine')),
      );

      // Hammer curls must rank elbow-flexor curls ahead of wrist curls.
      for (final hammerId in ['ex_hammer_curl', 'ex_incline_hammer_curl']) {
        final hammerAlts = store.getBusyGymAlternatives(hammerId);
        expect(
          hammerAlts.take(3).map((a) => a.exercise.id),
          isNot(contains('ex_reverse_wrist_curl')),
          reason: '$hammerId must rank elbow-flexor curls above wrist curls',
        );
        expect(
          hammerAlts.take(3).map((a) => a.exercise.id),
          isNot(contains('ex_wrist_curl')),
        );
      }

      // Barbell deadlift ranks posterior-chain hinges above barbell rows.
      final dlAlts = store.getBusyGymAlternatives('ex_barbell_deadlift');
      final rdlIdx =
          dlAlts.indexWhere((a) => a.exercise.id == 'ex_romanian_deadlift');
      final backExtIdx =
          dlAlts.indexWhere((a) => a.exercise.id == 'ex_back_extension');
      final rowIdx =
          dlAlts.indexWhere((a) => a.exercise.id == 'ex_barbell_row');
      expect(rdlIdx, inInclusiveRange(0, 2));
      expect(backExtIdx, inInclusiveRange(0, 2));
      if (rowIdx >= 0) {
        expect(rdlIdx, lessThan(rowIdx));
        expect(backExtIdx, lessThan(rowIdx));
      }

      // Low-impact cardio machines stay ahead of jump rope for incline treadmill walk.
      final treadmillAlts =
          store.getBusyGymAlternatives('ex_incline_treadmill_walk');
      expect(treadmillAlts.first.exercise.id, equals('ex_stationary_bike'));
      expect(treadmillAlts[1].exercise.id, equals('ex_rowing_ergometer'));
    });

    test(
        'respects excludeIds, excludedExerciseIds, severe injuries, and works for custom exercises',
        () async {
      final store = GymStore(storage: InMemoryStorage());
      await store.init();

      final customCurl = await store.addCustomExercise(
        name: 'Spider Dumbbell Curl',
        primaryMuscle: MuscleGroup.biceps,
        equipment: EquipmentType.dumbbell,
      );
      final customAlts = store.getBusyGymAlternatives(customCurl.id);
      expect(customAlts.length, greaterThanOrEqualTo(3));
      expect(customAlts.first.exercise.primaryMuscle, MuscleGroup.biceps);

      // excludeIds filters out specified targets cleanly.
      final exclude = {'ex_flat_db_press', 'ex_machine_chest_press'};
      final filtered = store.getBusyGymAlternatives(
        'ex_barbell_bench_press',
        excludeIds: exclude,
      );
      expect(filtered.length, greaterThanOrEqualTo(3));
      for (final alt in filtered) {
        expect(exclude.contains(alt.exercise.id), isFalse);
      }

      // Severe injury blocks contraindicated lifts from appearing.
      await store.upsertActiveInjury(
        ActiveInjury(
          id: 'inj_knee_severe',
          region: BodyRegion.knee,
          severity: 5,
          startedAt: DateTime.utc(2026, 6, 15),
        ),
      );
      final squatSafeAlts =
          store.getBusyGymAlternatives('ex_barbell_back_squat');
      for (final alt in squatSafeAlts) {
        expect(
          InjuryLoadEngine.isExerciseBlockedByInjuries(
            alt.exercise,
            store.userProfile.activeInjuries,
          ),
          isFalse,
        );
      }
    });
  });

  group('Arbitrary mid-workout swap, plate alignment & rest-interval fidelity',
      () {
    test(
        'swapExerciseInActiveSession and addExerciseToActiveSession align both working & warm-up sets to custom plate-loaded base weights',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage);
      await store.init();

      final day = store.activeRoutine.days.first;
      final session = await store.startWorkout(day);
      final originalId = session.exercises.first.exerciseId;
      final activeIds = session.exercises.map((e) => e.exerciseId).toSet();

      // Pick two actual plate-loaded exercises NOT in the active session.
      final plateLoadedPool = ExerciseCatalog.builtInExercises
          .where(
            (e) => !activeIds.contains(e.id) && store.isPlateLoadedExercise(e),
          )
          .toList();
      expect(plateLoadedPool.length, greaterThanOrEqualTo(2));

      final swapTarget = plateLoadedPool[0];
      final addTarget = plateLoadedPool[1];

      // Configure non-round custom base weights (53.0 kg and 33.0 kg) and assert stored.
      await store.setExerciseBaseWeight(swapTarget.id, 53.0);
      await store.setExerciseBaseWeight(addTarget.id, 33.0);
      expect(store.configuredBaseWeightKg(swapTarget.id), equals(53.0));
      expect(store.effectiveBaseWeightKg(swapTarget), equals(53.0));
      expect(store.configuredBaseWeightKg(addTarget.id), equals(33.0));
      expect(store.effectiveBaseWeightKg(addTarget), equals(33.0));

      // 1. Arbitrary swap with warm-ups enabled -> verify exact plate match on ALL sets.
      final swapped = await store.swapExerciseInActiveSession(
        fromExerciseId: originalId,
        toExerciseId: swapTarget.id,
        includeWarmups: true,
      );
      expect(swapped, isTrue);

      final swappedLog = store.activeSession!.exercises.first;
      expect(swappedLog.exerciseId, equals(swapTarget.id));
      expect(swappedLog.swappedFromExerciseId, equals(originalId));
      expect(swappedLog.sets.where((s) => !s.isWarmup), isNotEmpty);
      for (final s in swappedLog.sets) {
        if (s.weightKg > 0) {
          expect(s.weightKg, greaterThanOrEqualTo(53.0));
          final plan = store.plateLoadPlanFor(swapTarget, s.weightKg);
          expect(plan, isNotNull);
          expect(
            plan!.isExactMatch,
            isTrue,
            reason:
                'Swapped set weight ${s.weightKg} kg (isWarmup=${s.isWarmup}) must be exact plate match for base 53.0 kg',
          );
        }
      }

      // 2. Mid-workout add with warm-ups enabled -> verify exact plate match on ALL sets.
      final added = await store.addExerciseToActiveSession(
        addTarget.id,
        setsCount: 3,
        includeWarmups: true,
      );
      expect(added, isTrue);
      final addedLog = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == addTarget.id);
      expect(addedLog.sets.where((s) => !s.isWarmup).length, equals(3));
      for (final s in addedLog.sets) {
        if (s.weightKg > 0) {
          expect(s.weightKg, greaterThanOrEqualTo(33.0));
          final plan = store.plateLoadPlanFor(addTarget, s.weightKg);
          expect(plan, isNotNull);
          expect(
            plan!.isExactMatch,
            isTrue,
            reason:
                'Added set weight ${s.weightKg} kg (isWarmup=${s.isWarmup}) must be exact plate match for base 33.0 kg',
          );
        }
      }

      // 3. 1-tap restore brings back original exercise (also supports includeWarmups).
      final restored = await store.restoreSwappedExercise(
        swapTarget.id,
        includeWarmups: true,
      );
      expect(restored, isTrue);
      final restoredLog = store.activeSession!.exercises.first;
      expect(restoredLog.exerciseId, equals(originalId));
      expect(restoredLog.swappedFromExerciseId, isNull);
    });

    test(
        'arbitrary isolation -> heavy lower compound swap upgrades rest interval and restore recovers template rest',
        () async {
      final store = GymStore(storage: InMemoryStorage());
      await store.init();

      final day = store.activeRoutine.days.first;
      final session = await store.startWorkout(day);

      // Find an isolation exercise in the session (or add one if needed).
      final isoLog = session.exercises.firstWhere(
        (l) => !isCompoundExercise(store.exerciseById(l.exerciseId)!),
        orElse: () => session.exercises.last,
      );
      final isoId = isoLog.exerciseId;
      final templateRest = day.exercises
          .firstWhere((e) => e.exerciseId == isoId)
          .restSeconds;

      // Pick a heavy lower compound not in the active session.
      final heavyLower = ExerciseCatalog.builtInExercises.firstWhere(
        (e) =>
            !session.exercises.any((l) => l.exerciseId == e.id) &&
            isHeavyLowerOrAxialCompound(e),
      );

      final swapped = await store.swapExerciseInActiveSession(
        fromExerciseId: isoId,
        toExerciseId: heavyLower.id,
      );
      expect(swapped, isTrue);
      final swappedLog = store.activeSession!.exercises
          .firstWhere((l) => l.exerciseId == heavyLower.id);
      for (final s in swappedLog.sets.where((s) => !s.isWarmup)) {
        expect(
          s.restSeconds,
          greaterThanOrEqualTo(150),
          reason:
              'Swapping to heavy lower compound ${heavyLower.id} must enforce >= 150s rest',
        );
      }

      // Restore recovers original routine template restSeconds.
      final restored = await store.restoreSwappedExercise(heavyLower.id);
      expect(restored, isTrue);
      final restoredLog = store.activeSession!.exercises
          .firstWhere((l) => l.exerciseId == isoId);
      for (final s in restoredLog.sets.where((s) => !s.isWarmup)) {
        expect(s.restSeconds, equals(templateRest));
      }
    });
  });

  group('Safe mid-workout delete + full undo restore', () {
    test(
        'undo after swap + completed sets restores exact index, swappedFromExerciseId, completed set, and 1-tap restore still works',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage);
      await store.init();

      final day = store.activeRoutine.days.first;
      final session = await store.startWorkout(day);
      expect(session.exercises.length, greaterThanOrEqualTo(2));

      const targetIdx = 1;
      final originalId = session.exercises[targetIdx].exerciseId;
      final backup = store.getBusyGymAlternatives(originalId).first.exercise;

      // 1. Swap slot #1 to backup, then complete set #1 with custom numbers.
      expect(
        await store.swapExerciseInActiveSession(
          fromExerciseId: originalId,
          toExerciseId: backup.id,
        ),
        isTrue,
      );
      final swappedLog = store.activeSession!.exercises[targetIdx];
      final firstWorking = swappedLog.sets.firstWhere((s) => !s.isWarmup);
      await store.updateActiveSet(
        exerciseId: backup.id,
        setId: firstWorking.id,
        weightKg: 65.0,
        actualReps: 11,
        completed: true,
      );

      // 2. Delete with undo -> verify removed and snapshot captures swap metadata.
      final snapshot = await store.removeExerciseFromActiveSessionWithUndo(
        backup.id,
      );
      expect(snapshot, isNotNull);
      expect(snapshot!.index, equals(targetIdx));
      expect(snapshot.swappedFromExerciseId, equals(originalId));
      expect(snapshot.anchor, isNotNull);

      // 3. Undo restore -> exact index, completed set, swap metadata, and reload persistence.
      expect(await store.restoreRemovedActiveExercise(snapshot), isTrue);
      final restoredLog = store.activeSession!.exercises[targetIdx];
      expect(restoredLog.exerciseId, equals(backup.id));
      expect(restoredLog.swappedFromExerciseId, equals(originalId));
      final restoredSet =
          restoredLog.sets.firstWhere((s) => s.id == firstWorking.id);
      expect(restoredSet.completed, isTrue);
      expect(restoredSet.weightKg, equals(65.0));
      expect(restoredSet.actualReps, equals(11));

      // 4. 1-tap restoreSwappedExercise still works after undo!
      expect(await store.restoreSwappedExercise(backup.id), isTrue);
      expect(
        store.activeSession!.exercises[targetIdx].exerciseId,
        equals(originalId),
      );
      expect(
        store.activeSession!.exercises[targetIdx].swappedFromExerciseId,
        isNull,
      );
    });

    test(
        'restoreRemovedActiveExercise rejects stale/invalid snapshots and respects AI-OFF toggle between delete and undo',
        () async {
      final store = GymStore(storage: InMemoryStorage());
      await store.init();

      final day = store.activeRoutine.days.first;
      await store.startWorkout(day);

      // 1. Toggle AI OFF between delete and undo -> stale AI sequential targets must NOT be re-injected.
      final targetId = store.activeSession!.exercises[1].exerciseId;
      expect(store.activeSessionSetTargets[targetId], isNotNull);
      final snap = await store.removeExerciseFromActiveSessionWithUndo(targetId);
      expect(snap, isNotNull);

      await store.setAiRecommendationsEnabled(false);
      expect(await store.restoreRemovedActiveExercise(snap!), isTrue);
      expect(store.activeSessionSetTargets[targetId], isNull);
      expect(store.activeSessionAiDisabledExerciseIds, isNot(contains(targetId)));

      // 2. Rejects restore if exercise was already re-added.
      final snap2 = await store.removeExerciseFromActiveSessionWithUndo(targetId);
      expect(snap2, isNotNull);
      expect(await store.addExerciseToActiveSession(targetId), isTrue);
      expect(await store.restoreRemovedActiveExercise(snap2!), isFalse);

      // 3. Rejects restore if custom exercise was deleted before undo.
      final customEx = await store.addCustomExercise(
        name: 'Temporary Custom Curl',
        primaryMuscle: MuscleGroup.biceps,
        equipment: EquipmentType.dumbbell,
      );
      expect(await store.addExerciseToActiveSession(customEx.id), isTrue);
      final customSnap =
          await store.removeExerciseFromActiveSessionWithUndo(customEx.id);
      expect(customSnap, isNotNull);
      await store.deleteCustomExercise(customEx.id);
      expect(await store.restoreRemovedActiveExercise(customSnap!), isFalse);

      // 4. Rejects restore across a different session ID.
      await store.cancelActiveWorkout();
      await store.startWorkout(day);
      expect(await store.restoreRemovedActiveExercise(snap), isFalse);
    });

    test('cannot remove the last remaining exercise in an active session',
        () async {
      final store = GymStore(storage: InMemoryStorage());
      await store.init();

      final day = store.activeRoutine.days.first;
      await store.startWorkout(day);

      while (store.activeSession!.exercises.length > 1) {
        final id = store.activeSession!.exercises.last.exerciseId;
        final snap = await store.removeExerciseFromActiveSessionWithUndo(id);
        expect(snap, isNotNull);
      }

      final lastId = store.activeSession!.exercises.single.exerciseId;
      expect(
        await store.removeExerciseFromActiveSessionWithUndo(lastId),
        isNull,
      );
      expect(store.activeSession!.exercises.length, equals(1));
    });
  });

  group('Flexible mid-workout add exercise & AI-OFF parity', () {
    test(
        'addExerciseToActiveSession prevents duplicates, re-adds deleted exercises, and supports alsoAddToRoutineDay without duplicating template entries',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage);
      await store.init();

      final day = store.activeRoutine.days.first;
      final session = await store.startWorkout(day);
      final activeIds = session.exercises.map((e) => e.exerciseId).toSet();

      // Duplicate add of existing active exercise returns false.
      expect(
        await store.addExerciseToActiveSession(session.exercises.first.exerciseId),
        isFalse,
      );

      // 1. Add a new exercise today-only (default alsoAddToRoutineDay: false).
      final todayOnlyEx = ExerciseCatalog.builtInExercises.firstWhere(
        (e) =>
            !activeIds.contains(e.id) &&
            e.primaryMuscle != MuscleGroup.cardio,
      );
      expect(
        await store.addExerciseToActiveSession(
          todayOnlyEx.id,
          setsCount: 4,
          desiredReps: 10,
        ),
        isTrue,
      );
      final addedLog = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == todayOnlyEx.id);
      expect(addedLog.totalWorkingSets, equals(4));
      expect(addedLog.desiredReps, equals(10));
      expect(store.activeSessionSetTargets[todayOnlyEx.id]?.length, equals(4));
      expect(
        store.activeRoutine.days
            .firstWhere((d) => d.id == day.id)
            .exercises
            .any((e) => e.exerciseId == todayOnlyEx.id),
        isFalse,
      );

      // 2. Delete & re-add cleanly (also verifying no routine duplicate when re-adding a template exercise with alsoAddToRoutineDay: true).
      final templateExId = session.exercises[1].exerciseId;
      expect(await store.removeExerciseFromActiveSession(templateExId), isTrue);
      expect(
        await store.addExerciseToActiveSession(
          templateExId,
          alsoAddToRoutineDay: true,
        ),
        isTrue,
      );
      final templateMatches = store.activeRoutine.days
          .firstWhere((d) => d.id == day.id)
          .exercises
          .where((e) => e.exerciseId == templateExId)
          .length;
      expect(templateMatches, equals(1));

      // 3. Add another new exercise with alsoAddToRoutineDay: true -> persists in both session & routine day.
      final permEx = ExerciseCatalog.builtInExercises.firstWhere(
        (e) =>
            !store.activeSession!.exercises.any((l) => l.exerciseId == e.id) &&
            e.primaryMuscle != MuscleGroup.cardio,
      );
      expect(
        await store.addExerciseToActiveSession(
          permEx.id,
          setsCount: 3,
          desiredReps: 12,
          alsoAddToRoutineDay: true,
        ),
        isTrue,
      );

      final reloaded = GymStore(storage: storage);
      await reloaded.init();
      expect(
        reloaded.activeRoutine.days
            .firstWhere((d) => d.id == day.id)
            .exercises
            .any((e) => e.exerciseId == permEx.id),
        isTrue,
      );
      expect(
        reloaded.activeSession!.exercises.any((e) => e.exerciseId == permEx.id),
        isTrue,
      );
    });

    test(
        'AI-OFF parity: addExerciseToActiveSession and swapExerciseInActiveSession seed previousWorkoutNumbersFor without AI sequential targets',
        () async {
      final store = GymStore(storage: InMemoryStorage());
      await store.init();
      await store.setAiRecommendationsEnabled(false);

      final day = store.activeRoutine.days.first;
      await store.startWorkout(day);

      // Remove an exercise that has seeded history (e.g. ex_barbell_bench_press), then re-add it with AI OFF.
      final benchId = store.activeSession!.exercises
          .firstWhere((e) => store.historyForExercise(e.exerciseId).isNotEmpty)
          .exerciseId;
      final expectedPrev = store.previousWorkoutNumbersFor(benchId);
      expect(expectedPrev.hasHistory, isTrue);

      expect(await store.removeExerciseFromActiveSession(benchId), isTrue);
      expect(
        await store.addExerciseToActiveSession(benchId, includeWarmups: false),
        isTrue,
      );
      final reAddedLog = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == benchId);
      expect(reAddedLog.sets.first.weightKg, equals(expectedPrev.weightKg));
      expect(reAddedLog.sets.first.targetReps, equals(expectedPrev.reps));
      expect(store.activeSessionSetTargets[benchId], isNull);

      // Swap another exercise to a historical exercise with AI OFF -> uses previousWorkoutNumbersFor, no AI targets.
      final swapFromId = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId != benchId)
          .exerciseId;
      final historicalTarget = ExerciseCatalog.builtInExercises.firstWhere(
        (e) =>
            !store.activeSession!.exercises.any((l) => l.exerciseId == e.id) &&
            store.historyForExercise(e.id).isNotEmpty,
      );
      final targetPrev = store.previousWorkoutNumbersFor(historicalTarget.id);
      expect(
        await store.swapExerciseInActiveSession(
          fromExerciseId: swapFromId,
          toExerciseId: historicalTarget.id,
        ),
        isTrue,
      );
      final swappedLog = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == historicalTarget.id);
      expect(swappedLog.sets.first.weightKg, equals(targetPrev.weightKg));
      expect(swappedLog.sets.first.targetReps, equals(targetPrev.reps));
      expect(store.activeSessionSetTargets[historicalTarget.id], isNull);
    });
  });
}

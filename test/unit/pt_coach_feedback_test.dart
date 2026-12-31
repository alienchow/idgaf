import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/agent/agent_paste_protocol.dart';
import 'package:ironiq_gym_app/data/exercise_catalog.dart';
import 'package:ironiq_gym_app/data/preset_templates.dart';
import 'package:ironiq_gym_app/engine/hypertrophy_science_engine.dart';
import 'package:ironiq_gym_app/engine/routine_evolution_engine.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';
import 'package:ironiq_gym_app/storage/fitnotes_csv.dart';

void main() {
  const science = HypertrophyScienceEngine();
  final catalog = ExerciseCatalog.builtInExercises;

  group('P0.1 — Injury / Contraindication Guardrails', () {
    test(
        'update_profile rejects invalid/typo patterns, canonicalizes camelCase/uppercase, enforces >100 cap, and hard-filters Coach AI gaps, evolution swaps, and busy-gym backups non-vacuously',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: false);
      await store.init();

      // Reject unknown/typo contraindication pattern fail-fast
      final badPattern = await store.agentController.executeCommand(
        'update_profile',
        {
          'excludedPatterns': ['no_heavy_hinges'], // typo
        },
      );
      expect(badPattern.ok, isFalse);
      expect(badPattern.error, contains('no_heavy_hinge'));

      // Reject >100 items fail-fast
      final tooMany = await store.agentController.executeCommand(
        'update_profile',
        {
          'excludedExerciseIds': List.generate(101, (i) => 'ex_id_$i'),
        },
      );
      expect(tooMany.ok, isFalse);

      // Canonicalize camelCase & uppercase into canonical snake_case
      final updateRes = await store.agentController.executeCommand(
        'update_profile',
        {
          'excludedPatterns': ['noDeepSquat', 'NO_HEAVY_HINGE', 'no_knee_shear'],
          'excludedExerciseIds': ['ex_bulgarian_split_squat', 'ex_barbell_deadlift'],
        },
      );
      expect(updateRes.ok, isTrue);
      expect(
        store.userProfile.excludedPatterns,
        equals(['no_deep_squat', 'no_heavy_hinge', 'no_knee_shear']),
      );
      expect(
        store.userProfile.excludedExerciseIds,
        containsAll(['ex_bulgarian_split_squat', 'ex_barbell_deadlift']),
      );

      // Defense in depth: isExerciseContraindicated normalizes non-canonical input too
      expect(
        isExerciseContraindicated(
          ExerciseCatalog.byId['ex_barbell_back_squat']!,
          excludedPatterns: const ['noDeepSquat'],
        ),
        isTrue,
      );

      // Verify persistence across reload
      final reloaded = GymStore(storage: storage, seedInitialData: false);
      await reloaded.init();
      expect(
        reloaded.userProfile.excludedPatterns,
        equals(store.userProfile.excludedPatterns),
      );
      expect(
        reloaded.userProfile.excludedExerciseIds,
        equals(store.userProfile.excludedExerciseIds),
      );

      // 1. Hard filter in HypertrophyScienceEngine.detectSubgroupGaps (non-vacuous!)
      final routine = Routine(
        id: 'r_injury_safe',
        name: 'Knee/Hip Safe Routine',
        description: 'Minimal routine with quad/hinge gaps',
        environment: RoutineEnvironment.gym,
        createdAt: DateTime.utc(2026, 6, 1),
        days: const [
          TrainingDayTemplate(
            id: 'd1',
            name: 'Day 1',
            focus: 'Full Body',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_machine_chest_press',
                targetSets: 3,
                targetReps: 10,
                restSeconds: 120,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_lat_pulldown',
                targetSets: 3,
                targetReps: 10,
                restSeconds: 120,
              ),
            ],
          ),
        ],
      );

      final report = science.generateReport(
        activeRoutine: routine,
        sessions: const [],
        catalog: catalog,
        userProfile: store.userProfile,
        rawTrainingPhase: 'Maintain / Recomp',
      );
      expect(report.subgroupSuggestions, isNotEmpty);
      for (final suggestion in report.subgroupSuggestions) {
        final ex = ExerciseCatalog.byId[suggestion.recommendedExerciseId]!;
        expect(
          isExerciseContraindicated(
            ex,
            excludedPatterns: store.userProfile.excludedPatterns,
            excludedExerciseIds: store.userProfile.excludedExerciseIds,
          ),
          isFalse,
          reason:
              'Contraindicated exercise ${ex.id} must NEVER be suggested by Coach AI',
        );
      }

      // 2. Hard filter in GymStore.getBusyGymAlternatives (compare before vs after!)
      final cleanStore = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await cleanStore.init();
      final unfilteredBackups =
          cleanStore.getBusyGymAlternatives('ex_leg_press', limit: 15);
      expect(
        unfilteredBackups.any(
          (a) =>
              a.exercise.id == 'ex_barbell_back_squat' ||
              a.exercise.id == 'ex_hack_squat' ||
              a.exercise.id == 'ex_bulgarian_split_squat',
        ),
        isTrue,
      );

      final backups = store.getBusyGymAlternatives('ex_leg_press', limit: 15);
      expect(backups, isNotEmpty);
      for (final alt in backups) {
        expect(
          isExerciseContraindicated(
            alt.exercise,
            excludedPatterns: store.userProfile.excludedPatterns,
            excludedExerciseIds: store.userProfile.excludedExerciseIds,
          ),
          isFalse,
          reason:
              'Busy-gym backup ${alt.exercise.id} violates user contraindications',
        );
      }

      // 3. Hard filter in RoutineEvolutionEngine._pickReplacement (non-vacuous!)
      final now = DateTime.utc(2026, 10, 1);
      final legRoutine = Routine(
        id: 'r_evo_legs',
        name: 'Legs Evolution',
        description: 'Test',
        environment: RoutineEnvironment.gym,
        createdAt: DateTime.utc(2026, 1, 1),
        days: const [
          TrainingDayTemplate(
            id: 'd_legs',
            name: 'Leg Day',
            focus: 'Legs',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_leg_press',
                targetSets: 3,
                targetReps: 10,
                restSeconds: 150,
              ),
            ],
          ),
        ],
      );
      final plateauSessions = List.generate(8, (i) {
        final dt = now.subtract(Duration(days: (7 - i) * 18));
        return WorkoutSession(
          id: 'sess_$i',
          routineId: legRoutine.id,
          trainingDayId: 'd_legs',
          dayName: 'Leg Day',
          startedAt: dt,
          completedAt: dt.add(const Duration(minutes: 45)),
          exercises: [
            WorkoutExerciseLog(
              id: 'log_$i',
              exerciseId: 'ex_leg_press',
              desiredReps: 10,
              sets: [
                SetEntry(
                  id: 's_${i}_1',
                  setNumber: 1,
                  weightKg: 140.0 - (i >= 4 ? 5.0 : 0.0),
                  targetReps: 10,
                  actualReps: i >= 4 ? 8 : 10,
                  rpe: 9.5,
                  completed: true,
                ),
              ],
            ),
          ],
        );
      });

      final evoReport = const RoutineEvolutionEngine().evaluateRoutine(
        routine: legRoutine,
        sessions: plateauSessions,
        catalog: catalog,
        excludedPatterns: store.userProfile.excludedPatterns.toSet(),
        excludedExerciseIds: store.userProfile.excludedExerciseIds.toSet(),
        now: now,
      );
      expect(evoReport.swapCandidates, isNotEmpty);
      for (final eval in evoReport.swapCandidates) {
        final rep = ExerciseCatalog.byId[eval.recommendedReplacementId!]!;
        expect(
          isExerciseContraindicated(
            rep,
            excludedPatterns: store.userProfile.excludedPatterns,
            excludedExerciseIds: store.userProfile.excludedExerciseIds,
          ),
          isFalse,
        );
      }

      // 4. Revert update_profile restores empty contraindications
      final revertRes = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': updateRes.auditId!},
      );
      expect(revertRes.ok, isTrue);
      expect(store.userProfile.excludedPatterns, isEmpty);
      expect(store.userProfile.excludedExerciseIds, isEmpty);
    });
  });

  group('P0.2 — Safe Exercise Sequencing & Rest Defaults', () {
    test(
        'heavy lower/axial compounds insert in Block 1 before isolations with >=150s rest and upper compounds get >=120s rest',
        () async {
      final catalogById = ExerciseCatalog.byId;
      final isolationHeavyDay = [
        const TrainingDayExercise(
          exerciseId: 'ex_leg_press',
          targetSets: 3,
          targetReps: 10,
          restSeconds: 150,
        ),
        const TrainingDayExercise(
          exerciseId: 'ex_cable_lateral_raise',
          targetSets: 3,
          targetReps: 14,
          restSeconds: 60,
        ),
        const TrainingDayExercise(
          exerciseId: 'ex_cable_tricep_pushdown',
          targetSets: 3,
          targetReps: 12,
          restSeconds: 60,
        ),
      ];

      final rdl = catalogById['ex_romanian_deadlift']!;
      final rdlInsertIdx = HypertrophyScienceEngine.computeSafeInsertIndex(
        dayExercises: isolationHeavyDay,
        toInsert: rdl,
        catalogById: catalogById,
      );
      expect(rdlInsertIdx, equals(1)); // Immediately after leg_press, BEFORE isolations!
      expect(recommendedRestSecondsFor(rdl), greaterThanOrEqualTo(150));

      final inclinePress = catalogById['ex_incline_db_press']!;
      final upperInsertIdx = HypertrophyScienceEngine.computeSafeInsertIndex(
        dayExercises: isolationHeavyDay,
        toInsert: inclinePress,
        catalogById: catalogById,
      );
      expect(upperInsertIdx, equals(1)); // Before isolations
      expect(recommendedRestSecondsFor(inclinePress), greaterThanOrEqualTo(120));

      // Verify add_routine_exercise defaults compound insert index & rest and supports explicit insertIndex
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init();
      final day = store.activeRoutine.days.first;

      final addRes = await store.agentController.executeCommand(
        'add_routine_exercise',
        {
          'dayId': day.id,
          'exerciseId': 'ex_romanian_deadlift',
          'targetSets': 3,
          'targetReps': 8,
        },
      );
      expect(addRes.ok, isTrue);
      expect(addRes.data!['insertIndex'], equals(0));
      expect(
        (addRes.data!['exercise'] as Map)['restSeconds'],
        greaterThanOrEqualTo(150),
      );

      // Explicit insertIndex works
      final explicitRes = await store.agentController.executeCommand(
        'add_routine_exercise',
        {
          'dayId': day.id,
          'exerciseId': 'ex_cable_crunch',
          'targetSets': 3,
          'targetReps': 15,
          'insertIndex': 2,
        },
      );
      expect(explicitRes.ok, isTrue);
      expect(explicitRes.data!['insertIndex'], equals(2));
    });
  });

  group('P0.3 — Same-Day Biomechanical Redundancy Check', () {
    test(
        'blocks ex_db_overhead_tricep_ext on a day with ex_overhead_cable_extension in both detectSubgroupGaps and RoutineEvolutionEngine._pickReplacement non-vacuously',
        () {
      final overheadCable = ExerciseCatalog.byId['ex_overhead_cable_extension']!;
      final overheadDb = ExerciseCatalog.byId['ex_db_overhead_tricep_ext']!;
      final skullCrusher = ExerciseCatalog.byId['ex_skull_crusher']!;

      // Direct biomechanical check: same primaryMuscle + same overhead_tricep_ext pattern -> blocked!
      expect(
        isBiomechanicallyRedundantOnDay(overheadDb, [overheadCable]),
        isTrue,
      );
      // Distinct lying extension pattern -> allowed!
      expect(
        isBiomechanicallyRedundantOnDay(skullCrusher, [overheadCable]),
        isFalse,
      );

      // 1a. On a 1-day routine with ex_overhead_cable_extension, ex_db_overhead_tricep_ext
      // is the only other direct tricepsLongHead lift and MUST be blocked on that same day.
      final oneDayRoutine = Routine(
        id: 'r_tricep_1day',
        name: 'Tricep 1-Day Test',
        description: 'Single-day routine with 2 sets of overhead cable extension',
        environment: RoutineEnvironment.gym,
        createdAt: DateTime.utc(2026, 6, 1),
        days: const [
          TrainingDayTemplate(
            id: 'd1',
            name: 'Push Day',
            focus: 'Push',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_overhead_cable_extension',
                targetSets: 2,
                targetReps: 12,
                restSeconds: 75,
              ),
            ],
          ),
        ],
      );
      final oneDayVols = science.computeFractionalWeeklyVolume(
        activeRoutine: oneDayRoutine,
        sessions: const [],
        catalog: catalog,
        subgroupBiases: const {'tricepsLongHead': 1.5},
      );
      final oneDaySuggestions = science.detectSubgroupGaps(
        activeRoutine: oneDayRoutine,
        muscleVolumes: oneDayVols,
        catalog: catalog,
        subgroupBiases: const {'tricepsLongHead': 1.5},
        maxSuggestions: 10,
      );
      expect(
        oneDaySuggestions
            .where((s) => s.subgroup == MuscleSubgroup.tricepsLongHead),
        isEmpty,
        reason:
            'Must block ex_db_overhead_tricep_ext on the same day as ex_overhead_cable_extension',
      );

      // 1b. On a 2-day routine (d1 has ex_overhead_cable_extension, d2 does not),
      // detectSubgroupGaps non-vacuously routes ex_db_overhead_tricep_ext to d2, NEVER d1!
      final twoDayRoutine = Routine(
        id: 'r_tricep_2day',
        name: 'Tricep 2-Day Test',
        description: 'Two-day routine',
        environment: RoutineEnvironment.gym,
        createdAt: DateTime.utc(2026, 6, 1),
        days: const [
          TrainingDayTemplate(
            id: 'd1',
            name: 'Push A',
            focus: 'Push',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_overhead_cable_extension',
                targetSets: 2,
                targetReps: 12,
                restSeconds: 75,
              ),
            ],
          ),
          TrainingDayTemplate(
            id: 'd2',
            name: 'Push B',
            focus: 'Push',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_barbell_bench_press',
                targetSets: 3,
                targetReps: 8,
                restSeconds: 150,
              ),
            ],
          ),
        ],
      );
      final twoDayVols = science.computeFractionalWeeklyVolume(
        activeRoutine: twoDayRoutine,
        sessions: const [],
        catalog: catalog,
        subgroupBiases: const {'tricepsLongHead': 1.5},
      );
      final twoDaySuggestions = science.detectSubgroupGaps(
        activeRoutine: twoDayRoutine,
        muscleVolumes: twoDayVols,
        catalog: catalog,
        subgroupBiases: const {'tricepsLongHead': 1.5},
        maxSuggestions: 10,
      );
      final triOnTwoDay = twoDaySuggestions
          .where((s) => s.subgroup == MuscleSubgroup.tricepsLongHead)
          .toList();
      expect(triOnTwoDay, isNotEmpty);
      expect(triOnTwoDay.first.targetDayId, equals('d2'));
      expect(
        triOnTwoDay.first.recommendedExerciseId,
        anyOf('ex_overhead_cable_extension', 'ex_db_overhead_tricep_ext'),
      );

      // 2. RoutineEvolutionEngine._pickReplacement skips same-day redundant replacement non-vacuously
      final now = DateTime.utc(2026, 10, 1);
      final evoRoutine = Routine(
        id: 'r_evo_tri',
        name: 'Triceps Evolution',
        description: 'Pushdown plateaued on a day that already has overhead cable ext',
        environment: RoutineEnvironment.gym,
        createdAt: DateTime.utc(2026, 1, 1),
        days: const [
          TrainingDayTemplate(
            id: 'd_tri',
            name: 'Arms',
            focus: 'Triceps',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_cable_tricep_pushdown',
                targetSets: 3,
                targetReps: 12,
                restSeconds: 75,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_overhead_cable_extension',
                targetSets: 3,
                targetReps: 12,
                restSeconds: 75,
              ),
            ],
          ),
        ],
      );
      final plateauSessions = List.generate(8, (i) {
        final dt = now.subtract(Duration(days: (7 - i) * 18));
        return WorkoutSession(
          id: 'tri_sess_$i',
          routineId: evoRoutine.id,
          trainingDayId: 'd_tri',
          dayName: 'Arms',
          startedAt: dt,
          completedAt: dt.add(const Duration(minutes: 40)),
          exercises: [
            WorkoutExerciseLog(
              id: 'tri_log_$i',
              exerciseId: 'ex_cable_tricep_pushdown',
              desiredReps: 12,
              sets: [
                SetEntry(
                  id: 'tri_s_$i',
                  setNumber: 1,
                  weightKg: 30.0 - (i >= 4 ? 2.5 : 0.0),
                  targetReps: 12,
                  actualReps: i >= 4 ? 9 : 12,
                  rpe: 9.5,
                  completed: true,
                ),
              ],
            ),
          ],
        );
      });
      final evo = const RoutineEvolutionEngine().evaluateRoutine(
        routine: evoRoutine,
        sessions: plateauSessions,
        catalog: catalog,
        now: now,
      );
      expect(evo.swapCandidates, isNotEmpty);
      expect(
        evo.swapCandidates.first.recommendedReplacementId,
        isNot(equals('ex_db_overhead_tricep_ext')),
      );
    });
  });

  group('P1.4 — Native Superset & Final-Set Drop Schema, Volume Credit & Duration Compression', () {
    test(
        'TrainingDayExercise JSON round-trips supersetGroupId/finalSetDrop, finalSetDrop adds +1.0 effective set (+1.0 direct / +0.5 synergist), and supersets compress liftingMinutes separately from cardio',
        () async {
      final slot = const TrainingDayExercise(
        exerciseId: 'ex_incline_db_curl',
        targetSets: 3,
        targetReps: 10,
        restSeconds: 90,
        supersetGroupId: 'A',
        finalSetDrop: true,
      );
      final roundTripped = TrainingDayExercise.fromJson(slot.toJson());
      expect(roundTripped.supersetGroupId, equals('A'));
      expect(roundTripped.finalSetDrop, isTrue);

      // Backwards compatibility when fields are omitted
      final legacy = TrainingDayExercise.fromJson(const {
        'exerciseId': 'ex_cable_curl',
        'targetSets': 3,
        'targetReps': 12,
      });
      expect(legacy.supersetGroupId, isNull);
      expect(legacy.finalSetDrop, isFalse);

      // Volume credit: 3 sets + finalSetDrop -> 4.0 direct bicepsBrachii & 2.0 synergist brachialisForearms
      final dropRoutine = Routine(
        id: 'r_drop',
        name: 'Drop Routine',
        description: 'Test',
        environment: RoutineEnvironment.gym,
        createdAt: DateTime.utc(2026, 6, 1),
        days: [
          TrainingDayTemplate(
            id: 'd1',
            name: 'Arms',
            focus: 'Arms',
            warmupCardio: const CardioBlock(
              id: 'w1',
              phase: CardioPhase.warmup,
              type: CardioType.inclineWalk,
              targetMinutes: 8,
            ),
            postCardio: const CardioBlock(
              id: 'p1',
              phase: CardioPhase.cooldown,
              type: CardioType.inclineWalk,
              targetMinutes: 15,
            ),
            exercises: [
              slot,
              const TrainingDayExercise(
                exerciseId: 'ex_cable_tricep_pushdown',
                targetSets: 3,
                targetReps: 12,
                restSeconds: 90,
                supersetGroupId: 'A',
              ),
            ],
          ),
        ],
      );

      final vols = science.computeFractionalWeeklyVolume(
        activeRoutine: dropRoutine,
        sessions: const [],
        catalog: catalog,
      );
      final bicepsVol = vols.firstWhere((v) => v.muscle == MuscleGroup.biceps);
      expect(bicepsVol.plannedDirectSets, closeTo(4.0, 0.01));
      final brachialis = bicepsVol.subgroups
          .firstWhere((s) => s.subgroup == MuscleSubgroup.brachialisForearms);
      expect(brachialis.plannedSynergistSets, closeTo(4.0, 0.01));
      expect(brachialis.plannedFractionalSets, closeTo(2.0, 0.01));

      // Superset duration compression vs straight sets, with cardio separated
      final supersetEstimate = science.estimateDayDuration(dropRoutine.days.first);
      final straightDay = dropRoutine.days.first.copyWith(
        exercises: dropRoutine.days.first.exercises
            .map((e) => e.copyWith(clearSupersetGroupId: true))
            .toList(),
      );
      final straightEstimate = science.estimateDayDuration(straightDay);

      expect(supersetEstimate.supersetPairCount, equals(1));
      expect(supersetEstimate.effectiveSetsWithDrops, equals(7));
      expect(supersetEstimate.liftingMinutes, lessThan(straightEstimate.liftingMinutes));
      expect(supersetEstimate.warmupCardioMinutes, equals(8));
      expect(supersetEstimate.postCardioMinutes, equals(15));
      expect(
        supersetEstimate.totalMinutes,
        equals(
          supersetEstimate.liftingMinutes +
              supersetEstimate.warmupCardioMinutes +
              supersetEstimate.postCardioMinutes,
        ),
      );

      // AgentController update_routine_exercise sets & clears supersetGroupId and toggles finalSetDrop
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init();
      final day = store.activeRoutine.days.first;
      final exId = day.exercises.first.exerciseId;
      final upd = await store.agentController.executeCommand(
        'update_routine_exercise',
        {
          'dayId': day.id,
          'exerciseId': exId,
          'supersetGroupId': 'SS1',
          'finalSetDrop': true,
        },
      );
      expect(upd.ok, isTrue);
      final updatedSlot = store.activeRoutine.days.first.exercises
          .firstWhere((e) => e.exerciseId == exId);
      expect(updatedSlot.supersetGroupId, equals('SS1'));
      expect(updatedSlot.finalSetDrop, isTrue);

      final clearRes = await store.agentController.executeCommand(
        'update_routine_exercise',
        {
          'dayId': day.id,
          'exerciseId': exId,
          'supersetGroupId': null,
          'finalSetDrop': false,
        },
      );
      expect(clearRes.ok, isTrue);
      final clearedSlot = store.activeRoutine.days.first.exercises
          .firstWhere((e) => e.exerciseId == exId);
      expect(clearedSlot.supersetGroupId, isNull);
      expect(clearedSlot.finalSetDrop, isFalse);
    });
  });

  group('P1.5 — Session Budget Caps & Cut Phase Volume Scaling', () {
    test(
        'Cut Phase scales volume target windows by 0.75x and maxSetsPerDay / maxSessionMinutes force volume-neutral swaps instead of adds',
        () async {
      final routine = Routine(
        id: 'r_budget',
        name: 'Capped Push Day',
        description: 'At 12 sets with saturated lateral/medial triceps and 0 long head',
        environment: RoutineEnvironment.gym,
        createdAt: DateTime.utc(2026, 6, 1),
        days: const [
          TrainingDayTemplate(
            id: 'd1',
            name: 'Arm & Chest Day',
            focus: 'Chest & Triceps',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_weighted_dip',
                targetSets: 4,
                targetReps: 8,
                restSeconds: 150,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_cable_tricep_pushdown',
                targetSets: 4,
                targetReps: 12,
                restSeconds: 75,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_close_grip_bench',
                targetSets: 4,
                targetReps: 8,
                restSeconds: 120,
              ),
            ],
          ),
        ],
      );

      final maintainVols = science.computeFractionalWeeklyVolume(
        activeRoutine: routine,
        sessions: const [],
        catalog: catalog,
        phase: TrainingPhaseType.maintain,
      );
      final cutVols = science.computeFractionalWeeklyVolume(
        activeRoutine: routine,
        sessions: const [],
        catalog: catalog,
        phase: TrainingPhaseType.cut,
      );

      final maintChest =
          maintainVols.firstWhere((v) => v.muscle == MuscleGroup.chest);
      final cutChest = cutVols.firstWhere((v) => v.muscle == MuscleGroup.chest);
      expect(cutChest.optimalMinSets, lessThan(maintChest.optimalMinSets));
      expect(cutChest.optimalMaxSets, lessThan(maintChest.optimalMaxSets));

      // With maxSetsPerDay == 12 (day already at 12 sets), tricepsLongHead gap MUST emit 'swap' not 'add'!
      final cappedBySets = science.detectSubgroupGaps(
        activeRoutine: routine,
        muscleVolumes: maintainVols,
        catalog: catalog,
        maxSetsPerDay: 12,
        maxSuggestions: 3,
      );
      expect(cappedBySets, isNotEmpty);
      expect(cappedBySets.every((s) => s.actionType == 'swap'), isTrue);

      // With maxSessionMinutes == 20 (day already >20 min), must also emit 'swap' not 'add'!
      final cappedByTime = science.detectSubgroupGaps(
        activeRoutine: routine,
        muscleVolumes: maintainVols,
        catalog: catalog,
        maxSessionMinutes: 20,
        maxSuggestions: 3,
      );
      expect(cappedByTime, isNotEmpty);
      expect(cappedByTime.every((s) => s.actionType == 'swap'), isTrue);

      // Persist & revert via update_settings
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: false);
      await store.init();
      final setRes = await store.agentController.executeCommand(
        'update_settings',
        {'maxSetsPerDay': 16, 'maxSessionMinutes': 48},
      );
      expect(setRes.ok, isTrue);
      expect(store.maxSetsPerDay, equals(16));
      expect(store.maxSessionMinutes, equals(48));

      final reloaded = GymStore(storage: storage, seedInitialData: false);
      await reloaded.init();
      expect(reloaded.maxSetsPerDay, equals(16));
      expect(reloaded.maxSessionMinutes, equals(48));
    });
  });

  group('P1.6 — Per-Subgroup Priority Mode (Priority / Maintenance / Ignore)', () {
    test(
        'ignoredSubgroups suppresses spinalErectors, obliquesDeepCore, and rectusAbdominis proposals and marks them Ignored',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: false);
      await store.init();

      await store.setSubgroupPriorityMode(
        MuscleSubgroup.spinalErectors,
        SubgroupPriorityMode.ignore,
      );
      await store.setSubgroupPriorityMode(
        MuscleSubgroup.obliquesDeepCore,
        SubgroupPriorityMode.ignore,
      );
      await store.setSubgroupPriorityMode(
        MuscleSubgroup.rectusAbdominis,
        SubgroupPriorityMode.ignore,
      );

      final report = store.computeScienceInsights();
      for (final s in report.subgroupSuggestions) {
        expect(s.subgroup, isNot(equals(MuscleSubgroup.spinalErectors)));
        expect(s.subgroup, isNot(equals(MuscleSubgroup.obliquesDeepCore)));
        expect(s.subgroup, isNot(equals(MuscleSubgroup.rectusAbdominis)));
      }

      final coreVol = report.muscleVolumes
          .firstWhere((m) => m.muscle == MuscleGroup.core);
      for (final sg in coreVol.subgroups) {
        expect(sg.isIgnored, isTrue);
        expect(sg.statusLabel, equals('Ignored'));
        expect(sg.priorityMode, equals(SubgroupPriorityMode.ignore));
      }

      // Persisted across reload
      final reloaded = GymStore(storage: storage, seedInitialData: false);
      await reloaded.init();
      expect(
        reloaded.ignoredSubgroups,
        containsAll(['spinalErectors', 'obliquesDeepCore', 'rectusAbdominis']),
      );
    });
  });

  group('P1.7 — Opt-In Warm-Up Cardio Defaults', () {
    test(
        'default commercial gym routines have null warmupCardio while preserving postCardio',
        () {
      final commercialRoutines = PresetTemplates.builtInRoutines()
          .where((r) => r.environment == RoutineEnvironment.gym)
          .toList();
      expect(commercialRoutines, isNotEmpty);
      for (final routine in commercialRoutines) {
        for (final day in routine.days) {
          expect(
            day.warmupCardio,
            isNull,
            reason:
                '${routine.id}/${day.id} should have opt-in (null) warmupCardio by default',
          );
        }
      }
      // Verify postCardio is preserved on default PPL days
      final ppl = commercialRoutines.firstWhere((r) => r.id == 'routine_ppl_gym');
      expect(ppl.days.first.postCardio, isNotNull);
    });
  });

  group('P1.8 — Station Grouping & Adjacency Awareness', () {
    test(
        'detectSubgroupGaps prefers ex_calf_press on a day with ex_leg_press and places it immediately after ex_leg_press',
        () {
      final routine = Routine(
        id: 'r_station',
        name: 'Leg Press Station Day',
        description: 'Has leg press + isolations, missing calves',
        environment: RoutineEnvironment.gym,
        createdAt: DateTime.utc(2026, 6, 1),
        days: const [
          TrainingDayTemplate(
            id: 'd1',
            name: 'Full Body',
            focus: 'Legs + Upper',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_leg_press',
                targetSets: 4,
                targetReps: 10,
                restSeconds: 150,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_seated_leg_curl',
                targetSets: 4,
                targetReps: 12,
                restSeconds: 75,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_barbell_hip_thrust',
                targetSets: 4,
                targetReps: 10,
                restSeconds: 150,
              ),
            ],
          ),
        ],
      );

      final vols = science.computeFractionalWeeklyVolume(
        activeRoutine: routine,
        sessions: const [],
        catalog: catalog,
        subgroupBiases: const {'calves': 1.5},
      );
      final suggestions = science.detectSubgroupGaps(
        activeRoutine: routine,
        muscleVolumes: vols,
        catalog: catalog,
        subgroupBiases: const {'calves': 1.5},
        ignoredSubgroups: const {'adductorsAbductors'},
        maxSuggestions: 15,
      );

      final calfSuggestion = suggestions
          .firstWhere((s) => s.subgroup == MuscleSubgroup.calves);
      expect(calfSuggestion.recommendedExerciseId, equals('ex_calf_press'));
      expect(calfSuggestion.adjacentAfterExerciseId, equals('ex_leg_press'));
      expect(calfSuggestion.recommendedInsertIndex, equals(1));
    });
  });

  group('P2.9 — Warm-Up Set Auto-Detection on FitNotes CSV Import', () {
    test(
        'flags ascending ramp-up sets <72% of session top weight as isWarmup: true without flagging back-off sets, single-weight sets, or bodyweight sets',
        () {
      const csv = '''Date,Exercise,Category,Weight,Weight Unit,Reps,Distance,Distance Unit,Time,Comment
2026-03-01,Leg Press,Legs,97.0,kgs,8,,,,
2026-03-01,Leg Press,Legs,147.0,kgs,5,,,,
2026-03-01,Leg Press,Legs,197.0,kgs,3,,,,
2026-03-01,Leg Press,Legs,247.0,kgs,10,,,,
2026-03-01,Leg Press,Legs,247.0,kgs,9,,,,
2026-03-01,Flat Barbell Bench Press,Chest,100.0,kgs,6,,,,
2026-03-01,Flat Barbell Bench Press,Chest,100.0,kgs,6,,,,
2026-03-01,Flat Barbell Bench Press,Chest,70.0,kgs,10,,,,
2026-03-01,Flat Barbell Bench Press,Chest,60.0,kgs,12,,,,
2026-03-01,Pull-Up,Back,0.0,kgs,10,,,,
2026-03-01,Pull-Up,Back,0.0,kgs,10,,,,
''';

      final res = FitNotesCsvCodec.importCsv(
        csv,
        existingExercises: catalog,
      );
      expect(res.sessions.length, equals(1));
      final session = res.sessions.first;

      // Leg Press: 97 (39%) and 147 (59.5%) < 72% -> warmup; 197 (79.7%) and 247 -> working
      final legPress = session.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press');
      expect(legPress.sets.map((s) => s.isWarmup).toList(),
          equals([true, true, false, false, false]));

      // Bench Press: back-off sets 70 & 60 AFTER top set 100 -> NEVER warmup
      final bench = session.exercises
          .firstWhere((e) => e.exerciseId == 'ex_barbell_bench_press');
      expect(bench.sets.map((s) => s.isWarmup).toList(),
          equals([false, false, false, false]));

      // Pull-Up: bodyweight 0 kg -> NEVER warmup
      final pullup =
          session.exercises.firstWhere((e) => e.exerciseId == 'ex_pull_up');
      expect(pullup.sets.map((s) => s.isWarmup).toList(), equals([false, false]));
    });
  });

  group('P2.10 — Custom Exercises Metadata Dictionary in get_full_snapshot', () {
    test('includes FitNotes-imported custom exercises with subgroup mappings',
        () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init();

      const csv = '''Date,Exercise,Category,Weight,Weight Unit,Reps,Distance,Distance Unit,Time,Comment
2026-04-01,My Custom Incline Smith Press,Chest,60.0,kgs,10,,,,
''';
      final imported = await store.importFitNotesCsv(csv);
      expect(imported.newCustomExercises.length, equals(1));
      final customId = imported.newCustomExercises.first.id;
      expect(customId, startsWith('ex_fn_'));

      final snap = await store.agentController.executeCommand(
        'get_full_snapshot',
        const {},
      );
      expect(snap.ok, isTrue);
      final customList = snap.data!['customExercises'] as List<dynamic>;
      expect(customList.length, equals(1));
      final meta = customList.first as Map<String, dynamic>;
      expect(meta['id'], equals(customId));
      expect(meta['name'], equals('My Custom Incline Smith Press'));
      expect(meta['primaryMuscle'], equals('chest'));
      expect(meta['directSubgroups'], contains('upperChest'));
      expect(meta['synergistSubgroups'], contains('midLowerChest'));
    });
  });

  group('P2.11 — update_routine_cardio & Optional Cardio in Routine Creation', () {
    test(
        'update_routine_cardio queues in Coach AI Inbox on paste, applies on approve, and reverts cleanly in 1 tap',
        () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init();
      final day = store.activeRoutine.days.first;
      expect(day.warmupCardio, isNull);
      expect(day.postCardio, isNotNull);

      // Paste JSON command: must queue in Inbox without mutating silently
      final pasteRes = await AgentPasteProtocol.executePastedInput(
        store.agentController,
        '''
        {
          "command": "update_routine_cardio",
          "args": {
            "dayId": "${day.id}",
            "warmupCardio": { "type": "cycling", "targetMinutes": 5, "notes": "Easy spin" },
            "postCardio": null
          }
        }
        ''',
      );
      expect(pasteRes.ok, isTrue);
      expect(pasteRes.hasQueuedMutations, isTrue);
      // Still untouched before approval
      expect(store.activeRoutine.days.first.warmupCardio, isNull);
      expect(store.activeRoutine.days.first.postCardio, isNotNull);

      // Approve in Inbox
      final approveRes = await store.agentController.executeCommand(
        'approve_proposal',
        {'auditId': pasteRes.queuedProposalAuditId!},
      );
      expect(approveRes.ok, isTrue);
      final afterApprove = store.activeRoutine.days.first;
      expect(afterApprove.warmupCardio, isNotNull);
      expect(afterApprove.warmupCardio!.type, equals(CardioType.cycling));
      expect(afterApprove.warmupCardio!.targetMinutes, equals(5));
      expect(afterApprove.postCardio, isNull);

      // 1-tap Revert restores null warmupCardio and original postCardio
      final revertRes = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': pasteRes.queuedProposalAuditId!},
      );
      expect(revertRes.ok, isTrue);
      final afterRevert = store.activeRoutine.days.first;
      expect(afterRevert.warmupCardio, isNull);
      expect(afterRevert.postCardio, isNotNull);

      // Optional cardio blocks in create_routine and add_routine_day
      final createRes = await store.agentController.executeCommand(
        'create_routine',
        {
          'name': 'Cardio Aware Split',
          'days': [
            {
              'name': 'Upper',
              'postCardio': {'type': 'inclineWalk', 'targetMinutes': 15},
              'exercises': [
                {
                  'exerciseId': 'ex_barbell_bench_press',
                  'targetSets': 3,
                  'targetReps': 8,
                  'finalSetDrop': true,
                },
              ],
            },
          ],
        },
      );
      expect(createRes.ok, isTrue);
      final createdRoutine =
          Routine.fromJson(createRes.data!['routine'] as Map<String, dynamic>);
      expect(createdRoutine.days.first.warmupCardio, isNull);
      expect(createdRoutine.days.first.postCardio?.targetMinutes, equals(15));
      expect(createdRoutine.days.first.exercises.first.finalSetDrop, isTrue);

      // Validation errors on update_routine_cardio
      final badType = await store.agentController.executeCommand(
        'update_routine_cardio',
        {
          'dayId': day.id,
          'warmupCardio': {'type': 'notACardioType', 'targetMinutes': 5},
        },
      );
      expect(badType.ok, isFalse);

      final badMins = await store.agentController.executeCommand(
        'update_routine_cardio',
        {
          'dayId': day.id,
          'warmupCardio': {'type': 'cycling', 'targetMinutes': 999},
        },
      );
      expect(badMins.ok, isFalse);

      // add_routine_day with cardio + superset + finalSetDrop
      final addDayRes = await store.agentController.executeCommand(
        'add_routine_day',
        {
          'name': 'Bonus Arms & Cardio',
          'postCardio': {'type': 'rowing', 'targetMinutes': 12},
          'exercises': [
            {
              'exerciseId': 'ex_incline_db_curl',
              'targetSets': 3,
              'targetReps': 12,
              'supersetGroupId': 'S1',
              'finalSetDrop': true,
            },
          ],
        },
      );
      expect(addDayRes.ok, isTrue);
      final addedDay = store.activeRoutine.days.last;
      expect(addedDay.postCardio?.type, equals(CardioType.rowing));
      expect(addedDay.exercises.first.supersetGroupId, equals('S1'));
      expect(addedDay.exercises.first.finalSetDrop, isTrue);
    });
  });

  group('Gate 1 Review Hardening — Sequencing, Budget Swaps, Batch Previews & Edge Cases', () {
    test(
        'apply_routine_swap enforces compound rest floor, relocates swapped-in compound ahead of isolations, and 1-tap revert restores original slot order & restSeconds',
        () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init();

      final routine = await store.addCustomRoutine(
        name: 'Swap Order Test',
        description: 'Test',
        environment: RoutineEnvironment.gym,
        days: const [
          TrainingDayTemplate(
            id: 'd_swap_ord',
            name: 'Push',
            focus: 'Push',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_barbell_bench_press',
                targetSets: 3,
                targetReps: 6,
                restSeconds: 150,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_cable_lateral_raise',
                targetSets: 3,
                targetReps: 14,
                restSeconds: 60,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_cable_tricep_pushdown',
                targetSets: 3,
                targetReps: 12,
                restSeconds: 60,
              ),
            ],
          ),
        ],
      );
      await store.switchRoutine(routine.id);

      // Swap late-session isolation (60s rest) -> compound ex_incline_db_press
      final swapRes = await store.agentController.executeCommand(
        'apply_routine_swap',
        {
          'routineId': routine.id,
          'dayId': 'd_swap_ord',
          'fromExerciseId': 'ex_cable_tricep_pushdown',
          'toExerciseId': 'ex_incline_db_press',
        },
      );
      expect(swapRes.ok, isTrue);
      final afterSwap = store.activeRoutine.days.first.exercises;
      // Relocated before ex_cable_lateral_raise (index 1) with >=120s rest!
      expect(afterSwap[1].exerciseId, equals('ex_incline_db_press'));
      expect(afterSwap[1].restSeconds, greaterThanOrEqualTo(120));

      // 1-tap revert restores exact original slot order & 60s rest
      final revRes = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': swapRes.auditId!},
      );
      expect(revRes.ok, isTrue);
      final afterRev = store.activeRoutine.days.first.exercises;
      expect(
        afterRev.map((e) => e.exerciseId).toList(),
        equals([
          'ex_barbell_bench_press',
          'ex_cable_lateral_raise',
          'ex_cable_tricep_pushdown',
        ]),
      );
      expect(afterRev[2].restSeconds, equals(60));
    });

    test(
        'isolations never jump ahead of compounds and custom FitNotes heavy compounds get >=150s rest',
        () {
      final catalogById = ExerciseCatalog.byId;
      // Pull Day: barbell_row (rack), lat_pulldown (cable), seated_cable_row (cable)
      final pullDayExercises = const [
        TrainingDayExercise(
          exerciseId: 'ex_barbell_row',
          targetSets: 4,
          targetReps: 8,
          restSeconds: 150,
        ),
        TrainingDayExercise(
          exerciseId: 'ex_lat_pulldown',
          targetSets: 3,
          targetReps: 10,
          restSeconds: 120,
        ),
        TrainingDayExercise(
          exerciseId: 'ex_seated_cable_row',
          targetSets: 3,
          targetReps: 12,
          restSeconds: 120,
        ),
      ];
      final bbCurlIdx = HypertrophyScienceEngine.computeSafeInsertIndex(
        dayExercises: pullDayExercises,
        toInsert: catalogById['ex_barbell_curl']!,
        catalogById: catalogById,
      );
      // Must be at/after all compounds (index 3), NEVER index 1 ahead of lat_pulldown!
      expect(bbCurlIdx, equals(3));

      // [incline_db_press, barbell_deadlift] + incline_db_curl must NOT jump ahead of deadlift!
      final mixedDay = const [
        TrainingDayExercise(
          exerciseId: 'ex_incline_db_press',
          targetSets: 3,
          targetReps: 10,
          restSeconds: 120,
        ),
        TrainingDayExercise(
          exerciseId: 'ex_barbell_deadlift',
          targetSets: 3,
          targetReps: 5,
          restSeconds: 180,
        ),
      ];
      final curlIdx = HypertrophyScienceEngine.computeSafeInsertIndex(
        dayExercises: mixedDay,
        toInsert: catalogById['ex_incline_db_curl']!,
        catalogById: catalogById,
      );
      expect(curlIdx, equals(2));

      // Custom FitNotes heavy compounds with empty secondaryMuscles get >=150s rest
      final customSumo = Exercise(
        id: 'ex_fn_sumo_dl',
        name: 'Sumo Deadlift',
        primaryMuscle: MuscleGroup.legs,
        equipment: EquipmentType.barbell,
        isCustom: true,
      );
      final customSmithSquat = Exercise(
        id: 'ex_fn_smith_sq',
        name: 'Smith Machine Squat',
        primaryMuscle: MuscleGroup.legs,
        equipment: EquipmentType.machine,
        isCustom: true,
      );
      expect(isHeavyLowerOrAxialCompound(customSumo), isTrue);
      expect(recommendedRestSecondsFor(customSumo), greaterThanOrEqualTo(150));
      expect(isHeavyLowerOrAxialCompound(customSmithSquat), isTrue);
      expect(
        recommendedRestSecondsFor(customSmithSquat),
        greaterThanOrEqualTo(150),
      );
    });

    test(
        'Cut Phase diminishingReturns guidance uses scaled effectiveHighMax, remaining-set trimming fits 2 sets into 14/16 budget, and budget-capped cross-macro swap works',
        () {
      // 1. Cut Phase diminishingReturns guidance prints scaled effectiveHighMax (16, not 20)
      final highVolChest = Routine(
        id: 'r_cut_high',
        name: 'High Vol Chest',
        description: 'Test',
        environment: RoutineEnvironment.gym,
        createdAt: DateTime.utc(2026, 6, 1),
        days: const [
          TrainingDayTemplate(
            id: 'd1',
            name: 'Chest',
            focus: 'Chest',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_barbell_bench_press',
                targetSets: 10,
                targetReps: 8,
                restSeconds: 150,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_incline_db_press',
                targetSets: 7,
                targetReps: 10,
                restSeconds: 120,
              ),
            ],
          ),
        ],
      );
      final cutVols = science.computeFractionalWeeklyVolume(
        activeRoutine: highVolChest,
        sessions: const [],
        catalog: catalog,
        phase: TrainingPhaseType.cut,
      );
      final chest = cutVols.firstWhere((v) => v.muscle == MuscleGroup.chest);
      expect(chest.plannedZone, equals(VolumeZone.diminishingReturns));
      expect(chest.guidance, contains('Above 16'));

      // 2. Remaining-set trimming: 14/16 sets used -> adds 2 sets cleanly instead of skipping/swapping
      final day14 = Routine(
        id: 'r_trim',
        name: '14-Set Day',
        description: 'Test',
        environment: RoutineEnvironment.gym,
        createdAt: DateTime.utc(2026, 6, 1),
        days: const [
          TrainingDayTemplate(
            id: 'd1',
            name: 'Full',
            focus: 'Full',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_barbell_bench_press',
                targetSets: 7,
                targetReps: 8,
                restSeconds: 150,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_barbell_row',
                targetSets: 7,
                targetReps: 8,
                restSeconds: 150,
              ),
            ],
          ),
        ],
      );
      final trimVols = science.computeFractionalWeeklyVolume(
        activeRoutine: day14,
        sessions: const [],
        catalog: catalog,
      );
      final trimSuggestions = science.detectSubgroupGaps(
        activeRoutine: day14,
        muscleVolumes: trimVols,
        catalog: catalog,
        maxSetsPerDay: 16,
        maxSuggestions: 1,
      );
      expect(trimSuggestions.length, equals(1));
      expect(trimSuggestions.first.actionType, equals('add'));
      expect(trimSuggestions.first.recommendedSets, equals(2));

      // 3. Cross-macro budget-forced swap: 16/16 sets used (all Chest surplus), 0 Side Delts -> swaps surplus Chest lift to Side Delts
      final cappedChestSurplus = Routine(
        id: 'r_cross_macro',
        name: 'Capped Surplus Chest',
        description: 'Test',
        environment: RoutineEnvironment.gym,
        createdAt: DateTime.utc(2026, 6, 1),
        days: const [
          TrainingDayTemplate(
            id: 'd1',
            name: 'Upper',
            focus: 'Upper',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_barbell_bench_press',
                targetSets: 6,
                targetReps: 8,
                restSeconds: 150,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_incline_db_press',
                targetSets: 6,
                targetReps: 10,
                restSeconds: 120,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_cable_chest_fly',
                targetSets: 4,
                targetReps: 12,
                restSeconds: 75,
              ),
            ],
          ),
        ],
      );
      final cmVols = science.computeFractionalWeeklyVolume(
        activeRoutine: cappedChestSurplus,
        sessions: const [],
        catalog: catalog,
      );
      final cmSuggestions = science.detectSubgroupGaps(
        activeRoutine: cappedChestSurplus,
        muscleVolumes: cmVols,
        catalog: catalog,
        maxSetsPerDay: 16,
        maxSuggestions: 1,
      );
      expect(cmSuggestions, isNotEmpty);
      expect(cmSuggestions.first.actionType, equals('swap'));
      expect(cmSuggestions.first.subgroup, equals(MuscleSubgroup.sideDelts));
    });

    test(
        'Inbox batch opSummaries render accurate descriptions for ignoredSubgroups, superset/drop-set, contraindications, and update_routine_cardio + 1-tap revert',
        () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init();
      final day = store.activeRoutine.days.first;
      final exId = day.exercises.first.exerciseId;

      final batchRes = await store.agentController.executeCommand(
        'batch',
        {
          'ops': [
            {
              'command': 'update_subgroup_bias',
              'args': {
                'ignoredSubgroups': ['spinalErectors', 'obliquesDeepCore'],
              },
            },
            {
              'command': 'update_routine_exercise',
              'args': {
                'dayId': day.id,
                'exerciseId': exId,
                'supersetGroupId': 'A',
                'finalSetDrop': true,
              },
            },
            {
              'command': 'update_profile',
              'args': {
                'excludedPatterns': ['no_deep_squat'],
              },
            },
            {
              'command': 'update_routine_cardio',
              'args': {
                'dayId': day.id,
                'warmupCardio': {'type': 'cycling', 'targetMinutes': 6},
              },
            },
          ],
        },
      );
      expect(batchRes.ok, isTrue);
      final entry =
          batchRes.data!['auditEntry'] as Map<String, dynamic>;
      final summaries =
          ((entry['payload'] as Map)['opSummaries'] as List).cast<String>();
      expect(summaries[0], contains('2 ignored'));
      expect(summaries[0], isNot(contains('0 subgroup')));
      expect(summaries[1], contains('Superset A'));
      expect(summaries[1], contains('Drop set On'));
      expect(summaries[2], contains('1 contraindication'));
      expect(summaries[3], contains('cardio'));

      // Approve and then 1-tap revert entire batch
      final approve = await store.agentController.executeCommand(
        'approve_proposal',
        {'auditId': batchRes.auditId!},
      );
      expect(approve.ok, isTrue);
      expect(store.ignoredSubgroups.length, equals(2));
      expect(store.activeRoutine.days.first.warmupCardio?.targetMinutes, equals(6));

      final revert = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': batchRes.auditId!},
      );
      expect(revert.ok, isTrue);
      expect(store.ignoredSubgroups, isEmpty);
      expect(store.userProfile.excludedPatterns, isEmpty);
      expect(store.activeRoutine.days.first.warmupCardio, isNull);
    });

    test(
        'FitNotes _flagWarmupRampUpSets handles single-weight straight sets, <20kg 1-step vs >=2-step, and non-ascending pre-peak',
        () {
      const csv = '''Date,Exercise,Category,Weight,Weight Unit,Reps,Distance,Distance Unit,Time,Comment
2026-03-02,Flat Barbell Bench Press,Chest,100.0,kgs,8,,,,
2026-03-02,Flat Barbell Bench Press,Chest,100.0,kgs,8,,,,
2026-03-02,Flat Barbell Bench Press,Chest,100.0,kgs,8,,,,
2026-03-02,Dumbbell Lateral Raise,Shoulders,5.0,kgs,12,,,,
2026-03-02,Dumbbell Lateral Raise,Shoulders,10.0,kgs,12,,,,
2026-03-02,Cable Lateral Raise,Shoulders,5.0,kgs,12,,,,
2026-03-02,Cable Lateral Raise,Shoulders,7.5,kgs,12,,,,
2026-03-02,Cable Lateral Raise,Shoulders,10.0,kgs,12,,,,
2026-03-02,Romanian Deadlift,Legs,80.0,kgs,8,,,,
2026-03-02,Romanian Deadlift,Legs,50.0,kgs,8,,,,
2026-03-02,Romanian Deadlift,Legs,100.0,kgs,8,,,,
''';
      final res = FitNotesCsvCodec.importCsv(csv, existingExercises: catalog);
      final s = res.sessions.first;

      // Single-weight straight sets -> none warmup
      final bench = s.exercises
          .firstWhere((e) => e.exerciseId == 'ex_barbell_bench_press');
      expect(bench.sets.every((st) => !st.isWarmup), isTrue);

      // <20kg with only 1 ascending step (5 -> 10) -> NOT warmup
      final dbLat = s.exercises
          .firstWhere((e) => e.exerciseId == 'ex_db_lateral_raise');
      expect(dbLat.sets.map((st) => st.isWarmup).toList(), equals([false, false]));

      // <20kg with >=2 ascending steps (5 -> 7.5 -> 10) -> 5 (<7.2) IS warmup
      final cableLat = s.exercises
          .firstWhere((e) => e.exerciseId == 'ex_cable_lateral_raise');
      expect(
        cableLat.sets.map((st) => st.isWarmup).toList(),
        equals([true, false, false]),
      );

      // Non-ascending pre-peak (80 -> 50 -> 100): 50 dropped below 80 so NOT ascending ramp-up
      final rdl = s.exercises
          .firstWhere((e) => e.exerciseId == 'ex_romanian_deadlift');
      expect(
        rdl.sets.map((st) => st.isWarmup).toList(),
        equals([false, false, false]),
      );
    });
  });
}

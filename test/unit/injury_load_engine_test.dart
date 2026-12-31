import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/data/exercise_catalog.dart';
import 'package:ironiq_gym_app/engine/injury_load_engine.dart';
import 'package:ironiq_gym_app/engine/progression_engine.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';

void main() {
  final catalog = ExerciseCatalog.builtInExercises;

  group('Temporary Injury & Joint-Loading Engine (#445)', () {
    test(
        'all 77 built-in catalog exercises have valid jointStressForExercise mappings and custom exercises infer accurately',
        () {
      expect(catalog.length, equals(77));
      for (final ex in catalog) {
        expect(
          kBuiltInExerciseJointStress.containsKey(ex.id),
          isTrue,
          reason: 'Built-in exercise ${ex.id} missing from kBuiltInExerciseJointStress',
        );
        final stress = jointStressForExercise(ex);
        expect(stress, isA<Map<BodyRegion, JointStressLevel>>());
      }

      // Custom exercise keyword inference
      final customSumoDeadlift = Exercise(
        id: 'ex_custom_sumo_dl',
        name: 'Sumo Barbell Deadlift',
        primaryMuscle: MuscleGroup.legs,
        equipment: EquipmentType.barbell,
        isCustom: true,
      );
      final sumoStress = jointStressForExercise(customSumoDeadlift);
      expect(sumoStress[BodyRegion.lowerBack], equals(JointStressLevel.high));
      expect(sumoStress[BodyRegion.hip], equals(JointStressLevel.high));

      final customChestSuppRow = Exercise(
        id: 'ex_custom_cs_row',
        name: 'Chest-Supported Machine Row',
        primaryMuscle: MuscleGroup.back,
        equipment: EquipmentType.machine,
        isCustom: true,
      );
      final csStress = jointStressForExercise(customChestSuppRow);
      expect(csStress[BodyRegion.lowerBack], isNull);
      expect(csStress[BodyRegion.hip], isNull);
    });

    test(
        'ActiveInjury normalizes midline side to bilateral, computes SeverityZone, and persists across reload',
        () async {
      final lowerBack = ActiveInjury(
        id: 'inj_lb',
        region: BodyRegion.lowerBack,
        side: InjurySide.left, // must normalize to bilateral
        severity: 6,
        notes: 'Mild lumbar tightness',
        startedAt: DateTime.utc(2026, 6, 1),
      );
      expect(lowerBack.side, equals(InjurySide.bilateral));
      expect(lowerBack.severityZone, equals(SeverityZone.moderate));

      final leftWrist = ActiveInjury(
        id: 'inj_wrist',
        region: BodyRegion.wrist,
        side: InjurySide.left,
        severity: 5,
        startedAt: DateTime.utc(2026, 6, 1),
      );
      expect(leftWrist.side, equals(InjurySide.left));
      expect(leftWrist.displayLabel, equals('Left Wrist (5/10)'));

      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: false);
      await store.init();
      await store.upsertActiveInjury(lowerBack);
      await store.upsertActiveInjury(leftWrist);
      expect(store.userProfile.activeInjuries.length, equals(2));

      final reloaded = GymStore(storage: storage, seedInitialData: false);
      await reloaded.init();
      expect(reloaded.userProfile.activeInjuries.length, equals(2));
      expect(
        reloaded.userProfile.activeInjuries.map((i) => i.id),
        containsAll(['inj_lb', 'inj_wrist']),
      );
    });

    test(
        'combined Left Wrist (5) + Right Hip (7) + Lower Back (6) blocks deadlift/squat from proposals/swaps/backups, scales loads, preserves safe alternatives, and instantly resets on removeActiveInjury',
        () async {
      final now = DateTime.utc(2026, 7, 1);
      final injuries = [
        ActiveInjury(
          id: 'inj_wrist',
          region: BodyRegion.wrist,
          side: InjurySide.left,
          severity: 5,
          startedAt: now,
        ),
        ActiveInjury(
          id: 'inj_hip',
          region: BodyRegion.hip,
          side: InjurySide.right,
          severity: 7,
          startedAt: now,
        ),
        ActiveInjury(
          id: 'inj_back',
          region: BodyRegion.lowerBack,
          side: InjurySide.bilateral,
          severity: 6,
          startedAt: now,
        ),
      ];

      final deadlift = ExerciseCatalog.byId['ex_barbell_deadlift']!;
      final squat = ExerciseCatalog.byId['ex_barbell_back_squat']!;
      final seatedLegCurl = ExerciseCatalog.byId['ex_seated_leg_curl']!;
      final legExt = ExerciseCatalog.byId['ex_leg_extension']!;
      final machineChestPress = ExerciseCatalog.byId['ex_machine_chest_press']!;
      final chestSupportedRow = ExerciseCatalog.byId['ex_chest_supported_row']!;

      // Severe hip (7) on high-hip deadlift & back squat -> 0.50x unload, -1 set, 4+ RIR, avoidRecommended
      final dlAdj =
          InjuryLoadEngine.evaluateExerciseForInjuries(deadlift, injuries);
      expect(dlAdj.isAffected, isTrue);
      expect(dlAdj.loadMultiplier, equals(0.50));
      expect(dlAdj.setDelta, equals(-1));
      expect(dlAdj.minRir, equals(4));
      expect(dlAdj.blockProgression, isTrue);
      expect(dlAdj.avoidRecommended, isTrue);
      expect(
        InjuryLoadEngine.isExerciseBlockedByInjuries(deadlift, injuries),
        isTrue,
      );

      final sqAdj =
          InjuryLoadEngine.evaluateExerciseForInjuries(squat, injuries);
      expect(sqAdj.loadMultiplier, equals(0.50));
      expect(sqAdj.avoidRecommended, isTrue);
      expect(
        InjuryLoadEngine.isExerciseBlockedByInjuries(squat, injuries),
        isTrue,
      );

      // Joint-safe neutral-wrist / supported alternatives remain unaffected (loadMultiplier == 1.0)
      for (final safeEx in [
        seatedLegCurl,
        legExt,
        machineChestPress,
        chestSupportedRow,
      ]) {
        final adj =
            InjuryLoadEngine.evaluateExerciseForInjuries(safeEx, injuries);
        expect(adj.isAffected, isFalse, reason: '${safeEx.id} should be safe');
        expect(adj.loadMultiplier, equals(1.0));
        expect(adj.setDelta, equals(0));
        expect(
          InjuryLoadEngine.isExerciseBlockedByInjuries(safeEx, injuries),
          isFalse,
        );
      }

      // Wire into GymStore + verify proposals, busy-gym backups, and progression
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init(now: now);
      for (final inj in injuries) {
        await store.upsertActiveInjury(inj);
      }

      final report = store.computeScienceInsights(now: now);
      expect(report.subgroupSuggestions, isNotEmpty);
      for (final s in report.subgroupSuggestions) {
        final ex = ExerciseCatalog.byId[s.recommendedExerciseId]!;
        expect(
          InjuryLoadEngine.isExerciseBlockedByInjuries(ex, injuries),
          isFalse,
          reason:
              'Coach AI suggested injury-blocked lift ${ex.id} during active injuries',
        );
      }

      final backups = store.getBusyGymAlternatives('ex_barbell_back_squat', limit: 10);
      expect(backups, isNotEmpty);
      for (final alt in backups) {
        expect(
          InjuryLoadEngine.isExerciseBlockedByInjuries(alt.exercise, injuries),
          isFalse,
        );
      }

      // ProgressionEngine.predict applies 0.50x unload on deadlift
      const engine = ProgressionEngine();
      final baselinePred = engine.predict(
        exercise: deadlift,
        sessions: const [],
        desiredReps: 5,
        now: now,
      );
      final injuredPred = engine.predict(
        exercise: deadlift,
        sessions: const [],
        desiredReps: 5,
        activeInjuries: injuries,
        now: now,
      );
      expect(injuredPred.injuryAdjustment?.isAffected, isTrue);
      expect(
        injuredPred.recommendedWeightKg,
        lessThan(baselinePred.recommendedWeightKg),
      );
      expect(injuredPred.injuryBanner, isNotNull);

      // Remove all injuries -> instant recovery reset
      for (final inj in injuries) {
        await store.removeActiveInjury(inj.id);
      }
      expect(store.userProfile.activeInjuries, isEmpty);
      expect(
        store.injuryAdjustmentForExercise('ex_barbell_deadlift').loadMultiplier,
        equals(1.0),
      );
    });

    test(
        'startWorkout with logged history + active injury seeds reduced working weight & sets, and removeActiveInjury restores full baseline',
        () async {
      final now = DateTime.utc(2026, 7, 15, 9, 0);
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init(now: now);

      // Create a simple leg routine with Back Squat (4 sets) & Seated Leg Curl (3 sets)
      final routine = await store.addCustomRoutine(
        name: 'Injury StartWorkout Test',
        description: 'Test',
        environment: RoutineEnvironment.gym,
        days: const [
          TrainingDayTemplate(
            id: 'day_inj_legs',
            name: 'Legs',
            focus: 'Legs',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_barbell_back_squat',
                targetSets: 4,
                targetReps: 6,
                restSeconds: 180,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_seated_leg_curl',
                targetSets: 3,
                targetReps: 12,
                restSeconds: 75,
              ),
            ],
          ),
        ],
      );
      await store.switchRoutine(routine.id);

      // Log 2 recent sessions at 100 kg x 6 (4 sets) on Back Squat and 40 kg x 12 (3 sets) on Seated Leg Curl
      for (final daysAgo in [10, 3]) {
        final ts = now.subtract(Duration(days: daysAgo));
        await store.startWorkout(routine.days.first, now: ts);
        for (final log in store.activeSession!.exercises) {
          final w = log.exerciseId == 'ex_barbell_back_squat' ? 100.0 : 40.0;
          final r = log.exerciseId == 'ex_barbell_back_squat' ? 6 : 12;
          for (final st in log.sets.where((s) => !s.isWarmup)) {
            await store.updateActiveSet(
              exerciseId: log.exerciseId,
              setId: st.id,
              weightKg: w,
              actualReps: r,
              rpe: 7.5,
              completed: true,
            );
          }
        }
        await store.finishActiveWorkout(
          completedAt: ts.add(const Duration(minutes: 45)),
        );
      }

      // Add severe Right Hip injury (severity 7) -> Back Squat must drop to 50 kg & 3 working sets (4 - 1)
      await store.upsertActiveInjury(
        ActiveInjury(
          id: 'inj_right_hip',
          region: BodyRegion.hip,
          side: InjurySide.right,
          severity: 7,
          startedAt: now,
        ),
      );

      final injuredSession = await store.startWorkout(routine.days.first, now: now);
      final squatLog = injuredSession.exercises
          .firstWhere((e) => e.exerciseId == 'ex_barbell_back_squat');
      final squatWorking = squatLog.sets.where((s) => !s.isWarmup).toList();
      expect(squatWorking.length, equals(3)); // 4 sets - 1 setDelta = 3
      expect(squatWorking.first.weightKg, closeTo(50.0, 2.5)); // 100 * 0.50

      // Seated Leg Curl has zero hip stress -> full 3 sets at 40 kg!
      final curlLog = injuredSession.exercises
          .firstWhere((e) => e.exerciseId == 'ex_seated_leg_curl');
      final curlWorking = curlLog.sets.where((s) => !s.isWarmup).toList();
      expect(curlWorking.length, equals(3));
      expect(curlWorking.first.weightKg, closeTo(40.0, 2.5));

      await store.cancelActiveWorkout();

      // Remove injury -> next startWorkout restores full 4 sets & 100 kg on Back Squat
      await store.removeActiveInjury('inj_right_hip');
      final recoveredSession =
          await store.startWorkout(routine.days.first, now: now);
      final recSquatWorking = recoveredSession.exercises
          .firstWhere((e) => e.exerciseId == 'ex_barbell_back_squat')
          .sets
          .where((s) => !s.isWarmup)
          .toList();
      expect(recSquatWorking.length, equals(4));
      expect(recSquatWorking.first.weightKg, greaterThanOrEqualTo(100.0));
    });

    test(
        'AgentController update_profile supports activeInjuries with validation & revert, and get_full_snapshot exposes activeInjuries + jointStressMap',
        () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init();

      // Invalid region rejected
      final badRegion = await store.agentController.executeCommand(
        'update_profile',
        {
          'activeInjuries': [
            {'region': 'invalid_part', 'severity': 5},
          ],
        },
      );
      expect(badRegion.ok, isFalse);

      // Out-of-range severity rejected
      final badSev = await store.agentController.executeCommand(
        'update_profile',
        {
          'activeInjuries': [
            {'region': 'wrist', 'side': 'left', 'severity': 11},
          ],
        },
      );
      expect(badSev.ok, isFalse);

      // Valid update_profile succeeds
      final okRes = await store.agentController.executeCommand(
        'update_profile',
        {
          'activeInjuries': [
            {
              'id': 'inj_l_wrist',
              'region': 'wrist',
              'side': 'left',
              'severity': 5,
              'notes': 'TFCC irritation',
            },
          ],
        },
      );
      expect(okRes.ok, isTrue);
      expect(store.userProfile.activeInjuries.length, equals(1));
      expect(store.userProfile.activeInjuries.first.region, equals(BodyRegion.wrist));

      // get_full_snapshot exposes activeInjuries and jointStressMap
      final snap = await store.agentController.executeCommand(
        'get_full_snapshot',
        const {},
      );
      expect(snap.ok, isTrue);
      expect((snap.data!['activeInjuries'] as List).length, equals(1));
      final stressMap = snap.data!['jointStressMap'] as Map<String, dynamic>;
      expect(stressMap, isNotEmpty);
      expect(
        (stressMap['ex_barbell_bench_press'] as Map)['wrist'],
        equals('high'),
      );

      // 1-tap revert restores empty activeInjuries
      final rev = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': okRes.auditId!},
      );
      expect(rev.ok, isTrue);
      expect(store.userProfile.activeInjuries, isEmpty);
    });

    test(
        'predictBackupForExercise applies injury load scaling on zero-history backup transfer and custom Overhead Rope Tricep Extension infers elbow stress (not high shoulder)',
        () async {
      // 1. Custom "Overhead Rope Tricep Extension" must NOT match overhead press
      final customOverheadTri = Exercise(
        id: 'ex_custom_oh_tri',
        name: 'Overhead Rope Tricep Extension',
        primaryMuscle: MuscleGroup.triceps,
        equipment: EquipmentType.cable,
        isCustom: true,
      );
      final triStress = jointStressForExercise(customOverheadTri);
      expect(triStress[BodyRegion.elbow], equals(JointStressLevel.moderate));
      expect(triStress[BodyRegion.shoulder], isNot(equals(JointStressLevel.high)));

      // 2. Zero-history backup transfer applies injury loadMultiplier & injuryAdjustment
      final now = DateTime.utc(2026, 7, 20, 9, 0);
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init(now: now);

      // Seed Barbell Bench Press history (100 kg x 8), zero history on Incline DB Press
      final pushDay = store.activeRoutine.days.first;
      await store.startWorkout(pushDay, now: now.subtract(const Duration(days: 4)));
      final benchLog = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_barbell_bench_press');
      for (final st in benchLog.sets.where((s) => !s.isWarmup)) {
        await store.updateActiveSet(
          exerciseId: 'ex_barbell_bench_press',
          setId: st.id,
          weightKg: 100.0,
          actualReps: 8,
          rpe: 8.0,
          completed: true,
        );
      }
      await store.finishActiveWorkout(
        completedAt: now.subtract(const Duration(days: 4)),
      );

      // Baseline zero-history transfer to ex_incline_barbell_bench (zero history)
      final safeTransfer = store.predictBackupForExercise(
        fromExerciseId: 'ex_barbell_bench_press',
        toExerciseId: 'ex_incline_barbell_bench',
        desiredReps: 8,
        now: now,
      );
      expect(safeTransfer.source, equals(PredictionSource.priorBlend));
      expect(safeTransfer.injuryAdjustment, isNull);
      expect(safeTransfer.recommendedWeightKg, greaterThan(40.0));

      // Add severe Right Shoulder injury (7/10) -> high shoulder stress on ex_incline_barbell_bench -> 0.50x unload!
      await store.upsertActiveInjury(
        ActiveInjury(
          id: 'inj_sh',
          region: BodyRegion.shoulder,
          side: InjurySide.right,
          severity: 7,
          startedAt: now,
        ),
      );
      final injuredTransfer = store.predictBackupForExercise(
        fromExerciseId: 'ex_barbell_bench_press',
        toExerciseId: 'ex_incline_barbell_bench',
        desiredReps: 8,
        now: now,
      );
      expect(injuredTransfer.source, equals(PredictionSource.priorBlend));
      expect(injuredTransfer.injuryAdjustment?.isAffected, isTrue);
      expect(injuredTransfer.injuryAdjustment?.loadMultiplier, equals(0.50));
      expect(
        injuredTransfer.recommendedWeightKg,
        lessThan(safeTransfer.recommendedWeightKg),
      );
    });

    test(
        'P0 clinical safety: Right Shoulder 7/10 never recommends Cable Face Pull or Rear Delt Fly as Barbell Bench Press backup and never transfers Bench Press 1RM to Cable Face Pull or Chest Fly',
        () async {
      final now = DateTime.utc(2026, 7, 22, 9, 0);
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init(now: now);

      // Seed heavy Barbell Bench Press history (100 kg x 8)
      final pushDay = store.activeRoutine.days.first;
      await store.startWorkout(pushDay, now: now.subtract(const Duration(days: 3)));
      final benchLog = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_barbell_bench_press');
      for (final st in benchLog.sets.where((s) => !s.isWarmup)) {
        await store.updateActiveSet(
          exerciseId: 'ex_barbell_bench_press',
          setId: st.id,
          weightKg: 100.0,
          actualReps: 8,
          rpe: 8.0,
          completed: true,
        );
      }
      await store.finishActiveWorkout(
        completedAt: now.subtract(const Duration(days: 3)),
      );

      // Add Right Shoulder 7/10 (Severe)
      await store.upsertActiveInjury(
        ActiveInjury(
          id: 'inj_r_shoulder',
          region: BodyRegion.shoulder,
          side: InjurySide.right,
          severity: 7,
          startedAt: now,
        ),
      );

      // 1. Backups for Barbell Bench Press must NEVER include Cable Face Pull or Rear Delt Fly
      // (and since all chest lifts carry moderate/high shoulder stress, returns empty safely)
      final benchBackups = store.getBusyGymAlternatives(
        'ex_barbell_bench_press',
        limit: 10,
        now: now,
      );
      final backupIds = benchBackups.map((a) => a.exercise.id).toSet();
      expect(backupIds, isNot(contains('ex_cable_face_pull')));
      expect(backupIds, isNot(contains('ex_rear_delt_fly')));
      expect(backupIds, isNot(contains('ex_cable_rear_delt_fly')));
      expect(benchBackups, isEmpty);

      // 2. predictBackupForExercise must NEVER transfer Bench Press 1RM to Cable Face Pull (different muscle)
      final facePullPred = store.predictBackupForExercise(
        fromExerciseId: 'ex_barbell_bench_press',
        toExerciseId: 'ex_cable_face_pull',
        desiredReps: 12,
        now: now,
      );
      expect(facePullPred.source, equals(PredictionSource.coldStart));
      expect(facePullPred.recommendedWeightKg, lessThanOrEqualTo(25.0));

      // 3. predictBackupForExercise must NEVER transfer compound Bench Press 1RM to isolation Cable Chest Fly
      final flyPred = store.predictBackupForExercise(
        fromExerciseId: 'ex_barbell_bench_press',
        toExerciseId: 'ex_cable_chest_fly',
        desiredReps: 12,
        now: now,
      );
      expect(flyPred.source, isNot(equals(PredictionSource.priorBlend)));
    });
  });
}

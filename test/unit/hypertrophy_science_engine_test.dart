import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/agent/agent_paste_protocol.dart';
import 'package:ironiq_gym_app/data/exercise_catalog.dart';
import 'package:ironiq_gym_app/engine/hypertrophy_science_engine.dart';
import 'package:ironiq_gym_app/engine/routine_evolution_engine.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';

WorkoutSession _sessionWithSets({
  required String id,
  required DateTime at,
  required String exerciseId,
  required int workingSets,
  int? completedSets,
  double weightKg = 80.0,
  int targetReps = 10,
  int? actualReps,
  double? rpe = 8.0,
}) {
  final done = completedSets ?? workingSets;
  return WorkoutSession(
    id: id,
    routineId: 'r_test',
    trainingDayId: 'd_test',
    dayName: 'Test Day',
    startedAt: at.subtract(const Duration(minutes: 45)),
    completedAt: at,
    exercises: [
      WorkoutExerciseLog(
        id: 'log_$id',
        exerciseId: exerciseId,
        desiredReps: targetReps,
        sets: List.generate(
          workingSets,
          (i) => SetEntry(
            id: '${id}_s$i',
            setNumber: i + 1,
            weightKg: weightKg,
            targetReps: targetReps,
            actualReps: i < done ? (actualReps ?? targetReps) : 0,
            rpe: i < done ? rpe : null,
            completed: i < done,
          ),
        ),
      ),
    ],
  );
}

void main() {
  const engine = HypertrophyScienceEngine();
  final now = DateTime(2026, 8, 15, 12, 0);

  group('HypertrophyScienceEngine — Fractional Weekly Volume (Pelland 2026 / Baz-Valle 2022)', () {
    test('counts 1.0 direct + 0.5 synergist sets across active routine AND last 7 days', () {
      // Bench press: primary chest, secondary triceps & shoulders.
      // 4 sets x 2 days = 8 direct chest, 4.0 fractional triceps & shoulders.
      // Add 4 direct sets of cable tricep pushdown => triceps = 4.0 + 0.5*8 = 8.0 (optimal small muscle!).
      final routine = Routine(
        id: 'r_vol',
        name: 'Volume Test Split',
        description: 'Fractional accounting check',
        environment: RoutineEnvironment.gym,
        createdAt: now,
        days: const [
          TrainingDayTemplate(
            id: 'd1',
            name: 'Day 1',
            focus: 'Push',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_barbell_bench_press',
                targetSets: 4,
                targetReps: 8,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_cable_tricep_pushdown',
                targetSets: 4,
                targetReps: 12,
              ),
            ],
          ),
          TrainingDayTemplate(
            id: 'd2',
            name: 'Day 2',
            focus: 'Push 2',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_barbell_bench_press',
                targetSets: 4,
                targetReps: 8,
              ),
            ],
          ),
        ],
      );

      final sessions = [
        // Inside 7-day window: 4 completed bench sets -> 4.0 chest, 2.0 triceps, 2.0 shoulders.
        _sessionWithSets(
          id: 'recent_bench',
          at: now.subtract(const Duration(days: 2)),
          exerciseId: 'ex_barbell_bench_press',
          workingSets: 4,
        ),
        // Outside 7-day window (10 days ago): must be excluded from actualLast7dSets.
        _sessionWithSets(
          id: 'old_bench',
          at: now.subtract(const Duration(days: 10)),
          exerciseId: 'ex_barbell_bench_press',
          workingSets: 6,
        ),
      ];

      final volumes = engine.computeFractionalWeeklyVolume(
        activeRoutine: routine,
        sessions: sessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );

      final chest = volumes.firstWhere((v) => v.muscle == MuscleGroup.chest);
      final triceps = volumes.firstWhere((v) => v.muscle == MuscleGroup.triceps);
      final shoulders =
          volumes.firstWhere((v) => v.muscle == MuscleGroup.shoulders);
      final legs = volumes.firstWhere((v) => v.muscle == MuscleGroup.legs);

      expect(chest.plannedDirectSets, equals(8.0));
      expect(chest.plannedFractionalSets, equals(8.0));
      expect(chest.plannedZone, equals(VolumeZone.building));
      expect(chest.actualFractionalSets, equals(4.0));
      expect(chest.actualZone, equals(VolumeZone.building));

      // Triceps: 4 direct + 0.5 * 8 synergist = 8.0 fractional sets (optimal for small muscle 8..12)
      expect(triceps.plannedDirectSets, equals(4.0));
      expect(triceps.plannedSynergistSets, equals(8.0));
      expect(triceps.plannedFractionalSets, equals(8.0));
      expect(triceps.plannedZone, equals(VolumeZone.optimal));
      // Actual last 7d: 0 direct + 0.5 * 4 = 2.0
      expect(triceps.actualFractionalSets, equals(2.0));
      expect(triceps.actualZone, equals(VolumeZone.belowMed));

      // Shoulders: 0 direct + 0.5 * 8 = 4.0 (building)
      expect(shoulders.plannedFractionalSets, equals(4.0));
      expect(shoulders.plannedZone, equals(VolumeZone.building));

      // Legs: 0 sets => belowMed
      expect(legs.plannedFractionalSets, equals(0.0));
      expect(legs.plannedZone, equals(VolumeZone.belowMed));
    });

    test('classifies all volume zones accurately for major and small muscles including >20 diminishingReturns', () {
      expect(engine.classifyWeeklyVolume(3.5, MuscleGroup.chest),
          equals(VolumeZone.belowMed));
      expect(engine.classifyWeeklyVolume(6.0, MuscleGroup.chest),
          equals(VolumeZone.building));
      expect(engine.classifyWeeklyVolume(12.0, MuscleGroup.chest),
          equals(VolumeZone.optimal));
      expect(engine.classifyWeeklyVolume(18.0, MuscleGroup.chest),
          equals(VolumeZone.highVolume));
      expect(engine.classifyWeeklyVolume(22.0, MuscleGroup.chest),
          equals(VolumeZone.diminishingReturns));

      expect(engine.classifyWeeklyVolume(6.0, MuscleGroup.biceps),
          equals(VolumeZone.building));
      expect(engine.classifyWeeklyVolume(10.0, MuscleGroup.biceps),
          equals(VolumeZone.optimal));
      expect(engine.classifyWeeklyVolume(15.0, MuscleGroup.biceps),
          equals(VolumeZone.highVolume));
      expect(engine.classifyWeeklyVolume(21.0, MuscleGroup.biceps),
          equals(VolumeZone.diminishingReturns));
    });

    test(
        'Full Body routine with 2 sets Cable Crunch reports exact 2.0 Core sets (no isometric bracing inflation) and rows grant 0.5x biceps + shoulders',
        () {
      final fullBody = Routine(
        id: 'r_fb_science',
        name: 'Full Body Science Check',
        description: 'Verifies accurate fractional volume accounting',
        environment: RoutineEnvironment.gym,
        createdAt: now,
        days: const [
          TrainingDayTemplate(
            id: 'd_fb',
            name: 'Full Body A',
            focus: 'Full Body',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_barbell_back_squat',
                targetSets: 3,
                targetReps: 6,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_romanian_deadlift',
                targetSets: 3,
                targetReps: 8,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_barbell_row',
                targetSets: 3,
                targetReps: 8,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_overhead_barbell_press',
                targetSets: 3,
                targetReps: 8,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_pull_up',
                targetSets: 3,
                targetReps: 8,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_cable_crunch',
                targetSets: 2,
                targetReps: 15,
              ),
            ],
          ),
        ],
      );

      final volumes = engine.computeFractionalWeeklyVolume(
        activeRoutine: fullBody,
        sessions: [
          _sessionWithSets(
            id: 's_row',
            at: now.subtract(const Duration(days: 1)),
            exerciseId: 'ex_seated_cable_row',
            workingSets: 4,
          ),
        ],
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );

      final core = volumes.firstWhere((v) => v.muscle == MuscleGroup.core);
      final back = volumes.firstWhere((v) => v.muscle == MuscleGroup.back);
      final biceps = volumes.firstWhere((v) => v.muscle == MuscleGroup.biceps);
      final shoulders =
          volumes.firstWhere((v) => v.muscle == MuscleGroup.shoulders);

      // Exact 2.0 Core sets (NOT inflated to 6.5+ by Squat/RDL/Row/OHP/Pull-Up!)
      expect(core.plannedDirectSets, equals(2.0));
      expect(core.plannedSynergistSets, equals(0.0));
      expect(core.plannedFractionalSets, equals(2.0));

      // Back: 3 (Row) + 3 (Pull-Up) direct + 0.5 * 3 (RDL) = 7.5 (NOT inflated by Squat!)
      expect(back.plannedDirectSets, equals(6.0));
      expect(back.plannedSynergistSets, equals(3.0));
      expect(back.plannedFractionalSets, equals(7.5));

      // Planned shoulders: 3 (OHP) direct + 0.5 * 3 (Barbell Row) = 4.5
      expect(shoulders.plannedDirectSets, equals(3.0));
      expect(shoulders.plannedSynergistSets, equals(3.0));
      expect(shoulders.plannedFractionalSets, equals(4.5));

      // Planned biceps: 0 direct + 0.5 * (3 Row + 3 Pull-Up) = 3.0
      expect(biceps.plannedFractionalSets, equals(3.0));

      // Actual last 7d from 4 sets Seated Cable Row: 4.0 back, 2.0 biceps, 2.0 shoulders
      expect(back.actualFractionalSets, equals(4.0));
      expect(biceps.actualFractionalSets, equals(2.0));
      expect(shoulders.actualFractionalSets, equals(2.0));
    });

    test(
        'cardio exercises contribute 0 hypertrophy fractional sets to legs, back, or core',
        () {
      final cardioRoutine = Routine(
        id: 'r_cardio_only',
        name: 'Cardio Conditioning',
        description: 'Cardio must not count as hypertrophy volume',
        environment: RoutineEnvironment.gym,
        createdAt: now,
        days: const [
          TrainingDayTemplate(
            id: 'd_cardio',
            name: 'Zone 2',
            focus: 'Cardio',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_incline_treadmill_walk',
                targetSets: 4,
                targetReps: 20,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_rowing_ergometer',
                targetSets: 4,
                targetReps: 15,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_stationary_bike',
                targetSets: 3,
                targetReps: 20,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_jump_rope',
                targetSets: 5,
                targetReps: 10,
              ),
            ],
          ),
        ],
      );

      final cardioSessions = [
        _sessionWithSets(
          id: 'c_row',
          at: now.subtract(const Duration(days: 1)),
          exerciseId: 'ex_rowing_ergometer',
          workingSets: 4,
        ),
        _sessionWithSets(
          id: 'c_tread',
          at: now.subtract(const Duration(days: 2)),
          exerciseId: 'ex_incline_treadmill_walk',
          workingSets: 3,
        ),
      ];

      final volumes = engine.computeFractionalWeeklyVolume(
        activeRoutine: cardioRoutine,
        sessions: cardioSessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );

      for (final status in volumes) {
        expect(
          status.plannedFractionalSets,
          equals(0.0),
          reason: '${status.muscle.name} planned sets must be 0 for cardio',
        );
        expect(
          status.actualFractionalSets,
          equals(0.0),
          reason: '${status.muscle.name} actual sets must be 0 for cardio',
        );
      }
    });

    test(
        'lower-body multi-joint compounds with empty secondaryMuscles retain compound 1–2 RIR classification',
        () {
      for (final id in [
        'ex_barbell_back_squat',
        'ex_pendulum_squat',
        'ex_leg_press',
        'ex_hack_squat',
        'ex_barbell_hip_thrust',
      ]) {
        final ex = ExerciseCatalog.byId[id]!;
        final seq = engine.progressionEngine.predictWorkingSetSequence(
          exercise: ex,
          sessions: const [],
          setCount: 3,
          set1WeightKg: 100.0,
          targetReps: 8,
          restSeconds: 180,
          now: now,
        );
        expect(
          seq.first.targetRirLabel,
          equals('1–2 RIR'),
          reason: '$id is a compound and must use 1–2 RIR, not 0–1 RIR',
        );
      }
    });
  });

  group('HypertrophyScienceEngine — Cut Phase & Spiering (2021) Deload Engine', () {
    test('cut phase preserves bar weight anchor and trims 1 working set BEFORE dropping weight when fatigue >= 0.55', () {
      final lowFatigueCut = engine.evaluatePhaseTrainingDirective(
        phase: TrainingPhaseType.cut,
        aggregateFatigueScore: 0.30,
      );
      expect(lowFatigueCut.preserveBarWeightAnchor, isTrue);
      expect(lowFatigueCut.trimWorkingSetBeforeDroppingWeight, isFalse);
      expect(lowFatigueCut.recommendedSetTrim, equals(0));

      final highFatigueCut = engine.evaluatePhaseTrainingDirective(
        phase: TrainingPhaseType.cut,
        aggregateFatigueScore: 0.62,
      );
      expect(highFatigueCut.preserveBarWeightAnchor, isTrue);
      expect(highFatigueCut.trimWorkingSetBeforeDroppingWeight, isTrue);
      expect(highFatigueCut.recommendedSetTrim, equals(1));
      expect(highFatigueCut.rationale, contains('Trim 1 working set'));
      expect(highFatigueCut.rationale, contains('Murphy & Koehler 2022'));
    });

    test('triggers proactive Spiering load-maintained, volume-halved deload at >= 6 continuous weeks', () {
      // 6 consecutive weeks of 12 working sets/week.
      final sixWeeks = List.generate(
        6,
        (w) => _sessionWithSets(
          id: 'wk_$w',
          at: now.subtract(Duration(days: w * 7 + 1)),
          exerciseId: 'ex_barbell_bench_press',
          workingSets: 12,
          rpe: 8.0,
        ),
      );

      final deload = engine.evaluateDeload(
        sessions: sixWeeks,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      expect(deload.isDeloadRecommended, isTrue);
      expect(deload.triggerType, equals('proactive'));
      expect(deload.consecutiveTrainingWeeks, greaterThanOrEqualTo(6));
      expect(deload.volumeMultiplier, equals(0.50));
      expect(deload.maintainBarWeight, isTrue);
      expect(deload.targetRirLabel, equals('3–4 RIR'));
      expect(deload.protocolSummary, contains('50%'));
    });

    test('triggers reactive deload after 2+ consecutive high-fatigue / performance-dip sessions', () {
      final dipSessions = [
        _sessionWithSets(
          id: 'dip_1',
          at: now.subtract(const Duration(days: 5)),
          exerciseId: 'ex_barbell_back_squat',
          workingSets: 4,
          completedSets: 2,
          rpe: 9.5,
        ),
        _sessionWithSets(
          id: 'dip_2',
          at: now.subtract(const Duration(days: 2)),
          exerciseId: 'ex_barbell_back_squat',
          workingSets: 4,
          completedSets: 2,
          rpe: 9.6,
        ),
      ];

      final deload = engine.evaluateDeload(
        sessions: dipSessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      expect(deload.isDeloadRecommended, isTrue);
      expect(deload.triggerType, equals('reactive'));
      expect(deload.consecutiveFatigueSessions, greaterThanOrEqualTo(2));
      expect(deload.volumeMultiplier, equals(0.50));
      expect(deload.maintainBarWeight, isTrue);
      expect(deload.targetRirLabel, equals('3–4 RIR'));
    });

    test('does not trigger deload for < 6 weeks of clean low-fatigue training', () {
      final healthy = List.generate(
        3,
        (w) => _sessionWithSets(
          id: 'ok_$w',
          at: now.subtract(Duration(days: w * 7 + 1)),
          exerciseId: 'ex_barbell_bench_press',
          workingSets: 10,
          rpe: 7.5,
        ),
      );

      final deload = engine.evaluateDeload(
        sessions: healthy,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      expect(deload.isDeloadRecommended, isFalse);
      expect(deload.triggerType, equals('none'));
      expect(deload.volumeMultiplier, equals(1.0));
    });
  });

  group('HypertrophyScienceEngine — Evidence-Based Nutrition & Ergogenics', () {
    const profile = UserProfile(
      age: 28,
      sex: BiologicalSex.male,
      heightCm: 178.0,
    );

    test('cut phase uses 2.3-3.1 g/kg FFM when BF% is known, and 2.0-2.4 g/kg BW when BF% is unknown', () {
      final withBf = BodyMetricEntry(
        id: 'm_bf',
        recordedAt: now,
        weightKg: 80.0,
        bodyFatPercent: 15.0, // FFM = 68.0 kg
      );
      final cutFfm = engine.computeNutritionTargets(
        profile: profile,
        phase: TrainingPhaseType.cut,
        latestBodyMetric: withBf,
      );
      expect(cutFfm.usedFfmForProtein, isTrue);
      expect(cutFfm.fatFreeMassKg, closeTo(68.0, 0.1));
      expect(cutFfm.calorieDeltaKcal, inInclusiveRange(-500, -300));
      expect(cutFfm.proteinMinGrams, equals((68.0 * 2.3).round()));
      expect(cutFfm.proteinMaxGrams, equals((68.0 * 3.1).round()));
      expect(cutFfm.fatFloorGrams, equals((80.0 * 0.6).round()));
      expect(cutFfm.fatTargetGrams, greaterThanOrEqualTo(cutFfm.fatFloorGrams));
      expect(cutFfm.weeklyScaleRateLabel, contains('-0.50–1.00%'));

      final noBf = BodyMetricEntry(
        id: 'm_nobf',
        recordedAt: now,
        weightKg: 80.0,
      );
      final cutBw = engine.computeNutritionTargets(
        profile: profile,
        phase: TrainingPhaseType.cut,
        latestBodyMetric: noBf,
      );
      expect(cutBw.usedFfmForProtein, isFalse);
      expect(cutBw.proteinMinGrams, equals((80.0 * 2.0).round()));
      expect(cutBw.proteinMaxGrams, equals((80.0 * 2.4).round()));
    });

    test('bulk and maintain phases compute accurate calorie deltas, protein, fat floors, and ergogenics', () {
      final metric = BodyMetricEntry(
        id: 'm_80',
        recordedAt: now,
        weightKg: 80.0,
        bodyFatPercent: 14.0,
      );

      final bulk = engine.computeNutritionTargets(
        profile: profile,
        phase: TrainingPhaseType.bulk,
        latestBodyMetric: metric,
      );
      expect(bulk.calorieDeltaKcal, inInclusiveRange(150, 300));
      expect(bulk.proteinMinGrams, equals((80.0 * 1.6).round()));
      expect(bulk.proteinMaxGrams, equals((80.0 * 2.0).round()));
      expect(bulk.fatFloorGrams, equals((80.0 * 0.7).round()));
      expect(bulk.fatTargetGrams, greaterThanOrEqualTo(bulk.fatFloorGrams));
      expect(bulk.weeklyScaleRateLabel, contains('+0.10–0.25%'));

      // Ergogenics: Creatine 3-5 g/day, Caffeine 2-3 mg/kg (<=400 mg cap)
      expect(bulk.ergogenics.creatineGramsPerDayMin, equals(3.0));
      expect(bulk.ergogenics.creatineGramsPerDayMax, equals(5.0));
      expect(bulk.ergogenics.caffeineMgMin, equals(160));
      expect(bulk.ergogenics.caffeineMgMax, equals(240));
      expect(bulk.ergogenics.caffeineMaxDailyMg, equals(400));

      final maintain = engine.computeNutritionTargets(
        profile: profile,
        phase: TrainingPhaseType.maintain,
        latestBodyMetric: metric,
      );
      expect(maintain.calorieDeltaKcal, equals(0));
      expect(maintain.targetCaloriesKcal, equals(maintain.estimatedMaintenanceKcal));
      expect(maintain.proteinMinGrams, equals((80.0 * 1.8).round()));
      expect(maintain.proteinMaxGrams, equals((80.0 * 2.2).round()));
      expect(maintain.weeklyScaleRateLabel, contains('±0.20%'));
    });

    test('caps caffeine at 400 mg even for heavy lifters', () {
      final heavy = BodyMetricEntry(
        id: 'm_heavy',
        recordedAt: now,
        weightKg: 150.0,
      );
      final targets = engine.computeNutritionTargets(
        profile: profile,
        phase: TrainingPhaseType.maintain,
        latestBodyMetric: heavy,
      );
      expect(targets.ergogenics.caffeineMgMax, lessThanOrEqualTo(400));
    });
  });

  group('GymStore + AgentController + AgentPasteProtocol get_science_insights', () {
    test('executes get_science_insights as read-only via AgentController and AgentPasteProtocol', () async {
      final store = GymStore(
        storage: InMemoryStorage(),
        seedInitialData: true,
      );
      await store.init(now: now);

      final directReport = store.computeScienceInsights(now: now);
      expect(directReport.muscleVolumes.length, equals(7));
      expect(directReport.citations, isNotEmpty);

      final ctrlRes = await store.agentController.executeCommand(
        'get_science_insights',
        const {},
      );
      expect(ctrlRes.ok, isTrue);
      expect(ctrlRes.data?['muscleVolumes'], isA<List<dynamic>>());
      expect(ctrlRes.data?['phaseDirective'], isA<Map<String, dynamic>>());
      expect(ctrlRes.data?['deload'], isA<Map<String, dynamic>>());
      expect(ctrlRes.data?['nutrition'], isA<Map<String, dynamic>>());

      final pasteRes = await AgentPasteProtocol.executePastedInput(
        store.agentController,
        '{"command": "get_science_insights", "args": {}}',
      );
      expect(pasteRes.ok, isTrue);
      expect(pasteRes.hasReadOutput, isTrue);
      expect(pasteRes.hasQueuedMutations, isFalse);
      expect(pasteRes.readResults.single.command, equals('get_science_insights'));
    });

    test('GymStore.startWorkout populates activeSessionSetTargets in AI mode and reverts cleanly when AI is toggled off', () async {
      final store = GymStore(
        storage: InMemoryStorage(),
        seedInitialData: false,
      );
      await store.init(now: now);

      // Seed a previous workout with exact 80 kg x 10 on barbell bench press.
      const day = TrainingDayTemplate(
        id: 'day_seq',
        name: 'Push Seq',
        focus: 'Chest',
        exercises: [
          TrainingDayExercise(
            exerciseId: 'ex_barbell_bench_press',
            targetSets: 4,
            targetReps: 10,
            restSeconds: 45,
          ),
        ],
      );
      await store.startWorkout(day, now: now.subtract(const Duration(days: 3)));
      for (final s in store.activeSession!.exercises.first.sets
          .where((s) => !s.isWarmup)) {
        await store.updateActiveSet(
          exerciseId: 'ex_barbell_bench_press',
          setId: s.id,
          weightKg: 80.0,
          actualReps: 10,
          rpe: 8.5,
          completed: true,
        );
      }
      await store.finishActiveWorkout(
        completedAt: now.subtract(const Duration(days: 3)),
      );

      // Start new session in AI mode: activeSessionSetTargets is populated
      // with sequential fatigue drop / back-off metadata.
      final session = await store.startWorkout(day, now: now);
      final targets = store.activeSessionSetTargets['ex_barbell_bench_press'];
      expect(targets, isNotNull);
      expect(targets!.length, equals(4));
      expect(targets.first.targetRirLabel, equals('1–2 RIR'));
      final workingSets = session.exercises.first.sets
          .where((s) => !s.isWarmup)
          .toList();
      expect(workingSets.length, equals(4));
      expect(workingSets.first.weightKg, equals(80.0));
      expect(workingSets.first.targetReps, equals(10));

      // Toggle AI off for this exercise: reverts cleanly to previous workout 80 kg x 10 on all sets.
      await store.toggleActiveExerciseAi('ex_barbell_bench_press', false);
      expect(store.activeSessionSetTargets['ex_barbell_bench_press'], isNull);
      final revertedWorking = store.activeSession!.exercises.first.sets
          .where((s) => !s.isWarmup)
          .toList();
      for (final s in revertedWorking) {
        expect(s.weightKg, equals(80.0));
        expect(s.targetReps, equals(10));
      }

      // Global AI toggle OFF -> ON repopulates activeSessionSetTargets cleanly.
      await store.setAiRecommendationsEnabled(false);
      expect(store.activeSessionSetTargets, isEmpty);
      await store.setAiRecommendationsEnabled(true);
      expect(
        store.activeSessionSetTargets['ex_barbell_bench_press'],
        isNotNull,
      );
      expect(
        store.activeSessionSetTargets['ex_barbell_bench_press']!.length,
        equals(4),
      );
    });

    test('partial Week 0 does not reset 6-week proactive deload, cardio session does not break reactive streak, and non-finite/lightweight nutrition is safe', () async {
      // 1. 6 completed prior weeks (45 sets/wk) + partial Week 0 (15 sets) -> STILL proactive deload!
      final sessions = <WorkoutSession>[
        for (var w = 1; w <= 6; w++)
          _sessionWithSets(
            id: 'full_w$w',
            at: now.subtract(Duration(days: w * 7 + 1)),
            exerciseId: 'ex_barbell_bench_press',
            workingSets: 45,
            rpe: 8.0,
          ),
        _sessionWithSets(
          id: 'partial_w0',
          at: now.subtract(const Duration(days: 1)),
          exerciseId: 'ex_barbell_bench_press',
          workingSets: 15,
          rpe: 8.0,
        ),
      ];
      final proactive = engine.evaluateDeload(
        sessions: sessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      expect(proactive.isDeloadRecommended, isTrue);
      expect(proactive.consecutiveTrainingWeeks, greaterThanOrEqualTo(6));

      // 2. Zero-working-set cardio session after 2 dip sessions does not break reactive streak.
      final cardioAfterDips = [
        _sessionWithSets(
          id: 'rd1',
          at: now.subtract(const Duration(days: 5)),
          exerciseId: 'ex_barbell_back_squat',
          workingSets: 4,
          completedSets: 2,
          rpe: 9.5,
        ),
        _sessionWithSets(
          id: 'rd2',
          at: now.subtract(const Duration(days: 3)),
          exerciseId: 'ex_barbell_back_squat',
          workingSets: 4,
          completedSets: 2,
          rpe: 9.6,
        ),
        WorkoutSession(
          id: 'cardio_only',
          routineId: 'r1',
          trainingDayId: 'd1',
          dayName: 'Cardio',
          startedAt: now.subtract(const Duration(days: 1, hours: 1)),
          completedAt: now.subtract(const Duration(days: 1)),
          exercises: const [],
        ),
      ];
      final reactive = engine.evaluateDeload(
        sessions: cardioAfterDips,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      expect(reactive.isDeloadRecommended, isTrue);
      expect(reactive.consecutiveFatigueSessions, equals(2));

      // Reactive override with 0 dip sessions formats clean headline (never "0 Consecutive").
      final overrideReactive = engine.evaluateDeload(
        sessions: const [],
        catalog: ExerciseCatalog.builtInExercises,
        aggregateFatigueOverride: 0.72,
        now: now,
      );
      expect(overrideReactive.isDeloadRecommended, isTrue);
      expect(overrideReactive.headline, isNot(contains('0 Consecutive')));

      // 3. Non-finite UserProfile & lightweight male Cut never throws or emits positive surplus.
      const nanProfile = UserProfile(
        age: 25,
        sex: BiologicalSex.male,
        heightCm: double.nan,
      );
      final lightMetric = BodyMetricEntry(
        id: 'm_light',
        recordedAt: now,
        weightKg: 40.0,
      );
      final lightCut = engine.computeNutritionTargets(
        profile: nanProfile,
        phase: TrainingPhaseType.cut,
        latestBodyMetric: lightMetric,
      );
      expect(lightCut.calorieDeltaKcal, lessThanOrEqualTo(0));
      expect(lightCut.ergogenics.caffeineMgMin, equals(80));
      expect(lightCut.ergogenics.caffeineMgMax, equals(120));

      // 4. Cut phase trims 1 set BEFORE dropping bar weight in GymStore.planDayAdjustments;
      //    Bulk phase drops bar weight at constant sets.
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init(now: now);
      await store.addBodyMetric(
        weightKg: 80.0,
        bodyFatPercent: 16.0,
        recordedAt: now.subtract(const Duration(days: 7)),
      );
      // Newer scale check without BF% should still carry forward 16.0% BF for FFM protein!
      await store.addBodyMetric(
        weightKg: 79.5,
        recordedAt: now,
      );
      final insights = store.computeScienceInsights(now: now);
      expect(insights.nutrition.referenceWeightKg, equals(79.5));
      expect(insights.nutrition.usedFfmForProtein, isTrue);

      const benchDay = TrainingDayTemplate(
        id: 'd_cut',
        name: 'Bench Day',
        focus: 'Chest',
        exercises: [
          TrainingDayExercise(
            exerciseId: 'ex_barbell_bench_press',
            targetSets: 4,
            targetReps: 8,
            restSeconds: 120,
          ),
        ],
      );
      // Log 2 consecutive shortfall sessions at 100 kg.
      for (final daysAgo in [8, 3]) {
        await store.startWorkout(
          benchDay,
          now: now.subtract(Duration(days: daysAgo)),
        );
        final wSets = store.activeSession!.exercises.first.sets
            .where((s) => !s.isWarmup)
            .toList();
        for (var i = 0; i < wSets.length; i++) {
          await store.updateActiveSet(
            exerciseId: 'ex_barbell_bench_press',
            setId: wSets[i].id,
            weightKg: 100.0,
            actualReps: i < 2 ? 8 : 5,
            rpe: 9.5,
            completed: i < 2,
          );
        }
        await store.finishActiveWorkout(
          completedAt: now.subtract(Duration(days: daysAgo)),
        );
      }

      await store.setTrainingPhase('Cut Phase');
      final cutPlan = store.planDayAdjustments(benchDay, now: now);
      final cutAdj = cutPlan.adjustments.single;
      expect(cutAdj.action, equals(DayAdjustmentAction.fatigueDeload));
      expect(cutAdj.recommendedSets, equals(3)); // trimmed 1 set
      expect(cutAdj.recommendedWeightKg, equals(100.0)); // bar weight preserved!

      await store.setTrainingPhase('Lean Bulk');
      final bulkPlan = store.planDayAdjustments(benchDay, now: now);
      final bulkAdj = bulkPlan.adjustments.single;
      expect(bulkAdj.action, equals(DayAdjustmentAction.fatigueDeload));
      expect(bulkAdj.recommendedSets, equals(4)); // sets unchanged
      expect(bulkAdj.recommendedWeightKg, lessThan(100.0)); // weight trimmed
    });
  });

  group('Anatomical Subgroups, Gap Optimizer, Intra-Session Fatigue & RPG Biases', () {
    test('every built-in exercise has an explicit subgroup profile and Bench/Row/OH Tri/Core map accurately', () {
      for (final ex in ExerciseCatalog.builtInExercises) {
        expect(
          kBuiltInExerciseSubgroups.containsKey(ex.id),
          isTrue,
          reason: '${ex.id} missing from kBuiltInExerciseSubgroups',
        );
      }

      final routine = Routine(
        id: 'r_sub_test',
        name: 'Subgroup Precision Check',
        description: 'Tests anatomical subgroup credit',
        environment: RoutineEnvironment.gym,
        createdAt: now,
        days: const [
          TrainingDayTemplate(
            id: 'd_sub',
            name: 'Full Body Sub',
            focus: 'Full Body',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_barbell_bench_press',
                targetSets: 4,
                targetReps: 8,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_barbell_row',
                targetSets: 4,
                targetReps: 8,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_overhead_cable_extension',
                targetSets: 3,
                targetReps: 12,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_leg_press',
                targetSets: 4,
                targetReps: 10,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_cable_crunch',
                targetSets: 2,
                targetReps: 15,
              ),
            ],
          ),
        ],
      );

      final volumes = engine.computeFractionalWeeklyVolume(
        activeRoutine: routine,
        sessions: const [],
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );

      SubgroupFractionalVolume subOf(MuscleGroup parent, MuscleSubgroup sg) =>
          volumes
              .firstWhere((v) => v.muscle == parent)
              .subgroups
              .firstWhere((s) => s.subgroup == sg);

      // Bench Press: 0.5x frontDelts & tricepsLateralMedial, NEVER sideDelts or tricepsLongHead
      expect(subOf(MuscleGroup.shoulders, MuscleSubgroup.frontDelts).plannedFractionalSets, equals(2.0));
      expect(subOf(MuscleGroup.shoulders, MuscleSubgroup.sideDelts).plannedFractionalSets, equals(0.0));
      // Rows: 0.5x rearDelts only
      expect(subOf(MuscleGroup.shoulders, MuscleSubgroup.rearDelts).plannedFractionalSets, equals(2.0));
      // Overhead Cable Extension: 1.0x tricepsLongHead (3.0), 0.5x tricepsLateralMedial (+ 0.5x4 bench = 3.5)
      expect(subOf(MuscleGroup.triceps, MuscleSubgroup.tricepsLongHead).plannedFractionalSets, equals(3.0));
      expect(subOf(MuscleGroup.triceps, MuscleSubgroup.tricepsLateralMedial).plannedFractionalSets, equals(3.5));
      // Leg Press: 1.0x quads, 0.5x glutes, 0x core
      expect(subOf(MuscleGroup.legs, MuscleSubgroup.quads).plannedFractionalSets, equals(4.0));
      expect(subOf(MuscleGroup.legs, MuscleSubgroup.glutes).plannedFractionalSets, equals(2.0));
      // Core: exact 2.0 rectusAbdominis with 0x synergist from Leg Press / Bench / Row
      expect(subOf(MuscleGroup.core, MuscleSubgroup.rectusAbdominis).plannedDirectSets, equals(2.0));
      expect(subOf(MuscleGroup.core, MuscleSubgroup.rectusAbdominis).plannedSynergistSets, equals(0.0));
    });

    test('subgroup-accurate intra-session fatigue: Bench Press pre-fatigues Front Delts & Tricep Pushdown but NOT Cable Lateral Raise', () {
      final benchProfile = subgroupsForExercise(
        ExerciseCatalog.byId['ex_barbell_bench_press']!,
      );
      final priorDirect = benchProfile.directSubgroups.toSet();
      final priorSyn = benchProfile.synergistSubgroups.toSet();

      final latRaiseFresh = engine.progressionEngine.predictWorkingSetSequence(
        exercise: ExerciseCatalog.byId['ex_cable_lateral_raise']!,
        sessions: const [],
        setCount: 3,
        set1WeightKg: 10.0,
        targetReps: 12,
        restSeconds: 60,
        exerciseOrderIndex: 1,
        now: now,
      );
      final latRaiseAfterBench =
          engine.progressionEngine.predictWorkingSetSequence(
        exercise: ExerciseCatalog.byId['ex_cable_lateral_raise']!,
        sessions: const [],
        setCount: 3,
        set1WeightKg: 10.0,
        targetReps: 12,
        restSeconds: 60,
        exerciseOrderIndex: 1,
        priorDirectSubgroups: priorDirect,
        priorSynergistSubgroups: priorSyn,
        now: now,
      );
      // Zero subgroup overlap between Bench Press and Cable Lateral Raise (sideDelts)!
      expect(
        latRaiseAfterBench.last.predictedFatigueDropPct,
        equals(latRaiseFresh.last.predictedFatigueDropPct),
      );

      final pushdownFresh = engine.progressionEngine.predictWorkingSetSequence(
        exercise: ExerciseCatalog.byId['ex_cable_tricep_pushdown']!,
        sessions: const [],
        setCount: 3,
        set1WeightKg: 30.0,
        targetReps: 12,
        restSeconds: 60,
        exerciseOrderIndex: 1,
        now: now,
      );
      final pushdownAfterBench =
          engine.progressionEngine.predictWorkingSetSequence(
        exercise: ExerciseCatalog.byId['ex_cable_tricep_pushdown']!,
        sessions: const [],
        setCount: 3,
        set1WeightKg: 30.0,
        targetReps: 12,
        restSeconds: 60,
        exerciseOrderIndex: 1,
        priorDirectSubgroups: priorDirect,
        priorSynergistSubgroups: priorSyn,
        now: now,
      );
      // Tricep Pushdown (tricepsLateralMedial) DOES overlap with Bench Press synergist!
      expect(
        pushdownAfterBench.last.predictedFatigueDropPct,
        greaterThan(pushdownFresh.last.predictedFatigueDropPct),
      );
    });

    test('subgroup-aware plateau swap prefers candidate covering under-dosed Triceps Long Head and explains why', () {
      const evo = RoutineEvolutionEngine();
      final routine = Routine(
        id: 'r_evo_sub',
        name: 'Tricep Plateau Test',
        description: 'No overhead tricep work',
        environment: RoutineEnvironment.gym,
        createdAt: now.subtract(const Duration(days: 140)),
        days: const [
          TrainingDayTemplate(
            id: 'd_arm',
            name: 'Push',
            focus: 'Push',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_barbell_bench_press',
                targetSets: 4,
                targetReps: 8,
              ),
              TrainingDayExercise(
                exerciseId: 'ex_cable_tricep_pushdown',
                targetSets: 4,
                targetReps: 12,
              ),
            ],
          ),
        ],
      );

      final stalledSessions = [125, 105, 85, 60, 40, 20, 3]
          .map(
            (d) => _sessionWithSets(
              id: 'tri_$d',
              at: now.subtract(Duration(days: d)),
              exerciseId: 'ex_cable_tricep_pushdown',
              workingSets: 4,
              weightKg: 30.0,
              targetReps: 12,
              rpe: 9.5,
            ),
          )
          .toList();

      final report = evo.evaluateRoutine(
        routine: routine,
        sessions: stalledSessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      final triRec = report.swapCandidates
          .firstWhere((c) => c.exerciseId == 'ex_cable_tricep_pushdown');
      expect(
        triRec.recommendedReplacementId,
        anyOf('ex_db_overhead_tricep_ext', 'ex_overhead_cable_extension'),
      );
      expect(triRec.rationale, contains('Also boosts under-dosed'));
      expect(triRec.rationale, contains('Long Head'));
    });

    test('RPG sibling rebalancing conserves macro pool, bias scales targets & suppresses de-prioritized gaps, persists, and update_subgroup_bias reverts cleanly', () async {
      // 1. RPG sibling rebalancing conserves sum (3.00 for Shoulders)
      final rebalanced = HypertrophyScienceEngine.rebalanceSubgroupBiases(
        currentBiases: const {},
        changedSubgroup: MuscleSubgroup.sideDelts,
        newValue: 1.40,
      );
      expect(rebalanced['sideDelts'], closeTo(1.40, 0.01));
      expect(rebalanced['frontDelts'], closeTo(0.80, 0.01));
      expect(rebalanced['rearDelts'], closeTo(0.80, 0.01));
      final shoulderSum = (rebalanced['sideDelts'] ?? 1.0) +
          (rebalanced['frontDelts'] ?? 1.0) +
          (rebalanced['rearDelts'] ?? 1.0);
      expect(shoulderSum, closeTo(3.00, 0.01));

      // 2. Dynamic target scaling & gap suppression for de-prioritized calves (0.50x)
      final calfRoutine = Routine(
        id: 'r_calf_bias',
        name: 'Calf Bias Routine',
        description: '2 sets calves',
        environment: RoutineEnvironment.gym,
        createdAt: now,
        days: const [
          TrainingDayTemplate(
            id: 'd1',
            name: 'Leg Day',
            focus: 'Legs',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_standing_calf_raise',
                targetSets: 2,
                targetReps: 15,
              ),
            ],
          ),
        ],
      );

      final defaultVol = engine.computeFractionalWeeklyVolume(
        activeRoutine: calfRoutine,
        sessions: const [],
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      final defaultCalves = defaultVol
          .firstWhere((m) => m.muscle == MuscleGroup.legs)
          .subgroups
          .firstWhere((s) => s.subgroup == MuscleSubgroup.calves);
      expect(defaultCalves.optimalMinSets, equals(4.0));
      expect(defaultCalves.plannedZone, equals(VolumeZone.building));

      final dialedDownVol = engine.computeFractionalWeeklyVolume(
        activeRoutine: calfRoutine,
        sessions: const [],
        catalog: ExerciseCatalog.builtInExercises,
        subgroupBiases: const {'calves': 0.50, 'sideDelts': 1.50},
        now: now,
      );
      final loweredCalves = dialedDownVol
          .firstWhere((m) => m.muscle == MuscleGroup.legs)
          .subgroups
          .firstWhere((s) => s.subgroup == MuscleSubgroup.calves);
      expect(loweredCalves.optimalMinSets, equals(2.0));
      expect(loweredCalves.plannedZone, equals(VolumeZone.optimal));

      final gaps = engine.detectSubgroupGaps(
        activeRoutine: calfRoutine,
        muscleVolumes: dialedDownVol,
        catalog: ExerciseCatalog.builtInExercises,
        subgroupBiases: const {'calves': 0.50, 'sideDelts': 1.50},
        maxSuggestions: 3,
      );
      expect(gaps.any((g) => g.subgroup == MuscleSubgroup.calves), isFalse);
      expect(gaps.first.subgroup, equals(MuscleSubgroup.sideDelts));

      // 3. Persistence across reload + audited/revertible update_subgroup_bias
      final storage = InMemoryStorage();
      final store1 = GymStore(storage: storage, seedInitialData: false);
      await store1.init(now: now);

      // Invalid subgroup or out-of-range bias rejected fail-fast
      final badKey = await store1.agentController.executeCommand(
        'update_subgroup_bias',
        {'biases': {'notARealSubgroup': 1.2}},
      );
      expect(badKey.ok, isFalse);
      final badRange = await store1.agentController.executeCommand(
        'update_subgroup_bias',
        {'biases': {'sideDelts': 2.5}},
      );
      expect(badRange.ok, isFalse);

      // Valid update_subgroup_bias succeeds, persists, and appears in get_science_insights
      final okRes = await store1.agentController.executeCommand(
        'update_subgroup_bias',
        {'biases': {'sideDelts': 1.35, 'frontDelts': 0.65}},
      );
      expect(okRes.ok, isTrue);
      expect(okRes.auditId, isNotNull);
      expect(store1.subgroupBiases['sideDelts'], equals(1.35));

      final insightsRes = await store1.agentController.executeCommand(
        'get_science_insights',
        const {},
      );
      expect(insightsRes.ok, isTrue);
      expect(
        (insightsRes.data?['subgroupBiases'] as Map?)?['sideDelts'],
        equals(1.35),
      );
      expect(insightsRes.data?['subgroupSuggestions'], isA<List<dynamic>>());

      // Reload from persisted storage -> biases preserved
      final store2 = GymStore(storage: storage, seedInitialData: false);
      await store2.init(now: now);
      expect(store2.subgroupBiases['sideDelts'], equals(1.35));
      expect(store2.subgroupBiases['frontDelts'], equals(0.65));

      // 1-tap revert restores empty biases cleanly
      final revRes = await store2.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': okRes.auditId!},
      );
      expect(revRes.ok, isTrue);
      expect(store2.subgroupBiases, isEmpty);
    });

    test(
        'regression: AgentPasteProtocol batch approve/revert restores subgroupBiases, RPG 0.05 detents & round-trip conserve exact pool + NaN safe, de-prioritized 2-set accessory suppresses gaps, and cardio step-0 leaks zero Squat pre-fatigue',
        () async {
      // 1. RPG 10x 0.05 detents on Legs (5 siblings) & Shoulders (3 siblings) + round-trip + NaN
      var legsMap = <String, double>{};
      for (var step = 1; step <= 10; step++) {
        legsMap = HypertrophyScienceEngine.rebalanceSubgroupBiases(
          currentBiases: legsMap,
          changedSubgroup: MuscleSubgroup.quads,
          newValue: 1.0 + step * 0.05,
        );
        final pool = MuscleSubgroup.forParent(MuscleGroup.legs)
            .fold<double>(0.0, (s, sg) => s + (legsMap[sg.name] ?? 1.0));
        expect(pool, closeTo(5.00, 0.0001));
      }
      for (var step = 9; step >= 0; step--) {
        legsMap = HypertrophyScienceEngine.rebalanceSubgroupBiases(
          currentBiases: legsMap,
          changedSubgroup: MuscleSubgroup.quads,
          newValue: 1.0 + step * 0.05,
        );
        final pool = MuscleSubgroup.forParent(MuscleGroup.legs)
            .fold<double>(0.0, (s, sg) => s + (legsMap[sg.name] ?? 1.0));
        expect(pool, closeTo(5.00, 0.0001));
      }

      var shMap = <String, double>{};
      for (var step = 1; step <= 10; step++) {
        shMap = HypertrophyScienceEngine.rebalanceSubgroupBiases(
          currentBiases: shMap,
          changedSubgroup: MuscleSubgroup.sideDelts,
          newValue: 1.0 + step * 0.05,
        );
      }
      for (var step = 9; step >= 0; step--) {
        shMap = HypertrophyScienceEngine.rebalanceSubgroupBiases(
          currentBiases: shMap,
          changedSubgroup: MuscleSubgroup.sideDelts,
          newValue: 1.0 + step * 0.05,
        );
      }
      final shPool = MuscleSubgroup.forParent(MuscleGroup.shoulders)
          .fold<double>(0.0, (s, sg) => s + (shMap[sg.name] ?? 1.0));
      expect(shPool, closeTo(3.00, 0.0001));

      // NaN / Infinity must never throw
      expect(
        () => HypertrophyScienceEngine.rebalanceSubgroupBiases(
          currentBiases: shMap,
          changedSubgroup: MuscleSubgroup.sideDelts,
          newValue: double.nan,
        ),
        returnsNormally,
      );

      // 2. De-prioritized 2-set accessory (spinalErectors at 0.50x with 1.0 fractional set from 2 sets RDL) suppresses gap nag
      final rdlRoutine = Routine(
        id: 'r_erector',
        name: 'RDL Only',
        description: '2 sets RDL = 1.0 spinalErectors',
        environment: RoutineEnvironment.gym,
        createdAt: now,
        days: const [
          TrainingDayTemplate(
            id: 'd1',
            name: 'Day 1',
            focus: 'Legs',
            exercises: [
              TrainingDayExercise(
                exerciseId: 'ex_romanian_deadlift',
                targetSets: 2,
                targetReps: 8,
              ),
            ],
          ),
        ],
      );
      const erectorBiases = {'spinalErectors': 0.50};
      final erectorVol = engine.computeFractionalWeeklyVolume(
        activeRoutine: rdlRoutine,
        sessions: const [],
        catalog: ExerciseCatalog.builtInExercises,
        subgroupBiases: erectorBiases,
        now: now,
      );
      final erectorGaps = engine.detectSubgroupGaps(
        activeRoutine: rdlRoutine,
        muscleVolumes: erectorVol,
        catalog: ExerciseCatalog.builtInExercises,
        subgroupBiases: erectorBiases,
        maxSuggestions: 19,
      );
      expect(
        erectorGaps.any((g) => g.subgroup == MuscleSubgroup.spinalErectors),
        isFalse,
      );

      // 3. AgentPasteProtocol -> approve_proposal -> revert_audit_entry restores subgroupBiases
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init(now: now);
      await store.setSubgroupBiases({'upperChest': 1.20, 'midLowerChest': 0.80});

      final pasteRes = await AgentPasteProtocol.executePastedInput(
        store.agentController,
        '{"command":"update_subgroup_bias","args":{"biases":{"sideDelts":1.40,"frontDelts":0.60}}}',
      );
      expect(pasteRes.ok, isTrue);
      expect(pasteRes.hasQueuedMutations, isTrue);
      // Not applied yet before approval
      expect(store.subgroupBiases['sideDelts'], isNull);

      final batchAuditId = store.agentAuditLog
          .firstWhere((e) => e.status == AgentAuditStatus.proposed)
          .id;
      final approveRes = await store.agentController.executeCommand(
        'approve_proposal',
        {'auditId': batchAuditId},
      );
      expect(approveRes.ok, isTrue);
      expect(store.subgroupBiases['sideDelts'], equals(1.40));
      expect(store.subgroupBiases['upperChest'], equals(1.20));

      // get_state & get_full_snapshot expose subgroupBiases
      final stateRes =
          await store.agentController.executeCommand('get_state', const {});
      expect((stateRes.data?['subgroupBiases'] as Map?)?['sideDelts'], equals(1.40));
      final snapRes = await store.agentController
          .executeCommand('get_full_snapshot', const {});
      expect(
        ((snapRes.data?['settings'] as Map?)?['subgroupBiases'] as Map?)?['sideDelts'],
        equals(1.40),
      );

      // 1-tap batch revert restores exact pre-batch subgroupBiases
      final revertRes = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': batchAuditId},
      );
      expect(revertRes.ok, isTrue);
      expect(store.subgroupBiases['sideDelts'], isNull);
      expect(store.subgroupBiases['upperChest'], equals(1.20));
      expect(store.subgroupBiases['midLowerChest'], equals(0.80));

      // 4. Cardio step-0 before Squat step-1 leaks zero hypertrophy pre-fatigue
      const cardioPlusSquat = TrainingDayTemplate(
        id: 'd_cardio_sq',
        name: 'Cardio + Squat',
        focus: 'Legs',
        exercises: [
          TrainingDayExercise(
            exerciseId: 'ex_incline_treadmill_walk',
            targetSets: 1,
            targetReps: 15,
          ),
          TrainingDayExercise(
            exerciseId: 'ex_barbell_back_squat',
            targetSets: 3,
            targetReps: 6,
            restSeconds: 180,
          ),
        ],
      );
      const benchPlusSquat = TrainingDayTemplate(
        id: 'd_bench_sq',
        name: 'Bench + Squat',
        focus: 'Full Body',
        exercises: [
          TrainingDayExercise(
            exerciseId: 'ex_barbell_bench_press',
            targetSets: 3,
            targetReps: 8,
            restSeconds: 120,
          ),
          TrainingDayExercise(
            exerciseId: 'ex_barbell_back_squat',
            targetSets: 3,
            targetReps: 6,
            restSeconds: 180,
          ),
        ],
      );
      await store.startWorkout(cardioPlusSquat, now: now);
      final squatAfterCardio =
          store.activeSessionSetTargets['ex_barbell_back_squat']!.last.predictedFatigueDropPct;
      await store.cancelActiveWorkout();

      await store.startWorkout(benchPlusSquat, now: now);
      final squatAfterBench =
          store.activeSessionSetTargets['ex_barbell_back_squat']!.last.predictedFatigueDropPct;
      await store.cancelActiveWorkout();

      // Both are at step index 1 with zero leg subgroup overlap -> identical fatigue drop!
      expect(squatAfterCardio, equals(squatAfterBench));
    });

    test(
        'composite macro bands classify Legs 25, Shoulders 18.5, Back 15, Core 6 as Optimal and Core 2 as Under-dosed',
        () {
      // Composite multi-muscle macros
      expect(engine.classifyWeeklyVolume(25.0, MuscleGroup.legs),
          equals(VolumeZone.optimal));
      expect(engine.classifyWeeklyVolume(32.0, MuscleGroup.legs),
          equals(VolumeZone.optimal));
      expect(engine.classifyWeeklyVolume(34.0, MuscleGroup.legs),
          equals(VolumeZone.highVolume));
      expect(engine.classifyWeeklyVolume(40.0, MuscleGroup.legs),
          equals(VolumeZone.diminishingReturns));
      expect(engine.classifyWeeklyVolume(14.0, MuscleGroup.legs),
          equals(VolumeZone.building));
      expect(engine.classifyWeeklyVolume(3.0, MuscleGroup.legs),
          equals(VolumeZone.belowMed));

      expect(engine.classifyWeeklyVolume(18.5, MuscleGroup.shoulders),
          equals(VolumeZone.optimal));
      expect(engine.classifyWeeklyVolume(24.0, MuscleGroup.shoulders),
          equals(VolumeZone.highVolume));
      expect(engine.classifyWeeklyVolume(29.0, MuscleGroup.shoulders),
          equals(VolumeZone.diminishingReturns));

      expect(engine.classifyWeeklyVolume(15.0, MuscleGroup.back),
          equals(VolumeZone.optimal));
      expect(engine.classifyWeeklyVolume(22.0, MuscleGroup.back),
          equals(VolumeZone.highVolume));
      expect(engine.classifyWeeklyVolume(27.0, MuscleGroup.back),
          equals(VolumeZone.diminishingReturns));

      // Single-region Core: <4 Under-dosed, 4..<6 Building, 6..12 Optimal
      expect(engine.classifyWeeklyVolume(2.0, MuscleGroup.core),
          equals(VolumeZone.belowMed));
      expect(engine.classifyWeeklyVolume(4.5, MuscleGroup.core),
          equals(VolumeZone.building));
      expect(engine.classifyWeeklyVolume(6.0, MuscleGroup.core),
          equals(VolumeZone.optimal));
      expect(engine.classifyWeeklyVolume(12.0, MuscleGroup.core),
          equals(VolumeZone.optimal));
    });

    test(
        'tandem leg subgroup crediting awards 0.5x adductorsAbductors from squats, leg press, split squats, RDLs, deadlifts, and hip thrusts (Rosa et al. 2023)',
        () {
      final catalog = ExerciseCatalog.builtInExercises;
      Exercise ex(String id) => catalog.firstWhere((e) => e.id == id);

      for (final id in [
        'ex_leg_press',
        'ex_hack_squat',
        'ex_pendulum_squat',
        'ex_goblet_squat',
        'ex_barbell_back_squat',
        'ex_bulgarian_split_squat',
        'ex_romanian_deadlift',
        'ex_barbell_deadlift',
        'ex_barbell_hip_thrust',
      ]) {
        final profile = subgroupsForExercise(ex(id));
        expect(
          profile.synergistSubgroups,
          contains(MuscleSubgroup.adductorsAbductors),
          reason: '$id should credit adductorsAbductors as 0.5x synergist',
        );
      }

      final bss = subgroupsForExercise(ex('ex_bulgarian_split_squat'));
      expect(bss.directSubgroups,
          containsAll([MuscleSubgroup.quads, MuscleSubgroup.glutes]));
      expect(bss.synergistSubgroups,
          containsAll([MuscleSubgroup.hamstrings, MuscleSubgroup.adductorsAbductors]));

      final backSquat = subgroupsForExercise(ex('ex_barbell_back_squat'));
      expect(
        backSquat.synergistSubgroups,
        containsAll([
          MuscleSubgroup.glutes,
          MuscleSubgroup.adductorsAbductors,
          MuscleSubgroup.spinalErectors,
        ]),
      );

      final deadlift = subgroupsForExercise(ex('ex_barbell_deadlift'));
      expect(
        deadlift.synergistSubgroups,
        containsAll([
          MuscleSubgroup.hamstrings,
          MuscleSubgroup.glutes,
          MuscleSubgroup.quads,
          MuscleSubgroup.adductorsAbductors,
        ]),
      );
    });

    test(
        'detectSubgroupGaps emits volume-neutral swap when parent macro is at/above maxOptimal and bounded add when headroom exists',
        () {
      final catalog = ExerciseCatalog.builtInExercises;

      // 1. Saturated Legs macro (>= 32 sets from excess quad/glute lifts, 0 calves)
      final quadHeavyRoutine = Routine(
        id: 'r_quad_saturated',
        name: 'Quad Heavy',
        description: 'Saturated legs macro with zero calves',
        environment: RoutineEnvironment.gym,
        createdAt: now,
        days: const [
          TrainingDayTemplate(
            id: 'd_leg_a',
            name: 'Lower A',
            focus: 'Legs',
            exercises: [
              TrainingDayExercise(
                  exerciseId: 'ex_barbell_back_squat', targetSets: 6, targetReps: 6),
              TrainingDayExercise(
                  exerciseId: 'ex_leg_press', targetSets: 6, targetReps: 10),
              TrainingDayExercise(
                  exerciseId: 'ex_leg_extension', targetSets: 6, targetReps: 12),
            ],
          ),
          TrainingDayTemplate(
            id: 'd_leg_b',
            name: 'Lower B',
            focus: 'Legs',
            exercises: [
              TrainingDayExercise(
                  exerciseId: 'ex_hack_squat', targetSets: 6, targetReps: 8),
              TrainingDayExercise(
                  exerciseId: 'ex_romanian_deadlift', targetSets: 6, targetReps: 8),
              TrainingDayExercise(
                  exerciseId: 'ex_single_leg_extension', targetSets: 4, targetReps: 12),
            ],
          ),
        ],
      );

      final satVolumes = engine.computeFractionalWeeklyVolume(
        activeRoutine: quadHeavyRoutine,
        sessions: const [],
        catalog: catalog,
        now: now,
      );
      final legsMv =
          satVolumes.firstWhere((m) => m.muscle == MuscleGroup.legs);
      expect(legsMv.plannedFractionalSets, greaterThanOrEqualTo(32.0));

      final satSuggestions = engine.detectSubgroupGaps(
        activeRoutine: quadHeavyRoutine,
        muscleVolumes: satVolumes,
        catalog: catalog,
        maxSuggestions: 10,
      );
      final legSuggestions = satSuggestions
          .where((s) => s.subgroup.parent == MuscleGroup.legs)
          .toList();
      expect(legSuggestions, isNotEmpty);
      for (final s in legSuggestions) {
        // Must NEVER emit an `add` when Legs is already at/over 32-set ceiling!
        expect(s.actionType, equals('swap'));
        expect(s.replaceExerciseId, isNotNull);
        expect(s.replaceExerciseName, isNotNull);
      }

      // 2. Macro with headroom (Chest at 12 sets, maxOptimal = 16 -> headroom 4)
      final chestHeadroomRoutine = Routine(
        id: 'r_chest_headroom',
        name: 'Flat Chest Only',
        description: 'Headroom for Upper Chest add',
        environment: RoutineEnvironment.gym,
        createdAt: now,
        days: const [
          TrainingDayTemplate(
            id: 'd_push',
            name: 'Push',
            focus: 'Chest',
            exercises: [
              TrainingDayExercise(
                  exerciseId: 'ex_barbell_bench_press', targetSets: 6, targetReps: 8),
              TrainingDayExercise(
                  exerciseId: 'ex_weighted_dip', targetSets: 6, targetReps: 10),
            ],
          ),
        ],
      );
      final headroomVolumes = engine.computeFractionalWeeklyVolume(
        activeRoutine: chestHeadroomRoutine,
        sessions: const [],
        catalog: catalog,
        now: now,
      );
      final chestMv =
          headroomVolumes.firstWhere((m) => m.muscle == MuscleGroup.chest);
      expect(chestMv.plannedFractionalSets, equals(12.0));
      final headroomSuggestions = engine.detectSubgroupGaps(
        activeRoutine: chestHeadroomRoutine,
        muscleVolumes: headroomVolumes,
        catalog: catalog,
        maxSuggestions: 19,
      );
      final upperChestAdd = headroomSuggestions.firstWhere(
        (s) => s.subgroup == MuscleSubgroup.upperChest,
      );
      expect(upperChestAdd.actionType, equals('add'));
      expect(
        chestMv.plannedFractionalSets + upperChestAdd.recommendedSets,
        lessThanOrEqualTo(chestMv.optimalMaxSets),
      );
    });

    test(
        'GymStore subgroup Inbox proposals persist Ignore, Reject (with audit entry), and Mark all read across reloads',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: true);
      await store.init(now: now);

      final initialActive = store.activeSubgroupSuggestions();
      expect(initialActive, isNotEmpty);
      expect(store.pendingInboxCount, equals(initialActive.length));
      expect(store.hasPendingInbox, isTrue);

      // 1. Reject first suggestion -> clears from active, logs rejected audit entry, persists
      final first = initialActive.first;
      final rejectedOk = await store.rejectSubgroupSuggestion(first);
      expect(rejectedOk, isTrue);
      expect(
        store.activeSubgroupSuggestions().any((s) => s.suggestionKey == first.suggestionKey),
        isFalse,
      );
      expect(
        store.agentAuditLog.first.status,
        equals(AgentAuditStatus.rejected),
      );

      // 2. Ignore second suggestion (if present) -> clears without audit entry
      if (initialActive.length > 1) {
        final second = initialActive[1];
        final ignoredOk = await store.ignoreSubgroupSuggestion(second);
        expect(ignoredOk, isTrue);
        expect(
          store.activeSubgroupSuggestions().any((s) => s.suggestionKey == second.suggestionKey),
          isFalse,
        );
      }

      // 3. Mark all read clears remaining subgroup proposals AND any pending audit proposals in 1 tap
      await store.agentController.executeCommand(
        'propose_adjustment',
        {
          'exerciseId': 'ex_barbell_bench_press',
          'weightKg': 75.0,
          'reps': 8,
          'reason': 'Test pending audit proposal',
        },
      );
      expect(store.pendingInboxCount, greaterThanOrEqualTo(1));
      final cleared = await store.ignoreAllPendingProposals();
      expect(cleared, greaterThanOrEqualTo(1));
      expect(store.pendingInboxCount, equals(0));
      expect(store.hasPendingInbox, isFalse);
      expect(store.activeSubgroupSuggestions(), isEmpty);

      // 4. Reload from storage -> dismissed keys persist, Inbox stays at 0 (zero infinite loop)
      final reloaded = GymStore(storage: storage, seedInitialData: true);
      await reloaded.init(now: now);
      expect(reloaded.pendingInboxCount, equals(0));
      expect(reloaded.hasPendingInbox, isFalse);
      expect(reloaded.activeSubgroupSuggestions(), isEmpty);
      expect(
        reloaded.dismissedSubgroupSuggestionKeys,
        contains(first.suggestionKey),
      );
    });

    test(
        'detectSubgroupGaps prevents ping-pong sibling cannibalization, enforces primaryMuscle == parent, and respects secondary-macro ceilings',
        () {
      final catalog = ExerciseCatalog.builtInExercises;

      // 1. Sibling sitting RIGHT AT its floor (Quads 6/6, no surplus to spare)
      //    plus saturated macro ceiling -> must NOT cannibalize Quads below 6!
      final tightFloorRoutine = Routine(
        id: 'r_tight_floor',
        name: 'Tight Floor Legs',
        description: 'Zero surplus on any leg sibling',
        environment: RoutineEnvironment.gym,
        createdAt: now,
        days: const [
          TrainingDayTemplate(
            id: 'd_l1',
            name: 'Lower',
            focus: 'Legs',
            exercises: [
              // 6 sets leg extension (quads 6/6), 6 sets lying leg curl (hamstrings 6/6),
              // 20 sets hip abductor (adductors 20/2 -> huge surplus!) -> total Legs = 32
              TrainingDayExercise(
                  exerciseId: 'ex_leg_extension', targetSets: 6, targetReps: 12),
              TrainingDayExercise(
                  exerciseId: 'ex_lying_leg_curl', targetSets: 6, targetReps: 12),
              TrainingDayExercise(
                  exerciseId: 'ex_hip_abductor_machine',
                  targetSets: 10,
                  targetReps: 15),
              TrainingDayExercise(
                  exerciseId: 'ex_hip_adductor_machine',
                  targetSets: 10,
                  targetReps: 15),
            ],
          ),
        ],
      );
      final tightVols = engine.computeFractionalWeeklyVolume(
        activeRoutine: tightFloorRoutine,
        sessions: const [],
        catalog: catalog,
        now: now,
      );
      final tightSuggestions = engine.detectSubgroupGaps(
        activeRoutine: tightFloorRoutine,
        muscleVolumes: tightVols,
        catalog: catalog,
        maxSuggestions: 10,
      );
      final legSwaps = tightSuggestions
          .where((s) => s.subgroup.parent == MuscleGroup.legs)
          .toList();
      expect(legSwaps, isNotEmpty);
      for (final s in legSwaps) {
        expect(s.actionType, equals('swap'));
        // Must NEVER swap out Quads (6/6) or Hamstrings (6/6); only excess Adductors!
        expect(
          s.replaceExerciseId,
          isNot(anyOf('ex_leg_extension', 'ex_lying_leg_curl')),
        );
        // Candidate must belong to parent macro (Legs)
        final pickedEx =
            catalog.firstWhere((e) => e.id == s.recommendedExerciseId);
        expect(pickedEx.primaryMuscle, equals(MuscleGroup.legs));
      }

      // 2. ex_db_shrug is MuscleGroup.back (zero Shoulders ghost volume)
      final shrug = catalog.firstWhere((e) => e.id == 'ex_db_shrug');
      expect(shrug.primaryMuscle, equals(MuscleGroup.back));
      expect(shrug.secondaryMuscles, isEmpty);
      expect(isSingleJointIsolation(shrug), isTrue);

      // 3. All 8 single-joint isolations with synergists classify as isolations
      for (final id in kSingleJointIsolationWithSynergistIds) {
        final ex = catalog.firstWhere((e) => e.id == id);
        expect(isSingleJointIsolation(ex), isTrue, reason: '$id is isolation');
      }

      // 4. ex_back_extension is bodyweight
      final backExt = catalog.firstWhere((e) => e.id == 'ex_back_extension');
      expect(backExt.isBodyweight, isTrue);

      // 5. High-BMI (>27) lifter without BF% uses adjusted reference mass (no 300g hyper-protein)
      final highBmiNutrition = engine.computeNutritionTargets(
        phase: TrainingPhaseType.cut,
        profile: const UserProfile(
          sex: BiologicalSex.male,
          age: 35,
          heightCm: 175.0,
        ),
        latestBodyMetric: BodyMetricEntry(
          id: 'bm_high_bmi',
          recordedAt: now,
          weightKg: 130.0,
        ),
        weeklyTrainingDays: 4,
      );
      expect(highBmiNutrition.proteinTargetGrams, lessThan(220));
      expect(
        highBmiNutrition.proteinBasisLabel,
        contains('Helms et al. 2014; Buechel et al. 2025'),
      );
    });

    test(
        'rejectSubgroupSuggestion is idempotent on double-tap and >160-char dismissed keys persist across reload',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: true);
      await store.init(now: now);

      final suggestions = store.activeSubgroupSuggestions();
      expect(suggestions, isNotEmpty);
      final first = suggestions.first;

      final auditBefore = store.agentAuditLog.length;
      final r1 = await store.rejectSubgroupSuggestion(first);
      final r2 = await store.rejectSubgroupSuggestion(first);
      expect(r1, isTrue);
      expect(r2, isFalse);
      expect(store.agentAuditLog.length, equals(auditBefore + 1));

      // >160-char dismissed key round-trip in AppStateSnapshot
      final longKey =
          '${'r' * 70}:${'d' * 70}:adductorsAbductors:${'e' * 70}';
      expect(longKey.length, greaterThan(200));
      final snap = store.createSnapshot();
      final json = snap.toJson();
      json['dismissedSubgroupSuggestionKeys'] = [longKey];
      final decoded = AppStateSnapshot.tryFromJson(json);
      expect(decoded, isNotNull);
      expect(decoded!.dismissedSubgroupSuggestionKeys, contains(longKey));
    });
  });
}

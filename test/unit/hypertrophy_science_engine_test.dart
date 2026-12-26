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
}

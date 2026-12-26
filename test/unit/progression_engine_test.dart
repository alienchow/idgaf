import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/data/exercise_catalog.dart';
import 'package:ironiq_gym_app/engine/progression_engine.dart';
import 'package:ironiq_gym_app/models/models.dart';

WorkoutSession _makeSession({
  required String id,
  required String exerciseId,
  required DateTime at,
  required double weightKg,
  required int targetReps,
  required int actualReps,
  required double rpe,
  int sets = 3,
  bool completed = true,
  bool isWarmup = false,
  String routineId = 'routine_ppl_gym',
}) {
  return WorkoutSession(
    id: id,
    routineId: routineId,
    trainingDayId: 'day_test',
    dayName: 'Test Day',
    startedAt: at.subtract(const Duration(minutes: 45)),
    completedAt: at,
    exercises: [
      WorkoutExerciseLog(
        id: 'log_$id',
        exerciseId: exerciseId,
        desiredReps: targetReps,
        sets: List.generate(
          sets,
          (i) => SetEntry(
            id: '${id}_s$i',
            setNumber: i + 1,
            weightKg: weightKg,
            targetReps: targetReps,
            actualReps: actualReps,
            rpe: rpe,
            completed: completed,
            isWarmup: isWarmup,
          ),
        ),
      ),
    ],
  );
}

void main() {
  const engine = ProgressionEngine();
  final bench = ExerciseCatalog.byId['ex_barbell_bench_press']!;
  final squat = ExerciseCatalog.byId['ex_barbell_back_squat']!;
  final dbPress = ExerciseCatalog.byId['ex_incline_db_press']!;
  final pullUp = ExerciseCatalog.byId['ex_pull_up']!;
  final now = DateTime.utc(2026, 6, 15);

  group('ProgressionEngine', () {
    test('estimates higher 1RM for lower RPE (more RIR) at same weight & reps',
        () {
      final rpe9 = engine.estimate1Rm(100, 5, rpe: 9.0);
      final rpe7 = engine.estimate1Rm(100, 5, rpe: 7.0);
      expect(rpe7, greaterThan(rpe9));
      expect(rpe9, greaterThan(110));
    });

    test('adjusting desired reps 5 -> 12 drops weight; 10 -> 6 increases weight',
        () {
      final sessions = [
        _makeSession(
          id: 's1',
          exerciseId: bench.id,
          at: now.subtract(const Duration(days: 7)),
          weightKg: 85.0,
          targetReps: 5,
          actualReps: 5,
          rpe: 8.0,
        ),
        _makeSession(
          id: 's2',
          exerciseId: bench.id,
          at: now.subtract(const Duration(days: 2)),
          weightKg: 72.5,
          targetReps: 10,
          actualReps: 10,
          rpe: 8.0,
        ),
      ];

      final dropPreview = engine.previewRepAdjustment(
        exercise: bench,
        sessions: sessions,
        fromReps: 5,
        toReps: 12,
        currentWeightKg: 85.0,
        now: now,
      );
      expect(dropPreview.toWeightKg, lessThan(85.0));
      expect(dropPreview.weightDeltaKg, lessThan(0));
      expect(dropPreview.toWeightKg % 2.5, closeTo(0.0, 0.01));
      expect(dropPreview.rationale, contains('Drop load'));

      final increasePreview = engine.previewRepAdjustment(
        exercise: bench,
        sessions: sessions,
        fromReps: 10,
        toReps: 6,
        currentWeightKg: 72.5,
        now: now,
      );
      expect(increasePreview.toWeightKg, greaterThan(72.5));
      expect(increasePreview.weightDeltaKg, greaterThan(0));
      expect(increasePreview.toWeightKg % 2.5, closeTo(0.0, 0.01));
      expect(increasePreview.rationale, contains('Increase load'));
    });

    test(
        'personalized ridge regression distinguishes endurance vs fast-twitch lifters',
        () {
      final fastTwitchSessions = [
        _makeSession(
          id: 'ft1',
          exerciseId: bench.id,
          at: now.subtract(const Duration(days: 10)),
          weightKg: 100.0,
          targetReps: 3,
          actualReps: 3,
          rpe: 9.0,
        ),
        _makeSession(
          id: 'ft2',
          exerciseId: bench.id,
          at: now.subtract(const Duration(days: 5)),
          weightKg: 62.5,
          targetReps: 12,
          actualReps: 12,
          rpe: 9.0,
        ),
        _makeSession(
          id: 'ft3',
          exerciseId: bench.id,
          at: now.subtract(const Duration(days: 2)),
          weightKg: 62.5,
          targetReps: 12,
          actualReps: 12,
          rpe: 9.0,
        ),
      ];

      final enduranceSessions = [
        _makeSession(
          id: 'en1',
          exerciseId: bench.id,
          at: now.subtract(const Duration(days: 10)),
          weightKg: 100.0,
          targetReps: 3,
          actualReps: 3,
          rpe: 9.0,
        ),
        _makeSession(
          id: 'en2',
          exerciseId: bench.id,
          at: now.subtract(const Duration(days: 5)),
          weightKg: 82.5,
          targetReps: 12,
          actualReps: 12,
          rpe: 9.0,
        ),
        _makeSession(
          id: 'en3',
          exerciseId: bench.id,
          at: now.subtract(const Duration(days: 2)),
          weightKg: 82.5,
          targetReps: 12,
          actualReps: 12,
          rpe: 9.0,
        ),
      ];

      final ftPred = engine.predict(
        exercise: bench,
        sessions: fastTwitchSessions,
        desiredReps: 15,
        now: now,
      );
      final enPred = engine.predict(
        exercise: bench,
        sessions: enduranceSessions,
        desiredReps: 15,
        now: now,
      );

      expect(ftPred.personalizedSlope!, greaterThan(enPred.personalizedSlope!));
      expect(enPred.recommendedWeightKg, greaterThan(ftPred.recommendedWeightKg));
    });

    test('detects fatigue and recommends deload after missed reps and high RPE',
        () {
      final fatiguedSessions = [
        _makeSession(
          id: 'f1',
          exerciseId: bench.id,
          at: now.subtract(const Duration(days: 9)),
          weightKg: 90.0,
          targetReps: 6,
          actualReps: 6,
          rpe: 9.5,
        ),
        _makeSession(
          id: 'f2',
          exerciseId: bench.id,
          at: now.subtract(const Duration(days: 5)),
          weightKg: 90.0,
          targetReps: 6,
          actualReps: 4,
          rpe: 10.0,
          completed: true,
        ),
        _makeSession(
          id: 'f3',
          exerciseId: bench.id,
          at: now.subtract(const Duration(days: 2)),
          weightKg: 85.0,
          targetReps: 6,
          actualReps: 3,
          rpe: 10.0,
          completed: false,
        ),
      ];

      final pred = engine.predict(
        exercise: bench,
        sessions: fatiguedSessions,
        desiredReps: 6,
        now: now,
      );
      expect(pred.deloadRecommended, isTrue);
      expect(pred.fatigueScore, greaterThanOrEqualTo(0.65));
      expect(pred.recommendedWeightKg, lessThan(85.0));
      expect(pred.rationale.toLowerCase(), contains('deload'));
    });

    test(
        'caps single-session barbell progression to 1 increment at >=90% confidence even in aggressive mode',
        () {
      final cleanSquat = [
        _makeSession(
          id: 'sq1',
          exerciseId: squat.id,
          at: now.subtract(const Duration(days: 3)),
          weightKg: 140.0,
          targetReps: 6,
          actualReps: 6,
          rpe: 7.0,
        ),
      ];

      final conservative = engine.predict(
        exercise: squat,
        sessions: cleanSquat,
        desiredReps: 6,
        aggressiveness: ProgressionAggressiveness.conservative,
        userBodyWeightKg: 85.0,
        now: now,
      );
      final aggressive = engine.predict(
        exercise: squat,
        sessions: cleanSquat,
        desiredReps: 6,
        aggressiveness: ProgressionAggressiveness.aggressive,
        userBodyWeightKg: 85.0,
        now: now,
      );

      // Both modes safely add at most 1 barbell increment (2.5 kg) with >=90% confidence.
      expect(conservative.recommendedWeightKg, equals(142.5));
      expect(aggressive.recommendedWeightKg, equals(142.5));
      expect(conservative.completionProbability, greaterThanOrEqualTo(0.90));
      expect(aggressive.completionProbability, greaterThanOrEqualTo(0.90));
      expect(conservative.recommendedWeightKg % 2.5, closeTo(0.0, 0.01));
      expect(aggressive.recommendedWeightKg % 2.5, closeTo(0.0, 0.01));

      // Verify dumbbell snapping as well
      final dbPred = engine.predict(
        exercise: dbPress,
        sessions: [
          _makeSession(
            id: 'db1',
            exerciseId: dbPress.id,
            at: now.subtract(const Duration(days: 3)),
            weightKg: 30.0,
            targetReps: 10,
            actualReps: 10,
            rpe: 7.0,
          ),
        ],
        desiredReps: 10,
        userBodyWeightKg: 80.0,
        now: now,
      );
      expect(dbPred.recommendedWeightKg % 2.0, closeTo(0.0, 0.01));
    });

    test(
        'strict 90% confidence gate holds weight steady when proposed bump has <90% probability (even in aggressive mode)',
        () {
      // 60 kg x 10 @ RPE 8.0 -> +2.5 kg (+4.17%) has <90% completion probability.
      final borderlineSessions = [
        _makeSession(
          id: 'gate1',
          exerciseId: bench.id,
          at: now.subtract(const Duration(days: 3)),
          weightKg: 60.0,
          targetReps: 10,
          actualReps: 10,
          rpe: 8.0,
        ),
      ];

      final pred = engine.predict(
        exercise: bench,
        sessions: borderlineSessions,
        desiredReps: 10,
        aggressiveness: ProgressionAggressiveness.aggressive,
        userBodyWeightKg: 75.0,
        now: now,
      );

      final bumpedProb = engine.completionProbabilityFor(
        proposedWeightKg: 62.5,
        desiredReps: 10,
        estimated1RmKg: pred.estimated1RmKg,
        slope: pred.personalizedSlope,
        fatigueScore: pred.fatigueScore,
      );
      expect(bumpedProb, lessThan(0.90));
      expect(pred.recommendedWeightKg, equals(60.0));
      expect(pred.rationale, contains('90%'));
    });

    test(
        'recommends safe 1-increment progression when user has clear headroom (>=90% confidence)',
        () {
      // 60 kg x 10 @ RPE 6.5 (3.5 RIR) -> +2.5 kg has >=90% completion probability.
      final strongSessions = [
        _makeSession(
          id: 'safe1',
          exerciseId: bench.id,
          at: now.subtract(const Duration(days: 3)),
          weightKg: 60.0,
          targetReps: 10,
          actualReps: 10,
          rpe: 6.5,
        ),
      ];

      final pred = engine.predict(
        exercise: bench,
        sessions: strongSessions,
        desiredReps: 10,
        userBodyWeightKg: 75.0,
        now: now,
      );

      expect(pred.recommendedWeightKg, equals(62.5));
      expect(pred.completionProbability, greaterThanOrEqualTo(0.90));
    });

    test(
        'bodyweight realism scales cold-start loads (58 kg vs 95 kg lifter) and blocks ego-lifting jumps',
        () {
      final cold58 = engine.predict(
        exercise: bench,
        sessions: const [],
        desiredReps: 10,
        userBodyWeightKg: 58.0,
        now: now,
      );
      final cold95 = engine.predict(
        exercise: bench,
        sessions: const [],
        desiredReps: 10,
        userBodyWeightKg: 95.0,
        now: now,
      );
      expect(cold58.recommendedWeightKg, lessThan(cold95.recommendedWeightKg));
      expect(cold58.recommendedWeightKg, lessThanOrEqualTo(40.0));
      expect(cold95.recommendedWeightKg, greaterThanOrEqualTo(52.5));

      // 58 kg lifter on barbell bench press: realistic max is 58 * 1.75 = 101.5 -> 100.0 kg.
      // Sitting AT the 100.0 kg ceiling MUST hold at 100.0 kg with ceiling rationale (no jump to 102.5).
      final max58 = engine.bodyweightRealisticMaxKg(bench, 58.0);
      expect(max58, equals(100.0));
      final atCeiling = [
        _makeSession(
          id: 'ceil1',
          exerciseId: bench.id,
          at: now.subtract(const Duration(days: 2)),
          weightKg: 100.0,
          targetReps: 8,
          actualReps: 8,
          rpe: 6.5,
        ),
      ];
      final predAtCeiling = engine.predict(
        exercise: bench,
        sessions: atCeiling,
        desiredReps: 8,
        userBodyWeightKg: 58.0,
        now: now,
      );
      expect(predAtCeiling.recommendedWeightKg, equals(100.0));
      expect(predAtCeiling.rationale, contains('bodyweight-realistic'));

      // Light barbell load (40 kg bench): +2.5 kg is +6.25% (> 5% compound cap) -> holds at 40 kg.
      final lightBarbell = [
        _makeSession(
          id: 'light1',
          exerciseId: bench.id,
          at: now.subtract(const Duration(days: 2)),
          weightKg: 40.0,
          targetReps: 10,
          actualReps: 10,
          rpe: 6.5,
        ),
      ];
      final predLight = engine.predict(
        exercise: bench,
        sessions: lightBarbell,
        desiredReps: 10,
        userBodyWeightKg: 58.0,
        now: now,
      );
      expect(predLight.recommendedWeightKg, equals(40.0));
    });

    test('bodyweight progression uses 6 newest sets and enforces 90% confidence gate on high-RPE grinds', () {
      // Oldest 6 sessions: 5 reps; Newest 6 sessions: 14 reps @ RPE 7.0 (>=90% confidence -> 15 reps)
      final sessions = [
        for (var i = 0; i < 6; i++)
          _makeSession(
            id: 'bw_old_$i',
            exerciseId: pullUp.id,
            at: now.subtract(Duration(days: 40 - i * 3)),
            weightKg: 0.0,
            targetReps: 5,
            actualReps: 5,
            rpe: 7.0,
            sets: 2,
          ),
        for (var i = 0; i < 6; i++)
          _makeSession(
            id: 'bw_new_$i',
            exerciseId: pullUp.id,
            at: now.subtract(Duration(days: 15 - i * 2)),
            weightKg: 0.0,
            targetReps: 14,
            actualReps: 14,
            rpe: 7.0,
            sets: 2,
          ),
      ];

      final pred = engine.predict(
        exercise: pullUp,
        sessions: sessions,
        desiredReps: 8,
        now: now,
      );
      expect(pred.recommendedWeightKg, equals(0.0));
      expect(pred.recommendedReps, equals(15));
      expect(pred.completionProbability, greaterThanOrEqualTo(0.90));

      // High-RPE grind (RPE 9.5) MUST hold at 14 reps instead of scaling up below 90%
      final grindSessions = [
        for (var i = 0; i < 3; i++)
          _makeSession(
            id: 'bw_grind_$i',
            exerciseId: pullUp.id,
            at: now.subtract(Duration(days: 10 - i * 3)),
            weightKg: 0.0,
            targetReps: 14,
            actualReps: 14,
            rpe: 9.5,
            sets: 2,
          ),
      ];
      final grindPred = engine.predict(
        exercise: pullUp,
        sessions: grindSessions,
        desiredReps: 8,
        now: now,
      );
      expect(grindPred.recommendedReps, equals(14));
      expect(grindPred.rationale, contains('90%'));
    });

    test('active-override rep scaling is strictly monotonic', () {
      final override = AgentRecommendationOverride(
        exerciseId: bench.id,
        weightKg: 80.0,
        reps: 6,
        reason: 'Coach target',
        appliedAt: now,
        auditId: 'audit_1',
      );

      final at6 = engine.predict(
        exercise: bench,
        sessions: const [],
        desiredReps: 6,
        activeOverride: override,
        now: now,
      );
      final at7 = engine.predict(
        exercise: bench,
        sessions: const [],
        desiredReps: 7,
        activeOverride: override,
        now: now,
      );
      final at12 = engine.predict(
        exercise: bench,
        sessions: const [],
        desiredReps: 12,
        activeOverride: override,
        now: now,
      );
      final at3 = engine.predict(
        exercise: bench,
        sessions: const [],
        desiredReps: 3,
        activeOverride: override,
        now: now,
      );

      expect(at6.recommendedWeightKg, equals(80.0));
      expect(at7.recommendedWeightKg, lessThanOrEqualTo(80.0));
      expect(at12.recommendedWeightKg, lessThan(at7.recommendedWeightKg));
      expect(at3.recommendedWeightKg, greaterThan(80.0));
    });

    test('mixed-rep session does not bump modal 10-rep sets using heavy single',
        () {
      final mixedSession = WorkoutSession(
        id: 'mixed_1',
        routineId: 'routine_ppl_gym',
        trainingDayId: 'day_push',
        dayName: 'Push',
        startedAt: now.subtract(const Duration(days: 2, hours: 1)),
        completedAt: now.subtract(const Duration(days: 2)),
        exercises: [
          WorkoutExerciseLog(
            id: 'log_mixed',
            exerciseId: bench.id,
            desiredReps: 10,
            sets: const [
              // 1 heavy top single
              SetEntry(
                id: 'm1',
                setNumber: 1,
                weightKg: 120.0,
                targetReps: 1,
                actualReps: 1,
                rpe: 8.5,
                completed: true,
              ),
              // 3 back-off sets at 75 kg x 10
              SetEntry(
                id: 'm2',
                setNumber: 2,
                weightKg: 75.0,
                targetReps: 10,
                actualReps: 10,
                rpe: 8.0,
                completed: true,
              ),
              SetEntry(
                id: 'm3',
                setNumber: 3,
                weightKg: 75.0,
                targetReps: 10,
                actualReps: 10,
                rpe: 8.0,
                completed: true,
              ),
              SetEntry(
                id: 'm4',
                setNumber: 4,
                weightKg: 75.0,
                targetReps: 10,
                actualReps: 10,
                rpe: 8.0,
                completed: true,
              ),
            ],
          ),
        ],
      );

      final pred = engine.predict(
        exercise: bench,
        sessions: [mixedSession],
        desiredReps: 10,
        now: now,
      );
      expect(pred.recommendedWeightKg, lessThan(110.0));
    });

    test('excludes warm-up sets and handles corrupted/extreme histories safely',
        () {
      final warmupOnly = _makeSession(
        id: 'w1',
        exerciseId: bench.id,
        at: now.subtract(const Duration(days: 1)),
        weightKg: 200.0,
        targetReps: 5,
        actualReps: 5,
        rpe: 7.0,
        isWarmup: true,
      );
      final coldPred = engine.predict(
        exercise: bench,
        sessions: [warmupOnly],
        desiredReps: 8,
        now: now,
      );
      expect(coldPred.source, PredictionSource.coldStart);
      expect(coldPred.dataPointsUsed, equals(0));

      final corruptedSession = WorkoutSession(
        id: 'corrupt_1',
        routineId: 'routine_ppl_gym',
        trainingDayId: 'day_c',
        dayName: 'Corrupt',
        startedAt: now.add(const Duration(days: 30)), // future date
        completedAt: now.add(const Duration(days: 30)),
        exercises: const [
          WorkoutExerciseLog(
            id: 'lc',
            exerciseId: 'ex_barbell_bench_press',
            desiredReps: 8,
            sets: [
              SetEntry(
                id: 'c1',
                setNumber: 1,
                weightKg: double.nan,
                targetReps: 8,
                actualReps: 8,
                rpe: double.infinity,
                completed: true,
              ),
              SetEntry(
                id: 'c2',
                setNumber: 2,
                weightKg: -50.0,
                targetReps: 8,
                actualReps: 0,
                rpe: double.negativeInfinity,
                completed: false,
              ),
            ],
          ),
        ],
      );

      final safePred = engine.predict(
        exercise: bench,
        sessions: [corruptedSession],
        desiredReps: 8,
        now: now,
      );
      expect(safePred.recommendedWeightKg.isFinite, isTrue);
      expect(safePred.recommendedWeightKg, greaterThanOrEqualTo(0.0));
      expect(safePred.completionProbability, inInclusiveRange(0.05, 0.99));
    });

    test(
        'AI warm-up generator: fresh heavy compound gets 2 PAPE ramp sets (45%x6 60s -> 80%x4 90s), fatigue trims volume, Set-1 lag adds 90%x2 primer, late warmed isolation gets 0 warm-ups',
        () {
      final dbCurl = ExerciseCatalog.byId['ex_incline_db_curl']!;

      // (a) Fresh heavy compound (Barbell Back Squat 100 kg x 6) -> 2 progressive PAPE sets
      final freshPlan = engine.planWarmupSets(
        exercise: squat,
        workingWeightKg: 100.0,
        workingReps: 6,
        stepIndex: 0,
        warmedPrimaryMuscles: const {},
        warmedSynergistMuscles: const {},
        estimated1RmKg: 125.0,
        fatigueScore: 0.10,
        firstSetLagDetected: false,
      );
      expect(freshPlan.sets.length, equals(2));
      expect(freshPlan.sets[0].weightKg, equals(45.0));
      expect(freshPlan.sets[0].reps, equals(6));
      expect(freshPlan.sets[0].restSeconds, equals(60));
      expect(freshPlan.sets[1].weightKg, equals(80.0));
      expect(freshPlan.sets[1].reps, equals(4));
      expect(freshPlan.sets[1].restSeconds, equals(90));
      expect(freshPlan.rationale, contains('Ribeiro 2020'));

      // (b) Elevated AI fatigue (>= 0.50) trims heavy compound warm-up down to 1 concise primer
      final fatiguedPlan = engine.planWarmupSets(
        exercise: squat,
        workingWeightKg: 100.0,
        workingReps: 6,
        stepIndex: 0,
        fatigueScore: 0.55,
      );
      expect(fatiguedPlan.sets.length, equals(1));
      expect(fatiguedPlan.sets[0].weightKg, equals(65.0));
      expect(fatiguedPlan.sets[0].reps, equals(4));
      expect(fatiguedPlan.sets[0].restSeconds, equals(60));

      // (c) Historical Set-1 CNS lag adds 3rd low-rep potentiation primer (90%x2 90s) when rested
      final lagSession = WorkoutSession(
        id: 'lag_1',
        routineId: 'routine_ppl_gym',
        trainingDayId: 'day_legs',
        dayName: 'Legs',
        startedAt: now.subtract(const Duration(days: 3)),
        completedAt: now.subtract(const Duration(days: 3)),
        exercises: [
          WorkoutExerciseLog(
            id: 'log_lag',
            exerciseId: squat.id,
            desiredReps: 6,
            sets: const [
              SetEntry(
                id: 'ls1',
                setNumber: 1,
                weightKg: 100.0,
                targetReps: 6,
                actualReps: 5,
                rpe: 9.0,
                completed: true,
              ),
              SetEntry(
                id: 'ls2',
                setNumber: 2,
                weightKg: 100.0,
                targetReps: 6,
                actualReps: 6,
                rpe: 8.0,
                completed: true,
              ),
            ],
          ),
        ],
      );
      expect(engine.detectFirstSetLag(squat.id, [lagSession]), isTrue);

      final lagPlan = engine.planWarmupSets(
        exercise: squat,
        workingWeightKg: 100.0,
        workingReps: 6,
        stepIndex: 0,
        fatigueScore: 0.15,
        firstSetLagDetected: true,
      );
      expect(lagPlan.sets.length, equals(3));
      expect(lagPlan.sets[2].weightKg, equals(90.0));
      expect(lagPlan.sets[2].reps, equals(2));
      expect(lagPlan.sets[2].restSeconds, equals(90));

      // (d) Late-session already-warmed isolation (Incline DB Curl after Back rows) -> 0 warm-ups!
      final lateIsoPlan = engine.planWarmupSets(
        exercise: dbCurl,
        workingWeightKg: 14.0,
        workingReps: 12,
        stepIndex: 4,
        warmedPrimaryMuscles: const {MuscleGroup.back, MuscleGroup.legs},
        warmedSynergistMuscles: const {MuscleGroup.biceps},
        fatigueScore: 0.20,
      );
      expect(lateIsoPlan.sets, isEmpty);
      expect(lateIsoPlan.rationale, contains('0 warm-ups'));

      // (e) Zero-weight weighted lift & empty 20 kg barbell get 0 warm-ups;
      //     fresh late-session shoulder isolation after legs still gets 1 feeler set
      final zeroSquat = engine.planWarmupSets(
        exercise: squat,
        workingWeightKg: 0.0,
        workingReps: 6,
        stepIndex: 0,
      );
      expect(zeroSquat.sets, isEmpty);

      final emptyBarSquat = engine.planWarmupSets(
        exercise: squat,
        workingWeightKg: 20.0,
        workingReps: 10,
        stepIndex: 0,
      );
      expect(emptyBarSquat.sets, isEmpty);

      final dbLat = ExerciseCatalog.byId['ex_db_lateral_raise']!;
      final freshLateDelts = engine.planWarmupSets(
        exercise: dbLat,
        workingWeightKg: 12.0,
        workingReps: 12,
        stepIndex: 4,
        warmedPrimaryMuscles: const {MuscleGroup.legs},
        warmedSynergistMuscles: const {},
      );
      expect(freshLateDelts.sets.length, equals(1));
      expect(freshLateDelts.sets.first.weightKg, lessThan(12.0));

      // (f) Bodyweight: fresh gets 1 light primer; already-warmed gets 0 warm-ups
      final freshBw = engine.generateWarmupSets(
        exercise: pullUp,
        workingWeightKg: 0.0,
        workingReps: 10,
        warmedPrimaryMuscles: const {},
      );
      expect(freshBw.length, equals(1));
      expect(freshBw.first.weightKg, equals(0.0));
      expect(freshBw.first.reps, equals(5));
      expect(freshBw.first.restSeconds, equals(45));

      final warmedBw = engine.generateWarmupSets(
        exercise: pullUp,
        workingWeightKg: 0.0,
        workingReps: 10,
        warmedPrimaryMuscles: const {MuscleGroup.back},
      );
      expect(warmedBw, isEmpty);

      // (g) SetEntry.restSeconds JSON round-trip & backward compatibility + warmup volume exclusion
      const warmupEntry = SetEntry(
        id: 'w_1',
        setNumber: 1,
        weightKg: 60.0,
        targetReps: 6,
        actualReps: 6,
        completed: true,
        isWarmup: true,
        restSeconds: 60,
      );
      expect(warmupEntry.volumeKg, equals(0.0));
      final roundTrip = SetEntry.fromJson(warmupEntry.toJson());
      expect(roundTrip.restSeconds, equals(60));
      expect(roundTrip.isWarmup, isTrue);

      final legacyJson = Map<String, dynamic>.of(warmupEntry.toJson())
        ..remove('restSeconds');
      expect(SetEntry.fromJson(legacyJson).restSeconds, isNull);
    });

    test(
        'cross-rep 8->5 under mild fatigue never scales above proven weight at <90% confidence, and single unlogged-RPE FitNotes session holds steady',
        () {
      // Mild fatigue history at 80 kg x 8 (RPE 9.0, 1 missed rep in prior session -> fatigueScore ~0.25)
      final mildFatigueSessions = [
        _makeSession(
          id: 'mf1',
          exerciseId: bench.id,
          at: now.subtract(const Duration(days: 7)),
          weightKg: 80.0,
          targetReps: 8,
          actualReps: 7,
          rpe: 9.2,
        ),
        _makeSession(
          id: 'mf2',
          exerciseId: bench.id,
          at: now.subtract(const Duration(days: 2)),
          weightKg: 80.0,
          targetReps: 8,
          actualReps: 8,
          rpe: 9.0,
        ),
      ];
      final crossPred = engine.predict(
        exercise: bench,
        sessions: mildFatigueSessions,
        desiredReps: 5,
        userBodyWeightKg: 75.0,
        now: now,
      );
      if (crossPred.recommendedWeightKg > 80.0) {
        expect(crossPred.completionProbability, greaterThanOrEqualTo(0.90));
      } else {
        expect(crossPred.recommendedWeightKg, lessThanOrEqualTo(80.0));
      }

      // Single unlogged-RPE FitNotes session (rpe == null): MUST hold steady at 120 kg
      final fitnotesSingle = WorkoutSession(
        id: 'fn_single',
        routineId: 'routine_ppl_gym',
        trainingDayId: 'fitnotes_import',
        dayName: 'FitNotes',
        startedAt: now.subtract(const Duration(days: 2, hours: 1)),
        completedAt: now.subtract(const Duration(days: 2)),
        exercises: [
          WorkoutExerciseLog(
            id: 'log_fn',
            exerciseId: squat.id,
            desiredReps: 8,
            sets: List.generate(
              3,
              (i) => SetEntry(
                id: 'fn_$i',
                setNumber: i + 1,
                weightKg: 120.0,
                targetReps: 8,
                actualReps: 8,
                rpe: null,
                completed: true,
              ),
            ),
          ),
        ],
      );
      final fnPred = engine.predict(
        exercise: squat,
        sessions: [fitnotesSingle],
        desiredReps: 8,
        userBodyWeightKg: 80.0,
        now: now,
      );
      expect(fnPred.recommendedWeightKg, equals(120.0));
    });

    test(
        'realistic equipment snapping eliminates absurd fractional weights (e.g. 6.35 kg FitNotes lb->kg) across ALL equipment types',
        () {
      final dbLat = ExerciseCatalog.byId['ex_db_lateral_raise']!;
      final cableIso = ExerciseCatalog.byId['ex_cable_lateral_raise']!;
      final cableComp = ExerciseCatalog.byId['ex_lat_pulldown']!;
      final heavyMachine = ExerciseCatalog.byId['ex_leg_press']!;
      final hackSquat = ExerciseCatalog.byId['ex_hack_squat']!;
      final tBarRow = ExerciseCatalog.byId['ex_t_bar_row']!;
      final stdMachine = ExerciseCatalog.byId['ex_leg_extension']!;
      final kbSwing = ExerciseCatalog.byId['ex_kettlebell_swing']!;
      final bandPull = ExerciseCatalog.byId['ex_band_pull_apart']!;
      final weightedDip = ExerciseCatalog.byId['ex_weighted_dip']!;

      // Direct snapping of 6.35 kg (14 lb FitNotes import)
      expect(engine.snapWeightKg(6.35, dbLat), equals(6.0));
      expect(engine.snapWeightKg(6.35, cableIso), equals(6.25));
      expect(engine.snapWeightKg(6.35, cableComp), equals(7.5));
      expect(engine.snapWeightKg(6.35, heavyMachine), equals(5.0));
      expect(engine.snapWeightKg(6.35, hackSquat), equals(5.0));
      expect(engine.snapWeightKg(6.35, tBarRow), equals(5.0));
      expect(engine.snapWeightKg(6.35, stdMachine), equals(7.5));
      expect(engine.snapWeightKg(6.35, bench), equals(7.5));
      expect(engine.snapWeightKg(6.35, kbSwing), equals(8.0)); // min 8 kg
      expect(engine.snapWeightKg(6.35, bandPull), equals(0.0));
      expect(engine.snapWeightKg(6.35, weightedDip), equals(7.5));
      expect(engine.snapWeightKg(0.0, weightedDip), equals(0.0));

      // Commercial dumbbell rack transition across 10 kg: 2, 4, 6, 8, 10, 12.5, 15...
      expect(weightIncrementKgFor(dbLat, referenceWeightKg: 8.0), equals(2.0));
      expect(weightIncrementKgFor(dbLat, referenceWeightKg: 10.0), equals(2.5));
      expect(engine.stepUpWeightKg(8.0, dbLat), equals(10.0));
      expect(engine.stepUpWeightKg(10.0, dbLat), equals(12.5));
      expect(engine.stepDownWeightKg(12.5, dbLat), equals(10.0));
      expect(engine.stepDownWeightKg(10.0, dbLat), equals(8.0));
      expect(engine.snapWeightKg(11.4, dbLat), equals(12.5));
      expect(engine.snapWeightKg(10.8, dbLat), equals(10.0));

      // End-to-end: FitNotes 6.35 kg history MUST NEVER return 6.35 kg from predict()
      final dirtyDbSession = _makeSession(
        id: 'dirty_db',
        exerciseId: dbLat.id,
        at: now.subtract(const Duration(days: 2)),
        weightKg: 6.35,
        targetReps: 12,
        actualReps: 12,
        rpe: 8.5,
      );
      final dbPred = engine.predict(
        exercise: dbLat,
        sessions: [dirtyDbSession],
        desiredReps: 12,
        now: now,
      );
      expect(dbPred.recommendedWeightKg, equals(6.0));
      expect(dbPred.recommendedWeightKg, isNot(equals(6.35)));

      final dirtyCableSession = _makeSession(
        id: 'dirty_cable',
        exerciseId: cableIso.id,
        at: now.subtract(const Duration(days: 2)),
        weightKg: 6.35,
        targetReps: 12,
        actualReps: 12,
        rpe: 8.5,
      );
      final cablePred = engine.predict(
        exercise: cableIso,
        sessions: [dirtyCableSession],
        desiredReps: 12,
        now: now,
      );
      expect(cablePred.recommendedWeightKg, equals(6.25));
      expect(cablePred.recommendedWeightKg, isNot(equals(6.35)));
    });

    test(
        'predictWorkingSetSequence models rest-interval decay (45s vs 150s), rep-range back-off, prior synergist fatigue, and personal kDecay',
        () {
      // 1. Shorter rest (45s) decays faster than longer rest (150s)
      final shortRest = engine.predictWorkingSetSequence(
        exercise: bench,
        sessions: const [],
        setCount: 4,
        set1WeightKg: 100.0,
        targetReps: 10,
        restSeconds: 45,
        now: now,
      );
      final longRest = engine.predictWorkingSetSequence(
        exercise: bench,
        sessions: const [],
        setCount: 4,
        set1WeightKg: 100.0,
        targetReps: 10,
        restSeconds: 150,
        now: now,
      );
      expect(shortRest.length, equals(4));
      expect(shortRest.first.weightKg, equals(100.0));
      expect(shortRest.first.targetReps, equals(10));
      expect(shortRest.first.targetRirLabel, equals('1–2 RIR'));
      expect(
        shortRest.last.predictedFatigueDropPct,
        greaterThan(longRest.last.predictedFatigueDropPct),
      );
      // Short-rest 4-set compound should trigger a real-increment back-off to keep reps >= 8
      expect(shortRest.any((s) => s.isBackoffForRepRange), isTrue);
      for (final s in shortRest) {
        expect(s.targetReps, inInclusiveRange(8, 10));
        expect(s.weightKg % 2.5, closeTo(0.0, 1e-6));
      }

      // 2. Prior synergist / primary fatigue increases fatigue drop
      final freshTri = engine.predictWorkingSetSequence(
        exercise: ExerciseCatalog.byId['ex_cable_tricep_pushdown']!,
        sessions: const [],
        setCount: 3,
        set1WeightKg: 25.0,
        targetReps: 12,
        restSeconds: 75,
        exerciseOrderIndex: 0,
        now: now,
      );
      final fatiguedTri = engine.predictWorkingSetSequence(
        exercise: ExerciseCatalog.byId['ex_cable_tricep_pushdown']!,
        sessions: const [],
        setCount: 3,
        set1WeightKg: 25.0,
        targetReps: 12,
        restSeconds: 75,
        exerciseOrderIndex: 4,
        priorPrimaryMuscles: const {MuscleGroup.chest},
        priorSynergistMuscles: const {MuscleGroup.triceps},
        now: now,
      );
      expect(freshTri.first.targetRirLabel, equals('0–1 RIR'));
      expect(
        fatiguedTri.last.predictedFatigueDropPct,
        greaterThan(freshTri.last.predictedFatigueDropPct),
      );

      // 3. Personal multi-set history adapts kDecay (fast fatiguing vs steady lifter)
      final highDecayHistory = List.generate(
        3,
        (idx) => WorkoutSession(
          id: 'hd_$idx',
          routineId: 'r1',
          trainingDayId: 'd1',
          dayName: 'Push',
          startedAt: now.subtract(Duration(days: (idx + 1) * 4, hours: 1)),
          completedAt: now.subtract(Duration(days: (idx + 1) * 4)),
          exercises: [
            WorkoutExerciseLog(
              id: 'log_hd_$idx',
              exerciseId: bench.id,
              desiredReps: 10,
              sets: const [
                SetEntry(
                  id: 's1',
                  setNumber: 1,
                  weightKg: 100.0,
                  targetReps: 10,
                  actualReps: 10,
                  completed: true,
                ),
                SetEntry(
                  id: 's2',
                  setNumber: 2,
                  weightKg: 100.0,
                  targetReps: 10,
                  actualReps: 8,
                  completed: true,
                ),
                SetEntry(
                  id: 's3',
                  setNumber: 3,
                  weightKg: 100.0,
                  targetReps: 10,
                  actualReps: 6,
                  completed: true,
                ),
              ],
            ),
          ],
        ),
      );
      final lowDecayHistory = List.generate(
        3,
        (idx) => WorkoutSession(
          id: 'ld_$idx',
          routineId: 'r1',
          trainingDayId: 'd1',
          dayName: 'Push',
          startedAt: now.subtract(Duration(days: (idx + 1) * 4, hours: 1)),
          completedAt: now.subtract(Duration(days: (idx + 1) * 4)),
          exercises: [
            WorkoutExerciseLog(
              id: 'log_ld_$idx',
              exerciseId: bench.id,
              desiredReps: 10,
              sets: const [
                SetEntry(
                  id: 's1',
                  setNumber: 1,
                  weightKg: 100.0,
                  targetReps: 10,
                  actualReps: 10,
                  completed: true,
                ),
                SetEntry(
                  id: 's2',
                  setNumber: 2,
                  weightKg: 100.0,
                  targetReps: 10,
                  actualReps: 10,
                  completed: true,
                ),
                SetEntry(
                  id: 's3',
                  setNumber: 3,
                  weightKg: 100.0,
                  targetReps: 10,
                  actualReps: 10,
                  completed: true,
                ),
              ],
            ),
          ],
        ),
      );
      final kHigh =
          engine.learnIntraExerciseFatigueDecay(bench, highDecayHistory, now: now);
      final kLow =
          engine.learnIntraExerciseFatigueDecay(bench, lowDecayHistory, now: now);
      expect(kHigh, greaterThan(kLow));
      expect(kHigh, inInclusiveRange(0.02, 0.14));
      expect(kLow, inInclusiveRange(0.02, 0.14));

      // 4. Deload mode prescribes 3–4 RIR with minimal fatigue drop
      final deloadSeq = engine.predictWorkingSetSequence(
        exercise: bench,
        sessions: const [],
        setCount: 2,
        set1WeightKg: 100.0,
        targetReps: 10,
        isDeload: true,
        now: now,
      );
      expect(deloadSeq.first.targetRirLabel, equals('3–4 RIR'));
      expect(deloadSeq.last.weightKg, equals(100.0));
    });

    test(
        'min-load short-rest sets NEVER collapse to 0.0 kg or sub-20kg barbell, Close-Grip Bench uses 1–2 RIR, and FitNotes ramp + climbing-RPE sets learn real kDecay',
        () {
      final cableIso = ExerciseCatalog.byId['ex_cable_lateral_raise']!;
      final pinMachine = ExerciseCatalog.byId['ex_leg_extension']!;
      final legPress = ExerciseCatalog.byId['ex_leg_press']!;
      final closeGripBench = ExerciseCatalog.byId['ex_close_grip_bench']!;

      // Minimum loads under 5 short-rest (45s) sets must never collapse to 0.0 kg
      // or below 20.0 kg empty Olympic bar.
      for (final (ex, minLoad) in [
        (cableIso, 1.25),
        (pinMachine, 2.5),
        (legPress, 5.0),
        (bench, 20.0),
      ]) {
        final seq = engine.predictWorkingSetSequence(
          exercise: ex,
          sessions: const [],
          setCount: 5,
          set1WeightKg: minLoad,
          targetReps: 10,
          restSeconds: 45,
          now: now,
        );
        for (final s in seq) {
          expect(
            s.weightKg,
            equals(minLoad),
            reason: '${ex.id} at min load $minLoad kg must never drop to ${s.weightKg}',
          );
          expect(s.isBackoffForRepRange, isFalse);
        }
      }

      // NaN / 0 / negative loads handled safely without throwing
      final nanSeq = engine.predictWorkingSetSequence(
        exercise: bench,
        sessions: const [],
        setCount: 3,
        set1WeightKg: double.nan,
        targetReps: 10,
        now: now,
      );
      expect(nanSeq.every((s) => s.weightKg.isFinite && s.weightKg == 0.0), isTrue);

      // Multi-muscle barbell compound (Close-Grip Barbell Bench) prescribes 1–2 RIR
      final cgSeq = engine.predictWorkingSetSequence(
        exercise: closeGripBench,
        sessions: const [],
        setCount: 3,
        set1WeightKg: 80.0,
        targetReps: 8,
        now: now,
      );
      expect(cgSeq.first.targetRirLabel, equals('1–2 RIR'));

      // Climbing-RPE straight sets (10@RPE7 -> 10@RPE8 -> 10@RPE9) yield higher
      // kDecay than flat-RPE straight sets (10@RPE7 -> 10@RPE7 -> 10@RPE7).
      WorkoutSession makeStraightRpeSession(String id, List<double> rpes) =>
          WorkoutSession(
            id: id,
            routineId: 'r1',
            trainingDayId: 'd1',
            dayName: 'Push',
            startedAt: now.subtract(const Duration(days: 3, hours: 1)),
            completedAt: now.subtract(const Duration(days: 3)),
            exercises: [
              WorkoutExerciseLog(
                id: 'log_$id',
                exerciseId: bench.id,
                desiredReps: 10,
                sets: [
                  for (var i = 0; i < rpes.length; i++)
                    SetEntry(
                      id: '${id}_$i',
                      setNumber: i + 1,
                      weightKg: 80.0,
                      targetReps: 10,
                      actualReps: 10,
                      rpe: rpes[i],
                      completed: true,
                    ),
                ],
              ),
            ],
          );
      final kClimb = engine.learnIntraExerciseFatigueDecay(
        bench,
        [makeStraightRpeSession('climb', [7.0, 8.0, 9.5])],
        now: now,
      );
      final kFlat = engine.learnIntraExerciseFatigueDecay(
        bench,
        [makeStraightRpeSession('flat', [7.0, 7.0, 7.0])],
        now: now,
      );
      expect(kClimb, greaterThan(kFlat));

      // FitNotes ramp-up pyramid (isWarmup: false on 97/147/197, top zone 237->247)
      // filters out ramp sets and learns decay from the top working sets.
      final fitnotesRamp = WorkoutSession(
        id: 'fn_ramp',
        routineId: 'r1',
        trainingDayId: 'fitnotes_import',
        dayName: 'FitNotes',
        startedAt: now.subtract(const Duration(days: 2, hours: 1)),
        completedAt: now.subtract(const Duration(days: 2)),
        exercises: [
          WorkoutExerciseLog(
            id: 'log_ramp',
            exerciseId: legPress.id,
            desiredReps: 10,
            sets: const [
              SetEntry(id: 'r1', setNumber: 1, weightKg: 95.0, targetReps: 8, actualReps: 8, completed: true),
              SetEntry(id: 'r2', setNumber: 2, weightKg: 145.0, targetReps: 5, actualReps: 5, completed: true),
              SetEntry(id: 'r3', setNumber: 3, weightKg: 195.0, targetReps: 12, actualReps: 12, completed: true),
              SetEntry(id: 'r4', setNumber: 4, weightKg: 195.0, targetReps: 12, actualReps: 8, completed: true),
            ],
          ),
        ],
      );
      final kRamp = engine.learnIntraExerciseFatigueDecay(
        legPress,
        [fitnotesRamp],
        now: now,
      );
      expect(kRamp, greaterThan(0.07));
    });
  });
}

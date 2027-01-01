import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/data/exercise_catalog.dart';
import 'package:ironiq_gym_app/data/preset_templates.dart';
import 'package:ironiq_gym_app/engine/routine_evolution_engine.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';

WorkoutSession _buildSession({
  required String id,
  required DateTime at,
  required String exerciseId,
  required double weightKg,
  required int targetReps,
  int? actualReps,
  int setCount = 3,
  int? completedSets,
  double? rpe,
}) {
  final doneCount = completedSets ?? setCount;
  return WorkoutSession(
    id: id,
    routineId: 'routine_full_body',
    trainingDayId: 'day_fb_1',
    dayName: 'Full Body A',
    startedAt: at,
    completedAt: at.add(const Duration(minutes: 45)),
    exercises: [
      WorkoutExerciseLog(
        id: 'log_$id',
        exerciseId: exerciseId,
        desiredReps: targetReps,
        sets: List.generate(setCount, (i) {
          final isDone = i < doneCount;
          return SetEntry(
            id: 'set_${id}_$i',
            setNumber: i + 1,
            weightKg: weightKg,
            targetReps: targetReps,
            actualReps: isDone ? (actualReps ?? targetReps) : 0,
            rpe: isDone ? rpe : null,
            completed: isDone,
          );
        }),
      ),
    ],
  );
}

void main() {
  group('Full Body 3-Day FitNotes-biased preset template', () {
    test(
        'has 3 station-grouped cable-focused days (8/8/7 lifts × 2 sets), ex_cable_rear_delt_fly, zero leg raises & zero face pulls',
        () {
      final fullBody = PresetTemplates.builtInRoutines()
          .firstWhere((r) => r.id == 'routine_full_body');

      expect(fullBody.name, equals('Full Body 3-Day'));
      expect(fullBody.days.length, equals(3));
      expect(
        fullBody.days.map((d) => d.id).toList(),
        equals(['day_fb_1', 'day_fb_2', 'day_fb_3']),
      );
      expect(
        fullBody.days.map((d) => d.exercises.length).toList(),
        equals([8, 8, 7]),
      );

      for (final day in fullBody.days) {
        for (final slot in day.exercises) {
          expect(
            ExerciseCatalog.byId.containsKey(slot.exerciseId),
            isTrue,
            reason: 'Missing catalog ID ${slot.exerciseId}',
          );
          expect(slot.targetSets, equals(2), reason: '${day.id}:${slot.exerciseId}');
          expect(
            slot.exerciseId,
            isNot(equals('ex_hanging_leg_raise')),
            reason: 'No leg raises in Full Body 3-Day',
          );
          expect(
            slot.exerciseId,
            isNot(equals('ex_cable_face_pull')),
            reason: 'Replaced face pulls with superior ex_cable_rear_delt_fly',
          );
        }
      }

      // Day A: 45° Leg Press, Incline DB Press, Incline DB Curl, 4 consecutive cable lifts, Lying Leg Curl.
      final dayA = fullBody.days[0];
      expect(
        dayA.exercises.map((e) => e.exerciseId).toList(),
        equals([
          'ex_leg_press',
          'ex_incline_db_press',
          'ex_incline_db_curl',
          'ex_seated_cable_row',
          'ex_cable_lateral_raise',
          'ex_cable_tricep_pushdown',
          'ex_cable_crunch',
          'ex_lying_leg_curl',
        ]),
      );
      expect(
        dayA.exercises
            .sublist(3, 7)
            .map((e) => ExerciseCatalog.byId[e.exerciseId]!.equipment)
            .toList(),
        everyElement(equals(EquipmentType.cable)),
      );

      // Day B: RDL, Machine Chest Press, T-Bar Row, 3 consecutive cable lifts (including ex_cable_rear_delt_fly), Single-Leg Ext & Calf Press.
      final dayB = fullBody.days[1];
      expect(
        dayB.exercises.map((e) => e.exerciseId).toList(),
        equals([
          'ex_romanian_deadlift',
          'ex_machine_chest_press',
          'ex_t_bar_row',
          'ex_lat_pulldown',
          'ex_overhead_cable_extension',
          'ex_cable_rear_delt_fly',
          'ex_single_leg_extension',
          'ex_calf_press',
        ]),
      );
      expect(
        dayB.exercises
            .sublist(3, 6)
            .map((e) => ExerciseCatalog.byId[e.exerciseId]!.equipment)
            .toList(),
        everyElement(equals(EquipmentType.cable)),
      );

      // Day C: Squat, Flat DB Press, T-Bar Row + 4 consecutive cable lifts.
      final dayC = fullBody.days[2];
      expect(
        dayC.exercises.map((e) => e.exerciseId).toList(),
        equals([
          'ex_barbell_back_squat',
          'ex_flat_db_press',
          'ex_t_bar_row',
          'ex_cable_lateral_raise',
          'ex_cable_curl',
          'ex_cable_tricep_pushdown',
          'ex_cable_crunch',
        ]),
      );
      expect(
        dayC.exercises
            .sublist(3, 7)
            .map((e) => ExerciseCatalog.byId[e.exerciseId]!.equipment)
            .toList(),
        everyElement(equals(EquipmentType.cable)),
      );

      // FitNotes alias resolves cleanly to ex_cable_rear_delt_fly.
      expect(
        ExerciseCatalog.matchByNameOrAlias('Single Arm Rear Delt Cable Fly')?.id,
        equals('ex_cable_rear_delt_fly'),
      );
    });
  });

  group('RoutineEvolutionEngine.evaluateRoutine (stability-first)', () {
    const engine = RoutineEvolutionEngine();
    final now = DateTime.utc(2026, 12, 24);
    final routine = PresetTemplates.builtInRoutines()
        .firstWhere((r) => r.id == 'routine_full_body');

    test('returns keep with safe zeros on empty history', () {
      final report = engine.evaluateRoutine(
        routine: routine,
        sessions: const [],
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      expect(report.hasSwapCandidates, isFalse);
      expect(report.keepCount, equals(report.evaluations.length));
      for (final rec in report.evaluations) {
        expect(rec.decision, equals(RoutineEvolutionDecision.keep));
        expect(rec.tenureDays, equals(0));
        expect(rec.e1RmTrendPercent.isFinite, isTrue);
        expect(rec.toJson()['e1RmTrendPercent'], equals(0.0));
      }
    });

    test('enforces >=3-4 month tenure gate: 45 days flat/high RPE MUST keep',
        () {
      // 7 sessions over 45 days, completely flat at 80 kg x 10 @ RPE 9.5.
      final sessions = List.generate(7, (i) {
        final daysAgo = 45 - (i * 7);
        return _buildSession(
          id: 's_short_$i',
          at: now.subtract(Duration(days: daysAgo)),
          exerciseId: 'ex_leg_press',
          weightKg: 140.0,
          targetReps: 10,
          rpe: 9.5,
        );
      });

      final report = engine.evaluateRoutine(
        routine: routine,
        sessions: sessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      final legPress = report.evaluations
          .firstWhere((e) => e.exerciseId == 'ex_leg_press');
      expect(legPress.decision, equals(RoutineEvolutionDecision.keep));
      expect(legPress.shouldSwap, isFalse);
      expect(legPress.tenureDays, lessThan(90));
    });

    test('keeps lift after 120 days when e1RM is still progressing', () {
      // 8 sessions spanning 120 days with steady load progression.
      final sessions = List.generate(8, (i) {
        final daysAgo = 120 - (i * 17);
        return _buildSession(
          id: 's_prog_$i',
          at: now.subtract(Duration(days: daysAgo)),
          exerciseId: 'ex_leg_press',
          weightKg: 120.0 + (i * 5.0),
          targetReps: 10,
          rpe: 8.5,
        );
      });

      final report = engine.evaluateRoutine(
        routine: routine,
        sessions: sessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      final legPress = report.evaluations
          .firstWhere((e) => e.exerciseId == 'ex_leg_press');
      expect(legPress.decision, equals(RoutineEvolutionDecision.keep));
      expect(legPress.tenureDays, greaterThanOrEqualTo(105));
      expect(legPress.e1RmTrendPercent, greaterThan(0.5));
    });

    test(
        'flags considerSwap after 120 days with confirmed 5-session plateau and high RPE',
        () {
      // Initial climb, followed by 5 flat/declining high-RPE sessions over 120+ days.
      final weights = [130.0, 140.0, 145.0, 145.0, 145.0, 145.0, 142.5, 142.5];
      final rpes = [7.5, 8.0, 8.5, 9.0, 9.0, 9.5, 9.5, 9.5];
      final sessions = List.generate(weights.length, (i) {
        final daysAgo = 126 - (i * 18);
        return _buildSession(
          id: 's_plat_$i',
          at: now.subtract(Duration(days: daysAgo)),
          exerciseId: 'ex_leg_press',
          weightKg: weights[i],
          targetReps: 10,
          rpe: rpes[i],
        );
      });

      final report = engine.evaluateRoutine(
        routine: routine,
        sessions: sessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      final legPress = report.evaluations
          .firstWhere((e) => e.exerciseId == 'ex_leg_press');
      expect(legPress.decision, equals(RoutineEvolutionDecision.considerSwap));
      expect(legPress.shouldSwap, isTrue);
      expect(legPress.recommendedReplacementId, isNotNull);

      final replacement =
          ExerciseCatalog.byId[legPress.recommendedReplacementId!];
      expect(replacement, isNotNull);
      expect(replacement!.id, isNot(equals('ex_leg_press')));
      expect(
        replacement.primaryMuscle,
        equals(ExerciseCatalog.byId['ex_leg_press']!.primaryMuscle),
      );
      final dayAIds = routine.days.first.exercises.map((e) => e.exerciseId);
      expect(dayAIds, isNot(contains(replacement.id)));
    });

    test('handles NaN/Infinity weights safely without throwing', () {
      final badSession = _buildSession(
        id: 's_nan',
        at: now.subtract(const Duration(days: 5)),
        exerciseId: 'ex_leg_press',
        weightKg: double.nan,
        targetReps: 10,
        rpe: double.infinity,
      );
      final report = engine.evaluateRoutine(
        routine: routine,
        sessions: [badSession],
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      expect(report.hasSwapCandidates, isFalse);
      expect(() => report.toJson(), returnsNormally);
    });

    test('returns keep after a >60-day layoff + lighter comeback sessions', () {
      // 6 pre-layoff sessions spanning 90 days, then an 80-day hiatus, then 2 lighter comeback sessions.
      final preLayoff = List.generate(6, (i) {
        final daysAgo = 180 - (i * 15);
        return _buildSession(
          id: 's_pre_$i',
          at: now.subtract(Duration(days: daysAgo)),
          exerciseId: 'ex_leg_press',
          weightKg: 160.0,
          targetReps: 10,
          rpe: 9.0,
        );
      });
      final comeback = [
        _buildSession(
          id: 's_back_1',
          at: now.subtract(const Duration(days: 10)),
          exerciseId: 'ex_leg_press',
          weightKg: 120.0,
          targetReps: 10,
          rpe: 8.5,
        ),
        _buildSession(
          id: 's_back_2',
          at: now.subtract(const Duration(days: 3)),
          exerciseId: 'ex_leg_press',
          weightKg: 120.0,
          targetReps: 10,
          rpe: 9.0,
        ),
      ];

      final report = engine.evaluateRoutine(
        routine: routine,
        sessions: [...preLayoff, ...comeback],
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      final legPress = report.evaluations
          .firstWhere((e) => e.exerciseId == 'ex_leg_press');
      expect(legPress.decision, equals(RoutineEvolutionDecision.keep));
      expect(legPress.sessionCount, equals(2));
    });

    test(
        'assigns distinct replacement IDs when two same-muscle lifts stall on the same day',
        () {
      final weightsLegPress = [
        130.0, 140.0, 145.0, 145.0, 145.0, 145.0, 142.5, 142.5,
      ];
      final weightsLegCurl = [
        45.0, 50.0, 52.5, 52.5, 52.5, 52.5, 50.0, 50.0,
      ];
      final rpes = [7.5, 8.0, 8.5, 9.0, 9.0, 9.5, 9.5, 9.5];

      final sessions = List.generate(8, (i) {
        final at = now.subtract(Duration(days: 126 - (i * 18)));
        return WorkoutSession(
          id: 's_dual_$i',
          routineId: 'routine_full_body',
          trainingDayId: 'day_fb_1',
          dayName: 'Full Body A',
          startedAt: at,
          completedAt: at.add(const Duration(minutes: 45)),
          exercises: [
            WorkoutExerciseLog(
              id: 'log_lp_$i',
              exerciseId: 'ex_leg_press',
              desiredReps: 10,
              sets: List.generate(
                3,
                (s) => SetEntry(
                  id: 'lp_${i}_$s',
                  setNumber: s + 1,
                  weightKg: weightsLegPress[i],
                  targetReps: 10,
                  actualReps: 10,
                  rpe: rpes[i],
                  completed: true,
                ),
              ),
            ),
            WorkoutExerciseLog(
              id: 'log_lc_$i',
              exerciseId: 'ex_lying_leg_curl',
              desiredReps: 12,
              sets: List.generate(
                3,
                (s) => SetEntry(
                  id: 'lc_${i}_$s',
                  setNumber: s + 1,
                  weightKg: weightsLegCurl[i],
                  targetReps: 12,
                  actualReps: 12,
                  rpe: rpes[i],
                  completed: true,
                ),
              ),
            ),
          ],
        );
      });

      final report = engine.evaluateRoutine(
        routine: routine,
        sessions: sessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      final lpRec = report.evaluations
          .firstWhere((e) => e.exerciseId == 'ex_leg_press');
      final lcRec = report.evaluations
          .firstWhere((e) => e.exerciseId == 'ex_lying_leg_curl');
      expect(lpRec.shouldSwap, isTrue);
      expect(lcRec.shouldSwap, isTrue);
      expect(
        lpRec.recommendedReplacementId,
        isNot(equals(lcRec.recommendedReplacementId)),
      );
    });
  });

  group('RoutineEvolutionEngine.planDayAdjustments (90-day consistency-first)',
      () {
    const engine = RoutineEvolutionEngine();
    final now = DateTime.utc(2026, 12, 24);
    final singleExerciseDay = const TrainingDayTemplate(
      id: 'day_test',
      name: 'Test Day',
      focus: 'Quads',
      exercises: [
        TrainingDayExercise(
          exerciseId: 'ex_leg_press',
          targetSets: 4,
          targetReps: 10,
          restSeconds: 120,
        ),
      ],
    );

    test('keeps consistent when <2 recent sessions exist', () {
      final oneRecent = _buildSession(
        id: 's1',
        at: now.subtract(const Duration(days: 5)),
        exerciseId: 'ex_leg_press',
        weightKg: 140.0,
        targetReps: 10,
        setCount: 4,
        rpe: 7.0,
      );
      final plan = engine.planDayAdjustments(
        dayTemplate: singleExerciseDay,
        sessions: [oneRecent],
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      final adj = plan.adjustments.single;
      expect(adj.action, equals(DayAdjustmentAction.keepConsistent));
      expect(adj.hasChange, isFalse);
      expect(adj.recentSessionsUsed, equals(1));
      expect(adj.recommendedWeightKg, equals(140.0));
    });

    test('keeps consistent during normal high-RPE consolidation (no churn)', () {
      final sessions = [
        _buildSession(
          id: 'c1',
          at: now.subtract(const Duration(days: 14)),
          exerciseId: 'ex_leg_press',
          weightKg: 140.0,
          targetReps: 10,
          setCount: 4,
          rpe: 9.0,
        ),
        _buildSession(
          id: 'c2',
          at: now.subtract(const Duration(days: 4)),
          exerciseId: 'ex_leg_press',
          weightKg: 140.0,
          targetReps: 10,
          setCount: 4,
          rpe: 9.0,
        ),
      ];
      final plan = engine.planDayAdjustments(
        dayTemplate: singleExerciseDay,
        sessions: sessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      final adj = plan.adjustments.single;
      expect(adj.action, equals(DayAdjustmentAction.keepConsistent));
      expect(adj.hasChange, isFalse);
      expect(adj.recommendedWeightKg, equals(140.0));
    });

    test('recommends readyToProgress after 2 clean low/moderate-RPE sessions',
        () {
      final sessions = [
        _buildSession(
          id: 'm1',
          at: now.subtract(const Duration(days: 12)),
          exerciseId: 'ex_leg_press',
          weightKg: 140.0,
          targetReps: 10,
          setCount: 4,
          rpe: 7.0,
        ),
        _buildSession(
          id: 'm2',
          at: now.subtract(const Duration(days: 3)),
          exerciseId: 'ex_leg_press',
          weightKg: 140.0,
          targetReps: 10,
          setCount: 4,
          rpe: 7.0,
        ),
      ];
      final plan = engine.planDayAdjustments(
        dayTemplate: singleExerciseDay,
        sessions: sessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      final adj = plan.adjustments.single;
      expect(adj.action, equals(DayAdjustmentAction.readyToProgress));
      expect(adj.hasChange, isTrue);
      expect(adj.recommendedWeightKg, equals(145.0));
      expect(adj.recommendedReps, equals(10));
      expect(adj.recommendedSets, equals(4));
    });

    test('stale >90-day old sessions do NOT override latest 90-day reality', () {
      // Stale 6-month-old sessions at 220 kg with severe shortfall should be
      // ignored when latest 90 days have 2 clean sessions at 140 kg.
      final sessions = [
        _buildSession(
          id: 'old1',
          at: now.subtract(const Duration(days: 180)),
          exerciseId: 'ex_leg_press',
          weightKg: 220.0,
          targetReps: 10,
          setCount: 4,
          completedSets: 1,
          rpe: 10.0,
        ),
        _buildSession(
          id: 'old2',
          at: now.subtract(const Duration(days: 150)),
          exerciseId: 'ex_leg_press',
          weightKg: 220.0,
          targetReps: 10,
          setCount: 4,
          completedSets: 1,
          rpe: 10.0,
        ),
        _buildSession(
          id: 'rec1',
          at: now.subtract(const Duration(days: 15)),
          exerciseId: 'ex_leg_press',
          weightKg: 140.0,
          targetReps: 10,
          setCount: 4,
          rpe: 7.0,
        ),
        _buildSession(
          id: 'rec2',
          at: now.subtract(const Duration(days: 4)),
          exerciseId: 'ex_leg_press',
          weightKg: 140.0,
          targetReps: 10,
          setCount: 4,
          rpe: 7.0,
        ),
      ];
      final plan = engine.planDayAdjustments(
        dayTemplate: singleExerciseDay,
        sessions: sessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      final adj = plan.adjustments.single;
      expect(adj.recentSessionsUsed, equals(2));
      expect(adj.currentWeightKg, equals(140.0));
      expect(adj.action, equals(DayAdjustmentAction.readyToProgress));
      expect(adj.recommendedWeightKg, equals(145.0));
    });

    test('skipped/unattempted exercises in early-finished workouts do NOT trigger fatigueDeload',
        () {
      final sessions = [
        _buildSession(
          id: 'u1',
          at: now.subtract(const Duration(days: 10)),
          exerciseId: 'ex_leg_press',
          weightKg: 140.0,
          targetReps: 10,
          setCount: 4,
          completedSets: 0,
        ),
        _buildSession(
          id: 'u2',
          at: now.subtract(const Duration(days: 3)),
          exerciseId: 'ex_leg_press',
          weightKg: 140.0,
          targetReps: 10,
          setCount: 4,
          completedSets: 0,
        ),
      ];
      final plan = engine.planDayAdjustments(
        dayTemplate: singleExerciseDay,
        sessions: sessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      final adj = plan.adjustments.single;
      expect(adj.action, equals(DayAdjustmentAction.keepConsistent));
      expect(adj.recentSessionsUsed, equals(0));
      expect(adj.hasChange, isFalse);
    });

    test(
        'cross-routine rep-range mismatch (5x5 @ 100 kg planned for 4x10) scales weight down safely and holds keepConsistent',
        () {
      final sessions = [
        _buildSession(
          id: 'r1',
          at: now.subtract(const Duration(days: 10)),
          exerciseId: 'ex_leg_press',
          weightKg: 100.0,
          targetReps: 5,
          actualReps: 5,
          setCount: 5,
          rpe: 7.5,
        ),
        _buildSession(
          id: 'r2',
          at: now.subtract(const Duration(days: 3)),
          exerciseId: 'ex_leg_press',
          weightKg: 100.0,
          targetReps: 5,
          actualReps: 5,
          setCount: 5,
          rpe: 7.5,
        ),
      ];
      final plan = engine.planDayAdjustments(
        dayTemplate: singleExerciseDay, // target 4x10
        sessions: sessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      final adj = plan.adjustments.single;
      expect(adj.action, equals(DayAdjustmentAction.keepConsistent));
      expect(adj.hasChange, isFalse);
      expect(adj.currentWeightKg, lessThan(100.0));
      expect(adj.currentWeightKg, greaterThan(60.0));
      expect(adj.recommendedWeightKg, equals(adj.currentWeightKg));
    });

    test(
        '+2 actual-rep overshoot (targetReps 10, actualReps 12 @ 140 kg, RPE 8.0) keeps currentWeightKg == 140.0 and triggers readyToProgress (140.0 -> 145.0 kg)',
        () {
      final sessions = [
        _buildSession(
          id: 'ov1',
          at: now.subtract(const Duration(days: 10)),
          exerciseId: 'ex_leg_press',
          weightKg: 140.0,
          targetReps: 10,
          actualReps: 10,
          setCount: 4,
          rpe: 8.0,
        ),
        _buildSession(
          id: 'ov2',
          at: now.subtract(const Duration(days: 3)),
          exerciseId: 'ex_leg_press',
          weightKg: 140.0,
          targetReps: 10,
          actualReps: 12,
          setCount: 4,
          rpe: 8.0,
        ),
      ];
      final plan = engine.planDayAdjustments(
        dayTemplate: singleExerciseDay, // target 4x10
        sessions: sessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      final adj = plan.adjustments.single;
      expect(adj.currentWeightKg, equals(140.0));
      expect(adj.action, equals(DayAdjustmentAction.readyToProgress));
      expect(adj.recommendedWeightKg, equals(145.0));
      expect(adj.recommendedReps, equals(10));
    });

    test('double-progression bumps +1 rep when single weight jump > 8% with rep headroom',
        () {
      const dbLatDay = TrainingDayTemplate(
        id: 'day_dblat',
        name: 'Shoulders',
        focus: 'Delts',
        exercises: [
          TrainingDayExercise(
            exerciseId: 'ex_db_lateral_raise',
            targetSets: 3,
            targetReps: 12,
            restSeconds: 60,
          ),
        ],
      );
      final sessions = [
        _buildSession(
          id: 'dp1',
          at: now.subtract(const Duration(days: 10)),
          exerciseId: 'ex_db_lateral_raise',
          weightKg: 10.0,
          targetReps: 12,
          rpe: 7.5,
        ),
        _buildSession(
          id: 'dp2',
          at: now.subtract(const Duration(days: 3)),
          exerciseId: 'ex_db_lateral_raise',
          weightKg: 10.0,
          targetReps: 12,
          rpe: 7.5,
        ),
      ];
      final plan = engine.planDayAdjustments(
        dayTemplate: dbLatDay,
        sessions: sessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      final adj = plan.adjustments.single;
      expect(adj.action, equals(DayAdjustmentAction.readyToProgress));
      expect(adj.recommendedWeightKg, equals(10.0));
      expect(adj.recommendedReps, equals(13));
    });

    test('recommends fatigueDeload on consecutive completion shortfall', () {
      final sessions = [
        _buildSession(
          id: 'f1',
          at: now.subtract(const Duration(days: 10)),
          exerciseId: 'ex_leg_press',
          weightKg: 160.0,
          targetReps: 10,
          setCount: 4,
          completedSets: 2,
          rpe: 9.5,
        ),
        _buildSession(
          id: 'f2',
          at: now.subtract(const Duration(days: 3)),
          exerciseId: 'ex_leg_press',
          weightKg: 160.0,
          targetReps: 10,
          setCount: 4,
          completedSets: 2,
          rpe: 9.8,
        ),
      ];
      final plan = engine.planDayAdjustments(
        dayTemplate: singleExerciseDay,
        sessions: sessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      final adj = plan.adjustments.single;
      expect(adj.action, equals(DayAdjustmentAction.fatigueDeload));
      expect(adj.hasChange, isTrue);
      expect(adj.recommendedWeightKg, lessThan(160.0));
    });

    test('handles bodyweight progression and fatigue deload cleanly', () {
      const bwDay = TrainingDayTemplate(
        id: 'day_bw',
        name: 'BW Day',
        focus: 'Back',
        exercises: [
          TrainingDayExercise(
            exerciseId: 'ex_pull_up',
            targetSets: 3,
            targetReps: 8,
            restSeconds: 90,
          ),
        ],
      );

      final masterySessions = [
        _buildSession(
          id: 'bw1',
          at: now.subtract(const Duration(days: 10)),
          exerciseId: 'ex_pull_up',
          weightKg: 0.0,
          targetReps: 8,
          rpe: 7.5,
        ),
        _buildSession(
          id: 'bw2',
          at: now.subtract(const Duration(days: 3)),
          exerciseId: 'ex_pull_up',
          weightKg: 0.0,
          targetReps: 8,
          rpe: 7.0,
        ),
      ];
      final progPlan = engine.planDayAdjustments(
        dayTemplate: bwDay,
        sessions: masterySessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      expect(
        progPlan.adjustments.single.action,
        equals(DayAdjustmentAction.readyToProgress),
      );
      expect(progPlan.adjustments.single.recommendedReps, equals(9));
      expect(progPlan.adjustments.single.recommendedWeightKg, equals(0.0));

      final fatigueSessions = [
        _buildSession(
          id: 'bwf1',
          at: now.subtract(const Duration(days: 10)),
          exerciseId: 'ex_pull_up',
          weightKg: 0.0,
          targetReps: 8,
          completedSets: 1,
          rpe: 9.8,
        ),
        _buildSession(
          id: 'bwf2',
          at: now.subtract(const Duration(days: 3)),
          exerciseId: 'ex_pull_up',
          weightKg: 0.0,
          targetReps: 8,
          completedSets: 1,
          rpe: 9.8,
        ),
      ];
      final deloadPlan = engine.planDayAdjustments(
        dayTemplate: bwDay,
        sessions: fatigueSessions,
        catalog: ExerciseCatalog.builtInExercises,
        now: now,
      );
      expect(
        deloadPlan.adjustments.single.action,
        equals(DayAdjustmentAction.fatigueDeload),
      );
      expect(deloadPlan.adjustments.single.recommendedReps, equals(7));
    });

    test(
        'hard 90% confidence gate blocks readyToProgress when proposed bump has <90% confidence',
        () {
      const benchDay = TrainingDayTemplate(
        id: 'day_bench',
        name: 'Push',
        focus: 'Chest',
        exercises: [
          TrainingDayExercise(
            exerciseId: 'ex_barbell_bench_press',
            targetSets: 3,
            targetReps: 10,
            restSeconds: 120,
          ),
        ],
      );
      // 2 clean sessions at 60 kg x 10 @ RPE 8.2: +2.5 kg (+4.17%) has <90% confidence.
      final borderlineSessions = [
        _buildSession(
          id: 'g1',
          at: now.subtract(const Duration(days: 10)),
          exerciseId: 'ex_barbell_bench_press',
          weightKg: 60.0,
          targetReps: 10,
          rpe: 8.2,
        ),
        _buildSession(
          id: 'g2',
          at: now.subtract(const Duration(days: 3)),
          exerciseId: 'ex_barbell_bench_press',
          weightKg: 60.0,
          targetReps: 10,
          rpe: 8.2,
        ),
      ];
      final plan = engine.planDayAdjustments(
        dayTemplate: benchDay,
        sessions: borderlineSessions,
        catalog: ExerciseCatalog.builtInExercises,
        userBodyWeightKg: 75.0,
        now: now,
      );
      final adj = plan.adjustments.single;
      expect(adj.action, equals(DayAdjustmentAction.keepConsistent));
      expect(adj.hasChange, isFalse);
      expect(adj.recommendedWeightKg, equals(60.0));
      expect(adj.confidence, isNotNull);
      expect(adj.confidence!, lessThan(0.90));
      expect(adj.toJson()['confidence'], equals(adj.confidence));
      expect(adj.rationale, contains('90%'));
    });

    test(
        'allows readyToProgress by 1 increment when proposed bump has >=90% confidence and respects bodyweight realism ceiling',
        () {
      const benchDay = TrainingDayTemplate(
        id: 'day_bench_bw',
        name: 'Push',
        focus: 'Chest',
        exercises: [
          TrainingDayExercise(
            exerciseId: 'ex_barbell_bench_press',
            targetSets: 3,
            targetReps: 8,
            restSeconds: 120,
          ),
        ],
      );

      // Clear headroom at 60 kg x 8 @ RPE 6.5 -> >=90% confidence for 62.5 kg.
      final headroomSessions = [
        _buildSession(
          id: 'hr1',
          at: now.subtract(const Duration(days: 10)),
          exerciseId: 'ex_barbell_bench_press',
          weightKg: 60.0,
          targetReps: 8,
          rpe: 6.5,
        ),
        _buildSession(
          id: 'hr2',
          at: now.subtract(const Duration(days: 3)),
          exerciseId: 'ex_barbell_bench_press',
          weightKg: 60.0,
          targetReps: 8,
          rpe: 6.5,
        ),
      ];
      final okPlan = engine.planDayAdjustments(
        dayTemplate: benchDay,
        sessions: headroomSessions,
        catalog: ExerciseCatalog.builtInExercises,
        userBodyWeightKg: 75.0,
        now: now,
      );
      final okAdj = okPlan.adjustments.single;
      expect(okAdj.action, equals(DayAdjustmentAction.readyToProgress));
      expect(okAdj.recommendedWeightKg, equals(62.5));
      expect(okAdj.confidence, isNotNull);
      expect(okAdj.confidence!, greaterThanOrEqualTo(0.90));

      // 58 kg lifter sitting AT bodyweight-realistic bench ceiling (58 * 1.75 = 100 kg):
      // attempting to bump from 100.0 -> 102.5 kg MUST be blocked with ceiling rationale.
      final ceilingSessions = [
        _buildSession(
          id: 'bc1',
          at: now.subtract(const Duration(days: 10)),
          exerciseId: 'ex_barbell_bench_press',
          weightKg: 100.0,
          targetReps: 8,
          rpe: 6.5,
        ),
        _buildSession(
          id: 'bc2',
          at: now.subtract(const Duration(days: 3)),
          exerciseId: 'ex_barbell_bench_press',
          weightKg: 100.0,
          targetReps: 8,
          rpe: 6.5,
        ),
      ];
      final cappedPlan = engine.planDayAdjustments(
        dayTemplate: benchDay,
        sessions: ceilingSessions,
        catalog: ExerciseCatalog.builtInExercises,
        userBodyWeightKg: 58.0,
        now: now,
      );
      final cappedAdj = cappedPlan.adjustments.single;
      expect(cappedAdj.action, equals(DayAdjustmentAction.keepConsistent));
      expect(cappedAdj.recommendedWeightKg, equals(100.0));
      expect(cappedAdj.rationale, contains('bodyweight-realistic'));
    });
  });

  group('GymStore & AgentController routine evolution + day adjustments', () {
    late InMemoryStorage storage;
    late GymStore store;
    final now = DateTime.utc(2026, 12, 24);

    setUp(() async {
      storage = InMemoryStorage();
      store = GymStore(storage: storage, seedInitialData: true);
      await store.init(now: now);
      await store.switchRoutine('routine_full_body');
    });

    test('getToolSchemas() and AgentController.allowedCommands stay 100% synced and every command is dispatched',
        () async {
      final schemaNames = store.agentController
          .getToolSchemas()
          .map((t) => t.name)
          .toSet();
      expect(schemaNames, equals(store.agentController.allowedCommands));
      expect(schemaNames.length, equals(53));
      expect(schemaNames, contains('update_subgroup_bias'));
      expect(schemaNames, contains('set_exercise_base_weight'));
      expect(schemaNames, contains('update_routine_cardio'));
      expect(schemaNames, contains('get_nutrition_summary'));
      expect(schemaNames, contains('log_food_entry'));
      expect(schemaNames, contains('log_supplement'));
      expect(schemaNames, contains('update_supplement_reminder'));
      for (final cmd in schemaNames) {
        final res = await store.agentController.executeCommand(cmd, const {});
        expect(
          res.error ?? '',
          isNot(contains('Unknown command')),
          reason: 'Schema command "$cmd" is not wired in executeCommand()',
        );
      }
    });

    test(
        'startWorkout seeds 90-day baseline (not pre-overloaded), dismiss keeps baseline, and applyActiveDayAdjustments updates only uncompleted sets',
        () async {
      // Seed 2 clean recent sessions for ex_leg_press (leaving the other 7 Day A lifts untouched).
      // 142.0 kg = 47 kg 45° sled + 2×47.5 kg plates (achievable on 47 kg sled).
      final dayA = store.activeRoutine.days.first;
      await store.startWorkout(
        dayA,
        now: now.subtract(const Duration(days: 10)),
      );
      for (final s in store.activeSession!.exercises.first.sets
          .where((s) => !s.isWarmup)) {
        await store.updateActiveSet(
          exerciseId: 'ex_leg_press',
          setId: s.id,
          weightKg: 142.0,
          actualReps: 10,
          rpe: 7.0,
          completed: true,
        );
      }
      await store.finishActiveWorkout(
        completedAt: now.subtract(const Duration(days: 10)),
      );

      await store.startWorkout(
        dayA,
        now: now.subtract(const Duration(days: 3)),
      );
      for (final s in store.activeSession!.exercises.first.sets
          .where((s) => !s.isWarmup)) {
        await store.updateActiveSet(
          exerciseId: 'ex_leg_press',
          setId: s.id,
          weightKg: 142.0,
          actualReps: 10,
          rpe: 7.0,
          completed: true,
        );
      }
      await store.finishActiveWorkout(
        completedAt: now.subtract(const Duration(days: 3)),
      );

      // Start fresh workout today: initial working sets MUST hold exact 142.0 kg baseline
      // while warm-up sets are prepended with restSeconds!
      final started = await store.startWorkout(dayA, now: now);
      final plan = store.activeDayAdjustmentPlan;
      expect(plan, isNotNull);
      expect(store.activeDayAdjustmentsApplied, isFalse);

      final legWarmups = started.exercises.first.sets
          .where((s) => s.isWarmup)
          .toList();
      final legWorking = started.exercises.first.sets
          .where((s) => !s.isWarmup)
          .toList();
      expect(legWarmups, isNotEmpty);
      expect(legWarmups.every((s) => s.restSeconds != null && s.restSeconds! >= 30), isTrue);
      for (final s in legWorking) {
        expect(s.weightKg, equals(142.0));
        expect(s.targetReps, equals(10));
      }

      // Untouched Day A exercises must NOT be flagged fatigueDeload.
      for (final other in plan!.adjustments.where(
        (a) => a.exerciseId != 'ex_leg_press',
      )) {
        expect(
          other.action,
          isNot(equals(DayAdjustmentAction.fatigueDeload)),
          reason: '${other.exerciseId} was never attempted and must not deload',
        );
      }

      final legAdj = plan.adjustments
          .firstWhere((a) => a.exerciseId == 'ex_leg_press');
      expect(legAdj.action, equals(DayAdjustmentAction.readyToProgress));
      expect(legAdj.currentWeightKg, equals(142.0));
      expect(legAdj.recommendedWeightKg, equals(147.0));

      // Dismissing keeps all working sets at 142.0 kg baseline.
      store.dismissActiveDayAdjustments();
      expect(store.activeDayAdjustmentPlan, isNull);
      for (final s in store.activeSession!.exercises.first.sets
          .where((s) => !s.isWarmup)) {
        expect(s.weightKg, equals(142.0));
      }
      await store.cancelActiveWorkout();

      // Restart workout, complete working set 1 at baseline 142.0 kg, then apply adjustments.
      final restarted = await store.startWorkout(dayA, now: now);
      final restartedWorking = restarted.exercises.first.sets
          .where((s) => !s.isWarmup)
          .toList();
      expect(restartedWorking.first.weightKg, equals(142.0));
      final firstSet = restartedWorking.first;
      await store.updateActiveSet(
        exerciseId: 'ex_leg_press',
        setId: firstSet.id,
        actualReps: 10,
        completed: true,
      );

      final applied = await store.applyActiveDayAdjustments();
      expect(applied, isTrue);
      expect(store.activeDayAdjustmentsApplied, isTrue);

      final updatedLegWorkingSets = store.activeSession!.exercises.first.sets
          .where((s) => !s.isWarmup)
          .toList();
      expect(updatedLegWorkingSets.first.completed, isTrue);
      expect(updatedLegWorkingSets.first.weightKg, equals(142.0));
      for (final s in updatedLegWorkingSets.skip(1)) {
        expect(s.weightKg, equals(147.0));
        expect(s.targetReps, equals(10));
      }

      // Calling apply again is a no-op.
      expect(await store.applyActiveDayAdjustments(), isFalse);
    });

    test(
        'global and per-exercise AI toggles revert to exact previous workout numbers and persist aiRecommendationsEnabled',
        () async {
      final dayA = store.activeRoutine.days.first;
      // Record a previous workout with exact 135 kg x 9 on ex_leg_press.
      await store.startWorkout(
        dayA,
        now: now.subtract(const Duration(days: 5)),
      );
      for (final s in store.activeSession!.exercises.first.sets
          .where((s) => !s.isWarmup)) {
        await store.updateActiveSet(
          exerciseId: 'ex_leg_press',
          setId: s.id,
          weightKg: 135.0,
          actualReps: 9,
          rpe: 8.0,
          completed: true,
        );
      }
      await store.finishActiveWorkout(
        completedAt: now.subtract(const Duration(days: 5)),
      );

      final prev = store.previousWorkoutNumbersFor('ex_leg_press');
      expect(prev.hasHistory, isTrue);
      expect(prev.weightKg, equals(135.0));
      expect(prev.reps, equals(9));

      // Start fresh workout with AI enabled, complete 1 working set at 150 kg, then disable AI globally.
      await store.startWorkout(dayA, now: now);
      expect(store.aiRecommendationsEnabled, isTrue);
      expect(store.activeDayAdjustmentPlan, isNotNull);

      final workingBefore = store.activeSession!.exercises.first.sets
          .where((s) => !s.isWarmup)
          .toList();
      final warmupsBefore = store.activeSession!.exercises.first.sets
          .where((s) => s.isWarmup)
          .toList();
      await store.updateActiveSet(
        exerciseId: 'ex_leg_press',
        setId: workingBefore.first.id,
        weightKg: 150.0,
        actualReps: 10,
        completed: true,
      );

      await store.setAiRecommendationsEnabled(false);
      expect(store.aiRecommendationsEnabled, isFalse);
      expect(store.activeDayAdjustmentPlan, isNull);

      final workingAfterOff = store.activeSession!.exercises.first.sets
          .where((s) => !s.isWarmup)
          .toList();
      final warmupsAfterOff = store.activeSession!.exercises.first.sets
          .where((s) => s.isWarmup)
          .toList();
      // Completed set and warm-up sets untouched; uncompleted working sets reverted to 135 kg x 9!
      expect(workingAfterOff.first.weightKg, equals(150.0));
      expect(warmupsAfterOff.length, equals(warmupsBefore.length));
      for (final s in workingAfterOff.skip(1)) {
        expect(s.weightKg, equals(135.0));
        expect(s.targetReps, equals(9));
      }

      // Persists aiRecommendationsEnabled == false across store reload.
      final reloaded = GymStore(storage: storage, seedInitialData: false);
      await reloaded.init(now: now);
      expect(reloaded.aiRecommendationsEnabled, isFalse);

      // Starting a new workout while AI is off seeds exact previous workout numbers with no day plan.
      await reloaded.cancelActiveWorkout();
      await reloaded.startWorkout(dayA, now: now);
      expect(reloaded.activeDayAdjustmentPlan, isNull);
      for (final s in reloaded.activeSession!.exercises.first.sets
          .where((s) => !s.isWarmup)) {
        expect(s.weightKg, equals(135.0));
        expect(s.targetReps, equals(9));
      }

      // Re-enabling AI restores activeDayAdjustmentPlan and allows per-exercise toggle.
      await reloaded.setAiRecommendationsEnabled(true);
      expect(reloaded.aiRecommendationsEnabled, isTrue);
      expect(reloaded.activeDayAdjustmentPlan, isNotNull);

      await reloaded.toggleActiveExerciseAi('ex_leg_press', false);
      expect(
        reloaded.activeSessionAiDisabledExerciseIds,
        contains('ex_leg_press'),
      );
      for (final s in reloaded.activeSession!.exercises.first.sets
          .where((s) => !s.isWarmup)) {
        expect(s.weightKg, equals(135.0));
        expect(s.targetReps, equals(9));
      }

      // applyActiveDayAdjustments must NOT overwrite an exercise with per-exercise AI disabled.
      await reloaded.applyActiveDayAdjustments();
      for (final s in reloaded.activeSession!.exercises.first.sets
          .where((s) => !s.isWarmup)) {
        expect(s.weightKg, equals(135.0));
        expect(s.targetReps, equals(9));
      }

      await reloaded.toggleActiveExerciseAi('ex_leg_press', true);
      expect(
        reloaded.activeSessionAiDisabledExerciseIds,
        isNot(contains('ex_leg_press')),
      );

      // swapExerciseForToday must preserve working-set count (4) without counting prepended warm-up sets.
      final workingBeforeSwap = reloaded.activeSession!.exercises.first.sets
          .where((s) => !s.isWarmup)
          .length;
      final swapped = await reloaded.swapExerciseForToday(
        fromExerciseId: 'ex_leg_press',
        toExerciseId: 'ex_hack_squat',
      );
      expect(swapped, isTrue);
      expect(
        reloaded.activeSession!.exercises.first.sets.length,
        equals(workingBeforeSwap),
      );
    });

    test(
        're-scales uncompleted warm-up sets when working weight changes while preserving completed warm-ups',
        () async {
      final dayA = store.activeRoutine.days.first;
      // Seed heavy leg press history at 140 kg x 10 so Day A generates 2 warm-up sets (62.5 kg & 112.5 kg).
      await store.startWorkout(
        dayA,
        now: now.subtract(const Duration(days: 5)),
      );
      for (final s in store.activeSession!.exercises.first.sets
          .where((s) => !s.isWarmup)) {
        await store.updateActiveSet(
          exerciseId: 'ex_leg_press',
          setId: s.id,
          weightKg: 140.0,
          actualReps: 10,
          rpe: 7.5,
          completed: true,
        );
      }
      await store.finishActiveWorkout(
        completedAt: now.subtract(const Duration(days: 5)),
      );

      await store.startWorkout(dayA, now: now);
      final initialWarmups = store.activeSession!.exercises.first.sets
          .where((s) => s.isWarmup)
          .toList();
      expect(initialWarmups.length, greaterThanOrEqualTo(2));
      final completedWarmupWeight = initialWarmups[0].weightKg;
      final uncompletedWarmupWeightBefore = initialWarmups[1].weightKg;

      // Complete warm-up set 1; leave warm-up set 2 uncompleted.
      await store.updateActiveSet(
        exerciseId: 'ex_leg_press',
        setId: initialWarmups[0].id,
        actualReps: initialWarmups[0].targetReps,
        completed: true,
      );

      // Increase desired reps 10 -> 20 so working weight drops sharply.
      await store.updateDesiredRepsInActiveSession('ex_leg_press', 20);
      final setsAfter = store.activeSession!.exercises.first.sets;
      final warmupsAfter = setsAfter.where((s) => s.isWarmup).toList();
      final workingAfter = setsAfter.where((s) => !s.isWarmup).toList();

      expect(warmupsAfter[0].completed, isTrue);
      expect(warmupsAfter[0].weightKg, equals(completedWarmupWeight));
      expect(warmupsAfter[1].weightKg, lessThan(uncompletedWarmupWeightBefore));
      expect(warmupsAfter[1].weightKg, lessThan(workingAfter.first.weightKg));
      for (var i = 0; i < setsAfter.length; i++) {
        expect(setsAfter[i].setNumber, equals(i + 1));
      }
    });

    test(
        'AgentController supports evaluate_routine_evolution, plan_day_adjustments, and apply_routine_swap + revert_audit_entry round-trip persistence',
        () async {
      // 1. evaluate_routine_evolution via executeCommand
      final evoRes = await store.agentController.executeCommand(
        'evaluate_routine_evolution',
        {'routineId': 'routine_full_body', 'minTenureDays': 120},
      );
      expect(evoRes.ok, isTrue);
      expect(evoRes.data!['routineId'], equals('routine_full_body'));
      expect(evoRes.data!['minTenureDays'], equals(120));

      // Out-of-bounds minTenureDays rejected
      final badEvo = await store.agentController.executeCommand(
        'evaluate_routine_evolution',
        {'minTenureDays': 30},
      );
      expect(badEvo.ok, isFalse);

      // 2. plan_day_adjustments via executeCommand + out-of-bounds rejection
      final planRes = await store.agentController.executeCommand(
        'plan_day_adjustments',
        {'dayId': 'day_fb_1', 'recentWindowDays': 90},
      );
      expect(planRes.ok, isTrue);
      expect(planRes.data!['dayId'], equals('day_fb_1'));
      expect(planRes.data!['recentWindowDays'], equals(90));

      final badPlanLow = await store.agentController.executeCommand(
        'plan_day_adjustments',
        {'dayId': 'day_fb_1', 'recentWindowDays': 10},
      );
      expect(badPlanLow.ok, isFalse);

      final badPlanHigh = await store.agentController.executeCommand(
        'plan_day_adjustments',
        {'dayId': 'day_fb_1', 'recentWindowDays': 365},
      );
      expect(badPlanHigh.ok, isFalse);

      // 3. apply_routine_swap + persistence + revert_audit_entry
      final swapRes = await store.agentController.executeCommand(
        'apply_routine_swap',
        {
          'routineId': 'routine_full_body',
          'dayId': 'day_fb_1',
          'fromExerciseId': 'ex_leg_press',
          'toExerciseId': 'ex_hack_squat',
          'reason': '120-day plateau rotation',
        },
        actor: 'coach-ai',
      );
      expect(swapRes.ok, isTrue);
      expect(swapRes.auditId, isNotNull);

      final dayAAfterSwap = store.activeRoutine.days
          .firstWhere((d) => d.id == 'day_fb_1');
      expect(dayAAfterSwap.exercises.first.exerciseId, equals('ex_hack_squat'));
      expect(dayAAfterSwap.exercises.first.targetSets, equals(2));

      // Reload from storage to confirm persistence.
      final reloaded = GymStore(storage: storage, seedInitialData: false);
      await reloaded.init(now: now);
      final reloadedDayA = reloaded.routines
          .firstWhere((r) => r.id == 'routine_full_body')
          .days
          .firstWhere((d) => d.id == 'day_fb_1');
      expect(reloadedDayA.exercises.first.exerciseId, equals('ex_hack_squat'));

      // Revert via audit entry on reloaded store.
      final revertRes = await reloaded.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': swapRes.auditId},
      );
      expect(revertRes.ok, isTrue);

      final restoredDayA = reloaded.routines
          .firstWhere((r) => r.id == 'routine_full_body')
          .days
          .firstWhere((d) => d.id == 'day_fb_1');
      expect(restoredDayA.exercises.first.exerciseId, equals('ex_leg_press'));

      // Duplicate exercise in same day rejected.
      final dupSwap = await reloaded.agentController.executeCommand(
        'apply_routine_swap',
        {
          'routineId': 'routine_full_body',
          'dayId': 'day_fb_1',
          'fromExerciseId': 'ex_leg_press',
          'toExerciseId': 'ex_incline_db_press',
        },
      );
      expect(dupSwap.ok, isFalse);
    });

    test(
        'FitNotes ramp-up pyramid returns top working set (not first warm-up set) in previousWorkoutNumbersFor and AI baseline',
        () async {
      // Synthetic CSV with ascending warm-up ramp sets before top working sets
      // (FitNotes exports have no isWarmup column).
      const csv = '''Date,Exercise,Category,Weight,Weight Unit,Reps,Distance,Distance Unit,Time,Comment
2026-06-15,Leg Press,Legs,80,kgs,8,,,,
2026-06-15,Leg Press,Legs,120,kgs,5,,,,
2026-06-15,Leg Press,Legs,160,kgs,3,,,,
2026-06-15,Leg Press,Legs,200,kgs,12,,,,
2026-06-15,Leg Press,Legs,210,kgs,9,,,,''';

      await store.importFitNotesCsv(csv, replaceExisting: true);
      final prev = store.previousWorkoutNumbersFor('ex_leg_press');
      expect(prev.hasHistory, isTrue);
      expect(prev.weightKg, equals(210.0));
      expect(prev.reps, equals(9));

      // AI baseline on Start Workout must also anchor to top working zone, never 80 kg.
      final dayA = store.activeRoutine.days.first;
      final plan = store.planDayAdjustments(
        dayA,
        now: DateTime.utc(2026, 6, 18),
      );
      final legAdj =
          plan.adjustments.firstWhere((a) => a.exerciseId == 'ex_leg_press');
      expect(legAdj.currentWeightKg, greaterThanOrEqualTo(190.0));
    });
  });
}

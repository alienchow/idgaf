import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/agent/agent_controller.dart';
import 'package:ironiq_gym_app/agent/agent_paste_protocol.dart';
import 'package:ironiq_gym_app/data/exercise_catalog.dart';
import 'package:ironiq_gym_app/engine/plate_loader_engine.dart';
import 'package:ironiq_gym_app/engine/progression_engine.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';

/// Naive greedy baseline used to verify exact DP strictly dominates greedy on
/// non-canonical plate sets.
List<double> _naiveGreedyPlates(double targetPerSide, List<double> plates) {
  final sorted = [...plates]..sort((a, b) => b.compareTo(a));
  var rem = targetPerSide;
  final out = <double>[];
  for (final p in sorted) {
    while (rem + 1e-6 >= p) {
      out.add(p);
      rem -= p;
    }
  }
  return out;
}

void main() {
  final legPress = ExerciseCatalog.byId['ex_leg_press']!;
  final calfPress = ExerciseCatalog.byId['ex_calf_press']!;
  final squat = ExerciseCatalog.byId['ex_barbell_back_squat']!;
  final ezCurl = ExerciseCatalog.byId['ex_ez_bar_curl']!;
  final seatedCalf = ExerciseCatalog.byId['ex_seated_calf_raise']!;
  final tBarRow = ExerciseCatalog.byId['ex_t_bar_row']!;
  final hackSquat = ExerciseCatalog.byId['ex_hack_squat']!;
  final pendulumSquat = ExerciseCatalog.byId['ex_pendulum_squat']!;
  final dbPress = ExerciseCatalog.byId['ex_incline_db_press']!;
  final latPulldown = ExerciseCatalog.byId['ex_lat_pulldown']!;
  final legExt = ExerciseCatalog.byId['ex_leg_extension']!;
  final pullUp = ExerciseCatalog.byId['ex_pull_up']!;
  final kbSwing = ExerciseCatalog.byId['ex_kettlebell_swing']!;

  final smithSquat = Exercise(
    id: 'ex_custom_smith_squat',
    name: 'Smith Machine Squat',
    primaryMuscle: MuscleGroup.legs,
    equipment: EquipmentType.machine,
    isCustom: true,
  );

  group('PlateLoaderEngine classification & defaults', () {
    test('classifies plate-loaded vs non-plate-loaded exercises accurately', () {
      final lpProf = PlateLoaderEngine.profileFor(legPress);
      expect(lpProf.isPlateLoaded, isTrue);
      expect(lpProf.defaultBaseWeightKg, equals(47.0));
      expect(lpProf.baseLabel, equals('Sled'));
      expect(lpProf.isSymmetric, isTrue);
      expect(lpProf.plateStepKg, equals(5.0));

      final cpProf = PlateLoaderEngine.profileFor(calfPress);
      expect(cpProf.isPlateLoaded, isTrue);
      expect(cpProf.defaultBaseWeightKg, equals(47.0));
      expect(cpProf.baseLabel, equals('Sled'));

      final sqProf = PlateLoaderEngine.profileFor(squat);
      expect(sqProf.isPlateLoaded, isTrue);
      expect(sqProf.defaultBaseWeightKg, equals(20.0));
      expect(sqProf.baseLabel, equals('Bar'));
      expect(sqProf.isSymmetric, isTrue);
      expect(sqProf.plateStepKg, equals(2.5));

      final ezProf = PlateLoaderEngine.profileFor(ezCurl);
      expect(ezProf.isPlateLoaded, isTrue);
      expect(ezProf.defaultBaseWeightKg, equals(10.0));
      expect(ezProf.baseLabel, equals('EZ Bar'));
      expect(ezProf.isSymmetric, isTrue);

      final smithProf = PlateLoaderEngine.profileFor(smithSquat);
      expect(smithProf.isPlateLoaded, isTrue);
      expect(smithProf.defaultBaseWeightKg, equals(9.0));
      expect(smithProf.baseLabel, equals('Smith Bar'));
      expect(smithProf.isSymmetric, isTrue);
      expect(smithProf.plateStepKg, equals(2.5));

      final scProf = PlateLoaderEngine.profileFor(seatedCalf);
      expect(scProf.isPlateLoaded, isTrue);
      expect(scProf.defaultBaseWeightKg, equals(15.0));
      expect(scProf.baseLabel, equals('Lever'));
      expect(scProf.isSymmetric, isFalse);
      expect(scProf.plateStepKg, equals(1.25));

      final tbProf = PlateLoaderEngine.profileFor(tBarRow);
      expect(tbProf.isPlateLoaded, isTrue);
      expect(tbProf.defaultBaseWeightKg, equals(15.0));
      expect(tbProf.baseLabel, equals('Bar'));
      expect(tbProf.isSymmetric, isFalse);

      expect(PlateLoaderEngine.effectiveBaseWeightKg(hackSquat), equals(25.0));
      expect(
        PlateLoaderEngine.effectiveBaseWeightKg(pendulumSquat),
        equals(25.0),
      );

      for (final nonPlate in [dbPress, latPulldown, legExt, pullUp, kbSwing]) {
        expect(
          PlateLoaderEngine.isPlateLoaded(nonPlate),
          isFalse,
          reason: '${nonPlate.id} must NOT be plate-loaded',
        );
        expect(PlateLoaderEngine.effectiveBaseWeightKg(nonPlate), equals(0.0));
        expect(
          PlateLoaderEngine.optimizeForExercise(nonPlate, 50.0),
          isNull,
        );
      }
    });
  });

  group('PlateLoaderEngine exact DP vs greedy optimality', () {
    test('beats naive greedy on standard lb plates (60 lb and 105 lb per side)',
        () {
      const lbPlates = PlateLoaderEngine.standardPlatesLb;

      // 60 lb per side: Greedy = [45, 10, 5] (3 plates); DP = [35, 25] (2 plates)
      final greedy60 = _naiveGreedyPlates(60.0, lbPlates);
      final dp60 = PlateLoaderEngine.exactMinimumPlates(60.0, plates: lbPlates);
      expect(greedy60.length, equals(3));
      expect(dp60, equals([35.0, 25.0]));
      expect(dp60!.length, lessThan(greedy60.length));

      // 105 lb per side: Greedy = [45, 45, 10, 5] (4 plates); DP = [45, 35, 25] (3 plates)
      final greedy105 = _naiveGreedyPlates(105.0, lbPlates);
      final dp105 =
          PlateLoaderEngine.exactMinimumPlates(105.0, plates: lbPlates);
      expect(greedy105.length, equals(4));
      expect(dp105, equals([45.0, 35.0, 25.0]));
      expect(dp105!.length, lessThan(greedy105.length));

      // Full barbell optimizeLoad in lb: 45 lb bar + 2×60 lb = 165 lb
      final plan165 = PlateLoaderEngine.optimizeLoad(
        targetTotalKg: 165.0,
        baseWeightKg: 45.0,
        isSymmetric: true,
        baseLabel: 'Bar',
        plates: lbPlates,
        unitLabel: 'lb',
      );
      expect(plan165.totalWeightKg, equals(165.0));
      expect(plan165.platesPerSide, equals([35.0, 25.0]));
      expect(plan165.totalPlateCount, equals(4));
    });

    test('beats naive greedy on custom non-canonical kg gym racks', () {
      // Gym missing 10 kg plates: [25, 20, 15, 5, 2.5], target 35 kg/side
      const noTens = [25.0, 20.0, 15.0, 5.0, 2.5];
      final greedy35 = _naiveGreedyPlates(35.0, noTens);
      final dp35 = PlateLoaderEngine.exactMinimumPlates(35.0, plates: noTens);
      expect(greedy35, equals([25.0, 5.0, 5.0])); // 3 plates
      expect(dp35, equals([20.0, 15.0])); // 2 plates

      // [20, 15, 5], target 30 kg/side: greedy [20, 5, 5] vs DP [15, 15]
      const customSet = [20.0, 15.0, 5.0];
      final greedy30 = _naiveGreedyPlates(30.0, customSet);
      final dp30 =
          PlateLoaderEngine.exactMinimumPlates(30.0, plates: customSet);
      expect(greedy30.length, equals(3));
      expect(dp30, equals([15.0, 15.0]));
    });
    test('exhaustive BFS exact oracle confirms DP global optimality over 0..100 on kg, lb, and non-canonical racks',
        () {
      // Independent BFS shortest-path oracle for minimum coin count (units = 0.25).
      Map<int, int> bfsOracle(List<double> plates, int maxUnits) {
        final pInts = plates.map((p) => (p * 4).round()).toList();
        final dist = <int, int>{0: 0};
        final queue = <int>[0];
        var head = 0;
        while (head < queue.length) {
          final cur = queue[head++];
          final nextD = dist[cur]! + 1;
          for (final p in pInts) {
            final nxt = cur + p;
            if (nxt <= maxUnits && !dist.containsKey(nxt)) {
              dist[nxt] = nextD;
              queue.add(nxt);
            }
          }
        }
        return dist;
      }

      for (final plateSet in [
        PlateLoaderEngine.standardPlatesKg,
        PlateLoaderEngine.standardPlatesLb,
        const [25.0, 20.0, 15.0, 5.0, 2.5],
      ]) {
        const maxPerSide = 100.0;
        final oracle = bfsOracle(plateSet, (maxPerSide * 4).round());
        for (final entry in oracle.entries) {
          final target = entry.key / 4.0;
          final dp = PlateLoaderEngine.exactMinimumPlates(
            target,
            plates: plateSet,
          );
          expect(dp, isNotNull, reason: 'target=$target should be achievable');
          expect(
            dp!.length,
            equals(entry.value),
            reason: 'DP must match BFS global minimum for target=$target on $plateSet',
          );
          final greedy = _naiveGreedyPlates(target, plateSet);
          final greedySum = greedy.fold<double>(0.0, (a, b) => a + b);
          if ((greedySum - target).abs() < 1e-4) {
            expect(dp.length, lessThanOrEqualTo(greedy.length));
          }
        }
      }
    });

    test('adjacent-unit midpoint bracketing & 0.001 plate rounding guard work accurately',
        () {
      // [1.0, 0.75] (scale 4 -> units 4 and 3): midpoint 0.875 -> equidistant
      // between 0.75 (1 plate) and 1.0 (1 plate); tie-breaker picks lower 0.75.
      final mid1 = PlateLoaderEngine.snapWeightKg(
        0.875,
        baseWeightKg: 0.0,
        isSymmetric: false,
        plates: const [1.0, 0.75],
      );
      expect(mid1, equals(0.75));

      // [2.0, 1.5, 1.25] (scale 4 -> 8, 6, 5):
      // 1.5 = 1 plate, 2.75 = [1.5, 1.25] (2 plates), 3.0 = [1.5, 1.5] (2 plates),
      // 3.25 = [2.0, 1.25] (2 plates), 3.5 = [2.0, 1.5] (2 plates),
      // 2.0 = 1 plate vs 2.5 = [1.25, 1.25] (2 plates): midpoint 2.25 MUST pick 2.0 (1 plate vs 2)!
      final mid2 = PlateLoaderEngine.snapWeightKg(
        2.25,
        baseWeightKg: 0.0,
        isSymmetric: false,
        plates: const [2.0, 1.5, 1.25],
      );
      expect(mid2, equals(2.0));

      // 3.75 = [1.25, 1.25, 1.25] (3 plates) vs 4.0 = [2.0, 2.0] (2 plates):
      // exact midpoint 3.875 (scaled 15.5) MUST bracket 15 (3.75) and 16 (4.0)
      // and pick 4.0 (2 plates < 3 plates)!
      final mid3 = PlateLoaderEngine.snapWeightKg(
        3.875,
        baseWeightKg: 0.0,
        isSymmetric: false,
        plates: const [2.0, 1.5, 1.25],
      );
      expect(mid3, equals(4.0));

      // Tiny plate 0.001 rounds to 0.0 and is filtered out cleanly without desyncing DP.
      final tinyGuard = PlateLoaderEngine.optimizeLoad(
        targetTotalKg: 10.0,
        baseWeightKg: 0.0,
        isSymmetric: false,
        plates: const [5.0, 2.5, 0.001],
      );
      expect(tinyGuard.totalWeightKg, equals(10.0));
      expect(tinyGuard.platesPerSide, equals([5.0, 5.0]));
    });
  });

  group('45° Leg Press (47 kg sled), Smith (9 kg), Barbell (20 kg), Calf (15 kg)',
      () {
    test('47 kg leg press targeting 200 kg never returns impossible 200.0 kg',
        () {
      final plan = PlateLoaderEngine.optimizeForExercise(legPress, 200.0)!;
      expect(plan.baseWeightKg, equals(47.0));
      // Achievable loads around 200 kg with 5 kg step: 197 kg (3×25/side) and
      // 202 kg (3×25+2.5/side). Closest is 202 kg (+2 kg), ergonomic alt is 197 kg!
      expect(plan.totalWeightKg, equals(202.0));
      expect(plan.platesPerSide, equals([25.0, 25.0, 25.0, 2.5]));
      expect(plan.totalPlateCount, equals(8));
      expect(plan.ergonomicAlternative, isNotNull);
      expect(plan.ergonomicAlternative!.totalWeightKg, equals(197.0));
      expect(
        plan.ergonomicAlternative!.platesPerSide,
        equals([25.0, 25.0, 25.0]),
      );
      expect(plan.ergonomicAlternative!.totalPlateCount, equals(6));
      expect(plan.ergonomicAlternative!.shortPlatesLabel, equals('3×25 / side'));

      // preferErgonomic picks 197 kg directly (saving 2 plates within 1.5%)
      final ergPlan = PlateLoaderEngine.optimizeForExercise(
        legPress,
        200.0,
        preferErgonomic: true,
      )!;
      expect(ergPlan.totalWeightKg, equals(197.0));
      expect(ergPlan.platesPerSide, equals([25.0, 25.0, 25.0]));
      expect(ergPlan.totalPlateCount, equals(6));

      // Exact midpoint 199.5 kg: equidistant between 197 kg (6 plates) & 202 kg (8 plates)
      // Tie-breaker MUST pick 197 kg!
      final tiePlan = PlateLoaderEngine.optimizeForExercise(legPress, 199.5)!;
      expect(tiePlan.totalWeightKg, equals(197.0));
      expect(tiePlan.totalPlateCount, equals(6));
    });

    test('Smith machine (9 kg bar), Barbell (20 kg), Seated Calf (15 kg single-peg)',
        () {
      // Smith machine targeting 60 kg -> 9 + 2×25 = 59 kg (1 plate/side!)
      final smithPlan =
          PlateLoaderEngine.optimizeForExercise(smithSquat, 60.0)!;
      expect(smithPlan.baseWeightKg, equals(9.0));
      expect(smithPlan.totalWeightKg, equals(59.0));
      expect(smithPlan.platesPerSide, equals([25.0]));
      expect(smithPlan.totalPlateCount, equals(2));

      // Barbell squat targeting 100 kg -> 20 + 2×(25+15) = 100 kg (2 plates/side)
      final squatPlan = PlateLoaderEngine.optimizeForExercise(squat, 100.0)!;
      expect(squatPlan.totalWeightKg, equals(100.0));
      expect(squatPlan.platesPerSide, equals([25.0, 15.0]));
      expect(squatPlan.totalPlateCount, equals(4));

      // Barbell squat targeting 15 kg -> floors at empty 20 kg bar
      final emptyBar = PlateLoaderEngine.optimizeForExercise(squat, 15.0)!;
      expect(emptyBar.totalWeightKg, equals(20.0));
      expect(emptyBar.isEmptyBaseOnly, isTrue);
      expect(emptyBar.platesPerSide, isEmpty);
      expect(emptyBar.shortPlatesLabel, equals('Empty Bar'));

      // Seated Calf Raise (15 kg lever, single-peg) targeting 45 kg -> 15 + [25, 5]
      final calfPlan =
          PlateLoaderEngine.optimizeForExercise(seatedCalf, 45.0)!;
      expect(calfPlan.baseWeightKg, equals(15.0));
      expect(calfPlan.isSymmetric, isFalse);
      expect(calfPlan.totalWeightKg, equals(45.0));
      expect(calfPlan.platesPerSide, equals([25.0, 5.0]));
      expect(calfPlan.totalPlateCount, equals(2));
      expect(calfPlan.shortPlatesLabel, equals('25 + 5'));
    });

    test('stepUpWeightKg and stepDownWeightKg are strictly monotonic & handle 0.0 kg base cleanly',
        () {
      const engine = ProgressionEngine();
      // 0 kg plates-only preset: stepping up from 0.0 kg MUST advance (never stuck at 0.0)!
      expect(engine.stepUpWeightKg(0.0, legPress, baseWeightKg: 0.0), equals(5.0));
      expect(engine.stepUpWeightKg(0.0, squat, baseWeightKg: 0.0), equals(2.5));
      // 47 kg sled starting at 0.0 kg steps up to 47.0 kg, then 52.0 kg!
      expect(engine.stepUpWeightKg(0.0, legPress, baseWeightKg: 47.0), equals(47.0));
      expect(engine.stepUpWeightKg(47.0, legPress, baseWeightKg: 47.0), equals(52.0));

      // 47 kg sled: 47 -> 52 -> 57 -> 62 -> ... -> 77
      var w = 47.0;
      final upSeq = <double>[w];
      for (var i = 0; i < 6; i++) {
        final next = PlateLoaderEngine.stepUpWeightKg(
          w,
          baseWeightKg: 47.0,
          isSymmetric: true,
          plates: PlateLoaderEngine.heavySledPlatesKg,
        );
        expect(next, greaterThan(w));
        upSeq.add(next);
        w = next;
      }
      expect(upSeq, equals([47.0, 52.0, 57.0, 62.0, 67.0, 72.0, 77.0]));

      // Step back down to floor 47.0
      for (var i = upSeq.length - 1; i > 0; i--) {
        final prev = PlateLoaderEngine.stepDownWeightKg(
          upSeq[i],
          baseWeightKg: 47.0,
          isSymmetric: true,
          plates: PlateLoaderEngine.heavySledPlatesKg,
        );
        expect(prev, equals(upSeq[i - 1]));
      }
      // Stepping down at base stays at base
      expect(
        PlateLoaderEngine.stepDownWeightKg(
          47.0,
          baseWeightKg: 47.0,
          isSymmetric: true,
          plates: PlateLoaderEngine.heavySledPlatesKg,
        ),
        equals(47.0),
      );

      // Smith machine 9 kg bar: 9 -> 11.5 -> 14.0 -> 16.5
      expect(
        PlateLoaderEngine.stepUpWeightKg(
          9.0,
          baseWeightKg: 9.0,
          isSymmetric: true,
        ),
        equals(11.5),
      );
      expect(
        PlateLoaderEngine.stepUpWeightKg(
          11.5,
          baseWeightKg: 9.0,
          isSymmetric: true,
        ),
        equals(14.0),
      );
      expect(
        PlateLoaderEngine.stepDownWeightKg(
          11.5,
          baseWeightKg: 9.0,
          isSymmetric: true,
        ),
        equals(9.0),
      );
    });
  });

  group('ProgressionEngine integration with baseWeightKg', () {
    const engine = ProgressionEngine();
    final now = DateTime(2027, 1, 1, 10, 0);

    bool isAchievableOn(double total, double base, double step) {
      if (total < base - 1e-6) return false;
      final rem = (total - base) / step;
      return (rem - rem.round()).abs() < 1e-4;
    }

    test('predict, warmups, and fatigue back-offs snap to 47 kg / 53 kg leg press sled',
        () {
      // Historical sessions at 197 kg x 10 RPE 7.0 (clean headroom)
      final sessions = [
        WorkoutSession(
          id: 's1',
          routineId: 'r1',
          trainingDayId: 'd1',
          dayName: 'Legs',
          startedAt: now.subtract(const Duration(days: 7)),
          completedAt: now.subtract(const Duration(days: 7)),
          exercises: [
            WorkoutExerciseLog(
              id: 'log_1',
              exerciseId: 'ex_leg_press',
              desiredReps: 10,
              sets: List.generate(
                3,
                (i) => SetEntry(
                  id: 'set_$i',
                  setNumber: i + 1,
                  weightKg: 197.0,
                  targetReps: 10,
                  actualReps: 10,
                  rpe: 7.0,
                  completed: true,
                ),
              ),
            ),
          ],
        ),
      ];

      // With 47 kg sled: recommended load must be 47 + 5k (e.g. 197 or 202), NEVER 200.0
      final pred47 = engine.predict(
        exercise: legPress,
        sessions: sessions,
        desiredReps: 10,
        baseWeightKg: 47.0,
        now: now,
      );
      expect(isAchievableOn(pred47.recommendedWeightKg, 47.0, 5.0), isTrue);
      expect(pred47.recommendedWeightKg, isNot(equals(200.0)));

      // Warm-ups on 47 kg sled must all be >= 47 kg and achievable (47 + 5k)
      final warmups47 = engine.planWarmupSets(
        exercise: legPress,
        workingWeightKg: 197.0,
        workingReps: 10,
        baseWeightKg: 47.0,
      );
      expect(warmups47.sets, isNotEmpty);
      for (final w in warmups47.sets) {
        expect(w.weightKg, greaterThanOrEqualTo(47.0));
        expect(w.weightKg, lessThan(197.0));
        expect(isAchievableOn(w.weightKg, 47.0, 5.0), isTrue);
      }

      // Empty sled (47 kg working weight) -> 0 warm-ups (cannot go lighter than sled)
      final emptyWarmup = engine.planWarmupSets(
        exercise: legPress,
        workingWeightKg: 47.0,
        workingReps: 10,
        baseWeightKg: 47.0,
      );
      expect(emptyWarmup.sets, isEmpty);

      // Fatigue back-off sequence on 53 kg venue sled: every set is 53 + 5k
      final seq53 = engine.predictWorkingSetSequence(
        exercise: legPress,
        sessions: sessions,
        setCount: 5,
        set1WeightKg: 203.0,
        targetReps: 10,
        restSeconds: 45,
        baseWeightKg: 53.0,
        now: now,
      );
      for (final target in seq53) {
        expect(target.weightKg, greaterThanOrEqualTo(53.0));
        expect(
          isAchievableOn(target.weightKg, 53.0, 5.0),
          isTrue,
          reason: 'Set ${target.setNumber} weight ${target.weightKg} not 53+5k',
        );
      }
    });
  });

  group('GymStore persistence & AgentController integration + 1-tap revert', () {
    test('GymStore persists custom base weights, updates active sets/warmups/day-plan live, preserves completed sets, and resets',
        () async {
      final now = DateTime(2027, 1, 1, 10, 0);
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: false);
      await store.init(now: now);
      await store.switchRoutine('routine_full_body');

      // Default 45-Degree Leg Press base weight is 47.0 kg
      expect(store.effectiveBaseWeightKg(legPress), equals(47.0));
      expect(store.hasCustomBaseWeight('ex_leg_press'), isFalse);

      final dayWithLegPress = store.activeRoutine.days
          .firstWhere((d) => d.exercises.any((e) => e.exerciseId == 'ex_leg_press'));

      // Seed 2 clean sessions at 142.0 kg (47 + 95) so activeDayAdjustmentPlan is readyToProgress.
      for (final daysAgo in [10, 3]) {
        await store.startWorkout(
          dayWithLegPress,
          now: now.subtract(Duration(days: daysAgo)),
        );
        final lpLog = store.activeSession!.exercises
            .firstWhere((e) => e.exerciseId == 'ex_leg_press');
        for (final s in lpLog.sets.where((s) => !s.isWarmup)) {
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
          completedAt: now.subtract(Duration(days: daysAgo)),
        );
      }

      // Start fresh workout today (47 kg sled): working sets at 142 kg, plan recommends 147 kg.
      await store.startWorkout(dayWithLegPress, now: now);
      final initialLp = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press');
      final initialWorking = initialLp.sets.where((s) => !s.isWarmup).toList();
      expect(initialWorking.first.weightKg, equals(142.0));

      // Complete Set 1 at 142.0 kg so we verify completed sets are NEVER overwritten.
      await store.updateActiveSet(
        exerciseId: 'ex_leg_press',
        setId: initialWorking.first.id,
        actualReps: 10,
        completed: true,
      );

      // Change sled base weight to another venue's 53.0 kg!
      await store.setExerciseBaseWeight('ex_leg_press', 53.0);
      expect(store.effectiveBaseWeightKg(legPress), equals(53.0));
      expect(store.hasCustomBaseWeight('ex_leg_press'), isTrue);

      final updatedLp = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press');
      final updatedWorking = updatedLp.sets.where((s) => !s.isWarmup).toList();
      final updatedWarmups = updatedLp.sets.where((s) => s.isWarmup).toList();

      // Completed set 1 stayed untouched at 142.0 kg.
      expect(updatedWorking.first.completed, isTrue);
      expect(updatedWorking.first.weightKg, equals(142.0));

      // Uncompleted working sets snapped to 53 + 5k (143.0 kg!).
      for (final s in updatedWorking.skip(1)) {
        expect(s.weightKg, equals(143.0));
      }

      // Uncompleted warm-ups are strictly increasing, >= 53 kg, and strictly < working weight.
      var prevW = 0.0;
      for (final w in updatedWarmups.where((s) => !s.completed)) {
        expect(w.weightKg, greaterThanOrEqualTo(53.0));
        expect(w.weightKg, lessThan(updatedWorking.first.weightKg));
        expect(w.weightKg, greaterThan(prevW));
        final rem = (w.weightKg - 53.0) / 5.0;
        expect((rem - rem.round()).abs(), lessThan(1e-4));
        prevW = w.weightKg;
      }

      // Pending Coach AI day-readiness plan refreshed to 53+5k (143 -> 148 kg)!
      final refreshedAdj = store.activeDayAdjustmentPlan!.adjustments
          .firstWhere((a) => a.exerciseId == 'ex_leg_press');
      expect(refreshedAdj.currentWeightKg, equals(143.0));
      expect(refreshedAdj.recommendedWeightKg, equals(148.0));

      // Active sequential set targets must ALSO be anchored to 53+5k (not stale 142 kg)!
      final seqTargets = store.activeSessionSetTargets['ex_leg_press'];
      expect(seqTargets, isNotNull);
      expect(seqTargets, isNotEmpty);
      for (final t in seqTargets!) {
        final rem = (t.weightKg - 53.0) / 5.0;
        expect((rem - rem.round()).abs(), lessThan(1e-4));
      }

      // Raising sled base weight above working weight (160 kg) drops invalid uncompleted warmups.
      await store.setExerciseBaseWeight('ex_leg_press', 160.0);
      final highBaseLp = store.activeSession!.exercises
          .firstWhere((e) => e.exerciseId == 'ex_leg_press');
      expect(
        highBaseLp.sets.where((s) => s.isWarmup && !s.completed),
        isEmpty,
      );

      // Set back to 53.0 kg and verify PlateLoadPlan + storage persistence round-trip.
      await store.setExerciseBaseWeight('ex_leg_press', 53.0);
      final plan = store.plateLoadPlanFor(legPress, 203.0)!;
      expect(plan.baseWeightKg, equals(53.0));
      expect(plan.totalWeightKg, equals(203.0));
      expect(plan.platesPerSide, equals([25.0, 25.0, 25.0]));

      final reloaded = GymStore(storage: storage, seedInitialData: false);
      await reloaded.init();
      expect(reloaded.effectiveBaseWeightKg(legPress), equals(53.0));
      expect(reloaded.exerciseBaseWeightsKg['ex_leg_press'], equals(53.0));

      // Reset to default
      await reloaded.setExerciseBaseWeight('ex_leg_press', null);
      expect(reloaded.effectiveBaseWeightKg(legPress), equals(47.0));
      expect(reloaded.hasCustomBaseWeight('ex_leg_press'), isFalse);
    });

    test('AgentController validates non-plate-loaded lifts, bounds, size cap, tampered reverts, and PasteProtocol batch revert',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: false);
      await store.init();
      final agent = AgentController(store);

      // 1. Reject out-of-range, negative, unknown IDs, AND non-plate-loaded exercises
      expect(
        (await agent.executeCommand('set_exercise_base_weight', {
          'exerciseId': 'ex_leg_press',
          'baseWeightKg': 250.0,
        }))
            .ok,
        isFalse,
      );
      expect(
        (await agent.executeCommand('set_exercise_base_weight', {
          'exerciseId': 'ex_leg_press',
          'baseWeightKg': -5.0,
        }))
            .ok,
        isFalse,
      );
      expect(
        (await agent.executeCommand('set_exercise_base_weight', {
          'exerciseId': 'ex_does_not_exist',
          'baseWeightKg': 45.0,
        }))
            .ok,
        isFalse,
      );
      expect(
        (await agent.executeCommand('set_exercise_base_weight', {
          'exerciseId': 'ex_pull_up',
          'baseWeightKg': 50.0,
        }))
            .ok,
        isFalse,
      );
      expect(
        (await agent.executeCommand('update_settings', {
          'exerciseBaseWeightsKg': {'ex_incline_db_press': 20.0},
        }))
            .ok,
        isFalse,
      );

      // Oversized map (> 500 entries) rejected explicitly
      final oversized = <String, dynamic>{
        for (var i = 0; i <= AppStateSnapshot.maxImportedExerciseBaseWeights; i++)
          'ex_fake_$i': 20.0,
      };
      expect(
        (await agent.executeCommand('update_settings', {
          'exerciseBaseWeightsKg': oversized,
        }))
            .ok,
        isFalse,
      );

      // 2. Valid set_exercise_base_weight succeeds and exposes in get_full_snapshot
      final setRes = await agent.executeCommand('set_exercise_base_weight', {
        'exerciseId': 'ex_leg_press',
        'baseWeightKg': 55.0,
      });
      expect(setRes.ok, isTrue);
      expect(setRes.auditId, isNotNull);
      expect(store.effectiveBaseWeightKg(legPress), equals(55.0));

      final snap = await agent.executeCommand('get_full_snapshot', {});
      expect(snap.ok, isTrue);
      final snapSettings = snap.data!['settings'] as Map<String, dynamic>;
      final snapBaseWeights =
          snapSettings['exerciseBaseWeightsKg'] as Map<String, dynamic>;
      expect(snapBaseWeights['ex_leg_press'], equals(55.0));

      // 3. 1-tap revert restores default (47.0 kg)
      final revert1 = await agent.executeCommand('revert_audit_entry', {
        'auditId': setRes.auditId,
      });
      expect(revert1.ok, isTrue);
      expect(store.effectiveBaseWeightKg(legPress), equals(47.0));
      expect(store.hasCustomBaseWeight('ex_leg_press'), isFalse);

      // 4. Tampered audit entry with out-of-range previousBaseWeightKg is rejected
      await store.appendAuditEntry(
        AgentAuditEntry(
          id: 'audit_tampered_bw',
          timestamp: DateTime.now(),
          actor: 'test',
          action: 'set_exercise_base_weight',
          summary: 'Tampered',
          payload: const {'exerciseId': 'ex_leg_press', 'baseWeightKg': 50.0},
          previousState: const {
            'exerciseId': 'ex_leg_press',
            'previousBaseWeightKg': 999.0,
          },
          status: AgentAuditStatus.applied,
        ),
      );
      final tamperedRevert = await agent.executeCommand('revert_audit_entry', {
        'auditId': 'audit_tampered_bw',
      });
      expect(tamperedRevert.ok, isFalse);

      // 5. End-to-end AgentPasteProtocol -> Inbox queue -> approve -> batch revert
      const pastedPayload = '''
```json
[
  {
    "command": "set_exercise_base_weight",
    "args": { "exerciseId": "ex_leg_press", "baseWeightKg": 52.0 }
  },
  {
    "command": "update_settings",
    "args": { "exerciseBaseWeightsKg": { "ex_seated_calf_raise": 18.0 } }
  }
]
```
''';
      final queued = await AgentPasteProtocol.executePastedInput(
        agent,
        pastedPayload,
      );
      expect(queued.ok, isTrue, reason: queued.error);
      expect(queued.hasQueuedMutations, isTrue);
      expect(queued.queuedProposalAuditId, isNotNull);
      // Not yet applied before user approval
      expect(store.effectiveBaseWeightKg(legPress), equals(47.0));

      final approved = await agent.executeCommand('approve_proposal', {
        'auditId': queued.queuedProposalAuditId,
      });
      expect(approved.ok, isTrue);
      expect(store.effectiveBaseWeightKg(legPress), equals(52.0));
      expect(store.effectiveBaseWeightKg(seatedCalf), equals(18.0));

      // Verify lb mode plate plan on GymStore (including >200 lb base weight without clipping)
      final lbPlan = store.plateLoadPlanFor(
        squat,
        100.0,
        unit: WeightUnit.lb,
      )!;
      expect(lbPlan.unitLabel, equals('lb'));
      expect(lbPlan.platesPerSide, isNotEmpty);
      expect(
        (lbPlan.totalWeightKg - (lbPlan.baseWeightKg + lbPlan.loadedPlatesTotalKg))
            .abs(),
        lessThan(0.02),
      );

      await store.setExerciseBaseWeight('ex_leg_press', 100.0);
      final heavyLbPlan = store.plateLoadPlanFor(
        legPress,
        200.0,
        unit: WeightUnit.lb,
      )!;
      expect(heavyLbPlan.unitLabel, equals('lb'));
      expect(heavyLbPlan.baseWeightKg, closeTo(220.46, 0.05));
      expect(heavyLbPlan.totalWeightKg, greaterThan(220.46));
      await store.setExerciseBaseWeight('ex_leg_press', 52.0);

      final batchReverted = await agent.executeCommand('revert_audit_entry', {
        'auditId': queued.queuedProposalAuditId,
      });
      expect(batchReverted.ok, isTrue);
      expect(store.effectiveBaseWeightKg(legPress), equals(47.0));
      expect(store.effectiveBaseWeightKg(seatedCalf), equals(15.0));
    });
  });

  group('Property & Fuzz Tests (500 random baseWeight × targetWeight pairs)', () {
    test('500 random pairs satisfy exact plate-sum, floor, bounds, and monotonicity invariants',
        () {
      final rng = math.Random(42);
      for (var i = 0; i < 500; i++) {
        final base = double.parse((rng.nextDouble() * 200.0).toStringAsFixed(2));
        final target =
            double.parse(((rng.nextDouble() * 650.0) - 50.0).toStringAsFixed(2));
        final isSymmetric = rng.nextBool();
        final plates = rng.nextBool()
            ? PlateLoaderEngine.standardPlatesKg
            : PlateLoaderEngine.heavySledPlatesKg;

        final plan = PlateLoaderEngine.optimizeLoad(
          targetTotalKg: target,
          baseWeightKg: base,
          isSymmetric: isSymmetric,
          plates: plates,
        );

        // Invariant 1: totalWeightKg == baseWeightKg + loadedPlatesTotalKg
        expect(
          (plan.totalWeightKg - (plan.baseWeightKg + plan.loadedPlatesTotalKg))
              .abs(),
          lessThan(0.02),
          reason: 'Pair #$i base=$base target=$target sym=$isSymmetric',
        );

        // Invariant 2: totalWeightKg >= baseWeightKg and <= maxLoadableWeightKg
        expect(plan.totalWeightKg, greaterThanOrEqualTo(plan.baseWeightKg));
        expect(
          plan.totalWeightKg,
          lessThanOrEqualTo(PlateLoaderEngine.maxLoadableWeightKg + 0.01),
        );

        // Invariant 3: every plate is valid and sorted descending
        for (var j = 0; j < plan.platesPerSide.length; j++) {
          expect(plates, contains(plan.platesPerSide[j]));
          if (j > 0) {
            expect(
              plan.platesPerSide[j],
              lessThanOrEqualTo(plan.platesPerSide[j - 1]),
            );
          }
        }

        // Invariant 4: ergonomicAlternative (when present) strictly reduces plates
        if (plan.ergonomicAlternative != null) {
          final erg = plan.ergonomicAlternative!;
          expect(erg.plateCountPerSide, lessThan(plan.plateCountPerSide));
          expect(erg.totalPlateCount, lessThan(plan.totalPlateCount));
          expect(
            (erg.totalWeightKg - (erg.baseWeightKg + erg.loadedPlatesTotalKg))
                .abs(),
            lessThan(0.02),
          );
        }

        // Invariant 5: snapWeightKg is monotonically non-decreasing
        final target2 = target + rng.nextDouble() * 50.0;
        final s1 = PlateLoaderEngine.snapWeightKg(
          target,
          baseWeightKg: base,
          isSymmetric: isSymmetric,
          plates: plates,
        );
        final s2 = PlateLoaderEngine.snapWeightKg(
          target2,
          baseWeightKg: base,
          isSymmetric: isSymmetric,
          plates: plates,
        );
        expect(s2, greaterThanOrEqualTo(s1));
      }
    });

    test('handles NaN, Infinity, negative, 0 kg base, and 200 kg base safely',
        () {
      for (final badTarget in [
        double.nan,
        double.infinity,
        double.negativeInfinity,
        -100.0,
        0.0,
      ]) {
        final plan = PlateLoaderEngine.optimizeLoad(
          targetTotalKg: badTarget,
          baseWeightKg: 47.0,
          isSymmetric: true,
        );
        expect(plan.totalWeightKg.isFinite, isTrue);
        expect(plan.totalWeightKg, greaterThanOrEqualTo(47.0));
        expect(plan.totalWeightKg, lessThanOrEqualTo(500.0));
      }

      // 0 kg base weight
      final zeroBase = PlateLoaderEngine.optimizeLoad(
        targetTotalKg: 50.0,
        baseWeightKg: 0.0,
        isSymmetric: true,
      );
      expect(zeroBase.totalWeightKg, equals(50.0));
      expect(zeroBase.platesPerSide, equals([25.0]));

      // NaN / negative / >200 kg base weight sanitized to [0..200]
      expect(PlateLoaderEngine.sanitizeBaseWeightKg(double.nan), equals(0.0));
      expect(PlateLoaderEngine.sanitizeBaseWeightKg(-10.0), equals(0.0));
      expect(PlateLoaderEngine.sanitizeBaseWeightKg(999.0), equals(200.0));
    });
  });
}

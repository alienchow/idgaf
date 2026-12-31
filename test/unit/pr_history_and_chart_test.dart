import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/engine/pr_history_calculator.dart';
import 'package:ironiq_gym_app/models/models.dart';

void main() {
  final bench = Exercise(
    id: 'ex_barbell_bench_press',
    name: 'Barbell Bench Press',
    primaryMuscle: MuscleGroup.chest,
    equipment: EquipmentType.barbell,
  );

  final pullup = Exercise(
    id: 'ex_pull_up',
    name: 'Pull-Up',
    primaryMuscle: MuscleGroup.back,
    equipment: EquipmentType.bodyweight,
    isBodyweight: true,
  );

  WorkoutSession makeSession({
    required String id,
    required DateTime startedAt,
    required String exerciseId,
    required List<SetEntry> sets,
  }) {
    return WorkoutSession(
      id: id,
      routineId: 'r_test',
      trainingDayId: 'd_test',
      dayName: 'Test Day',
      startedAt: startedAt,
      completedAt: startedAt.add(const Duration(minutes: 45)),
      exercises: [
        WorkoutExerciseLog(
          id: 'log_$id',
          exerciseId: exerciseId,
          sets: sets,
          desiredReps: 8,
        ),
      ],
    );
  }

  group('computeTruePersonalRecords', () {
    test(
        'excludes non-PR sessions, deloads, warm-up sets, and incomplete sets while preserving true chronological PRs',
        () {
      // Deliberately pass sessions out of order to verify chronological sorting.
      final sessions = [
        // Session 4 (deload / lower weight & lower e1RM) -> MUST BE EXCLUDED
        makeSession(
          id: 's4_deload',
          startedAt: DateTime(2026, 12, 15),
          exerciseId: bench.id,
          sets: const [
            SetEntry(
              id: 's4_1',
              setNumber: 1,
              weightKg: 70.0,
              targetReps: 8,
              actualReps: 8,
              completed: true,
            ),
            // Heavy warm-up & incomplete set must be ignored
            SetEntry(
              id: 's4_2',
              setNumber: 2,
              weightKg: 120.0,
              targetReps: 5,
              actualReps: 5,
              completed: true,
              isWarmup: true,
            ),
            SetEntry(
              id: 's4_3',
              setNumber: 3,
              weightKg: 130.0,
              targetReps: 5,
              actualReps: 5,
              completed: false,
            ),
          ],
        ),
        // Session 2 (exact repeat of Session 1: equal weight & equal e1RM) -> MUST BE EXCLUDED
        makeSession(
          id: 's2_repeat',
          startedAt: DateTime(2026, 12, 5),
          exerciseId: bench.id,
          sets: const [
            SetEntry(
              id: 's2_1',
              setNumber: 1,
              weightKg: 80.0,
              targetReps: 8,
              actualReps: 8,
              completed: true,
            ),
          ],
        ),
        // Session 5 (heavier weight 92.5 kg x 3 -> e1RM 101.75 < 106.67, beats weight only!) -> Weight PR
        makeSession(
          id: 's5_weight_pr',
          startedAt: DateTime(2026, 12, 20),
          exerciseId: bench.id,
          sets: const [
            SetEntry(
              id: 's5_1',
              setNumber: 1,
              weightKg: 92.5,
              targetReps: 3,
              actualReps: 3,
              completed: true,
            ),
          ],
        ),
        // Session 1 (baseline first working set: 80 kg x 8, e1RM = 101.33) -> e1RM & Weight PR
        makeSession(
          id: 's1_baseline',
          startedAt: DateTime(2026, 12, 1),
          exerciseId: bench.id,
          sets: const [
            SetEntry(
              id: 's1_1',
              setNumber: 1,
              weightKg: 80.0,
              targetReps: 8,
              actualReps: 8,
              completed: true,
            ),
          ],
        ),
        // Session 3 (same weight 80 kg x 10, e1RM = 106.67 > 101.33) -> e1RM PR
        makeSession(
          id: 's3_e1rm_pr',
          startedAt: DateTime(2026, 12, 10),
          exerciseId: bench.id,
          sets: const [
            SetEntry(
              id: 's3_1',
              setNumber: 1,
              weightKg: 80.0,
              targetReps: 10,
              actualReps: 10,
              completed: true,
            ),
          ],
        ),
        // Session 6 (lower weight 90 kg x 5, e1RM = 105.0 < 106.67 and 90 < 92.5) -> MUST BE EXCLUDED
        makeSession(
          id: 's6_non_pr',
          startedAt: DateTime(2026, 12, 22),
          exerciseId: bench.id,
          sets: const [
            SetEntry(
              id: 's6_1',
              setNumber: 1,
              weightKg: 90.0,
              targetReps: 5,
              actualReps: 5,
              completed: true,
            ),
          ],
        ),
      ];

      final prs = computeTruePersonalRecords(sessions, bench);

      // Returned newest-first: s5_weight_pr, s3_e1rm_pr, s1_baseline
      expect(
        prs.map((e) => e.sessionId).toList(),
        equals(['s5_weight_pr', 's3_e1rm_pr', 's1_baseline']),
      );

      expect(prs[0].type, PersonalRecordType.weight);
      expect(prs[0].weightKg, 92.5);
      expect(prs[0].reps, 3);

      expect(prs[1].type, PersonalRecordType.e1rm);
      expect(prs[1].weightKg, 80.0);
      expect(prs[1].reps, 10);
      expect(prs[1].estimated1RmKg, closeTo(80.0 * (1 + 10 / 30.0), 1e-4));

      expect(prs[2].type, PersonalRecordType.e1rmAndWeight);
      expect(prs[2].weightKg, 80.0);
      expect(prs[2].reps, 8);
    });

    test('deduplicates multiple PR sets within a single session', () {
      final sessions = [
        makeSession(
          id: 's1_ramp',
          startedAt: DateTime(2026, 12, 1),
          exerciseId: bench.id,
          sets: const [
            SetEntry(
              id: 'a',
              setNumber: 1,
              weightKg: 70.0,
              targetReps: 8,
              actualReps: 8,
              completed: true,
            ),
            SetEntry(
              id: 'b',
              setNumber: 2,
              weightKg: 80.0,
              targetReps: 8,
              actualReps: 8,
              completed: true,
            ),
            SetEntry(
              id: 'c',
              setNumber: 3,
              weightKg: 85.0,
              targetReps: 8,
              actualReps: 8,
              completed: true,
            ),
          ],
        ),
      ];

      final prs = computeTruePersonalRecords(sessions, bench);
      expect(prs.length, 1);
      expect(prs.first.weightKg, 85.0);
      expect(prs.first.reps, 8);
      expect(prs.first.type, PersonalRecordType.e1rmAndWeight);
    });

    test('uses exact weightKg for 1-rep Epley e1RM and guards non-finite/overflow', () {
      expect(computeEpley1Rm(100.0, 1), 100.0);
      expect(computeEpley1Rm(100.0, 10), closeTo(133.3333, 1e-3));
      expect(computeEpley1Rm(0.0, 10), 0.0);
      expect(computeEpley1Rm(100.0, 0), 0.0);
      expect(computeEpley1Rm(-50.0, 8), 0.0);
      expect(computeEpley1Rm(double.nan, 8), 0.0);
      expect(computeEpley1Rm(double.infinity, 8), 0.0);
      expect(computeEpley1Rm(double.negativeInfinity, 8), 0.0);
      expect(computeEpley1Rm(double.maxFinite, 10), 0.0);
    });

    test(
        'picks heaviest Weight PR when ramping to a heavy single in the same session',
        () {
      final sessions = [
        // Prior baseline: 100 kg x 10 (e1RM = 133.33)
        makeSession(
          id: 's1_high_rep',
          startedAt: DateTime(2026, 12, 1),
          exerciseId: bench.id,
          sets: const [
            SetEntry(
              id: 's1',
              setNumber: 1,
              weightKg: 100.0,
              targetReps: 10,
              actualReps: 10,
              completed: true,
            ),
          ],
        ),
        // Same session: 105 kg x 3 (e1RM = 115.5) then 110 kg x 1 (e1RM = 110.0)
        // Both are Weight-only PRs; must emit the heavier 110 kg x 1!
        makeSession(
          id: 's2_heavy_single',
          startedAt: DateTime(2026, 12, 10),
          exerciseId: bench.id,
          sets: const [
            SetEntry(
              id: 's2_a',
              setNumber: 1,
              weightKg: 105.0,
              targetReps: 3,
              actualReps: 3,
              completed: true,
            ),
            SetEntry(
              id: 's2_b',
              setNumber: 2,
              weightKg: 110.0,
              targetReps: 1,
              actualReps: 1,
              completed: true,
            ),
          ],
        ),
      ];

      final prs = computeTruePersonalRecords(sessions, bench);
      expect(prs.length, 2);
      expect(prs.first.sessionId, 's2_heavy_single');
      expect(prs.first.type, PersonalRecordType.weight);
      expect(prs.first.weightKg, 110.0);
      expect(prs.first.reps, 1);
    });

    test('ignores NaN, Infinity, and negative weight sets without poisoning PRs',
        () {
      final sessions = [
        makeSession(
          id: 's_bad',
          startedAt: DateTime(2026, 12, 1),
          exerciseId: bench.id,
          sets: const [
            SetEntry(
              id: 'nan_set',
              setNumber: 1,
              weightKg: double.nan,
              targetReps: 8,
              actualReps: 8,
              completed: true,
            ),
            SetEntry(
              id: 'inf_set',
              setNumber: 2,
              weightKg: double.infinity,
              targetReps: 8,
              actualReps: 8,
              completed: true,
            ),
            SetEntry(
              id: 'neg_set',
              setNumber: 3,
              weightKg: -20.0,
              targetReps: 8,
              actualReps: 8,
              completed: true,
            ),
          ],
        ),
        makeSession(
          id: 's_valid',
          startedAt: DateTime(2026, 12, 2),
          exerciseId: bench.id,
          sets: const [
            SetEntry(
              id: 'ok_set',
              setNumber: 1,
              weightKg: 80.0,
              targetReps: 8,
              actualReps: 8,
              completed: true,
            ),
          ],
        ),
      ];

      final prs = computeTruePersonalRecords(sessions, bench);
      expect(prs.map((e) => e.sessionId).toList(), equals(['s_valid']));
    });

    test('tracks bodyweight Rep PRs and excludes equal/lower rep sessions', () {
      final sessions = [
        makeSession(
          id: 'bw1',
          startedAt: DateTime(2026, 12, 1),
          exerciseId: pullup.id,
          sets: const [
            SetEntry(
              id: 'p1',
              setNumber: 1,
              weightKg: 0.0,
              targetReps: 10,
              actualReps: 10,
              completed: true,
            ),
          ],
        ),
        makeSession(
          id: 'bw2_same',
          startedAt: DateTime(2026, 12, 5),
          exerciseId: pullup.id,
          sets: const [
            SetEntry(
              id: 'p2',
              setNumber: 1,
              weightKg: 0.0,
              targetReps: 10,
              actualReps: 10,
              completed: true,
            ),
          ],
        ),
        makeSession(
          id: 'bw3_lower',
          startedAt: DateTime(2026, 12, 9),
          exerciseId: pullup.id,
          sets: const [
            SetEntry(
              id: 'p3',
              setNumber: 1,
              weightKg: 0.0,
              targetReps: 8,
              actualReps: 8,
              completed: true,
            ),
          ],
        ),
        makeSession(
          id: 'bw4_pr',
          startedAt: DateTime(2026, 12, 14),
          exerciseId: pullup.id,
          sets: const [
            SetEntry(
              id: 'p4',
              setNumber: 1,
              weightKg: 0.0,
              targetReps: 13,
              actualReps: 13,
              completed: true,
            ),
          ],
        ),
      ];

      final prs = computeTruePersonalRecords(sessions, pullup);
      expect(prs.map((e) => e.sessionId).toList(), equals(['bw4_pr', 'bw1']));
      expect(prs[0].type, PersonalRecordType.reps);
      expect(prs[0].reps, 13);
      expect(prs[1].type, PersonalRecordType.reps);
      expect(prs[1].reps, 10);
    });

    test(
        'tracks Rep PRs for EquipmentType.bodyweight exercises even when isBodyweight is false',
        () {
      final backExtension = Exercise(
        id: 'ex_back_extension',
        name: 'Back Extension',
        primaryMuscle: MuscleGroup.back,
        equipment: EquipmentType.bodyweight,
        isBodyweight: false,
      );
      final sessions = [
        makeSession(
          id: 'be1',
          startedAt: DateTime(2026, 12, 1),
          exerciseId: backExtension.id,
          sets: const [
            SetEntry(
              id: 'b1',
              setNumber: 1,
              weightKg: 0.0,
              targetReps: 12,
              actualReps: 12,
              completed: true,
            ),
          ],
        ),
        makeSession(
          id: 'be2_same',
          startedAt: DateTime(2026, 12, 6),
          exerciseId: backExtension.id,
          sets: const [
            SetEntry(
              id: 'b2',
              setNumber: 1,
              weightKg: 0.0,
              targetReps: 12,
              actualReps: 12,
              completed: true,
            ),
          ],
        ),
        makeSession(
          id: 'be3_pr',
          startedAt: DateTime(2026, 12, 12),
          exerciseId: backExtension.id,
          sets: const [
            SetEntry(
              id: 'b3',
              setNumber: 1,
              weightKg: 0.0,
              targetReps: 15,
              actualReps: 15,
              completed: true,
            ),
          ],
        ),
      ];

      final prs = computeTruePersonalRecords(sessions, backExtension);
      expect(prs.map((e) => e.sessionId).toList(), equals(['be3_pr', 'be1']));
      expect(prs[0].type, PersonalRecordType.reps);
      expect(prs[0].reps, 15);
      expect(prs[1].type, PersonalRecordType.reps);
      expect(prs[1].reps, 12);
    });
  });

  group('LiftTimeRange filtering and axis formatting', () {
    final now = DateTime(2026, 12, 26, 12, 0);
    final sessions = [
      makeSession(
        id: 'd10',
        startedAt: now.subtract(const Duration(days: 10)),
        exerciseId: bench.id,
        sets: const [],
      ),
      makeSession(
        id: 'd30_exact',
        startedAt: now.subtract(const Duration(days: 30)),
        exerciseId: bench.id,
        sets: const [],
      ),
      makeSession(
        id: 'd31',
        startedAt: now.subtract(const Duration(days: 31)),
        exerciseId: bench.id,
        sets: const [],
      ),
      makeSession(
        id: 'd89',
        startedAt: now.subtract(const Duration(days: 89)),
        exerciseId: bench.id,
        sets: const [],
      ),
      makeSession(
        id: 'd175',
        startedAt: now.subtract(const Duration(days: 175)),
        exerciseId: bench.id,
        sets: const [],
      ),
      makeSession(
        id: 'd360',
        startedAt: now.subtract(const Duration(days: 360)),
        exerciseId: bench.id,
        sets: const [],
      ),
      makeSession(
        id: 'd500',
        startedAt: now.subtract(const Duration(days: 500)),
        exerciseId: bench.id,
        sets: const [],
      ),
    ];

    test('filters accurately around 1M, 3M, 6M, 1Y, and All boundaries', () {
      expect(
        filterSessionsByTimeRange(sessions, LiftTimeRange.oneMonth, now: now)
            .map((s) => s.id),
        equals(['d10', 'd30_exact']),
      );
      expect(
        filterSessionsByTimeRange(sessions, LiftTimeRange.threeMonths, now: now)
            .map((s) => s.id),
        equals(['d10', 'd30_exact', 'd31', 'd89']),
      );
      expect(
        filterSessionsByTimeRange(sessions, LiftTimeRange.sixMonths, now: now)
            .map((s) => s.id),
        equals(['d10', 'd30_exact', 'd31', 'd89', 'd175']),
      );
      expect(
        filterSessionsByTimeRange(sessions, LiftTimeRange.oneYear, now: now)
            .map((s) => s.id),
        equals(['d10', 'd30_exact', 'd31', 'd89', 'd175', 'd360']),
      );
      expect(
        filterSessionsByTimeRange(sessions, LiftTimeRange.all, now: now).length,
        equals(7),
      );
    });

    test('formats single-year and multi-year axis dates cleanly', () {
      expect(
        formatLiftAxisDate(DateTime(2026, 12, 5), multiYear: false),
        'Dec 5',
      );
      expect(
        formatLiftAxisDate(DateTime(2026, 12, 5), multiYear: true),
        "Dec '26",
      );
      expect(
        formatLiftTooltipDate(DateTime(2026, 12, 5)),
        'Dec 5, 2026',
      );
    });

    test('selectChartAxisIndices caps labels to avoid narrow-screen overlap',
        () {
      expect(selectChartAxisIndices(0), isEmpty);
      expect(selectChartAxisIndices(5, maxLabels: 0), isEmpty);
      expect(selectChartAxisIndices(5, maxLabels: -1), isEmpty);
      expect(selectChartAxisIndices(5, maxLabels: 1), equals({4}));
      expect(selectChartAxisIndices(1), equals({0}));
      expect(selectChartAxisIndices(3), equals({0, 1, 2}));
      // count=5 & count=6 downsample to 3 well-spaced ticks so labels don't collide
      expect(selectChartAxisIndices(5, maxLabels: 4), equals({0, 2, 4}));
      expect(selectChartAxisIndices(6, maxLabels: 4), equals({0, 3, 5}));
      final indices = selectChartAxisIndices(12, maxLabels: 4);
      expect(indices.length, lessThanOrEqualTo(4));
      expect(indices.contains(0), isTrue);
      expect(indices.contains(11), isTrue);
    });

    test(
        'buildLiftProgressionSeries distinguishes 247kgx1 vs 247kgx9 across Load, Reps, Weight, and e1RM while ignoring warm-ups',
        () {
      final sessions = [
        makeSession(
          id: 'lp1',
          startedAt: DateTime(2026, 12, 1),
          exerciseId: 'ex_leg_press',
          sets: const [
            SetEntry(
              id: 'lp1_w',
              setNumber: 1,
              weightKg: 97,
              targetReps: 8,
              actualReps: 8,
              completed: true,
              isWarmup: true,
            ),
            SetEntry(
              id: 'lp1_1',
              setNumber: 2,
              weightKg: 247,
              targetReps: 1,
              actualReps: 1,
              completed: true,
            ),
          ],
        ),
        makeSession(
          id: 'lp2',
          startedAt: DateTime(2026, 12, 8),
          exerciseId: 'ex_leg_press',
          sets: const [
            SetEntry(
              id: 'lp2_w',
              setNumber: 1,
              weightKg: 97,
              targetReps: 8,
              actualReps: 8,
              completed: true,
              isWarmup: true,
            ),
            SetEntry(
              id: 'lp2_1',
              setNumber: 2,
              weightKg: 247,
              targetReps: 9,
              actualReps: 9,
              completed: true,
            ),
            SetEntry(
              id: 'lp2_2',
              setNumber: 3,
              weightKg: 247,
              targetReps: 8,
              actualReps: 8,
              completed: true,
            ),
          ],
        ),
      ];

      final loadPts = buildLiftProgressionSeries(
        sessions,
        'ex_leg_press',
        metric: LiftChartMetric.totalLoad,
      );
      expect(loadPts.length, 2);
      expect(loadPts[0].valueDisplay, 247.0); // 247 * 1 (warm-up excluded)
      expect(loadPts[1].valueDisplay, 4199.0); // 247 * (9 + 8)

      final repsPts = buildLiftProgressionSeries(
        sessions,
        'ex_leg_press',
        metric: LiftChartMetric.totalReps,
      );
      expect(repsPts[0].valueDisplay, 1.0);
      expect(repsPts[1].valueDisplay, 17.0);

      final weightPts = buildLiftProgressionSeries(
        sessions,
        'ex_leg_press',
        metric: LiftChartMetric.topWeight,
      );
      expect(weightPts[0].valueDisplay, 247.0);
      expect(weightPts[0].topSetReps, 1);
      expect(weightPts[1].valueDisplay, 247.0);
      expect(weightPts[1].topSetReps, 9);

      final e1rmPts = buildLiftProgressionSeries(
        sessions,
        'ex_leg_press',
        metric: LiftChartMetric.estimated1Rm,
      );
      expect(e1rmPts[0].valueDisplay, 247.0);
      expect(e1rmPts[1].valueDisplay, closeTo(321.1, 0.2));

      expect(formatCompactLoadLabel(247), '247');
      expect(formatCompactLoadLabel(1000), '1k');
      expect(formatCompactLoadLabel(4199), '4.2k');
      expect(formatCompactLoadLabel(12400), '12k');
    });
  });
}

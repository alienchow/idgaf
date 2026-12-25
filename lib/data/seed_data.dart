import '../models/body_metrics.dart';
import '../models/workout.dart';

/// Generates realistic multi-week seed history for first-time app launch so
/// ML progression curves, body-metric charts, and cross-routine history work
/// immediately out of the box.
class SeedData {
  SeedData._();

  static List<WorkoutSession> initialSessions({DateTime? now}) {
    final base = now ?? DateTime.now();
    return [
      // 18 days ago — Push Day (higher rep hypertrophy day)
      WorkoutSession(
        id: 'seed_session_1',
        routineId: 'routine_ppl_gym',
        trainingDayId: 'day_ppl_push',
        dayName: 'Push Day',
        startedAt: base.subtract(const Duration(days: 18, hours: 1)),
        completedAt: base.subtract(const Duration(days: 18)),
        warmupCardio: const CardioBlock(
          id: 'seed_c1_w',
          phase: CardioPhase.warmup,
          type: CardioType.inclineWalk,
          targetMinutes: 6,
          actualMinutes: 6,
          completed: true,
        ),
        postCardio: const CardioBlock(
          id: 'seed_c1_p',
          phase: CardioPhase.cooldown,
          type: CardioType.inclineWalk,
          targetMinutes: 15,
          actualMinutes: 15,
          completed: true,
        ),
        exercises: const [
          WorkoutExerciseLog(
            id: 'seed_l1_1',
            exerciseId: 'ex_barbell_bench_press',
            desiredReps: 10,
            sets: [
              SetEntry(
                id: 's1_1',
                setNumber: 1,
                weightKg: 70.0,
                targetReps: 10,
                actualReps: 10,
                rpe: 7.5,
                completed: true,
              ),
              SetEntry(
                id: 's1_2',
                setNumber: 2,
                weightKg: 70.0,
                targetReps: 10,
                actualReps: 10,
                rpe: 8.0,
                completed: true,
              ),
              SetEntry(
                id: 's1_3',
                setNumber: 3,
                weightKg: 70.0,
                targetReps: 10,
                actualReps: 10,
                rpe: 8.5,
                completed: true,
              ),
            ],
          ),
          WorkoutExerciseLog(
            id: 'seed_l1_2',
            exerciseId: 'ex_incline_db_press',
            desiredReps: 10,
            sets: [
              SetEntry(
                id: 's1_4',
                setNumber: 1,
                weightKg: 26.0,
                targetReps: 10,
                actualReps: 10,
                rpe: 8.0,
                completed: true,
              ),
              SetEntry(
                id: 's1_5',
                setNumber: 2,
                weightKg: 26.0,
                targetReps: 10,
                actualReps: 10,
                rpe: 8.0,
                completed: true,
              ),
              SetEntry(
                id: 's1_6',
                setNumber: 3,
                weightKg: 26.0,
                targetReps: 10,
                actualReps: 9,
                rpe: 8.5,
                completed: true,
              ),
            ],
          ),
        ],
      ),

      // 14 days ago — Legs Day
      WorkoutSession(
        id: 'seed_session_2',
        routineId: 'routine_ppl_gym',
        trainingDayId: 'day_ppl_legs',
        dayName: 'Legs & Core',
        startedAt: base.subtract(const Duration(days: 14, hours: 1)),
        completedAt: base.subtract(const Duration(days: 14)),
        warmupCardio: const CardioBlock(
          id: 'seed_c2_w',
          phase: CardioPhase.warmup,
          type: CardioType.cycling,
          targetMinutes: 7,
          actualMinutes: 7,
          completed: true,
        ),
        exercises: const [
          WorkoutExerciseLog(
            id: 'seed_l2_1',
            exerciseId: 'ex_barbell_back_squat',
            desiredReps: 6,
            sets: [
              SetEntry(
                id: 's2_1',
                setNumber: 1,
                weightKg: 100.0,
                targetReps: 6,
                actualReps: 6,
                rpe: 7.5,
                completed: true,
              ),
              SetEntry(
                id: 's2_2',
                setNumber: 2,
                weightKg: 100.0,
                targetReps: 6,
                actualReps: 6,
                rpe: 8.0,
                completed: true,
              ),
              SetEntry(
                id: 's2_3',
                setNumber: 3,
                weightKg: 100.0,
                targetReps: 6,
                actualReps: 6,
                rpe: 8.0,
                completed: true,
              ),
            ],
          ),
          WorkoutExerciseLog(
            id: 'seed_l2_2',
            exerciseId: 'ex_romanian_deadlift',
            desiredReps: 8,
            sets: [
              SetEntry(
                id: 's2_4',
                setNumber: 1,
                weightKg: 85.0,
                targetReps: 8,
                actualReps: 8,
                rpe: 7.5,
                completed: true,
              ),
              SetEntry(
                id: 's2_5',
                setNumber: 2,
                weightKg: 85.0,
                targetReps: 8,
                actualReps: 8,
                rpe: 8.0,
                completed: true,
              ),
            ],
          ),
        ],
      ),

      // 10 days ago — Push Day (strength rep range 6 reps)
      WorkoutSession(
        id: 'seed_session_3',
        routineId: 'routine_ppl_gym',
        trainingDayId: 'day_ppl_push',
        dayName: 'Push Day',
        startedAt: base.subtract(const Duration(days: 10, hours: 1)),
        completedAt: base.subtract(const Duration(days: 10)),
        exercises: const [
          WorkoutExerciseLog(
            id: 'seed_l3_1',
            exerciseId: 'ex_barbell_bench_press',
            desiredReps: 6,
            sets: [
              SetEntry(
                id: 's3_1',
                setNumber: 1,
                weightKg: 80.0,
                targetReps: 6,
                actualReps: 6,
                rpe: 7.5,
                completed: true,
              ),
              SetEntry(
                id: 's3_2',
                setNumber: 2,
                weightKg: 80.0,
                targetReps: 6,
                actualReps: 6,
                rpe: 8.0,
                completed: true,
              ),
              SetEntry(
                id: 's3_3',
                setNumber: 3,
                weightKg: 80.0,
                targetReps: 6,
                actualReps: 6,
                rpe: 8.0,
                completed: true,
              ),
            ],
          ),
          WorkoutExerciseLog(
            id: 'seed_l3_2',
            exerciseId: 'ex_incline_db_press',
            desiredReps: 10,
            sets: [
              SetEntry(
                id: 's3_4',
                setNumber: 1,
                weightKg: 28.0,
                targetReps: 10,
                actualReps: 10,
                rpe: 8.0,
                completed: true,
              ),
              SetEntry(
                id: 's3_5',
                setNumber: 2,
                weightKg: 28.0,
                targetReps: 10,
                actualReps: 10,
                rpe: 8.0,
                completed: true,
              ),
              SetEntry(
                id: 's3_6',
                setNumber: 3,
                weightKg: 28.0,
                targetReps: 10,
                actualReps: 10,
                rpe: 8.5,
                completed: true,
              ),
            ],
          ),
        ],
      ),

      // 6 days ago — Pull Day
      WorkoutSession(
        id: 'seed_session_4',
        routineId: 'routine_ppl_gym',
        trainingDayId: 'day_ppl_pull',
        dayName: 'Pull Day',
        startedAt: base.subtract(const Duration(days: 6, hours: 1)),
        completedAt: base.subtract(const Duration(days: 6)),
        warmupCardio: const CardioBlock(
          id: 'seed_c4_w',
          phase: CardioPhase.warmup,
          type: CardioType.rowing,
          targetMinutes: 5,
          actualMinutes: 5,
          completed: true,
        ),
        exercises: const [
          WorkoutExerciseLog(
            id: 'seed_l4_1',
            exerciseId: 'ex_barbell_row',
            desiredReps: 8,
            sets: [
              SetEntry(
                id: 's4_1',
                setNumber: 1,
                weightKg: 72.5,
                targetReps: 8,
                actualReps: 8,
                rpe: 7.5,
                completed: true,
              ),
              SetEntry(
                id: 's4_2',
                setNumber: 2,
                weightKg: 72.5,
                targetReps: 8,
                actualReps: 8,
                rpe: 8.0,
                completed: true,
              ),
              SetEntry(
                id: 's4_3',
                setNumber: 3,
                weightKg: 72.5,
                targetReps: 8,
                actualReps: 8,
                rpe: 8.0,
                completed: true,
              ),
            ],
          ),
          WorkoutExerciseLog(
            id: 'seed_l4_2',
            exerciseId: 'ex_lat_pulldown',
            desiredReps: 10,
            sets: [
              SetEntry(
                id: 's4_4',
                setNumber: 1,
                weightKg: 60.0,
                targetReps: 10,
                actualReps: 10,
                rpe: 7.5,
                completed: true,
              ),
              SetEntry(
                id: 's4_5',
                setNumber: 2,
                weightKg: 60.0,
                targetReps: 10,
                actualReps: 10,
                rpe: 8.0,
                completed: true,
              ),
              SetEntry(
                id: 's4_6',
                setNumber: 3,
                weightKg: 60.0,
                targetReps: 10,
                actualReps: 10,
                rpe: 8.0,
                completed: true,
              ),
            ],
          ),
        ],
      ),

      // 3 days ago — Push Day (progressed to 82.5 kg x 6)
      WorkoutSession(
        id: 'seed_session_5',
        routineId: 'routine_ppl_gym',
        trainingDayId: 'day_ppl_push',
        dayName: 'Push Day',
        startedAt: base.subtract(const Duration(days: 3, hours: 1)),
        completedAt: base.subtract(const Duration(days: 3)),
        warmupCardio: const CardioBlock(
          id: 'seed_c5_w',
          phase: CardioPhase.warmup,
          type: CardioType.inclineWalk,
          targetMinutes: 6,
          actualMinutes: 6,
          completed: true,
        ),
        postCardio: const CardioBlock(
          id: 'seed_c5_p',
          phase: CardioPhase.cooldown,
          type: CardioType.inclineWalk,
          targetMinutes: 15,
          actualMinutes: 16,
          completed: true,
        ),
        exercises: const [
          WorkoutExerciseLog(
            id: 'seed_l5_1',
            exerciseId: 'ex_barbell_bench_press',
            desiredReps: 6,
            sets: [
              SetEntry(
                id: 's5_1',
                setNumber: 1,
                weightKg: 82.5,
                targetReps: 6,
                actualReps: 6,
                rpe: 7.5,
                completed: true,
              ),
              SetEntry(
                id: 's5_2',
                setNumber: 2,
                weightKg: 82.5,
                targetReps: 6,
                actualReps: 6,
                rpe: 8.0,
                completed: true,
              ),
              SetEntry(
                id: 's5_3',
                setNumber: 3,
                weightKg: 82.5,
                targetReps: 6,
                actualReps: 6,
                rpe: 8.0,
                completed: true,
              ),
              SetEntry(
                id: 's5_4',
                setNumber: 4,
                weightKg: 82.5,
                targetReps: 6,
                actualReps: 6,
                rpe: 8.5,
                completed: true,
              ),
            ],
          ),
          WorkoutExerciseLog(
            id: 'seed_l5_2',
            exerciseId: 'ex_seated_db_shoulder_press',
            desiredReps: 10,
            sets: [
              SetEntry(
                id: 's5_5',
                setNumber: 1,
                weightKg: 22.0,
                targetReps: 10,
                actualReps: 10,
                rpe: 7.5,
                completed: true,
              ),
              SetEntry(
                id: 's5_6',
                setNumber: 2,
                weightKg: 22.0,
                targetReps: 10,
                actualReps: 10,
                rpe: 8.0,
                completed: true,
              ),
              SetEntry(
                id: 's5_7',
                setNumber: 3,
                weightKg: 22.0,
                targetReps: 10,
                actualReps: 10,
                rpe: 8.5,
                completed: true,
              ),
            ],
          ),
        ],
      ),

      // 1 day ago — Legs Day (progressed to 105 kg x 6)
      WorkoutSession(
        id: 'seed_session_6',
        routineId: 'routine_ppl_gym',
        trainingDayId: 'day_ppl_legs',
        dayName: 'Legs & Core',
        startedAt: base.subtract(const Duration(days: 1, hours: 1)),
        completedAt: base.subtract(const Duration(days: 1)),
        exercises: const [
          WorkoutExerciseLog(
            id: 'seed_l6_1',
            exerciseId: 'ex_barbell_back_squat',
            desiredReps: 6,
            sets: [
              SetEntry(
                id: 's6_1',
                setNumber: 1,
                weightKg: 105.0,
                targetReps: 6,
                actualReps: 6,
                rpe: 7.5,
                completed: true,
              ),
              SetEntry(
                id: 's6_2',
                setNumber: 2,
                weightKg: 105.0,
                targetReps: 6,
                actualReps: 6,
                rpe: 8.0,
                completed: true,
              ),
              SetEntry(
                id: 's6_3',
                setNumber: 3,
                weightKg: 105.0,
                targetReps: 6,
                actualReps: 6,
                rpe: 8.0,
                completed: true,
              ),
            ],
          ),
        ],
      ),
    ];
  }

  static List<BodyMetricEntry> initialBodyMetrics({DateTime? now}) {
    final base = now ?? DateTime.now();
    return [
      BodyMetricEntry(
        id: 'bm_1',
        recordedAt: base.subtract(const Duration(days: 28)),
        weightKg: 81.4,
        bodyFatPercent: 18.2,
        skeletalMuscleMassKg: 37.8,
        notes: 'Baseline morning weigh-in',
      ),
      BodyMetricEntry(
        id: 'bm_2',
        recordedAt: base.subtract(const Duration(days: 21)),
        weightKg: 81.0,
        bodyFatPercent: 17.9,
        skeletalMuscleMassKg: 37.9,
      ),
      BodyMetricEntry(
        id: 'bm_3',
        recordedAt: base.subtract(const Duration(days: 14)),
        weightKg: 80.5,
        bodyFatPercent: 17.4,
        skeletalMuscleMassKg: 38.1,
      ),
      BodyMetricEntry(
        id: 'bm_4',
        recordedAt: base.subtract(const Duration(days: 7)),
        weightKg: 80.2,
        bodyFatPercent: 17.0,
        skeletalMuscleMassKg: 38.3,
      ),
      BodyMetricEntry(
        id: 'bm_5',
        recordedAt: base.subtract(const Duration(days: 1)),
        weightKg: 79.8,
        bodyFatPercent: 16.6,
        skeletalMuscleMassKg: 38.5,
        notes: 'Recomp trending well',
      ),
    ];
  }
}

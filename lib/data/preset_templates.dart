import '../models/routine.dart';
import '../models/workout.dart';

/// Pre-loaded training day templates and switchable multi-environment routines
/// (Neighborhood Gym PPL, Home Gym Upper/Lower, Hotel Traveling Routine,
/// 5x5 Strength, Full Body 3-Day, and Classic Bro Split).
class PresetTemplates {
  PresetTemplates._();

  static final DateTime _epoch = DateTime.utc(2026, 1, 1);

  /// Standalone reusable training day templates across PPL, Upper/Lower,
  /// Full Body, 5x5 Strength, and Hotel/Travel splits.
  static List<TrainingDayTemplate> standaloneDayTemplates() {
    final routines = builtInRoutines();
    return [
      for (final r in routines) ...r.days,
    ];
  }

  static List<Routine> builtInRoutines() => [
        // 1. Neighborhood Gym PPL (Default active routine)
        Routine(
          id: 'routine_ppl_gym',
          name: 'Neighborhood Gym PPL',
          description:
              'Classic 3-day Push / Pull / Legs hypertrophy split with full commercial gym equipment and cardio blocks.',
          environment: RoutineEnvironment.gym,
          createdAt: _epoch,
          days: const [
            TrainingDayTemplate(
              id: 'day_ppl_push',
              name: 'Push Day',
              focus: 'Chest, Shoulders & Triceps',
              warmupCardio: CardioBlock(
                id: 'cardio_ppl_push_warm',
                phase: CardioPhase.warmup,
                type: CardioType.inclineWalk,
                targetMinutes: 6,
                notes: 'Easy incline walk to elevate heart rate and warm joints',
              ),
              postCardio: CardioBlock(
                id: 'cardio_ppl_push_post',
                phase: CardioPhase.cooldown,
                type: CardioType.inclineWalk,
                targetMinutes: 15,
                notes: 'Zone 2 incline walk (10% grade, 5 km/h)',
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_bench_press',
                  targetSets: 4,
                  targetReps: 6,
                  restSeconds: 150,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_incline_db_press',
                  targetSets: 3,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_seated_db_shoulder_press',
                  targetSets: 3,
                  targetReps: 10,
                  restSeconds: 90,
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
            TrainingDayTemplate(
              id: 'day_ppl_pull',
              name: 'Pull Day',
              focus: 'Back, Rear Delts & Biceps',
              warmupCardio: CardioBlock(
                id: 'cardio_ppl_pull_warm',
                phase: CardioPhase.warmup,
                type: CardioType.rowing,
                targetMinutes: 5,
                notes: 'Light rowing warm-up for upper back & lats',
              ),
              postCardio: CardioBlock(
                id: 'cardio_ppl_pull_post',
                phase: CardioPhase.cooldown,
                type: CardioType.inclineWalk,
                targetMinutes: 15,
                notes: 'Steady Zone 2 incline walk',
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_row',
                  targetSets: 4,
                  targetReps: 8,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_lat_pulldown',
                  targetSets: 3,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_seated_cable_row',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_cable_face_pull',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_incline_db_curl',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 60,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_ppl_legs',
              name: 'Legs & Core',
              focus: 'Quads, Hamstrings, Calves & Abs',
              warmupCardio: CardioBlock(
                id: 'cardio_ppl_legs_warm',
                phase: CardioPhase.warmup,
                type: CardioType.cycling,
                targetMinutes: 7,
                notes: 'Moderate cadence bike spin to lubricate knees & hips',
              ),
              postCardio: CardioBlock(
                id: 'cardio_ppl_legs_post',
                phase: CardioPhase.cooldown,
                type: CardioType.cycling,
                targetMinutes: 10,
                notes: 'Low-resistance flush spin',
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_back_squat',
                  targetSets: 4,
                  targetReps: 6,
                  restSeconds: 180,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_romanian_deadlift',
                  targetSets: 3,
                  targetReps: 8,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_leg_press',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_lying_leg_curl',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 75,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_standing_calf_raise',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_hanging_leg_raise',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 60,
                ),
              ],
            ),
          ],
        ),

        // 2. Home Gym Upper / Lower
        Routine(
          id: 'routine_home_ul',
          name: 'Home Gym Upper/Lower',
          description:
              'Barbell, dumbbell, kettlebell, and band Upper/Lower split built for garage or home setups.',
          environment: RoutineEnvironment.home,
          createdAt: _epoch,
          days: const [
            TrainingDayTemplate(
              id: 'day_home_upper_a',
              name: 'Upper A (Strength)',
              focus: 'Compound Pressing & Pulling',
              warmupCardio: CardioBlock(
                id: 'cardio_home_ua_warm',
                phase: CardioPhase.warmup,
                type: CardioType.jumpRope,
                targetMinutes: 5,
                notes: 'Easy jump rope warm-up',
              ),
              postCardio: CardioBlock(
                id: 'cardio_home_ua_post',
                phase: CardioPhase.cooldown,
                type: CardioType.cycling,
                targetMinutes: 12,
                notes: 'Zone 2 spin bike',
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_bench_press',
                  targetSets: 4,
                  targetReps: 6,
                  restSeconds: 150,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_row',
                  targetSets: 4,
                  targetReps: 8,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_overhead_barbell_press',
                  targetSets: 3,
                  targetReps: 8,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_pull_up',
                  targetSets: 3,
                  targetReps: 8,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_curl',
                  targetSets: 3,
                  targetReps: 10,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_skull_crusher',
                  targetSets: 3,
                  targetReps: 10,
                  restSeconds: 60,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_home_lower_a',
              name: 'Lower A (Posterior & Quads)',
              focus: 'Squats, Hinges & Core',
              warmupCardio: CardioBlock(
                id: 'cardio_home_la_warm',
                phase: CardioPhase.warmup,
                type: CardioType.cycling,
                targetMinutes: 6,
              ),
              postCardio: CardioBlock(
                id: 'cardio_home_la_post',
                phase: CardioPhase.cooldown,
                type: CardioType.hiit,
                targetMinutes: 10,
                notes: 'Kettlebell / bike intervals',
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_back_squat',
                  targetSets: 4,
                  targetReps: 6,
                  restSeconds: 180,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_romanian_deadlift',
                  targetSets: 3,
                  targetReps: 8,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_bulgarian_split_squat',
                  targetSets: 3,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_kettlebell_swing',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 75,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_ab_wheel_rollout',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 60,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_home_upper_b',
              name: 'Upper B (Hypertrophy)',
              focus: 'Dumbbells, Bands & Arms',
              warmupCardio: CardioBlock(
                id: 'cardio_home_ub_warm',
                phase: CardioPhase.warmup,
                type: CardioType.jumpRope,
                targetMinutes: 5,
              ),
              postCardio: CardioBlock(
                id: 'cardio_home_ub_post',
                phase: CardioPhase.cooldown,
                type: CardioType.inclineWalk,
                targetMinutes: 15,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_incline_db_press',
                  targetSets: 4,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_single_arm_db_row',
                  targetSets: 3,
                  targetReps: 10,
                  restSeconds: 75,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_db_lateral_raise',
                  targetSets: 4,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_band_pull_apart',
                  targetSets: 3,
                  targetReps: 20,
                  restSeconds: 45,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_hammer_curl',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_db_overhead_tricep_ext',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 60,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_home_lower_b',
              name: 'Lower B (Posterior Chain)',
              focus: 'Deadlift, Glutes, Quads & Core',
              warmupCardio: CardioBlock(
                id: 'cardio_home_lb_warm',
                phase: CardioPhase.warmup,
                type: CardioType.cycling,
                targetMinutes: 6,
              ),
              postCardio: CardioBlock(
                id: 'cardio_home_lb_post',
                phase: CardioPhase.cooldown,
                type: CardioType.inclineWalk,
                targetMinutes: 12,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_deadlift',
                  targetSets: 3,
                  targetReps: 5,
                  restSeconds: 180,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_goblet_squat',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_kettlebell_swing',
                  targetSets: 4,
                  targetReps: 15,
                  restSeconds: 75,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_back_extension',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_plank',
                  targetSets: 3,
                  targetReps: 45,
                  restSeconds: 45,
                ),
              ],
            ),
          ],
        ),

        // 3. Hotel Traveling Routine (Dumbbell, Bodyweight & Band)
        Routine(
          id: 'routine_hotel_travel',
          name: 'Hotel Traveling Routine',
          description:
              'Minimal-equipment 3-day Dumbbell, Bodyweight & Band split tailored for hotel gyms and business travel.',
          environment: RoutineEnvironment.hotel,
          createdAt: _epoch,
          days: const [
            TrainingDayTemplate(
              id: 'day_hotel_push_core',
              name: 'Travel Push & Core',
              focus: 'Dumbbells, Bodyweight Push & Abs',
              warmupCardio: CardioBlock(
                id: 'cardio_hotel_1_warm',
                phase: CardioPhase.warmup,
                type: CardioType.treadmill,
                targetMinutes: 5,
                notes: 'Brisk treadmill walk warm-up',
              ),
              postCardio: CardioBlock(
                id: 'cardio_hotel_1_post',
                phase: CardioPhase.cooldown,
                type: CardioType.inclineWalk,
                targetMinutes: 20,
                notes: 'Hotel treadmill incline walk',
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_flat_db_press',
                  targetSets: 4,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_arnold_press',
                  targetSets: 3,
                  targetReps: 10,
                  restSeconds: 75,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_db_lateral_raise',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_push_up',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_db_overhead_tricep_ext',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_plank',
                  targetSets: 3,
                  targetReps: 45,
                  restSeconds: 45,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_hotel_pull_legs',
              name: 'Travel Pull & Conditioning',
              focus: 'Dumbbell/Band Back, Rear Delts & Biceps',
              warmupCardio: CardioBlock(
                id: 'cardio_hotel_2_warm',
                phase: CardioPhase.warmup,
                type: CardioType.elliptical,
                targetMinutes: 6,
              ),
              postCardio: CardioBlock(
                id: 'cardio_hotel_2_post',
                phase: CardioPhase.cooldown,
                type: CardioType.hiit,
                targetMinutes: 12,
                notes: '30s fast / 60s easy treadmill intervals',
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_pull_up',
                  targetSets: 3,
                  targetReps: 8,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_single_arm_db_row',
                  targetSets: 4,
                  targetReps: 10,
                  restSeconds: 75,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_rear_delt_fly',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_band_pull_apart',
                  targetSets: 3,
                  targetReps: 20,
                  restSeconds: 45,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_db_shrug',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_hammer_curl',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 60,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_hotel_legs_mobility',
              name: 'Travel Legs & Mobility',
              focus: 'Dumbbell & Bodyweight Lower Body & Core',
              warmupCardio: CardioBlock(
                id: 'cardio_hotel_3_warm',
                phase: CardioPhase.warmup,
                type: CardioType.elliptical,
                targetMinutes: 6,
              ),
              postCardio: CardioBlock(
                id: 'cardio_hotel_3_post',
                phase: CardioPhase.cooldown,
                type: CardioType.inclineWalk,
                targetMinutes: 15,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_goblet_squat',
                  targetSets: 4,
                  targetReps: 12,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_bulgarian_split_squat',
                  targetSets: 3,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_back_extension',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_russian_twist',
                  targetSets: 3,
                  targetReps: 20,
                  restSeconds: 45,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_ab_wheel_rollout',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 60,
                ),
              ],
            ),
          ],
        ),

        // 4. 5x5 Strength Foundation
        Routine(
          id: 'routine_5x5_strength',
          name: '5x5 Strength Foundation',
          description:
              '3-day A/B/C heavy barbell strength program focusing on progressive 5-rep compound lifts.',
          environment: RoutineEnvironment.gym,
          createdAt: _epoch,
          days: const [
            TrainingDayTemplate(
              id: 'day_5x5_a',
              name: '5x5 Workout A',
              focus: 'Squat, Bench & Barbell Row',
              warmupCardio: CardioBlock(
                id: 'cardio_5x5_a_warm',
                phase: CardioPhase.warmup,
                type: CardioType.rowing,
                targetMinutes: 5,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_back_squat',
                  targetSets: 5,
                  targetReps: 5,
                  restSeconds: 180,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_bench_press',
                  targetSets: 5,
                  targetReps: 5,
                  restSeconds: 180,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_row',
                  targetSets: 5,
                  targetReps: 5,
                  restSeconds: 150,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_5x5_b',
              name: '5x5 Workout B',
              focus: 'Squat, Overhead Press & Deadlift',
              warmupCardio: CardioBlock(
                id: 'cardio_5x5_b_warm',
                phase: CardioPhase.warmup,
                type: CardioType.cycling,
                targetMinutes: 5,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_back_squat',
                  targetSets: 5,
                  targetReps: 5,
                  restSeconds: 180,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_overhead_barbell_press',
                  targetSets: 5,
                  targetReps: 5,
                  restSeconds: 180,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_deadlift',
                  targetSets: 3,
                  targetReps: 5,
                  restSeconds: 210,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_5x5_c',
              name: '5x5 Workout C',
              focus: 'Squat, Bench & Pull-Up Strength',
              warmupCardio: CardioBlock(
                id: 'cardio_5x5_c_warm',
                phase: CardioPhase.warmup,
                type: CardioType.rowing,
                targetMinutes: 5,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_back_squat',
                  targetSets: 5,
                  targetReps: 5,
                  restSeconds: 180,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_bench_press',
                  targetSets: 5,
                  targetReps: 5,
                  restSeconds: 180,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_pull_up',
                  targetSets: 4,
                  targetReps: 6,
                  restSeconds: 120,
                ),
              ],
            ),
          ],
        ),

        // 5. Full Body 3-Day (FitNotes-Biased, Station-Grouped 2-Set Cable Hypertrophy)
        Routine(
          id: 'routine_full_body',
          name: 'Full Body 3-Day',
          description:
              'Station-grouped 3x/wk cable-focused high-intensity hypertrophy split (2 hard sets per lift): 45-Degree Leg Press, Incline DB Press, Machine Chest Press, Cable Row, Lat Pulldown, T-Bar Row, Single-Arm Cable Rear Delt Fly, 45-Degree Calf Press, and constant-tension cable arms/abs.',
          environment: RoutineEnvironment.gym,
          createdAt: _epoch,
          days: const [
            TrainingDayTemplate(
              id: 'day_fb_1',
              name: 'Full Body A',
              focus:
                  '45° Leg Press → Incline Bench (DB Press + Incline Curl) → Cable Stack (Row + Lat Raise + Pushdown + Crunch) → Lying Leg Curl',
              warmupCardio: CardioBlock(
                id: 'cardio_fb_1_warm',
                phase: CardioPhase.warmup,
                type: CardioType.inclineWalk,
                targetMinutes: 5,
              ),
              postCardio: CardioBlock(
                id: 'cardio_fb_1_post',
                phase: CardioPhase.cooldown,
                type: CardioType.inclineWalk,
                targetMinutes: 10,
              ),
              exercises: [
                // Station 1: 45-Degree Leg Press
                TrainingDayExercise(
                  exerciseId: 'ex_leg_press',
                  targetSets: 2,
                  targetReps: 10,
                  restSeconds: 180,
                ),
                // Station 2: Incline Bench + Dumbbells (same bench)
                TrainingDayExercise(
                  exerciseId: 'ex_incline_db_press',
                  targetSets: 2,
                  targetReps: 10,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_incline_db_curl',
                  targetSets: 2,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                // Station 3: Cable Stack (4 consecutive cable lifts, same tower)
                TrainingDayExercise(
                  exerciseId: 'ex_seated_cable_row',
                  targetSets: 2,
                  targetReps: 11,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_cable_lateral_raise',
                  targetSets: 2,
                  targetReps: 12,
                  restSeconds: 75,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_cable_tricep_pushdown',
                  targetSets: 2,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_cable_crunch',
                  targetSets: 2,
                  targetReps: 12,
                  restSeconds: 90,
                ),
                // Station 4: Hamstring Machine
                TrainingDayExercise(
                  exerciseId: 'ex_lying_leg_curl',
                  targetSets: 2,
                  targetReps: 11,
                  restSeconds: 90,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_fb_2',
              name: 'Full Body B',
              focus:
                  'Hinge (RDL) → Chest Press & T-Bar Row → Cable Tower (Pulldown, Overhead Tri, Rear Delt Fly) → Single-Leg Ext & 45° Calf Press',
              warmupCardio: CardioBlock(
                id: 'cardio_fb_2_warm',
                phase: CardioPhase.warmup,
                type: CardioType.rowing,
                targetMinutes: 5,
              ),
              postCardio: CardioBlock(
                id: 'cardio_fb_2_post',
                phase: CardioPhase.cooldown,
                type: CardioType.inclineWalk,
                targetMinutes: 10,
              ),
              exercises: [
                // Station 1: Hinge
                TrainingDayExercise(
                  exerciseId: 'ex_romanian_deadlift',
                  targetSets: 2,
                  targetReps: 8,
                  restSeconds: 150,
                ),
                // Station 2: Upper-Body Machines
                TrainingDayExercise(
                  exerciseId: 'ex_machine_chest_press',
                  targetSets: 2,
                  targetReps: 8,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_t_bar_row',
                  targetSets: 2,
                  targetReps: 10,
                  restSeconds: 120,
                ),
                // Station 3: Cable Tower (3 consecutive cable lifts, zero walking)
                TrainingDayExercise(
                  exerciseId: 'ex_lat_pulldown',
                  targetSets: 2,
                  targetReps: 10,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_overhead_cable_extension',
                  targetSets: 2,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_cable_rear_delt_fly',
                  targetSets: 2,
                  targetReps: 12,
                  restSeconds: 75,
                ),
                // Station 4: Lower-Body Machines
                TrainingDayExercise(
                  exerciseId: 'ex_single_leg_extension',
                  targetSets: 2,
                  targetReps: 12,
                  restSeconds: 75,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_calf_press',
                  targetSets: 2,
                  targetReps: 12,
                  restSeconds: 90,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_fb_3',
              name: 'Full Body C',
              focus:
                  'Squat Rack → Flat DB Press & T-Bar Row → Cable Stack 4-in-1 (Lat Raise, Cable Curl, Pushdown, Crunch)',
              warmupCardio: CardioBlock(
                id: 'cardio_fb_3_warm',
                phase: CardioPhase.warmup,
                type: CardioType.cycling,
                targetMinutes: 5,
              ),
              postCardio: CardioBlock(
                id: 'cardio_fb_3_post',
                phase: CardioPhase.cooldown,
                type: CardioType.inclineWalk,
                targetMinutes: 10,
              ),
              exercises: [
                // Station 1: Rack
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_back_squat',
                  targetSets: 2,
                  targetReps: 8,
                  restSeconds: 180,
                ),
                // Station 2: Free-Weight Upper Compounds
                TrainingDayExercise(
                  exerciseId: 'ex_flat_db_press',
                  targetSets: 2,
                  targetReps: 10,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_t_bar_row',
                  targetSets: 2,
                  targetReps: 10,
                  restSeconds: 120,
                ),
                // Station 3: Cable Stack (4 consecutive cable lifts, zero walking)
                TrainingDayExercise(
                  exerciseId: 'ex_cable_lateral_raise',
                  targetSets: 2,
                  targetReps: 12,
                  restSeconds: 75,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_cable_curl',
                  targetSets: 2,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_cable_tricep_pushdown',
                  targetSets: 2,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_cable_crunch',
                  targetSets: 2,
                  targetReps: 12,
                  restSeconds: 90,
                ),
              ],
            ),
          ],
        ),

        // 7. PHUL — 4-Day Power Hypertrophy Upper/Lower
        Routine(
          id: 'routine_phul_4day',
          name: 'PHUL — 4-Day Power Hypertrophy',
          description:
              '4-day Power Hypertrophy Upper/Lower combining heavy compound strength days with high-volume hypertrophy days.',
          environment: RoutineEnvironment.gym,
          createdAt: _epoch,
          days: const [
            TrainingDayTemplate(
              id: 'day_phul_upper_power',
              name: 'Upper Power',
              focus: 'Heavy Bench, Row, OHP & Arms',
              warmupCardio: CardioBlock(
                id: 'cardio_phul_up_warm',
                phase: CardioPhase.warmup,
                type: CardioType.rowing,
                targetMinutes: 5,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_bench_press',
                  targetSets: 4,
                  targetReps: 5,
                  restSeconds: 180,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_incline_db_press',
                  targetSets: 3,
                  targetReps: 8,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_row',
                  targetSets: 4,
                  targetReps: 5,
                  restSeconds: 150,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_lat_pulldown',
                  targetSets: 3,
                  targetReps: 8,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_overhead_barbell_press',
                  targetSets: 3,
                  targetReps: 6,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_curl',
                  targetSets: 3,
                  targetReps: 8,
                  restSeconds: 75,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_skull_crusher',
                  targetSets: 3,
                  targetReps: 8,
                  restSeconds: 75,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_phul_lower_power',
              name: 'Lower Power',
              focus: 'Heavy Squat, Deadlift & Leg Press',
              warmupCardio: CardioBlock(
                id: 'cardio_phul_lp_warm',
                phase: CardioPhase.warmup,
                type: CardioType.cycling,
                targetMinutes: 6,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_back_squat',
                  targetSets: 4,
                  targetReps: 5,
                  restSeconds: 180,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_deadlift',
                  targetSets: 3,
                  targetReps: 5,
                  restSeconds: 210,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_leg_press',
                  targetSets: 4,
                  targetReps: 10,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_lying_leg_curl',
                  targetSets: 3,
                  targetReps: 8,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_standing_calf_raise',
                  targetSets: 4,
                  targetReps: 10,
                  restSeconds: 60,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_phul_upper_hyp',
              name: 'Upper Hypertrophy',
              focus: 'Volume Pressing, Pulling & Isolation',
              postCardio: CardioBlock(
                id: 'cardio_phul_uh_post',
                phase: CardioPhase.cooldown,
                type: CardioType.inclineWalk,
                targetMinutes: 15,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_incline_db_press',
                  targetSets: 4,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_cable_chest_fly',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_seated_cable_row',
                  targetSets: 4,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_single_arm_db_row',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 75,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_db_lateral_raise',
                  targetSets: 4,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_incline_db_curl',
                  targetSets: 3,
                  targetReps: 12,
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
            TrainingDayTemplate(
              id: 'day_phul_lower_hyp',
              name: 'Lower Hypertrophy',
              focus: 'Hack Squat, RDL, Leg Isolation & Calves',
              postCardio: CardioBlock(
                id: 'cardio_phul_lh_post',
                phase: CardioPhase.cooldown,
                type: CardioType.cycling,
                targetMinutes: 12,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_hack_squat',
                  targetSets: 4,
                  targetReps: 10,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_romanian_deadlift',
                  targetSets: 4,
                  targetReps: 10,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_leg_extension',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_lying_leg_curl',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_seated_calf_raise',
                  targetSets: 4,
                  targetReps: 15,
                  restSeconds: 60,
                ),
              ],
            ),
          ],
        ),

        // 8. PPLUL Hybrid — 5-Day
        Routine(
          id: 'routine_pplul_5day',
          name: 'PPLUL Hybrid — 5-Day',
          description:
              '5-day Push / Pull / Legs + Upper / Lower hybrid delivering 2x weekly frequency for every muscle group.',
          environment: RoutineEnvironment.gym,
          createdAt: _epoch,
          days: const [
            TrainingDayTemplate(
              id: 'day_pplul_push',
              name: 'Push',
              focus: 'Chest, Shoulders & Triceps',
              warmupCardio: CardioBlock(
                id: 'cardio_pplul_push_warm',
                phase: CardioPhase.warmup,
                type: CardioType.inclineWalk,
                targetMinutes: 5,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_bench_press',
                  targetSets: 4,
                  targetReps: 6,
                  restSeconds: 150,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_incline_db_press',
                  targetSets: 3,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_cable_lateral_raise',
                  targetSets: 4,
                  targetReps: 14,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_overhead_cable_extension',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 60,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_pplul_pull',
              name: 'Pull',
              focus: 'Back, Rear Delts & Biceps',
              warmupCardio: CardioBlock(
                id: 'cardio_pplul_pull_warm',
                phase: CardioPhase.warmup,
                type: CardioType.rowing,
                targetMinutes: 5,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_pull_up',
                  targetSets: 3,
                  targetReps: 8,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_t_bar_row',
                  targetSets: 4,
                  targetReps: 8,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_cable_face_pull',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_preacher_curl',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 60,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_pplul_legs',
              name: 'Legs',
              focus: 'Quads, Hamstrings, Calves & Abs',
              warmupCardio: CardioBlock(
                id: 'cardio_pplul_legs_warm',
                phase: CardioPhase.warmup,
                type: CardioType.cycling,
                targetMinutes: 6,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_back_squat',
                  targetSets: 4,
                  targetReps: 6,
                  restSeconds: 180,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_romanian_deadlift',
                  targetSets: 3,
                  targetReps: 8,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_leg_extension',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 75,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_standing_calf_raise',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_hanging_leg_raise',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 60,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_pplul_upper',
              name: 'Upper',
              focus: 'Balanced Upper Body Hypertrophy',
              postCardio: CardioBlock(
                id: 'cardio_pplul_upper_post',
                phase: CardioPhase.cooldown,
                type: CardioType.inclineWalk,
                targetMinutes: 15,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_machine_chest_press',
                  targetSets: 3,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_chest_supported_row',
                  targetSets: 3,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_seated_db_shoulder_press',
                  targetSets: 3,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_lat_pulldown',
                  targetSets: 3,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_hammer_curl',
                  targetSets: 3,
                  targetReps: 12,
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
            TrainingDayTemplate(
              id: 'day_pplul_lower',
              name: 'Lower',
              focus: 'Posterior Chain, Unilateral Quads & Core',
              postCardio: CardioBlock(
                id: 'cardio_pplul_lower_post',
                phase: CardioPhase.cooldown,
                type: CardioType.stairmaster,
                targetMinutes: 12,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_hack_squat',
                  targetSets: 3,
                  targetReps: 10,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_bulgarian_split_squat',
                  targetSets: 3,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_lying_leg_curl',
                  targetSets: 4,
                  targetReps: 12,
                  restSeconds: 75,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_seated_calf_raise',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_cable_crunch',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 60,
                ),
              ],
            ),
          ],
        ),

        // 10. Arnold Split — 6-Day
        Routine(
          id: 'routine_arnold_6day',
          name: 'Arnold Split — 6-Day',
          description:
              'Classic 6-day antagonist split pairing Chest & Back, Shoulders & Arms, and Legs & Core twice per week.',
          environment: RoutineEnvironment.gym,
          createdAt: _epoch,
          days: const [
            TrainingDayTemplate(
              id: 'day_arnold_cb_a',
              name: 'Chest & Back A',
              focus: 'Barbell Pressing & Vertical/Horizontal Pulls',
              warmupCardio: CardioBlock(
                id: 'cardio_arnold_cba_warm',
                phase: CardioPhase.warmup,
                type: CardioType.rowing,
                targetMinutes: 5,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_bench_press',
                  targetSets: 4,
                  targetReps: 8,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_pull_up',
                  targetSets: 4,
                  targetReps: 8,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_incline_db_press',
                  targetSets: 3,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_row',
                  targetSets: 4,
                  targetReps: 8,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_cable_chest_fly',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 60,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_arnold_sa_a',
              name: 'Shoulders & Arms A',
              focus: 'Overhead Press, Delts, Biceps & Triceps',
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_overhead_barbell_press',
                  targetSets: 4,
                  targetReps: 6,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_db_lateral_raise',
                  targetSets: 4,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_curl',
                  targetSets: 4,
                  targetReps: 10,
                  restSeconds: 75,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_close_grip_bench',
                  targetSets: 4,
                  targetReps: 8,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_hammer_curl',
                  targetSets: 3,
                  targetReps: 12,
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
            TrainingDayTemplate(
              id: 'day_arnold_legs_a',
              name: 'Legs & Core A',
              focus: 'Squats, RDLs, Quads, Calves & Abs',
              warmupCardio: CardioBlock(
                id: 'cardio_arnold_la_warm',
                phase: CardioPhase.warmup,
                type: CardioType.cycling,
                targetMinutes: 6,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_barbell_back_squat',
                  targetSets: 4,
                  targetReps: 6,
                  restSeconds: 180,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_romanian_deadlift',
                  targetSets: 4,
                  targetReps: 8,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_leg_extension',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_standing_calf_raise',
                  targetSets: 4,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_hanging_leg_raise',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 60,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_arnold_cb_b',
              name: 'Chest & Back B',
              focus: 'Machine/Dumbbell Chest & Thick Back Volume',
              postCardio: CardioBlock(
                id: 'cardio_arnold_cbb_post',
                phase: CardioPhase.cooldown,
                type: CardioType.inclineWalk,
                targetMinutes: 15,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_flat_db_press',
                  targetSets: 4,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_t_bar_row',
                  targetSets: 4,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_machine_chest_press',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 75,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_lat_pulldown',
                  targetSets: 4,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_pec_deck_fly',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 60,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_arnold_sa_b',
              name: 'Shoulders & Arms B',
              focus: 'Arnold Press, Rear Delts & Arm Isolation',
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_arnold_press',
                  targetSets: 4,
                  targetReps: 10,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_cable_lateral_raise',
                  targetSets: 4,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_cable_face_pull',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_incline_db_curl',
                  targetSets: 3,
                  targetReps: 12,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_skull_crusher',
                  targetSets: 3,
                  targetReps: 10,
                  restSeconds: 75,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_cable_curl',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 60,
                ),
              ],
            ),
            TrainingDayTemplate(
              id: 'day_arnold_legs_b',
              name: 'Legs & Core B',
              focus: 'Hack Squat, Leg Press, Hamstrings & Core',
              postCardio: CardioBlock(
                id: 'cardio_arnold_lb_post',
                phase: CardioPhase.cooldown,
                type: CardioType.cycling,
                targetMinutes: 12,
              ),
              exercises: [
                TrainingDayExercise(
                  exerciseId: 'ex_hack_squat',
                  targetSets: 4,
                  targetReps: 10,
                  restSeconds: 120,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_leg_press',
                  targetSets: 4,
                  targetReps: 12,
                  restSeconds: 90,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_lying_leg_curl',
                  targetSets: 4,
                  targetReps: 12,
                  restSeconds: 75,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_seated_calf_raise',
                  targetSets: 4,
                  targetReps: 15,
                  restSeconds: 60,
                ),
                TrainingDayExercise(
                  exerciseId: 'ex_cable_crunch',
                  targetSets: 3,
                  targetReps: 15,
                  restSeconds: 60,
                ),
              ],
            ),
          ],
        ),

      ];
}

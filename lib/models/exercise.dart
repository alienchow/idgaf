import 'package:flutter/foundation.dart';

import 'user_profile.dart';

/// Primary or secondary muscle group targeted by an exercise.
enum MuscleGroup {
  chest('Chest'),
  back('Back'),
  legs('Legs'),
  shoulders('Shoulders'),
  biceps('Biceps'),
  triceps('Triceps'),
  core('Core'),
  cardio('Cardio'),
  fullBody('Full Body');

  const MuscleGroup(this.label);
  final String label;

  static MuscleGroup fromName(String? value) {
    return MuscleGroup.values.firstWhere(
      (e) => e.name == value,
      orElse: () => MuscleGroup.fullBody,
    );
  }
}

/// Anatomical muscle subgroup nested under a parent [MuscleGroup] for
/// high-precision Pelland et al. (2026) / Rosa et al. (2023) / Brandão et al.
/// fractional volume accounting, subgroup gap optimization, and intra-session
/// fatigue overlap.
enum MuscleSubgroup {
  // Chest
  upperChest('Upper Chest', MuscleGroup.chest, 4, 10),
  midLowerChest('Mid / Lower Chest', MuscleGroup.chest, 6, 14),

  // Back
  lats('Lats', MuscleGroup.back, 6, 16),
  upperBack('Upper Back / Traps', MuscleGroup.back, 6, 16),
  spinalErectors('Spinal Erectors', MuscleGroup.back, 2, 6),

  // Legs
  quads('Quads', MuscleGroup.legs, 6, 16),
  hamstrings('Hamstrings', MuscleGroup.legs, 6, 14),
  glutes('Glutes', MuscleGroup.legs, 6, 14),
  calves('Calves', MuscleGroup.legs, 4, 10),
  adductorsAbductors('Adductors / Abductors', MuscleGroup.legs, 2, 6),

  // Shoulders
  frontDelts('Front Delts', MuscleGroup.shoulders, 4, 8),
  sideDelts('Side Delts', MuscleGroup.shoulders, 6, 12),
  rearDelts('Rear Delts', MuscleGroup.shoulders, 4, 10),

  // Biceps
  bicepsBrachii('Biceps Brachii', MuscleGroup.biceps, 6, 14),
  brachialisForearms('Brachialis / Forearms', MuscleGroup.biceps, 2, 8),

  // Triceps
  tricepsLongHead('Long Head (Overhead)', MuscleGroup.triceps, 4, 8),
  tricepsLateralMedial('Lateral / Medial Heads', MuscleGroup.triceps, 6, 14),

  // Core
  rectusAbdominis('Rectus Abdominis', MuscleGroup.core, 4, 10),
  obliquesDeepCore('Obliques / Deep Core', MuscleGroup.core, 2, 6);

  const MuscleSubgroup(
    this.label,
    this.parent,
    this.optimalMinSets,
    this.optimalMaxSets,
  );

  final String label;
  final MuscleGroup parent;
  final int optimalMinSets;
  final int optimalMaxSets;

  static List<MuscleSubgroup> forParent(MuscleGroup parent) =>
      MuscleSubgroup.values
          .where((s) => s.parent == parent)
          .toList(growable: false);
}

/// Direct (`1.0×`) and synergist (`0.5×`) anatomical subgroup profile for an
/// [Exercise].
@immutable
class ExerciseSubgroupProfile {
  const ExerciseSubgroupProfile({
    this.directSubgroups = const [],
    this.synergistSubgroups = const [],
  });

  final List<MuscleSubgroup> directSubgroups;
  final List<MuscleSubgroup> synergistSubgroups;
}

/// Explicit biomechanically verified anatomical subgroup mappings for all 77
/// built-in catalog exercises (Pelland 2026; Rosa 2023; Brandão 2020; Maeo 2021).
const Map<String, ExerciseSubgroupProfile> kBuiltInExerciseSubgroups = {
  // Chest (10)
  'ex_barbell_bench_press': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.midLowerChest],
    synergistSubgroups: [
      MuscleSubgroup.upperChest,
      MuscleSubgroup.frontDelts,
      MuscleSubgroup.tricepsLateralMedial,
    ],
  ),
  'ex_incline_db_press': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.upperChest],
    synergistSubgroups: [
      MuscleSubgroup.midLowerChest,
      MuscleSubgroup.frontDelts,
      MuscleSubgroup.tricepsLateralMedial,
    ],
  ),
  'ex_flat_db_press': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.midLowerChest],
    synergistSubgroups: [
      MuscleSubgroup.upperChest,
      MuscleSubgroup.frontDelts,
      MuscleSubgroup.tricepsLateralMedial,
    ],
  ),
  'ex_cable_chest_fly': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.midLowerChest],
    synergistSubgroups: [MuscleSubgroup.upperChest, MuscleSubgroup.frontDelts],
  ),
  'ex_machine_chest_press': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.midLowerChest],
    synergistSubgroups: [
      MuscleSubgroup.upperChest,
      MuscleSubgroup.frontDelts,
      MuscleSubgroup.tricepsLateralMedial,
    ],
  ),
  'ex_pec_deck_fly': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.midLowerChest],
    synergistSubgroups: [MuscleSubgroup.upperChest, MuscleSubgroup.frontDelts],
  ),
  'ex_weighted_dip': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.midLowerChest],
    synergistSubgroups: [
      MuscleSubgroup.frontDelts,
      MuscleSubgroup.tricepsLateralMedial,
    ],
  ),
  'ex_push_up': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.midLowerChest],
    synergistSubgroups: [
      MuscleSubgroup.upperChest,
      MuscleSubgroup.frontDelts,
      MuscleSubgroup.tricepsLateralMedial,
    ],
  ),
  'ex_incline_machine_press': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.upperChest],
    synergistSubgroups: [
      MuscleSubgroup.midLowerChest,
      MuscleSubgroup.frontDelts,
      MuscleSubgroup.tricepsLateralMedial,
    ],
  ),
  'ex_incline_barbell_bench': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.upperChest],
    synergistSubgroups: [
      MuscleSubgroup.midLowerChest,
      MuscleSubgroup.frontDelts,
      MuscleSubgroup.tricepsLateralMedial,
    ],
  ),

  // Back (10)
  'ex_barbell_deadlift': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.spinalErectors, MuscleSubgroup.upperBack],
    synergistSubgroups: [
      MuscleSubgroup.hamstrings,
      MuscleSubgroup.glutes,
      MuscleSubgroup.quads,
      MuscleSubgroup.adductorsAbductors,
    ],
  ),
  'ex_barbell_row': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.upperBack, MuscleSubgroup.lats],
    synergistSubgroups: [
      MuscleSubgroup.rearDelts,
      MuscleSubgroup.bicepsBrachii,
      MuscleSubgroup.brachialisForearms,
    ],
  ),
  'ex_pull_up': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.lats],
    synergistSubgroups: [
      MuscleSubgroup.upperBack,
      MuscleSubgroup.bicepsBrachii,
      MuscleSubgroup.brachialisForearms,
    ],
  ),
  'ex_lat_pulldown': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.lats],
    synergistSubgroups: [
      MuscleSubgroup.upperBack,
      MuscleSubgroup.bicepsBrachii,
      MuscleSubgroup.brachialisForearms,
    ],
  ),
  'ex_seated_cable_row': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.upperBack, MuscleSubgroup.lats],
    synergistSubgroups: [
      MuscleSubgroup.rearDelts,
      MuscleSubgroup.bicepsBrachii,
      MuscleSubgroup.brachialisForearms,
    ],
  ),
  'ex_single_arm_db_row': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.lats],
    synergistSubgroups: [
      MuscleSubgroup.upperBack,
      MuscleSubgroup.rearDelts,
      MuscleSubgroup.bicepsBrachii,
      MuscleSubgroup.brachialisForearms,
    ],
  ),
  'ex_chest_supported_row': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.upperBack, MuscleSubgroup.lats],
    synergistSubgroups: [
      MuscleSubgroup.rearDelts,
      MuscleSubgroup.bicepsBrachii,
      MuscleSubgroup.brachialisForearms,
    ],
  ),
  'ex_band_pull_apart': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.upperBack],
    synergistSubgroups: [MuscleSubgroup.rearDelts],
  ),
  'ex_t_bar_row': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.upperBack, MuscleSubgroup.lats],
    synergistSubgroups: [
      MuscleSubgroup.rearDelts,
      MuscleSubgroup.bicepsBrachii,
      MuscleSubgroup.brachialisForearms,
    ],
  ),
  'ex_iso_lateral_back_row': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.upperBack, MuscleSubgroup.lats],
    synergistSubgroups: [
      MuscleSubgroup.rearDelts,
      MuscleSubgroup.bicepsBrachii,
      MuscleSubgroup.brachialisForearms,
    ],
  ),

  // Legs (21) — tandem subgroup crediting grounded in Rosa et al. (2023)
  'ex_barbell_back_squat': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.quads],
    synergistSubgroups: [
      MuscleSubgroup.glutes,
      MuscleSubgroup.adductorsAbductors,
      MuscleSubgroup.spinalErectors,
    ],
  ),
  'ex_romanian_deadlift': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.hamstrings, MuscleSubgroup.glutes],
    synergistSubgroups: [
      MuscleSubgroup.spinalErectors,
      MuscleSubgroup.adductorsAbductors,
    ],
  ),
  'ex_leg_press': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.quads],
    synergistSubgroups: [
      MuscleSubgroup.glutes,
      MuscleSubgroup.adductorsAbductors,
    ],
  ),
  'ex_bulgarian_split_squat': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.quads, MuscleSubgroup.glutes],
    synergistSubgroups: [
      MuscleSubgroup.hamstrings,
      MuscleSubgroup.adductorsAbductors,
    ],
  ),
  'ex_goblet_squat': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.quads],
    synergistSubgroups: [
      MuscleSubgroup.glutes,
      MuscleSubgroup.adductorsAbductors,
    ],
  ),
  'ex_leg_extension': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.quads],
  ),
  'ex_lying_leg_curl': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.hamstrings],
  ),
  'ex_standing_calf_raise': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.calves],
  ),
  'ex_kettlebell_swing': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.glutes, MuscleSubgroup.hamstrings],
    synergistSubgroups: [MuscleSubgroup.spinalErectors],
  ),
  'ex_hack_squat': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.quads],
    synergistSubgroups: [
      MuscleSubgroup.glutes,
      MuscleSubgroup.adductorsAbductors,
    ],
  ),
  'ex_single_leg_extension': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.quads],
  ),
  'ex_seated_calf_raise': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.calves],
  ),
  'ex_calf_press': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.calves],
  ),
  'ex_back_extension': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.glutes, MuscleSubgroup.hamstrings],
    synergistSubgroups: [MuscleSubgroup.spinalErectors],
  ),
  'ex_hip_abductor_machine': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.adductorsAbductors],
  ),
  'ex_hip_adductor_machine': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.adductorsAbductors],
  ),
  'ex_seated_leg_curl': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.hamstrings],
  ),
  'ex_pendulum_squat': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.quads],
    synergistSubgroups: [
      MuscleSubgroup.glutes,
      MuscleSubgroup.adductorsAbductors,
    ],
  ),
  'ex_barbell_hip_thrust': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.glutes],
    synergistSubgroups: [
      MuscleSubgroup.hamstrings,
      MuscleSubgroup.adductorsAbductors,
    ],
  ),
  'ex_nordic_hamstring_curl': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.hamstrings],
  ),
  'ex_copenhagen_adduction': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.adductorsAbductors],
  ),

  // Shoulders (12)
  'ex_overhead_barbell_press': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.frontDelts],
    synergistSubgroups: [
      MuscleSubgroup.sideDelts,
      MuscleSubgroup.tricepsLateralMedial,
    ],
  ),
  'ex_seated_db_shoulder_press': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.frontDelts],
    synergistSubgroups: [
      MuscleSubgroup.sideDelts,
      MuscleSubgroup.tricepsLateralMedial,
    ],
  ),
  'ex_db_lateral_raise': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.sideDelts],
  ),
  'ex_cable_lateral_raise': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.sideDelts],
  ),
  'ex_cable_face_pull': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.rearDelts],
    synergistSubgroups: [MuscleSubgroup.upperBack],
  ),
  'ex_rear_delt_fly': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.rearDelts],
    synergistSubgroups: [MuscleSubgroup.upperBack],
  ),
  'ex_cable_rear_delt_fly': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.rearDelts],
    synergistSubgroups: [MuscleSubgroup.upperBack],
  ),
  'ex_arnold_press': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.frontDelts],
    synergistSubgroups: [
      MuscleSubgroup.sideDelts,
      MuscleSubgroup.tricepsLateralMedial,
    ],
  ),
  'ex_db_shrug': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.upperBack],
  ),
  'ex_machine_shoulder_press': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.frontDelts],
    synergistSubgroups: [
      MuscleSubgroup.sideDelts,
      MuscleSubgroup.tricepsLateralMedial,
    ],
  ),
  'ex_machine_lateral_raise': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.sideDelts],
  ),
  'ex_reverse_pec_deck': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.rearDelts],
    synergistSubgroups: [MuscleSubgroup.upperBack],
  ),

  // Biceps (10)
  'ex_barbell_curl': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.bicepsBrachii],
    synergistSubgroups: [MuscleSubgroup.brachialisForearms],
  ),
  'ex_incline_db_curl': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.bicepsBrachii],
    synergistSubgroups: [MuscleSubgroup.brachialisForearms],
  ),
  'ex_hammer_curl': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.brachialisForearms],
    synergistSubgroups: [MuscleSubgroup.bicepsBrachii],
  ),
  'ex_cable_curl': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.bicepsBrachii],
    synergistSubgroups: [MuscleSubgroup.brachialisForearms],
  ),
  'ex_preacher_curl': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.bicepsBrachii],
    synergistSubgroups: [MuscleSubgroup.brachialisForearms],
  ),
  'ex_incline_hammer_curl': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.brachialisForearms],
    synergistSubgroups: [MuscleSubgroup.bicepsBrachii],
  ),
  'ex_bayesian_cable_curl': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.bicepsBrachii],
    synergistSubgroups: [MuscleSubgroup.brachialisForearms],
  ),
  'ex_ez_bar_curl': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.bicepsBrachii],
    synergistSubgroups: [MuscleSubgroup.brachialisForearms],
  ),
  'ex_wrist_curl': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.brachialisForearms],
  ),
  'ex_reverse_wrist_curl': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.brachialisForearms],
  ),

  // Triceps (5)
  'ex_cable_tricep_pushdown': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.tricepsLateralMedial],
  ),
  'ex_overhead_cable_extension': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.tricepsLongHead],
    synergistSubgroups: [MuscleSubgroup.tricepsLateralMedial],
  ),
  'ex_skull_crusher': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.tricepsLateralMedial],
    synergistSubgroups: [MuscleSubgroup.tricepsLongHead],
  ),
  'ex_close_grip_bench': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.tricepsLateralMedial],
    synergistSubgroups: [
      MuscleSubgroup.midLowerChest,
      MuscleSubgroup.frontDelts,
    ],
  ),
  'ex_db_overhead_tricep_ext': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.tricepsLongHead],
    synergistSubgroups: [MuscleSubgroup.tricepsLateralMedial],
  ),

  // Core (5)
  'ex_hanging_leg_raise': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.rectusAbdominis],
  ),
  'ex_cable_crunch': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.rectusAbdominis],
  ),
  'ex_ab_wheel_rollout': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.rectusAbdominis],
    synergistSubgroups: [MuscleSubgroup.obliquesDeepCore, MuscleSubgroup.lats],
  ),
  'ex_plank': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.obliquesDeepCore],
    synergistSubgroups: [MuscleSubgroup.rectusAbdominis],
  ),
  'ex_russian_twist': ExerciseSubgroupProfile(
    directSubgroups: [MuscleSubgroup.obliquesDeepCore],
  ),

  // Cardio (4) — excluded from hypertrophy accounting
  'ex_incline_treadmill_walk': ExerciseSubgroupProfile(),
  'ex_rowing_ergometer': ExerciseSubgroupProfile(),
  'ex_stationary_bike': ExerciseSubgroupProfile(),
  'ex_jump_rope': ExerciseSubgroupProfile(),
};

/// Returns the anatomical subgroup profile for [exercise], using the verified
/// built-in table when available and a biomechanical keyword/muscle fallback
/// for custom user exercises.
ExerciseSubgroupProfile subgroupsForExercise(Exercise exercise) {
  final builtIn = kBuiltInExerciseSubgroups[exercise.id];
  if (builtIn != null) return builtIn;
  if (exercise.primaryMuscle == MuscleGroup.cardio) {
    return const ExerciseSubgroupProfile();
  }

  final lower = exercise.name.toLowerCase();
  final direct = <MuscleSubgroup>{};
  final syn = <MuscleSubgroup>{};

  switch (exercise.primaryMuscle) {
    case MuscleGroup.chest:
      if (lower.contains('incline')) {
        direct.add(MuscleSubgroup.upperChest);
        syn.add(MuscleSubgroup.midLowerChest);
      } else {
        direct.add(MuscleSubgroup.midLowerChest);
        syn.add(MuscleSubgroup.upperChest);
      }
      break;
    case MuscleGroup.back:
      if (lower.contains('pulldown') || lower.contains('pull-up') || lower.contains('pull up') || lower.contains('chin')) {
        direct.add(MuscleSubgroup.lats);
        syn.add(MuscleSubgroup.upperBack);
      } else if (lower.contains('deadlift') || lower.contains('erector')) {
        direct.add(MuscleSubgroup.spinalErectors);
        direct.add(MuscleSubgroup.upperBack);
      } else {
        direct.add(MuscleSubgroup.upperBack);
        direct.add(MuscleSubgroup.lats);
      }
      break;
    case MuscleGroup.legs:
      if (lower.contains('calf')) {
        direct.add(MuscleSubgroup.calves);
      } else if (lower.contains('curl') || lower.contains('rdl') || lower.contains('romanian') || lower.contains('hamstring')) {
        direct.add(MuscleSubgroup.hamstrings);
        if (lower.contains('rdl') || lower.contains('romanian')) {
          direct.add(MuscleSubgroup.glutes);
        }
      } else if (lower.contains('hip thrust') || lower.contains('glute')) {
        direct.add(MuscleSubgroup.glutes);
      } else if (lower.contains('adduct') || lower.contains('abduct') || lower.contains('copenhagen')) {
        direct.add(MuscleSubgroup.adductorsAbductors);
      } else {
        direct.add(MuscleSubgroup.quads);
        if (lower.contains('squat') || lower.contains('press') || lower.contains('lunge')) {
          syn.add(MuscleSubgroup.glutes);
        }
      }
      break;
    case MuscleGroup.shoulders:
      if (lower.contains('lateral') || lower.contains('side')) {
        direct.add(MuscleSubgroup.sideDelts);
      } else if (lower.contains('rear') || lower.contains('reverse') || lower.contains('face pull')) {
        direct.add(MuscleSubgroup.rearDelts);
      } else if (lower.contains('shrug')) {
        direct.add(MuscleSubgroup.upperBack);
      } else {
        direct.add(MuscleSubgroup.frontDelts);
        syn.add(MuscleSubgroup.sideDelts);
      }
      break;
    case MuscleGroup.biceps:
      if (lower.contains('hammer') || lower.contains('wrist') || lower.contains('forearm') || lower.contains('reverse')) {
        direct.add(MuscleSubgroup.brachialisForearms);
      } else {
        direct.add(MuscleSubgroup.bicepsBrachii);
      }
      break;
    case MuscleGroup.triceps:
      if (lower.contains('overhead') || lower.contains('french')) {
        direct.add(MuscleSubgroup.tricepsLongHead);
        syn.add(MuscleSubgroup.tricepsLateralMedial);
      } else {
        direct.add(MuscleSubgroup.tricepsLateralMedial);
      }
      break;
    case MuscleGroup.core:
      if (lower.contains('twist') || lower.contains('oblique') || lower.contains('plank') || lower.contains('pallof')) {
        direct.add(MuscleSubgroup.obliquesDeepCore);
      } else {
        direct.add(MuscleSubgroup.rectusAbdominis);
      }
      break;
    case MuscleGroup.fullBody:
      direct.add(MuscleSubgroup.quads);
      syn.add(MuscleSubgroup.glutes);
      break;
    case MuscleGroup.cardio:
      break;
  }

  for (final sec in exercise.secondaryMuscles) {
    switch (sec) {
      case MuscleGroup.chest:
        syn.add(MuscleSubgroup.midLowerChest);
        break;
      case MuscleGroup.back:
        syn.add(
          exercise.primaryMuscle == MuscleGroup.legs
              ? MuscleSubgroup.spinalErectors
              : MuscleSubgroup.upperBack,
        );
        break;
      case MuscleGroup.legs:
        syn.add(MuscleSubgroup.glutes);
        break;
      case MuscleGroup.shoulders:
        syn.add(
          exercise.primaryMuscle == MuscleGroup.back
              ? MuscleSubgroup.rearDelts
              : MuscleSubgroup.frontDelts,
        );
        break;
      case MuscleGroup.biceps:
        syn.add(MuscleSubgroup.bicepsBrachii);
        break;
      case MuscleGroup.triceps:
        syn.add(MuscleSubgroup.tricepsLateralMedial);
        break;
      case MuscleGroup.core:
      case MuscleGroup.cardio:
      case MuscleGroup.fullBody:
        break;
    }
  }

  syn.removeAll(direct);
  return ExerciseSubgroupProfile(
    directSubgroups: direct.toList(growable: false),
    synergistSubgroups: syn.toList(growable: false),
  );
}

/// Equipment required for an exercise, including standard plate/load increment in kg.
enum EquipmentType {
  barbell('Barbell', 2.5),
  dumbbell('Dumbbell', 2.0),
  cable('Cable', 1.25),
  machine('Machine', 2.5),
  bodyweight('Bodyweight', 0.0),
  kettlebell('Kettlebell', 4.0),
  band('Resistance Band', 0.0),
  cardioMachine('Cardio Machine', 0.0);

  const EquipmentType(this.label, this.defaultIncrementKg);
  final String label;
  final double defaultIncrementKg;

  static EquipmentType fromName(String? value) {
    return EquipmentType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => EquipmentType.bodyweight,
    );
  }
}

/// Heavy plate-loaded / lower-body compound machines that load in 5.0 kg steps.
const Set<String> kHeavyPlateLoadedMachineExerciseIds = {
  'ex_leg_press',
  'ex_hack_squat',
  'ex_pendulum_squat',
  'ex_calf_press',
  'ex_t_bar_row',
};

/// Multi-joint lower-body compounds whose primary movers (quads/glutes/adductors)
/// all live under [MuscleGroup.legs], so their [Exercise.secondaryMuscles] is
/// intentionally empty (no bogus isometric core/upper-back synergist credit)
/// while still being classified as multi-joint compounds for 1–2 RIR, fatigue
/// decay, and warm-up planning.
const Set<String> kMultiJointLowerBodyCompoundIds = {
  'ex_barbell_back_squat',
  'ex_leg_press',
  'ex_hack_squat',
  'ex_pendulum_squat',
  'ex_bulgarian_split_squat',
  'ex_goblet_squat',
  'ex_barbell_hip_thrust',
};

/// Single-joint isolation exercises that carry Pelland et al. (2026) synergist
/// secondary muscle credit (e.g. Pec Deck -> Front Delts, Reverse Pec Deck ->
/// Upper Back) while remaining biomechanically single-joint isolations
/// (`0–1 RIR`, lower systemic fatigue, `5%/set` decay).
const Set<String> kSingleJointIsolationWithSynergistIds = {
  'ex_cable_chest_fly',
  'ex_pec_deck_fly',
  'ex_reverse_pec_deck',
  'ex_rear_delt_fly',
  'ex_cable_rear_delt_fly',
  'ex_cable_face_pull',
  'ex_db_shrug',
  'ex_band_pull_apart',
};

bool _matchesCustomHeavyCompoundName(Exercise exercise) {
  if (exercise.primaryMuscle == MuscleGroup.cardio) return false;
  final lower = exercise.name.toLowerCase();
  if (lower.contains('leg extension') ||
      lower.contains('leg curl') ||
      lower.contains('tricep') ||
      lower.contains('calf') ||
      lower.contains('wrist') ||
      lower.contains('curl')) {
    return false;
  }
  return lower.contains('squat') ||
      lower.contains('deadlift') ||
      lower.contains('rdl') ||
      lower.contains('leg press') ||
      lower.contains('split squat') ||
      lower.contains('lunge') ||
      lower.contains('hip thrust') ||
      lower.contains('barbell row') ||
      lower.contains('t-bar row') ||
      lower.contains('overhead barbell') ||
      (lower.contains('overhead press') &&
          exercise.equipment == EquipmentType.barbell &&
          !lower.contains('seated'));
}

/// Returns true when [exercise] is a single-joint isolation movement (0–1 RIR,
/// lower systemic fatigue) rather than a multi-joint compound lift.
bool isSingleJointIsolation(Exercise exercise) {
  if (kMultiJointLowerBodyCompoundIds.contains(exercise.id)) return false;
  if (kSingleJointIsolationWithSynergistIds.contains(exercise.id)) return true;
  if (exercise.isCustom && _matchesCustomHeavyCompoundName(exercise)) {
    return false;
  }
  if (exercise.secondaryMuscles.isEmpty) return true;
  // Multi-muscle barbell presses/pulls (e.g. Close-Grip Barbell Bench Press)
  // are heavy compounds and should use 1–2 RIR rather than 0–1 RIR failure.
  if (exercise.equipment == EquipmentType.barbell) return false;
  return exercise.primaryMuscle == MuscleGroup.biceps ||
      exercise.primaryMuscle == MuscleGroup.triceps ||
      exercise.primaryMuscle == MuscleGroup.core;
}

/// Returns true when [exercise] is a multi-joint compound movement (excluding cardio).
bool isCompoundExercise(Exercise exercise) =>
    exercise.primaryMuscle != MuscleGroup.cardio &&
    !isSingleJointIsolation(exercise);

/// Heavy lower-body or axial-loaded multi-joint compounds that MUST be placed
/// in Block 1 (before isolation work) with >= 150 s rest intervals.
const Set<String> kHeavyLowerOrAxialCompoundIds = {
  'ex_barbell_back_squat',
  'ex_barbell_deadlift',
  'ex_romanian_deadlift',
  'ex_leg_press',
  'ex_hack_squat',
  'ex_pendulum_squat',
  'ex_bulgarian_split_squat',
  'ex_goblet_squat',
  'ex_barbell_hip_thrust',
  'ex_barbell_row',
  'ex_t_bar_row',
  'ex_overhead_barbell_press',
};

/// Returns true when [exercise] is a heavy lower-body or axial compound lift.
bool isHeavyLowerOrAxialCompound(Exercise exercise) {
  if (kHeavyLowerOrAxialCompoundIds.contains(exercise.id)) return true;
  if (_matchesCustomHeavyCompoundName(exercise)) return true;
  if (!isCompoundExercise(exercise)) return false;
  return exercise.primaryMuscle == MuscleGroup.legs;
}

/// Evidence-based rest interval default (in seconds) for [exercise]:
/// - Heavy lower/axial compounds: >= 150 s (180 s for heavy barbell squat/deadlift)
/// - Upper-body compounds: >= 120 s (never sub-2-minute rest on compounds)
/// - Single-joint isolations: 60–75 s.
int recommendedRestSecondsFor(Exercise exercise) {
  if (exercise.id == 'ex_barbell_back_squat' ||
      exercise.id == 'ex_barbell_deadlift') {
    return 180;
  }
  if (isHeavyLowerOrAxialCompound(exercise)) return 150;
  if (isCompoundExercise(exercise)) return 120;
  if (exercise.primaryMuscle == MuscleGroup.core ||
      subgroupsForExercise(exercise)
          .directSubgroups
          .contains(MuscleSubgroup.calves)) {
    return 60;
  }
  return 75;
}

/// Contraindication pattern tags for built-in catalog exercises.
/// Enforced as hard filters before any recommendation or backup is generated.
const Map<String, List<String>> kBuiltInExerciseContraindications = {
  // Deep squat / knee flexion & axial spinal load
  'ex_barbell_back_squat': ['no_deep_squat', 'no_axial_load', 'no_knee_shear'],
  'ex_bulgarian_split_squat': ['no_deep_squat', 'no_knee_shear'],
  'ex_goblet_squat': ['no_deep_squat', 'no_knee_shear'],
  'ex_hack_squat': ['no_deep_squat', 'no_knee_shear', 'no_axial_load'],
  'ex_pendulum_squat': ['no_deep_squat', 'no_knee_shear', 'no_axial_load'],
  'ex_leg_extension': ['no_knee_shear'],
  'ex_single_leg_extension': ['no_knee_shear'],

  // Heavy hip hinge / lumbar shear & axial load
  'ex_barbell_deadlift': ['no_heavy_hinge', 'no_axial_load'],
  'ex_romanian_deadlift': ['no_heavy_hinge', 'no_axial_load'],
  'ex_kettlebell_swing': ['no_heavy_hinge'],
  'ex_barbell_row': ['no_heavy_hinge', 'no_axial_load'],
  'ex_t_bar_row': ['no_heavy_hinge'],
  'ex_standing_calf_raise': ['no_axial_load'],

  // Overhead pressing
  'ex_overhead_barbell_press': ['no_overhead_press', 'no_axial_load'],
  'ex_seated_db_shoulder_press': ['no_overhead_press'],
  'ex_arnold_press': ['no_overhead_press'],
  'ex_machine_shoulder_press': ['no_overhead_press'],

  // Deep shoulder extension / dips
  'ex_weighted_dip': ['no_dip_shoulder_extension'],
};

/// Returns all contraindication pattern tags applicable to [exercise],
/// combining built-in tags, explicit [Exercise.contraindicationTags], and
/// keyword fallbacks for custom exercises.
Set<String> contraindicationsForExercise(Exercise exercise) {
  final tags = <String>{
    ...?kBuiltInExerciseContraindications[exercise.id],
    ...exercise.contraindicationTags,
  };
  if (kBuiltInExerciseContraindications.containsKey(exercise.id)) {
    return tags;
  }
  final lower = exercise.name.toLowerCase();
  if (lower.contains('squat') || lower.contains('lunge')) {
    tags.add('no_deep_squat');
    tags.add('no_knee_shear');
    if (exercise.equipment == EquipmentType.barbell) {
      tags.add('no_axial_load');
    }
  }
  if (lower.contains('leg extension')) {
    tags.add('no_knee_shear');
  }
  if (lower.contains('deadlift') ||
      lower.contains('rdl') ||
      lower.contains('good morning')) {
    tags.add('no_heavy_hinge');
    if (exercise.equipment == EquipmentType.barbell) {
      tags.add('no_axial_load');
    }
  }
  if (lower.contains('overhead press') ||
      lower.contains('shoulder press') ||
      lower.contains('military press') ||
      lower.contains('arnold press')) {
    tags.add('no_overhead_press');
    if (exercise.equipment == EquipmentType.barbell) {
      tags.add('no_axial_load');
    }
  }
  if (lower.contains('dip') && !lower.contains('hip')) {
    tags.add('no_dip_shoulder_extension');
  }
  return tags;
}

/// Hard safety check returning true if [exercise] is blocked by either
/// [excludedExerciseIds] or [excludedPatterns] (normalized via
/// [ContraindicationPattern.fromId] as defense in depth).
bool isExerciseContraindicated(
  Exercise exercise, {
  Iterable<String> excludedPatterns = const [],
  Iterable<String> excludedExerciseIds = const [],
}) {
  final exIds = excludedExerciseIds is Set<String>
      ? excludedExerciseIds
      : excludedExerciseIds.toSet();
  if (exIds.contains(exercise.id)) return true;

  final normalizedPatterns = <String>{
    for (final raw in excludedPatterns)
      ContraindicationPattern.fromId(raw)?.id ?? raw.trim().toLowerCase(),
  };
  if (normalizedPatterns.isEmpty) return false;

  final tags = contraindicationsForExercise(exercise);
  return tags.any(
    (t) => normalizedPatterns.contains(
      ContraindicationPattern.fromId(t)?.id ?? t.trim().toLowerCase(),
    ),
  );
}

/// Biomechanical movement-pattern tags for built-in catalog exercises to
/// prevent same-day redundant joint-angle duplication (e.g., never adding
/// `ex_db_overhead_tricep_ext` on a day with `ex_overhead_cable_extension`).
const Map<String, String> kBuiltInExerciseMovementPatterns = {
  // Chest
  'ex_barbell_bench_press': 'horizontal_press',
  'ex_flat_db_press': 'horizontal_press',
  'ex_machine_chest_press': 'horizontal_press',
  'ex_push_up': 'horizontal_press',
  'ex_incline_db_press': 'incline_press',
  'ex_incline_machine_press': 'incline_press',
  'ex_incline_barbell_bench': 'incline_press',
  'ex_cable_chest_fly': 'chest_fly',
  'ex_pec_deck_fly': 'chest_fly',
  'ex_weighted_dip': 'dip_press',

  // Back
  'ex_barbell_deadlift': 'hip_hinge_deadlift',
  'ex_barbell_row': 'horizontal_row',
  'ex_seated_cable_row': 'horizontal_row',
  'ex_single_arm_db_row': 'horizontal_row',
  'ex_chest_supported_row': 'horizontal_row',
  'ex_t_bar_row': 'horizontal_row',
  'ex_iso_lateral_back_row': 'horizontal_row',
  'ex_pull_up': 'vertical_pull',
  'ex_lat_pulldown': 'vertical_pull',
  'ex_band_pull_apart': 'scapular_retraction',

  // Legs
  'ex_barbell_back_squat': 'quad_squat',
  'ex_goblet_squat': 'quad_squat',
  'ex_hack_squat': 'quad_squat',
  'ex_pendulum_squat': 'quad_squat',
  'ex_leg_press': 'quad_press',
  'ex_bulgarian_split_squat': 'quad_unilateral',
  'ex_leg_extension': 'knee_extension',
  'ex_single_leg_extension': 'knee_extension',
  'ex_romanian_deadlift': 'hip_hinge',
  'ex_kettlebell_swing': 'hip_hinge',
  'ex_back_extension': 'hip_hinge_extension',
  'ex_lying_leg_curl': 'knee_flexion_curl',
  'ex_seated_leg_curl': 'knee_flexion_curl',
  'ex_nordic_hamstring_curl': 'knee_flexion_curl',
  'ex_barbell_hip_thrust': 'hip_thrust',
  'ex_standing_calf_raise': 'calf_straight_knee',
  'ex_calf_press': 'calf_straight_knee',
  'ex_seated_calf_raise': 'calf_bent_knee',
  'ex_hip_abductor_machine': 'hip_abduction',
  'ex_hip_adductor_machine': 'hip_adduction',
  'ex_copenhagen_adduction': 'hip_adduction',

  // Shoulders
  'ex_overhead_barbell_press': 'overhead_press',
  'ex_seated_db_shoulder_press': 'overhead_press',
  'ex_arnold_press': 'overhead_press',
  'ex_machine_shoulder_press': 'overhead_press',
  'ex_db_lateral_raise': 'lateral_raise',
  'ex_cable_lateral_raise': 'lateral_raise',
  'ex_machine_lateral_raise': 'lateral_raise',
  'ex_cable_face_pull': 'rear_delt_fly',
  'ex_rear_delt_fly': 'rear_delt_fly',
  'ex_cable_rear_delt_fly': 'rear_delt_fly',
  'ex_reverse_pec_deck': 'rear_delt_fly',
  'ex_db_shrug': 'trap_shrug',

  // Biceps
  'ex_incline_db_curl': 'bicep_curl_stretched',
  'ex_bayesian_cable_curl': 'bicep_curl_stretched',
  'ex_barbell_curl': 'bicep_curl_mid',
  'ex_ez_bar_curl': 'bicep_curl_mid',
  'ex_cable_curl': 'bicep_curl_mid',
  'ex_preacher_curl': 'bicep_curl_shortened',
  'ex_hammer_curl': 'hammer_curl',
  'ex_incline_hammer_curl': 'hammer_curl',
  'ex_wrist_curl': 'wrist_curl',
  'ex_reverse_wrist_curl': 'wrist_curl',

  // Triceps
  'ex_overhead_cable_extension': 'overhead_tricep_ext',
  'ex_db_overhead_tricep_ext': 'overhead_tricep_ext',
  'ex_cable_tricep_pushdown': 'tricep_pushdown',
  'ex_skull_crusher': 'tricep_lying_ext',
  'ex_close_grip_bench': 'tricep_close_grip_press',

  // Core
  'ex_hanging_leg_raise': 'trunk_flexion',
  'ex_cable_crunch': 'trunk_flexion',
  'ex_ab_wheel_rollout': 'trunk_flexion',
  'ex_plank': 'anti_extension_isometric',
  'ex_russian_twist': 'trunk_rotation',
};

/// Returns the biomechanical movement-pattern profile for [exercise].
String movementPatternForExercise(Exercise exercise) {
  if (exercise.movementPattern != null &&
      exercise.movementPattern!.trim().isNotEmpty) {
    return exercise.movementPattern!.trim();
  }
  final builtIn = kBuiltInExerciseMovementPatterns[exercise.id];
  if (builtIn != null) return builtIn;

  final lower = exercise.name.toLowerCase();
  return switch (exercise.primaryMuscle) {
    MuscleGroup.triceps => lower.contains('overhead') || lower.contains('french')
        ? 'overhead_tricep_ext'
        : lower.contains('pushdown') || lower.contains('pressdown')
            ? 'tricep_pushdown'
            : lower.contains('skull') || lower.contains('lying')
                ? 'tricep_lying_ext'
                : 'tricep_general',
    MuscleGroup.chest => lower.contains('incline')
        ? 'incline_press'
        : lower.contains('fly') || lower.contains('pec deck')
            ? 'chest_fly'
            : lower.contains('dip')
                ? 'dip_press'
                : 'horizontal_press',
    MuscleGroup.back => lower.contains('pulldown') ||
            lower.contains('pull-up') ||
            lower.contains('pull up') ||
            lower.contains('chin')
        ? 'vertical_pull'
        : lower.contains('deadlift')
            ? 'hip_hinge_deadlift'
            : 'horizontal_row',
    MuscleGroup.legs => lower.contains('calf')
        ? (lower.contains('seated') ? 'calf_bent_knee' : 'calf_straight_knee')
        : lower.contains('curl')
            ? 'knee_flexion_curl'
            : lower.contains('extension')
                ? 'knee_extension'
                : lower.contains('rdl') || lower.contains('romanian')
                    ? 'hip_hinge'
                    : lower.contains('leg press')
                        ? 'quad_press'
                        : lower.contains('split') || lower.contains('lunge')
                            ? 'quad_unilateral'
                            : lower.contains('thrust')
                                ? 'hip_thrust'
                                : lower.contains('abduct')
                                    ? 'hip_abduction'
                                    : lower.contains('adduct')
                                        ? 'hip_adduction'
                                        : 'quad_squat',
    MuscleGroup.shoulders => lower.contains('lateral') || lower.contains('side')
        ? 'lateral_raise'
        : lower.contains('rear') ||
                lower.contains('reverse') ||
                lower.contains('face pull')
            ? 'rear_delt_fly'
            : lower.contains('shrug')
                ? 'trap_shrug'
                : 'overhead_press',
    MuscleGroup.biceps => lower.contains('hammer')
        ? 'hammer_curl'
        : lower.contains('wrist')
            ? 'wrist_curl'
            : lower.contains('incline') || lower.contains('bayesian')
                ? 'bicep_curl_stretched'
                : lower.contains('preacher')
                    ? 'bicep_curl_shortened'
                    : 'bicep_curl_mid',
    MuscleGroup.core => lower.contains('plank')
        ? 'anti_extension_isometric'
        : lower.contains('twist') || lower.contains('rotation')
            ? 'trunk_rotation'
            : 'trunk_flexion',
    MuscleGroup.cardio => 'cardio',
    MuscleGroup.fullBody => 'full_body',
  };
}

/// Returns true when [candidate] duplicates the exact same `primaryMuscle` +
/// biomechanical movement pattern of another exercise already scheduled on the
/// same training day (ignoring [excludingExerciseId] during swaps).
bool isBiomechanicallyRedundantOnDay(
  Exercise candidate,
  Iterable<Exercise> dayExercises, {
  String? excludingExerciseId,
}) {
  final candPattern = movementPatternForExercise(candidate);
  for (final existing in dayExercises) {
    if (excludingExerciseId != null && existing.id == excludingExerciseId) {
      continue;
    }
    if (existing.id == candidate.id) return true;
    if (existing.primaryMuscle == candidate.primaryMuscle &&
        movementPatternForExercise(existing) == candPattern) {
      return true;
    }
  }
  return false;
}

/// Physical gym station tags for commercial-gym flow & station grouping.
const Map<String, String> kBuiltInExerciseStationTags = {
  // Leg press sled (shared station for adjacency)
  'ex_leg_press': 'leg_press_sled',
  'ex_calf_press': 'leg_press_sled',

  // Cable stack
  'ex_cable_chest_fly': 'cable_stack',
  'ex_lat_pulldown': 'cable_stack',
  'ex_seated_cable_row': 'cable_stack',
  'ex_cable_lateral_raise': 'cable_stack',
  'ex_cable_face_pull': 'cable_stack',
  'ex_cable_rear_delt_fly': 'cable_stack',
  'ex_cable_curl': 'cable_stack',
  'ex_bayesian_cable_curl': 'cable_stack',
  'ex_cable_tricep_pushdown': 'cable_stack',
  'ex_overhead_cable_extension': 'cable_stack',
  'ex_cable_crunch': 'cable_stack',

  // Incline bench
  'ex_incline_db_press': 'incline_bench',
  'ex_incline_db_curl': 'incline_bench',
  'ex_incline_hammer_curl': 'incline_bench',
  'ex_incline_barbell_bench': 'incline_bench',

  // Squat / barbell rack
  'ex_barbell_bench_press': 'rack',
  'ex_barbell_back_squat': 'rack',
  'ex_barbell_deadlift': 'rack',
  'ex_romanian_deadlift': 'rack',
  'ex_barbell_row': 'rack',
  'ex_overhead_barbell_press': 'rack',
  'ex_close_grip_bench': 'rack',
  'ex_barbell_hip_thrust': 'rack',

  // Pull-up / dip tower
  'ex_pull_up': 'pullup_dip',
  'ex_weighted_dip': 'pullup_dip',
  'ex_hanging_leg_raise': 'pullup_dip',

  // Free-weight arm isolations (explicitly NOT squat rack)
  'ex_barbell_curl': 'free_weights',
  'ex_ez_bar_curl': 'free_weights',
  'ex_skull_crusher': 'free_weights',
  'ex_wrist_curl': 'free_weights',
  'ex_reverse_wrist_curl': 'free_weights',
};

/// Genuine shared physical gym stations eligible for station-grouping bonuses
/// and adjacency placement (excludes generic catch-alls like `machine` or
/// `free_weights`, which span distinct pieces of equipment).
const Set<String> kSharedPhysicalStations = {
  'leg_press_sled',
  'cable_stack',
  'incline_bench',
  'rack',
  'pullup_dip',
};

/// Adjacency locks: key exercise should immediately follow value exercise
/// when both are scheduled on the same day (e.g. `ex_calf_press` right after
/// `ex_leg_press` on the same 45° sled).
const Map<String, String> kAdjacentAfterExercise = {
  'ex_calf_press': 'ex_leg_press',
};

/// Returns the gym station tag for [exercise] (`leg_press_sled`, `cable_stack`,
/// `incline_bench`, `rack`, `pullup_dip`, `machine`, or `free_weights`).
String stationTagForExercise(Exercise exercise) {
  if (exercise.stationTag != null && exercise.stationTag!.trim().isNotEmpty) {
    return exercise.stationTag!.trim();
  }
  final builtIn = kBuiltInExerciseStationTags[exercise.id];
  if (builtIn != null) return builtIn;
  return switch (exercise.equipment) {
    EquipmentType.cable => 'cable_stack',
    EquipmentType.machine => 'machine',
    EquipmentType.barbell =>
      isCompoundExercise(exercise) ? 'rack' : 'free_weights',
    EquipmentType.dumbbell ||
    EquipmentType.kettlebell ||
    EquipmentType.bodyweight ||
    EquipmentType.band =>
      'free_weights',
    EquipmentType.cardioMachine => 'cardio',
  };
}

/// Biomechanical joint/tissue loading tier for an [Exercise] on a [BodyRegion].
enum JointStressLevel {
  low('Low'),
  moderate('Moderate'),
  high('High');

  const JointStressLevel(this.label);
  final String label;
}

/// Biomechanically verified joint-stress profiles for all 77 built-in catalog
/// exercises across all 8 [BodyRegion]s. Omitted regions carry zero/minimal stress.
const Map<String, Map<BodyRegion, JointStressLevel>>
    kBuiltInExerciseJointStress = {
  // Chest (10)
  'ex_barbell_bench_press': {
    BodyRegion.shoulder: JointStressLevel.high,
    BodyRegion.wrist: JointStressLevel.high,
    BodyRegion.elbow: JointStressLevel.moderate,
  },
  'ex_incline_db_press': {
    BodyRegion.shoulder: JointStressLevel.high,
    BodyRegion.wrist: JointStressLevel.moderate,
    BodyRegion.elbow: JointStressLevel.moderate,
  },
  'ex_flat_db_press': {
    BodyRegion.shoulder: JointStressLevel.moderate,
    BodyRegion.wrist: JointStressLevel.moderate,
    BodyRegion.elbow: JointStressLevel.moderate,
  },
  'ex_cable_chest_fly': {
    BodyRegion.shoulder: JointStressLevel.moderate,
    BodyRegion.elbow: JointStressLevel.low,
    BodyRegion.wrist: JointStressLevel.low,
  },
  'ex_machine_chest_press': {
    BodyRegion.shoulder: JointStressLevel.moderate,
    BodyRegion.elbow: JointStressLevel.low,
    BodyRegion.wrist: JointStressLevel.low,
  },
  'ex_pec_deck_fly': {
    BodyRegion.shoulder: JointStressLevel.moderate,
    BodyRegion.elbow: JointStressLevel.low,
  },
  'ex_weighted_dip': {
    BodyRegion.shoulder: JointStressLevel.high,
    BodyRegion.elbow: JointStressLevel.high,
    BodyRegion.wrist: JointStressLevel.moderate,
  },
  'ex_push_up': {
    BodyRegion.wrist: JointStressLevel.high,
    BodyRegion.shoulder: JointStressLevel.moderate,
    BodyRegion.elbow: JointStressLevel.low,
  },
  'ex_incline_machine_press': {
    BodyRegion.shoulder: JointStressLevel.moderate,
    BodyRegion.elbow: JointStressLevel.low,
    BodyRegion.wrist: JointStressLevel.low,
  },
  'ex_incline_barbell_bench': {
    BodyRegion.shoulder: JointStressLevel.high,
    BodyRegion.wrist: JointStressLevel.high,
    BodyRegion.elbow: JointStressLevel.moderate,
  },

  // Back (10)
  'ex_barbell_deadlift': {
    BodyRegion.lowerBack: JointStressLevel.high,
    BodyRegion.hip: JointStressLevel.high,
    BodyRegion.knee: JointStressLevel.moderate,
    BodyRegion.wrist: JointStressLevel.moderate,
    BodyRegion.neckUpperBack: JointStressLevel.moderate,
  },
  'ex_barbell_row': {
    BodyRegion.lowerBack: JointStressLevel.high,
    BodyRegion.hip: JointStressLevel.moderate,
    BodyRegion.wrist: JointStressLevel.moderate,
    BodyRegion.elbow: JointStressLevel.moderate,
  },
  'ex_pull_up': {
    BodyRegion.shoulder: JointStressLevel.moderate,
    BodyRegion.elbow: JointStressLevel.moderate,
    BodyRegion.wrist: JointStressLevel.moderate,
  },
  'ex_lat_pulldown': {
    BodyRegion.shoulder: JointStressLevel.moderate,
    BodyRegion.elbow: JointStressLevel.low,
    BodyRegion.wrist: JointStressLevel.low,
  },
  'ex_seated_cable_row': {
    BodyRegion.lowerBack: JointStressLevel.low,
    BodyRegion.elbow: JointStressLevel.low,
    BodyRegion.wrist: JointStressLevel.low,
  },
  'ex_single_arm_db_row': {
    BodyRegion.lowerBack: JointStressLevel.low,
    BodyRegion.elbow: JointStressLevel.low,
    BodyRegion.wrist: JointStressLevel.low,
  },
  'ex_chest_supported_row': {
    BodyRegion.elbow: JointStressLevel.low,
    BodyRegion.wrist: JointStressLevel.low,
  },
  'ex_band_pull_apart': {
    BodyRegion.shoulder: JointStressLevel.low,
  },
  'ex_t_bar_row': {
    BodyRegion.lowerBack: JointStressLevel.high,
    BodyRegion.hip: JointStressLevel.moderate,
    BodyRegion.elbow: JointStressLevel.moderate,
  },
  'ex_iso_lateral_back_row': {
    BodyRegion.elbow: JointStressLevel.low,
    BodyRegion.wrist: JointStressLevel.low,
  },

  // Legs (21)
  'ex_barbell_back_squat': {
    BodyRegion.knee: JointStressLevel.high,
    BodyRegion.hip: JointStressLevel.high,
    BodyRegion.lowerBack: JointStressLevel.high,
    BodyRegion.ankle: JointStressLevel.moderate,
    BodyRegion.shoulder: JointStressLevel.moderate,
    BodyRegion.wrist: JointStressLevel.moderate,
    BodyRegion.neckUpperBack: JointStressLevel.moderate,
  },
  'ex_romanian_deadlift': {
    BodyRegion.lowerBack: JointStressLevel.high,
    BodyRegion.hip: JointStressLevel.high,
    BodyRegion.wrist: JointStressLevel.moderate,
  },
  'ex_leg_press': {
    BodyRegion.knee: JointStressLevel.high,
    BodyRegion.hip: JointStressLevel.high,
    BodyRegion.lowerBack: JointStressLevel.low,
    BodyRegion.ankle: JointStressLevel.moderate,
  },
  'ex_bulgarian_split_squat': {
    BodyRegion.knee: JointStressLevel.high,
    BodyRegion.hip: JointStressLevel.high,
    BodyRegion.ankle: JointStressLevel.moderate,
    BodyRegion.lowerBack: JointStressLevel.low,
  },
  'ex_goblet_squat': {
    BodyRegion.knee: JointStressLevel.high,
    BodyRegion.hip: JointStressLevel.high,
    BodyRegion.ankle: JointStressLevel.moderate,
    BodyRegion.wrist: JointStressLevel.moderate,
  },
  'ex_leg_extension': {
    BodyRegion.knee: JointStressLevel.high,
  },
  'ex_lying_leg_curl': {
    BodyRegion.knee: JointStressLevel.low,
    BodyRegion.lowerBack: JointStressLevel.low,
  },
  'ex_standing_calf_raise': {
    BodyRegion.ankle: JointStressLevel.high,
    BodyRegion.lowerBack: JointStressLevel.moderate,
    BodyRegion.neckUpperBack: JointStressLevel.moderate,
  },
  'ex_kettlebell_swing': {
    BodyRegion.lowerBack: JointStressLevel.high,
    BodyRegion.hip: JointStressLevel.high,
    BodyRegion.wrist: JointStressLevel.moderate,
  },
  'ex_hack_squat': {
    BodyRegion.knee: JointStressLevel.high,
    BodyRegion.hip: JointStressLevel.high,
    BodyRegion.ankle: JointStressLevel.moderate,
    BodyRegion.lowerBack: JointStressLevel.moderate,
  },
  'ex_single_leg_extension': {
    BodyRegion.knee: JointStressLevel.high,
  },
  'ex_seated_calf_raise': {
    BodyRegion.ankle: JointStressLevel.high,
    BodyRegion.knee: JointStressLevel.low,
  },
  'ex_calf_press': {
    BodyRegion.ankle: JointStressLevel.high,
  },
  'ex_back_extension': {
    BodyRegion.lowerBack: JointStressLevel.high,
    BodyRegion.hip: JointStressLevel.moderate,
  },
  'ex_hip_abductor_machine': {
    BodyRegion.hip: JointStressLevel.moderate,
  },
  'ex_hip_adductor_machine': {
    BodyRegion.hip: JointStressLevel.high,
  },
  'ex_seated_leg_curl': {
    BodyRegion.knee: JointStressLevel.low,
  },
  'ex_pendulum_squat': {
    BodyRegion.knee: JointStressLevel.high,
    BodyRegion.hip: JointStressLevel.high,
    BodyRegion.ankle: JointStressLevel.moderate,
    BodyRegion.lowerBack: JointStressLevel.moderate,
  },
  'ex_barbell_hip_thrust': {
    BodyRegion.hip: JointStressLevel.high,
    BodyRegion.lowerBack: JointStressLevel.moderate,
    BodyRegion.knee: JointStressLevel.low,
  },
  'ex_nordic_hamstring_curl': {
    BodyRegion.knee: JointStressLevel.moderate,
  },
  'ex_copenhagen_adduction': {
    BodyRegion.hip: JointStressLevel.high,
    BodyRegion.knee: JointStressLevel.moderate,
  },

  // Shoulders (12)
  'ex_overhead_barbell_press': {
    BodyRegion.shoulder: JointStressLevel.high,
    BodyRegion.wrist: JointStressLevel.high,
    BodyRegion.lowerBack: JointStressLevel.high,
    BodyRegion.elbow: JointStressLevel.moderate,
    BodyRegion.neckUpperBack: JointStressLevel.moderate,
  },
  'ex_seated_db_shoulder_press': {
    BodyRegion.shoulder: JointStressLevel.high,
    BodyRegion.wrist: JointStressLevel.moderate,
    BodyRegion.elbow: JointStressLevel.moderate,
    BodyRegion.lowerBack: JointStressLevel.low,
  },
  'ex_db_lateral_raise': {
    BodyRegion.shoulder: JointStressLevel.low,
    BodyRegion.wrist: JointStressLevel.low,
  },
  'ex_cable_lateral_raise': {
    BodyRegion.shoulder: JointStressLevel.low,
  },
  'ex_cable_face_pull': {
    BodyRegion.shoulder: JointStressLevel.low,
    BodyRegion.neckUpperBack: JointStressLevel.low,
  },
  'ex_rear_delt_fly': {
    BodyRegion.shoulder: JointStressLevel.low,
  },
  'ex_cable_rear_delt_fly': {
    BodyRegion.shoulder: JointStressLevel.low,
  },
  'ex_arnold_press': {
    BodyRegion.shoulder: JointStressLevel.high,
    BodyRegion.wrist: JointStressLevel.moderate,
    BodyRegion.elbow: JointStressLevel.moderate,
  },
  'ex_db_shrug': {
    BodyRegion.neckUpperBack: JointStressLevel.high,
    BodyRegion.wrist: JointStressLevel.moderate,
  },
  'ex_machine_shoulder_press': {
    BodyRegion.shoulder: JointStressLevel.high,
    BodyRegion.elbow: JointStressLevel.low,
    BodyRegion.wrist: JointStressLevel.low,
  },
  'ex_machine_lateral_raise': {
    BodyRegion.shoulder: JointStressLevel.low,
  },
  'ex_reverse_pec_deck': {
    BodyRegion.shoulder: JointStressLevel.low,
  },

  // Biceps (10)
  'ex_barbell_curl': {
    BodyRegion.wrist: JointStressLevel.high,
    BodyRegion.elbow: JointStressLevel.moderate,
    BodyRegion.lowerBack: JointStressLevel.low,
  },
  'ex_incline_db_curl': {
    BodyRegion.elbow: JointStressLevel.moderate,
    BodyRegion.shoulder: JointStressLevel.moderate,
    BodyRegion.wrist: JointStressLevel.moderate,
  },
  'ex_hammer_curl': {
    BodyRegion.elbow: JointStressLevel.moderate,
    BodyRegion.wrist: JointStressLevel.low,
  },
  'ex_cable_curl': {
    BodyRegion.elbow: JointStressLevel.low,
    BodyRegion.wrist: JointStressLevel.low,
  },
  'ex_preacher_curl': {
    BodyRegion.elbow: JointStressLevel.high,
    BodyRegion.wrist: JointStressLevel.moderate,
  },
  'ex_incline_hammer_curl': {
    BodyRegion.elbow: JointStressLevel.moderate,
    BodyRegion.shoulder: JointStressLevel.low,
    BodyRegion.wrist: JointStressLevel.low,
  },
  'ex_bayesian_cable_curl': {
    BodyRegion.elbow: JointStressLevel.moderate,
    BodyRegion.shoulder: JointStressLevel.moderate,
    BodyRegion.wrist: JointStressLevel.low,
  },
  'ex_ez_bar_curl': {
    BodyRegion.elbow: JointStressLevel.moderate,
    BodyRegion.wrist: JointStressLevel.moderate,
  },
  'ex_wrist_curl': {
    BodyRegion.wrist: JointStressLevel.high,
    BodyRegion.elbow: JointStressLevel.low,
  },
  'ex_reverse_wrist_curl': {
    BodyRegion.wrist: JointStressLevel.high,
    BodyRegion.elbow: JointStressLevel.moderate,
  },

  // Triceps (5)
  'ex_cable_tricep_pushdown': {
    BodyRegion.elbow: JointStressLevel.moderate,
    BodyRegion.wrist: JointStressLevel.low,
  },
  'ex_overhead_cable_extension': {
    BodyRegion.elbow: JointStressLevel.moderate,
    BodyRegion.shoulder: JointStressLevel.moderate,
    BodyRegion.wrist: JointStressLevel.low,
  },
  'ex_skull_crusher': {
    BodyRegion.elbow: JointStressLevel.high,
    BodyRegion.wrist: JointStressLevel.high,
    BodyRegion.shoulder: JointStressLevel.moderate,
  },
  'ex_close_grip_bench': {
    BodyRegion.wrist: JointStressLevel.high,
    BodyRegion.elbow: JointStressLevel.high,
    BodyRegion.shoulder: JointStressLevel.moderate,
  },
  'ex_db_overhead_tricep_ext': {
    BodyRegion.elbow: JointStressLevel.high,
    BodyRegion.shoulder: JointStressLevel.moderate,
    BodyRegion.wrist: JointStressLevel.moderate,
  },

  // Core (5)
  'ex_hanging_leg_raise': {
    BodyRegion.hip: JointStressLevel.moderate,
    BodyRegion.shoulder: JointStressLevel.moderate,
    BodyRegion.wrist: JointStressLevel.moderate,
    BodyRegion.lowerBack: JointStressLevel.low,
  },
  'ex_cable_crunch': {
    BodyRegion.lowerBack: JointStressLevel.low,
    BodyRegion.neckUpperBack: JointStressLevel.low,
  },
  'ex_ab_wheel_rollout': {
    BodyRegion.lowerBack: JointStressLevel.moderate,
    BodyRegion.shoulder: JointStressLevel.moderate,
    BodyRegion.wrist: JointStressLevel.moderate,
  },
  'ex_plank': {
    BodyRegion.lowerBack: JointStressLevel.low,
    BodyRegion.shoulder: JointStressLevel.low,
  },
  'ex_russian_twist': {
    BodyRegion.lowerBack: JointStressLevel.moderate,
    BodyRegion.hip: JointStressLevel.low,
  },

  // Cardio (4)
  'ex_incline_treadmill_walk': {
    BodyRegion.ankle: JointStressLevel.low,
    BodyRegion.knee: JointStressLevel.low,
  },
  'ex_rowing_ergometer': {
    BodyRegion.lowerBack: JointStressLevel.low,
    BodyRegion.knee: JointStressLevel.low,
  },
  'ex_stationary_bike': {
    BodyRegion.knee: JointStressLevel.low,
  },
  'ex_jump_rope': {
    BodyRegion.ankle: JointStressLevel.high,
    BodyRegion.knee: JointStressLevel.moderate,
  },
};

/// Returns the anatomical joint-stress map for [exercise], using the verified
/// built-in table for catalog exercises and intelligent biomechanical inference
/// for custom / FitNotes-imported exercises.
Map<BodyRegion, JointStressLevel> jointStressForExercise(Exercise exercise) {
  final builtIn = kBuiltInExerciseJointStress[exercise.id];
  if (builtIn != null) return builtIn;

  final out = <BodyRegion, JointStressLevel>{};
  final lower = exercise.name.toLowerCase();

  void bump(BodyRegion region, JointStressLevel level) {
    final existing = out[region];
    if (existing == null || level.index > existing.index) {
      out[region] = level;
    }
  }

  if (lower.contains('squat') || lower.contains('lunge')) {
    bump(BodyRegion.knee, JointStressLevel.high);
    bump(BodyRegion.hip, JointStressLevel.high);
    bump(BodyRegion.ankle, JointStressLevel.moderate);
    if (exercise.equipment == EquipmentType.barbell) {
      bump(BodyRegion.lowerBack, JointStressLevel.high);
      bump(BodyRegion.wrist, JointStressLevel.moderate);
    }
  } else if (lower.contains('deadlift') ||
      lower.contains('rdl') ||
      lower.contains('good morning')) {
    bump(BodyRegion.lowerBack, JointStressLevel.high);
    bump(BodyRegion.hip, JointStressLevel.high);
    if (exercise.equipment == EquipmentType.barbell) {
      bump(BodyRegion.wrist, JointStressLevel.moderate);
    }
  } else if (lower.contains('leg press')) {
    bump(BodyRegion.knee, JointStressLevel.high);
    bump(BodyRegion.hip, JointStressLevel.high);
    bump(BodyRegion.ankle, JointStressLevel.moderate);
  } else if (lower.contains('leg extension')) {
    bump(BodyRegion.knee, JointStressLevel.high);
  } else if (lower.contains('calf')) {
    bump(BodyRegion.ankle, JointStressLevel.high);
  } else if (lower.contains('hip thrust') || lower.contains('adduct')) {
    bump(BodyRegion.hip, JointStressLevel.high);
  } else if (lower.contains('dip') && !lower.contains('hip')) {
    bump(BodyRegion.shoulder, JointStressLevel.high);
    bump(BodyRegion.elbow, JointStressLevel.high);
    bump(BodyRegion.wrist, JointStressLevel.moderate);
  } else if ((lower.contains('overhead') &&
          !lower.contains('tricep') &&
          !lower.contains('extension')) ||
      lower.contains('shoulder press')) {
    bump(BodyRegion.shoulder, JointStressLevel.high);
    bump(BodyRegion.elbow, JointStressLevel.moderate);
    bump(
      BodyRegion.wrist,
      exercise.equipment == EquipmentType.barbell
          ? JointStressLevel.high
          : JointStressLevel.moderate,
    );
    if (exercise.equipment == EquipmentType.barbell) {
      bump(BodyRegion.lowerBack, JointStressLevel.high);
    }
  } else if (lower.contains('bench') ||
      (lower.contains('press') && exercise.primaryMuscle == MuscleGroup.chest)) {
    bump(
      BodyRegion.shoulder,
      exercise.equipment == EquipmentType.machine
          ? JointStressLevel.moderate
          : JointStressLevel.high,
    );
    bump(
      BodyRegion.wrist,
      exercise.equipment == EquipmentType.barbell
          ? JointStressLevel.high
          : exercise.equipment == EquipmentType.machine
              ? JointStressLevel.low
              : JointStressLevel.moderate,
    );
    bump(
      BodyRegion.elbow,
      exercise.equipment == EquipmentType.machine
          ? JointStressLevel.low
          : JointStressLevel.moderate,
    );
  } else if (lower.contains('skull') || lower.contains('tricep')) {
    bump(
      BodyRegion.elbow,
      lower.contains('skull') || exercise.equipment == EquipmentType.barbell
          ? JointStressLevel.high
          : JointStressLevel.moderate,
    );
    if (lower.contains('skull') || exercise.equipment == EquipmentType.barbell) {
      bump(BodyRegion.wrist, JointStressLevel.high);
    }
  } else if (lower.contains('curl')) {
    if (exercise.primaryMuscle == MuscleGroup.legs) {
      bump(BodyRegion.knee, JointStressLevel.low);
    } else {
      bump(
        BodyRegion.elbow,
        lower.contains('preacher')
            ? JointStressLevel.high
            : JointStressLevel.moderate,
      );
      bump(
        BodyRegion.wrist,
        exercise.equipment == EquipmentType.barbell || lower.contains('wrist')
            ? JointStressLevel.high
            : JointStressLevel.low,
      );
    }
  } else if (lower.contains('row')) {
    if (lower.contains('chest supported') ||
        lower.contains('chest-supported') ||
        exercise.equipment == EquipmentType.machine) {
      bump(BodyRegion.elbow, JointStressLevel.low);
      bump(BodyRegion.wrist, JointStressLevel.low);
    } else if (exercise.equipment == EquipmentType.barbell ||
        lower.contains('t-bar')) {
      bump(BodyRegion.lowerBack, JointStressLevel.high);
      bump(BodyRegion.hip, JointStressLevel.moderate);
      bump(BodyRegion.wrist, JointStressLevel.moderate);
    } else {
      bump(BodyRegion.lowerBack, JointStressLevel.low);
      bump(BodyRegion.elbow, JointStressLevel.low);
    }
  } else if (lower.contains('shrug')) {
    bump(BodyRegion.neckUpperBack, JointStressLevel.high);
  } else if (exercise.primaryMuscle == MuscleGroup.shoulders) {
    bump(BodyRegion.shoulder, JointStressLevel.low);
  } else if (exercise.primaryMuscle == MuscleGroup.core) {
    bump(BodyRegion.lowerBack, JointStressLevel.low);
  }

  return out;
}

/// Heavy compound cable stations that load in 2.5 kg steps (vs 1.25 kg
/// isolation cables).
const Set<String> kHeavyCompoundCableExerciseIds = {
  'ex_lat_pulldown',
  'ex_seated_cable_row',
  'ex_cable_crunch',
  'ex_cable_chest_fly',
};

/// Returns the realistic commercial-gym weight increment (in kg) for
/// [exercise], optionally conditioned on [referenceWeightKg] (e.g. commercial
/// dumbbell racks step by 2.0 kg below 10 kg and 2.5 kg at or above 10 kg;
/// weighted dips step by 2.5 kg when external load is added).
double weightIncrementKgFor(
  Exercise exercise, {
  double? referenceWeightKg,
}) {
  if (kHeavyPlateLoadedMachineExerciseIds.contains(exercise.id)) {
    return 5.0;
  }
  if (exercise.id == 'ex_weighted_dip') {
    final hasAddedLoad = referenceWeightKg != null &&
        referenceWeightKg.isFinite &&
        referenceWeightKg > 0;
    return (!exercise.isBodyweight || hasAddedLoad) ? 2.5 : 0.0;
  }
  if (exercise.isBodyweight) {
    return 0.0;
  }

  return switch (exercise.equipment) {
    EquipmentType.barbell => 2.5,
    EquipmentType.dumbbell => (referenceWeightKg != null &&
            referenceWeightKg.isFinite &&
            referenceWeightKg >= 10.0)
        ? 2.5
        : 2.0,
    EquipmentType.cable => (kHeavyCompoundCableExerciseIds.contains(exercise.id) ||
            exercise.primaryMuscle == MuscleGroup.back ||
            exercise.primaryMuscle == MuscleGroup.chest ||
            exercise.primaryMuscle == MuscleGroup.legs ||
            exercise.primaryMuscle == MuscleGroup.core)
        ? 2.5
        : 1.25,
    EquipmentType.machine => 2.5,
    EquipmentType.kettlebell => 4.0,
    EquipmentType.bodyweight ||
    EquipmentType.band ||
    EquipmentType.cardioMachine =>
      0.0,
  };
}

/// Strictly validates a YouTube 11-character video ID to prevent URL/XSS injection.
final RegExp _youtubeIdRegex = RegExp(r'^[A-Za-z0-9_-]{11}$');

bool isValidYoutubeVideoId(String? id) {
  if (id == null || id.isEmpty) return false;
  return _youtubeIdRegex.hasMatch(id);
}

/// Extracts and validates an 11-character YouTube video ID from a raw ID or safe YouTube URL.
/// Returns null if the input is not a valid YouTube ID or trusted YouTube URL.
String? sanitizeYoutubeVideoId(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (isValidYoutubeVideoId(trimmed)) return trimmed;

  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme) return null;
  if (uri.scheme != 'https' && uri.scheme != 'http') return null;

  final host = uri.host.toLowerCase();
  String? candidate;
  if (host == 'youtu.be') {
    if (uri.pathSegments.isNotEmpty) {
      candidate = uri.pathSegments.first;
    }
  } else if (host == 'youtube.com' ||
      host == 'www.youtube.com' ||
      host == 'm.youtube.com' ||
      host == 'www.youtube-nocookie.com' ||
      host == 'youtube-nocookie.com') {
    if (uri.path == '/watch') {
      candidate = uri.queryParameters['v'];
    } else if (uri.pathSegments.length >= 2 &&
        (uri.pathSegments[0] == 'embed' || uri.pathSegments[0] == 'shorts')) {
      candidate = uri.pathSegments[1];
    }
  }

  return isValidYoutubeVideoId(candidate) ? candidate : null;
}

/// Returns a privacy-enhanced embed URL only when [videoId] is strictly valid.
String? safeYoutubeEmbedUrl(String? videoId) {
  if (!isValidYoutubeVideoId(videoId)) return null;
  return 'https://www.youtube-nocookie.com/embed/$videoId?rel=0&modestbranding=1';
}

/// Returns a standard YouTube watch URL only when [videoId] is strictly valid.
String? safeYoutubeWatchUrl(String? videoId) {
  if (!isValidYoutubeVideoId(videoId)) return null;
  return 'https://www.youtube.com/watch?v=$videoId';
}

@immutable
class Exercise {
  Exercise({
    required this.id,
    required this.name,
    required this.primaryMuscle,
    this.secondaryMuscles = const [],
    required this.equipment,
    this.instructions = const [],
    this.formCues = const [],
    String? youtubeVideoId,
    this.isCustom = false,
    this.defaultRepRangeMin = 8,
    this.defaultRepRangeMax = 12,
    this.isUnilateral = false,
    this.isBodyweight = false,
    this.contraindicationTags = const [],
    this.movementPattern,
    this.stationTag,
  }) : youtubeVideoId = isValidYoutubeVideoId(youtubeVideoId)
            ? youtubeVideoId
            : null;

  final String id;
  final String name;
  final MuscleGroup primaryMuscle;
  final List<MuscleGroup> secondaryMuscles;
  final EquipmentType equipment;
  final List<String> instructions;
  final List<String> formCues;
  final String? youtubeVideoId;
  final bool isCustom;
  final int defaultRepRangeMin;
  final int defaultRepRangeMax;
  final bool isUnilateral;
  final bool isBodyweight;
  final List<String> contraindicationTags;
  final String? movementPattern;
  final String? stationTag;

  String? get embedUrl => safeYoutubeEmbedUrl(youtubeVideoId);
  String? get watchUrl => safeYoutubeWatchUrl(youtubeVideoId);

  double get weightIncrementKg => weightIncrementKgFor(this);

  double weightIncrementKgAt(double? referenceWeightKg) =>
      weightIncrementKgFor(this, referenceWeightKg: referenceWeightKg);

  Exercise copyWith({
    String? id,
    String? name,
    MuscleGroup? primaryMuscle,
    List<MuscleGroup>? secondaryMuscles,
    EquipmentType? equipment,
    List<String>? instructions,
    List<String>? formCues,
    String? youtubeVideoId,
    bool clearYoutubeVideoId = false,
    bool? isCustom,
    int? defaultRepRangeMin,
    int? defaultRepRangeMax,
    bool? isUnilateral,
    bool? isBodyweight,
    List<String>? contraindicationTags,
    String? movementPattern,
    String? stationTag,
  }) {
    return Exercise(
      id: id ?? this.id,
      name: name ?? this.name,
      primaryMuscle: primaryMuscle ?? this.primaryMuscle,
      secondaryMuscles: secondaryMuscles ?? this.secondaryMuscles,
      equipment: equipment ?? this.equipment,
      instructions: instructions ?? this.instructions,
      formCues: formCues ?? this.formCues,
      youtubeVideoId: clearYoutubeVideoId
          ? null
          : (youtubeVideoId ?? this.youtubeVideoId),
      isCustom: isCustom ?? this.isCustom,
      defaultRepRangeMin: defaultRepRangeMin ?? this.defaultRepRangeMin,
      defaultRepRangeMax: defaultRepRangeMax ?? this.defaultRepRangeMax,
      isUnilateral: isUnilateral ?? this.isUnilateral,
      isBodyweight: isBodyweight ?? this.isBodyweight,
      contraindicationTags: contraindicationTags ?? this.contraindicationTags,
      movementPattern: movementPattern ?? this.movementPattern,
      stationTag: stationTag ?? this.stationTag,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'primaryMuscle': primaryMuscle.name,
        'secondaryMuscles': secondaryMuscles.map((m) => m.name).toList(),
        'equipment': equipment.name,
        'instructions': instructions,
        'formCues': formCues,
        'youtubeVideoId': youtubeVideoId,
        'isCustom': isCustom,
        'defaultRepRangeMin': defaultRepRangeMin,
        'defaultRepRangeMax': defaultRepRangeMax,
        'isUnilateral': isUnilateral,
        'isBodyweight': isBodyweight,
        if (contraindicationTags.isNotEmpty)
          'contraindicationTags': contraindicationTags,
        if (movementPattern != null) 'movementPattern': movementPattern,
        if (stationTag != null) 'stationTag': stationTag,
      };

  factory Exercise.fromJson(Map<String, dynamic> json) {
    final minReps = (json['defaultRepRangeMin'] as num?)?.toInt() ?? 8;
    final maxReps = (json['defaultRepRangeMax'] as num?)?.toInt() ?? 12;
    return Exercise(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Unnamed Exercise',
      primaryMuscle: MuscleGroup.fromName(json['primaryMuscle'] as String?),
      secondaryMuscles: (json['secondaryMuscles'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .map(MuscleGroup.fromName)
          .toList(),
      equipment: EquipmentType.fromName(json['equipment'] as String?),
      instructions: (json['instructions'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList(),
      formCues: (json['formCues'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList(),
      youtubeVideoId: sanitizeYoutubeVideoId(json['youtubeVideoId'] as String?),
      isCustom: json['isCustom'] == true,
      defaultRepRangeMin: minReps.clamp(1, 50),
      defaultRepRangeMax: maxReps.clamp(minReps.clamp(1, 50), 50),
      isUnilateral: json['isUnilateral'] == true,
      isBodyweight: json['isBodyweight'] == true,
      contraindicationTags:
          (json['contraindicationTags'] as List<dynamic>? ?? const [])
              .whereType<String>()
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList(),
      movementPattern: json['movementPattern'] as String?,
      stationTag: json['stationTag'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Exercise && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}

import 'package:flutter/foundation.dart';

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

/// Returns true when [exercise] is a single-joint isolation movement (0–1 RIR,
/// lower systemic fatigue) rather than a multi-joint compound lift.
bool isSingleJointIsolation(Exercise exercise) {
  if (kMultiJointLowerBodyCompoundIds.contains(exercise.id)) return false;
  if (kSingleJointIsolationWithSynergistIds.contains(exercise.id)) return true;
  if (exercise.secondaryMuscles.isEmpty) return true;
  // Multi-muscle barbell presses/pulls (e.g. Close-Grip Barbell Bench Press)
  // are heavy compounds and should use 1–2 RIR rather than 0–1 RIR failure.
  if (exercise.equipment == EquipmentType.barbell) return false;
  return exercise.primaryMuscle == MuscleGroup.biceps ||
      exercise.primaryMuscle == MuscleGroup.triceps ||
      exercise.primaryMuscle == MuscleGroup.core;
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
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Exercise && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}

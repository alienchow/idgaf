import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../models/body_metrics.dart';
import '../models/exercise.dart';
import '../models/routine.dart';
import '../models/user_profile.dart';
import '../models/workout.dart';
import 'injury_load_engine.dart';
import 'progression_engine.dart';

/// Canonical training phase for evidence-based volume, load-retention, and
/// nutrition phasing calculations.
enum TrainingPhaseType {
  cut('Cut Phase'),
  maintain('Maintain / Recomp'),
  bulk('Lean Bulk');

  const TrainingPhaseType(this.label);
  final String label;

  /// Parses free-text or enum phase strings stored in app settings
  /// (e.g. `'Cut Phase'`, `'Lean Bulk'`, `'Maintenance'`, `'bulk'`).
  static TrainingPhaseType parse(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    if (normalized.contains('cut') ||
        normalized.contains('deficit') ||
        normalized.contains('fat loss') ||
        normalized.contains('diet')) {
      return TrainingPhaseType.cut;
    }
    if (normalized.contains('bulk') ||
        normalized.contains('surplus') ||
        normalized.contains('gain') ||
        normalized.contains('mass')) {
      return TrainingPhaseType.bulk;
    }
    return TrainingPhaseType.maintain;
  }
}

/// Weekly fractional-set volume classification per Pelland et al. (2026)
/// *Sports Medicine* and Baz-Valle et al. (2022).
enum VolumeZone {
  belowMed('Under-dosed'),
  building('Building'),
  optimal('Optimal Hypertrophy'),
  highVolume('High Volume'),
  diminishingReturns('Diminishing Returns');

  const VolumeZone(this.label);
  final String label;
}

/// Per-subgroup priority mode controlling Coach AI volume targets and gap alerts.
enum SubgroupPriorityMode {
  priority('Priority'),
  balanced('Balanced'),
  maintenance('Maintenance'),
  ignore('Ignore');

  const SubgroupPriorityMode(this.label);
  final String label;

  static SubgroupPriorityMode fromState({
    required bool isIgnored,
    required double biasMultiplier,
  }) {
    if (isIgnored) return SubgroupPriorityMode.ignore;
    if (biasMultiplier >= 1.10) return SubgroupPriorityMode.priority;
    if (biasMultiplier <= 0.90) return SubgroupPriorityMode.maintenance;
    return SubgroupPriorityMode.balanced;
  }
}

/// Estimated lifting vs. cardio session duration for a [TrainingDayTemplate],
/// modeling Zhang et al. (2025) superset pairing compression and separating
/// optional warm-up / post-workout cardio from lifting time.
@immutable
class RoutineDayDurationEstimate {
  const RoutineDayDurationEstimate({
    required this.dayId,
    required this.dayName,
    required this.totalWorkingSets,
    required this.effectiveSetsWithDrops,
    required this.supersetPairCount,
    required this.liftingMinutes,
    required this.warmupCardioMinutes,
    required this.postCardioMinutes,
  });

  final String dayId;
  final String dayName;
  final int totalWorkingSets;
  final int effectiveSetsWithDrops;
  final int supersetPairCount;
  final int liftingMinutes;
  final int warmupCardioMinutes;
  final int postCardioMinutes;

  int get totalMinutes =>
      liftingMinutes + warmupCardioMinutes + postCardioMinutes;

  Map<String, dynamic> toJson() => {
        'dayId': dayId,
        'dayName': dayName,
        'totalWorkingSets': totalWorkingSets,
        'effectiveSetsWithDrops': effectiveSetsWithDrops,
        'supersetPairCount': supersetPairCount,
        'liftingMinutes': liftingMinutes,
        'warmupCardioMinutes': warmupCardioMinutes,
        'postCardioMinutes': postCardioMinutes,
        'totalMinutes': totalMinutes,
      };
}

/// Per-anatomical-subgroup fractional weekly set breakdown (`1.0` direct +
/// `0.5` synergist) with optional RPG priority bias multiplier (`0.50..1.50`).
@immutable
class SubgroupFractionalVolume {
  const SubgroupFractionalVolume({
    required this.subgroup,
    this.biasMultiplier = 1.0,
    this.isIgnored = false,
    required this.plannedDirectSets,
    required this.plannedSynergistSets,
    required this.plannedFractionalSets,
    required this.actualDirectSets,
    required this.actualSynergistSets,
    required this.actualFractionalSets,
    required this.plannedZone,
    required this.actualZone,
    required this.optimalMinSets,
    required this.optimalMaxSets,
  });

  final MuscleSubgroup subgroup;
  final double biasMultiplier;
  final bool isIgnored;
  final double plannedDirectSets;
  final double plannedSynergistSets;
  final double plannedFractionalSets;
  final double actualDirectSets;
  final double actualSynergistSets;
  final double actualFractionalSets;
  final VolumeZone plannedZone;
  final VolumeZone actualZone;
  final double optimalMinSets;
  final double optimalMaxSets;

  SubgroupPriorityMode get priorityMode => SubgroupPriorityMode.fromState(
        isIgnored: isIgnored,
        biasMultiplier: biasMultiplier,
      );

  String get statusLabel => isIgnored ? 'Ignored' : plannedZone.label;

  Map<String, dynamic> toJson() => {
        'subgroup': subgroup.name,
        'subgroupLabel': subgroup.label,
        'parent': subgroup.parent.name,
        'biasMultiplier': _round2(biasMultiplier),
        'isIgnored': isIgnored,
        'priorityMode': priorityMode.name,
        'statusLabel': statusLabel,
        'plannedDirectSets': _round1(plannedDirectSets),
        'plannedSynergistSets': _round1(plannedSynergistSets),
        'plannedFractionalSets': _round1(plannedFractionalSets),
        'actualDirectSets': _round1(actualDirectSets),
        'actualSynergistSets': _round1(actualSynergistSets),
        'actualFractionalSets': _round1(actualFractionalSets),
        'plannedZone': plannedZone.name,
        'plannedZoneLabel': isIgnored ? 'Ignored' : plannedZone.label,
        'actualZone': actualZone.name,
        'actualZoneLabel': isIgnored ? 'Ignored' : actualZone.label,
        'optimalRangeSets': [_round1(optimalMinSets), _round1(optimalMaxSets)],
      };
}

/// Actionable routine modifier suggestion to close an under-dosed anatomical
/// subgroup gap (surfaced directly as a Coach AI Inbox proposal for 1-tap
/// Approve / Reject / Ignore).
@immutable
class SubgroupOptimizationSuggestion {
  const SubgroupOptimizationSuggestion({
    required this.subgroup,
    required this.biasMultiplier,
    required this.currentPlannedSets,
    required this.targetMinSets,
    required this.actionType,
    required this.recommendedExerciseId,
    required this.recommendedExerciseName,
    this.replaceExerciseId,
    this.replaceExerciseName,
    required this.targetRoutineId,
    required this.targetDayId,
    required this.targetDayName,
    required this.recommendedSets,
    required this.recommendedReps,
    this.recommendedRestSeconds = 90,
    this.recommendedInsertIndex,
    this.adjacentAfterExerciseId,
    required this.rationale,
  });

  final MuscleSubgroup subgroup;
  final double biasMultiplier;
  final double currentPlannedSets;
  final double targetMinSets;

  /// `'add'` or `'swap'`.
  final String actionType;
  final String recommendedExerciseId;
  final String recommendedExerciseName;
  final String? replaceExerciseId;
  final String? replaceExerciseName;
  final String targetRoutineId;
  final String targetDayId;
  final String targetDayName;
  final int recommendedSets;
  final int recommendedReps;
  final int recommendedRestSeconds;
  final int? recommendedInsertIndex;
  final String? adjacentAfterExerciseId;
  final String rationale;

  /// Stable identity key for persisting dismissed/rejected/ignored subgroup
  /// proposals across reloads.
  String get suggestionKey =>
      '$targetRoutineId:$targetDayId:${subgroup.name}:$recommendedExerciseId';

  Map<String, dynamic> toJson() => {
        'subgroup': subgroup.name,
        'subgroupLabel': subgroup.label,
        'parent': subgroup.parent.name,
        'biasMultiplier': _round2(biasMultiplier),
        'currentPlannedSets': _round1(currentPlannedSets),
        'targetMinSets': _round1(targetMinSets),
        'actionType': actionType,
        'recommendedExerciseId': recommendedExerciseId,
        'recommendedExerciseName': recommendedExerciseName,
        if (replaceExerciseId != null) 'replaceExerciseId': replaceExerciseId,
        if (replaceExerciseName != null)
          'replaceExerciseName': replaceExerciseName,
        'targetRoutineId': targetRoutineId,
        'targetDayId': targetDayId,
        'targetDayName': targetDayName,
        'recommendedSets': recommendedSets,
        'recommendedReps': recommendedReps,
        'recommendedRestSeconds': recommendedRestSeconds,
        if (recommendedInsertIndex != null)
          'recommendedInsertIndex': recommendedInsertIndex,
        if (adjacentAfterExerciseId != null)
          'adjacentAfterExerciseId': adjacentAfterExerciseId,
        'rationale': rationale,
      };
}

/// Per-muscle fractional weekly set breakdown (`1.0` direct + `0.5` synergist)
/// across both the active routine template and the last 7 days of completed
/// workouts.
@immutable
class MuscleVolumeStatus {
  const MuscleVolumeStatus({
    required this.muscle,
    required this.isMajorMuscle,
    required this.plannedDirectSets,
    required this.plannedSynergistSets,
    required this.plannedFractionalSets,
    required this.actualDirectSets,
    required this.actualSynergistSets,
    required this.actualFractionalSets,
    required this.plannedZone,
    required this.actualZone,
    required this.optimalMinSets,
    required this.optimalMaxSets,
    required this.guidance,
    this.subgroups = const [],
  });

  final MuscleGroup muscle;
  final bool isMajorMuscle;
  final double plannedDirectSets;
  final double plannedSynergistSets;
  final double plannedFractionalSets;
  final double actualDirectSets;
  final double actualSynergistSets;
  final double actualFractionalSets;
  final VolumeZone plannedZone;
  final VolumeZone actualZone;
  final int optimalMinSets;
  final int optimalMaxSets;
  final String guidance;
  final List<SubgroupFractionalVolume> subgroups;

  Map<String, dynamic> toJson() => {
        'muscle': muscle.name,
        'muscleLabel': muscle.label,
        'isMajorMuscle': isMajorMuscle,
        'plannedDirectSets': _round1(plannedDirectSets),
        'plannedSynergistSets': _round1(plannedSynergistSets),
        'plannedFractionalSets': _round1(plannedFractionalSets),
        'actualDirectSets': _round1(actualDirectSets),
        'actualSynergistSets': _round1(actualSynergistSets),
        'actualFractionalSets': _round1(actualFractionalSets),
        'plannedZone': plannedZone.name,
        'plannedZoneLabel': plannedZone.label,
        'actualZone': actualZone.name,
        'actualZoneLabel': actualZone.label,
        'optimalRangeSets': [optimalMinSets, optimalMaxSets],
        'guidance': guidance,
        'subgroups': subgroups.map((s) => s.toJson()).toList(),
      };
}

/// Phase-specific training directive (Murphy & Koehler 2022; Robinson et al. 2024).
@immutable
class PhaseTrainingDirective {
  const PhaseTrainingDirective({
    required this.phase,
    required this.preserveBarWeightAnchor,
    required this.trimWorkingSetBeforeDroppingWeight,
    required this.recommendedSetTrim,
    required this.aggregateFatigueScore,
    required this.targetRirSummary,
    required this.headline,
    required this.rationale,
  });

  final TrainingPhaseType phase;
  final bool preserveBarWeightAnchor;
  final bool trimWorkingSetBeforeDroppingWeight;
  final int recommendedSetTrim;
  final double aggregateFatigueScore;
  final String targetRirSummary;
  final String headline;
  final String rationale;

  Map<String, dynamic> toJson() => {
        'phase': phase.name,
        'phaseLabel': phase.label,
        'preserveBarWeightAnchor': preserveBarWeightAnchor,
        'trimWorkingSetBeforeDroppingWeight': trimWorkingSetBeforeDroppingWeight,
        'recommendedSetTrim': recommendedSetTrim,
        'aggregateFatigueScore': _round2(aggregateFatigueScore),
        'targetRirSummary': targetRirSummary,
        'headline': headline,
        'rationale': rationale,
      };
}

/// Strategic deload recommendation (Spiering et al., 2021 *JSCR*):
/// volume-halved (`50%` sets), load-maintained (`100%` working bar weight),
/// `3–4 RIR`.
@immutable
class DeloadRecommendation {
  const DeloadRecommendation({
    required this.isDeloadRecommended,
    required this.triggerType,
    required this.consecutiveTrainingWeeks,
    required this.consecutiveFatigueSessions,
    required this.aggregateFatigueScore,
    required this.volumeMultiplier,
    required this.maintainBarWeight,
    required this.targetRirLabel,
    required this.headline,
    required this.protocolSummary,
    required this.citation,
  });

  final bool isDeloadRecommended;

  /// One of `'none'`, `'proactive'`, `'reactive'`, `'proactive_and_reactive'`.
  final String triggerType;
  final int consecutiveTrainingWeeks;
  final int consecutiveFatigueSessions;
  final double aggregateFatigueScore;

  /// `0.50` (50% working sets) during a deload, `1.0` during normal training.
  final double volumeMultiplier;

  /// Always `true` per Spiering et al. (2021): keep working weight on the bar.
  final bool maintainBarWeight;
  final String targetRirLabel;
  final String headline;
  final String protocolSummary;
  final String citation;

  Map<String, dynamic> toJson() => {
        'isDeloadRecommended': isDeloadRecommended,
        'triggerType': triggerType,
        'consecutiveTrainingWeeks': consecutiveTrainingWeeks,
        'consecutiveFatigueSessions': consecutiveFatigueSessions,
        'aggregateFatigueScore': _round2(aggregateFatigueScore),
        'volumeMultiplier': _round2(volumeMultiplier),
        'maintainBarWeight': maintainBarWeight,
        'targetRirLabel': targetRirLabel,
        'headline': headline,
        'protocolSummary': protocolSummary,
        'citation': citation,
      };
}

/// Evidence-based ergogenic supplement guidance (Burke et al. 2023; Grgic et al. 2020).
@immutable
class ErgogenicGuidance {
  const ErgogenicGuidance({
    required this.creatineGramsPerDayMin,
    required this.creatineGramsPerDayMax,
    required this.caffeineMgMin,
    required this.caffeineMgMax,
    required this.caffeineMaxDailyMg,
    required this.caffeineSleepCutoffHours,
    required this.summary,
  });

  final double creatineGramsPerDayMin;
  final double creatineGramsPerDayMax;
  final int caffeineMgMin;
  final int caffeineMgMax;
  final int caffeineMaxDailyMg;
  final String caffeineSleepCutoffHours;
  final String summary;

  Map<String, dynamic> toJson() => {
        'creatineGramsPerDay': [creatineGramsPerDayMin, creatineGramsPerDayMax],
        'caffeinePreWorkoutMg': [caffeineMgMin, caffeineMgMax],
        'caffeineMaxDailyMg': caffeineMaxDailyMg,
        'caffeineSleepCutoffHours': caffeineSleepCutoffHours,
        'summary': summary,
      };
}

/// Daily nutrition, macronutrient, and weekly scale-rate targets calibrated to
/// [UserProfile], latest [BodyMetricEntry], and [TrainingPhaseType].
@immutable
class NutritionPhaseTargets {
  const NutritionPhaseTargets({
    required this.phase,
    required this.referenceWeightKg,
    this.fatFreeMassKg,
    required this.usedFfmForProtein,
    required this.estimatedMaintenanceKcal,
    required this.calorieDeltaKcal,
    required this.targetCaloriesKcal,
    required this.proteinMinGrams,
    required this.proteinMaxGrams,
    required this.proteinTargetGrams,
    required this.proteinBasisLabel,
    required this.fatMinGrams,
    required this.fatTargetGrams,
    required this.fatFloorGrams,
    required this.carbsTargetGrams,
    required this.weeklyScaleRateLabel,
    required this.ergogenics,
    required this.rationale,
    this.usedAdaptiveTdee = false,
    this.formulaPriorMaintenanceKcal,
  });

  final TrainingPhaseType phase;
  final double referenceWeightKg;
  final double? fatFreeMassKg;
  final bool usedFfmForProtein;
  final int estimatedMaintenanceKcal;
  final int calorieDeltaKcal;
  final int targetCaloriesKcal;
  final int proteinMinGrams;
  final int proteinMaxGrams;
  final int proteinTargetGrams;
  final String proteinBasisLabel;
  final int fatMinGrams;
  final int fatTargetGrams;
  final int fatFloorGrams;
  final int carbsTargetGrams;
  final String weeklyScaleRateLabel;
  final ErgogenicGuidance ergogenics;
  final String rationale;
  final bool usedAdaptiveTdee;
  final int? formulaPriorMaintenanceKcal;

  Map<String, dynamic> toJson() => {
        'phase': phase.name,
        'phaseLabel': phase.label,
        'referenceWeightKg': _round1(referenceWeightKg),
        'fatFreeMassKg': fatFreeMassKg != null ? _round1(fatFreeMassKg!) : null,
        'usedFfmForProtein': usedFfmForProtein,
        'estimatedMaintenanceKcal': estimatedMaintenanceKcal,
        'usedAdaptiveTdee': usedAdaptiveTdee,
        if (formulaPriorMaintenanceKcal != null)
          'formulaPriorMaintenanceKcal': formulaPriorMaintenanceKcal,
        'calorieDeltaKcal': calorieDeltaKcal,
        'targetCaloriesKcal': targetCaloriesKcal,
        'proteinRangeGrams': [proteinMinGrams, proteinMaxGrams],
        'proteinTargetGrams': proteinTargetGrams,
        'proteinBasisLabel': proteinBasisLabel,
        'fatMinGrams': fatMinGrams,
        'fatTargetGrams': fatTargetGrams,
        'fatFloorGrams': fatFloorGrams,
        'carbsTargetGrams': carbsTargetGrams,
        'weeklyScaleRateLabel': weeklyScaleRateLabel,
        'ergogenics': ergogenics.toJson(),
        'rationale': rationale,
      };
}

/// Complete peer-reviewed hypertrophy, deload, and nutrition science report.
@immutable
class HypertrophyScienceReport {
  const HypertrophyScienceReport({
    required this.evaluatedAt,
    required this.phase,
    required this.rawPhaseLabel,
    required this.muscleVolumes,
    required this.totalPlannedWeeklySets,
    required this.totalActualLast7dSets,
    required this.phaseDirective,
    required this.deload,
    required this.nutrition,
    required this.citations,
    this.subgroupSuggestions = const [],
    this.subgroupBiases = const {},
    this.ignoredSubgroups = const {},
    this.dayDurationEstimates = const [],
  });

  final DateTime evaluatedAt;
  final TrainingPhaseType phase;
  final String rawPhaseLabel;
  final List<MuscleVolumeStatus> muscleVolumes;
  final double totalPlannedWeeklySets;
  final double totalActualLast7dSets;
  final PhaseTrainingDirective phaseDirective;
  final DeloadRecommendation deload;
  final NutritionPhaseTargets nutrition;
  final List<String> citations;
  final List<SubgroupOptimizationSuggestion> subgroupSuggestions;
  final Map<String, double> subgroupBiases;
  final Set<String> ignoredSubgroups;
  final List<RoutineDayDurationEstimate> dayDurationEstimates;

  Map<String, dynamic> toJson() => {
        'evaluatedAt': evaluatedAt.toIso8601String(),
        'phase': phase.name,
        'phaseLabel': phase.label,
        'rawPhaseLabel': rawPhaseLabel,
        'totalPlannedWeeklySets': _round1(totalPlannedWeeklySets),
        'totalActualLast7dSets': _round1(totalActualLast7dSets),
        'muscleVolumes': muscleVolumes.map((m) => m.toJson()).toList(),
        'subgroupSuggestions':
            subgroupSuggestions.map((s) => s.toJson()).toList(),
        'subgroupBiases': subgroupBiases,
        'ignoredSubgroups': ignoredSubgroups.toList()..sort(),
        'dayDurationEstimates':
            dayDurationEstimates.map((d) => d.toJson()).toList(),
        'phaseDirective': phaseDirective.toJson(),
        'deload': deload.toJson(),
        'nutrition': nutrition.toJson(),
        'citations': citations,
      };
}

/// Peer-reviewed Hypertrophy, Deload & Phasing Science Engine.
///
/// Synthesizes:
/// - Fractional weekly volume accounting (Pelland et al., 2026 *Sports Med*;
///   Baz-Valle et al., 2022)
/// - Time-efficient superset & drop-set mechanics (Zhang et al., 2025;
///   Sødal et al., 2023)
/// - Phase-aware cut load-anchor & set-trimming (Murphy & Koehler, 2022)
/// - Volume-halved, load-maintained deloads (Spiering et al., 2021 *JSCR*)
/// - Proximity-to-failure RIR guidance (Robinson et al., 2024; Refalo et al., 2023)
/// - Evidence-based nutrition, FFM protein floors, hormonal fat floors, and
///   ergogenics (Morton 2018; Helms 2014; Wycherley 2012; Whittaker & Wu 2021;
///   Burke 2023; Grgic 2020).
class HypertrophyScienceEngine {
  const HypertrophyScienceEngine({
    this.progressionEngine = const ProgressionEngine(),
  });

  final ProgressionEngine progressionEngine;

  static const List<MuscleGroup> trackedHypertrophyMuscles = [
    MuscleGroup.chest,
    MuscleGroup.back,
    MuscleGroup.legs,
    MuscleGroup.shoulders,
    MuscleGroup.biceps,
    MuscleGroup.triceps,
    MuscleGroup.core,
  ];

  static const Set<MuscleGroup> majorMuscles = {
    MuscleGroup.chest,
    MuscleGroup.back,
    MuscleGroup.legs,
    MuscleGroup.shoulders,
  };

  /// Evidence-based volume scaling factor per training phase:
  /// during a Cut Phase, weekly hypertrophy target windows scale to `0.75×`
  /// (retention scaling per Murphy & Koehler 2022) to prevent routine bloat.
  static double phaseVolumeMultiplier(TrainingPhaseType phase) =>
      phase == TrainingPhaseType.cut ? 0.75 : 1.0;

  static const List<String> scientificCitations = [
    'Pelland et al. (2026), Sports Medicine — fractional weekly volume (1.0 direct, 0.5 synergist) & MED (>=4 sets/wk)',
    'Baz-Valle et al. (2022) — diminishing hypertrophy returns above ~20 weekly sets per muscle',
    'Sødal et al. (2023) — drop-set hypertrophy equivalence (+1.0 effective set on final-set drop)',
    'Zhang et al. (2025) — antagonist/non-competing superset time compression (~35–45% rest savings)',
    'Robinson et al. (2024) & Refalo et al. (2023) — 1–2 RIR compounds, 0–1 RIR isolations',
    'Singer et al. (2024) — Bayesian meta-analysis on rest-interval recovery & hypertrophy',
    'Spiering et al. (2021), JSCR — volume-halved (50% sets), load-maintained deload at 3–4 RIR',
    'Murphy & Koehler (2022) — energy-deficit strength retention & cut-phase volume management',
    'Morton et al. (2018), Helms et al. (2014), Buechel et al. (2025) — protein targets (g/kg BW & g/kg FFM)',
    'Whittaker & Wu (2021) — dietary fat hormonal floor (>=20% kcal, >=0.6–0.7 g/kg)',
    'Burke et al. (2023) & Grgic et al. (2020) — creatine (3–5 g/day) & caffeine (2–3 mg/kg, <=400 mg)',
  ];

  /// RPG-style sibling bias rebalancing: when [changedSubgroup] moves to
  /// [newValue] (clamped `0.50..1.50`), redistributes the opposite delta across
  /// sibling subgroups under the same parent [MuscleGroup] using exact integer
  /// centi-units (`50..150`) so total macro pool stays exact across arbitrary
  /// `0.05` slider detents and round-trips.
  static Map<String, double> rebalanceSubgroupBiases({
    required Map<String, double> currentBiases,
    required MuscleSubgroup changedSubgroup,
    required double newValue,
  }) {
    final result = <String, double>{
      for (final e in currentBiases.entries)
        if (e.value.isFinite) e.key: _round2(e.value.clamp(0.50, 1.50)),
    };
    if (!newValue.isFinite) {
      return result;
    }

    final siblings = MuscleSubgroup.forParent(changedSubgroup.parent);
    final oldCents = <MuscleSubgroup, int>{
      for (final s in siblings)
        s: ((result[s.name] ?? 1.0).clamp(0.50, 1.50) * 100.0).round(),
    };
    final targetPoolCents =
        oldCents.values.fold<int>(0, (sum, c) => sum + c);

    final newCents = (newValue.clamp(0.50, 1.50) * 100.0).round().clamp(50, 150);
    final others = siblings.where((s) => s != changedSubgroup).toList();
    if (others.isEmpty) {
      if (newCents == 100) {
        result.remove(changedSubgroup.name);
      } else {
        result[changedSubgroup.name] = newCents / 100.0;
      }
      return result;
    }

    final working = <MuscleSubgroup, int>{
      for (final s in others) s: oldCents[s]!,
    };
    final targetOthersSum = targetPoolCents - newCents;
    var remaining = targetOthersSum -
        working.values.fold<int>(0, (sum, c) => sum + c);

    // Iteratively distribute exact integer centi-units across unclamped siblings.
    for (var iter = 0; iter < 12 && remaining != 0; iter++) {
      final adjustable = others.where((s) {
        final c = working[s]!;
        return remaining > 0 ? c < 150 : c > 50;
      }).toList();
      if (adjustable.isEmpty) break;

      final sign = remaining > 0 ? 1 : -1;
      final absRem = remaining.abs();
      final baseStep = absRem ~/ adjustable.length;
      final extraCount = absRem % adjustable.length;

      // Deterministic ordering: when adding, favor siblings furthest from 150
      // (lowest current cents); when subtracting, favor highest current cents,
      // with enum index as stable tie-breaker.
      adjustable.sort((a, b) {
        final cmp = remaining > 0
            ? working[a]!.compareTo(working[b]!)
            : working[b]!.compareTo(working[a]!);
        return cmp != 0 ? cmp : a.index.compareTo(b.index);
      });

      var applied = 0;
      for (var i = 0; i < adjustable.length; i++) {
        final s = adjustable[i];
        final want = (baseStep + (i < extraCount ? 1 : 0)) * sign;
        if (want == 0) continue;
        final prev = working[s]!;
        final next = (prev + want).clamp(50, 150);
        working[s] = next;
        applied += next - prev;
      }
      if (applied == 0) break;
      remaining -= applied;
    }

    if (newCents == 100) {
      result.remove(changedSubgroup.name);
    } else {
      result[changedSubgroup.name] = newCents / 100.0;
    }
    for (final s in others) {
      final c = working[s]!;
      if (c == 100) {
        result.remove(s.name);
      } else {
        result[s.name] = c / 100.0;
      }
    }
    return result;
  }

  /// Classifies fractional weekly sets for a [MuscleSubgroup] against its
  /// bias-adjusted `[optMin, optMax]` target window.
  VolumeZone classifySubgroupVolume(
    double fractionalSets, {
    required double optMin,
    required double optMax,
  }) {
    final safeSets =
        fractionalSets.isFinite ? math.max(0.0, fractionalSets) : 0.0;
    final medFloor = math.min(optMin * 0.5, 2.0);
    if (safeSets < medFloor) return VolumeZone.belowMed;
    if (safeSets < optMin) return VolumeZone.building;
    if (safeSets <= optMax) return VolumeZone.optimal;
    if (safeSets <= math.max(optMax + 4.0, 20.0)) return VolumeZone.highVolume;
    return VolumeZone.diminishingReturns;
  }

  /// Returns the composite macro weekly fractional set target window for
  /// [muscle]. Multi-muscle composite groups (`Legs`, `Shoulders`, `Back`) use
  /// appropriately scaled windows while single-region groups follow Pelland et
  /// al. (2026) directly.
  static ({int minOptimal, int maxOptimal, int highMax}) macroVolumeBand(
    MuscleGroup muscle,
  ) {
    return switch (muscle) {
      MuscleGroup.legs => (minOptimal: 18, maxOptimal: 32, highMax: 38),
      MuscleGroup.shoulders => (minOptimal: 12, maxOptimal: 22, highMax: 28),
      MuscleGroup.back => (minOptimal: 12, maxOptimal: 20, highMax: 26),
      MuscleGroup.chest => (minOptimal: 10, maxOptimal: 16, highMax: 20),
      MuscleGroup.biceps => (minOptimal: 8, maxOptimal: 14, highMax: 20),
      MuscleGroup.triceps => (minOptimal: 8, maxOptimal: 14, highMax: 20),
      MuscleGroup.core => (minOptimal: 6, maxOptimal: 12, highMax: 18),
      MuscleGroup.cardio ||
      MuscleGroup.fullBody =>
        (minOptimal: 8, maxOptimal: 12, highMax: 20),
    };
  }

  /// Classifies fractional weekly sets for [muscle] into its hypertrophy
  /// [VolumeZone].
  VolumeZone classifyWeeklyVolume(double fractionalSets, MuscleGroup muscle) {
    final safeSets =
        fractionalSets.isFinite ? math.max(0.0, fractionalSets) : 0.0;
    final band = macroVolumeBand(muscle);

    if (safeSets < 4.0) return VolumeZone.belowMed;
    if (safeSets < band.minOptimal) return VolumeZone.building;
    if (safeSets <= band.maxOptimal) return VolumeZone.optimal;
    if (safeSets <= band.highMax) return VolumeZone.highVolume;
    return VolumeZone.diminishingReturns;
  }

  /// Estimates lifting duration (accounting for `supersetGroupId` pairing
  /// compression per Zhang et al. 2025 and `finalSetDrop` extra work) separately
  /// from optional `warmupCardio` and `postCardio` blocks.
  RoutineDayDurationEstimate estimateDayDuration(TrainingDayTemplate day) {
    var totalWorkingSets = 0;
    var effectiveSetsWithDrops = 0;
    var totalSeconds = 0.0;

    // Partition exercises into standalone vs. superset groups preserving order.
    final standalone = <TrainingDayExercise>[];
    final supersetGroups = <String, List<TrainingDayExercise>>{};
    for (final slot in day.exercises) {
      final sets = slot.targetSets.clamp(1, 20);
      totalWorkingSets += sets;
      effectiveSetsWithDrops += sets + (slot.finalSetDrop ? 1 : 0);

      final groupId = slot.supersetGroupId?.trim();
      if (groupId != null && groupId.isNotEmpty) {
        supersetGroups.putIfAbsent(groupId, () => []).add(slot);
      } else {
        standalone.add(slot);
      }
    }

    // Separate singleton "supersetGroupId" entries (only 1 exercise in group)
    // back to standalone so they don't get phantom pairing compression.
    var supersetPairCount = 0;
    final realGroups = <List<TrainingDayExercise>>[];
    for (final group in supersetGroups.values) {
      if (group.length >= 2) {
        realGroups.add(group);
        supersetPairCount++;
      } else {
        standalone.addAll(group);
      }
    }

    // Block 1 progressive ramp-up warm-up sets (~5 min when day has lifting).
    if (day.exercises.isNotEmpty) {
      totalSeconds += 300.0;
    }

    // Standalone exercises: ~40s work/set (+25s final-set drop) + full inter-set rest + 60s station transition.
    for (final slot in standalone) {
      final sets = slot.targetSets.clamp(1, 20);
      totalSeconds += sets * 40.0;
      if (slot.finalSetDrop) totalSeconds += 25.0;
      totalSeconds += math.max(0, sets - 1) * slot.restSeconds.toDouble();
      totalSeconds += 60.0;
    }

    // Superset groups (Zhang et al., 2025): alternating exercises overlap rest
    // intervals, compressing inter-set rest by ~40% relative to straight sets.
    for (final group in realGroups) {
      var maxSets = 0;
      var maxRest = 60;
      for (final slot in group) {
        final sets = slot.targetSets.clamp(1, 20);
        if (sets > maxSets) maxSets = sets;
        if (slot.restSeconds > maxRest) maxRest = slot.restSeconds;
        totalSeconds += sets * 40.0;
        if (slot.finalSetDrop) totalSeconds += 25.0;
      }
      // Intra-round transition (~15s between paired movements) + compressed
      // round-end rest (~65% of longest rest in the group).
      totalSeconds += maxSets * (group.length - 1) * 15.0;
      totalSeconds += math.max(0, maxSets - 1) * (maxRest * 0.65);
      totalSeconds += 60.0;
    }

    final liftingMinutes =
        day.exercises.isEmpty ? 0 : (totalSeconds / 60.0).round().clamp(1, 240);
    final warmupCardioMinutes = day.warmupCardio?.targetMinutes ?? 0;
    final postCardioMinutes = day.postCardio?.targetMinutes ?? 0;

    return RoutineDayDurationEstimate(
      dayId: day.id,
      dayName: day.name,
      totalWorkingSets: totalWorkingSets,
      effectiveSetsWithDrops: effectiveSetsWithDrops,
      supersetPairCount: supersetPairCount,
      liftingMinutes: liftingMinutes,
      warmupCardioMinutes: warmupCardioMinutes,
      postCardioMinutes: postCardioMinutes,
    );
  }

  /// Computes a safe, biomechanically ordered 0-based insertion index for
  /// [toInsert] within [dayExercises]:
  /// - Adjacency locks (e.g. `ex_calf_press` immediately after `ex_leg_press`)
  ///   take highest priority when the anchor exercise is present.
  /// - Heavy lower/axial compounds MUST be placed in Block 1 (after existing
  ///   heavy lower/axial compounds, never after isolation work).
  /// - Upper-body compounds MUST be placed before isolation work.
  /// - Isolations prefer grouping with same-station exercises (without
  ///   splitting an adjacency-locked pair).
  static int computeSafeInsertIndex({
    required List<TrainingDayExercise> dayExercises,
    required Exercise toInsert,
    required Map<String, Exercise> catalogById,
    String? adjacentAfterExerciseId,
  }) {
    if (dayExercises.isEmpty) return 0;

    // 1. Explicit or built-in adjacency lock (e.g. calf press right after leg press).
    final anchorId =
        adjacentAfterExerciseId ?? kAdjacentAfterExercise[toInsert.id];
    if (anchorId != null) {
      final anchorIdx =
          dayExercises.indexWhere((slot) => slot.exerciseId == anchorId);
      if (anchorIdx >= 0) {
        return anchorIdx + 1;
      }
    }

    // 2. Heavy lower/axial compounds -> Block 1 while fresh (never after isolations).
    if (isHeavyLowerOrAxialCompound(toInsert)) {
      var insertIdx = 0;
      for (var i = 0; i < dayExercises.length; i++) {
        final ex = catalogById[dayExercises[i].exerciseId];
        if (ex != null && isHeavyLowerOrAxialCompound(ex)) {
          insertIdx = i + 1;
          // Preserve any adjacency-locked follower (e.g. ex_calf_press after ex_leg_press).
          if (insertIdx < dayExercises.length &&
              kAdjacentAfterExercise[dayExercises[insertIdx].exerciseId] ==
                  ex.id) {
            insertIdx++;
          }
        } else {
          break;
        }
      }
      return insertIdx.clamp(0, dayExercises.length);
    }

    // 3. Other multi-joint compounds -> after existing compounds, before first isolation.
    if (isCompoundExercise(toInsert)) {
      for (var i = 0; i < dayExercises.length; i++) {
        final ex = catalogById[dayExercises[i].exerciseId];
        if (ex != null && isSingleJointIsolation(ex)) {
          // Do not split an adjacency-locked follower from its anchor.
          if (i > 0 &&
              kAdjacentAfterExercise[ex.id] == dayExercises[i - 1].exerciseId) {
            continue;
          }
          return i;
        }
      }
      return dayExercises.length;
    }

    // 4. Isolation -> group with same shared physical gym station if present
    // (strictly at/after the last compound on the day, never for generic
    // catch-alls like 'machine'/'free_weights', and without splitting adjacency locks).
    final targetStation = stationTagForExercise(toInsert);
    if (!kSharedPhysicalStations.contains(targetStation)) {
      return dayExercises.length;
    }
    var lastCompoundIdx = -1;
    for (var i = 0; i < dayExercises.length; i++) {
      final ex = catalogById[dayExercises[i].exerciseId];
      if (ex != null && isCompoundExercise(ex)) {
        lastCompoundIdx = i;
      }
    }
    var lastSameStationIdx = -1;
    for (var i = 0; i < dayExercises.length; i++) {
      if (i < lastCompoundIdx) continue;
      final ex = catalogById[dayExercises[i].exerciseId];
      if (ex != null && stationTagForExercise(ex) == targetStation) {
        lastSameStationIdx = i;
      }
    }
    if (lastSameStationIdx >= 0) {
      var idx = lastSameStationIdx + 1;
      if (idx < dayExercises.length &&
          kAdjacentAfterExercise[dayExercises[idx].exerciseId] ==
              dayExercises[lastSameStationIdx].exerciseId) {
        idx++;
      }
      return idx.clamp(0, dayExercises.length);
    }

    return dayExercises.length;
  }

  /// Computes fractional weekly sets (`1.0` direct + `0.5` synergist) per
  /// macro muscle and per anatomical [MuscleSubgroup] across both
  /// [activeRoutine] and completed sessions in the last 7 days relative to
  /// [now], scaling subgroup targets by [subgroupBiases] (`0.50..1.50`),
  /// crediting `finalSetDrop` (+1.0 effective set per Sødal et al. 2023),
  /// scaling targets by [phase] (`0.75×` in Cut Phase), and marking
  /// [ignoredSubgroups].
  List<MuscleVolumeStatus> computeFractionalWeeklyVolume({
    required Routine activeRoutine,
    required List<WorkoutSession> sessions,
    required List<Exercise> catalog,
    Map<String, double> subgroupBiases = const {},
    Set<String> ignoredSubgroups = const {},
    TrainingPhaseType phase = TrainingPhaseType.maintain,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final cutoff = clock.subtract(const Duration(days: 7));
    final byId = {for (final ex in catalog) ex.id: ex};
    final phaseScale = phaseVolumeMultiplier(phase);

    final plannedDirect = {for (final m in trackedHypertrophyMuscles) m: 0.0};
    final plannedSynergist = {for (final m in trackedHypertrophyMuscles) m: 0.0};
    final actualDirect = {for (final m in trackedHypertrophyMuscles) m: 0.0};
    final actualSynergist = {for (final m in trackedHypertrophyMuscles) m: 0.0};

    final plannedSubDirect = {for (final s in MuscleSubgroup.values) s: 0.0};
    final plannedSubSyn = {for (final s in MuscleSubgroup.values) s: 0.0};
    final actualSubDirect = {for (final s in MuscleSubgroup.values) s: 0.0};
    final actualSubSyn = {for (final s in MuscleSubgroup.values) s: 0.0};

    // 1. Active routine template planned weekly volume.
    for (final day in activeRoutine.days) {
      for (final slot in day.exercises) {
        final ex = byId[slot.exerciseId];
        if (ex == null || ex.primaryMuscle == MuscleGroup.cardio) continue;
        final baseSets = slot.targetSets.clamp(0, 20).toDouble();
        if (baseSets <= 0) continue;
        // Sødal et al. (2023): final-set drop credits +1.0 effective set
        // (+1.0 direct, +0.5 synergist) toward weekly fractional volume.
        final sets = baseSets + (slot.finalSetDrop ? 1.0 : 0.0);
        if (plannedDirect.containsKey(ex.primaryMuscle)) {
          plannedDirect[ex.primaryMuscle] =
              plannedDirect[ex.primaryMuscle]! + sets;
        }
        for (final sec in ex.secondaryMuscles.toSet()) {
          if (sec == ex.primaryMuscle) continue;
          if (plannedSynergist.containsKey(sec)) {
            plannedSynergist[sec] = plannedSynergist[sec]! + sets;
          }
        }
        final profile = subgroupsForExercise(ex);
        final directSet = profile.directSubgroups.toSet();
        for (final sg in directSet) {
          plannedSubDirect[sg] = plannedSubDirect[sg]! + sets;
        }
        for (final sg in profile.synergistSubgroups.toSet()) {
          if (directSet.contains(sg)) continue;
          plannedSubSyn[sg] = plannedSubSyn[sg]! + sets;
        }
      }
    }

    // 2. Last 7 days of completed workouts actual volume.
    for (final session in sessions) {
      final ts = session.completedAt ?? session.startedAt;
      if (ts.isBefore(cutoff) || ts.isAfter(clock.add(const Duration(days: 1)))) {
        continue;
      }
      for (final log in session.exercises) {
        final ex = byId[log.exerciseId];
        if (ex == null || ex.primaryMuscle == MuscleGroup.cardio) continue;
        final completedWorking = log.sets
            .where((s) => !s.isWarmup && s.completed && s.effectiveReps > 0)
            .length
            .toDouble();
        if (completedWorking <= 0) continue;
        if (actualDirect.containsKey(ex.primaryMuscle)) {
          actualDirect[ex.primaryMuscle] =
              actualDirect[ex.primaryMuscle]! + completedWorking;
        }
        for (final sec in ex.secondaryMuscles.toSet()) {
          if (sec == ex.primaryMuscle) continue;
          if (actualSynergist.containsKey(sec)) {
            actualSynergist[sec] = actualSynergist[sec]! + completedWorking;
          }
        }
        final profile = subgroupsForExercise(ex);
        final directSet = profile.directSubgroups.toSet();
        for (final sg in directSet) {
          actualSubDirect[sg] = actualSubDirect[sg]! + completedWorking;
        }
        for (final sg in profile.synergistSubgroups.toSet()) {
          if (directSet.contains(sg)) continue;
          actualSubSyn[sg] = actualSubSyn[sg]! + completedWorking;
        }
      }
    }

    return trackedHypertrophyMuscles.map((muscle) {
      final isMajor = majorMuscles.contains(muscle);
      final band = macroVolumeBand(muscle);
      final optMin = math.max(4, (band.minOptimal * phaseScale).round());
      final optMax =
          math.max(optMin + 2, (band.maxOptimal * phaseScale).round());

      final pDir = plannedDirect[muscle]!;
      final pSyn = plannedSynergist[muscle]!;
      final pFrac = _round1(pDir + 0.5 * pSyn);

      final aDir = actualDirect[muscle]!;
      final aSyn = actualSynergist[muscle]!;
      final aFrac = _round1(aDir + 0.5 * aSyn);

      final effectiveHighMax = phase == TrainingPhaseType.cut
          ? math.max(optMax + 4, (band.highMax * phaseScale).round())
          : band.highMax;

      final pZone = phase == TrainingPhaseType.cut
          ? _classifyMacroWithBand(
              pFrac,
              minOptimal: optMin,
              maxOptimal: optMax,
              highMax: effectiveHighMax,
            )
          : classifyWeeklyVolume(pFrac, muscle);
      final aZone = phase == TrainingPhaseType.cut
          ? _classifyMacroWithBand(
              aFrac,
              minOptimal: optMin,
              maxOptimal: optMax,
              highMax: effectiveHighMax,
            )
          : classifyWeeklyVolume(aFrac, muscle);

      final subgroupStatuses = MuscleSubgroup.forParent(muscle).map((sg) {
        final isIgnored = ignoredSubgroups.contains(sg.name);
        final rawBias = subgroupBiases[sg.name];
        final bias = (rawBias != null && rawBias.isFinite)
            ? _round2(rawBias.clamp(0.50, 1.50))
            : 1.0;
        final sOptMin = _round1(
          (sg.optimalMinSets * bias * phaseScale).clamp(1.5, 20.0),
        );
        final sOptMax = _round1(
          math
              .max(sOptMin + 2.0, sg.optimalMaxSets * bias * phaseScale)
              .clamp(2.0, 20.0),
        );

        final spDir = plannedSubDirect[sg]!;
        final spSyn = plannedSubSyn[sg]!;
        final spFrac = _round1(spDir + 0.5 * spSyn);

        final saDir = actualSubDirect[sg]!;
        final saSyn = actualSubSyn[sg]!;
        final saFrac = _round1(saDir + 0.5 * saSyn);

        return SubgroupFractionalVolume(
          subgroup: sg,
          biasMultiplier: bias,
          isIgnored: isIgnored,
          plannedDirectSets: spDir,
          plannedSynergistSets: spSyn,
          plannedFractionalSets: spFrac,
          actualDirectSets: saDir,
          actualSynergistSets: saSyn,
          actualFractionalSets: saFrac,
          plannedZone: classifySubgroupVolume(
            spFrac,
            optMin: sOptMin,
            optMax: sOptMax,
          ),
          actualZone: classifySubgroupVolume(
            saFrac,
            optMin: sOptMin,
            optMax: sOptMax,
          ),
          optimalMinSets: sOptMin,
          optimalMaxSets: sOptMax,
        );
      }).toList(growable: false);

      final guidance = switch (pZone) {
        VolumeZone.belowMed =>
          'Below 4 fractional sets/wk MED (Pelland 2026) — add 2–4 direct sets/wk.',
        VolumeZone.building =>
          'Solid maintenance/building volume; optimal growth sweet spot is $optMin–$optMax fractional sets/wk.',
        VolumeZone.optimal =>
          'Inside the $optMin–$optMax fractional sets/wk hypertrophy sweet spot (Pelland 2026).',
        VolumeZone.highVolume =>
          'High specialization volume ($pFrac sets/wk) — monitor recovery closely.',
        VolumeZone.diminishingReturns =>
          'Above $effectiveHighMax fractional sets/wk — diminishing returns & excess fatigue risk (Baz-Valle 2022).',
      };

      return MuscleVolumeStatus(
        muscle: muscle,
        isMajorMuscle: isMajor,
        plannedDirectSets: pDir,
        plannedSynergistSets: pSyn,
        plannedFractionalSets: pFrac,
        actualDirectSets: aDir,
        actualSynergistSets: aSyn,
        actualFractionalSets: aFrac,
        plannedZone: pZone,
        actualZone: aZone,
        optimalMinSets: optMin,
        optimalMaxSets: optMax,
        guidance: guidance,
        subgroups: subgroupStatuses,
      );
    }).toList(growable: false);
  }

  VolumeZone _classifyMacroWithBand(
    double fractionalSets, {
    required int minOptimal,
    required int maxOptimal,
    required int highMax,
  }) {
    final safeSets =
        fractionalSets.isFinite ? math.max(0.0, fractionalSets) : 0.0;
    if (safeSets < 4.0) return VolumeZone.belowMed;
    if (safeSets < minOptimal) return VolumeZone.building;
    if (safeSets <= maxOptimal) return VolumeZone.optimal;
    if (safeSets <= highMax) return VolumeZone.highVolume;
    return VolumeZone.diminishingReturns;
  }

  static const Set<EquipmentType> _homeEquipment = {
    EquipmentType.dumbbell,
    EquipmentType.barbell,
    EquipmentType.bodyweight,
    EquipmentType.kettlebell,
    EquipmentType.band,
  };

  static const Set<EquipmentType> _travelEquipment = {
    EquipmentType.dumbbell,
    EquipmentType.bodyweight,
    EquipmentType.band,
  };

  /// Detects top 1–[maxSuggestions] under-dosed anatomical subgroup gaps in
  /// [activeRoutine], enforcing:
  /// - P0: hard contraindication filters ([excludedPatterns], [excludedExerciseIds])
  /// - P0: safe compound-first insert indexing (`recommendedInsertIndex`) and
  ///   evidence-based compound rest defaults (`>= 150 s` heavy lower/axial,
  ///   `>= 120 s` upper compound)
  /// - P0: same-day biomechanical redundancy blocking (never duplicate same
  ///   `primaryMuscle` + movement pattern on the same day)
  /// - P1: [ignoredSubgroups] suppression, [phase] Cut-Phase scaling,
  ///   [maxSetsPerDay] / [maxSessionMinutes] budget-constrained swap forcing,
  ///   and station-grouping / adjacency awareness.
  List<SubgroupOptimizationSuggestion> detectSubgroupGaps({
    required Routine activeRoutine,
    required List<MuscleVolumeStatus> muscleVolumes,
    required List<Exercise> catalog,
    Map<String, double> subgroupBiases = const {},
    Set<String> ignoredSubgroups = const {},
    Set<String> excludedPatterns = const {},
    Set<String> excludedExerciseIds = const {},
    List<ActiveInjury> activeInjuries = const [],
    TrainingPhaseType phase = TrainingPhaseType.maintain,
    int? maxSetsPerDay,
    int? maxSessionMinutes,
    int maxSuggestions = 3,
  }) {
    if (activeRoutine.days.isEmpty || maxSuggestions <= 0) {
      return const [];
    }

    final phaseScale = phaseVolumeMultiplier(phase);
    final allowedEquipment = switch (activeRoutine.environment) {
      RoutineEnvironment.gym ||
      RoutineEnvironment.custom =>
        EquipmentType.values.toSet(),
      RoutineEnvironment.home => _homeEquipment,
      RoutineEnvironment.hotel => _travelEquipment,
    };

    // High-impact hypertrophy priority weights (so key neglected subgroups like
    // Side Delts, Triceps Long Head, Rear Delts, Hamstrings, Upper Chest rank
    // above niche accessories when deficits are tied).
    const priorityRank = <MuscleSubgroup, double>{
      MuscleSubgroup.sideDelts: 1.35,
      MuscleSubgroup.tricepsLongHead: 1.30,
      MuscleSubgroup.rearDelts: 1.25,
      MuscleSubgroup.hamstrings: 1.25,
      MuscleSubgroup.upperChest: 1.20,
      MuscleSubgroup.quads: 1.20,
      MuscleSubgroup.lats: 1.15,
      MuscleSubgroup.calves: 1.10,
      MuscleSubgroup.rectusAbdominis: 1.10,
      MuscleSubgroup.bicepsBrachii: 1.05,
      MuscleSubgroup.glutes: 1.05,
      MuscleSubgroup.upperBack: 1.05,
      MuscleSubgroup.midLowerChest: 1.05,
      MuscleSubgroup.tricepsLateralMedial: 1.0,
      MuscleSubgroup.frontDelts: 0.90,
      MuscleSubgroup.brachialisForearms: 0.75,
      MuscleSubgroup.spinalErectors: 0.70,
      MuscleSubgroup.obliquesDeepCore: 0.65,
      MuscleSubgroup.adductorsAbductors: 0.60,
    };

    // Collect all under-dosed non-ignored subgroups.
    final gaps = <({
      SubgroupFractionalVolume status,
      double effectiveBias,
      double targetMin,
      double score,
    })>[];
    for (final mv in muscleVolumes) {
      for (final sg in mv.subgroups) {
        if (sg.isIgnored || ignoredSubgroups.contains(sg.subgroup.name)) {
          continue;
        }
        final rawBias = subgroupBiases[sg.subgroup.name];
        final effectiveBias = (rawBias != null && rawBias.isFinite)
            ? _round2(rawBias.clamp(0.50, 1.50))
            : sg.biasMultiplier;
        final rawScaledMin =
            sg.subgroup.optimalMinSets * effectiveBias * phaseScale;
        final targetMin = (rawBias != null && rawBias.isFinite)
            ? _round1(rawScaledMin.clamp(1.5, 20.0))
            : (phase == TrainingPhaseType.cut
                ? math.min(sg.optimalMinSets, _round1(rawScaledMin.clamp(1.5, 20.0)))
                : sg.optimalMinSets);
        // Suppress nags for intentionally de-prioritized (<1.0x) subgroups
        // meeting their lowered maintenance floor.
        if (effectiveBias < 0.995 &&
            sg.plannedFractionalSets + 0.49 >= rawScaledMin) {
          continue;
        }
        final deficit = targetMin - sg.plannedFractionalSets;
        if (deficit <= 0.49) continue;
        final biasBoost = effectiveBias > 1.0
            ? 1.0 + (effectiveBias - 1.0) * 2.5
            : effectiveBias;
        final basePri = priorityRank[sg.subgroup] ?? 1.0;
        final score = deficit * biasBoost * basePri;
        gaps.add((
          status: sg,
          effectiveBias: effectiveBias,
          targetMin: targetMin,
          score: score,
        ));
      }
    }

    if (gaps.isEmpty) return const [];
    gaps.sort((a, b) => b.score.compareTo(a.score));

    final suggestions = <SubgroupOptimizationSuggestion>[];
    final usedExerciseIds = <String>{};
    final usedSwapSlots = <String>{};
    final catalogById = {for (final ex in catalog) ex.id: ex};
    final macroByMuscle = {for (final mv in muscleVolumes) mv.muscle: mv};
    final plannedMacroTotals = {
      for (final mv in muscleVolumes) mv.muscle: mv.plannedFractionalSets,
    };
    final subgroupStatusByEnum = <MuscleSubgroup, SubgroupFractionalVolume>{
      for (final mv in muscleVolumes)
        for (final sg in mv.subgroups) sg.subgroup: sg,
    };
    final workingSubgroupSets = <MuscleSubgroup, double>{
      for (final mv in muscleVolumes)
        for (final sg in mv.subgroups) sg.subgroup: sg.plannedFractionalSets,
    };
    final effectiveSubgroupMin = <MuscleSubgroup, double>{
      for (final mv in muscleVolumes)
        for (final sg in mv.subgroups)
          sg.subgroup: (() {
            final rawBias = subgroupBiases[sg.subgroup.name];
            final eff = (rawBias != null && rawBias.isFinite)
                ? _round2(rawBias.clamp(0.50, 1.50))
                : sg.biasMultiplier;
            final scaled = _round1(
              (sg.subgroup.optimalMinSets * eff * phaseScale).clamp(1.5, 20.0),
            );
            if (rawBias != null && rawBias.isFinite) return scaled;
            return phase == TrainingPhaseType.cut
                ? math.min(sg.optimalMinSets, scaled)
                : sg.optimalMinSets;
          })(),
    };

    // Track projected day templates so budget caps and redundancy checks
    // stay accurate across multiple suggestions in the same pass.
    final workingDays = <String, TrainingDayTemplate>{
      for (final d in activeRoutine.days) d.id: d,
    };

    double macroMaxFor(MuscleGroup m) =>
        (macroByMuscle[m]?.optimalMaxSets ?? macroVolumeBand(m).maxOptimal)
            .toDouble();

    bool wouldExceedSecondaryCeiling(
      Exercise picked,
      int sets, {
      Exercise? replacing,
    }) {
      for (final sec in picked.secondaryMuscles.toSet()) {
        if (sec == picked.primaryMuscle) continue;
        if (!plannedMacroTotals.containsKey(sec)) continue;
        final delta = 0.5 * sets -
            (replacing != null &&
                    replacing.secondaryMuscles.contains(sec) &&
                    replacing.primaryMuscle != sec
                ? 0.5 * sets
                : 0.0);
        if (delta > 0.0 &&
            (plannedMacroTotals[sec]! + delta) > macroMaxFor(sec) + 1e-6) {
          return true;
        }
      }
      return false;
    }

    void applyProjectedDelta(Exercise ex, double setSign, int sets) {
      final prof = subgroupsForExercise(ex);
      final directSet = prof.directSubgroups.toSet();
      for (final d in directSet) {
        workingSubgroupSets[d] =
            math.max(0.0, (workingSubgroupSets[d] ?? 0.0) + setSign * sets);
      }
      for (final syn in prof.synergistSubgroups.toSet()) {
        if (directSet.contains(syn)) continue;
        workingSubgroupSets[syn] = math.max(
          0.0,
          (workingSubgroupSets[syn] ?? 0.0) + setSign * 0.5 * sets,
        );
      }
      if (plannedMacroTotals.containsKey(ex.primaryMuscle)) {
        plannedMacroTotals[ex.primaryMuscle] = math.max(
          0.0,
          plannedMacroTotals[ex.primaryMuscle]! + setSign * sets,
        );
      }
      for (final sec in ex.secondaryMuscles.toSet()) {
        if (sec == ex.primaryMuscle) continue;
        if (plannedMacroTotals.containsKey(sec)) {
          plannedMacroTotals[sec] = math.max(
            0.0,
            plannedMacroTotals[sec]! + setSign * 0.5 * sets,
          );
        }
      }
    }

    bool dayFitsBudgetForAdd(
      TrainingDayTemplate day,
      int additionalSets,
      int restSeconds,
    ) {
      if (maxSetsPerDay != null) {
        final currentSets =
            day.exercises.fold<int>(0, (sum, e) => sum + e.targetSets);
        if (currentSets >= maxSetsPerDay ||
            currentSets + additionalSets > maxSetsPerDay) {
          return false;
        }
      }
      if (maxSessionMinutes != null) {
        final currentEstimate = estimateDayDuration(day);
        if (currentEstimate.liftingMinutes >= maxSessionMinutes) {
          return false;
        }
        final projected = day.copyWith(
          exercises: [
            ...day.exercises,
            TrainingDayExercise(
              exerciseId: '_budget_probe',
              targetSets: additionalSets,
              targetReps: 10,
              restSeconds: restSeconds,
            ),
          ],
        );
        if (estimateDayDuration(projected).liftingMinutes > maxSessionMinutes) {
          return false;
        }
      }
      return true;
    }

    // Prefer high-stability cable/machine isolations + same-station flow.
    int candScore(
      Exercise ex, {
      Set<String> dayStations = const {},
      Set<String> dayExerciseIds = const {},
    }) {
      var s = 0;
      if (ex.equipment == EquipmentType.cable) s += 14;
      if (ex.equipment == EquipmentType.machine) s += 12;
      if (ex.equipment == EquipmentType.dumbbell) s += 8;
      if (isSingleJointIsolation(ex)) s += 6; // low systemic fatigue
      final station = stationTagForExercise(ex);
      // Station-grouping bonus: prefer exercises on a genuine shared physical
      // station already in the day (never generic catch-alls machine/free_weights).
      if (kSharedPhysicalStations.contains(station) &&
          dayStations.contains(station)) {
        s += 10;
      }
      // Joint-safety bonus when temporary injuries are active.
      s += InjuryLoadEngine.jointSafetyBonus(ex, activeInjuries);
      // Adjacency lock bonus (e.g. ex_calf_press immediately after ex_leg_press).
      final anchorId = kAdjacentAfterExercise[ex.id];
      if (anchorId != null && dayExerciseIds.contains(anchorId)) {
        s += 12;
      }
      // Prefer science-backed staples for specific subgroups.
      if (ex.id == 'ex_seated_leg_curl' ||
          ex.id == 'ex_bayesian_cable_curl' ||
          ex.id == 'ex_cable_lateral_raise' ||
          ex.id == 'ex_overhead_cable_extension' ||
          ex.id == 'ex_reverse_pec_deck' ||
          ex.id == 'ex_incline_db_press' ||
          ex.id == 'ex_cable_crunch') {
        s += 10;
      }
      return s;
    }

    for (final gap in gaps) {
      if (suggestions.length >= maxSuggestions) break;
      final sg = gap.status.subgroup;
      final parent = sg.parent;
      final currentSgSets =
          workingSubgroupSets[sg] ?? gap.status.plannedFractionalSets;
      final targetMin = gap.targetMin;
      final effectiveBias = gap.effectiveBias;
      // Skip if an earlier suggestion in this pass already closed this subgroup's gap.
      if (targetMin - currentSgSets <= 0.49) continue;

      final macroMax = macroMaxFor(parent);
      final currentMacroTotal = plannedMacroTotals[parent] ?? 0.0;
      final headroom = macroMax - currentMacroTotal;

      final rawDeficitSets = (targetMin - currentSgSets).ceil().clamp(2, 4);
      final biasNote = effectiveBias > 1.01
          ? ' (${effectiveBias.toStringAsFixed(2)}× priority bias)'
          : '';

      var emittedAdd = false;
      var forcedSwapDueToBudget = false;

      if (headroom >= 2.0) {
        // Parent macro has headroom: try to find a day within session budget
        // caps (`maxSetsPerDay` / `maxSessionMinutes`) for a bounded `add`.
        final baseAddSets =
            math.min(rawDeficitSets, headroom.floor()).clamp(2, 4);

        final rankedDays = workingDays.values.toList()
          ..sort((a, b) {
            int scoreDay(TrainingDayTemplate day) {
              var dScore = 20 - day.exercises.length * 2;
              final hasParentMuscle = day.exercises.any((slot) {
                final ex = catalogById[slot.exerciseId];
                return ex != null && ex.primaryMuscle == parent;
              });
              if (hasParentMuscle) dScore += 8;
              return dScore;
            }
            return scoreDay(b).compareTo(scoreDay(a));
          });

        var anyDayFitsBudget = false;
        for (final bestDay in rankedDays) {
          // If maxSetsPerDay leaves >=2 sets of remaining room (e.g. 14/16),
          // trim add sets to fit the remaining budget before falling back to swap.
          var recommendedSets = baseAddSets;
          if (maxSetsPerDay != null) {
            final currentDaySets =
                bestDay.exercises.fold<int>(0, (sum, e) => sum + e.targetSets);
            final remainingSets = maxSetsPerDay - currentDaySets;
            if (remainingSets < 2) continue;
            recommendedSets = math.min(baseAddSets, remainingSets).clamp(2, 4);
          }

          final dayIds = bestDay.exercises.map((e) => e.exerciseId).toSet();
          final dayExList = [
            for (final slot in bestDay.exercises)
              if (catalogById[slot.exerciseId] != null)
                catalogById[slot.exerciseId]!,
          ];
          final dayStations = {
            for (final ex in dayExList) stationTagForExercise(ex),
          };

          final allCandidates = catalog.where((ex) {
            if (ex.primaryMuscle != parent) return false;
            if (!allowedEquipment.contains(ex.equipment)) return false;
            if (dayIds.contains(ex.id) || usedExerciseIds.contains(ex.id)) {
              return false;
            }
            // P0.1: Hard contraindication & temporary injury filter BEFORE scoring.
            if (isExerciseContraindicated(
                  ex,
                  excludedPatterns: excludedPatterns,
                  excludedExerciseIds: excludedExerciseIds,
                ) ||
                InjuryLoadEngine.isExerciseBlockedByInjuries(
                  ex,
                  activeInjuries,
                )) {
              return false;
            }
            // P0.3: Same-day biomechanical redundancy filter.
            if (isBiomechanicallyRedundantOnDay(ex, dayExList)) {
              return false;
            }
            final prof = subgroupsForExercise(ex);
            return prof.directSubgroups.contains(sg);
          }).toList();
          if (allCandidates.isEmpty) continue;

          // Filter out candidates whose 0.5x synergist pushes a secondary macro
          // past its optimalMaxSets ceiling.
          final safeCandidates = allCandidates
              .where((ex) => !wouldExceedSecondaryCeiling(ex, recommendedSets))
              .toList();
          if (safeCandidates.isEmpty) continue;

          safeCandidates.sort(
            (a, b) => candScore(
              b,
              dayStations: dayStations,
              dayExerciseIds: dayIds,
            ).compareTo(
              candScore(
                a,
                dayStations: dayStations,
                dayExerciseIds: dayIds,
              ),
            ),
          );
          final picked = safeCandidates.first;
          final restSeconds = recommendedRestSecondsFor(picked);

          if (!dayFitsBudgetForAdd(bestDay, recommendedSets, restSeconds)) {
            continue;
          }
          anyDayFitsBudget = true;

          final anchorId = kAdjacentAfterExercise[picked.id];
          final adjacentAfter =
              (anchorId != null && dayIds.contains(anchorId)) ? anchorId : null;
          final insertIndex = computeSafeInsertIndex(
            dayExercises: bestDay.exercises,
            toInsert: picked,
            catalogById: catalogById,
            adjacentAfterExerciseId: adjacentAfter,
          );

          usedExerciseIds.add(picked.id);
          applyProjectedDelta(picked, 1.0, recommendedSets);

          final targetReps =
              ((picked.defaultRepRangeMin + picked.defaultRepRangeMax) / 2)
                  .round();

          final nextDayExercises = [...bestDay.exercises]..insert(
              insertIndex,
              TrainingDayExercise(
                exerciseId: picked.id,
                targetSets: recommendedSets,
                targetReps: targetReps,
                restSeconds: restSeconds,
              ),
            );
          workingDays[bestDay.id] = bestDay.copyWith(exercises: nextDayExercises);

          suggestions.add(
            SubgroupOptimizationSuggestion(
              subgroup: sg,
              biasMultiplier: effectiveBias,
              currentPlannedSets: currentSgSets,
              targetMinSets: targetMin,
              actionType: 'add',
              recommendedExerciseId: picked.id,
              recommendedExerciseName: picked.name,
              targetRoutineId: activeRoutine.id,
              targetDayId: bestDay.id,
              targetDayName: bestDay.name,
              recommendedSets: recommendedSets,
              recommendedReps: targetReps,
              recommendedRestSeconds: restSeconds,
              recommendedInsertIndex: insertIndex,
              adjacentAfterExerciseId: adjacentAfter,
              rationale:
                  '${sg.label} at ${_round1(currentSgSets)}/${_round1(targetMin)} sets/wk$biasNote — add ${picked.name} ($recommendedSets×$targetReps, ${restSeconds}s rest) to ${bestDay.name}.',
            ),
          );
          emittedAdd = true;
          break;
        }

        if (!emittedAdd &&
            !anyDayFitsBudget &&
            (maxSetsPerDay != null || maxSessionMinutes != null)) {
          forcedSwapDueToBudget = true;
        }
      }

      if (!emittedAdd && (headroom < 2.0 || forcedSwapDueToBudget)) {
        // Parent macro is at/above `optimalMaxSets` OR every day is at its
        // `maxSetsPerDay` / `maxSessionMinutes` budget cap: emit a volume-neutral
        // `swap`. Same-macro swaps always take priority; when budget-capped,
        // cross-macro swaps from a surplus muscle group are also allowed while
        // keeping both donor subgroup AND donor macro >= optimalMinSets.
        ({
          TrainingDayTemplate day,
          TrainingDayExercise slot,
          Exercise fromEx,
          double score,
        })? bestSwapSource;

        double macroMinFor(MuscleGroup m) =>
            (macroByMuscle[m]?.optimalMinSets ?? macroVolumeBand(m).minOptimal)
                .toDouble();

        for (final day in workingDays.values) {
          for (final slot in day.exercises) {
            final slotKey = '${day.id}:${slot.exerciseId}';
            if (usedSwapSlots.contains(slotKey)) continue;
            final ex = catalogById[slot.exerciseId];
            if (ex == null) continue;
            final sameMacro = ex.primaryMuscle == parent;
            if (!sameMacro && !forcedSwapDueToBudget) continue;

            final prof = subgroupsForExercise(ex);
            if (prof.directSubgroups.contains(sg)) continue;

            final donorDirect = prof.directSubgroups
                .where((s) => s != sg)
                .toList();
            if (donorDirect.isEmpty) continue;

            final slotEffectiveSets =
                slot.targetSets + (slot.finalSetDrop ? 1 : 0);

            // For cross-macro budget swaps, also ensure donor macro stays >= optimalMinSets
            // and target parent macro has room for the swapped-in sets.
            if (!sameMacro) {
              final donorMacroTotal = plannedMacroTotals[ex.primaryMuscle] ?? 0.0;
              final donorMacroMin = macroMinFor(ex.primaryMuscle);
              if (donorMacroTotal - slotEffectiveSets < donorMacroMin - 0.49) {
                continue;
              }
              if (currentMacroTotal + slotEffectiveSets > macroMax + 1e-6) {
                continue;
              }
            }

            var allSiblingsSafe = true;
            var maxSiblingSurplus = -double.infinity;
            var minPostSwapMargin = double.infinity;
            for (final sib in donorDirect) {
              final st = subgroupStatusByEnum[sib];
              if (st == null) continue;
              final sibSets = workingSubgroupSets[sib] ?? st.plannedFractionalSets;
              final sibMin = effectiveSubgroupMin[sib] ?? st.optimalMinSets;
              final surplus = sibSets - sibMin;
              final remainingAfter = sibSets - slotEffectiveSets;
              final postMargin = remainingAfter - sibMin;
              if (surplus <= 0.01 || remainingAfter < sibMin - 0.49) {
                allSiblingsSafe = false;
                break;
              }
              if (surplus > maxSiblingSurplus) maxSiblingSurplus = surplus;
              if (postMargin < minPostSwapMargin) minPostSwapMargin = postMargin;
            }
            if (!allSiblingsSafe || !maxSiblingSurplus.isFinite) continue;

            final swapScore =
                maxSiblingSurplus * 2.0 + minPostSwapMargin + (sameMacro ? 20.0 : 0.0);
            if (bestSwapSource == null || swapScore > bestSwapSource.score) {
              bestSwapSource = (
                day: day,
                slot: slot,
                fromEx: ex,
                score: swapScore,
              );
            }
          }
        }

        if (bestSwapSource == null) continue;

        final swapDay = bestSwapSource.day;
        final swapSlot = bestSwapSource.slot;
        final swapEffectiveSets =
            swapSlot.targetSets + (swapSlot.finalSetDrop ? 1 : 0);
        final fromEx = bestSwapSource.fromEx;
        final dayIds = swapDay.exercises.map((e) => e.exerciseId).toSet();
        final dayExList = [
          for (final slot in swapDay.exercises)
            if (catalogById[slot.exerciseId] != null)
              catalogById[slot.exerciseId]!,
        ];
        final dayStations = {
          for (final ex in dayExList) stationTagForExercise(ex),
        };

        final allCandidates = catalog.where((ex) {
          if (ex.primaryMuscle != parent) return false;
          if (!allowedEquipment.contains(ex.equipment)) return false;
          if (ex.id == fromEx.id ||
              dayIds.contains(ex.id) ||
              usedExerciseIds.contains(ex.id)) {
            return false;
          }
          // P0.1: Hard contraindication & temporary injury filter BEFORE scoring.
          if (isExerciseContraindicated(
                ex,
                excludedPatterns: excludedPatterns,
                excludedExerciseIds: excludedExerciseIds,
              ) ||
              InjuryLoadEngine.isExerciseBlockedByInjuries(
                ex,
                activeInjuries,
              )) {
            return false;
          }
          // P0.3: Same-day biomechanical redundancy filter (excluding replaced lift).
          if (isBiomechanicallyRedundantOnDay(
            ex,
            dayExList,
            excludingExerciseId: fromEx.id,
          )) {
            return false;
          }
          final prof = subgroupsForExercise(ex);
          return prof.directSubgroups.contains(sg);
        }).toList();
        if (allCandidates.isEmpty) continue;

        final safeCandidates = allCandidates
            .where(
              (ex) => !wouldExceedSecondaryCeiling(
                ex,
                swapEffectiveSets,
                replacing: fromEx,
              ),
            )
            .toList();
        if (safeCandidates.isEmpty) continue;

        safeCandidates.sort(
          (a, b) => candScore(
            b,
            dayStations: dayStations,
            dayExerciseIds: dayIds,
          ).compareTo(
            candScore(
              a,
              dayStations: dayStations,
              dayExerciseIds: dayIds,
            ),
          ),
        );
        final picked = safeCandidates.first;
        final restSeconds = math.max(
          swapSlot.restSeconds,
          recommendedRestSecondsFor(picked),
        );
        usedExerciseIds.add(picked.id);
        usedSwapSlots.add('${swapDay.id}:${swapSlot.exerciseId}');
        applyProjectedDelta(fromEx, -1.0, swapEffectiveSets);
        applyProjectedDelta(picked, 1.0, swapEffectiveSets);

        final updatedSwapExercises = [...swapDay.exercises];
        final fromIdx =
            updatedSwapExercises.indexWhere((s) => s.exerciseId == fromEx.id);
        if (fromIdx >= 0) {
          final swappedSlot = updatedSwapExercises[fromIdx]
              .copyWith(exerciseId: picked.id, restSeconds: restSeconds);
          if (isCompoundExercise(picked) && isSingleJointIsolation(fromEx)) {
            updatedSwapExercises.removeAt(fromIdx);
            final safeIdx = computeSafeInsertIndex(
              dayExercises: updatedSwapExercises,
              toInsert: picked,
              catalogById: catalogById,
            );
            updatedSwapExercises.insert(safeIdx, swappedSlot);
          } else {
            updatedSwapExercises[fromIdx] = swappedSlot;
          }
        }
        workingDays[swapDay.id] =
            swapDay.copyWith(exercises: updatedSwapExercises);

        final capReason = forcedSwapDueToBudget
            ? 'while session cap is reached'
            : 'while ${parent.label} is at its ${macroMax.round()}-set cap';

        suggestions.add(
          SubgroupOptimizationSuggestion(
            subgroup: sg,
            biasMultiplier: effectiveBias,
            currentPlannedSets: currentSgSets,
            targetMinSets: targetMin,
            actionType: 'swap',
            recommendedExerciseId: picked.id,
            recommendedExerciseName: picked.name,
            replaceExerciseId: fromEx.id,
            replaceExerciseName: fromEx.name,
            targetRoutineId: activeRoutine.id,
            targetDayId: swapDay.id,
            targetDayName: swapDay.name,
            recommendedSets: swapSlot.targetSets,
            recommendedReps: swapSlot.targetReps,
            recommendedRestSeconds: restSeconds,
            rationale:
                '${sg.label} at ${_round1(currentSgSets)}/${_round1(targetMin)} sets/wk$biasNote $capReason — swap ${fromEx.name} → ${picked.name} (${swapSlot.targetSets}×${swapSlot.targetReps}) on ${swapDay.name} (volume-neutral).',
          ),
        );
      }
    }

    return suggestions;
  }

  /// Evaluates phase-specific training rules (Murphy & Koehler 2022):
  /// during a Cut, bar weight is preserved as the muscle-retention anchor and
  /// 1 working set is trimmed before dropping weight when fatigue >= 0.55.
  PhaseTrainingDirective evaluatePhaseTrainingDirective({
    required TrainingPhaseType phase,
    required double aggregateFatigueScore,
  }) {
    final safeFatigue =
        aggregateFatigueScore.isFinite ? aggregateFatigueScore.clamp(0.0, 1.0) : 0.0;
    const rirSummary = '1–2 RIR compounds · 0–1 RIR isolations';

    if (phase == TrainingPhaseType.cut) {
      final shouldTrimSet = safeFatigue >= 0.55;
      return PhaseTrainingDirective(
        phase: phase,
        preserveBarWeightAnchor: true,
        trimWorkingSetBeforeDroppingWeight: shouldTrimSet,
        recommendedSetTrim: shouldTrimSet ? 1 : 0,
        aggregateFatigueScore: safeFatigue,
        targetRirSummary: rirSummary,
        headline: shouldTrimSet
            ? 'Cut Fatigue (${(safeFatigue * 100).round()}%): Trim 1 Set, Keep Bar Weight'
            : 'Cut Anchor: Preserve Working Bar Weight',
        rationale: shouldTrimSet
            ? 'Fatigue reached ${(safeFatigue * 100).round()}% (>=55%) in a caloric deficit. Trim 1 working set per lift BEFORE reducing bar weight to preserve mechanical tension and lean mass (Murphy & Koehler 2022).'
            : 'In a cut, treat working bar weight as your primary muscle-retention anchor. Keep intensity high ($rirSummary) and trim volume before load if fatigue climbs >=55% (Murphy & Koehler 2022).',
      );
    }

    if (phase == TrainingPhaseType.bulk) {
      return PhaseTrainingDirective(
        phase: phase,
        preserveBarWeightAnchor: false,
        trimWorkingSetBeforeDroppingWeight: false,
        recommendedSetTrim: 0,
        aggregateFatigueScore: safeFatigue,
        targetRirSummary: rirSummary,
        headline: 'Lean Bulk: Progressive Overload Focus',
        rationale:
            'Caloric surplus supports progressive load & volume accumulation inside optimal fractional weekly sets ($rirSummary).',
      );
    }

    return PhaseTrainingDirective(
      phase: phase,
      preserveBarWeightAnchor: true,
      trimWorkingSetBeforeDroppingWeight: false,
      recommendedSetTrim: 0,
      aggregateFatigueScore: safeFatigue,
      targetRirSummary: rirSummary,
      headline: 'Maintenance: Consolidate Strength & Technique',
      rationale:
          'At energy maintenance, prioritize clean progressive tension ($rirSummary) and consistent weekly fractional volume.',
    );
  }

  /// Evaluates proactive (>=6 continuous training weeks) and reactive (>=2
  /// consecutive performance-dip/high-fatigue sessions) deload triggers.
  /// Prescribes a Spiering et al. (2021) volume-halved, load-maintained deload.
  DeloadRecommendation evaluateDeload({
    required List<WorkoutSession> sessions,
    required List<Exercise> catalog,
    double? aggregateFatigueOverride,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final maxAllowedTs = clock.add(const Duration(days: 1));
    final completedSessions = sessions.where((s) {
      final ts = s.completedAt ?? s.startedAt;
      return s.completedSetCount > 0 && !ts.isAfter(maxAllowedTs);
    }).toList()
      ..sort((a, b) => (a.completedAt ?? a.startedAt)
          .compareTo(b.completedAt ?? b.startedAt));

    // 1. Count consecutive continuous training weeks since last deload / low-volume week.
    final weeklySets = <int, int>{};
    for (final s in completedSessions) {
      final ts = s.completedAt ?? s.startedAt;
      final weeksAgo = clock.difference(ts).inDays ~/ 7;
      if (weeksAgo < 0 || weeksAgo >= 16) continue;
      weeklySets[weeksAgo] = (weeklySets[weeksAgo] ?? 0) + s.completedSetCount;
    }

    // Compute median across completed prior weeks (w >= 1) when available so
    // an in-progress Week 0 does not skew the baseline.
    final priorNonZeroWeeks = [
      for (final entry in weeklySets.entries)
        if (entry.key >= 1 && entry.value > 0) entry.value,
    ]..sort();
    final allNonZeroWeeks = weeklySets.values.where((v) => v > 0).toList()
      ..sort();
    final baselineWeeks =
        priorNonZeroWeeks.isNotEmpty ? priorNonZeroWeeks : allNonZeroWeeks;
    final medianWeeklySets = baselineWeeks.isEmpty
        ? 0.0
        : baselineWeeks[baselineWeeks.length ~/ 2].toDouble();
    final lowVolumeThreshold = medianWeeklySets * 0.55;

    var consecutiveWeeks = 0;
    final week0Sets = weeklySets[0] ?? 0;
    // An in-progress Week 0 (e.g. Session 1 of 3 completed) must NEVER break
    // a 6-week completed streak; only count Week 0 if it already exceeds the
    // low-volume threshold, and always inspect completed prior weeks w >= 1.
    if (week0Sets > 0 &&
        (medianWeeklySets < 8 || week0Sets > lowVolumeThreshold)) {
      consecutiveWeeks++;
    }
    for (var w = 1; w < 16; w++) {
      final sets = weeklySets[w] ?? 0;
      if (sets <= 0 || (medianWeeklySets >= 8 && sets <= lowVolumeThreshold)) {
        break;
      }
      consecutiveWeeks++;
    }

    // 2. Detect reactive fatigue / performance dip across consecutive recent sessions.
    var consecutiveFatigueSessions = 0;
    var streakActive = true;
    var recentFatigueSum = 0.0;
    var recentFatigueCount = 0;
    final recentTail = completedSessions.length > 6
        ? completedSessions.sublist(completedSessions.length - 6)
        : completedSessions;

    for (var i = recentTail.length - 1; i >= 0; i--) {
      final s = recentTail[i];
      var workingSets = 0;
      var completedWorking = 0;
      var hitTarget = 0;
      var rpeSum = 0.0;
      var rpeCount = 0;

      for (final log in s.exercises) {
        final wSets = log.sets.where((st) => !st.isWarmup).toList();
        final anyAttempt =
            wSets.any((st) => st.completed || (st.actualReps ?? 0) > 0);
        if (!anyAttempt) continue;
        for (final st in wSets) {
          workingSets++;
          if (st.completed) {
            completedWorking++;
            if (st.effectiveReps >= st.targetReps) hitTarget++;
          }
          if (st.rpe != null && st.rpe!.isFinite) {
            rpeSum += st.rpe!.clamp(1.0, 10.0);
            rpeCount++;
          }
        }
      }

      if (workingSets == 0) continue;
      final compRate = completedWorking / workingSets;
      final hitRate = completedWorking > 0 ? hitTarget / completedWorking : 0.0;
      final avgRpe = rpeCount > 0 ? rpeSum / rpeCount : null;

      var sessionFatigue = 0.0;
      if (compRate < 0.85) sessionFatigue += (0.85 - compRate) * 1.4;
      if (hitRate < 0.80) sessionFatigue += (0.80 - hitRate) * 0.9;
      if (avgRpe != null && avgRpe >= 8.8) {
        sessionFatigue += ((avgRpe - 8.5) / 1.5) * 0.45;
      }
      sessionFatigue = sessionFatigue.clamp(0.0, 1.0);

      if (recentFatigueCount < 3) {
        recentFatigueSum += sessionFatigue;
        recentFatigueCount++;
      }

      final isDipSession =
          compRate < 0.80 || hitRate < 0.70 || (avgRpe != null && avgRpe >= 9.2) || sessionFatigue >= 0.55;
      if (streakActive) {
        if (isDipSession) {
          consecutiveFatigueSessions++;
        } else {
          streakActive = false;
        }
      }
    }

    final aggregateFatigue = (aggregateFatigueOverride != null &&
            aggregateFatigueOverride.isFinite)
        ? aggregateFatigueOverride.clamp(0.0, 1.0)
        : (recentFatigueCount > 0 ? recentFatigueSum / recentFatigueCount : 0.0);

    final proactive = consecutiveWeeks >= 6;
    final reactive = consecutiveFatigueSessions >= 2 || aggregateFatigue >= 0.65;
    final recommended = proactive || reactive;

    final triggerType = switch ((proactive, reactive)) {
      (true, true) => 'proactive_and_reactive',
      (true, false) => 'proactive',
      (false, true) => 'reactive',
      (false, false) => 'none',
    };

    final headline = switch (triggerType) {
      'proactive_and_reactive' =>
        'Deload Week Recommended ($consecutiveWeeks wks continuous + fatigue dip)',
      'proactive' =>
        'Proactive Deload Window ($consecutiveWeeks Continuous Weeks)',
      'reactive' => consecutiveFatigueSessions >= 2
          ? 'Reactive Deload Triggered ($consecutiveFatigueSessions Consecutive High-Fatigue Sessions)'
          : 'Reactive Deload Triggered (Elevated Fatigue ${(aggregateFatigue * 100).round()}%)',
      _ => 'Training Ready — No Deload Needed ($consecutiveWeeks/6 wks)',
    };

    final protocolSummary = recommended
        ? 'Volume-halved, load-maintained deload (Spiering et al. 2021): cut working sets by 50%, KEEP your working weight on the bar, and stop each set at 3–4 RIR for 1 week.'
        : 'Continue normal progressive loading ($consecutiveWeeks continuous weeks logged; proactive deload window opens at 6+ weeks or after 2+ consecutive performance dips).';

    return DeloadRecommendation(
      isDeloadRecommended: recommended,
      triggerType: triggerType,
      consecutiveTrainingWeeks: consecutiveWeeks,
      consecutiveFatigueSessions: consecutiveFatigueSessions,
      aggregateFatigueScore: _round2(aggregateFatigue),
      volumeMultiplier: recommended ? 0.50 : 1.0,
      maintainBarWeight: true,
      targetRirLabel: recommended ? '3–4 RIR' : '1–2 RIR',
      headline: headline,
      protocolSummary: protocolSummary,
      citation:
          'Spiering et al. (2021) JSCR — volume-halved (50% sets), load-maintained deload at 3–4 RIR',
    );
  }

  /// Computes evidence-based daily nutrition, protein (FFM-based in Cut when
  /// BF% is available), hormonal fat floors, carbs, weekly scale rate, and
  /// ergogenic supplement targets.
  NutritionPhaseTargets computeNutritionTargets({
    required UserProfile profile,
    required TrainingPhaseType phase,
    BodyMetricEntry? latestBodyMetric,
    int weeklyTrainingDays = 4,
    int? effectiveTdeeKcal,
    bool isAdaptiveTdeeCalibrated = false,
  }) {
    final hasValidMetricWeight = latestBodyMetric != null &&
        latestBodyMetric.weightKg.isFinite &&
        latestBodyMetric.weightKg > 0;
    final weightKg =
        hasValidMetricWeight ? latestBodyMetric.weightKg.clamp(35.0, 220.0) : 75.0;
    final bodyFatPct = (hasValidMetricWeight &&
            latestBodyMetric.bodyFatPercent != null &&
            latestBodyMetric.bodyFatPercent!.isFinite)
        ? latestBodyMetric.bodyFatPercent!.clamp(3.0, 60.0)
        : null;
    final ffmKg = bodyFatPct != null
        ? double.parse((weightKg * (1.0 - bodyFatPct / 100.0)).toStringAsFixed(1))
        : null;

    final safeHeightCm =
        profile.heightCm.isFinite ? profile.heightCm.clamp(120.0, 230.0) : 175.0;
    final safeAge = profile.age.clamp(16, 95);

    // Estimate BMR: Katch-McArdle when FFM is known, Mifflin-St Jeor otherwise.
    final rawBmr = ffmKg != null
        ? 370.0 + (21.6 * ffmKg)
        : (10.0 * weightKg) +
            (6.25 * safeHeightCm) -
            (5.0 * safeAge) +
            (profile.sex == BiologicalSex.male ? 5.0 : -161.0);
    final bmr = rawBmr.isFinite ? rawBmr : 1650.0;
    final activityFactor = switch (weeklyTrainingDays.clamp(1, 7)) {
      <= 2 => 1.42,
      3 => 1.50,
      4 => 1.55,
      5 => 1.60,
      _ => 1.65,
    };
    final formulaMaintenanceKcal =
        (bmr * activityFactor).round().clamp(1400, 5500);
    final useAdaptive =
        isAdaptiveTdeeCalibrated && effectiveTdeeKcal != null && effectiveTdeeKcal > 0;
    final maintenanceKcal = useAdaptive
        ? effectiveTdeeKcal.clamp(1200, 5500)
        : formulaMaintenanceKcal;

    final int calorieDelta;
    final int targetKcal;
    final int proteinMinG;
    final int proteinMaxG;
    final int proteinTargetG;
    final bool usedFfm;
    final String proteinBasis;
    final int fatMinG;
    final int fatTargetG;
    final int fatFloorG;
    final String scaleRateLabel;
    final String rationale;

    // When BF% is unknown on high-BMI lifters (BMI > 27), scale g/kg BW
    // protein off an adjusted reference mass to prevent adipose-inflated
    // hyper-protein targets (>=35% kcal drops testosterone, Whittaker 2022).
    final heightM = safeHeightCm / 100.0;
    final bmi = weightKg / (heightM * heightM);
    final w25 = 25.0 * heightM * heightM;
    final proteinMassKg =
        (ffmKg == null && bmi > 27.0) ? w25 + 0.25 * (weightKg - w25) : weightKg;

    switch (phase) {
      case TrainingPhaseType.bulk:
        calorieDelta = (maintenanceKcal * 0.075).round().clamp(150, 300);
        targetKcal = maintenanceKcal + calorieDelta;
        usedFfm = false;
        proteinMinG = (proteinMassKg * 1.6).round();
        proteinMaxG = (proteinMassKg * 2.0).round();
        proteinTargetG = (proteinMassKg * 1.8).round();
        proteinBasis = '1.6–2.0 g/kg BW (Morton et al. 2018)';
        fatFloorG = (weightKg * 0.7).round();
        fatMinG = math.max(fatFloorG, (targetKcal * 0.25 / 9.0).round());
        fatTargetG = math.max(fatFloorG, (targetKcal * 0.275 / 9.0).round());
        scaleRateLabel = '+0.10–0.25% BW/wk';
        rationale =
            'Conservative +5–10% lean-bulk surplus (+$calorieDelta kcal/day) maximizes hypertrophy while minimizing fat gain; protein at 1.6–2.0 g/kg BW and fats at 25–30% (>=0.7 g/kg).';

      case TrainingPhaseType.cut:
        final sexFloorKcal = profile.sex == BiologicalSex.male ? 1500 : 1200;
        final minSafeKcal = math.min(sexFloorKcal, maintenanceKcal);
        final rawDeficit = (maintenanceKcal * 0.16).round().clamp(300, 500);
        targetKcal = math.max(minSafeKcal, maintenanceKcal - rawDeficit);
        calorieDelta = targetKcal - maintenanceKcal;
        if (ffmKg != null) {
          usedFfm = true;
          proteinMinG = (ffmKg * 2.3).round();
          proteinMaxG = (ffmKg * 3.1).round();
          proteinTargetG = (ffmKg * 2.7).round();
          proteinBasis = '2.3–3.1 g/kg FFM (Helms et al. 2014)';
        } else {
          usedFfm = false;
          proteinMinG = (proteinMassKg * 2.0).round();
          proteinMaxG = (proteinMassKg * 2.4).round();
          proteinTargetG = (proteinMassKg * 2.2).round();
          proteinBasis = '2.0–2.4 g/kg BW (Helms et al. 2014; Buechel et al. 2025)';
        }
        fatFloorG = (weightKg * 0.6).round();
        fatMinG = math.max(fatFloorG, (targetKcal * 0.20 / 9.0).round());
        fatTargetG = math.max(fatMinG, (targetKcal * 0.22 / 9.0).round());
        scaleRateLabel = '-0.50–1.00% BW/wk';
        rationale =
            'Controlled $calorieDelta kcal/day deficit (-300 to -500 kcal) with elevated protein ($proteinBasis) to protect lean mass (Murphy & Koehler 2022) and fats >=20% / >=0.6 g/kg hormonal floor (Whittaker & Wu 2021).';

      case TrainingPhaseType.maintain:
        calorieDelta = 0;
        targetKcal = maintenanceKcal;
        usedFfm = false;
        proteinMinG = (proteinMassKg * 1.8).round();
        proteinMaxG = (proteinMassKg * 2.2).round();
        proteinTargetG = (proteinMassKg * 2.0).round();
        proteinBasis =
            '1.8–2.2 g/kg BW (Morton et al. 2018; Murphy & Koehler 2022)';
        fatFloorG = (weightKg * 0.7).round();
        fatMinG = math.max(fatFloorG, (targetKcal * 0.23 / 9.0).round());
        fatTargetG = math.max(fatFloorG, (targetKcal * 0.25 / 9.0).round());
        scaleRateLabel = '±0.20% BW/wk';
        rationale =
            'Energy maintenance (0% delta) with 1.8–2.2 g/kg BW protein and ~25% dietary fats supports strength consolidation and body recomposition.';
    }

    final remainingKcal = targetKcal - (proteinTargetG * 4) - (fatTargetG * 9);
    final carbsTargetG = math.max(50, (remainingKcal / 4.0).round());

    final caffMin = (weightKg * 2.0).round().clamp(70, 400);
    final caffMax = (weightKg * 3.0).round().clamp(caffMin, 400);
    final ergogenics = ErgogenicGuidance(
      creatineGramsPerDayMin: 3.0,
      creatineGramsPerDayMax: 5.0,
      caffeineMgMin: caffMin,
      caffeineMgMax: caffMax,
      caffeineMaxDailyMg: 400,
      caffeineSleepCutoffHours: '>8–12h pre-bed',
      summary:
          'Creatine monohydrate 3–5 g/day daily (Burke 2023); Caffeine $caffMin–$caffMax mg (2–3 mg/kg, <=400 mg cap) pre-workout, >8–12h before sleep (Grgic 2020).',
    );

    return NutritionPhaseTargets(
      phase: phase,
      referenceWeightKg: _round1(weightKg),
      fatFreeMassKg: ffmKg,
      usedFfmForProtein: usedFfm,
      estimatedMaintenanceKcal: maintenanceKcal,
      usedAdaptiveTdee: useAdaptive,
      formulaPriorMaintenanceKcal: formulaMaintenanceKcal,
      calorieDeltaKcal: calorieDelta,
      targetCaloriesKcal: targetKcal,
      proteinMinGrams: proteinMinG,
      proteinMaxGrams: proteinMaxG,
      proteinTargetGrams: proteinTargetG,
      proteinBasisLabel: proteinBasis,
      fatMinGrams: fatMinG,
      fatTargetGrams: fatTargetG,
      fatFloorGrams: fatFloorG,
      carbsTargetGrams: carbsTargetG,
      weeklyScaleRateLabel: scaleRateLabel,
      ergogenics: ergogenics,
      rationale: rationale,
    );
  }

  /// Generates the full [HypertrophyScienceReport] combining fractional weekly
  /// volume, phase-aware cut/bulk directives, strategic deload status, and
  /// nutrition/ergogenic targets.
  HypertrophyScienceReport generateReport({
    required Routine activeRoutine,
    required List<WorkoutSession> sessions,
    required List<Exercise> catalog,
    required UserProfile userProfile,
    required String rawTrainingPhase,
    BodyMetricEntry? latestBodyMetric,
    Map<String, double> subgroupBiases = const {},
    Set<String> ignoredSubgroups = const {},
    int? maxSetsPerDay,
    int? maxSessionMinutes,
    int? effectiveTdeeKcal,
    bool isAdaptiveTdeeCalibrated = false,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final phase = TrainingPhaseType.parse(rawTrainingPhase);
    final muscleVolumes = computeFractionalWeeklyVolume(
      activeRoutine: activeRoutine,
      sessions: sessions,
      catalog: catalog,
      subgroupBiases: subgroupBiases,
      ignoredSubgroups: ignoredSubgroups,
      phase: phase,
      now: clock,
    );
    final subgroupSuggestions = detectSubgroupGaps(
      activeRoutine: activeRoutine,
      muscleVolumes: muscleVolumes,
      catalog: catalog,
      subgroupBiases: subgroupBiases,
      ignoredSubgroups: ignoredSubgroups,
      excludedPatterns: userProfile.excludedPatterns.toSet(),
      excludedExerciseIds: userProfile.excludedExerciseIds.toSet(),
      activeInjuries: userProfile.activeInjuries,
      phase: phase,
      maxSetsPerDay: maxSetsPerDay,
      maxSessionMinutes: maxSessionMinutes,
    );
    final dayDurationEstimates = activeRoutine.days
        .map(estimateDayDuration)
        .toList(growable: false);
    final deload = evaluateDeload(
      sessions: sessions,
      catalog: catalog,
      now: clock,
    );
    final phaseDirective = evaluatePhaseTrainingDirective(
      phase: phase,
      aggregateFatigueScore: deload.aggregateFatigueScore,
    );
    final nutrition = computeNutritionTargets(
      profile: userProfile,
      phase: phase,
      latestBodyMetric: latestBodyMetric,
      weeklyTrainingDays: activeRoutine.days.length.clamp(1, 7),
      effectiveTdeeKcal: effectiveTdeeKcal,
      isAdaptiveTdeeCalibrated: isAdaptiveTdeeCalibrated,
    );

    final totalPlanned = _round1(
      muscleVolumes.fold<double>(0.0, (s, m) => s + m.plannedFractionalSets),
    );
    final totalActual = _round1(
      muscleVolumes.fold<double>(0.0, (s, m) => s + m.actualFractionalSets),
    );

    return HypertrophyScienceReport(
      evaluatedAt: clock,
      phase: phase,
      rawPhaseLabel: rawTrainingPhase,
      muscleVolumes: muscleVolumes,
      totalPlannedWeeklySets: totalPlanned,
      totalActualLast7dSets: totalActual,
      phaseDirective: phaseDirective,
      deload: deload,
      nutrition: nutrition,
      citations: scientificCitations,
      subgroupSuggestions: subgroupSuggestions,
      subgroupBiases: Map.unmodifiable(subgroupBiases),
      ignoredSubgroups: Set.unmodifiable(ignoredSubgroups),
      dayDurationEstimates: dayDurationEstimates,
    );
  }
}

double _round1(double v) =>
    v.isFinite ? double.parse(v.toStringAsFixed(1)) : 0.0;

double _round2(double v) =>
    v.isFinite ? double.parse(v.toStringAsFixed(2)) : 0.0;

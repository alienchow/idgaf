import 'dart:math' as math;

import '../models/agent_models.dart';
import '../models/exercise.dart';
import '../models/prediction.dart';
import '../models/user_profile.dart';
import '../models/workout.dart';
import 'injury_load_engine.dart';
import 'plate_loader_engine.dart';

/// Historical observation extracted from a completed or attempted working set.
class HistoricalSetObservation {
  const HistoricalSetObservation({
    required this.timestamp,
    required this.weightKg,
    required this.targetReps,
    required this.actualReps,
    required this.completed,
    this.rpe,
  });

  final DateTime timestamp;
  final double weightKg;
  final int targetReps;
  final int actualReps;
  final bool completed;
  final double? rpe;
}

/// Science- and AI-prescribed warm-up ramp set with targeted rest interval.
class WarmupSetPrescription {
  const WarmupSetPrescription({
    required this.weightKg,
    required this.reps,
    required this.restSeconds,
    required this.rationale,
  });

  final double weightKg;
  final int reps;
  final int restSeconds;
  final String rationale;
}

/// Complete AI warm-up decision for an exercise at a specific workout step,
/// including rationale even when 0 warm-up sets are prescribed to prevent
/// performance-reducing junk fatigue.
class WarmupPlan {
  const WarmupPlan({
    required this.sets,
    required this.rationale,
    this.firstSetLagDetected = false,
  });

  final List<WarmupSetPrescription> sets;
  final String rationale;
  final bool firstSetLagDetected;
}

/// Per-set working target produced by [ProgressionEngine.predictWorkingSetSequence],
/// incorporating personal intra-exercise fatigue decay, rest-interval recovery
/// (Singer et al., 2024), intra-session prior-exercise fatigue, and automatic
/// real-increment back-off to preserve the target hypertrophy rep range at the
/// prescribed RIR (Robinson et al., 2024; Refalo et al., 2023).
class SequentialSetTarget {
  const SequentialSetTarget({
    required this.setIndex,
    required this.weightKg,
    required this.targetReps,
    required this.targetRirLabel,
    required this.predictedFatigueDropPct,
    required this.isBackoffForRepRange,
    required this.rationale,
  });

  /// 0-based working set index (0 = Set 1, 1 = Set 2, ...).
  final int setIndex;

  /// Realistic equipment-snapped load in kg for this working set.
  final double weightKg;

  /// Fatigue-adjusted target reps staying within the target rep band.
  final int targetReps;

  /// Prescribed proximity to failure (e.g. '1–2 RIR', '0–1 RIR', '3–4 RIR').
  final String targetRirLabel;

  /// Cumulative predicted fatigue drop (%) relative to a fresh Set 1.
  final double predictedFatigueDropPct;

  /// True when load was stepped down by 1–2 real equipment increments so the
  /// lifter remains inside their target rep floor under cumulative fatigue.
  final bool isBackoffForRepRange;

  /// Human-readable coaching rationale for this working set.
  final String rationale;

  /// 1-based working set number (1, 2, 3, ...).
  int get setNumber => setIndex + 1;

  Map<String, dynamic> toJson() => {
        'setIndex': setIndex,
        'setNumber': setNumber,
        'weightKg': weightKg,
        'targetReps': targetReps,
        'targetRirLabel': targetRirLabel,
        'predictedFatigueDropPct': predictedFatigueDropPct,
        'isBackoffForRepRange': isBackoffForRepRange,
        'rationale': rationale,
      };
}

/// On-device Machine Learning progression engine.
///
/// Combines:
/// 1. Blended Epley + Brzycki physiological priors for 1RM and intensity curves.
/// 2. Online recency-weighted ridge regression fitting each user's personalized
///    per-exercise strength-endurance slope `b` (RIR-consistent intensity vs. reps).
/// 3. Exponentially Weighted Moving Average (EWMA) e1RM momentum.
/// 4. Fatigue & deload detection from completion rates, RPE, and e1RM trend.
/// 5. Dynamic desired-rep recalculation with monotonic weight scaling,
///    equipment plate snapping, completion probability, and human rationale.
class ProgressionEngine {
  const ProgressionEngine({
    this.recencyHalfLifeDays = 21.0,
    this.ridgeLambda = 4.0,
    this.priorSlopePerRep = 0.029,
    this.minProgressionConfidence = defaultMinProgressionConfidence,
  });

  /// Strict 90% completion confidence threshold required before any upward
  /// load progression may be recommended (prevents ego-lifting injuries).
  static const double defaultMinProgressionConfidence = 0.90;

  /// Fallback reference bodyweight (kg) used only for cold-start scaling when
  /// the user has not logged a body weight yet.
  static const double defaultBodyWeightKg = 75.0;

  final double recencyHalfLifeDays;
  final double ridgeLambda;
  final double priorSlopePerRep;
  final double minProgressionConfidence;

  double _rirFromRpe(double? rpe) {
    if (rpe == null || !rpe.isFinite) return 1.0;
    return (10.0 - rpe.clamp(6.0, 10.0)).clamp(0.0, 4.0);
  }

  /// Blended Epley + Brzycki 1RM estimate, optionally adjusted for RPE (RIR).
  double estimate1Rm(double weightKg, int reps, {double? rpe}) {
    if (!weightKg.isFinite || weightKg <= 0) return 0.0;
    final clampedReps = reps.clamp(1, 50);
    final rir = _rirFromRpe(rpe);
    final effectiveReps = (clampedReps + rir).clamp(1.0, 40.0);

    if (effectiveReps <= 1.0) return weightKg;

    final epley = weightKg * (1.0 + effectiveReps / 30.0);
    final brzyckiReps = math.min(effectiveReps, 20.0);
    final brzycki = weightKg * (36.0 / (37.0 - brzyckiReps));
    final brzyckiWeight = effectiveReps <= 12.0
        ? 0.5
        : (0.5 * math.exp(-(effectiveReps - 12.0) / 8.0)).clamp(0.0, 0.5);
    return epley * (1.0 - brzyckiWeight) + brzycki * brzyckiWeight;
  }

  /// Prior relative intensity I(r) = weight / 1RM at [reps] (strictly decreasing).
  double priorIntensityForReps(int reps) {
    final r = reps.clamp(1, 50).toDouble();
    if (r <= 1.0) return 1.0;
    final epleyInv = 1.0 / (1.0 + r / 30.0);
    final brzyckiInv = r <= 20.0 ? (37.0 - r) / 36.0 : 17.0 / 36.0 * (20.0 / r);
    final wB = r <= 12.0 ? 0.5 : (0.5 * math.exp(-(r - 12.0) / 8.0));
    return (epleyInv * (1.0 - wB) + brzyckiInv * wB).clamp(0.25, 1.0);
  }

  /// Personalized relative intensity using ridge-regularized slope [slope].
  /// Anchored at I(1) = 1.0 and guaranteed strictly decreasing with [reps].
  double personalizedIntensityForReps(int reps, double slope) {
    final r = reps.clamp(1, 50).toDouble();
    if (r <= 1.0) return 1.0;
    final safeSlope = slope.isFinite ? slope.clamp(0.014, 0.048) : priorSlopePerRep;
    final curve = 1.0 / (1.0 + safeSlope * (r - 1.0));
    final prior = priorIntensityForReps(reps);
    return (0.75 * curve + 0.25 * prior).clamp(0.22, 1.0);
  }

  /// Fits personalized per-rep endurance slope via weighted ridge regression
  /// shrinking toward [priorSlopePerRep], using RIR-adjusted effective reps
  /// consistent with [reference1Rm].
  ({double slope, double confidence}) fitPersonalizedSlope(
    List<HistoricalSetObservation> completedWeightedSets,
    double reference1Rm,
    DateTime now,
  ) {
    if (completedWeightedSets.length < 2 ||
        !reference1Rm.isFinite ||
        reference1Rm <= 0) {
      return (slope: priorSlopePerRep, confidence: 0.0);
    }

    // Identify each day's top weight so drop-sets (e.g. 35 -> 25 -> 17.5 -> 10 kg)
    // do not distort the personalized strength-endurance slope.
    final topWeightByDay = <DateTime, double>{};
    for (final obs in completedWeightedSets) {
      if (!obs.weightKg.isFinite || obs.weightKg <= 0) continue;
      final day =
          DateTime(obs.timestamp.year, obs.timestamp.month, obs.timestamp.day);
      final prev = topWeightByDay[day] ?? 0.0;
      if (obs.weightKg > prev) topWeightByDay[day] = obs.weightKg;
    }

    final workingSets = completedWeightedSets.where((obs) {
      final day =
          DateTime(obs.timestamp.year, obs.timestamp.month, obs.timestamp.day);
      final dayTop = topWeightByDay[day] ?? obs.weightKg;
      return dayTop <= 0 || obs.weightKg >= dayTop * 0.70;
    }).toList();

    final distinctReps = workingSets.map((s) => s.actualReps).toSet();

    var numSum = ridgeLambda * priorSlopePerRep;
    var denSum = ridgeLambda;
    var effectiveWeight = 0.0;

    for (final obs in workingSets) {
      if (!obs.weightKg.isFinite || obs.weightKg <= 0 || obs.actualReps < 2) {
        continue;
      }
      final rir = _rirFromRpe(obs.rpe);
      final effectiveReps = (obs.actualReps + rir).clamp(2.0, 40.0);
      final intensity = (obs.weightKg / reference1Rm).clamp(0.25, 0.99);
      final x = effectiveReps - 1.0;
      final y = (1.0 / intensity) - 1.0;
      if (!y.isFinite || y <= 0 || y > 3.5) continue;

      final daysAgo =
          math.max(0.0, now.difference(obs.timestamp).inHours / 24.0);
      final recencyW = math.exp(-daysAgo * math.ln2 / recencyHalfLifeDays);
      numSum += recencyW * x * y;
      denSum += recencyW * x * x;
      effectiveWeight += recencyW;
    }

    final rawSlope = denSum > 0 ? numSum / denSum : priorSlopePerRep;
    final clampedSlope =
        rawSlope.isFinite ? rawSlope.clamp(0.014, 0.048) : priorSlopePerRep;

    final diversityBoost = distinctReps.length >= 2 ? 1.0 : 0.45;
    final confidence =
        ((1.0 - math.exp(-effectiveWeight / 6.0)) * diversityBoost)
            .clamp(0.0, 0.98);
    return (slope: clampedSlope, confidence: confidence);
  }

  /// Extracts chronological working-set observations for [exerciseId] across
  /// ALL sessions (preserving history seamlessly across routine switches).
  List<HistoricalSetObservation> extractObservations(
    String exerciseId,
    List<WorkoutSession> sessions,
  ) {
    final result = <HistoricalSetObservation>[];
    final sorted = [...sessions]
      ..sort((a, b) => a.startedAt.compareTo(b.startedAt));

    for (final session in sorted) {
      for (final log in session.exercises) {
        if (log.exerciseId != exerciseId) continue;
        for (final set in log.sets) {
          if (set.isWarmup) continue;
          final safeWeight =
              set.weightKg.isFinite ? set.weightKg.clamp(0.0, 500.0) : 0.0;
          final safeRpe =
              set.rpe != null && set.rpe!.isFinite ? set.rpe!.clamp(1.0, 10.0) : null;
          result.add(
            HistoricalSetObservation(
              timestamp: session.completedAt ?? session.startedAt,
              weightKg: safeWeight,
              targetReps: set.targetReps.clamp(1, 50),
              actualReps: (set.actualReps ?? (set.completed ? set.targetReps : 0))
                  .clamp(0, 100),
              completed: set.completed,
              rpe: safeRpe,
            ),
          );
        }
      }
    }
    return result;
  }

  /// Snaps a raw weight in kg to the nearest realistic commercial-gym equipment
  /// increment (never returning absurd fractional weights like 6.35 kg).
  ///
  /// When [baseWeightKg] is provided for a plate-loaded exercise, snaps to an
  /// exact achievable `baseWeightKg + loadedPlates` load via
  /// [PlateLoaderEngine] (with exact distance ties broken in favor of fewer
  /// total plates).
  double snapWeightKg(
    double weightKg,
    Exercise exercise, {
    double? baseWeightKg,
  }) {
    if (!weightKg.isFinite || weightKg <= 0) {
      return 0.0;
    }
    if (exercise.isBodyweight && exercise.id != 'ex_weighted_dip') {
      return 0.0;
    }
    final clamped = weightKg.clamp(0.0, 500.0);

    if (baseWeightKg != null && baseWeightKg.isFinite) {
      final profile = PlateLoaderEngine.profileFor(exercise);
      if (profile.isPlateLoaded) {
        return PlateLoaderEngine.snapWeightKg(
          clamped,
          baseWeightKg: baseWeightKg,
          isSymmetric: profile.isSymmetric,
          plates: profile.availablePlatesKg,
        );
      }
    }

    if (exercise.equipment == EquipmentType.dumbbell) {
      // Commercial rack: 2, 4, 6, 8, 10, 12.5, 15, 17.5, 20, 22.5, 25...
      if (clamped <= 10.0) {
        final snapped = (clamped / 2.0).round() * 2.0;
        return double.parse(snapped.clamp(2.0, 10.0).toStringAsFixed(2));
      }
      final snapped = (clamped / 2.5).round() * 2.5;
      return double.parse(snapped.clamp(10.0, 500.0).toStringAsFixed(2));
    }

    if (exercise.equipment == EquipmentType.kettlebell) {
      final snapped = (clamped / 4.0).round() * 4.0;
      return double.parse(snapped.clamp(8.0, 500.0).toStringAsFixed(2));
    }

    final inc = weightIncrementKgFor(exercise, referenceWeightKg: clamped);
    if (inc <= 0) {
      return 0.0;
    }
    final snapped = (clamped / inc).round() * inc;
    return double.parse(snapped.clamp(inc, 500.0).toStringAsFixed(2));
  }

  /// Snaps a raw weight in kg DOWN to the nearest realistic equipment increment
  /// so safety ceilings are never exceeded by rounding up.
  double snapDownWeightKg(
    double weightKg,
    Exercise exercise, {
    double? baseWeightKg,
  }) {
    if (!weightKg.isFinite || weightKg <= 0) {
      return 0.0;
    }
    if (exercise.isBodyweight && exercise.id != 'ex_weighted_dip') {
      return 0.0;
    }
    final clamped = weightKg.clamp(0.0, 500.0);

    if (baseWeightKg != null && baseWeightKg.isFinite) {
      final profile = PlateLoaderEngine.profileFor(exercise);
      if (profile.isPlateLoaded) {
        return PlateLoaderEngine.snapDownWeightKg(
          clamped,
          baseWeightKg: baseWeightKg,
          isSymmetric: profile.isSymmetric,
          plates: profile.availablePlatesKg,
        );
      }
    }

    if (exercise.equipment == EquipmentType.dumbbell) {
      if (clamped < 10.0) {
        final snapped = (clamped / 2.0).floor() * 2.0;
        return double.parse((snapped <= 0 ? 2.0 : snapped).clamp(2.0, 10.0).toStringAsFixed(2));
      }
      final snapped = (clamped / 2.5).floor() * 2.5;
      return double.parse(snapped.clamp(10.0, 500.0).toStringAsFixed(2));
    }

    if (exercise.equipment == EquipmentType.kettlebell) {
      final snapped = (clamped / 4.0).floor() * 4.0;
      return double.parse(snapped.clamp(8.0, 500.0).toStringAsFixed(2));
    }

    final inc = weightIncrementKgFor(exercise, referenceWeightKg: clamped);
    if (inc <= 0) {
      return 0.0;
    }
    final snapped = (clamped / inc).floor() * inc;
    if (snapped <= 0) return inc;
    return double.parse(snapped.clamp(inc, 500.0).toStringAsFixed(2));
  }

  /// Steps [weightKg] UP by exactly 1 realistic equipment increment, handling
  /// variable-increment racks such as commercial dumbbells (8 -> 10 -> 12.5)
  /// and plate-loaded base-weight offsets (e.g. 47 -> 52 -> 57 kg sled, or
  /// 0 -> 5 kg for a 0 kg plates-only preset).
  double stepUpWeightKg(
    double weightKg,
    Exercise exercise, {
    double? baseWeightKg,
  }) {
    if (!weightKg.isFinite || weightKg < 0) return 0.0;
    if (exercise.isBodyweight && exercise.id != 'ex_weighted_dip') return 0.0;
    if (baseWeightKg != null && baseWeightKg.isFinite) {
      final profile = PlateLoaderEngine.profileFor(exercise);
      if (profile.isPlateLoaded) {
        final sanitizedBase =
            PlateLoaderEngine.sanitizeBaseWeightKg(baseWeightKg);
        if (weightKg < sanitizedBase - 1e-6) {
          return sanitizedBase;
        }
        return PlateLoaderEngine.stepUpWeightKg(
          weightKg,
          baseWeightKg: sanitizedBase,
          isSymmetric: profile.isSymmetric,
          plates: profile.availablePlatesKg,
        );
      }
    }
    if (weightKg <= 0) return 0.0;
    final base = snapWeightKg(weightKg, exercise);
    final inc = weightIncrementKgFor(exercise, referenceWeightKg: base);
    if (inc <= 0) return base;
    return snapWeightKg(base + inc, exercise);
  }

  /// Steps [weightKg] DOWN by exactly 1 realistic equipment increment, handling
  /// variable-increment racks such as commercial dumbbells (12.5 -> 10 -> 8)
  /// and never collapsing below the minimum equipment load (or empty sled/bar
  /// base weight when [baseWeightKg] is provided).
  double stepDownWeightKg(
    double weightKg,
    Exercise exercise, {
    double? baseWeightKg,
  }) {
    if (!weightKg.isFinite || weightKg < 0) return 0.0;
    if (exercise.isBodyweight && exercise.id != 'ex_weighted_dip') return 0.0;
    if (baseWeightKg != null && baseWeightKg.isFinite) {
      final profile = PlateLoaderEngine.profileFor(exercise);
      if (profile.isPlateLoaded) {
        return PlateLoaderEngine.stepDownWeightKg(
          weightKg,
          baseWeightKg: baseWeightKg,
          isSymmetric: profile.isSymmetric,
          plates: profile.availablePlatesKg,
        );
      }
    }
    if (weightKg <= 0) return 0.0;
    final base = snapWeightKg(weightKg, exercise);
    if (exercise.equipment == EquipmentType.dumbbell) {
      if (base <= 2.0) return 2.0;
      if (base <= 10.0) return snapDownWeightKg(base - 2.0, exercise);
      return snapDownWeightKg(base - 2.5, exercise);
    }
    if (exercise.equipment == EquipmentType.kettlebell) {
      return base <= 8.0 ? 8.0 : snapDownWeightKg(base - 4.0, exercise);
    }
    final inc = weightIncrementKgFor(exercise, referenceWeightKg: base);
    if (inc <= 0 || base <= inc) return base;
    if (exercise.equipment == EquipmentType.barbell &&
        !kHeavyPlateLoadedMachineExerciseIds.contains(exercise.id) &&
        base >= 20.0 &&
        base - inc < 20.0) {
      return 20.0;
    }
    final stepped = snapDownWeightKg(base - inc, exercise);
    return stepped > 0 ? stepped : base;
  }

  double _sanitizeBodyWeightKg(double? userBodyWeightKg) {
    if (userBodyWeightKg == null ||
        !userBodyWeightKg.isFinite ||
        userBodyWeightKg <= 0) {
      return defaultBodyWeightKg;
    }
    return userBodyWeightKg.clamp(35.0, 200.0);
  }

  /// Realistic natural working-weight ceiling (kg) for [exercise] scaled to
  /// [userBodyWeightKg], preventing ego-lifting jumps beyond realistic human
  /// strength multiples for each equipment & movement class.
  double bodyweightRealisticMaxKg(
    Exercise exercise,
    double? userBodyWeightKg, {
    double? baseWeightKg,
  }) {
    if (exercise.isBodyweight) return 0.0;
    final bw = _sanitizeBodyWeightKg(userBodyWeightKg);
    final multiplier = switch (exercise.equipment) {
      EquipmentType.barbell => switch (exercise.primaryMuscle) {
          MuscleGroup.legs => 2.50,
          MuscleGroup.back => 2.00,
          MuscleGroup.chest => 1.75,
          MuscleGroup.shoulders => 1.15,
          _ => 0.90,
        },
      EquipmentType.machine => switch (exercise.primaryMuscle) {
          MuscleGroup.legs => 3.50,
          MuscleGroup.back || MuscleGroup.chest => 1.80,
          _ => 1.20,
        },
      EquipmentType.dumbbell => switch (exercise.primaryMuscle) {
          MuscleGroup.legs => 0.70,
          MuscleGroup.chest || MuscleGroup.back => 0.65,
          MuscleGroup.shoulders => 0.45,
          _ => 0.35,
        },
      EquipmentType.cable => switch (exercise.primaryMuscle) {
          MuscleGroup.legs || MuscleGroup.back || MuscleGroup.chest => 1.50,
          _ => 0.95,
        },
      EquipmentType.kettlebell => switch (exercise.primaryMuscle) {
          MuscleGroup.legs || MuscleGroup.fullBody => 0.65,
          _ => 0.45,
        },
      _ => 0.0,
    };
    if (multiplier <= 0) return 0.0;
    return snapDownWeightKg(
      (bw * multiplier).clamp(0.0, 500.0),
      exercise,
      baseWeightKg: baseWeightKg,
    );
  }

  /// Public completion probability helper for callers (e.g.
  /// `RoutineEvolutionEngine`) to gate upward load/rep progressions against
  /// [minProgressionConfidence].
  double completionProbabilityFor({
    required double proposedWeightKg,
    required int desiredReps,
    required double estimated1RmKg,
    double? slope,
    double fatigueScore = 0.0,
  }) {
    final safeSlope = (slope != null && slope.isFinite)
        ? slope.clamp(0.014, 0.048)
        : priorSlopePerRep;
    final safeFatigue =
        fatigueScore.isFinite ? fatigueScore.clamp(0.0, 1.0) : 0.0;
    return _completionProbability(
      proposedWeightKg: proposedWeightKg,
      desiredReps: desiredReps,
      estimated1RmKg: estimated1RmKg,
      slope: safeSlope,
      fatigueScore: safeFatigue,
    );
  }

  /// Computes a full ML-backed [SetPrediction] for [exercise] at [desiredReps],
  /// dynamically applying [InjuryLoadEngine] load/RIR constraints when
  /// [activeInjuries] are present and achievable plate-loading snapping when
  /// [baseWeightKg] is provided.
  SetPrediction predict({
    required Exercise exercise,
    required List<WorkoutSession> sessions,
    int? desiredReps,
    ProgressionAggressiveness aggressiveness = ProgressionAggressiveness.balanced,
    AgentRecommendationOverride? activeOverride,
    double? userBodyWeightKg,
    List<ActiveInjury> activeInjuries = const [],
    double? baseWeightKg,
    DateTime? now,
  }) {
    final base = _predictBase(
      exercise: exercise,
      sessions: sessions,
      desiredReps: desiredReps,
      aggressiveness: aggressiveness,
      activeOverride: activeOverride,
      userBodyWeightKg: userBodyWeightKg,
      baseWeightKg: baseWeightKg,
      now: now,
    );
    if (activeInjuries.isEmpty) return base;
    final adj = InjuryLoadEngine.evaluateExerciseForInjuries(
      exercise,
      activeInjuries,
    );
    if (!adj.isAffected) return base;

    final adjustedWeight = (!exercise.isBodyweight && base.recommendedWeightKg > 0)
        ? snapWeightKg(
            base.recommendedWeightKg * adj.loadMultiplier,
            exercise,
            baseWeightKg: baseWeightKg,
          )
        : base.recommendedWeightKg;
    final adjustedReps = exercise.isBodyweight
        ? (base.recommendedReps * adj.loadMultiplier).round().clamp(1, 50)
        : base.recommendedReps;
    return SetPrediction(
      exerciseId: base.exerciseId,
      recommendedWeightKg: adjustedWeight,
      recommendedReps: adjustedReps,
      desiredReps: base.desiredReps,
      estimated1RmKg: base.estimated1RmKg,
      completionProbability: base.completionProbability,
      fatigueScore: base.fatigueScore,
      deloadRecommended: base.deloadRecommended || adj.avoidRecommended,
      modelConfidence: base.modelConfidence,
      dataPointsUsed: base.dataPointsUsed,
      rationale: '${adj.headline} — ${adj.rationale}',
      source: base.source,
      personalizedSlope: base.personalizedSlope,
      injuryAdjustment: adj,
    );
  }

  SetPrediction _predictBase({
    required Exercise exercise,
    required List<WorkoutSession> sessions,
    int? desiredReps,
    ProgressionAggressiveness aggressiveness = ProgressionAggressiveness.balanced,
    AgentRecommendationOverride? activeOverride,
    double? userBodyWeightKg,
    double? baseWeightKg,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final targetReps = (desiredReps ?? exercise.defaultRepRangeMin).clamp(1, 50);

    final observations = extractObservations(exercise.id, sessions);
    final completedSets = observations.where((o) => o.completed).toList();

    if (exercise.isBodyweight) {
      return _predictBodyweight(
        exercise: exercise,
        observations: observations,
        completedSets: completedSets,
        desiredReps: targetReps,
        activeOverride: activeOverride,
      );
    }

    // Active agent override: scale monotonically via direct intensity ratio.
    if (activeOverride != null) {
      final safeOverrideWeight = activeOverride.weightKg.isFinite
          ? activeOverride.weightKg.clamp(0.0, 500.0)
          : 0.0;
      final safeOverrideReps = activeOverride.reps.clamp(1, 50);
      final slope = priorSlopePerRep;
      final override1Rm = estimate1Rm(
        safeOverrideWeight,
        safeOverrideReps,
        rpe: 8.5,
      );

      double adjustedWeight;
      if (safeOverrideReps == targetReps) {
        adjustedWeight = snapWeightKg(
          safeOverrideWeight,
          exercise,
          baseWeightKg: baseWeightKg,
        );
      } else {
        final snappedBase = snapWeightKg(
          safeOverrideWeight,
          exercise,
          baseWeightKg: baseWeightKg,
        );
        final ratio = personalizedIntensityForReps(targetReps, slope) /
            personalizedIntensityForReps(safeOverrideReps, slope);
        adjustedWeight = snapWeightKg(
          safeOverrideWeight * ratio,
          exercise,
          baseWeightKg: baseWeightKg,
        );
        if (targetReps > safeOverrideReps && adjustedWeight > snappedBase) {
          adjustedWeight = snappedBase;
        } else if (targetReps < safeOverrideReps &&
            adjustedWeight < snappedBase) {
          adjustedWeight = snappedBase;
        }
      }

      final prob = _completionProbability(
        proposedWeightKg: adjustedWeight,
        desiredReps: targetReps,
        estimated1RmKg:
            override1Rm > 0 ? override1Rm : adjustedWeight * 1.2,
        slope: slope,
        fatigueScore: 0.2,
      );
      return SetPrediction(
        exerciseId: exercise.id,
        recommendedWeightKg: adjustedWeight,
        recommendedReps: targetReps,
        desiredReps: targetReps,
        estimated1RmKg: double.parse(override1Rm.toStringAsFixed(1)),
        completionProbability: prob,
        fatigueScore: 0.2,
        deloadRecommended: false,
        modelConfidence: 0.9,
        dataPointsUsed: completedSets.length,
        rationale: safeOverrideReps == targetReps
            ? 'Agent override active: ${activeOverride.reason}'
            : 'Agent override ($safeOverrideWeight kg × $safeOverrideReps) scaled for $targetReps reps.',
        source: PredictionSource.agentOverride,
        personalizedSlope: slope,
      );
    }

    final weightedCompleted = completedSets
        .where((s) => s.weightKg.isFinite && s.weightKg > 0 && s.actualReps > 0)
        .toList();

    if (weightedCompleted.isEmpty) {
      final starter = _coldStartWeightKg(
        exercise,
        targetReps,
        userBodyWeightKg: userBodyWeightKg,
        baseWeightKg: baseWeightKg,
      );
      final est1Rm = estimate1Rm(starter, targetReps, rpe: 8.0);
      final bwLabel =
          userBodyWeightKg != null && userBodyWeightKg.isFinite && userBodyWeightKg > 0
              ? ' (scaled for ${userBodyWeightKg.toStringAsFixed(0)} kg bodyweight)'
              : '';
      return SetPrediction(
        exerciseId: exercise.id,
        recommendedWeightKg: starter,
        recommendedReps: targetReps,
        desiredReps: targetReps,
        estimated1RmKg: double.parse(est1Rm.toStringAsFixed(1)),
        completionProbability: 0.92,
        fatigueScore: 0.0,
        deloadRecommended: false,
        modelConfidence: 0.15,
        dataPointsUsed: 0,
        rationale:
            'No history yet for ${exercise.name}. Starting with a conservative ${starter.toStringAsFixed(1)} kg × $targetReps baseline$bwLabel.',
        source: PredictionSource.coldStart,
        personalizedSlope: priorSlopePerRep,
      );
    }

    final sessionMetrics = _aggregateSessionMetrics(observations);
    var ewma1Rm = sessionMetrics.first.best1Rm;
    const alpha = 0.45;
    for (var i = 1; i < sessionMetrics.length; i++) {
      ewma1Rm = alpha * sessionMetrics[i].best1Rm + (1.0 - alpha) * ewma1Rm;
    }

    final fit = fitPersonalizedSlope(weightedCompleted, ewma1Rm, clock);
    final fatigueScore = _computeFatigueScore(sessionMetrics);
    final deloadRecommended = fatigueScore >= 0.65;

    final latestSession = sessionMetrics.last;
    final hasLoggedRpe = latestSession.avgRpe != null;
    final avgRpe = latestSession.avgRpe ?? 8.0;
    final cleanCompletion = latestSession.completionRate >= 0.95 &&
        latestSession.hitTargetRepsRate >= 0.9;
    final hasClearRepSurplus = latestSession.completionRate >= 0.95 &&
        latestSession.avgActualReps >= latestSession.modalReps + 2;
    final unloggedRpeReady = !hasLoggedRpe &&
        (hasClearRepSurplus ||
            (sessionMetrics.length >= 2 &&
                sessionMetrics[sessionMetrics.length - 2].completionRate >=
                    0.95 &&
                sessionMetrics[sessionMetrics.length - 2].hitTargetRepsRate >=
                    0.90));
    final rpeOrEvidenceReady =
        (hasLoggedRpe && avgRpe <= 8.0) || hasClearRepSurplus || unloggedRpeReady;

    final workingIntensity =
        personalizedIntensityForReps(targetReps, fit.slope) * 0.96;
    final realisticMax = bodyweightRealisticMaxKg(
      exercise,
      userBodyWeightKg,
      baseWeightKg: baseWeightKg,
    );

    // User's proven baseline working weight at targetReps (progressionFactor = 1.0).
    final double baselineWorkingWeight;
    if (targetReps == latestSession.modalReps &&
        latestSession.topWeightAtModalReps > 0) {
      baselineWorkingWeight = snapWeightKg(
        latestSession.topWeightAtModalReps,
        exercise,
        baseWeightKg: baseWeightKg,
      );
    } else {
      var curveWeight = snapWeightKg(
        ewma1Rm * workingIntensity,
        exercise,
        baseWeightKg: baseWeightKg,
      );
      if (realisticMax > 0 &&
          curveWeight > realisticMax &&
          latestSession.topWeightKg <= realisticMax) {
        curveWeight = realisticMax;
      }
      // Never scale UP above proven top weight across rep schemes at <90% confidence.
      final provenTop = snapWeightKg(
        latestSession.topWeightKg,
        exercise,
        baseWeightKg: baseWeightKg,
      );
      while (provenTop > 0 && curveWeight > provenTop) {
        final curveProb = _completionProbability(
          proposedWeightKg: curveWeight,
          desiredReps: targetReps,
          estimated1RmKg: ewma1Rm,
          slope: fit.slope,
          fatigueScore: fatigueScore,
        );
        if (curveProb >= minProgressionConfidence) break;
        final nextLower = stepDownWeightKg(
          curveWeight,
          exercise,
          baseWeightKg: baseWeightKg,
        );
        if (nextLower >= curveWeight || nextLower < provenTop) {
          curveWeight = provenTop;
          break;
        }
        curveWeight = nextLower;
      }
      baselineWorkingWeight = curveWeight;
    }

    double recommendedWeight;
    String progressionReason;

    if (deloadRecommended) {
      const progressionFactor = 0.90;
      recommendedWeight = snapWeightKg(
        ewma1Rm * progressionFactor * workingIntensity,
        exercise,
        baseWeightKg: baseWeightKg,
      );
      if (baselineWorkingWeight > 0 &&
          recommendedWeight > baselineWorkingWeight) {
        recommendedWeight = snapDownWeightKg(
          baselineWorkingWeight * 0.90,
          exercise,
          baseWeightKg: baseWeightKg,
        );
      }
      progressionReason =
          'Fatigue detected (score ${(fatigueScore * 100).round()}%): recommending a 10% deload for recovery.';
    } else if (latestSession.completionRate < 0.75) {
      const progressionFactor = 0.95;
      recommendedWeight = snapWeightKg(
        ewma1Rm * progressionFactor * workingIntensity,
        exercise,
        baseWeightKg: baseWeightKg,
      );
      if (baselineWorkingWeight > 0 &&
          recommendedWeight > baselineWorkingWeight) {
        recommendedWeight = snapDownWeightKg(
          baselineWorkingWeight * 0.95,
          exercise,
          baseWeightKg: baseWeightKg,
        );
      }
      progressionReason =
          'Recent sets fell short of target: trimming load by 5% to rebuild clean reps.';
    } else if (fatigueScore < 0.35 && cleanCompletion && rpeOrEvidenceReady) {
      final rpeBonus = avgRpe <= 7.5 ? 1.25 : 1.0;
      final progressionFactor = 1.0 + (aggressiveness.overloadRate * rpeBonus);
      var candidateWeight = snapWeightKg(
        ewma1Rm * progressionFactor * workingIntensity,
        exercise,
        baseWeightKg: baseWeightKg,
      );

      // Anchor same-rep overload candidate to at least +1 real equipment
      // increment above proven modal working weight before applying safety &
      // confidence gates.
      if (targetReps == latestSession.modalReps &&
          baselineWorkingWeight > 0 &&
          candidateWeight <= baselineWorkingWeight) {
        candidateWeight = stepUpWeightKg(
          baselineWorkingWeight,
          exercise,
          baseWeightKg: baseWeightKg,
        );
      }

      // Guardrail 1: Max safe single-step cap — never jump > 1 equipment
      // increment in a single session, and never jump > 5% on barbell/leg
      // compounds.
      var blockedByStepOrCeiling = false;
      String? guardrailReason;

      if (baselineWorkingWeight > 0 && candidateWeight > baselineWorkingWeight) {
        final oneIncCap = stepUpWeightKg(
          baselineWorkingWeight,
          exercise,
          baseWeightKg: baseWeightKg,
        );
        if (candidateWeight > oneIncCap) {
          candidateWeight = oneIncCap;
        }
        final isCompoundLoad = !_isIsolationExercise(exercise) &&
            (exercise.equipment == EquipmentType.barbell ||
                kMultiJointLowerBodyCompoundIds.contains(exercise.id));
        if (isCompoundLoad) {
          final fivePctCap = snapDownWeightKg(
            baselineWorkingWeight * 1.05,
            exercise,
            baseWeightKg: baseWeightKg,
          );
          if (fivePctCap >= baselineWorkingWeight &&
              candidateWeight > fivePctCap) {
            candidateWeight = fivePctCap;
          } else if (fivePctCap < baselineWorkingWeight &&
              (candidateWeight - baselineWorkingWeight) /
                      baselineWorkingWeight >
                  0.05) {
            candidateWeight = baselineWorkingWeight;
            blockedByStepOrCeiling = true;
            guardrailReason =
                'Holding at ${baselineWorkingWeight.toStringAsFixed(1)} kg — next plate jump exceeds the 5% safe compound progression limit; add reps first.';
          }
        }
      }

      // Guardrail 2: Bodyweight realism ceiling (no ego-lifting jump beyond
      // realistic natural strength multiples without proven historical mastery).
      if (realisticMax > 0 &&
          candidateWeight > realisticMax &&
          baselineWorkingWeight <= realisticMax) {
        candidateWeight = realisticMax;
        if (candidateWeight <= baselineWorkingWeight) {
          blockedByStepOrCeiling = true;
          guardrailReason =
              'Holding at ${baselineWorkingWeight.toStringAsFixed(1)} kg — respects bodyweight-realistic load ceiling (${realisticMax.toStringAsFixed(1)} kg) to prevent ego-lifting injury.';
        }
      }

      // Guardrail 3: STRICT 90% CONFIDENCE PROGRESSION GATE.
      if (candidateWeight > baselineWorkingWeight) {
        final proposedProb = _completionProbability(
          proposedWeightKg: candidateWeight,
          desiredReps: targetReps,
          estimated1RmKg: ewma1Rm,
          slope: fit.slope,
          fatigueScore: fatigueScore,
        );
        if (proposedProb >= minProgressionConfidence) {
          recommendedWeight = candidateWeight;
          progressionReason =
              'Safe progression (${(proposedProb * 100).round()}% confidence ≥ ${(minProgressionConfidence * 100).round()}%): adding +${(candidateWeight - baselineWorkingWeight).toStringAsFixed(1)} kg after clean sets (RPE ${avgRpe.toStringAsFixed(1)}).';
        } else {
          recommendedWeight = baselineWorkingWeight;
          progressionReason =
              'Holding at ${baselineWorkingWeight.toStringAsFixed(1)} kg — progression confidence for ${candidateWeight.toStringAsFixed(1)} kg is ${(proposedProb * 100).round()}% (requires ≥${(minProgressionConfidence * 100).round()}% to safely add load).';
        }
      } else {
        recommendedWeight = baselineWorkingWeight;
        progressionReason = blockedByStepOrCeiling && guardrailReason != null
            ? guardrailReason
            : 'Holding steady at ${baselineWorkingWeight.toStringAsFixed(1)} kg to consolidate clean form (RPE ${avgRpe.toStringAsFixed(1)}).';
      }
    } else {
      recommendedWeight = baselineWorkingWeight;
      progressionReason =
          'Holding steady at ${baselineWorkingWeight.toStringAsFixed(1)} kg to consolidate form (RPE ${avgRpe.toStringAsFixed(1)}, requires clean sets at ≤8.0 RPE and ≥${(minProgressionConfidence * 100).round()}% confidence to add load).';
    }

    recommendedWeight = snapWeightKg(
      recommendedWeight,
      exercise,
      baseWeightKg: baseWeightKg,
    );

    final prob = _completionProbability(
      proposedWeightKg: recommendedWeight,
      desiredReps: targetReps,
      estimated1RmKg: ewma1Rm,
      slope: fit.slope,
      fatigueScore: fatigueScore,
    );

    final source = fit.confidence >= 0.4
        ? PredictionSource.mlPersonalized
        : PredictionSource.priorBlend;

    final repNote = targetReps != latestSession.modalReps
        ? ' Adjusted from ${latestSession.modalReps}→$targetReps reps using your ${source == PredictionSource.mlPersonalized ? "personalized" : "Epley/Brzycki"} strength-endurance curve.'
        : '';

    return SetPrediction(
      exerciseId: exercise.id,
      recommendedWeightKg: recommendedWeight,
      recommendedReps: targetReps,
      desiredReps: targetReps,
      estimated1RmKg: double.parse(ewma1Rm.toStringAsFixed(1)),
      completionProbability: prob,
      fatigueScore: double.parse(fatigueScore.toStringAsFixed(2)),
      deloadRecommended: deloadRecommended,
      modelConfidence: double.parse(fit.confidence.toStringAsFixed(2)),
      dataPointsUsed: weightedCompleted.length,
      rationale: '$progressionReason$repNote',
      source: source,
      personalizedSlope: double.parse(fit.slope.toStringAsFixed(4)),
    );
  }

  /// Dynamically calculates the smart weight change when the user adjusts
  /// desired reps per set (e.g., 5 -> 12 or 10 -> 6).
  RepAdjustmentPreview previewRepAdjustment({
    required Exercise exercise,
    required List<WorkoutSession> sessions,
    required int fromReps,
    required int toReps,
    double? currentWeightKg,
    ProgressionAggressiveness aggressiveness = ProgressionAggressiveness.balanced,
    AgentRecommendationOverride? activeOverride,
    double? userBodyWeightKg,
    double? baseWeightKg,
    DateTime? now,
  }) {
    final safeFrom = fromReps.clamp(1, 50);
    final safeTo = toReps.clamp(1, 50);

    final predFrom = predict(
      exercise: exercise,
      sessions: sessions,
      desiredReps: safeFrom,
      aggressiveness: aggressiveness,
      activeOverride: activeOverride,
      userBodyWeightKg: userBodyWeightKg,
      baseWeightKg: baseWeightKg,
      now: now,
    );
    final predTo = predict(
      exercise: exercise,
      sessions: sessions,
      desiredReps: safeTo,
      aggressiveness: aggressiveness,
      activeOverride: activeOverride,
      userBodyWeightKg: userBodyWeightKg,
      baseWeightKg: baseWeightKg,
      now: now,
    );

    final hasManualWeight = currentWeightKg != null &&
        currentWeightKg.isFinite &&
        currentWeightKg > 0;
    final baseWeight = hasManualWeight
        ? currentWeightKg.clamp(0.0, 500.0)
        : predFrom.recommendedWeightKg;

    final slope = predTo.personalizedSlope ?? priorSlopePerRep;
    double nextWeight;
    if (exercise.isBodyweight || baseWeight <= 0) {
      nextWeight = 0.0;
    } else if (safeFrom == safeTo) {
      nextWeight = snapWeightKg(
        baseWeight,
        exercise,
        baseWeightKg: baseWeightKg,
      );
    } else if (!hasManualWeight) {
      // Evaluate directly from the continuous ML curve to prevent +1 stepper hysteresis.
      nextWeight = snapWeightKg(
        predTo.recommendedWeightKg,
        exercise,
        baseWeightKg: baseWeightKg,
      );
      if (safeTo > safeFrom && nextWeight > baseWeight) {
        nextWeight = snapWeightKg(
          baseWeight,
          exercise,
          baseWeightKg: baseWeightKg,
        );
      } else if (safeTo < safeFrom && nextWeight < baseWeight) {
        nextWeight = snapWeightKg(
          baseWeight,
          exercise,
          baseWeightKg: baseWeightKg,
        );
      }
    } else {
      final intensityFrom = personalizedIntensityForReps(safeFrom, slope);
      final intensityTo = personalizedIntensityForReps(safeTo, slope);
      final ratio = intensityTo / intensityFrom;
      final snappedBase = snapWeightKg(
        baseWeight,
        exercise,
        baseWeightKg: baseWeightKg,
      );
      nextWeight = snapWeightKg(
        baseWeight * ratio,
        exercise,
        baseWeightKg: baseWeightKg,
      );

      if (safeTo > safeFrom && nextWeight > snappedBase) {
        nextWeight = snappedBase;
      } else if (safeTo < safeFrom && nextWeight < snappedBase) {
        nextWeight = snappedBase;
      }
    }

    // Compute completion probability for the actual proposed `nextWeight`.
    final probForNext = exercise.isBodyweight
        ? predTo.completionProbability
        : _completionProbability(
            proposedWeightKg: nextWeight,
            desiredReps: safeTo,
            estimated1RmKg: predTo.estimated1RmKg > 0
                ? predTo.estimated1RmKg
                : estimate1Rm(baseWeight, safeFrom, rpe: 8.5),
            slope: slope,
            fatigueScore: predTo.fatigueScore,
          );

    final delta = double.parse((nextWeight - baseWeight).toStringAsFixed(2));
    final pct = baseWeight > 0
        ? double.parse(((delta / baseWeight) * 100.0).toStringAsFixed(1))
        : 0.0;

    final direction = delta > 0
        ? 'Increase load by +${delta.toStringAsFixed(1)} kg (+${pct.toStringAsFixed(1)}%)'
        : delta < 0
            ? 'Drop load by ${delta.abs().toStringAsFixed(1)} kg (${pct.toStringAsFixed(1)}%)'
            : 'Keep load steady at ${nextWeight.toStringAsFixed(1)} kg';

    final rationale = safeTo > safeFrom
        ? '$direction for higher-rep endurance ($safeFrom → $safeTo reps) to maintain ~${(probForNext * 100).round()}% completion probability.'
        : safeTo < safeFrom
            ? '$direction for heavier strength focus ($safeFrom → $safeTo reps) along your strength-endurance curve.'
            : 'Target reps unchanged ($safeTo reps).';

    return RepAdjustmentPreview(
      exerciseId: exercise.id,
      fromReps: safeFrom,
      toReps: safeTo,
      fromWeightKg: baseWeight,
      toWeightKg: nextWeight,
      weightDeltaKg: delta,
      percentChange: pct,
      completionProbability: probForNext,
      rationale: rationale,
    );
  }

  SetPrediction _predictBodyweight({
    required Exercise exercise,
    required List<HistoricalSetObservation> observations,
    required List<HistoricalSetObservation> completedSets,
    required int desiredReps,
    AgentRecommendationOverride? activeOverride,
  }) {
    if (activeOverride != null) {
      return SetPrediction(
        exerciseId: exercise.id,
        recommendedWeightKg: 0.0,
        recommendedReps: activeOverride.reps.clamp(1, 50),
        desiredReps: desiredReps,
        estimated1RmKg: 0.0,
        completionProbability: 0.85,
        fatigueScore: 0.15,
        deloadRecommended: false,
        modelConfidence: 0.85,
        dataPointsUsed: completedSets.length,
        rationale: 'Agent override active: ${activeOverride.reason}',
        source: PredictionSource.agentOverride,
      );
    }

    if (completedSets.isEmpty) {
      return SetPrediction(
        exerciseId: exercise.id,
        recommendedWeightKg: 0.0,
        recommendedReps: desiredReps,
        desiredReps: desiredReps,
        estimated1RmKg: 0.0,
        completionProbability: 0.85,
        fatigueScore: 0.0,
        deloadRecommended: false,
        modelConfidence: 0.2,
        dataPointsUsed: 0,
        rationale:
            'Bodyweight exercise: aim for $desiredReps clean reps with controlled tempo.',
        source: PredictionSource.coldStart,
      );
    }

    // Use the 6 MOST RECENT completed sets (oldest-first list -> take tail).
    final recentCompleted = completedSets.length > 6
        ? completedSets.sublist(completedSets.length - 6)
        : completedSets;
    final recentAll = observations.length > 6
        ? observations.sublist(observations.length - 6)
        : observations;

    final recentCompletionRate =
        recentAll.where((o) => o.completed).length / recentAll.length;
    final avgReps = recentCompleted.fold<int>(0, (s, o) => s + o.actualReps) /
        recentCompleted.length;
    final rpes = recentCompleted
        .map((o) => o.rpe)
        .whereType<double>()
        .where((r) => r.isFinite)
        .toList();
    final avgRpe =
        rpes.isEmpty ? 8.0 : rpes.reduce((a, b) => a + b) / rpes.length;

    final fatigue = (1.0 - recentCompletionRate).clamp(0.0, 1.0);
    final baseReps = avgReps.round().clamp(desiredReps, 60);
    final proposedReps = (baseReps + 1).clamp(desiredReps, 60);

    double bwProbFor(int reps) {
      final rir = _rirFromRpe(avgRpe);
      final estMaxReps = math.max(1.0, avgReps + rir);
      final demandRatio = reps / estMaxReps;
      final z = ((1.00 - demandRatio - fatigue * 0.16) * 23.0).clamp(-20.0, 20.0);
      final prob = 1.0 / (1.0 + math.exp(-z));
      if (!prob.isFinite) return 0.50;
      return double.parse(prob.clamp(0.05, 0.99).toStringAsFixed(2));
    }

    final proposedProb = bwProbFor(proposedReps);
    final canProgress = proposedReps > baseReps &&
        recentCompletionRate >= 0.85 &&
        fatigue < 0.35 &&
        proposedProb >= minProgressionConfidence;
    final target = canProgress ? proposedReps : baseReps;
    final finalProb = canProgress ? proposedProb : bwProbFor(target);

    return SetPrediction(
      exerciseId: exercise.id,
      recommendedWeightKg: 0.0,
      recommendedReps: target,
      desiredReps: desiredReps,
      estimated1RmKg: 0.0,
      completionProbability: finalProb,
      fatigueScore: double.parse(fatigue.toStringAsFixed(2)),
      deloadRecommended: false,
      modelConfidence: 0.65,
      dataPointsUsed: completedSets.length,
      rationale: canProgress
          ? 'Safe bodyweight progression (${(proposedProb * 100).round()}% confidence ≥ ${(minProgressionConfidence * 100).round()}%): averaging ${avgReps.toStringAsFixed(1)} recent reps (RPE ${avgRpe.toStringAsFixed(1)}) — target $target reps next.'
          : 'Holding steady at $target reps — progression confidence for $proposedReps reps is ${(proposedProb * 100).round()}% (requires ≥${(minProgressionConfidence * 100).round()}% to safely add reps).',
      source: PredictionSource.mlPersonalized,
    );
  }

  double _coldStartWeightKg(
    Exercise exercise,
    int targetReps, {
    double? userBodyWeightKg,
    double? baseWeightKg,
  }) {
    final baseFor10Reps = switch (exercise.equipment) {
      EquipmentType.barbell => switch (exercise.primaryMuscle) {
          MuscleGroup.legs => 60.0,
          MuscleGroup.back => 50.0,
          MuscleGroup.chest => 45.0,
          _ => 30.0,
        },
      EquipmentType.dumbbell => switch (exercise.primaryMuscle) {
          MuscleGroup.legs => 16.0,
          MuscleGroup.chest || MuscleGroup.back => 14.0,
          _ => 10.0,
        },
      EquipmentType.machine => switch (exercise.primaryMuscle) {
          MuscleGroup.legs => 60.0,
          _ => 35.0,
        },
      EquipmentType.cable => 25.0,
      EquipmentType.kettlebell => 16.0,
      _ => 0.0,
    };
    if (baseFor10Reps <= 0) return 0.0;
    final bw = _sanitizeBodyWeightKg(userBodyWeightKg);
    final bwFactor = (bw / defaultBodyWeightKg).clamp(0.60, 1.40);
    final ratio =
        priorIntensityForReps(targetReps) / priorIntensityForReps(10);
    final raw = baseFor10Reps * bwFactor * ratio;
    final maxRealistic = bodyweightRealisticMaxKg(
      exercise,
      userBodyWeightKg,
      baseWeightKg: baseWeightKg,
    );
    final capped = maxRealistic > 0 ? math.min(raw, maxRealistic) : raw;
    return snapWeightKg(capped, exercise, baseWeightKg: baseWeightKg);
  }

  List<_SessionMetric> _aggregateSessionMetrics(
    List<HistoricalSetObservation> observations,
  ) {
    final grouped = <DateTime, List<HistoricalSetObservation>>{};
    for (final obs in observations) {
      final dayKey =
          DateTime(obs.timestamp.year, obs.timestamp.month, obs.timestamp.day);
      grouped.putIfAbsent(dayKey, () => []).add(obs);
    }
    final days = grouped.keys.toList()..sort();
    final metrics = <_SessionMetric>[];

    for (final day in days) {
      final sets = grouped[day]!;
      var best1Rm = 0.0;
      var topWeight = 0.0;
      var completedCount = 0;
      var hitTargetCount = 0;
      var actualRepsSum = 0;
      var rpeSum = 0.0;
      var rpeCount = 0;
      final repCounts = <int, int>{};

      for (final s in sets) {
        if (s.completed && s.weightKg.isFinite && s.weightKg > 0) {
          completedCount++;
          actualRepsSum += s.actualReps;
          if (s.actualReps >= s.targetReps) hitTargetCount++;
          if (s.weightKg > topWeight) topWeight = s.weightKg;
          final e1rm = estimate1Rm(s.weightKg, s.actualReps, rpe: s.rpe);
          if (e1rm > best1Rm) best1Rm = e1rm;
          repCounts[s.targetReps] = (repCounts[s.targetReps] ?? 0) + 1;
        }
        if (s.rpe != null && s.rpe!.isFinite) {
          rpeSum += s.rpe!;
          rpeCount++;
        }
      }

      if (best1Rm <= 0) {
        for (final s in sets) {
          if (!s.weightKg.isFinite || s.weightKg <= 0) continue;
          if (s.weightKg > topWeight) topWeight = s.weightKg;
          final attemptedReps = math.max(1, s.actualReps);
          final e1rm =
              estimate1Rm(s.weightKg, attemptedReps, rpe: s.rpe ?? 10.0);
          if (e1rm > best1Rm) best1Rm = e1rm;
        }
      }
      if (best1Rm <= 0) continue;

      final completedWeighted = sets
          .where((s) => s.completed && s.weightKg.isFinite && s.weightKg > 0)
          .toList(growable: false);
      final multiRepCompleted = completedWeighted
          .where((s) => s.actualReps >= 3)
          .toList(growable: false);
      var topMultiRepWeight = 0.0;
      for (final s in (multiRepCompleted.isNotEmpty
          ? multiRepCompleted
          : completedWeighted)) {
        if (s.weightKg > topMultiRepWeight) topMultiRepWeight = s.weightKg;
      }
      final topZoneSets = topMultiRepWeight > 0
          ? completedWeighted
              .where((s) => s.weightKg >= topMultiRepWeight * 0.75)
              .toList(growable: false)
          : completedWeighted;

      final topZoneRepCounts = <int, int>{};
      final topWeightByRep = <int, double>{};
      for (final s in topZoneSets) {
        topZoneRepCounts[s.targetReps] =
            (topZoneRepCounts[s.targetReps] ?? 0) + 1;
        final prevW = topWeightByRep[s.targetReps] ?? 0.0;
        if (s.weightKg > prevW) topWeightByRep[s.targetReps] = s.weightKg;
      }

      final activeRepCounts =
          topZoneRepCounts.isNotEmpty ? topZoneRepCounts : repCounts;
      final modalReps = activeRepCounts.entries.isEmpty
          ? sets.first.targetReps
          : activeRepCounts.entries.reduce((a, b) {
              if (a.value != b.value) return a.value > b.value ? a : b;
              final wa = topWeightByRep[a.key] ?? 0.0;
              final wb = topWeightByRep[b.key] ?? 0.0;
              return wa >= wb ? a : b;
            }).key;

      var topWeightAtModalReps = 0.0;
      for (final s in (topZoneSets.isNotEmpty ? topZoneSets : sets)) {
        if (s.completed &&
            s.targetReps == modalReps &&
            s.weightKg.isFinite &&
            s.weightKg > topWeightAtModalReps) {
          topWeightAtModalReps = s.weightKg;
        }
      }

      metrics.add(
        _SessionMetric(
          day: day,
          best1Rm: best1Rm,
          topWeightKg: topWeight,
          topWeightAtModalReps: topWeightAtModalReps,
          completionRate: completedCount / sets.length,
          hitTargetRepsRate:
              completedCount > 0 ? hitTargetCount / completedCount : 0.0,
          avgActualReps: completedCount > 0
              ? actualRepsSum / completedCount
              : modalReps.toDouble(),
          avgRpe: rpeCount > 0 ? rpeSum / rpeCount : null,
          modalReps: modalReps,
        ),
      );
    }

    if (metrics.isEmpty) {
      return [
        _SessionMetric(
          day: observations.last.timestamp,
          best1Rm: estimate1Rm(
            observations.last.weightKg,
            observations.last.targetReps,
          ),
          topWeightKg: observations.last.weightKg,
          topWeightAtModalReps: observations.last.weightKg,
          completionRate: 0.0,
          hitTargetRepsRate: 0.0,
          avgActualReps: observations.last.actualReps.toDouble(),
          avgRpe: observations.last.rpe,
          modalReps: observations.last.targetReps,
        ),
      ];
    }
    return metrics;
  }

  double _computeFatigueScore(List<_SessionMetric> metrics) {
    if (metrics.isEmpty) return 0.0;
    final recent =
        metrics.length > 3 ? metrics.sublist(metrics.length - 3) : metrics;

    var score = 0.0;
    final avgCompletion =
        recent.fold<double>(0.0, (s, m) => s + m.completionRate) /
            recent.length;
    final avgHitTarget =
        recent.fold<double>(0.0, (s, m) => s + m.hitTargetRepsRate) /
            recent.length;
    if (avgCompletion < 0.85) {
      score += (0.85 - avgCompletion) * 1.4;
    }
    if (avgHitTarget < 0.8) {
      score += (0.8 - avgHitTarget) * 0.9;
    }

    final rpes = recent.map((m) => m.avgRpe).whereType<double>().toList();
    if (rpes.isNotEmpty) {
      final meanRpe = rpes.reduce((a, b) => a + b) / rpes.length;
      if (meanRpe >= 8.8) {
        score += ((meanRpe - 8.5) / 1.5) * 0.45;
      }
    }

    if (recent.length >= 3) {
      final first = recent.first.best1Rm;
      final last = recent.last.best1Rm;
      if (first > 0 && last < first * 0.97) {
        final dropPct = (first - last) / first;
        score += (dropPct * 4.0).clamp(0.0, 0.45);
      }
    }

    return score.clamp(0.0, 1.0);
  }

  double _completionProbability({
    required double proposedWeightKg,
    required int desiredReps,
    required double estimated1RmKg,
    required double slope,
    required double fatigueScore,
  }) {
    if (!estimated1RmKg.isFinite ||
        estimated1RmKg <= 0 ||
        !proposedWeightKg.isFinite ||
        proposedWeightKg <= 0) {
      return 0.85;
    }
    final expectedMaxAtReps =
        estimated1RmKg * personalizedIntensityForReps(desiredReps, slope);
    if (!expectedMaxAtReps.isFinite || expectedMaxAtReps <= 0) {
      return 0.50;
    }
    final safeFatigue =
        fatigueScore.isFinite ? fatigueScore.clamp(0.0, 1.0) : 0.0;
    final demandRatio = proposedWeightKg / expectedMaxAtReps;
    final z = ((1.00 - demandRatio - safeFatigue * 0.16) * 55.0)
        .clamp(-20.0, 20.0);
    final prob = 1.0 / (1.0 + math.exp(-z));
    if (!prob.isFinite) return 0.50;
    return double.parse(prob.clamp(0.05, 0.99).toStringAsFixed(2));
  }

  /// Detects historical Set-1 CNS lag for [exerciseId]: returns true when recent
  /// completed sessions show Set 1 underperforming Set 2 at equal or higher
  /// working weight (fewer reps, or ≥1.0 higher RPE at same/fewer reps).
  bool detectFirstSetLag(
    String exerciseId,
    List<WorkoutSession> sessions,
  ) {
    final sorted = [...sessions]
      ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
    final recentLogs = <List<SetEntry>>[];
    for (final s in sorted) {
      for (final log in s.exercises) {
        if (log.exerciseId != exerciseId) continue;
        final working = log.sets
            .where((set) => !set.isWarmup && set.completed)
            .toList(growable: false);
        if (working.length >= 2) {
          recentLogs.add(working);
        }
      }
    }
    if (recentLogs.isEmpty) return false;
    final window = recentLogs.length > 6
        ? recentLogs.sublist(recentLogs.length - 6)
        : recentLogs;
    var lagSessions = 0;
    for (final working in window) {
      final s1 = working[0];
      final s2 = working[1];
      final r1 = s1.effectiveReps;
      final r2 = s2.effectiveReps;
      final sameOrHeavierSecond =
          s2.weightKg.isFinite && s1.weightKg.isFinite && s2.weightKg >= s1.weightKg;
      final repLag = sameOrHeavierSecond && r2 > r1;
      final rpeLag = sameOrHeavierSecond &&
          r1 <= r2 &&
          s1.rpe != null &&
          s2.rpe != null &&
          s1.rpe!.isFinite &&
          s2.rpe!.isFinite &&
          s1.rpe! >= s2.rpe! + 1.0;
      if (repLag || rpeLag) {
        lagSessions++;
      }
    }
    return lagSessions >= 1;
  }

  bool _isIsolationExercise(Exercise exercise) =>
      isSingleJointIsolation(exercise);

  /// Science- and AI-driven warm-up planner grounded in peer-reviewed
  /// exercise science (Ribeiro et al. 2020/2021; Re-Warm-Up Sports 2025;
  /// Blazevich & Babault 2019 PAPE) and the user's historical AI metrics.
  ///
  /// Avoids fixed warm-ups for every lift because excessive warm-up volume
  /// reduces working-set performance.
  WarmupPlan planWarmupSets({
    required Exercise exercise,
    required double workingWeightKg,
    required int workingReps,
    int stepIndex = 0,
    bool muscleAlreadyWarmed = false,
    Set<MuscleGroup> warmedPrimaryMuscles = const {},
    Set<MuscleGroup> warmedSynergistMuscles = const {},
    Set<MuscleSubgroup> warmedDirectSubgroups = const {},
    Set<MuscleSubgroup> warmedSynergistSubgroups = const {},
    double? estimated1RmKg,
    double fatigueScore = 0.0,
    bool firstSetLagDetected = false,
    double? baseWeightKg,
  }) {
    final safeWorkingReps = workingReps.clamp(1, 50);
    final safeWorkingWeight = workingWeightKg.isFinite
        ? workingWeightKg.clamp(0.0, 500.0)
        : 0.0;
    final safeFatigue =
        fatigueScore.isFinite ? fatigueScore.clamp(0.0, 1.0) : 0.0;
    final hasSubgroupContext =
        warmedDirectSubgroups.isNotEmpty || warmedSynergistSubgroups.isNotEmpty;
    final exSubgroups = subgroupsForExercise(exercise);
    final primaryWarmed = muscleAlreadyWarmed ||
        (hasSubgroupContext
            ? exSubgroups.directSubgroups.any(warmedDirectSubgroups.contains)
            : warmedPrimaryMuscles.contains(exercise.primaryMuscle));
    final synergistWarmed = hasSubgroupContext
        ? exSubgroups.directSubgroups.any(warmedSynergistSubgroups.contains)
        : warmedSynergistMuscles.contains(exercise.primaryMuscle);
    final isIsolation = _isIsolationExercise(exercise);
    final muscleLabel = exercise.primaryMuscle.label.toLowerCase();

    // 4. Bodyweight lifts vs zero-weight unlogged weighted lifts.
    if (exercise.isBodyweight) {
      if (primaryWarmed) {
        return WarmupPlan(
          sets: const [],
          rationale:
              '0 warm-ups: $muscleLabel already warmed — preserving working-set performance.',
          firstSetLagDetected: firstSetLagDetected,
        );
      }
      final warmupReps = math.max(4, (safeWorkingReps * 0.45).round());
      final reason =
          '1-set bodyweight primer (~45% reps, 45s rest): fresh $muscleLabel movement pattern.';
      return WarmupPlan(
        sets: [
          WarmupSetPrescription(
            weightKg: 0.0,
            reps: warmupReps,
            restSeconds: 45,
            rationale: reason,
          ),
        ],
        rationale: reason,
        firstSetLagDetected: firstSetLagDetected,
      );
    }

    if (safeWorkingWeight <= 0) {
      return WarmupPlan(
        sets: const [],
        rationale:
            '0 warm-ups: no working load set yet for ${exercise.name}.',
        firstSetLagDetected: firstSetLagDetected,
      );
    }

    final relativeIntensity = (estimated1RmKg != null &&
            estimated1RmKg.isFinite &&
            estimated1RmKg > 0)
        ? (safeWorkingWeight / estimated1RmKg).clamp(0.0, 1.2)
        : priorIntensityForReps(safeWorkingReps);

    final effectiveMinFloor = (baseWeightKg != null &&
            baseWeightKg.isFinite &&
            PlateLoaderEngine.isPlateLoaded(exercise))
        ? PlateLoaderEngine.sanitizeBaseWeightKg(baseWeightKg)
        : (exercise.equipment == EquipmentType.barbell ? 20.0 : 0.0);

    double? snapWarmupLoad(double pct) {
      if (effectiveMinFloor > 0 && safeWorkingWeight <= effectiveMinFloor) {
        return null;
      }
      var raw = safeWorkingWeight * pct;
      if (effectiveMinFloor > 0) {
        raw = math.max(effectiveMinFloor, raw);
      }
      var snapped = snapWeightKg(raw, exercise, baseWeightKg: baseWeightKg);
      if (snapped >= safeWorkingWeight) {
        final steppedDown = stepDownWeightKg(
          safeWorkingWeight,
          exercise,
          baseWeightKg: baseWeightKg,
        );
        if (effectiveMinFloor > 0 && steppedDown < effectiveMinFloor) {
          return null;
        }
        if (steppedDown <= 0 || steppedDown >= safeWorkingWeight) {
          return null;
        }
        snapped = steppedDown;
      }
      if (effectiveMinFloor > 0 && snapped < effectiveMinFloor) {
        return null;
      }
      return snapped < safeWorkingWeight ? snapped : null;
    }

    // 1. Already-warmed primary muscle OR late-session isolation whose muscle
    //    was already hit directly or as a heavy synergist (or late-session core).
    final lateSessionPrimedIsolation = isIsolation &&
        (synergistWarmed ||
            (stepIndex >= 3 && exercise.primaryMuscle == MuscleGroup.core));
    if (primaryWarmed || lateSessionPrimedIsolation) {
      if (safeFatigue >= 0.35 || (isIsolation && relativeIntensity < 0.72)) {
        return WarmupPlan(
          sets: const [],
          rationale:
              '0 warm-ups: $muscleLabel already primed by prior work — avoiding junk fatigue to protect working-set performance.',
          firstSetLagDetected: firstSetLagDetected,
        );
      }
      if (firstSetLagDetected || safeWorkingWeight >= 40.0) {
        final feelerWeight = snapWarmupLoad(0.60);
        if (feelerWeight != null) {
          final reason =
              '1 brief neural feeler (60% × 5, 45s rest): ${firstSetLagDetected ? "AI detected Set-1 CNS lag" : "heavy load"} on already-warmed $muscleLabel.';
          return WarmupPlan(
            sets: [
              WarmupSetPrescription(
                weightKg: feelerWeight,
                reps: 5,
                restSeconds: 45,
                rationale: reason,
              ),
            ],
            rationale: reason,
            firstSetLagDetected: firstSetLagDetected,
          );
        }
      }
      return WarmupPlan(
        sets: const [],
        rationale:
            '0 warm-ups: $muscleLabel already primed by prior work — preserving working-set performance.',
        firstSetLagDetected: firstSetLagDetected,
      );
    }

    // 3. Fresh un-warmed isolation (e.g. first shoulder/rear-delt/leg-curl).
    if (isIsolation) {
      if (safeFatigue >= 0.50) {
        return WarmupPlan(
          sets: const [],
          rationale:
              '0 warm-ups: elevated AI fatigue (${(safeFatigue * 100).round()}%) — skipping isolation warm-up to preserve working reps.',
          firstSetLagDetected: firstSetLagDetected,
        );
      }
      final feelerWeight = snapWarmupLoad(0.60);
      if (feelerWeight == null) {
        return WarmupPlan(
          sets: const [],
          rationale:
              '0 warm-ups: working load is already at minimum equipment increment.',
          firstSetLagDetected: firstSetLagDetected,
        );
      }
      final reason =
          '1-set isolation feeler (60% × 6, 45s rest): fresh $muscleLabel joint priming.';
      return WarmupPlan(
        sets: [
          WarmupSetPrescription(
            weightKg: feelerWeight,
            reps: 6,
            restSeconds: 45,
            rationale: reason,
          ),
        ],
        rationale: reason,
        firstSetLagDetected: firstSetLagDetected,
      );
    }

    // 2. First compound for an un-warmed muscle group.
    final isHeavyCompound =
        relativeIntensity >= 0.75 || safeWorkingWeight >= 60.0;

    if (isHeavyCompound) {
      if (safeFatigue >= 0.50) {
        final primerWeight = snapWarmupLoad(0.65);
        if (primerWeight == null) {
          return WarmupPlan(
            sets: const [],
            rationale:
                '0 warm-ups: working load is already at minimum equipment increment.',
            firstSetLagDetected: firstSetLagDetected,
          );
        }
        final reason =
            '1-set fatigue-trimmed primer (65% × 4, 60s rest): elevated AI fatigue (${(safeFatigue * 100).round()}%) — conserving working-set output.';
        return WarmupPlan(
          sets: [
            WarmupSetPrescription(
              weightKg: primerWeight,
              reps: 4,
              restSeconds: 60,
              rationale: reason,
            ),
          ],
          rationale: reason,
          firstSetLagDetected: firstSetLagDetected,
        );
      }

      final ramp = <WarmupSetPrescription>[];
      void addDistinct(double pct, int reps, int restSeconds, String note) {
        final w = snapWarmupLoad(pct);
        if (w == null) return;
        if (ramp.isNotEmpty && w <= ramp.last.weightKg) return;
        ramp.add(
          WarmupSetPrescription(
            weightKg: w,
            reps: reps,
            restSeconds: restSeconds,
            rationale: note,
          ),
        );
      }

      addDistinct(
        0.45,
        6,
        60,
        'PAPE ramp 1 (45% × 6, 60s rest): fresh $muscleLabel compound.',
      );
      addDistinct(
        0.80,
        4,
        90,
        'PAPE ramp 2 (80% × 4, 90s rest): low-fatigue neural potentiation (Ribeiro 2020).',
      );
      if (firstSetLagDetected && safeFatigue < 0.35) {
        addDistinct(
          0.90,
          2,
          90,
          'Neural primer 3 (90% × 2, 90s rest): AI detected historical Set-1 lag.',
        );
      }

      final summary = ramp.isEmpty
          ? '0 warm-ups: working load is already at minimum equipment increment.'
          : firstSetLagDetected && safeFatigue < 0.35 && ramp.length == 3
              ? '3-set PAPE ramp + neural primer (Ribeiro 2020): fresh heavy $muscleLabel compound with AI-detected Set-1 lag.'
              : '${ramp.length}-set PAPE ramp (Ribeiro 2020): fresh heavy $muscleLabel compound — low-fatigue progression for peak working-set output.';
      return WarmupPlan(
        sets: ramp,
        rationale: summary,
        firstSetLagDetected: firstSetLagDetected,
      );
    }

    // Moderate un-warmed compound (< 60 kg and relativeIntensity < 0.75).
    final moderateRamp = <WarmupSetPrescription>[];
    final firstW = snapWarmupLoad(0.50);
    if (firstW != null) {
      moderateRamp.add(
        WarmupSetPrescription(
          weightKg: firstW,
          reps: 6,
          restSeconds: 45,
          rationale:
              'Compound ramp 1 (50% × 6, 45s rest): fresh $muscleLabel movement priming.',
        ),
      );
    }
    if (safeFatigue < 0.45) {
      final secondW = snapWarmupLoad(0.75);
      if (secondW != null && (moderateRamp.isEmpty || secondW > moderateRamp.last.weightKg)) {
        moderateRamp.add(
          WarmupSetPrescription(
            weightKg: secondW,
            reps: 4,
            restSeconds: 60,
            rationale:
                'Compound ramp 2 (75% × 4, 60s rest): groove working load without fatigue.',
          ),
        );
      }
    }
    return WarmupPlan(
      sets: moderateRamp,
      rationale: moderateRamp.isEmpty
          ? '0 warm-ups: working load is already at minimum equipment increment.'
          : '${moderateRamp.length}-set concise compound ramp: fresh $muscleLabel movement priming.',
      firstSetLagDetected: firstSetLagDetected,
    );
  }

  /// Convenience wrapper returning the prescribed warm-up sets from
  /// [planWarmupSets].
  List<WarmupSetPrescription> generateWarmupSets({
    required Exercise exercise,
    required double workingWeightKg,
    required int workingReps,
    int stepIndex = 0,
    bool muscleAlreadyWarmed = false,
    Set<MuscleGroup> warmedPrimaryMuscles = const {},
    Set<MuscleGroup> warmedSynergistMuscles = const {},
    double? estimated1RmKg,
    double fatigueScore = 0.0,
    bool firstSetLagDetected = false,
    double? baseWeightKg,
  }) {
    return planWarmupSets(
      exercise: exercise,
      workingWeightKg: workingWeightKg,
      workingReps: workingReps,
      stepIndex: stepIndex,
      muscleAlreadyWarmed: muscleAlreadyWarmed,
      warmedPrimaryMuscles: warmedPrimaryMuscles,
      warmedSynergistMuscles: warmedSynergistMuscles,
      estimated1RmKg: estimated1RmKg,
      fatigueScore: fatigueScore,
      firstSetLagDetected: firstSetLagDetected,
      baseWeightKg: baseWeightKg,
    ).sets;
  }

  /// Learns the user's personal intra-exercise fatigue decay rate (`kDecay`
  /// per working set, clamped to `0.02..0.14`) from historical multi-set
  /// working sessions via exponentially recency-weighted Bayesian shrinkage
  /// toward an exercise-class prior (~7%/set compounds, ~5%/set isolations).
  double learnIntraExerciseFatigueDecay(
    Exercise exercise,
    List<WorkoutSession> sessions, {
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final isIsolation = _isIsolationExercise(exercise);
    final priorK = isIsolation ? 0.05 : 0.07;
    const priorWeight = 3.0;

    final sorted = [...sessions]
      ..sort((a, b) => a.startedAt.compareTo(b.startedAt));

    var weightedSum = priorWeight * priorK;
    var totalWeight = priorWeight;

    for (final session in sorted) {
      final sessionTime = session.completedAt ?? session.startedAt;
      final daysAgo =
          math.max(0.0, clock.difference(sessionTime).inHours / 24.0);
      final recencyW = math.exp(-daysAgo * math.ln2 / recencyHalfLifeDays);
      if (!recencyW.isFinite || recencyW <= 0) continue;

      for (final log in session.exercises) {
        if (log.exerciseId != exercise.id) continue;
        final rawWorking = log.sets
            .where((s) => !s.isWarmup && s.completed && s.effectiveReps > 0)
            .toList()
          ..sort((a, b) => a.setNumber.compareTo(b.setNumber));
        if (rawWorking.length < 2) continue;

        // Filter out lighter FitNotes ramp-up / warm-up pyramid sets (< 75%
        // of the session's top multi-rep working weight) before anchoring Set 1.
        final List<SetEntry> working;
        if (exercise.isBodyweight) {
          working = rawWorking;
        } else {
          final weighted = rawWorking
              .where((s) => s.weightKg.isFinite && s.weightKg > 0)
              .toList(growable: false);
          if (weighted.length < 2) continue;
          final multiRep =
              weighted.where((s) => s.effectiveReps >= 3).toList(growable: false);
          var topMultiRepWeight = 0.0;
          for (final s in (multiRep.isNotEmpty ? multiRep : weighted)) {
            if (s.weightKg > topMultiRepWeight) topMultiRepWeight = s.weightKg;
          }
          working = topMultiRepWeight > 0
              ? weighted
                  .where((s) => s.weightKg >= topMultiRepWeight * 0.75)
                  .toList(growable: false)
              : weighted;
        }
        if (working.length < 2) continue;

        final s0 = working.first;
        final w0 = s0.weightKg.isFinite ? s0.weightKg : 0.0;
        final r0 = s0.effectiveReps;
        if (r0 <= 0) continue;
        if (!exercise.isBodyweight && w0 <= 0) continue;

        final e1rm0 = exercise.isBodyweight
            ? r0.toDouble()
            : estimate1Rm(w0, r0, rpe: s0.rpe);
        if (!e1rm0.isFinite || e1rm0 <= 0) continue;

        for (var i = 1; i < working.length; i++) {
          final sk = working[i];
          final wk = sk.weightKg.isFinite ? sk.weightKg : 0.0;
          final rk = sk.effectiveReps;
          if (rk <= 0) continue;
          if (!exercise.isBodyweight && wk <= 0) continue;

          // Ignore steep drop-sets (< 75% of Set 1 weight) so intentional
          // pump sets do not corrupt working-set fatigue decay.
          if (!exercise.isBodyweight && wk < w0 * 0.75) continue;

          final double ratio;
          if (exercise.isBodyweight || (wk - w0).abs() < 0.01) {
            final bothHaveRpe = s0.rpe != null &&
                s0.rpe!.isFinite &&
                sk.rpe != null &&
                sk.rpe!.isFinite;
            if (bothHaveRpe) {
              final eff0 = r0 + _rirFromRpe(s0.rpe);
              final effK = rk + _rirFromRpe(sk.rpe);
              ratio = eff0 > 0 ? effK / eff0 : 1.0;
            } else {
              ratio = rk / r0;
            }
          } else {
            final e1rmK = estimate1Rm(wk, rk, rpe: sk.rpe);
            ratio = e1rmK > 0 ? e1rmK / e1rm0 : 1.0;
          }
          if (!ratio.isFinite || ratio <= 0) continue;

          // Implied per-set geometric retention: ratio ≈ (1 - k)^i
          final clampedRatio = ratio.clamp(0.45, 1.02);
          final impliedDrop =
              (1.0 - math.pow(clampedRatio, 1.0 / i).toDouble()).clamp(0.0, 0.22);
          weightedSum += recencyW * impliedDrop;
          totalWeight += recencyW;
        }
      }
    }

    final rawK = totalWeight > 0 ? weightedSum / totalWeight : priorK;
    final clamped = rawK.isFinite ? rawK.clamp(0.02, 0.14) : priorK;
    return double.parse(clamped.toStringAsFixed(4));
  }

  /// Rest-interval recovery modifier grounded in Singer et al. (2024)
  /// Bayesian meta-analysis: shorter rests amplify intra-exercise fatigue
  /// carry-over (`<=60s` -> `1.35x`, `61..95s` -> `1.05x`, `>=120s` -> `0.80x`).
  double restIntervalFatigueModifier(int restSeconds) {
    final safeRest = restSeconds.clamp(15, 360);
    if (safeRest <= 60) return 1.35;
    if (safeRest <= 95) return 1.05;
    if (safeRest >= 120) return 0.80;
    // Smooth linear transition between 95s (1.05) and 120s (0.80).
    return 1.05 - ((safeRest - 95) / 25.0) * 0.25;
  }

  /// Predicts realistic sequential set-by-set working targets (weight, reps,
  /// RIR, fatigue %, and automatic rep-range back-offs) for [setCount] working
  /// sets of [exercise].
  ///
  /// Combines:
  /// 1. Personal intra-exercise fatigue decay (`kDecay` in `0.02..0.14`) blended
  ///    with exercise-class Bayesian priors (7%/set compound, 5%/set isolation).
  /// 2. Rest-interval recovery modifier (Singer et al., 2024).
  /// 3. Intra-session prior-exercise fatigue (exercise order + prior direct &
  ///    synergist muscle overlap earlier in the workout).
  /// 4. Target rep-range preservation (`[repFloor, targetReps]` where default
  ///    `repFloor = max(4, targetReps - 2)`): holds Set 1's load with realistic
  ///    fatigue-adjusted reps while inside the band, and steps down by -1 or -2
  ///    real equipment increments when cumulative fatigue would drop reps below
  ///    the floor at the prescribed RIR (`1–2 RIR` compounds, `0–1 RIR`
  ///    isolations, `3–4 RIR` deloads; Robinson et al. 2024 / Refalo et al. 2023).
  List<SequentialSetTarget> predictWorkingSetSequence({
    required Exercise exercise,
    required List<WorkoutSession> sessions,
    required int setCount,
    required double set1WeightKg,
    required int targetReps,
    int? repRangeMin,
    int restSeconds = 90,
    int exerciseOrderIndex = 0,
    Set<MuscleGroup> priorPrimaryMuscles = const {},
    Set<MuscleGroup> priorSynergistMuscles = const {},
    Set<MuscleSubgroup> priorDirectSubgroups = const {},
    Set<MuscleSubgroup> priorSynergistSubgroups = const {},
    double? estimated1RmKg,
    double? personalizedSlope,
    double fatigueScore = 0.0,
    bool isDeload = false,
    List<ActiveInjury> activeInjuries = const [],
    double? baseWeightKg,
    DateTime? now,
  }) {
    final safeSetCount = setCount.clamp(1, 12);
    final safeTargetReps = targetReps.clamp(1, 50);
    final defaultFloor = math.max(4, safeTargetReps - 2);
    final repFloor = (repRangeMin ?? defaultFloor).clamp(1, safeTargetReps);
    final safeRest = restSeconds.clamp(15, 360);
    final safeOrder = math.max(0, exerciseOrderIndex);
    final isWeighted = !exercise.isBodyweight ||
        (exercise.id == 'ex_weighted_dip' &&
            set1WeightKg.isFinite &&
            set1WeightKg > 0);
    final snappedSet1Weight = isWeighted
        ? snapWeightKg(set1WeightKg, exercise, baseWeightKg: baseWeightKg)
        : 0.0;

    final injuryAdj = activeInjuries.isEmpty
        ? InjuryAdjustment.none
        : InjuryLoadEngine.evaluateExerciseForInjuries(
            exercise,
            activeInjuries,
          );
    final isIsolation = _isIsolationExercise(exercise);
    final rirLabel = (injuryAdj.isAffected && injuryAdj.minRir != null)
        ? '${injuryAdj.minRir}+ RIR'
        : isDeload
            ? '3–4 RIR'
            : (isIsolation ? '0–1 RIR' : '1–2 RIR');

    final kDecay = learnIntraExerciseFatigueDecay(exercise, sessions, now: now);
    final restMod = restIntervalFatigueModifier(safeRest);

    final orderFactor = math.min(0.20, safeOrder * 0.025);
    var overlapFactor = 0.0;
    final hasSubgroupContext =
        priorDirectSubgroups.isNotEmpty || priorSynergistSubgroups.isNotEmpty;
    if (hasSubgroupContext) {
      final profile = subgroupsForExercise(exercise);
      if (profile.directSubgroups.any(priorDirectSubgroups.contains)) {
        overlapFactor += 0.18;
      } else if (profile.directSubgroups
          .any(priorSynergistSubgroups.contains)) {
        overlapFactor += 0.10;
      }
      if (profile.synergistSubgroups.any(priorDirectSubgroups.contains)) {
        overlapFactor += 0.06;
      }
    } else {
      if (priorPrimaryMuscles.contains(exercise.primaryMuscle)) {
        overlapFactor += 0.18;
      } else if (priorSynergistMuscles.contains(exercise.primaryMuscle)) {
        overlapFactor += 0.10;
      }
      if (exercise.secondaryMuscles.any(priorPrimaryMuscles.contains)) {
        overlapFactor += 0.06;
      }
    }
    final safeFatigue =
        fatigueScore.isFinite ? fatigueScore.clamp(0.0, 1.0) : 0.0;
    final systemicFactor = 1.0 + orderFactor + overlapFactor + safeFatigue * 0.12;
    final deloadScale = isDeload ? 0.35 : 1.0;

    final effectiveK =
        (kDecay * restMod * systemicFactor * deloadScale).clamp(0.01, 0.25);
    final slope = (personalizedSlope != null && personalizedSlope.isFinite)
        ? personalizedSlope.clamp(0.014, 0.048)
        : priorSlopePerRep;
    final effectiveTargetReps =
        isDeload ? math.max(1, safeTargetReps - 2) : safeTargetReps;
    final baseIntensity =
        personalizedIntensityForReps(effectiveTargetReps, slope);

    int estimateRepGainForBackoff(double backoffWeightKg) {
      if (snappedSet1Weight <= 0 || backoffWeightKg >= snappedSet1Weight) {
        return 0;
      }
      final targetInt = baseIntensity * (backoffWeightKg / snappedSet1Weight);
      var recoveredReps = effectiveTargetReps;
      for (var r = effectiveTargetReps + 1; r <= effectiveTargetReps + 8; r++) {
        if (personalizedIntensityForReps(r, slope) >= targetInt) {
          recoveredReps = r;
        } else {
          break;
        }
      }
      return math.max(1, recoveredReps - effectiveTargetReps);
    }

    final targets = <SequentialSetTarget>[];
    for (var i = 0; i < safeSetCount; i++) {
      if (i == 0) {
        final loadText = isWeighted && snappedSet1Weight > 0
            ? '${snappedSet1Weight.toStringAsFixed(1)} kg'
            : 'bodyweight';
        targets.add(
          SequentialSetTarget(
            setIndex: 0,
            weightKg: snappedSet1Weight,
            targetReps: effectiveTargetReps,
            targetRirLabel: rirLabel,
            predictedFatigueDropPct: 0.0,
            isBackoffForRepRange: false,
            rationale:
                'Set 1 anchor at $loadText × $effectiveTargetReps ($rirLabel, ${safeRest}s rest).',
          ),
        );
        continue;
      }

      final retention =
          math.pow(1.0 - effectiveK, i).toDouble().clamp(0.50, 1.0);
      final dropPct =
          double.parse(((1.0 - retention) * 100.0).toStringAsFixed(1));
      final predictedRepsAtSet1 =
          (effectiveTargetReps * retention).round().clamp(1, effectiveTargetReps);

      if (!isWeighted ||
          snappedSet1Weight <= 0 ||
          predictedRepsAtSet1 >= repFloor) {
        final loadText = isWeighted && snappedSet1Weight > 0
            ? '${snappedSet1Weight.toStringAsFixed(1)} kg'
            : 'bodyweight';
        targets.add(
          SequentialSetTarget(
            setIndex: i,
            weightKg: snappedSet1Weight,
            targetReps: predictedRepsAtSet1,
            targetRirLabel: rirLabel,
            predictedFatigueDropPct: dropPct,
            isBackoffForRepRange: false,
            rationale:
                'Set ${i + 1}: hold $loadText — ${dropPct.toStringAsFixed(1)}% fatigue (${safeRest}s rest) projects $predictedRepsAtSet1 reps at $rirLabel (inside $repFloor–$safeTargetReps band).',
          ),
        );
        continue;
      }

      // Cumulative fatigue would push reps below repFloor: step down by -1 or
      // -2 real equipment increments to stay inside [repFloor, safeTargetReps].
      var chosenWeight = stepDownWeightKg(
        snappedSet1Weight,
        exercise,
        baseWeightKg: baseWeightKg,
      );
      if (chosenWeight <= 0) chosenWeight = snappedSet1Weight;
      var repGain = estimateRepGainForBackoff(chosenWeight);
      var projectedReps = predictedRepsAtSet1 + repGain;

      if (projectedReps < repFloor) {
        final secondStep = stepDownWeightKg(
          chosenWeight,
          exercise,
          baseWeightKg: baseWeightKg,
        );
        if (secondStep > 0 && secondStep < chosenWeight) {
          chosenWeight = secondStep;
          repGain = estimateRepGainForBackoff(chosenWeight);
          projectedReps = predictedRepsAtSet1 + repGain;
        }
      }

      chosenWeight = chosenWeight > 0
          ? snapWeightKg(chosenWeight, exercise, baseWeightKg: baseWeightKg)
          : snappedSet1Weight;
      final didBackoff = chosenWeight < snappedSet1Weight;
      final finalReps = didBackoff
          ? projectedReps.clamp(repFloor, safeTargetReps)
          : predictedRepsAtSet1;

      targets.add(
        SequentialSetTarget(
          setIndex: i,
          weightKg: chosenWeight,
          targetReps: finalReps,
          targetRirLabel: rirLabel,
          predictedFatigueDropPct: dropPct,
          isBackoffForRepRange: didBackoff,
          rationale: didBackoff
              ? 'Set ${i + 1} back-off (-${(snappedSet1Weight - chosenWeight).toStringAsFixed(1)} kg): ${dropPct.toStringAsFixed(1)}% fatigue would drop reps below $repFloor — stepping to ${chosenWeight.toStringAsFixed(1)} kg preserves $finalReps reps ($rirLabel).'
              : 'Set ${i + 1}: at minimum equipment load (${chosenWeight.toStringAsFixed(1)} kg), targeting $finalReps reps ($rirLabel).',
        ),
      );
    }

    return targets;
  }
}

class _SessionMetric {
  const _SessionMetric({
    required this.day,
    required this.best1Rm,
    required this.topWeightKg,
    required this.topWeightAtModalReps,
    required this.completionRate,
    required this.hitTargetRepsRate,
    required this.avgActualReps,
    required this.avgRpe,
    required this.modalReps,
  });

  final DateTime day;
  final double best1Rm;
  final double topWeightKg;
  final double topWeightAtModalReps;
  final double completionRate;
  final double hitTargetRepsRate;
  final double avgActualReps;
  final double? avgRpe;
  final int modalReps;
}

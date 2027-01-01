import 'dart:math' as math;

import 'package:collection/collection.dart';

import '../models/exercise.dart';
import '../models/routine.dart';
import '../models/user_profile.dart';
import '../models/workout.dart';
import 'hypertrophy_science_engine.dart';
import 'injury_load_engine.dart';
import 'plate_loader_engine.dart';
import 'progression_engine.dart';

/// Stability-first routine evolution decision for a single scheduled exercise.
enum RoutineEvolutionDecision {
  keep,
  considerSwap;

  String get label => switch (this) {
        RoutineEvolutionDecision.keep => 'Keep',
        RoutineEvolutionDecision.considerSwap => 'Consider Swap',
      };
}

/// ML evaluation of one exercise inside a [Routine]'s [TrainingDayTemplate].
class RoutineEvolutionRecommendation {
  const RoutineEvolutionRecommendation({
    required this.routineId,
    required this.dayId,
    required this.dayName,
    required this.exerciseId,
    required this.exerciseName,
    required this.decision,
    required this.tenureDays,
    required this.minTenureDays,
    required this.sessionCount,
    required this.e1RmTrendPercent,
    required this.recentPeak1RmKg,
    required this.avgRecentRpe,
    required this.rationale,
    this.recommendedReplacementId,
    this.recommendedReplacementName,
    this.recommendedReplacementEquipment,
  });

  final String routineId;
  final String dayId;
  final String dayName;
  final String exerciseId;
  final String exerciseName;
  final RoutineEvolutionDecision decision;
  final int tenureDays;
  final int minTenureDays;
  final int sessionCount;
  final double e1RmTrendPercent;
  final double recentPeak1RmKg;
  final double? avgRecentRpe;
  final String rationale;
  final String? recommendedReplacementId;
  final String? recommendedReplacementName;
  final String? recommendedReplacementEquipment;

  bool get shouldSwap =>
      decision == RoutineEvolutionDecision.considerSwap &&
      recommendedReplacementId != null;

  Map<String, dynamic> toJson() => {
        'routineId': routineId,
        'dayId': dayId,
        'dayName': dayName,
        'exerciseId': exerciseId,
        'exerciseName': exerciseName,
        'decision': decision.name,
        'tenureDays': tenureDays,
        'minTenureDays': minTenureDays,
        'sessionCount': sessionCount,
        'e1RmTrendPercent': _safeFixed(e1RmTrendPercent, 2),
        'recentPeak1RmKg': _safeFixed(recentPeak1RmKg, 1),
        'avgRecentRpe':
            avgRecentRpe != null ? _safeFixed(avgRecentRpe!, 1) : null,
        'rationale': rationale,
        'recommendedReplacementId': recommendedReplacementId,
        'recommendedReplacementName': recommendedReplacementName,
        'recommendedReplacementEquipment': recommendedReplacementEquipment,
      };
}

double _safeFixed(double value, int digits) =>
    value.isFinite ? double.parse(value.toStringAsFixed(digits)) : 0.0;

/// Full stability-first ML audit of a [Routine].
class RoutineEvolutionReport {
  const RoutineEvolutionReport({
    required this.routineId,
    required this.routineName,
    required this.minTenureDays,
    required this.evaluations,
    required this.evaluatedAt,
  });

  final String routineId;
  final String routineName;
  final int minTenureDays;
  final List<RoutineEvolutionRecommendation> evaluations;
  final DateTime evaluatedAt;

  List<RoutineEvolutionRecommendation> get swapCandidates =>
      evaluations.where((e) => e.shouldSwap).toList(growable: false);

  int get keepCount => evaluations.length - swapCandidates.length;

  bool get hasSwapCandidates => swapCandidates.isNotEmpty;

  String get headline => hasSwapCandidates
      ? '${swapCandidates.length} Long-Term Plateau${swapCandidates.length == 1 ? '' : 's'} Detected ($minTenureDays+ Days)'
      : 'Routine Locked for Observable Progress';

  String get summary => hasSwapCandidates
      ? 'Keeping $keepCount/${evaluations.length} lifts unchanged. Only long-tenure ($minTenureDays+ day) stalled lifts are flagged for optional rotation.'
      : 'All ${evaluations.length} lifts are progressing or within the ${(minTenureDays / 30).toStringAsFixed(1)}-month mesocycle stability window. No random swaps.';

  Map<String, dynamic> toJson() => {
        'routineId': routineId,
        'routineName': routineName,
        'minTenureDays': minTenureDays,
        'evaluatedAt': evaluatedAt.toIso8601String(),
        'evaluatedCount': evaluations.length,
        'keepCount': keepCount,
        'swapCandidateCount': swapCandidates.length,
        'headline': headline,
        'summary': summary,
        'swapCandidates': swapCandidates.map((e) => e.toJson()).toList(),
        'evaluations': evaluations.map((e) => e.toJson()).toList(),
      };
}

class _SessionPeak {
  const _SessionPeak({
    required this.timestamp,
    required this.peak1RmKg,
    required this.completionRate,
    this.avgRpe,
  });

  final DateTime timestamp;
  final double peak1RmKg;
  final double completionRate;
  final double? avgRpe;
}

/// Stability-first ML routine advisor.
///
/// Strongly prioritizes keeping routines unchanged so progressive overload is
/// observable over time. NEVER recommends random variety swaps. Only flags an
/// exercise for optional replacement when:
/// 1. It has been trained consistently for at least [defaultMinTenureDays]
///    (3.5 months; configurable 90–120 days) with at least [minSessions] logged
///    sessions, AND
/// 2. ML e1RM trend analysis confirms a genuine multi-session plateau (flat or
///    negative e1RM slope with no new peak across the last 4+ sessions and high
///    RPE / declining completion or negative momentum).
class RoutineEvolutionEngine {
  const RoutineEvolutionEngine({
    this.progressionEngine = const ProgressionEngine(),
    this.defaultMinTenureDays = 105,
    this.minSessions = 6,
  });

  final ProgressionEngine progressionEngine;

  /// Default minimum tenure (105 days ≈ 3.5 months) before any routine swap
  /// may even be considered.
  final int defaultMinTenureDays;

  /// Minimum distinct logged sessions required before evaluating a plateau.
  final int minSessions;

  /// Evaluates every exercise in [routine] against historical [sessions].
  RoutineEvolutionReport evaluateRoutine({
    required Routine routine,
    required List<WorkoutSession> sessions,
    required List<Exercise> catalog,
    Map<String, double> subgroupBiases = const {},
    Set<String> ignoredSubgroups = const {},
    Set<String> excludedPatterns = const {},
    Set<String> excludedExerciseIds = const {},
    List<ActiveInjury> activeInjuries = const [],
    TrainingPhaseType phase = TrainingPhaseType.maintain,
    int? minTenureDays,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final requiredTenure = (minTenureDays ?? defaultMinTenureDays).clamp(90, 180);
    final byId = {for (final ex in catalog) ex.id: ex};
    final evaluations = <RoutineEvolutionRecommendation>[];

    // Compute planned anatomical subgroup deficits so plateau swaps prefer
    // candidates that close under-dosed (and especially high-bias) subgroups.
    final scienceVolumes = const HypertrophyScienceEngine()
        .computeFractionalWeeklyVolume(
      activeRoutine: routine,
      sessions: sessions,
      catalog: catalog,
      subgroupBiases: subgroupBiases,
      ignoredSubgroups: ignoredSubgroups,
      phase: phase,
      now: clock,
    );
    final phaseScale = HypertrophyScienceEngine.phaseVolumeMultiplier(phase);
    final underDosedSubgroups = <MuscleSubgroup, double>{};
    for (final mv in scienceVolumes) {
      for (final sg in mv.subgroups) {
        if (sg.isIgnored || ignoredSubgroups.contains(sg.subgroup.name)) {
          continue;
        }
        final rawScaledMin =
            sg.subgroup.optimalMinSets * sg.biasMultiplier * phaseScale;
        if (sg.biasMultiplier < 0.995 &&
            sg.plannedFractionalSets + 0.49 >= rawScaledMin) {
          continue;
        }
        final deficit = sg.optimalMinSets - sg.plannedFractionalSets;
        if (deficit > 0.49) {
          final weight = sg.biasMultiplier > 1.0
              ? 1.0 + (sg.biasMultiplier - 1.0) * 2.0
              : sg.biasMultiplier;
          underDosedSubgroups[sg.subgroup] = weight;
        }
      }
    }

    for (final day in routine.days) {
      final dayExerciseIds = day.exercises.map((e) => e.exerciseId).toSet();
      for (final slot in day.exercises) {
        final exercise = byId[slot.exerciseId];
        if (exercise == null) continue;
        final rec = _evaluateExercise(
          routine: routine,
          day: day,
          dayExerciseIds: dayExerciseIds,
          exercise: exercise,
          sessions: sessions,
          catalog: catalog,
          underDosedSubgroups: underDosedSubgroups,
          excludedPatterns: excludedPatterns,
          excludedExerciseIds: excludedExerciseIds,
          activeInjuries: activeInjuries,
          minTenureDays: requiredTenure,
          now: clock,
        );
        if (rec.shouldSwap && rec.recommendedReplacementId != null) {
          dayExerciseIds.add(rec.recommendedReplacementId!);
        }
        evaluations.add(rec);
      }
    }

    return RoutineEvolutionReport(
      routineId: routine.id,
      routineName: routine.name,
      minTenureDays: requiredTenure,
      evaluations: evaluations,
      evaluatedAt: clock,
    );
  }

  RoutineEvolutionRecommendation _evaluateExercise({
    required Routine routine,
    required TrainingDayTemplate day,
    required Set<String> dayExerciseIds,
    required Exercise exercise,
    required List<WorkoutSession> sessions,
    required List<Exercise> catalog,
    required Map<MuscleSubgroup, double> underDosedSubgroups,
    required Set<String> excludedPatterns,
    required Set<String> excludedExerciseIds,
    required List<ActiveInjury> activeInjuries,
    required int minTenureDays,
    required DateTime now,
  }) {
    final allPeaks = _extractSessionPeaks(exercise, sessions);
    if (allPeaks.isEmpty) {
      return RoutineEvolutionRecommendation(
        routineId: routine.id,
        dayId: day.id,
        dayName: day.name,
        exerciseId: exercise.id,
        exerciseName: exercise.name,
        decision: RoutineEvolutionDecision.keep,
        tenureDays: 0,
        minTenureDays: minTenureDays,
        sessionCount: 0,
        e1RmTrendPercent: 0.0,
        recentPeak1RmKg: 0.0,
        avgRecentRpe: null,
        rationale:
            'Keep in routine — building baseline history (0/$minTenureDays days). Consistency comes first.',
      );
    }

    // Evaluate tenure & plateau strictly on the contiguous recent training block
    // (breaking on >60-day layoffs so comeback sessions never compare against
    // pre-hiatus peaks).
    const maxGapDays = 60;
    final contiguousReversed = <_SessionPeak>[allPeaks.last];
    for (var i = allPeaks.length - 2; i >= 0; i--) {
      final gapDays = allPeaks[i + 1]
          .timestamp
          .difference(allPeaks[i].timestamp)
          .inDays;
      if (gapDays > maxGapDays) break;
      contiguousReversed.add(allPeaks[i]);
    }
    final peaks = contiguousReversed.reversed.toList();

    final firstAt = peaks.first.timestamp;
    final lastAt = peaks.last.timestamp;
    final tenureDays = math.max(0, lastAt.difference(firstAt).inDays);
    final daysSinceLast = now.difference(lastAt).inDays;
    final recentPeak = peaks.last.peak1RmKg;

    final recentWindow =
        peaks.length > 5 ? peaks.sublist(peaks.length - 5) : peaks;
    final rpeValues =
        recentWindow.map((p) => p.avgRpe).whereType<double>().toList();
    final avgRecentRpe = rpeValues.isEmpty
        ? null
        : rpeValues.reduce((a, b) => a + b) / rpeValues.length;
    final avgCompletion = recentWindow
            .map((p) => p.completionRate)
            .reduce((a, b) => a + b) /
        recentWindow.length;

    final trendPct = _computeTrendPercent(recentWindow);

    // Gate 0: Require recent activity relative to `now` (no swaps after a >60d hiatus).
    if (daysSinceLast > maxGapDays) {
      return RoutineEvolutionRecommendation(
        routineId: routine.id,
        dayId: day.id,
        dayName: day.name,
        exerciseId: exercise.id,
        exerciseName: exercise.name,
        decision: RoutineEvolutionDecision.keep,
        tenureDays: tenureDays,
        minTenureDays: minTenureDays,
        sessionCount: peaks.length,
        e1RmTrendPercent: trendPct,
        recentPeak1RmKg: recentPeak,
        avgRecentRpe: avgRecentRpe,
        rationale:
            'Keep in routine — last logged $daysSinceLast days ago. Re-establish consistent recent sessions before considering a swap.',
      );
    }

    // Gate 1: Strict 3–4 month tenure & minimum session gate.
    if (tenureDays < minTenureDays || peaks.length < minSessions) {
      return RoutineEvolutionRecommendation(
        routineId: routine.id,
        dayId: day.id,
        dayName: day.name,
        exerciseId: exercise.id,
        exerciseName: exercise.name,
        decision: RoutineEvolutionDecision.keep,
        tenureDays: tenureDays,
        minTenureDays: minTenureDays,
        sessionCount: peaks.length,
        e1RmTrendPercent: trendPct,
        recentPeak1RmKg: recentPeak,
        avgRecentRpe: avgRecentRpe,
        rationale:
            'Keep in routine — $tenureDays/$minTenureDays days (${peaks.length} sessions). Staying locked in preserves observable progressive overload.',
      );
    }

    // Gate 2: Never swap a lift that is still progressing!
    if (trendPct > 0.5) {
      return RoutineEvolutionRecommendation(
        routineId: routine.id,
        dayId: day.id,
        dayName: day.name,
        exerciseId: exercise.id,
        exerciseName: exercise.name,
        decision: RoutineEvolutionDecision.keep,
        tenureDays: tenureDays,
        minTenureDays: minTenureDays,
        sessionCount: peaks.length,
        e1RmTrendPercent: trendPct,
        recentPeak1RmKg: recentPeak,
        avgRecentRpe: avgRecentRpe,
        rationale:
            'Keep in routine — still progressing (+${trendPct.toStringAsFixed(1)}% e1RM trend over $tenureDays days). Never swap a working lift.',
      );
    }

    // Gate 3: Confirm a genuine multi-session plateau (stalled peak across last
    // 4+ sessions AND either high RPE, missed reps, or negative e1RM momentum).
    final lastFour = peaks.sublist(peaks.length - 4);
    final priorPeaks = peaks.sublist(0, peaks.length - 4);
    final historicalBestBeforeLastFour = priorPeaks.isEmpty
        ? lastFour.first.peak1RmKg
        : priorPeaks.map((p) => p.peak1RmKg).reduce(math.max);
    final recentBest = lastFour.map((p) => p.peak1RmKg).reduce(math.max);
    final noNewPeak = recentBest <= historicalBestBeforeLastFour * 1.005;
    final highStrainOrDecline = (avgRecentRpe != null && avgRecentRpe >= 8.5) ||
        avgCompletion < 0.90 ||
        trendPct <= -1.0;

    if (!noNewPeak || !highStrainOrDecline) {
      return RoutineEvolutionRecommendation(
        routineId: routine.id,
        dayId: day.id,
        dayName: day.name,
        exerciseId: exercise.id,
        exerciseName: exercise.name,
        decision: RoutineEvolutionDecision.keep,
        tenureDays: tenureDays,
        minTenureDays: minTenureDays,
        sessionCount: peaks.length,
        e1RmTrendPercent: trendPct,
        recentPeak1RmKg: recentPeak,
        avgRecentRpe: avgRecentRpe,
        rationale:
            'Keep in routine — $tenureDays days logged without confirmed fatigue plateau. Continue progressive overload.',
      );
    }

    // All stability & plateau gates passed: pick the best stimulus-variation swap.
    final replacement = _pickReplacement(
      current: exercise,
      routine: routine,
      dayExerciseIds: dayExerciseIds,
      catalog: catalog,
      underDosedSubgroups: underDosedSubgroups,
      excludedPatterns: excludedPatterns,
      excludedExerciseIds: excludedExerciseIds,
      activeInjuries: activeInjuries,
    );

    if (replacement == null) {
      return RoutineEvolutionRecommendation(
        routineId: routine.id,
        dayId: day.id,
        dayName: day.name,
        exerciseId: exercise.id,
        exerciseName: exercise.name,
        decision: RoutineEvolutionDecision.keep,
        tenureDays: tenureDays,
        minTenureDays: minTenureDays,
        sessionCount: peaks.length,
        e1RmTrendPercent: trendPct,
        recentPeak1RmKg: recentPeak,
        avgRecentRpe: avgRecentRpe,
        rationale:
            'Plateau detected after $tenureDays days, but no distinct same-muscle replacement is available in this environment.',
      );
    }

    final repProfile = subgroupsForExercise(replacement);
    final boostedLabels = [
      for (final sg in repProfile.directSubgroups)
        if (underDosedSubgroups.containsKey(sg)) sg.label,
    ];
    final subgroupNote = boostedLabels.isNotEmpty
        ? ' Also boosts under-dosed ${boostedLabels.join(', ')}.'
        : '';

    final rpeText =
        avgRecentRpe != null ? ' at avg RPE ${avgRecentRpe.toStringAsFixed(1)}' : '';
    return RoutineEvolutionRecommendation(
      routineId: routine.id,
      dayId: day.id,
      dayName: day.name,
      exerciseId: exercise.id,
      exerciseName: exercise.name,
      decision: RoutineEvolutionDecision.considerSwap,
      tenureDays: tenureDays,
      minTenureDays: minTenureDays,
      sessionCount: peaks.length,
      e1RmTrendPercent: trendPct,
      recentPeak1RmKg: recentPeak,
      avgRecentRpe: avgRecentRpe,
      rationale:
          'Stalled for 4+ sessions (${trendPct.toStringAsFixed(1)}% e1RM trend$rpeText) after $tenureDays days (${peaks.length} sessions). Rotating to ${replacement.name} (${replacement.equipment.label}) provides a fresh ${exercise.primaryMuscle.label.toLowerCase()} stimulus.$subgroupNote',
      recommendedReplacementId: replacement.id,
      recommendedReplacementName: replacement.name,
      recommendedReplacementEquipment: replacement.equipment.label,
    );
  }

  List<_SessionPeak> _extractSessionPeaks(
    Exercise exercise,
    List<WorkoutSession> sessions,
  ) {
    final sorted = [...sessions]
      ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
    final peaks = <_SessionPeak>[];

    for (final session in sorted) {
      final log = session.exercises
          .firstWhereOrNull((e) => e.exerciseId == exercise.id);
      if (log == null) continue;
      final workingSets = log.sets.where((s) => !s.isWarmup).toList();
      if (workingSets.isEmpty) continue;

      var bestScore = 0.0;
      var completedCount = 0;
      final rpes = <double>[];

      for (final s in workingSets) {
        if (s.completed) completedCount++;
        if (s.rpe != null && s.rpe!.isFinite) {
          rpes.add(s.rpe!.clamp(1.0, 10.0));
        }
        final reps =
            (s.actualReps ?? (s.completed ? s.targetReps : 0)).clamp(0, 100);
        if (reps <= 0) continue;
        if (!exercise.isBodyweight &&
            (!s.weightKg.isFinite || s.weightKg <= 0)) {
          continue;
        }
        final score = exercise.isBodyweight
            ? reps.toDouble()
            : progressionEngine.estimate1Rm(s.weightKg, reps, rpe: s.rpe);
        if (score.isFinite && score > bestScore) bestScore = score;
      }

      if (!bestScore.isFinite || bestScore <= 0) continue;
      peaks.add(
        _SessionPeak(
          timestamp: session.completedAt ?? session.startedAt,
          peak1RmKg: bestScore,
          completionRate: completedCount / workingSets.length,
          avgRpe: rpes.isEmpty
              ? null
              : rpes.reduce((a, b) => a + b) / rpes.length,
        ),
      );
    }

    peaks.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return peaks;
  }

  /// Computes percentage change from the first to the last point of an OLS
  /// linear regression over [window] (in session-index space).
  double _computeTrendPercent(List<_SessionPeak> window) {
    if (window.length < 2) return 0.0;
    final n = window.length;
    final meanX = (n - 1) / 2.0;
    final meanY =
        window.map((p) => p.peak1RmKg).reduce((a, b) => a + b) / n;
    if (!meanY.isFinite || meanY <= 0) return 0.0;

    var num = 0.0;
    var den = 0.0;
    for (var i = 0; i < n; i++) {
      final dx = i - meanX;
      num += dx * (window[i].peak1RmKg - meanY);
      den += dx * dx;
    }
    if (!den.isFinite || den <= 0) return 0.0;
    final slopePerSession = num / den;
    final deltaOverWindow = slopePerSession * (n - 1);
    final pct = (deltaOverWindow / meanY) * 100.0;
    return pct.isFinite ? pct : 0.0;
  }

  Exercise? _pickReplacement({
    required Exercise current,
    required Routine routine,
    required Set<String> dayExerciseIds,
    required List<Exercise> catalog,
    Map<MuscleSubgroup, double> underDosedSubgroups = const {},
    Set<String> excludedPatterns = const {},
    Set<String> excludedExerciseIds = const {},
    List<ActiveInjury> activeInjuries = const [],
  }) {
    final allowedEquipment = _allowedEquipmentFor(routine.environment);
    final catalogById = {for (final ex in catalog) ex.id: ex};
    final dayExercises = [
      for (final id in dayExerciseIds)
        if (catalogById[id] != null) catalogById[id]!,
    ];
    final routineExerciseIds = {
      for (final d in routine.days)
        for (final e in d.exercises) e.exerciseId,
    };
    final candidates = catalog.where((c) {
      if (c.id == current.id) return false;
      if (dayExerciseIds.contains(c.id)) return false;
      if (c.primaryMuscle != current.primaryMuscle) return false;
      if (!allowedEquipment.contains(c.equipment)) return false;
      // P0.1: Hard contraindication & temporary injury filter BEFORE scoring.
      if (isExerciseContraindicated(
            c,
            excludedPatterns: excludedPatterns,
            excludedExerciseIds: excludedExerciseIds,
          ) ||
          InjuryLoadEngine.isExerciseBlockedByInjuries(c, activeInjuries)) {
        return false;
      }
      // P0.3: Same-day biomechanical redundancy check (excluding replaced exercise).
      if (isBiomechanicallyRedundantOnDay(
        c,
        dayExercises,
        excludingExerciseId: current.id,
      )) {
        return false;
      }
      return true;
    }).toList();

    if (candidates.isEmpty) return null;

    double score(Exercise c) {
      var s = 0.0;
      // Prefer a different equipment modality to break mechanical accommodation.
      if (c.equipment != current.equipment) s += 30;
      // Prefer cables & machines for high stimulus-to-fatigue hypertrophy swaps.
      if (c.equipment == EquipmentType.cable) s += 15;
      if (c.equipment == EquipmentType.machine) s += 10;
      if (c.equipment == EquipmentType.dumbbell) s += 8;
      // Joint-safety preference bonus when temporary injuries are active.
      s += InjuryLoadEngine.jointSafetyBonus(c, activeInjuries);
      // Prefer exercises not already used on another day of this routine.
      if (!routineExerciseIds.contains(c.id)) s += 6;
      // Shared secondary muscle overlap keeps movement pattern aligned.
      final overlap = c.secondaryMuscles
          .where((m) => current.secondaryMuscles.contains(m))
          .length;
      s += overlap * 5;
      // Composite multi-muscle subgroup affinity: keep stalled Quads -> Quads,
      // Hamstrings -> Hamstrings, Calves -> Calves, Side Delts -> Side Delts.
      const compositeMacros = {
        MuscleGroup.legs,
        MuscleGroup.shoulders,
        MuscleGroup.back,
      };
      if (compositeMacros.contains(current.primaryMuscle)) {
        final curProf = subgroupsForExercise(current);
        final candProf = subgroupsForExercise(c);
        if (candProf.directSubgroups.any(curProf.directSubgroups.contains)) {
          s += 35.0;
        }
      }
      // Subgroup-coverage bonus: prioritize candidates whose directSubgroups
      // close under-dosed (and especially high-bias) anatomical subgroups.
      if (underDosedSubgroups.isNotEmpty) {
        final prof = subgroupsForExercise(c);
        for (final sg in prof.directSubgroups) {
          final w = underDosedSubgroups[sg];
          if (w != null) s += 22.0 * w;
        }
        for (final sg in prof.synergistSubgroups) {
          final w = underDosedSubgroups[sg];
          if (w != null) s += 8.0 * w;
        }
      }
      return s;
    }

    candidates.sort((a, b) {
      final cmp = score(b).compareTo(score(a));
      if (cmp != 0) return cmp;
      final nameCmp = a.name.compareTo(b.name);
      if (nameCmp != 0) return nameCmp;
      return a.id.compareTo(b.id);
    });
    return candidates.first;
  }

  Set<EquipmentType> _allowedEquipmentFor(RoutineEnvironment env) =>
      switch (env) {
        RoutineEnvironment.hotel => const {
            EquipmentType.dumbbell,
            EquipmentType.bodyweight,
            EquipmentType.band,
          },
        RoutineEnvironment.home => const {
            EquipmentType.barbell,
            EquipmentType.dumbbell,
            EquipmentType.kettlebell,
            EquipmentType.bodyweight,
            EquipmentType.band,
          },
        RoutineEnvironment.gym || RoutineEnvironment.custom =>
          EquipmentType.values.toSet(),
      };

  /// Plans consistency-first ML set, rep, and weight adjustments for every
  /// exercise in [dayTemplate] when the user taps **Start Workout**.
  ///
  /// Biases strongly toward the latest [recentWindowDays] (default 90 days /
  /// 3 months). Never changes sets, reps, or weight for the sake of changing:
  /// only recommends an adjustment when the user shows a clear indication of
  /// progressing (clean multi-session mastery or low-RPE headroom) or genuine
  /// fatigue overload.
  DayWorkoutAdjustmentPlan planDayAdjustments({
    required TrainingDayTemplate dayTemplate,
    required List<WorkoutSession> sessions,
    required List<Exercise> catalog,
    int recentWindowDays = 90,
    double? userBodyWeightKg,
    double minProgressionConfidence =
        ProgressionEngine.defaultMinProgressionConfidence,
    TrainingPhaseType trainingPhase = TrainingPhaseType.maintain,
    List<ActiveInjury> activeInjuries = const [],
    Map<String, double>? exerciseBaseWeightsKg,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final effectiveWindowDays = recentWindowDays.clamp(14, 365);
    final effectiveMinConfidence = minProgressionConfidence.isFinite
        ? minProgressionConfidence.clamp(0.50, 0.99)
        : ProgressionEngine.defaultMinProgressionConfidence;
    final byId = {for (final ex in catalog) ex.id: ex};
    final items = <ExerciseDayAdjustment>[];

    for (final slot in dayTemplate.exercises) {
      final exercise = byId[slot.exerciseId];
      if (exercise == null) continue;
      final baseWeightArg = exerciseBaseWeightsKg != null &&
              PlateLoaderEngine.isPlateLoaded(exercise)
          ? PlateLoaderEngine.effectiveBaseWeightKg(
              exercise,
              customBaseWeightsKg: exerciseBaseWeightsKg,
            )
          : null;
      final base = _planExerciseDayAdjustment(
        slot: slot,
        exercise: exercise,
        sessions: sessions,
        recentWindowDays: effectiveWindowDays,
        userBodyWeightKg: userBodyWeightKg,
        minProgressionConfidence: effectiveMinConfidence,
        trainingPhase: trainingPhase,
        baseWeightKg: baseWeightArg,
        now: clock,
      );
      if (activeInjuries.isEmpty) {
        items.add(base);
        continue;
      }
      final injuryAdj = InjuryLoadEngine.evaluateExerciseForInjuries(
        exercise,
        activeInjuries,
      );
      if (!injuryAdj.isAffected) {
        items.add(base);
        continue;
      }

      final adjustedSets = (base.currentSets + injuryAdj.setDelta).clamp(1, 20);
      final adjustedWeight =
          (!exercise.isBodyweight && base.currentWeightKg > 0)
              ? progressionEngine.snapWeightKg(
                  base.currentWeightKg * injuryAdj.loadMultiplier,
                  exercise,
                  baseWeightKg: baseWeightArg,
                )
              : base.currentWeightKg;
      final adjustedReps = exercise.isBodyweight
          ? (base.currentReps * injuryAdj.loadMultiplier).round().clamp(1, 50)
          : base.currentReps;

      items.add(
        ExerciseDayAdjustment(
          exerciseId: base.exerciseId,
          exerciseName: base.exerciseName,
          action: DayAdjustmentAction.keepConsistent,
          currentSets: adjustedSets,
          recommendedSets: adjustedSets,
          currentReps: adjustedReps,
          recommendedReps: adjustedReps,
          currentWeightKg: adjustedWeight,
          recommendedWeightKg: adjustedWeight,
          recentSessionsUsed: base.recentSessionsUsed,
          recentWindowDays: base.recentWindowDays,
          confidence: base.confidence,
          rationale: '${injuryAdj.headline} — ${injuryAdj.rationale}',
          injuryAdjustment: injuryAdj,
        ),
      );
    }

    return DayWorkoutAdjustmentPlan(
      dayId: dayTemplate.id,
      dayName: dayTemplate.name,
      recentWindowDays: effectiveWindowDays,
      evaluatedAt: clock,
      adjustments: items,
    );
  }

  double _bodyweightProposedConfidence({
    required int proposedReps,
    required int proposedSets,
    required int baseSets,
    required double avgActualReps,
    required double recRpe,
    required double recComp,
  }) {
    final rir = (10.0 - recRpe.clamp(6.0, 10.0)).clamp(0.0, 4.0);
    final estMaxReps = math.max(1.0, avgActualReps + rir);
    final volumePenalty = proposedSets > baseSets ? 0.04 : 0.0;
    final demandRatio = (proposedReps / estMaxReps) + volumePenalty;
    final fatigue = (1.0 - recComp).clamp(0.0, 1.0);
    final z = ((1.00 - demandRatio - fatigue * 0.16) * 23.0).clamp(-20.0, 20.0);
    final prob = 1.0 / (1.0 + math.exp(-z));
    if (!prob.isFinite) return 0.50;
    return double.parse(prob.clamp(0.05, 0.99).toStringAsFixed(2));
  }

  ExerciseDayAdjustment _planExerciseDayAdjustment({
    required TrainingDayExercise slot,
    required Exercise exercise,
    required List<WorkoutSession> sessions,
    required int recentWindowDays,
    required double? userBodyWeightKg,
    required double minProgressionConfidence,
    required TrainingPhaseType trainingPhase,
    double? baseWeightKg,
    required DateTime now,
  }) {
    final cutoff = now.subtract(Duration(days: recentWindowDays));
    final allPeaks = _extractDetailedSessionSummaries(exercise, sessions);
    final recentPeaks =
        allPeaks.where((p) => !p.timestamp.isBefore(cutoff)).toList();

    // Bias toward the latest 3 months (90 days); fall back to older history
    // only to establish a starting weight when the user has zero 90-day logs.
    final activePeaks = recentPeaks.isNotEmpty ? recentPeaks : allPeaks;

    if (activePeaks.isEmpty) {
      final baseline = progressionEngine.predict(
        exercise: exercise,
        sessions: sessions,
        desiredReps: slot.targetReps,
        userBodyWeightKg: userBodyWeightKg,
        baseWeightKg: baseWeightKg,
        now: now,
      );
      return ExerciseDayAdjustment(
        exerciseId: exercise.id,
        exerciseName: exercise.name,
        action: DayAdjustmentAction.keepConsistent,
        currentSets: slot.targetSets,
        recommendedSets: slot.targetSets,
        currentReps: slot.targetReps,
        recommendedReps: slot.targetReps,
        currentWeightKg: baseline.recommendedWeightKg,
        recommendedWeightKg: baseline.recommendedWeightKg,
        recentSessionsUsed: 0,
        recentWindowDays: recentWindowDays,
        confidence: baseline.completionProbability,
        rationale:
            'No history yet — starting with a consistent ${slot.targetSets}×${slot.targetReps} baseline.',
      );
    }

    final latest = activePeaks.last;
    final baseSets = slot.targetSets;
    final baseReps = slot.targetReps;
    bool hasAttemptForExercise(WorkoutSession s) {
      final log =
          s.exercises.firstWhereOrNull((e) => e.exerciseId == exercise.id);
      if (log == null) return false;
      return log.sets
          .where((st) => !st.isWarmup)
          .any((st) => st.completed || (st.actualReps ?? 0) > 0);
    }

    final recentSessionsOnly = (recentPeaks.isNotEmpty
            ? sessions
                .where((s) => !(s.completedAt ?? s.startedAt).isBefore(cutoff))
            : sessions)
        .where(hasAttemptForExercise)
        .toList();
    final isRepSchemeTransition = (latest.modalTargetReps != null &&
            (latest.modalTargetReps! - baseReps).abs() >= 2) ||
        (latest.modalReps != null && latest.modalReps! < baseReps);
    final shouldScaleBaseWeight = isRepSchemeTransition ||
        (latest.modalTargetReps != null &&
            latest.modalTargetReps! != baseReps);

    final mlBaseline = progressionEngine.predict(
      exercise: exercise,
      sessions: recentSessionsOnly,
      desiredReps: baseReps,
      userBodyWeightKg: userBodyWeightKg,
      baseWeightKg: baseWeightKg,
      now: now,
    );

    final realisticMax = progressionEngine.bodyweightRealisticMaxKg(
      exercise,
      userBodyWeightKg,
      baseWeightKg: baseWeightKg,
    );

    double baseWeight = 0.0;
    if (!exercise.isBodyweight) {
      if (latest.modalWeightKg.isFinite && latest.modalWeightKg > 0) {
        final latestReps = latest.modalReps ?? latest.modalTargetReps;
        if (shouldScaleBaseWeight &&
            latestReps != null &&
            latestReps > 0 &&
            latestReps != baseReps) {
          final ratio = progressionEngine.priorIntensityForReps(baseReps) /
              progressionEngine.priorIntensityForReps(latestReps);
          baseWeight = progressionEngine.snapWeightKg(
            latest.modalWeightKg * ratio,
            exercise,
            baseWeightKg: baseWeightKg,
          );
          if (realisticMax > 0 &&
              baseWeight > realisticMax &&
              latest.modalWeightKg <= realisticMax) {
            baseWeight = realisticMax;
          }
          // Never scale UP above proven modalWeightKg across rep schemes at <90% confidence.
          final provenModal = progressionEngine.snapWeightKg(
            latest.modalWeightKg,
            exercise,
            baseWeightKg: baseWeightKg,
          );
          while (provenModal > 0 && baseWeight > provenModal) {
            final scaledProb = progressionEngine.completionProbabilityFor(
              proposedWeightKg: baseWeight,
              desiredReps: baseReps,
              estimated1RmKg: mlBaseline.estimated1RmKg,
              slope: mlBaseline.personalizedSlope,
              fatigueScore: mlBaseline.fatigueScore,
            );
            if (scaledProb >= minProgressionConfidence) break;
            final nextLower = progressionEngine.stepDownWeightKg(
              baseWeight,
              exercise,
              baseWeightKg: baseWeightKg,
            );
            if (nextLower >= baseWeight || nextLower < provenModal) {
              baseWeight = provenModal;
              break;
            }
            baseWeight = nextLower;
          }
        } else {
          baseWeight = progressionEngine.snapWeightKg(
            latest.modalWeightKg,
            exercise,
            baseWeightKg: baseWeightKg,
          );
        }
      } else {
        baseWeight = mlBaseline.recommendedWeightKg;
      }
    }

    final baselineConfidence = exercise.isBodyweight
        ? mlBaseline.completionProbability
        : progressionEngine.completionProbabilityFor(
            proposedWeightKg: baseWeight,
            desiredReps: baseReps,
            estimated1RmKg: mlBaseline.estimated1RmKg,
            slope: mlBaseline.personalizedSlope,
            fatigueScore: mlBaseline.fatigueScore,
          );

    // Need at least 2 sessions in the latest 3 months before recommending a
    // progression change (never churn on a single noisy session).
    if (recentPeaks.length < 2) {
      return ExerciseDayAdjustment(
        exerciseId: exercise.id,
        exerciseName: exercise.name,
        action: DayAdjustmentAction.keepConsistent,
        currentSets: baseSets,
        recommendedSets: baseSets,
        currentReps: baseReps,
        recommendedReps: baseReps,
        currentWeightKg: baseWeight,
        recommendedWeightKg: baseWeight,
        recentSessionsUsed: recentPeaks.length,
        recentWindowDays: recentWindowDays,
        confidence: baselineConfidence,
        rationale:
            'Building $recentWindowDays-day baseline (${recentPeaks.length}/2 recent sessions) — keeping sets, reps & weight identical for measurable progress.',
      );
    }

    // Recency-weighted 90-day metrics (21-day half-life inside the window).
    var wSum = 0.0;
    var weightedComp = 0.0;
    var weightedHit = 0.0;
    var rpeWSum = 0.0;
    var weightedRpe = 0.0;
    for (final s in recentPeaks) {
      final daysAgo = math.max(0.0, now.difference(s.timestamp).inHours / 24.0);
      final w = math.exp(-daysAgo * math.ln2 / 21.0);
      if (!w.isFinite || w <= 0) continue;
      wSum += w;
      weightedComp += w * s.completionRate;
      weightedHit += w * s.hitTargetRepsRate;
      if (s.avgRpe != null && s.avgRpe!.isFinite) {
        rpeWSum += w;
        weightedRpe += w * s.avgRpe!;
      }
    }
    final recComp = wSum > 0 ? weightedComp / wSum : latest.completionRate;
    final recHit = wSum > 0 ? weightedHit / wSum : latest.hitTargetRepsRate;
    final recRpe = rpeWSum > 0 ? weightedRpe / rpeWSum : (latest.avgRpe ?? 8.0);

    final prev = recentPeaks[recentPeaks.length - 2];
    final twoCleanInARow = latest.completionRate >= 0.95 &&
        latest.hitTargetRepsRate >= 0.95 &&
        prev.completionRate >= 0.95 &&
        prev.hitTargetRepsRate >= 0.95;
    final clearHeadroomLatest = latest.completionRate >= 0.95 &&
        latest.hitTargetRepsRate >= 1.0 &&
        recComp >= 0.85 &&
        ((latest.avgRpe != null && latest.avgRpe! <= 7.5) ||
            latest.avgActualReps >= baseReps + 2);

    // 1. Genuine fatigue / missed-rep overload across recent sessions.
    final consecutiveShortfall =
        latest.completionRate < 0.75 && prev.completionRate < 0.80;
    final severeFatigue = recComp < 0.72 || (recRpe >= 9.6 && recHit < 0.75);
    final cutElevatedFatigue =
        trainingPhase == TrainingPhaseType.cut && mlBaseline.fatigueScore >= 0.55;
    if (consecutiveShortfall || severeFatigue || cutElevatedFatigue) {
      if (exercise.isBodyweight) {
        final trimmedReps = math.max(1, baseReps - 1);
        if (trimmedReps < baseReps) {
          return ExerciseDayAdjustment(
            exerciseId: exercise.id,
            exerciseName: exercise.name,
            action: DayAdjustmentAction.fatigueDeload,
            currentSets: baseSets,
            recommendedSets: baseSets,
            currentReps: baseReps,
            recommendedReps: trimmedReps,
            currentWeightKg: 0.0,
            recommendedWeightKg: 0.0,
            recentSessionsUsed: recentPeaks.length,
            recentWindowDays: recentWindowDays,
            confidence: _bodyweightProposedConfidence(
              proposedReps: trimmedReps,
              proposedSets: baseSets,
              baseSets: baseSets,
              avgActualReps: latest.avgActualReps,
              recRpe: recRpe,
              recComp: recComp,
            ),
            rationale:
                'Recent $recentWindowDays-day completion dropped to ${(recComp * 100).round()}% — trimming to $trimmedReps reps to restore clean execution.',
          );
        }
        if (baseSets > 1) {
          return ExerciseDayAdjustment(
            exerciseId: exercise.id,
            exerciseName: exercise.name,
            action: DayAdjustmentAction.fatigueDeload,
            currentSets: baseSets,
            recommendedSets: baseSets - 1,
            currentReps: baseReps,
            recommendedReps: baseReps,
            currentWeightKg: 0.0,
            recommendedWeightKg: 0.0,
            recentSessionsUsed: recentPeaks.length,
            recentWindowDays: recentWindowDays,
            confidence: _bodyweightProposedConfidence(
              proposedReps: baseReps,
              proposedSets: baseSets - 1,
              baseSets: baseSets,
              avgActualReps: latest.avgActualReps,
              recRpe: recRpe,
              recComp: recComp,
            ),
            rationale:
                'Recent $recentWindowDays-day completion dropped to ${(recComp * 100).round()}% — trimming 1 working set to restore clean execution.',
          );
        }
      } else {
        // Cut-phase muscle-retention rule (Murphy & Koehler 2022): preserve
        // working bar weight as the mechanical-tension anchor and trim 1
        // working set BEFORE dropping weight when baseSets > 1.
        if (trainingPhase == TrainingPhaseType.cut && baseSets > 1) {
          return ExerciseDayAdjustment(
            exerciseId: exercise.id,
            exerciseName: exercise.name,
            action: DayAdjustmentAction.fatigueDeload,
            currentSets: baseSets,
            recommendedSets: baseSets - 1,
            currentReps: baseReps,
            recommendedReps: baseReps,
            currentWeightKg: baseWeight,
            recommendedWeightKg: baseWeight,
            recentSessionsUsed: recentPeaks.length,
            recentWindowDays: recentWindowDays,
            confidence: baselineConfidence,
            rationale:
                'Cut-phase fatigue (${(mlBaseline.fatigueScore * 100).round()}% fatigue / ${(recComp * 100).round()}% completion) — trimming 1 working set while keeping ${baseWeight.toStringAsFixed(1)} kg on the bar to preserve muscle (Murphy & Koehler 2022).',
          );
        }

        final deloadWeight = progressionEngine.snapWeightKg(
          baseWeight * 0.925,
          exercise,
          baseWeightKg: baseWeightKg,
        );
        if (deloadWeight.isFinite && deloadWeight < baseWeight) {
          final deloadConf = progressionEngine.completionProbabilityFor(
            proposedWeightKg: deloadWeight,
            desiredReps: baseReps,
            estimated1RmKg: mlBaseline.estimated1RmKg,
            slope: mlBaseline.personalizedSlope,
            fatigueScore: mlBaseline.fatigueScore,
          );
          return ExerciseDayAdjustment(
            exerciseId: exercise.id,
            exerciseName: exercise.name,
            action: DayAdjustmentAction.fatigueDeload,
            currentSets: baseSets,
            recommendedSets: baseSets,
            currentReps: baseReps,
            recommendedReps: baseReps,
            currentWeightKg: baseWeight,
            recommendedWeightKg: deloadWeight,
            recentSessionsUsed: recentPeaks.length,
            recentWindowDays: recentWindowDays,
            confidence: deloadConf,
            rationale:
                'Fatigue / missed reps detected across recent $recentWindowDays-day sessions (${(recComp * 100).round()}% completion) — trimming load to rebuild momentum.',
          );
        }
      }
    }

    // Helper to return a confidence-gated keepConsistent hold when a proposed
    // progression fails the strict >=90% confidence threshold.
    ExerciseDayAdjustment holdForConfidence(double proposedConfidence) {
      return ExerciseDayAdjustment(
        exerciseId: exercise.id,
        exerciseName: exercise.name,
        action: DayAdjustmentAction.keepConsistent,
        currentSets: baseSets,
        recommendedSets: baseSets,
        currentReps: baseReps,
        recommendedReps: baseReps,
        currentWeightKg: baseWeight,
        recommendedWeightKg: baseWeight,
        recentSessionsUsed: recentPeaks.length,
        recentWindowDays: recentWindowDays,
        confidence: proposedConfidence,
        rationale:
            'Holding steady at $baseSets×$baseReps (${baseWeight.toStringAsFixed(1)} kg) — progression confidence is ${(proposedConfidence * 100).round()}% (requires ≥${(minProgressionConfidence * 100).round()}% for injury-free progression).',
      );
    }

    // 2. Clear readiness to progress (single-variable progression: weight OR reps OR set).
    // Hold consistent when transitioning rep schemes (e.g. 5x5 -> 4x10 or FitNotes
    // sets logged below targetReps) so we establish clean execution at the new rep target first.
    final readyToProgress = !isRepSchemeTransition &&
        ((twoCleanInARow && recRpe <= 8.5) || clearHeadroomLatest);
    if (readyToProgress) {
      if (exercise.isBodyweight) {
        final nextReps = (baseReps + 1).clamp(1, 50);
        if (nextReps > baseReps) {
          final proposedConf = _bodyweightProposedConfidence(
            proposedReps: nextReps,
            proposedSets: baseSets,
            baseSets: baseSets,
            avgActualReps: latest.avgActualReps,
            recRpe: recRpe,
            recComp: recComp,
          );
          if (proposedConf < minProgressionConfidence) {
            return holdForConfidence(proposedConf);
          }
          return ExerciseDayAdjustment(
            exerciseId: exercise.id,
            exerciseName: exercise.name,
            action: DayAdjustmentAction.readyToProgress,
            currentSets: baseSets,
            recommendedSets: baseSets,
            currentReps: baseReps,
            recommendedReps: nextReps,
            currentWeightKg: 0.0,
            recommendedWeightKg: 0.0,
            recentSessionsUsed: recentPeaks.length,
            recentWindowDays: recentWindowDays,
            confidence: proposedConf,
            rationale:
                'Mastered $baseSets×$baseReps across recent $recentWindowDays-day sessions (${(proposedConf * 100).round()}% confidence) — ready to progress to $nextReps reps.',
          );
        }
        if (baseSets < 5) {
          final proposedConf = _bodyweightProposedConfidence(
            proposedReps: baseReps,
            proposedSets: baseSets + 1,
            baseSets: baseSets,
            avgActualReps: latest.avgActualReps,
            recRpe: recRpe,
            recComp: recComp,
          );
          if (proposedConf < minProgressionConfidence) {
            return holdForConfidence(proposedConf);
          }
          return ExerciseDayAdjustment(
            exerciseId: exercise.id,
            exerciseName: exercise.name,
            action: DayAdjustmentAction.readyToProgress,
            currentSets: baseSets,
            recommendedSets: baseSets + 1,
            currentReps: baseReps,
            recommendedReps: baseReps,
            currentWeightKg: 0.0,
            recommendedWeightKg: 0.0,
            recentSessionsUsed: recentPeaks.length,
            recentWindowDays: recentWindowDays,
            confidence: proposedConf,
            rationale:
                'Mastered $baseSets×$baseReps across recent $recentWindowDays-day sessions (${(proposedConf * 100).round()}% confidence) — ready to add +1 working set.',
          );
        }
      } else {
        final inc = (baseWeightKg != null &&
                PlateLoaderEngine.isPlateLoaded(exercise))
            ? PlateLoaderEngine.profileFor(exercise).plateStepKg
            : weightIncrementKgFor(
                exercise,
                referenceWeightKg: baseWeight,
              );
        final relJump = baseWeight > 0 ? inc / baseWeight : 0.0;
        final isCompoundLoad = !isSingleJointIsolation(exercise) &&
            (exercise.equipment == EquipmentType.barbell ||
                kMultiJointLowerBodyCompoundIds.contains(exercise.id));
        final smallStepExceeds5Pct = isCompoundLoad && relJump > 0.05;
        final doubleProgRepCap = smallStepExceeds5Pct
            ? (exercise.defaultRepRangeMax + 2).clamp(1, 50)
            : exercise.defaultRepRangeMax;
        // If a single plate/dumbbell jump is > 8% (or > 5% on a light compound)
        // and we have room inside the hypertrophy rep range, progress +1 rep
        // first (double progression).
        if ((relJump > 0.08 || smallStepExceeds5Pct) &&
            baseReps < doubleProgRepCap) {
          final nextReps = (baseReps + 1).clamp(1, 50);
          if (nextReps > baseReps) {
            final proposedConf = progressionEngine.completionProbabilityFor(
              proposedWeightKg: baseWeight,
              desiredReps: nextReps,
              estimated1RmKg: mlBaseline.estimated1RmKg,
              slope: mlBaseline.personalizedSlope,
              fatigueScore: mlBaseline.fatigueScore,
            );
            if (proposedConf < minProgressionConfidence) {
              return holdForConfidence(proposedConf);
            }
            return ExerciseDayAdjustment(
              exerciseId: exercise.id,
              exerciseName: exercise.name,
              action: DayAdjustmentAction.readyToProgress,
              currentSets: baseSets,
              recommendedSets: baseSets,
              currentReps: baseReps,
              recommendedReps: nextReps,
              currentWeightKg: baseWeight,
              recommendedWeightKg: baseWeight,
              recentSessionsUsed: recentPeaks.length,
              recentWindowDays: recentWindowDays,
              confidence: proposedConf,
              rationale:
                  'Clean mastery at ${baseWeight.toStringAsFixed(1)} kg (RPE ${recRpe.toStringAsFixed(1)}, ${(proposedConf * 100).round()}% confidence) — adding +1 rep before jumping +${inc.toStringAsFixed(1)} kg.',
            );
          }
        }

        // If user has crushed 4+ recent sessions at very low RPE (<= 7.2) with
        // <= 3 sets and already bumped weight recently, offer +1 working set.
        if (recentPeaks.length >= 4 &&
            baseSets < 4 &&
            recRpe <= 7.2 &&
            latest.modalWeightKg > prev.modalWeightKg) {
          final proposedConf = progressionEngine.completionProbabilityFor(
            proposedWeightKg: baseWeight,
            desiredReps: baseReps,
            estimated1RmKg: mlBaseline.estimated1RmKg,
            slope: mlBaseline.personalizedSlope,
            fatigueScore: (mlBaseline.fatigueScore + 0.08).clamp(0.0, 1.0),
          );
          if (proposedConf < minProgressionConfidence) {
            return holdForConfidence(proposedConf);
          }
          return ExerciseDayAdjustment(
            exerciseId: exercise.id,
            exerciseName: exercise.name,
            action: DayAdjustmentAction.readyToProgress,
            currentSets: baseSets,
            recommendedSets: baseSets + 1,
            currentReps: baseReps,
            recommendedReps: baseReps,
            currentWeightKg: baseWeight,
            recommendedWeightKg: baseWeight,
            recentSessionsUsed: recentPeaks.length,
            recentWindowDays: recentWindowDays,
            confidence: proposedConf,
            rationale:
                'Strong recovery & low RPE (${recRpe.toStringAsFixed(1)}, ${(proposedConf * 100).round()}% confidence) across ${recentPeaks.length} recent sessions — ready for +1 working set.',
          );
        }

        // Primary progression: clean single equipment increment at same sets × reps.
        final nextWeight = progressionEngine.stepUpWeightKg(
          baseWeight,
          exercise,
          baseWeightKg: baseWeightKg,
        );
        if (nextWeight.isFinite && nextWeight > baseWeight) {
          // Guardrail 2: Max 5% single-step cap on multi-joint barbell/lower-body
          // compounds. When the smallest available plate jump exceeds 5% AND the
          // lifter has already built rep headroom (>= defaultRepRangeMax + 2),
          // step up +1 increment and reset target reps to defaultRepRangeMin at
          // >= 90% confidence (double progression).
          if (isCompoundLoad &&
              baseWeight > 0 &&
              (nextWeight - baseWeight) / baseWeight > 0.05) {
            if (baseReps >= doubleProgRepCap) {
              final resetReps = exercise.defaultRepRangeMin.clamp(1, 50);
              final resetConf = progressionEngine.completionProbabilityFor(
                proposedWeightKg: nextWeight,
                desiredReps: resetReps,
                estimated1RmKg: mlBaseline.estimated1RmKg,
                slope: mlBaseline.personalizedSlope,
                fatigueScore: mlBaseline.fatigueScore,
              );
              if (resetConf < minProgressionConfidence) {
                return holdForConfidence(resetConf);
              }
              return ExerciseDayAdjustment(
                exerciseId: exercise.id,
                exerciseName: exercise.name,
                action: DayAdjustmentAction.readyToProgress,
                currentSets: baseSets,
                recommendedSets: baseSets,
                currentReps: baseReps,
                recommendedReps: resetReps,
                currentWeightKg: baseWeight,
                recommendedWeightKg: nextWeight,
                recentSessionsUsed: recentPeaks.length,
                recentWindowDays: recentWindowDays,
                confidence: resetConf,
                rationale:
                    'Built rep headroom ($baseReps reps at ${baseWeight.toStringAsFixed(1)} kg, ${(resetConf * 100).round()}% confidence) — stepping up to ${nextWeight.toStringAsFixed(1)} kg × $resetReps.',
              );
            }
            final holdConf = progressionEngine.completionProbabilityFor(
              proposedWeightKg: nextWeight,
              desiredReps: baseReps,
              estimated1RmKg: mlBaseline.estimated1RmKg,
              slope: mlBaseline.personalizedSlope,
              fatigueScore: mlBaseline.fatigueScore,
            );
            return ExerciseDayAdjustment(
              exerciseId: exercise.id,
              exerciseName: exercise.name,
              action: DayAdjustmentAction.keepConsistent,
              currentSets: baseSets,
              recommendedSets: baseSets,
              currentReps: baseReps,
              recommendedReps: baseReps,
              currentWeightKg: baseWeight,
              recommendedWeightKg: baseWeight,
              recentSessionsUsed: recentPeaks.length,
              recentWindowDays: recentWindowDays,
              confidence: holdConf,
              rationale:
                  'Holding steady at ${baseWeight.toStringAsFixed(1)} kg — next plate jump exceeds the 5% safe compound progression limit; build rep headroom first.',
            );
          }

          final proposedConf = progressionEngine.completionProbabilityFor(
            proposedWeightKg: nextWeight,
            desiredReps: baseReps,
            estimated1RmKg: mlBaseline.estimated1RmKg,
            slope: mlBaseline.personalizedSlope,
            fatigueScore: mlBaseline.fatigueScore,
          );

          // Guardrail 1: Strict 90% confidence gate.
          if (proposedConf < minProgressionConfidence) {
            return holdForConfidence(proposedConf);
          }

          // Guardrail 3: Bodyweight realism ceiling (no exceeding natural
          // bodyweight multiple without proven historical mastery).
          if (realisticMax > 0 &&
              nextWeight > realisticMax &&
              baseWeight <= realisticMax) {
            return ExerciseDayAdjustment(
              exerciseId: exercise.id,
              exerciseName: exercise.name,
              action: DayAdjustmentAction.keepConsistent,
              currentSets: baseSets,
              recommendedSets: baseSets,
              currentReps: baseReps,
              recommendedReps: baseReps,
              currentWeightKg: baseWeight,
              recommendedWeightKg: baseWeight,
              recentSessionsUsed: recentPeaks.length,
              recentWindowDays: recentWindowDays,
              confidence: proposedConf,
              rationale:
                  'Holding steady at ${baseWeight.toStringAsFixed(1)} kg — respects bodyweight-realistic ceiling (${realisticMax.toStringAsFixed(1)} kg) to prevent ego-lifting injury.',
            );
          }

          return ExerciseDayAdjustment(
            exerciseId: exercise.id,
            exerciseName: exercise.name,
            action: DayAdjustmentAction.readyToProgress,
            currentSets: baseSets,
            recommendedSets: baseSets,
            currentReps: baseReps,
            recommendedReps: baseReps,
            currentWeightKg: baseWeight,
            recommendedWeightKg: nextWeight,
            recentSessionsUsed: recentPeaks.length,
            recentWindowDays: recentWindowDays,
            confidence: proposedConf,
            rationale:
                'Ready to progress (${(proposedConf * 100).round()}% confidence ≥ ${(minProgressionConfidence * 100).round()}%): clean ${(recHit * 100).round()}% target-rep mastery at RPE ${recRpe.toStringAsFixed(1)} over the last $recentWindowDays days (+${(nextWeight - baseWeight).toStringAsFixed(1)} kg).',
          );
        }
      }
    }

    // 3. Default: Prioritize consistency — keep sets, reps & weight identical.
    return ExerciseDayAdjustment(
      exerciseId: exercise.id,
      exerciseName: exercise.name,
      action: DayAdjustmentAction.keepConsistent,
      currentSets: baseSets,
      recommendedSets: baseSets,
      currentReps: baseReps,
      recommendedReps: baseReps,
      currentWeightKg: baseWeight,
      recommendedWeightKg: baseWeight,
      recentSessionsUsed: recentPeaks.length,
      recentWindowDays: recentWindowDays,
      confidence: baselineConfidence,
      rationale:
          'Keep consistent at $baseSets×$baseReps (${baseWeight.toStringAsFixed(1)} kg, RPE ${recRpe.toStringAsFixed(1)}) — consolidate clean reps before adding load.',
    );
  }

  List<_DetailedSessionSummary> _extractDetailedSessionSummaries(
    Exercise exercise,
    List<WorkoutSession> sessions,
  ) {
    final sorted = [...sessions]
      ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
    final out = <_DetailedSessionSummary>[];

    for (final session in sorted) {
      final log = session.exercises
          .firstWhereOrNull((e) => e.exerciseId == exercise.id);
      if (log == null) continue;
      final workingSets = log.sets.where((s) => !s.isWarmup).toList();
      if (workingSets.isEmpty) continue;

      // Skip untouched exercises in early-finished workouts so pre-filled
      // uncompleted sets never register as 0% completion / bogus fatigueDeload.
      final hasAnyAttempt = workingSets
          .any((s) => s.completed || (s.actualReps ?? 0) > 0);
      if (!hasAnyAttempt) continue;

      var completed = 0;
      var hitTarget = 0;
      var repsSum = 0;
      final rpes = <double>[];
      final repCounts = <int, int>{};
      final targetRepCounts = <int, int>{};
      final completedEntries = <({int reps, double weightKg})>[];

      for (final s in workingSets) {
        if (s.completed) completed++;
        final target = math.max(1, s.targetReps);
        final actual =
            (s.actualReps ?? (s.completed ? target : 0)).clamp(0, 100);
        repsSum += actual;
        if (s.completed && actual >= target) hitTarget++;
        if (s.completed && actual > 0) {
          repCounts[actual] = (repCounts[actual] ?? 0) + 1;
          targetRepCounts[target] = (targetRepCounts[target] ?? 0) + 1;
          completedEntries.add((
            reps: actual,
            weightKg: s.weightKg.isFinite && s.weightKg > 0 ? s.weightKg : 0.0,
          ));
        }
        if (s.rpe != null && s.rpe!.isFinite) {
          rpes.add(s.rpe!.clamp(1.0, 10.0));
        }
      }

      // Filter out lighter ramp-up / drop sets (< 75% of the session's top
      // multi-rep working weight) so FitNotes ramp pyramids (e.g. 97×8, 147×5,
      // 197×3, 237×12, 247×9) never anchor modalWeightKg to a warm-up set.
      final weightedEntries =
          completedEntries.where((e) => e.weightKg > 0).toList(growable: false);
      final multiRepWeighted =
          weightedEntries.where((e) => e.reps >= 3).toList(growable: false);
      var maxMultiRepWeight = 0.0;
      for (final e
          in (multiRepWeighted.isNotEmpty ? multiRepWeighted : weightedEntries)) {
        if (e.weightKg > maxMultiRepWeight) maxMultiRepWeight = e.weightKg;
      }
      final topZoneEntries = maxMultiRepWeight > 0
          ? completedEntries
              .where((e) => e.weightKg >= maxMultiRepWeight * 0.75)
              .toList(growable: false)
          : completedEntries;

      final topZoneRepCounts = <int, int>{};
      final topZoneWeightByRep = <int, double>{};
      for (final e in topZoneEntries) {
        topZoneRepCounts[e.reps] = (topZoneRepCounts[e.reps] ?? 0) + 1;
        final prevW = topZoneWeightByRep[e.reps] ?? 0.0;
        if (e.weightKg > prevW) topZoneWeightByRep[e.reps] = e.weightKg;
      }

      // Determine modal completed reps over top-zone working sets (breaking
      // frequency ties toward the heavier working weight, then higher reps).
      final activeRepCounts =
          topZoneRepCounts.isNotEmpty ? topZoneRepCounts : repCounts;
      int? modalReps;
      var modalCount = -1;
      for (final entry in activeRepCounts.entries) {
        final curW = topZoneWeightByRep[entry.key] ?? 0.0;
        final bestW =
            modalReps != null ? (topZoneWeightByRep[modalReps] ?? 0.0) : -1.0;
        if (entry.value > modalCount ||
            (entry.value == modalCount &&
                (curW > bestW ||
                    (curW == bestW &&
                        (modalReps == null || entry.key > modalReps))))) {
          modalCount = entry.value;
          modalReps = entry.key;
        }
      }

      int? modalTargetReps;
      var modalTargetCount = -1;
      for (final entry in targetRepCounts.entries) {
        if (entry.value > modalTargetCount ||
            (entry.value == modalTargetCount &&
                (modalTargetReps == null || entry.key > modalTargetReps))) {
          modalTargetCount = entry.value;
          modalTargetReps = entry.key;
        }
      }

      var modalWeight = 0.0;
      final weightSource =
          topZoneEntries.isNotEmpty ? topZoneEntries : completedEntries;
      if (modalReps != null) {
        for (final e in weightSource) {
          if (e.reps == modalReps && e.weightKg > modalWeight) {
            modalWeight = e.weightKg;
          }
        }
      }
      if (modalWeight <= 0) {
        for (final e in weightSource) {
          if (e.weightKg > modalWeight) modalWeight = e.weightKg;
        }
      }

      out.add(
        _DetailedSessionSummary(
          timestamp: session.completedAt ?? session.startedAt,
          modalWeightKg: modalWeight,
          modalReps: modalReps,
          modalTargetReps: modalTargetReps,
          avgActualReps: repsSum / workingSets.length,
          completionRate: completed / workingSets.length,
          hitTargetRepsRate: hitTarget / workingSets.length,
          avgRpe: rpes.isEmpty
              ? null
              : rpes.reduce((a, b) => a + b) / rpes.length,
        ),
      );
    }
    out.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return out;
  }
}

class _DetailedSessionSummary {
  const _DetailedSessionSummary({
    required this.timestamp,
    required this.modalWeightKg,
    required this.modalReps,
    required this.modalTargetReps,
    required this.avgActualReps,
    required this.completionRate,
    required this.hitTargetRepsRate,
    this.avgRpe,
  });

  final DateTime timestamp;
  final double modalWeightKg;
  final int? modalReps;
  final int? modalTargetReps;
  final double avgActualReps;
  final double completionRate;
  final double hitTargetRepsRate;
  final double? avgRpe;
}

/// Consistency-first day-start adjustment action for a single exercise.
enum DayAdjustmentAction {
  keepConsistent,
  readyToProgress,
  fatigueDeload;

  String get label => switch (this) {
        DayAdjustmentAction.keepConsistent => 'Keep Consistent',
        DayAdjustmentAction.readyToProgress => 'Ready to Progress',
        DayAdjustmentAction.fatigueDeload => 'Recovery Trim',
      };
}

/// Recommended set/rep/weight plan for one exercise when starting a workout day.
class ExerciseDayAdjustment {
  const ExerciseDayAdjustment({
    required this.exerciseId,
    required this.exerciseName,
    required this.action,
    required this.currentSets,
    required this.recommendedSets,
    required this.currentReps,
    required this.recommendedReps,
    required this.currentWeightKg,
    required this.recommendedWeightKg,
    required this.recentSessionsUsed,
    required this.recentWindowDays,
    required this.rationale,
    this.confidence,
    this.injuryAdjustment,
  });

  final String exerciseId;
  final String exerciseName;
  final DayAdjustmentAction action;
  final int currentSets;
  final int recommendedSets;
  final int currentReps;
  final int recommendedReps;
  final double currentWeightKg;
  final double recommendedWeightKg;
  final int recentSessionsUsed;
  final int recentWindowDays;
  final String rationale;
  final double? confidence;
  final InjuryAdjustment? injuryAdjustment;

  bool get hasChange =>
      action != DayAdjustmentAction.keepConsistent &&
      (currentSets != recommendedSets ||
          currentReps != recommendedReps ||
          (currentWeightKg - recommendedWeightKg).abs() >= 0.01);

  Map<String, dynamic> toJson() => {
        'exerciseId': exerciseId,
        'exerciseName': exerciseName,
        'action': action.name,
        'currentSets': currentSets,
        'recommendedSets': recommendedSets,
        'currentReps': currentReps,
        'recommendedReps': recommendedReps,
        'currentWeightKg': _safeFixed(currentWeightKg, 2),
        'recommendedWeightKg': _safeFixed(recommendedWeightKg, 2),
        'recentSessionsUsed': recentSessionsUsed,
        'recentWindowDays': recentWindowDays,
        'confidence': confidence != null ? _safeFixed(confidence!, 2) : null,
        'hasChange': hasChange,
        'rationale': rationale,
        if (injuryAdjustment != null && injuryAdjustment!.isAffected)
          'injuryAdjustment': injuryAdjustment!.toJson(),
      };
}

/// Full ML readiness & adjustment plan for a workout day at Start Workout time.
class DayWorkoutAdjustmentPlan {
  const DayWorkoutAdjustmentPlan({
    required this.dayId,
    required this.dayName,
    required this.recentWindowDays,
    required this.evaluatedAt,
    required this.adjustments,
  });

  final String dayId;
  final String dayName;
  final int recentWindowDays;
  final DateTime evaluatedAt;
  final List<ExerciseDayAdjustment> adjustments;

  List<ExerciseDayAdjustment> get recommendedChanges =>
      adjustments.where((a) => a.hasChange).toList(growable: false);

  int get consistentCount => adjustments.length - recommendedChanges.length;

  bool get hasRecommendedChanges => recommendedChanges.isNotEmpty;

  String get headline => hasRecommendedChanges
      ? '${recommendedChanges.length} Lift${recommendedChanges.length == 1 ? '' : 's'} Ready to Adjust'
      : 'All ${adjustments.length} Lifts Kept Consistent';

  String get summary => hasRecommendedChanges
      ? 'Based on your latest $recentWindowDays days: ${recommendedChanges.length} ready for progression/recovery, $consistentCount kept identical for measurable progress.'
      : 'Based on your latest $recentWindowDays days: holding sets, reps, and weights steady so progress stays measurable.';

  Map<String, dynamic> toJson() => {
        'dayId': dayId,
        'dayName': dayName,
        'recentWindowDays': recentWindowDays,
        'evaluatedAt': evaluatedAt.toIso8601String(),
        'headline': headline,
        'summary': summary,
        'consistentCount': consistentCount,
        'recommendedChangeCount': recommendedChanges.length,
        'recommendedChanges': recommendedChanges.map((a) => a.toJson()).toList(),
        'adjustments': adjustments.map((a) => a.toJson()).toList(),
      };
}

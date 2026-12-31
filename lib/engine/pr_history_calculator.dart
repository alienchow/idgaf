import 'package:flutter/foundation.dart';

import '../models/models.dart';

/// Type of personal record milestone achieved in a workout session.
enum PersonalRecordType {
  e1rmAndWeight('e1RM & Weight PR'),
  e1rm('e1RM PR'),
  weight('Weight PR'),
  reps('Rep PR');

  const PersonalRecordType(this.label);
  final String label;
}

/// A verified, chronological personal record milestone for a single session.
@immutable
class PersonalRecordEntry {
  const PersonalRecordEntry({
    required this.sessionId,
    required this.date,
    required this.weightKg,
    required this.reps,
    required this.estimated1RmKg,
    required this.type,
  });

  final String sessionId;
  final DateTime date;
  final double weightKg;
  final int reps;
  final double estimated1RmKg;
  final PersonalRecordType type;
}

/// Time-range filter options for the Lift Progression chart.
enum LiftTimeRange {
  oneMonth('1M', 30, 'lift-range-1m'),
  threeMonths('3M', 90, 'lift-range-3m'),
  sixMonths('6M', 180, 'lift-range-6m'),
  oneYear('1Y', 365, 'lift-range-1y'),
  all('All', null, 'lift-range-all');

  const LiftTimeRange(this.label, this.days, this.keyName);

  final String label;
  final int? days;
  final String keyName;
}

const double _kPrEpsilon = 1e-6;

const List<String> _kShortMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Computes Epley estimated 1RM for [weightKg] and [reps].
/// Returns `weightKg` when `reps == 1`, and `0.0` for non-positive or overflowing inputs.
double computeEpley1Rm(double weightKg, int reps) {
  if (!weightKg.isFinite || weightKg <= 0 || reps <= 0) return 0.0;
  if (reps == 1) return weightKg;
  final result = weightKg * (1.0 + reps / 30.0);
  return result.isFinite ? result : 0.0;
}

/// Computes ONLY true, strictly chronological personal records for [exercise]
/// across [sessions], returned newest-first.
///
/// Rules:
/// - Only completed working sets (`set.completed && !set.isWarmup`) with
///   positive reps are considered.
/// - Sessions are evaluated strictly chronologically (oldest -> newest).
/// - A weighted set is a PR iff it strictly beats the running all-time
///   `bestE1rm` (by `> 1e-6`) OR strictly beats `bestWeightKg` (by `> 1e-6`).
/// - A bodyweight set (`exercise.isBodyweight && weightKg <= 1e-6`) is a PR
///   iff it strictly beats the running all-time `bestReps`.
/// - Non-PR sessions/sets (equal or lower weight AND equal or lower e1RM, or
///   deloads) are NEVER emitted.
/// - Within a single session, at most one PR record is emitted (the strongest
///   PR milestone achieved in that session).
List<PersonalRecordEntry> computeTruePersonalRecords(
  List<WorkoutSession> sessions,
  Exercise exercise,
) {
  final chronological = List<WorkoutSession>.from(sessions)
    ..sort((a, b) {
      final cmp = a.startedAt.compareTo(b.startedAt);
      if (cmp != 0) return cmp;
      return a.id.compareTo(b.id);
    });

  double bestE1rm = 0.0;
  double bestWeightKg = 0.0;
  int bestReps = 0;

  final records = <PersonalRecordEntry>[];

  for (final session in chronological) {
    final matchingSets = <SetEntry>[];
    for (final log in session.exercises) {
      if (log.exerciseId != exercise.id) continue;
      for (final set in log.sets) {
        if (!set.completed || set.isWarmup) continue;
        final reps = set.actualReps ?? set.targetReps;
        if (reps <= 0) continue;
        if (!set.weightKg.isFinite || set.weightKg < 0) continue;
        matchingSets.add(set);
      }
    }
    if (matchingSets.isEmpty) continue;

    matchingSets.sort((a, b) => a.setNumber.compareTo(b.setNumber));

    final double preSessionBestE1rm = bestE1rm;
    final double preSessionBestWeight = bestWeightKg;
    final int preSessionBestReps = bestReps;

    PersonalRecordEntry? sessionBestPr;
    int sessionBestRank = -1;

    for (final set in matchingSets) {
      final reps = set.actualReps ?? set.targetReps;
      final weight = set.weightKg;
      final bool isBodyweightExercise =
          exercise.isBodyweight || exercise.equipment == EquipmentType.bodyweight;
      final bool isPureBodyweightSet =
          isBodyweightExercise && weight <= _kPrEpsilon;

      if (isPureBodyweightSet) {
        if (reps > bestReps) {
          bestReps = reps;
        }
        if (reps > preSessionBestReps) {
          final candidate = PersonalRecordEntry(
            sessionId: session.id,
            date: session.startedAt,
            weightKg: 0.0,
            reps: reps,
            estimated1RmKg: 0.0,
            type: PersonalRecordType.reps,
          );
          if (sessionBestPr == null ||
              (sessionBestPr.type == PersonalRecordType.reps &&
                  reps > sessionBestPr.reps)) {
            sessionBestPr = candidate;
            sessionBestRank = 0;
          }
        }
        continue;
      }

      if (weight <= _kPrEpsilon) continue;

      final e1rm = computeEpley1Rm(weight, reps);
      if (e1rm > bestE1rm + _kPrEpsilon) {
        bestE1rm = e1rm;
      }
      if (weight > bestWeightKg + _kPrEpsilon) {
        bestWeightKg = weight;
      }

      final beatE1rm = e1rm > preSessionBestE1rm + _kPrEpsilon;
      final beatWeight = weight > preSessionBestWeight + _kPrEpsilon;
      if (!beatE1rm && !beatWeight) continue;

      final PersonalRecordType prType;
      final int rank;
      if (beatE1rm && beatWeight) {
        prType = PersonalRecordType.e1rmAndWeight;
        rank = 3;
      } else if (beatE1rm) {
        prType = PersonalRecordType.e1rm;
        rank = 2;
      } else {
        prType = PersonalRecordType.weight;
        rank = 1;
      }

      final candidate = PersonalRecordEntry(
        sessionId: session.id,
        date: session.startedAt,
        weightKg: weight,
        reps: reps,
        estimated1RmKg: e1rm,
        type: prType,
      );

      final bool isBetter;
      if (sessionBestPr == null || rank > sessionBestRank) {
        isBetter = true;
      } else if (rank < sessionBestRank) {
        isBetter = false;
      } else if (prType == PersonalRecordType.weight) {
        isBetter = candidate.weightKg > sessionBestPr.weightKg + _kPrEpsilon ||
            ((candidate.weightKg - sessionBestPr.weightKg).abs() <=
                    _kPrEpsilon &&
                candidate.estimated1RmKg >
                    sessionBestPr.estimated1RmKg + _kPrEpsilon);
      } else {
        isBetter = candidate.estimated1RmKg >
                sessionBestPr.estimated1RmKg + _kPrEpsilon ||
            ((candidate.estimated1RmKg - sessionBestPr.estimated1RmKg).abs() <=
                    _kPrEpsilon &&
                candidate.weightKg > sessionBestPr.weightKg + _kPrEpsilon);
      }

      if (isBetter) {
        sessionBestPr = candidate;
        sessionBestRank = rank;
      }
    }

    if (sessionBestPr != null) {
      records.add(sessionBestPr);
    }
  }

  return records.reversed.toList();
}

/// Filters [sessions] to those falling within [range] relative to [now].
///
/// Sessions with `startedAt >= now - Duration(days: range.days)` are included.
/// When [range] is [LiftTimeRange.all], all sessions are returned unchanged.
List<WorkoutSession> filterSessionsByTimeRange(
  List<WorkoutSession> sessions,
  LiftTimeRange range, {
  DateTime? now,
}) {
  final days = range.days;
  if (days == null) return List<WorkoutSession>.from(sessions);
  final reference = now ?? DateTime.now();
  final cutoff = reference.subtract(Duration(days: days));
  return sessions.where((s) => !s.startedAt.isBefore(cutoff)).toList();
}

/// Formats a session [date] concisely for chart X-axis ticks.
///
/// Uses `Dec 5` for single-year / <=1Y spans and `Dec '26` for multi-year spans.
String formatLiftAxisDate(DateTime date, {required bool multiYear}) {
  final month = _kShortMonths[date.month - 1];
  if (multiYear) {
    final shortYear = (date.year % 100).toString().padLeft(2, '0');
    return "$month '$shortYear";
  }
  return '$month ${date.day}';
}

/// Formats a session [date] for chart tooltips and PR history rows.
String formatLiftTooltipDate(DateTime date) {
  final month = _kShortMonths[date.month - 1];
  return '$month ${date.day}, ${date.year}';
}

/// Selects up to [maxLabels] well-spaced tick indices in `0..count-1`
/// so X-axis date labels never overlap on narrow mobile screens (`360px`).
Set<int> selectChartAxisIndices(int count, {int maxLabels = 4}) {
  if (count <= 0 || maxLabels <= 0) return const {};
  if (count == 1 || maxLabels == 1) return {count - 1};
  if (count <= maxLabels) {
    return {for (var i = 0; i < count; i++) i};
  }

  // Ensure adjacent ticks stay at least 2 indices apart when downsampling
  // (e.g. count=5 -> {0, 2, 4}, count=6 -> {0, 3, 5}) so labels don't collide.
  var effectiveMax = maxLabels;
  while (effectiveMax > 2 && (count - 1) / (effectiveMax - 1) < 2.0) {
    effectiveMax--;
  }

  final result = <int>{0, count - 1};
  final interiorSlots = effectiveMax - 2;
  if (interiorSlots > 0) {
    for (var s = 1; s <= interiorSlots; s++) {
      final idx = ((count - 1) * s / (interiorSlots + 1)).round();
      if (idx > 0 && idx < count - 1) {
        result.add(idx);
      }
    }
  }
  return result;
}

/// Chart metric modes for the Lift Progression chart.
enum LiftChartMetric {
  totalLoad('Load', 'lift-metric-total-load'),
  totalReps('Reps', 'lift-metric-total-reps'),
  topWeight('Weight', 'lift-metric-top-weight'),
  estimated1Rm('e1RM', 'lift-metric-e1rm');

  const LiftChartMetric(this.label, this.keyName);

  final String label;
  final String keyName;
}

/// A single session data point for the Lift Progression chart.
@immutable
class LiftProgressionPoint {
  const LiftProgressionPoint({
    required this.date,
    required this.valueDisplay,
    required this.totalLoadDisplay,
    required this.totalReps,
    required this.estimated1RmDisplay,
    required this.topWeightDisplay,
    required this.topSetReps,
    required this.workingSetCount,
  });

  final DateTime date;
  final double valueDisplay;
  final double totalLoadDisplay;
  final int totalReps;
  final double estimated1RmDisplay;
  final double topWeightDisplay;
  final int topSetReps;
  final int workingSetCount;
}

/// Builds chronological [LiftProgressionPoint] entries for [exerciseId] across
/// [sessions], computing Total Load (`Σ weight × reps`), Total Reps (`Σ reps`),
/// Top Weight, and best working-set Epley `e1RM` (excluding warm-ups/incomplete).
List<LiftProgressionPoint> buildLiftProgressionSeries(
  List<WorkoutSession> sessions,
  String exerciseId, {
  required LiftChartMetric metric,
  double Function(double kg)? convertKg,
}) {
  final toDisplay = convertKg ?? (double kg) => kg;
  final points = <LiftProgressionPoint>[];
  for (final session in sessions) {
    double totalLoadKg = 0.0;
    int totalReps = 0;
    double bestE1rmKg = 0.0;
    double? topWeightKg;
    int topSetReps = 0;
    int workingSetCount = 0;

    for (final log in session.exercises) {
      if (log.exerciseId != exerciseId) continue;
      for (final set in log.sets) {
        if (!set.completed || set.isWarmup) continue;
        final reps = set.actualReps ?? set.targetReps;
        if (reps <= 0) continue;
        if (!set.weightKg.isFinite || set.weightKg < 0) continue;

        workingSetCount++;
        totalReps += reps;
        totalLoadKg += set.weightKg * reps;

        final e1rm = computeEpley1Rm(set.weightKg, reps);
        if (e1rm.isFinite && e1rm > bestE1rmKg) {
          bestE1rmKg = e1rm;
        }

        if (topWeightKg == null ||
            set.weightKg > topWeightKg + 1e-6 ||
            ((set.weightKg - topWeightKg).abs() <= 1e-6 && reps > topSetReps)) {
          topWeightKg = set.weightKg;
          topSetReps = reps;
        }
      }
    }

    if (workingSetCount == 0 || topWeightKg == null) continue;

    final totalLoadDisplay =
        double.parse(toDisplay(totalLoadKg).toStringAsFixed(1));
    final e1rmDisplay =
        double.parse(toDisplay(bestE1rmKg).toStringAsFixed(1));
    final topWeightDisplay =
        double.parse(toDisplay(topWeightKg).toStringAsFixed(1));

    final valueDisplay = switch (metric) {
      LiftChartMetric.totalLoad => totalLoadDisplay,
      LiftChartMetric.totalReps => totalReps.toDouble(),
      LiftChartMetric.topWeight => topWeightDisplay,
      LiftChartMetric.estimated1Rm => e1rmDisplay,
    };

    if (!valueDisplay.isFinite || valueDisplay < 0) continue;

    points.add(
      LiftProgressionPoint(
        date: session.startedAt,
        valueDisplay: valueDisplay,
        totalLoadDisplay: totalLoadDisplay,
        totalReps: totalReps,
        estimated1RmDisplay: e1rmDisplay,
        topWeightDisplay: topWeightDisplay,
        topSetReps: topSetReps,
        workingSetCount: workingSetCount,
      ),
    );
  }
  return points;
}

/// Formats numeric Y-axis labels concisely so large Total Load values (e.g.
/// `4,500 kg` -> `4.5k`) never clip on compact mobile viewports.
String formatCompactLoadLabel(double value) {
  if (!value.isFinite) return '0';
  final rounded = value.round();
  if (rounded >= 10000) {
    return '${(value / 1000).round()}k';
  }
  if (rounded >= 1000) {
    final k = value / 1000;
    final formatted = k.toStringAsFixed(k % 1 == 0 ? 0 : 1);
    return formatted.endsWith('.0')
        ? '${formatted.substring(0, formatted.length - 2)}k'
        : '${formatted}k';
  }
  return rounded.toString();
}


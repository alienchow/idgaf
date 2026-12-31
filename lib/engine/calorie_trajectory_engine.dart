import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../models/body_metrics.dart';
import '../models/nutrition.dart';
import '../models/user_profile.dart';
import 'hypertrophy_science_engine.dart';

/// Projected trend-weight point at a future horizon (+7d .. +56d).
@immutable
class WeightForecastPoint {
  const WeightForecastPoint({
    required this.daysAhead,
    required this.dateKey,
    required this.projectedWeightKg,
  });

  final int daysAhead;
  final String dateKey;
  final double projectedWeightKg;

  Map<String, dynamic> toJson() => {
        'daysAhead': daysAhead,
        'dateKey': dateKey,
        'projectedWeightKg': projectedWeightKg,
      };
}

/// Daily paired observation for the Metrics dual Calories vs. Trend Weight chart.
@immutable
class DailyCalorieWeightPoint {
  const DailyCalorieWeightPoint({
    required this.dateKey,
    this.loggedCalories,
    this.trendWeightKg,
    this.rawWeightKg,
    required this.coachTargetCalories,
  });

  final String dateKey;
  final double? loggedCalories;
  final double? trendWeightKg;
  final double? rawWeightKg;
  final int coachTargetCalories;

  Map<String, dynamic> toJson() => {
        'dateKey': dateKey,
        'loggedCalories': loggedCalories,
        'trendWeightKg': trendWeightKg,
        'rawWeightKg': rawWeightKg,
        'coachTargetCalories': coachTargetCalories,
      };
}

/// Output of the on-device Adaptive Energy Balance & Weight Trajectory ML Engine.
@immutable
class CalorieTrajectoryReport {
  const CalorieTrajectoryReport({
    required this.evaluatedAt,
    required this.phase,
    required this.formulaPriorTdeeKcal,
    required this.learnedMaintenanceKcal,
    required this.effectiveMaintenanceKcal,
    required this.reportingBiasKcal,
    required this.reportingBiasSummary,
    required this.confidence,
    required this.isCalibrated,
    required this.pairedLoggedDays,
    required this.pairedWindows,
    required this.coachAdjustedTargetKcal,
    this.recentAvgIntakeKcal,
    this.latestTrendWeightKg,
    this.predictedWeeklyDeltaKg,
    this.forecastPoints = const [],
    this.dailySeries = const [],
  });

  final DateTime evaluatedAt;
  final TrainingPhaseType phase;

  /// Static Mifflin-St Jeor / Katch-McArdle formula TDEE prior.
  final int formulaPriorTdeeKcal;

  /// Bayesian-shrunk empirical maintenance in the user's own logged-kcal units.
  final int learnedMaintenanceKcal;

  /// Active maintenance used by Coach: [learnedMaintenanceKcal] when
  /// [isCalibrated] is true, otherwise [formulaPriorTdeeKcal].
  final int effectiveMaintenanceKcal;

  /// `formulaPriorTdeeKcal - learnedMaintenanceKcal`.
  /// Positive => user's logged intake behaves lower than formula TDEE
  /// (systematic under-reporting or lower metabolic expenditure).
  /// Negative => user's logged intake behaves higher than formula TDEE.
  final int reportingBiasKcal;

  final String reportingBiasSummary;

  /// Calibration confidence in `[0.0, 1.0]` (`pairedLoggedDays / 21.0`).
  final double confidence;

  /// True once `pairedLoggedDays >= 7 && pairedWindows >= 2`.
  final bool isCalibrated;

  final int pairedLoggedDays;
  final int pairedWindows;

  /// Coach daily calorie target applying phase delta (Cut -400, Maintain 0,
  /// Lean Bulk +225) onto [effectiveMaintenanceKcal], safely floored >= 1200.
  final int coachAdjustedTargetKcal;

  /// 7-day mean of valid logged days (`>= 400 kcal`).
  final int? recentAvgIntakeKcal;

  /// Latest EWMA trend weight in kg.
  final double? latestTrendWeightKg;

  /// Projected weekly weight change (kg/week) at [recentAvgIntakeKcal].
  final double? predictedWeeklyDeltaKg;

  /// 4-week & 8-week weight forecast points (+7d, +14d, +21d, +28d, +42d, +56d).
  final List<WeightForecastPoint> forecastPoints;

  /// Daily paired calorie & trend-weight series for dual-axis charting.
  final List<DailyCalorieWeightPoint> dailySeries;

  Map<String, dynamic> toJson() => {
        'evaluatedAt': evaluatedAt.toIso8601String(),
        'phase': phase.name,
        'phaseLabel': phase.label,
        'formulaPriorTdeeKcal': formulaPriorTdeeKcal,
        'learnedMaintenanceKcal': learnedMaintenanceKcal,
        'effectiveMaintenanceKcal': effectiveMaintenanceKcal,
        'reportingBiasKcal': reportingBiasKcal,
        'reportingBiasSummary': reportingBiasSummary,
        'confidence': double.parse(confidence.toStringAsFixed(2)),
        'isCalibrated': isCalibrated,
        'pairedLoggedDays': pairedLoggedDays,
        'pairedWindows': pairedWindows,
        'coachAdjustedTargetKcal': coachAdjustedTargetKcal,
        'recentAvgIntakeKcal': recentAvgIntakeKcal,
        'latestTrendWeightKg': latestTrendWeightKg,
        'predictedWeeklyDeltaKg': predictedWeeklyDeltaKg,
        'forecastPoints': forecastPoints.map((p) => p.toJson()).toList(),
        'dailySeries': dailySeries.map((p) => p.toJson()).toList(),
      };
}

/// On-device ML Adaptive Energy Balance & Weight Trajectory Forecaster.
///
/// Uses EWMA trend weight (`alpha = 0.25`) + Huber-dampened Bayesian shrinkage
/// across overlapping 3–21 day weigh-in windows to learn the user's empirical
/// maintenance expenditure *in their own logged-calorie units*. Systematic
/// under-reporting or over-reporting cancels out automatically.
class CalorieTrajectoryEngine {
  const CalorieTrajectoryEngine();

  static const double kcalPerKgTissue = 7700.0;
  static const double ewmaAlpha = 0.25;
  static const double minValidLoggedDayKcal = 400.0;
  static const int minWindowDays = 3;
  static const int maxWindowDays = 21;
  static const double minWindowCoverage = 0.50;
  static const int minCalibrationLoggedDays = 7;
  static const int minCalibrationWindows = 2;
  static const double minSafeTargetKcal = 1200.0;
  static const int maxPairingHorizonDays = 180;
  static const List<int> forecastHorizonsDays = [7, 14, 21, 28, 42, 56];

  CalorieTrajectoryReport evaluate({
    required List<BodyMetricEntry> bodyMetrics,
    required List<FoodLogEntry> foodLogs,
    required double formulaPriorTdeeKcal,
    required TrainingPhaseType phase,
    BiologicalSex sex = BiologicalSex.male,
    int seriesDays = 90,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final today = DateTime(clock.year, clock.month, clock.day);
    final safeSeriesDays = seriesDays.clamp(7, 180);
    final prior = formulaPriorTdeeKcal.isFinite
        ? formulaPriorTdeeKcal.clamp(1200.0, 5500.0)
        : 2200.0;

    // 1. Aggregate weigh-ins by local calendar day and sort chronologically.
    final rawWeightSums = <String, double>{};
    final rawWeightCounts = <String, int>{};
    for (final m in bodyMetrics) {
      if (!m.weightKg.isFinite || m.weightKg <= 0) continue;
      final dk = formatLocalDateKey(m.recordedAt);
      rawWeightSums[dk] = (rawWeightSums[dk] ?? 0.0) + m.weightKg;
      rawWeightCounts[dk] = (rawWeightCounts[dk] ?? 0) + 1;
    }

    final sortedWeightKeys = rawWeightSums.keys.toList()..sort();
    final rawWeightByDay = <String, double>{};
    final trendWeightByDay = <String, double>{};
    final weighInDates = <DateTime>[];
    final weighInKeys = <String>[];

    double? runningTrend;
    DateTime? prevDate;
    for (final dk in sortedWeightKeys) {
      final parsed = parseLocalDateKey(dk);
      if (parsed == null) continue;
      final avgRaw = rawWeightSums[dk]! / rawWeightCounts[dk]!;
      rawWeightByDay[dk] = avgRaw;
      if (runningTrend == null || prevDate == null) {
        runningTrend = avgRaw;
      } else {
        // Calendar-day exponential decay so weekly/sparse weigh-ins don't lag.
        final gapDays = math.max(1, calendarDaysBetween(prevDate, parsed));
        final effectiveAlpha =
            1.0 - math.pow(1.0 - ewmaAlpha, gapDays).toDouble();
        runningTrend =
            (effectiveAlpha * avgRaw) + ((1.0 - effectiveAlpha) * runningTrend);
      }
      prevDate = parsed;
      trendWeightByDay[dk] = runningTrend;
      weighInDates.add(parsed);
      weighInKeys.add(dk);
    }

    final latestTrendWeight =
        runningTrend != null ? _round2(runningTrend) : null;

    // 2. Aggregate daily logged calories, ignoring incomplete/zero days (<400 kcal).
    final allDailyKcal = <String, double>{};
    for (final entry in foodLogs) {
      if (!entry.calories.isFinite || entry.calories < 0) continue;
      if (!isValidDateKey(entry.dateKey)) continue;
      allDailyKcal[entry.dateKey] =
          (allDailyKcal[entry.dateKey] ?? 0.0) + entry.calories;
    }
    final validDailyKcal = <String, double>{
      for (final e in allDailyKcal.entries)
        if (e.value >= minValidLoggedDayKcal) e.key: e.value,
    };

    // 3. Evaluate overlapping weigh-in windows within recent 180-day horizon
    //    (deltaDays in 3..21, >=50% coverage).
    final minBound = prior * 0.55;
    final maxBound = prior * 1.55;
    final huberDelta = prior * 0.22;
    final horizonStart = addCalendarDays(today, -maxPairingHorizonDays);

    double weightedImpliedSum = 0.0;
    double totalWindowWeight = 0.0;
    int pairedWindows = 0;
    final pairedLoggedDateKeys = <String>{};

    for (int i = 0; i < weighInDates.length; i++) {
      if (calendarDaysBetween(horizonStart, weighInDates[i]) < 0) continue;
      for (int j = i + 1; j < weighInDates.length; j++) {
        final deltaDays =
            calendarDaysBetween(weighInDates[i], weighInDates[j]);
        if (deltaDays < minWindowDays) continue;
        if (deltaDays > maxWindowDays) break;

        double kcalSum = 0.0;
        int loggedDaysInWindow = 0;
        final windowKeys = <String>[];

        for (int d = 0; d < deltaDays; d++) {
          final day = addCalendarDays(weighInDates[i], d);
          final dk = formatLocalDateKey(day);
          final kcal = validDailyKcal[dk];
          if (kcal != null) {
            kcalSum += kcal;
            loggedDaysInWindow++;
            windowKeys.add(dk);
          }
        }

        final coverage = loggedDaysInWindow / deltaDays;
        if (coverage < minWindowCoverage || loggedDaysInWindow < 2) continue;

        final meanLoggedKcal = kcalSum / loggedDaysInWindow;
        final trendStart = trendWeightByDay[weighInKeys[i]]!;
        final trendEnd = trendWeightByDay[weighInKeys[j]]!;
        final rawImplied = meanLoggedKcal -
            (kcalPerKgTissue * (trendEnd - trendStart) / deltaDays);
        if (!rawImplied.isFinite) continue;

        // Huber-style outlier dampening + physiological clamping.
        final residual = (rawImplied - prior).abs();
        final huberWeight =
            residual > huberDelta ? (huberDelta / residual) : 1.0;
        final clampedImplied = rawImplied.clamp(minBound, maxBound);

        final daysSinceEnd =
            math.max(0, calendarDaysBetween(weighInDates[j], today));
        final recencyWeight = math.exp(-daysSinceEnd / 21.0);
        final spanFactor = (deltaDays / 7.0).clamp(0.5, 1.5);
        final w = recencyWeight * coverage * spanFactor * huberWeight;

        weightedImpliedSum += w * clampedImplied;
        totalWindowWeight += w;
        pairedWindows++;
        pairedLoggedDateKeys.addAll(windowKeys);
      }
    }

    final pairedLoggedDays = pairedLoggedDateKeys.length;
    final confidence = (pairedLoggedDays / 21.0).clamp(0.0, 1.0);
    final isCalibrated = pairedLoggedDays >= minCalibrationLoggedDays &&
        pairedWindows >= minCalibrationWindows;

    // 4. Density-invariant Bayesian shrinkage: normalize empirical mean first,
    //    then shrink using recency-weighted distinct paired days vs prior pseudo-days.
    double effectivePairedDays = 0.0;
    for (final dk in pairedLoggedDateKeys) {
      final parsed = parseLocalDateKey(dk);
      if (parsed == null) continue;
      final ageDays = math.max(0, calendarDaysBetween(parsed, today));
      effectivePairedDays += math.exp(-ageDays / 42.0);
    }
    final priorPseudoDays = 3.0 * (1.0 - 0.65 * confidence);
    final learnedMaintenanceDouble =
        (totalWindowWeight > 0 && effectivePairedDays > 0)
            ? (((weightedImpliedSum / totalWindowWeight) * effectivePairedDays +
                        priorPseudoDays * prior) /
                    (effectivePairedDays + priorPseudoDays))
                .clamp(minBound, maxBound)
            : prior;

    final formulaPriorInt = prior.round();
    final learnedMaintenanceInt = learnedMaintenanceDouble.round();
    final effectiveMaintenanceInt =
        isCalibrated ? learnedMaintenanceInt : formulaPriorInt;

    final reportingBiasKcal =
        isCalibrated ? (formulaPriorInt - learnedMaintenanceInt) : 0;
    final reportingBiasSummary = _buildBiasSummary(
      isCalibrated: isCalibrated,
      pairedLoggedDays: pairedLoggedDays,
      reportingBiasKcal: reportingBiasKcal,
    );

    // 5. Coach adjusted calorie target (Cut -400, Maintain 0, Lean Bulk +225).
    final phaseDelta = switch (phase) {
      TrainingPhaseType.cut => -400,
      TrainingPhaseType.maintain => 0,
      TrainingPhaseType.bulk => 225,
    };
    final safeFloor = sex == BiologicalSex.male ? 1400 : 1200;
    final effectiveFloor = math.min(
      math.max(minSafeTargetKcal.round(), safeFloor),
      effectiveMaintenanceInt,
    );
    final coachAdjustedTargetKcal = math
        .max(
          effectiveFloor,
          math.max(
              minSafeTargetKcal.round(), effectiveMaintenanceInt + phaseDelta),
        )
        .clamp(1200, 6000);

    // 6. Recent 7-day mean intake (of valid logged days >= 400 kcal).
    final recentStart = addCalendarDays(today, -6);
    double recentSum = 0.0;
    int recentCount = 0;
    for (int d = 0; d < 7; d++) {
      final dk = formatLocalDateKey(addCalendarDays(recentStart, d));
      final kcal = validDailyKcal[dk];
      if (kcal != null) {
        recentSum += kcal;
        recentCount++;
      }
    }
    final recentAvgIntakeKcal =
        recentCount > 0 ? (recentSum / recentCount).round() : null;

    // 7. Weekly weight delta & 4w/8w trend weight forecast.
    double? predictedWeeklyDeltaKg;
    final forecastPoints = <WeightForecastPoint>[];
    if (recentAvgIntakeKcal != null) {
      final rawDelta = (recentAvgIntakeKcal - effectiveMaintenanceInt) *
          7.0 /
          kcalPerKgTissue;
      predictedWeeklyDeltaKg = _round2(rawDelta.clamp(-2.5, 2.5));

      if (latestTrendWeight != null) {
        for (final days in forecastHorizonsDays) {
          final projected =
              (latestTrendWeight + (predictedWeeklyDeltaKg * (days / 7.0)))
                  .clamp(25.0, 350.0);
          forecastPoints.add(
            WeightForecastPoint(
              daysAhead: days,
              dateKey: formatLocalDateKey(addCalendarDays(today, days)),
              projectedWeightKg: _round2(projected),
            ),
          );
        }
      }
    }

    // 8. Daily paired series (default 90 days) with linearly interpolated
    //    trendWeightKg between weigh-ins (rawWeightKg only on actual weigh-in days).
    final dailySeries = <DailyCalorieWeightPoint>[];
    final seriesStart = addCalendarDays(today, -(safeSeriesDays - 1));
    int wCursor = 0;
    for (int d = 0; d < safeSeriesDays; d++) {
      final day = addCalendarDays(seriesStart, d);
      final dk = formatLocalDateKey(day);
      final logged = allDailyKcal[dk];
      final rawW = rawWeightByDay[dk];

      while (wCursor < weighInDates.length &&
          calendarDaysBetween(weighInDates[wCursor], day) > 0) {
        wCursor++;
      }

      double? trendW = trendWeightByDay[dk];
      if (trendW == null &&
          wCursor > 0 &&
          wCursor < weighInDates.length) {
        final leftDate = weighInDates[wCursor - 1];
        final rightDate = weighInDates[wCursor];
        final totalGap = calendarDaysBetween(leftDate, rightDate);
        if (totalGap > 0) {
          final offset = calendarDaysBetween(leftDate, day);
          final t = (offset / totalGap).clamp(0.0, 1.0);
          final leftTrend = trendWeightByDay[weighInKeys[wCursor - 1]]!;
          final rightTrend = trendWeightByDay[weighInKeys[wCursor]]!;
          trendW = leftTrend + (rightTrend - leftTrend) * t;
        }
      }

      dailySeries.add(
        DailyCalorieWeightPoint(
          dateKey: dk,
          loggedCalories: logged != null ? _round1(logged) : null,
          trendWeightKg: trendW != null ? _round2(trendW) : null,
          rawWeightKg: rawW != null ? _round2(rawW) : null,
          coachTargetCalories: coachAdjustedTargetKcal,
        ),
      );
    }

    return CalorieTrajectoryReport(
      evaluatedAt: clock,
      phase: phase,
      formulaPriorTdeeKcal: formulaPriorInt,
      learnedMaintenanceKcal: learnedMaintenanceInt,
      effectiveMaintenanceKcal: effectiveMaintenanceInt,
      reportingBiasKcal: reportingBiasKcal,
      reportingBiasSummary: reportingBiasSummary,
      confidence: confidence,
      isCalibrated: isCalibrated,
      pairedLoggedDays: pairedLoggedDays,
      pairedWindows: pairedWindows,
      coachAdjustedTargetKcal: coachAdjustedTargetKcal,
      recentAvgIntakeKcal: recentAvgIntakeKcal,
      latestTrendWeightKg: latestTrendWeight,
      predictedWeeklyDeltaKg: predictedWeeklyDeltaKg,
      forecastPoints: forecastPoints,
      dailySeries: dailySeries,
    );
  }

  static String _buildBiasSummary({
    required bool isCalibrated,
    required int pairedLoggedDays,
    required int reportingBiasKcal,
  }) {
    if (!isCalibrated) {
      final remaining = math.max(0, minCalibrationLoggedDays - pairedLoggedDays);
      return remaining > 0
          ? 'Using formula TDEE prior — log $remaining more paired day${remaining == 1 ? '' : 's'} with weigh-ins to calibrate.'
          : 'Using formula TDEE prior — log one more weigh-in window to activate adaptive calibration.';
    }
    final absBias = reportingBiasKcal.abs();
    if (absBias < 75) {
      return 'Your logged intake closely matches formula TDEE (±$absBias kcal) — trajectory is calibrated.';
    }
    if (reportingBiasKcal > 0) {
      return 'Your logged intake behaves ~$absBias kcal lower than formula TDEE — trajectory and Coach cap are calibrated to your tracking style.';
    }
    return 'Your logged intake behaves ~$absBias kcal higher than formula TDEE — trajectory and Coach cap are calibrated to your tracking style.';
  }

  static double _round1(double v) =>
      v.isFinite ? double.parse(v.toStringAsFixed(1)) : 0.0;

  static double _round2(double v) =>
      v.isFinite ? double.parse(v.toStringAsFixed(2)) : 0.0;
}

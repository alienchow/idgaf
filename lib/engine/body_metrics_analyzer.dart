import '../models/body_metrics.dart';

/// Computes body composition trends, rolling averages, and lean-mass deltas.
class BodyMetricsAnalyzer {
  const BodyMetricsAnalyzer();

  BodyMetricTrend analyze(List<BodyMetricEntry> entries, {DateTime? now}) {
    if (entries.isEmpty) {
      return const BodyMetricTrend();
    }

    final sorted = [...entries]
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    final latest = sorted.last;
    final previous = sorted.length >= 2 ? sorted[sorted.length - 2] : null;
    final clock = now ?? latest.recordedAt;

    double? avgWithinDays(int days) {
      final cutoff = clock.subtract(Duration(days: days));
      final window = sorted.where((e) => !e.recordedAt.isBefore(cutoff)).toList();
      if (window.isEmpty) return null;
      final sum = window.fold<double>(0.0, (acc, e) => acc + e.weightKg);
      return double.parse((sum / window.length).toStringAsFixed(2));
    }

    double? delta(double? current, double? prev) {
      if (current == null || prev == null) return null;
      return double.parse((current - prev).toStringAsFixed(2));
    }

    return BodyMetricTrend(
      latest: latest,
      previous: previous,
      weightDeltaKg: delta(latest.weightKg, previous?.weightKg),
      bodyFatDeltaPercent:
          delta(latest.bodyFatPercent, previous?.bodyFatPercent),
      muscleMassDeltaKg:
          delta(latest.skeletalMuscleMassKg, previous?.skeletalMuscleMassKg),
      leanMassDeltaKg:
          delta(latest.leanBodyMassKg, previous?.leanBodyMassKg),
      sevenDayAvgWeightKg: avgWithinDays(7),
      thirtyDayAvgWeightKg: avgWithinDays(30),
    );
  }
}

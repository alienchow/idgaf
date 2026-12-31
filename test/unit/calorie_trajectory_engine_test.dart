import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/engine/calorie_trajectory_engine.dart';
import 'package:ironiq_gym_app/engine/hypertrophy_science_engine.dart';
import 'package:ironiq_gym_app/models/models.dart';

void main() {
  const engine = CalorieTrajectoryEngine();
  final baseDate = DateTime(2026, 12, 1);

  List<FoodLogEntry> buildDailyFoodLogs({
    required DateTime start,
    required int days,
    required double Function(int dayIndex) kcalForDay,
  }) {
    final logs = <FoodLogEntry>[];
    for (int d = 0; d < days; d++) {
      final dt = start.add(Duration(days: d));
      final kcal = kcalForDay(d);
      if (kcal <= 0) continue;
      logs.add(
        FoodLogEntry(
          id: 'fl_$d',
          dateKey: formatLocalDateKey(dt),
          loggedAt: dt.add(const Duration(hours: 13)),
          mealSlot: MealSlot.lunch,
          name: 'Daily Meals',
          servingLabel: '1 day',
          calories: kcal,
          proteinGrams: 160,
          carbsGrams: 200,
          fatGrams: 65,
          source: 'catalog',
        ),
      );
    }
    return logs;
  }

  List<BodyMetricEntry> buildWeighIns({
    required DateTime start,
    required int days,
    required double Function(int dayIndex) weightForDay,
    int stepDays = 2,
  }) {
    final entries = <BodyMetricEntry>[];
    for (int d = 0; d < days; d += stepDays) {
      final dt = start.add(Duration(days: d));
      entries.add(
        BodyMetricEntry(
          id: 'bm_$d',
          recordedAt: dt.add(const Duration(hours: 7)),
          weightKg: weightForDay(d),
        ),
      );
    }
    return entries;
  }

  group('CalorieTrajectoryEngine — Adaptive Energy Balance ML', () {
    test(
      'learns systematic -300 kcal/day under-reporting bias and self-corrects Coach cut cap',
      () {
        // True TDEE = 2500 kcal, formula prior = 2500 kcal.
        // User actually eats 2500 kcal/day (weight stays flat at 75.0 kg),
        // but systematically under-logs by 300 kcal/day (logs 2200 kcal/day).
        const formulaPrior = 2500.0;
        final weighIns = buildWeighIns(
          start: baseDate,
          days: 25,
          stepDays: 2,
          weightForDay: (_) => 75.0,
        );
        final foodLogs = buildDailyFoodLogs(
          start: baseDate,
          days: 25,
          kcalForDay: (_) => 2200.0,
        );

        final report = engine.evaluate(
          bodyMetrics: weighIns,
          foodLogs: foodLogs,
          formulaPriorTdeeKcal: formulaPrior,
          phase: TrainingPhaseType.cut,
          now: baseDate.add(const Duration(days: 24)),
        );

        expect(report.isCalibrated, isTrue);
        expect(report.confidence, greaterThanOrEqualTo(0.95));
        expect(report.pairedLoggedDays, greaterThanOrEqualTo(20));
        expect(report.pairedWindows, greaterThanOrEqualTo(10));

        // Learned maintenance in user's logged-kcal units should converge near 2200 kcal.
        expect(report.learnedMaintenanceKcal, inInclusiveRange(2170, 2240));
        expect(report.effectiveMaintenanceKcal, report.learnedMaintenanceKcal);

        // Positive reporting bias (~+300 kcal) shows user logs lower than formula prior.
        expect(report.reportingBiasKcal, inInclusiveRange(260, 330));
        expect(report.reportingBiasSummary, contains('lower than formula TDEE'));

        // At current logged intake (2200 kcal), predicted weekly delta is ~0.0 kg/wk
        // (NOT fooled into thinking the user is losing 0.27 kg/wk!).
        expect(report.predictedWeeklyDeltaKg, isNotNull);
        expect(report.predictedWeeklyDeltaKg!.abs(), lessThan(0.05));

        // Coach cut target self-corrects to ~1800 kcal (2200 - 400), NOT 2100 kcal!
        expect(report.coachAdjustedTargetKcal, inInclusiveRange(1770, 1840));

        // Forecast points cover +7d..+56d and stay near 75.0 kg.
        expect(report.forecastPoints.map((p) => p.daysAhead).toList(),
            [7, 14, 21, 28, 42, 56]);
        expect(report.forecastPoints.last.projectedWeightKg,
            closeTo(75.0, 0.35));
        expect(report.dailySeries.length, 90);
      },
    );

    test(
      'learns systematic +300 kcal/day over-reporting bias accurately',
      () {
        // True TDEE = 2400, formula prior = 2400.
        // User eats 2400 (weight flat at 80.0 kg) but over-logs 2700 kcal/day.
        final weighIns = buildWeighIns(
          start: baseDate,
          days: 25,
          stepDays: 2,
          weightForDay: (_) => 80.0,
        );
        final foodLogs = buildDailyFoodLogs(
          start: baseDate,
          days: 25,
          kcalForDay: (_) => 2700.0,
        );

        final report = engine.evaluate(
          bodyMetrics: weighIns,
          foodLogs: foodLogs,
          formulaPriorTdeeKcal: 2400.0,
          phase: TrainingPhaseType.maintain,
          now: baseDate.add(const Duration(days: 24)),
        );

        expect(report.isCalibrated, isTrue);
        expect(report.learnedMaintenanceKcal, inInclusiveRange(2660, 2730));
        expect(report.reportingBiasKcal, inInclusiveRange(-330, -260));
        expect(report.reportingBiasSummary, contains('higher than formula TDEE'));
      },
    );

    test(
      'ignores incomplete/unlogged days (<400 kcal) so forgotten logs never poison the model',
      () {
        // Weight stays flat at 72.0 kg, user logs 2300 kcal on tracked days,
        // and logs 120 kcal (a single coffee) on 4 forgotten days.
        final weighIns = buildWeighIns(
          start: baseDate,
          days: 22,
          stepDays: 2,
          weightForDay: (_) => 72.0,
        );
        final foodLogs = buildDailyFoodLogs(
          start: baseDate,
          days: 22,
          kcalForDay: (d) => (d == 3 || d == 7 || d == 12 || d == 18) ? 120.0 : 2300.0,
        );

        final report = engine.evaluate(
          bodyMetrics: weighIns,
          foodLogs: foodLogs,
          formulaPriorTdeeKcal: 2300.0,
          phase: TrainingPhaseType.maintain,
          now: baseDate.add(const Duration(days: 21)),
        );

        expect(report.isCalibrated, isTrue);
        expect(report.learnedMaintenanceKcal, inInclusiveRange(2270, 2330));
        expect(report.recentAvgIntakeKcal, 2300);
      },
    );

    test(
      'Huber-dampens extreme scale/vacation outliers without exploding TDEE',
      () {
        // Stable 75.0 kg at 2400 kcal, except one wild +4.5 kg water spike on day 10.
        final weighIns = buildWeighIns(
          start: baseDate,
          days: 25,
          stepDays: 2,
          weightForDay: (d) => d == 10 ? 79.5 : 75.0,
        );
        final foodLogs = buildDailyFoodLogs(
          start: baseDate,
          days: 25,
          kcalForDay: (_) => 2400.0,
        );

        final report = engine.evaluate(
          bodyMetrics: weighIns,
          foodLogs: foodLogs,
          formulaPriorTdeeKcal: 2400.0,
          phase: TrainingPhaseType.maintain,
          now: baseDate.add(const Duration(days: 24)),
        );

        expect(report.isCalibrated, isTrue);
        // Must stay close to 2400 despite the massive +4.5 kg spike.
        expect(report.learnedMaintenanceKcal, inInclusiveRange(2250, 2550));
      },
    );

    test(
      'falls back to static formula prior during cold-start (<7 paired days)',
      () {
        final weighIns = buildWeighIns(
          start: baseDate,
          days: 6,
          stepDays: 2,
          weightForDay: (_) => 75.0,
        );
        final foodLogs = buildDailyFoodLogs(
          start: baseDate,
          days: 5,
          kcalForDay: (_) => 1900.0,
        );

        final report = engine.evaluate(
          bodyMetrics: weighIns,
          foodLogs: foodLogs,
          formulaPriorTdeeKcal: 2500.0,
          phase: TrainingPhaseType.cut,
          now: baseDate.add(const Duration(days: 5)),
        );

        expect(report.isCalibrated, isFalse);
        expect(report.effectiveMaintenanceKcal, 2500);
        expect(report.reportingBiasKcal, 0);
        expect(report.coachAdjustedTargetKcal, 2100); // 2500 - 400
      },
    );

    test(
      'forecasts realistic weight loss when eating in true deficit',
      () {
        // User loses 0.5 kg/week (-550 kcal/day true deficit) over 35 days while logging 1950 kcal/day.
        // Implied maintenance should converge near 2500 kcal, and predictedWeeklyDeltaKg ~ -0.50 kg/wk.
        final weighIns = buildWeighIns(
          start: baseDate,
          days: 35,
          stepDays: 2,
          weightForDay: (d) => 80.0 - (0.5 * d / 7.0),
        );
        final foodLogs = buildDailyFoodLogs(
          start: baseDate,
          days: 35,
          kcalForDay: (_) => 1950.0,
        );

        final report = engine.evaluate(
          bodyMetrics: weighIns,
          foodLogs: foodLogs,
          formulaPriorTdeeKcal: 2500.0,
          phase: TrainingPhaseType.cut,
          now: baseDate.add(const Duration(days: 34)),
        );

        expect(report.isCalibrated, isTrue);
        expect(report.learnedMaintenanceKcal, inInclusiveRange(2380, 2560));
        expect(report.predictedWeeklyDeltaKg, isNotNull);
        expect(report.predictedWeeklyDeltaKg!, lessThan(-0.35));
        expect(report.forecastPoints.last.projectedWeightKg,
            lessThan(report.latestTrendWeightKg! - 2.5));
      },
    );

    test(
      'calendar-day EWMA decay handles weekly weigh-ins in -500 kcal/day deficit and interpolates trend line',
      () {
        // Weekly weigh-ins (stepDays: 7) in a true -500 kcal/day deficit (~-0.4545 kg/wk).
        final weighIns = buildWeighIns(
          start: baseDate,
          days: 29,
          stepDays: 7,
          weightForDay: (d) => 80.0 - (500.0 * d / 7700.0),
        );
        final foodLogs = buildDailyFoodLogs(
          start: baseDate,
          days: 29,
          kcalForDay: (_) => 2000.0,
        );

        final report = engine.evaluate(
          bodyMetrics: weighIns,
          foodLogs: foodLogs,
          formulaPriorTdeeKcal: 2500.0,
          phase: TrainingPhaseType.cut,
          seriesDays: 90,
          now: addCalendarDays(baseDate, 28),
        );

        expect(report.isCalibrated, isTrue);
        expect(report.learnedMaintenanceKcal, inInclusiveRange(2420, 2550));
        expect(report.predictedWeeklyDeltaKg, isNotNull);
        expect(report.predictedWeeklyDeltaKg!, closeTo(-0.45, 0.08));
        expect(report.dailySeries.length, 90);

        // Intermediate non-weigh-in day (baseDate + 3d) has interpolated trendWeightKg
        // while rawWeightKg stays null.
        final midKey = formatLocalDateKey(addCalendarDays(baseDate, 3));
        final midPoint =
            report.dailySeries.firstWhere((p) => p.dateKey == midKey);
        expect(midPoint.rawWeightKg, isNull);
        expect(midPoint.trendWeightKg, isNotNull);
        expect(midPoint.trendWeightKg!, inInclusiveRange(79.6, 80.0));
      },
    );

    test(
      'Bayesian shrinkage is density-invariant between daily and every-3-day weigh-ins',
      () {
        final foodLogs = buildDailyFoodLogs(
          start: baseDate,
          days: 22,
          kcalForDay: (_) => 2200.0,
        );
        final dailyWeighIns = buildWeighIns(
          start: baseDate,
          days: 22,
          stepDays: 1,
          weightForDay: (_) => 75.0,
        );
        final sparseWeighIns = buildWeighIns(
          start: baseDate,
          days: 22,
          stepDays: 3,
          weightForDay: (_) => 75.0,
        );

        final dailyReport = engine.evaluate(
          bodyMetrics: dailyWeighIns,
          foodLogs: foodLogs,
          formulaPriorTdeeKcal: 2500.0,
          phase: TrainingPhaseType.maintain,
          now: addCalendarDays(baseDate, 21),
        );
        final sparseReport = engine.evaluate(
          bodyMetrics: sparseWeighIns,
          foodLogs: foodLogs,
          formulaPriorTdeeKcal: 2500.0,
          phase: TrainingPhaseType.maintain,
          now: addCalendarDays(baseDate, 21),
        );

        expect(dailyReport.isCalibrated, isTrue);
        expect(sparseReport.isCalibrated, isTrue);
        expect(
          (dailyReport.learnedMaintenanceKcal -
                  sparseReport.learnedMaintenanceKcal)
              .abs(),
          lessThanOrEqualTo(15),
        );
      },
    );

    test(
      'guards NaN and Infinity inputs safely without crashing',
      () {
        final report = engine.evaluate(
          bodyMetrics: [
            BodyMetricEntry(
              id: 'bm_nan',
              recordedAt: baseDate,
              weightKg: double.nan,
            ),
            BodyMetricEntry(
              id: 'bm_inf',
              recordedAt: addCalendarDays(baseDate, 3),
              weightKg: double.infinity,
            ),
          ],
          foodLogs: [
            FoodLogEntry(
              id: 'fl_nan',
              dateKey: formatLocalDateKey(baseDate),
              loggedAt: baseDate,
              mealSlot: MealSlot.lunch,
              name: 'Bad',
              servingLabel: '1',
              calories: double.nan,
              proteinGrams: 0,
              carbsGrams: 0,
              fatGrams: 0,
            ),
          ],
          formulaPriorTdeeKcal: double.nan,
          phase: TrainingPhaseType.cut,
          now: addCalendarDays(baseDate, 5),
        );

        expect(report.isCalibrated, isFalse);
        expect(report.formulaPriorTdeeKcal, 2200);
        expect(report.coachAdjustedTargetKcal, greaterThanOrEqualTo(1200));
        expect(report.latestTrendWeightKg, isNull);
      },
    );

    test(
      'HypertrophyScienceEngine wires calibrated effectiveTdeeKcal while keeping static prior fallback',
      () {
        const science = HypertrophyScienceEngine();
        const profile = UserProfile(age: 30, sex: BiologicalSex.male, heightCm: 178);
        final metric = BodyMetricEntry(
          id: 'bm_latest',
          recordedAt: baseDate,
          weightKg: 78.0,
        );

        final staticTargets = science.computeNutritionTargets(
          profile: profile,
          phase: TrainingPhaseType.cut,
          latestBodyMetric: metric,
          effectiveTdeeKcal: 2100,
          isAdaptiveTdeeCalibrated: false,
        );
        expect(staticTargets.usedAdaptiveTdee, isFalse);
        expect(staticTargets.estimatedMaintenanceKcal,
            staticTargets.formulaPriorMaintenanceKcal);

        final adaptiveTargets = science.computeNutritionTargets(
          profile: profile,
          phase: TrainingPhaseType.cut,
          latestBodyMetric: metric,
          effectiveTdeeKcal: 2100,
          isAdaptiveTdeeCalibrated: true,
        );
        expect(adaptiveTargets.usedAdaptiveTdee, isTrue);
        expect(adaptiveTargets.estimatedMaintenanceKcal, 2100);
        expect(adaptiveTargets.formulaPriorMaintenanceKcal,
            staticTargets.estimatedMaintenanceKcal);
        expect(adaptiveTargets.targetCaloriesKcal,
            lessThan(staticTargets.targetCaloriesKcal));
      },
    );
  });
}

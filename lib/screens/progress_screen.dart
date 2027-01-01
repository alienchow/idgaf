import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/calorie_trajectory_engine.dart';
import '../engine/fuzzy_search.dart';
import '../engine/pr_history_calculator.dart';
import '../models/models.dart';
import '../state/gym_store.dart';
import '../storage/app_storage.dart';
import '../theme/ironiq_theme.dart';
import '../widgets/history_editor_sheets.dart';
import '../widgets/qr_body_scanner_sheet.dart';
import '../widgets/store_scope.dart';

enum _MetricsDomain {
  all('All'),
  body('Body'),
  calories('Calories'),
  lifts('Lifts');

  const _MetricsDomain(this.label);
  final String label;
}

enum _CalorieRange {
  days14('14D', 14),
  days30('30D', 30),
  days90('90D', 90);

  const _CalorieRange(this.label, this.days);
  final String label;
  final int days;
}

enum _BodyChartMetric {
  weight('Weight'),
  bodyFat('Body Fat'),
  smm('Muscle'),
  leanMass('Lean Mass');

  const _BodyChartMetric(this.label);
  final String label;
}

enum _TimeRange {
  days30('30D', 30),
  days90('90D', 90),
  all('ALL', null);

  const _TimeRange(this.label, this.days);
  final String label;
  final int? days;
}

/// Metrics & Progress screen in Storyboard A (Braun Paper Ledger) aesthetic:
/// Domain filter (`All` · `Body` · `Calories` · `Lifts`), Adaptive Physique Goal
/// card, 2×2 flat KPI tiles, Body Trend chart, Calorie Intake & ML Weight
/// Trajectory Forecast dual chart, and Lift Progression card.
class ProgressScreen extends StatefulWidget {
  const ProgressScreen({super.key});

  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends State<ProgressScreen> {
  _MetricsDomain _domain = _MetricsDomain.all;
  _CalorieRange _calorieRange = _CalorieRange.days30;
  bool _showAllHistory = false;
  bool _showAllWorkouts = false;
  _BodyChartMetric _selectedMetric = _BodyChartMetric.weight;
  _TimeRange _timeRange = _TimeRange.all;
  LiftTimeRange _liftTimeRange = LiftTimeRange.all;
  LiftChartMetric _liftMetric = LiftChartMetric.totalLoad;
  String? _selectedLiftId;

  Future<void> _showProfileEditorSheet(
    BuildContext context,
    GymStore store, {
    PhysiqueGoalPreset? initialPreset,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _ProfileEditorSheet(
        store: store,
        initialPreset: initialPreset,
      ),
    );
  }

  Future<void> _showLogMetricSheet(BuildContext context, GymStore store) {
    return showBodyMetricEditorSheet(context, store);
  }

  Future<void> _showLiftPickerSheet(
    BuildContext context,
    GymStore store,
    Map<String, int> sessionCounts,
    String activeLiftId,
  ) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _LiftProgressionPickerSheet(
        exercises: store.allExercises,
        sessionCounts: sessionCounts,
        selectedExerciseId: activeLiftId,
      ),
    );
    if (picked != null && mounted) {
      setState(() => _selectedLiftId = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = GymStoreScope.of(context);
    final profile = store.userProfile;
    final targets = store.physiqueTargets;
    final trend = store.bodyMetricTrend;
    final unit = store.weightUnit;

    final now = DateTime.now();
    final filteredMetrics = store.bodyMetrics.where((m) {
      if (_timeRange.days == null) return true;
      return now.difference(m.recordedAt).inDays <= _timeRange.days!;
    }).toList();

    final sessionCounts = <String, int>{};
    for (final s in store.sessions) {
      final seenInSession = <String>{};
      for (final ex in s.exercises) {
        if (ex.completedWorkingSets > 0 && seenInSession.add(ex.exerciseId)) {
          sessionCounts[ex.exerciseId] =
              (sessionCounts[ex.exerciseId] ?? 0) + 1;
        }
      }
    }
    final trainedExercises = sessionCounts.keys
        .map(store.exerciseById)
        .whereType<Exercise>()
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final activeLiftId =
        (_selectedLiftId != null && store.exerciseById(_selectedLiftId!) != null)
            ? _selectedLiftId
            : (trainedExercises.isNotEmpty ? trainedExercises.first.id : null);

    final showBody =
        _domain == _MetricsDomain.all || _domain == _MetricsDomain.body;
    final showCalories =
        _domain == _MetricsDomain.all || _domain == _MetricsDomain.calories;
    final showLifts =
        _domain == _MetricsDomain.all || _domain == _MetricsDomain.lifts;
    final allHistory = store.bodyMetrics.reversed.toList();
    final visibleHistory = (_domain == _MetricsDomain.body || _showAllHistory)
        ? allHistory
        : allHistory.take(3).toList();

    return SafeArea(
      top: false,
      bottom: false,
      child: Column(
        children: [
          // Storyboard A Header: Metrics + Domain Filter Pill Bar
          Container(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: IronIQPalette.of(context).borderHairline,
                  width: 1.0,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Metrics', style: IronIQTheme.screenTitle),
                const SizedBox(height: 1),
                Text(
                  'Adaptive Physique Goal',
                  style: IronIQTheme.bodySecondary.copyWith(
                    color: IronIQPalette.of(context).inkSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                _buildDomainSelector(context),
              ],
            ),
          ),

          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                18,
                10,
                18,
                108 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                if (showBody) ...[
                  // 1. Compact Adaptive Physique Goal Card
                  _buildPhysiqueGoalCard(
                    context,
                    store,
                    profile,
                    targets,
                    trend,
                  ),
                  const SizedBox(height: 10),

                  // 2. 2×2 Flat KPI Tiles (Weight, Body Fat, Muscle Mass, FFMI)
                  _buildKpiGrid(profile, targets, trend, unit),
                  const SizedBox(height: 10),

                  // 3. Clean Thin-Line Body Composition Chart Card
                  _buildBodyMetricsChartCard(filteredMetrics, targets, unit),
                  const SizedBox(height: 10),

                  // 4. Side-by-side action row: manual Log Metrics + InBody QR scan
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 52,
                          child: FilledButton(
                            key: const Key('log-metric-btn'),
                            onPressed: () =>
                                _showLogMetricSheet(context, store),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 52),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              shape: const StadiumBorder(),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.edit_outlined, size: 18),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Semantics(
                                    label: 'Log body metrics manually',
                                    excludeSemantics: true,
                                    child: const Text(
                                      'Log Metrics',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SizedBox(
                          height: 52,
                          child: OutlinedButton(
                            key: const Key('scan-qr-btn'),
                            onPressed: () =>
                                showQrBodyScannerSheet(context, store),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 52),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              backgroundColor:
                                  IronIQPalette.of(context).surfaceCard,
                              foregroundColor:
                                  IronIQPalette.of(context).inkPrimary,
                              side: BorderSide(
                                color: IronIQPalette.of(context).borderStrong,
                                width: 1.0,
                              ),
                              shape: const StadiumBorder(),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.qr_code_scanner_rounded,
                                  size: 19,
                                  color: IronIQPalette.of(context).inkPrimary,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Semantics(
                                    label: 'Scan equipment QR code',
                                    excludeSemantics: true,
                                    child: const Text(
                                      'InBody QR',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],

                // 5. Calorie Intake & ML Weight Trajectory Forecast Card
                if (showCalories) ...[
                  _buildCalorieTrajectoryCard(context, store, unit),
                  const SizedBox(height: 14),
                ],

                // 6. Lift Progression Chart Card
                if (showLifts) ...[
                  if ((trainedExercises.isNotEmpty || _selectedLiftId != null) &&
                      activeLiftId != null) ...[
                    _buildLiftProgressionCard(
                      store,
                      sessionCounts,
                      activeLiftId,
                      unit,
                      now,
                    ),
                    const SizedBox(height: 14),
                  ] else if (_domain == _MetricsDomain.lifts) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: IronIQPalette.of(context).cardDecoration(),
                      child: Text(
                        'Log a workout session to unlock per-lift progression charts.',
                        style: IronIQTheme.bodySecondary.copyWith(
                          color: IronIQPalette.of(context).inkSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],

                  // 6b. Completed Workout History Ledger (tap/edit/delete)
                  if (store.sessions.isNotEmpty) ...[
                    Builder(
                      builder: (context) {
                        final allWorkouts = store.sessions.reversed.toList();
                        final visibleWorkouts =
                            (_domain == _MetricsDomain.lifts || _showAllWorkouts)
                                ? allWorkouts
                                : allWorkouts.take(3).toList();
                        final palette = IronIQPalette.of(context);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Workout History',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: palette.inkSecondary,
                                    ),
                                  ),
                                ),
                                if (_domain == _MetricsDomain.all &&
                                    allWorkouts.length > 3)
                                  TextButton(
                                    key: const Key('workout-history-toggle-btn'),
                                    onPressed: () => setState(
                                      () => _showAllWorkouts = !_showAllWorkouts,
                                    ),
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(44, 36),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                    ),
                                    child: Text(
                                      _showAllWorkouts
                                          ? 'Show less'
                                          : 'Show all (${allWorkouts.length})',
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            ...visibleWorkouts.map((session) {
                              final d = session.startedAt;
                              final dateStr =
                                  '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
                              final volDisplay = unit.fromKg(session.totalVolumeKg);
                              final volLabel = volDisplay >= 1000
                                  ? '${(volDisplay / 1000).toStringAsFixed(1)}k ${unit.label}'
                                  : '${volDisplay.round()} ${unit.label}';
                              return Container(
                                key: Key('workout-history-row-${session.id}'),
                                margin: const EdgeInsets.only(bottom: 10),
                                decoration: palette.cardDecoration(),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(18),
                                  onTap: () => showWorkoutSessionEditorSheet(
                                    context,
                                    store,
                                    session,
                                  ),
                                  child: Padding(
                                    padding:
                                        const EdgeInsets.fromLTRB(14, 12, 6, 12),
                                    child: Row(
                                      children: [
                                        palette.iconBadge(
                                          Icons.fitness_center_rounded,
                                          size: 36,
                                          iconSize: 18,
                                          backgroundColor:
                                              palette.semanticSuccessTint,
                                          iconColor: palette.semanticSuccess,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                session.dayName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w600,
                                                  color: palette.inkPrimary,
                                                ),
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                '$dateStr · ${session.completedSetCount} sets · $volLabel${session.durationMinutes > 0 ? ' · ${session.durationMinutes}m' : ''}',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: IronIQTheme.bodySecondary
                                                    .copyWith(
                                                  color: palette.inkSecondary,
                                                  fontSize: 12.5,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        IconButton(
                                          key: Key(
                                            'edit-workout-session-${session.id}',
                                          ),
                                          tooltip: 'Edit workout',
                                          constraints: const BoxConstraints(
                                            minWidth: 38,
                                            minHeight: 38,
                                          ),
                                          padding: EdgeInsets.zero,
                                          onPressed: () =>
                                              showWorkoutSessionEditorSheet(
                                            context,
                                            store,
                                            session,
                                          ),
                                          icon: Icon(
                                            Icons.edit_outlined,
                                            size: 19,
                                            color: palette.inkSecondary,
                                          ),
                                        ),
                                        IconButton(
                                          key: Key(
                                            'delete-workout-session-${session.id}',
                                          ),
                                          tooltip: 'Delete workout',
                                          constraints: const BoxConstraints(
                                            minWidth: 38,
                                            minHeight: 38,
                                          ),
                                          padding: EdgeInsets.zero,
                                          onPressed: () =>
                                              confirmAndDeleteWorkoutSession(
                                            context,
                                            store,
                                            session,
                                          ),
                                          icon: Icon(
                                            Icons.delete_outline_rounded,
                                            size: 20,
                                            color: palette.inkMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            }),
                            const SizedBox(height: 6),
                          ],
                        );
                      },
                    ),
                  ],
                ],

                // 7. Body Metrics History Ledger
                if (showBody) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Measurement History',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: IronIQPalette.of(context).inkSecondary,
                          ),
                        ),
                      ),
                      if (_domain == _MetricsDomain.all &&
                          allHistory.length > 3)
                        TextButton(
                          key: const Key('metrics-history-toggle-btn'),
                          onPressed: () => setState(
                            () => _showAllHistory = !_showAllHistory,
                          ),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(44, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: Text(
                            _showAllHistory
                                ? 'Show less'
                                : 'Show all (${allHistory.length})',
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (store.bodyMetrics.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: IronIQPalette.of(context).cardDecoration(),
                      child: Text(
                        'No body measurements logged yet. Tap Log Metrics or InBody QR.',
                        style: IronIQTheme.bodySecondary.copyWith(
                          color: IronIQPalette.of(context).inkSecondary,
                        ),
                      ),
                    )
                  else
                    ...visibleHistory.map((entry) {
                      final d = entry.recordedAt;
                      final dateStr =
                          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
                      final device = entry.sourceDevice;
                      final palette = IronIQPalette.of(context);
                      return Container(
                        key: Key('body-metric-row-${entry.id}'),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: palette.cardDecoration(),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => showBodyMetricEditorSheet(
                            context,
                            store,
                            existing: entry,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
                            child: Row(
                              children: [
                                palette.iconBadge(
                                  device != null
                                      ? Icons.qr_code_2_rounded
                                      : Icons.monitor_weight_outlined,
                                  size: 36,
                                  iconSize: 18,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 2,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            '${unit.formatWeight(entry.weightKg)} ${unit.label}',
                                            style: IronIQTheme.tabularNumeric
                                                .copyWith(
                                              fontSize: 16,
                                            ),
                                          ),
                                          if (entry.bodyFatPercent != null)
                                            Text(
                                              '${entry.bodyFatPercent!.toStringAsFixed(1)}% BF',
                                              style: IronIQTheme.tabularNumeric
                                                  .copyWith(
                                                fontSize: 13.5,
                                                color: palette.inkSecondary,
                                              ),
                                            ),
                                          if (entry.skeletalMuscleMassKg !=
                                              null)
                                            Text(
                                              '${unit.formatWeight(entry.skeletalMuscleMassKg!)} ${unit.label} SMM',
                                              style: IronIQTheme.tabularNumeric
                                                  .copyWith(
                                                fontSize: 13.5,
                                                color: palette.semanticSuccess,
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '$dateStr · ${device ?? 'Manual'}${entry.visceralFatLevel != null ? ' · VFL ${entry.visceralFatLevel}' : ''}',
                                        style: IronIQTheme.bodySecondary
                                            .copyWith(
                                          color: palette.inkSecondary,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  key: Key('edit-body-metric-${entry.id}'),
                                  tooltip: 'Edit measurement',
                                  constraints: const BoxConstraints(
                                    minWidth: 38,
                                    minHeight: 38,
                                  ),
                                  padding: EdgeInsets.zero,
                                  onPressed: () => showBodyMetricEditorSheet(
                                    context,
                                    store,
                                    existing: entry,
                                  ),
                                  icon: Icon(
                                    Icons.edit_outlined,
                                    size: 19,
                                    color: palette.inkSecondary,
                                  ),
                                ),
                                IconButton(
                                  key: Key('delete-body-metric-${entry.id}'),
                                  tooltip: 'Delete measurement',
                                  constraints: const BoxConstraints(
                                    minWidth: 38,
                                    minHeight: 38,
                                  ),
                                  padding: EdgeInsets.zero,
                                  onPressed: () => confirmAndDeleteBodyMetric(
                                    context,
                                    store,
                                    entry,
                                  ),
                                  icon: Icon(
                                    Icons.delete_outline_rounded,
                                    size: 20,
                                    color: palette.inkMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDomainSelector(BuildContext context) {
    final p = IronIQPalette.of(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.35,
      child: Container(
        key: const Key('metrics-domain-selector'),
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: p.surfaceSubtle,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: p.borderHairline),
        ),
        child: Row(
          children: _MetricsDomain.values.map((d) {
            final selected = _domain == d;
            return Expanded(
              child: Semantics(
                button: true,
                selected: selected,
                label: d.label,
                child: InkWell(
                  key: Key('metrics-domain-${d.name}'),
                  borderRadius: BorderRadius.circular(9),
                  onTap: () => setState(() => _domain = d),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    constraints: const BoxConstraints(minHeight: 44),
                    alignment: Alignment.center,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                    decoration: BoxDecoration(
                      color: selected ? p.selectedPillBg : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      d.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? p.selectedPillFg : p.inkSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildCalorieTrajectoryCard(
    BuildContext context,
    GymStore store,
    WeightUnit unit,
  ) {
    final p = IronIQPalette.of(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final report = store.computeCalorieTrajectory(seriesDays: 90);
    final allSeries = report.dailySeries;
    final sliceCount = math.min(_calorieRange.days, allSeries.length);
    final series = sliceCount > 0
        ? allSeries.sublist(allSeries.length - sliceCount)
        : const <DailyCalorieWeightPoint>[];

    // Weight pane spots (trend line + raw dots + ML forecast dashed line)
    final trendSpots = <FlSpot>[];
    final rawSpots = <FlSpot>[];
    for (int i = 0; i < series.length; i++) {
      final pt = series[i];
      if (pt.trendWeightKg != null && pt.trendWeightKg!.isFinite) {
        trendSpots.add(FlSpot(i.toDouble(), unit.fromKg(pt.trendWeightKg!)));
      }
      if (pt.rawWeightKg != null && pt.rawWeightKg!.isFinite) {
        rawSpots.add(FlSpot(i.toDouble(), unit.fromKg(pt.rawWeightKg!)));
      }
    }

    final lastHistoryX = series.isNotEmpty ? (series.length - 1).toDouble() : 0.0;
    // Carry latest trend weight flat to Today so forecast projects cleanly from
    // Today without a diagonal kink when the last weigh-in was days earlier.
    if (trendSpots.isNotEmpty && trendSpots.last.x < lastHistoryX) {
      trendSpots.add(FlSpot(lastHistoryX, trendSpots.last.y));
    }

    final forecastSpots = <FlSpot>[];
    final forecastSpanX = math.max(4.0, series.length * 0.30);
    final forecastHorizonDays =
        _calorieRange == _CalorieRange.days14 ? 28 : 56;
    if (report.forecastPoints.isNotEmpty && trendSpots.isNotEmpty) {
      forecastSpots.add(FlSpot(lastHistoryX, trendSpots.last.y));
      for (final fp in report.forecastPoints) {
        if (fp.daysAhead > forecastHorizonDays) continue;
        final x =
            lastHistoryX + (fp.daysAhead / forecastHorizonDays) * forecastSpanX;
        forecastSpots.add(FlSpot(x, unit.fromKg(fp.projectedWeightKg)));
      }
    }
    final hasForecast = forecastSpots.length >= 2;
    final forecastSpacerBars = hasForecast ? forecastSpanX.round() : 0;

    final allWeightYs = [
      ...trendSpots.map((s) => s.y),
      ...rawSpots.map((s) => s.y),
      ...forecastSpots.map((s) => s.y),
    ];
    final rawMinW = allWeightYs.isEmpty ? 68.0 : allWeightYs.reduce(math.min);
    final rawMaxW = allWeightYs.isEmpty ? 76.0 : allWeightYs.reduce(math.max);
    final rawSpanW = math.max(1.0, rawMaxW - rawMinW);
    const weightSteps = [0.5, 1.0, 2.0, 2.5, 5.0, 10.0];
    double weightStep = weightSteps.last;
    for (final step in weightSteps) {
      final tickCount = ((rawMaxW / step).ceil() - (rawMinW / step).floor()) + 1;
      if (tickCount >= 3 && tickCount <= 4) {
        weightStep = step;
        break;
      }
      if (rawSpanW / step <= 4.0) {
        weightStep = step;
        break;
      }
    }
    double snappedMinW = (rawMinW / weightStep).floor() * weightStep;
    double snappedMaxW = (rawMaxW / weightStep).ceil() * weightStep;
    if ((snappedMaxW - snappedMinW) < weightStep * 2) {
      snappedMinW -= weightStep;
      snappedMaxW += weightStep;
    }
    final minW = snappedMinW - 0.15 * weightStep;
    final safeMaxW = snappedMaxW + 0.15 * weightStep;
    final totalMaxX = hasForecast
        ? forecastSpots.last.x
        : math.max(1.0, lastHistoryX);

    final targetKcal = report.coachAdjustedTargetKcal.toDouble();
    final maxLoggedKcal = series.fold<double>(
      targetKcal,
      (m, pt) => math.max(m, pt.loggedCalories ?? 0.0),
    );
    // Round up to clean 500-kcal multiple for crisp Y-axis ticks (e.g. 0 / 1500 / 3000)
    final safeMaxKcal =
        (math.max(1500.0, maxLoggedKcal * 1.12) / 500.0).ceil() * 500.0;

    final forecast4wVal = report.forecastPoints
        .where((fp) => fp.daysAhead == 28)
        .map((fp) => unit.formatWeight(fp.projectedWeightKg))
        .firstOrNull;
    final forecast8wVal = report.forecastPoints
        .where((fp) => fp.daysAhead == 56)
        .map((fp) => unit.formatWeight(fp.projectedWeightKg))
        .firstOrNull;
    final forecastSummary = forecast4wVal != null && forecast8wVal != null
        ? '$forecast4wVal → $forecast8wVal ${unit.label}'
        : (forecast4wVal != null ? '$forecast4wVal ${unit.label}' : '—');

    final ratePerWeekKg = report.predictedWeeklyDeltaKg;
    final rateLabel = ratePerWeekKg == null
        ? '—'
        : '${ratePerWeekKg >= 0 ? '+' : ''}${unit.fromKg(ratePerWeekKg).toStringAsFixed(2)} ${unit.label}/wk';

    final headerTitle = report.isCalibrated
        ? 'Adaptive ML Energy Model'
        : 'Formula Prior · Calibrating';
    final rangePills = Row(
      mainAxisSize: MainAxisSize.min,
      children: _CalorieRange.values.map((r) {
        final active = _calorieRange == r;
        return InkWell(
          key: Key('cal-range-${r.days}'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _calorieRange = r),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: 44,
              minHeight: 44,
            ),
            child: Center(
              widthFactor: 1.0,
              heightFactor: 1.0,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: active ? p.selectedPillBg : p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  r.label,
                  style: IronIQTheme.tabularNumeric.copyWith(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: active ? p.selectedPillFg : p.inkSecondary,
                  ),
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );

    return Container(
      key: const Key('calorie-trajectory-card'),
      width: double.infinity,
      decoration: p.cardDecoration(),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Full-width eyebrow + compact title & 14D/30D/90D pills row
          Text(
            'CALORIE INTAKE & WEIGHT FORECAST',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: p.inkMuted,
            ),
          ),
          if (textScale <= 1.35)
            Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      headerTitle,
                      maxLines: 1,
                      style: IronIQTheme.cardTitle.copyWith(
                        fontSize: 15,
                        color: p.inkPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                rangePills,
              ],
            )
          else
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    headerTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: IronIQTheme.cardTitle.copyWith(
                      fontSize: 15,
                      color: p.inkPrimary,
                    ),
                  ),
                  rangePills,
                ],
              ),
            ),
          const SizedBox(height: 6),

          // Pane 1: Upper Weight & ML Trajectory Forecast (108dp)
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 2,
              children: [
                Text(
                  'Trend Weight (${unit.label})',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: p.inkSecondary,
                  ),
                ),
                if (forecastSpots.isNotEmpty)
                  Text(
                    '${forecastHorizonDays ~/ 7}W ML → ${forecastSpots.last.y.toStringAsFixed(1)} ${unit.label}',
                    style: IronIQTheme.tabularNumeric.copyWith(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: p.accentSignal,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 5),
          SizedBox(
            height: 108,
            child: trendSpots.isEmpty
                ? Center(
                    child: Text(
                      'Log weigh-ins to plot trend weight & ML forecast.',
                      style: TextStyle(fontSize: 12, color: p.inkMuted),
                    ),
                  )
                : MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.25,
                    child: LineChart(
                      LineChartData(
                        minX: 0,
                        maxX: totalMaxX,
                        minY: minW,
                        maxY: safeMaxW,
                        gridData: FlGridData(
                          show: true,
                          drawVerticalLine: false,
                          horizontalInterval: weightStep,
                          getDrawingHorizontalLine: (_) => FlLine(
                            color: p.borderHairline,
                            strokeWidth: 1,
                          ),
                        ),
                        extraLinesData: ExtraLinesData(
                          verticalLines: [
                            if (hasForecast)
                              VerticalLine(
                                x: lastHistoryX,
                                color: p.borderStrong,
                                strokeWidth: 1.0,
                                dashArray: [3, 3],
                              ),
                          ],
                        ),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          rightTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          bottomTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 40,
                              interval: weightStep,
                              getTitlesWidget: (val, _) {
                                if (val < snappedMinW - 0.01 ||
                                    val > snappedMaxW + 0.01) {
                                  return const SizedBox.shrink();
                                }
                                return Text(
                                  val.toStringAsFixed(1),
                                  style: IronIQTheme.tabularNumeric.copyWith(
                                    fontSize: 10,
                                    color: p.inkMuted,
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        lineTouchData: const LineTouchData(enabled: false),
                        lineBarsData: [
                          // Solid EWMA trend weight
                          LineChartBarData(
                            spots: trendSpots,
                            isCurved: true,
                            curveSmoothness: 0.2,
                            color: p.inkPrimary,
                            barWidth: 2.2,
                            dotData: const FlDotData(show: false),
                          ),
                          // Raw weigh-in dots
                          if (rawSpots.isNotEmpty)
                            LineChartBarData(
                              spots: rawSpots,
                              color: Colors.transparent,
                              barWidth: 0,
                              dotData: FlDotData(
                                show: true,
                                getDotPainter: (_, _, _, _) =>
                                    FlDotCirclePainter(
                                  radius: 2.5,
                                  color: p.inkSecondary.withValues(alpha: 0.65),
                                  strokeWidth: 0,
                                ),
                              ),
                            ),
                          // Dashed ML 4W/8W forecast projection
                          if (hasForecast)
                            LineChartBarData(
                              spots: forecastSpots,
                              isCurved: false,
                              color: p.accentSignal,
                              barWidth: 2.2,
                              dashArray: [5, 4],
                              dotData: FlDotData(
                                show: true,
                                checkToShowDot: (spot, bar) =>
                                    spot == bar.spots.last,
                                getDotPainter: (_, _, _, _) =>
                                    FlDotCirclePainter(
                                  radius: 3.5,
                                  color: p.accentSignal,
                                  strokeWidth: 1.5,
                                  strokeColor: p.surfaceCard,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
          ),

          const SizedBox(height: 8),
          Divider(height: 1, thickness: 1, color: p.borderHairline),
          const SizedBox(height: 8),

          // Pane 2: Lower Daily Calorie Intake vs Coach Cap (78dp), time-aligned
          // with Pane 1 via matching right-hand spacer slots for the forecast region.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 2,
              children: [
                Text(
                  'Daily Calories (kcal)',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: p.inkSecondary,
                  ),
                ),
                Text(
                  'Coach Cap: ${report.coachAdjustedTargetKcal} kcal',
                  style: IronIQTheme.tabularNumeric.copyWith(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: p.semanticSuccess,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 5),
          SizedBox(
            height: 78,
            child: series.isEmpty
                ? Center(
                    child: Text(
                      'No calorie logs in this range.',
                      style: TextStyle(fontSize: 12, color: p.inkMuted),
                    ),
                  )
                : MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.25,
                    child: BarChart(
                      BarChartData(
                        minY: 0,
                        maxY: safeMaxKcal,
                        gridData: const FlGridData(show: false),
                        borderData: FlBorderData(show: false),
                        barTouchData: BarTouchData(enabled: false),
                        extraLinesData: ExtraLinesData(
                          horizontalLines: [
                            HorizontalLine(
                              y: targetKcal,
                              color: p.semanticSuccess,
                              strokeWidth: 1.4,
                              dashArray: [4, 4],
                            ),
                          ],
                        ),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          rightTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          bottomTitles: const AxisTitles(
                            sideTitles: SideTitles(showTitles: false),
                          ),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 42,
                              interval: safeMaxKcal / 2,
                              getTitlesWidget: (val, _) => Text(
                                val.round().toString(),
                                style: IronIQTheme.tabularNumeric.copyWith(
                                  fontSize: 10,
                                  color: p.inkMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                        barGroups: List.generate(
                          series.length + forecastSpacerBars,
                          (i) {
                            final barW = _calorieRange == _CalorieRange.days14
                                ? 7.0
                                : (_calorieRange == _CalorieRange.days30
                                    ? 4.0
                                    : 2.0);
                            if (i >= series.length) {
                              return BarChartGroupData(
                                x: i,
                                barRods: [
                                  BarChartRodData(
                                    toY: 0,
                                    width: barW,
                                    color: Colors.transparent,
                                  ),
                                ],
                              );
                            }
                            final kcal = series[i].loggedCalories ?? 0.0;
                            final over = kcal > targetKcal * 1.05;
                            return BarChartGroupData(
                              x: i,
                              barRods: [
                                BarChartRodData(
                                  toY: kcal,
                                  width: barW,
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(2),
                                  ),
                                  color: kcal <= 0
                                      ? p.surfaceSubtle
                                      : (over
                                          ? p.semanticDanger
                                          : p.accentSignal),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
          ),

          const SizedBox(height: 12),

          // Adaptive Expenditure KPI Strip (Calibrated 2x2 Grid vs Cold-Start Bar)
          if (report.isCalibrated) ...[
            Container(
              key: const Key('calorie-kpi-grid'),
              decoration: BoxDecoration(
                color: p.bgCanvas,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.borderHairline),
              ),
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (textScale > 1.35) ...[
                    _CalorieKpiCell(
                      label: 'Learned Maintenance',
                      value: '${report.learnedMaintenanceKcal} kcal',
                    ),
                    const SizedBox(height: 6),
                    _CalorieKpiCell(
                      label: 'Avg Intake (7d)',
                      value: report.recentAvgIntakeKcal != null
                          ? '${report.recentAvgIntakeKcal} kcal'
                          : '—',
                    ),
                    const SizedBox(height: 6),
                    _CalorieKpiCell(
                      label: 'Projected Rate',
                      value: rateLabel,
                    ),
                    const SizedBox(height: 6),
                    _CalorieKpiCell(
                      label: '4W / 8W Forecast',
                      value: forecastSummary,
                    ),
                  ] else ...[
                    Row(
                      children: [
                        Expanded(
                          child: _CalorieKpiCell(
                            label: 'Learned Maintenance',
                            value: '${report.learnedMaintenanceKcal} kcal',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _CalorieKpiCell(
                            label: 'Avg Intake (7d)',
                            value: report.recentAvgIntakeKcal != null
                                ? '${report.recentAvgIntakeKcal} kcal'
                                : '—',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _CalorieKpiCell(
                            label: 'Projected Rate',
                            value: rateLabel,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _CalorieKpiCell(
                            label: '4W / 8W Forecast',
                            value: forecastSummary,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    report.reportingBiasSummary,
                    style: TextStyle(
                      fontSize: 11,
                      color: p.inkSecondary,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            Container(
              key: const Key('calorie-calibration-progress'),
              width: double.infinity,
              decoration: BoxDecoration(
                color: p.bgCanvas,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.borderHairline),
              ),
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 2,
                      children: [
                        Text(
                          'Building calibration: ${report.pairedLoggedDays}/7 paired days',
                          style: IronIQTheme.tabularNumeric.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: p.inkPrimary,
                          ),
                        ),
                        Text(
                          'Prior ${report.formulaPriorTdeeKcal} kcal',
                          style: IronIQTheme.tabularNumeric.copyWith(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: p.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: (report.pairedLoggedDays / 7.0).clamp(0.0, 1.0),
                      minHeight: 5,
                      backgroundColor: p.surfaceSubtle,
                      valueColor: AlwaysStoppedAnimation<Color>(p.accentSignal),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Pair daily calorie logs with weigh-ins so the model learns your personal maintenance & cancels out tracking bias.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: p.inkSecondary,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPhysiqueGoalCard(
    BuildContext context,
    GymStore store,
    UserProfile profile,
    PhysiqueTargets targets,
    BodyMetricTrend trend,
  ) {
    final latest = trend.latest;
    final unit = store.weightUnit;
    const quickPresets = [
      (preset: PhysiqueGoalPreset.healthy, label: 'Healthy'),
      (preset: PhysiqueGoalPreset.athletic, label: 'Athletic'),
      (preset: PhysiqueGoalPreset.jacked, label: 'Jacked'),
    ];

    return Container(
      key: const Key('physique-goal-card'),
      decoration: IronIQPalette.of(context).cardDecoration(),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IronIQPalette.of(context).iconBadge(
                Icons.track_changes_rounded,
                size: 34,
                iconSize: 17,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${profile.goalPreset.label} · ${profile.age}yo ${profile.ethnicity.label.split(' ').first} ${profile.sex.label}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: IronIQPalette.of(context).inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '${profile.heightCm.round()} cm · Target ${unit.formatWeight(targets.targetWeightKg)} ${unit.label} · ${targets.targetBodyFatPercent.toStringAsFixed(1)}% BF · ${unit.formatWeight(targets.targetSmmKg)} ${unit.label} SMM',
                      key: const Key('physique-headline-summary'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IronIQTheme.bodySecondary.copyWith(color: IronIQPalette.of(context).inkSecondary, fontSize: 11.5,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              InkWell(
                key: const Key('edit-profile-btn'),
                borderRadius: BorderRadius.circular(8),
                onTap: () => _showProfileEditorSheet(context, store),
                child: Semantics(
                  button: true,
                  label: 'Edit physique profile',
                  excludeSemantics: true,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Text(
                      'Edit',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: IronIQPalette.of(context).accentSignal,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Equal-width 3-segment preset track (zero horizontal clipping!)
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.35,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: IronIQPalette.of(context).surfaceSubtle,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: quickPresets.map((item) {
                  final selected = profile.goalPreset == item.preset;
                  return Expanded(
                    child: InkWell(
                      key: Key('goal-preset-${item.preset.name}'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => store.updateUserProfile(
                        profile.copyWith(goalPreset: item.preset),
                      ),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 32),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 4,
                        ),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: selected
                              ? IronIQPalette.of(context).selectedPillBg
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: selected
                                ? IronIQPalette.of(context).selectedPillFg
                                : IronIQPalette.of(context).inkSecondary,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),

          // Compact 3-column tabular Current → Target stat-diff strip
          if (latest != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: IronIQPalette.of(context).bgCanvas,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _CompactGoalDiffCell(
                      label: 'Weight',
                      current: unit.formatWeight(latest.weightKg),
                      target: '${unit.formatWeight(targets.targetWeightKg)} ${unit.label}',
                    ),
                  ),
                  if (latest.bodyFatPercent != null) ...[
                    Container(
                      width: 1,
                      height: 24,
                      color: IronIQPalette.of(context).borderHairline,
                    ),
                    Expanded(
                      child: _CompactGoalDiffCell(
                        label: 'Body Fat',
                        current: latest.bodyFatPercent!.toStringAsFixed(1),
                        target: '${targets.targetBodyFatPercent.toStringAsFixed(1)}%',
                      ),
                    ),
                  ],
                  if (latest.skeletalMuscleMassKg != null) ...[
                    Container(
                      width: 1,
                      height: 24,
                      color: IronIQPalette.of(context).borderHairline,
                    ),
                    Expanded(
                      child: _CompactGoalDiffCell(
                        label: 'SMM',
                        current: unit.formatWeight(latest.skeletalMuscleMassKg!),
                        target: '${unit.formatWeight(targets.targetSmmKg)} ${unit.label}',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildKpiGrid(
    UserProfile profile,
    PhysiqueTargets targets,
    BodyMetricTrend trend,
    WeightUnit unit,
  ) {
    final latest = trend.latest;
    final heightM = profile.heightCm / 100.0;
    double? currentFfmi;
    if (latest != null && latest.leanBodyMassKg != null && heightM > 0) {
      currentFfmi = latest.leanBodyMassKg! / (heightM * heightM);
    }

    final weightDelta = trend.weightDeltaKg;
    final bfDelta = trend.bodyFatDeltaPercent;
    final smmDelta = trend.muscleMassDeltaKg;

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _KpiTile(
                icon: Icons.monitor_weight_outlined,
                label: 'Weight',
                value: latest != null
                    ? '${unit.formatWeight(latest.weightKg)} ${unit.label}'
                    : '--',
                delta: weightDelta != null
                    ? '${weightDelta >= 0 ? '+' : ''}${unit.formatWeight(weightDelta)} ${unit.label}'
                    : null,
                deltaPositive: weightDelta != null && weightDelta <= 0,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _KpiTile(
                icon: Icons.water_drop_outlined,
                label: 'Body Fat',
                value: latest?.bodyFatPercent != null
                    ? '${latest!.bodyFatPercent!.toStringAsFixed(1)}%'
                    : '--',
                delta: bfDelta != null
                    ? '${bfDelta >= 0 ? '+' : ''}${bfDelta.toStringAsFixed(1)}%'
                    : null,
                deltaPositive: bfDelta != null && bfDelta <= 0,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _KpiTile(
                icon: Icons.fitness_center_rounded,
                label: 'Muscle Mass',
                value: latest?.skeletalMuscleMassKg != null
                    ? '${unit.formatWeight(latest!.skeletalMuscleMassKg!)} ${unit.label}'
                    : '--',
                delta: smmDelta != null
                    ? '${smmDelta >= 0 ? '+' : ''}${unit.formatWeight(smmDelta)} ${unit.label}'
                    : null,
                deltaPositive: smmDelta != null && smmDelta >= 0,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _KpiTile(
                icon: Icons.analytics_outlined,
                label: 'FFMI',
                value: currentFfmi != null
                    ? currentFfmi.toStringAsFixed(1)
                    : targets.targetFfmi.toStringAsFixed(1),
                delta: currentFfmi != null
                    ? (currentFfmi >= targets.targetFfmi - 1.0
                        ? 'Optimal'
                        : 'Target ${targets.targetFfmi.toStringAsFixed(1)}')
                    : 'Target',
                deltaPositive: true,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBodyMetricsChartCard(
    List<BodyMetricEntry> metrics,
    PhysiqueTargets targets,
    WeightUnit unit,
  ) {
    final spots = <FlSpot>[];
    for (var i = 0; i < metrics.length; i++) {
      final m = metrics[i];
      double? y;
      switch (_selectedMetric) {
        case _BodyChartMetric.weight:
          y = unit.fromKg(m.weightKg);
        case _BodyChartMetric.bodyFat:
          y = m.bodyFatPercent;
        case _BodyChartMetric.smm:
          y = m.skeletalMuscleMassKg != null
              ? unit.fromKg(m.skeletalMuscleMassKg!)
              : null;
        case _BodyChartMetric.leanMass:
          y = m.leanBodyMassKg != null ? unit.fromKg(m.leanBodyMassKg!) : null;
      }
      if (y != null && y.isFinite) {
        spots.add(FlSpot(i.toDouble(), double.parse(y.toStringAsFixed(2))));
      }
    }

    double targetLineY;
    String goalSuffix;
    Color lineColor = IronIQPalette.of(context).inkPrimary;
    switch (_selectedMetric) {
      case _BodyChartMetric.weight:
        targetLineY = unit.fromKg(targets.targetWeightKg);
        goalSuffix = ' ${unit.label}';
        lineColor = IronIQPalette.of(context).inkPrimary;
      case _BodyChartMetric.bodyFat:
        targetLineY = targets.targetBodyFatPercent;
        goalSuffix = '%';
        lineColor = IronIQPalette.of(context).accentSignal;
      case _BodyChartMetric.smm:
        targetLineY = unit.fromKg(targets.targetSmmKg);
        goalSuffix = ' ${unit.label}';
        lineColor = IronIQPalette.of(context).semanticSuccess;
      case _BodyChartMetric.leanMass:
        targetLineY = unit.fromKg(targets.targetLeanMassKg);
        goalSuffix = ' ${unit.label}';
        lineColor = IronIQPalette.of(context).semanticInfo;
    }

    double minY = 0;
    double maxY = 100;
    double yInterval = 20;
    if (spots.isNotEmpty) {
      final allY = <double>[...spots.map((s) => s.y), targetLineY];
      final rawMin = allY.reduce(math.min) - 1.5;
      final rawMax = allY.reduce(math.max) + 1.5;
      yInterval = _niceYInterval(math.max(4.0, rawMax - rawMin));
      minY = (rawMin / yInterval).floorToDouble() * yInterval;
      maxY = (rawMax / yInterval).ceilToDouble() * yInterval;
      if (maxY - minY < yInterval * 2) {
        minY = math.max(0.0, minY - yInterval);
        maxY += yInterval;
      }
    }

    const metricSegments = [
      (metric: _BodyChartMetric.weight, label: 'Weight'),
      (metric: _BodyChartMetric.bodyFat, label: 'Body Fat'),
      (metric: _BodyChartMetric.smm, label: 'Muscle'),
      (metric: _BodyChartMetric.leanMass, label: 'Lean'),
    ];

    return Container(
      key: const Key('body-metrics-chart-card'),
      decoration: IronIQPalette.of(context).cardDecoration(),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.35,
            child: Row(
              children: [
                const Text('Trend', style: IronIQTheme.cardTitle),
                const SizedBox(width: 6),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: IronIQPalette.of(context).semanticSuccessTint,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Goal ${targetLineY.toStringAsFixed(1)}$goalSuffix',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IronIQTheme.tabularNumeric.copyWith(
                          fontSize: 11,
                          color: IronIQPalette.of(context).semanticSuccess,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                ..._TimeRange.values.map((r) {
                  final sel = _timeRange == r;
                  return Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(7),
                      onTap: () => setState(() => _timeRange = r),
                      child: Container(
                        constraints: const BoxConstraints(
                          minWidth: 36,
                          minHeight: 28,
                        ),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 7),
                        decoration: BoxDecoration(
                          color: sel
                              ? IronIQPalette.of(context).selectedPillBg
                              : IronIQPalette.of(context).surfaceSubtle,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          r.label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: sel
                                ? IronIQPalette.of(context).selectedPillFg
                                : IronIQPalette.of(context).inkSecondary,
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // 4 equal-width non-clipping metric tabs (Weight | Body Fat | Muscle | Lean)
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: IronIQPalette.of(context).surfaceSubtle,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: metricSegments.map((item) {
                final sel = _selectedMetric == item.metric;
                return Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => _selectedMetric = item.metric),
                    child: Container(
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: sel
                            ? IronIQPalette.of(context).surfaceCard
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: sel ? FontWeight.w600 : FontWeight.w500,
                          color: sel
                              ? IronIQPalette.of(context).inkPrimary
                              : IronIQPalette.of(context).inkSecondary,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 132,
            child: spots.isEmpty
                ? Center(
                    child: Text(
                      'Log measurements to see your trend line.',
                      style: IronIQTheme.bodySecondary.copyWith(color: IronIQPalette.of(context).inkSecondary),
                    ),
                  )
                : LineChart(
                    LineChartData(
                      minX: spots.length == 1 ? -0.5 : null,
                      maxX: spots.length == 1 ? 0.5 : null,
                      minY: minY,
                      maxY: maxY,
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: yInterval,
                        getDrawingHorizontalLine: (_) => FlLine(
                          color: IronIQPalette.of(context).borderHairline,
                          strokeWidth: 1,
                        ),
                      ),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        bottomTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 34,
                            interval: yInterval,
                            getTitlesWidget: (val, meta) {
                              final remainder = (val - minY) % yInterval;
                              if (remainder.abs() > 0.01 &&
                                  (yInterval - remainder).abs() > 0.01) {
                                return const SizedBox.shrink();
                              }
                              return Text(
                                val.round().toString(),
                                style: IronIQTheme.tabularNumeric.copyWith(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: IronIQPalette.of(context).inkMuted,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      borderData: FlBorderData(show: false),
                      extraLinesData: ExtraLinesData(
                        horizontalLines: [
                          HorizontalLine(
                            y: targetLineY,
                            color: IronIQPalette.of(context).semanticSuccess,
                            strokeWidth: 1.2,
                            dashArray: [5, 4],
                          ),
                        ],
                      ),
                      lineBarsData: [
                        LineChartBarData(
                          spots: spots,
                          isCurved: spots.length > 2,
                          preventCurveOverShooting: true,
                          color: lineColor,
                          barWidth: 2.2,
                          dotData: FlDotData(
                            show: true,
                            getDotPainter: (spot, percent, bar, idx) =>
                                FlDotCirclePainter(
                              radius: 3.0,
                              color: IronIQPalette.of(context).surfaceCard,
                              strokeWidth: 2.0,
                              strokeColor: lineColor,
                            ),
                          ),
                          belowBarData: BarAreaData(
                            show: true,
                            color: lineColor.withValues(alpha: 0.08),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildLiftProgressionCard(
    GymStore store,
    Map<String, int> sessionCounts,
    String activeLiftId,
    WeightUnit unit,
    DateTime now,
  ) {
    final p = IronIQPalette.of(context);
    final selectedExercise = store.exerciseById(activeLiftId);
    final allHistory = store.historyForExercise(activeLiftId).reversed.toList();
    final filteredHistory = filterSessionsByTimeRange(
      allHistory,
      _liftTimeRange,
      now: now,
    );

    final chartPoints = buildLiftProgressionSeries(
      filteredHistory,
      activeLiftId,
      metric: _liftMetric,
      convertKg: unit.fromKg,
    );

    final spots = <FlSpot>[
      for (var i = 0; i < chartPoints.length; i++)
        FlSpot(i.toDouble(), chartPoints[i].valueDisplay),
    ];

    final multiYear = chartPoints.length >= 2 &&
        chartPoints.last.date.year != chartPoints.first.date.year &&
        chartPoints.last.date.difference(chartPoints.first.date).inDays > 365;
    final maxAxisLabels = MediaQuery.sizeOf(context).width < 380 ? 3 : 4;
    final visibleXIndices = selectChartAxisIndices(
      chartPoints.length,
      maxLabels: maxAxisLabels,
    );

    double liftMinY = 0;
    double liftMaxY = 100;
    double liftInterval = 20;
    if (spots.isNotEmpty) {
      final ys = spots.map((s) => s.y);
      final minVal = ys.reduce(math.min);
      final maxVal = ys.reduce(math.max);
      final span = maxVal - minVal;
      final pad = math.max(
        4.0,
        span > 0 ? span * 0.12 : math.max(4.0, maxVal * 0.12),
      );
      final rawMin = math.max(0.0, minVal - pad);
      final rawMax = maxVal + pad;
      liftInterval = _niceYInterval(math.max(4.0, rawMax - rawMin));
      liftMinY =
          math.max(0.0, (rawMin / liftInterval).floorToDouble() * liftInterval);
      liftMaxY = (rawMax / liftInterval).ceilToDouble() * liftInterval;
      if (liftMaxY - liftMinY < liftInterval * 2) {
        liftMinY = math.max(0.0, liftMinY - liftInterval);
        liftMaxY += liftInterval;
      }
    }

    final emptyMessage = _liftTimeRange == LiftTimeRange.all
        ? 'Complete working sets to chart progression.'
        : 'No sessions in the last ${_liftTimeRange.label}';

    String formatNum(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 1);

    return Container(
      key: const Key('lift-progression-card'),
      decoration: p.cardDecoration(),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              p.iconBadge(
                Icons.show_chart_rounded,
                size: 36,
                iconSize: 18,
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Lift Progression',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IronIQTheme.cardTitle,
                ),
              ),
              if (chartPoints.isNotEmpty)
                Text(
                  '${chartPoints.length} ${chartPoints.length == 1 ? 'session' : 'sessions'}',
                  style: IronIQTheme.bodySecondary.copyWith(
                    fontSize: 12,
                    color: p.inkMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),

          // Tappable FuzzySearch Exercise Picker Button
          Material(
            color: Colors.transparent,
            child: InkWell(
              key: const Key('lift-progression-picker-btn'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => _showLiftPickerSheet(
                context,
                store,
                sessionCounts,
                activeLiftId,
              ),
              child: Container(
                constraints: const BoxConstraints(minHeight: 46),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.borderHairline, width: 1.0),
                ),
                child: Row(
                  children: [
                    if (selectedExercise != null) ...[
                      p.equipmentBadge(
                        selectedExercise.equipment,
                        size: 28,
                        radius: 8,
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Text(
                        selectedExercise?.name ?? activeLiftId,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: p.inkPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: p.inkSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // 3-pill Metric Selector (Total Load, Est. 1RM, Top Weight)
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: p.surfaceSubtle,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: LiftChartMetric.values.map((metric) {
                final selected = _liftMetric == metric;
                return Expanded(
                  child: InkWell(
                    key: Key(metric.keyName),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => _liftMetric = metric),
                    child: Container(
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected
                            ? p.selectedPillBg
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        metric.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: selected ? p.selectedPillFg : p.inkSecondary,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),

          // Compact 5-pill Time Range Selector (1M, 3M, 6M, 1Y, All)
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: p.surfaceSubtle,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: LiftTimeRange.values.map((range) {
                final selected = _liftTimeRange == range;
                return Expanded(
                  child: InkWell(
                    key: Key(range.keyName),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => _liftTimeRange = range),
                    child: Container(
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected
                            ? p.selectedPillBg
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        range.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: selected ? p.selectedPillFg : p.inkSecondary,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 14),

          SizedBox(
            height: 185,
            child: spots.isEmpty
                ? Center(
                    child: Text(
                      emptyMessage,
                      key: const Key('lift-chart-empty-state'),
                      textAlign: TextAlign.center,
                      style: IronIQTheme.bodySecondary.copyWith(
                        color: p.inkSecondary,
                      ),
                    ),
                  )
                : LineChart(
                    LineChartData(
                      minX: spots.length == 1 ? -0.5 : 0,
                      maxX: spots.length == 1
                          ? 0.5
                          : (spots.length - 1).toDouble(),
                      minY: liftMinY,
                      maxY: liftMaxY,
                      lineTouchData: LineTouchData(
                        handleBuiltInTouches: true,
                        touchTooltipData: LineTouchTooltipData(
                          getTooltipColor: (_) => p.darkPill,
                          tooltipBorderRadius: BorderRadius.circular(8),
                          getTooltipItems: (touchedSpots) {
                            return touchedSpots.map((spot) {
                              final idx = spot.x.round();
                              final pt = (idx >= 0 && idx < chartPoints.length)
                                  ? chartPoints[idx]
                                  : null;
                              final dateLabel = pt != null
                                  ? formatLiftTooltipDate(pt.date)
                                  : '';
                              final headline = switch (_liftMetric) {
                                LiftChartMetric.totalLoad =>
                                  '${formatNum(spot.y)} ${unit.label} load\n',
                                LiftChartMetric.totalReps =>
                                  '${spot.y.round()} ${spot.y.round() == 1 ? 'rep' : 'reps'}\n',
                                LiftChartMetric.topWeight => pt != null
                                    ? '${formatNum(pt.topWeightDisplay)} ${unit.label} × ${pt.topSetReps}\n'
                                    : '${formatNum(spot.y)} ${unit.label}\n',
                                LiftChartMetric.estimated1Rm =>
                                  '${formatNum(spot.y)} ${unit.label} e1RM\n',
                              };
                              final detail = pt != null
                                  ? (_liftMetric == LiftChartMetric.topWeight
                                      ? 'Total: ${formatNum(pt.totalLoadDisplay)} ${unit.label} · $dateLabel'
                                      : 'Top: ${formatNum(pt.topWeightDisplay)} × ${pt.topSetReps} · $dateLabel')
                                  : dateLabel;
                              return LineTooltipItem(
                                headline,
                                IronIQTheme.tabularNumeric.copyWith(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.darkPillInk,
                                ),
                                children: [
                                  TextSpan(
                                    text: detail,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                      color: p.darkPillInk.withValues(
                                        alpha: 0.78,
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            }).toList();
                          },
                        ),
                      ),
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: liftInterval,
                        getDrawingHorizontalLine: (_) => FlLine(
                          color: p.borderHairline,
                          strokeWidth: 1,
                        ),
                      ),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 26,
                            interval: 1,
                            getTitlesWidget: (val, meta) {
                              if ((val - val.roundToDouble()).abs() > 0.01) {
                                return const SizedBox.shrink();
                              }
                              final idx = val.round();
                              if (idx < 0 ||
                                  idx >= chartPoints.length ||
                                  !visibleXIndices.contains(idx)) {
                                return const SizedBox.shrink();
                              }
                              return SideTitleWidget(
                                meta: meta,
                                space: 6,
                                fitInside: SideTitleFitInsideData.fromTitleMeta(
                                  meta,
                                ),
                                child: Text(
                                  formatLiftAxisDate(
                                    chartPoints[idx].date,
                                    multiYear: multiYear,
                                  ),
                                  maxLines: 1,
                                  style: IronIQTheme.tabularNumeric.copyWith(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w500,
                                    color: p.inkMuted,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 44,
                            interval: liftInterval,
                            getTitlesWidget: (val, meta) {
                              final remainder = (val - liftMinY) % liftInterval;
                              if (remainder.abs() > 0.01 &&
                                  (liftInterval - remainder).abs() > 0.01) {
                                return const SizedBox.shrink();
                              }
                              return Text(
                                formatCompactLoadLabel(val),
                                maxLines: 1,
                                style: IronIQTheme.tabularNumeric.copyWith(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: p.inkMuted,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      borderData: FlBorderData(show: false),
                      lineBarsData: [
                        LineChartBarData(
                          spots: spots,
                          isCurved: spots.length > 2,
                          preventCurveOverShooting: true,
                          color: p.accentSignal,
                          barWidth: 2.2,
                          dotData: FlDotData(
                            show: true,
                            getDotPainter: (spot, percent, bar, idx) =>
                                FlDotCirclePainter(
                              radius: 3.2,
                              color: p.surfaceCard,
                              strokeWidth: 2.0,
                              strokeColor: p.accentSignal,
                            ),
                          ),
                          belowBarData: BarAreaData(
                            show: true,
                            color: p.accentSignal.withValues(alpha: 0.08),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  double _niceYInterval(double span) {
    final raw = span / 4.0;
    const steps = [1.0, 2.0, 5.0, 10.0, 15.0, 20.0, 25.0, 50.0, 100.0];
    for (final s in steps) {
      if (raw <= s) return s;
    }
    return (raw / 50.0).ceilToDouble() * 50.0;
  }
}

class _CompactGoalDiffCell extends StatelessWidget {
  const _CompactGoalDiffCell({
    required this.label,
    required this.current,
    required this.target,
  });

  final String label;
  final String current;
  final String target;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
              color: IronIQPalette.of(context).inkMuted,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  current,
                  style: IronIQTheme.tabularNumeric.copyWith(
                    fontSize: 12,
                    color: IronIQPalette.of(context).inkSecondary,
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 3),
                  child: Icon(
                    Icons.arrow_forward_rounded,
                    size: 11,
                    color: IronIQPalette.of(context).inkMuted,
                  ),
                ),
                Text(
                  target,
                  style: IronIQTheme.tabularNumeric.copyWith(
                    fontSize: 12,
                    color: IronIQPalette.of(context).inkPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.delta,
    required this.deltaPositive,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? delta;
  final bool deltaPositive;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
      decoration: IronIQPalette.of(context).cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: IronIQPalette.of(context).inkSecondary,
                  ),
                ),
              ),
              Icon(icon, size: 15, color: IronIQPalette.of(context).inkMuted),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: IronIQTheme.tabularNumeric.copyWith(
              fontSize: 22,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            delta ?? '—',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: IronIQTheme.tabularNumeric.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: delta == null
                  ? IronIQPalette.of(context).inkMuted
                  : (deltaPositive
                      ? IronIQPalette.of(context).semanticSuccess
                      : IronIQPalette.of(context).semanticDanger),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileEditorSheet extends StatefulWidget {
  const _ProfileEditorSheet({required this.store, this.initialPreset});

  final GymStore store;
  final PhysiqueGoalPreset? initialPreset;

  @override
  State<_ProfileEditorSheet> createState() => _ProfileEditorSheetState();
}

class _ProfileEditorSheetState extends State<_ProfileEditorSheet> {
  late final TextEditingController _ageCtrl;
  late final TextEditingController _heightCtrl;
  late final TextEditingController _customWeightCtrl;
  late final TextEditingController _customBfCtrl;
  late final TextEditingController _customSmmCtrl;
  late BiologicalSex _sex;
  late EthnicGroup _ethnicity;
  late PhysiqueGoalPreset _preset;
  String? _error;

  @override
  void initState() {
    super.initState();
    final p = widget.store.userProfile;
    final unit = widget.store.weightUnit;
    _ageCtrl = TextEditingController(text: p.age.toString());
    _heightCtrl = TextEditingController(text: p.heightCm.toStringAsFixed(0));
    _customWeightCtrl = TextEditingController(
      text: p.customTargetWeightKg != null
          ? unit.formatWeight(p.customTargetWeightKg!)
          : '',
    );
    _customBfCtrl = TextEditingController(
      text: p.customTargetBodyFatPercent?.toStringAsFixed(1) ?? '',
    );
    _customSmmCtrl = TextEditingController(
      text: p.customTargetSmmKg != null
          ? unit.formatWeight(p.customTargetSmmKg!)
          : '',
    );
    _sex = p.sex;
    _ethnicity = p.ethnicity;
    _preset = widget.initialPreset ?? p.goalPreset;
  }

  @override
  void dispose() {
    _ageCtrl.dispose();
    _heightCtrl.dispose();
    _customWeightCtrl.dispose();
    _customBfCtrl.dispose();
    _customSmmCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final unit = widget.store.weightUnit;
    final age = int.tryParse(_ageCtrl.text.trim());
    if (age == null || age < 16 || age > 95) {
      setState(() => _error = 'Age must be between 16 and 95 years.');
      return;
    }
    final height = double.tryParse(_heightCtrl.text.trim());
    if (height == null || !height.isFinite || height < 120.0 || height > 230.0) {
      setState(() => _error = 'Height must be between 120 and 230 cm.');
      return;
    }

    double? cwKg;
    double? cbf;
    double? csmmKg;

    if (_preset == PhysiqueGoalPreset.custom) {
      final wText = _customWeightCtrl.text.trim();
      if (wText.isNotEmpty) {
        final parsed = double.tryParse(wText);
        if (parsed == null || !parsed.isFinite) {
          setState(() => _error = 'Enter a valid target weight.');
          return;
        }
        final kg = unit.toKg(parsed);
        if (kg < 30.0 || kg > 250.0) {
          setState(
            () => _error = 'Target weight must be between 30 and 250 kg.',
          );
          return;
        }
        cwKg = kg;
      }

      final bfText = _customBfCtrl.text.trim();
      if (bfText.isNotEmpty) {
        final parsed = double.tryParse(bfText);
        if (parsed == null ||
            !parsed.isFinite ||
            parsed < 4.0 ||
            parsed > 50.0) {
          setState(
            () => _error = 'Target body fat must be between 4% and 50%.',
          );
          return;
        }
        cbf = parsed;
      }

      final smmText = _customSmmCtrl.text.trim();
      if (smmText.isNotEmpty) {
        final parsed = double.tryParse(smmText);
        if (parsed == null || !parsed.isFinite) {
          setState(() => _error = 'Enter a valid target skeletal muscle mass.');
          return;
        }
        final kg = unit.toKg(parsed);
        if (kg < 10.0 || kg > 100.0) {
          setState(() => _error = 'Target SMM must be between 10 and 100 kg.');
          return;
        }
        if (cwKg != null && kg > cwKg * 0.75) {
          setState(
            () => _error = 'Target SMM cannot exceed 75% of target body weight.',
          );
          return;
        }
        csmmKg = kg;
      }
    }

    final next = widget.store.userProfile.copyWith(
      age: age,
      sex: _sex,
      ethnicity: _ethnicity,
      heightCm: height,
      goalPreset: _preset,
      customTargetWeightKg: cwKg,
      clearCustomWeight: _preset != PhysiqueGoalPreset.custom || cwKg == null,
      customTargetBodyFatPercent: cbf,
      clearCustomBodyFat: _preset != PhysiqueGoalPreset.custom || cbf == null,
      customTargetSmmKg: csmmKg,
      clearCustomSmm: _preset != PhysiqueGoalPreset.custom || csmmKg == null,
    );
    await widget.store.updateUserProfile(next);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final unit = widget.store.weightUnit;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: IronIQPalette.of(context).borderStrong,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Physique Profile & Goal',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: IronIQPalette.of(context).inkPrimary,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('profile-age-input'),
                    controller: _ageCtrl,
                    keyboardType: TextInputType.number,
                    style: IronIQTheme.tabularNumeric.copyWith(fontSize: 17),
                    decoration: const InputDecoration(labelText: 'Age (years)'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const Key('profile-height-input'),
                    controller: _heightCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: IronIQTheme.tabularNumeric.copyWith(fontSize: 17),
                    decoration: const InputDecoration(labelText: 'Height (cm)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<BiologicalSex>(
              key: const Key('profile-sex-dropdown'),
              initialValue: _sex,
              decoration: const InputDecoration(labelText: 'Biological Sex'),
              items: BiologicalSex.values
                  .map((s) => DropdownMenuItem(value: s, child: Text(s.label)))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _sex = v);
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<EthnicGroup>(
              key: const Key('profile-ethnicity-dropdown'),
              initialValue: _ethnicity,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Ethnic Group (WHO BMI/BF% calibration)',
              ),
              items: EthnicGroup.values
                  .map(
                    (e) => DropdownMenuItem(
                      value: e,
                      child: Text(e.label, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _ethnicity = v);
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<PhysiqueGoalPreset>(
              key: const Key('profile-goal-dropdown'),
              initialValue: _preset,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Goal Preset'),
              items: PhysiqueGoalPreset.values
                  .map(
                    (g) => DropdownMenuItem(
                      value: g,
                      child: Text(g.label, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _preset = v);
              },
            ),
            if (_preset == PhysiqueGoalPreset.custom) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('profile-custom-weight-input'),
                      controller: _customWeightCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: IronIQTheme.tabularNumeric.copyWith(fontSize: 15),
                      decoration: InputDecoration(
                        labelText: 'Target (${unit.label})',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const Key('profile-custom-bf-input'),
                      controller: _customBfCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: IronIQTheme.tabularNumeric.copyWith(fontSize: 15),
                      decoration: const InputDecoration(
                        labelText: 'Target BF%',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const Key('profile-custom-smm-input'),
                      controller: _customSmmCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: IronIQTheme.tabularNumeric.copyWith(fontSize: 15),
                      decoration: InputDecoration(
                        labelText: 'SMM (${unit.label})',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                key: const Key('profile-editor-error'),
                style: TextStyle(
                  fontSize: 13.5,
                  color: IronIQPalette.of(context).semanticDanger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('save-profile-btn'),
                onPressed: _save,
                child: Semantics(
                  label: 'Save physique profile',
                  excludeSemantics: true,
                  child: const Text('Update Targets'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}



class _LiftProgressionPickerSheet extends StatefulWidget {
  const _LiftProgressionPickerSheet({
    required this.exercises,
    required this.sessionCounts,
    required this.selectedExerciseId,
  });

  final List<Exercise> exercises;
  final Map<String, int> sessionCounts;
  final String selectedExerciseId;

  @override
  State<_LiftProgressionPickerSheet> createState() =>
      _LiftProgressionPickerSheetState();
}

class _LiftProgressionPickerSheetState
    extends State<_LiftProgressionPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<({Exercise exercise, FuzzyMatchResult? match, int sessions})>
      _filteredItems() {
    final trimmed = _query.trim();
    if (trimmed.isEmpty) {
      final list = widget.exercises
          .map(
            (ex) => (
              exercise: ex,
              match: null as FuzzyMatchResult?,
              sessions: widget.sessionCounts[ex.id] ?? 0,
            ),
          )
          .toList()
        ..sort((a, b) {
          final aHas = a.sessions > 0 ? 1 : 0;
          final bHas = b.sessions > 0 ? 1 : 0;
          if (aHas != bHas) return bHas.compareTo(aHas);
          if (a.sessions != b.sessions) return b.sessions.compareTo(a.sessions);
          return a.exercise.name.compareTo(b.exercise.name);
        });
      return list;
    }

    final scored = <({
      Exercise exercise,
      FuzzyMatchResult? match,
      int sessions,
      double rankScore,
    })>[];
    for (final ex in widget.exercises) {
      final nameMatch = FuzzySearch.match(trimmed, ex.name);
      final metaMatch = nameMatch == null
          ? FuzzySearch.match(
              trimmed,
              '${ex.primaryMuscle.label} ${ex.equipment.label}',
            )
          : null;
      final bestMatch = nameMatch ?? metaMatch;
      if (bestMatch == null) continue;
      final sessions = widget.sessionCounts[ex.id] ?? 0;
      final baseScore = nameMatch != null ? bestMatch.score : bestMatch.score * 0.5;
      scored.add((
        exercise: ex,
        match: nameMatch,
        sessions: sessions,
        rankScore: baseScore + (sessions > 0 ? 15.0 : 0.0),
      ));
    }
    scored.sort((a, b) {
      final cmp = b.rankScore.compareTo(a.rankScore);
      if (cmp != 0) return cmp;
      if (a.sessions != b.sessions) return b.sessions.compareTo(a.sessions);
      return a.exercise.name.compareTo(b.exercise.name);
    });
    return scored
        .map((e) => (
              exercise: e.exercise,
              match: e.match,
              sessions: e.sessions,
            ))
        .toList();
  }

  Widget _buildHighlightedTitle(
    BuildContext context,
    String title,
    FuzzyMatchResult? match,
  ) {
    final p = IronIQPalette.of(context);
    final baseStyle = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      color: p.inkPrimary,
    );
    if (match == null || match.matchedIndices.isEmpty) {
      return Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }
    final spans = <TextSpan>[];
    int i = 0;
    while (i < title.length) {
      final isHit = match.matchedIndices.contains(i);
      int j = i + 1;
      while (j < title.length && match.matchedIndices.contains(j) == isHit) {
        j++;
      }
      spans.add(
        TextSpan(
          text: title.substring(i, j),
          style: isHit
              ? baseStyle.copyWith(
                  color: p.accentSignal,
                  backgroundColor: p.accentSignalTint,
                  fontWeight: FontWeight.w700,
                )
              : baseStyle,
        ),
      );
      i = j;
    }
    return Text.rich(
      TextSpan(children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);
    final items = _filteredItems();
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;
    final sheetHeight = math.min(
      MediaQuery.sizeOf(context).height * 0.78,
      620.0,
    );

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: viewInsets),
        child: Container(
          height: sheetHeight,
          decoration: BoxDecoration(
            color: p.bgCanvas,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: p.borderStrong,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Select Lift',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w600,
                        color: p.inkPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close lift picker',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: p.inkSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('lift-picker-search-input'),
                controller: _searchCtrl,
                style: const TextStyle(fontSize: 15),
                decoration: InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded, color: p.inkMuted),
                  hintText: 'Fuzzy search lifts (e.g. "inc db", "lg prs")...',
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close_rounded, size: 20),
                        )
                      : null,
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: items.isEmpty
                    ? Center(
                        child: Text(
                          'No matching exercises found.',
                          style: IronIQTheme.bodySecondary
                              .copyWith(color: p.inkSecondary),
                        ),
                      )
                    : ListView.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (ctx, idx) {
                          final item = items[idx];
                          final ex = item.exercise;
                          final isSelected = ex.id == widget.selectedExerciseId;
                          return Container(
                            decoration: p.cardDecoration(
                              borderColor: isSelected
                                  ? p.accentSignal
                                  : p.borderHairline,
                              radius: 14,
                            ),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                key: Key('lift-picker-option-${ex.id}'),
                                borderRadius: BorderRadius.circular(14),
                                onTap: () => Navigator.of(context).pop(ex.id),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      p.equipmentBadge(ex.equipment, size: 36),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            _buildHighlightedTitle(
                                              ctx,
                                              ex.name,
                                              item.match,
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${ex.primaryMuscle.label} · ${ex.equipment.label}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: IronIQTheme.bodySecondary
                                                  .copyWith(
                                                fontSize: 12.5,
                                                color: p.inkSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      if (item.sessions > 0)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isSelected
                                                ? p.accentSignalTint
                                                : p.surfaceSubtle,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            '${item.sessions} ${item.sessions == 1 ? 'session' : 'sessions'}',
                                            style: IronIQTheme.tabularNumeric
                                                .copyWith(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              color: isSelected
                                                  ? p.accentSignal
                                                  : p.inkSecondary,
                                            ),
                                          ),
                                        ),
                                      if (isSelected) ...[
                                        const SizedBox(width: 6),
                                        Icon(
                                          Icons.check_circle_rounded,
                                          size: 18,
                                          color: p.accentSignal,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CalorieKpiCell extends StatelessWidget {
  const _CalorieKpiCell({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final labelText = Text(
      label,
      maxLines: textScale <= 1.35 ? 1 : 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
        color: p.inkMuted,
      ),
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: p.surfaceCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.borderHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (textScale <= 1.35)
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: labelText,
            )
          else
            labelText,
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: IronIQTheme.tabularNumeric.copyWith(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: p.inkPrimary,
            ),
          ),
        ],
      ),
    );
  }
}


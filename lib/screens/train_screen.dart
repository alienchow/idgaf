import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/hypertrophy_science_engine.dart';
import '../engine/routine_evolution_engine.dart';
import '../models/models.dart';
import '../state/gym_store.dart';
import '../storage/app_storage.dart';
import '../theme/ironiq_theme.dart';
import '../widgets/active_exercise_card.dart';
import '../widgets/cardio_timer_card.dart';
import '../widgets/qr_body_scanner_sheet.dart';
import '../widgets/rest_timer_bar.dart';
import '../widgets/store_scope.dart';
import '../widgets/workout_drag_reorder.dart';

/// Primary IDGAF Central Dashboard (idle) & Active Workout screen in Storyboard A
/// (Braun Paper Ledger) aesthetic: warm matte stone canvas, flat `#FFFFFF`
/// hairline cards, minimalist vector icon badges, and Flighty dark rest pill.
class TrainScreen extends StatefulWidget {
  const TrainScreen({
    super.key,
    this.onNavigateToTab,
    this.clock,
  });

  final ValueChanged<int>? onNavigateToTab;
  final DateTime Function()? clock;

  @override
  State<TrainScreen> createState() => _TrainScreenState();
}

class _TrainScreenState extends State<TrainScreen> with WidgetsBindingObserver {
  final ScrollController _activeWorkoutScrollCtrl = ScrollController();
  String? _activeRestExerciseId;
  int _restRemainingSeconds = 0;
  int _restTotalSeconds = 90;
  int _restBaseSeconds = 0;
  DateTime? _restStartedAt;
  bool _restRunning = false;
  Timer? _clockTicker;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  bool _syncRestTimerFromClock() {
    if (!_restRunning || _activeRestExerciseId == null || _restStartedAt == null) {
      return false;
    }
    final now = _now();
    final rawDelta = now.difference(_restStartedAt!).inSeconds;
    final alreadyElapsed = _restBaseSeconds - _restRemainingSeconds;
    if (rawDelta < alreadyElapsed) {
      _restBaseSeconds = _restRemainingSeconds;
      _restStartedAt = now;
      return false;
    }
    final next = (_restBaseSeconds - rawDelta).clamp(0, 600);
    if (next != _restRemainingSeconds || next == 0) {
      _restRemainingSeconds = next;
      if (next == 0) {
        _restRunning = false;
        _restStartedAt = null;
        _restBaseSeconds = 0;
      }
      return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clockTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final changed = _syncRestTimerFromClock();
      final store = context.mounted ? GymStoreScope.read(context) : null;
      if (changed || store?.activeSession != null) {
        setState(() {});
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _syncRestTimerFromClock();
      setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clockTicker?.cancel();
    _activeWorkoutScrollCtrl.dispose();
    super.dispose();
  }

  void _startRestForExercise(String exerciseId, int restSeconds) {
    final total = restSeconds.clamp(15, 600);
    setState(() {
      _activeRestExerciseId = exerciseId;
      _restTotalSeconds = total;
      _restBaseSeconds = total;
      _restRemainingSeconds = total;
      _restStartedAt = _now();
      _restRunning = true;
    });
  }

  void _resetRestForExercise(String exerciseId, int restSeconds) {
    final total = restSeconds.clamp(15, 600);
    setState(() {
      _activeRestExerciseId = exerciseId;
      _restTotalSeconds = total;
      _restBaseSeconds = total;
      _restRemainingSeconds = total;
      _restStartedAt = null;
      _restRunning = false;
    });
  }

  void _toggleRestPause() {
    setState(() {
      if (_restRunning) {
        _syncRestTimerFromClock();
        _restRunning = false;
        _restBaseSeconds = _restRemainingSeconds;
        _restStartedAt = null;
      } else if (_restRemainingSeconds > 0) {
        _restBaseSeconds = _restRemainingSeconds;
        _restStartedAt = _now();
        _restRunning = true;
      }
    });
  }

  void _adjustRestSeconds(int delta) {
    setState(() {
      if (_restRunning) {
        _syncRestTimerFromClock();
      }
      final next = (_restRemainingSeconds + delta).clamp(0, 600);
      _restRemainingSeconds = next;
      _restBaseSeconds = next;
      if (next > _restTotalSeconds) {
        _restTotalSeconds = next;
      }
      if (next == 0) {
        _restRunning = false;
        _restStartedAt = null;
      } else if (_restRunning) {
        _restStartedAt = _now();
      }
    });
  }

  void _selectRestPreset(int sec) {
    final total = sec.clamp(15, 600);
    setState(() {
      _restTotalSeconds = total;
      _restBaseSeconds = total;
      _restRemainingSeconds = total;
      _restStartedAt = _now();
      _restRunning = true;
    });
  }

  void _dismissRestTimer() {
    setState(() {
      _activeRestExerciseId = null;
      _restRunning = false;
      _restRemainingSeconds = 0;
      _restBaseSeconds = 0;
      _restStartedAt = null;
    });
  }

  String _formatElapsed(DateTime startedAt) {
    final secs = math.max(0, _now().difference(startedAt).inSeconds).clamp(0, 86400);
    final h = secs ~/ 3600;
    final m = ((secs % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (secs % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  Future<void> _showRoutineSwitcher(BuildContext context, GymStore store) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.65,
          minChildSize: 0.45,
          maxChildSize: 0.90,
          builder: (ctx, scrollCtrl) {
            return Container(
              decoration: BoxDecoration(
                color: IronIQPalette.of(context).bgCanvas,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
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
                    'Switch Active Routine',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: IronIQPalette.of(context).inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Exercise history & AI progression stay unified across every gym.',
                    style: IronIQTheme.bodySecondary.copyWith(color: IronIQPalette.of(context).inkSecondary),
                  ),
                  const SizedBox(height: 16),
                  ...store.routines.map((routine) {
                    final selected = routine.id == store.activeRoutineId;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: InkWell(
                        key: Key('routine-switch-item-${routine.id}'),
                        borderRadius: BorderRadius.circular(16),
                        onTap: () async {
                          await store.switchRoutine(routine.id);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: IronIQPalette.of(context).cardDecoration(
                            borderColor: selected
                                ? IronIQPalette.of(context).accentSignal
                                : IronIQPalette.of(context).borderHairline,
                          ),
                          child: Row(
                            children: [
                              IronIQPalette.of(context).iconBadge(
                                IronIQTheme.environmentIcon(
                                  routine.environment,
                                ),
                                size: 40,
                                iconSize: 20,
                                backgroundColor: selected
                                    ? IronIQPalette.of(context).accentSignalTint
                                    : IronIQPalette.of(context).iconContainer,
                                iconColor: selected
                                    ? IronIQPalette.of(context).accentSignal
                                    : IronIQPalette.of(context).inkPrimary,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      routine.name,
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                        color: IronIQPalette.of(context).inkPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${routine.environment.label} · ${routine.days.length} days',
                                      style: IronIQTheme.bodySecondary.copyWith(color: IronIQPalette.of(context).inkSecondary),
                                    ),
                                  ],
                                ),
                              ),
                              if (selected)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: IronIQPalette.of(context).semanticSuccessTint,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    'Active',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: IronIQPalette.of(context).semanticSuccess,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showTrainingPhaseDialog(BuildContext context, GymStore store) {
    final presets = [
      'Cut Phase',
      'Lean Bulk',
      'Recomp',
      'Strength Block',
      'Maintenance',
    ];
    final customCtrl = TextEditingController(text: store.trainingPhase);

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            16,
            20,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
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
                'Training Phase',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: IronIQPalette.of(context).inkPrimary,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: presets.map((p) {
                  return ChoiceChip(
                    label: Text(p),
                    selected: store.trainingPhase == p,
                    onSelected: (_) async {
                      await store.setTrainingPhase(p);
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: customCtrl,
                style: const TextStyle(fontSize: 15.5),
                decoration: const InputDecoration(
                  labelText: 'Custom Phase Name',
                  hintText: 'e.g. Hypertrophy Mesocycle 2',
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () async {
                    final v = customCtrl.text.trim();
                    if (v.isNotEmpty) {
                      await store.setTrainingPhase(v);
                    }
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                  child: const Text('Save Phase'),
                ),
              ),
            ],
          ),
        );
      },
    ).whenComplete(customCtrl.dispose);
  }

  Future<void> _showAddExerciseSheet(BuildContext context, GymStore store) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _AddExerciseSheet(store: store),
    );
  }

  Future<void> _confirmDiscardWorkout(
    BuildContext context,
    GymStore store,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard active workout?'),
        content: const Text(
          'Your in-progress sets and timers for this session will be removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep Training'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: IronIQPalette.of(context).semanticDanger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      _dismissRestTimer();
      await store.cancelActiveWorkout();
    }
  }

  Future<void> _finishWorkout(BuildContext context, GymStore store) async {
    final completed = await store.finishActiveWorkout();
    if (!mounted || completed == null) return;
    _dismissRestTimer();
    if (!context.mounted) return;
    final unit = store.weightUnit;
    final volFormatted = unit.fromKg(completed.totalVolumeKg).toStringAsFixed(0);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Saved ${completed.dayName} · ${completed.completedSetCount} sets · $volFormatted ${unit.label} volume',
        ),
      ),
    );
  }

  TrainingDayTemplate? _computeSuggestedDay(GymStore store, Routine routine) {
    if (routine.days.isEmpty) return null;
    for (final session in store.sessions.reversed) {
      final idx = routine.days.indexWhere((d) => d.id == session.trainingDayId);
      if (idx != -1) {
        return routine.days[(idx + 1) % routine.days.length];
      }
    }
    return routine.days.first;
  }

  @override
  Widget build(BuildContext context) {
    final store = GymStoreScope.of(context);
    final active = store.activeSession;

    if (active != null) {
      return _buildActiveWorkoutView(context, store, active);
    }
    return _buildIdleHomeView(context, store);
  }

  Widget _buildIdleHomeView(BuildContext context, GymStore store) {
    final routine = store.activeRoutine;
    final suggestedDay = _computeSuggestedDay(store, routine);
    final unit = store.weightUnit;
    final profile = store.userProfile;
    final targets = store.physiqueTargets;
    final trend = store.bodyMetricTrend;
    final latestMetric = trend.latest;

    // Weekly volume & sessions count (last 7 days)
    final now = DateTime.now();
    final weekCutoff = now.subtract(const Duration(days: 7));
    final weekSessions = store.sessions
        .where((s) => s.startedAt.isAfter(weekCutoff))
        .toList();
    final weeklyVolumeKg = weekSessions.fold<double>(
      0.0,
      (sum, s) => sum + s.totalVolumeKg,
    );
    final weeklyGoal = routine.days.isNotEmpty ? routine.days.length : 4;
    final sessionProgress = (weekSessions.length / weeklyGoal).clamp(0.08, 1.0);
    final pendingProposals = store.pendingInboxCount;

    String formatVolume(double kg) {
      final v = unit.fromKg(kg);
      if (v >= 1000) {
        return '${(v / 1000).toStringAsFixed(1)}k ${unit.label}';
      }
      return '${v.round()} ${unit.label}';
    }

    // Combined Recent Activity Ledger (workouts + body scans, Apple Card style)
    final activities = <({
      DateTime date,
      String title,
      String subtitle,
      String trailing,
      String? trailingSub,
      IconData icon,
      Color badgeBg,
      Color badgeFg,
    })>[];

    for (final s in store.sessions.reversed.take(3)) {
      final d = s.startedAt;
      final dateStr =
          '${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
      activities.add((
        date: s.startedAt,
        title: s.dayName,
        subtitle: '$dateStr · ${s.completedSetCount} sets completed',
        trailing: formatVolume(s.totalVolumeKg),
        trailingSub: 'Volume',
        icon: Icons.fitness_center_rounded,
        badgeBg: IronIQPalette.of(context).semanticSuccessTint,
        badgeFg: IronIQPalette.of(context).semanticSuccess,
      ));
    }
    for (final m in store.bodyMetrics.reversed.take(2)) {
      final d = m.recordedAt;
      final dateStr =
          '${d.month.toString().padLeft(2, '0')}/${d.day.toString().padLeft(2, '0')}';
      activities.add((
        date: m.recordedAt,
        title: m.sourceDevice ?? 'Body Check-In',
        subtitle:
            '$dateStr${m.bodyFatPercent != null ? ' · ${m.bodyFatPercent!.toStringAsFixed(1)}% BF' : ''}',
        trailing: '${unit.formatWeight(m.weightKg)} ${unit.label}',
        trailingSub: m.skeletalMuscleMassKg != null
            ? '${unit.formatWeight(m.skeletalMuscleMassKg!)} SMM'
            : null,
        icon: Icons.qr_code_2_rounded,
        badgeBg: IronIQPalette.of(context).iconContainer,
        badgeFg: IronIQPalette.of(context).inkPrimary,
      ));
    }
    activities.sort((a, b) => b.date.compareTo(a.date));
    final topActivities = activities.take(4).toList();

    return SafeArea(
      top: false,
      bottom: false,
      child: Column(
        children: [
          // Compact Context Bar: Training Phase dropdown + Active Routine Switcher Pill
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => _showTrainingPhaseDialog(context, store),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 40),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 6,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: IronIQPalette.of(context).accentSignal,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  store.trainingPhase,
                                  key: const Key('training-phase-badge'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color:
                                        IronIQPalette.of(context).inkPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 2),
                              Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 16,
                                color: IronIQPalette.of(context).inkMuted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Semantics(
                    button: true,
                    label:
                        'Switch active routine: ${store.activeRoutine.name}',
                    child: InkWell(
                      key: const Key('routine-switcher-btn'),
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => _showRoutineSwitcher(context, store),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 40),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 7,
                        ),
                        decoration:
                            IronIQPalette.of(context).cardDecoration(radius: 999),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              IronIQTheme.environmentIcon(routine.environment),
                              size: 15,
                              color: IronIQPalette.of(context).inkSecondary,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                store.activeRoutine.name,
                                key: const Key('active-routine-badge'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: IronIQPalette.of(context).inkPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 16,
                              color: IronIQPalette.of(context).inkMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                18,
                4,
                18,
                32 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                // 1. Budgeting-Style Hero "Physique Net Worth & Weekly Volume" Card
                Container(
                  key: const Key('dashboard-hero-card'),
                  padding: const EdgeInsets.all(16),
                  decoration: IronIQPalette.of(context).cardDecoration(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'PHYSIQUE & VOLUME',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: IronIQTheme.eyebrowLabel.copyWith(
                                color: IronIQPalette.of(context).inkMuted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (trend.weightDeltaKg != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: trend.weightDeltaKg! <= 0
                                    ? IronIQPalette.of(context).semanticSuccessTint
                                    : IronIQPalette.of(context).accentSignalTint,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${trend.weightDeltaKg! >= 0 ? '+' : ''}${unit.formatWeight(trend.weightDeltaKg!)} ${unit.label} trend',
                                style: IronIQTheme.tabularNumeric.copyWith(
                                  fontSize: 11.5,
                                  color: trend.weightDeltaKg! <= 0
                                      ? IronIQPalette.of(context).semanticSuccess
                                      : IronIQPalette.of(context).accentSignal,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              latestMetric != null
                                  ? '${unit.formatWeight(latestMetric.weightKg)} ${unit.label}'
                                  : '${unit.formatWeight(targets.targetWeightKg)} ${unit.label}',
                              style: IronIQTheme.displayMetric.copyWith(
                                fontSize: 30,
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.symmetric(horizontal: 8),
                              child: Icon(
                                Icons.arrow_forward_rounded,
                                size: 18,
                                color: IronIQPalette.of(context).inkMuted,
                              ),
                            ),
                            Text(
                              '${unit.formatWeight(targets.targetWeightKg)} ${unit.label}',
                              style: IronIQTheme.tabularNumeric.copyWith(
                                fontSize: 18,
                                color: IronIQPalette.of(context).inkSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: IronIQPalette.of(context).bgCanvas,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: _DashboardMetricCell(
                                label: 'Muscle (SMM)',
                                value: latestMetric?.skeletalMuscleMassKg !=
                                        null
                                    ? '${unit.formatWeight(latestMetric!.skeletalMuscleMassKg!)} ${unit.label}'
                                    : '--',
                              ),
                            ),
                            Container(
                              width: 1,
                              height: 26,
                              color: IronIQPalette.of(context).borderHairline,
                            ),
                            Expanded(
                              child: _DashboardMetricCell(
                                label: 'Weekly Vol',
                                value: formatVolume(weeklyVolumeKg),
                              ),
                            ),
                            Container(
                              width: 1,
                              height: 26,
                              color: IronIQPalette.of(context).borderHairline,
                            ),
                            Expanded(
                              child: _DashboardMetricCell(
                                label: 'Sessions',
                                value: '${weekSessions.length} / $weeklyGoal',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: sessionProgress,
                          minHeight: 5,
                          backgroundColor: IronIQPalette.of(context).surfaceSubtle,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            IronIQPalette.of(context).accentSignal,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // 2. Next Up Workout Card (1-Tap Start CTA)
                if (suggestedDay != null) ...[
                  Container(
                    key: const Key('next-workout-hero-card'),
                    padding: const EdgeInsets.all(15),
                    decoration: IronIQPalette.of(context).cardDecoration(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            IronIQPalette.of(context).iconBadge(
                              Icons.fitness_center_rounded,
                              size: 38,
                              iconSize: 19,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'NEXT WORKOUT',
                                    style: IronIQTheme.eyebrowLabel.copyWith(color: IronIQPalette.of(context).inkMuted),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    suggestedDay.name,
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w600,
                                      color: IronIQPalette.of(context).inkPrimary,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                  Builder(
                                    builder: (ctx) {
                                      final dur = const HypertrophyScienceEngine()
                                          .estimateDayDuration(suggestedDay);
                                      final cardioParts = <String>[
                                        if (dur.warmupCardioMinutes > 0)
                                          '+ ${dur.warmupCardioMinutes}m warm-up',
                                        if (dur.postCardioMinutes > 0)
                                          '+ ${dur.postCardioMinutes}m post-cardio',
                                      ];
                                      return Text(
                                        key: const Key('hero-day-duration-meta'),
                                        '~${dur.liftingMinutes}m lifting'
                                        '${cardioParts.isNotEmpty ? ' · ${cardioParts.join(' · ')}' : ''}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: IronIQTheme.bodySecondary.copyWith(
                                          fontSize: 12,
                                          color: IronIQPalette.of(ctx).inkSecondary,
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                            _DayMetaPill(
                              icon: Icons.format_list_bulleted_rounded,
                              label: '${suggestedDay.exercises.length} lifts',
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: FilledButton.icon(
                            key: const Key('quick-start-workout-btn'),
                            onPressed: () => store.startWorkout(suggestedDay),
                            icon: const Icon(Icons.play_arrow_rounded, size: 20),
                            label: Semantics(
                              label: 'Start workout ${suggestedDay.name}',
                              excludeSemantics: true,
                              child: Text('Start ${suggestedDay.name}'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // 3. 2×2 Budgeting-Style Summary Tiles
                Row(
                  children: [
                    Expanded(
                      child: _DashboardTile(
                        icon: Icons.track_changes_rounded,
                        title: 'Goal Progress',
                        value: profile.goalPreset.label.split(' ').first,
                        subtitle: latestMetric?.bodyFatPercent != null
                            ? '${latestMetric!.bodyFatPercent!.toStringAsFixed(1)}% → ${targets.targetBodyFatPercent.toStringAsFixed(1)}% BF'
                            : '${profile.age}yo · ${profile.heightCm.round()} cm',
                        onTap: () => widget.onNavigateToTab?.call(3),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _DashboardTile(
                        icon: Icons.auto_awesome_rounded,
                        title: 'Coach AI',
                        value: pendingProposals > 0
                            ? '$pendingProposals Unread'
                            : 'All Caught Up',
                        subtitle: pendingProposals > 0
                            ? 'Tap to review inbox'
                            : 'Inbox clear · Tap',
                        accentValue: pendingProposals > 0,
                        onTap: () => widget.onNavigateToTab?.call(4),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _DashboardTile(
                        icon: Icons.qr_code_scanner_rounded,
                        title: 'Scan InBody QR',
                        value: 'InBody 570',
                        subtitle: 'Instant body scan',
                        onTap: () => showQrBodyScannerSheet(context, store),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _DashboardTile(
                        icon: IronIQTheme.environmentIcon(routine.environment),
                        title: 'Active Split',
                        value: '${routine.days.length}-Day Split',
                        subtitle: routine.environment.label,
                        onTap: () => _showRoutineSwitcher(context, store),
                      ),
                    ),
                  ],
                ),

                // 4. Recent Activity Ledger (Apple Card transaction-list style)
                if (topActivities.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Recent Activity',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: IronIQPalette.of(context).inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    key: const Key('recent-activity-ledger'),
                    decoration: IronIQPalette.of(context).cardDecoration(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 4,
                    ),
                    child: Column(
                      children: topActivities.asMap().entries.map((entry) {
                        final item = entry.value;
                        final isLast = entry.key == topActivities.length - 1;
                        return Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              child: Row(
                                children: [
                                  IronIQPalette.of(context).iconBadge(
                                    item.icon,
                                    size: 36,
                                    iconSize: 18,
                                    backgroundColor: item.badgeBg,
                                    iconColor: item.badgeFg,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.title,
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
                                          item.subtitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: IronIQTheme.bodySecondary
                                              .copyWith(fontSize: 12),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        item.trailing,
                                        style: IronIQTheme.tabularNumeric
                                            .copyWith(fontSize: 14),
                                      ),
                                      if (item.trailingSub != null)
                                        Text(
                                          item.trailingSub!,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: IronIQPalette.of(context).inkMuted,
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (!isLast) const Divider(),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                ],

                // 5. All Training Days in Active Routine
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${routine.name} · ${routine.days.length} Days',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: IronIQPalette.of(context).inkSecondary,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _showRoutineSwitcher(context, store),
                      child: const Text('Switch'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  proxyDecorator: (child, index, animation) => Material(
                    color: Colors.transparent,
                    elevation: 4,
                    borderRadius: BorderRadius.circular(16),
                    shadowColor: Colors.black.withValues(alpha: 0.14),
                    child: child,
                  ),
                  itemCount: routine.days.length,
                  onReorderItem: (oldIndex, newIndex) =>
                      store.reorderTrainingDaysInRoutine(
                    routine.id,
                    oldIndex,
                    newIndex > oldIndex ? newIndex + 1 : newIndex,
                  ),
                  itemBuilder: (ctx, idx) {
                    final day = routine.days[idx];
                    final palette = IronIQPalette.of(ctx);
                    return ReorderableDelayedDragStartListener(
                      key: ValueKey('train-day-reorder-${day.id}'),
                      index: idx,
                      child: Container(
                        key: Key('routine-day-card-${day.id}'),
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        decoration: palette.cardDecoration(),
                        child: Row(
                          children: [
                            if (routine.days.length > 1) ...[
                              Icon(
                                Icons.drag_indicator_rounded,
                                size: 18,
                                color: palette.inkMuted,
                              ),
                              const SizedBox(width: 6),
                            ],
                            palette.iconBadge(
                              Icons.event_note_rounded,
                              size: 36,
                              iconSize: 18,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    day.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w600,
                                      color: palette.inkPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    day.focus.isNotEmpty
                                        ? day.focus
                                        : '${day.exercises.length} exercises',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: IronIQTheme.bodySecondary.copyWith(
                                      color: palette.inkSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            OutlinedButton(
                              key: Key('start-day-${day.id}'),
                              onPressed: () => store.startWorkout(day),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(64, 40),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                shape: const StadiumBorder(),
                              ),
                              child: Semantics(
                                label: 'Start workout ${day.name}',
                                excludeSemantics: true,
                                child: const Text('Start'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveWorkoutView(
    BuildContext context,
    GymStore store,
    WorkoutSession active,
  ) {
    final totalSets = active.exercises.fold<int>(
      0,
      (sum, e) => sum + e.totalWorkingSets,
    );
    final doneSets = active.completedSetCount;
    final progress = totalSets > 0 ? (doneSets / totalSets).clamp(0.0, 1.0) : 0.0;
    final showFloatingRest = _activeRestExerciseId != null;
    final dayPlan = store.activeDayAdjustmentPlan;
    TrainingDayTemplate? templateDay;
    for (final r in store.routines) {
      if (r.id != active.routineId) continue;
      for (final d in r.days) {
        if (d.id == active.trainingDayId) {
          templateDay = d;
          break;
        }
      }
      if (templateDay != null) break;
    }
    if (templateDay == null) {
      for (final r in store.routines) {
        for (final d in r.days) {
          if (d.id == active.trainingDayId) {
            templateDay = d;
            break;
          }
        }
        if (templateDay != null) break;
      }
    }
    final templateSlotByExId = <String, TrainingDayExercise>{
      if (templateDay != null)
        for (final slot in templateDay.exercises) slot.exerciseId: slot,
    };
    final effectiveDayForEstimate = TrainingDayTemplate(
      id: active.trainingDayId,
      name: active.dayName,
      focus: templateDay?.focus ?? '',
      exercises: active.exercises.map((e) {
        final slot = templateSlotByExId[e.exerciseId] ??
            (e.swappedFromExerciseId != null
                ? templateSlotByExId[e.swappedFromExerciseId!]
                : null);
        return TrainingDayExercise(
          exerciseId: e.exerciseId,
          targetSets: e.totalWorkingSets > 0
              ? e.totalWorkingSets
              : (slot?.targetSets ?? 3),
          targetReps: slot?.targetReps ?? 10,
          restSeconds: slot?.restSeconds ?? 90,
          supersetGroupId: slot?.supersetGroupId,
          finalSetDrop: slot?.finalSetDrop ?? false,
        );
      }).toList(),
      warmupCardio: active.warmupCardio,
      postCardio: active.postCardio,
    );
    final activeDuration = const HypertrophyScienceEngine()
        .estimateDayDuration(effectiveDayForEstimate);
    final activeCardioParts = <String>[
      if (activeDuration.warmupCardioMinutes > 0)
        '+ ${activeDuration.warmupCardioMinutes}m warm-up',
      if (activeDuration.postCardioMinutes > 0)
        '+ ${activeDuration.postCardioMinutes}m post-cardio',
    ];

    return SafeArea(
      top: false,
      bottom: false,
      child: Stack(
        children: [
          Column(
            children: [
              // Storyboard A Header: Push Day · 34:12 + orange dot + Finish pill
              Container(
                padding: const EdgeInsets.fromLTRB(18, 12, 16, 10),
                color: IronIQPalette.of(context).bgCanvas,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Row(
                                  key: const Key('active-workout-telemetry'),
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        active.dayName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: IronIQTheme.tabularNumeric.copyWith(
                                          fontSize: 17.5,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: -0.3,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      ' · ${_formatElapsed(active.startedAt)}',
                                      maxLines: 1,
                                      softWrap: false,
                                      style: IronIQTheme.tabularNumeric.copyWith(
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: IronIQPalette.of(context).accentSignal,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          key: const Key('discard-workout-btn'),
                          tooltip: 'Discard workout',
                          onPressed: () =>
                              _confirmDiscardWorkout(context, store),
                          style: IconButton.styleFrom(
                            minimumSize: const Size(44, 44),
                            foregroundColor: IronIQPalette.of(context).inkSecondary,
                          ),
                          icon: const Icon(Icons.close_rounded, size: 21),
                        ),
                        const SizedBox(width: 4),
                        FilledButton(
                          key: const Key('finish-workout-btn'),
                          onPressed: () => _finishWorkout(context, store),
                          style: FilledButton.styleFrom(
                            backgroundColor: IronIQPalette.of(context).accentSignal,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(78, 40),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                          ),
                          child: Semantics(
                            label: 'Finish and save workout',
                            excludeSemantics: true,
                            child: const Text('Finish'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      key: const Key('active-workout-duration-meta'),
                      '~${activeDuration.liftingMinutes}m lifting'
                      '${activeCardioParts.isNotEmpty ? ' · ${activeCardioParts.join(' · ')}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IronIQTheme.bodySecondary.copyWith(
                        fontSize: 12,
                        color: IronIQPalette.of(context).inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 3,
                        backgroundColor: IronIQPalette.of(context).borderHairline,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          IronIQPalette.of(context).accentSignal,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Scrollable Active Session Body (CustomScrollView so edge auto-scroll works natively)
              Expanded(
                child: CustomScrollView(
                  key: const Key('active-workout-scroll-view'),
                  controller: _activeWorkoutScrollCtrl,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(2500),
                  slivers: [
                    // 0 & 1. Coach AI 90-Day Readiness Card / Consistency Strip + Warm-Up Cardio
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          children: [
                            if (dayPlan != null &&
                                dayPlan.hasRecommendedChanges &&
                                !store.activeDayAdjustmentsApplied) ...[
                              _CoachDayAdjustmentsCard(
                                plan: dayPlan,
                                unit: store.weightUnit,
                                onApply: () async {
                                  final count =
                                      dayPlan.recommendedChanges.length;
                                  final applied =
                                      await store.applyActiveDayAdjustments();
                                  if (!applied) {
                                    store.dismissActiveDayAdjustments();
                                  }
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context)
                                      ..hideCurrentSnackBar()
                                      ..showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            applied
                                                ? 'Applied $count Coach AI adjustment${count == 1 ? '' : 's'} for today.'
                                                : 'All recommended sets are already completed.',
                                          ),
                                        ),
                                      );
                                  }
                                },
                                onDismiss: store.dismissActiveDayAdjustments,
                              ),
                              const SizedBox(height: 12),
                            ] else if (dayPlan != null &&
                                !dayPlan.hasRecommendedChanges &&
                                dayPlan.adjustments.isNotEmpty) ...[
                              _CoachDayConsistentBanner(
                                plan: dayPlan,
                                onDismiss: store.dismissActiveDayAdjustments,
                              ),
                              const SizedBox(height: 12),
                            ],
                            CardioTimerCard(
                              phase: CardioPhase.warmup,
                              block: active.warmupCardio,
                              clock: widget.clock,
                              onUpdate: ({
                                type,
                                targetMinutes,
                                actualMinutes,
                                durationSeconds,
                                distanceMeters,
                                completed,
                                notes,
                              }) => store.updateActiveCardio(
                                phase: CardioPhase.warmup,
                                type: type,
                                targetMinutes: targetMinutes,
                                actualMinutes: actualMinutes,
                                durationSeconds: durationSeconds,
                                distanceMeters: distanceMeters,
                                completed: completed,
                                notes: notes,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // 2. Strength Exercises Stack (hold drag icon -> instant collapse, edge auto-scroll, dotted drop slot)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      sliver: SliverCollapsibleReorderList(
                        itemCount: active.exercises.length,
                        itemIdBuilder: (i) => active.exercises[i].exerciseId,
                        compactRowHeight: 56.0,
                        compactBottomMargin: 8.0,
                        autoScrollerVelocityScalar: 50.0,
                        onReorder: (oldIndex, newIndex) =>
                            store.reorderExercisesInActiveSession(
                          oldIndex,
                          newIndex > oldIndex ? newIndex + 1 : newIndex,
                        ),
                        proxyBuilder: (ctx, slotIndex) {
                          final log = active.exercises[slotIndex];
                          final exercise = store.exerciseById(log.exerciseId);
                          if (exercise == null) return const SizedBox.shrink();
                          final defaultRest =
                              exercise.equipment == EquipmentType.barbell
                                  ? 150
                                  : 90;
                          final isThisRest =
                              _activeRestExerciseId == log.exerciseId;
                          return ActiveExerciseCard(
                            key: ValueKey('dragged-proxy-${log.exerciseId}'),
                            store: store,
                            exercise: exercise,
                            log: log,
                            showDragHandle: active.exercises.length > 1,
                            isReorderMode: true,
                            isBeingDragged: true,
                            restRemainingSeconds: isThisRest
                                ? _restRemainingSeconds
                                : defaultRest,
                            restTotalSeconds: isThisRest
                                ? _restTotalSeconds
                                : defaultRest,
                            restRunning: isThisRest && _restRunning,
                            onStartRest: () {},
                            onResetRest: () {},
                            onSetCompleted: (_) {},
                          );
                        },
                        itemBuilder: (
                          ctx,
                          slotIndex,
                          isReorderMode,
                          isBeingDragged,
                        ) {
                          final log = active.exercises[slotIndex];
                          final exercise = store.exerciseById(log.exerciseId);
                          if (exercise == null) {
                            return SizedBox.shrink(
                              key: ValueKey('active-ex-missing-$slotIndex'),
                            );
                          }
                          final defaultRest =
                              exercise.equipment == EquipmentType.barbell
                                  ? 150
                                  : 90;
                          final isThisRest =
                              _activeRestExerciseId == log.exerciseId;
                          final templateSlot =
                              templateSlotByExId[log.exerciseId] ??
                                  (log.swappedFromExerciseId != null
                                      ? templateSlotByExId[
                                          log.swappedFromExerciseId!]
                                      : null);

                          return AnimatedSwitcher(
                            duration: const Duration(milliseconds: 320),
                            reverseDuration: const Duration(milliseconds: 260),
                            switchInCurve: Curves.easeInOutCubic,
                            switchOutCurve: Curves.easeInOutCubic,
                            transitionBuilder: (child, animation) {
                              return SizeTransition(
                                sizeFactor: animation,
                                alignment: Alignment.topCenter,
                                child: FadeTransition(
                                  opacity: animation,
                                  child: ScaleTransition(
                                    scale: Tween<double>(
                                      begin: 0.94,
                                      end: 1.0,
                                    ).animate(animation),
                                    child: child,
                                  ),
                                ),
                              );
                            },
                            child: ActiveExerciseCard(
                              key: ValueKey('active-ex-${log.exerciseId}'),
                              store: store,
                              exercise: exercise,
                              log: log,
                              showDragHandle: active.exercises.length > 1,
                              dragIndex: slotIndex,
                              isReorderMode: isReorderMode,
                              isBeingDragged: isBeingDragged,
                              supersetGroupId: templateSlot?.supersetGroupId,
                              finalSetDrop: templateSlot?.finalSetDrop ?? false,
                              restRemainingSeconds: isThisRest
                                  ? _restRemainingSeconds
                                  : defaultRest,
                              restTotalSeconds: isThisRest
                                  ? _restTotalSeconds
                                  : defaultRest,
                              restRunning: isThisRest && _restRunning,
                              onStartRest: () => _startRestForExercise(
                                log.exerciseId,
                                defaultRest,
                              ),
                              onResetRest: () => _resetRestForExercise(
                                log.exerciseId,
                                defaultRest,
                              ),
                              onSetCompleted: (completedSet) {
                                final restSeconds = completedSet.isWarmup
                                    ? (completedSet.restSeconds ?? 60)
                                    : (completedSet.restSeconds ?? defaultRest);
                                _startRestForExercise(
                                  log.exerciseId,
                                  restSeconds,
                                );
                              },
                            ),
                          );
                        },
                      ),
                    ),

                    // 3, 4, 5. Add Exercise + Post-Workout Cardio + Finish Workout CTA
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        18,
                        0,
                        18,
                        (showFloatingRest ? 96 : 36) +
                            MediaQuery.paddingOf(context).bottom,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          children: [
                            SizedBox(
                              width: double.infinity,
                              height: 48,
                              child: OutlinedButton.icon(
                                key: const Key('add-exercise-mid-workout-btn'),
                                onPressed: () =>
                                    _showAddExerciseSheet(context, store),
                                icon: const Icon(Icons.add_rounded, size: 20),
                                label: const Text('Add Exercise'),
                              ),
                            ),
                            const SizedBox(height: 14),
                            CardioTimerCard(
                              phase: CardioPhase.cooldown,
                              block: active.postCardio,
                              clock: widget.clock,
                              onUpdate: ({
                                type,
                                targetMinutes,
                                actualMinutes,
                                durationSeconds,
                                distanceMeters,
                                completed,
                                notes,
                              }) => store.updateActiveCardio(
                                phase: CardioPhase.cooldown,
                                type: type,
                                targetMinutes: targetMinutes,
                                actualMinutes: actualMinutes,
                                durationSeconds: durationSeconds,
                                distanceMeters: distanceMeters,
                                completed: completed,
                                notes: notes,
                              ),
                            ),
                            const SizedBox(height: 18),
                            SizedBox(
                              width: double.infinity,
                              height: 52,
                              child: FilledButton.icon(
                                key: const Key('finish-workout-bottom-btn'),
                                onPressed: () => _finishWorkout(context, store),
                                icon: const Icon(Icons.check_rounded, size: 20),
                                label: const Text('Finish Workout'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Flighty-style Dark Floating Rest Timer Pill docked above bottom nav
          if (showFloatingRest)
            Positioned(
              left: 16,
              right: 16,
              bottom: 14 + MediaQuery.paddingOf(context).bottom,
              child: Center(
                child: RestTimerBar(
                  remainingSeconds: _restRemainingSeconds,
                  totalSeconds: _restTotalSeconds,
                  isRunning: _restRunning,
                  onTogglePause: _toggleRestPause,
                  onAddSeconds: _adjustRestSeconds,
                  onSelectPreset: _selectRestPreset,
                  onDismiss: _dismissRestTimer,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _AddExerciseSheet extends StatefulWidget {
  const _AddExerciseSheet({required this.store});

  final GymStore store;

  @override
  State<_AddExerciseSheet> createState() => _AddExerciseSheetState();
}

class _AddExerciseSheetState extends State<_AddExerciseSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final results = widget.store.searchExercises(query: _query);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.80,
      maxChildSize: 0.94,
      builder: (ctx, scrollCtrl) {
        return Container(
          decoration: BoxDecoration(
            color: IronIQPalette.of(context).bgCanvas,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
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
              const SizedBox(height: 14),
              Text(
                'Add Exercise to Workout',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: IronIQPalette.of(context).inkPrimary,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('add-exercise-search-input'),
                controller: _searchCtrl,
                style: const TextStyle(fontSize: 15),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded),
                  hintText: 'Search by name, muscle, or equipment...',
                ),
                onChanged: (val) => setState(() => _query = val),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: results.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'No matching exercises found.',
                              key: Key('add-exercise-empty-state'),
                              style: IronIQTheme.bodySecondary.copyWith(color: IronIQPalette.of(context).inkSecondary),
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton(
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _query = '');
                              },
                              child: Semantics(
                                label:
                                    'No matching exercises found. Clear search',
                                excludeSemantics: true,
                                child: const Text('Clear Search'),
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        controller: scrollCtrl,
                        itemCount: results.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (ctx, i) {
                          final ex = results[i];
                          final alreadyAdded = widget
                                  .store.activeSession?.exercises
                                  .any((e) => e.exerciseId == ex.id) ??
                              false;
                          return Container(
                            decoration: IronIQPalette.of(context).cardDecoration(
                              color: alreadyAdded
                                  ? IronIQPalette.of(context).surfaceSubtle
                                  : IronIQPalette.of(context).surfaceCard,
                            ),
                            child: ListTile(
                              enabled: !alreadyAdded,
                              leading: IronIQPalette.of(context).equipmentBadge(
                                ex.equipment,
                                size: 36,
                              ),
                              title: Text(
                                ex.name,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 15.5,
                                  color: alreadyAdded
                                      ? IronIQPalette.of(context).inkMuted
                                      : IronIQPalette.of(context).inkPrimary,
                                ),
                              ),
                              subtitle: Text(
                                '${ex.primaryMuscle.label} · ${ex.equipment.label}',
                                style: IronIQTheme.bodySecondary.copyWith(color: IronIQPalette.of(context).inkSecondary),
                              ),
                              trailing: alreadyAdded
                                  ? Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: IronIQPalette.of(context).semanticSuccessTint,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        'Added',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: IronIQPalette.of(context).semanticSuccess,
                                        ),
                                      ),
                                    )
                                  : Icon(
                                      Icons.add_circle_outline_rounded,
                                      color: IronIQPalette.of(context).accentSignal,
                                      size: 24,
                                    ),
                              onTap: alreadyAdded
                                  ? null
                                  : () async {
                                      await widget.store
                                          .addExerciseToActiveSession(ex.id);
                                      if (ctx.mounted) {
                                        Navigator.of(ctx).pop();
                                      }
                                    },
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DayMetaPill extends StatelessWidget {
  const _DayMetaPill({
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: IronIQPalette.of(context).surfaceSubtle,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: IronIQPalette.of(context).inkSecondary),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: IronIQPalette.of(context).inkSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _DashboardMetricCell extends StatelessWidget {
  const _DashboardMetricCell({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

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
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: IronIQPalette.of(context).inkMuted,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: IronIQTheme.tabularNumeric.copyWith(fontSize: 13.5),
          ),
        ],
      ),
    );
  }
}

class _DashboardTile extends StatelessWidget {
  const _DashboardTile({
    required this.icon,
    required this.title,
    required this.value,
    required this.subtitle,
    required this.onTap,
    this.accentValue = false,
  });

  final IconData icon;
  final String title;
  final String value;
  final String subtitle;
  final VoidCallback onTap;
  final bool accentValue;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: IronIQPalette.of(context).surfaceCard,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: IronIQPalette.of(context).cardDecoration(
            color: Colors.transparent,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: IronIQPalette.of(context).inkSecondary,
                      ),
                    ),
                  ),
                  Icon(icon, size: 16, color: IronIQPalette.of(context).inkMuted),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: IronIQTheme.tabularNumeric.copyWith(
                  fontSize: 17,
                  color: accentValue
                      ? IronIQPalette.of(context).accentSignal
                      : IronIQPalette.of(context).inkPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: IronIQPalette.of(context).inkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CoachDayAdjustmentsCard extends StatelessWidget {
  const _CoachDayAdjustmentsCard({
    required this.plan,
    required this.unit,
    required this.onApply,
    required this.onDismiss,
  });

  final DayWorkoutAdjustmentPlan plan;
  final WeightUnit unit;
  final VoidCallback onApply;
  final VoidCallback onDismiss;

  String _formatPrescription(int sets, int reps, double weightKg) {
    if (!weightKg.isFinite || weightKg <= 0.01) {
      return '$sets×$reps BW';
    }
    return '$sets×$reps @ ${unit.formatWeight(weightKg)} ${unit.label}';
  }

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    final changes = plan.recommendedChanges;
    final consistentCount = plan.consistentCount;

    return Container(
      key: const Key('coach-day-adjustments-card'),
      width: double.infinity,
      decoration: palette.cardDecoration(
        borderColor: palette.accentSignal.withValues(alpha: 0.35),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              palette.iconBadge(
                Icons.auto_awesome_rounded,
                size: 34,
                iconSize: 17,
                backgroundColor: palette.accentSignalTint,
                iconColor: palette.accentSignal,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      plan.headline,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IronIQTheme.cardTitle.copyWith(
                        fontSize: 15.5,
                        color: palette.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      'Coach AI · ${plan.recentWindowDays}d Readiness',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IronIQTheme.bodySecondary.copyWith(
                        fontSize: 12,
                        color: palette.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: palette.surfaceSubtle,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: palette.borderHairline, width: 1.0),
                ),
                child: Text(
                  '${plan.recentWindowDays}d AI',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: palette.inkSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...changes.map((adj) {
            final isProgress = adj.action == DayAdjustmentAction.readyToProgress;
            final badgeBg = isProgress
                ? palette.semanticSuccessTint
                : palette.semanticWarningTint;
            final badgeFg = isProgress
                ? palette.semanticSuccess
                : palette.semanticWarning;

            return Container(
              key: Key('coach-day-adj-row-${adj.exerciseId}'),
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: palette.surfaceSubtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: palette.borderHairline, width: 1.0),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          adj.exerciseName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: palette.inkPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          adj.action.label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: badgeFg,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Text(
                        _formatPrescription(
                          adj.currentSets,
                          adj.currentReps,
                          adj.currentWeightKg,
                        ),
                        style: IronIQTheme.tabularNumeric.copyWith(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: palette.inkSecondary,
                        ),
                      ),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 14,
                        color: palette.inkMuted,
                      ),
                      Text(
                        _formatPrescription(
                          adj.recommendedSets,
                          adj.recommendedReps,
                          adj.recommendedWeightKg,
                        ),
                        style: IronIQTheme.tabularNumeric.copyWith(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: badgeFg,
                        ),
                      ),
                    ],
                  ),
                  if (adj.rationale.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      adj.rationale,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: palette.inkSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            );
          }),
          if (consistentCount > 0) ...[
            Row(
              children: [
                Icon(
                  Icons.verified_outlined,
                  size: 14,
                  color: palette.inkMuted,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '$consistentCount other ${consistentCount == 1 ? 'lift' : 'lifts'} kept unchanged for measurable progress.',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: palette.inkSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
          ] else
            const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: OutlinedButton(
                  key: const Key('dismiss-day-adjustments-btn'),
                  onPressed: onDismiss,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: palette.surfaceCard,
                    foregroundColor: palette.inkPrimary,
                    side: BorderSide(color: palette.borderStrong, width: 1.0),
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    textStyle: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    'Keep Same',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: FilledButton(
                  key: const Key('apply-day-adjustments-btn'),
                  onPressed: onApply,
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.accentSignal,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    textStyle: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    'Apply Adjustments',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CoachDayConsistentBanner extends StatelessWidget {
  const _CoachDayConsistentBanner({
    required this.plan,
    required this.onDismiss,
  });

  final DayWorkoutAdjustmentPlan plan;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    final total = plan.adjustments.length;

    return Container(
      key: const Key('coach-day-consistent-banner'),
      width: double.infinity,
      decoration: palette.cardDecoration(radius: 12),
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      child: Row(
        children: [
          Icon(
            Icons.verified_rounded,
            size: 16,
            color: palette.semanticSuccess,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Coach AI (${plan.recentWindowDays}d): All $total ${total == 1 ? 'lift' : 'lifts'} kept consistent for measurable progress',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: palette.inkSecondary,
              ),
            ),
          ),
          IconButton(
            key: const Key('dismiss-day-consistent-banner-btn'),
            tooltip: 'Dismiss consistency strip',
            onPressed: onDismiss,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            visualDensity: VisualDensity.compact,
            icon: Icon(
              Icons.close_rounded,
              size: 16,
              color: palette.inkMuted,
            ),
          ),
        ],
      ),
    );
  }
}


import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../data/preset_templates.dart';
import '../models/models.dart';
import '../state/gym_store.dart';
import '../theme/ironiq_theme.dart';
import '../engine/fuzzy_search.dart';
import '../engine/hypertrophy_science_engine.dart';
import '../widgets/store_scope.dart';
import '../widgets/workout_drag_reorder.dart';

/// Routines screen in Storyboard A (Braun Paper Ledger) aesthetic:
/// clean `#FFFFFF` hairline cards with environment vector icon badges,
/// soft green `Active` pill, subtle cardio tags, and full-width `#FF4F00`
/// `Start Routine` pill CTA.
class RoutinesScreen extends StatefulWidget {
  const RoutinesScreen({super.key, this.onStartRoutine});

  final VoidCallback? onStartRoutine;

  @override
  State<RoutinesScreen> createState() => _RoutinesScreenState();
}

class _RoutinesScreenState extends State<RoutinesScreen> {
  final Set<String> _expandedRoutineIds = {};

  Future<void> _showCreateOrEditRoutineSheet(
    BuildContext context,
    GymStore store, {
    Routine? existing,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _RoutineEditorSheet(store: store, existing: existing),
    );
  }

  Future<void> _showDayEditorSheet(
    BuildContext context,
    GymStore store, {
    required String routineId,
    TrainingDayTemplate? existingDay,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _TrainingDayEditorSheet(
        store: store,
        routineId: routineId,
        existingDay: existingDay,
      ),
    );
  }

  Future<void> _confirmDeleteRoutine(
    BuildContext context,
    GymStore store,
    Routine routine,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${routine.name}"?'),
        content: const Text(
          'Your completed workout history will NOT be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: IronIQPalette.of(context).semanticDanger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await store.deleteRoutine(routine.id);
    }
  }

  Future<void> _startActiveRoutine(GymStore store) async {
    final routine = store.activeRoutine;
    if (routine.days.isEmpty) return;
    TrainingDayTemplate nextDay = routine.days.first;
    for (final session in store.sessions.reversed) {
      final idx = routine.days.indexWhere((d) => d.id == session.trainingDayId);
      if (idx != -1) {
        nextDay = routine.days[(idx + 1) % routine.days.length];
        break;
      }
    }
    await store.startWorkout(nextDay);
    widget.onStartRoutine?.call();
  }

  @override
  Widget build(BuildContext context) {
    final store = GymStoreScope.of(context);
    final routines = store.routines;

    return SafeArea(
      top: false,
      bottom: false,
      child: Column(
        children: [
          // Storyboard A Header: Routines + 3 active programs + New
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
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Routines', style: IronIQTheme.screenTitle),
                      const SizedBox(height: 2),
                      Text(
                        '${routines.length} active programs',
                        style: IronIQTheme.bodySecondary.copyWith(color: IronIQPalette.of(context).inkSecondary),
                      ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  key: const Key('create-routine-btn'),
                  onPressed: () => _showCreateOrEditRoutineSheet(context, store),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Semantics(
                    label: 'Create new routine',
                    excludeSemantics: true,
                    child: const Text('New'),
                  ),
                ),
                if (store.hasMissingBuiltInRoutines) ...[
                  const SizedBox(width: 8),
                  OutlinedButton(
                    key: const Key('restore-preset-routines-btn'),
                    onPressed: () async {
                      final restored = await store.restoreDefaultRoutines();
                      if (context.mounted && restored > 0) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Restored $restored preset ${restored == 1 ? 'routine' : 'routines'}.',
                            ),
                          ),
                        );
                      }
                    },
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 44),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                    child: const Text('Restore'),
                  ),
                ],
              ],
            ),
          ),

          Expanded(
            child: Stack(
              children: [
                ListView.builder(
                  padding: EdgeInsets.fromLTRB(
                    18,
                    10,
                    18,
                    84 + MediaQuery.paddingOf(context).bottom,
                  ),
                  itemCount: routines.length,
              itemBuilder: (context, idx) {
                final routine = routines[idx];
                final isActive = routine.id == store.activeRoutineId;
                final isExpanded = _expandedRoutineIds.contains(routine.id);
                final hasWarmup = routine.days.any((d) => d.warmupCardio != null);
                final hasCooldown = routine.days.any((d) => d.postCardio != null);

                return Container(
                  key: Key('routine-card-${routine.id}'),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: IronIQPalette.of(context).cardDecoration(
                    borderColor: isActive
                        ? IronIQPalette.of(context).borderStrong
                        : IronIQPalette.of(context).borderHairline,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () {
                          setState(() {
                            if (isExpanded) {
                              _expandedRoutineIds.remove(routine.id);
                            } else {
                              _expandedRoutineIds.add(routine.id);
                            }
                          });
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  IronIQPalette.of(context).iconBadge(
                                    IronIQTheme.environmentIcon(
                                      routine.environment,
                                    ),
                                    size: 40,
                                    iconSize: 20,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                routine.name,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: IronIQTheme.cardTitle,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            if (isActive)
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 9,
                                                  vertical: 3,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: IronIQPalette.of(context)
                                                      .semanticSuccessTint,
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  'Active',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                    color: IronIQPalette.of(context)
                                                        .semanticSuccess,
                                                  ),
                                                ),
                                              )
                                            else
                                              InkWell(
                                                key: Key(
                                                  'activate-routine-${routine.id}',
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                onTap: () => store
                                                    .switchRoutine(routine.id),
                                                child: Semantics(
                                                  button: true,
                                                  label:
                                                      'Activate routine ${routine.name}',
                                                  excludeSemantics: true,
                                                  child: Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 10,
                                                      vertical: 5,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: IronIQPalette.of(context)
                                                          .surfaceSubtle,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                        8,
                                                      ),
                                                    ),
                                                    child: Text(
                                                      'Use',
                                                      style: TextStyle(
                                                        fontSize: 12.5,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: IronIQPalette.of(context)
                                                            .inkPrimary,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          '${routine.days.length}-day split · ${routine.environment.label}',
                                          style: IronIQTheme.bodySecondary.copyWith(color: IronIQPalette.of(context).inkSecondary),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              if (hasWarmup || hasCooldown) ...[
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    if (hasWarmup)
                                      const _RoutineTag(
                                        label: 'Warm-up Cardio',
                                      ),
                                    if (hasCooldown)
                                      const _RoutineTag(label: 'Cool-down'),
                                    _RoutineTag(
                                      label: isExpanded
                                          ? 'Hide days'
                                          : '${routine.days.length} training days',
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),

                      if (isExpanded) ...[
                        const Divider(),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ReorderableListView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                buildDefaultDragHandles: false,
                                proxyDecorator: (child, index, animation) =>
                                    Material(
                                  color: Colors.transparent,
                                  elevation: 4,
                                  borderRadius: BorderRadius.circular(12),
                                  shadowColor:
                                      Colors.black.withValues(alpha: 0.14),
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
                                  final dur = const HypertrophyScienceEngine()
                                      .estimateDayDuration(day);
                                  final supersetGroups = day.exercises
                                      .map((e) => e.supersetGroupId?.trim())
                                      .whereType<String>()
                                      .where((g) => g.isNotEmpty)
                                      .toSet()
                                      .toList()
                                    ..sort();
                                  final dropCount = day.exercises
                                      .where((e) => e.finalSetDrop)
                                      .length;
                                  final cardioParts = <String>[
                                    if (dur.warmupCardioMinutes > 0)
                                      '+ ${dur.warmupCardioMinutes}m warm-up',
                                    if (dur.postCardioMinutes > 0)
                                      '+ ${dur.postCardioMinutes}m post-cardio',
                                  ];
                                  return ReorderableDelayedDragStartListener(
                                    key: ValueKey(
                                      'routine-day-reorder-${routine.id}-${day.id}',
                                    ),
                                    index: idx,
                                    child: Container(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      padding: const EdgeInsets.fromLTRB(
                                        10,
                                        8,
                                        6,
                                        8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: palette.bgCanvas,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: palette.borderHairline,
                                          width: 1,
                                        ),
                                      ),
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
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  day.name,
                                                  style: TextStyle(
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w600,
                                                    color: palette.inkPrimary,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  key: Key(
                                                    'routine-day-duration-${day.id}',
                                                  ),
                                                  '${day.exercises.length} exercises · ~${dur.liftingMinutes}m lifting'
                                                  '${cardioParts.isNotEmpty ? ' ${cardioParts.join(' ')}' : ''}',
                                                  style: IronIQTheme
                                                      .bodySecondary
                                                      .copyWith(fontSize: 12.5),
                                                ),
                                                Builder(
                                                  builder: (context) {
                                                    var excludedCount = 0;
                                                    var injuryCount = 0;
                                                    var hasSevereInjury = false;
                                                    final prof =
                                                        store.userProfile;
                                                    for (final slot
                                                        in day.exercises) {
                                                      final ex =
                                                          store.exerciseById(
                                                        slot.exerciseId,
                                                      );
                                                      if (ex == null) continue;
                                                      if (isExerciseContraindicated(
                                                        ex,
                                                        excludedPatterns: prof
                                                            .excludedPatterns,
                                                        excludedExerciseIds: prof
                                                            .excludedExerciseIds,
                                                      )) {
                                                        excludedCount++;
                                                      }
                                                      final adj = store
                                                          .injuryAdjustmentForExercise(
                                                        ex.id,
                                                      );
                                                      if (adj.isAffected) {
                                                        injuryCount++;
                                                        if (adj.triggeringInjury
                                                                ?.severityZone ==
                                                            SeverityZone
                                                                .severe) {
                                                          hasSevereInjury =
                                                              true;
                                                        }
                                                      }
                                                    }
                                                    final totalDaySets = day
                                                        .exercises
                                                        .fold<int>(
                                                      0,
                                                      (s, e) =>
                                                          s + e.targetSets,
                                                    );
                                                    final overSets = store
                                                                .maxSetsPerDay !=
                                                            null &&
                                                        totalDaySets >
                                                            store
                                                                .maxSetsPerDay!;
                                                    final overMins = store
                                                                .maxSessionMinutes !=
                                                            null &&
                                                        dur.liftingMinutes >
                                                            store
                                                                .maxSessionMinutes!;
                                                    if (supersetGroups
                                                            .isEmpty &&
                                                        dropCount == 0 &&
                                                        excludedCount == 0 &&
                                                        injuryCount == 0 &&
                                                        !overSets &&
                                                        !overMins) {
                                                      return const SizedBox
                                                          .shrink();
                                                    }
                                                    return Padding(
                                                      padding:
                                                          const EdgeInsets.only(
                                                        top: 5,
                                                      ),
                                                      child: Wrap(
                                                        spacing: 5,
                                                        runSpacing: 4,
                                                        children: [
                                                          if (overSets ||
                                                              overMins)
                                                            _RoutineBadgeChip(
                                                              key: Key(
                                                                'routine-day-overcap-${day.id}',
                                                              ),
                                                              label: overSets
                                                                  ? 'Over Cap ($totalDaySets/${store.maxSetsPerDay} sets)'
                                                                  : 'Over Cap (~${dur.liftingMinutes}/${store.maxSessionMinutes}m)',
                                                              bg: palette
                                                                  .semanticWarningTint,
                                                              fg: palette
                                                                  .semanticWarning,
                                                            ),
                                                          if (excludedCount > 0)
                                                            _RoutineBadgeChip(
                                                              key: Key(
                                                                'routine-day-excluded-${day.id}',
                                                              ),
                                                              label:
                                                                  '$excludedCount Excluded',
                                                              bg: palette
                                                                  .semanticDangerTint,
                                                              fg: palette
                                                                  .semanticDanger,
                                                            ),
                                                          if (injuryCount > 0)
                                                            _RoutineBadgeChip(
                                                              key: Key(
                                                                'routine-day-injury-${day.id}',
                                                              ),
                                                              label:
                                                                  '$injuryCount Injury Guard',
                                                              bg: hasSevereInjury
                                                                  ? palette
                                                                      .semanticDangerTint
                                                                  : palette
                                                                      .semanticWarningTint,
                                                              fg: hasSevereInjury
                                                                  ? palette
                                                                      .semanticDanger
                                                                  : palette
                                                                      .semanticWarning,
                                                            ),
                                                          ...supersetGroups.map(
                                                            (g) =>
                                                                _RoutineBadgeChip(
                                                              key: Key(
                                                                'routine-day-superset-${day.id}-$g',
                                                              ),
                                                              label:
                                                                  'Superset $g',
                                                              bg: palette
                                                                  .semanticInfoTint,
                                                              fg: palette
                                                                  .semanticInfo,
                                                            ),
                                                          ),
                                                          if (dropCount > 0)
                                                            _RoutineBadgeChip(
                                                              key: Key(
                                                                'routine-day-drop-${day.id}',
                                                              ),
                                                              label: dropCount ==
                                                                      1
                                                                  ? 'Drop Set (+1)'
                                                                  : 'Drop Sets ($dropCount)',
                                                              bg: palette
                                                                  .accentSignalTint,
                                                              fg: palette
                                                                  .accentSignal,
                                                            ),
                                                        ],
                                                      ),
                                                    );
                                                  },
                                                ),
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            tooltip:
                                                'Edit training day ${day.name}',
                                            onPressed: () =>
                                                _showDayEditorSheet(
                                              context,
                                              store,
                                              routineId: routine.id,
                                              existingDay: day,
                                            ),
                                            icon: const Icon(
                                              Icons.edit_outlined,
                                              size: 19,
                                            ),
                                          ),
                                          if (routine.days.length > 1)
                                            IconButton(
                                              tooltip:
                                                  'Remove training day ${day.name}',
                                              onPressed: () => store
                                                  .removeTrainingDayFromRoutine(
                                                routine.id,
                                                day.id,
                                              ),
                                              icon: Icon(
                                                Icons.delete_outline_rounded,
                                                size: 19,
                                                color: palette.semanticDanger,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  OutlinedButton.icon(
                                    key: Key('add-day-${routine.id}'),
                                    onPressed: () => _showDayEditorSheet(
                                      context,
                                      store,
                                      routineId: routine.id,
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(48, 40),
                                    ),
                                    icon: const Icon(Icons.add_rounded, size: 17),
                                    label: const Text('Add Day'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () =>
                                        _showCreateOrEditRoutineSheet(
                                      context,
                                      store,
                                      existing: routine,
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(48, 40),
                                    ),
                                    icon: const Icon(Icons.tune_rounded, size: 17),
                                    label: const Text('Edit'),
                                  ),
                                  if (routines.length > 1)
                                    OutlinedButton.icon(
                                      key: Key('delete-routine-${routine.id}'),
                                      onPressed: () => _confirmDeleteRoutine(
                                        context,
                                        store,
                                        routine,
                                      ),
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(48, 40),
                                        foregroundColor:
                                            IronIQPalette.of(context).semanticDanger,
                                      ),
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 17,
                                      ),
                                      label: const Text('Delete'),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
                // Storyboard A Bottom Full-Width Signal Orange Pill CTA
                Positioned(
                  left: 18,
                  right: 18,
                  bottom: 12 + MediaQuery.paddingOf(context).bottom,
                  child: Builder(
                    builder: (ctx) {
                      final p = IronIQPalette.of(ctx);
                      final isDark = Theme.of(ctx).brightness == Brightness.dark;
                      return DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          boxShadow: [
                            BoxShadow(
                              color: p.bgCanvas.withValues(
                                alpha: isDark ? 0.82 : 0.88,
                              ),
                              blurRadius: 10,
                              spreadRadius: 2,
                              offset: const Offset(0, 2),
                            ),
                            BoxShadow(
                              color: isDark
                                  ? const Color(0x55000000)
                                  : const Color(0x20171614),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: FilledButton(
                            key: const Key('start-active-routine-btn'),
                            onPressed: () => _startActiveRoutine(store),
                            child: const Text('Start Routine'),
                          ),
                        ),
                      );
                    },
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

class _RoutineTag extends StatelessWidget {
  const _RoutineTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: IronIQPalette.of(context).surfaceSubtle,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: IronIQPalette.of(context).inkSecondary,
        ),
      ),
    );
  }
}

class _RoutineEditorSheet extends StatefulWidget {
  const _RoutineEditorSheet({required this.store, this.existing});

  final GymStore store;
  final Routine? existing;

  @override
  State<_RoutineEditorSheet> createState() => _RoutineEditorSheetState();
}

class _RoutineEditorSheetState extends State<_RoutineEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late RoutineEnvironment _env;
  final Set<String> _selectedTemplateIds = {};
  String? _nameError;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _descCtrl = TextEditingController(text: widget.existing?.description ?? '');
    _env = widget.existing?.environment ?? RoutineEnvironment.custom;
    if (widget.existing == null) {
      final starters = PresetTemplates.standaloneDayTemplates();
      if (starters.isNotEmpty) {
        _selectedTemplateIds.add(starters.first.id);
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Routine name cannot be empty.');
      return;
    }

    if (widget.existing != null) {
      await widget.store.updateRoutine(
        widget.existing!.copyWith(
          name: name,
          description: _descCtrl.text.trim(),
          environment: _env,
        ),
      );
    } else {
      final starters = PresetTemplates.standaloneDayTemplates();
      final chosenDays = starters
          .where((t) => _selectedTemplateIds.contains(t.id))
          .map(
            (t) => t.copyWith(id: 'day_${const Uuid().v4().substring(0, 8)}'),
          )
          .toList();
      final fallbackDay = starters.first.copyWith(
        id: 'day_${const Uuid().v4().substring(0, 8)}',
      );
      final created = await widget.store.addCustomRoutine(
        name: name,
        description: _descCtrl.text.trim().isEmpty
            ? 'Custom training routine'
            : _descCtrl.text.trim(),
        environment: _env,
        days: chosenDays.isEmpty ? [fallbackDay] : chosenDays,
      );
      await widget.store.switchRoutine(created.id);
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    final starters = PresetTemplates.standaloneDayTemplates();

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.88,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.of(context).viewInsets.bottom + 24,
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
              isEdit ? 'Edit Routine' : 'Create Custom Routine',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: IronIQPalette.of(context).inkPrimary,
              ),
            ),
            const SizedBox(height: 14),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      key: const Key('routine-name-input'),
                      controller: _nameCtrl,
                      style: const TextStyle(fontSize: 15.5),
                      decoration: InputDecoration(
                        labelText: 'Routine Name',
                        hintText: 'e.g. Condo Gym 4-Day Split',
                        errorText: _nameError,
                      ),
                      onChanged: (_) {
                        if (_nameError != null) {
                          setState(() => _nameError = null);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('routine-desc-input'),
                      controller: _descCtrl,
                      style: const TextStyle(fontSize: 15.5),
                      decoration: const InputDecoration(
                        labelText: 'Description',
                        hintText: 'Equipment & goals for this routine',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<RoutineEnvironment>(
                      initialValue: _env,
                      decoration:
                          const InputDecoration(labelText: 'Gym Environment'),
                      items: RoutineEnvironment.values
                          .map(
                            (e) => DropdownMenuItem(
                              value: e,
                              child: Text(
                                e.label,
                                style: const TextStyle(fontSize: 15),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _env = v);
                      },
                    ),
                    if (!isEdit) ...[
                      const SizedBox(height: 16),
                      Text(
                        'STARTER TRAINING DAYS',
                        style: IronIQTheme.eyebrowLabel.copyWith(color: IronIQPalette.of(context).inkMuted),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: starters.map((t) {
                          final sel = _selectedTemplateIds.contains(t.id);
                          return FilterChip(
                            label: Text(t.name),
                            selected: sel,
                            onSelected: (v) {
                              setState(() {
                                if (v) {
                                  _selectedTemplateIds.add(t.id);
                                } else {
                                  _selectedTemplateIds.remove(t.id);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('save-routine-btn'),
                onPressed: _save,
                child: Semantics(
                  label: isEdit ? 'Save routine changes' : 'Save new routine',
                  excludeSemantics: true,
                  child: Text(isEdit ? 'Save Changes' : 'Create & Activate'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrainingDayEditorSheet extends StatefulWidget {
  const _TrainingDayEditorSheet({
    required this.store,
    required this.routineId,
    this.existingDay,
  });

  final GymStore store;
  final String routineId;
  final TrainingDayTemplate? existingDay;

  @override
  State<_TrainingDayEditorSheet> createState() =>
      _TrainingDayEditorSheetState();
}

class _TrainingDayEditorSheetState extends State<_TrainingDayEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _focusCtrl;
  late bool _hasWarmup;
  late CardioType _warmupType;
  late int _warmupMins;
  late bool _hasPost;
  late CardioType _postType;
  late int _postMins;
  late List<TrainingDayExercise> _exercises;
  String? _dayNameError;

  @override
  void initState() {
    super.initState();
    final d = widget.existingDay;
    _nameCtrl = TextEditingController(text: d?.name ?? '');
    _focusCtrl = TextEditingController(text: d?.focus ?? '');
    _hasWarmup = d?.warmupCardio != null;
    _warmupType = d?.warmupCardio?.type ?? CardioType.inclineWalk;
    _warmupMins = d?.warmupCardio?.targetMinutes ?? 8;
    _hasPost = d?.postCardio != null;
    _postType = d?.postCardio?.type ?? CardioType.inclineWalk;
    _postMins = d?.postCardio?.targetMinutes ?? 15;
    _exercises = List.of(d?.exercises ?? []);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _focusCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickExercise() async {
    final existingIds = _exercises.map((e) => e.exerciseId).toSet();
    final picked = await showModalBottomSheet<Exercise>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _RoutineExercisePickerSheet(
        store: widget.store,
        existingIds: existingIds,
      ),
    );
    if (picked != null &&
        mounted &&
        !_exercises.any((e) => e.exerciseId == picked.id)) {
      setState(() {
        _exercises.add(
          TrainingDayExercise(
            exerciseId: picked.id,
            targetSets: 3,
            targetReps: picked.defaultRepRangeMin,
            restSeconds: 90,
          ),
        );
      });
    }
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _dayNameError = 'Training day name cannot be empty.');
      return;
    }
    if (_exercises.isEmpty) {
      setState(() => _dayNameError = 'Add at least one exercise to this day.');
      return;
    }

    final uuid = const Uuid();
    final day = TrainingDayTemplate(
      id: widget.existingDay?.id ?? 'day_${uuid.v4().substring(0, 8)}',
      name: name,
      focus: _focusCtrl.text.trim(),
      exercises: _exercises,
      warmupCardio: _hasWarmup
          ? CardioBlock(
              id: widget.existingDay?.warmupCardio?.id ?? uuid.v4(),
              phase: CardioPhase.warmup,
              type: _warmupType,
              targetMinutes: _warmupMins,
            )
          : null,
      postCardio: _hasPost
          ? CardioBlock(
              id: widget.existingDay?.postCardio?.id ?? uuid.v4(),
              phase: CardioPhase.cooldown,
              type: _postType,
              targetMinutes: _postMins,
            )
          : null,
    );

    if (widget.existingDay != null) {
      await widget.store.updateTrainingDayInRoutine(widget.routineId, day);
    } else {
      await widget.store.addTrainingDayToRoutine(widget.routineId, day);
    }
    if (mounted) Navigator.of(context).pop();
  }

  Widget _buildCompactRoutineExerciseCard(
    BuildContext context,
    TrainingDayExercise item,
    Exercise? ex, {
    required bool isBeingDragged,
  }) {
    final palette = IronIQPalette.of(context);
    final bgColor = isBeingDragged
        ? (palette.isDark
            ? const Color(0xFF282722)
            : const Color(0xFFFFF4EC))
        : palette.surfaceCard;
    final draggedPillBg = palette.isDark
        ? palette.accentSignalTint
        : const Color(0xFFFFE4D1);
    return Container(
      key: Key('compact-routine-ex-${item.exerciseId}'),
      height: 54,
      margin: isBeingDragged ? EdgeInsets.zero : const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isBeingDragged ? palette.accentSignal : palette.borderHairline,
          width: isBeingDragged ? 1.5 : 1.0,
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.drag_indicator_rounded,
            size: 18,
            color: isBeingDragged ? palette.accentSignal : palette.inkMuted,
          ),
          const SizedBox(width: 8),
          if (ex != null) ...[
            palette.equipmentBadge(
              ex.equipment,
              size: 28,
              radius: 7,
              backgroundColor:
                  isBeingDragged ? draggedPillBg : palette.iconContainer,
              strokeColor:
                  isBeingDragged ? palette.accentSignal : palette.inkPrimary,
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              ex?.name ?? item.exerciseId,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: palette.inkPrimary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: isBeingDragged ? draggedPillBg : palette.surfaceSubtle,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              '${item.targetSets}×${item.targetReps}',
              style: IronIQTheme.tabularNumeric.copyWith(
                fontSize: 11.5,
                color: isBeingDragged
                    ? palette.accentSignal
                    : palette.inkSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      maxChildSize: 0.95,
      builder: (ctx, scrollCtrl) {
        return Column(
          children: [
            Expanded(
              child: CustomScrollView(
                controller: scrollCtrl,
                scrollCacheExtent: const ScrollCacheExtent.pixels(2500),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                    sliver: SliverToBoxAdapter(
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
                          const SizedBox(height: 16),
                          Text(
                            widget.existingDay == null
                                ? 'New Training Day'
                                : 'Edit Training Day',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                              color: IronIQPalette.of(context).inkPrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Builder(
                            builder: (ctx) {
                              final p = IronIQPalette.of(ctx);
                              final draftDay = TrainingDayTemplate(
                                id: widget.existingDay?.id ?? 'draft',
                                name: _nameCtrl.text,
                                focus: _focusCtrl.text,
                                exercises: _exercises,
                                warmupCardio: _hasWarmup
                                    ? CardioBlock(
                                        id: 'w',
                                        phase: CardioPhase.warmup,
                                        type: _warmupType,
                                        targetMinutes: _warmupMins,
                                      )
                                    : null,
                                postCardio: _hasPost
                                    ? CardioBlock(
                                        id: 'p',
                                        phase: CardioPhase.cooldown,
                                        type: _postType,
                                        targetMinutes: _postMins,
                                      )
                                    : null,
                              );
                              final dur = const HypertrophyScienceEngine()
                                  .estimateDayDuration(draftDay);
                              final cardioParts = <String>[
                                if (dur.warmupCardioMinutes > 0)
                                  '+ ${dur.warmupCardioMinutes}m warm-up',
                                if (dur.postCardioMinutes > 0)
                                  '+ ${dur.postCardioMinutes}m post-cardio',
                              ];
                              return Wrap(
                                key: const Key('day-editor-duration-preview'),
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  _RoutineBadgeChip(
                                    label: '~${dur.liftingMinutes}m lifting',
                                    bg: p.surfaceSubtle,
                                    fg: p.inkPrimary,
                                  ),
                                  if (cardioParts.isNotEmpty)
                                    _RoutineBadgeChip(
                                      label: cardioParts.join(' · '),
                                      bg: p.semanticInfoTint,
                                      fg: p.semanticInfo,
                                    ),
                                  if (dur.supersetPairCount > 0)
                                    _RoutineBadgeChip(
                                      label:
                                          '${dur.supersetPairCount} superset ${dur.supersetPairCount == 1 ? 'pair' : 'pairs'}',
                                      bg: p.accentSignalTint,
                                      fg: p.accentSignal,
                                    ),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            key: const Key('day-name-input'),
                            controller: _nameCtrl,
                            style: const TextStyle(fontSize: 15.5),
                            decoration: InputDecoration(
                              labelText: 'Day Name (e.g. Upper Body A)',
                              errorText: _dayNameError,
                            ),
                            onChanged: (_) {
                              if (_dayNameError != null) {
                                setState(() => _dayNameError = null);
                              }
                            },
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _focusCtrl,
                            style: const TextStyle(fontSize: 15.5),
                            decoration: const InputDecoration(
                              labelText: 'Focus (e.g. Chest, Back & Delts)',
                            ),
                          ),
                          const SizedBox(height: 14),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Warm-Up Cardio',
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              _hasWarmup
                                  ? '${_warmupType.label} · $_warmupMins min'
                                  : 'Off',
                              style: IronIQTheme.bodySecondary.copyWith(
                                color: IronIQPalette.of(context).inkSecondary,
                              ),
                            ),
                            value: _hasWarmup,
                            onChanged: (v) => setState(() => _hasWarmup = v),
                          ),
                          if (_hasWarmup)
                            Row(
                              children: [
                                Expanded(
                                  child: DropdownButtonFormField<CardioType>(
                                    initialValue: _warmupType,
                                    isExpanded: true,
                                    decoration:
                                        const InputDecoration(isDense: true),
                                    items: CardioType.values
                                        .map(
                                          (t) => DropdownMenuItem(
                                            value: t,
                                            child: Text(
                                              t.label,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: (v) {
                                      if (v != null) {
                                        setState(() => _warmupType = v);
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 6),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _warmupMins > 1
                                      ? () => setState(() => _warmupMins--)
                                      : null,
                                  icon:
                                      const Icon(Icons.remove_circle_outline),
                                ),
                                Text(
                                  '${_warmupMins}m',
                                  style: IronIQTheme.tabularNumeric.copyWith(
                                    fontSize: 15,
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _warmupMins < 120
                                      ? () => setState(() => _warmupMins++)
                                      : null,
                                  icon: const Icon(Icons.add_circle_outline),
                                ),
                              ],
                            ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Post-Workout Cardio',
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              _hasPost
                                  ? '${_postType.label} · $_postMins min'
                                  : 'Off',
                              style: IronIQTheme.bodySecondary.copyWith(
                                color: IronIQPalette.of(context).inkSecondary,
                              ),
                            ),
                            value: _hasPost,
                            onChanged: (v) => setState(() => _hasPost = v),
                          ),
                          if (_hasPost)
                            Row(
                              children: [
                                Expanded(
                                  child: DropdownButtonFormField<CardioType>(
                                    initialValue: _postType,
                                    isExpanded: true,
                                    decoration:
                                        const InputDecoration(isDense: true),
                                    items: CardioType.values
                                        .map(
                                          (t) => DropdownMenuItem(
                                            value: t,
                                            child: Text(
                                              t.label,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: (v) {
                                      if (v != null) {
                                        setState(() => _postType = v);
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 6),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _postMins > 1
                                      ? () => setState(() => _postMins--)
                                      : null,
                                  icon:
                                      const Icon(Icons.remove_circle_outline),
                                ),
                                Text(
                                  '${_postMins}m',
                                  style: IronIQTheme.tabularNumeric.copyWith(
                                    fontSize: 15,
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _postMins < 120
                                      ? () => setState(() => _postMins++)
                                      : null,
                                  icon: const Icon(Icons.add_circle_outline),
                                ),
                              ],
                            ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'EXERCISES (${_exercises.length})',
                                  style: IronIQTheme.eyebrowLabel.copyWith(
                                    color: IronIQPalette.of(context).inkMuted,
                                  ),
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: _pickExercise,
                                icon: const Icon(Icons.add_rounded, size: 17),
                                label: const Text('Add Exercise'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                    sliver: SliverCollapsibleReorderList(
                      itemCount: _exercises.length,
                      itemIdBuilder: (i) => _exercises[i].exerciseId,
                      compactRowHeight: 54.0,
                      compactBottomMargin: 8.0,
                      autoScrollerVelocityScalar: 50.0,
                      onReorder: (oldIndex, newIndex) {
                        setState(() {
                          if (oldIndex < 0 ||
                              oldIndex >= _exercises.length ||
                              newIndex < 0 ||
                              newIndex >= _exercises.length ||
                              oldIndex == newIndex) {
                            return;
                          }
                          final moved = _exercises.removeAt(oldIndex);
                          _exercises.insert(newIndex, moved);
                        });
                      },
                      proxyBuilder: (ctx, i) {
                        final item = _exercises[i];
                        final ex = widget.store.exerciseById(item.exerciseId);
                        return _buildCompactRoutineExerciseCard(
                          ctx,
                          item,
                          ex,
                          isBeingDragged: true,
                        );
                      },
                      itemBuilder: (ctx, i, isReorderMode, isBeingDragged) {
                        final item = _exercises[i];
                        final ex = widget.store.exerciseById(item.exerciseId);
                        final palette = IronIQPalette.of(ctx);

                        if (isReorderMode) {
                          return AnimatedSize(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            child: _buildCompactRoutineExerciseCard(
                              ctx,
                              item,
                              ex,
                              isBeingDragged: isBeingDragged,
                            ),
                          );
                        }

                        return AnimatedSize(
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: palette.cardDecoration(),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    if (_exercises.length > 1)
                                      CollapsibleReorderDragHandle(
                                        index: i,
                                        child: SizedBox(
                                          key: Key(
                                            'routine-drag-handle-${item.exerciseId}',
                                          ),
                                          width: 44,
                                          height: 44,
                                          child: Center(
                                            child: Icon(
                                              Icons.drag_indicator_rounded,
                                              size: 20,
                                              color: palette.inkMuted,
                                            ),
                                          ),
                                        ),
                                      ),
                                    Expanded(
                                      child: Text(
                                        ex?.name ?? item.exerciseId,
                                        style: const TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Remove exercise',
                                      onPressed: () => setState(
                                        () => _exercises.removeAt(i),
                                      ),
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 19,
                                      ),
                                    ),
                                  ],
                                ),
                                if (ex != null)
                                  Builder(
                                    builder: (context) {
                                      final prof = widget.store.userProfile;
                                      final isExcl = isExerciseContraindicated(
                                        ex,
                                        excludedPatterns: prof.excludedPatterns,
                                        excludedExerciseIds:
                                            prof.excludedExerciseIds,
                                      );
                                      final adj = widget.store
                                          .injuryAdjustmentForExercise(ex.id);
                                      if (!isExcl && !adj.isAffected) {
                                        return const SizedBox.shrink();
                                      }
                                      return Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 6),
                                        child: Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            if (isExcl)
                                              _RoutineBadgeChip(
                                                key: Key(
                                                  'day-ex-excluded-${item.exerciseId}',
                                                ),
                                                label: 'Excluded by Guardrail',
                                                bg: palette.semanticDangerTint,
                                                fg: palette.semanticDanger,
                                              ),
                                            if (adj.isAffected)
                                              _RoutineBadgeChip(
                                                key: Key(
                                                  'day-ex-injury-${item.exerciseId}',
                                                ),
                                                label: adj.headline,
                                                bg: adj.triggeringInjury
                                                            ?.severityZone ==
                                                        SeverityZone.severe
                                                    ? palette.semanticDangerTint
                                                    : palette
                                                        .semanticWarningTint,
                                                fg: adj.triggeringInjury
                                                            ?.severityZone ==
                                                        SeverityZone.severe
                                                    ? palette.semanticDanger
                                                    : palette.semanticWarning,
                                              ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'Sets:',
                                          style: IronIQTheme.bodySecondary
                                              .copyWith(
                                            color: palette.inkSecondary,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Decrease sets',
                                          onPressed: item.targetSets > 1
                                              ? () => setState(() {
                                                    _exercises[i] =
                                                        item.copyWith(
                                                      targetSets:
                                                          item.targetSets - 1,
                                                    );
                                                  })
                                              : null,
                                          icon: const Icon(
                                            Icons.remove_circle_outline,
                                            size: 20,
                                          ),
                                        ),
                                        Text(
                                          '${item.targetSets}',
                                          style: IronIQTheme.tabularNumeric
                                              .copyWith(
                                            fontSize: 15,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Increase sets',
                                          onPressed: item.targetSets < 12
                                              ? () => setState(() {
                                                    _exercises[i] =
                                                        item.copyWith(
                                                      targetSets:
                                                          item.targetSets + 1,
                                                    );
                                                  })
                                              : null,
                                          icon: const Icon(
                                            Icons.add_circle_outline,
                                            size: 20,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'Reps:',
                                          style: IronIQTheme.bodySecondary
                                              .copyWith(
                                            color: palette.inkSecondary,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Decrease reps',
                                          onPressed: item.targetReps > 1
                                              ? () => setState(() {
                                                    _exercises[i] =
                                                        item.copyWith(
                                                      targetReps:
                                                          item.targetReps - 1,
                                                    );
                                                  })
                                              : null,
                                          icon: const Icon(
                                            Icons.remove_circle_outline,
                                            size: 20,
                                          ),
                                        ),
                                        Text(
                                          '${item.targetReps}',
                                          style: IronIQTheme.tabularNumeric
                                              .copyWith(
                                            fontSize: 15,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Increase reps',
                                          onPressed: item.targetReps < 50
                                              ? () => setState(() {
                                                    _exercises[i] =
                                                        item.copyWith(
                                                      targetReps:
                                                          item.targetReps + 1,
                                                    );
                                                  })
                                              : null,
                                          icon: const Icon(
                                            Icons.add_circle_outline,
                                            size: 20,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      'Superset:',
                                      style: IronIQTheme.bodySecondary.copyWith(
                                        fontSize: 12,
                                        color: palette.inkSecondary,
                                      ),
                                    ),
                                    for (final group in <String?>[
                                      null,
                                      'A',
                                      'B',
                                      'C',
                                      'D',
                                      if (item.supersetGroupId != null &&
                                          item.supersetGroupId!
                                              .trim()
                                              .isNotEmpty &&
                                          !const ['A', 'B', 'C', 'D'].contains(
                                            item.supersetGroupId!.trim(),
                                          ))
                                        item.supersetGroupId!.trim(),
                                    ])
                                      ChoiceChip(
                                        key: Key(
                                          group == null
                                              ? 'day-ex-ss-${item.exerciseId}-off'
                                              : 'day-ex-ss-${item.exerciseId}-$group',
                                        ),
                                        visualDensity: VisualDensity.compact,
                                        label: Text(
                                          group ?? 'Off',
                                          style: const TextStyle(fontSize: 11.5),
                                        ),
                                        selected:
                                            item.supersetGroupId?.trim() ==
                                                group,
                                        onSelected: (_) => setState(() {
                                          _exercises[i] = group == null
                                              ? item.copyWith(
                                                  clearSupersetGroupId: true,
                                                )
                                              : item.copyWith(
                                                  supersetGroupId: group,
                                                );
                                        }),
                                      ),
                                    FilterChip(
                                      key: Key(
                                        'day-ex-drop-${item.exerciseId}',
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      label: const Text(
                                        'Drop Set (+1)',
                                        style: TextStyle(fontSize: 11.5),
                                      ),
                                      selected: item.finalSetDrop,
                                      onSelected: (v) => setState(() {
                                        _exercises[i] =
                                            item.copyWith(finalSetDrop: v);
                                      }),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                10,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 18,
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('save-day-btn'),
                  onPressed: _save,
                  child: const Text('Save Training Day'),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RoutineExercisePickerSheet extends StatefulWidget {
  const _RoutineExercisePickerSheet({
    required this.store,
    required this.existingIds,
  });

  final GymStore store;
  final Set<String> existingIds;

  @override
  State<_RoutineExercisePickerSheet> createState() =>
      _RoutineExercisePickerSheetState();
}

class _RoutineExercisePickerSheetState
    extends State<_RoutineExercisePickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Widget _buildHighlightedTitle(
    BuildContext context,
    String title,
    String query, {
    required bool muted,
  }) {
    final p = IronIQPalette.of(context);
    final baseStyle = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      color: muted ? p.inkMuted : p.inkPrimary,
    );
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }
    final match = FuzzySearch.match(trimmed, title);
    if (match == null || match.matchedIndices.isEmpty) {
      return Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }
    final spans = <TextSpan>[];
    var i = 0;
    while (i < title.length) {
      final isHit = match.matchedIndices.contains(i);
      var j = i + 1;
      while (j < title.length && match.matchedIndices.contains(j) == isHit) {
        j++;
      }
      final segment = title.substring(i, j);
      spans.add(
        TextSpan(
          text: segment,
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
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    final results = widget.store.searchExercises(query: _query);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.82,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (ctx, scrollCtrl) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Add Exercise',
                        style: IronIQTheme.cardTitle.copyWith(
                          color: palette.inkPrimary,
                        ),
                      ),
                    ),
                    Text(
                      '${results.length} found',
                      style: IronIQTheme.bodySecondary.copyWith(
                        color: palette.inkMuted,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('routine-add-exercise-search'),
                  controller: _searchCtrl,
                  onChanged: (value) => setState(() => _query = value),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Search exercises (e.g. 45 clfp)...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            tooltip: 'Clear search',
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                            icon: const Icon(Icons.close_rounded, size: 18),
                          )
                        : null,
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: results.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No exercises match "${_query.trim()}".',
                        textAlign: TextAlign.center,
                        style: IronIQTheme.bodySecondary.copyWith(
                          color: palette.inkSecondary,
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: scrollCtrl,
                    padding: EdgeInsets.fromLTRB(
                      16,
                      4,
                      16,
                      MediaQuery.of(ctx).viewInsets.bottom + 16,
                    ),
                    itemCount: results.length,
                    itemBuilder: (ctx, i) {
                      final ex = results[i];
                      final alreadyAdded = widget.existingIds.contains(ex.id);
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: palette.cardDecoration(
                          color: alreadyAdded
                              ? palette.surfaceSubtle
                              : palette.surfaceCard,
                        ),
                        child: Material(
                          type: MaterialType.transparency,
                          borderRadius: BorderRadius.circular(16),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            key: Key('routine-pick-exercise-${ex.id}'),
                            enabled: !alreadyAdded,
                            leading: palette.equipmentBadge(
                              ex.equipment,
                              size: 36,
                            ),
                            title: _buildHighlightedTitle(
                              ctx,
                              ex.name,
                              _query,
                              muted: alreadyAdded,
                            ),
                            subtitle: Text(
                              '${ex.primaryMuscle.label} · ${ex.equipment.label}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: IronIQTheme.bodySecondary.copyWith(
                                color: palette.inkSecondary,
                              ),
                            ),
                            trailing: alreadyAdded
                                ? Text(
                                    'Added',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: palette.semanticSuccess,
                                    ),
                                  )
                                : Icon(
                                    Icons.add_circle_outline_rounded,
                                    color: palette.accentSignal,
                                    size: 24,
                                  ),
                            onTap: alreadyAdded
                                ? null
                                : () => Navigator.of(ctx).pop(ex),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _RoutineBadgeChip extends StatelessWidget {
  const _RoutineBadgeChip({
    super.key,
    required this.label,
    required this.bg,
    required this.fg,
  });

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: IronIQTheme.tabularNumeric.copyWith(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}


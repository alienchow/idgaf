import 'package:material_ui/material_ui.dart';

import '../engine/progression_engine.dart';
import '../models/models.dart';
import '../state/gym_store.dart';
import '../storage/app_storage.dart';
import '../theme/ironiq_theme.dart';
import 'exercise_picker_sheet.dart';
import 'plate_loader_sheet.dart';
import 'workout_drag_reorder.dart';
import 'youtube_form_sheet.dart';

/// Quarter-kilo-aware weight formatter so `1.25 kg` isolation cable loads
/// (`1.25`, `6.25`, `8.75`, `11.25 kg`) never round to `.3` / `.8` on Active
/// Workout cards or corrupt `_OneThumbAdjustSheet` on re-open.
String _formatGymWeight(double kg, WeightUnit unit) {
  if (unit == WeightUnit.lb) {
    return unit.formatWeight(kg);
  }
  if (!kg.isFinite) return '0';
  if ((kg - kg.roundToDouble()).abs() < 0.005) {
    return kg.round().toString();
  }
  if (((kg * 10) - (kg * 10).roundToDouble()).abs() < 0.005) {
    return kg.toStringAsFixed(1);
  }
  return kg.toStringAsFixed(2);
}

/// Storyboard A Braun Paper Ledger Active Exercise Card.
/// Flat `#FFFFFF` card (`16dp` radius, `1px` `#E5E3DC` hairline), minimalist
/// equipment vector icon badge, calm Things 3 `56dp` set rows, per-exercise AI
/// toggle, science-backed warm-up ramp rows, and a One-Thumb Adjust Weight &
/// Reps bottom sheet with live AI stat-diff arrows.
class ActiveExerciseCard extends StatefulWidget {
  const ActiveExerciseCard({
    super.key,
    required this.store,
    required this.exercise,
    required this.log,
    required this.restRemainingSeconds,
    required this.restTotalSeconds,
    required this.restRunning,
    required this.onStartRest,
    required this.onResetRest,
    required this.onSetCompleted,
    this.showDragHandle = false,
    this.dragIndex,
    this.isReorderMode = false,
    this.isBeingDragged = false,
    this.supersetGroupId,
    this.finalSetDrop = false,
    this.hasFloatingRestOverlay = false,
  });

  final GymStore store;
  final Exercise exercise;
  final WorkoutExerciseLog log;
  final int restRemainingSeconds;
  final int restTotalSeconds;
  final bool restRunning;
  final VoidCallback onStartRest;
  final VoidCallback onResetRest;
  final ValueChanged<SetEntry> onSetCompleted;
  final bool showDragHandle;
  final int? dragIndex;
  final bool isReorderMode;
  final bool isBeingDragged;
  final String? supersetGroupId;
  final bool finalSetDrop;
  final bool hasFloatingRestOverlay;

  @override
  State<ActiveExerciseCard> createState() => _ActiveExerciseCardState();
}

class _ActiveExerciseCardState extends State<ActiveExerciseCard> {
  int get _activeDesiredReps {
    final pendingWorking =
        widget.log.sets.where((s) => !s.isWarmup && !s.completed);
    if (pendingWorking.isNotEmpty) return pendingWorking.first.targetReps;
    final working = widget.log.sets.where((s) => !s.isWarmup);
    if (working.isNotEmpty) return working.last.targetReps;
    if (widget.log.sets.isNotEmpty) return widget.log.sets.last.targetReps;
    return widget.exercise.defaultRepRangeMin;
  }

  Future<void> _openBusyGymSwapSheet(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _BusyGymSwapSheet(
        store: widget.store,
        exercise: widget.exercise,
        log: widget.log,
        desiredReps: _activeDesiredReps,
      ),
    );
  }

  Future<void> _confirmRemoveExercise(BuildContext context) async {
    final completed = widget.log.completedWorkingSets;
    final palette = IronIQPalette.of(context);
    final exerciseName = widget.exercise.name;
    final store = widget.store;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final hasRestOverlay = widget.hasFloatingRestOverlay;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('confirm-remove-active-exercise-dialog'),
        scrollable: true,
        title: Text('Remove $exerciseName?'),
        content: Text(
          completed > 0
              ? 'You already completed $completed working ${completed == 1 ? 'set' : 'sets'}. Removing it only affects today\'s workout and will not change your saved routine.'
              : 'Remove $exerciseName from today\'s workout? Your saved routine will not be changed.',
        ),
        actions: [
          TextButton(
            key: const Key('cancel-remove-active-exercise-btn'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-remove-active-exercise-btn'),
            style: FilledButton.styleFrom(
              backgroundColor: palette.semanticDanger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final snapshot =
        await store.removeExerciseFromActiveSessionWithUndo(widget.log.exerciseId);
    if (snapshot == null || messenger == null) return;

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 6),
          behavior: hasRestOverlay ? SnackBarBehavior.floating : null,
          margin: hasRestOverlay
              ? EdgeInsets.fromLTRB(16, 0, 16, 84 + bottomPadding)
              : null,
          content: Text('Removed $exerciseName'),
          action: SnackBarAction(
            key: const Key('undo-remove-active-exercise-btn'),
            label: 'Undo',
            onPressed: () {
              store.restoreRemovedActiveExercise(snapshot);
            },
          ),
        ),
      );
  }

  Future<void> _showAdjustSetSheet(
    BuildContext context,
    SetEntry setEntry, {
    required int displayNumber,
    required bool isAiActive,
  }) async {
    final unit = widget.store.weightUnit;
    final canDelete = setEntry.isWarmup || widget.log.totalWorkingSets > 1;
    final result = await showModalBottomSheet<_EditSetResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _OneThumbAdjustSheet(
        store: widget.store,
        exercise: widget.exercise,
        setEntry: setEntry,
        unit: unit,
        displayNumber: displayNumber,
        isAiActive: isAiActive,
        canDelete: canDelete,
      ),
    );

    if (result == null || !mounted) return;
    if (result.deleteSet) {
      await widget.store.removeSetFromActiveExercise(
        widget.log.exerciseId,
        setEntry.id,
      );
      return;
    }

    SetEntry liveSet = setEntry;
    final liveSession = widget.store.activeSession;
    if (liveSession != null) {
      for (final exLog in liveSession.exercises) {
        if (exLog.exerciseId == widget.log.exerciseId) {
          for (final s in exLog.sets) {
            if (s.id == setEntry.id) {
              liveSet = s;
              break;
            }
          }
          break;
        }
      }
    }

    final parsedWeight = double.tryParse(result.weightText);
    final newWeightKg = parsedWeight != null && parsedWeight.isFinite
        ? unit.toKg(parsedWeight).clamp(0.0, 1000.0)
        : liveSet.weightKg;
    final parsedReps = int.tryParse(result.repsText)?.clamp(1, 100) ??
        (liveSet.actualReps ?? liveSet.targetReps);

    final weightWasEdited = !result.applyToAllPending &&
        (newWeightKg - liveSet.weightKg).abs() > 0.01;
    final repsChanged = parsedReps != liveSet.targetReps;
    final allowAiRepScaling = isAiActive && !liveSet.isWarmup;

    if (allowAiRepScaling &&
        displayNumber == 1 &&
        result.applyToAllPending &&
        repsChanged &&
        !setEntry.completed) {
      await widget.store.updateDesiredRepsInActiveSession(
        widget.log.exerciseId,
        parsedReps,
      );
      if (result.rpe != setEntry.rpe ||
          result.comment != (setEntry.comment ?? '')) {
        await widget.store.updateActiveSet(
          exerciseId: widget.log.exerciseId,
          setId: setEntry.id,
          rpe: result.rpe,
          clearRpe: result.rpe == null,
          comment: result.comment,
        );
      }
    } else if (allowAiRepScaling &&
        !setEntry.completed &&
        repsChanged &&
        !weightWasEdited) {
      await widget.store.updateSetDesiredReps(
        exerciseId: widget.log.exerciseId,
        setId: setEntry.id,
        desiredReps: parsedReps,
      );
      if (result.rpe != setEntry.rpe ||
          result.comment != (setEntry.comment ?? '')) {
        await widget.store.updateActiveSet(
          exerciseId: widget.log.exerciseId,
          setId: setEntry.id,
          rpe: result.rpe,
          clearRpe: result.rpe == null,
          comment: result.comment,
        );
      }
    } else {
      await widget.store.updateActiveSet(
        exerciseId: widget.log.exerciseId,
        setId: setEntry.id,
        weightKg: newWeightKg,
        targetReps: setEntry.completed ? null : parsedReps,
        actualReps: setEntry.completed ? parsedReps : null,
        rpe: result.rpe,
        clearRpe: result.rpe == null,
        comment: result.comment,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    final store = widget.store;
    final unit = store.weightUnit;
    final desiredReps = _activeDesiredReps;
    final prediction = store.predictForExercise(
      widget.log.exerciseId,
      desiredReps: desiredReps,
    );
    final agentOverride = store.agentOverrides[widget.log.exerciseId];
    final globalAiOn = store.aiRecommendationsEnabled;
    final isExerciseAiDisabled =
        store.activeSessionAiDisabledExerciseIds.contains(widget.exercise.id);
    final isAiActive = globalAiOn && !isExerciseAiDisabled;
    final completedSets = widget.log.completedWorkingSets;
    final totalWorkingSets = widget.log.totalWorkingSets;
    final allComplete = totalWorkingSets > 0 && completedSets == totalWorkingSets;
    final swappedFromEx = widget.log.swappedFromExerciseId != null
        ? store.exerciseById(widget.log.swappedFromExerciseId!)
        : null;
    final warmupRationale =
        store.activeSessionWarmupRationales[widget.exercise.id];
    final hasWarmups = widget.log.sets.any((s) => s.isWarmup);

    final prevNumbers = store.previousWorkoutNumbersFor(
      widget.log.exerciseId,
      fallbackReps: desiredReps,
    );
    final sequentialTargets = store.activeSessionSetTargets[widget.exercise.id];

    String? badgeForWorkingSet(SetEntry setEntry) {
      if (!isAiActive) return null;
      if (agentOverride != null) return 'Agent';
      if (widget.exercise.isBodyweight || setEntry.weightKg <= 0) return null;
      if (prevNumbers.hasHistory && prevNumbers.weightKg > 0) {
        final snappedPrevKg = store.snapWeightKgFor(
          widget.exercise,
          prevNumbers.weightKg,
        );
        final baselineKg =
            snappedPrevKg > 0 ? snappedPrevKg : prevNumbers.weightKg;
        final delta = setEntry.weightKg - baselineKg;
        if (delta >= 0.25) {
          return 'AI +${_formatGymWeight(delta, unit)}';
        }
        if (delta <= -0.25) {
          return 'AI -${_formatGymWeight(delta.abs(), unit)}';
        }
      }
      return 'AI';
    }

    var warmupCounter = 0;
    var workingCounter = 0;
    final indexedSets = widget.log.sets.map((s) {
      if (s.isWarmup) {
        warmupCounter += 1;
        return (set: s, displayNumber: warmupCounter);
      }
      workingCounter += 1;
      return (set: s, displayNumber: workingCounter);
    }).toList();

    if (widget.isReorderMode) {
      return AnimatedSize(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: _buildCompactDragCard(
          context: context,
          palette: palette,
          allComplete: allComplete,
          totalWorkingSets: totalWorkingSets,
          desiredReps: desiredReps,
        ),
      );
    }

    Widget buildExpandedDragHandle() {
      final handleVisual = Semantics(
        label: 'Hold and drag to reorder ${widget.exercise.name}',
        child: SizedBox(
          key: Key('drag-handle-${widget.log.exerciseId}'),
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
      );
      if (widget.dragIndex != null) {
        return CollapsibleReorderDragHandle(
          index: widget.dragIndex!,
          child: handleVisual,
        );
      }
      return handleVisual;
    }

    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: Container(
        key: Key('exercise-card-${widget.log.exerciseId}'),
        margin: const EdgeInsets.only(bottom: 14),
        decoration: palette.cardDecoration(
          borderColor: allComplete
              ? palette.semanticSuccess.withValues(alpha: 0.4)
              : palette.borderHairline,
        ),
        padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Clean Exercise Header: Drag Handle + Vector Icon Badge + Full-Width Title + Remove
            Row(
              children: [
                if (widget.showDragHandle) buildExpandedDragHandle(),
                Expanded(
                child: InkWell(
                  key: Key('video-btn-${widget.log.exerciseId}'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => showYoutubeFormSheet(context, widget.exercise),
                  child: Semantics(
                    button: true,
                    label: 'Watch form video for ${widget.exercise.name}',
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          IronIQPalette.of(context).equipmentBadge(
                            widget.exercise.equipment,
                            size: 36,
                            backgroundColor: allComplete
                                ? IronIQPalette.of(context).semanticSuccessTint
                                : IronIQPalette.of(context).iconContainer,
                            strokeColor: allComplete
                                ? IronIQPalette.of(context).semanticSuccess
                                : IronIQPalette.of(context).inkPrimary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.exercise.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: IronIQTheme.cardTitle,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Target: $totalWorkingSets × $desiredReps · ${widget.exercise.equipment.label}',
                                  key: Key('ml-target-${widget.log.exerciseId}'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: IronIQTheme.bodySecondary.copyWith(
                                    color: palette.inkSecondary,
                                    fontSize: 13,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if ((store.activeSession?.exercises.length ?? 0) > 1)
                IconButton(
                  key: Key('remove-active-exercise-${widget.log.exerciseId}'),
                  tooltip: 'Remove ${widget.exercise.name} from today',
                  onPressed: () => _confirmRemoveExercise(context),
                  style: IconButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: palette.inkMuted,
                  ),
                  icon: const Icon(Icons.close_rounded, size: 19),
                ),
            ],
          ),
          const SizedBox(height: 6),
          // Compact AI Toggle + Busy-Gym Swap action row
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Per-Exercise AI Toggle pill (Braun hairline style)
              Tooltip(
                message: !globalAiOn
                    ? 'Global AI recommendations are off'
                    : (isAiActive
                        ? 'Turn off AI for ${widget.exercise.name} (revert to previous workout)'
                        : 'Turn on AI for ${widget.exercise.name}'),
                child: Semantics(
                  button: true,
                  toggled: isAiActive,
                  enabled: globalAiOn,
                  label: !globalAiOn
                      ? 'AI Off for ${widget.exercise.name}'
                      : (isAiActive
                          ? 'AI On for ${widget.exercise.name}'
                          : 'Previous workout numbers for ${widget.exercise.name}'),
                  child: InkWell(
                    key: Key('toggle-exercise-ai-${widget.exercise.id}'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: globalAiOn
                        ? () => store.toggleActiveExerciseAi(
                              widget.exercise.id,
                              isExerciseAiDisabled,
                            )
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 32),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: isAiActive
                              ? palette.accentSignalTint
                              : palette.surfaceSubtle,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: isAiActive
                                ? palette.accentSignal.withValues(alpha: 0.35)
                                : palette.borderHairline,
                            width: 1.0,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              !globalAiOn
                                  ? Icons.auto_awesome_outlined
                                  : (isAiActive
                                      ? Icons.auto_awesome_rounded
                                      : Icons.history_rounded),
                              size: 13,
                              color: !globalAiOn
                                  ? palette.inkMuted
                                  : (isAiActive
                                      ? palette.accentSignal
                                      : palette.inkSecondary),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              !globalAiOn
                                  ? 'AI Off'
                                  : (isAiActive ? 'AI On' : 'Prev'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: !globalAiOn
                                    ? palette.inkMuted
                                    : (isAiActive
                                        ? palette.accentSignal
                                        : palette.inkSecondary),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // Busy Gym / Equipment Taken Swap button
              Tooltip(
                message:
                    'Equipment taken? Swap ${widget.exercise.name} for today',
                child: Semantics(
                  button: true,
                  label: 'Swap ${widget.exercise.name} for today',
                  child: InkWell(
                    key: Key('swap-btn-${widget.log.exerciseId}'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => _openBusyGymSwapSheet(context),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Container(
                        constraints: const BoxConstraints(
                          minHeight: 32,
                          minWidth: 44,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: palette.surfaceSubtle,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: palette.borderHairline,
                            width: 1.0,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.swap_horiz_rounded,
                              size: 15,
                              color: palette.inkSecondary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Swap',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: palette.inkSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),

          // Tappable Base Weight & Optimal Plate Breakdown chip (plate-loaded lifts only)
          if (store.isPlateLoadedExercise(widget.exercise))
            Builder(
              builder: (ctx) {
                final pendingWorking = widget.log.sets
                    .where((s) => !s.isWarmup && !s.completed)
                    .toList();
                final allWorking =
                    widget.log.sets.where((s) => !s.isWarmup).toList();
                final refWeightKg = pendingWorking.isNotEmpty
                    ? pendingWorking.first.weightKg
                    : (allWorking.isNotEmpty
                        ? allWorking.first.weightKg
                        : store.effectiveBaseWeightKg(widget.exercise));
                final plan = store.plateLoadPlanFor(
                  widget.exercise,
                  refWeightKg,
                  unit: unit,
                );
                if (plan == null) return const SizedBox.shrink();
                final isCustom = store.hasCustomBaseWeight(widget.exercise.id);
                final baseStr =
                    '${plan.baseLabel} ${formatPlateWeight(plan.baseWeightKg)} ${plan.unitLabel}';
                final approxSuffix = plan.isExactMatch
                    ? ''
                    : ' (~${formatPlateWeight(plan.totalWeightKg)} ${plan.unitLabel})';
                final chipText = plan.isEmptyBaseOnly
                    ? '$baseStr · Empty$approxSuffix'
                    : '$baseStr · ${plan.shortPlatesLabel}$approxSuffix';
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Semantics(
                    button: true,
                    label:
                        'Configure ${plan.baseLabel} base weight for ${widget.exercise.name}: $chipText',
                    child: InkWell(
                      key: Key(
                        'plate-breakdown-chip-${widget.log.exerciseId}',
                      ),
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => showBaseWeightEditorSheet(
                        context,
                        store: store,
                        exercise: widget.exercise,
                        previewTotalWeightKg: refWeightKg,
                      ),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 44),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: palette.bgCanvas,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isCustom
                                ? palette.semanticInfo.withValues(alpha: 0.4)
                                : palette.borderHairline,
                            width: 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.fitness_center_rounded,
                              size: 14,
                              color: isCustom
                                  ? palette.semanticInfo
                                  : palette.inkSecondary,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                chipText,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: IronIQTheme.tabularNumeric.copyWith(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: palette.inkPrimary,
                                ),
                              ),
                            ),
                            if (isCustom) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: palette.semanticInfoTint,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  'Custom',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: palette.semanticInfo,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(width: 6),
                            Icon(
                              Icons.tune_rounded,
                              size: 14,
                              color: palette.inkMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),

          // Superset & Final-Set Drop badges
          if ((widget.supersetGroupId != null &&
                  widget.supersetGroupId!.trim().isNotEmpty) ||
              widget.finalSetDrop) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (widget.supersetGroupId != null &&
                    widget.supersetGroupId!.trim().isNotEmpty)
                  Container(
                    key: Key('active-ex-superset-${widget.log.exerciseId}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: palette.semanticInfoTint,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'Superset ${widget.supersetGroupId!.trim()}',
                      style: IronIQTheme.tabularNumeric.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: palette.semanticInfo,
                      ),
                    ),
                  ),
                if (widget.finalSetDrop)
                  Container(
                    key: Key('active-ex-drop-${widget.log.exerciseId}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: palette.accentSignalTint,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'Drop Set (+1)',
                      style: IronIQTheme.tabularNumeric.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: palette.accentSignal,
                      ),
                    ),
                  ),
              ],
            ),
          ],

          // Inline Injury Guard chip (1-tap access to joint-safe Busy Gym Backups)
          Builder(
            builder: (ctx) {
              final injuryAdj =
                  store.injuryAdjustmentForExercise(widget.log.exerciseId);
              if (!injuryAdj.isAffected) return const SizedBox.shrink();
              final (Color chipBg, Color chipFg) =
                  injuryAdj.loadMultiplier <= 0.55
                      ? (palette.semanticDangerTint, palette.semanticDanger)
                      : injuryAdj.avoidRecommended
                          ? (
                              palette.semanticWarningTint,
                              palette.semanticWarning,
                            )
                          : (palette.semanticInfoTint, palette.semanticInfo);
              final actionLabel =
                  injuryAdj.avoidRecommended ? 'Swap' : 'Alternatives';
              return Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Material(
                  key: Key('active-ex-injury-guard-${widget.log.exerciseId}'),
                  color: chipBg,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(color: chipFg.withValues(alpha: 0.35)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _openBusyGymSwapSheet(context),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.healing_rounded,
                              size: 16,
                              color: chipFg,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                injuryAdj.headline,
                                softWrap: true,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.3,
                                  fontWeight: FontWeight.w600,
                                  color: chipFg,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              actionLabel,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: chipFg,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.swap_horiz_rounded,
                              size: 15,
                              color: chipFg,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),

          // Quiet "Swapped for today · Restore" pill + AI Coach rationale
          if (widget.log.isSwappedForToday) ...[
            const SizedBox(height: 10),
            Container(
              key: Key('swapped-banner-${widget.log.exerciseId}'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: IronIQPalette.of(context).bgCanvas,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: IronIQPalette.of(context).borderHairline,
                  width: 1.0,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.swap_horiz_rounded,
                        size: 15,
                        color: IronIQPalette.of(context).inkSecondary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          swappedFromEx != null
                              ? 'Swapped for today · replaces ${swappedFromEx.name}'
                              : 'Swapped for today',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: IronIQPalette.of(context).inkSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InkWell(
                        key: Key('restore-swap-${widget.log.exerciseId}'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: () async {
                          final messenger = ScaffoldMessenger.maybeOf(context);
                          final bottomPadding =
                              MediaQuery.paddingOf(context).bottom;
                          final hasRestOverlay = widget.hasFloatingRestOverlay;
                          final restored = await store.restoreSwappedExercise(
                            widget.log.exerciseId,
                            includeWarmups: true,
                          );
                          if (!restored && messenger != null) {
                            messenger
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                SnackBar(
                                  behavior: hasRestOverlay
                                      ? SnackBarBehavior.floating
                                      : null,
                                  margin: hasRestOverlay
                                      ? EdgeInsets.fromLTRB(
                                          16,
                                          0,
                                          16,
                                          84 + bottomPadding,
                                        )
                                      : null,
                                  content: Text(
                                    '${swappedFromEx?.name ?? 'Original exercise'} is already in today\'s workout',
                                  ),
                                ),
                              );
                          }
                        },
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 36),
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          child: Text(
                            'Restore',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: IronIQPalette.of(context).accentSignal,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    prediction.rationale,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: IronIQPalette.of(context).inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (warmupRationale != null && warmupRationale.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              key: Key('warmup-rationale-${widget.exercise.id}'),
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: hasWarmups
                    ? palette.semanticWarningTint
                        .withValues(alpha: palette.isDark ? 0.45 : 0.65)
                    : palette.surfaceSubtle,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: hasWarmups
                      ? palette.semanticWarning.withValues(alpha: 0.25)
                      : palette.borderHairline,
                  width: 1.0,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1.5),
                    child: Icon(
                      hasWarmups
                          ? Icons.local_fire_department_outlined
                          : Icons.check_circle_outline_rounded,
                      size: 13.5,
                      color: hasWarmups
                          ? palette.semanticWarning
                          : palette.inkMuted,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      warmupRationale,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.3,
                        color: hasWarmups
                            ? palette.inkPrimary
                            : palette.inkSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 10),
          const Divider(),

          // 2. Calm Things 3 Set Rows (56dp min height, inset hairline dividers)
          ...indexedSets.asMap().entries.map((entry) {
            final idx = entry.key;
            final item = entry.value;
            final setEntry = item.set;
            final displayNum = item.displayNumber;
            final isWarmup = setEntry.isWarmup;
            final isLast = idx == indexedSets.length - 1;
            final isDone = setEntry.completed;
            final weightText =
                widget.exercise.isBodyweight && setEntry.weightKg == 0
                    ? 'BW'
                    : '${_formatGymWeight(setEntry.weightKg, unit)} ${unit.label}';
            final displayReps = isDone
                ? (setEntry.actualReps ?? setEntry.targetReps)
                : setEntry.targetReps;
            final warmupRestSec = setEntry.restSeconds ?? 60;
            final workingIndex = displayNum - 1;
            final SequentialSetTarget? seqTarget = (!isWarmup &&
                    isAiActive &&
                    sequentialTargets != null &&
                    workingIndex >= 0 &&
                    workingIndex < sequentialTargets.length)
                ? sequentialTargets[workingIndex]
                : null;
            String? fatigueBackoffLabel;
            if (seqTarget != null &&
                seqTarget.isBackoffForRepRange &&
                sequentialTargets != null &&
                sequentialTargets.isNotEmpty) {
              final anchorWeight = sequentialTargets.first.weightKg;
              final matchesAiBackoff =
                  (setEntry.weightKg - seqTarget.weightKg).abs() <= 0.01;
              if (matchesAiBackoff &&
                  seqTarget.weightKg + 0.01 < anchorWeight) {
                final oneStepDown = store.stepDownWeightKgFor(
                  widget.exercise,
                  anchorWeight,
                );
                final steps =
                    (seqTarget.weightKg + 0.01 < oneStepDown) ? 2 : 1;
                fatigueBackoffLabel =
                    steps > 1 ? 'Fatigue −2 steps' : 'Fatigue −1 step';
              }
            }

            return Column(
              children: [
                Container(
                  key: Key(
                    'set-row-${widget.log.exerciseId}-${setEntry.setNumber}',
                  ),
                  constraints: const BoxConstraints(minHeight: 56),
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      // Set number or warm-up W1/W2 badge
                      SizedBox(
                        width: 34,
                        child: isWarmup
                            ? Align(
                                alignment: Alignment.centerLeft,
                                child: Container(
                                  key: Key(
                                    'warmup-badge-${widget.log.exerciseId}-$displayNum',
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isDone
                                        ? palette.semanticSuccessTint
                                        : palette.semanticWarningTint,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: (isDone
                                              ? palette.semanticSuccess
                                              : palette.semanticWarning)
                                          .withValues(alpha: 0.35),
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Text(
                                    'W$displayNum',
                                    style: IronIQTheme.tabularNumeric.copyWith(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: isDone
                                          ? palette.semanticSuccess
                                          : palette.semanticWarning,
                                    ),
                                  ),
                                ),
                              )
                            : Text(
                                '$displayNum',
                                style: IronIQTheme.tabularNumeric.copyWith(
                                  fontSize: 14,
                                  color: isDone
                                      ? palette.semanticSuccess
                                      : palette.inkMuted,
                                ),
                              ),
                      ),

                      // Tappable load × reps + soft AI or Warm-up badge
                      Expanded(
                        child: Semantics(
                          button: true,
                          label: isWarmup
                              ? 'Adjust warm-up set $displayNum: $weightText by $displayReps reps'
                              : 'Adjust set $displayNum: $weightText by $displayReps reps',
                          child: InkWell(
                            key: Key(
                              'set-weight-btn-${widget.log.exerciseId}-${setEntry.setNumber}',
                            ),
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _showAdjustSetSheet(
                              context,
                              setEntry,
                              displayNumber: displayNum,
                              isAiActive: isAiActive,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 10,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        '$weightText × $displayReps',
                                        key: Key(
                                          'set-weight-${widget.log.exerciseId}-${setEntry.setNumber}',
                                        ),
                                        style: IronIQTheme.tabularNumeric
                                            .copyWith(
                                          fontSize: isWarmup ? 15 : 16,
                                          color: isWarmup
                                              ? palette.inkSecondary
                                              : palette.inkPrimary,
                                        ),
                                      ),
                                      if (isWarmup)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: palette.surfaceSubtle,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            'Warm-up · ${warmupRestSec}s',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                              color: palette.semanticWarning,
                                            ),
                                          ),
                                        )
                                      else if (badgeForWorkingSet(setEntry)
                                          case final setBadge?)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: agentOverride != null
                                                ? palette.semanticInfoTint
                                                : palette.accentSignalTint,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            setBadge,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                              color: agentOverride != null
                                                  ? palette.semanticInfo
                                                  : palette.accentSignal,
                                            ),
                                          ),
                                        ),
                                      if (!isWarmup && seqTarget != null) ...[
                                        Container(
                                          key: Key(
                                            'set-rir-${widget.log.exerciseId}-${setEntry.setNumber}',
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: seqTarget.targetRirLabel
                                                    .startsWith('3')
                                                ? palette.semanticInfoTint
                                                : palette.surfaceSubtle,
                                            borderRadius:
                                                BorderRadius.circular(7),
                                            border: Border.all(
                                              color: seqTarget.targetRirLabel
                                                      .startsWith('3')
                                                  ? palette.semanticInfo
                                                      .withValues(alpha: 0.3)
                                                  : palette.borderHairline,
                                              width: 0.8,
                                            ),
                                          ),
                                          child: Text(
                                            seqTarget.targetRirLabel,
                                            style: IronIQTheme.tabularNumeric
                                                .copyWith(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: seqTarget.targetRirLabel
                                                      .startsWith('3')
                                                  ? palette.semanticInfo
                                                  : palette.inkSecondary,
                                            ),
                                          ),
                                        ),
                                        if (fatigueBackoffLabel != null)
                                          Container(
                                            key: Key(
                                              'set-fatigue-backoff-${widget.log.exerciseId}-${setEntry.setNumber}',
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color:
                                                  palette.semanticWarningTint,
                                              borderRadius:
                                                  BorderRadius.circular(7),
                                              border: Border.all(
                                                color: palette.semanticWarning
                                                    .withValues(alpha: 0.3),
                                                width: 0.8,
                                              ),
                                            ),
                                            child: Text(
                                              fatigueBackoffLabel,
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: palette.semanticWarning,
                                              ),
                                            ),
                                          ),
                                      ],
                                      if (setEntry.rpe != null)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: palette.surfaceSubtle,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            'RPE ${setEntry.rpe!.toStringAsFixed(1)}',
                                            style: IronIQTheme.tabularNumeric
                                                .copyWith(
                                              fontSize: 11,
                                              color: palette.inkSecondary,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  if (setEntry.comment?.isNotEmpty ?? false)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 3),
                                      child: Text(
                                        setEntry.comment!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: palette.inkMuted,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),

                      if (isWarmup)
                        Tooltip(
                          message: 'Remove warm-up',
                          child: IconButton(
                            key: Key(
                              'delete-warmup-${widget.exercise.id}-${setEntry.id}',
                            ),
                            onPressed: () => store.removeSetFromActiveExercise(
                              widget.log.exerciseId,
                              setEntry.id,
                            ),
                            style: IconButton.styleFrom(
                              minimumSize: const Size(44, 44),
                              padding: EdgeInsets.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              foregroundColor: palette.inkMuted,
                            ),
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                        ),

                      // 48x48dp touch target with calm rounded-square #1F7A4D checkbox
                      InkWell(
                        key: Key(
                          'set-check-${widget.log.exerciseId}-${setEntry.setNumber}',
                        ),
                        borderRadius: BorderRadius.circular(12),
                        onTap: () async {
                          final next = !isDone;
                          await store.updateActiveSet(
                            exerciseId: widget.log.exerciseId,
                            setId: setEntry.id,
                            actualReps: next ? setEntry.targetReps : null,
                            completed: next,
                          );
                          if (next) {
                            widget.onSetCompleted(setEntry);
                          }
                        },
                        child: Semantics(
                          checked: isDone,
                          button: true,
                          label: isWarmup
                              ? 'Complete warm-up set $displayNum of ${widget.exercise.name}'
                              : 'Complete set $displayNum of ${widget.exercise.name}',
                          excludeSemantics: true,
                          child: SizedBox(
                            width: 48,
                            height: 48,
                            child: Center(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 140),
                                width: 26,
                                height: 26,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: isDone
                                      ? palette.semanticSuccess
                                      : palette.surfaceCard,
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(
                                    color: isDone
                                        ? palette.semanticSuccess
                                        : palette.borderStrong,
                                    width: 1.5,
                                  ),
                                ),
                                child: isDone
                                    ? const Icon(
                                        Icons.check_rounded,
                                        size: 17,
                                        color: Colors.white,
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isLast) const Divider(),
              ],
            );
          }),

          const SizedBox(height: 10),

          // 3. Calm Footer: + Add Set subtle recessed row
          Row(
            children: [
              Expanded(
                child: InkWell(
                  key: Key('add-set-${widget.log.exerciseId}'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: () =>
                      store.addSetToActiveExercise(widget.log.exerciseId),
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: IronIQPalette.of(context).surfaceSubtle,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.add_rounded,
                          size: 18,
                          color: IronIQPalette.of(context).inkPrimary,
                        ),
                        SizedBox(width: 5),
                        Text(
                          'Add Set',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: IronIQPalette.of(context).inkPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (widget.log.totalWorkingSets > 1) ...[
                const SizedBox(width: 8),
                InkWell(
                  key: Key('remove-set-${widget.log.exerciseId}'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => store.removeSetFromActiveExercise(
                    widget.log.exerciseId,
                    widget.log.sets.lastWhere((s) => !s.isWarmup).id,
                  ),
                  child: Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: IronIQPalette.of(context).surfaceSubtle,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.remove_rounded,
                      size: 18,
                      color: IronIQPalette.of(context).inkSecondary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildCompactDragCard({
    required BuildContext context,
    required IronIQPalette palette,
    required bool allComplete,
    required int totalWorkingSets,
    required int desiredReps,
  }) {
    final dragged = widget.isBeingDragged;
    final bgColor = dragged
        ? (palette.isDark
            ? const Color(0xFF282722)
            : const Color(0xFFFFF4EC))
        : palette.surfaceCard;
    final draggedPillBg = palette.isDark
        ? palette.accentSignalTint
        : const Color(0xFFFFE4D1);
    final borderColor = dragged
        ? palette.accentSignal
        : (allComplete
            ? palette.semanticSuccess.withValues(alpha: 0.4)
            : palette.borderHairline);

    return Container(
      key: Key('compact-drag-card-${widget.exercise.id}'),
      height: 56,
      margin: dragged ? EdgeInsets.zero : const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: borderColor,
          width: dragged ? 1.5 : 1.0,
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.drag_indicator_rounded,
            size: 18,
            color: dragged ? palette.accentSignal : palette.inkMuted,
          ),
          const SizedBox(width: 8),
          palette.equipmentBadge(
            widget.exercise.equipment,
            size: 28,
            radius: 7,
            backgroundColor: allComplete
                ? palette.semanticSuccessTint
                : (dragged ? draggedPillBg : palette.iconContainer),
            strokeColor: allComplete
                ? palette.semanticSuccess
                : (dragged ? palette.accentSignal : palette.inkPrimary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              widget.exercise.name,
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
              color: dragged ? draggedPillBg : palette.surfaceSubtle,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              '$totalWorkingSets×$desiredReps',
              style: IronIQTheme.tabularNumeric.copyWith(
                fontSize: 11.5,
                color: dragged ? palette.accentSignal : palette.inkSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EditSetResult {
  const _EditSetResult({
    required this.weightText,
    required this.repsText,
    required this.rpe,
    required this.comment,
    required this.applyToAllPending,
    this.deleteSet = false,
  });

  final String weightText;
  final String repsText;
  final double? rpe;
  final String comment;
  final bool applyToAllPending;
  final bool deleteSet;
}

/// One-Thumb Adjust Weight & Reps bottom sheet with desired rep `- / +` stepper,
/// `5 / 8 / 10 / 12 / 15` presets, live AI weight prediction + tabular
/// `Current → Proposed` stat-diff arrow, RPE chips, and notes.
class _OneThumbAdjustSheet extends StatefulWidget {
  const _OneThumbAdjustSheet({
    required this.store,
    required this.exercise,
    required this.setEntry,
    required this.unit,
    required this.displayNumber,
    required this.isAiActive,
    required this.canDelete,
  });

  final GymStore store;
  final Exercise exercise;
  final SetEntry setEntry;
  final WeightUnit unit;
  final int displayNumber;
  final bool isAiActive;
  final bool canDelete;

  @override
  State<_OneThumbAdjustSheet> createState() => _OneThumbAdjustSheetState();
}

class _OneThumbAdjustSheetState extends State<_OneThumbAdjustSheet> {
  static const List<int> _repPresets = [5, 8, 10, 12, 15];

  late final TextEditingController _weightCtrl;
  late final TextEditingController _commentCtrl;
  late int _reps;
  double? _rpe;
  bool _manualWeightEdited = false;

  bool get _useAiWeightScaling =>
      !widget.setEntry.isWarmup && widget.isAiActive;

  @override
  void initState() {
    super.initState();
    _reps = widget.setEntry.completed
        ? (widget.setEntry.actualReps ?? widget.setEntry.targetReps)
        : widget.setEntry.targetReps;
    _weightCtrl = TextEditingController(
      text: _formatGymWeight(widget.setEntry.weightKg, widget.unit),
    );
    _commentCtrl = TextEditingController(text: widget.setEntry.comment ?? '');
    _rpe = widget.setEntry.rpe;
  }

  @override
  void dispose() {
    _weightCtrl.dispose();
    _commentCtrl.dispose();
    super.dispose();
  }

  void _setDesiredReps(int nextReps) {
    final clamped = nextReps.clamp(1, 50);
    final pred = _useAiWeightScaling
        ? widget.store.predictForExercise(
            widget.exercise.id,
            desiredReps: clamped,
          )
        : null;
    setState(() {
      _reps = clamped;
      if (_useAiWeightScaling &&
          pred != null &&
          !widget.setEntry.completed &&
          !_manualWeightEdited &&
          !widget.exercise.isBodyweight) {
        _weightCtrl.text =
            _formatGymWeight(pred.recommendedWeightKg, widget.unit);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final unit = widget.unit;
    final useAi = _useAiWeightScaling;
    final pred = useAi
        ? widget.store.predictForExercise(
            widget.exercise.id,
            desiredReps: _reps,
          )
        : null;
    SetEntry liveSet = widget.setEntry;
    final liveSession = widget.store.activeSession;
    if (liveSession != null) {
      for (final exLog in liveSession.exercises) {
        if (exLog.exerciseId == widget.exercise.id) {
          for (final s in exLog.sets) {
            if (s.id == widget.setEntry.id) {
              liveSet = s;
              break;
            }
          }
          break;
        }
      }
    }
    final currentKg = liveSet.weightKg;
    final parsedWeight = double.tryParse(_weightCtrl.text.trim());
    final proposedKg = parsedWeight != null && parsedWeight.isFinite
        ? unit.toKg(parsedWeight)
        : (pred?.recommendedWeightKg ?? currentKg);
    final deltaKg = proposedKg - currentKg;
    final completionProb = pred == null
        ? 0.0
        : (!widget.exercise.isBodyweight && pred.estimated1RmKg > 0)
            ? widget.store.engine.completionProbabilityFor(
                proposedWeightKg: proposedKg,
                desiredReps: _reps,
                estimated1RmKg: pred.estimated1RmKg,
                slope: pred.personalizedSlope,
                fatigueScore: pred.fatigueScore,
              )
            : pred.completionProbability;
    final confidencePct =
        pred != null ? (completionProb * 100).round().clamp(5, 99) : 0;
    final subtitleLabel = widget.setEntry.isWarmup
        ? 'Warm-up W${widget.displayNumber} · ${widget.exercise.name}'
        : 'Set ${widget.displayNumber} · ${widget.exercise.name}';

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.92,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: IronIQPalette.of(context).surfaceCard,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
            Text(
              'Adjust Weight & Reps',
              textAlign: TextAlign.center,
              style: IronIQTheme.cardTitle.copyWith(fontSize: 19),
            ),
            const SizedBox(height: 2),
            Text(
              subtitleLabel,
              textAlign: TextAlign.center,
              style: IronIQTheme.bodySecondary.copyWith(color: IronIQPalette.of(context).inkSecondary),
            ),
            const SizedBox(height: 18),

            // One-Thumb Rep Stepper (- 8 +)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _CircleStepButton(
                  key: Key('rep-dec-${widget.exercise.id}'),
                  icon: Icons.remove_rounded,
                  semanticLabel: 'Decrease reps',
                  onTap: _reps > 1 ? () => _setDesiredReps(_reps - 1) : null,
                ),
                SizedBox(
                  width: 84,
                  child: Column(
                    children: [
                      Text(
                        '$_reps',
                        key: Key('desired-reps-${widget.exercise.id}'),
                        textAlign: TextAlign.center,
                        style: IronIQTheme.displayMetric.copyWith(fontSize: 36),
                      ),
                      Text(
                        'reps',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: IronIQPalette.of(context).inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                _CircleStepButton(
                  key: Key('rep-inc-${widget.exercise.id}'),
                  icon: Icons.add_rounded,
                  semanticLabel: 'Increase reps',
                  onTap: _reps < 50 ? () => _setDesiredReps(_reps + 1) : null,
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Clean Before → After Tabular Stat-Diff Banner (AI prediction when enabled)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: IronIQPalette.of(context).bgCanvas,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: IronIQPalette.of(context).borderHairline,
                  width: 1.0,
                ),
              ),
              child: Column(
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '${_formatGymWeight(currentKg, unit)} ${unit.label}',
                          style: IronIQTheme.tabularNumeric.copyWith(
                            fontSize: 15,
                            color: IronIQPalette.of(context).inkSecondary,
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Icon(
                            Icons.arrow_forward_rounded,
                            size: 16,
                            color: IronIQPalette.of(context).inkMuted,
                          ),
                        ),
                        Text(
                          '${_formatGymWeight(proposedKg, unit)} ${unit.label}',
                          style: IronIQTheme.tabularNumeric.copyWith(
                            fontSize: 16,
                            color: IronIQPalette.of(context).inkPrimary,
                          ),
                        ),
                        if (deltaKg.abs() >= 0.25) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: deltaKg > 0
                                  ? IronIQPalette.of(context)
                                      .semanticSuccessTint
                                  : IronIQPalette.of(context).accentSignalTint,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${deltaKg > 0 ? '+' : ''}${_formatGymWeight(deltaKg, unit)} ${unit.label}',
                              style: IronIQTheme.tabularNumeric.copyWith(
                                fontSize: 12,
                                color: deltaKg > 0
                                    ? IronIQPalette.of(context).semanticSuccess
                                    : IronIQPalette.of(context).accentSignal,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    useAi && pred != null
                        ? 'AI estimate · $confidencePct% confidence · ${pred.rationale}'
                        : (widget.setEntry.isWarmup
                            ? 'Warm-up ramp · weight preserved unless edited'
                            : 'AI off · previous workout weight preserved'),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: IronIQPalette.of(context).inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 5 / 8 / 10 / 12 / 15 Rep Presets
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: _repPresets.map((preset) {
                final selected = _reps == preset;
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: InkWell(
                      key: Key('rep-preset-${widget.exercise.id}-$preset'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _setDesiredReps(preset),
                      child: Container(
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: selected
                              ? IronIQPalette.of(context).selectedPillBg
                              : IronIQPalette.of(context).surfaceSubtle,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '$preset',
                          style: IronIQTheme.tabularNumeric.copyWith(
                            fontSize: 14,
                            color: selected
                                ? IronIQPalette.of(context).selectedPillFg
                                : IronIQPalette.of(context).inkPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),

            // Direct Weight input + realistic equipment-increment +/- steppers
            Builder(
              builder: (context) {
                String formatStep(double v) {
                  if ((v - v.roundToDouble()).abs() < 0.005) {
                    return v.round().toString();
                  }
                  if (((v * 10) - (v * 10).roundToDouble()).abs() < 0.005) {
                    return v.toStringAsFixed(1);
                  }
                  return v.toStringAsFixed(2);
                }

                final currentInputKg = (parsedWeight != null &&
                        parsedWeight.isFinite &&
                        parsedWeight >= 0)
                    ? unit.toKg(parsedWeight)
                    : currentKg;
                final isPlateLoaded =
                    widget.store.isPlateLoadedExercise(widget.exercise);
                final plateProfile = isPlateLoaded
                    ? widget.store.plateProfileFor(widget.exercise)
                    : null;
                final equipIncKg = isPlateLoaded &&
                        plateProfile != null &&
                        plateProfile.plateStepKg > 0
                    ? plateProfile.plateStepKg
                    : weightIncrementKgFor(
                        widget.exercise,
                        referenceWeightKg:
                            currentInputKg > 0 ? currentInputKg : null,
                      );
                final isEquipmentWeighted = isPlateLoaded ||
                    equipIncKg > 0 ||
                    widget.exercise.id == 'ex_weighted_dip';

                final double nextDownKg;
                final double nextUpKg;
                if (!isEquipmentWeighted) {
                  nextDownKg = (currentInputKg - 2.5).clamp(0.0, 1000.0);
                  nextUpKg = (currentInputKg + 2.5).clamp(0.0, 1000.0);
                } else if (isPlateLoaded) {
                  final effectiveBaseKg =
                      widget.store.effectiveBaseWeightKg(widget.exercise);
                  final snappedKg = widget.store.snapWeightKgFor(
                    widget.exercise,
                    currentInputKg,
                  );
                  if (currentInputKg > effectiveBaseKg + 0.01 &&
                      (snappedKg - currentInputKg).abs() > 0.01) {
                    if (snappedKg > currentInputKg) {
                      nextUpKg = snappedKg;
                      nextDownKg = widget.store.stepDownWeightKgFor(
                        widget.exercise,
                        snappedKg,
                      );
                    } else {
                      nextDownKg = snappedKg;
                      nextUpKg = widget.store.stepUpWeightKgFor(
                        widget.exercise,
                        snappedKg,
                      );
                    }
                  } else {
                    nextDownKg = widget.store.stepDownWeightKgFor(
                      widget.exercise,
                      currentInputKg,
                    );
                    nextUpKg = widget.store.stepUpWeightKgFor(
                      widget.exercise,
                      currentInputKg,
                    );
                  }
                } else {
                  if (currentInputKg <= 0) {
                    nextDownKg = 0.0;
                  } else if (widget.exercise.id == 'ex_weighted_dip' &&
                      currentInputKg <= 2.501) {
                    nextDownKg = 0.0;
                  } else {
                    nextDownKg = widget.store.stepDownWeightKgFor(
                      widget.exercise,
                      currentInputKg,
                    );
                  }
                  if (currentInputKg <= 0) {
                    nextUpKg = widget.exercise.equipment ==
                            EquipmentType.kettlebell
                        ? 8.0
                        : (equipIncKg > 0 ? equipIncKg : 2.5);
                  } else {
                    nextUpKg = widget.store.stepUpWeightKgFor(
                      widget.exercise,
                      currentInputKg,
                    );
                  }
                }

                final canStepDown = nextDownKg < currentInputKg - 0.005;
                final canStepUp = nextUpKg > currentInputKg + 0.005;
                final fallbackStepKg = equipIncKg > 0 ? equipIncKg : 2.5;
                final downDeltaKg = (currentInputKg - nextDownKg).abs();
                final upDeltaKg = (nextUpKg - currentInputKg).abs();
                final downDisplay = unit.fromKg(
                  canStepDown && downDeltaKg > 0.01
                      ? downDeltaKg
                      : fallbackStepKg,
                );
                final upDisplay = unit.fromKg(
                  canStepUp && upDeltaKg > 0.01 ? upDeltaKg : fallbackStepKg,
                );
                final downLabel =
                    '-${formatStep(unit == WeightUnit.lb ? double.parse(downDisplay.toStringAsFixed(1)) : downDisplay)}';
                final upLabel =
                    '+${formatStep(unit == WeightUnit.lb ? double.parse(upDisplay.toStringAsFixed(1)) : upDisplay)}';

                final livePlatePlan = isPlateLoaded
                    ? widget.store.plateLoadPlanFor(
                        widget.exercise,
                        currentInputKg,
                        unit: unit,
                      )
                    : null;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('edit-set-weight-input'),
                            controller: _weightCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            style: IronIQTheme.tabularNumeric
                                .copyWith(fontSize: 18),
                            decoration: InputDecoration(
                              labelText: 'Weight (${unit.label})',
                            ),
                            onChanged: (_) =>
                                setState(() => _manualWeightEdited = true),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _WeightNudgeButton(
                          key: Key('weight-step-down-${widget.exercise.id}'),
                          label: downLabel,
                          onTap: canStepDown
                              ? () {
                                  final nextDisplay = unit
                                      .fromKg(nextDownKg)
                                      .clamp(0.0, 2200.0);
                                  setState(() {
                                    _manualWeightEdited = true;
                                    _weightCtrl.text = formatStep(
                                      unit == WeightUnit.lb
                                          ? double.parse(
                                              nextDisplay.toStringAsFixed(1),
                                            )
                                          : nextDisplay,
                                    );
                                  });
                                }
                              : null,
                        ),
                        const SizedBox(width: 6),
                        _WeightNudgeButton(
                          key: Key('weight-step-up-${widget.exercise.id}'),
                          label: upLabel,
                          onTap: canStepUp
                              ? () {
                                  final nextDisplay = unit
                                      .fromKg(nextUpKg)
                                      .clamp(0.0, 2200.0);
                                  setState(() {
                                    _manualWeightEdited = true;
                                    _weightCtrl.text = formatStep(
                                      unit == WeightUnit.lb
                                          ? double.parse(
                                              nextDisplay.toStringAsFixed(1),
                                            )
                                          : nextDisplay,
                                    );
                                  });
                                }
                              : null,
                        ),
                      ],
                    ),
                    if (livePlatePlan != null) ...[
                      const SizedBox(height: 12),
                      PlateBreakdownCard(
                        exercise: widget.exercise,
                        plan: livePlatePlan,
                        hasCustomBaseWeight: widget.store
                            .hasCustomBaseWeight(widget.exercise.id),
                        unit: unit,
                        onEditBaseWeight: () async {
                          final changed = await showBaseWeightEditorSheet(
                            context,
                            store: widget.store,
                            exercise: widget.exercise,
                            previewTotalWeightKg: currentInputKg,
                          );
                          if (changed == true && mounted) {
                            SetEntry? refreshed;
                            final session = widget.store.activeSession;
                            if (session != null) {
                              for (final exLog in session.exercises) {
                                if (exLog.exerciseId == widget.exercise.id) {
                                  for (final s in exLog.sets) {
                                    if (s.id == widget.setEntry.id) {
                                      refreshed = s;
                                      break;
                                    }
                                  }
                                  break;
                                }
                              }
                            }
                            if (widget.setEntry.isWarmup &&
                                session != null &&
                                refreshed == null) {
                              if (context.mounted) {
                                Navigator.of(context).pop();
                              }
                              return;
                            }
                            final nextKg = !_manualWeightEdited
                                ? (refreshed?.weightKg ??
                                    widget.store.snapWeightKgFor(
                                      widget.exercise,
                                      currentInputKg,
                                    ))
                                : widget.store.snapWeightKgFor(
                                    widget.exercise,
                                    currentInputKg,
                                  );
                            setState(() {
                              _weightCtrl.text = _formatGymWeight(nextKg, unit);
                            });
                          }
                        },
                        onSelectErgonomicKg: (altKg) {
                          setState(() {
                            _manualWeightEdited = true;
                            _weightCtrl.text = _formatGymWeight(altKg, unit);
                          });
                        },
                      ),
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: 14),

            // RPE Selector
            Text('RPE (Effort)', style: IronIQTheme.eyebrowLabel.copyWith(color: IronIQPalette.of(context).inkMuted)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [6.0, 7.0, 7.5, 8.0, 8.5, 9.0, 9.5, 10.0].map((v) {
                final selected = _rpe == v;
                return ChoiceChip(
                  label: Text(v.toStringAsFixed(1)),
                  selected: selected,
                  onSelected: (sel) => setState(() => _rpe = sel ? v : null),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),

            TextField(
              key: const Key('edit-set-comment-input'),
              controller: _commentCtrl,
              style: const TextStyle(fontSize: 14.5),
              decoration: const InputDecoration(
                labelText: 'Set note (optional)',
                hintText: 'e.g. Pause reps, felt strong',
              ),
            ),
            const SizedBox(height: 18),

            if (widget.canDelete) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('delete-set-in-sheet-btn'),
                onPressed: () {
                  Navigator.of(context).pop(
                    _EditSetResult(
                      weightText: _weightCtrl.text.trim(),
                      repsText: '$_reps',
                      rpe: _rpe,
                      comment: _commentCtrl.text.trim(),
                      applyToAllPending: false,
                      deleteSet: true,
                    ),
                  );
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: IronIQPalette.of(context).semanticDanger,
                  side: BorderSide(
                    color: IronIQPalette.of(context)
                        .semanticDanger
                        .withValues(alpha: 0.35),
                    width: 1.0,
                  ),
                  minimumSize: const Size(double.infinity, 44),
                  shape: const StadiumBorder(),
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: Text(
                  widget.setEntry.isWarmup ? 'Remove Warm-up' : 'Delete Set',
                ),
              ),
            ],
            const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            FilledButton(
              key: const Key('save-set-btn'),
              onPressed: () {
                Navigator.of(context).pop(
                  _EditSetResult(
                    weightText: _weightCtrl.text.trim(),
                    repsText: '$_reps',
                    rpe: _rpe,
                    comment: _commentCtrl.text.trim(),
                    applyToAllPending: !_manualWeightEdited,
                  ),
                );
              },
              child: Text(
                'Confirm Set · ${_weightCtrl.text.trim()} ${unit.label} × $_reps',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CircleStepButton extends StatelessWidget {
  const _CircleStepButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: semanticLabel,
        excludeSemantics: true,
        child: Container(
          width: 48,
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: IronIQPalette.of(context).surfaceSubtle,
            shape: BoxShape.circle,
            border: Border.all(
              color: IronIQPalette.of(context).borderHairline,
              width: 1.0,
            ),
          ),
          child: Icon(
            icon,
            size: 22,
            color: enabled
                ? IronIQPalette.of(context).inkPrimary
                : IronIQPalette.of(context).inkMuted,
          ),
        ),
      ),
    );
  }
}

class _WeightNudgeButton extends StatelessWidget {
  const _WeightNudgeButton({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    final enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: palette.surfaceSubtle.withValues(alpha: enabled ? 1.0 : 0.55),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            label,
            style: IronIQTheme.tabularNumeric.copyWith(
              fontSize: 13.5,
              color: enabled ? palette.inkPrimary : palette.inkMuted,
            ),
          ),
        ),
      ),
    );
  }
}

class _BusyGymSwapSheet extends StatefulWidget {
  const _BusyGymSwapSheet({
    required this.store,
    required this.exercise,
    required this.log,
    required this.desiredReps,
  });

  final GymStore store;
  final Exercise exercise;
  final WorkoutExerciseLog log;
  final int desiredReps;

  @override
  State<_BusyGymSwapSheet> createState() => _BusyGymSwapSheetState();
}

class _BusyGymSwapSheetState extends State<_BusyGymSwapSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  MuscleGroup? _selectedMuscle;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _performSwap(BuildContext ctx, String toExerciseId) async {
    await widget.store.swapExerciseInActiveSession(
      fromExerciseId: widget.log.exerciseId,
      toExerciseId: toExerciseId,
      includeWarmups: true,
    );
    if (ctx.mounted) {
      Navigator.of(ctx).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final palette = IronIQPalette.of(context);
        final store = widget.store;
        final unit = store.weightUnit;
        final aiEnabled = store.aiRecommendationsEnabled;
        final activeIds = store.activeSession?.exercises
                .map((e) => e.exerciseId)
                .toSet() ??
            const <String>{};
        final liveLog = store.activeSession?.exercises
                .where((e) => e.exerciseId == widget.log.exerciseId)
                .firstOrNull ??
            widget.log;
        final completedWorking = liveLog.completedWorkingSets;

        final backups = store.getBusyGymAlternatives(
          widget.log.exerciseId,
          limit: 8,
          desiredReps: widget.desiredReps,
        );
        final backupIds = backups.map((b) => b.exercise.id).toSet();
        final isFiltering =
            _query.trim().isNotEmpty || _selectedMuscle != null;

        final libraryMatches = store
            .searchExercises(
              query: _query,
              muscle: _selectedMuscle,
            )
            .where(
              (ex) =>
                  ex.id != widget.log.exerciseId &&
                  (isFiltering || !backupIds.contains(ex.id)),
            )
            .toList();

        Widget buildSuggestedRow(ExerciseAlternative alt) {
          final altPred = alt.prediction;
          final String loadText;
          if (aiEnabled) {
            loadText = alt.exercise.isBodyweight &&
                    altPred.recommendedWeightKg == 0
                ? 'BW × ${altPred.recommendedReps}'
                : '${_formatGymWeight(altPred.recommendedWeightKg, unit)} ${unit.label} × ${altPred.recommendedReps}';
          } else {
            final prev = store.previousWorkoutNumbersFor(
              alt.exercise.id,
              fallbackReps: widget.desiredReps,
            );
            if (!prev.hasHistory) {
              loadText = 'No history';
            } else if (alt.exercise.isBodyweight && prev.weightKg == 0) {
              loadText = 'Prev: BW × ${prev.reps}';
            } else {
              loadText =
                  'Prev: ${_formatGymWeight(prev.weightKg, unit)} ${unit.label} × ${prev.reps}';
            }
          }

          final safetyBadge = buildExerciseSafetyBadge(
            context,
            store,
            alt.exercise,
            showSafeWhenInjured: true,
          );

          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: palette.surfaceCard,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                key: Key(
                  'swap-alt-${widget.log.exerciseId}-${alt.exercise.id}',
                ),
                borderRadius: BorderRadius.circular(14),
                onTap: () => _performSwap(context, alt.exercise.id),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 64),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: palette.borderHairline,
                      width: 1.0,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      palette.equipmentBadge(
                        alt.exercise.equipment,
                        size: 36,
                        radius: 10,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              alt.exercise.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: palette.inkPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: palette.surfaceSubtle,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: palette.borderHairline,
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Text(
                                    alt.tag,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: palette.inkSecondary,
                                    ),
                                  ),
                                ),
                                ?safetyBadge,
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: aiEnabled
                                        ? palette.accentSignalTint
                                        : palette.surfaceSubtle,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    loadText,
                                    style: IronIQTheme.tabularNumeric.copyWith(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: aiEnabled
                                          ? palette.accentSignal
                                          : palette.inkSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (aiEnabled &&
                                altPred.rationale.trim().isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                altPred.rationale,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: palette.inkMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Icon(
                          Icons.swap_horiz_rounded,
                          size: 20,
                          color: palette.accentSignal,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        Widget buildLibraryRow(Exercise ex) {
          final inWorkout = activeIds.contains(ex.id);
          final safetyBadge = buildExerciseSafetyBadge(
            context,
            store,
            ex,
            showSafeWhenInjured: true,
          );
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: inWorkout ? palette.surfaceSubtle : palette.surfaceCard,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                key: Key('swap-library-${widget.log.exerciseId}-${ex.id}'),
                borderRadius: BorderRadius.circular(14),
                onTap: inWorkout ? null : () => _performSwap(context, ex.id),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 58),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: palette.borderHairline,
                      width: 1.0,
                    ),
                  ),
                  child: Row(
                    children: [
                      palette.equipmentBadge(
                        ex.equipment,
                        size: 34,
                        radius: 9,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            buildFuzzyHighlightedText(
                              context,
                              ex.name,
                              _query,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: inWorkout
                                    ? palette.inkMuted
                                    : palette.inkPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '${ex.primaryMuscle.label} · ${ex.equipment.label}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: palette.inkSecondary,
                                  ),
                                ),
                                ?safetyBadge,
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (inWorkout)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: palette.semanticSuccessTint,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            'In Workout',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: palette.semanticSuccess,
                            ),
                          ),
                        )
                      else
                        Icon(
                          Icons.swap_horiz_rounded,
                          size: 20,
                          color: palette.accentSignal,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        return DraggableScrollableSheet(
          key: Key('busy-gym-backups-${widget.log.exerciseId}'),
          expand: false,
          initialChildSize: 0.85,
          minChildSize: 0.55,
          maxChildSize: 0.95,
          builder: (ctx, scrollCtrl) {
            final injAdj =
                store.injuryAdjustmentForExercise(widget.log.exerciseId);
            final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
            return Container(
              decoration: BoxDecoration(
                color: palette.bgCanvas,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: CustomScrollView(
                controller: scrollCtrl,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Center(
                            child: Container(
                              width: 38,
                              height: 4,
                              decoration: BoxDecoration(
                                color: palette.borderStrong,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Swap ${widget.exercise.name}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w600,
                                        color: palette.inkPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      aiEnabled
                                          ? 'Swaps today only · AI Coach load pre-calculated'
                                          : 'Swaps today only · Uses previous workout numbers',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: palette.inkSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Close',
                                onPressed: () => Navigator.of(ctx).pop(),
                                style: IconButton.styleFrom(
                                  minimumSize: const Size(44, 44),
                                  foregroundColor: palette.inkMuted,
                                ),
                                icon: const Icon(Icons.close_rounded, size: 20),
                              ),
                            ],
                          ),
                          if (completedWorking > 0) ...[
                            const SizedBox(height: 10),
                            Container(
                              key: Key(
                                'busy-gym-completed-sets-warning-${widget.log.exerciseId}',
                              ),
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: palette.semanticWarningTint,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: palette.semanticWarning
                                      .withValues(alpha: 0.35),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.warning_amber_rounded,
                                    size: 16,
                                    color: palette.semanticWarning,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Swapping replaces $completedWorking logged ${completedWorking == 1 ? 'set' : 'sets'} in this slot. Use + Add Exercise to keep logged sets.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        height: 1.35,
                                        fontWeight: FontWeight.w500,
                                        color: palette.inkPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          // Inline Fuzzy Search Bar across all 77+ library exercises
                          TextField(
                            key: const Key('busy-gym-search-input'),
                            controller: _searchCtrl,
                            style: const TextStyle(fontSize: 15),
                            decoration: InputDecoration(
                              prefixIcon: const Icon(Icons.search_rounded),
                              hintText:
                                  'Search all ${store.allExercises.length} exercises to swap...',
                              suffixIcon: _query.isNotEmpty
                                  ? IconButton(
                                      tooltip: 'Clear search',
                                      onPressed: () {
                                        _searchCtrl.clear();
                                        setState(() => _query = '');
                                      },
                                      icon: const Icon(
                                        Icons.clear_rounded,
                                        size: 18,
                                      ),
                                    )
                                  : null,
                            ),
                            onChanged: (val) => setState(() => _query = val),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Edge-to-edge horizontal muscle-group filter chips (zero mid-sheet clipping)
                  SliverToBoxAdapter(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Row(
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              key: const Key('busy-gym-muscle-chip-all'),
                              label: const Text('All'),
                              selected: _selectedMuscle == null,
                              onSelected: (_) =>
                                  setState(() => _selectedMuscle = null),
                            ),
                          ),
                          ...MuscleGroup.values.map((m) {
                            final isSelected = _selectedMuscle == m;
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                key: Key(
                                  'busy-gym-muscle-chip-${m.name}',
                                ),
                                label: Text(m.label),
                                selected: isSelected,
                                onSelected: (_) => setState(
                                  () => _selectedMuscle =
                                      isSelected ? null : m,
                                ),
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      18,
                      10,
                      18,
                      16 + bottomInset,
                    ),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate([
                        if (!isFiltering) ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              'SUGGESTED ALTERNATIVES',
                              style: IronIQTheme.eyebrowLabel.copyWith(
                                color: palette.inkMuted,
                              ),
                            ),
                          ),
                          if (backups.isEmpty) ...[
                            if (injAdj.isAffected)
                              Container(
                                key: Key(
                                  'busy-gym-backups-injury-empty-${widget.log.exerciseId}',
                                ),
                                width: double.infinity,
                                margin: const EdgeInsets.only(bottom: 14),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: palette.semanticWarningTint,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: palette.semanticWarning
                                        .withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      Icons.healing_rounded,
                                      size: 16,
                                      color: palette.semanticWarning,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'All same-muscle backups stress your injured ${injAdj.triggeringInjury?.displayLabel ?? 'joint'} — lighten load, rest, or skip today.',
                                        style: TextStyle(
                                          fontSize: 12,
                                          height: 1.35,
                                          fontWeight: FontWeight.w500,
                                          color: palette.inkPrimary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            else
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(
                                  'No unused backups available for this muscle group. Search the full library below.',
                                  style: IronIQTheme.bodySecondary
                                      .copyWith(color: palette.inkSecondary),
                                ),
                              ),
                          ] else
                            ...backups.map(buildSuggestedRow),
                          const SizedBox(height: 8),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              'ALL LIBRARY EXERCISES',
                              style: IronIQTheme.eyebrowLabel.copyWith(
                                color: palette.inkMuted,
                              ),
                            ),
                          ),
                          ...libraryMatches.map(buildLibraryRow),
                        ] else if (libraryMatches.isEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 28),
                            child: Column(
                              children: [
                                Text(
                                  'No matching exercises found.',
                                  key: const Key('busy-gym-search-empty-state'),
                                  textAlign: TextAlign.center,
                                  style: IronIQTheme.bodySecondary.copyWith(
                                    color: palette.inkSecondary,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton(
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() {
                                      _query = '';
                                      _selectedMuscle = null;
                                    });
                                  },
                                  child: const Text('Clear Search'),
                                ),
                              ],
                            ),
                          ),
                        ] else ...[
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              'SEARCH RESULTS (${libraryMatches.length})',
                              style: IronIQTheme.eyebrowLabel.copyWith(
                                color: palette.inkMuted,
                              ),
                            ),
                          ),
                          ...libraryMatches.map(buildLibraryRow),
                        ],
                      ]),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}


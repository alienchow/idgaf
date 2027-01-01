import 'package:material_ui/material_ui.dart';

import '../engine/fuzzy_search.dart';
import '../models/models.dart';
import '../state/gym_store.dart';
import '../theme/ironiq_theme.dart';

String _formatIsoDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Confirms and deletes a body measurement entry, with 1-tap Undo restoration.
Future<bool> confirmAndDeleteBodyMetric(
  BuildContext context,
  GymStore store,
  BodyMetricEntry entry,
) async {
  final palette = IronIQPalette.of(context);
  final unit = store.weightUnit;
  final dateStr = _formatIsoDate(entry.recordedAt);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('delete-body-metric-dialog'),
      title: const Text('Delete Measurement?'),
      content: Text(
        'Remove the $dateStr weigh-in (${unit.formatWeight(entry.weightKg)} ${unit.label})? You can undo right after deleting.',
      ),
      actions: [
        TextButton(
          key: const Key('delete-body-metric-cancel'),
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('delete-body-metric-confirm'),
          style: FilledButton.styleFrom(
            backgroundColor: palette.semanticDanger,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (confirmed != true) return false;

  final deleted = await store.deleteBodyMetric(entry.id);
  if (!deleted) return false;

  if (context.mounted) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          'Deleted $dateStr weigh-in (${unit.formatWeight(entry.weightKg)} ${unit.label})',
        ),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => store.restoreBodyMetric(entry),
        ),
      ),
    );
  }
  return true;
}

/// Confirms and deletes a completed workout session, with 1-tap Undo restoration.
Future<bool> confirmAndDeleteWorkoutSession(
  BuildContext context,
  GymStore store,
  WorkoutSession session,
) async {
  final palette = IronIQPalette.of(context);
  final dateStr = _formatIsoDate(session.startedAt);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('delete-workout-session-dialog'),
      title: const Text('Delete Workout?'),
      content: Text(
        'Remove "${session.dayName}" from $dateStr (${session.completedSetCount} completed sets)? Lift charts and PR history will update automatically.',
      ),
      actions: [
        TextButton(
          key: const Key('delete-workout-session-cancel'),
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('delete-workout-session-confirm'),
          style: FilledButton.styleFrom(
            backgroundColor: palette.semanticDanger,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (confirmed != true) return false;

  final deleted = await store.deleteWorkoutSession(session.id);
  if (!deleted) return false;

  if (context.mounted) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Deleted "${session.dayName}" ($dateStr)'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => store.restoreWorkoutSession(session),
        ),
      ),
    );
  }
  return true;
}

/// Opens a bottom sheet to log a new body measurement or retroactively edit/delete
/// an [existing] weigh-in entry.
Future<void> showBodyMetricEditorSheet(
  BuildContext context,
  GymStore store, {
  BodyMetricEntry? existing,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _BodyMetricEditorSheet(
      store: store,
      existing: existing,
    ),
  );
}

class _BodyMetricEditorSheet extends StatefulWidget {
  const _BodyMetricEditorSheet({
    required this.store,
    this.existing,
  });

  final GymStore store;
  final BodyMetricEntry? existing;

  @override
  State<_BodyMetricEditorSheet> createState() => _BodyMetricEditorSheetState();
}

class _BodyMetricEditorSheetState extends State<_BodyMetricEditorSheet> {
  late final TextEditingController _weightCtrl;
  late final TextEditingController _bfCtrl;
  late final TextEditingController _smmCtrl;
  late final TextEditingController _vflCtrl;
  late final TextEditingController _notesCtrl;
  late DateTime _recordedAt;
  String? _error;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final unit = widget.store.weightUnit;
    final e = widget.existing;
    _recordedAt = e?.recordedAt ?? DateTime.now();
    _weightCtrl = TextEditingController(
      text: e != null ? unit.formatWeight(e.weightKg) : '',
    );
    _bfCtrl = TextEditingController(
      text: e?.bodyFatPercent != null
          ? e!.bodyFatPercent!.toStringAsFixed(1)
          : '',
    );
    _smmCtrl = TextEditingController(
      text: e?.skeletalMuscleMassKg != null
          ? unit.formatWeight(e!.skeletalMuscleMassKg!)
          : '',
    );
    _vflCtrl = TextEditingController(
      text: e?.visceralFatLevel != null ? '${e!.visceralFatLevel}' : '',
    );
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
  }

  @override
  void dispose() {
    _weightCtrl.dispose();
    _bfCtrl.dispose();
    _smmCtrl.dispose();
    _vflCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _recordedAt,
      firstDate: DateTime(2015),
      lastDate: DateTime(now.year + 2, 12, 31),
    );
    if (picked != null && mounted) {
      setState(() {
        _recordedAt = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _recordedAt.hour,
          _recordedAt.minute,
        );
      });
    }
  }

  Future<void> _save() async {
    final unit = widget.store.weightUnit;
    final rawW = double.tryParse(_weightCtrl.text.trim());
    if (rawW == null || !rawW.isFinite) {
      setState(() => _error = 'Enter a valid weight.');
      return;
    }
    final weightKg = unit.toKg(rawW);
    if (weightKg < 20.0 || weightKg > 350.0) {
      setState(() => _error = 'Weight must be between 20 and 350 kg.');
      return;
    }

    double? bf;
    if (_bfCtrl.text.trim().isNotEmpty) {
      final parsed = double.tryParse(_bfCtrl.text.trim());
      if (parsed == null ||
          !parsed.isFinite ||
          parsed < 2.0 ||
          parsed > 70.0) {
        setState(() => _error = 'Body fat must be between 2% and 70%.');
        return;
      }
      bf = parsed;
    }

    double? smmKg;
    if (_smmCtrl.text.trim().isNotEmpty) {
      final parsed = double.tryParse(_smmCtrl.text.trim());
      if (parsed == null || !parsed.isFinite) {
        setState(() => _error = 'Enter a valid skeletal muscle mass.');
        return;
      }
      final kg = unit.toKg(parsed);
      if (kg < 5.0 || kg > 120.0 || kg > weightKg * 0.75) {
        setState(
          () => _error = 'SMM must be 5–120 kg and at most 75% of body weight.',
        );
        return;
      }
      smmKg = kg;
    }

    int? vfl;
    if (_vflCtrl.text.trim().isNotEmpty) {
      final parsed = int.tryParse(_vflCtrl.text.trim());
      if (parsed == null || parsed < 1 || parsed > 30) {
        setState(() => _error = 'Visceral fat level must be between 1 and 30.');
        return;
      }
      vfl = parsed;
    }

    final cleanNotes =
        _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim();

    if (_isEditing) {
      await widget.store.updateBodyMetric(
        entryId: widget.existing!.id,
        weightKg: weightKg,
        bodyFatPercent: bf,
        skeletalMuscleMassKg: smmKg,
        visceralFatLevel: vfl,
        recordedAt: _recordedAt,
        notes: cleanNotes,
      );
    } else {
      await widget.store.addBodyMetric(
        weightKg: weightKg,
        bodyFatPercent: bf,
        skeletalMuscleMassKg: smmKg,
        visceralFatLevel: vfl,
        recordedAt: _recordedAt,
        notes: cleanNotes,
      );
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final existing = widget.existing;
    if (existing == null) return;
    final deleted = await confirmAndDeleteBodyMetric(
      context,
      widget.store,
      existing,
    );
    if (deleted && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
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
                  color: palette.borderStrong,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _isEditing ? 'Edit Measurement' : 'Log Body Metrics',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: palette.inkPrimary,
                    ),
                  ),
                ),
                if (_isEditing)
                  IconButton(
                    key: const Key('edit-metric-delete-btn'),
                    tooltip: 'Delete measurement',
                    onPressed: _delete,
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      color: palette.semanticDanger,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            InkWell(
              key: const Key('edit-metric-date-btn'),
              borderRadius: BorderRadius.circular(12),
              onTap: _pickDate,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: palette.surfaceSubtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: palette.borderHairline),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.calendar_today_rounded,
                      size: 16,
                      color: palette.accentSignal,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _formatIsoDate(_recordedAt),
                      style: IronIQTheme.tabularNumeric.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: palette.inkPrimary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Change date',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: palette.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('log-metric-weight-input'),
              controller: _weightCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: IronIQTheme.tabularNumeric.copyWith(fontSize: 18),
              decoration: InputDecoration(
                labelText: 'Weight (${unit.label})',
                hintText: 'e.g. 74.5',
                errorText: _error,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('log-metric-bf-input'),
                    controller: _bfCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: IronIQTheme.tabularNumeric.copyWith(fontSize: 17),
                    decoration: const InputDecoration(
                      labelText: 'Body Fat (%)',
                      hintText: 'e.g. 15.2',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const Key('log-metric-smm-input'),
                    controller: _smmCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: IronIQTheme.tabularNumeric.copyWith(fontSize: 17),
                    decoration: InputDecoration(
                      labelText: 'SMM (${unit.label})',
                      hintText: 'e.g. 35.4',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('log-metric-vfl-input'),
              controller: _vflCtrl,
              keyboardType: TextInputType.number,
              style: IronIQTheme.tabularNumeric.copyWith(fontSize: 16),
              decoration: const InputDecoration(
                labelText: 'Visceral Fat Level (optional, 1–30)',
                hintText: 'e.g. 6',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('log-metric-notes-input'),
              controller: _notesCtrl,
              style: const TextStyle(fontSize: 15),
              decoration: const InputDecoration(
                labelText: 'Notes (optional)',
                hintText: 'Morning fasted weigh-in',
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('save-metric-btn'),
                onPressed: _save,
                child: Text(
                  _isEditing ? 'Save Changes' : 'Save Measurement',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens a full retroactive workout editor bottom sheet allowing the user to
/// modify date, duration, title, notes, exercises, sets (weight/reps/warmup/done),
/// or delete the completed workout session.
Future<void> showWorkoutSessionEditorSheet(
  BuildContext context,
  GymStore store,
  WorkoutSession session,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _WorkoutSessionEditorSheet(
      store: store,
      session: session,
    ),
  );
}

class _EditableSetRow {
  _EditableSetRow({
    required this.id,
    required this.weightCtrl,
    required this.repsCtrl,
    required this.targetReps,
    required this.isWarmup,
    required this.completed,
    this.rpe,
    this.predictedWeightKg,
    this.predictedReps,
    this.restSeconds,
    this.comment,
  });

  final String id;
  final TextEditingController weightCtrl;
  final TextEditingController repsCtrl;
  final int targetReps;
  bool isWarmup;
  bool completed;
  final double? rpe;
  final double? predictedWeightKg;
  final int? predictedReps;
  final int? restSeconds;
  final String? comment;

  void dispose() {
    weightCtrl.dispose();
    repsCtrl.dispose();
  }
}

class _EditableExerciseBlock {
  _EditableExerciseBlock({
    required this.id,
    required this.exerciseId,
    required this.desiredReps,
    required this.sets,
    this.notes,
    this.swappedFromExerciseId,
  });

  final String id;
  final String exerciseId;
  final int desiredReps;
  final List<_EditableSetRow> sets;
  final String? notes;
  final String? swappedFromExerciseId;

  void dispose() {
    for (final s in sets) {
      s.dispose();
    }
  }
}

class _WorkoutSessionEditorSheet extends StatefulWidget {
  const _WorkoutSessionEditorSheet({
    required this.store,
    required this.session,
  });

  final GymStore store;
  final WorkoutSession session;

  @override
  State<_WorkoutSessionEditorSheet> createState() =>
      _WorkoutSessionEditorSheetState();
}

class _WorkoutSessionEditorSheetState
    extends State<_WorkoutSessionEditorSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _durationCtrl;
  late final TextEditingController _notesCtrl;
  late DateTime _startedAt;
  late final List<_EditableExerciseBlock> _exercises;
  String? _error;

  @override
  void initState() {
    super.initState();
    final unit = widget.store.weightUnit;
    final s = widget.session;
    _startedAt = s.startedAt;
    _titleCtrl = TextEditingController(text: s.dayName);
    _durationCtrl = TextEditingController(text: '${s.durationMinutes}');
    _notesCtrl = TextEditingController(text: s.notes ?? '');
    _exercises = s.exercises.map((ex) {
      return _EditableExerciseBlock(
        id: ex.id,
        exerciseId: ex.exerciseId,
        desiredReps: ex.desiredReps,
        notes: ex.notes,
        swappedFromExerciseId: ex.swappedFromExerciseId,
        sets: ex.sets.map((setEntry) {
          final displayWeight = unit.formatWeight(setEntry.weightKg);
          final displayReps =
              setEntry.actualReps ?? setEntry.targetReps;
          return _EditableSetRow(
            id: setEntry.id,
            weightCtrl: TextEditingController(text: displayWeight),
            repsCtrl: TextEditingController(text: '$displayReps'),
            targetReps: setEntry.targetReps,
            isWarmup: setEntry.isWarmup,
            completed: setEntry.completed,
            rpe: setEntry.rpe,
            predictedWeightKg: setEntry.predictedWeightKg,
            predictedReps: setEntry.predictedReps,
            restSeconds: setEntry.restSeconds,
            comment: setEntry.comment,
          );
        }).toList(),
      );
    }).toList();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _durationCtrl.dispose();
    _notesCtrl.dispose();
    for (final ex in _exercises) {
      ex.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _startedAt,
      firstDate: DateTime(2015),
      lastDate: DateTime(now.year + 2, 12, 31),
    );
    if (picked != null && mounted) {
      setState(() {
        _startedAt = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _startedAt.hour,
          _startedAt.minute,
        );
      });
    }
  }

  void _addSet(_EditableExerciseBlock block) {
    final last = block.sets.isNotEmpty ? block.sets.last : null;
    setState(() {
      block.sets.add(
        _EditableSetRow(
          id: '',
          weightCtrl: TextEditingController(
            text: last?.weightCtrl.text ?? '0',
          ),
          repsCtrl: TextEditingController(
            text: last?.repsCtrl.text ?? '${block.desiredReps}',
          ),
          targetReps: last?.targetReps ?? block.desiredReps,
          isWarmup: false,
          completed: true,
        ),
      );
    });
  }

  void _removeSet(_EditableExerciseBlock block, int setIndex) {
    if (setIndex < 0 || setIndex >= block.sets.length) return;
    setState(() {
      final removed = block.sets.removeAt(setIndex);
      removed.dispose();
    });
  }

  void _removeExercise(int exIndex) {
    if (exIndex < 0 || exIndex >= _exercises.length) return;
    setState(() {
      final removed = _exercises.removeAt(exIndex);
      removed.dispose();
    });
  }

  Future<void> _addExercise() async {
    final existingIds = _exercises.map((e) => e.exerciseId).toSet();
    final picked = await showModalBottomSheet<Exercise>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _QuickExercisePickerSheet(
        exercises: widget.store.allExercises,
        existingIds: existingIds,
      ),
    );
    if (picked == null || !mounted) return;
    final unit = widget.store.weightUnit;
    final defaultKg = widget.store.effectiveBaseWeightKg(picked);
    setState(() {
      _exercises.add(
        _EditableExerciseBlock(
          id: '',
          exerciseId: picked.id,
          desiredReps: 10,
          sets: [
            _EditableSetRow(
              id: '',
              weightCtrl: TextEditingController(
                text: unit.formatWeight(defaultKg),
              ),
              repsCtrl: TextEditingController(text: '10'),
              targetReps: 10,
              isWarmup: false,
              completed: true,
            ),
          ],
        ),
      );
    });
  }

  Future<void> _save() async {
    final unit = widget.store.weightUnit;
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Enter a workout title.');
      return;
    }

    final durationMins =
        (int.tryParse(_durationCtrl.text.trim()) ?? widget.session.durationMinutes)
            .clamp(0, 600);
    final completedAt = _startedAt.add(Duration(minutes: durationMins));

    final builtExercises = <WorkoutExerciseLog>[];
    for (final block in _exercises) {
      final builtSets = <SetEntry>[];
      for (int i = 0; i < block.sets.length; i++) {
        final row = block.sets[i];
        final rawWeight = double.tryParse(row.weightCtrl.text.trim());
        final rawReps = int.tryParse(row.repsCtrl.text.trim());
        if (rawWeight == null || !rawWeight.isFinite || rawWeight < 0) {
          final exName =
              widget.store.exerciseById(block.exerciseId)?.name ?? block.exerciseId;
          setState(
            () => _error = 'Enter a valid weight for $exName (set ${i + 1}).',
          );
          return;
        }
        if (rawReps == null || rawReps < 0 || rawReps > 100) {
          final exName =
              widget.store.exerciseById(block.exerciseId)?.name ?? block.exerciseId;
          setState(
            () => _error = 'Enter valid reps (0–100) for $exName (set ${i + 1}).',
          );
          return;
        }
        final weightKg = unit.toKg(rawWeight);
        builtSets.add(
          SetEntry(
            id: row.id,
            setNumber: i + 1,
            weightKg: weightKg,
            targetReps: row.targetReps,
            actualReps: rawReps,
            rpe: row.rpe,
            completed: row.completed,
            isWarmup: row.isWarmup,
            predictedWeightKg: row.predictedWeightKg,
            predictedReps: row.predictedReps,
            restSeconds: row.restSeconds,
            comment: row.comment,
          ),
        );
      }
      builtExercises.add(
        WorkoutExerciseLog(
          id: block.id,
          exerciseId: block.exerciseId,
          sets: builtSets,
          desiredReps: block.desiredReps,
          notes: block.notes,
          swappedFromExerciseId: block.swappedFromExerciseId,
        ),
      );
    }

    final updated = widget.session.copyWith(
      dayName: title,
      startedAt: _startedAt,
      completedAt: completedAt,
      exercises: builtExercises,
      notes: _notesCtrl.text.trim().isEmpty ? '' : _notesCtrl.text.trim(),
    );

    await widget.store.updateWorkoutSession(updated);
    if (mounted) {
      Navigator.of(context).pop();
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('Updated "$title" (${_formatIsoDate(_startedAt)})'),
        ),
      );
    }
  }

  Future<void> _delete() async {
    final deleted = await confirmAndDeleteWorkoutSession(
      context,
      widget.store,
      widget.session,
    );
    if (deleted && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    final unit = widget.store.weightUnit;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return FractionallySizedBox(
      heightFactor: 0.92,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: palette.borderStrong,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 10, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Edit Workout',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: palette.inkPrimary,
                          ),
                        ),
                        Text(
                          'Changes update lift charts, PRs, and Coach AI.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: palette.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('edit-workout-delete-btn'),
                    tooltip: 'Delete workout',
                    onPressed: _delete,
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      color: palette.semanticDanger,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.close_rounded,
                      color: palette.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: palette.semanticDangerTint,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      fontSize: 13,
                      color: palette.semanticDanger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
                children: [
                  TextField(
                    key: const Key('edit-workout-title-input'),
                    controller: _titleCtrl,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: palette.inkPrimary,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Workout Name',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: InkWell(
                          key: const Key('edit-workout-date-btn'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: _pickDate,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 13,
                            ),
                            decoration: BoxDecoration(
                              color: palette.surfaceSubtle,
                              borderRadius: BorderRadius.circular(12),
                              border:
                                  Border.all(color: palette.borderHairline),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.calendar_today_rounded,
                                  size: 16,
                                  color: palette.accentSignal,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _formatIsoDate(_startedAt),
                                  style: IronIQTheme.tabularNumeric.copyWith(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: palette.inkPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          key: const Key('edit-workout-duration-input'),
                          controller: _durationCtrl,
                          keyboardType: TextInputType.number,
                          style: IronIQTheme.tabularNumeric.copyWith(
                            fontSize: 15,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Duration (min)',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('edit-workout-notes-input'),
                    controller: _notesCtrl,
                    style: const TextStyle(fontSize: 14),
                    decoration: const InputDecoration(
                      labelText: 'Session Notes (optional)',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'EXERCISES (${_exercises.length})',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: palette.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ..._exercises.asMap().entries.map((entry) {
                    final exIdx = entry.key;
                    final block = entry.value;
                    final ex = widget.store.exerciseById(block.exerciseId);
                    final exName = ex?.name ?? block.exerciseId;
                    return Container(
                      key: Key('edit-workout-ex-${block.exerciseId}'),
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                      decoration: palette.cardDecoration(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  exName,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: palette.inkPrimary,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Remove exercise',
                                onPressed: () => _removeExercise(exIdx),
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  size: 19,
                                  color: palette.inkMuted,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          ...block.sets.asMap().entries.map((setEntry) {
                            final setIdx = setEntry.key;
                            final row = setEntry.value;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                children: [
                                  InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => setState(
                                      () => row.isWarmup = !row.isWarmup,
                                    ),
                                    child: Container(
                                      width: 30,
                                      height: 30,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: row.isWarmup
                                            ? palette.semanticWarningTint
                                            : palette.surfaceSubtle,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: palette.borderHairline,
                                        ),
                                      ),
                                      child: Text(
                                        row.isWarmup ? 'W' : '${setIdx + 1}',
                                        style: IronIQTheme.tabularNumeric
                                            .copyWith(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: row.isWarmup
                                              ? palette.semanticWarning
                                              : palette.inkPrimary,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      key: Key(
                                        'edit-set-weight-${block.exerciseId}-$setIdx',
                                      ),
                                      controller: row.weightCtrl,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                      style: IronIQTheme.tabularNumeric
                                          .copyWith(fontSize: 14.5),
                                      decoration: InputDecoration(
                                        isDense: true,
                                        labelText: unit.label,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 9,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      key: Key(
                                        'edit-set-reps-${block.exerciseId}-$setIdx',
                                      ),
                                      controller: row.repsCtrl,
                                      keyboardType: TextInputType.number,
                                      style: IronIQTheme.tabularNumeric
                                          .copyWith(fontSize: 14.5),
                                      decoration: const InputDecoration(
                                        isDense: true,
                                        labelText: 'Reps',
                                        contentPadding: EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 9,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  IconButton(
                                    tooltip: row.completed
                                        ? 'Mark incomplete'
                                        : 'Mark completed',
                                    constraints: const BoxConstraints(
                                      minWidth: 36,
                                      minHeight: 36,
                                    ),
                                    padding: EdgeInsets.zero,
                                    onPressed: () => setState(
                                      () => row.completed = !row.completed,
                                    ),
                                    icon: Icon(
                                      row.completed
                                          ? Icons.check_circle_rounded
                                          : Icons.radio_button_unchecked_rounded,
                                      size: 20,
                                      color: row.completed
                                          ? palette.semanticSuccess
                                          : palette.inkMuted,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Remove set',
                                    constraints: const BoxConstraints(
                                      minWidth: 32,
                                      minHeight: 36,
                                    ),
                                    padding: EdgeInsets.zero,
                                    onPressed: () => _removeSet(block, setIdx),
                                    icon: Icon(
                                      Icons.remove_circle_outline_rounded,
                                      size: 18,
                                      color: palette.inkMuted,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: () => _addSet(block),
                              icon: const Icon(Icons.add_rounded, size: 16),
                              label: const Text('Add Set'),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                  OutlinedButton.icon(
                    key: const Key('edit-workout-add-exercise-btn'),
                    onPressed: _addExercise,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Exercise'),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
              decoration: BoxDecoration(
                color: palette.surfaceCard,
                border: Border(top: BorderSide(color: palette.borderHairline)),
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('save-workout-session-btn'),
                  onPressed: _save,
                  child: const Text('Save Changes'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickExercisePickerSheet extends StatefulWidget {
  const _QuickExercisePickerSheet({
    required this.exercises,
    required this.existingIds,
  });

  final List<Exercise> exercises;
  final Set<String> existingIds;

  @override
  State<_QuickExercisePickerSheet> createState() =>
      _QuickExercisePickerSheetState();
}

class _QuickExercisePickerSheetState extends State<_QuickExercisePickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    final q = _query.trim();
    final List<Exercise> filtered;
    if (q.isEmpty) {
      filtered = widget.exercises;
    } else {
      final scored = <({Exercise ex, double score})>[];
      for (final e in widget.exercises) {
        final m = FuzzySearch.match(
          q,
          '${e.name} ${e.primaryMuscle.label} ${e.equipment.label}',
        );
        if (m != null) {
          scored.add((ex: e, score: m.score));
        }
      }
      scored.sort((a, b) => b.score.compareTo(a.score));
      filtered = scored.map((s) => s.ex).toList();
    }

    return FractionallySizedBox(
      heightFactor: 0.8,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          18,
          12,
          18,
          MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: Column(
          children: [
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: palette.borderStrong,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _searchCtrl,
              autofocus: true,
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'Search exercises to add...',
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.separated(
                itemCount: filtered.length,
                separatorBuilder: (_, _) =>
                    Divider(height: 1, color: palette.borderHairline),
                itemBuilder: (ctx, idx) {
                  final ex = filtered[idx];
                  final alreadyIn = widget.existingIds.contains(ex.id);
                  return ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    title: Text(
                      ex.name,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: palette.inkPrimary,
                      ),
                    ),
                    subtitle: Text(
                      '${ex.primaryMuscle.label} · ${ex.equipment.label}',
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.inkSecondary,
                      ),
                    ),
                    trailing: alreadyIn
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
                          ),
                    onTap: () => Navigator.of(context).pop(ex),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

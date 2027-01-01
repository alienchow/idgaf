import 'package:material_ui/material_ui.dart';

import '../engine/fuzzy_search.dart';
import '../models/models.dart';
import '../state/gym_store.dart';
import '../theme/ironiq_theme.dart';

/// Result returned when an exercise is added mid-workout from
/// [showActiveAddExerciseSheet].
class AddedExerciseResult {
  const AddedExerciseResult({
    required this.exercise,
    required this.savedToRoutineDay,
  });

  final Exercise exercise;
  final bool savedToRoutineDay;
}

/// Renders [title] with [FuzzySearch] matched characters highlighted in the
/// active theme's accent color.
Widget buildFuzzyHighlightedText(
  BuildContext context,
  String title,
  String query, {
  required TextStyle style,
  int maxLines = 2,
}) {
  final trimmed = query.trim();
  if (trimmed.isEmpty) {
    return Text(
      title,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
  final match = FuzzySearch.match(trimmed, title);
  if (match == null || match.matchedIndices.isEmpty) {
    return Text(
      title,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
  final palette = IronIQPalette.of(context);
  final spans = <TextSpan>[];
  var i = 0;
  while (i < title.length) {
    final isHit = match.matchedIndices.contains(i);
    var j = i + 1;
    while (j < title.length && match.matchedIndices.contains(j) == isHit) {
      j++;
    }
    spans.add(
      TextSpan(
        text: title.substring(i, j),
        style: isHit
            ? style.copyWith(
                color: palette.accentSignal,
                backgroundColor: palette.accentSignalTint,
                fontWeight: FontWeight.w700,
              )
            : style,
      ),
    );
    i = j;
  }
  return Text.rich(
    TextSpan(children: spans),
    maxLines: maxLines,
    overflow: TextOverflow.ellipsis,
  );
}

/// Builds a compact semantic safety badge for an exercise in full-library
/// pickers (`Excluded`, `Injury Avoid`, `Injury Caution`, or `Injury Safe`).
/// Returns `null` when no guardrail or active injury applies.
Widget? buildExerciseSafetyBadge(
  BuildContext context,
  GymStore store,
  Exercise exercise, {
  bool showSafeWhenInjured = false,
}) {
  final palette = IronIQPalette.of(context);
  final excluded = isExerciseContraindicated(
    exercise,
    excludedPatterns: store.userProfile.excludedPatterns,
    excludedExerciseIds: store.userProfile.excludedExerciseIds,
  );
  if (excluded) {
    return Container(
      key: Key('safety-badge-excluded-${exercise.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: palette.semanticDangerTint,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        'Excluded',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: palette.semanticDanger,
        ),
      ),
    );
  }

  final injAdj = store.injuryAdjustmentForExercise(exercise.id);
  if (injAdj.isAffected) {
    final isAvoid = injAdj.avoidRecommended;
    return Container(
      key: Key(
        'safety-badge-${isAvoid ? 'injury-avoid' : 'injury-caution'}-${exercise.id}',
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: isAvoid
            ? palette.semanticDangerTint
            : palette.semanticWarningTint,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        isAvoid ? 'Injury Avoid' : 'Injury Caution',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: isAvoid ? palette.semanticDanger : palette.semanticWarning,
        ),
      ),
    );
  }

  if (showSafeWhenInjured && store.userProfile.activeInjuries.isNotEmpty) {
    return Container(
      key: Key('safety-badge-injury-safe-${exercise.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: palette.semanticSuccessTint,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        'Injury Safe',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: palette.semanticSuccess,
        ),
      ),
    );
  }

  return null;
}

/// Opens the mid-workout fuzzy-search exercise picker bottom sheet.
Future<AddedExerciseResult?> showActiveAddExerciseSheet(
  BuildContext context,
  GymStore store,
) {
  return showModalBottomSheet<AddedExerciseResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => ActiveAddExerciseSheet(store: store),
  );
}

/// Fast FuzzySearch exercise picker for adding any built-in, custom, or
/// previously removed exercise mid-workout, with muscle-group filter chips and
/// an optional "Also save to routine day" toggle (defaulting to today only).
class ActiveAddExerciseSheet extends StatefulWidget {
  const ActiveAddExerciseSheet({super.key, required this.store});

  final GymStore store;

  @override
  State<ActiveAddExerciseSheet> createState() => _ActiveAddExerciseSheetState();
}

class _ActiveAddExerciseSheetState extends State<ActiveAddExerciseSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  MuscleGroup? _selectedMuscle;
  bool _alsoSaveToRoutineDay = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final palette = IronIQPalette.of(context);
        final activeDayName =
            widget.store.activeSession?.dayName ?? 'routine day';
        final results = widget.store.searchExercises(
          query: _query,
          muscle: _selectedMuscle,
        );
        final activeIds = widget.store.activeSession?.exercises
                .map((e) => e.exerciseId)
                .toSet() ??
            const <String>{};

        return DraggableScrollableSheet(
          key: const Key('active-add-exercise-sheet'),
          expand: false,
          initialChildSize: 0.84,
          minChildSize: 0.55,
          maxChildSize: 0.95,
          builder: (ctx, scrollCtrl) {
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
                                      'Add Exercise',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w600,
                                        color: palette.inkPrimary,
                                      ),
                                    ),
                                    Text(
                                      '${results.length} of ${widget.store.allExercises.length} exercises',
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
                          const SizedBox(height: 10),
                          TextField(
                            key: const Key('add-exercise-search-input'),
                            controller: _searchCtrl,
                            style: const TextStyle(fontSize: 15),
                            decoration: InputDecoration(
                              prefixIcon: const Icon(Icons.search_rounded),
                              hintText:
                                  'Fuzzy search name, muscle, or equipment...',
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
                  // Edge-to-edge horizontal muscle group filter chips (zero mid-sheet clipping)
                  SliverToBoxAdapter(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Row(
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              key: const Key(
                                'add-exercise-muscle-chip-all',
                              ),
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
                                  'add-exercise-muscle-chip-${m.name}',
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
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Optional "Also save to routine day" toggle (default false = today only)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: palette.cardDecoration(
                              color: _alsoSaveToRoutineDay
                                  ? palette.accentSignalTint.withValues(
                                      alpha: palette.isDark ? 0.5 : 0.7,
                                    )
                                  : palette.surfaceCard,
                              borderColor: _alsoSaveToRoutineDay
                                  ? palette.accentSignal.withValues(alpha: 0.4)
                                  : palette.borderHairline,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Also save to routine day',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: palette.inkPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 1),
                                      Text(
                                        _alsoSaveToRoutineDay
                                            ? 'Will also be added to $activeDayName permanently'
                                            : 'Today only · saved routine stays unchanged',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: palette.inkSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Switch.adaptive(
                                  key: const Key(
                                    'add-exercise-save-routine-switch',
                                  ),
                                  value: _alsoSaveToRoutineDay,
                                  activeTrackColor: palette.accentSignal,
                                  onChanged: (val) => setState(
                                    () => _alsoSaveToRoutineDay = val,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (results.isEmpty)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        18,
                        24,
                        18,
                        24 + bottomInset,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'No matching exercises found.',
                              key: const Key('add-exercise-empty-state'),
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
                    )
                  else
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        18,
                        0,
                        18,
                        16 + bottomInset,
                      ),
                      sliver: SliverList.separated(
                        itemCount: results.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (ctx, i) {
                          final ex = results[i];
                          final alreadyAdded = activeIds.contains(ex.id);
                          final safetyBadge = buildExerciseSafetyBadge(
                            ctx,
                            widget.store,
                            ex,
                            showSafeWhenInjured: true,
                          );
                          return Material(
                            color: alreadyAdded
                                ? palette.surfaceSubtle
                                : palette.surfaceCard,
                            borderRadius: BorderRadius.circular(14),
                            child: InkWell(
                              key: Key('add-exercise-item-${ex.id}'),
                              borderRadius: BorderRadius.circular(14),
                              onTap: alreadyAdded
                                  ? null
                                  : () async {
                                      final added = await widget.store
                                          .addExerciseToActiveSession(
                                        ex.id,
                                        alsoAddToRoutineDay:
                                            _alsoSaveToRoutineDay,
                                      );
                                      if (ctx.mounted) {
                                        Navigator.of(ctx).pop(
                                          added
                                              ? AddedExerciseResult(
                                                  exercise: ex,
                                                  savedToRoutineDay:
                                                      _alsoSaveToRoutineDay,
                                                )
                                              : null,
                                        );
                                      }
                                    },
                              child: Container(
                                constraints:
                                    const BoxConstraints(minHeight: 60),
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
                                  children: [
                                    palette.equipmentBadge(
                                      ex.equipment,
                                      size: 36,
                                      radius: 10,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          buildFuzzyHighlightedText(
                                            ctx,
                                            ex.name,
                                            _query,
                                            style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 14.5,
                                              color: alreadyAdded
                                                  ? palette.inkMuted
                                                  : palette.inkPrimary,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            children: [
                                              Text(
                                                '${ex.primaryMuscle.label} · ${ex.equipment.label}${ex.isCustom ? ' · Custom' : ''}',
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: IronIQTheme.bodySecondary
                                                    .copyWith(
                                                  fontSize: 12,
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
                                    if (alreadyAdded)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: palette.semanticSuccessTint,
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          'Added',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: palette.semanticSuccess,
                                          ),
                                        ),
                                      )
                                    else
                                      Icon(
                                        Icons.add_circle_outline_rounded,
                                        color: palette.accentSignal,
                                        size: 24,
                                      ),
                                  ],
                                ),
                              ),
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
      },
    );
  }
}

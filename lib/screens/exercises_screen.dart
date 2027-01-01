import 'package:material_ui/material_ui.dart';

import '../engine/fuzzy_search.dart';
import '../models/models.dart';
import '../state/gym_store.dart';
import '../theme/ironiq_theme.dart';
import '../widgets/plate_loader_sheet.dart';
import '../widgets/store_scope.dart';
import '../widgets/youtube_form_sheet.dart';

export '../engine/pr_history_calculator.dart';

/// Exercise Library screen in Storyboard A (Braun Paper Ledger) aesthetic:
/// clean `#FFFFFF` fuzzy search bar with highlighted matches, compact
/// multi-select Muscle & Equipment dropdowns, and tappable cards.
class ExercisesScreen extends StatefulWidget {
  const ExercisesScreen({super.key});

  @override
  State<ExercisesScreen> createState() => _ExercisesScreenState();
}

class _ExercisesScreenState extends State<ExercisesScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  final Set<MuscleGroup> _selectedMuscles = {};
  final Set<EquipmentType> _selectedEquipments = {};

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _showCustomExerciseSheet(
    BuildContext context,
    GymStore store, {
    Exercise? existing,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _CustomExerciseSheet(store: store, existing: existing),
    );
  }

  Future<void> _showMultiSelectSheet<T>({
    required BuildContext context,
    required String title,
    required List<T> options,
    required Set<T> selected,
    required String Function(T) labelOf,
    required void Function(Set<T>) onApply,
  }) async {
    final draft = Set<T>.from(selected);
    final result = await showModalBottomSheet<Set<T>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final p = IronIQPalette.of(ctx);
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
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
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w600,
                              color: p.inkPrimary,
                            ),
                          ),
                        ),
                        if (draft.isNotEmpty)
                          TextButton(
                            onPressed: () => setSheetState(draft.clear),
                            child: const Text('Clear'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(ctx).height * 0.5,
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: options.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, idx) {
                          final item = options[idx];
                          final isChecked = draft.contains(item);
                          return CheckboxListTile(
                            value: isChecked,
                            dense: false,
                            controlAffinity: ListTileControlAffinity.trailing,
                            activeColor: p.accentSignal,
                            checkColor: Colors.white,
                            title: Text(
                              labelOf(item),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: isChecked
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: p.inkPrimary,
                              ),
                            ),
                            onChanged: (checked) {
                              setSheetState(() {
                                if (checked == true) {
                                  draft.add(item);
                                } else {
                                  draft.remove(item);
                                }
                              });
                            },
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(draft),
                      child: Text(
                        draft.isEmpty
                            ? 'Show All'
                            : 'Apply (${draft.length})',
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (result != null) {
      onApply(result);
    }
  }

  Widget _buildHighlightedTitle(
    BuildContext context,
    String title,
    String query,
  ) {
    final p = IronIQPalette.of(context);
    final baseStyle = TextStyle(
      fontSize: 15.5,
      fontWeight: FontWeight.w600,
      color: p.inkPrimary,
    );
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return Text(title, style: baseStyle);
    }
    final match = FuzzySearch.match(trimmed, title);
    if (match == null || match.matchedIndices.isEmpty) {
      return Text(title, style: baseStyle);
    }
    final spans = <TextSpan>[];
    int i = 0;
    while (i < title.length) {
      final isHit = match.matchedIndices.contains(i);
      int j = i + 1;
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
    return Text.rich(TextSpan(children: spans));
  }

  String _muscleDropdownLabel() {
    if (_selectedMuscles.isEmpty) return 'Muscles';
    if (_selectedMuscles.length == 1) return _selectedMuscles.first.label;
    return 'Muscles (${_selectedMuscles.length})';
  }

  String _equipmentDropdownLabel() {
    if (_selectedEquipments.isEmpty) return 'Equipment';
    if (_selectedEquipments.length == 1) return _selectedEquipments.first.label;
    return 'Equipment (${_selectedEquipments.length})';
  }

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);
    final store = GymStoreScope.of(context);
    final results = store.searchExercises(
      query: _query,
      muscles: _selectedMuscles,
      equipments: _selectedEquipments,
    );
    final hasFilters =
        _selectedMuscles.isNotEmpty || _selectedEquipments.isNotEmpty;

    return SafeArea(
      top: false,
      bottom: false,
      child: Column(
        children: [
          // Storyboard A Header
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Library', style: IronIQTheme.screenTitle),
                      const SizedBox(height: 2),
                      Text(
                        '${results.length} exercises · tap any card for form guide',
                        style: IronIQTheme.bodySecondary.copyWith(
                          color: p.inkSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  key: const Key('create-custom-exercise-btn'),
                  onPressed: () => _showCustomExerciseSheet(context, store),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Semantics(
                    label: 'Create custom exercise',
                    excludeSemantics: true,
                    child: const Text('Custom'),
                  ),
                ),
              ],
            ),
          ),

          // Fuzzy Search Input + Compact Multi-Select Dropdowns
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
            child: Column(
              children: [
                TextField(
                  key: const Key('exercise-search-input'),
                  controller: _searchCtrl,
                  style: const TextStyle(fontSize: 15),
                  decoration: InputDecoration(
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: p.inkMuted,
                    ),
                    hintText: 'Fuzzy search exercises (e.g. "inc db", "rdl")...',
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
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const Key('muscle-filter-dropdown'),
                        onPressed: () => _showMultiSelectSheet<MuscleGroup>(
                          context: context,
                          title: 'Filter by Muscle Group',
                          options: MuscleGroup.values,
                          selected: _selectedMuscles,
                          labelOf: (m) => m.label,
                          onApply: (next) => setState(() {
                            _selectedMuscles
                              ..clear()
                              ..addAll(next);
                          }),
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          backgroundColor: _selectedMuscles.isNotEmpty
                              ? p.inkPrimary
                              : p.surfaceCard,
                          foregroundColor: _selectedMuscles.isNotEmpty
                              ? p.surfaceCard
                              : p.inkPrimary,
                          side: BorderSide(
                            color: _selectedMuscles.isNotEmpty
                                ? p.inkPrimary
                                : p.borderHairline,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                _muscleDropdownLabel(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const Icon(Icons.keyboard_arrow_down_rounded, size: 19),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        key: const Key('equipment-filter-dropdown'),
                        onPressed: () => _showMultiSelectSheet<EquipmentType>(
                          context: context,
                          title: 'Filter by Equipment',
                          options: EquipmentType.values,
                          selected: _selectedEquipments,
                          labelOf: (e) => e.label,
                          onApply: (next) => setState(() {
                            _selectedEquipments
                              ..clear()
                              ..addAll(next);
                          }),
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          backgroundColor: _selectedEquipments.isNotEmpty
                              ? p.inkPrimary
                              : p.surfaceCard,
                          foregroundColor: _selectedEquipments.isNotEmpty
                              ? p.surfaceCard
                              : p.inkPrimary,
                          side: BorderSide(
                            color: _selectedEquipments.isNotEmpty
                                ? p.inkPrimary
                                : p.borderHairline,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                _equipmentDropdownLabel(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const Icon(Icons.keyboard_arrow_down_rounded, size: 19),
                          ],
                        ),
                      ),
                    ),
                    if (hasFilters) ...[
                      const SizedBox(width: 6),
                      IconButton(
                        key: const Key('clear-library-filters-btn'),
                        tooltip: 'Clear filters',
                        onPressed: () => setState(() {
                          _selectedMuscles.clear();
                          _selectedEquipments.clear();
                        }),
                        style: IconButton.styleFrom(
                          minimumSize: const Size(44, 44),
                        ),
                        icon: Icon(Icons.close_rounded, color: p.inkSecondary),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),

          // Exercise Directory List (tap card directly to open workout detail)
          Expanded(
            child: results.isEmpty
                ? Center(
                    child: Text(
                      'No exercises match your filters.',
                      style: IronIQTheme.bodySecondary
                          .copyWith(color: p.inkSecondary),
                    ),
                  )
                : ListView.builder(
                    padding: EdgeInsets.fromLTRB(
                      18,
                      4,
                      18,
                      32 + MediaQuery.paddingOf(context).bottom,
                    ),
                    itemCount: results.length,
                    itemBuilder: (context, i) {
                      final ex = results[i];
                      return Container(
                        key: Key('exercise-row-${ex.id}'),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: p.cardDecoration(),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            key: Key('lib-video-${ex.id}'),
                            borderRadius: BorderRadius.circular(16),
                            onTap: () => showYoutubeFormSheet(context, ex),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                              child: Row(
                                children: [
                                  p.equipmentBadge(ex.equipment, size: 38),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            _buildHighlightedTitle(
                                              context,
                                              ex.name,
                                              _query,
                                            ),
                                            if (ex.isCustom)
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 7,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: p.semanticInfoTint,
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  'Custom',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: p.semanticInfo,
                                                  ),
                                                ),
                                              ),
                                            if (store.isPlateLoadedExercise(ex) &&
                                                store.hasCustomBaseWeight(ex.id))
                                              Container(
                                                key: Key(
                                                  'lib-custom-base-${ex.id}',
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 7,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: p.surfaceSubtle,
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                  border: Border.all(
                                                    color: p.borderHairline,
                                                    width: 1.0,
                                                  ),
                                                ),
                                                child: Text(
                                                  '${store.plateProfileFor(ex).baseLabel} ${formatWeightInUnit(store.effectiveBaseWeightKg(ex), store.weightUnit)} ${store.weightUnit.label}',
                                                  style: IronIQTheme
                                                      .tabularNumeric
                                                      .copyWith(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: p.inkSecondary,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${ex.primaryMuscle.label} · ${ex.equipment.label} · ${ex.defaultRepRangeMin}–${ex.defaultRepRangeMax} reps',
                                          style: IronIQTheme.bodySecondary
                                              .copyWith(
                                            color: p.inkSecondary,
                                            fontSize: 13,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (ex.isCustom) ...[
                                    IconButton(
                                      tooltip: 'Edit custom exercise ${ex.name}',
                                      onPressed: () => _showCustomExerciseSheet(
                                        context,
                                        store,
                                        existing: ex,
                                      ),
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 20,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip:
                                          'Delete custom exercise ${ex.name}',
                                      onPressed: () =>
                                          store.deleteCustomExercise(ex.id),
                                      icon: Icon(
                                        Icons.delete_outline_rounded,
                                        size: 20,
                                        color: p.semanticDanger,
                                      ),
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
    );
  }
}

class _CustomExerciseSheet extends StatefulWidget {
  const _CustomExerciseSheet({required this.store, this.existing});

  final GymStore store;
  final Exercise? existing;

  @override
  State<_CustomExerciseSheet> createState() => _CustomExerciseSheetState();
}

class _CustomExerciseSheetState extends State<_CustomExerciseSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _youtubeCtrl;
  late final TextEditingController _cuesCtrl;
  late MuscleGroup _muscle;
  late EquipmentType _equipment;
  String? _nameError;
  String? _youtubeError;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _youtubeCtrl = TextEditingController(text: e?.watchUrl ?? '');
    _cuesCtrl = TextEditingController(text: e?.formCues.join('\n') ?? '');
    _muscle = e?.primaryMuscle ?? MuscleGroup.chest;
    _equipment = e?.equipment ?? EquipmentType.dumbbell;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _youtubeCtrl.dispose();
    _cuesCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Exercise name cannot be empty.');
      return;
    }

    final rawYt = _youtubeCtrl.text.trim();
    if (rawYt.isNotEmpty && sanitizeYoutubeVideoId(rawYt) == null) {
      setState(() {
        _youtubeError =
            'Enter a valid YouTube URL or 11-character YouTube video ID.';
      });
      return;
    }

    final cues = _cuesCtrl.text
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    if (widget.existing != null) {
      await widget.store.updateCustomExercise(
        widget.existing!.copyWith(
          name: name,
          primaryMuscle: _muscle,
          equipment: _equipment,
          isBodyweight: _equipment == EquipmentType.bodyweight,
          formCues: cues,
        ),
        youtubeVideoInput: rawYt,
      );
    } else {
      await widget.store.addCustomExercise(
        name: name,
        primaryMuscle: _muscle,
        equipment: _equipment,
        formCues: cues,
        youtubeVideoInput: rawYt.isEmpty ? null : rawYt,
      );
    }

    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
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
              isEdit ? 'Edit Custom Exercise' : 'Create Custom Exercise',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: IronIQPalette.of(context).inkPrimary,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('custom-exercise-name-input'),
              controller: _nameCtrl,
              style: const TextStyle(fontSize: 15.5),
              decoration: InputDecoration(
                labelText: 'Exercise Name',
                hintText: 'e.g. Chest-Supported T-Bar Row',
                errorText: _nameError,
              ),
              onChanged: (_) {
                if (_nameError != null) {
                  setState(() => _nameError = null);
                }
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<MuscleGroup>(
                    initialValue: _muscle,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Muscle'),
                    items: MuscleGroup.values
                        .map(
                          (m) => DropdownMenuItem(
                            value: m,
                            child: Text(
                              m.label,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _muscle = v);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<EquipmentType>(
                    initialValue: _equipment,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Equipment'),
                    items: EquipmentType.values
                        .map(
                          (eq) => DropdownMenuItem(
                            value: eq,
                            child: Text(
                              eq.label,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _equipment = v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('custom-exercise-youtube-input'),
              controller: _youtubeCtrl,
              style: const TextStyle(fontSize: 15),
              decoration: InputDecoration(
                labelText: 'YouTube Form Video URL or ID (optional)',
                hintText: 'https://youtu.be/...',
                errorText: _youtubeError,
              ),
              onChanged: (_) {
                if (_youtubeError != null) {
                  setState(() => _youtubeError = null);
                }
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _cuesCtrl,
              maxLines: 3,
              style: const TextStyle(fontSize: 15),
              decoration: const InputDecoration(
                labelText: 'Form Cues (one per line, optional)',
                hintText: 'Brace core\nPause at bottom',
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('save-custom-exercise-btn'),
                onPressed: _save,
                child: Semantics(
                  label: isEdit
                      ? 'Save custom exercise changes'
                      : 'Add custom exercise',
                  excludeSemantics: true,
                  child: Text(isEdit ? 'Save Changes' : 'Add to Library'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

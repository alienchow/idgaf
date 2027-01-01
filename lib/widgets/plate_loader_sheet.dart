import 'package:material_ui/material_ui.dart';

import '../engine/plate_loader_engine.dart';
import '../models/models.dart';
import '../state/gym_store.dart';
import '../storage/app_storage.dart';
import '../theme/ironiq_theme.dart';

/// Quarter-kilo-aware formatter for plate and base weights.
String formatPlateWeight(double value) {
  if (!value.isFinite) return '0';
  final rounded = double.parse(value.toStringAsFixed(2));
  if ((rounded - rounded.roundToDouble()).abs() < 0.005) {
    return rounded.round().toString();
  }
  if (((rounded * 10) - (rounded * 10).roundToDouble()).abs() < 0.005) {
    return rounded.toStringAsFixed(1);
  }
  return rounded.toStringAsFixed(2);
}

/// Formats a kg weight in the user's preferred [WeightUnit].
String formatWeightInUnit(double kg, WeightUnit unit) {
  if (unit == WeightUnit.lb) {
    return formatPlateWeight(double.parse(unit.fromKg(kg).toStringAsFixed(1)));
  }
  return formatPlateWeight(kg);
}

/// Opens the reusable Braun Paper Ledger Base Weight Editor bottom sheet for a
/// plate-loaded exercise. Returns `true` if the user saved or reset the base
/// weight, or `false`/`null` if dismissed without changes.
Future<bool?> showBaseWeightEditorSheet(
  BuildContext context, {
  required GymStore store,
  required Exercise exercise,
  double? previewTotalWeightKg,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _BaseWeightEditorSheet(
      store: store,
      exercise: exercise,
      previewTotalWeightKg: previewTotalWeightKg,
    ),
  );
}

/// Visual optimal plate breakdown card for the One-Thumb Weight Stepper sheet
/// and Base Weight Editor preview.
class PlateBreakdownCard extends StatelessWidget {
  const PlateBreakdownCard({
    super.key,
    required this.exercise,
    required this.plan,
    required this.hasCustomBaseWeight,
    required this.unit,
    this.onEditBaseWeight,
    this.onSelectErgonomicKg,
  });

  final Exercise exercise;
  final PlateLoadPlan plan;
  final bool hasCustomBaseWeight;
  final WeightUnit unit;
  final VoidCallback? onEditBaseWeight;
  final ValueChanged<double>? onSelectErgonomicKg;

  (Color bg, Color fg, Color border) _plateColors(
    IronIQPalette palette,
    double plateWeight,
  ) {
    final isLb = plan.unitLabel == 'lb';
    if ((!isLb && plateWeight >= 25.0) || (isLb && plateWeight >= 45.0)) {
      return (
        palette.accentSignalTint,
        palette.accentSignal,
        palette.accentSignal.withValues(alpha: 0.35),
      );
    }
    if ((!isLb && plateWeight >= 20.0) || (isLb && plateWeight >= 35.0)) {
      return (
        palette.semanticInfoTint,
        palette.semanticInfo,
        palette.semanticInfo.withValues(alpha: 0.35),
      );
    }
    if ((!isLb && plateWeight >= 15.0) || (isLb && plateWeight >= 25.0)) {
      return (
        palette.semanticWarningTint,
        palette.semanticWarning,
        palette.semanticWarning.withValues(alpha: 0.35),
      );
    }
    if (plateWeight >= 10.0) {
      return (
        palette.semanticSuccessTint,
        palette.semanticSuccess,
        palette.semanticSuccess.withValues(alpha: 0.35),
      );
    }
    return (
      palette.surfaceSubtle,
      palette.inkPrimary,
      palette.borderStrong,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    final grouped = plan.groupedPlatesPerSide;
    final unitLbl = plan.unitLabel;
    final baseStr = '${formatPlateWeight(plan.baseWeightKg)} $unitLbl';
    final plateCountText = plan.isEmptyBaseOnly
        ? '0 plates'
        : '${plan.totalPlateCount} ${plan.totalPlateCount == 1 ? 'plate' : 'plates'} total';
    final sideSuffix = plan.isSymmetric ? ' / side' : ' on peg';
    final ergonomic = plan.ergonomicAlternative;

    return Container(
      key: Key('plate-breakdown-card-${exercise.id}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: palette.bgCanvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.borderHairline, width: 1.0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Base weight label + Custom badge + 1-tap Edit Base Weight
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${plan.baseLabel} $baseStr',
                      key: Key('plate-breakdown-base-${exercise.id}'),
                      style: IronIQTheme.tabularNumeric.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: palette.inkPrimary,
                      ),
                    ),
                    if (hasCustomBaseWeight)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: palette.semanticInfoTint,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Custom',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: palette.semanticInfo,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (onEditBaseWeight != null) ...[
                const SizedBox(width: 8),
                InkWell(
                  key: Key('edit-base-weight-btn-${exercise.id}'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: onEditBaseWeight,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 40),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.tune_rounded,
                            size: 14,
                            color: palette.accentSignal,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Edit Base',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: palette.accentSignal,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),

          // Visual plate pills per side (Wrap guarantees zero overflow at 2.0× text)
          if (grouped.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: palette.surfaceCard,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: palette.borderHairline, width: 1.0),
              ),
              child: Text(
                'Empty ${plan.baseLabel} · no plates',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: palette.inkSecondary,
                ),
              ),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ...grouped.map((entry) {
                  final (bg, fg, border) =
                      _plateColors(palette, entry.plateWeight);
                  final label = entry.countPerSide > 1
                      ? '${entry.countPerSide}×${formatPlateWeight(entry.plateWeight)} $unitLbl'
                      : '${formatPlateWeight(entry.plateWeight)} $unitLbl';
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: border, width: 1.0),
                    ),
                    child: Text(
                      label,
                      style: IronIQTheme.tabularNumeric.copyWith(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                  );
                }),
                Text(
                  sideSuffix,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: palette.inkMuted,
                  ),
                ),
              ],
            ),

          const SizedBox(height: 8),

          // Summary line with achievable total load and total plate count
          Text(
            () {
              final totalStr =
                  '${formatPlateWeight(plan.totalWeightKg)} $unitLbl';
              final closestTag = plan.isExactMatch ? '' : ' closest';
              if (plan.isEmptyBaseOnly) {
                return '$baseStr ${plan.baseLabel.toLowerCase()} = $totalStr$closestTag ($plateCountText)';
              }
              return '$baseStr ${plan.baseLabel.toLowerCase()} + ${plan.shortPlatesLabel} = $totalStr$closestTag ($plateCountText)';
            }(),
            key: Key('plate-breakdown-summary-${exercise.id}'),
            style: IronIQTheme.tabularNumeric.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: palette.inkSecondary,
            ),
          ),

          // Optional ergonomic fewer-plates suggestion
          if (ergonomic != null && onSelectErgonomicKg != null) ...[
            const SizedBox(height: 8),
            InkWell(
              key: Key('plate-ergonomic-alt-${exercise.id}'),
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                final altKg = unit == WeightUnit.lb
                    ? unit.toKg(ergonomic.totalWeightKg)
                    : ergonomic.totalWeightKg;
                onSelectErgonomicKg!(altKg);
              },
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: palette.semanticSuccessTint,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: palette.semanticSuccess.withValues(alpha: 0.3),
                    width: 1.0,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.bolt_rounded,
                      size: 15,
                      color: palette.semanticSuccess,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Fewer plates: ${formatPlateWeight(ergonomic.totalWeightKg)} $unitLbl (${ergonomic.shortPlatesLabel} · ${ergonomic.totalPlateCount} plates)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: palette.semanticSuccess,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Use',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: palette.semanticSuccess,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BaseWeightEditorSheet extends StatefulWidget {
  const _BaseWeightEditorSheet({
    required this.store,
    required this.exercise,
    this.previewTotalWeightKg,
  });

  final GymStore store;
  final Exercise exercise;
  final double? previewTotalWeightKg;

  @override
  State<_BaseWeightEditorSheet> createState() => _BaseWeightEditorSheetState();
}

class _BaseWeightEditorSheetState extends State<_BaseWeightEditorSheet> {
  static const List<double> _venuePresetsKg = [0, 9, 15, 20, 45, 47, 53];

  late final TextEditingController _inputCtrl;
  late double _draftKg;
  String? _errorText;

  PlateEquipmentProfile get _profile =>
      widget.store.plateProfileFor(widget.exercise);

  WeightUnit get _unit => widget.store.weightUnit;

  @override
  void initState() {
    super.initState();
    _draftKg = widget.store.effectiveBaseWeightKg(widget.exercise);
    _inputCtrl = TextEditingController(
      text: formatWeightInUnit(_draftKg, _unit),
    );
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    super.dispose();
  }

  void _setDraftKg(double kg) {
    final clamped = PlateLoaderEngine.sanitizeBaseWeightKg(kg);
    setState(() {
      _draftKg = clamped;
      _errorText = null;
      _inputCtrl.text = formatWeightInUnit(clamped, _unit);
      _inputCtrl.selection = TextSelection.collapsed(
        offset: _inputCtrl.text.length,
      );
    });
  }

  void _stepDraft(int direction) {
    if (_unit == WeightUnit.lb) {
      final currentLb = _unit.fromKg(_draftKg);
      final nextLb = (currentLb.roundToDouble() + direction).clamp(0.0, 440.9);
      _setDraftKg(_unit.toKg(nextLb));
    } else {
      final nextKg = (_draftKg + direction).clamp(
        0.0,
        PlateLoaderEngine.maxBaseWeightKg,
      );
      _setDraftKg(nextKg);
    }
  }

  void _onInputChanged(String raw) {
    final trimmed = raw.trim();
    final maxStr = formatWeightInUnit(
      PlateLoaderEngine.maxBaseWeightKg,
      _unit,
    );
    if (trimmed.isEmpty) {
      setState(
        () => _errorText = 'Enter a weight between 0 and $maxStr ${_unit.label}.',
      );
      return;
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite || parsed < 0) {
      setState(() => _errorText = 'Enter a valid non-negative number.');
      return;
    }
    final asKg = _unit.toKg(parsed);
    if (asKg > PlateLoaderEngine.maxBaseWeightKg + 0.01) {
      setState(
        () => _errorText = 'Maximum base weight is $maxStr ${_unit.label}.',
      );
      return;
    }
    setState(() {
      _draftKg = PlateLoaderEngine.sanitizeBaseWeightKg(asKg);
      _errorText = null;
    });
  }

  Future<void> _save() async {
    if (_errorText != null) return;
    final trimmed = _inputCtrl.text.trim();
    final parsed = double.tryParse(trimmed);
    if (trimmed.isEmpty || parsed == null || !parsed.isFinite || parsed < 0) {
      setState(() => _errorText = 'Enter a valid non-negative number.');
      return;
    }
    final kg = PlateLoaderEngine.sanitizeBaseWeightKg(_draftKg);
    final isDefault = (kg - _profile.defaultBaseWeightKg).abs() < 0.01;
    await widget.store.setExerciseBaseWeight(
      widget.exercise.id,
      isDefault ? null : kg,
    );
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _resetToDefault() async {
    await widget.store.setExerciseBaseWeight(widget.exercise.id, null);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    final profile = _profile;
    final unit = _unit;
    final hasCustom = widget.store.hasCustomBaseWeight(widget.exercise.id);
    final defaultKg = profile.defaultBaseWeightKg;
    final isAtDefault = (_draftKg - defaultKg).abs() < 0.01;

    // Live plate load preview using the draft base weight
    final previewTargetKg = widget.previewTotalWeightKg ??
        (defaultKg > 0 ? defaultKg + profile.plateStepKg * 4 : 40.0);
    final PlateLoadPlan previewPlan;
    if (unit == WeightUnit.lb) {
      const kgToLb = 2.2046226218;
      previewPlan = PlateLoaderEngine.optimizeLoad(
        targetTotalKg:
            double.parse((previewTargetKg * kgToLb).toStringAsFixed(2)),
        baseWeightKg: double.parse((_draftKg * kgToLb).toStringAsFixed(2)),
        isSymmetric: profile.isSymmetric,
        baseLabel: profile.baseLabel,
        plates: profile.availablePlatesLb,
        unitLabel: 'lb',
        maxTotalKg: PlateLoaderEngine.maxLoadableWeightKg * 2.5,
        maxBaseWeight: PlateLoaderEngine.maxBaseWeightKg * 2.5,
        maxErgonomicDeltaKg: 6.5,
      );
    } else {
      previewPlan = PlateLoaderEngine.optimizeLoad(
        targetTotalKg: previewTargetKg,
        baseWeightKg: _draftKg,
        isSymmetric: profile.isSymmetric,
        baseLabel: profile.baseLabel,
        plates: profile.availablePlatesKg,
      );
    }

    final stepDisplay = unit == WeightUnit.lb
        ? '${formatPlateWeight(profile.plateStepLb)} lb'
        : '${formatPlateWeight(profile.plateStepKg)} kg';

    return Container(
      key: Key('base-weight-editor-sheet-${widget.exercise.id}'),
      decoration: BoxDecoration(
        color: palette.surfaceCard,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
            const SizedBox(height: 16),
            Text(
              '${profile.baseLabel} Base Weight',
              textAlign: TextAlign.center,
              style: IronIQTheme.cardTitle.copyWith(fontSize: 19),
            ),
            const SizedBox(height: 3),
            Text(
              '${widget.exercise.name} · ${profile.isSymmetric ? '2-sided sleeves' : 'Single peg'} · $stepDisplay step',
              textAlign: TextAlign.center,
              style: IronIQTheme.bodySecondary.copyWith(
                color: palette.inkSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 16),

            // One-Thumb Base Weight Stepper + Numeric Input
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _BaseStepCircleButton(
                  key: Key('base-weight-dec-${widget.exercise.id}'),
                  icon: Icons.remove_rounded,
                  semanticLabel: 'Decrease base weight',
                  onTap: _draftKg > 0.005 ? () => _stepDraft(-1) : null,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: Key('base-weight-input-${widget.exercise.id}'),
                    controller: _inputCtrl,
                    textAlign: TextAlign.center,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: IronIQTheme.tabularNumeric.copyWith(fontSize: 20),
                    decoration: InputDecoration(
                      labelText: '${profile.baseLabel} (${unit.label})',
                      errorText: _errorText,
                    ),
                    onChanged: _onInputChanged,
                  ),
                ),
                const SizedBox(width: 10),
                _BaseStepCircleButton(
                  key: Key('base-weight-inc-${widget.exercise.id}'),
                  icon: Icons.add_rounded,
                  semanticLabel: 'Increase base weight',
                  onTap: _draftKg < PlateLoaderEngine.maxBaseWeightKg - 0.005
                      ? () => _stepDraft(1)
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Quick Venue Presets
            Text(
              'VENUE PRESETS',
              style: IronIQTheme.eyebrowLabel.copyWith(color: palette.inkMuted),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _venuePresetsKg.map((presetKg) {
                final selected = (_draftKg - presetKg).abs() < 0.05;
                final isDefaultPreset = (defaultKg - presetKg).abs() < 0.05;
                final labelStr =
                    '${formatWeightInUnit(presetKg, unit)} ${unit.label}';
                return InkWell(
                  key: Key(
                    'base-weight-preset-${widget.exercise.id}-${presetKg.round()}',
                  ),
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _setDraftKg(presetKg),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 40),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? palette.selectedPillBg
                          : palette.surfaceSubtle,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: selected
                            ? palette.selectedPillBg
                            : (isDefaultPreset
                                ? palette.accentSignal.withValues(alpha: 0.45)
                                : palette.borderHairline),
                        width: 1.0,
                      ),
                    ),
                    child: Text(
                      isDefaultPreset ? '$labelStr · Def' : labelStr,
                      style: IronIQTheme.tabularNumeric.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: selected
                            ? palette.selectedPillFg
                            : palette.inkPrimary,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),

            // Live Plate Breakdown Preview
            Text(
              'LIVE LOAD PREVIEW',
              style: IronIQTheme.eyebrowLabel.copyWith(color: palette.inkMuted),
            ),
            const SizedBox(height: 6),
            PlateBreakdownCard(
              exercise: widget.exercise,
              plan: previewPlan,
              hasCustomBaseWeight: !isAtDefault,
              unit: unit,
            ),
            const SizedBox(height: 18),

            // Primary Save Button
            FilledButton(
              key: Key('save-base-weight-btn-${widget.exercise.id}'),
              onPressed: _errorText == null ? _save : null,
              child: Text(
                'Save ${profile.baseLabel} · ${formatWeightInUnit(_draftKg, unit)} ${unit.label}',
              ),
            ),

            if (hasCustom || !isAtDefault) ...[
              const SizedBox(height: 10),
              OutlinedButton(
                key: Key('reset-base-weight-btn-${widget.exercise.id}'),
                onPressed: _resetToDefault,
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.inkPrimary,
                  side: BorderSide(color: palette.borderStrong, width: 1.0),
                  minimumSize: const Size(double.infinity, 44),
                  shape: const StadiumBorder(),
                ),
                child: Text(
                  'Reset to Default (${formatWeightInUnit(defaultKg, unit)} ${unit.label})',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BaseStepCircleButton extends StatelessWidget {
  const _BaseStepCircleButton({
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
    final palette = IronIQPalette.of(context);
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
            color: palette.surfaceSubtle,
            shape: BoxShape.circle,
            border: Border.all(color: palette.borderHairline, width: 1.0),
          ),
          child: Icon(
            icon,
            size: 22,
            color: enabled ? palette.inkPrimary : palette.inkMuted,
          ),
        ),
      ),
    );
  }
}

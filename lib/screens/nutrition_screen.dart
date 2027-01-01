import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../data/food_catalog.dart';
import '../engine/hypertrophy_science_engine.dart';
import '../models/models.dart';
import '../services/open_food_facts_service.dart';
import '../state/gym_store.dart';
import '../storage/app_storage.dart';
import '../storage/qr_image_picker.dart';
import '../theme/ironiq_theme.dart';
import '../widgets/store_scope.dart';
import 'agent_bridge_screen.dart';

enum _NutritionSection {
  all('All'),
  meals('Meals'),
  supplements('Supplements');

  const _NutritionSection(this.label);
  final String label;
}

/// Dedicated Braun Paper Ledger Nutrition & Supplements Screen:
/// - Date Navigation Bar (`<` / `Today` / `>`)
/// - Daily Calorie Cap & Macro Ledger mapped directly to Coach AI targets
/// - 4-Layer Food Logging (Fuzzy Search, Barcode Scanner + Cache, Quick Add, AI Meal)
/// - Meal-Grouped Daily Log (`Breakfast`, `Lunch`, `Dinner`, `Snacks`)
/// - Multi-Schedule Supplements & Creatine Reminder Card (`Daily`, `Hourly`,
///   `Every X Days`, `Weekly`) with 1-tap `Take`/`Taken`, streak, and `Test Push`
class NutritionScreen extends StatefulWidget {
  const NutritionScreen({
    super.key,
    this.onOpenCoachInbox,
    this.initialDate,
  });

  final VoidCallback? onOpenCoachInbox;
  final DateTime? initialDate;

  @override
  State<NutritionScreen> createState() => _NutritionScreenState();
}

class _NutritionScreenState extends State<NutritionScreen> {
  late DateTime _selectedDate;
  _NutritionSection _section = _NutritionSection.all;

  @override
  void initState() {
    super.initState();
    final base = widget.initialDate ?? DateTime.now();
    _selectedDate = DateTime(base.year, base.month, base.day);
  }

  String get _selectedDateKey => formatLocalDateKey(_selectedDate);

  bool get _isToday {
    final now = DateTime.now();
    return _selectedDate.year == now.year &&
        _selectedDate.month == now.month &&
        _selectedDate.day == now.day;
  }

  String _formatDateLabel() {
    if (_isToday) return 'Today';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = calendarDaysBetween(today, _selectedDate);
    if (diff == -1) return 'Yesterday';
    if (diff == 1) return 'Tomorrow';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final wd = weekdays[(_selectedDate.weekday - 1).clamp(0, 6)];
    final mo = months[(_selectedDate.month - 1).clamp(0, 11)];
    return '$wd, $mo ${_selectedDate.day}';
  }

  void _shiftDay(int delta) {
    setState(() {
      _selectedDate = addCalendarDays(_selectedDate, delta);
    });
  }

  void _jumpToToday() {
    final now = DateTime.now();
    setState(() {
      _selectedDate = DateTime(now.year, now.month, now.day);
    });
  }

  MealSlot _defaultSlotForNow() {
    final h = DateTime.now().hour;
    if (h < 11) return MealSlot.breakfast;
    if (h < 15) return MealSlot.lunch;
    if (h < 21) return MealSlot.dinner;
    return MealSlot.snack;
  }

  Future<void> _openFoodSearchSheet(
    BuildContext context,
    GymStore store, {
    MealSlot? initialSlot,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _FoodSearchSheet(
        store: store,
        dateKey: _selectedDateKey,
        initialSlot: initialSlot ?? _defaultSlotForNow(),
      ),
    );
  }

  Future<void> _openBarcodeSheet(BuildContext context, GymStore store) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _BarcodeFoodScannerSheet(
        store: store,
        dateKey: _selectedDateKey,
        initialSlot: _defaultSlotForNow(),
      ),
    );
  }

  Future<void> _openQuickAddSheet(
    BuildContext context,
    GymStore store, {
    MealSlot? initialSlot,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _QuickAddFoodSheet(
        store: store,
        dateKey: _selectedDateKey,
        initialSlot: initialSlot ?? _defaultSlotForNow(),
      ),
    );
  }

  void _openAiMealBridge(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AgentBridgeScreen(
          onOpenCoachInbox: widget.onOpenCoachInbox,
          initialHint:
              'Paste Gemini, Claude, or ChatGPT meal JSON (e.g. "log_food_entry") below to queue meals straight into your Coach Inbox with 1-tap approval & revert.',
        ),
      ),
    );
  }

  Future<void> _openSupplementEditorSheet(
    BuildContext context,
    GymStore store, {
    SupplementReminder? existing,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _SupplementEditorSheet(
        store: store,
        existing: existing,
        selectedDateKey: _selectedDateKey,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = GymStoreScope.of(context);
    final p = IronIQPalette.of(context);
    final summary = store.dailyNutritionSummary(_selectedDateKey);
    final insights = store.computeScienceInsights();
    final nutrition = insights.nutrition;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    final showMeals =
        _section == _NutritionSection.all || _section == _NutritionSection.meals;
    final showSupplements = _section == _NutritionSection.all ||
        _section == _NutritionSection.supplements;

    return Scaffold(
      backgroundColor: p.bgCanvas,
      appBar: AppBar(
        backgroundColor: p.surfaceCard,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          key: const Key('nutrition-back-btn'),
          tooltip: 'Back',
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: Icon(Icons.arrow_back_rounded, color: p.inkPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Nutrition',
          style: TextStyle(
            fontFamily: IronIQTheme.fontFamily,
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: p.inkPrimary,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: p.borderHairline),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            // Slim 44dp Date Navigation Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: p.surfaceCard,
                border: Border(
                  bottom: BorderSide(color: p.borderHairline, width: 1.0),
                ),
              ),
              child: Row(
                children: [
                  IconButton(
                    key: const Key('nutrition-prev-day-btn'),
                    tooltip: 'Previous day',
                    constraints:
                        const BoxConstraints(minWidth: 44, minHeight: 44),
                    onPressed: () => _shiftDay(-1),
                    icon: Icon(
                      Icons.chevron_left_rounded,
                      color: p.inkPrimary,
                      size: 22,
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: InkWell(
                        key: const Key('nutrition-date-label'),
                        borderRadius: BorderRadius.circular(10),
                        onTap: _isToday ? null : _jumpToToday,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  _formatDateLabel(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: IronIQTheme.fontFamily,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: p.inkPrimary,
                                  ),
                                ),
                              ),
                              if (!_isToday) ...[
                                const SizedBox(width: 6),
                                Text(
                                  '· Today',
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: p.accentSignal,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('nutrition-next-day-btn'),
                    tooltip: 'Next day',
                    constraints:
                        const BoxConstraints(minWidth: 44, minHeight: 44),
                    onPressed: () => _shiftDay(1),
                    icon: Icon(
                      Icons.chevron_right_rounded,
                      color: p.inkPrimary,
                      size: 22,
                    ),
                  ),
                ],
              ),
            ),

            Expanded(
              child: ListView(
                key: const Key('nutrition-list-view'),
                padding: EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  28 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  // 1. Daily Calorie Cap & Macro Ledger Card
                  _buildDailyEnergyCard(context, p, summary, nutrition),
                  const SizedBox(height: 12),

                  // 2. Segmented Workspace Filter: All · Meals · Supplements
                  _buildSectionSelector(p),
                  const SizedBox(height: 12),

                  if (showMeals) ...[
                    // 3. 4-Layer Input Hierarchy (Primary Search + 3-Action Row)
                    _buildInputActionStrip(context, store, p, textScale),
                    const SizedBox(height: 14),

                    // 4. Meal-Grouped Daily Log
                    ...MealSlot.values.map((slot) {
                      final entries = summary.entries
                          .where((e) => e.mealSlot == slot)
                          .toList();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _buildMealSlotCard(
                          context,
                          store,
                          p,
                          slot,
                          entries,
                        ),
                      );
                    }),
                    const SizedBox(height: 4),
                  ],

                  if (showSupplements) ...[
                    // 5. Multi-Schedule Supplements & Creatine Reminder Card
                    _buildSupplementsCard(context, store, p),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDailyEnergyCard(
    BuildContext context,
    IronIQPalette p,
    DailyNutritionSummary summary,
    NutritionPhaseTargets nutrition,
  ) {
    final targetKcal = nutrition.targetCaloriesKcal;
    final loggedKcal = summary.totalCalories.round();
    final diff = targetKcal - loggedKcal;
    final isOver = diff < 0;
    final progress = targetKcal > 0
        ? (summary.totalCalories / targetKcal).clamp(0.0, 1.0)
        : 0.0;

    return Container(
      key: const Key('nutrition-header-card'),
      width: double.infinity,
      decoration: p.cardDecoration(),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'DAILY ENERGY · ${nutrition.phase.label.toUpperCase()}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: p.inkMuted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                key: const Key('nutrition-tdee-source-badge'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: nutrition.usedAdaptiveTdee
                      ? p.accentSignalTint
                      : p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: nutrition.usedAdaptiveTdee
                        ? p.accentSignal.withValues(alpha: 0.4)
                        : p.borderHairline,
                  ),
                ),
                child: Text(
                  nutrition.usedAdaptiveTdee ? 'Adaptive ML' : 'Formula',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: nutrition.usedAdaptiveTdee
                        ? p.accentSignal
                        : p.inkSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 5,
                runSpacing: 2,
                children: [
                  Text(
                    '$loggedKcal',
                    key: const Key('nutrition-logged-kcal'),
                    style: IronIQTheme.tabularNumeric.copyWith(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      color: p.inkPrimary,
                      height: 1.05,
                    ),
                  ),
                  Text(
                    '/ $targetKcal kcal',
                    style: IronIQTheme.tabularNumeric.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: p.inkSecondary,
                    ),
                  ),
                ],
              ),
              Container(
                key: const Key('nutrition-remaining-pill'),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: isOver ? p.semanticDangerTint : p.semanticSuccessTint,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  isOver ? '${diff.abs()} kcal over' : '$diff kcal left',
                  style: IronIQTheme.tabularNumeric.copyWith(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: isOver ? p.semanticDanger : p.semanticSuccess,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: p.surfaceSubtle,
              valueColor: AlwaysStoppedAnimation<Color>(
                isOver ? p.semanticDanger : p.accentSignal,
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Recessed 3-column hairline-divided macro strip
          Container(
            decoration: BoxDecoration(
              color: p.bgCanvas,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.borderHairline, width: 1.0),
            ),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: _MacroBarColumn(
                      label: 'Protein',
                      logged: summary.totalProteinGrams,
                      target: nutrition.proteinTargetGrams,
                      barColor: p.accentSignal,
                      valueKey: const Key('nutrition-protein-value'),
                    ),
                  ),
                  VerticalDivider(
                    width: 14,
                    thickness: 1,
                    color: p.borderHairline,
                  ),
                  Expanded(
                    child: _MacroBarColumn(
                      label: 'Carbs',
                      logged: summary.totalCarbsGrams,
                      target: nutrition.carbsTargetGrams,
                      barColor: p.semanticInfo,
                      valueKey: const Key('nutrition-carbs-value'),
                    ),
                  ),
                  VerticalDivider(
                    width: 14,
                    thickness: 1,
                    color: p.borderHairline,
                  ),
                  Expanded(
                    child: _MacroBarColumn(
                      label: 'Fat',
                      logged: summary.totalFatGrams,
                      target: nutrition.fatTargetGrams,
                      barColor: p.semanticWarning,
                      valueKey: const Key('nutrition-fat-value'),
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

  Widget _buildSectionSelector(IronIQPalette p) {
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.35,
      child: Container(
        key: const Key('nutrition-section-selector'),
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: p.surfaceSubtle,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: p.borderHairline),
        ),
        child: Row(
          children: _NutritionSection.values.map((sec) {
            final selected = _section == sec;
            return Expanded(
              child: Semantics(
                button: true,
                selected: selected,
                label: sec.label,
                child: InkWell(
                  key: Key('nutrition-section-${sec.name}'),
                  borderRadius: BorderRadius.circular(9),
                  onTap: () => setState(() => _section = sec),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    constraints: const BoxConstraints(minHeight: 44),
                    alignment: Alignment.center,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                    decoration: BoxDecoration(
                      color: selected ? p.selectedPillBg : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      sec.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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

  Widget _buildInputActionStrip(
    BuildContext context,
    GymStore store,
    IronIQPalette p,
    double textScale,
  ) {
    final actions = [
      _ActionPillSpec(
        key: const Key('nutrition-scan-barcode-btn'),
        icon: Icons.qr_code_scanner_rounded,
        label: 'Barcode',
        onTap: () => _openBarcodeSheet(context, store),
      ),
      _ActionPillSpec(
        key: const Key('nutrition-quick-add-btn'),
        icon: Icons.bolt_rounded,
        label: 'Quick Add',
        onTap: () => _openQuickAddSheet(context, store),
      ),
      _ActionPillSpec(
        key: const Key('nutrition-ai-meal-btn'),
        icon: Icons.auto_awesome_rounded,
        label: 'AI Meal',
        onTap: () => _openAiMealBridge(context),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Primary 48dp Search Food Bar
        Material(
          color: p.surfaceCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: p.borderStrong, width: 1.0),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const Key('nutrition-search-food-btn'),
            onTap: () => _openFoodSearchSheet(context, store),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    Icon(Icons.search_rounded, size: 20, color: p.accentSignal),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Search gym & SG hawker foods…',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: p.inkSecondary,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.add_circle_outline_rounded,
                      size: 19,
                      color: p.inkMuted,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (textScale > 1.35)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: actions
                .map((a) => _buildActionPill(p, a, expand: false))
                .toList(),
          )
        else
          Row(
            children: [
              Expanded(child: _buildActionPill(p, actions[0], expand: true)),
              const SizedBox(width: 6),
              Expanded(child: _buildActionPill(p, actions[1], expand: true)),
              const SizedBox(width: 6),
              Expanded(child: _buildActionPill(p, actions[2], expand: true)),
            ],
          ),
      ],
    );
  }

  Widget _buildActionPill(
    IronIQPalette p,
    _ActionPillSpec spec, {
    required bool expand,
  }) {
    return Material(
      color: p.surfaceCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: p.borderHairline, width: 1.0),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: spec.key,
        onTap: spec.onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(spec.icon, size: 16, color: p.inkPrimary),
                const SizedBox(width: 4),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      spec.label,
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: p.inkPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMealSlotCard(
    BuildContext context,
    GymStore store,
    IronIQPalette p,
    MealSlot slot,
    List<FoodLogEntry> entries,
  ) {
    final slotKcal = entries.fold<double>(0, (s, e) => s + e.calories).round();
    final slotTitle = slot == MealSlot.snack ? 'Snacks' : slot.label;

    if (entries.isEmpty) {
      return Container(
        key: Key('nutrition-meal-card-${slot.name}'),
        decoration: p.cardDecoration(),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '$slotTitle · 0 kcal',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: p.inkSecondary,
                    ),
                  ),
                ),
                TextButton.icon(
                  key: Key('nutrition-meal-add-${slot.name}'),
                  onPressed: () =>
                      _openFoodSearchSheet(context, store, initialSlot: slot),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    foregroundColor: p.accentSignal,
                  ),
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text('Add'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      key: Key('nutrition-meal-card-${slot.name}'),
      decoration: p.cardDecoration(),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      slotTitle,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: p.inkPrimary,
                      ),
                    ),
                    Text(
                      '$slotKcal kcal',
                      style: IronIQTheme.tabularNumeric.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: p.accentSignal,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                key: Key('nutrition-meal-add-${slot.name}'),
                onPressed: () =>
                    _openFoodSearchSheet(context, store, initialSlot: slot),
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  foregroundColor: p.accentSignal,
                ),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Add'),
              ),
            ],
          ),
          Divider(height: 12, thickness: 1, color: p.borderHairline),
          ...entries.map((entry) {
            final servingText = entry.servings == 1.0
                ? entry.servingLabel
                : '${entry.servings.toStringAsFixed(entry.servings % 1 == 0 ? 0 : 1)} × ${entry.servingLabel}';
            return Padding(
              key: Key('food-log-row-${entry.id}'),
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: p.inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$servingText · ${entry.calories.round()} kcal · P ${entry.proteinGrams.round()}g · C ${entry.carbsGrams.round()}g · F ${entry.fatGrams.round()}g',
                          style: IronIQTheme.tabularNumeric.copyWith(
                            fontSize: 11.5,
                            color: p.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: Key('delete-food-entry-${entry.id}'),
                    tooltip: 'Delete ${entry.name}',
                    constraints:
                        const BoxConstraints(minWidth: 44, minHeight: 44),
                    onPressed: () => store.deleteFoodEntry(entry.id),
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 19,
                      color: p.inkMuted,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildSupplementsCard(
    BuildContext context,
    GymStore store,
    IronIQPalette p,
  ) {
    final reminders = store.supplementReminders;
    final dueReminders = reminders
        .where((r) => r.enabled && r.isDueOnDate(_selectedDateKey))
        .toList();
    final takenDueCount = dueReminders
        .where((r) => store.isSupplementTaken(r.id, _selectedDateKey))
        .length;

    return Container(
      key: const Key('nutrition-supplements-card'),
      width: double.infinity,
      decoration: p.cardDecoration(),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SUPPLEMENTS & REMINDERS',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                        color: p.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      dueReminders.isEmpty
                          ? '${reminders.length} configured'
                          : '$takenDueCount/${dueReminders.length} taken',
                      key: const Key('supplements-taken-badge'),
                      style: IronIQTheme.tabularNumeric.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: p.inkPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                key: const Key('add-supplement-btn'),
                onPressed: () => _openSupplementEditorSheet(context, store),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: const StadiumBorder(),
                  side: BorderSide(color: p.borderStrong),
                  foregroundColor: p.inkPrimary,
                ),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (reminders.isEmpty)
            Text(
              'No supplements configured. Tap Add to schedule Creatine, Electrolytes, or Vitamins.',
              style: IronIQTheme.bodySecondary.copyWith(
                color: p.inkSecondary,
                fontSize: 12.5,
              ),
            )
          else
            ...reminders.map((s) {
              final isHourlyToday =
                  _isToday && s.scheduleType == SupplementScheduleType.hourly;
              final currentSlotKey = isHourlyToday
                  ? formatLocalHourlySlotKey(DateTime.now())
                  : null;
              final isTakenForSlot = store.isSupplementTaken(
                s.id,
                _selectedDateKey,
                slotKey: currentSlotKey,
              );
              final doseCount =
                  store.supplementDailyDoseCount(s.id, _selectedDateKey);
              final streak = store.supplementStreak(s.id);
              final isDue = s.isDueOnDate(_selectedDateKey);

              final pillLabel = isTakenForSlot
                  ? (s.scheduleType == SupplementScheduleType.hourly &&
                          doseCount > 1
                      ? 'Taken · ${doseCount}x'
                      : 'Taken')
                  : (isHourlyToday && doseCount >= 1
                      ? '+1 · ${doseCount}x'
                      : 'Take');

              final testPushBtn = TextButton.icon(
                key: Key('supp-test-push-btn-${s.id}'),
                onPressed: () async {
                  if (kIsWeb) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Push preview is available on Android devices.',
                          ),
                        ),
                      );
                    return;
                  }
                  final granted =
                      await store.requestSupplementNotificationPermission();
                  if (!granted) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Notification permission denied — enable Notifications for IDGAF in Android Settings.',
                          ),
                        ),
                      );
                    return;
                  }
                  await store.syncSupplementNotifications();
                  final sent = await store.sendTestSupplementNotification(s.id);
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(
                          sent
                              ? 'Test reminder sent for ${s.name} — tap Mark Taken in shade!'
                              : 'Enable Notifications for IDGAF in Android Settings to receive reminders.',
                        ),
                      ),
                    );
                },
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  foregroundColor: p.inkSecondary,
                ),
                icon: Icon(
                  Icons.notifications_active_outlined,
                  size: 17,
                  color: p.inkSecondary,
                ),
                label: const Text(
                  'Test Push',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              );

              final enableSwitch = Switch(
                key: Key('supp-enable-switch-${s.id}'),
                value: s.enabled,
                onChanged: (nextEnabled) async {
                  if (nextEnabled) {
                    await store.requestSupplementNotificationPermission();
                  }
                  await store.upsertSupplementReminder(
                    s.copyWith(enabled: nextEnabled),
                  );
                },
              );

              return Container(
                key: Key('supp-row-${s.id}'),
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: p.bgCanvas,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.borderHairline),
                ),
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Row 1: Full-width title + schedule/streak (tap to edit) + enable Switch
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: InkWell(
                            key: Key('supp-edit-btn-${s.id}'),
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => _openSupplementEditorSheet(
                              context,
                              store,
                              existing: s,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${s.name} · ${s.doseLabel}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: p.inkPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        s.scheduleSummary,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: p.inkSecondary,
                                        ),
                                      ),
                                      if (streak > 0)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 1.5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: p.accentSignalTint,
                                            borderRadius:
                                                BorderRadius.circular(999),
                                          ),
                                          child: Text(
                                            '${streak}d streak',
                                            style: IronIQTheme.tabularNumeric
                                                .copyWith(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: p.accentSignal,
                                            ),
                                          ),
                                        ),
                                      if (!isDue)
                                        Text(
                                          '· Rest day',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: p.inkMuted,
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        enableSwitch,
                      ],
                    ),
                    const SizedBox(height: 8),
                    // Row 2: 44dp 1-tap Take/Taken pill + 44dp Test Push action
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Semantics(
                            button: true,
                            label: isTakenForSlot
                                ? '${s.name} taken'
                                : 'Mark ${s.name} taken',
                            child: InkWell(
                              key: Key('supp-taken-btn-${s.id}'),
                              borderRadius: BorderRadius.circular(999),
                              onTap: () => store.setSupplementTaken(
                                s.id,
                                _selectedDateKey,
                                !isTakenForSlot,
                                slotKey: currentSlotKey,
                              ),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minWidth: 88,
                                  minHeight: 44,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isTakenForSlot
                                        ? p.semanticSuccessTint
                                        : p.surfaceCard,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: isTakenForSlot
                                          ? p.semanticSuccess
                                          : p.borderStrong,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        isTakenForSlot
                                            ? Icons.check_circle_rounded
                                            : Icons
                                                .radio_button_unchecked_rounded,
                                        size: 16,
                                        color: isTakenForSlot
                                            ? p.semanticSuccess
                                            : p.inkSecondary,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        pillLabel,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: isTakenForSlot
                                              ? p.semanticSuccess
                                              : p.inkPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          testPushBtn,
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _ActionPillSpec {
  const _ActionPillSpec({
    required this.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final Key key;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

class _MacroBarColumn extends StatelessWidget {
  const _MacroBarColumn({
    required this.label,
    required this.logged,
    required this.target,
    required this.barColor,
    this.valueKey,
  });

  final String label;
  final double logged;
  final int target;
  final Color barColor;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);
    final pct = target > 0 ? (logged / target).clamp(0.0, 1.0) : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: p.inkSecondary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          '${logged.round()} / ${target}g',
          key: valueKey,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: IronIQTheme.tabularNumeric.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: p.inkPrimary,
          ),
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: pct,
            minHeight: 3,
            backgroundColor: p.surfaceSubtle,
            valueColor: AlwaysStoppedAnimation<Color>(barColor),
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// LAYER 1: FUZZY FOOD SEARCH + SERVING SCALER + CUSTOM FOOD CREATOR SHEET
// =============================================================================

class _FoodSearchSheet extends StatefulWidget {
  const _FoodSearchSheet({
    required this.store,
    required this.dateKey,
    required this.initialSlot,
  });

  final GymStore store;
  final String dateKey;
  final MealSlot initialSlot;

  @override
  State<_FoodSearchSheet> createState() => _FoodSearchSheetState();
}

class _FoodSearchSheetState extends State<_FoodSearchSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _servingsCtrl = TextEditingController(text: '1');
  final TextEditingController _gramsCtrl = TextEditingController();
  String _selectedCategory = 'All';
  late MealSlot _mealSlot;
  FoodItem? _selectedFood;
  double _servings = 1.0;

  bool _isSearchingOnline = false;
  String? _lastOnlineQuery;
  List<FoodItem> _onlineResults = const [];
  String? _onlineNotice;
  int _onlineSearchSeq = 0;

  @override
  void initState() {
    super.initState();
    _mealSlot = widget.initialSlot;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _servingsCtrl.dispose();
    _gramsCtrl.dispose();
    super.dispose();
  }

  Future<void> _searchOnline(String rawQuery) async {
    final query = rawQuery.trim();
    if (query.length < 2) return;
    final seq = ++_onlineSearchSeq;
    setState(() {
      _isSearchingOnline = true;
      _onlineNotice = null;
    });
    try {
      final fetched = await widget.store.searchOnlineFoods(query, pageSize: 15);
      if (!mounted || seq != _onlineSearchSeq) return;
      setState(() {
        _isSearchingOnline = false;
        _lastOnlineQuery = query;
        _onlineResults = fetched;
        _onlineNotice = fetched.isEmpty
            ? 'No online matches for "$query" (or device is offline). Try a shorter term or tap + Custom Food.'
            : null;
      });
    } catch (_) {
      if (!mounted || seq != _onlineSearchSeq) return;
      setState(() {
        _isSearchingOnline = false;
        _lastOnlineQuery = query;
        _onlineResults = const [];
        _onlineNotice =
            'Online food search is temporarily unavailable. Try again or tap + Custom Food.';
      });
    }
  }

  void _selectFood(FoodItem item) {
    setState(() {
      _selectedFood = item;
      _servings = 1.0;
      _servingsCtrl.text = '1';
      _gramsCtrl.text = item.servingGrams.round().toString();
    });
  }

  void _setServings(double next) {
    final food = _selectedFood;
    if (food == null) return;
    final clamped = next.clamp(0.1, 25.0);
    setState(() {
      _servings = clamped;
      _servingsCtrl.text =
          clamped % 1 == 0 ? clamped.toStringAsFixed(0) : clamped.toStringAsFixed(2);
      _gramsCtrl.text = (food.servingGrams * clamped).round().toString();
    });
  }

  Future<void> _openCreateCustomFood() async {
    final created = await showModalBottomSheet<FoodItem>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _CustomFoodCreatorSheet(store: widget.store),
    );
    if (created != null && mounted) {
      _selectFood(created);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    if (_selectedFood != null) {
      return _buildServingScalerView(p, _selectedFood!, bottomInset);
    }

    final query = _searchCtrl.text.trim();
    final recent =
        query.isEmpty && _selectedCategory == 'All'
            ? widget.store.recentFoodItems(limit: 6)
            : const <FoodItem>[];
    final results = widget.store.searchFoods(
      query,
      category: _selectedCategory == 'All' ? null : _selectedCategory,
      limit: 50,
    );
    final localIds = results.map((r) => r.item.id).toSet();
    final showOnlineMatches =
        query.length >= 2 && _lastOnlineQuery == query && _onlineResults.isNotEmpty;
    final filteredOnline = showOnlineMatches
        ? _onlineResults.where((item) => !localIds.contains(item.id)).toList()
        : const <FoodItem>[];

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.88,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (context, scrollCtrl) {
          return Container(
            decoration: BoxDecoration(
              color: p.bgCanvas,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: Column(
              children: [
                const _SheetDragHandle(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 12, 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          'Search Foods',
                          style: IronIQTheme.cardTitle.copyWith(
                            fontSize: 17,
                            color: p.inkPrimary,
                          ),
                        ),
                        TextButton.icon(
                          key: const Key('create-custom-food-btn'),
                          onPressed: _openCreateCustomFood,
                          icon: const Icon(Icons.add_rounded, size: 17),
                          label: const Text('Custom Food'),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    key: const Key('food-search-input'),
                    controller: _searchCtrl,
                    textInputAction: TextInputAction.search,
                    onSubmitted: _searchOnline,
                    onChanged: (_) => setState(() {
                      if (_isSearchingOnline) {
                        _onlineSearchSeq++;
                        _isSearchingOnline = false;
                      }
                      if (_searchCtrl.text.trim() != _lastOnlineQuery) {
                        _onlineNotice = null;
                      }
                    }),
                    decoration: InputDecoration(
                      hintText: 'Latte, Nutella, Chicken Rice, Oats…',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: query.isNotEmpty
                          ? IconButton(
                              onPressed: () {
                                _searchCtrl.clear();
                                _onlineSearchSeq++;
                                setState(() {
                                  _isSearchingOnline = false;
                                  _lastOnlineQuery = null;
                                  _onlineResults = const [];
                                  _onlineNotice = null;
                                });
                              },
                              icon: const Icon(Icons.close_rounded, size: 18),
                            )
                          : null,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      for (var idx = 0;
                          idx < FoodCatalog.categories.length;
                          idx++) ...[
                        if (idx > 0) const SizedBox(width: 6),
                        Builder(
                          builder: (context) {
                            final cat = FoodCatalog.categories[idx];
                            final selected = _selectedCategory == cat;
                            return ChoiceChip(
                              key: Key(
                                'food-cat-${cat.toLowerCase().replaceAll(' ', '-')}',
                              ),
                              label: Text(cat),
                              selected: selected,
                              onSelected: (_) =>
                                  setState(() => _selectedCategory = cat),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView(
                    controller: scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    children: [
                      if (recent.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            'RECENTLY LOGGED',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                              color: p.inkMuted,
                            ),
                          ),
                        ),
                        ...recent.map(
                          (item) => _buildFoodTile(p, item, isRecent: true),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          query.isEmpty
                              ? 'OFFLINE FOOD BANK (${results.length})'
                              : 'OFFLINE MATCHES (${results.length})',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: p.inkMuted,
                          ),
                        ),
                      ),
                      if (results.isEmpty && query.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(14),
                          decoration: p.cardDecoration(),
                          child: Text(
                            'No offline foods matched "$query". Search the global online food bank below or tap + Custom Food.',
                            style: TextStyle(
                              fontSize: 13,
                              color: p.inkSecondary,
                            ),
                          ),
                        )
                      else
                        ...results.map((r) => _buildFoodTile(p, r.item)),
                      if (query.length >= 2) ...[
                        const SizedBox(height: 6),
                        SizedBox(
                          width: double.infinity,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 46),
                            child: OutlinedButton.icon(
                              key: const Key('food-search-online-btn'),
                              onPressed: _isSearchingOnline
                                  ? null
                                  : () => _searchOnline(query),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                              ),
                              icon: _isSearchingOnline
                                  ? SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: p.accentSignal,
                                      ),
                                    )
                                  : const Icon(Icons.public_rounded, size: 18),
                              label: Text(
                                _isSearchingOnline
                                    ? 'Searching Open Food Facts…'
                                    : 'Search 3.5M+ Online Foods for "$query"',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (_onlineNotice != null &&
                          _lastOnlineQuery == query) ...[
                        const SizedBox(height: 10),
                        Container(
                          key: const Key('food-online-notice'),
                          padding: const EdgeInsets.all(14),
                          decoration: p.cardDecoration(),
                          child: Text(
                            _onlineNotice!,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.inkSecondary,
                            ),
                          ),
                        ),
                      ],
                      if (filteredOnline.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            'ONLINE · OPEN FOOD FACTS (${filteredOnline.length})',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                              color: p.inkMuted,
                            ),
                          ),
                        ),
                        ...filteredOnline.map(
                          (item) => _buildFoodTile(p, item, isOnline: true),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildFoodTile(
    IronIQPalette p,
    FoodItem item, {
    bool isOnline = false,
    bool isRecent = false,
  }) {
    final brandPrefix =
        (item.brand != null && item.brand!.trim().isNotEmpty)
            ? '${item.brand!.trim()} · '
            : '';
    final String? sourceLabel;
    final Color? sourceBg;
    final Color? sourceFg;
    if (isOnline) {
      sourceLabel = 'Online';
      sourceBg = p.accentSignalTint;
      sourceFg = p.accentSignal;
    } else if (item.id.startsWith('off_')) {
      sourceLabel = 'Cached';
      sourceBg = p.semanticSuccessTint;
      sourceFg = p.semanticSuccess;
    } else if (item.id.startsWith('custom_')) {
      sourceLabel = 'Custom';
      sourceBg = p.surfaceSubtle;
      sourceFg = p.inkSecondary;
    } else {
      sourceLabel = null;
      sourceBg = null;
      sourceFg = null;
    }
    final tileKey = isRecent
        ? 'food-recent-result-${item.id}'
        : (isOnline
            ? 'food-online-result-${item.id}'
            : 'food-result-${item.id}');
    final badgeKey = isRecent
        ? 'food-recent-source-badge-${item.id}'
        : (isOnline
            ? 'food-online-source-badge-${item.id}'
            : 'food-source-badge-${item.id}');

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: p.cardDecoration(),
      child: InkWell(
        key: Key(tileKey),
        borderRadius: BorderRadius.circular(16),
        onTap: () => _selectFood(item),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          item.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: p.inkPrimary,
                          ),
                        ),
                        if (sourceLabel != null)
                          Container(
                            key: Key(badgeKey),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: sourceBg,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              sourceLabel,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: sourceFg,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$brandPrefix${item.servingLabel} · P ${item.proteinGrams.round()}g · C ${item.carbsGrams.round()}g · F ${item.fatGrams.round()}g',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: IronIQTheme.tabularNumeric.copyWith(
                        fontSize: 11.5,
                        color: p.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${item.calories.round()} kcal',
                style: IronIQTheme.tabularNumeric.copyWith(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: p.accentSignal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildServingScalerView(
    IronIQPalette p,
    FoodItem food,
    double bottomInset,
  ) {
    final scaledKcal = (food.calories * _servings).round();
    final scaledP = (food.proteinGrams * _servings).round();
    final scaledC = (food.carbsGrams * _servings).round();
    final scaledF = (food.fatGrams * _servings).round();
    final isOffFood = food.id.startsWith('off_');
    final alreadyCached =
        isOffFood && widget.store.customFoods.any((f) => f.id == food.id);

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SheetDragHandle(),
            Row(
              children: [
                IconButton(
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  onPressed: () => setState(() => _selectedFood = null),
                  icon: Icon(Icons.arrow_back_rounded, color: p.inkPrimary),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        food.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: IronIQTheme.cardTitle.copyWith(
                          fontSize: 16.5,
                          color: p.inkPrimary,
                        ),
                      ),
                      if (food.brand != null && food.brand!.trim().isNotEmpty)
                        Text(
                          food.brand!.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: p.inkSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (isOffFood) ...[
              const SizedBox(height: 6),
              Container(
                key: const Key('food-online-cache-note'),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: alreadyCached
                      ? p.semanticSuccessTint
                      : p.accentSignalTint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      alreadyCached
                          ? Icons.offline_pin_rounded
                          : Icons.public_rounded,
                      size: 15,
                      color: alreadyCached ? p.semanticSuccess : p.accentSignal,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        alreadyCached
                            ? 'Saved offline from Open Food Facts'
                            : 'Open Food Facts · auto-saves offline when logged',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: p.inkPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 10),
            // Live scaled macro preview
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: p.cardDecoration(),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 4,
                children: [
                  Text(
                    '$scaledKcal kcal',
                    style: IronIQTheme.tabularNumeric.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: p.accentSignal,
                    ),
                  ),
                  Text(
                    'P ${scaledP}g · C ${scaledC}g · F ${scaledF}g',
                    style: IronIQTheme.tabularNumeric.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: p.inkPrimary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            // Quick serving multipliers
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [0.5, 1.0, 1.5, 2.0].map((m) {
                final active = (_servings - m).abs() < 0.01;
                return ChoiceChip(
                  label: Text('${m == m.roundToDouble() ? m.toInt() : m}×'),
                  selected: active,
                  onSelected: (_) => _setServings(m),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('food-servings-input'),
                    controller: _servingsCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Servings (${food.servingLabel})',
                    ),
                    onChanged: (v) {
                      final parsed = double.tryParse(v.trim());
                      if (parsed != null && parsed > 0) {
                        setState(() {
                          _servings = parsed.clamp(0.05, 50.0);
                          _gramsCtrl.text =
                              (food.servingGrams * _servings).round().toString();
                        });
                      }
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const Key('food-grams-input'),
                    controller: _gramsCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Grams (g)'),
                    onChanged: (v) {
                      final g = double.tryParse(v.trim());
                      if (g != null && g > 0 && food.servingGrams > 0) {
                        setState(() {
                          _servings =
                              (g / food.servingGrams).clamp(0.05, 50.0);
                          _servingsCtrl.text = _servings.toStringAsFixed(2);
                        });
                      }
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Meal Slot',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: p.inkSecondary,
              ),
            ),
            const SizedBox(height: 6),
            _MealSlotPicker(
              selected: _mealSlot,
              onSelect: (slot) => setState(() => _mealSlot = slot),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: FilledButton(
                  key: const Key('confirm-log-food-btn'),
                  onPressed: () async {
                    if (isOffFood && !alreadyCached) {
                      await widget.store.saveCustomFood(food);
                    }
                    await widget.store.logFoodItem(
                      food,
                      servings: _servings,
                      mealSlot: _mealSlot,
                      dateKey: widget.dateKey,
                    );
                    if (!mounted) return;
                    Navigator.of(context).pop();
                  },
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Log $scaledKcal kcal to ${_mealSlot.label}',
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomFoodCreatorSheet extends StatefulWidget {
  const _CustomFoodCreatorSheet({required this.store, this.initialBarcode});

  final GymStore store;
  final String? initialBarcode;

  @override
  State<_CustomFoodCreatorSheet> createState() =>
      _CustomFoodCreatorSheetState();
}

class _CustomFoodCreatorSheetState extends State<_CustomFoodCreatorSheet> {
  final _nameCtrl = TextEditingController();
  final _servingCtrl = TextEditingController(text: '1 serving');
  final _gramsCtrl = TextEditingController(text: '100');
  final _kcalCtrl = TextEditingController();
  final _pCtrl = TextEditingController(text: '0');
  final _cCtrl = TextEditingController(text: '0');
  final _fCtrl = TextEditingController(text: '0');
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _servingCtrl.dispose();
    _gramsCtrl.dispose();
    _kcalCtrl.dispose();
    _pCtrl.dispose();
    _cCtrl.dispose();
    _fCtrl.dispose();
    super.dispose();
  }

  double? _parseOptionalBounded(
    String raw, {
    required double min,
    required double max,
    required double defaultValue,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return defaultValue;
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite || parsed < min || parsed > max) {
      return null;
    }
    return parsed;
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final kcal = double.tryParse(_kcalCtrl.text.trim());
    if (name.isEmpty ||
        kcal == null ||
        !kcal.isFinite ||
        kcal < 0 ||
        kcal > 10000) {
      setState(
        () => _error = 'Enter a food name and calories between 0 and 10,000.',
      );
      return;
    }
    final grams = _parseOptionalBounded(
      _gramsCtrl.text,
      min: 1,
      max: 5000,
      defaultValue: 100,
    );
    if (grams == null) {
      setState(() => _error = 'Enter valid serving grams between 1 and 5,000.');
      return;
    }
    final protein = _parseOptionalBounded(
      _pCtrl.text,
      min: 0,
      max: 1000,
      defaultValue: 0,
    );
    final carbs = _parseOptionalBounded(
      _cCtrl.text,
      min: 0,
      max: 1000,
      defaultValue: 0,
    );
    final fat = _parseOptionalBounded(
      _fCtrl.text,
      min: 0,
      max: 1000,
      defaultValue: 0,
    );
    if (protein == null || carbs == null || fat == null) {
      setState(
        () => _error = 'Macros must be valid numbers between 0 and 1,000 g.',
      );
      return;
    }
    final saved = await widget.store.saveCustomFood(
      FoodItem(
        id: '',
        name: name,
        barcode: widget.initialBarcode,
        servingLabel: _servingCtrl.text.trim().isEmpty
            ? '1 serving'
            : _servingCtrl.text.trim(),
        servingGrams: grams,
        calories: kcal,
        proteinGrams: protein,
        carbsGrams: carbs,
        fatGrams: fat,
        category: 'Custom',
        isCustom: true,
      ),
    );
    if (!mounted) return;
    Navigator.of(context).pop(saved);
  }

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SheetDragHandle(),
            Text(
              'New Custom Food',
              style: IronIQTheme.cardTitle.copyWith(
                fontSize: 17,
                color: p.inkPrimary,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('custom-food-name-input'),
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'Food Name'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _servingCtrl,
                    decoration: const InputDecoration(labelText: 'Serving Label'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _gramsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Grams'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('custom-food-kcal-input'),
              controller: _kcalCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Calories (kcal)'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _pCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Protein (g)'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _cCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Carbs (g)'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _fCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Fat (g)'),
                  ),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: p.semanticDanger)),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                key: const Key('custom-food-save-btn'),
                onPressed: _save,
                child: const Text('Save to My Foods'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// LAYER 2: BARCODE SCANNER (LIVE CAMERA + GALLERY PHOTO + MANUAL FALLBACK)
// =============================================================================

class _BarcodeFoodScannerSheet extends StatefulWidget {
  const _BarcodeFoodScannerSheet({
    required this.store,
    required this.dateKey,
    required this.initialSlot,
  });

  final GymStore store;
  final String dateKey;
  final MealSlot initialSlot;

  @override
  State<_BarcodeFoodScannerSheet> createState() =>
      _BarcodeFoodScannerSheetState();
}

class _BarcodeFoodScannerSheetState extends State<_BarcodeFoodScannerSheet> {
  static const List<BarcodeFormat> _supportedFormats = [
    BarcodeFormat.ean13,
    BarcodeFormat.ean8,
    BarcodeFormat.upcA,
    BarcodeFormat.upcE,
    BarcodeFormat.itf14,
  ];

  final TextEditingController _barcodeCtrl = TextEditingController();
  MobileScannerController? _scannerController;
  bool _showCamera = false;
  bool _loading = false;
  bool _importingImage = false;
  int _lookupSeq = 0;
  String? _statusMessage;
  FoodItem? _foundFood;
  late MealSlot _mealSlot;

  @override
  void initState() {
    super.initState();
    _mealSlot = widget.initialSlot;
  }

  @override
  void dispose() {
    _scannerController?.dispose();
    _barcodeCtrl.dispose();
    super.dispose();
  }

  MobileScannerController _ensureController() {
    return _scannerController ??= MobileScannerController(
      autoStart: false,
      detectionSpeed: DetectionSpeed.noDuplicates,
      formats: _supportedFormats,
    );
  }

  Future<void> _startCameraSafely() async {
    final ctrl = _ensureController();
    if (!mounted || !_showCamera) return;
    if (ctrl.value.isStarting || ctrl.value.isRunning) return;
    try {
      await ctrl.start();
    } catch (_) {
      // Safe fallback on camera-less / headless environments.
    }
  }

  Future<void> _stopCameraSafely() async {
    final ctrl = _scannerController;
    if (ctrl == null) return;
    try {
      await ctrl.stop();
    } catch (_) {
      // Ignore platform camera stop errors.
    }
  }

  Future<void> _toggleCamera() async {
    if (_showCamera) {
      await _stopCameraSafely();
      if (!mounted) return;
      setState(() => _showCamera = false);
      return;
    }
    _ensureController();
    setState(() => _showCamera = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _startCameraSafely();
    });
  }

  Future<void> _lookup(String rawCode) async {
    if (_loading) return;
    final code = rawCode.trim();
    if (!OpenFoodFactsService.isValidBarcode(code)) {
      setState(() {
        _statusMessage = 'Enter a valid 8–14 digit numeric barcode.';
        _foundFood = null;
      });
      return;
    }
    final seq = ++_lookupSeq;
    setState(() {
      _loading = true;
      _statusMessage = null;
      _foundFood = null;
    });
    final item = await widget.store.lookupBarcode(code);
    if (!mounted || seq != _lookupSeq) return;
    setState(() {
      _loading = false;
      _foundFood = item;
      _statusMessage = item == null
          ? 'No product found for $code (offline or unlisted). Create a custom food to cache it forever!'
          : null;
    });
  }

  Future<void> _importBarcodePhoto() async {
    if (_importingImage || _loading) return;
    setState(() {
      _importingImage = true;
      _statusMessage = null;
    });
    PickedQrImage? picked;
    try {
      picked = await QrImagePicker.pickImage();
      if (picked == null || !mounted) return;
      final ctrl = _ensureController();
      final capture = await ctrl.analyzeImage(
        picked.filePath,
        formats: _supportedFormats,
      );
      final code = capture?.barcodes
          .map((b) => b.rawValue?.trim() ?? '')
          .firstWhere(OpenFoodFactsService.isValidBarcode, orElse: () => '');
      if (code == null || code.isEmpty) {
        if (!mounted) return;
        setState(() {
          _statusMessage = 'No product barcode detected in that photo.';
        });
        return;
      }
      _barcodeCtrl.text = code;
      await _lookup(code);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Could not scan a barcode from the selected photo.';
      });
    } finally {
      if (picked != null) {
        await QrImagePicker.cleanupTempFile(picked.filePath);
      }
      if (mounted) {
        setState(() => _importingImage = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SheetDragHandle(),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Scan Packaged Food Barcode',
                    style: IronIQTheme.cardTitle.copyWith(
                      fontSize: 16.5,
                      color: p.inkPrimary,
                    ),
                  ),
                ),
                IconButton(
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: p.inkSecondary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _toggleCamera,
                    icon: Icon(
                      _showCamera
                          ? Icons.videocam_off_outlined
                          : Icons.photo_camera_outlined,
                      size: 18,
                    ),
                    label: Text(_showCamera ? 'Hide Camera' : 'Live Camera'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('barcode-import-photo-btn'),
                    onPressed: _importBarcodePhoto,
                    icon: const Icon(Icons.photo_library_outlined, size: 18),
                    label: const Text('Photo'),
                  ),
                ),
              ],
            ),
            if (_showCamera && _scannerController != null) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  height: 190,
                  width: double.infinity,
                  child: MobileScanner(
                    controller: _scannerController!,
                    onDetect: (capture) {
                      for (final b in capture.barcodes) {
                        final raw = b.rawValue?.trim() ?? '';
                        if (OpenFoodFactsService.isValidBarcode(raw) &&
                            !_loading) {
                          _barcodeCtrl.text = raw;
                          _toggleCamera();
                          _lookup(raw);
                          break;
                        }
                      }
                    },
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('barcode-manual-input'),
                    controller: _barcodeCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Barcode (EAN-8 / UPC / EAN-13)',
                      hintText: 'e.g. 5000159461122',
                    ),
                    onSubmitted: _lookup,
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('barcode-lookup-btn'),
                  onPressed:
                      _loading ? null : () => _lookup(_barcodeCtrl.text),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 48),
                  ),
                  child: _loading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Lookup'),
                ),
              ],
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: 10),
              Text(
                _statusMessage!,
                style: TextStyle(fontSize: 12.5, color: p.inkSecondary),
              ),
              if (OpenFoodFactsService.isValidBarcode(_barcodeCtrl.text)) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    final created = await showModalBottomSheet<FoodItem>(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      builder: (ctx) => _CustomFoodCreatorSheet(
                        store: widget.store,
                        initialBarcode: _barcodeCtrl.text.trim(),
                      ),
                    );
                    if (created != null && mounted) {
                      setState(() {
                        _foundFood = created;
                        _statusMessage = null;
                      });
                    }
                  },
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text('Create & Cache Barcode Food'),
                ),
              ],
            ],
            if (_foundFood != null) ...[
              const SizedBox(height: 12),
              Container(
                key: const Key('barcode-preview-card'),
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: p.cardDecoration(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _foundFood!.name,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: p.inkPrimary,
                      ),
                    ),
                    if (_foundFood!.brand != null)
                      Text(
                        _foundFood!.brand!,
                        style: TextStyle(fontSize: 12, color: p.inkSecondary),
                      ),
                    const SizedBox(height: 6),
                    Text(
                      '${_foundFood!.servingLabel} · ${_foundFood!.calories.round()} kcal · P ${_foundFood!.proteinGrams.round()}g · C ${_foundFood!.carbsGrams.round()}g · F ${_foundFood!.fatGrams.round()}g',
                      style: IronIQTheme.tabularNumeric.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: p.accentSignal,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _MealSlotPicker(
                      selected: _mealSlot,
                      onSelect: (slot) => setState(() => _mealSlot = slot),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: FilledButton(
                        key: const Key('barcode-log-btn'),
                        onPressed: () async {
                          await widget.store.logFoodItem(
                            _foundFood!,
                            mealSlot: _mealSlot,
                            dateKey: widget.dateKey,
                            source: 'barcode',
                          );
                          if (!context.mounted) return;
                          Navigator.of(context).pop();
                        },
                        child: const Text('Log in 1 Tap (Cached Offline)'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// LAYER 3: QUICK ADD SHEET
// =============================================================================

class _QuickAddFoodSheet extends StatefulWidget {
  const _QuickAddFoodSheet({
    required this.store,
    required this.dateKey,
    required this.initialSlot,
  });

  final GymStore store;
  final String dateKey;
  final MealSlot initialSlot;

  @override
  State<_QuickAddFoodSheet> createState() => _QuickAddFoodSheetState();
}

class _QuickAddFoodSheetState extends State<_QuickAddFoodSheet> {
  final _nameCtrl = TextEditingController();
  final _kcalCtrl = TextEditingController();
  final _pCtrl = TextEditingController();
  final _cCtrl = TextEditingController();
  final _fCtrl = TextEditingController();
  late MealSlot _mealSlot;
  bool _saveToLibrary = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _mealSlot = widget.initialSlot;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _kcalCtrl.dispose();
    _pCtrl.dispose();
    _cCtrl.dispose();
    _fCtrl.dispose();
    super.dispose();
  }

  double? _parseOptionalMacro(String raw, {required double max}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 0;
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite || parsed < 0 || parsed > max) {
      return null;
    }
    return parsed;
  }

  Future<void> _submit() async {
    final maxKcal = _saveToLibrary ? 10000.0 : 15000.0;
    final maxMacro = _saveToLibrary ? 1000.0 : 1500.0;
    final kcal = double.tryParse(_kcalCtrl.text.trim());
    if (kcal == null || !kcal.isFinite || kcal < 0 || kcal > maxKcal) {
      setState(
        () => _error =
            'Enter valid calories between 0 and ${maxKcal.round()}.',
      );
      return;
    }
    final name = _nameCtrl.text.trim().isEmpty
        ? 'Quick ${_mealSlot.label}'
        : _nameCtrl.text.trim();
    final protein = _parseOptionalMacro(_pCtrl.text, max: maxMacro);
    final carbs = _parseOptionalMacro(_cCtrl.text, max: maxMacro);
    final fat = _parseOptionalMacro(_fCtrl.text, max: maxMacro);
    if (protein == null || carbs == null || fat == null) {
      setState(
        () => _error =
            'Macros must be valid numbers between 0 and ${maxMacro.round()} g.',
      );
      return;
    }

    String? savedFoodId;
    if (_saveToLibrary) {
      final saved = await widget.store.saveCustomFood(
        FoodItem(
          id: '',
          name: name,
          servingLabel: '1 serving',
          servingGrams: 100,
          calories: kcal,
          proteinGrams: protein,
          carbsGrams: carbs,
          fatGrams: fat,
          category: 'Custom',
          isCustom: true,
        ),
      );
      savedFoodId = saved.id;
    }

    await widget.store.logFoodEntry(
      dateKey: widget.dateKey,
      mealSlot: _mealSlot,
      foodId: savedFoodId,
      name: name,
      calories: kcal,
      proteinGrams: protein,
      carbsGrams: carbs,
      fatGrams: fat,
      source: 'quick_add',
    );
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SheetDragHandle(),
            Text(
              'Quick Add Calories',
              style: IronIQTheme.cardTitle.copyWith(
                fontSize: 17,
                color: p.inkPrimary,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('quick-add-name-input'),
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Meal Name',
                hintText: 'e.g. Kopi O Kosong + Kaya Toast',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('quick-add-kcal-input'),
              controller: _kcalCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Calories (kcal)'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('quick-add-protein-input'),
                    controller: _pCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Protein (g)'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const Key('quick-add-carbs-input'),
                    controller: _cCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Carbs (g)'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const Key('quick-add-fat-input'),
                    controller: _fCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Fat (g)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _MealSlotPicker(
              selected: _mealSlot,
              onSelect: (slot) => setState(() => _mealSlot = slot),
            ),
            CheckboxListTile(
              key: const Key('quick-add-save-library-checkbox'),
              contentPadding: EdgeInsets.zero,
              value: _saveToLibrary,
              onChanged: (v) => setState(() => _saveToLibrary = v ?? false),
              title: const Text('Save to My Foods'),
              controlAffinity: ListTileControlAffinity.leading,
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_error!, style: TextStyle(color: p.semanticDanger)),
              ),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                key: const Key('quick-add-submit-btn'),
                onPressed: _submit,
                child: const Text('Log Meal'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// MULTI-SCHEDULE SUPPLEMENT REMINDER EDITOR SHEET
// =============================================================================

class _SupplementEditorSheet extends StatefulWidget {
  const _SupplementEditorSheet({
    required this.store,
    required this.selectedDateKey,
    this.existing,
  });

  final GymStore store;
  final String selectedDateKey;
  final SupplementReminder? existing;

  @override
  State<_SupplementEditorSheet> createState() => _SupplementEditorSheetState();
}

class _SupplementEditorSheetState extends State<_SupplementEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _doseCtrl;
  late SupplementScheduleType _scheduleType;
  late int _intervalHours;
  late int _intervalDays;
  late Set<int> _weekdays;
  late int _hour;
  late int _minute;
  late bool _enabled;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _doseCtrl = TextEditingController(text: e?.doseLabel ?? '5 g');
    _scheduleType = e?.scheduleType ?? SupplementScheduleType.daily;
    _intervalHours = e?.intervalHours ?? 4;
    _intervalDays = e?.intervalDays ?? 2;
    _weekdays = (e?.weekdays ?? const [1, 3, 5]).toSet();
    _hour = e?.reminderHour ?? 20;
    _minute = e?.reminderMinute ?? 0;
    _enabled = e?.enabled ?? true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _doseCtrl.dispose();
    super.dispose();
  }

  String _format12h() {
    final period = _hour >= 12 ? 'PM' : 'AM';
    final h12 = _hour == 0 ? 12 : (_hour > 12 ? _hour - 12 : _hour);
    return '$h12:${_minute.toString().padLeft(2, '0')} $period';
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _hour, minute: _minute),
    );
    if (picked != null && mounted) {
      setState(() {
        _hour = picked.hour;
        _minute = picked.minute;
      });
    }
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a supplement name.');
      return;
    }
    if (widget.existing == null &&
        widget.store.supplementReminders.length >=
            AppStateSnapshot.maxImportedSupplementReminders) {
      setState(
        () => _error =
            'Maximum ${AppStateSnapshot.maxImportedSupplementReminders} supplement reminders reached. Delete one to add another.',
      );
      return;
    }
    if (_scheduleType == SupplementScheduleType.weekly && _weekdays.isEmpty) {
      setState(() => _error = 'Select at least one weekday.');
      return;
    }
    if (_enabled) {
      await widget.store.requestSupplementNotificationPermission();
    }
    final reminder = SupplementReminder(
      id: widget.existing?.id ?? '',
      name: name,
      doseLabel: _doseCtrl.text.trim().isEmpty
          ? '1 serving'
          : _doseCtrl.text.trim(),
      reminderHour: _hour,
      reminderMinute: _minute,
      enabled: _enabled,
      notes: widget.existing?.notes,
      scheduleType: _scheduleType,
      intervalHours: _intervalHours,
      intervalDays: _intervalDays,
      weekdays: _weekdays.toList()..sort(),
      anchorDateKey: widget.existing?.anchorDateKey.isNotEmpty == true
          ? widget.existing!.anchorDateKey
          : widget.selectedDateKey,
    );
    await widget.store.upsertSupplementReminder(reminder);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    const dayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    Widget buildSchedulePill(SupplementScheduleType type, {required bool expand}) {
      final selected = _scheduleType == type;
      final label = type == SupplementScheduleType.everyNDays
          ? 'Every N Days'
          : type.label;
      final pill = Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkWell(
          key: Key('supp-sched-${type.wireName}'),
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _scheduleType = type),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? p.selectedPillBg : p.surfaceSubtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected ? p.selectedPillBg : p.borderHairline,
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? p.selectedPillFg : p.inkPrimary,
                ),
              ),
            ),
          ),
        ),
      );
      return expand ? Expanded(child: pill) : pill;
    }

    Widget buildWeekdayPill(int i, {required bool expand}) {
      final isoDay = i + 1;
      final selected = _weekdays.contains(isoDay);
      final pill = Semantics(
        button: true,
        selected: selected,
        label: dayLetters[i],
        child: InkWell(
          key: Key('supp-weekday-$isoDay'),
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            setState(() {
              if (!selected) {
                _weekdays.add(isoDay);
              } else if (_weekdays.length > 1) {
                _weekdays.remove(isoDay);
              }
            });
          },
          child: Container(
            constraints: const BoxConstraints(minWidth: 36, minHeight: 44),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? p.selectedPillBg : p.surfaceSubtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected ? p.selectedPillBg : p.borderHairline,
              ),
            ),
            child: Text(
              dayLetters[i],
              maxLines: 1,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected ? p.selectedPillFg : p.inkPrimary,
              ),
            ),
          ),
        ),
      );
      return expand ? Expanded(child: pill) : pill;
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SheetDragHandle(),
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.existing == null
                        ? 'Add Supplement Reminder'
                        : 'Edit Supplement Reminder',
                    style: IronIQTheme.cardTitle.copyWith(
                      fontSize: 17,
                      color: p.inkPrimary,
                    ),
                  ),
                ),
                if (widget.existing != null)
                  IconButton(
                    key: const Key('delete-supplement-btn'),
                    tooltip: 'Delete reminder',
                    constraints:
                        const BoxConstraints(minWidth: 44, minHeight: 44),
                    onPressed: () async {
                      await widget.store
                          .deleteSupplementReminder(widget.existing!.id);
                      if (!context.mounted) return;
                      Navigator.of(context).pop();
                    },
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      color: p.semanticDanger,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('supp-name-input'),
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Supplement Name',
                hintText: 'e.g. Creatine Monohydrate, Vitamin D3',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('supp-dose-input'),
              controller: _doseCtrl,
              decoration: const InputDecoration(
                labelText: 'Dose',
                hintText: 'e.g. 5 g, 2000 IU, 1 scoop',
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Schedule',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: p.inkSecondary,
              ),
            ),
            const SizedBox(height: 6),
            if (textScale > 1.5)
              Wrap(
                key: const Key('supp-schedule-selector'),
                spacing: 6,
                runSpacing: 6,
                children: const [
                  SupplementScheduleType.daily,
                  SupplementScheduleType.hourly,
                  SupplementScheduleType.everyNDays,
                  SupplementScheduleType.weekly,
                ].map((t) => buildSchedulePill(t, expand: false)).toList(),
              )
            else
              Column(
                key: const Key('supp-schedule-selector'),
                children: [
                  Row(
                    children: [
                      buildSchedulePill(
                        SupplementScheduleType.daily,
                        expand: true,
                      ),
                      const SizedBox(width: 6),
                      buildSchedulePill(
                        SupplementScheduleType.hourly,
                        expand: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      buildSchedulePill(
                        SupplementScheduleType.everyNDays,
                        expand: true,
                      ),
                      const SizedBox(width: 6),
                      buildSchedulePill(
                        SupplementScheduleType.weekly,
                        expand: true,
                      ),
                    ],
                  ),
                ],
              ),
            const SizedBox(height: 12),

            // Progressive disclosure for active schedule type
            if (_scheduleType == SupplementScheduleType.hourly)
              _buildStepperRow(
                p,
                label: 'Repeat every',
                valueText: '$_intervalHours h',
                decKey: const Key('supp-hours-dec'),
                incKey: const Key('supp-hours-inc'),
                onDec: _intervalHours > 1
                    ? () => setState(() => _intervalHours--)
                    : null,
                onInc: _intervalHours < 12
                    ? () => setState(() => _intervalHours++)
                    : null,
              ),

            if (_scheduleType == SupplementScheduleType.everyNDays)
              _buildStepperRow(
                p,
                label: 'Repeat every',
                valueText: '$_intervalDays days',
                decKey: const Key('supp-days-dec'),
                incKey: const Key('supp-days-inc'),
                onDec: _intervalDays > 2
                    ? () => setState(() => _intervalDays--)
                    : null,
                onInc: _intervalDays < 30
                    ? () => setState(() => _intervalDays++)
                    : null,
              ),

            if (_scheduleType == SupplementScheduleType.weekly) ...[
              Text(
                'Days of week',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: p.inkSecondary,
                ),
              ),
              const SizedBox(height: 6),
              if (textScale > 1.35)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: List.generate(
                    7,
                    (i) => buildWeekdayPill(i, expand: false),
                  ),
                )
              else
                Row(
                  children: [
                    for (int i = 0; i < 7; i++) ...[
                      if (i > 0) const SizedBox(width: 4),
                      buildWeekdayPill(i, expand: true),
                    ],
                  ],
                ),
              const SizedBox(height: 8),
            ],

            // Reminder Time Picker row
            ListTile(
              key: const Key('supp-time-picker-btn'),
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.access_time_rounded, color: p.inkPrimary),
              title: Text(
                _scheduleType == SupplementScheduleType.hourly
                    ? 'Anchor Start Time'
                    : 'Reminder Time',
              ),
              trailing: Text(
                _format12h(),
                style: IronIQTheme.tabularNumeric.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: p.accentSignal,
                ),
              ),
              onTap: _pickTime,
            ),

            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
              title: const Text('Push Reminder Enabled'),
            ),

            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(_error!, style: TextStyle(color: p.semanticDanger)),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                key: const Key('save-supplement-btn'),
                onPressed: _save,
                child: const Text('Save Reminder'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepperRow(
    IronIQPalette p, {
    required String label,
    required String valueText,
    required Key decKey,
    required Key incKey,
    required VoidCallback? onDec,
    required VoidCallback? onInc,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: p.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.borderHairline),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: p.inkPrimary,
              ),
            ),
          ),
          IconButton(
            key: decKey,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            onPressed: onDec,
            icon: const Icon(Icons.remove_circle_outline_rounded),
          ),
          Text(
            valueText,
            style: IronIQTheme.tabularNumeric.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: p.inkPrimary,
            ),
          ),
          IconButton(
            key: incKey,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            onPressed: onInc,
            icon: const Icon(Icons.add_circle_outline_rounded),
          ),
        ],
      ),
    );
  }
}

/// Centered 38×4dp Braun Paper Ledger drag handle for modal bottom sheets.
class _SheetDragHandle extends StatelessWidget {
  const _SheetDragHandle();

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);
    return Center(
      child: Container(
        margin: const EdgeInsets.only(top: 10, bottom: 10),
        width: 38,
        height: 4,
        decoration: BoxDecoration(
          color: p.borderStrong,
          borderRadius: BorderRadius.circular(999),
        ),
      ),
    );
  }
}

/// Balanced 4-column single-row meal slot selector (Breakfast | Lunch | Dinner | Snacks)
/// with 42dp Braun pills and Wrap fallback at large text scales (>1.35x).
class _MealSlotPicker extends StatelessWidget {
  const _MealSlotPicker({
    required this.selected,
    required this.onSelect,
  });

  final MealSlot selected;
  final ValueChanged<MealSlot> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    Widget buildPill(MealSlot slot, {required bool expand}) {
      final isSelected = selected == slot;
      final label = slot == MealSlot.snack ? 'Snacks' : slot.label;
      final pill = Semantics(
        button: true,
        selected: isSelected,
        label: label,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => onSelect(slot),
          child: Container(
            constraints: const BoxConstraints(minHeight: 42),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isSelected ? p.selectedPillBg : p.surfaceSubtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isSelected ? p.selectedPillBg : p.borderHairline,
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                  color: isSelected ? p.selectedPillFg : p.inkPrimary,
                ),
              ),
            ),
          ),
        ),
      );
      return expand ? Expanded(child: pill) : pill;
    }

    if (textScale > 1.35) {
      return Wrap(
        spacing: 6,
        runSpacing: 6,
        children: MealSlot.values
            .map((slot) => buildPill(slot, expand: false))
            .toList(),
      );
    }

    return Row(
      children: [
        for (int i = 0; i < MealSlot.values.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          buildPill(MealSlot.values[i], expand: true),
        ],
      ],
    );
  }
}

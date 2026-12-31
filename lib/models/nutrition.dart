import 'package:flutter/foundation.dart';

import '../agent/agent_safety.dart';

final RegExp _dateKeyPattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// Formats a [DateTime] into a local calendar date key (`YYYY-MM-DD`).
String formatLocalDateKey(DateTime dt) {
  final local = dt.isUtc ? dt.toLocal() : dt;
  final y = local.year.toString().padLeft(4, '0');
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// Parses a `YYYY-MM-DD` date key into a local midnight [DateTime], or `null`
/// if malformed or not a real calendar date (e.g. `2026-02-31`).
DateTime? parseLocalDateKey(String? raw) {
  if (raw == null) return null;
  final match = _dateKeyPattern.firstMatch(raw.trim());
  if (match == null) return null;
  final year = int.tryParse(match.group(1)!);
  final month = int.tryParse(match.group(2)!);
  final day = int.tryParse(match.group(3)!);
  if (year == null || month == null || day == null) return null;
  if (year < 2000 || year > 2100 || month < 1 || month > 12 || day < 1 || day > 31) {
    return null;
  }
  final parsed = DateTime(year, month, day);
  if (parsed.year != year || parsed.month != month || parsed.day != day) {
    return null;
  }
  return parsed;
}

/// Returns true if [raw] is a valid `YYYY-MM-DD` calendar date key.
bool isValidDateKey(String? raw) => parseLocalDateKey(raw) != null;

/// DST-safe calendar day addition returning local midnight.
DateTime addCalendarDays(DateTime d, int deltaDays) =>
    DateTime(d.year, d.month, d.day + deltaDays);

/// DST-safe signed calendar day difference (`b - a`) using UTC midnight.
int calendarDaysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day)
        .difference(DateTime.utc(a.year, a.month, a.day))
        .inDays;

double _safeDouble(
  dynamic value, {
  required double fallback,
  required double min,
  required double max,
}) {
  if (value is num && value.isFinite) {
    return double.parse(value.toDouble().clamp(min, max).toStringAsFixed(2));
  }
  return fallback;
}

/// Meal slot categorization for daily food logs.
enum MealSlot {
  breakfast('Breakfast'),
  lunch('Lunch'),
  dinner('Dinner'),
  snack('Snack');

  const MealSlot(this.label);
  final String label;

  static MealSlot fromName(String? value) {
    final normalized = (value ?? '').trim().toLowerCase();
    for (final slot in MealSlot.values) {
      if (slot.name == normalized || slot.label.toLowerCase() == normalized) {
        return slot;
      }
    }
    return MealSlot.snack;
  }
}

/// A reusable food item from the curated offline bank, Open Food Facts barcode
/// cache, or the user's personal custom food library.
@immutable
class FoodItem {
  const FoodItem({
    required this.id,
    required this.name,
    this.brand,
    this.barcode,
    required this.servingLabel,
    required this.servingGrams,
    required this.calories,
    required this.proteinGrams,
    required this.carbsGrams,
    required this.fatGrams,
    required this.category,
    this.isCustom = false,
    this.aliases = const [],
  });

  final String id;
  final String name;
  final String? brand;
  final String? barcode;
  final String servingLabel;
  final double servingGrams;
  final double calories;
  final double proteinGrams;
  final double carbsGrams;
  final double fatGrams;
  final String category;
  final bool isCustom;
  final List<String> aliases;

  FoodItem copyWith({
    String? id,
    String? name,
    String? brand,
    bool clearBrand = false,
    String? barcode,
    bool clearBarcode = false,
    String? servingLabel,
    double? servingGrams,
    double? calories,
    double? proteinGrams,
    double? carbsGrams,
    double? fatGrams,
    String? category,
    bool? isCustom,
    List<String>? aliases,
  }) {
    return FoodItem(
      id: id ?? this.id,
      name: name ?? this.name,
      brand: clearBrand ? null : (brand ?? this.brand),
      barcode: clearBarcode ? null : (barcode ?? this.barcode),
      servingLabel: servingLabel ?? this.servingLabel,
      servingGrams: servingGrams ?? this.servingGrams,
      calories: calories ?? this.calories,
      proteinGrams: proteinGrams ?? this.proteinGrams,
      carbsGrams: carbsGrams ?? this.carbsGrams,
      fatGrams: fatGrams ?? this.fatGrams,
      category: category ?? this.category,
      isCustom: isCustom ?? this.isCustom,
      aliases: aliases ?? this.aliases,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (brand != null && brand!.isNotEmpty) 'brand': brand,
        if (barcode != null && barcode!.isNotEmpty) 'barcode': barcode,
        'servingLabel': servingLabel,
        'servingGrams': servingGrams,
        'calories': calories,
        'proteinGrams': proteinGrams,
        'carbsGrams': carbsGrams,
        'fatGrams': fatGrams,
        'category': category,
        'isCustom': isCustom,
        if (aliases.isNotEmpty) 'aliases': aliases,
      };

  factory FoodItem.fromJson(Map<String, dynamic> json) {
    final rawBrand = AgentSafety.sanitizeText(
      json['brand'] as String?,
      maxLength: 100,
    );
    final rawBarcode = (json['barcode'] as String?)?.trim();
    final validBarcode = rawBarcode != null &&
            RegExp(r'^\d{8,14}$').hasMatch(rawBarcode)
        ? rawBarcode
        : null;
    final rawAliases = (json['aliases'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .map((a) => AgentSafety.sanitizeText(a, maxLength: 80))
        .where((a) => a.isNotEmpty)
        .take(12)
        .toList();

    return FoodItem(
      id: (json['id'] as String?) ?? '',
      name: AgentSafety.sanitizeText(
        json['name'] as String?,
        fallback: 'Food Item',
        maxLength: 120,
      ),
      brand: rawBrand.isEmpty ? null : rawBrand,
      barcode: validBarcode,
      servingLabel: AgentSafety.sanitizeText(
        json['servingLabel'] as String?,
        fallback: '1 serving',
        maxLength: 64,
      ),
      servingGrams: _safeDouble(
        json['servingGrams'],
        fallback: 100.0,
        min: 1.0,
        max: 5000.0,
      ),
      calories: _safeDouble(
        json['calories'],
        fallback: 0.0,
        min: 0.0,
        max: 10000.0,
      ),
      proteinGrams: _safeDouble(
        json['proteinGrams'],
        fallback: 0.0,
        min: 0.0,
        max: 1000.0,
      ),
      carbsGrams: _safeDouble(
        json['carbsGrams'],
        fallback: 0.0,
        min: 0.0,
        max: 1000.0,
      ),
      fatGrams: _safeDouble(
        json['fatGrams'],
        fallback: 0.0,
        min: 0.0,
        max: 1000.0,
      ),
      category: AgentSafety.sanitizeText(
        json['category'] as String?,
        fallback: 'Custom',
        maxLength: 48,
      ),
      isCustom: json['isCustom'] == true,
      aliases: rawAliases,
    );
  }
}

/// Allowed food log sources.
const Set<String> validFoodLogSources = {
  'catalog',
  'barcode',
  'quick_add',
  'agent',
  'custom',
};

/// A single logged food or meal entry for a calendar day (`dateKey`).
@immutable
class FoodLogEntry {
  const FoodLogEntry({
    required this.id,
    required this.dateKey,
    required this.loggedAt,
    required this.mealSlot,
    this.foodId,
    required this.name,
    this.servings = 1.0,
    required this.servingLabel,
    required this.calories,
    required this.proteinGrams,
    required this.carbsGrams,
    required this.fatGrams,
    this.source = 'catalog',
  });

  final String id;
  final String dateKey;
  final DateTime loggedAt;
  final MealSlot mealSlot;
  final String? foodId;
  final String name;
  final double servings;
  final String servingLabel;
  final double calories;
  final double proteinGrams;
  final double carbsGrams;
  final double fatGrams;
  final String source;

  FoodLogEntry copyWith({
    String? id,
    String? dateKey,
    DateTime? loggedAt,
    MealSlot? mealSlot,
    String? foodId,
    bool clearFoodId = false,
    String? name,
    double? servings,
    String? servingLabel,
    double? calories,
    double? proteinGrams,
    double? carbsGrams,
    double? fatGrams,
    String? source,
  }) {
    return FoodLogEntry(
      id: id ?? this.id,
      dateKey: dateKey ?? this.dateKey,
      loggedAt: loggedAt ?? this.loggedAt,
      mealSlot: mealSlot ?? this.mealSlot,
      foodId: clearFoodId ? null : (foodId ?? this.foodId),
      name: name ?? this.name,
      servings: servings ?? this.servings,
      servingLabel: servingLabel ?? this.servingLabel,
      calories: calories ?? this.calories,
      proteinGrams: proteinGrams ?? this.proteinGrams,
      carbsGrams: carbsGrams ?? this.carbsGrams,
      fatGrams: fatGrams ?? this.fatGrams,
      source: source ?? this.source,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'dateKey': dateKey,
        'loggedAt': loggedAt.toIso8601String(),
        'mealSlot': mealSlot.name,
        if (foodId != null && foodId!.isNotEmpty) 'foodId': foodId,
        'name': name,
        'servings': servings,
        'servingLabel': servingLabel,
        'calories': calories,
        'proteinGrams': proteinGrams,
        'carbsGrams': carbsGrams,
        'fatGrams': fatGrams,
        'source': source,
      };

  factory FoodLogEntry.fromJson(Map<String, dynamic> json) {
    final parsedAt =
        DateTime.tryParse(json['loggedAt'] as String? ?? '') ?? DateTime.now();
    final rawDateKey = json['dateKey'] as String?;
    final safeDateKey = isValidDateKey(rawDateKey)
        ? rawDateKey!.trim()
        : formatLocalDateKey(parsedAt);
    final rawFoodId = json['foodId'] as String?;
    final safeFoodId =
        rawFoodId != null && AgentSafety.isValidId(rawFoodId) ? rawFoodId : null;
    final rawSource = (json['source'] as String?)?.trim().toLowerCase();
    final safeSource =
        validFoodLogSources.contains(rawSource) ? rawSource! : 'custom';

    return FoodLogEntry(
      id: (json['id'] as String?) ?? '',
      dateKey: safeDateKey,
      loggedAt: parsedAt,
      mealSlot: MealSlot.fromName(json['mealSlot'] as String?),
      foodId: safeFoodId,
      name: AgentSafety.sanitizeText(
        json['name'] as String?,
        fallback: 'Logged Meal',
        maxLength: 120,
      ),
      servings: _safeDouble(
        json['servings'],
        fallback: 1.0,
        min: 0.05,
        max: 50.0,
      ),
      servingLabel: AgentSafety.sanitizeText(
        json['servingLabel'] as String?,
        fallback: '1 serving',
        maxLength: 64,
      ),
      calories: _safeDouble(
        json['calories'],
        fallback: 0.0,
        min: 0.0,
        max: 15000.0,
      ),
      proteinGrams: _safeDouble(
        json['proteinGrams'],
        fallback: 0.0,
        min: 0.0,
        max: 1500.0,
      ),
      carbsGrams: _safeDouble(
        json['carbsGrams'],
        fallback: 0.0,
        min: 0.0,
        max: 1500.0,
      ),
      fatGrams: _safeDouble(
        json['fatGrams'],
        fallback: 0.0,
        min: 0.0,
        max: 1500.0,
      ),
      source: safeSource,
    );
  }
}

/// Aggregated calorie and macronutrient totals for a single local day.
@immutable
class DailyNutritionSummary {
  const DailyNutritionSummary({
    required this.dateKey,
    required this.totalCalories,
    required this.totalProteinGrams,
    required this.totalCarbsGrams,
    required this.totalFatGrams,
    required this.entries,
  });

  final String dateKey;
  final double totalCalories;
  final double totalProteinGrams;
  final double totalCarbsGrams;
  final double totalFatGrams;
  final List<FoodLogEntry> entries;

  factory DailyNutritionSummary.fromEntries(
    String dateKey,
    List<FoodLogEntry> entries,
  ) {
    double kcal = 0;
    double protein = 0;
    double carbs = 0;
    double fat = 0;
    for (final e in entries) {
      kcal += e.calories;
      protein += e.proteinGrams;
      carbs += e.carbsGrams;
      fat += e.fatGrams;
    }
    return DailyNutritionSummary(
      dateKey: dateKey,
      totalCalories: double.parse(kcal.toStringAsFixed(1)),
      totalProteinGrams: double.parse(protein.toStringAsFixed(1)),
      totalCarbsGrams: double.parse(carbs.toStringAsFixed(1)),
      totalFatGrams: double.parse(fat.toStringAsFixed(1)),
      entries: List.unmodifiable(entries),
    );
  }

  Map<String, dynamic> toJson() => {
        'dateKey': dateKey,
        'totalCalories': totalCalories,
        'totalProteinGrams': totalProteinGrams,
        'totalCarbsGrams': totalCarbsGrams,
        'totalFatGrams': totalFatGrams,
        'entryCount': entries.length,
        'entries': entries.map((e) => e.toJson()).toList(),
      };
}

/// Schedule cadence for a [SupplementReminder].
enum SupplementScheduleType {
  hourly('hourly', 'Hourly'),
  daily('daily', 'Daily'),
  everyNDays('every_n_days', 'Every X Days'),
  weekly('weekly', 'Weekly');

  const SupplementScheduleType(this.wireName, this.label);
  final String wireName;
  final String label;

  static SupplementScheduleType fromName(String? value) {
    final normalized = (value ?? '').trim().toLowerCase();
    for (final t in SupplementScheduleType.values) {
      if (t.name.toLowerCase() == normalized ||
          t.wireName == normalized ||
          t.label.toLowerCase() == normalized) {
        return t;
      }
    }
    return SupplementScheduleType.daily;
  }
}

final RegExp _hourlySlotKeyPattern = RegExp(r'^(\d{4}-\d{2}-\d{2})-(\d{2})$');

/// Returns true if [raw] is a valid `YYYY-MM-DD-HH` slot key with a real
/// calendar date and hour in `00..23`.
bool isValidHourlySlotKey(String? raw) {
  if (raw == null) return false;
  final match = _hourlySlotKeyPattern.firstMatch(raw.trim());
  if (match == null) return false;
  if (!isValidDateKey(match.group(1))) return false;
  final hour = int.tryParse(match.group(2)!);
  return hour != null && hour >= 0 && hour <= 23;
}

/// Formats a local [DateTime] into an hourly slot key (`YYYY-MM-DD-HH`).
String formatLocalHourlySlotKey(DateTime dt) {
  final local = dt.isUtc ? dt.toLocal() : dt;
  final hour = local.hour.toString().padLeft(2, '0');
  return '${formatLocalDateKey(local)}-$hour';
}

/// Daily or recurring supplement reminder configuration (e.g. Creatine Monohydrate
/// 5 g daily at 8:00 PM, Electrolytes every 4h, Vitamin D every 3 days, etc.).
@immutable
class SupplementReminder {
  const SupplementReminder({
    required this.id,
    required this.name,
    required this.doseLabel,
    this.reminderHour = 20,
    this.reminderMinute = 0,
    this.enabled = true,
    this.notes,
    this.scheduleType = SupplementScheduleType.daily,
    this.intervalHours = 4,
    this.intervalDays = 2,
    this.weekdays = const [1, 3, 5],
    this.anchorDateKey = '',
  });

  final String id;
  final String name;
  final String doseLabel;
  final int reminderHour;
  final int reminderMinute;
  final bool enabled;
  final String? notes;
  final SupplementScheduleType scheduleType;

  /// Used when [scheduleType] == [SupplementScheduleType.hourly] (`1..12`).
  final int intervalHours;

  /// Used when [scheduleType] == [SupplementScheduleType.everyNDays] (`2..30`).
  final int intervalDays;

  /// ISO weekdays (`1=Mon..7=Sun`) used when [scheduleType] == [SupplementScheduleType.weekly].
  final List<int> weekdays;

  /// Anchor local date (`YYYY-MM-DD`) used when [scheduleType] == [SupplementScheduleType.everyNDays].
  /// Empty string defaults to today when persisted or evaluated.
  final String anchorDateKey;

  static const String defaultCreatineId = 'supp_creatine';

  static List<SupplementReminder> defaultReminders() => const [
        SupplementReminder(
          id: defaultCreatineId,
          name: 'Creatine Monohydrate',
          doseLabel: '5 g',
          reminderHour: 20,
          reminderMinute: 0,
          enabled: true,
          scheduleType: SupplementScheduleType.daily,
        ),
      ];

  String get formattedTime {
    final h = reminderHour.clamp(0, 23).toString().padLeft(2, '0');
    final m = reminderMinute.clamp(0, 59).toString().padLeft(2, '0');
    return '$h:$m';
  }

  /// Human-readable 12-hour clock label (e.g. `'8:00 PM'`).
  String get formattedTime12h {
    final h24 = reminderHour.clamp(0, 23);
    final m = reminderMinute.clamp(0, 59).toString().padLeft(2, '0');
    final period = h24 >= 12 ? 'PM' : 'AM';
    final h12 = h24 == 0 ? 12 : (h24 > 12 ? h24 - 12 : h24);
    return '$h12:$m $period';
  }

  /// Concise UI subtitle summarizing schedule & time (e.g. `'Daily · 8:00 PM'`,
  /// `'Every 4h'`, `'Every 3 days · 9:00 AM'`, `'Mon, Wed, Fri · 8:00 AM'`).
  String get scheduleSummary {
    switch (scheduleType) {
      case SupplementScheduleType.daily:
        return 'Daily · $formattedTime12h';
      case SupplementScheduleType.hourly:
        final hrs = intervalHours.clamp(1, 12);
        return 'Every ${hrs}h';
      case SupplementScheduleType.everyNDays:
        final days = intervalDays.clamp(2, 30);
        return 'Every $days days · $formattedTime12h';
      case SupplementScheduleType.weekly:
        const dayNames = {
          1: 'Mon',
          2: 'Tue',
          3: 'Wed',
          4: 'Thu',
          5: 'Fri',
          6: 'Sat',
          7: 'Sun',
        };
        final normalized = _normalizeWeekdays(weekdays);
        final labels = normalized.map((d) => dayNames[d] ?? 'Mon').join(', ');
        return '$labels · $formattedTime12h';
    }
  }

  /// Returns true if this supplement is scheduled to be taken on [dateKey].
  bool isDueOnDate(String dateKey) {
    final date = parseLocalDateKey(dateKey);
    if (date == null) return false;
    switch (scheduleType) {
      case SupplementScheduleType.daily:
      case SupplementScheduleType.hourly:
        return true;
      case SupplementScheduleType.weekly:
        final normalized = _normalizeWeekdays(weekdays);
        return normalized.contains(date.weekday);
      case SupplementScheduleType.everyNDays:
        final anchor = parseLocalDateKey(anchorDateKey) ?? date;
        final diffDays = calendarDaysBetween(anchor, date);
        final step = intervalDays.clamp(2, 30);
        return diffDays >= 0 && (diffDays % step == 0);
    }
  }

  static List<int> _normalizeWeekdays(List<int> raw) {
    final set = <int>{};
    for (final d in raw) {
      if (d >= 1 && d <= 7) set.add(d);
    }
    if (set.isEmpty) return const [1, 3, 5];
    final sorted = set.toList()..sort();
    return sorted;
  }

  SupplementReminder copyWith({
    String? id,
    String? name,
    String? doseLabel,
    int? reminderHour,
    int? reminderMinute,
    bool? enabled,
    String? notes,
    bool clearNotes = false,
    SupplementScheduleType? scheduleType,
    int? intervalHours,
    int? intervalDays,
    List<int>? weekdays,
    String? anchorDateKey,
  }) {
    final nextAnchor = anchorDateKey != null && isValidDateKey(anchorDateKey)
        ? anchorDateKey.trim()
        : this.anchorDateKey;
    return SupplementReminder(
      id: id ?? this.id,
      name: name ?? this.name,
      doseLabel: doseLabel ?? this.doseLabel,
      reminderHour: (reminderHour ?? this.reminderHour).clamp(0, 23),
      reminderMinute: (reminderMinute ?? this.reminderMinute).clamp(0, 59),
      enabled: enabled ?? this.enabled,
      notes: clearNotes ? null : (notes ?? this.notes),
      scheduleType: scheduleType ?? this.scheduleType,
      intervalHours: (intervalHours ?? this.intervalHours).clamp(1, 12),
      intervalDays: (intervalDays ?? this.intervalDays).clamp(2, 30),
      weekdays: weekdays != null
          ? _normalizeWeekdays(weekdays)
          : _normalizeWeekdays(this.weekdays),
      anchorDateKey: nextAnchor,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'doseLabel': doseLabel,
        'reminderHour': reminderHour.clamp(0, 23),
        'reminderMinute': reminderMinute.clamp(0, 59),
        'enabled': enabled,
        'scheduleType': scheduleType.wireName,
        'intervalHours': intervalHours.clamp(1, 12),
        'intervalDays': intervalDays.clamp(2, 30),
        'weekdays': _normalizeWeekdays(weekdays),
        'anchorDateKey': anchorDateKey,
        'scheduleSummary': scheduleSummary,
        if (notes != null && notes!.isNotEmpty) 'notes': notes,
      };

  factory SupplementReminder.fromJson(Map<String, dynamic> json) {
    final rawHour = json['reminderHour'];
    final rawMinute = json['reminderMinute'];
    final rawIntervalHours = json['intervalHours'];
    final rawIntervalDays = json['intervalDays'];
    final rawWeekdays = (json['weekdays'] as List<dynamic>?)
            ?.whereType<num>()
            .where((n) => n.isFinite)
            .map((n) => n.toInt())
            .toList() ??
        const [1, 3, 5];
    final rawAnchor = json['anchorDateKey'] as String?;
    final safeAnchor = isValidDateKey(rawAnchor)
        ? rawAnchor!.trim()
        : formatLocalDateKey(DateTime.now());
    final rawNotes = AgentSafety.sanitizeText(
      json['notes'] as String?,
      maxLength: 160,
    );
    return SupplementReminder(
      id: (json['id'] as String?) ?? '',
      name: AgentSafety.sanitizeText(
        json['name'] as String?,
        fallback: 'Supplement',
        maxLength: 80,
      ),
      doseLabel: AgentSafety.sanitizeText(
        json['doseLabel'] as String?,
        fallback: '1 serving',
        maxLength: 48,
      ),
      reminderHour: rawHour is num && rawHour.isFinite
          ? rawHour.toInt().clamp(0, 23)
          : 20,
      reminderMinute: rawMinute is num && rawMinute.isFinite
          ? rawMinute.toInt().clamp(0, 59)
          : 0,
      enabled: json['enabled'] != false,
      notes: rawNotes.isEmpty ? null : rawNotes,
      scheduleType:
          SupplementScheduleType.fromName(json['scheduleType'] as String?),
      intervalHours: rawIntervalHours is num && rawIntervalHours.isFinite
          ? rawIntervalHours.toInt().clamp(1, 12)
          : 4,
      intervalDays: rawIntervalDays is num && rawIntervalDays.isFinite
          ? rawIntervalDays.toInt().clamp(2, 30)
          : 2,
      weekdays: _normalizeWeekdays(rawWeekdays),
      anchorDateKey: safeAnchor,
    );
  }
}

/// Allowed supplement check-in sources.
const Set<String> validSupplementLogSources = {
  'app',
  'notification',
  'agent',
};

/// Record of a supplement taken on a given local calendar date (`dateKey`),
/// with optional hourly [slotKey] (`YYYY-MM-DD-HH`) for hourly reminders.
@immutable
class SupplementLogEntry {
  const SupplementLogEntry({
    required this.supplementId,
    required this.dateKey,
    required this.takenAt,
    this.source = 'app',
    this.slotKey,
  });

  final String supplementId;
  final String dateKey;
  final DateTime takenAt;
  final String source;

  /// Optional per-hour slot key (`YYYY-MM-DD-HH`) for hourly schedules.
  final String? slotKey;

  SupplementLogEntry copyWith({
    String? supplementId,
    String? dateKey,
    DateTime? takenAt,
    String? source,
    String? slotKey,
    bool clearSlotKey = false,
  }) {
    return SupplementLogEntry(
      supplementId: supplementId ?? this.supplementId,
      dateKey: dateKey ?? this.dateKey,
      takenAt: takenAt ?? this.takenAt,
      source: source ?? this.source,
      slotKey: clearSlotKey ? null : (slotKey ?? this.slotKey),
    );
  }

  Map<String, dynamic> toJson() => {
        'supplementId': supplementId,
        'dateKey': dateKey,
        'takenAt': takenAt.toIso8601String(),
        'source': source,
        if (slotKey != null && slotKey!.isNotEmpty) 'slotKey': slotKey,
      };

  factory SupplementLogEntry.fromJson(Map<String, dynamic> json) {
    final parsedAt =
        DateTime.tryParse(json['takenAt'] as String? ?? '') ?? DateTime.now();
    final rawDateKey = (json['dateKey'] as String?)?.trim();
    String? parsedSlotKey = (json['slotKey'] as String?)?.trim();
    String safeDateKey;

    if (isValidHourlySlotKey(rawDateKey)) {
      safeDateKey = rawDateKey!.substring(0, 10);
      parsedSlotKey ??= rawDateKey;
    } else {
      safeDateKey = isValidDateKey(rawDateKey)
          ? rawDateKey!
          : formatLocalDateKey(parsedAt);
    }

    final validSlotKey = isValidHourlySlotKey(parsedSlotKey) &&
            parsedSlotKey!.startsWith(safeDateKey)
        ? parsedSlotKey
        : null;

    final rawSource = (json['source'] as String?)?.trim().toLowerCase();
    final safeSource =
        validSupplementLogSources.contains(rawSource) ? rawSource! : 'app';

    return SupplementLogEntry(
      supplementId: (json['supplementId'] as String?) ?? '',
      dateKey: safeDateKey,
      takenAt: parsedAt,
      source: safeSource,
      slotKey: validSlotKey,
    );
  }
}

/// Pending supplement completion recorded from a background OS notification
/// action (e.g. Android "Mark Taken" BroadcastReceiver).
@immutable
class PendingSupplementCompletion {
  const PendingSupplementCompletion({
    required this.supplementId,
    required this.dateKey,
    required this.takenAt,
    this.slotKey,
  });

  final String supplementId;

  /// Either `'YYYY-MM-DD'` or `'YYYY-MM-DD-HH'` (hourly slot key).
  final String dateKey;
  final DateTime takenAt;
  final String? slotKey;

  /// Normalized `'YYYY-MM-DD'` calendar date key.
  String get normalizedDateKey {
    final trimmed = dateKey.trim();
    if (isValidHourlySlotKey(trimmed)) {
      return trimmed.substring(0, 10);
    }
    return isValidDateKey(trimmed) ? trimmed : formatLocalDateKey(takenAt);
  }

  /// Optional `'YYYY-MM-DD-HH'` slot key if valid and matching [normalizedDateKey].
  String? get normalizedSlotKey {
    final dk = normalizedDateKey;
    final explicit = slotKey?.trim();
    if (isValidHourlySlotKey(explicit) && explicit!.startsWith(dk)) {
      return explicit;
    }
    final trimmedDate = dateKey.trim();
    if (isValidHourlySlotKey(trimmedDate) && trimmedDate.startsWith(dk)) {
      return trimmedDate;
    }
    return null;
  }
}

/// Platform-agnostic bridge interface for scheduling daily supplement
/// notifications and draining background "Mark Taken" completions.
abstract class SupplementNotificationBridge {
  const SupplementNotificationBridge();

  Future<bool> requestPermission();

  Future<void> syncReminders(
    List<SupplementReminder> reminders, {
    required Set<String> takenTodayIds,
    required String todayDateKey,
  });

  Future<void> markTakenLocal(
    String supplementId,
    String dateOrSlotKey,
    bool taken,
  );

  Future<List<PendingSupplementCompletion>> drainPendingCompletions();

  Future<bool> sendTestNotification(SupplementReminder reminder);
}

/// Safe no-op implementation used on Web and in headless unit tests.
class NoOpSupplementNotificationBridge extends SupplementNotificationBridge {
  const NoOpSupplementNotificationBridge();

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> syncReminders(
    List<SupplementReminder> reminders, {
    required Set<String> takenTodayIds,
    required String todayDateKey,
  }) async {}

  @override
  Future<void> markTakenLocal(
    String supplementId,
    String dateOrSlotKey,
    bool taken,
  ) async {}

  @override
  Future<List<PendingSupplementCompletion>> drainPendingCompletions() async =>
      const [];

  @override
  Future<bool> sendTestNotification(SupplementReminder reminder) async => false;
}

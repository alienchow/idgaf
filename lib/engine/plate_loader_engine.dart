import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../models/exercise.dart';

/// Equipment plate-loading metadata for an [Exercise].
@immutable
class PlateEquipmentProfile {
  const PlateEquipmentProfile({
    required this.isPlateLoaded,
    required this.defaultBaseWeightKg,
    required this.baseLabel,
    required this.isSymmetric,
    required this.availablePlatesKg,
    required this.availablePlatesLb,
  });

  /// True for barbells, EZ-bars, Smith machines, and plate-loaded sled/lever
  /// machines; false for dumbbells, kettlebells, cables, bodyweight, and
  /// pin-loaded selectorized stacks.
  final bool isPlateLoaded;

  /// Commercial-gym default empty carriage/sled/bar weight in kg.
  final double defaultBaseWeightKg;

  /// Human-readable label for the unloaded implement (e.g. `'Sled'`, `'Bar'`,
  /// `'Smith Bar'`, `'EZ Bar'`, `'Lever'`, `'Carriage'`).
  final String baseLabel;

  /// True when plates are loaded symmetrically on two sleeves (e.g. barbell,
  /// Smith machine, 45° leg press); false for single-peg levers/bars (e.g.
  /// seated calf raise, T-bar row).
  final bool isSymmetric;

  /// Standard plate denominations (kg) sorted descending.
  final List<double> availablePlatesKg;

  /// Standard plate denominations (lb) sorted descending.
  final List<double> availablePlatesLb;

  /// Smallest achievable total-weight step in kg.
  double get plateStepKg {
    if (!isPlateLoaded || availablePlatesKg.isEmpty) return 0.0;
    final minPlate = availablePlatesKg.reduce(math.min);
    return isSymmetric ? minPlate * 2.0 : minPlate;
  }

  /// Smallest achievable total-weight step in lb.
  double get plateStepLb {
    if (!isPlateLoaded || availablePlatesLb.isEmpty) return 0.0;
    final minPlate = availablePlatesLb.reduce(math.min);
    return isSymmetric ? minPlate * 2.0 : minPlate;
  }
}

/// Grouped plate count for a single plate denomination (e.g. `3×25`).
@immutable
class PlateCountEntry {
  const PlateCountEntry({
    required this.plateWeight,
    required this.countPerSide,
  });

  final double plateWeight;
  final int countPerSide;

  Map<String, dynamic> toJson() => {
        'plateWeight': plateWeight,
        'countPerSide': countPerSide,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlateCountEntry &&
          runtimeType == other.runtimeType &&
          (plateWeight - other.plateWeight).abs() < 1e-6 &&
          countPerSide == other.countPerSide;

  @override
  int get hashCode => Object.hash(plateWeight.toStringAsFixed(2), countPerSide);
}

/// Result of optimizing plate loading for a target total weight.
@immutable
class PlateLoadPlan {
  const PlateLoadPlan({
    required this.targetWeightKg,
    required this.totalWeightKg,
    required this.baseWeightKg,
    required this.baseLabel,
    required this.isSymmetric,
    required this.platesPerSide,
    required this.plateStepKg,
    this.unitLabel = 'kg',
    this.ergonomicAlternative,
  });

  /// Requested target total load.
  final double targetWeightKg;

  /// Achievable total load (`baseWeightKg + loadedPlatesTotalKg`).
  final double totalWeightKg;

  /// Unloaded base implement weight (sled, bar, lever, etc.).
  final double baseWeightKg;

  /// Label for the unloaded base implement.
  final String baseLabel;

  /// True for 2-sided sleeves, false for single-peg machines.
  final bool isSymmetric;

  /// Exact minimum-plate multiset on ONE side (sorted descending). For
  /// single-peg (`isSymmetric == false`), this is all plates on the peg.
  final List<double> platesPerSide;

  /// Smallest total-weight increment achievable with the configured plate set.
  final double plateStepKg;

  /// Display unit label (`'kg'` or `'lb'`).
  final String unitLabel;

  /// Optional achievable load within a small ergonomic tolerance (<= 1.5% and
  /// <= 3.0 kg) that uses strictly fewer plates than [totalWeightKg].
  final PlateLoadPlan? ergonomicAlternative;

  /// Sum of plate weights on one side (or single peg).
  double get platesWeightPerSide => double.parse(
        platesPerSide
            .fold<double>(0.0, (sum, p) => sum + p)
            .toStringAsFixed(2),
      );

  /// Total weight of all loaded plates across both sides (or single peg).
  double get loadedPlatesTotalKg => double.parse(
        (isSymmetric ? platesWeightPerSide * 2.0 : platesWeightPerSide)
            .toStringAsFixed(2),
      );

  /// Number of plates per side (or total plates for single-peg).
  int get plateCountPerSide => platesPerSide.length;

  /// Total number of physical plates the lifter must carry and load.
  int get totalPlateCount =>
      isSymmetric ? platesPerSide.length * 2 : platesPerSide.length;

  /// Signed difference `totalWeightKg - targetWeightKg`.
  double get deltaFromTargetKg =>
      double.parse((totalWeightKg - targetWeightKg).toStringAsFixed(2));

  /// True when [totalWeightKg] matches [targetWeightKg] within 0.01.
  bool get isExactMatch => deltaFromTargetKg.abs() < 0.01;

  /// True when no plates are loaded (empty sled/bar/lever).
  bool get isEmptyBaseOnly => platesPerSide.isEmpty;

  /// Grouped counts sorted descending by plate denomination.
  List<PlateCountEntry> get groupedPlatesPerSide {
    if (platesPerSide.isEmpty) return const [];
    final out = <PlateCountEntry>[];
    var currentWeight = platesPerSide.first;
    var count = 1;
    for (var i = 1; i < platesPerSide.length; i++) {
      if ((platesPerSide[i] - currentWeight).abs() < 1e-6) {
        count++;
      } else {
        out.add(PlateCountEntry(plateWeight: currentWeight, countPerSide: count));
        currentWeight = platesPerSide[i];
        count = 1;
      }
    }
    out.add(PlateCountEntry(plateWeight: currentWeight, countPerSide: count));
    return List.unmodifiable(out);
  }

  static String _fmt(double v) {
    final rounded = double.parse(v.toStringAsFixed(2));
    if ((rounded - rounded.roundToDouble()).abs() < 1e-6) {
      return rounded.round().toString();
    }
    if (((rounded * 10) - (rounded * 10).roundToDouble()).abs() < 1e-6) {
      return rounded.toStringAsFixed(1);
    }
    return rounded.toStringAsFixed(2);
  }

  /// Concise breakdown for workout chips, e.g. `3×25 / side`, `25+10 / side`,
  /// `20+10` (single peg), or `Empty Sled`.
  String get shortPlatesLabel {
    if (platesPerSide.isEmpty) {
      return 'Empty $baseLabel';
    }
    final parts = groupedPlatesPerSide
        .map(
          (e) => e.countPerSide > 1
              ? '${e.countPerSide}×${_fmt(e.plateWeight)}'
              : _fmt(e.plateWeight),
        )
        .join(' + ');
    return isSymmetric ? '$parts / side' : parts;
  }

  /// Full human-readable loading formula, e.g.
  /// `47 kg Sled + 2×(3×25) = 197 kg` or `Empty Sled (47 kg)`.
  String get formattedSummary {
    if (platesPerSide.isEmpty) {
      return 'Empty $baseLabel (${_fmt(baseWeightKg)} $unitLabel)';
    }
    final parts = groupedPlatesPerSide
        .map(
          (e) => e.countPerSide > 1
              ? '${e.countPerSide}×${_fmt(e.plateWeight)}'
              : _fmt(e.plateWeight),
        )
        .join('+');
    if (isSymmetric) {
      return '${_fmt(baseWeightKg)} $unitLabel $baseLabel + 2×($parts) = ${_fmt(totalWeightKg)} $unitLabel';
    }
    return '${_fmt(baseWeightKg)} $unitLabel $baseLabel + $parts = ${_fmt(totalWeightKg)} $unitLabel';
  }

  Map<String, dynamic> toJson() => {
        'targetWeightKg': targetWeightKg,
        'totalWeightKg': totalWeightKg,
        'baseWeightKg': baseWeightKg,
        'baseLabel': baseLabel,
        'isSymmetric': isSymmetric,
        'platesPerSide': platesPerSide,
        'loadedPlatesTotalKg': loadedPlatesTotalKg,
        'plateCountPerSide': plateCountPerSide,
        'totalPlateCount': totalPlateCount,
        'plateStepKg': plateStepKg,
        'deltaFromTargetKg': deltaFromTargetKg,
        'isExactMatch': isExactMatch,
        'shortPlatesLabel': shortPlatesLabel,
        'formattedSummary': formattedSummary,
        if (ergonomicAlternative != null)
          'ergonomicAlternative': ergonomicAlternative!.toJson(),
      };
}

/// Precomputed exact unbounded coin-change DP table for a plate set.
class _PlateDpTable {
  _PlateDpTable._({
    required this.scale,
    required this.plates,
    required this.plateInts,
    required this.minCount,
    required this.choice,
  });

  static const int _inf = 1 << 29;

  final int scale;
  final List<double> plates;
  final List<int> plateInts;
  final List<int> minCount;
  final List<int> choice;

  int get maxUnits => minCount.length - 1;

  static int _chooseScale(Iterable<double> values) {
    var fits4 = true;
    var fits20 = true;
    for (final v in values) {
      if ((v * 4.0 - (v * 4.0).round()).abs() > 1e-5) {
        fits4 = false;
      }
      if ((v * 20.0 - (v * 20.0).round()).abs() > 1e-5) {
        fits20 = false;
      }
    }
    if (fits4) return 4;
    if (fits20) return 20;
    return 100;
  }

  factory _PlateDpTable.build(List<double> rawPlates, double maxPerSide) {
    final cleaned = <double>{};
    for (final p in rawPlates) {
      if (!p.isFinite) continue;
      final rounded = double.parse(p.toStringAsFixed(2));
      if (rounded > 0 && rounded <= maxPerSide) {
        cleaned.add(rounded);
      }
    }
    final plates = cleaned.toList()..sort((a, b) => b.compareTo(a));
    if (plates.isEmpty) {
      return _PlateDpTable._(
        scale: 4,
        plates: const [],
        plateInts: const [],
        minCount: const [0],
        choice: const [-1],
      );
    }

    final scale = _chooseScale(plates);
    final plateInts =
        plates.map((p) => (p * scale).round()).where((p) => p > 0).toList();
    final maxUnits = math.max(1, (maxPerSide * scale).ceil());
    final dp = List<int>.filled(maxUnits + 1, _inf);
    final choice = List<int>.filled(maxUnits + 1, -1);
    dp[0] = 0;

    for (var a = 1; a <= maxUnits; a++) {
      var best = _inf;
      var bestIdx = -1;
      for (var i = 0; i < plateInts.length; i++) {
        final p = plateInts[i];
        if (p <= a) {
          final cand = dp[a - p] + 1;
          // Strict `<` breaks ties in favor of the largest plate first because
          // `plates` is sorted descending.
          if (cand < best) {
            best = cand;
            bestIdx = i;
          }
        }
      }
      dp[a] = best;
      choice[a] = bestIdx;
    }

    return _PlateDpTable._(
      scale: scale,
      plates: List.unmodifiable(plates),
      plateInts: List.unmodifiable(plateInts),
      minCount: dp,
      choice: choice,
    );
  }

  bool isAchievable(int units) =>
      units >= 0 && units <= maxUnits && minCount[units] < _inf;

  List<double>? reconstruct(int units) {
    if (!isAchievable(units)) return null;
    if (units == 0) return const [];
    final out = <double>[];
    var rem = units;
    while (rem > 0) {
      final idx = choice[rem];
      if (idx < 0) return null;
      out.add(plates[idx]);
      rem -= plateInts[idx];
    }
    out.sort((a, b) => b.compareTo(a));
    return List.unmodifiable(out);
  }
}

/// Core plate-loading engine providing commercial-gym base-weight defaults,
/// equipment classification, achievable load snapping/stepping, and exact
/// minimum-plate dynamic programming optimization.
class PlateLoaderEngine {
  const PlateLoaderEngine._();

  static const double minBaseWeightKg = 0.0;
  static const double maxBaseWeightKg = 200.0;
  static const double maxLoadableWeightKg = 500.0;

  /// Conventional commercial-gym kg plate set (descending).
  static const List<double> standardPlatesKg = [
    25.0,
    20.0,
    15.0,
    10.0,
    5.0,
    2.5,
    1.25,
  ];

  /// Heavy sled / lower-body plate-loaded machine kg plate set (`5.0 kg` total
  /// step for symmetric sleds: 2.5 kg minimum plate per side).
  static const List<double> heavySledPlatesKg = [
    25.0,
    20.0,
    15.0,
    10.0,
    5.0,
    2.5,
  ];

  /// Conventional commercial-gym lb plate set (descending).
  static const List<double> standardPlatesLb = [
    45.0,
    35.0,
    25.0,
    10.0,
    5.0,
    2.5,
  ];

  static final _PlateDpTable _standardKgTable =
      _PlateDpTable.build(standardPlatesKg, maxLoadableWeightKg);
  static final _PlateDpTable _heavySledKgTable =
      _PlateDpTable.build(heavySledPlatesKg, maxLoadableWeightKg);
  static final _PlateDpTable _standardLbTable =
      _PlateDpTable.build(standardPlatesLb, maxLoadableWeightKg * 2.5);

  static bool _samePlateList(List<double> a, List<double> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > 1e-6) return false;
    }
    return true;
  }

  static _PlateDpTable _tableFor(List<double> plates, double maxPerSide) {
    if (_samePlateList(plates, standardPlatesKg) &&
        maxPerSide <= maxLoadableWeightKg) {
      return _standardKgTable;
    }
    if (_samePlateList(plates, heavySledPlatesKg) &&
        maxPerSide <= maxLoadableWeightKg) {
      return _heavySledKgTable;
    }
    if (_samePlateList(plates, standardPlatesLb) &&
        maxPerSide <= maxLoadableWeightKg * 2.5) {
      return _standardLbTable;
    }
    return _PlateDpTable.build(plates, maxPerSide);
  }

  /// Clamps and sanitizes a user- or agent-supplied base weight to
  /// `[minBaseWeightKg, maxBaseWeight]` (default `0..200 kg`).
  static double sanitizeBaseWeightKg(
    double value, {
    double maxBaseWeight = maxBaseWeightKg,
  }) {
    final cap =
        maxBaseWeight.isFinite && maxBaseWeight >= minBaseWeightKg
            ? maxBaseWeight
            : maxBaseWeightKg;
    if (!value.isFinite || value <= minBaseWeightKg) return minBaseWeightKg;
    return double.parse(
      value.clamp(minBaseWeightKg, cap).toStringAsFixed(2),
    );
  }

  static const PlateEquipmentProfile _nonPlateProfile = PlateEquipmentProfile(
    isPlateLoaded: false,
    defaultBaseWeightKg: 0.0,
    baseLabel: 'Stack',
    isSymmetric: false,
    availablePlatesKg: [],
    availablePlatesLb: [],
  );

  static const PlateEquipmentProfile _olympicBarProfile = PlateEquipmentProfile(
    isPlateLoaded: true,
    defaultBaseWeightKg: 20.0,
    baseLabel: 'Bar',
    isSymmetric: true,
    availablePlatesKg: standardPlatesKg,
    availablePlatesLb: standardPlatesLb,
  );

  static const PlateEquipmentProfile _ezBarProfile = PlateEquipmentProfile(
    isPlateLoaded: true,
    defaultBaseWeightKg: 10.0,
    baseLabel: 'EZ Bar',
    isSymmetric: true,
    availablePlatesKg: standardPlatesKg,
    availablePlatesLb: standardPlatesLb,
  );

  static const PlateEquipmentProfile _smithBarProfile = PlateEquipmentProfile(
    isPlateLoaded: true,
    defaultBaseWeightKg: 9.0,
    baseLabel: 'Smith Bar',
    isSymmetric: true,
    availablePlatesKg: standardPlatesKg,
    availablePlatesLb: standardPlatesLb,
  );

  static const PlateEquipmentProfile _legPressSledProfile =
      PlateEquipmentProfile(
    isPlateLoaded: true,
    defaultBaseWeightKg: 47.0,
    baseLabel: 'Sled',
    isSymmetric: true,
    availablePlatesKg: heavySledPlatesKg,
    availablePlatesLb: standardPlatesLb,
  );

  static const PlateEquipmentProfile _hackSquatSledProfile =
      PlateEquipmentProfile(
    isPlateLoaded: true,
    defaultBaseWeightKg: 25.0,
    baseLabel: 'Sled',
    isSymmetric: true,
    availablePlatesKg: heavySledPlatesKg,
    availablePlatesLb: standardPlatesLb,
  );

  static const PlateEquipmentProfile _pendulumCarriageProfile =
      PlateEquipmentProfile(
    isPlateLoaded: true,
    defaultBaseWeightKg: 25.0,
    baseLabel: 'Carriage',
    isSymmetric: true,
    availablePlatesKg: heavySledPlatesKg,
    availablePlatesLb: standardPlatesLb,
  );

  static const PlateEquipmentProfile _seatedCalfLeverProfile =
      PlateEquipmentProfile(
    isPlateLoaded: true,
    defaultBaseWeightKg: 15.0,
    baseLabel: 'Lever',
    isSymmetric: false,
    availablePlatesKg: standardPlatesKg,
    availablePlatesLb: standardPlatesLb,
  );

  static const PlateEquipmentProfile _tBarProfile = PlateEquipmentProfile(
    isPlateLoaded: true,
    defaultBaseWeightKg: 15.0,
    baseLabel: 'Bar',
    isSymmetric: false,
    availablePlatesKg: standardPlatesKg,
    availablePlatesLb: standardPlatesLb,
  );

  static const PlateEquipmentProfile _plateLoadedMachineProfile =
      PlateEquipmentProfile(
    isPlateLoaded: true,
    defaultBaseWeightKg: 25.0,
    baseLabel: 'Carriage',
    isSymmetric: true,
    availablePlatesKg: standardPlatesKg,
    availablePlatesLb: standardPlatesLb,
  );

  static const PlateEquipmentProfile _isoLateralProfile = PlateEquipmentProfile(
    isPlateLoaded: true,
    defaultBaseWeightKg: 10.0,
    baseLabel: 'Arms',
    isSymmetric: true,
    availablePlatesKg: standardPlatesKg,
    availablePlatesLb: standardPlatesLb,
  );

  /// Built-in catalog exercise IDs that have explicit plate-loading profiles.
  static const Map<String, PlateEquipmentProfile> _builtInProfiles = {
    'ex_leg_press': _legPressSledProfile,
    'ex_calf_press': _legPressSledProfile,
    'ex_hack_squat': _hackSquatSledProfile,
    'ex_pendulum_squat': _pendulumCarriageProfile,
    'ex_seated_calf_raise': _seatedCalfLeverProfile,
    'ex_t_bar_row': _tBarProfile,
    'ex_skull_crusher': _ezBarProfile,
    'ex_ez_bar_curl': _ezBarProfile,
    'ex_iso_lateral_back_row': _isoLateralProfile,
  };

  /// Classifies [exercise] as plate-loaded or non-plate-loaded and returns its
  /// commercial-gym base-weight & plate-loading profile.
  static PlateEquipmentProfile profileFor(Exercise exercise) {
    final builtIn = _builtInProfiles[exercise.id];
    if (builtIn != null) return builtIn;

    // Non-plate-loaded equipment classes are never plate-loaded.
    if (exercise.equipment == EquipmentType.dumbbell ||
        exercise.equipment == EquipmentType.kettlebell ||
        exercise.equipment == EquipmentType.cable ||
        exercise.equipment == EquipmentType.bodyweight ||
        exercise.equipment == EquipmentType.band ||
        exercise.equipment == EquipmentType.cardioMachine) {
      return _nonPlateProfile;
    }

    final lower = exercise.name.toLowerCase();

    // Smith machine (may be categorized as machine or barbell).
    if (lower.contains('smith')) {
      return _smithBarProfile;
    }

    // EZ-Bar lifts.
    if (lower.contains('ez-bar') || lower.contains('ez bar')) {
      return _ezBarProfile;
    }

    // T-Bar / Landmine (single-peg).
    if (lower.contains('t-bar') ||
        lower.contains('t bar') ||
        lower.contains('landmine')) {
      return _tBarProfile;
    }

    // 45° Leg Press / Calf Press sleds.
    if (lower.contains('leg press') || lower.contains('calf press')) {
      return _legPressSledProfile;
    }

    // Seated calf raise (single-peg lever).
    if (lower.contains('seated calf')) {
      return _seatedCalfLeverProfile;
    }

    // Hack squat / pendulum squat.
    if (lower.contains('hack squat')) {
      return _hackSquatSledProfile;
    }
    if (lower.contains('pendulum')) {
      return _pendulumCarriageProfile;
    }

    // Iso-lateral / Hammer Strength / explicit plate-loaded machines.
    if (lower.contains('iso-lateral') || lower.contains('iso lateral')) {
      return _isoLateralProfile;
    }
    if (lower.contains('plate-loaded') ||
        lower.contains('plate loaded') ||
        lower.contains('hammer strength') ||
        lower.contains('belt squat')) {
      return _plateLoadedMachineProfile;
    }

    // All remaining barbell exercises default to standard 20 kg Olympic bar.
    if (exercise.equipment == EquipmentType.barbell) {
      if (lower.contains('trap bar') || lower.contains('hex bar')) {
        return const PlateEquipmentProfile(
          isPlateLoaded: true,
          defaultBaseWeightKg: 25.0,
          baseLabel: 'Trap Bar',
          isSymmetric: true,
          availablePlatesKg: standardPlatesKg,
          availablePlatesLb: standardPlatesLb,
        );
      }
      return _olympicBarProfile;
    }

    // Selectorized / pin-loaded machines (e.g. leg extension, pec deck,
    // cable/pin chest press) are NOT plate-loaded.
    return _nonPlateProfile;
  }

  /// True when [exercise] uses removable weight plates and a configurable base
  /// weight (sled, bar, Smith bar, lever, carriage).
  static bool isPlateLoaded(Exercise exercise) =>
      profileFor(exercise).isPlateLoaded;

  /// Resolves the active base weight in kg for [exercise], checking
  /// [overrideBaseWeightKg], then [customBaseWeightsKg], then commercial-gym
  /// defaults. Returns `0.0` for non-plate-loaded exercises.
  static double effectiveBaseWeightKg(
    Exercise exercise, {
    double? overrideBaseWeightKg,
    Map<String, double>? customBaseWeightsKg,
  }) {
    final profile = profileFor(exercise);
    if (!profile.isPlateLoaded) return 0.0;
    if (overrideBaseWeightKg != null && overrideBaseWeightKg.isFinite) {
      return sanitizeBaseWeightKg(overrideBaseWeightKg);
    }
    final configured = customBaseWeightsKg?[exercise.id];
    if (configured != null && configured.isFinite) {
      return sanitizeBaseWeightKg(configured);
    }
    return profile.defaultBaseWeightKg;
  }

  /// Exact minimum-plate dynamic programming solver for a single side (or
  /// single peg). Returns the minimum-count plate list sorted descending, or
  /// `null` if [targetPerSide] cannot be formed exactly from [plates].
  ///
  /// Strictly dominates naive greedy on non-canonical plate sets (e.g.
  /// standard lb plates `[45, 35, 25, 10, 5, 2.5]` for 60 lb -> `[35, 25]`
  /// [2 plates] instead of greedy `[45, 10, 5]` [3 plates]).
  static List<double>? exactMinimumPlates(
    double targetPerSide, {
    List<double> plates = standardPlatesKg,
    double maxPerSide = maxLoadableWeightKg,
  }) {
    if (!targetPerSide.isFinite || targetPerSide < -1e-6) return null;
    if (targetPerSide <= 1e-6) return const [];
    final safeMax = math.max(maxPerSide, targetPerSide + 1.0);
    final table = _tableFor(plates, safeMax);
    final scaled = targetPerSide * table.scale;
    final units = scaled.round();
    if ((scaled - units).abs() > 1e-4) return null;
    return table.reconstruct(units);
  }

  /// Snaps [targetTotalKg] to the closest achievable plate-loaded total weight
  /// `baseWeightKg + loadedPlates`, floored at [baseWeightKg] and capped at
  /// [maxTotalKg].
  ///
  /// Exact distance ties are always broken in favor of **fewer total plates**
  /// (and then the lower weight if still tied). Guaranteed monotonically
  /// non-decreasing in [targetTotalKg].
  static double snapWeightKg(
    double targetTotalKg, {
    required double baseWeightKg,
    required bool isSymmetric,
    List<double> plates = standardPlatesKg,
    double maxTotalKg = maxLoadableWeightKg,
    double maxBaseWeight = maxBaseWeightKg,
  }) {
    final base = sanitizeBaseWeightKg(baseWeightKg, maxBaseWeight: maxBaseWeight);
    final ceiling = math.max(base, maxTotalKg.isFinite ? maxTotalKg : maxLoadableWeightKg);
    if (!targetTotalKg.isFinite || targetTotalKg <= base) return base;
    final clampedTarget = targetTotalKg.clamp(base, ceiling);
    final factor = isSymmetric ? 2.0 : 1.0;
    final maxPerSide = (ceiling - base) / factor;
    if (maxPerSide <= 0) return base;

    final table = _tableFor(plates, maxPerSide);
    final maxUnits = math.min(
      table.maxUnits,
      (maxPerSide * table.scale + 1e-6).floor(),
    );
    final targetPerSide = (clampedTarget - base) / factor;
    final scaledTarget = targetPerSide * table.scale;
    final floorUnits = (scaledTarget + 1e-9).floor().clamp(0, maxUnits);
    final ceilUnits = (scaledTarget - 1e-9).ceil().clamp(0, maxUnits);

    // Search outward from floorUnits / ceilUnits to find the nearest
    // achievable lower (<= target) and upper (>= target) states without
    // off-by-one rounding skips on adjacent achievable units.
    int? lowerUnits;
    for (var u = floorUnits; u >= 0; u--) {
      if (table.isAchievable(u)) {
        lowerUnits = u;
        break;
      }
    }
    int? upperUnits;
    for (var u = ceilUnits; u <= maxUnits; u++) {
      if (table.isAchievable(u)) {
        upperUnits = u;
        break;
      }
    }

    if (lowerUnits == null && upperUnits == null) return base;
    if (lowerUnits == null) {
      return double.parse(
        (base + factor * (upperUnits! / table.scale)).toStringAsFixed(2),
      );
    }
    if (upperUnits == null) {
      return double.parse(
        (base + factor * (lowerUnits / table.scale)).toStringAsFixed(2),
      );
    }

    final lowerTotal = base + factor * (lowerUnits / table.scale);
    final upperTotal = base + factor * (upperUnits / table.scale);
    final lowerDiff = (clampedTarget - lowerTotal).abs();
    final upperDiff = (upperTotal - clampedTarget).abs();

    if ((lowerDiff - upperDiff).abs() < 1e-6) {
      // Exact tie: pick the load requiring fewer total plates!
      final lowerCount = table.minCount[lowerUnits];
      final upperCount = table.minCount[upperUnits];
      final chosen = upperCount < lowerCount ? upperTotal : lowerTotal;
      return double.parse(chosen.toStringAsFixed(2));
    }
    final chosen = lowerDiff < upperDiff ? lowerTotal : upperTotal;
    return double.parse(chosen.toStringAsFixed(2));
  }

  /// Snaps [targetTotalKg] DOWN to the largest achievable total weight
  /// `<= targetTotalKg`, floored at [baseWeightKg].
  static double snapDownWeightKg(
    double targetTotalKg, {
    required double baseWeightKg,
    required bool isSymmetric,
    List<double> plates = standardPlatesKg,
    double maxTotalKg = maxLoadableWeightKg,
    double maxBaseWeight = maxBaseWeightKg,
  }) {
    final base =
        sanitizeBaseWeightKg(baseWeightKg, maxBaseWeight: maxBaseWeight);
    final ceiling = math.max(base, maxTotalKg.isFinite ? maxTotalKg : maxLoadableWeightKg);
    if (!targetTotalKg.isFinite || targetTotalKg <= base) return base;
    final clampedTarget = targetTotalKg.clamp(base, ceiling);
    final factor = isSymmetric ? 2.0 : 1.0;
    final maxPerSide = (ceiling - base) / factor;
    if (maxPerSide <= 0) return base;

    final table = _tableFor(plates, maxPerSide);
    final maxUnits = math.min(
      table.maxUnits,
      (((clampedTarget - base) / factor) * table.scale + 1e-6).floor(),
    );
    for (var u = maxUnits; u >= 0; u--) {
      if (table.isAchievable(u)) {
        return double.parse(
          (base + factor * (u / table.scale)).toStringAsFixed(2),
        );
      }
    }
    return base;
  }

  /// Steps [currentTotalKg] UP to the next strictly heavier achievable plate
  /// load (capped at [maxTotalKg]). Strictly monotonic.
  static double stepUpWeightKg(
    double currentTotalKg, {
    required double baseWeightKg,
    required bool isSymmetric,
    List<double> plates = standardPlatesKg,
    double maxTotalKg = maxLoadableWeightKg,
    double maxBaseWeight = maxBaseWeightKg,
  }) {
    final base =
        sanitizeBaseWeightKg(baseWeightKg, maxBaseWeight: maxBaseWeight);
    final ceiling = math.max(base, maxTotalKg.isFinite ? maxTotalKg : maxLoadableWeightKg);
    final snapped = snapWeightKg(
      currentTotalKg,
      baseWeightKg: base,
      isSymmetric: isSymmetric,
      plates: plates,
      maxTotalKg: ceiling,
      maxBaseWeight: maxBaseWeight,
    );
    final factor = isSymmetric ? 2.0 : 1.0;
    final maxPerSide = (ceiling - base) / factor;
    if (maxPerSide <= 0) return snapped;

    final table = _tableFor(plates, maxPerSide);
    final currentUnits =
        (((snapped - base) / factor) * table.scale).round().clamp(0, table.maxUnits);
    final maxUnits = math.min(
      table.maxUnits,
      (maxPerSide * table.scale + 1e-6).floor(),
    );
    for (var u = currentUnits + 1; u <= maxUnits; u++) {
      if (table.isAchievable(u)) {
        return double.parse(
          (base + factor * (u / table.scale)).toStringAsFixed(2),
        );
      }
    }
    return snapped;
  }

  /// Steps [currentTotalKg] DOWN to the next strictly lighter achievable plate
  /// load, floored at [baseWeightKg]. Strictly monotonic.
  static double stepDownWeightKg(
    double currentTotalKg, {
    required double baseWeightKg,
    required bool isSymmetric,
    List<double> plates = standardPlatesKg,
    double maxTotalKg = maxLoadableWeightKg,
    double maxBaseWeight = maxBaseWeightKg,
  }) {
    final base =
        sanitizeBaseWeightKg(baseWeightKg, maxBaseWeight: maxBaseWeight);
    final ceiling = math.max(base, maxTotalKg.isFinite ? maxTotalKg : maxLoadableWeightKg);
    final snapped = snapWeightKg(
      currentTotalKg,
      baseWeightKg: base,
      isSymmetric: isSymmetric,
      plates: plates,
      maxTotalKg: ceiling,
      maxBaseWeight: maxBaseWeight,
    );
    if (snapped <= base + 1e-6) return base;

    final factor = isSymmetric ? 2.0 : 1.0;
    final maxPerSide = (ceiling - base) / factor;
    final table = _tableFor(plates, maxPerSide);
    final currentUnits =
        (((snapped - base) / factor) * table.scale).round().clamp(0, table.maxUnits);
    for (var u = currentUnits - 1; u >= 0; u--) {
      if (table.isAchievable(u)) {
        return double.parse(
          (base + factor * (u / table.scale)).toStringAsFixed(2),
        );
      }
    }
    return base;
  }

  /// Computes the exact minimum-plate [PlateLoadPlan] for [targetTotalKg] on a
  /// machine/bar with [baseWeightKg].
  ///
  /// - Floors at [baseWeightKg] (`targetTotalKg <= baseWeightKg` -> 0 plates).
  /// - Exact distance ties always pick fewer total plates.
  /// - Also evaluates whether an ergonomic alternative within
  ///   `min(maxErgonomicDeltaKg, targetTotalKg * ergonomicTolerancePct)` exists
  ///   that saves plates; when [preferErgonomic] is true, returns that cleaner
  ///   load directly, otherwise attaches it as [PlateLoadPlan.ergonomicAlternative].
  static PlateLoadPlan optimizeLoad({
    required double targetTotalKg,
    required double baseWeightKg,
    required bool isSymmetric,
    String baseLabel = 'Bar',
    List<double> plates = standardPlatesKg,
    String unitLabel = 'kg',
    double maxTotalKg = maxLoadableWeightKg,
    double? maxBaseWeight,
    bool preferErgonomic = false,
    double ergonomicTolerancePct = 0.015,
    double maxErgonomicDeltaKg = 3.0,
  }) {
    final effectiveMaxBase = maxBaseWeight ??
        (unitLabel.toLowerCase() == 'lb'
            ? maxBaseWeightKg * 2.5
            : maxBaseWeightKg);
    final base =
        sanitizeBaseWeightKg(baseWeightKg, maxBaseWeight: effectiveMaxBase);
    final ceiling = math.max(base, maxTotalKg.isFinite ? maxTotalKg : maxLoadableWeightKg);
    final safeTarget = targetTotalKg.isFinite
        ? double.parse(targetTotalKg.clamp(0.0, ceiling).toStringAsFixed(2))
        : base;
    final factor = isSymmetric ? 2.0 : 1.0;
    final validPlates = plates
        .where((p) => p.isFinite)
        .map((p) => double.parse(p.toStringAsFixed(2)))
        .where((p) => p > 0)
        .toList();
    final minPlate = validPlates.isEmpty ? 0.0 : validPlates.reduce(math.min);
    final step = minPlate * factor;

    if (safeTarget <= base || validPlates.isEmpty) {
      return PlateLoadPlan(
        targetWeightKg: safeTarget,
        totalWeightKg: base,
        baseWeightKg: base,
        baseLabel: baseLabel,
        isSymmetric: isSymmetric,
        platesPerSide: const [],
        plateStepKg: step,
        unitLabel: unitLabel,
      );
    }

    final maxPerSide = (ceiling - base) / factor;
    final table = _tableFor(validPlates, maxPerSide);
    final closestTotal = snapWeightKg(
      safeTarget,
      baseWeightKg: base,
      isSymmetric: isSymmetric,
      plates: validPlates,
      maxTotalKg: ceiling,
      maxBaseWeight: effectiveMaxBase,
    );
    final closestUnits = (((closestTotal - base) / factor) * table.scale)
        .round()
        .clamp(0, table.maxUnits);
    final closestPlates = table.reconstruct(closestUnits) ?? const <double>[];
    final closestCount = closestPlates.length;

    // Scan within ergonomic tolerance for a strictly-fewer-plate alternative.
    final tolTotal = math.min(
      maxErgonomicDeltaKg,
      safeTarget * ergonomicTolerancePct,
    );
    final minTotal = math.max(base, safeTarget - tolTotal);
    final maxTotal = math.min(ceiling, safeTarget + tolTotal);
    final minU =
        (((minTotal - base) / factor) * table.scale - 1e-6).ceil().clamp(0, table.maxUnits);
    final maxU =
        (((maxTotal - base) / factor) * table.scale + 1e-6).floor().clamp(0, table.maxUnits);

    int? bestErgUnits;
    var bestErgCount = closestCount;
    var bestErgDiff = double.infinity;

    for (var u = minU; u <= maxU; u++) {
      if (!table.isAchievable(u) || u == closestUnits) continue;
      final count = table.minCount[u];
      if (count >= closestCount) continue;
      final candTotal = base + factor * (u / table.scale);
      final diff = (candTotal - safeTarget).abs();
      if (diff > tolTotal + 1e-6) continue;
      if (count < bestErgCount ||
          (count == bestErgCount && diff < bestErgDiff - 1e-6)) {
        bestErgCount = count;
        bestErgDiff = diff;
        bestErgUnits = u;
      }
    }

    PlateLoadPlan? ergonomicPlan;
    if (bestErgUnits != null) {
      final ergTotal = double.parse(
        (base + factor * (bestErgUnits / table.scale)).toStringAsFixed(2),
      );
      final ergPlates = table.reconstruct(bestErgUnits) ?? const <double>[];
      ergonomicPlan = PlateLoadPlan(
        targetWeightKg: safeTarget,
        totalWeightKg: ergTotal,
        baseWeightKg: base,
        baseLabel: baseLabel,
        isSymmetric: isSymmetric,
        platesPerSide: ergPlates,
        plateStepKg: step,
        unitLabel: unitLabel,
      );
    }

    if (preferErgonomic && ergonomicPlan != null) {
      return ergonomicPlan;
    }

    return PlateLoadPlan(
      targetWeightKg: safeTarget,
      totalWeightKg: closestTotal,
      baseWeightKg: base,
      baseLabel: baseLabel,
      isSymmetric: isSymmetric,
      platesPerSide: closestPlates,
      plateStepKg: step,
      unitLabel: unitLabel,
      ergonomicAlternative: ergonomicPlan,
    );
  }

  /// Convenience wrapper that resolves [exercise]'s profile & effective base
  /// weight and computes its optimal [PlateLoadPlan], returning `null` for
  /// non-plate-loaded exercises (dumbbells, cables, bodyweight, pin stacks).
  static PlateLoadPlan? optimizeForExercise(
    Exercise exercise,
    double targetTotalKg, {
    double? baseWeightKg,
    Map<String, double>? customBaseWeightsKg,
    bool preferErgonomic = false,
  }) {
    final profile = profileFor(exercise);
    if (!profile.isPlateLoaded) return null;
    final effectiveBase = effectiveBaseWeightKg(
      exercise,
      overrideBaseWeightKg: baseWeightKg,
      customBaseWeightsKg: customBaseWeightsKg,
    );
    return optimizeLoad(
      targetTotalKg: targetTotalKg,
      baseWeightKg: effectiveBase,
      isSymmetric: profile.isSymmetric,
      baseLabel: profile.baseLabel,
      plates: profile.availablePlatesKg,
      preferErgonomic: preferErgonomic,
    );
  }
}

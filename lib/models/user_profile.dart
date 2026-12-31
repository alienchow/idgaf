import 'package:flutter/foundation.dart';

enum BiologicalSex {
  male('Male'),
  female('Female');

  const BiologicalSex(this.label);
  final String label;

  static BiologicalSex fromName(String? value) {
    return BiologicalSex.values.firstWhere(
      (e) => e.name == value,
      orElse: () => BiologicalSex.male,
    );
  }
}

enum EthnicGroup {
  eastSoutheastAsian('East / Southeast Asian'),
  southAsian('South Asian'),
  caucasian('Caucasian / White'),
  blackAfrican('Black / African Descent'),
  hispanicLatino('Hispanic / Latino'),
  other('Other / Mixed');

  const EthnicGroup(this.label);
  final String label;

  /// WHO Asia-Pacific cardiometabolic BMI & BF% cutoffs.
  bool get usesAsianCutoffs =>
      this == EthnicGroup.eastSoutheastAsian || this == EthnicGroup.southAsian;

  static EthnicGroup fromName(String? value) {
    return EthnicGroup.values.firstWhere(
      (e) => e.name == value,
      orElse: () => EthnicGroup.other,
    );
  }
}

enum PhysiqueGoalPreset {
  healthy('Just Be Healthy'),
  athletic('Lean & Athletic'),
  jacked('Jacked / Muscular'),
  strength('Strength / Powerbuilding'),
  custom('Custom Goal');

  const PhysiqueGoalPreset(this.label);
  final String label;

  static PhysiqueGoalPreset fromName(String? value) {
    return PhysiqueGoalPreset.values.firstWhere(
      (e) => e.name == value,
      orElse: () => PhysiqueGoalPreset.healthy,
    );
  }
}

/// Canonical injury / joint contraindication patterns enforced as hard filters
/// across Coach AI gap recommendations, plateau swaps, and busy-gym backups.
enum ContraindicationPattern {
  noDeepSquat(
    'no_deep_squat',
    'No Deep Squat',
    'Excludes deep knee/hip flexion squats (Back Squat, Split Squat, Hack/Pendulum Squat).',
  ),
  noHeavyHinge(
    'no_heavy_hinge',
    'No Heavy Hinge',
    'Excludes heavy lumbar-loaded hinges (Deadlift, RDL, Barbell Row, KB Swing).',
  ),
  noOverheadPress(
    'no_overhead_press',
    'No Overhead Press',
    'Excludes vertical overhead pressing (OHP, Seated DB Press, Arnold Press).',
  ),
  noAxialLoad(
    'no_axial_load',
    'No Axial Spine Load',
    'Excludes heavy axial spinal compression (Back Squat, Deadlift, Standing OHP).',
  ),
  noKneeShear(
    'no_knee_shear',
    'No High Knee Shear',
    'Excludes high patellar-tendon shear lifts (Split Squat, Leg Extension, Deep Squats).',
  ),
  noDipShoulderExtension(
    'no_dip_shoulder_extension',
    'No Dips / Deep Shoulder Ext.',
    'Excludes loaded deep shoulder extension (Weighted Dips).',
  );

  const ContraindicationPattern(this.id, this.label, this.description);

  final String id;
  final String label;
  final String description;

  static const Set<String> allIds = {
    'no_deep_squat',
    'no_heavy_hinge',
    'no_overhead_press',
    'no_axial_load',
    'no_knee_shear',
    'no_dip_shoulder_extension',
  };

  static ContraindicationPattern? fromId(String? raw) {
    if (raw == null) return null;
    final clean = raw.trim().toLowerCase();
    for (final p in ContraindicationPattern.values) {
      if (p.id == clean || p.name.toLowerCase() == clean) return p;
    }
    return null;
  }
}

List<String> _sanitizeStringList(Iterable<String> raw, {int maxItems = 100}) {
  final out = <String>[];
  final seen = <String>{};
  for (final item in raw) {
    if (out.length >= maxItems) break;
    final clean = item.trim();
    if (clean.isEmpty || clean.length > 64) continue;
    if (clean.contains(RegExp(r'[\x00-\x1F\x7F]'))) continue;
    if (seen.add(clean)) {
      out.add(clean);
    }
  }
  return List.unmodifiable(out);
}

/// Anatomical body regions tracked by the Temporary Injury & Joint-Loading Engine.
enum BodyRegion {
  wrist('Wrist', true),
  elbow('Elbow', true),
  shoulder('Shoulder', true),
  neckUpperBack('Neck / Upper Back', false),
  lowerBack('Lower Back', false),
  hip('Hip Joint', true),
  knee('Knee', true),
  ankle('Ankle', true);

  const BodyRegion(this.label, this.isLateralized);

  final String label;

  /// False for midline regions (`lowerBack`, `neckUpperBack`); true for paired
  /// left/right joints.
  final bool isLateralized;

  static BodyRegion? fromNameOrNull(String? raw) {
    if (raw == null) return null;
    final clean = raw.trim().toLowerCase();
    for (final r in BodyRegion.values) {
      if (r.name.toLowerCase() == clean ||
          r.label.toLowerCase() == clean ||
          (clean == 'lower_back' && r == BodyRegion.lowerBack) ||
          (clean == 'neck_upper_back' && r == BodyRegion.neckUpperBack)) {
        return r;
      }
    }
    return null;
  }

  static BodyRegion fromName(String? raw) =>
      fromNameOrNull(raw) ?? BodyRegion.lowerBack;
}

/// Laterality for a temporary [ActiveInjury]. Automatically normalized to
/// [InjurySide.bilateral] for non-lateralized midline regions.
enum InjurySide {
  left('Left'),
  right('Right'),
  bilateral('Both');

  const InjurySide(this.label);
  final String label;

  static InjurySide? fromNameOrNull(String? raw) {
    if (raw == null) return null;
    final clean = raw.trim().toLowerCase();
    for (final s in InjurySide.values) {
      if (s.name.toLowerCase() == clean || s.label.toLowerCase() == clean) {
        return s;
      }
    }
    return null;
  }

  static InjurySide fromName(String? raw) =>
      fromNameOrNull(raw) ?? InjurySide.bilateral;
}

/// Clinical NRS 1–10 pain/strain zone (Silbernagel 2007; Smith 2017 BJSM).
enum SeverityZone {
  mild('Mild (1–3)'),
  moderate('Moderate (4–6)'),
  severe('Severe (7–10)');

  const SeverityZone(this.label);
  final String label;
}

/// A temporary, reversible joint/tissue injury tracked in [UserProfile] to
/// dynamically modulate training loads, RIR, and exercise selection until
/// recovered.
@immutable
class ActiveInjury {
  ActiveInjury({
    required this.id,
    required this.region,
    InjurySide side = InjurySide.bilateral,
    required int severity,
    this.notes,
    required this.startedAt,
  })  : side = region.isLateralized ? side : InjurySide.bilateral,
        severity = severity.clamp(1, 10);

  final String id;
  final BodyRegion region;
  final InjurySide side;

  /// Numeric Rating Scale (1..10) pain / strain severity.
  final int severity;
  final String? notes;
  final DateTime startedAt;

  SeverityZone get severityZone {
    if (severity <= 3) return SeverityZone.mild;
    if (severity <= 6) return SeverityZone.moderate;
    return SeverityZone.severe;
  }

  String get displayLabel {
    final sidePrefix = region.isLateralized ? '${side.label} ' : '';
    return '$sidePrefix${region.label} ($severity/10)';
  }

  ActiveInjury copyWith({
    String? id,
    BodyRegion? region,
    InjurySide? side,
    int? severity,
    String? notes,
    bool clearNotes = false,
    DateTime? startedAt,
  }) {
    final nextRegion = region ?? this.region;
    return ActiveInjury(
      id: id ?? this.id,
      region: nextRegion,
      side: side ?? this.side,
      severity: severity ?? this.severity,
      notes: clearNotes ? null : (notes ?? this.notes),
      startedAt: startedAt ?? this.startedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'region': region.name,
        'side': side.name,
        'severity': severity,
        'severityZone': severityZone.name,
        if (notes != null && notes!.trim().isNotEmpty) 'notes': notes!.trim(),
        'startedAt': startedAt.toIso8601String(),
      };

  factory ActiveInjury.fromJson(Map<String, dynamic> json) {
    final region = BodyRegion.fromName(json['region'] as String?);
    final rawNotes = (json['notes'] as String?)?.trim();
    return ActiveInjury(
      id: (json['id'] as String?)?.trim().isNotEmpty == true
          ? (json['id'] as String).trim()
          : 'inj_${region.name}',
      region: region,
      side: InjurySide.fromName(json['side'] as String?),
      severity: ((json['severity'] as num?)?.toInt() ?? 4).clamp(1, 10),
      notes: rawNotes != null && rawNotes.isNotEmpty ? rawNotes : null,
      startedAt: DateTime.tryParse(json['startedAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ActiveInjury &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          region == other.region &&
          side == other.side &&
          severity == other.severity &&
          notes == other.notes;

  @override
  int get hashCode => Object.hash(id, region, side, severity, notes);
}

@immutable
class UserProfile {
  const UserProfile({
    this.age = 30,
    this.sex = BiologicalSex.male,
    this.ethnicity = EthnicGroup.other,
    this.heightCm = 175.0,
    this.goalPreset = PhysiqueGoalPreset.jacked,
    this.customTargetWeightKg,
    this.customTargetBodyFatPercent,
    this.customTargetSmmKg,
    this.excludedPatterns = const [],
    this.excludedExerciseIds = const [],
    this.activeInjuries = const [],
  });

  final int age;
  final BiologicalSex sex;
  final EthnicGroup ethnicity;
  final double heightCm;
  final PhysiqueGoalPreset goalPreset;
  final double? customTargetWeightKg;
  final double? customTargetBodyFatPercent;
  final double? customTargetSmmKg;

  /// Movement / joint contraindication patterns (e.g. `no_deep_squat`,
  /// `no_heavy_hinge`, `no_overhead_press`, `no_axial_load`, `no_knee_shear`,
  /// `no_dip_shoulder_extension`) enforced as hard filters before any
  /// recommendation is generated.
  final List<String> excludedPatterns;

  /// Explicit exercise IDs permanently excluded from recommendations and
  /// busy-gym backups (e.g. `ex_bulgarian_split_squat`, `ex_barbell_deadlift`).
  final List<String> excludedExerciseIds;

  /// Temporary active injuries tracked with 1–10 NRS severity to dynamically
  /// modulate load, volume, RIR, and exercise selection until recovered.
  final List<ActiveInjury> activeInjuries;

  double get heightMeters => heightCm / 100.0;

  bool get hasExclusions =>
      excludedPatterns.isNotEmpty || excludedExerciseIds.isNotEmpty;

  bool get hasActiveInjuries => activeInjuries.isNotEmpty;

  UserProfile copyWith({
    int? age,
    BiologicalSex? sex,
    EthnicGroup? ethnicity,
    double? heightCm,
    PhysiqueGoalPreset? goalPreset,
    double? customTargetWeightKg,
    bool clearCustomWeight = false,
    double? customTargetBodyFatPercent,
    bool clearCustomBodyFat = false,
    double? customTargetSmmKg,
    bool clearCustomSmm = false,
    List<String>? excludedPatterns,
    List<String>? excludedExerciseIds,
    List<ActiveInjury>? activeInjuries,
  }) {
    final nextHeight = heightCm ?? this.heightCm;
    final nextCustomW =
        clearCustomWeight ? null : (customTargetWeightKg ?? this.customTargetWeightKg);
    final nextCustomBf = clearCustomBodyFat
        ? null
        : (customTargetBodyFatPercent ?? this.customTargetBodyFatPercent);
    final nextCustomSmm =
        clearCustomSmm ? null : (customTargetSmmKg ?? this.customTargetSmmKg);

    return UserProfile(
      age: (age ?? this.age).clamp(16, 95),
      sex: sex ?? this.sex,
      ethnicity: ethnicity ?? this.ethnicity,
      heightCm: nextHeight.isFinite ? nextHeight.clamp(120.0, 230.0) : this.heightCm,
      goalPreset: goalPreset ?? this.goalPreset,
      customTargetWeightKg: nextCustomW != null && nextCustomW.isFinite
          ? nextCustomW.clamp(30.0, 250.0)
          : null,
      customTargetBodyFatPercent: nextCustomBf != null && nextCustomBf.isFinite
          ? nextCustomBf.clamp(4.0, 50.0)
          : null,
      customTargetSmmKg: nextCustomSmm != null && nextCustomSmm.isFinite
          ? nextCustomSmm.clamp(10.0, 100.0)
          : null,
      excludedPatterns: excludedPatterns != null
          ? _sanitizeStringList(excludedPatterns)
          : this.excludedPatterns,
      excludedExerciseIds: excludedExerciseIds != null
          ? _sanitizeStringList(excludedExerciseIds)
          : this.excludedExerciseIds,
      activeInjuries: activeInjuries != null
          ? List.unmodifiable(activeInjuries.take(30))
          : this.activeInjuries,
    );
  }

  Map<String, dynamic> toJson() => {
        'age': age,
        'sex': sex.name,
        'ethnicity': ethnicity.name,
        'heightCm': heightCm,
        'goalPreset': goalPreset.name,
        if (customTargetWeightKg != null)
          'customTargetWeightKg': customTargetWeightKg,
        if (customTargetBodyFatPercent != null)
          'customTargetBodyFatPercent': customTargetBodyFatPercent,
        if (customTargetSmmKg != null) 'customTargetSmmKg': customTargetSmmKg,
        'excludedPatterns': excludedPatterns,
        'excludedExerciseIds': excludedExerciseIds,
        'activeInjuries': activeInjuries.map((i) => i.toJson()).toList(),
      };

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final rawHeight = (json['heightCm'] as num?)?.toDouble() ?? 175.0;
    final rawCustomW = (json['customTargetWeightKg'] as num?)?.toDouble();
    final rawCustomBf = (json['customTargetBodyFatPercent'] as num?)?.toDouble();
    final rawCustomSmm = (json['customTargetSmmKg'] as num?)?.toDouble();
    final rawPatterns = (json['excludedPatterns'] as List<dynamic>? ?? const [])
        .whereType<String>();
    final rawExIds = (json['excludedExerciseIds'] as List<dynamic>? ?? const [])
        .whereType<String>();
    final rawInjuries = (json['activeInjuries'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ActiveInjury.fromJson)
        .take(30)
        .toList();

    return UserProfile(
      age: ((json['age'] as num?)?.toInt() ?? 30).clamp(16, 95),
      sex: BiologicalSex.fromName(json['sex'] as String?),
      ethnicity: EthnicGroup.fromName(json['ethnicity'] as String?),
      heightCm: rawHeight.isFinite ? rawHeight.clamp(120.0, 230.0) : 175.0,
      goalPreset: PhysiqueGoalPreset.fromName(json['goalPreset'] as String?),
      customTargetWeightKg: rawCustomW != null && rawCustomW.isFinite
          ? rawCustomW.clamp(30.0, 250.0)
          : null,
      customTargetBodyFatPercent: rawCustomBf != null && rawCustomBf.isFinite
          ? rawCustomBf.clamp(4.0, 50.0)
          : null,
      customTargetSmmKg: rawCustomSmm != null && rawCustomSmm.isFinite
          ? rawCustomSmm.clamp(10.0, 100.0)
          : null,
      excludedPatterns: _sanitizeStringList(rawPatterns),
      excludedExerciseIds: _sanitizeStringList(rawExIds),
      activeInjuries: List.unmodifiable(rawInjuries),
    );
  }
}

@immutable
class PhysiqueTargets {
  const PhysiqueTargets({
    required this.profile,
    required this.targetWeightKg,
    required this.targetBodyFatPercent,
    required this.targetLeanMassKg,
    required this.targetSmmKg,
    required this.targetFfmi,
    required this.healthyBmiMin,
    required this.healthyBmiMax,
    required this.overweightBmiMin,
    required this.obeseBmiMin,
    required this.healthyWeightMinKg,
    required this.healthyWeightMaxKg,
    required this.healthyBodyFatMin,
    required this.healthyBodyFatMax,
    required this.presetBodyFatMin,
    required this.presetBodyFatMax,
    required this.headlineSummary,
    required this.rationale,
    required this.scientificCitations,
  });

  final UserProfile profile;
  final double targetWeightKg;
  final double targetBodyFatPercent;
  final double targetLeanMassKg;
  final double targetSmmKg;
  final double targetFfmi;
  final double healthyBmiMin;
  final double healthyBmiMax;
  final double overweightBmiMin;
  final double obeseBmiMin;
  final double healthyWeightMinKg;
  final double healthyWeightMaxKg;
  final double healthyBodyFatMin;
  final double healthyBodyFatMax;
  final double presetBodyFatMin;
  final double presetBodyFatMax;
  final String headlineSummary;
  final String rationale;
  final List<String> scientificCitations;

  Map<String, dynamic> toJson() => {
        'profile': profile.toJson(),
        'targetWeightKg': targetWeightKg,
        'targetBodyFatPercent': targetBodyFatPercent,
        'targetLeanMassKg': targetLeanMassKg,
        'targetSmmKg': targetSmmKg,
        'targetFfmi': targetFfmi,
        'healthyBmiRange': [healthyBmiMin, healthyBmiMax],
        'overweightBmiMin': overweightBmiMin,
        'obeseBmiMin': obeseBmiMin,
        'healthyWeightRangeKg': [healthyWeightMinKg, healthyWeightMaxKg],
        'healthyBodyFatRangePercent': [healthyBodyFatMin, healthyBodyFatMax],
        'presetBodyFatRangePercent': [presetBodyFatMin, presetBodyFatMax],
        'headlineSummary': headlineSummary,
        'rationale': rationale,
        'scientificCitations': scientificCitations,
      };
}

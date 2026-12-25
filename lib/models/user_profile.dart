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
  });

  final int age;
  final BiologicalSex sex;
  final EthnicGroup ethnicity;
  final double heightCm;
  final PhysiqueGoalPreset goalPreset;
  final double? customTargetWeightKg;
  final double? customTargetBodyFatPercent;
  final double? customTargetSmmKg;

  double get heightMeters => heightCm / 100.0;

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
      };

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final rawHeight = (json['heightCm'] as num?)?.toDouble() ?? 175.0;
    final rawCustomW = (json['customTargetWeightKg'] as num?)?.toDouble();
    final rawCustomBf = (json['customTargetBodyFatPercent'] as num?)?.toDouble();
    final rawCustomSmm = (json['customTargetSmmKg'] as num?)?.toDouble();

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

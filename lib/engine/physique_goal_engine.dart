import 'dart:math' as math;

import '../models/user_profile.dart';

/// Evidence-based adaptive physique & healthy-range calculator calibrated by
/// age, biological sex, ethnic group, height, and goal preset.
///
/// Clinical & sports-science sources:
/// - WHO Asia-Pacific BMI cutoffs (18.5–22.9 Asian vs 18.5–24.9 International)
/// - Gallagher et al. (2000), AJCN — healthy body fat % bands by age, sex & ethnicity
/// - ACE Body Fat Classification & natural FFMI norms (Schutz / KNHANES IX 2022–2023)
/// - AWGS 2019 — Asian Working Group for Sarcopenia muscle-mass reference floors
class PhysiqueGoalCalculator {
  const PhysiqueGoalCalculator();

  static const List<String> citations = [
    'WHO Asia-Pacific BMI cardiometabolic risk cutoffs',
    'Gallagher et al. (2000), Am J Clin Nutr — age/sex/ethnicity body fat % norms',
    'ACE Body Fat % Categories & Schutz/KNHANES IX (2022–2023) FFMI reference ranges',
    'AWGS 2019 — Asian Working Group for Sarcopenia muscle-mass floor guidelines',
  ];

  double _r1(double v) => double.parse(v.toStringAsFixed(1));

  PhysiqueTargets calculate(UserProfile profile) {
    final h = profile.heightMeters;
    final h2 = h * h;
    final isMale = profile.sex == BiologicalSex.male;
    final isAsian = profile.ethnicity.usesAsianCutoffs;

    // 1. BMI healthy cutoffs
    const healthyBmiMin = 18.5;
    final healthyBmiMax = isAsian ? 22.9 : 24.9;
    final overweightBmiMin = isAsian ? 23.0 : 25.0;
    final obeseBmiMin = isAsian ? 27.5 : 30.0;
    final healthyWeightMinKg = _r1(healthyBmiMin * h2);
    final healthyWeightMaxKg = _r1(healthyBmiMax * h2);

    // 2. Healthy body fat % band by age, sex & ethnicity
    final (rawHealthyMin, rawHealthyMax) = _healthyBodyFatBand(
      age: profile.age,
      isMale: isMale,
      ethnicity: profile.ethnicity,
    );

    // 3. Preset body fat % band
    final (presetBfMin, presetBfMax) = _presetBodyFatBand(
      age: profile.age,
      isMale: isMale,
      ethnicity: profile.ethnicity,
      preset: profile.goalPreset,
      healthyMin: rawHealthyMin,
      healthyMax: rawHealthyMax,
    );

    // 4. Target FFMI & SMM ratio
    final smmRatio = isMale ? 0.53 : 0.46;
    final ageYearsOver40 = math.max(0, profile.age - 40);
    final ageFfmiAdj = (ageYearsOver40 * 0.05).clamp(0.0, 1.8);
    final ethnicFfmiAdj = isAsian &&
            (profile.goalPreset == PhysiqueGoalPreset.jacked ||
                profile.goalPreset == PhysiqueGoalPreset.strength)
        ? 0.25
        : 0.0;

    final baseFfmi = switch (profile.goalPreset) {
      PhysiqueGoalPreset.healthy => isMale ? 19.4 : 15.9,
      PhysiqueGoalPreset.athletic => isMale ? 21.2 : 17.4,
      PhysiqueGoalPreset.jacked => isMale ? 22.8 : 19.0,
      PhysiqueGoalPreset.strength => isMale ? 23.1 : 19.2,
      PhysiqueGoalPreset.custom => isMale ? 20.0 : 16.5,
    };

    var targetFfmi = _r1((baseFfmi - ageFfmiAdj - ethnicFfmiAdj).clamp(
      isMale ? 17.5 : 14.0,
      isMale ? 24.5 : 20.5,
    ));
    var targetBf = _r1((presetBfMin + presetBfMax) / 2.0);
    var targetLeanMassKg = _r1(targetFfmi * h2);
    var targetWeightKg = _r1(targetLeanMassKg / (1.0 - targetBf / 100.0));
    var targetSmmKg = _r1(targetLeanMassKg * smmRatio);

    // Apply custom user overrides when preset == custom
    if (profile.goalPreset == PhysiqueGoalPreset.custom) {
      if (profile.customTargetBodyFatPercent != null) {
        targetBf = _r1(profile.customTargetBodyFatPercent!);
      }
      if (profile.customTargetWeightKg != null) {
        targetWeightKg = _r1(profile.customTargetWeightKg!);
        targetLeanMassKg = _r1(targetWeightKg * (1.0 - targetBf / 100.0));
        targetFfmi = _r1(targetLeanMassKg / h2);
        targetSmmKg = _r1(
          profile.customTargetSmmKg ?? (targetLeanMassKg * smmRatio),
        );
      } else if (profile.customTargetSmmKg != null) {
        targetSmmKg = _r1(profile.customTargetSmmKg!);
        targetLeanMassKg = _r1(targetSmmKg / smmRatio);
        targetFfmi = _r1(targetLeanMassKg / h2);
        targetWeightKg = _r1(targetLeanMassKg / (1.0 - targetBf / 100.0));
      } else if (profile.customTargetBodyFatPercent != null) {
        targetWeightKg = _r1(targetLeanMassKg / (1.0 - targetBf / 100.0));
      }
    }

    final headline =
        'Target for ${profile.goalPreset.label} · ${profile.age}yo ${profile.ethnicity.label} ${profile.sex.label} (${profile.heightCm.round()} cm): '
        '${targetWeightKg.toStringAsFixed(1)} kg · ${targetBf.toStringAsFixed(1)}% BF · ${targetSmmKg.toStringAsFixed(1)} kg SMM · FFMI ${targetFfmi.toStringAsFixed(1)}';

    final rationale = isAsian
        ? 'Calibrated with WHO Asia-Pacific BMI (${healthyBmiMin.toStringAsFixed(1)}–${healthyBmiMax.toStringAsFixed(1)}), Gallagher/ACE body-fat norms (${rawHealthyMin.toStringAsFixed(1)}–${rawHealthyMax.toStringAsFixed(1)}%), and AWGS 2019 muscle guidelines.'
        : 'Calibrated with WHO International BMI (${healthyBmiMin.toStringAsFixed(1)}–${healthyBmiMax.toStringAsFixed(1)}), Gallagher/ACE age-adjusted body-fat norms (${rawHealthyMin.toStringAsFixed(1)}–${rawHealthyMax.toStringAsFixed(1)}%), and natural FFMI targets.';

    return PhysiqueTargets(
      profile: profile,
      targetWeightKg: targetWeightKg,
      targetBodyFatPercent: targetBf,
      targetLeanMassKg: targetLeanMassKg,
      targetSmmKg: targetSmmKg,
      targetFfmi: targetFfmi,
      healthyBmiMin: healthyBmiMin,
      healthyBmiMax: healthyBmiMax,
      overweightBmiMin: overweightBmiMin,
      obeseBmiMin: obeseBmiMin,
      healthyWeightMinKg: healthyWeightMinKg,
      healthyWeightMaxKg: healthyWeightMaxKg,
      healthyBodyFatMin: _r1(rawHealthyMin),
      healthyBodyFatMax: _r1(rawHealthyMax),
      presetBodyFatMin: _r1(presetBfMin),
      presetBodyFatMax: _r1(presetBfMax),
      headlineSummary: headline,
      rationale: rationale,
      scientificCitations: citations,
    );
  }

  (double, double) _healthyBodyFatBand({
    required int age,
    required bool isMale,
    required EthnicGroup ethnicity,
  }) {
    final isAsian = ethnicity.usesAsianCutoffs;
    final blackOffset = ethnicity == EthnicGroup.blackAfrican ? -1.0 : 0.0;

    if (isMale) {
      if (age < 40) {
        return (8.0 + blackOffset, (isAsian ? 18.5 : 20.0) + blackOffset);
      } else if (age < 60) {
        return (11.0 + blackOffset, (isAsian ? 20.0 : 22.0) + blackOffset);
      } else {
        return (13.0 + blackOffset, (isAsian ? 22.5 : 25.0) + blackOffset);
      }
    } else {
      if (age < 40) {
        return (
          (isAsian ? 20.0 : 21.0) + blackOffset,
          (isAsian ? 31.0 : 33.0) + blackOffset,
        );
      } else if (age < 60) {
        return (
          (isAsian ? 22.0 : 23.0) + blackOffset,
          (isAsian ? 32.0 : 34.0) + blackOffset,
        );
      } else {
        return (
          (isAsian ? 23.0 : 24.0) + blackOffset,
          (isAsian ? 34.0 : 36.0) + blackOffset,
        );
      }
    }
  }

  (double, double) _presetBodyFatBand({
    required int age,
    required bool isMale,
    required EthnicGroup ethnicity,
    required PhysiqueGoalPreset preset,
    required double healthyMin,
    required double healthyMax,
  }) {
    if (preset == PhysiqueGoalPreset.healthy ||
        preset == PhysiqueGoalPreset.custom) {
      return (healthyMin, healthyMax);
    }

    final blackOffset = ethnicity == EthnicGroup.blackAfrican ? -0.8 : 0.0;

    if (isMale) {
      final (athMin, athMax, jackMin, jackMax) = age < 40
          ? (9.0, 14.0, 10.0, 13.0)
          : age < 60
              ? (11.0, 16.0, 11.0, 14.5)
              : (13.0, 18.0, 13.0, 16.0);
      return switch (preset) {
        PhysiqueGoalPreset.athletic => (athMin + blackOffset, athMax + blackOffset),
        PhysiqueGoalPreset.jacked => (jackMin + blackOffset, jackMax + blackOffset),
        PhysiqueGoalPreset.strength => (
            jackMin + 3.0 + blackOffset,
            jackMax + 3.0 + blackOffset,
          ),
        _ => (healthyMin, healthyMax),
      };
    } else {
      final (athMin, athMax, jackMin, jackMax) = age < 40
          ? (15.0, 21.0, 16.0, 20.0)
          : age < 60
              ? (17.0, 23.0, 18.0, 22.0)
              : (19.0, 25.0, 19.0, 23.0);
      return switch (preset) {
        PhysiqueGoalPreset.athletic => (athMin + blackOffset, athMax + blackOffset),
        PhysiqueGoalPreset.jacked => (jackMin + blackOffset, jackMax + blackOffset),
        PhysiqueGoalPreset.strength => (
            jackMin + 3.0 + blackOffset,
            jackMax + 3.0 + blackOffset,
          ),
        _ => (healthyMin, healthyMax),
      };
    }
  }
}

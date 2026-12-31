import 'package:flutter/foundation.dart';

import '../models/exercise.dart';
import '../models/user_profile.dart';

/// Evidence-based load, volume, RIR, and swap constraint computed by
/// [InjuryLoadEngine] for a specific [Exercise] given the user's temporary
/// [ActiveInjury] list.
@immutable
class InjuryAdjustment {
  const InjuryAdjustment({
    this.loadMultiplier = 1.0,
    this.setDelta = 0,
    this.minRir,
    this.blockProgression = false,
    this.avoidRecommended = false,
    this.triggeringInjury,
    this.stressLevel,
    this.headline = '',
    this.rationale = '',
    this.citation = '',
  });

  static const InjuryAdjustment none = InjuryAdjustment();

  final double loadMultiplier;
  final int setDelta;
  final int? minRir;
  final bool blockProgression;
  final bool avoidRecommended;
  final ActiveInjury? triggeringInjury;
  final JointStressLevel? stressLevel;
  final String headline;
  final String rationale;
  final String citation;

  bool get isAffected =>
      loadMultiplier < 0.999 ||
      setDelta != 0 ||
      blockProgression ||
      avoidRecommended;

  /// Compact banner cue for Active Workout / Coach AI surfaces.
  String? get bannerText => isAffected ? headline : null;

  Map<String, dynamic> toJson() => {
        'isAffected': isAffected,
        'loadMultiplier': loadMultiplier,
        'setDelta': setDelta,
        if (minRir != null) 'minRir': minRir,
        'blockProgression': blockProgression,
        'avoidRecommended': avoidRecommended,
        if (triggeringInjury != null)
          'triggeringInjury': triggeringInjury!.toJson(),
        if (stressLevel != null) 'stressLevel': stressLevel!.name,
        if (headline.isNotEmpty) 'headline': headline,
        if (rationale.isNotEmpty) 'rationale': rationale,
        if (citation.isNotEmpty) 'citation': citation,
      };
}

/// Peer-reviewed Temporary Injury & Joint-Loading Engine.
///
/// Grounded in:
/// - Pain-Monitoring Model (Silbernagel et al., 2007; Smith et al., 2017, BJSM)
/// - Low Back Pain Network Meta-Analysis (Owen et al., 2020, BJSM, 82 RCTs;
///   Archives of Physiotherapy, 2025, 13 RCTs)
/// - Hip-Related Pain / FAI Consensus (Kemp et al., 2020, BJSM)
/// - Tendinopathy Load-Dose Meta-Analysis (BJSM, 2023; Karanasios et al., 2021)
class InjuryLoadEngine {
  const InjuryLoadEngine._();

  static const List<String> scientificCitations = [
    'Silbernagel et al. (2007) & Smith et al. (2017), BJSM — Pain-Monitoring Model for safe loading under mild discomfort',
    'Owen et al. (2020), BJSM (82 RCTs) & Archives of Physiotherapy (2025, 13 RCTs) — low back pain resistance load modulation',
    'Kemp et al. (2020), BJSM — hip-related pain & femoroacetabular impingement (FAI) load-management consensus',
    'BJSM (2023) & Karanasios et al. (2021) — tendinopathy load-dose meta-analysis & controlled-tempo unloading',
  ];

  static String _citationForRegion(BodyRegion region) => switch (region) {
        BodyRegion.lowerBack || BodyRegion.neckUpperBack =>
          'Owen et al. (2020, BJSM); Archives of Physiotherapy (2025)',
        BodyRegion.hip => 'Kemp et al. (2020, BJSM)',
        BodyRegion.wrist ||
        BodyRegion.elbow ||
        BodyRegion.shoulder ||
        BodyRegion.knee ||
        BodyRegion.ankle =>
          'Silbernagel et al. (2007); Smith et al. (2017, BJSM); Karanasios et al. (2021)',
      };

  /// Evaluates [exercise] against [injuries] and returns the highest-impact
  /// evidence-based [InjuryAdjustment] constraint.
  ///
  /// Tiers:
  /// - **Severe (`7–10`) on `high` stress**: `loadMultiplier = 0.50`,
  ///   `setDelta = -1`, `minRir = 4`, `blockProgression = true`,
  ///   `avoidRecommended = true` (strong Avoid / Swap to Joint-Safe Alternative).
  /// - **Moderate (`4–6`) on `high` stress** OR **Severe (`7–10`) on `moderate`
  ///   stress**: `loadMultiplier = 0.75`, `setDelta = -1`, `minRir = 3`,
  ///   `blockProgression = true`, `avoidRecommended = true`.
  /// - **Mild (`1–3`) on `high` stress** OR **Moderate (`4–6`) on `moderate`
  ///   stress**: `loadMultiplier = 0.90`, `setDelta = 0`, `minRir = 2`,
  ///   `blockProgression = true`, `avoidRecommended = false`.
  /// - **`low` stress or no matching injury**: [InjuryAdjustment.none]
  ///   (`loadMultiplier = 1.0`, `setDelta = 0`).
  static InjuryAdjustment evaluateExerciseForInjuries(
    Exercise exercise,
    List<ActiveInjury> injuries,
  ) {
    if (injuries.isEmpty) return InjuryAdjustment.none;
    final stressMap = jointStressForExercise(exercise);
    if (stressMap.isEmpty) return InjuryAdjustment.none;

    InjuryAdjustment? worst;
    var worstRank = 0;

    for (final injury in injuries) {
      final stress = stressMap[injury.region];
      if (stress == null || stress == JointStressLevel.low) continue;

      final zone = injury.severityZone;
      final citation = _citationForRegion(injury.region);
      final label = injury.displayLabel;

      InjuryAdjustment? candidate;
      var rank = 0;

      if (zone == SeverityZone.severe && stress == JointStressLevel.high) {
        rank = 300 + injury.severity;
        candidate = InjuryAdjustment(
          loadMultiplier: 0.50,
          setDelta: -1,
          minRir: 4,
          blockProgression: true,
          avoidRecommended: true,
          triggeringInjury: injury,
          stressLevel: stress,
          headline: 'Injury Guard ($label): -50% unload · Swap recommended',
          rationale:
              '${exercise.name} places high ${injury.region.label.toLowerCase()} load against severe $label. Protective -50% unload, -1 set, 4+ RIR — swap to a joint-safe alternative until symptoms settle ($citation).',
          citation: citation,
        );
      } else if ((zone == SeverityZone.moderate &&
              stress == JointStressLevel.high) ||
          (zone == SeverityZone.severe &&
              stress == JointStressLevel.moderate)) {
        rank = 200 + injury.severity;
        candidate = InjuryAdjustment(
          loadMultiplier: 0.75,
          setDelta: -1,
          minRir: 3,
          blockProgression: true,
          avoidRecommended: true,
          triggeringInjury: injury,
          stressLevel: stress,
          headline: 'Injury Guard ($label): -25% load, -1 set, 3+ RIR',
          rationale:
              '${exercise.name} applies ${stress.label.toLowerCase()} ${injury.region.label.toLowerCase()} stress with $label. Reduced -25% load, -1 set, 3+ RIR with controlled tempo; consider swapping to a joint-safe alternative ($citation).',
          citation: citation,
        );
      } else if ((zone == SeverityZone.mild &&
              stress == JointStressLevel.high) ||
          (zone == SeverityZone.moderate &&
              stress == JointStressLevel.moderate)) {
        rank = 100 + injury.severity;
        candidate = InjuryAdjustment(
          loadMultiplier: 0.90,
          setDelta: 0,
          minRir: 2,
          blockProgression: true,
          avoidRecommended: false,
          triggeringInjury: injury,
          stressLevel: stress,
          headline: 'Injury Guard ($label): -10% load, 2+ RIR, hold progression',
          rationale:
              '${exercise.name} loads ${injury.region.label.toLowerCase()} (${stress.label.toLowerCase()} stress) alongside $label. Hold load progression at -10% and keep >=2 RIR within pain-monitoring bounds ($citation).',
          citation: citation,
        );
      }

      if (candidate != null && rank > worstRank) {
        worstRank = rank;
        worst = candidate;
      }
    }

    return worst ?? InjuryAdjustment.none;
  }

  /// Hard recommendation filter: returns true when [exercise] carries `high`
  /// stress on an injured region with severity `>= 4`, OR `moderate` stress on
  /// an injured region with severity `>= 7`.
  static bool isExerciseBlockedByInjuries(
    Exercise exercise,
    List<ActiveInjury> injuries,
  ) {
    if (injuries.isEmpty) return false;
    final stressMap = jointStressForExercise(exercise);
    if (stressMap.isEmpty) return false;
    for (final injury in injuries) {
      final stress = stressMap[injury.region];
      if (stress == null) continue;
      if (stress == JointStressLevel.high && injury.severity >= 4) {
        return true;
      }
      if (stress == JointStressLevel.moderate && injury.severity >= 7) {
        return true;
      }
    }
    return false;
  }

  /// Returns a joint-safety preference score bonus (higher = safer for current
  /// [injuries]): `0` when no injuries are active, `+20` for zero matching
  /// stress, `+12` for `low` matching stress only, `0` otherwise.
  static int jointSafetyBonus(
    Exercise exercise,
    List<ActiveInjury> injuries,
  ) {
    if (injuries.isEmpty) return 0;
    final stressMap = jointStressForExercise(exercise);
    var maxMatchingStress = -1;
    for (final injury in injuries) {
      final stress = stressMap[injury.region];
      if (stress != null && stress.index > maxMatchingStress) {
        maxMatchingStress = stress.index;
      }
    }
    if (maxMatchingStress < 0) return 20; // Zero stress on any injured region
    if (maxMatchingStress == JointStressLevel.low.index) return 12;
    return 0;
  }
}

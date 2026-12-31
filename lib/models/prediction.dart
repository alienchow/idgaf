import 'package:flutter/foundation.dart';

import '../engine/injury_load_engine.dart';

enum ProgressionAggressiveness {
  conservative('Conservative', 0.0125),
  balanced('Balanced', 0.025),
  aggressive('Aggressive', 0.04);

  const ProgressionAggressiveness(this.label, this.overloadRate);
  final String label;
  final double overloadRate;

  static ProgressionAggressiveness fromName(String? value) {
    return ProgressionAggressiveness.values.firstWhere(
      (e) => e.name == value,
      orElse: () => ProgressionAggressiveness.balanced,
    );
  }
}

enum PredictionSource {
  mlPersonalized('Personalized ML'),
  priorBlend('Epley/Brzycki Blend'),
  agentOverride('Agent Override'),
  coldStart('Cold Start Prior');

  const PredictionSource(this.label);
  final String label;
}

@immutable
class SetPrediction {
  const SetPrediction({
    required this.exerciseId,
    required this.recommendedWeightKg,
    required this.recommendedReps,
    required this.desiredReps,
    required this.estimated1RmKg,
    required this.completionProbability,
    required this.fatigueScore,
    required this.deloadRecommended,
    required this.modelConfidence,
    required this.dataPointsUsed,
    required this.rationale,
    required this.source,
    this.personalizedSlope,
    this.injuryAdjustment,
  });

  final String exerciseId;
  final double recommendedWeightKg;
  final int recommendedReps;
  final int desiredReps;
  final double estimated1RmKg;
  final double completionProbability;
  final double fatigueScore;
  final bool deloadRecommended;
  final double modelConfidence;
  final int dataPointsUsed;
  final String rationale;
  final PredictionSource source;
  final double? personalizedSlope;
  final InjuryAdjustment? injuryAdjustment;

  String? get injuryBanner => injuryAdjustment?.bannerText;

  Map<String, dynamic> toJson() => {
        'exerciseId': exerciseId,
        'recommendedWeightKg': recommendedWeightKg,
        'recommendedReps': recommendedReps,
        'desiredReps': desiredReps,
        'estimated1RmKg': estimated1RmKg,
        'completionProbability': completionProbability,
        'fatigueScore': fatigueScore,
        'deloadRecommended': deloadRecommended,
        'modelConfidence': modelConfidence,
        'dataPointsUsed': dataPointsUsed,
        'rationale': rationale,
        'source': source.name,
        'personalizedSlope': personalizedSlope,
        if (injuryAdjustment != null && injuryAdjustment!.isAffected)
          'injuryAdjustment': injuryAdjustment!.toJson(),
      };
}

@immutable
class RepAdjustmentPreview {
  const RepAdjustmentPreview({
    required this.exerciseId,
    required this.fromReps,
    required this.toReps,
    required this.fromWeightKg,
    required this.toWeightKg,
    required this.weightDeltaKg,
    required this.percentChange,
    required this.completionProbability,
    required this.rationale,
  });

  final String exerciseId;
  final int fromReps;
  final int toReps;
  final double fromWeightKg;
  final double toWeightKg;
  final double weightDeltaKg;
  final double percentChange;
  final double completionProbability;
  final String rationale;

  Map<String, dynamic> toJson() => {
        'exerciseId': exerciseId,
        'fromReps': fromReps,
        'toReps': toReps,
        'fromWeightKg': fromWeightKg,
        'toWeightKg': toWeightKg,
        'weightDeltaKg': weightDeltaKg,
        'percentChange': percentChange,
        'completionProbability': completionProbability,
        'rationale': rationale,
      };
}

import 'package:flutter/foundation.dart';

import 'exercise.dart';
import 'prediction.dart';

/// A ranked "busy gym / equipment taken" backup exercise for an active workout slot.
@immutable
class ExerciseAlternative {
  const ExerciseAlternative({
    required this.exercise,
    required this.tag,
    required this.isCompound,
    required this.isDifferentEquipment,
    required this.isSamePrimaryMuscle,
    required this.prediction,
    required this.score,
  });

  final Exercise exercise;

  /// Concise label shown in the backup list, e.g. "Compound · Dumbbell" or
  /// "Same Muscle · Machine".
  final String tag;

  final bool isCompound;
  final bool isDifferentEquipment;
  final bool isSamePrimaryMuscle;
  final SetPrediction prediction;
  final double score;
}

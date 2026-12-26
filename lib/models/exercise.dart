import 'package:flutter/foundation.dart';

/// Primary or secondary muscle group targeted by an exercise.
enum MuscleGroup {
  chest('Chest'),
  back('Back'),
  legs('Legs'),
  shoulders('Shoulders'),
  biceps('Biceps'),
  triceps('Triceps'),
  core('Core'),
  cardio('Cardio'),
  fullBody('Full Body');

  const MuscleGroup(this.label);
  final String label;

  static MuscleGroup fromName(String? value) {
    return MuscleGroup.values.firstWhere(
      (e) => e.name == value,
      orElse: () => MuscleGroup.fullBody,
    );
  }
}

/// Equipment required for an exercise, including standard plate/load increment in kg.
enum EquipmentType {
  barbell('Barbell', 2.5),
  dumbbell('Dumbbell', 2.0),
  cable('Cable', 1.25),
  machine('Machine', 2.5),
  bodyweight('Bodyweight', 0.0),
  kettlebell('Kettlebell', 4.0),
  band('Resistance Band', 0.0),
  cardioMachine('Cardio Machine', 0.0);

  const EquipmentType(this.label, this.defaultIncrementKg);
  final String label;
  final double defaultIncrementKg;

  static EquipmentType fromName(String? value) {
    return EquipmentType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => EquipmentType.bodyweight,
    );
  }
}

/// Heavy plate-loaded / lower-body compound machines that load in 5.0 kg steps.
const Set<String> kHeavyPlateLoadedMachineExerciseIds = {
  'ex_leg_press',
  'ex_hack_squat',
  'ex_calf_press',
  'ex_t_bar_row',
};

/// Heavy compound cable stations that load in 2.5 kg steps (vs 1.25 kg
/// isolation cables).
const Set<String> kHeavyCompoundCableExerciseIds = {
  'ex_lat_pulldown',
  'ex_seated_cable_row',
  'ex_cable_crunch',
  'ex_cable_chest_fly',
};

/// Returns the realistic commercial-gym weight increment (in kg) for
/// [exercise], optionally conditioned on [referenceWeightKg] (e.g. commercial
/// dumbbell racks step by 2.0 kg below 10 kg and 2.5 kg at or above 10 kg;
/// weighted dips step by 2.5 kg when external load is added).
double weightIncrementKgFor(
  Exercise exercise, {
  double? referenceWeightKg,
}) {
  if (kHeavyPlateLoadedMachineExerciseIds.contains(exercise.id)) {
    return 5.0;
  }
  if (exercise.id == 'ex_weighted_dip') {
    final hasAddedLoad = referenceWeightKg != null &&
        referenceWeightKg.isFinite &&
        referenceWeightKg > 0;
    return (!exercise.isBodyweight || hasAddedLoad) ? 2.5 : 0.0;
  }
  if (exercise.isBodyweight) {
    return 0.0;
  }

  return switch (exercise.equipment) {
    EquipmentType.barbell => 2.5,
    EquipmentType.dumbbell => (referenceWeightKg != null &&
            referenceWeightKg.isFinite &&
            referenceWeightKg >= 10.0)
        ? 2.5
        : 2.0,
    EquipmentType.cable => (kHeavyCompoundCableExerciseIds.contains(exercise.id) ||
            exercise.primaryMuscle == MuscleGroup.back ||
            exercise.primaryMuscle == MuscleGroup.chest ||
            exercise.primaryMuscle == MuscleGroup.legs ||
            exercise.primaryMuscle == MuscleGroup.core)
        ? 2.5
        : 1.25,
    EquipmentType.machine => 2.5,
    EquipmentType.kettlebell => 4.0,
    EquipmentType.bodyweight ||
    EquipmentType.band ||
    EquipmentType.cardioMachine =>
      0.0,
  };
}

/// Strictly validates a YouTube 11-character video ID to prevent URL/XSS injection.
final RegExp _youtubeIdRegex = RegExp(r'^[A-Za-z0-9_-]{11}$');

bool isValidYoutubeVideoId(String? id) {
  if (id == null || id.isEmpty) return false;
  return _youtubeIdRegex.hasMatch(id);
}

/// Extracts and validates an 11-character YouTube video ID from a raw ID or safe YouTube URL.
/// Returns null if the input is not a valid YouTube ID or trusted YouTube URL.
String? sanitizeYoutubeVideoId(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (isValidYoutubeVideoId(trimmed)) return trimmed;

  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme) return null;
  if (uri.scheme != 'https' && uri.scheme != 'http') return null;

  final host = uri.host.toLowerCase();
  String? candidate;
  if (host == 'youtu.be') {
    if (uri.pathSegments.isNotEmpty) {
      candidate = uri.pathSegments.first;
    }
  } else if (host == 'youtube.com' ||
      host == 'www.youtube.com' ||
      host == 'm.youtube.com' ||
      host == 'www.youtube-nocookie.com' ||
      host == 'youtube-nocookie.com') {
    if (uri.path == '/watch') {
      candidate = uri.queryParameters['v'];
    } else if (uri.pathSegments.length >= 2 &&
        (uri.pathSegments[0] == 'embed' || uri.pathSegments[0] == 'shorts')) {
      candidate = uri.pathSegments[1];
    }
  }

  return isValidYoutubeVideoId(candidate) ? candidate : null;
}

/// Returns a privacy-enhanced embed URL only when [videoId] is strictly valid.
String? safeYoutubeEmbedUrl(String? videoId) {
  if (!isValidYoutubeVideoId(videoId)) return null;
  return 'https://www.youtube-nocookie.com/embed/$videoId?rel=0&modestbranding=1';
}

/// Returns a standard YouTube watch URL only when [videoId] is strictly valid.
String? safeYoutubeWatchUrl(String? videoId) {
  if (!isValidYoutubeVideoId(videoId)) return null;
  return 'https://www.youtube.com/watch?v=$videoId';
}

@immutable
class Exercise {
  Exercise({
    required this.id,
    required this.name,
    required this.primaryMuscle,
    this.secondaryMuscles = const [],
    required this.equipment,
    this.instructions = const [],
    this.formCues = const [],
    String? youtubeVideoId,
    this.isCustom = false,
    this.defaultRepRangeMin = 8,
    this.defaultRepRangeMax = 12,
    this.isUnilateral = false,
    this.isBodyweight = false,
  }) : youtubeVideoId = isValidYoutubeVideoId(youtubeVideoId)
            ? youtubeVideoId
            : null;

  final String id;
  final String name;
  final MuscleGroup primaryMuscle;
  final List<MuscleGroup> secondaryMuscles;
  final EquipmentType equipment;
  final List<String> instructions;
  final List<String> formCues;
  final String? youtubeVideoId;
  final bool isCustom;
  final int defaultRepRangeMin;
  final int defaultRepRangeMax;
  final bool isUnilateral;
  final bool isBodyweight;

  String? get embedUrl => safeYoutubeEmbedUrl(youtubeVideoId);
  String? get watchUrl => safeYoutubeWatchUrl(youtubeVideoId);

  double get weightIncrementKg => weightIncrementKgFor(this);

  double weightIncrementKgAt(double? referenceWeightKg) =>
      weightIncrementKgFor(this, referenceWeightKg: referenceWeightKg);

  Exercise copyWith({
    String? id,
    String? name,
    MuscleGroup? primaryMuscle,
    List<MuscleGroup>? secondaryMuscles,
    EquipmentType? equipment,
    List<String>? instructions,
    List<String>? formCues,
    String? youtubeVideoId,
    bool clearYoutubeVideoId = false,
    bool? isCustom,
    int? defaultRepRangeMin,
    int? defaultRepRangeMax,
    bool? isUnilateral,
    bool? isBodyweight,
  }) {
    return Exercise(
      id: id ?? this.id,
      name: name ?? this.name,
      primaryMuscle: primaryMuscle ?? this.primaryMuscle,
      secondaryMuscles: secondaryMuscles ?? this.secondaryMuscles,
      equipment: equipment ?? this.equipment,
      instructions: instructions ?? this.instructions,
      formCues: formCues ?? this.formCues,
      youtubeVideoId: clearYoutubeVideoId
          ? null
          : (youtubeVideoId ?? this.youtubeVideoId),
      isCustom: isCustom ?? this.isCustom,
      defaultRepRangeMin: defaultRepRangeMin ?? this.defaultRepRangeMin,
      defaultRepRangeMax: defaultRepRangeMax ?? this.defaultRepRangeMax,
      isUnilateral: isUnilateral ?? this.isUnilateral,
      isBodyweight: isBodyweight ?? this.isBodyweight,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'primaryMuscle': primaryMuscle.name,
        'secondaryMuscles': secondaryMuscles.map((m) => m.name).toList(),
        'equipment': equipment.name,
        'instructions': instructions,
        'formCues': formCues,
        'youtubeVideoId': youtubeVideoId,
        'isCustom': isCustom,
        'defaultRepRangeMin': defaultRepRangeMin,
        'defaultRepRangeMax': defaultRepRangeMax,
        'isUnilateral': isUnilateral,
        'isBodyweight': isBodyweight,
      };

  factory Exercise.fromJson(Map<String, dynamic> json) {
    final minReps = (json['defaultRepRangeMin'] as num?)?.toInt() ?? 8;
    final maxReps = (json['defaultRepRangeMax'] as num?)?.toInt() ?? 12;
    return Exercise(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Unnamed Exercise',
      primaryMuscle: MuscleGroup.fromName(json['primaryMuscle'] as String?),
      secondaryMuscles: (json['secondaryMuscles'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .map(MuscleGroup.fromName)
          .toList(),
      equipment: EquipmentType.fromName(json['equipment'] as String?),
      instructions: (json['instructions'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList(),
      formCues: (json['formCues'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList(),
      youtubeVideoId: sanitizeYoutubeVideoId(json['youtubeVideoId'] as String?),
      isCustom: json['isCustom'] == true,
      defaultRepRangeMin: minReps.clamp(1, 50),
      defaultRepRangeMax: maxReps.clamp(minReps.clamp(1, 50), 50),
      isUnilateral: json['isUnilateral'] == true,
      isBodyweight: json['isBodyweight'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Exercise && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;
}

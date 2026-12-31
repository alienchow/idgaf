import 'package:flutter/foundation.dart';
import 'workout.dart';

enum RoutineEnvironment {
  gym('Commercial Gym'),
  home('Home Gym'),
  hotel('Hotel / Travel'),
  custom('Custom');

  const RoutineEnvironment(this.label);
  final String label;

  static RoutineEnvironment fromName(String? value) {
    return RoutineEnvironment.values.firstWhere(
      (e) => e.name == value,
      orElse: () => RoutineEnvironment.custom,
    );
  }
}

@immutable
class TrainingDayExercise {
  const TrainingDayExercise({
    required this.exerciseId,
    required this.targetSets,
    required this.targetReps,
    this.restSeconds = 90,
    this.notes,
    this.supersetGroupId,
    this.finalSetDrop = false,
  });

  final String exerciseId;
  final int targetSets;
  final int targetReps;
  final int restSeconds;
  final String? notes;

  /// Optional paired superset group label (e.g. `'A'`, `'B'`, `'ss1'`) used to
  /// model Zhang et al. (2025) time-compression mechanics in session duration
  /// estimates.
  final String? supersetGroupId;

  /// When true, the final working set includes a drop set credited as `+1.0`
  /// additional effective set (`+1.0` direct, `+0.5` synergist) toward weekly
  /// fractional volume per Sødal et al. (2023).
  final bool finalSetDrop;

  TrainingDayExercise copyWith({
    String? exerciseId,
    int? targetSets,
    int? targetReps,
    int? restSeconds,
    String? notes,
    String? supersetGroupId,
    bool clearSupersetGroupId = false,
    bool? finalSetDrop,
  }) {
    final nextSuperset = clearSupersetGroupId
        ? null
        : (supersetGroupId ?? this.supersetGroupId);
    final cleanSuperset = nextSuperset != null && nextSuperset.trim().isNotEmpty
        ? nextSuperset.trim()
        : null;
    return TrainingDayExercise(
      exerciseId: exerciseId ?? this.exerciseId,
      targetSets: (targetSets ?? this.targetSets).clamp(1, 20),
      targetReps: (targetReps ?? this.targetReps).clamp(1, 50),
      restSeconds: (restSeconds ?? this.restSeconds).clamp(15, 600),
      notes: notes ?? this.notes,
      supersetGroupId: cleanSuperset,
      finalSetDrop: finalSetDrop ?? this.finalSetDrop,
    );
  }

  Map<String, dynamic> toJson() => {
        'exerciseId': exerciseId,
        'targetSets': targetSets,
        'targetReps': targetReps,
        'restSeconds': restSeconds,
        'notes': notes,
        if (supersetGroupId != null) 'supersetGroupId': supersetGroupId,
        'finalSetDrop': finalSetDrop,
      };

  factory TrainingDayExercise.fromJson(Map<String, dynamic> json) {
    final rawSuperset = json['supersetGroupId'] as String?;
    final cleanSuperset = rawSuperset != null && rawSuperset.trim().isNotEmpty
        ? rawSuperset.trim()
        : null;
    return TrainingDayExercise(
      exerciseId: (json['exerciseId'] as String?) ?? '',
      targetSets: ((json['targetSets'] as num?)?.toInt() ?? 3).clamp(1, 20),
      targetReps: ((json['targetReps'] as num?)?.toInt() ?? 10).clamp(1, 50),
      restSeconds:
          ((json['restSeconds'] as num?)?.toInt() ?? 90).clamp(15, 600),
      notes: json['notes'] as String?,
      supersetGroupId: cleanSuperset,
      finalSetDrop: json['finalSetDrop'] == true,
    );
  }
}

@immutable
class TrainingDayTemplate {
  const TrainingDayTemplate({
    required this.id,
    required this.name,
    required this.focus,
    required this.exercises,
    this.warmupCardio,
    this.postCardio,
  });

  final String id;
  final String name;
  final String focus;
  final List<TrainingDayExercise> exercises;
  final CardioBlock? warmupCardio;
  final CardioBlock? postCardio;

  TrainingDayTemplate copyWith({
    String? id,
    String? name,
    String? focus,
    List<TrainingDayExercise>? exercises,
    CardioBlock? warmupCardio,
    bool clearWarmupCardio = false,
    CardioBlock? postCardio,
    bool clearPostCardio = false,
  }) {
    return TrainingDayTemplate(
      id: id ?? this.id,
      name: name ?? this.name,
      focus: focus ?? this.focus,
      exercises: exercises ?? this.exercises,
      warmupCardio:
          clearWarmupCardio ? null : (warmupCardio ?? this.warmupCardio),
      postCardio: clearPostCardio ? null : (postCardio ?? this.postCardio),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'focus': focus,
        'exercises': exercises.map((e) => e.toJson()).toList(),
        'warmupCardio': warmupCardio?.toJson(),
        'postCardio': postCardio?.toJson(),
      };

  factory TrainingDayTemplate.fromJson(Map<String, dynamic> json) {
    return TrainingDayTemplate(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Training Day',
      focus: (json['focus'] as String?) ?? '',
      exercises: (json['exercises'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TrainingDayExercise.fromJson)
          .toList(),
      warmupCardio: json['warmupCardio'] is Map<String, dynamic>
          ? CardioBlock.fromJson(json['warmupCardio'] as Map<String, dynamic>)
          : null,
      postCardio: json['postCardio'] is Map<String, dynamic>
          ? CardioBlock.fromJson(json['postCardio'] as Map<String, dynamic>)
          : null,
    );
  }
}

@immutable
class Routine {
  const Routine({
    required this.id,
    required this.name,
    required this.description,
    required this.environment,
    required this.days,
    this.isCustom = false,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String description;
  final RoutineEnvironment environment;
  final List<TrainingDayTemplate> days;
  final bool isCustom;
  final DateTime createdAt;

  Routine copyWith({
    String? id,
    String? name,
    String? description,
    RoutineEnvironment? environment,
    List<TrainingDayTemplate>? days,
    bool? isCustom,
    DateTime? createdAt,
  }) {
    return Routine(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      environment: environment ?? this.environment,
      days: days ?? this.days,
      isCustom: isCustom ?? this.isCustom,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'environment': environment.name,
        'days': days.map((d) => d.toJson()).toList(),
        'isCustom': isCustom,
        'createdAt': createdAt.toIso8601String(),
      };

  factory Routine.fromJson(Map<String, dynamic> json) {
    return Routine(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Custom Routine',
      description: (json['description'] as String?) ?? '',
      environment: RoutineEnvironment.fromName(json['environment'] as String?),
      days: (json['days'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TrainingDayTemplate.fromJson)
          .toList(),
      isCustom: json['isCustom'] == true,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}

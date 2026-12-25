import 'package:flutter/foundation.dart';

enum CardioPhase {
  warmup('Warm-Up'),
  cooldown('Post-Workout');

  const CardioPhase(this.label);
  final String label;

  static CardioPhase fromName(String? value) {
    return CardioPhase.values.firstWhere(
      (e) => e.name == value,
      orElse: () => CardioPhase.warmup,
    );
  }
}

enum CardioType {
  inclineWalk('Incline Treadmill Walk'),
  treadmill('Treadmill Run'),
  cycling('Stationary Bike'),
  rowing('Rowing Machine'),
  elliptical('Elliptical'),
  stairmaster('StairMaster'),
  jumpRope('Jump Rope'),
  hiit('HIIT Intervals'),
  other('Other Cardio');

  const CardioType(this.label);
  final String label;

  static CardioType fromName(String? value) {
    return CardioType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => CardioType.inclineWalk,
    );
  }
}

@immutable
class CardioBlock {
  const CardioBlock({
    required this.id,
    required this.phase,
    required this.type,
    required this.targetMinutes,
    this.actualMinutes,
    this.distanceMeters,
    this.durationSeconds,
    this.completed = false,
    this.notes,
  });

  final String id;
  final CardioPhase phase;
  final CardioType type;
  final int targetMinutes;
  final int? actualMinutes;
  final double? distanceMeters;
  final int? durationSeconds;
  final bool completed;
  final String? notes;

  CardioBlock copyWith({
    String? id,
    CardioPhase? phase,
    CardioType? type,
    int? targetMinutes,
    int? actualMinutes,
    bool clearActualMinutes = false,
    double? distanceMeters,
    int? durationSeconds,
    bool? completed,
    String? notes,
  }) {
    final nextDist = distanceMeters ?? this.distanceMeters;
    return CardioBlock(
      id: id ?? this.id,
      phase: phase ?? this.phase,
      type: type ?? this.type,
      targetMinutes: (targetMinutes ?? this.targetMinutes).clamp(1, 240),
      actualMinutes: clearActualMinutes
          ? null
          : (actualMinutes?.clamp(0, 240) ?? this.actualMinutes),
      distanceMeters: nextDist != null && nextDist.isFinite
          ? nextDist.clamp(0.0, 200000.0)
          : null,
      durationSeconds:
          (durationSeconds ?? this.durationSeconds)?.clamp(0, 86400),
      completed: completed ?? this.completed,
      notes: notes ?? this.notes,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'phase': phase.name,
        'type': type.name,
        'targetMinutes': targetMinutes,
        'actualMinutes': actualMinutes,
        if (distanceMeters != null) 'distanceMeters': distanceMeters,
        if (durationSeconds != null) 'durationSeconds': durationSeconds,
        'completed': completed,
        'notes': notes,
      };

  factory CardioBlock.fromJson(Map<String, dynamic> json) {
    final rawDist = (json['distanceMeters'] as num?)?.toDouble();
    return CardioBlock(
      id: (json['id'] as String?) ?? '',
      phase: CardioPhase.fromName(json['phase'] as String?),
      type: CardioType.fromName(json['type'] as String?),
      targetMinutes:
          ((json['targetMinutes'] as num?)?.toInt() ?? 10).clamp(1, 240),
      actualMinutes: (json['actualMinutes'] as num?)?.toInt().clamp(0, 240),
      distanceMeters: rawDist != null && rawDist.isFinite
          ? rawDist.clamp(0.0, 200000.0)
          : null,
      durationSeconds: (json['durationSeconds'] as num?)?.toInt().clamp(0, 86400),
      completed: json['completed'] == true,
      notes: json['notes'] as String?,
    );
  }
}

@immutable
class SetEntry {
  const SetEntry({
    required this.id,
    required this.setNumber,
    required this.weightKg,
    required this.targetReps,
    this.actualReps,
    this.rpe,
    this.completed = false,
    this.isWarmup = false,
    this.predictedWeightKg,
    this.predictedReps,
    this.restSeconds,
    this.comment,
  });

  final String id;
  final int setNumber;
  final double weightKg;
  final int targetReps;
  final int? actualReps;
  final double? rpe;
  final bool completed;
  final bool isWarmup;
  final double? predictedWeightKg;
  final int? predictedReps;
  final int? restSeconds;
  final String? comment;

  int get effectiveReps => actualReps ?? targetReps;

  double get volumeKg => completed && !isWarmup ? weightKg * effectiveReps : 0.0;

  SetEntry copyWith({
    String? id,
    int? setNumber,
    double? weightKg,
    int? targetReps,
    int? actualReps,
    bool clearActualReps = false,
    double? rpe,
    bool clearRpe = false,
    bool? completed,
    bool? isWarmup,
    double? predictedWeightKg,
    int? predictedReps,
    int? restSeconds,
    bool clearRestSeconds = false,
    String? comment,
  }) {
    final nextWeight = (weightKg ?? this.weightKg);
    final sanitizedWeight =
        nextWeight.isFinite ? nextWeight.clamp(0.0, 1000.0) : 0.0;
    final nextRpe = clearRpe ? null : (rpe ?? this.rpe);
    final sanitizedRpe =
        nextRpe != null && nextRpe.isFinite ? nextRpe.clamp(1.0, 10.0) : null;
    final nextRest = clearRestSeconds ? null : (restSeconds ?? this.restSeconds);
    return SetEntry(
      id: id ?? this.id,
      setNumber: (setNumber ?? this.setNumber).clamp(1, 99),
      weightKg: sanitizedWeight,
      targetReps: (targetReps ?? this.targetReps).clamp(1, 100),
      actualReps: clearActualReps
          ? null
          : (actualReps?.clamp(0, 100) ?? this.actualReps),
      rpe: sanitizedRpe,
      completed: completed ?? this.completed,
      isWarmup: isWarmup ?? this.isWarmup,
      predictedWeightKg: predictedWeightKg ?? this.predictedWeightKg,
      predictedReps: predictedReps ?? this.predictedReps,
      restSeconds: nextRest?.clamp(0, 600),
      comment: comment ?? this.comment,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'setNumber': setNumber,
        'weightKg': weightKg,
        'targetReps': targetReps,
        'actualReps': actualReps,
        'rpe': rpe,
        'completed': completed,
        'isWarmup': isWarmup,
        'predictedWeightKg': predictedWeightKg,
        'predictedReps': predictedReps,
        if (restSeconds != null) 'restSeconds': restSeconds,
        if (comment != null && comment!.isNotEmpty) 'comment': comment,
      };

  factory SetEntry.fromJson(Map<String, dynamic> json) {
    final rawWeight = (json['weightKg'] as num?)?.toDouble() ?? 0.0;
    final rawRpe = (json['rpe'] as num?)?.toDouble();
    final rawPredWeight = (json['predictedWeightKg'] as num?)?.toDouble();
    return SetEntry(
      id: (json['id'] as String?) ?? '',
      setNumber: ((json['setNumber'] as num?)?.toInt() ?? 1).clamp(1, 99),
      weightKg: rawWeight.isFinite ? rawWeight.clamp(0.0, 1000.0) : 0.0,
      targetReps: ((json['targetReps'] as num?)?.toInt() ?? 8).clamp(1, 100),
      actualReps: (json['actualReps'] as num?)?.toInt().clamp(0, 100),
      rpe: rawRpe != null && rawRpe.isFinite ? rawRpe.clamp(1.0, 10.0) : null,
      completed: json['completed'] == true,
      isWarmup: json['isWarmup'] == true,
      predictedWeightKg: rawPredWeight != null && rawPredWeight.isFinite
          ? rawPredWeight.clamp(0.0, 1000.0)
          : null,
      predictedReps: (json['predictedReps'] as num?)?.toInt().clamp(1, 100),
      restSeconds: (json['restSeconds'] as num?)?.toInt().clamp(0, 600),
      comment: json['comment'] as String?,
    );
  }
}

@immutable
class WorkoutExerciseLog {
  const WorkoutExerciseLog({
    required this.id,
    required this.exerciseId,
    required this.sets,
    required this.desiredReps,
    this.notes,
    this.swappedFromExerciseId,
  });

  final String id;
  final String exerciseId;
  final List<SetEntry> sets;
  final int desiredReps;
  final String? notes;
  final String? swappedFromExerciseId;

  bool get isSwappedForToday =>
      swappedFromExerciseId != null && swappedFromExerciseId!.isNotEmpty;

  double get totalVolumeKg =>
      sets.fold(0.0, (sum, entry) => sum + entry.volumeKg);

  int get completedWorkingSets =>
      sets.where((s) => s.completed && !s.isWarmup).length;

  int get totalWorkingSets => sets.where((s) => !s.isWarmup).length;

  WorkoutExerciseLog copyWith({
    String? id,
    String? exerciseId,
    List<SetEntry>? sets,
    int? desiredReps,
    String? notes,
    String? swappedFromExerciseId,
    bool clearSwappedFrom = false,
  }) {
    return WorkoutExerciseLog(
      id: id ?? this.id,
      exerciseId: exerciseId ?? this.exerciseId,
      sets: sets ?? this.sets,
      desiredReps: (desiredReps ?? this.desiredReps).clamp(1, 50),
      notes: notes ?? this.notes,
      swappedFromExerciseId: clearSwappedFrom
          ? null
          : (swappedFromExerciseId ?? this.swappedFromExerciseId),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'exerciseId': exerciseId,
        'sets': sets.map((s) => s.toJson()).toList(),
        'desiredReps': desiredReps,
        'notes': notes,
        if (swappedFromExerciseId != null && swappedFromExerciseId!.isNotEmpty)
          'swappedFromExerciseId': swappedFromExerciseId,
      };

  factory WorkoutExerciseLog.fromJson(Map<String, dynamic> json) {
    final setsList = (json['sets'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(SetEntry.fromJson)
        .toList();
    final rawSwapped = json['swappedFromExerciseId'] as String?;
    return WorkoutExerciseLog(
      id: (json['id'] as String?) ?? '',
      exerciseId: (json['exerciseId'] as String?) ?? '',
      sets: setsList,
      desiredReps: ((json['desiredReps'] as num?)?.toInt() ??
              (setsList.isNotEmpty ? setsList.first.targetReps : 8))
          .clamp(1, 50),
      notes: json['notes'] as String?,
      swappedFromExerciseId:
          (rawSwapped != null && rawSwapped.isNotEmpty) ? rawSwapped : null,
    );
  }
}

@immutable
class WorkoutSession {
  const WorkoutSession({
    required this.id,
    required this.routineId,
    required this.trainingDayId,
    required this.dayName,
    required this.startedAt,
    this.completedAt,
    this.warmupCardio,
    this.postCardio,
    required this.exercises,
    this.notes,
  });

  final String id;
  final String routineId;
  final String trainingDayId;
  final String dayName;
  final DateTime startedAt;
  final DateTime? completedAt;
  final CardioBlock? warmupCardio;
  final CardioBlock? postCardio;
  final List<WorkoutExerciseLog> exercises;
  final String? notes;

  bool get isCompleted => completedAt != null;

  double get totalVolumeKg =>
      exercises.fold(0.0, (sum, log) => sum + log.totalVolumeKg);

  int get completedSetCount =>
      exercises.fold(0, (sum, log) => sum + log.completedWorkingSets);

  int get totalSetCount =>
      exercises.fold(0, (sum, log) => sum + log.totalWorkingSets);

  int get durationMinutes {
    final end = completedAt ?? DateTime.now();
    final mins = end.difference(startedAt).inMinutes;
    return mins < 0 ? 0 : mins;
  }

  WorkoutSession copyWith({
    String? id,
    String? routineId,
    String? trainingDayId,
    String? dayName,
    DateTime? startedAt,
    DateTime? completedAt,
    CardioBlock? warmupCardio,
    bool clearWarmupCardio = false,
    CardioBlock? postCardio,
    bool clearPostCardio = false,
    List<WorkoutExerciseLog>? exercises,
    String? notes,
  }) {
    return WorkoutSession(
      id: id ?? this.id,
      routineId: routineId ?? this.routineId,
      trainingDayId: trainingDayId ?? this.trainingDayId,
      dayName: dayName ?? this.dayName,
      startedAt: startedAt ?? this.startedAt,
      completedAt: completedAt ?? this.completedAt,
      warmupCardio:
          clearWarmupCardio ? null : (warmupCardio ?? this.warmupCardio),
      postCardio: clearPostCardio ? null : (postCardio ?? this.postCardio),
      exercises: exercises ?? this.exercises,
      notes: notes ?? this.notes,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'routineId': routineId,
        'trainingDayId': trainingDayId,
        'dayName': dayName,
        'startedAt': startedAt.toIso8601String(),
        'completedAt': completedAt?.toIso8601String(),
        'warmupCardio': warmupCardio?.toJson(),
        'postCardio': postCardio?.toJson(),
        'exercises': exercises.map((e) => e.toJson()).toList(),
        'notes': notes,
      };

  factory WorkoutSession.fromJson(Map<String, dynamic> json) {
    final started =
        DateTime.tryParse(json['startedAt'] as String? ?? '') ?? DateTime.now();
    final completedRaw = json['completedAt'] as String?;
    return WorkoutSession(
      id: (json['id'] as String?) ?? '',
      routineId: (json['routineId'] as String?) ?? '',
      trainingDayId: (json['trainingDayId'] as String?) ?? '',
      dayName: (json['dayName'] as String?) ?? 'Workout',
      startedAt: started,
      completedAt:
          completedRaw != null ? DateTime.tryParse(completedRaw) : null,
      warmupCardio: json['warmupCardio'] is Map<String, dynamic>
          ? CardioBlock.fromJson(json['warmupCardio'] as Map<String, dynamic>)
          : null,
      postCardio: json['postCardio'] is Map<String, dynamic>
          ? CardioBlock.fromJson(json['postCardio'] as Map<String, dynamic>)
          : null,
      exercises: (json['exercises'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(WorkoutExerciseLog.fromJson)
          .toList(),
      notes: json['notes'] as String?,
    );
  }
}

import 'package:flutter/foundation.dart';

@immutable
class BodyMetricEntry {
  const BodyMetricEntry({
    required this.id,
    required this.recordedAt,
    required this.weightKg,
    this.bodyFatPercent,
    this.skeletalMuscleMassKg,
    this.visceralFatLevel,
    this.sourceDevice,
    this.notes,
  });

  final String id;
  final DateTime recordedAt;
  final double weightKg;
  final double? bodyFatPercent;
  final double? skeletalMuscleMassKg;
  final int? visceralFatLevel;
  final String? sourceDevice;
  final String? notes;

  /// Derived lean body mass in kg when body fat percentage is present.
  double? get leanBodyMassKg => bodyFatPercent != null
      ? double.parse(
          (weightKg * (1.0 - bodyFatPercent! / 100.0)).toStringAsFixed(2),
        )
      : null;

  /// Derived fat mass in kg when body fat percentage is present.
  double? get fatMassKg => bodyFatPercent != null
      ? double.parse((weightKg * (bodyFatPercent! / 100.0)).toStringAsFixed(2))
      : null;

  BodyMetricEntry copyWith({
    String? id,
    DateTime? recordedAt,
    double? weightKg,
    double? bodyFatPercent,
    double? skeletalMuscleMassKg,
    int? visceralFatLevel,
    String? sourceDevice,
    String? notes,
  }) {
    final nextWeight = weightKg ?? this.weightKg;
    final nextBf = bodyFatPercent ?? this.bodyFatPercent;
    final nextMuscle = skeletalMuscleMassKg ?? this.skeletalMuscleMassKg;
    final nextVfl = visceralFatLevel ?? this.visceralFatLevel;
    return BodyMetricEntry(
      id: id ?? this.id,
      recordedAt: recordedAt ?? this.recordedAt,
      weightKg:
          nextWeight.isFinite ? nextWeight.clamp(20.0, 350.0) : this.weightKg,
      bodyFatPercent:
          nextBf != null && nextBf.isFinite ? nextBf.clamp(2.0, 70.0) : null,
      skeletalMuscleMassKg: nextMuscle != null && nextMuscle.isFinite
          ? nextMuscle.clamp(5.0, 150.0)
          : null,
      visceralFatLevel: nextVfl?.clamp(1, 30),
      sourceDevice: sourceDevice ?? this.sourceDevice,
      notes: notes ?? this.notes,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'recordedAt': recordedAt.toIso8601String(),
        'weightKg': weightKg,
        'bodyFatPercent': bodyFatPercent,
        'skeletalMuscleMassKg': skeletalMuscleMassKg,
        if (visceralFatLevel != null) 'visceralFatLevel': visceralFatLevel,
        if (sourceDevice != null && sourceDevice!.isNotEmpty)
          'sourceDevice': sourceDevice,
        'notes': notes,
      };

  factory BodyMetricEntry.fromJson(Map<String, dynamic> json) {
    final rawWeight = (json['weightKg'] as num?)?.toDouble() ?? 75.0;
    final rawBf = (json['bodyFatPercent'] as num?)?.toDouble();
    final rawMuscle = (json['skeletalMuscleMassKg'] as num?)?.toDouble();
    final rawVfl = (json['visceralFatLevel'] as num?)?.toInt();
    return BodyMetricEntry(
      id: (json['id'] as String?) ?? '',
      recordedAt: DateTime.tryParse(json['recordedAt'] as String? ?? '') ??
          DateTime.now(),
      weightKg: rawWeight.isFinite ? rawWeight.clamp(20.0, 350.0) : 75.0,
      bodyFatPercent:
          rawBf != null && rawBf.isFinite ? rawBf.clamp(2.0, 70.0) : null,
      skeletalMuscleMassKg: rawMuscle != null && rawMuscle.isFinite
          ? rawMuscle.clamp(5.0, 150.0)
          : null,
      visceralFatLevel: rawVfl?.clamp(1, 30),
      sourceDevice: json['sourceDevice'] as String?,
      notes: json['notes'] as String?,
    );
  }
}

@immutable
class BodyMetricTrend {
  const BodyMetricTrend({
    this.latest,
    this.previous,
    this.weightDeltaKg,
    this.bodyFatDeltaPercent,
    this.muscleMassDeltaKg,
    this.leanMassDeltaKg,
    this.sevenDayAvgWeightKg,
    this.thirtyDayAvgWeightKg,
  });

  final BodyMetricEntry? latest;
  final BodyMetricEntry? previous;
  final double? weightDeltaKg;
  final double? bodyFatDeltaPercent;
  final double? muscleMassDeltaKg;
  final double? leanMassDeltaKg;
  final double? sevenDayAvgWeightKg;
  final double? thirtyDayAvgWeightKg;

  Map<String, dynamic> toJson() => {
        'latest': latest?.toJson(),
        'previous': previous?.toJson(),
        'weightDeltaKg': weightDeltaKg,
        'bodyFatDeltaPercent': bodyFatDeltaPercent,
        'muscleMassDeltaKg': muscleMassDeltaKg,
        'leanMassDeltaKg': leanMassDeltaKg,
        'sevenDayAvgWeightKg': sevenDayAvgWeightKg,
        'thirtyDayAvgWeightKg': thirtyDayAvgWeightKg,
      };
}

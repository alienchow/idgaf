import 'package:flutter/foundation.dart';

enum AgentAuditStatus {
  proposed('Proposed'),
  applied('Applied'),
  reverted('Reverted'),
  rejected('Rejected'),
  ignored('Ignored');

  const AgentAuditStatus(this.label);
  final String label;

  static AgentAuditStatus fromName(String? value) {
    return AgentAuditStatus.values.firstWhere(
      (e) => e.name == value,
      orElse: () => AgentAuditStatus.proposed,
    );
  }
}

@immutable
class AgentRecommendationOverride {
  const AgentRecommendationOverride({
    required this.exerciseId,
    required this.weightKg,
    required this.reps,
    required this.reason,
    required this.appliedAt,
    required this.auditId,
    this.expiresAfterSessions = 1,
  });

  final String exerciseId;
  final double weightKg;
  final int reps;
  final String reason;
  final DateTime appliedAt;
  final String auditId;
  final int expiresAfterSessions;

  Map<String, dynamic> toJson() => {
        'exerciseId': exerciseId,
        'weightKg': weightKg,
        'reps': reps,
        'reason': reason,
        'appliedAt': appliedAt.toIso8601String(),
        'auditId': auditId,
        'expiresAfterSessions': expiresAfterSessions,
      };

  factory AgentRecommendationOverride.fromJson(Map<String, dynamic> json) {
    final rawWeight = (json['weightKg'] as num?)?.toDouble() ?? 0.0;
    return AgentRecommendationOverride(
      exerciseId: (json['exerciseId'] as String?) ?? '',
      weightKg: rawWeight.isFinite ? rawWeight.clamp(0.0, 500.0) : 0.0,
      reps: ((json['reps'] as num?)?.toInt() ?? 8).clamp(1, 50),
      reason: (json['reason'] as String?) ?? 'Agent adjustment',
      appliedAt: DateTime.tryParse(json['appliedAt'] as String? ?? '') ??
          DateTime.now(),
      auditId: (json['auditId'] as String?) ?? '',
      expiresAfterSessions:
          ((json['expiresAfterSessions'] as num?)?.toInt() ?? 1).clamp(1, 10),
    );
  }
}

@immutable
class AgentAuditEntry {
  const AgentAuditEntry({
    required this.id,
    required this.timestamp,
    required this.actor,
    required this.action,
    required this.summary,
    required this.payload,
    this.previousState,
    required this.status,
    this.safetyNotes,
  });

  final String id;
  final DateTime timestamp;
  final String actor;
  final String action;
  final String summary;
  final Map<String, dynamic> payload;
  final Map<String, dynamic>? previousState;
  final AgentAuditStatus status;
  final String? safetyNotes;

  AgentAuditEntry copyWith({
    AgentAuditStatus? status,
    String? safetyNotes,
    Map<String, dynamic>? previousState,
  }) {
    return AgentAuditEntry(
      id: id,
      timestamp: timestamp,
      actor: actor,
      action: action,
      summary: summary,
      payload: payload,
      previousState: previousState ?? this.previousState,
      status: status ?? this.status,
      safetyNotes: safetyNotes ?? this.safetyNotes,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestamp': timestamp.toIso8601String(),
        'actor': actor,
        'action': action,
        'summary': summary,
        'payload': payload,
        'previousState': previousState,
        'status': status.name,
        'safetyNotes': safetyNotes,
      };

  factory AgentAuditEntry.fromJson(Map<String, dynamic> json) {
    return AgentAuditEntry(
      id: (json['id'] as String?) ?? '',
      timestamp: DateTime.tryParse(json['timestamp'] as String? ?? '') ??
          DateTime.now(),
      actor: (json['actor'] as String?) ?? 'agent',
      action: (json['action'] as String?) ?? '',
      summary: (json['summary'] as String?) ?? '',
      payload: json['payload'] is Map<String, dynamic>
          ? Map<String, dynamic>.from(json['payload'] as Map<String, dynamic>)
          : const {},
      previousState: json['previousState'] is Map<String, dynamic>
          ? Map<String, dynamic>.from(
              json['previousState'] as Map<String, dynamic>,
            )
          : null,
      status: AgentAuditStatus.fromName(json['status'] as String?),
      safetyNotes: json['safetyNotes'] as String?,
    );
  }
}

@immutable
class AgentCommandResult {
  const AgentCommandResult({
    required this.ok,
    required this.command,
    this.data,
    this.error,
    this.auditId,
    this.safetyClamped = false,
  });

  final bool ok;
  final String command;
  final Map<String, dynamic>? data;
  final String? error;
  final String? auditId;
  final bool safetyClamped;

  Map<String, dynamic> toJson() => {
        'ok': ok,
        'command': command,
        if (data != null) 'data': data,
        if (error != null) 'error': error,
        if (auditId != null) 'auditId': auditId,
        'safetyClamped': safetyClamped,
      };
}

@immutable
class AgentToolSchema {
  const AgentToolSchema({
    required this.name,
    required this.description,
    required this.parameters,
    required this.mutatesState,
    this.safetyBounds,
  });

  final String name;
  final String description;
  final Map<String, dynamic> parameters;
  final bool mutatesState;
  final String? safetyBounds;

  Map<String, dynamic> toJson() => {
        'name': name,
        'description': description,
        'parameters': parameters,
        'mutatesState': mutatesState,
        if (safetyBounds != null) 'safetyBounds': safetyBounds,
      };
}

import 'dart:math' as math;

/// Result of safety-validating an agentic load/rep adjustment.
class SafetyCheckResult {
  const SafetyCheckResult({
    required this.allowed,
    required this.safeWeightKg,
    required this.safeReps,
    this.clamped = false,
    this.notes,
    this.rejectionReason,
  });

  final bool allowed;
  final double safeWeightKg;
  final int safeReps;
  final bool clamped;
  final String? notes;
  final String? rejectionReason;
}

/// Strict safety guardrails for autonomous agent adjustments and input parsing.
class AgentSafety {
  AgentSafety._();

  static const double minWeightKg = 0.0;
  static const double maxWeightKg = 500.0;
  static const int minReps = 1;
  static const int maxReps = 50;
  static const double maxRelativeStepChange = 0.25; // ±25% max single adjustment
  static const double minAbsoluteStepAllowanceKg = 10.0;
  static const int maxStringLength = 256;
  static const int maxQrPayloadLength = 8192;
  static const int maxUriLength = 8192;
  static const int maxBatchOperations = 100;

  static final RegExp _controlChars = RegExp(r'[\x00-\x1F\x7F]');
  static final RegExp _qrUnsafeControlChars =
      RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]');
  static final RegExp _validIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,80}$');

  static const Set<String> forbiddenKeys = {
    '__proto__',
    'constructor',
    'prototype',
  };

  /// Returns true if [input] contains ASCII control characters (`\x00-\x1F`, `\x7F`).
  static bool containsControlChars(String input) =>
      _controlChars.hasMatch(input);

  /// Returns true if [input] contains unsafe control characters other than
  /// tab (`\t`), LF (`\n`), or CR (`\r`) — used for multi-line QR payloads.
  static bool containsUnsafeQrControlChars(String input) =>
      _qrUnsafeControlChars.hasMatch(input);

  /// Sanitizes a multi-line QR payload by stripping only unsafe control
  /// characters (preserving `\t`, `\n`, `\r`) and capping at [maxLength].
  static String sanitizeQrPayload(
    String? input, {
    int maxLength = maxQrPayloadLength,
  }) {
    if (input == null) return '';
    final cleaned = input.replaceAll(_qrUnsafeControlChars, '').trim();
    if (cleaned.isEmpty) return '';
    final limit = maxLength > 0 ? maxLength : maxQrPayloadLength;
    return cleaned.length <= limit ? cleaned : cleaned.substring(0, limit);
  }

  /// Sanitizes user/agent-supplied display text by stripping control characters
  /// and enforcing a maximum length.
  static String sanitizeText(
    String? input, {
    String fallback = '',
    int maxLength = maxStringLength,
  }) {
    if (input == null) return fallback;
    final cleaned = input.replaceAll(_controlChars, '').trim();
    if (cleaned.isEmpty) return fallback;
    final limit = maxLength > 0 ? maxLength : maxStringLength;
    return cleaned.length <= limit ? cleaned : cleaned.substring(0, limit);
  }

  /// Validates an identifier (exerciseId, routineId, auditId).
  static bool isValidId(String? id) {
    if (id == null || id.isEmpty) return false;
    return _validIdPattern.hasMatch(id);
  }

  /// Validates and safely clamps an agent recommendation adjustment against
  /// the exercise's current baseline weight.
  static SafetyCheckResult validateAdjustment({
    required double proposedWeightKg,
    required int proposedReps,
    required double baselineWeightKg,
    required bool isBodyweight,
  }) {
    if (!proposedWeightKg.isFinite || proposedWeightKg < 0) {
      return const SafetyCheckResult(
        allowed: false,
        safeWeightKg: 0.0,
        safeReps: 8,
        rejectionReason: 'Weight must be a finite non-negative number.',
      );
    }

    if (proposedWeightKg > maxWeightKg) {
      return SafetyCheckResult(
        allowed: false,
        safeWeightKg: maxWeightKg,
        safeReps: proposedReps.clamp(minReps, maxReps),
        rejectionReason:
            'Proposed weight $proposedWeightKg kg exceeds safety ceiling of $maxWeightKg kg.',
      );
    }

    if (proposedReps < minReps || proposedReps > maxReps) {
      return const SafetyCheckResult(
        allowed: false,
        safeWeightKg: 0.0,
        safeReps: 8,
        rejectionReason:
            'Proposed reps must be between $minReps and $maxReps.',
      );
    }

    if (isBodyweight) {
      return SafetyCheckResult(
        allowed: true,
        safeWeightKg: 0.0,
        safeReps: proposedReps,
        clamped: proposedWeightKg > 0,
        notes: proposedWeightKg > 0
            ? 'Bodyweight exercise: load clamped to 0 kg.'
            : null,
      );
    }

    // Enforce ±25% step bound relative to baseline (with a minimum ±10 kg window
    // so light isolation lifts can still be adjusted cleanly).
    if (baselineWeightKg > 0) {
      final maxDelta = math.max(
        baselineWeightKg * maxRelativeStepChange,
        minAbsoluteStepAllowanceKg,
      );
      final minAllowed = math.max(minWeightKg, baselineWeightKg - maxDelta);
      final maxAllowed = math.min(maxWeightKg, baselineWeightKg + maxDelta);

      if (proposedWeightKg < minAllowed || proposedWeightKg > maxAllowed) {
        final clamped = double.parse(
          proposedWeightKg.clamp(minAllowed, maxAllowed).toStringAsFixed(2),
        );
        return SafetyCheckResult(
          allowed: true,
          safeWeightKg: clamped,
          safeReps: proposedReps,
          clamped: true,
          notes:
              'Clamped proposed load from ${proposedWeightKg.toStringAsFixed(1)} kg to ${clamped.toStringAsFixed(1)} kg (±25% safety bound from ${baselineWeightKg.toStringAsFixed(1)} kg baseline).',
        );
      }
    }

    return SafetyCheckResult(
      allowed: true,
      safeWeightKg: double.parse(proposedWeightKg.toStringAsFixed(2)),
      safeReps: proposedReps,
    );
  }
}

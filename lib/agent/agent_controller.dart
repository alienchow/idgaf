import 'dart:convert';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:uuid/uuid.dart';

import '../engine/hypertrophy_science_engine.dart';
import '../engine/plate_loader_engine.dart';
import '../models/models.dart';
import '../state/gym_store.dart';
import '../storage/app_storage.dart';
import 'agent_safety.dart';

/// Structured agentic controller for IronIQ.
///
/// Exposes a discoverable tool schema, read-only inspection commands,
/// safety-bounded proposal & apply workflows (anchored to the true ML
/// baseline so iterative ratcheting is impossible), routine switching,
/// progression aggressiveness tuning, and full audit-log approve/reject/revert.
class AgentController {
  AgentController(this._store);

  final GymStore _store;
  final Uuid _uuid = const Uuid();

  /// Discoverable schema describing all supported commands and safety bounds.
  List<AgentToolSchema> getToolSchemas() => const [
        AgentToolSchema(
          name: 'get_schema',
          description:
              'Return all discoverable agent commands and safety bounds.',
          parameters: {},
          mutatesState: false,
        ),
        AgentToolSchema(
          name: 'get_state',
          description:
              'Read active routine, active workout summary, aggressiveness, overrides, and latest body metrics.',
          parameters: {},
          mutatesState: false,
        ),
        AgentToolSchema(
          name: 'list_exercises',
          description:
              'List exercises with optional muscle/equipment/query filter.',
          parameters: {
            'query': 'string (optional)',
            'muscle': 'MuscleGroup name (optional)',
            'equipment': 'EquipmentType name (optional)',
          },
          mutatesState: false,
        ),
        AgentToolSchema(
          name: 'get_history',
          description:
              'Read historical workout sessions for an exercise across all routines.',
          parameters: {
            'exerciseId': 'string (required)',
            'limit': 'int (optional, default 10)',
          },
          mutatesState: false,
        ),
        AgentToolSchema(
          name: 'get_body_metrics',
          description:
              'Read body metric entries and computed lean-mass trends.',
          parameters: {'limit': 'int (optional, default 20)'},
          mutatesState: false,
        ),
        AgentToolSchema(
          name: 'get_prediction',
          description:
              'Run on-device ML progression engine for an exercise at desiredReps.',
          parameters: {
            'exerciseId': 'string (required)',
            'desiredReps': 'int 1..50 (optional)',
          },
          mutatesState: false,
        ),
        AgentToolSchema(
          name: 'preview_rep_adjustment',
          description:
              'Preview dynamic load adjustment when changing desired reps (e.g. 5 -> 12).',
          parameters: {
            'exerciseId': 'string (required)',
            'fromReps': 'int 1..50 (required)',
            'toReps': 'int 1..50 (required)',
            'currentWeightKg': 'double 0..500 (optional)',
          },
          mutatesState: false,
        ),
        AgentToolSchema(
          name: 'propose_adjustment',
          description:
              'Create a pending recommendation adjustment proposal in the audit log (requires approval).',
          parameters: {
            'exerciseId': 'string (required)',
            'weightKg': 'double 0..500 (required)',
            'reps': 'int 1..50 (required)',
            'reason': 'string (optional)',
          },
          mutatesState: true,
          safetyBounds:
              '±25% max step from ML baseline, weight 0..500 kg, reps 1..50',
        ),
        AgentToolSchema(
          name: 'apply_adjustment',
          description:
              'Directly apply a safety-bounded recommendation override and log an auditable entry.',
          parameters: {
            'exerciseId': 'string (required)',
            'weightKg': 'double 0..500 (required)',
            'reps': 'int 1..50 (required)',
            'reason': 'string (optional)',
            'expiresAfterSessions': 'int 1..10 (optional, default 1)',
          },
          mutatesState: true,
          safetyBounds:
              '±25% max step from ML baseline, weight 0..500 kg, reps 1..50',
        ),
        AgentToolSchema(
          name: 'approve_proposal',
          description:
              'Re-validate and approve a pending proposed audit entry, applying its override.',
          parameters: {'auditId': 'string (required)'},
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'reject_proposal',
          description:
              'Reject a pending proposed audit entry without applying it.',
          parameters: {'auditId': 'string (required)'},
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'ignore_proposal',
          description:
              'Mark a pending proposed audit entry as read/ignored so it clears from the Coach AI Inbox without applying.',
          parameters: {'auditId': 'string (required)'},
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'revert_audit_entry',
          description:
              'Revert an applied audit entry (override, routine switch, or aggressiveness change).',
          parameters: {'auditId': 'string (required)'},
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'switch_routine',
          description:
              'Switch active training routine while preserving all exercise history.',
          parameters: {'routineId': 'string (required)'},
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'set_aggressiveness',
          description:
              'Set ML progression aggressiveness (conservative | balanced | aggressive).',
          parameters: {'aggressiveness': 'string (required)'},
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'update_subgroup_bias',
          description:
              'Update anatomical muscle subgroup priority biases (0.5..1.5) and/or ignoredSubgroups to scale weekly optimal set targets and Coach AI recommendations.',
          parameters: {
            'biases':
                'Map<MuscleSubgroup name, double 0.5..1.5> (optional if reset=true or ignoredSubgroups provided)',
            'ignoredSubgroups':
                'List<MuscleSubgroup name> (optional, suppresses Coach AI gap proposals for listed subgroups)',
            'reset': 'bool (optional, resets all biases to 1.0 and clears ignoredSubgroups)',
          },
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'get_audit_log',
          description: 'Read agent audit log entries.',
          parameters: {'limit': 'int (optional, default 25)'},
          mutatesState: false,
        ),
        AgentToolSchema(
          name: 'get_profile',
          description:
              'Read user demographic profile (age, sex, ethnicity, heightCm, goalPreset, excludedPatterns, excludedExerciseIds, activeInjuries).',
          parameters: {},
          mutatesState: false,
        ),
        AgentToolSchema(
          name: 'update_profile',
          description:
              'Update user age, sex, ethnicity, heightCm, goalPreset, injury contraindications (excludedPatterns, excludedExerciseIds), or temporary activeInjuries and recalculate physique targets.',
          parameters: {
            'age': 'int 16..95 (optional)',
            'sex': 'male | female (optional)',
            'ethnicity':
                'eastSoutheastAsian | southAsian | caucasian | blackAfrican | hispanicLatino | other (optional)',
            'heightCm': 'double 120..230 (optional)',
            'goalPreset': 'healthy | athletic | jacked | strength | custom (optional)',
            'customTargetWeightKg': 'double 30..250 (optional)',
            'customTargetBodyFatPercent': 'double 4..50 (optional)',
            'customTargetSmmKg': 'double 10..100 (optional)',
            'excludedPatterns':
                'List<string> (optional, e.g. no_deep_squat, no_heavy_hinge, no_overhead_press, no_axial_load, no_knee_shear, no_dip_shoulder_extension)',
            'excludedExerciseIds': 'List<string> (optional)',
            'activeInjuries':
                'List<{id?, region, side?, severity 1..10, notes?, startedAt?}> (optional, temporary injuries)',
          },
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'get_physique_targets',
          description:
              'Compute evidence-based healthy BMI/BF% bands and target weight, BF%, SMM, and FFMI for the current profile.',
          parameters: {},
          mutatesState: false,
        ),
        AgentToolSchema(
          name: 'get_science_insights',
          description:
              'Compute peer-reviewed hypertrophy science insights: fractional weekly volume per muscle (Pelland 2026 / Baz-Valle 2022), cut/bulk phase directive (Murphy & Koehler 2022), Spiering (2021) deload advisor, and evidence-based daily nutrition/ergogenic targets.',
          parameters: {},
          mutatesState: false,
        ),
        AgentToolSchema(
          name: 'import_qr_measurement',
          description:
              'Parse an equipment QR payload (InBody, Tanita, Seca, generic scale) and optionally log the body measurement.',
          parameters: {
            'rawQr': 'string <= 8 KiB (required)',
            'dryRun': 'bool (optional, default false)',
          },
          mutatesState: true,
          safetyBounds: 'Weight 20..350 kg, BF 2..70%, SMM 5..120 kg, never fetches URLs',
        ),
        AgentToolSchema(
          name: 'evaluate_routine_evolution',
          description:
              'Run stability-first ML routine evolution audit (strictly enforces 90..180 day tenure and multi-session plateau confirmation before suggesting swaps).',
          parameters: {
            'routineId': 'string (optional, defaults to active routine)',
            'minTenureDays': 'int 90..180 (optional, default 105)',
          },
          mutatesState: false,
        ),
        AgentToolSchema(
          name: 'plan_day_adjustments',
          description:
              'Run consistency-first 90-day ML readiness planner for a training day template (keeps sets/reps/weight steady unless clear progression or fatigue overload).',
          parameters: {
            'dayId': 'string (optional, defaults to first day of routine)',
            'routineId': 'string (optional, defaults to active routine)',
            'recentWindowDays': 'int 30..180 (optional, default 90)',
          },
          mutatesState: false,
        ),
        AgentToolSchema(
          name: 'apply_routine_swap',
          description:
              'Swap one exercise in a saved routine day template with full audit log and revert support.',
          parameters: {
            'routineId': 'string (optional, defaults to active routine)',
            'dayId': 'string (required)',
            'fromExerciseId': 'string (required)',
            'toExerciseId': 'string (required)',
            'reason': 'string (optional)',
          },
          mutatesState: true,
          safetyBounds:
              'Target exercise must exist in catalog, differ from source, and not duplicate an exercise already in the day',
        ),
        AgentToolSchema(
          name: 'update_settings',
          description:
              'Update app settings (weight unit, theme mode, AI recommendations toggle, training phase, session budgets, ignoredSubgroups, exerciseBaseWeightsKg) with full audit log and revert support.',
          parameters: {
            'weightUnit': 'kg | lb (optional)',
            'themeMode': 'light | dark | system (optional)',
            'aiRecommendationsEnabled': 'bool (optional)',
            'trainingPhase': 'string (optional)',
            'maxSetsPerDay': 'int 6..40 | null (optional)',
            'maxSessionMinutes': 'int 20..180 | null (optional)',
            'ignoredSubgroups': 'List<MuscleSubgroup name> (optional)',
            'exerciseBaseWeightsKg':
                'Map<exerciseId, double 0..200 | null> | null (optional; null value resets an exercise to default; null map resets all)',
          },
          mutatesState: true,
          safetyBounds:
              'Strict enum validation for weightUnit and themeMode; maxSetsPerDay 6..40; maxSessionMinutes 20..180; exerciseBaseWeightsKg 0..200 kg for valid exercises',
        ),
        AgentToolSchema(
          name: 'set_exercise_base_weight',
          description:
              'Configure or reset the unloaded base weight (sled, bar, Smith bar, lever, carriage) in kg for a plate-loaded exercise with full audit log and 1-tap revert.',
          parameters: {
            'exerciseId': 'string (required, valid catalog or custom exercise ID)',
            'baseWeightKg':
                'double 0..200 | null (null resets to commercial-gym default)',
          },
          mutatesState: true,
          safetyBounds:
              'Validates exerciseId exists and baseWeightKg is finite within 0..200 kg (or null to reset)',
        ),
        AgentToolSchema(
          name: 'update_routine_exercise',
          description:
              'Modify sets, reps, rest interval, supersetGroupId, or finalSetDrop of an exercise in a saved routine day template with full audit log and revert support.',
          parameters: {
            'routineId': 'string (optional, defaults to active routine)',
            'dayId': 'string (required)',
            'exerciseId': 'string (required)',
            'targetSets': 'int 1..10 (optional)',
            'targetReps': 'int 1..50 (optional)',
            'restSeconds': 'int 15..300 (optional)',
            'supersetGroupId': 'string | null (optional)',
            'finalSetDrop': 'bool (optional)',
          },
          mutatesState: true,
          safetyBounds:
              'targetSets 1..10, targetReps 1..50, restSeconds 15..300; at least one field must be provided',
        ),
        AgentToolSchema(
          name: 'add_routine_exercise',
          description:
              'Add an exercise to a saved routine day template with safe compound-first insert indexing, rest defaults, supersetGroupId, and finalSetDrop (audited + revertible).',
          parameters: {
            'routineId': 'string (optional, defaults to active routine)',
            'dayId': 'string (required)',
            'exerciseId': 'string (required)',
            'targetSets': 'int 1..10 (optional, default 3)',
            'targetReps': 'int 1..50 (optional, default 10)',
            'restSeconds': 'int 15..300 (optional, defaults by compound/isolation)',
            'position': 'int (optional 0-based insert index)',
            'insertIndex': 'int (optional 0-based insert index, alias for position)',
            'supersetGroupId': 'string (optional)',
            'finalSetDrop': 'bool (optional, default false)',
          },
          mutatesState: true,
          safetyBounds:
              'Exercise must exist in catalog/custom and not already exist in the target day',
        ),
        AgentToolSchema(
          name: 'remove_routine_exercise',
          description:
              'Remove an exercise from a saved routine day template with full audit log and revert support.',
          parameters: {
            'routineId': 'string (optional, defaults to active routine)',
            'dayId': 'string (required)',
            'exerciseId': 'string (required)',
          },
          mutatesState: true,
          safetyBounds: 'Day must retain at least 1 exercise',
        ),
        AgentToolSchema(
          name: 'update_routine_cardio',
          description:
              'Edit or remove warmupCardio and/or postCardio blocks on a routine training day (audited + revertible).',
          parameters: {
            'routineId': 'string (optional, defaults to active routine)',
            'dayId': 'string (required)',
            'warmupCardio':
                'object {type, targetMinutes, notes?} | null (optional; pass null to remove)',
            'postCardio':
                'object {type, targetMinutes, notes?} | null (optional; pass null to remove)',
          },
          mutatesState: true,
          safetyBounds:
              'type must be a valid CardioType name; targetMinutes 1..240; at least one of warmupCardio or postCardio must be provided',
        ),
        AgentToolSchema(
          name: 'get_full_snapshot',
          description:
              'Return a compact full app snapshot (active routine, all routines with days/exercises, customExercises metadata dictionary, recent workout history, body metrics, profile, physique targets, settings, active workout summary, pending inbox proposals).',
          parameters: {
            'historyLimit': 'int 1..100 (optional, default 30)',
            'metricsLimit': 'int 1..100 (optional, default 30)',
          },
          mutatesState: false,
        ),
        AgentToolSchema(
          name: 'get_all_history',
          description:
              'Return workout sessions and exercise logs across all exercises with optional limit, exerciseId, and sinceDate filters.',
          parameters: {
            'limit': 'int 1..100 (optional, default 30)',
            'exerciseId': 'string (optional)',
            'sinceDate': 'ISO-8601 date string (optional)',
          },
          mutatesState: false,
        ),
        AgentToolSchema(
          name: 'get_active_workout',
          description:
              'Return the currently in-progress workout session (day, exercises, warmups, working sets, completion state) or null.',
          parameters: {},
          mutatesState: false,
        ),
        AgentToolSchema(
          name: 'create_routine',
          description:
              'Create a new custom training routine with days, exercises (including supersetGroupId/finalSetDrop), and optional warmupCardio/postCardio blocks (audited + revertible).',
          parameters: {
            'name': 'string (required)',
            'description': 'string (optional)',
            'environment': 'gym | home | hotel | custom (optional, default custom)',
            'days':
                'List<{name, focus?, warmupCardio?, postCardio?, exercises: [{exerciseId, targetSets?, targetReps?, restSeconds?, supersetGroupId?, finalSetDrop?}]}> (required, 1..14 days)',
          },
          mutatesState: true,
          safetyBounds:
              '1..14 days, 1..30 valid catalog/custom exercises per day (no duplicates within a day), targetSets 1..10, targetReps 1..50, restSeconds 15..300',
        ),
        AgentToolSchema(
          name: 'delete_routine',
          description:
              'Delete a training routine by ID (audited + revertible; rejects deleting the last remaining routine).',
          parameters: {'routineId': 'string (required)'},
          mutatesState: true,
          safetyBounds: 'Must retain at least 1 routine in the app',
        ),
        AgentToolSchema(
          name: 'rename_routine',
          description:
              'Rename an existing routine and optionally update its description (audited + revertible).',
          parameters: {
            'routineId': 'string (required)',
            'name': 'string (required)',
            'description': 'string (optional)',
          },
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'add_routine_day',
          description:
              'Add a new training day to a routine with optional exercises and optional warmupCardio/postCardio blocks (audited + revertible).',
          parameters: {
            'routineId': 'string (optional, defaults to active routine)',
            'name': 'string (required)',
            'focus': 'string (optional)',
            'warmupCardio': 'object {type, targetMinutes, notes?} | null (optional)',
            'postCardio': 'object {type, targetMinutes, notes?} | null (optional)',
            'exercises':
                'List<{exerciseId, targetSets?, targetReps?, restSeconds?, supersetGroupId?, finalSetDrop?}> (optional)',
          },
          mutatesState: true,
          safetyBounds:
              'Valid exercise IDs (no duplicates within day), targetSets 1..10, targetReps 1..50, restSeconds 15..300',
        ),
        AgentToolSchema(
          name: 'remove_routine_day',
          description:
              'Remove a training day from a routine (audited + revertible; keeps >= 1 day per routine).',
          parameters: {
            'routineId': 'string (optional, defaults to active routine)',
            'dayId': 'string (required)',
          },
          mutatesState: true,
          safetyBounds: 'Routine must retain at least 1 training day',
        ),
        AgentToolSchema(
          name: 'reorder_routine_days',
          description:
              'Reorder training days in a routine by providing the exact permutation of dayIds (audited + revertible).',
          parameters: {
            'routineId': 'string (optional, defaults to active routine)',
            'dayIds': 'List<string> (required, exact permutation of existing day IDs)',
          },
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'reorder_routine_exercises',
          description:
              'Reorder exercises within a routine day by providing the exact permutation of exerciseIds (audited + revertible).',
          parameters: {
            'routineId': 'string (optional, defaults to active routine)',
            'dayId': 'string (required)',
            'exerciseIds':
                'List<string> (required, exact permutation of existing exercise IDs in the day)',
          },
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'log_body_measurement',
          description:
              'Log a body composition measurement (weight, optional body fat %, skeletal muscle mass, date, notes) with audit & revert.',
          parameters: {
            'weightKg': 'double 20..350 (required)',
            'bodyFatPercent': 'double 2..70 (optional)',
            'skeletalMuscleMassKg': 'double 5..120 (optional, <= 75% of weightKg)',
            'date': 'ISO-8601 date string (optional)',
            'notes': 'string (optional)',
          },
          mutatesState: true,
          safetyBounds:
              'weightKg 20..350, bodyFatPercent 2..70, skeletalMuscleMassKg 5..120 and <= 75% of weightKg',
        ),
        AgentToolSchema(
          name: 'delete_body_measurement',
          description:
              'Delete a body measurement entry by ID (audited + revertible).',
          parameters: {'measurementId': 'string (required)'},
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'add_custom_exercise',
          description:
              'Create a custom exercise in the exercise catalog (audited + revertible).',
          parameters: {
            'name': 'string (required)',
            'primaryMuscle': 'MuscleGroup name (required)',
            'equipment': 'EquipmentType name (required)',
            'secondaryMuscles': 'List<MuscleGroup name> (optional)',
            'notes': 'string (optional)',
          },
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'delete_workout_session',
          description:
              'Delete a completed workout session from history by sessionId (audited + revertible).',
          parameters: {'sessionId': 'string (required)'},
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'get_nutrition_summary',
          description:
              'Read today and recent (1..30 days) food logs, daily totals, Coach calorie/macro targets, on-device ML adaptive TDEE & weight trajectory forecast, and daily supplements status.',
          parameters: {
            'dateKey': 'YYYY-MM-DD local date (optional, default today)',
            'days': 'int 1..30 (optional, default 7)',
          },
          mutatesState: false,
        ),
        AgentToolSchema(
          name: 'log_food_entry',
          description:
              'Log a food or meal entry with calories and macros (optionally saving to the user\'s Personal Food Library).',
          parameters: {
            'name': 'string (required)',
            'calories': 'double 0..15000 (required)',
            'proteinGrams': 'double 0..1500 (optional)',
            'carbsGrams': 'double 0..1500 (optional)',
            'fatGrams': 'double 0..1500 (optional)',
            'dateKey': 'YYYY-MM-DD (optional, default today)',
            'mealSlot': 'breakfast | lunch | dinner | snack (optional)',
            'servings': 'double 0.05..50 (optional, default 1.0)',
            'servingLabel': 'string (optional)',
            'saveToLibrary': 'bool (optional, default false)',
          },
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'delete_food_entry',
          description: 'Delete a logged food entry by entryId (supports 1-tap revert).',
          parameters: {'entryId': 'string (required)'},
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'save_custom_food',
          description:
              'Save or update a reusable food item in the Personal Food Library.',
          parameters: {
            'id': 'string (optional, updates existing when provided)',
            'name': 'string (required)',
            'calories': 'double 0..10000 (required)',
            'proteinGrams': 'double 0..1000 (optional)',
            'carbsGrams': 'double 0..1000 (optional)',
            'fatGrams': 'double 0..1000 (optional)',
            'servingLabel': 'string (optional)',
            'servingGrams': 'double 1..5000 (optional)',
            'category': 'string (optional)',
            'brand': 'string (optional)',
            'barcode': '8..14 digit numeric string (optional)',
            'aliases': 'List<string> (optional)',
          },
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'log_supplement',
          description:
              'Mark or unmark a daily/recurring supplement (e.g. Creatine Monohydrate) as taken for a date.',
          parameters: {
            'supplementId': 'string (optional, default supp_creatine)',
            'dateKey': 'YYYY-MM-DD (optional, default today)',
            'taken': 'bool (optional, default true)',
            'slotKey': 'YYYY-MM-DD-HH (optional, for hourly schedules)',
          },
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'update_supplement_reminder',
          description:
              'Create or update a supplement reminder with daily, hourly, every_n_days, or weekly schedule.',
          parameters: {
            'id': 'string (optional; omit to create new)',
            'name': 'string (required for new)',
            'doseLabel': 'string (optional, e.g. 5 g)',
            'scheduleType': 'daily | hourly | every_n_days | weekly (optional)',
            'reminderHour': 'int 0..23 (optional, default 20)',
            'reminderMinute': 'int 0..59 (optional, default 0)',
            'intervalHours': 'int 1..12 (optional, for hourly)',
            'intervalDays': 'int 2..30 (optional, for every_n_days)',
            'weekdays': 'List<int> 1..7 (optional, for weekly)',
            'anchorDateKey': 'YYYY-MM-DD (optional, for every_n_days)',
            'enabled': 'bool (optional, default true)',
            'notes': 'string (optional)',
          },
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'delete_supplement_reminder',
          description: 'Delete a configured supplement reminder by id.',
          parameters: {'id': 'string (required)'},
          mutatesState: true,
        ),
        AgentToolSchema(
          name: 'batch',
          description:
              'Queue 1..100 mutating commands for 1-tap user confirmation in Coach AI Inbox (or execute read-only batches immediately).',
          parameters: {
            'ops':
                'List<{command, args?}> or JSON-encoded array string (required, 1..100 ops)',
            'stopOnError': 'bool (optional, default false)',
          },
          mutatesState: true,
          safetyBounds:
              '1..100 operations per batch; mutating batches require Inbox approval and support 1-tap revert; nested batch calls, governance commands (approve/reject/ignore/revert), unknown op keys, and forbidden keys are rejected fail-fast',
        ),
      ];

  /// Canonical set of all supported agent command names derived from [getToolSchemas].
  Set<String> get allowedCommands =>
      getToolSchemas().map((s) => s.name).toSet();

  /// Returns true if [command] mutates user/app state according to its schema.
  bool isMutatingCommand(String command) {
    final schema =
        getToolSchemas().firstWhereOrNull((s) => s.name == command);
    return schema?.mutatesState ?? true;
  }

  // Safe parameter extractors preventing uncaught TypeError/UnsupportedError.
  ({String? value, String? error}) _optString(
    Map<String, dynamic> args,
    String key,
  ) {
    final raw = args[key];
    if (raw == null) return (value: null, error: null);
    if (raw is! String) {
      return (value: null, error: 'Parameter "$key" must be a string.');
    }
    return (value: raw, error: null);
  }

  ({int? value, String? error}) _optInt(
    Map<String, dynamic> args,
    String key,
  ) {
    final raw = args[key];
    if (raw == null) return (value: null, error: null);
    if (raw is int) return (value: raw, error: null);
    if (raw is double && raw.isFinite && raw == raw.truncateToDouble()) {
      return (value: raw.toInt(), error: null);
    }
    return (value: null, error: 'Parameter "$key" must be an integer.');
  }

  ({double? value, String? error}) _optDouble(
    Map<String, dynamic> args,
    String key,
  ) {
    final raw = args[key];
    if (raw == null) return (value: null, error: null);
    if (raw is num && raw.isFinite) {
      return (value: raw.toDouble(), error: null);
    }
    return (value: null, error: 'Parameter "$key" must be a finite number.');
  }

  /// Executes a structured agent command with strict type and safety checks.
  Future<AgentCommandResult> executeCommand(
    String command,
    Map<String, dynamic> args, {
    String actor = 'agent',
  }) async {
    if (_containsForbiddenKeyDeep(args)) {
      return AgentCommandResult(
        ok: false,
        command: command,
        error: 'Forbidden argument key or excessive nesting depth.',
      );
    }

    final cleanActor = AgentSafety.sanitizeText(actor, fallback: 'agent');

    switch (command) {
      case 'get_schema':
        return AgentCommandResult(
          ok: true,
          command: command,
          data: {
            'version': '2.0',
            'protocol': 'copy-paste-json',
            'tools': getToolSchemas().map((t) => t.toJson()).toList(),
          },
        );

      case 'get_state':
        return AgentCommandResult(
          ok: true,
          command: command,
          data: {
            'activeRoutineId': _store.activeRoutineId,
            'activeRoutineName': _store.activeRoutine.name,
            'routines': _store.routines
                .map(
                  (r) => {
                    'id': r.id,
                    'name': r.name,
                    'environment': r.environment.name,
                    'dayCount': r.days.length,
                  },
                )
                .toList(),
            'aggressiveness': _store.aggressiveness.name,
            'weightUnit': _store.weightUnit.name,
            'themeMode': _store.themeMode.name,
            'sessionCount': _store.sessions.length,
            'hasActiveWorkout': _store.activeSession != null,
            'activeWorkoutDay': _store.activeSession?.dayName,
            'activeOverrides': _store.agentOverrides
                .map((k, v) => MapEntry(k, v.toJson())),
            'subgroupBiases': _store.subgroupBiases,
            'ignoredSubgroups': _store.ignoredSubgroups.toList()..sort(),
            'maxSetsPerDay': _store.maxSetsPerDay,
            'maxSessionMinutes': _store.maxSessionMinutes,
            'exerciseBaseWeightsKg': _store.exerciseBaseWeightsKg,
            'bodyMetricTrend': _store.bodyMetricTrend.toJson(),
          },
        );

      case 'list_exercises':
        final qRes = _optString(args, 'query');
        final mRes = _optString(args, 'muscle');
        final eRes = _optString(args, 'equipment');
        final err = qRes.error ?? mRes.error ?? eRes.error;
        if (err != null) {
          return AgentCommandResult(ok: false, command: command, error: err);
        }
        final query = AgentSafety.sanitizeText(qRes.value);
        final muscle = mRes.value != null && mRes.value!.isNotEmpty
            ? MuscleGroup.values.firstWhereOrNull((m) => m.name == mRes.value)
            : null;
        final equipment = eRes.value != null && eRes.value!.isNotEmpty
            ? EquipmentType.values.firstWhereOrNull((e) => e.name == eRes.value)
            : null;
        final matches = _store.searchExercises(
          query: query,
          muscle: muscle,
          equipment: equipment,
        );
        return AgentCommandResult(
          ok: true,
          command: command,
          data: {
            'count': matches.length,
            'exercises': matches
                .map(
                  (e) => {
                    'id': e.id,
                    'name': e.name,
                    'primaryMuscle': e.primaryMuscle.name,
                    'equipment': e.equipment.name,
                    'isBodyweight': e.isBodyweight,
                  },
                )
                .toList(),
          },
        );

      case 'get_history':
        final exRes = _optString(args, 'exerciseId');
        final limRes = _optInt(args, 'limit');
        if (exRes.error != null || limRes.error != null) {
          return AgentCommandResult(
            ok: false,
            command: command,
            error: exRes.error ?? limRes.error,
          );
        }
        final exerciseId = exRes.value;
        if (!AgentSafety.isValidId(exerciseId) ||
            _store.exerciseById(exerciseId!) == null) {
          return AgentCommandResult(
            ok: false,
            command: command,
            error: 'Unknown exerciseId "$exerciseId".',
          );
        }
        final limit = (limRes.value ?? 10).clamp(1, 50);
        final history = _store.historyForExercise(exerciseId).take(limit);
        return AgentCommandResult(
          ok: true,
          command: command,
          data: {
            'exerciseId': exerciseId,
            'sessions': history.map((s) {
              final log = s.exercises
                  .firstWhere((e) => e.exerciseId == exerciseId);
              return {
                'sessionId': s.id,
                'routineId': s.routineId,
                'dayName': s.dayName,
                'startedAt': s.startedAt.toIso8601String(),
                'sets': log.sets.map((st) => st.toJson()).toList(),
              };
            }).toList(),
          },
        );

      case 'get_body_metrics':
        final limRes = _optInt(args, 'limit');
        if (limRes.error != null) {
          return AgentCommandResult(
            ok: false,
            command: command,
            error: limRes.error,
          );
        }
        final limit = (limRes.value ?? 20).clamp(1, 100);
        final entries = _store.bodyMetrics.reversed.take(limit).toList();
        return AgentCommandResult(
          ok: true,
          command: command,
          data: {
            'trend': _store.bodyMetricTrend.toJson(),
            'entries': entries.map((e) => e.toJson()).toList(),
          },
        );

      case 'get_prediction':
        final exRes = _optString(args, 'exerciseId');
        final repRes = _optInt(args, 'desiredReps');
        if (exRes.error != null || repRes.error != null) {
          return AgentCommandResult(
            ok: false,
            command: command,
            error: exRes.error ?? repRes.error,
          );
        }
        final exerciseId = exRes.value;
        if (!AgentSafety.isValidId(exerciseId) ||
            _store.exerciseById(exerciseId!) == null) {
          return AgentCommandResult(
            ok: false,
            command: command,
            error: 'Unknown exerciseId "$exerciseId".',
          );
        }
        final desiredReps = repRes.value;
        if (desiredReps != null &&
            (desiredReps < AgentSafety.minReps ||
                desiredReps > AgentSafety.maxReps)) {
          return AgentCommandResult(
            ok: false,
            command: command,
            error: 'desiredReps must be between 1 and 50.',
          );
        }
        final pred = _store.predictForExercise(
          exerciseId,
          desiredReps: desiredReps,
        );
        return AgentCommandResult(
          ok: true,
          command: command,
          data: pred.toJson(),
        );

      case 'preview_rep_adjustment':
        final exRes = _optString(args, 'exerciseId');
        final fromRes = _optInt(args, 'fromReps');
        final toRes = _optInt(args, 'toReps');
        final wtRes = _optDouble(args, 'currentWeightKg');
        final err = exRes.error ?? fromRes.error ?? toRes.error ?? wtRes.error;
        if (err != null) {
          return AgentCommandResult(ok: false, command: command, error: err);
        }
        final exerciseId = exRes.value;
        final fromReps = fromRes.value;
        final toReps = toRes.value;
        final currentWeight = wtRes.value;
        if (!AgentSafety.isValidId(exerciseId) ||
            _store.exerciseById(exerciseId!) == null) {
          return AgentCommandResult(
            ok: false,
            command: command,
            error: 'Unknown exerciseId "$exerciseId".',
          );
        }
        if (fromReps == null ||
            toReps == null ||
            fromReps < 1 ||
            fromReps > 50 ||
            toReps < 1 ||
            toReps > 50) {
          return AgentCommandResult(
            ok: false,
            command: command,
            error: 'fromReps and toReps must be integers between 1 and 50.',
          );
        }
        if (currentWeight != null &&
            (currentWeight < 0 || currentWeight > AgentSafety.maxWeightKg)) {
          return AgentCommandResult(
            ok: false,
            command: command,
            error:
                'currentWeightKg must be between 0 and ${AgentSafety.maxWeightKg}.',
          );
        }
        final preview = _store.previewRepChange(
          exerciseId: exerciseId,
          fromReps: fromReps,
          toReps: toReps,
          currentWeightKg: currentWeight,
        );
        return AgentCommandResult(
          ok: true,
          command: command,
          data: preview.toJson(),
        );

      case 'propose_adjustment':
        return _handleAdjustment(
          args,
          actor: cleanActor,
          applyImmediately: false,
        );

      case 'apply_adjustment':
        return _handleAdjustment(
          args,
          actor: cleanActor,
          applyImmediately: true,
        );

      case 'approve_proposal':
        return _handleApproveProposal(args);

      case 'reject_proposal':
        return _handleRejectProposal(args);

      case 'ignore_proposal':
        return _handleIgnoreProposal(args);

      case 'revert_audit_entry':
        return _handleRevertAuditEntry(args);

      case 'switch_routine':
        return _handleSwitchRoutine(args, actor: cleanActor);

      case 'set_aggressiveness':
        return _handleSetAggressiveness(args, actor: cleanActor);

      case 'update_subgroup_bias':
        return _handleUpdateSubgroupBias(args, actor: cleanActor);

      case 'get_audit_log':
        final limRes = _optInt(args, 'limit');
        if (limRes.error != null) {
          return AgentCommandResult(
            ok: false,
            command: command,
            error: limRes.error,
          );
        }
        final limit = (limRes.value ?? 25).clamp(1, 100);
        return AgentCommandResult(
          ok: true,
          command: command,
          data: {
            'entries': _store.agentAuditLog
                .take(limit)
                .map((e) => e.toJson())
                .toList(),
          },
        );

      case 'get_profile':
        return AgentCommandResult(
          ok: true,
          command: command,
          data: _store.userProfile.toJson(),
        );

      case 'get_physique_targets':
        return AgentCommandResult(
          ok: true,
          command: command,
          data: _store.physiqueTargets.toJson(),
        );

      case 'get_science_insights':
        return AgentCommandResult(
          ok: true,
          command: command,
          data: _store.computeScienceInsights().toJson(),
        );

      case 'update_profile':
        return _handleUpdateProfile(args, actor: cleanActor);

      case 'import_qr_measurement':
        return _handleImportQrMeasurement(args, actor: cleanActor);

      case 'evaluate_routine_evolution':
        return _handleEvaluateRoutineEvolution(args);

      case 'plan_day_adjustments':
        return _handlePlanDayAdjustments(args);

      case 'apply_routine_swap':
        return _handleApplyRoutineSwap(args, actor: cleanActor);

      case 'update_settings':
        return _handleUpdateSettings(args, actor: cleanActor);

      case 'set_exercise_base_weight':
        return _handleSetExerciseBaseWeight(args, actor: cleanActor);

      case 'update_routine_exercise':
        return _handleUpdateRoutineExercise(args, actor: cleanActor);

      case 'add_routine_exercise':
        return _handleAddRoutineExercise(args, actor: cleanActor);

      case 'remove_routine_exercise':
        return _handleRemoveRoutineExercise(args, actor: cleanActor);

      case 'update_routine_cardio':
        return _handleUpdateRoutineCardio(args, actor: cleanActor);

      case 'get_full_snapshot':
        return _handleGetFullSnapshot(args);

      case 'get_all_history':
        return _handleGetAllHistory(args);

      case 'get_active_workout':
        return _handleGetActiveWorkout();

      case 'create_routine':
        return _handleCreateRoutine(args, actor: cleanActor);

      case 'delete_routine':
        return _handleDeleteRoutine(args, actor: cleanActor);

      case 'rename_routine':
        return _handleRenameRoutine(args, actor: cleanActor);

      case 'add_routine_day':
        return _handleAddRoutineDay(args, actor: cleanActor);

      case 'remove_routine_day':
        return _handleRemoveRoutineDay(args, actor: cleanActor);

      case 'reorder_routine_days':
        return _handleReorderRoutineDays(args, actor: cleanActor);

      case 'reorder_routine_exercises':
        return _handleReorderRoutineExercises(args, actor: cleanActor);

      case 'log_body_measurement':
        return _handleLogBodyMeasurement(args, actor: cleanActor);

      case 'delete_body_measurement':
        return _handleDeleteBodyMeasurement(args, actor: cleanActor);

      case 'add_custom_exercise':
        return _handleAddCustomExercise(args, actor: cleanActor);

      case 'delete_workout_session':
        return _handleDeleteWorkoutSession(args, actor: cleanActor);

      case 'get_nutrition_summary':
        return _handleGetNutritionSummary(args);

      case 'log_food_entry':
        return _handleLogFoodEntry(args, actor: cleanActor);

      case 'delete_food_entry':
        return _handleDeleteFoodEntry(args, actor: cleanActor);

      case 'save_custom_food':
        return _handleSaveCustomFood(args, actor: cleanActor);

      case 'log_supplement':
        return _handleLogSupplement(args, actor: cleanActor);

      case 'update_supplement_reminder':
        return _handleUpdateSupplementReminder(args, actor: cleanActor);

      case 'delete_supplement_reminder':
        return _handleDeleteSupplementReminder(args, actor: cleanActor);

      case 'batch':
        return _handleBatch(args, actor: cleanActor);

      default:
        return AgentCommandResult(
          ok: false,
          command: command,
          error: 'Unknown command "$command".',
        );
    }
  }

  /// Snaps [weightKg] to equipment increments while strictly keeping it inside
  /// the safety-clamped range `[minAllowed, maxAllowed]` and `<= maxWeightKg`.
  double _snapWithinSafetyBounds({
    required double weightKg,
    required Exercise exercise,
    required double baselineWeightKg,
  }) {
    if (exercise.isBodyweight || weightKg <= 0) return 0.0;
    final baseArg = PlateLoaderEngine.isPlateLoaded(exercise)
        ? _store.effectiveBaseWeightKg(exercise)
        : null;
    final snapped = _store.engine.snapWeightKg(
      weightKg,
      exercise,
      baseWeightKg: baseArg,
    );
    if (baselineWeightKg <= 0) {
      return snapped.clamp(0.0, AgentSafety.maxWeightKg);
    }
    final maxDelta = math.max(
      baselineWeightKg * AgentSafety.maxRelativeStepChange,
      AgentSafety.minAbsoluteStepAllowanceKg,
    );
    final minAllowed = math.max(0.0, baselineWeightKg - maxDelta);
    final maxAllowed =
        math.min(AgentSafety.maxWeightKg, baselineWeightKg + maxDelta);
    if (snapped <= maxAllowed && snapped >= minAllowed) return snapped;

    if (snapped > maxAllowed) {
      final floored = _store.engine.snapDownWeightKg(
        maxAllowed,
        exercise,
        baseWeightKg: baseArg,
      );
      final bounded = floored > maxAllowed ? maxAllowed : floored;
      return double.parse(
        bounded.clamp(0.0, AgentSafety.maxWeightKg).toStringAsFixed(2),
      );
    } else {
      var candidate = _store.engine.snapDownWeightKg(
        minAllowed,
        exercise,
        baseWeightKg: baseArg,
      );
      if (candidate < minAllowed) {
        final stepped = _store.engine.stepUpWeightKg(
          candidate,
          exercise,
          baseWeightKg: baseArg,
        );
        if (stepped <= maxAllowed) candidate = stepped;
      }
      if (candidate > maxAllowed) candidate = maxAllowed;
      return double.parse(
        candidate.clamp(0.0, AgentSafety.maxWeightKg).toStringAsFixed(2),
      );
    }
  }

  Future<AgentCommandResult> _handleAdjustment(
    Map<String, dynamic> args, {
    required String actor,
    required bool applyImmediately,
  }) async {
    final command =
        applyImmediately ? 'apply_adjustment' : 'propose_adjustment';

    final exRes = _optString(args, 'exerciseId');
    final wtRes = _optDouble(args, 'weightKg');
    final repRes = _optInt(args, 'reps');
    final reasonRes = _optString(args, 'reason');
    final expRes = _optInt(args, 'expiresAfterSessions');
    final err = exRes.error ??
        wtRes.error ??
        repRes.error ??
        reasonRes.error ??
        expRes.error;
    if (err != null) {
      return AgentCommandResult(ok: false, command: command, error: err);
    }

    final exerciseId = exRes.value;
    final exercise = AgentSafety.isValidId(exerciseId)
        ? _store.exerciseById(exerciseId!)
        : null;
    if (exercise == null) {
      return AgentCommandResult(
        ok: false,
        command: command,
        error: 'Unknown exerciseId "$exerciseId".',
      );
    }

    final rawWeight = wtRes.value;
    final rawReps = repRes.value;
    if (rawWeight == null || rawReps == null) {
      return AgentCommandResult(
        ok: false,
        command: command,
        error: 'weightKg and reps are required.',
      );
    }

    // Always anchor safety validation to the true ML baseline (activeOverride: null)
    // so repeated apply_adjustment calls can NEVER ratchet past ±25%.
    final baselinePred = _store.predictBaselineForExercise(
      exercise.id,
      desiredReps: rawReps.clamp(1, 50),
    );
    final safety = AgentSafety.validateAdjustment(
      proposedWeightKg: rawWeight,
      proposedReps: rawReps,
      baselineWeightKg: baselinePred.recommendedWeightKg,
      isBodyweight: exercise.isBodyweight,
    );

    if (!safety.allowed) {
      return AgentCommandResult(
        ok: false,
        command: command,
        error: safety.rejectionReason ?? 'Adjustment rejected by safety bounds.',
      );
    }

    final snappedWeight = _snapWithinSafetyBounds(
      weightKg: safety.safeWeightKg,
      exercise: exercise,
      baselineWeightKg: baselinePred.recommendedWeightKg,
    );
    final reason = AgentSafety.sanitizeText(
      reasonRes.value,
      fallback: 'Agent recommendation adjustment',
    );
    final expires = (expRes.value ?? 1).clamp(1, 10);

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final previousOverride = _store.agentOverrides[exercise.id];
    final auditEntry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: command,
      summary:
          '${applyImmediately ? "Applied" : "Proposed"} ${exercise.name}: ${snappedWeight.toStringAsFixed(1)} kg × ${safety.safeReps} ($reason)',
      payload: {
        'exerciseId': exercise.id,
        'weightKg': snappedWeight,
        'reps': safety.safeReps,
        'reason': reason,
        'expiresAfterSessions': expires,
      },
      previousState: {
        'exerciseId': exercise.id,
        'previousOverride': previousOverride?.toJson(),
      },
      status: applyImmediately
          ? AgentAuditStatus.applied
          : AgentAuditStatus.proposed,
      safetyNotes: safety.notes,
    );

    if (applyImmediately) {
      final override = AgentRecommendationOverride(
        exerciseId: exercise.id,
        weightKg: snappedWeight,
        reps: safety.safeReps,
        reason: reason,
        appliedAt: auditEntry.timestamp,
        auditId: auditId,
        expiresAfterSessions: expires,
      );
      await _store.recordAgentOverride(
        override: override,
        auditEntry: auditEntry,
      );
    } else {
      await _store.appendAuditEntry(auditEntry);
    }

    return AgentCommandResult(
      ok: true,
      command: command,
      auditId: auditId,
      safetyClamped: safety.clamped,
      data: {
        'auditEntry': auditEntry.toJson(),
        'weightKg': snappedWeight,
        'reps': safety.safeReps,
      },
    );
  }

  Future<AgentCommandResult> _handleApproveProposal(
    Map<String, dynamic> args,
  ) async {
    final idRes = _optString(args, 'auditId');
    if (idRes.error != null) {
      return AgentCommandResult(
        ok: false,
        command: 'approve_proposal',
        error: idRes.error,
      );
    }
    final auditId = idRes.value;
    final entry =
        _store.agentAuditLog.firstWhereOrNull((e) => e.id == auditId);
    if (entry == null) {
      return AgentCommandResult(
        ok: false,
        command: 'approve_proposal',
        error: 'Audit entry "$auditId" not found.',
      );
    }
    if (entry.status != AgentAuditStatus.proposed) {
      return AgentCommandResult(
        ok: false,
        command: 'approve_proposal',
        error: 'Audit entry "$auditId" is already ${entry.status.name}.',
      );
    }

    if (entry.action == 'batch') {
      return _handleApproveBatchProposal(entry);
    }

    final exerciseId = entry.payload['exerciseId'];
    final rawWeight = entry.payload['weightKg'];
    final rawReps = entry.payload['reps'];
    if (exerciseId is! String ||
        !AgentSafety.isValidId(exerciseId) ||
        rawWeight is! num ||
        rawReps is! int) {
      return const AgentCommandResult(
        ok: false,
        command: 'approve_proposal',
        error: 'Proposal payload is malformed or incomplete.',
      );
    }

    final exercise = _store.exerciseById(exerciseId);
    if (exercise == null) {
      return AgentCommandResult(
        ok: false,
        command: 'approve_proposal',
        error: 'Exercise "$exerciseId" no longer exists.',
      );
    }

    // Re-validate safety bounds against current ML baseline before applying.
    final baselinePred = _store.predictBaselineForExercise(
      exercise.id,
      desiredReps: rawReps.clamp(1, 50),
    );
    final safety = AgentSafety.validateAdjustment(
      proposedWeightKg: rawWeight.toDouble(),
      proposedReps: rawReps,
      baselineWeightKg: baselinePred.recommendedWeightKg,
      isBodyweight: exercise.isBodyweight,
    );
    if (!safety.allowed) {
      return AgentCommandResult(
        ok: false,
        command: 'approve_proposal',
        error: safety.rejectionReason ??
            'Proposal rejected by safety bounds on approval.',
      );
    }

    final snappedWeight = _snapWithinSafetyBounds(
      weightKg: safety.safeWeightKg,
      exercise: exercise,
      baselineWeightKg: baselinePred.recommendedWeightKg,
    );
    final rawReason = entry.payload['reason'];
    final reason = AgentSafety.sanitizeText(
      rawReason is String ? rawReason : null,
      fallback: 'Approved proposal',
    );
    final rawExpires = entry.payload['expiresAfterSessions'];
    final expires = (rawExpires is int ? rawExpires : 1).clamp(1, 10);

    // Snapshot previousOverride at approval time so revert restores accurately.
    final previousAtApproval = _store.agentOverrides[exercise.id];
    final updated = entry.copyWith(
      status: AgentAuditStatus.applied,
      safetyNotes: safety.notes ?? entry.safetyNotes,
      previousState: {
        'exerciseId': exercise.id,
        'previousOverride': previousAtApproval?.toJson(),
      },
    );

    final override = AgentRecommendationOverride(
      exerciseId: exercise.id,
      weightKg: snappedWeight,
      reps: safety.safeReps,
      reason: reason,
      appliedAt: DateTime.now(),
      auditId: entry.id,
      expiresAfterSessions: expires,
    );

    await _store.applyApprovedOverride(
      override: override,
      updatedAuditEntry: updated,
    );

    return AgentCommandResult(
      ok: true,
      command: 'approve_proposal',
      auditId: entry.id,
      safetyClamped: safety.clamped,
      data: {
        'auditEntry': updated.toJson(),
        'weightKg': snappedWeight,
        'reps': safety.safeReps,
      },
    );
  }

  Future<AgentCommandResult> _handleRejectProposal(
    Map<String, dynamic> args,
  ) async {
    final idRes = _optString(args, 'auditId');
    if (idRes.error != null) {
      return AgentCommandResult(
        ok: false,
        command: 'reject_proposal',
        error: idRes.error,
      );
    }
    final auditId = idRes.value;
    final entry =
        _store.agentAuditLog.firstWhereOrNull((e) => e.id == auditId);
    if (entry == null) {
      return AgentCommandResult(
        ok: false,
        command: 'reject_proposal',
        error: 'Audit entry "$auditId" not found.',
      );
    }
    if (entry.status != AgentAuditStatus.proposed) {
      return AgentCommandResult(
        ok: false,
        command: 'reject_proposal',
        error:
            'Only pending proposals can be rejected (status: ${entry.status.name}).',
      );
    }

    final rejected = entry.copyWith(status: AgentAuditStatus.rejected);
    await _store.updateAuditEntry(rejected);
    return AgentCommandResult(
      ok: true,
      command: 'reject_proposal',
      auditId: entry.id,
      data: {'auditEntry': rejected.toJson()},
    );
  }

  Future<AgentCommandResult> _handleIgnoreProposal(
    Map<String, dynamic> args,
  ) async {
    final idRes = _optString(args, 'auditId');
    if (idRes.error != null) {
      return AgentCommandResult(
        ok: false,
        command: 'ignore_proposal',
        error: idRes.error,
      );
    }
    final auditId = idRes.value;
    final entry =
        _store.agentAuditLog.firstWhereOrNull((e) => e.id == auditId);
    if (entry == null) {
      return AgentCommandResult(
        ok: false,
        command: 'ignore_proposal',
        error: 'Audit entry "$auditId" not found.',
      );
    }
    if (entry.status != AgentAuditStatus.proposed) {
      return AgentCommandResult(
        ok: false,
        command: 'ignore_proposal',
        error:
            'Only pending proposals can be ignored (status: ${entry.status.name}).',
      );
    }

    await _store.ignoreProposal(entry.id);
    final ignored = _store.agentAuditLog
            .firstWhereOrNull((e) => e.id == entry.id) ??
        entry.copyWith(status: AgentAuditStatus.ignored);
    return AgentCommandResult(
      ok: true,
      command: 'ignore_proposal',
      auditId: entry.id,
      data: {'auditEntry': ignored.toJson()},
    );
  }

  Future<AgentCommandResult> _handleRevertAuditEntry(
    Map<String, dynamic> args,
  ) async {
    final idRes = _optString(args, 'auditId');
    if (idRes.error != null) {
      return AgentCommandResult(
        ok: false,
        command: 'revert_audit_entry',
        error: idRes.error,
      );
    }
    final auditId = idRes.value;
    final entry =
        _store.agentAuditLog.firstWhereOrNull((e) => e.id == auditId);
    if (entry == null) {
      return AgentCommandResult(
        ok: false,
        command: 'revert_audit_entry',
        error: 'Audit entry "$auditId" not found.',
      );
    }
    if (entry.status != AgentAuditStatus.applied) {
      return AgentCommandResult(
        ok: false,
        command: 'revert_audit_entry',
        error:
            'Only applied audit entries can be reverted (status: ${entry.status.name}).',
      );
    }

    final prev = entry.previousState;
    if (entry.action == 'apply_adjustment' ||
        entry.action == 'propose_adjustment') {
      final rawExId = prev?['exerciseId'] ?? entry.payload['exerciseId'];
      if (rawExId is String && AgentSafety.isValidId(rawExId)) {
        final prevOverrideJson = prev?['previousOverride'];
        AgentRecommendationOverride? safeOverride;
        if (prevOverrideJson is Map<String, dynamic>) {
          final parsed = AgentRecommendationOverride.fromJson(prevOverrideJson);
          final exercise = _store.exerciseById(rawExId);
          if (!AgentSafety.isValidId(parsed.exerciseId) ||
              parsed.exerciseId != rawExId ||
              exercise == null) {
            return AgentCommandResult(
              ok: false,
              command: 'revert_audit_entry',
              error:
                  'Audit entry "$auditId" contains an invalid previousOverride.',
            );
          }
          final rawW = (prevOverrideJson['weightKg'] as num?)?.toDouble() ??
              parsed.weightKg;
          final rawR =
              (prevOverrideJson['reps'] as num?)?.toInt() ?? parsed.reps;
          final baseline = _store.predictBaselineForExercise(
            rawExId,
            desiredReps: parsed.reps,
          );
          final check = AgentSafety.validateAdjustment(
            proposedWeightKg: rawW,
            proposedReps: rawR,
            baselineWeightKg: baseline.recommendedWeightKg,
            isBodyweight: exercise.isBodyweight,
          );
          if (!check.allowed) {
            return AgentCommandResult(
              ok: false,
              command: 'revert_audit_entry',
              error: check.rejectionReason ??
                  'Audit entry "$auditId" previousOverride failed safety validation.',
            );
          }
          safeOverride = AgentRecommendationOverride(
            exerciseId: parsed.exerciseId,
            weightKg: check.safeWeightKg,
            reps: check.safeReps,
            reason: AgentSafety.sanitizeText(
              parsed.reason,
              fallback: 'Agent adjustment',
            ),
            appliedAt: parsed.appliedAt,
            auditId: parsed.auditId,
            expiresAfterSessions: parsed.expiresAfterSessions,
          );
        }
        await _store.restoreAgentOverride(rawExId, safeOverride);
      }
    } else if (entry.action == 'switch_routine') {
      final prevRoutineId = prev?['activeRoutineId'];
      if (prevRoutineId is String && prevRoutineId.isNotEmpty) {
        await _store.switchRoutine(prevRoutineId);
      }
    } else if (entry.action == 'set_aggressiveness') {
      final prevAgg = prev?['aggressiveness'];
      if (prevAgg is String && prevAgg.isNotEmpty) {
        await _store.setAggressiveness(
          ProgressionAggressiveness.fromName(prevAgg),
        );
      }
    } else if (entry.action == 'update_subgroup_bias') {
      final rawPrev = prev?['subgroupBiases'];
      final restored = <String, double>{};
      if (rawPrev is Map) {
        for (final e in rawPrev.entries) {
          if (e.key is String && e.value is num && (e.value as num).isFinite) {
            restored[e.key as String] = (e.value as num).toDouble();
          }
        }
      }
      await _store.setSubgroupBiases(restored);
      final rawPrevIgnored = prev?['ignoredSubgroups'];
      if (rawPrevIgnored is List) {
        await _store.setIgnoredSubgroups(
          rawPrevIgnored.whereType<String>().toSet(),
        );
      }
    } else if (entry.action == 'update_profile') {
      final prevProfile = prev?['userProfile'];
      if (prevProfile is Map<String, dynamic>) {
        await _store.updateUserProfile(UserProfile.fromJson(prevProfile));
      }
    } else if (entry.action == 'import_qr_measurement') {
      final entryId = entry.payload['id'];
      if (entryId is String && entryId.isNotEmpty) {
        await _store.deleteBodyMetric(entryId);
      }
    } else if (entry.action == 'apply_routine_swap') {
      final routineId = prev?['routineId'] ?? entry.payload['routineId'];
      final prevDayRaw = prev?['day'];
      if (routineId is String &&
          AgentSafety.isValidId(routineId) &&
          prevDayRaw is Map<String, dynamic>) {
        final restored = await _store.updateTrainingDayInRoutine(
          routineId,
          TrainingDayTemplate.fromJson(prevDayRaw),
        );
        if (!restored) {
          return AgentCommandResult(
            ok: false,
            command: 'revert_audit_entry',
            error:
                'Could not revert routine swap "$auditId" (routine or day no longer exists).',
          );
        }
      } else {
        final dayId = prev?['dayId'] ?? entry.payload['dayId'];
        final origFrom =
            prev?['fromExerciseId'] ?? entry.payload['fromExerciseId'];
        final swappedTo = prev?['toExerciseId'] ?? entry.payload['toExerciseId'];
        if (routineId is! String ||
            dayId is! String ||
            origFrom is! String ||
            swappedTo is! String ||
            !AgentSafety.isValidId(routineId) ||
            !AgentSafety.isValidId(dayId) ||
            !AgentSafety.isValidId(origFrom) ||
            !AgentSafety.isValidId(swappedTo)) {
          return AgentCommandResult(
            ok: false,
            command: 'revert_audit_entry',
            error: 'Audit entry "$auditId" has malformed routine swap metadata.',
          );
        }
        final revertedSwap = await _store.applyRoutineExerciseSwap(
          routineId: routineId,
          dayId: dayId,
          fromExerciseId: swappedTo,
          toExerciseId: origFrom,
        );
        if (!revertedSwap) {
          return AgentCommandResult(
            ok: false,
            command: 'revert_audit_entry',
            error:
                'Could not revert routine swap "$auditId" (routine day or exercise changed).',
          );
        }
      }
    } else if (entry.action == 'update_settings') {
      final prevUnit = prev?['weightUnit'];
      if (prevUnit is String) {
        await _store.setWeightUnit(WeightUnit.fromName(prevUnit));
      }
      final prevTheme = prev?['themeMode'];
      if (prevTheme is String) {
        await _store.setThemeMode(AppThemeMode.fromName(prevTheme));
      }
      final prevAi = prev?['aiRecommendationsEnabled'];
      if (prevAi is bool) {
        await _store.setAiRecommendationsEnabled(prevAi);
      }
      final prevPhase = prev?['trainingPhase'];
      if (prevPhase is String && prevPhase.isNotEmpty) {
        await _store.setTrainingPhase(prevPhase);
      }
      if (prev != null && prev.containsKey('maxSetsPerDay')) {
        final rawPrevMaxSets = prev['maxSetsPerDay'];
        await _store.setMaxSetsPerDay(
          rawPrevMaxSets is num && rawPrevMaxSets.isFinite
              ? rawPrevMaxSets.toInt()
              : null,
        );
      }
      if (prev != null && prev.containsKey('maxSessionMinutes')) {
        final rawPrevMaxMins = prev['maxSessionMinutes'];
        await _store.setMaxSessionMinutes(
          rawPrevMaxMins is num && rawPrevMaxMins.isFinite
              ? rawPrevMaxMins.toInt()
              : null,
        );
      }
      final rawPrevIgnored = prev?['ignoredSubgroups'];
      if (rawPrevIgnored is List) {
        await _store.setIgnoredSubgroups(
          rawPrevIgnored.whereType<String>().toSet(),
        );
      }
      final rawPrevBaseWeights = prev?['exerciseBaseWeightsKg'];
      if (rawPrevBaseWeights is Map) {
        final restored = <String, double>{};
        for (final entry in rawPrevBaseWeights.entries) {
          if (entry.key is String &&
              entry.value is num &&
              (entry.value as num).isFinite) {
            restored[entry.key as String] = (entry.value as num).toDouble();
          }
        }
        await _store.setExerciseBaseWeightsMap(restored);
      }
    } else if (entry.action == 'set_exercise_base_weight') {
      final exId = prev?['exerciseId'];
      if (exId is! String || !AgentSafety.isValidId(exId)) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error: 'Invalid previous exerciseId for "$auditId".',
        );
      }
      final rawPrevWeight = prev?['previousBaseWeightKg'];
      double? prevWeight;
      if (rawPrevWeight == null) {
        prevWeight = null;
      } else if (rawPrevWeight is num &&
          rawPrevWeight.isFinite &&
          rawPrevWeight >= PlateLoaderEngine.minBaseWeightKg &&
          rawPrevWeight <= PlateLoaderEngine.maxBaseWeightKg) {
        prevWeight = rawPrevWeight.toDouble();
      } else {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error:
              'Invalid previousBaseWeightKg in audit entry "$auditId" (expected null or finite 0..200 kg).',
        );
      }
      await _store.setExerciseBaseWeight(exId, prevWeight);
    } else if (entry.action == 'update_routine_exercise' ||
        entry.action == 'add_routine_exercise' ||
        entry.action == 'remove_routine_exercise' ||
        entry.action == 'update_routine_cardio') {
      final routineId = prev?['routineId'];
      final prevDayRaw = prev?['day'];
      if (routineId is! String ||
          !AgentSafety.isValidId(routineId) ||
          prevDayRaw is! Map<String, dynamic>) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error: 'Audit entry "$auditId" has malformed routine day snapshot.',
        );
      }
      final restored = await _store.updateTrainingDayInRoutine(
        routineId,
        TrainingDayTemplate.fromJson(prevDayRaw),
      );
      if (!restored) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error:
              'Could not revert routine change "$auditId" (routine or day no longer exists).',
        );
      }
    } else if (entry.action == 'create_routine') {
      final routineId = prev?['routineId'] ?? entry.payload['routineId'];
      if (routineId is! String || !AgentSafety.isValidId(routineId)) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error: 'Audit entry "$auditId" has malformed routineId.',
        );
      }
      final deleted = await _store.deleteRoutine(routineId);
      if (!deleted) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error:
              'Could not revert create_routine "$auditId" (routine missing or is the last remaining routine).',
        );
      }
    } else if (entry.action == 'delete_routine') {
      final rawRoutine = prev?['routine'];
      if (rawRoutine is! Map<String, dynamic>) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error: 'Audit entry "$auditId" is missing deleted routine snapshot.',
        );
      }
      final prevIndex = prev?['index'] is int ? prev!['index'] as int : null;
      final prevActiveId = prev?['previousActiveRoutineId'] as String?;
      final restored = await _store.restoreRoutine(
        Routine.fromJson(rawRoutine),
        index: prevIndex,
        restoreActiveRoutineId: prevActiveId,
      );
      if (!restored) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error: 'Could not restore deleted routine "$auditId".',
        );
      }
    } else if (entry.action == 'rename_routine') {
      final routineId = prev?['routineId'] ?? entry.payload['routineId'];
      final prevName = prev?['name'];
      final prevDesc = prev?['description'];
      if (routineId is! String ||
          prevName is! String ||
          prevDesc is! String) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error: 'Audit entry "$auditId" has malformed rename_routine snapshot.',
        );
      }
      final current =
          _store.routines.firstWhereOrNull((r) => r.id == routineId);
      if (current == null) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error: 'Routine "$routineId" no longer exists.',
        );
      }
      await _store.updateRoutine(
        current.copyWith(name: prevName, description: prevDesc),
      );
    } else if (entry.action == 'add_routine_day') {
      final routineId = prev?['routineId'] ?? entry.payload['routineId'];
      final dayId = prev?['dayId'] ?? entry.payload['dayId'];
      if (routineId is! String || dayId is! String) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error: 'Audit entry "$auditId" has malformed add_routine_day metadata.',
        );
      }
      final routine =
          _store.routines.firstWhereOrNull((r) => r.id == routineId);
      if (routine == null || routine.days.length <= 1) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error:
              'Could not revert add_routine_day "$auditId" (routine missing or must retain >=1 training day).',
        );
      }
      final removed =
          await _store.removeTrainingDayFromRoutine(routineId, dayId);
      if (!removed) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error:
              'Could not revert add_routine_day "$auditId" (routine or day missing).',
        );
      }
    } else if (entry.action == 'remove_routine_day') {
      final routineId = prev?['routineId'] ?? entry.payload['routineId'];
      final rawDay = prev?['day'];
      final prevIndex = prev?['index'] is int ? prev!['index'] as int : null;
      if (routineId is! String || rawDay is! Map<String, dynamic>) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error:
              'Audit entry "$auditId" has malformed remove_routine_day snapshot.',
        );
      }
      final restored = await _store.insertTrainingDayInRoutine(
        routineId,
        TrainingDayTemplate.fromJson(rawDay),
        index: prevIndex,
      );
      if (!restored) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error:
              'Could not restore removed day "$auditId" (routine missing or day already exists).',
        );
      }
    } else if (entry.action == 'reorder_routine_days') {
      final routineId = prev?['routineId'] ?? entry.payload['routineId'];
      final rawPrevIds = prev?['dayIds'];
      if (routineId is! String || rawPrevIds is! List) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error:
              'Audit entry "$auditId" has malformed reorder_routine_days snapshot.',
        );
      }
      final prevIds = rawPrevIds.whereType<String>().toList();
      final restored =
          await _store.reorderTrainingDaysByIds(routineId, prevIds);
      if (!restored) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error:
              'Could not revert reorder_routine_days "$auditId" (routine days changed).',
        );
      }
    } else if (entry.action == 'reorder_routine_exercises') {
      final routineId = prev?['routineId'];
      final prevDayRaw = prev?['day'];
      if (routineId is! String ||
          !AgentSafety.isValidId(routineId) ||
          prevDayRaw is! Map<String, dynamic>) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error:
              'Audit entry "$auditId" has malformed reorder_routine_exercises snapshot.',
        );
      }
      final restored = await _store.updateTrainingDayInRoutine(
        routineId,
        TrainingDayTemplate.fromJson(prevDayRaw),
      );
      if (!restored) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error:
              'Could not revert reorder_routine_exercises "$auditId" (routine or day missing).',
        );
      }
    } else if (entry.action == 'log_body_measurement') {
      final entryId = entry.payload['id'];
      if (entryId is String && entryId.isNotEmpty) {
        await _store.deleteBodyMetric(entryId);
      }
    } else if (entry.action == 'delete_body_measurement') {
      final rawMetric = prev?['entry'];
      if (rawMetric is! Map<String, dynamic>) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error:
              'Audit entry "$auditId" is missing deleted body measurement snapshot.',
        );
      }
      await _store.restoreBodyMetric(BodyMetricEntry.fromJson(rawMetric));
    } else if (entry.action == 'add_custom_exercise') {
      final exId = entry.payload['exerciseId'];
      if (exId is String && exId.isNotEmpty) {
        await _store.deleteCustomExercise(exId);
      }
    } else if (entry.action == 'delete_workout_session') {
      final rawSession = prev?['session'];
      if (rawSession is! Map<String, dynamic>) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error:
              'Audit entry "$auditId" is missing deleted workout session snapshot.',
        );
      }
      await _store.restoreWorkoutSession(WorkoutSession.fromJson(rawSession));
    } else if (entry.action == 'batch') {
      final rawDomain = prev?['domainState'];
      if (rawDomain is! Map<String, dynamic>) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error: 'Audit entry "$auditId" is missing pre-batch domainState.',
        );
      }
      final rawRoutines = rawDomain['routines'];
      final activeRoutineId = rawDomain['activeRoutineId'];
      final rawAgg = rawDomain['aggressiveness'];
      final rawUnit = rawDomain['weightUnit'];
      final rawTheme = rawDomain['themeMode'];
      final rawPhase = rawDomain['trainingPhase'];
      final rawAi = rawDomain['aiRecommendationsEnabled'];
      final rawProfile = rawDomain['userProfile'];
      final rawOverrides = rawDomain['agentOverrides'];
      if (rawRoutines is! List ||
          activeRoutineId is! String ||
          rawAgg is! String ||
          rawUnit is! String ||
          rawTheme is! String ||
          rawPhase is! String ||
          rawAi is! bool ||
          rawProfile is! Map<String, dynamic> ||
          rawOverrides is! Map) {
        return AgentCommandResult(
          ok: false,
          command: 'revert_audit_entry',
          error: 'Audit entry "$auditId" has malformed pre-batch domainState.',
        );
      }

      final routines = <Routine>[];
      for (final item in rawRoutines) {
        if (item is! Map<String, dynamic>) {
          return AgentCommandResult(
            ok: false,
            command: 'revert_audit_entry',
            error: 'Audit entry "$auditId" contains malformed routine data.',
          );
        }
        routines.add(Routine.fromJson(item));
      }

      // Re-validate every restored override against true ML baseline via AgentSafety.
      final validatedOverrides = <String, AgentRecommendationOverride>{};
      for (final ovEntry in rawOverrides.entries) {
        final exId = ovEntry.key;
        final ovJson = ovEntry.value;
        if (exId is! String ||
            !AgentSafety.isValidId(exId) ||
            ovJson is! Map<String, dynamic>) {
          return AgentCommandResult(
            ok: false,
            command: 'revert_audit_entry',
            error: 'Audit entry "$auditId" contains malformed agentOverrides.',
          );
        }
        final parsed = AgentRecommendationOverride.fromJson(ovJson);
        final exercise = _store.exerciseById(exId);
        if (!AgentSafety.isValidId(parsed.exerciseId) ||
            parsed.exerciseId != exId ||
            exercise == null) {
          return AgentCommandResult(
            ok: false,
            command: 'revert_audit_entry',
            error:
                'Audit entry "$auditId" contains an invalid override for "$exId".',
          );
        }
        final rawW =
            (ovJson['weightKg'] as num?)?.toDouble() ?? parsed.weightKg;
        final rawR = (ovJson['reps'] as num?)?.toInt() ?? parsed.reps;
        final baseline = _store.predictBaselineForExercise(
          exId,
          desiredReps: parsed.reps,
        );
        final check = AgentSafety.validateAdjustment(
          proposedWeightKg: rawW,
          proposedReps: rawR,
          baselineWeightKg: baseline.recommendedWeightKg,
          isBodyweight: exercise.isBodyweight,
        );
        if (!check.allowed) {
          return AgentCommandResult(
            ok: false,
            command: 'revert_audit_entry',
            error: check.rejectionReason ??
                'Audit entry "$auditId" override for "$exId" failed safety validation.',
          );
        }
        validatedOverrides[exId] = AgentRecommendationOverride(
          exerciseId: parsed.exerciseId,
          weightKg: check.safeWeightKg,
          reps: check.safeReps,
          reason: AgentSafety.sanitizeText(
            parsed.reason,
            fallback: 'Agent adjustment',
          ),
          appliedAt: parsed.appliedAt,
          auditId: parsed.auditId,
          expiresAfterSessions: parsed.expiresAfterSessions,
        );
      }

      final addedBodyMetricIds = prev?['addedBodyMetricIds'] is List
          ? (prev!['addedBodyMetricIds'] as List).whereType<String>().toList()
          : const <String>[];
      final deletedBodyMetrics = prev?['deletedBodyMetrics'] is List
          ? (prev!['deletedBodyMetrics'] as List)
              .whereType<Map<String, dynamic>>()
              .map(BodyMetricEntry.fromJson)
              .toList()
          : const <BodyMetricEntry>[];
      final addedCustomExerciseIds = prev?['addedCustomExerciseIds'] is List
          ? (prev!['addedCustomExerciseIds'] as List)
              .whereType<String>()
              .toList()
          : const <String>[];
      final deletedSessions = prev?['deletedSessions'] is List
          ? (prev!['deletedSessions'] as List)
              .whereType<Map<String, dynamic>>()
              .map(WorkoutSession.fromJson)
              .toList()
          : const <WorkoutSession>[];
      final addedFoodLogIds = prev?['addedFoodLogIds'] is List
          ? (prev!['addedFoodLogIds'] as List).whereType<String>().toList()
          : const <String>[];
      final deletedFoodLogs = prev?['deletedFoodLogs'] is List
          ? (prev!['deletedFoodLogs'] as List)
              .whereType<Map<String, dynamic>>()
              .map(FoodLogEntry.fromJson)
              .toList()
          : const <FoodLogEntry>[];
      final addedCustomFoodIds = prev?['addedCustomFoodIds'] is List
          ? (prev!['addedCustomFoodIds'] as List).whereType<String>().toList()
          : const <String>[];
      final previousCustomFoods = prev?['previousCustomFoods'] is List
          ? (prev!['previousCustomFoods'] as List)
              .whereType<Map<String, dynamic>>()
              .map(FoodItem.fromJson)
              .toList()
          : const <FoodItem>[];
      final previousSupplementReminders =
          prev?['previousSupplementReminders'] is List
              ? (prev!['previousSupplementReminders'] as List)
                  .whereType<Map<String, dynamic>>()
                  .map(SupplementReminder.fromJson)
                  .toList()
              : null;
      final previousSupplementLogs = prev?['previousSupplementLogs'] is List
          ? (prev!['previousSupplementLogs'] as List)
              .whereType<Map<String, dynamic>>()
              .map(SupplementLogEntry.fromJson)
              .toList()
          : null;
      final childAuditIds = prev?['childAuditIds'] is List
          ? (prev!['childAuditIds'] as List).whereType<String>().toList()
          : const <String>[];
      final rawSubBiases = rawDomain['subgroupBiases'];
      final restoredSubBiases = <String, double>{};
      if (rawSubBiases is Map) {
        for (final e in rawSubBiases.entries) {
          if (e.key is String && e.value is num && (e.value as num).isFinite) {
            restoredSubBiases[e.key as String] = (e.value as num).toDouble();
          }
        }
      }

      final rawIgnoredSubgroups = rawDomain['ignoredSubgroups'];
      final restoredIgnoredSubgroups = rawIgnoredSubgroups is List
          ? rawIgnoredSubgroups.whereType<String>().toSet()
          : const <String>{};
      final rawMaxSetsPerDay = rawDomain['maxSetsPerDay'];
      final restoredMaxSetsPerDay =
          rawMaxSetsPerDay is num && rawMaxSetsPerDay.isFinite
              ? rawMaxSetsPerDay.toInt()
              : null;
      final rawMaxSessionMinutes = rawDomain['maxSessionMinutes'];
      final restoredMaxSessionMinutes =
          rawMaxSessionMinutes is num && rawMaxSessionMinutes.isFinite
              ? rawMaxSessionMinutes.toInt()
              : null;
      final rawBaseWeightsMap = rawDomain['exerciseBaseWeightsKg'];
      Map<String, double>? restoredBaseWeights;
      if (rawBaseWeightsMap is Map) {
        restoredBaseWeights = <String, double>{};
        for (final e in rawBaseWeightsMap.entries) {
          if (e.key is String && e.value is num && (e.value as num).isFinite) {
            restoredBaseWeights[e.key as String] = (e.value as num).toDouble();
          }
        }
      }

      await _store.restorePreBatchDomainState(
        routines: routines,
        activeRoutineId: activeRoutineId,
        aggressiveness: ProgressionAggressiveness.fromName(rawAgg),
        weightUnit: WeightUnit.fromName(rawUnit),
        themeMode: AppThemeMode.fromName(rawTheme),
        trainingPhase: AgentSafety.sanitizeText(rawPhase, fallback: 'Hypertrophy'),
        aiRecommendationsEnabled: rawAi,
        userProfile: UserProfile.fromJson(rawProfile),
        validatedOverrides: validatedOverrides,
        subgroupBiases: restoredSubBiases,
        ignoredSubgroups: restoredIgnoredSubgroups,
        maxSetsPerDay: restoredMaxSetsPerDay,
        maxSessionMinutes: restoredMaxSessionMinutes,
        exerciseBaseWeightsKg: restoredBaseWeights,
        addedBodyMetricIds: addedBodyMetricIds,
        deletedBodyMetrics: deletedBodyMetrics,
        addedCustomExerciseIds: addedCustomExerciseIds,
        deletedSessions: deletedSessions,
        addedFoodLogIds: addedFoodLogIds,
        deletedFoodLogs: deletedFoodLogs,
        addedCustomFoodIds: addedCustomFoodIds,
        previousCustomFoods: previousCustomFoods,
        previousSupplementReminders: previousSupplementReminders,
        previousSupplementLogs: previousSupplementLogs,
        childAuditIds: childAuditIds,
      );
    } else if (entry.action == 'log_food_entry') {
      final entryId = prev?['entryId'] as String?;
      if (entryId != null && entryId.isNotEmpty) {
        await _store.deleteFoodEntry(entryId);
      }
      final rawPrevCustom = prev?['previousCustomFood'];
      final savedFoodId = prev?['savedCustomFoodId'] as String?;
      if (rawPrevCustom is Map<String, dynamic>) {
        await _store.saveCustomFood(FoodItem.fromJson(rawPrevCustom));
      } else if (savedFoodId != null && savedFoodId.isNotEmpty) {
        await _store.deleteCustomFood(savedFoodId);
      }
    } else if (entry.action == 'delete_food_entry') {
      final rawEntry = prev?['entry'];
      if (rawEntry is Map<String, dynamic>) {
        await _store.restoreFoodLogEntry(FoodLogEntry.fromJson(rawEntry));
      }
    } else if (entry.action == 'save_custom_food') {
      final foodId = prev?['foodId'] as String?;
      final rawPrevFood = prev?['previousFood'];
      if (rawPrevFood is Map<String, dynamic>) {
        await _store.saveCustomFood(FoodItem.fromJson(rawPrevFood));
      } else if (foodId != null && foodId.isNotEmpty) {
        await _store.deleteCustomFood(foodId);
      }
    } else if (entry.action == 'log_supplement') {
      final rawLogs = prev?['supplementLogs'];
      if (rawLogs is List) {
        final restored = rawLogs
            .whereType<Map<String, dynamic>>()
            .map(SupplementLogEntry.fromJson)
            .toList();
        await _store.restoreSupplementLogs(restored);
      }
    } else if (entry.action == 'update_supplement_reminder' ||
        entry.action == 'delete_supplement_reminder') {
      final rawReminders = prev?['supplementReminders'];
      if (rawReminders is List) {
        final restored = rawReminders
            .whereType<Map<String, dynamic>>()
            .map(SupplementReminder.fromJson)
            .toList();
        await _store.restoreSupplementReminders(restored);
      }
    }

    final reverted = entry.copyWith(status: AgentAuditStatus.reverted);
    await _store.updateAuditEntry(reverted);

    return AgentCommandResult(
      ok: true,
      command: 'revert_audit_entry',
      auditId: entry.id,
      data: {'auditEntry': reverted.toJson()},
    );
  }

  Future<AgentCommandResult> _handleSwitchRoutine(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final idRes = _optString(args, 'routineId');
    if (idRes.error != null) {
      return AgentCommandResult(
        ok: false,
        command: 'switch_routine',
        error: idRes.error,
      );
    }
    final routineId = idRes.value;
    if (!AgentSafety.isValidId(routineId)) {
      return AgentCommandResult(
        ok: false,
        command: 'switch_routine',
        error: 'Invalid routineId "$routineId".',
      );
    }
    final target = _store.routines.firstWhereOrNull((r) => r.id == routineId);
    if (target == null) {
      return AgentCommandResult(
        ok: false,
        command: 'switch_routine',
        error: 'Routine "$routineId" not found.',
      );
    }

    final previousRoutineId = _store.activeRoutineId;
    await _store.switchRoutine(routineId!);

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'switch_routine',
      summary: 'Switched routine to ${target.name}',
      payload: {'routineId': routineId},
      previousState: {'activeRoutineId': previousRoutineId},
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'switch_routine',
      auditId: auditId,
      data: {
        'activeRoutineId': target.id,
        'activeRoutineName': target.name,
      },
    );
  }

  Future<AgentCommandResult> _handleSetAggressiveness(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final aggRes = _optString(args, 'aggressiveness');
    if (aggRes.error != null) {
      return AgentCommandResult(
        ok: false,
        command: 'set_aggressiveness',
        error: aggRes.error,
      );
    }
    final raw = aggRes.value;
    final parsed = ProgressionAggressiveness.values
        .firstWhereOrNull((v) => v.name == raw);
    if (parsed == null) {
      return AgentCommandResult(
        ok: false,
        command: 'set_aggressiveness',
        error:
            'Invalid aggressiveness "$raw". Use conservative, balanced, or aggressive.',
      );
    }

    final previous = _store.aggressiveness;
    await _store.setAggressiveness(parsed);

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'set_aggressiveness',
      summary: 'Set ML progression aggressiveness to ${parsed.label}',
      payload: {'aggressiveness': parsed.name},
      previousState: {'aggressiveness': previous.name},
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'set_aggressiveness',
      auditId: auditId,
      data: {'aggressiveness': parsed.name},
    );
  }

  Future<AgentCommandResult> _handleUpdateSubgroupBias(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final rawReset = args['reset'];
    if (rawReset != null && rawReset is! bool) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_subgroup_bias',
        error: 'Parameter "reset" must be a boolean.',
      );
    }
    final isReset = rawReset == true;
    final rawBiases = args['biases'];
    final hasIgnoredArg = args.containsKey('ignoredSubgroups');
    final rawIgnored = args['ignoredSubgroups'];
    if (!isReset && rawBiases == null && !hasIgnoredArg) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_subgroup_bias',
        error:
            'Provide "biases" (map of {subgroupName: multiplier 0.5..1.5}), "ignoredSubgroups" (list of subgroup names), or "reset": true.',
      );
    }
    if (rawBiases != null && rawBiases is! Map) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_subgroup_bias',
        error:
            'Parameter "biases" must be a map of {subgroupName: multiplier (0.5..1.5)}.',
      );
    }
    if (hasIgnoredArg && rawIgnored != null && rawIgnored is! List) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_subgroup_bias',
        error: 'Parameter "ignoredSubgroups" must be a list of subgroup names.',
      );
    }

    final validNames = MuscleSubgroup.values.map((s) => s.name).toSet();
    final nextBiases = isReset
        ? <String, double>{}
        : Map<String, double>.of(_store.subgroupBiases);
    final nextIgnored = isReset
        ? <String>{}
        : Set<String>.of(_store.ignoredSubgroups);

    if (!isReset && rawBiases is Map) {
      if (rawBiases.isEmpty && !hasIgnoredArg) {
        return const AgentCommandResult(
          ok: false,
          command: 'update_subgroup_bias',
          error: 'Parameter "biases" cannot be empty.',
        );
      }
      for (final entry in rawBiases.entries) {
        final key = entry.key;
        final val = entry.value;
        if (key is! String || !validNames.contains(key)) {
          return AgentCommandResult(
            ok: false,
            command: 'update_subgroup_bias',
            error:
                'Unknown subgroup "$key". Valid subgroups: ${validNames.join(', ')}.',
          );
        }
        if (val is! num || !val.isFinite || val < 0.5 || val > 1.5) {
          return AgentCommandResult(
            ok: false,
            command: 'update_subgroup_bias',
            error:
                'Bias for "$key" must be a finite number between 0.5 and 1.5.',
          );
        }
        final rounded = double.parse(val.toDouble().toStringAsFixed(2));
        if ((rounded - 1.0).abs() < 0.005) {
          nextBiases.remove(key);
        } else {
          nextBiases[key] = rounded;
        }
      }
    }

    if (!isReset && hasIgnoredArg) {
      nextIgnored.clear();
      if (rawIgnored is List) {
        for (final item in rawIgnored) {
          if (item is! String || !validNames.contains(item)) {
            return AgentCommandResult(
              ok: false,
              command: 'update_subgroup_bias',
              error:
                  'Unknown subgroup "$item" in ignoredSubgroups. Valid subgroups: ${validNames.join(', ')}.',
            );
          }
          nextIgnored.add(item);
        }
      }
    }

    final previous = Map<String, double>.of(_store.subgroupBiases);
    final previousIgnored = _store.ignoredSubgroups.toList()..sort();
    await _store.setSubgroupBiases(nextBiases);
    await _store.setIgnoredSubgroups(nextIgnored);

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final summary = isReset
        ? 'Reset all subgroup priority biases to 1.0×'
        : hasIgnoredArg && rawBiases == null
            ? 'Updated ignored subgroups (${_store.ignoredSubgroups.length})'
            : 'Updated ${rawBiases is Map ? rawBiases.length : nextBiases.length} subgroup priority bias(es)';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'update_subgroup_bias',
      summary: summary,
      payload: {
        'subgroupBiases': _store.subgroupBiases,
        'ignoredSubgroups': _store.ignoredSubgroups.toList()..sort(),
        'reset': isReset,
      },
      previousState: {
        'subgroupBiases': previous,
        'ignoredSubgroups': previousIgnored,
      },
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'update_subgroup_bias',
      auditId: auditId,
      data: {
        'subgroupBiases': _store.subgroupBiases,
        'ignoredSubgroups': _store.ignoredSubgroups.toList()..sort(),
      },
    );
  }

  Future<AgentCommandResult> _handleUpdateProfile(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final ageRes = _optInt(args, 'age');
    final sexRes = _optString(args, 'sex');
    final ethRes = _optString(args, 'ethnicity');
    final heightRes = _optDouble(args, 'heightCm');
    final presetRes = _optString(args, 'goalPreset');
    final customWRes = _optDouble(args, 'customTargetWeightKg');
    final customBfRes = _optDouble(args, 'customTargetBodyFatPercent');
    final customSmmRes = _optDouble(args, 'customTargetSmmKg');
    final err = ageRes.error ??
        sexRes.error ??
        ethRes.error ??
        heightRes.error ??
        presetRes.error ??
        customWRes.error ??
        customBfRes.error ??
        customSmmRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'update_profile',
        error: err,
      );
    }

    BiologicalSex? sex;
    if (sexRes.value != null) {
      sex = BiologicalSex.values.firstWhereOrNull((s) => s.name == sexRes.value);
      if (sex == null) {
        return AgentCommandResult(
          ok: false,
          command: 'update_profile',
          error: 'Invalid sex "${sexRes.value}". Use male or female.',
        );
      }
    }

    EthnicGroup? ethnicity;
    if (ethRes.value != null) {
      ethnicity =
          EthnicGroup.values.firstWhereOrNull((e) => e.name == ethRes.value);
      if (ethnicity == null) {
        return AgentCommandResult(
          ok: false,
          command: 'update_profile',
          error: 'Invalid ethnicity "${ethRes.value}".',
        );
      }
    }

    PhysiqueGoalPreset? preset;
    if (presetRes.value != null) {
      preset = PhysiqueGoalPreset.values
          .firstWhereOrNull((p) => p.name == presetRes.value);
      if (preset == null) {
        return AgentCommandResult(
          ok: false,
          command: 'update_profile',
          error: 'Invalid goalPreset "${presetRes.value}".',
        );
      }
    }

    List<String>? excludedPatterns;
    if (args.containsKey('excludedPatterns')) {
      final raw = args['excludedPatterns'];
      if (raw is! List) {
        return const AgentCommandResult(
          ok: false,
          command: 'update_profile',
          error: 'Parameter "excludedPatterns" must be a list of strings.',
        );
      }
      if (raw.length > 100) {
        return const AgentCommandResult(
          ok: false,
          command: 'update_profile',
          error: 'Parameter "excludedPatterns" cannot exceed 100 items.',
        );
      }
      final parsed = <String>[];
      for (final item in raw) {
        if (item is! String || item.trim().isEmpty) {
          return const AgentCommandResult(
            ok: false,
            command: 'update_profile',
            error: 'Each entry in "excludedPatterns" must be a non-empty string.',
          );
        }
        final canonical = ContraindicationPattern.fromId(item);
        if (canonical == null) {
          return AgentCommandResult(
            ok: false,
            command: 'update_profile',
            error:
                'Unknown contraindication pattern "$item". Valid patterns: ${ContraindicationPattern.allIds.join(', ')}.',
          );
        }
        if (!parsed.contains(canonical.id)) {
          parsed.add(canonical.id);
        }
      }
      excludedPatterns = parsed;
    }

    List<String>? excludedExerciseIds;
    if (args.containsKey('excludedExerciseIds')) {
      final raw = args['excludedExerciseIds'];
      if (raw is! List) {
        return const AgentCommandResult(
          ok: false,
          command: 'update_profile',
          error: 'Parameter "excludedExerciseIds" must be a list of exercise IDs.',
        );
      }
      if (raw.length > 100) {
        return const AgentCommandResult(
          ok: false,
          command: 'update_profile',
          error: 'Parameter "excludedExerciseIds" cannot exceed 100 items.',
        );
      }
      final parsed = <String>[];
      for (final item in raw) {
        if (item is! String || !AgentSafety.isValidId(item)) {
          return AgentCommandResult(
            ok: false,
            command: 'update_profile',
            error: 'Invalid exercise ID "$item" in "excludedExerciseIds".',
          );
        }
        if (!parsed.contains(item)) {
          parsed.add(item);
        }
      }
      excludedExerciseIds = parsed;
    }

    List<ActiveInjury>? activeInjuries;
    if (args.containsKey('activeInjuries')) {
      final raw = args['activeInjuries'];
      if (raw is! List) {
        return const AgentCommandResult(
          ok: false,
          command: 'update_profile',
          error: 'Parameter "activeInjuries" must be a list of injury objects.',
        );
      }
      if (raw.length > 30) {
        return const AgentCommandResult(
          ok: false,
          command: 'update_profile',
          error: 'Parameter "activeInjuries" cannot exceed 30 entries.',
        );
      }
      final parsed = <ActiveInjury>[];
      for (var i = 0; i < raw.length; i++) {
        final item = raw[i];
        if (item is! Map) {
          return AgentCommandResult(
            ok: false,
            command: 'update_profile',
            error: 'activeInjuries[$i] must be an object with region and severity (1..10).',
          );
        }
        final map = Map<String, dynamic>.from(item);
        final regionStr = _optString(map, 'region');
        final sideStr = _optString(map, 'side');
        final sevRes = _optInt(map, 'severity');
        final idStr = _optString(map, 'id');
        final notesStr = _optString(map, 'notes');
        final startedStr = _optString(map, 'startedAt');
        final itemErr = regionStr.error ??
            sideStr.error ??
            sevRes.error ??
            idStr.error ??
            notesStr.error ??
            startedStr.error;
        if (itemErr != null) {
          return AgentCommandResult(
            ok: false,
            command: 'update_profile',
            error: 'activeInjuries[$i]: $itemErr',
          );
        }
        final region = BodyRegion.fromNameOrNull(regionStr.value);
        if (region == null) {
          return AgentCommandResult(
            ok: false,
            command: 'update_profile',
            error:
                'activeInjuries[$i]: invalid region "${regionStr.value}". Valid regions: ${BodyRegion.values.map((r) => r.name).join(', ')}.',
          );
        }
        final sev = sevRes.value;
        if (sev == null || sev < 1 || sev > 10) {
          return AgentCommandResult(
            ok: false,
            command: 'update_profile',
            error: 'activeInjuries[$i]: severity must be an integer between 1 and 10.',
          );
        }
        InjurySide side = InjurySide.bilateral;
        if (sideStr.value != null && sideStr.value!.trim().isNotEmpty) {
          final parsedSide = InjurySide.fromNameOrNull(sideStr.value);
          if (parsedSide == null) {
            return AgentCommandResult(
              ok: false,
              command: 'update_profile',
              error:
                  'activeInjuries[$i]: invalid side "${sideStr.value}". Use left, right, or bilateral.',
            );
          }
          side = parsedSide;
        }
        final cleanId = (idStr.value != null && AgentSafety.isValidId(idStr.value))
            ? idStr.value!
            : 'inj_${_uuid.v4().substring(0, 8)}';
        final cleanNotes = notesStr.value != null
            ? AgentSafety.sanitizeText(notesStr.value, maxLength: 160)
            : null;
        final startedAt = startedStr.value != null
            ? (DateTime.tryParse(startedStr.value!) ?? DateTime.now())
            : DateTime.now();
        parsed.add(
          ActiveInjury(
            id: cleanId,
            region: region,
            side: side,
            severity: sev,
            notes: cleanNotes != null && cleanNotes.isNotEmpty ? cleanNotes : null,
            startedAt: startedAt,
          ),
        );
      }
      activeInjuries = parsed;
    }

    final previous = _store.userProfile;
    final next = previous.copyWith(
      age: ageRes.value,
      sex: sex,
      ethnicity: ethnicity,
      heightCm: heightRes.value,
      goalPreset: preset,
      customTargetWeightKg: customWRes.value,
      customTargetBodyFatPercent: customBfRes.value,
      customTargetSmmKg: customSmmRes.value,
      excludedPatterns: excludedPatterns,
      excludedExerciseIds: excludedExerciseIds,
      activeInjuries: activeInjuries,
    );
    final targets = await _store.updateUserProfile(next);

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    await _store.appendAuditEntry(
      AgentAuditEntry(
        id: auditId,
        timestamp: DateTime.now(),
        actor: actor,
        action: 'update_profile',
        summary: 'Updated profile: ${targets.headlineSummary}',
        payload: next.toJson(),
        previousState: {'userProfile': previous.toJson()},
        status: AgentAuditStatus.applied,
      ),
    );

    return AgentCommandResult(
      ok: true,
      command: 'update_profile',
      auditId: auditId,
      data: targets.toJson(),
    );
  }

  Future<AgentCommandResult> _handleImportQrMeasurement(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final qrRes = _optString(args, 'rawQr');
    if (qrRes.error != null || qrRes.value == null || qrRes.value!.isEmpty) {
      return AgentCommandResult(
        ok: false,
        command: 'import_qr_measurement',
        error: qrRes.error ?? 'rawQr string is required.',
      );
    }

    final rawDryRun = args['dryRun'];
    if (rawDryRun != null && rawDryRun is! bool) {
      return const AgentCommandResult(
        ok: false,
        command: 'import_qr_measurement',
        error: 'Parameter "dryRun" must be a boolean.',
      );
    }
    final dryRun = rawDryRun == true;

    if (dryRun) {
      final parsed = _store.parseQrMeasurement(qrRes.value!);
      return AgentCommandResult(
        ok: parsed.ok,
        command: 'import_qr_measurement',
        data: parsed.toJson(),
        error: parsed.error,
      );
    }

    final res = await _store.logMeasurementFromQr(qrRes.value!);
    if (!res.parseResult.ok) {
      return AgentCommandResult(
        ok: false,
        command: 'import_qr_measurement',
        error: res.parseResult.error ?? 'Failed to parse QR measurement.',
      );
    }

    if (res.entry == null) {
      return AgentCommandResult(
        ok: true,
        command: 'import_qr_measurement',
        data: {
          'parsed': res.parseResult.toJson(),
          'logged': false,
        },
      );
    }

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    await _store.appendAuditEntry(
      AgentAuditEntry(
        id: auditId,
        timestamp: DateTime.now(),
        actor: actor,
        action: 'import_qr_measurement',
        summary:
            'Logged ${res.entry!.weightKg} kg from ${res.parseResult.displayDevice} QR',
        payload: res.entry!.toJson(),
        status: AgentAuditStatus.applied,
      ),
    );

    return AgentCommandResult(
      ok: true,
      command: 'import_qr_measurement',
      auditId: auditId,
      data: {
        'parsed': res.parseResult.toJson(),
        'entry': res.entry!.toJson(),
        'logged': true,
      },
    );
  }

  Future<AgentCommandResult> _handleEvaluateRoutineEvolution(
    Map<String, dynamic> args,
  ) async {
    final routineIdRes = _optString(args, 'routineId');
    final tenureRes = _optInt(args, 'minTenureDays');
    final err = routineIdRes.error ?? tenureRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'evaluate_routine_evolution',
        error: err,
      );
    }

    final minTenureDays = tenureRes.value ?? 105;
    if (minTenureDays < 90 || minTenureDays > 180) {
      return const AgentCommandResult(
        ok: false,
        command: 'evaluate_routine_evolution',
        error: 'minTenureDays must be between 90 and 180.',
      );
    }

    Routine targetRoutine = _store.activeRoutine;
    final requestedRoutineId = routineIdRes.value;
    if (requestedRoutineId != null && requestedRoutineId.isNotEmpty) {
      if (!AgentSafety.isValidId(requestedRoutineId)) {
        return AgentCommandResult(
          ok: false,
          command: 'evaluate_routine_evolution',
          error: 'Invalid routineId "$requestedRoutineId".',
        );
      }
      final found =
          _store.routines.firstWhereOrNull((r) => r.id == requestedRoutineId);
      if (found == null) {
        return AgentCommandResult(
          ok: false,
          command: 'evaluate_routine_evolution',
          error: 'Routine "$requestedRoutineId" not found.',
        );
      }
      targetRoutine = found;
    }

    final report = _store.evaluateRoutineEvolution(
      targetRoutine,
      minTenureDays: minTenureDays,
    );
    return AgentCommandResult(
      ok: true,
      command: 'evaluate_routine_evolution',
      data: report.toJson(),
    );
  }

  Future<AgentCommandResult> _handlePlanDayAdjustments(
    Map<String, dynamic> args,
  ) async {
    final routineIdRes = _optString(args, 'routineId');
    final dayIdRes = _optString(args, 'dayId');
    final windowRes = _optInt(args, 'recentWindowDays');
    final err = routineIdRes.error ?? dayIdRes.error ?? windowRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'plan_day_adjustments',
        error: err,
      );
    }

    final recentWindowDays = windowRes.value ?? 90;
    if (recentWindowDays < 30 || recentWindowDays > 180) {
      return const AgentCommandResult(
        ok: false,
        command: 'plan_day_adjustments',
        error: 'recentWindowDays must be between 30 and 180.',
      );
    }

    Routine targetRoutine = _store.activeRoutine;
    final requestedRoutineId = routineIdRes.value;
    if (requestedRoutineId != null && requestedRoutineId.isNotEmpty) {
      if (!AgentSafety.isValidId(requestedRoutineId)) {
        return AgentCommandResult(
          ok: false,
          command: 'plan_day_adjustments',
          error: 'Invalid routineId "$requestedRoutineId".',
        );
      }
      final found =
          _store.routines.firstWhereOrNull((r) => r.id == requestedRoutineId);
      if (found == null) {
        return AgentCommandResult(
          ok: false,
          command: 'plan_day_adjustments',
          error: 'Routine "$requestedRoutineId" not found.',
        );
      }
      targetRoutine = found;
    }

    TrainingDayTemplate? targetDay;
    final requestedDayId = dayIdRes.value;
    if (requestedDayId != null && requestedDayId.isNotEmpty) {
      if (!AgentSafety.isValidId(requestedDayId)) {
        return AgentCommandResult(
          ok: false,
          command: 'plan_day_adjustments',
          error: 'Invalid dayId "$requestedDayId".',
        );
      }
      targetDay =
          targetRoutine.days.firstWhereOrNull((d) => d.id == requestedDayId);
      if (targetDay == null && requestedRoutineId == null) {
        for (final r in _store.routines) {
          final match = r.days.firstWhereOrNull((d) => d.id == requestedDayId);
          if (match != null) {
            targetDay = match;
            break;
          }
        }
      }
      if (targetDay == null) {
        return AgentCommandResult(
          ok: false,
          command: 'plan_day_adjustments',
          error: 'Training day "$requestedDayId" not found.',
        );
      }
    } else {
      targetDay = targetRoutine.days.firstOrNull;
      if (targetDay == null) {
        return const AgentCommandResult(
          ok: false,
          command: 'plan_day_adjustments',
          error: 'Target routine has no training days.',
        );
      }
    }

    final plan = _store.planDayAdjustments(
      targetDay,
      recentWindowDays: recentWindowDays,
    );
    return AgentCommandResult(
      ok: true,
      command: 'plan_day_adjustments',
      data: plan.toJson(),
    );
  }

  Future<AgentCommandResult> _handleApplyRoutineSwap(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final routineIdRes = _optString(args, 'routineId');
    final dayIdRes = _optString(args, 'dayId');
    final fromRes = _optString(args, 'fromExerciseId');
    final toRes = _optString(args, 'toExerciseId');
    final reasonRes = _optString(args, 'reason');
    final err = routineIdRes.error ??
        dayIdRes.error ??
        fromRes.error ??
        toRes.error ??
        reasonRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'apply_routine_swap',
        error: err,
      );
    }

    final routineId =
        (routineIdRes.value != null && routineIdRes.value!.isNotEmpty)
            ? routineIdRes.value!
            : _store.activeRoutineId;
    final dayId = dayIdRes.value;
    final fromExerciseId = fromRes.value;
    final toExerciseId = toRes.value;

    if (!AgentSafety.isValidId(routineId)) {
      return AgentCommandResult(
        ok: false,
        command: 'apply_routine_swap',
        error: 'Invalid routineId "$routineId".',
      );
    }
    if (!AgentSafety.isValidId(dayId) ||
        !AgentSafety.isValidId(fromExerciseId) ||
        !AgentSafety.isValidId(toExerciseId)) {
      return const AgentCommandResult(
        ok: false,
        command: 'apply_routine_swap',
        error: 'dayId, fromExerciseId, and toExerciseId must be valid IDs.',
      );
    }
    if (fromExerciseId == toExerciseId) {
      return const AgentCommandResult(
        ok: false,
        command: 'apply_routine_swap',
        error: 'fromExerciseId and toExerciseId must differ.',
      );
    }

    final routine =
        _store.routines.firstWhereOrNull((r) => r.id == routineId);
    if (routine == null) {
      return AgentCommandResult(
        ok: false,
        command: 'apply_routine_swap',
        error: 'Routine "$routineId" not found.',
      );
    }
    final day = routine.days.firstWhereOrNull((d) => d.id == dayId);
    if (day == null) {
      return AgentCommandResult(
        ok: false,
        command: 'apply_routine_swap',
        error: 'Training day "$dayId" not found in routine "$routineId".',
      );
    }
    final fromEx = _store.exerciseById(fromExerciseId!);
    final toEx = _store.exerciseById(toExerciseId!);
    if (fromEx == null) {
      return AgentCommandResult(
        ok: false,
        command: 'apply_routine_swap',
        error: 'Unknown fromExerciseId "$fromExerciseId".',
      );
    }
    if (toEx == null) {
      return AgentCommandResult(
        ok: false,
        command: 'apply_routine_swap',
        error: 'Unknown toExerciseId "$toExerciseId".',
      );
    }
    if (!day.exercises.any((e) => e.exerciseId == fromExerciseId)) {
      return AgentCommandResult(
        ok: false,
        command: 'apply_routine_swap',
        error:
            'Exercise "$fromExerciseId" is not scheduled in day "${day.id}".',
      );
    }
    if (day.exercises.any((e) => e.exerciseId == toExerciseId)) {
      return AgentCommandResult(
        ok: false,
        command: 'apply_routine_swap',
        error:
            'Exercise "$toExerciseId" is already scheduled in day "${day.id}".',
      );
    }

    final previousDaySnapshot = day.toJson();
    final swapped = await _store.applyRoutineExerciseSwap(
      routineId: routine.id,
      dayId: day.id,
      fromExerciseId: fromExerciseId,
      toExerciseId: toExerciseId,
    );
    if (!swapped) {
      return const AgentCommandResult(
        ok: false,
        command: 'apply_routine_swap',
        error: 'Failed to apply routine exercise swap.',
      );
    }

    final reason = AgentSafety.sanitizeText(
      reasonRes.value,
      fallback: 'Long-term plateau rotation',
    );
    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'apply_routine_swap',
      summary:
          'Swapped ${fromEx.name} → ${toEx.name} in ${routine.name} (${day.name}): $reason',
      payload: {
        'routineId': routine.id,
        'dayId': day.id,
        'fromExerciseId': fromExerciseId,
        'toExerciseId': toExerciseId,
        'reason': reason,
      },
      previousState: {
        'routineId': routine.id,
        'dayId': day.id,
        'fromExerciseId': fromExerciseId,
        'toExerciseId': toExerciseId,
        'day': previousDaySnapshot,
      },
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'apply_routine_swap',
      auditId: auditId,
      data: {
        'routineId': routine.id,
        'dayId': day.id,
        'fromExerciseId': fromExerciseId,
        'toExerciseId': toExerciseId,
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleUpdateSettings(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final unitRes = _optString(args, 'weightUnit');
    final themeRes = _optString(args, 'themeMode');
    final phaseRes = _optString(args, 'trainingPhase');
    final maxSetsRes = _optInt(args, 'maxSetsPerDay');
    final maxMinsRes = _optInt(args, 'maxSessionMinutes');
    final err = unitRes.error ??
        themeRes.error ??
        phaseRes.error ??
        maxSetsRes.error ??
        maxMinsRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'update_settings',
        error: err,
      );
    }

    final hasMaxSetsKey = args.containsKey('maxSetsPerDay');
    final hasMaxMinsKey = args.containsKey('maxSessionMinutes');
    final hasIgnoredKey = args.containsKey('ignoredSubgroups');
    final hasBaseWeightsKey = args.containsKey('exerciseBaseWeightsKg');

    if (maxSetsRes.value != null &&
        (maxSetsRes.value! < 6 || maxSetsRes.value! > 40)) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_settings',
        error: 'Parameter "maxSetsPerDay" must be between 6 and 40 (or null).',
      );
    }
    if (maxMinsRes.value != null &&
        (maxMinsRes.value! < 20 || maxMinsRes.value! > 180)) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_settings',
        error:
            'Parameter "maxSessionMinutes" must be between 20 and 180 (or null).',
      );
    }

    Map<String, double>? nextBaseWeights;
    if (hasBaseWeightsKey) {
      final rawBw = args['exerciseBaseWeightsKg'];
      if (rawBw == null) {
        nextBaseWeights = <String, double>{};
      } else if (rawBw is Map) {
        if (rawBw.length > AppStateSnapshot.maxImportedExerciseBaseWeights) {
          return const AgentCommandResult(
            ok: false,
            command: 'update_settings',
            error:
                'Parameter "exerciseBaseWeightsKg" exceeds maximum of ${AppStateSnapshot.maxImportedExerciseBaseWeights} entries.',
          );
        }
        final merged = Map<String, double>.of(_store.exerciseBaseWeightsKg);
        for (final entry in rawBw.entries) {
          final rawKey = entry.key;
          if (rawKey is! String || !AgentSafety.isValidId(rawKey)) {
            return AgentCommandResult(
              ok: false,
              command: 'update_settings',
              error:
                  'Invalid exercise ID "$rawKey" in exerciseBaseWeightsKg.',
            );
          }
          final ex = _store.exerciseById(rawKey);
          if (ex == null) {
            return AgentCommandResult(
              ok: false,
              command: 'update_settings',
              error:
                  'Unknown exercise "$rawKey" in exerciseBaseWeightsKg.',
            );
          }
          final rawVal = entry.value;
          if (rawVal == null) {
            merged.remove(rawKey);
          } else {
            if (!PlateLoaderEngine.isPlateLoaded(ex)) {
              return AgentCommandResult(
                ok: false,
                command: 'update_settings',
                error:
                    '"${ex.name}" ($rawKey) is not a plate-loaded exercise and does not have a configurable base weight.',
              );
            }
            if (rawVal is num &&
                rawVal.isFinite &&
                rawVal >= PlateLoaderEngine.minBaseWeightKg &&
                rawVal <= PlateLoaderEngine.maxBaseWeightKg) {
              merged[rawKey] =
                  PlateLoaderEngine.sanitizeBaseWeightKg(rawVal.toDouble());
            } else {
              return AgentCommandResult(
                ok: false,
                command: 'update_settings',
                error:
                    'Invalid baseWeightKg for "$rawKey": expected a finite number between ${PlateLoaderEngine.minBaseWeightKg.toInt()} and ${PlateLoaderEngine.maxBaseWeightKg.toInt()} kg (or null to reset).',
              );
            }
          }
        }
        if (merged.length > AppStateSnapshot.maxImportedExerciseBaseWeights) {
          return const AgentCommandResult(
            ok: false,
            command: 'update_settings',
            error:
                'Total configured exerciseBaseWeightsKg exceeds maximum of ${AppStateSnapshot.maxImportedExerciseBaseWeights} entries.',
          );
        }
        nextBaseWeights = merged;
      } else {
        return const AgentCommandResult(
          ok: false,
          command: 'update_settings',
          error:
              'Parameter "exerciseBaseWeightsKg" must be a map of exerciseId -> kg (0..200 or null), or null to clear all.',
        );
      }
    }

    Set<String>? nextIgnored;
    if (hasIgnoredKey) {
      final rawIgnored = args['ignoredSubgroups'];
      if (rawIgnored == null) {
        nextIgnored = <String>{};
      } else if (rawIgnored is List) {
        final validNames = MuscleSubgroup.values.map((s) => s.name).toSet();
        final parsed = <String>{};
        for (final item in rawIgnored) {
          if (item is! String || !validNames.contains(item)) {
            return AgentCommandResult(
              ok: false,
              command: 'update_settings',
              error:
                  'Unknown subgroup "$item" in ignoredSubgroups. Valid subgroups: ${validNames.join(', ')}.',
            );
          }
          parsed.add(item);
        }
        nextIgnored = parsed;
      } else {
        return const AgentCommandResult(
          ok: false,
          command: 'update_settings',
          error: 'Parameter "ignoredSubgroups" must be a list of subgroup names.',
        );
      }
    }

    bool? aiEnabled;
    if (args.containsKey('aiRecommendationsEnabled') &&
        args['aiRecommendationsEnabled'] != null) {
      final rawAi = args['aiRecommendationsEnabled'];
      if (rawAi is bool) {
        aiEnabled = rawAi;
      } else {
        return const AgentCommandResult(
          ok: false,
          command: 'update_settings',
          error: 'Parameter "aiRecommendationsEnabled" must be a boolean.',
        );
      }
    }

    WeightUnit? nextUnit;
    if (unitRes.value != null && unitRes.value!.isNotEmpty) {
      final normalized = unitRes.value!.toLowerCase();
      nextUnit = WeightUnit.values.firstWhereOrNull((u) => u.name == normalized);
      if (nextUnit == null) {
        return AgentCommandResult(
          ok: false,
          command: 'update_settings',
          error:
              'Invalid weightUnit "${unitRes.value}". Expected one of: kg, lb.',
        );
      }
    }

    AppThemeMode? nextTheme;
    if (themeRes.value != null && themeRes.value!.isNotEmpty) {
      final normalized = themeRes.value!.toLowerCase();
      nextTheme =
          AppThemeMode.values.firstWhereOrNull((t) => t.name == normalized);
      if (nextTheme == null) {
        return AgentCommandResult(
          ok: false,
          command: 'update_settings',
          error:
              'Invalid themeMode "${themeRes.value}". Expected one of: light, dark, system.',
        );
      }
    }

    String? nextPhase;
    if (phaseRes.value != null) {
      final clean = AgentSafety.sanitizeText(phaseRes.value!);
      if (clean.isEmpty) {
        return const AgentCommandResult(
          ok: false,
          command: 'update_settings',
          error: 'Parameter "trainingPhase" must not be empty.',
        );
      }
      nextPhase = clean;
    }

    if (nextUnit == null &&
        nextTheme == null &&
        aiEnabled == null &&
        nextPhase == null &&
        !hasMaxSetsKey &&
        !hasMaxMinsKey &&
        !hasIgnoredKey &&
        !hasBaseWeightsKey) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_settings',
        error:
            'Provide at least one setting: weightUnit, themeMode, aiRecommendationsEnabled, trainingPhase, maxSetsPerDay, maxSessionMinutes, ignoredSubgroups, or exerciseBaseWeightsKg.',
      );
    }

    final previousState = <String, dynamic>{
      'weightUnit': _store.weightUnit.name,
      'themeMode': _store.themeMode.name,
      'aiRecommendationsEnabled': _store.aiRecommendationsEnabled,
      'trainingPhase': _store.trainingPhase,
      'maxSetsPerDay': _store.maxSetsPerDay,
      'maxSessionMinutes': _store.maxSessionMinutes,
      'ignoredSubgroups': _store.ignoredSubgroups.toList()..sort(),
      'exerciseBaseWeightsKg': Map<String, double>.of(_store.exerciseBaseWeightsKg),
    };

    if (nextUnit != null) await _store.setWeightUnit(nextUnit);
    if (nextTheme != null) await _store.setThemeMode(nextTheme);
    if (aiEnabled != null) await _store.setAiRecommendationsEnabled(aiEnabled);
    if (nextPhase != null) await _store.setTrainingPhase(nextPhase);
    if (hasMaxSetsKey) await _store.setMaxSetsPerDay(maxSetsRes.value);
    if (hasMaxMinsKey) await _store.setMaxSessionMinutes(maxMinsRes.value);
    if (nextIgnored != null) await _store.setIgnoredSubgroups(nextIgnored);
    if (nextBaseWeights != null) {
      await _store.setExerciseBaseWeightsMap(nextBaseWeights);
    }

    final updatedState = <String, dynamic>{
      'weightUnit': _store.weightUnit.name,
      'themeMode': _store.themeMode.name,
      'aiRecommendationsEnabled': _store.aiRecommendationsEnabled,
      'trainingPhase': _store.trainingPhase,
      'maxSetsPerDay': _store.maxSetsPerDay,
      'maxSessionMinutes': _store.maxSessionMinutes,
      'ignoredSubgroups': _store.ignoredSubgroups.toList()..sort(),
      'exerciseBaseWeightsKg': Map<String, double>.of(_store.exerciseBaseWeightsKg),
    };

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'update_settings',
      summary: 'Updated app settings',
      payload: updatedState,
      previousState: previousState,
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'update_settings',
      auditId: auditId,
      data: {
        ...updatedState,
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleSetExerciseBaseWeight(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final exIdRes = _optString(args, 'exerciseId');
    if (exIdRes.error != null) {
      return AgentCommandResult(
        ok: false,
        command: 'set_exercise_base_weight',
        error: exIdRes.error,
      );
    }
    final exerciseId = exIdRes.value ?? '';
    if (exerciseId.isEmpty || !AgentSafety.isValidId(exerciseId)) {
      return AgentCommandResult(
        ok: false,
        command: 'set_exercise_base_weight',
        error: exerciseId.isEmpty
            ? 'Missing required parameter "exerciseId".'
            : 'Invalid exerciseId "$exerciseId".',
      );
    }
    final exercise = _store.exerciseById(exerciseId);
    if (exercise == null) {
      return AgentCommandResult(
        ok: false,
        command: 'set_exercise_base_weight',
        error: 'Unknown exercise "$exerciseId".',
      );
    }
    if (!args.containsKey('baseWeightKg')) {
      return const AgentCommandResult(
        ok: false,
        command: 'set_exercise_base_weight',
        error:
            'Missing required parameter "baseWeightKg" (0..200 kg or null to reset to default).',
      );
    }

    final rawWeight = args['baseWeightKg'];
    double? nextWeight;
    if (rawWeight == null) {
      nextWeight = null;
    } else {
      if (!PlateLoaderEngine.isPlateLoaded(exercise)) {
        return AgentCommandResult(
          ok: false,
          command: 'set_exercise_base_weight',
          error:
              '"${exercise.name}" ($exerciseId) is not a plate-loaded exercise and does not have a configurable base weight.',
        );
      }
      if (rawWeight is num &&
          rawWeight.isFinite &&
          rawWeight >= PlateLoaderEngine.minBaseWeightKg &&
          rawWeight <= PlateLoaderEngine.maxBaseWeightKg) {
        nextWeight = PlateLoaderEngine.sanitizeBaseWeightKg(rawWeight.toDouble());
      } else {
        return const AgentCommandResult(
          ok: false,
          command: 'set_exercise_base_weight',
          error:
              'Parameter "baseWeightKg" must be a finite number between 0 and 200 kg (or null to reset).',
        );
      }
    }

    final prevConfigured = _store.configuredBaseWeightKg(exerciseId);
    await _store.setExerciseBaseWeight(exerciseId, nextWeight);
    final effective = _store.effectiveBaseWeightKg(exercise);

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final profile = PlateLoaderEngine.profileFor(exercise);
    final summary = nextWeight == null
        ? 'Reset ${exercise.name} ${profile.baseLabel.toLowerCase()} weight to default (${effective.toStringAsFixed(1)} kg)'
        : 'Set ${exercise.name} ${profile.baseLabel.toLowerCase()} weight to ${nextWeight.toStringAsFixed(1)} kg';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'set_exercise_base_weight',
      summary: summary,
      payload: {
        'exerciseId': exerciseId,
        'baseWeightKg': nextWeight,
        'effectiveBaseWeightKg': effective,
      },
      previousState: {
        'exerciseId': exerciseId,
        'previousBaseWeightKg': prevConfigured,
      },
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'set_exercise_base_weight',
      auditId: auditId,
      data: {
        'exerciseId': exerciseId,
        'configuredBaseWeightKg': _store.configuredBaseWeightKg(exerciseId),
        'effectiveBaseWeightKg': effective,
        'defaultBaseWeightKg': profile.defaultBaseWeightKg,
        'baseLabel': profile.baseLabel,
        'isPlateLoaded': profile.isPlateLoaded,
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleUpdateRoutineExercise(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final routineIdRes = _optString(args, 'routineId');
    final dayIdRes = _optString(args, 'dayId');
    final exIdRes = _optString(args, 'exerciseId');
    final setsRes = _optInt(args, 'targetSets');
    final repsRes = _optInt(args, 'targetReps');
    final restRes = _optInt(args, 'restSeconds');
    final supersetRes = _optString(args, 'supersetGroupId');
    final err = routineIdRes.error ??
        dayIdRes.error ??
        exIdRes.error ??
        setsRes.error ??
        repsRes.error ??
        restRes.error ??
        supersetRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'update_routine_exercise',
        error: err,
      );
    }

    final hasSupersetKey = args.containsKey('supersetGroupId');
    bool? finalSetDrop;
    if (args.containsKey('finalSetDrop') && args['finalSetDrop'] != null) {
      final rawDrop = args['finalSetDrop'];
      if (rawDrop is bool) {
        finalSetDrop = rawDrop;
      } else {
        return const AgentCommandResult(
          ok: false,
          command: 'update_routine_exercise',
          error: 'Parameter "finalSetDrop" must be a boolean.',
        );
      }
    }

    final routineId =
        (routineIdRes.value != null && routineIdRes.value!.isNotEmpty)
            ? routineIdRes.value!
            : _store.activeRoutineId;
    final dayId = dayIdRes.value;
    final exerciseId = exIdRes.value;
    if (!AgentSafety.isValidId(routineId) ||
        !AgentSafety.isValidId(dayId) ||
        !AgentSafety.isValidId(exerciseId)) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_routine_exercise',
        error: 'routineId, dayId, and exerciseId must be valid IDs.',
      );
    }

    if (setsRes.value == null &&
        repsRes.value == null &&
        restRes.value == null &&
        !hasSupersetKey &&
        finalSetDrop == null) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_routine_exercise',
        error:
            'Provide at least one field to update: targetSets, targetReps, restSeconds, supersetGroupId, or finalSetDrop.',
      );
    }
    if (setsRes.value != null && (setsRes.value! < 1 || setsRes.value! > 10)) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_routine_exercise',
        error: 'Parameter "targetSets" must be between 1 and 10.',
      );
    }
    if (repsRes.value != null && (repsRes.value! < 1 || repsRes.value! > 50)) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_routine_exercise',
        error: 'Parameter "targetReps" must be between 1 and 50.',
      );
    }
    if (restRes.value != null &&
        (restRes.value! < 15 || restRes.value! > 300)) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_routine_exercise',
        error: 'Parameter "restSeconds" must be between 15 and 300.',
      );
    }

    final routine = _store.routines.firstWhereOrNull((r) => r.id == routineId);
    if (routine == null) {
      return AgentCommandResult(
        ok: false,
        command: 'update_routine_exercise',
        error: 'Unknown routine "$routineId".',
      );
    }
    final day = routine.days.firstWhereOrNull((d) => d.id == dayId!);
    if (day == null) {
      return AgentCommandResult(
        ok: false,
        command: 'update_routine_exercise',
        error: 'Unknown day "$dayId" in routine "${routine.id}".',
      );
    }
    final exIdx = day.exercises.indexWhere((e) => e.exerciseId == exerciseId!);
    if (exIdx < 0) {
      return AgentCommandResult(
        ok: false,
        command: 'update_routine_exercise',
        error: 'Exercise "$exerciseId" is not scheduled in day "${day.id}".',
      );
    }

    final cleanSuperset = supersetRes.value != null
        ? AgentSafety.sanitizeText(supersetRes.value, maxLength: 24)
        : null;
    final clearSuperset =
        hasSupersetKey && (cleanSuperset == null || cleanSuperset.isEmpty);

    final previousDaySnapshot = day.toJson();
    final updatedSlot = day.exercises[exIdx].copyWith(
      targetSets: setsRes.value,
      targetReps: repsRes.value,
      restSeconds: restRes.value,
      supersetGroupId: clearSuperset ? null : cleanSuperset,
      clearSupersetGroupId: clearSuperset,
      finalSetDrop: finalSetDrop,
    );
    final nextExercises = [...day.exercises];
    nextExercises[exIdx] = updatedSlot;
    final updatedDay = day.copyWith(exercises: nextExercises);

    final ok = await _store.updateTrainingDayInRoutine(routine.id, updatedDay);
    if (!ok) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_routine_exercise',
        error: 'Failed to update routine exercise.',
      );
    }

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'update_routine_exercise',
      summary:
          'Updated $exerciseId in ${routine.name} (${day.name}) to ${updatedSlot.targetSets}×${updatedSlot.targetReps} (${updatedSlot.restSeconds}s rest)',
      payload: {
        'routineId': routine.id,
        'dayId': day.id,
        'exerciseId': updatedSlot.exerciseId,
        'targetSets': updatedSlot.targetSets,
        'targetReps': updatedSlot.targetReps,
        'restSeconds': updatedSlot.restSeconds,
        if (updatedSlot.supersetGroupId != null)
          'supersetGroupId': updatedSlot.supersetGroupId,
        'finalSetDrop': updatedSlot.finalSetDrop,
      },
      previousState: {
        'routineId': routine.id,
        'day': previousDaySnapshot,
      },
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'update_routine_exercise',
      auditId: auditId,
      data: {
        'routineId': routine.id,
        'dayId': day.id,
        'exercise': updatedSlot.toJson(),
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleAddRoutineExercise(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final routineIdRes = _optString(args, 'routineId');
    final dayIdRes = _optString(args, 'dayId');
    final exIdRes = _optString(args, 'exerciseId');
    final setsRes = _optInt(args, 'targetSets');
    final repsRes = _optInt(args, 'targetReps');
    final restRes = _optInt(args, 'restSeconds');
    final posRes = _optInt(args, 'position');
    final insertIdxRes = _optInt(args, 'insertIndex');
    final supersetRes = _optString(args, 'supersetGroupId');
    final err = routineIdRes.error ??
        dayIdRes.error ??
        exIdRes.error ??
        setsRes.error ??
        repsRes.error ??
        restRes.error ??
        posRes.error ??
        insertIdxRes.error ??
        supersetRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'add_routine_exercise',
        error: err,
      );
    }

    var finalSetDrop = false;
    if (args.containsKey('finalSetDrop') && args['finalSetDrop'] != null) {
      final rawDrop = args['finalSetDrop'];
      if (rawDrop is bool) {
        finalSetDrop = rawDrop;
      } else {
        return const AgentCommandResult(
          ok: false,
          command: 'add_routine_exercise',
          error: 'Parameter "finalSetDrop" must be a boolean.',
        );
      }
    }

    final routineId =
        (routineIdRes.value != null && routineIdRes.value!.isNotEmpty)
            ? routineIdRes.value!
            : _store.activeRoutineId;
    final dayId = dayIdRes.value;
    final exerciseId = exIdRes.value;
    if (!AgentSafety.isValidId(routineId) ||
        !AgentSafety.isValidId(dayId) ||
        !AgentSafety.isValidId(exerciseId)) {
      return const AgentCommandResult(
        ok: false,
        command: 'add_routine_exercise',
        error: 'routineId, dayId, and exerciseId must be valid IDs.',
      );
    }

    final exercise = _store.exerciseById(exerciseId!);
    if (exercise == null) {
      return AgentCommandResult(
        ok: false,
        command: 'add_routine_exercise',
        error: 'Unknown exercise "$exerciseId".',
      );
    }

    final targetSets = setsRes.value ?? 3;
    final targetReps = repsRes.value ?? 10;
    final restSeconds = restRes.value ?? recommendedRestSecondsFor(exercise);
    if (targetSets < 1 || targetSets > 10) {
      return const AgentCommandResult(
        ok: false,
        command: 'add_routine_exercise',
        error: 'Parameter "targetSets" must be between 1 and 10.',
      );
    }
    if (targetReps < 1 || targetReps > 50) {
      return const AgentCommandResult(
        ok: false,
        command: 'add_routine_exercise',
        error: 'Parameter "targetReps" must be between 1 and 50.',
      );
    }
    if (restSeconds < 15 || restSeconds > 300) {
      return const AgentCommandResult(
        ok: false,
        command: 'add_routine_exercise',
        error: 'Parameter "restSeconds" must be between 15 and 300.',
      );
    }

    final routine = _store.routines.firstWhereOrNull((r) => r.id == routineId);
    if (routine == null) {
      return AgentCommandResult(
        ok: false,
        command: 'add_routine_exercise',
        error: 'Unknown routine "$routineId".',
      );
    }
    final day = routine.days.firstWhereOrNull((d) => d.id == dayId!);
    if (day == null) {
      return AgentCommandResult(
        ok: false,
        command: 'add_routine_exercise',
        error: 'Unknown day "$dayId" in routine "${routine.id}".',
      );
    }
    if (day.exercises.any((e) => e.exerciseId == exercise.id)) {
      return AgentCommandResult(
        ok: false,
        command: 'add_routine_exercise',
        error: 'Exercise "${exercise.id}" is already scheduled in day "${day.id}".',
      );
    }

    final cleanSuperset = supersetRes.value != null
        ? AgentSafety.sanitizeText(supersetRes.value, maxLength: 24)
        : null;
    final previousDaySnapshot = day.toJson();
    final newSlot = TrainingDayExercise(
      exerciseId: exercise.id,
      targetSets: targetSets,
      targetReps: targetReps,
      restSeconds: restSeconds,
      supersetGroupId:
          cleanSuperset != null && cleanSuperset.isNotEmpty ? cleanSuperset : null,
      finalSetDrop: finalSetDrop,
    );
    final nextExercises = [...day.exercises];
    final requestedPos = insertIdxRes.value ?? posRes.value;
    final catalogById = {for (final ex in _store.allExercises) ex.id: ex};
    final insertIdx = requestedPos != null
        ? requestedPos.clamp(0, nextExercises.length)
        : HypertrophyScienceEngine.computeSafeInsertIndex(
            dayExercises: nextExercises,
            toInsert: exercise,
            catalogById: catalogById,
          );
    nextExercises.insert(insertIdx, newSlot);
    final updatedDay = day.copyWith(exercises: nextExercises);

    final ok = await _store.updateTrainingDayInRoutine(routine.id, updatedDay);
    if (!ok) {
      return const AgentCommandResult(
        ok: false,
        command: 'add_routine_exercise',
        error: 'Failed to add exercise to routine day.',
      );
    }

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'add_routine_exercise',
      summary:
          'Added ${exercise.name} ($targetSets×$targetReps) to ${routine.name} (${day.name})',
      payload: {
        'routineId': routine.id,
        'dayId': day.id,
        'exerciseId': exercise.id,
        'targetSets': targetSets,
        'targetReps': targetReps,
        'restSeconds': restSeconds,
        'position': insertIdx,
        'insertIndex': insertIdx,
        if (newSlot.supersetGroupId != null)
          'supersetGroupId': newSlot.supersetGroupId,
        'finalSetDrop': newSlot.finalSetDrop,
      },
      previousState: {
        'routineId': routine.id,
        'day': previousDaySnapshot,
      },
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'add_routine_exercise',
      auditId: auditId,
      data: {
        'routineId': routine.id,
        'dayId': day.id,
        'position': insertIdx,
        'insertIndex': insertIdx,
        'exercise': newSlot.toJson(),
        'auditEntry': entry.toJson(),
      },
    );
  }

  ({CardioBlock? block, String? error}) _parseCardioBlockArg(
    dynamic raw, {
    required CardioPhase phase,
    required String paramName,
  }) {
    if (raw == null) return (block: null, error: null);
    if (raw is! Map) {
      return (
        block: null,
        error:
            'Parameter "$paramName" must be an object {type, targetMinutes, notes?} or null.',
      );
    }
    final map = Map<String, dynamic>.from(raw);
    final typeRes = _optString(map, 'type');
    final minsRes = _optInt(map, 'targetMinutes');
    final notesRes = _optString(map, 'notes');
    final err = typeRes.error ?? minsRes.error ?? notesRes.error;
    if (err != null) return (block: null, error: '$paramName: $err');

    final rawType = typeRes.value?.trim();
    if (rawType == null || rawType.isEmpty) {
      return (
        block: null,
        error:
            '$paramName.type is required (${CardioType.values.map((t) => t.name).join(', ')}).',
      );
    }
    final parsedType = CardioType.values.firstWhereOrNull(
      (t) => t.name.toLowerCase() == rawType.toLowerCase(),
    );
    if (parsedType == null) {
      return (
        block: null,
        error:
            'Invalid $paramName.type "$rawType". Valid types: ${CardioType.values.map((t) => t.name).join(', ')}.',
      );
    }

    final mins = minsRes.value;
    if (mins == null || mins < 1 || mins > 240) {
      return (
        block: null,
        error: '$paramName.targetMinutes must be an integer between 1 and 240.',
      );
    }

    final cleanNotes = notesRes.value != null
        ? AgentSafety.sanitizeText(notesRes.value, maxLength: 160)
        : null;

    return (
      block: CardioBlock(
        id: 'cardio_${_uuid.v4().substring(0, 8)}',
        phase: phase,
        type: parsedType,
        targetMinutes: mins,
        notes: cleanNotes != null && cleanNotes.isNotEmpty ? cleanNotes : null,
      ),
      error: null,
    );
  }

  Future<AgentCommandResult> _handleUpdateRoutineCardio(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final routineIdRes = _optString(args, 'routineId');
    final dayIdRes = _optString(args, 'dayId');
    final err = routineIdRes.error ?? dayIdRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'update_routine_cardio',
        error: err,
      );
    }

    final routineId =
        (routineIdRes.value != null && routineIdRes.value!.isNotEmpty)
            ? routineIdRes.value!
            : _store.activeRoutineId;
    final dayId = dayIdRes.value;
    if (!AgentSafety.isValidId(routineId) || !AgentSafety.isValidId(dayId)) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_routine_cardio',
        error: 'routineId and dayId must be valid IDs.',
      );
    }

    final hasWarmup = args.containsKey('warmupCardio');
    final hasPost = args.containsKey('postCardio');
    if (!hasWarmup && !hasPost) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_routine_cardio',
        error:
            'Provide at least one field: warmupCardio (object or null) or postCardio (object or null).',
      );
    }

    CardioBlock? nextWarmup;
    if (hasWarmup) {
      final parsed = _parseCardioBlockArg(
        args['warmupCardio'],
        phase: CardioPhase.warmup,
        paramName: 'warmupCardio',
      );
      if (parsed.error != null) {
        return AgentCommandResult(
          ok: false,
          command: 'update_routine_cardio',
          error: parsed.error,
        );
      }
      nextWarmup = parsed.block;
    }

    CardioBlock? nextPost;
    if (hasPost) {
      final parsed = _parseCardioBlockArg(
        args['postCardio'],
        phase: CardioPhase.cooldown,
        paramName: 'postCardio',
      );
      if (parsed.error != null) {
        return AgentCommandResult(
          ok: false,
          command: 'update_routine_cardio',
          error: parsed.error,
        );
      }
      nextPost = parsed.block;
    }

    final routine = _store.routines.firstWhereOrNull((r) => r.id == routineId);
    if (routine == null) {
      return AgentCommandResult(
        ok: false,
        command: 'update_routine_cardio',
        error: 'Unknown routine "$routineId".',
      );
    }
    final day = routine.days.firstWhereOrNull((d) => d.id == dayId!);
    if (day == null) {
      return AgentCommandResult(
        ok: false,
        command: 'update_routine_cardio',
        error: 'Unknown day "$dayId" in routine "${routine.id}".',
      );
    }

    final previousDaySnapshot = day.toJson();
    final updatedDay = day.copyWith(
      warmupCardio: hasWarmup ? nextWarmup : day.warmupCardio,
      clearWarmupCardio: hasWarmup && nextWarmup == null,
      postCardio: hasPost ? nextPost : day.postCardio,
      clearPostCardio: hasPost && nextPost == null,
    );

    final ok = await _store.updateTrainingDayInRoutine(routine.id, updatedDay);
    if (!ok) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_routine_cardio',
        error: 'Failed to update routine day cardio.',
      );
    }

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'update_routine_cardio',
      summary: 'Updated cardio blocks on ${routine.name} (${day.name})',
      payload: {
        'routineId': routine.id,
        'dayId': day.id,
        'warmupCardio': updatedDay.warmupCardio?.toJson(),
        'postCardio': updatedDay.postCardio?.toJson(),
      },
      previousState: {
        'routineId': routine.id,
        'day': previousDaySnapshot,
      },
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'update_routine_cardio',
      auditId: auditId,
      data: {
        'routineId': routine.id,
        'dayId': day.id,
        'warmupCardio': updatedDay.warmupCardio?.toJson(),
        'postCardio': updatedDay.postCardio?.toJson(),
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleRemoveRoutineExercise(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final routineIdRes = _optString(args, 'routineId');
    final dayIdRes = _optString(args, 'dayId');
    final exIdRes = _optString(args, 'exerciseId');
    final err = routineIdRes.error ?? dayIdRes.error ?? exIdRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'remove_routine_exercise',
        error: err,
      );
    }

    final routineId =
        (routineIdRes.value != null && routineIdRes.value!.isNotEmpty)
            ? routineIdRes.value!
            : _store.activeRoutineId;
    final dayId = dayIdRes.value;
    final exerciseId = exIdRes.value;
    if (!AgentSafety.isValidId(routineId) ||
        !AgentSafety.isValidId(dayId) ||
        !AgentSafety.isValidId(exerciseId)) {
      return const AgentCommandResult(
        ok: false,
        command: 'remove_routine_exercise',
        error: 'routineId, dayId, and exerciseId must be valid IDs.',
      );
    }

    final routine = _store.routines.firstWhereOrNull((r) => r.id == routineId);
    if (routine == null) {
      return AgentCommandResult(
        ok: false,
        command: 'remove_routine_exercise',
        error: 'Unknown routine "$routineId".',
      );
    }
    final day = routine.days.firstWhereOrNull((d) => d.id == dayId!);
    if (day == null) {
      return AgentCommandResult(
        ok: false,
        command: 'remove_routine_exercise',
        error: 'Unknown day "$dayId" in routine "${routine.id}".',
      );
    }
    final exIdx = day.exercises.indexWhere((e) => e.exerciseId == exerciseId!);
    if (exIdx < 0) {
      return AgentCommandResult(
        ok: false,
        command: 'remove_routine_exercise',
        error: 'Exercise "$exerciseId" is not scheduled in day "${day.id}".',
      );
    }
    if (day.exercises.length <= 1) {
      return AgentCommandResult(
        ok: false,
        command: 'remove_routine_exercise',
        error:
            'Cannot remove the last exercise from day "${day.id}" (must keep ≥1 exercise).',
      );
    }

    final previousDaySnapshot = day.toJson();
    final nextExercises = [...day.exercises]..removeAt(exIdx);
    final updatedDay = day.copyWith(exercises: nextExercises);

    final ok = await _store.updateTrainingDayInRoutine(routine.id, updatedDay);
    if (!ok) {
      return const AgentCommandResult(
        ok: false,
        command: 'remove_routine_exercise',
        error: 'Failed to remove exercise from routine day.',
      );
    }

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'remove_routine_exercise',
      summary: 'Removed $exerciseId from ${routine.name} (${day.name})',
      payload: {
        'routineId': routine.id,
        'dayId': day.id,
        'exerciseId': exerciseId,
      },
      previousState: {
        'routineId': routine.id,
        'day': previousDaySnapshot,
      },
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'remove_routine_exercise',
      auditId: auditId,
      data: {
        'routineId': routine.id,
        'dayId': day.id,
        'removedExerciseId': exerciseId,
        'remainingCount': nextExercises.length,
        'auditEntry': entry.toJson(),
      },
    );
  }

  static const int _maxPayloadNestingDepth = 32;

  static bool _containsForbiddenKeyDeep(dynamic value, {int depth = 0}) {
    if (depth > _maxPayloadNestingDepth) return true;
    if (value is Map) {
      for (final entry in value.entries) {
        final key = entry.key;
        if (key is! String) return true;
        final trimmed = key.trim();
        if (trimmed.isEmpty ||
            AgentSafety.forbiddenKeys.contains(trimmed) ||
            AgentSafety.containsControlChars(key)) {
          return true;
        }
        if (_containsForbiddenKeyDeep(entry.value, depth: depth + 1)) {
          return true;
        }
      }
    } else if (value is List) {
      for (final item in value) {
        if (_containsForbiddenKeyDeep(item, depth: depth + 1)) return true;
      }
    }
    return false;
  }

  static const Set<String> _allowedBatchOpKeys = {'command', 'args'};

  /// Returns true when a command directly mutates routines, settings, profile,
  /// body metrics, overrides, or existing audit entries and therefore requires
  /// user confirmation in Coach AI Inbox when executed inside a `batch`.
  ///
  /// Read-only commands (`mutatesState == false`) and `propose_adjustment`
  /// (which only posts pending proposal cards to the Inbox without mutating
  /// user state) do not require double confirmation.
  bool _requiresBatchConfirmation(String command) {
    if (command == 'propose_adjustment') return false;
    final schema =
        getToolSchemas().firstWhereOrNull((s) => s.name == command);
    return schema?.mutatesState ?? true;
  }

  ({List<({String command, Map<String, dynamic> args})>? ops, String? error})
      _validateBatchOps(List<dynamic> opsList) {
    if (opsList.isEmpty) {
      return (ops: null, error: 'Batch "ops" must contain at least 1 operation.');
    }
    if (opsList.length > AgentSafety.maxBatchOperations) {
      return (
        ops: null,
        error:
            'Batch "ops" exceeds maximum of ${AgentSafety.maxBatchOperations} operations (got ${opsList.length}).',
      );
    }
    if (_containsForbiddenKeyDeep(opsList)) {
      return (
        ops: null,
        error: 'Forbidden or invalid key or excessive nesting depth in batch "ops".',
      );
    }

    final validatedOps = <({String command, Map<String, dynamic> args})>[];
    for (var i = 0; i < opsList.length; i++) {
      final rawOp = opsList[i];
      if (rawOp is! Map) {
        return (
          ops: null,
          error:
              'Batch op #$i must be an object with "command" and optional "args".',
        );
      }
      for (final key in rawOp.keys) {
        final cleanKey = (key as String).trim();
        if (!_allowedBatchOpKeys.contains(cleanKey)) {
          return (
            ops: null,
            error:
                'Unknown key "$cleanKey" in batch op #$i. Only "command" and "args" are allowed.',
          );
        }
      }
      final rawCmd = rawOp['command'];
      if (rawCmd is! String || rawCmd.trim().isEmpty) {
        return (
          ops: null,
          error: 'Batch op #$i requires a non-empty string "command".',
        );
      }
      final opCmd = rawCmd.trim();
      if (opCmd == 'batch') {
        return (
          ops: null,
          error: 'Nested "batch" operations are not allowed (op #$i).',
        );
      }
      if (opCmd == 'approve_proposal' ||
          opCmd == 'reject_proposal' ||
          opCmd == 'ignore_proposal' ||
          opCmd == 'revert_audit_entry') {
        return (
          ops: null,
          error:
              'Governance command "$opCmd" is not allowed inside a batch (op #$i).',
        );
      }
      if (!allowedCommands.contains(opCmd)) {
        return (
          ops: null,
          error: 'Unknown or disallowed command "$opCmd" in batch op #$i.',
        );
      }

      final rawOpArgs = rawOp['args'];
      final Map<String, dynamic> opArgs;
      if (rawOpArgs == null) {
        opArgs = const {};
      } else if (rawOpArgs is Map) {
        opArgs = Map<String, dynamic>.from(rawOpArgs);
      } else {
        return (
          ops: null,
          error: 'Batch op #$i "args" must be an object.',
        );
      }

      validatedOps.add((command: opCmd, args: opArgs));
    }
    return (ops: validatedOps, error: null);
  }

  String _titleCase(String input) {
    final words = input
        .trim()
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty);
    return words
        .map((w) => w.length == 1
            ? w.toUpperCase()
            : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
        .join(' ');
  }

  String _resolveDayLabel(dynamic routineId, dynamic dayId) {
    final cleanDayId = dayId?.toString();
    if (cleanDayId == null || cleanDayId.isEmpty) return 'unknown';
    if (routineId is String && routineId.isNotEmpty) {
      final routine =
          _store.routines.firstWhereOrNull((r) => r.id == routineId);
      final day = routine?.days.firstWhereOrNull((d) => d.id == cleanDayId);
      if (day != null && day.name.trim().isNotEmpty) return day.name.trim();
    }
    for (final routine in _store.routines) {
      final day = routine.days.firstWhereOrNull((d) => d.id == cleanDayId);
      if (day != null && day.name.trim().isNotEmpty) return day.name.trim();
    }
    return cleanDayId;
  }

  String _describeBatchOp(String command, Map<String, dynamic> args) {
    final String raw;
    switch (command) {
      case 'switch_routine':
        final id = args['routineId'];
        final routine = id is String
            ? _store.routines.firstWhereOrNull((r) => r.id == id)
            : null;
        raw = 'Switch routine → ${routine?.name ?? id ?? 'unknown'}';
      case 'create_routine':
        final name = args['name']?.toString().trim();
        final dayCount = args['days'] is List ? (args['days'] as List).length : 0;
        raw =
            'Create routine "${name != null && name.isNotEmpty ? name : 'Custom'}" ($dayCount ${dayCount == 1 ? 'day' : 'days'})';
      case 'delete_routine':
        final id = args['routineId'];
        final routine = id is String
            ? _store.routines.firstWhereOrNull((r) => r.id == id)
            : null;
        raw = 'Delete routine "${routine?.name ?? id ?? 'unknown'}"';
      case 'rename_routine':
        final id = args['routineId'];
        final routine = id is String
            ? _store.routines.firstWhereOrNull((r) => r.id == id)
            : null;
        raw =
            'Rename routine "${routine?.name ?? id ?? 'unknown'}" → "${args['name'] ?? '?'}"';
      case 'add_routine_day':
        raw = 'Add day "${args['name'] ?? 'New Day'}" to routine';
      case 'remove_routine_day':
        final dayLabel = _resolveDayLabel(args['routineId'], args['dayId']);
        raw = 'Remove day "$dayLabel" from routine';
      case 'reorder_routine_days':
        raw = 'Reorder training days in routine';
      case 'reorder_routine_exercises':
        final dayLabel = _resolveDayLabel(args['routineId'], args['dayId']);
        raw = 'Reorder exercises in "$dayLabel"';
      case 'log_body_measurement':
        final parts = <String>['${args['weightKg'] ?? '?'} kg'];
        if (args['bodyFatPercent'] != null) {
          parts.add('${args['bodyFatPercent']}% BF');
        }
        if (args['skeletalMuscleMassKg'] != null) {
          parts.add('${args['skeletalMuscleMassKg']} kg SMM');
        }
        raw = 'Log body measurement (${parts.join(', ')})';
      case 'delete_body_measurement':
        raw = 'Delete body measurement "${args['measurementId'] ?? 'unknown'}"';
      case 'add_custom_exercise':
        raw =
            'Add custom exercise "${args['name'] ?? 'Custom'}" (${args['primaryMuscle'] ?? '?'} · ${args['equipment'] ?? '?'})';
      case 'delete_workout_session':
        raw = 'Delete workout session "${args['sessionId'] ?? 'unknown'}"';
      case 'log_food_entry':
        raw =
            'Log food "${args['name'] ?? 'Meal'}" (${args['calories'] ?? '?'} kcal · ${args['mealSlot'] ?? 'lunch'})';
      case 'delete_food_entry':
        raw = 'Delete food log "${args['entryId'] ?? 'unknown'}"';
      case 'save_custom_food':
        raw =
            'Save custom food "${args['name'] ?? 'Food'}" (${args['calories'] ?? '?'} kcal)';
      case 'log_supplement':
        raw =
            '${args['taken'] == false ? 'Unmark' : 'Mark'} supplement "${args['supplementId'] ?? 'supp_creatine'}" taken';
      case 'update_supplement_reminder':
        raw =
            'Update supplement reminder "${args['name'] ?? args['id'] ?? 'Supplement'}"';
      case 'delete_supplement_reminder':
        raw = 'Delete supplement reminder "${args['id'] ?? 'unknown'}"';
      case 'update_routine_exercise':
        final exId = args['exerciseId'];
        final ex = exId is String ? _store.exerciseById(exId) : null;
        final parts = <String>[];
        if (args['targetSets'] != null) parts.add('${args['targetSets']} sets');
        if (args['targetReps'] != null) parts.add('${args['targetReps']} reps');
        if (args['restSeconds'] != null) {
          parts.add('${args['restSeconds']}s rest');
        }
        if (args.containsKey('supersetGroupId')) {
          final ss = args['supersetGroupId']?.toString().trim();
          parts.add(
            ss != null && ss.isNotEmpty ? 'Superset $ss' : 'Clear superset',
          );
        }
        if (args['finalSetDrop'] is bool) {
          parts.add(
            args['finalSetDrop'] == true ? 'Drop set On' : 'Drop set Off',
          );
        }
        final detail = parts.isNotEmpty ? ' (${parts.join(', ')})' : '';
        raw = 'Update ${ex?.name ?? exId ?? 'exercise'}$detail';
      case 'add_routine_exercise':
        final exId = args['exerciseId'];
        final ex = exId is String ? _store.exerciseById(exId) : null;
        raw = 'Add ${ex?.name ?? exId ?? 'exercise'} to routine';
      case 'remove_routine_exercise':
        final exId = args['exerciseId'];
        final ex = exId is String ? _store.exerciseById(exId) : null;
        raw = 'Remove ${ex?.name ?? exId ?? 'exercise'} from routine';
      case 'update_routine_cardio':
        final dayLabel = _resolveDayLabel(args['routineId'], args['dayId']);
        raw = 'Update cardio blocks on "$dayLabel"';
      case 'apply_routine_swap':
        final fromId = args['fromExerciseId'];
        final toId = args['toExerciseId'];
        final fromEx = fromId is String ? _store.exerciseById(fromId) : null;
        final toEx = toId is String ? _store.exerciseById(toId) : null;
        raw = 'Swap ${fromEx?.name ?? fromId ?? '?'} → ${toEx?.name ?? toId ?? '?'}';
      case 'update_settings':
        final parts = <String>[];
        if (args['weightUnit'] != null) {
          parts.add('Units → ${args['weightUnit'].toString().toUpperCase()}');
        } else if (args['unit'] != null) {
          parts.add('unit: ${args['unit']}');
        }
        if (args['themeMode'] != null) {
          parts.add('Theme → ${_titleCase(args['themeMode'].toString())}');
        }
        if (args['aiRecommendationsEnabled'] != null) {
          parts.add(
            'Coach AI suggestions → ${args['aiRecommendationsEnabled'] == true ? 'On' : 'Off'}',
          );
        }
        if (args['trainingPhase'] != null) {
          parts.add('Phase → ${args['trainingPhase']}');
        }
        if (args.containsKey('maxSetsPerDay')) {
          parts.add('Max sets/day → ${args['maxSetsPerDay'] ?? 'None'}');
        }
        if (args.containsKey('maxSessionMinutes')) {
          parts.add('Max session → ${args['maxSessionMinutes'] != null ? '${args['maxSessionMinutes']} min' : 'None'}');
        }
        if (args.containsKey('ignoredSubgroups')) {
          final ig = args['ignoredSubgroups'];
          parts.add('Ignored subgroups (${ig is List ? ig.length : 0})');
        }
        if (args.containsKey('exerciseBaseWeightsKg')) {
          final bw = args['exerciseBaseWeightsKg'];
          parts.add(
            bw is Map
                ? 'Base weights (${bw.length})'
                : 'Reset all base weights',
          );
        }
        raw = parts.isNotEmpty ? parts.take(3).join(' · ') : 'Update preferences';
      case 'set_exercise_base_weight':
        final exId = args['exerciseId'];
        final ex = exId is String ? _store.exerciseById(exId) : null;
        final w = args['baseWeightKg'];
        raw = w == null
            ? 'Reset ${ex?.name ?? exId ?? '?'} base weight → Default'
            : 'Set ${ex?.name ?? exId ?? '?'} base weight → $w kg';
      case 'set_aggressiveness':
        final pace = args['aggressiveness'] ?? args['mode'] ?? 'updated';
        raw = 'Progression pace → ${_titleCase(pace.toString())}';
      case 'update_subgroup_bias':
        if (args['reset'] == true) {
          raw = 'Reset all subgroup priority biases → 1.0×';
        } else {
          final b = args['biases'];
          final biasCount = b is Map ? b.length : 0;
          final hasIgnored = args.containsKey('ignoredSubgroups');
          final ig = args['ignoredSubgroups'];
          final ignoredCount = ig is List ? ig.length : 0;
          final parts = <String>[];
          if (biasCount > 0) {
            parts.add('$biasCount bias${biasCount == 1 ? '' : 'es'}');
          }
          if (hasIgnored) {
            parts.add('$ignoredCount ignored');
          }
          raw = parts.isNotEmpty
              ? 'Update subgroup focus (${parts.join(', ')})'
              : 'Update subgroup priority biases';
        }
      case 'update_profile':
        final parts = <String>[];
        if (args['goalPreset'] != null) {
          parts.add('Goal → ${_titleCase(args['goalPreset'].toString())}');
        }
        if (args['heightCm'] != null) parts.add('Height → ${args['heightCm']} cm');
        if (args['age'] != null) parts.add('Age → ${args['age']}');
        if (args['excludedPatterns'] is List) {
          final c = (args['excludedPatterns'] as List).length;
          parts.add('$c contraindication${c == 1 ? '' : 's'}');
        }
        if (args['excludedExerciseIds'] is List) {
          final c = (args['excludedExerciseIds'] as List).length;
          parts.add('$c excluded lift${c == 1 ? '' : 's'}');
        }
        if (args['activeInjuries'] is List) {
          final c = (args['activeInjuries'] as List).length;
          parts.add('$c active injur${c == 1 ? 'y' : 'ies'}');
        }
        raw = parts.isNotEmpty
            ? 'Update profile (${parts.take(3).join(', ')})'
            : 'Update physique profile';
      case 'import_qr_measurement':
        raw = 'Import QR body scan';
      case 'propose_adjustment':
      case 'apply_adjustment':
        final exId = args['exerciseId'];
        final ex = exId is String ? _store.exerciseById(exId) : null;
        raw =
            '${command == 'apply_adjustment' ? 'Apply' : 'Propose'} ${ex?.name ?? exId ?? 'lift'}: ${args['weightKg'] ?? '?'} kg × ${args['reps'] ?? '?'}';
      default:
        raw = _titleCase(command);
    }
    return AgentSafety.sanitizeText(
      raw,
      fallback: _titleCase(command),
      maxLength: AgentSafety.maxStringLength,
    );
  }

  Future<AgentCommandResult> _handleBatch(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final rawStopOnError = args['stopOnError'];
    if (rawStopOnError != null && rawStopOnError is! bool) {
      return const AgentCommandResult(
        ok: false,
        command: 'batch',
        error: 'Parameter "stopOnError" must be a boolean.',
      );
    }
    final stopOnError = rawStopOnError == true;

    final rawOps = args['ops'];
    if (rawOps == null) {
      return const AgentCommandResult(
        ok: false,
        command: 'batch',
        error: 'Parameter "ops" is required.',
      );
    }

    final List<dynamic> opsList;
    if (rawOps is String) {
      if (rawOps.length > AgentSafety.maxUriLength) {
        return const AgentCommandResult(
          ok: false,
          command: 'batch',
          error: 'Parameter "ops" exceeds maximum length.',
        );
      }
      if (AgentSafety.containsControlChars(rawOps)) {
        return const AgentCommandResult(
          ok: false,
          command: 'batch',
          error: 'Parameter "ops" must not contain control characters.',
        );
      }
      try {
        final decoded = jsonDecode(rawOps);
        if (decoded is! List) {
          return const AgentCommandResult(
            ok: false,
            command: 'batch',
            error: 'Parameter "ops" must be a JSON array of operation objects.',
          );
        }
        opsList = decoded;
      } catch (_) {
        return const AgentCommandResult(
          ok: false,
          command: 'batch',
          error: 'Parameter "ops" is not valid JSON.',
        );
      }
    } else if (rawOps is List) {
      opsList = rawOps;
    } else {
      return const AgentCommandResult(
        ok: false,
        command: 'batch',
        error: 'Parameter "ops" must be a list or JSON array string.',
      );
    }

    final validation = _validateBatchOps(opsList);
    if (validation.error != null || validation.ops == null) {
      return AgentCommandResult(
        ok: false,
        command: 'batch',
        error: validation.error ?? 'Invalid batch operations.',
      );
    }
    final validatedOps = validation.ops!;

    // Security gate: any batch containing direct state/audit mutations MUST be
    // confirmed by the user in Coach AI Inbox before applying so an external
    // agent payload can never accidentally overwrite routines or settings.
    final needsConfirmation =
        validatedOps.any((op) => _requiresBatchConfirmation(op.command));
    if (needsConfirmation) {
      final normalizedOps = validatedOps
          .map((op) => {'command': op.command, 'args': op.args})
          .toList();
      final opSummaries = validatedOps
          .map((op) => _describeBatchOp(op.command, op.args))
          .toList();
      final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
      final count = validatedOps.length;
      final previewHeadline = opSummaries.take(2).join(' · ');
      final extraSuffix = count > 2 ? ' (+${count - 2} more)' : '';
      final summary = AgentSafety.sanitizeText(
        'Bulk update ($count ${count == 1 ? 'change' : 'changes'}): $previewHeadline$extraSuffix',
        fallback: 'Bulk update ($count ${count == 1 ? 'change' : 'changes'})',
        maxLength: AgentSafety.maxStringLength,
      );
      final entry = AgentAuditEntry(
        id: auditId,
        timestamp: DateTime.now(),
        actor: actor,
        action: 'batch',
        summary: summary,
        payload: {
          'ops': normalizedOps,
          'stopOnError': stopOnError,
          'opSummaries': opSummaries,
        },
        status: AgentAuditStatus.proposed,
      );
      await _store.appendAuditEntry(entry);

      return AgentCommandResult(
        ok: true,
        command: 'batch',
        auditId: auditId,
        data: {
          'queuedForApproval': true,
          'requiresConfirmation': true,
          'total': count,
          'auditEntry': entry.toJson(),
        },
      );
    }

    // Read-only and propose_adjustment-only batches execute immediately.
    var succeeded = 0;
    var failed = 0;
    final results = <Map<String, dynamic>>[];

    for (var i = 0; i < validatedOps.length; i++) {
      final op = validatedOps[i];
      final res = await executeCommand(op.command, op.args, actor: actor);
      if (res.ok) {
        succeeded++;
      } else {
        failed++;
      }
      results.add({
        'index': i,
        ...res.toJson(),
      });
      if (!res.ok && stopOnError) {
        break;
      }
    }

    return AgentCommandResult(
      ok: failed == 0,
      command: 'batch',
      error: failed == 0
          ? null
          : '$failed of ${validatedOps.length} batch operation(s) failed.',
      data: {
        'total': validatedOps.length,
        'executed': results.length,
        'succeeded': succeeded,
        'failed': failed,
        'results': results,
      },
    );
  }

  Future<AgentCommandResult> _handleApproveBatchProposal(
    AgentAuditEntry entry,
  ) async {
    final rawOps = entry.payload['ops'];
    if (rawOps is! List) {
      return const AgentCommandResult(
        ok: false,
        command: 'approve_proposal',
        error: 'Batch proposal payload is missing "ops".',
      );
    }
    final validation = _validateBatchOps(rawOps);
    if (validation.error != null || validation.ops == null) {
      return AgentCommandResult(
        ok: false,
        command: 'approve_proposal',
        error: validation.error ?? 'Batch proposal payload failed validation.',
      );
    }
    final validatedOps = validation.ops!;
    final stopOnError = entry.payload['stopOnError'] == true;

    // Snapshot ONLY batch-mutable domain state (excluding sessions, activeSession,
    // customExercises, bodyMetrics, and auditLog) so revert never wipes
    // post-batch workouts or bloats storage.
    final preBatchDomainState = _store.exportPreBatchDomainState();
    final preBatchSupplementReminders =
        _store.supplementReminders.map((r) => r.toJson()).toList();
    final preBatchSupplementLogs =
        _store.supplementLogs.map((l) => l.toJson()).toList();
    final preBatchCustomFoodsById = <String, Map<String, dynamic>>{
      for (final f in _store.customFoods) f.id: f.toJson(),
    };

    var succeeded = 0;
    var failed = 0;
    final results = <Map<String, dynamic>>[];
    final childAuditIds = <String>[];
    final addedBodyMetricIds = <String>[];
    final deletedBodyMetrics = <Map<String, dynamic>>[];
    final addedCustomExerciseIds = <String>[];
    final deletedSessions = <Map<String, dynamic>>[];
    final addedFoodLogIds = <String>[];
    final deletedFoodLogs = <Map<String, dynamic>>[];
    final addedCustomFoodIds = <String>[];
    final addedCustomFoodIdSet = <String>{};
    final previousCustomFoods = <Map<String, dynamic>>[];
    final recordedPrevCustomFoodIds = <String>{};
    var mutatedSupplementReminders = false;
    var mutatedSupplementLogs = false;

    void trackCustomFoodTouch(String fid) {
      if (preBatchCustomFoodsById.containsKey(fid)) {
        if (recordedPrevCustomFoodIds.add(fid)) {
          previousCustomFoods.add(preBatchCustomFoodsById[fid]!);
        }
      } else {
        if (addedCustomFoodIdSet.add(fid)) {
          addedCustomFoodIds.add(fid);
        }
      }
    }

    for (var i = 0; i < validatedOps.length; i++) {
      final op = validatedOps[i];
      final res = await executeCommand(op.command, op.args, actor: entry.actor);
      if (res.ok) {
        succeeded++;
        if (res.auditId != null && res.auditId!.isNotEmpty) {
          childAuditIds.add(res.auditId!);
        }
        if (op.command == 'import_qr_measurement' &&
            res.data?['logged'] == true) {
          final loggedEntry = res.data?['entry'];
          if (loggedEntry is Map && loggedEntry['id'] is String) {
            addedBodyMetricIds.add(loggedEntry['id'] as String);
          }
        } else if (op.command == 'log_body_measurement') {
          final loggedEntry = res.data?['entry'];
          if (loggedEntry is Map && loggedEntry['id'] is String) {
            addedBodyMetricIds.add(loggedEntry['id'] as String);
          }
        } else if (op.command == 'delete_body_measurement') {
          final deletedEntry = res.data?['deletedEntry'];
          if (deletedEntry is Map<String, dynamic>) {
            deletedBodyMetrics.add(deletedEntry);
          }
        } else if (op.command == 'add_custom_exercise') {
          final ex = res.data?['exercise'];
          if (ex is Map && ex['id'] is String) {
            addedCustomExerciseIds.add(ex['id'] as String);
          }
        } else if (op.command == 'delete_workout_session') {
          final deletedSession = res.data?['deletedSession'];
          if (deletedSession is Map<String, dynamic>) {
            deletedSessions.add(deletedSession);
          }
        } else if (op.command == 'log_food_entry') {
          final loggedEntry = res.data?['entry'];
          if (loggedEntry is Map && loggedEntry['id'] is String) {
            addedFoodLogIds.add(loggedEntry['id'] as String);
          }
          final savedFood = res.data?['savedCustomFood'];
          if (savedFood is Map && savedFood['id'] is String) {
            trackCustomFoodTouch(savedFood['id'] as String);
          }
        } else if (op.command == 'delete_food_entry') {
          final deletedEntry = res.data?['deletedEntry'];
          if (deletedEntry is Map<String, dynamic>) {
            final delId = deletedEntry['id'] as String?;
            if (delId != null && addedFoodLogIds.contains(delId)) {
              addedFoodLogIds.remove(delId);
            } else {
              deletedFoodLogs.add(deletedEntry);
            }
          }
        } else if (op.command == 'save_custom_food') {
          final food = res.data?['food'];
          if (food is Map && food['id'] is String) {
            trackCustomFoodTouch(food['id'] as String);
          }
        } else if (op.command == 'log_supplement') {
          mutatedSupplementLogs = true;
        } else if (op.command == 'update_supplement_reminder' ||
            op.command == 'delete_supplement_reminder') {
          mutatedSupplementReminders = true;
        }
      } else {
        failed++;
      }
      results.add({
        'index': i,
        ...res.toJson(),
      });
      if (!res.ok && stopOnError) {
        break;
      }
    }

    var finalEntry = entry;
    if (succeeded > 0) {
      finalEntry = entry.copyWith(
        status: AgentAuditStatus.applied,
        previousState: {
          'domainState': preBatchDomainState,
          if (addedBodyMetricIds.isNotEmpty)
            'addedBodyMetricIds': addedBodyMetricIds,
          if (deletedBodyMetrics.isNotEmpty)
            'deletedBodyMetrics': deletedBodyMetrics,
          if (addedCustomExerciseIds.isNotEmpty)
            'addedCustomExerciseIds': addedCustomExerciseIds,
          if (deletedSessions.isNotEmpty) 'deletedSessions': deletedSessions,
          if (addedFoodLogIds.isNotEmpty) 'addedFoodLogIds': addedFoodLogIds,
          if (deletedFoodLogs.isNotEmpty) 'deletedFoodLogs': deletedFoodLogs,
          if (addedCustomFoodIds.isNotEmpty)
            'addedCustomFoodIds': addedCustomFoodIds,
          if (previousCustomFoods.isNotEmpty)
            'previousCustomFoods': previousCustomFoods,
          if (mutatedSupplementReminders)
            'previousSupplementReminders': preBatchSupplementReminders,
          if (mutatedSupplementLogs)
            'previousSupplementLogs': preBatchSupplementLogs,
          if (childAuditIds.isNotEmpty) 'childAuditIds': childAuditIds,
        },
      );
      await _store.promoteAndUpdateAuditEntry(finalEntry);
    }

    return AgentCommandResult(
      ok: failed == 0,
      command: 'approve_proposal',
      auditId: entry.id,
      error: failed == 0
          ? null
          : '$failed of ${validatedOps.length} batch operation(s) failed.',
      data: {
        'total': validatedOps.length,
        'executed': results.length,
        'succeeded': succeeded,
        'failed': failed,
        'results': results,
        'auditEntry': finalEntry.toJson(),
      },
    );
  }

  // ==================== FULL SNAPSHOT, HISTORY & ACTIVE WORKOUT ====================

  AgentCommandResult _handleGetFullSnapshot(Map<String, dynamic> args) {
    final histLimRes = _optInt(args, 'historyLimit');
    final metLimRes = _optInt(args, 'metricsLimit');
    final err = histLimRes.error ?? metLimRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'get_full_snapshot',
        error: err,
      );
    }
    final historyLimit = histLimRes.value ?? 30;
    if (historyLimit < 1 || historyLimit > 100) {
      return const AgentCommandResult(
        ok: false,
        command: 'get_full_snapshot',
        error: 'Parameter "historyLimit" must be between 1 and 100.',
      );
    }
    final metricsLimit = metLimRes.value ?? 30;
    if (metricsLimit < 1 || metricsLimit > 100) {
      return const AgentCommandResult(
        ok: false,
        command: 'get_full_snapshot',
        error: 'Parameter "metricsLimit" must be between 1 and 100.',
      );
    }

    final sortedSessions = [..._store.sessions]
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    final recentWorkouts =
        sortedSessions.take(historyLimit).map((s) => s.toJson()).toList();
    final recentMetrics =
        _store.bodyMetrics.reversed.take(metricsLimit).map((m) => m.toJson()).toList();
    final pendingProposals = _store.agentAuditLog
        .where((e) => e.status == AgentAuditStatus.proposed)
        .map((e) => e.toJson())
        .toList();

    final active = _store.activeSession;
    Map<String, dynamic>? activeWorkoutSummary;
    if (active != null) {
      var completedWorking = 0;
      var totalWorking = 0;
      for (final ex in active.exercises) {
        for (final st in ex.sets) {
          if (!st.isWarmup) {
            totalWorking++;
            if (st.completed) completedWorking++;
          }
        }
      }
      activeWorkoutSummary = {
        'id': active.id,
        'routineId': active.routineId,
        'trainingDayId': active.trainingDayId,
        'dayName': active.dayName,
        'startedAt': active.startedAt.toIso8601String(),
        'exerciseCount': active.exercises.length,
        'completedWorkingSets': completedWorking,
        'totalWorkingSets': totalWorking,
      };
    }

    return AgentCommandResult(
      ok: true,
      command: 'get_full_snapshot',
      data: {
        'activeRoutineId': _store.activeRoutineId,
        'activeRoutine': _store.activeRoutine.toJson(),
        'routines': _store.routines.map((r) => r.toJson()).toList(),
        'recentWorkouts': recentWorkouts,
        'totalWorkoutCount': _store.sessions.length,
        'bodyMetrics': {
          'trend': _store.bodyMetricTrend.toJson(),
          'entries': recentMetrics,
          'totalCount': _store.bodyMetrics.length,
        },
        'profile': _store.userProfile.toJson(),
        'activeInjuries':
            _store.userProfile.activeInjuries.map((i) => i.toJson()).toList(),
        'physiqueTargets': _store.physiqueTargets.toJson(),
        'settings': {
          'aggressiveness': _store.aggressiveness.name,
          'weightUnit': _store.weightUnit.name,
          'themeMode': _store.themeMode.name,
          'aiRecommendationsEnabled': _store.aiRecommendationsEnabled,
          'trainingPhase': _store.trainingPhase,
          'subgroupBiases': _store.subgroupBiases,
          'ignoredSubgroups': _store.ignoredSubgroups.toList()..sort(),
          'maxSetsPerDay': _store.maxSetsPerDay,
          'maxSessionMinutes': _store.maxSessionMinutes,
          'exerciseBaseWeightsKg': _store.exerciseBaseWeightsKg,
        },
        'activeWorkout': activeWorkoutSummary,
        'nutritionSummary': _buildCompactNutritionSnapshot(),
        'pendingProposals': pendingProposals,
        'pendingSubgroupProposals': _store
            .activeSubgroupSuggestions()
            .map((s) => s.toJson())
            .toList(),
        'pendingInboxCount': _store.pendingInboxCount,
        'activeOverrides':
            _store.agentOverrides.map((k, v) => MapEntry(k, v.toJson())),
        'customExerciseCount': _store.customExercises.length,
        'customExercises': _store.customExercises.map((e) {
          final prof = subgroupsForExercise(e);
          final stress = jointStressForExercise(e);
          return {
            'id': e.id,
            'name': e.name,
            'primaryMuscle': e.primaryMuscle.name,
            'secondaryMuscles': e.secondaryMuscles.map((m) => m.name).toList(),
            'equipment': e.equipment.name,
            'directSubgroups': prof.directSubgroups.map((s) => s.name).toList(),
            'synergistSubgroups':
                prof.synergistSubgroups.map((s) => s.name).toList(),
            'jointStress': {
              for (final entry in stress.entries)
                entry.key.name: entry.value.name,
            },
          };
        }).toList(),
        'jointStressMap': {
          for (final ex in {
            for (final d in _store.activeRoutine.days)
              for (final slot in d.exercises)
                if (_store.exerciseById(slot.exerciseId) != null)
                  _store.exerciseById(slot.exerciseId)!,
            ..._store.customExercises,
          })
            ex.id: {
              for (final entry in jointStressForExercise(ex).entries)
                entry.key.name: entry.value.name,
            },
        },
      },
    );
  }

  AgentCommandResult _handleGetAllHistory(Map<String, dynamic> args) {
    final limRes = _optInt(args, 'limit');
    final exRes = _optString(args, 'exerciseId');
    final sinceRes = _optString(args, 'sinceDate');
    final err = limRes.error ?? exRes.error ?? sinceRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'get_all_history',
        error: err,
      );
    }

    final limit = limRes.value ?? 30;
    if (limit < 1 || limit > 100) {
      return const AgentCommandResult(
        ok: false,
        command: 'get_all_history',
        error: 'Parameter "limit" must be between 1 and 100.',
      );
    }
    final filterExId =
        exRes.value != null && exRes.value!.isNotEmpty ? exRes.value! : null;
    if (filterExId != null && !AgentSafety.isValidId(filterExId)) {
      return AgentCommandResult(
        ok: false,
        command: 'get_all_history',
        error: 'Invalid exerciseId "$filterExId".',
      );
    }

    DateTime? since;
    if (sinceRes.value != null && sinceRes.value!.trim().isNotEmpty) {
      since = DateTime.tryParse(sinceRes.value!.trim());
      if (since == null) {
        return AgentCommandResult(
          ok: false,
          command: 'get_all_history',
          error:
              'Invalid sinceDate "${sinceRes.value}". Expected ISO-8601 date string.',
        );
      }
    }

    final sorted = [..._store.sessions]
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    final filtered = <Map<String, dynamic>>[];
    for (final s in sorted) {
      if (since != null && s.startedAt.isBefore(since)) continue;
      if (filterExId != null) {
        final matchingLogs =
            s.exercises.where((e) => e.exerciseId == filterExId).toList();
        if (matchingLogs.isEmpty) continue;
        filtered.add({
          'id': s.id,
          'routineId': s.routineId,
          'trainingDayId': s.trainingDayId,
          'dayName': s.dayName,
          'startedAt': s.startedAt.toIso8601String(),
          if (s.completedAt != null)
            'completedAt': s.completedAt!.toIso8601String(),
          'exercises': matchingLogs.map((e) => e.toJson()).toList(),
        });
      } else {
        filtered.add(s.toJson());
      }
      if (filtered.length >= limit) break;
    }

    return AgentCommandResult(
      ok: true,
      command: 'get_all_history',
      data: {
        'count': filtered.length,
        'totalSessions': _store.sessions.length,
        'sessions': filtered,
      },
    );
  }

  AgentCommandResult _handleGetActiveWorkout() {
    final active = _store.activeSession;
    if (active == null) {
      return const AgentCommandResult(
        ok: true,
        command: 'get_active_workout',
        data: {'activeWorkout': null},
      );
    }
    var completedWorking = 0;
    var totalWorking = 0;
    var completedWarmups = 0;
    var totalWarmups = 0;
    for (final ex in active.exercises) {
      for (final st in ex.sets) {
        if (st.isWarmup) {
          totalWarmups++;
          if (st.completed) completedWarmups++;
        } else {
          totalWorking++;
          if (st.completed) completedWorking++;
        }
      }
    }
    return AgentCommandResult(
      ok: true,
      command: 'get_active_workout',
      data: {
        'activeWorkout': {
          ...active.toJson(),
          'completedWorkingSets': completedWorking,
          'totalWorkingSets': totalWorking,
          'completedWarmupSets': completedWarmups,
          'totalWarmupSets': totalWarmups,
        },
      },
    );
  }

  // ==================== NEW WRITE COMMANDS (AUDITED & REVERTIBLE) ====================

  ({List<TrainingDayExercise>? exercises, String? error})
      _parseDayExercisesList(
    dynamic rawExercises, {
    required bool allowEmpty,
  }) {
    if (rawExercises == null) {
      if (allowEmpty) return (exercises: const [], error: null);
      return (
        exercises: null,
        error: 'Each day must include a non-empty "exercises" list.',
      );
    }
    if (rawExercises is! List) {
      return (exercises: null, error: 'Parameter "exercises" must be a list.');
    }
    if (!allowEmpty && rawExercises.isEmpty) {
      return (
        exercises: null,
        error: 'Each day must contain at least 1 exercise.',
      );
    }
    if (rawExercises.length > 30) {
      return (
        exercises: null,
        error: 'A training day cannot exceed 30 exercises.',
      );
    }

    final parsed = <TrainingDayExercise>[];
    final seenIds = <String>{};
    for (var i = 0; i < rawExercises.length; i++) {
      final rawItem = rawExercises[i];
      if (rawItem is! Map) {
        return (
          exercises: null,
          error: 'Exercise #$i must be an object with "exerciseId".',
        );
      }
      final item = Map<String, dynamic>.from(rawItem);
      final exIdRes = _optString(item, 'exerciseId');
      final setsRes = _optInt(item, 'targetSets');
      final repsRes = _optInt(item, 'targetReps');
      final restRes = _optInt(item, 'restSeconds');
      final supersetRes = _optString(item, 'supersetGroupId');
      final err = exIdRes.error ??
          setsRes.error ??
          repsRes.error ??
          restRes.error ??
          supersetRes.error;
      if (err != null) return (exercises: null, error: err);

      var finalSetDrop = false;
      if (item.containsKey('finalSetDrop') && item['finalSetDrop'] != null) {
        final rawDrop = item['finalSetDrop'];
        if (rawDrop is bool) {
          finalSetDrop = rawDrop;
        } else {
          return (
            exercises: null,
            error: 'Parameter "finalSetDrop" must be a boolean at index $i.',
          );
        }
      }

      final exId = exIdRes.value;
      final resolvedEx =
          AgentSafety.isValidId(exId) ? _store.exerciseById(exId!) : null;
      if (resolvedEx == null) {
        return (
          exercises: null,
          error: 'Unknown or invalid exerciseId "$exId" at index $i.',
        );
      }
      if (!seenIds.add(exId!)) {
        return (
          exercises: null,
          error: 'Duplicate exerciseId "$exId" in training day.',
        );
      }
      final sets = setsRes.value ?? 3;
      final reps = repsRes.value ?? 10;
      final rest = restRes.value ?? recommendedRestSecondsFor(resolvedEx);
      if (sets < 1 || sets > 10) {
        return (
          exercises: null,
          error: 'Parameter "targetSets" must be between 1 and 10.',
        );
      }
      if (reps < 1 || reps > 50) {
        return (
          exercises: null,
          error: 'Parameter "targetReps" must be between 1 and 50.',
        );
      }
      if (rest < 15 || rest > 300) {
        return (
          exercises: null,
          error: 'Parameter "restSeconds" must be between 15 and 300.',
        );
      }
      final cleanSuperset = supersetRes.value != null
          ? AgentSafety.sanitizeText(supersetRes.value, maxLength: 24)
          : null;
      parsed.add(
        TrainingDayExercise(
          exerciseId: exId,
          targetSets: sets,
          targetReps: reps,
          restSeconds: rest,
          supersetGroupId: cleanSuperset != null && cleanSuperset.isNotEmpty
              ? cleanSuperset
              : null,
          finalSetDrop: finalSetDrop,
        ),
      );
    }
    return (exercises: parsed, error: null);
  }

  Future<AgentCommandResult> _handleCreateRoutine(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final nameRes = _optString(args, 'name');
    final descRes = _optString(args, 'description');
    final envRes = _optString(args, 'environment');
    final err = nameRes.error ?? descRes.error ?? envRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'create_routine',
        error: err,
      );
    }
    final cleanName = AgentSafety.sanitizeText(nameRes.value, maxLength: 80);
    if (cleanName.isEmpty) {
      return const AgentCommandResult(
        ok: false,
        command: 'create_routine',
        error: 'Parameter "name" is required and must not be empty.',
      );
    }
    final cleanDesc =
        AgentSafety.sanitizeText(descRes.value, fallback: '', maxLength: 256);

    RoutineEnvironment environment = RoutineEnvironment.custom;
    if (envRes.value != null && envRes.value!.isNotEmpty) {
      final env = RoutineEnvironment.values
          .firstWhereOrNull((e) => e.name == envRes.value!.toLowerCase());
      if (env == null) {
        return AgentCommandResult(
          ok: false,
          command: 'create_routine',
          error:
              'Invalid environment "${envRes.value}". Expected one of: gym, home, hotel, custom.',
        );
      }
      environment = env;
    }

    final rawDays = args['days'];
    if (rawDays is! List || rawDays.isEmpty) {
      return const AgentCommandResult(
        ok: false,
        command: 'create_routine',
        error: 'Parameter "days" must be a non-empty list of training days.',
      );
    }
    if (rawDays.length > 14) {
      return const AgentCommandResult(
        ok: false,
        command: 'create_routine',
        error: 'A routine cannot exceed 14 training days.',
      );
    }

    final days = <TrainingDayTemplate>[];
    for (var i = 0; i < rawDays.length; i++) {
      final rawDay = rawDays[i];
      if (rawDay is! Map) {
        return AgentCommandResult(
          ok: false,
          command: 'create_routine',
          error: 'Day #$i must be an object with "name" and "exercises".',
        );
      }
      final dayMap = Map<String, dynamic>.from(rawDay);
      final dayNameRes = _optString(dayMap, 'name');
      final focusRes = _optString(dayMap, 'focus');
      if (dayNameRes.error != null || focusRes.error != null) {
        return AgentCommandResult(
          ok: false,
          command: 'create_routine',
          error: dayNameRes.error ?? focusRes.error,
        );
      }
      final dayName =
          AgentSafety.sanitizeText(dayNameRes.value, maxLength: 80);
      if (dayName.isEmpty) {
        return AgentCommandResult(
          ok: false,
          command: 'create_routine',
          error: 'Day #$i requires a non-empty "name".',
        );
      }
      final focus = AgentSafety.sanitizeText(
        focusRes.value,
        fallback: dayName,
        maxLength: 120,
      );
      final exResult = _parseDayExercisesList(
        dayMap['exercises'],
        allowEmpty: false,
      );
      if (exResult.error != null || exResult.exercises == null) {
        return AgentCommandResult(
          ok: false,
          command: 'create_routine',
          error: 'Day #$i: ${exResult.error}',
        );
      }
      final warmCardioRes = _parseCardioBlockArg(
        dayMap['warmupCardio'],
        phase: CardioPhase.warmup,
        paramName: 'days[$i].warmupCardio',
      );
      if (warmCardioRes.error != null) {
        return AgentCommandResult(
          ok: false,
          command: 'create_routine',
          error: warmCardioRes.error,
        );
      }
      final postCardioRes = _parseCardioBlockArg(
        dayMap['postCardio'],
        phase: CardioPhase.cooldown,
        paramName: 'days[$i].postCardio',
      );
      if (postCardioRes.error != null) {
        return AgentCommandResult(
          ok: false,
          command: 'create_routine',
          error: postCardioRes.error,
        );
      }
      days.add(
        TrainingDayTemplate(
          id: 'day_${_uuid.v4().substring(0, 8)}',
          name: dayName,
          focus: focus,
          exercises: exResult.exercises!,
          warmupCardio: warmCardioRes.block,
          postCardio: postCardioRes.block,
        ),
      );
    }

    final routine = await _store.addCustomRoutine(
      name: cleanName,
      description: cleanDesc,
      environment: environment,
      days: days,
    );

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'create_routine',
      summary: 'Created routine "${routine.name}" (${days.length} days)',
      payload: {
        'routineId': routine.id,
        'name': routine.name,
        'dayCount': days.length,
      },
      previousState: {
        'routineId': routine.id,
      },
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'create_routine',
      auditId: auditId,
      data: {
        'routine': routine.toJson(),
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleDeleteRoutine(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final idRes = _optString(args, 'routineId');
    if (idRes.error != null) {
      return AgentCommandResult(
        ok: false,
        command: 'delete_routine',
        error: idRes.error,
      );
    }
    final routineId = idRes.value;
    if (!AgentSafety.isValidId(routineId)) {
      return AgentCommandResult(
        ok: false,
        command: 'delete_routine',
        error: 'Invalid routineId "$routineId".',
      );
    }
    final idx = _store.routines.indexWhere((r) => r.id == routineId);
    if (idx < 0) {
      return AgentCommandResult(
        ok: false,
        command: 'delete_routine',
        error: 'Routine "$routineId" not found.',
      );
    }
    if (_store.routines.length <= 1) {
      return const AgentCommandResult(
        ok: false,
        command: 'delete_routine',
        error: 'Cannot delete the last remaining routine.',
      );
    }

    final target = _store.routines[idx];
    final prevActiveId = _store.activeRoutineId;
    final deleted = await _store.deleteRoutine(target.id);
    if (!deleted) {
      return const AgentCommandResult(
        ok: false,
        command: 'delete_routine',
        error: 'Failed to delete routine.',
      );
    }

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'delete_routine',
      summary: 'Deleted routine "${target.name}"',
      payload: {
        'routineId': target.id,
        'name': target.name,
      },
      previousState: {
        'routine': target.toJson(),
        'index': idx,
        if (prevActiveId == target.id) 'previousActiveRoutineId': prevActiveId,
      },
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'delete_routine',
      auditId: auditId,
      data: {
        'deletedRoutineId': target.id,
        'activeRoutineId': _store.activeRoutineId,
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleRenameRoutine(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final idRes = _optString(args, 'routineId');
    final nameRes = _optString(args, 'name');
    final descRes = _optString(args, 'description');
    final err = idRes.error ?? nameRes.error ?? descRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'rename_routine',
        error: err,
      );
    }
    final routineId = idRes.value;
    if (!AgentSafety.isValidId(routineId)) {
      return AgentCommandResult(
        ok: false,
        command: 'rename_routine',
        error: 'Invalid routineId "$routineId".',
      );
    }
    final cleanName = AgentSafety.sanitizeText(nameRes.value, maxLength: 80);
    if (cleanName.isEmpty) {
      return const AgentCommandResult(
        ok: false,
        command: 'rename_routine',
        error: 'Parameter "name" is required and must not be empty.',
      );
    }
    final routine = _store.routines.firstWhereOrNull((r) => r.id == routineId);
    if (routine == null) {
      return AgentCommandResult(
        ok: false,
        command: 'rename_routine',
        error: 'Routine "$routineId" not found.',
      );
    }
    final nextDesc = descRes.value != null
        ? AgentSafety.sanitizeText(descRes.value, fallback: '', maxLength: 256)
        : routine.description;

    final prevName = routine.name;
    final prevDesc = routine.description;
    final updated = routine.copyWith(name: cleanName, description: nextDesc);
    final ok = await _store.updateRoutine(updated);
    if (!ok) {
      return const AgentCommandResult(
        ok: false,
        command: 'rename_routine',
        error: 'Failed to rename routine.',
      );
    }

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'rename_routine',
      summary: 'Renamed routine "$prevName" → "$cleanName"',
      payload: {
        'routineId': routine.id,
        'name': cleanName,
        'description': nextDesc,
      },
      previousState: {
        'routineId': routine.id,
        'name': prevName,
        'description': prevDesc,
      },
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'rename_routine',
      auditId: auditId,
      data: {
        'routine': updated.toJson(),
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleAddRoutineDay(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final routineIdRes = _optString(args, 'routineId');
    final nameRes = _optString(args, 'name');
    final focusRes = _optString(args, 'focus');
    final err = routineIdRes.error ?? nameRes.error ?? focusRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'add_routine_day',
        error: err,
      );
    }
    final routineId =
        (routineIdRes.value != null && routineIdRes.value!.isNotEmpty)
            ? routineIdRes.value!
            : _store.activeRoutineId;
    if (!AgentSafety.isValidId(routineId)) {
      return AgentCommandResult(
        ok: false,
        command: 'add_routine_day',
        error: 'Invalid routineId "$routineId".',
      );
    }
    final cleanName = AgentSafety.sanitizeText(nameRes.value, maxLength: 80);
    if (cleanName.isEmpty) {
      return const AgentCommandResult(
        ok: false,
        command: 'add_routine_day',
        error: 'Parameter "name" is required and must not be empty.',
      );
    }
    final routine = _store.routines.firstWhereOrNull((r) => r.id == routineId);
    if (routine == null) {
      return AgentCommandResult(
        ok: false,
        command: 'add_routine_day',
        error: 'Routine "$routineId" not found.',
      );
    }
    if (routine.days.length >= 14) {
      return const AgentCommandResult(
        ok: false,
        command: 'add_routine_day',
        error: 'Routine already has the maximum of 14 training days.',
      );
    }

    final exResult = _parseDayExercisesList(
      args['exercises'],
      allowEmpty: true,
    );
    if (exResult.error != null || exResult.exercises == null) {
      return AgentCommandResult(
        ok: false,
        command: 'add_routine_day',
        error: exResult.error,
      );
    }

    final warmCardioRes = _parseCardioBlockArg(
      args['warmupCardio'],
      phase: CardioPhase.warmup,
      paramName: 'warmupCardio',
    );
    if (warmCardioRes.error != null) {
      return AgentCommandResult(
        ok: false,
        command: 'add_routine_day',
        error: warmCardioRes.error,
      );
    }
    final postCardioRes = _parseCardioBlockArg(
      args['postCardio'],
      phase: CardioPhase.cooldown,
      paramName: 'postCardio',
    );
    if (postCardioRes.error != null) {
      return AgentCommandResult(
        ok: false,
        command: 'add_routine_day',
        error: postCardioRes.error,
      );
    }

    final newDay = TrainingDayTemplate(
      id: 'day_${_uuid.v4().substring(0, 8)}',
      name: cleanName,
      focus: AgentSafety.sanitizeText(
        focusRes.value,
        fallback: cleanName,
        maxLength: 120,
      ),
      exercises: exResult.exercises!,
      warmupCardio: warmCardioRes.block,
      postCardio: postCardioRes.block,
    );
    final ok = await _store.addTrainingDayToRoutine(routine.id, newDay);
    if (!ok) {
      return const AgentCommandResult(
        ok: false,
        command: 'add_routine_day',
        error: 'Failed to add training day to routine.',
      );
    }

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'add_routine_day',
      summary: 'Added day "${newDay.name}" to ${routine.name}',
      payload: {
        'routineId': routine.id,
        'dayId': newDay.id,
        'name': newDay.name,
        'exerciseCount': newDay.exercises.length,
      },
      previousState: {
        'routineId': routine.id,
        'dayId': newDay.id,
      },
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'add_routine_day',
      auditId: auditId,
      data: {
        'routineId': routine.id,
        'day': newDay.toJson(),
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleRemoveRoutineDay(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final routineIdRes = _optString(args, 'routineId');
    final dayIdRes = _optString(args, 'dayId');
    final err = routineIdRes.error ?? dayIdRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'remove_routine_day',
        error: err,
      );
    }
    final routineId =
        (routineIdRes.value != null && routineIdRes.value!.isNotEmpty)
            ? routineIdRes.value!
            : _store.activeRoutineId;
    final dayId = dayIdRes.value;
    if (!AgentSafety.isValidId(routineId) || !AgentSafety.isValidId(dayId)) {
      return const AgentCommandResult(
        ok: false,
        command: 'remove_routine_day',
        error: 'routineId and dayId must be valid IDs.',
      );
    }
    final routine = _store.routines.firstWhereOrNull((r) => r.id == routineId);
    if (routine == null) {
      return AgentCommandResult(
        ok: false,
        command: 'remove_routine_day',
        error: 'Routine "$routineId" not found.',
      );
    }
    final dayIdx = routine.days.indexWhere((d) => d.id == dayId);
    if (dayIdx < 0) {
      return AgentCommandResult(
        ok: false,
        command: 'remove_routine_day',
        error: 'Training day "$dayId" not found in routine "${routine.id}".',
      );
    }
    if (routine.days.length <= 1) {
      return AgentCommandResult(
        ok: false,
        command: 'remove_routine_day',
        error:
            'Cannot remove the last training day from routine "${routine.id}" (must keep ≥1 day).',
      );
    }

    final targetDay = routine.days[dayIdx];
    final ok =
        await _store.removeTrainingDayFromRoutine(routine.id, targetDay.id);
    if (!ok) {
      return const AgentCommandResult(
        ok: false,
        command: 'remove_routine_day',
        error: 'Failed to remove training day.',
      );
    }

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'remove_routine_day',
      summary: 'Removed day "${targetDay.name}" from ${routine.name}',
      payload: {
        'routineId': routine.id,
        'dayId': targetDay.id,
      },
      previousState: {
        'routineId': routine.id,
        'day': targetDay.toJson(),
        'index': dayIdx,
      },
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'remove_routine_day',
      auditId: auditId,
      data: {
        'routineId': routine.id,
        'removedDayId': targetDay.id,
        'remainingDays': routine.days.length - 1,
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleReorderRoutineDays(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final routineIdRes = _optString(args, 'routineId');
    if (routineIdRes.error != null) {
      return AgentCommandResult(
        ok: false,
        command: 'reorder_routine_days',
        error: routineIdRes.error,
      );
    }
    final routineId =
        (routineIdRes.value != null && routineIdRes.value!.isNotEmpty)
            ? routineIdRes.value!
            : _store.activeRoutineId;
    if (!AgentSafety.isValidId(routineId)) {
      return AgentCommandResult(
        ok: false,
        command: 'reorder_routine_days',
        error: 'Invalid routineId "$routineId".',
      );
    }
    final rawDayIds = args['dayIds'];
    if (rawDayIds is! List || rawDayIds.isEmpty) {
      return const AgentCommandResult(
        ok: false,
        command: 'reorder_routine_days',
        error: 'Parameter "dayIds" must be a non-empty list of day IDs.',
      );
    }
    final dayIds = <String>[];
    for (final item in rawDayIds) {
      if (item is! String || !AgentSafety.isValidId(item)) {
        return const AgentCommandResult(
          ok: false,
          command: 'reorder_routine_days',
          error: 'All items in "dayIds" must be valid ID strings.',
        );
      }
      dayIds.add(item);
    }

    final routine = _store.routines.firstWhereOrNull((r) => r.id == routineId);
    if (routine == null) {
      return AgentCommandResult(
        ok: false,
        command: 'reorder_routine_days',
        error: 'Routine "$routineId" not found.',
      );
    }
    final prevDayIds = routine.days.map((d) => d.id).toList();
    if (dayIds.length != prevDayIds.length ||
        dayIds.toSet().length != prevDayIds.length ||
        !prevDayIds.toSet().containsAll(dayIds)) {
      return const AgentCommandResult(
        ok: false,
        command: 'reorder_routine_days',
        error:
            'Parameter "dayIds" must be an exact permutation of the routine\'s existing day IDs.',
      );
    }

    final ok = await _store.reorderTrainingDaysByIds(routine.id, dayIds);
    if (!ok) {
      return const AgentCommandResult(
        ok: false,
        command: 'reorder_routine_days',
        error: 'Failed to reorder routine days.',
      );
    }

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'reorder_routine_days',
      summary: 'Reordered days in ${routine.name}',
      payload: {
        'routineId': routine.id,
        'dayIds': dayIds,
      },
      previousState: {
        'routineId': routine.id,
        'dayIds': prevDayIds,
      },
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'reorder_routine_days',
      auditId: auditId,
      data: {
        'routineId': routine.id,
        'dayIds': dayIds,
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleReorderRoutineExercises(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final routineIdRes = _optString(args, 'routineId');
    final dayIdRes = _optString(args, 'dayId');
    final err = routineIdRes.error ?? dayIdRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'reorder_routine_exercises',
        error: err,
      );
    }
    final routineId =
        (routineIdRes.value != null && routineIdRes.value!.isNotEmpty)
            ? routineIdRes.value!
            : _store.activeRoutineId;
    final dayId = dayIdRes.value;
    if (!AgentSafety.isValidId(routineId) || !AgentSafety.isValidId(dayId)) {
      return const AgentCommandResult(
        ok: false,
        command: 'reorder_routine_exercises',
        error: 'routineId and dayId must be valid IDs.',
      );
    }

    final rawExIds = args['exerciseIds'];
    if (rawExIds is! List || rawExIds.isEmpty) {
      return const AgentCommandResult(
        ok: false,
        command: 'reorder_routine_exercises',
        error:
            'Parameter "exerciseIds" must be a non-empty list of exercise IDs.',
      );
    }
    final exIds = <String>[];
    for (final item in rawExIds) {
      if (item is! String || !AgentSafety.isValidId(item)) {
        return const AgentCommandResult(
          ok: false,
          command: 'reorder_routine_exercises',
          error: 'All items in "exerciseIds" must be valid ID strings.',
        );
      }
      exIds.add(item);
    }

    final routine = _store.routines.firstWhereOrNull((r) => r.id == routineId);
    if (routine == null) {
      return AgentCommandResult(
        ok: false,
        command: 'reorder_routine_exercises',
        error: 'Routine "$routineId" not found.',
      );
    }
    final day = routine.days.firstWhereOrNull((d) => d.id == dayId);
    if (day == null) {
      return AgentCommandResult(
        ok: false,
        command: 'reorder_routine_exercises',
        error: 'Training day "$dayId" not found in routine "${routine.id}".',
      );
    }
    final prevExIds = day.exercises.map((e) => e.exerciseId).toList();
    if (exIds.length != prevExIds.length ||
        exIds.toSet().length != prevExIds.length ||
        !prevExIds.toSet().containsAll(exIds)) {
      return const AgentCommandResult(
        ok: false,
        command: 'reorder_routine_exercises',
        error:
            'Parameter "exerciseIds" must be an exact permutation of the day\'s existing exercise IDs.',
      );
    }

    final byId = {for (final e in day.exercises) e.exerciseId: e};
    final reordered = [for (final id in exIds) byId[id]!];
    final previousDaySnapshot = day.toJson();
    final updatedDay = day.copyWith(exercises: reordered);

    final ok = await _store.updateTrainingDayInRoutine(routine.id, updatedDay);
    if (!ok) {
      return const AgentCommandResult(
        ok: false,
        command: 'reorder_routine_exercises',
        error: 'Failed to reorder exercises in routine day.',
      );
    }

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'reorder_routine_exercises',
      summary: 'Reordered exercises in ${routine.name} (${day.name})',
      payload: {
        'routineId': routine.id,
        'dayId': day.id,
        'exerciseIds': exIds,
      },
      previousState: {
        'routineId': routine.id,
        'day': previousDaySnapshot,
      },
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'reorder_routine_exercises',
      auditId: auditId,
      data: {
        'routineId': routine.id,
        'dayId': day.id,
        'exerciseIds': exIds,
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleLogBodyMeasurement(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final weightRes = _optDouble(args, 'weightKg');
    final bfRes = _optDouble(args, 'bodyFatPercent');
    final smmRes = _optDouble(args, 'skeletalMuscleMassKg');
    final dateRes = _optString(args, 'date');
    final notesRes = _optString(args, 'notes');
    final err = weightRes.error ??
        bfRes.error ??
        smmRes.error ??
        dateRes.error ??
        notesRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'log_body_measurement',
        error: err,
      );
    }
    final weightKg = weightRes.value;
    if (weightKg == null || weightKg < 20.0 || weightKg > 350.0) {
      return const AgentCommandResult(
        ok: false,
        command: 'log_body_measurement',
        error: 'Parameter "weightKg" is required and must be between 20 and 350.',
      );
    }
    final bf = bfRes.value;
    if (bf != null && (bf < 2.0 || bf > 70.0)) {
      return const AgentCommandResult(
        ok: false,
        command: 'log_body_measurement',
        error: 'Parameter "bodyFatPercent" must be between 2 and 70.',
      );
    }
    final smm = smmRes.value;
    if (smm != null && (smm < 5.0 || smm > 120.0)) {
      return const AgentCommandResult(
        ok: false,
        command: 'log_body_measurement',
        error: 'Parameter "skeletalMuscleMassKg" must be between 5 and 120.',
      );
    }
    if (smm != null && smm > weightKg * 0.75) {
      return AgentCommandResult(
        ok: false,
        command: 'log_body_measurement',
        error:
            'Parameter "skeletalMuscleMassKg" ($smm kg) cannot exceed 75% of body weight ($weightKg kg).',
      );
    }

    DateTime? recordedAt;
    if (dateRes.value != null && dateRes.value!.trim().isNotEmpty) {
      recordedAt = DateTime.tryParse(dateRes.value!.trim());
      if (recordedAt == null) {
        return AgentCommandResult(
          ok: false,
          command: 'log_body_measurement',
          error:
              'Invalid date "${dateRes.value}". Expected ISO-8601 date string.',
        );
      }
    }

    final cleanNotes = notesRes.value != null
        ? AgentSafety.sanitizeText(notesRes.value, maxLength: 256)
        : null;

    final metric = await _store.addBodyMetric(
      weightKg: weightKg,
      bodyFatPercent: bf,
      skeletalMuscleMassKg: smm,
      recordedAt: recordedAt,
      notes: cleanNotes != null && cleanNotes.isNotEmpty ? cleanNotes : null,
    );

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'log_body_measurement',
      summary: 'Logged body measurement: ${metric.weightKg} kg'
          '${metric.bodyFatPercent != null ? ', ${metric.bodyFatPercent}% BF' : ''}'
          '${metric.skeletalMuscleMassKg != null ? ', ${metric.skeletalMuscleMassKg} kg SMM' : ''}',
      payload: metric.toJson(),
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'log_body_measurement',
      auditId: auditId,
      data: {
        'entry': metric.toJson(),
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleDeleteBodyMeasurement(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final idRes = _optString(args, 'measurementId');
    if (idRes.error != null) {
      return AgentCommandResult(
        ok: false,
        command: 'delete_body_measurement',
        error: idRes.error,
      );
    }
    final measurementId = idRes.value;
    if (!AgentSafety.isValidId(measurementId)) {
      return AgentCommandResult(
        ok: false,
        command: 'delete_body_measurement',
        error: 'Invalid measurementId "$measurementId".',
      );
    }
    final existing =
        _store.bodyMetrics.firstWhereOrNull((m) => m.id == measurementId);
    if (existing == null) {
      return AgentCommandResult(
        ok: false,
        command: 'delete_body_measurement',
        error: 'Body measurement "$measurementId" not found.',
      );
    }

    final deleted = await _store.deleteBodyMetric(existing.id);
    if (!deleted) {
      return const AgentCommandResult(
        ok: false,
        command: 'delete_body_measurement',
        error: 'Failed to delete body measurement.',
      );
    }

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'delete_body_measurement',
      summary: 'Deleted body measurement (${existing.weightKg} kg)',
      payload: {'measurementId': existing.id},
      previousState: {'entry': existing.toJson()},
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'delete_body_measurement',
      auditId: auditId,
      data: {
        'deletedMeasurementId': existing.id,
        'deletedEntry': existing.toJson(),
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleAddCustomExercise(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final nameRes = _optString(args, 'name');
    final muscleRes = _optString(args, 'primaryMuscle');
    final equipRes = _optString(args, 'equipment');
    final notesRes = _optString(args, 'notes');
    final err =
        nameRes.error ?? muscleRes.error ?? equipRes.error ?? notesRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'add_custom_exercise',
        error: err,
      );
    }

    final cleanName = AgentSafety.sanitizeText(nameRes.value, maxLength: 80);
    if (cleanName.isEmpty) {
      return const AgentCommandResult(
        ok: false,
        command: 'add_custom_exercise',
        error: 'Parameter "name" is required and must not be empty.',
      );
    }
    final primaryMuscle = MuscleGroup.values
        .firstWhereOrNull((m) => m.name == muscleRes.value);
    if (primaryMuscle == null) {
      return AgentCommandResult(
        ok: false,
        command: 'add_custom_exercise',
        error:
            'Invalid primaryMuscle "${muscleRes.value}". Expected one of: ${MuscleGroup.values.map((m) => m.name).join(', ')}.',
      );
    }
    final equipment = EquipmentType.values
        .firstWhereOrNull((e) => e.name == equipRes.value);
    if (equipment == null) {
      return AgentCommandResult(
        ok: false,
        command: 'add_custom_exercise',
        error:
            'Invalid equipment "${equipRes.value}". Expected one of: ${EquipmentType.values.map((e) => e.name).join(', ')}.',
      );
    }

    final secondaryMuscles = <MuscleGroup>[];
    final rawSec = args['secondaryMuscles'];
    if (rawSec != null) {
      if (rawSec is! List) {
        return const AgentCommandResult(
          ok: false,
          command: 'add_custom_exercise',
          error: 'Parameter "secondaryMuscles" must be a list of MuscleGroup names.',
        );
      }
      for (final item in rawSec) {
        if (item is! String) {
          return const AgentCommandResult(
            ok: false,
            command: 'add_custom_exercise',
            error: 'All items in "secondaryMuscles" must be strings.',
          );
        }
        final mg = MuscleGroup.values.firstWhereOrNull((m) => m.name == item);
        if (mg == null) {
          return AgentCommandResult(
            ok: false,
            command: 'add_custom_exercise',
            error: 'Invalid secondary muscle "$item".',
          );
        }
        if (mg != primaryMuscle && !secondaryMuscles.contains(mg)) {
          secondaryMuscles.add(mg);
        }
      }
    }

    final cleanNotes = notesRes.value != null
        ? AgentSafety.sanitizeText(notesRes.value, maxLength: 256)
        : '';

    final exercise = await _store.addCustomExercise(
      name: cleanName,
      primaryMuscle: primaryMuscle,
      secondaryMuscles: secondaryMuscles,
      equipment: equipment,
      instructions: cleanNotes.isNotEmpty ? [cleanNotes] : const [],
    );

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'add_custom_exercise',
      summary:
          'Added custom exercise "${exercise.name}" (${primaryMuscle.name} · ${equipment.name})',
      payload: {
        'exerciseId': exercise.id,
        'name': exercise.name,
        'primaryMuscle': primaryMuscle.name,
        'equipment': equipment.name,
      },
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'add_custom_exercise',
      auditId: auditId,
      data: {
        'exercise': exercise.toJson(),
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleDeleteWorkoutSession(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final idRes = _optString(args, 'sessionId');
    if (idRes.error != null) {
      return AgentCommandResult(
        ok: false,
        command: 'delete_workout_session',
        error: idRes.error,
      );
    }
    final sessionId = idRes.value;
    if (!AgentSafety.isValidId(sessionId)) {
      return AgentCommandResult(
        ok: false,
        command: 'delete_workout_session',
        error: 'Invalid sessionId "$sessionId".',
      );
    }
    final existing =
        _store.sessions.firstWhereOrNull((s) => s.id == sessionId);
    if (existing == null) {
      return AgentCommandResult(
        ok: false,
        command: 'delete_workout_session',
        error: 'Workout session "$sessionId" not found.',
      );
    }

    final deleted = await _store.deleteWorkoutSession(existing.id);
    if (!deleted) {
      return const AgentCommandResult(
        ok: false,
        command: 'delete_workout_session',
        error: 'Failed to delete workout session.',
      );
    }

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'delete_workout_session',
      summary: 'Deleted workout session "${existing.dayName}" (${existing.id})',
      payload: {'sessionId': existing.id},
      previousState: {'session': existing.toJson()},
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'delete_workout_session',
      auditId: auditId,
      data: {
        'deletedSessionId': existing.id,
        'deletedSession': existing.toJson(),
        'auditEntry': entry.toJson(),
      },
    );
  }

  // ==================== NUTRITION & SUPPLEMENTS ====================

  Map<String, dynamic> _buildSupplementsStatusPayload(String dateKey) {
    final items = _store.supplementReminders.map((r) {
      final taken = _store.isSupplementTaken(r.id, dateKey);
      final doseCount = _store.supplementDailyDoseCount(r.id, dateKey);
      final streak = _store.supplementStreak(r.id);
      return {
        ...r.toJson(),
        'isDueToday': r.isDueOnDate(dateKey),
        'takenOnDate': taken,
        'doseCountOnDate': doseCount,
        'streakDays': streak,
      };
    }).toList();
    return {
      'dateKey': dateKey,
      'reminders': items,
      'takenCount': items.where((i) => i['takenOnDate'] == true).length,
      'dueCount': items.where((i) => i['isDueToday'] == true).length,
    };
  }

  Map<String, dynamic> _buildCompactNutritionSnapshot({DateTime? now}) {
    final clock = now ?? DateTime.now();
    final todayKey = formatLocalDateKey(clock);
    final todaySummary = _store.dailyNutritionSummary(todayKey);
    final trajectory = _store.computeCalorieTrajectory(now: clock);
    final science = _store.computeScienceInsights(now: clock);
    return {
      'dateKey': todayKey,
      'today': {
        'totalCalories': todaySummary.totalCalories,
        'totalProteinGrams': todaySummary.totalProteinGrams,
        'totalCarbsGrams': todaySummary.totalCarbsGrams,
        'totalFatGrams': todaySummary.totalFatGrams,
        'entryCount': todaySummary.entries.length,
      },
      'coachTarget': {
        'targetCaloriesKcal': science.nutrition.targetCaloriesKcal,
        'proteinTargetGrams': science.nutrition.proteinTargetGrams,
        'carbsTargetGrams': science.nutrition.carbsTargetGrams,
        'fatTargetGrams': science.nutrition.fatTargetGrams,
        'usedAdaptiveTdee': science.nutrition.usedAdaptiveTdee,
      },
      'trajectory': {
        'formulaPriorTdeeKcal': trajectory.formulaPriorTdeeKcal,
        'learnedMaintenanceKcal': trajectory.learnedMaintenanceKcal,
        'effectiveMaintenanceKcal': trajectory.effectiveMaintenanceKcal,
        'reportingBiasKcal': trajectory.reportingBiasKcal,
        'reportingBiasSummary': trajectory.reportingBiasSummary,
        'isCalibrated': trajectory.isCalibrated,
        'confidence': double.parse(trajectory.confidence.toStringAsFixed(2)),
        'pairedLoggedDays': trajectory.pairedLoggedDays,
        'recentAvgIntakeKcal': trajectory.recentAvgIntakeKcal,
        'latestTrendWeightKg': trajectory.latestTrendWeightKg,
        'predictedWeeklyDeltaKg': trajectory.predictedWeeklyDeltaKg,
        'coachAdjustedTargetKcal': trajectory.coachAdjustedTargetKcal,
      },
      'supplements': _buildSupplementsStatusPayload(todayKey),
    };
  }

  AgentCommandResult _handleGetNutritionSummary(Map<String, dynamic> args) {
    final dateRes = _optString(args, 'dateKey');
    final daysRes = _optInt(args, 'days');
    final err = dateRes.error ?? daysRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'get_nutrition_summary',
        error: err,
      );
    }

    final now = DateTime.now();
    final dateKey = (dateRes.value != null && dateRes.value!.trim().isNotEmpty)
        ? dateRes.value!.trim()
        : formatLocalDateKey(now);
    final anchorDate = parseLocalDateKey(dateKey);
    if (anchorDate == null) {
      return AgentCommandResult(
        ok: false,
        command: 'get_nutrition_summary',
        error: 'Parameter "dateKey" must be a valid YYYY-MM-DD date.',
      );
    }

    final days = daysRes.value ?? 7;
    if (days < 1 || days > 30) {
      return const AgentCommandResult(
        ok: false,
        command: 'get_nutrition_summary',
        error: 'Parameter "days" must be between 1 and 30.',
      );
    }

    final todaySummary = _store.dailyNutritionSummary(dateKey);
    final dailyHistory = <Map<String, dynamic>>[];
    for (int i = days - 1; i >= 0; i--) {
      final dk = formatLocalDateKey(addCalendarDays(anchorDate, -i));
      final sum = _store.dailyNutritionSummary(dk);
      dailyHistory.add(sum.toJson());
    }

    final trajectory = _store.computeCalorieTrajectory(now: now);
    final science = _store.computeScienceInsights(now: now);

    return AgentCommandResult(
      ok: true,
      command: 'get_nutrition_summary',
      data: {
        'dateKey': dateKey,
        'days': days,
        'today': todaySummary.toJson(),
        'dailyHistory': dailyHistory,
        'coachTargets': science.nutrition.toJson(),
        'trajectory': trajectory.toJson(),
        'customFoodCount': _store.customFoods.length,
        'supplements': _buildSupplementsStatusPayload(dateKey),
      },
    );
  }

  Future<AgentCommandResult> _handleLogFoodEntry(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final nameRes = _optString(args, 'name');
    final dateRes = _optString(args, 'dateKey');
    final slotRes = _optString(args, 'mealSlot');
    final servingLabelRes = _optString(args, 'servingLabel');
    final foodIdRes = _optString(args, 'foodId');
    final servingsRes = _optDouble(args, 'servings');
    final calRes = _optDouble(args, 'calories');
    final protRes = _optDouble(args, 'proteinGrams');
    final carbsRes = _optDouble(args, 'carbsGrams');
    final fatRes = _optDouble(args, 'fatGrams');
    final err = nameRes.error ??
        dateRes.error ??
        slotRes.error ??
        servingLabelRes.error ??
        foodIdRes.error ??
        servingsRes.error ??
        calRes.error ??
        protRes.error ??
        carbsRes.error ??
        fatRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'log_food_entry',
        error: err,
      );
    }

    final rawSaveToLib = args['saveToLibrary'];
    if (rawSaveToLib != null && rawSaveToLib is! bool) {
      return const AgentCommandResult(
        ok: false,
        command: 'log_food_entry',
        error: 'Parameter "saveToLibrary" must be a boolean.',
      );
    }
    if (foodIdRes.value != null && !AgentSafety.isValidId(foodIdRes.value)) {
      return const AgentCommandResult(
        ok: false,
        command: 'log_food_entry',
        error: 'Parameter "foodId" must be a valid ID.',
      );
    }

    final cleanName = AgentSafety.sanitizeText(nameRes.value, maxLength: 120);
    if (cleanName.isEmpty) {
      return const AgentCommandResult(
        ok: false,
        command: 'log_food_entry',
        error: 'Parameter "name" is required.',
      );
    }
    if (calRes.value == null || calRes.value! < 0 || calRes.value! > 15000) {
      return const AgentCommandResult(
        ok: false,
        command: 'log_food_entry',
        error: 'Parameter "calories" must be a finite number between 0 and 15000.',
      );
    }
    if (dateRes.value != null && !isValidDateKey(dateRes.value)) {
      return const AgentCommandResult(
        ok: false,
        command: 'log_food_entry',
        error: 'Parameter "dateKey" must be a valid YYYY-MM-DD date.',
      );
    }

    final servings = (servingsRes.value ?? 1.0).clamp(0.05, 50.0);
    final servingLabel = AgentSafety.sanitizeText(
      servingLabelRes.value,
      fallback: '1 serving',
      maxLength: 64,
    );
    final mealSlot = MealSlot.fromName(slotRes.value);
    final calories = calRes.value!;
    final protein = (protRes.value ?? 0.0).clamp(0.0, 1500.0);
    final carbs = (carbsRes.value ?? 0.0).clamp(0.0, 1500.0);
    final fat = (fatRes.value ?? 0.0).clamp(0.0, 1500.0);
    final saveToLibrary = rawSaveToLib == true;

    String? savedFoodId = foodIdRes.value;
    FoodItem? previousCustomFood;
    FoodItem? savedCustomFood;
    if (saveToLibrary) {
      final targetId =
          savedFoodId ?? 'cf_${_uuid.v4().replaceAll('-', '').substring(0, 12)}';
      previousCustomFood =
          _store.customFoods.firstWhereOrNull((f) => f.id == targetId);
      savedCustomFood = await _store.saveCustomFood(
        FoodItem(
          id: targetId,
          name: cleanName,
          servingLabel: servingLabel,
          servingGrams: 100.0,
          calories: double.parse((calories / servings).toStringAsFixed(1)),
          proteinGrams: double.parse((protein / servings).toStringAsFixed(1)),
          carbsGrams: double.parse((carbs / servings).toStringAsFixed(1)),
          fatGrams: double.parse((fat / servings).toStringAsFixed(1)),
          category: 'Custom',
          isCustom: true,
        ),
      );
      savedFoodId = savedCustomFood.id;
    }

    final logged = await _store.logFoodEntry(
      dateKey: dateRes.value,
      mealSlot: mealSlot,
      foodId: savedFoodId,
      name: cleanName,
      servings: servings,
      servingLabel: servingLabel,
      calories: calories,
      proteinGrams: protein,
      carbsGrams: carbs,
      fatGrams: fat,
      source: 'agent',
    );

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'log_food_entry',
      summary:
          'Logged "$cleanName" (${logged.calories.round()} kcal · ${mealSlot.label})',
      payload: logged.toJson(),
      previousState: {
        'entryId': logged.id,
        if (savedCustomFood != null) 'savedCustomFoodId': savedCustomFood.id,
        if (previousCustomFood != null)
          'previousCustomFood': previousCustomFood.toJson(),
      },
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'log_food_entry',
      auditId: auditId,
      data: {
        'entry': logged.toJson(),
        if (savedCustomFood != null) 'savedCustomFood': savedCustomFood.toJson(),
        if (previousCustomFood != null)
          'previousCustomFood': previousCustomFood.toJson(),
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleDeleteFoodEntry(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final idRes = _optString(args, 'entryId');
    if (idRes.error != null || !AgentSafety.isValidId(idRes.value)) {
      return AgentCommandResult(
        ok: false,
        command: 'delete_food_entry',
        error: idRes.error ?? 'Parameter "entryId" must be a valid ID.',
      );
    }
    final removed = await _store.deleteFoodEntry(idRes.value!);
    if (removed == null) {
      return AgentCommandResult(
        ok: false,
        command: 'delete_food_entry',
        error: 'Food log entry "${idRes.value}" not found.',
      );
    }

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'delete_food_entry',
      summary: 'Deleted food log "${removed.name}" (${removed.calories.round()} kcal)',
      payload: {'entryId': removed.id},
      previousState: {'entry': removed.toJson()},
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'delete_food_entry',
      auditId: auditId,
      data: {
        'deletedEntryId': removed.id,
        'deletedEntry': removed.toJson(),
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleSaveCustomFood(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final idRes = _optString(args, 'id');
    final nameRes = _optString(args, 'name');
    final brandRes = _optString(args, 'brand');
    final barcodeRes = _optString(args, 'barcode');
    final servingLabelRes = _optString(args, 'servingLabel');
    final categoryRes = _optString(args, 'category');
    final gramsRes = _optDouble(args, 'servingGrams');
    final calRes = _optDouble(args, 'calories');
    final protRes = _optDouble(args, 'proteinGrams');
    final carbsRes = _optDouble(args, 'carbsGrams');
    final fatRes = _optDouble(args, 'fatGrams');
    final err = idRes.error ??
        nameRes.error ??
        brandRes.error ??
        barcodeRes.error ??
        servingLabelRes.error ??
        categoryRes.error ??
        gramsRes.error ??
        calRes.error ??
        protRes.error ??
        carbsRes.error ??
        fatRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'save_custom_food',
        error: err,
      );
    }

    if (idRes.value != null && !AgentSafety.isValidId(idRes.value)) {
      return const AgentCommandResult(
        ok: false,
        command: 'save_custom_food',
        error: 'Parameter "id" must be a valid ID.',
      );
    }
    if (barcodeRes.value != null &&
        !RegExp(r'^\d{8,14}$').hasMatch(barcodeRes.value!.trim())) {
      return const AgentCommandResult(
        ok: false,
        command: 'save_custom_food',
        error: 'Parameter "barcode" must be an 8..14 digit numeric string.',
      );
    }

    final cleanName = AgentSafety.sanitizeText(nameRes.value, maxLength: 120);
    if (cleanName.isEmpty) {
      return const AgentCommandResult(
        ok: false,
        command: 'save_custom_food',
        error: 'Parameter "name" is required.',
      );
    }
    if (calRes.value == null || calRes.value! < 0 || calRes.value! > 10000) {
      return const AgentCommandResult(
        ok: false,
        command: 'save_custom_food',
        error: 'Parameter "calories" must be between 0 and 10000.',
      );
    }
    final rawAliases = args['aliases'];
    final aliases = rawAliases is List
        ? rawAliases
            .whereType<String>()
            .map((a) => AgentSafety.sanitizeText(a, maxLength: 80))
            .where((a) => a.isNotEmpty)
            .take(12)
            .toList()
        : const <String>[];

    final foodId =
        idRes.value ?? 'cf_${_uuid.v4().replaceAll('-', '').substring(0, 12)}';
    final previous =
        _store.customFoods.firstWhereOrNull((f) => f.id == foodId);

    final saved = await _store.saveCustomFood(
      FoodItem(
        id: foodId,
        name: cleanName,
        brand: brandRes.value,
        barcode: barcodeRes.value?.trim(),
        servingLabel: AgentSafety.sanitizeText(
          servingLabelRes.value,
          fallback: '1 serving',
          maxLength: 64,
        ),
        servingGrams: (gramsRes.value ?? 100.0).clamp(1.0, 5000.0),
        calories: calRes.value!,
        proteinGrams: (protRes.value ?? 0.0).clamp(0.0, 1000.0),
        carbsGrams: (carbsRes.value ?? 0.0).clamp(0.0, 1000.0),
        fatGrams: (fatRes.value ?? 0.0).clamp(0.0, 1000.0),
        category: AgentSafety.sanitizeText(
          categoryRes.value,
          fallback: 'Custom',
          maxLength: 48,
        ),
        isCustom: true,
        aliases: aliases,
      ),
    );

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'save_custom_food',
      summary:
          'Saved custom food "${saved.name}" (${saved.calories.round()} kcal / ${saved.servingLabel})',
      payload: saved.toJson(),
      previousState: {
        'foodId': saved.id,
        'previousFood': previous?.toJson(),
      },
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'save_custom_food',
      auditId: auditId,
      data: {
        'food': saved.toJson(),
        'wasUpdate': previous != null,
        if (previous != null) 'previousFood': previous.toJson(),
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleLogSupplement(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final idRes = _optString(args, 'supplementId');
    final dateRes = _optString(args, 'dateKey');
    final slotRes = _optString(args, 'slotKey');
    final err = idRes.error ?? dateRes.error ?? slotRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'log_supplement',
        error: err,
      );
    }

    final rawTaken = args['taken'];
    if (rawTaken != null && rawTaken is! bool) {
      return const AgentCommandResult(
        ok: false,
        command: 'log_supplement',
        error: 'Parameter "taken" must be a boolean.',
      );
    }

    final suppId = (idRes.value != null && idRes.value!.trim().isNotEmpty)
        ? idRes.value!.trim()
        : SupplementReminder.defaultCreatineId;
    if (!AgentSafety.isValidId(suppId)) {
      return AgentCommandResult(
        ok: false,
        command: 'log_supplement',
        error: 'Invalid supplementId "$suppId".',
      );
    }
    final dateKey = (dateRes.value != null && dateRes.value!.trim().isNotEmpty)
        ? dateRes.value!.trim()
        : formatLocalDateKey(DateTime.now());
    if (!isValidDateKey(dateKey)) {
      return const AgentCommandResult(
        ok: false,
        command: 'log_supplement',
        error: 'Parameter "dateKey" must be a valid YYYY-MM-DD date.',
      );
    }
    final cleanSlotKey = slotRes.value?.trim();
    if (cleanSlotKey != null && cleanSlotKey.isNotEmpty) {
      if (!isValidHourlySlotKey(cleanSlotKey) ||
          !cleanSlotKey.startsWith(dateKey)) {
        return const AgentCommandResult(
          ok: false,
          command: 'log_supplement',
          error:
              'Parameter "slotKey" must be a valid YYYY-MM-DD-HH slot matching dateKey.',
        );
      }
    }

    final taken = rawTaken is bool ? rawTaken : true;
    final previousLogs = _store.supplementLogs.map((l) => l.toJson()).toList();

    await _store.setSupplementTaken(
      suppId,
      dateKey,
      taken,
      source: 'agent',
      slotKey: cleanSlotKey,
    );

    final reminder =
        _store.supplementReminders.firstWhereOrNull((r) => r.id == suppId);
    final label = reminder?.name ?? suppId;
    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'log_supplement',
      summary: '${taken ? 'Marked' : 'Unmarked'} $label taken for $dateKey',
      payload: {
        'supplementId': suppId,
        'dateKey': dateKey,
        'taken': taken,
        if (cleanSlotKey != null && cleanSlotKey.isNotEmpty)
          'slotKey': cleanSlotKey,
      },
      previousState: {'supplementLogs': previousLogs},
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'log_supplement',
      auditId: auditId,
      data: {
        'supplementId': suppId,
        'dateKey': dateKey,
        'taken': _store.isSupplementTaken(suppId, dateKey),
        'streakDays': _store.supplementStreak(suppId),
        'auditEntry': entry.toJson(),
      },
    );
  }

  static const Set<String> _validScheduleNames = {
    'daily',
    'hourly',
    'every_n_days',
    'everyndays',
    'weekly',
  };

  Future<AgentCommandResult> _handleUpdateSupplementReminder(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final idRes = _optString(args, 'id');
    final nameRes = _optString(args, 'name');
    final doseRes = _optString(args, 'doseLabel');
    final notesRes = _optString(args, 'notes');
    final scheduleRes = _optString(args, 'scheduleType');
    final anchorRes = _optString(args, 'anchorDateKey');
    final hourRes = _optInt(args, 'reminderHour');
    final minRes = _optInt(args, 'reminderMinute');
    final intervalHoursRes = _optInt(args, 'intervalHours');
    final intervalDaysRes = _optInt(args, 'intervalDays');
    final err = idRes.error ??
        nameRes.error ??
        doseRes.error ??
        notesRes.error ??
        scheduleRes.error ??
        anchorRes.error ??
        hourRes.error ??
        minRes.error ??
        intervalHoursRes.error ??
        intervalDaysRes.error;
    if (err != null) {
      return AgentCommandResult(
        ok: false,
        command: 'update_supplement_reminder',
        error: err,
      );
    }

    if (args['enabled'] != null && args['enabled'] is! bool) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_supplement_reminder',
        error: 'Parameter "enabled" must be a boolean.',
      );
    }
    if (idRes.value != null && !AgentSafety.isValidId(idRes.value)) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_supplement_reminder',
        error: 'Parameter "id" must be a valid supplement ID.',
      );
    }
    if (scheduleRes.value != null &&
        !_validScheduleNames.contains(scheduleRes.value!.trim().toLowerCase())) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_supplement_reminder',
        error:
            'Parameter "scheduleType" must be one of: daily, hourly, every_n_days, weekly.',
      );
    }
    if (anchorRes.value != null && !isValidDateKey(anchorRes.value)) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_supplement_reminder',
        error: 'Parameter "anchorDateKey" must be a valid YYYY-MM-DD date.',
      );
    }

    final existingId =
        idRes.value ?? 'supp_${_uuid.v4().replaceAll('-', '').substring(0, 10)}';
    final existing =
        _store.supplementReminders.firstWhereOrNull((r) => r.id == existingId);
    if (existing == null &&
        _store.supplementReminders.length >=
            AppStateSnapshot.maxImportedSupplementReminders) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_supplement_reminder',
        error:
            'Maximum supplement reminder limit (${AppStateSnapshot.maxImportedSupplementReminders}) reached.',
      );
    }

    final name = AgentSafety.sanitizeText(
      nameRes.value ?? existing?.name,
      maxLength: 80,
    );
    if (name.isEmpty) {
      return const AgentCommandResult(
        ok: false,
        command: 'update_supplement_reminder',
        error: 'Parameter "name" is required for a new supplement reminder.',
      );
    }

    List<int>? parsedWeekdays;
    if (args['weekdays'] is List) {
      parsedWeekdays = (args['weekdays'] as List)
          .whereType<num>()
          .where((n) => n.isFinite)
          .map((n) => n.toInt())
          .where((d) => d >= 1 && d <= 7)
          .toList();
    }

    final previousReminders =
        _store.supplementReminders.map((r) => r.toJson()).toList();
    final updated = SupplementReminder(
      id: existingId,
      name: name,
      doseLabel: AgentSafety.sanitizeText(
        doseRes.value ?? existing?.doseLabel,
        fallback: '1 serving',
        maxLength: 48,
      ),
      reminderHour:
          (hourRes.value ?? existing?.reminderHour ?? 20).clamp(0, 23),
      reminderMinute:
          (minRes.value ?? existing?.reminderMinute ?? 0).clamp(0, 59),
      enabled: args['enabled'] is bool
          ? args['enabled'] as bool
          : (existing?.enabled ?? true),
      notes: notesRes.value ?? existing?.notes,
      scheduleType: scheduleRes.value != null
          ? SupplementScheduleType.fromName(scheduleRes.value)
          : (existing?.scheduleType ?? SupplementScheduleType.daily),
      intervalHours:
          (intervalHoursRes.value ?? existing?.intervalHours ?? 4).clamp(1, 12),
      intervalDays:
          (intervalDaysRes.value ?? existing?.intervalDays ?? 2).clamp(2, 30),
      weekdays: parsedWeekdays ?? existing?.weekdays ?? const [1, 3, 5],
      anchorDateKey: anchorRes.value?.trim() ??
          (existing != null && isValidDateKey(existing.anchorDateKey)
              ? existing.anchorDateKey
              : formatLocalDateKey(DateTime.now())),
    );

    final saved = await _store.upsertSupplementReminder(updated);

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'update_supplement_reminder',
      summary:
          '${existing != null ? 'Updated' : 'Added'} supplement "${saved.name}" (${saved.doseLabel} · ${saved.scheduleSummary})',
      payload: saved.toJson(),
      previousState: {'supplementReminders': previousReminders},
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'update_supplement_reminder',
      auditId: auditId,
      data: {
        'reminder': saved.toJson(),
        'auditEntry': entry.toJson(),
      },
    );
  }

  Future<AgentCommandResult> _handleDeleteSupplementReminder(
    Map<String, dynamic> args, {
    required String actor,
  }) async {
    final idRes = _optString(args, 'id');
    if (idRes.error != null || !AgentSafety.isValidId(idRes.value)) {
      return AgentCommandResult(
        ok: false,
        command: 'delete_supplement_reminder',
        error: idRes.error ?? 'Parameter "id" must be a valid supplement ID.',
      );
    }

    final previousReminders =
        _store.supplementReminders.map((r) => r.toJson()).toList();
    final removed = await _store.deleteSupplementReminder(idRes.value!);
    if (removed == null) {
      return AgentCommandResult(
        ok: false,
        command: 'delete_supplement_reminder',
        error: 'Supplement reminder "${idRes.value}" not found.',
      );
    }

    final auditId = 'audit_${_uuid.v4().substring(0, 8)}';
    final entry = AgentAuditEntry(
      id: auditId,
      timestamp: DateTime.now(),
      actor: actor,
      action: 'delete_supplement_reminder',
      summary: 'Deleted supplement reminder "${removed.name}"',
      payload: {'id': removed.id},
      previousState: {'supplementReminders': previousReminders},
      status: AgentAuditStatus.applied,
    );
    await _store.appendAuditEntry(entry);

    return AgentCommandResult(
      ok: true,
      command: 'delete_supplement_reminder',
      auditId: auditId,
      data: {
        'deletedId': removed.id,
        'deletedReminder': removed.toJson(),
        'auditEntry': entry.toJson(),
      },
    );
  }
}

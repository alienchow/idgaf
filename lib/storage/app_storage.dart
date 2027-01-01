import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../agent/agent_safety.dart';
import '../data/exercise_catalog.dart';
import '../engine/plate_loader_engine.dart';
import '../models/models.dart';

enum WeightUnit {
  kg('kg'),
  lb('lb');

  const WeightUnit(this.label);
  final String label;

  static WeightUnit fromName(String? value) {
    return WeightUnit.values.firstWhere(
      (e) => e.name == value,
      orElse: () => WeightUnit.kg,
    );
  }
}

enum AppThemeMode {
  light('Light'),
  dark('Dark'),
  system('System');

  const AppThemeMode(this.label);
  final String label;

  static AppThemeMode fromName(String? value) {
    return AppThemeMode.values.firstWhere(
      (e) => e.name == value,
      orElse: () => AppThemeMode.light,
    );
  }
}

/// Serializable root snapshot of all user data persisted on-device.
@immutable
class AppStateSnapshot {
  const AppStateSnapshot({
    this.schemaVersion = currentSchemaVersion,
    required this.customExercises,
    required this.routines,
    required this.activeRoutineId,
    required this.sessions,
    required this.bodyMetrics,
    required this.aggressiveness,
    required this.agentOverrides,
    required this.agentAuditLog,
    this.activeSession,
    this.weightUnit = WeightUnit.kg,
    this.themeMode = AppThemeMode.light,
    this.trainingPhase = 'Cut Phase',
    this.userProfile = const UserProfile(),
    this.aiRecommendationsEnabled = true,
    this.subgroupBiases = const {},
    this.ignoredSubgroups = const {},
    this.maxSetsPerDay,
    this.maxSessionMinutes,
    this.dismissedSubgroupSuggestionKeys = const {},
    this.foodLogs = const [],
    this.customFoods = const [],
    this.supplementReminders,
    this.supplementLogs = const [],
    this.exerciseBaseWeightsKg = const {},
  });

  static const int currentSchemaVersion = 2;
  static const int maxImportBytes = 5 * 1024 * 1024; // 5 MiB guard

  final int schemaVersion;
  final List<Exercise> customExercises;
  final List<Routine> routines;
  final String activeRoutineId;
  final List<WorkoutSession> sessions;
  final List<BodyMetricEntry> bodyMetrics;
  final ProgressionAggressiveness aggressiveness;
  final Map<String, AgentRecommendationOverride> agentOverrides;
  final List<AgentAuditEntry> agentAuditLog;
  final WorkoutSession? activeSession;
  final WeightUnit weightUnit;
  final AppThemeMode themeMode;
  final String trainingPhase;
  final UserProfile userProfile;
  final bool aiRecommendationsEnabled;
  final Map<String, double> subgroupBiases;
  final Set<String> ignoredSubgroups;
  final int? maxSetsPerDay;
  final int? maxSessionMinutes;
  final Set<String> dismissedSubgroupSuggestionKeys;
  final List<FoodLogEntry> foodLogs;
  final List<FoodItem> customFoods;
  final List<SupplementReminder>? supplementReminders;
  final List<SupplementLogEntry> supplementLogs;
  final Map<String, double> exerciseBaseWeightsKg;

  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        'customExercises': customExercises.map((e) => e.toJson()).toList(),
        'routines': routines.map((r) => r.toJson()).toList(),
        'activeRoutineId': activeRoutineId,
        'sessions': sessions.map((s) => s.toJson()).toList(),
        'bodyMetrics': bodyMetrics.map((m) => m.toJson()).toList(),
        'aggressiveness': aggressiveness.name,
        'agentOverrides':
            agentOverrides.map((k, v) => MapEntry(k, v.toJson())),
        'agentAuditLog': agentAuditLog.map((a) => a.toJson()).toList(),
        'activeSession': activeSession?.toJson(),
        'weightUnit': weightUnit.name,
        'themeMode': themeMode.name,
        'trainingPhase': trainingPhase,
        'userProfile': userProfile.toJson(),
        'aiRecommendationsEnabled': aiRecommendationsEnabled,
        'subgroupBiases': subgroupBiases,
        'ignoredSubgroups': ignoredSubgroups.toList()..sort(),
        if (maxSetsPerDay != null) 'maxSetsPerDay': maxSetsPerDay,
        if (maxSessionMinutes != null) 'maxSessionMinutes': maxSessionMinutes,
        'dismissedSubgroupSuggestionKeys':
            dismissedSubgroupSuggestionKeys.toList(),
        'foodLogs': foodLogs.map((e) => e.toJson()).toList(),
        'customFoods': customFoods.map((f) => f.toJson()).toList(),
        if (supplementReminders != null)
          'supplementReminders':
              supplementReminders!.map((r) => r.toJson()).toList(),
        'supplementLogs': supplementLogs.map((l) => l.toJson()).toList(),
        'exerciseBaseWeightsKg': exerciseBaseWeightsKg,
      };

  static const int maxAuditLogEntries = 250;
  static const int maxImportedSessions = 2000;
  static const int maxImportedBodyMetrics = 2000;
  static const int maxImportedRoutines = 200;
  static const int maxImportedCustomExercises = 500;
  static const int maxImportedOverrides = 250;
  static const int maxDismissedSubgroupSuggestionKeys = 500;
  static const int maxImportedFoodLogs = 5000;
  static const int maxImportedCustomFoods = 1000;
  static const int maxImportedSupplementReminders = 50;
  static const int maxImportedSupplementLogs = 2000;
  static const int maxImportedExerciseBaseWeights = 500;

  static AppStateSnapshot? tryFromJson(Map<String, dynamic> json) {
    try {
      final rawVersion = json['schemaVersion'];
      final schemaVersion = rawVersion is num && rawVersion.isFinite
          ? rawVersion.toInt()
          : currentSchemaVersion;
      if (schemaVersion < 1 || schemaVersion > currentSchemaVersion) {
        return null;
      }

      final routines = (json['routines'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(Routine.fromJson)
          .where((r) => AgentSafety.isValidId(r.id))
          .take(maxImportedRoutines)
          .map(
            (r) => r.copyWith(
              name: AgentSafety.sanitizeText(r.name, fallback: 'Routine'),
              description: AgentSafety.sanitizeText(r.description),
            ),
          )
          .toList();
      if (routines.isEmpty) return null;

      final overridesRaw = json['agentOverrides'];
      final overrides = <String, AgentRecommendationOverride>{};
      if (overridesRaw is Map<String, dynamic>) {
        for (final entry in overridesRaw.entries) {
          if (overrides.length >= maxImportedOverrides) break;
          if (!AgentSafety.isValidId(entry.key)) continue;
          if (entry.value is Map<String, dynamic>) {
            final parsed = AgentRecommendationOverride.fromJson(
              entry.value as Map<String, dynamic>,
            );
            if (parsed.exerciseId == entry.key &&
                AgentSafety.isValidId(parsed.exerciseId)) {
              overrides[entry.key] = parsed;
            }
          }
        }
      }

      final customExercises = (json['customExercises'] as List<dynamic>? ??
              const [])
          .whereType<Map<String, dynamic>>()
          .map(Exercise.fromJson)
          .where(
            (e) =>
                AgentSafety.isValidId(e.id) &&
                !ExerciseCatalog.byId.containsKey(e.id),
          )
          .take(maxImportedCustomExercises)
          .map(
            (e) => e.copyWith(
              name: AgentSafety.sanitizeText(e.name, fallback: 'Custom Exercise'),
              isCustom: true,
            ),
          )
          .toList();

      final auditLog = (json['agentAuditLog'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AgentAuditEntry.fromJson)
          .where((a) => AgentSafety.isValidId(a.id))
          .take(maxAuditLogEntries)
          .toList();

      final rawActiveRoutineId = json['activeRoutineId'] as String?;
      final safeActiveRoutineId =
          (rawActiveRoutineId != null && AgentSafety.isValidId(rawActiveRoutineId))
              ? rawActiveRoutineId
              : routines.first.id;

      final parsedSessions = (json['sessions'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(WorkoutSession.fromJson)
          .where((s) => AgentSafety.isValidId(s.id))
          .map(
            (s) => s.copyWith(
              dayName: AgentSafety.sanitizeText(s.dayName, fallback: 'Workout'),
            ),
          )
          .toList()
        ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
      final sessions = parsedSessions.length > maxImportedSessions
          ? parsedSessions.sublist(parsedSessions.length - maxImportedSessions)
          : parsedSessions;

      final parsedMetrics = (json['bodyMetrics'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(BodyMetricEntry.fromJson)
          .where((m) => AgentSafety.isValidId(m.id))
          .toList()
        ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
      final bodyMetrics = parsedMetrics.length > maxImportedBodyMetrics
          ? parsedMetrics.sublist(parsedMetrics.length - maxImportedBodyMetrics)
          : parsedMetrics;

      final rawBiases = json['subgroupBiases'];
      final validSubgroupNames = MuscleSubgroup.values.map((s) => s.name).toSet();
      final subgroupBiases = <String, double>{};
      if (rawBiases is Map<String, dynamic>) {
        for (final entry in rawBiases.entries) {
          if (!validSubgroupNames.contains(entry.key)) continue;
          final rawVal = entry.value;
          if (rawVal is num && rawVal.isFinite) {
            final clamped =
                double.parse(rawVal.toDouble().clamp(0.50, 1.50).toStringAsFixed(2));
            if ((clamped - 1.0).abs() >= 0.005) {
              subgroupBiases[entry.key] = clamped;
            }
          }
        }
      }

      final rawIgnoredSubgroups = json['ignoredSubgroups'];
      final ignoredSubgroups = <String>{};
      if (rawIgnoredSubgroups is List) {
        for (final rawName in rawIgnoredSubgroups) {
          if (rawName is String && validSubgroupNames.contains(rawName)) {
            ignoredSubgroups.add(rawName);
          }
        }
      }

      final rawMaxSets = json['maxSetsPerDay'];
      final int? maxSetsPerDay =
          rawMaxSets is num && rawMaxSets.isFinite
              ? rawMaxSets.toInt().clamp(6, 40)
              : null;

      final rawMaxMinutes = json['maxSessionMinutes'];
      final int? maxSessionMinutes =
          rawMaxMinutes is num && rawMaxMinutes.isFinite
              ? rawMaxMinutes.toInt().clamp(20, 180)
              : null;

      final rawDismissedSubgroupKeys = json['dismissedSubgroupSuggestionKeys'];
      final dismissedSubgroupSuggestionKeys = <String>{};
      if (rawDismissedSubgroupKeys is List) {
        for (final rawKey in rawDismissedSubgroupKeys) {
          if (dismissedSubgroupSuggestionKeys.length >=
              maxDismissedSubgroupSuggestionKeys) {
            break;
          }
          if (rawKey is String) {
            final clean = rawKey.trim();
            if (clean.isNotEmpty &&
                clean.length <= 320 &&
                !clean.contains(RegExp(r'[\x00-\x1F\x7F]'))) {
              dismissedSubgroupSuggestionKeys.add(clean);
            }
          }
        }
      }

      final parsedFoodLogs = (json['foodLogs'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(FoodLogEntry.fromJson)
          .where((e) => AgentSafety.isValidId(e.id))
          .toList()
        ..sort((a, b) => a.loggedAt.compareTo(b.loggedAt));
      final foodLogs = parsedFoodLogs.length > maxImportedFoodLogs
          ? parsedFoodLogs.sublist(parsedFoodLogs.length - maxImportedFoodLogs)
          : parsedFoodLogs;

      final customFoods = (json['customFoods'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(FoodItem.fromJson)
          .where((f) => AgentSafety.isValidId(f.id))
          .take(maxImportedCustomFoods)
          .map((f) => f.copyWith(isCustom: true))
          .toList();

      List<SupplementReminder>? supplementReminders;
      if (json.containsKey('supplementReminders') &&
          json['supplementReminders'] is List) {
        final seenIds = <String>{};
        supplementReminders = (json['supplementReminders'] as List<dynamic>)
            .whereType<Map<String, dynamic>>()
            .map(SupplementReminder.fromJson)
            .where((r) => AgentSafety.isValidId(r.id) && seenIds.add(r.id))
            .take(maxImportedSupplementReminders)
            .toList();
      }

      final parsedSuppLogs =
          (json['supplementLogs'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(SupplementLogEntry.fromJson)
              .where((l) => AgentSafety.isValidId(l.supplementId))
              .toList()
            ..sort((a, b) => a.takenAt.compareTo(b.takenAt));
      final supplementLogs = parsedSuppLogs.length > maxImportedSupplementLogs
          ? parsedSuppLogs
              .sublist(parsedSuppLogs.length - maxImportedSupplementLogs)
          : parsedSuppLogs;

      final rawBaseWeights = json['exerciseBaseWeightsKg'];
      final exerciseBaseWeightsKg = <String, double>{};
      if (rawBaseWeights is Map) {
        for (final entry in rawBaseWeights.entries) {
          if (exerciseBaseWeightsKg.length >= maxImportedExerciseBaseWeights) {
            break;
          }
          final rawKey = entry.key;
          if (rawKey is! String || !AgentSafety.isValidId(rawKey)) continue;
          final rawVal = entry.value;
          if (rawVal is num && rawVal.isFinite) {
            exerciseBaseWeightsKg[rawKey] =
                PlateLoaderEngine.sanitizeBaseWeightKg(rawVal.toDouble());
          }
        }
      }

      return AppStateSnapshot(
        schemaVersion: schemaVersion,
        customExercises: customExercises,
        routines: routines,
        activeRoutineId: safeActiveRoutineId,
        sessions: sessions,
        bodyMetrics: bodyMetrics,
        aggressiveness: ProgressionAggressiveness.fromName(
          json['aggressiveness'] as String?,
        ),
        agentOverrides: overrides,
        agentAuditLog: auditLog,
        activeSession: json['activeSession'] is Map<String, dynamic>
            ? WorkoutSession.fromJson(
                json['activeSession'] as Map<String, dynamic>,
              )
            : null,
        weightUnit: WeightUnit.fromName(json['weightUnit'] as String?),
        themeMode: AppThemeMode.fromName(json['themeMode'] as String?),
        trainingPhase: AgentSafety.sanitizeText(
          json['trainingPhase'] as String?,
          fallback: 'Cut Phase',
        ),
        userProfile: json['userProfile'] is Map<String, dynamic>
            ? UserProfile.fromJson(json['userProfile'] as Map<String, dynamic>)
            : const UserProfile(),
        aiRecommendationsEnabled: json['aiRecommendationsEnabled'] != false,
        subgroupBiases: subgroupBiases,
        ignoredSubgroups: ignoredSubgroups,
        maxSetsPerDay: maxSetsPerDay,
        maxSessionMinutes: maxSessionMinutes,
        dismissedSubgroupSuggestionKeys: dismissedSubgroupSuggestionKeys,
        foodLogs: foodLogs,
        customFoods: customFoods,
        supplementReminders: supplementReminders,
        supplementLogs: supplementLogs,
        exerciseBaseWeightsKg: exerciseBaseWeightsKg,
      );
    } catch (_) {
      return null;
    }
  }

  static AppStateSnapshot? tryDecode(String rawJson) {
    if (rawJson.isEmpty || rawJson.length > maxImportBytes) return null;
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return null;
      return tryFromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  String encode() => jsonEncode(toJson());
}

abstract class AppStorage {
  Future<AppStateSnapshot?> load();
  Future<bool> hasPersistedData();
  Future<void> save(AppStateSnapshot snapshot);
  Future<void> clear();
}

/// On-device storage backed by `shared_preferences` (Android + Web).
class SharedPreferencesStorage implements AppStorage {
  SharedPreferencesStorage({this.storageKey = defaultStorageKey});

  static const String defaultStorageKey = 'ironiq_app_state_v1';
  final String storageKey;

  @override
  Future<bool> hasPersistedData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      return raw != null && raw.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<AppStateSnapshot?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) return null;
      return AppStateSnapshot.tryDecode(raw);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(AppStateSnapshot snapshot) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, snapshot.encode());
  }

  @override
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(storageKey);
  }
}

/// Fast in-memory storage implementation for unit, integration, and chaos tests.
class InMemoryStorage implements AppStorage {
  InMemoryStorage({String? initialRaw}) : _raw = initialRaw;

  String? _raw;
  int saveCount = 0;

  String? get rawPayload => _raw;

  @override
  Future<bool> hasPersistedData() async => _raw != null && _raw!.isNotEmpty;

  @override
  Future<AppStateSnapshot?> load() async {
    if (_raw == null) return null;
    return AppStateSnapshot.tryDecode(_raw!);
  }

  @override
  Future<void> save(AppStateSnapshot snapshot) async {
    _raw = snapshot.encode();
    saveCount++;
  }

  @override
  Future<void> clear() async {
    _raw = null;
  }
}

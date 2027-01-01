import 'dart:async';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../agent/agent_controller.dart';
import '../agent/agent_safety.dart';
import '../data/exercise_catalog.dart';
import '../data/food_catalog.dart';
import '../data/preset_templates.dart';
import '../data/seed_data.dart';
import '../engine/body_metrics_analyzer.dart';
import '../engine/calorie_trajectory_engine.dart';
import '../engine/fuzzy_search.dart';
import '../engine/hypertrophy_science_engine.dart';
import '../engine/injury_load_engine.dart';
import '../engine/physique_goal_engine.dart';
import '../engine/plate_loader_engine.dart';
import '../engine/progression_engine.dart';
import '../engine/qr_equipment_parser.dart';
import '../engine/routine_evolution_engine.dart';
import '../models/models.dart';
import '../services/open_food_facts_service.dart';
import '../services/supplement_notification_service.dart' as native_supp;
import '../storage/app_storage.dart';
import '../storage/fitnotes_csv.dart';

/// Default adapter connecting [GymStore] to the native Android
/// [native_supp.SupplementNotificationService] (safe no-op on Web/tests).
class NativeSupplementNotificationBridge extends SupplementNotificationBridge {
  NativeSupplementNotificationBridge({
    native_supp.SupplementNotificationService? service,
  }) : _service = service ??
            native_supp.SupplementNotificationService(
              isSupportedOverride: _isTestOrHeadlessBinding() ? false : null,
            );

  static bool _isTestOrHeadlessBinding() {
    return isTestOrHeadlessBindingForTest(
      isDebugMode: kDebugMode,
      bindingType: BindingBase.debugBindingType(),
    );
  }

  @visibleForTesting
  static bool isTestOrHeadlessBindingForTest({
    required bool isDebugMode,
    required Type? bindingType,
  }) {
    // BindingBase.debugBindingType() is only populated inside assert() in debug
    // builds; in release/profile APKs it is always null. Never treat release
    // builds as headless tests.
    if (!isDebugMode) return false;
    if (bindingType == null) return true;
    return bindingType.toString().contains('Test');
  }

  final native_supp.SupplementNotificationService _service;

  void setOnMarkedTaken(
    void Function(PendingSupplementCompletion completion)? callback,
  ) {
    try {
      if (callback == null) {
        _service.setOnMarkedTakenFromNotification(null);
        return;
      }
      _service.setOnMarkedTakenFromNotification((raw) {
        callback(
          PendingSupplementCompletion(
            supplementId: raw.supplementId,
            dateKey: raw.dateKey,
            takenAt: raw.takenAt ?? DateTime.now(),
            slotKey: raw.slotKey.isEmpty ? null : raw.slotKey,
          ),
        );
      });
    } catch (_) {
      // Safe no-op in headless pure-Dart unit tests without ServicesBinding.
    }
  }

  void dispose() {
    try {
      _service.dispose();
    } catch (_) {}
  }

  @override
  Future<bool> requestPermission() async {
    try {
      return await _service.requestPermission();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> syncReminders(
    List<SupplementReminder> reminders, {
    required Set<String> takenTodayIds,
    required String todayDateKey,
  }) async {
    try {
      final payloads = reminders
          .map(
            (r) => native_supp.SupplementReminderPayload(
              id: r.id,
              name: r.name,
              doseLabel: r.doseLabel,
              reminderHour: r.reminderHour,
              reminderMinute: r.reminderMinute,
              enabled: r.enabled,
              scheduleType: r.scheduleType.wireName,
              intervalHours: r.intervalHours,
              intervalDays: r.intervalDays,
              weekdays: r.weekdays,
              anchorDateKey: r.anchorDateKey,
            ),
          )
          .toList();
      final takenMap = <String, bool>{
        for (final r in reminders) r.id: takenTodayIds.contains(r.id),
      };
      await _service.syncReminders(
        reminders: payloads,
        takenTodayMap: takenMap,
        todayDateKey: todayDateKey,
      );
    } catch (_) {}
  }

  @override
  Future<void> markTakenLocal(
    String supplementId,
    String dateOrSlotKey,
    bool taken,
  ) async {
    try {
      await _service.markTakenLocal(
        supplementId: supplementId,
        dateKey: dateOrSlotKey,
        taken: taken,
      );
    } catch (_) {}
  }

  @override
  Future<List<PendingSupplementCompletion>> drainPendingCompletions() async {
    try {
      final raw = await _service.drainPendingCompletions();
      return raw
          .map(
            (c) => PendingSupplementCompletion(
              supplementId: c.supplementId,
              dateKey: c.dateKey,
              takenAt: c.takenAt ?? DateTime.now(),
              slotKey: c.slotKey.isEmpty ? null : c.slotKey,
            ),
          )
          .toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<bool> sendTestNotification(SupplementReminder reminder) async {
    try {
      return await _service.sendTestNotification(
        supplementId: reminder.id,
        name: reminder.name,
        doseLabel: reminder.doseLabel,
        dateKey: formatLocalDateKey(DateTime.now()),
      );
    } catch (_) {
      return false;
    }
  }
}

/// Proactive routine-safety proposal generated whenever an exercise in the
/// user's active routine violates an explicit contraindication guardrail or
/// stresses an active injury at a Moderate/Severe level (`avoidRecommended`).
@immutable
class SafetySwapProposal {
  const SafetySwapProposal({
    required this.suggestionKey,
    required this.routineId,
    required this.dayId,
    required this.dayName,
    required this.exerciseId,
    required this.exerciseName,
    required this.actionType,
    required this.isContraindicated,
    required this.headline,
    required this.rationale,
    this.recommendedExerciseId,
    this.recommendedExerciseName,
    this.recommendedTargetSets,
    this.injuryAdjustment,
  });

  final String suggestionKey;
  final String routineId;
  final String dayId;
  final String dayName;
  final String exerciseId;
  final String exerciseName;

  /// `'swap'` (replaces with a joint-safe same-muscle alternative),
  /// `'remove'` (temporarily removes from the day when no safe backup exists),
  /// or `'trim_budget'` (reduces working sets to fit `maxSetsPerDay` / `maxSessionMinutes`).
  final String actionType;
  final bool isContraindicated;
  final String headline;
  final String rationale;
  final String? recommendedExerciseId;
  final String? recommendedExerciseName;
  final int? recommendedTargetSets;
  final InjuryAdjustment? injuryAdjustment;
}

/// Immutable snapshot of an exercise removed from an active workout session,
/// capturing its exact slot index, completed/pending sets, Coach AI anchors,
/// sequential set targets, warm-up rationale, and swap metadata for 1-tap undo.
@immutable
class RemovedActiveExerciseSnapshot {
  const RemovedActiveExerciseSnapshot({
    required this.sessionId,
    required this.index,
    required this.log,
    this.anchor,
    this.setTargets,
    this.warmupRationale,
    this.aiDisabled = false,
  });

  final String sessionId;
  final int index;
  final WorkoutExerciseLog log;
  final ({double weightKg, int reps})? anchor;
  final List<SequentialSetTarget>? setTargets;
  final String? warmupRationale;
  final bool aiDisabled;

  String get exerciseId => log.exerciseId;
  String? get swappedFromExerciseId => log.swappedFromExerciseId;
}

/// Central reactive state store for IronIQ.
///
/// Manages built-in + custom exercises, switchable routines (preserving
/// cross-routine exercise history), active & historical workout sessions,
/// cardio blocks, body metrics, adaptive physique goals, on-device ML
/// progression predictions, 4-layer nutrition/calorie tracking, adaptive TDEE
/// weight trajectory forecasting, supplement reminders, and agentic overrides.
class GymStore extends ChangeNotifier {
  GymStore({
    AppStorage? storage,
    ProgressionEngine? engine,
    RoutineEvolutionEngine? routineEvolutionEngine,
    HypertrophyScienceEngine? scienceEngine,
    BodyMetricsAnalyzer? metricsAnalyzer,
    PhysiqueGoalCalculator? goalCalculator,
    BodyScannerQrRegistry? qrRegistry,
    CalorieTrajectoryEngine? calorieTrajectoryEngine,
    OpenFoodFactsService? openFoodFactsService,
    SupplementNotificationBridge? supplementNotificationBridge,
    this.seedInitialData = true,
  })  : _storage = storage ?? SharedPreferencesStorage(),
        _engine = engine ?? const ProgressionEngine(),
        _routineEvolutionEngine = routineEvolutionEngine ??
            RoutineEvolutionEngine(
              progressionEngine: engine ?? const ProgressionEngine(),
            ),
        _scienceEngine = scienceEngine ??
            HypertrophyScienceEngine(
              progressionEngine: engine ?? const ProgressionEngine(),
            ),
        _metricsAnalyzer = metricsAnalyzer ?? const BodyMetricsAnalyzer(),
        _goalCalculator = goalCalculator ?? const PhysiqueGoalCalculator(),
        _qrRegistry = qrRegistry ?? BodyScannerQrRegistry(),
        _calorieTrajectoryEngine =
            calorieTrajectoryEngine ?? const CalorieTrajectoryEngine(),
        _openFoodFactsService =
            openFoodFactsService ?? const OpenFoodFactsService(),
        _supplementNotificationBridge = supplementNotificationBridge ??
            NativeSupplementNotificationBridge() {
    _routines = PresetTemplates.builtInRoutines();
    _activeRoutineId = _routines.first.id;
    _supplementReminders = [...SupplementReminder.defaultReminders()];
    agentController = AgentController(this);
  }

  final AppStorage _storage;
  final ProgressionEngine _engine;
  final RoutineEvolutionEngine _routineEvolutionEngine;
  final HypertrophyScienceEngine _scienceEngine;
  final BodyMetricsAnalyzer _metricsAnalyzer;
  final PhysiqueGoalCalculator _goalCalculator;
  final BodyScannerQrRegistry _qrRegistry;
  final CalorieTrajectoryEngine _calorieTrajectoryEngine;
  final OpenFoodFactsService _openFoodFactsService;
  SupplementNotificationBridge _supplementNotificationBridge;
  final bool seedInitialData;
  final Uuid _uuid = const Uuid();

  late final AgentController agentController;

  bool _initialized = false;
  List<Exercise> _customExercises = [];
  List<Routine> _routines = [];
  late String _activeRoutineId;
  List<WorkoutSession> _sessions = [];
  List<BodyMetricEntry> _bodyMetrics = [];
  ProgressionAggressiveness _aggressiveness =
      ProgressionAggressiveness.balanced;
  Map<String, AgentRecommendationOverride> _agentOverrides = {};
  List<AgentAuditEntry> _agentAuditLog = [];
  WorkoutSession? _activeSession;
  DayWorkoutAdjustmentPlan? _activeDayAdjustmentPlan;
  bool _activeDayAdjustmentsApplied = false;
  Map<String, ({double weightKg, int reps})> _activeSessionAnchors = {};
  Map<String, String> _activeSessionWarmupRationales = {};
  Map<String, List<SequentialSetTarget>> _activeSessionSetTargets = {};
  Set<String> _activeSessionAiDisabledExerciseIds = {};
  bool _aiRecommendationsEnabled = true;
  WeightUnit _weightUnit = WeightUnit.kg;
  AppThemeMode _themeMode = AppThemeMode.light;
  String _trainingPhase = 'Cut Phase';
  UserProfile _userProfile = const UserProfile();
  Map<String, double> _subgroupBiases = {};
  Set<String> _ignoredSubgroups = <String>{};
  int? _maxSetsPerDay;
  int? _maxSessionMinutes;
  Set<String> _dismissedSubgroupSuggestionKeys = <String>{};
  List<FoodLogEntry> _foodLogs = [];
  List<FoodItem> _customFoods = [];
  List<SupplementReminder> _supplementReminders = [];
  List<SupplementLogEntry> _supplementLogs = [];
  Map<String, double> _exerciseBaseWeightsKg = {};

  bool get isInitialized => _initialized;
  ProgressionEngine get engine => _engine;
  RoutineEvolutionEngine get routineEvolutionEngine => _routineEvolutionEngine;
  HypertrophyScienceEngine get scienceEngine => _scienceEngine;
  CalorieTrajectoryEngine get calorieTrajectoryEngine =>
      _calorieTrajectoryEngine;
  OpenFoodFactsService get openFoodFactsService => _openFoodFactsService;

  void setSupplementNotificationBridge(SupplementNotificationBridge bridge) {
    _supplementNotificationBridge = bridge;
  }
  WeightUnit get weightUnit => _weightUnit;
  AppThemeMode get themeMode => _themeMode;
  String get trainingPhase => _trainingPhase;
  UserProfile get userProfile => _userProfile;
  Map<String, double> get subgroupBiases => Map.unmodifiable(_subgroupBiases);
  Set<String> get ignoredSubgroups => Set.unmodifiable(_ignoredSubgroups);
  int? get maxSetsPerDay => _maxSetsPerDay;
  int? get maxSessionMinutes => _maxSessionMinutes;
  Set<String> get dismissedSubgroupSuggestionKeys =>
      Set.unmodifiable(_dismissedSubgroupSuggestionKeys);
  int get activeSubgroupBiasCount => _subgroupBiases.length;
  Map<String, double> get exerciseBaseWeightsKg =>
      Map.unmodifiable(_exerciseBaseWeightsKg);

  /// True when [exercise] uses removable weight plates and a configurable
  /// sled/bar/lever base weight.
  bool isPlateLoadedExercise(Exercise exercise) =>
      PlateLoaderEngine.isPlateLoaded(exercise);

  /// Returns commercial-gym plate-loading metadata for [exercise].
  PlateEquipmentProfile plateProfileFor(Exercise exercise) =>
      PlateLoaderEngine.profileFor(exercise);

  /// Returns the user's explicit base-weight override for [exerciseId], or
  /// `null` when using the commercial-gym default.
  double? configuredBaseWeightKg(String exerciseId) =>
      _exerciseBaseWeightsKg[exerciseId];

  /// True when the user has customized the base weight for [exerciseId].
  bool hasCustomBaseWeight(String exerciseId) =>
      _exerciseBaseWeightsKg.containsKey(exerciseId);

  /// Resolves the active base weight in kg for [exercise] (user override or
  /// commercial-gym default, or `0.0` for non-plate-loaded exercises).
  double effectiveBaseWeightKg(Exercise exercise) =>
      PlateLoaderEngine.effectiveBaseWeightKg(
        exercise,
        customBaseWeightsKg: _exerciseBaseWeightsKg,
      );

  double? _engineBaseWeightArg(Exercise exercise) =>
      PlateLoaderEngine.isPlateLoaded(exercise)
          ? effectiveBaseWeightKg(exercise)
          : null;

  /// Computes the optimal minimum-plate [PlateLoadPlan] for [exercise] at
  /// [totalWeightKg] using its configured/default base weight, or `null` for
  /// non-plate-loaded exercises.
  ///
  /// Pass [unit] (e.g. `store.weightUnit`) to render lb plate breakdowns using
  /// [PlateLoaderEngine.standardPlatesLb] (`[45, 35, 25, 10, 5, 2.5] lb`) when
  /// in lb mode; defaults to [WeightUnit.kg].
  PlateLoadPlan? plateLoadPlanFor(
    Exercise exercise,
    double totalWeightKg, {
    bool preferErgonomic = false,
    WeightUnit unit = WeightUnit.kg,
  }) {
    final profile = PlateLoaderEngine.profileFor(exercise);
    if (!profile.isPlateLoaded) return null;
    final baseKg = effectiveBaseWeightKg(exercise);
    if (unit == WeightUnit.lb) {
      const kgToLb = 2.2046226218;
      final totalLb =
          double.parse((totalWeightKg * kgToLb).toStringAsFixed(2));
      final baseLb = double.parse((baseKg * kgToLb).toStringAsFixed(2));
      return PlateLoaderEngine.optimizeLoad(
        targetTotalKg: totalLb,
        baseWeightKg: baseLb,
        isSymmetric: profile.isSymmetric,
        baseLabel: profile.baseLabel,
        plates: profile.availablePlatesLb,
        unitLabel: 'lb',
        maxTotalKg: PlateLoaderEngine.maxLoadableWeightKg * 2.5,
        maxBaseWeight: PlateLoaderEngine.maxBaseWeightKg * 2.5,
        maxErgonomicDeltaKg: 6.5,
        preferErgonomic: preferErgonomic,
      );
    }
    return PlateLoaderEngine.optimizeForExercise(
      exercise,
      totalWeightKg,
      customBaseWeightsKg: _exerciseBaseWeightsKg,
      preferErgonomic: preferErgonomic,
    );
  }

  /// Snaps [weightKg] to an achievable load for [exercise], respecting its
  /// configured plate-loaded base weight when applicable.
  double snapWeightKgFor(Exercise exercise, double weightKg) =>
      _engine.snapWeightKg(
        weightKg,
        exercise,
        baseWeightKg: _engineBaseWeightArg(exercise),
      );

  /// Steps [weightKg] up by 1 real equipment/plate increment for [exercise].
  double stepUpWeightKgFor(Exercise exercise, double weightKg) =>
      _engine.stepUpWeightKg(
        weightKg,
        exercise,
        baseWeightKg: _engineBaseWeightArg(exercise),
      );

  /// Steps [weightKg] down by 1 real equipment/plate increment for [exercise],
  /// never dropping below the empty sled/bar base weight.
  double stepDownWeightKgFor(Exercise exercise, double weightKg) =>
      _engine.stepDownWeightKg(
        weightKg,
        exercise,
        baseWeightKg: _engineBaseWeightArg(exercise),
      );

  /// Configures (or resets to default when [baseWeightKg] is `null`) the base
  /// weight in kg (`0..200 kg`) for [exerciseId], recalculating any active
  /// session uncompleted sets for that exercise live.
  ///
  /// Non-plate-loaded exercises cannot be assigned a non-null base weight
  /// (calling with `null` still clears any stale override).
  Future<void> setExerciseBaseWeight(
    String exerciseId,
    double? baseWeightKg,
  ) async {
    if (!AgentSafety.isValidId(exerciseId)) return;
    if (baseWeightKg == null) {
      if (!_exerciseBaseWeightsKg.containsKey(exerciseId)) return;
      _exerciseBaseWeightsKg.remove(exerciseId);
    } else {
      if (!baseWeightKg.isFinite) return;
      final ex = exerciseById(exerciseId);
      if (ex != null && !PlateLoaderEngine.isPlateLoaded(ex)) return;
      final clamped = PlateLoaderEngine.sanitizeBaseWeightKg(baseWeightKg);
      if (_exerciseBaseWeightsKg[exerciseId] == clamped) return;
      _exerciseBaseWeightsKg[exerciseId] = clamped;
    }
    _recalculateActiveSessionForBaseWeightChange({exerciseId});
    notifyListeners();
    await _persist();
  }

  /// Replaces the full custom exercise base-weight map (clamping `0..200 kg`
  /// and filtering invalid IDs or non-plate-loaded exercises), recalculating
  /// affected active session lifts.
  Future<void> setExerciseBaseWeightsMap(Map<String, double> nextMap) async {
    final sanitized = <String, double>{};
    for (final entry in nextMap.entries) {
      if (sanitized.length >= AppStateSnapshot.maxImportedExerciseBaseWeights) {
        break;
      }
      if (!AgentSafety.isValidId(entry.key) || !entry.value.isFinite) continue;
      final ex = exerciseById(entry.key);
      if (ex != null && !PlateLoaderEngine.isPlateLoaded(ex)) continue;
      sanitized[entry.key] =
          PlateLoaderEngine.sanitizeBaseWeightKg(entry.value);
    }
    final changedIds = <String>{
      ..._exerciseBaseWeightsKg.keys,
      ...sanitized.keys,
    };
    _exerciseBaseWeightsKg = sanitized;
    _recalculateActiveSessionForBaseWeightChange(changedIds);
    notifyListeners();
    await _persist();
  }

  void _recalculateActiveSessionForBaseWeightChange(Set<String> exerciseIds) {
    final session = _activeSession;
    if (session == null || exerciseIds.isEmpty) return;
    var anyChanged = false;
    final updatedLogs = <WorkoutExerciseLog>[];
    for (var i = 0; i < session.exercises.length; i++) {
      final log = session.exercises[i];
      if (!exerciseIds.contains(log.exerciseId)) {
        updatedLogs.add(log);
        continue;
      }
      final exercise = exerciseById(log.exerciseId);
      if (exercise == null || !PlateLoaderEngine.isPlateLoaded(exercise)) {
        updatedLogs.add(log);
        continue;
      }
      final baseW = effectiveBaseWeightKg(exercise);

      // 1. Re-snap uncompleted working sets first so we know the exact working
      //    load floor/ceiling for warm-up recalculation.
      double? oldFirstWorkingWeight;
      double? nextFirstWorkingWeight;
      double? firstUncompletedWorkingWeight;
      final workingUpdated = <SetEntry>[];
      for (final s in log.sets.where((s) => !s.isWarmup)) {
        if (oldFirstWorkingWeight == null && s.weightKg > 0) {
          oldFirstWorkingWeight = s.weightKg;
        }
        if (s.completed) {
          nextFirstWorkingWeight ??= s.weightKg;
          workingUpdated.add(s);
        } else {
          final rawTarget = s.weightKg > 0 ? s.weightKg : baseW;
          final snapped =
              _engine.snapWeightKg(rawTarget, exercise, baseWeightKg: baseW);
          nextFirstWorkingWeight ??= snapped;
          firstUncompletedWorkingWeight ??= snapped;
          workingUpdated.add(
            s.copyWith(
              weightKg: snapped,
              predictedWeightKg: s.predictedWeightKg != null
                  ? _engine.snapWeightKg(
                      s.predictedWeightKg!,
                      exercise,
                      baseWeightKg: baseW,
                    )
                  : null,
            ),
          );
          anyChanged = true;
        }
      }

      // Prefer the newly snapped uncompleted working weight over an already-
      // completed Set 1 from the previous base weight when anchoring warm-ups,
      // rep-scaling anchors, and sequential fatigue targets.
      final anchorWorkingWeight =
          firstUncompletedWorkingWeight ?? nextFirstWorkingWeight;

      // 2. Preserve completed warm-ups; rescale/deduplicate uncompleted
      //    warm-ups strictly < anchorWorkingWeight and >= baseW (dropping
      //    uncompleted warm-ups if working weight is at/below empty baseW).
      final warmupsUpdated = <SetEntry>[];
      final targetWork = anchorWorkingWeight ?? 0.0;
      final oldWork = oldFirstWorkingWeight ?? targetWork;
      var lastUncompletedWarmupW = -1.0;
      for (final s in log.sets.where((s) => s.isWarmup)) {
        if (s.completed) {
          warmupsUpdated.add(s);
          continue;
        }
        anyChanged = true;
        if (targetWork <= baseW + 1e-6) {
          // Cannot warm up lighter than the empty sled/bar.
          continue;
        }
        final ratio = oldWork > 0
            ? (s.weightKg / oldWork).clamp(0.30, 0.90)
            : 0.60;
        var raw = math.max(baseW, targetWork * ratio);
        var snapped = _engine.snapWeightKg(raw, exercise, baseWeightKg: baseW);
        if (snapped >= targetWork) {
          final steppedDown = _engine.stepDownWeightKg(
            targetWork,
            exercise,
            baseWeightKg: baseW,
          );
          if (steppedDown < baseW || steppedDown >= targetWork) {
            continue;
          }
          snapped = steppedDown;
        }
        if (snapped < baseW || snapped >= targetWork) continue;
        if (snapped <= lastUncompletedWarmupW + 1e-6) continue;
        lastUncompletedWarmupW = snapped;
        warmupsUpdated.add(
          s.copyWith(weightKg: snapped, predictedWeightKg: snapped),
        );
      }

      final combined = <SetEntry>[...warmupsUpdated, ...workingUpdated];
      final renumbered = [
        for (var idx = 0; idx < combined.length; idx++)
          combined[idx].copyWith(setNumber: idx + 1),
      ];

      if (anchorWorkingWeight != null) {
        final anchor = _activeSessionAnchors[log.exerciseId];
        if (anchor != null) {
          _activeSessionAnchors[log.exerciseId] = (
            weightKg: anchorWorkingWeight,
            reps: anchor.reps,
          );
        }
        final existingTargets = _activeSessionSetTargets[log.exerciseId];
        if (existingTargets != null &&
            existingTargets.isNotEmpty &&
            workingUpdated.isNotEmpty) {
          final prior = _priorMusclesBeforeIndex(session.exercises, i);
          final restSecs = workingUpdated.first.restSeconds ??
              recommendedRestSecondsFor(exercise);
          _activeSessionSetTargets[log.exerciseId] =
              _buildSequentialTargetsForExercise(
            exercise: exercise,
            setCount: workingUpdated.length,
            set1WeightKg: anchorWorkingWeight,
            targetReps: log.desiredReps,
            restSeconds: restSecs,
            exerciseOrderIndex: i,
            priorPrimaryMuscles: prior.primary,
            priorSynergistMuscles: prior.synergist,
            priorDirectSubgroups: prior.directSubgroups,
            priorSynergistSubgroups: prior.synergistSubgroups,
            now: DateTime.now(),
          );
        }
      }
      updatedLogs.add(log.copyWith(sets: renumbered));
    }
    if (anyChanged) {
      _activeSession = session.copyWith(exercises: updatedLogs);
    }

    // 3. Refresh pending Coach AI day-readiness banner so tapping Apply never
    //    overwrites sets with stale pre-change base-weight targets.
    if (_activeDayAdjustmentPlan != null &&
        !_activeDayAdjustmentsApplied &&
        _aiRecommendationsEnabled) {
      final routine = _routines
              .firstWhereOrNull((r) => r.id == session.routineId) ??
          activeRoutine;
      final dayTemplate = routine.days
          .firstWhereOrNull((d) => d.id == session.trainingDayId);
      if (dayTemplate != null) {
        _activeDayAdjustmentPlan = planDayAdjustments(
          dayTemplate,
          now: session.startedAt,
        );
      }
    }
  }

  /// Returns live, non-dismissed subgroup optimization suggestions from
  /// [report] (or computes a fresh science report when omitted).
  List<SubgroupOptimizationSuggestion> activeSubgroupSuggestions([
    HypertrophyScienceReport? report,
  ]) {
    final effectiveReport = report ?? computeScienceInsights();
    if (effectiveReport.subgroupSuggestions.isEmpty) return const [];
    return effectiveReport.subgroupSuggestions
        .where(
          (s) => !_dismissedSubgroupSuggestionKeys.contains(s.suggestionKey),
        )
        .toList();
  }

  /// Scans the active routine for exercises that violate explicit
  /// contraindication guardrails (`excludedPatterns` / `excludedExerciseIds`)
  /// or stress an active injury at a Moderate/Severe level (`avoidRecommended`),
  /// returning 1-tap swap (or remove) proposals for the Coach AI Inbox.
  List<SafetySwapProposal> activeSafetySwapProposals() {
    final excludedPatterns = _userProfile.excludedPatterns;
    final excludedIds = _userProfile.excludedExerciseIds;
    final injuries = _userProfile.activeInjuries;
    final hasBudgets = _maxSetsPerDay != null || _maxSessionMinutes != null;
    if (excludedPatterns.isEmpty &&
        excludedIds.isEmpty &&
        injuries.isEmpty &&
        !hasBudgets) {
      return const [];
    }

    final routine = activeRoutine;
    final proposals = <SafetySwapProposal>[];
    for (final day in routine.days) {
      final reservedExerciseIds = day.exercises.map((e) => e.exerciseId).toSet();
      for (final slot in day.exercises) {
        final ex = exerciseById(slot.exerciseId);
        if (ex == null) continue;

        final contraindicated = isExerciseContraindicated(
          ex,
          excludedPatterns: excludedPatterns,
          excludedExerciseIds: excludedIds,
        );
        final injuryAdj = injuryAdjustmentForExercise(ex.id);
        final injuryAvoid = injuryAdj.isAffected && injuryAdj.avoidRecommended;
        if (!contraindicated && !injuryAvoid) continue;

        // Pick the highest-ranked safe same-muscle backup not already in this
        // day or already proposed for another flagged slot on the same day.
        final backups = getBusyGymAlternatives(ex.id, limit: 12)
            .where((b) => !reservedExerciseIds.contains(b.exercise.id))
            .toList();
        final replacement = backups.isNotEmpty ? backups.first.exercise : null;

        // If no safe replacement exists and this is the only exercise on the day,
        // we cannot remove it (minimum 1 exercise/day invariant).
        if (replacement == null && day.exercises.length <= 1) continue;

        final actionType = replacement != null ? 'swap' : 'remove';
        final reasonTag = contraindicated
            ? 'excl'
            : 'inj_${injuryAdj.triggeringInjury?.region.name ?? 'any'}_${injuryAdj.triggeringInjury?.severity ?? 0}';
        final key =
            'safety:${routine.id}:${day.id}:${ex.id}:${replacement?.id ?? 'remove'}:$reasonTag';
        if (_dismissedSubgroupSuggestionKeys.contains(key)) continue;
        if (replacement != null) {
          reservedExerciseIds.add(replacement.id);
        }

        final triggerLabel = contraindicated
            ? 'Excluded Guardrail'
            : (injuryAdj.triggeringInjury?.displayLabel ?? 'Active Injury');
        final headline = replacement != null
            ? '$triggerLabel — Swap ${ex.name} → ${replacement.name}'
            : '$triggerLabel — Temporarily Remove ${ex.name}';
        final rationale = contraindicated
            ? '${ex.name} on ${day.name} matches your excluded exercises/patterns. '
                '${replacement != null ? 'Swapping to ${replacement.name} keeps your split safe and is 1-tap revertible.' : 'Temporarily removing it keeps your split safe and is 1-tap revertible.'}'
            : '${injuryAdj.rationale} '
                '${replacement != null ? 'Swapping to ${replacement.name} on ${day.name} protects the joint and is 1-tap revertible once recovered.' : 'All same-muscle backups also stress this joint — temporarily removing it on ${day.name} is 1-tap revertible once recovered.'}';

        proposals.add(
          SafetySwapProposal(
            suggestionKey: key,
            routineId: routine.id,
            dayId: day.id,
            dayName: day.name,
            exerciseId: ex.id,
            exerciseName: ex.name,
            actionType: actionType,
            isContraindicated: contraindicated,
            headline: headline,
            rationale: rationale,
            recommendedExerciseId: replacement?.id,
            recommendedExerciseName: replacement?.name,
            injuryAdjustment: injuryAvoid ? injuryAdj : null,
          ),
        );
      }

      // Proactive Session Budget Cap check (maxSetsPerDay / maxSessionMinutes)
      if (hasBudgets && day.exercises.isNotEmpty) {
        final totalSets =
            day.exercises.fold<int>(0, (sum, e) => sum + e.targetSets);
        final dur = _scienceEngine.estimateDayDuration(day);
        final overSets = _maxSetsPerDay != null && totalSets > _maxSetsPerDay!;
        final overMins = _maxSessionMinutes != null &&
            dur.liftingMinutes > _maxSessionMinutes!;
        if (overSets || overMins) {
          // Pick the highest-set exercise (preferring isolations on tie) to trim.
          TrainingDayExercise? trimCandidate;
          bool trimCandidateIsCompound = true;
          for (final slot in day.exercises) {
            if (slot.targetSets <= 1) continue;
            final slotEx = exerciseById(slot.exerciseId);
            final slotIsCompound =
                slotEx == null || isCompoundExercise(slotEx);
            if (trimCandidate == null ||
                slot.targetSets > trimCandidate.targetSets ||
                (slot.targetSets == trimCandidate.targetSets &&
                    trimCandidateIsCompound &&
                    !slotIsCompound)) {
              trimCandidate = slot;
              trimCandidateIsCompound = slotIsCompound;
            }
          }
          if (trimCandidate != null) {
            final ex = exerciseById(trimCandidate.exerciseId);
            final exName = ex?.name ?? trimCandidate.exerciseId;
            final excessSets = overSets ? (totalSets - _maxSetsPerDay!) : 1;
            final newSets =
                (trimCandidate.targetSets - excessSets).clamp(1, trimCandidate.targetSets - 1);
            final capTag =
                'cap_${_maxSetsPerDay ?? 0}_${_maxSessionMinutes ?? 0}';
            final key =
                'budget:${routine.id}:${day.id}:${trimCandidate.exerciseId}:$newSets:$capTag';
            if (!_dismissedSubgroupSuggestionKeys.contains(key)) {
              final capSummary = [
                if (overSets) '$totalSets/${_maxSetsPerDay!} sets',
                if (overMins) '~${dur.liftingMinutes}/${_maxSessionMinutes!}m',
              ].join(' · ');
              proposals.add(
                SafetySwapProposal(
                  suggestionKey: key,
                  routineId: routine.id,
                  dayId: day.id,
                  dayName: day.name,
                  exerciseId: trimCandidate.exerciseId,
                  exerciseName: exName,
                  actionType: 'trim_budget',
                  isContraindicated: false,
                  headline:
                      'Session Cap ($capSummary) — Trim $exName to $newSets sets',
                  rationale:
                      '${day.name} exceeds your session budget ($capSummary). '
                      'Trimming $exName from ${trimCandidate.targetSets} → $newSets sets brings it closer to your cap while preserving working load (1-tap revertible).',
                  recommendedTargetSets: newSets,
                ),
              );
            }
          }
        }
      }
    }
    return proposals;
  }

  /// Total unread Coach AI Inbox count: pending `AgentAuditEntry` proposals
  /// plus live, non-dismissed safety swap & subgroup optimization proposals.
  int get pendingInboxCount {
    final pendingAudit = _agentAuditLog
        .where((e) => e.status == AgentAuditStatus.proposed)
        .length;
    return pendingAudit +
        activeSafetySwapProposals().length +
        activeSubgroupSuggestions().length;
  }

  bool get hasPendingInbox => pendingInboxCount > 0;
  PhysiqueTargets get physiqueTargets => _goalCalculator.calculate(_userProfile);
  ProgressionAggressiveness get aggressiveness => _aggressiveness;
  WorkoutSession? get activeSession => _activeSession;
  DayWorkoutAdjustmentPlan? get activeDayAdjustmentPlan =>
      _activeDayAdjustmentPlan;
  bool get activeDayAdjustmentsApplied => _activeDayAdjustmentsApplied;
  bool get aiRecommendationsEnabled => _aiRecommendationsEnabled;
  Set<String> get activeSessionAiDisabledExerciseIds =>
      Set.unmodifiable(_activeSessionAiDisabledExerciseIds);
  Map<String, String> get activeSessionWarmupRationales =>
      Map.unmodifiable(_activeSessionWarmupRationales);
  Map<String, List<SequentialSetTarget>> get activeSessionSetTargets =>
      Map.unmodifiable(_activeSessionSetTargets);

  List<Exercise> get customExercises => List.unmodifiable(_customExercises);

  List<Exercise> get allExercises => List.unmodifiable([
        ...ExerciseCatalog.builtInExercises,
        ..._customExercises,
      ]);

  List<Routine> get routines => List.unmodifiable(_routines);

  String get activeRoutineId => _activeRoutineId;

  Routine get activeRoutine =>
      _routines.firstWhereOrNull((r) => r.id == _activeRoutineId) ??
      _routines.first;

  List<WorkoutSession> get sessions => List.unmodifiable(_sessions);

  List<BodyMetricEntry> get bodyMetrics => List.unmodifiable(_bodyMetrics);

  BodyMetricTrend get bodyMetricTrend => _metricsAnalyzer.analyze(_bodyMetrics);

  Map<String, AgentRecommendationOverride> get agentOverrides =>
      Map.unmodifiable(_agentOverrides);

  List<AgentAuditEntry> get agentAuditLog => List.unmodifiable(_agentAuditLog);

  List<FoodLogEntry> get foodLogs => List.unmodifiable(_foodLogs);

  List<FoodItem> get customFoods => List.unmodifiable(_customFoods);

  List<FoodItem> get allFoods => List.unmodifiable([
        ..._customFoods,
        ...FoodCatalog.builtInFoods,
      ]);

  List<SupplementReminder> get supplementReminders =>
      List.unmodifiable(_supplementReminders);

  List<SupplementLogEntry> get supplementLogs =>
      List.unmodifiable(_supplementLogs);

  static List<T> _retainTail<T>(List<T> list, int max) =>
      list.length > max ? list.sublist(list.length - max) : list;

  /// Loads persisted state from [AppStorage], or seeds realistic starter data
  /// on first launch (when [seedInitialData] is true and no persisted payload
  /// exists — never clobbering non-empty persisted storage if decode fails).
  Future<void> init({DateTime? now}) async {
    final snapshot = await _storage.load();
    if (snapshot != null) {
      _applySnapshot(snapshot);
      if (snapshot.schemaVersion < AppStateSnapshot.currentSchemaVersion) {
        await _persist();
      }
    } else {
      final hasExisting = await _storage.hasPersistedData();
      _routines = PresetTemplates.builtInRoutines();
      _activeRoutineId = _routines.first.id;
      _supplementReminders = [...SupplementReminder.defaultReminders()];
      if (seedInitialData && !hasExisting) {
        _sessions = SeedData.initialSessions(now: now);
        _bodyMetrics = SeedData.initialBodyMetrics(now: now);
        await _persist();
      }
    }
    _initialized = true;
    final bridge = _supplementNotificationBridge;
    if (bridge is NativeSupplementNotificationBridge) {
      bridge.setOnMarkedTaken((completion) {
        unawaited(
          setSupplementTaken(
            completion.supplementId,
            completion.normalizedDateKey,
            true,
            source: 'notification',
            takenAt: completion.takenAt,
            slotKey: completion.normalizedSlotKey,
          ),
        );
      });
    }
    await syncPendingNotificationCompletions();
    await syncSupplementNotifications(now: now);
    notifyListeners();
  }

  void _applySnapshot(AppStateSnapshot snapshot) {
    _customExercises = [...snapshot.customExercises];
    _routines = snapshot.routines.isNotEmpty
        ? [...snapshot.routines]
        : PresetTemplates.builtInRoutines();
    _activeRoutineId = _routines.any((r) => r.id == snapshot.activeRoutineId)
        ? snapshot.activeRoutineId
        : _routines.first.id;
    _sessions = [...snapshot.sessions];
    _bodyMetrics = [...snapshot.bodyMetrics];
    _aggressiveness = snapshot.aggressiveness;
    _agentOverrides = Map.of(snapshot.agentOverrides);
    _agentAuditLog =
        snapshot.agentAuditLog.take(AppStateSnapshot.maxAuditLogEntries).toList();
    _activeSession = snapshot.activeSession;
    _activeDayAdjustmentPlan = null;
    _activeDayAdjustmentsApplied = false;
    _activeSessionAnchors = {};
    _activeSessionWarmupRationales = {};
    _activeSessionSetTargets = {};
    _activeSessionAiDisabledExerciseIds = {};
    _aiRecommendationsEnabled = snapshot.aiRecommendationsEnabled;
    _weightUnit = snapshot.weightUnit;
    _themeMode = snapshot.themeMode;
    _trainingPhase = snapshot.trainingPhase;
    _userProfile = snapshot.userProfile;
    _subgroupBiases = Map<String, double>.of(snapshot.subgroupBiases);
    _ignoredSubgroups = Set<String>.of(snapshot.ignoredSubgroups);
    _maxSetsPerDay = snapshot.maxSetsPerDay;
    _maxSessionMinutes = snapshot.maxSessionMinutes;
    _dismissedSubgroupSuggestionKeys =
        Set<String>.of(snapshot.dismissedSubgroupSuggestionKeys);
    _foodLogs = [...snapshot.foodLogs];
    _customFoods = [...snapshot.customFoods];
    _supplementReminders = snapshot.supplementReminders != null
        ? [...snapshot.supplementReminders!]
        : [...SupplementReminder.defaultReminders()];
    _supplementLogs = [...snapshot.supplementLogs];
    _exerciseBaseWeightsKg =
        Map<String, double>.of(snapshot.exerciseBaseWeightsKg);
  }

  AppStateSnapshot createSnapshot() => AppStateSnapshot(
        customExercises: _customExercises,
        routines: _routines,
        activeRoutineId: _activeRoutineId,
        sessions: _sessions,
        bodyMetrics: _bodyMetrics,
        aggressiveness: _aggressiveness,
        agentOverrides: _agentOverrides,
        agentAuditLog: _agentAuditLog,
        activeSession: _activeSession,
        weightUnit: _weightUnit,
        themeMode: _themeMode,
        trainingPhase: _trainingPhase,
        userProfile: _userProfile,
        aiRecommendationsEnabled: _aiRecommendationsEnabled,
        subgroupBiases: _subgroupBiases,
        ignoredSubgroups: _ignoredSubgroups,
        maxSetsPerDay: _maxSetsPerDay,
        maxSessionMinutes: _maxSessionMinutes,
        dismissedSubgroupSuggestionKeys: _dismissedSubgroupSuggestionKeys,
        foodLogs: _foodLogs,
        customFoods: _customFoods,
        supplementReminders: _supplementReminders,
        supplementLogs: _supplementLogs,
        exerciseBaseWeightsKg: _exerciseBaseWeightsKg,
      );

  Future<void> _persist() async {
    await _storage.save(createSnapshot());
  }

  String exportStateJson() => createSnapshot().encode();

  Future<bool> importStateJson(String rawJson) async {
    final snapshot = AppStateSnapshot.tryDecode(rawJson);
    if (snapshot == null) return false;
    _applySnapshot(snapshot);
    notifyListeners();
    await _persist();
    await syncSupplementNotifications();
    return true;
  }

  /// Exports ONLY batch-mutable domain state (excluding sessions, activeSession,
  /// customExercises, bodyMetrics, and agentAuditLog) so batch revert never
  /// bloats storage or deletes post-batch workouts / unrelated body scans.
  Map<String, dynamic> exportPreBatchDomainState() => {
        'routines': _routines.map((r) => r.toJson()).toList(),
        'activeRoutineId': _activeRoutineId,
        'aggressiveness': _aggressiveness.name,
        'weightUnit': _weightUnit.name,
        'themeMode': _themeMode.name,
        'trainingPhase': _trainingPhase,
        'aiRecommendationsEnabled': _aiRecommendationsEnabled,
        'userProfile': _userProfile.toJson(),
        'agentOverrides':
            _agentOverrides.map((k, v) => MapEntry(k, v.toJson())),
        'subgroupBiases': Map<String, double>.of(_subgroupBiases),
        'ignoredSubgroups': _ignoredSubgroups.toList()..sort(),
        'maxSetsPerDay': _maxSetsPerDay,
        'maxSessionMinutes': _maxSessionMinutes,
        'exerciseBaseWeightsKg': Map<String, double>.of(_exerciseBaseWeightsKg),
      };

  /// Restores batch-mutable domain state while preserving unrelated `_sessions`,
  /// `_activeSession`, unrelated `_customExercises`, unrelated `_bodyMetrics`,
  /// and `_agentAuditLog`. Also deletes [addedBodyMetricIds] and
  /// [addedCustomExerciseIds], restores [deletedBodyMetrics] and
  /// [deletedSessions], syncs active session sets for changed overrides, and
  /// marks [childAuditIds] reverted.
  Future<void> restorePreBatchDomainState({
    required List<Routine> routines,
    required String activeRoutineId,
    required ProgressionAggressiveness aggressiveness,
    required WeightUnit weightUnit,
    required AppThemeMode themeMode,
    required String trainingPhase,
    required bool aiRecommendationsEnabled,
    required UserProfile userProfile,
    required Map<String, AgentRecommendationOverride> validatedOverrides,
    Map<String, double> subgroupBiases = const {},
    Set<String> ignoredSubgroups = const {},
    int? maxSetsPerDay,
    int? maxSessionMinutes,
    Map<String, double>? exerciseBaseWeightsKg,
    List<String> addedBodyMetricIds = const [],
    List<BodyMetricEntry> deletedBodyMetrics = const [],
    List<String> addedCustomExerciseIds = const [],
    List<WorkoutSession> deletedSessions = const [],
    List<String> addedFoodLogIds = const [],
    List<FoodLogEntry> deletedFoodLogs = const [],
    List<String> addedCustomFoodIds = const [],
    List<FoodItem> previousCustomFoods = const [],
    List<SupplementReminder>? previousSupplementReminders,
    List<SupplementLogEntry>? previousSupplementLogs,
    List<String> childAuditIds = const [],
  }) async {
    final affectedOverrideExIds = <String>{
      ..._agentOverrides.keys,
      ...validatedOverrides.keys,
    };

    _routines = routines.isNotEmpty
        ? [...routines]
        : PresetTemplates.builtInRoutines();
    _activeRoutineId = _routines.any((r) => r.id == activeRoutineId)
        ? activeRoutineId
        : _routines.first.id;
    _aggressiveness = aggressiveness;
    _weightUnit = weightUnit;
    _themeMode = themeMode;
    _trainingPhase = trainingPhase;
    _aiRecommendationsEnabled = aiRecommendationsEnabled;
    _userProfile = userProfile;
    _agentOverrides = Map.of(validatedOverrides);
    final validSubgroupNames = MuscleSubgroup.values.map((s) => s.name).toSet();
    final sanitizedBiases = <String, double>{};
    for (final entry in subgroupBiases.entries) {
      if (!validSubgroupNames.contains(entry.key) || !entry.value.isFinite) {
        continue;
      }
      final clamped =
          double.parse(entry.value.clamp(0.50, 1.50).toStringAsFixed(2));
      if ((clamped - 1.0).abs() >= 0.005) {
        sanitizedBiases[entry.key] = clamped;
      }
    }
    _subgroupBiases = sanitizedBiases;
    _ignoredSubgroups = {
      for (final name in ignoredSubgroups)
        if (validSubgroupNames.contains(name)) name,
    };
    _maxSetsPerDay = maxSetsPerDay?.clamp(6, 40);
    _maxSessionMinutes = maxSessionMinutes?.clamp(20, 180);
    if (exerciseBaseWeightsKg != null) {
      final sanitizedBaseWeights = <String, double>{};
      for (final entry in exerciseBaseWeightsKg.entries) {
        if (sanitizedBaseWeights.length >=
            AppStateSnapshot.maxImportedExerciseBaseWeights) {
          break;
        }
        if (!AgentSafety.isValidId(entry.key) || !entry.value.isFinite) {
          continue;
        }
        final ex = exerciseById(entry.key);
        if (ex != null && !PlateLoaderEngine.isPlateLoaded(ex)) continue;
        sanitizedBaseWeights[entry.key] =
            PlateLoaderEngine.sanitizeBaseWeightKg(entry.value);
      }
      final changedBaseIds = <String>{
        ..._exerciseBaseWeightsKg.keys,
        ...sanitizedBaseWeights.keys,
      };
      _exerciseBaseWeightsKg = sanitizedBaseWeights;
      _recalculateActiveSessionForBaseWeightChange(changedBaseIds);
    }

    if (addedBodyMetricIds.isNotEmpty) {
      final toRemove = addedBodyMetricIds.toSet();
      _bodyMetrics =
          _bodyMetrics.where((m) => !toRemove.contains(m.id)).toList();
    }

    if (deletedBodyMetrics.isNotEmpty) {
      final existingIds = _bodyMetrics.map((m) => m.id).toSet();
      final toRestore = deletedBodyMetrics
          .where((m) => m.id.isNotEmpty && !existingIds.contains(m.id))
          .toList();
      if (toRestore.isNotEmpty) {
        final merged = [..._bodyMetrics, ...toRestore]
          ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
        _bodyMetrics = _retainTail(
          merged,
          AppStateSnapshot.maxImportedBodyMetrics,
        );
      }
    }

    if (addedCustomExerciseIds.isNotEmpty) {
      final toRemove = addedCustomExerciseIds.toSet();
      _customExercises =
          _customExercises.where((e) => !toRemove.contains(e.id)).toList();
    }

    if (deletedSessions.isNotEmpty) {
      final existingIds = _sessions.map((s) => s.id).toSet();
      final toRestore = deletedSessions
          .where((s) => s.id.isNotEmpty && !existingIds.contains(s.id))
          .toList();
      if (toRestore.isNotEmpty) {
        final merged = [..._sessions, ...toRestore]
          ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
        _sessions = _retainTail(merged, AppStateSnapshot.maxImportedSessions);
      }
    }

    if (addedFoodLogIds.isNotEmpty) {
      final toRemove = addedFoodLogIds.toSet();
      _foodLogs = _foodLogs.where((e) => !toRemove.contains(e.id)).toList();
    }

    if (deletedFoodLogs.isNotEmpty) {
      final existingIds = _foodLogs.map((e) => e.id).toSet();
      final toRestore = deletedFoodLogs
          .where((e) => e.id.isNotEmpty && !existingIds.contains(e.id))
          .toList();
      if (toRestore.isNotEmpty) {
        final merged = [..._foodLogs, ...toRestore]
          ..sort((a, b) => a.loggedAt.compareTo(b.loggedAt));
        _foodLogs = _retainTail(merged, AppStateSnapshot.maxImportedFoodLogs);
      }
    }

    if (addedCustomFoodIds.isNotEmpty) {
      final toRemove = addedCustomFoodIds.toSet();
      _customFoods =
          _customFoods.where((f) => !toRemove.contains(f.id)).toList();
    }

    if (previousCustomFoods.isNotEmpty) {
      final byId = {for (final f in _customFoods) f.id: f};
      for (final f in previousCustomFoods) {
        if (f.id.isNotEmpty) byId[f.id] = f.copyWith(isCustom: true);
      }
      _customFoods = _retainTail(
        byId.values.toList(),
        AppStateSnapshot.maxImportedCustomFoods,
      );
    }

    if (previousSupplementReminders != null) {
      _supplementReminders = [...previousSupplementReminders];
    }

    if (previousSupplementLogs != null) {
      _supplementLogs = _retainTail(
        [...previousSupplementLogs],
        AppStateSnapshot.maxImportedSupplementLogs,
      );
    }

    for (final exId in affectedOverrideExIds) {
      final restoredOv = _agentOverrides[exId];
      _syncActiveSessionSetsForExercise(
        exId,
        overrideWeightKg: restoredOv?.weightKg,
        overrideReps: restoredOv?.reps,
      );
    }

    if (childAuditIds.isNotEmpty) {
      final childSet = childAuditIds.toSet();
      _agentAuditLog = _agentAuditLog.map((e) {
        if (childSet.contains(e.id) &&
            (e.status == AgentAuditStatus.applied ||
                e.status == AgentAuditStatus.proposed)) {
          return e.copyWith(status: AgentAuditStatus.reverted);
        }
        return e;
      }).toList();
    }

    notifyListeners();
    await _persist();
    if (previousSupplementReminders != null || previousSupplementLogs != null) {
      await syncSupplementNotifications();
    }
  }

  /// Clears all logged workout history (and active session / overrides) so the
  /// user can start clean or import fresh history from FitNotes.
  Future<void> clearWorkoutHistory() async {
    _sessions = [];
    _activeSession = null;
    _activeDayAdjustmentPlan = null;
    _activeDayAdjustmentsApplied = false;
    _activeSessionAnchors = {};
    _activeSessionWarmupRationales = {};
    _activeSessionSetTargets = {};
    _activeSessionAiDisabledExerciseIds = {};
    _agentOverrides = {};
    notifyListeners();
    await _persist();
  }

  /// Clears all logged body composition measurements.
  Future<void> clearBodyMetrics() async {
    _bodyMetrics = [];
    notifyListeners();
    await _persist();
  }

  /// Imports workout history from a FitNotes CSV export idempotently:
  /// re-importing the same dates replaces prior `fitnotes_import` sessions for
  /// those dates instead of duplicating sets in ML history. When
  /// [replaceExisting] is true, existing workout history is cleared first.
  Future<FitNotesImportResult> importFitNotesCsv(
    String csvContent, {
    bool replaceExisting = false,
  }) async {
    final result = FitNotesCsvCodec.importCsv(
      csvContent,
      existingExercises: allExercises,
      routineId: _activeRoutineId,
    );
    if (result.sessions.isNotEmpty || result.newCustomExercises.isNotEmpty) {
      String dayKey(DateTime d) =>
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

      final importedDates = {
        for (final s in result.sessions) dayKey(s.startedAt),
      };
      final retainedSessions = replaceExisting
          ? <WorkoutSession>[]
          : _sessions.where((s) {
              if (s.trainingDayId != 'fitnotes_import') return true;
              return !importedDates.contains(dayKey(s.startedAt));
            }).toList();

      _customExercises = _retainTail(
        [..._customExercises, ...result.newCustomExercises],
        AppStateSnapshot.maxImportedCustomExercises,
      );
      final mergedSessions = [...retainedSessions, ...result.sessions]
        ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
      _sessions = _retainTail(
        mergedSessions,
        AppStateSnapshot.maxImportedSessions,
      );
      if (replaceExisting) {
        _activeSession = null;
        _activeDayAdjustmentPlan = null;
        _activeDayAdjustmentsApplied = false;
        _activeSessionAnchors = {};
        _agentOverrides = {};
      }
      notifyListeners();
      await _persist();
    }
    return result;
  }

  /// Exports all completed workout sessions to FitNotes-compatible CSV.
  String exportFitNotesCsv() {
    final lookup = {for (final ex in allExercises) ex.id: ex};
    return FitNotesCsvCodec.exportCsv(
      _sessions,
      lookup,
      unit: _weightUnit,
    );
  }

  Future<void> setThemeMode(AppThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    await _persist();
  }

  Future<void> setTrainingPhase(String phase) async {
    final clean = AgentSafety.sanitizeText(phase, fallback: 'Cut Phase');
    if (_trainingPhase == clean) return;
    _trainingPhase = clean;
    notifyListeners();
    await _persist();
  }

  Future<PhysiqueTargets> updateUserProfile(UserProfile profile) async {
    _userProfile = profile;
    notifyListeners();
    await _persist();
    return physiqueTargets;
  }

  /// Replaces the persisted anatomical subgroup priority biases (`0.50..1.50`),
  /// stripping neutral `1.00` entries and invalid subgroup keys.
  Future<void> setSubgroupBiases(Map<String, double> biases) async {
    final validNames = MuscleSubgroup.values.map((s) => s.name).toSet();
    final sanitized = <String, double>{};
    for (final entry in biases.entries) {
      if (!validNames.contains(entry.key)) continue;
      final v = entry.value;
      if (!v.isFinite) continue;
      final clamped = double.parse(v.clamp(0.50, 1.50).toStringAsFixed(2));
      if ((clamped - 1.0).abs() >= 0.005) {
        sanitized[entry.key] = clamped;
      }
    }
    _subgroupBiases = sanitized;
    notifyListeners();
    await _persist();
  }

  /// Resets all anatomical subgroup priority biases back to `1.00×`.
  Future<void> resetSubgroupBiases() async {
    if (_subgroupBiases.isEmpty && _ignoredSubgroups.isEmpty) return;
    _subgroupBiases = {};
    _ignoredSubgroups = <String>{};
    notifyListeners();
    await _persist();
  }

  /// Replaces the persisted set of ignored anatomical subgroups (validated
  /// against [MuscleSubgroup.values]). Ignored subgroups are suppressed from
  /// Coach AI gap proposals and displayed as `Ignored`.
  Future<void> setIgnoredSubgroups(Set<String> subgroups) async {
    final validNames = MuscleSubgroup.values.map((s) => s.name).toSet();
    final next = {
      for (final name in subgroups)
        if (validNames.contains(name)) name,
    };
    if (setEquals(_ignoredSubgroups, next)) return;
    _ignoredSubgroups = next;
    notifyListeners();
    await _persist();
  }

  /// Toggles whether [subgroup] is ignored by Coach AI gap analysis.
  Future<void> setSubgroupIgnored(
    MuscleSubgroup subgroup,
    bool ignored,
  ) async {
    final next = Set<String>.of(_ignoredSubgroups);
    final changed =
        ignored ? next.add(subgroup.name) : next.remove(subgroup.name);
    if (!changed) return;
    _ignoredSubgroups = next;
    notifyListeners();
    await _persist();
  }

  /// Sets the high-level priority mode (`Priority`, `Balanced`, `Maintenance`,
  /// or `Ignore`) for [subgroup].
  Future<void> setSubgroupPriorityMode(
    MuscleSubgroup subgroup,
    SubgroupPriorityMode mode,
  ) async {
    final nextIgnored = Set<String>.of(_ignoredSubgroups);
    final nextBiases = Map<String, double>.of(_subgroupBiases);
    switch (mode) {
      case SubgroupPriorityMode.ignore:
        nextIgnored.add(subgroup.name);
        break;
      case SubgroupPriorityMode.maintenance:
        nextIgnored.remove(subgroup.name);
        nextBiases[subgroup.name] = 0.70;
        break;
      case SubgroupPriorityMode.balanced:
        nextIgnored.remove(subgroup.name);
        nextBiases.remove(subgroup.name);
        break;
      case SubgroupPriorityMode.priority:
        nextIgnored.remove(subgroup.name);
        nextBiases[subgroup.name] = 1.25;
        break;
    }
    _ignoredSubgroups = nextIgnored;
    _subgroupBiases = nextBiases;
    notifyListeners();
    await _persist();
  }

  /// Sets or clears the per-day working-set cap (`6..40`, or `null` for no cap).
  Future<void> setMaxSetsPerDay(int? maxSets) async {
    final next = maxSets?.clamp(6, 40);
    if (_maxSetsPerDay == next) return;
    _maxSetsPerDay = next;
    notifyListeners();
    await _persist();
  }

  /// Sets or clears the per-session lifting-minutes cap (`20..180`, or `null`).
  Future<void> setMaxSessionMinutes(int? maxMinutes) async {
    final next = maxMinutes?.clamp(20, 180);
    if (_maxSessionMinutes == next) return;
    _maxSessionMinutes = next;
    notifyListeners();
    await _persist();
  }

  /// Toggles an injury/contraindication pattern on [userProfile] (normalized
  /// via [ContraindicationPattern.fromId]).
  Future<void> toggleExcludedPattern(String pattern) async {
    final canonical = ContraindicationPattern.fromId(pattern)?.id;
    if (canonical == null) return;
    final next = List<String>.of(_userProfile.excludedPatterns);
    if (next.contains(canonical)) {
      next.remove(canonical);
    } else {
      next.add(canonical);
    }
    await updateUserProfile(_userProfile.copyWith(excludedPatterns: next));
  }

  /// Toggles an explicitly excluded exercise ID on [userProfile].
  Future<void> toggleExcludedExerciseId(String exerciseId) async {
    final clean = exerciseId.trim();
    if (clean.isEmpty) return;
    final next = List<String>.of(_userProfile.excludedExerciseIds);
    if (next.contains(clean)) {
      next.remove(clean);
    } else {
      next.add(clean);
    }
    await updateUserProfile(_userProfile.copyWith(excludedExerciseIds: next));
  }

  /// Adds or updates a temporary [ActiveInjury] on [userProfile] and persists.
  Future<void> upsertActiveInjury(ActiveInjury injury) async {
    final next = List<ActiveInjury>.of(_userProfile.activeInjuries);
    final idx = next.indexWhere((i) => i.id == injury.id);
    if (idx >= 0) {
      next[idx] = injury;
    } else {
      next.add(injury);
    }
    await updateUserProfile(_userProfile.copyWith(activeInjuries: next));
  }

  /// Removes a temporary [ActiveInjury] by [injuryId] (instant recovery reset).
  Future<bool> removeActiveInjury(String injuryId) async {
    final next = _userProfile.activeInjuries
        .where((i) => i.id != injuryId)
        .toList();
    if (next.length == _userProfile.activeInjuries.length) return false;
    await updateUserProfile(_userProfile.copyWith(activeInjuries: next));
    return true;
  }

  /// Evaluates active temporary injuries for [exerciseId].
  InjuryAdjustment injuryAdjustmentForExercise(String exerciseId) {
    if (_userProfile.activeInjuries.isEmpty) return InjuryAdjustment.none;
    final ex = exerciseById(exerciseId);
    if (ex == null) return InjuryAdjustment.none;
    return InjuryLoadEngine.evaluateExerciseForInjuries(
      ex,
      _userProfile.activeInjuries,
    );
  }

  // ==================== EXERCISES ====================

  Exercise? exerciseById(String id) {
    return ExerciseCatalog.byId[id] ??
        _customExercises.firstWhereOrNull((e) => e.id == id);
  }

  List<Exercise> searchExercises({
    String query = '',
    MuscleGroup? muscle,
    EquipmentType? equipment,
    Set<MuscleGroup>? muscles,
    Set<EquipmentType>? equipments,
  }) {
    final effectiveMuscles = <MuscleGroup>{
      ...?muscles,
      ?muscle,
    };
    final effectiveEquipments = <EquipmentType>{
      ...?equipments,
      ?equipment,
    };
    final trimmed = query.trim();

    final filtered = allExercises.where((ex) {
      if (effectiveMuscles.isNotEmpty) {
        final matchesMuscle = effectiveMuscles.contains(ex.primaryMuscle) ||
            ex.secondaryMuscles.any(effectiveMuscles.contains);
        if (!matchesMuscle) return false;
      }
      if (effectiveEquipments.isNotEmpty &&
          !effectiveEquipments.contains(ex.equipment)) {
        return false;
      }
      return true;
    }).toList();

    if (trimmed.isEmpty) return filtered;

    final scored = <({Exercise ex, double score})>[];
    for (final ex in filtered) {
      final nameMatch = FuzzySearch.match(trimmed, ex.name);
      if (nameMatch != null) {
        scored.add((ex: ex, score: nameMatch.score + 50.0));
        continue;
      }
      final metaHay = '${ex.primaryMuscle.label} ${ex.equipment.label}';
      final metaMatch = FuzzySearch.match(trimmed, metaHay);
      if (metaMatch != null) {
        scored.add((ex: ex, score: metaMatch.score));
      }
    }
    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.map((e) => e.ex).toList();
  }

  Future<Exercise> addCustomExercise({
    required String name,
    required MuscleGroup primaryMuscle,
    List<MuscleGroup> secondaryMuscles = const [],
    required EquipmentType equipment,
    List<String> instructions = const [],
    List<String> formCues = const [],
    String? youtubeVideoInput,
    int defaultRepRangeMin = 8,
    int defaultRepRangeMax = 12,
    bool isUnilateral = false,
    bool isBodyweight = false,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('Exercise name cannot be empty.');
    }
    final sanitizedVideoId = sanitizeYoutubeVideoId(youtubeVideoInput);
    final exercise = Exercise(
      id: 'ex_custom_${_uuid.v4().substring(0, 8)}',
      name: cleanName,
      primaryMuscle: primaryMuscle,
      secondaryMuscles: secondaryMuscles,
      equipment: equipment,
      instructions: instructions,
      formCues: formCues,
      youtubeVideoId: sanitizedVideoId,
      isCustom: true,
      defaultRepRangeMin: defaultRepRangeMin.clamp(1, 50),
      defaultRepRangeMax:
          defaultRepRangeMax.clamp(defaultRepRangeMin.clamp(1, 50), 50),
      isUnilateral: isUnilateral,
      isBodyweight: isBodyweight || equipment == EquipmentType.bodyweight,
    );
    _customExercises = _retainTail(
      [..._customExercises, exercise],
      AppStateSnapshot.maxImportedCustomExercises,
    );
    notifyListeners();
    await _persist();
    return exercise;
  }

  Future<bool> updateCustomExercise(
    Exercise updated, {
    String? youtubeVideoInput,
  }) async {
    final idx = _customExercises.indexWhere((e) => e.id == updated.id);
    if (idx < 0) return false;
    final cleanName = updated.name.trim();
    if (cleanName.isEmpty) return false;
    final sanitizedVideo = youtubeVideoInput != null
        ? sanitizeYoutubeVideoId(youtubeVideoInput)
        : updated.youtubeVideoId;
    final normalized = updated.copyWith(
      name: cleanName,
      youtubeVideoId: sanitizedVideo,
      clearYoutubeVideoId: sanitizedVideo == null,
      isCustom: true,
    );
    _customExercises = [
      ..._customExercises.sublist(0, idx),
      normalized,
      ..._customExercises.sublist(idx + 1),
    ];
    notifyListeners();
    await _persist();
    return true;
  }

  Future<bool> deleteCustomExercise(String exerciseId) async {
    final before = _customExercises.length;
    _customExercises =
        _customExercises.where((e) => e.id != exerciseId).toList();
    if (_customExercises.length == before) return false;
    if (_agentOverrides.containsKey(exerciseId)) {
      final next = Map<String, AgentRecommendationOverride>.of(_agentOverrides)
        ..remove(exerciseId);
      _agentOverrides = next;
    }
    notifyListeners();
    await _persist();
    return true;
  }

  // ==================== ROUTINES & TEMPLATES ====================

  /// Switches the active training routine (e.g., Commercial Gym -> Hotel) while
  /// preserving 100% of historical exercise logs across all routines.
  Future<bool> switchRoutine(String routineId) async {
    if (!_routines.any((r) => r.id == routineId)) return false;
    if (_activeRoutineId == routineId) return true;
    _activeRoutineId = routineId;
    notifyListeners();
    await _persist();
    return true;
  }

  Future<Routine> addCustomRoutine({
    required String name,
    required String description,
    RoutineEnvironment environment = RoutineEnvironment.custom,
    required List<TrainingDayTemplate> days,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('Routine name cannot be empty.');
    }
    final routine = Routine(
      id: 'routine_custom_${_uuid.v4().substring(0, 8)}',
      name: cleanName,
      description: description.trim(),
      environment: environment,
      days: days,
      isCustom: true,
      createdAt: DateTime.now(),
    );
    final nextRoutines = [..._routines, routine];
    if (nextRoutines.length > AppStateSnapshot.maxImportedRoutines) {
      final builtIn = nextRoutines.where((r) => !r.isCustom).toList();
      final customBudget =
          (AppStateSnapshot.maxImportedRoutines - builtIn.length).clamp(0, 200);
      final custom = _retainTail(
        nextRoutines.where((r) => r.isCustom).toList(),
        customBudget,
      );
      _routines = [...builtIn, ...custom];
    } else {
      _routines = nextRoutines;
    }
    notifyListeners();
    await _persist();
    return routine;
  }

  Future<bool> updateRoutine(Routine updated) async {
    final idx = _routines.indexWhere((r) => r.id == updated.id);
    if (idx < 0) return false;
    final cleanName = updated.name.trim();
    if (cleanName.isEmpty) return false;
    _routines = [
      ..._routines.sublist(0, idx),
      updated.copyWith(name: cleanName, description: updated.description.trim()),
      ..._routines.sublist(idx + 1),
    ];
    notifyListeners();
    await _persist();
    return true;
  }

  Future<bool> addTrainingDayToRoutine(
    String routineId,
    TrainingDayTemplate template,
  ) async {
    final idx = _routines.indexWhere((r) => r.id == routineId);
    if (idx < 0) return false;
    final current = _routines[idx];
    final updated = current.copyWith(days: [...current.days, template]);
    _routines = [
      ..._routines.sublist(0, idx),
      updated,
      ..._routines.sublist(idx + 1),
    ];
    notifyListeners();
    await _persist();
    return true;
  }

  Future<bool> updateTrainingDayInRoutine(
    String routineId,
    TrainingDayTemplate updatedDay,
  ) async {
    final rIdx = _routines.indexWhere((r) => r.id == routineId);
    if (rIdx < 0) return false;
    final routine = _routines[rIdx];
    final dIdx = routine.days.indexWhere((d) => d.id == updatedDay.id);
    if (dIdx < 0) return false;
    final nextDays = [
      ...routine.days.sublist(0, dIdx),
      updatedDay,
      ...routine.days.sublist(dIdx + 1),
    ];
    _routines = [
      ..._routines.sublist(0, rIdx),
      routine.copyWith(days: nextDays),
      ..._routines.sublist(rIdx + 1),
    ];
    notifyListeners();
    await _persist();
    return true;
  }

  /// Reorders training days inside a routine via drag-and-drop and persists.
  Future<bool> reorderTrainingDaysInRoutine(
    String routineId,
    int oldIndex,
    int newIndex,
  ) async {
    final rIdx = _routines.indexWhere((r) => r.id == routineId);
    if (rIdx < 0) return false;
    final routine = _routines[rIdx];
    if (routine.days.length < 2) return false;
    var targetIndex = newIndex;
    if (targetIndex > oldIndex) targetIndex -= 1;
    if (oldIndex < 0 ||
        oldIndex >= routine.days.length ||
        targetIndex < 0 ||
        targetIndex >= routine.days.length ||
        oldIndex == targetIndex) {
      return false;
    }
    final nextDays = List<TrainingDayTemplate>.of(routine.days);
    final moved = nextDays.removeAt(oldIndex);
    nextDays.insert(targetIndex, moved);
    _routines = [
      ..._routines.sublist(0, rIdx),
      routine.copyWith(days: nextDays),
      ..._routines.sublist(rIdx + 1),
    ];
    notifyListeners();
    await _persist();
    return true;
  }

  /// Reorders exercises inside the currently active workout session and persists.
  Future<bool> reorderExercisesInActiveSession(
    int oldIndex,
    int newIndex,
  ) async {
    final active = _activeSession;
    if (active == null || active.exercises.length < 2) return false;
    var targetIndex = newIndex;
    if (targetIndex > oldIndex) targetIndex -= 1;
    if (oldIndex < 0 ||
        oldIndex >= active.exercises.length ||
        targetIndex < 0 ||
        targetIndex >= active.exercises.length ||
        oldIndex == targetIndex) {
      return false;
    }
    final nextExercises = List.of(active.exercises);
    final moved = nextExercises.removeAt(oldIndex);
    nextExercises.insert(targetIndex, moved);
    _activeSession = active.copyWith(exercises: nextExercises);
    notifyListeners();
    await _persist();
    return true;
  }

  Future<bool> removeTrainingDayFromRoutine(
    String routineId,
    String dayId,
  ) async {
    final rIdx = _routines.indexWhere((r) => r.id == routineId);
    if (rIdx < 0) return false;
    final routine = _routines[rIdx];
    if (routine.days.length <= 1) return false;
    final nextDays = routine.days.where((d) => d.id != dayId).toList();
    if (nextDays.length == routine.days.length) return false;
    _routines = [
      ..._routines.sublist(0, rIdx),
      routine.copyWith(days: nextDays),
      ..._routines.sublist(rIdx + 1),
    ];
    notifyListeners();
    await _persist();
    return true;
  }

  /// Swaps [fromExerciseId] with [toExerciseId] in a saved routine day template.
  /// Enforces evidence-based compound rest floors (`>=120s` / `>=150s`) and
  /// relocates a swapped-in compound ahead of isolation work when replacing a
  /// late-session isolation.
  Future<bool> applyRoutineExerciseSwap({
    required String routineId,
    required String dayId,
    required String fromExerciseId,
    required String toExerciseId,
  }) async {
    if (fromExerciseId == toExerciseId) return false;
    final toEx = exerciseById(toExerciseId);
    if (toEx == null) return false;
    final fromEx = exerciseById(fromExerciseId);

    final rIdx = _routines.indexWhere((r) => r.id == routineId);
    if (rIdx < 0) return false;
    final routine = _routines[rIdx];
    final dIdx = routine.days.indexWhere((d) => d.id == dayId);
    if (dIdx < 0) return false;
    final day = routine.days[dIdx];
    final eIdx = day.exercises.indexWhere((e) => e.exerciseId == fromExerciseId);
    if (eIdx < 0) return false;
    if (day.exercises.any((e) => e.exerciseId == toExerciseId)) return false;

    final origSlot = day.exercises[eIdx];
    final safeRest = isCompoundExercise(toEx)
        ? math.max(origSlot.restSeconds, recommendedRestSecondsFor(toEx))
        : origSlot.restSeconds;
    final swappedSlot = origSlot.copyWith(
      exerciseId: toExerciseId,
      restSeconds: safeRest,
    );

    final nextExercises = [...day.exercises];
    if (fromEx != null &&
        isCompoundExercise(toEx) &&
        isSingleJointIsolation(fromEx)) {
      nextExercises.removeAt(eIdx);
      final catalogById = {for (final ex in allExercises) ex.id: ex};
      final safeIdx = HypertrophyScienceEngine.computeSafeInsertIndex(
        dayExercises: nextExercises,
        toInsert: toEx,
        catalogById: catalogById,
      );
      nextExercises.insert(safeIdx, swappedSlot);
    } else {
      nextExercises[eIdx] = swappedSlot;
    }

    final nextDays = [...routine.days];
    nextDays[dIdx] = day.copyWith(exercises: nextExercises);

    _routines = [
      ..._routines.sublist(0, rIdx),
      routine.copyWith(days: nextDays),
      ..._routines.sublist(rIdx + 1),
    ];
    notifyListeners();
    await _persist();
    return true;
  }

  bool get hasMissingBuiltInRoutines {
    final existingIds = _routines.map((r) => r.id).toSet();
    return PresetTemplates.builtInRoutines()
        .any((b) => !existingIds.contains(b.id));
  }

  Future<bool> deleteRoutine(String routineId) async {
    if (_routines.length <= 1) return false;
    final target = _routines.firstWhereOrNull((r) => r.id == routineId);
    if (target == null) return false;
    _routines = _routines.where((r) => r.id != routineId).toList();
    if (_activeRoutineId == routineId) {
      _activeRoutineId = _routines.first.id;
    }
    notifyListeners();
    await _persist();
    return true;
  }

  Future<bool> deleteCustomRoutine(String routineId) =>
      deleteRoutine(routineId);

  Future<int> restoreDefaultRoutines() async {
    final existingIds = _routines.map((r) => r.id).toSet();
    final missing = PresetTemplates.builtInRoutines()
        .where((b) => !existingIds.contains(b.id))
        .toList();
    if (missing.isEmpty) return 0;
    _routines = [..._routines, ...missing];
    notifyListeners();
    await _persist();
    return missing.length;
  }

  /// Restores a previously deleted routine at [index] (or appends if out of range)
  /// and optionally restores [restoreActiveRoutineId].
  Future<bool> restoreRoutine(
    Routine routine, {
    int? index,
    String? restoreActiveRoutineId,
  }) async {
    if (_routines.any((r) => r.id == routine.id)) return false;
    final next = [..._routines];
    final insertIdx =
        index != null ? index.clamp(0, next.length) : next.length;
    next.insert(insertIdx, routine);
    _routines = next;
    if (restoreActiveRoutineId != null &&
        _routines.any((r) => r.id == restoreActiveRoutineId)) {
      _activeRoutineId = restoreActiveRoutineId;
    }
    notifyListeners();
    await _persist();
    return true;
  }

  /// Inserts a training day into [routineId] at [index] (or appends if omitted).
  Future<bool> insertTrainingDayInRoutine(
    String routineId,
    TrainingDayTemplate day, {
    int? index,
  }) async {
    final rIdx = _routines.indexWhere((r) => r.id == routineId);
    if (rIdx < 0) return false;
    final routine = _routines[rIdx];
    if (routine.days.any((d) => d.id == day.id)) return false;
    final nextDays = [...routine.days];
    final insertIdx =
        index != null ? index.clamp(0, nextDays.length) : nextDays.length;
    nextDays.insert(insertIdx, day);
    _routines = [
      ..._routines.sublist(0, rIdx),
      routine.copyWith(days: nextDays),
      ..._routines.sublist(rIdx + 1),
    ];
    notifyListeners();
    await _persist();
    return true;
  }

  /// Reorders training days in [routineId] according to the exact permutation [dayIds].
  Future<bool> reorderTrainingDaysByIds(
    String routineId,
    List<String> dayIds,
  ) async {
    final rIdx = _routines.indexWhere((r) => r.id == routineId);
    if (rIdx < 0) return false;
    final routine = _routines[rIdx];
    if (dayIds.length != routine.days.length) return false;
    final byId = {for (final d in routine.days) d.id: d};
    if (dayIds.toSet().length != routine.days.length) return false;
    final reordered = <TrainingDayTemplate>[];
    for (final id in dayIds) {
      final day = byId[id];
      if (day == null) return false;
      reordered.add(day);
    }
    _routines = [
      ..._routines.sublist(0, rIdx),
      routine.copyWith(days: reordered),
      ..._routines.sublist(rIdx + 1),
    ];
    notifyListeners();
    await _persist();
    return true;
  }

  // ==================== ML PREDICTIONS & HISTORY ====================

  /// Returns all historical workout sessions that included [exerciseId],
  /// across ALL routines (sorted newest first).
  List<WorkoutSession> historyForExercise(String exerciseId) {
    final matching = _sessions
        .where((s) => s.exercises.any((e) => e.exerciseId == exerciseId))
        .toList()
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return matching;
  }

  double? get _currentUserBodyWeightKg =>
      bodyMetricTrend.latest?.weightKg ?? physiqueTargets.targetWeightKg;

  /// Computes the underlying ML/historical baseline prediction ignoring any
  /// active agent override (used by [AgentController] for ±25% safety checks).
  SetPrediction predictBaselineForExercise(
    String exerciseId, {
    int? desiredReps,
    DateTime? now,
  }) {
    final exercise = exerciseById(exerciseId);
    if (exercise == null) {
      return SetPrediction(
        exerciseId: exerciseId,
        recommendedWeightKg: 0.0,
        recommendedReps: desiredReps ?? 8,
        desiredReps: desiredReps ?? 8,
        estimated1RmKg: 0.0,
        completionProbability: 0.5,
        fatigueScore: 0.0,
        deloadRecommended: false,
        modelConfidence: 0.0,
        dataPointsUsed: 0,
        rationale: 'Unknown exercise "$exerciseId".',
        source: PredictionSource.coldStart,
      );
    }
    return _engine.predict(
      exercise: exercise,
      sessions: _sessions,
      desiredReps: desiredReps,
      aggressiveness: _aggressiveness,
      activeOverride: null,
      userBodyWeightKg: _currentUserBodyWeightKg,
      baseWeightKg: _engineBaseWeightArg(exercise),
      now: now,
    );
  }

  SetPrediction predictForExercise(
    String exerciseId, {
    int? desiredReps,
    DateTime? now,
  }) {
    final exercise = exerciseById(exerciseId);
    if (exercise == null) {
      return SetPrediction(
        exerciseId: exerciseId,
        recommendedWeightKg: 0.0,
        recommendedReps: desiredReps ?? 8,
        desiredReps: desiredReps ?? 8,
        estimated1RmKg: 0.0,
        completionProbability: 0.5,
        fatigueScore: 0.0,
        deloadRecommended: false,
        modelConfidence: 0.0,
        dataPointsUsed: 0,
        rationale: 'Unknown exercise "$exerciseId".',
        source: PredictionSource.coldStart,
      );
    }
    final basePrediction = _engine.predict(
      exercise: exercise,
      sessions: _sessions,
      desiredReps: desiredReps,
      aggressiveness: _aggressiveness,
      activeOverride: _agentOverrides[exerciseId],
      userBodyWeightKg: _currentUserBodyWeightKg,
      activeInjuries: _userProfile.activeInjuries,
      baseWeightKg: _engineBaseWeightArg(exercise),
      now: now,
    );
    if (basePrediction.dataPointsUsed == 0 &&
        basePrediction.source == PredictionSource.coldStart) {
      final activeLog = _activeSession?.exercises
          .firstWhereOrNull((e) => e.exerciseId == exerciseId);
      final swappedFromId = activeLog?.swappedFromExerciseId;
      if (swappedFromId != null && swappedFromId.isNotEmpty) {
        return predictBackupForExercise(
          fromExerciseId: swappedFromId,
          toExerciseId: exerciseId,
          desiredReps: desiredReps,
          now: now,
        );
      }
    }
    return basePrediction;
  }

  /// Evaluates a busy-gym backup exercise using its full historical ML
  /// progression when history exists, or a conservative cross-exercise
  /// equipment-ratio transfer from [fromExerciseId] when the backup has zero
  /// logged sessions yet.
  SetPrediction predictBackupForExercise({
    required String fromExerciseId,
    required String toExerciseId,
    int? desiredReps,
    DateTime? now,
  }) {
    final target = exerciseById(toExerciseId);
    if (target == null) {
      return predictForExercise(
        toExerciseId,
        desiredReps: desiredReps,
        now: now,
      );
    }

    final bwKg = _currentUserBodyWeightKg;
    final direct = _engine.predict(
      exercise: target,
      sessions: _sessions,
      desiredReps: desiredReps,
      aggressiveness: _aggressiveness,
      activeOverride: _agentOverrides[toExerciseId],
      userBodyWeightKg: bwKg,
      activeInjuries: _userProfile.activeInjuries,
      baseWeightKg: _engineBaseWeightArg(target),
      now: now,
    );
    if (direct.dataPointsUsed > 0 ||
        direct.source == PredictionSource.agentOverride) {
      return direct;
    }

    final source = exerciseById(fromExerciseId);
    if (source == null ||
        source.isBodyweight ||
        target.isBodyweight ||
        target.primaryMuscle != source.primaryMuscle ||
        (isCompoundExercise(source) && !isCompoundExercise(target)) ||
        target.equipment == EquipmentType.band ||
        target.equipment == EquipmentType.cardioMachine ||
        source.equipment == EquipmentType.band ||
        source.equipment == EquipmentType.cardioMachine) {
      return direct;
    }

    final sourcePred = _engine.predict(
      exercise: source,
      sessions: _sessions,
      desiredReps: desiredReps,
      aggressiveness: _aggressiveness,
      activeOverride: _agentOverrides[fromExerciseId],
      userBodyWeightKg: bwKg,
      baseWeightKg: _engineBaseWeightArg(source),
      now: now,
    );
    if (sourcePred.dataPointsUsed == 0 || sourcePred.estimated1RmKg <= 0) {
      return direct;
    }

    final ratio =
        _equipmentTransferRatio(source.equipment, target.equipment);
    final transferred1Rm =
        (sourcePred.estimated1RmKg * ratio).clamp(0.0, 600.0);
    final reps = (desiredReps ?? target.defaultRepRangeMin).clamp(1, 50);
    final rawWeight = transferred1Rm / (1.0 + reps / 30.0);
    var snappedWeight = rawWeight <= 0
        ? 0.0
        : _engine.snapWeightKg(
            rawWeight,
            target,
            baseWeightKg: _engineBaseWeightArg(target),
          );

    final injuryAdj = _userProfile.activeInjuries.isEmpty
        ? InjuryAdjustment.none
        : InjuryLoadEngine.evaluateExerciseForInjuries(
            target,
            _userProfile.activeInjuries,
          );
    if (injuryAdj.isAffected && snappedWeight > 0) {
      snappedWeight = _engine.snapWeightKg(
        snappedWeight * injuryAdj.loadMultiplier,
        target,
        baseWeightKg: _engineBaseWeightArg(target),
      );
    }

    return SetPrediction(
      exerciseId: target.id,
      recommendedWeightKg: snappedWeight,
      recommendedReps: reps,
      desiredReps: reps,
      estimated1RmKg: double.parse(transferred1Rm.toStringAsFixed(1)),
      completionProbability: 0.84,
      fatigueScore: sourcePred.fatigueScore,
      deloadRecommended:
          sourcePred.deloadRecommended || injuryAdj.avoidRecommended,
      modelConfidence: (sourcePred.modelConfidence * 0.65).clamp(0.35, 0.72),
      dataPointsUsed: 0,
      rationale: injuryAdj.isAffected
          ? '${injuryAdj.headline} — AI Coach: estimated from ${source.name} history'
          : 'AI Coach: estimated from ${source.name} history',
      source: PredictionSource.priorBlend,
      injuryAdjustment: injuryAdj.isAffected ? injuryAdj : null,
    );
  }

  /// Computes the peer-reviewed hypertrophy, fractional weekly volume,
  /// phase-aware cut/bulk directive, strategic deload status, and daily
  /// nutrition/ergogenics report for the current store state.
  HypertrophyScienceReport computeScienceInsights({DateTime? now}) {
    final latestMetric = _latestBodyMetricWithBodyFat();
    final trajectory = computeCalorieTrajectory(now: now);
    return _scienceEngine.generateReport(
      activeRoutine: activeRoutine,
      sessions: _sessions,
      catalog: allExercises,
      userProfile: _userProfile,
      rawTrainingPhase: _trainingPhase,
      latestBodyMetric: latestMetric,
      subgroupBiases: _subgroupBiases,
      ignoredSubgroups: _ignoredSubgroups,
      maxSetsPerDay: _maxSetsPerDay,
      maxSessionMinutes: _maxSessionMinutes,
      effectiveTdeeKcal: trajectory.learnedMaintenanceKcal,
      isAdaptiveTdeeCalibrated: trajectory.isCalibrated,
      now: now,
    );
  }

  BodyMetricEntry? _latestBodyMetricWithBodyFat() {
    var latestMetric = bodyMetricTrend.latest;
    if (latestMetric != null && latestMetric.bodyFatPercent == null) {
      final sortedMetrics = [..._bodyMetrics]
        ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
      final latestWithBf = sortedMetrics.lastWhereOrNull(
        (m) => m.bodyFatPercent != null && m.bodyFatPercent!.isFinite,
      );
      if (latestWithBf != null) {
        latestMetric = latestMetric.copyWith(
          bodyFatPercent: latestWithBf.bodyFatPercent,
        );
      }
    }
    return latestMetric;
  }

  static double _equipmentTransferRatio(
    EquipmentType from,
    EquipmentType to,
  ) {
    if (from == to) return 0.85;
    if (from == EquipmentType.barbell && to == EquipmentType.dumbbell) {
      return 0.40;
    }
    if (from == EquipmentType.barbell && to == EquipmentType.machine) {
      return 0.85;
    }
    if (from == EquipmentType.barbell && to == EquipmentType.cable) {
      return 0.70;
    }
    if (from == EquipmentType.barbell && to == EquipmentType.kettlebell) {
      return 0.35;
    }
    if (from == EquipmentType.dumbbell && to == EquipmentType.barbell) {
      return 2.20;
    }
    const factor = <EquipmentType, double>{
      EquipmentType.barbell: 1.0,
      EquipmentType.machine: 0.85,
      EquipmentType.cable: 0.70,
      EquipmentType.dumbbell: 0.40,
      EquipmentType.kettlebell: 0.35,
    };
    final srcF = factor[from] ?? 0.75;
    final dstF = factor[to] ?? 0.75;
    return ((dstF / srcF) * 0.90).clamp(0.25, 2.5);
  }

  RepAdjustmentPreview previewRepChange({
    required String exerciseId,
    required int fromReps,
    required int toReps,
    double? currentWeightKg,
    DateTime? now,
  }) {
    final exercise = exerciseById(exerciseId);
    if (exercise == null) {
      return RepAdjustmentPreview(
        exerciseId: exerciseId,
        fromReps: fromReps,
        toReps: toReps,
        fromWeightKg: currentWeightKg ?? 0.0,
        toWeightKg: currentWeightKg ?? 0.0,
        weightDeltaKg: 0.0,
        percentChange: 0.0,
        completionProbability: 0.5,
        rationale: 'Unknown exercise "$exerciseId".',
      );
    }
    final bwKg = _currentUserBodyWeightKg;
    final activeLog = _activeSession?.exercises
        .firstWhereOrNull((e) => e.exerciseId == exerciseId);
    final swappedFromId = activeLog?.swappedFromExerciseId;
    if (swappedFromId != null && swappedFromId.isNotEmpty) {
      final directCheck = _engine.predict(
        exercise: exercise,
        sessions: _sessions,
        desiredReps: fromReps,
        aggressiveness: _aggressiveness,
        activeOverride: _agentOverrides[exerciseId],
        userBodyWeightKg: bwKg,
        baseWeightKg: _engineBaseWeightArg(exercise),
        now: now,
      );
      if (directCheck.dataPointsUsed == 0 &&
          directCheck.source == PredictionSource.coldStart) {
        final fromPred = predictBackupForExercise(
          fromExerciseId: swappedFromId,
          toExerciseId: exerciseId,
          desiredReps: fromReps,
          now: now,
        );
        final toPred = predictBackupForExercise(
          fromExerciseId: swappedFromId,
          toExerciseId: exerciseId,
          desiredReps: toReps,
          now: now,
        );
        final baseW = currentWeightKg ?? fromPred.recommendedWeightKg;
        final delta =
            double.parse((toPred.recommendedWeightKg - baseW).toStringAsFixed(2));
        final pct = baseW > 0
            ? double.parse(((delta / baseW) * 100.0).toStringAsFixed(1))
            : 0.0;
        return RepAdjustmentPreview(
          exerciseId: exerciseId,
          fromReps: fromReps,
          toReps: toReps,
          fromWeightKg: baseW,
          toWeightKg: toPred.recommendedWeightKg,
          weightDeltaKg: delta,
          percentChange: pct,
          completionProbability: toPred.completionProbability,
          rationale: toPred.rationale,
        );
      }
    }
    return _engine.previewRepAdjustment(
      exercise: exercise,
      sessions: _sessions,
      fromReps: fromReps,
      toReps: toReps,
      currentWeightKg: currentWeightKg,
      aggressiveness: _aggressiveness,
      activeOverride: _agentOverrides[exerciseId],
      userBodyWeightKg: bwKg,
      baseWeightKg: _engineBaseWeightArg(exercise),
      now: now,
    );
  }

  /// Stability-first ML audit of [routine] against all logged workout history.
  RoutineEvolutionReport evaluateRoutineEvolution(
    Routine routine, {
    DateTime? now,
    int minTenureDays = 105,
  }) {
    return _routineEvolutionEngine.evaluateRoutine(
      routine: routine,
      sessions: _sessions,
      catalog: allExercises,
      subgroupBiases: _subgroupBiases,
      ignoredSubgroups: _ignoredSubgroups,
      excludedPatterns: _userProfile.excludedPatterns.toSet(),
      excludedExerciseIds: _userProfile.excludedExerciseIds.toSet(),
      activeInjuries: _userProfile.activeInjuries,
      phase: TrainingPhaseType.parse(_trainingPhase),
      minTenureDays: minTenureDays,
      now: now,
    );
  }

  /// Stability-first ML audit of [activeRoutine] against all logged workout history.
  RoutineEvolutionReport evaluateActiveRoutineEvolution({
    DateTime? now,
    int minTenureDays = 105,
  }) {
    return evaluateRoutineEvolution(
      activeRoutine,
      now: now,
      minTenureDays: minTenureDays,
    );
  }

  /// Consistency-first 90-day ML readiness plan for [day] at workout start.
  DayWorkoutAdjustmentPlan planDayAdjustments(
    TrainingDayTemplate day, {
    DateTime? now,
    int recentWindowDays = 90,
  }) {
    return _routineEvolutionEngine.planDayAdjustments(
      dayTemplate: day,
      sessions: _sessions,
      catalog: allExercises,
      recentWindowDays: recentWindowDays,
      userBodyWeightKg: _currentUserBodyWeightKg,
      trainingPhase: TrainingPhaseType.parse(_trainingPhase),
      activeInjuries: _userProfile.activeInjuries,
      exerciseBaseWeightsKg: _exerciseBaseWeightsKg,
      now: now,
    );
  }

  /// Returns the user's exact last completed working session weight & reps for
  /// [exerciseId] (ignoring warm-up sets), or `(0.0, fallbackReps, false)` when
  /// no completed working history exists.
  ({double weightKg, int reps, bool hasHistory}) previousWorkoutNumbersFor(
    String exerciseId, {
    int fallbackReps = 10,
  }) {
    final safeFallbackReps = fallbackReps.clamp(1, 50);
    final history = historyForExercise(exerciseId); // sorted newest first
    for (final session in history) {
      final log = session.exercises
          .firstWhereOrNull((e) => e.exerciseId == exerciseId);
      if (log == null) continue;
      final working = log.sets
          .where((s) => !s.isWarmup && s.completed)
          .toList(growable: false);
      if (working.isEmpty) continue;

      // Filter out lighter ramp-up / drop sets (< 75% of the session's top
      // multi-rep working weight) so FitNotes CSV imports that log warm-up
      // pyramids (e.g. 97×8, 147×5, 197×3, 237×12, 247×9) never return a
      // warm-up set as the user's previous working weight.
      final weighted = working
          .where((s) => s.weightKg.isFinite && s.weightKg > 0)
          .toList(growable: false);
      if (weighted.isEmpty) {
        final repCounts = <int, int>{};
        for (final s in working) {
          final r = s.effectiveReps.clamp(1, 50);
          repCounts[r] = (repCounts[r] ?? 0) + 1;
        }
        final modalReps = repCounts.entries
            .reduce((a, b) =>
                a.value > b.value || (a.value == b.value && a.key >= b.key)
                    ? a
                    : b)
            .key;
        return (weightKg: 0.0, reps: modalReps, hasHistory: true);
      }

      final multiRepWeighted = weighted
          .where((s) => s.effectiveReps >= 3)
          .toList(growable: false);
      final pool = multiRepWeighted.isNotEmpty ? multiRepWeighted : weighted;
      var maxWeight = 0.0;
      for (final s in pool) {
        if (s.weightKg > maxWeight) maxWeight = s.weightKg;
      }
      final topZone = pool
          .where((s) => s.weightKg >= maxWeight * 0.75)
          .toList(growable: false);

      // Among top-zone working sets, pick the heaviest working set (breaking
      // weight ties by highest completed reps).
      var bestSet = topZone.first;
      for (final s in topZone.skip(1)) {
        if (s.weightKg > bestSet.weightKg ||
            (s.weightKg == bestSet.weightKg &&
                s.effectiveReps > bestSet.effectiveReps)) {
          bestSet = s;
        }
      }
      return (
        weightKg: bestSet.weightKg.clamp(0.0, 500.0),
        reps: bestSet.effectiveReps.clamp(1, 50),
        hasHistory: true,
      );
    }
    return (weightKg: 0.0, reps: safeFallbackReps, hasHistory: false);
  }

  TrainingDayTemplate? _findDayTemplateForSession(WorkoutSession session) {
    final routine = _routines.firstWhereOrNull((r) => r.id == session.routineId);
    final day = routine?.days
        .firstWhereOrNull((d) => d.id == session.trainingDayId);
    if (day != null) return day;
    for (final r in _routines) {
      final match =
          r.days.firstWhereOrNull((d) => d.id == session.trainingDayId);
      if (match != null) return match;
    }
    return null;
  }

  /// Globally enables or disables AI recommendations (persisted).
  ///
  /// When disabled during an active workout, immediately reverts all
  /// uncompleted working sets to exact previous workout numbers (leaving
  /// completed sets and warm-up sets untouched) and hides the AI adjustment
  /// plan. When re-enabled, refreshes uncompleted working sets back to AI
  /// baseline and recomputes [activeDayAdjustmentPlan].
  Future<void> setAiRecommendationsEnabled(bool enabled) async {
    if (_aiRecommendationsEnabled == enabled && _activeSession == null) {
      return;
    }
    _aiRecommendationsEnabled = enabled;

    final session = _activeSession;
    if (session != null) {
      final dayTemplate = _findDayTemplateForSession(session);
      final nextAnchors = Map<String, ({double weightKg, int reps})>.of(
        _activeSessionAnchors,
      );

      if (!enabled) {
        final updatedLogs = <WorkoutExerciseLog>[];
        for (final log in session.exercises) {
          final prev = previousWorkoutNumbersFor(
            log.exerciseId,
            fallbackReps: log.desiredReps,
          );
          final targetWeight = prev.weightKg;
          final targetReps = prev.reps;
          final updatedSets = log.sets.map((s) {
            if (s.completed || s.isWarmup) return s;
            return s.copyWith(
              weightKg: targetWeight,
              targetReps: targetReps,
              predictedWeightKg: targetWeight,
              predictedReps: targetReps,
            );
          }).toList();
          updatedLogs.add(
            log.copyWith(
              desiredReps: targetReps,
              sets: updatedSets,
            ),
          );
          nextAnchors[log.exerciseId] =
              (weightKg: targetWeight, reps: targetReps);
        }
        _activeSession = session.copyWith(exercises: updatedLogs);
        _activeSessionAnchors = nextAnchors;
        _activeSessionSetTargets = {};
        _activeDayAdjustmentPlan = null;
        _activeDayAdjustmentsApplied = false;
      } else {
        _activeSessionAiDisabledExerciseIds = {};
        final dayPlan = dayTemplate != null
            ? planDayAdjustments(dayTemplate, now: session.startedAt)
            : null;
        final adjById = {
          for (final a in dayPlan?.adjustments ?? const <ExerciseDayAdjustment>[])
            a.exerciseId: a,
        };
        final nextSetTargets = <String, List<SequentialSetTarget>>{};
        final updatedLogs = <WorkoutExerciseLog>[];
        for (var idx = 0; idx < session.exercises.length; idx++) {
          final log = session.exercises[idx];
          final exercise = exerciseById(log.exerciseId);
          final hasOverride = _agentOverrides.containsKey(log.exerciseId);
          final adj = adjById[log.exerciseId];
          final templateSlot = dayTemplate?.exercises
              .firstWhereOrNull((e) => e.exerciseId == log.exerciseId);
          final double targetWeight;
          final int targetReps;
          SetPrediction? aiPred;
          if (hasOverride || adj == null) {
            aiPred = predictForExercise(
              log.exerciseId,
              desiredReps: log.desiredReps,
              now: session.startedAt,
            );
            targetWeight = aiPred.recommendedWeightKg;
            targetReps = aiPred.recommendedReps;
          } else {
            targetWeight = adj.currentWeightKg.isFinite
                ? adj.currentWeightKg.clamp(0.0, 500.0)
                : 0.0;
            targetReps = adj.currentReps.clamp(1, 50);
          }

          List<SequentialSetTarget>? seqTargets;
          if (exercise != null) {
            final workingCount = log.sets.where((s) => !s.isWarmup).length;
            final restSecs = log.sets
                    .firstWhereOrNull((s) => !s.isWarmup)
                    ?.restSeconds ??
                templateSlot?.restSeconds ??
                90;
            final prior = _priorMusclesBeforeIndex(session.exercises, idx);
            seqTargets = _buildSequentialTargetsForExercise(
              exercise: exercise,
              setCount: workingCount > 0 ? workingCount : 1,
              set1WeightKg: targetWeight,
              targetReps: targetReps,
              restSeconds: restSecs,
              exerciseOrderIndex: idx,
              priorPrimaryMuscles: prior.primary,
              priorSynergistMuscles: prior.synergist,
              priorDirectSubgroups: prior.directSubgroups,
              priorSynergistSubgroups: prior.synergistSubgroups,
              aiPrediction: aiPred,
              dayAdjustment: adj,
              now: session.startedAt,
            );
            nextSetTargets[log.exerciseId] = seqTargets;
          }

          final updatedSets = _applySequentialTargetsToSets(
            log.sets,
            targets: seqTargets,
            fallbackWeightKg: targetWeight,
            fallbackReps: targetReps,
          );
          updatedLogs.add(
            log.copyWith(
              desiredReps: targetReps,
              sets: updatedSets,
            ),
          );
          nextAnchors[log.exerciseId] =
              (weightKg: targetWeight, reps: targetReps);
        }
        _activeSession = session.copyWith(exercises: updatedLogs);
        _activeSessionAnchors = nextAnchors;
        _activeSessionSetTargets = nextSetTargets;
        _activeDayAdjustmentPlan = dayPlan;
        _activeDayAdjustmentsApplied = false;
      }
    }

    notifyListeners();
    await _persist();
  }

  ({
    Set<MuscleGroup> primary,
    Set<MuscleGroup> synergist,
    Set<MuscleSubgroup> directSubgroups,
    Set<MuscleSubgroup> synergistSubgroups,
  }) _priorMusclesBeforeIndex(
    List<WorkoutExerciseLog> exercises,
    int index,
  ) {
    final primary = <MuscleGroup>{};
    final synergist = <MuscleGroup>{};
    final directSub = <MuscleSubgroup>{};
    final synSub = <MuscleSubgroup>{};
    for (var i = 0; i < index && i < exercises.length; i++) {
      final ex = exerciseById(exercises[i].exerciseId);
      if (ex == null || ex.primaryMuscle == MuscleGroup.cardio) continue;
      primary.add(ex.primaryMuscle);
      synergist.addAll(ex.secondaryMuscles);
      final prof = subgroupsForExercise(ex);
      directSub.addAll(prof.directSubgroups);
      synSub.addAll(prof.synergistSubgroups);
    }
    return (
      primary: primary,
      synergist: synergist,
      directSubgroups: directSub,
      synergistSubgroups: synSub,
    );
  }

  List<SequentialSetTarget> _buildSequentialTargetsForExercise({
    required Exercise exercise,
    required int setCount,
    required double set1WeightKg,
    required int targetReps,
    required int restSeconds,
    required int exerciseOrderIndex,
    required Set<MuscleGroup> priorPrimaryMuscles,
    required Set<MuscleGroup> priorSynergistMuscles,
    required Set<MuscleSubgroup> priorDirectSubgroups,
    required Set<MuscleSubgroup> priorSynergistSubgroups,
    SetPrediction? aiPrediction,
    ExerciseDayAdjustment? dayAdjustment,
    required DateTime now,
  }) {
    final pred = aiPrediction ??
        predictForExercise(
          exercise.id,
          desiredReps: targetReps,
          now: now,
        );
    final isDeload = pred.deloadRecommended ||
        dayAdjustment?.action == DayAdjustmentAction.fatigueDeload;
    return _engine.predictWorkingSetSequence(
      exercise: exercise,
      sessions: _sessions,
      setCount: setCount.clamp(1, 12),
      set1WeightKg: set1WeightKg,
      targetReps: targetReps,
      restSeconds: restSeconds,
      exerciseOrderIndex: exerciseOrderIndex,
      priorPrimaryMuscles: priorPrimaryMuscles,
      priorSynergistMuscles: priorSynergistMuscles,
      priorDirectSubgroups: priorDirectSubgroups,
      priorSynergistSubgroups: priorSynergistSubgroups,
      estimated1RmKg: pred.estimated1RmKg > 0 ? pred.estimated1RmKg : null,
      personalizedSlope: pred.personalizedSlope,
      fatigueScore: pred.fatigueScore,
      isDeload: isDeload,
      activeInjuries: _userProfile.activeInjuries,
      baseWeightKg: _engineBaseWeightArg(exercise),
      now: now,
    );
  }

  List<SetEntry> _applySequentialTargetsToSets(
    List<SetEntry> sets, {
    required List<SequentialSetTarget>? targets,
    required double fallbackWeightKg,
    required int fallbackReps,
  }) {
    var workingIdx = 0;
    return sets.map((s) {
      if (s.isWarmup) return s;
      final currentWorkingIdx = workingIdx++;
      if (s.completed) return s;
      final seq = (targets != null && currentWorkingIdx < targets.length)
          ? targets[currentWorkingIdx]
          : null;
      final w = seq?.weightKg ?? fallbackWeightKg;
      final r = seq?.targetReps ?? fallbackReps;
      return s.copyWith(
        weightKg: w,
        targetReps: r,
        predictedWeightKg: w,
        predictedReps: r,
      );
    }).toList();
  }

  /// Toggles AI recommendations on or off for a single [exerciseId] inside the
  /// active workout, reverting uncompleted working sets to exact previous
  /// workout numbers when disabled or restoring AI sequential set targets when
  /// enabled.
  Future<void> toggleActiveExerciseAi(String exerciseId, bool enabled) async {
    final session = _activeSession;
    if (session == null) return;
    final idx =
        session.exercises.indexWhere((e) => e.exerciseId == exerciseId);
    if (idx < 0) return;

    final nextDisabled = Set<String>.of(_activeSessionAiDisabledExerciseIds);
    if (enabled) {
      nextDisabled.remove(exerciseId);
    } else {
      nextDisabled.add(exerciseId);
    }
    _activeSessionAiDisabledExerciseIds = nextDisabled;

    final log = session.exercises[idx];
    final exercise = exerciseById(exerciseId);
    final double targetWeight;
    final int targetReps;
    List<SequentialSetTarget>? seqTargets;

    if (!enabled) {
      final prev = previousWorkoutNumbersFor(
        exerciseId,
        fallbackReps: log.desiredReps,
      );
      targetWeight = prev.weightKg;
      targetReps = prev.reps;
      final nextSeq = Map<String, List<SequentialSetTarget>>.of(
        _activeSessionSetTargets,
      )..remove(exerciseId);
      _activeSessionSetTargets = nextSeq;
    } else {
      final templateSlot = _findDayTemplateForSession(session)
          ?.exercises
          .firstWhereOrNull((e) => e.exerciseId == exerciseId);
      final adj = _activeDayAdjustmentPlan?.adjustments
          .firstWhereOrNull((a) => a.exerciseId == exerciseId);
      SetPrediction? aiPred;
      if (!_agentOverrides.containsKey(exerciseId) && adj != null) {
        final rawWeight = _activeDayAdjustmentsApplied && adj.hasChange
            ? adj.recommendedWeightKg
            : adj.currentWeightKg;
        final rawReps = _activeDayAdjustmentsApplied && adj.hasChange
            ? adj.recommendedReps
            : adj.currentReps;
        targetWeight = rawWeight.isFinite ? rawWeight.clamp(0.0, 500.0) : 0.0;
        targetReps = rawReps.clamp(1, 50);
      } else {
        final desiredReps = templateSlot?.targetReps ?? log.desiredReps;
        aiPred = predictForExercise(
          exerciseId,
          desiredReps: desiredReps,
          now: session.startedAt,
        );
        targetWeight = aiPred.recommendedWeightKg;
        targetReps = aiPred.recommendedReps;
      }

      if (exercise != null) {
        final prior = _priorMusclesBeforeIndex(session.exercises, idx);
        final workingCount = log.sets.where((s) => !s.isWarmup).length;
        final restSecs = log.sets
                .firstWhereOrNull((s) => !s.isWarmup)
                ?.restSeconds ??
            templateSlot?.restSeconds ??
            90;
        seqTargets = _buildSequentialTargetsForExercise(
          exercise: exercise,
          setCount: workingCount > 0 ? workingCount : 1,
          set1WeightKg: targetWeight,
          targetReps: targetReps,
          restSeconds: restSecs,
          exerciseOrderIndex: idx,
          priorPrimaryMuscles: prior.primary,
          priorSynergistMuscles: prior.synergist,
          priorDirectSubgroups: prior.directSubgroups,
          priorSynergistSubgroups: prior.synergistSubgroups,
          aiPrediction: aiPred,
          dayAdjustment: adj,
          now: session.startedAt,
        );
        _activeSessionSetTargets = {
          ..._activeSessionSetTargets,
          exerciseId: seqTargets,
        };
      }
    }

    final updatedSets = _applySequentialTargetsToSets(
      log.sets,
      targets: seqTargets,
      fallbackWeightKg: targetWeight,
      fallbackReps: targetReps,
    );

    final updatedLogs = [...session.exercises];
    updatedLogs[idx] = log.copyWith(
      desiredReps: targetReps,
      sets: updatedSets,
    );
    _activeSession = session.copyWith(exercises: updatedLogs);
    _activeSessionAnchors = {
      ..._activeSessionAnchors,
      exerciseId: (weightKg: targetWeight, reps: targetReps),
    };
    notifyListeners();
    await _persist();
  }

  /// Preserves any completed warm-up sets and proportionally re-scales
  /// uncompleted warm-up sets when working weight/reps change, ensuring every
  /// uncompleted warm-up load stays strictly below [nextWorkingWeightKg] and
  /// respects equipment increments / barbell 20 kg floor.
  List<SetEntry> _rescaleUncompletedWarmups(
    List<SetEntry> sets, {
    required Exercise? exercise,
    required double oldWorkingWeightKg,
    required double nextWorkingWeightKg,
    required int nextWorkingReps,
  }) {
    if (exercise == null) return sets;
    final hasUncompletedWarmup = sets.any((s) => s.isWarmup && !s.completed);
    if (!hasUncompletedWarmup) return sets;

    final out = <SetEntry>[];
    var lastUncompletedWarmupWeight = -1.0;

    for (final s in sets) {
      if (!s.isWarmup || s.completed) {
        out.add(s);
        continue;
      }
      if (exercise.isBodyweight) {
        final scaledReps = (nextWorkingReps * 0.45).round().clamp(4, 50);
        out.add(
          s.copyWith(
            targetReps: scaledReps,
            predictedReps: scaledReps,
          ),
        );
        continue;
      }
      final baseArg = _engineBaseWeightArg(exercise);
      final minFloor = baseArg ??
          (exercise.equipment == EquipmentType.barbell ? 20.0 : 0.0);
      if (nextWorkingWeightKg <= 0 ||
          (minFloor > 0 && nextWorkingWeightKg <= minFloor)) {
        continue;
      }
      final ratio = oldWorkingWeightKg > 0
          ? (s.weightKg / oldWorkingWeightKg).clamp(0.30, 0.90)
          : 0.60;
      var raw = nextWorkingWeightKg * ratio;
      if (minFloor > 0 && raw < minFloor) {
        raw = minFloor;
      }
      var snapped = _engine.snapWeightKg(
        raw,
        exercise,
        baseWeightKg: baseArg,
      );
      if (snapped >= nextWorkingWeightKg) {
        final steppedDown = _engine.stepDownWeightKg(
          nextWorkingWeightKg,
          exercise,
          baseWeightKg: baseArg,
        );
        if (steppedDown <= 0 ||
            steppedDown >= nextWorkingWeightKg ||
            (minFloor > 0 && steppedDown < minFloor)) {
          continue;
        }
        snapped = steppedDown;
      }
      if (snapped <= lastUncompletedWarmupWeight) continue;
      lastUncompletedWarmupWeight = snapped;
      out.add(
        s.copyWith(
          weightKg: snapped,
          predictedWeightKg: snapped,
        ),
      );
    }

    return [
      for (var i = 0; i < out.length; i++) out[i].copyWith(setNumber: i + 1),
    ];
  }

  // ==================== ACTIVE WORKOUT SESSION ====================

  /// Starts a new live workout session from a [TrainingDayTemplate],
  /// seeding non-overridden exercises at their 90-day consistent baseline (or
  /// exact previous workout numbers when [aiRecommendationsEnabled] is false),
  /// prepending science- and AI-prescribed warm-up ramp sets with rest
  /// intervals, applying sequential set-by-set fatigue targets in AI mode, and
  /// computing [activeDayAdjustmentPlan] when AI is enabled.
  Future<WorkoutSession> startWorkout(
    TrainingDayTemplate dayTemplate, {
    String? routineId,
    DateTime? now,
  }) async {
    final clock = now ?? DateTime.now();
    final dayPlan = _aiRecommendationsEnabled
        ? planDayAdjustments(
            dayTemplate,
            now: clock,
          )
        : null;
    final adjById = {
      for (final a in dayPlan?.adjustments ?? const <ExerciseDayAdjustment>[])
        a.exerciseId: a,
    };
    final anchors = <String, ({double weightKg, int reps})>{};
    final warmupRationales = <String, String>{};
    final setTargetsByExercise = <String, List<SequentialSetTarget>>{};
    final warmedPrimaryMuscles = <MuscleGroup>{};
    final warmedSynergistMuscles = <MuscleGroup>{};
    final warmedDirectSubgroups = <MuscleSubgroup>{};
    final warmedSynergistSubgroups = <MuscleSubgroup>{};
    final logs = <WorkoutExerciseLog>[];

    for (var stepIndex = 0; stepIndex < dayTemplate.exercises.length; stepIndex++) {
      final item = dayTemplate.exercises[stepIndex];
      final exercise = exerciseById(item.exerciseId);
      final hasOverride = _agentOverrides.containsKey(item.exerciseId);
      final adj = adjById[item.exerciseId];
      final double seedWeight;
      final int seedReps;
      final int seedSets;
      SetPrediction? aiPred;

      if (!_aiRecommendationsEnabled) {
        final prev = previousWorkoutNumbersFor(
          item.exerciseId,
          fallbackReps: item.targetReps,
        );
        seedWeight = prev.weightKg;
        seedReps = prev.reps;
        seedSets = item.targetSets;
        anchors[item.exerciseId] = (weightKg: seedWeight, reps: seedReps);
      } else if (hasOverride || adj == null) {
        aiPred = predictForExercise(
          item.exerciseId,
          desiredReps: item.targetReps,
          now: clock,
        );
        seedWeight = aiPred.recommendedWeightKg;
        seedReps = aiPred.recommendedReps;
        seedSets =
            (item.targetSets + (aiPred.injuryAdjustment?.setDelta ?? 0))
                .clamp(1, 10);
      } else {
        seedWeight = adj.currentWeightKg.isFinite
            ? adj.currentWeightKg.clamp(0.0, 500.0)
            : 0.0;
        seedReps = adj.currentReps.clamp(1, 50);
        seedSets = adj.currentSets.clamp(1, 10);
        anchors[item.exerciseId] = (weightKg: seedWeight, reps: seedReps);
      }

      final sets = <SetEntry>[];
      final priorPrimarySnapshot = Set<MuscleGroup>.of(warmedPrimaryMuscles);
      final priorSynergistSnapshot =
          Set<MuscleGroup>.of(warmedSynergistMuscles);
      final priorDirectSubSnapshot =
          Set<MuscleSubgroup>.of(warmedDirectSubgroups);
      final priorSynSubSnapshot =
          Set<MuscleSubgroup>.of(warmedSynergistSubgroups);
      List<SequentialSetTarget>? sequence;

      if (exercise != null) {
        aiPred ??= predictForExercise(
          item.exerciseId,
          desiredReps: seedReps,
          now: clock,
        );
        final firstSetLag = _engine.detectFirstSetLag(
          item.exerciseId,
          _sessions,
        );
        final warmupPlan = _engine.planWarmupSets(
          exercise: exercise,
          workingWeightKg: seedWeight,
          workingReps: seedReps,
          stepIndex: stepIndex,
          warmedPrimaryMuscles: priorPrimarySnapshot,
          warmedSynergistMuscles: priorSynergistSnapshot,
          warmedDirectSubgroups: priorDirectSubSnapshot,
          warmedSynergistSubgroups: priorSynSubSnapshot,
          estimated1RmKg:
              aiPred.estimated1RmKg > 0 ? aiPred.estimated1RmKg : null,
          fatigueScore: aiPred.fatigueScore,
          firstSetLagDetected: firstSetLag,
          baseWeightKg: _engineBaseWeightArg(exercise),
        );
        warmupRationales[item.exerciseId] = warmupPlan.rationale;
        for (final w in warmupPlan.sets) {
          sets.add(
            SetEntry(
              id: _uuid.v4(),
              setNumber: sets.length + 1,
              weightKg: w.weightKg,
              targetReps: w.reps,
              isWarmup: true,
              predictedWeightKg: w.weightKg,
              predictedReps: w.reps,
              restSeconds: w.restSeconds,
            ),
          );
        }

        if (_aiRecommendationsEnabled) {
          sequence = _buildSequentialTargetsForExercise(
            exercise: exercise,
            setCount: seedSets,
            set1WeightKg: seedWeight,
            targetReps: seedReps,
            restSeconds: item.restSeconds,
            exerciseOrderIndex: stepIndex,
            priorPrimaryMuscles: priorPrimarySnapshot,
            priorSynergistMuscles: priorSynergistSnapshot,
            priorDirectSubgroups: priorDirectSubSnapshot,
            priorSynergistSubgroups: priorSynSubSnapshot,
            aiPrediction: aiPred,
            dayAdjustment: adj,
            now: clock,
          );
          setTargetsByExercise[item.exerciseId] = sequence;
        }

        if (exercise.primaryMuscle != MuscleGroup.cardio) {
          warmedPrimaryMuscles.add(exercise.primaryMuscle);
          warmedSynergistMuscles.addAll(exercise.secondaryMuscles);
          final prof = subgroupsForExercise(exercise);
          warmedDirectSubgroups.addAll(prof.directSubgroups);
          warmedSynergistSubgroups.addAll(prof.synergistSubgroups);
        }
      }

      for (var index = 0; index < seedSets; index++) {
        final seqTarget =
            (sequence != null && index < sequence.length) ? sequence[index] : null;
        final w = seqTarget?.weightKg ?? seedWeight;
        final r = seqTarget?.targetReps ?? seedReps;
        sets.add(
          SetEntry(
            id: _uuid.v4(),
            setNumber: sets.length + 1,
            weightKg: w,
            targetReps: r,
            predictedWeightKg: w,
            predictedReps: r,
            restSeconds: item.restSeconds,
          ),
        );
      }
      logs.add(
        WorkoutExerciseLog(
          id: _uuid.v4(),
          exerciseId: item.exerciseId,
          sets: sets,
          desiredReps: seedReps,
          notes: item.notes,
        ),
      );
    }

    _activeSession = WorkoutSession(
      id: _uuid.v4(),
      routineId: routineId ?? _activeRoutineId,
      trainingDayId: dayTemplate.id,
      dayName: dayTemplate.name,
      startedAt: clock,
      warmupCardio: dayTemplate.warmupCardio?.copyWith(
        id: _uuid.v4(),
        completed: false,
        clearActualMinutes: true,
      ),
      postCardio: dayTemplate.postCardio?.copyWith(
        id: _uuid.v4(),
        completed: false,
        clearActualMinutes: true,
      ),
      exercises: logs,
    );
    _activeSessionAnchors = anchors;
    _activeSessionWarmupRationales = warmupRationales;
    _activeSessionSetTargets = setTargetsByExercise;
    _activeSessionAiDisabledExerciseIds = {};
    _activeDayAdjustmentPlan = dayPlan;
    _activeDayAdjustmentsApplied = false;
    notifyListeners();
    await _persist();
    return _activeSession!;
  }

  /// Applies all recommended set/rep/weight changes from [activeDayAdjustmentPlan]
  /// to uncompleted working sets in [_activeSession] (preserving completed and
  /// warmup sets, re-scaling uncompleted warm-up sets when working weight changes,
  /// and skipping exercises where AI is disabled) and persists cleanly.
  Future<bool> applyActiveDayAdjustments() async {
    final session = _activeSession;
    final plan = _activeDayAdjustmentPlan;
    if (!_aiRecommendationsEnabled ||
        session == null ||
        plan == null ||
        _activeDayAdjustmentsApplied ||
        !plan.hasRecommendedChanges) {
      return false;
    }

    final byExerciseId = {
      for (final adj in plan.recommendedChanges) adj.exerciseId: adj,
    };

    var mutated = false;
    final nextAnchors = Map<String, ({double weightKg, int reps})>.of(
      _activeSessionAnchors,
    );
    final nextSetTargets = Map<String, List<SequentialSetTarget>>.of(
      _activeSessionSetTargets,
    );
    final updatedLogs = <WorkoutExerciseLog>[];

    for (var exIdx = 0; exIdx < session.exercises.length; exIdx++) {
      final log = session.exercises[exIdx];
      final adj = byExerciseId[log.exerciseId];
      if (adj == null ||
          _activeSessionAiDisabledExerciseIds.contains(log.exerciseId)) {
        updatedLogs.add(log);
        continue;
      }

      final exercise = exerciseById(log.exerciseId);
      final nextWeight = adj.recommendedWeightKg.isFinite
          ? adj.recommendedWeightKg.clamp(0.0, 500.0)
          : 0.0;
      final nextReps = adj.recommendedReps.clamp(1, 50);
      final targetWorkingSets = adj.recommendedSets.clamp(1, 10);
      final oldWorkingWeight = log.sets
              .firstWhereOrNull((s) => !s.isWarmup)
              ?.weightKg ??
          adj.currentWeightKg;

      final templateRest = log.sets
              .firstWhereOrNull((s) => !s.isWarmup)
              ?.restSeconds ??
          90;
      List<SequentialSetTarget>? seqTargets;
      if (exercise != null) {
        final prior = _priorMusclesBeforeIndex(session.exercises, exIdx);
        seqTargets = _buildSequentialTargetsForExercise(
          exercise: exercise,
          setCount: targetWorkingSets,
          set1WeightKg: nextWeight,
          targetReps: nextReps,
          restSeconds: templateRest,
          exerciseOrderIndex: exIdx,
          priorPrimaryMuscles: prior.primary,
          priorSynergistMuscles: prior.synergist,
          priorDirectSubgroups: prior.directSubgroups,
          priorSynergistSubgroups: prior.synergistSubgroups,
          dayAdjustment: adj,
          now: session.startedAt,
        );
        nextSetTargets[log.exerciseId] = seqTargets;
      }

      var logChanged = log.desiredReps != nextReps;
      final updatedSets = <SetEntry>[];
      var workingIdx = 0;
      for (final s in log.sets) {
        if (s.isWarmup) {
          updatedSets.add(s);
          continue;
        }
        final currentWorkingIdx = workingIdx++;
        if (s.completed) {
          updatedSets.add(s);
        } else {
          final seq = (seqTargets != null && currentWorkingIdx < seqTargets.length)
              ? seqTargets[currentWorkingIdx]
              : null;
          final w = seq?.weightKg ?? nextWeight;
          final r = seq?.targetReps ?? nextReps;
          if ((s.weightKg - w).abs() >= 0.001 ||
              s.targetReps != r ||
              s.predictedWeightKg != w ||
              s.predictedReps != r) {
            logChanged = true;
          }
          updatedSets.add(
            s.copyWith(
              weightKg: w,
              targetReps: r,
              predictedWeightKg: w,
              predictedReps: r,
            ),
          );
        }
      }

      var currentWorkingCount = updatedSets.where((s) => !s.isWarmup).length;
      if (targetWorkingSets > currentWorkingCount) {
        while (currentWorkingCount < targetWorkingSets) {
          final seq = (seqTargets != null && currentWorkingCount < seqTargets.length)
              ? seqTargets[currentWorkingCount]
              : null;
          final w = seq?.weightKg ?? nextWeight;
          final r = seq?.targetReps ?? nextReps;
          updatedSets.add(
            SetEntry(
              id: _uuid.v4(),
              setNumber: updatedSets.length + 1,
              weightKg: w,
              targetReps: r,
              predictedWeightKg: w,
              predictedReps: r,
              restSeconds: templateRest,
            ),
          );
          currentWorkingCount++;
          logChanged = true;
        }
      } else if (targetWorkingSets < currentWorkingCount) {
        for (var i = updatedSets.length - 1;
            i >= 0 && currentWorkingCount > targetWorkingSets;
            i--) {
          if (!updatedSets[i].completed && !updatedSets[i].isWarmup) {
            updatedSets.removeAt(i);
            currentWorkingCount--;
            logChanged = true;
          }
        }
      }

      if (!logChanged) {
        updatedLogs.add(log);
        continue;
      }

      final rescaled = (oldWorkingWeight - nextWeight).abs() >= 0.01
          ? _rescaleUncompletedWarmups(
              updatedSets,
              exercise: exercise,
              oldWorkingWeightKg: oldWorkingWeight,
              nextWorkingWeightKg: nextWeight,
              nextWorkingReps: nextReps,
            )
          : updatedSets;

      final renumbered = [
        for (var i = 0; i < rescaled.length; i++)
          rescaled[i].copyWith(setNumber: i + 1),
      ];

      updatedLogs.add(
        log.copyWith(
          desiredReps: nextReps,
          sets: renumbered,
        ),
      );
      nextAnchors[log.exerciseId] = (weightKg: nextWeight, reps: nextReps);
      mutated = true;
    }

    if (!mutated) return false;
    _activeSession = session.copyWith(exercises: updatedLogs);
    _activeSessionAnchors = nextAnchors;
    _activeSessionSetTargets = nextSetTargets;
    _activeDayAdjustmentsApplied = true;
    notifyListeners();
    await _persist();
    return true;
  }

  /// Dismisses the current start-of-workout day adjustment banner without
  /// modifying any sets.
  void dismissActiveDayAdjustments() {
    if (_activeDayAdjustmentPlan == null && !_activeDayAdjustmentsApplied) {
      return;
    }
    _activeDayAdjustmentPlan = null;
    _activeDayAdjustmentsApplied = false;
    notifyListeners();
  }

  /// Scales [anchorWeightKg] from [anchorReps] to [targetReps] monotonically
  /// without rounding lock, snapping to realistic equipment increments so
  /// un-snapped FitNotes weights (e.g. 6.35 kg) never leak through.
  double _scaleAnchoredWeight({
    required Exercise exercise,
    required double anchorWeightKg,
    required int anchorReps,
    required int targetReps,
  }) {
    if (exercise.isBodyweight || anchorWeightKg <= 0) return 0.0;
    final baseArg = _engineBaseWeightArg(exercise);
    final snappedAnchor = _engine.snapWeightKg(
      anchorWeightKg,
      exercise,
      baseWeightKg: baseArg,
    );
    if (targetReps == anchorReps) return snappedAnchor;
    final ratio = _engine.priorIntensityForReps(targetReps) /
        _engine.priorIntensityForReps(anchorReps);
    var scaled = _engine.snapWeightKg(
      snappedAnchor * ratio,
      exercise,
      baseWeightKg: baseArg,
    );
    if (targetReps > anchorReps && scaled > snappedAnchor) {
      scaled = snappedAnchor;
    } else if (targetReps < anchorReps && scaled < snappedAnchor) {
      scaled = snappedAnchor;
    }
    return scaled;
  }

  RepAdjustmentPreview _previewActiveSessionRepChange({
    required String exerciseId,
    required int fromReps,
    required int toReps,
    DateTime? now,
  }) {
    final anchor = _activeSessionAnchors[exerciseId];
    final exercise = exerciseById(exerciseId);
    if (anchor != null &&
        exercise != null &&
        !_agentOverrides.containsKey(exerciseId)) {
      final fromW = _scaleAnchoredWeight(
        exercise: exercise,
        anchorWeightKg: anchor.weightKg,
        anchorReps: anchor.reps,
        targetReps: fromReps,
      );
      final toW = _scaleAnchoredWeight(
        exercise: exercise,
        anchorWeightKg: anchor.weightKg,
        anchorReps: anchor.reps,
        targetReps: toReps,
      );
      final delta = double.parse((toW - fromW).toStringAsFixed(2));
      final pct = fromW > 0
          ? double.parse(((delta / fromW) * 100.0).toStringAsFixed(1))
          : 0.0;
      return RepAdjustmentPreview(
        exerciseId: exerciseId,
        fromReps: fromReps,
        toReps: toReps,
        fromWeightKg: fromW,
        toWeightKg: toW,
        weightDeltaKg: delta,
        percentChange: pct,
        completionProbability: 0.88,
        rationale:
            'Scaled from active session baseline (${anchor.weightKg.toStringAsFixed(1)} kg × ${anchor.reps}).',
      );
    }
    return previewRepChange(
      exerciseId: exerciseId,
      fromReps: fromReps,
      toReps: toReps,
      now: now,
    );
  }

  /// Dynamically recalculates weight for all uncompleted working sets of
  /// [exerciseId] in the active workout when the user changes desired reps per
  /// set (preserving completed sets and re-scaling uncompleted warm-up sets).
  ///
  /// Anchors directly to the active session baseline / AI curve (never reading
  /// completed sets and avoiding +1 stepper rounding hysteresis).
  Future<RepAdjustmentPreview?> updateDesiredRepsInActiveSession(
    String exerciseId,
    int newDesiredReps, {
    DateTime? now,
  }) async {
    final session = _activeSession;
    if (session == null) return null;
    final idx =
        session.exercises.indexWhere((e) => e.exerciseId == exerciseId);
    if (idx < 0) return null;

    final log = session.exercises[idx];
    final exercise = exerciseById(exerciseId);
    final safeNewReps = newDesiredReps.clamp(1, 50);
    final oldWorkingWeight =
        log.sets.firstWhereOrNull((s) => !s.isWarmup)?.weightKg ?? 0.0;

    final preview = _previewActiveSessionRepChange(
      exerciseId: exerciseId,
      fromReps: log.desiredReps,
      toReps: safeNewReps,
      now: now ?? session.startedAt,
    );

    final aiActiveForExercise = _aiRecommendationsEnabled &&
        !_activeSessionAiDisabledExerciseIds.contains(exerciseId);
    List<SequentialSetTarget>? seqTargets;
    if (aiActiveForExercise && exercise != null) {
      final workingCount = log.sets.where((s) => !s.isWarmup).length;
      final restSecs =
          log.sets.firstWhereOrNull((s) => !s.isWarmup)?.restSeconds ?? 90;
      final prior = _priorMusclesBeforeIndex(session.exercises, idx);
      final adj = _activeDayAdjustmentPlan?.adjustments
          .firstWhereOrNull((a) => a.exerciseId == exerciseId);
      seqTargets = _buildSequentialTargetsForExercise(
        exercise: exercise,
        setCount: workingCount > 0 ? workingCount : 1,
        set1WeightKg: preview.toWeightKg,
        targetReps: safeNewReps,
        restSeconds: restSecs,
        exerciseOrderIndex: idx,
        priorPrimaryMuscles: prior.primary,
        priorSynergistMuscles: prior.synergist,
        priorDirectSubgroups: prior.directSubgroups,
        priorSynergistSubgroups: prior.synergistSubgroups,
        dayAdjustment: adj,
        now: now ?? session.startedAt,
      );
      _activeSessionSetTargets = {
        ..._activeSessionSetTargets,
        exerciseId: seqTargets,
      };
    }

    final updatedSets = _applySequentialTargetsToSets(
      log.sets,
      targets: seqTargets,
      fallbackWeightKg: preview.toWeightKg,
      fallbackReps: safeNewReps,
    );

    final rescaledSets = (oldWorkingWeight - preview.toWeightKg).abs() >= 0.01
        ? _rescaleUncompletedWarmups(
            updatedSets,
            exercise: exercise,
            oldWorkingWeightKg: oldWorkingWeight,
            nextWorkingWeightKg: preview.toWeightKg,
            nextWorkingReps: safeNewReps,
          )
        : updatedSets;

    final updatedLogs = [...session.exercises];
    updatedLogs[idx] = log.copyWith(
      desiredReps: safeNewReps,
      sets: rescaledSets,
    );
    _activeSession = session.copyWith(exercises: updatedLogs);
    notifyListeners();
    await _persist();
    return preview;
  }

  /// Updates desired reps for a single uncompleted set and recalculates its
  /// recommended weight directly from the active session baseline / ML curve.
  Future<RepAdjustmentPreview?> updateSetDesiredReps({
    required String exerciseId,
    required String setId,
    required int desiredReps,
    DateTime? now,
  }) async {
    final session = _activeSession;
    if (session == null) return null;
    final exIdx =
        session.exercises.indexWhere((e) => e.exerciseId == exerciseId);
    if (exIdx < 0) return null;

    final log = session.exercises[exIdx];
    final targetSet = log.sets.firstWhereOrNull((s) => s.id == setId);
    if (targetSet == null || targetSet.completed || targetSet.isWarmup) {
      return null;
    }

    final safeReps = desiredReps.clamp(1, 50);
    final preview = _previewActiveSessionRepChange(
      exerciseId: exerciseId,
      fromReps: targetSet.targetReps,
      toReps: safeReps,
      now: now ?? session.startedAt,
    );

    final updatedSets = log.sets.map((s) {
      if (s.id != setId) return s;
      return s.copyWith(
        weightKg: preview.toWeightKg,
        targetReps: safeReps,
        predictedWeightKg: preview.toWeightKg,
        predictedReps: safeReps,
      );
    }).toList();

    final updatedLogs = [...session.exercises];
    updatedLogs[exIdx] = log.copyWith(sets: updatedSets);
    _activeSession = session.copyWith(exercises: updatedLogs);
    notifyListeners();
    await _persist();
    return preview;
  }

  Future<void> updateActiveSet({
    required String exerciseId,
    required String setId,
    double? weightKg,
    int? targetReps,
    int? actualReps,
    double? rpe,
    bool clearRpe = false,
    bool? completed,
    String? comment,
  }) async {
    final session = _activeSession;
    if (session == null) return;
    final exIdx =
        session.exercises.indexWhere((e) => e.exerciseId == exerciseId);
    if (exIdx < 0) return;

    final log = session.exercises[exIdx];
    final updatedSets = log.sets.map((s) {
      if (s.id != setId) return s;
      final nextCompleted = completed ?? s.completed;
      final nextTarget = targetReps ?? s.targetReps;
      final shouldClearActual = completed == false && actualReps == null;
      return s.copyWith(
        weightKg: weightKg,
        targetReps: targetReps,
        actualReps: shouldClearActual
            ? null
            : (actualReps ??
                (nextCompleted ? (s.actualReps ?? nextTarget) : s.actualReps)),
        clearActualReps: shouldClearActual,
        rpe: rpe,
        clearRpe: clearRpe,
        completed: nextCompleted,
        comment: comment,
      );
    }).toList();

    final updatedLogs = [...session.exercises];
    updatedLogs[exIdx] = log.copyWith(sets: updatedSets);
    _activeSession = session.copyWith(exercises: updatedLogs);
    notifyListeners();
    await _persist();
  }

  Future<void> addSetToActiveExercise(String exerciseId) async {
    final session = _activeSession;
    if (session == null) return;
    final exIdx =
        session.exercises.indexWhere((e) => e.exerciseId == exerciseId);
    if (exIdx < 0) return;

    final log = session.exercises[exIdx];
    final exercise = exerciseById(exerciseId);
    final template = log.sets.lastWhereOrNull((s) => !s.isWarmup) ??
        (log.sets.isNotEmpty ? log.sets.last : null);
    final firstWorking = log.sets.firstWhereOrNull((s) => !s.isWarmup);
    final prediction = predictForExercise(
      exerciseId,
      desiredReps: log.desiredReps,
    );
    final nextWorkingCount = log.sets.where((s) => !s.isWarmup).length + 1;
    final aiActiveForExercise = _aiRecommendationsEnabled &&
        !_activeSessionAiDisabledExerciseIds.contains(exerciseId);

    double nextWeight = template?.weightKg ?? prediction.recommendedWeightKg;
    int nextReps = template?.targetReps ?? log.desiredReps;

    if (aiActiveForExercise && exercise != null) {
      final prior = _priorMusclesBeforeIndex(session.exercises, exIdx);
      final seq = _buildSequentialTargetsForExercise(
        exercise: exercise,
        setCount: nextWorkingCount,
        set1WeightKg: firstWorking?.weightKg ?? prediction.recommendedWeightKg,
        targetReps: log.desiredReps,
        restSeconds: template?.restSeconds ?? 90,
        exerciseOrderIndex: exIdx,
        priorPrimaryMuscles: prior.primary,
        priorSynergistMuscles: prior.synergist,
        priorDirectSubgroups: prior.directSubgroups,
        priorSynergistSubgroups: prior.synergistSubgroups,
        aiPrediction: prediction,
        now: session.startedAt,
      );
      _activeSessionSetTargets = {
        ..._activeSessionSetTargets,
        exerciseId: seq,
      };
      if (seq.isNotEmpty) {
        nextWeight = seq.last.weightKg;
        nextReps = seq.last.targetReps;
      }
    }

    final nextSet = SetEntry(
      id: _uuid.v4(),
      setNumber: log.sets.length + 1,
      weightKg: nextWeight,
      targetReps: nextReps,
      predictedWeightKg: nextWeight,
      predictedReps: nextReps,
      restSeconds: template?.restSeconds,
    );

    final updatedLogs = [...session.exercises];
    updatedLogs[exIdx] = log.copyWith(sets: [...log.sets, nextSet]);
    _activeSession = session.copyWith(exercises: updatedLogs);
    notifyListeners();
    await _persist();
  }

  Future<void> removeSetFromActiveExercise(
    String exerciseId,
    String setId,
  ) async {
    final session = _activeSession;
    if (session == null) return;
    final exIdx =
        session.exercises.indexWhere((e) => e.exerciseId == exerciseId);
    if (exIdx < 0) return;

    final log = session.exercises[exIdx];
    final targetIdx = log.sets.indexWhere((s) => s.id == setId);
    if (targetIdx < 0) return;
    final target = log.sets[targetIdx];

    // Always allow removing warm-up sets, but never delete the last working set.
    if (!target.isWarmup) {
      final workingCount = log.sets.where((s) => !s.isWarmup).length;
      if (workingCount <= 1) return;
    }

    final remaining = log.sets.where((s) => s.id != setId).toList();
    final renumbered = [
      for (var i = 0; i < remaining.length; i++)
        remaining[i].copyWith(setNumber: i + 1),
    ];

    final exercise = exerciseById(exerciseId);
    final aiActiveForExercise = _aiRecommendationsEnabled &&
        !_activeSessionAiDisabledExerciseIds.contains(exerciseId);
    if (!target.isWarmup && aiActiveForExercise && exercise != null) {
      final remainingWorking = renumbered.where((s) => !s.isWarmup).toList();
      final firstWorking = remainingWorking.firstOrNull;
      final prior = _priorMusclesBeforeIndex(session.exercises, exIdx);
      final seq = _buildSequentialTargetsForExercise(
        exercise: exercise,
        setCount: remainingWorking.length,
        set1WeightKg: firstWorking?.weightKg ?? 0.0,
        targetReps: log.desiredReps,
        restSeconds: firstWorking?.restSeconds ?? 90,
        exerciseOrderIndex: exIdx,
        priorPrimaryMuscles: prior.primary,
        priorSynergistMuscles: prior.synergist,
        priorDirectSubgroups: prior.directSubgroups,
        priorSynergistSubgroups: prior.synergistSubgroups,
        now: session.startedAt,
      );
      _activeSessionSetTargets = {
        ..._activeSessionSetTargets,
        exerciseId: seq,
      };
    }

    final updatedLogs = [...session.exercises];
    updatedLogs[exIdx] = log.copyWith(sets: renumbered);
    _activeSession = session.copyWith(exercises: updatedLogs);
    notifyListeners();
    await _persist();
  }

  /// Removes an exercise entry from today's active workout session only
  /// (never alters the saved routine template), returning an undo snapshot so
  /// the caller can restore the exact exercise log, index, completed sets,
  /// anchors, warm-up rationale, and sequential targets in 1 tap.
  /// Keeps at least 1 exercise in the session.
  Future<RemovedActiveExerciseSnapshot?> removeExerciseFromActiveSessionWithUndo(
    String exerciseId,
  ) async {
    final session = _activeSession;
    if (session == null || session.exercises.length <= 1) return null;
    final exIdx =
        session.exercises.indexWhere((e) => e.exerciseId == exerciseId);
    if (exIdx < 0) return null;

    final removedLog = session.exercises[exIdx];
    final existingTargets = _activeSessionSetTargets[exerciseId];
    final snapshot = RemovedActiveExerciseSnapshot(
      sessionId: session.id,
      index: exIdx,
      log: removedLog,
      anchor: _activeSessionAnchors[exerciseId],
      setTargets: existingTargets != null
          ? List<SequentialSetTarget>.unmodifiable(existingTargets)
          : null,
      warmupRationale: _activeSessionWarmupRationales[exerciseId],
      aiDisabled: _activeSessionAiDisabledExerciseIds.contains(exerciseId),
    );

    final updatedLogs = [...session.exercises]..removeAt(exIdx);
    _activeSession = session.copyWith(exercises: updatedLogs);
    _activeSessionAnchors = Map<String, ({double weightKg, int reps})>.of(
      _activeSessionAnchors,
    )..remove(exerciseId);
    _activeSessionAiDisabledExerciseIds =
        Set<String>.of(_activeSessionAiDisabledExerciseIds)..remove(exerciseId);
    _activeSessionWarmupRationales =
        Map<String, String>.of(_activeSessionWarmupRationales)
          ..remove(exerciseId);
    _activeSessionSetTargets =
        Map<String, List<SequentialSetTarget>>.of(_activeSessionSetTargets)
          ..remove(exerciseId);
    notifyListeners();
    await _persist();
    return snapshot;
  }

  /// Removes an exercise entry from today's active workout session only
  /// (never alters the saved routine template). Keeps at least 1 exercise.
  Future<bool> removeExerciseFromActiveSession(String exerciseId) async {
    final snapshot = await removeExerciseFromActiveSessionWithUndo(exerciseId);
    return snapshot != null;
  }

  /// Re-inserts a previously removed exercise [snapshot] back into the active
  /// workout session at its original index (`index.clamp(0, exercises.length)`),
  /// restoring all completed/pending sets, Coach AI anchors, sequential set
  /// targets, warm-up rationale, and swap metadata.
  Future<bool> restoreRemovedActiveExercise(
    RemovedActiveExerciseSnapshot snapshot,
  ) async {
    final session = _activeSession;
    if (session == null || session.id != snapshot.sessionId) return false;
    final exerciseId = snapshot.exerciseId;
    if (exerciseById(exerciseId) == null) return false;
    if (session.exercises.any((e) => e.exerciseId == exerciseId)) return false;

    final insertIdx = snapshot.index.clamp(0, session.exercises.length);
    final updatedLogs = [...session.exercises]..insert(insertIdx, snapshot.log);
    _activeSession = session.copyWith(exercises: updatedLogs);

    if (snapshot.anchor != null) {
      _activeSessionAnchors = {
        ..._activeSessionAnchors,
        exerciseId: snapshot.anchor!,
      };
    }
    final nextTargets =
        Map<String, List<SequentialSetTarget>>.of(_activeSessionSetTargets);
    if (_aiRecommendationsEnabled &&
        !snapshot.aiDisabled &&
        snapshot.setTargets != null) {
      nextTargets[exerciseId] =
          List<SequentialSetTarget>.of(snapshot.setTargets!);
    } else {
      nextTargets.remove(exerciseId);
    }
    _activeSessionSetTargets = nextTargets;

    if (snapshot.warmupRationale != null) {
      _activeSessionWarmupRationales = {
        ..._activeSessionWarmupRationales,
        exerciseId: snapshot.warmupRationale!,
      };
    }
    final nextAiDisabled = Set<String>.of(_activeSessionAiDisabledExerciseIds);
    if (snapshot.aiDisabled) {
      nextAiDisabled.add(exerciseId);
    } else {
      nextAiDisabled.remove(exerciseId);
    }
    _activeSessionAiDisabledExerciseIds = nextAiDisabled;

    notifyListeners();
    await _persist();
    return true;
  }

  /// Adds any built-in or custom exercise to the active workout session (even
  /// if it was previously deleted from this session), seeding base-weight-aligned
  /// Coach AI starting weights/reps (or previous workout numbers when AI is OFF),
  /// optional warm-up sets, anchors, and sequential set targets. When
  /// [alsoAddToRoutineDay] is true, also appends the exercise to the matching
  /// saved [TrainingDayTemplate] if not already present.
  Future<bool> addExerciseToActiveSession(
    String exerciseId, {
    int setsCount = 3,
    int? desiredReps,
    bool alsoAddToRoutineDay = false,
    bool includeWarmups = true,
  }) async {
    final session = _activeSession;
    final exercise = exerciseById(exerciseId);
    if (session == null || exercise == null) return false;
    if (session.exercises.any((e) => e.exerciseId == exerciseId)) return false;

    final count = setsCount.clamp(1, 10);
    final reps = (desiredReps ?? exercise.defaultRepRangeMin).clamp(1, 50);
    final restSeconds = recommendedRestSecondsFor(exercise);
    final exIdx = session.exercises.length;
    final prior = _priorMusclesBeforeIndex(session.exercises, exIdx);
    final prediction = predictForExercise(
      exerciseId,
      desiredReps: reps,
      now: session.startedAt,
    );

    final double seedWeight;
    final int seedReps;
    if (!_aiRecommendationsEnabled) {
      final prev = previousWorkoutNumbersFor(
        exerciseId,
        fallbackReps: reps,
      );
      seedWeight = prev.weightKg > 0 && isPlateLoadedExercise(exercise)
          ? _engine.snapWeightKg(
              prev.weightKg,
              exercise,
              baseWeightKg: _engineBaseWeightArg(exercise),
            )
          : prev.weightKg;
      seedReps = prev.reps;
    } else {
      seedWeight = prediction.recommendedWeightKg;
      seedReps = prediction.recommendedReps;
    }

    final sets = <SetEntry>[];
    if (includeWarmups) {
      final firstSetLag = _engine.detectFirstSetLag(exerciseId, _sessions);
      final warmupPlan = _engine.planWarmupSets(
        exercise: exercise,
        workingWeightKg: seedWeight,
        workingReps: seedReps,
        stepIndex: exIdx,
        warmedPrimaryMuscles: prior.primary,
        warmedSynergistMuscles: prior.synergist,
        warmedDirectSubgroups: prior.directSubgroups,
        warmedSynergistSubgroups: prior.synergistSubgroups,
        estimated1RmKg:
            prediction.estimated1RmKg > 0 ? prediction.estimated1RmKg : null,
        fatigueScore: prediction.fatigueScore,
        firstSetLagDetected: firstSetLag,
        baseWeightKg: _engineBaseWeightArg(exercise),
      );
      _activeSessionWarmupRationales = {
        ..._activeSessionWarmupRationales,
        exerciseId: warmupPlan.rationale,
      };
      for (final w in warmupPlan.sets) {
        sets.add(
          SetEntry(
            id: _uuid.v4(),
            setNumber: sets.length + 1,
            weightKg: w.weightKg,
            targetReps: w.reps,
            isWarmup: true,
            predictedWeightKg: w.weightKg,
            predictedReps: w.reps,
            restSeconds: w.restSeconds,
          ),
        );
      }
    } else {
      _activeSessionWarmupRationales =
          Map<String, String>.of(_activeSessionWarmupRationales)
            ..remove(exerciseId);
    }

    List<SequentialSetTarget>? seq;
    if (_aiRecommendationsEnabled) {
      seq = _buildSequentialTargetsForExercise(
        exercise: exercise,
        setCount: count,
        set1WeightKg: seedWeight,
        targetReps: seedReps,
        restSeconds: restSeconds,
        exerciseOrderIndex: exIdx,
        priorPrimaryMuscles: prior.primary,
        priorSynergistMuscles: prior.synergist,
        priorDirectSubgroups: prior.directSubgroups,
        priorSynergistSubgroups: prior.synergistSubgroups,
        aiPrediction: prediction,
        now: session.startedAt,
      );
      _activeSessionSetTargets = {
        ..._activeSessionSetTargets,
        exerciseId: seq,
      };
    } else {
      _activeSessionSetTargets =
          Map<String, List<SequentialSetTarget>>.of(_activeSessionSetTargets)
            ..remove(exerciseId);
    }

    _activeSessionAiDisabledExerciseIds =
        Set<String>.of(_activeSessionAiDisabledExerciseIds)..remove(exerciseId);

    _activeSessionAnchors = {
      ..._activeSessionAnchors,
      exerciseId: (
        weightKg: seedWeight,
        reps: seedReps,
      ),
    };

    for (var i = 0; i < count; i++) {
      final target = (seq != null && i < seq.length) ? seq[i] : null;
      final w = target?.weightKg ?? seedWeight;
      final r = target?.targetReps ?? seedReps;
      sets.add(
        SetEntry(
          id: _uuid.v4(),
          setNumber: sets.length + 1,
          weightKg: w,
          targetReps: r,
          predictedWeightKg: w,
          predictedReps: r,
          restSeconds: restSeconds,
        ),
      );
    }

    final newLog = WorkoutExerciseLog(
      id: _uuid.v4(),
      exerciseId: exerciseId,
      sets: sets,
      desiredReps: reps,
    );
    _activeSession = session.copyWith(
      exercises: [...session.exercises, newLog],
    );

    if (alsoAddToRoutineDay) {
      final rIdx = _routines.indexWhere((r) => r.id == session.routineId);
      final targetRoutineIdx = rIdx >= 0
          ? rIdx
          : _routines.indexWhere(
              (r) => r.days.any((d) => d.id == session.trainingDayId),
            );
      if (targetRoutineIdx >= 0) {
        final routine = _routines[targetRoutineIdx];
        final dIdx =
            routine.days.indexWhere((d) => d.id == session.trainingDayId);
        if (dIdx >= 0) {
          final day = routine.days[dIdx];
          if (!day.exercises.any((e) => e.exerciseId == exerciseId)) {
            final updatedDay = day.copyWith(
              exercises: [
                ...day.exercises,
                TrainingDayExercise(
                  exerciseId: exerciseId,
                  targetSets: count,
                  targetReps: reps,
                  restSeconds: restSeconds,
                ),
              ],
            );
            final nextDays = [
              ...routine.days.sublist(0, dIdx),
              updatedDay,
              ...routine.days.sublist(dIdx + 1),
            ];
            _routines = [
              ..._routines.sublist(0, targetRoutineIdx),
              routine.copyWith(days: nextDays),
              ..._routines.sublist(targetRoutineIdx + 1),
            ];
          }
        }
      }
    }

    notifyListeners();
    await _persist();
    return true;
  }

  /// Ranks "busy gym / equipment taken" backup exercises for [exerciseId].
  ///
  /// Ranking priority:
  /// 1. Explicit curated biomechanical alternatives in [ExerciseCatalog]
  ///    (filtered for exclusions/injuries)
  /// 2. Exact anatomical subgroup + movement-pattern match with different
  ///    [EquipmentType] for Busy Gym diversity
  /// 3. Primary muscle group & synergist overlap
  /// 4. Compound-for-compound / isolation-for-isolation modality match
  ///
  /// Excludes [exerciseId], exercises already in [_activeSession], any
  /// caller-provided [excludeIds], contraindicated exercises, and injury-blocked
  /// exercises, and attaches live ML-predicted starting weight/reps for
  /// [desiredReps].
  List<ExerciseAlternative> getBusyGymAlternatives(
    String exerciseId, {
    int limit = 8,
    Set<String>? excludeIds,
    int? desiredReps,
    DateTime? now,
  }) {
    final source = exerciseById(exerciseId);
    if (source == null || limit <= 0) return const [];

    final session = _activeSession;
    final activeLog =
        session?.exercises.firstWhereOrNull((e) => e.exerciseId == exerciseId);
    final targetReps =
        (desiredReps ?? activeLog?.desiredReps ?? source.defaultRepRangeMin)
            .clamp(1, 50);
    final clock = now ?? session?.startedAt;

    final activeIds = session != null
        ? session.exercises.map((e) => e.exerciseId).toSet()
        : const <String>{};
    final sourceMuscles = <MuscleGroup>{
      source.primaryMuscle,
      ...source.secondaryMuscles,
    };
    final sourceSubgroups = subgroupsForExercise(source);
    final sourceDirectSub = sourceSubgroups.directSubgroups.toSet();
    final sourceSynSub = sourceSubgroups.synergistSubgroups.toSet();
    final sourcePattern = movementPatternForExercise(source);
    final sourceIsCompound = isCompoundExercise(source);
    final curatedIds = ExerciseCatalog.alternativesFor(exerciseId);
    final curatedRankById = <String, int>{
      for (var i = 0; i < curatedIds.length; i++) curatedIds[i]: i,
    };
    final hasActiveInjuries = _userProfile.activeInjuries.isNotEmpty;
    final sourceIsCardio = source.primaryMuscle == MuscleGroup.cardio;
    const hingePatterns = {
      'hip_hinge_deadlift',
      'hip_hinge',
      'hip_hinge_extension',
    };

    final ranked = <ExerciseAlternative>[];
    final fallbackPool = <ExerciseAlternative>[];

    for (final candidate in allExercises) {
      if (candidate.id == exerciseId ||
          activeIds.contains(candidate.id) ||
          (excludeIds != null && excludeIds.contains(candidate.id))) {
        continue;
      }
      // Strict cardio isolation: cardio sources only match cardio candidates,
      // and resistance sources never pull in cardio equipment.
      final candidateIsCardio = candidate.primaryMuscle == MuscleGroup.cardio;
      if (sourceIsCardio != candidateIsCardio) {
        continue;
      }
      // P0.1: Hard contraindication & temporary injury filter before scoring busy-gym backups.
      if (isExerciseContraindicated(
            candidate,
            excludedPatterns: _userProfile.excludedPatterns,
            excludedExerciseIds: _userProfile.excludedExerciseIds,
          ) ||
          InjuryLoadEngine.isExerciseBlockedByInjuries(
            candidate,
            _userProfile.activeInjuries,
          )) {
        continue;
      }

      final curatedIdx = curatedRankById[candidate.id];
      final isCurated = curatedIdx != null;
      final samePrimary = candidate.primaryMuscle == source.primaryMuscle;
      final candidateHitsSourcePrimary =
          candidate.secondaryMuscles.contains(source.primaryMuscle);
      final sourceHitsCandidatePrimary =
          source.secondaryMuscles.contains(candidate.primaryMuscle);
      final candidateMuscles = <MuscleGroup>{
        candidate.primaryMuscle,
        ...candidate.secondaryMuscles,
      };
      final overlapCount = sourceMuscles.intersection(candidateMuscles).length;

      final candidatePattern = movementPatternForExercise(candidate);
      final samePattern =
          sourcePattern.isNotEmpty && candidatePattern == sourcePattern;
      final compatibleHinge = !samePattern &&
          hingePatterns.contains(sourcePattern) &&
          hingePatterns.contains(candidatePattern);
      final isAntagonistPattern =
          (sourcePattern == 'hip_abduction' &&
              candidatePattern == 'hip_adduction') ||
              (sourcePattern == 'hip_adduction' &&
                  candidatePattern == 'hip_abduction');
      final isWristVsElbowMismatch =
          (sourcePattern == 'hammer_curl' &&
              candidatePattern == 'wrist_curl') ||
              (sourcePattern == 'wrist_curl' &&
                  candidatePattern == 'hammer_curl');

      final candidateSubgroups = subgroupsForExercise(candidate);
      final candidateDirectSub = candidateSubgroups.directSubgroups.toSet();
      final candidateSynSub = candidateSubgroups.synergistSubgroups.toSet();
      final rawDirectSubOverlap =
          sourceDirectSub.intersection(candidateDirectSub).length;
      final directSubOverlap = (isAntagonistPattern || isWristVsElbowMismatch)
          ? 0
          : rawDirectSubOverlap;
      final exactDirectSubMatch = directSubOverlap > 0 &&
          sourceDirectSub.isNotEmpty &&
          directSubOverlap == sourceDirectSub.length &&
          candidateDirectSub.length == sourceDirectSub.length;
      final crossSubOverlap =
          sourceDirectSub.intersection(candidateSynSub).length +
              candidateDirectSub.intersection(sourceSynSub).length;

      final candidateIsCompound = isCompoundExercise(candidate);
      final sameModality = candidateIsCompound == sourceIsCompound;
      final differentEquipment = candidate.equipment != source.equipment;

      var score = 0.0;
      if (isCurated) {
        score += 240.0 - (curatedIdx * 12.0);
      }
      if (samePattern) {
        score += 120.0;
      } else if (compatibleHinge) {
        score += 95.0;
      }
      if (isAntagonistPattern) {
        score -= 80.0;
      }
      if (directSubOverlap > 0) {
        score += 90.0 + directSubOverlap * 20.0;
        if (exactDirectSubMatch) score += 20.0;
      }
      if (crossSubOverlap > 0) {
        score += crossSubOverlap * 30.0;
      }
      if (samePrimary) score += 65.0;
      if (!samePrimary && candidateHitsSourcePrimary) score += 35.0;
      if (!samePrimary && sourceHitsCandidatePrimary) score += 15.0;
      if (differentEquipment) score += sourceIsCardio ? 4.0 : 38.0;
      if (sameModality) score += 32.0;
      score += overlapCount * 5.0;
      score += InjuryLoadEngine.jointSafetyBonus(
        candidate,
        _userProfile.activeInjuries,
      );

      final String tag;
      if (samePattern && directSubOverlap > 0) {
        tag = 'Exact Match · ${candidate.equipment.label}';
      } else if (isCurated && samePrimary && candidateIsCompound) {
        tag = 'Compound · ${candidate.equipment.label}';
      } else if (isCurated) {
        tag = 'Best Match · ${candidate.equipment.label}';
      } else if (samePrimary && candidateIsCompound) {
        tag = 'Compound · ${candidate.equipment.label}';
      } else if (samePrimary) {
        tag = 'Same Muscle · ${candidate.equipment.label}';
      } else if (candidateIsCompound) {
        tag = 'Compound · ${candidate.equipment.label}';
      } else {
        tag = '${candidate.primaryMuscle.label} · ${candidate.equipment.label}';
      }

      final prediction = predictBackupForExercise(
        fromExerciseId: activeLog?.swappedFromExerciseId ?? exerciseId,
        toExerciseId: candidate.id,
        desiredReps: targetReps,
        now: clock,
      );

      final alt = ExerciseAlternative(
        exercise: candidate,
        tag: tag,
        isCompound: candidateIsCompound,
        isDifferentEquipment: differentEquipment,
        isSamePrimaryMuscle: samePrimary,
        prediction: prediction,
        score: score,
      );

      if (hasActiveInjuries) {
        if (samePrimary ||
            candidateHitsSourcePrimary ||
            (source.primaryMuscle == MuscleGroup.fullBody &&
                directSubOverlap > 0)) {
          ranked.add(alt);
        }
      } else if (isCurated ||
          samePattern ||
          compatibleHinge ||
          directSubOverlap > 0 ||
          samePrimary ||
          candidateHitsSourcePrimary) {
        ranked.add(alt);
      } else {
        fallbackPool.add(alt);
      }
    }

    int compareAlt(ExerciseAlternative a, ExerciseAlternative b) {
      final scoreCmp = b.score.compareTo(a.score);
      if (scoreCmp != 0) return scoreCmp;
      return a.exercise.name.compareTo(b.exercise.name);
    }

    ranked.sort(compareAlt);
    if (!hasActiveInjuries && ranked.isEmpty && fallbackPool.isNotEmpty) {
      fallbackPool.sort(compareAlt);
      ranked.addAll(fallbackPool.take(limit));
    }

    return ranked.take(limit).toList(growable: false);
  }

  /// Replaces [fromExerciseId] with [toExerciseId] in [_activeSession] ONLY at
  /// the exact same list index, leaving the saved [Routine] / [TrainingDayTemplate]
  /// untouched.
  ///
  /// Works for ANY exercise in the catalog (built-in or custom, not restricted
  /// to pre-listed alternatives), seeds base-weight-aligned Coach AI sets (or
  /// previous workout numbers when AI is OFF) and optional warm-up sets when
  /// [includeWarmups] is true with the current slot's target reps & working-set
  /// count, tracks [WorkoutExerciseLog.swappedFromExerciseId] (preserving the
  /// original routine exercise across chained swaps), persists, and notifies
  /// listeners.
  Future<bool> swapExerciseForToday({
    required String fromExerciseId,
    required String toExerciseId,
    bool includeWarmups = false,
    DateTime? now,
  }) async {
    final session = _activeSession;
    if (session == null) return false;
    if (fromExerciseId == toExerciseId) return false;
    final targetExercise = exerciseById(toExerciseId);
    if (targetExercise == null) return false;

    final idx =
        session.exercises.indexWhere((e) => e.exerciseId == fromExerciseId);
    if (idx < 0) return false;
    if (session.exercises.any((e) => e.exerciseId == toExerciseId)) {
      return false;
    }

    final currentLog = session.exercises[idx];
    final fromExercise = exerciseById(fromExerciseId);
    final workingCount = currentLog.sets.where((s) => !s.isWarmup).length;
    final setCount = (workingCount > 0 ? workingCount : 3).clamp(1, 10);
    final workingRest = currentLog.sets
        .firstWhereOrNull((s) => !s.isWarmup)
        ?.restSeconds;
    final targetReps = currentLog.desiredReps.clamp(1, 50);
    final originalId = currentLog.swappedFromExerciseId ?? fromExerciseId;
    final restoredOriginal = toExerciseId == originalId;
    final int resolvedRest;
    if (restoredOriginal) {
      final templateRest = _findDayTemplateForSession(session)
          ?.exercises
          .firstWhereOrNull((e) => e.exerciseId == toExerciseId)
          ?.restSeconds;
      resolvedRest = templateRest ?? recommendedRestSecondsFor(targetExercise);
    } else {
      final sameTier = fromExercise != null &&
          isCompoundExercise(fromExercise) ==
              isCompoundExercise(targetExercise) &&
          isHeavyLowerOrAxialCompound(fromExercise) ==
              isHeavyLowerOrAxialCompound(targetExercise);
      resolvedRest = (workingRest != null && sameTier)
          ? workingRest
          : recommendedRestSecondsFor(targetExercise);
    }
    final clock = now ?? session.startedAt;
    final prediction = restoredOriginal
        ? predictForExercise(
            toExerciseId,
            desiredReps: targetReps,
            now: clock,
          )
        : predictBackupForExercise(
            fromExerciseId: originalId,
            toExerciseId: toExerciseId,
            desiredReps: targetReps,
            now: clock,
          );

    final double seedWeight;
    final int seedReps;
    if (!_aiRecommendationsEnabled) {
      final prev = previousWorkoutNumbersFor(
        toExerciseId,
        fallbackReps: targetReps,
      );
      seedWeight = prev.weightKg > 0 && isPlateLoadedExercise(targetExercise)
          ? _engine.snapWeightKg(
              prev.weightKg,
              targetExercise,
              baseWeightKg: _engineBaseWeightArg(targetExercise),
            )
          : prev.weightKg;
      seedReps = prev.reps;
    } else {
      seedWeight = prediction.recommendedWeightKg;
      seedReps = prediction.recommendedReps;
    }

    final prior = _priorMusclesBeforeIndex(session.exercises, idx);
    final sets = <SetEntry>[];
    String? warmupRationale;
    if (includeWarmups) {
      final firstSetLag = _engine.detectFirstSetLag(toExerciseId, _sessions);
      final warmupPlan = _engine.planWarmupSets(
        exercise: targetExercise,
        workingWeightKg: seedWeight,
        workingReps: seedReps,
        stepIndex: idx,
        warmedPrimaryMuscles: prior.primary,
        warmedSynergistMuscles: prior.synergist,
        warmedDirectSubgroups: prior.directSubgroups,
        warmedSynergistSubgroups: prior.synergistSubgroups,
        estimated1RmKg:
            prediction.estimated1RmKg > 0 ? prediction.estimated1RmKg : null,
        fatigueScore: prediction.fatigueScore,
        firstSetLagDetected: firstSetLag,
        baseWeightKg: _engineBaseWeightArg(targetExercise),
      );
      warmupRationale = warmupPlan.rationale;
      for (final w in warmupPlan.sets) {
        sets.add(
          SetEntry(
            id: _uuid.v4(),
            setNumber: sets.length + 1,
            weightKg: w.weightKg,
            targetReps: w.reps,
            isWarmup: true,
            predictedWeightKg: w.weightKg,
            predictedReps: w.reps,
            restSeconds: w.restSeconds,
          ),
        );
      }
    }

    List<SequentialSetTarget>? seq;
    if (_aiRecommendationsEnabled) {
      seq = _buildSequentialTargetsForExercise(
        exercise: targetExercise,
        setCount: setCount,
        set1WeightKg: seedWeight,
        targetReps: seedReps,
        restSeconds: resolvedRest,
        exerciseOrderIndex: idx,
        priorPrimaryMuscles: prior.primary,
        priorSynergistMuscles: prior.synergist,
        priorDirectSubgroups: prior.directSubgroups,
        priorSynergistSubgroups: prior.synergistSubgroups,
        aiPrediction: prediction,
        now: clock,
      );
    }

    for (var i = 0; i < setCount; i++) {
      final target = (seq != null && i < seq.length) ? seq[i] : null;
      final w = target?.weightKg ?? seedWeight;
      final r = target?.targetReps ?? seedReps;
      sets.add(
        SetEntry(
          id: _uuid.v4(),
          setNumber: sets.length + 1,
          weightKg: w,
          targetReps: r,
          predictedWeightKg: w,
          predictedReps: r,
          restSeconds: resolvedRest,
        ),
      );
    }

    final replacementLog = WorkoutExerciseLog(
      id: _uuid.v4(),
      exerciseId: toExerciseId,
      sets: sets,
      desiredReps: targetReps,
      notes: currentLog.notes,
      swappedFromExerciseId: restoredOriginal ? null : originalId,
    );

    final updatedLogs = [...session.exercises];
    updatedLogs[idx] = replacementLog;
    _activeSession = session.copyWith(exercises: updatedLogs);
    _activeSessionAnchors = {
      ...(Map<String, ({double weightKg, int reps})>.of(_activeSessionAnchors)
        ..remove(fromExerciseId)),
      toExerciseId: (
        weightKg: seedWeight,
        reps: seedReps,
      ),
    };
    _activeSessionAiDisabledExerciseIds =
        Set<String>.of(_activeSessionAiDisabledExerciseIds)
          ..remove(fromExerciseId)
          ..remove(toExerciseId);
    final nextWarmups =
        Map<String, String>.of(_activeSessionWarmupRationales)
          ..remove(fromExerciseId)
          ..remove(toExerciseId);
    if (warmupRationale != null) {
      nextWarmups[toExerciseId] = warmupRationale;
    }
    _activeSessionWarmupRationales = nextWarmups;
    final nextTargets =
        Map<String, List<SequentialSetTarget>>.of(_activeSessionSetTargets)
          ..remove(fromExerciseId)
          ..remove(toExerciseId);
    if (seq != null) {
      nextTargets[toExerciseId] = seq;
    }
    _activeSessionSetTargets = nextTargets;
    notifyListeners();
    await _persist();
    return true;
  }

  /// Alias for [swapExerciseForToday] supporting arbitrary mid-workout library
  /// swaps with optional warm-up generation.
  Future<bool> swapExerciseInActiveSession({
    required String fromExerciseId,
    required String toExerciseId,
    bool includeWarmups = false,
    DateTime? now,
  }) =>
      swapExerciseForToday(
        fromExerciseId: fromExerciseId,
        toExerciseId: toExerciseId,
        includeWarmups: includeWarmups,
        now: now,
      );

  /// Restores a day-only swapped exercise back to its original routine exercise
  /// in [_activeSession] at the exact same slot index.
  Future<bool> restoreSwappedExercise(
    String currentExerciseId, {
    bool includeWarmups = false,
    DateTime? now,
  }) async {
    final session = _activeSession;
    if (session == null) return false;
    final log = session.exercises
        .firstWhereOrNull((e) => e.exerciseId == currentExerciseId);
    final originalId = log?.swappedFromExerciseId;
    if (originalId == null || originalId.isEmpty) return false;
    return swapExerciseForToday(
      fromExerciseId: currentExerciseId,
      toExerciseId: originalId,
      includeWarmups: includeWarmups,
      now: now,
    );
  }

  Future<void> updateActiveCardio({
    required CardioPhase phase,
    CardioType? type,
    int? targetMinutes,
    int? actualMinutes,
    double? distanceMeters,
    int? durationSeconds,
    bool? completed,
    String? notes,
  }) async {
    final session = _activeSession;
    if (session == null) return;

    final existing =
        phase == CardioPhase.warmup ? session.warmupCardio : session.postCardio;
    final baseBlock = existing ??
        CardioBlock(
          id: _uuid.v4(),
          phase: phase,
          type: type ?? CardioType.inclineWalk,
          targetMinutes: targetMinutes ?? 10,
        );

    final clearActual = completed == false && actualMinutes == null;
    final nextBlock = baseBlock.copyWith(
      type: type,
      targetMinutes: targetMinutes,
      actualMinutes: actualMinutes ??
          (completed == true
              ? (existing?.actualMinutes ??
                  targetMinutes ??
                  existing?.targetMinutes ??
                  10)
              : null),
      clearActualMinutes: clearActual,
      distanceMeters: distanceMeters,
      durationSeconds: durationSeconds,
      completed: completed,
      notes: notes,
    );

    _activeSession = phase == CardioPhase.warmup
        ? session.copyWith(warmupCardio: nextBlock)
        : session.copyWith(postCardio: nextBlock);
    notifyListeners();
    await _persist();
  }

  Future<WorkoutSession?> finishActiveWorkout({
    String? notes,
    DateTime? completedAt,
  }) async {
    final session = _activeSession;
    if (session == null) return null;

    final finished = session.copyWith(
      completedAt: completedAt ?? DateTime.now(),
      notes: notes ?? session.notes,
    );
    _sessions = _retainTail(
      [..._sessions, finished],
      AppStateSnapshot.maxImportedSessions,
    );
    _activeSession = null;
    _activeDayAdjustmentPlan = null;
    _activeDayAdjustmentsApplied = false;
    _activeSessionAnchors = {};
    _activeSessionWarmupRationales = {};
    _activeSessionSetTargets = {};
    _activeSessionAiDisabledExerciseIds = {};

    // Decrement or expire single-session agent overrides for trained exercises.
    final trainedIds = finished.exercises
        .where((e) => e.completedWorkingSets > 0)
        .map((e) => e.exerciseId)
        .toSet();
    for (final exId in trainedIds) {
      final override = _agentOverrides[exId];
      if (override != null) {
        if (override.expiresAfterSessions <= 1) {
          _agentOverrides.remove(exId);
        } else {
          _agentOverrides[exId] = AgentRecommendationOverride(
            exerciseId: override.exerciseId,
            weightKg: override.weightKg,
            reps: override.reps,
            reason: override.reason,
            appliedAt: override.appliedAt,
            auditId: override.auditId,
            expiresAfterSessions: override.expiresAfterSessions - 1,
          );
        }
      }
    }

    notifyListeners();
    await _persist();
    return finished;
  }

  Future<void> cancelActiveWorkout() async {
    if (_activeSession == null) return;
    _activeSession = null;
    _activeDayAdjustmentPlan = null;
    _activeDayAdjustmentsApplied = false;
    _activeSessionAnchors = {};
    _activeSessionWarmupRationales = {};
    _activeSessionSetTargets = {};
    _activeSessionAiDisabledExerciseIds = {};
    notifyListeners();
    await _persist();
  }

  // ==================== BODY METRICS & EQUIPMENT QR ====================

  BodyScannerQrRegistry get qrRegistry => _qrRegistry;

  QrParseResult parseQrMeasurement(String rawQr) => _qrRegistry.parse(rawQr);

  Future<({QrParseResult parseResult, BodyMetricEntry? entry})>
      logMeasurementFromQr(String rawQr) async {
    final parsed = _qrRegistry.parse(rawQr);
    if (!parsed.hasUsableMeasurement) {
      return (parseResult: parsed, entry: null);
    }
    final entry = await addBodyMetric(
      weightKg: parsed.weightKg!,
      bodyFatPercent: parsed.bodyFatPercent,
      skeletalMuscleMassKg: parsed.skeletalMuscleMassKg,
      visceralFatLevel: parsed.visceralFatLevel,
      sourceDevice: parsed.displayDevice,
      recordedAt: parsed.recordedAt ?? DateTime.now(),
      notes: parsed.notes ?? 'Imported via ${parsed.displayDevice} QR',
    );
    return (parseResult: parsed, entry: entry);
  }

  Future<BodyMetricEntry> addBodyMetric({
    required double weightKg,
    double? bodyFatPercent,
    double? skeletalMuscleMassKg,
    int? visceralFatLevel,
    String? sourceDevice,
    DateTime? recordedAt,
    String? notes,
  }) async {
    if (!weightKg.isFinite || weightKg < 20.0 || weightKg > 350.0) {
      throw ArgumentError('Body weight must be between 20 and 350 kg.');
    }
    final cleanDevice = sourceDevice != null
        ? AgentSafety.sanitizeText(sourceDevice)
        : null;
    final cleanNotes = notes != null ? AgentSafety.sanitizeText(notes) : null;
    final entry = BodyMetricEntry(
      id: _uuid.v4(),
      recordedAt: recordedAt ?? DateTime.now(),
      weightKg: double.parse(weightKg.toStringAsFixed(2)),
      bodyFatPercent: bodyFatPercent != null && bodyFatPercent.isFinite
          ? double.parse(bodyFatPercent.clamp(2.0, 70.0).toStringAsFixed(2))
          : null,
      skeletalMuscleMassKg:
          skeletalMuscleMassKg != null && skeletalMuscleMassKg.isFinite
              ? double.parse(
                  skeletalMuscleMassKg.clamp(5.0, 150.0).toStringAsFixed(2),
                )
              : null,
      visceralFatLevel: visceralFatLevel?.clamp(1, 30),
      sourceDevice:
          cleanDevice != null && cleanDevice.isNotEmpty ? cleanDevice : null,
      notes: cleanNotes != null && cleanNotes.isNotEmpty ? cleanNotes : null,
    );
    final sortedMetrics = [..._bodyMetrics, entry]
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    _bodyMetrics = _retainTail(
      sortedMetrics,
      AppStateSnapshot.maxImportedBodyMetrics,
    );
    notifyListeners();
    await _persist();
    return entry;
  }

  Future<bool> deleteBodyMetric(String entryId) async {
    final before = _bodyMetrics.length;
    _bodyMetrics = _bodyMetrics.where((m) => m.id != entryId).toList();
    if (_bodyMetrics.length == before) return false;
    notifyListeners();
    await _persist();
    return true;
  }

  /// Retroactively updates an existing body measurement / weigh-in entry.
  /// Passing `null` for optional fields clears them; [sourceDevice] is preserved.
  Future<BodyMetricEntry?> updateBodyMetric({
    required String entryId,
    required double weightKg,
    double? bodyFatPercent,
    double? skeletalMuscleMassKg,
    int? visceralFatLevel,
    DateTime? recordedAt,
    String? notes,
  }) async {
    final idx = _bodyMetrics.indexWhere((m) => m.id == entryId);
    if (idx == -1) return null;
    if (!weightKg.isFinite || weightKg < 20.0 || weightKg > 350.0) {
      throw ArgumentError('weightKg must be between 20 and 350 kg.');
    }
    if (bodyFatPercent != null &&
        (!bodyFatPercent.isFinite ||
            bodyFatPercent < 2.0 ||
            bodyFatPercent > 70.0)) {
      throw ArgumentError('bodyFatPercent must be between 2% and 70%.');
    }
    if (skeletalMuscleMassKg != null &&
        (!skeletalMuscleMassKg.isFinite ||
            skeletalMuscleMassKg < 5.0 ||
            skeletalMuscleMassKg > 150.0 ||
            skeletalMuscleMassKg > weightKg * 0.75)) {
      throw ArgumentError(
        'skeletalMuscleMassKg must be 5–150 kg and at most 75% of body weight.',
      );
    }

    final existing = _bodyMetrics[idx];
    final cleanNotes = notes?.trim();
    final updated = BodyMetricEntry(
      id: existing.id,
      recordedAt: recordedAt ?? existing.recordedAt,
      weightKg: double.parse(weightKg.toStringAsFixed(2)),
      bodyFatPercent: bodyFatPercent != null
          ? double.parse(bodyFatPercent.clamp(2.0, 70.0).toStringAsFixed(2))
          : null,
      skeletalMuscleMassKg: skeletalMuscleMassKg != null
          ? double.parse(
              skeletalMuscleMassKg.clamp(5.0, 150.0).toStringAsFixed(2),
            )
          : null,
      visceralFatLevel: visceralFatLevel?.clamp(1, 30),
      sourceDevice: existing.sourceDevice,
      notes: cleanNotes != null && cleanNotes.isNotEmpty ? cleanNotes : null,
    );

    final next = [..._bodyMetrics]..[idx] = updated;
    next.sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    _bodyMetrics = _retainTail(next, AppStateSnapshot.maxImportedBodyMetrics);
    notifyListeners();
    await _persist();
    return updated;
  }

  /// Restores a previously deleted body metric entry (if not already present).
  Future<bool> restoreBodyMetric(BodyMetricEntry entry) async {
    if (entry.id.isEmpty || _bodyMetrics.any((m) => m.id == entry.id)) {
      return false;
    }
    final sortedMetrics = [..._bodyMetrics, entry]
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    _bodyMetrics = _retainTail(
      sortedMetrics,
      AppStateSnapshot.maxImportedBodyMetrics,
    );
    notifyListeners();
    await _persist();
    return true;
  }

  /// Deletes a completed workout session by ID and persists.
  Future<bool> deleteWorkoutSession(String sessionId) async {
    final before = _sessions.length;
    _sessions = _sessions.where((s) => s.id != sessionId).toList();
    if (_sessions.length == before) return false;
    notifyListeners();
    await _persist();
    return true;
  }

  /// Retroactively updates a completed workout session (date, duration, title,
  /// notes, exercises, sets/weights/reps/RPE) and persists.
  Future<WorkoutSession?> updateWorkoutSession(WorkoutSession updated) async {
    final idx = _sessions.indexWhere((s) => s.id == updated.id);
    if (idx == -1) return null;
    final existing = _sessions[idx];

    final cleanDayName = updated.dayName.trim();
    final cleanNotes = updated.notes?.trim();
    final start = updated.startedAt;
    DateTime? completed = updated.completedAt ?? existing.completedAt;
    if (completed != null && completed.isBefore(start)) {
      completed = start;
    }

    final sanitizedExercises = <WorkoutExerciseLog>[];
    for (final exLog in updated.exercises) {
      if (exLog.exerciseId.trim().isEmpty) continue;
      final sanitizedSets = <SetEntry>[];
      for (int i = 0; i < exLog.sets.length; i++) {
        final s = exLog.sets[i];
        final w = s.weightKg.isFinite ? s.weightKg.clamp(0.0, 1000.0) : 0.0;
        final rpe = s.rpe != null && s.rpe!.isFinite
            ? s.rpe!.clamp(1.0, 10.0)
            : null;
        sanitizedSets.add(
          SetEntry(
            id: s.id.isNotEmpty ? s.id : _uuid.v4(),
            setNumber: i + 1,
            weightKg: double.parse(w.toStringAsFixed(2)),
            targetReps: s.targetReps.clamp(1, 100),
            actualReps: s.actualReps?.clamp(0, 100),
            rpe: rpe,
            completed: s.completed,
            isWarmup: s.isWarmup,
            predictedWeightKg: s.predictedWeightKg,
            predictedReps: s.predictedReps,
            restSeconds: s.restSeconds?.clamp(0, 600),
            comment: s.comment?.trim().isEmpty == true ? null : s.comment?.trim(),
          ),
        );
      }
      sanitizedExercises.add(
        WorkoutExerciseLog(
          id: exLog.id.isNotEmpty ? exLog.id : _uuid.v4(),
          exerciseId: exLog.exerciseId,
          sets: sanitizedSets,
          desiredReps: exLog.desiredReps.clamp(1, 50),
          notes: exLog.notes?.trim().isEmpty == true ? null : exLog.notes?.trim(),
          swappedFromExerciseId: exLog.swappedFromExerciseId,
        ),
      );
    }

    final nextSession = WorkoutSession(
      id: existing.id,
      routineId: updated.routineId.isNotEmpty
          ? updated.routineId
          : existing.routineId,
      trainingDayId: updated.trainingDayId.isNotEmpty
          ? updated.trainingDayId
          : existing.trainingDayId,
      dayName: cleanDayName.isNotEmpty ? cleanDayName : existing.dayName,
      startedAt: start,
      completedAt: completed,
      warmupCardio: updated.warmupCardio,
      postCardio: updated.postCardio,
      exercises: sanitizedExercises,
      notes: cleanNotes != null && cleanNotes.isNotEmpty ? cleanNotes : null,
    );

    final next = [..._sessions]..[idx] = nextSession;
    next.sort((a, b) => a.startedAt.compareTo(b.startedAt));
    _sessions = _retainTail(next, AppStateSnapshot.maxImportedSessions);
    notifyListeners();
    await _persist();
    return nextSession;
  }

  /// Restores a previously deleted workout session (if not already present).
  Future<bool> restoreWorkoutSession(WorkoutSession session) async {
    if (session.id.isEmpty || _sessions.any((s) => s.id == session.id)) {
      return false;
    }
    final merged = [..._sessions, session]
      ..sort((a, b) => a.startedAt.compareTo(b.startedAt));
    _sessions = _retainTail(merged, AppStateSnapshot.maxImportedSessions);
    notifyListeners();
    await _persist();
    return true;
  }

  // ==================== SETTINGS & AGENT STATE MUTATORS ====================

  Future<void> setAggressiveness(ProgressionAggressiveness value) async {
    if (_aggressiveness == value) return;
    _aggressiveness = value;
    notifyListeners();
    await _persist();
  }

  Future<void> setWeightUnit(WeightUnit unit) async {
    if (_weightUnit == unit) return;
    _weightUnit = unit;
    notifyListeners();
    await _persist();
  }

  void _syncActiveSessionSetsForExercise(
    String exerciseId, {
    double? overrideWeightKg,
    int? overrideReps,
  }) {
    final session = _activeSession;
    if (session == null) return;
    final exIdx =
        session.exercises.indexWhere((e) => e.exerciseId == exerciseId);
    if (exIdx < 0) return;

    final log = session.exercises[exIdx];
    final nextReps = overrideReps ?? log.desiredReps;
    final double nextWeight;
    if (overrideWeightKg != null) {
      nextWeight = overrideWeightKg;
    } else {
      final anchor = _activeSessionAnchors[exerciseId];
      final exercise = exerciseById(exerciseId);
      if (anchor != null &&
          exercise != null &&
          !_agentOverrides.containsKey(exerciseId)) {
        nextWeight = _scaleAnchoredWeight(
          exercise: exercise,
          anchorWeightKg: anchor.weightKg,
          anchorReps: anchor.reps,
          targetReps: nextReps,
        );
      } else {
        nextWeight = predictForExercise(exerciseId, desiredReps: nextReps)
            .recommendedWeightKg;
      }
    }

    final updatedSets = log.sets.map((s) {
      if (s.completed || s.isWarmup) return s;
      return s.copyWith(
        weightKg: nextWeight,
        targetReps: nextReps,
        predictedWeightKg: nextWeight,
        predictedReps: nextReps,
      );
    }).toList();

    final updatedLogs = [...session.exercises];
    updatedLogs[exIdx] = log.copyWith(
      desiredReps: nextReps,
      sets: updatedSets,
    );
    _activeSession = session.copyWith(exercises: updatedLogs);
  }

  List<AgentAuditEntry> _boundedAuditLog(List<AgentAuditEntry> entries) {
    if (entries.length <= AppStateSnapshot.maxAuditLogEntries) return entries;
    return entries.sublist(0, AppStateSnapshot.maxAuditLogEntries);
  }

  /// Internal mutator used by [AgentController] to record an override + audit log.
  Future<void> recordAgentOverride({
    required AgentRecommendationOverride override,
    required AgentAuditEntry auditEntry,
  }) async {
    _agentOverrides = {..._agentOverrides, override.exerciseId: override};
    _agentAuditLog = _boundedAuditLog([auditEntry, ..._agentAuditLog]);
    _syncActiveSessionSetsForExercise(
      override.exerciseId,
      overrideWeightKg: override.weightKg,
      overrideReps: override.reps,
    );
    notifyListeners();
    await _persist();
  }

  /// Applies an approved proposal, updates its audit entry, and syncs any
  /// uncompleted sets in the active workout.
  Future<void> applyApprovedOverride({
    required AgentRecommendationOverride override,
    required AgentAuditEntry updatedAuditEntry,
  }) async {
    _agentOverrides = {..._agentOverrides, override.exerciseId: override};
    _agentAuditLog = _agentAuditLog
        .map((e) => e.id == updatedAuditEntry.id ? updatedAuditEntry : e)
        .toList();
    _syncActiveSessionSetsForExercise(
      override.exerciseId,
      overrideWeightKg: override.weightKg,
      overrideReps: override.reps,
    );
    notifyListeners();
    await _persist();
  }

  Future<void> appendAuditEntry(AgentAuditEntry entry) async {
    _agentAuditLog = _boundedAuditLog([entry, ..._agentAuditLog]);
    notifyListeners();
    await _persist();
  }

  Future<void> updateAuditEntry(AgentAuditEntry updated) async {
    _agentAuditLog = _agentAuditLog
        .map((e) => e.id == updated.id ? updated : e)
        .toList();
    notifyListeners();
    await _persist();
  }

  /// Updates an existing audit entry and promotes it to index 0 so a parent
  /// approved `batch` entry is never buried past the Audit Log UI's top slice.
  Future<void> promoteAndUpdateAuditEntry(AgentAuditEntry updated) async {
    final others = _agentAuditLog.where((e) => e.id != updated.id).toList();
    _agentAuditLog = _boundedAuditLog([updated, ...others]);
    notifyListeners();
    await _persist();
  }

  /// Marks a single pending proposal as read/ignored so it clears from the
  /// Coach AI Inbox and remains in the Audit Log as Ignored.
  Future<bool> ignoreProposal(String auditId) async {
    final idx = _agentAuditLog.indexWhere((e) => e.id == auditId);
    if (idx < 0 || _agentAuditLog[idx].status != AgentAuditStatus.proposed) {
      return false;
    }
    final updated = List<AgentAuditEntry>.of(_agentAuditLog);
    updated[idx] = updated[idx].copyWith(status: AgentAuditStatus.ignored);
    _agentAuditLog = updated;
    notifyListeners();
    await _persist();
    return true;
  }

  static Set<String> _boundedDismissedSubgroupKeys(Set<String> keys) {
    if (keys.length <= AppStateSnapshot.maxDismissedSubgroupSuggestionKeys) {
      return keys;
    }
    final list = keys.toList();
    return list
        .sublist(
          list.length - AppStateSnapshot.maxDismissedSubgroupSuggestionKeys,
        )
        .toSet();
  }

  /// Marks a live subgroup optimization proposal as ignored/dismissed so it
  /// clears from Coach AI Inbox immediately and never re-appears across reloads.
  Future<bool> ignoreSubgroupSuggestion(
    SubgroupOptimizationSuggestion suggestion,
  ) async {
    final key = suggestion.suggestionKey;
    if (_dismissedSubgroupSuggestionKeys.contains(key)) return false;
    _dismissedSubgroupSuggestionKeys = _boundedDismissedSubgroupKeys({
      ..._dismissedSubgroupSuggestionKeys,
      key,
    });
    notifyListeners();
    await _persist();
    return true;
  }

  /// Rejects a live subgroup optimization proposal, persisting its dismissal
  /// key so it never re-appears across reloads AND logging a `rejected` audit
  /// entry in the Coaching Activity Log.
  Future<bool> rejectSubgroupSuggestion(
    SubgroupOptimizationSuggestion suggestion,
  ) async {
    final key = suggestion.suggestionKey;
    if (_dismissedSubgroupSuggestionKeys.contains(key)) return false;
    _dismissedSubgroupSuggestionKeys = _boundedDismissedSubgroupKeys({
      ..._dismissedSubgroupSuggestionKeys,
      key,
    });
    final isSwap = suggestion.actionType == 'swap';
    final summary = isSwap
        ? 'Rejected ${suggestion.subgroup.label} focus swap: ${suggestion.replaceExerciseName ?? 'exercise'} → ${suggestion.recommendedExerciseName} on ${suggestion.targetDayName}.'
        : 'Rejected ${suggestion.subgroup.label} focus: ${suggestion.recommendedExerciseName} on ${suggestion.targetDayName}.';
    final auditEntry = AgentAuditEntry(
      id: 'audit_${DateTime.now().microsecondsSinceEpoch}_${_agentAuditLog.length}',
      timestamp: DateTime.now(),
      actor: 'coach-ai',
      action: isSwap ? 'apply_routine_swap' : 'add_routine_exercise',
      summary: summary,
      payload: suggestion.toJson(),
      status: AgentAuditStatus.rejected,
    );
    _agentAuditLog = _boundedAuditLog([auditEntry, ..._agentAuditLog]);
    notifyListeners();
    await _persist();
    return true;
  }

  /// Rejects a safety swap/remove proposal, persisting dismissal and logging a
  /// rejected audit entry (idempotent on double-tap).
  Future<bool> rejectSafetySwapProposal(SafetySwapProposal proposal) async {
    final key = proposal.suggestionKey;
    if (_dismissedSubgroupSuggestionKeys.contains(key)) return false;
    final nextDismissed = Set<String>.of(_dismissedSubgroupSuggestionKeys)
      ..add(key);
    _dismissedSubgroupSuggestionKeys =
        _boundedDismissedSubgroupKeys(nextDismissed);
    _agentAuditLog = _boundedAuditLog([
      AgentAuditEntry(
        id: 'audit_${DateTime.now().microsecondsSinceEpoch}_safety_rej',
        timestamp: DateTime.now(),
        actor: 'coach-ai',
        action: switch (proposal.actionType) {
          'swap' => 'apply_routine_swap',
          'trim_budget' => 'update_routine_exercise',
          _ => 'remove_routine_exercise',
        },
        summary: 'Rejected safety adjustment: ${proposal.headline}',
        status: AgentAuditStatus.rejected,
        payload: {
          'routineId': proposal.routineId,
          'dayId': proposal.dayId,
          'exerciseId': proposal.exerciseId,
          if (proposal.recommendedExerciseId != null)
            'recommendedExerciseId': proposal.recommendedExerciseId,
          if (proposal.recommendedTargetSets != null)
            'recommendedTargetSets': proposal.recommendedTargetSets,
        },
      ),
      ..._agentAuditLog,
    ]);
    notifyListeners();
    await _persist();
    return true;
  }

  /// Ignores (marks as read) a safety swap/remove proposal across app restarts.
  Future<bool> ignoreSafetySwapProposal(SafetySwapProposal proposal) async {
    final key = proposal.suggestionKey;
    if (_dismissedSubgroupSuggestionKeys.contains(key)) return false;
    final nextDismissed = Set<String>.of(_dismissedSubgroupSuggestionKeys)
      ..add(key);
    _dismissedSubgroupSuggestionKeys =
        _boundedDismissedSubgroupKeys(nextDismissed);
    notifyListeners();
    await _persist();
    return true;
  }

  /// Marks all pending audit proposals as read/ignored AND dismisses all
  /// currently active safety & subgroup optimization proposals so the Coach AI
  /// Inbox cleanly reaches "All caught up" in 1 tap.
  Future<int> ignoreAllPendingProposals() async {
    var count = 0;
    final updated = _agentAuditLog.map((e) {
      if (e.status == AgentAuditStatus.proposed) {
        count++;
        return e.copyWith(status: AgentAuditStatus.ignored);
      }
      return e;
    }).toList();

    final nextDismissed = Set<String>.of(_dismissedSubgroupSuggestionKeys);
    for (final s in activeSafetySwapProposals()) {
      if (nextDismissed.add(s.suggestionKey)) {
        count++;
      }
    }
    for (final s in activeSubgroupSuggestions()) {
      if (nextDismissed.add(s.suggestionKey)) {
        count++;
      }
    }

    if (count == 0) return 0;
    _agentAuditLog = updated;
    _dismissedSubgroupSuggestionKeys =
        _boundedDismissedSubgroupKeys(nextDismissed);
    notifyListeners();
    await _persist();
    return count;
  }

  /// Restores a previous override (or clears it if null) and immediately syncs
  /// any uncompleted sets in the active workout back to the restored target.
  Future<void> restoreAgentOverride(
    String exerciseId,
    AgentRecommendationOverride? previous,
  ) async {
    final next = Map<String, AgentRecommendationOverride>.of(_agentOverrides);
    if (previous == null) {
      next.remove(exerciseId);
    } else {
      next[exerciseId] = previous;
    }
    _agentOverrides = next;
    _syncActiveSessionSetsForExercise(
      exerciseId,
      overrideWeightKg: previous?.weightKg,
      overrideReps: previous?.reps,
    );
    notifyListeners();
    await _persist();
  }

  Future<void> clearAgentOverride(String exerciseId) async {
    if (!_agentOverrides.containsKey(exerciseId)) return;
    await restoreAgentOverride(exerciseId, null);
  }

  // ===========================================================================
  // 4-LAYER NUTRITION, BARCODE CACHE & ADAPTIVE TDEE TRAJECTORY
  // ===========================================================================

  /// Logs a food entry for [dateKey] (defaults to today's local date).
  Future<FoodLogEntry> logFoodEntry({
    String? id,
    String? dateKey,
    DateTime? loggedAt,
    MealSlot mealSlot = MealSlot.lunch,
    String? foodId,
    required String name,
    double servings = 1.0,
    String servingLabel = '1 serving',
    required double calories,
    double proteinGrams = 0.0,
    double carbsGrams = 0.0,
    double fatGrams = 0.0,
    String source = 'catalog',
  }) async {
    final now = loggedAt ?? DateTime.now();
    final safeDateKey = isValidDateKey(dateKey)
        ? dateKey!.trim()
        : formatLocalDateKey(now);
    final safeId = (id != null && AgentSafety.isValidId(id))
        ? id
        : 'fl_${_uuid.v4().replaceAll('-', '').substring(0, 12)}';
    final safeSource = validFoodLogSources.contains(source.trim().toLowerCase())
        ? source.trim().toLowerCase()
        : 'custom';
    final safeServings = servings.isFinite
        ? double.parse(servings.clamp(0.05, 50.0).toStringAsFixed(2))
        : 1.0;

    final entry = FoodLogEntry(
      id: safeId,
      dateKey: safeDateKey,
      loggedAt: now,
      mealSlot: mealSlot,
      foodId: (foodId != null && AgentSafety.isValidId(foodId)) ? foodId : null,
      name: AgentSafety.sanitizeText(
        name,
        fallback: 'Logged Meal',
        maxLength: 120,
      ),
      servings: safeServings,
      servingLabel: AgentSafety.sanitizeText(
        servingLabel,
        fallback: '1 serving',
        maxLength: 64,
      ),
      calories: calories.isFinite
          ? double.parse(calories.clamp(0.0, 15000.0).toStringAsFixed(1))
          : 0.0,
      proteinGrams: proteinGrams.isFinite
          ? double.parse(proteinGrams.clamp(0.0, 1500.0).toStringAsFixed(1))
          : 0.0,
      carbsGrams: carbsGrams.isFinite
          ? double.parse(carbsGrams.clamp(0.0, 1500.0).toStringAsFixed(1))
          : 0.0,
      fatGrams: fatGrams.isFinite
          ? double.parse(fatGrams.clamp(0.0, 1500.0).toStringAsFixed(1))
          : 0.0,
      source: safeSource,
    );

    final next = [..._foodLogs, entry]
      ..sort((a, b) => a.loggedAt.compareTo(b.loggedAt));
    _foodLogs = _retainTail(next, AppStateSnapshot.maxImportedFoodLogs);
    notifyListeners();
    await _persist();
    return entry;
  }

  /// Convenience helper to log a [FoodItem] multiplied by [servings].
  Future<FoodLogEntry> logFoodItem(
    FoodItem item, {
    double servings = 1.0,
    MealSlot mealSlot = MealSlot.lunch,
    String? dateKey,
    DateTime? loggedAt,
    String? source,
  }) {
    final safeServings = servings.isFinite ? servings.clamp(0.05, 50.0) : 1.0;
    final resolvedSource = source ??
        (item.barcode != null
            ? 'barcode'
            : (item.isCustom ? 'custom' : 'catalog'));
    return logFoodEntry(
      dateKey: dateKey,
      loggedAt: loggedAt,
      mealSlot: mealSlot,
      foodId: item.id,
      name: item.name,
      servings: safeServings,
      servingLabel: item.servingLabel,
      calories: item.calories * safeServings,
      proteinGrams: item.proteinGrams * safeServings,
      carbsGrams: item.carbsGrams * safeServings,
      fatGrams: item.fatGrams * safeServings,
      source: resolvedSource,
    );
  }

  /// Deletes a logged food entry by [entryId]. Returns the removed entry or null.
  Future<FoodLogEntry?> deleteFoodEntry(String entryId) async {
    final idx = _foodLogs.indexWhere((e) => e.id == entryId);
    if (idx < 0) return null;
    final removed = _foodLogs[idx];
    _foodLogs = [..._foodLogs]..removeAt(idx);
    notifyListeners();
    await _persist();
    return removed;
  }

  /// Restores a previously deleted [FoodLogEntry] (used by 1-tap Revert).
  Future<bool> restoreFoodLogEntry(FoodLogEntry entry) async {
    if (!AgentSafety.isValidId(entry.id)) return false;
    if (_foodLogs.any((e) => e.id == entry.id)) return false;
    final next = [..._foodLogs, entry]
      ..sort((a, b) => a.loggedAt.compareTo(b.loggedAt));
    _foodLogs = _retainTail(next, AppStateSnapshot.maxImportedFoodLogs);
    notifyListeners();
    await _persist();
    return true;
  }

  /// Updates an existing [FoodLogEntry] in place.
  Future<bool> updateFoodEntry(FoodLogEntry updated) async {
    final idx = _foodLogs.indexWhere((e) => e.id == updated.id);
    if (idx < 0) return false;
    final sanitized = FoodLogEntry.fromJson(updated.toJson());
    final next = [..._foodLogs];
    next[idx] = sanitized;
    next.sort((a, b) => a.loggedAt.compareTo(b.loggedAt));
    _foodLogs = _retainTail(next, AppStateSnapshot.maxImportedFoodLogs);
    notifyListeners();
    await _persist();
    return true;
  }

  /// Saves or updates a reusable food in the user's Personal Food Library
  /// (also used to permanently cache Open Food Facts barcode lookups).
  Future<FoodItem> saveCustomFood(FoodItem item) async {
    final safeId = AgentSafety.isValidId(item.id)
        ? item.id
        : 'cf_${_uuid.v4().replaceAll('-', '').substring(0, 12)}';
    final sanitized = FoodItem.fromJson(
      item.copyWith(id: safeId, isCustom: true).toJson(),
    ).copyWith(isCustom: true);

    final idx = _customFoods.indexWhere((f) => f.id == safeId);
    final next = [..._customFoods];
    if (idx >= 0) {
      next[idx] = sanitized;
    } else {
      next.add(sanitized);
    }
    _customFoods = _retainTail(next, AppStateSnapshot.maxImportedCustomFoods);
    notifyListeners();
    await _persist();
    return sanitized;
  }

  /// Deletes a custom or cached food by [foodId]. Returns the removed item or null.
  Future<FoodItem?> deleteCustomFood(String foodId) async {
    final idx = _customFoods.indexWhere((f) => f.id == foodId);
    if (idx < 0) return null;
    final removed = _customFoods[idx];
    _customFoods = [..._customFoods]..removeAt(idx);
    notifyListeners();
    await _persist();
    return removed;
  }

  /// Looks up a barcode offline-first: checks local [customFoods] cache first,
  /// then queries [OpenFoodFactsService] and permanently caches found items.
  Future<FoodItem?> lookupBarcode(String rawBarcode) async {
    final barcode = rawBarcode.trim();
    if (!OpenFoodFactsService.isValidBarcode(barcode)) return null;

    final cached = _customFoods.firstWhereOrNull((f) => f.barcode == barcode);
    if (cached != null) return cached;

    final builtIn =
        FoodCatalog.builtInFoods.firstWhereOrNull((f) => f.barcode == barcode);
    if (builtIn != null) return builtIn;

    final fetched = await _openFoodFactsService.lookupBarcode(barcode);
    if (fetched == null) return null;
    return saveCustomFood(fetched);
  }

  /// Searches Open Food Facts' global database (3.5M+ branded & generic foods)
  /// for [rawQuery]. Selected items can be cached permanently via [saveCustomFood].
  Future<List<FoodItem>> searchOnlineFoods(
    String rawQuery, {
    int pageSize = 15,
  }) async {
    final query = rawQuery.trim();
    if (query.length < 2) return const <FoodItem>[];
    return _openFoodFactsService.searchFoods(query, pageSize: pageSize);
  }

  /// Returns aggregated daily nutrition totals and entries for [dateKey].
  DailyNutritionSummary dailyNutritionSummary(String dateKey) {
    final entries = _foodLogs
        .where((e) => e.dateKey == dateKey)
        .toList()
      ..sort((a, b) => a.loggedAt.compareTo(b.loggedAt));
    return DailyNutritionSummary.fromEntries(dateKey, entries);
  }

  /// Returns the most recently logged distinct [FoodItem]s for 1-tap re-logging.
  List<FoodItem> recentFoodItems({int limit = 12}) {
    final byId = <String, FoodItem>{
      for (final f in FoodCatalog.builtInFoods) f.id: f,
      for (final f in _customFoods) f.id: f,
    };
    final seenKeys = <String>{};
    final results = <FoodItem>[];
    for (int i = _foodLogs.length - 1; i >= 0 && results.length < limit; i--) {
      final log = _foodLogs[i];
      final key = log.foodId ?? log.name.toLowerCase();
      if (!seenKeys.add(key)) continue;
      final existing = log.foodId != null ? byId[log.foodId!] : null;
      if (existing != null) {
        results.add(existing);
      } else {
        final safeServings = log.servings > 0 ? log.servings : 1.0;
        results.add(
          FoodItem(
            id: log.foodId ?? 'recent_${log.id}',
            name: log.name,
            servingLabel: log.servingLabel,
            servingGrams: 100.0,
            calories: double.parse(
              (log.calories / safeServings).toStringAsFixed(1),
            ),
            proteinGrams: double.parse(
              (log.proteinGrams / safeServings).toStringAsFixed(1),
            ),
            carbsGrams: double.parse(
              (log.carbsGrams / safeServings).toStringAsFixed(1),
            ),
            fatGrams: double.parse(
              (log.fatGrams / safeServings).toStringAsFixed(1),
            ),
            category: 'Custom',
            isCustom: true,
          ),
        );
      }
    }
    return results;
  }

  /// Searches the curated offline food bank + user's custom/cached food library.
  List<FoodSearchResult> searchFoods(
    String query, {
    String? category,
    int limit = 50,
  }) {
    return FoodCatalog.searchFoods(
      query,
      _customFoods,
      category: category,
      limit: limit,
    );
  }

  /// Runs the on-device ML Adaptive Energy Balance & Weight Trajectory Engine.
  CalorieTrajectoryReport computeCalorieTrajectory({
    DateTime? now,
    int seriesDays = 90,
  }) {
    final phase = TrainingPhaseType.parse(_trainingPhase);
    final latestMetric = _latestBodyMetricWithBodyFat();
    final staticTargets = _scienceEngine.computeNutritionTargets(
      profile: _userProfile,
      phase: phase,
      latestBodyMetric: latestMetric,
      weeklyTrainingDays: activeRoutine.days.length.clamp(1, 7),
    );
    return _calorieTrajectoryEngine.evaluate(
      bodyMetrics: _bodyMetrics,
      foodLogs: _foodLogs,
      formulaPriorTdeeKcal: staticTargets.estimatedMaintenanceKcal.toDouble(),
      phase: phase,
      sex: _userProfile.sex,
      seriesDays: seriesDays,
      now: now,
    );
  }

  // ===========================================================================
  // DAILY & MULTI-SCHEDULE SUPPLEMENTS + CREATINE REMINDERS
  // ===========================================================================

  /// Adds or updates a [SupplementReminder] and syncs native OS notifications.
  Future<SupplementReminder> upsertSupplementReminder(
    SupplementReminder reminder,
  ) async {
    final safeId = AgentSafety.isValidId(reminder.id)
        ? reminder.id
        : 'supp_${_uuid.v4().replaceAll('-', '').substring(0, 10)}';
    final effectiveAnchor = isValidDateKey(reminder.anchorDateKey)
        ? reminder.anchorDateKey.trim()
        : formatLocalDateKey(DateTime.now());
    final sanitized = SupplementReminder.fromJson(
      reminder.copyWith(id: safeId, anchorDateKey: effectiveAnchor).toJson(),
    );
    final idx = _supplementReminders.indexWhere((r) => r.id == safeId);
    final next = [..._supplementReminders];
    if (idx >= 0) {
      next[idx] = sanitized;
    } else if (next.length < AppStateSnapshot.maxImportedSupplementReminders) {
      next.add(sanitized);
    }
    _supplementReminders = next;
    notifyListeners();
    await _persist();
    await syncSupplementNotifications();
    return sanitized;
  }

  /// Deletes a [SupplementReminder] by [id] and resyncs OS notifications.
  Future<SupplementReminder?> deleteSupplementReminder(String id) async {
    final idx = _supplementReminders.indexWhere((r) => r.id == id);
    if (idx < 0) return null;
    final removed = _supplementReminders[idx];
    _supplementReminders = [..._supplementReminders]..removeAt(idx);
    notifyListeners();
    await _persist();
    await syncSupplementNotifications();
    return removed;
  }

  /// Marks a supplement as taken or untaken for [dateKey] (and optional hourly
  /// [slotKey] `'YYYY-MM-DD-HH'`). Idempotent on duplicate taps.
  Future<bool> setSupplementTaken(
    String supplementId,
    String dateKey,
    bool taken, {
    String source = 'app',
    DateTime? takenAt,
    String? slotKey,
  }) async {
    if (!AgentSafety.isValidId(supplementId) || !isValidDateKey(dateKey)) {
      return false;
    }
    final cleanDateKey = dateKey.trim();
    final safeSource =
        validSupplementLogSources.contains(source.trim().toLowerCase())
            ? source.trim().toLowerCase()
            : 'app';
    final reminder =
        _supplementReminders.firstWhereOrNull((r) => r.id == supplementId);
    final isHourly = reminder?.scheduleType == SupplementScheduleType.hourly;

    String? effectiveSlotKey;
    if (slotKey != null && slotKey.trim().isNotEmpty) {
      final trimmedSlot = slotKey.trim();
      if (!isValidHourlySlotKey(trimmedSlot) ||
          !trimmedSlot.startsWith(cleanDateKey)) {
        return false;
      }
      effectiveSlotKey = trimmedSlot;
    } else if (isHourly && taken) {
      final effectiveTime = takenAt ?? DateTime.now();
      if (formatLocalDateKey(effectiveTime) == cleanDateKey) {
        effectiveSlotKey = formatLocalHourlySlotKey(effectiveTime);
      }
    }

    if (taken) {
      final alreadyLogged = _supplementLogs.any((l) {
        if (l.supplementId != supplementId || l.dateKey != cleanDateKey) {
          return false;
        }
        if (effectiveSlotKey != null) {
          return l.slotKey == effectiveSlotKey;
        }
        return true;
      });
      if (alreadyLogged) return false;

      final entry = SupplementLogEntry(
        supplementId: supplementId,
        dateKey: cleanDateKey,
        takenAt: takenAt ?? DateTime.now(),
        source: safeSource,
        slotKey: effectiveSlotKey,
      );
      final next = [..._supplementLogs, entry]
        ..sort((a, b) => a.takenAt.compareTo(b.takenAt));
      _supplementLogs =
          _retainTail(next, AppStateSnapshot.maxImportedSupplementLogs);
    } else {
      final beforeLen = _supplementLogs.length;
      if (effectiveSlotKey != null) {
        _supplementLogs = _supplementLogs
            .where(
              (l) => !(l.supplementId == supplementId &&
                  l.dateKey == cleanDateKey &&
                  l.slotKey == effectiveSlotKey),
            )
            .toList();
      } else {
        _supplementLogs = _supplementLogs
            .where(
              (l) => !(l.supplementId == supplementId &&
                  l.dateKey == cleanDateKey),
            )
            .toList();
      }
      if (_supplementLogs.length == beforeLen) return false;
    }

    notifyListeners();
    await _persist();
    try {
      await _supplementNotificationBridge.markTakenLocal(
        supplementId,
        effectiveSlotKey ?? cleanDateKey,
        taken,
      );
    } catch (_) {}
    await syncSupplementNotifications();
    return true;
  }

  /// Returns true if [supplementId] has been taken on [dateKey] (or in
  /// [slotKey] when provided).
  bool isSupplementTaken(
    String supplementId,
    String dateKey, {
    String? slotKey,
  }) {
    return _supplementLogs.any((l) {
      if (l.supplementId != supplementId || l.dateKey != dateKey) return false;
      if (slotKey != null && slotKey.isNotEmpty) {
        return l.slotKey == slotKey;
      }
      return true;
    });
  }

  /// Returns how many doses of [supplementId] were logged on [dateKey]
  /// (useful for hourly schedules).
  int supplementDailyDoseCount(String supplementId, String dateKey) {
    return _supplementLogs
        .where((l) => l.supplementId == supplementId && l.dateKey == dateKey)
        .length;
  }

  /// Computes the current consecutive streak of scheduled days for [supplementId].
  /// If today is a due day and not yet taken, counts backward from the most
  /// recent prior due day so the streak does not prematurely drop to 0 mid-day.
  int supplementStreak(String supplementId, {DateTime? now}) {
    final clock = now ?? DateTime.now();
    final today = DateTime(clock.year, clock.month, clock.day);
    final reminder =
        _supplementReminders.firstWhereOrNull((r) => r.id == supplementId);
    final takenDates = _supplementLogs
        .where((l) => l.supplementId == supplementId)
        .map((l) => l.dateKey)
        .toSet();
    if (takenDates.isEmpty) return 0;

    int streak = 0;
    bool checkedFirstDueDay = false;
    for (int offset = 0; offset < 365; offset++) {
      final day = addCalendarDays(today, -offset);
      final dk = formatLocalDateKey(day);
      final isDue = reminder == null || reminder.isDueOnDate(dk);
      if (!isDue) continue;

      if (takenDates.contains(dk)) {
        streak++;
        checkedFirstDueDay = true;
      } else if (!checkedFirstDueDay && offset == 0) {
        // Today is due and not yet logged — allow streak from previous due day.
        checkedFirstDueDay = true;
        continue;
      } else {
        break;
      }
    }
    return streak;
  }

  /// Restores full supplement reminders list (used by 1-tap Revert).
  Future<void> restoreSupplementReminders(
    List<SupplementReminder> reminders,
  ) async {
    _supplementReminders = [...reminders];
    notifyListeners();
    await _persist();
    await syncSupplementNotifications();
  }

  /// Restores full supplement logs list (used by 1-tap Revert).
  Future<void> restoreSupplementLogs(List<SupplementLogEntry> logs) async {
    _supplementLogs = _retainTail(
      [...logs],
      AppStateSnapshot.maxImportedSupplementLogs,
    );
    notifyListeners();
    await _persist();
    await syncSupplementNotifications();
  }

  /// Syncs all configured supplement reminders with the native OS scheduler.
  Future<void> syncSupplementNotifications({DateTime? now}) async {
    final todayKey = formatLocalDateKey(now ?? DateTime.now());
    final takenToday = <String>{
      for (final l in _supplementLogs)
        if (l.dateKey == todayKey) l.supplementId,
    };
    try {
      await _supplementNotificationBridge.syncReminders(
        _supplementReminders,
        takenTodayIds: takenToday,
        todayDateKey: todayKey,
      );
    } catch (_) {
      // Never crash store mutations if platform notification channel is unavailable.
    }
  }

  /// Drains any background OS notification "Mark Taken" completions into
  /// [_supplementLogs] idempotently. Returns the count of newly recorded items.
  Future<int> syncPendingNotificationCompletions() async {
    List<PendingSupplementCompletion> pending;
    try {
      pending = await _supplementNotificationBridge.drainPendingCompletions();
    } catch (_) {
      return 0;
    }
    if (pending.isEmpty) return 0;

    int added = 0;
    final nextLogs = [..._supplementLogs];
    for (final item in pending) {
      if (!AgentSafety.isValidId(item.supplementId)) continue;
      final dateKey = item.normalizedDateKey;
      final slotKey = item.normalizedSlotKey;
      final duplicate = nextLogs.any((l) {
        if (l.supplementId != item.supplementId || l.dateKey != dateKey) {
          return false;
        }
        if (slotKey != null) return l.slotKey == slotKey;
        return true;
      });
      if (duplicate) continue;
      nextLogs.add(
        SupplementLogEntry(
          supplementId: item.supplementId,
          dateKey: dateKey,
          takenAt: item.takenAt,
          source: 'notification',
          slotKey: slotKey,
        ),
      );
      added++;
    }

    if (added > 0) {
      nextLogs.sort((a, b) => a.takenAt.compareTo(b.takenAt));
      _supplementLogs =
          _retainTail(nextLogs, AppStateSnapshot.maxImportedSupplementLogs);
      notifyListeners();
      await _persist();
      await syncSupplementNotifications();
    }
    return added;
  }

  /// Requests Android 13+ notification permission (safe `true` on Web/older OS).
  Future<bool> requestSupplementNotificationPermission() async {
    try {
      return await _supplementNotificationBridge.requestPermission();
    } catch (_) {
      return false;
    }
  }

  /// Returns true when at least one enabled supplement reminder is due today
  /// and has not yet been marked taken today (drives subtle top-bar indicator).
  bool hasDueUntakenSupplementToday({DateTime? now}) {
    final todayKey = formatLocalDateKey(now ?? DateTime.now());
    return _supplementReminders.any(
      (r) => r.enabled && r.isDueOnDate(todayKey) && !isSupplementTaken(r.id, todayKey),
    );
  }

  /// Sends an immediate test push notification with the embedded "Mark Taken"
  /// action for [supplementId].
  Future<bool> sendTestSupplementNotification(String supplementId) async {
    final reminder =
        _supplementReminders.firstWhereOrNull((r) => r.id == supplementId);
    if (reminder == null) return false;
    try {
      return await _supplementNotificationBridge.sendTestNotification(reminder);
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    final bridge = _supplementNotificationBridge;
    if (bridge is NativeSupplementNotificationBridge) {
      bridge.dispose();
    }
    super.dispose();
  }
}

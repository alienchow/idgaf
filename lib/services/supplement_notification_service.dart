import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Serializable payload passed to the native Android supplement alarm scheduler.
class SupplementReminderPayload {
  const SupplementReminderPayload({
    required this.id,
    required this.name,
    required this.doseLabel,
    required this.reminderHour,
    required this.reminderMinute,
    required this.enabled,
    this.scheduleType = 'daily',
    this.intervalHours = 4,
    this.intervalDays = 2,
    this.weekdays = const <int>[1, 3, 5],
    this.anchorDateKey = '',
  });

  final String id;
  final String name;
  final String doseLabel;
  final int reminderHour;
  final int reminderMinute;
  final bool enabled;

  /// One of `'daily'`, `'hourly'`, `'every_n_days'`, or `'weekly'`.
  final String scheduleType;

  /// Interval in hours (`1..12`) used when [scheduleType] is `'hourly'`.
  final int intervalHours;

  /// Interval in days (`2..30`) used when [scheduleType] is `'every_n_days'`.
  final int intervalDays;

  /// ISO weekday list (`1=Mon..7=Sun`) used when [scheduleType] is `'weekly'`.
  final List<int> weekdays;

  /// Anchor `'YYYY-MM-DD'` date used when [scheduleType] is `'every_n_days'`.
  final String anchorDateKey;

  Map<String, dynamic> toMap() => <String, dynamic>{
    'id': id,
    'name': name,
    'doseLabel': doseLabel,
    'reminderHour': reminderHour,
    'reminderMinute': reminderMinute,
    'enabled': enabled,
    'scheduleType': scheduleType,
    'intervalHours': intervalHours,
    'intervalDays': intervalDays,
    'weekdays': weekdays,
    'anchorDateKey': anchorDateKey,
  };
}

/// Completion event queued when the user taps "Mark Taken" directly from an
/// Android notification shade action button.
class PendingSupplementCompletion {
  const PendingSupplementCompletion({
    required this.supplementId,
    required this.dateKey,
    required this.takenAtIso,
    this.slotKey = '',
  });

  final String supplementId;
  final String dateKey;
  final String takenAtIso;

  /// Populated with `'YYYY-MM-DD-HH'` for hourly reminders; empty otherwise.
  final String slotKey;

  DateTime? get takenAt => DateTime.tryParse(takenAtIso);

  static PendingSupplementCompletion? fromMap(Map<Object?, Object?> raw) {
    final supplementId = raw['supplementId']?.toString().trim() ?? '';
    final dateKey = raw['dateKey']?.toString().trim() ?? '';
    final takenAtIso = raw['takenAtIso']?.toString().trim() ?? '';
    final slotKey = raw['slotKey']?.toString().trim() ?? '';
    if (supplementId.isEmpty || dateKey.isEmpty) {
      return null;
    }
    return PendingSupplementCompletion(
      supplementId: supplementId,
      dateKey: dateKey,
      takenAtIso: takenAtIso,
      slotKey: slotKey,
    );
  }
}

typedef SupplementMarkedTakenCallback =
    void Function(PendingSupplementCompletion completion);

/// Offline Flutter <-> Android MethodChannel bridge for native supplement
/// push notifications with embedded "Mark Taken" and "Snooze 1h" buttons.
///
/// Safely no-ops on Web, desktop, iOS, and headless unit tests unless a custom
/// [channel] and [isSupportedOverride] are injected.
class SupplementNotificationService {
  SupplementNotificationService({
    MethodChannel? channel,
    this.isSupportedOverride,
  }) : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'com.ironiq.ironiq_gym_app/supplements';

  final MethodChannel _channel;
  final bool? isSupportedOverride;
  SupplementMarkedTakenCallback? _onMarkedTakenFromNotification;

  bool get isSupported =>
      isSupportedOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  /// Registers a callback invoked immediately when the user taps "Mark Taken"
  /// on a notification while the Flutter engine is alive.
  void setOnMarkedTakenFromNotification(
    SupplementMarkedTakenCallback? callback,
  ) {
    _onMarkedTakenFromNotification = callback;
    if (!isSupported) return;
    try {
      if (callback == null) {
        _channel.setMethodCallHandler(null);
        return;
      }
      _channel.setMethodCallHandler((MethodCall call) async {
        if (call.method == 'onSupplementMarkedTaken') {
          final args = call.arguments;
          if (args is Map<Object?, Object?>) {
            final parsed = PendingSupplementCompletion.fromMap(args);
            if (parsed != null) {
              _onMarkedTakenFromNotification?.call(parsed);
            }
          }
        }
      });
    } on FlutterError {
      // Safe no-op when ServicesBinding is uninitialized in pure Dart tests.
    }
  }

  void dispose() {
    setOnMarkedTakenFromNotification(null);
  }

  /// Requests Android 13+ `POST_NOTIFICATIONS` permission. Returns `true` on
  /// Android <= 12 or when granted; returns `false` when denied or unsupported.
  Future<bool> requestPermission() async {
    if (!isSupported) return false;
    try {
      final granted = await _channel.invokeMethod<bool>(
        'requestNotificationPermission',
      );
      return granted ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } on FlutterError {
      return false;
    }
  }

  /// Syncs active supplement reminder schedules and today's taken flags to
  /// native Android `SharedPreferences` and `AlarmManager`.
  Future<bool> syncReminders({
    required List<SupplementReminderPayload> reminders,
    required Map<String, bool> takenTodayMap,
    required String todayDateKey,
  }) async {
    if (!isSupported) return false;
    try {
      final ok = await _channel.invokeMethod<bool>(
        'syncReminders',
        <String, dynamic>{
          'reminders': reminders.map((r) => r.toMap()).toList(growable: false),
          'takenTodayMap': takenTodayMap,
          'todayDateKey': todayDateKey,
        },
      );
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } on FlutterError {
      return false;
    }
  }

  /// Updates today's taken status locally in native Android `SharedPreferences`
  /// and cancels any active notification for [supplementId] when [taken] is true.
  Future<bool> markTakenLocal({
    required String supplementId,
    required String dateKey,
    required bool taken,
  }) async {
    if (!isSupported) return false;
    try {
      final ok = await _channel.invokeMethod<bool>(
        'markTakenLocal',
        <String, dynamic>{
          'supplementId': supplementId,
          'dateKey': dateKey,
          'taken': taken,
        },
      );
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } on FlutterError {
      return false;
    }
  }

  /// Atomically reads and clears background "Mark Taken" notification actions
  /// queued while the app was closed or backgrounded.
  Future<List<PendingSupplementCompletion>> drainPendingCompletions() async {
    if (!isSupported) return const <PendingSupplementCompletion>[];
    try {
      final rawList = await _channel.invokeMethod<List<Object?>>(
        'drainPendingCompletions',
      );
      if (rawList == null || rawList.isEmpty) {
        return const <PendingSupplementCompletion>[];
      }
      final results = <PendingSupplementCompletion>[];
      for (final entry in rawList) {
        if (entry is Map<Object?, Object?>) {
          final parsed = PendingSupplementCompletion.fromMap(entry);
          if (parsed != null) {
            results.add(parsed);
          }
        }
      }
      return results;
    } on MissingPluginException {
      return const <PendingSupplementCompletion>[];
    } on PlatformException {
      return const <PendingSupplementCompletion>[];
    } on FlutterError {
      return const <PendingSupplementCompletion>[];
    }
  }

  /// Immediately posts a real supplement reminder notification with embedded
  /// "Mark Taken" and "Snooze 1h" buttons so the user can test it in 1 tap.
  Future<bool> sendTestNotification({
    required String supplementId,
    required String name,
    required String doseLabel,
    required String dateKey,
  }) async {
    if (!isSupported) return false;
    try {
      final posted = await _channel.invokeMethod<bool>(
        'sendTestNotification',
        <String, dynamic>{
          'supplementId': supplementId,
          'name': name,
          'doseLabel': doseLabel,
          'dateKey': dateKey,
        },
      );
      return posted ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } on FlutterError {
      return false;
    }
  }
}

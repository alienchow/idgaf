import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/agent/agent_paste_protocol.dart';
import 'package:ironiq_gym_app/data/food_catalog.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/services/open_food_facts_service.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';

class _FakeSupplementNotificationBridge extends SupplementNotificationBridge {
  int syncCount = 0;
  int testPushCount = 0;
  final List<({String id, String key, bool taken})> markTakenCalls = [];
  List<SupplementReminder> lastSyncedReminders = const [];
  Set<String> lastTakenTodayIds = const {};
  final List<PendingSupplementCompletion> pendingQueue = [];

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> syncReminders(
    List<SupplementReminder> reminders, {
    required Set<String> takenTodayIds,
    required String todayDateKey,
  }) async {
    syncCount++;
    lastSyncedReminders = [...reminders];
    lastTakenTodayIds = {...takenTodayIds};
  }

  @override
  Future<void> markTakenLocal(
    String supplementId,
    String dateOrSlotKey,
    bool taken,
  ) async {
    markTakenCalls.add((id: supplementId, key: dateOrSlotKey, taken: taken));
  }

  @override
  Future<List<PendingSupplementCompletion>> drainPendingCompletions() async {
    final drained = [...pendingQueue];
    pendingQueue.clear();
    return drained;
  }

  @override
  Future<bool> sendTestNotification(SupplementReminder reminder) async {
    testPushCount++;
    return true;
  }
}

void main() {
  group('Curated Offline Food Bank & Fuzzy Search', () {
    test('contains >= 80 curated items and matches SG hawker aliases', () {
      expect(FoodCatalog.builtInFoods.length, greaterThanOrEqualTo(80));

      final caifan = FoodCatalog.searchFoods('caifan', const []);
      expect(caifan, isNotEmpty);
      expect(caifan.first.item.name.toLowerCase(), contains('caifan'));

      final kopiO = FoodCatalog.searchFoods('kopi o', const []);
      expect(kopiO, isNotEmpty);
      expect(kopiO.any((r) => r.item.id == 'food_sg_kopi_o'), isTrue);

      final chickenRice = FoodCatalog.searchFoods('chicken rice', const []);
      expect(chickenRice, isNotEmpty);
      expect(
        chickenRice.any((r) => r.item.id == 'food_sg_steamed_chicken_rice'),
        isTrue,
      );

      final ytf = FoodCatalog.searchFoods('ytf', const []);
      expect(ytf, isNotEmpty);
      expect(ytf.first.item.name, contains('Yong Tau Foo'));
    });
  });

  group('OpenFoodFactsService & Permanent Offline Barcode Cache', () {
    test('strictly validates 8-14 digit numeric barcodes and rejects malformed inputs', () async {
      expect(OpenFoodFactsService.isValidBarcode('8888002010231'), isTrue);
      expect(OpenFoodFactsService.isValidBarcode('12345678'), isTrue);
      expect(OpenFoodFactsService.isValidBarcode('1234567'), isFalse);
      expect(OpenFoodFactsService.isValidBarcode('123456789012345'), isFalse);
      expect(OpenFoodFactsService.isValidBarcode('abc12345678'), isFalse);
      expect(OpenFoodFactsService.isValidBarcode('../etc/passwd'), isFalse);

      var fetcherCalled = false;
      final service = OpenFoodFactsService(
        fetcher: (uri, {required timeout, required maxBytes, required userAgent}) async {
          fetcherCalled = true;
          return null;
        },
      );
      expect(await service.lookupBarcode('bad-code'), isNull);
      expect(fetcherCalled, isFalse);
    });

    test('parses valid JSON, guards NaN/negative/oversize, and caches permanently on second scan', () async {
      var fetchCalls = 0;
      Uri? capturedUri;
      String? capturedUa;
      final service = OpenFoodFactsService(
        fetcher: (uri, {required timeout, required maxBytes, required userAgent}) async {
          fetchCalls++;
          capturedUri = uri;
          capturedUa = userAgent;
          return jsonEncode({
            'status': 1,
            'product': {
              'product_name': 'Meiji High Protein Milk\u0007',
              'brands': 'Meiji',
              'serving_size': '250 ml',
              'serving_quantity': 250,
              'nutriments': {
                'energy-kcal_serving': 135,
                'proteins_serving': 15.0,
                'carbohydrates_serving': 12.5,
                'fat_serving': 2.5,
              },
            },
          });
        },
      );

      final storage = InMemoryStorage();
      final store = GymStore(
        storage: storage,
        openFoodFactsService: service,
        seedInitialData: false,
      );
      await store.init();

      // First scan hits OpenFoodFactsService and caches into customFoods.
      final first = await store.lookupBarcode('8888002010231');
      expect(first, isNotNull);
      expect(fetchCalls, 1);
      expect(capturedUri?.scheme, 'https');
      expect(capturedUri?.host, 'world.openfoodfacts.org');
      expect(capturedUa, 'IDGAF-App/1.0');
      expect(first!.name, 'Meiji High Protein Milk'); // control char stripped
      expect(first.calories, 135.0);
      expect(first.proteinGrams, 15.0);
      expect(store.customFoods.any((f) => f.barcode == '8888002010231'), isTrue);

      // Second scan returns cached item offline without network call.
      final second = await store.lookupBarcode('8888002010231');
      expect(second, isNotNull);
      expect(second!.id, first.id);
      expect(fetchCalls, 1);

      // Guard negative / NaN / malformed JSON.
      expect(
        OpenFoodFactsService.parseProductJson(
          '8888002010231',
          jsonEncode({
            'status': 1,
            'product': {
              'product_name': 'Bad Item',
              'nutriments': {'energy-kcal_100g': -50},
            },
          }),
        ),
        isNull,
      );
      expect(
        OpenFoodFactsService.parseProductJson('8888002010231', '{not json'),
        isNull,
      );
    });
  });

  group('Multi-Schedule Supplements, Streaks, Notification Sync & Persistence', () {
    test('supports daily, hourly, everyNDays, and weekly schedules + streak + idempotency', () async {
      final bridge = _FakeSupplementNotificationBridge();
      final storage = InMemoryStorage();
      final store = GymStore(
        storage: storage,
        supplementNotificationBridge: bridge,
        seedInitialData: false,
      );
      await store.init();

      // Default Creatine Monohydrate reminder is pre-seeded.
      expect(store.supplementReminders.length, 1);
      expect(store.supplementReminders.first.id, SupplementReminder.defaultCreatineId);
      expect(store.supplementReminders.first.scheduleSummary, 'Daily · 8:00 PM');

      // Log 3-day Creatine streak (Dec 29, 30, 31) and verify duplicate-tap idempotency.
      final d1 = await store.setSupplementTaken(
        SupplementReminder.defaultCreatineId,
        '2026-12-29',
        true,
      );
      final d2 = await store.setSupplementTaken(
        SupplementReminder.defaultCreatineId,
        '2026-12-30',
        true,
      );
      final d3 = await store.setSupplementTaken(
        SupplementReminder.defaultCreatineId,
        '2026-12-31',
        true,
      );
      final dup = await store.setSupplementTaken(
        SupplementReminder.defaultCreatineId,
        '2026-12-31',
        true,
      );
      expect(d1, isTrue);
      expect(d2, isTrue);
      expect(d3, isTrue);
      expect(dup, isFalse); // idempotent!
      expect(
        store.supplementStreak(
          SupplementReminder.defaultCreatineId,
          now: DateTime(2026, 12, 31, 18),
        ),
        3,
      );

      // Add hourly, every-3-days, and weekly reminders.
      final hourly = await store.upsertSupplementReminder(
        const SupplementReminder(
          id: 'supp_electrolytes',
          name: 'Electrolytes',
          doseLabel: '1 packet',
          scheduleType: SupplementScheduleType.hourly,
          intervalHours: 4,
          reminderHour: 8,
        ),
      );
      expect(hourly.scheduleSummary, 'Every 4h');
      await store.setSupplementTaken(
        hourly.id,
        '2026-12-31',
        true,
        slotKey: '2026-12-31-08',
      );
      await store.setSupplementTaken(
        hourly.id,
        '2026-12-31',
        true,
        slotKey: '2026-12-31-12',
      );
      // Duplicate hourly slot is ignored.
      expect(
        await store.setSupplementTaken(
          hourly.id,
          '2026-12-31',
          true,
          slotKey: '2026-12-31-12',
        ),
        isFalse,
      );
      expect(store.supplementDailyDoseCount(hourly.id, '2026-12-31'), 2);

      final every3 = await store.upsertSupplementReminder(
        const SupplementReminder(
          id: 'supp_vit_d',
          name: 'Vitamin D3',
          doseLabel: '5000 IU',
          scheduleType: SupplementScheduleType.everyNDays,
          intervalDays: 3,
          anchorDateKey: '2026-12-25',
          reminderHour: 9,
        ),
      );
      expect(every3.scheduleSummary, 'Every 3 days · 9:00 AM');
      expect(every3.isDueOnDate('2026-12-25'), isTrue);
      expect(every3.isDueOnDate('2026-12-26'), isFalse);
      expect(every3.isDueOnDate('2026-12-28'), isTrue);
      expect(every3.isDueOnDate('2026-12-31'), isTrue);

      final weekly = await store.upsertSupplementReminder(
        const SupplementReminder(
          id: 'supp_omega',
          name: 'Omega-3',
          doseLabel: '2 caps',
          scheduleType: SupplementScheduleType.weekly,
          weekdays: [1, 3, 5],
          reminderHour: 8,
        ),
      );
      expect(weekly.scheduleSummary, 'Mon, Wed, Fri · 8:00 AM');
      // 2026-12-30 is Wednesday (3), 2026-12-31 is Thursday (4)
      expect(weekly.isDueOnDate('2026-12-30'), isTrue);
      expect(weekly.isDueOnDate('2026-12-31'), isFalse);

      // Background notification "Mark Taken" completion sync.
      bridge.pendingQueue.add(
        PendingSupplementCompletion(
          supplementId: 'supp_vit_d',
          dateKey: '2026-12-31',
          takenAt: DateTime(2026, 12, 31, 9, 5),
        ),
      );
      final synced = await store.syncPendingNotificationCompletions();
      expect(synced, 1);
      expect(store.isSupplementTaken('supp_vit_d', '2026-12-31'), isTrue);

      // Test push notification delegates to bridge.
      expect(
        await store.sendTestSupplementNotification(
          SupplementReminder.defaultCreatineId,
        ),
        isTrue,
      );
      expect(bridge.testPushCount, 1);

      // Full AppStorage JSON round-trip persistence.
      final reloaded = GymStore(storage: storage, seedInitialData: false);
      await reloaded.init();
      expect(reloaded.supplementReminders.length, 4);
      expect(reloaded.isSupplementTaken('supp_vit_d', '2026-12-31'), isTrue);
      expect(reloaded.supplementDailyDoseCount(hourly.id, '2026-12-31'), 2);
    });
  });

  group('Agent Bridge Nutrition & Supplements Commands + Batch + 1-Tap Revert', () {
    test(
      'queues pasted nutrition/supplement writes for Inbox approval, executes, and 1-tap reverts cleanly',
      () async {
        final storage = InMemoryStorage();
        final store = GymStore(storage: storage, seedInitialData: false);
        await store.init();

        final pastePayload = jsonEncode({
          'actor': 'claude-nutrition',
          'ops': [
            {
              'command': 'log_food_entry',
              'args': {
                'dateKey': '2026-12-31',
                'mealSlot': 'lunch',
                'name': 'Chicken Breast Caifan',
                'calories': 520,
                'proteinGrams': 42,
                'carbsGrams': 58,
                'fatGrams': 12,
                'saveToLibrary': true,
              },
            },
            {
              'command': 'save_custom_food',
              'args': {
                'name': 'Home Protein Overnight Oats',
                'calories': 410,
                'proteinGrams': 34,
                'carbsGrams': 48,
                'fatGrams': 9,
                'servingLabel': '1 jar',
                'aliases': ['oats jar'],
              },
            },
            {
              'command': 'log_supplement',
              'args': {
                'supplementId': 'supp_creatine',
                'dateKey': '2026-12-31',
                'taken': true,
              },
            },
            {
              'command': 'update_supplement_reminder',
              'args': {
                'id': 'supp_magnesium',
                'name': 'Magnesium Glycinate',
                'doseLabel': '400 mg',
                'scheduleType': 'weekly',
                'weekdays': [1, 3, 5],
                'reminderHour': 22,
                'reminderMinute': 30,
              },
            },
          ],
        });

        // 1. Pasting mutating commands NEVER mutates silently — queues in Inbox.
        final pasteRes = await AgentPasteProtocol.executePastedInput(
          store.agentController,
          pastePayload,
        );
        expect(pasteRes.ok, isTrue);
        expect(pasteRes.hasQueuedMutations, isTrue);
        expect(store.foodLogs, isEmpty);
        expect(store.customFoods, isEmpty);
        expect(store.isSupplementTaken('supp_creatine', '2026-12-31'), isFalse);

        // 2. User approves the Inbox proposal.
        final approveRes = await store.agentController.executeCommand(
          'approve_proposal',
          {'auditId': pasteRes.queuedProposalAuditId!},
        );
        expect(approveRes.ok, isTrue);
        expect(store.foodLogs.length, 1);
        expect(store.customFoods.length, 2);
        expect(store.isSupplementTaken('supp_creatine', '2026-12-31'), isTrue);
        expect(
          store.supplementReminders.any((r) => r.id == 'supp_magnesium'),
          isTrue,
        );

        // 3. Read commands (get_nutrition_summary & get_full_snapshot) reflect live state.
        final summaryRes = await store.agentController.executeCommand(
          'get_nutrition_summary',
          {'dateKey': '2026-12-31', 'days': 7},
        );
        expect(summaryRes.ok, isTrue);
        expect(summaryRes.data!['today']['totalCalories'], 520.0);
        expect(summaryRes.data!['supplements']['takenCount'], 1);

        final snapshotRes = await store.agentController.executeCommand(
          'get_full_snapshot',
          const {},
        );
        expect(snapshotRes.ok, isTrue);
        expect(snapshotRes.data!['nutritionSummary'], isA<Map<String, dynamic>>());
        expect(
          snapshotRes.data!['nutritionSummary']['supplements']['reminders'],
          isNotEmpty,
        );

        // 4. 1-tap Revert restores pre-batch food logs, custom foods, and supplements!
        final revertRes = await store.agentController.executeCommand(
          'revert_audit_entry',
          {'auditId': pasteRes.queuedProposalAuditId!},
        );
        expect(revertRes.ok, isTrue);
        expect(store.foodLogs, isEmpty);
        expect(store.customFoods, isEmpty);
        expect(store.isSupplementTaken('supp_creatine', '2026-12-31'), isFalse);
        expect(
          store.supplementReminders.any((r) => r.id == 'supp_magnesium'),
          isFalse,
        );
      },
    );

    test('supports delete_food_entry and individual 1-tap revert + AppStorage round-trip', () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: false);
      await store.init();

      final logged = await store.logFoodEntry(
        dateKey: '2026-12-31',
        name: 'Kopi-O Kosong',
        calories: 5,
        mealSlot: MealSlot.breakfast,
      );
      expect(store.foodLogs.length, 1);

      final delRes = await store.agentController.executeCommand(
        'delete_food_entry',
        {'entryId': logged.id},
      );
      expect(delRes.ok, isTrue);
      expect(store.foodLogs, isEmpty);

      final revertDel = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': delRes.auditId!},
      );
      expect(revertDel.ok, isTrue);
      expect(store.foodLogs.length, 1);
      expect(store.foodLogs.first.name, 'Kopi-O Kosong');

      // Reload from AppStorage and verify foodLogs round-trip.
      final reloaded = GymStore(storage: storage, seedInitialData: false);
      await reloaded.init();
      expect(reloaded.foodLogs.length, 1);
      expect(reloaded.foodLogs.first.id, logged.id);
    });

    test(
      'OpenFoodFactsService safely returns null on oversize (>256 KB) payload and throwing fetcher',
      () async {
        final oversizeService = OpenFoodFactsService(
          fetcher: (uri, {required timeout, required maxBytes, required userAgent}) async {
            return 'x' * (OpenFoodFactsService.maxResponseBytes + 10);
          },
        );
        expect(await oversizeService.lookupBarcode('8888002010231'), isNull);

        final throwingService = OpenFoodFactsService(
          fetcher: (uri, {required timeout, required maxBytes, required userAgent}) async {
            throw Exception('socket reset');
          },
        );
        expect(await throwingService.lookupBarcode('8888002010231'), isNull);
      },
    );

    test(
      'hourly supplement UI tap derives current slotKey, calls markTakenLocal, and default anchorDateKey is due today',
      () async {
        final bridge = _FakeSupplementNotificationBridge();
        final store = GymStore(
          storage: InMemoryStorage(),
          supplementNotificationBridge: bridge,
          seedInitialData: false,
        );
        await store.init();

        // Default anchorDateKey ('') on everyNDays reminder is due today.
        final todayKey = formatLocalDateKey(DateTime.now());
        final every3 = await store.upsertSupplementReminder(
          const SupplementReminder(
            id: 'supp_every3_default',
            name: 'Vitamin D',
            doseLabel: '5000 IU',
            scheduleType: SupplementScheduleType.everyNDays,
            intervalDays: 3,
          ),
        );
        expect(every3.anchorDateKey, todayKey);
        expect(every3.isDueOnDate(todayKey), isTrue);

        // Hourly reminder logged without explicit slotKey/takenAt derives current slotKey
        // and forwards it to bridge.markTakenLocal.
        await store.upsertSupplementReminder(
          const SupplementReminder(
            id: 'supp_hydro',
            name: 'Electrolytes',
            doseLabel: '1 scoop',
            scheduleType: SupplementScheduleType.hourly,
            intervalHours: 4,
          ),
        );
        final ok = await store.setSupplementTaken('supp_hydro', todayKey, true);
        expect(ok, isTrue);
        expect(bridge.markTakenCalls, isNotEmpty);
        expect(bridge.markTakenCalls.last.id, 'supp_hydro');
        expect(isValidHourlySlotKey(bridge.markTakenCalls.last.key), isTrue);
        expect(bridge.markTakenCalls.last.taken, isTrue);

        // Invalid slotKeys (impossible date or hour > 23) are rejected.
        expect(
          await store.setSupplementTaken(
            'supp_hydro',
            '2026-02-31',
            true,
            slotKey: '2026-02-31-99',
          ),
          isFalse,
        );
        expect(isValidHourlySlotKey('2026-02-31-99'), isFalse);
        expect(isValidHourlySlotKey('2026-12-31-24'), isFalse);
        expect(isValidHourlySlotKey('2026-12-31-23'), isTrue);
      },
    );

    test(
      'AgentController rejects invalid slotKey, barcode, scheduleType, and non-bool flags',
      () async {
        final store = GymStore(
          storage: InMemoryStorage(),
          seedInitialData: false,
        );
        await store.init();

        final badSlot = await store.agentController.executeCommand(
          'log_supplement',
          {
            'supplementId': 'supp_creatine',
            'dateKey': '2026-12-31',
            'slotKey': '2026-12-31-99',
          },
        );
        expect(badSlot.ok, isFalse);

        final badTaken = await store.agentController.executeCommand(
          'log_supplement',
          {
            'supplementId': 'supp_creatine',
            'dateKey': '2026-12-31',
            'taken': 'yes',
          },
        );
        expect(badTaken.ok, isFalse);

        final badBarcode = await store.agentController.executeCommand(
          'save_custom_food',
          {
            'name': 'Test Bar',
            'calories': 200,
            'barcode': 'not-a-barcode',
          },
        );
        expect(badBarcode.ok, isFalse);

        final badSchedule = await store.agentController.executeCommand(
          'update_supplement_reminder',
          {
            'name': 'Fish Oil',
            'scheduleType': 'every_lunar_eclipse',
          },
        );
        expect(badSchedule.ok, isFalse);

        final badSaveToLib = await store.agentController.executeCommand(
          'log_food_entry',
          {
            'name': 'Chicken',
            'calories': 300,
            'saveToLibrary': 'true',
          },
        );
        expect(badSaveToLib.ok, isFalse);
      },
    );

    test(
      '1-tap Revert restores pre-existing customFood on log_food_entry(saveToLibrary) and handles batch add+update / update+update + notification sync',
      () async {
        final bridge = _FakeSupplementNotificationBridge();
        final store = GymStore(
          storage: InMemoryStorage(),
          supplementNotificationBridge: bridge,
          seedInitialData: false,
        );
        await store.init();

        // Pre-existing custom food.
        await store.saveCustomFood(
          const FoodItem(
            id: 'cf_orig',
            name: 'Original Oats',
            servingLabel: '1 bowl',
            servingGrams: 100,
            calories: 350,
            proteinGrams: 20,
            carbsGrams: 45,
            fatGrams: 8,
            category: 'Custom',
            isCustom: true,
          ),
        );

        // Single log_food_entry with saveToLibrary: true overwriting cf_orig.
        final logRes = await store.agentController.executeCommand(
          'log_food_entry',
          {
            'foodId': 'cf_orig',
            'name': 'Modified Oats',
            'calories': 500,
            'saveToLibrary': true,
          },
        );
        expect(logRes.ok, isTrue);
        expect(
          store.customFoods.firstWhere((f) => f.id == 'cf_orig').name,
          'Modified Oats',
        );

        // Revert MUST restore Original Oats (350 kcal), NOT delete cf_orig!
        final revLog = await store.agentController.executeCommand(
          'revert_audit_entry',
          {'auditId': logRes.auditId!},
        );
        expect(revLog.ok, isTrue);
        expect(store.foodLogs, isEmpty);
        final restoredOrig =
            store.customFoods.firstWhere((f) => f.id == 'cf_orig');
        expect(restoredOrig.name, 'Original Oats');
        expect(restoredOrig.calories, 350.0);

        // Batch: update cf_orig twice + add cf_new then update cf_new + log supplement.
        final batchPayload = jsonEncode({
          'ops': [
            {
              'command': 'save_custom_food',
              'args': {'id': 'cf_orig', 'name': 'Oats V2', 'calories': 400},
            },
            {
              'command': 'save_custom_food',
              'args': {'id': 'cf_orig', 'name': 'Oats V3', 'calories': 450},
            },
            {
              'command': 'save_custom_food',
              'args': {'id': 'cf_new', 'name': 'New Shake V1', 'calories': 200},
            },
            {
              'command': 'save_custom_food',
              'args': {'id': 'cf_new', 'name': 'New Shake V2', 'calories': 250},
            },
            {
              'command': 'log_supplement',
              'args': {
                'supplementId': 'supp_creatine',
                'dateKey': '2026-12-31',
                'taken': true,
              },
            },
          ],
        });
        final pasted = await AgentPasteProtocol.executePastedInput(
          store.agentController,
          batchPayload,
        );
        expect(pasted.ok, isTrue);
        final approved = await store.agentController.executeCommand(
          'approve_proposal',
          {'auditId': pasted.queuedProposalAuditId!},
        );
        expect(approved.ok, isTrue);
        expect(
          store.customFoods.firstWhere((f) => f.id == 'cf_orig').name,
          'Oats V3',
        );
        expect(store.customFoods.any((f) => f.id == 'cf_new'), isTrue);

        final syncsBeforeRevert = bridge.syncCount;
        final revertedBatch = await store.agentController.executeCommand(
          'revert_audit_entry',
          {'auditId': pasted.queuedProposalAuditId!},
        );
        expect(revertedBatch.ok, isTrue);
        // cf_orig restored to Original Oats (not V2!), cf_new deleted, notifications synced!
        expect(
          store.customFoods.firstWhere((f) => f.id == 'cf_orig').name,
          'Original Oats',
        );
        expect(store.customFoods.any((f) => f.id == 'cf_new'), isFalse);
        expect(bridge.syncCount, greaterThan(syncsBeforeRevert));

        // importStateJson also syncs supplement notifications.
        final exported = store.exportStateJson();
        final syncsBeforeImport = bridge.syncCount;
        expect(await store.importStateJson(exported), isTrue);
        expect(bridge.syncCount, greaterThan(syncsBeforeImport));
      },
    );
  });
}

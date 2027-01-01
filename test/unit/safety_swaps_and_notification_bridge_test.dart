import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';

class _DummyAppBinding {}

void main() {
  test('NativeSupplementNotificationBridge never treats release/profile mode as headless test', () {
    // Release/profile APKs have kDebugMode == false and debugBindingType() == null.
    expect(
      NativeSupplementNotificationBridge.isTestOrHeadlessBindingForTest(
        isDebugMode: false,
        bindingType: null,
      ),
      isFalse,
    );
    // Pure-Dart headless unit test (debug mode, no Flutter binding).
    expect(
      NativeSupplementNotificationBridge.isTestOrHeadlessBindingForTest(
        isDebugMode: true,
        bindingType: null,
      ),
      isTrue,
    );
    // Widget test binding in debug mode.
    expect(
      NativeSupplementNotificationBridge.isTestOrHeadlessBindingForTest(
        isDebugMode: true,
        bindingType: AutomatedTestWidgetsFlutterBinding,
      ),
      isTrue,
    );
    // Normal debug Flutter app binding.
    expect(
      NativeSupplementNotificationBridge.isTestOrHeadlessBindingForTest(
        isDebugMode: true,
        bindingType: _DummyAppBinding,
      ),
      isFalse,
    );
  });

  test('activeSafetySwapProposals deduplicates replacement IDs across multiple excluded exercises on the same day', () async {
    final store = GymStore(storage: InMemoryStorage());
    await store.init(now: DateTime(2027, 1, 1, 9, 0));

    final day = store.activeRoutine.days.first;
    expect(day.exercises.length, greaterThanOrEqualTo(2));

    // Exclude the first two exercises on the same day.
    final firstId = day.exercises[0].exerciseId;
    final secondId = day.exercises[1].exerciseId;
    await store.updateUserProfile(
      store.userProfile.copyWith(
        excludedExerciseIds: [firstId, secondId],
      ),
    );

    final proposals = store
        .activeSafetySwapProposals()
        .where((p) => p.dayId == day.id && p.actionType == 'swap')
        .toList();
    expect(proposals.length, greaterThanOrEqualTo(2));
    final recommendedIds =
        proposals.map((p) => p.recommendedExerciseId).whereType<String>().toList();
    expect(
      recommendedIds.toSet().length,
      recommendedIds.length,
      reason: 'Two flagged slots on the same day must never propose the same duplicate replacement',
    );
  });

  test('activeSafetySwapProposals prefers isolations on tie for trim_budget and logs update_routine_exercise on reject', () async {
    final storage = InMemoryStorage();
    final store = GymStore(storage: storage);
    await store.init(now: DateTime(2027, 1, 1, 9, 0));

    // Build a custom routine day with a 4-set compound first and a 4-set isolation second.
    final compound = store.allExercises.firstWhere(isCompoundExercise);
    final isolation = store.allExercises.firstWhere(
      (e) => !isCompoundExercise(e),
    );
    final customRoutine = await store.addCustomRoutine(
      name: 'Budget Tie Test',
      description: 'Test routine for budget tie-break',
      days: [
        TrainingDayTemplate(
          id: 'day_tie',
          name: 'Upper Tie',
          focus: 'Upper',
          exercises: [
            TrainingDayExercise(
              exerciseId: compound.id,
              targetSets: 4,
              targetReps: 8,
            ),
            TrainingDayExercise(
              exerciseId: isolation.id,
              targetSets: 4,
              targetReps: 12,
            ),
          ],
        ),
      ],
    );
    await store.switchRoutine(customRoutine.id);
    await store.setMaxSetsPerDay(6);

    final trims = store
        .activeSafetySwapProposals()
        .where((p) => p.actionType == 'trim_budget')
        .toList();
    expect(trims.length, 1);
    expect(
      trims.first.exerciseId,
      isolation.id,
      reason: 'On a targetSets tie, trim_budget must prefer the isolation exercise over the compound',
    );
    expect(trims.first.recommendedTargetSets, 2);

    // Rejecting the trim proposal must record update_routine_exercise and persist dismissal.
    final rejected = await store.rejectSafetySwapProposal(trims.first);
    expect(rejected, isTrue);
    expect(
      store.activeSafetySwapProposals().where((p) => p.actionType == 'trim_budget'),
      isEmpty,
    );
    expect(store.agentAuditLog.first.action, 'update_routine_exercise');
    expect(store.agentAuditLog.first.status, AgentAuditStatus.rejected);
    expect(store.agentAuditLog.first.payload['recommendedTargetSets'], 2);

    // Idempotent on double-reject.
    expect(await store.rejectSafetySwapProposal(trims.first), isFalse);

    // Dismissal persists across reload.
    final reloaded = GymStore(storage: storage);
    await reloaded.init(now: DateTime(2027, 1, 1, 9, 5));
    expect(
      reloaded.activeSafetySwapProposals().where((p) => p.actionType == 'trim_budget'),
      isEmpty,
    );
  });

  test('activeSafetySwapProposals surfaces severe injury swap and respects ignore persistence', () async {
    final storage = InMemoryStorage();
    final store = GymStore(storage: storage);
    await store.init(now: DateTime(2027, 1, 1, 9, 0));

    await store.updateUserProfile(
      store.userProfile.copyWith(
        activeInjuries: [
          ActiveInjury(
            id: 'inj_shoulder_1',
            region: BodyRegion.shoulder,
            severity: 8,
            notes: 'Acute impingement',
            startedAt: DateTime(2027, 1, 1),
          ),
        ],
      ),
    );

    final proposals = store.activeSafetySwapProposals();
    expect(proposals, isNotEmpty);
    final first = proposals.first;
    expect(first.injuryAdjustment, isNotNull);
    expect(first.isContraindicated, isFalse);

    final ignored = await store.ignoreSafetySwapProposal(first);
    expect(ignored, isTrue);
    expect(
      store.activeSafetySwapProposals().any((p) => p.suggestionKey == first.suggestionKey),
      isFalse,
    );
  });
}

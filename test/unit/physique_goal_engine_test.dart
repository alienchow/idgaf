import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/engine/physique_goal_engine.dart';
import 'package:ironiq_gym_app/models/models.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';

void main() {
  const calc = PhysiqueGoalCalculator();

  group('PhysiqueGoalCalculator evidence-based targets', () {
    test('Asian vs Caucasian healthy BMI and BF% cutoffs reflect WHO Asia-Pacific calibration',
        () {
      const asian40 = UserProfile(
        age: 40,
        sex: BiologicalSex.male,
        ethnicity: EthnicGroup.eastSoutheastAsian,
        heightCm: 175.0,
        goalPreset: PhysiqueGoalPreset.healthy,
      );
      const caucasian40 = UserProfile(
        age: 40,
        sex: BiologicalSex.male,
        ethnicity: EthnicGroup.caucasian,
        heightCm: 175.0,
        goalPreset: PhysiqueGoalPreset.healthy,
      );

      final asianTargets = calc.calculate(asian40);
      final caucTargets = calc.calculate(caucasian40);

      expect(asianTargets.healthyBmiMax, equals(22.9));
      expect(asianTargets.overweightBmiMin, equals(23.0));
      expect(asianTargets.obeseBmiMin, equals(27.5));

      expect(caucTargets.healthyBmiMax, equals(24.9));
      expect(caucTargets.overweightBmiMin, equals(25.0));
      expect(caucTargets.obeseBmiMin, equals(30.0));

      expect(
        asianTargets.healthyBodyFatMax,
        lessThan(caucTargets.healthyBodyFatMax),
      );
      expect(asianTargets.scientificCitations, isNotEmpty);
    });

    test('switching from Healthy to Jacked for 40yo Asian male 175cm increases FFMI, SMM & lowers BF%',
        () {
      const healthyProfile = UserProfile(
        age: 40,
        sex: BiologicalSex.male,
        ethnicity: EthnicGroup.eastSoutheastAsian,
        heightCm: 175.0,
        goalPreset: PhysiqueGoalPreset.healthy,
      );
      final jackedProfile = healthyProfile.copyWith(
        goalPreset: PhysiqueGoalPreset.jacked,
      );

      final healthy = calc.calculate(healthyProfile);
      final jacked = calc.calculate(jackedProfile);

      expect(jacked.targetFfmi, greaterThan(healthy.targetFfmi));
      expect(jacked.targetSmmKg, greaterThan(healthy.targetSmmKg));
      expect(jacked.targetWeightKg, greaterThan(healthy.targetWeightKg));
      expect(jacked.targetBodyFatPercent, lessThan(healthy.targetBodyFatPercent));
      expect(jacked.headlineSummary, contains('Jacked'));
      expect(jacked.headlineSummary, contains('40yo'));
      expect(jacked.headlineSummary, contains('175 cm'));
    });

    test('adjusts dynamically for height, biological sex, age, and custom overrides',
        () {
      final shortMale = calc.calculate(
        const UserProfile(age: 35, sex: BiologicalSex.male, heightCm: 165.0),
      );
      final tallMale = calc.calculate(
        const UserProfile(age: 35, sex: BiologicalSex.male, heightCm: 190.0),
      );
      expect(tallMale.targetWeightKg, greaterThan(shortMale.targetWeightKg));
      expect(tallMale.targetSmmKg, greaterThan(shortMale.targetSmmKg));

      final female40 = calc.calculate(
        const UserProfile(
          age: 40,
          sex: BiologicalSex.female,
          ethnicity: EthnicGroup.eastSoutheastAsian,
          heightCm: 165.0,
          goalPreset: PhysiqueGoalPreset.healthy,
        ),
      );
      final male40 = calc.calculate(
        const UserProfile(
          age: 40,
          sex: BiologicalSex.male,
          ethnicity: EthnicGroup.eastSoutheastAsian,
          heightCm: 165.0,
          goalPreset: PhysiqueGoalPreset.healthy,
        ),
      );
      expect(female40.healthyBodyFatMin, greaterThan(male40.healthyBodyFatMin));
      expect(female40.targetSmmKg, lessThan(male40.targetSmmKg));

      // Age adjustment: 60yo has gentler FFMI ceiling & higher healthy BF% band than 30yo
      final age30 = calc.calculate(
        const UserProfile(age: 30, goalPreset: PhysiqueGoalPreset.jacked),
      );
      final age60 = calc.calculate(
        const UserProfile(age: 60, goalPreset: PhysiqueGoalPreset.jacked),
      );
      expect(age60.targetFfmi, lessThan(age30.targetFfmi));
      expect(age60.healthyBodyFatMax, greaterThan(age30.healthyBodyFatMax));

      // Custom goal respects user numbers while preserving healthy reference ranges
      final custom = calc.calculate(
        const UserProfile(
          age: 40,
          sex: BiologicalSex.male,
          ethnicity: EthnicGroup.eastSoutheastAsian,
          heightCm: 175.0,
          goalPreset: PhysiqueGoalPreset.custom,
          customTargetWeightKg: 76.0,
          customTargetBodyFatPercent: 14.0,
        ),
      );
      expect(custom.targetWeightKg, equals(76.0));
      expect(custom.targetBodyFatPercent, equals(14.0));
      expect(custom.healthyBmiMax, equals(22.9));

      // Custom goal with ONLY body fat % provided recomputes targetWeightKg consistently
      final customBfOnly = calc.calculate(
        const UserProfile(
          age: 40,
          sex: BiologicalSex.male,
          ethnicity: EthnicGroup.eastSoutheastAsian,
          heightCm: 175.0,
          goalPreset: PhysiqueGoalPreset.custom,
          customTargetBodyFatPercent: 10.0,
        ),
      );
      expect(
        customBfOnly.targetWeightKg,
        closeTo(customBfOnly.targetLeanMassKg / 0.9, 0.2),
      );
    });

    test('AgentController get_profile, update_profile, and get_physique_targets work and persist',
        () async {
      final storage = InMemoryStorage();
      final store = GymStore(storage: storage, seedInitialData: false);
      await store.init();

      final update = await store.agentController.executeCommand(
        'update_profile',
        {
          'age': 42,
          'sex': 'male',
          'ethnicity': 'eastSoutheastAsian',
          'heightCm': 178.0,
          'goalPreset': 'healthy',
        },
        actor: 'coach-agent',
      );
      expect(update.ok, isTrue);
      expect(store.userProfile.age, equals(42));
      expect(store.userProfile.heightCm, equals(178.0));
      expect(store.userProfile.goalPreset, PhysiqueGoalPreset.healthy);

      final targetsRes = await store.agentController.executeCommand(
        'get_physique_targets',
        const {},
      );
      expect(targetsRes.ok, isTrue);
      expect(targetsRes.data!['healthyBmiRange'], equals([18.5, 22.9]));

      // Verify persistence round-trip
      final reloaded = GymStore(storage: storage, seedInitialData: false);
      await reloaded.init();
      expect(reloaded.userProfile.age, equals(42));
      expect(reloaded.userProfile.goalPreset, PhysiqueGoalPreset.healthy);
    });
  });
}

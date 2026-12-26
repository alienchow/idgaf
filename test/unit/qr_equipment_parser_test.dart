import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/engine/qr_equipment_parser.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';

class _CustomTanitaProParser implements BodyScannerQrParser {
  @override
  String get id => 'tanita_pro_custom';

  @override
  String get vendorName => 'Tanita MC-780';

  @override
  List<String> get supportedModels => const ['Tanita MC-780'];

  @override
  bool canParse(String raw) => raw.startsWith('TANITAPRO:');

  @override
  QrParseResult parse(String raw) {
    final parts = raw.split(':');
    final wt = double.tryParse(parts.length > 1 ? parts[1] : '');
    return QrParseResult(
      ok: wt != null,
      parserId: id,
      vendorName: vendorName,
      deviceModel: 'Tanita MC-780',
      weightKg: wt,
      bodyFatPercent: 14.2,
      skeletalMuscleMassKg: 37.5,
    );
  }
}

void main() {
  group('BodyScannerQrRegistry & InBodyQrParser', () {
    final registry = BodyScannerQrRegistry();

    test('parses InBody URL with kg metrics, SMM, PBF, VFL, and date', () {
      const qr =
          'https://inbody.com/result?model=InBody%20570&wt=78.4&smm=36.2&pbf=15.4&vfl=6&unit=kg&date=2026-01-15';
      final res = registry.parse(qr);
      expect(res.ok, isTrue);
      expect(res.parserId, equals('inbody'));
      expect(res.displayDevice, equals('InBody 570'));
      expect(res.weightKg, closeTo(78.4, 0.01));
      expect(res.skeletalMuscleMassKg, closeTo(36.2, 0.01));
      expect(res.bodyFatPercent, closeTo(15.4, 0.01));
      expect(res.visceralFatLevel, equals(6));
      expect(res.requiresManualConfirmation, isFalse);
    });

    test('parses InBody pipe format with lbs conversion and BFM -> PBF derivation',
        () {
      const qr = 'INBODY|MODEL:InBody 770|WT:176.37|SMM:81.57|BFM:26.45|UNIT:lb';
      final res = registry.parse(qr);
      expect(res.ok, isTrue);
      expect(res.displayDevice, equals('InBody 770'));
      expect(res.weightKg, closeTo(80.0, 0.1));
      expect(res.skeletalMuscleMassKg, closeTo(37.0, 0.1));
      expect(res.bodyFatPercent, closeTo(15.0, 0.2));
    });

    test('parses InBody JSON payload cleanly', () {
      const qr =
          '{"device":"InBody 270","weightKg":74.5,"skeletalMuscleMassKg":35.1,"bodyFatPercent":14.8,"vfl":5}';
      final res = registry.parse(qr);
      expect(res.ok, isTrue);
      expect(res.displayDevice, equals('InBody 270'));
      expect(res.weightKg, equals(74.5));
      expect(res.bodyFatPercent, equals(14.8));
      expect(res.skeletalMuscleMassKg, equals(35.1));
      expect(res.visceralFatLevel, equals(5));
    });

    test('recognizes InBody portal-only URL safely without fetching', () {
      const qr = 'https://lookinbody.inbody.com/Result/ABC123XYZ';
      final res = registry.parse(qr);
      expect(res.ok, isTrue);
      expect(res.vendorName, equals('InBody'));
      expect(res.requiresManualConfirmation, isTrue);
      expect(res.hasUsableMeasurement, isFalse);
    });

    test('parses GenericScaleQrParser (Tanita/Seca/Evolt/JSON) without InBody hijacking and supports pluggable custom parsers',
        () {
      const secaQr =
          '{"vendor":"Seca mBCA","weight":81.2,"pbf":16.5,"smm":38.0}';
      final secaRes = registry.parse(secaQr);
      expect(secaRes.ok, isTrue);
      expect(secaRes.parserId, equals('generic_scale'));
      expect(secaRes.vendorName, equals('Seca mBCA'));
      expect(secaRes.weightKg, equals(81.2));

      const tanitaQr = 'tanita://scan?weight=74.0&smm=34.0&pbf=15.0';
      final tanitaRes = registry.parse(tanitaQr);
      expect(tanitaRes.ok, isTrue);
      expect(tanitaRes.parserId, equals('generic_scale'));
      expect(tanitaRes.vendorName, equals('Tanita'));

      final customRegistry = BodyScannerQrRegistry();
      customRegistry.registerParser(_CustomTanitaProParser());
      final customRes = customRegistry.parse('TANITAPRO:76.5');
      expect(customRes.ok, isTrue);
      expect(customRes.parserId, equals('tanita_pro_custom'));
      expect(customRes.weightKg, equals(76.5));
    });

    test('rejects oversized, out-of-bounds, impossible SMM, and unsafe URI scheme QR payloads',
        () {
      final badPayloads = [
        '',
        'x' * (BodyScannerQrRegistry.maxRawBytes + 10),
        'INBODY|WT:999.0|PBF:15.0',
        'INBODY|WT:75.0|PBF:95.0',
        'INBODY|WT:75.0|SMM:200.0',
        'INBODY|WT:50.0|SMM:45.0', // SMM > 75% of body weight
        'INBODY|WT:NaN|PBF:15.0',
        'javascript:alert(1)',
        'javascript://scale?weight=75',
        'javascript:alert(1)//INBODY|WT:75|PBF:15',
        'javascript:alert(1);inbody;wt:75;smm:35;pbf:15',
        'data:text/plain,weight=75',
        'data:text/html,<script>alert(1)</script>;INBODY;WT:75',
        'file:///etc/passwd|INBODY|WT:75',
        '<script>alert(1)</script>',
        '{"device":"InBody","weight":"not_a_number"}',
      ];
      for (final raw in badPayloads) {
        final res = registry.parse(raw);
        expect(res.ok, isFalse, reason: 'Should reject: $raw');
        expect(res.hasUsableMeasurement, isFalse, reason: 'Should reject: $raw');
      }
    });

    test('GymStore.logMeasurementFromQr, dryRun=true, and revert_audit_entry work end-to-end',
        () async {
      final store = GymStore(storage: InMemoryStorage(), seedInitialData: false);
      await store.init();

      const qr =
          'INBODY|MODEL:InBody 570|WT:79.1|SMM:37.4|PBF:15.2|VFL:5';

      // dryRun=true validates without logging
      final dryRes = await store.agentController.executeCommand(
        'import_qr_measurement',
        {'rawQr': qr, 'dryRun': true},
        actor: 'qr-agent',
      );
      expect(dryRes.ok, isTrue);
      expect(store.bodyMetrics, isEmpty);

      final live = await store.agentController.executeCommand(
        'import_qr_measurement',
        {'rawQr': qr},
        actor: 'qr-agent',
      );
      expect(live.ok, isTrue);
      expect(store.bodyMetrics.length, equals(1));
      expect(store.bodyMetrics.first.sourceDevice, equals('InBody 570'));
      expect(store.bodyMetrics.first.visceralFatLevel, equals(5));

      // Reverting import_qr_measurement deletes the logged BodyMetricEntry
      final revert = await store.agentController.executeCommand(
        'revert_audit_entry',
        {'auditId': live.auditId!},
      );
      expect(revert.ok, isTrue);
      expect(store.bodyMetrics, isEmpty);
    });
  });
}

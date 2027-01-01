import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../agent/agent_safety.dart';

/// Structured result returned by a [BodyScannerQrParser].
@immutable
class QrParseResult {
  const QrParseResult({
    required this.ok,
    required this.parserId,
    required this.vendorName,
    this.deviceModel,
    this.weightKg,
    this.bodyFatPercent,
    this.skeletalMuscleMassKg,
    this.visceralFatLevel,
    this.recordedAt,
    this.requiresManualConfirmation = false,
    this.notes,
    this.error,
  });

  final bool ok;
  final String parserId;
  final String vendorName;
  final String? deviceModel;
  final double? weightKg;
  final double? bodyFatPercent;
  final double? skeletalMuscleMassKg;
  final int? visceralFatLevel;
  final DateTime? recordedAt;
  final bool requiresManualConfirmation;
  final String? notes;
  final String? error;

  String get displayDevice =>
      (deviceModel != null && deviceModel!.isNotEmpty)
          ? deviceModel!
          : vendorName;

  bool get hasUsableMeasurement => ok && weightKg != null && !requiresManualConfirmation;

  Map<String, dynamic> toJson() => {
        'ok': ok,
        'parserId': parserId,
        'vendorName': vendorName,
        if (deviceModel != null) 'deviceModel': deviceModel,
        if (weightKg != null) 'weightKg': weightKg,
        if (bodyFatPercent != null) 'bodyFatPercent': bodyFatPercent,
        if (skeletalMuscleMassKg != null)
          'skeletalMuscleMassKg': skeletalMuscleMassKg,
        if (visceralFatLevel != null) 'visceralFatLevel': visceralFatLevel,
        if (recordedAt != null) 'recordedAt': recordedAt!.toIso8601String(),
        'requiresManualConfirmation': requiresManualConfirmation,
        if (notes != null) 'notes': notes,
        if (error != null) 'error': error,
      };
}

/// Pluggable interface for equipment QR code parsers (InBody, Tanita, Seca,
/// Evolt, Omron, or custom gym body-composition scanners).
abstract class BodyScannerQrParser {
  String get id;
  String get vendorName;
  List<String> get supportedModels;

  bool canParse(String raw);
  QrParseResult parse(String raw);
}

/// Extensible registry of equipment QR parsers.
///
/// Security invariants:
/// - Caps raw payload size at [maxRawBytes] (8 KiB).
/// - Never auto-fetches or opens untrusted URLs.
/// - Enforces strict physiological bounds on all parsed measurements.
class BodyScannerQrRegistry {
  BodyScannerQrRegistry({List<BodyScannerQrParser>? parsers})
      : _parsers = List<BodyScannerQrParser>.from(
          parsers ??
              [
                InBodyQrParser(),
                GenericScaleQrParser(),
              ],
        );

  static const int maxRawBytes = 8 * 1024; // 8 KiB cap
  static const Set<String> blockedSchemes = {
    'javascript',
    'data',
    'file',
    'vbscript',
    'blob',
  };

  final List<BodyScannerQrParser> _parsers;

  List<BodyScannerQrParser> get registeredParsers =>
      List.unmodifiable(_parsers);

  /// Registers a new vendor parser with higher priority than the generic fallback.
  void registerParser(BodyScannerQrParser parser) {
    _parsers.removeWhere((p) => p.id == parser.id);
    final genericIdx = _parsers.indexWhere((p) => p.id == 'generic_scale');
    if (genericIdx >= 0) {
      _parsers.insert(genericIdx, parser);
    } else {
      _parsers.add(parser);
    }
  }

  static bool _hasBlockedScheme(String cleaned) {
    final lower = cleaned.toLowerCase();
    for (final bad in blockedSchemes) {
      if (lower.startsWith('$bad:')) return true;
    }
    final uri = Uri.tryParse(cleaned);
    if (uri != null && uri.hasScheme) {
      if (blockedSchemes.contains(uri.scheme.toLowerCase())) return true;
    }
    return false;
  }

  QrParseResult parse(String raw) {
    if (raw.isEmpty || raw.length > maxRawBytes) {
      return const QrParseResult(
        ok: false,
        parserId: 'registry',
        vendorName: 'Unknown',
        error: 'QR payload is empty or exceeds maximum 8 KiB size limit.',
      );
    }
    final cleaned = raw.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'), '').trim();
    if (cleaned.isEmpty) {
      return const QrParseResult(
        ok: false,
        parserId: 'registry',
        vendorName: 'Unknown',
        error: 'QR payload contained no readable content.',
      );
    }
    if (_hasBlockedScheme(cleaned)) {
      return const QrParseResult(
        ok: false,
        parserId: 'registry',
        vendorName: 'Unknown',
        error: 'Blocked unsafe URI scheme in QR payload.',
      );
    }

    QrParseResult? firstFailure;
    for (final parser in _parsers) {
      if (parser.canParse(cleaned)) {
        final result = parser.parse(cleaned);
        if (result.ok) return result;
        firstFailure ??= result;
      }
    }

    return firstFailure ??
        const QrParseResult(
          ok: false,
          parserId: 'registry',
          vendorName: 'Unknown',
          error:
              'Unrecognized body-scanner QR format. Supported: InBody (270/370S/570/770/970/Dial) and generic JSON/URL/key-value smart scales.',
        );
  }
}

/// Primary parser for InBody body composition analyzers
/// (InBody 270, 370S, 570, 770, 970, and InBody Dial).
class InBodyQrParser implements BodyScannerQrParser {
  @override
  String get id => 'inbody';

  @override
  String get vendorName => 'InBody';

  @override
  List<String> get supportedModels => const [
        'InBody 270',
        'InBody 370S',
        'InBody 570',
        'InBody 770',
        'InBody 970',
        'InBody Dial',
      ];

  static const double _lbsToKg = 0.45359237;
  static const List<String> _otherVendors = [
    'tanita',
    'seca',
    'evolt',
    'omron',
    'withings',
    'garmin',
  ];

  @override
  bool canParse(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('inbody') ||
        lower.startsWith('inbody://') ||
        lower.contains('ibdata=')) {
      return true;
    }
    if (_otherVendors.any(lower.contains)) return false;
    return lower.contains('smm') &&
        (lower.contains('pbf') || lower.contains('bfm'));
  }

  @override
  QrParseResult parse(String raw) {
    final lower = raw.toLowerCase();

    // 1. JSON payload
    if (raw.startsWith('{')) {
      return _parseJson(raw);
    }

    // 2. URL / deep-link payload (inbody.com / qrcode.inbody.com?IBData=... / inbody://)
    final uri = Uri.tryParse(raw);
    if (uri != null &&
        uri.hasScheme &&
        (uri.scheme.toLowerCase() == 'https' ||
            uri.scheme.toLowerCase() == 'http' ||
            uri.scheme.toLowerCase() == 'inbody')) {
      return _parseUrl(uri);
    }

    // 2b. Raw pasted IBData=... string without URL wrapper
    if (lower.startsWith('ibdata=')) {
      final parsed = _parseIbData(raw.substring('ibdata='.length));
      if (parsed != null) return parsed;
    }

    // 3. Pipe / semicolon / newline delimited key-value format
    // e.g. INBODY|MODEL:InBody 570|WT:78.4|SMM:36.2|PBF:15.4|VFL:6
    if (lower.contains('|') || lower.contains(';') || lower.contains('\n')) {
      return _parseKeyValueText(raw);
    }

    return const QrParseResult(
      ok: false,
      parserId: 'inbody',
      vendorName: 'InBody',
      error: 'Could not extract InBody measurements from QR payload.',
    );
  }

  QrParseResult _parseJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return const QrParseResult(
          ok: false,
          parserId: 'inbody',
          vendorName: 'InBody',
          error: 'Invalid InBody JSON object.',
        );
      }
      final flat = <String, String>{};
      for (final entry in decoded.entries) {
        if (entry.key is String && entry.value != null) {
          flat[(entry.key as String).toLowerCase()] = entry.value.toString();
        }
      }
      return _buildFromFieldMap(flat, defaultModel: 'InBody');
    } catch (_) {
      return const QrParseResult(
        ok: false,
        parserId: 'inbody',
        vendorName: 'InBody',
        error: 'Malformed InBody JSON payload.',
      );
    }
  }

  QrParseResult _parseUrl(Uri uri) {
    final flat = <String, String>{
      for (final e in uri.queryParameters.entries)
        e.key.toLowerCase(): e.value,
    };

    // Real InBody hardware result-sheet QR format:
    // https://qrcode.inbody.com?IBData=270-<serial>!!!<HHHH><AAAA><M/F><YYYYMMDDHHMMSS><fixed-width metrics>
    final ibData = flat['ibdata'];
    if (ibData != null && ibData.isNotEmpty) {
      final parsedIb = _parseIbData(ibData);
      if (parsedIb != null) return parsedIb;
    }

    // Portal-only InBody URL (no inline measurement query params):
    // Recognize vendor cleanly, NEVER auto-fetch untrusted remote URLs!
    final hasMetrics = flat.containsKey('wt') ||
        flat.containsKey('weight') ||
        flat.containsKey('weightkg') ||
        flat.containsKey('smm') ||
        flat.containsKey('pbf');
    if (!hasMetrics) {
      return const QrParseResult(
        ok: true,
        parserId: 'inbody',
        vendorName: 'InBody',
        deviceModel: 'InBody Result Sheet',
        requiresManualConfirmation: true,
        notes:
            'InBody cloud result link detected. For on-device privacy & security, IDGAF does not auto-fetch external URLs—please confirm or enter the values from your InBody sheet.',
      );
    }

    return _buildFromFieldMap(flat, defaultModel: 'InBody');
  }

  /// Parses InBody hardware `IBData` fixed-width result-sheet payloads
  /// (e.g. InBody 270 / 370S / 570 / 770 QR codes from `qrcode.inbody.com?IBData=...`).
  ///
  /// Anchors on `<HHHH><AAAA><M|F><YYYYMMDDHHMMSS>` and enforces strict
  /// physiological + physics self-consistency (`FFM + BFM ≈ Weight`,
  /// `BFM / Weight × 100 ≈ PBF`, `Weight / Height² ≈ BMI`) so unknown future
  /// firmware layouts safely fall back to manual confirmation instead of
  /// importing mis-aligned numbers.
  QrParseResult? _parseIbData(String ibData) {
    final anchorRegex = RegExp(
      r'([0-9]{4})([0-9]{4})([MF])(20\d{2})(0[1-9]|1[0-2])(0[1-9]|[12]\d|3[01])([01]\d|2[0-3])([0-5]\d)([0-5]\d)',
    );
    final match = anchorRegex.firstMatch(ibData);
    if (match == null) return null;

    final base = match.end;
    if (ibData.length < base + 92) return null;

    int? readInt(int relOffset, int length) {
      final start = base + relOffset;
      final end = start + length;
      if (start < 0 || end > ibData.length) return null;
      final slice = ibData.substring(start, end);
      if (!RegExp(r'^[0-9]+$').hasMatch(slice)) return null;
      return int.tryParse(slice);
    }

    double? readTenths(int relOffset) {
      final v = readInt(relOffset, 4);
      return v == null ? null : v / 10.0;
    }

    final heightCm = int.parse(match.group(1)!) / 10.0;
    final bfmKg = readTenths(24);
    final ffmKg = readTenths(48);
    final weightKg = readTenths(52);
    final smmKg = readTenths(68);
    final bmi = readTenths(81);
    final pbf = readTenths(85);
    final inBodyScore = readInt(89, 3);
    final bmrKcal = readInt(111, 4);
    final whrRaw = readInt(115, 4);

    if (bfmKg == null ||
        ffmKg == null ||
        weightKg == null ||
        smmKg == null ||
        bmi == null ||
        pbf == null) {
      return null;
    }

    // Physiological bounds (fail-closed)
    if (heightCm < 80.0 || heightCm > 250.0) return null;
    if (weightKg < 20.0 || weightKg > 300.0) return null;
    if (pbf < 2.0 || pbf > 70.0) return null;
    if (smmKg < 5.0 ||
        smmKg > 120.0 ||
        smmKg > weightKg * 0.75 ||
        smmKg >= ffmKg) {
      return null;
    }

    // Physics self-consistency guards (fail-closed)
    if (((ffmKg + bfmKg) - weightKg).abs() > 1.0) return null;
    final expectedPbf = (bfmKg / weightKg) * 100.0;
    if ((expectedPbf - pbf).abs() > 1.5) return null;
    final heightM = heightCm / 100.0;
    final expectedBmi = weightKg / (heightM * heightM);
    if ((expectedBmi - bmi).abs() > 1.5) return null;

    // Device model from prefix before first '-' (e.g. "270-..." -> "InBody 270")
    String modelName = 'InBody';
    final dashIdx = ibData.indexOf('-');
    if (dashIdx > 0 && dashIdx <= 6) {
      final prefix = ibData.substring(0, dashIdx).trim();
      if (RegExp(r'^[0-9]{3}[A-Za-z]?$').hasMatch(prefix)) {
        modelName = 'InBody $prefix';
      }
    }

    final year = int.parse(match.group(4)!);
    final month = int.parse(match.group(5)!);
    final day = int.parse(match.group(6)!);
    final recordedAt = DateTime(
      year,
      month,
      day,
      int.parse(match.group(7)!),
      int.parse(match.group(8)!),
      int.parse(match.group(9)!),
    );
    // Reject impossible calendar dates that DateTime silently rolls over (e.g. Feb 31)
    if (recordedAt.year != year ||
        recordedAt.month != month ||
        recordedAt.day != day) {
      return null;
    }

    final noteParts = <String>[];
    if (inBodyScore != null && inBodyScore > 0 && inBodyScore <= 120) {
      noteParts.add('InBody Score $inBodyScore');
    }
    if (bmrKcal != null && bmrKcal >= 500 && bmrKcal <= 6000) {
      noteParts.add('BMR $bmrKcal kcal');
    }
    if (bmi >= 10.0 && bmi <= 70.0) {
      noteParts.add('BMI ${bmi.toStringAsFixed(1)}');
    }
    if (whrRaw != null && whrRaw >= 50 && whrRaw <= 150) {
      noteParts.add('WHR ${(whrRaw / 100.0).toStringAsFixed(2)}');
    }

    return QrParseResult(
      ok: true,
      parserId: id,
      vendorName: vendorName,
      deviceModel: modelName,
      weightKg: double.parse(weightKg.toStringAsFixed(2)),
      bodyFatPercent: double.parse(pbf.toStringAsFixed(2)),
      skeletalMuscleMassKg: double.parse(smmKg.toStringAsFixed(2)),
      recordedAt: recordedAt,
      notes: noteParts.isEmpty ? null : noteParts.join(' · '),
    );
  }

  QrParseResult _parseKeyValueText(String raw) {
    final flat = <String, String>{};
    final tokens = raw.split(RegExp(r'[|;\n,]+'));
    for (final tok in tokens) {
      final t = tok.trim();
      if (t.isEmpty) continue;
      final sepIdx = t.indexOf(RegExp(r'[:=]'));
      if (sepIdx <= 0) {
        if (t.toLowerCase().startsWith('inbody')) {
          flat['model'] = t;
        }
        continue;
      }
      final k = t.substring(0, sepIdx).trim().toLowerCase();
      final v = t.substring(sepIdx + 1).trim();
      if (k.isNotEmpty && v.isNotEmpty) {
        flat[k] = v;
      }
    }
    return _buildFromFieldMap(flat, defaultModel: 'InBody');
  }

  QrParseResult _buildFromFieldMap(
    Map<String, String> flat, {
    required String defaultModel,
  }) {
    final unit = (flat['unit'] ?? flat['wt_unit'] ?? flat['weightunit'] ?? 'kg')
        .toLowerCase();
    final isLb = unit == 'lb' || unit == 'lbs';

    double? parseNum(List<String> keys) {
      for (final k in keys) {
        final rawVal = flat[k];
        if (rawVal == null || rawVal.isEmpty) continue;
        final cleaned = rawVal.replaceAll(RegExp(r'[^0-9.\-]'), '');
        final v = double.tryParse(cleaned);
        if (v != null && v.isFinite) return v;
      }
      return null;
    }

    var weight = parseNum(['wt', 'weight', 'weightkg', 'weight_kg', 'bw']);
    if (weight != null && isLb) {
      weight = weight * _lbsToKg;
    }

    var smm = parseNum([
      'smm',
      'muscle',
      'skeletalmusclemass',
      'skeletal_muscle_mass',
      'skeletalmusclemasskg',
    ]);
    if (smm != null && isLb) {
      smm = smm * _lbsToKg;
    }

    var pbf = parseNum(['pbf', 'bf', 'bfp', 'bodyfat', 'bodyfatpercent', 'body_fat_percent']);
    // Derive PBF from Body Fat Mass (BFM) + Weight if PBF not directly provided.
    if (pbf == null && weight != null && weight > 0) {
      var bfm = parseNum(['bfm', 'fatmass', 'fat_mass']);
      if (bfm != null && isLb) bfm = bfm * _lbsToKg;
      if (bfm != null && bfm > 0 && bfm < weight) {
        pbf = (bfm / weight) * 100.0;
      }
    }

    final vflRaw = parseNum(['vfl', 'visceral', 'visceralfat', 'visceral_fat_level']);
    final vfl = (vflRaw != null && vflRaw >= 1.0 && vflRaw <= 30.0)
        ? vflRaw.round()
        : null;

    final rawModel = flat['device'] ?? flat['model'] ?? defaultModel;
    final cleanModel = AgentSafety.sanitizeText(rawModel, fallback: defaultModel);

    final rawDate = flat['date'] ?? flat['recordedat'] ?? flat['timestamp'];
    final recordedAt = rawDate != null ? DateTime.tryParse(rawDate) : null;

    return _validatePhysiologicalBounds(
      parserId: id,
      vendorName: vendorName,
      deviceModel: cleanModel,
      weightKg: weight,
      bodyFatPercent: pbf,
      skeletalMuscleMassKg: smm,
      visceralFatLevel: vfl,
      recordedAt: recordedAt,
    );
  }
}

/// Extensible fallback parser for Tanita, Seca, Evolt, Omron, and generic
/// JSON / URL / key-value smart scale QR codes.
class GenericScaleQrParser implements BodyScannerQrParser {
  @override
  String get id => 'generic_scale';

  @override
  String get vendorName => 'Smart Scale';

  @override
  List<String> get supportedModels => const [
        'Tanita',
        'Seca mBCA',
        'Evolt 360',
        'Omron',
        'Generic JSON / KV Scale',
      ];

  static const double _lbsToKg = 0.45359237;
  static const Set<String> _blockedSchemes = {
    'javascript',
    'data',
    'file',
    'vbscript',
    'blob',
  };

  @override
  bool canParse(String raw) {
    final lower = raw.toLowerCase();
    for (final bad in _blockedSchemes) {
      if (lower.startsWith('$bad:')) return false;
    }
    return raw.startsWith('{') ||
        lower.contains('weight') ||
        lower.contains('wt=') ||
        lower.contains('wt:') ||
        lower.contains('tanita') ||
        lower.contains('seca') ||
        lower.contains('evolt') ||
        lower.contains('omron');
  }

  @override
  QrParseResult parse(String raw) {
    final lower = raw.toLowerCase();
    for (final bad in _blockedSchemes) {
      if (lower.startsWith('$bad:')) {
        return const QrParseResult(
          ok: false,
          parserId: 'generic_scale',
          vendorName: 'Smart Scale',
          error: 'Blocked unsafe URI scheme in QR payload.',
        );
      }
    }

    final flat = <String, String>{};
    if (raw.startsWith('{')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map) {
          return const QrParseResult(
            ok: false,
            parserId: 'generic_scale',
            vendorName: 'Smart Scale',
            error: 'Invalid smart-scale JSON payload.',
          );
        }
        for (final e in decoded.entries) {
          if (e.key is String && e.value != null) {
            flat[(e.key as String).toLowerCase()] = e.value.toString();
          }
        }
      } catch (_) {
        return const QrParseResult(
          ok: false,
          parserId: 'generic_scale',
          vendorName: 'Smart Scale',
          error: 'Malformed smart-scale JSON payload.',
        );
      }
    } else {
      final uri = Uri.tryParse(raw);
      if (uri != null && uri.hasScheme) {
        final scheme = uri.scheme.toLowerCase();
        if (_blockedSchemes.contains(scheme)) {
          return const QrParseResult(
            ok: false,
            parserId: 'generic_scale',
            vendorName: 'Smart Scale',
            error: 'Blocked unsafe URI scheme in QR payload.',
          );
        }
        if ((scheme == 'http' ||
                scheme == 'https' ||
                scheme == 'tanita' ||
                scheme == 'seca' ||
                scheme == 'evolt' ||
                scheme == 'omron') &&
            uri.queryParameters.isNotEmpty) {
          for (final e in uri.queryParameters.entries) {
            flat[e.key.toLowerCase()] = e.value;
          }
        }
      }
      if (flat.isEmpty) {
        for (final tok in raw.split(RegExp(r'[|;\n,]+'))) {
          final sep = tok.indexOf(RegExp(r'[:=]'));
          if (sep > 0) {
            flat[tok.substring(0, sep).trim().toLowerCase()] =
                tok.substring(sep + 1).trim();
          }
        }
      }
    }

    final unit = (flat['unit'] ?? flat['weightunit'] ?? 'kg').toLowerCase();
    final isLb = unit == 'lb' || unit == 'lbs';

    double? parseNum(List<String> keys) {
      for (final k in keys) {
        final v = flat[k];
        if (v == null || v.isEmpty) continue;
        final cleaned = v.replaceAll(RegExp(r'[^0-9.\-]'), '');
        final parsed = double.tryParse(cleaned);
        if (parsed != null && parsed.isFinite) return parsed;
      }
      return null;
    }

    var weight = parseNum(['weightkg', 'weight_kg', 'weight', 'wt']);
    if (weight != null && isLb) weight = weight * _lbsToKg;
    final bf = parseNum(['bodyfatpercent', 'body_fat_percent', 'bodyfat', 'pbf', 'bf']);
    var smm = parseNum(['skeletalmusclemasskg', 'smm', 'muscle', 'musclekg']);
    if (smm != null && isLb) smm = smm * _lbsToKg;
    final vflRaw = parseNum(['visceralfatlevel', 'vfl', 'visceral']);
    final vfl = (vflRaw != null && vflRaw >= 1.0 && vflRaw <= 30.0)
        ? vflRaw.round()
        : null;

    final detectedVendor = flat['vendor'] ??
        flat['device'] ??
        flat['model'] ??
        (lower.contains('tanita')
            ? 'Tanita'
            : lower.contains('seca')
                ? 'Seca mBCA'
                : lower.contains('evolt')
                    ? 'Evolt 360'
                    : lower.contains('omron')
                        ? 'Omron'
                        : 'Smart Scale');

    return _validatePhysiologicalBounds(
      parserId: id,
      vendorName: AgentSafety.sanitizeText(detectedVendor, fallback: 'Smart Scale'),
      deviceModel: AgentSafety.sanitizeText(detectedVendor, fallback: 'Smart Scale'),
      weightKg: weight,
      bodyFatPercent: bf,
      skeletalMuscleMassKg: smm,
      visceralFatLevel: vfl,
      recordedAt: flat['date'] != null ? DateTime.tryParse(flat['date']!) : null,
    );
  }
}

QrParseResult _validatePhysiologicalBounds({
  required String parserId,
  required String vendorName,
  required String deviceModel,
  required double? weightKg,
  required double? bodyFatPercent,
  required double? skeletalMuscleMassKg,
  required int? visceralFatLevel,
  required DateTime? recordedAt,
}) {
  if (weightKg == null || !weightKg.isFinite) {
    return QrParseResult(
      ok: false,
      parserId: parserId,
      vendorName: vendorName,
      deviceModel: deviceModel,
      error: 'QR payload did not contain a valid weight measurement.',
    );
  }
  if (weightKg < 20.0 || weightKg > 350.0) {
    return QrParseResult(
      ok: false,
      parserId: parserId,
      vendorName: vendorName,
      deviceModel: deviceModel,
      error: 'Parsed weight (${weightKg.toStringAsFixed(1)} kg) is outside physiological bounds (20–350 kg).',
    );
  }
  if (bodyFatPercent != null &&
      (!bodyFatPercent.isFinite || bodyFatPercent < 2.0 || bodyFatPercent > 70.0)) {
    return QrParseResult(
      ok: false,
      parserId: parserId,
      vendorName: vendorName,
      deviceModel: deviceModel,
      error: 'Parsed body fat (${bodyFatPercent.toStringAsFixed(1)}%) is outside physiological bounds (2–70%).',
    );
  }
  if (skeletalMuscleMassKg != null &&
      (!skeletalMuscleMassKg.isFinite ||
          skeletalMuscleMassKg < 5.0 ||
          skeletalMuscleMassKg > 120.0 ||
          skeletalMuscleMassKg > weightKg * 0.75)) {
    return QrParseResult(
      ok: false,
      parserId: parserId,
      vendorName: vendorName,
      deviceModel: deviceModel,
      error: 'Parsed skeletal muscle mass (${skeletalMuscleMassKg.toStringAsFixed(1)} kg) is outside physiological bounds (5–120 kg and <= 75% of body weight).',
    );
  }
  final safeVfl =
      visceralFatLevel != null && visceralFatLevel >= 1 && visceralFatLevel <= 30
          ? visceralFatLevel
          : null;

  return QrParseResult(
    ok: true,
    parserId: parserId,
    vendorName: vendorName,
    deviceModel: deviceModel,
    weightKg: double.parse(weightKg.toStringAsFixed(2)),
    bodyFatPercent: bodyFatPercent != null
        ? double.parse(bodyFatPercent.toStringAsFixed(2))
        : null,
    skeletalMuscleMassKg: skeletalMuscleMassKg != null
        ? double.parse(skeletalMuscleMassKg.toStringAsFixed(2))
        : null,
    visceralFatLevel: safeVfl,
    recordedAt: recordedAt,
  );
}

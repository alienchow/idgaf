import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../engine/qr_equipment_parser.dart';
import '../state/gym_store.dart';
import '../theme/ironiq_theme.dart';

/// Sample InBody 570 structured QR payload for camera-less / UAT testing.
const String kSampleInBody570Qr =
    'INBODY|MODEL:InBody 570|WT:74.2|SMM:35.1|PBF:15.8|VFL:6';

Future<void> showQrBodyScannerSheet(BuildContext context, GymStore store) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => QrBodyScannerSheet(store: store),
  );
}

/// Extensible Equipment QR Code Scanner modal sheet (Braun Paper Ledger style).
class QrBodyScannerSheet extends StatefulWidget {
  const QrBodyScannerSheet({super.key, required this.store});

  final GymStore store;

  @override
  State<QrBodyScannerSheet> createState() => _QrBodyScannerSheetState();
}

class _QrBodyScannerSheetState extends State<QrBodyScannerSheet> {
  int _modeIndex = 0; // 0 = Camera Scan, 1 = Paste / Test QR
  final TextEditingController _rawQrCtrl = TextEditingController();
  final TextEditingController _weightCtrl = TextEditingController();
  final TextEditingController _bfCtrl = TextEditingController();
  final TextEditingController _smmCtrl = TextEditingController();
  final TextEditingController _vflCtrl = TextEditingController();
  final TextEditingController _notesCtrl = TextEditingController();

  MobileScannerController? _scannerController;
  bool _torchOn = false;
  QrParseResult? _parsed;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _scannerController = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
    );
  }

  @override
  void dispose() {
    _scannerController?.dispose();
    _rawQrCtrl.dispose();
    _weightCtrl.dispose();
    _bfCtrl.dispose();
    _smmCtrl.dispose();
    _vflCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _switchMode(int nextIndex) async {
    if (_modeIndex == nextIndex) return;
    setState(() => _modeIndex = nextIndex);
    try {
      if (nextIndex == 1) {
        await _scannerController?.stop();
      } else {
        await _scannerController?.start();
      }
    } catch (_) {
      // Ignore camera start/stop errors on camera-less/headless devices.
    }
  }

  Future<void> _toggleTorch() async {
    try {
      await _scannerController?.toggleTorch();
      if (!mounted) return;
      setState(() => _torchOn = !_torchOn);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Flashlight is unavailable on this device.'),
        ),
      );
    }
  }

  void _handleRawPayload(String raw) {
    final unit = widget.store.weightUnit;
    final result = widget.store.parseQrMeasurement(raw);
    setState(() {
      _parsed = result;
      _saveError = null;
      _weightCtrl.text = result.weightKg != null
          ? unit.formatWeight(result.weightKg!)
          : '';
      _bfCtrl.text = result.bodyFatPercent != null
          ? result.bodyFatPercent!.toStringAsFixed(1)
          : '';
      _smmCtrl.text = result.skeletalMuscleMassKg != null
          ? unit.formatWeight(result.skeletalMuscleMassKg!)
          : '';
      _vflCtrl.text = result.visceralFatLevel?.toString() ?? '';
      _notesCtrl.text =
          result.notes ?? 'Imported via ${result.displayDevice} QR';
    });
  }

  Future<void> _confirmAndSave() async {
    final parsed = _parsed;
    if (parsed == null) return;
    final unit = widget.store.weightUnit;

    final rawW = double.tryParse(_weightCtrl.text.trim());
    if (rawW == null || !rawW.isFinite) {
      setState(() => _saveError = 'Enter a valid body weight.');
      return;
    }
    final weightKg = unit.toKg(rawW);
    if (weightKg < 20.0 || weightKg > 350.0) {
      setState(() => _saveError = 'Body weight must be between 20 and 350 kg.');
      return;
    }

    double? bf;
    final bfText = _bfCtrl.text.trim();
    if (bfText.isNotEmpty) {
      final parsedBf = double.tryParse(bfText);
      if (parsedBf == null ||
          !parsedBf.isFinite ||
          parsedBf < 2.0 ||
          parsedBf > 70.0) {
        setState(() => _saveError = 'Body fat must be between 2% and 70%.');
        return;
      }
      bf = parsedBf;
    }

    double? smmKg;
    final smmText = _smmCtrl.text.trim();
    if (smmText.isNotEmpty) {
      final parsedSmm = double.tryParse(smmText);
      if (parsedSmm == null || !parsedSmm.isFinite) {
        setState(() => _saveError = 'Enter a valid skeletal muscle mass.');
        return;
      }
      final kg = unit.toKg(parsedSmm);
      if (kg < 5.0 || kg > 120.0 || kg > weightKg * 0.75) {
        setState(
          () => _saveError =
              'SMM must be 5–120 kg and at most 75% of body weight.',
        );
        return;
      }
      smmKg = kg;
    }

    int? vfl;
    final vflText = _vflCtrl.text.trim();
    if (vflText.isNotEmpty) {
      final parsedVfl = int.tryParse(vflText);
      if (parsedVfl == null || parsedVfl < 1 || parsedVfl > 30) {
        setState(() => _saveError = 'Visceral fat level must be 1–30.');
        return;
      }
      vfl = parsedVfl;
    }

    await widget.store.addBodyMetric(
      weightKg: weightKg,
      bodyFatPercent: bf,
      skeletalMuscleMassKg: smmKg,
      visceralFatLevel: vfl,
      sourceDevice: parsed.displayDevice,
      recordedAt: parsed.recordedAt ?? DateTime.now(),
      notes: _notesCtrl.text.trim().isEmpty
          ? 'Imported via ${parsed.displayDevice} QR'
          : _notesCtrl.text.trim(),
    );

    if (mounted) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Logged ${unit.formatWeight(weightKg)} ${unit.label} from ${parsed.displayDevice}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final parsers = widget.store.qrRegistry.registeredParsers;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.90,
      maxChildSize: 0.96,
      builder: (ctx, scrollCtrl) {
        return Container(
          decoration: BoxDecoration(
            color: IronIQPalette.of(context).bgCanvas,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: ListView(
            controller: scrollCtrl,
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 28,
            ),
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: IronIQPalette.of(context).borderStrong,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  IronIQPalette.of(context).iconBadge(
                    Icons.qr_code_scanner_rounded,
                    size: 40,
                    iconSize: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Scan InBody QR',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: IronIQPalette.of(context).inkPrimary,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'InBody & smart scales · 100% on-device',
                          style: IronIQTheme.bodySecondary.copyWith(color: IronIQPalette.of(context).inkSecondary),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: IronIQPalette.of(context).surfaceSubtle,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: IronIQPalette.of(context).inkPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Supported Equipment Chips
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: parsers.map((p) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: IronIQPalette.of(context).surfaceSubtle,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      p.id == 'inbody'
                          ? '${p.vendorName} (${p.supportedModels.take(3).join('/')})'
                          : p.vendorName,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: IronIQPalette.of(context).inkSecondary,
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),

              // Segmented Mode Toggle
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: IronIQPalette.of(context).surfaceSubtle,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _ModeTabButton(
                        key: const Key('qr-tab-camera'),
                        label: 'Camera Scan',
                        icon: Icons.qr_code_scanner_rounded,
                        selected: _modeIndex == 0,
                        onTap: () => _switchMode(0),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: _ModeTabButton(
                        key: const Key('qr-tab-paste'),
                        label: 'Paste / Test QR',
                        icon: Icons.paste_rounded,
                        selected: _modeIndex == 1,
                        onTap: () => _switchMode(1),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              if (_modeIndex == 0) _buildCameraView() else _buildPasteView(),

              if (_parsed != null) ...[
                const SizedBox(height: 16),
                _buildParsedPreview(_parsed!),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildCameraView() {
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            height: 230,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                MobileScanner(
                  controller: _scannerController,
                  onDetect: (capture) {
                    if (_parsed?.ok == true) return;
                    for (final barcode in capture.barcodes) {
                      final raw = barcode.rawValue;
                      if (raw != null && raw.isNotEmpty) {
                        _handleRawPayload(raw);
                        break;
                      }
                    }
                  },
                  errorBuilder: (ctx, error) {
                    return Container(
                      color: IronIQPalette.of(context).darkPill,
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.videocam_off_outlined,
                            size: 32,
                            color: IronIQPalette.of(context).inkMuted,
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Camera unavailable on this device',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Use Paste / Test QR to import an InBody or smart-scale QR code.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: IronIQPalette.of(context).inkMuted,
                            ),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: () => _switchMode(1),
                            child: const Text('Switch to Paste QR'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                Positioned(
                  right: 10,
                  top: 10,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: _toggleTorch,
                    child: Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _torchOn
                            ? IronIQPalette.of(context).accentSignal
                            : IronIQPalette.of(context).darkPill.withValues(alpha: 0.8),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _torchOn
                            ? Icons.flash_on_rounded
                            : Icons.flash_off_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () {
              _switchMode(1);
              _rawQrCtrl.text = kSampleInBody570Qr;
              _handleRawPayload(kSampleInBody570Qr);
            },
            icon: Icon(
              Icons.bolt_rounded,
              size: 18,
              color: IronIQPalette.of(context).accentSignal,
            ),
            label: const Text('Try Sample InBody 570 QR'),
          ),
        ),
      ],
    );
  }

  Widget _buildPasteView() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: const Key('qr-raw-input'),
          controller: _rawQrCtrl,
          maxLines: 3,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 13.5),
          decoration: const InputDecoration(
            labelText: 'QR Code Payload (InBody, Tanita, Seca)',
            hintText: 'Paste InBody QR string or URL...',
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('qr-sample-inbody-btn'),
                onPressed: () {
                  _rawQrCtrl.text = kSampleInBody570Qr;
                  _handleRawPayload(kSampleInBody570Qr);
                },
                icon: Icon(
                  Icons.qr_code_2_rounded,
                  size: 18,
                  color: IronIQPalette.of(context).accentSignal,
                ),
                label: Semantics(
                  label: 'Load sample InBody 570 QR',
                  excludeSemantics: true,
                  child: const Text('Sample 570'),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                key: const Key('qr-parse-btn'),
                onPressed: () => _handleRawPayload(_rawQrCtrl.text),
                child: Semantics(
                  label: 'Parse QR payload',
                  excludeSemantics: true,
                  child: const Text('Parse QR'),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildParsedPreview(QrParseResult result) {
    final unit = widget.store.weightUnit;
    if (!result.ok) {
      return Container(
        key: const Key('qr-parse-error'),
        padding: const EdgeInsets.all(14),
        decoration: IronIQPalette.of(context).cardDecoration(
          color: IronIQPalette.of(context).semanticDangerTint,
          borderColor: IronIQPalette.of(context).semanticDanger.withValues(alpha: 0.3),
        ),
        child: Row(
          children: [
            Icon(
              Icons.error_outline_rounded,
              color: IronIQPalette.of(context).semanticDanger,
              size: 22,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                result.error ?? 'Could not parse this QR payload.',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: IronIQPalette.of(context).inkPrimary,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      key: const Key('qr-parsed-preview-card'),
      padding: const EdgeInsets.all(16),
      decoration: IronIQPalette.of(context).cardDecoration(
        borderColor: IronIQPalette.of(context).semanticSuccess.withValues(alpha: 0.4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.verified_rounded,
                size: 20,
                color: IronIQPalette.of(context).semanticSuccess,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Detected: ${result.displayDevice}',
                  key: const Key('qr-detected-device'),
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    color: IronIQPalette.of(context).semanticSuccess,
                  ),
                ),
              ),
              TextButton(
                key: const Key('qr-rescan-btn'),
                onPressed: () => setState(() {
                  _parsed = null;
                  _saveError = null;
                }),
                child: const Text('Rescan'),
              ),
            ],
          ),
          if (result.requiresManualConfirmation) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: IronIQPalette.of(context).semanticWarningTint,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                result.notes ??
                    'Portal-only QR detected. Enter values from the printout below.',
                key: const Key('qr-portal-notice'),
                style: TextStyle(
                  fontSize: 13.5,
                  color: IronIQPalette.of(context).inkPrimary,
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('qr-confirm-weight'),
                  controller: _weightCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: IronIQTheme.tabularNumeric.copyWith(fontSize: 17),
                  decoration: InputDecoration(
                    labelText: 'Weight (${unit.label})',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: const Key('qr-confirm-bf'),
                  controller: _bfCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: IronIQTheme.tabularNumeric.copyWith(fontSize: 17),
                  decoration: const InputDecoration(
                    labelText: 'Body Fat (%)',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('qr-confirm-smm'),
                  controller: _smmCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: IronIQTheme.tabularNumeric.copyWith(fontSize: 17),
                  decoration: InputDecoration(
                    labelText: 'SMM (${unit.label})',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: const Key('qr-confirm-vfl'),
                  controller: _vflCtrl,
                  keyboardType: TextInputType.number,
                  style: IronIQTheme.tabularNumeric.copyWith(fontSize: 17),
                  decoration: const InputDecoration(
                    labelText: 'Visceral Fat (1–30)',
                  ),
                ),
              ),
            ],
          ),
          if (_saveError != null) ...[
            const SizedBox(height: 10),
            Text(
              _saveError!,
              key: const Key('qr-save-error'),
              style: TextStyle(
                fontSize: 13.5,
                color: IronIQPalette.of(context).semanticDanger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const Key('qr-confirm-save-btn'),
              onPressed: _confirmAndSave,
              style: FilledButton.styleFrom(
                backgroundColor: IronIQPalette.of(context).semanticSuccess,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.check_rounded, size: 20),
              label: Semantics(
                label: 'Confirm and save QR body measurement',
                excludeSemantics: true,
                child: const Text('Confirm & Save'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  const _ModeTabButton({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? IronIQPalette.of(context).surfaceCard : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: selected
                    ? IronIQPalette.of(context).inkPrimary
                    : IronIQPalette.of(context).inkSecondary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected
                        ? IronIQPalette.of(context).inkPrimary
                        : IronIQPalette.of(context).inkSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

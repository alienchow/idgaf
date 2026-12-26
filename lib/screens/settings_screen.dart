import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/gym_store.dart';
import '../storage/app_storage.dart';
import '../storage/text_file_picker.dart';
import '../theme/ironiq_theme.dart';
import '../widgets/store_scope.dart';
import 'agent_bridge_screen.dart';

const String kSampleFitNotesCsv = '''Date,Exercise,Category,Weight,Weight Unit,Reps,Distance,Distance Unit,Time,Comment
2026-12-20,Flat Barbell Bench Press,Chest,82.5,kgs,8,,,,Top working set
2026-12-20,Flat Barbell Bench Press,Chest,82.5,kgs,8,,,,
2026-12-20,T-Bar Row,Back,45,kgs,10,,,,Strict form
2026-12-20,Rope Push Down,Triceps,21.25,kgs,12,,,,Fractional cable plate
2026-12-20,Incline Treadmill Walk,Cardio,,,,1500,m,00:15:00,Zone 2 cooldown''';

/// Dedicated Settings page housing App Preferences, External Agent Bridge
/// navigation, and Data & Imports (FitNotes CSV + JSON Backup + Clear History).
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    this.onOpenCoachInbox,
  });

  final VoidCallback? onOpenCoachInbox;

  Future<void> _showFitNotesImportSheet(BuildContext context, GymStore store) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _FitNotesImportSheet(
        store: store,
        pickCsvFile: TextFilePicker.pickCsv,
      ),
    );
  }

  Future<void> _showExportDialog(
    BuildContext context, {
    required String title,
    required String content,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: double.maxFinite,
          height: 260,
          child: SingleChildScrollView(
            child: SelectableText(
              content,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                color: IronIQPalette.of(context).inkPrimary,
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              var copied = false;
              try {
                await Clipboard.setData(ClipboardData(text: content));
                copied = true;
              } catch (_) {
                copied = false;
              }
              if (ctx.mounted) {
                Navigator.of(ctx).pop();
              }
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      copied
                          ? '$title copied to clipboard.'
                          : 'Clipboard unavailable; select text manually.',
                    ),
                  ),
                );
              }
            },
            child: const Text('Copy All'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showJsonImportSheet(BuildContext context, GymStore store) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _JsonImportSheet(
        store: store,
        pickJsonFile: TextFilePicker.pickJson,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = GymStoreScope.of(context);
    final p = IronIQPalette.of(context);

    return Scaffold(
      backgroundColor: p.bgCanvas,
      appBar: AppBar(
        backgroundColor: p.surfaceCard,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          key: const Key('settings-back-btn'),
          tooltip: 'Back',
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: Icon(Icons.arrow_back_rounded, color: p.inkPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Settings',
          style: TextStyle(
            fontFamily: IronIQTheme.fontFamily,
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: p.inkPrimary,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: p.borderHairline),
        ),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          key: const Key('settings-list-view'),
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Card 1: APP PREFERENCES
              Container(
                key: const Key('settings-preferences-card'),
                width: double.infinity,
                decoration: p.cardDecoration(),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        p.iconBadge(
                          Icons.tune_rounded,
                          size: 36,
                          iconSize: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'APP PREFERENCES',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.8,
                                  color: p.inkMuted,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Theme, Units & AI Coaching',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: IronIQTheme.cardTitle.copyWith(
                                  color: p.inkPrimary,
                                  fontSize: 15.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Appearance',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        color: p.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<AppThemeMode>(
                        key: const Key('appearance-mode-selector'),
                        showSelectedIcon: false,
                        style: SegmentedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          visualDensity: const VisualDensity(
                            horizontal: -2,
                            vertical: 0,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          textStyle: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        segments: const [
                          ButtonSegment(
                            value: AppThemeMode.light,
                            icon: Icon(Icons.light_mode_outlined, size: 15),
                            label: Text(
                              'Light',
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                          ButtonSegment(
                            value: AppThemeMode.dark,
                            icon: Icon(Icons.dark_mode_outlined, size: 15),
                            label: Text(
                              'Dark',
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                          ButtonSegment(
                            value: AppThemeMode.system,
                            icon: Icon(
                              Icons.brightness_auto_outlined,
                              size: 15,
                            ),
                            label: Text(
                              'System',
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                        ],
                        selected: {store.themeMode},
                        onSelectionChanged: (sel) =>
                            store.setThemeMode(sel.first),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Weight Unit',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              color: p.inkPrimary,
                            ),
                          ),
                        ),
                        SegmentedButton<WeightUnit>(
                          style: SegmentedButton.styleFrom(
                            minimumSize: const Size(0, 44),
                          ),
                          segments: const [
                            ButtonSegment(
                              value: WeightUnit.kg,
                              label: Text('kg'),
                            ),
                            ButtonSegment(
                              value: WeightUnit.lb,
                              label: Text('lb'),
                            ),
                          ],
                          selected: {store.weightUnit},
                          onSelectionChanged: (sel) =>
                              store.setWeightUnit(sel.first),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Material(
                      color: p.surfaceCard,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: p.borderHairline,
                          width: 1,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: SwitchListTile(
                        key: const Key('global-ai-recommendations-switch'),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 2,
                        ),
                        activeThumbColor: Colors.white,
                        activeTrackColor: p.accentSignal,
                        title: Text(
                          'AI Recommendations',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: p.inkPrimary,
                          ),
                        ),
                        subtitle: Text(
                          'Turn off to revert to previous workout numbers',
                          style: TextStyle(
                            fontSize: 12,
                            color: p.inkSecondary,
                          ),
                        ),
                        value: store.aiRecommendationsEnabled,
                        onChanged: (v) =>
                            store.setAiRecommendationsEnabled(v),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'AI Progression Pace',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        color: p.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: ProgressionAggressiveness.values.map((agg) {
                        return ChoiceChip(
                          label: Text(agg.label),
                          selected: store.aggressiveness == agg,
                          onSelected: (_) => store.setAggressiveness(agg),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // Card 2: EXTERNAL AI & AUTOMATION
              Padding(
                padding: const EdgeInsets.only(left: 2, bottom: 8),
                child: Text(
                  'EXTERNAL AI & AUTOMATION',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: p.inkMuted,
                  ),
                ),
              ),
              Material(
                color: p.surfaceCard,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: p.borderHairline, width: 1.0),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: const Key('settings-agent-bridge-card'),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => AgentBridgeScreen(
                          onOpenCoachInbox: onOpenCoachInbox,
                        ),
                      ),
                    );
                  },
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 68),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          p.iconBadge(
                            Icons.terminal_rounded,
                            size: 40,
                            iconSize: 20,
                            backgroundColor: p.accentSignalTint,
                            iconColor: p.accentSignal,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'External Agent Bridge',
                                  style: IronIQTheme.cardTitle.copyWith(
                                    color: p.inkPrimary,
                                    fontSize: 15.5,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Copy app state & paste JSON plans from Gemini, Claude, or ChatGPT',
                                  style: IronIQTheme.bodySecondary.copyWith(
                                    color: p.inkSecondary,
                                    fontSize: 12.5,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: p.inkSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 14),

              // Card 3: DATA & IMPORTS
              Container(
                key: const Key('settings-data-card'),
                width: double.infinity,
                decoration: p.cardDecoration(),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        p.iconBadge(
                          Icons.storage_rounded,
                          size: 36,
                          iconSize: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'DATA & IMPORTS',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.8,
                                  color: p.inkMuted,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'FitNotes CSV & Backups',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: IronIQTheme.cardTitle.copyWith(
                                  color: p.inkPrimary,
                                  fontSize: 15.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton.icon(
                        key: const Key('import-fitnotes-btn'),
                        onPressed: () =>
                            _showFitNotesImportSheet(context, store),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: p.surfaceCard,
                          foregroundColor: p.inkPrimary,
                          side: BorderSide(color: p.borderStrong, width: 1.0),
                          shape: const StadiumBorder(),
                        ),
                        icon: const Icon(Icons.upload_file_rounded, size: 19),
                        label: Semantics(
                          label: 'Import FitNotes CSV workout history',
                          excludeSemantics: true,
                          child: const Text(
                            'Import FitNotes CSV',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 48,
                            child: OutlinedButton.icon(
                              key: const Key('export-fitnotes-btn'),
                              onPressed: () => _showExportDialog(
                                context,
                                title: 'FitNotes CSV Export',
                                content: store.exportFitNotesCsv(),
                              ),
                              style: OutlinedButton.styleFrom(
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                              ),
                              icon: const Icon(
                                Icons.download_rounded,
                                size: 17,
                              ),
                              label: const Text(
                                'Export CSV',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SizedBox(
                            height: 48,
                            child: OutlinedButton.icon(
                              key: const Key('export-json-btn'),
                              onPressed: () => _showExportDialog(
                                context,
                                title: 'IDGAF JSON Backup',
                                content: store.exportStateJson(),
                              ),
                              style: OutlinedButton.styleFrom(
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                              ),
                              icon: const Icon(Icons.code_rounded, size: 17),
                              label: const Text(
                                'Export JSON',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton.icon(
                        key: const Key('import-json-btn'),
                        onPressed: () => _showJsonImportSheet(context, store),
                        style: OutlinedButton.styleFrom(
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        icon: const Icon(Icons.restore_rounded, size: 18),
                        label: const Text(
                          'Import JSON',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Divider(height: 1, color: p.borderHairline),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton.icon(
                        key: const Key('clear-workout-history-btn'),
                        onPressed: () async {
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Clear Workout History?'),
                              content: const Text(
                                'Deletes all logged workouts so you can start fresh or import cleanly from FitNotes. Routines and body metrics are kept.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.of(ctx).pop(false),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor:
                                        IronIQPalette.of(ctx).semanticDanger,
                                  ),
                                  onPressed: () =>
                                      Navigator.of(ctx).pop(true),
                                  child: const Text('Clear History'),
                                ),
                              ],
                            ),
                          );
                          if (confirmed == true) {
                            await store.clearWorkoutHistory();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Workout history cleared. Ready for FitNotes import.',
                                  ),
                                ),
                              );
                            }
                          }
                        },
                        style: OutlinedButton.styleFrom(
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          foregroundColor: p.semanticDanger,
                          side: BorderSide(
                            color: p.semanticDanger.withValues(alpha: 0.45),
                            width: 1.0,
                          ),
                        ),
                        icon: const Icon(
                          Icons.delete_sweep_outlined,
                          size: 18,
                        ),
                        label: const Text(
                          'Clear Workout History',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FitNotesImportSheet extends StatefulWidget {
  const _FitNotesImportSheet({
    required this.store,
    this.pickCsvFile,
  });

  final GymStore store;
  final Future<PickedTextFile?> Function()? pickCsvFile;

  @override
  State<_FitNotesImportSheet> createState() => _FitNotesImportSheetState();
}

class _FitNotesImportSheetState extends State<_FitNotesImportSheet> {
  final TextEditingController _csvCtrl = TextEditingController();
  bool _replaceExisting = false;
  bool _isPicking = false;
  bool _isImporting = false;
  bool _hasCompletedImport = false;
  String? _pickedFileName;
  String? _pickedFileContent;
  int _pickedLineCount = 0;
  int _pickedByteLength = 0;
  String? _status;
  bool _isError = false;

  bool get _isBusy => _isPicking || _isImporting;

  @override
  void initState() {
    super.initState();
    _csvCtrl.addListener(_onCsvTextChanged);
  }

  void _onCsvTextChanged() {
    if (!mounted) return;
    if (_hasCompletedImport) {
      setState(() => _hasCompletedImport = false);
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _csvCtrl.removeListener(_onCsvTextChanged);
    _csvCtrl.dispose();
    super.dispose();
  }

  String _formatFileSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '$bytes B';
  }

  Future<void> _pickFile() async {
    if (_isBusy) return;
    setState(() {
      _isPicking = true;
      _status = null;
      _isError = false;
    });

    try {
      final picker = widget.pickCsvFile ?? TextFilePicker.pickCsv;
      final picked = await picker();
      if (!mounted) return;
      if (picked == null) {
        setState(() => _isPicking = false);
        return;
      }

      // Bypass TextField and clipboard completely so large FitNotes exports
      // never lag Android's IME or suffer platform clipboard truncation.
      final normalizedContent = TextFilePicker.stripUtf8Bom(picked.content);
      final lineCount = TextFilePicker.countLines(normalizedContent);
      final byteLength = TextFilePicker.utf8ByteLength(normalizedContent);

      _csvCtrl.clear();
      setState(() {
        _isPicking = false;
        _hasCompletedImport = false;
        _pickedFileName = picked.fileName;
        _pickedFileContent = normalizedContent;
        _pickedLineCount = lineCount;
        _pickedByteLength = byteLength;
        _status = null;
        _isError = false;
      });
    } on TextFilePickerException catch (e) {
      if (!mounted) return;
      setState(() {
        _isPicking = false;
        _isError = true;
        _status = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isPicking = false;
        _isError = true;
        _status = 'Could not read the selected CSV file.';
      });
    }
  }

  void _clearPickedFile() {
    if (_isBusy) return;
    _csvCtrl.clear();
    setState(() {
      _hasCompletedImport = false;
      _pickedFileName = null;
      _pickedFileContent = null;
      _pickedLineCount = 0;
      _pickedByteLength = 0;
      _status = null;
      _isError = false;
    });
  }

  Future<void> _import() async {
    if (_isBusy) return;
    final raw =
        TextFilePicker.stripUtf8Bom(_pickedFileContent ?? _csvCtrl.text).trim();
    if (raw.isEmpty) {
      setState(() {
        _isError = true;
        _status =
            'Choose a FitNotes CSV file or paste it below before importing.';
      });
      return;
    }
    setState(() {
      _isImporting = true;
      _status = null;
      _isError = false;
    });
    try {
      final res = await widget.store.importFitNotesCsv(
        raw,
        replaceExisting: _replaceExisting,
      );
      if (!mounted) return;
      if (res.sessions.isEmpty && res.rowsImported == 0) {
        setState(() {
          _isError = true;
          _status = res.warnings.isNotEmpty
              ? res.warnings.take(2).join(' ')
              : 'No valid FitNotes rows found. Check CSV header and format.';
        });
        return;
      }
      final sessionLabel = res.sessions.length == 1
          ? '1 session'
          : '${res.sessions.length} sessions';
      final rowLabel = res.rowsImported == 1
          ? '1 set row'
          : '${res.rowsImported} set rows';
      final customLabel = res.newCustomExercises.isNotEmpty
          ? (res.newCustomExercises.length == 1
              ? ', 1 new custom exercise'
              : ', ${res.newCustomExercises.length} new custom exercises')
          : '';
      setState(() {
        _isError = false;
        _hasCompletedImport = true;
        _status = 'Imported $sessionLabel, $rowLabel$customLabel.';
      });
    } finally {
      if (mounted) {
        setState(() => _isImporting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    final hasPickedFile = _pickedFileName != null;
    final hasInput = hasPickedFile || _csvCtrl.text.trim().isNotEmpty;
    final dataRows = _pickedLineCount > 1 ? _pickedLineCount - 1 : 0;
    final countLabel = dataRows > 0
        ? (dataRows == 1 ? '1 row' : '$dataRows rows')
        : (_pickedLineCount == 1 ? '1 line' : '$_pickedLineCount lines');

    final subtitleText = _hasCompletedImport
        ? 'Workout history updated on this device.'
        : hasPickedFile
            ? 'CSV file loaded locally. Review options and tap Import CSV.'
            : 'Choose a FitNotes CSV file from your phone, or paste rows below.';

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.borderStrong,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Import FitNotes CSV',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: palette.inkPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitleText,
              style: IronIQTheme.bodySecondary
                  .copyWith(color: palette.inkSecondary),
            ),
            const SizedBox(height: 14),
            if (hasPickedFile) ...[
              Container(
                key: const Key('fitnotes-selected-file-banner'),
                padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                decoration: BoxDecoration(
                  color: palette.surfaceCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.borderHairline, width: 1),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: palette.iconContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.description_outlined,
                        size: 20,
                        color: palette.accentSignal,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _pickedFileName!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                              color: palette.inkPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$countLabel · ${_formatFileSize(_pickedByteLength)} · ${_hasCompletedImport ? 'Imported' : 'Ready to import'}',
                            maxLines: 2,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.3,
                              color: _hasCompletedImport
                                  ? palette.semanticSuccess
                                  : palette.inkSecondary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const Key('fitnotes-clear-file-btn'),
                      tooltip: 'Clear selected file',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      icon: Icon(
                        Icons.close,
                        size: 20,
                        color: palette.inkSecondary,
                      ),
                      onPressed: _isBusy ? null : _clearPickedFile,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton.icon(
                  key: const Key('pick-fitnotes-csv-file-btn'),
                  onPressed: _isBusy ? null : _pickFile,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: palette.inkPrimary,
                    side: BorderSide(color: palette.borderStrong, width: 1),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: Semantics(
                    label: 'Choose FitNotes CSV file',
                    excludeSemantics: true,
                    child: Text(
                      _isPicking ? 'Opening Files…' : 'Choose Different File',
                    ),
                  ),
                ),
              ),
            ] else ...[
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  key: const Key('pick-fitnotes-csv-file-btn'),
                  onPressed: _isBusy ? null : _pickFile,
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.accentSignal,
                    foregroundColor: Colors.white,
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  icon: const Icon(Icons.upload_file_outlined, size: 20),
                  label: Semantics(
                    label: 'Choose FitNotes CSV file',
                    excludeSemantics: true,
                    child:
                        Text(_isPicking ? 'Opening Files…' : 'Choose CSV File'),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Divider(height: 1, color: palette.borderHairline),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      'OR PASTE CSV',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.8,
                        color: palette.inkMuted,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Divider(height: 1, color: palette.borderHairline),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('fitnotes-csv-input'),
                controller: _csvCtrl,
                minLines: 2,
                maxLines: 3,
                enabled: !_isBusy,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  color: palette.inkPrimary,
                ),
                decoration: InputDecoration(
                  hintText: 'Paste FitNotes CSV rows here (optional)…',
                  hintStyle: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    color: palette.inkMuted,
                  ),
                  filled: true,
                  fillColor: palette.surfaceSubtle,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Material(
              color: palette.surfaceCard,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: palette.borderHairline, width: 1),
              ),
              clipBehavior: Clip.antiAlias,
              child: CheckboxListTile(
                key: const Key('fitnotes-replace-existing-checkbox'),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 2,
                ),
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: palette.accentSignal,
                title: Text(
                  'Replace existing workout history',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: palette.inkPrimary,
                  ),
                ),
                subtitle: Text(
                  'Clears current sessions before importing',
                  style: TextStyle(
                    fontSize: 12,
                    color: palette.inkSecondary,
                  ),
                ),
                value: _replaceExisting,
                onChanged: _isBusy
                    ? null
                    : (v) => setState(() {
                          _replaceExisting = v ?? false;
                          _hasCompletedImport = false;
                        }),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                if (!hasPickedFile) ...[
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: OutlinedButton(
                        key: const Key('fitnotes-load-sample-btn'),
                        onPressed: _isBusy
                            ? null
                            : () {
                                _csvCtrl.text = kSampleFitNotesCsv;
                                setState(() {
                                  _hasCompletedImport = false;
                                  _status = null;
                                  _isError = false;
                                });
                              },
                        style: OutlinedButton.styleFrom(
                          shape: const StadiumBorder(),
                        ),
                        child: Semantics(
                          label: 'Load sample FitNotes CSV',
                          excludeSemantics: true,
                          child: const Text('Load Sample'),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: FilledButton(
                      key: const Key('fitnotes-run-import-btn'),
                      onPressed: _isBusy
                          ? null
                          : _hasCompletedImport
                              ? () => Navigator.of(context).pop()
                              : _import,
                      style: FilledButton.styleFrom(
                        backgroundColor: _hasCompletedImport
                            ? palette.darkPill
                            : hasInput
                                ? palette.accentSignal
                                : palette.surfaceSubtle,
                        foregroundColor: _hasCompletedImport
                            ? palette.darkPillInk
                            : hasInput
                                ? Colors.white
                                : palette.inkMuted,
                        side: (!_hasCompletedImport && !hasInput)
                            ? BorderSide(
                                color: palette.borderHairline,
                                width: 1,
                              )
                            : BorderSide.none,
                        elevation: 0,
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: Semantics(
                        label: _hasCompletedImport
                            ? 'Done'
                            : 'Run FitNotes CSV import',
                        excludeSemantics: true,
                        child: Text(
                          _isImporting
                              ? 'Importing…'
                              : _hasCompletedImport
                                  ? 'Done'
                                  : 'Import CSV',
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (_status != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: _isError
                      ? palette.semanticDangerTint
                      : palette.semanticSuccessTint,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _isError
                        ? palette.semanticDanger.withValues(alpha: 0.35)
                        : palette.semanticSuccess.withValues(alpha: 0.35),
                    width: 1,
                  ),
                ),
                child: Text(
                  _status!,
                  key: const Key('fitnotes-import-status'),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: _isError
                        ? palette.semanticDanger
                        : palette.semanticSuccess,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _JsonImportSheet extends StatefulWidget {
  const _JsonImportSheet({
    required this.store,
    this.pickJsonFile,
  });

  final GymStore store;
  final Future<PickedTextFile?> Function()? pickJsonFile;

  @override
  State<_JsonImportSheet> createState() => _JsonImportSheetState();
}

class _JsonImportSheetState extends State<_JsonImportSheet> {
  final TextEditingController _jsonCtrl = TextEditingController();
  bool _isPicking = false;
  bool _isImporting = false;
  String? _pickedFileName;
  String? _pickedFileContent;
  int _pickedByteLength = 0;
  String? _error;

  bool get _isBusy => _isPicking || _isImporting;

  @override
  void initState() {
    super.initState();
    _jsonCtrl.addListener(_onJsonTextChanged);
  }

  void _onJsonTextChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    _jsonCtrl.removeListener(_onJsonTextChanged);
    _jsonCtrl.dispose();
    super.dispose();
  }

  String _formatFileSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '$bytes B';
  }

  Future<void> _pickFile() async {
    if (_isBusy) return;
    setState(() {
      _isPicking = true;
      _error = null;
    });

    try {
      final picker = widget.pickJsonFile ?? TextFilePicker.pickJson;
      final picked = await picker();
      if (!mounted) return;
      if (picked == null) {
        setState(() => _isPicking = false);
        return;
      }

      final normalizedContent = TextFilePicker.stripUtf8Bom(picked.content);
      final byteLength = TextFilePicker.utf8ByteLength(normalizedContent);

      _jsonCtrl.clear();
      setState(() {
        _isPicking = false;
        _pickedFileName = picked.fileName;
        _pickedFileContent = normalizedContent;
        _pickedByteLength = byteLength;
        _error = null;
      });
    } on TextFilePickerException catch (e) {
      if (!mounted) return;
      setState(() {
        _isPicking = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isPicking = false;
        _error = 'Could not read the selected JSON file.';
      });
    }
  }

  void _clearPickedFile() {
    if (_isBusy) return;
    _jsonCtrl.clear();
    setState(() {
      _pickedFileName = null;
      _pickedFileContent = null;
      _pickedByteLength = 0;
      _error = null;
    });
  }

  Future<void> _import() async {
    if (_isBusy) return;
    final raw =
        TextFilePicker.stripUtf8Bom(_pickedFileContent ?? _jsonCtrl.text)
            .trim();
    if (raw.isEmpty) {
      setState(
        () => _error = 'Choose a JSON backup file or paste it below.',
      );
      return;
    }
    setState(() {
      _isImporting = true;
      _error = null;
    });
    try {
      final ok = await widget.store.importStateJson(raw);
      if (!mounted) return;
      if (ok) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('IDGAF backup restored successfully.')),
        );
      } else {
        setState(() => _error = 'Invalid or unsupported IDGAF JSON backup.');
      }
    } finally {
      if (mounted) {
        setState(() => _isImporting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = IronIQPalette.of(context);
    final hasPickedFile = _pickedFileName != null;
    final hasInput = hasPickedFile || _jsonCtrl.text.trim().isNotEmpty;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.borderStrong,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Import IDGAF JSON Backup',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: palette.inkPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hasPickedFile
                  ? 'JSON backup loaded locally. Tap Restore Backup to apply.'
                  : 'Choose an IDGAF JSON backup file from your phone, or paste JSON below.',
              style: IronIQTheme.bodySecondary
                  .copyWith(color: palette.inkSecondary),
            ),
            const SizedBox(height: 14),
            if (hasPickedFile) ...[
              Container(
                key: const Key('json-selected-file-banner'),
                padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                decoration: BoxDecoration(
                  color: palette.surfaceCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.borderHairline, width: 1),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: palette.iconContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.data_object_outlined,
                        size: 20,
                        color: palette.accentSignal,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _pickedFileName!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                              color: palette.inkPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${_formatFileSize(_pickedByteLength)} · Ready to restore',
                            maxLines: 2,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.3,
                              color: palette.inkSecondary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const Key('json-clear-file-btn'),
                      tooltip: 'Clear selected file',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      icon: Icon(
                        Icons.close,
                        size: 20,
                        color: palette.inkSecondary,
                      ),
                      onPressed: _isBusy ? null : _clearPickedFile,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton.icon(
                  key: const Key('pick-json-file-btn'),
                  onPressed: _isBusy ? null : _pickFile,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: palette.inkPrimary,
                    side: BorderSide(color: palette.borderStrong, width: 1),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: Semantics(
                    label: 'Choose JSON backup file',
                    excludeSemantics: true,
                    child: Text(
                      _isPicking ? 'Opening Files…' : 'Choose Different File',
                    ),
                  ),
                ),
              ),
            ] else ...[
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  key: const Key('pick-json-file-btn'),
                  onPressed: _isBusy ? null : _pickFile,
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.accentSignal,
                    foregroundColor: Colors.white,
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  icon: const Icon(Icons.upload_file_outlined, size: 20),
                  label: Semantics(
                    label: 'Choose JSON backup file',
                    excludeSemantics: true,
                    child: Text(
                      _isPicking ? 'Opening Files…' : 'Choose JSON File',
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Divider(height: 1, color: palette.borderHairline),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      'OR PASTE JSON',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.8,
                        color: palette.inkMuted,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Divider(height: 1, color: palette.borderHairline),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('json-backup-input'),
                controller: _jsonCtrl,
                minLines: 2,
                maxLines: 3,
                enabled: !_isBusy,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  color: palette.inkPrimary,
                ),
                decoration: InputDecoration(
                  hintText: 'Paste backup JSON here (optional)…',
                  hintStyle: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 13,
                    color: palette.inkMuted,
                  ),
                  filled: true,
                  fillColor: palette.surfaceSubtle,
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: palette.semanticDangerTint,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: palette.semanticDanger.withValues(alpha: 0.35),
                    width: 1,
                  ),
                ),
                child: Text(
                  _error!,
                  key: const Key('json-import-error'),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: palette.semanticDanger,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                key: const Key('json-restore-backup-btn'),
                onPressed: _isBusy ? null : _import,
                style: FilledButton.styleFrom(
                  backgroundColor:
                      hasInput ? palette.accentSignal : palette.surfaceSubtle,
                  foregroundColor: hasInput ? Colors.white : palette.inkMuted,
                  side: !hasInput
                      ? BorderSide(color: palette.borderHairline, width: 1)
                      : BorderSide.none,
                  elevation: 0,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: Text(_isImporting ? 'Restoring…' : 'Restore Backup'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

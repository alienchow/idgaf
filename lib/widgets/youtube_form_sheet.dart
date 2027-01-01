import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../engine/pr_history_calculator.dart';
import '../models/models.dart';
import '../storage/app_storage.dart';
import '../theme/ironiq_theme.dart';
import 'plate_loader_sheet.dart';
import 'store_scope.dart';
import 'youtube_embed_widget.dart';

/// Opens the Braun Paper Ledger Exercise Form Video bottom sheet (using inline
/// `youtube-nocookie.com/embed/<id>` on BOTH Android WebView and Flutter Web,
/// plus numbered form cues and a PR History ledger).
Future<void> showYoutubeFormSheet(BuildContext context, Exercise exercise) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => YoutubeFormSheet(exercise: exercise),
  );
}

class YoutubeFormSheet extends StatelessWidget {
  const YoutubeFormSheet({super.key, required this.exercise});

  final Exercise exercise;

  Future<void> _openExternal(BuildContext context) async {
    final watchUrl = exercise.watchUrl;
    if (watchUrl == null) return;
    final uri = Uri.tryParse(watchUrl);
    if (uri == null || uri.scheme != 'https') return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open YouTube app.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final videoId = exercise.youtubeVideoId;
    final embedUrl = exercise.embedUrl;
    final cues = exercise.formCues;
    final store = GymStoreScope.maybeRead(context);
    final unit = store?.weightUnit;

    // Compute strictly chronological true personal records (newest-first).
    final prRows = store != null
        ? computeTruePersonalRecords(store.sessions, exercise)
        : const <PersonalRecordEntry>[];

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      minChildSize: 0.65,
      maxChildSize: 0.96,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: IronIQPalette.of(context).bgCanvas,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: SingleChildScrollView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
                const SizedBox(height: 14),
                Row(
                  children: [
                    IronIQPalette.of(context).equipmentBadge(
                      exercise.equipment,
                      size: 38,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${exercise.name} · Form Guide',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: IronIQPalette.of(context).inkPrimary,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${exercise.primaryMuscle.label} · ${exercise.equipment.label}',
                            style: IronIQTheme.bodySecondary.copyWith(color: IronIQPalette.of(context).inkSecondary),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => Navigator.of(context).pop(),
                      child: Semantics(
                        button: true,
                        label: 'Close form video',
                        excludeSemantics: true,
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
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // 16:9 Inline Embedded YouTube Player (real Android WebView + Web Iframe)
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: videoId != null && embedUrl != null
                        ? YoutubeEmbedPlayer(
                            videoId: videoId,
                            embedUrl: embedUrl,
                            title: '${exercise.name} form guide',
                            onOpenExternal: () => _openExternal(context),
                          )
                        : Container(
                            color: IronIQPalette.of(context).darkPill,
                            padding: const EdgeInsets.all(20),
                            child: Center(
                              child: SingleChildScrollView(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.videocam_off_outlined,
                                      size: 32,
                                      color: IronIQPalette.of(context).inkMuted,
                                    ),
                                    const SizedBox(height: 10),
                                    const Text(
                                      'No YouTube form video linked yet',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Edit this exercise in Library to attach a YouTube URL.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: IronIQPalette.of(context).inkMuted,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                  ),
                ),

                if (exercise.watchUrl != null) ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => _openExternal(context),
                      icon: Icon(
                        Icons.open_in_new_rounded,
                        size: 16,
                        color: IronIQPalette.of(context).accentSignal,
                      ),
                      label: Text(
                        'Open in YouTube',
                        style: TextStyle(color: IronIQPalette.of(context).inkPrimary),
                      ),
                    ),
                  ),
                ],

                if (store != null && store.isPlateLoadedExercise(exercise)) ...[
                  const SizedBox(height: 12),
                  ListenableBuilder(
                    listenable: store,
                    builder: (ctx, _) {
                      final p = IronIQPalette.of(ctx);
                      final profile = store.plateProfileFor(exercise);
                      final activeUnit = store.weightUnit;
                      final effectiveKg = store.effectiveBaseWeightKg(exercise);
                      final isCustom = store.hasCustomBaseWeight(exercise.id);
                      final valueStr =
                          '${formatWeightInUnit(effectiveKg, activeUnit)} ${activeUnit.label}';
                      final stepStr = activeUnit == WeightUnit.lb
                          ? '${formatPlateWeight(profile.plateStepLb)} lb'
                          : '${formatPlateWeight(profile.plateStepKg)} kg';
                      return Container(
                        key: Key('library-base-weight-card-${exercise.id}'),
                        decoration: p.cardDecoration(
                          borderColor: isCustom
                              ? p.semanticInfo.withValues(alpha: 0.4)
                              : p.borderHairline,
                        ),
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'EQUIPMENT BASE WEIGHT',
                                    style: IronIQTheme.eyebrowLabel.copyWith(
                                      color: p.inkMuted,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        '${profile.baseLabel}: $valueStr',
                                        key: Key(
                                          'library-base-weight-value-${exercise.id}',
                                        ),
                                        style: IronIQTheme.tabularNumeric
                                            .copyWith(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w600,
                                          color: p.inkPrimary,
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isCustom
                                              ? p.semanticInfoTint
                                              : p.surfaceSubtle,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          isCustom ? 'Custom' : 'Default',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: isCustom
                                                ? p.semanticInfo
                                                : p.inkSecondary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '$stepStr plate step · ${profile.isSymmetric ? '2-sided sleeves' : 'Single peg'}',
                                    style: IronIQTheme.bodySecondary.copyWith(
                                      fontSize: 12.5,
                                      color: p.inkSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            OutlinedButton(
                              key: Key(
                                'library-edit-base-weight-${exercise.id}',
                              ),
                              onPressed: () => showBaseWeightEditorSheet(
                                ctx,
                                store: store,
                                exercise: exercise,
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: p.inkPrimary,
                                side: BorderSide(
                                  color: p.borderStrong,
                                  width: 1.0,
                                ),
                                minimumSize: const Size(64, 40),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                shape: const StadiumBorder(),
                              ),
                              child: const Text('Edit'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],

                if (cues.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    decoration: IronIQPalette.of(context).cardDecoration(),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ...cues.asMap().entries.map((entry) {
                          return Padding(
                            padding: EdgeInsets.only(
                              bottom: entry.key == cues.length - 1 ? 0 : 12,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 24,
                                  height: 24,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: IronIQPalette.of(context).surfaceSubtle,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${entry.key + 1}',
                                    style: IronIQTheme.tabularNumeric.copyWith(
                                      fontSize: 12.5,
                                      color: IronIQPalette.of(context).inkSecondary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    entry.value,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w500,
                                      color: IronIQPalette.of(context).inkPrimary,
                                      height: 1.35,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ],

                if (prRows.isNotEmpty && unit != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    key: const Key('pr-history-section'),
                    decoration: IronIQPalette.of(context).cardDecoration(),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'PR History',
                                style: IronIQTheme.cardTitle,
                              ),
                            ),
                            Text(
                              '${prRows.length} ${prRows.length == 1 ? 'record' : 'records'}',
                              style: IronIQTheme.bodySecondary.copyWith(
                                fontSize: 12,
                                color: IronIQPalette.of(context).inkMuted,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        ...prRows.asMap().entries.map((entry) {
                          final row = entry.value;
                          final isLast = entry.key == prRows.length - 1;
                          final p = IronIQPalette.of(context);
                          final isPureBw =
                              (exercise.isBodyweight ||
                                      exercise.equipment ==
                                          EquipmentType.bodyweight) &&
                                  row.weightKg <= 1e-6;
                          final weightStr = isPureBw
                              ? 'BW'
                              : '${unit.formatWeight(row.weightKg)} ${unit.label}';
                          final e1rmStr = !isPureBw && row.estimated1RmKg > 0
                              ? 'e1RM ${unit.formatWeight(row.estimated1RmKg)} ${unit.label}'
                              : null;
                          final isWeightOnly =
                              row.type == PersonalRecordType.weight;
                          final chipBg = isWeightOnly
                              ? p.semanticInfoTint
                              : p.accentSignalTint;
                          final chipFg = isWeightOnly
                              ? p.semanticInfo
                              : p.accentSignal;
                          return Column(
                            key: Key('pr-history-row-${row.sessionId}'),
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 9,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 4,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            children: [
                                              Text(
                                                '$weightStr × ${row.reps}',
                                                style: IronIQTheme
                                                    .tabularNumeric
                                                    .copyWith(
                                                  fontSize: 15,
                                                  color: p.inkPrimary,
                                                ),
                                              ),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 7,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: chipBg,
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  row.type.label,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: chipFg,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          if (e1rmStr != null) ...[
                                            const SizedBox(height: 3),
                                            Text(
                                              e1rmStr,
                                              style: IronIQTheme.tabularNumeric
                                                  .copyWith(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w500,
                                                color: p.inkSecondary,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      formatLiftTooltipDate(row.date),
                                      style: IronIQTheme.tabularNumeric
                                          .copyWith(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        color: p.inkMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (!isLast) const Divider(height: 1),
                            ],
                          );
                        }),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

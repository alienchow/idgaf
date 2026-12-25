import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../theme/ironiq_theme.dart';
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

  static const List<String> _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  String _shortDate(DateTime dt) => '${_months[dt.month - 1]} ${dt.day}';

  @override
  Widget build(BuildContext context) {
    final videoId = exercise.youtubeVideoId;
    final embedUrl = exercise.embedUrl;
    final cues = exercise.formCues;
    final store = GymStoreScope.maybeRead(context);
    final unit = store?.weightUnit;

    // Extract top working sets per session for PR History ledger
    final prRows = <({double weightKg, int reps, DateTime date})>[];
    if (store != null) {
      final history = store.historyForExercise(exercise.id);
      for (final session in history) {
        final exLog = session.exercises.where(
          (e) => e.exerciseId == exercise.id,
        );
        for (final log in exLog) {
          final done = log.sets.where((s) => s.completed && !s.isWarmup);
          if (done.isEmpty) continue;
          final best = done.reduce((a, b) {
            final aScore =
                a.weightKg * (1 + (a.actualReps ?? a.targetReps) / 30);
            final bScore =
                b.weightKg * (1 + (b.actualReps ?? b.targetReps) / 30);
            return bScore > aScore ? b : a;
          });
          prRows.add((
            weightKg: best.weightKg,
            reps: best.actualReps ?? best.targetReps,
            date: session.startedAt,
          ));
        }
      }
      prRows.sort(
        (a, b) => math
            .max(b.weightKg, 0.0)
            .compareTo(math.max(a.weightKg, 0.0)),
      );
    }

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
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.videocam_off_outlined,
                                  size: 32,
                                  color: IronIQPalette.of(context).inkMuted,
                                ),
                                SizedBox(height: 10),
                                Text(
                                  'No YouTube form video linked yet',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                SizedBox(height: 4),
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
                    decoration: IronIQPalette.of(context).cardDecoration(),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'PR History',
                          style: IronIQTheme.cardTitle,
                        ),
                        const SizedBox(height: 12),
                        ...prRows.take(4).toList().asMap().entries.map((entry) {
                          final row = entry.value;
                          final isLast =
                              entry.key == math.min(prRows.length, 4) - 1;
                          final weightStr =
                              exercise.isBodyweight && row.weightKg == 0
                                  ? 'BW'
                                  : '${unit.formatWeight(row.weightKg)} ${unit.label}';
                          return Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 9,
                                ),
                                child: Row(
                                  children: [
                                    Text(
                                      '$weightStr × ${row.reps}',
                                      style: IronIQTheme.tabularNumeric.copyWith(
                                        fontSize: 15,
                                      ),
                                    ),
                                    const Spacer(),
                                    Text(
                                      _shortDate(row.date),
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        color: IronIQPalette.of(context).inkMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (!isLast) const Divider(),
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

import 'package:material_ui/material_ui.dart';

import '../theme/ironiq_theme.dart';

Widget buildYoutubeEmbed({
  required BuildContext context,
  required String videoId,
  required String embedUrl,
  required String title,
  required VoidCallback onOpenExternal,
}) {
  final p = IronIQPalette.of(context);
  return ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: AspectRatio(
      aspectRatio: 16 / 9,
      child: Material(
        color: p.darkPill,
        child: InkWell(
          onTap: onOpenExternal,
          child: Container(
            decoration: BoxDecoration(
              color: p.darkPill,
              border: Border.all(color: p.borderHairline),
              borderRadius: BorderRadius.circular(14),
            ),
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: p.accentSignal,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 32,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    color: p.darkPillInk,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Tap to play form video on YouTube ($videoId)',
                  style: TextStyle(
                    fontSize: 12,
                    color: p.inkMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

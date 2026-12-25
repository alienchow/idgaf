import 'dart:ui_web' as ui_web;

import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import '../models/exercise.dart';
import '../theme/ironiq_theme.dart';

final Set<String> _registeredViewTypes = <String>{};

Widget buildYoutubeEmbed({
  required BuildContext context,
  required String videoId,
  required String embedUrl,
  required String title,
  required VoidCallback onOpenExternal,
}) {
  // Defense-in-depth: strictly reconstruct canonical youtube-nocookie URL from
  // validated 11-char ID rather than trusting any caller-supplied embedUrl.
  final canonicalUrl = safeYoutubeEmbedUrl(videoId);
  if (canonicalUrl == null) {
    return const SizedBox.shrink();
  }

  final viewType = 'ironiq-yt-embed-$videoId';
  if (!_registeredViewTypes.contains(viewType)) {
    _registeredViewTypes.add(viewType);
    ui_web.platformViewRegistry.registerViewFactory(viewType, (int _) {
      final iframe = web.HTMLIFrameElement()
        ..src = canonicalUrl
        ..title = '$title Form Video'
        ..allow =
            'accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture'
        ..allowFullscreen = true
        ..referrerPolicy = 'strict-origin-when-cross-origin'
        ..setAttribute(
          'sandbox',
          'allow-scripts allow-same-origin allow-presentation allow-popups allow-popups-to-escape-sandbox',
        )
        ..style.border = 'none'
        ..style.width = '100%'
        ..style.height = '100%';
      return iframe;
    });
  }

  return ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        color: IronIQPalette.of(context).surfaceSubtle,
        child: HtmlElementView(viewType: viewType),
      ),
    ),
  );
}

import 'package:flutter/widgets.dart';

import 'youtube_embed_stub.dart'
    if (dart.library.js_interop) 'youtube_embed_web.dart'
    if (dart.library.io) 'youtube_embed_mobile.dart' as impl;

/// Cross-platform privacy-enhanced YouTube player (`youtube-nocookie.com`).
///
/// - On Flutter Web: embeds a sandboxed `HTMLIFrameElement`.
/// - On native Android/iOS: embeds an inline `WebViewWidget` (`webview_flutter`)
///   loading `youtube-nocookie.com/embed/<id>` with strict host allowlisting.
/// - In headless `flutter test` VM runs: falls back cleanly when
///   `WebViewPlatform.instance == null`.
class YoutubeEmbedPlayer extends StatelessWidget {
  const YoutubeEmbedPlayer({
    super.key,
    required this.videoId,
    required this.embedUrl,
    required this.title,
    required this.onOpenExternal,
  });

  final String videoId;
  final String embedUrl;
  final String title;
  final VoidCallback onOpenExternal;

  @override
  Widget build(BuildContext context) {
    return impl.buildYoutubeEmbed(
      context: context,
      videoId: videoId,
      embedUrl: embedUrl,
      title: title,
      onOpenExternal: onOpenExternal,
    );
  }
}

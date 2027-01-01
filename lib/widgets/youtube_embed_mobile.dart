import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models/exercise.dart';
import '../theme/ironiq_theme.dart';

/// Validates whether a WebView navigation URL is strictly allowed for inline
/// YouTube playback. Blocks non-HTTPS schemes (except `about:blank`), userInfo
/// spoofing (`https://youtube.com@evil.com`), broad `*.google.com` hosts,
/// lookalike domains (`youtube.com.evil.com`), and arbitrary third-party hosts.
@visibleForTesting
bool isAllowedYoutubeNavigationUrl(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  if (uri.scheme == 'about' && url.trim() == 'about:blank') {
    return true;
  }
  if (uri.scheme != 'https') return false;
  if (uri.userInfo.isNotEmpty) return false;
  final host = uri.host.toLowerCase();
  if (host.isEmpty) return false;

  const exactAllowedHosts = <String>{
    'youtube-nocookie.com',
    'www.youtube-nocookie.com',
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
    'youtu.be',
    'i.ytimg.com',
    's.ytimg.com',
    'yt3.ggpht.com',
  };
  if (exactAllowedHosts.contains(host)) return true;

  return host.endsWith('.youtube-nocookie.com') ||
      host.endsWith('.googlevideo.com') ||
      host.endsWith('.ytimg.com');
}

/// Real inline embedded YouTube player for native Android/iOS using
/// `webview_flutter` (with strict 11-char ID validation, `youtube-nocookie.com`
/// `baseUrl` Referer so Error 153 never occurs, and host-allowlisted navigation).
///
/// Falls back cleanly ONLY when `WebViewPlatform.instance == null` (headless
/// `flutter test` VM runs).
Widget buildYoutubeEmbed({
  required BuildContext context,
  required String videoId,
  required String embedUrl,
  required String title,
  required VoidCallback onOpenExternal,
}) {
  if (!isValidYoutubeVideoId(videoId)) {
    return _InvalidOrHeadlessFallback(
      title: title,
      message: 'Invalid YouTube video ID.',
      onOpenExternal: onOpenExternal,
    );
  }

  // Headless `flutter test` VM has no native WebViewPlatform registered.
  if (WebViewPlatform.instance == null) {
    return _InvalidOrHeadlessFallback(
      title: title,
      message: 'Inline YouTube player ready on Android/Web.',
      onOpenExternal: onOpenExternal,
    );
  }

  return _AndroidYoutubeWebView(
    key: ValueKey('android-yt-$videoId'),
    videoId: videoId,
    title: title,
  );
}

class _AndroidYoutubeWebView extends StatefulWidget {
  const _AndroidYoutubeWebView({
    super.key,
    required this.videoId,
    required this.title,
  });

  final String videoId;
  final String title;

  @override
  State<_AndroidYoutubeWebView> createState() => _AndroidYoutubeWebViewState();
}

class _AndroidYoutubeWebViewState extends State<_AndroidYoutubeWebView> {
  late final WebViewController _controller;

  @override
  void initState() {
    super.initState();
    final safeId = widget.videoId;
    final html = '''
<!DOCTYPE html>
<html>
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0">
  <style>
    html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: #111111; overflow: hidden; }
    iframe { position: fixed; top: 0; left: 0; width: 100%; height: 100%; border: 0; }
  </style>
</head>
<body>
  <iframe
    src="https://www.youtube-nocookie.com/embed/$safeId?rel=0&modestbranding=1&playsinline=1"
    allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; fullscreen"
    allowfullscreen
    referrerpolicy="strict-origin-when-cross-origin"
  ></iframe>
</body>
</html>
''';

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF111111))
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            return isAllowedYoutubeNavigationUrl(request.url)
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
        ),
      )
      ..loadHtmlString(
        html,
        baseUrl: 'https://www.youtube-nocookie.com',
      );
  }

  @override
  Widget build(BuildContext context) {
    return WebViewWidget(controller: _controller);
  }
}

class _InvalidOrHeadlessFallback extends StatelessWidget {
  const _InvalidOrHeadlessFallback({
    required this.title,
    required this.message,
    required this.onOpenExternal,
  });

  final String title;
  final String message;
  final VoidCallback onOpenExternal;

  @override
  Widget build(BuildContext context) {
    final p = IronIQPalette.of(context);
    return Container(
      color: p.darkPill,
      padding: const EdgeInsets.all(16),
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.play_circle_fill_rounded,
                size: 42,
                color: p.accentSignal,
              ),
              const SizedBox(height: 8),
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: p.darkPillInk,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: p.inkMuted,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

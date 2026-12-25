import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/widgets/youtube_embed_mobile.dart';

void main() {
  group('YouTube WebView navigation URL allowlist security', () {
    test('allows valid privacy-enhanced YouTube playback and asset URLs', () {
      expect(
        isAllowedYoutubeNavigationUrl(
          'https://www.youtube-nocookie.com/embed/rT7DgCr-3pg?rel=0',
        ),
        isTrue,
      );
      expect(
        isAllowedYoutubeNavigationUrl('https://youtube-nocookie.com/embed/abc123DEF45'),
        isTrue,
      );
      expect(
        isAllowedYoutubeNavigationUrl('https://www.youtube.com/watch?v=rT7DgCr-3pg'),
        isTrue,
      );
      expect(
        isAllowedYoutubeNavigationUrl('https://m.youtube.com/watch?v=rT7DgCr-3pg'),
        isTrue,
      );
      expect(
        isAllowedYoutubeNavigationUrl('https://youtu.be/rT7DgCr-3pg'),
        isTrue,
      );
      expect(
        isAllowedYoutubeNavigationUrl('https://i.ytimg.com/vi/rT7DgCr-3pg/hqdefault.jpg'),
        isTrue,
      );
      expect(
        isAllowedYoutubeNavigationUrl('https://rr1---sn-abc.googlevideo.com/videoplayback'),
        isTrue,
      );
      expect(isAllowedYoutubeNavigationUrl('about:blank'), isTrue);
    });

    test('blocks non-HTTPS schemes, javascript:, data:, and file:', () {
      expect(
        isAllowedYoutubeNavigationUrl('javascript:alert(1)'),
        isFalse,
      );
      expect(
        isAllowedYoutubeNavigationUrl('http://www.youtube-nocookie.com/embed/rT7DgCr-3pg'),
        isFalse,
      );
      expect(
        isAllowedYoutubeNavigationUrl('data:text/html,<script>alert(1)</script>'),
        isFalse,
      );
      expect(
        isAllowedYoutubeNavigationUrl('file:///etc/passwd'),
        isFalse,
      );
      expect(isAllowedYoutubeNavigationUrl('about:srcdoc'), isFalse);
    });

    test('blocks userInfo spoofing, lookalike domains, and broad *.google.com', () {
      expect(
        isAllowedYoutubeNavigationUrl('https://www.youtube.com@evil.com/embed/rT7DgCr-3pg'),
        isFalse,
      );
      expect(
        isAllowedYoutubeNavigationUrl('https://user:pass@www.youtube-nocookie.com/embed/rT7DgCr-3pg'),
        isFalse,
      );
      expect(
        isAllowedYoutubeNavigationUrl('https://youtube.com.evil.com/embed/rT7DgCr-3pg'),
        isFalse,
      );
      expect(
        isAllowedYoutubeNavigationUrl('https://evil.google.com/phish'),
        isFalse,
      );
      expect(
        isAllowedYoutubeNavigationUrl('https://accounts.google.com/signin'),
        isFalse,
      );
      expect(
        isAllowedYoutubeNavigationUrl('https://example.com/'),
        isFalse,
      );
    });
  });
}

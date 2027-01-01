import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

const Set<String> _allowedOpenFoodFactsHosts = <String>{
  'world.openfoodfacts.org',
  'search.openfoodfacts.org',
};

bool _isAllowedWebUri(Uri? uri) {
  if (uri == null) return false;
  if (uri.scheme != 'https') return false;
  if (!_allowedOpenFoodFactsHosts.contains(uri.host)) return false;
  if (uri.hasPort && uri.port != 443) return false;
  if (uri.userInfo.isNotEmpty) return false;
  return true;
}

/// Flutter Web HTTPS GET implementation using `window.fetch` + `AbortController`.
///
/// Omits custom `User-Agent` / `Accept` headers and cookies (`credentials: 'omit'`)
/// so browsers issue a simple CORS GET request without preflight failure against
/// Open Food Facts' CORS-enabled endpoints (`search.openfoodfacts.org` and
/// `world.openfoodfacts.org`), and validates any final redirected `response.url`
/// against the same strict HTTPS host allowlist.
Future<String?> fetchOpenFoodFactsJson(
  Uri uri, {
  required Duration timeout,
  required int maxBytes,
  required String userAgent,
}) async {
  if (!_isAllowedWebUri(uri)) {
    return null;
  }
  final controller = web.AbortController();
  final timer = Timer(timeout, () {
    try {
      controller.abort();
    } catch (_) {}
  });
  try {
    final init = web.RequestInit(
      method: 'GET',
      mode: 'cors',
      credentials: 'omit',
      signal: controller.signal,
    );
    final response = await web.window.fetch(uri.toString().toJS, init).toDart;
    if (!response.ok) return null;
    if (response.url.isNotEmpty &&
        !_isAllowedWebUri(Uri.tryParse(response.url))) {
      return null;
    }

    final rawLength = response.headers.get('content-length');
    if (rawLength != null) {
      final parsedLen = int.tryParse(rawLength.trim());
      if (parsedLen != null && parsedLen > maxBytes) {
        return null;
      }
    }

    final text = (await response.text().toDart).toDart;
    if (text.isEmpty) return null;
    if (utf8.encode(text).length > maxBytes) {
      return null;
    }
    return text;
  } catch (_) {
    return null;
  } finally {
    timer.cancel();
  }
}

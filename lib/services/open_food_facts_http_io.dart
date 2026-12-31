import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Native `dart:io` HTTPS GET implementation with strict timeout,
/// redirect-disable (prevents SSRF / HTTPS downgrade), `User-Agent`,
/// and response byte cap.
Future<String?> fetchOpenFoodFactsJson(
  Uri uri, {
  required Duration timeout,
  required int maxBytes,
  required String userAgent,
}) async {
  if (uri.scheme != 'https' || uri.host != 'world.openfoodfacts.org') {
    return null;
  }
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.getUrl(uri).timeout(timeout);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.userAgentHeader, userAgent);
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final response = await request.close().timeout(timeout);
    if (response.statusCode != HttpStatus.ok ||
        response.contentLength > maxBytes) {
      return null;
    }

    final bytes = <int>[];
    await for (final chunk in response.timeout(timeout)) {
      if (bytes.length + chunk.length > maxBytes) {
        return null;
      }
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes, allowMalformed: true);
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

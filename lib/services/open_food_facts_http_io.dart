import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

const Set<String> _allowedOpenFoodFactsHosts = <String>{
  'world.openfoodfacts.org',
  'search.openfoodfacts.org',
};

const int _maxRedirects = 2;

/// Validates that [uri] uses HTTPS on default port 443 with no `userInfo` and
/// targets an allowlisted Open Food Facts host.
@visibleForTesting
bool isAllowedOpenFoodFactsUri(Uri uri) {
  if (uri.scheme != 'https') return false;
  if (!_allowedOpenFoodFactsHosts.contains(uri.host)) return false;
  if (uri.hasPort && uri.port != 443) return false;
  if (uri.userInfo.isNotEmpty) return false;
  return true;
}

/// Native `dart:io` HTTPS GET implementation with overall deadline across
/// redirects and streaming chunks, strict allowlisted HTTPS-only redirect
/// validation (prevents SSRF / HTTPS downgrade), `User-Agent`, and response
/// byte cap.
Future<String?> fetchOpenFoodFactsJson(
  Uri uri, {
  required Duration timeout,
  required int maxBytes,
  required String userAgent,
}) async {
  if (!isAllowedOpenFoodFactsUri(uri)) {
    return null;
  }
  final stopwatch = Stopwatch()..start();
  Duration remaining() {
    final rem = timeout - stopwatch.elapsed;
    return rem.isNegative ? Duration.zero : rem;
  }

  final client = HttpClient()..connectionTimeout = timeout;
  try {
    var currentUri = uri;
    for (var hop = 0; hop <= _maxRedirects; hop++) {
      final remReq = remaining();
      if (remReq == Duration.zero) return null;

      final request = await client.getUrl(currentUri).timeout(remReq);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.userAgentHeader, userAgent);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');

      final remResp = remaining();
      if (remResp == Duration.zero) return null;
      final response = await request.close().timeout(remResp);

      final isRedirect = response.statusCode == HttpStatus.movedPermanently ||
          response.statusCode == HttpStatus.found ||
          response.statusCode == HttpStatus.seeOther ||
          response.statusCode == HttpStatus.temporaryRedirect ||
          response.statusCode == HttpStatus.permanentRedirect;
      if (isRedirect && hop < _maxRedirects) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        // Cancel subscription immediately instead of unbounded response.drain().
        final sub = response.listen((_) {}, onError: (_) {});
        await sub.cancel();
        if (location == null || location.trim().isEmpty) return null;
        final nextUri = currentUri.resolve(location.trim());
        if (!isAllowedOpenFoodFactsUri(nextUri)) {
          return null;
        }
        currentUri = nextUri;
        continue;
      }

      if (response.statusCode != HttpStatus.ok ||
          response.contentLength > maxBytes) {
        final sub = response.listen((_) {}, onError: (_) {});
        await sub.cancel();
        return null;
      }

      final bytes = <int>[];
      final iterator = StreamIterator<List<int>>(response);
      try {
        while (true) {
          final remChunk = remaining();
          if (remChunk == Duration.zero) return null;
          final hasNext = await iterator.moveNext().timeout(remChunk);
          if (!hasNext) break;
          final chunk = iterator.current;
          if (bytes.length + chunk.length > maxBytes) {
            return null;
          }
          bytes.addAll(chunk);
        }
      } finally {
        await iterator.cancel();
      }
      return utf8.decode(bytes, allowMalformed: true);
    }
    return null;
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

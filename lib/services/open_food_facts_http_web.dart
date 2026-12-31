/// Safe web fallback returning `null` so Flutter Web builds and UAT never
/// fail with `dart:io` import or CORS errors.
Future<String?> fetchOpenFoodFactsJson(
  Uri uri, {
  required Duration timeout,
  required int maxBytes,
  required String userAgent,
}) async {
  return null;
}

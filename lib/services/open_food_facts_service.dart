import 'dart:convert';

import '../agent/agent_safety.dart';
import '../models/nutrition.dart';
import 'open_food_facts_http_io.dart'
    if (dart.library.js_interop) 'open_food_facts_http_web.dart' as http_impl;

/// Injectable fetcher signature for deterministic offline unit testing.
typedef OpenFoodFactsFetcher = Future<String?> Function(
  Uri uri, {
  required Duration timeout,
  required int maxBytes,
  required String userAgent,
});

/// Free, API-keyless Open Food Facts v2 barcode lookup and Search-a-licious
/// 3.5M+ food text search service (Android, iOS, Desktop, and Flutter Web).
///
/// Security & reliability invariants:
/// - Strict barcode validation (`^\d{8,14}$` — EAN-8, UPC-A, EAN-13, ITF-14).
/// - HTTPS only to `search.openfoodfacts.org` and `world.openfoodfacts.org`.
/// - Strict timeouts, response byte caps, and safe `null`/empty fallback offline.
/// - Guards against NaN, Infinity, negative values, and control characters.
class OpenFoodFactsService {
  const OpenFoodFactsService({this.fetcher});

  static const Duration requestTimeout = Duration(seconds: 8);
  static const Duration searchTimeout = Duration(seconds: 12);
  static const int maxResponseBytes = 256 * 1024; // 256 KB
  static const int maxSearchResponseBytes = 1024 * 1024; // 1 MB
  static const String userAgent = 'IDGAF-App/1.0';
  static final RegExp barcodePattern = RegExp(r'^\d{8,14}$');
  static final RegExp _brandTagPrefixPattern = RegExp(r'^[a-z]{2,3}:');

  static const String _productFields =
      'product_name,product_name_en,brands,serving_size,serving_quantity,nutriments';
  static const String _searchFields =
      'code,product_name,product_name_en,brands,serving_size,serving_quantity,nutriments';

  final OpenFoodFactsFetcher? fetcher;

  /// Returns true when [rawBarcode] is a valid 8–14 digit numeric barcode.
  static bool isValidBarcode(String? rawBarcode) {
    if (rawBarcode == null) return false;
    return barcodePattern.hasMatch(rawBarcode.trim());
  }

  /// Builds the locked HTTPS Open Food Facts v2 endpoint URI for [barcode].
  static Uri buildProductUri(String barcode) {
    return Uri.https(
      'world.openfoodfacts.org',
      '/api/v2/product/$barcode.json',
      const {
        'fields': _productFields,
      },
    );
  }

  /// Builds the locked HTTPS Open Food Facts Search-a-licious full-text search
  /// URI for [query] (sub-second responses, ~2–6 KB payloads, ranked relevance).
  static Uri buildSearchUri(String query, {int pageSize = 15}) {
    final safeQuery = AgentSafety.sanitizeText(query, maxLength: 80);
    final clampedSize = pageSize.clamp(1, 25);
    return Uri.https(
      'search.openfoodfacts.org',
      '/search',
      {
        'q': safeQuery,
        'page_size': '$clampedSize',
        'fields': _searchFields,
      },
    );
  }

  /// Legacy `/cgi/search.pl` fallback URI when Search-a-licious is unreachable.
  static Uri buildLegacySearchUri(String query, {int pageSize = 15}) {
    final safeQuery = AgentSafety.sanitizeText(query, maxLength: 80);
    final clampedSize = pageSize.clamp(1, 25);
    return Uri.https(
      'world.openfoodfacts.org',
      '/cgi/search.pl',
      {
        'search_terms': safeQuery,
        'search_simple': '1',
        'action': 'process',
        'json': '1',
        'page_size': '$clampedSize',
        'fields': _searchFields,
      },
    );
  }

  /// Looks up a barcode from Open Food Facts and returns a sanitized [FoodItem],
  /// or `null` if invalid, not found, offline, or malformed.
  Future<FoodItem?> lookupBarcode(String rawBarcode) async {
    final barcode = rawBarcode.trim();
    if (!isValidBarcode(barcode)) return null;

    final uri = buildProductUri(barcode);
    String? rawJson;
    try {
      rawJson = fetcher != null
          ? await fetcher!(
              uri,
              timeout: requestTimeout,
              maxBytes: maxResponseBytes,
              userAgent: userAgent,
            )
          : await http_impl.fetchOpenFoodFactsJson(
              uri,
              timeout: requestTimeout,
              maxBytes: maxResponseBytes,
              userAgent: userAgent,
            );
    } catch (_) {
      return null;
    }

    if (rawJson == null || rawJson.isEmpty) return null;
    if (utf8.encode(rawJson).length > maxResponseBytes) return null;

    return parseProductJson(barcode, rawJson);
  }

  /// Searches Open Food Facts' global database (3.5M+ foods) by text query.
  /// Queries the fast Search-a-licious endpoint first and only falls back to
  /// `world.openfoodfacts.org/cgi/search.pl` if the primary endpoint fails or
  /// returns a malformed envelope (never on a valid 0-hit `{"hits": []}`).
  /// Returns an empty list if offline, query is < 2 chars, or on error.
  Future<List<FoodItem>> searchFoods(
    String rawQuery, {
    int pageSize = 15,
  }) async {
    final query = AgentSafety.sanitizeText(rawQuery, maxLength: 80);
    if (query.length < 2) return const <FoodItem>[];

    final primaryUri = buildSearchUri(query, pageSize: pageSize);
    final primaryRaw = await _fetchSearchRaw(primaryUri);
    if (primaryRaw != null) {
      final parsed = _parseSearchJsonEnvelope(primaryRaw);
      if (parsed != null) return parsed;
    }

    // Fall back to legacy cgi/search.pl only when primary failed or returned
    // an invalid/non-JSON envelope.
    final legacyUri = buildLegacySearchUri(query, pageSize: pageSize);
    final legacyRaw = await _fetchSearchRaw(legacyUri);
    if (legacyRaw == null) return const <FoodItem>[];
    return _parseSearchJsonEnvelope(legacyRaw) ?? const <FoodItem>[];
  }

  Future<String?> _fetchSearchRaw(Uri uri) async {
    String? rawJson;
    try {
      rawJson = fetcher != null
          ? await fetcher!(
              uri,
              timeout: searchTimeout,
              maxBytes: maxSearchResponseBytes,
              userAgent: userAgent,
            )
          : await http_impl.fetchOpenFoodFactsJson(
              uri,
              timeout: searchTimeout,
              maxBytes: maxSearchResponseBytes,
              userAgent: userAgent,
            );
    } catch (_) {
      return null;
    }
    if (rawJson == null || rawJson.isEmpty) return null;
    if (utf8.encode(rawJson).length > maxSearchResponseBytes) {
      return null;
    }
    return rawJson;
  }

  /// Parses an Open Food Facts v2 JSON payload into a [FoodItem].
  static FoodItem? parseProductJson(String barcode, String rawJson) {
    if (!isValidBarcode(barcode)) return null;
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return null;
      final status = decoded['status'];
      if (status != 1) return null;

      final product = decoded['product'];
      if (product is! Map<String, dynamic>) return null;

      return _parseProductMap(
        product,
        explicitBarcode: barcode,
        category: 'Scanned',
      );
    } catch (_) {
      return null;
    }
  }

  /// Parses an Open Food Facts search JSON response (supports both
  /// Search-a-licious `hits` and legacy `/cgi/search.pl` `products`) into
  /// deduplicated sanitized [FoodItem]s.
  static List<FoodItem> parseSearchJson(String rawJson) {
    return _parseSearchJsonEnvelope(rawJson) ?? const <FoodItem>[];
  }

  /// Returns `null` when [rawJson] is not valid JSON or lacks a `hits`/`products`
  /// list, distinguishing transport/gateway errors from a valid empty result set.
  static List<FoodItem>? _parseSearchJsonEnvelope(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return null;
      final rawList = decoded['hits'] ?? decoded['products'];
      if (rawList is! List) return null;

      final results = <FoodItem>[];
      final seen = <String>{};
      for (final raw in rawList) {
        if (raw is! Map<String, dynamic>) continue;
        final item = _parseProductMap(raw, category: 'Online');
        if (item == null) continue;
        final dedupeKey =
            '${item.name.toLowerCase()}|${(item.brand ?? '').toLowerCase()}|${item.calories.round()}';
        if (seen.add(dedupeKey)) {
          results.add(item);
        }
      }
      return results;
    } catch (_) {
      return null;
    }
  }

  static String _extractBrand(dynamic rawBrands) {
    if (rawBrands is String) {
      return AgentSafety.sanitizeText(
        rawBrands.replaceFirst(_brandTagPrefixPattern, ''),
        maxLength: 100,
      );
    }
    if (rawBrands is List) {
      final parts = <String>[];
      for (final entry in rawBrands) {
        if (entry is! String) continue;
        final cleaned = AgentSafety.sanitizeText(
          entry.trim().replaceFirst(_brandTagPrefixPattern, ''),
          maxLength: 60,
        );
        if (cleaned.isNotEmpty) {
          parts.add(cleaned);
        }
        if (parts.length >= 3) break;
      }
      return AgentSafety.sanitizeText(parts.join(', '), maxLength: 100);
    }
    return '';
  }

  static FoodItem? _parseProductMap(
    Map<String, dynamic> product, {
    String? explicitBarcode,
    required String category,
  }) {
    final rawName = product['product_name'];
    final rawNameEn = product['product_name_en'];
    var name = AgentSafety.sanitizeText(
      rawName is String ? rawName : null,
      maxLength: 120,
    );
    if (name.isEmpty) {
      name = AgentSafety.sanitizeText(
        rawNameEn is String ? rawNameEn : null,
        maxLength: 120,
      );
    }
    if (name.isEmpty) return null;

    final rawCode = explicitBarcode ?? (product['code']?.toString().trim() ?? '');
    final validBarcode = isValidBarcode(rawCode) ? rawCode : null;

    final brand = _extractBrand(product['brands']);
    final rawServing = product['serving_size'];
    final rawServingSize = AgentSafety.sanitizeText(
      rawServing is String ? rawServing : null,
      maxLength: 64,
    );
    final servingQty = _parseNonNegativeDouble(product['serving_quantity']);
    final nutriments = product['nutriments'];
    if (nutriments is! Map<String, dynamic>) return null;

    final kcalServing = _extractKcal(
      nutriments,
      kcalKey: 'energy-kcal_serving',
      kjKey: 'energy-kj_serving',
    );
    final kcal100g = _extractKcal(
      nutriments,
      kcalKey: 'energy-kcal_100g',
      kjKey: 'energy-kj_100g',
    );

    if (kcalServing == null && kcal100g == null) {
      return null;
    }

    final double calories;
    final double protein;
    final double carbs;
    final double fat;
    final double servingGrams;
    final String servingLabel;

    if (kcalServing != null) {
      calories = kcalServing.clamp(0.0, 10000.0);
      servingGrams = (servingQty != null && servingQty >= 1.0)
          ? servingQty.clamp(1.0, 5000.0)
          : 100.0;
      servingLabel = rawServingSize.isNotEmpty
          ? rawServingSize
          : '${servingGrams.round()} g';
      protein = (_parseNonNegativeDouble(nutriments['proteins_serving']) ??
              _scaledFrom100g(nutriments['proteins_100g'], servingGrams))
          .clamp(0.0, 1000.0);
      carbs = (_parseNonNegativeDouble(nutriments['carbohydrates_serving']) ??
              _scaledFrom100g(nutriments['carbohydrates_100g'], servingGrams))
          .clamp(0.0, 1000.0);
      fat = (_parseNonNegativeDouble(nutriments['fat_serving']) ??
              _scaledFrom100g(nutriments['fat_100g'], servingGrams))
          .clamp(0.0, 1000.0);
    } else {
      final hasServingQty =
          servingQty != null && servingQty >= 1.0 && servingQty <= 2000.0;
      servingGrams = hasServingQty ? servingQty : 100.0;
      servingLabel = hasServingQty
          ? (rawServingSize.isNotEmpty
              ? rawServingSize
              : '${servingGrams.round()} g')
          : '100 g';
      final scale = servingGrams / 100.0;
      calories = (kcal100g! * scale).clamp(0.0, 10000.0);
      protein =
          ((_parseNonNegativeDouble(nutriments['proteins_100g']) ?? 0.0) *
                  scale)
              .clamp(0.0, 1000.0);
      carbs =
          ((_parseNonNegativeDouble(nutriments['carbohydrates_100g']) ?? 0.0) *
                  scale)
              .clamp(0.0, 1000.0);
      fat = ((_parseNonNegativeDouble(nutriments['fat_100g']) ?? 0.0) * scale)
          .clamp(0.0, 1000.0);
    }

    final safeSlug = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final id = validBarcode != null
        ? 'off_$validBarcode'
        : 'off_${safeSlug.isEmpty ? 'item' : safeSlug}_${calories.round()}';

    return FoodItem(
      id: id,
      name: name,
      brand: brand.isEmpty ? null : brand,
      barcode: validBarcode,
      servingLabel: servingLabel,
      servingGrams: _round1(servingGrams),
      calories: _round1(calories),
      proteinGrams: _round1(protein),
      carbsGrams: _round1(carbs),
      fatGrams: _round1(fat),
      category: category,
      isCustom: true,
      aliases: [
        if (brand.isNotEmpty) '$brand $name',
        ?validBarcode,
      ],
    );
  }

  static double? _extractKcal(
    Map<String, dynamic> nutriments, {
    required String kcalKey,
    required String kjKey,
  }) {
    final kcal = _parseNonNegativeDouble(nutriments[kcalKey]);
    if (kcal != null) return kcal;
    final kj = _parseNonNegativeDouble(nutriments[kjKey]);
    if (kj != null) return kj / 4.184;
    return null;
  }

  static double _scaledFrom100g(dynamic raw100g, double servingGrams) {
    final v = _parseNonNegativeDouble(raw100g);
    if (v == null) return 0.0;
    return v * (servingGrams / 100.0);
  }

  static double? _parseNonNegativeDouble(dynamic raw) {
    double? parsed;
    if (raw is num) {
      parsed = raw.toDouble();
    } else if (raw is String) {
      parsed = double.tryParse(raw.trim());
    }
    if (parsed == null || !parsed.isFinite || parsed < 0.0) {
      return null;
    }
    return parsed;
  }

  static double _round1(double v) =>
      v.isFinite ? double.parse(v.toStringAsFixed(1)) : 0.0;
}

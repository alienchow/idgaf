import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/app.dart';
import 'package:ironiq_gym_app/data/food_catalog.dart';
import 'package:ironiq_gym_app/services/open_food_facts_http_io.dart' as off_io;
import 'package:ironiq_gym_app/services/open_food_facts_service.dart';
import 'package:ironiq_gym_app/state/gym_store.dart';
import 'package:ironiq_gym_app/storage/app_storage.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Expanded offline FoodCatalog includes Latte, Nutella, and everyday staples',
      () {
    expect(FoodCatalog.builtInFoods.length, greaterThanOrEqualTo(150));

    final latteMatches = FoodCatalog.searchFoods('latte', const []);
    expect(latteMatches, isNotEmpty);
    expect(
      latteMatches.first.item.name.toLowerCase(),
      contains('latte'),
    );
    // Scattered cross-word false positives must NOT pollute "latte" results.
    expect(
      latteMatches.any((m) => m.item.name.toLowerCase().contains('pea protein')),
      isFalse,
      reason: 'Scattered chars in Plant / Pea Protein Blend must not match latte',
    );
    expect(
      latteMatches.any((m) => m.item.name.toLowerCase().contains('salmon')),
      isFalse,
    );

    // Compact word-boundary abbreviations still work cleanly.
    final abbrMatches = FoodCatalog.searchFoods('chkn', const []);
    expect(abbrMatches, isNotEmpty);
    expect(abbrMatches.first.item.name.toLowerCase(), contains('chicken'));

    final nutellaMatches = FoodCatalog.searchFoods('nutella', const []);
    expect(nutellaMatches, isNotEmpty);
    expect(nutellaMatches.first.item.id, 'food_nutella');
    expect(nutellaMatches.first.item.calories, 80);

    final ids = FoodCatalog.builtInFoods.map((f) => f.id).toSet();
    expect(ids.length, FoodCatalog.builtInFoods.length,
        reason: 'All built-in food IDs must be unique');
  });

  test('OpenFoodFactsService.searchFoods queries Search-a-licious HTTPS API, strips brand tag prefixes, and deduplicates',
      () async {
    Uri? capturedUri;
    final mockResponse = jsonEncode({
      'hits': [
        {
          'code': '8886008101053',
          'product_name': 'Oatside Barista Blend Oat Milk',
          'brands': ['xx:Oatside'],
          'serving_size': '200 ml',
          'serving_quantity': 200,
          'nutriments': {
            'energy-kcal_serving': 110,
            'proteins_serving': 2.0,
            'carbohydrates_serving': 12.0,
            'fat_serving': 6.0,
          },
        },
        // Duplicate entry should be deduplicated
        {
          'code': '8886008101054',
          'product_name': 'Oatside Barista Blend Oat Milk',
          'brands': ['xx:Oatside'],
          'serving_size': '200 ml',
          'serving_quantity': 200,
          'nutriments': {
            'energy-kcal_serving': 110,
            'proteins_serving': 2.0,
            'carbohydrates_serving': 12.0,
            'fat_serving': 6.0,
          },
        },
        // Missing calories should be skipped
        {
          'code': '12345678',
          'product_name': 'Broken No-Kcal Item',
          'nutriments': {},
        },
        // Non-string product_name should be skipped safely without throwing
        {
          'code': '99999999',
          'product_name': 42,
          'brands': [123, 'en:Ignored'],
          'nutriments': {'energy-kcal_100g': 100},
        },
      ],
    });

    final service = OpenFoodFactsService(
      fetcher: (uri, {required timeout, required maxBytes, required userAgent}) async {
        capturedUri = uri;
        expect(uri.scheme, 'https');
        expect(uri.host, 'search.openfoodfacts.org');
        expect(uri.path, '/search');
        expect(uri.queryParameters['q'], 'oatside');
        return mockResponse;
      },
    );

    final results = await service.searchFoods('oatside');
    expect(capturedUri, isNotNull);
    expect(results.length, 1);
    expect(results.first.name, 'Oatside Barista Blend Oat Milk');
    expect(results.first.brand, 'Oatside');
    expect(results.first.calories, 110);
    expect(results.first.id, 'off_8886008101053');
  });

  test('OpenFoodFactsService.searchFoods falls back to legacy cgi/search.pl when Search-a-licious fails',
      () async {
    final requestedHosts = <String>[];
    final service = OpenFoodFactsService(
      fetcher: (uri, {required timeout, required maxBytes, required userAgent}) async {
        requestedHosts.add(uri.host);
        if (uri.host == 'search.openfoodfacts.org') {
          return null; // Simulate Search-a-licious timeout/outage
        }
        expect(uri.host, 'world.openfoodfacts.org');
        expect(uri.path, '/cgi/search.pl');
        expect(uri.queryParameters['search_terms'], 'latte');
        return jsonEncode({
          'products': [
            {
              'code': '5760466920537',
              'product_name': 'Caffè Latte',
              'brands': 'Starbucks',
              'serving_size': '220 ml',
              'serving_quantity': 220,
              'nutriments': {
                'energy-kcal_100g': 70.0,
                'proteins_100g': 2.8,
                'carbohydrates_100g': 8.7,
                'fat_100g': 2.4,
              },
            },
          ],
        });
      },
    );

    final results = await service.searchFoods('latte');
    expect(requestedHosts, ['search.openfoodfacts.org', 'world.openfoodfacts.org']);
    expect(results.length, 1);
    expect(results.first.name, 'Caffè Latte');
    expect(results.first.brand, 'Starbucks');
    expect(results.first.calories, 154.0);
  });

  test('OpenFoodFactsService.searchFoods does NOT call legacy fallback on valid 0-hit response and falls back to product_name_en',
      () async {
    final requestedHosts = <String>[];
    final emptyService = OpenFoodFactsService(
      fetcher: (uri, {required timeout, required maxBytes, required userAgent}) async {
        requestedHosts.add(uri.host);
        expect(uri.queryParameters['fields'], contains('product_name_en'));
        return jsonEncode({'hits': []});
      },
    );

    final emptyResults = await emptyService.searchFoods('zzzznonexistentfood');
    expect(emptyResults, isEmpty);
    expect(
      requestedHosts,
      ['search.openfoodfacts.org'],
      reason: 'Valid 0-hit Search-a-licious envelope must not stall on legacy cgi/search.pl',
    );

    final enFallbackItems = OpenFoodFactsService.parseSearchJson(jsonEncode({
      'hits': [
        {
          'code': '4901234567890',
          'product_name': '',
          'product_name_en': 'Matcha Oat Latte',
          'brands': ['en:Oatside'],
          'serving_size': '250 ml',
          'serving_quantity': 250,
          'nutriments': {
            'energy-kcal_100g': 60.0,
            'proteins_100g': 1.2,
            'carbohydrates_100g': 8.0,
            'fat_100g': 2.5,
          },
        },
      ],
    }));
    expect(enFallbackItems.length, 1);
    expect(enFallbackItems.first.name, 'Matcha Oat Latte');
    expect(enFallbackItems.first.brand, 'Oatside');
    expect(enFallbackItems.first.calories, 150.0);
  });

  test('isAllowedOpenFoodFactsUri enforces HTTPS, host allowlist, port 443, and empty userInfo', () {
    expect(
      off_io.isAllowedOpenFoodFactsUri(
        Uri.parse('https://search.openfoodfacts.org/search?q=latte'),
      ),
      isTrue,
    );
    expect(
      off_io.isAllowedOpenFoodFactsUri(
        Uri.parse('https://world.openfoodfacts.org:443/api/v2/product/12345678.json'),
      ),
      isTrue,
    );
    // Reject HTTP downgrade
    expect(
      off_io.isAllowedOpenFoodFactsUri(
        Uri.parse('http://search.openfoodfacts.org/search?q=latte'),
      ),
      isFalse,
    );
    // Reject non-443 port
    expect(
      off_io.isAllowedOpenFoodFactsUri(
        Uri.parse('https://search.openfoodfacts.org:8443/search?q=latte'),
      ),
      isFalse,
    );
    // Reject embedded userInfo
    expect(
      off_io.isAllowedOpenFoodFactsUri(
        Uri.parse('https://user:pass@search.openfoodfacts.org/search?q=latte'),
      ),
      isFalse,
    );
    // Reject non-allowlisted host (SSRF / redirect escape)
    expect(
      off_io.isAllowedOpenFoodFactsUri(
        Uri.parse('https://evil.example.com/search?q=latte'),
      ),
      isFalse,
    );
  });

  testWidgets(
      'Nutrition Search Foods triggers online Open Food Facts search, logs item, and caches it offline at 360x800',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final mockOff = OpenFoodFactsService(
      fetcher: (uri, {required timeout, required maxBytes, required userAgent}) async {
        return jsonEncode({
          'products': [
            {
              'code': '3017620422003',
              'product_name': 'Nutella B-ready Wafer Bar',
              'brands': 'Ferrero',
              'serving_size': '1 bar (22 g)',
              'serving_quantity': 22,
              'nutriments': {
                'energy-kcal_serving': 115,
                'proteins_serving': 1.6,
                'carbohydrates_serving': 13.4,
                'fat_serving': 5.9,
              },
            },
          ],
        });
      },
    );

    final store = GymStore(
      storage: InMemoryStorage(),
      openFoodFactsService: mockOff,
    );
    await store.init(now: DateTime(2026, 12, 24, 9, 0));

    await tester.pumpWidget(IronIQApp(store: store, showSplash: false));
    await tester.pumpAndSettle();

    // Open Nutrition screen from top navbar
    await tester.tap(find.byKey(const Key('top-nav-nutrition-btn')));
    await tester.pumpAndSettle();

    // Open Search Foods sheet
    await tester.tap(find.byKey(const Key('nutrition-search-food-btn')));
    await tester.pumpAndSettle();

    // Search for a niche branded product
    await tester.enterText(
      find.byKey(const Key('food-search-input')),
      'nutella b-ready',
    );
    await tester.pumpAndSettle();

    // Trigger live online search
    final onlineBtn = find.byKey(const Key('food-search-online-btn'));
    expect(onlineBtn, findsOneWidget);
    await tester.tap(onlineBtn);
    await tester.pumpAndSettle();

    final onlineTile = find.byKey(const Key('food-online-result-off_3017620422003'));
    expect(onlineTile, findsOneWidget);
    expect(find.text('Nutella B-ready Wafer Bar'), findsOneWidget);

    // Select & log -> permanently cached into customFoods
    await tester.tap(onlineTile);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('confirm-log-food-btn')));
    await tester.pumpAndSettle();

    expect(
      store.customFoods.any((f) => f.id == 'off_3017620422003'),
      isTrue,
      reason: 'Logged online food must be cached permanently offline',
    );
    expect(tester.takeException(), isNull);
  });
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ironiq_gym_app/app.dart';
import 'package:ironiq_gym_app/data/food_catalog.dart';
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

    final nutellaMatches = FoodCatalog.searchFoods('nutella', const []);
    expect(nutellaMatches, isNotEmpty);
    expect(nutellaMatches.first.item.id, 'food_nutella');
    expect(nutellaMatches.first.item.calories, 80);

    final ids = FoodCatalog.builtInFoods.map((f) => f.id).toSet();
    expect(ids.length, FoodCatalog.builtInFoods.length,
        reason: 'All built-in food IDs must be unique');
  });

  test('OpenFoodFactsService.searchFoods builds locked HTTPS URI and parses + deduplicates results',
      () async {
    Uri? capturedUri;
    final mockResponse = jsonEncode({
      'products': [
        {
          'code': '8886008101053',
          'product_name': 'Oatside Barista Blend Oat Milk',
          'brands': 'Oatside',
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
          'brands': 'Oatside',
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
      ],
    });

    final service = OpenFoodFactsService(
      fetcher: (uri, {required timeout, required maxBytes, required userAgent}) async {
        capturedUri = uri;
        expect(uri.scheme, 'https');
        expect(uri.host, 'world.openfoodfacts.org');
        expect(uri.path, '/cgi/search.pl');
        expect(uri.queryParameters['search_terms'], 'oatside');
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

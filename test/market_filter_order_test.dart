import 'helpers/tcg_overrides.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pokepedia_mobile/core/theme/app_theme.dart';
import 'package:pokepedia_mobile/features/market/presentation/market_page.dart';
import 'package:pokepedia_mobile/features/market/repository/market_repository.dart';
import 'package:pokepedia_mobile/features/market/repository/models/market_page.dart';
import 'package:pokepedia_mobile/features/market/usecase/market_notifier.dart';
import 'package:pokepedia_mobile/shared/models/store_model.dart';
import 'package:pokepedia_mobile/core/catalog/tcg_preference.dart';

class _FakeRepo implements MarketRepository {
  @override
  Future<MarketListingsPage> fetchListings({
    required MarketBucket bucket,
    String query = '',
    MarketSort sort = MarketSort.createdDesc,
    MarketFilters filters = const MarketFilters(),
    CatalogScope scope = CatalogScope.all,
    MarketCursor? cursor,
    int limit = 40,
  }) async => const MarketListingsPage.empty();

  @override
  Future<ListingFacets> fetchListingFacets(MarketBucket bucket) async =>
      const ListingFacets(
        categories: [
          FacetItem(value: 'Pokemon', count: 12),
          FacetItem(value: 'Trainer', count: 4),
          FacetItem(value: 'Sealed', count: 2),
        ],
        rarities: [FacetItem(value: 'SAR', count: 3)],
        cities: [
          FacetItem(value: 'Jakarta', count: 5),
          FacetItem(value: 'Bandung', count: 2),
        ],
      );

  @override
  Future<List<StoreModel>> fetchStores({
    String query = '',
    CatalogScope scope = CatalogScope.all,
  }) async => const [];

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The sheet's order is the order someone works through it: the switch that
/// throws away most of the feed, then what they are hunting, then what it is,
/// then who is selling it.
void main() {
  testWidgets(
    'Market controls show sort, filter, and preference in a single row',
    (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...tcgOverrides(),
            marketRepositoryProvider.overrideWithValue(_FakeRepo()),
          ],
          child: MaterialApp(theme: AppTheme.light, home: const MarketPage()),
        ),
      );
      await tester.pumpAndSettle();

      final sort = tester.getRect(find.text('Terbaru'));
      final filter = tester.getRect(find.text('Filter'));
      final preference = tester.getRect(find.text('Preferensi TCG'));
      expect(sort.left, lessThan(filter.left));
      expect(filter.left, lessThan(preference.left));
      expect(sort.center.dy, closeTo(filter.center.dy, 2));
      expect(filter.center.dy, closeTo(preference.center.dy, 2));
      expect(tester.takeException(), isNull);
    },
  );
}

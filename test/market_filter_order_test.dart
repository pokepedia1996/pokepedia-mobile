import 'helpers/tcg_overrides.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pokepedia_mobile/core/theme/app_theme.dart';
import 'package:pokepedia_mobile/features/market/presentation/market_page.dart';
import 'package:pokepedia_mobile/features/market/repository/market_repository.dart';
import 'package:pokepedia_mobile/features/market/repository/models/market_page.dart';
import 'package:pokepedia_mobile/features/market/usecase/market_notifier.dart';
import 'package:pokepedia_mobile/shared/models/store_model.dart';
import 'package:pokepedia_mobile/shared/widgets/tcg_scope_button.dart';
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
    'Market controls: sort on the left, Filter and TCG on the right',
    (tester) async {
      // Wider than a phone: the test font draws every letter as a full
      // square, so at 390 the chips alone fill the row. The room left over
      // here is what a phone has, and where it goes is what's checked.
      tester.view.physicalSize = const Size(600 * 3, 1400 * 3);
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

      final sort = tester.getRect(
        find.byKey(const ValueKey('market-sort-button')),
      );
      final filter = tester.getRect(
        find.byKey(const ValueKey('market-filter-button')),
      );
      final tcg = tester.getRect(find.byType(TcgScopeButton));
      expect(find.text('Terbaru'), findsOneWidget);
      // Whole, not ellipsized into half the free space.
      final label = tester.renderObject<RenderParagraph>(find.text('Terbaru'));
      expect(label.didExceedMaxLines, isFalse);
      expect(find.text('TCG'), findsOneWidget);

      // One row.
      expect(sort.center.dy, closeTo(filter.center.dy, 2));
      expect(filter.center.dy, closeTo(tcg.center.dy, 2));
      // Sort hugs the left edge; Filter then TCG hug the right one.
      expect(sort.left, closeTo(16, 1));
      expect(tcg.right, closeTo(600 - 16, 1));
      expect(tcg.left - filter.right, closeTo(8, 1));
      // The space between is the gap the mockup leaves.
      expect(filter.left - sort.right, greaterThan(40));
      expect(tester.takeException(), isNull);
    },
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pokepedia_mobile/core/providers/auth_provider.dart';
import 'package:pokepedia_mobile/core/theme/app_theme.dart';
import 'package:pokepedia_mobile/features/expansions/usecase/expansions_notifier.dart';
import 'package:pokepedia_mobile/features/market/presentation/bid_listing_page.dart';
import 'package:pokepedia_mobile/features/market/presentation/store_card_listing_page.dart';
import 'package:pokepedia_mobile/features/market/repository/market_repository.dart';
import 'package:pokepedia_mobile/features/market/usecase/market_notifier.dart';
import 'package:pokepedia_mobile/shared/models/listing_model.dart';
import 'package:pokepedia_mobile/shared/models/store_model.dart';

/// Market → a card → "Gagal memuat listing" → "Coba lagi" did nothing: the
/// page's read waits on the store and the card, which are kept for the
/// session failures and all, so re-running it alone failed again at once.
class _FlakyMarket implements MarketRepository {
  int storeReads = 0;
  int bidReads = 0;

  /// Reads fail until the test brings the connection back.
  bool offline = true;

  /// Fails while [offline], as on a dropped connection; after, finds
  /// nothing, which the page shows as its own state.
  @override
  Future<StoreModel?> fetchStore(String handle) async {
    storeReads++;
    if (offline) throw Exception('offline');
    return null;
  }

  @override
  Future<ListingModel?> fetchBidListing(String slug) async {
    bidReads++;
    if (offline) throw Exception('offline');
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

class _SignedOut extends AuthNotifier {
  @override
  Future<AppUser?> build() async => null;
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late _FlakyMarket market;

  Future<void> pump(WidgetTester tester, Widget page) async {
    market = _FlakyMarket();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          marketRepositoryProvider.overrideWithValue(market),
          cardDetailProvider.overrideWith((ref, id) async => null),
          authProvider.overrideWith(_SignedOut.new),
        ],
        child: MaterialApp(theme: AppTheme.light, home: page),
      ),
    );
    await _frames(tester);
  }

  testWidgets('a WTS card: Coba lagi reads the store again', (tester) async {
    await pump(
      tester,
      const StoreCardListingPage(storeSlug: 'toko-ash', cardId: 42),
    );
    expect(find.text('Gagal memuat listing'), findsOneWidget);
    final readsWhileOffline = market.storeReads;

    market.offline = false;
    await tester.tap(find.byKey(const ValueKey('store-card-retry')));
    await _frames(tester);

    expect(market.storeReads, readsWhileOffline + 1);
    expect(find.text('Gagal memuat listing'), findsNothing);
    expect(find.text('Listing tidak lagi tersedia'), findsOneWidget);
  });

  testWidgets('a WTB card: Coba lagi reads the bid again', (tester) async {
    await pump(tester, const BidListingPage(slug: 'bid-1'));
    expect(find.text('Gagal memuat bid'), findsOneWidget);
    final readsWhileOffline = market.bidReads;

    market.offline = false;
    await tester.tap(find.byKey(const ValueKey('bid-listing-retry')));
    await _frames(tester);

    expect(market.bidReads, readsWhileOffline + 1);
    expect(find.text('Gagal memuat bid'), findsNothing);
  });
}

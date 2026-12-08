import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/catalog/tcg_preference.dart';
import '../../../core/providers/catalog_language_provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../../shared/models/card_model.dart';
import '../../../shared/models/listing_model.dart';
import '../../../shared/models/store_model.dart';
import '../../expansions/usecase/expansions_notifier.dart';
import '../repository/market_repository.dart';
import '../repository/models/card_custom_listing.dart';
import '../repository/models/custom_listing_detail.dart';
import '../repository/models/listing_facets.dart';
import '../repository/models/market_page.dart';
import '../repository/models/store_feedback.dart';
import 'market_filters.dart';

export '../repository/market_repository.dart' show MarketBucket;
export '../repository/models/listing_facets.dart';
export 'market_filters.dart';

final marketRepositoryProvider = Provider(
  (ref) => MarketRepository(ref.read(supabaseClientProvider)),
);

final bucketProvider = StateProvider<MarketBucket>((ref) => MarketBucket.all);
final marketQueryProvider = StateProvider<String>((ref) => '');

/// Set when a new user lands on Market from onboarding's "Tawar kartu
/// incaran": Market opens on Buying, where the bids are, with a short note
/// on what a WTB is. Closing the note clears it.
final marketWtbTipProvider = StateProvider<bool>((ref) => false);
final marketSortProvider = StateProvider<MarketSort>(
  (ref) => MarketSort.createdDesc,
);
final marketFiltersProvider = StateProvider<MarketFilters>(
  (ref) => const MarketFilters(),
);

/// The filters as sent: only the sections of games the TCG preference
/// shows. A section left behind by a game dropped from the preference would
/// otherwise keep narrowing a feed with none of its cards in it — web's
/// `pickGroups`.
MarketFilters scopedMarketFilters(Ref ref, MarketFilters filters) =>
    filters.onlyGames(ref.read(tcgPreferenceProvider).games);

/// Kept per tab and TCG scope. The filter button invalidates it, so opening
/// the sheet shows the last counts while the newer ones are read.
final marketFacetSnapshotsProvider =
    FutureProvider.family<MarketFacets, ({String? side, CatalogScope scope})>(
      (ref, key) => ref
          .read(marketRepositoryProvider)
          .fetchFacetSnapshots(
            side: key.side,
            scope: key.scope,
            catalogs: ref.read(tcgPreferenceProvider).catalogs,
          ),
    );

/// The counts behind the market's filter sheet for the current tab and TCG
/// preference, kept per pair so switching back shows them at once.
final marketFacetsProvider = Provider.autoDispose<AsyncValue<MarketFacets>>((
  ref,
) {
  final bucket = ref.watch(bucketProvider);
  final scope = ref.watch(catalogScopeProvider);
  if (scope == null) return const AsyncLoading();
  return ref.watch(
    marketFacetSnapshotsProvider((
      side: switch (bucket) {
        MarketBucket.listing => 'ask',
        MarketBucket.buylist => 'bid',
        MarketBucket.all || MarketBucket.toko => null,
      },
      scope: scope,
    )),
  );
});

/// The marketplace feed and how far through it we are.
class MarketListingsState {
  const MarketListingsState({
    this.listings = const [],
    this.loading = true,
    this.loadingMore = false,
    this.hasNext = false,
    this.error = false,
    this.cursor,
  });

  final List<ListingModel> listings;

  /// The first page is in flight — the grid shows a loader in place of
  /// everything. [loadingMore] is the later pages, which append under rows
  /// the user is already reading.
  final bool loading;
  final bool loadingMore;
  final bool hasNext;
  final bool error;
  final MarketCursor? cursor;

  MarketListingsState copyWith({
    List<ListingModel>? listings,
    bool? loading,
    bool? loadingMore,
    bool? hasNext,
    bool? error,
    MarketCursor? cursor,
  }) {
    return MarketListingsState(
      listings: listings ?? this.listings,
      loading: loading ?? this.loading,
      loadingMore: loadingMore ?? this.loadingMore,
      hasNext: hasNext ?? this.hasNext,
      error: error ?? this.error,
      cursor: cursor ?? this.cursor,
    );
  }
}

/// What makes one feed a different feed from another.
typedef _FeedKey = ({
  String? viewer,
  String query,
  MarketSort sort,
  MarketFilters filters,
  CatalogScope scope,
});

/// The marketplace feed, paged.
///
/// It used to be a `FutureProvider` fetching a single hardcoded page of 40
/// with `p_offset: 0`, and nothing could reach row 41. Rebuilt on every
/// sort/filter/query change, because each of those is a different feed and
/// the cursor from the old one means nothing in the new.
///
/// One per tab. It used to follow [bucketProvider], which only changes once
/// a swipe settles — so all three tabs drew the one feed, and the tab being
/// swiped into showed the old tab's cards until it landed, then swapped
/// them out. Keyed by bucket, each tab draws its own rows (or its own
/// loader) throughout the swipe, and still has them on the way back.
class MarketListingsNotifier
    extends FamilyNotifier<MarketListingsState, MarketBucket> {
  /// Bumped by every first-page load, so a page that answers after a newer
  /// one started — a refresh racing a scroll, say — is dropped.
  int _generation = 0;

  /// First pages already read this session, so going back to a TCG, sort or
  /// filter shows its rows at once instead of a loader.
  final _cache = <_FeedKey, ({MarketListingsState state, DateTime at})>{};
  static const _cacheSize = 20;

  /// How old a cached page may be before it is re-read under its own rows —
  /// web's `staleTime`.
  static const _staleAfter = Duration(seconds: 15);

  String? _viewer;

  _FeedKey _key(String query, MarketSort sort, MarketFilters filters) => (
    viewer: _viewer,
    query: query.trim(),
    sort: sort,
    filters: scopedMarketFilters(ref, filters),
    scope: _scope,
  );

  @override
  MarketListingsState build(MarketBucket bucket) {
    // Watched, so changing any of them tears this notifier down and rebuilds
    // it — which is exactly the reset the old provider got for free.
    final query = ref.watch(marketQueryProvider);
    final sort = ref.watch(marketSortProvider);
    final filters = ref.watch(marketFiltersProvider);
    // The TCG preference: which catalogs' listings the feed holds. Until the
    // saved choice is read the feed waits, rather than loading every TCG
    // and then reloading with the right ones.
    final scope = ref.watch(catalogScopeProvider);
    _viewer = ref.watch(authProvider.select((a) => a.valueOrNull?.id));
    // Anything still in flight belongs to the feed being left.
    _generation++;
    if (scope == null) return const MarketListingsState();
    _scope = scope;

    final cached = _cache[_key(query, sort, filters)];
    if (cached == null || DateTime.now().difference(cached.at) > _staleAfter) {
      Future.microtask(
        () => _load(bucket: bucket, query: query, sort: sort, filters: filters),
      );
    }
    return cached?.state ?? const MarketListingsState();
  }

  CatalogScope _scope = CatalogScope.all;

  Future<void> _load({
    required MarketBucket bucket,
    required String query,
    required MarketSort sort,
    required MarketFilters filters,
  }) async {
    final generation = ++_generation;
    final key = _key(query, sort, filters);
    try {
      final page = await ref
          .read(marketRepositoryProvider)
          .fetchListings(
            bucket: bucket,
            query: query,
            sort: sort,
            filters: scopedMarketFilters(ref, filters),
            scope: _scope,
          );
      if (generation != _generation) return;
      state = MarketListingsState(
        listings: page.listings,
        loading: false,
        hasNext: page.hasNext,
        cursor: page.cursor,
      );
      _cache.remove(key);
      _cache[key] = (state: state, at: DateTime.now());
      if (_cache.length > _cacheSize) _cache.remove(_cache.keys.first);
    } catch (_) {
      if (generation != _generation) return;
      // A failed refresh leaves the rows already on screen; only a feed
      // with nothing to show falls to the error state.
      if (state.listings.isNotEmpty) return;
      state = const MarketListingsState(loading: false, error: true);
    }
  }

  /// Appends the next page. Safe to call on every scroll frame — it returns
  /// immediately unless there is another page and nothing already in flight.
  Future<void> loadMore() async {
    final cursor = state.cursor;
    if (state.loading || state.loadingMore || !state.hasNext) return;
    if (cursor == null) return;

    final generation = _generation;
    state = state.copyWith(loadingMore: true);
    try {
      final page = await ref
          .read(marketRepositoryProvider)
          .fetchListings(
            bucket: arg,
            query: ref.read(marketQueryProvider),
            sort: ref.read(marketSortProvider),
            filters: scopedMarketFilters(ref, ref.read(marketFiltersProvider)),
            scope: _scope,
            cursor: cursor,
          );
      if (generation != _generation) return;
      state = state.copyWith(
        listings: [...state.listings, ...page.listings],
        loadingMore: false,
        hasNext: page.hasNext,
        // Held from the last *returned* row, so a page emptied by the
        // own-listings filter still advances instead of asking for the same
        // rows forever.
        cursor: page.cursor ?? cursor,
      );
    } catch (_) {
      if (generation != _generation) return;
      // The rows already on screen stay; only the next page is lost, and
      // scrolling again retries.
      state = state.copyWith(loadingMore: false);
    }
  }

  /// What the error state's "Coba lagi" calls.
  void retry() => ref.invalidateSelf();

  /// Pull-to-refresh: re-reads the first page under the rows already on
  /// screen instead of dropping back to the loader, and completes once it
  /// lands so the indicator spins for as long as the fetch does.
  Future<void> refresh() {
    if (ref.read(catalogScopeProvider) == null) {
      return Future.value();
    }
    // A page still appending would land on the fresh feed's rows.
    state = state.copyWith(loadingMore: false);
    return _load(
      bucket: arg,
      query: ref.read(marketQueryProvider),
      sort: ref.read(marketSortProvider),
      filters: ref.read(marketFiltersProvider),
    );
  }
}

final marketListingsProvider =
    NotifierProvider.family<
      MarketListingsNotifier,
      MarketListingsState,
      MarketBucket
    >(MarketListingsNotifier.new);

/// The Toko tab: stores selling something in the TCG preference.
final marketStoresProvider = FutureProvider<List<StoreModel>>((ref) async {
  final query = ref.watch(marketQueryProvider);
  final scope = await watchCatalogScope(ref);
  return ref
      .read(marketRepositoryProvider)
      .fetchStores(query: query, scope: scope);
});

/// The custom listings a card is tagged on, for its page. Empty on any
/// failure: the section is an extra, and its absence says nothing wrong.
final cardCustomListingsProvider =
    FutureProvider.family<List<CardCustomListing>, int>((ref, cardId) async {
      try {
        return await ref
            .read(marketRepositoryProvider)
            .fetchCardCustomListings(cardId);
      } catch (_) {
        return const [];
      }
    });

final storeDetailProvider = FutureProvider.family<StoreModel?, String>((
  ref,
  handle,
) {
  return ref.read(marketRepositoryProvider).fetchStore(handle);
});

/// Depends on [storeDetailProvider]'s already-resolved `userId` instead of
/// re-resolving the slug, so viewing a store only pays for the profile RPC
/// once.
final storeListingsProvider = FutureProvider.family<List<ListingModel>, String>(
  (ref, handle) async {
    final store = await ref.watch(storeDetailProvider(handle).future);
    if (store?.userId == null) return const [];
    return ref
        .read(marketRepositoryProvider)
        .fetchStoreListingsByUserId(store!.userId!);
  },
);

/// Which of a user's feedback to read: theirs by `user_id` (what both
/// feedback RPCs take), narrowed to one side of the order or null for both.
typedef StoreFeedbackQuery = ({String userId, FeedbackRole? role});

/// A seller's feedback summary and their reviews.
final storeFeedbackSummaryProvider =
    FutureProvider.family<StoreFeedbackSummary, StoreFeedbackQuery>((
      ref,
      query,
    ) {
      return ref
          .read(marketRepositoryProvider)
          .fetchFeedbackSummary(query.userId, role: query.role);
    });

final storeFeedbackProvider =
    FutureProvider.family<List<StoreFeedback>, StoreFeedbackQuery>((
      ref,
      query,
    ) {
      return ref
          .read(marketRepositoryProvider)
          .fetchFeedback(query.userId, role: query.role);
    });

/// Everything the per-seller "product" page needs for one (store, card)
/// pair — composed from three parallel-ish lookups (store profile, card,
/// this seller's listings + reputation) so the page itself only deals with
/// one `AsyncValue`.
typedef StoreCardListingData = ({
  StoreModel store,

  /// The card itself, so the page can still show it once every copy is gone.
  CardModel card,
  List<ListingModel> listings,
  int otherSellersCount,
  double? positivePct,
  int feedbackScore,
});

/// Everything the WTB detail page needs for one bid: the bid itself, the
/// full card behind it, and the buyer's standing.
typedef BidListingData = ({
  ListingModel listing,
  CardModel card,
  double? positivePct,
  int feedbackScore,
});

/// One WTB bid, by listing slug — backs the page a bid tap opens.
///
/// The card comes from [cardDetailProvider] rather than from the bid row:
/// the listing carries only enough of a card to draw a tile, and this page
/// shows the card's own detail sections underneath.
///
/// Re-reads when the session changes. Both SELECT policies on `listings`
/// require `auth.uid()`, so a guest's fetch comes back empty no matter which
/// bid it is — and the page turns that into a sign-in prompt. Without this
/// watch the empty result would stay cached, and signing in from that prompt
/// would land back on it.
final bidListingProvider = FutureProvider.family<BidListingData?, String>((
  ref,
  slug,
) async {
  ref.watch(authProvider);
  final repo = ref.read(marketRepositoryProvider);
  final listing = await repo.fetchBidListing(slug);
  if (listing == null) return null;

  final card = await ref.watch(cardDetailProvider(listing.card.id).future);
  if (card == null) return null;

  final reputation = listing.sellerId.isEmpty
      ? (positivePct: null, feedbackScore: 0)
      : await repo.fetchReputation(listing.sellerId);

  return (
    listing: listing,
    card: card,
    positivePct: reputation.positivePct,
    feedbackScore: reputation.feedbackScore,
  );
});

/// A custom listing, the store it is sold by and the listing as the cart and
/// offer code take it.
typedef CustomListingData = ({
  CustomListingDetail detail,
  StoreModel store,
  ListingModel listing,
});

/// One custom listing by slug — backs the page a custom tile opens (mirrors
/// `app/market/[slug]/listing/[listingSlug]/page.tsx`).
///
/// Null when the listing isn't there for this viewer, or isn't sold by the
/// store the link names — web answers both with a 404 as well.
///
/// Re-reads when the session changes: the owner sees their own draft, and
/// the RPC hides a seller from anyone on either side of a block.
final customListingProvider =
    FutureProvider.family<
      CustomListingData?,
      ({String storeSlug, String slug})
    >((ref, key) async {
      ref.watch(authProvider.select((auth) => auth.valueOrNull?.id));
      final detail = await ref
          .read(marketRepositoryProvider)
          .fetchCustomListing(key.slug);
      if (detail == null) return null;

      final store = await ref.watch(storeDetailProvider(key.storeSlug).future);
      if (store == null || store.userId != detail.sellerId) return null;

      return (detail: detail, store: store, listing: detail.toListing(store));
    });

/// One seller's open asks for a single card — backs the compact
/// per-seller "product" page a WTS listing tap opens (mirrors
/// `app/market/[slug]/card/[cardId]/page.tsx`).
final storeCardListingsProvider =
    FutureProvider.family<
      StoreCardListingData?,
      ({String storeSlug, int cardId})
    >((ref, key) async {
      final store = await ref.watch(storeDetailProvider(key.storeSlug).future);
      final card = await ref.watch(cardDetailProvider(key.cardId).future);
      if (store == null || card == null) return null;
      final repo = ref.read(marketRepositoryProvider);
      final listingsResult = await repo.fetchCardListingsForSeller(
        cardId: key.cardId,
        card: card,
        store: store,
      );
      // The store fetch already carries the seller's reputation.
      return (
        store: store,
        card: card,
        listings: listingsResult.listings,
        otherSellersCount: listingsResult.otherSellersCount,
        positivePct: store.positivePct,
        feedbackScore: store.feedbackScore ?? 0,
      );
    });

/// What a storefront's listing grid is showing: whose, which side, and how
/// it is narrowed and ordered. Every field goes to the server.
typedef StoreFeedKey = ({
  CatalogScope scope,
  String sellerUserId,
  String side,
  String search,
  MarketFilters filters,
  String sort,
});

class StoreFeedState {
  const StoreFeedState({
    this.listings = const [],
    this.hasNext = false,
    this.loading = true,
    this.loadingMore = false,
    this.failed = false,
  });

  final List<ListingModel> listings;
  final bool hasNext;
  final bool loading;
  final bool loadingMore;
  final bool failed;
}

/// A storefront's listings, paged from the server as the grid scrolls.
///
/// Search, condition and sort all re-query rather than narrowing a fetched
/// page: a shop's catalogue runs to thousands, and matching only what had
/// been loaded is how a card the shop plainly stocks came back "Tidak ada
/// kartu yang cocok".
class StoreFeedNotifier
    extends AutoDisposeFamilyNotifier<StoreFeedState, StoreFeedKey> {
  /// A page that answers after its key has been replaced is dropped.
  int _generation = 0;

  /// A storefront shows the whole shop, every TCG's listings, whatever the
  /// TCG preference narrows the market to: "Cari dari 344 listing" over a
  /// grid of one Marvel pack read as a shop with nothing else in it.
  @override
  StoreFeedState build(StoreFeedKey key) {
    Future.microtask(_loadFirst);
    return const StoreFeedState();
  }

  Future<void> _loadFirst() async {
    final generation = ++_generation;
    try {
      final page = await _fetch(offset: 0);
      if (generation != _generation) return;
      state = StoreFeedState(
        listings: page,
        hasNext: page.length >= MarketRepository.storeListingsPageSize,
        loading: false,
      );
    } catch (_) {
      if (generation != _generation) return;
      state = const StoreFeedState(loading: false, failed: true);
    }
  }

  Future<void> loadMore() async {
    if (state.loading || state.loadingMore || !state.hasNext) return;
    final generation = _generation;
    state = StoreFeedState(
      listings: state.listings,
      hasNext: true,
      loading: false,
      loadingMore: true,
    );
    try {
      final page = await _fetch(offset: state.listings.length);
      if (generation != _generation) return;
      state = StoreFeedState(
        listings: [...state.listings, ...page],
        hasNext: page.length >= MarketRepository.storeListingsPageSize,
        loading: false,
      );
    } catch (_) {
      if (generation != _generation) return;
      // Keeps what is on screen; the next scroll to the end tries again.
      state = StoreFeedState(
        listings: state.listings,
        hasNext: true,
        loading: false,
      );
    }
  }

  Future<void> retry() async {
    state = const StoreFeedState();
    await _loadFirst();
  }

  Future<List<ListingModel>> _fetch({required int offset}) => ref
      .read(marketRepositoryProvider)
      .fetchStoreListingsPage(
        sellerUserId: arg.sellerUserId,
        side: arg.side,
        search: arg.search,
        filters: arg.filters,
        scope: arg.scope,
        sort: arg.sort,
        offset: offset,
      );
}

final storeFeedProvider =
    AutoDisposeNotifierProviderFamily<
      StoreFeedNotifier,
      StoreFeedState,
      StoreFeedKey
    >(StoreFeedNotifier.new);

/// What a storefront's listings on one side hold, for its filter sheet —
/// the store's own counts, not the whole market's, per game as on the
/// market. Every TCG's, as the storefront's grid is.
final storeFacetsProvider = FutureProvider.autoDispose
    .family<
      MarketFacets,
      ({
        String sellerUserId,
        String side,
        MarketFilters filters,
        String search,
        CatalogScope scope,
      })
    >((ref, key) async {
      final catalogs = await ref.watch(catalogLanguagesProvider.future);
      return ref
          .read(marketRepositoryProvider)
          .fetchMarketFacets(
            side: key.side,
            scope: key.scope,
            sellerUserId: key.sellerUserId,
            filters: key.filters,
            search: key.search,
            catalogs: catalogs,
          );
    });

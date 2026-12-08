import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/catalog/catalog_filter_repository.dart';
import '../../../core/catalog/tcg_preference.dart';
import '../../../core/network/pokepedia_api.dart';
import '../../../shared/models/card_model.dart';
import '../../../shared/models/listing_model.dart';
import '../../../shared/models/store_model.dart';
import '../../expansions/repository/models/store_identity.dart';
import '../../seller/repository/models/my_reliability.dart';
import '../usecase/market_filters.dart';
import 'models/card_custom_listing.dart';
import 'models/custom_listing_detail.dart';
import 'models/listing_facets.dart';
import 'models/market_page.dart';
import 'models/store_feedback.dart';

enum MarketBucket { all, listing, buylist, toko }

/// Data access for the Market feature, backed by Supabase. Mirrors
/// `loadMarketplaceListingsPage` (`get_recent_marketplace_listings` RPC)
/// and `loadStoreDirectoryPage` (`search_stores` RPC) on the web. Only GET
/// reads are covered here — buy/offer/checkout flows are a separate pass.
class MarketRepository {
  MarketRepository(this._client);

  final SupabaseClient _client;

  /// The open custom listings that tag [cardId] — web's
  /// `CardCustomListings` on a card's page (`get_card_custom_listings`,
  /// granted to `anon` too, so it reads signed out).
  Future<List<CardCustomListing>> fetchCardCustomListings(int cardId) async {
    final rows =
        await _client.rpc(
              'get_card_custom_listings',
              params: {'p_card_id': cardId, 'p_limit': 20},
            )
            as List;
    return [
      for (final row in rows.whereType<Map<String, dynamic>>())
        CardCustomListing.fromRow(row),
    ];
  }

  /// One custom listing with the cards tagged on it, or null when there is
  /// none the viewer may see: `get_custom_listing` answers only for an open
  /// listing, or for its owner at any status.
  Future<CustomListingDetail?> fetchCustomListing(String slug) async {
    try {
      final row = await _client.rpc(
        'get_custom_listing',
        params: {'p_slug': slug},
      );
      return row is Map<String, dynamic>
          ? CustomListingDetail.fromJson(row)
          : null;
    } on PostgrestException catch (e) {
      // A link whose slug is not a uuid: there is no such listing.
      if (e.code == '22P02') return null;
      rethrow;
    }
  }

  /// One page of the marketplace feed.
  ///
  /// `p_window_hours: 0` disables the RPC's default "last 24h only" window —
  /// without it the marketplace would look nearly empty most of the time.
  /// Matches `app/market/page.tsx`'s own explicit override.
  ///
  /// [cursor] continues from the last row of the previous page. Keyset
  /// rather than `p_offset`: the RPC's own note calls OFFSET the legacy mode,
  /// and a feed people scroll while listings are being created would
  /// otherwise repeat or skip rows as the window shifts under them.
  Future<MarketListingsPage> fetchListings({
    required MarketBucket bucket,
    String query = '',
    MarketSort sort = MarketSort.createdDesc,
    MarketFilters filters = const MarketFilters(),
    CatalogScope scope = CatalogScope.all,
    MarketCursor? cursor,
    int limit = 40,
  }) async {
    final rows = await _listingRows(
      cursorBatch: true,
      {
        'p_side': _sideOf(bucket),
        'p_search': query.trim().isEmpty ? null : query.trim(),
        'p_window_hours': 0,
        'p_include_custom': true,
        // One more than shown: its presence is what says there is another
        // page, as v3 counts no totals.
        'p_limit': limit + 1,
        'p_offset': 0,
        'p_sort': sort.raw,
        if (cursor != null) ...{
          'p_cursor_id': cursor.id,
          'p_cursor_created_at': cursor.createdAt.toUtc().toIso8601String(),
          // The price modes have no "null cursor" escape in the RPC: a
          // partial cursor fails closed and returns nothing, so it is always
          // sent alongside the other two.
          'p_cursor_price': cursor.price,
        },
      },
      filters,
      scope,
    );
    // Your own listings stay in: the market is where you check how yours
    // sit against everyone else's, and a tile of your own opens with
    // "Kelola listing" rather than a buy button.
    final parsed = rows
        .take(limit)
        .map((r) => ListingModel.fromMarketplaceRow(r as Map<String, dynamic>))
        .toList();

    final last = parsed.isEmpty ? null : parsed.last;
    return MarketListingsPage(
      listings: parsed,
      hasNext: rows.length > limit,
      cursor: last == null
          ? null
          : MarketCursor(
              id: last.id,
              createdAt: last.createdAt,
              price: last.price,
            ),
    );
  }

  static String? _sideOf(MarketBucket bucket) => switch (bucket) {
    MarketBucket.listing => 'ask',
    MarketBucket.buylist => 'bid',
    // Both sides at once: the RPC reads a null side as "don't filter".
    MarketBucket.all || MarketBucket.toko => null,
  };

  /// Set once the server has said it has no such read, so every later call
  /// goes straight to the one it does have.
  static bool _v3Missing = false;
  static bool _v2Missing = false;
  static bool _facetsV2Missing = false;
  static bool _snapshotsMissing = false;

  /// One page of listings under per-game filters and the TCG scope.
  ///
  /// [cursorBatch] asks `get_recent_marketplace_listings_v3` first: the
  /// market feed's read, which skips counting totals. A storefront pages by
  /// offset and stays on `_v2`, as on web. Either falls back to the read it
  /// replaces on a server without it.
  Future<List> _listingRows(
    Map<String, dynamic> base,
    MarketFilters filters,
    CatalogScope scope, {
    bool cursorBatch = false,
  }) async {
    Future<List> call(String name, Map<String, dynamic> extra) async =>
        await _client.rpc(name, params: {...base, ...extra}) as List;

    if (cursorBatch && !_v3Missing) {
      try {
        return await call(
          'get_recent_marketplace_listings_v3',
          filters.rpcParams(scope),
        );
      } catch (e) {
        if (!isMissingRpc(e)) rethrow;
        _v3Missing = true;
      }
    }
    if (!_v2Missing) {
      try {
        return await call(
          'get_recent_marketplace_listings_v2',
          filters.rpcParams(scope),
        );
      } catch (e) {
        if (!isMissingRpc(e)) rethrow;
        _v2Missing = true;
      }
    }
    return call(
      'get_recent_marketplace_listings',
      filters.legacyRpcParams(scope),
    );
  }

  /// The market filter sheet's counts, from the snapshots a cron keeps —
  /// web's `read_market_facet_snapshots`. Approximate: they follow the TCG
  /// scope and the side only, none of the other filters.
  Future<MarketFacets> fetchFacetSnapshots({
    String? side,
    CatalogScope scope = CatalogScope.all,
    required List<CardLanguage> catalogs,
  }) async {
    if (!_snapshotsMissing) {
      try {
        final rows = await _client.rpc(
          'read_market_facet_snapshots',
          params: {'p_catalogs': scope.codes, 'p_side': side ?? 'all'},
        );
        return MarketFacets.fromSnapshots(rows as List);
      } catch (e) {
        if (!isMissingRpc(e)) rethrow;
        _snapshotsMissing = true;
      }
    }
    return fetchMarketFacets(side: side, scope: scope, catalogs: catalogs);
  }

  /// A storefront's filter counts — web's `loadListingFacets`: one read for
  /// the counts every game shares (conditions, cities), and one per game in
  /// [scope] for its rarities and card types, each counted over that game's
  /// catalogs only.
  ///
  /// Counted under the filters in force, as web does, so a rarity the other
  /// choices leave nothing of shows no count rather than a misleading one.
  /// On a server without `get_market_filter_facets_v2` it reads the old
  /// all-in-one counts, which were Pokémon's.
  Future<MarketFacets> fetchMarketFacets({
    String? side,
    String? sellerUserId,
    MarketFilters filters = const MarketFilters(),
    String search = '',
    CatalogScope scope = CatalogScope.all,
    required List<CardLanguage> catalogs,
  }) async {
    if (!_facetsV2Missing) {
      try {
        return await _marketFacetsV2(
          side: side,
          sellerUserId: sellerUserId,
          filters: filters,
          search: search,
          scope: scope,
          catalogs: catalogs,
        );
      } catch (e) {
        if (!isMissingRpc(e)) rethrow;
        _facetsV2Missing = true;
      }
    }
    final legacy = sellerUserId == null
        ? await fetchListingFacetsForSide(side)
        : await fetchSellerListingFacets(
            sellerUserId: sellerUserId,
            side: side ?? 'ask',
          );
    return MarketFacets(
      general: legacy,
      byGame: {CardLanguage.pokemonGame: legacy},
    );
  }

  Future<MarketFacets> _marketFacetsV2({
    required String? side,
    required String? sellerUserId,
    required MarketFilters filters,
    required String search,
    required CatalogScope scope,
    required List<CardLanguage> catalogs,
  }) async {
    final query = filters.facetQuery(search: search);
    Future<ListingFacets> call(
      String? game,
      List<String> languages,
      List<String> keys,
    ) async {
      final json = await _client.rpc(
        'get_market_filter_facets_v2',
        params: {
          'p_game_code': game,
          'p_side': side,
          'p_seller_user_id': sellerUserId,
          'p_query': {
            ...query,
            'languages': [...languages]..sort(),
          },
          'p_facet_keys': keys,
        },
      );
      if (json is! Map) return ListingFacets.empty;
      return ListingFacets.fromJson(json.cast<String, dynamic>());
    }

    final inScope = [
      for (final catalog in catalogs)
        if (scope.includes(catalog.raw)) catalog,
    ];
    final games = {for (final c in inScope) c.game}.toList();
    final results = await Future.wait([
      call(null, scope.codes ?? const [], const ['conditions', 'cities']),
      for (final game in games)
        call(
          game,
          [
            for (final c in inScope)
              if (c.game == game) c.raw,
          ],
          const ['rarities', 'categories', 'trainerSubtypes'],
        ),
    ]);
    return MarketFacets(
      general: results.first,
      byGame: {for (final (i, game) in games.indexed) game: results[i + 1]},
      multiGame: true,
    );
  }

  /// `get_marketplace_listing_facets`: the whole market's counts for one
  /// side, from before the TCGs were counted apart.
  Future<ListingFacets> fetchListingFacetsForSide(String? side) async {
    final json = await _client.rpc(
      'get_marketplace_listing_facets',
      params: {'p_side': side},
    );
    if (json is! Map) return ListingFacets.empty;
    return ListingFacets.fromJson(json.cast<String, dynamic>());
  }

  /// Kept for the callers that count a whole tab.
  Future<ListingFacets> fetchListingFacets(MarketBucket bucket) =>
      fetchListingFacetsForSide(_sideOf(bucket));

  Future<List<StoreModel>> fetchStores({
    String query = '',
    CatalogScope scope = CatalogScope.all,
  }) async {
    final rows = await searchStoreRows(_client, {
      'p_search': query.trim().isEmpty ? null : query.trim(),
      'p_offset': 0,
      'p_limit': 40,
      // Most recently listed toko first, ahead of the top-rated/verified
      // pinning the other sorts keep.
      'p_sort': 'recent_activity',
    }, scope);
    return rows
        .map((r) => StoreModel.fromDirectoryRow(r as Map<String, dynamic>))
        .toList();
  }

  /// A storefront by its handle, which may be either a store slug or a
  /// username.
  ///
  /// Web has two routes and so knows which it holds — `/market/[slug]` calls
  /// `get_seller_storefront_by_slug`, `/usr/[username]` calls
  /// `get_seller_storefront_by_username`. The app has one route reached from
  /// both kinds of link (the market list and a listing card carry slugs; the
  /// account page, a user profile and the seller dashboard carry usernames),
  /// so it tries the slug and falls back to the username — the same thing
  /// web's `market/[slug]/card/[cardId]` page does.
  Future<StoreModel?> fetchStore(String handle) async {
    var rows =
        await _client.rpc(
              'get_seller_storefront_by_slug',
              params: {'p_slug': handle},
            )
            as List;
    if (rows.isEmpty) {
      rows =
          await _client.rpc(
                'get_seller_storefront_by_username',
                params: {'p_username': handle},
              )
              as List;
    }
    if (rows.isEmpty) return null;
    final row = rows.first as Map<String, dynamic>;
    final sellerId = row['user_id'] as String?;
    if (sellerId == null) {
      return StoreModel.fromDetailRow(row, activeListingCount: 0);
    }
    // The header's figures, side by side: the listing count, the feedback
    // rate and the shipping record — web's storefront page reads the same
    // three alongside the profile.
    final (activeListingCount, reputation, reliability) = await (
      _storeListingCount(sellerId),
      // Like the reliability read, a missing rate shouldn't cost the page.
      fetchReputation(
        sellerId,
      ).catchError((_) => (positivePct: null, feedbackScore: 0)),
      _publicReliability(sellerId),
    ).wait;
    return StoreModel.fromDetailRow(
      row,
      activeListingCount: activeListingCount,
      positivePct: reputation.positivePct,
      feedbackScore: reputation.feedbackScore,
      completionPct: reliability.completionPct,
      shipHours: reliability.shipHours,
    );
  }

  /// `get_seller_storefront_by_slug` doesn't return a listing count; reuse
  /// the listings RPC's own `total_count` instead of a separate query.
  Future<int> _storeListingCount(String sellerId) async {
    final listingRows =
        await _client.rpc(
              'get_recent_marketplace_listings',
              params: {
                'p_seller_user_id': sellerId,
                'p_window_hours': 0,
                'p_include_custom': true,
                'p_limit': 1,
                'p_offset': 0,
              },
            )
            as List;
    if (listingRows.isEmpty) return 0;
    return ((listingRows.first as Map<String, dynamic>)['total_count'] as num?)
            ?.toInt() ??
        0;
  }

  /// Ports `fetchSellerReliability` + `describeReliability` for one seller:
  /// the completion rate and median ship time, each held back until there
  /// are enough orders behind it. `seller_reliability_stats` is publicly
  /// readable. A failed read only costs the header two figures, so it
  /// answers nulls rather than failing the storefront.
  Future<({int? completionPct, int? shipHours})> _publicReliability(
    String sellerId,
  ) async {
    const none = (completionPct: null, shipHours: null);
    try {
      final row = await _client
          .from('seller_reliability_stats')
          .select(
            'paid_orders, completed_orders, seller_cancels, disputes_lost, '
            'shipped_orders, median_ship_hours',
          )
          .eq('seller_id', sellerId)
          .maybeSingle();
      if (row == null) return none;
      final w = ReliabilityWindow.fromJson(row);
      return (
        completionPct: w.publicCompletionPct,
        shipHours: w.publicShipHours,
      );
    } catch (_) {
      return none;
    }
  }

  Future<List<ListingModel>> fetchStoreListings(String handle) async {
    final store = await fetchStore(handle);
    if (store?.userId == null) return const [];
    return fetchStoreListingsByUserId(store!.userId!);
  }

  Future<List<ListingModel>> fetchStoreListingsByUserId(
    String sellerUserId,
  ) async {
    final rows =
        await _client.rpc(
              'get_recent_marketplace_listings',
              params: {
                'p_seller_user_id': sellerUserId,
                'p_window_hours': 0,
                'p_include_custom': true,
                'p_limit': 100,
                'p_offset': 0,
              },
            )
            as List;
    return rows
        .map((r) => ListingModel.fromMarketplaceRow(r as Map<String, dynamic>))
        .toList();
  }

  /// One page of a storefront's listings, searched, filtered and sorted by
  /// the server — web's storefront feed.
  ///
  /// [fetchStoreListingsByUserId] takes the 100 newest and leaves the rest to
  /// the client, which was fine for browsing a small shop and wrong for
  /// searching a big one: a store with 2,000 listings answered "spinarak"
  /// from its latest hundred, and said it had none.
  Future<List<ListingModel>> fetchStoreListingsPage({
    required String sellerUserId,
    required String side,
    String? search,
    MarketFilters filters = const MarketFilters(),
    CatalogScope scope = CatalogScope.all,
    String sort = 'created_desc',
    int offset = 0,
    int limit = storeListingsPageSize,
  }) async {
    final trimmed = search?.trim() ?? '';
    final rows = await _listingRows(
      {
        'p_seller_user_id': sellerUserId,
        'p_side': side,
        'p_search': trimmed.isEmpty ? null : trimmed,
        'p_sort': sort,
        'p_window_hours': 0,
        'p_include_custom': true,
        'p_limit': limit,
        'p_offset': offset,
      },
      filters,
      scope,
    );
    return rows
        .map((r) => ListingModel.fromMarketplaceRow(r as Map<String, dynamic>))
        .toList();
  }

  /// One screen and a bit: enough that the next page is asked for before
  /// the reader reaches the end, few enough that opening a store fetches
  /// and decodes little more than what is shown.
  static const storeListingsPageSize = 20;

  /// What one seller's listings on one side hold, from before the TCGs were
  /// counted apart — [fetchMarketFacets]' fallback. `get_seller_listing_facets` is the
  /// aggregate web's storefront reads, in the same shape as the market's.
  Future<ListingFacets> fetchSellerListingFacets({
    required String sellerUserId,
    required String side,
  }) async {
    final json = await _client.rpc(
      'get_seller_listing_facets',
      params: {'p_seller_user_id': sellerUserId, 'p_side': side},
    );
    if (json is! Map) return ListingFacets.empty;
    return ListingFacets.fromJson(json.cast<String, dynamic>());
  }

  /// One seller's open asks (WTS) for a single card, plus how many *other*
  /// sellers also list it — mirrors `get_card_listings` as used by
  /// `app/market/[slug]/card/[cardId]/page.tsx` (`otherSellersCount` there).
  /// Unlike [fetchStoreListingsByUserId] this RPC doesn't join card/store
  /// info onto each row, so [card] and [store] (already resolved by the
  /// caller) are threaded through [ListingModel.fromRow] instead.
  Future<({List<ListingModel> listings, int otherSellersCount})>
  fetchCardListingsForSeller({
    required int cardId,
    required CardModel card,
    required StoreModel store,
  }) async {
    if (store.userId == null) {
      return (listings: <ListingModel>[], otherSellersCount: 0);
    }
    final sellerRows =
        await _client.rpc(
              'get_card_listings',
              params: {
                'p_card_id': cardId,
                'p_seller_id': store.userId,
                'p_sort': 'price_asc',
                'p_limit': 50,
                'p_offset': 0,
              },
            )
            as List;
    if (sellerRows.isEmpty) {
      return (listings: <ListingModel>[], otherSellersCount: 0);
    }

    final sellerTotal =
        ((sellerRows.first as Map<String, dynamic>)['total_count'] as num?)
            ?.toInt() ??
        0;
    final globalRows =
        await _client.rpc(
              'get_card_listings',
              params: {
                'p_card_id': cardId,
                'p_sort': 'price_asc',
                'p_limit': 1,
                'p_offset': 0,
              },
            )
            as List;
    final globalTotal = globalRows.isEmpty
        ? sellerTotal
        : ((globalRows.first as Map<String, dynamic>)['total_count'] as num?)
                  ?.toInt() ??
              sellerTotal;

    final listings = sellerRows
        .map(
          (r) => ListingModel.fromRow(
            r as Map<String, dynamic>,
            card: card,
            storeSlug: store.handle,
            storeName: store.storeName,
            isVerified: store.isVerified,
            cityName: store.cityName,
            storeLogoUrl: store.logoUrl,
          ),
        )
        .toList();
    return (
      listings: listings,
      otherSellersCount: (globalTotal - sellerTotal).clamp(0, globalTotal),
    );
  }

  /// One WTB bid, by its listing slug — what the bid detail page is built
  /// from.
  ///
  /// A direct read rather than one of the marketplace RPCs: none of them can
  /// be asked for a single listing. `get_card_listings` is ask-only, and
  /// `get_recent_marketplace_listings` filters to a seller rather than to a
  /// slug. The card and the buyer's storefront are fetched alongside it —
  /// the latter through `get_store_identities`, since `seller_profiles` is
  /// self-select only and a direct read comes back empty for anyone else's
  /// bid. That RPC has no city or verified flag, so those stay unset.
  ///
  /// The [CardModel] on the result is display-only, like the one
  /// [ListingModel.fromMarketplaceRow] builds: enough for the artwork and
  /// the title, not for the card's own detail sections. The page refetches
  /// the full card by id for those.
  Future<ListingModel?> fetchBidListing(String slug) async {
    final row = await _client
        .from('listings')
        .select(
          'id, slug, side, price, condition, quantity, qty_locked, '
          'created_at, status, accepts_offers, variant_key, user_id, card_id',
        )
        .eq('slug', slug)
        .eq('side', 'bid')
        .maybeSingle();
    if (row == null) return null;

    final cardId = (row['card_id'] as num?)?.toInt();
    if (cardId == null) return null;
    final buyerId = row['user_id'] as String?;

    final cardFuture = _client
        .from('cards')
        .select(
          'id, name_id, expansion_code, collector_number, rarity, language, '
          'variant, image_url',
        )
        .eq('id', cardId)
        .maybeSingle();
    // A bid can come from someone who has never sold anything, and they have
    // no storefront row at all — so the buyer's identity is read from
    // `profiles` too, and the shop's version of it only wins when there is
    // one. `get_recent_marketplace_listings` joins both for the same reason;
    // this is that join, done by hand for a single row.
    final storeFuture = buyerId == null
        ? Future.value(const <String, StoreIdentity>{})
        : fetchStoreIdentities(_client, [buyerId]);
    final profileFuture = buyerId == null
        ? Future<Map<String, dynamic>?>.value(null)
        : _client
              .from('profiles')
              .select('username, avatar_url')
              .eq('id', buyerId)
              .maybeSingle();

    final cardRow = await cardFuture;
    if (cardRow == null) return null;
    final store = (await storeFuture)[buyerId];
    final profile = await profileFuture;

    return ListingModel.fromRow(
      row,
      card: CardModel.fromRow(cardRow),
      // Both fall through to the username, so a buyer who never opened a
      // storefront is named by their handle and still links to it.
      storeSlug: store?.storeSlug,
      storeName: store?.storeName,
      sellerUsername: profile?['username'] as String?,
      // "Pembeli" only when the buyer has neither a shop nor a username —
      // a deleted or half-registered account, not the common case it used
      // to stand in for.
      nameFallback: 'Pembeli',
      isVerified: false,
      cityName: '',
      sellerAvatarUrl: profile?['avatar_url'] as String?,
      storeLogoUrl: store?.storeLogoUrl,
    );
  }

  /// The seller's feedback summary, bucketed by period server-side.
  /// [role] narrows it to orders where they were the seller or the buyer.
  Future<StoreFeedbackSummary> fetchFeedbackSummary(
    String userId, {
    FeedbackRole? role,
  }) async {
    final result = await _client.rpc(
      'get_feedback_counts_matrix',
      // Sent only when narrowing, so Semua still resolves on a database
      // older than the role filter.
      params: {'p_user_id': userId, 'p_role': ?role?.raw},
    );
    if (result is! Map) {
      return const StoreFeedbackSummary(positive: 0, neutral: 0, negative: 0);
    }
    return StoreFeedbackSummary.fromMatrix(Map<String, dynamic>.from(result));
  }

  /// The reviews a seller received, newest first, one per transaction.
  ///
  /// Ports `fetchFeedbackForUser` (`features/feedback/api/server.ts`) over
  /// `get_feedback_list`, with the same defaults: received, auto-feedback
  /// included, all periods. The RPC groups sibling items of one order into a
  /// single review and joins the rater's username itself. [filter] is
  /// `positive` / `neutral` / `negative`; [period] is `1mo` / `6mo` / `12mo` /
  /// `all`; [sort] is `recent` / `oldest`; [role] keeps only the orders
  /// where [userId] was the seller or the buyer.
  Future<List<StoreFeedback>> fetchFeedback(
    String userId, {
    FeedbackRole? role,
    int limit = 20,
    int page = 1,
    String? filter,
    String period = 'all',
    String sort = 'recent',
    String? search,
    bool includeAuto = true,
  }) async {
    final trimmedSearch = search?.trim();
    final result = await _client.rpc(
      'get_feedback_list',
      params: {
        'p_user_id': userId,
        'p_as': 'received',
        'p_include_auto': includeAuto,
        'p_filter': filter,
        'p_period': period,
        'p_sort': sort,
        'p_search': (trimmedSearch == null || trimmedSearch.isEmpty)
            ? null
            : trimmedSearch,
        'p_page': page,
        'p_page_size': limit,
        'p_role': ?role?.raw,
      },
    );
    return StoreFeedback.parseList(result);
  }

  /// `user_reputation`'s precomputed positive-feedback percentage and
  /// (positive − negative) score, mirroring `fetchReputation` in
  /// `lib/user/reputation.ts`. Returns nulls for a seller with no trade
  /// history yet rather than throwing.
  Future<({double? positivePct, int feedbackScore})> fetchReputation(
    String userId,
  ) async {
    final row = await _client
        .from('user_reputation')
        .select('positive_pct, positive_count_total, negative_count_total')
        .eq('user_id', userId)
        .maybeSingle();
    if (row == null) return (positivePct: null, feedbackScore: 0);
    final positiveTotal = (row['positive_count_total'] as num?)?.toInt() ?? 0;
    final negativeTotal = (row['negative_count_total'] as num?)?.toInt() ?? 0;
    return (
      positivePct: (row['positive_pct'] as num?)?.toDouble(),
      feedbackScore: positiveTotal - negativeTotal,
    );
  }

  /// Ports `POST /api/listing-reports`.
  ///
  /// That route is a thin wrapper around the `report_listing` RPC, which is
  /// granted to `authenticated` — so the app calls the RPC straight rather
  /// than routing through the website for a check the database already does.
  ///
  /// The RPC raises its refusals as P0001 with a bare code in the message;
  /// they become the same sentences the web route returns.
  Future<void> reportListing({
    required int listingId,
    required String reasonCategory,
    String? details,
  }) async {
    final trimmed = details?.trim();
    try {
      await _client.rpc(
        'report_listing',
        params: {
          'p_order_id': listingId,
          'p_reason_category': reasonCategory,
          'p_details': (trimmed == null || trimmed.isEmpty) ? null : trimmed,
        },
      );
    } on PostgrestException catch (e) {
      throw ListingReportException(_reportMessage(e.message));
    }
  }

  static String _reportMessage(String raw) {
    if (raw.contains('self_report')) {
      return 'Tidak bisa melaporkan listing sendiri.';
    }
    if (raw.contains('no_session')) return 'Masuk dulu untuk melaporkan.';
    if (raw.contains('not_found')) return 'Listing tidak ditemukan.';
    if (raw.contains('invalid_reason')) return 'Alasan laporan tidak valid.';
    return 'Gagal mengirim laporan.';
  }
}

/// A refusal from `report_listing`, already worded for the user. An
/// [ApiException] so `userFacingError` shows the sentence rather than the
/// generic fallback.
class ListingReportException extends ApiException {
  const ListingReportException(super.message);
}

/// One page of the store directory: `search_stores_v2`, narrowed to stores
/// selling something in [scope], or `search_stores` on a server without it.
/// Shared by the Toko tab and Beranda's store feed.
Future<List> searchStoreRows(
  SupabaseClient client,
  Map<String, dynamic> params,
  CatalogScope scope,
) async {
  if (!_storesV2Missing) {
    try {
      return await client.rpc(
            'search_stores_v2',
            params: {
              ...params,
              if (scope.codes != null) 'p_catalogs': scope.codes,
            },
          )
          as List;
    } catch (e) {
      if (!isMissingRpc(e)) rethrow;
      _storesV2Missing = true;
    }
  }
  return await client.rpc('search_stores', params: params) as List;
}

bool _storesV2Missing = false;

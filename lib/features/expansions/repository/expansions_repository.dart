import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/models/card_condition.dart';
import '../../../shared/models/card_model.dart';
import '../../../shared/models/listing_model.dart';
import '../../../shared/models/pack_model.dart';
import '../../../shared/utils/card_pricing.dart';
import '../../../shared/utils/collector_number.dart';
import '../../../shared/utils/primary_collection.dart';
import '../../seller/repository/models/my_reliability.dart';
import 'models/market_models.dart';
import 'models/store_identity.dart';
import '../../../core/errors/user_message.dart';

/// Mirrors `EXPANSION_COLUMNS` in `pokepedia-web/lib/data/client.ts`.
const _expansionColumns =
    'code, name_id, pack_image_url, set_symbol_url, released_at, total_cards, sort_order, language, series:series_id(name_id, series_image_url)';

/// The `cards` fields `CardModel.fromRow` actually reads — narrower than
/// web's `CARD_LIST_COLUMNS` since our model doesn't need the embedded
/// `expansions`/`series` join (that's only used web-side for series-based
/// sort enrichment we don't replicate here).
const _cardColumns =
    'id, name_id, expansion_code, collector_number, rarity, category, image_url, illustrator, regulation_mark, language, variant, details';

/// `bulk_upsert_collection_cards` raises past 500 ids in one call, matching
/// the web's `BULK_CARD_LIMIT`.
const _bulkChunkSize = 500;

/// `paginateAll(..., { pageSize: 200, maxPages: 5 })` in web's
/// `app/api/listings/asks/route.ts`; 200 is also `get_card_listings`' cap.
const _cardListingsPageSize = 200;
const _cardListingsMaxPages = 5;

/// One `get_card_listings` row as a [ListingModel]. The RPC returns asks
/// only, all open, so `side`/`status` default; the seller's [store],
/// [profile] and [reputation] are fetched alongside it.
ListingModel cardListingFromRow(
  Map<String, dynamic> row, {
  required CardModel card,
  StoreIdentity? store,
  Map<String, dynamic>? profile,
  Map<String, dynamic>? reputation,
  int? completionPct,
}) {
  return ListingModel.fromRow(
    row,
    card: card,
    storeSlug: store?.storeSlug,
    storeName: store?.storeName,
    sellerUsername: profile?['username'] as String?,
    isVerified: false,
    cityName: store?.cityName ?? '',
    storeLogoUrl: store?.storeLogoUrl,
    sellerAvatarUrl: profile?['avatar_url'] as String?,
    sellerFeedbackScore:
        ((reputation?['positive_count_total'] as num?)?.toInt() ?? 0) -
        ((reputation?['negative_count_total'] as num?)?.toInt() ?? 0),
    sellerRating: reputation == null
        ? null
        : SellerRating.fromRow(reputation, completionPct: completionPct),
  );
}

/// Data access for the Expansions feature, backed by Supabase. Mirrors
/// `fetchPacks`/`fetchPacksGroupedBySeries`/`fetchCardsByPack` in
/// `pokepedia-web/lib/data/client.ts`.
class ExpansionsRepository {
  ExpansionsRepository(this._client);

  final SupabaseClient _client;

  Future<List<PackModel>> fetchPacks({String language = 'id'}) async {
    final rows = await _client
        .from('expansions')
        .select(_expansionColumns)
        .eq('language', language)
        .order('released_at', ascending: false)
        .order('sort_order', ascending: false);
    return [
      for (final row in rows)
        // Riftbound EN lists its sets before their cards are in; web hides
        // those (`hasAvailableExpansionCards`) rather than open an empty set.
        if (row['language'] != 'rb-en' ||
            ((row['total_cards'] as num?) ?? 0) > 0)
          PackModel.fromRow(row),
    ];
  }

  /// The [limit] newest expansions across every catalog in [languages],
  /// newest release first — Beranda's "Jelajahi Rilis Terbaru", which shows
  /// every TCG rather than the one being browsed.
  Future<List<PackModel>> fetchLatestPacks({
    required List<String> languages,
    int limit = 8,
  }) async {
    if (languages.isEmpty) return const [];
    final rows = await _client
        .from('expansions')
        .select(_expansionColumns)
        .inFilter('language', languages)
        // An undated set is not a new one: last, not first as a descending
        // sort would otherwise put it.
        .order('released_at', ascending: false, nullsFirst: false)
        .order('sort_order', ascending: false)
        // Spare rows for the empty Riftbound sets dropped below.
        .limit(limit * 3);
    return [
      for (final row in rows)
        if (row['language'] != 'rb-en' ||
            ((row['total_cards'] as num?) ?? 0) > 0)
          PackModel.fromRow(row),
    ].take(limit).toList();
  }

  Future<List<SeriesGroup>> fetchSeriesGroups({String language = 'id'}) async {
    final packs = await fetchPacks(language: language);
    final bySeries = <String, List<PackModel>>{};
    for (final pack in packs) {
      bySeries.putIfAbsent(pack.series, () => []).add(pack);
    }
    return bySeries.entries
        .map(
          (e) => SeriesGroup(
            series: e.key,
            packs: e.value,
            seriesImageUrl: e.value.first.seriesImageUrl,
          ),
        )
        .toList();
  }

  /// An expansion code is only unique *per language* — the same set exists
  /// as separate `id`/`en`/`jp` rows — so the slug has to be paired with a
  /// language, exactly as every catalog query in `lib/data/client.ts` does.
  /// Without it `maybeSingle()` throws once a code exists in more than one
  /// language.
  Future<PackModel?> fetchPack(String slug, {String language = 'id'}) async {
    final row = await _client
        .from('expansions')
        .select(_expansionColumns)
        .eq('language', language)
        .eq('code_lower', slug.toLowerCase())
        .maybeSingle();
    return row == null ? null : PackModel.fromRow(row);
  }

  Future<List<CardModel>> fetchCardsForPack(
    String slug, {
    String language = 'id',
  }) async {
    final rows = await _client
        .from('cards')
        .select(_cardColumns)
        .eq('language', language)
        .eq('expansion_code_lower', slug.toLowerCase())
        // Booster boxes and packs share this table with the singles, and an
        // expansion page is a checklist of cards: a product has no rarity,
        // no collector number to sort among the rest, and nothing to own
        // towards completion. Web's `fetchCardsByPackServer` cuts them here
        // too — they stay reachable through search and their own page.
        .neq('category', sealedCategory)
        .order('collector_number', ascending: true);
    final cards = rows.map((r) => CardModel.fromRow(r)).toList();
    cards.sort(
      (a, b) => compareCollectorNumber(a.collectorNumber, b.collectorNumber),
    );
    return cards;
  }

  /// The cards with these [ids], priced, in the order given — Beranda's
  /// "Baru dilihat". An id with no card behind it any more is left out.
  Future<List<CardModel>> fetchCardsByIds(List<int> ids) async {
    if (ids.isEmpty) return const [];
    final rows = await _client
        .from('cards')
        .select(_cardColumns)
        .inFilter('id', ids);
    final byId = {
      for (final row in rows)
        (row['id'] as num).toInt(): CardModel.fromRow(row),
    };
    final ordered = [
      for (final id in ids)
        if (byId[id] case final card?) card,
    ];
    return priceCards(_client, ordered);
  }

  Future<CardModel?> fetchCard(int id) async {
    final row = await _client
        .from('cards')
        .select(_cardColumns)
        .eq('id', id)
        .maybeSingle();
    return row == null ? null : CardModel.fromRow(row);
  }

  /// Ports `fetchCardsByNameServer` — the other prints of the same card
  /// name, newest expansion first. This is what feeds the web's "Kartu
  /// Terkait" rail, and it's why the rail is empty for a card that only
  /// ever had one print.
  Future<List<CardModel>> fetchCardsByName(
    String name, {
    required int excludeId,
    String language = 'id',
    int limit = 20,
  }) async {
    if (name.isEmpty) return const [];
    final rows = await _client
        .from('cards')
        .select(_cardColumns)
        .eq('name_id', name)
        .eq('language', language)
        .neq('id', excludeId)
        .order('expansion_code', ascending: false)
        .limit(limit);
    return rows.map((r) => CardModel.fromRow(r)).toList();
  }

  /// Ports `fetchEvolutionChainCardsServer` — calls the same
  /// `get_evolution_pool` RPC the web uses to walk `details.evolves_from`
  /// in both directions from [seedNames].
  ///
  /// The rows come back exactly as the RPC returns them, as on the web. Do
  /// not filter them by the card's language: the RPC ends in
  /// `SELECT DISTINCT ON (name_id) ... ORDER BY name_id, id`, so each
  /// species is already collapsed to a single row — whichever language holds
  /// the lowest card id, which is usually the English print. Filtering to
  /// one language therefore deletes species out of the middle of a chain,
  /// and `buildEvolutionStages` then finds a single stage and renders
  /// nothing at all. `DISTINCT ON` is also why no filter is needed to keep
  /// duplicate prints of one species out of a stage: there can only ever be
  /// one row per name.
  ///
  /// The catch is cosmetic and shared with the web: a chain viewed on an
  /// Indonesian card can show another language's artwork for the stages
  /// whose surviving row is English, and a translated name ('Elektroda')
  /// sits alongside the English one ('Electrode') as a separate entry in the
  /// same stage. Fixing that needs a `p_language` argument on the RPC so the
  /// filter runs *before* the `DISTINCT ON`.
  Future<List<CardModel>> fetchEvolutionPool(List<String> seedNames) async {
    if (seedNames.isEmpty) return const [];
    final rows = await _client.rpc(
      'get_evolution_pool',
      params: {'seed_names': seedNames},
    );
    return (rows as List)
        .map((r) => CardModel.fromRow(r as Map<String, dynamic>))
        .toList();
  }

  /// Sums the primary collection's quantity for a card across any variant
  /// rows. "Owned" means the primary collection specifically — the other
  /// collections are curation, not stock, which is the same line
  /// `upsert_collection_card` draws when it decides whether to touch
  /// inventory.
  Future<int> fetchOwnedQuantity(String userId, int cardId) async {
    final collectionId = await primaryCollectionId(_client, userId);
    if (collectionId == null) return 0;
    final rows = await _client
        .from('collection_cards')
        .select('quantity')
        .eq('collection_id', collectionId)
        .eq('card_id', cardId);
    return rows.fold<int>(0, (sum, r) => sum + (r['quantity'] as int? ?? 0));
  }

  /// How many copies of a card a collection holds in each condition, summed
  /// across variant rows. A null [collectionId] is the primary collection.
  ///
  /// `collection_cards.condition` is part of the row's identity, so one card
  /// can sit in a collection as 2x NM and 1x LP — the card page's stepper
  /// counts one condition at a time.
  Future<Map<CardCondition, int>> fetchConditionQuantities(
    String userId,
    int cardId, {
    String? collectionId,
  }) async {
    final target = collectionId ?? await primaryCollectionId(_client, userId);
    if (target == null) return const {};
    final rows = await _client
        .from('collection_cards')
        .select('condition, quantity')
        .eq('collection_id', target)
        .eq('card_id', cardId)
        .gt('quantity', 0);
    final quantities = <CardCondition, int>{};
    for (final row in rows) {
      final condition = CardConditionX.fromRaw(
        row['condition'] as String? ?? 'NM',
      );
      quantities[condition] =
          (quantities[condition] ?? 0) + (row['quantity'] as int? ?? 0);
    }
    return quantities;
  }

  /// `delta` is added to the primary collection's existing quantity for this
  /// card, via the same atomic RPC the web uses.
  ///
  /// On a decrease `upsert_collection_card` also draws `user_inventory` down
  /// oldest-first and logs an `out` activity row per batch it takes, so a
  /// caller passing a negative delta has to revalidate inventory as well.
  ///
  /// [condition] picks the row. Left null, an add files NM and a removal
  /// draws down across every condition the card is held in.
  Future<String?> upsertUserCard({
    required String userId,
    required int cardId,
    required int delta,
    CardCondition? condition,
  }) async {
    final collectionId = await primaryCollectionId(_client, userId);
    if (collectionId == null) return 'Koleksi utama tidak ditemukan';
    try {
      await _client.rpc(
        'upsert_collection_card',
        params: {
          'p_collection_id': collectionId,
          'p_card_id': cardId,
          'p_delta': delta,
          'p_condition': ?condition?.raw,
        },
      );
      return null;
    } on PostgrestException catch (e) {
      return userFacingError(e);
    }
  }

  /// Ports `fetchUserCardQuantities` (`lib/products/portfolio.ts`) — the
  /// owned quantity for a whole page of cards, summed across variant rows.
  ///
  /// PostgREST puts `in.(...)` in the query string, so a large expansion
  /// would build a URL long enough for some proxies to reject; the ids go
  /// out in [_bulkChunkSize] batches for that reason.
  Future<Map<int, int>> fetchOwnedQuantities(
    String userId,
    List<int> cardIds, {
    String? collectionId,
  }) async {
    final ids = _sanitizeCardIds(cardIds);
    if (ids.isEmpty) return const {};

    // Whichever portfolio the page is pointed at. Falls back to the main
    // collection, which is what every caller without a switcher means.
    final target = collectionId ?? await primaryCollectionId(_client, userId);
    if (target == null) return const {};

    final quantities = <int, int>{};
    for (final batch in _batches(ids)) {
      final rows = await _client
          .from('collection_cards')
          .select('card_id, quantity')
          .eq('collection_id', target)
          .inFilter('card_id', batch)
          .gt('quantity', 0);
      for (final row in rows) {
        final id = row['card_id'] as int;
        quantities[id] = (quantities[id] ?? 0) + (row['quantity'] as int? ?? 0);
      }
    }
    return quantities;
  }

  /// `p_delta` is applied to every listed card in one atomic RPC call,
  /// against the user's primary collection.
  Future<({int count, String? error})> bulkUpsertUserCards({
    required String userId,
    required List<int> cardIds,
    required int delta,
  }) async {
    final collectionId = await primaryCollectionId(_client, userId);
    if (collectionId == null) {
      return (count: 0, error: 'Koleksi utama tidak ditemukan');
    }
    return _runBulk(
      cardIds,
      (batch) => _client.rpc(
        'bulk_upsert_collection_cards',
        params: {
          'p_collection_id': collectionId,
          'p_card_ids': batch,
          'p_delta': delta,
        },
      ),
    );
  }

  /// Clears these cards out of the primary collection. Note the RPC does
  /// more than that: because the target is primary it also deletes the
  /// user's `user_inventory` rows for these cards and logs an `out` activity
  /// row for each, so callers have to revalidate inventory too.
  Future<({int count, String? error})> bulkRemoveUserCards({
    required String userId,
    required List<int> cardIds,
  }) async {
    final collectionId = await primaryCollectionId(_client, userId);
    if (collectionId == null) {
      return (count: 0, error: 'Koleksi utama tidak ditemukan');
    }
    return _runBulk(
      cardIds,
      (batch) => _client.rpc(
        'bulk_remove_collection_cards',
        params: {'p_collection_id': collectionId, 'p_card_ids': batch},
      ),
    );
  }

  /// `bulk_upsert_collection_cards` raises past 500 ids, which is why the web
  /// guards with `BULK_CARD_LIMIT` and refuses the call outright. Batching
  /// instead means an expansion larger than the limit still works.
  Future<({int count, String? error})> _runBulk(
    List<int> cardIds,
    Future<dynamic> Function(List<int> batch) call,
  ) async {
    final ids = _sanitizeCardIds(cardIds);
    if (ids.isEmpty) return (count: 0, error: null);

    var count = 0;
    for (final batch in _batches(ids)) {
      try {
        final result = await call(batch);
        if (result is int) count += result;
      } on PostgrestException catch (e) {
        // Earlier batches already committed, so the partial count travels
        // with the error and the caller still revalidates.
        return (count: count, error: userFacingError(e));
      }
    }
    return (count: count, error: null);
  }

  /// Ports `sanitizeCardIds` — dedupes and drops non-positive ids.
  static List<int> _sanitizeCardIds(List<int> cardIds) =>
      cardIds.where((id) => id > 0).toSet().toList();

  static Iterable<List<int>> _batches(List<int> ids) sync* {
    for (var i = 0; i < ids.length; i += _bulkChunkSize) {
      final end = i + _bulkChunkSize;
      yield ids.sublist(i, end > ids.length ? ids.length : end);
    }
  }

  /// Open asks for a card, with each seller's store and reputation.
  ///
  /// Ports `GET /api/listings/asks?all=1` (`app/api/listings/asks/route.ts`):
  /// `get_card_listings` pages through the live asks — not expired, archived,
  /// deleted or behind a hard vacation — and is granted to `anon`, so the
  /// list is the same signed out. A direct `listings` read is not: its
  /// policy needs a session.
  ///
  /// The storefront fields and city come from `get_store_identities`, since
  /// `seller_profiles` is self-select only. It has no verified flag (web
  /// reads that with its service client), so that stays unset.
  Future<List<ListingModel>> fetchListingsForCard(
    int cardId, {
    String? variantKey,
  }) async {
    final cardFuture = fetchCard(cardId);
    final rows = <Map<String, dynamic>>[];
    for (var page = 0; page < _cardListingsMaxPages; page++) {
      final batch = await _client.rpc(
        'get_card_listings',
        params: {
          'p_card_id': cardId,
          'p_variant_key': variantKey,
          'p_sort': 'price_asc',
          'p_offset': page * _cardListingsPageSize,
          'p_limit': _cardListingsPageSize,
        },
      );
      final pageRows = (batch as List).cast<Map<String, dynamic>>();
      rows.addAll(pageRows);
      if (pageRows.length < _cardListingsPageSize) break;
    }

    final card = await cardFuture;
    if (rows.isEmpty || card == null) return const [];

    final userIds = rows.map((r) => r['user_id'] as String).toSet().toList();
    final storesFuture = fetchStoreIdentities(_client, userIds);

    // A seller who never opened a storefront is named and linked by their
    // username instead. Best effort: if `profiles` is unreadable the rows
    // fall back to "Penjual" rather than the whole list failing.
    var profilesByUser = <String, Map<String, dynamic>>{};
    try {
      final profileRows = await _client
          .from('profiles')
          .select('id, username, avatar_url')
          .inFilter('id', userIds);
      profilesByUser = {for (final p in profileRows) p['id'] as String: p};
    } catch (_) {
      // Swallowed — rows fall back to the storefront fields alone.
    }

    // Reputation drives the seller's rating on each row (web's
    // `SellerRatingBadge`); a failure here just leaves it as "Penjual baru"
    // rather than dropping the whole list.
    var reputationByUser = <String, Map<String, dynamic>>{};
    try {
      final reputationRows = await _client
          .from('user_reputation')
          .select(
            'user_id, positive_pct, successful_trades, positive_count_total, '
            'neutral_count_12mo, negative_count_total',
          )
          .inFilter('user_id', userIds);
      reputationByUser = {
        for (final r in reputationRows) r['user_id'] as String: r,
      };
    } catch (_) {
      // Swallowed — rows fall back to a 0 reputation score.
    }

    // The "x% selesai" beside each seller's sales, from the publicly
    // readable `seller_reliability_stats`. Best effort like the rest: a
    // failure only drops that figure.
    var completionByUser = <String, int?>{};
    try {
      final reliabilityRows = await _client
          .from('seller_reliability_stats')
          .select(
            'seller_id, paid_orders, completed_orders, seller_cancels, '
            'disputes_lost, shipped_orders, median_ship_hours',
          )
          .inFilter('seller_id', userIds);
      completionByUser = {
        for (final r in reliabilityRows)
          r['seller_id'] as String: ReliabilityWindow.fromJson(
            r,
          ).publicCompletionPct,
      };
    } catch (_) {
      // Swallowed — rows show sales without a completion rate.
    }

    final storesByUser = await storesFuture;
    return [
      for (final row in rows)
        cardListingFromRow(
          row,
          card: card,
          store: storesByUser[row['user_id']],
          profile: profilesByUser[row['user_id']],
          reputation: reputationByUser[row['user_id']],
          completionPct: completionByUser[row['user_id']],
        ),
    ];
  }

  /// Ports `useMarketHeadline` / `MarketActivity`'s chart fetch — the daily
  /// price series (raw average + EWMA) per condition for the last [days]
  /// days, or the last year when [days] is null.
  Future<List<MarketPricePoint>> fetchMarketPriceSeries(
    int cardId, {
    String? variantKey,
    int? days,
  }) async {
    final rows = await _client.rpc(
      'get_market_price_series',
      params: {
        'p_card_id': cardId,
        'p_variant_key': variantKey,
        'p_days': days,
      },
    );
    return (rows as List)
        .map((r) => MarketPricePoint.fromRow(r as Map<String, dynamic>))
        .toList();
  }

  /// The cached headline price for a card (`useCardPricesByIds` web-side),
  /// used when a card has no sale history for a series.
  Future<CardMarketPrice?> fetchCardMarketPrice(int cardId) async {
    final rows = await _client.rpc(
      'get_card_prices_by_ids',
      params: {
        'p_card_ids': [cardId],
      },
    );
    final list = rows as List;
    if (list.isEmpty) return null;
    return CardMarketPrice.fromRow(list.first as Map<String, dynamic>);
  }

  /// Ports `usePackCardPrices` — every cached price in one expansion, keyed
  /// by card id.
  ///
  /// One call for the whole pack rather than `get_card_prices_by_ids` over
  /// the ids the page just loaded: the RPC joins `cards` on the expansion
  /// itself, so the grid does not have to wait for its own card list to come
  /// back before the prices can be asked for.
  Future<Map<int, CardMarketPrice>> fetchPackCardPrices(
    String expansionCode,
  ) async {
    final rows = await _client.rpc(
      'get_pack_card_prices',
      params: {'p_expansion_code': expansionCode},
    );
    if (rows is! List) return const {};
    return {
      for (final row in rows.cast<Map<String, dynamic>>())
        if ((row['card_id'] as num?)?.toInt() case final id?)
          id: CardMarketPrice.fromRow(row),
    };
  }

  /// Ports `fetchOrderBook` (`features/card-detail/server/order-book.ts`) —
  /// the aggregated bid/ask ladder plus the count of in-flight matches.
  /// `p_viewer_id` is what flags the viewer's own bids server-side.
  Future<OrderBookData> fetchOrderBook(
    int cardId, {
    String? variantKey,
    CardCondition? condition,
  }) async {
    final viewerId = _client.auth.currentUser?.id;
    final results = await Future.wait([
      _client.rpc(
        'get_order_book',
        params: {
          'p_card_id': cardId,
          'p_variant_key': variantKey,
          'p_condition': condition?.raw,
          'p_viewer_id': viewerId,
        },
      ),
      _client.rpc(
        'get_active_match_count',
        params: {'p_card_id': cardId, 'p_variant_key': variantKey},
      ),
    ]);

    final bids = <OrderBookLevel>[];
    final asks = <OrderBookLevel>[];
    for (final raw in results[0] as List) {
      final level = OrderBookLevel.fromRow(raw as Map<String, dynamic>);
      (level.isBid ? bids : asks).add(level);
    }

    return OrderBookData(
      bids: bids,
      asks: asks,
      activeMatchCount: (results[1] as num?)?.toInt() ?? 0,
    );
  }

  /// Settled transactions for a card — the "Histori Transaksi" table. Mirrors
  /// `GET /api/cards/[id]/sales`, which wraps this same RPC.
  Future<CardSalesPage> fetchCardSales(
    int cardId, {
    String? variantKey,
    int offset = 0,
    int limit = 20,
  }) async {
    final rows = await _client.rpc(
      'get_card_sales',
      params: {
        'p_card_id': cardId,
        'p_variant_key': variantKey,
        'p_offset': offset,
        'p_limit': limit,
      },
    );
    final list = rows as List;
    if (list.isEmpty) return CardSalesPage.empty;
    return CardSalesPage(
      sales: list
          .map((r) => CardSale.fromRow(r as Map<String, dynamic>))
          .toList(),
      total:
          ((list.first as Map<String, dynamic>)['total_count'] as num?)
              ?.toInt() ??
          list.length,
    );
  }
}

/// Ports `compareNatural`/`naturalSortKey` from `client.ts` so collector
/// numbers sort "9" before "10" instead of lexically.
int compareNatural(String a, String b) {
  final partsA = _naturalParts(a);
  final partsB = _naturalParts(b);
  for (var i = 0; i < partsA.length && i < partsB.length; i++) {
    final pa = partsA[i];
    final pb = partsB[i];
    if (pa is int && pb is int) {
      if (pa != pb) return pa.compareTo(pb);
    } else if (pa is int) {
      return -1;
    } else if (pb is int) {
      return 1;
    } else if (pa != pb) {
      return (pa as String).compareTo(pb as String);
    }
  }
  return partsA.length - partsB.length;
}

List<Object> _naturalParts(String s) {
  return RegExp(r'(\d+)|(\D+)').allMatches(s).map<Object>((m) {
    final numStr = m.group(1);
    if (numStr != null) return int.parse(numStr);
    return (m.group(2) ?? '').toLowerCase();
  }).toList();
}

import 'package:flutter/foundation.dart' show mapEquals, setEquals;

import '../../../shared/models/card_condition.dart';
import '../../../core/catalog/tcg_preference.dart';
import '../../../shared/models/card_model.dart';

/// Ports `SORT_OPTIONS` from `storefront-filter-rail.tsx`.
enum MarketSort { createdDesc, priceAsc, priceDesc, createdAsc }

extension MarketSortX on MarketSort {
  /// The `get_recent_marketplace_listings` RPC's `p_sort` value.
  String get raw {
    switch (this) {
      case MarketSort.createdDesc:
        return 'created_desc';
      case MarketSort.priceAsc:
        return 'price_asc';
      case MarketSort.priceDesc:
        return 'price_desc';
      case MarketSort.createdAsc:
        return 'created_asc';
    }
  }

  String get labelId {
    switch (this) {
      case MarketSort.createdDesc:
        return 'Terbaru';
      case MarketSort.priceAsc:
        return 'Termurah';
      case MarketSort.priceDesc:
        return 'Termahal';
      case MarketSort.createdAsc:
        return 'Terlama';
    }
  }
}

/// The rarities web previews before you expand the group, and the fallback
/// list when facet counts have not arrived (`POPULAR_RARITIES` in
/// `storefront-filter-rail.tsx`).
const marketPopularRarities = ['SAR', 'HR', 'SR', 'AR', 'PROMO'];

/// How many options each expandable facet group shows collapsed —
/// `LOKASI_PREVIEW_COUNT` and the length of `POPULAR_RARITIES` on web.
const marketFacetPreviewCount = 5;

/// The card types the market filters by, in web's `CARD_TYPE_ORDER`.
///
/// Kept as the raw catalog values of [CardCategory] because that is what the
/// facet counts are keyed by and what `p_categories` takes.
final marketCardTypes = [
  for (final category in CardCategory.values) category.raw,
];

/// What each of [marketCardTypes] is called on screen — `CATEGORY_LABELS` in
/// `lib/cards/category.ts`.
final marketCardTypeLabels = {
  CardCategory.pokemon.raw: 'Pokémon',
  CardCategory.trainer.raw: 'Trainer',
  CardCategory.energy.raw: 'Energy',
  CardCategory.sealed.raw: 'Produk Segel',
};

/// The Trainer category, the one card type with subtypes under it.
const marketTrainerType = 'Trainer';

/// What "Produk" can narrow the feed to — `PRODUCT_OPTIONS` in
/// `market-card-filters.tsx`. Null is every kind.
const marketProductKinds = {
  'card': 'Kartu',
  'sealed': 'Produk segel',
  'custom': 'Bundle kustom',
};

/// The game-specific facets a market section offers as single picks
/// (`SPECIFIC_FACET_KEYS`): Marvel's colors and Riftbound's domains.
const marketGameFacetKeys = ['color', 'domain'];

/// One game's "Filter khusus" section — web's `MarketGameGroup`
/// (`features/market/domain/game-filter-groups.ts`).
///
/// It narrows only that game's cards: a Pokémon rarity leaves Marvel cards
/// alone, so picking one game's filters never empties another's listings.
class MarketGameGroup {
  const MarketGameGroup({
    this.expansion,
    this.rarities = const {},
    this.categories = const {},
    this.trainerSubtypes = const {},
    this.facets = const {},
  });

  static const empty = MarketGameGroup();

  /// An expansion code, lowercased as web keeps it.
  final String? expansion;
  final Set<String> rarities;

  /// Card types as the catalog spells them ("Pokemon", "Trainer", ...).
  final Set<String> categories;

  /// Trainer subtypes as the catalog spells them ("Pokémon Tool"). Empty
  /// while Trainer is ticked means every Trainer card.
  final Set<String> trainerSubtypes;

  /// [marketGameFacetKeys] picks, by key.
  final Map<String, Set<String>> facets;

  /// Web's `countGroupFilters`: one per control in use.
  int get activeCount =>
      (expansion != null ? 1 : 0) +
      (rarities.isNotEmpty ? 1 : 0) +
      (categories.isNotEmpty ? 1 : 0) +
      (trainerSubtypes.isNotEmpty ? 1 : 0) +
      facets.values.where((v) => v.isNotEmpty).length;

  bool get isActive => activeCount > 0;

  /// The group as `p_game_filters` holds it — web's `groupsForRpc` entry,
  /// lists sorted so equal choices make equal queries.
  Map<String, Object> toRpc() => {
    if (expansion != null) 'expansion': expansion!,
    if (rarities.isNotEmpty) 'rarities': [...rarities]..sort(),
    if (categories.isNotEmpty) 'categories': [...categories]..sort(),
    if (trainerSubtypes.isNotEmpty)
      'trainerSubtypes': [...trainerSubtypes]..sort(),
    if (facets.values.any((v) => v.isNotEmpty))
      'facets': {
        for (final entry in facets.entries)
          if (entry.value.isNotEmpty) entry.key: [...entry.value]..sort(),
      },
  };

  MarketGameGroup copyWith({
    String? Function()? expansion,
    Set<String>? rarities,
    Set<String>? categories,
    Set<String>? trainerSubtypes,
    Map<String, Set<String>>? facets,
  }) {
    return MarketGameGroup(
      expansion: expansion != null ? expansion() : this.expansion,
      rarities: rarities ?? this.rarities,
      categories: categories ?? this.categories,
      trainerSubtypes: trainerSubtypes ?? this.trainerSubtypes,
      facets: facets ?? this.facets,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MarketGameGroup &&
      other.expansion == expansion &&
      setEquals(other.rarities, rarities) &&
      setEquals(other.categories, categories) &&
      setEquals(other.trainerSubtypes, trainerSubtypes) &&
      _facetsEqual(other.facets, facets);

  @override
  int get hashCode => Object.hash(
    expansion,
    Object.hashAllUnordered(rarities),
    Object.hashAllUnordered(categories),
    Object.hashAllUnordered(trainerSubtypes),
    Object.hashAllUnordered([
      for (final entry in facets.entries)
        if (entry.value.isNotEmpty)
          Object.hash(entry.key, Object.hashAllUnordered(entry.value)),
    ]),
  );

  static bool _facetsEqual(
    Map<String, Set<String>> a,
    Map<String, Set<String>> b,
  ) {
    Map<String, Set<String>> active(Map<String, Set<String>> m) => {
      for (final e in m.entries)
        if (e.value.isNotEmpty) e.key: e.value,
    };
    final x = active(a);
    final y = active(b);
    if (x.length != y.length) return false;
    for (final entry in x.entries) {
      if (!setEquals(entry.value, y[entry.key])) return false;
    }
    return true;
  }
}

/// Marketplace-listing filters — what web's `StorefrontFilterRail` sets,
/// sent to `get_recent_marketplace_listings_v2` so filtering happens
/// server-side rather than over the already-paginated page of results.
///
/// What "Exclude bulk" hides in each TCG, by game code. Each game names its
/// rarities its own way, and the same word can mean different things:
/// "Rare" is bulk in Pokémon's English catalog, and not in Riftbound.
const marketBulkRarities = <String, List<String>>{
  // C/U/R, spelled out in the English catalog.
  'pokemon': ['C', 'U', 'R', 'Common', 'Uncommon', 'Rare'],
  'marvel-hero-rush': ['C', 'R'],
  'marvel': ['C', 'R'],
  'riftbound': ['Common', 'Uncommon'],
};

/// Which catalogs show is not a filter here: that is the TCG preference
/// ([CatalogScope]), which the feed sends alongside.
class MarketFilters {
  const MarketFilters({
    this.conditions = const {},
    this.cities = const {},
    this.groups = const {},
    this.productKind,
    this.wishlistOnly = false,
    this.minPrice,
    this.maxPrice,
    this.hideBulk = false,
  });

  final Set<CardCondition> conditions;

  /// Seller cities, by name, as they come back in the facet counts.
  final Set<String> cities;

  /// Each game's section, by game code.
  final Map<String, MarketGameGroup> groups;

  /// One of [marketProductKinds], or null for every kind.
  final String? productKind;

  /// Only cards on the signed-in buyer's wishlist. Signed out there is no
  /// wishlist to filter by, so the control is hidden entirely.
  final bool wishlistOnly;
  final int? minPrice;
  final int? maxPrice;

  /// "Exclude bulk": hides each TCG's bulk rarities ([marketBulkRarities])
  /// and cards with no rarity recorded (sealed products stay).
  final bool hideBulk;

  /// What [game]'s filter hides while [hideBulk] is on — web's old
  /// `excludeRaritiesFor`, per game: its bulk rarities and `__none__` (no
  /// rarity), minus any its section asks for, which would otherwise be
  /// hidden and wanted at once. Null when there is nothing to hide.
  List<String>? bulkExclusionFor(String game) {
    final bulk = marketBulkRarities[game];
    if (!hideBulk || bulk == null) return null;
    final wanted = group(game).rarities;
    final excluded = [
      ...bulk,
      '__none__',
    ].where((r) => !wanted.contains(r)).toList();
    return excluded.isEmpty ? null : excluded;
  }

  MarketGameGroup group(String game) => groups[game] ?? MarketGameGroup.empty;

  /// The sections that narrow anything — web's `activeGroups`.
  Map<String, MarketGameGroup> get activeGroups => {
    for (final entry in groups.entries)
      if (entry.value.isActive) entry.key: entry.value,
  };

  /// Web's `countActiveFilters`: one per control in use, so a section with
  /// three rarities ticked counts once, as its badge does.
  int get activeCount =>
      (conditions.isNotEmpty ? 1 : 0) +
      (cities.isNotEmpty ? 1 : 0) +
      (productKind != null ? 1 : 0) +
      groups.values.fold<int>(0, (n, g) => n + g.activeCount) +
      (minPrice != null || maxPrice != null ? 1 : 0) +
      (wishlistOnly ? 1 : 0) +
      (hideBulk ? 1 : 0);

  /// Only the sections of [games]: a game dropped from the preference keeps
  /// no hidden filter — web's `pickGroups`.
  MarketFilters onlyGames(Iterable<String> games) {
    final keep = games.toSet();
    return copyWith(
      groups: {
        for (final entry in groups.entries)
          if (keep.contains(entry.key)) entry.key: entry.value,
      },
    );
  }

  MarketFilters withGroup(String game, MarketGameGroup group) =>
      copyWith(groups: {...groups, game: group});

  MarketFilters copyWith({
    Set<CardCondition>? conditions,
    Set<String>? cities,
    Map<String, MarketGameGroup>? groups,
    String? Function()? productKind,
    bool? wishlistOnly,
    int? Function()? minPrice,
    int? Function()? maxPrice,
    bool? hideBulk,
  }) {
    return MarketFilters(
      conditions: conditions ?? this.conditions,
      cities: cities ?? this.cities,
      groups: groups ?? this.groups,
      productKind: productKind != null ? productKind() : this.productKind,
      wishlistOnly: wishlistOnly ?? this.wishlistOnly,
      minPrice: minPrice != null ? minPrice() : this.minPrice,
      maxPrice: maxPrice != null ? maxPrice() : this.maxPrice,
      hideBulk: hideBulk ?? this.hideBulk,
    );
  }

  /// `p_game_filters` — the active sections, web's `groupsForRpc`, and
  /// with "Exclude bulk" on each game's `excludeRarities`: a list per game,
  /// since `p_exclude_rarities` is one list for all of them.
  Map<String, Object> get gameFiltersRpc {
    final out = <String, Object>{
      for (final entry in activeGroups.entries) entry.key: entry.value.toRpc(),
    };
    if (hideBulk) {
      for (final game in marketBulkRarities.keys) {
        final excluded = bulkExclusionFor(game);
        if (excluded == null) continue;
        final group = out[game];
        out[game] = {if (group is Map) ...group, 'excludeRarities': excluded};
      }
    }
    return out;
  }

  /// `p_facets` — "Produk".
  Map<String, Object> get facetsRpc => {
    if (productKind != null) 'product_kind': [productKind!],
  };

  /// The `get_recent_marketplace_listings_v2` arguments these filters and
  /// [scope] set — shared by the market feed and a storefront's, so the two
  /// can't drift.
  Map<String, dynamic> rpcParams(CatalogScope scope) => {
    if (conditions.isNotEmpty)
      'p_conditions': conditions.map((c) => c.raw).toList(),
    if (cities.isNotEmpty) 'p_cities': cities.toList(),
    if (wishlistOnly) 'p_wishlist_only': true,
    if (minPrice != null) 'p_min_price': minPrice,
    if (maxPrice != null) 'p_max_price': maxPrice,
    if (scope.codes != null) 'p_card_languages': scope.codes,
    'p_game_filters': gameFiltersRpc,
    'p_facets': facetsRpc,
  };

  /// The same for `get_recent_marketplace_listings`, the read a server
  /// without the multi-TCG release still has. It knows only Pokémon's
  /// filters, which were the only ones there were: the Pokémon section maps
  /// onto its own parameters and the rest has nothing to narrow.
  Map<String, dynamic> legacyRpcParams(CatalogScope scope) {
    final pokemon = group(CardLanguage.pokemonGame);
    return {
      if (conditions.isNotEmpty)
        'p_conditions': conditions.map((c) => c.raw).toList(),
      if (cities.isNotEmpty) 'p_cities': cities.toList(),
      if (wishlistOnly) 'p_wishlist_only': true,
      if (minPrice != null) 'p_min_price': minPrice,
      if (maxPrice != null) 'p_max_price': maxPrice,
      if (scope.codes != null) 'p_card_languages': scope.codes,
      // A server without game filters had Pokémon alone, so its list.
      if (bulkExclusionFor(CardLanguage.pokemonGame) case final bulk?)
        'p_exclude_rarities': bulk,
      if (pokemon.expansion != null) 'p_expansion_code': pokemon.expansion,
      if (pokemon.rarities.isNotEmpty) 'p_rarities': pokemon.rarities.toList(),
      if (pokemon.categories.isNotEmpty)
        'p_categories': pokemon.categories.toList(),
      if (pokemon.trainerSubtypes.isNotEmpty)
        'p_trainer_subtypes': pokemon.trainerSubtypes.toList(),
    };
  }

  /// What the facet counts are counted under (`p_query` of
  /// `get_market_filter_facets_v2`): every filter but the catalogs, which
  /// each call names itself.
  Map<String, Object?> facetQuery({String? search}) => {
    'conditions': conditions.map((c) => c.raw).toList(),
    'cities': cities.toList(),
    'minPrice': minPrice,
    'maxPrice': maxPrice,
    'facets': facetsRpc,
    'gameFilters': gameFiltersRpc,
    'expansion': null,
    'search': search == null || search.trim().isEmpty ? null : search.trim(),
    'wishlist': wishlistOnly,
  };

  /// Value equality, so filters can key a provider: two drafts with the same
  /// choices are the same query, whichever sheet built them.
  @override
  bool operator ==(Object other) =>
      other is MarketFilters &&
      setEquals(other.conditions, conditions) &&
      setEquals(other.cities, cities) &&
      mapEquals(other.activeGroups, activeGroups) &&
      other.productKind == productKind &&
      other.wishlistOnly == wishlistOnly &&
      other.minPrice == minPrice &&
      other.maxPrice == maxPrice &&
      other.hideBulk == hideBulk;

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(conditions),
    Object.hashAllUnordered(cities),
    Object.hashAllUnordered([
      for (final entry in activeGroups.entries)
        Object.hash(entry.key, entry.value),
    ]),
    productKind,
    wishlistOnly,
    minPrice,
    maxPrice,
    hideBulk,
  );
}

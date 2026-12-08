/// One facet value and how many open listings carry it — web's `FacetItem`
/// (`storefront-data.server.ts`).
class FacetItem {
  const FacetItem({required this.value, required this.count});

  factory FacetItem.fromJson(Map<String, dynamic> json) => FacetItem(
    value: json['value'] as String? ?? '',
    count: (json['count'] as num?)?.toInt() ?? 0,
  );

  final String value;
  final int count;
}

/// What the live marketplace actually holds, from
/// `get_marketplace_listing_facets` — the filter sheet lists the rarities,
/// cities and card types that exist right now with their counts, rather than
/// a hardcoded guess at them.
///
class ListingFacets {
  const ListingFacets({
    this.rarities = const [],
    this.cities = const [],
    this.categories = const [],
    this.trainerSubtypes = const [],
    this.conditions = const [],
  });

  factory ListingFacets.fromJson(Map<String, dynamic> json) {
    List<FacetItem> items(String key) => ((json[key] as List?) ?? const [])
        .map((e) => FacetItem.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
    return ListingFacets(
      rarities: items('rarities'),
      cities: items('cities'),
      categories: items('categories'),
      trainerSubtypes: items('trainerSubtypes'),
      conditions: items('conditions'),
    );
  }

  static const empty = ListingFacets();

  final List<FacetItem> rarities;
  final List<FacetItem> cities;
  final List<FacetItem> categories;
  final List<FacetItem> trainerSubtypes;
  final List<FacetItem> conditions;
}

extension FacetLookup on List<FacetItem> {
  /// The count for [value], or null when the feed holds none of it — the
  /// difference between showing "0" and showing nothing, as on web.
  int? countOf(String value) {
    for (final item in this) {
      if (item.value == value) return item.count;
    }
    return null;
  }

  Map<String, int> get countsByValue => {
    for (final item in this) item.value: item.count,
  };
}

/// Every count the market's filter sheet draws on — web's `MarketFacets`.
///
/// [general] holds what applies across games (conditions, cities); each
/// game's section reads its own rarities and card types from [byGame], so a
/// Marvel rarity never turns up under Pokémon.
class MarketFacets {
  const MarketFacets({
    this.general = ListingFacets.empty,
    this.byGame = const {},
    this.multiGame = false,
  });

  static const empty = MarketFacets();

  /// `read_market_facet_snapshots` rows (one per catalog) added up — web's
  /// `mergeFacetSnapshots`. Conditions and cities across every catalog, the
  /// rest per game. A catalog not snapshotted yet still lists its game.
  factory MarketFacets.fromSnapshots(List<dynamic> rows) {
    final general = <String, Map<String, int>>{};
    final byGame = <String, Map<String, Map<String, int>>>{};
    void add(Map<String, Map<String, int>> into, Map? payload, String key) {
      final counts = into.putIfAbsent(key, () => {});
      for (final item in (payload?[key] as List?) ?? const []) {
        final facet = FacetItem.fromJson((item as Map).cast<String, dynamic>());
        counts[facet.value] = (counts[facet.value] ?? 0) + facet.count;
      }
    }

    for (final row in rows.whereType<Map>()) {
      final payload = row['payload'] as Map?;
      add(general, payload, 'conditions');
      add(general, payload, 'cities');
      final game = byGame.putIfAbsent(row['game'] as String, () => {});
      add(game, payload, 'rarities');
      add(game, payload, 'categories');
      add(game, payload, 'trainerSubtypes');
    }

    ListingFacets facets(Map<String, Map<String, int>> counts) {
      List<FacetItem> items(String key) => [
        for (final value in [...?counts[key]?.keys]..sort())
          FacetItem(value: value, count: counts[key]![value]!),
      ];
      return ListingFacets(
        rarities: items('rarities'),
        cities: items('cities'),
        categories: items('categories'),
        trainerSubtypes: items('trainerSubtypes'),
        conditions: items('conditions'),
      );
    }

    return MarketFacets(
      general: facets(general),
      byGame: {for (final e in byGame.entries) e.key: facets(e.value)},
      multiGame: true,
    );
  }

  final ListingFacets general;
  final Map<String, ListingFacets> byGame;

  /// Whether the server counted these per game, which is also whether it
  /// takes the filters only the multi-TCG release knows ("Produk", a
  /// game's colors and domains).
  final bool multiGame;
}

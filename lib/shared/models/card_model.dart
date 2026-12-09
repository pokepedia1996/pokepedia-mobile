import 'package:flutter/foundation.dart';

import '../../core/utils/image_url.dart';
import 'card_condition.dart';
import 'card_market_price.dart';
import 'pokemon_type.dart';

/// `cards.category` check constraint.
///
/// [sealed] is the booster boxes, packs and gift sets that share the table
/// with the singles — `SEALED_CATEGORY` in `pokepedia-web/lib/sealed/keys.ts`.
enum CardCategory { pokemon, trainer, energy, sealed }

/// The raw `cards.category` value of [CardCategory.sealed], for the catalog
/// queries that cut sealed products out in SQL.
const sealedCategory = 'Sealed';

/// Sealed products take catalog ids above this — `SEALED_CARD_ID_BASE` on
/// web, and the bound `force_nm_condition_for_sealed` checks server-side.
const sealedCardIdBase = 9000000;

/// Ports `isSealedCardId`: rows that carry only a card id (listings, drafts,
/// order-book levels) can still tell a sealed product from a single.
bool isSealedCardId(int? cardId) => cardId != null && cardId > sealedCardIdBase;

/// The cards that are not sealed products — web's
/// `.filter((card) => !isSealedCategory(card.category))` for the surfaces a
/// product cannot go on, such as a deck.
List<CardModel> excludeSealed(Iterable<CardModel> cards) => [
  for (final card in cards)
    if (!card.isSealed) card,
];

extension CardCategoryX on CardCategory {
  String get raw {
    switch (this) {
      case CardCategory.pokemon:
        return 'Pokemon';
      case CardCategory.trainer:
        return 'Trainer';
      case CardCategory.energy:
        return 'Energy';
      case CardCategory.sealed:
        return sealedCategory;
    }
  }

  static CardCategory fromRaw(String? raw) {
    switch (raw) {
      case 'Trainer':
        return CardCategory.trainer;
      case 'Energy':
        return CardCategory.energy;
      case sealedCategory:
        return CardCategory.sealed;
      case 'Pokemon':
      default:
        return CardCategory.pokemon;
    }
  }

  String get labelId {
    switch (this) {
      case CardCategory.pokemon:
        return 'Pokemon';
      case CardCategory.trainer:
        return 'Trainer';
      case CardCategory.energy:
        return 'Energy';
      case CardCategory.sealed:
        return 'Produk Segel';
    }
  }
}

enum TrainerSubtype { item, supporter, stadium, tool }

extension TrainerSubtypeX on TrainerSubtype {
  String get labelId {
    switch (this) {
      case TrainerSubtype.item:
        return 'Item';
      case TrainerSubtype.supporter:
        return 'Supporter';
      case TrainerSubtype.stadium:
        return 'Stadium';
      case TrainerSubtype.tool:
        return 'Pokemon Tool';
    }
  }

  static TrainerSubtype? fromRaw(String? raw) {
    if (raw == null) return null;
    // The catalog spells the tool subtype both "Pokemon Tool" and
    // "Pokémon Tool".
    final needle = raw.trim().toLowerCase().replaceAll('é', 'e');
    for (final subtype in TrainerSubtype.values) {
      if (subtype.labelId.toLowerCase() == needle || subtype.name == needle) {
        return subtype;
      }
    }
    return null;
  }
}

enum EvolutionStage { basic, stage1, stage2 }

extension EvolutionStageX on EvolutionStage {
  String get labelId {
    switch (this) {
      case EvolutionStage.basic:
        return 'Basic';
      case EvolutionStage.stage1:
        return 'Stage 1';
      case EvolutionStage.stage2:
        return 'Stage 2';
    }
  }

  static EvolutionStage? fromRaw(String? raw) {
    if (raw == null) return null;
    final needle = raw.trim().toLowerCase();
    for (final stage in EvolutionStage.values) {
      if (stage.labelId.toLowerCase() == needle || stage.name == needle) {
        return stage;
      }
    }
    return null;
  }
}

/// `cards.language` check constraint.
/// Which catalog a card belongs to: `cards.language`, whose valid values
/// now live in the database (`catalog_categories`) rather than in code.
///
/// A value, not an enum, so a catalog added on the server reaches the app
/// without a release: [known] holds the server's list once it has loaded
/// (`catalogLanguagesProvider`), and a code nobody has described yet still
/// parses as itself, labelled with its own code, instead of passing for
/// Indonesian. The four the app ships with stay as constants, so
/// `CardLanguage.id` and friends keep working, and are the list until the
/// server's arrives.
@immutable
class CardLanguage {
  const CardLanguage({
    required this.raw,
    required this.shortLabel,
    required this.labelId,
    this.iconUrl,
    this.inScanner = false,
    this.game = pokemonGame,
    this.sortOrder = 0,
  });

  /// `catalog_categories.game` for Pokémon, the game every catalog belonged
  /// to before the other TCGs arrived.
  static const pokemonGame = 'pokemon';

  /// The code stored in `cards.language` and sent in `p_card_languages`.
  final String raw;

  /// Two-letter form used by the catalog language switch, mirroring
  /// `LANGUAGE_LABELS` in `lib/catalog/language.ts`.
  final String shortLabel;

  /// The catalog's name, as the card details chip shows it.
  final String labelId;

  /// The flag or logo the web serves for it (`/flags/cn.svg`), for a
  /// catalog the app has no bundled artwork for.
  final String? iconUrl;

  /// Whether the card scanner's index covers it. CN is not in it yet.
  final bool inScanner;

  /// Which TCG the catalog belongs to (`catalog_categories.game`): Pokémon
  /// has one catalog per language, Marvel Hero Rush and Riftbound one each.
  final String game;

  /// `catalog_categories.sort_order`: the order the web lists catalogs in,
  /// which also decides the order of the games.
  final int sortOrder;

  bool get isPokemon => game == pokemonGame;

  static const id = CardLanguage(
    raw: 'id',
    shortLabel: 'ID',
    labelId: 'Indonesia',
    iconUrl: '/flags/id.svg',
    inScanner: true,
    sortOrder: 1,
  );
  static const en = CardLanguage(
    raw: 'en',
    shortLabel: 'EN',
    labelId: 'English',
    iconUrl: '/flags/us.svg',
    inScanner: true,
    sortOrder: 2,
  );
  static const jp = CardLanguage(
    raw: 'jp',
    shortLabel: 'JP',
    labelId: 'Japan',
    iconUrl: '/flags/jp.svg',
    inScanner: true,
    sortOrder: 3,
  );
  static const cn = CardLanguage(
    raw: 'cn',
    shortLabel: 'CN',
    labelId: 'China',
    iconUrl: '/flags/cn.svg',
    sortOrder: 4,
  );

  /// The catalogs this build knows on its own, in the switch's order.
  static const builtIn = [id, en, jp, cn];

  static List<CardLanguage> _known = builtIn;

  /// The active catalogs, in order: the server's once loaded, else [builtIn].
  static List<CardLanguage> get known => _known;

  /// Adopts the server's list. An empty one is ignored: an app with nothing
  /// to switch between is worse than one on its built-in list.
  static void useServerList(List<CardLanguage> languages) {
    if (languages.isNotEmpty) _known = List.unmodifiable(languages);
  }

  @visibleForTesting
  static void resetKnown() => _known = builtIn;

  /// The catalog for [raw]: a known one, else one labelled with its own code.
  /// Missing defaults to Indonesian, the catalog every row had before
  /// `cards.language` existed.
  static CardLanguage fromRaw(String? raw) {
    final code = raw?.trim().toLowerCase() ?? '';
    if (code.isEmpty) return id;
    for (final language in [..._known, ...builtIn]) {
      if (language.raw == code) return language;
    }
    // Another TCG's catalogs are coded `<game>-<language>` (`mh-id`,
    // `rb-en`); Pokémon's are the bare language. Before the server's list
    // arrives that is the only hint of which game a code belongs to.
    final dash = code.indexOf('-');
    return CardLanguage(
      raw: code,
      shortLabel: (dash < 0 ? code : code.substring(dash + 1)).toUpperCase(),
      labelId: code.toUpperCase(),
      game: dash < 0 ? pokemonGame : code.substring(0, dash),
    );
  }

  /// A `catalog_categories` row.
  static CardLanguage? fromCatalogRow(Map<String, dynamic> row) {
    final code = (row['code'] as String?)?.trim().toLowerCase();
    if (code == null || code.isEmpty) return null;
    final label = (row['label'] as String?)?.trim();
    final name = (row['name'] as String?)?.trim();
    final game = (row['game'] as String?)?.trim().toLowerCase();
    return CardLanguage(
      raw: code,
      shortLabel: label == null || label.isEmpty ? code.toUpperCase() : label,
      labelId: name == null || name.isEmpty ? code.toUpperCase() : name,
      iconUrl: row['icon_url'] as String?,
      inScanner: row['in_scanner'] as bool? ?? false,
      game: game == null || game.isEmpty ? pokemonGame : game,
      sortOrder: (row['sort_order'] as num?)?.toInt() ?? 0,
    );
  }

  /// Same catalog, whichever list it came from.
  @override
  bool operator ==(Object other) => other is CardLanguage && other.raw == raw;

  @override
  int get hashCode => raw.hashCode;

  @override
  String toString() => 'CardLanguage($raw)';
}

/// One entry of a card's weakness/resistance (`details.weakness` /
/// `details.resistance` jsonb).
class TypeModifier {
  const TypeModifier({required this.type, required this.value});

  final PokemonType type;
  final String value;
}

/// `details.abilities[0]` — the web only ever renders the first ability
/// (`mapParsedCardDetailRow` in `lib/data/client.ts` takes `abilities[0]`).
class AbilityModel {
  const AbilityModel({required this.name, this.description});

  final String name;
  final String? description;
}

/// One entry of `details.attacks[]`.
class AttackModel {
  const AttackModel({
    required this.name,
    required this.cost,
    required this.damage,
    this.effect,
  });

  final String name;
  final List<PokemonType> cost;
  final String damage;
  final String? effect;
}

/// Category-specific fields folded out of the `cards.details` jsonb column.
class CardDetails {
  const CardDetails({
    this.hp,
    this.pokemonTypes = const [],
    this.evolutionStage,
    this.evolvesFrom,
    this.ability,
    this.effect,
    this.attacks = const [],
    this.weakness,
    this.resistance,
    this.retreatCost,
    this.trainerSubtype,
    this.energyType,
    this.pokedexNumber,
    this.pokedexHeight,
    this.pokedexWeight,
  });

  final int? hp;
  final List<PokemonType> pokemonTypes;
  final EvolutionStage? evolutionStage;
  final String? evolvesFrom;

  /// Pokemon ability (`details.abilities[0]`).
  final AbilityModel? ability;

  /// Rules text for Trainer/Energy cards (`details.effect`).
  final String? effect;
  final List<AttackModel> attacks;
  final TypeModifier? weakness;
  final TypeModifier? resistance;
  final int? retreatCost;
  final TrainerSubtype? trainerSubtype;
  final PokemonType? energyType;

  /// `details.pokedex.{number,height,weight}` — species stats shown in the
  /// card detail page's "Pokédex" section.
  final int? pokedexNumber;
  final String? pokedexHeight;
  final String? pokedexWeight;

  /// Decodes the `cards.details` jsonb column. Unrecognized/missing keys
  /// fall back to their defaults rather than throwing — a malformed field
  /// shouldn't blow up the whole card row.
  factory CardDetails.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const CardDetails();
    final cardType = json['card_type'] as String?;
    final weaknessJson = json['weakness'] as Map<String, dynamic>?;
    final resistanceJson = json['resistance'] as Map<String, dynamic>?;
    final attacksJson = json['attacks'] as List<dynamic>?;
    final pokedexJson = json['pokedex'] as Map<String, dynamic>?;
    final abilitiesJson = (json['abilities'] as List<dynamic>?)
        ?.whereType<Map<String, dynamic>>()
        .toList();
    final abilityJson = (abilitiesJson == null || abilitiesJson.isEmpty)
        ? null
        : abilitiesJson.first;
    final abilityName = abilityJson?['name'] as String?;

    return CardDetails(
      hp: json['hp'] as int?,
      pokemonTypes: pokemonTypesFromRaw(cardType),
      evolutionStage: EvolutionStageX.fromRaw(
        json['evolution_stage'] as String?,
      ),
      evolvesFrom: json['evolves_from'] as String?,
      ability: abilityName == null || abilityName.isEmpty
          ? null
          : AbilityModel(
              name: abilityName,
              description: abilityJson?['description'] as String?,
            ),
      effect: json['effect'] as String?,
      attacks: attacksJson == null
          ? const []
          : attacksJson
                .whereType<Map<String, dynamic>>()
                .map(
                  (a) => AttackModel(
                    name: a['name'] as String? ?? '',
                    cost: pokemonTypesFromRaw(
                      (a['energy_cost'] as List<dynamic>?)
                          ?.whereType<String>()
                          .join('/'),
                    ),
                    damage: a['damage'] as String? ?? '',
                    effect: a['description'] as String?,
                  ),
                )
                .toList(),
      weakness: weaknessJson == null
          ? null
          : pokemonTypeFromRaw(weaknessJson['type'] as String?) == null
          ? null
          : TypeModifier(
              type: pokemonTypeFromRaw(weaknessJson['type'] as String?)!,
              value: weaknessJson['modifier'] as String? ?? '',
            ),
      resistance: resistanceJson == null
          ? null
          : pokemonTypeFromRaw(resistanceJson['type'] as String?) == null
          ? null
          : TypeModifier(
              type: pokemonTypeFromRaw(resistanceJson['type'] as String?)!,
              value: resistanceJson['modifier'] as String? ?? '',
            ),
      retreatCost: json['retreat_cost'] as int?,
      trainerSubtype: TrainerSubtypeX.fromRaw(
        json['trainer_subtype'] as String?,
      ),
      energyType: pokemonTypeFromRaw(cardType),
      pokedexNumber: pokedexJson?['number'] as int?,
      pokedexHeight: pokedexJson?['height'] as String?,
      pokedexWeight: pokedexJson?['weight'] as String?,
    );
  }
}

/// A single Pokemon TCG card, mirroring `public.cards` in
/// `supabase/migrations/00000000000000_baseline.sql`.
class CardModel {
  const CardModel({
    required this.id,
    required this.category,
    required this.nameId,
    required this.expansionCode,
    required this.packSlug,
    required this.collectorNumber,
    required this.rarity,
    this.regulationMark,
    this.illustrator,
    this.language = CardLanguage.id,
    this.variant = 'normal',
    this.details = const CardDetails(),
    this.marketPrice,
    this.price7dAgo,
    this.priceSource,
    this.owned = 0,
    this.imageUrl,
    this.isCustom = false,
    this.categoryRaw,
    this.attributes = const {},
  });

  /// The stand-in for a custom listing: the seller's own title and first
  /// photo, with no catalog card behind it — so no number, set, language or
  /// page of its own. Lets every screen that draws a listing's `card` draw
  /// one without a second code path for the name and picture.
  const CardModel.custom({required String title, String? imageUrl})
    : this(
        id: 0,
        category: CardCategory.pokemon,
        nameId: title,
        expansionCode: '',
        packSlug: '',
        collectorNumber: '',
        rarity: null,
        imageUrl: imageUrl,
        isCustom: true,
      );

  /// [CardModel.custom] for a `listings` or `order_items` row of a custom
  /// listing, which carries its `title` and `photo_urls` in place of a
  /// `card_id`.
  factory CardModel.customFromRow(Map<String, dynamic> row) => CardModel.custom(
    title: row['title'] as String? ?? 'Listing custom',
    imageUrl: proxyImageUrl(
      ((row['photo_urls'] as List?) ?? const [])
          .whereType<String>()
          .firstOrNull,
    ),
  );

  final int id;
  final CardCategory category;
  final String nameId;
  final String expansionCode;
  final String packSlug;
  final String collectorNumber;
  final String? rarity;
  final String? regulationMark;
  final String? illustrator;
  final CardLanguage language;
  final String variant;
  final CardDetails details;
  final int? marketPrice;

  /// What [marketPrice] was a week ago, from the same price cache row.
  /// Null when the cache has no comparison to make — a card priced for the
  /// first time this week, or one priced off the order book.
  final int? price7dAgo;

  /// Which side of the book [marketPrice] came from.
  final CardPriceSource? priceSource;

  final int owned;

  /// CDN-resolved `cards.image_url` (see `proxyImageUrl`). Null for dummy
  /// (non-catalog) data, in which case UI falls back to a placeholder.
  final String? imageUrl;

  /// A custom listing's stand-in (see [CardModel.custom]) rather than a row
  /// of the catalog.
  final bool isCustom;

  /// `cards.category` as stored: for another TCG, its own first card type
  /// ("Character", "Unit"), which [category] can't hold.
  final String? categoryRaw;

  /// Another TCG's card data (`card_game_data.attributes`, which `details`
  /// mirrors): Marvel's power, level and colors, Riftbound's might and
  /// domains. Empty for Pokémon, whose data is [details].
  final Map<String, dynamic> attributes;

  /// The TCG the card belongs to — its catalog's game.
  String get game => language.game;

  /// Whether this is a Pokémon card, the only game [details] and
  /// [category] describe.
  bool get isPokemonGame => language.isPokemon;

  /// Convenience alias — most UI code just wants the display name.
  String get name => nameId;

  /// A sealed product rather than a single: no condition to grade, no place
  /// in a deck. Either signal is enough — a card built from a listing row
  /// carries only its id, one built from `cards` carries its category.
  bool get isSealed => category == CardCategory.sealed || isSealedCardId(id);

  /// Whether a grade belongs next to this card: a sealed product has none,
  /// and a custom listing is whatever its seller says it is.
  bool get hasCondition => !isSealed && !isCustom;

  /// The condition an order or listing of this card is written with: what
  /// the seller picked, or NM for a sealed product, whose picker is hidden.
  /// The `force_nm_condition_for_sealed` trigger stamps NM on listings and
  /// drafts anyway; sending it keeps bids and matching on the same level.
  CardCondition tradeCondition(CardCondition chosen) =>
      isSealed ? CardCondition.nm : chosen;

  /// The printing's finish as a tile prints it — "Holo Reverse",
  /// "Holo Master Ball" — or null for the plain print, which says nothing.
  /// Ports web's `VariantLabel` together with `formatVariantLabel`.
  ///
  /// Each finish is its own catalog row with the same name, number and art,
  /// so without this a set's reverse and its plain print are two identical
  /// tiles at different prices.
  String? get variantLabel {
    final raw = variant.trim();
    if (raw.isEmpty || raw.toLowerCase() == 'normal') return null;
    final titleCased = raw
        .split(RegExp(r'\s+'))
        .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
        .join(' ');
    return 'Holo $titleCased';
  }

  /// How far the market price has moved in the last week, as a percentage,
  /// or null when there is nothing to say.
  ///
  /// Mirrors web's `pricePct` in `components/card/card-item.tsx`: only a
  /// confirmed price — one built from actual sales — is compared. An ask or
  /// a bid is one person's number, so a week-on-week move in it would be a
  /// trend line drawn through a single listing.
  double? get priceChangePct {
    final now = marketPrice;
    final then = price7dAgo;
    if (priceSource != CardPriceSource.confirmed) return null;
    if (now == null || then == null || then <= 0) return null;
    return (now - then) / then * 100;
  }

  CardModel copyWith({int? owned, CardMarketPrice? price}) => CardModel(
    id: id,
    category: category,
    nameId: nameId,
    expansionCode: expansionCode,
    packSlug: packSlug,
    collectorNumber: collectorNumber,
    rarity: rarity,
    regulationMark: regulationMark,
    illustrator: illustrator,
    language: language,
    variant: variant,
    details: details,
    marketPrice: price?.price ?? marketPrice,
    price7dAgo: price?.price7dAgo ?? price7dAgo,
    priceSource: price?.source ?? priceSource,
    owned: owned ?? this.owned,
    imageUrl: imageUrl,
    isCustom: isCustom,
    categoryRaw: categoryRaw,
    attributes: attributes,
  );

  /// Maps a `cards` row (optionally with an embedded `expansions` join) as
  /// returned by Supabase, mirroring `mapCardRow` in
  /// `pokepedia-web/lib/data/client.ts`.
  factory CardModel.fromRow(Map<String, dynamic> row) {
    final expansionCode = row['expansion_code'] as String? ?? '';
    final rarityRaw = row['rarity'] as String?;
    final language = CardLanguage.fromRaw(row['language'] as String?);
    final gameCode = row['game_code'] as String?;
    // Another TCG's `details` is its own attributes, not Pokémon's fields:
    // read as Pokémon details it would turn up as HP and attacks that
    // aren't there — web's `mapParsedCardRow` skips it the same way.
    final otherGame = gameCode != null
        ? gameCode != CardLanguage.pokemonGame
        : !language.isPokemon;
    final rawDetails = row['attributes'] ?? row['details'];
    return CardModel(
      id: row['id'] as int,
      category: CardCategoryX.fromRaw(row['category'] as String?),
      nameId: row['name_id'] as String? ?? '',
      expansionCode: expansionCode,
      packSlug: expansionCode.toLowerCase(),
      collectorNumber: row['collector_number'] as String? ?? '',
      rarity: (rarityRaw == null || rarityRaw.isEmpty)
          ? 'Tanpa tanda'
          : rarityRaw,
      regulationMark: row['regulation_mark'] as String?,
      illustrator: row['illustrator'] as String?,
      language: language,
      variant: row['variant'] as String? ?? 'normal',
      details: otherGame
          ? const CardDetails()
          : CardDetails.fromJson(row['details'] as Map<String, dynamic>?),
      imageUrl: proxyImageUrl(row['image_url'] as String?),
      categoryRaw: row['category'] as String?,
      attributes: otherGame && rawDetails is Map
          ? rawDetails.cast<String, dynamic>()
          : const {},
    );
  }
}

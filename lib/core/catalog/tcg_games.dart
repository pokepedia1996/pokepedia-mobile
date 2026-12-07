import '../../shared/models/card_model.dart';
import '../config/app_config.dart';

/// What the app knows about each TCG on its own: the name it goes by and its
/// logo. Ports `GAME_ICONS` (`components/ui/game-icon.tsx`) and
/// `SHORT_GAME_NAMES` (`tcg-chips.tsx`) on the web.
///
/// The games themselves come from the server (`catalog_categories.game`), so
/// a game missing here still works: it shows its code and a letter tile.
class TcgGame {
  const TcgGame._();

  static const _names = {
    'pokemon': 'Pokémon',
    'riftbound': 'Riftbound',
    'marvel': 'Marvel Hero Rush',
    'marvel-hero-rush': 'Marvel Hero Rush',
    'onepiece': 'One Piece',
    'one-piece': 'One Piece',
  };

  static const _shortNames = {'marvel-hero-rush': 'Marvel', 'marvel': 'Marvel'};

  /// Absolute, or a path on the web app (resolved against [AppConfig.appUrl]).
  static const _logos = {
    'pokemon': 'https://cdn.pokepedia.id/tcg/logos/pokemon-en.png',
    'riftbound': '/tcg/riftbound.png',
    'marvel': 'https://cdn.pokepedia.id/tcg/logos/marvel-hero-rush-id.webp',
    'marvel-hero-rush':
        'https://cdn.pokepedia.id/tcg/logos/marvel-hero-rush-id.webp',
    'onepiece': '/tcg/onepiece-logo.png',
    'one-piece': '/tcg/onepiece-logo.png',
  };

  /// "Marvel Hero Rush" — web's `gameDisplayName`.
  static String displayName(String game) => _names[game] ?? game;

  /// "Marvel" — web's `gameShortName`, for chips and section titles.
  static String shortName(String game) =>
      _shortNames[game] ?? displayName(game);

  /// The game's logo as a URL the app can load, or null when it has none.
  static String? logoUrl(String game) => resolveWebUrl(_logos[game]);

  /// A web asset path (`/tcg/riftbound.png`) as a full URL on the web app.
  static String? resolveWebUrl(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (trimmed.startsWith('https://') || trimmed.startsWith('http://')) {
      return trimmed;
    }
    if (!trimmed.startsWith('/')) return null;
    return '${AppConfig.appUrl.replaceFirst(RegExp(r'/+$'), '')}$trimmed';
  }
}

extension CardLanguageTcg on CardLanguage {
  /// "Pokémon ID", "Marvel ID", "Riftbound EN" — web's `tcgLabel`. The bare
  /// code is ambiguous once two games share a language.
  String get tcgLabel => '${TcgGame.shortName(game)} $shortLabel';

  /// "Pokémon ID" with the game's full name — the "Pilih TCG" tile label.
  String get tcgDisplayName => '${TcgGame.displayName(game)} $shortLabel';

  /// What a compact chip shows: the code alone for Pokémon, whose flags
  /// already say which language, and the game's name with it for the rest.
  String get chipLabel => isPokemon ? shortLabel : tcgLabel;
}

/// One game and its catalogs, in the server's order — web's `CatalogGame`.
typedef CatalogGame = ({String game, List<CardLanguage> catalogs});

/// Catalogs grouped by game. Games come in the order their first catalog
/// does, catalogs keep their order inside each game — web's
/// `groupCatalogsByGame`.
List<CatalogGame> groupCatalogsByGame(List<CardLanguage> catalogs) {
  final byGame = <String, List<CardLanguage>>{};
  for (final catalog in catalogs) {
    byGame.putIfAbsent(catalog.game, () => []).add(catalog);
  }
  return [
    for (final entry in byGame.entries)
      (game: entry.key, catalogs: entry.value),
  ];
}

/// The codes of [game]'s catalogs that [preferred] includes, or all of the
/// game's catalogs when it includes none — web's `gameCatalogCodes`. A null
/// preference means every catalog.
List<String> gameCatalogCodes(
  List<CardLanguage> catalogs,
  String game,
  List<String>? preferred,
) {
  final codes = [
    for (final catalog in catalogs)
      if (catalog.game == game) catalog.raw,
  ];
  final inPreference = [
    for (final code in codes)
      if (preferred == null || preferred.contains(code)) code,
  ];
  return inPreference.isNotEmpty ? inPreference : codes;
}

/// The catalog to suggest for a game: its Indonesian one, then English,
/// Japanese, Chinese, else the first — web's `preferredCatalog`.
CardLanguage preferredCatalogOf(List<CardLanguage> catalogs) {
  for (final language in const ['id', 'en', 'jp', 'cn']) {
    for (final catalog in catalogs) {
      if (catalog.raw == language || catalog.raw.endsWith('-$language')) {
        return catalog;
      }
    }
  }
  return catalogs.first;
}

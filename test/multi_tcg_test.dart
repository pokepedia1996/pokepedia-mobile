import 'package:flutter_test/flutter_test.dart';
import 'package:pokepedia_mobile/core/catalog/game_filters.dart';
import 'package:pokepedia_mobile/core/catalog/tcg_games.dart';
import 'package:pokepedia_mobile/core/catalog/tcg_preference.dart';
import 'package:pokepedia_mobile/core/providers/catalog_language_provider.dart';
import 'package:pokepedia_mobile/shared/models/card_model.dart';

const _marvel = CardLanguage(
  raw: 'mh-id',
  shortLabel: 'ID',
  labelId: 'Indonesia',
  game: 'marvel-hero-rush',
  sortOrder: 10,
);
const _riftbound = CardLanguage(
  raw: 'rb-en',
  shortLabel: 'EN',
  labelId: 'English',
  game: 'riftbound',
  sortOrder: 20,
);

/// Ports of the web's multi-TCG domain rules
/// (`card-language-preference.ts`, `language.ts`, `game-filters.ts`).
void main() {
  const codes = ['id', 'en', 'jp', 'cn', 'mh-id', 'rb-en'];

  group('TCG preference', () {
    test('none or all of the catalogs means every catalog', () {
      expect(normalizeTcgPreference(codes, null), isNull);
      expect(normalizeTcgPreference(codes, const <String>[]), isNull);
      expect(normalizeTcgPreference(codes, codes), isNull);
      expect(normalizeTcgPreference(codes, 'id'), isNull);
    });

    test('keeps the active catalogs it names, in their order', () {
      expect(normalizeTcgPreference(codes, ['rb-en', 'gone', 'id']), [
        'id',
        'rb-en',
      ]);
      expect(normalizeTcgPreference(codes, ['BAD CODE!']), isNull);
    });

    test('the last catalog ticked stays ticked', () {
      expect(toggleTcgCatalog(codes, ['mh-id'], 'mh-id'), ['mh-id']);
      expect(toggleTcgCatalog(codes, ['id', 'mh-id'], 'id'), ['mh-id']);
      // Unticking one of "everything" leaves the rest.
      expect(toggleTcgCatalog(codes, null, 'cn'), [
        'id',
        'en',
        'jp',
        'mh-id',
        'rb-en',
      ]);
      // Ticking the last one left out is everything again.
      expect(
        toggleTcgCatalog(codes, ['id', 'en', 'jp', 'cn', 'mh-id'], 'rb-en'),
        isNull,
      );
    });

    test('adding a catalog keeps what was there', () {
      expect(addTcgCatalog(codes, ['id'], 'rb-en'), ['id', 'rb-en']);
      expect(addTcgCatalog(codes, ['id'], 'id'), ['id']);
    });

    test('a scope is a value: same catalogs, same query', () {
      expect(
        const CatalogScope(['id', 'mh-id']),
        CatalogScope(['id', 'mh-id']),
      );
      expect(const CatalogScope(['id']) == CatalogScope.all, isFalse);
      expect(CatalogScope.all.includes('rb-en'), isTrue);
      expect(const CatalogScope(['id']).includes('rb-en'), isFalse);
    });
  });

  group('catalogs and games', () {
    test('Pokémon first, then the other games in the server order', () {
      final ordered = orderCatalogLanguages([
        _riftbound,
        CardLanguage.en,
        _marvel,
        CardLanguage.cn,
        CardLanguage.id,
      ]);
      expect(ordered.map((c) => c.raw), ['id', 'cn', 'en', 'mh-id', 'rb-en']);
      expect(groupCatalogsByGame(ordered).map((g) => g.game), [
        'pokemon',
        'marvel-hero-rush',
        'riftbound',
      ]);
    });

    test('labels name the game once two games share a language', () {
      expect(CardLanguage.id.tcgLabel, 'Pokémon ID');
      expect(_marvel.tcgLabel, 'Marvel ID');
      expect(_marvel.tcgDisplayName, 'Marvel Hero Rush ID');
      expect(CardLanguage.en.chipLabel, 'EN');
      expect(_riftbound.chipLabel, 'Riftbound EN');
    });

    test('a catalog row carries its game', () {
      final row = CardLanguage.fromCatalogRow({
        'code': 'rb-en',
        'game': 'riftbound',
        'label': 'EN',
        'name': 'English',
        'sort_order': 20,
      });
      expect(row?.game, 'riftbound');
      expect(row?.isPokemon, isFalse);
      expect(row?.sortOrder, 20);
    });

    test('an unknown game-language code is read as that game', () {
      final unknown = CardLanguage.fromRaw('op-en');
      expect(unknown.game, 'op');
      expect(unknown.shortLabel, 'EN');
      expect(CardLanguage.fromRaw('kr').isPokemon, isTrue);
    });

    test("a game's catalogs within the preference, else all of them", () {
      final catalogs = [CardLanguage.id, CardLanguage.en, _marvel];
      expect(gameCatalogCodes(catalogs, 'pokemon', ['en', 'mh-id']), ['en']);
      expect(gameCatalogCodes(catalogs, 'pokemon', ['mh-id']), ['id', 'en']);
      expect(gameCatalogCodes(catalogs, 'pokemon', null), ['id', 'en']);
    });

    test('the suggested catalog of a game is its Indonesian one', () {
      expect(preferredCatalogOf([CardLanguage.en, CardLanguage.id]).raw, 'id');
      expect(preferredCatalogOf([_riftbound]).raw, 'rb-en');
    });
  });

  group('game filter configuration', () {
    final definition = GameFilterDefinition.fromJson({
      'key': 'level',
      'label': 'Level',
      'control': 'range',
      'valuePath': ['attributes', 'level'],
      'min': 1,
      'max': 6,
      'options': <Object>[],
    });

    test('a definition reads as the server sends it', () {
      expect(definition?.control, GameFilterControl.range);
      expect(definition?.valuePath, ['attributes', 'level']);
      expect(definition?.max, 6);
      expect(GameFilterDefinition.fromJson({'key': 'x'}), isNull);
      expect(
        GameFilterDefinition.fromJson({
          'key': 'rarity',
          'label': 'Rarity',
          'control': 'multiselect',
          'options': [
            {'value': 'normal', 'label': 'normal'},
          ],
        })?.options.single.label,
        'Normal',
      );
    });

    test('a simple catalog keeps only its short list', () {
      expect(isAvailableGameFilter('color', 'mh-id'), isTrue);
      expect(isAvailableGameFilter('level', 'mh-id'), isFalse);
      expect(isAvailableGameFilter('level', 'mh-en'), isTrue);
      expect(isAvailableGameFilter('price'), isFalse);
    });

    test('only active values are sent', () {
      expect(
        catalogFiltersToJson({
          'color': const OptionsFilterValue(['Red']),
          'domain': const OptionsFilterValue([]),
          'level': const RangeFilterValue(min: 2),
          'power': const RangeFilterValue(),
          'name': const TextFilterValue('  '),
        }),
        {
          'color': ['Red'],
          'level': {'min': 2, 'max': null},
        },
      );
    });

    test("several catalogs of a game merge into one section", () {
      const rarity = GameFilterDefinition(
        key: 'rarity',
        label: 'Rarity',
        control: GameFilterControl.multiselect,
        options: [GameFilterOption(value: 'R', label: 'R')],
      );
      final merged = GameFilterOptions.merge([
        const GameFilterOptions(
          definitions: [rarity],
          expansions: [
            GameExpansionOption(
              code: 'SV1',
              name: 'Scarlet',
              series: 'SV',
              catalogCode: 'id',
            ),
          ],
        ),
        const GameFilterOptions(
          definitions: [
            GameFilterDefinition(
              key: 'rarity',
              label: 'Rarity',
              control: GameFilterControl.multiselect,
              options: [
                GameFilterOption(value: 'R', label: 'R'),
                GameFilterOption(value: 'SAR', label: 'SAR'),
              ],
            ),
          ],
          expansions: [
            GameExpansionOption(
              code: 'sv1',
              name: 'Scarlet EN',
              series: 'SV',
              catalogCode: 'en',
            ),
          ],
        ),
      ]);
      expect(merged.definition('rarity')?.options.map((o) => o.value), [
        'R',
        'SAR',
      ]);
      expect(merged.expansions, hasLength(1));
    });
  });

  group('cards of another TCG', () {
    test("their details are the game's attributes, not Pokémon's", () {
      final card = CardModel.fromRow({
        'id': 9,
        'name_id': 'Spider-Man',
        'expansion_code': 'MH1',
        'collector_number': '001',
        'language': 'mh-id',
        'category': 'Character',
        'details': {
          'power': 3,
          'color': ['Merah'],
          'hp': 999,
        },
      });
      expect(card.isPokemonGame, isFalse);
      expect(card.game, 'mh');
      expect(card.categoryRaw, 'Character');
      expect(card.attributes['power'], 3);
      expect(card.details.hp, isNull);
    });

    test('a projection naming its game is believed over the code', () {
      final card = CardModel.fromRow({
        'id': 10,
        'name_id': 'Jinx',
        'expansion_code': 'OGN',
        'collector_number': '1',
        'language': 'rb-en',
        'game_code': 'riftbound',
        'attributes': {'might': 4},
        'details': {'might': 4},
      });
      expect(card.attributes['might'], 4);
    });

    test('a Pokémon card still reads its details', () {
      final card = CardModel.fromRow({
        'id': 1,
        'name_id': 'Pikachu',
        'expansion_code': 'SV1',
        'collector_number': '1',
        'language': 'id',
        'category': 'Pokemon',
        'details': {'hp': 60},
      });
      expect(card.isPokemonGame, isTrue);
      expect(card.details.hp, 60);
      expect(card.attributes, isEmpty);
    });
  });
}

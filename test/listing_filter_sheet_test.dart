import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pokepedia_mobile/core/theme/app_theme.dart';
import 'package:pokepedia_mobile/shared/models/card_model.dart';
import 'package:pokepedia_mobile/features/market/presentation/widgets/listing_filter_sheet.dart';
import 'package:pokepedia_mobile/features/market/usecase/market_notifier.dart';

import 'helpers/tcg_overrides.dart';

/// A storefront's filter used to offer condition and sort alone, where web's
/// storefront rail filters by type (with Trainer's subtypes), rarity,
/// condition, city and price. It is now the market's own sheet, pointed at
/// the store's counts, with each TCG's filters in a section of their own.
final _pokemonCounts = ListingFacets.fromJson({
  'categories': [
    {'value': 'Pokemon', 'count': 1532},
    {'value': 'Trainer', 'count': 373},
    {'value': 'Energy', 'count': 27},
  ],
  'trainerSubtypes': [
    {'value': 'Item', 'count': 135},
    {'value': 'Supporter', 'count': 146},
  ],
  'rarities': [
    {'value': 'SAR', 'count': 4},
  ],
});

final _facets = FutureProvider<MarketFacets>(
  (ref) async => MarketFacets(
    general: ListingFacets.fromJson({
      'conditions': [
        {'value': 'NM', 'count': 1800},
      ],
      'cities': [
        {'value': 'Kota Surabaya', 'count': 1900},
      ],
    }),
    byGame: {'pokemon': _pokemonCounts},
  ),
);

/// Two games' counts, from a server that counts them apart.
final _twoGames = FutureProvider<MarketFacets>(
  (ref) async => MarketFacets(
    byGame: {
      'pokemon': _pokemonCounts,
      'riftbound': ListingFacets.fromJson({
        'categories': [
          {'value': 'Unit', 'count': 12},
        ],
        'rarities': [
          {'value': 'Epic', 'count': 3},
        ],
      }),
    },
    multiGame: true,
  ),
);

const _riftbound = CardLanguage(
  raw: 'rb-en',
  shortLabel: 'EN',
  labelId: 'English',
  game: 'riftbound',
  sortOrder: 20,
);

Future<void> _open(
  WidgetTester tester, {
  required void Function(MarketFilters, MarketSort) onApply,
  bool storeMode = true,
  FutureProvider<MarketFacets>? facets,
  List<CardLanguage> catalogs = CardLanguage.builtIn,
}) async {
  tester.view.physicalSize = const Size(390 * 3, 2400 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: tcgOverrides(catalogs: catalogs),
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ListingFilterSheet(
            initial: const MarketFilters(),
            facets: facets ?? _facets,
            onApply: onApply,
            showWishlist: !storeMode,
            sortOptions: storeMode
                ? const [
                    MarketSort.createdDesc,
                    MarketSort.priceAsc,
                    MarketSort.priceDesc,
                  ]
                : const [],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a store gets web\'s storefront sections, with its counts', (
    tester,
  ) async {
    await _open(tester, onApply: (_, __) {});

    for (final section in [
      'Urutkan',
      'Filter khusus Pokémon',
      'Ekspansi',
      'Tipe Kartu',
      'Rarity',
      'Kondisi',
      'Harga (IDR)',
    ]) {
      expect(find.text(section), findsOneWidget, reason: section);
    }
    expect(find.text('1532'), findsOneWidget);
    expect(find.text('Supporter'), findsOneWidget);

    // Gone with web's multi-TCG rail: which catalogs show is the TCG
    // menu's job, and the bulk and verified switches went with it.
    expect(find.text('Bahasa'), findsNothing);
    expect(find.text('Feeds'), findsNothing);
    expect(find.text('Tipe Toko'), findsNothing);
    // One city only, so Lokasi has nothing to choose between.
    expect(find.text('Lokasi'), findsNothing);
    // A server counting all games as one can't narrow by product kind.
    expect(find.text('Produk'), findsNothing);
  });

  testWidgets('applying hands back the draft and the sort', (tester) async {
    MarketFilters? applied;
    MarketSort? sorted;
    await _open(
      tester,
      onApply: (filters, sort) {
        applied = filters;
        sorted = sort;
      },
    );

    await tester.tap(find.text('Supporter'));
    await tester.tap(find.text('Termurah'));
    await tester.pump();
    await tester.tap(find.text('Terapkan'));
    await tester.pumpAndSettle();

    // A subtype brings its category with it, as on web — in the Pokémon
    // section, where only Pokémon cards are narrowed.
    final pokemon = applied?.group('pokemon');
    expect(pokemon?.trainerSubtypes, {'Supporter'});
    expect(pokemon?.categories, contains('Trainer'));
    expect(sorted, MarketSort.priceAsc);
  });

  testWidgets('each TCG gets its own section and counts', (tester) async {
    MarketFilters? applied;
    await _open(
      tester,
      onApply: (filters, _) => applied = filters,
      storeMode: false,
      facets: _twoGames,
      catalogs: [...CardLanguage.builtIn, _riftbound],
    );

    expect(find.text('Filter khusus Pokémon'), findsOneWidget);
    expect(find.text('Filter khusus Riftbound'), findsOneWidget);
    expect(find.text('Unit'), findsOneWidget);
    expect(find.text('Produk'), findsWidgets);
    expect(find.text('Urutkan'), findsNothing);

    await tester.tap(find.text('Epic'));
    await tester.pump();
    await tester.tap(find.text('Terapkan'));
    await tester.pumpAndSettle();

    expect(applied?.group('riftbound').rarities, {'Epic'});
    expect(applied?.group('pokemon').isActive, isFalse);
  });
}

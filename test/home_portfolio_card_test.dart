import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pokepedia_mobile/core/providers/auth_provider.dart';
import 'package:pokepedia_mobile/core/theme/app_theme.dart';
import 'package:pokepedia_mobile/features/home/presentation/widgets/portfolio_game_split.dart';
import 'package:pokepedia_mobile/features/home/presentation/widgets/portfolio_value_section.dart';
import 'package:pokepedia_mobile/features/home/repository/models/portfolio_value.dart';
import 'package:pokepedia_mobile/features/home/usecase/portfolio_value_notifier.dart';
import 'package:pokepedia_mobile/features/portfolio/repository/models/collection_page.dart';
import 'package:pokepedia_mobile/shared/models/card_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Beranda's portfolio card: shut on the figure and its move, open on the
/// chart and the top holdings, and the eye hiding every rupiah on it.
class _SignedIn extends AuthNotifier {
  @override
  Future<AppUser?> build() async =>
      const AppUser(id: 'me', email: 'me@example.com');
}

const _riftbound = CardLanguage(
  raw: 'rb-en',
  shortLabel: 'EN',
  labelId: 'Riftbound',
  game: 'riftbound',
);
const _marvel = CardLanguage(
  raw: 'mh-id',
  shortLabel: 'ID',
  labelId: 'Marvel Hero Rush',
  game: 'marvel',
);

PortfolioHolding _holding(
  String name,
  int price, {
  double? change,
  CardLanguage language = CardLanguage.jp,
  int quantity = 1,
}) => PortfolioHolding(
  cardId: name.length,
  name: name,
  collectorNumber: '137/103',
  expansionCode: 'ma2',
  rarity: 'SAR',
  packSlug: 'ma2',
  quantity: quantity,
  unitPrice: price,
  priceChangePct: change,
  language: language,
);

final _pokemonOnly = [
  _holding('Tauros', 96000, change: 0),
  _holding('Mega Charizard X ex', 2618499, change: -2.94),
  _holding('Pikachu ex', 412000, change: 1.8),
  _holding('Bulbasaur', 1000),
];

Future<void> _pump(
  WidgetTester tester, {
  List<PortfolioHolding>? holdings,
}) async {
  tester.view.physicalSize = const Size(430 * 3, 1400 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authProvider.overrideWith(_SignedIn.new),
        collectionSummaryProvider.overrideWith(
          (ref) async => const CollectionSummary(
            totalValue: 3600000,
            uniqueCount: 3,
            totalCount: 3,
            valueNow: 3600000,
            value7dAgo: 4000000,
          ),
        ),
        portfolioValueSeriesProvider.overrideWith(
          (ref) async => [
            PortfolioValuePoint(
              day: DateTime.utc(2026, 11, 13),
              value: 4000000,
            ),
            PortfolioValuePoint(
              day: DateTime.utc(2026, 11, 19),
              value: 3600000,
            ),
          ],
        ),
        portfolioHoldingsProvider.overrideWith(
          (ref) async => holdings ?? _pokemonOnly,
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: PortfolioValueSection()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('shut: the portfolio, its value and the move', (tester) async {
    await _pump(tester);

    expect(find.text('Portofolio Utama'), findsOneWidget);
    expect(find.text('Rp3.600.000'), findsOneWidget);
    expect(find.text('−Rp400.000 (10,0%)'), findsOneWidget);
    expect(find.byIcon(LucideIcons.trendingDown), findsOneWidget);
    // The chart and holdings wait for the toggle.
    expect(find.text('7H'), findsNothing);
    expect(find.text('Nilai tertinggi'), findsNothing);
  });

  testWidgets('open: the range switch and the three biggest holdings', (
    tester,
  ) async {
    await _pump(tester);

    await tester.tap(find.byIcon(LucideIcons.chevronDown).last);
    await tester.pumpAndSettle();

    expect(find.text('7H'), findsOneWidget);
    expect(find.text('MAX'), findsOneWidget);
    expect(find.text('Nilai tertinggi'), findsOneWidget);
    expect(find.text('Lihat semua'), findsOneWidget);

    // Biggest first, three of them, priced a copy.
    final names = ['Mega Charizard X ex', 'Pikachu ex', 'Tauros'];
    final tops = [for (final n in names) tester.getTopLeft(find.text(n)).dy];
    expect(tops, orderedEquals([...tops]..sort()));
    expect(find.text('Bulbasaur'), findsNothing);
    expect(find.text('Rp2.618.499'), findsOneWidget);
    expect(find.text('−2,9%'), findsOneWidget);
    expect(find.text('+1,8%'), findsOneWidget);
    expect(find.text('+0,0%'), findsOneWidget);
    expect(find.text('137/103 · MA2 · SAR'), findsNWidgets(3));

    await tester.tap(find.byIcon(LucideIcons.chevronUp));
    await tester.pumpAndSettle();
    expect(find.text('Nilai tertinggi'), findsNothing);
  });

  testWidgets('the eye hides every rupiah figure, and remembers', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.byIcon(LucideIcons.chevronDown).last);
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(LucideIcons.eye));
    await tester.pumpAndSettle();

    expect(find.text('Rp3.600.000'), findsNothing);
    expect(find.text('Rp•••••••'), findsOneWidget);
    // The move keeps its direction and size, not its amount.
    expect(find.text('−10,0%'), findsOneWidget);
    expect(find.text('Rp2.618.499'), findsNothing);
    expect(find.text('Rp•••'), findsNWidgets(3));
    expect(find.byIcon(LucideIcons.eyeOff), findsOneWidget);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('pokepedia.home.hide-values.v1'), isTrue);
  });

  group('game split', () {
    test('biggest first, whole percents adding up to 100', () {
      final split = splitByGame([
        _holding('A', 2000000),
        _holding('B', 600000, language: _riftbound),
        _holding('C', 200000, quantity: 2, language: _marvel),
        _holding('D', 600000),
        _holding('Unpriced', 0, language: _marvel),
      ]);
      expect(
        [for (final s in split) s.game],
        ['pokemon', 'riftbound', 'marvel'],
      );
      expect([for (final s in split) s.value], [2600000, 600000, 400000]);
      // 72.2 / 16.7 / 11.1 — the remainder goes to the largest fraction.
      expect([for (final s in split) s.percent], [72, 17, 11]);
    });

    test('three even thirds still add up to 100', () {
      final split = splitByGame([
        _holding('A', 100),
        _holding('B', 100, language: _riftbound),
        _holding('C', 100, language: _marvel),
      ]);
      expect(split.fold(0, (sum, s) => sum + s.percent), 100);
    });

    test('nothing priced, nothing to split', () {
      expect(splitByGame([_holding('A', 0)]), isEmpty);
    });

    testWidgets('shut card shows each game and its share', (tester) async {
      await _pump(
        tester,
        holdings: [
          _holding('Mega Charizard X ex', 2600000),
          _holding('Lux', 800000, language: _riftbound),
          _holding('Spider-Man', 421266, language: _marvel),
        ],
      );

      expect(find.byType(PortfolioGameSplit), findsOneWidget);
      expect(find.text('Pokémon'), findsOneWidget);
      expect(find.text('Riftbound'), findsOneWidget);
      expect(find.text('Marvel'), findsOneWidget);
      expect(find.text('68%'), findsOneWidget);
      expect(find.text('21%'), findsOneWidget);
      expect(find.text('11%'), findsOneWidget);
      expect(find.byType(GameMark), findsNWidgets(3));
      // Three slices, each drawn at the bar's 6px height.
      for (final box in tester.widgetList<DecoratedBox>(
        find.descendant(
          of: find.byType(PortfolioGameSplit),
          matching: find.byType(DecoratedBox),
        ),
      )) {
        if ((box.decoration as BoxDecoration).borderRadius ==
            BorderRadius.circular(3)) {
          expect(tester.getSize(find.byWidget(box)).height, 6);
        }
      }
      // Legend in the bar's order, read left to right and then down — the
      // test font is wider than Urbanist, so here it wraps.
      final at = [
        for (final name in ['Pokémon', 'Riftbound', 'Marvel'])
          tester.getTopLeft(find.text(name)),
      ];
      for (var i = 1; i < at.length; i++) {
        final prev = at[i - 1];
        final here = at[i];
        expect(
          here.dy > prev.dy || (here.dy == prev.dy && here.dx > prev.dx),
          isTrue,
        );
      }
    });

    testWidgets('one priced game still shows, at 100%', (tester) async {
      await _pump(
        tester,
        holdings: [
          _holding('Mega Charizard X ex', 2600000),
          // Unpriced: no slice for Riftbound.
          _holding('Lux', 0, language: _riftbound),
        ],
      );
      expect(find.byType(GameMark), findsOneWidget);
      expect(find.text('Pokémon'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      expect(find.text('Riftbound'), findsNothing);

      // The bar itself is drawn, not just its legend: one full-width,
      // 6px-tall slice.
      final slice = find.descendant(
        of: find.byType(PortfolioGameSplit),
        matching: find.byType(DecoratedBox),
      );
      final size = tester.getSize(slice.first);
      expect(size.height, 6);
      expect(size.width, tester.getSize(find.byType(PortfolioGameSplit)).width);
    });

    testWidgets('nothing priced, no bar', (tester) async {
      await _pump(tester, holdings: [_holding('Lux', 0, language: _riftbound)]);
      expect(find.byType(GameMark), findsNothing);
    });
  });
}

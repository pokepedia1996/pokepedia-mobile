import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pokepedia_mobile/core/theme/app_theme.dart';
import 'package:pokepedia_mobile/features/home/presentation/widgets/recently_viewed_cards_section.dart';
import 'package:pokepedia_mobile/features/home/usecase/recently_viewed_cards.dart';
import 'package:pokepedia_mobile/shared/models/card_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Beranda's "Baru dilihat": the cards opened last, newest first, kept on
/// the device.
CardModel _card(int id, String name) => CardModel(
  id: id,
  category: CardCategory.pokemon,
  nameId: name,
  expansionCode: 'MA2',
  packSlug: 'ma2',
  collectorNumber: '137/103',
  rarity: 'Special Art Rare',
  // Short: the test font draws every glyph a full em wide, so a real
  // seven-figure price would overflow a 150px tile here and not on a phone.
  marketPrice: 9000,
);

Future<void> _settleStorage() => Future<void>.delayed(Duration.zero);

void main() {
  group('the list', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('newest first, a card seen again moves back to the front', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final ids = container.read(recentlyViewedCardIdsProvider.notifier);
      await _settleStorage();

      ids.record(1);
      ids.record(2);
      ids.record(1);
      expect(container.read(recentlyViewedCardIdsProvider), [1, 2]);
    });

    test('keeps the last 20', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final ids = container.read(recentlyViewedCardIdsProvider.notifier);
      await _settleStorage();

      for (var id = 1; id <= 25; id++) {
        ids.record(id);
      }
      final kept = container.read(recentlyViewedCardIdsProvider);
      expect(kept.length, RecentlyViewedCardIds.max);
      expect(kept.first, 25);
      expect(kept.last, 6);
    });

    test('survives a restart', () async {
      final first = ProviderContainer();
      first.read(recentlyViewedCardIdsProvider.notifier);
      await _settleStorage();
      first.read(recentlyViewedCardIdsProvider.notifier)
        ..record(7)
        ..record(9);
      await _settleStorage();
      first.dispose();

      final second = ProviderContainer();
      addTearDown(second.dispose);
      second.read(recentlyViewedCardIdsProvider);
      await _settleStorage();
      expect(second.read(recentlyViewedCardIdsProvider), [9, 7]);
    });
  });

  group('the section', () {
    Future<void> pump(WidgetTester tester, List<CardModel> cards) =>
        tester.pumpWidget(
          ProviderScope(
            overrides: [
              recentlyViewedCardsProvider.overrideWith((_) async => cards),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: const Scaffold(
                body: SingleChildScrollView(
                  child: RecentlyViewedCardsSection(),
                ),
              ),
            ),
          ),
        );

    testWidgets('shows the cards in order, each with a heart', (tester) async {
      await pump(tester, [
        _card(1, 'Mega Charizard X ex'),
        _card(2, 'Canyon Vanguard'),
      ]);
      await tester.pumpAndSettle();

      expect(find.text('Baru dilihat'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Mega Charizard X ex')).dx,
        lessThan(tester.getTopLeft(find.text('Canyon Vanguard')).dx),
      );
      expect(find.byKey(const ValueKey('recent-heart-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('recent-heart-2')), findsOneWidget);
    });

    testWidgets('nothing before a card has been opened', (tester) async {
      await pump(tester, const []);
      await tester.pumpAndSettle();
      expect(find.text('Baru dilihat'), findsNothing);
    });
  });
}

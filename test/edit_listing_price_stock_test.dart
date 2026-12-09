import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pokepedia_mobile/core/theme/app_theme.dart';
import 'package:pokepedia_mobile/features/seller/presentation/widgets/edit_listing_sheet.dart';
import 'package:pokepedia_mobile/features/seller/presentation/widgets/listing_card_tile.dart';
import 'package:pokepedia_mobile/features/seller/repository/models/seller_listing.dart';
import 'package:pokepedia_mobile/shared/models/card_condition.dart';
import 'package:pokepedia_mobile/shared/models/card_model.dart';

/// Bug report: "di app ga bisa rubah harga sama tambah stok". The card's
/// price and quantity looked editable but did nothing, and the only stock
/// action called restock_listing, which refuses every active listing.
SellerListing _listing({
  String status = 'open',
  int quantity = 2,
  int price = 50000,
  DateTime? expiresAt,
  DateTime? archivedAt,
}) => SellerListing(
  slug: '00000000-0000-4000-8000-000000000001',
  card: CardModel(
    id: 1,
    category: CardCategory.pokemon,
    nameId: 'Pikachu',
    expansionCode: 'CRZ',
    packSlug: 'crz',
    collectorNumber: '160/159',
    rarity: 'Secret Rare',
  ),
  price: price,
  condition: CardCondition.nm,
  quantity: quantity,
  qtyLocked: 0,
  status: status,
  acceptsOffers: false,
  autoRelist: false,
  viewCount: 0,
  createdAt: DateTime(2026, 12, 1),
  expiresAt: expiresAt ?? DateTime.now().add(const Duration(days: 10)),
  archivedAt: archivedAt,
);

/// Pumps a button that opens the sheet for [listing], taps it, and returns
/// a getter for what the sheet answered once it closes.
Future<ListingEdit? Function()> _openSheet(
  WidgetTester tester,
  SellerListing listing,
) async {
  ListingEdit? result;
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async =>
                result = await showEditListingSheet(context, listing),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return () => result;
}

void main() {
  group('which action a listing gets', () {
    test('an active listing is edited in place, not restocked', () {
      final l = _listing();
      expect(l.isEditable, isTrue);
      expect(l.canRestock, isFalse);
    });

    test('sold out or expired is restocked', () {
      expect(_listing(status: 'matched').canRestock, isTrue);
      expect(_listing(status: 'expired').canRestock, isTrue);
      final lapsed = _listing(
        expiresAt: DateTime.now().subtract(const Duration(days: 1)),
      );
      expect(lapsed.isEditable, isFalse);
      expect(lapsed.canRestock, isTrue);
    });

    test('archived gets neither', () {
      final l = _listing(archivedAt: DateTime(2026, 12, 2));
      expect(l.isEditable, isFalse);
      expect(l.canRestock, isFalse);
    });
  });

  group('the sheet', () {
    testWidgets('sends only what changed', (tester) async {
      final result = await _openSheet(tester, _listing());

      expect(find.text('Ubah harga & stok'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('edit-listing-quantity')),
        '5',
      );
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();

      expect(result(), (price: null, quantity: 5));
    });

    testWidgets('a new price is sent', (tester) async {
      final result = await _openSheet(tester, _listing());

      await tester.enterText(
        find.byKey(const ValueKey('edit-listing-price')),
        '45000',
      );
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();

      expect(result(), (price: 45000, quantity: null));
    });

    testWidgets('refuses a quantity over 99 and stays open', (tester) async {
      final result = await _openSheet(tester, _listing());
      await tester.enterText(
        find.byKey(const ValueKey('edit-listing-quantity')),
        '150',
      );
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();

      expect(find.text('Jumlah 1 sampai 99.'), findsOneWidget);
      expect(find.text('Ubah harga & stok'), findsOneWidget);
      expect(result(), isNull);
    });

    testWidgets('a sold-out listing asks only for the quantity', (
      tester,
    ) async {
      final result = await _openSheet(tester, _listing(status: 'matched'));

      expect(find.text('Tambah stok'), findsOneWidget);
      expect(find.byKey(const ValueKey('edit-listing-price')), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('edit-listing-quantity')),
        '3',
      );
      await tester.tap(find.text('Pasang lagi'));
      await tester.pumpAndSettle();

      expect(result(), (price: null, quantity: 3));
    });
  });

  testWidgets('tapping the card\'s price or quantity opens the editor', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            child: ListingCardTile(
              listing: _listing(),
              offerCount: 0,
              onToggleAutoRelist: (_) {},
              onToggleOffers: (_) {},
              onMenu: () {},
              onEditPriceAndStock: () => taps++,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('listing-tile-price')));
    await tester.tap(find.byKey(const ValueKey('listing-tile-quantity')));
    expect(taps, 2);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:pokepedia_mobile/features/seller/repository/models/seller_listing.dart';
import 'package:pokepedia_mobile/features/seller/repository/seller_repository.dart';

/// The Jual tab shows Buka Toko only to a brand-new seller, as web's
/// `isBrandNewSeller` does. A store name has no say: web lets a seller skip
/// it and shows their username instead.
void main() {
  test(
    'web parity: only the four seller buckets determine listing history',
    () {
      for (final bucket in ['active', 'inactive', 'archive', 'draft']) {
        final counts = parseSellerTabCounts({bucket: 1, 'total': 50});
        final total = counts.values.fold(0, (sum, n) => sum + n);
        expect(total, 1, reason: bucket);
        expect(
          isBrandNewSeller(
            sellerActive: false,
            listingTotal: total,
            itemsSold: 0,
          ),
          isFalse,
        );
      }
      expect(
        parseSellerTabCounts({'total': 50}).values.fold(0, (sum, n) => sum + n),
        0,
      );
    },
  );

  test('web parity for every combination of activity, listings and sales', () {
    for (final active in [false, true]) {
      for (final listings in [0, 1, 12]) {
        for (final sold in [0, 1, 12]) {
          expect(
            isBrandNewSeller(
              sellerActive: active,
              listingTotal: listings,
              itemsSold: sold,
            ),
            !active && listings == 0 && sold == 0,
          );
        }
      }
    }
  });

  bool brandNew({bool active = false, int listings = 0, int sold = 0}) =>
      isBrandNewSeller(
        sellerActive: active,
        listingTotal: listings,
        itemsSold: sold,
      );

  test('nothing set up yet is brand new', () {
    expect(brandNew(), isTrue);
  });

  test('an active seller has a store, name or no name', () {
    expect(brandNew(active: true), isFalse);
  });

  test('any listing or draft means a store', () {
    expect(brandNew(listings: 1), isFalse);
  });

  test('a past sale means a store, even with nothing listed now', () {
    expect(brandNew(sold: 3), isFalse);
  });
}

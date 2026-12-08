import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pokepedia_mobile/features/proposals/repository/proposals_repository.dart';
import 'package:pokepedia_mobile/features/cart/repository/models/checkout_deal.dart';
import 'package:pokepedia_mobile/features/orders/repository/models/pending_checkout.dart';

void main() {
  test('acceptance cannot report success without a payable external id', () {
    final repository = ProposalsRepository(
      SupabaseClient('http://localhost', 'anon'),
    );
    for (final response in [
      null,
      <String, dynamic>{},
      {'ok': true},
      {'external_id': ''},
    ]) {
      expect(repository.parseAcceptBidProposal(response).error, isNotNull);
    }
    final accepted = repository.parseAcceptBidProposal({
      'ok': true,
      'external_id': 'INV-BID-1',
    });
    expect(accepted.error, isNull);
    expect(accepted.externalId, 'INV-BID-1');
  });

  const storage = 'https://pub-61ccf1b9e1ab4037b28e968ea11d9d1f.r2.dev';
  final snapshot = <String, dynamic>{
    'seller_id': 'seller',
    'card_id': 42,
    'card_name': 'Lugia',
    'price': 300000,
    'quantity': 2,
    'condition': 'LP',
  };

  test('accepted bid snapshot art uses the same public CDN as web', () {
    final deal = CheckoutDeal.fromCartRow({
      'external_id': 'INV-BID-1',
      'cart_snapshot': [
        {...snapshot, 'card_image': '$storage/lugia.png'},
      ],
    })!;
    expect(deal.lines.single.imageUrl, 'https://cdn.pokepedia.id/lugia.png');
    expect(deal.subtotal, 600000);
    expect(deal.sellerId, 'seller');
  });

  test('missing catalog artwork falls back to an actual proposal photo', () {
    final line = CheckoutDealLine.fromSnapshot({
      ...snapshot,
      'card_image': ' ',
      'photos': [null, '', '$storage/copy.jpg'],
    });
    expect(line.imageUrl, 'https://cdn.pokepedia.id/copy.jpg');
    expect(line.subtotal, 600000);
  });

  test('legacy image field and empty snapshot are supported', () {
    expect(
      CheckoutDealLine.fromSnapshot({
        ...snapshot,
        'card_image': '',
        'card_image_url': '$storage/legacy.png',
      }).imageUrl,
      'https://cdn.pokepedia.id/legacy.png',
    );
    expect(CheckoutDealLine.fromSnapshot(snapshot).imageUrl, isNull);
  });

  test('enriching a combined ask line preserves the locked deal economics', () {
    final line =
        CheckoutDealLine.fromSnapshot({
          'ask_order_id': 9,
          'seller_id': 'seller',
          'price': 150000,
          'quantity': 3,
        }).withArtwork(
          cardId: 42,
          cardName: 'Lugia',
          imageUrl: 'https://cdn.pokepedia.id/lugia.png',
        );
    expect(line.askOrderId, 9);
    expect(line.cardId, 42);
    expect(line.cardName, 'Lugia');
    expect(line.imageUrl, isNotNull);
    expect(line.subtotal, 450000);
    expect(line.sellerId, 'seller');
  });

  test('catalog enrichment does not overwrite accepted snapshot artwork', () {
    final line =
        CheckoutDealLine.fromSnapshot({
          ...snapshot,
          'card_image': '$storage/accepted.png',
        }).withArtwork(
          cardName: 'New catalog name',
          imageUrl: 'https://cdn.pokepedia.id/new.png',
        );
    expect(line.cardName, 'Lugia');
    expect(line.imageUrl, 'https://cdn.pokepedia.id/accepted.png');
  });

  test('pending payment view uses the same proposal photo fallback', () {
    final checkout = pendingCheckoutFromCart({
      'id': 1,
      'external_id': 'INV-BID-1',
      'kind': 'bid',
      'cart_snapshot': [
        {
          ...snapshot,
          'photos': ['$storage/copy.jpg'],
        },
      ],
    });
    expect(checkout.items.single.imageUrl, 'https://cdn.pokepedia.id/copy.jpg');
  });
}

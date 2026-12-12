import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'pokepedia_api.dart';

/// The most card ids one `quotes` request carries — the server's cap.
const pricingQuoteChunk = 100;

/// Market prices, read through the web server instead of Supabase.
///
/// Price reads used to call the pricing RPCs directly with the anon key, which
/// left the database as an open back door around the server's rate limits. The
/// server now owns that path (`/api/app/pricing/*`): it identifies the caller
/// by bearer token, or by IP when signed out, and applies per-caller quotas.
///
/// Every method answers with the same rows the RPC did, so the existing
/// `fromRow` parsers are unchanged.
class PricingApi {
  PricingApi(this._api);

  final PokepediaApi _api;

  Future<List<Map<String, dynamic>>> _rows(
    String operation,
    Map<String, dynamic> body,
  ) async => _asRows((await _post(operation, body))['rows']);

  Future<Map<String, dynamic>> _post(
    String operation,
    Map<String, dynamic> body,
  ) => _api.postOptionalAuth('/api/app/pricing/$operation', body);

  /// `get_card_prices_by_ids`. Splits past the server's cap itself, so a
  /// caller with a long list need not.
  Future<List<Map<String, dynamic>>> quotes(List<int> ids) async {
    if (ids.isEmpty) return const [];
    final chunks = [
      for (var i = 0; i < ids.length; i += pricingQuoteChunk)
        ids.sublist(
          i,
          i + pricingQuoteChunk > ids.length
              ? ids.length
              : i + pricingQuoteChunk,
        ),
    ];
    final results = await Future.wait(
      chunks.map((chunk) => _rows('quotes', {'ids': chunk})),
    );
    return [for (final rows in results) ...rows];
  }

  /// `get_pack_card_prices` — every cached price in one expansion.
  Future<List<Map<String, dynamic>>> pack(String expansionCode) =>
      _rows('pack', {'expansionCode': expansionCode.toLowerCase()});

  /// `get_market_price_series`. The server serves at most a year, so a null
  /// [days] means 365 rather than "unbounded".
  Future<List<Map<String, dynamic>>> series(
    int cardId, {
    String? variantKey,
    int? days,
  }) => _rows('series', {
    'cardId': cardId,
    'variant': variantKey,
    'days': days ?? 365,
  });

  /// `get_card_sales`, with the total the history table pages against.
  Future<({List<Map<String, dynamic>> rows, int total})> sales(
    int cardId, {
    String? variantKey,
    int offset = 0,
    int limit = 20,
  }) async {
    final json = await _post('sales', {
      'cardId': cardId,
      'variant': variantKey,
      'offset': offset,
      'limit': limit,
    });
    final rows = _asRows(json['rows']);
    return (rows: rows, total: (json['total'] as num?)?.toInt() ?? rows.length);
  }
}

List<Map<String, dynamic>> _asRows(Object? rows) => rows is List
    ? [
        for (final row in rows)
          if (row is Map) Map<String, dynamic>.from(row),
      ]
    : const [];

final pricingApiProvider = Provider(
  (ref) => PricingApi(ref.watch(pokepediaApiProvider)),
);

final _perClient = Expando<PricingApi>();

/// The shared [PricingApi] for repositories that hold only a
/// [SupabaseClient] — one per client, so they do not each fetch their own
/// firewall key.
PricingApi pricingApiFor(SupabaseClient client) =>
    _perClient[client] ??= PricingApi(PokepediaApi(client));

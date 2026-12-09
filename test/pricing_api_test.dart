import 'package:flutter_test/flutter_test.dart';
import 'package:pokepedia_mobile/core/network/pokepedia_api.dart';
import 'package:pokepedia_mobile/core/network/pricing_api.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Records what the pricing client sends and answers from a script, so no
/// network and no Supabase session are involved.
class _FakeApi extends PokepediaApi {
  _FakeApi({this.error}) : super(SupabaseClient('http://localhost', 'anon'));

  final ApiException? error;
  final calls = <(String, Map<String, dynamic>)>[];

  @override
  Future<Map<String, dynamic>> postOptionalAuth(
    String path,
    Map<String, dynamic> body,
  ) async {
    calls.add((path, body));
    if (error != null) throw error!;
    return {
      'rows': [
        for (final id in (body['ids'] as List? ?? const []))
          {'card_id': id, 'price': 1000},
      ],
      'total': 42,
    };
  }
}

void main() {
  test('quotes splits past the server cap and keeps every row', () async {
    final api = _FakeApi();
    final rows = await PricingApi(
      api,
    ).quotes([for (var i = 1; i <= 250; i++) i]);

    expect(api.calls.length, 3);
    expect(api.calls.every((c) => c.$1 == '/api/app/pricing/quotes'), isTrue);
    expect(
      api.calls.every((c) => (c.$2['ids'] as List).length <= pricingQuoteChunk),
      isTrue,
    );
    expect(rows.length, 250);
  });

  test('quotes with no ids makes no request', () async {
    final api = _FakeApi();
    expect(await PricingApi(api).quotes(const []), isEmpty);
    expect(api.calls, isEmpty);
  });

  test('pack lowercases the code; series defaults to a year', () async {
    final api = _FakeApi();
    final pricing = PricingApi(api);
    await pricing.pack('SV3');
    await pricing.series(7);

    expect(api.calls[0].$1, '/api/app/pricing/pack');
    expect(api.calls[0].$2, {'expansionCode': 'sv3'});
    expect(api.calls[1].$2, {'cardId': 7, 'variant': null, 'days': 365});
  });

  test('sales carries the server total', () async {
    final page = await PricingApi(_FakeApi()).sales(7, offset: 20, limit: 20);
    expect(page.total, 42);
  });

  test('a rate-limited response surfaces as ApiRateLimitedException', () {
    final api = _FakeApi(
      error: const ApiRateLimitedException(
        'Terlalu banyak permintaan.',
        retryAfter: Duration(seconds: 9),
      ),
    );
    expect(
      PricingApi(api).pack('sv3'),
      throwsA(isA<ApiRateLimitedException>()),
    );
  });
}

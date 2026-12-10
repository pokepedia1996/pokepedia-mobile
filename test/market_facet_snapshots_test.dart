import 'package:flutter_test/flutter_test.dart';
import 'package:pokepedia_mobile/features/market/repository/models/listing_facets.dart';

Map<String, Object?> _row(String game, int count) => {
  'game': game,
  'payload': {
    'conditions': [
      {'value': 'NM', 'count': count},
    ],
    'rarities': [
      {'value': 'SR', 'count': count},
    ],
  },
};

void main() {
  test('sums general counts across catalogs and the rest per game', () {
    final facets = MarketFacets.fromSnapshots([
      _row('pokemon', 2),
      _row('pokemon', 3),
      _row('marvel', 4),
      // Not snapshotted yet: no counts, but the game keeps its section.
      {'game': 'riftbound', 'payload': null},
    ]);

    expect(facets.general.conditions.countOf('NM'), 9);
    expect(facets.byGame['pokemon']!.rarities.countOf('SR'), 5);
    expect(facets.byGame['marvel']!.rarities.countOf('SR'), 4);
    expect(facets.byGame['riftbound']!.rarities, isEmpty);
    expect(facets.multiGame, isTrue);
  });
}

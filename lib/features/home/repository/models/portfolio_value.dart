import '../../../../shared/models/card_model.dart';

/// One point on the collection-worth chart: what the whole portfolio was
/// worth at the close of [day].
class PortfolioValuePoint {
  const PortfolioValuePoint({required this.day, required this.value});

  final DateTime day;
  final int value;
}

/// The chart's timeline filter — `1H 7H 1B 3B 6B MAX`.
enum PortfolioRange {
  day(1, '1H'),
  week(7, '7H'),
  month(30, '1B'),
  quarter(90, '3B'),
  half(180, '6B'),
  max(null, 'MAX');

  const PortfolioRange(this.days, this.label);

  /// Null for [PortfolioRange.max] — no lower bound on the query.
  final int? days;
  final String label;

  static const fallback = PortfolioRange.month;
}

/// Which set of cards the header is valuing.
///
/// "Portofolio Utama" is the primary collection; the rest are
/// the user's saved lists, which is what the app already has that answers to
/// "portofolio yang dimau".
class PortfolioTarget {
  const PortfolioTarget({required this.name, this.listId});

  final String name;

  /// Null for the main collection.
  final String? listId;

  bool get isPrimary => listId == null;

  static const primary = PortfolioTarget(name: 'Utama');

  @override
  bool operator ==(Object other) =>
      other is PortfolioTarget && other.listId == listId;

  @override
  int get hashCode => listId.hashCode;
}

/// A card's contribution to the portfolio, for the "Nilai Tertinggi" list.
class PortfolioHolding {
  const PortfolioHolding({
    required this.cardId,
    required this.name,
    required this.collectorNumber,
    required this.expansionCode,
    required this.rarity,
    required this.packSlug,
    required this.quantity,
    required this.unitPrice,
    this.imageUrl,
    this.priceChangePct,
    this.language = CardLanguage.id,
  });

  final int cardId;
  final String name;
  final String collectorNumber;
  final String expansionCode;
  final String? rarity;
  final String packSlug;
  final int quantity;
  final int unitPrice;
  final String? imageUrl;

  /// The card's week-on-week move, from [CardModel.priceChangePct]. Null
  /// where there is nothing honest to say — the price has to be a confirmed
  /// one, built from actual sales, before a trend can be drawn through it.
  final double? priceChangePct;

  /// Which catalog's print it is, for the flag beside the set code.
  final CardLanguage language;

  /// What this line is worth — the number the row shows on the right.
  int get value => unitPrice * quantity;
}

/// One game's slice of the portfolio, for the bar under the headline.
class PortfolioGameShare {
  const PortfolioGameShare({
    required this.game,
    required this.value,
    required this.percent,
  });

  /// `catalog_categories.game` — `pokemon`, `riftbound`, `marvel`.
  final String game;
  final int value;

  /// Whole percent. The slices always add up to 100, so a small one can be
  /// 0 while still holding something.
  final int percent;
}

/// [holdings] split by game, biggest first, with whole percents that add up
/// to 100 (largest remainder, so rounding never shows 99% or 101%).
///
/// Unpriced holdings are worth nothing here and a game holding only those is
/// left out: a slice the bar can't size would only be a gap.
List<PortfolioGameShare> splitByGame(Iterable<PortfolioHolding> holdings) {
  final byGame = <String, int>{};
  for (final holding in holdings) {
    final value = holding.value;
    if (value <= 0) continue;
    final game = holding.language.game;
    byGame[game] = (byGame[game] ?? 0) + value;
  }
  final total = byGame.values.fold(0, (sum, v) => sum + v);
  if (total == 0) return const [];

  final games = byGame.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final exact = [for (final e in games) e.value * 100 / total];
  final percents = [for (final p in exact) p.floor()];
  var left = 100 - percents.fold(0, (sum, p) => sum + p);
  final byRemainder = List.generate(
    games.length,
    (i) => i,
  )..sort((a, b) => (exact[b] - percents[b]).compareTo(exact[a] - percents[a]));
  for (final i in byRemainder) {
    if (left == 0) break;
    percents[i]++;
    left--;
  }

  return [
    for (final (i, e) in games.indexed)
      PortfolioGameShare(game: e.key, value: e.value, percent: percents[i]),
  ];
}

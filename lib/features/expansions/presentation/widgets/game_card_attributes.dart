import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_radius.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../shared/models/card_model.dart';

/// Another TCG's card data on its detail page — ports
/// `features/card-detail/ui/components/catalog/game-card-attributes.tsx`:
/// Marvel Hero Rush's effect, colors, level, attack range and traits;
/// Riftbound's ability, energy and power costs, domains and tags.
///
/// A game web has no layout for shows nothing, as on web.
class GameCardAttributes extends StatelessWidget {
  const GameCardAttributes({super.key, required this.card});

  final CardModel card;

  @override
  Widget build(BuildContext context) {
    final marvel = isMarvelGame(card.game);
    final riftbound = card.game == 'riftbound';
    if (!marvel && !riftbound) return const SizedBox.shrink();

    final a = card.attributes;
    final effect = attributeText(a['effect']) ?? attributeText(a['text']);
    final prefix = marvel && effect != null
        ? _keywordPrefix.firstMatch(effect)?.group(0)
        : null;
    final keywords = prefix == null
        ? const <String>[]
        : [
            for (final match in RegExp(
              r'\[[^\]]+\]|\([^)]+\)',
            ).allMatches(prefix))
              match.group(0)!.substring(1, match.group(0)!.length - 1),
          ];
    final effectText = prefix != null
        ? effect!.substring(prefix.length).trim()
        : effect;
    final tags = attributeValues(marvel ? a['traits'] : a['tags']);
    final colors = attributeValues(a['color'] ?? a['colors']);
    final domains = attributeValues(a['domains']);
    final stats = marvel
        ? [
            _Stat(
              label: 'Warna',
              value: colors.isEmpty ? null : colors.join(' · '),
              symbols: [for (final c in colors) _Symbol(value: c)],
            ),
            _Stat(label: 'Level', value: attributeText(a['level'])),
            _Stat(
              label: 'Attack Range',
              value: attributeText(a['attack_range']),
            ),
          ]
        : [
            _Stat(label: 'Energy', value: attributeText(a['energy_cost'])),
            _Stat(
              label: 'Power',
              value: attributeText(a['power_cost']),
              symbols: [
                for (final d in domains) _Symbol(value: d, domain: true),
              ],
            ),
            _Stat(
              label: 'Domain',
              value: domains.isEmpty ? null : domains.join(' · '),
              symbols: [
                for (final d in domains) _Symbol(value: d, domain: true),
              ],
            ),
          ];
    final shownStats = [
      for (final stat in stats)
        if (stat.value != null) stat,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (effectText != null && effectText.isNotEmpty || keywords.isNotEmpty)
          _Section(
            title: marvel ? 'Efek' : 'Kemampuan',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (keywords.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [for (final k in keywords) _Keyword(label: k)],
                    ),
                  ),
                if (effectText != null && effectText.isNotEmpty)
                  Text(
                    effectText,
                    style: AppTypography.bodySm(context.mutedForeground),
                  ),
              ],
            ),
          ),
        if (shownStats.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                for (final (i, stat) in shownStats.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(child: stat),
                ],
              ],
            ),
          ),
        if (tags.isNotEmpty)
          _Section(
            title: marvel ? 'Trait' : 'Tag',
            child: Text(
              tags.join(' · '),
              textAlign: TextAlign.center,
              style: AppTypography.bodySmSemibold(context.appColors.onSurface),
            ),
          ),
      ],
    );
  }

  /// Marvel effects open with their keywords: `[RUSH] (ATK/DEF) ...`.
  static final _keywordPrefix = RegExp(
    r'^(?:\[[A-Z][A-Z· -]*\]\s*(?:\([A-Z/ ]+\))?\s*)+',
  );
}

/// The headline stat beside a non-Pokémon card's name — web's
/// `GameCardSummaryStat`: Marvel's "POWER 3", Riftbound's "MIGHT 4", with
/// the card's colors or domains as dots. Null for any other game.
class GameCardSummaryStat extends StatelessWidget {
  const GameCardSummaryStat({super.key, required this.card});

  final CardModel card;

  static bool shows(CardModel card) {
    final marvel = isMarvelGame(card.game);
    if (!marvel && card.game != 'riftbound') return false;
    return attributeText(
          marvel ? card.attributes['power'] : card.attributes['might'],
        ) !=
        null;
  }

  @override
  Widget build(BuildContext context) {
    if (!shows(card)) return const SizedBox.shrink();
    final marvel = isMarvelGame(card.game);
    final a = card.attributes;
    final value = attributeText(marvel ? a['power'] : a['might'])!;
    final symbols = attributeValues(
      marvel ? (a['color'] ?? a['colors']) : a['domains'],
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${marvel ? 'POWER' : 'MIGHT'} $value',
          style: AppTypography.h3(context.appColors.primary),
        ),
        for (final symbol in symbols) ...[
          const SizedBox(width: 4),
          _Symbol(value: symbol, domain: !marvel),
        ],
      ],
    );
  }
}

bool isMarvelGame(String game) =>
    game == 'marvel-hero-rush' || game == 'marvel';

/// A text attribute, or a number as text; null when absent or blank.
String? attributeText(Object? value) {
  if (value is String) return value.trim().isEmpty ? null : value.trim();
  if (value is num) return value % 1 == 0 ? '${value.toInt()}' : '$value';
  return null;
}

/// One value or a list of them, as text.
List<String> attributeValues(Object? value) => [
  for (final item in value is List ? value : [value])
    if (attributeText(item) case final text?) text,
];

const _marvelColors = {
  'Merah': Color(0xFFD7262C),
  'Red': Color(0xFFD7262C),
  'Kuning': Color(0xFFE8B416),
  'Yellow': Color(0xFFE8B416),
  'Biru': Color(0xFF3488CC),
  'Blue': Color(0xFF3488CC),
  'Hijau': Color(0xFF3D9467),
  'Green': Color(0xFF3D9467),
  'Ungu': Color(0xFF7A3E9D),
  'Purple': Color(0xFF7A3E9D),
  'Oranye': Color(0xFFE78C18),
  'Orange': Color(0xFFE78C18),
};

const _domainColors = {
  'Chaos': Color(0xFF7A3E9D),
  'Fury': Color(0xFFC9443C),
  'Calm': Color(0xFF4C9B71),
  'Mind': Color(0xFF3784B5),
  'Body': Color(0xFFDF8C30),
  'Order': Color(0xFFC29F40),
};

/// A color or domain as a dot — web's `SymbolDot`.
class _Symbol extends StatelessWidget {
  const _Symbol({required this.value, this.domain = false});

  final String value;
  final bool domain;

  @override
  Widget build(BuildContext context) {
    final color = (domain ? _domainColors : _marvelColors)[value];
    if (color == null) return const SizedBox.shrink();
    return Tooltip(
      message: value,
      child: Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.black.withValues(alpha: 0.1)),
        ),
        child: domain
            ? const Icon(LucideIcons.sparkle, size: 10, color: Colors.white)
            : null,
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.label,
    required this.value,
    this.symbols = const [],
  });

  final String label;
  final String? value;
  final List<Widget> symbols;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      decoration: BoxDecoration(
        color: colors.secondary,
        border: Border.all(color: context.borderColor),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        children: [
          Text(
            label.toUpperCase(),
            textAlign: TextAlign.center,
            style: AppTypography.badge(context.mutedForeground),
          ),
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 4,
            children: [
              ...symbols,
              Text(
                value ?? '',
                textAlign: TextAlign.center,
                style: AppTypography.bodySmSemibold(colors.onSurface),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: AppTypography.bodySmSemibold(colors.onSurface)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: colors.secondary,
              border: Border.all(color: context.borderColor),
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: child,
          ),
        ],
      ),
    );
  }
}

class _Keyword extends StatelessWidget {
  const _Keyword({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppRadius.full),
      ),
      child: Text(label, style: AppTypography.badge(colors.primary)),
    );
  }
}

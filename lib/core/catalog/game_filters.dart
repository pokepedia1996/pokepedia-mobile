import 'package:flutter/foundation.dart';

/// The filters a game offers, as the server configures them — ports
/// `features/catalog/domain/game-filters.ts`.
///
/// `get_catalog_filter_options(p_catalog_code)` returns them, one definition
/// per filter: a key, a label, and a control (pick several, a numeric range,
/// or free text). A new game's filters are rows on the server, not code here.
enum GameFilterControl { multiselect, range, text }

@immutable
class GameFilterOption {
  const GameFilterOption({required this.value, required this.label});

  /// Sent back to the server.
  final String value;
  final String label;

  @override
  bool operator ==(Object other) =>
      other is GameFilterOption && other.value == value && other.label == label;

  @override
  int get hashCode => Object.hash(value, label);
}

@immutable
class GameFilterDefinition {
  const GameFilterDefinition({
    required this.key,
    required this.label,
    required this.control,
    this.valuePath = const [],
    this.min,
    this.max,
    this.options = const [],
  });

  final String key;
  final String label;
  final GameFilterControl control;

  /// Where the value sits in a card (`['attributes', 'level']`).
  final List<String> valuePath;

  /// A range's bounds, when the game has them.
  final num? min;
  final num? max;

  /// A multiselect's choices, in display order.
  final List<GameFilterOption> options;

  static GameFilterDefinition? fromJson(Object? json) {
    if (json is! Map) return null;
    final key = json['key'];
    final label = json['label'];
    final control = switch (json['control']) {
      'multiselect' => GameFilterControl.multiselect,
      'range' => GameFilterControl.range,
      'text' => GameFilterControl.text,
      _ => null,
    };
    if (key is! String || label is! String || control == null) return null;
    return GameFilterDefinition(
      key: key,
      label: label,
      control: control,
      valuePath: [
        for (final part in (json['valuePath'] as List?) ?? const [])
          if (part is String) part,
      ],
      min: json['min'] as num?,
      max: json['max'] as num?,
      options: [
        for (final option in (json['options'] as List?) ?? const [])
          if (option is Map &&
              option['value'] is String &&
              option['label'] is String)
            GameFilterOption(
              value: option['value'] as String,
              // The server lowercases "normal" for some games; web capitalises
              // it back so the list reads evenly.
              label: (option['label'] as String).toLowerCase() == 'normal'
                  ? 'Normal'
                  : option['label'] as String,
            ),
      ],
    );
  }

  String labelOf(String value) {
    for (final option in options) {
      if (option.value == value) return option.label;
    }
    return value;
  }
}

/// Filters web no longer offers anywhere (`REMOVED_CATALOG_FILTER_KEYS`).
const _removedFilterKeys = {'price', 'has_listing', 'finish', 'text_language'};

/// Catalogs whose filters web keeps to a short list
/// (`SIMPLE_GAME_FILTER_KEYS`).
const _simpleFilterKeys = {
  'rb-en': {'rarity', 'card_type', 'domain', 'product_kind'},
  'mh-id': {'rarity', 'card_type', 'color', 'product_kind'},
};

bool isAvailableGameFilter(String key, [String? catalogCode]) {
  if (_removedFilterKeys.contains(key)) return false;
  final simple = catalogCode == null ? null : _simpleFilterKeys[catalogCode];
  return simple == null || simple.contains(key);
}

/// One filter's value: some options, a range, or text — web's
/// `CatalogFilterValue`.
@immutable
sealed class CatalogFilterValue {
  const CatalogFilterValue();

  /// Whether it narrows anything; an inactive value is never sent.
  bool get isActive;

  Object toJson();
}

final class OptionsFilterValue extends CatalogFilterValue {
  const OptionsFilterValue(this.values);

  final List<String> values;

  @override
  bool get isActive => values.isNotEmpty;

  @override
  Object toJson() => [...values];

  @override
  bool operator ==(Object other) =>
      other is OptionsFilterValue &&
      setEquals(other.values.toSet(), values.toSet());

  @override
  int get hashCode => Object.hashAllUnordered(values);
}

final class RangeFilterValue extends CatalogFilterValue {
  const RangeFilterValue({this.min, this.max});

  final num? min;
  final num? max;

  @override
  bool get isActive => min != null || max != null;

  @override
  Object toJson() => {'min': min, 'max': max};

  @override
  bool operator ==(Object other) =>
      other is RangeFilterValue && other.min == min && other.max == max;

  @override
  int get hashCode => Object.hash(min, max);
}

final class TextFilterValue extends CatalogFilterValue {
  const TextFilterValue(this.text);

  final String text;

  @override
  bool get isActive => text.trim().isNotEmpty;

  @override
  Object toJson() => text.trim();

  @override
  bool operator ==(Object other) =>
      other is TextFilterValue && other.text == text;

  @override
  int get hashCode => text.hashCode;
}

/// A game's filters by key, active ones only.
typedef CatalogFilters = Map<String, CatalogFilterValue>;

Map<String, Object> catalogFiltersToJson(CatalogFilters filters) => {
  for (final entry in filters.entries)
    if (entry.value.isActive) entry.key: entry.value.toJson(),
};

/// One expansion a game's filter can pick.
@immutable
class GameExpansionOption {
  const GameExpansionOption({
    required this.code,
    required this.name,
    required this.series,
    required this.catalogCode,
  });

  final String code;
  final String name;
  final String series;
  final String catalogCode;
}

/// What a game's filter section offers: its configured filters and its
/// expansions, merged over the game's catalogs in scope — web's
/// `GameFilterOptions`.
@immutable
class GameFilterOptions {
  const GameFilterOptions({
    this.definitions = const [],
    this.expansions = const [],
  });

  static const empty = GameFilterOptions();

  final List<GameFilterDefinition> definitions;
  final List<GameExpansionOption> expansions;

  GameFilterDefinition? definition(String key) {
    for (final definition in definitions) {
      if (definition.key == key) return definition;
    }
    return null;
  }

  /// Several catalogs of one game as one section: the first catalog's
  /// definitions, each with every catalog's options, and every catalog's
  /// expansions once — web's `mergeCatalogOptions`.
  static GameFilterOptions merge(List<GameFilterOptions> list) {
    if (list.isEmpty) return empty;
    final definitions = [
      for (final definition in list.first.definitions)
        () {
          final options = <String, GameFilterOption>{};
          for (final catalog in list) {
            for (final option
                in catalog.definition(definition.key)?.options ?? const []) {
              options.putIfAbsent(option.value, () => option);
            }
          }
          return GameFilterDefinition(
            key: definition.key,
            label: definition.label,
            control: definition.control,
            valuePath: definition.valuePath,
            min: definition.min,
            max: definition.max,
            options: options.values.toList(),
          );
        }(),
    ];
    final expansions = <String, GameExpansionOption>{};
    for (final catalog in list) {
      for (final expansion in catalog.expansions) {
        expansions.putIfAbsent(expansion.code.toLowerCase(), () => expansion);
      }
    }
    return GameFilterOptions(
      definitions: definitions,
      expansions: expansions.values.toList(),
    );
  }
}

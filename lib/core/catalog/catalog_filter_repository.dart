import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../shared/models/card_model.dart';
import '../../shared/models/pack_model.dart';
import '../providers/supabase_provider.dart';
import 'game_filters.dart';
import 'tcg_games.dart';
import 'tcg_preference.dart';

/// Whether [error] says the server has no such function — PostgREST's
/// `PGRST202`, or Postgres' own `undefined_function` behind it.
///
/// The multi-TCG reads (`get_recent_marketplace_listings_v2`,
/// `get_market_filter_facets_v2`, `search_catalog_cards_scoped`,
/// `get_catalog_filter_options`) arrive with a backend release the app may
/// reach before. Each falls back to the read it replaces when this is true.
bool isMissingRpc(Object error) =>
    error is PostgrestException &&
    (error.code == 'PGRST202' || error.code == '42883');

/// Reads a catalog's filter configuration and expansions — web's
/// `fetchSearchFilterOptions`.
class CatalogFilterRepository {
  CatalogFilterRepository(this._client);

  final SupabaseClient _client;

  /// Null once the server has said it has no `get_catalog_filter_options`,
  /// so the app stops asking.
  static bool _configSupported = true;

  Future<GameFilterOptions> fetchCatalogOptions(String catalogCode) async {
    final (definitions, expansions) = await (
      _fetchDefinitions(catalogCode),
      _fetchExpansions(catalogCode),
    ).wait;
    return GameFilterOptions(definitions: definitions, expansions: expansions);
  }

  /// Whether the server has the per-game filter configuration at all —
  /// what decides between the multi-TCG search form and the Pokémon one.
  Future<bool> supportsGameFilters() async {
    if (!_configSupported) return false;
    try {
      await _client.rpc(
        'get_catalog_filter_options',
        params: {'p_catalog_code': CardLanguage.id.raw},
      );
      return true;
    } catch (e) {
      if (isMissingRpc(e)) _configSupported = false;
      return false;
    }
  }

  Future<List<GameFilterDefinition>> _fetchDefinitions(
    String catalogCode,
  ) async {
    if (!_configSupported) return const [];
    try {
      final data = await _client.rpc(
        'get_catalog_filter_options',
        params: {'p_catalog_code': catalogCode},
      );
      if (data is! Map) return const [];
      return [
        for (final raw in (data['definitions'] as List?) ?? const [])
          if (GameFilterDefinition.fromJson(raw) case final definition?)
            if (isAvailableGameFilter(definition.key, catalogCode)) definition,
      ];
    } catch (e) {
      if (isMissingRpc(e)) _configSupported = false;
      return const [];
    }
  }

  /// The catalog's expansions, newest first. Read through the columns every
  /// backend has (`language`, `name_id`), so the expansion filter works
  /// before the multi-TCG release too.
  Future<List<GameExpansionOption>> _fetchExpansions(String catalogCode) async {
    try {
      final rows = await _client
          .from('expansions')
          .select(
            'code, name_id, language, total_cards, series:series_id(name_id)',
          )
          .eq('language', catalogCode)
          .order('released_at', ascending: false);
      return [
        for (final row in rows)
          if (_hasCards(row))
            GameExpansionOption(
              code: row['code'] as String,
              name: row['name_id'] as String? ?? row['code'] as String,
              series:
                  PackModel.flattenSeriesEmbed(row['series'])?['name_id']
                      as String? ??
                  '',
              catalogCode: catalogCode,
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Riftbound EN lists sets before their cards are in; web hides those
  /// (`hasAvailableExpansionCards`), since picking one can only find nothing.
  static bool _hasCards(Map<String, dynamic> row) {
    if (row['code'] is! String) return false;
    if (row['language'] != 'rb-en') return true;
    return ((row['total_cards'] as num?) ?? 0) > 0;
  }
}

final catalogFilterRepositoryProvider = Provider(
  (ref) => CatalogFilterRepository(ref.read(supabaseClientProvider)),
);

/// Whether the server offers per-game filters; read once per session.
final gameFiltersSupportedProvider = FutureProvider<bool>(
  (ref) => ref.read(catalogFilterRepositoryProvider).supportsGameFilters(),
);

/// One catalog's options, kept for the session like web's
/// `catalogOptionsCache`: they change with a catalog import, not while
/// someone browses.
final catalogFilterOptionsProvider =
    FutureProvider.family<GameFilterOptions, String>(
      (ref, catalogCode) => ref
          .read(catalogFilterRepositoryProvider)
          .fetchCatalogOptions(catalogCode),
    );

/// A game's filter section options over its catalogs in [scope] — web's
/// `useGameFilterOptions` for one game.
final gameFilterOptionsProvider =
    FutureProvider.family<
      GameFilterOptions,
      ({String game, CatalogScope scope})
    >((ref, key) async {
      final catalogs = ref.watch(tcgPreferenceProvider).catalogs;
      final codes = gameCatalogCodes(catalogs, key.game, key.scope.codes);
      if (codes.isEmpty) return GameFilterOptions.empty;
      final list = await Future.wait([
        for (final code in codes)
          ref.watch(catalogFilterOptionsProvider(code).future),
      ]);
      return GameFilterOptions.merge(list);
    });

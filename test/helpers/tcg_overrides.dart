import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pokepedia_mobile/core/catalog/catalog_filter_repository.dart';
import 'package:pokepedia_mobile/core/catalog/game_filters.dart';
import 'package:pokepedia_mobile/core/catalog/tcg_preference.dart';
import 'package:pokepedia_mobile/core/providers/catalog_language_provider.dart';
import 'package:pokepedia_mobile/shared/models/card_model.dart';

/// The TCG preference and catalog providers pinned for a test: [catalogs]
/// active, [preference] chosen (null for every one), no server behind
/// either, and no per-game filter configuration.
List<Override> tcgOverrides({
  List<CardLanguage> catalogs = CardLanguage.builtIn,
  List<String>? preference,
  bool gameFilters = false,
  GameFilterOptions options = GameFilterOptions.empty,
}) => [
  catalogLanguagesProvider.overrideWith((ref) async => catalogs),
  tcgPreferenceStoreProvider.overrideWith(() => FixedTcgPreference(preference)),
  gameFiltersSupportedProvider.overrideWith((ref) async => gameFilters),
  gameFilterOptionsProvider.overrideWith((ref, key) async => options),
  // Ready at once, as the app is once the saved choice has been read: a
  // feed's first page goes out on its first build.
  catalogScopeProvider.overrideWithValue(CatalogScope(preference)),
];

/// A preference that is read already and saves nowhere.
class FixedTcgPreference extends TcgPreferenceNotifier {
  FixedTcgPreference(this.initial);

  final List<String>? initial;
  final saved = <List<String>?>[];

  @override
  TcgPreferenceStore build() =>
      TcgPreferenceStore(stored: initial, ready: true);

  @override
  Future<void> commit(TcgPreference next) async {
    saved.add(next);
    state = TcgPreferenceStore(stored: next, ready: true);
  }
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../shared/models/card_model.dart';
import '../providers/auth_provider.dart';
import '../providers/catalog_language_provider.dart';
import '../providers/supabase_provider.dart';

/// Which TCG catalogs the buyer wants to see: the "TCG" menu on Market and
/// Pencarian, and the "Pilih TCG" picker. Ports
/// `features/catalog/domain/card-language-preference.ts` and
/// `use-card-language-preference.ts` on the web.
///
/// It scopes the Market feed, the Toko tab, store pages, the home store feed
/// and card search. Null means every catalog, which is also what an empty
/// choice or a choice of all of them comes down to.
typedef TcgPreference = List<String>?;

final _codePattern = RegExp(r'^[a-z0-9-]{1,5}$');

/// [value] as a preference over the active [codes], in their order: null
/// when it names none of them or all of them — web's `normalizeCardLanguages`.
TcgPreference normalizeTcgPreference(List<String> codes, Object? value) {
  if (value is! List) return null;
  final wanted = {
    for (final item in value)
      if (item is String && _codePattern.hasMatch(item)) item,
  };
  final selected = [
    for (final code in codes)
      if (wanted.contains(code)) code,
  ];
  if (selected.isEmpty || selected.length == codes.length) return null;
  return selected;
}

/// The catalogs the preference shows — every one when it is null.
List<String> selectedTcgCatalogs(
  List<String> codes,
  TcgPreference preference,
) => preference ?? [...codes];

/// Ticks or unticks [code]. The last catalog left can't be unticked: an
/// empty choice would mean "everything", the opposite of what was asked.
TcgPreference toggleTcgCatalog(
  List<String> codes,
  TcgPreference preference,
  String code,
) {
  final selected = selectedTcgCatalogs(codes, preference);
  if (!selected.contains(code)) {
    return normalizeTcgPreference(codes, [...selected, code]);
  }
  if (selected.length == 1) return preference;
  return normalizeTcgPreference(codes, [
    for (final c in selected)
      if (c != code) c,
  ]);
}

TcgPreference addTcgCatalog(
  List<String> codes,
  TcgPreference preference,
  String code,
) => normalizeTcgPreference(codes, [
  ...selectedTcgCatalogs(codes, preference),
  code,
]);

/// What the stored choice is, before it is checked against the catalogs the
/// server currently lists (which may still be loading).
@immutable
class TcgPreferenceStore {
  const TcgPreferenceStore({this.stored, this.ready = false});

  /// As saved: a list of catalog codes, or null for every catalog.
  final List<String>? stored;

  /// Whether the saved choice has been read. Feeds wait for it, so they
  /// don't load everything and then load again a moment later.
  final bool ready;
}

/// Reads and saves the preference: on the account for a signed-in buyer
/// (`profiles_private.card_languages`, written through `set_card_languages`),
/// on the device for a guest — so it follows a buyer to the web, as it does
/// the other way round.
class TcgPreferenceNotifier extends Notifier<TcgPreferenceStore> {
  static const _deviceKey = 'pokepedia.card-languages.v1';

  /// The device's copy of a signed-in buyer's choice, with whose it is, so a
  /// feed can start on it while the account's is still being read — what
  /// web's `pokepedia-card-languages` cookie does.
  static const _accountKey = 'pokepedia.card-languages.account.v1';

  /// Saves run one after another: two in flight could land out of order and
  /// keep the older choice, as web's `saveCardLanguagePreference` notes.
  Future<void> _lastSave = Future.value();

  /// Bumped on every change, so a read that lands after one is dropped.
  int _version = 0;

  String? _userId;

  @override
  TcgPreferenceStore build() {
    _userId = ref.watch(authProvider.select((a) => a.valueOrNull?.id));
    // Once the session is known; a later token refresh changes neither of
    // these, so it doesn't send every feed back to its loader.
    final resolved = ref.watch(
      authProvider.select((a) => a.hasValue || a.hasError),
    );
    if (resolved) unawaited(_restore(_userId, ++_version));
    return const TcgPreferenceStore();
  }

  Future<void> _restore(String? userId, int version) async {
    List<String>? stored;
    if (userId != null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_accountKey);
        final saved = raw == null ? null : jsonDecode(raw) as Map;
        if (version != _version) return;
        if (saved?['owner'] == userId) {
          state = TcgPreferenceStore(
            stored: _codes(saved?['codes']),
            ready: true,
          );
        }
      } catch (_) {
        // No usable copy: wait for the account's.
      }
    }
    try {
      if (userId != null) {
        final row = await ref
            .read(supabaseClientProvider)
            .from('profiles_private')
            .select('card_languages')
            .eq('id', userId)
            .maybeSingle();
        stored = _codes(row?['card_languages']);
      } else {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_deviceKey);
        stored = raw == null ? null : _codes(jsonDecode(raw));
      }
    } catch (_) {
      // Unreadable: keep the device's copy, else show every catalog rather
      // than none.
      if (state.ready) return;
      if (version == _version) state = const TcgPreferenceStore(ready: true);
      return;
    }
    if (version != _version) return;
    if (!state.ready || !listEquals(state.stored, stored)) {
      state = TcgPreferenceStore(stored: stored, ready: true);
    }
    if (userId != null) await _remember(userId, stored);
  }

  Future<void> _remember(String userId, List<String>? codes) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _accountKey,
        jsonEncode({'owner': userId, 'codes': codes}),
      );
    } catch (_) {
      // Only costs the head start next launch.
    }
  }

  static List<String>? _codes(Object? value) => value is List
      ? [
          for (final item in value)
            if (item is String) item,
        ]
      : null;

  /// Saves [next]. Shown at once; a save the server refuses puts the old
  /// choice back and throws, for the caller to say so.
  Future<void> commit(TcgPreference next) async {
    final previous = state.stored;
    if (listEquals(previous, next)) return;
    final version = ++_version;
    state = TcgPreferenceStore(stored: next, ready: true);

    final userId = _userId;
    if (userId == null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (next == null) {
          await prefs.remove(_deviceKey);
        } else {
          await prefs.setString(_deviceKey, jsonEncode(next));
        }
      } catch (_) {
        // Kept for this session only.
      }
      return;
    }

    unawaited(_remember(userId, next));
    final save = _lastSave.then(
      (_) => ref
          .read(supabaseClientProvider)
          .rpc('set_card_languages', params: {'p_languages': next ?? []}),
    );
    _lastSave = save.then((_) {}, onError: (_) {});
    try {
      await save;
    } catch (_) {
      // A newer choice has already replaced this one: leave it be.
      if (version == _version) {
        state = TcgPreferenceStore(stored: previous, ready: true);
        unawaited(_remember(userId, previous));
      }
      rethrow;
    }
  }
}

final tcgPreferenceStoreProvider =
    NotifierProvider<TcgPreferenceNotifier, TcgPreferenceStore>(
      TcgPreferenceNotifier.new,
    );

/// The preference checked against the catalogs the server lists now.
@immutable
class TcgPreferenceView {
  const TcgPreferenceView({
    required this.catalogs,
    required this.preference,
    required this.ready,
  });

  /// Every active catalog, in the app's order.
  final List<CardLanguage> catalogs;

  /// Null for every catalog.
  final TcgPreference preference;
  final bool ready;

  List<String> get codes => [for (final c in catalogs) c.raw];

  bool get isAll => preference == null;

  /// The catalogs it shows, every one when [isAll].
  List<CardLanguage> get selected => [
    for (final catalog in catalogs)
      if (preference == null || preference!.contains(catalog.raw)) catalog,
  ];

  bool includes(String code) =>
      preference == null || preference!.contains(code);

  /// The games with at least one catalog shown, in the app's order.
  List<String> get games => {for (final c in selected) c.game}.toList();

  @override
  bool operator ==(Object other) =>
      other is TcgPreferenceView &&
      listEquals(other.catalogs, catalogs) &&
      listEquals(other.preference, preference) &&
      other.ready == ready;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(catalogs),
    preference == null ? null : Object.hashAll(preference!),
    ready,
  );
}

final tcgPreferenceProvider = Provider<TcgPreferenceView>((ref) {
  final catalogs = orderCatalogLanguages(
    ref.watch(catalogLanguagesProvider).valueOrNull ?? CardLanguage.known,
  );
  final store = ref.watch(tcgPreferenceStoreProvider);
  final codes = [for (final c in catalogs) c.raw];
  return TcgPreferenceView(
    catalogs: catalogs,
    preference: normalizeTcgPreference(codes, store.stored),
    ready: store.ready,
  );
});

/// The `p_card_languages` the Market, the Toko tab, store pages and the home
/// store feed send: null codes for every catalog — web's
/// `resolveMarketScope`.
///
/// Null itself until the saved choice and the server's catalog list are
/// both in, so a feed's first page is already the right one rather than
/// everything, then a reload. Synchronous, so a feed starts the moment it
/// can; [waitForCatalogScope] is the same for code that can wait.
final catalogScopeProvider = Provider<CatalogScope?>((ref) {
  final catalogsIn = ref.watch(
    catalogLanguagesProvider.select((c) => c.hasValue),
  );
  final view = ref.watch(tcgPreferenceProvider);
  if (!catalogsIn || !view.ready) return null;
  return CatalogScope(view.preference);
});

/// [catalogScopeProvider] once it has a value — for a `FutureProvider`, which
/// rebuilds when the scope changes since it watches it here.
Future<CatalogScope> watchCatalogScope(Ref ref) {
  final scope = ref.watch(catalogScopeProvider);
  return scope != null ? Future.value(scope) : Completer<CatalogScope>().future;
}

/// A preference as a query value: equal when it names the same catalogs, so
/// a provider keyed by it only refetches when the choice really changes.
@immutable
class CatalogScope {
  const CatalogScope(this.codes);

  static const all = CatalogScope(null);

  /// Null for every catalog.
  final List<String>? codes;

  bool includes(String code) => codes == null || codes!.contains(code);

  @override
  bool operator ==(Object other) =>
      other is CatalogScope && listEquals(other.codes, codes);

  @override
  int get hashCode => codes == null ? 0 : Object.hashAll(codes!);

  @override
  String toString() => 'CatalogScope(${codes?.join(',') ?? 'all'})';
}

/// The actions every TCG control shares: tick, add, or keep only one.
extension TcgPreferenceActions on WidgetRef {
  TcgPreferenceNotifier get _store => read(tcgPreferenceStoreProvider.notifier);

  Future<void> toggleTcgCatalog(String code) {
    final view = read(tcgPreferenceProvider);
    return _store.commit(toggleTcgCatalogIn(view, code));
  }

  Future<void> addTcgCatalog(String code) {
    final view = read(tcgPreferenceProvider);
    return _store.commit(addTcgCatalogIn(view, code));
  }

  /// "Pilih TCG": that catalog alone.
  Future<void> onlyTcgCatalog(String code) {
    final view = read(tcgPreferenceProvider);
    return _store.commit(normalizeTcgPreference(view.codes, [code]));
  }
}

TcgPreference toggleTcgCatalogIn(TcgPreferenceView view, String code) =>
    toggleTcgCatalog(view.codes, view.preference, code);

TcgPreference addTcgCatalogIn(TcgPreferenceView view, String code) =>
    addTcgCatalog(view.codes, view.preference, code);

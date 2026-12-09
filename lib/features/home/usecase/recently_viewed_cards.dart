import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/models/card_model.dart';
import '../../expansions/usecase/expansions_notifier.dart';

/// The catalog cards whose page was opened last, newest first — Beranda's
/// "Baru dilihat". Ports web's `useRecentlyViewedExpansionCards`: kept on
/// the device, up to 20, a card seen again moving back to the front.
///
/// Only ids are kept. The cards are read fresh when shown, so a price on
/// the row is today's, not the one from the day it was viewed.
class RecentlyViewedCardIds extends Notifier<List<int>> {
  static const max = 20;
  static const _key = 'pokepedia.recently-viewed-cards.v1';

  @override
  List<int> build() {
    unawaited(_restore());
    return const [];
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = [
        for (final raw in prefs.getStringList(_key) ?? const <String>[])
          if (int.tryParse(raw) case final id?) id,
      ];
      // A card opened before storage answered stays in front of the saved
      // ones rather than being overwritten by them.
      state = _merge(state, stored);
    } catch (_) {
      // Storage unreadable: the row starts empty and fills as cards open.
    }
  }

  /// Puts [cardId] at the front.
  void record(int cardId) {
    if (state.isNotEmpty && state.first == cardId) return;
    state = _merge([cardId], state);
    unawaited(_save());
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key, [for (final id in state) '$id']);
    } catch (_) {
      // Not saved: the row still shows it until the app closes.
    }
  }

  static List<int> _merge(List<int> first, List<int> then) => [
    ...{...first, ...then},
  ].take(max).toList();
}

final recentlyViewedCardIdsProvider =
    NotifierProvider<RecentlyViewedCardIds, List<int>>(
      RecentlyViewedCardIds.new,
    );

/// The recently viewed cards, priced, in viewing order. Empty before any.
final recentlyViewedCardsProvider = FutureProvider<List<CardModel>>((ref) {
  final ids = ref.watch(recentlyViewedCardIdsProvider);
  if (ids.isEmpty) return Future.value(const <CardModel>[]);
  return ref.read(expansionsRepositoryProvider).fetchCardsByIds(ids);
});

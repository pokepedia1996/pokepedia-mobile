import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/catalog_language_provider.dart';
import '../../../core/providers/supabase_provider.dart';
import '../../../shared/models/pack_model.dart';
import '../../../shared/utils/primary_collection.dart';
import '../../expansions/usecase/expansions_notifier.dart';
import '../../expansions/usecase/recently_viewed_provider.dart';
import '../repository/home_repository.dart';

final homeRepositoryProvider = Provider((ref) {
  return HomeRepository(
    ref.read(supabaseClientProvider),
    ref.read(expansionsRepositoryProvider),
  );
});

final recentlyViewedPacksProvider = FutureProvider<List<PackModel>>((ref) {
  final slugs = ref.watch(recentlyViewedSlugsProvider);
  final language = ref.watch(catalogLanguageProvider);
  return ref
      .read(homeRepositoryProvider)
      .fetchRecentlyViewed(slugs, language: language.raw);
});

final explorePacksProvider = FutureProvider<List<PackModel>>((ref) {
  final language = ref.watch(catalogLanguageProvider);
  return ref
      .read(homeRepositoryProvider)
      .fetchExplorePacks(language: language.raw);
});

/// Sets in "Jelajahi Rilis Terbaru".
const _latestReleaseCount = 8;

/// "Jelajahi Rilis Terbaru": the newest sets of every TCG, newest release
/// first — not only the catalog being browsed, so a new Riftbound or Marvel
/// set shows up for a reader browsing Pokémon.
final latestReleasesProvider = FutureProvider<List<PackModel>>((ref) async {
  final catalogs = await ref.watch(catalogLanguagesProvider.future);
  return ref
      .read(expansionsRepositoryProvider)
      .fetchLatestPacks(
        languages: [for (final c in catalogs) c.raw],
        limit: _latestReleaseCount,
      );
});

/// The key [latestReleaseOwnedProvider] files a set under. Its catalog as
/// well as its code: two catalogs can share a set code.
String latestReleaseKey(PackModel pack) => '${pack.language}/${pack.slug}';

/// How many cards of each latest release the main collection holds, keyed
/// by [latestReleaseKey]. Empty when signed out: the cards then show no progress at all,
/// rather than a 0/N that reads as the reader's own.
final latestReleaseOwnedProvider = FutureProvider<Map<String, int>?>((
  ref,
) async {
  final user = ref.watch(authProvider).valueOrNull;
  if (user == null) return null;
  final packs = await ref.watch(latestReleasesProvider.future);
  if (packs.isEmpty) return const {};
  final collectionId = await primaryCollectionId(
    ref.read(supabaseClientProvider),
    user.id,
  );
  if (collectionId == null) return const {};
  // One count per catalog: the sets come from several now.
  final byLanguage = <String, List<String>>{};
  for (final pack in packs) {
    byLanguage.putIfAbsent(pack.language, () => []).add(pack.slug);
  }
  final repository = ref.read(homeRepositoryProvider);
  final counts = await Future.wait([
    for (final MapEntry(key: language, value: slugs) in byLanguage.entries)
      repository
          .fetchOwnedCountsByExpansion(
            collectionId: collectionId,
            slugs: slugs,
            language: language,
          )
          .then(
            (owned) => {
              for (final e in owned.entries) '$language/${e.key}': e.value,
            },
          ),
  ]);
  return {for (final c in counts) ...c};
});

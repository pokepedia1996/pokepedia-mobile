import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../repository/models/my_reliability.dart';
import '../repository/models/seller_dashboard.dart';
import '../repository/seller_repository.dart';

/// The window the dashboard is showing. Ports the page's `DEFAULT_WINDOW`
/// of 30 days and the switcher above the metric cards.
final sellerWindowProvider = StateProvider<SellerWindow>(
  (ref) => SellerWindow.month,
);

final sellerIdentityProvider = FutureProvider<SellerIdentity>((ref) {
  final user = ref.watch(authProvider).valueOrNull;
  if (user == null) return const SellerIdentity();
  return ref.read(sellerRepositoryProvider).fetchIdentity();
});

/// The pauses before each retry of [hasStoreProvider]: two retries, so a
/// check gives up after about four seconds. Tests shorten them.
final hasStoreRetryDelaysProvider = Provider<List<Duration>>(
  (ref) => const [Duration(seconds: 1), Duration(seconds: 3)],
);

/// Whether the Jual tab opens on the dashboard or on Buka Toko.
///
/// It first runs at launch (Beranda's tasks watch it too), when the stored
/// session may carry a token that expired while the app was closed, or the
/// connection isn't up yet. A failure here used to be kept for the whole
/// session: Jual sat on "Gagal memuat status toko" until a manual retry.
/// So a failed check is retried, after refreshing an expired session, and a
/// check that still failed runs again once the client refreshes its token,
/// which it does on its own when the app comes back to the foreground.
final hasStoreProvider = FutureProvider<bool>((ref) async {
  final user = ref.watch(authProvider).valueOrNull;
  if (user == null) return false;
  final repo = ref.read(sellerRepositoryProvider);

  final refreshes = repo.tokenRefreshes.listen((_) {
    if (ref.state.hasError && !ref.state.isLoading) ref.invalidateSelf();
  });
  ref.onDispose(refreshes.cancel);

  final delays = ref.read(hasStoreRetryDelaysProvider);
  for (var attempt = 0; ; attempt++) {
    try {
      return await repo.hasStore();
    } catch (error) {
      debugPrint('hasStore attempt ${attempt + 1} failed: $error');
      if (attempt >= delays.length) rethrow;
      await Future<void>.delayed(delays[attempt]);
      await repo.refreshExpiredSession();
    }
  }
});

/// The seller's reliability over 90/30 days and the road to Top Seller.
/// Null when it can't be read; the dashboard then leaves the section out,
/// as web does, rather than drawing zeros that would read as a verdict.
final myReliabilityProvider = FutureProvider<MyReliability?>((ref) async {
  final user = ref.watch(authProvider).valueOrNull;
  if (user == null) return null;
  try {
    return await ref.read(sellerRepositoryProvider).fetchMyReliability();
  } catch (_) {
    return null;
  }
});

/// The dashboard payload for the selected window.
///
/// The web fetches the 30-day window server-side and refetches through
/// `/api/seller/dashboard?window=N` when the switcher changes; the app calls
/// the same RPC directly with `p_days`, which is both fewer moving parts and
/// the only option available — that route sits behind the edge challenge.
///
/// The rolling summary rows underneath always describe 90 days regardless of
/// the selected window, so they come from a second call, exactly as the page
/// does with its `perf90Res`.
final sellerDashboardProvider = FutureProvider<DashboardPayload?>((ref) async {
  final user = ref.watch(authProvider).valueOrNull;
  if (user == null) return null;

  final window = ref.watch(sellerWindowProvider);
  final repository = ref.read(sellerRepositoryProvider);

  final results = await Future.wait([
    repository.fetchPerformance(window.days),
    repository.fetchPerformance(SellerWindow.quarter.days),
  ]);

  final payload = results[0];
  if (payload == null) return null;

  final quarter = results[1];
  if (quarter == null) return payload;
  return payload.copyWith(
    summary: computeSummary(
      quarter.performance.dailyGmv,
      prev90: quarter.performance.prevGmv,
    ),
  );
});

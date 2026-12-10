import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pokepedia_mobile/core/providers/auth_provider.dart';
import 'package:pokepedia_mobile/features/seller/presentation/seller_dashboard_page.dart';
import 'package:pokepedia_mobile/features/seller/repository/seller_repository.dart';
import 'package:pokepedia_mobile/features/seller/usecase/seller_notifier.dart';
import 'package:pokepedia_mobile/shared/widgets/app_loader.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _me = AppUser(id: 'seller-1', email: 'seller@example.com');

class _Auth extends AuthNotifier {
  @override
  Future<AppUser?> build() async => _me;
}

/// Answers `hasStore` from [answers] in order: a bool, an error to throw, or
/// a future to wait on.
class _Repo extends SellerRepository {
  // No auto refresh: its timer outlives the tree in `testWidgets`.
  _Repo(this.answers)
    : super(
        SupabaseClient(
          'http://localhost:1',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );

  final List<Object> answers;
  int calls = 0;
  int refreshes = 0;
  final tokens = StreamController<void>.broadcast();

  @override
  Future<bool> hasStore() async {
    final answer = answers[calls++];
    if (answer is Future<bool>) return answer;
    if (answer is bool) return answer;
    throw answer;
  }

  @override
  Stream<void> get tokenRefreshes => tokens.stream;

  @override
  Future<void> refreshExpiredSession() async => refreshes++;
}

ProviderContainer _container(_Repo repo) {
  final container = ProviderContainer(
    overrides: [
      authProvider.overrideWith(_Auth.new),
      sellerRepositoryProvider.overrideWithValue(repo),
      hasStoreRetryDelaysProvider.overrideWithValue(const [
        Duration.zero,
        Duration.zero,
      ]),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<void> _signIn(ProviderContainer container) =>
    container.read(authProvider.future);

void main() {
  test('a failed check is retried after refreshing the session', () async {
    final repo = _Repo([Exception('JWT expired'), true]);
    final container = _container(repo);
    await _signIn(container);

    expect(await container.read(hasStoreProvider.future), isTrue);
    expect(repo.calls, 2);
    expect(repo.refreshes, 1);
  });

  test('gives up after the retries, then reruns on a token refresh', () async {
    final failure = Exception('offline');
    final repo = _Repo([failure, failure, failure, true]);
    final container = _container(repo);
    await _signIn(container);
    container.listen(hasStoreProvider, (_, __) {});

    await expectLater(
      container.read(hasStoreProvider.future),
      throwsA(same(failure)),
    );
    expect(repo.calls, 3);

    repo.tokens.add(null);
    await Future<void>.delayed(Duration.zero);
    expect(await container.read(hasStoreProvider.future), isTrue);
    expect(repo.calls, 4);
  });

  testWidgets('Coba lagi shows a loader while it retries', (tester) async {
    final failure = Exception('offline');
    final retry = Completer<bool>();
    // Coba lagi gets the same two automatic retries as the first check.
    final repo = _Repo([
      failure,
      failure,
      failure,
      retry.future,
      failure,
      failure,
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(_Auth.new),
          sellerRepositoryProvider.overrideWithValue(repo),
          hasStoreRetryDelaysProvider.overrideWithValue(const [
            Duration.zero,
            Duration.zero,
          ]),
        ],
        child: const MaterialApp(home: SellerDashboardPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Gagal memuat status toko'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('store-status-retry')));
    await tester.pump();
    expect(find.text('Gagal memuat status toko'), findsNothing);
    expect(find.byType(AppLoader), findsOneWidget);
    expect(repo.calls, 4);

    retry.completeError(failure);
    await tester.pumpAndSettle();
    expect(find.text('Gagal memuat status toko'), findsOneWidget);
    expect(repo.calls, 6);
  });
}

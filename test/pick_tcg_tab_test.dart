import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pokepedia_mobile/app/app.dart';
import 'package:pokepedia_mobile/app/router/app_router.dart';
import 'package:pokepedia_mobile/app/router/routes.dart';
import 'package:pokepedia_mobile/features/search/presentation/advanced_search_page.dart';
import 'package:pokepedia_mobile/features/search/presentation/pick_tcg_page.dart';
import 'package:pokepedia_mobile/shared/widgets/app_bottom_nav.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Pencarian asks for the TCG first, as web's nav link always opens `/tcg`:
/// from any tab, and again after a search was left open.
/// Runs a second of frames: enough for a route transition to finish, where
/// [WidgetTester.pumpAndSettle] would wait forever on the search page's
/// loader, which spins without a backend.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://localhost:54321',
      publishableKey: 'test-publishable-key',
    );
  });

  testWidgets('the Pencarian tab opens the TCG picker every time', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const PokepediaApp(),
      ),
    );
    await tester.pumpAndSettle();

    final tab = find.descendant(
      of: find.byType(AppBottomNav),
      matching: find.text('Pencarian'),
    );

    await tester.tap(tab);
    await tester.pumpAndSettle();
    expect(find.byType(PickTcgPage), findsOneWidget);
    expect(find.text('Mau lihat TCG apa?'), findsOneWidget);
    // The nav stays: the picker is the tab's own page.
    expect(find.byType(AppBottomNav), findsOneWidget);

    // The search page's loader spins without a backend, so from here on
    // the test pumps a fixed time instead of waiting to settle.
    // A search opened from elsewhere (a home tile) is left by switching tab…
    appRouter.go(Routes.search);
    await _frames(tester);
    expect(find.byType(AdvancedSearchPage), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AppBottomNav),
        matching: find.text('Beranda'),
      ),
    );
    await _frames(tester);

    // …and coming back asks for the TCG again rather than restoring it.
    await tester.tap(tab);
    await _frames(tester);
    expect(find.byType(PickTcgPage), findsOneWidget);
  });
}

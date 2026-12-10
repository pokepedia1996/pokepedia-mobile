import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pokepedia_mobile/app/app.dart';
import 'package:pokepedia_mobile/app/router/app_router.dart';
import 'package:pokepedia_mobile/app/router/routes.dart';
import 'package:pokepedia_mobile/features/expansions/presentation/card_detail_page.dart';
import 'package:pokepedia_mobile/features/expansions/presentation/pack_detail_page.dart';
import 'package:pokepedia_mobile/features/expansions/usecase/expansions_notifier.dart';
import 'package:pokepedia_mobile/features/search/presentation/advanced_search_page.dart';
import 'package:pokepedia_mobile/shared/models/pack_model.dart';
import 'package:pokepedia_mobile/shared/widgets/transparent_app_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A second of frames: the pages' loaders spin without a backend, so
/// [WidgetTester.pumpAndSettle] would never return.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

const _pack = PackModel(
  slug: 'sv1',
  name: 'Scarlet & Violet',
  mark: 'SV1',
  series: 'Scarlet & Violet',
  releaseDate: '2023-03-31',
  cardCount: 100,
);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://localhost:54321',
      publishableKey: 'test-publishable-key',
    );
  });

  testWidgets(
    'Back from a card returns to its expansion, even after navigation is '
    'rebuilt from the location',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          seriesGroupsProvider.overrideWith(
            (ref) async => const [
              SeriesGroup(series: 'Scarlet & Violet', packs: [_pack]),
            ],
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const PokepediaApp(),
        ),
      );
      await _frames(tester);

      appRouter.go(Routes.search);
      await _frames(tester);
      expect(find.byType(AdvancedSearchPage), findsOneWidget);

      // Into the expansion from Pencarian's list, as a reader does.
      await tester.tap(find.text('Scarlet & Violet').last);
      await _frames(tester);
      expect(find.byType(PackDetailPage), findsOneWidget);
      expect(
        appRouter.routerDelegate.currentConfiguration.uri.path,
        Routes.packDetail('sv1'),
      );

      // A card, as the expansion's grid opens it.
      appRouter.push(Routes.cardDetail('sv1', 7));
      await _frames(tester);
      expect(find.byType(CardDetailPage), findsOneWidget);

      await tester.tap(find.byType(CircularBackButton).last);
      await _frames(tester);
      expect(find.byType(CardDetailPage), findsNothing);
      expect(find.byType(PackDetailPage), findsOneWidget);

      // Navigation rebuilt from the location (the platform reporting the
      // route back) used to drop the expansion and land on the list.
      await tester.binding.handlePushRoute(
        appRouter.routeInformationProvider.value.uri.toString(),
      );
      await _frames(tester);
      expect(find.byType(PackDetailPage), findsOneWidget);
    },
  );
}

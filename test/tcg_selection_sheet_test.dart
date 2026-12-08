import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pokepedia_mobile/core/catalog/tcg_preference.dart';
import 'helpers/tcg_overrides.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pokepedia_mobile/shared/widgets/tcg_scope_button.dart';
import 'package:pokepedia_mobile/shared/models/card_model.dart';

void main() {
  testWidgets(
    'global preference stays unchanged until Apply, then empty means all',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: tcgOverrides(preference: ['id']),
          child: const MaterialApp(home: Scaffold(body: TcgScopeButton())),
        ),
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TcgScopeButton)),
      );
      await tester.tap(find.text('Preferensi TCG'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus semua'));
      await tester.pump();
      expect(container.read(tcgPreferenceProvider).preference, ['id']);
      await tester.tap(find.text('Terapkan'));
      await tester.pumpAndSettle();
      expect(container.read(tcgPreferenceProvider).isAll, true);
    },
  );

  testWidgets('clearing every checkbox is a draft until Apply', (tester) async {
    List<String>? applied;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TcgSelectionSheet(
            catalogs: CardLanguage.builtIn,
            initial: [CardLanguage.builtIn.first.raw],
            onApply: (draft) async {
              applied = draft;
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Hapus semua'));
    await tester.pump();
    expect(applied, isNull);
    expect(
      tester
          .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
          .every((c) => c.value == false),
      true,
    );
    await tester.tap(find.text('Terapkan'));
    await tester.pumpAndSettle();
    expect(applied, isEmpty);
  });
  testWidgets(
    'select all checks every active catalog without saving immediately',
    (tester) async {
      var saves = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TcgSelectionSheet(
              catalogs: CardLanguage.builtIn,
              initial: [],
              onApply: (_) async {
                saves++;
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Pilih semua'));
      await tester.pump();
      expect(
        tester
            .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
            .every((c) => c.value == true),
        true,
      );
      expect(saves, 0);
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();
      expect(saves, 0);
    },
  );
  testWidgets('save failure keeps the draft and allows retry', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TcgSelectionSheet(
            catalogs: CardLanguage.builtIn,
            initial: [],
            onApply: (_) async {
              throw Exception('offline');
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Pilih semua'));
    await tester.pump();
    await tester.tap(find.text('Terapkan'));
    await tester.pumpAndSettle();
    expect(
      find.text('Gagal menyimpan pilihan TCG. Coba lagi.'),
      findsOneWidget,
    );
    expect(
      tester
          .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
          .every((c) => c.value == true),
      true,
    );
  });
}

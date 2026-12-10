import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pokepedia_mobile/core/theme/app_theme.dart';
import 'package:pokepedia_mobile/shared/models/pack_model.dart';
import 'package:pokepedia_mobile/shared/widgets/pack_card.dart';

/// A set with no symbol shows its code in bold, right before its name —
/// the code used to take half the card and leave the name far off.
void main() {
  testWidgets('no symbol: the name follows the code', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 190,
              child: PackCard(
                pack: const PackModel(
                  slug: 'kda',
                  name: 'Riftbound KDA',
                  mark: 'KDA',
                  series: 'Riftbound',
                  releaseDate: '2026-11-11',
                  cardCount: 5,
                ),
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    );

    final code = tester.getRect(find.text('KDA'));
    final name = tester.getRect(find.text('Riftbound KDA'));
    expect(name.left - code.right, closeTo(6, 0.5));
    final weight = tester.widget<Text>(find.text('KDA')).style!.fontWeight;
    expect(weight, FontWeight.w800);
  });
}

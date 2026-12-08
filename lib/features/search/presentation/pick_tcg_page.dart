import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/app_bottom_nav.dart';
import '../../../shared/widgets/app_top_bar.dart';
import '../../home/presentation/widgets/tcg_picker_section.dart';

/// "Mau lihat TCG apa?": where the Pencarian tab opens — web's `/tcg`
/// (`app/tcg/page.tsx`), which its nav's Pencarian link always goes to.
///
/// Search is one TCG's catalog at a time, so the TCG is asked for first.
/// A tile makes that catalog the one browsed and the only TCG shown, then
/// opens the search on it; the TCG menu there switches it later.
class PickTcgPage extends StatelessWidget {
  const PickTcgPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Scaffold(
      backgroundColor: colors.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const AppTopBar(),
            Expanded(
              child: ListView(
                padding: EdgeInsets.only(
                  top: 16,
                  bottom: AppBottomNav.reservedSpace(context) + 12,
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Text(
                      'Mau lihat TCG apa?',
                      style: AppTypography.h2(colors.onSurface),
                    ),
                  ),
                  const TcgPickerSection(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

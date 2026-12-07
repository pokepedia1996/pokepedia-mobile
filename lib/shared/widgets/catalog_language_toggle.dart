import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/catalog/tcg_games.dart';
import '../../core/providers/catalog_language_provider.dart';
import '../../core/theme/app_radius.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../models/card_model.dart';

/// Ports `components/layout/language-toggle.tsx` — the switch that picks
/// which language's catalog to browse, one button per catalog the server
/// lists (`catalogLanguagesProvider`).
///
/// The web navigates to a localized URL on select; here it just moves
/// [catalogLanguageProvider], which the expansions and search queries watch.
class CatalogLanguageToggle extends ConsumerWidget {
  const CatalogLanguageToggle({super.key, this.pokemonOnly = false});

  /// Only Pokémon's catalogs — for the Pokémon search form, whose filters
  /// mean nothing for another game's cards.
  final bool pokemonOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(catalogLanguageProvider);
    final colors = context.appColors;

    // Scrolls once the catalogs outgrow the row: with every TCG's catalogs
    // listed there are more than a phone's width holds.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: colors.secondary.withValues(alpha: 0.5),
          border: Border.all(color: context.borderColor),
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final language
                in pokemonOnly
                    ? watchPokemonCatalogs(ref)
                    : watchCatalogLanguages(ref))
              _LanguageButton(
                language: language,
                selected: language == current,
                onTap: () =>
                    ref.read(catalogLanguageProvider.notifier).set(language),
              ),
          ],
        ),
      ),
    );
  }
}

class _LanguageButton extends StatelessWidget {
  const _LanguageButton({
    required this.language,
    required this.selected,
    required this.onTap,
  });

  final CardLanguage language;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Tampilkan katalog ${language.tcgLabel}',
      child: InkWell(
        onTap: selected ? null : onTap,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? Theme.of(context).cardColor : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                language.chipLabel,
                style: AppTypography.captionSemibold(
                  selected ? colors.onSurface : context.mutedForeground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

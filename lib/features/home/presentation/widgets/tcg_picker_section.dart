import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../app/router/routes.dart';
import '../../../../core/catalog/tcg_games.dart';
import '../../../../core/catalog/tcg_preference.dart';
import '../../../../core/providers/catalog_language_provider.dart';
import '../../../../core/theme/design_palette.dart';
import '../../../../shared/models/card_model.dart';
import '../../../../shared/widgets/card_language_badge.dart';
import '../../../../shared/widgets/app_network_image.dart';

/// "Pilih TCG": a tile per catalog of every TCG, three to a row — web's
/// `GameGrid`. A tap switches the catalog being browsed, makes it the only
/// TCG the preference shows, and opens Pencarian on it.
///
/// The catalogs are `catalog_categories`' (see [catalogLanguagesProvider]),
/// so a new one appears here without a release; one without catalog artwork
/// shows its flag. In the app's catalog order (see
/// [orderCatalogLanguages]): Pokémon first, Indonesian, then A–Z, then the
/// other games.
class TcgPickerSection extends ConsumerWidget {
  const TcgPickerSection({super.key});

  static const _columns = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final languages = watchCatalogLanguages(ref);
    if (languages.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Column(
        children: [
          for (var i = 0; i < languages.length; i += _columns) ...[
            if (i > 0) const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var c = 0; c < _columns; c++) ...[
                  if (c > 0) const SizedBox(width: 8),
                  // A short last row keeps its tiles at full-row width.
                  Expanded(
                    child: i + c < languages.length
                        ? _TcgTile(language: languages[i + c])
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _TcgTile extends ConsumerWidget {
  const _TcgTile({required this.language});

  final CardLanguage language;

  /// CDN logos match pokemon_web. Bundled art is the offline fallback.
  /// The designs pad
  /// each one so the four read at the same weight.
  static const _logos = {
    'id': (
      'assets/images/tcg/pokemon-id.png',
      EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    ),
    'jp': (
      'assets/images/tcg/pokemon-jp.png',
      EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    ),
    'en': (
      'assets/images/tcg/pokemon-en.png',
      EdgeInsets.symmetric(horizontal: 13, vertical: 6),
    ),
    'cn': (
      'assets/images/tcg/pokemon-cn.png',
      EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    ),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = DesignPalette.of(context);
    final logo = language.isPokemon ? _logos[language.raw] : null;
    final name = language.tcgDisplayName;
    // Another TCG's tile shows the game's logo: its catalog's own icon when
    // that is one, else the logo this build knows.
    final gameLogo = language.isPokemon
        ? null
        : (language.iconUrl?.toLowerCase().endsWith('.svg') ?? true)
        ? TcgGame.logoUrl(language.game)
        : TcgGame.resolveWebUrl(language.iconUrl) ??
              TcgGame.logoUrl(language.game);

    return Semantics(
      button: true,
      label: name,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          ref.read(catalogLanguageProvider.notifier).set(language);
          // Web's `/tcg` picker: the TCG picked becomes the only one shown
          // on Market and in search, until the TCG menu changes it.
          ref.onlyTcgCatalog(language.raw).catchError((_) {});
          context.go(Routes.search);
        },
        child: Column(
          children: [
            Container(
              height: 56,
              width: double.infinity,
              padding: logo?.$2 ?? const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: palette.surface,
                border: Border.all(color: palette.border),
                borderRadius: BorderRadius.circular(12),
              ),
              child: gameLogo != null
                  ? cachedNetworkImage(
                      gameLogo,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => Center(
                        child: CardLanguageBadge(language: language, size: 28),
                      ),
                    )
                  : logo == null
                  ? Center(
                      child: CardLanguageBadge(language: language, size: 28),
                    )
                  : cachedNetworkImage(
                      'https://cdn.pokepedia.id/tcg/logos/pokemon-${language.raw}.png',
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) =>
                          Image.asset(logo.$1, fit: BoxFit.contain),
                    ),
            ),
            const SizedBox(height: 6),
            Text(
              name,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.urbanist(
                fontSize: 11,
                height: 14 / 11,
                fontWeight: FontWeight.w600,
                color: palette.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

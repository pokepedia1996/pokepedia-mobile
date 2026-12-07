import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/catalog/tcg_games.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../models/card_model.dart';
import 'app_network_image.dart';

/// Ports web's `CardLanguageBadge` — the flag marking which language's print
/// a card is.
///
/// A flag rather than the two-letter code it used to show: the code needed
/// reading, a flag is recognised at badge size. The artwork is the same set
/// of SVGs the web serves, so the two clients show the same flags.
///
/// The catalogs come from the server now, so a badge can meet one this build
/// has no artwork for: it then loads the web's file ([CardLanguage.iconUrl]),
/// and failing that shows the code.
class CardLanguageBadge extends StatelessWidget {
  const CardLanguageBadge({super.key, required this.language, this.size = 16});

  final CardLanguage language;
  final double size;

  /// The flags bundled with the app, the same files the web serves from
  /// `/public/flags`. English shows the US flag; its label stays "EN".
  static const _bundled = {
    'id': 'assets/images/flags/id.svg',
    'en': 'assets/images/flags/us.svg',
    'jp': 'assets/images/flags/jp.svg',
    'cn': 'assets/images/flags/cn.svg',
  };

  @override
  Widget build(BuildContext context) {
    // `rounded-full ring-1 ring-border object-cover` on the web: a circular
    // crop of a rectangular flag, with a hairline ring so a white edge (JP,
    // ID) still reads against a light surface.
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: context.borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: _artwork(context),
    );
  }

  Widget _artwork(BuildContext context) {
    final asset = _bundled[language.raw];
    if (asset != null) {
      return SvgPicture.asset(
        asset,
        fit: BoxFit.cover,
        semanticsLabel: language.labelId,
      );
    }
    // Another game's catalog is marked by the game's logo, not a flag —
    // web's `TcgIcon`. Its `icon_url` is that logo already when the server
    // has one; the logo this build knows is the fallback.
    if (!language.isPokemon) {
      final logo = _isSvg(language.iconUrl)
          ? TcgGame.logoUrl(language.game)
          : TcgGame.resolveWebUrl(language.iconUrl) ??
                TcgGame.logoUrl(language.game);
      if (logo == null) return _code(context);
      return ColoredBox(
        color: Colors.white,
        child: Padding(
          padding: EdgeInsets.all(size * 0.1),
          child: cachedNetworkImage(
            logo,
            fit: BoxFit.contain,
            semanticLabel: language.tcgLabel,
            errorBuilder: (context, _, __) => _code(context),
          ),
        ),
      );
    }
    final remote = TcgGame.resolveWebUrl(language.iconUrl);
    if (remote != null) {
      return SvgPicture.network(
        remote,
        fit: BoxFit.cover,
        semanticsLabel: language.labelId,
        placeholderBuilder: (context) => _code(context),
        errorBuilder: (context, _, __) => _code(context),
      );
    }
    return _code(context);
  }

  /// The code itself, for a catalog with no artwork at all.
  Widget _code(BuildContext context) => ColoredBox(
    color: context.appColors.secondary,
    child: Center(
      child: Text(
        language.shortLabel,
        maxLines: 1,
        style: AppTypography.badge(
          context.mutedForeground,
        ).copyWith(fontSize: size * 0.38),
      ),
    ),
  );

  static bool _isSvg(String? url) =>
      url != null && url.toLowerCase().split('?').first.endsWith('.svg');
}

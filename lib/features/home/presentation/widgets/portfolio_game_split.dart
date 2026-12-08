import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/catalog/tcg_games.dart';
import '../../../../core/theme/design_palette.dart';
import '../../repository/models/portfolio_value.dart';

/// How much of the portfolio each game holds: a bar cut into one slice per
/// game, then a legend naming each with its share — "Pokémon 68%".
///
/// A portfolio of one priced game still shows: one stripe, "Pokémon 100%".
/// Nothing only when no holding has a price.
class PortfolioGameSplit extends StatelessWidget {
  const PortfolioGameSplit({super.key, required this.shares});

  final List<PortfolioGameShare> shares;

  @override
  Widget build(BuildContext context) {
    if (shares.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 6,
          child: Row(
            // A slice is an empty DecoratedBox, which takes the smallest
            // height it is allowed: without stretch that is 0 and the bar
            // draws nothing.
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, share) in shares.indexed) ...[
                if (i > 0) const SizedBox(width: 2),
                // At least a dot, so a game holding under a percent still
                // has a slice to match its legend entry.
                Expanded(
                  flex: share.percent < 1 ? 1 : share.percent,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: GameMark.colorOf(share.game),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        // Spread across the row as designed; a fourth game, or a larger text
        // size, wraps onto a second line instead of overflowing.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          runSpacing: 6,
          children: [for (final share in shares) _LegendEntry(share: share)],
        ),
      ],
    );
  }
}

class _LegendEntry extends StatelessWidget {
  const _LegendEntry({required this.share});

  final PortfolioGameShare share;

  @override
  Widget build(BuildContext context) {
    final palette = DesignPalette.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GameMark(game: share.game),
        const SizedBox(width: 5),
        Text(
          TcgGame.shortName(share.game),
          style: GoogleFonts.urbanist(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: palette.ink,
          ),
        ),
        const SizedBox(width: 5),
        Text(
          share.percent < 1 ? '<1%' : '${share.percent}%',
          style: GoogleFonts.urbanist(fontSize: 12, color: palette.muted),
        ),
      ],
    );
  }
}

/// A game's 14px tile: its colour with its glyph — a Poké Ball, Riftbound's
/// swirl, Marvel's "M". A game without its own gets its initial.
class GameMark extends StatelessWidget {
  const GameMark({super.key, required this.game, this.size = 14});

  final String game;
  final double size;

  static const _colors = {
    'pokemon': Color(0xFFF2B705),
    'riftbound': Color(0xFFE0832F),
    'marvel': Color(0xFFE0242B),
    'marvel-hero-rush': Color(0xFFE0242B),
  };

  /// For a game the app has no colour for: neutral, so it can't be mistaken
  /// for one of the others.
  static const _fallback = Color(0xFF8A8382);

  static Color colorOf(String game) => _colors[game] ?? _fallback;

  @override
  Widget build(BuildContext context) {
    final glyph = size * 11 / 14;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colorOf(game),
        borderRadius: BorderRadius.circular(size * 4 / 14),
      ),
      child: switch (game) {
        'pokemon' => CustomPaint(
          size: Size.square(glyph),
          painter: const _PokeBallPainter(),
        ),
        'riftbound' => Icon(
          Icons.cyclone_rounded,
          size: glyph,
          color: const Color(0xFF14283A),
        ),
        'marvel' || 'marvel-hero-rush' => Text(
          'M',
          style: GoogleFonts.anton(
            fontSize: glyph,
            height: 1,
            color: Colors.white,
          ),
        ),
        _ => Text(
          TcgGame.shortName(game).characters.first.toUpperCase(),
          style: GoogleFonts.urbanist(
            fontSize: glyph * 0.85,
            height: 1,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
      },
    );
  }
}

/// Red over white, a band across the middle and a button in it, drawn to
/// the design's 11px grid and scaled to whatever size it's given.
class _PokeBallPainter extends CustomPainter {
  const _PokeBallPainter();

  static const _ink = Color(0xFF1C1413);

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / 11;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final ball = Rect.fromCircle(center: center, radius: radius);

    canvas.drawArc(
      ball,
      math.pi,
      math.pi,
      true,
      Paint()..color = const Color(0xFFE3350D),
    );
    canvas.drawArc(ball, 0, math.pi, true, Paint()..color = Colors.white);
    canvas.drawRect(
      Rect.fromLTWH(0, 5 * unit, size.width, unit),
      Paint()..color = _ink,
    );
    // Strokes sit inside the edge, as the design's inner borders do.
    canvas.drawCircle(
      center,
      radius - unit / 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = unit
        ..color = _ink,
    );
    canvas.drawCircle(center, 2 * unit, Paint()..color = _ink);
    canvas.drawCircle(center, unit, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_PokeBallPainter oldDelegate) => false;
}

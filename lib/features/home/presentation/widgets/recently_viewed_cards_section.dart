import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/routes.dart';
import '../../../../core/providers/auth_provider.dart';
import '../../../../core/providers/card_ownership_controller.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/models/card_model.dart';
import '../../../../shared/widgets/card_grid_item.dart';
import '../../../../shared/widgets/wishlist_heart.dart';
import '../../../portfolio/usecase/portfolio_notifier.dart';
import '../../usecase/recently_viewed_cards.dart';
import 'home_section_header.dart';

/// "Baru dilihat": the catalog cards opened last, newest first, in a row
/// that scrolls sideways — web's `RecentlyViewedExpansions` on its home.
/// Nothing until a card has been opened.
class RecentlyViewedCardsSection extends ConsumerWidget {
  const RecentlyViewedCardsSection({super.key});

  /// About two and a half tiles on a phone, so the row reads as one that
  /// scrolls.
  static const tileWidth = 150.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The last answer while a newer one loads: opening a card refetches the
    // row, and it shouldn't blink out meanwhile.
    final cards =
        ref.watch(recentlyViewedCardsProvider).valueOrNull ?? const [];
    if (cards.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: HomeSectionHeader(title: 'Baru dilihat'),
        ),
        const SizedBox(height: 16),
        // Sized to its tallest tile, as Rilis Terbaru's row is, so a long
        // name or a larger text size grows the row instead of clipping it.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, card) in cards.indexed) ...[
                  if (i > 0) const SizedBox(width: 10),
                  SizedBox(
                    width: tileWidth,
                    child: _RecentCardTile(card: card),
                  ),
                ],
              ],
            ),
          ),
        ),
        // Beranda's gap between sections, here rather than on the page so
        // an empty row leaves no gap behind.
        const SizedBox(height: 32),
      ],
    );
  }
}

/// The search grid's tile, with the wishlist heart over its top-left corner
/// as the design draws it.
class _RecentCardTile extends ConsumerStatefulWidget {
  const _RecentCardTile({required this.card});

  final CardModel card;

  @override
  ConsumerState<_RecentCardTile> createState() => _RecentCardTileState();
}

class _RecentCardTileState extends ConsumerState<_RecentCardTile> {
  bool _toggling = false;

  Future<void> _toggle(bool wishlisted) async {
    if (ref.read(authProvider).valueOrNull == null) {
      context.push(Routes.login);
      return;
    }
    setState(() => _toggling = true);
    final error = await ref
        .read(cardOwnershipControllerProvider)
        .setWishlisted(widget.card.id, !wishlisted);
    if (!mounted) return;
    setState(() => _toggling = false);
    if (error != null) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(error), persist: false));
    }
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final wishlisted = ref.watch(isWishlistedProvider(card.id));

    // The tile is the Stack's sizing child, so the row's IntrinsicHeight can
    // measure it; expand then stretches it to the row's tallest tile.
    return Stack(
      fit: StackFit.expand,
      children: [
        CardGridItem(
          card: card,
          onTap: () => context.push(Routes.cardDetail(card.packSlug, card.id)),
        ),
        // On the artwork's top-left corner, inside the tile's padding.
        Positioned(
          top: 12,
          left: 14,
          child: Semantics(
            button: true,
            label: wishlisted ? 'Hapus dari wishlist' : 'Tambah ke wishlist',
            child: GestureDetector(
              key: ValueKey('recent-heart-${card.id}'),
              behavior: HitTestBehavior.opaque,
              onTap: _toggling ? null : () => _toggle(wishlisted),
              child: Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: wishlisted
                      ? Colors.red
                      : Theme.of(context).cardColor.withValues(alpha: 0.9),
                  border: wishlisted
                      ? null
                      : Border.all(color: context.borderColor),
                ),
                child: WishlistHeart(
                  active: wishlisted,
                  size: 14,
                  color: wishlisted ? Colors.white : context.mutedForeground,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

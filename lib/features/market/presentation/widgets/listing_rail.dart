import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_theme.dart';

/// The row above a listing grid, on Market and on a store's page: how it is
/// sorted on the left; what narrows it (Filter, TCG) on the right.
class ListingRail extends StatelessWidget {
  const ListingRail({
    super.key,
    required this.sort,
    required this.filter,
    required this.tcg,
  });

  final Widget sort;
  final Widget filter;
  final Widget tcg;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      // Sort gets all the room Filter and TCG leave, sitting at its start:
      // its label shows whole whenever it fits, and ellipsizes rather than
      // pushing the right side off when it doesn't. (Flexible + Spacer
      // would halve that room and strand the unused part.)
      Expanded(
        child: Align(alignment: AlignmentDirectional.centerStart, child: sort),
      ),
      const SizedBox(width: 8),
      filter,
      const SizedBox(width: 8),
      tcg,
    ],
  );
}

/// The rail's chips: shorter and tighter than a standard button. They label
/// the grid rather than act on it.
ButtonStyle listingRailButtonStyle() => OutlinedButton.styleFrom(
  minimumSize: const Size(0, 34),
  padding: const EdgeInsets.symmetric(horizontal: 12),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  visualDensity: VisualDensity.compact,
);

/// "↕ Terbaru": the current sort, opening the sort choices.
class ListingSortButton extends StatelessWidget {
  const ListingSortButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onPressed,
    style: listingRailButtonStyle(),
    icon: const Icon(LucideIcons.arrowUpDown, size: 15),
    label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
  );
}

/// "Filter", or "Filter (2)" in the brand colour while filters are on.
class ListingFilterButton extends StatelessWidget {
  const ListingFilterButton({
    super.key,
    required this.count,
    required this.onPressed,
  });

  final int count;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final active = count > 0;
    return OutlinedButton.icon(
      onPressed: onPressed,
      style: active
          ? listingRailButtonStyle().copyWith(
              foregroundColor: WidgetStatePropertyAll(colors.primary),
              side: WidgetStatePropertyAll(
                BorderSide(color: colors.primary.withValues(alpha: 0.4)),
              ),
            )
          : listingRailButtonStyle(),
      icon: const Icon(LucideIcons.listFilter, size: 15),
      label: Text(
        active ? 'Filter ($count)' : 'Filter',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

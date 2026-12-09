import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/catalog/tcg_games.dart';
import '../../core/catalog/tcg_preference.dart';
import '../../core/theme/app_radius.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../models/card_model.dart';
import 'card_language_badge.dart';

/// The "TCG" control — web's `TcgScopeMenu`: which TCG catalogs the Market,
/// the Toko tab, store pages and card search show.
///
/// The button shows a globe while every catalog is on, else the icons of the
/// ones that are. It opens a sheet of checkboxes; the last one ticked can't
/// be unticked, since nothing ticked would mean everything again.
class TcgScopeButton extends ConsumerWidget {
  const TcgScopeButton({super.key, this.height = 34});

  final double height;

  static const _maxIcons = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(tcgPreferenceProvider);
    final colors = context.appColors;
    final selected = view.selected;
    final hidden = selected.length - _maxIcons;

    return Semantics(
      button: true,
      label: 'TCG',
      child: OutlinedButton(
        onPressed: () => showTcgScopeSheet(context),
        style: OutlinedButton.styleFrom(
          minimumSize: Size(0, height),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          foregroundColor: view.isAll
              ? context.mutedForeground
              : colors.primary,
          backgroundColor: view.isAll
              ? null
              : colors.primary.withValues(alpha: 0.08),
          side: BorderSide(
            color: view.isAll
                ? context.borderColor
                : colors.primary.withValues(alpha: 0.4),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('TCG', style: AppTypography.captionSemibold(colors.onSurface)),
            const SizedBox(width: 6),
            if (view.isAll)
              const Icon(LucideIcons.globe, size: 15)
            else ...[
              for (final (i, catalog) in selected.take(_maxIcons).indexed)
                Padding(
                  padding: EdgeInsets.only(left: i == 0 ? 0 : 2),
                  child: CardLanguageBadge(language: catalog, size: 16),
                ),
              if (hidden > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Text(
                    '+$hidden',
                    style: AppTypography.caption(colors.primary),
                  ),
                ),
            ],
            const SizedBox(width: 2),
            const Icon(LucideIcons.chevronDown, size: 14),
          ],
        ),
      ),
    );
  }
}

/// Opens the TCG checkboxes.
Future<void> showTcgScopeSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    backgroundColor: Theme.of(context).cardColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
    ),
    builder: (_) => const _TcgScopeSheet(),
  );
}

class _TcgScopeSheet extends ConsumerWidget {
  const _TcgScopeSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(tcgPreferenceProvider);
    final colors = context.appColors;
    final onlyOneLeft = view.selected.length == 1;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 4),
              child: Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(
                  color: context.mutedForeground.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(AppRadius.full),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Tampilkan TCG',
                      style: AppTypography.bodySemibold(colors.onSurface),
                    ),
                  ),
                  if (!view.isAll)
                    Text(
                      '${view.selected.length} dipilih',
                      style: AppTypography.caption(context.mutedForeground),
                    ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                children: [
                  for (final catalog in view.catalogs)
                    _ScopeRow(
                      catalog: catalog,
                      checked: view.includes(catalog.raw),
                      locked: onlyOneLeft && view.includes(catalog.raw),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScopeRow extends ConsumerWidget {
  const _ScopeRow({
    required this.catalog,
    required this.checked,
    required this.locked,
  });

  final CardLanguage catalog;
  final bool checked;
  final bool locked;

  Future<void> _toggle(BuildContext context, WidgetRef ref) async {
    try {
      await ref.toggleTcgCatalog(catalog.raw);
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Gagal menyimpan pilihan TCG.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.appColors;
    return Semantics(
      checked: checked,
      label: catalog.tcgLabel,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: locked ? null : () => _toggle(context, ref),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: checked ? colors.primary.withValues(alpha: 0.08) : null,
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Row(
            children: [
              CardLanguageBadge(language: catalog, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  catalog.tcgLabel,
                  style: checked
                      ? AppTypography.captionSemibold(colors.onSurface)
                      : AppTypography.caption(context.mutedForeground),
                ),
              ),
              Opacity(
                opacity: locked ? 0.6 : 1,
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: Checkbox(
                    value: checked,
                    onChanged: locked ? null : (_) => _toggle(context, ref),
                    activeColor: colors.primary,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

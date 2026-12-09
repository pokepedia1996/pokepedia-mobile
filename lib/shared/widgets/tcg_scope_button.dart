import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/catalog/tcg_games.dart';
import '../../core/catalog/tcg_preference.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../models/card_model.dart';
import 'card_language_badge.dart';

/// The "TCG" control — web's `TcgScopeMenu`: which TCG catalogs the Market,
/// the Toko tab, store pages and card search show.
///
/// The button shows a globe while every catalog is on, else the icons of the
/// ones that are. The sheet edits a draft; empty and full selections both
/// mean every catalog when applied.
class TcgScopeButton extends ConsumerWidget {
  const TcgScopeButton({super.key, this.height = 34});

  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(tcgPreferenceProvider);
    return TcgScopeChip(
      isAll: view.isAll,
      selected: view.selected,
      height: height,
      onPressed: view.ready && view.catalogs.isNotEmpty
          ? () => showTcgScopeSheet(context)
          : null,
    );
  }
}

/// The TCG chip's look, for any scope: "TCG" and a globe while every catalog
/// is on, else the badges of the ones that are. [TcgScopeButton] shows the
/// account preference with it; a store's page, the scope of its own grid.
class TcgScopeChip extends StatelessWidget {
  const TcgScopeChip({
    super.key,
    required this.isAll,
    required this.selected,
    required this.onPressed,
    this.height = 34,
  });

  final bool isAll;
  final List<CardLanguage> selected;
  final VoidCallback? onPressed;
  final double height;

  static const _maxIcons = 3;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final hidden = selected.length - _maxIcons;

    return Semantics(
      button: true,
      label: 'Preferensi TCG',
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          minimumSize: Size(0, height),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          foregroundColor: isAll ? context.mutedForeground : colors.primary,
          backgroundColor: isAll
              ? null
              : colors.primary.withValues(alpha: 0.08),
          side: BorderSide(
            color: isAll
                ? context.borderColor
                : colors.primary.withValues(alpha: 0.4),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Short, so it fits beside Filter: the sheet says the rest.
            Text('TCG', style: AppTypography.captionSemibold(colors.onSurface)),
            const SizedBox(width: 6),
            if (isAll)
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

/// Global account preference, saved only after Apply.
Future<void> showTcgScopeSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      builder: (_) => Consumer(
        builder: (context, ref, _) {
          final view = ref.watch(tcgPreferenceProvider);
          return TcgSelectionSheet(
            catalogs: view.catalogs,
            initial: view.selected.map((c) => c.raw).toList(),
            onApply: (draft) => ref
                .read(tcgPreferenceStoreProvider.notifier)
                .commit(normalizeTcgPreference(view.codes, draft)),
          );
        },
      ),
    );

Future<List<String>?> showTcgSelectionSheet(
  BuildContext context, {
  required List<CardLanguage> catalogs,
  required List<String> initial,
}) => showModalBottomSheet<List<String>>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  useRootNavigator: true,
  builder: (_) => TcgSelectionSheet(catalogs: catalogs, initial: initial),
);

class TcgSelectionSheet extends StatefulWidget {
  const TcgSelectionSheet({
    super.key,
    required this.catalogs,
    required this.initial,
    this.onApply,
  });
  final List<CardLanguage> catalogs;
  final List<String> initial;
  final Future<void> Function(List<String>)? onApply;
  @override
  State<TcgSelectionSheet> createState() => _TcgSelectionSheetState();
}

class _TcgSelectionSheetState extends State<TcgSelectionSheet> {
  late final _draft = widget.initial.toSet();
  bool _saving = false;
  String? _error;
  Future<void> _apply() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final next = [
      for (final catalog in widget.catalogs)
        if (_draft.contains(catalog.raw)) catalog.raw,
    ];
    try {
      await widget.onApply?.call(next);
      if (mounted) Navigator.pop(context, next);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Gagal menyimpan pilihan TCG. Coba lagi.';
        });
      }
    }
  }

  void _toggle(CardLanguage catalog) => setState(() {
    if (!_draft.remove(catalog.raw)) _draft.add(catalog.raw);
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    // One link: clear while anything is ticked, else tick them all back.
    final clearing = _draft.isNotEmpty;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Tampilkan TCG',
                      style: AppTypography.bodySemibold(colors.onSurface),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('tcg-sheet-toggle-all'),
                    onPressed: _saving
                        ? null
                        : () => setState(() {
                            if (clearing) {
                              _draft.clear();
                            } else {
                              _draft.addAll(widget.catalogs.map((c) => c.raw));
                            }
                          }),
                    style: TextButton.styleFrom(
                      foregroundColor: colors.primary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      clearing ? 'Hapus semua' : 'Pilih semua',
                      style: AppTypography.captionSemibold(colors.primary),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  for (final catalog in widget.catalogs)
                    _TcgRow(
                      key: ValueKey('tcg-row-${catalog.raw}'),
                      catalog: catalog,
                      checked: _draft.contains(catalog.raw),
                      onTap: _saving ? null : () => _toggle(catalog),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Text(
                'Kosong = tampilkan semua TCG.',
                style: AppTypography.caption(context.mutedForeground),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Text(
                  _error!,
                  style: AppTypography.caption(
                    Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    style: TextButton.styleFrom(
                      foregroundColor: colors.onSurface,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      minimumSize: const Size(0, 40),
                    ),
                    child: Text(
                      'Batal',
                      style: AppTypography.bodySmSemibold(colors.onSurface),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: _saving || widget.catalogs.isEmpty
                        ? null
                        : _apply,
                    style: FilledButton.styleFrom(
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      minimumSize: const Size(0, 40),
                    ),
                    child: Text(_saving ? 'Menyimpan...' : 'Terapkan'),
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

/// One catalog: its badge and name, the checkbox on the right.
class _TcgRow extends StatelessWidget {
  const _TcgRow({
    super.key,
    required this.catalog,
    required this.checked,
    required this.onTap,
  });

  final CardLanguage catalog;
  final bool checked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            CardLanguageBadge(language: catalog, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                catalog.tcgLabel,
                style: AppTypography.bodySm(colors.onSurface),
              ),
            ),
            SizedBox(
              width: 20,
              height: 20,
              child: Checkbox(
                value: checked,
                onChanged: onTap == null ? null : (_) => onTap!(),
                activeColor: colors.primary,
                side: BorderSide(color: context.borderColor, width: 1.5),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4),
                ),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

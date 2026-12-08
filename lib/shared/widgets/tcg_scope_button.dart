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

  static const _maxIcons = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(tcgPreferenceProvider);
    final colors = context.appColors;
    final selected = view.selected;
    final hidden = selected.length - _maxIcons;

    return Semantics(
      button: true,
      label: 'Preferensi TCG',
      child: OutlinedButton(
        onPressed: view.ready && view.catalogs.isNotEmpty
            ? () => showTcgScopeSheet(context)
            : null,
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
            Text(
              'Preferensi TCG',
              style: AppTypography.captionSemibold(colors.onSurface),
            ),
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

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.8,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Tampilkan TCG'),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              TextButton(
                onPressed: _saving
                    ? null
                    : () => setState(
                        () => _draft.addAll(widget.catalogs.map((c) => c.raw)),
                      ),
                child: const Text('Pilih semua'),
              ),
              TextButton(
                onPressed: _saving ? null : () => setState(_draft.clear),
                child: const Text('Hapus semua'),
              ),
            ],
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final catalog in widget.catalogs)
                  CheckboxListTile(
                    secondary: CardLanguageBadge(language: catalog, size: 20),
                    title: Text(catalog.tcgLabel),
                    value: _draft.contains(catalog.raw),
                    onChanged: _saving
                        ? null
                        : (checked) => setState(() {
                            if (checked == true) {
                              _draft.add(catalog.raw);
                            } else {
                              _draft.remove(catalog.raw);
                            }
                          }),
                  ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              'Jika tidak ada TCG dipilih, semua TCG akan ditampilkan.',
            ),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  child: const Text('Batal'),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: _saving || widget.catalogs.isEmpty ? null : _apply,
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
